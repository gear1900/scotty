import Charts
import SwiftUI

// „Puls jetzt“: der Polar Loop live in der App. Karte auf „Heute“, Detailseite mit Tagesverlauf und letzter Nacht,
// Sheet zum Koppeln. Flach gehalten: eine Linie in der Akzentfarbe, Haarlinien, keine Verläufe.

// MARK: - Texte für die Puls- und Schlafkarte auf „Körper“

/// Zeilen zur Puls-Kachel und zur Pulsseite.
@MainActor
enum PulsZeilen {
    /// Rechts neben der Zahl: Einordnung bzw. was das Band gerade tut.
    static func zeile(_ b: Band, puls: Int?) -> String {
        switch b.zustand {
        case .verbunden:
            if let puls { return BandRechnung.einordnung(puls: puls, nachtpuls: b.letzteNacht?.pulsNacht) }
            return b.verlauf.isEmpty ? "Messung startet …" : "keine Messung"
        case .verbindet: return "Band wird verbunden …"
        case .getrennt: return "Band nicht in Reichweite"
        case .bluetoothAus: return "Bluetooth ist aus"
        case .nichtGekoppelt: return ""
        }
    }

    /// Unter der Zahl: was zu tun ist bzw. was das Band gerade tut.
    static func unterzeile(_ b: Band) -> String? {
        if b.zustand == .verbunden, b.puls() == nil, !b.verlauf.isEmpty {
            return "Das Band misst gerade nicht. Liegt es eng an der Haut an?"
        }
        if b.zustand == .bluetoothAus {
            return "Schalte Bluetooth ein, dann verbindet Scotty das Band von selbst."
        }
        if b.zustand == .getrennt {
            return "Sobald das Band in der Nähe ist, verbindet Scotty von selbst."
        }
        return b.gleichtAb ? "Schlaf und Schritte werden vom Band gelesen …" : nil
    }
}

/// Bandstatus als ruhige Fußzeile (wie „Ausgewertet um …“): Akku, letzter Abgleich, Fehler.
struct BandFusszeile: View {
    @Environment(ScottyKern.self) private var kern

    var body: some View {
        let b = kern.band
        if b.zustand != .nichtGekoppelt {
            VStack(spacing: 4) {
                Text(Self.text(b))
                if let fehler = b.fehler {
                    Text(fehler).foregroundStyle(.red)
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }
    }

    static func text(_ b: Band) -> String {
        var teile: [String] = []
        switch b.zustand {
        case .verbunden: teile.append(b.akku.map { "Band \($0) %" + (b.laedt == true ? ", lädt" : "") } ?? "Band verbunden")
        case .verbindet: teile.append("Band wird verbunden")
        case .getrennt: teile.append("Band nicht in Reichweite")
        case .bluetoothAus: teile.append("Bluetooth ist aus")
        case .nichtGekoppelt: break
        }
        if b.gleichtAb {
            teile.append("Abgleich läuft")
        } else if let um = b.abgeglichenUm {
            teile.append("abgeglichen \(Formate.imSatz(um))")
        }
        return teile.joined(separator: " · ")
    }
}

/// Dezenter Hinweis, solange kein Band gekoppelt ist.
struct BandKoppelnHinweis: View {
    @Environment(UebersichtZustand.self) private var zustand

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "heart")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text("Koppel deinen Polar Loop, dann steht hier dein Puls live, dazu Schlaf und Erholung.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Koppeln") { zustand.bandKoppelnOffen = true }
                .buttonStyle(FlaechenKnopfStil())
                .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .karte()
    }
}

// MARK: - Bausteine

/// Die große Zahl. Ohne Messung ein Strich.
struct PulsZahl: View {
    let puls: Int?
    var groesse: CGFloat = 60

    var body: some View {
        Text(puls.map(String.init) ?? "–")
            .font(.system(size: groesse, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .contentTransition(.numericText())
            .animation(.snappy(duration: 0.25), value: puls)
            .foregroundStyle(puls == nil ? Color.secondary : Color.primary)
            .fixedSize()
            .accessibilityLabel(puls.map { "Puls \($0)" } ?? "Puls: keine Messung")
    }
}

/// Herz, das im echten Takt schlägt (ruhig bei „Bewegung reduzieren“).
struct SchlagHerz: View {
    let puls: Int?
    let zeit: Date
    var groesse: CGFloat = 22
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        Image(systemName: puls == nil ? "heart" : "heart.fill")
            .font(.system(size: groesse))
            .foregroundStyle(puls == nil ? Color.secondary : Color.accentColor)
            .scaleEffect(ruhig ? 1 : Self.skala(puls: puls, zeit: zeit))
            .accessibilityHidden(true)
    }

    /// Kurzer Schlag, dann Ausklingen – einmal je Herzschlag.
    static func skala(puls: Int?, zeit: Date) -> CGFloat {
        guard let puls, puls > 0 else { return 1 }
        let schlaege = zeit.timeIntervalSinceReferenceDate * Double(puls) / 60
        let phase = schlaege - schlaege.rounded(.down)
        return 1 + 0.2 * exp(-phase * 5.5)
    }
}

/// Live-Kurve: die letzten Minuten, rechts „jetzt“. Lücken (kein Hautkontakt) bleiben Lücken.
struct PulsKurve: View {
    let proben: [PulsProbe]
    let jetzt: Date
    var fenster: TimeInterval = BandRechnung.verlaufSekunden
    /// Haarlinien mit Werten (Detailseite).
    var raster = false

