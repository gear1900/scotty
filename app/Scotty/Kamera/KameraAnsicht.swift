import AVKit
import ImageIO
import OSLog
import PhotosUI
import SwiftUI

/// Schnellkamera: Vollbild-Sucher, großer Auslöser, oben die Leiste „Letztes Foto“, unten „Heute“.
/// Nach dem Auslösen wird sofort gespeichert; die Bestätigung erscheint und verschwindet von selbst.
/// Nichts blockiert den nächsten Schnappschuss – Speichern und Erkennen laufen im Hintergrund.
struct KameraAnsicht: View {
    let sitzung: KameraSitzung

    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @Environment(\.scenePhase) private var phase

    @State private var erlaubnis: KameraErlaubnis = KameraAnsicht.startErlaubnis()
    @State private var bestaetigung: Bestaetigung?
    @State private var artWahlOffen = false
    @State private var ausloeserZaehler = 0
    @State private var artZaehler = 0
    @State private var zoomStufenZaehler = 0
    @State private var trainingZaehler = 0
    @State private var abdunkeln = false
    @State private var sichtbar = false
    /// Training · Foto · Status. Startet immer bei „Foto“.
    @State private var modus: KameraModus = .foto

    // Vorschau nach dem Auslösen (A6)
    @State private var pruefung: Pruefung?
    /// Notiz aus einer Vorschau, die mit „Passt“ geschlossen wurde, bevor das Foto fertig gespeichert war.
    @State private var offeneNotizen: [UUID: String] = [:]
    /// „Neu aufnehmen“, bevor das Foto fertig gespeichert war: wird verworfen, sobald es da ist.
    @State private var verworfen: Set<UUID> = []

    // Zoom und Fokus (A6)
    @State private var zoomInfo: ZoomInfo?
    @State private var zoomFaktor: Double = 1
    @State private var pinchStart: Double?
    @State private var fokus: FokusMarke?

    // Kamera-Ersatz im Simulator
    @State private var beispielArt: Art = .essen
    @State private var fotoWahlOffen = false
    @State private var gewaehltesFoto: PhotosPickerItem?

    /// Wie lange die Bestätigung stehen bleibt. Zum Prüfen im Simulator: Startargument `-bestaetigung-sekunden 30`.
    static let anzeigeDauer: Duration = {
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-bestaetigung-sekunden"), i + 1 < a.count, let s = Double(a[i + 1]) { return .seconds(s) }
        return .seconds(5)
    }()

