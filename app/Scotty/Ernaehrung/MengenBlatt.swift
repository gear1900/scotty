import SwiftUI

/// Mengen-Blatt: zeigt die erkannten Posten als Vorschlag, der Nutzer stellt Mengen ein (Regler oder Schnellwahl),
/// löscht oder ergänzt Posten. Nährwerte rechnen live mit. „Passt“ liefert die bestätigte Auswertung
/// (`mengeBestaetigt = true`); die Quelle der Nährwerte bleibt, nur die Menge kommt vom Nutzer.
/// Verdrahtung (Sheet öffnen, Ergebnis speichern) macht die Hauptsitzung.
public struct MengenBlatt: View {
    let auswertung: GeraetAuswertung
    let tabelle: NaehrwertTabelle
    let produkte: Produktliste
    let fertig: (GeraetAuswertung) -> Void
    var fotoURL: URL?

    @Environment(\.dismiss) private var schliessen
    @State private var posten: [GeraetPosten]
    @State private var basis: [String: Naehrwerte100]
    @State private var rueckfrageErledigt = false
    @State private var suchtOffen = false

    public init(auswertung: GeraetAuswertung, tabelle: NaehrwertTabelle = .standard, produkte: Produktliste,
                fotoURL: URL? = nil, fertig: @escaping (GeraetAuswertung) -> Void) {
        self.fotoURL = fotoURL
        self.auswertung = auswertung
        self.tabelle = tabelle
        self.produkte = produkte
        self.fertig = fertig
        _posten = State(initialValue: auswertung.posten)
        _basis = State(initialValue: MengenRechnung.basis(auswertung.posten, tabelle: tabelle, produkte: produkte))
    }

    public var body: some View {
        NavigationStack {
            List {
                if let fotoURL {
                    Section {
                        GrossesFoto(url: fotoURL, hoehe: 180)
                            .listRowInsets(EdgeInsets())
                            .accessibilityLabel("Foto")
                    }
                }
                Section {
                    SummenKopf(summe: MengenRechnung.summe(posten))
                } footer: {
                    Text(auswertung.beschreibung)
                }

                if !rueckfrageErledigt, let r = EssensRueckfrage.fuer(posten, tabelle: tabelle) {
                    Section(r.frage) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(r.zusaetze) { z in
                                    Button("+ \(z.titel)") { zusatz(z) }
                                        .buttonStyle(.bordered)
                                }
                                Button("Nichts dazu") { withAnimation { rueckfrageErledigt = true } }
                                    .buttonStyle(.bordered)
                                    .tint(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section {
                    ForEach($posten) { $p in
                        PostenZeile(posten: $p, werte: basis[p.id],
                                    portionen: EssensPosten.portionen(fuer: p, tabelle: tabelle, produkte: produkte),
                                    ersetzen: { suchtOffen = true })
                    }
                    .onDelete { posten.remove(atOffsets: $0) }

                    Button {
                        suchtOffen = true
                    } label: {
                        Label("Hinzufügen", systemImage: "plus")
                    }
                } header: {
                    Text("Was und wie viel")
                } footer: {
                    Text(quellenText)
                }
            }
            .navigationTitle("Menge prüfen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { schliessen() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Passt") {
                        fertig(MengenRechnung.bestaetigt(auswertung, posten: posten))
                        schliessen()
                    }
                    .fontWeight(.semibold)
                    .disabled(posten.isEmpty)
                }
            }
            .sheet(isPresented: $suchtOffen) {
                LebensmittelSuche(tabelle: tabelle, produkte: produkte) { neu in
                    hinzufuegen(neu)
                }
            }
        }
    }

    private var quellenText: String {
        let q = Set(posten.map(\.quelle))
        var teile: [String] = []
        if q.contains(.strichcode) || q.contains(.produktliste) || q.contains(.etikett) {
            teile.append("Werte vom Produkt (Etikett, Produktliste oder Open Food Facts)")
        }
        if q.contains(.tabelle) { teile.append("Durchschnittswerte aus der Nährwerttabelle (USDA)") }
        if q.contains(.schaetzung) { teile.append("Grob geschätzt – bitte ersetzen") }
        return (teile + ["Scotty schlägt vor, du bestätigst. Kein Messwert."]).joined(separator: ". ")
    }

