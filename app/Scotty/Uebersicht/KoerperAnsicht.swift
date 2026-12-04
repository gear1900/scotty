import SwiftUI

/// Bereich „Körper“: Wie geht es meinem Körper? Schlaf und Erholung, Energie, Puls, Muskeln, Gewicht und Schritte –
/// je eine Kachel mit Zahl, Wort und kleiner Grafik. Ein Tipp öffnet die Detailseite. Oben der Schalter zum Verlauf.
struct KoerperAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(UebersichtZustand.self) private var zustand

    var body: some View {
        @Bindable var zustand = zustand
        VStack(spacing: 0) {
            BereichSchalter(verlauf: $zustand.koerperVerlauf)
            if zustand.koerperVerlauf {
                VerlaufAnsicht(teil: .koerper, eingebettet: true)
            } else {
                heute
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Körper")
        .uebersichtLeiste()
    }

    private var heute: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                schlaf
                if Funktionen.wecker { WeckerZeile { oeffne(.wecker) } }
                WerteReihe(abstand: 12) {
                    energie
                    puls
                }
                .fixedSize(horizontal: false, vertical: true)
                muskeln
                StatusbildZeile { oeffne(.statusbilder) }
                LaborKurzZeile { oeffne(.labor) }
                WerteReihe(abstand: 12) {
                    gewicht
                    schritte
                }
                .fixedSize(horizontal: false, vertical: true)
                erkenntnisse
                DemoUntenMarke()
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .demoAnker()
        .refreshable {
            await kern.aktivGeworden()
            await kern.band.abgleichen(erzwingen: true)
        }
    }

    private func oeffne(_ ziel: UebersichtZustand.Ziel) { zustand.koerperPfad.append(ziel) }

    // MARK: Schlaf

    @ViewBuilder
    private var schlaf: some View {
        let b = kern.band
        if !b.gekoppelt {
            // Ohne Band: Hat eine Uhr (Apple Watch, Amazfit über Zepp …) die Nacht nach Apple Health geschrieben,
            // steht sie hier wie vom Band; sonst der Hinweis aufs Band.
            if let n = kern.letzteNacht {
                schlafKarte(n)
            } else {
                BandKoppelnHinweis()
            }
            // Schritte, Schlaf und Ruhepuls aus Apple Health wie bisher.
            BewegungAbschnitt()
        } else if let n = b.letzteNacht {
            if let hinweis = b.hinweis ?? PulsZeilen.unterzeile(b) {
                KartenHinweis(symbol: "exclamationmark.triangle", text: hinweis)
                    .kartenInhalt()
            }
            schlafKarte(n)
        } else {
            KartenHinweis(symbol: "moon.zzz",
                          text: b.schlafLaeuft ? "Das Band zeichnet noch Schlaf auf. Die Nacht kommt, sobald du wach bist."
                                               : "Noch keine Nacht vom Band. Trag es nachts, dann steht hier dein Schlaf.")
                .kartenInhalt()
        }
    }

    /// Karte der letzten Nacht (Band oder Uhr über Apple Health); ein Tipp öffnet die Schlafseite.
    @ViewBuilder
    private func schlafKarte(_ n: BandTag) -> some View {
        let b = kern.band
        let bedarf = Double(kern.einstellungen.schlafbedarfMinuten)
        let naechte = kern.schlafTage.suffix(14).compactMap { $0.schlafMin.map(Double.init) }
        let schuld = kern.schlafschuld()
        Button { oeffne(.schlaf) } label: {
            VStack(alignment: .leading, spacing: 12) {
                KachelEtikett(text: "Schlaf · \(n.tag.map { Formate.tagKurz($0) } ?? "letzte Nacht")", chevron: true)
                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(n.schlafMin.map { UebersichtRechnung.dauerText(minuten: Double($0)) } ?? "–")
                            .font(.system(.largeTitle, design: .rounded).weight(.bold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        if let stufe = n.erholung {
                            Text(SchlafDetail.erholungText(stufe))
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(stufe >= 4 ? Color.accentColor : Color.scottyHinweis)
                        }
                        AufwachMarke(nacht: n)
                            .padding(.top, 4)
                    }
                    Spacer(minLength: 8)
                    if naechte.count >= 2 {
                        MiniSaeulen(werte: naechte, linie: bedarf, hoehe: 52)
                            .frame(width: 120)
                    }
                }
                Divider()
                WerteReihe {
                    if schuld.belastbar {
                        wert("Schlafschuld", UebersichtRechnung.dauerText(minuten: Double(schuld.minuten)))
                    }
                    if let h = n.hrvMs { wert("HRV", "\(h) ms") }
                    if let p = n.pulsNacht { wert("Nachtpuls", "\(p)") }
                }
                // Nur, wenn die Nacht deutlich vom eigenen Normalwert abweicht (wie früher auf „Heute“).
                if b.gekoppelt, let haut = NachtKarte.hautHinweis(b, n) {
                    Label(haut, systemImage: "thermometer.medium")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.scottyHinweis)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(KachelKnopfStil())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Öffnet Schlaf, Erholung und Schlafschuld")
    }

    private func wert(_ etikett: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(etikett)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.system(.callout, design: .rounded).weight(.bold))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Energie und Puls

    @ViewBuilder
    private var energie: some View {
        let jetzt = Zeitgeber.jetzt
        let lage = EnergieLage(kern: kern, jetzt: jetzt)
        if lage.tag.gemessen, let p = EnergieRechnung.phase(um: jetzt, tag: lage.tag) {
            Kachel(etikett: "Energie", wert: p.name, wort: "bis etwa \(Formate.uhrzeit(p.bis))", aktion: { oeffne(.energie) })
        } else if !lage.dosen.isEmpty {
            Kachel(etikett: "Koffein im Körper", wert: Zahlformat.zahl(lage.koffein(jetzt)), einheit: "mg",
                   wort: EnergieDetail.tassenText(lage, jetzt: jetzt, kurz: true), aktion: { oeffne(.energie) })
        } else {
            Kachel(etikett: "Energie", wert: "–", wort: "braucht eine Nacht vom Band", aktion: { oeffne(.energie) })
        }
    }

    @ViewBuilder
    private var puls: some View {
        let b = kern.band
        if b.gekoppelt {
            TimelineView(.periodic(from: .now, by: 5)) { takt in
                let p = b.zustand == .verbunden ? b.puls(jetzt: Zeitgeber.von(takt.date)) : nil
                let kurve = b.verlauf.suffix(90).compactMap { $0.puls.map(Double.init) }
                Kachel(etikett: "Puls jetzt", wert: p.map(String.init) ?? "–",
                       wort: PulsZeilen.zeile(b, puls: p), aktion: { oeffne(.puls) }) {
                    if kurve.count >= 2 { MiniLinie(werte: kurve) }
                }
            }
        } else {
            let w = GesundheitsRechnung.heutigeWerte(stand: kern.standLeser.stand, gesundheit: kern.gesundheit.tage,
                                                     ziele: kern.tagesZiele)
            Kachel(etikett: "Ruhepuls", wert: w.ruhepuls.map { Zahlformat.zahl($0) } ?? "–", wort: "aus Apple Health")
        }
    }

    // MARK: Muskeln

    @ViewBuilder
    private var muskeln: some View {
        let staende = MuskelLage.staende(kern)
        if staende.contains(where: { $0.zuletzt != nil }) {
            let frisch = staende.filter { $0.zustand == .frisch }.count
            let erholt = staende.filter { $0.zustand == .erholtSich }.count
            Button { oeffne(.muskeln) } label: {
                HStack(alignment: .center, spacing: 14) {
                    MuskelFigur(staende: staende)
                        .frame(width: 170, height: 170)
                    VStack(alignment: .leading, spacing: 4) {
                        KachelEtikett(text: "Muskeln", chevron: true)
                        Text(frisch + erholt == 0 ? "Alles bereit" : "\(staende.count - frisch - erholt) bereit")
                            .font(.system(.title2, design: .rounded).weight(.bold))
                        if frisch > 0 {
                            Text("\(frisch) frisch trainiert")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(MuskelStand.Zustand.frisch.farbe)
                        }
                        if erholt > 0 {
                            Text("\(erholt) \(erholt == 1 ? "erholt sich" : "erholen sich")")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(MuskelStand.Zustand.erholtSich.farbe)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(KachelKnopfStil())
            .accessibilityHint("Öffnet die Muskeln im Einzelnen")
        }
    }

    // MARK: Gewicht und Schritte

    @ViewBuilder
    private var gewicht: some View {
        let messungen = kern.gewichtVerlauf
        if let letzte = messungen.last, let kg = letzte.kg {
            let fenster = messungen.suffix(14)
            let erste = fenster.first
            let aenderung = erste.flatMap { e in e.kg.map { kg - $0 } }
            Kachel(etikett: "Gewicht", wert: Zahlformat.fest(kg), einheit: "kg",
                   wort: Self.aenderungText(aenderung, seit: erste?.tag, anzahl: fenster.count),
                   aktion: { zustand.koerperVerlauf = true }) {
                if fenster.count >= 2 { MiniLinie(werte: fenster.compactMap(\.kg)) }
            }
        } else {
            Kachel(etikett: "Gewicht", wert: "–", wort: kern.waage.gekoppelt ? "Steig auf die Waage" : "Foto der Waage reicht")
        }
    }

    static func aenderungText(_ aenderung: Double?, seit: Date?, anzahl: Int) -> String? {
        guard anzahl >= 2, let aenderung, let seit else { return nil }
        let zeichen = aenderung > 0.04 ? "+" : (aenderung < -0.04 ? "−" : "±")
        return "\(zeichen)\(Zahlformat.fest(abs(aenderung))) kg seit \(Formate.tagMonat(seit))"
    }

    @ViewBuilder
    private var schritte: some View {
        let stand = kern.standLeser.stand
        let w = GesundheitsRechnung.heutigeWerte(stand: stand, gesundheit: kern.gesundheit.tage, ziele: kern.tagesZiele)
        let heute = GesundheitsRechnung.heutigeSchritte(w, band: kern.band.heute)
        let ziel = kern.tagesZiele.schritteZiel
        let tage = GesundheitsRechnung.schritteJeTag(stand: stand, gesundheit: kern.gesundheit.tage).suffix(7).compactMap(\.schritte)
        if heute != nil || !tage.isEmpty {
            Kachel(etikett: "Schritte", wert: heute.map { Zahlformat.zahl($0) } ?? "–",
                   wort: "Ziel \(Zahlformat.zahl(ziel))", aktion: { zustand.koerperVerlauf = true }) {
                if tage.count >= 2 { MiniSaeulen(werte: tage, linie: ziel, hoehe: 40) }
            }
        } else if kern.gesundheit.zustand == .nichtVerbunden {
            GesundheitVerbindenHinweis()
        } else {
            Kachel(etikett: "Schritte", wert: "–", wort: "noch keine Werte")
        }
    }

    // MARK: Erkenntnisse

    @ViewBuilder
    private var erkenntnisse: some View {
        let alle = AnalysenLage.alle(kern)
        // Alles außer dem Verbrauch (der steht bei „Essen“). Die Satzpausen stehen vorerst auch hier, bis „Training“ umgebaut ist.
        ForEach(alle.filter { $0.id != "verbrauch" }) { a in
            ErkenntnisKarte(analyse: a) { oeffne(.analysen) }
        }
    }
}
