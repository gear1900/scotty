import Foundation
import Testing
@testable import Scotty

/// Gespielter Claude-Trainer: feste Antworten, zählt Aufrufe, merkt sich die letzte Frage.
final class FakePlaner: ClaudePlanDienst, @unchecked Sendable {
    var plan: ClaudePlaner.PlanRoh
    var tagAntwort: ClaudePlaner.TagRoh
    var fehler = false
    private let sperre = NSLock()
    private(set) var aufrufe = 0
    private(set) var letzteFrage = ""

    init() {
        plan = .init(name: "Ober-/Unterkörper", erklaerung: "Passt zu vier Tagen.", einheiten: [
            .init(titel: "Oberkörper", fokus: "Drücken und Ziehen", uebungen: [
                .init(uebung: "bankdrücken", saetze: 3, wiederholungen: 8, grund: "Brust"),
                .init(uebung: "Rudern am Kabel", saetze: 3, wiederholungen: 10, grund: "Rücken"),
            ]),
            .init(titel: "Unterkörper", fokus: "Beine", uebungen: [
                .init(uebung: "Kniebeugen", saetze: 99, wiederholungen: 0, grund: "Beine"),
            ]),
        ])
        tagAntwort = .init(titel: "Oberkörper", hinweis: "Bankdrücken lief gut, darum mehr.", uebungen: [
            .init(uebung: "Bankdrücken", saetze: 3, wiederholungen: 8, gewichtKg: 52.5, grund: "Letztes Mal alles geschafft"),
        ])
    }

    func planen(frage: String) async throws -> ClaudePlaner.PlanRoh {
        sperre.withLock { aufrufe += 1; letzteFrage = frage }
        if fehler { throw URLError(.notConnectedToInternet) }
        return plan
    }

    func tag(frage: String) async throws -> ClaudePlaner.TagRoh {
        sperre.withLock { aufrufe += 1; letzteFrage = frage }
        if fehler { throw URLError(.notConnectedToInternet) }
        return tagAntwort
    }
}

@Suite("Trainingsplan: Regeln")
struct TrainingsplanRegelnTests {
    static func profil(_ ziel: Profil.Hauptziel = .aufbauen, zieluebung: String? = nil) -> Profil {
        var p = Profil()
        p.hauptziel = ziel
        if let zieluebung { p.nebenziele = [.uebung]; p.zieluebung = zieluebung }
        return p
    }

    static func kalender() -> Calendar {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return k
    }

