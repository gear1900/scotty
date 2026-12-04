import SwiftUI

/// Titel des einen passenden Knopfs zu einem Eintrag.
enum EingabeKnopf {
    /// Bei Training zählen die Sätze am Träger der Gruppe („Sätze ergänzen (2)“ bei weniger als 5).
    static func titel(fuer e: Eintrag, eintraege: [Eintrag] = []) -> String {
        if e.art == .training, !e.istNurText || e.gruppe != nil {
            return SaetzeKnopf.titel(Fotogruppen.saetzeZiel(fuer: e, in: eintraege).training)
        }
        return e.notiz.isEmpty ? "Notiz" : "Notiz ändern"
    }

    static func symbol(fuer e: Eintrag) -> String {
        e.art == .training ? "list.number" : "square.and.pencil"
    }
}

/// Leiste „Letztes Foto“ oben im Sucher: Miniatur, Art, ein Knopf.
struct LetztesFotoLeiste: View {
    @Environment(ScottyKern.self) private var kern
    let eintrag: Eintrag
    let fotoURL: URL
    let jetzt: Date
    let aktion: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            EintragsMiniatur(eintrag: eintrag, kante: 52, eckenradius: 10)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                ViewThatFits(in: .horizontal) {
                    Text("Letztes Foto · \(Formate.vorZeit(eintrag.aufgenommen, jetzt: jetzt))")
                    Text(Formate.vorZeit(eintrag.aufgenommen, jetzt: jetzt).prefix(1).uppercased()
                         + Formate.vorZeit(eintrag.aufgenommen, jetzt: jetzt).dropFirst())
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                Label(eintrag.art.name, systemImage: eintrag.art.symbol)
                    .font(.subheadline.weight(.semibold))
                    .labelStyle(.titleAndIcon)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(EingabeKnopf.titel(fuer: eintrag, eintraege: kern.speicher.eintraege), action: aktion)
                .buttonStyle(AkzentKnopfStil())
                .fixedSize()
        }
        .padding(10)
        .karte()
        .accessibilityElement(children: .contain)
    }

    private var detail: String? {
        if let t = eintrag.training, !t.saetze.isEmpty { return "\(kern.training.uebungsTitel(t)) · \(Formate.saetze(t.saetze))" }
        if !eintrag.notiz.isEmpty { return eintrag.notiz }
        return kern.fotoName(eintrag)
    }
}

/// Leiste oben im Sucher bei Essen und Trinken: alle Fotos der laufenden Mahlzeit, antippen öffnet die Mahlzeit (Fotos,
/// Notizen, „Rest fotografieren“). So findet man sie auch, wenn zwischendurch etwas anderes fotografiert wurde.
struct MahlzeitLeiste: View {
    let fotos: [Eintrag]
    let jetzt: Date
    let oeffnen: () -> Void

    var body: some View {
        let letztes = fotos.max { $0.aufgenommen < $1.aufgenommen }
        Button(action: oeffnen) {
            HStack(spacing: 12) {
                ZStack(alignment: .leading) {
                    ForEach(Array(fotos.suffix(3).enumerated()), id: \.element.id) { i, e in
                        EintragsMiniatur(eintrag: e, kante: 46, eckenradius: 9)
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(.white.opacity(0.8), lineWidth: 1))
                            .offset(x: CGFloat(i) * 12)
                    }
                }
                .frame(width: 46 + CGFloat(min(fotos.count, 3) - 1) * 12, alignment: .leading)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    if let letztes {
                        Text("Letztes Foto · \(Formate.vorZeit(letztes.aufgenommen, jetzt: jetzt))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Label(fotos.count == 1 ? "Mahlzeit" : "Mahlzeit · \(fotos.count) Fotos", systemImage: "fork.knife")
                        .font(.subheadline.weight(.semibold))
                    if let n = fotos.reversed().lazy.map({ $0.notiz.trimmingCharacters(in: .whitespacesAndNewlines) })
                        .first(where: { !$0.isEmpty }) {
                        Text(n).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("Ansehen")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(Color.accentColor))
                    .foregroundStyle(.white)
                    .fixedSize()
            }
            .padding(10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .karte()
        .accessibilityLabel("Mahlzeit mit \(fotos.count) \(fotos.count == 1 ? "Foto" : "Fotos") ansehen, Notizen und Rest")
    }
}

/// „Rest fotografieren“ läuft: Das nächste Foto ist der Rest dieser Mahlzeit.
struct RestLeiste: View {
    let mahlzeit: Eintrag
    let abbrechen: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            EintragsMiniatur(eintrag: mahlzeit, kante: 46, eckenradius: 9)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Nächstes Foto ist der Rest").font(.subheadline.weight(.semibold))
                Text("von der Mahlzeit um \(Formate.uhrzeit(mahlzeit.aufgenommen))").font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Abbrechen", action: abbrechen)
                .buttonStyle(.bordered)
                .fixedSize()
        }
        .padding(10)
        .karte()
        .accessibilityElement(children: .contain)
    }
}

/// Zustand der Bestätigung nach dem Auslösen.
struct Bestaetigung: Equatable {
    enum Zustand: Equatable {
        case speichert
        case fertig(String)
        case fehler(String)
    }

