import SwiftUI

/// Bereich „Heute“: Was ist jetzt dran? Drei Leitwerte an fester Stelle (Erholung, Essen, Training), der eine Satz
/// von Scotty, vier Nebenwerte und was heute schon eingetragen ist. Alles Weitere liegt eine Ebene tiefer in den
/// Bereichen Körper, Essen und Training.
struct HeuteAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @Environment(UebersichtZustand.self) private var zustand
    @Environment(\.dynamicTypeSize) private var schrift

    private var stand: Stand? { kern.standLeser.stand }
    private var heute: Heute? { stand.flatMap { $0.heuteIstAktuell() ? $0.heute : nil } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                EinrichtungsHinweis()
                PruefKarte()
                leitwerte
                scottyKarte
                if let heute {
                    nebenwerte(heute)
                } else {
                    statusKarte
                }
                bisher
                VStack(spacing: 4) {
                    fusszeile
                    BandFusszeile()
                }
                .padding(.top, 8)
                DemoUntenMarke()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .demoAnker()
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Heute")
        .navigationSubtitle(Self.untertitel(stand))
        .refreshable {
            await kern.aktivGeworden()
            await kern.band.abgleichen(erzwingen: true)
        }
        .uebersichtLeiste()
    }

    /// Nach Mitternacht läuft der Vortag weiter, bis man schläft (Bio-Tag) – dann steht dessen Datum oben.
    static func untertitel(_ stand: Stand?, jetzt: Date = Zeitgeber.jetzt) -> String {
        if let stand, stand.heuteIstAktuell(jetzt: jetzt), let datum = stand.heute?.datum,
           datum != VertragsZeit.tagText(jetzt), let tag = VertragsZeit.tag(datum) {
            return "\(Formate.tagLang(tag)) · läuft, bis du schläfst"
        }
        return Formate.tagLang(jetzt)
    }

    // MARK: Wochenrückblick

    /// Montag bis Mittwoch: „Deine Woche ist da“. Danach liegt der Rückblick unter „Ich“.
    @ViewBuilder
    private var wocheKarte: some View {
        let jetzt = Zeitgeber.jetzt
        let wochentag = Calendar.current.component(.weekday, from: jetzt)
        if [2, 3, 4].contains(wochentag),
           let r = WochenKarten.bauen(stand: stand, band: kern.band.tage, profil: kern.einstellungen.profil,
                                      ziele: kern.tagesZiele, befinden: kern.befinden.marken,
                                      schlafbedarfMin: kern.einstellungen.schlafbedarfMinuten, jetzt: jetzt, kalender: .current) {
            WochenStoryKarte(rueckblick: r) { zustand.storyOffen = true }
        }
    }

    // MARK: Leitwerte

    private var leitwerte: some View {
        let e = Self.erholung(kern)
        let essen = Self.essenRing(heute: heute, ziele: kern.tagesZiele)
        let t = trainingRing
        return WerteReihe(abstand: 4) {
            Button { navigation.uebersichtBereich = .koerper } label: {
                LeitRing(titel: "Erholung", wort: e.wort, lage: e.lage, anteil: e.anteil, mitte: e.mitte, symbol: e.symbol)
            }
            .accessibilityHint("Öffnet den Bereich Körper")
            Button { navigation.uebersichtBereich = .essen } label: {
                LeitRing(titel: "Essen", wort: essen.wort, lage: essen.lage, anteil: essen.anteil, mitte: essen.mitte,
                         warnt: essen.warnt)
            }
            .accessibilityHint("Öffnet den Bereich Essen")
            Button { navigation.uebersichtBereich = .training } label: {
                LeitRing(titel: "Training", wort: t.wort, lage: t.lage, anteil: t.anteil, mitte: t.mitte, symbol: t.symbol)
            }
            .accessibilityHint("Öffnet den Bereich Training")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
        .karte()
    }

    struct Ring: Equatable {
        var anteil: Double
        var mitte: String?
        var symbol: String?
        var wort: String
        var lage: KachelLage
        var warnt = false
    }

    /// Erholung: Schlaf der letzten Nacht gegen den Bedarf, als Wort die Erholungsstufe des Bandes.
    @MainActor
    static func erholung(_ kern: ScottyKern) -> Ring {
        let b = kern.band
        let nacht = b.gekoppelt ? b.letzteNacht : nil
        let bedarf = Double(kern.einstellungen.schlafbedarfMinuten)
        let minuten = nacht?.schlafMin.map(Double.init)
            ?? GesundheitsRechnung.heutigeWerte(stand: kern.standLeser.stand, gesundheit: kern.gesundheit.tage,
                                               ziele: kern.tagesZiele).schlafMin
        guard let minuten, minuten > 0 else {
            return Ring(anteil: 0, symbol: "moon.zzz", wort: "keine Nacht", lage: .neutral)
        }
        let m = Int(minuten.rounded())
        let mitte = "\(m / 60):\(String(format: "%02d", m % 60))"
        if let stufe = nacht?.erholung {
            return Ring(anteil: min(1, minuten / bedarf), mitte: mitte, wort: SchlafDetail.erholungText(stufe),
                        lage: stufe >= 4 ? .gut : .hinweis)
        }
        let genug = minuten >= bedarf - 15
        return Ring(anteil: min(1, minuten / bedarf), mitte: mitte, wort: genug ? "genug Schlaf" : "zu kurz",
                    lage: genug ? .gut : .hinweis)
    }

    /// Essen: Kalorien gegen das Tagesziel – je nach Ziel „noch“, „übrig“ oder „drüber“.
    static func essenRing(heute: Heute?, ziele: TagesZiele) -> Ring {
        guard let heute else { return Ring(anteil: 0, mitte: "–", wort: "noch nichts", lage: .neutral) }
        let lage = ZielRechnung.kcalLage(wert: heute.kcal, ziele: ziele)
        return Ring(anteil: ZielRechnung.anteil(heute.kcal, ziel: ziele.kcal), mitte: Zahlformat.zahl(heute.kcal ?? 0),
                    wort: ZielRechnung.kcalKurz(wert: heute.kcal, ziele: ziele),
                    lage: lage == .gut ? .gut : (lage == .drueber ? .hinweis : .offen), warnt: lage == .drueber)
    }

    /// Training: was heute gemacht ist; vorher der Plan, sonst Ruhetag.
    private var trainingRing: Ring {
        let plan = stand.flatMap { $0.heuteIstAktuell() ? $0.training.planHeute : nil }
        let t = UebersichtRechnung.tagesTraining(plan: plan, eintraege: kern.speicher.eintraege,
                                                 einheiten: stand?.training.einheiten ?? [], name: kern.training.echterName)
        if !t.gemacht.isEmpty {
            let titel = t.titel.isEmpty ? "Training" : t.titel
            let wort = "\(titel) · \(t.saetzeGesamt) \(t.saetzeGesamt == 1 ? "Satz" : "Sätze")"
            if t.laeuft, !t.offen.isEmpty {
                let alle = t.gemacht.count + t.offen.count
                return Ring(anteil: Double(t.gemacht.count) / Double(alle), mitte: "\(t.gemacht.count)/\(alle)", wort: wort,
                            lage: .gut)
            }
            return Ring(anteil: 1, symbol: "checkmark", wort: wort, lage: .gut)
        }
        if let plan {
            return Ring(anteil: 0, symbol: "dumbbell", wort: "\(plan.titel.isEmpty ? "Training" : plan.titel) geplant",
                        lage: .offen)
        }
        let wochentag = Calendar.current.component(.weekday, from: Zeitgeber.jetzt)
        if kern.einstellungen.trainingstage.contains(wochentag) {
            return Ring(anteil: 0, symbol: "dumbbell", wort: "Trainingstag", lage: .offen)
        }
        // Noch keine Trainingstage festgelegt: kein „Ruhetag“ behaupten.
        if kern.einstellungen.trainingstage.isEmpty {
            return Ring(anteil: 0, symbol: "dumbbell", wort: "Kein Plan", lage: .neutral)
        }
        return Ring(anteil: 0, symbol: "moon", wort: "Ruhetag", lage: .neutral)
    }

    // MARK: Von Scotty

    /// Ab 20:30 steht hier der Abendbericht (F32): derselbe Text wie in der Mitteilung „Dein Tag“. Fehlt er, bleibt
    /// die Notiz „Von Scotty“.
    @ViewBuilder
    private var scottyKarte: some View {
        let datum = heute?.datum ?? VertragsZeit.tagText(Zeitgeber.jetzt)
        if let bericht = kern.abendberichtText(datum: datum) {
            scottyKarte(titel: ErinnerungsArt.abendbericht.titel, symbol: "moon.stars.fill", text: bericht)
        } else if let notiz = heute?.scottyNotiz?.trimmingCharacters(in: .whitespacesAndNewlines), !notiz.isEmpty {
            scottyKarte(titel: "Von Scotty", symbol: "text.bubble.fill", text: notiz)
        }
    }

    private func scottyKarte(titel: String, symbol: String, text notiz: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if !schrift.isAccessibilitySize {
                Image(systemName: symbol)
                    .font(.body)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.accentColor.opacity(0.15)))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(titel)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(notiz)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .karte()
        .accessibilityElement(children: .combine)
    }

    // MARK: Nebenwerte

    private func nebenwerte(_ heute: Heute) -> some View {
        let z = kern.tagesZiele
        let jetzt = Zeitgeber.jetzt
        let lage = EnergieLage(kern: kern, jetzt: jetzt)
        let phase = lage.tag.gemessen ? EnergieRechnung.phase(um: jetzt, tag: lage.tag) : nil
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 8)], spacing: 8) {
            KleinWert(etikett: "Eiweiß", wert: "\(Zahlformat.zahl(heute.eiweissG ?? 0)) g",
                      anteil: ZielRechnung.anteil(heute.eiweissG, ziel: z.eiweissG)) {
                navigation.uebersichtBereich = .essen
            }
            KleinWert(etikett: "Wasser", wert: "\(UebersichtRechnung.liter(heute.trinkenMl)) l",
                      anteil: ZielRechnung.anteil(heute.trinkenMl, ziel: z.trinkenMl)) {
                navigation.uebersichtBereich = .essen
            }
            KleinWert(etikett: "Koffein", wert: "\(Zahlformat.zahl(heute.koffeinMg ?? 0)) mg",
                      anteil: ZielRechnung.anteil(heute.koffeinMg, ziel: z.koffeinMgMax)) {
                navigation.uebersichtBereich = .essen
            }
            if let phase {
                KleinWert(etikett: "Energie", wert: phase.name, unterzeile: "bis \(Formate.uhrzeit(phase.bis))") {
                    navigation.uebersichtBereich = .koerper
                    zustand.koerperPfad = [.energie]
                }
            } else {
                let w = GesundheitsRechnung.heutigeWerte(stand: stand, gesundheit: kern.gesundheit.tage, ziele: kern.tagesZiele)
                let schritte = GesundheitsRechnung.heutigeSchritte(w, band: kern.band.heute)
                KleinWert(etikett: "Schritte", wert: schritte.map { Zahlformat.zahl($0) } ?? "–",
                          anteil: ZielRechnung.anteil(schritte, ziel: z.schritteZiel)) {
                    navigation.uebersichtBereich = .koerper
                }
            }
        }
    }

    // MARK: Noch keine Zahlen für heute

    private var statusKarte: some View {
        let text: String
        if let stand {
            text = "Die letzte Auswertung ist von \(stand.erzeugt.map(Formate.imSatz) ?? "einem früheren Tag")."
        } else {
            switch kern.standLeser.zustand {
            case .fehler: text = "Die Auswertung ist gerade nicht lesbar. Scotty rechnet sie beim nächsten Mal neu."
            default: text = "Fotografiere, was du isst und trinkst. Scotty rechnet sofort auf deinem iPhone."
            }
        }
        return KartenHinweis(symbol: "clock", text: text)
            .kartenInhalt()
    }

    // MARK: Heute bisher

    /// Mahlzeiten, Getränke und Übungen des Tages in einer Liste, neueste zuerst.
    private var posten: [Posten] {
        var liste: [Posten] = []
        if let heute { liste += Self.essenUndTrinken(heute) }
        let tagVon = kern.tagesZuordnung()
        let heuteTag = tagVon(Zeitgeber.jetzt)
        liste += kern.speicher.eintraege.compactMap { e in
            guard !e.geloescht, tagVon(e.aufgenommen) == heuteTag, let t = e.training, !t.saetze.isEmpty else { return nil }
            return Posten(zeit: e.aufgenommen, titel: kern.training.uebungsTitel(t), details: Formate.saetze(t.saetze), eintragId: e.id)
        }
        return liste.sorted { ($0.zeit ?? .distantPast) > ($1.zeit ?? .distantPast) }
    }

    /// Mahlzeiten und Getränke als eine Liste. Eine Trinkmahlzeit (z. B. yfood) führt die Auswertung zweimal: als
    /// Mahlzeit mit Kalorien und als Getränk mit Menge und Koffein. Gehören beide zum selben Eintrag, wird daraus
    /// EINE Zeile mit allen Angaben.
    static func essenUndTrinken(_ heute: Heute) -> [Posten] {
        var verbraucht: Set<Int> = []
        var liste: [Posten] = heute.mahlzeiten.map { m in
            var teile = [m.kcal.map { "\(Zahlformat.zahl($0)) kcal" }, m.eiweissG.map { "\(Zahlformat.zahl($0)) g Eiweiß" }].compactMap { $0 }
            if let id = m.eintragId,
               let i = heute.getraenke.indices.first(where: { !verbraucht.contains($0) && heute.getraenke[$0].eintragId == id }) {
                verbraucht.insert(i)
                let g = heute.getraenke[i]
                if let ml = g.mengeMl, ml > 0 { teile.append("\(Zahlformat.zahl(ml)) ml") }
                if let mg = g.koffeinMg, mg > 0 { teile.append("\(Zahlformat.zahl(mg)) mg Koffein") }
            }
            return Posten(zeit: m.zeit, titel: m.titel, details: teile.joined(separator: " · "), eintragId: m.eintragId,
                          kcal: m.kcal)
        }
        liste += heute.getraenke.enumerated().filter { !verbraucht.contains($0.offset) }.map { _, g in
            Posten(zeit: g.zeit, titel: g.titel,
                   details: [g.mengeMl.map { "\(Zahlformat.zahl($0)) ml" },
                             g.koffeinMg.flatMap { $0 > 0 ? "\(Zahlformat.zahl($0)) mg Koffein" : nil },
                             g.kcal.flatMap { $0 > 0 ? "\(Zahlformat.zahl($0)) kcal" : nil }]
                       .compactMap { $0 }.joined(separator: " · "),
                   eintragId: g.eintragId, kcal: g.kcal)
        }
        return liste
    }

    @ViewBuilder
    private var bisher: some View {
        let alle = posten
        let tagVon = kern.tagesZuordnung()
        let heuteTag = tagVon(Zeitgeber.jetzt)
        let heutige = kern.speicher.eintraege.filter { !$0.geloescht && tagVon($0.aufgenommen) == heuteTag }.count
        HStack(alignment: .firstTextBaseline) {
            Text("Heute bisher")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button(heutige > 0 ? "Alle \(heutige)" : "Alle Einträge") { zustand.heutePfad.append(.eintraege) }
                .font(.footnote.weight(.semibold))
                .frame(minHeight: 44)
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
        .padding(.bottom, -8)
        if alle.isEmpty {
            KartenHinweis(symbol: "camera", text: "Noch nichts ausgewertet. Der Kamera-Knopf unten rechts nimmt Essen, Getränke und Geräte auf.")
                .kartenInhalt()
        } else {
            MahlzeitenListe(bloecke: Array(mahlzeiten(alle).prefix(5)), oeffnen: oeffnen)
        }
    }

    /// Zeilen als Mahlzeiten bündeln: Teile desselben Fotos und Fotos kurz hintereinander gehören zusammen.
    private func mahlzeiten(_ alle: [Posten]) -> [MahlzeitBlock] {
        MahlzeitGruppen.bilden(Self.teile(alle, kern: kern))
    }

    static func teile(_ alle: [Posten], kern: ScottyKern) -> [MahlzeitTeil] {
        alle.enumerated().map { i, p in
            let training = p.eintragId.flatMap { kern.speicher.eintrag($0)?.training.map { !$0.saetze.isEmpty } } ?? false
            // Getränke tragen ihre Menge in den Details („250 ml · 106 kcal“); in den Titel wie beim Essen.
            var titel = p.titel
            if !titel.hasSuffix(")"), let ml = p.details.components(separatedBy: " · ").first, ml.hasSuffix(" ml") {
                titel += " (\(ml))"
            }
            return MahlzeitTeil(id: "\(i)-\(p.eintragId ?? "")-\(p.titel)", zeit: p.zeit, titel: titel, details: p.details,
                                eintragId: p.eintragId, istTraining: training,
                                unsicher: !training && kern.teilUnsicher(eintragId: p.eintragId, titel: p.titel), kcal: p.kcal,
                                restZu: p.eintragId.flatMap { kern.speicher.eintrag($0)?.restZu })
        }
    }

    private func oeffnen(_ id: String) {
        guard kern.speicher.eintrag(id) != nil else { return }
        zustand.heutePfad.append(.eintrag(id))
    }

    // MARK: Fußzeile

    private var fusszeile: some View {
        let wartend = EintragsStatus.wartend(kern.speicher.eintraege, status: kern.status(fuer:))
        var teile: [String] = []
        if let erzeugt = stand?.erzeugt {
            teile.append("Ausgewertet um \(Formate.uhrzeit(erzeugt))"
                         + (Calendar.current.istHeute(erzeugt) ? "" : " (\(Formate.tagKurz(erzeugt)))"))
        }
        if !kern.speicher.eintraege.isEmpty { teile.append(UebersichtRechnung.wartendText(wartend)) }
        return Text(teile.joined(separator: " · "))
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }
}

