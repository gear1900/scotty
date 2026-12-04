import CryptoKit
import Foundation

// Spur E (Vertrag 1.28): `stand.py` auf dem Gerät. Die App baut `Stand/stand.json` selbst, in derselben Form wie die Zentrale, damit alle Ansichten unverändert
// weiterlaufen. Reine Rechnung ohne Ein-/Ausgabe (testbar); Lesen und Schreiben macht `GeraeteZentraleLauf`.
//
// Abweichungen von `stand.py` (bewusst):
// - Quelle der Nährwerte sind die Auswertungen der App (`Geraet/eintraege/<id>.json`) bzw. Rückmeldungen einer eigenen
//   KI, nicht die CSV-Dateien. Ohne beides zählt ein Eintrag noch nicht („wartet“).
// - Trainings kommen direkt aus `Eintrag.training` (Sätze, Supersatz/Verbundsatz, Ausdauer), Text-Trainings ohne
//   Sätze aus der Auswertung (`training_dauer_min`).
// - Kein Wochenbericht (`woche.md`), keine Sicherheitshinweise, kein `ziele.kcal_art` (die App rechnet die Ziele selbst).

/// Alles, was der Tagesstand braucht. Die Hauptsitzung füllt das aus Speicher, `Geraet/`, `Rueckmeldung/`, Gesundheit,
/// Band, Waage und Profil.
public struct ZentraleEingabe: Sendable {
    /// Alle Einträge (auch gelöschte und Text-Einträge; gelöschte werden übergangen).
    public var eintraege: [Eintrag]
    /// Auswertungen der App je Eintrag-id (Kleinbuchstaben).
    public var auswertungen: [String: GeraetAuswertung]
    /// Rückmeldungen einer eigenen KI (alle Dateien; je Eintrag gilt die jüngste).
    public var rueckmeldungen: [Rueckmeldung]
    /// Schalter „Änderungen von außen immer übernehmen“.
    public var immerUebernehmen: Bool
    /// Vom Nutzer angenommene Vorschläge (Eintrag-ids), wenn `immerUebernehmen` aus ist.
    public var angenommen: Set<String>
    /// Apple Health je Tag (Schritte, aktive kcal, Schlaf, Ruhepuls, Gewicht).
    public var gesundheit: [GesundheitsTag]
    /// Banddaten je Tag (Einschlafzeit für den Bio-Tag; Ersatz für fehlende Health-Werte).
    public var band: [BandTag]
    /// Gewicht je Tag, z. B. `waage.tageswerte()`. Je Tag zählt der erste Wert dieser Liste; Health ergänzt fehlende Tage.
    public var gewicht: [Gewichtsmessung]
    /// Tagesziele, wie die App sie gerade anzeigt (`ScottyKern.tagesZiele.alsZiele`).
    public var ziele: Ziele
    /// Plan und Katalog (Standard: mitgelieferter Startplan).
    public var plan: GeraetePlan
    /// Notiz „Von Scotty“ für heute (z. B. aus Spur D); `nil` = keine. Eine übernommene Rückmeldung mit Notiz geht vor.
    public var scottyNotiz: String?
    /// Von der App gelernte Schreibweisen (kompakter getippter Name -> Katalogname).
    public var gelernteNamen: [String: String]
    /// `false`: der Tag endet um Mitternacht statt beim Einschlafen (Einstellung).
    public var tagEndetMitSchlaf: Bool = true
    /// Übernommene Tagesvorschläge des Trainingsplans (Datum → Plan); gehen für heute vor dem Wochenplan.
    public var tagesplaene: [String: TagesPlan] = [:]
    /// Spur A: Workouts aus Apple Health (alle Quellen; was von Scotty stammt oder doppelt wäre, fällt in der Rechnung weg).
    public var uhrTrainings: [UhrTraining] = []

    public init(eintraege: [Eintrag] = [], auswertungen: [String: GeraetAuswertung] = [:],
                rueckmeldungen: [Rueckmeldung] = [], immerUebernehmen: Bool = false, angenommen: Set<String> = [],
                gesundheit: [GesundheitsTag] = [], band: [BandTag] = [], gewicht: [Gewichtsmessung] = [],
                ziele: Ziele = Ziele(), plan: GeraetePlan = .leer, scottyNotiz: String? = nil,
                gelernteNamen: [String: String] = [:]) {
        self.eintraege = eintraege; self.auswertungen = auswertungen; self.rueckmeldungen = rueckmeldungen
        self.immerUebernehmen = immerUebernehmen; self.angenommen = angenommen; self.gesundheit = gesundheit
        self.band = band; self.gewicht = gewicht; self.ziele = ziele; self.plan = plan; self.scottyNotiz = scottyNotiz
        self.gelernteNamen = gelernteNamen
    }
}

