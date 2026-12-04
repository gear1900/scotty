import SwiftUI
import UIKit

/// Zustand der Vorschau nach dem Auslösen. Das Foto ist schon gespeichert, bevor die Vorschau es zeigt
/// (Rohaufnahme-Muster aus A4); die Vorschau entscheidet nur noch „Passt“ oder „Neu aufnehmen“.
struct Pruefung: Equatable {
    enum Zustand: Equatable {
        case speichert
        case fertig(String)
        case fehler(String)
    }

    let token = UUID()
    var zustand: Zustand = .speichert
    var notiz = ""
    /// Sofort-Vorschaubild aus der Aufnahme, bis das gespeicherte Foto geladen ist.
    var vorab: UIImage?

    var eintragId: String? {
        if case .fertig(let id) = zustand { return id }
        return nil
    }
}

/// Vollbild-Vorschau nach dem Auslösen (wie bei WhatsApp): Foto mit Pinch-Zoom/Doppeltipp zum Prüfen, darunter
/// Art (antippbar), bei Training „Sätze eintragen“, ein optionales Notizfeld (Tastatur erst auf Tipp) und zwei
/// große Knöpfe „Neu aufnehmen“ und „Passt“. Oben rechts „Drehen“, falls die Lage doch einmal falsch war.
struct FotoPruefungAnsicht: View {
    @Binding var pruefung: Pruefung
    let passt: () -> Void
    let neuAufnehmen: () -> Void
    /// „Ist Training → Sätze“, wenn die Erkennung danebenlag.
    var istTraining: (() -> Void)?

    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @State private var bild: UIImage?
    @State private var dreht = false
    @State private var verwirft = false
    @State private var fehler: String?
    @State private var artZaehler = 0
    @FocusState private var notizFokus: Bool

