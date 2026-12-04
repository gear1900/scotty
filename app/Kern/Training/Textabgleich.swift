import Foundation

/// Text auf Trainingsfotos (A9): Abgleich mit dem Katalog, markante Stücke zum Lernen, Hantel-Aufdruck.
/// Rein und getestet.
public enum Textabgleich {
    // MARK: Normalisieren

    /// Wörter in der Form `Textform.ascii`.
    static func woerter(_ s: String) -> [String] {
        Textform.ascii(s).split(separator: " ").map(String.init)
    }

    /// Kleiner Tippfehler-Abstand (Levenshtein), für OCR-Fehler wie „PULLD0WN“.
    static func abstand(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var vorher = Array(0...y.count)
        for i in 1...x.count {
            var jetzt = [i] + Array(repeating: 0, count: y.count)
            for j in 1...y.count {
                jetzt[j] = min(vorher[j] + 1, jetzt[j - 1] + 1, vorher[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
            }
            vorher = jetzt
        }
        return vorher[y.count]
    }

    /// Wort passt (gleich, Teilwort ab 5 Zeichen, oder ≤ 1 Fehler ab 5 Zeichen, ≤ 2 ab 9).
    static func passt(_ wort: String, _ ziel: String) -> Bool {
        if wort == ziel { return true }
        if ziel.count >= 5, wort.count >= ziel.count, wort.contains(ziel) { return true }
        guard ziel.count >= 5, abs(wort.count - ziel.count) <= 2 else { return false }
        return abstand(wort, ziel) <= (ziel.count >= 9 ? 2 : 1)
    }

    // MARK: Katalog-Abgleich

    /// Synonyme (deutsch/englisch) je Katalog-Übung, normalisiert gesucht. Schlüssel = Katalogname.
    public static let synonyme: [String: [String]] = [
        "Latziehen": ["lat pulldown", "lat pull down", "pulldown", "lat zug", "latzug"],
        "Latziehen eng": ["close grip pulldown", "narrow pulldown"],
        "Rudern am Kabel": ["seated row", "cable row", "low row", "rudern sitzend", "seilzug rudern"],
        "Beinpresse": ["leg press", "beinpresse"],
        "Brustpresse": ["chest press", "brustpresse"],
        "Klimmzüge unterstützt": ["assisted chin", "assisted chin dip", "chin dip assist", "assisted pull up", "klimmzughilfe"],
        "Dips unterstützt": ["assisted dip", "chin dip assist"],
        "Beinstrecker": ["leg extension"],
        "Beinbeuger": ["leg curl", "seated leg curl", "lying leg curl"],
        "Schulterpresse": ["shoulder press"],
        "Butterfly": ["pec fly", "pec deck", "rear delt pec fly"],
        "Reverse Butterfly": ["rear delt", "rear delt fly"],
        "Rückenstrecker": ["back extension", "lower back"],
        "Bauchmaschine": ["abdominal", "ab crunch", "abdominal crunch"],
        "Adduktoren": ["adductor", "hip adduction"],
        "Abduktoren": ["abductor", "hip abduction"],
        "Wadenheben": ["calf raise", "calf"],
        "Bizepsmaschine": ["biceps curl", "bicep curl", "arm curl"],
        "Trizepsmaschine": ["triceps extension", "tricep extension", "triceps press"],
        "Kabelzug-Fliegende": ["cable crossover", "crossover"],
        "Kniebeuge": ["squat"],
        "Hackenschmidt": ["hack squat"],
    ]

    /// Katalog-Treffer aus Textzeilen: Übung → Stärke 0…1 (alle Wörter eines Namens/Synonyms gefunden = 1).
    public static func katalogTreffer(_ zeilen: [String], katalog: [KatalogUebung]) -> [String: Double] {
        let text = zeilen.flatMap(woerter)
        guard !text.isEmpty else { return [:] }
        var aus: [String: Double] = [:]
        for k in katalog {
            let namen = [k.uebung] + (synonyme.first { Uebungsname.gleich($0.key, k.uebung) }?.value ?? [])
            for n in namen {
                let ziel = woerter(n).filter { $0.count >= 3 }
                guard !ziel.isEmpty else { continue }
                // Mehrteilige Namen zusammengeschrieben erlauben („LATPULLDOWN“).
                let zusammen = ziel.joined()
                let gefunden = ziel.allSatisfy { z in text.contains { passt($0, z) } }
                    || (zusammen.count >= 8 && text.contains { passt($0, zusammen) })
                if gefunden { aus[k.uebung] = max(aus[k.uebung] ?? 0, ziel.count >= 2 || zusammen.count >= 8 ? 1 : 0.7) }
            }
        }
        return aus
    }

    // MARK: Lernen

    /// Allerweltswörter, die nichts über die Übung sagen.
    static let stoppwoerter: Set<String> = [
        "warning", "warnung", "achtung", "caution", "attention", "danger", "kg", "lbs", "lb", "max", "min", "the", "and",
        "der", "die", "das", "und", "mit", "for", "use", "only", "nur", "made", "in", "of", "to", "not", "do", "no",
        "nicht", "fitness", "fitnes", "gym", "studio", "sport", "sports", "push", "pull", "start", "stop", "seat", "sitz",
        // Hersteller stehen auf vielen Geräten (A9: „MATRIX“ auf Klimmzugstange UND Kabelrudern) – sagen nichts.
        "matrix", "technogym", "life", "precor", "cybex", "nautilus", "hammer", "strength", "gym80", "eleiko",
        "startrac", "star", "trac", "panatta", "concept2", "keiser", "johnson", "horizon", "kettler", "milon", "egym",
    ]

    /// Markante Textstücke eines Fotos: Wörter ab 3 Buchstaben (ohne Stoppwörter, ohne reine Zahlen), dazu
    /// Modell-/Gerätenummern (Buchstaben + Ziffern gemischt, z. B. „g7s33“). Höchstens 12.
    public static func markanteStuecke(_ zeilen: [String]) -> [String] {
        var aus: [String] = []
        for w in zeilen.flatMap(woerter) {
            let buchstaben = w.filter(\.isLetter).count
            let ziffern = w.filter(\.isNumber).count
            // Modellnummer: beginnt mit einem Buchstaben („s33“, „g7s33“). Zahl + Buchstaben („55k“, „115c“, „10ibs“)
            // sind Stapel-Beschriftungen bzw. Lesefehler.
            let modell = buchstaben >= 1 && ziffern >= 1 && w.count >= 3 && (w.first?.isLetter ?? false)
            guard modell || (ziffern == 0 && w.count >= 3), !stoppwoerter.contains(w), !aus.contains(w) else { continue }
            aus.append(w)
        }
        return Array(aus.prefix(12))
    }

    /// Gelernte Treffer: Übung → Stärke 0…1. Ein Stück zählt umso mehr, je eindeutiger es zu einer Übung gehört
    /// (die Marke „matrix“ auf vielen Geräten zählt kaum).
    public static func gelernteTreffer(_ stuecke: [String], gelernt: [String: [String: Int]]) -> [String: Double] {
        var aus: [String: Double] = [:]
        for s in Set(stuecke) {
            guard let je = gelernt[s] else { continue }
            let summe = Double(je.values.reduce(0, +))
            for (uebung, n) in je {
                let anteil = Double(n) / summe
                // nur eindeutige Stücke (≥ 70 % bei einer Übung) sind ein starker Hinweis
                guard anteil >= 0.7 else { continue }
                // ein einziges Beispiel ist noch kein Beweis (0,45), ab dem dritten voll
                aus[uebung] = min(1, (aus[uebung] ?? 0) + anteil * min(1, Double(n) * 0.45))
            }
        }
        return aus
    }

    // MARK: Hantel-Aufdruck

    /// Gewicht vom Foto (Hantel-Aufdruck „12,5 kg“): nur wenn genau EIN kg-Wert vorkommt (ein Gewichtsstapel zeigt
    /// viele Werte – dort wird nichts geraten).
    public static func hantelGewicht(_ zeilen: [String]) -> Double? {
        var werte = Set<Double>()
        let muster = /([0-9]{1,2}(?:[.,][0-9]{1,2})?)\s?kg\b/.ignoresCase()
        for z in zeilen {
            for m in z.matches(of: muster) {
                if let x = Double(m.1.replacingOccurrences(of: ",", with: ".")), x > 0, x <= 60 { werte.insert(x) }
            }
        }
        return werte.count == 1 ? werte.first : nil
    }
}

/// Gelernte Reihenfolge der Übungen (A9, rein, getestet).
public enum Reihenfolge {
    public struct Einheit: Sendable, Equatable {
        public var tag: Date
        public var uebungen: [String]
        public init(tag: Date, uebungen: [String]) { self.tag = tag; self.uebungen = uebungen }
    }

    /// Wahrscheinlichkeiten je Übung für die nächste: Nachfolger der zuletzt abgeschlossenen Übung (gleicher Wochentag
    /// zählt doppelt), sonst die typische n-te Übung des Wochentags. Heute schon gemachte fallen weg.
    public static func vorschlag(_ einheiten: [Einheit], wochentag: Int, zuletzt: String?, position: Int,
                                 erledigt: Set<String>, kalender: Calendar = .current) -> [String: Double] {
        var punkte: [String: Double] = [:]
        let schonGemacht = Set(erledigt.map(Uebungsname.schluessel))
        func zaehle(_ u: String, _ w: Double) {
            guard !schonGemacht.contains(Uebungsname.schluessel(u)) else { return }
            punkte[u, default: 0] += w
        }
        for e in einheiten {
            let gleicherTag = kalender.component(.weekday, from: e.tag) == wochentag
            let gewicht = gleicherTag ? 2.0 : 0.5
            if let zuletzt, let i = e.uebungen.firstIndex(where: { Uebungsname.gleich($0, zuletzt) }), i + 1 < e.uebungen.count {
                zaehle(e.uebungen[i + 1], gewicht * 2)
            } else if zuletzt == nil, gleicherTag, position < e.uebungen.count {
                zaehle(e.uebungen[position], gewicht)
            }
        }
        let summe = punkte.values.reduce(0, +)
        guard summe > 0 else { return [:] }
        return punkte.mapValues { $0 / summe }
    }
}
