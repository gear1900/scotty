import SwiftUI

// Bausteine der neuen Übersicht: Auf der ersten Ebene steht je Thema eine Zahl, ein Wort und höchstens eine kleine
// Grafik. Die Grafik im Großen steht auf der Detailseite, die ganze Erklärung im Blatt „So rechnet Scotty“.

/// Farbe für Hinweise, die Aufmerksamkeit wollen, ohne Alarm zu sein (hell dunkles Orange, dunkel helles).
extension Color {
    static let scottyHinweis = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 1.0, green: 0.70, blue: 0.25, alpha: 1)
        : UIColor(red: 0.56, green: 0.34, blue: 0.0, alpha: 1) })
}

/// Wie ein Wert zu lesen ist. Bestimmt die Farbe des Worts unter der Zahl.
enum KachelLage {
    case gut, offen, hinweis, neutral

    var farbe: Color {
        switch self {
        case .gut: .accentColor
        case .hinweis: .scottyHinweis
        case .offen, .neutral: .secondary
        }
    }
}

/// Einer der drei Leitwerte auf „Heute“: Ring, in der Mitte Zahl oder Symbol, darunter Name und Wort.
struct LeitRing: View {
    /// Wächst mit der Schrift (bis 150 pt), damit die Zahl in der Mitte lesbar bleibt.
    @ScaledMetric(relativeTo: .title3) private var ringGroesse: CGFloat = 84
    let titel: String
    let wort: String
    var lage: KachelLage = .gut
    let anteil: Double
    var mitte: String?
    var symbol: String?
    /// Füllung in der Hinweisfarbe (z. B. über dem Kalorienlimit).
    var warnt = false

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(Color(.systemFill), lineWidth: 8)
                Circle()
                    .trim(from: 0, to: max(0.001, min(1, anteil)))
                    .stroke(warnt ? Color.scottyHinweis : Color.accentColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .opacity(anteil > 0 ? 1 : 0)
                if let mitte {
                    Text(mitte)
                        .font(.system(.title3, design: .rounded).weight(.bold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.4)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                } else if let symbol {
                    Image(systemName: symbol)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(lage == .neutral ? Color.secondary : Color.primary)
                }
            }
            .frame(width: min(ringGroesse, 150), height: min(ringGroesse, 150))
            VStack(spacing: 1) {
                Text(titel)
                    .font(.subheadline.weight(.semibold))
                Text(wort)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(lage.farbe)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(titel)
        .accessibilityValue(wort)
        .accessibilityAddTraits(.isButton)
    }
}

/// Kopfzeile einer Kachel: kleines Etikett, rechts optional ein Chevron.
struct KachelEtikett: View {
    let text: String
    var chevron = false

