import Foundation

/// Supplement-Erinnerungen ohne Spam (F16, Entscheide 2.12. und 4.12.). Die Knöpfe der Mitteilung hängen an ihrer
/// Uhrzeit (`SupplementKnopf`):
/// - „Genommen“ hakt ab (wie in der App: ein Texteintrag „Kreatin 5 g“).
/// - Vor 18 Uhr „Heute Abend (19 Uhr)“: bis 19 Uhr keine Erinnerung, dann wieder (z. B. im Büro, das Supplement liegt
///   daheim).
/// - Ab 18 Uhr „Um 21 Uhr“: bis dahin keine, um 21 Uhr genau eine, auch wenn dann schon Ruhezeit ist (bestellt);
///   „Morgen früh“: heute keine mehr, der Tag zählt als ausgesetzt, morgen um 8 Uhr eine.
/// - „Aussetzen …“ pausiert ganze Tage (z. B. übers Wochenende weg, nichts dabei); die Dauer wählt man aus einer
///   kurzen Liste, dieselbe gibt es in der App unter den Supplements.
/// Die Pause gilt für alle Supplements. Ein ausgesetzter Tag zählt nicht als vergessen. Widget und Steuerung bleiben
/// beim Kreatin. Die Pause liegt in den Einstellungen; die Regeln lesen sie aus der Lage (`ErinnerungsLage`).
public struct SupplementPause: Codable, Equatable, Sendable {
    /// Bis einschließlich dieses Tages (`JJJJ-MM-TT`) keine Supplement-Erinnerungen.
    public var bisTag: String?
    /// „Heute Abend (19 Uhr)“ bzw. „Um 21 Uhr“: an diesem Tag erst ab dieser Zeit wieder.
    public var spaeterAb: Date?
    /// „Morgen früh“: an dem Tag dieser Zeit sind die Supplements aus `fruehNamen` schon ab dieser Uhrzeit fällig.
    public var frueh: Date?
    /// Welche Supplements „Morgen früh“ meint (`nil` = alle).
    public var fruehNamen: [String]?

    public init(bisTag: String? = nil, spaeterAb: Date? = nil, frueh: Date? = nil, fruehNamen: [String]? = nil) {
        self.bisTag = bisTag; self.spaeterAb = spaeterAb; self.frueh = frueh; self.fruehNamen = fruehNamen
    }

    /// „Heute Abend“ ist 19 Uhr (nach dem Büro, vor der Ruhezeit ab 21 Uhr).
    public static let abendStunde = 19
    /// „Um 21 Uhr“.
    public static let spaetStunde = 21
    /// „Morgen früh“ ist 8 Uhr.
    public static let fruehStunde = 8
    /// Tippt jemand „Heute Abend“ erst nach 19 Uhr (die Mitteilung kam vorher), erinnert Scotty so viel später.
    public static let mindestensSpaeter: TimeInterval = 3600

    public var leer: Bool { bisTag == nil && spaeterAb == nil && frueh == nil && fruehNamen == nil }

    /// Ist `tag` (`JJJJ-MM-TT`) ganz ausgesetzt?
    public func ausgesetzt(tag: String) -> Bool { bisTag.map { tag <= $0 } ?? false }

    /// Zeit aus „Heute Abend“ bzw. „Um 21 Uhr“, wenn sie für den Tag von `datum` gilt.
    public func spaeterAb(am datum: Date, kalender: Calendar) -> Date? {
        guard let s = spaeterAb, kalender.isDate(s, inSameDayAs: datum) else { return nil }
        return s
    }

    /// Ruhen die Supplement-Erinnerungen um `jetzt`?
    public func ruht(jetzt: Date, kalender: Calendar) -> Bool {
        if ausgesetzt(tag: VertragsZeit.tagText(jetzt, kalender: kalender)) { return true }
        return spaeterAb(am: jetzt, kalender: kalender).map { jetzt < $0 } ?? false
    }

    /// Ab welcher Stunde `s` am Tag von `datum` fällig ist: sonst seine eigene, nach „Morgen früh“ höchstens 8 Uhr.
    public func ab(fuer s: ErinnerungsSupplement, am datum: Date, kalender: Calendar) -> Int {
        guard let f = frueh, kalender.isDate(f, inSameDayAs: datum),
              fruehNamen.map({ $0.contains(s.name) }) ?? true else { return s.ab }
        return min(s.ab, kalender.component(.hour, from: f))
    }