    static var istSimulator: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }

    static func startErlaubnis() -> KameraErlaubnis {
        if let erzwungen = DemoStart.erzwungeneErlaubnis() { return erzwungen }
        return istSimulator ? .erlaubt : .aktuell
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if erlaubnis == .erlaubt {
                sucher
                    .modusWischen($modus)
                    .ignoresSafeArea()
                if let fokus {
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(Color.yellow, lineWidth: 1.5)
                        .frame(width: 72, height: 72)
                        .position(fokus.punkt)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .transition(.opacity)
                        .id(fokus.id)
                }
                Color.black
                    .opacity(abdunkeln ? 0.55 : 0)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            } else {
                KameraErlaubnisAnsicht(erlaubnis: erlaubnis) {
                    Task { erlaubnis = await KameraErlaubnis.anfragen(); starten() }
                }
            }
            VStack(spacing: 0) {
                oben
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                Spacer(minLength: 12)
                if let bestaetigung {
                    BestaetigungsKarte(
                        bestaetigung: bestaetigung,
                        eintrag: bestaetigung.eintragId.flatMap { kern.speicher.eintrag($0) },
                        fotoURL: bestaetigung.eintragId.map { kern.fotoURL(fuer: $0) },
                        artWahlOffen: $artWahlOffen,
                        artWaehlen: artWaehlen,
                        aktion: eingabeOeffnen)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .id(bestaetigung.token)
                }
                bedienleiste
            }
            .modusWischen($modus)
            if modus == .status {
                // Statusbild mit eigener Kamera (Umriss, Waage); die Schnellkamera ruht so lange.
                StatusAufnahme(modus: $modus)
                    .transition(.opacity)
                    .zIndex(3)
            }
            if let stand = pruefung {
                // Nur die laufende Vorschau darf zurückschreiben: Sonst holt ein spätes Schreiben des Notizfelds
                // (beim Ausblenden nach „Passt“) eine leere zweite Vorschau auf den Bildschirm.
                FotoPruefungAnsicht(pruefung: Binding(get: { pruefung ?? stand },
                                                      set: { if pruefung?.token == $0.token { pruefung = $0 } }),
                                    passt: pruefungPasst, neuAufnehmen: pruefungVerwerfen, istTraining: pruefungIstTraining)
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .statusBarHidden()
        .sensoryFeedback(.impact(weight: .medium), trigger: ausloeserZaehler)
        .sensoryFeedback(.selection, trigger: artZaehler)
        .onCameraCaptureEvent(isEnabled: lautstaerkeAusloeser) { ereignis in
            // Beim Drücken auslösen (wie die System-Kamera), nicht beim Loslassen; die kurze Beruhigung vor der
            // Aufnahme fängt das Wackeln des Drucks ab.
            guard ereignis.phase == .began else { return }
            // In der Vorschau: Taste = „Passt“, danach sofort bereit für das nächste Foto.
            if pruefung != nil { pruefungPasst() } else { ausloesen() }
        }
        .onAppear {
            sichtbar = true
            sitzung.beiSystemZoom = { f in zoomFaktor = f }
            sitzung.blitz = Self.blitzModus(kern.einstellungen.blitz)
            starten()
            demoVorbereiten()
        }
        .task { await zoomLaden() }
        // In der Vorschau ist der Sucher verdeckt: Die Kamerataste bietet dann keinen Zoom mehr an.
        .onChange(of: pruefung != nil) { _, inVorschau in
            sitzung.kameratasteZoom(!inVorschau)
        }
        // „Kein Training“ aus der Sätze-Ansicht: normale Vorschau mit Notiz, „Passt“, „Neu aufnehmen“.
        .onChange(of: navigation.vorschauFuer) { _, id in
            guard let id else { return }
            navigation.vorschauFuer = nil
            var p = Pruefung()
            p.zustand = .fertig(id)
            withAnimation(.snappy) { pruefung = p }
        }
        .onDisappear {
            sichtbar = false
            sitzung.anhalten()
        }
        .onChange(of: modus) { alt, neu in
            if neu == .status { sitzung.anhalten() } else if alt == .status, sichtbar { starten() }
            // „Training“ gewählt und noch keine Übung offen: gleich die Liste anbieten.
            if neu == .training, kern.training.aktuelleUebung(jetzt: Zeitgeber.jetzt) == nil {
                trainingZaehler += 1
                navigation.blatt = .uebungWaehlen
            }
        }
        .onChange(of: phase) { _, neu in
            switch neu {
            case .active:
                if !Self.istSimulator, DemoStart.erzwungeneErlaubnis() == nil { erlaubnis = .aktuell }
                if sichtbar { starten() }
            case .background:
                // App verlassen, während die Vorschau offen ist: Das Foto gilt als bestätigt (es ist gespeichert).
                if pruefung != nil { pruefungPasst() }
                sitzung.anhalten()
            default:
                break
            }
        }
        .task(id: fristSchluessel) { await fristAbwarten() }
        .photosPicker(isPresented: $fotoWahlOffen, selection: $gewaehltesFoto, matching: .images)
        .onChange(of: gewaehltesFoto) { _, neu in
            guard let neu else { return }
            gewaehltesFoto = nil
            ausloesen(quelle: .auswahl(neu))
        }
    }

    // MARK: Sucher

    @ViewBuilder private var sucher: some View {
        if Self.istSimulator {
            // Simulator: Beispielfoto, Zoom als Vergrößerung, Tipp zeigt die Fokus-Marke.
            SimulatorSucher(art: beispielArt)
                .scaleEffect(max(1, zoomFaktor / (ZoomStufen.berechne(zoomInfo ?? ZoomStufen.beispiel).first(where: { $0.anzeige == 1 })?.faktor ?? 1)))
                .clipped()
                .contentShape(Rectangle())
                .gesture(MagnifyGesture().onChanged { pinch($0.magnification) }.onEnded { _ in pinch(nil) })
                .simultaneousGesture(SpatialTapGesture().onEnded { zeigeFokus($0.location) })
        } else {
            SucherVorschau(sitzung: sitzung, beiTipp: { zeigeFokus($0) }, beiPinch: { pinch($0) })
        }
    }

    // MARK: Blitz

    /// Blitz Auto → An → Aus (gemerkt). Standard Automatik: Bei Spiegeln und glänzenden Anzeigen überstrahlt Dauerblitz.
    private var blitzUmschalter: some View {
        let modus = kern.einstellungen.blitz
        return Button {
            trainingZaehler += 1
            let neu: String = switch modus {
            case "auto": "an"
            case "an": "aus"
            default: "auto"
            }
            kern.einstellungen.blitz = neu
            sitzung.blitz = Self.blitzModus(neu)
        } label: {
            Image(systemName: modus == "an" ? "bolt.fill" : modus == "aus" ? "bolt.slash.fill" : "bolt.badge.automatic.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(modus == "an" ? Color.yellow : Color.white)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color(white: 0.2)))
                .frame(width: 52, height: 52)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(modus == "an" ? "Blitz an" : modus == "aus" ? "Blitz aus" : "Blitz automatisch")
        .accessibilityHint("Doppeltippen: Automatik, an, aus")
    }

    static func blitzModus(_ s: String) -> AVCaptureDevice.FlashMode {
        switch s {
        case "an": .on
        case "aus": .off
        default: .auto
        }
    }

    // MARK: Zoom und Fokus

    private struct FokusMarke: Equatable {
        let id = UUID()
        var punkt: CGPoint
    }

    private func zeigeFokus(_ p: CGPoint) {
        let marke = FokusMarke(punkt: p)
        withAnimation(.easeOut(duration: 0.15)) { fokus = marke }
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            withAnimation(.easeIn(duration: 0.3)) { if fokus?.id == marke.id { fokus = nil } }
        }
    }

    private func zoomLaden() async {
        if Self.istSimulator {
            zoomInfo = ZoomStufen.beispiel
            zoomFaktor = 2
            return
        }
        for _ in 0..<40 {
            if let info = await sitzung.zoomInfo() {
                zoomInfo = info
                zoomFaktor = await sitzung.aktuellerZoom() ?? info.min
                return
            }
            try? await Task.sleep(for: .milliseconds(150))
        }
    }

    /// Pinch: Faktor relativ zum Beginn; `nil` = Ende.
    private func pinch(_ skala: Double?) {
        guard let info = zoomInfo else { return }
        guard let skala else { pinchStart = nil; return }
        if pinchStart == nil { pinchStart = zoomFaktor }
        let bereich = ZoomStufen.bereich(info)
        let neu = min(max((pinchStart ?? zoomFaktor) * skala, bereich.lowerBound), bereich.upperBound)
        zoomFaktor = neu
        if !Self.istSimulator { sitzung.zoomen(auf: neu, rampe: false) }
    }

    private func zoomStufeWaehlen(_ stufe: ZoomStufe) {
        zoomStufenZaehler += 1
        withAnimation(.snappy) { zoomFaktor = stufe.faktor }
        if !Self.istSimulator { sitzung.zoomen(auf: stufe.faktor, rampe: true) }
    }

    /// Schnellwahl über dem Auslöser: „0,5 · 1 · 2 · 5“; die aktive Stufe zeigt den genauen Wert („1,4×“).
    @ViewBuilder private var zoomLeiste: some View {
        if let info = zoomInfo, erlaubnis == .erlaubt {
            let stufen = ZoomStufen.berechne(info)
            let aktiv = ZoomStufen.aktiv(stufen, faktor: zoomFaktor)
            if stufen.count > 1 {
                HStack(spacing: 4) {
                    ForEach(stufen) { stufe in
                        let istAktiv = stufe == aktiv
                        Button {
                            zoomStufeWaehlen(stufe)
                        } label: {
                            Text(istAktiv ? ZoomStufen.text(zoomFaktor * (info.anzeigeFaktor > 0 ? info.anzeigeFaktor : 1)) + "×"
                                          : stufe.text)
                                .font(.footnote.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(istAktiv ? Color.yellow : Color.white)
                                .frame(width: istAktiv ? 44 : 36, height: istAktiv ? 44 : 36)
                                .background(Circle().fill(Color(white: istAktiv ? 0.08 : 0.2)))
                                .frame(width: 46, height: 46)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Zoom \(stufe.text)-fach")
                    }
                }
                .padding(4)
                .background(Capsule().fill(Color(white: 0.12).opacity(0.85)))
                .sensoryFeedback(.selection, trigger: zoomStufenZaehler)
                .animation(.snappy, value: aktiv)
            }
        }
    }

    private var lautstaerkeAusloeser: Bool {
        !Self.istSimulator && erlaubnis == .erlaubt && navigation.blatt == nil && sichtbar && modus != .status
    }

    // MARK: Oben: Hinweis oder „Letztes Foto“

    @ViewBuilder private var oben: some View {
        TimelineView(.periodic(from: .now, by: 30)) { kontext in
            Group {
                if let hinweis = navigation.hinweis {
                    HinweisLeiste(hinweis: hinweis) {
                        withAnimation(.snappy) { navigation.hinweis = nil }
                    }
                    .task(id: hinweis.id) {
                        try? await Task.sleep(for: .seconds(8))
                        withAnimation(.snappy) { if navigation.hinweis?.id == hinweis.id { navigation.hinweis = nil } }
                    }
                } else if let art = kern.training.wartetAufZweitesFoto(jetzt: Zeitgeber.von(kontext.date)) {
                    ZweitesFotoLeiste(art: art, waehlen: { navigation.blatt = .uebungWaehlen }, abbrechen: {
                        withAnimation(.snappy) { kern.training.zweitesFotoAbbrechen() }
                        navigation.zurOffenenUebung()
                    })
                } else if let u = kern.training.aktuelleUebung(jetzt: Zeitgeber.von(kontext.date)) {
                    TrainingsLeiste(traeger: u.traeger, fotos: u.fotos,
                                    saetze: { navigation.blatt = .saetze(u.traeger.id) },
                                    naechsteUebung: {
                                        trainingZaehler += 1
                                        withAnimation(.snappy) { kern.training.uebungAbschliessen() }
                                    })
                } else if let zu = kern.restFuer(jetzt: Zeitgeber.von(kontext.date)) {
                    RestLeiste(mahlzeit: zu) { withAnimation(.snappy) { kern.restAbbrechen() } }
                } else if let frisch = kern.frischesFoto(jetzt: Zeitgeber.von(kontext.date)), frisch.id != bestaetigung?.eintragId {
                    if let fotos = kern.kameraMahlzeit(frisch) {
                        // Mehrere Fotos mit Essen: die ganze Mahlzeit, nicht nur das letzte Foto (F55, Regel im Kern).
                        MahlzeitLeiste(fotos: fotos, jetzt: Zeitgeber.von(kontext.date)) {
                            UebersichtZustand.shared.heutePfad = [.mahlzeit(fotos.map(\.id))]
                            withAnimation(.snappy) { navigation.anfordern(.uebersicht(.heute)) }
                        }
                    } else {
                        LetztesFotoLeiste(eintrag: frisch, fotoURL: kern.fotoURL(fuer: frisch.id), jetzt: Zeitgeber.von(kontext.date)) {
                            navigation.zeigeEingabe(fuer: frisch)
                        }
                    }
                }
            }
            .transition(.move(edge: .top).combined(with: .opacity))
        }
        .animation(.snappy, value: navigation.hinweis)
        .animation(.snappy, value: kern.frischesFoto()?.id)
    }

    // MARK: Unten: Heute · Auslöser · Nur Text (Simulator: darüber „Beispiel“)

    private var bedienleiste: some View {
        VStack(spacing: 10) {
            HStack {
                if modus == .training { uebungWaehlenKnopf } else { Color.clear.frame(width: 52, height: 52) }
                Spacer(minLength: 4)
                zoomLeiste
                Spacer(minLength: 4)
                blitzUmschalter
            }
            .padding(.horizontal, 16)
            ModusLeiste(modus: $modus)
            bedienknoepfe
        }
        .padding(.top, 8)
        // Wie Apples Kamera: Die Bedienleiste wächst nur bis xxxLarge mit, sonst überlappen Zoom, Modus und Knöpfe.
        // Für größere Schrift zeigt langes Drücken die Beschriftung groß (Large Content Viewer).
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// Für Geräte, die Scotty auf dem Foto nicht erkennt: Übung direkt wählen statt fotografieren.
    private var uebungWaehlenKnopf: some View {
        Button {
            trainingZaehler += 1
            navigation.blatt = .uebungWaehlen
        } label: {
            Image(systemName: "dumbbell.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.white)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color(white: 0.2)))
                .frame(width: 52, height: 52)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Übung wählen")
        .accessibilityHint("Übung ohne Foto aus der Liste wählen")
    }

    private var bedienknoepfe: some View {
        HStack(alignment: .center) {
            LeistenKnopf("Heute", symbol: "sun.max") {
                withAnimation(.snappy) { navigation.anfordern(.uebersicht(.heute)) }
            }
            Spacer(minLength: 0)
            Ausloeser(aktiv: erlaubnis == .erlaubt) { ausloesen() }
                .offset(y: -11)
            Spacer(minLength: 0)
            // Für Vergessenes ohne Foto (Ausnahme von „alles mit Foto“): bewusst gleich ruhig wie „Heute“.
            LeistenKnopf("Nur Text", symbol: "text.alignleft") {
                navigation.blatt = .text
            }
            .accessibilityHint("Eintrag ohne Foto, wird als „ohne Foto“ gekennzeichnet")
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(Color.black.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .topTrailing) {
            if Self.istSimulator {
                beispielMenue
                    .padding(.trailing, 12)
                    .offset(y: -160)
            }
        }
    }

    private var beispielMenue: some View {
        Menu {
            Section("Beispielfoto (Simulator)") {
                Picker("Art", selection: $beispielArt) {
                    ForEach(Art.allCases) { art in
                        Label(art.name, systemImage: art.symbol).tag(art)
                    }
                }
            }
            Button("Aus Fotos wählen …", systemImage: "photo.on.rectangle") { fotoWahlOffen = true }
        } label: {
            // Nur im Simulator: kleine Kapsel über der Leiste (unten rechts sitzt „Nur Text“).
            Label("Beispiel: \(beispielArt.name)", systemImage: beispielArt.symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(Capsule().fill(Color(white: 0.2)))
        }
        .accessibilityLabel("Beispielfoto wählen, jetzt \(beispielArt.name)")
    }

    // MARK: Abläufe

    private func starten() {
        guard erlaubnis == .erlaubt else { return }
        if !Self.istSimulator { sitzung.starten() }
        kern.fotokette.aufnahmeVorbereiten()
    }

    private enum Quelle {
        case kamera
        case auswahl(PhotosPickerItem)
    }

    private func ausloesen(quelle: Quelle = .kamera) {
        guard erlaubnis == .erlaubt else { return }
        ausloeserZaehler += 1
        withAnimation(.easeOut(duration: 0.06)) { abdunkeln = true }
        Task {
            try? await Task.sleep(for: .milliseconds(110))
            withAnimation(.easeIn(duration: 0.2)) { abdunkeln = false }
        }
        artWahlOffen = false
        // Mit Vorschau (Standard): Vollbild zum Prüfen; sonst die kurze Bestätigung wie früher.
        let mitVorschau = kern.einstellungen.vorschauNachFoto
        let neu = Bestaetigung()
        let neuePruefung = Pruefung()
        if mitVorschau {
            withAnimation(.snappy) { pruefung = neuePruefung; bestaetigung = nil }
        } else {
            withAnimation(.snappy) { bestaetigung = neu }
        }
        let token = neu.token
        let pruefToken = neuePruefung.token
        let ersatz: Art? = Self.istSimulator ? beispielArt : nil
        let zeitpunkt = Zeitgeber.jetzt
        let uhr = Aufnahmezeiten(start: zeitpunkt)
        // Wie bei Apples Kamera ist sofort etwas zu sehen: das Sucherbild vom Moment des Drückens. Das fertig
        // gerechnete Foto ersetzt es, sobald es da ist.
        if mitVorschau, case .kamera = quelle, !Self.istSimulator {
            let sitzung = sitzung
            Task {
                let standbild = await Task.detached(priority: .userInitiated) { sitzung.standbild() }.value
                if let standbild, pruefung?.token == pruefToken, pruefung?.vorab == nil {
                    pruefung?.vorab = standbild
                    uhr.merke("Standbild sichtbar")
                }
            }
        }
        Task {
            do {
                let e = try await Hintergrundzeit.sichern("Foto speichern") {
                    let daten = try await fotoDaten(quelle)
                    uhr.merke("Foto geliefert")
                    // Sofort ein Vorschaubild aus der Aufnahme zeigen; Verkleinern, Erkennung und Speichern laufen
                    // danach weiter (das endgültige Bild wird nachgeladen).
                    if mitVorschau {
                        let vorab = await Task.detached(priority: .userInitiated) { Self.vorabBild(daten) }.value
                        if let vorab, pruefung?.token == pruefToken {
                            pruefung?.vorab = vorab
                            uhr.merke("Vorschau sichtbar")
                        }
                    }
                    let e = try await kern.fotokette.neuesFoto(daten, zeitpunkt: zeitpunkt, artErsatz: ersatz)
                    uhr.merke("gespeichert")
                    return e
                }
                if bestaetigung?.token == token {
                    withAnimation(.snappy) { bestaetigung?.zustand = .fertig(e.id) }
                }
                if verworfen.remove(pruefToken) != nil {
                    _ = try? await kern.verwerfen(e.id)
                } else if e.art == .training, e.gruppe != nil {
                    // Gerätefoto (bzw. Stapel zur offenen Übung): direkt die Sätze der Übung.
                    if pruefung?.token == pruefToken {
                        let notiz = pruefung?.notiz.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        if !notiz.isEmpty { _ = try? kern.setzeNotiz(notiz, fuer: e.id) }
                        withAnimation(.snappy) { pruefung = nil }
                    }
                    if bestaetigung?.token == token { withAnimation(.snappy) { bestaetigung = nil } }
                    navigation.blatt = .saetze(kern.training.saetzeZiel(fuer: e.id))
                    uhr.merke("Sätze sichtbar")
                } else if pruefung?.token == pruefToken {
                    withAnimation(.snappy) { pruefung?.zustand = .fertig(e.id) }
                } else if let notiz = offeneNotizen.removeValue(forKey: pruefToken) {
                    _ = try? kern.setzeNotiz(notiz, fuer: e.id)
                }
            } catch {
                if bestaetigung?.token == token {
                    withAnimation(.snappy) { bestaetigung?.zustand = .fehler(error.localizedDescription) }
                }
                if pruefung?.token == pruefToken {
                    withAnimation(.snappy) { pruefung?.zustand = .fehler(error.localizedDescription) }
                }
                offeneNotizen[pruefToken] = nil
                verworfen.remove(pruefToken)
            }
        }
    }

    /// Schnelles Vorschaubild (1600 px, Ausrichtung eingerechnet) direkt aus den Aufnahmedaten.
    nonisolated static func vorabBild(_ daten: Data) -> UIImage? {
        guard let q = CGImageSourceCreateWithData(daten as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(q, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                 kCGImageSourceCreateThumbnailWithTransform: true,
                                                                 kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary)
        else { return nil }
        return UIImage(cgImage: cg)
    }

    private func fotoDaten(_ quelle: Quelle) async throws -> Data {
        switch quelle {
        case .auswahl(let item):
            guard let d = try await item.loadTransferable(type: Data.self) else { throw KameraFehler.keineDaten }
            return d
        case .kamera:
            if Self.istSimulator {
                let art = beispielArt
                let variante = Int.random(in: 0...1)
                // Zum Prüfen des langsamen Speicherns: Startargument `-foto-verzoegerung 4`.
                let a = ProcessInfo.processInfo.arguments
                if let i = a.firstIndex(of: "-foto-verzoegerung"), i + 1 < a.count, let s = Double(a[i + 1]) {
                    try? await Task.sleep(for: .seconds(s))
                }
                return await Task.detached(priority: .userInitiated) { Beispielfotos.jpeg(art, variante: variante) }.value
            }
            return try await sitzung.foto()
        }
    }

    // MARK: Vorschau

    /// „Passt“: Notiz übernehmen (falls getippt), zurück zum Sucher. Ist das Foto noch nicht fertig gespeichert,
    /// wird die Notiz nachgetragen, sobald es da ist.
    private func pruefungPasst() {
        guard let p = pruefung else { return }
        let notiz = p.notiz.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notiz.isEmpty {
            if let id = p.eintragId {
                _ = try? kern.setzeNotiz(notiz, fuer: id)
            } else {
                offeneNotizen[p.token] = notiz
            }
        }
        withAnimation(.snappy) { pruefung = nil }
        // Ist eine Übung offen (z. B. Wasser zwischen zwei Sätzen), geht es zurück in ihre Sätze.
        navigation.zurOffenenUebung()
    }

    /// „Ist Training → Sätze“: Foto war doch ein Gerät.
    private func pruefungIstTraining() {
        guard let p = pruefung, let id = p.eintragId else { return }
        let notiz = p.notiz.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notiz.isEmpty { _ = try? kern.setzeNotiz(notiz, fuer: id) }
        Task {
            do {
                let traeger = try await kern.training.istTraining(id)
                withAnimation(.snappy) { pruefung = nil }
                navigation.blatt = .saetze(traeger)
            } catch {
                pruefung?.zustand = .fehler(error.localizedDescription)
            }
        }
    }

    /// „Neu aufnehmen“: Eintrag verwerfen (ganz entfernen, wenn noch nicht im Eingang, sonst Löschmarke).
    private func pruefungVerwerfen() {
        guard let id = pruefung?.eintragId else {
            // Noch nicht fertig gespeichert: vormerken, das Foto wird gleich nach dem Speichern verworfen.
            if let p = pruefung, p.zustand == .speichert { verworfen.insert(p.token) }
            withAnimation(.snappy) { pruefung = nil }
            return
        }
        Task {
            _ = try? await kern.verwerfen(id)
            withAnimation(.snappy) { pruefung = nil }
            navigation.zurOffenenUebung()
        }
    }

    private func artWaehlen(_ art: Art) {
        guard let id = bestaetigung?.eintragId else { return }
        artZaehler += 1
        withAnimation(.snappy) {
            artWahlOffen = false
            bestaetigung?.runde += 1
        }
        Task { _ = try? await kern.setzeArt(art, fuer: id) }
    }

    private func eingabeOeffnen(_ e: Eintrag) {
        navigation.zeigeEingabe(fuer: e)
        withAnimation(.snappy) {
            bestaetigung = nil
            artWahlOffen = false
        }
    }

    // MARK: Frist der Bestätigung

    private struct FristSchluessel: Hashable {
        var token: UUID?
        var fertig: Bool
        var runde: Int
        var wahlOffen: Bool
        var blattOffen: Bool
    }

    private var fristSchluessel: FristSchluessel {
        FristSchluessel(token: bestaetigung?.token,
                        fertig: bestaetigung.map { $0.zustand != .speichert } ?? false,
                        runde: bestaetigung?.runde ?? 0,
                        wahlOffen: artWahlOffen,
                        blattOffen: navigation.blatt != nil)
    }

    private func fristAbwarten() async {
        guard let b = bestaetigung, !b.bleibt, b.zustand != .speichert, !artWahlOffen, navigation.blatt == nil else { return }
        do { try await Task.sleep(for: Self.anzeigeDauer) } catch { return }
        if bestaetigung?.token == b.token {
            withAnimation(.snappy) { bestaetigung = nil }
        }
    }

    // MARK: Demo (Bildschirmfotos)

    private func demoVorbereiten() {
        guard let ziel = kern.demoZiel else { return }
        if let art = DemoStart.beispielArt(ziel) { beispielArt = art }
        if DemoStart.zeigtVorschau(ziel) {
            Task {
                guard let id = await DemoStart.warteAufDemoFoto() else { return }
                var p = Pruefung()
                p.zustand = .fertig(id)
                pruefung = p
            }
            return
        }
        guard DemoStart.zeigtBestaetigung(ziel) else { return }
        Task {
            guard let id = await DemoStart.warteAufDemoFoto() else { return }
            var b = Bestaetigung()
            b.zustand = .fertig(id)
            b.bleibt = true
            bestaetigung = b
            artWahlOffen = ziel == "artwahl"
        }
    }
}

/// Ersatz für den Sucher im Simulator: zeigt das gewählte Beispielfoto vollflächig.
private struct SimulatorSucher: View {
    let art: Art
    @State private var bild: UIImage?

    var body: some View {
        GeometryReader { geo in
            // Wie auf dem iPhone: Sucher im Seitenverhältnis 3:4, mittig, schwarze Ränder.
            ZStack {
                Color.black
                ZStack {
                    Color(white: 0.12)
                    if let bild {
                        Image(uiImage: bild)
                            .resizable()
                            .scaledToFit()
                    }
                }
                .frame(width: geo.size.width, height: geo.size.width * 4 / 3)
                .clipped()
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .task(id: art) {
            let a = art
            let daten = await Task.detached(priority: .userInitiated) { Beispielfotos.jpeg(a, variante: 0) }.value
            bild = UIImage(data: daten)
        }
        .accessibilityLabel("Simulator: Beispielfoto \(art.name) statt Kamerabild")
    }
}

/// Erklärung bzw. Weg in die Einstellungen, solange die Kamera nicht erlaubt ist.
struct KameraErlaubnisAnsicht: View {
    let erlaubnis: KameraErlaubnis
    let anfragen: () -> Void
    @Environment(ScottyKern.self) private var kern
    @Environment(\.openURL) private var oeffneURL

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: erlaubnis == .nichtGefragt ? "camera.fill" : "camera.badge.ellipsis")
                .font(.system(size: 44, weight: .regular))
                .foregroundStyle(Color.accentColor)
                .padding(.bottom, 4)
            Text(titel)
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
            Text(text)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Group {
                if erlaubnis == .nichtGefragt {
                    Button("Kamera erlauben", action: anfragen)
                } else {
                    Button("Einstellungen öffnen") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { oeffneURL(url) }
                    }
                }
            }
            .buttonStyle(AkzentKnopfStil(volleBreite: true, hoehe: 52))
            .padding(.top, 8)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: 440)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }

    private var titel: String {
        switch erlaubnis {
        case .nichtGefragt: "Scotty braucht die Kamera"
        case .gesperrt: "Kamera ist gesperrt"
        default: "Kamera ist ausgeschaltet"
        }
    }

    private var text: String {
        switch erlaubnis {
        case .nichtGefragt:
            "Jeder Eintrag beginnt mit einem Foto: Essen, Getränk, Gerät im Studio oder Waage. "
                + "Die Fotos bleiben auf deinem iPhone."
        case .gesperrt:
            "Die Kamera ist auf diesem iPhone eingeschränkt, zum Beispiel über Bildschirmzeit. "
                + "Gib sie dort für Scotty frei."
        default:
            "Ohne Kamera kann Scotty keine Fotos aufnehmen. Schalte sie in den Einstellungen bei Scotty unter „Kamera“ ein."
        }
    }
}

/// Zeitmessung einer Aufnahme (Log „Scotty/Kamera“, in der Konsole bzw. mit `log stream` sichtbar):
/// Tastendruck → Foto geliefert → Vorschau sichtbar → gespeichert → Sätze sichtbar.
@MainActor
final class Aufnahmezeiten {
    static let log = Logger(subsystem: "de.jopfattheicher.scotty", category: "Kamera")
    let start: Date
    init(start: Date) { self.start = start }
    func merke(_ schritt: String) {
        let ms = Int(Zeitgeber.jetzt.timeIntervalSince(start) * 1000)
        Self.log.info("Aufnahme: \(schritt, privacy: .public) nach \(ms) ms")
    }
}
