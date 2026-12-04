import Foundation

/// Das Bluetooth-Protokoll der Renpho MorphoScan (R-MSC01): iComon-„General“-Protokoll auf Dienst `FFB0`.
///
/// Rahmen: `[seq u16 LE][len u16 LE = 1 + Nutzlast][Typ][Nutzlast][Prüfsumme]`, Prüfsumme = Summe(Typ + Nutzlast) & 0x1F.
/// Belegt aus einem echten R-MSC01-Mitschnitt (GitHub-Issue ronnnnnnnnnnnnn/renpho_fitness_scale_ble#23): Live-Gewicht
/// (Typ A2), Zeit und Gewicht im Ergebnis (Typ A7). Die Lage der Impedanzen und des Fettwerts im Ergebnis stammt von einer
/// verwandten iComon-Waage und ist für die R-MSC01 unbelegt – deshalb zeigt Scotty jedes Paket roh auf der Waagen-Seite.
public enum WaagenProtokoll {
    public static let dienst = "FFB0"
    /// Befehle und Quittungen an die Waage.
    public static let befehl = "FFB1"
    /// Live-Gewicht beim Draufstehen.
    public static let live = "FFB2"
    /// Ergebnisse und gespeicherte Messungen; jeder Rahmen hier will quittiert werden.
    public static let ergebnis = "FFB3"

    public struct Rahmen: Equatable, Sendable {
        public var seq: UInt16
        public var typ: UInt8
        public var nutzlast: [UInt8]

        public init(seq: UInt16, typ: UInt8, nutzlast: [UInt8]) {
            self.seq = seq; self.typ = typ; self.nutzlast = nutzlast
        }
    }

    public enum Meldung: Equatable, Sendable {
        /// Gewicht, während man draufsteht (noch nicht fertig).
        case live(kg: Double)
        /// Fertige oder gespeicherte Messung.
        case ergebnis(WaagenErgebnis)
        case sonstiges(typ: UInt8)
    }

    public static func pruefsumme(_ typ: UInt8, _ nutzlast: [UInt8]) -> UInt8 {
        UInt8((Int(typ) + nutzlast.reduce(0) { $0 + Int($1) }) & 0x1F)
    }

    public static func rahmen(seq: UInt16 = 0, typ: UInt8, _ nutzlast: [UInt8]) -> [UInt8] {
        let len = UInt16(nutzlast.count + 1)
        return [UInt8(seq & 0xFF), UInt8(seq >> 8), UInt8(len & 0xFF), UInt8(len >> 8), typ] + nutzlast
            + [pruefsumme(typ, nutzlast)]
    }

    /// Quittung `B0` mit der Sequenznummer der Waage. Ohne sie wiederholt die Waage ihr Ergebnis alle halbe Sekunde.
    public static func quittung(fuer seq: UInt16) -> [UInt8] {
        rahmen(typ: 0xB0, [UInt8(seq & 0xFF), UInt8(seq >> 8)])
    }

    /// 18 Bit Gramm ab `i` (die oberen Bits des Bytes davor und des Bytes `i` tragen Einheit und Nachkommastellen).
    static func gramm(_ p: [UInt8], ab i: Int) -> Int? {
        guard p.count >= i + 3 else { return nil }
        return Int(p[i] & 0x03) << 16 | Int(p[i + 1]) << 8 | Int(p[i + 2])
    }

    static func u16LE(_ p: [UInt8], _ i: Int) -> Int { Int(p[i]) | Int(p[i + 1]) << 8 }

