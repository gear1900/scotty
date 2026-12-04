import Charts
import SwiftUI

// Energiekurve des Tages und Koffein im Körper. Beides sind Modelle (innere Uhr + Schlafdruck der letzten Nacht +
// Koffein; Koffein mit 5 Stunden Halbwertszeit), keine Messungen – das steht auch auf der Seite. Echte Punkte sind
// nur die Rückmeldungen des Nutzers „sehr müde“ / „viel Energie“.

/// Was beide Ansichten brauchen, einmal aus Band und Stand gerechnet.
@MainActor
struct EnergieLage {
    let tag: EnergieTag
    let dosen: [KoffeinDosis]
    /// Die Rückmeldungen des Nutzers seit dem Aufwachen.
    let marken: [BefindenMarke]

    init(kern: ScottyKern, jetzt: Date = Zeitgeber.jetzt) {
        let b = kern.band
        let schuld = b.schlafschuld(jetzt: jetzt)
        let t = EnergieRechnung.tag(tage: b.tage, schuldMin: schuld.belastbar ? schuld.minuten : 0,
                                    bedarfMin: kern.einstellungen.schlafbedarfMinuten, jetzt: jetzt, kalender: b.kalender)
        tag = t
        marken = kern.befinden.marken.filter { $0.zeit >= t.aufgewacht.addingTimeInterval(-1800) && $0.zeit <= jetzt }
        // Getränke des laufenden Tages plus der Übertrag vom Vortag (Vertrag 1.6), jeweils mit Uhrzeit und Koffein.
        let heute = kern.standLeser.stand.flatMap { $0.heuteIstAktuell(jetzt: jetzt) ? $0.heute : nil }
        dosen = ((heute?.koffeinVortag ?? []) + (heute?.getraenke ?? [])).compactMap { g in
            guard let zeit = g.zeit, let mg = g.koffeinMg, mg > 0 else { return nil }
            return KoffeinDosis(zeit: zeit, mg: mg)
        }
    }

    func koffein(_ t: Date) -> Double { EnergieRechnung.koffein(dosen, um: t) }
    func energie(_ t: Date) -> Double? { EnergieRechnung.energie(um: t, tag: tag, dosen: dosen) }
}

// MARK: - Seite „Energie“

struct EnergieDetail: View {
    @Environment(ScottyKern.self) private var kern
    @State private var gemeldet = 0
    @State private var energieAuswahl: Date?
    @State private var koffeinAuswahl: Date?

    private struct Punkt: Identifiable {
        let zeit: Date
        let wert: Double
        var id: Date { zeit }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { takt in
            let jetzt = Zeitgeber.von(takt.date)
            let lage = EnergieLage(kern: kern, jetzt: jetzt)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    energieKarte(lage, jetzt: jetzt)
                    koffeinKarte(lage, jetzt: jetzt)
                    RechnungsZeile(abschnitte: SoRechnetScotty.energie)
                    DemoUntenMarke()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
        .demoAnker()
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Energie")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await kern.aktivGeworden() }
    }

    // MARK: Energie

    private func bereich(_ tag: EnergieTag) -> ClosedRange<Date> {
        tag.aufgewacht.addingTimeInterval(-1800)...tag.schlafenszeit.addingTimeInterval(3600)
    }

    private func punkte(_ tag: EnergieTag, _ wert: (Date) -> Double?) -> [Punkt] {
        let b = bereich(tag)
        return stride(from: b.lowerBound.timeIntervalSinceReferenceDate, through: b.upperBound.timeIntervalSinceReferenceDate, by: 600)
            .compactMap { s in
                let zeit = Date(timeIntervalSinceReferenceDate: s)
                return wert(zeit).map { Punkt(zeit: zeit, wert: $0) }
            }
    }

