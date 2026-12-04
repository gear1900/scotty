import Foundation
import Security

/// „Alle Daten löschen“ (Ich › Daten und KI): Scotty danach wie frisch installiert.
///
/// Was weg ist: alle Dateien der App (Application Support, Caches, Documents, tmp), der Ordner der App-Gruppe
/// (Widgets, Sperrbildschirm-Kamera), alle Einstellungen (`UserDefaults` der App, der App-Gruppe und der Beispieldaten)
/// und der Tresor-Schlüssel im Schlüsselbund (auch im iCloud-Schlüsselbund). Mitteilungen, Wecker und
/// Live-Aktivitäten räumt die Oberfläche ab (`system`), weil AlarmKit und ActivityKit dort leben.
///
/// Der Tresor-Ordner wird nur auf ausdrücklichen Wunsch geleert, und dann nur Scottys eigene Dateien
/// (`tresor.json` und `*.tresor`); fremde Dateien im Ordner bleiben. Er kann die einzige Sicherung sein.
///
/// Weil die laufende App nach dem Löschen noch Dinge im Speicher hält (Band, Waage, Auswertung), merkt sich
/// `ausfuehren` einen zweiten Durchgang: Beim nächsten Start räumt `nachholenFallsNoetig` noch einmal ab, bevor
/// irgendetwas gelesen wird. Was die alte Sitzung bis dahin noch geschrieben hat, ist damit auch weg.
@MainActor
public enum AlleDatenLoeschen {
    /// Merker in `UserDefaults.standard` für den zweiten Durchgang beim nächsten Start.
    public static let nachholenSchluessel = "alleDatenLoeschen.nachholen"

    /// Wo Scotty etwas ablegt. In der App `Orte.app`, in Tests eigene Ordner und Domänen.
    public struct Orte: Sendable {
        /// Ordner, deren Inhalt ganz entfernt wird (der Ordner selbst bleibt).
        public var ordner: [URL]
        /// Ordner der App-Gruppe: alles bis auf `Library/Preferences` (die Einstellungen gehen über `domaenen`).
        public var gruppenOrdner: URL?
        /// `UserDefaults`-Domänen, die ganz entfernt werden (Bundle-ID, App-Gruppe, Beispieldaten).
        public var domaenen: [String]
        /// Domäne, in der der Merker für den zweiten Durchgang steht.
        public var merkerDomaene: String?

        public init(ordner: [URL], gruppenOrdner: URL? = nil, domaenen: [String], merkerDomaene: String?) {
            self.ordner = ordner; self.gruppenOrdner = gruppenOrdner; self.domaenen = domaenen; self.merkerDomaene = merkerDomaene
        }

        /// Die Orte der echten App.
        public static func app(gruppe: String = "group.de.jopfattheicher.scotty",
                               bundleId: String = Bundle.main.bundleIdentifier ?? "de.jopfattheicher.scotty") -> Orte {
            let fm = FileManager.default
            var ordner: [URL] = [.applicationSupportDirectory, .cachesDirectory, .documentDirectory]
                .compactMap { fm.urls(for: $0, in: .userDomainMask).first }
            ordner.append(fm.temporaryDirectory)
            // Gespeicherte Antworten von Open Food Facts (URLSession).
            if let lib = fm.urls(for: .libraryDirectory, in: .userDomainMask).first {
                ordner.append(lib.appendingPathComponent("HTTPStorages", isDirectory: true))
            }
            return Orte(ordner: ordner, gruppenOrdner: fm.containerURL(forSecurityApplicationGroupIdentifier: gruppe),
                        domaenen: [bundleId, gruppe, "scotty.demo"], merkerDomaene: bundleId)
        }
    }

    /// Was gelöscht wurde, für die Rückmeldung in der Oberfläche.
    public struct Bericht: Sendable, Equatable {
        public var dateien = 0
        public var tresorDateien = 0
        public var domaenen = 0
        public var schluesselGeloescht = false
        public var fehler: [String] = []
        public init() {}
    }