    /// Ohne Abgelaufenes (vergangene Tage, ein „heute Abend“ von gestern); so bleibt in den Einstellungen nichts liegen.
    public func aktuell(jetzt: Date, kalender: Calendar) -> SupplementPause {
        var p = self
        if let b = bisTag, b < VertragsZeit.tagText(jetzt, kalender: kalender) { p.bisTag = nil }
        if let s = spaeterAb, !kalender.isDate(s, inSameDayAs: jetzt) || s <= jetzt { p.spaeterAb = nil }
        if let f = frueh, kalender.startOfDay(for: f) < kalender.startOfDay(for: jetzt) {
            p.frueh = nil
            p.fruehNamen = nil
        }
        return p
    }

    /// „Heute Abend (19 Uhr)“ um `jetzt`: 19 Uhr. Kam die Mitteilung vor 18 Uhr, wird der Knopf aber erst nach 19 Uhr
    /// getippt: eine Stunde später, höchstens bis 21 Uhr (dann genau eine wie bei „Um 21 Uhr“).
    public static func heuteAbend(jetzt: Date, kalender: Calendar) -> Date {
        let abend = kalender.date(bySettingHour: abendStunde, minute: 0, second: 0, of: jetzt) ?? jetzt
        if jetzt < abend { return abend }
        let spaet = kalender.date(bySettingHour: spaetStunde, minute: 0, second: 0, of: jetzt) ?? jetzt
        return min(jetzt.addingTimeInterval(mindestensSpaeter), spaet)
    }

    /// „Um 21 Uhr“ um `jetzt`; `nil`, wenn 21 Uhr schon vorbei ist.
    public static func um21(jetzt: Date, kalender: Calendar) -> Date? {
        let spaet = kalender.date(bySettingHour: spaetStunde, minute: 0, second: 0, of: jetzt) ?? jetzt
        return spaet > jetzt ? spaet : nil
    }

    /// „Morgen früh“ um `jetzt`: morgen um 8 Uhr.
    public static func morgenFrueh(jetzt: Date, kalender: Calendar) -> Date? {
        guard let morgen = kalender.date(byAdding: .day, value: 1, to: kalender.startOfDay(for: jetzt)) else { return nil }
        return kalender.date(bySettingHour: fruehStunde, minute: 0, second: 0, of: morgen)
    }

    // MARK: Aussetzen

    /// Eine Dauer in der Auswahl „Aussetzen“: Titel und letzter ausgesetzter Tag.
    public struct Wahl: Equatable, Sendable, Identifiable {
        public var titel: String
        /// Letzter ausgesetzter Tag (`JJJJ-MM-TT`), am Tag danach erinnert Scotty wieder.
        public var bisTag: String
        public var id: String { titel }
    }

    /// Die Auswahl (Vorschlag zu F16): „Nur heute“, „Bis Montag“ (nur Donnerstag bis Samstag, also übers Wochenende),
    /// „3 Tage“ und „Eine Woche“, jeweils ab heute. Enden zwei am selben Tag (freitags „Bis Montag“ und „3 Tage“),
    /// bleibt die erste.
    public static func auswahl(jetzt: Date, kalender: Calendar) -> [Wahl] {
        let heute = kalender.startOfDay(for: jetzt)
        func bis(_ tage: Int) -> String {
            VertragsZeit.tagText(kalender.date(byAdding: .day, value: tage, to: heute) ?? heute, kalender: kalender)
        }
        var liste = [Wahl(titel: "Nur heute", bisTag: bis(0))]
        // Kalender-Zählung: 5 = Donnerstag, 6 = Freitag, 7 = Samstag; ausgesetzt bis einschließlich Sonntag.
        let wochentag = kalender.component(.weekday, from: jetzt)
        if (5...7).contains(wochentag) { liste.append(Wahl(titel: "Bis Montag", bisTag: bis(8 - wochentag))) }
        for (titel, tage) in [("3 Tage", 2), ("Eine Woche", 6)] where !liste.contains(where: { $0.bisTag == bis(tage) }) {
            liste.append(Wahl(titel: titel, bisTag: bis(tage)))
        }
        return liste
    }

