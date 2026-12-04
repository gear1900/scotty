import AlarmKit
import SwiftUI

/// Stellt die in Scotty geplanten Wecker als echte Systemwecker (AlarmKit, iOS 26): Sie klingeln auch im Stumm- und
/// Fokusmodus. Gestellt wird nur im Vordergrund – beim Speichern auf der Wecker-Seite und bei jedem Öffnen der App.
/// Ob AlarmKit das auch aus dem Hintergrund zulässt, ist nicht belegt; Scotty verlässt sich nicht darauf.
///
/// „Stopp“ und „Schlummern“ kommen beide von AlarmKit: Schlummern ist der zweite Knopf mit dem Verhalten
/// `.countdown`, danach klingelt der Wecker nach `schlummerMinuten` wieder. Die Karte für die Zeit dazwischen liegt in
/// der Widget-Erweiterung (`WeckerKarte`). Bewusst ohne eigenen Stopp-Intent: Mit eigenem Intent müsste Scotty den
/// Wecker selbst beenden – ein Fehler dort hieße, dass er nicht aufhört zu klingeln.
@MainActor
@Observable
final class WeckerPlaner {
    static let shared = WeckerPlaner()
    /// So lange schlummert der Wecker (wie in der Uhr-App).
    static let schlummerMinuten = 9

    enum Erlaubnis: Equatable { case unbekannt, erlaubt, abgelehnt }

    private(set) var erlaubnis: Erlaubnis = .unbekannt
    /// Klartext, wenn das Stellen zuletzt nicht geklappt hat.
    private(set) var fehler: String?
    /// So viele Wecker stehen gerade im System.
    private(set) var gestellt = 0

    @ObservationIgnored private let speicher = UserDefaults.standard

    func pruefen() {
        switch AlarmManager.shared.authorizationState {
        case .authorized: erlaubnis = .erlaubt
        case .denied: erlaubnis = .abgelehnt
        case .notDetermined: erlaubnis = .unbekannt
        @unknown default: erlaubnis = .unbekannt
        }
    }

    /// Fragt die Erlaubnis an (nur auf Tipp des Nutzers).
    func anfragen() async {
        do {
            let neu = try await AlarmManager.shared.requestAuthorization()
            erlaubnis = neu == .authorized ? .erlaubt : (neu == .denied ? .abgelehnt : .unbekannt)
        } catch {
            fehler = "Die Erlaubnis für Wecker ließ sich nicht anfragen."
        }
    }

    /// Bringt die Systemwecker auf den Stand der Liste. Gibt die Kennungen einmaliger Wecker zurück, die schon
    /// geklingelt haben – der Aufrufer schaltet sie aus.
    @discardableResult
    func abgleichen(_ wecker: [Wecker], jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) async -> [UUID] {
        pruefen()
        guard erlaubnis == .erlaubt else { return [] }
        let manager = AlarmManager.shared
        var einmalig = (speicher.dictionary(forKey: "weckerEinmalig") as? [String: Double]) ?? [:]

        // Einmalige Wecker, deren Zeit vorbei ist, sind erledigt.
        var erledigt: [UUID] = []
        for w in wecker where w.an && w.tage.isEmpty {
            if let t = einmalig[w.id.uuidString], t <= jetzt.timeIntervalSince1970 {
                erledigt.append(w.id)
                einmalig[w.id.uuidString] = nil
            }
        }
        let soll = wecker.filter { $0.an && !erledigt.contains($0.id) }
        let vorhanden = (try? manager.alarms) ?? []

        // Alles weg, was nicht (mehr) geplant ist.
        for a in vorhanden where !soll.contains(where: { $0.id == a.id }) { try? manager.cancel(id: a.id) }
        for id in einmalig.keys where !soll.contains(where: { $0.id.uuidString == id }) { einmalig[id] = nil }

        // Neu stellen, was fehlt oder sich geändert hat.
        var signaturen = (speicher.dictionary(forKey: "weckerSignaturen") as? [String: String]) ?? [:]
        var fehlgeschlagen = false
        for w in soll {
            let signatur = "\(w.minuten)|\(w.tage.sorted())|\(w.name ?? "")|schlummern\(Self.schlummerMinuten)"
            let steht = vorhanden.contains { $0.id == w.id }
            if steht, signaturen[w.id.uuidString] == signatur { continue }
            if steht { try? manager.cancel(id: w.id) }
            do {
                let plan: Alarm.Schedule
                if w.tage.isEmpty {
                    guard let zeit = WeckerRechnung.naechster([w], jetzt: jetzt, kalender: kalender)?.zeit else { continue }
                    plan = .fixed(zeit)
                    einmalig[w.id.uuidString] = zeit.timeIntervalSince1970
                } else {
                    plan = .relative(.init(time: .init(hour: w.minuten / 60, minute: w.minuten % 60),
                                           repeats: .weekly(Self.wochentage(w.tage))))
                }
                let schlummern = Alarm.CountdownDuration(preAlert: nil, postAlert: Double(Self.schlummerMinuten) * 60)
                _ = try await manager.schedule(
                    id: w.id,
                    configuration: AlarmManager.AlarmConfiguration(countdownDuration: schlummern, schedule: plan,
                                                                   attributes: Self.aussehen(w)))
                signaturen[w.id.uuidString] = signatur
            } catch {
                fehlgeschlagen = true
            }
        }
        for id in signaturen.keys where !soll.contains(where: { $0.id.uuidString == id }) { signaturen[id] = nil }
        speicher.set(signaturen, forKey: "weckerSignaturen")
        speicher.set(einmalig, forKey: "weckerEinmalig")
        gestellt = ((try? manager.alarms) ?? []).count
        fehler = fehlgeschlagen ? "Mindestens ein Wecker ließ sich nicht stellen. Öffne die Wecker-Seite und speichere ihn noch einmal." : nil
        return erledigt
    }

    /// So sieht der klingelnde Wecker aus: Titel, „Stopp“ und „Schlummern“.
    private static func aussehen(_ w: Wecker) -> AlarmAttributes<WeckerMeta> {
        let name = w.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let titel: LocalizedStringResource = name.isEmpty ? "Aufstehen" : "\(name)"
        let alarm = AlarmPresentation.Alert(
            title: titel,
            stopButton: AlarmButton(text: "Stopp", textColor: .white, systemImageName: "stop.fill"),
            secondaryButton: AlarmButton(text: "Schlummern", textColor: .white, systemImageName: "zzz"),
            secondaryButtonBehavior: .countdown)
        let pause = AlarmPresentation.Countdown(title: "Schlummern")
        return AlarmAttributes(presentation: AlarmPresentation(alert: alarm, countdown: pause), tintColor: Color.accentColor)
    }

    static func wochentage(_ tage: Set<Int>) -> [Locale.Weekday] {
        let alle: [Int: Locale.Weekday] = [1: .sunday, 2: .monday, 3: .tuesday, 4: .wednesday, 5: .thursday, 6: .friday, 7: .saturday]
        return Wochentage.reihenfolge.filter(tage.contains).compactMap { alle[$0] }
    }
}
