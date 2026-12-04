import SwiftUI

/// Statusbilder: immer gleich aufgenommene Fotos von sich selbst. Oben der Zeitraffer zum Durchschieben und
/// Abspielen, darunter der Knopf für das heutige Bild und alle Bilder im Raster.
struct StatusbilderAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @State private var aufnahmeOffen = false
    @State private var stelle = 0.0
    @State private var spielt = false
    @State private var loeschen: Statusbild?

    var body: some View {
        let reihe = kern.statusbilder.jeTag
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if reihe.isEmpty {
                    leer
                } else {
                    zeitraffer(reihe)
                    heuteKnopf
                    raster
                    Text("Am ruhigsten wird der Zeitraffer mit gleicher Uhrzeit, gleichem Licht und gleicher Kleidung. Die Bilder bleiben auf dem iPhone.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .padding(.top, 4)
                }
                DemoUntenMarke()
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .demoAnker()
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Statusbild")
        .fullScreenCover(isPresented: $aufnahmeOffen) {
            StatusAufnahme()
        }
        .onChange(of: kern.statusbilder.bilder.count) { _, _ in
            // Nach einer neuen Aufnahme (oder dem Löschen) ans Ende der Reihe springen.
            spielt = false
            stelle = Double(max(0, kern.statusbilder.jeTag.count - 1))
        }
        .onAppear {
            stelle = Double(max(0, reihe.count - 1))
            // Nur für Bildschirmfotos: die Aufnahme-Ansicht aufschlagen.
            if kern.demoZiel == "statusbild-kamera" { aufnahmeOffen = true }
        }
        .task(id: spielt) {
            guard spielt else { return }
            let n = kern.statusbilder.jeTag.count
            if Int(stelle) >= n - 1 { stelle = 0 }
            while !Task.isCancelled, Int(stelle) < n - 1 {
                try? await Task.sleep(for: .milliseconds(180))
                if Task.isCancelled { return }
                stelle = min(Double(n - 1), stelle + 1)
            }
            spielt = false
        }
        .confirmationDialog("Dieses Bild löschen?", isPresented: Binding(get: { loeschen != nil }, set: { if !$0 { loeschen = nil } }),
                            titleVisibility: .visible) {
            Button("Bild löschen", role: .destructive) {
                if let b = loeschen {
                    kern.statusbilder.loeschen(b)
                    StatusbildLader.vergessen()
                    kern.spiegel.statusbilderSpiegeln()
                }
                loeschen = nil
            }
            Button("Abbrechen", role: .cancel) { loeschen = nil }
        } message: {
            Text("Es verschwindet vom iPhone.")
        }
    }

    // MARK: Leer

    private var leer: some View {
        VStack(spacing: 16) {
            KoerperUmriss()
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineJoin: .round, dash: [7, 5]))
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .frame(height: 220)
                .accessibilityHidden(true)
            Text("Sieh dir beim Verändern zu")
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
            Text("Mach regelmäßig ein Bild von dir. Ein Umriss im Sucher sorgt dafür, dass Abstand und Ausschnitt jedes Mal stimmen. Daraus wird ein Zeitraffer.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                aufnahmeOffen = true
            } label: {
                Label("Erstes Bild aufnehmen", systemImage: "camera.fill")
            }
            .buttonStyle(AkzentKnopfStil(volleBreite: true, hoehe: 50))
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .karte()
    }

    // MARK: Zeitraffer

    private func zeitraffer(_ reihe: [Statusbild]) -> some View {
        let i = min(reihe.count - 1, max(0, Int(stelle.rounded())))
        let bild = reihe[i]
        return VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .topTrailing) {
                Color(.tertiarySystemFill)
                if let ui = StatusbildLader.bild(bild.datei, kante: 1400) {
                    Image(uiImage: ui)
                        .resizable()
                        .scaledToFill()
                }
                Button {
                    loeschen = bild
                } label: {
                    Image(systemName: "trash")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.black.opacity(0.45)).padding(5))
                }
                .accessibilityLabel("Dieses Bild löschen")
                .padding(6)
            }
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Statusbild vom \(Formate.tagLang(bild.zeit))")

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(Formate.tagLang(bild.zeit))
                        .font(.body.weight(.semibold))
                    Text(Self.abstand(von: reihe[0].zeit, bis: bild.zeit))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text("\(i + 1) von \(reihe.count)")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if reihe.count > 1 {
                HStack(spacing: 12) {
                    Button {
                        spielt.toggle()
                    } label: {
                        Image(systemName: spielt ? "pause.fill" : "play.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color(.systemBackground))
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(Color.accentColor))
                    }
                    .accessibilityLabel(spielt ? "Zeitraffer anhalten" : "Zeitraffer abspielen")
                    Slider(value: $stelle, in: 0...Double(reihe.count - 1), step: 1) { bewegt in
                        if bewegt { spielt = false }
                    }
                    .accessibilityLabel("Bild wählen")
                    .accessibilityValue(Formate.tagKurz(bild.zeit))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .karte()
    }

    /// „erstes Bild“, „nach 1 Tag“, „nach 3 Wochen“
    static func abstand(von erstes: Date, bis zeit: Date, kalender: Calendar = .current) -> String {
        let tage = kalender.dateComponents([.day], from: kalender.startOfDay(for: erstes), to: kalender.startOfDay(for: zeit)).day ?? 0
        if tage <= 0 { return "erstes Bild" }
        if tage < 14 { return "nach \(tage) \(tage == 1 ? "Tag" : "Tagen")" }
        let wochen = tage / 7
        return "nach \(wochen) Wochen"
    }

    // MARK: Heute

    @ViewBuilder
    private var heuteKnopf: some View {
        if kern.statusbilder.heuteAufgenommen() {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.accentColor)
                Text("Heute schon aufgenommen")
                    .font(.body.weight(.medium))
                Spacer(minLength: 8)
                Button("Noch eins") { aufnahmeOffen = true }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 52)
            .karte()
        } else {
            Button {
                aufnahmeOffen = true
            } label: {
                Label("Heutiges Bild aufnehmen", systemImage: "camera.fill")
            }
            .buttonStyle(AkzentKnopfStil(volleBreite: true, hoehe: 50))
        }
    }

    // MARK: Raster

    private var raster: some View {
        let reihe = kern.statusbilder.jeTag
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(Array(reihe.enumerated().reversed()), id: \.element.id) { i, b in
                Button {
                    spielt = false
                    withAnimation(.snappy) { stelle = Double(i) }
                } label: {
                    VStack(spacing: 4) {
                        ZStack {
                            Color(.tertiarySystemFill)
                            if let ui = StatusbildLader.bild(b.datei, kante: 300) {
                                Image(uiImage: ui).resizable().scaledToFill()
                            }
                        }
                        .aspectRatio(3.0 / 4.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Int(stelle.rounded()) == i ? Color.accentColor : Color.clear, lineWidth: 3))
                        Text(Formate.tagMonat(b.zeit))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Bild vom \(Formate.tagKurz(b.zeit))")
            }
        }
        .padding(.top, 4)
    }
}

/// Zeile unter „Körper“: wann das letzte Statusbild war. Führt zur Seite.
struct StatusbildZeile: View {
    @Environment(ScottyKern.self) private var kern
    let aktion: () -> Void

    var body: some View {
        let s = kern.statusbilder
        Button(action: aktion) {
            HStack(spacing: 12) {
                Image(systemName: "figure.stand")
                    .foregroundStyle(s.heuteAufgenommen() ? Color.accentColor : Color.secondary)
                    .frame(width: 24)
                Text("Statusbild")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(Self.text(s))
                    .font(.body)
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(KachelKnopfStil())
        .accessibilityHint("Öffnet die Statusbilder")
    }

    @MainActor
    static func text(_ s: StatusbildSpeicher) -> String {
        guard let letztes = s.bilder.first else { return "noch keins" }
        if s.heuteAufgenommen() { return "heute gemacht" }
        return "zuletzt \(Formate.tagKurz(letztes.zeit))"
    }
}
