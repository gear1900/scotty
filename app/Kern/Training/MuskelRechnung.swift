import Foundation

/// Einzelne Muskeln für die Erholungskarte (feiner als die Gruppen des Katalogs).
public enum Muskel: String, CaseIterable, Sendable, Identifiable {
    case brust, schulterVorn, schulterSeite, schulterHinten, bizeps, armbeuger, trizeps, unterarme, bauch
    case obererRuecken, lat, untererRuecken, gesaess, quadrizeps, adduktoren, beinbeuger, waden

    /// Die drei Teile des Schultermuskels (Vertrag 1.21; der alte Schlüssel `schultern` meint alle drei).
    public static let schultern: [Muskel] = [.schulterVorn, .schulterSeite, .schulterHinten]

    public var id: String { rawValue }

    /// Schlüssel im Vertrag (`training.katalog[].muskeln_haupt`), z. B. `oberer_ruecken`.
    public var schluessel: String {
        switch self {
        case .obererRuecken: "oberer_ruecken"
        case .untererRuecken: "unterer_ruecken"
        case .schulterVorn: "schulter_vorn"
        case .schulterSeite: "schulter_seite"
        case .schulterHinten: "schulter_hinten"
        default: rawValue
        }
    }

    public init?(schluessel: String) {
        let s = schluessel.trimmingCharacters(in: .whitespaces).lowercased()
        guard let m = Muskel.allCases.first(where: { $0.schluessel == s }) else { return nil }
        self = m
    }

    /// Muskeln zu einem Vertragsschlüssel; `schultern` (Vertrag 1.20) steht für alle drei Teile der Schulter.
    public static func aus(schluessel: String) -> [Muskel] {
        if schluessel.trimmingCharacters(in: .whitespaces).lowercased() == "schultern" { return schultern }
        return Muskel(schluessel: schluessel).map { [$0] } ?? []
    }

    public var name: String {
        switch self {
        case .brust: "Brust"
        case .schulterVorn: "Vordere Schulter"
        case .schulterSeite: "Seitliche Schulter"
        case .schulterHinten: "Hintere Schulter"
        case .armbeuger: "Armbeuger"
        case .adduktoren: "Oberschenkel innen"
        case .bizeps: "Bizeps"
        case .trizeps: "Trizeps"
        case .unterarme: "Unterarme"
        case .bauch: "Bauch"
        case .obererRuecken: "Nacken und oberer Rücken"
        case .lat: "Breiter Rücken"
        case .untererRuecken: "Unterer Rücken"
        case .gesaess: "Po"
        case .quadrizeps: "Oberschenkel vorn"
        case .beinbeuger: "Oberschenkel hinten"
        case .waden: "Waden"
        }
    }
}

/// Erholungsstand eines Muskels aus den ausgewerteten Einheiten.
public struct MuskelStand: Sendable, Equatable, Identifiable {
    public enum Zustand: Int, Sendable, Equatable, Comparable {
        case bereit = 0, erholtSich = 1, frisch = 2

        public static func < (a: Zustand, b: Zustand) -> Bool { a.rawValue < b.rawValue }

        public var text: String {
            switch self {
            case .frisch: "frisch trainiert"
            case .erholtSich: "erholt sich"
            case .bereit: "bereit"
            }
        }
    }

    public var muskel: Muskel
    /// Letztes Training, bei dem der Muskel Hauptmuskel war; `nil`: noch nie (gilt als bereit).
    public var zuletzt: Date?
    public var zustand: Zustand
    /// Sätze als Hauptmuskel in den letzten 7 Tagen.
    public var saetzeWoche: Int
    /// Schnitt je Woche aus den 4 Wochen davor; `nil`, wenn es aus der Zeit keine Einheit gibt.
    public var schnittWoche: Double?

    public var id: String { muskel.rawValue }
}

/// Wie regelmäßig ein Muskel in den letzten vier Wochen trainiert wurde.
public struct MuskelRegel: Sendable, Equatable, Identifiable {
    public enum Stufe: Int, Sendable, Equatable, Comparable {
        case garNicht = 0, wenig = 1, regelmaessig = 2

        public static func < (a: Stufe, b: Stufe) -> Bool { a.rawValue < b.rawValue }