/// Die Rechnung hinter `Stand/stand.json` auf dem Gerät.
public enum GeraeteZentrale {
    /// `tage[]`: so viele Tage bis heute.
    public static let tageAnzahl = 90
    /// `verarbeitet[]`: Einträge so vieler Tage.
    public static let verarbeitetTage = 30
    /// Vor dieser Stunde zählt ohne Einschlafzeit noch der Vortag (wie `band.py`).
    public static let grenzeOhneBand = 4

    /// Was für einen Eintrag gilt: übernommene Rückmeldung vor Auswertung der App.
    public struct Wertung: Hashable, Sendable {
        public var art: Art
        public var posten: [GeraetPosten]
        /// Ergebnis-Satz der Rückmeldung (nur von außen).
        public var ergebnis: String?
        public var beschreibung: String
        /// Revision, für die die Werte gelten.
        public var revision: Int
        public var vonAussen: Bool
        public var befinden: BefindenAngabe?
        public var trainingDauerMin: Int?
    }

    // MARK: Gesamtrechnung

    /// Baut den Stand. `jetzt` und `kalender` bestimmen `heute` (Bio-Tag) und alle Tagesgrenzen.
    public static func rechne(_ e: ZentraleEingabe, jetzt: Date, kalender: Calendar = .current) -> Stand {
        let tage = TagRechner(kalender: kalender, gesundheit: e.gesundheit, band: e.band, mitSchlaf: e.tagEndetMitSchlaf)
        let heute = tage.bioTag(jetzt)
        let gestern = tage.verschoben(heute, um: -1)
        let ersterTag = tage.verschoben(heute, um: -(tageAnzahl - 1))
        let ersterVerarbeitet = tage.verschoben(heute, um: -(verarbeitetTage - 1))

        let katalog = KatalogIndex(plan: e.plan, gelernt: e.gelernteNamen)

        // Je Eintrag: Tag und Wertung; mehrere Fotos derselben Mahlzeit zählen einmal (`gewertet`).
        let g = gewertet(e)
        let posten: [(eintrag: Eintrag, tag: String, wertung: Wertung?)] = g.eintraege.map {
            ($0.eintrag, tage.bioTag($0.eintrag.aufgenommen), $0.wertung)
        }
        let doppelt = g.doppelt

        // Nährwerte je Tag.
        var summen: [String: TagesSumme] = [:]
        for p in posten where !doppelt.contains(p.eintrag.id) {
            guard let w = p.wertung, zaehltNaehrwerte(w.art) else { continue }
            summen[p.tag, default: TagesSumme()].addiere(w, art: w.art)
        }

        // Training.
        let training = TrainingsRechnung(eintraege: posten.map { ($0.eintrag, $0.tag, $0.wertung) }, katalog: katalog,
                                         tage: tage)

        // Workouts einer anderen Uhr aus Apple Health (Spur A). Entscheidung: Sie gehen nur hier in `stand.json`
        // (`training.einheiten` als Übung ohne Sätze mit `quelle`, `tage[].trainiert`), nicht als Eintrag in den
        // Speicher. So zählen sie überall, wo der Stand Training zeigt (Tagebuch, Ring auf „Heute“, Woche), ohne einen
        // Foto-Eintrag vorzutäuschen, landen nicht in `Geraet/eintraege/` und verschwinden von selbst, wenn das Workout
        // in Health gelöscht wird. Muskeln nur bei eindeutigen Arten (`MuskelRechnung.uhrMuskeln`, F12). Gegen Dopplung gilt
        // `UhrRechnung.fremde`: nichts mit Quelle Scotty, nichts mit einem Scotty-Training ±15 min.
        let scottyTrainings = posten.filter { ($0.wertung?.art ?? $0.eintrag.art) == .training }.map(\.eintrag.aufgenommen)
        let uhr = UhrRechnung.fremde(e.uhrTrainings, trainingsZeiten: scottyTrainings)
        let uhrTage = Set(uhr.map { tage.bioTag($0.von) })

        // heute
        var heuteBlock = Heute(datum: heute)
        let s = summen[heute] ?? TagesSumme()
        heuteBlock.kcal = s.kcal.rounded(); heuteBlock.eiweissG = s.eiweiss.rounded()
        heuteBlock.kohlenhydrateG = s.kohlenhydrate.rounded(); heuteBlock.fettG = s.fett.rounded()
        heuteBlock.trinkenMl = s.trinken.rounded(); heuteBlock.koffeinMg = s.koffein.rounded()
        var mahlzeiten: [Mahlzeit] = []
        var getraenke: [GetraenkPosten] = []
        var koffeinVortag: [GetraenkPosten] = []
        var letztesKoffein: Date?
        var supplementTexte: [(name: String, text: String)] = []
        for p in posten where (p.tag == heute || p.tag == gestern) && !doppelt.contains(p.eintrag.id) {
            let zeit = ganzeSekunden(p.eintrag.aufgenommen)
            if p.tag == gestern {
                if let w = p.wertung, zaehltNaehrwerte(w.art) {
                    let mg = w.posten.compactMap(\.koffeinMg).reduce(0, +)
                    if mg > 0 { koffeinVortag.append(GetraenkPosten(zeit: zeit, titel: "", mengeMl: nil, kcal: nil, koffeinMg: mg.rounded())) }
                }
                continue
            }
            let art = p.wertung?.art ?? p.eintrag.art
            if art == .supplement {
                supplementTexte.append(supplementText(p.eintrag, p.wertung))
            }
            guard let w = p.wertung, zaehltNaehrwerte(w.art) else { continue }
            if w.posten.contains(where: { ($0.koffeinMg ?? 0) > 0 }) { letztesKoffein = max(letztesKoffein ?? zeit, zeit) }
            let (essen, trinken) = teile(w)
            if !essen.isEmpty, w.art != .supplement {
                let kcal = essen.compactMap(\.kcal)
                let eiweiss = essen.compactMap(\.eiweissG)
                mahlzeiten.append(Mahlzeit(zeit: zeit, titel: mahlzeitTitel(essen, w),
                                           kcal: kcal.isEmpty ? nil : kcal.reduce(0, +).rounded(),
                                           eiweissG: eiweiss.isEmpty ? nil : eiweiss.reduce(0, +).rounded(),
                                           eintragId: p.eintrag.id))
            }
            for g in trinken {
                getraenke.append(GetraenkPosten(zeit: zeit, titel: kurztitel(g.name), mengeMl: milliliter(g)?.rounded(),
                                                kcal: g.kcal?.rounded(), koffeinMg: g.koffeinMg?.rounded(),
                                                eintragId: p.eintrag.id))
            }
        }
        heuteBlock.letztesKoffein = letztesKoffein
        heuteBlock.mahlzeiten = mahlzeiten
        heuteBlock.getraenke = getraenke
        heuteBlock.koffeinVortag = koffeinVortag
        heuteBlock.supplements = supplementStatus(plan: e.plan.supplements, genommen: supplementTexte)
        heuteBlock.scottyNotiz = scottyNotiz(e, heute: heute)
        let h = tage.gesundheit(heute)
        heuteBlock.schritte = h.schritte; heuteBlock.aktiveKcal = h.aktiveKcal
        heuteBlock.schlafMin = h.schlafMin; heuteBlock.ruhepuls = h.ruhepuls

        // tage (älteste zuerst)
        var tagesListe: [TagesWerte] = []
        tagesListe.reserveCapacity(tageAnzahl)
        var tag = ersterTag
        for _ in 0..<tageAnzahl {
            let s = summen[tag]
            let g = tage.gesundheit(tag)
            tagesListe.append(TagesWerte(
                datum: tag,
                kcal: (s?.hatEssen ?? false) ? s?.kcal.rounded() : nil,
                eiweissG: (s?.hatEssen ?? false) ? s?.eiweiss.rounded() : nil,
                trinkenMl: (s?.hatGetraenk ?? false) ? s?.trinken.rounded() : nil,
                koffeinMg: (s?.hatGetraenk ?? false) ? s?.koffein.rounded() : nil,
                trainiert: training.trainingstage.contains(tag) || uhrTage.contains(tag),
                schritte: g.schritte, schlafMin: g.schlafMin))
            tag = tage.verschoben(tag, um: 1)
        }

        // verarbeitet (neueste zuerst)
        var verarbeitet: [Verarbeitet] = []
        for p in posten.reversed() where p.tag >= ersterVerarbeitet {
            if let v = training.verarbeitet[p.eintrag.id] {
                // Training: Werte aus dem Eintrag; ein übernommener Satz von außen geht vor.
                let ergebnis = (p.wertung?.vonAussen == true ? p.wertung?.ergebnis : nil) ?? v
                verarbeitet.append(Verarbeitet(id: p.eintrag.id, revision: p.eintrag.revision, art: .training, ergebnis: ergebnis))
            } else if let w = p.wertung {
                verarbeitet.append(Verarbeitet(id: p.eintrag.id, revision: w.revision, art: w.art,
                                               ergebnis: w.ergebnis ?? ergebnisText(w, eintrag: p.eintrag)))
            }
        }

        let einheiten = UhrRechnung.einheiten(training.einheiten(ab: ersterTag, plan: e.plan), mit: uhr, ab: ersterTag,
                                              tag: tage.bioTag, uhrzeit: tage.uhrzeit)
        return Stand(
            vertrag: vertragsVersion,
            erzeugt: ganzeSekunden(jetzt),
            ziele: e.ziele,
            heute: heuteBlock,
            tage: tagesListe,
            gewicht: gewichtsVerlauf(e.gewicht, gesundheit: e.gesundheit),
            training: TrainingsStand(planHeute: e.tagesplaene[heute] ?? training.planHeute(heute: heute, plan: e.plan),
                                     uebungen: training.uebungsStaende(),
                                     einheiten: einheiten,
                                     katalog: training.katalogListe(plan: e.plan)),
            verarbeitet: verarbeitet)
    }

