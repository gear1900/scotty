import SwiftUI

/// Gefüllter Knopf in der Akzentfarbe (Primäraktion). Text in der Hintergrundfarbe:
/// hell weiß auf Dunkelgrün, dunkel schwarz auf Hellgrün – in beiden Modi gut lesbar.
struct AkzentKnopfStil: ButtonStyle {
    var volleBreite = false
    var hoehe: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        AkzentKnopfInhalt(configuration: configuration, volleBreite: volleBreite, hoehe: hoehe)
    }

    private struct AkzentKnopfInhalt: View {
        let configuration: Configuration
        let volleBreite: Bool
        let hoehe: CGFloat
        @Environment(\.isEnabled) private var aktiv

        var body: some View {
            configuration.label
                .font(volleBreite ? .body.weight(.semibold) : .subheadline.weight(.semibold))
                .lineLimit(volleBreite ? 3 : 1)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, volleBreite ? 6 : 0)
                .frame(maxWidth: volleBreite ? .infinity : nil, minHeight: hoehe)
                .foregroundStyle(aktiv ? Color(.systemBackground) : Color(.secondaryLabel))
                .background(
                    RoundedRectangle(cornerRadius: volleBreite ? 14 : 12, style: .continuous)
                        .fill(aktiv ? Color.accentColor : Color(.tertiarySystemFill))
                )
                .opacity(configuration.isPressed ? 0.75 : 1)
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

/// Ruhiger Zweitknopf (graue Fläche).
struct FlaechenKnopfStil: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .foregroundStyle(Color.primary)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.tertiarySystemFill)))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Deckende Karte (über dem Sucher und in Sheets).
struct KartenHintergrund: ViewModifier {
    var farbe = Color(.systemBackground)
    func body(content: Content) -> some View {
        content.background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(farbe))
    }
}

extension View {
    /// Standard: hell weiß, dunkel Dunkelgrau (hebt sich auch über Schwarz ab).
    func karte(_ farbe: Color = Color(.secondarySystemGroupedBackground)) -> some View {
        modifier(KartenHintergrund(farbe: farbe))
    }
}
