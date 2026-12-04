import Foundation

/// Ein Block einer Trainingseinheit: eine Übung oder die zwei Übungen eines Supersatzes/Verbundsatzes zusammen.
public struct TrainingsBlock: Identifiable, Hashable, Sendable {
    public var uebungen: [EinheitsUebung]
    public var verbund: Verbundart?
    /// Beginn laut Auswertung (früheste Uhrzeit der Übungen) und Ende = Beginn des nächsten Blocks.
    public var beginn: Date?
    public var ende: Date?

    public var id: String { uebungen.map(\.uebung).joined(separator: "+") }
    /// „Bankdrücken + Seitheben Maschine“
    public var titel: String { uebungen.map(\.uebung).joined(separator: " + ") }
    public var runden: Int { uebungen.map(\.saetze.count).max() ?? 0 }
    public var ohneSaetze: Bool { uebungen.allSatisfy(\.saetze.isEmpty) }
}

/// Ein Tag im Kalender des Trainingstagebuchs (`nil` in der Wochenzeile = Tag eines anderen Monats).
public struct TagebuchTag: Identifiable, Hashable, Sendable {
    public var datum: Date
    public var nummer: Int
    public var einheit: Einheit?
    public var istHeute: Bool
    public var id: Date { datum }
}

public enum Tagebuch {
    /// Fasst die Übungen einer Einheit zu Blöcken zusammen. Zwei Übungen gehören zusammen, wenn eine die andere als
    /// Partner nennt (eine Seite reicht – die Auswertung schreibt den Partner nicht immer auf beiden Seiten gleich).
    public static func bloecke(_ e: Einheit, kalender: Calendar) -> [TrainingsBlock] {
        func gleich(_ a: String?, _ b: String) -> Bool { a.map { Textform.kompakt($0) == Textform.kompakt(b) } ?? false }
        let tag = VertragsZeit.tag(e.datum, zone: kalender.timeZone)
        func zeit(_ u: EinheitsUebung) -> Date? {
            guard let tag, let teile = u.uhrzeit?.split(separator: ":"), teile.count >= 2, let h = Int(teile[0]), let m = Int(teile[1])
            else { return nil }
            return kalender.date(bySettingHour: h, minute: m, second: 0, of: tag)
        }
        var verbraucht = Set<Int>()
        var bloecke: [TrainingsBlock] = []
        for (i, u) in e.uebungen.enumerated() where !verbraucht.contains(i) {
            verbraucht.insert(i)
            var paar = [u]
            if let j = e.uebungen.indices.first(where: { j in
                !verbraucht.contains(j) && (gleich(u.partner, e.uebungen[j].uebung) || gleich(e.uebungen[j].partner, u.uebung))
            }) {
                verbraucht.insert(j)
                paar.append(e.uebungen[j])
            }
            bloecke.append(TrainingsBlock(uebungen: paar, verbund: paar.count == 2 ? (u.verbund ?? paar[1].verbund ?? .supersatz) : nil,
                                          beginn: paar.compactMap(zeit).min(), ende: nil))
        }
        // Ende eines Blocks ist der Beginn des nächsten späteren; der letzte bleibt offen.
        let beginne = bloecke.compactMap(\.beginn).sorted()
        for i in bloecke.indices {
            guard let b = bloecke[i].beginn else { continue }
            bloecke[i].ende = beginne.first { $0 > b }
        }
        return bloecke
    }

    /// Ende eines Blocks für die Pulskurve: Beginn des nächsten; ohne Sätze mit Dauer (Laufband, Workout einer Uhr)
    /// höchstens die Dauer (sonst reichte ein Lauf am Morgen bis zum Studio am Abend). Ohne nächsten Block die Dauer,
    /// sonst 20 Minuten.
    public static func blockEnde(_ b: TrainingsBlock, von: Date) -> Date {
        let dauer = b.uebungen.first?.dauerMin
        let nachDauer = von.addingTimeInterval(Double(dauer ?? 20) * 60)
        guard let ende = b.ende else { return nachDauer }
        return b.ohneSaetze && dauer != nil ? min(ende, nachDauer) : ende
    }

    /// Zeitraum eines Trainings für die Pulskurve: die längste Band-Einheit der Art „Training“ an diesem Tag, sonst von
    /// der ersten Übung bis zum Ende der letzten (ihre Dauer, sonst 20 Minuten nach ihrem Beginn). `nil` ohne Band und
    /// ohne Uhrzeiten.
    public static func trainingsZeit(_ e: Einheit, bloecke: [TrainingsBlock], bandTage: [BandTag]) -> (von: Date, bis: Date)? {
        if let t = bandTage.first(where: { $0.datum == e.datum })?.einheiten.filter({ $0.art == .training }).max(by: { $0.min < $1.min }) {
            return (t.von, t.bis)
        }
        let beginne = bloecke.compactMap(\.beginn)
        guard let a = beginne.min(), let letzter = bloecke.filter({ $0.beginn != nil }).max(by: { $0.beginn! < $1.beginn! }),
              let b = letzter.beginn else { return nil }
        return (a, b.addingTimeInterval(Double(letzter.uebungen.first?.dauerMin ?? 20) * 60))
    }

    /// Die Wochen eines Monats, Montag zuerst; Tage anderer Monate sind `nil`.
    public static func monat(_ monat: Date, einheiten: [Einheit], heute: Date, kalender: Calendar) -> [[TagebuchTag?]] {
        var k = kalender
        k.firstWeekday = 2
        guard let bereich = k.range(of: .day, in: .month, for: monat),
              let erster = k.date(from: k.dateComponents([.year, .month], from: monat)) else { return [] }
        let nachDatum = Dictionary(einheiten.map { ($0.datum, $0) }, uniquingKeysWith: { a, _ in a })
        let versatz = (k.component(.weekday, from: erster) + 5) % 7   // Montag = 0
        var zellen: [TagebuchTag?] = Array(repeating: nil, count: versatz)
        for n in bereich {
            guard let d = k.date(byAdding: .day, value: n - 1, to: erster) else { continue }
            zellen.append(TagebuchTag(datum: d, nummer: n, einheit: nachDatum[VertragsZeit.tagText(d, zone: k.timeZone)],
                                      istHeute: k.isDate(d, inSameDayAs: heute)))
        }
        while zellen.count % 7 != 0 { zellen.append(nil) }
        return stride(from: 0, to: zellen.count, by: 7).map { Array(zellen[$0..<$0 + 7]) }
    }
}
