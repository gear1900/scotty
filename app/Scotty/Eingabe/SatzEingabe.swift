import Foundation

/// Text des Sätze-Knopfs (Leiste, Vorschau, Detail): „Sätze eintragen“, „Sätze ergänzen (2)“ (weniger als 5),
/// „Sätze ändern“.
enum SaetzeKnopf {
    static func titel(_ training: TrainingsAngabe?) -> String {
        guard let t = training, !t.saetze.isEmpty else { return "Sätze eintragen" }
        return t.saetze.count < OffeneUebung.standardSaetze ? "Sätze ergänzen (\(t.saetze.count))" : "Sätze ändern"
    }
}