    public static func deute(_ r: Rahmen) -> Meldung {
        let p = r.nutzlast
        switch r.typ {
        case 0xA2:
            guard let g = gramm(p, ab: 2), g > 0 else { return .sonstiges(typ: r.typ) }
            return .live(kg: Double(g) / 1000)
        case 0xA7:
            guard p.count >= 8, let g = gramm(p, ab: 5), g > 0 else { return .sonstiges(typ: r.typ) }
            let sekunden = UInt32(p[0]) << 24 | UInt32(p[1]) << 16 | UInt32(p[2]) << 8 | UInt32(p[3])
            var e = WaagenErgebnis(zeit: Date(timeIntervalSince1970: TimeInterval(sekunden)), gewichtKg: Double(g) / 1000)
            if p.count >= 29 {
                // iComon-Reihenfolge linker Arm, rechter Arm, rechtes Bein, linkes Bein → Reihenfolge in Scotty, Rumpf fehlt (0).
                let tief = [0] + [11, 13, 17, 15].map { Double(u16LE(p, $0)) / 10 }
                let hoch = [0] + [21, 23, 27, 25].map { Double(u16LE(p, $0)) / 10 }
                if tief.contains(where: { $0 > 0 }) { e.impedanz20 = tief }
                if hoch.contains(where: { $0 > 0 }) { e.impedanz100 = hoch }
            }
            if p.count >= 37 {
                let fett = Double(Int(p[35]) << 8 | Int(p[36])) / 10
                if fett > 0, fett < 75 { e.koerperfettWaage = fett }
            }
            return .ergebnis(e)
        default:
            return .sonstiges(typ: r.typ)
        }
    }

    /// Setzt Rahmen aus Paketen zusammen (ein Ergebnis kommt über mehrere Pakete). Je Merkmal einer.
    public struct Zusammensetzer: Sendable {
        var puffer: [UInt8] = []

        public init() {}

        public mutating func leeren() { puffer.removeAll() }

        public mutating func hinzu(_ daten: [UInt8]) -> [Rahmen] {
            puffer += daten
            var fertig: [Rahmen] = []
            while puffer.count >= 5 {
                let len = Int(puffer[2]) | Int(puffer[3]) << 8
                guard len >= 1, len <= 300 else { puffer.removeFirst(); continue }
                let gesamt = 4 + len + 1
                guard puffer.count >= gesamt else { break }
                let typ = puffer[4]
                let nutz = Array(puffer[5..<(4 + len)])
                if WaagenProtokoll.pruefsumme(typ, nutz) == puffer[4 + len] {
                    fertig.append(Rahmen(seq: UInt16(puffer[0]) | UInt16(puffer[1]) << 8, typ: typ, nutzlast: nutz))
                    puffer.removeFirst(gesamt)
                } else {
                    // Falscher Anfang: ein Byte verwerfen und neu ansetzen.
                    puffer.removeFirst()
                }
            }
            return fertig
        }
    }
}

/// Was die Waage zu einer Messung meldet.
public struct WaagenErgebnis: Equatable, Sendable {
    public var zeit: Date
    public var gewichtKg: Double
    /// Widerstände in Ohm bei 20 und 100 kHz: Rumpf, linker Arm, rechter Arm, linkes Bein, rechtes Bein
    /// (0 = nicht gemessen).
    public var impedanz20: [Double]?
    public var impedanz100: [Double]?
    /// Werte, wie die Waage sie selbst rechnet (für das Profil, das Scotty ihr schickt).
    public var koerperfettWaage: Double?
    public var skelettmuskelProzent: Double?
    public var viszeralfett: Int?

    public init(zeit: Date, gewichtKg: Double, impedanz20: [Double]? = nil, impedanz100: [Double]? = nil,
                koerperfettWaage: Double? = nil, skelettmuskelProzent: Double? = nil, viszeralfett: Int? = nil) {
        self.zeit = zeit; self.gewichtKg = gewichtKg; self.impedanz20 = impedanz20; self.impedanz100 = impedanz100
        self.koerperfettWaage = koerperfettWaage; self.skelettmuskelProzent = skelettmuskelProzent
        self.viszeralfett = viszeralfett
    }
}

