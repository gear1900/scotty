import SwiftUI

/// Werte nebeneinander (Eiweiß · Kohlenhydrate · Fett, Schlafschuld · HRV · Nachtpuls), in den Bedienhilfe-Schriftgrößen
/// untereinander: Dort passen drei Spalten nicht mehr, Zahlen würden mitten im Wert umbrechen (Stufe 4).
struct WerteReihe<Inhalt: View>: View {
    var abstand: CGFloat = 8
    @ViewBuilder var inhalt: () -> Inhalt
    @Environment(\.dynamicTypeSize) private var schrift

    var body: some View {
        let layout = schrift.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: abstand + 4))
            : AnyLayout(HStackLayout(alignment: .top, spacing: abstand))
        layout { inhalt() }
    }
}
