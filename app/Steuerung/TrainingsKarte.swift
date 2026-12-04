import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

private let gruen = Color(red: 0.259, green: 0.745, blue: 0.451)

/// Trainings-Karte: Sperrbildschirm und Dynamic Island, solange eine Übung offen ist.
///
/// Zwei Knöpfe, die auch bei gesperrtem iPhone gehen (`LiveActivityIntent`): „Satz fertig“ trägt den Satz mit den
/// angezeigten Werten ein (die des letzten Satzes bzw. die Vorbelegung), „Nächste Übung“ schließt die Übung ab. Zahlen
/// ändern geht nur in der App: Ein Tipp auf die Karte öffnet Scotty bei der offenen Übung.
struct TrainingsKarte: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TrainingsKarteAttribute.self) { kontext in
            KartenInhalt(s: kontext.state, abgelaufen: kontext.isStale)
                .padding(16)
                .activityBackgroundTint(Color.black.opacity(0.8))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { kontext in
            let s = kontext.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(s.uebung).font(.headline).lineLimit(1).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    PausenUhr(seit: s.pauseSeit).font(.headline).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(KartenText.zeile(s)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        KartenKnoepfe(s: s)
                    }
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").foregroundStyle(gruen).accessibilityLabel("Training")
            } compactTrailing: {
                if let seit = s.pauseSeit {
                    Text(seit, style: .timer).monospacedDigit().frame(maxWidth: 44)
                } else {
                    Text(s.satz.map { "\($0)/\(s.saetze)" } ?? "✓").monospacedDigit()
                }
            } minimal: {
                Image(systemName: "dumbbell.fill").foregroundStyle(gruen).accessibilityLabel("Training")
            }
        }
    }
}

/// Texte der Karte (auch für VoiceOver).
enum KartenText {
    /// „Satz 2 von 4 · 40 kg × 10“, „Alle 4 Sätze geschafft“, „Fotografiere das nächste Gerät“.
    static func zeile(_ s: TrainingsKarteAttribute.ContentState) -> String {
        if s.istZwischen { return "Fotografiere das nächste Gerät" }
        if s.ausdauer == true { return "Dauer und Tempo trägst du in Scotty ein" }
        guard let satz = s.satz else { return "Alle \(s.saetze) Sätze geschafft" }
        var teile = ["Satz \(satz) von \(s.saetze)"]
        if let w = werte(s) { teile.append(w) }
        if let v = s.verbund, let a = s.andere { teile.append("\(v) mit \(a)") }
        return teile.joined(separator: " · ")
    }

    /// „40 kg × 10“, „Körpergewicht × 10“, „15 kg Hilfe × 8“.
    static func werte(_ s: TrainingsKarteAttribute.ContentState) -> String? {
        let wdh = s.wiederholungen.map { "× \($0)" }
        guard s.mitGewicht else { return wdh.map { "Körpergewicht \($0)" } }
        guard let g = s.gewichtKg else { return s.wiederholungen.map { "\($0) Wiederholungen" } }
        let gewicht = g == 0 ? "Körpergewicht" : "\(widgetZahl(g)) kg\(s.unterstuetzt ? " Hilfe" : "")"
        return [gewicht, wdh].compactMap { $0 }.joined(separator: " ")
    }

    /// Für VoiceOver: „40 Kilo, 10 Wiederholungen“.
    static func vorlesen(_ s: TrainingsKarteAttribute.ContentState) -> String? {
        var teile: [String] = []
        if s.mitGewicht, let g = s.gewichtKg { teile.append(g == 0 ? "Körpergewicht" : "\(widgetZahl(g)) Kilo\(s.unterstuetzt ? " Hilfe" : "")") }
        if let w = s.wiederholungen { teile.append("\(w) Wiederholungen") }
        return teile.isEmpty ? nil : teile.joined(separator: ", ")
    }
}

private struct PausenUhr: View {
    let seit: Date?

    var body: some View {
        if let seit {
            Text(seit, style: .timer)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 72, alignment: .trailing)
                .accessibilityLabel(Text("Pause seit \(seit, style: .relative)"))
        }
    }
}

private struct KartenInhalt: View {
    let s: TrainingsKarteAttribute.ContentState
    let abgelaufen: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.uebung).font(.headline).lineLimit(1)
                    Text(KartenText.zeile(s)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 6)
                PausenUhr(seit: s.pauseSeit).font(.title3.weight(.semibold))
            }
            if abgelaufen {
                Text("Übung ist abgelaufen. Öffne Scotty für die nächste.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                KartenKnoepfe(s: s)
            }
        }
        .foregroundStyle(.white)
    }
}

/// Die zwei Knöpfe: groß, ganze Fläche tippbar. Ohne offenen Satz bleibt nur „Nächste Übung“, zwischen zwei Übungen die
/// Kamera fürs nächste Gerät.
private struct KartenKnoepfe: View {
    let s: TrainingsKarteAttribute.ContentState

    var body: some View {
        HStack(spacing: 10) {
            if s.istZwischen {
                Button(intent: KameraTasteIntent()) {
                    KnopfBeschriftung(titel: "Gerät fotografieren", symbol: "camera.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(gruen)
                .foregroundStyle(.black)
            } else if s.satz != nil {
                Button(intent: KarteSatzIntent()) {
                    KnopfBeschriftung(titel: "Satz fertig", symbol: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .tint(gruen)
                .foregroundStyle(.black)
                .accessibilityValue(KartenText.vorlesen(s) ?? "")
                .accessibilityHint("Trägt den Satz mit diesen Werten ein")
                Button(intent: KarteNaechsteUebungIntent()) {
                    KnopfBeschriftung(titel: "Nächste Übung", symbol: "forward.fill")
                }
                .buttonStyle(.bordered)
                .tint(.white)
                .accessibilityHint("Schließt diese Übung ab")
            } else {
                Button(intent: KarteNaechsteUebungIntent()) {
                    KnopfBeschriftung(titel: "Nächste Übung", symbol: "forward.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(gruen)
                .foregroundStyle(.black)
                .accessibilityHint("Schließt diese Übung ab")
            }
        }
    }
}

private struct KnopfBeschriftung: View {
    let titel: String
    let symbol: String

    var body: some View {
        Label(titel, systemImage: symbol)
            .font(.body.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
    }
}
