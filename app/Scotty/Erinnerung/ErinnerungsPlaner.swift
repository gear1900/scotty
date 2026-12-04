import Foundation
import UserNotifications

/// Adapter zwischen den reinen Regeln (`Kern/Erinnerung`) und den lokalen Mitteilungen des Systems.
///
/// Ablauf von `planen`: (1) Zustand laden, (2) alles, was beim letzten Mal geplant war und dessen Zeit vorbei ist,
/// gilt als gesendet, (3) neu rechnen, (4) alle ausstehenden Mitteilungen mit dem Präfix `scotty.erinnerung.` entfernen
/// und die neuen eintragen, (5) Zustand speichern. Idempotent und schnell; darf nach jedem Eintrag und jedem Öffnen der
/// App aufgerufen werden. Aufrufe laufen nacheinander, nie gleichzeitig.
///
/// Warum „vergangen = gesendet“ statt auf das Zustellen zu horchen: Der Planer läuft nur, wenn die App läuft, und
/// iOS meldet eine zugestellte Mitteilung an eine ruhende App nicht. Ob der Nutzer sie gesehen hat (Fokus, Stumm), ist
/// unerheblich: Die Regeln bleiben so mit dem Tagesdeckel und „jede Art einmal pro Tag“ stimmig, und es kommt nie
/// etwas doppelt. Der Preis: Eine unterdrückte Mitteilung kommt heute nicht wieder.
@MainActor
final class ErinnerungsPlaner {
    static let shared = ErinnerungsPlaner()

    /// Kennung für `BGAppRefreshTask` (muss in `BGTaskSchedulerPermittedIdentifiers` stehen). Registrieren und
    /// nachplanen macht die Hauptsitzung: Im Handler genügt ein Aufruf von `planen`.
    static let auffrischKennung = "de.jopfattheicher.scotty.erinnerung.auffrischen"

    /// Als `UNUserNotificationCenter.current().delegate` setzen, damit Erinnerungen auch bei offener App erscheinen.
    let anzeige = ErinnerungsAnzeige()

    private var vorherige: Task<[GeplanteErinnerung], Never>?

    /// Fragt die Erlaubnis an (nur auf Tipp des Nutzers, einmalig sinnvoll). `true` = erlaubt.
    func erlaubnisAnfragen() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func erlaubnisStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Entfernt alle Mitteilungen des Planers (z. B. wenn der Nutzer Erinnerungen ausschaltet).
    func alleEntfernen() async {
        // Hinter ein laufendes Planen einreihen, sonst trägt es seine Mitteilungen danach wieder ein (Prüfer-Fund 14).
        let davor = vorherige
        let aufgabe = Task { @MainActor () -> [GeplanteErinnerung] in
            _ = await davor?.value
            return []
        }
        vorherige = aufgabe
        _ = await aufgabe.value
        let zentrum = UNUserNotificationCenter.current()
        let ids = await zentrum.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(GeplanteErinnerung.praefix) }
        zentrum.removePendingNotificationRequests(withIdentifiers: ids)
    }

    /// Plant die restlichen Erinnerungen des Tages neu, dazu die Supplement-Erinnerungen der nächsten Tage
    /// (`voraus`). Gibt zurück, was eingetragen wurde.
    @discardableResult
    func planen(lage: ErinnerungsLage, voraus: [ErinnerungsSupplement] = [], zustandsDatei: URL,
                abendbericht: (@Sendable (ErinnerungsLage) async -> String)? = nil,
                jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) async -> [GeplanteErinnerung] {
        let davor = vorherige
        let aufgabe = Task { @MainActor () -> [GeplanteErinnerung] in
            _ = await davor?.value
            return await self.durchfuehren(lage: lage, voraus: voraus, datei: zustandsDatei, abendbericht: abendbericht,
                                           jetzt: jetzt, kalender: kalender)
        }
        vorherige = aufgabe
        return await aufgabe.value
    }

    private func durchfuehren(lage: ErinnerungsLage, voraus: [ErinnerungsSupplement], datei: URL,
                              abendbericht: (@Sendable (ErinnerungsLage) async -> String)?,
                              jetzt: Date, kalender: Calendar) async -> [GeplanteErinnerung] {
        var zustand = ErinnerungsSpeicher.laden(datei, jetzt: jetzt, kalender: kalender)
        zustand.geplantUebernehmen(jetzt: jetzt, kalender: kalender)
        let plan = await ErinnerungsPlan.gesamt(lage: lage, zustand: zustand, voraus: voraus, abendbericht: abendbericht,
                                                jetzt: jetzt, kalender: kalender)

        let zentrum = UNUserNotificationCenter.current()
        let alte = await zentrum.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(GeplanteErinnerung.praefix) }
        zentrum.removePendingNotificationRequests(withIdentifiers: alte)

        var eingetragen: [GeplanteErinnerung] = []
        let erlaubt = await erlaubnisStatus()
        if erlaubt == .authorized || erlaubt == .provisional || erlaubt == .ephemeral {
            for p in plan where p.zeit > Zeitgeber.jetzt.addingTimeInterval(1) {
                let inhalt = UNMutableNotificationContent()
                inhalt.title = p.titel
                inhalt.body = p.text
                inhalt.sound = .default
                inhalt.threadIdentifier = "scotty.erinnerung"
                inhalt.userInfo = ["art": p.art.rawValue, "datum": p.datum]
                if p.art == .supplement {
                    // F16: Knöpfe nach der Uhrzeit der Mitteilung, die der Kern beim Planen wählt (lange drücken bzw.
                    // aufziehen).
                    inhalt.categoryIdentifier = (p.knoepfe ?? .tag).rawValue
                    inhalt.userInfo["namen"] = p.namen
                }
                let komponenten = kalender.dateComponents([.year, .month, .day, .hour, .minute, .second], from: p.zeit)
                let ausloeser = UNCalendarNotificationTrigger(dateMatching: komponenten, repeats: false)
                do {
                    try await zentrum.add(UNNotificationRequest(identifier: p.kennung, content: inhalt, trigger: ausloeser))
                    eingetragen.append(p)
                } catch { continue }
            }
        }
        // Der Abendbericht wird mit Text gemerkt: Er steht ab 20:30 auch auf „Heute“ (F32).
        zustand.geplant = eingetragen.map(ErinnerungsZustand.Geplant.init)
        ErinnerungsSpeicher.speichern(zustand, in: datei)
        return eingetragen
    }
}

