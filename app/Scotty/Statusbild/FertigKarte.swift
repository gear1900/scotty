import SwiftUI

/// Fertig-Meldung nach dem Wiegen: Gewicht groß, Änderung zum Vortag, die Körperwerte der Waage.
struct FertigKarte: View {
    let messung: WaagenMessung?
    let vortag: Double?
    let gesichert: Bool
    let schliessen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("Fertig").font(.headline)
                Spacer()
                Button(action: schliessen) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Meldung schließen")
            }
            if let m = messung {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(Zahlformat.fest(m.gewichtKg, stellen: 1)) kg")
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    if let t = Self.aenderung(m.gewichtKg, vortag) {
                        Text(t).font(.subheadline).foregroundStyle(.white.opacity(0.7))
                    }
                }
                let werte = Self.werte(m)
                if werte.isEmpty {
                    Text("Ohne Körperwerte – barfuß stehen und die Griffe bis zum Ende halten.")
                        .font(.footnote).foregroundStyle(.white.opacity(0.7))
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                              alignment: .leading, spacing: 4) {
                        ForEach(werte, id: \.0) { name, wert in
                            Text("\(name) \(wert)").font(.footnote).foregroundStyle(.white.opacity(0.85))
                        }
                    }
                }
            } else {
                Text("Die Waage hat nichts geschickt.").font(.footnote).foregroundStyle(.white.opacity(0.7))
            }
            if gesichert {
                Label("Statusbild gesichert", systemImage: "photo").font(.caption).foregroundStyle(.white.opacity(0.7))
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.black.opacity(0.82)))
        .accessibilityElement(children: .combine)
    }

    static func aenderung(_ kg: Double, _ vortag: Double?) -> String? {
        guard let vortag else { return nil }
        let d = kg - vortag
        let zeichen = d > 0.04 ? "+" : (d < -0.04 ? "−" : "±")
        return "\(zeichen)\(Zahlformat.fest(abs(d), stellen: 1)) kg zum letzten Tag"
    }

    static func werte(_ m: WaagenMessung) -> [(String, String)] {
        var w: [(String, String)] = []
        if let f = m.koerperfett { w.append(("Fett", "\(Zahlformat.fest(f, stellen: 1)) %")) }
        if let s = m.skelettmuskelProzent { w.append(("Muskel", "\(Zahlformat.fest(s, stellen: 1)) %")) }
        if let v = m.viszeralfett { w.append(("Viszeral", "\(v)")) }
        return w
    }
}