    private func zusatz(_ z: EssensZusatz) {
        guard let e = tabelle.eintrag(z.lebensmittelId) else { return }
        hinzufuegen(EssensPosten.aus(lebensmittel: e, menge: z.menge))
        withAnimation { rueckfrageErledigt = true }
    }

    private func hinzufuegen(_ p: GeraetPosten) {
        // Ein „Unbekannt“ ohne Werte wird durch den ersten echten Posten ersetzt.
        posten.removeAll { $0.kcal == nil && $0.name == "Unbekannt" }
        if let w = EssensPosten.werte(fuer: p, tabelle: tabelle, produkte: produkte) { basis[p.id] = w }
        withAnimation { posten.append(p) }
    }
}

/// Summe oben: kcal groß, Makros klein.
private struct SummenKopf: View {
    let summe: (kcal: Double, eiweiss: Double, kohlenhydrate: Double, fett: Double)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(Int(summe.kcal.rounded()))")
                    .font(.largeTitle.weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("kcal").foregroundStyle(.secondary)
            }
            HStack(spacing: 16) {
                makro("Eiweiß", summe.eiweiss)
                makro("Kohlenhydrate", summe.kohlenhydrate)
                makro("Fett", summe.fett)
            }
            .font(.subheadline)
        }
        .accessibilityElement(children: .combine)
        .animation(.default, value: summe.kcal)
    }

    private func makro(_ name: String, _ wert: Double) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(Zahlformat.ganz(wert)) g").monospacedDigit()
            Text(name).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Ein Posten: Name, kcal, Menge mit Regler und Schnellwahl.
private struct PostenZeile: View {
    @Binding var posten: GeraetPosten
    let werte: Naehrwerte100?
    let portionen: [Portion]
    let ersetzen: () -> Void
    @State private var einzelMenge: Double?

