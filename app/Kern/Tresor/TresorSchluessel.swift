import CryptoKit
import Foundation
import Security

/// Der Tresor-Schlüssel im Schlüsselbund des iPhones.
///
/// - 256-Bit-Zufallsschlüssel, `kSecClassGenericPassword`, Dienst `de.jopfattheicher.scotty.tresor`.
/// - `kSecAttrSynchronizable = true`: der iCloud-Schlüsselbund (Ende-zu-Ende verschlüsselt) bringt ihn aufs nächste
///   iPhone mit derselben Apple-ID. Zugriff ab dem ersten Entsperren (Spiegeln im Hintergrund).
/// - Zusätzlich gibt es den Wiederherstellungscode (`TresorCode`) zum Aufschreiben.
public enum TresorSchluessel {
    public static let dienst = "de.jopfattheicher.scotty.tresor"
    /// Der geltende Schlüssel.
    public static let konto = "schluessel"
    /// Neuer Schlüssel während „Neuen Schlüssel erzeugen“ (falls die App mittendrin beendet wird).
    public static let kontoVorgemerkt = "schluessel.vorgemerkt"

    public enum Fehler: Error, Equatable, LocalizedError {
        case schluesselbund(Int32)
        case ungueltig

        public var errorDescription: String? {
            switch self {
            case .schluesselbund(let s): "Der Schlüsselbund meldet Fehler \(s)."
            case .ungueltig: "Der gespeicherte Schlüssel ist ungültig."
            }
        }
    }

    /// Neuer 256-Bit-Zufallsschlüssel (nicht gespeichert).
    public static func erzeugen() -> SymmetricKey { TresorFormat.neuerSchluessel() }

    private static func abfrage(_ konto: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: dienst,
         kSecAttrAccount as String: konto,
         kSecAttrSynchronizable as String: kSecAttrSynchronizableAny]
    }

    /// Legt den Schlüssel ab (ersetzt einen vorhandenen).
    public static func speichern(_ schluessel: SymmetricKey, konto: String = konto) throws {
        // Erst aktualisieren, nur wenn keiner da ist anlegen: nie ein Moment ohne Schlüssel (Prüfer-Fund 12).
        let aenderung: [String: Any] = [kSecValueData as String: TresorFormat.bytes(schluessel)]
        let u = SecItemUpdate(abfrage(konto) as CFDictionary, aenderung as CFDictionary)
        if u == errSecSuccess { return }
        guard u == errSecItemNotFound else { throw Fehler.schluesselbund(u) }
        let neu: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: dienst,
            kSecAttrAccount as String: konto,
            kSecAttrSynchronizable as String: kCFBooleanTrue as Any,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecAttrLabel as String: "Scotty-Tresor",
            kSecValueData as String: TresorFormat.bytes(schluessel),
        ]
        let s = SecItemAdd(neu as CFDictionary, nil)
        guard s == errSecSuccess else { throw Fehler.schluesselbund(s) }
    }

    /// Lädt den Schlüssel; `nil`, wenn keiner da ist.
    public static func laden(konto: String = konto) throws -> SymmetricKey? {
        var q = abfrage(konto)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var ergebnis: CFTypeRef?
        let s = SecItemCopyMatching(q as CFDictionary, &ergebnis)
        if s == errSecItemNotFound { return nil }
        guard s == errSecSuccess else { throw Fehler.schluesselbund(s) }
        guard let d = ergebnis as? Data, d.count == 32 else { throw Fehler.ungueltig }
        return SymmetricKey(data: d)
    }

    /// Entfernt den Schlüssel (auch aus dem iCloud-Schlüsselbund).
    public static func loeschen(konto: String = konto) throws {
        let s = SecItemDelete(abfrage(konto) as CFDictionary)
        guard s == errSecSuccess || s == errSecItemNotFound else { throw Fehler.schluesselbund(s) }
    }

    /// Lädt den Schlüssel oder erzeugt und speichert einen neuen.
    public static func bereitstellen() throws -> SymmetricKey {
        if let k = try laden() { return k }
        let k = erzeugen()
        try speichern(k)
        return k
    }

    /// Wiederherstellungscode des gespeicherten (bzw. neu erzeugten) Schlüssels.
    public static func wiederherstellungscodeBereitstellen() throws -> String {
        TresorCode.code(try bereitstellen())
    }

    /// Wiederherstellungscode zum Aufschreiben (Fünfergruppen, 54 Zeichen).
    public static func wiederherstellungscode(_ schluessel: SymmetricKey) -> String { TresorCode.code(schluessel) }

    /// Schlüssel aus einem (tolerant eingelesenen) Code.
    public static func ausCode(_ code: String) throws -> SymmetricKey { try TresorCode.schluessel(aus: code) }

    /// Zweites iPhone ohne iCloud-Schlüsselbund: Code eingeben und als geltenden Schlüssel ablegen.
    @discardableResult
    public static func wiederherstellen(code: String) throws -> SymmetricKey {
        let k = try ausCode(code)
        try speichern(k)
        return k
    }

    /// Kurze Kennung des Schlüssels für `tresor.json`.
    public static func pruefwert(_ schluessel: SymmetricKey) -> String { TresorFormat.pruefwert(schluessel) }
}
