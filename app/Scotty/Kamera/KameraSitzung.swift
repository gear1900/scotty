@preconcurrency import AVFoundation
import CoreImage
import OSLog
import UIKit

/// Kamera-Berechtigung in Klartext-Zuständen.
enum KameraErlaubnis: Equatable, Sendable {
    case nichtGefragt
    case erlaubt
    case abgelehnt
    case gesperrt   // z. B. Bildschirmzeit/Profil

    static var aktuell: KameraErlaubnis {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: .erlaubt
        case .notDetermined: .nichtGefragt
        case .restricted: .gesperrt
        default: .abgelehnt
        }
    }

    static func anfragen() async -> KameraErlaubnis {
        _ = await AVCaptureDevice.requestAccess(for: .video)
        return aktuell
    }
}

enum KameraFehler: Error, LocalizedError {
    case nichtBereit
    case keineDaten

    var errorDescription: String? {
        switch self {
        case .nichtBereit: "Die Kamera ist noch nicht bereit."
        case .keineDaten: "Das Foto konnte nicht gelesen werden."
        }
    }
}

/// Zoom-Daten des Kamerageräts (für Schnellwahl-Knöpfe und Pinch).
struct ZoomInfo: Equatable, Sendable {
    /// `videoZoomFactor`-Bereich, den das Gerät erlaubt.
    var min: Double
    var max: Double
    /// Umschaltpunkte des virtuellen Mehrfachkamera-Geräts (z. B. [2, 10] beim Dreifach-Kamerasystem).
    var umschaltpunkte: [Double]
    /// Faktor für die Anzeige (Dreifach-/Doppel-Weitwinkel: 0,5 → videoZoomFactor 1 heißt „0,5×“).
    var anzeigeFaktor: Double
}

