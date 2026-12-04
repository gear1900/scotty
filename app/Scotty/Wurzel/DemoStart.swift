import Foundation

/// Demo-Ziele der Oberfläche für Bildschirmfotos (Startargument `-demo <ziel>`, Daten aus dem Kern-Demo):
///
/// | Ziel | Bildschirm |
/// |---|---|
/// | `kamera` | Schnellkamera, frisches Essensfoto in der Leiste „Letztes Foto“ |
/// | `kamera-training` | Schnellkamera, frisches Trainingsfoto mit Sätzen („Sätze ändern“) |
/// | `bestaetigung` | Bestätigung nach dem Auslösen (Training), bleibt stehen |
/// | `artwahl` | Bestätigung mit aufgeklappter Art-Auswahl |
/// | `notiz` | Sheet „Notiz“ zu einem frischen Essensfoto |
/// | `saetze` | Sheet „Sätze eintragen“ zu einem frischen Trainingsfoto |
/// | `saetze-einzeln` | Sheet mit abweichenden Sätzen („Sätze einzeln“ offen) |
/// | `uebung` | Sheet „Sätze eintragen“ mit geöffneter Übungsauswahl |
/// | `erlaubnis` / `abgelehnt` | Kamera-Berechtigung: Erklärung bzw. „abgelehnt“ |
/// | `text` | Sheet „Nur Text“ über der Schnellkamera (A5) |
/// | `modus-kamera` / `modus-saetze` / `modus-katalog` | offene Übung: Leiste der Übung (Gerät + Stapel), Sätze-Sheet, Vorschau (A7) |
/// | `modus-eintraege` / `modus-eintrag` | Einträge mit Übungs-Block bzw. Detail mit „Fotos dieser Übung“ (A7) |
/// | `vorschau` / `vorschau-training` | Vorschau nach dem Auslösen (Essen / Training mit „Sätze eintragen“) (A6) |
/// | `uebersicht`, `heute`, `verlauf`, `training`, `eintraege`, Detailseiten, `*-leer` | Übersicht, siehe `UebersichtDemo` (A3) |
/// | `modell-laedt` / `modell-aus` / `modell-ungeeignet` | Sperrseite ohne Apples Sprachmodell (`GeraeteModell.demoZiele`, F29) |
@MainActor
enum DemoStart {
    /// Ziele, die die Kamera selbst ausführt; alle anderen gehen an `UebersichtDemo`.
    static let eigeneZiele: Set<String> = [
        "kamera", "kamera-training", "bestaetigung", "artwahl", "notiz", "saetze", "saetze-einzeln", "uebung",
        "erlaubnis", "abgelehnt", "text", "modus-kamera", "modus-saetze", "modus-katalog", "modus-vorschau",
        "modus-eintraege", "modus-eintrag", "modus-schild", "vorschau", "vorschau-training",
    ]

    /// Kennt die App dieses Demo-Ziel (Kamera, Übersicht oder Sperrseite ohne Apples Modell)?
    static func kennt(_ ziel: String) -> Bool {
        eigeneZiele.contains(ziel) || UebersichtDemo.kennt(ziel) || GeraeteModell.demoZiele[ziel] != nil
    }
    /// Id des im Demo angelegten frischen Fotos.
    private(set) static var demoFotoId: String?

    static func erzwungeneErlaubnis(_ ziel: String? = DemoModus.ziel()) -> KameraErlaubnis? {
        switch ziel {
        case "erlaubnis": .nichtGefragt
        case "abgelehnt": .abgelehnt
        default: nil
        }
    }

    static func beispielArt(_ ziel: String) -> Art? {
        switch ziel {
        case "kamera", "notiz", "vorschau": .essen
        case "vorschau-training", "modus-kamera", "modus-saetze", "modus-katalog", "modus-vorschau", "modus-schild": .training
        case "kamera-training", "bestaetigung", "artwahl", "saetze", "saetze-einzeln", "uebung": .training
        default: nil
        }
    }

    static func zeigtBestaetigung(_ ziel: String) -> Bool { ziel == "bestaetigung" || ziel == "artwahl" }

    static func zeigtVorschau(_ ziel: String) -> Bool { ziel.hasPrefix("vorschau") || ziel == "modus-vorschau" }

    /// Sätze-Sheet mit geöffneter Übungsauswahl (F24: `uebung` zeigte nur die Sätze).
    static func zeigtUebungsauswahl(_ ziel: String?) -> Bool { ziel == "uebung" || ziel == "modus-katalog" }