    let token = UUID()
    var zustand: Zustand = .speichert
    /// Wird bei jeder Bedienung erhöht und startet damit die Frist neu.
    var runde = 0
    /// Im Demo-Modus bleibt die Karte stehen.
    var bleibt = false

    var eintragId: String? {
        if case .fertig(let id) = zustand { return id }
        return nil
    }
}

/// Kurze Bestätigung nach dem Auslösen: erkannte Art (antippen = ändern) und der passende Knopf.
struct BestaetigungsKarte: View {
    @Environment(ScottyKern.self) private var kern
    let bestaetigung: Bestaetigung
    let eintrag: Eintrag?
    let fotoURL: URL?
    @Binding var artWahlOffen: Bool
    let artWaehlen: (Art) -> Void
    let aktion: (Eintrag) -> Void
    @Environment(\.dynamicTypeSize) private var schrift

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                miniatur
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    artZeile
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let eintrag, !artWahlOffen, !schrift.isAccessibilitySize {
                    Button(EingabeKnopf.titel(fuer: eintrag, eintraege: kern.speicher.eintraege)) { aktion(eintrag) }
                        .buttonStyle(AkzentKnopfStil())
                        .fixedSize()
                }
            }
            // Sehr große Schrift: Knopf unter die Zeile, sonst drückt er Text und Leiste aus dem Bild.
            if let eintrag, !artWahlOffen, schrift.isAccessibilitySize {
                Button(EingabeKnopf.titel(fuer: eintrag, eintraege: kern.speicher.eintraege)) { aktion(eintrag) }
                    .buttonStyle(AkzentKnopfStil(volleBreite: true))
            }
            if artWahlOffen, let eintrag {
                artAuswahl(aktuell: eintrag.art)
                    .transition(.opacity)
            }
        }
        .padding(12)
        .karte()
    }

    private var statusText: String {
        switch bestaetigung.zustand {
        case .speichert: "Foto wird gespeichert …"
        case .fertig: artWahlOffen ? "Was ist auf dem Foto?" : "Gespeichert als"
        case .fehler: "Nicht gespeichert"
        }
    }

    @ViewBuilder private var miniatur: some View {
        if let fotoURL, eintrag != nil {
            FotoVorschau(url: fotoURL, kante: 52, eckenradius: 10)
                .accessibilityHidden(true)
        } else {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(.secondarySystemFill))
                .frame(width: 52, height: 52)
                .overlay {
                    if case .fehler = bestaetigung.zustand {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.secondary)
                    } else {
                        ProgressView()
                    }
                }
        }
    }

    @ViewBuilder private var artZeile: some View {
        switch bestaetigung.zustand {
        case .speichert:
            Text("Art wird erkannt")
                .font(.headline)
                .foregroundStyle(.secondary)
        case .fehler(let text):
            Text(text)
                .font(.subheadline)
                .lineLimit(2)
        case .fertig:
            if let eintrag {
                Button {
                    withAnimation(.snappy) { artWahlOffen.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: eintrag.art.symbol)
                        Text(eintrag.art.name)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(artWahlOffen ? 180 : 0))
                    }
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Art: \(eintrag.art.name)")
                .accessibilityHint("Doppeltippen, um die Art zu ändern")
            }
        }
    }

    private func artAuswahl(aktuell: Art) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(Art.allCases) { art in
                let gewaehlt = art == aktuell
                Button {
                    artWaehlen(art)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: art.symbol)
                            .font(.title3)
                        Text(art.name)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .foregroundStyle(gewaehlt ? Color(.systemBackground) : Color.primary)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(gewaehlt ? Color.accentColor : Color(.tertiarySystemFill))
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(gewaehlt ? .isSelected : [])
            }
        }
    }
}

