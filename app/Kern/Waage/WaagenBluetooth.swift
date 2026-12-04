import CoreBluetooth
import Foundation

/// Bluetooth zur Waage über CoreBluetooth (ohne Renpho-App).
///
/// Gekoppelt heißt: Scotty kennt die Kennung der Waage und hält einen offenen Verbindungsauftrag. iOS erfüllt ihn,
/// sobald die Waage aufwacht (draufsteigen) – auch im Hintergrund (`bluetooth-central`). Nach der Verbindung abonniert
/// Scotty alle meldenden Merkmale, legt jedes Paket roh ab, deutet FFB2/FFB3 und quittiert jeden Rahmen auf FFB3.
@MainActor
final class WaagenBluetooth: NSObject, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    private weak var waage: Waage?
    private var zentrale: CBCentralManager!
    private var geraet: CBPeripheral?
    private var befehl: CBCharacteristic?
    private var zusammensetzer: [CBUUID: WaagenProtokoll.Zusammensetzer] = [:]
    private var renpho: [CBUUID: RenphoProtokoll.Zusammensetzer] = [:]
    /// Stücke eines langen Renpho-Rahmens (Markierung AD/AE/AF, Sequenz, Rest).
    private var stuecke: [UInt8] = []
    private var renphoBefehl: CBCharacteristic?
    private var renphoSeq: UInt8 = 0
    private static let renphoBefehlId = CBUUID(string: RenphoProtokoll.befehl)
    private var letztesPaket: [CBUUID: Date] = [:]
    private var willSuchen = false
    private var willVerbinden = false

    private static let dienst = CBUUID(string: WaagenProtokoll.dienst)
    private static let befehlId = CBUUID(string: WaagenProtokoll.befehl)
    private static let ergebnisId = CBUUID(string: WaagenProtokoll.ergebnis)
    /// Herstellerkennung in der Werbung der R-MSC01.
    private static let hersteller: UInt16 = 0x2CAC

    init(waage: Waage) {
        self.waage = waage
        super.init()
        zentrale = CBCentralManager(delegate: self, queue: .main,
                                    options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    func suche() {
        willSuchen = true
        if zentrale.state == .poweredOn {
            zentrale.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        }
    }

    func sucheStoppen() {
        willSuchen = false
        if zentrale.isScanning { zentrale.stopScan() }
    }

    func verbindeGekoppelte() {
        willVerbinden = true
        guard zentrale.state == .poweredOn, let id = waage?.id else { return }
        if let g = geraet, g.identifier == id, g.state == .connected || g.state == .connecting { return }
        guard let g = zentrale.retrievePeripherals(withIdentifiers: [id]).first else { return }
        geraet = g
        g.delegate = self
        // Verbindungsaufträge laufen nicht ab: iOS verbindet, sobald die Waage wach ist.
        zentrale.connect(g, options: nil)
    }

    func trennen() {
        willVerbinden = false
        if let geraet { zentrale.cancelPeripheralConnection(geraet) }
        geraet = nil
        befehl = nil
    }

    // MARK: CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            waage?.setzeVerbindung(.wartet)
            if willSuchen { suche() }
            if willVerbinden { verbindeGekoppelte() }
        case .unauthorized: waage?.setzeVerbindung(.keineErlaubnis)
        default: waage?.setzeVerbindung(.bluetoothAus)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        let dienste = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        var herstellerPasst = false
        if let d = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data, d.count >= 2 {
            herstellerPasst = UInt16(d[d.startIndex]) | UInt16(d[d.startIndex + 1]) << 8 == Self.hersteller
        }
        let passend = herstellerPasst || dienste.contains(Self.dienst)
            || (name?.uppercased().contains("MSC") ?? false) || (name?.uppercased().contains("RENPHO") ?? false)
        // Namenlose Fremdgeräte nicht anzeigen.
        guard passend || name != nil else { return }
        waage?.gefunden(.init(id: peripheral.identifier, name: name ?? "Unbekannte Waage", rssi: RSSI.intValue,
                              passend: passend))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        waage?.setzeVerbindung(.verbunden)
        zusammensetzer = [:]
        renpho = [:]
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        waage?.setzeVerbindung(.wartet)
        if willVerbinden { central.connect(peripheral, options: nil) }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        befehl = nil
        renphoBefehl = nil
        waage?.setzeVerbindung(.wartet)
        // Neuen Auftrag stellen: Beim nächsten Draufsteigen verbindet iOS wieder.
        if willVerbinden, peripheral.identifier == waage?.id { central.connect(peripheral, options: nil) }
    }

    // MARK: CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for s in peripheral.services ?? [] { peripheral.discoverCharacteristics(nil, for: s) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] {
            if c.uuid == Self.befehlId { befehl = c }
            if c.uuid == Self.renphoBefehlId { renphoBefehl = c }
            if c.properties.contains(.notify) || c.properties.contains(.indicate) {
                peripheral.setNotifyValue(true, for: c)
            }
        }
        if service.characteristics?.contains(where: { $0.uuid == Self.renphoBefehlId }) == true {
            Task { await renphoAnmelden(peripheral) }
        }
    }

    /// Profil und Uhr an die Waage; erst danach misst sie die Widerstände und schickt das Ergebnis 0x25.
    private func renphoAnmelden(_ peripheral: CBPeripheral) async {
        // Reihenfolge wie in joelrs funktionierendem Mitschnitt: erst Uhr, dann Profil (ble-scale-sync #117).
        try? await Task.sleep(for: .milliseconds(1000))
        let k = waage?.koerperQuelle?()
        let cm = Double(k?.groesseCm ?? 180)
        let kg = waage?.letzte?.gewichtKg ?? 75
        renphoSchreiben(RenphoProtokoll.uhr(seq: naechsteSeq(), jetzt: Zeitgeber.jetzt), peripheral)
        try? await Task.sleep(for: .milliseconds(400))
        renphoSchreiben(RenphoProtokoll.profil(seq: naechsteSeq(), groesseCm: cm, gewichtKg: kg, maennlich: k?.maennlich,
                                               alter: waage?.alterQuelle?()), peripheral)
    }

    private func naechsteSeq() -> UInt8 { defer { renphoSeq &+= 1 }; return renphoSeq }

    private func renphoSchreiben(_ bytes: [UInt8], _ peripheral: CBPeripheral) {
        guard let renphoBefehl, peripheral.state == .connected else { return }
        let art: CBCharacteristicWriteType = renphoBefehl.properties.contains(.write) ? .withResponse : .withoutResponse
        peripheral.writeValue(Data(bytes), for: renphoBefehl, type: art)
        waage?.rohpaket(merkmal: "AN-\(RenphoProtokoll.befehl)", bytes)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let daten = characteristic.value, !daten.isEmpty else { return }
        let bytes = [UInt8](daten)
        let id = characteristic.uuid
        waage?.rohpaket(merkmal: id.uuidString, bytes)
        // Reste eines abgebrochenen Rahmens nicht an das nächste Paket hängen.
        let jetzt = Zeitgeber.jetzt
        let alt = letztesPaket[id].map { jetzt.timeIntervalSince($0) > 1.5 } ?? false

        // Renphos 55-AA-Protokoll (so spricht die R-MSC01 tatsächlich).
        if RenphoProtokoll.merkmale.contains(id.uuidString) || bytes.starts(with: [0x55, 0xAA])
            || characteristic.service?.uuid == CBUUID(string: RenphoProtokoll.dienst) {
            var eingang = bytes
            // Lange Rahmen (Ergebnis 0x25) kommen in Stücken: AD/AE/AF, Sequenz, verbleibende Stücke, Inhalt.
            if [0xAD, 0xAE, 0xAF].contains(bytes[0]), bytes.count >= 3 {
                if alt { stuecke.removeAll() }
                stuecke += bytes[3...]
                letztesPaket[id] = jetzt
                guard bytes[2] == 0 else { return }
                eingang = stuecke
                stuecke.removeAll()
            }
            var r = renpho[id] ?? .init()
            if alt { r.leeren() }
            letztesPaket[id] = jetzt
            let rahmen = r.hinzu(eingang)
            renpho[id] = r
            for f in rahmen {
                if f.befehl == 0x20, let seq = f.nutzlast.first {
                    renphoSchreiben(RenphoProtokoll.quittung(statusSeq: seq), peripheral)
                }
                waage?.meldung(RenphoProtokoll.deute(f, jetzt: jetzt))
            }
            return
        }
        guard characteristic.service?.uuid == Self.dienst else { return }
        var z = zusammensetzer[id] ?? .init()
        if alt { z.leeren() }
        letztesPaket[id] = jetzt
        let rahmen = z.hinzu(bytes)
        zusammensetzer[id] = z

        for r in rahmen {
            if id == Self.ergebnisId { quittiere(r.seq, auf: peripheral) }
            waage?.meldung(WaagenProtokoll.deute(r))
        }
    }

    private func quittiere(_ seq: UInt16, auf peripheral: CBPeripheral) {
        guard let befehl else { return }
        let art: CBCharacteristicWriteType = befehl.properties.contains(.write) ? .withResponse : .withoutResponse
        let q = WaagenProtokoll.quittung(fuer: seq)
        peripheral.writeValue(Data(q), for: befehl, type: art)
        waage?.rohpaket(merkmal: "AN-\(WaagenProtokoll.befehl)", q)
    }
}