    // MARK: Wertung je Eintrag

    /// Je Eintrag-id die Angabe aus der jüngsten Rückmeldung.
    public static func juengsteRueckmeldungen(_ r: [Rueckmeldung]) -> [String: RueckmeldungEintrag] {
        var aus: [String: RueckmeldungEintrag] = [:]
        for m in r.sorted(by: { $0.erzeugt < $1.erzeugt }) {
            for e in m.eintraege { aus[e.eintragId.lowercased()] = e }
        }
        return aus
    }

    /// Eine Annahme gilt genau für diesen Inhalt einer Rückmeldung: Schreibt die KI später andere Werte zum selben
    /// Eintrag, ist das wieder ein offener Vorschlag (Prüfer-Fund 10).
    public static func annahmeSchluessel(_ r: RueckmeldungEintrag) -> String {
        let daten = (try? JSONFormat.kodierer(.geraet).encode(r)) ?? Data(r.eintragId.utf8)
        let sig = SHA256.hash(data: daten).prefix(6).map { String(format: "%02x", $0) }.joined()
        return r.eintragId.lowercased() + "#" + sig
    }

    /// Passt die Rückmeldung zur aktuellen Revision des Eintrags (`nil` = egal)?
    public static func passt(_ r: RueckmeldungEintrag, zu eintrag: Eintrag) -> Bool {
        guard let rev = r.revision else { return true }
        return rev >= eintrag.revision
    }