    var body: some View {
        Canvas { ctx, groesse in
            let werte = proben.compactMap(\.puls)
            guard let lo = werte.min(), let hi = werte.max() else { return }
            let (unten, oben) = Self.bereich(lo: lo, hi: hi)
            let breite = groesse.width - (raster ? 30 : 0)
            func punkt(_ p: PulsProbe, _ wert: Int) -> CGPoint {
                let x = breite * (1 - jetzt.timeIntervalSince(p.zeit) / fenster)
                let y = groesse.height * (1 - (Double(wert) - unten) / (oben - unten))
                return CGPoint(x: x, y: y)
            }
            if raster {
                for marke in Self.marken(unten: unten, oben: oben) {
                    let y = groesse.height * (1 - (Double(marke) - unten) / (oben - unten))
                    // Marken am Rand weglassen (die Zahl würde abgeschnitten).
                    guard y > 7, y < groesse.height - 7 else { continue }
                    var linie = Path()
                    linie.move(to: CGPoint(x: 0, y: y))
                    linie.addLine(to: CGPoint(x: breite, y: y))
                    ctx.stroke(linie, with: .color(Color(.separator)), lineWidth: 0.5)
                    ctx.draw(Text("\(marke)").font(.caption2).foregroundStyle(.secondary),
                             at: CGPoint(x: groesse.width, y: y), anchor: .trailing)
                }
            }
            // Stücke bilden: neue Linie nach einem Aussetzer oder einer Pause über 4 Sekunden.
            var stuecke: [[CGPoint]] = [[]]
            var davor: Date?
            for p in proben {
                guard let w = p.puls else {
                    if !(stuecke.last?.isEmpty ?? true) { stuecke.append([]) }
                    davor = nil
                    continue
                }
                if let davor, p.zeit.timeIntervalSince(davor) > 4, !(stuecke.last?.isEmpty ?? true) { stuecke.append([]) }
                stuecke[stuecke.count - 1].append(punkt(p, w))
                davor = p.zeit
            }
            for stueck in stuecke where stueck.count > 1 {
                var linie = Path()
                linie.addLines(stueck)
                var flaeche = linie
                flaeche.addLine(to: CGPoint(x: stueck[stueck.count - 1].x, y: groesse.height))
                flaeche.addLine(to: CGPoint(x: stueck[0].x, y: groesse.height))
                flaeche.closeSubpath()
                ctx.fill(flaeche, with: .color(Color.accentColor.opacity(0.10)))
                ctx.stroke(linie, with: .color(Color.accentColor),
                           style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            // Punkt am aktuellen Wert.
            if let letzte = proben.last, let w = letzte.puls,
               jetzt.timeIntervalSince(letzte.zeit) <= BandRechnung.frischSekunden {
                let p = punkt(letzte, w)
                let r = 4.5 * SchlagHerz.skala(puls: w, zeit: jetzt)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                         with: .color(Color.accentColor))
            }
        }
        .accessibilityHidden(true)
    }

    /// Mindestens 16 Schläge Spanne, damit ruhiger Puls nicht wie ein Gebirge aussieht.
    static func bereich(lo: Int, hi: Int) -> (Double, Double) {
        let mitte = Double(lo + hi) / 2
        let halb = max(8, Double(hi - lo) / 2 + 3)
        return (mitte - halb, mitte + halb)
    }

    static func marken(unten: Double, oben: Double) -> [Int] {
        let schritt = oben - unten > 60 ? 20 : (oben - unten > 28 ? 10 : 5)
        let erste = Int((unten / Double(schritt)).rounded(.up)) * schritt
        return Array(stride(from: erste, through: Int(oben), by: schritt))
    }
}

/// Tagesverlauf 0–24 Uhr aus den gespeicherten Werten des Bandes.
struct TagesPulsKurve: View {
    let punkte: [BandPulsPunkt]
    /// Mit dem Finger gewählter Punkt (Tippen oder waagerecht ziehen); erneutes Tippen an derselben Stelle löscht.
    @State private var gewaehlt: BandPulsPunkt?