/// Renphos eigenes Protokoll, wie es die R-MSC01 am 24.11. tatsächlich gesprochen hat (Mitschnitt an einem iPhone):
/// Rahmen `55 AA [Befehl] 00 [Länge] [Nutzlast] [Prüfsumme = Summe aller Bytes davor & 0xFF]` auf den Merkmalen
/// 2A10 (Live) und 2A12 (Status, Ergebnis), Befehle an 2A11 (Dienst 1A10). Belegt: 0x21 Live-Gewicht, 0x24
/// Endgewicht (je letzte 4 Byte BE in 0,01 kg), 0x20 Status. Die Widerstände (0x25) schickt die Waage nur nach Profil
/// (B2) und Uhr (B3) und wenn jede Statusmeldung quittiert wird (B0). Befehle und 0x25-Aufbau stammen aus
/// KristianP26/ble-scale-sync (Adapter für die R-MSC04); an einer R-MSC01 am 24.11. bestätigt (volle Messung mit
/// Status 09 → 11, zehn Widerständen, Fett 9,9 %, BMI 21,5, Skelettmuskel 51,7 %, Viszeralfett 1).
public enum RenphoProtokoll {
    public static let merkmale: Set<String> = ["2A10", "2A11", "2A12", "2A13"]
    public static let dienst = "1A10"
    public static let befehl = "2A11"

    /// Gastprofil (Platz 09): Größe in 0,1 cm, letztes Gewicht in 0,01 kg, dann (0x80 wenn männlich) | Alter
    /// (ble-scale-sync #497; ohne Angaben A9 = Mann, 41) und FF 02.
    public static func profil(seq: UInt8, groesseCm: Double, gewichtKg: Double, maennlich: Bool? = nil,
                              alter: Int? = nil) -> [UInt8] {
        let h = UInt16(max(1000, min(2500, (groesseCm * 10).rounded())))
        let w = UInt16(max(1000, min(25000, (gewichtKg * 100).rounded())))
        let pb: UInt8 = (maennlich == false ? 0 : 0x80) | UInt8(max(10, min(99, alter ?? 41)))
        return rahmen(befehl: 0xB2, [seq, 0x09, UInt8(h >> 8), UInt8(h & 0xFF), UInt8(w >> 8), UInt8(w & 0xFF), pb, 0xFF, 0x02])
    }

    /// Uhr stellen: Unix-Zeit BE, Zone in Minuten östlich von UTC (westlich: 0x8000 | Minuten).
    public static func uhr(seq: UInt8, jetzt: Date, zone: TimeZone = .current) -> [UInt8] {
        let t = UInt32(jetzt.timeIntervalSince1970)
        let min = zone.secondsFromGMT(for: jetzt) / 60
        let z = UInt16(min >= 0 ? min : 0x8000 | -min)
        return rahmen(befehl: 0xB3, [seq, 0x07, 0x01, 0x01, UInt8(t >> 24), UInt8(t >> 16 & 0xFF), UInt8(t >> 8 & 0xFF),
                                     UInt8(t & 0xFF), UInt8(z >> 8), UInt8(z & 0xFF), 0x00])
    }

    /// Quittung einer Statusmeldung 0x20 (deren erstes Nutzlast-Byte ist die Sequenznummer).
    public static func quittung(statusSeq: UInt8) -> [UInt8] { rahmen(befehl: 0xB0, [statusSeq, 0x01]) }

