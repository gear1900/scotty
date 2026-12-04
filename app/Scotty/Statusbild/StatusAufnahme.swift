import AVFoundation
import SwiftUI

/// Ablauf mit Waage: bereit → wiegt (live) → Körperwerte (Griffe halten) → fertig.
enum WaagenAblauf: Equatable {
    case bereit, wiegt, koerperwerte
    case fertig(WaagenMessung?)
}

/// Sagt „Fertig“ an (eigene Stimme, damit es auch ohne AirPods-Trainer geht).
@MainActor
final class StatusSprecher {
    private let stimme = AVSpeechSynthesizer()

    func sage(_ text: String) {
        let s = AVSpeechUtterance(string: text)
        s.voice = AVSpeechSynthesisVoice(language: "de-DE")
        stimme.stopSpeaking(at: .immediate)
        stimme.speak(s)
    }
}

/// Statusbild aufnehmen: Sucher im Hochformat mit Körper-Umriss, darüber auf Wunsch das letzte Bild halb durchsichtig,
/// Selbstauslöser mit großem Zähler, danach „Sichern“ oder „Neu“.
struct StatusAufnahme: View {
    /// In der Schnellkamera eingebettet (Modus „Status“): ohne Schließen-Knopf, mit Moduszeile, Bild bleibt offen.
    var modus: Binding<KameraModus>? = nil
    @Environment(ScottyKern.self) private var kern
    @Environment(\.dismiss) private var schliessen
    @State private var kamera = StatusKamera()
    @State private var vorn = true
    @State private var umriss = true
    @State private var geist = true
    @State private var verzoegerung = 5
    @State private var zaehler: Int?
    @State private var ablauf: Task<Void, Never>?
    @State private var fertig: Data?
    @State private var erlaubt = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    @State private var fehler: String?
    /// Löst aus, sobald jemand auf die Waage steigt, und sichert das Bild ohne Rückfrage.
    @AppStorage("statusbildMitWaage") private var mitWaage = true
    @State private var automatisch = false
    @State private var ablaufWaage: WaagenAblauf = .bereit
    @State private var gesichert = false
    @State private var stimme = StatusSprecher()
    @State private var frist: Task<Void, Never>?

    private var eingebettet: Bool { modus != nil }
    private var mitWaageAktiv: Bool { mitWaage && kern.waage.gekoppelt }