    var body: some View {
        HStack(spacing: 6) {
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Kachel mit Etikett, Zahl, Wort und optional einer kleinen Grafik. Ganze Fläche tippbar.
struct Kachel<Grafik: View>: View {
    let etikett: String
    let wert: String
    var einheit: String?
    var wort: String?
    var lage: KachelLage = .neutral
    var gross = false
    var aktion: (() -> Void)?
    @ViewBuilder var grafik: () -> Grafik

    var body: some View {
        if let aktion {
            Button(action: aktion) { inhalt }
                .buttonStyle(KachelKnopfStil())
        } else {
            inhalt.karte()
        }
    }

    private var inhalt: some View {
        VStack(alignment: .leading, spacing: 4) {
            KachelEtikett(text: etikett, chevron: aktion != nil)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(wert)
                    .font(.system(gross ? .largeTitle : .title2, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let einheit {
                    Text(einheit)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            if let wort {
                Text(wort)
                    .font(.footnote.weight(lage == .neutral ? .regular : .semibold))
                    .foregroundStyle(lage.farbe)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            grafik()
                .padding(.top, 6)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(etikett)
        .accessibilityValue([wert, einheit, wort].compactMap { $0 }.joined(separator: " "))
    }
}

extension Kachel where Grafik == EmptyView {
    init(etikett: String, wert: String, einheit: String? = nil, wort: String? = nil, lage: KachelLage = .neutral,
         gross: Bool = false, aktion: (() -> Void)? = nil) {
        self.init(etikett: etikett, wert: wert, einheit: einheit, wort: wort, lage: lage, gross: gross, aktion: aktion) {
            EmptyView()
        }
    }
}

/// Karte als Knopf: beim Drücken leicht abgedunkelt (sofort sichtbare Rückmeldung).
struct KachelKnopfStil: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .karte()
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Kleine Marke für die Datenlage: „14 von 14 Nächten“ (grün) bzw. „lernt noch · 2 von 7“ (grau).
struct ReifeMarke: View {
    let text: String
    let reif: Bool

    init(_ reife: AnalyseReife) {
        text = reife.reif ? reife.text : "lernt noch · \(reife.text)"
        reif = reife.reif
    }

    init(text: String, reif: Bool) {
        self.text = text
        self.reif = reif
    }

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(reif ? Color.accentColor : Color.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(reif ? Color.accentColor.opacity(0.15) : Color(.tertiarySystemFill)))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

/// Eine Analyse als eine Zeile: Marke zur Datenlage und der wichtigste Satz. Führt zur Seite „Analysen“.
struct ErkenntnisKarte: View {
    let analyse: Analyse
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("Erkenntnis")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        ReifeMarke(analyse.reife)
                    }
                    Text(analyse.reife.reif ? (analyse.zeilen.first ?? analyse.titel) : analyse.titel)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(KachelKnopfStil())
        .accessibilityHint("Öffnet die Analysen")
    }
}

/// Kleine Säulen ohne Achsen: eine Säule je Wert, die letzte kräftig, optional eine gestrichelte Ziellinie.
struct MiniSaeulen: View {
    let werte: [Double]
    var linie: Double?
    var hoehe: CGFloat = 44

    var body: some View {
        let oben = max(werte.max() ?? 1, linie ?? 0, 0.0001)
        GeometryReader { geo in
            let n = max(1, werte.count)
            let abstand: CGFloat = n > 10 ? 2 : 4
            let breite = max(2, (geo.size.width - abstand * CGFloat(n - 1)) / CGFloat(n))
            ZStack(alignment: .bottomLeading) {
                HStack(alignment: .bottom, spacing: abstand) {
                    ForEach(Array(werte.enumerated()), id: \.offset) { i, w in
                        RoundedRectangle(cornerRadius: min(3, breite / 2), style: .continuous)
                            .fill(Color.accentColor.opacity(i == werte.count - 1 ? 1 : 0.5))
                            .frame(width: breite, height: max(2, geo.size.height * w / oben))
                    }
                }
                if let linie {
                    Path { p in
                        let y = geo.size.height * (1 - linie / oben)
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: geo.size.width, y: y))
                    }
                    .stroke(Color.secondary, style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }
            }
        }
        .frame(height: hoehe)
        .accessibilityHidden(true)
    }
}

/// Kleine Linie ohne Achsen (Gewicht, Puls).
struct MiniLinie: View {
    let werte: [Double]
    var hoehe: CGFloat = 40

    var body: some View {
        GeometryReader { geo in
            if werte.count >= 2, let lo = werte.min(), let hi = werte.max() {
                let spanne = max(hi - lo, 0.0001)
                Path { p in
                    for (i, w) in werte.enumerated() {
                        let x = geo.size.width * CGFloat(i) / CGFloat(werte.count - 1)
                        let y = 2 + (geo.size.height - 4) * (1 - CGFloat((w - lo) / spanne))
                        if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                    }
                }
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(height: hoehe)
        .accessibilityHidden(true)
    }
}

/// Schalter „Heute | Verlauf“ oben in den Bereichen Körper und Essen.
struct BereichSchalter: View {
    @Binding var verlauf: Bool

    var body: some View {
        Picker("Ansicht", selection: $verlauf) {
            Text("Heute").tag(false)
            Text("Verlauf").tag(true)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .background(Color(.systemGroupedBackground))
    }
}

/// Zeile, die das Blatt „So rechnet Scotty“ öffnet. Dorthin gehört alles, was erklärt, statt etwas zu zeigen.
struct RechnungsZeile: View {
    let titel: String
    let abschnitte: [RechnungsAbschnitt]
    @State private var offen = false

    init(_ titel: String = "So rechnet Scotty", abschnitte: [RechnungsAbschnitt]) {
        self.titel = titel
        self.abschnitte = abschnitte
    }

    var body: some View {
        Button {
            offen = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "info.circle")
                    .foregroundStyle(Color.accentColor)
                Text(titel)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(KachelKnopfStil())
        .sheet(isPresented: $offen) {
            RechnungsBlatt(titel: titel, abschnitte: abschnitte)
        }
    }
}

struct RechnungsAbschnitt: Identifiable, Hashable {
    var titel: String
    var text: String
    var marke: String?
    var id: String { titel }
}

/// Das Blatt mit der ganzen Erklärung (Ebene 3).
struct RechnungsBlatt: View {
    let titel: String
    let abschnitte: [RechnungsAbschnitt]
    @Environment(\.dismiss) private var schliessen

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(abschnitte) { a in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text(a.titel)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                if let marke = a.marke { ReifeMarke(text: marke, reif: false) }
                            }
                            Text(a.text)
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle(titel)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { schliessen() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