    private func energieKarte(_ lage: EnergieLage, jetzt: Date) -> some View {
        let tag = lage.tag
        let phase = EnergieRechnung.phase(um: jetzt, tag: tag)
        let kurve = punkte(tag) { t in t <= tag.schlafenszeit ? lage.energie(t) : nil }
        // Zum Vergleich: dieselbe Kurve ohne Koffein (nur wenn heute welches im Spiel ist).
        var ohne = lage.dosen.isEmpty ? [] : punkte(tag) { t in
            t <= tag.schlafenszeit ? EnergieRechnung.energie(um: t, tag: tag) : nil
        }
        // Liegen beide Kurven praktisch aufeinander (Restkoffein von gestern), wäre die zweite nur Unruhe.
        if (zip(kurve, ohne).map { $0.wert - $1.wert }.max() ?? 0) < 2 { ohne = [] }
        return VStack(alignment: .leading, spacing: 10) {
            AbschnittsKopf("Energie heute", zusatz: tag.gemessen ? nil : "Aufwachzeit angenommen")
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(phase?.name ?? (jetzt >= tag.schlafenszeit ? "Schlafenszeit" : "Noch nicht wach"))
                        .font(.system(.title, design: .rounded).weight(.semibold))
                    if let phase {
                        Text("bis etwa \(Formate.uhrzeit(phase.bis))")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                Chart {
                    ForEach(kurve) { p in
                        AreaMark(x: .value("Zeit", p.zeit), y: .value("Energie", p.wert))
                            .foregroundStyle(Color.accentColor.opacity(0.18))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Zeit", p.zeit), y: .value("Energie", p.wert), series: .value("Reihe", "mit"))
                            .foregroundStyle(Color.accentColor)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .interpolationMethod(.monotone)
                    }
                    ForEach(ohne) { p in
                        LineMark(x: .value("Zeit", p.zeit), y: .value("Energie", p.wert), series: .value("Reihe", "ohne"))
                            .foregroundStyle(Color.secondary.opacity(0.7))
                            .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [3, 4]))
                            .interpolationMethod(.monotone)
                    }
                    ForEach(lage.marken) { m in
                        PointMark(x: .value("Zeit", m.zeit), y: .value("Energie", m.stufe == .muede ? 12 : 92))
                            .symbol(m.stufe == .muede ? .circle : .diamond)
                            .symbolSize(70)
                            .foregroundStyle(Color.primary)
                    }
                    if let p = DiagrammAuswahl.naechster(kurve, zu: energieAuswahl, zeit: { $0.zeit }) {
                        AuswahlMarke(x: p.zeit, titel: Formate.uhrzeit(p.zeit), wert: "\(Zahlformat.zahl(p.wert)) von 100")
                    } else if bereich(tag).contains(jetzt) {
                        RuleMark(x: .value("Jetzt", jetzt))
                            .foregroundStyle(Color.primary.opacity(0.6))
                            .lineStyle(StrokeStyle(lineWidth: 1))
                            .annotation(position: .top, alignment: .center) {
                                Text("jetzt").font(.caption2).foregroundStyle(.secondary)
                            }
                    }
                }
                .chartXScale(domain: bereich(tag))
                .chartYScale(domain: 0...100)
                .chartYAxis(.hidden)
                .chartXAxis { stundenAchse }
                .chartXSelection(value: $energieAuswahl)
                .frame(height: 170)
                .accessibilityLabel("Energiekurve des Tages")
                if !ohne.isEmpty || !lage.marken.isEmpty {
                    Text(Self.legende(koffein: !ohne.isEmpty, marken: !lage.marken.isEmpty))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                rueckmeldung(lage, jetzt: jetzt)
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(EnergieRechnung.phasen(tag)) { p in
                        HStack(alignment: .firstTextBaseline) {
                            Text(p.name)
                                .font(.subheadline.weight(p == phase ? .semibold : .regular))
                                .foregroundStyle(p == phase ? Color.primary : Color.secondary)
                            Spacer(minLength: 12)
                            Text("\(Formate.uhrzeit(p.von)) – \(Formate.uhrzeit(p.bis))")
                                .font(.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(p == phase ? Color.primary : Color.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Text(Self.grundlage(tag))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .kartenInhalt()
        }
    }

    static func grundlage(_ tag: EnergieTag) -> String {
        var s = tag.gemessen ? "Aufgewacht um \(Formate.uhrzeit(tag.aufgewacht)) laut Band"
                             : "Noch keine Nacht vom Band: Aufwachen um \(Formate.uhrzeit(tag.aufgewacht)) angenommen"
        s += ", Schlafenszeit gegen \(Formate.uhrzeit(tag.schlafenszeit))."
        if let nacht = tag.nachtMin {
            let fehlt = tag.bedarfMin - nacht
            let dauer = UebersichtRechnung.dauerText(minuten: Double(nacht))
            if fehlt >= 30 {
                s += " Letzte Nacht \(dauer), das sind \(UebersichtRechnung.dauerText(minuten: Double(fehlt))) unter deinem Bedarf: Das drückt die Kurve, abends stärker."
            } else if fehlt <= -30 {
                s += " Letzte Nacht \(dauer), mehr als dein Bedarf: Das hebt die Kurve leicht."
            } else {
                s += " Letzte Nacht \(dauer), etwa dein Bedarf."
            }
        }
        let rest = tag.schuldMin - max(0, tag.nachtFehlt)
        if rest >= 60 {
            s += " Dazu \(UebersichtRechnung.dauerText(minuten: Double(rest))) ältere Schlafschuld."
        }
        return s
    }

    static func legende(koffein: Bool, marken: Bool) -> String {
        var teile: [String] = []
        if koffein { teile.append("Gestrichelt: ohne Koffein.") }
        if marken { teile.append("Punkt unten: „sehr müde“ gemeldet. Raute oben: „viel Energie“ gemeldet.") }
        return teile.joined(separator: " ")
    }

    /// Zwei Knöpfe für die Rückmeldung und, was heute schon gemeldet ist (mit Vergleich zur Kurve).
    private func rueckmeldung(_ lage: EnergieLage, jetzt: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Wie ist es gerade wirklich?")
                .font(.subheadline.weight(.medium))
            HStack(spacing: 12) {
                ForEach(BefindenMarke.Stufe.allCases, id: \.self) { stufe in
                    Button {
                        kern.befinden.merke(stufe)
                        gemeldet += 1
                    } label: {
                        Label(stufe.name, systemImage: stufe.symbol)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(FlaechenKnopfStil())
                }
            }
            ForEach(lage.marken.reversed()) { m in
                HStack(alignment: .firstTextBaseline) {
                    Text(Self.markenText(m, lage: lage))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Löschen") { kern.befinden.loesche(m) }
                        .font(.footnote)
                }
            }
        }
        .sensoryFeedback(.success, trigger: gemeldet)
    }

    /// „14:10 sehr müde · Kurve: 41 von 100 (Nachmittagstief)“.
    static func markenText(_ m: BefindenMarke, lage: EnergieLage) -> String {
        var s = "\(Formate.uhrzeit(m.zeit)) \(m.stufe.name.lowercased())"
        if let e = lage.energie(m.zeit) {
            s += " · Kurve: \(Zahlformat.zahl(e)) von 100"
            if let p = EnergieRechnung.phase(um: m.zeit, tag: lage.tag) { s += " (\(p.name))" }
        }
        return s
    }

    // MARK: Koffein

    private func koffeinKarte(_ lage: EnergieLage, jetzt: Date) -> some View {
        let tag = lage.tag
        let kurve = punkte(tag) { lage.koffein($0) }
        let hoch = max(120, (kurve.map(\.wert).max() ?? 0) * 1.15)
        return VStack(alignment: .leading, spacing: 10) {
            AbschnittsKopf("Koffein im Körper")
            VStack(alignment: .leading, spacing: 16) {
                if lage.dosen.isEmpty {
                    KartenHinweis(symbol: "cup.and.saucer", text: "Seit gestern kein Koffein ausgewertet. \(Self.tassenText(lage, jetzt: jetzt, kurz: false))")
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        wert("Jetzt", "\(Zahlformat.zahl(lage.koffein(jetzt))) mg", nil)
                        wert("Zur Schlafenszeit", "\(Zahlformat.zahl(lage.koffein(tag.schlafenszeit))) mg", "gegen \(Formate.uhrzeit(tag.schlafenszeit))")
                    }
                    Chart {
                        ForEach(kurve) { p in
                            LineMark(x: .value("Zeit", p.zeit), y: .value("Koffein", p.wert))
                                .foregroundStyle(Color.accentColor)
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .interpolationMethod(.monotone)
                        }
                        RuleMark(y: .value("Grenze", EnergieRechnung.schlafGrenzeMg))
                            .foregroundStyle(Color.secondary.opacity(0.7))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        RuleMark(x: .value("Schlafenszeit", tag.schlafenszeit))
                            .foregroundStyle(Color.secondary.opacity(0.7))
                            .lineStyle(StrokeStyle(lineWidth: 1))
                        if let p = DiagrammAuswahl.naechster(kurve, zu: koffeinAuswahl, zeit: { $0.zeit }) {
                            AuswahlMarke(x: p.zeit, titel: Formate.uhrzeit(p.zeit), wert: "\(Zahlformat.zahl(p.wert)) mg")
                        } else if bereich(tag).contains(jetzt) {
                            RuleMark(x: .value("Jetzt", jetzt))
                                .foregroundStyle(Color.primary.opacity(0.6))
                                .lineStyle(StrokeStyle(lineWidth: 1))
                        }
                    }
                    .chartXScale(domain: bereich(tag))
                    .chartYScale(domain: 0...hoch)
                    .chartXAxis { stundenAchse }
                    .chartXSelection(value: $koffeinAuswahl)
                    .frame(height: 150)
                    .accessibilityLabel("Koffein im Körper über den Tag")
                    Text("Gestrichelt: 50 mg. Senkrechte Linie: Schlafenszeit. Koffein von gestern ist eingerechnet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Divider()
                    Text(Self.tassenText(lage, jetzt: jetzt, kurz: false))
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    if let wann = EnergieRechnung.tasseFuersTief(lage.dosen, tag: tag, jetzt: jetzt) {
                        Text("Am meisten bringt eine Tasse gegen \(Formate.uhrzeit(wann)): Dann wirkt sie zum Beginn des Nachmittagstiefs.")
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .kartenInhalt()
        }
    }

    /// „Letzter Kaffee bis 17:20“ bzw. „heute keinen mehr“.
    static func tassenText(_ lage: EnergieLage, jetzt: Date, kurz: Bool) -> String {
        let bett = lage.tag.schlafenszeit
        guard let bis = EnergieRechnung.letzteTasseBis(lage.dosen, schlafenszeit: bett) else {
            return kurz ? "heute keinen Kaffee mehr"
                        : "Heute besser kein Koffein mehr: Zur Schlafenszeit sind ohnehin noch über 50 mg übrig."
        }
        if bis <= jetzt {
            return kurz ? "letzte Tasse war bis \(Formate.uhrzeit(bis))"
                        : "Eine weitere Tasse (95 mg) hätte bis \(Formate.uhrzeit(bis)) getrunken sein müssen, damit zur Schlafenszeit höchstens 50 mg übrig sind."
        }
        return kurz ? "letzte Tasse bis \(Formate.uhrzeit(bis))"
                    : "Eine weitere Tasse (95 mg) geht noch bis \(Formate.uhrzeit(bis)), dann sind zur Schlafenszeit höchstens 50 mg übrig."
    }

    // MARK: Bausteine

    private var stundenAchse: some AxisContent {
        AxisMarks(values: .stride(by: .hour, count: 3)) { _ in
            AxisGridLine()
            AxisValueLabel(format: .dateTime.hour(.twoDigits(amPM: .omitted)))
        }
    }

    private func wert(_ titel: String, _ wert: String, _ zeile: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(titel)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(wert)
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .monospacedDigit()
            if let zeile {
                Text(zeile)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
