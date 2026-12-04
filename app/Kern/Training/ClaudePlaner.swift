import Foundation

/// Claude als Trainer: plant den Split aus Zielen und Antworten und passt den Tagesvorschlag an den Verlauf an.
/// Gleicher Zugang wie `ClaudeKontrolle` (Sonnet 5.5 über App Attest), eigene Einwilligung
/// (`Einstellungen.claudePlanZugestimmt`), zählt aufs selbe Tageslimit.
public enum ClaudePlaner {
    static let anweisung = """
        Du bist ein erfahrener Personal Trainer und planst für eine Fitness-App. Der Nutzer lebt in Deutschland und \
        spricht Deutsch; schreib kurz, freundlich, in der Du-Form, ohne Fachchinesisch. Plane sicher und realistisch: \
        lieber etwas weniger als zu viel, Anfänger mit einfachen Geräten und Maschinen, Grundübungen vor \
        Isolationsübungen, jede Muskelgruppe mindestens einmal, Gegenspieler ausgeglichen (Drücken und Ziehen). \
        Halte dich an Einschränkungen des Nutzers. Nimm für Übungen möglichst genau die Namen aus der Liste der App, \
        damit sie seine Fotos vom Gerät zuordnen kann. Gründe: ein kurzer Satz je Übung, warum sie für genau diesen \
        Nutzer drin ist (Ziel, Schwachstelle, Reihenfolge), keine allgemeinen Floskeln.
        """

    // MARK: Plan

    /// Text zur Planung: Ziele und Körper aus dem Profil, die Antworten, die Übungsliste, bisheriges Training.
    public static func planFrage(_ w: TrainingsWunsch, profil: Profil, katalog: [String], verlauf: String?,
                                 jahr: Int = VertragsZeit.jahr(Zeitgeber.jetzt)) -> String {
        var t = "Erstelle einen Trainingsplan (Split) für eine Woche.\n\n"
        t += "Ziele: " + ziele(profil) + "\n"
        t += "Person: " + person(profil, jahr: jahr) + "\n"
        t += "Trainiert: \(w.art.titel), \(w.proWoche)× pro Woche, je \(w.art == .ems ? 20 : w.minuten) Minuten. "
        t += "Erfahrung: \(w.erfahrung.titel). Gewünschte Härte: \(w.intensitaet.titel) (\(w.intensitaet.text)).\n"
        let h = w.hinweis.trimmingCharacters(in: .whitespacesAndNewlines)
        if !h.isEmpty { t += "Wünsche und Einschränkungen des Nutzers: „\(h)“\n" }
        if let verlauf, !verlauf.isEmpty { t += "Bisheriges Training (neueste zuerst):\n\(verlauf)\n" }
        switch w.art {
        case .ems:
            t += "\nDer Nutzer macht EMS-Training mit Trainer, die Übungen im Anzug gibt der Trainer vor. Plane darum "
                + "genau eine Einheit „EMS-Training“ ohne Übungen; der Fokus nennt, worauf er an EMS-Tagen achten soll. "
                + "Erkläre, warum mindestens ein Tag Pause zwischen zwei EMS-Terminen wichtig ist."
        case .zuhause:
            t += "\nNur Übungen ohne Geräte (eigenes Körpergewicht, höchstens eine Klimmzugstange)."
        case .studio:
            break
        }
        t += "\n\nÜbungen der App: " + katalog.joined(separator: ", ")
        t += "\n\nGib 1 bis 4 Einheiten zurück, die sich der Reihe nach abwechseln. Je Einheit höchstens "
            + "\(TrainingsplanRegeln.anzahlUebungen(minuten: w.minuten)) Übungen, die in \(w.minuten) Minuten passen. "
            + "Sätze und Wiederholungen passend zu Ziel und Härte. Bei Halteübungen wie Plank: Wiederholungen 1, die "
            + "Sekunden in den Grund."
        return t
    }

