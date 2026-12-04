import Foundation

/// Zeitangaben nach Datenvertrag: ISO 8601 mit Zeitzonen-Offset, z. B. `2026-11-18T19:03:57+01:00`.
/// Geschrieben wird immer mit `±HH:MM` (nie `Z`), gelesen werden auch `Z`, `±HHMM` und Sekundenbruchteile.
public enum VertragsZeit {

    /// Formatiert `datum` in der Zeitzone `zone` (Standard: aktuelle Zeitzone des Geräts).
    public static func text(_ datum: Date, zone: TimeZone = .current) -> String {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zone
        let k = kalender.dateComponents([.year, .month, .day, .hour, .minute, .second], from: datum)
        let versatz = zone.secondsFromGMT(for: datum)
        let vorzeichen = versatz < 0 ? "-" : "+"
        let betrag = abs(versatz)
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d%@%02d:%02d",
                      k.year ?? 0, k.month ?? 0, k.day ?? 0, k.hour ?? 0, k.minute ?? 0, k.second ?? 0,
                      vorzeichen, betrag / 3600, (betrag % 3600) / 60)
    }

    /// Liest eine Vertragszeit. Gibt `nil` zurück, wenn der Text nicht passt.
    public static func datum(_ text: String) -> Date? {
        let z = Array(text.trimmingCharacters(in: .whitespaces).utf8)
        guard z.count >= 19 else { return nil }
        func zahl(_ von: Int, _ laenge: Int) -> Int? {
            guard von + laenge <= z.count else { return nil }
            var wert = 0
            for i in von..<(von + laenge) {
                let b = z[i]
                guard b >= 48, b <= 57 else { return nil }
                wert = wert * 10 + Int(b - 48)
            }
            return wert
        }
        guard let jahr = zahl(0, 4), z[4] == 45, let monat = zahl(5, 2), z[7] == 45, let tag = zahl(8, 2),
              z[10] == 84 || z[10] == 116 || z[10] == 32,
              let stunde = zahl(11, 2), z[13] == 58, let minute = zahl(14, 2), z[16] == 58, let sekunde = zahl(17, 2)
        else { return nil }
        var i = 19
        var bruch = 0.0
        if i < z.count, z[i] == 46 || z[i] == 44 {
            i += 1
            var faktor = 0.1
            while i < z.count, z[i] >= 48, z[i] <= 57 {
                bruch += Double(z[i] - 48) * faktor
                faktor /= 10
                i += 1
            }
        }
        var versatz = 0
        if i < z.count {
            if z[i] == 90 || z[i] == 122 { // Z
                i += 1
            } else if z[i] == 43 || z[i] == 45 { // + / -
                let negativ = z[i] == 45
                i += 1
                guard let h = zahl(i, 2) else { return nil }
                i += 2
                var m = 0
                if i < z.count, z[i] == 58 { i += 1 }
                if i < z.count {
                    guard let mm = zahl(i, 2) else { return nil }
                    m = mm
                    i += 2
                }
                versatz = (h * 3600 + m * 60) * (negativ ? -1 : 1)
            } else {
                return nil
            }
        } else {
            // Ohne Zeitzone: als Gerätezeit verstehen (Vertrag verlangt eigentlich einen Offset).
            versatz = TimeZone.current.secondsFromGMT()
        }
        guard i == z.count else { return nil }
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = TimeZone(secondsFromGMT: versatz) ?? .gmt
        let k = DateComponents(year: jahr, month: monat, day: tag, hour: stunde, minute: minute, second: sekunde)
        guard (1...12).contains(monat), (1...31).contains(tag), let basis = kalender.date(from: k) else { return nil }
        return basis.addingTimeInterval(bruch)
    }

    /// Tagesangabe `JJJJ-MM-TT` (gregorianisch, Gerätezeitzone). Die eine Stelle für Tageskennungen (B1): Wer einen Tag
    /// als Text braucht, nimmt eine der drei `tagText`-Formen.
    public static func tagText(_ datum: Date, zone: TimeZone = .current) -> String {
        tagText(datum, kalender: gregorianisch(zone))
    }

    /// Tagesangabe `JJJJ-MM-TT` in der Zeitzone des Kalenders (Bio-Tag, Erinnerungen, Claude-Tageslimit). Immer
    /// gregorianisch, auch wenn auf dem Gerät ein anderer Kalender eingestellt ist (buddhistisch wäre sonst
    /// „2569-11-30“), denn `tag(_:)`, Einträge, Health und Band rechnen gregorianisch (F37).
    public static func tagText(_ datum: Date, kalender: Calendar) -> String {
        let k = gregorianisch(kalender.timeZone).dateComponents([.year, .month, .day], from: datum)
        return tagText(jahr: k.year ?? 0, monat: k.month ?? 0, tag: k.day ?? 0)
    }

    /// Gregorianisches Jahr in der Zeitzone (Alter aus dem Geburtsjahr), egal welcher Kalender eingestellt ist (F37).
    public static func jahr(_ datum: Date, zone: TimeZone = .current) -> Int {
        gregorianisch(zone).component(.year, from: datum)
    }

    static func gregorianisch(_ zone: TimeZone) -> Calendar {
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zone
        return kalender
    }

    /// Tagesangabe `JJJJ-MM-TT` aus Jahr, Monat und Tag (gelesene Daten: Band, Laborbefund).
    public static func tagText(jahr: Int, monat: Int, tag: Int) -> String {
        String(format: "%04d-%02d-%02d", jahr, monat, tag)
    }

    /// Liest `JJJJ-MM-TT` als Tagesbeginn in der Gerätezeitzone.
    public static func tag(_ text: String, zone: TimeZone = .current) -> Date? {
        let teile = text.split(separator: "-")
        guard teile.count == 3, let j = Int(teile[0]), let m = Int(teile[1]), let t = Int(teile[2]) else { return nil }
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zone
        return kalender.date(from: DateComponents(year: j, month: m, day: t))
    }
}