        public var text: String {
            switch self {
            case .garNicht: "gar nicht"
            case .wenig: "kommt zu kurz"
            case .regelmaessig: "regelmäßig"
            }
        }
    }

    public var muskel: Muskel
    public var stufe: Stufe
    /// Sätze je Woche (Hauptmuskel voll, mitgearbeitet halb).
    public var saetzeJeWoche: Double
    /// In wie vielen der `wochen` der Muskel Hauptmuskel war.
    public var wochenDran: Int
    public var wochen: Int
    /// Letztes Training als Hauptmuskel, auch wenn es länger als vier Wochen her ist.
    public var zuletzt: Date?

    public var id: String { muskel.rawValue }
}

/// Haupt- und mitarbeitende Muskeln einer Übung.
public struct MuskelZuordnung: Sendable, Equatable {
    public var haupt: [Muskel]
    public var neben: [Muskel]
    /// `true`: Angabe aus dem Übungskatalog; `false`: am Namen der Übung erkannt.
    public var ausKatalog: Bool

    public init(haupt: [Muskel], neben: [Muskel], ausKatalog: Bool) {
        self.haupt = haupt; self.neben = neben; self.ausKatalog = ausKatalog
    }

    public var leer: Bool { haupt.isEmpty && neben.isEmpty }
}

public enum MuskelRechnung {
    /// Zuordnung einer Übung: die Angabe des Katalogs (Vertrag 1.20), sonst am Namen erkannt.
    public static func zuordnung(uebung: String, katalog: KatalogUebung?, gruppe: String? = nil) -> MuskelZuordnung {
        if let k = katalog, k.muskelnHaupt != nil || k.muskelnNeben != nil {
            let haupt = eindeutig((k.muskelnHaupt ?? []).flatMap(Muskel.aus(schluessel:)))
            let neben = eindeutig((k.muskelnNeben ?? []).flatMap(Muskel.aus(schluessel:))).filter { !haupt.contains($0) }
            return MuskelZuordnung(haupt: haupt, neben: neben, ausKatalog: true)
        }
        let m = muskeln(uebung: uebung, gruppe: gruppe ?? katalog?.muskelgruppe)
        return MuskelZuordnung(haupt: m.haupt, neben: m.neben, ausKatalog: false)
    }

    private static func eindeutig(_ liste: [Muskel]) -> [Muskel] {
        var r: [Muskel] = []
        for m in liste where !r.contains(m) { r.append(m) }
        return r
    }

    /// Übung (klein geschrieben) → Muskeln laut Katalog, nur für Übungen, zu denen der Katalog eine Angabe macht.
    public static func katalogMuskeln(_ training: TrainingsStand) -> [String: MuskelZuordnung] {
        var r: [String: MuskelZuordnung] = [:]
        for k in training.katalog where k.muskelnHaupt != nil || k.muskelnNeben != nil {
            r[k.uebung.lowercased()] = zuordnung(uebung: k.uebung, katalog: k)
        }
        return r
    }

    private static func muskeln(uebung: String, gruppeVon: [String: String],
                                katalog: [String: MuskelZuordnung]) -> (haupt: [Muskel], neben: [Muskel]) {
        if let z = katalog[uebung.lowercased()] { return (z.haupt, z.neben) }
        return muskeln(uebung: uebung, gruppe: gruppeVon[uebung.lowercased()])
    }