    /// Text zum Tagesvorschlag: die Einheit, der Vorschlag nach festen Regeln (mit Gewichten nach dem letzten Mal), der
    /// Verlauf und ein Wunsch des Nutzers für heute.
    public static func tagFrage(_ plan: Trainingsplan, lokal: TagesVorschlag, tag: String, verlauf: String?,
                                wunsch: String?, profil: Profil) -> String {
        var t = "Plane das Training für \(tag). Ziele: \(ziele(profil)). Härte: \(plan.wunsch.intensitaet.titel), "
            + "\(plan.wunsch.minuten) Minuten, \(plan.wunsch.erfahrung.titel).\n"
        let h = plan.wunsch.hinweis.trimmingCharacters(in: .whitespacesAndNewlines)
        if !h.isEmpty { t += "Dauerhafte Wünsche und Einschränkungen: „\(h)“\n" }
        let e = plan.einheiten[lokal.einheit % max(plan.einheiten.count, 1)]
        t += "Laut Plan ist heute „\(e.titel)“ dran (\(e.fokus)). Vorschlag der App nach festen Regeln:\n"
        for u in lokal.uebungen {
            let kg = u.gewichtKg.map { ", \(Zahlformat.gewicht($0)) kg" } ?? ""
            t += "- \(u.uebung): \(u.saetze) × \(u.wiederholungen)\(kg)\n"
        }
        if let verlauf, !verlauf.isEmpty { t += "Letzte Trainings (neueste zuerst):\n\(verlauf)\n" }
        if let w = wunsch?.trimmingCharacters(in: .whitespacesAndNewlines), !w.isEmpty {
            t += "Wunsch des Nutzers für heute, der geht vor: „\(w)“\n"
        }
        t += "\nPasse den Vorschlag an, wo der Verlauf es nahelegt (Gewicht steigern, wenn alle Sätze geschafft; halten "
            + "oder senken, wenn nicht; Muskelgruppe der letzten 48 Stunden schonen). Bleib sonst nah am Plan. Gewichte "
            + "in kg in sinnvollen Schritten, ohne bekanntes Gewicht 0. hinweis: ein bis zwei Sätze, warum heute so."
        return t
    }

    static func ziele(_ p: Profil) -> String {
        var z: [String] = [p.hauptziel?.titel ?? "allgemein fitter werden"]
        for n in Profil.Nebenziel.allCases where p.nebenziele.contains(n) {
            if n == .uebung, let u = p.zieluebung, !u.isEmpty { z.append("Zielübung: \(u)") } else { z.append(n.titel) }
        }
        return z.joined(separator: ", ")
    }

    static func person(_ p: Profil, jahr: Int) -> String {
        var t: [String] = []
        if let g = p.geschlecht, g != .keineAngabe { t.append(g.titel) }
        if let j = p.geburtsjahr { t.append("\(jahr - j) Jahre") }
        if let c = p.groesseCm { t.append("\(c) cm") }
        if let kg = p.gewichtKg { t.append("\(Int(kg.rounded())) kg") }
        return t.isEmpty ? "keine Angaben" : t.joined(separator: ", ")
    }

    /// Bisheriges Training als kurze Liste für Claude (höchstens `tage` Einheiten, neueste zuerst).
    public static func verlauf(_ einheiten: [Einheit], tage: Int = 6) -> String {
        einheiten.sorted { $0.datum > $1.datum }.prefix(tage).map { e in
            let us = e.uebungen.map { u -> String in
                let s = u.saetze.map { s in s.gewichtKg.map { "\(s.wiederholungen)×\(Zahlformat.gewicht($0))" } ?? "\(s.wiederholungen)" }
                return s.isEmpty ? u.uebung : "\(u.uebung) \(s.joined(separator: ", "))"
            }
            return "\(e.datum)\(e.titel.map { " \($0)" } ?? ""): " + us.joined(separator: "; ")
        }.joined(separator: "\n")
    }

    // MARK: Antworten übernehmen

    /// Namen auf die Schreibweise der App bringen, wenn Claude eine Katalogübung nur anders geschrieben hat.
    static func katalogName(_ name: String, katalog: [String]) -> String {
        let n = Textform.suche(name)
        return katalog.first { Textform.suche($0) == n } ?? name.trimmingCharacters(in: .whitespaces)
    }

