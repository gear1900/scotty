import CryptoKit
import Foundation
import TresorKern

// scotty-tresor: Scotty-Tresor am Mac lesen und (nur Rueckmeldung/) schreiben. Klartext nur über stdin/stdout.

let hilfe = """
scotty-tresor – verschlüsselten Scotty-Tresor am Mac lesen und schreiben

  scotty-tresor einrichten [--ordner PFAD]   Code verdeckt eingeben, prüfen, im Schlüsselbund ablegen
  scotty-tresor liste                        Dateien im Tresor
  scotty-tresor lesen <Pfad>                 Klartext nach stdout (z. B. Stand/stand.json)
  scotty-tresor schreiben <Pfad>             stdin verschlüsselt ablegen (nur Rueckmeldung/…)
  scotty-tresor entsperren-pruefen           Schlüssel und Ordner prüfen (Rückgabe 0 = in Ordnung)
  scotty-tresor vergessen                    Schlüssel aus dem Schlüsselbund entfernen

"""

func fehlerAus(_ text: String) -> Never {
    FileHandle.standardError.write(Data(("scotty-tresor: " + text + "\n").utf8))
    exit(1)
}

func meldung(_ text: String) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
}

func beschreibung(_ e: Error) -> String {
    (e as? LocalizedError)?.errorDescription ?? e.localizedDescription
}

func gemerkterTresor() throws -> MacTresor {
    guard let o = MacEinstellung.ordner() else { throw MacFehler.keinOrdner }
    return MacTresor(ordner: o)
}

func ausdehnen(_ pfad: String) -> URL {
    URL(fileURLWithPath: (pfad as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
}

var argumente = Array(CommandLine.arguments.dropFirst())
guard let befehl = argumente.first else { print(hilfe, terminator: ""); exit(0) }
argumente.removeFirst()

do {
    switch befehl {
    case "einrichten":
        var ordner = MacEinstellung.ordner() ?? MacEinstellung.standardOrdner
        if let i = argumente.firstIndex(of: "--ordner") {
            guard i + 1 < argumente.count else { fehlerAus("--ordner braucht einen Pfad.") }
            ordner = ausdehnen(argumente[i + 1])
        }
        let tresor = MacTresor(ordner: ordner)
        let info = try tresor.info()
        meldung("Tresor: \(ordner.path)")
        meldung("Den Wiederherstellungscode aus Scotty eingeben (Ich › Daten und KI › Tresor › Zugang für eine eigene KI).")
        meldung("Die Eingabe bleibt unsichtbar. Gib den Code nie in einen Chat ein.")
        guard let roh = getpass("Code: ") else { fehlerAus("Keine Eingabe.") }
        let schluessel = try TresorCode.schluessel(aus: String(cString: roh))
        let ist = TresorFormat.pruefwert(schluessel)
        guard ist == info.pruefwert else {
            throw MacFehler.pruefwertFalsch(erwartet: info.pruefwert, schluessel: ist)
        }
        try MacSchluesselbund.speichern(schluessel)
        try MacEinstellung.ordnerMerken(ordner)
        meldung("Eingerichtet. Schlüssel liegt im Schlüsselbund (Scotty-Tresor), Ordner gemerkt.")

    case "liste":
        let tresor = try gemerkterTresor()
        _ = try tresor.info()
        let f = ISO8601DateFormatter()
        for d in tresor.liste() {
            print("\(d.pfad)\t\(d.groesse)\t\(d.geaendert.map { f.string(from: $0) } ?? "-")")
        }

    case "lesen":
        guard let pfad = argumente.first else { fehlerAus("Pfad fehlt, z. B. scotty-tresor lesen Stand/stand.json") }
        let tresor = try gemerkterTresor()
        let daten = try tresor.lesen(pfad, schluessel: MacSchluesselbund.laden())
        FileHandle.standardOutput.write(daten)

    case "schreiben":
        guard let pfad = argumente.first else { fehlerAus("Pfad fehlt, z. B. scotty-tresor schreiben Rueckmeldung/2026-11-26.json") }
        _ = try MacTresor.schreibPfad(pfad)
        let tresor = try gemerkterTresor()
        let daten = FileHandle.standardInput.readDataToEndOfFile()
        try tresor.schreiben(daten, pfad: pfad, schluessel: MacSchluesselbund.laden())
        meldung("Verschlüsselt abgelegt: \(pfad)")

    case "entsperren-pruefen":
        let tresor = try gemerkterTresor()
        let schluessel = try MacSchluesselbund.laden()
        try tresor.pruefen(schluessel)
        let dateien = tresor.liste()
        if let erste = dateien.first { _ = try tresor.lesen(erste.pfad, schluessel: schluessel) }
        print("In Ordnung: \(tresor.ordner.path), \(dateien.count) Dateien.")

    case "vergessen":
        MacSchluesselbund.loeschen()
        meldung("Schlüssel aus dem Schlüsselbund entfernt.")

    case "hilfe", "-h", "--help":
        print(hilfe, terminator: "")

    default:
        fehlerAus("Unbekannter Befehl „\(befehl)“.\n\n" + hilfe)
    }
} catch {
    fehlerAus(beschreibung(error))
}