    /// Zeile in der App, solange die Pause gilt: „Ausgesetzt, ab Montag wieder“ bzw. „Heute ab 19:00 wieder“.
    /// `nil` = es wird ganz normal erinnert.
    public func text(jetzt: Date, kalender: Calendar) -> String? {
        let heute = kalender.startOfDay(for: jetzt)
        if let b = bisTag, ausgesetzt(tag: VertragsZeit.tagText(jetzt, kalender: kalender)),
           let ende = VertragsZeit.tag(b, zone: kalender.timeZone),
           let wieder = kalender.date(byAdding: .day, value: 1, to: ende) {
            let tage = kalender.dateComponents([.day], from: heute, to: wieder).day ?? 0
            // „Morgen früh“: mit der Uhrzeit.
            if tage <= 1, let f = frueh, kalender.isDate(f, inSameDayAs: wieder) {
                return "Ausgesetzt, morgen um \(Formate.uhrzeit(f)) wieder"
            }
            let wann = tage <= 1 ? "morgen"
                : tage <= 6 ? Wochentage.lang(kalender.component(.weekday, from: wieder))
                : Formate.tagKurz(wieder)
            return "Ausgesetzt, ab \(wann) wieder"
        }
        if let ab = spaeterAb(am: jetzt, kalender: kalender), jetzt < ab {
            // In der Ruhezeit kommt genau eine („Um 21 Uhr“), sonst geht es ab dann weiter wie gewohnt.
            let einmal = kalender.component(.hour, from: ab) >= ErinnerungsRegeln.ruheAb
            return "Heute \(einmal ? "um" : "ab") \(Formate.uhrzeit(ab)) wieder"
        }
        return nil
    }
}

/// Die Knöpfe der Supplement-Mitteilung (F16). `rawValue` ist die Kennung der Aktion im System. Welche Knöpfe eine
/// Mitteilung hat, hängt an ihrer Uhrzeit (Entscheid 4.12.): vor 18 Uhr „Genommen“ · „Heute Abend (19 Uhr)“ ·
/// „Aussetzen …“, ab 18 Uhr „Genommen“ · „Um 21 Uhr“ · „Morgen früh“ · „Aussetzen …“. Die eine Erinnerung um 21 Uhr
/// selbst bietet „Um 21 Uhr“ nicht noch einmal an.
public enum SupplementKnopf: String, CaseIterable, Sendable {
    case genommen = "scotty.supplement.genommen"
    case heuteAbend = "scotty.supplement.abends"
    case um21 = "scotty.supplement.um21"
    case morgenFrueh = "scotty.supplement.morgen"
    case aussetzen = "scotty.supplement.aussetzen"

    /// Ab dieser Stunde gelten die Abend-Knöpfe.
    public static let abendAb = 18

    /// Die Kategorien (Kennung im System) mit ihren Knöpfen.
    public enum Kategorie: String, CaseIterable, Sendable {
        case tag = "scotty.supplement"
        case abend = "scotty.supplement.abend"
        case nacht = "scotty.supplement.nacht"

        public var knoepfe: [SupplementKnopf] {
            switch self {
            case .tag: [.genommen, .heuteAbend, .aussetzen]
            case .abend: [.genommen, .um21, .morgenFrueh, .aussetzen]
            case .nacht: [.genommen, .morgenFrueh, .aussetzen]
            }
        }
    }

    /// Die Kategorie für eine Mitteilung um `zeit`: vor 18 Uhr Tag, ab 18 Uhr Abend, ab 21 Uhr (nur „Um 21 Uhr“) Nacht.
    public static func kategorie(um zeit: Date, kalender: Calendar) -> Kategorie {
        let h = kalender.component(.hour, from: zeit)
        return h >= ErinnerungsRegeln.ruheAb ? .nacht : h >= abendAb ? .abend : .tag
    }

    public var titel: String {
        switch self {
        case .genommen: "Genommen"
        case .heuteAbend: "Heute Abend (19 Uhr)"
        case .um21: "Um 21 Uhr"
        case .morgenFrueh: "Morgen früh"
        case .aussetzen: "Aussetzen …"
        }
    }

