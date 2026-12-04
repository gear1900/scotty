import Foundation
import LockedCameraCapture

/// Übernimmt, was die Sperrbildschirm-Kamera (`ScottySperrkamera`) abgelegt hat, als normale Einträge:
/// Fotos (`<ms>_<id>.jpg`), Notizen dazu (`<id>.notiz.txt`) und „Nur Text“ (`<ms>_<id>.txt`).
///
/// Die Erweiterung legt je Sitzung einen Ordner an. `LockedCameraCaptureManager` meldet diese Ordner beim Start
/// (`.initial`) und sobald neue dazukommen (`.added`, z. B. kurz nach dem Entsperren). Fotos gehen durch
/// `kern.fotokette.neuesFoto` (Rohaufnahme-Schutz, Verkleinern, Erkennung) mit fester id und Aufnahmezeit; eine Notiz wird
/// danach gesetzt (Revision 2). Texte werden mit fester id als Text-Eintrag angelegt. Danach wird der Ordner
/// freigegeben (das System löscht ihn). Bricht die App mittendrin ab, wird beim nächsten Start erneut übernommen –
/// feste ids verhindern Dubletten, gleiche Notizen erzeugen keine neue Revision.
@MainActor
enum SperrfotoUebernahme {
    private static var laeuft = false

    /// Eine Aktion aus der Sperrkamera, die noch auf Fotos warten darf (die kommen evtl. erst nach dem Start an).
    struct Wartend: Equatable {
        var aktion: SperrAktion
        var bis: Date
        /// Für `.letztesFoto`: zu welchem Eintrag das Sheet schon offen ist.
        var geoeffnet: String?
    }

    private(set) static var wartend: Wartend?
    /// Wann zuletzt eine Aktion (nicht nur „Kamera“) über `userInfo` ankam – dann wird `aktion.json` nicht doppelt ausgeführt.
    private(set) static var zuletztBehandelt: Date?

    /// Nur für Tests.
    static func zuruecksetzen() {
        wartend = nil
        zuletztBehandelt = nil
    }

    /// Einmal beim Start aufrufen; läuft, solange die App lebt.
    static func starten(kern: ScottyKern) {
        guard !laeuft, kern.demoZiel == nil else { return }
        laeuft = true
        Task {
            for await meldung in LockedCameraCaptureManager.shared.sessionContentUpdates {
                switch meldung {
                case .initial(let ordner):
                    for o in ordner { await ordnerUebernehmen(o, kern: kern) }
                case .added(let o):
                    await ordnerUebernehmen(o, kern: kern)
                case .removed:
                    break
                @unknown default:
                    break
                }
            }
        }
    }

    /// Jüngstes Foto (keine Text-Einträge), höchstens `Navigation.frischeFenster` alt – dieselbe Auswahl wie
    /// „Letztes Foto kommentieren“ in der App.
    static func letztesFoto(_ eintraege: [Eintrag], jetzt: Date = Zeitgeber.jetzt) -> Eintrag? {
        eintraege.first { !$0.geloescht && !$0.istNurText && jetzt.timeIntervalSince($0.aufgenommen) <= Navigation.frischeFenster }
    }

    /// Aus der Sperrkamera „In Scotty öffnen“ (über `userInfo` oder `aktion.json`).
    static func oeffnen(_ aktion: SperrAktion, kern: ScottyKern, navigation: Navigation, jetzt: Date = Zeitgeber.jetzt) {
        if aktion != .kamera { zuletztBehandelt = jetzt }
        switch aktion {
        case .kamera:
            navigation.anfordern(.kamera)
        case .text:
            navigation.anfordern(.text)
        case .notiz(let id):
            if kern.speicher.eintrag(id) != nil {
                navigation.anfordern(.notiz(id))
                wartend = nil
            } else {
                // Das Foto kommt evtl. erst kurz nach dem Start an: dann öffnen (höchstens 2 Minuten warten).
                navigation.anfordern(.kamera)
                wartend = Wartend(aktion: aktion, bis: jetzt.addingTimeInterval(120))
            }
        case .letztesFoto:
            // Sofort zum jüngsten Foto; kommen gleich noch Sperr-Fotos an, wechselt das Sheet zum neuesten.
            let e = letztesFoto(kern.speicher.eintraege, jetzt: jetzt)
            if let e { navigation.anfordern(.eingabe(e.id)) } else { navigation.anfordern(.kamera) }
            wartend = Wartend(aktion: aktion, bis: jetzt.addingTimeInterval(30), geoeffnet: e?.id)
        }
    }

