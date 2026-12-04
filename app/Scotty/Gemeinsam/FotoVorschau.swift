import SwiftUI

/// Quadratisches Vorschaubild eines Eintrags-Fotos (lädt im Hintergrund, zeigt bis dahin eine ruhige Fläche).
struct FotoVorschau: View {
    let url: URL
    var kante: CGFloat = 56
    var eckenradius: CGFloat = 8

    @State private var bild: CGImage?
    @Environment(\.displayScale) private var skala

    var body: some View {
        ZStack {
            Rectangle().fill(Color(.secondarySystemFill))
            if let bild {
                Image(decorative: bild, scale: 1)
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: kante, height: kante)
        .clipShape(RoundedRectangle(cornerRadius: eckenradius, style: .continuous))
        .task(id: url) {
            let pixel = Int(kante * skala)
            let u = url
            bild = await Task.detached(priority: .utility) { Bildverkleinerung.vorschau(von: u, kante: pixel) }.value
        }
    }
}