    /// Was für den Eintrag gilt: Rückmeldung (wenn „immer übernehmen“ oder angenommen, und Revision passt) vor der
    /// Auswertung der App. Ohne beides `nil` (Eintrag „wartet“).
    public static func wertung(eintrag: Eintrag, auswertung a: GeraetAuswertung?, rueckmeldung r: RueckmeldungEintrag?,
                               immerUebernehmen: Bool, angenommen: Set<String>) -> Wertung? {
        if let r, immerUebernehmen || angenommen.contains(annahmeSchluessel(r)), passt(r, zu: eintrag) {
            let art = r.art ?? eintrag.geltendeArt(ausgewertet: a?.art)
            return Wertung(art: art, posten: r.posten ?? a?.posten ?? [],
                           ergebnis: r.ergebnis.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 },
                           beschreibung: a?.beschreibung ?? "", revision: r.revision ?? eintrag.revision, vonAussen: true,
                           befinden: a?.befinden, trainingDauerMin: a?.trainingDauerMin)
        }
        guard let a else { return nil }
        let art = eintrag.geltendeArt(ausgewertet: a.art)
        return Wertung(art: art, posten: a.posten, ergebnis: nil, beschreibung: a.beschreibung, revision: a.revision,
                       vonAussen: false, befinden: a.befinden, trainingDauerMin: a.trainingDauerMin)
    }

    /// Offene Vorschläge (Schalter „immer übernehmen“ aus): jüngste Rückmeldung je Eintrag, der noch da ist, dessen
    /// Revision passt und der noch nicht angenommen wurde. Neueste Einträge zuerst.
    public static func offeneVorschlaege(rueckmeldungen: [Rueckmeldung], eintraege: [Eintrag],
                                         angenommen: Set<String>) -> [RueckmeldungEintrag] {
        let rueck = juengsteRueckmeldungen(rueckmeldungen)
        return eintraege.filter { !$0.geloescht }.sorted { $0.aufgenommen > $1.aufgenommen }.compactMap { e in
            guard let r = rueck[e.id], !angenommen.contains(annahmeSchluessel(r)), passt(r, zu: e) else { return nil }
            return r
        }
    }

    /// Je Eintrag, was gilt, und welche Fotos als doppelt nicht zählen – die eine Regel für den Tagesstand (`rechne`)
    /// und für Apple Health (F10): gelöschte fallen weg, eine angenommene Rückmeldung geht vor der Auswertung der App
    /// (`wertung`), mehrere Fotos derselben Mahlzeit (≤ 20 min, gleiche Gruppe oder gleiche Teile) zählen einmal
    /// (`doppelteFotos`). Einträge älteste zuerst.
    public static func gewertet(_ e: ZentraleEingabe) -> (eintraege: [(eintrag: Eintrag, wertung: Wertung?)], doppelt: Set<String>) {
        let rueck = juengsteRueckmeldungen(e.rueckmeldungen)
        let liste = e.eintraege.filter { !$0.geloescht }.sorted { $0.aufgenommen < $1.aufgenommen }.map { ein in
            (eintrag: ein, wertung: wertung(eintrag: ein, auswertung: e.auswertungen[ein.id], rueckmeldung: rueck[ein.id],
                                            immerUebernehmen: e.immerUebernehmen, angenommen: e.angenommen))
        }
        return (liste, doppelteFotos(liste))
    }

    // MARK: Bausteine

    static func zaehltNaehrwerte(_ art: Art) -> Bool { art == .essen || art == .getraenk || art == .supplement }

    /// Ids von Fotos, die dieselbe Mahlzeit wie ein früheres Foto zeigen (Vorderseite + Etikett, Vorher/Nachher):
    /// höchstens 20 min Abstand und gleiche Gruppe oder dieselben Teile (mindestens zwei); ein einzelnes gleiches Produkt nur binnen 5 min und ohne Notiz (Vorderseite + Etikett). Gezählt wird das Foto mit den
    /// meisten kcal, die anderen gelten als doppelt (REGELN.md: nicht doppelt zählen).
    public static func doppelteFotos(_ liste: [(eintrag: Eintrag, wertung: Wertung?)]) -> Set<String> {
        let essen = liste.filter { $0.eintrag.foto != nil && ($0.wertung.map { zaehltNaehrwerte($0.art) && !$0.posten.isEmpty } ?? false) }
            .sorted { $0.eintrag.aufgenommen < $1.eintrag.aufgenommen }
        func namen(_ w: Wertung?) -> Set<String> {
            Set((w?.posten ?? []).map { Textform.suche($0.name) }.filter { !$0.isEmpty && $0 != "unbekannt" })
        }
        func kcal(_ w: Wertung?) -> Double { (w?.posten ?? []).compactMap(\.kcal).reduce(0, +) }
        var doppelt: Set<String> = []
        for (i, a) in essen.enumerated() where !doppelt.contains(a.eintrag.id) {
            for b in essen[(i + 1)...] where !doppelt.contains(b.eintrag.id) {
                guard b.eintrag.aufgenommen.timeIntervalSince(a.eintrag.aufgenommen) <= 20 * 60 else { break }
                let gleicheGruppe = a.eintrag.gruppe != nil && a.eintrag.gruppe == b.eintrag.gruppe
                // Gleiche Teile, mindestens zwei (derselbe Teller vorher/nachher); ein einzelner gleicher Teil (zwei Dips,
                // zwei Becher) zählt doppelt richtig (Entscheid 26.11.).
                let na = namen(a.wertung), nb = namen(b.wertung)
                let ohneNotiz = a.eintrag.notiz.trimmingCharacters(in: .whitespaces).isEmpty
                    && b.eintrag.notiz.trimmingCharacters(in: .whitespaces).isEmpty
                let gleicherTeller = na.count >= 2 && na == nb
                let gleichesProdukt = ohneNotiz && !na.isEmpty && na == nb
                    && b.eintrag.aufgenommen.timeIntervalSince(a.eintrag.aufgenommen) <= 5 * 60
                guard gleicheGruppe || gleicherTeller || gleichesProdukt else { continue }
                doppelt.insert(kcal(b.wertung) > kcal(a.wertung) ? a.eintrag.id : b.eintrag.id)
            }
        }
        return doppelt
    }

    /// Posten aufgeteilt in Essen und Getränke. Bei Art „Getränk“ ohne markierte Getränke zählt alles als Getränk.
    static func teile(_ w: Wertung) -> (essen: [GeraetPosten], trinken: [GeraetPosten]) {
        if w.art == .getraenk, !w.posten.contains(where: \.istGetraenk) { return ([], w.posten) }
        return (w.posten.filter { !$0.istGetraenk }, w.posten.filter(\.istGetraenk))
    }

    /// Menge eines Getränks in ml (`l` wird umgerechnet, `g` gilt als ml).
    static func milliliter(_ p: GeraetPosten) -> Double? {
        guard let m = p.menge else { return nil }
        return p.einheit.lowercased() == "l" ? m * 1000 : m
    }

    /// Summen eines Tages.
    struct TagesSumme {
        var kcal = 0.0, eiweiss = 0.0, kohlenhydrate = 0.0, fett = 0.0, trinken = 0.0, koffein = 0.0
        var hatEssen = false, hatGetraenk = false

        mutating func addiere(_ w: Wertung, art: Art) {
            let (essen, getraenke) = GeraeteZentrale.teile(w)
            for p in w.posten {
                kcal += p.kcal ?? 0; eiweiss += p.eiweissG ?? 0
                kohlenhydrate += p.kohlenhydrateG ?? 0; fett += p.fettG ?? 0; koffein += p.koffeinMg ?? 0
            }
            if !essen.isEmpty || getraenke.contains(where: { ($0.kcal ?? 0) > 0 }) { hatEssen = true }
            for g in getraenke { trinken += GeraeteZentrale.milliliter(g) ?? 0 }
            if !getraenke.isEmpty || w.posten.contains(where: { ($0.koffeinMg ?? 0) > 0 }) { hatGetraenk = true }
        }
    }

    /// Titel ohne Klammerzusätze („Rührei (2 Eier)“ -> „Rührei“).
    static func kurztitel(_ text: String) -> String {
        var aus = ""
        var tiefe = 0
        for z in text {
            if z == "(" { tiefe += 1; continue }
            if z == ")" { tiefe = max(0, tiefe - 1); continue }
            if tiefe == 0 { aus.append(z) }
        }
        let t = aus.split(whereSeparator: { $0 == " " }).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? text.trimmingCharacters(in: .whitespaces) : t
    }

    static func mahlzeitTitel(_ essen: [GeraetPosten], _ w: Wertung) -> String {
        var namen: [String] = []
        for p in essen {
            let t = kurztitel(p.name)
            if !t.isEmpty, !namen.contains(t) { namen.append(t) }
        }
        if !namen.isEmpty { return namen.joined(separator: ", ") }
        let b = w.beschreibung.trimmingCharacters(in: .whitespaces)
        return b.isEmpty ? Art.essen.name : b
    }

    /// Name und Prüftext eines Supplement-Eintrags (Notiz, Beschreibung, Posten, Ergebnis).
    static func supplementText(_ e: Eintrag, _ w: Wertung?) -> (name: String, text: String) {
        let postenNamen = w?.posten.map(\.name).filter { !$0.isEmpty } ?? []
        let notiz = e.notiz.trimmingCharacters(in: .whitespacesAndNewlines)
        let beschreibung = w?.beschreibung.trimmingCharacters(in: .whitespaces) ?? ""
        let name = postenNamen.first ?? (beschreibung.isEmpty ? (notiz.isEmpty ? Art.supplement.name : notiz) : beschreibung)
        let text = ([notiz, beschreibung, w?.ergebnis ?? ""] + postenNamen).joined(separator: " ")
        return (name, text)
    }

    /// Supplements laut Plan (genommen, wenn ein Supplement-Eintrag des Tages den Namen enthält), dazu Eingenommenes,
    /// das nicht im Plan steht (wie `stand.py`).
    static func supplementStatus(plan: [String], genommen: [(name: String, text: String)]) -> [SupplementStatus] {
        var aus = plan.map { name in
            SupplementStatus(name: name, genommen: genommen.contains { $0.text.localizedCaseInsensitiveContains(name) })
        }
        for g in genommen where !aus.contains(where: { g.text.localizedCaseInsensitiveContains($0.name) }) {
            aus.append(SupplementStatus(name: g.name, genommen: true))
        }
        return aus
    }

    /// Notiz „Von Scotty“: übernommene Rückmeldung für heute vor der Notiz der App vor der des Plans.
    static func scottyNotiz(_ e: ZentraleEingabe, heute: String) -> String? {
        if e.immerUebernehmen,
           let r = e.rueckmeldungen.filter({ $0.datum == heute && !($0.scottyNotiz ?? "").isEmpty })
            .max(by: { $0.erzeugt < $1.erzeugt }) {
            return r.scottyNotiz
        }
        if let n = e.scottyNotiz?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return n }
        return e.plan.scottyNotiz
    }

    /// Gewicht je Tag: erster Wert aus `gewicht`, fehlende Tage aus Health. Älteste zuerst.
    static func gewichtsVerlauf(_ gewicht: [Gewichtsmessung], gesundheit: [GesundheitsTag]) -> [Gewichtsmessung] {
        var jeTag: [String: Gewichtsmessung] = [:]
        for g in gewicht where g.kg != nil && !g.datum.isEmpty && jeTag[g.datum] == nil {
            jeTag[g.datum] = Gewichtsmessung(datum: g.datum, kg: runde1(g.kg), koerperfettProzent: runde1(g.koerperfettProzent))
        }
        for t in gesundheit where t.gewichtKg != nil && jeTag[t.datum] == nil {
            jeTag[t.datum] = Gewichtsmessung(datum: t.datum, kg: runde1(t.gewichtKg), koerperfettProzent: runde1(t.koerperfettProzent))
        }
        return jeTag.values.sorted { $0.datum < $1.datum }
    }

    // MARK: Ergebnis-Satz (`verarbeitet[].ergebnis`)

    /// Kurzer Klartext wie bei der Zentrale, z. B. „Rührei mit Proteinkäse · 420 kcal · 32 g Eiweiß · Quelle: Tabelle“.
    static func ergebnisText(_ w: Wertung, eintrag: Eintrag) -> String {
        let beschreibung = w.beschreibung.trimmingCharacters(in: .whitespaces)
        let kcal = w.posten.compactMap(\.kcal)
        let eiweiss = w.posten.compactMap(\.eiweissG)
        let koffein = w.posten.compactMap(\.koffeinMg).reduce(0, +)
        switch w.art {
        case .essen:
            let (essen, _) = teile(w)
            var stuecke = [beschreibung.isEmpty ? mahlzeitTitel(essen.isEmpty ? w.posten : essen, w) : beschreibung]
            if !kcal.isEmpty { stuecke.append("\(Zahlformat.ganz(kcal.reduce(0, +))) kcal") }
            if !eiweiss.isEmpty { stuecke.append("\(Zahlformat.ganz(eiweiss.reduce(0, +))) g Eiweiß") }
            if let q = quellenText(w.posten) { stuecke.append(q) }
            return stuecke.joined(separator: " · ")
        case .getraenk:
            let namen = w.posten.map { p -> String in
                let n = kurztitel(p.name)
                return milliliter(p).map { "\(n) \(mengenText($0))" } ?? n
            }
            var stuecke = [namen.isEmpty ? (beschreibung.isEmpty ? Art.getraenk.name : beschreibung) : namen.joined(separator: ", ")]
            let k = kcal.reduce(0, +)
            if k >= 1 { stuecke.append("\(Zahlformat.ganz(k)) kcal") }
            if koffein >= 1 { stuecke.append("\(Zahlformat.ganz(koffein)) mg Koffein") }
            if k >= 1 || koffein >= 1, let q = quellenText(w.posten) { stuecke.append(q) }
            return stuecke.joined(separator: " · ")
        case .supplement:
            if !beschreibung.isEmpty { return beschreibung }
            let namen = w.posten.map(\.name).filter { !$0.isEmpty }
            if !namen.isEmpty { return namen.joined(separator: ", ") }
            let n = eintrag.notiz.trimmingCharacters(in: .whitespacesAndNewlines)
            return n.isEmpty ? Art.supplement.name : n
        case .training:
            var stuecke = [beschreibung.isEmpty ? Art.training.name : beschreibung]
            if let d = w.trainingDauerMin, !beschreibung.contains("\(d) min") { stuecke.append("\(d) min") }
            return stuecke.joined(separator: " · ")
        case .waage:
            return beschreibung.isEmpty ? Art.waage.name : beschreibung
        case .sonstiges:
            if let b = w.befinden { return "Befinden notiert: \(befindenWort(b))" }
            return beschreibung.isEmpty ? "Notiert" : beschreibung
        }
    }

    static func befindenWort(_ b: BefindenAngabe) -> String {
        let woerter = ["durchfall": "Durchfall", "bauchschmerzen": "Bauchschmerzen", "blaehungen": "Blähungen",
                       "uebelkeit": "Übelkeit", "sodbrennen": "Sodbrennen", "verstopfung": "Verstopfung",
                       "muede": "müde", "kopfschmerzen": "Kopfschmerzen", "energie_gut": "viel Energie", "krank": "krank"]
        let wort = woerter[b.art] ?? b.art.replacingOccurrences(of: "_", with: " ")
        switch b.staerke {
        case 1: return "\(wort) (leicht)"
        case 3: return "\(wort) (stark)"
        default: return wort
        }
    }

    /// „Quelle: Tabelle“ bzw. mehrere Quellen in der Reihenfolge der Posten.
    static func quellenText(_ posten: [GeraetPosten]) -> String? {
        var namen: [String] = []
        for p in posten {
            let n: String = switch p.quelle {
            case .nutzer: "eigene Angabe"
            case .etikett: "Etikett auf dem Foto"
            case .strichcode: "Strichcode"
            case .produktliste: "eigene Produktliste"
            case .tabelle: "Tabelle"
            case .schaetzung: "geschätzt"
            case .claude: "Claude"
            }
            if !namen.contains(n) { namen.append(n) }
        }
        return namen.isEmpty ? nil : "Quelle: " + namen.joined(separator: ", ")
    }

    /// „0,5 l“ ab 500 ml in Zehnerschritten, sonst „250 ml“.
    static func mengenText(_ ml: Double) -> String {
        if ml >= 500, (ml / 10).rounded() * 10 == ml.rounded() { return "\(Zahlformat.zahl(ml / 1000, stellen: 2)) l" }
        return "\(Zahlformat.ganz(ml)) ml"
    }

    // MARK: Zahlen

    static func runde1(_ x: Double?) -> Double? { x.map { ($0 * 10).rounded() / 10 } }


    /// Zeit auf ganze Sekunden (so übersteht sie das Schreiben und Lesen nach Vertrag unverändert).
    static func ganzeSekunden(_ d: Date) -> Date {
        Date(timeIntervalSince1970: d.timeIntervalSince1970.rounded(.down))
    }
}

