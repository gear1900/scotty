import Foundation

/// Die eine Uhr der App: `Zeitgeber.jetzt` statt `Date()`. Sie geht wie die echte Uhr, außer
/// - im Demo-Modus mit `-demo-zeit 2026-11-30T14:30`: Dann beginnt sie zu dieser Zeit und läuft von da normal weiter
///   (Bildschirm-Rundgang `werkzeuge/bildschirme.sh`, damit die Bilder von Lauf zu Lauf gleich bleiben);
/// - in Debug-Builds mit der Umgebungsvariable `SCOTTY_JETZT` im selben Format (Testlauf um 23:59 oder 00:01, um zu
///   zeigen, dass kein Test an der echten Uhr hängt; `TEST_RUNNER_SCOTTY_JETZT=… xcodebuild test …`).
/// Logik bekommt die Zeit weiter als Parameter (`jetzt: Date = Zeitgeber.jetzt`, Bauregel 3 in `CLAUDE.md`).
/// Erweiterungen und Watch kennen den Kern nicht und nehmen die echte Uhr.
public enum Zeitgeber {
    /// Abstand zur echten Uhr in Sekunden (0 außerhalb von Demo und Testlauf), beim ersten Zugriff festgelegt.
    public static let versatz: TimeInterval = versatz()

    public static var jetzt: Date { Date().addingTimeInterval(versatz) }

    /// Rechnet eine Zeit der echten Uhr (z. B. `TimelineView`-Takt) in die Zeit der App um.
    public static func von(_ echt: Date) -> Date { echt.addingTimeInterval(versatz) }

    /// Startargumente und Umgebung lesen: wie weit die App-Uhr von der echten abweicht.
    static func versatz(argumente: [String] = ProcessInfo.processInfo.arguments,
                        umgebung: [String: String] = ProcessInfo.processInfo.environment,
                        echt: Date = Date(), zone: TimeZone = .current) -> TimeInterval {
        var text: String?
        if DemoModus.ziel(argumente: argumente) != nil, let i = argumente.firstIndex(of: DemoModus.zeitArgument),
           i + 1 < argumente.count {
            text = argumente[i + 1]
        }
        #if DEBUG
        if text == nil { text = umgebung["SCOTTY_JETZT"] }
        #endif
        guard let text, let ziel = zeitpunkt(text, zone: zone) else { return 0 }
        return ziel.timeIntervalSince(echt)
    }

    /// Liest „2026-11-30T14:30“ oder „2026-11-30T14:30:05“ (Ortszeit in `zone`) oder eine Vertragszeit mit Zone
    /// („2026-11-30T14:30:05+01:00“). `nil`, wenn der Text nicht passt.
    public static func zeitpunkt(_ text: String, zone: TimeZone = .current) -> Date? {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.count > 19, let d = VertragsZeit.datum(t) { return d }
        let teile = t.split(whereSeparator: { $0 == "T" || $0 == " " })
        guard teile.count == 2 else { return nil }
        let tag = teile[0].split(separator: "-").compactMap { Int($0) }
        let uhr = teile[1].split(separator: ":").compactMap { Int($0) }
        guard tag.count == 3, uhr.count == 2 || uhr.count == 3 else { return nil }
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zone
        let k = DateComponents(year: tag[0], month: tag[1], day: tag[2], hour: uhr[0], minute: uhr[1],
                               second: uhr.count == 3 ? uhr[2] : 0)
        guard let d = kalender.date(from: k), kalender.dateComponents([.year, .month, .day, .hour, .minute], from: d)
                == DateComponents(year: tag[0], month: tag[1], day: tag[2], hour: uhr[0], minute: uhr[1]) else { return nil }
        return d
    }
}

extension Calendar {
    /// Wie `isDateInToday`, aber nach der Uhr der App (`Zeitgeber`).
    public func istHeute(_ d: Date, jetzt: Date = Zeitgeber.jetzt) -> Bool { isDate(d, inSameDayAs: jetzt) }

    /// Wie `isDateInYesterday`, nach der Uhr der App.
    public func istGestern(_ d: Date, jetzt: Date = Zeitgeber.jetzt) -> Bool {
        guard let gestern = date(byAdding: .day, value: -1, to: jetzt) else { return false }
        return isDate(d, inSameDayAs: gestern)
    }

    /// Wie `isDateInTomorrow`, nach der Uhr der App.
    public func istMorgen(_ d: Date, jetzt: Date = Zeitgeber.jetzt) -> Bool {
        guard let morgen = date(byAdding: .day, value: 1, to: jetzt) else { return false }
        return isDate(d, inSameDayAs: morgen)
    }
}
