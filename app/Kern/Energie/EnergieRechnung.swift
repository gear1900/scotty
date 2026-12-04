import Foundation

/// Koffein im Körper und die Energiekurve des Tages. Beides sind Modelle (Faustregeln), keine Messungen:
/// - Koffein: Aufnahme über 45 Minuten, danach Abbau mit 5 Stunden Halbwertszeit.
/// - Energie: drei Teile. (1) Innere Uhr: Grundform aus Aufwachzeit und gewohnter Schlafenszeit (Anlauf,
///   Vormittagshoch, Nachmittagstief, Abendhoch, Runterfahren). (2) Schlafdruck: Die letzte Nacht gegen den
///   Schlafbedarf zählt am stärksten, die übrige Schlafschuld schwächer; er wächst über den Tag. (3) Koffein hebt
///   die Kurve, solange es im Körper ist. Vorbild ist das Zwei-Prozess-Modell der Schlafforschung; die Gewichte
///   sind Faustwerte.
public struct KoffeinDosis: Sendable, Equatable {
    public var zeit: Date
    public var mg: Double

    public init(zeit: Date, mg: Double) {
        self.zeit = zeit; self.mg = mg
    }
}

/// Der Wachtag, auf den sich die Kurven beziehen.
public struct EnergieTag: Sendable, Equatable {
    public var aufgewacht: Date
    public var schlafenszeit: Date
    public var schuldMin: Int
    /// Schlaf der letzten Nacht und der Bedarf, gegen den sie zählt (`nil`: keine Nacht vom Band).
    public var nachtMin: Int?
    public var bedarfMin: Int
    /// `true`: Aufwachzeit kommt vom Band. `false`: angenommen (kein Band oder noch keine Nacht).
    public var gemessen: Bool

    public init(aufgewacht: Date, schlafenszeit: Date, schuldMin: Int, gemessen: Bool, nachtMin: Int? = nil,
                bedarfMin: Int = 480) {
        self.aufgewacht = aufgewacht; self.schlafenszeit = schlafenszeit; self.schuldMin = schuldMin
        self.gemessen = gemessen; self.nachtMin = nachtMin; self.bedarfMin = bedarfMin
    }

    /// Was der letzten Nacht zum Bedarf fehlt (Minuten; negativ: länger geschlafen, höchstens eine Stunde zählt).
    public var nachtFehlt: Int { nachtMin.map { max(-60, bedarfMin - $0) } ?? 0 }

    public var stunden: Double { schlafenszeit.timeIntervalSince(aufgewacht) / 3600 }
}

public struct EnergiePhase: Sendable, Equatable, Identifiable {
    public var name: String
    public var von: Date
    public var bis: Date

    public var id: String { name }
}

public enum EnergieRechnung {
    public static let halbwertStunden = 5.0
    public static let aufnahmeStunden = 0.75
    /// Unter dieser Restmenge zur Schlafenszeit gilt Koffein hier als unkritisch (Faustwert, keine Norm).
    public static let schlafGrenzeMg = 50.0
    /// Eine Tasse Filterkaffee als Rechengröße für „letzter Kaffee bis“.
    public static let tasseMg = 95.0

    // MARK: Koffein

    /// Koffein im Körper zum Zeitpunkt `t` (mg).
    public static func koffein(_ dosen: [KoffeinDosis], um t: Date) -> Double {
        dosen.reduce(0) { summe, d in
            let h = t.timeIntervalSince(d.zeit) / 3600
            guard h > 0, d.mg > 0 else { return summe }
            return summe + d.mg * min(1, h / aufnahmeStunden) * pow(0.5, h / halbwertStunden)
        }
    }

    /// Bis wann eine weitere Tasse noch geht, ohne dass zur Schlafenszeit mehr als die Grenze übrig ist.
    /// `nil`: Schon ohne weitere Tasse liegt die Restmenge an der Grenze oder darüber.
    public static func letzteTasseBis(_ dosen: [KoffeinDosis], schlafenszeit: Date, tasse: Double = tasseMg) -> Date? {
        let frei = schlafGrenzeMg - koffein(dosen, um: schlafenszeit)
        guard frei > 0 else { return nil }
        guard tasse > frei else { return schlafenszeit }
        let stunden = halbwertStunden * log2(tasse / frei)
        return schlafenszeit.addingTimeInterval(-stunden * 3600)
    }

    // MARK: Wachtag

