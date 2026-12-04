import Foundation

/// Zahlen als deutscher Text, alle Formate an einer Stelle (B5). Wer eine Zahl anzeigt oder in einen Satz schreibt,
/// nimmt eine dieser Formen.
///
/// Eine Form überall (F39, Entscheid 1.12.): Tausenderpunkt („1.234 kcal“), Komma, kaufmännisch gerundet an der
/// Dezimalschreibweise (0,25 → „0,3“, 52,25 → „52,3“, 2,5 → „3“), knapp unter null wird „0“ (nie „-0“). Gewicht im
/// Training mit höchstens einer Nachkommastelle („52,3 kg“, „50 kg“), Liter ohne „,0“ („2 l“, „2,2 l“).
///
/// Nicht hier: Widgets und Uhr sehen den Kern nicht und haben eigene kleine Helfer (`widgetZahl` in
/// `GeteiltWidgets/WidgetDaten.swift`, `zahl` in `Steuerung/ScottyWidgets.swift`, die Uhr in `ScottyWatch/Ansichten.swift`);
/// die Fragen an Claude schreiben Zahlen bewusst mit Punkt, Wortlaut wie in der Messung (`ClaudeKontrolle.zuordnungFrage`).
public enum Zahlformat {
    static let deutsch = Locale(identifier: "de_DE")

    /// Die eine Schreibweise: `min`…`max` Nachkommastellen, Tausenderpunkt, kaufmännisch gerundet, ohne „-0“.
    static func text(_ x: Double, min: Int, max: Int) -> String {
        let t = x.formatted(.number.precision(.fractionLength(min...max)).rounded(rule: .toNearestOrAwayFromZero)
            .locale(deutsch))
        // Auf null gerundet bleibt kein Minus stehen („-0“, „-0,0“).
        if t.hasPrefix("-"), !t.contains(where: { ("1"..."9").contains($0) }) { return String(t.dropFirst()) }
        return t
    }

    /// Höchstens `stellen` Nachkommastellen: 1234,5 → „1.234,5“, 52,0 → „52“.
    public static func zahl(_ x: Double, stellen: Int = 0) -> String { text(x, min: 0, max: stellen) }

    /// Genau `stellen` Nachkommastellen: 77 → „77,0“ (Körpergewicht der Waage, Körperfett).
    public static func fest(_ x: Double, stellen: Int = 1) -> String { text(x, min: stellen, max: stellen) }

    /// Ganze Zahl: 1850 → „1.850“, 2,5 → „3“, −0,4 → „0“.
    public static func ganz(_ x: Double) -> String { zahl(x) }

    /// Gewicht im Training, höchstens eine Nachkommastelle: 52,25 → „52,3“, 50 → „50“.
    public static func gewicht(_ kg: Double) -> String { zahl(kg, stellen: 1) }

    /// Milliliter als Liter, höchstens eine Nachkommastelle: 2150 → „2,2“, 2000 → „2“.
    public static func liter(_ ml: Double) -> String { zahl(ml / 1000, stellen: 1) }
}