    /// Welche Muskeln eine Übung trifft: Hauptmuskeln (zählen voll) und mitarbeitende Muskeln.
    /// Erkannt am Namen der Übung; unbekannte Namen fallen auf die grobe Gruppe des Katalogs zurück.
    /// Gilt nur, solange der Katalog keine eigene Angabe macht (siehe `zuordnung`).
    public static func muskeln(uebung: String, gruppe: String?) -> (haupt: [Muskel], neben: [Muskel]) {
        let n = uebung.lowercased()
        func hat(_ teile: String...) -> Bool { teile.contains { n.contains($0) } }
        if hat("dehnen") { return ([], []) }
        if hat("trizeps") { return ([.trizeps], []) }
        if hat("dips") { return ([.brust, .trizeps], [.schulterVorn]) }
        if hat("beinheben", "crunch", "sit-up", "situp", "bauch", "plank") { return ([.bauch], []) }
        if hat("bizeps", "curl") { return ([.bizeps], [.unterarme]) }
        if hat("muscle-up", "muscle up") { return ([.lat, .trizeps], [.bizeps, .brust, .schulterVorn, .schulterHinten]) }
        if hat("klimmz", "latzieh", "überzüge", "ueberzuege") { return ([.lat], [.bizeps, .obererRuecken]) }
        if hat("ruder", "t-bar") { return ([.obererRuecken, .lat], [.bizeps]) }
        if hat("kreuzheben") {
            return hat("rumän", "rumaen") ? ([.beinbeuger, .gesaess], [.untererRuecken])
                                           : ([.untererRuecken, .beinbeuger, .gesaess], [.obererRuecken, .unterarme])
        }
        if hat("rückenstreck", "rueckenstreck", "hyperext") { return ([.untererRuecken], [.gesaess]) }
        if hat("reverse butterfly", "face pull") { return ([.schulterHinten, .obererRuecken], []) }
        if hat("bankdrück", "bankdrueck", "brustpresse", "liegestütz", "liegestuetz") {
            return ([.brust], [.trizeps, .schulterVorn])
        }
        if hat("butterfly", "fliegende") { return ([.brust], []) }
        if hat("seitheben") { return ([.schulterSeite], []) }
        if hat("schulter") { return ([.schulterVorn], [.trizeps, .schulterSeite]) }
        if hat("beinstreck") { return ([.quadrizeps], []) }
        if hat("beinbeug") { return ([.beinbeuger], []) }
        if hat("hip thrust", "abdukt") { return ([.gesaess], [.beinbeuger]) }
        if hat("addukt") { return ([.adduktoren], []) }
        if hat("waden") { return ([.waden], []) }
        if hat("kniebeug", "beinpresse", "squat", "ausfallschritt") { return ([.quadrizeps, .gesaess], [.beinbeuger]) }
        switch gruppe?.lowercased() {
        case "brust": return ([.brust], [])
        case "rücken", "ruecken": return ([.lat, .obererRuecken], [])
        case "schultern": return (Muskel.schultern, [])
        case "arme": return ([.bizeps, .trizeps], [])
        case "beine": return ([.quadrizeps, .beinbeuger, .gesaess], [])
        case "bauch": return ([.bauch], [])
        default: return ([], [])
        }
    }

    /// Wie lange ein Hauptmuskel als „erholt sich“ gilt. Drei Tage, weil Muskelkater typischerweise am zweiten Tag
    /// am stärksten ist (Muskelkater am stärksten am zweiten Tag) – mit 48 Stunden stand dann schon „bereit“.
    public static let erholungStunden = 72.0