    private func waehle(x: CGFloat, breite: CGFloat) {
        guard breite > 0 else { return }
        let minute = Int((x / breite * 1440).rounded())
        gewaehlt = BandRechnung.pulsAn(minute: minute, punkte)?.punkt
    }

    private func blasenWert(_ g: BandPulsPunkt) -> String {
        punkte.contains(g) ? "\(g.puls) bpm" : "ca. \(g.puls) bpm · geschätzt"
    }

    var body: some View {
        GeometryReader { geo in
            kurve
                .overlay(alignment: .topLeading) {
                    if let g = gewaehlt {
                        AuswahlBlase(titel: String(format: "%02d:%02d", g.minute / 60, g.minute % 60), wert: blasenWert(g))
                            .fixedSize()
                            .alignmentGuide(.leading) { d in
                                let x = geo.size.width * CGFloat(g.minute) / 1440
                                return -min(max(0, x - d.width / 2), geo.size.width - d.width)
                            }
                            .offset(y: -30)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { t in
                    let vorher = gewaehlt
                    waehle(x: t.location.x, breite: geo.size.width)
                    if gewaehlt == vorher { gewaehlt = nil }
                })
                .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { d in
                    if abs(d.translation.width) > abs(d.translation.height) { waehle(x: d.location.x, breite: geo.size.width) }
                })
        }
        .accessibilityHidden(true)
    }

    private var kurve: some View {
        Canvas { ctx, groesse in
            let werte = punkte.map(\.puls)
            guard let lo = werte.min(), let hi = werte.max() else { return }
            let unten = Double(lo) - 6, oben = Double(hi) + 6
            let fuss: CGFloat = 16
            let hoehe = groesse.height - fuss
            for stunde in [0, 6, 12, 18, 24] {
                let x = groesse.width * CGFloat(stunde) / 24
                var linie = Path()
                linie.move(to: CGPoint(x: x, y: 0))
                linie.addLine(to: CGPoint(x: x, y: hoehe))
                ctx.stroke(linie, with: .color(Color(.separator)), lineWidth: 0.5)
                let anker: UnitPoint = stunde == 0 ? .bottomLeading : (stunde == 24 ? .bottomTrailing : .bottom)
                ctx.draw(Text("\(stunde) Uhr").font(.caption2).foregroundStyle(.secondary),
                         at: CGPoint(x: x, y: groesse.height), anchor: anker)
            }
            func punkt(_ p: BandPulsPunkt) -> CGPoint {
                CGPoint(x: groesse.width * CGFloat(p.minute) / 1440,
                        y: hoehe * (1 - (Double(p.puls) - unten) / (oben - unten)))
            }
            var stuecke: [[CGPoint]] = [[]]
            var davor: Int?
            for p in punkte {
                // Lücke ohne Messung: neue Linie, dazwischen gestrichelt (siehe unten).
                if let davor, p.minute - davor > BandRechnung.lueckeAb, !(stuecke.last?.isEmpty ?? true) { stuecke.append([]) }
                stuecke[stuecke.count - 1].append(punkt(p))
                davor = p.minute
            }
            for stueck in stuecke where stueck.count > 1 {
                var linie = Path()
                linie.addLines(stueck)
                ctx.stroke(linie, with: .color(Color.accentColor),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            for l in BandRechnung.pulsLuecken(punkte) {
                let a = punkt(l.von), b = punkt(l.bis)
                var linie = Path()
                linie.move(to: a)
                linie.addLine(to: b)
                ctx.stroke(linie, with: .color(Color.accentColor.opacity(0.6)),
                           style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 5]))
                if b.x - a.x > 76 {
                    let mitte = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 - 4)
                    ctx.draw(Text("keine Messung").font(.caption2).foregroundStyle(.secondary), at: mitte, anchor: .bottom)
                }
            }
            if let g = gewaehlt {
                let p = punkt(g)
                var linie = Path()
                linie.move(to: CGPoint(x: p.x, y: 0))
                linie.addLine(to: CGPoint(x: p.x, y: hoehe))
                ctx.stroke(linie, with: .color(Color.primary.opacity(0.55)), lineWidth: 1)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(Color.primary))
            }
        }
    }
}

/// Puls vom Einschlafen bis zum Aufwachen: Linie in Fünf-Minuten-Werten, das Mittel gestrichelt, der tiefste Punkt
/// markiert. Antippen oder ziehen zeigt den Wert zur Uhrzeit.
struct NachtPulsKurve: View {
    @State private var auswahl: Date?
    let punkte: [NachtPulsPunkt]
    let von: Date
    let bis: Date
    /// Mittlerer Puls im Schlaf laut Band bzw. Uhr.
    let mittel: Int?