/// Hinweis oben im Sucher (z. B. „Noch kein Trainingsfoto“).
struct HinweisLeiste: View {
    let hinweis: Navigation.Hinweis
    let schliessen: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: hinweis.symbol)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .padding(.top, 2)
            Text(hinweis.text)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: schliessen) {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hinweis schließen")
            .padding(.vertical, -10)
            .padding(.trailing, -10)
        }
        .padding(14)
        .karte()
    }
}

/// Großer runder Auslöser.
struct Ausloeser: View {
    let aktiv: Bool
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            ZStack {
                Circle()
                    .strokeBorder(Color.white, lineWidth: 5)
                    .frame(width: 84, height: 84)
                Circle()
                    .fill(Color.white)
                    .frame(width: 68, height: 68)
            }
            .contentShape(Circle())
        }
        .buttonStyle(AusloeserStil())
        .disabled(!aktiv)
        .opacity(aktiv ? 1 : 0.35)
        .accessibilityLabel("Foto aufnehmen")
    }

    private struct AusloeserStil: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.9 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

/// Runder Knopf mit Beschriftung darunter für die Leiste unter dem Sucher.
struct LeistenKnopf: View {
    let titel: String
    let symbol: String
    let aktion: () -> Void

    init(_ titel: String, symbol: String, aktion: @escaping () -> Void) {
        self.titel = titel
        self.symbol = symbol
        self.aktion = aktion
    }

    var body: some View {
        Button(action: aktion) {
            LeistenKnopfBild(titel: titel, symbol: symbol)
        }
        .buttonStyle(.plain)
    }
}

struct LeistenKnopfBild: View {
    let titel: String
    let symbol: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .frame(width: 52, height: 52)
                .background(Circle().fill(Color(white: 0.2)))
            Text(titel)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(.white)
        .frame(width: 96)
        .contentShape(Rectangle())
        .accessibilityShowsLargeContentViewer {
            Label(titel, systemImage: symbol)
        }
    }
}

/// Leiste der offenen Übung (A7): immer „Sätze eintragen“ für die laufende Übung, egal ob das letzte Foto das Gerät
/// oder der Gewichtsstapel war; Miniaturen aller Fotos dieser Übung; „Nächste Übung“ beginnt eine neue Gruppe.
/// Nach „Supersatz“: Die Kamera wartet auf die zweite Übung. Erkennt Scotty das Gerät nicht, geht es direkt per Liste.
struct ZweitesFotoLeiste: View {
    let art: Verbundart
    let waehlen: () -> Void
    let abbrechen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label(art.titel, systemImage: "arrow.left.arrow.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                Spacer(minLength: 4)
                Button("Abbrechen", action: abbrechen)
                    .font(.caption.weight(.semibold))
                    .frame(minHeight: 32)
            }
            HStack(spacing: 10) {
                Text("Fotografiere die zweite Übung")
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button("Übung wählen", action: waehlen)
                    .buttonStyle(AkzentKnopfStil(hoehe: 48))
                    .fixedSize()
            }
        }
        .padding(12)
        .karte()
        .accessibilityElement(children: .contain)
    }
}

struct TrainingsLeiste: View {
    @Environment(ScottyKern.self) private var kern
    let traeger: Eintrag
    let fotos: [Eintrag]
    let saetze: () -> Void
    let naechsteUebung: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label("Training", systemImage: "dumbbell.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                Text(traeger.training.map(kern.training.uebungsTitel) ?? "Übung erkennt Scotty")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button("Nächste Übung", action: naechsteUebung)
                    .font(.caption.weight(.semibold))
                    .frame(minHeight: 32)
                    .accessibilityHint("Das nächste Foto gehört zu einer neuen Übung")
            }
            HStack(spacing: 8) {
                ForEach(fotos.suffix(4)) { f in
                    EintragsMiniatur(eintrag: f, kante: 44, eckenradius: 8)
                }
                .accessibilityHidden(true)
                Spacer(minLength: 4)
                Button(SaetzeKnopf.titel(traeger.training), action: saetze)
                    .buttonStyle(AkzentKnopfStil(hoehe: 48))
                    .fixedSize()
            }
            if let t = traeger.training, !t.saetze.isEmpty {
                Text(Formate.saetze(t.saetze))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .karte()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Training, \(fotos.count) \(fotos.count == 1 ? "Foto" : "Fotos") dieser Übung")
    }
}
