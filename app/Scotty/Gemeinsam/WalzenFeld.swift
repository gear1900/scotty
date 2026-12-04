import SwiftUI

/// Apple-typische Eingabe statt Plus/Minus: Zeile mit Wert, Tippen klappt eine Walze in der Zeile auf
/// (wie Datum/Uhrzeit in Kalender und Einstellungen). Nochmal tippen klappt zu.
struct WalzenFeld<Inhalt: View>: View {
    let titel: String
    let wert: String
    /// Gemeinsamer Zustand mehrerer Felder: immer nur eine Walze offen (`nil` = jedes Feld für sich).
    var aktiv: Binding<String?>?
    @ViewBuilder let walze: () -> Inhalt
    @State private var eigenOffen = false

    init(titel: String, wert: String, aktiv: Binding<String?>? = nil, @ViewBuilder walze: @escaping () -> Inhalt) {
        self.titel = titel
        self.wert = wert
        self.aktiv = aktiv
        self.walze = walze
    }

    private var offen: Bool { aktiv.map { $0.wrappedValue == titel } ?? eigenOffen }

    private func umschalten() {
        // Tastatur zu, sobald eine Walze angetippt wird.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        if let aktiv {
            aktiv.wrappedValue = aktiv.wrappedValue == titel ? nil : titel
        } else {
            eigenOffen.toggle()
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.snappy) { umschalten() }
            } label: {
                LabeledContent(titel) {
                    Text(wert)
                        .foregroundStyle(offen ? Color.accentColor : Color.secondary)
                        .monospacedDigit()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(minHeight: 44)
            .accessibilityHint(offen ? "Auswahl schließen" : "Zum Ändern tippen")
            if offen {
                walze()
                    .frame(height: 170)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

/// Fertige Walzen für Körperdaten und Schlaf.
enum Walzen {
    /// Größe in cm (120–230).
    static func groesse(_ wert: Binding<Int>) -> some View {
        Picker("Größe", selection: wert) {
            ForEach(120...230, id: \.self) { Text("\($0) cm").tag($0) }
        }
        .pickerStyle(.wheel)
        .labelsHidden()
        .onAppear { wert.wrappedValue = wert.wrappedValue }   // sichtbarer Vorschlag gilt ab dem Aufklappen
    }

    /// Jahr (z. B. Geburtsjahr).
    static func jahr(_ wert: Binding<Int>, bereich: ClosedRange<Int>) -> some View {
        Picker("Jahr", selection: wert) {
            ForEach(Array(bereich.reversed()), id: \.self) { Text(String($0)).tag($0) }
        }
        .pickerStyle(.wheel)
        .labelsHidden()
        .onAppear { wert.wrappedValue = wert.wrappedValue }
    }

    /// Gewicht in ganzen kg (Entscheid 26.11.): genauer kommt es später von der Waage.
    static func gewicht(_ wert: Binding<Double>) -> some View {
        Picker("Gewicht", selection: Binding<Int>(get: { Int(wert.wrappedValue.rounded()) },
                                                  set: { wert.wrappedValue = Double($0) })) {
            ForEach(35...250, id: \.self) { Text("\($0) kg").tag($0) }
        }
        .pickerStyle(.wheel)
        .labelsHidden()
        .onAppear { wert.wrappedValue = wert.wrappedValue.rounded() }
    }

    /// Dauer in Minuten als Stunden und Viertelstunden (z. B. Schlafbedarf 6:00–10:00).
    static func dauer(_ minuten: Binding<Int>, stunden: ClosedRange<Int> = 6...10) -> some View {
        let h = Binding<Int>(get: { minuten.wrappedValue / 60 },
                             set: { minuten.wrappedValue = min(stunden.upperBound * 60, $0 * 60 + minuten.wrappedValue % 60) })
        let m = Binding<Int>(get: { (minuten.wrappedValue % 60) / 15 * 15 },
                             set: { minuten.wrappedValue = min(stunden.upperBound * 60, minuten.wrappedValue / 60 * 60 + $0) })
        return HStack(spacing: 0) {
            Picker("Stunden", selection: h) {
                ForEach(Array(stunden), id: \.self) { Text("\($0) h").tag($0) }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            Picker("Minuten", selection: m) {
                ForEach([0, 15, 30, 45], id: \.self) { Text("\($0) min").tag($0) }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
        }
    }
}