/// Hält die AVCaptureSession. Alle Zugriffe auf Sitzung und Ausgabe laufen über die eigene serielle Warteschlange;
/// deshalb ist die Klasse `@unchecked Sendable`.
final class KameraSitzung: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()
    private let ausgabe = AVCapturePhotoOutput()
    /// Liefert das letzte Sucherbild als Standbild für die Vorschau direkt nach dem Auslösen.
    private let sucherbilder = AVCaptureVideoDataOutput()
    private let standbildPuffer = StandbildPuffer()
    private static let bildKontext = CIContext(options: [.cacheIntermediates: false])
    fileprivate let warteschlange = DispatchQueue(label: "de.jopfattheicher.scotty.kamera", qos: .userInitiated)
    private var eingerichtet = false
    fileprivate var geraet: AVCaptureDevice?
    private var drehung: AVCaptureDevice.RotationCoordinator?
    private var empfaenger: [Int64: FotoEmpfaenger] = [:]
    /// Anhalten wurde verlangt, während noch ein Foto unterwegs war: erst nach dem letzten Foto anhalten,
    /// sonst bricht AVFoundation die Aufnahme ab und das Foto ist verloren.
    private var anhaltenNachFoto = false
    /// Lage aus dem Beschleunigungssensor (Aufnahme-Drehung, auch bei flach gehaltenem iPhone stabil).
    let lage = LageMesser()
    fileprivate var steuerung: KameraSteuerungsDelegat?
    fileprivate var zoomRegler: AVCaptureControl?
    private var motivBeobachter: NSObjectProtocol?
    private var objektivBeobachter: NSKeyValueObservation?
    /// Start der Sitzung: Belichtung/Fokus brauchen danach einen Moment (sonst dunkle, unscharfe Erstbilder).
    private var gestartetUm: Date?
    /// Blitz: Automatik (Standard), an oder aus.
    var blitz: AVCaptureDevice.FlashMode = .auto
    /// Meldet Zoom-Änderungen über die Kamerataste (System-Zoomregler) an die Oberfläche.
    var beiSystemZoom: (@MainActor (Double) -> Void)?

    /// Startet die Sitzung (richtet sie beim ersten Mal ein). Kehrt sofort zurück.
    func starten() {
        lage.starten()
        warteschlange.async { [self] in
            anhaltenNachFoto = false
            einrichten()
            if eingerichtet, !session.isRunning {
                session.startRunning()
                gestartetUm = Date()
                // Das Limit ging beim Start offenbar verloren (Studiofotos vom 23.11.: 1/25–1/33 s statt 1/60 s).
                if let g = geraet { belichtungBegrenzen(g) }
            }
        }
    }

    func anhalten() {
        lage.anhalten()
        warteschlange.async { [self] in
            if !empfaenger.isEmpty {
                anhaltenNachFoto = true
            } else if session.isRunning {
                session.stopRunning()
                standbildPuffer.leeren()
            }
        }
    }

    /// Läuft auf der Warteschlange, sobald ein Foto fertig ist.
    private func fotoFertig(_ nummer: Int64) {
        empfaenger[nummer] = nil
        if empfaenger.isEmpty, anhaltenNachFoto {
            anhaltenNachFoto = false
            if session.isRunning { session.stopRunning() }
            standbildPuffer.leeren()
        }
    }

    private func einrichten() {
        guard !eingerichtet else { return }
        // Virtuelles Mehrfachkamera-Gerät, wenn vorhanden: Zoom über alle Objektive, und bei kleinen, nahen Motiven
        // (Waagen-Anzeige, Etikett) schaltet das System selbst auf das Ultraweitwinkel (Makro).
        let typen: [AVCaptureDevice.DeviceType] = [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera,
                                                   .builtInWideAngleCamera]
        guard let geraet = typen.lazy.compactMap({ AVCaptureDevice.default($0, for: .video, position: .back) }).first
                ?? AVCaptureDevice.default(for: .video),
              let eingang = try? AVCaptureDeviceInput(device: geraet) else { return }
        session.beginConfiguration()
        session.sessionPreset = .photo
        if session.canAddInput(eingang) { session.addInput(eingang) }
        if session.canAddOutput(ausgabe) {
            session.addOutput(ausgabe)
            ausgabe.maxPhotoQualityPrioritization = .quality
            // Fotogröße: das größte Format bis 12 MP (48 MP wäre langsam und wird ohnehin auf 2048 px verkleinert).
            let groessen = geraet.activeFormat.supportedMaxPhotoDimensions
            if let g = groessen.filter({ Int($0.width) * Int($0.height) <= 12_200_000 }).max(by: { $0.width < $1.width })
                ?? groessen.first {
                ausgabe.maxPhotoDimensions = g
            }
            schnellaufnahmeEinschalten()
        }
        // Sucherbilder für das Standbild. Kostet es die Sofortauslösung, fliegt die Ausgabe wieder raus.
        sucherbilder.alwaysDiscardsLateVideoFrames = true
        sucherbilder.setSampleBufferDelegate(standbildPuffer, queue: standbildPuffer.schlange)
        if session.canAddOutput(sucherbilder) {
            let vorher = ausgabe.isZeroShutterLagSupported
            session.addOutput(sucherbilder)
            if vorher, !ausgabe.isZeroShutterLagSupported {
                session.removeOutput(sucherbilder)
            }
            schnellaufnahmeEinschalten()
        }
        session.commitConfiguration()
        Self.log.info("Kamera: Sofortauslösung \(self.ausgabe.isZeroShutterLagEnabled, privacy: .public), schnelle Folge \(self.ausgabe.isResponsiveCaptureEnabled, privacy: .public), Standbild \(self.session.outputs.contains(self.sucherbilder), privacy: .public)")
        if (try? geraet.lockForConfiguration()) != nil {
            // Dauerhafter Autofokus und dauerhafte Belichtung als Normalzustand; keine Bereichsbeschränkung, kein
            // „weicher“ Video-Fokus (der ist für Filme und fokussiert langsamer).
            if geraet.isFocusModeSupported(.continuousAutoFocus) { geraet.focusMode = .continuousAutoFocus }
            if geraet.isExposureModeSupported(.continuousAutoExposure) { geraet.exposureMode = .continuousAutoExposure }
            if geraet.isSmoothAutoFocusSupported { geraet.isSmoothAutoFocusEnabled = false }
            if geraet.isAutoFocusRangeRestrictionSupported { geraet.autoFocusRangeRestriction = .none }
            if geraet.isLowLightBoostSupported { geraet.automaticallyEnablesLowLightBoostWhenAvailable = true }
            geraet.isSubjectAreaChangeMonitoringEnabled = true
            geraet.unlockForConfiguration()
        }
        if geraet.isVirtualDevice, (try? geraet.lockForConfiguration()) != nil {
            // Automatik: Bei „1×“ ist das Hauptobjektiv (mit optischer Stabilisierung) aktiv; laut Header wechselt das
            // System nur, wenn Fokus oder Belichtung die Grenzen des aktiven Objektivs überschreiten (z. B. Makro).
            // Eine Bedingung „nur bei Nahbereich“ gibt es im SDK nicht (nur Zoom-, Fokusmodus- und Belichtungswechsel);
            // `.restricted` würde das automatische Makro für Waagen-Anzeigen verhindern – darum bleibt es bei `.auto`.
            geraet.setPrimaryConstituentDeviceSwitchingBehavior(.auto, restrictedSwitchingBehaviorConditions: [])
            // Start wie die System-Kamera beim Hauptobjektiv („1×“).
            let start = geraet.virtualDeviceSwitchOverVideoZoomFactors.first.map { CGFloat(truncating: $0) } ?? 1
            if geraet.deviceType != .builtInDualCamera,
               start >= geraet.minAvailableVideoZoomFactor, start <= geraet.maxAvailableVideoZoomFactor {
                geraet.videoZoomFactor = start
            }
            geraet.unlockForConfiguration()
        }
        systemZoomEinrichten(geraet)
        // Belichtungszeit je aktivem Objektiv begrenzen (Makro auf dem Ultraweitwinkel verwackelte mit 1/30 s).
        belichtungBegrenzen(geraet)
        if geraet.isVirtualDevice {
            objektivBeobachter = geraet.observe(\.activePrimaryConstituent, options: [.new]) { [weak self] _, _ in
                guard let sitzung = self else { return }
                sitzung.warteschlange.async {
                    if let g = sitzung.geraet { sitzung.belichtungBegrenzen(g) }
                }
            }
        }
        // Nach einem Tipp-Fokus: ändert sich das Motiv, zurück zu dauerhaftem Fokus/Belichtung.
        motivBeobachter = NotificationCenter.default.addObserver(
            forName: AVCaptureDevice.subjectAreaDidChangeNotification, object: geraet, queue: nil
        ) { [weak self] _ in self?.automatischFokussieren() }
        gestartetUm = Date()
        self.geraet = geraet
        drehung = AVCaptureDevice.RotationCoordinator(device: geraet, previewLayer: nil)
        eingerichtet = true
    }

    static let log = Logger(subsystem: "de.jopfattheicher.scotty", category: "Kamera")

    /// Wie Apples eigene Kamera (Entscheid 2026-11-23: „genau so schnell“): Sofortauslösung (Zero Shutter Lag – das Foto
    /// entsteht aus den Sucherbildern im Moment des Drückens, also VOR dem Wackeln durch den Druck), dazu
    /// „responsive capture“ (das nächste Foto startet, während das vorige noch gerechnet wird) und, wenn der Nutzer sehr
    /// schnell hintereinander auslöst, lieber etwas weniger Rechenaufwand als ein verpasstes Bild. Die Qualität
    /// bleibt `.quality` (Mehrbild-Fusion), so macht es die System-Kamera auch.
    /// Läuft auf der Warteschlange innerhalb von `beginConfiguration`/`commitConfiguration`.
    private func schnellaufnahmeEinschalten() {
        if ausgabe.isZeroShutterLagSupported { ausgabe.isZeroShutterLagEnabled = true }
        if ausgabe.isResponsiveCaptureSupported { ausgabe.isResponsiveCaptureEnabled = true }
        if ausgabe.isFastCapturePrioritizationSupported { ausgabe.isFastCapturePrioritizationEnabled = true }
    }

    /// Das letzte Sucherbild, aufrecht gedreht – für die Vorschau im selben Augenblick wie der Tastendruck.
    /// Das fertig gerechnete Foto ersetzt es, sobald es da ist. Darf von jedem Thread aus gerufen werden.
    func standbild() -> UIImage? {
        guard let puffer = standbildPuffer.letztes else { return nil }
        let bild = CIImage(cvPixelBuffer: puffer)
        guard let cg = Self.bildKontext.createCGImage(bild, from: bild.extent) else { return nil }
        // Die Sucherbilder liegen wie der Sensor (quer); gedreht wird wie beim Foto nach dem Beschleunigungssensor.
        let richtung: UIImage.Orientation = switch Int(lage.aktuell.winkelRueckkamera.rounded()) {
        case 90: .right
        case 180: .down
        case 270: .left
        default: .up
        }
        return UIImage(cgImage: cg, scale: 1, orientation: richtung)
    }

    /// Nimmt ein Foto auf und liefert die Bilddaten (JPEG). Mehrere Aufnahmen dürfen sich überlappen.
    /// Mit Sofortauslösung ohne Wartezeit; nur ohne sie (oder mit Blitz) vorher kurz warten, bis Fokus und
    /// Belichtung stehen und das iPhone nach dem Drücken nicht mehr wackelt.
    func foto() async throws -> Data {
        await beruhigen()
        return try await withCheckedThrowingContinuation { (fortsetzung: CheckedContinuation<Data, Error>) in
            warteschlange.async { [self] in
                guard session.isRunning, ausgabe.connection(with: .video) != nil else {
                    fortsetzung.resume(throwing: KameraFehler.nichtBereit)
                    return
                }
                let einstellungen: AVCapturePhotoSettings
                if ausgabe.availablePhotoCodecTypes.contains(.jpeg) {
                    einstellungen = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                } else {
                    einstellungen = AVCapturePhotoSettings()
                }
                // Entscheid 2026-11-23: Bildqualität wie die System-Kamera, darum immer Mehrbild-Fusion.
                einstellungen.photoQualityPrioritization = .quality
                einstellungen.maxPhotoDimensions = ausgabe.maxPhotoDimensions
                if ausgabe.supportedFlashModes.contains(blitz) { einstellungen.flashMode = blitz }
                // Drehung aus dem Beschleunigungssensor (bei flachem iPhone die letzte eindeutige Lage,
                // anfangs Hochformat); der RotationCoordinator nur als Ersatz.
                if let verbindung = ausgabe.connection(with: .video) {
                    var winkel = lage.aktuell.winkelRueckkamera
                    if !verbindung.isVideoRotationAngleSupported(winkel), let drehung {
                        winkel = drehung.videoRotationAngleForHorizonLevelCapture
                    }
                    if verbindung.isVideoRotationAngleSupported(winkel) { verbindung.videoRotationAngle = winkel }
                }
                let nummer = einstellungen.uniqueID
                let e = FotoEmpfaenger { [weak self] ergebnis in
                    fortsetzung.resume(with: ergebnis)
                    guard let self else { return }
                    self.warteschlange.async { self.fotoFertig(nummer) }
                }
                empfaenger[nummer] = e
                ausgabe.capturePhoto(with: einstellungen, delegate: e)
            }
        }
    }
}