    var body: some View {
        let tief = punkte.min { $0.puls < $1.puls }
        let hoch = punkte.map(\.puls).max()
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Puls in der Nacht")
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 8)
                if let tief, let hoch {
                    Text("tiefster \(tief.puls) um \(Formate.uhrzeit(tief.zeit)) · höchster \(hoch)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .accessibilityElement(children: .combine)
            diagramm(tief: tief)
                .accessibilityLabel("Puls in der Nacht")
                .accessibilityValue(tief.map { "tiefster \($0.puls) um \(Formate.uhrzeit($0.zeit))" } ?? "")
            if mittel != nil {
                HStack(spacing: 6) {
                    Capsule()
                        .stroke(Color.primary.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                        .frame(width: 16, height: 1.5)
                    Text("Mittel im Schlaf")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            }
        }
    }

    /// Stücke ohne Lücke: fehlt mehr als ein Wert (Band verrutscht), beginnt eine neue Linie.
    private var stuecke: [(nr: Int, punkte: [NachtPulsPunkt])] {
        var aus: [[NachtPulsPunkt]] = []
        for p in punkte {
            if let davor = aus.last?.last, p.zeit.timeIntervalSince(davor.zeit) <= Double(BandRechnung.lueckeAb * 60) {
                aus[aus.count - 1].append(p)
            } else {
                aus.append([p])
            }
        }
        return aus.enumerated().map { ($0.offset, $0.element) }
    }

    private func diagramm(tief: NachtPulsPunkt?) -> some View {
        let werte = punkte.map(\.puls)
        let (unten, oben) = PulsKurve.bereich(lo: werte.min() ?? 40, hi: werte.max() ?? 80)
        return Chart {
            ForEach(stuecke, id: \.nr) { s in
                ForEach(s.punkte) { p in
                    LineMark(x: .value("Zeit", p.zeit), y: .value("Puls", p.puls), series: .value("Stück", s.nr))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(Color.accentColor)
                }
            }
            if let mittel {
                RuleMark(y: .value("Mittel", mittel))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(Color.primary.opacity(0.6))
            }
            if let tief {
                PointMark(x: .value("Zeit", tief.zeit), y: .value("Puls", tief.puls))
                    .symbolSize(50)
                    .foregroundStyle(Color.accentColor)
            }
            if let p = DiagrammAuswahl.naechster(punkte, zu: auswahl, zeit: { $0.zeit }) {
                AuswahlMarke(x: p.zeit, titel: Formate.uhrzeit(p.zeit), wert: "\(p.puls) bpm")
            }
        }
        .chartXSelection(value: $auswahl)
        .chartXScale(domain: von...bis)
        .chartYScale(domain: unten...oben)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 2)) { v in
                AxisGridLine()
                AxisValueLabel {
                    if let d = v.as(Date.self) {
                        Text(d.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).locale(Locale(identifier: "de_DE"))))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine()
                AxisValueLabel { if let i = v.as(Int.self) { Text("\(i)") } }
            }
        }
        .frame(height: 140)
    }
}

/// Schlafphasen als ein Balken (Anteile), darunter die Zeiten im Klartext.
struct SchlafphasenBalken: View {
    let nacht: BandTag

    private var teile: [(name: String, minuten: Int, farbe: Color)] {
        [("Tief", nacht.tiefMin ?? 0, Color.accentColor),
         ("REM", nacht.remMin ?? 0, Color.accentColor.opacity(0.62)),
         ("Leicht", nacht.leichtMin ?? 0, Color.accentColor.opacity(0.32)),
         ("Wach", nacht.wachMin ?? 0, Color(.systemFill))]
    }

