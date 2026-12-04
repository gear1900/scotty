import Foundation

/// Namen der Wochentage, eine Tabelle für Kern und Ansichten (B2). Nummern wie `Calendar.component(.weekday)`:
/// 1 = Sonntag … 7 = Samstag. Außerhalb von 1 … 7 gibt es keinen Namen (leer bzw. `nil`).
public enum Wochentage {
    /// Montag zuerst (Reihenfolge in Auswahl, Wecker, Kalender, Wochenrückblick).
    public static let reihenfolge = [2, 3, 4, 5, 6, 7, 1]

    private static let namen: [(kennung: String, kurz: String, lang: String)] = [
        ("so", "So", "Sonntag"), ("mo", "Mo", "Montag"), ("di", "Di", "Dienstag"), ("mi", "Mi", "Mittwoch"),
        ("do", "Do", "Donnerstag"), ("fr", "Fr", "Freitag"), ("sa", "Sa", "Samstag"),
    ]

    private static func eintrag(_ nummer: Int) -> (kennung: String, kurz: String, lang: String)? {
        (1...7).contains(nummer) ? namen[nummer - 1] : nil
    }

    /// „mo“: Schlüssel im Wochenplan (`wochenplan`) und im Übungskatalog.
    public static func kennung(_ nummer: Int) -> String { eintrag(nummer)?.kennung ?? "" }

    /// „mo“ für den Tag, auf den `datum` im Kalender fällt.
    public static func kennung(_ datum: Date, kalender: Calendar) -> String {
        kennung(kalender.component(.weekday, from: datum))
    }

    /// „Mo“
    public static func kurz(_ nummer: Int) -> String { eintrag(nummer)?.kurz ?? "" }

    /// „Montag“ (auch für VoiceOver: „Mo“ klingt vorgelesen nach nichts).
    public static func lang(_ nummer: Int) -> String { eintrag(nummer)?.lang ?? "" }

    /// „montags“
    public static func adverb(_ nummer: Int) -> String? { eintrag(nummer).map { $0.lang.lowercased() + "s" } }

    /// Kurznamen in der Reihenfolge ab Montag: „Mo“ … „So“.
    public static var kurzAbMontag: [String] { reihenfolge.map(kurz) }
}