    /// Ergebnis 0x25 (Offsets im ganzen Rahmen, alles BE): [7..10] Gewicht /100, [12..21] fünf Widerstände 20 kHz /10
    /// (Rumpf, linker Arm, rechter Arm, linkes Bein, rechtes Bein), [22..31] dieselben bei 100 kHz, [32] Profilplatz,
    /// [33..34] Fett /10, [35..36] BMI /10 (an einer echten Waage belegt), [37..38] Skelettmuskel % /10, [39..40] Viszeralfett.
    static func ergebnis(_ n: [UInt8], jetzt: Date) -> WaagenErgebnis? {
        let f = [0x55, 0xAA, 0x25, 0x00, UInt8(n.count)] + n
        guard f.count >= 40 else { return nil }
        func u16(_ i: Int) -> Int { Int(f[i]) << 8 | Int(f[i + 1]) }
        let kg = Double(Int(f[7]) << 24 | Int(f[8]) << 16 | Int(f[9]) << 8 | Int(f[10])) / 100
        guard kg > 0 else { return nil }
        let r20 = stride(from: 12, to: 22, by: 2).map { Double(u16($0)) / 10 }
        let r100 = stride(from: 22, to: 32, by: 2).map { Double(u16($0)) / 10 }
        let fett = Double(u16(33)) / 10, muskel = Double(u16(37)) / 10, visz = u16(39)
        return WaagenErgebnis(zeit: jetzt, gewichtKg: kg,
                              impedanz20: r20.contains { $0 > 0 } ? r20 : nil,
                              impedanz100: r100.contains { $0 > 0 } ? r100 : nil,
                              koerperfettWaage: fett > 0 && fett < 75 ? fett : nil,
                              skelettmuskelProzent: muskel > 0 && muskel < 90 ? muskel : nil,
                              viszeralfett: visz > 0 && visz < 60 ? visz : nil)
    }

    public struct Rahmen: Equatable, Sendable {
        public var befehl: UInt8
        public var nutzlast: [UInt8]
    }

    public static func pruefsumme(_ bytes: [UInt8]) -> UInt8 { UInt8(bytes.reduce(0) { $0 + Int($1) } & 0xFF) }

    public static func rahmen(befehl: UInt8, _ nutzlast: [UInt8]) -> [UInt8] {
        let b: [UInt8] = [0x55, 0xAA, befehl, 0x00, UInt8(nutzlast.count)] + nutzlast
        return b + [pruefsumme(b)]
    }

    static func kg(_ p: [UInt8]) -> Double? {
        guard p.count >= 4 else { return nil }
        let t = p.suffix(4).reduce(0) { $0 << 8 | Int($1) }
        return t > 0 ? Double(t) / 100 : nil
    }

    public static func deute(_ r: Rahmen, jetzt: Date = Zeitgeber.jetzt) -> WaagenProtokoll.Meldung {
        switch r.befehl {
        case 0x21: kg(r.nutzlast).map { .live(kg: $0) } ?? .sonstiges(typ: r.befehl)
        case 0x24: kg(r.nutzlast).map { .ergebnis(WaagenErgebnis(zeit: jetzt, gewichtKg: $0)) } ?? .sonstiges(typ: r.befehl)
        case 0x25: ergebnis(r.nutzlast, jetzt: jetzt).map { .ergebnis($0) } ?? .sonstiges(typ: r.befehl)
        default: .sonstiges(typ: r.befehl)
        }
    }

    public struct Zusammensetzer: Sendable {
        var puffer: [UInt8] = []
        public init() {}
        public mutating func leeren() { puffer.removeAll() }

        public mutating func hinzu(_ daten: [UInt8]) -> [Rahmen] {
            puffer += daten
            var fertig: [Rahmen] = []
            while puffer.count >= 6 {
                guard puffer[0] == 0x55, puffer[1] == 0xAA else { puffer.removeFirst(); continue }
                let gesamt = 5 + Int(puffer[4]) + 1
                guard puffer.count >= gesamt else { break }
                let teil = Array(puffer[0..<(gesamt - 1)])
                if pruefsumme(teil) == puffer[gesamt - 1] {
                    fertig.append(Rahmen(befehl: puffer[2], nutzlast: Array(puffer[5..<(gesamt - 1)])))
                    puffer.removeFirst(gesamt)
                } else {
                    puffer.removeFirst()
                }
            }
            return fertig
        }
    }
}