    /// Faustregel: als Hauptmuskel bis 24 Stunden „frisch trainiert“, bis 72 Stunden „erholt sich“, danach „bereit“.
    /// Hat der Muskel nur mitgearbeitet: bis 24 Stunden „erholt sich“. Nie trainiert gilt als bereit.
    /// Einheiten haben nur ein Datum; als Uhrzeit gilt `beginnMinuten` (der eigene Trainingsbeginn). Workouts einer Uhr
    /// zählen mit festen Muskeln, wenn ihre Art eindeutig ist (`uhrMuskeln`, F12), ab ihrem Ende; Sätze haben sie keine.
    public static func staende(einheiten: [Einheit], gruppeVon: [String: String],
                               katalogMuskeln: [String: MuskelZuordnung] = [:], beginnMinuten: Int = 390,
                               jetzt: Date, kalender: Calendar) -> [MuskelStand] {
        var haupt: [Muskel: Date] = [:]
        var neben: [Muskel: Date] = [:]
        var woche: [Muskel: Int] = [:]
        var davor: [Muskel: Int] = [:]
        var gabEsDavor = false
        let heute = kalender.startOfDay(for: jetzt)
        for e in einheiten {
            guard let tag = VertragsZeit.tag(e.datum) else { continue }
            let tagBeginn = kalender.startOfDay(for: tag)
            let zeit = tagBeginn.addingTimeInterval(Double(beginnMinuten) * 60)
            let tageHer = kalender.dateComponents([.day], from: tagBeginn, to: heute).day ?? 0
            if zeit <= jetzt, (7..<35).contains(tageHer) { gabEsDavor = true }
            for u in e.uebungen {
                let m: (haupt: [Muskel], neben: [Muskel])
                let wann: Date
                if !u.saetze.isEmpty {
                    m = muskeln(uebung: u.uebung, gruppeVon: gruppeVon, katalog: katalogMuskeln)
                    wann = zeit
                } else if let z = uhrMuskeln(u) {
                    m = (z.haupt, z.neben)
                    wann = uhrEnde(u, tagBeginn: tagBeginn) ?? zeit
                } else {
                    continue
                }
                guard wann <= jetzt else { continue }
                for x in m.haupt {
                    if wann > (haupt[x] ?? .distantPast) { haupt[x] = wann }
                    if tageHer < 7 {
                        woche[x, default: 0] += u.saetze.count
                    } else if tageHer < 35 {
                        davor[x, default: 0] += u.saetze.count
                    }
                }
                for x in m.neben where wann > (neben[x] ?? .distantPast) { neben[x] = wann }
            }
        }
        return Muskel.allCases.map { m in
            var zustand = MuskelStand.Zustand.bereit
            if let z = haupt[m] {
                let stunden = jetzt.timeIntervalSince(z) / 3600
                zustand = stunden < 24 ? .frisch : (stunden < erholungStunden ? .erholtSich : .bereit)
            }
            if let z = neben[m], jetzt.timeIntervalSince(z) / 3600 < 24 { zustand = max(zustand, .erholtSich) }
            return MuskelStand(muskel: m, zuletzt: haupt[m], zustand: zustand, saetzeWoche: woche[m] ?? 0,
                               schnittWoche: gabEsDavor ? Double(davor[m] ?? 0) / 4 : nil)
        }
    }

    // MARK: Uhr-Workouts (F12)

    /// Feste Muskeln für Workouts einer Uhr aus Apple Health, nur bei eindeutigen Arten (Entscheid 2.12.). Alles andere,
    /// auch Krafttraining ohne Sätze, lässt das Muskelbild unberührt: Ohne Sätze weiß Scotty nicht, welche Muskeln.
    /// Schlüssel wie `HealthKitQuelle.artText` (ein Test hält beide zusammen). Faustwerte, keine Messung.
    public static let uhrArten: [String: MuskelZuordnung] = [
        "Laufen": MuskelZuordnung(haupt: [.quadrizeps, .waden], neben: [.beinbeuger, .gesaess], ausKatalog: false),
        "Radfahren": MuskelZuordnung(haupt: [.quadrizeps], neben: [.gesaess, .beinbeuger, .waden], ausKatalog: false),
        "Rudern": MuskelZuordnung(haupt: [.lat, .obererRuecken, .quadrizeps],
                                  neben: [.bizeps, .schulterHinten, .gesaess, .beinbeuger], ausKatalog: false),
        "Schwimmen": MuskelZuordnung(haupt: [.lat] + Muskel.schultern, neben: [.brust, .trizeps], ausKatalog: false),
    ]

    /// Kürzere Workouts zählen nicht: Der Weg zur Arbeit auf dem Rad ist kein Beintraining (Entscheid 4.12.). Gezählt
    /// wird mit der genauen Dauer (`dauerSek`): 19:59 zählt nicht, 20:00 schon.
    public static let uhrMindestMinuten = 20

    /// Dauer einer Übung ohne Sätze in Sekunden: genau, wenn bekannt (Vertrag 1.32), sonst aus den Minuten.
    static func dauerSekunden(_ u: EinheitsUebung) -> Int { u.dauerSek ?? (u.dauerMin ?? 0) * 60 }

    /// Muskeln eines Uhr-Workouts in einer Einheit (`quelle` gesetzt, keine Sätze, eindeutige Art, lang genug).
    /// `nil` = keine, das Workout ändert das Muskelbild nicht.
    public static func uhrMuskeln(_ u: EinheitsUebung) -> MuskelZuordnung? {
        guard u.quelle != nil, u.saetze.isEmpty, dauerSekunden(u) >= uhrMindestMinuten * 60 else { return nil }
        // Zwei Läufe an einem Tag heißen „Laufen“ und „Laufen (2)“ (`UhrRechnung.einheiten`).
        let art = u.uebung.components(separatedBy: " (").first ?? u.uebung
        return uhrArten[art]
    }

