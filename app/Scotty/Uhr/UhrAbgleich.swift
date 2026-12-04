import Foundation

/// Reine Umwandlung zwischen dem Stand der App und dem Uhr-Format (ohne WatchConnectivity, darum testbar).
@MainActor
enum UhrAbgleich {
    /// Plan für die Uhr aus dem Stand: Plan des Tages (nur wenn der Stand für heute gilt) mit Vorbelegung je Übung
    /// und der Katalog für ein freies Training. Ausdauer und Dehnen (ohne Sätze) bleiben weg.
    /// - Parameter letzte: Werte vom letzten Mal zu einer Übung (in der App: `kern.training.saetzeVorbelegen`).
    static func plan(stand: Stand?, jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current,
                     letzte: (String) -> Satz? = { _ in nil }) -> UhrPlan {
        let training = stand?.training ?? TrainingsStand()
        func vorgabe(_ name: String, saetze: Int?, wdh: Int?, kg: Double?) -> UhrVorgabe {
            let k = training.katalogEintrag(name)
            let v = k?.vorschlag
            let l = (kg == nil || wdh == nil) && (v?.gewichtKg == nil || v?.wiederholungen == nil) ? letzte(name) : nil
            return UhrVorgabe(name: name, saetze: saetze ?? v?.saetze,
                              wiederholungen: wdh ?? v?.wiederholungen ?? l.flatMap { $0.wiederholungen > 0 ? $0.wiederholungen : nil },
                              gewichtKg: kg ?? v?.gewichtKg ?? l?.gewichtKg,
                              schrittKg: k?.schrittKg, muskelgruppe: k?.muskelgruppe)
        }

        var p = UhrPlan(erzeugt: jetzt)
        if let stand, stand.heuteIstAktuell(jetzt: jetzt, kalender: kalender), let heute = training.planHeute {
            let uebungen = heute.uebungen
                .filter { !$0.uebung.trimmingCharacters(in: .whitespaces).isEmpty && !Ausdauer.ist($0.uebung) }
                .map { vorgabe($0.uebung, saetze: $0.saetze, wdh: $0.wiederholungen, kg: $0.gewichtKg) }
            if !uebungen.isEmpty {
                p.titel = heute.titel.isEmpty ? "Training" : heute.titel
                p.hinweis = heute.hinweis
                p.uebungen = uebungen
                p.gueltigBis = kalender.date(byAdding: .day, value: 1, to: kalender.startOfDay(for: jetzt))
            }
        }
        var namen = training.katalog.map(\.uebung)
        for u in training.uebungen where !namen.contains(where: { Uebungsname.gleich($0, u.uebung) }) {
            namen.append(u.uebung)
        }
        p.katalog = namen
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !Ausdauer.ist($0) }
            .map { vorgabe($0, saetze: nil, wdh: nil, kg: nil) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return p
    }

    /// Legt aus einem Uhr-Training je Übung einen Trainings-Eintrag ohne Foto an (mit Uhrzeit je Satz, daraus
    /// rechnet Scotty den Puls je Satz). Die Kennung jeder Übung ist die Eintrags-id: Kommt dieselbe Übertragung
    /// noch einmal (oder wurde der Eintrag inzwischen gelöscht), entsteht nichts Neues.
    /// - Returns: die neu angelegten Einträge.
    @discardableResult
    static func anlegen(_ t: WatchTraining, kern: ScottyKern) throws -> [Eintrag] {
        var neu: [Eintrag] = []
        for u in t.uebungen where !u.saetze.isEmpty {
            let name = u.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, let uuid = UUID(uuidString: u.id) else { continue }
            let id = uuid.uuidString.lowercased()
            // Nur überspringen, wenn der Eintrag fertig ist oder gelöscht wurde. Ein Teilfehler beim ersten Mal
            // (Eintrag da, Sätze nicht) heilt beim nächsten Durchgang: `neuerText` liefert den vorhandenen Eintrag.
            if let vorhanden = kern.speicher.eintrag(id), vorhanden.geloescht || vorhanden.training != nil { continue }
            let saetze = u.saetze.sorted { $0.um < $1.um }
                .map { Satz(gewichtKg: max(0, $0.gewichtKg), wiederholungen: max(0, $0.wiederholungen), um: $0.um) }
            let e = try kern.neuerText(notiz(u), art: .training, zeitpunkt: min(u.begonnen, saetze[0].um ?? u.begonnen),
                                       id: id)
            neu.append(try kern.training.speichereTraining(TrainingsAngabe(uebung: name, uebungQuelle: .nutzer, saetze: saetze),
                                                  fuer: e.id))
        }
        return neu
    }

    /// Notiz des Eintrags: woher er kommt und was gemacht wurde.
    static func notiz(_ u: UhrUebung) -> String {
        let n = u.saetze.count
        return "Mit der Apple Watch: \(u.name), \(n) \(n == 1 ? "Satz" : "Sätze")"
    }
}