// MARK: - Tage

/// Tagesgrenzen, Bio-Tag und Gesundheitswerte je Tag.
struct TagRechner {
    let kalender: Calendar
    /// Einschlafzeit je Kalendertag (Band vor Health).
    private var schlafVon: [String: Date] = [:]
    private var werte: [String: GesundheitsWerte] = [:]
    /// `false`: Kalendertag (Mitternacht) statt Bio-Tag.
    var mitSchlaf = true

    struct GesundheitsWerte {
        var schritte: Double?, aktiveKcal: Double?, schlafMin: Double?, ruhepuls: Double?
    }

    init(kalender: Calendar, gesundheit: [GesundheitsTag], band: [BandTag], mitSchlaf: Bool = true) {
        self.kalender = kalender
        self.mitSchlaf = mitSchlaf
        var b: [String: BandTag] = [:]
        for t in band { b[t.datum] = t }
        var g: [String: GesundheitsTag] = [:]
        for t in gesundheit { g[t.datum] = t }
        for datum in Set(b.keys).union(g.keys) {
            let x = g[datum], y = b[datum]
            if let v = y?.schlafVon ?? x?.schlafVon { schlafVon[datum] = v }
            werte[datum] = GesundheitsWerte(
                schritte: GesundheitsRechnung.schritte(health: x?.schritte.map(Double.init), band: y?.schritte),
                aktiveKcal: (x?.aktiveKcal ?? y?.aktiveKcal).map(Double.init),
                schlafMin: (x?.schlafMin ?? y?.schlafMin).map(Double.init),
                ruhepuls: x?.ruhepuls.map(Double.init))
        }
    }