    /// Entfernt Scottys Tresor-Schlüssel (alle Konten des Dienstes, auch synchronisierte).
    public static let schluesselbundLeeren: @Sendable () -> Bool = {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: TresorSchluessel.dienst,
                                kSecAttrSynchronizable as String: kSecAttrSynchronizableAny]
        let s = SecItemDelete(q as CFDictionary)
        return s == errSecSuccess || s == errSecItemNotFound
    }

    /// Alles löschen. Reihenfolge: Tresor-Ordner (braucht noch das gemerkte Bookmark), System (Mitteilungen,
    /// Wecker), Schlüssel, Dateien, Einstellungen, zuletzt der Merker für den zweiten Durchgang.
    /// - Parameters:
    ///   - tresorOrdner: nur, wenn der Nutzer den Tresor-Ordner ausdrücklich mitlöschen will.
    ///   - system: räumt Mitteilungen, Wecker, Live-Aktivitäten und Widgets ab (Oberfläche).
    ///   - schluessel: entfernt den Tresor-Schlüssel; `true` = weg oder nie da gewesen.
    public static func ausfuehren(orte: Orte = .app(), tresorOrdner: URL? = nil,
                                  system: @MainActor () async -> Void = {},
                                  schluessel: () -> Bool = schluesselbundLeeren) async -> Bericht {
        var b = Bericht()
        if let tresorOrdner {
            let zugriff = tresorOrdner.startAccessingSecurityScopedResource()
            let (zahl, fehler) = tresorLeeren(tresorOrdner)
            if zugriff { tresorOrdner.stopAccessingSecurityScopedResource() }
            b.tresorDateien = zahl
            b.fehler += fehler
        }
        await system()
        dateienUndEinstellungen(orte, schluessel: schluessel, bericht: &b)
        if let d = orte.merkerDomaene {
            var merker = UserDefaults.standard.persistentDomain(forName: d) ?? [:]
            merker[nachholenSchluessel] = true
            UserDefaults.standard.setPersistentDomain(merker, forName: d)
        }
        return b
    }

    /// Zweiter Durchgang beim Start (vor allem anderen aufrufen). `true`, wenn er lief; dann soll die Oberfläche
    /// auch Mitteilungen und Wecker noch einmal abräumen.
    @discardableResult
    public static func nachholenFallsNoetig(orte: Orte = .app(),
                                            schluessel: () -> Bool = schluesselbundLeeren) -> Bool {
        guard let d = orte.merkerDomaene,
              UserDefaults.standard.persistentDomain(forName: d)?[nachholenSchluessel] as? Bool == true else { return false }
        var b = Bericht()
        dateienUndEinstellungen(orte, schluessel: schluessel, bericht: &b)
        UserDefaults.standard.removePersistentDomain(forName: d)
        return true
    }

    static func dateienUndEinstellungen(_ orte: Orte, schluessel: () -> Bool, bericht b: inout Bericht) {
        b.schluesselGeloescht = schluessel()
        if !b.schluesselGeloescht { b.fehler.append("Der Tresor-Schlüssel ließ sich nicht aus dem Schlüsselbund entfernen.") }
        for o in orte.ordner {
            let (zahl, fehler) = ordnerLeeren(o)
            b.dateien += zahl
            b.fehler += fehler
        }
        if let g = orte.gruppenOrdner {
            let (zahl, fehler) = ordnerLeeren(g, ausser: ["Library"])
            let (zahl2, fehler2) = ordnerLeeren(g.appendingPathComponent("Library", isDirectory: true), ausser: ["Preferences"])
            b.dateien += zahl + zahl2
            b.fehler += fehler + fehler2
        }
        for d in orte.domaenen {
            UserDefaults.standard.removePersistentDomain(forName: d)
            b.domaenen += 1
        }
    }

    /// Entfernt alles in `ordner` (nicht den Ordner selbst). Liefert die Zahl entfernter Einträge und Fehler.
    static func ordnerLeeren(_ ordner: URL, ausser: Set<String> = []) -> (Int, [String]) {
        let fm = FileManager.default
        guard let inhalt = try? fm.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil) else { return (0, []) }
        var zahl = 0
        var fehler: [String] = []
        for url in inhalt {
            if ausser.contains(url.lastPathComponent) { continue }
            do {
                try fm.removeItem(at: url)
                zahl += 1
            } catch {
                fehler.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return (zahl, fehler)
    }

    /// Entfernt nur Scottys Dateien im Tresor-Ordner (`tresor.json`, `*.tresor`) und danach leer gewordene
    /// Unterordner. Fremde Dateien bleiben stehen.
    static func tresorLeeren(_ ordner: URL) -> (Int, [String]) {
        let fm = FileManager.default
        guard let e = fm.enumerator(at: ordner, includingPropertiesForKeys: [.isDirectoryKey], options: []) else {
            return (0, ["Der Tresor-Ordner ist nicht erreichbar."])
        }
        var dateien: [URL] = []
        var unterordner: [URL] = []
        for case let url as URL in e {
            let istOrdner = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            if istOrdner {
                unterordner.append(url)
            } else if url.pathExtension == "tresor" || url.deletingLastPathComponent().standardizedFileURL == ordner.standardizedFileURL
                        && url.lastPathComponent == TresorFormat.infoDatei {
                dateien.append(url)
            }
        }
        var zahl = 0
        var fehler: [String] = []
        for url in dateien {
            do {
                try Dateien.koordiniertLoeschen(url)
                zahl += 1
            } catch {
                fehler.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        // Tiefste zuerst; nur ganz leere Ordner (auch ohne versteckte Dateien) entfernen.
        for url in unterordner.sorted(by: { $0.pathComponents.count > $1.pathComponents.count }) {
            if (try? fm.contentsOfDirectory(atPath: url.path))?.isEmpty == true { try? fm.removeItem(at: url) }
        }
        return (zahl, fehler)
    }
}