/// Der Kern plant über sein Protokoll `Erinnerungsdienst` (B9); die App übergibt ihm diesen Planer.
extension ErinnerungsPlaner: Erinnerungsdienst {
    func planen(lage: ErinnerungsLage, voraus: [ErinnerungsSupplement], zustandsDatei: URL,
                abendbericht: @escaping @Sendable (ErinnerungsLage) async -> String, jetzt: Date) async {
        _ = await planen(lage: lage, voraus: voraus, zustandsDatei: zustandsDatei, abendbericht: abendbericht, jetzt: jetzt,
                         kalender: .current)
    }

    func anzeigeEinrichten() {
        let zentrum = UNUserNotificationCenter.current()
        zentrum.delegate = anzeige
        zentrum.setNotificationCategories(ErinnerungsAnzeige.supplementKategorien)
    }
}

/// Zeigt Erinnerungen auch dann, wenn Scotty im Vordergrund ist.
final class ErinnerungsAnzeige: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    /// Mitteilungen des Trainingsplans (`TrainingsplanMitteilungen`) beginnen hiermit.
    static let planPraefix = "scotty.plan."
    /// Wird mit `userInfo["ziel"]` aufgerufen, wenn eine Mitteilung angetippt wurde (setzt die App).
    @MainActor static var beiTipp: ((String) -> Void)?

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        let id = notification.request.identifier
        return id.hasPrefix(GeplanteErinnerung.praefix) || id.hasPrefix(Self.planPraefix) ? [.banner, .sound] : []
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        if let knopf = SupplementKnopf(rawValue: response.actionIdentifier) {
            let namen = info["namen"] as? [String] ?? []
            await SupplementAntwort.ausfuehren(knopf, namen: namen)
            return
        }
        guard let ziel = info["ziel"] as? String else { return }
        await MainActor.run { Self.beiTipp?(ziel) }
    }

    /// Die Knöpfe der Supplement-Mitteilung (F16), je Kategorie (vor 18 Uhr, ab 18 Uhr, um 21 Uhr). „Aussetzen …“
    /// öffnet Scotty mit der Auswahl der Dauer, die anderen laufen im Hintergrund.
    static var supplementKategorien: Set<UNNotificationCategory> {
        Set(SupplementKnopf.Kategorie.allCases.map { kategorie in
            let knoepfe = kategorie.knoepfe.map { k in
                UNNotificationAction(identifier: k.rawValue, title: k.titel, options: k.oeffnetApp ? [.foreground] : [])
            }
            return UNNotificationCategory(identifier: kategorie.rawValue, actions: knoepfe, intentIdentifiers: [])
        })
    }
}

/// Führt einen Knopf der Supplement-Mitteilung aus (F16). Immer im echten Kern, wie die Knöpfe der Widgets.
@MainActor
enum SupplementAntwort {
    static func ausfuehren(_ knopf: SupplementKnopf, namen: [String]) async {
        switch knopf {
        case .aussetzen:
            Navigation.shared.anfordern(.uebersicht(.essen))
            UebersichtZustand.shared.supplementPauseFragen = true
        case .genommen, .heuteAbend, .um21, .morgenFrueh:
            let kern = ScottyKern.app
            await WidgetZentrale.shared.kernStarten(kern)
            switch knopf {
            case .genommen: await kern.supplementeAbhaken(namen)
            case .heuteAbend: await kern.supplementHeuteAbend()
            case .um21: await kern.supplementUm21()
            case .morgenFrueh: await kern.supplementMorgenFrueh(namen)
            case .aussetzen: break
            }
            await WidgetZentrale.shared.abgleichen(kern)
        }
    }
}
