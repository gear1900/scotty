import SwiftUI

/// Die drei Arten der Schnellkamera, wie in Apples Kamera als Textzeile unter dem Sucher.
/// „Foto“ ist der Normalfall; Scotty startet immer dort.
enum KameraModus: String, CaseIterable, Identifiable {
    case training, foto, status

    var id: String { rawValue }

    var titel: String {
        switch self {
        case .training: "Training"
        case .foto: "Foto"
        case .status: "Status"
        }
    }

    /// Nachbar beim Wischen (links = vorheriger, rechts = nächster).
    func nachbar(_ richtung: Int) -> KameraModus {
        let alle = Self.allCases
        let i = (alle.firstIndex(of: self) ?? 1) + richtung
        return alle[max(0, min(alle.count - 1, i))]
    }
}

/// Textzeile „Training · Foto · Status“. Antippen oder im Sucher waagerecht wischen wechselt.
struct ModusLeiste: View {
    @Binding var modus: KameraModus

    var body: some View {
        HStack(spacing: 22) {
            ForEach(KameraModus.allCases) { m in
                Button {
                    withAnimation(.snappy) { modus = m }
                } label: {
                    Text(m.titel)
                        .font(.footnote.weight(m == modus ? .semibold : .regular))
                        .foregroundStyle(m == modus ? Color.yellow : Color.white.opacity(0.75))
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(m == modus ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: modus)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Kamera-Modus")
    }
}

extension View {
    /// Waagerechtes Wischen wechselt den Modus (senkrechtes bleibt frei).
    func modusWischen(_ modus: Binding<KameraModus>) -> some View {
        simultaneousGesture(
            DragGesture(minimumDistance: 40)
                .onEnded { g in
                    guard abs(g.translation.width) > 2 * abs(g.translation.height) else { return }
                    withAnimation(.snappy) { modus.wrappedValue = modus.wrappedValue.nachbar(g.translation.width < 0 ? 1 : -1) }
                }
        )
    }
}