    /// „Aussetzen …“ öffnet Scotty mit der Auswahl der Dauer; die anderen laufen, ohne dass Scotty aufgeht.
    public var oeffnetApp: Bool { self == .aussetzen }
}

/// Was die Knöpfe und die Seite „Supplements“ im Kern auslösen.
extension ScottyKern {
    /// Knopf „Genommen“: hakt die Supplements der Mitteilung ab (leer = alle offenen) und plant sofort neu, damit keine
    /// weitere Erinnerung mehr kommt.
    public func supplementeAbhaken(_ namen: [String], jetzt: Date = Zeitgeber.jetzt) async {
        let liste = namen.isEmpty ? erinnerungsSupplements.map(\.name) : namen
        for n in liste { supplementAbhaken(n, jetzt: jetzt) }
        await erinnerungenSofortPlanen(jetzt: jetzt)
    }

    /// Knopf „Heute Abend (19 Uhr)“: bis zum Abend keine Supplement-Erinnerung, dann eine (stündliche wie gewohnt).
    public func supplementHeuteAbend(jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) async {
        var p = einstellungen.supplementPause.aktuell(jetzt: jetzt, kalender: kalender)
        p.spaeterAb = SupplementPause.heuteAbend(jetzt: jetzt, kalender: kalender)
        einstellungen.supplementPause = p
        await erinnerungenSofortPlanen(jetzt: jetzt)
    }

    /// Knopf „Um 21 Uhr“: bis dahin keine Supplement-Erinnerung, um 21 Uhr genau eine.
    public func supplementUm21(jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) async {
        guard let um = SupplementPause.um21(jetzt: jetzt, kalender: kalender) else { return }
        var p = einstellungen.supplementPause.aktuell(jetzt: jetzt, kalender: kalender)
        p.spaeterAb = um
        einstellungen.supplementPause = p
        await erinnerungenSofortPlanen(jetzt: jetzt)
    }

    /// Knopf „Morgen früh“: heute keine Supplement-Erinnerung mehr (der Tag zählt als ausgesetzt), morgen um 8 Uhr eine
    /// für die Supplements der Mitteilung (leer = alle).
    public func supplementMorgenFrueh(_ namen: [String], jetzt: Date = Zeitgeber.jetzt,
                                      kalender: Calendar = .current) async {
        var p = einstellungen.supplementPause.aktuell(jetzt: jetzt, kalender: kalender)
        let heute = VertragsZeit.tagText(jetzt, kalender: kalender)
        p.bisTag = max(p.bisTag ?? heute, heute)
        p.frueh = SupplementPause.morgenFrueh(jetzt: jetzt, kalender: kalender)
        p.fruehNamen = namen.isEmpty ? nil : namen
        einstellungen.supplementPause = p
        await erinnerungenSofortPlanen(jetzt: jetzt)
    }

    /// „Aussetzen“ bis einschließlich `bisTag` (`JJJJ-MM-TT`); `nil` = wieder erinnern.
    public func supplementAussetzen(bis bisTag: String?) {
        einstellungen.supplementPause = SupplementPause(bisTag: bisTag)
        consumerAnstossen()
    }

    /// Zeile „Ausgesetzt, ab Montag wieder“ für die App; `nil` = keine Pause.
    public func supplementPauseText(jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) -> String? {
        einstellungen.supplementPause.text(jetzt: jetzt, kalender: kalender)
    }

    /// Ist heute ausgesetzt? Dann steht ein offenes Supplement als „ausgesetzt“ da, nicht als vergessen.
    public func supplementeHeuteAusgesetzt(jetzt: Date = Zeitgeber.jetzt, kalender: Calendar = .current) -> Bool {
        einstellungen.supplementPause.ausgesetzt(tag: VertragsZeit.tagText(jetzt, kalender: kalender))
    }

    /// Nach einem Knopf in der Mitteilung gleich neu planen, nicht erst nach einem ganzen Durchgang (die App läuft
    /// dafür nur kurz im Hintergrund).
    func erinnerungenSofortPlanen(jetzt: Date) async {
        guard consumerAktiv, einstellungen.erinnerungenAn else { return }
        await erinnerungenPlanen(jetzt: jetzt)
    }
}