// MARK: - Zoom und Fokus

extension KameraSitzung {
    /// Wartet vor dem Auslösen – aber nur, wenn es etwas bringt. Mit Sofortauslösung stammt das Foto aus den
    /// Sucherbildern vom Moment des Drückens: Warten würde nur verzögern. Dann wird höchstens direkt nach dem Start
    /// kurz gewartet, bis Fokus und Belichtung stehen. Ohne Sofortauslösung (ältere Geräte, Blitz „an“) wie bisher:
    /// Fokus/Belichtung fertig und kaum Bewegung (`KameraRuhe`), höchstens `grenze`.
    func beruhigen() async {
        let start = Date()
        let stand = await withCheckedContinuation { (f: CheckedContinuation<(frisch: Bool, nah: Bool, dunkel: Bool, sofort: Bool), Never>) in
            warteschlange.async { [self] in
                f.resume(returning: (
                    frisch: gestartetUm.map { Date().timeIntervalSince($0) < 0.8 } ?? false,
                    nah: geraet?.activePrimaryConstituent?.deviceType == .builtInUltraWideCamera,
                    dunkel: geraet.map { KameraRuhe.qualitaetNoetig(iso: $0.iso, belichtung: $0.exposureDuration.seconds) } ?? false,
                    sofort: ausgabe.isZeroShutterLagEnabled && blitz != .on))
            }
        }
        if stand.sofort, !stand.frisch { return }
        let grenze = stand.sofort ? KameraRuhe.maxWartenSofortStart
            : KameraRuhe.wartezeit(frischGestartet: stand.frisch, nah: stand.nah, dunkel: stand.dunkel)
        while Date().timeIntervalSince(start) < grenze {
            let justiert = await withCheckedContinuation { (f: CheckedContinuation<Bool, Never>) in
                warteschlange.async { [self] in
                    f.resume(returning: geraet.map { $0.isAdjustingFocus || $0.isAdjustingExposure } ?? false)
                }
            }
            if stand.sofort {
                if !justiert { return }
            } else if KameraRuhe.bereit(justiert: justiert, bewegung: lage.bewegung,
                                        seitStart: Date().timeIntervalSince(start), frischGestartet: stand.frisch,
                                        nah: stand.nah, dunkel: stand.dunkel) { return }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    /// Längste Belichtungszeit nach aktivem Objektiv setzen (ISO darf dafür steigen). Läuft auf der Warteschlange.
    fileprivate func belichtungBegrenzen(_ g: AVCaptureDevice) {
        let aktiv = g.activePrimaryConstituent ?? g
        let ziel = KameraRuhe.maxBelichtung(ultraweit: aktiv.deviceType == .builtInUltraWideCamera,
                                            tele: aktiv.deviceType == .builtInTelephotoCamera)
        let format = g.activeFormat
        let sekunden = min(max(ziel, format.minExposureDuration.seconds), format.maxExposureDuration.seconds)
        guard (try? g.lockForConfiguration()) != nil else { return }
        defer { g.unlockForConfiguration() }
        g.activeMaxExposureDuration = CMTime(seconds: sekunden, preferredTimescale: 1_000_000)
    }

    /// Zoom-Daten, sobald die Kamera eingerichtet ist (sonst `nil`).
    func zoomInfo() async -> ZoomInfo? {
        await withCheckedContinuation { fortsetzung in
            warteschlange.async { [self] in
                guard let g = geraet else { fortsetzung.resume(returning: nil); return }
                fortsetzung.resume(returning: ZoomInfo(
                    min: Double(g.minAvailableVideoZoomFactor),
                    max: Double(min(g.maxAvailableVideoZoomFactor, g.activeFormat.videoMaxZoomFactor)),
                    umschaltpunkte: g.virtualDeviceSwitchOverVideoZoomFactors.map(\.doubleValue),
                    anzeigeFaktor: Double(g.displayVideoZoomFactorMultiplier)))
            }
        }
    }

    /// Aktueller `videoZoomFactor`.
    func aktuellerZoom() async -> Double? {
        await withCheckedContinuation { fortsetzung in
            warteschlange.async { [self] in fortsetzung.resume(returning: geraet.map { Double($0.videoZoomFactor) }) }
        }
    }

    /// Zoom setzen: `rampe` = sanft (Schnellwahl), sonst sofort (Pinch).
    func zoomen(auf faktor: Double, rampe: Bool) {
        warteschlange.async { [self] in
            guard let g = geraet, (try? g.lockForConfiguration()) != nil else { return }
            defer { g.unlockForConfiguration() }
            let ziel = CGFloat(Swift.min(Swift.max(faktor, Double(g.minAvailableVideoZoomFactor)),
                                         Double(Swift.min(g.maxAvailableVideoZoomFactor, g.activeFormat.videoMaxZoomFactor))))
            if rampe { g.ramp(toVideoZoomFactor: ziel, withRate: 8) } else { g.videoZoomFactor = ziel }
        }
    }

    /// Fokus und Belichtung auf einen Punkt (Gerätekoordinaten 0…1, wie `captureDevicePointConverted`).
    func fokussieren(auf punkt: CGPoint) {
        warteschlange.async { [self] in
            guard let g = geraet, (try? g.lockForConfiguration()) != nil else { return }
            defer { g.unlockForConfiguration() }
            if g.isFocusPointOfInterestSupported, g.isFocusModeSupported(.autoFocus) {
                g.focusPointOfInterest = punkt
                g.focusMode = .autoFocus
            }
            // Belichtung auf den Punkt, aber dauerhaft nachregelnd – `.autoExpose` würde danach sperren (dunkel,
            // wenn der Punkt hell war und der Nutzer dann woanders hin hält).
            if g.isExposurePointOfInterestSupported, g.isExposureModeSupported(.continuousAutoExposure) {
                g.exposurePointOfInterest = punkt
                g.exposureMode = .continuousAutoExposure
            }
            // Bewegt sich das Bild danach deutlich, stellt die Kamera wieder selbst scharf (siehe Beobachter).
            g.isSubjectAreaChangeMonitoringEnabled = true
        }
    }

    /// Zurück zu durchgehendem Autofokus (nach Motivwechsel).
    func automatischFokussieren() {
        warteschlange.async { [self] in
            guard let g = geraet, (try? g.lockForConfiguration()) != nil else { return }
            defer { g.unlockForConfiguration() }
            if g.isFocusModeSupported(.continuousAutoFocus) {
                g.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5)
                g.focusMode = .continuousAutoFocus
            }
            if g.isExposureModeSupported(.continuousAutoExposure) {
                g.exposurePointOfInterest = CGPoint(x: 0.5, y: 0.5)
                g.exposureMode = .continuousAutoExposure
            }
            g.isSubjectAreaChangeMonitoringEnabled = true
        }
    }

    /// Zoom über die Kamerataste (iPhone 16/17): System-Zoomregler als Steuerelement der Sitzung.
    /// Läuft auf der Warteschlange während `einrichten()`.
    fileprivate func systemZoomEinrichten(_ g: AVCaptureDevice) {
        guard session.supportsControls else { return }
        let regler = AVCaptureSystemZoomSlider(device: g) { [weak self] faktor in
            self?.beiSystemZoom?(Double(faktor))
        }
        let delegat = KameraSteuerungsDelegat()
        session.setControlsDelegate(delegat, queue: warteschlange)
        steuerung = delegat
        zoomRegler = regler
        session.beginConfiguration()
        if session.canAddControl(regler) { session.addControl(regler) }
        session.commitConfiguration()
    }

    /// Zoomregler der Kamerataste an- oder abmelden. In der Vorschau nach dem Foto ist der Sucher nicht zu sehen:
    /// Dann soll die Taste auch keinen Zoom mehr anbieten. Auslösen („Passt“) geht weiter über das Tastenereignis.
    func kameratasteZoom(_ an: Bool) {
        warteschlange.async { [weak self] in
            guard let self, self.session.supportsControls, let regler = self.zoomRegler else { return }
            let angemeldet = self.session.controls.contains { $0 === regler }
            guard an != angemeldet else { return }
            self.session.beginConfiguration()
            if an {
                if self.session.canAddControl(regler) { self.session.addControl(regler) }
            } else {
                self.session.removeControl(regler)
            }
            self.session.commitConfiguration()
        }
    }
}

/// Pflicht-Delegat für Steuerelemente der Kamerataste (ohne Delegat bleiben sie inaktiv).
final class KameraSteuerungsDelegat: NSObject, AVCaptureSessionControlsDelegate, @unchecked Sendable {
    func sessionControlsDidBecomeActive(_ session: AVCaptureSession) {}
    func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) {}
    func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) {}
}

/// Merkt sich das jeweils letzte Sucherbild (nur ein Verweis, kein Kopieren).
final class StandbildPuffer: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let schlange = DispatchQueue(label: "de.jopfattheicher.scotty.kamera.standbild", qos: .userInitiated)
    private let sperre = NSLock()
    private var bild: CVPixelBuffer?

    var letztes: CVPixelBuffer? { sperre.withLock { bild } }

    func leeren() { sperre.withLock { bild = nil } }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let neu = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        sperre.withLock { bild = neu }
    }
}

/// Empfängt genau ein Foto.
private final class FotoEmpfaenger: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let fertig: (Result<Data, Error>) -> Void
    private var gemeldet = false

    init(fertig: @escaping (Result<Data, Error>) -> Void) {
        self.fertig = fertig
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard !gemeldet else { return }
        gemeldet = true
        if let error {
            fertig(.failure(error))
        } else if let daten = photo.fileDataRepresentation() {
            fertig(.success(daten))
        } else {
            fertig(.failure(KameraFehler.keineDaten))
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        guard !gemeldet else { return }
        gemeldet = true
        fertig(.failure(error ?? KameraFehler.keineDaten))
    }
}
