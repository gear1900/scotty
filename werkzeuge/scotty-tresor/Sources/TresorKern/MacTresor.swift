import CryptoKit
import Foundation
import Security

/// Fehler des Mac-Werkzeugs.
public enum MacFehler: Error, Equatable, LocalizedError {
    case keinTresor(String)
    case pruefwertFalsch(erwartet: String, schluessel: String)
    case keinSchluessel
    case keinOrdner
    case nurRueckmeldung(String)
    case keineDatei(String)
    case keinJSON(String)
    case schluesselbund(Int32)

    public var errorDescription: String? {
        switch self {
        case .keinTresor(let p): "In \(p) liegt kein Scotty-Tresor (tresor.json fehlt oder ist unlesbar)."
        case .pruefwertFalsch(let e, let s): "Der Schlüssel passt nicht zu diesem Tresor (Tresor \(e), Schlüssel \(s))."
        case .keinSchluessel: "Kein Schlüssel im Schlüsselbund. Zuerst `scotty-tresor einrichten` ausführen."
        case .keinOrdner: "Kein Tresor-Ordner gemerkt. Zuerst `scotty-tresor einrichten` ausführen."
        case .nurRueckmeldung(let p): "Schreiben ist nur unter Rueckmeldung/ erlaubt, nicht „\(p)“."
        case .keineDatei(let p): "Datei „\(p)“ gibt es im Tresor nicht."
        case .keinJSON(let p): "„\(p)“ endet auf .json, der Inhalt ist aber kein gültiges JSON."
        case .schluesselbund(let s): "Schlüsselbund-Fehler \(s)."
        }
    }
}

/// Ein Tresor-Ordner am Mac (z. B. iCloud Drive › Scotty). Liest und schreibt nur verschlüsselt;
/// Klartext entsteht nur im Speicher.
public struct MacTresor: Sendable {
    public let ordner: URL

    public init(ordner: URL) { self.ordner = ordner }

    public struct Datei: Equatable, Sendable {
        public var pfad: String
        public var groesse: Int
        public var geaendert: Date?
    }

    /// Liest `tresor.json`.
    public func info() throws -> TresorInfo {
        let url = ordner.appendingPathComponent(TresorFormat.infoDatei)
        guard let d = try? Self.koordiniertLesen(url), let info = try? TresorInfo.lesen(d) else {
            throw MacFehler.keinTresor(ordner.path)
        }
        return info
    }

    /// Prüft, ob der Schlüssel zu diesem Tresor passt.
    public func pruefen(_ schluessel: SymmetricKey) throws {
        let erwartet = try info().pruefwert
        let ist = TresorFormat.pruefwert(schluessel)
        guard erwartet == ist else { throw MacFehler.pruefwertFalsch(erwartet: erwartet, schluessel: ist) }
    }

