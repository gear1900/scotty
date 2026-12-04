import SwiftUI

/// Bereich „Essen“: Kalorien gegen das eigene Ziel (je nach Ziel „noch“, „übrig“ oder „drüber“), Eiweiß,
/// Kohlenhydrate, Fett, Wasser, Koffein, Supplements und alles, was heute gegessen und getrunken wurde.
struct EssenAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @Environment(UebersichtZustand.self) private var zustand
    @Environment(\.dynamicTypeSize) private var schrift

    private var stand: Stand? { kern.standLeser.stand }
    private var heute: Heute? { stand.flatMap { $0.heuteIstAktuell() ? $0.heute : nil } }

    var body: some View {
        @Bindable var zustand = zustand
        VStack(spacing: 0) {
            BereichSchalter(verlauf: $zustand.essenVerlauf)
            if zustand.essenVerlauf {
                VerlaufAnsicht(teil: .essen, eingebettet: true)
            } else {
                tag
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Essen")
        .uebersichtLeiste()
    }

    private var tag: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                let z = kern.tagesZiele
                if let heute {
                    kalorien(heute, z)
                    WerteReihe(abstand: 12) {
                        Kachel(etikett: "Wasser", wert: UebersichtRechnung.liter(heute.trinkenMl), einheit: "l",
                               wort: z.trinkenMl.map { "von \(UebersichtRechnung.liter($0)) l" }) {
                            ZielBalken(anteil: ZielRechnung.anteil(heute.trinkenMl, ziel: z.trinkenMl), hoehe: 6)
                        }
                        Kachel(etikett: "Koffein", wert: Zahlformat.zahl(heute.koffeinMg ?? 0), einheit: "mg",
                               wort: [z.koffeinMgMax.map { "höchstens \(Zahlformat.zahl($0))" },
                                      heute.letztesKoffein.map { "zuletzt \(Formate.uhrzeit($0))" }]
                                   .compactMap { $0 }.joined(separator: " · "),
                               aktion: {
                                   navigation.uebersichtBereich = .koerper
                                   zustand.koerperPfad = [.energie]
                               }) {
                            ZielBalken(anteil: ZielRechnung.anteil(heute.koffeinMg, ziel: z.koffeinMgMax), hoehe: 6)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    let genommen = kern.supplementeHeute()
                    if !genommen.isEmpty { supplements(genommen) }
                    gegessen(heute)
                } else {
                    KartenHinweis(symbol: "fork.knife",
                                  text: stand == nil
                                    ? "Fotografiere, was du isst und trinkst. Scotty rechnet sofort auf deinem iPhone."
                                    : "Für heute ist noch nichts ausgewertet. Fotografiere, was du isst und trinkst.")
                        .kartenInhalt()
                }
                if let verbrauch = AnalysenLage.alle(kern).first(where: { $0.id == "verbrauch" }) {
                    ErkenntnisKarte(analyse: verbrauch) { zustand.essenPfad.append(.analysen) }
                }
                RechnungsZeile("So kommen deine Tageswerte zustande", abschnitte: Self.erklaerung(z, profil: kern.einstellungen.profil))
                DemoUntenMarke()
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .demoAnker()
        .refreshable { await kern.aktivGeworden() }
    }

    // MARK: Kalorien

    private func kalorien(_ heute: Heute, _ z: TagesZiele) -> some View {
        let lage = ZielRechnung.kcalLage(wert: heute.kcal, ziele: z)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Kalorien")
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Zahlformat.zahl(heute.kcal ?? 0))
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("kcal")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if !schrift.isAccessibilitySize, let zeile = ZielRechnung.kcalZielZeile(z) {
                    Text(zeile)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            // Große Schrift: Ziel unter die Zahl, sonst bricht die Zahl mitten im Wert um.
            if schrift.isAccessibilitySize, let zeile = ZielRechnung.kcalZielZeile(z) {
                Text(zeile).font(.subheadline).foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.systemFill))
                    Capsule()
                        .fill(lage == .drueber ? Color.scottyHinweis : Color.accentColor)
                        .frame(width: max(8, geo.size.width * ZielRechnung.anteil(heute.kcal, ziel: z.kcal)))
                        .opacity((heute.kcal ?? 0) > 0 ? 1 : 0)
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
            Text(ZielRechnung.kcalKurz(wert: heute.kcal, ziele: z))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(lage == .gut ? Color.accentColor : (lage == .drueber ? Color.scottyHinweis : Color.secondary))
            Divider()
            WerteReihe {
                naehrwert("Eiweiß", heute.eiweissG, ziel: z.eiweissG)
                naehrwert("Kohlenhydrate", heute.kohlenhydrateG, ziel: nil)
                naehrwert("Fett", heute.fettG, ziel: nil)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .karte()
        .accessibilityElement(children: .combine)
    }

    private func naehrwert(_ titel: String, _ wert: Double?, ziel: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titel)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(wert.map { "\(Zahlformat.zahl($0)) g" } ?? "–")
                .font(.system(.callout, design: .rounded).weight(.bold))
                .monospacedDigit()
            if let ziel, ziel > 0 {
                let erreicht = (wert ?? 0) >= ziel - 10
                Text(erreicht ? "Ziel \(Zahlformat.zahl(ziel)) erreicht" : "von \(Zahlformat.zahl(ziel)) g")
                    .font(.caption2.weight(erreicht ? .semibold : .regular))
                    .foregroundStyle(erreicht ? Color.accentColor : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Supplements

    private func supplements(_ liste: [SupplementStatus]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(liste.enumerated()), id: \.offset) { i, s in
                if i > 0 { Divider().padding(.leading, 52) }
                // Offene, eigene Supplements lassen sich hier abhaken (ein Tipp = Eintrag „Kreatin 5 g“).
                let abhakbar = !s.genommen && kern.erinnerungsSupplements.contains { $0.name == s.name }
                // Ausgesetzt (F16, gilt für alle Supplements): kein offener Punkt; abhaken geht trotzdem.
                let ausgesetzt = !s.genommen && kern.supplementeHeuteAusgesetzt()
                Button {
                    kern.supplementAbhaken(s.name)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: s.genommen ? "checkmark.circle.fill" : (ausgesetzt ? "pause.circle" : "circle"))
                            .font(.title3)
                            .foregroundStyle(s.genommen ? Color.accentColor : Color(.tertiaryLabel))
                            .frame(width: 28)
                        // Große Schrift: Zustand unter den Namen, sonst brechen beide mitten im Wort um.
                        let layout = schrift.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                                                 : AnyLayout(HStackLayout(spacing: 8))
                        layout {
                            Text(s.name)
                                .font(.body)
                                .foregroundStyle(.primary)
                            if !schrift.isAccessibilitySize { Spacer(minLength: 8) }
                            Text(s.genommen ? "genommen" : (ausgesetzt ? "ausgesetzt" : (abhakbar ? "abhaken" : "noch offen")))
                                .font(.subheadline)
                                .foregroundStyle(abhakbar && !ausgesetzt ? Color.accentColor : Color.secondary)
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!abhakbar)
                .accessibilityElement(children: .combine)
                .accessibilityHint(abhakbar ? "Trägt \(s.name) für heute als genommen ein" : "")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .karte()
    }

    // MARK: Gegessen und getrunken

    @ViewBuilder
    private func gegessen(_ heute: Heute) -> some View {
        // Eine Trinkmahlzeit steht in der Auswertung als Mahlzeit und als Getränk – hier als eine Zeile.
        let posten = HeuteAnsicht.essenUndTrinken(heute).sorted { ($0.zeit ?? .distantPast) < ($1.zeit ?? .distantPast) }
        HStack(alignment: .firstTextBaseline) {
            Text("Gegessen und getrunken")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if !posten.isEmpty {
                Text("\(posten.count)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 10)
        if posten.isEmpty {
            KartenHinweis(symbol: "fork.knife", text: "Heute ist noch nichts ausgewertet. Fotografiere dein Essen, bevor du anfängst.")
                .kartenInhalt()
        } else {
            PostenListe(posten: posten) { id in
                guard kern.speicher.eintrag(id) != nil else { return }
                zustand.essenPfad.append(.eintrag(id))
            }
        }
    }

    // MARK: So rechnet Scotty

    /// Woher die Tageswerte kommen – steht im Blatt, nicht auf der Seite.
    static func erklaerung(_ z: TagesZiele, profil: Profil) -> [RechnungsAbschnitt] {
        guard z.herkunft == .profil, let ziel = profil.hauptziel else {
            return [RechnungsAbschnitt(
                titel: "Tageswerte",
                text: "Deine Tageswerte sind gerade Standardwerte. Wählst du unter „Ich“ ein Ziel, rechnet Scotty sie aus Gewicht, Größe, Alter und Trainingstagen selbst aus und passt sie an, sobald dein Verbrauch gemessen ist.")]
        }
        var liste: [RechnungsAbschnitt] = []
        let verbrauch = z.verbrauchKcal.map { Zahlformat.zahl($0) } ?? "–"
        liste.append(RechnungsAbschnitt(
            titel: "Verbrauch",
            text: z.verbrauchGemessen
                ? "Rund \(verbrauch) kcal am Tag, gemessen aus dem, was du gegessen hast, und deinem Gewichtsverlauf."
                : "Rund \(verbrauch) kcal am Tag, geschätzt aus Gewicht, Größe, Alter und Trainingstagen (Formel nach Mifflin-St Jeor). Sobald du an 14 Tagen gewogen bist, ersetzt Scotty die Schätzung durch deinen gemessenen Verbrauch.",
            marke: z.verbrauchGemessen ? nil : "geschätzt"))
        let kcal = z.kcal.map { Zahlformat.zahl($0) } ?? "–"
        switch ziel {
        case .aufbauen:
            liste.append(RechnungsAbschnitt(titel: "Kalorien", text: "Ziel \(kcal) kcal: dein Verbrauch plus ein kleiner Überschuss. Das reicht für rund ein Viertelkilo mehr je Woche (bei „sanft“ die Hälfte)."))
        case .abnehmen:
            liste.append(RechnungsAbschnitt(titel: "Kalorien", text: z.untergrenzeGreift
                ? "Limit \(kcal) kcal. Rechnerisch läge es tiefer, aber Scotty geht nie unter deinen Grundumsatz. Weniger zu essen macht müde und kostet Muskeln."
                : "Limit \(kcal) kcal: dein Verbrauch minus ein mäßiges Defizit, höchstens ein Viertel des Verbrauchs. Das entspricht rund einem halben Kilo weniger je Woche (bei „sanft“ die Hälfte). Scotty geht nie unter deinen Grundumsatz."))
        case .halten:
            liste.append(RechnungsAbschnitt(titel: "Kalorien", text: "Ziel um \(kcal) kcal: dein Verbrauch. Alles im Abstand von 150 kcal zählt als getroffen."))
        }
        liste.append(RechnungsAbschnitt(
            titel: "Eiweiß, Wasser, Koffein",
            text: "Eiweiß je Kilo Körpergewicht: 1,8 g beim Aufbauen, 2,0 g beim Abnehmen (hält Muskeln), 1,6 g beim Halten. Wasser 35 ml je Kilo. Koffein höchstens 5,7 mg je Kilo und nie über 400 mg. Das sind Faustwerte, keine ärztliche Empfehlung."))
        if profil.eigeneWerte != nil {
            liste.append(RechnungsAbschnitt(titel: "Eigene Werte", text: "Werte, die du unter „Ich“ von Hand gesetzt hast, gehen vor."))
        }
        return liste
    }
}