    var body: some View {
        let summe = max(1, teile.reduce(0) { $0 + $1.minuten })
        VStack(alignment: .leading, spacing: 12) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(teile.filter { $0.minuten > 0 }, id: \.name) { t in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(t.farbe)
                            .frame(width: max(3, (geo.size.width - 6) * CGFloat(t.minuten) / CGFloat(summe)))
                    }
                }
            }
            .frame(height: 14)
            .accessibilityHidden(true)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                      alignment: .leading, spacing: 8) {
                ForEach(teile, id: \.name) { t in
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(t.farbe)
                            .frame(width: 10, height: 10)
                            .accessibilityHidden(true)
                        Text(t.name)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(UebersichtRechnung.dauerText(minuten: Double(t.minuten)))
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

// MARK: - Detailseite

struct PulsDetail: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(UebersichtZustand.self) private var zustand

    var body: some View {
        let b = kern.band
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                live(b)
                if !b.pulsHeute.isEmpty { heute(b) }
                RechnungsZeile(abschnitte: SoRechnetScotty.puls)
                BandFusszeile()
                DemoUntenMarke()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .demoAnker()
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Puls")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await b.abgleichen(erzwingen: true) }
    }

    // MARK: Jetzt

    private func live(_ b: Band) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: b.zustand != .verbunden)) { takt in
            let jetzt = Zeitgeber.von(takt.date)
            let puls = b.zustand == .verbunden ? b.puls(jetzt: jetzt) : nil
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        PulsZahl(puls: puls, groesse: 104)
                        SchlagHerz(puls: puls, zeit: jetzt, groesse: 34)
                    }
                    Text(puls == nil ? PulsZeilen.zeile(b, puls: nil)
                                     : "Schläge pro Minute · \(PulsZeilen.zeile(b, puls: puls))")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                if b.zustand == .verbunden {
                    PulsKurve(proben: b.verlauf, jetzt: jetzt, raster: true)
                        .frame(height: 150)
                    if let s = BandRechnung.spanne(b.verlauf) {
                        Divider()
                        HStack(alignment: .top, spacing: 12) {
                            wert("Niedrigster", "\(s.min)", "letzte 3 Minuten")
                            wert("Mittel", "\(s.mittel)", nil)
                            wert("Höchster", "\(s.max)", nil)
                        }
                    }
                } else if let text = PulsZeilen.unterzeile(b) {
                    Text(text)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let hinweis = b.hinweis {
                    KartenHinweis(symbol: "exclamationmark.triangle", text: hinweis)
                }
            }
            .kartenInhalt()
        }
    }

    // MARK: Heute

    /// „06:00–08:33 · 2 h 33 min · Mittel 132 · Höchster 171“
    static func einheitZeile(_ e: BandEinheit) -> String {
        let art: String? = switch e.art {
        case .weg: "Weg"
        case .training: "Training"
        case .bewegung: "Bewegung"
        case nil: nil
        }
        var teile = [art, "\(Formate.uhrzeit(e.von))–\(Formate.uhrzeit(e.bis))",
                     e.min >= 60 ? "\(e.min / 60) h \(e.min % 60) min" : "\(e.min) min"]
        if let m = e.pulsMittel { teile.append("Mittel \(m)") }
        if let h = e.pulsMax { teile.append("Höchster \(h)") }
        return teile.compactMap { $0 }.joined(separator: " · ")
    }

    private func heute(_ b: Band) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            AbschnittsKopf("Tagesverlauf")
            VStack(alignment: .leading, spacing: 16) {
                TagesPulsKurve(punkte: b.pulsHeute)
                    .frame(height: 140)
                if let t = b.heute, let lo = t.pulsMin, let hi = t.pulsMax, let mittel = t.pulsMittel {
                    Divider()
                    HStack(alignment: .top, spacing: 12) {
                        wert("Niedrigster", "\(lo)", nil)
                        wert("Mittel", "\(mittel)", nil)
                        wert("Höchster", "\(hi)", nil)
                    }
                }
                if let einheiten = b.heute?.einheiten, !einheiten.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Vom Band als Bewegung erkannt")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        ForEach(einheiten, id: \.von) { e in
                            Text(Self.einheitZeile(e))
                                .font(.subheadline)
                                .monospacedDigit()
                        }
                    }
                }
            }
            .kartenInhalt()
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
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Texte zur Hauttemperatur der Nacht.
enum NachtKarte {
    /// Ab dieser Abweichung (°C) gilt die Nacht als auffällig (Faustwert; Tag-zu-Tag-Schwankung liegt darunter).
    static let hautAuffaelligAb = 0.5

    /// Auf „Körper“ nur, wenn die Nacht deutlich vom Normalwert abweicht (sonst wäre es eine Zahl ohne Aussage).
    @MainActor
    static func hautHinweis(_ b: Band, _ n: BandTag) -> String? {
        guard let a = BandRechnung.hautAbweichung(tage: b.tage, datum: n.datum).abweichung,
              abs(a) >= hautAuffaelligAb else { return nil }
        return "Hauttemperatur \(hautText(abweichung: a, naechte: BandRechnung.hautNaechteMin)) gegenüber normal"
    }

    /// „+0,6 °C“, „−0,3 °C“, „±0,0 °C“ oder „lernt noch“.
    static func hautText(abweichung: Double?, naechte: Int) -> String {
        guard let a = abweichung else { return "lernt noch" }
        let zahl = Zahlformat.fest(abs(a), stellen: 1)
        return (a > 0.04 ? "+" : a < -0.04 ? "−" : "±") + zahl + " °C"
    }

    static func hautErklaerung(abweichung: Double?, naechte: Int, grad: Double?) -> String {
        let gemessen = grad.map { "Gemessen \(Zahlformat.zahl($0, stellen: 1)) °C am Handgelenk. " } ?? ""
        guard let a = abweichung else {
            // `naechte` zählt die Nächte davor; mit dieser Nacht sind es eine mehr, und gebraucht werden sieben davor.
            return gemessen + "Bisher \(naechte + 1) von \(BandRechnung.hautNaechteMin + 1) Nächten, die Scotty für deinen Normalwert braucht."
        }
        if a >= hautAuffaelligAb {
            return gemessen + "Deutlich wärmer als in deinen letzten Nächten. Das kommt oft von Alkohol, spätem Essen, hartem Training oder einem Infekt im Anflug."
        }
        if a <= -hautAuffaelligAb { return gemessen + "Deutlich kühler als in deinen letzten Nächten, meist wegen eines kühleren Zimmers." }
        return gemessen + "Im Rahmen deiner letzten \(naechte) Nächte."
    }
}