    static func zeit(_ text: String) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/Berlin")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: text)!
    }

    @Test("Grundplan: bis 3× Ganzkörper, 4× Ober/Unter, ab 5× Drücken/Ziehen/Beine")
    func splitNachHaeufigkeit() {
        let drei = TrainingsplanRegeln.grundplan(TrainingsWunsch(proWoche: 3), profil: Self.profil())
        #expect(drei.einheiten.map(\.titel) == ["Ganzkörper A", "Ganzkörper B"])
        #expect(drei.quelle == .grundplan)
        let vier = TrainingsplanRegeln.grundplan(TrainingsWunsch(proWoche: 4), profil: Self.profil())
        #expect(vier.einheiten.map(\.titel) == ["Oberkörper", "Unterkörper"])
        let fuenf = TrainingsplanRegeln.grundplan(TrainingsWunsch(proWoche: 5), profil: Self.profil())
        #expect(fuenf.einheiten.map(\.titel) == ["Drücken", "Ziehen", "Beine"])
    }

    @Test("Grundplan: Dauer bestimmt die Zahl der Übungen, Härte die Sätze, Ziel die Wiederholungen")
    func umfang() {
        let w = TrainingsWunsch(intensitaet: .hart, minuten: 30, proWoche: 3)
        let p = TrainingsplanRegeln.grundplan(w, profil: Self.profil(.abnehmen))
        #expect(p.einheiten.allSatisfy { $0.uebungen.count == 3 })
        #expect(p.einheiten[0].uebungen[0].saetze == 4)
        #expect(p.einheiten[0].uebungen[0].wiederholungen == 12)
        let lang = TrainingsplanRegeln.grundplan(TrainingsWunsch(intensitaet: .locker, minuten: 90), profil: Self.profil())
        #expect(lang.einheiten[0].uebungen.count == 7)
        #expect(lang.einheiten[0].uebungen[0].saetze == 2)
    }

    @Test("Grundplan: Zielübung steht vorn in der Einheit mit Rücken, EMS ohne Übungen, zuhause ohne Geräte")
    func besondere() {
        let ziel = TrainingsplanRegeln.grundplan(TrainingsWunsch(proWoche: 4), profil: Self.profil(zieluebung: "Klimmzüge"))
        #expect(ziel.einheiten[0].uebungen.first?.uebung == "Klimmzüge")
        #expect(ziel.einheiten[0].uebungen.filter { $0.uebung == "Klimmzüge" }.count == 1)
        let ems = TrainingsplanRegeln.grundplan(TrainingsWunsch(art: .ems, proWoche: 2), profil: Self.profil())
        #expect(ems.nurEMS)
        #expect(ems.einheiten.count == 1 && ems.einheiten[0].uebungen.isEmpty)
        let zuhause = TrainingsplanRegeln.grundplan(TrainingsWunsch(art: .zuhause), profil: Self.profil())
        let namen = Set(zuhause.einheiten.flatMap { $0.uebungen.map(\.uebung) })
        #expect(!namen.contains("Bankdrücken") && namen.contains("Liegestütze"))
    }

    @Test("Reihenfolge: nach der zuletzt übernommenen Einheit kommt die nächste, am Ende wieder die erste")
    func reihenfolge() {
        var p = TrainingsplanRegeln.grundplan(TrainingsWunsch(proWoche: 5), profil: Self.profil())
        #expect(TrainingsplanRegeln.naechsteEinheit(p, datum: "2026-12-01") == 0)
        p.vorschlaege["2026-11-30"] = TagesVorschlag(datum: "2026-11-30", einheit: 2, titel: "Beine", angenommen: true)
        #expect(TrainingsplanRegeln.naechsteEinheit(p, datum: "2026-12-01") == 0)
        p.vorschlaege["2026-11-28"] = TagesVorschlag(datum: "2026-11-28", einheit: 0, titel: "Drücken", angenommen: true)
        p.vorschlaege["2026-11-30"]?.angenommen = false
        // Nicht übernommen (ausgefallen): Die übernommene davor zählt, „Ziehen“ ist noch dran.
        #expect(TrainingsplanRegeln.naechsteEinheit(p, datum: "2026-12-01") == 1)
    }

    @Test("Tagesvorschlag ohne Claude: alle Sätze geschafft → 2,5 kg mehr, mit Grund")
    func steigerung() throws {
        let p = TrainingsplanRegeln.grundplan(TrainingsWunsch(proWoche: 4), profil: Self.profil())
        let bank = (0..<3).map { _ in Satz(gewichtKg: 50, wiederholungen: 8) }
        let v = try #require(TrainingsplanRegeln.lokalerVorschlag(p, datum: "2026-12-01") { $0 == "Bankdrücken" ? bank : nil })
        let b = try #require(v.uebungen.first { $0.uebung == "Bankdrücken" })
        #expect(b.gewichtKg == 52.5)
        #expect(b.grund.contains("52,5"))
        #expect(v.hinweis.contains("Bankdrücken"))
        #expect(v.uebungen.first { $0.uebung == "Rudern am Kabel" }?.gewichtKg == nil)
        #expect(v.alsTagesPlan.uebungen.first?.gewichtKg == 52.5)
    }

    @Test("Vorschlagszeit: Morgens-Trainierer am Vorabend 19:30, sonst am Tag um 8")
    func zeiten() {
        let k = Self.kalender()
        let mo = Self.zeit("2026-11-30 00:00")
        #expect(TrainingsplanRegeln.vorschlagZeit(trainingstag: mo, beginnMinuten: 390, kalender: k) == Self.zeit("2026-11-29 19:30"))
        #expect(TrainingsplanRegeln.vorschlagZeit(trainingstag: mo, beginnMinuten: 18 * 60, kalender: k) == Self.zeit("2026-11-30 08:00"))
        // Montag ist Trainingstag (6:30): Sonntag 20 Uhr zeigt schon Montag, Sonntag 10 Uhr noch nichts.
        let istMo: (Date) -> Bool = { k.component(.weekday, from: $0) == 2 }
        #expect(TrainingsplanRegeln.vorschlagsTag(jetzt: Self.zeit("2026-11-29 20:00"), istTrainingstag: istMo,
                                                  beginnMinuten: 390, kalender: k) == mo)
        #expect(TrainingsplanRegeln.vorschlagsTag(jetzt: Self.zeit("2026-11-29 10:00"), istTrainingstag: istMo,
                                                  beginnMinuten: 390, kalender: k) == nil)
        // Am Trainingstag selbst bis drei Stunden nach Beginn.
        #expect(TrainingsplanRegeln.vorschlagsTag(jetzt: Self.zeit("2026-11-30 09:00"), istTrainingstag: istMo,
                                                  beginnMinuten: 390, kalender: k) == mo)
        #expect(TrainingsplanRegeln.vorschlagsTag(jetzt: Self.zeit("2026-11-30 10:00"), istTrainingstag: istMo,
                                                  beginnMinuten: 390, kalender: k) == nil)
        // Wochenfrage sonntags 18:30, ab Sonntagmittag für die kommende Woche.
        #expect(TrainingsplanRegeln.wochenFrageZeit(nach: Self.zeit("2026-11-27 12:00"), kalender: k) == Self.zeit("2026-11-29 18:30"))
        #expect(TrainingsplanRegeln.frageWoche(jetzt: Self.zeit("2026-11-29 18:30"), kalender: k) == mo)
    }

    @Test("Ohne feste Tage gelten die für die Woche gewählten Tage")
    func wochenTage() {
        var p = TrainingsplanRegeln.grundplan(TrainingsWunsch(festeTage: false), profil: Self.profil())
        let di = Self.zeit("2026-12-01 12:00")
        #expect(TrainingsplanRegeln.istTrainingstag(di, plan: p, fest: [2], kalender: Self.kalender()) == false)
        p.wochen[TrainingsplanRegeln.wochenSchluessel(di)] = [3, 5]
        #expect(TrainingsplanRegeln.istTrainingstag(di, plan: p, fest: [2], kalender: Self.kalender()))
        p.wunsch.festeTage = true
        #expect(TrainingsplanRegeln.istTrainingstag(di, plan: p, fest: [2], kalender: Self.kalender()) == false)
    }

    @Test("Claudes Plan: Namen in Schreibweise der App, Werte begrenzt, leere Antwort zählt nicht")
    func claudeAntwort() throws {
        let f = FakePlaner()
        let p = try #require(ClaudePlaner.plan(f.plan, wunsch: TrainingsWunsch(), katalog: ["Bankdrücken", "Kniebeugen"]))
        #expect(p.quelle == .claude)
        #expect(p.einheiten[0].uebungen[0].uebung == "Bankdrücken")
        #expect(p.einheiten[1].uebungen[0].saetze == 8)
        #expect(p.einheiten[1].uebungen[0].wiederholungen == 1)
        #expect(ClaudePlaner.plan(.init(name: "x", erklaerung: "", einheiten: []), wunsch: TrainingsWunsch(), katalog: []) == nil)
        // Frage enthält Ziele, Antworten, Wunsch und Übungsliste.
        var w = TrainingsWunsch(art: .studio, proWoche: 4)
        w.hinweis = "Knie schonen"
        let frage = ClaudePlaner.planFrage(w, profil: Self.profil(zieluebung: "Muscle-up"), katalog: ["Bankdrücken"], verlauf: nil)
        #expect(frage.contains("Muscle-up") && frage.contains("Knie schonen") && frage.contains("4× pro Woche") && frage.contains("Bankdrücken"))
    }
}