    init(posten: Binding<GeraetPosten>, werte: Naehrwerte100?, portionen: [Portion], ersetzen: @escaping () -> Void) {
        _posten = posten; self.werte = werte; self.portionen = portionen; self.ersetzen = ersetzen
        _einzelMenge = State(initialValue: posten.wrappedValue.menge.flatMap { $0 > 0 ? $0 : nil })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                if posten.istUnsicher {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                        .accessibilityLabel("unsicher erkannt")
                }
                Text(posten.name).font(.headline)
                Spacer()
                if let k = posten.kcal {
                    Text("\(Zahlformat.ganz(k)) kcal").monospacedDigit().foregroundStyle(.secondary)
                }
            }
            if let w = werte, let einzel = festeGroesse {
                stueckWahl(einzel, w)
            } else if let w = werte {
                HStack {
                    Text(posten.menge.map { EssensPosten.mengeText($0, posten.einheit) } ?? "–")
                        .monospacedDigit()
                        .frame(minWidth: 64, alignment: .leading)
                    Slider(value: mengeBindung(w), in: 0...reglerMax,
                           step: MengenRechnung.reglerSchritt(einheit: posten.einheit, max: reglerMax))
                        .accessibilityLabel("Menge von \(posten.name)")
                        .accessibilityValue(posten.menge.map { EssensPosten.mengeText($0, posten.einheit) } ?? "unbekannt")
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(portionen, id: \.self) { p in
                            Button(p.wort) { setze(p.menge, w) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .tint(abs((posten.menge ?? -1) - p.menge) < 0.5 ? .accentColor : .secondary)
                        }
                    }
                }
                Text(herkunft).font(.caption).foregroundStyle(.secondary)
            } else {
                Button("Lebensmittel wählen", action: ersetzen)
                Text("Scotty konnte das nicht erkennen. Wähle aus, was es war, und stelle die Menge ein.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    /// Markenprodukte (Etikett, Strichcode, Produktliste) haben eine feste Größe: dann nur die Anzahl wählen
    /// (Entscheid 26.11.: „ein McDonald's-Burger ist was Festes“). Größe eines Stücks = Menge beim Öffnen.
    private var festeGroesse: Double? {
        guard [.etikett, .strichcode, .produktliste].contains(posten.quelle) else { return nil }
        return einzelMenge
    }

    @ViewBuilder
    private func stueckWahl(_ einzel: Double, _ w: Naehrwerte100) -> some View {
        let anzahl = (posten.menge ?? einzel) / einzel
        HStack(spacing: 8) {
            ForEach([0.5, 1, 2, 3], id: \.self) { n in
                Button(n == 0.5 ? "½" : "\(Int(n))") { setze(einzel * n, w) }
                    .buttonStyle(.bordered)
                    .tint(abs(anzahl - n) < 0.01 ? .accentColor : .secondary)
                    .accessibilityLabel(n == 0.5 ? "halbe Portion" : "\(Int(n)) Stück")
            }
            Spacer(minLength: 0)
        }
        Text("Feste Größe: \(EssensPosten.mengeText(einzel, posten.einheit)) je Stück · \(herkunft)")
            .font(.caption).foregroundStyle(.secondary)
    }

    private var reglerMax: Double {
        MengenRechnung.reglerMax(menge: posten.menge, portionen: portionen, einheit: posten.einheit)
    }

    private var herkunft: String {
        switch posten.quelle {
        case .nutzer: "Von dir angegeben"
        case .etikett: "Werte vom Etikett"
        case .strichcode: "Werte über Strichcode bzw. Open Food Facts"
        case .produktliste: "Werte aus deiner Produktliste"
        case .tabelle: "Durchschnittswerte aus der Tabelle"
        case .schaetzung: "Grob geschätzt"
        case .claude: "Von Claude geschätzt"
        }
    }

    private func mengeBindung(_ w: Naehrwerte100) -> Binding<Double> {
        Binding(get: { posten.menge ?? 0 }, set: { setze($0, w) })
    }

    private func setze(_ menge: Double, _ w: Naehrwerte100) {
        posten = MengenRechnung.mitMenge(posten, menge, werte: w)
    }
}

/// Suche in Tabelle und Produktliste zum Hinzufügen.
private struct LebensmittelSuche: View {
    let tabelle: NaehrwertTabelle
    let produkte: Produktliste
    let gewaehlt: (GeraetPosten) -> Void

    @Environment(\.dismiss) private var schliessen
    @State private var text = ""

    private var treffer: [(id: String, name: String, zeile: String, posten: () -> GeraetPosten)] {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        var aus: [(id: String, name: String, zeile: String, posten: () -> GeraetPosten)] = []
        for t in produkte.suche(text, mindestens: 0.5).prefix(6) {
            let p = t.produkt
            aus.append(("p-\(p.id)", p.anzeigeName, "\(Int(p.kcal)) kcal je 100 \(p.einheit) · Produktliste",
                        { EssensPosten.aus(produkt: p) }))
        }
        for t in tabelle.suche(text, mindestens: 0.4, hoechstens: 20) {
            let e = t.lebensmittel
            aus.append(("t-\(e.id)", e.name, "\(Int(e.kcal)) kcal je 100 \(e.einheit) · \(e.standardPortion.wort)",
                        { EssensPosten.aus(lebensmittel: e) }))
        }
        return aus
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(treffer, id: \.id) { t in
                    Button {
                        gewaehlt(t.posten())
                        schliessen()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.name).foregroundStyle(.primary)
                            Text(t.zeile).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .overlay {
                if !text.isEmpty && treffer.isEmpty {
                    ContentUnavailableView.search(text: text)
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "z. B. Reis, Apfel, yfood")
            .navigationTitle("Hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { schliessen() }
                }
            }
        }
    }
}
