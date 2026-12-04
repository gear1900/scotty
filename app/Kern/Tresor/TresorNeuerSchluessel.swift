import CryptoKit
import Foundation

/// „Neuen Schlüssel erzeugen“: alle Tresor-Dateien mit neuem Schlüssel neu schreiben, danach den alten ersetzen.
///
/// Ablauf (übersteht einen Abbruch mittendrin):
/// 1. Neuen Schlüssel im Schlüsselbund vormerken (`schluessel.vorgemerkt`), damit er nicht verloren geht.
/// 2. Jede Datei mit dem alten Schlüssel öffnen und mit dem neuen in eine versteckte Nebendatei `.<name>.neu` schreiben.
///    Dateien, die sich schon mit dem neuen öffnen lassen (abgebrochener Lauf), bleiben, wie sie sind.
/// 3. Erst wenn alle Nebendateien da sind, die Originale ersetzen und `tresor.json` mit neuem Prüfwert schreiben.
/// 4. Neuen Schlüssel als geltenden ablegen, Vormerkung löschen.
public enum TresorNeuerSchluessel {
    public struct Bericht: Equatable, Sendable {
        /// Neu verschlüsselte Dateien.
        public var neu = 0
        /// Dateien, die sich mit keinem der Schlüssel öffnen ließen (bleiben unverändert liegen).
        public var uebersprungen: [String] = []
    }

    public enum Fehler: Error, Equatable, LocalizedError {
        case keinOrdner
        case keinSchluessel

        public var errorDescription: String? {
            switch self {
            case .keinOrdner: "Kein Tresor-Ordner gewählt."
            case .keinSchluessel: "Kein Schlüssel im Schlüsselbund."
            }
        }
    }

    /// Mit Schlüsselbund: liefert Bericht und den neuen (jetzt geltenden) Schlüssel.
    public static func ausfuehren(ordner: URL, jetzt: Date = Zeitgeber.jetzt) throws -> (Bericht, SymmetricKey) {
        guard let alt = try TresorSchluessel.laden() else { throw Fehler.keinSchluessel }
        let neu: SymmetricKey
        if let vorgemerkt = try TresorSchluessel.laden(konto: TresorSchluessel.kontoVorgemerkt),
           TresorFormat.bytes(vorgemerkt) != TresorFormat.bytes(alt) {
            neu = vorgemerkt
        } else {
            neu = TresorSchluessel.erzeugen()
            try TresorSchluessel.speichern(neu, konto: TresorSchluessel.kontoVorgemerkt)
        }
        let bericht = try umschluesseln(ordner: ordner, alt: alt, neu: neu, jetzt: jetzt)
        try TresorSchluessel.speichern(neu)
        try? TresorSchluessel.loeschen(konto: TresorSchluessel.kontoVorgemerkt)
        return (bericht, neu)
    }

    /// Kern ohne Schlüsselbund (testbar).
    static func umschluesseln(ordner: URL, alt: SymmetricKey, neu: SymmetricKey, jetzt: Date = Zeitgeber.jetzt) throws -> Bericht {
        var bericht = Bericht()
        let dateien = tresorDateien(ordner)
        var fertig: [(original: URL, neben: URL)] = []
        do {
            for pfad in dateien {
                let original = ordner.appendingPathComponent(pfad + TresorFormat.endung)
                let chiffre = try Dateien.koordiniertLesen(original)
                let klar: Data
                do {
                    klar = try TresorFormat.entschluesseln(chiffre, pfad: pfad, schluessel: alt)
                } catch {
                    if (try? TresorFormat.entschluesseln(chiffre, pfad: pfad, schluessel: neu)) == nil {
                        bericht.uebersprungen.append(pfad)
                    }
                    continue
                }
                let neben = original.deletingLastPathComponent().appendingPathComponent("." + original.lastPathComponent + ".neu")
                try Dateien.schreibeAtomar(try TresorFormat.verschluesseln(klar, pfad: pfad, schluessel: neu), nach: neben)
                fertig.append((original, neben))
            }
        } catch {
            for f in fertig { try? FileManager.default.removeItem(at: f.neben) }
            throw error
        }
        for f in fertig {
            try Dateien.koordiniertSchreiben(Data(contentsOf: f.neben), nach: f.original)
            try? FileManager.default.removeItem(at: f.neben)
            bericht.neu += 1
        }
        let info = TresorInfo(pruefwert: TresorFormat.pruefwert(neu), geschrieben: jetzt)
        try Dateien.koordiniertSchreiben(try info.json(), nach: ordner.appendingPathComponent(TresorFormat.infoDatei))
        return bericht
    }

    /// Alle `*.tresor` unter `ordner` als relative Klartext-Pfade (ohne Endung), sortiert. iCloud-Platzhalter
    /// (`.<name>.tresor.icloud`) zählen mit; das koordinierte Lesen lädt sie.
    static func tresorDateien(_ ordner: URL) -> [String] {
        let basis = ordner.standardizedFileURL.resolvingSymlinksInPath().path
        guard let e = FileManager.default.enumerator(at: ordner, includingPropertiesForKeys: [.isDirectoryKey]) else { return [] }
        var ergebnis = Set<String>()
        for case let url as URL in e {
            var name = url.lastPathComponent
            if name.hasPrefix(".") {
                guard name.hasSuffix(TresorFormat.endung + ".icloud") else {
                    if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { e.skipDescendants() }
                    continue
                }
                name = String(name.dropFirst().dropLast(".icloud".count))
            }
            guard name.hasSuffix(TresorFormat.endung) else { continue }
            let voll = url.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().path + "/" + name
            guard voll.hasPrefix(basis + "/"),
                  let p = try? TresorFormat.normalisiert(String(voll.dropFirst(basis.count + 1).dropLast(TresorFormat.endung.count)))
            else { continue }
            ergebnis.insert(p)
        }
        return ergebnis.sorted()
    }
}
