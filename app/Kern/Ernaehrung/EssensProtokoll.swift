import Foundation

/// Mitschrift eines Laufs der Essens-Kette: was gelesen und gefragt wurde, was zurückkam, wie lange es dauerte.
/// Läuft nur mit, wenn jemand sie einschaltet (`EssensProtokoll.$aktuell.withValue(p) { … }`), z. B. der Prüfstand;
/// sonst kostet sie nichts und ändert nichts am Ergebnis.
public final class EssensProtokoll: @unchecked Sendable {
    public struct Schritt: Codable, Hashable, Sendable, Identifiable {
        public var nr: Int
        /// `text` (auf dem Foto gelesen), `modell` (Frage ans Sprachmodell), `regel` (Entscheidung im Code),
        /// `ergebnis`, `fehler`
        public var art: String
        public var was: String
        public var eingabe: String?
        public var ausgabe: String?
        public var sekunden: Double?
        public var id: Int { nr }
    }

    /// Mitschrift des laufenden Aufrufs; Kindaufgaben (Frist, Modell) erben sie.
    @TaskLocal public static var aktuell: EssensProtokoll?

    private let schloss = NSLock()
    private var liste: [Schritt] = []
    private let beiSchritt: (@Sendable (Schritt) -> Void)?

    /// `beiSchritt` meldet jeden Schritt sofort (für die Live-Anzeige).
    public init(beiSchritt: (@Sendable (Schritt) -> Void)? = nil) { self.beiSchritt = beiSchritt }

    public var schritte: [Schritt] { schloss.withLock { liste } }

    public func notiere(_ art: String, _ was: String, eingabe: String? = nil, ausgabe: String? = nil,
                        sekunden: Double? = nil) {
        let s: Schritt = schloss.withLock {
            let s = Schritt(nr: liste.count + 1, art: art, was: was, eingabe: eingabe, ausgabe: ausgabe,
                            sekunden: sekunden.map { ($0 * 100).rounded() / 100 })
            liste.append(s)
            return s
        }
        beiSchritt?(s)
    }

    /// In die laufende Mitschrift schreiben (ohne Mitschrift passiert nichts).
    public static func notiere(_ art: String, _ was: String, eingabe: String? = nil, ausgabe: String? = nil,
                               sekunden: Double? = nil) {
        aktuell?.notiere(art, was, eingabe: eingabe, ausgabe: ausgabe, sekunden: sekunden)
    }

    public static var laeuft: Bool { aktuell != nil }
}

extension ErkannterBestandteil {
    /// Eine Zeile für die Mitschrift, mit allen Feldern, wie das Modell sie geliefert hat.
    var protokollZeile: String {
        "name=\(name) | marke=\(marke ?? "") | sorte=\(sorte ?? "") | packung=\(istPackung) | "
            + "menge=\(menge.map { String(Int($0.rounded())) } ?? "–") \(einheit) | getraenk=\(istGetraenk)"
            + (anteil.map { " | anteil=\(Int($0)) %" } ?? "")
    }
}
