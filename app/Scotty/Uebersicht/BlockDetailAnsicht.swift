import Charts
import SwiftUI

/// Eine Übung (oder ein Supersatz) so, wie sie in DIESEM Training lief: Leitzahlen, Pulskurve der Zeit, jeder Satz
/// mit dem Vergleich zum letzten Mal, Puls je Runde. Zur Übung allgemein führt nur die letzte Zeile.
struct BlockDetail: View {
    let einheitId: String
    let blockId: String
    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @Environment(UebersichtZustand.self) private var zustand
    @State private var puls: [Int]?
    @State private var pulsGeladen = false

    private var einheit: Einheit? { kern.standLeser.stand?.training.einheiten.first { $0.id == einheitId } }
    private var block: TrainingsBlock? {
        einheit.flatMap { e in Tagebuch.bloecke(e, kalender: kern.band.kalender).first { $0.id == blockId } }
    }

    private var zeit: (von: Date, bis: Date)? {
        guard let b = block, let von = b.beginn else { return nil }
        return (von, Tagebuch.blockEnde(b, von: von))
    }

    var body: some View {
        ScrollView {
            if let e = einheit, let b = block {
                VStack(alignment: .leading, spacing: 12) {
                    if let art = b.verbund { VerbundEtikett(art: art).padding(.leading, 4) }
                    leitzahlen(b)
                    pulsKarte
                    ForEach(Array(b.uebungen.enumerated()), id: \.offset) { _, u in
                        saetzeKarte(u, in: e, mitName: b.uebungen.count > 1)
                        rundenKarte(u, datum: e.datum)
                    }
                    // Weiter-Zeilen springen zurück, wenn die Seite schon im Stapel liegt (kein Kreis).
                    ForEach(Array(b.uebungen.enumerated()), id: \.offset) { _, u in
                        weiterZeile("Alles zu \(u.uebung)", "Verlauf über die Wochen, Bestwerte, Ausführung",
                                    symbol: "chart.line.uptrend.xyaxis", ziel: .uebung(u.uebung))
                    }
                    weiterZeile("Ganzes Training", e.titel?.isEmpty == false ? e.titel! : "Alle Übungen dieses Tages",
                                symbol: "list.bullet", ziel: .einheit(e.id))
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 24)
            } else {
                KartenHinweis(symbol: "questionmark.circle", text: "Diese Übung ist nicht mehr in der Auswertung.")
                    .kartenInhalt()
                    .padding(16)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(block?.titel ?? "Übung")
        .navigationSubtitle(untertitel)
        .task(id: blockId) {
            guard let zeit else { pulsGeladen = true; return }
            puls = await kern.pulsVerlauf(von: zeit.von, bis: zeit.bis)
            pulsGeladen = true
        }
    }

    /// „Montag, 23. November · 06:43 bis 06:58“
    private var untertitel: String {
        var teile: [String] = []
        if let tag = einheit?.tag { teile.append(Formate.tagLang(tag)) }
        if let zeit { teile.append("\(Formate.uhrzeit(zeit.von)) bis \(Formate.uhrzeit(zeit.bis))") }
        return teile.joined(separator: " · ")
    }

    // MARK: Leitzahlen

    private func leitzahlen(_ b: TrainingsBlock) -> some View {
        let saetze = b.uebungen.flatMap(\.saetze)
        let volumen = saetze.volumenKg
        let spitze = puls?.filter { $0 > 0 }.max()
        return HStack(alignment: .top, spacing: 8) {
            if saetze.isEmpty, let dauer = b.uebungen.first?.dauerMin {
                leitzahl("Dauer", "\(dauer)", "min")
            } else {
                leitzahl(b.verbund == nil ? "Sätze" : "Runden", "\(b.verbund == nil ? saetze.count : b.runden)", nil)
            }
            if volumen > 0 {
                leitzahl("Volumen", Zahlformat.zahl(volumen), "kg")
            } else if !saetze.isEmpty {
                leitzahl("Wiederholungen", "\(saetze.reduce(0) { $0 + $1.wiederholungen })", nil)
            }
            if let spitze {
                leitzahl("Spitzenpuls", "\(spitze)", nil)
            } else if let zeit {
                leitzahl("Dauer", "\(max(1, Int(zeit.bis.timeIntervalSince(zeit.von) / 60)))", "min")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .karte()
    }

    private func leitzahl(_ etikett: String, _ wert: String, _ einheit: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(etikett)
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(wert)
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let einheit {
                    Text(einheit)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Puls

    private struct PulsPunkt: Identifiable {
        let zeit: Date
        let puls: Double
        var id: Date { zeit }
    }

    @ViewBuilder
    private var pulsKarte: some View {
        VStack(alignment: .leading, spacing: 12) {
            kartenTitel("Puls während der Übung", symbol: "heart.fill")
            if let zeit, let werte = puls, let kurve = PulsVerlaufKlein.glatt(werte), kurve.count >= 2 {
                let dauer = zeit.bis.timeIntervalSince(zeit.von)
                let punkte = kurve.enumerated().map { i, w in
                    PulsPunkt(zeit: zeit.von.addingTimeInterval(dauer * Double(i) / Double(kurve.count - 1)), puls: w)
                }
                let lo = (kurve.min() ?? 60) - 5, hi = (kurve.max() ?? 160) + 5
                Chart(punkte) { p in
                    AreaMark(x: .value("Zeit", p.zeit), yStart: .value("unten", lo), yEnd: .value("Puls", p.puls))
                        .foregroundStyle(Color.accentColor.opacity(0.14))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Zeit", p.zeit), y: .value("Puls", p.puls))
                        .foregroundStyle(Color.accentColor)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                }
                .chartYScale(domain: lo...hi)
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine().foregroundStyle(Color(.separator).opacity(0.5))
                        AxisValueLabel(format: .dateTime.hour().minute())
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine().foregroundStyle(Color(.separator).opacity(0.5))
                        AxisValueLabel()
                    }
                }
                .frame(height: 170)
                .accessibilityLabel("Pulsverlauf")
                .accessibilityValue(PulsVerlaufKlein.zeile(werte, von: zeit.von, bis: zeit.bis))
                let g = werte.filter { $0 > 0 }
                Divider()
                WerteReihe {
                    kleinwert("Mittel", "\(Int((Double(g.reduce(0, +)) / Double(max(1, g.count))).rounded()))")
                    kleinwert("Spitze", "\(g.max() ?? 0)")
                    kleinwert("Tief", "\(g.min() ?? 0)")
                }
            } else if zeit == nil {
                hinweis("Für diese Übung fehlt die Uhrzeit, deshalb gibt es keinen Pulsverlauf.")
            } else if pulsGeladen {
                hinweis("Für diese Zeit hat Scotty keinen Puls, weder vom Band noch aus Apple Health.")
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .karte()
    }

    // MARK: Sätze

    @ViewBuilder
    private func saetzeKarte(_ u: EinheitsUebung, in e: Einheit, mitName: Bool) -> some View {
        let davor = letztesMal(u.uebung, vor: e)
        if !u.saetze.isEmpty {
            let meiste = max(1, u.saetze.map(\.wiederholungen).max() ?? 1)
            VStack(alignment: .leading, spacing: 12) {
                kartenTitel(mitName ? u.uebung : "Sätze", symbol: "dumbbell.fill")
                VStack(spacing: 10) {
                    ForEach(Array(u.saetze.enumerated()), id: \.offset) { i, s in
                        satzZeile(i, s, meiste: meiste, alt: davor.flatMap { i < $0.uebung.saetze.count ? $0.uebung.saetze[i] : nil })
                    }
                }
                if let davor {
                    Divider()
                    vergleich(u.saetze, davor)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .karte()
        }
    }

    /// Nummer, Gewicht × Wiederholungen, ein Balken für die Wiederholungen und der Unterschied zum selben Satz davor.
    private func satzZeile(_ i: Int, _ s: Satz, meiste: Int, alt: Satz?) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text("\(i + 1)")
                .font(.footnote.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Color.accentColor)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.accentColor.opacity(0.15)))
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Self.gewichtText(s))
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                    Text("× \(s.wiederholungen)")
                        .font(.body)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    if let unterschied = Self.unterschied(s, alt) {
                        Text(unterschied.text)
                            .font(.footnote.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(unterschied.mehr ? Color.accentColor : Color.secondary)
                    }
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(.systemFill))
                        Capsule().fill(Color.accentColor)
                            .frame(width: max(5, g.size.width * CGFloat(s.wiederholungen) / CGFloat(meiste)))
                    }
                }
                .frame(height: 5)
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Satz \(i + 1)")
        .accessibilityValue(SatzListe.text(s) + (Self.unterschied(s, alt).map { ", \($0.text) gegenüber letztem Mal" } ?? ""))
    }

    static func gewichtText(_ s: Satz) -> String {
        guard let g = s.gewichtKg else { return "Gewicht laut Foto" }
        return g == 0 ? "Körpergewicht" : "\(Zahlformat.gewicht(g)) kg"
    }

    /// „+1“ / „−2“ Wiederholungen bzw. „+2,5 kg“ gegenüber demselben Satz beim letzten Mal; `nil` bei Gleichstand.
    static func unterschied(_ s: Satz, _ alt: Satz?) -> (text: String, mehr: Bool)? {
        guard let alt else { return nil }
        if let a = s.gewichtKg, let b = alt.gewichtKg, abs(a - b) >= 0.01 {
            return ("\(a > b ? "+" : "−")\(Zahlformat.gewicht(abs(a - b))) kg", a > b)
        }
        let d = s.wiederholungen - alt.wiederholungen
        return d == 0 ? nil : ("\(d > 0 ? "+" : "−")\(abs(d))", d > 0)
    }

    private func vergleich(_ jetzt: [Satz], _ davor: (uebung: EinheitsUebung, tag: Date?)) -> some View {
        let a = jetzt.volumenKg, b = davor.uebung.saetze.volumenKg
        let d = a - b
        let wd = jetzt.reduce(0) { $0 + $1.wiederholungen } - davor.uebung.saetze.reduce(0) { $0 + $1.wiederholungen }
        let kopf: String
        let mehr: Bool
        if a > 0, b > 0, abs(d) >= 0.5 {
            kopf = "\(d > 0 ? "+" : "−")\(Zahlformat.zahl(abs(d))) kg Volumen"
            mehr = d > 0
        } else if wd != 0 {
            kopf = "\(wd > 0 ? "+" : "−")\(abs(wd)) Wiederholungen"
            mehr = wd > 0
        } else {
            kopf = "Gleich wie letztes Mal"
            mehr = false
        }
        return VStack(alignment: .leading, spacing: 3) {
            Text("Gegenüber \(davor.tag.map(Formate.tagKurz) ?? "letztem Mal")")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(kopf)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(mehr ? Color.accentColor : Color.primary)
            Text("Damals \(Formate.saetze(davor.uebung.saetze))")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// Dieselbe Übung in der letzten Einheit davor.
    private func letztesMal(_ name: String, vor e: Einheit) -> (uebung: EinheitsUebung, tag: Date?)? {
        let schluessel = Textform.kompakt(name)
        let frueher = (kern.standLeser.stand?.training.einheiten ?? []).filter { $0.datum < e.datum }.sorted { $0.datum > $1.datum }
        for alt in frueher {
            if let u = alt.uebungen.first(where: { Textform.kompakt($0.uebung) == schluessel && !$0.saetze.isEmpty }) {
                return (u, alt.tag)
            }
        }
        return nil
    }

    // MARK: Puls je Runde

    @ViewBuilder
    private func rundenKarte(_ u: EinheitsUebung, datum: String) -> some View {
        let schluessel = Textform.kompakt(u.uebung)
        let runden = kern.band.runden
            .filter { $0.datum == datum && $0.uebung.map { Textform.kompakt($0) == schluessel } ?? false }
            .sorted { $0.nummer < $1.nummer }
        if !runden.isEmpty {
            let lo = Double(runden.map(\.start).min() ?? 60) - 5
            let hi = Double(runden.map(\.spitze).max() ?? 180) + 5
            VStack(alignment: .leading, spacing: 12) {
                kartenTitel("Puls je Runde", symbol: "waveform.path.ecg")
                VStack(spacing: 10) {
                    ForEach(runden, id: \.nummer) { r in
                        HStack(spacing: 12) {
                            Text("\(r.nummer)")
                                .font(.footnote.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 26)
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text("\(r.start) → \(r.spitze)")
                                        .font(.body.weight(.semibold))
                                        .monospacedDigit()
                                    Spacer(minLength: 4)
                                    if let p = r.pauseSek {
                                        Text("Pause \(p / 60):\(String(format: "%02d", p % 60))")
                                            .font(.footnote)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                // Spanne vom Startpuls bis zur Spitze auf einer gemeinsamen Skala aller Runden.
                                GeometryReader { g in
                                    let a = g.size.width * CGFloat((Double(r.start) - lo) / max(1, hi - lo))
                                    let b = g.size.width * CGFloat((Double(r.spitze) - lo) / max(1, hi - lo))
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color(.systemFill))
                                        Capsule().fill(Color.accentColor)
                                            .frame(width: max(5, b - a))
                                            .offset(x: a)
                                    }
                                }
                                .frame(height: 5)
                                .accessibilityHidden(true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Runde \(r.nummer)")
                        .accessibilityValue("Start \(r.start), Spitze \(r.spitze)")
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .karte()
        }
    }

    // MARK: Kleinteile

    private func weiterZeile(_ titel: String, _ text: String, symbol: String, ziel: UebersichtZustand.Ziel) -> some View {
        Button {
            zustand.geheZu(ziel, in: navigation.uebersichtBereich)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(titel)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Text(text)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(KachelKnopfStil())
    }

    private func kartenTitel(_ text: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.accentColor)
            Text(text)
                .font(.subheadline.weight(.semibold))
        }
        .accessibilityAddTraits(.isHeader)
    }

    private func kleinwert(_ etikett: String, _ wert: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(etikett)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(wert)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func hinweis(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
