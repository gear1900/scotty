import Charts
import SwiftUI

// Finger auf ein Diagramm: senkrechte Linie am nächsten Punkt und eine kleine Marke mit Zeit und Wert.
// Jedes Diagramm hält dafür ein `@State var auswahl: Date?` und bekommt `.chartXSelection(value: $auswahl)`.

/// Linie und Marke am gewählten Punkt.
struct AuswahlMarke: ChartContent {
    let x: Date
    var einheit: Calendar.Component?
    let titel: String
    let wert: String

    var body: some ChartContent {
        marke
            .foregroundStyle(Color.primary.opacity(0.55))
            .lineStyle(StrokeStyle(lineWidth: 1))
            .annotation(position: .top, spacing: 2,
                        overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                AuswahlBlase(titel: titel, wert: wert)
            }
    }

    private var marke: RuleMark {
        if let einheit { RuleMark(x: .value("Auswahl", x, unit: einheit)) } else { RuleMark(x: .value("Auswahl", x)) }
    }
}

struct AuswahlBlase: View {
    let titel: String
    let wert: String

    var body: some View {
        VStack(spacing: 1) {
            Text(titel)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(wert)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(.tertiarySystemBackground)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color(.separator), lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }
}

enum DiagrammAuswahl {
    /// Der Punkt, dessen Zeit der Auswahl am nächsten liegt. `mitte`: bei Tageswerten liegt der Balken in der
    /// Mitte des Tages, nicht um Mitternacht.
    static func naechster<P>(_ punkte: [P], zu auswahl: Date?, mitte: TimeInterval = 0, zeit: (P) -> Date) -> P? {
        guard let auswahl else { return nil }
        return punkte.min { a, b in
            abs(zeit(a).addingTimeInterval(mitte).timeIntervalSince(auswahl))
                < abs(zeit(b).addingTimeInterval(mitte).timeIntervalSince(auswahl))
        }
    }
}
