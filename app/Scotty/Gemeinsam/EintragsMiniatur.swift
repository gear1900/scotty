import SwiftUI

/// Miniatur eines Eintrags: das Foto, bei Text-Einträgen („Nur Text“, ohne Foto) ein ruhiges Text-Symbol
/// auf grauer Fläche in derselben Größe – so bleiben Listen und Karten gleich ausgerichtet.
struct EintragsMiniatur: View {
    let eintrag: Eintrag
    var kante: CGFloat = 56
    var eckenradius: CGFloat = 8
    @Environment(ScottyKern.self) private var kern

    var body: some View {
        if eintrag.istNurText {
            ZStack {
                Rectangle().fill(Color(.tertiarySystemFill))
                Image(systemName: "text.alignleft")
                    .font(.system(size: kante * 0.36, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(width: kante, height: kante)
            .clipShape(RoundedRectangle(cornerRadius: eckenradius, style: .continuous))
            .accessibilityLabel("Ohne Foto")
        } else {
            FotoVorschau(url: kern.fotoURL(fuer: eintrag.id), kante: kante, eckenradius: eckenradius)
        }
    }
}

/// Wie `EintragsMiniatur`, wenn nur die id bekannt ist (unbekannte id → Foto-Platzhalter).
struct EintragsMiniaturNachId: View {
    let id: String
    var kante: CGFloat = 56
    var eckenradius: CGFloat = 8
    @Environment(ScottyKern.self) private var kern

    var body: some View {
        if let e = kern.speicher.eintrag(id) {
            EintragsMiniatur(eintrag: e, kante: kante, eckenradius: eckenradius)
        } else {
            FotoVorschau(url: kern.fotoURL(fuer: id), kante: kante, eckenradius: eckenradius)
        }
    }
}
