import SwiftUI

/// „Direkt loslegen“: Statt Pflichtfeldern zeigt „Heute“ immer nur den einen wichtigsten fehlenden Schritt,
/// mit Grund und Knopf. Jeder Hinweis lässt sich wegtippen und kommt dann nicht wieder.
struct EinrichtungsHinweis: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(UebersichtZustand.self) private var zustand
    @State private var weg: Set<String> = []
    @Environment(\.dynamicTypeSize) private var schrift

    struct Hinweis {
        let schluessel: String
        let symbol: String
        let titel: String
        let text: String
        let knopf: String
    }

    var body: some View {
        if let h = aktueller {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    // Große Schrift: ohne Symbol, sonst bricht der Titel mitten im Wort um.
                    if !schrift.isAccessibilitySize {
                        Image(systemName: h.symbol).foregroundStyle(.tint).accessibilityHidden(true)
                    }
                    Text(h.titel).font(.headline)
                    Spacer(minLength: 0)
                    Button {
                        wegtippen(h.schluessel)
                    } label: {
                        Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Hinweis ausblenden")
                    .frame(minWidth: 44, minHeight: 44)
                }
                Text(h.text).font(.subheadline).foregroundStyle(.secondary)
                Button(h.knopf) { oeffnen(h.schluessel) }
                    .font(.subheadline.weight(.semibold))
                    .padding(.top, 2)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onAppear { weg = Set(kern.einstellungen.speicher.stringArray(forKey: "hinweiseWeg") ?? []) }
        }
    }

    /// Reihenfolge = Nutzen: Ziel (für alle Tageswerte), Trainingstage, ein Gerät für Schlaf und Schritte.
    var aktueller: Hinweis? {
        guard !AppKern.shared.istDemo else { return nil }
        let alle = Self.offene(hatZiel: kern.einstellungen.profil.hatZiel,
                               trainingstage: !kern.einstellungen.trainingstage.isEmpty,
                               geraet: kern.gesundheit.zustand == .verbunden || kern.band.zustand != .nichtGekoppelt,
                               supplementsGefragt: kern.einstellungen.supplements != nil,
                               neueFreigaben: kern.gesundheit.neueFreigaben)
        return alle.first { !weg.contains($0.schluessel) }
    }

    static func offene(hatZiel: Bool, trainingstage: Bool, geraet: Bool, supplementsGefragt: Bool = true,
                        neueFreigaben: Bool = false) -> [Hinweis] {
        var h: [Hinweis] = []
        if !hatZiel {
            h.append(Hinweis(schluessel: "ziel", symbol: "target", titel: "Für deine Tageswerte",
                             text: "Trag dein Ziel, Größe und Gewicht ein. Dann rechnet Scotty, wie viel du essen und trinken solltest.",
                             knopf: "Ziel eintragen"))
        }
        if !trainingstage {
            h.append(Hinweis(schluessel: "training", symbol: "calendar", titel: "Für passende Erinnerungen",
                             text: "Trag ein, an welchen Tagen und wann du meistens trainierst.",
                             knopf: "Trainingstage eintragen"))
        }
        if !geraet {
            h.append(Hinweis(schluessel: "geraet", symbol: "heart", titel: "Für Schlaf und Schritte",
                             text: "Verbinde Apple Health oder dein Band. Dann sieht Scotty, wie du schläfst und dich bewegst.",
                             knopf: "Gerät verbinden"))
        }
        if neueFreigaben {
            h.append(Hinweis(schluessel: "freigaben", symbol: "waveform.path.ecg", titel: "Puls und Workouts freigeben",
                             text: "Scotty kann jetzt Puls und Workouts aus Apple Health lesen. Dafür braucht es noch deine Erlaubnis.",
                             knopf: "Freigabe öffnen"))
        }
        if !supplementsGefragt {
            h.append(Hinweis(schluessel: "supplements", symbol: "pills", titel: "Nimmst du Nahrungsergänzungsmittel?",
                             text: "Sag Scotty, woran er dich erinnern soll, zum Beispiel Kreatin oder Vitamin D.",
                             knopf: "Supplements wählen"))
        }
        return h
    }

    private func oeffnen(_ schluessel: String) {
        switch schluessel {
        case "ziel": zustand.startOffen = true
        case "supplements": zustand.supplementeOffen = true
        default: zustand.geraeteOffen = true
        }
    }

    private func wegtippen(_ schluessel: String) {
        weg.insert(schluessel)
        kern.einstellungen.speicher.set(Array(weg), forKey: "hinweiseWeg")
    }
}
