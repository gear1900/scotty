import Foundation

/// Die Geräte-Datei des Bands (`/DEVICE.BPB`, Protobuf `PbDeviceInfo`). Aus ihr liest Polars SDK die Version für die
/// Update-Prüfung (`PolarFirmwareUpdateUtils.readDeviceFirmwareInfo`). Scotty liest sie, wenn die Version nicht über
/// Bluetooth (Device Information Service) ankommt: F34, Gerätetest 1.12.: „unbekannt · aktuell“ – die Prüfung bei Polar
/// lief, die Version kam aber nie an.
public enum BandGeraeteDatei {
    public static let pfad = "/DEVICE.BPB"

    /// Feld 3 (`device_version`: `PbVersion` mit major 1, minor 2, patch 3) als „major.minor.patch“ wie im SDK.
    /// `nil` bei kaputten Daten oder ohne Version.
    public static func version(_ daten: Data) -> String? {
        guard let aussen = felder([UInt8](daten)), let roh = aussen.first(where: { $0.nummer == 3 })?.bytes,
              let innen = felder(roh) else { return nil }
        func zahl(_ n: Int) -> UInt64 { innen.first { $0.nummer == n }?.zahl ?? 0 }
        let teile = [zahl(1), zahl(2), zahl(3)]
        guard teile.contains(where: { $0 > 0 }) else { return nil }
        return teile.map(String.init).joined(separator: ".")
    }

    struct Feld {
        var nummer: Int
        var zahl: UInt64?
        var bytes: [UInt8]?
    }

    /// Die Felder einer Protobuf-Nachricht: Zahlen (Typ 0) und Längenfelder (Typ 2); feste Breiten werden übersprungen.
    static func felder(_ b: [UInt8]) -> [Feld]? {
        var i = 0
        func varint() -> UInt64? {
            var wert: UInt64 = 0
            var schub: UInt64 = 0
            while i < b.count, schub < 64 {
                let byte = b[i]
                i += 1
                wert |= UInt64(byte & 0x7F) << schub
                if byte & 0x80 == 0 { return wert }
                schub += 7
            }
            return nil
        }
        var aus: [Feld] = []
        while i < b.count {
            guard let schluessel = varint() else { return nil }
            let nummer = Int(schluessel >> 3)
            switch schluessel & 7 {
            case 0:
                guard let z = varint() else { return nil }
                aus.append(Feld(nummer: nummer, zahl: z))
            case 1:
                guard b.count - i >= 8 else { return nil }
                i += 8
            case 2:
                guard let n = varint(), n <= UInt64(b.count - i) else { return nil }
                aus.append(Feld(nummer: nummer, bytes: Array(b[i..<(i + Int(n))])))
                i += Int(n)
            case 5:
                guard b.count - i >= 4 else { return nil }
                i += 4
            default:
                return nil
            }
        }
        return aus
    }
}
