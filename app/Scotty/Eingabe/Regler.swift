import SwiftUI

/// Plus-/Minus-Taste: kurzer Tipp = ein Schritt, gedrückt halten = wiederholen (wird schneller).
/// Gebaut als echter Button (zuverlässig in ScrollViews, Scrollen bricht den Druck ab); der Druckzustand
/// kommt aus dem ButtonStyle.
struct WiederholTaste: View {
    let symbol: String
    let beschriftung: String
    var groesse: CGFloat = 64
    var aktiv = true
    let schritt: () -> Void

    @State private var wiederholt = false
    @State private var aufgabe: Task<Void, Never>?
    @State private var zaehler = 0

    var body: some View {
        Button {
            // Nach einer Wiederholung zählt das Loslassen nicht noch einmal.
            if wiederholt {
                wiederholt = false
                return
            }
            ausfuehren()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: groesse * 0.38, weight: .semibold))
                .frame(width: groesse, height: groesse)
                .contentShape(Circle())
        }
        .buttonStyle(WiederholStil(aktiv: aktiv) { gedrueckt in
            gedrueckt ? beginnen() : aufhoeren()
        })
        .disabled(!aktiv)
        .sensoryFeedback(.selection, trigger: zaehler)
        .accessibilityLabel(beschriftung)
    }

    private func ausfuehren() {
        schritt()
        zaehler += 1
    }

    private func beginnen() {
        wiederholt = false
        aufgabe?.cancel()
        aufgabe = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(420)) } catch { return }
            wiederholt = true
            var n = 0
            while !Task.isCancelled {
                ausfuehren()
                n += 1
                let pause = n < 8 ? 150 : (n < 25 ? 80 : 45)
                do { try await Task.sleep(for: .milliseconds(pause)) } catch { return }
            }
        }
    }

    private func aufhoeren() {
        aufgabe?.cancel()
        aufgabe = nil
    }

    private struct WiederholStil: ButtonStyle {
        let aktiv: Bool
        let druck: (Bool) -> Void

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .foregroundStyle(aktiv ? Color.primary : Color(.tertiaryLabel))
                .background(Circle().fill(configuration.isPressed ? Color(.systemFill) : Color(.tertiarySystemFill)))
                .scaleEffect(configuration.isPressed ? 0.92 : 1)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
                .onChange(of: configuration.isPressed) { _, gedrueckt in druck(gedrueckt) }
        }
    }
}

/// Großer Zahlregler: Titel, Wert in groß, links Minus, rechts Plus.
struct Zahlregler: View {
    let titel: String
    let wert: String
    let einheit: String
    var hinweis: String?
    let minusAktiv: Bool
    let plusAktiv: Bool
    let minus: () -> Void
    let plus: () -> Void
    var wertAntippen: (() -> Void)?

    var body: some View {
        VStack(spacing: 6) {
            Text(titel)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 12) {
                WiederholTaste(symbol: "minus", beschriftung: "\(titel) verringern", aktiv: minusAktiv, schritt: minus)
                Spacer(minLength: 0)
                wertAnzeige
                Spacer(minLength: 0)
                WiederholTaste(symbol: "plus", beschriftung: "\(titel) erhöhen", aktiv: plusAktiv, schritt: plus)
            }
        }
        .padding(14)
        .karte(Color(.secondarySystemGroupedBackground))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var wertAnzeige: some View {
        let inhalt = VStack(spacing: 0) {
            Text(wert)
                .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(hinweis ?? einheit)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(minWidth: 96, minHeight: 64)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(titel): \(wert) \(einheit)")

        if let wertAntippen {
            Button(action: wertAntippen) { inhalt.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityHint("Doppeltippen, um den Wert einzutippen")
        } else {
            inhalt
        }
    }
}

/// Kleiner Regler für eine Zeile in „Sätze einzeln“.
struct KleinRegler: View {
    let wert: String
    let einheit: String
    let beschriftung: String
    let minusAktiv: Bool
    let minus: () -> Void
    let plus: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            WiederholTaste(symbol: "minus", beschriftung: "\(beschriftung) verringern", groesse: 44, aktiv: minusAktiv,
                           schritt: minus)
            VStack(spacing: -2) {
                Text(wert)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(einheit)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(minWidth: 46)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(beschriftung): \(wert) \(einheit)")
            WiederholTaste(symbol: "plus", beschriftung: "\(beschriftung) erhöhen", groesse: 44, schritt: plus)
        }
    }
}