    private static func ordnerUebernehmen(_ ordner: URL, kern: ScottyKern) async {
        let aktion = aktionAusOrdner(ordner)
        let ergebnis = await uebernehme(ordner: ordner, kern: kern)
        if ergebnis.vollstaendig {
            try? await LockedCameraCaptureManager.shared.invalidateSessionContent(at: ordner)
        }
        nachUebernahme(aktionAusDatei: aktion, kern: kern, navigation: Navigation.shared)
    }

    static func aktionAusOrdner(_ ordner: URL, jetzt: Date = Zeitgeber.jetzt) -> SperrAktion? {
        guard let d = try? Data(contentsOf: ordner.appendingPathComponent(SperrAktion.dateiname)) else { return nil }
        return SperrAktion.ausDatei(d, jetzt: jetzt)
    }

    /// Nach jeder Übernahme: liegengebliebene Aktion ausführen bzw. `aktion.json` als Ersatz für ein fehlendes
    /// `userInfo` nutzen (nur, wenn in den letzten 2 Minuten keine Aktion über `userInfo` kam).
    static func nachUebernahme(aktionAusDatei: SperrAktion?, kern: ScottyKern, navigation: Navigation, jetzt: Date = Zeitgeber.jetzt) {
        if let a = aktionAusDatei,
           zuletztBehandelt.map({ jetzt.timeIntervalSince($0) > SperrAktion.hoechstalter }) ?? true {
            oeffnen(a, kern: kern, navigation: navigation, jetzt: jetzt)
            return
        }
        guard let w = wartend else { return }
        guard jetzt <= w.bis else { wartend = nil; return }
        switch w.aktion {
        case .notiz(let id):
            if kern.speicher.eintrag(id) != nil {
                wartend = nil
                navigation.anfordern(.notiz(id))
            }
        case .letztesFoto:
            if let e = letztesFoto(kern.speicher.eintraege, jetzt: jetzt), e.id != w.geoeffnet {
                wartend?.geoeffnet = e.id
                navigation.anfordern(.eingabe(e.id))
            }
        default:
            wartend = nil
        }
    }

    /// Übernimmt alles aus einem Sitzungsordner (rein über den Kern, testbar ohne LockedCameraCapture).
    /// `vollstaendig` ist `false`, wenn etwas aus einem vorübergehenden Grund (z. B. Speicher voll) nicht
    /// übernommen wurde – der Ordner bleibt dann für den nächsten Start liegen.
    @discardableResult
    static func uebernehme(ordner: URL, kern: ScottyKern) async -> (neu: Int, vollstaendig: Bool) {
        let inhalt = SperrInhalt(ordner: ordner)
        var neu = 0
        var vollstaendig = true
        for (foto, url) in inhalt.fotos {
            if kern.speicher.eintrag(foto.id) == nil {
                let daten = try? await Task.detached(priority: .utility) { try Data(contentsOf: url) }.value
                guard let daten else { continue }
                do {
                    // Der Ort von jetzt sagt nichts über die Aufnahme: im_studio bleibt unbekannt.
                    _ = try await kern.fotokette.neuesFoto(daten, zeitpunkt: foto.zeitpunkt, id: foto.id, standortMessen: false)
                    neu += 1
                } catch is Bildverkleinerung.Fehler {
                    continue // unlesbar: nie übernehmbar, nicht festhalten
                } catch {
                    vollstaendig = false
                    continue
                }
            }
            // Nur in eine leere Notiz schreiben: Hat der Nutzer sie in der App schon geändert, gilt seine Fassung.
            if let notiz = inhalt.notizen[foto.id], kern.speicher.eintrag(foto.id)?.notiz.isEmpty == true {
                do { _ = try kern.setzeNotiz(notiz, fuer: foto.id) } catch { vollstaendig = false }
            }
        }
        for (t, text) in inhalt.texte where kern.speicher.eintrag(t.id) == nil {
            do {
                _ = try kern.neuerText(text, art: nil, zeitpunkt: t.zeitpunkt, id: t.id)
                neu += 1
            } catch {
                vollstaendig = false
            }
        }
        return (neu, vollstaendig)
    }
}
