import CryptoKit
import Foundation

// Gemeinsame Datei für App und Mac-Werkzeug `scotty-tresor`.
// Das Mac-Werkzeug bindet genau diese Datei per Symlink ein (werkzeuge/scotty-tresor/Sources/TresorKern/).
// Nur Foundation und CryptoKit verwenden, nichts aus der App. Änderungen am Format brauchen eine neue Kennung.

/// Fehler rund um den Tresor (Format, Schlüssel, Wiederherstellungscode).
public enum TresorFehler: Error, Equatable, Sendable, LocalizedError {
    /// Die Datei beginnt nicht mit `SCOTTY1`.
    case falscheKennung
    /// Zu kurz oder kein gültiger AES-GCM-Block.
    case beschaedigt
    /// Prüfung fehlgeschlagen: falscher Schlüssel, Datei verändert oder unter falschem Pfad.
    case falscherSchluessel
    /// Pfad leer, absolut oder mit `.`/`..`.
    case ungueltigerPfad(String)
    /// Wiederherstellungscode hat die falsche Länge (Anzahl Zeichen ohne Trenner).
    case codeLaenge(Int)
    /// Zeichen, das im Code nicht vorkommen kann.
    case codeZeichen(String)
    /// Prüfsumme stimmt nicht: Tippfehler im Code.
    case codePruefsumme

    public var errorDescription: String? {
        switch self {
        case .falscheKennung: "Das ist keine Tresor-Datei von Scotty."
        case .beschaedigt: "Die Tresor-Datei ist beschädigt."
        case .falscherSchluessel: "Die Datei lässt sich mit diesem Schlüssel nicht öffnen (falscher Schlüssel oder Datei verändert)."
        case .ungueltigerPfad(let p): "Ungültiger Pfad im Tresor: „\(p)“."
        case .codeLaenge(let n): "Der Code hat \(n) statt \(TresorCode.zeichenGesamt) Zeichen."
        case .codeZeichen(let z): "Das Zeichen „\(z)“ kommt im Code nicht vor."
        case .codePruefsumme: "Der Code enthält einen Tippfehler."
        }
    }
}

/// Dateiformat einer Tresor-Datei: 7 Byte Kennung `SCOTTY1`, dann `AES.GCM.SealedBox.combined`
/// (Nonce 12 Byte + Chiffre + Tag 16 Byte). Zusätzliche authentifizierte Daten = relativer Pfad der Klartextdatei
/// (z. B. `Eingang/abc.json`), damit niemand Dateien unbemerkt vertauschen kann.
public enum TresorFormat {
    public static let kennung = "SCOTTY1"
    public static let kennungBytes = Data("SCOTTY1".utf8)
    /// Endung der verschlüsselten Dateien im Tresor-Ordner.
    public static let endung = ".tresor"
    /// Unverschlüsselte Beschreibung des Tresors (Format, Prüfwert, Zeit).
    public static let infoDatei = "tresor.json"
    /// Der einzige Ordner, in den eine externe KI schreiben darf.
    public static let rueckmeldungOrdner = "Rueckmeldung"

    /// Kleinste mögliche Dateigröße: Kennung + Nonce + Tag.
    static let mindestGroesse = 7 + 12 + 16

    /// Neuer 256-Bit-Zufallsschlüssel.
    public static func neuerSchluessel() -> SymmetricKey { SymmetricKey(size: .bits256) }

    /// Vereinheitlicht einen relativen Pfad: ohne führenden `/`, Unicode NFC (macOS liefert Namen teils in NFD),
    /// keine leeren, `.`- oder `..`-Teile.
    public static func normalisiert(_ pfad: String) throws -> String {
        var p = pfad.precomposedStringWithCanonicalMapping
        while p.hasPrefix("/") { p.removeFirst() }
        let teile = p.split(separator: "/", omittingEmptySubsequences: false)
        guard !teile.isEmpty, !teile.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
            throw TresorFehler.ungueltigerPfad(pfad)
        }
        return teile.joined(separator: "/")
    }

    /// Verschlüsselt `daten` für den relativen Pfad `pfad`.
    public static func verschluesseln(_ daten: Data, pfad: String, schluessel: SymmetricKey) throws -> Data {
        let aad = Data(try normalisiert(pfad).utf8)
        let box = try AES.GCM.seal(daten, using: schluessel, authenticating: aad)
        guard let combined = box.combined else { throw TresorFehler.beschaedigt }
        return kennungBytes + combined
    }

    /// Entschlüsselt eine Tresor-Datei, die für `pfad` geschrieben wurde.
    public static func entschluesseln(_ datei: Data, pfad: String, schluessel: SymmetricKey) throws -> Data {
        guard datei.count >= kennungBytes.count, datei.prefix(kennungBytes.count) == kennungBytes else {
            throw TresorFehler.falscheKennung
        }
        guard datei.count >= mindestGroesse else { throw TresorFehler.beschaedigt }
        let aad = Data(try normalisiert(pfad).utf8)
        let box: AES.GCM.SealedBox
        do {
            box = try AES.GCM.SealedBox(combined: Data(datei.dropFirst(kennungBytes.count)))
        } catch {
            throw TresorFehler.beschaedigt
        }
        do {
            return try AES.GCM.open(box, using: schluessel, authenticating: aad)
        } catch {
            throw TresorFehler.falscherSchluessel
        }
    }

    /// Kurze Kennung des Schlüssels (8 Hex-Zeichen aus SHA-256(„scotty-tresor“ + Schlüssel)). Steht unverschlüsselt in
    /// `tresor.json`, damit App und Mac einen falschen Schlüssel sofort erkennen. Verrät nichts über den Schlüssel.
    public static func pruefwert(_ schluessel: SymmetricKey) -> String {
        var h = SHA256()
        h.update(data: Data("scotty-tresor".utf8))
        schluessel.withUnsafeBytes { h.update(bufferPointer: $0) }
        return h.finalize().prefix(4).map { String(format: "%02x", $0) }.joined()
    }

    /// Rohbytes eines Schlüssels.
    public static func bytes(_ schluessel: SymmetricKey) -> Data {
        schluessel.withUnsafeBytes { Data($0) }
    }
}