    func gesundheit(_ tag: String) -> GesundheitsWerte { werte[tag] ?? GesundheitsWerte() }

    /// `JJJJ-MM-TT`, gregorianisch in der Zeitzone des Kalenders (F37).
    func text(_ d: Date) -> String { VertragsZeit.tagText(d, kalender: kalender) }

    func datum(_ tag: String) -> Date? { VertragsZeit.tag(tag, zone: kalender.timeZone) }

    func verschoben(_ tag: String, um n: Int) -> String {
        guard let d = datum(tag), let neu = kalender.date(byAdding: .day, value: n, to: d) else { return tag }
        return text(neu)
    }

    /// `mo` … `so`.
    func wochentag(_ tag: String) -> String {
        guard let d = datum(tag) else { return "" }
        return Wochentage.kennung(d, kalender: kalender)
    }

    /// „HH:MM“ im Kalender.
    func uhrzeit(_ d: Date) -> String {
        let k = kalender.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", k.hour ?? 0, k.minute ?? 0)
    }

    /// Bio-Tag (Vertrag 1.5, `band.py → biotag`): ab 12 Uhr der Kalendertag. Davor: Hat der Tag eine Einschlafzeit an
    /// demselben Kalendertag und liegt `zeit` davor, der Vortag; ohne Einschlafzeit vor 4 Uhr der Vortag.
    func bioTag(_ zeit: Date) -> String {
        let tag = text(zeit)
        let stunde = kalender.component(.hour, from: zeit)
        if !mitSchlaf || stunde >= 12 { return tag }
        let vortag = verschoben(tag, um: -1)
        guard let eingeschlafen = schlafVon[tag] else {
            return stunde < GeraeteZentrale.grenzeOhneBand ? vortag : tag
        }
        if text(eingeschlafen) == tag && zeit < eingeschlafen { return vortag }
        return tag
    }
}

