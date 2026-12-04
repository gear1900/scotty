import Foundation

/// Die Adressen, die Scotty nach außen nennt (Über Scotty, „Weiteres Gerät anfragen“). Nur hier eintragen.
///
/// PLATZHALTER: Datenschutz, Support und Support-Mail folgen mit der eigenen Domain. Solange hier eine Adresse auf
/// `.invalid` endet, scheitert der Release-Build (Bauschritt „Platzhalter-Adressen prüfen“ in `project.yml`);
/// Debug-Builds und Tests laufen weiter.
public enum Adressen {
    /// Datenschutzerklärung (Website, Seite `/datenschutz/`).
    public static let datenschutz = URL(string: "https://scotty.example.invalid/datenschutz/")!
    /// Hilfe und Kontakt (Website, Seite `/support/`).
    public static let support = URL(string: "https://scotty.example.invalid/support/")!
    /// Support-Mail, auch Empfänger von „Weiteres Gerät anfragen“.
    public static let supportMail = "support@scotty.example.invalid"

    /// Steht noch irgendwo ein Platzhalter? (`.invalid` ist nach RFC 2606 nie eine echte Domain.)
    public static var enthaeltPlatzhalter: Bool {
        [datenschutz.host ?? "", support.host ?? "", supportMail].contains { istPlatzhalter($0) }
    }

    static func istPlatzhalter(_ adresse: String) -> Bool {
        let a = adresse.lowercased()
        return a.hasSuffix(".invalid") || a.contains(".invalid/") || a.isEmpty
    }

    public static var supportMailURL: URL? { URL(string: "mailto:\(supportMail)") }
}