    /// Antwort zur Planung als Plan. `nil`, wenn nichts Brauchbares kam.
    public static func plan(_ roh: PlanRoh, wunsch: TrainingsWunsch, katalog: [String], jetzt: Date = Zeitgeber.jetzt) -> Trainingsplan? {
        let einheiten = roh.einheiten.prefix(4).map { e in
            PlanEinheit(titel: e.titel.trimmingCharacters(in: .whitespaces), fokus: e.fokus,
                        uebungen: wunsch.art == .ems ? [] : e.uebungen.prefix(8).map {
                            PlanVorgabe(uebung: katalogName($0.uebung, katalog: katalog), saetze: min(8, max(1, $0.saetze)),
                                        wiederholungen: min(50, max(1, $0.wiederholungen)), grund: $0.grund)
                        })
        }.filter { !$0.titel.isEmpty && (wunsch.art == .ems || !$0.uebungen.isEmpty) }
        guard !einheiten.isEmpty else { return nil }
        // Doppelte Titel würden sich in der Liste überdecken.
        var gesehen: Set<String> = []
        let eindeutig = einheiten.map { e -> PlanEinheit in
            var e = e
            while gesehen.contains(e.titel) { e.titel += " 2" }
            gesehen.insert(e.titel)
            return e
        }
        return Trainingsplan(erstellt: jetzt, quelle: .claude, wunsch: wunsch, name: roh.name, erklaerung: roh.erklaerung,
                             einheiten: eindeutig)
    }

    /// Antwort zum Tag als Vorschlag. `nil`, wenn keine Übung kam (außer bei EMS).
    public static func tag(_ roh: TagRoh, lokal: TagesVorschlag, emsPlan: Bool, katalog: [String]) -> TagesVorschlag? {
        let uebungen = emsPlan ? [] : roh.uebungen.prefix(9).map {
            VorschlagUebung(uebung: katalogName($0.uebung, katalog: katalog), saetze: min(8, max(1, $0.saetze)),
                            wiederholungen: min(50, max(1, $0.wiederholungen)),
                            gewichtKg: $0.gewichtKg > 0 ? GeraeteZentrale.runde1($0.gewichtKg) : nil, grund: $0.grund)
        }
        if !emsPlan, uebungen.isEmpty { return nil }
        var v = lokal
        v.titel = roh.titel.trimmingCharacters(in: .whitespaces).isEmpty ? lokal.titel : roh.titel
        v.hinweis = roh.hinweis
        v.uebungen = uebungen
        v.quelle = .claude
        v.angenommen = false
        return v
    }

    // MARK: Rohformen

    public struct UebungRoh: Sendable, Hashable {
        public var uebung: String; public var saetze: Int; public var wiederholungen: Int
        public var gewichtKg: Double; public var grund: String
        public init(uebung: String, saetze: Int, wiederholungen: Int, gewichtKg: Double = 0, grund: String = "") {
            self.uebung = uebung; self.saetze = saetze; self.wiederholungen = wiederholungen
            self.gewichtKg = gewichtKg; self.grund = grund
        }
    }

    public struct EinheitRoh: Sendable, Hashable {
        public var titel: String; public var fokus: String; public var uebungen: [UebungRoh]
        public init(titel: String, fokus: String, uebungen: [UebungRoh]) {
            self.titel = titel; self.fokus = fokus; self.uebungen = uebungen
        }
    }

    public struct PlanRoh: Sendable, Hashable {
        public var name: String; public var erklaerung: String; public var einheiten: [EinheitRoh]
        public init(name: String, erklaerung: String, einheiten: [EinheitRoh]) {
            self.name = name; self.erklaerung = erklaerung; self.einheiten = einheiten
        }
    }

    public struct TagRoh: Sendable, Hashable {
        public var titel: String; public var hinweis: String; public var uebungen: [UebungRoh]
        public init(titel: String, hinweis: String, uebungen: [UebungRoh]) {
            self.titel = titel; self.hinweis = hinweis; self.uebungen = uebungen
        }
    }
}