// MARK: - Seite „Schlaf“

/// Letzte Nacht (Dauer, Erholung, Phasen, HRV, Nachtpuls, Atmung) und die Schlafschuld.
struct SchlafDetail: View {
    @Environment(ScottyKern.self) private var kern

    var body: some View {
        let b = kern.band
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Normal fragt Scotty beim Öffnen „Schon wach?“; hier steht der Knopf für alle anderen Fälle.
                if b.schlafLaeuft || b.beendetSchlaf {
                    SchlafBeendenZeile(band: b)
                        .kartenInhalt()
                }
                // Ohne Band kommt die Nacht aus Apple Health (Apple Watch, andere Uhr über Health).
                if let n = kern.letzteNacht {
                    nacht(n)
                } else {
                    KartenHinweis(symbol: "moon.zzz", text: kern.schlafAusHealth
                                  ? "Noch keine Nacht aus Apple Health. Trag deine Uhr über Nacht, morgens steht sie hier."
                                  : "Noch keine Nacht vom Band. Trag es über Nacht, morgens steht sie hier.")
                        .kartenInhalt()
                }
                if kern.schlafTage.contains(where: { $0.schlafMin != nil }) { SchlafschuldAbschnitt() }
                RechnungsZeile(abschnitte: SoRechnetScotty.schlaf)
                if kern.schlafAusHealth, kern.letzteNacht != nil {
                    Text("Aus Apple Health")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                BandFusszeile()
                DemoUntenMarke()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .demoAnker()
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Schlaf")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            if kern.schlafAusHealth {
                await kern.gesundheit.aktualisieren(ort: kern.ort, erzwingen: true)
            } else {
                await b.abgleichen(erzwingen: true)
            }
        }
        .task { if kern.schlafAusHealth { kern.schlafbedarfNachfuehren() } }
    }

    // MARK: Letzte Nacht

    private func nacht(_ n: BandTag) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            AbschnittsKopf("Letzte Nacht", zusatz: n.tag.map { Formate.tagKurz($0) })
            VStack(alignment: .leading, spacing: 16) {
                AufwachMarke(nacht: n)
                if let schlaf = n.schlafMin {
                    schlafBlock(n, minuten: schlaf)
                }
                if let stufe = n.erholung {
                    erholungZeile(stufe)
                }
                if n.schlafMin != nil, n.tiefMin != nil || n.remMin != nil || n.leichtMin != nil {
                    SchlafphasenBalken(nacht: n)
                }
                if n.hrvMs != nil || n.pulsNacht != nil || n.atemProMin != nil {
                    Divider()
                    nachtWerte(n)
                }
                if let kurve = kern.nachtPulsKurve(n.datum), kurve.count > 2, let von = n.schlafVon, let bis = n.schlafBis {
                    Divider()
                    NachtPulsKurve(punkte: kurve, von: von, bis: bis, mittel: n.pulsNacht)
                }
                if n.hautTemp != nil {
                    Divider()
                    hautZeile(n)
                }
            }
            .kartenInhalt()
        }
    }

    private func schlafBlock(_ n: BandTag, minuten: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Geschlafen")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            Text(UebersichtRechnung.dauerText(minuten: Double(minuten)))
                .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                .monospacedDigit()
            if let von = n.schlafVon, let bis = n.schlafBis {
                Text("eingeschlafen um \(Formate.uhrzeit(von)), aufgewacht um \(Formate.uhrzeit(bis))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func nachtWerte(_ n: BandTag) -> some View {
        let hrv: String = n.hrvMs.map { "\($0) ms" } ?? "–"
        let puls: String = n.pulsNacht.map { "\($0)" } ?? "–"
        let atem: String = n.atemProMin.map { Zahlformat.fest($0) } ?? "–"
        // Health kennt HRV nur als Tagesmittel (SDNN) und meist keine Atemzüge.
        let ausHealth = kern.schlafAusHealth
        return HStack(alignment: .top, spacing: 12) {
            wert("HRV", hrv, ausHealth ? "Mittel des Tages" : "Mittel der Nacht")
            wert("Nachtpuls", puls, "Mittel im Schlaf")
            if !ausHealth || n.atemProMin != nil { wert("Atemzüge", atem, "pro Minute") }
        }
    }

    /// Hauttemperatur der Nacht als Abweichung vom eigenen Normalwert; die Gradzahl selbst steht klein darunter.
    private func hautZeile(_ n: BandTag) -> some View {
        let a = BandRechnung.hautAbweichung(tage: kern.band.tage, datum: n.datum)
        return HStack(alignment: .top, spacing: 12) {
            wert("Hauttemperatur", NachtKarte.hautText(abweichung: a.abweichung, naechte: a.naechte),
                 NachtKarte.hautErklaerung(abweichung: a.abweichung, naechte: a.naechte, grad: n.hautTemp))
        }
    }

    private func erholungZeile(_ stufe: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                Text("Erholung").font(.subheadline.weight(.medium)).foregroundStyle(.secondary).fixedSize()
                Spacer()
                Text(Self.erholungText(stufe)).font(.headline).fixedSize()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Erholung").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                Text(Self.erholungText(stufe)).font(.headline)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Polars Stufen 1 … 6 im Klartext.
    static func erholungText(_ stufe: Int) -> String {
        switch stufe {
        case ...1: "sehr schwach"
        case 2: "schwach"
        case 3: "eingeschränkt"
        case 4: "in Ordnung"
        case 5: "gut"
        default: "sehr gut"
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
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Koppeln

/// Sheet „Polar Loop koppeln“: sucht Bänder in der Nähe; ein Tipp koppelt.
struct BandKoppelnSheet: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(\.dismiss) private var schliessen

    var body: some View {
        let b = kern.band
        NavigationStack {
            List {
                Section {
                    ForEach(b.funde) { fund in
                        Button {
                            b.koppeln(fund)
                            schliessen()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "heart.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(Color.accentColor)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(fund.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(Color.primary)
                                    Text(Self.naehe(fund.rssi))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("Koppeln")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .frame(minHeight: 44)
                        }
                    }
                    if b.sucht {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(b.funde.isEmpty ? "Suche nach Bändern in der Nähe …" : "Suche läuft weiter …")
                                .foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44)
                    }
                    if let fehler = b.fehler {
                        Text(fehler).foregroundStyle(.red)
                    }
                } header: {
                    Text("In der Nähe")
                } footer: {
                    Text("Halte das iPhone direkt ans Band. Fragt das iPhone nach Bluetooth oder nach dem Koppeln, stimme zu. Ist das Band schon mit der Polar-App verbunden, bleibt das bestehen: Beide Apps nutzen dieselbe Kopplung dieses iPhones.")
                }
            }
            .navigationTitle("Polar Loop koppeln")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { schliessen() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { b.suchen() }
        .onDisappear { b.sucheBeenden() }
    }

    static func naehe(_ rssi: Int) -> String {
        switch rssi {
        case (-55)...: "direkt am iPhone"
        case (-72)...: "in der Nähe"
        default: "weiter weg"
        }
    }
}

// MARK: - Schlafschuld

/// Schlafschuld der letzten 14 Nächte: eine Zahl, darunter jede Nacht als Säule gegen den Bedarf.
struct SchlafschuldAbschnitt: View {
    @Environment(ScottyKern.self) private var kern

    var body: some View {
        let s = kern.schlafschuld()
        VStack(alignment: .leading, spacing: 10) {
            AbschnittsKopf("Schlafschuld", zusatz: "letzte 14 Nächte")
            VStack(alignment: .leading, spacing: 16) {
                if s.belastbar {
                    kopf(s)
                } else {
                    KartenHinweis(symbol: "moon.zzz",
                                  text: "Ab drei gemessenen Nächten steht hier, wie viel Schlaf dir fehlt. Bisher: \(s.naechte).")
                }
                SchuldSaeulen(schuld: s)
                    .frame(height: 96)
                Text(Self.erklaerung(s))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
                SchlafbedarfZeilen()
            }
            .kartenInhalt()
        }
    }

    private func kopf(_ s: BandRechnung.Schlafschuld) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(UebersichtRechnung.dauerText(minuten: Double(s.minuten)))
                .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                .monospacedDigit()
            Text(BandRechnung.schuldEinordnung(minuten: s.minuten))
                .font(.headline)
                .foregroundStyle(.secondary)
            if s.minuten >= 60 {
                Text("Mit \(UebersichtRechnung.dauerText(minuten: (Double(s.minuten) / 7).rounded(.up))) mehr Schlaf pro Nacht wärst du in einer Woche auf null.")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
        }
        .accessibilityElement(children: .combine)
    }

    static func erklaerung(_ s: BandRechnung.Schlafschuld) -> String {
        let bedarf = UebersichtRechnung.dauerText(minuten: Double(s.bedarfMin))
        return "Gerechnet gegen \(bedarf) Bedarf je Nacht (Linie), aus \(s.naechte) von 14 Nächten. Kurze Nächte bauen auf, lange bauen ab."
    }
}

/// 14 Säulen (älteste links): geschlafene Zeit, Haarlinie beim Bedarf. Nächte unter Bedarf sind blasser.
struct SchuldSaeulen: View {
    let schuld: BandRechnung.Schlafschuld
    static let boden: Double = 240

    var body: some View {
        // Die Skala beginnt bei 4 Stunden, sonst sehen 6 und 8 Stunden fast gleich aus.
        let hoechst = Double(max(schuld.bedarfMin + 60, schuld.fenster.compactMap(\.schlafMin).max() ?? 0)) - Self.boden
        GeometryReader { geo in
            let linie = geo.size.height * (1 - (Double(schuld.bedarfMin) - Self.boden) / hoechst)
            ZStack(alignment: .topLeading) {
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(schuld.fenster) { n in
                        saeule(n, hoehe: geo.size.height, hoechst: hoechst)
                    }
                }
                Rectangle()
                    .fill(Color(.label).opacity(0.55))
                    .frame(height: 1)
                    .offset(y: linie)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Schlaf der letzten 14 Nächte gegen den Bedarf")
    }

    @ViewBuilder
    private func saeule(_ n: BandRechnung.SchuldNacht, hoehe: CGFloat, hoechst: Double) -> some View {
        if let m = n.schlafMin {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Color.accentColor.opacity(m >= schuld.bedarfMin ? 1 : 0.45))
                .frame(maxWidth: .infinity)
                .frame(height: max(3, hoehe * (Double(m) - Self.boden) / hoechst))
                .frame(maxHeight: .infinity, alignment: .bottom)
        } else {
            // Keine Messung: kleiner grauer Strich am Boden.
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(Color(.systemFill))
                .frame(maxWidth: .infinity)
                .frame(height: 3)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

// MARK: - Schlafbedarf

/// Schlafbedarf: von Hand einstellbar; mit „Aus meinen Nächten lernen“ übernimmt Scotty den Wert, sobald genug
/// Nächte da sind. Wer von Hand verstellt, schaltet das Lernen damit aus.
struct SchlafbedarfZeilen: View {
    @Environment(ScottyKern.self) private var kern

    var body: some View {
        let e = kern.einstellungen
        let g = kern.gelernterBedarf()
        VStack(alignment: .leading, spacing: 10) {
            WalzenFeld(titel: "Schlafbedarf", wert: UebersichtRechnung.dauerText(minuten: Double(e.schlafbedarfMinuten))) {
                Walzen.dauer(Binding(get: { e.schlafbedarfMinuten },
                                     set: { e.schlafbedarfLernen = false; e.schlafbedarfMinuten = max(360, $0) }))
            }
            .font(.subheadline.weight(.medium))
            Toggle(isOn: Binding(get: { e.schlafbedarfLernen },
                                 set: { e.schlafbedarfLernen = $0; if $0 { kern.schlafbedarfNachfuehren() } })) {
                Text("Aus meinen Nächten lernen")
                    .font(.subheadline)
            }
            Text(Self.erklaerung(g, lernt: e.schlafbedarfLernen))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    static func erklaerung(_ g: BandRechnung.GelernterBedarf, lernt: Bool) -> String {
        if let m = g.minuten {
            let wert = UebersichtRechnung.dauerText(minuten: Double(m))
            let grund = "Mittel der \(g.gute) Nächte mit guter Erholung, aus \(g.naechte) Nächten in vier Wochen"
            return lernt ? "Gelernt: \(wert) (\(grund)). Scotty passt den Wert nach jedem Abgleich an."
                         : "Scotty würde \(wert) schätzen (\(grund)). Du hast den Wert von Hand gesetzt."
        }
        let fehlt = "Bisher \(g.naechte) von \(BandRechnung.bedarfMindestNaechte) Nächten, davon \(g.gute) mit guter Erholung (nötig: \(BandRechnung.bedarfMindestGute))."
        return lernt ? "Lernt noch: \(fehlt) Bis dahin gilt der eingestellte Wert."
                     : "Lernen ist aus. \(fehlt)"
    }
}

// MARK: - Schlaf beenden

/// Morgens: Das Band zeichnet noch Schlaf auf. Ein Tipp beendet die Aufzeichnung und holt die Nacht ab.
struct SchlafBeendenZeile: View {
    let band: Band

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "moon.zzz")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(band.beendetSchlaf
                     ? "Das Band rechnet deine Nacht. Das dauert bis zu einer halben Minute."
                     : "Das Band zeichnet noch Schlaf auf. Deine Nacht kommt, sobald du sie beendest.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            Button {
                Task { await band.schlafBeenden() }
            } label: {
                HStack(spacing: 8) {
                    if band.beendetSchlaf {
                        ProgressView()
                    } else {
                        Image(systemName: "sun.max")
                    }
                    Text(band.beendetSchlaf ? "Nacht wird geholt" : "Ich bin wach")
                }
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(band.beendetSchlaf)
        }
    }
}