    /// Simulator und Bildschirmfotos: keine Kamera, es wird ein gezeichnetes Beispielbild „aufgenommen“.
    private var ohneKamera: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        kern.demoZiel != nil
        #endif
    }

    private var letztes: Statusbild? { kern.statusbilder.bilder.first }

    var body: some View {
        VStack(spacing: 0) {
            kopf
            sucher
                .padding(.horizontal, 12)
            Spacer(minLength: 12)
            if fertig == nil { bedienung } else { pruefen }
        }
        .modusWischen(modus ?? .constant(.status))
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task {
            guard !ohneKamera else { return }
            if !erlaubt { erlaubt = await AVCaptureDevice.requestAccess(for: .video) }
            if erlaubt { kamera.starten(vorn: vorn) }
        }
        .onDisappear {
            ablauf?.cancel()
            kamera.anhalten()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = mitWaageAktiv }
        .onChange(of: mitWaage) { _, _ in UIApplication.shared.isIdleTimerDisabled = mitWaageAktiv }
        .onChange(of: kern.waage.draufgestiegen) {
            guard mitWaageAktiv else { return }
            withAnimation(.snappy) { ablaufWaage = .wiegt }
            gesichert = false
            fristSetzen()
            guard zaehler == nil, fertig == nil else { return }
            automatisch = true
            ausloesen()
        }
        .onChange(of: kern.waage.abgeschlossen) {
            guard mitWaageAktiv else { return }
            melden(kern.waage.letzte)
        }
        .onCameraCaptureEvent(isEnabled: eingebettet && !ohneKamera && erlaubt) { e in
            guard e.phase == .began else { return }
            if fertig != nil { sichern() } else if zaehler == nil { ausloesen() }
        }
        .onChange(of: vorn) { _, neu in
            if erlaubt, !ohneKamera { kamera.starten(vorn: neu) }
        }
    }

    // MARK: Kopf

    private var kopf: some View {
        HStack {
            if eingebettet {
                waagenChip
            } else {
                Button {
                    schliessen()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Schließen")
            }
            Spacer()
            // In der Schnellkamera sagt die Moduszeile schon „Status“.
            if !eingebettet {
                Text("Statusbild")
                    .font(.headline)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
    }

    // MARK: Sucher

    private var sucher: some View {
        ZStack {
            Color(white: 0.12)
            if let fertig, let bild = UIImage(data: fertig) {
                Image(uiImage: bild)
                    .resizable()
                    .scaledToFill()
            } else {
                if erlaubt, !ohneKamera {
                    StatusSucher(session: kamera.session)
                } else if !ohneKamera {
                    Text("Scotty darf die Kamera nicht benutzen. Schalte sie in den iOS-Einstellungen unter Scotty ein.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .padding(32)
                }
                if geist, let letztes, let bild = StatusbildLader.bild(letztes.datei, kante: 1200) {
                    Image(uiImage: bild)
                        .resizable()
                        .scaledToFill()
                        .opacity(0.35)
                        .accessibilityHidden(true)
                }
                if umriss {
                    KoerperUmriss()
                        .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 2, lineJoin: .round, dash: [8, 6]))
                        .accessibilityHidden(true)
                    hilfslinien
                }
                waagenUeberlagerung
                if let zaehler {
                    Text("\(zaehler)")
                        .font(.system(size: 140, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.5), radius: 8)
                        .contentTransition(.numericText(countsDown: true))
                        .accessibilityLabel("Noch \(zaehler) Sekunden")
                }
            }
        }
        .aspectRatio(3.0 / 4.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: Waage

    /// Oben links: ob die Waage bereit ist. Nur in der Schnellkamera.
    @ViewBuilder private var waagenChip: some View {
        let w = kern.waage
        if w.gekoppelt {
            let bereit = w.verbindung == .verbunden || w.verbindung == .wartet
            Label(mitWaage ? (w.verbindung == .verbunden ? "Waage verbunden" : "Waage bereit") : "Waage aus",
                  systemImage: "scalemass")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(mitWaage && bereit ? Color.green : Color.white.opacity(0.8))
                .padding(.horizontal, 10)
                .frame(minHeight: 32)
                .background(Capsule().fill(Color.white.opacity(0.14)))
                .frame(width: 150, alignment: .leading)
        } else {
            Color.clear.frame(width: 150, height: 44)
        }
    }

    /// Live-Gewicht oben, „Griffe halten“ und am Ende die Fertig-Karte unten im Sucher.
    @ViewBuilder private var waagenUeberlagerung: some View {
        if mitWaageAktiv {
            VStack {
                if let kg = kern.waage.liveKg, ablaufWaage != .bereit {
                    Text("\(Zahlformat.fest(kg, stellen: 1)) kg")
                        .font(.system(size: 40, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 6)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .padding(.top, 14)
                        .animation(.snappy, value: kg)
                }
                Spacer()
                switch ablaufWaage {
                case .fertig(let m):
                    FertigKarte(messung: m, vortag: vortagKg(vor: m?.zeit ?? Zeitgeber.jetzt), gesichert: gesichert) {
                        withAnimation(.snappy) { ablaufWaage = .bereit }
                    }
                    .padding(10)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                case .wiegt, .koerperwerte:
                    if zaehler == nil {
                        Label(gesichert ? "Bild gesichert · Griffe halten" : "Griffe halten, gleich kommt das Bild",
                              systemImage: "hand.raised")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12).frame(minHeight: 34)
                            .background(Capsule().fill(Color.black.opacity(0.55)))
                            .padding(.bottom, 12)
                    }
                case .bereit:
                    EmptyView()
                }
            }
        }
    }

    /// Ohne Körperwerte (z. B. Griffe losgelassen) gibt es nach 40 s trotzdem eine Meldung mit dem Gewicht.
    private func fristSetzen() {
        frist?.cancel()
        let start = Zeitgeber.jetzt
        frist = Task {
            try? await Task.sleep(for: .seconds(40))
            guard !Task.isCancelled, ablaufWaage == .wiegt || ablaufWaage == .koerperwerte else { return }
            let m = kern.waage.letzte.flatMap { $0.zeit >= start.addingTimeInterval(-5) ? $0 : nil }
            melden(m)
        }
    }

    private func melden(_ m: WaagenMessung?) {
        frist?.cancel()
        withAnimation(.snappy) { ablaufWaage = .fertig(m) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        guard let m else { stimme.sage("Fertig."); return }
        var satz = "Fertig. \(Zahlformat.fest(m.gewichtKg, stellen: 1)) Kilo"
        if let f = m.koerperfett { satz += ", Fett \(Zahlformat.fest(f, stellen: 1)) Prozent" }
        stimme.sage(satz + ".")
    }

    /// Gewicht des letzten Tages vor der Messung (für „± zu gestern“).
    private func vortagKg(vor zeit: Date) -> Double? {
        let heute = VertragsZeit.tagText(zeit)
        return kern.gewichtVerlauf.last { $0.datum < heute }?.kg
    }

    /// „Kopf“ oben und „Füße“ unten: zwei kurze Marken, damit die Größe jedes Mal stimmt.
    private var hilfslinien: some View {
        GeometryReader { g in
            ForEach([("Kopf", 0.06), ("Füße", 0.94)], id: \.0) { name, y in
                HStack(spacing: 6) {
                    Rectangle().fill(Color.white.opacity(0.9)).frame(width: 28, height: 2)
                    Text(name)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                }
                .position(x: 46, y: g.size.height * y)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Bedienung

    private var bedienung: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                schalter("Umriss", symbol: "figure.stand", an: umriss) { umriss.toggle() }
                if letztes != nil {
                    schalter("Letztes Bild", symbol: "square.on.square.dashed", an: geist) { geist.toggle() }
                }
                if kern.waage.gekoppelt {
                    schalter("Waage", symbol: "scalemass", an: mitWaage) { mitWaage.toggle() }
                        .accessibilityHint("Löst automatisch aus, sobald du auf die Waage steigst")
                }
                Menu {
                    ForEach([0, 3, 5, 10], id: \.self) { s in
                        Button(s == 0 ? "Sofort" : "\(s) Sekunden") { verzoegerung = s }
                    }
                } label: {
                    etikett(verzoegerung == 0 ? "Sofort" : "\(verzoegerung) s", symbol: "timer", an: verzoegerung > 0)
                }
                .accessibilityLabel("Selbstauslöser")
            }
            if let modus { ModusLeiste(modus: modus) }
            HStack {
                Color.clear.frame(width: 56, height: 56)
                Spacer()
                Button {
                    if zaehler != nil { abbrechen() } else { ausloesen() }
                } label: {
                    ZStack {
                        Circle().stroke(Color.white, lineWidth: 4).frame(width: 76, height: 76)
                        if zaehler != nil {
                            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white).frame(width: 28, height: 28)
                        } else {
                            Circle().fill(Color.white).frame(width: 62, height: 62)
                        }
                    }
                }
                .accessibilityLabel(zaehler != nil ? "Abbrechen" : "Aufnehmen")
                Spacer()
                Button {
                    vorn.toggle()
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(Circle().fill(Color.white.opacity(0.14)))
                }
                .accessibilityLabel(vorn ? "Zur Rückkamera wechseln" : "Zur Frontkamera wechseln")
                .disabled(zaehler != nil)
            }
            .padding(.horizontal, 28)
            if let fehler {
                Text(fehler)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.8))
            } else if mitWaageAktiv, zaehler == nil, ablaufWaage == .bereit {
                Text("Steig auf die Waage – das Bild kommt von selbst und wird gleich gesichert.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
        }
        .padding(.bottom, eingebettet ? 4 : 18)
    }

    private func schalter(_ titel: String, symbol: String, an: Bool, aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) { etikett(titel, symbol: symbol, an: an) }
            .accessibilityAddTraits(an ? .isSelected : [])
    }

    private func etikett(_ titel: String, symbol: String, an: Bool) -> some View {
        Label(titel, systemImage: symbol)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(an ? Color.black : Color.white)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Capsule().fill(an ? Color.white : Color.white.opacity(0.14)))
    }

    private var pruefen: some View {
        HStack(spacing: 12) {
            Button("Neu aufnehmen") { fertig = nil }
                .buttonStyle(FlaechenKnopfStil())
            Button {
                sichern()
            } label: {
                Label("Sichern", systemImage: "checkmark")
            }
            .buttonStyle(AkzentKnopfStil(volleBreite: true, hoehe: 50))
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
    }

    // MARK: Ablauf

    private func ausloesen() {
        fehler = nil
        ablauf = Task {
            if verzoegerung > 0 {
                for rest in stride(from: verzoegerung, to: 0, by: -1) {
                    withAnimation(.snappy) { zaehler = rest }
                    UIImpactFeedbackGenerator(style: rest <= 3 ? .rigid : .light).impactOccurred()
                    try? await Task.sleep(for: .seconds(1))
                    if Task.isCancelled { return }
                }
            }
            zaehler = nil
            aufnehmen()
        }
    }

    private func abbrechen() {
        ablauf?.cancel()
        zaehler = nil
        automatisch = false
    }

    private func aufnehmen() {
        if ohneKamera {
            fertig = StatusbildForm.beispiel(nummer: kern.statusbilder.bilder.count)
            if automatisch { automatisch = false; sichern() }
            return
        }
        let spiegeln = vorn
        kamera.aufnehmen { daten in
            Task { @MainActor in
                if let daten, let bild = StatusbildForm.jpeg(daten, spiegeln: spiegeln) {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    fertig = bild
                    if automatisch { automatisch = false; sichern() }
                } else {
                    fehler = "Das Foto hat nicht geklappt. Versuch es noch einmal."
                    automatisch = false
                }
            }
        }
    }

    private func sichern() {
        guard let fertig else { return }
        do {
            try kern.statusbilder.speichern(fertig)
            kern.spiegel.statusbilderSpiegeln()
            if eingebettet {
                withAnimation(.snappy) {
                    self.fertig = nil
                    gesichert = true
                    if ablaufWaage == .wiegt { ablaufWaage = .koerperwerte }
                }
                if !mitWaageAktiv || ablaufWaage == .bereit { UINotificationFeedbackGenerator().notificationOccurred(.success) }
            } else {
                schliessen()
            }
        } catch {
            fehler = "Das Bild ließ sich nicht speichern."
            self.fertig = nil
        }
    }
}