    /// Wachtag für `jetzt`: Aufwachzeit der Nacht von heute (sonst 07:00 angenommen), Schlafenszeit aus den
    /// Einschlafzeiten der letzten 14 Nächte (Median, sonst 16 Stunden nach dem Aufwachen).
    public static func tag(tage: [BandTag], schuldMin: Int, bedarfMin: Int = 480, jetzt: Date,
                           kalender: Calendar) -> EnergieTag {
        let heute = VertragsZeit.tagText(jetzt, zone: kalender.timeZone)
        let nacht = tage.first { $0.datum == heute && $0.schlafBis != nil }
        let tagBeginn = kalender.startOfDay(for: jetzt)
        let aufgewacht = nacht?.schlafBis ?? tagBeginn.addingTimeInterval(7 * 3600)

        // Einschlafzeiten als Minuten nach 18 Uhr (so liegen 23:30 und 01:10 nebeneinander).
        let minuten: [Double] = tage.suffix(14).compactMap { t in
            guard let von = t.schlafVon else { return nil }
            let c = kalender.dateComponents([.hour, .minute], from: von)
            let m = Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
            return m >= 18 * 60 ? m - 18 * 60 : m + 6 * 60
        }.sorted()
        var schlafenszeit = aufgewacht.addingTimeInterval(16 * 3600)
        if minuten.count >= 3 {
            let median = minuten[minuten.count / 2]
            schlafenszeit = tagBeginn.addingTimeInterval((18 * 60 + median) * 60)
        }
        // Ein Wachtag hat hier 12 bis 20 Stunden; alles andere wäre eine kaputte Schablone.
        let stunden = min(20, max(12, schlafenszeit.timeIntervalSince(aufgewacht) / 3600))
        return EnergieTag(aufgewacht: aufgewacht, schlafenszeit: aufgewacht.addingTimeInterval(stunden * 3600),
                          schuldMin: max(0, schuldMin), gemessen: nacht != nil, nachtMin: nacht?.schlafMin,
                          bedarfMin: bedarfMin)
    }

    // MARK: Energie

    private static func glocke(_ x: Double, mitte: Double, breite: Double) -> Double {
        exp(-pow((x - mitte) / breite, 2) / 2)
    }

    /// Punkte, die der Schlafdruck am Ende des Wachtags kostet: je fehlender Stunde der letzten Nacht 5, je Stunde
    /// der übrigen Schlafschuld 1,5; zusammen −5 (ausgeschlafen) bis 25.
    public static func schlafdruck(_ tag: EnergieTag) -> Double {
        let letzte = Double(tag.nachtFehlt) / 60
        let rest = Double(max(0, tag.schuldMin - max(0, tag.nachtFehlt))) / 60
        return min(25, max(-5, letzte * 5 + rest * 1.5))
    }

    /// Punkte, die Koffein im Körper hebt: 100 mg etwa 6, 200 mg etwa 9, nie mehr als 14 (Sättigung).
    public static func koffeinSchub(mg: Double) -> Double {
        mg > 0 ? 14 * mg / (mg + 120) : 0
    }

    /// Energie 0 … 100 zum Zeitpunkt `t`; `nil` vor dem Aufwachen. `dosen`: Koffein des Tages (leer: ohne).
    public static func energie(um t: Date, tag: EnergieTag, dosen: [KoffeinDosis] = []) -> Double? {
        let wach = t.timeIntervalSince(tag.aufgewacht) / 3600
        guard wach >= 0, tag.stunden > 0 else { return nil }
        let x = wach / tag.stunden
        var e = 42 + 40 * glocke(x, mitte: 0.25, breite: 0.11) + 32 * glocke(x, mitte: 0.72, breite: 0.10)
        // Anlauf: Die erste Stunde nach dem Aufstehen ist man noch nicht voll da.
        e *= 1 - 0.45 * exp(-wach / 0.75)
        // Runterfahren vor der Schlafenszeit.
        e -= 30 / (1 + exp(-(x - 0.93) / 0.035))
        // Schlafdruck: morgens gut zur Hälfte spürbar, wächst bis zur Schlafenszeit auf das Volle.
        e -= schlafdruck(tag) * (0.55 + 0.45 * min(1, x))
        e += koffeinSchub(mg: koffein(dosen, um: t))
        return min(100, max(5, e))
    }

    /// Die fünf Phasen des Wachtags mit Uhrzeiten.
    public static func phasen(_ tag: EnergieTag) -> [EnergiePhase] {
        let grenzen: [(String, Double, Double)] = [
            ("Anlauf", 0, 0.09), ("Vormittagshoch", 0.09, 0.40), ("Nachmittagstief", 0.40, 0.60),
            ("Abendhoch", 0.60, 0.84), ("Runterfahren", 0.84, 1.0),
        ]
        let dauer = tag.schlafenszeit.timeIntervalSince(tag.aufgewacht)
        return grenzen.map { name, a, b in
            EnergiePhase(name: name, von: tag.aufgewacht.addingTimeInterval(a * dauer),
                         bis: tag.aufgewacht.addingTimeInterval(b * dauer))
        }
    }

    /// Wann eine Tasse am meisten bringt: so, dass sie zum Beginn des Nachmittagstiefs aufgenommen ist. `nil`, wenn
    /// das vorbei ist oder die Tasse dann zu spät fürs Einschlafen wäre.
    public static func tasseFuersTief(_ dosen: [KoffeinDosis], tag: EnergieTag, jetzt: Date) -> Date? {
        guard let tief = phasen(tag).first(where: { $0.name == "Nachmittagstief" }) else { return nil }
        let wann = tief.von.addingTimeInterval(-aufnahmeStunden * 3600)
        guard wann > jetzt, let bis = letzteTasseBis(dosen, schlafenszeit: tag.schlafenszeit), wann <= bis else { return nil }
        return wann
    }

    public static func phase(um t: Date, tag: EnergieTag) -> EnergiePhase? {
        phasen(tag).first { t >= $0.von && t < $0.bis }
    }
}