/// Inhalt von `tresor.json` (unverschlüsselt).
public struct TresorInfo: Codable, Equatable, Sendable {
    public var format: String
    public var vertrag: Int
    public var pruefwert: String
    public var geschrieben: Date

    public init(format: String = TresorFormat.kennung, vertrag: Int = 1, pruefwert: String, geschrieben: Date = Zeitgeber.jetzt) {
        self.format = format; self.vertrag = vertrag; self.pruefwert = pruefwert; self.geschrieben = geschrieben
    }

    public func json() throws -> Data {
        try JSONFormat.kodierer(.geraet).encode(self)
    }

    public static func lesen(_ daten: Data) throws -> TresorInfo {
        try JSONFormat.dekodierer(.geraet).decode(TresorInfo.self, from: daten)
    }
}

/// Wiederherstellungscode: 32 Byte Schlüssel als Crockford-Base32 (52 Zeichen) plus 2 Zeichen Prüfsumme
/// (erste 10 Bit von SHA-256 des Schlüssels), in Fünfergruppen mit Bindestrich.
/// Einlesen ist tolerant: Kleinbuchstaben, Leerzeichen, Bindestriche, O→0, I/L→1.
public enum TresorCode {
    static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    static let zeichenSchluessel = 52
    static let zeichenGesamt = 54

    /// Code für einen 256-Bit-Schlüssel.
    public static func code(_ schluessel: SymmetricKey) -> String {
        let bytes = [UInt8](TresorFormat.bytes(schluessel))
        var zeichen = base32(bytes)
        zeichen += pruefzeichen(bytes)
        var gruppen: [String] = []
        var i = zeichen.startIndex
        while i < zeichen.endIndex {
            let ende = zeichen.index(i, offsetBy: 5, limitedBy: zeichen.endIndex) ?? zeichen.endIndex
            gruppen.append(String(zeichen[i..<ende]))
            i = ende
        }
        return gruppen.joined(separator: "-")
    }

    /// Liest einen Code zurück in den Schlüssel; wirft bei falscher Länge, fremden Zeichen oder Tippfehler.
    public static func schluessel(aus code: String) throws -> SymmetricKey {
        var werte: [UInt8] = []
        for z in code.uppercased() {
            if z == " " || z == "-" || z == "\t" || z == "\n" || z == "\r" || z == "_" { continue }
            let c: Character = switch z {
            case "O": "0"
            case "I", "L": "1"
            default: z
            }
            guard let w = alphabet.firstIndex(of: c) else { throw TresorFehler.codeZeichen(String(z)) }
            werte.append(UInt8(w))
        }
        guard werte.count == zeichenGesamt else { throw TresorFehler.codeLaenge(werte.count) }
        // 52 Zeichen = 260 Bit: 256 Bit Schlüssel + 4 Füllbits (müssen 0 sein).
        var bytes: [UInt8] = []
        var puffer: UInt32 = 0
        var bits = 0
        for w in werte.prefix(zeichenSchluessel) {
            puffer = (puffer << 5) | UInt32(w)
            bits += 5
            if bits >= 8 {
                bits -= 8
                bytes.append(UInt8((puffer >> UInt32(bits)) & 0xFF))
                puffer &= (1 << UInt32(bits)) - 1
            }
        }
        guard bytes.count == 32, puffer == 0 else { throw TresorFehler.codePruefsumme }
        let erwartet = pruefzeichen(bytes)
        let gelesen = String(werte.suffix(2).map { alphabet[Int($0)] })
        guard erwartet == gelesen else { throw TresorFehler.codePruefsumme }
        return SymmetricKey(data: Data(bytes))
    }

    static func base32(_ bytes: [UInt8]) -> String {
        var ergebnis = ""
        var puffer: UInt32 = 0
        var bits = 0
        for b in bytes {
            puffer = (puffer << 8) | UInt32(b)
            bits += 8
            while bits >= 5 {
                bits -= 5
                ergebnis.append(alphabet[Int((puffer >> UInt32(bits)) & 0x1F)])
            }
            puffer &= (1 << UInt32(bits)) - 1
        }
        if bits > 0 { ergebnis.append(alphabet[Int((puffer << UInt32(5 - bits)) & 0x1F)]) }
        return ergebnis
    }

    /// Zwei Zeichen = erste 10 Bit von SHA-256(Schlüssel).
    static func pruefzeichen(_ bytes: [UInt8]) -> String {
        let h = Array(SHA256.hash(data: Data(bytes)))
        let zehn = (UInt16(h[0]) << 2) | UInt16(h[1] >> 6)
        return String([alphabet[Int(zehn >> 5)], alphabet[Int(zehn & 0x1F)]])
    }
}