    private var eintrag: Eintrag? { pruefung.eintragId.flatMap { kern.speicher.eintrag($0) } }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                fotoBereich
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea(edges: .top)
                panel
            }
            HStack {
                Label(statusText, systemImage: statusSymbol)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(Capsule().fill(Color(white: 0.22)))
                Spacer()
                if eintrag != nil {
                    Button {
                        drehen()
                    } label: {
                        HStack(spacing: 6) {
                            if dreht { ProgressView().tint(.white) } else { Image(systemName: "rotate.right") }
                            Text("Drehen")
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(Color(white: 0.22)))
                    }
                    .disabled(dreht)
                    .accessibilityLabel("Foto um 90 Grad drehen")
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.top, 8)
        }
        .sensoryFeedback(.selection, trigger: artZaehler)
        .task(id: ladeSchluessel) { await laden() }
        .alert("Hat nicht geklappt", isPresented: Binding(get: { fehler != nil }, set: { if !$0 { fehler = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(fehler ?? "")
        }
    }

    // MARK: Foto

    @ViewBuilder private var fotoBereich: some View {
        if let bild = bild ?? pruefung.vorab {
            ZoomBild(bild: bild)
                .accessibilityLabel("Foto, zum Prüfen mit zwei Fingern vergrößern")
        } else if case .fehler(let text) = pruefung.zustand {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle").font(.largeTitle)
                Text(text).multilineTextAlignment(.center)
            }
            .foregroundStyle(.white)
            .padding(32)
        } else {
            ProgressView().tint(.white)
        }
    }

    private struct LadeSchluessel: Hashable { var id: String?; var revision: Int }

    private var ladeSchluessel: LadeSchluessel {
        LadeSchluessel(id: pruefung.eintragId, revision: eintrag?.revision ?? 0)
    }

    private func laden() async {
        guard let id = pruefung.eintragId else { return }
        let url = kern.fotoURL(fuer: id)
        let cg = await Task.detached(priority: .userInitiated) { Bildverkleinerung.vorschau(von: url, kante: 2048) }.value
        bild = cg.map { UIImage(cgImage: $0) }
    }

    private var statusText: String {
        switch pruefung.zustand {
        case .speichert: "Wird gespeichert …"
        case .fertig: "Gespeichert"
        case .fehler: "Nicht gespeichert"
        }
    }

    private var statusSymbol: String {
        switch pruefung.zustand {
        case .speichert: "clock"
        case .fertig: "checkmark.circle.fill"
        case .fehler: "exclamationmark.triangle.fill"
        }
    }

    // MARK: Unten

    private var panel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if let eintrag {
                    Menu {
                        Picker("Art", selection: Binding(get: { eintrag.art }, set: { artWaehlen($0) })) {
                            ForEach(Art.allCases) { a in
                                Label(a.name, systemImage: a.symbol).tag(a)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: eintrag.art.symbol)
                            Text(eintrag.art.name)
                            Image(systemName: "chevron.down")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40)
                        .background(Capsule().fill(Color(.tertiarySystemFill)))
                    }
                    .accessibilityLabel("Art: \(eintrag.art.name). Zum Ändern antippen.")
                    Spacer(minLength: 0)
                    if eintrag.art == .training, let g = eintrag.gruppe {
                        // Miniaturen aller Fotos dieser Übung (Gerät, Stapel …).
                        HStack(spacing: 6) {
                            ForEach(Fotogruppen.mitglieder(g, in: kern.speicher.eintraege).suffix(4)) { f in
                                EintragsMiniatur(eintrag: f, kante: 32, eckenradius: 6)
                            }
                        }
                        .accessibilityHidden(true)
                    }
                } else {
                    Text("Art wird erkannt …")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 40)
                }
            }
            if let eintrag, saetzeSindHauptaktion(eintrag) {
                // Im Training ist „Sätze eintragen“ die Hauptaktion (grün), wie in der Kamera ohne Vorschau.
                saetzeKnopf(eintrag)
            }

            if let eintrag, eintrag.art != .training, !eintrag.istNurText, trainingNaheliegend(eintrag), let istTraining {
                // Erkennung lag daneben? Ein Tipp macht das Foto zum Gerätefoto und öffnet die Sätze.
                // Nur im Studio oder an einem Trainingstag – sonst stünde der Knopf bei jedem Essensfoto.
                Button(action: istTraining) {
                    Label("Ist Training → Sätze", systemImage: "dumbbell")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(FlaechenKnopfStil())
            }

            TextField("Notiz (optional)", text: $pruefung.notiz, axis: .vertical)
                .lineLimit(1...3)
                .focused($notizFokus)
                .submitLabel(.done)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.tertiarySystemFill)))

            HStack(spacing: 12) {
                Button {
                    verwirft = true
                    neuAufnehmen()
                } label: {
                    Label("Neu aufnehmen", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(FlaechenKnopfStil())
                .disabled(verwirft)
                if let eintrag, saetzeSindHauptaktion(eintrag) {
                    // Nebenaktion: Grün gehört hier allein „Sätze eintragen“.
                    Button {
                        notizFokus = false
                        passt()
                    } label: {
                        Label("Passt", systemImage: "checkmark")
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(FlaechenKnopfStil())
                } else {
                    Button {
                        notizFokus = false
                        passt()
                    } label: {
                        Label("Passt", systemImage: "checkmark")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AkzentKnopfStil(volleBreite: true, hoehe: 52))
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground).ignoresSafeArea(edges: .bottom))
    }

    /// Bei einem Trainingsfoto ist „Sätze eintragen“ der gefüllte Hauptknopf, „Passt“ die Nebenaktion.
    private func saetzeSindHauptaktion(_ eintrag: Eintrag) -> Bool {
        eintrag.art == .training && !eintrag.istNurText
    }

    /// Sätze für die ganze Übung (hängen am ersten Foto der Gruppe).
    private func saetzeKnopf(_ eintrag: Eintrag) -> some View {
        let ziel = Fotogruppen.saetzeZiel(fuer: eintrag, in: kern.speicher.eintraege)
        return Button {
            navigation.blatt = .saetze(ziel.id)
        } label: {
            Label(SaetzeKnopf.titel(ziel.training), systemImage: "list.number")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(AkzentKnopfStil(volleBreite: true, hoehe: 52))
    }

    /// Derselbe Hinweis, den der Kern bei der Aufnahme für Zweifelsfälle nutzt: im Studio aufgenommen oder an
    /// einem eingestellten Trainingstag.
    private func trainingNaheliegend(_ eintrag: Eintrag) -> Bool {
        if eintrag.imStudio == true { return true }
        return AufnahmeKontext(zeitpunkt: eintrag.aufgenommen, imStudio: eintrag.imStudio,
                               trainingstage: kern.einstellungen.trainingstage).istTrainingstag
    }

    // MARK: Abläufe

    private func artWaehlen(_ art: Art) {
        guard let id = pruefung.eintragId, art != eintrag?.art else { return }
        artZaehler += 1
        Task {
            do { try await kern.setzeArt(art, fuer: id) } catch { fehler = error.localizedDescription }
        }
    }

    private func drehen() {
        guard let id = pruefung.eintragId else { return }
        dreht = true
        Task {
            defer { dreht = false }
            do { try await kern.dreheFoto(id) } catch { fehler = error.localizedDescription }
        }
    }
}