    /// Ende eines Uhr-Workouts: Beginn (`uhrzeit` „HH:MM“) plus Dauer. `nil` ohne lesbare Uhrzeit.
    static func uhrEnde(_ u: EinheitsUebung, tagBeginn: Date) -> Date? {
        let teile = (u.uhrzeit ?? "").split(separator: ":").compactMap { Int($0) }
        guard teile.count == 2, (0..<24).contains(teile[0]), (0..<60).contains(teile[1]) else { return nil }
        return tagBeginn.addingTimeInterval(Double(teile[0] * 3600 + teile[1] * 60 + dauerSekunden(u)))
    }

    // MARK: Regelmäßigkeit

    public static let regelTage = 28
    /// Unter so vielen Sätzen je Woche gilt ein Muskel hier als „kommt zu kurz“ (Faustwert; gängige Empfehlungen
    /// für Muskelaufbau liegen deutlich höher, bei etwa 10 Sätzen je Woche).
    public static let wenigSaetze = 4.0

    /// Wie regelmäßig jeder Muskel in den letzten vier Wochen dran war. Sätze als Hauptmuskel zählen voll, als
    /// mitarbeitender Muskel halb. Gerechnet wird je Woche seit der ersten Einheit im Fenster (höchstens vier),
    /// damit die ersten Trainingswochen nicht künstlich klein aussehen.
    public static func regelmaessigkeit(einheiten: [Einheit], gruppeVon: [String: String],
                                        katalogMuskeln: [String: MuskelZuordnung] = [:], jetzt: Date,
                                        kalender: Calendar) -> [MuskelRegel] {
        let heute = kalender.startOfDay(for: jetzt)
        var saetze: [Muskel: Double] = [:]
        var tage: [Muskel: Set<Int>] = [:]
        var zuletzt: [Muskel: Date] = [:]
        var aeltester = 0
        var einheitenImFenster = 0
        for e in einheiten {
            guard let tag = VertragsZeit.tag(e.datum) else { continue }
            let her = kalender.dateComponents([.day], from: kalender.startOfDay(for: tag), to: heute).day ?? 0
            guard her >= 0 else { continue }
            var gezaehlt = false
            for u in e.uebungen where !u.saetze.isEmpty {
                let m = muskeln(uebung: u.uebung, gruppeVon: gruppeVon, katalog: katalogMuskeln)
                for x in m.haupt where tag > (zuletzt[x] ?? .distantPast) { zuletzt[x] = tag }
                guard her < regelTage else { continue }
                gezaehlt = true
                for x in m.haupt {
                    saetze[x, default: 0] += Double(u.saetze.count)
                    tage[x, default: []].insert(her)
                }
                for x in m.neben { saetze[x, default: 0] += Double(u.saetze.count) / 2 }
            }
            if gezaehlt {
                einheitenImFenster += 1
                aeltester = max(aeltester, her)
            }
        }
        let wochen = min(4, max(1, (aeltester + 7) / 7))
        return Muskel.allCases.map { m in
            let jeWoche = (saetze[m] ?? 0) / Double(wochen)
            let wochenDran = Set((tage[m] ?? []).map { $0 / 7 }).count
            var stufe = MuskelRegel.Stufe.regelmaessig
            if einheitenImFenster == 0 || (saetze[m] ?? 0) == 0 {
                stufe = .garNicht
            } else if jeWoche < wenigSaetze || (wochen >= 2 && wochenDran * 2 < wochen) {
                stufe = .wenig
            }
            return MuskelRegel(muskel: m, stufe: stufe, saetzeJeWoche: jeWoche, wochenDran: wochenDran, wochen: wochen,
                               zuletzt: zuletzt[m])
        }
    }

    /// Übung → grobe Gruppe aus Katalog und Übungsstand (Namen klein geschrieben).
    public static func gruppen(_ training: TrainingsStand) -> [String: String] {
        var r: [String: String] = [:]
        for k in training.katalog {
            if let g = k.muskelgruppe, !g.isEmpty { r[k.uebung.lowercased()] = g }
        }
        for u in training.uebungen {
            if let g = u.muskelgruppe, !g.isEmpty { r[u.uebung.lowercased()] = g }
        }
        return r
    }
}
