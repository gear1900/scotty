import Foundation
import UserNotifications

/// Mitteilungen des Trainingsplans: der Tagesvorschlag (am Vorabend, wer vor 12 Uhr trainiert, sonst morgens um 8)
/// für die nächsten sieben Tage und ohne feste Tage sonntags um 18:30 „Wann trainierst du diese Woche?“.
/// Plant jedes Mal alles neu (alte mit dem Präfix weg); ohne Erlaubnis für Mitteilungen passiert nichts.
@MainActor
enum TrainingsplanMitteilungen {
    static func planen(_ kern: ScottyKern, jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) async {
        let zentrum = UNUserNotificationCenter.current()
        let praefix = ErinnerungsAnzeige.planPraefix
        let alte = await zentrum.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(praefix) }
        zentrum.removePendingNotificationRequests(withIdentifiers: alte)
        guard let plan = kern.trainingsplan, kern.einstellungen.erinnerungenAn, !AppKern.shared.istDemo else { return }
        let status = await zentrum.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional || status == .ephemeral else { return }

        let beginn = kern.einstellungen.trainingsbeginnMinuten
        let heute = kalender.startOfDay(for: jetzt)
        var einheit: Int?
        for n in 0...7 {
            guard let tag = kalender.date(byAdding: .day, value: n, to: heute), kern.istTrainingstag(tag) else { continue }
            let datum = VertragsZeit.tagText(tag)
            let i = plan.vorschlaege[datum]?.einheit
                ?? einheit.map { ($0 + 1) % max(plan.einheiten.count, 1) }
                ?? TrainingsplanRegeln.naechsteEinheit(plan, datum: datum)
            einheit = i
            let zeit = TrainingsplanRegeln.vorschlagZeit(trainingstag: tag, beginnMinuten: beginn, kalender: kalender)
            guard zeit > jetzt.addingTimeInterval(60), plan.vorschlaege[datum]?.angenommen != true,
                  plan.einheiten.indices.contains(i) else { continue }
            let e = plan.einheiten[i]
            let wann = kalender.isDate(zeit, inSameDayAs: tag) ? "Heute" : "Morgen"
            let inhalt = UNMutableNotificationContent()
            if plan.nurEMS {
                inhalt.title = "\(wann) ist EMS-Training"
                inhalt.body = "Trink vorher genug Wasser. Scotty hat dir ein paar Tipps für danach hingelegt."
            } else {
                inhalt.title = "\(wann): \(e.titel)"
                inhalt.body = "Dein Training ist vorbereitet, \(e.uebungen.count) Übungen. Übernehmen oder anpassen?"
            }
            inhalt.sound = .default
            inhalt.threadIdentifier = "scotty.plan"
            inhalt.userInfo = ["ziel": "training"]
            let k = kalender.dateComponents([.year, .month, .day, .hour, .minute], from: zeit)
            try? await zentrum.add(UNNotificationRequest(identifier: praefix + "tag." + datum, content: inhalt,
                                                         trigger: UNCalendarNotificationTrigger(dateMatching: k, repeats: false)))
        }

        if !plan.wunsch.festeTage, let zeit = TrainingsplanRegeln.wochenFrageZeit(nach: jetzt, kalender: kalender) {
            let woche = TrainingsplanRegeln.frageWoche(jetzt: zeit, kalender: kalender)
            if plan.wochen[TrainingsplanRegeln.wochenSchluessel(woche)] == nil {
                let inhalt = UNMutableNotificationContent()
                inhalt.title = "Wann trainierst du nächste Woche?"
                inhalt.body = "Leg deine \(plan.wunsch.proWoche) Trainingstage fest, dann plant Scotty die Einheiten."
                inhalt.sound = .default
                inhalt.threadIdentifier = "scotty.plan"
                inhalt.userInfo = ["ziel": "woche"]
                let k = kalender.dateComponents([.year, .month, .day, .hour, .minute], from: zeit)
                try? await zentrum.add(UNNotificationRequest(identifier: praefix + "woche", content: inhalt,
                                                             trigger: UNCalendarNotificationTrigger(dateMatching: k, repeats: false)))
            }
        }
    }
}
