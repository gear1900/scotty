import SwiftUI

/// Ich › Geräte › „Andere Uhr“ (Spur A): Amazfit, Garmin, Apple Watch über Apple Health. Kurze Anleitung, was zuletzt
/// ankam, und der Weg zur Freigabe. Scotty nimmt, was die Uhr nach Health schreibt, so als käme es vom Band.
struct UhrAbschnitt: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(\.openURL) private var oeffneURL
    @State private var liest = false

    var body: some View {
        let g = kern.gesundheit
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.titel(kern))
                    .font(.body.weight(.medium))
                Text(Self.text(kern))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            switch g.zustand {
            case .nichtVerbunden:
                Button {
                    Task { await kern.gesundheitVerbinden() }
                } label: {
                    HStack(spacing: 10) {
                        if g.verbindet { ProgressView() } else { Image(systemName: "link") }
                        Text(g.verbindet ? "Wird verbunden …" : "Apple Health erlauben")
                    }
                    .frame(minHeight: 44)
                }
                .disabled(g.verbindet)
            case .verbunden:
                if g.neueFreigaben {
                    Button {
                        Task {
                            await kern.gesundheitVerbinden()
                            await g.zustandPruefen()
                        }
                    } label: {
                        HStack(spacing: 10) {
                            if g.verbindet { ProgressView() } else { Image(systemName: "heart.text.square") }
                            Text(g.verbindet ? "Wird verbunden …" : "Puls und Workouts erlauben")
                        }
                        .frame(minHeight: 44)
                    }
                    .disabled(g.verbindet)
                }
                Button {
                    Task {
                        liest = true
                        await g.aktualisieren(ort: kern.ort, erzwingen: true)
                        liest = false
                    }
                } label: {
                    HStack(spacing: 10) {
                        if liest { ProgressView() } else { Image(systemName: "arrow.clockwise") }
                        Text(liest ? "Wird gelesen …" : "Jetzt lesen")
                    }
                    .frame(minHeight: 44)
                }
                .disabled(liest)
                Button {
                    if let url = URL(string: "x-apple-health://") { oeffneURL(url) }
                } label: {
                    Label("Freigaben in der Health-App ändern", systemImage: "arrow.up.forward.app")
                        .frame(minHeight: 44)
                }
            case .nichtVerfuegbar:
                EmptyView()
            }
        } header: {
            Text("Andere Uhr über Apple Health")
        }

        Section {
            zeile("Amazfit", "In der Zepp-App unter Profil › Apple Health verbinden und dort alles freigeben.")
            zeile("Garmin", "In Garmin Connect unter Einstellungen › Verbundene Apps › Apple Health.")
            zeile("Apple Watch", "Nichts zu tun, sie schreibt von selbst nach Health.")
            zeile("Danach", "In Scotty Apple Health erlauben, vor allem Puls, Schlaf und Workouts.")
        } header: {
            Text("So geht’s")
        } footer: {
            Text("Scotty nimmt Puls im Training, Nachtpuls, Schlafphasen und Workouts aus Health, solange kein Polar Loop gekoppelt ist. Was deine Uhr nicht nach Health schreibt, fehlt hier.")
        }
    }

    private func zeile(_ wer: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(wer)
                .font(.subheadline.weight(.semibold))
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    @MainActor
    static func titel(_ kern: ScottyKern) -> String {
        switch kern.gesundheit.zustand {
        case .verbunden: kern.uhrStatus() == nil ? "Noch nichts angekommen" : "Kommt an"
        case .nichtVerbunden: "Apple Health noch nicht erlaubt"
        case .nichtVerfuegbar: "Auf diesem Gerät nicht verfügbar"
        }
    }

    @MainActor
    static func text(_ kern: ScottyKern) -> String {
        switch kern.gesundheit.zustand {
        case .verbunden:
            kern.uhrStatus() ?? "Aus Health kam noch kein Puls, Schlaf oder Workout. Schreibt deine Uhr nach Health?"
        case .nichtVerbunden:
            "Tippe auf „Apple Health erlauben“. Das iPhone fragt dann, welche Werte Scotty lesen darf."
        case .nichtVerfuegbar:
            "Dieses Gerät hat keine Health-App."
        }
    }

    /// Kurzform für die Geräte-Liste: „Puls zuletzt 21:40“, „noch nichts angekommen“ …
    @MainActor
    static func kurz(_ kern: ScottyKern) -> String {
        switch kern.gesundheit.zustand {
        case .verbunden:
            kern.uhrStatus().map { String($0.split(separator: "·").first ?? "").trimmingCharacters(in: .whitespaces) }
                ?? "noch nichts angekommen"
        case .nichtVerbunden: "Health nicht erlaubt"
        case .nichtVerfuegbar: "nicht verfügbar"
        }
    }

    /// Kommt schon etwas aus Health an?
    @MainActor
    static func kommtAn(_ kern: ScottyKern) -> Bool {
        kern.gesundheit.zustand == .verbunden && kern.uhrStatus() != nil
    }
}
