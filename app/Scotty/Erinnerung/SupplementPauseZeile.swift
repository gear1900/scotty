import SwiftUI

/// „Erinnerungen aussetzen …“ unter den Supplements (F16): die Dauer aus einem kurzen Menü. Solange die Pause gilt,
/// steht dort, ab wann Scotty wieder erinnert, mit „Wieder erinnern“.
struct SupplementPauseZeile: View {
    @Environment(ScottyKern.self) private var kern

    /// Ein Satz unter der Zeile und im Dialog nach „Aussetzen …“ in der Mitteilung.
    static let hinweis = "Ausgesetzte Tage zählen nicht als vergessen."

    var body: some View {
        if let text = kern.supplementPauseText() {
            // Knopf unter dem Satz: daneben brach „Ausgesetzt, morgen um 08:00 wieder“ mitten im Wort um.
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    Image(systemName: "pause.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    Text(text)
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                Button("Wieder erinnern") { kern.supplementAussetzen(bis: nil) }
                    .font(.subheadline.weight(.semibold))
                    .padding(.leading, 40)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: 52)
        } else {
            Menu {
                SupplementPauseAuswahl()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "pause.circle")
                        .font(.title3)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    Text("Erinnerungen aussetzen …")
                        .font(.body)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
        }
    }
}

/// Die Dauern zum Aussetzen (`SupplementPause.auswahl`), im Menü der Seite und im Dialog nach der Mitteilung.
struct SupplementPauseAuswahl: View {
    @Environment(ScottyKern.self) private var kern

    var body: some View {
        ForEach(SupplementPause.auswahl(jetzt: Zeitgeber.jetzt, kalender: .current)) { w in
            Button(w.titel) { kern.supplementAussetzen(bis: w.bisTag) }
        }
    }
}
