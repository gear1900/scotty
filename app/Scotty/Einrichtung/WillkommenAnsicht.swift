import SwiftUI

/// Erster Start der Consumer-Fassung: drei Wege, keiner zwingt zum Einstellen.
/// - Einrichten (ca. 5 Minuten): Ziel und Körper (`StartAnsicht`), Supplements, danach Training und Geräte.
/// - Erst mal umsehen: die App mit Beispieldaten, oben ein Streifen „Jetzt einrichten“.
/// - Direkt loslegen: sofort los, fehlende Angaben zeigt „Heute“ als Hinweis.
struct WillkommenAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(\.dismiss) private var schliessen
    /// Einrichten gewählt (die Übersicht öffnet dann Ziele und danach die Geräte).
    let einrichten: () -> Void
    @Environment(\.dynamicTypeSize) private var schrift

    var body: some View {
        // Scrollt, sobald die Schrift größer ist als der Bildschirm (größte Schriftstufe, Stufe 4).
        ScrollView {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 24)
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "figure.strengthtraining.traditional")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text("Willkommen bei Scotty")
                    .font(.largeTitle.bold())
                Text("Fotografiere, was du isst und trainierst. Scotty rechnet den Rest, auf deinem iPhone, ohne Konto.")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
            Spacer(minLength: 24)
            VStack(spacing: 12) {
                weg(titel: "Einrichten", text: "Ziel, Körper, Supplements, Training, Geräte und auf Wunsch ein Trainingsplan. Etwa 5 Minuten.",
                    symbol: "slider.horizontal.3", haupt: true) {
                    schliessen()
                    einrichten()
                }
                weg(titel: "Erst mal umsehen", text: "Die App mit Beispieldaten ansehen. Nichts wird gespeichert.",
                    symbol: "eye") {
                    schliessen()
                    AppKern.shared.demoStarten()
                }
                weg(titel: "Direkt loslegen", text: "Gleich fotografieren. Den Rest stellst du ein, wann du willst.",
                    symbol: "bolt") {
                    direktLos()
                }
            }
            .padding(.horizontal, 20)
            Text("Alles lässt sich später unter „Ich“ ändern.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        }
        .frame(maxWidth: .infinity, minHeight: 0)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }

    private func weg(titel: String, text: String, symbol: String, haupt: Bool = false,
                     aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            HStack(alignment: .center, spacing: 14) {
                if !schrift.isAccessibilitySize {
                    Image(systemName: symbol)
                        .font(.title3.weight(.semibold))
                        .frame(width: 32)
                        .foregroundStyle(haupt ? Color.white : Color.accentColor)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(titel).font(.headline).fixedSize(horizontal: false, vertical: true)
                    Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(haupt ? Color.white.opacity(0.85) : Color.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    .foregroundStyle(haupt ? Color.white.opacity(0.85) : Color.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(haupt ? Color.white : Color.primary)
            .background(haupt ? Color.accentColor : Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint(text)
    }

    /// „Direkt loslegen“: merken, dass gefragt wurde (sonst käme die Frage bei jedem Öffnen wieder).
    private func direktLos() {
        var p = kern.einstellungen.profil
        if p.eingerichtet == nil {
            p.eingerichtet = Zeitgeber.jetzt
            kern.setzeProfil(p)
        }
        schliessen()
    }
}