/// Kleiner Nebenwert auf „Heute“: Etikett, Wert, dünner Balken oder eine Unterzeile.
struct KleinWert: View {
    let etikett: String
    let wert: String
    var anteil: Double?
    var unterzeile: String?
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            VStack(alignment: .leading, spacing: 3) {
                Text(etikett)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(wert)
                    .font(.system(.callout, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                if let unterzeile {
                    Text(unterzeile)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let anteil {
                    ZielBalken(anteil: anteil, hoehe: 5)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(KachelKnopfStil())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(etikett)
        .accessibilityValue([wert, unterzeile].compactMap { $0 }.joined(separator: ", "))
    }
}

/// Zeile einer Mahlzeit oder eines Getränks.
struct Posten: Hashable {
    var zeit: Date?
    var titel: String
    var details: String
    var eintragId: String?
    var kcal: Double? = nil
}

/// Liste von Mahlzeiten/Getränken in einer Karte. Posten mit Foto sind antippbar.
struct PostenListe: View {
    let posten: [Posten]
    let oeffnen: (String) -> Void
    @Environment(ScottyKern.self) private var kern

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(posten.enumerated()), id: \.offset) { i, p in
                if i > 0 { Divider().padding(.leading, 16 + 52) }
                if let id = p.eintragId, kern.speicher.eintrag(id) != nil {
                    Button { oeffnen(id) } label: { zeile(p, mitFoto: id) }
                        .buttonStyle(ZeilenKnopfStil())
                } else {
                    zeile(p, mitFoto: nil)
                }
            }
        }
        .karte()
    }

    private func zeile(_ p: Posten, mitFoto id: String?) -> some View {
        HStack(spacing: 12) {
            Text(p.zeit.map(Formate.uhrzeit) ?? "–")
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.titel)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if !p.details.isEmpty {
                    Text(p.details)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if let id {
                EintragsMiniaturNachId(id: id, kante: 40, eckenradius: 6)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Knopfstil für ganze Zeilen: beim Drücken leicht hinterlegt (sofort sichtbare Rückmeldung).
struct ZeilenKnopfStil: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color(.systemFill) : Color.clear)
    }
}