/// Die eigentlichen Anfragen, austauschbar für Tests.
public protocol ClaudePlanDienst: Sendable {
    func planen(frage: String) async throws -> ClaudePlaner.PlanRoh
    func tag(frage: String) async throws -> ClaudePlaner.TagRoh
}

#if SCOTTY_APP && canImport(ClaudeForFoundationModels)
import ClaudeForFoundationModels
import FoundationModels

@Generable
struct ClaudePlanUebung {
    @Guide(description: "Name der Übung, möglichst genau aus der Liste der App")
    var uebung: String
    var saetze: Int
    @Guide(description: "Wiederholungen je Satz; bei Halteübungen 1")
    var wiederholungen: Int
    @Guide(description: "Ein kurzer Satz, warum diese Übung für diesen Nutzer drin ist")
    var grund: String
}

@Generable
struct ClaudePlanEinheit {
    @Guide(description: "Kurzer Name, z. B. Oberkörper, Beine, Ganzkörper A")
    var titel: String
    @Guide(description: "Ein Satz, worum es in der Einheit geht")
    var fokus: String
    var uebungen: [ClaudePlanUebung]
}

@Generable
struct ClaudePlanAntwort {
    @Guide(description: "Name des Splits, z. B. Ober-/Unterkörper")
    var name: String
    @Guide(description: "Zwei bis drei Sätze, warum dieser Plan zu Zielen und Alltag des Nutzers passt")
    var erklaerung: String
    var einheiten: [ClaudePlanEinheit]
}

@Generable
struct ClaudeTagUebung {
    @Guide(description: "Name der Übung, möglichst genau aus der Liste der App")
    var uebung: String
    var saetze: Int
    var wiederholungen: Int
    @Guide(description: "Gewicht in kg, 0 wenn ohne oder unbekannt")
    var gewichtKg: Double
    @Guide(description: "Ein kurzer Satz, warum die Übung heute so drin ist")
    var grund: String
}

@Generable
struct ClaudeTagAntwort {
    var titel: String
    @Guide(description: "Ein bis zwei Sätze, warum das Training heute so aussieht")
    var hinweis: String
    var uebungen: [ClaudeTagUebung]
}

/// Claude über „Claude for Foundation Models“, angemeldet per App Attest (nur echte Geräte).
public struct ClaudePlanDienstApp: ClaudePlanDienst {
    public init() {}

    private func sitzung() async throws -> LanguageModelSession {
        let kennung = try ClaudeKontrolle.kennungFuerAnfrage()
        let modell = ClaudeLanguageModel(name: .sonnet5_5, auth: .appAttest(clientID: kennung),
                                         fixedEffort: .medium, fallbacks: .serverDefault, timeout: 120)
        try await modell.authenticateIfNeeded()
        return LanguageModelSession(model: modell, instructions: ClaudePlaner.anweisung)
    }

    public func planen(frage: String) async throws -> ClaudePlaner.PlanRoh {
        let a = try await sitzung().respond(to: frage, generating: ClaudePlanAntwort.self).content
        return .init(name: a.name, erklaerung: a.erklaerung, einheiten: a.einheiten.map { e in
            .init(titel: e.titel, fokus: e.fokus, uebungen: e.uebungen.map {
                .init(uebung: $0.uebung, saetze: $0.saetze, wiederholungen: $0.wiederholungen, grund: $0.grund)
            })
        })
    }

    public func tag(frage: String) async throws -> ClaudePlaner.TagRoh {
        let a = try await sitzung().respond(to: frage, generating: ClaudeTagAntwort.self).content
        return .init(titel: a.titel, hinweis: a.hinweis, uebungen: a.uebungen.map {
            .init(uebung: $0.uebung, saetze: $0.saetze, wiederholungen: $0.wiederholungen, gewichtKg: $0.gewichtKg,
                  grund: $0.grund)
        })
    }
}
#endif
