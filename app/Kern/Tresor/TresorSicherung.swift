import Foundation

/// Was der Tresor zusätzlich zur Ablage mitnimmt, damit eine Wiederherstellung vollständig ist.
///
/// Die Ablage (`Eingang/`, `Geraet/`, `Gesundheit/` …) reicht nicht: Einstellungen (gekoppeltes Band und Waage, Studio,
/// Wecker, gelernte Übungsnamen …) stehen in `UserDefaults`, das Geräte- und Text-Gedächtnis in eigenen Dateien. Vor
/// jedem Spiegeln legt Scotty darum `Sicherung/` in die Ablage; der Spiegel nimmt den Ordner wie jeden anderen mit.
///
/// - `Sicherung/einstellungen.plist`: die Einstellungen der App als Property List, ohne die Schlüssel, die nur auf
///   diesem Gerät gelten (`ausgeschlossen`).
/// - `Sicherung/geraete.json`, `Sicherung/texte.json`: Kopien der Gedächtnis-Dateien.
///
/// Andere Programme (zum Beispiel ein Export aus einer anderen App) dürfen dieselben Dateien schreiben; `TresorWiederherstellung`
/// liest sie.
public enum TresorSicherung {
    public static let ordner = "Sicherung"
    public static let einstellungenPfad = "Sicherung/einstellungen.plist"
    public static let geraetePfad = "Sicherung/geraete.json"
    public static let textePfad = "Sicherung/texte.json"

    /// Schlüssel, die nie in die Sicherung gehen und bei einer Wiederherstellung nie gesetzt werden: Zugang zum
    /// Tresor, Betriebsart, Prüfsummen von Dateien (gehören zu diesem Gerät), Bluetooth-Kennungen des Polar-SDK
    /// (je Gerät vergeben) und der Merker von „Alle Daten löschen“.
    public static func ausgeschlossen(_ schluessel: String) -> Bool {
        let genau: Set<String> = [
            TresorSpiegel.bookmarkSchluessel, TresorSpiegel.ordnerNameSchluessel, "tresorZugestimmt", "betriebsart",
            "alleDatenLoeschen.nachholen", TresorWiederherstellung.ergebnisSchluessel,
        ]
        if genau.contains(schluessel) { return true }
        if schluessel.hasSuffix("Signatur") || schluessel.hasSuffix("Signaturen") { return true }
        let vorsilben = ["polar.ble.", "Apple", "NS", "AK", "com.apple.", "WebKit", "PK", "INNext"]
        return vorsilben.contains { schluessel.hasPrefix($0) }
    }

    /// Die Einstellungen einer Domäne ohne ausgeschlossene Schlüssel.
    public static func einstellungen(domaene: String, defaults: UserDefaults = .standard) -> [String: Any] {
        (defaults.persistentDomain(forName: domaene) ?? [:]).filter { !ausgeschlossen($0.key) }
    }

    /// Schreibt `Sicherung/` in die Ablage, aber nur Dateien, deren Inhalt sich geändert hat (sonst spiegelt der
    /// Tresor bei jedem Lauf neu).
    /// - Parameters:
    ///   - documents: Wurzel der Ablage (`Ablageort.documents`).
    ///   - geraeteDatei, texteDatei: die Gedächtnis-Dateien; fehlen sie, fehlt auch die Kopie.
    @discardableResult
    public static func schreiben(nach documents: URL, domaene: String, defaults: UserDefaults = .standard,
                                 geraeteDatei: URL, texteDatei: URL) -> [String] {
        var fehler: [String] = []
        let werte = einstellungen(domaene: domaene, defaults: defaults)
        let ziel = documents.appendingPathComponent(einstellungenPfad)
        let bisher = (try? Data(contentsOf: ziel)).flatMap {
            try? PropertyListSerialization.propertyList(from: $0, format: nil) as? NSDictionary
        }
        if bisher != (werte as NSDictionary) {
            do {
                let daten = try PropertyListSerialization.data(fromPropertyList: werte, format: .binary, options: 0)
                try Dateien.schreibeAtomar(daten, nach: ziel)
            } catch {
                fehler.append("\(einstellungenPfad): \(error.localizedDescription)")
            }
        }
        for (quelle, pfad) in [(geraeteDatei, geraetePfad), (texteDatei, textePfad)] {
            let z = documents.appendingPathComponent(pfad)
            guard let daten = try? Data(contentsOf: quelle) else { continue }
            if let dort = try? Data(contentsOf: z), dort == daten { continue }
            do { try Dateien.schreibeAtomar(daten, nach: z) } catch { fehler.append("\(pfad): \(error.localizedDescription)") }
        }
        return fehler
    }
}