// MARK: - Katalog

/// Getippte Namen -> Katalogname und Muskelgruppe (Name, Schreibweisen, gelernte Namen; Vergleich `Textform.kompakt`).
struct KatalogIndex {
    private var index: [String: (name: String, gruppe: String?)] = [:]
    private let gelernt: [String: String]

    init(plan: GeraetePlan, gelernt: [String: String]) {
        self.gelernt = gelernt
        for (name, info) in plan.katalog {
            index[Textform.kompakt(name)] = (name, info.muskelgruppe)
        }
        for (name, info) in plan.katalog {
            for s in info.synonyme where index[Textform.kompakt(s)] == nil {
                index[Textform.kompakt(s)] = (name, info.muskelgruppe)
            }
        }
    }

    /// Katalogname und Muskelgruppe; unbekannt: der getippte Name (getrimmt), Gruppe `nil`.
    func normal(_ roh: String) -> (name: String, gruppe: String?) {
        let n = roh.trimmingCharacters(in: .whitespacesAndNewlines)
        return treffer(n) ?? (n, nil)
    }

    /// Nur ein echter Katalogtreffer.
    func treffer(_ roh: String) -> (name: String, gruppe: String?)? {
        let k = Textform.kompakt(roh)
        guard !k.isEmpty else { return nil }
        if let t = index[k] { return t }
        if let g = gelernt[k], let t = index[Textform.kompakt(g)] { return t }
        return nil
    }

    func gruppe(_ name: String) -> String? { treffer(name)?.gruppe }
}
