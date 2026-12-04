import Foundation

/// Zeitformate und Satz-Kurzfassungen für die Oberfläche (deutsch). Zahlen: `Zahlformat`. Liegt im Kern, damit die
/// Rechnungen der Seiten ihre Texte selbst bauen können (B10); getestet in `OberflaecheTests` (`FormateTests`).
enum Formate {
    static func uhrzeit(_ d: Date) -> String {
        d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "de_DE")))
    }

    /// „gerade eben“ / „vor 1 Minute“ / „vor 12 Minuten“ / „vor 2 Stunden“ – für die Leiste „Letztes Foto“.
    static func vorZeit(_ d: Date, jetzt: Date = Zeitgeber.jetzt) -> String {
        let s = max(0, jetzt.timeIntervalSince(d))
        if s < 60 { return "gerade eben" }
        let minuten = Int(s / 60)
        if minuten < 60 { return minuten == 1 ? "vor 1 Minute" : "vor \(minuten) Minuten" }
        let stunden = Int(s / 3600)
        return stunden == 1 ? "vor 1 Stunde" : "vor \(stunden) Stunden"
    }

    /// Kurzfassung von Sätzen: „5 × 8 mit 52,5 kg“, „5 × 10 mit Körpergewicht“, „5 Sätze: 12, 11, 10, 9, 8 mit 25 kg“,
    /// „4 Sätze, bis 55 kg“; Gewicht `nil` (Vertrag 1.2): „… Gewicht laut Foto“.
    static func saetze(_ liste: [Satz]) -> String {
        guard let erster = liste.first else { return "Keine Sätze" }
        let gewichte = liste.map(\.gewichtKg)
        let gleichesGewicht = gewichte.allSatisfy { $0 == erster.gewichtKg }
        func gewichtText(_ g: Double?) -> String {
            guard let g else { return "Gewicht laut Foto" }
            return g == 0 ? "mit Körpergewicht" : "mit \(Zahlformat.gewicht(g)) kg"
        }
        if gleichesGewicht {
            if liste.allSatisfy({ $0.wiederholungen == erster.wiederholungen }) {
                return "\(liste.count) × \(erster.wiederholungen) \(gewichtText(erster.gewichtKg))"
            }
            let wdh = liste.map { String($0.wiederholungen) }.joined(separator: ", ")
            return "\(liste.count) \(liste.count == 1 ? "Satz" : "Sätze"): \(wdh) \(gewichtText(erster.gewichtKg))"
        }
        let maxGewicht = gewichte.compactMap { $0 }.max() ?? 0
        let wort = liste.count == 1 ? "Satz" : "Sätze"
        return maxGewicht == 0
            ? "\(liste.count) \(wort) mit Körpergewicht"
            : "\(liste.count) \(wort), bis \(Zahlformat.gewicht(maxGewicht)) kg"
    }

    /// „Heute, 12:20“ / „Gestern, 18:10“ / „Mo. 16.11., 18:10“
    static func zeitpunkt(_ d: Date, jetzt: Date = Zeitgeber.jetzt) -> String {
        let k = Calendar.current
        if k.isDate(d, inSameDayAs: jetzt) { return "Heute, \(uhrzeit(d))" }
        if let g = k.date(byAdding: .day, value: -1, to: jetzt), k.isDate(d, inSameDayAs: g) { return "Gestern, \(uhrzeit(d))" }
        let tag = d.formatted(.dateTime.weekday(.abbreviated).day().month(.twoDigits).locale(Locale(identifier: "de_DE")))
        return "\(tag), \(uhrzeit(d))"
    }

    /// Zeitpunkt mitten im Satz: „heute um 12:20“, „gestern um 21:58“, „Mo. 16.11. um 18:10“.
    static func imSatz(_ d: Date) -> String {
        let k = Calendar.current
        if k.istHeute(d) { return "heute um \(uhrzeit(d))" }
        if k.istGestern(d) { return "gestern um \(uhrzeit(d))" }
        return "\(tagKurz(d)) um \(uhrzeit(d))"
    }

    /// „Mittwoch, 18. November“
    static func tagLang(_ d: Date) -> String {
        d.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "de_DE")))
    }

    /// „Mo. 16.11.“ (so schreibt Apple den kurzen Wochentag auf Deutsch, ohne Komma)
    static func tagKurz(_ d: Date) -> String {
        d.formatted(.dateTime.weekday(.abbreviated).day().month(.twoDigits).locale(Locale(identifier: "de_DE")))
    }

    /// „16. Nov.“
    static func tagMonat(_ d: Date) -> String {
        d.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "de_DE")))
    }
}