@MainActor
@Suite("Trainingsplan: Ablauf")
struct TrainingsplanAblaufTests {
    func kern(_ tmp: TempOrdner, planer: FakePlaner?, zugestimmt: Bool = true) throws -> ScottyKern {
        let d = try #require(UserDefaults(suiteName: "scotty.plan.\(UUID().uuidString)"))
        let e = Einstellungen(speicher: d)
        e.betriebsart = .allein
        e.erinnerungenAn = false
        e.claudePlanZugestimmt = zugestimmt
        // Tag endet um Mitternacht: Sonst gilt nach 0 Uhr noch der Vortag als „heute“ (Bio-Tag), und der Test hinge an der Uhrzeit.
        e.tagEndetMitSchlaf = false
        e.trainingstage = [2, 4, 6]
        let k = ScottyKern(wurzel: tmp.url, demoZiel: nil, einstellungen: e)
        k.claudePlaner = planer
        return k
    }

    @Test("Plan von Claude wird gespeichert und beim nächsten Start gelesen")
    func planVonClaude() async throws {
        let tmp = TempOrdner(); let f = FakePlaner()
        let k = try kern(tmp, planer: f)
        await k.planErstellen(TrainingsWunsch(proWoche: 4), mitClaude: true)
        #expect(f.aufrufe == 1)
        #expect(k.trainingsplan?.quelle == .claude)
        #expect(k.planFehler == nil)
        let neu = try kern(tmp, planer: nil)
        #expect(neu.trainingsplan?.name == "Ober-/Unterkörper")
    }