    /// Alle Dateien im Tresor (relative Klartext-Pfade, ohne `.tresor`), sortiert.
    public func liste() -> [Datei] {
        let fm = FileManager.default
        let basis = ordner.standardizedFileURL.resolvingSymlinksInPath().path
        guard let e = fm.enumerator(at: ordner, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
                                    options: [.skipsHiddenFiles]) else { return [] }
        var ergebnis: [Datei] = []
        for case let url as URL in e {
            let werte = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey])
            guard werte?.isRegularFile == true, url.lastPathComponent.hasSuffix(TresorFormat.endung) else { continue }
            let voll = url.standardizedFileURL.resolvingSymlinksInPath().path
            guard voll.hasPrefix(basis + "/") else { continue }
            let rel = String(voll.dropFirst(basis.count + 1).dropLast(TresorFormat.endung.count))
            guard let p = try? TresorFormat.normalisiert(rel) else { continue }
            ergebnis.append(Datei(pfad: p, groesse: werte?.fileSize ?? 0, geaendert: werte?.contentModificationDate))
        }
        return ergebnis.sorted { $0.pfad < $1.pfad }
    }

    /// Klartext einer Datei (nur im Speicher).
    public func lesen(_ pfad: String, schluessel: SymmetricKey) throws -> Data {
        let p = try TresorFormat.normalisiert(pfad)
        let url = ordner.appendingPathComponent(p + TresorFormat.endung)
        guard FileManager.default.fileExists(atPath: url.path) else { throw MacFehler.keineDatei(p) }
        return try TresorFormat.entschluesseln(Self.koordiniertLesen(url), pfad: p, schluessel: schluessel)
    }

    /// Prüft einen Schreibpfad: nur unter `Rueckmeldung/`.
    public static func schreibPfad(_ pfad: String) throws -> String {
        let p = try TresorFormat.normalisiert(pfad)
        let teile = p.split(separator: "/")
        guard teile.count >= 2, teile[0] == Substring(TresorFormat.rueckmeldungOrdner) else {
            throw MacFehler.nurRueckmeldung(pfad)
        }
        return p
    }

    /// Verschlüsselt `daten` nach `<ordner>/<pfad>.tresor` (nur unter `Rueckmeldung/`).
    public func schreiben(_ daten: Data, pfad: String, schluessel: SymmetricKey) throws {
        let p = try Self.schreibPfad(pfad)
        if p.hasSuffix(".json"), (try? JSONSerialization.jsonObject(with: daten)) == nil {
            throw MacFehler.keinJSON(p)
        }
        try pruefen(schluessel)
        let chiffre = try TresorFormat.verschluesseln(daten, pfad: p, schluessel: schluessel)
        try Self.koordiniertSchreiben(chiffre, nach: ordner.appendingPathComponent(p + TresorFormat.endung))
    }

    // MARK: Dateien (koordiniert wegen iCloud Drive)

    static func koordiniertLesen(_ url: URL) throws -> Data {
        var koordFehler: NSError?
        var ergebnis: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &koordFehler) { quelle in
            ergebnis = Result { try Data(contentsOf: quelle) }
        }
        if let f = koordFehler { throw f }
        return try ergebnis.get()
    }

    static func koordiniertSchreiben(_ daten: Data, nach url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var koordFehler: NSError?
        var schreibFehler: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: [.forReplacing], error: &koordFehler) { ziel in
            do { try daten.write(to: ziel, options: [.atomic]) } catch { schreibFehler = error }
        }
        if let f = koordFehler { throw f }
        if let f = schreibFehler { throw f }
    }
}

/// Schlüssel im Schlüsselbund des Macs (nur dieser Mac, nicht synchronisiert).
public enum MacSchluesselbund {
    public static let dienst = "de.jopfattheicher.scotty.tresor.mac"
    public static let konto = "schluessel"

    private static func abfrage(_ dienst: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: dienst,
         kSecAttrAccount as String: konto]
    }

    public static func speichern(_ schluessel: SymmetricKey, dienst: String = dienst) throws {
        SecItemDelete(abfrage(dienst) as CFDictionary)
        var neu = abfrage(dienst)
        neu[kSecValueData as String] = TresorFormat.bytes(schluessel)
        neu[kSecAttrLabel as String] = "Scotty-Tresor"
        neu[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        let s = SecItemAdd(neu as CFDictionary, nil)
        guard s == errSecSuccess else { throw MacFehler.schluesselbund(s) }
    }

    public static func laden(dienst: String = dienst) throws -> SymmetricKey {
        var q = abfrage(dienst)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var ergebnis: CFTypeRef?
        let s = SecItemCopyMatching(q as CFDictionary, &ergebnis)
        if s == errSecItemNotFound { throw MacFehler.keinSchluessel }
        guard s == errSecSuccess, let d = ergebnis as? Data, d.count == 32 else { throw MacFehler.schluesselbund(s) }
        return SymmetricKey(data: d)
    }

    public static func loeschen(dienst: String = dienst) {
        SecItemDelete(abfrage(dienst) as CFDictionary)
    }
}

/// Gemerkter Tresor-Ordner in `~/.config/scotty-tresor/ordner`.
public enum MacEinstellung {
    public static var konfigOrdner: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/scotty-tresor", isDirectory: true)
    }
    public static var ordnerDatei: URL { konfigOrdner.appendingPathComponent("ordner") }

    /// Vorschlag: iCloud Drive › Scotty.
    public static var standardOrdner: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/Scotty", isDirectory: true)
    }

    public static func ordner() -> URL? {
        guard let s = try? String(contentsOf: ordnerDatei, encoding: .utf8) else { return nil }
        let p = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return p.isEmpty ? nil : URL(fileURLWithPath: p, isDirectory: true)
    }

    public static func ordnerMerken(_ url: URL) throws {
        try FileManager.default.createDirectory(at: konfigOrdner, withIntermediateDirectories: true)
        try Data((url.path + "\n").utf8).write(to: ordnerDatei, options: [.atomic])
    }
}