    static func warteAufDemoFoto() async -> String? {
        for _ in 0..<100 {
            if let demoFotoId { return demoFotoId }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    /// Legt die Beispiellage an und öffnet den passenden Bildschirm.
    static func ausfuehren(kern: ScottyKern, navigation: Navigation) async {
        guard let ziel = kern.demoZiel else { return }
        // Auch wenn ein Schritt scheitert: Der Rundgang soll nicht bis zur Zeitgrenze warten (F25).
        defer { DemoModus.bereitMelden(ziel) }
        // Demo-Ziele gehen von der Kamera aus (die App selbst startet auf „Heute“); Übersichtsziele wechseln selbst.
        navigation.bildschirm = .kamera
        // Erst den Beispiel-Stand lesen lassen, damit Vorschläge aus dem Plan kommen.
        for _ in 0..<60 where !(kern.bereit && kern.standLeser.stand != nil) {
            try? await Task.sleep(for: .milliseconds(50))
        }
        func foto(_ art: Art, vorMinuten: Double) async -> Eintrag? {
            try? await kern.fotokette.neuesFoto(Beispielfotos.jpeg(art), zeitpunkt: Zeitgeber.jetzt.addingTimeInterval(-vorMinuten * 60),
                                      artErsatz: art)
        }
        switch ziel {
        case "kamera", "notiz":
            guard let e = await foto(.essen, vorMinuten: 4) else { return }
            demoFotoId = e.id
            if ziel == "notiz" { navigation.anfordern(.notiz(e.id)) }
        case "kamera-training":
            guard let e = await foto(.training, vorMinuten: 6) else { return }
            let v = kern.training.trainingsVorschlag(fuer: e.id)
            _ = try? kern.training.speichereTraining(
                TrainingsAngabe(uebung: v.uebung ?? "Schrägbankdrücken", uebungQuelle: v.quelle ?? .nutzer,
                                saetze: Array(repeating: Satz(gewichtKg: 37.5, wiederholungen: 10), count: 4)),
                fuer: e.id)
            demoFotoId = e.id
        case "bestaetigung", "artwahl":
            guard let e = await foto(.training, vorMinuten: 0) else { return }
            demoFotoId = e.id
        case "text":
            navigation.anfordern(.text)
        case "modus-schild":
            // A9: Schild auf dem Foto wählt die Übung („Schild erkannt“), Werte vom letzten Mal.
            await UebersichtDemo.anreichern(kern: kern, variante: "training")
            guard let geraet = await foto(.training, vorMinuten: 1) else { return }
            await kern.training.textUebernehmen(["LAT PULLDOWN", "MATRIX"], fuer: geraet.id)
            demoFotoId = geraet.id
            navigation.anfordern(.saetze(geraet.id))
        case "modus-kamera", "modus-saetze", "modus-katalog", "modus-vorschau", "modus-eintraege", "modus-eintrag":
            // Gerät, dann Gewichtsstapel – beides eine Übung; zwei Sätze schon gespeichert (außer Vorschau).
            // Reicher Stand mit Katalog (Vertrag 1.3), damit Vorauswahl und Vorbelegung wie am Gerät aussehen.
            await UebersichtDemo.anreichern(kern: kern, variante: "training")
            guard let geraet = await foto(.training, vorMinuten: 4),
                  let stapel = try? await kern.fotokette.neuesFoto(Beispielfotos.jpeg(.waage), zeitpunkt: Zeitgeber.jetzt.addingTimeInterval(-180),
                                                         artErsatz: .sonstiges) else { return }
            if ziel != "modus-vorschau", var o = kern.training.offeneUebung() {
                o.bestaetige(satz: 0, jetzt: Zeitgeber.jetzt)
                o.wiederholungen(satz: 1, -1, jetzt: Zeitgeber.jetzt)
                o.bestaetige(satz: 1, jetzt: Zeitgeber.jetzt)
                try? kern.training.aktualisiereUebung(o)
            }
            demoFotoId = stapel.id
            switch ziel {
            case "modus-saetze", "modus-katalog": navigation.anfordern(.saetze(geraet.id))
            case "modus-eintraege":
                _ = await UebersichtDemo.ausfuehren("eintraege", kern: kern, navigation: navigation)
            case "modus-eintrag":
                _ = await UebersichtDemo.ausfuehren("eintraege", kern: kern, navigation: navigation)
                UebersichtZustand.shared.demoUnten = true   // unten: „Fotos dieser Übung“
                UebersichtZustand.shared.heutePfad = [.eintraege, .eintrag(geraet.id)]
            default: break
            }
        case "vorschau", "vorschau-training":
            guard let e = await foto(ziel == "vorschau" ? .essen : .training, vorMinuten: 0) else { return }
            demoFotoId = e.id
        case "saetze", "uebung":
            guard let e = await foto(.training, vorMinuten: 3) else { return }
            demoFotoId = e.id
            navigation.anfordern(.saetze(e.id))
        case "saetze-einzeln":
            guard let e = await foto(.training, vorMinuten: 3) else { return }
            let saetze = [Satz(gewichtKg: 55, wiederholungen: 6), Satz(gewichtKg: 52.5, wiederholungen: 8),
                          Satz(gewichtKg: 52.5, wiederholungen: 8), Satz(gewichtKg: 50, wiederholungen: 10),
                          Satz(gewichtKg: 45, wiederholungen: 12)]
            _ = try? kern.training.speichereTraining(TrainingsAngabe(uebung: "Bankdrücken", uebungQuelle: .nutzer, saetze: saetze),
                                        fuer: e.id)
            demoFotoId = e.id
            navigation.anfordern(.saetze(e.id))
        default:
            // Übersicht (A3): Bereiche, Detailseiten, leere Zustände – siehe `UebersichtDemo`.
            _ = await UebersichtDemo.ausfuehren(ziel, kern: kern, navigation: navigation)
        }
    }
}