    @Test("Plan liegt in der Ablage, der Tresor nimmt ihn mit; vom alten Ort zieht er beim Start um (F11)")
    func planInDerAblage() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp, planer: nil)
        await k.planErstellen(TrainingsWunsch(proWoche: 3), mitClaude: false)
        #expect(Dateien.existiert(k.ort.trainingsplanDatei))
        #expect(k.ort.trainingsplanDatei.path.hasPrefix(k.ort.documents.path))
        #expect(TresorSpiegel.quellDateien(k.ort.documents).keys.contains("Trainingsplan/plan.json"))
        #expect(!Dateien.existiert(TrainingsplanSpeicher.alteDatei(k.basisOrdner)))
        #expect(try Data(contentsOf: k.ort.trainingsplanDatei) == JSONFormat.kodierer(.datei).encode(try #require(k.trainingsplan)))

        // Stand vor dem 1.12.: Plan nur neben der Ablage. Beim Start zieht er um und bleibt lesbar.
        let tmp2 = TempOrdner()
        let alt = TrainingsplanSpeicher.alteDatei(tmp2.url)
        try Dateien.schreibeAtomar(Data(contentsOf: k.ort.trainingsplanDatei), nach: alt)
        let neu = try kern(tmp2, planer: nil)
        #expect(neu.trainingsplan?.name == k.trainingsplan?.name && neu.trainingsplan?.einheiten == k.trainingsplan?.einheiten)
        #expect(neu.trainingsplan != nil)
        #expect(Dateien.existiert(neu.ort.trainingsplanDatei))
        #expect(!Dateien.existiert(alt))

        // Plan löschen: auch die Datei in der Ablage ist weg.
        neu.planLoeschen()
        #expect(!Dateien.existiert(neu.ort.trainingsplanDatei))
    }

    @Test("Ohne Einwilligung oder bei Fehler gilt der Grundplan")
    func grundplanAlsErsatz() async throws {
        let tmp = TempOrdner(); let f = FakePlaner()
        let ohne = try kern(tmp, planer: f, zugestimmt: false)
        await ohne.planErstellen(TrainingsWunsch(), mitClaude: true)
        #expect(f.aufrufe == 0)
        #expect(ohne.trainingsplan?.quelle == .grundplan)
        let tmp2 = TempOrdner(); let kaputt = FakePlaner(); kaputt.fehler = true
        let k = try kern(tmp2, planer: kaputt)
        await k.planErstellen(TrainingsWunsch(), mitClaude: true)
        #expect(k.trainingsplan?.quelle == .grundplan)
        #expect(k.planFehler != nil)
    }

    // F3: Ein einziges festes `jetzt` für alle Schritte, auch knapp vor und nach Mitternacht.
    @Test("Tagesvorschlag von Claude, einmal geholt; übernommen steht er im Stand als Plan von heute",
          arguments: ["2026-11-30 14:30", "2026-11-30 23:59", "2026-12-01 00:01"])
    func vorschlagUebernehmen(zeit: String) async throws {
        let tmp = TempOrdner(); let f = FakePlaner()
        let k = try kern(tmp, planer: f)
        let jetzt = Testzeit.um(zeit)
        await k.planErstellen(TrainingsWunsch(proWoche: 4), mitClaude: true, jetzt: jetzt)
        await k.vorschlagHolen(fuer: jetzt, jetzt: jetzt)
        await k.vorschlagHolen(fuer: jetzt, jetzt: jetzt)
        #expect(f.aufrufe == 2)
        let v = try #require(k.vorschlag(fuer: jetzt))
        #expect(v.datum == VertragsZeit.tagText(jetzt))
        #expect(v.quelle == .claude)
        #expect(v.uebungen.first?.gewichtKg == 52.5)
        // Mit Wunsch gibt es eine neue Anfrage, der Wunsch steht in der Frage, der Tag heißt „heute“.
        await k.vorschlagHolen(fuer: jetzt, wunsch: "nur 30 Minuten", jetzt: jetzt)
        #expect(f.aufrufe == 3)
        #expect(f.letzteFrage.contains("nur 30 Minuten"))
        #expect(f.letzteFrage.hasPrefix("Plane das Training für heute."))

        k.vorschlagUebernehmen(v, jetzt: jetzt)
        await k.consumerLauf(jetzt: jetzt)
        let plan = try #require(k.standLeser.stand?.training.planHeute)
        #expect(plan.titel == "Oberkörper")
        #expect(plan.uebungen.map(\.uebung) == ["Bankdrücken"])
        #expect(plan.uebungen.first?.gewichtKg == 52.5)
    }

    @Test("Woche festlegen: Tage gelten für die Woche und als Vorgabe")
    func woche() async throws {
        let tmp = TempOrdner()
        let k = try kern(tmp, planer: nil)
        let jetzt = Testzeit.jetzt
        await k.planErstellen(TrainingsWunsch(festeTage: false), mitClaude: false, jetzt: jetzt)
        #expect(k.wocheOffen(jetzt: jetzt))
        k.wocheFestlegen([3, 5], woche: TrainingsplanRegeln.frageWoche(jetzt: jetzt))
        #expect(!k.wocheOffen(jetzt: jetzt))
        #expect(k.einstellungen.trainingstage == [3, 5])
        k.planLoeschen()
        #expect(k.trainingsplan == nil)
        #expect(try kern(tmp, planer: nil).trainingsplan == nil)
    }
}
