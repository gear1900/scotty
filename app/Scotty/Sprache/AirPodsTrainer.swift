@preconcurrency import AVFoundation
import Observation
import OSLog
@preconcurrency import Speech
import SwiftUI

/// Sprechen im Training: Bei offener Übung und offener App „Sprechen“ tippen, nach dem kurzen Ton sprechen, Scotty merkt
/// das Ende selbst und sagt (mit AirPods im Ohr), was gespeichert ist. Das Mikro ist nur zwischen Tipp und Ende der
/// Ansage offen; mit verbundenen AirPods hört Scotty über deren Mikro, sonst über das des iPhones.
///
/// Kein Hintergrund-Audio (Stufe 4, App-Store-Regel 2.5.4): Früher spielte Scotty bei offener Übung unhörbare Stille und
/// nahm Play/Pause vom AirPod-Stiel an. Ohne laufende Wiedergabe ist Scotty nicht die „Now Playing“-App, der Stieldruck
/// geht an die Musik-App; darum gibt es nur noch den Knopf. Bei gesperrtem iPhone helfen die Knöpfe der Live-Aktivität.
@MainActor
@Observable
final class AirPodsTrainer {
    enum Zustand: Equatable {
        case aus
        case bereit
        case hoert
        case wertetAus
        case fehler(String)
    }

    private(set) var zustand: Zustand = .aus
    private(set) var verbunden = false
    private(set) var name: String?
    /// Zuletzt verstanden und was Scotty dazu gesagt hat (sichtbar in der Leiste).
    private(set) var gehoert: String?
    private(set) var antwort: String?

    @ObservationIgnored private weak var kern: ScottyKern?
    @ObservationIgnored private let motor = AVAudioEngine()
    @ObservationIgnored private let stimme = AVSpeechSynthesizer()
    @ObservationIgnored private let stimmenBote = StimmenBote()
    @ObservationIgnored private let puffer = SprachPuffer()
    @ObservationIgnored private let erkenner = SFSpeechRecognizer(locale: Locale(identifier: "de-DE"))
    @ObservationIgnored private let startTon = try? AVAudioPlayer(data: AirPodsTrainer.wav(frequenz: 880, sekunden: 0.12))
    @ObservationIgnored private var anfrage: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var aufgabe: SFSpeechRecognitionTask?
    @ObservationIgnored private var letzterText = ""
    @ObservationIgnored private var letzteAenderung = Zeitgeber.jetzt
    @ObservationIgnored private var hoertSeit = Zeitgeber.jetzt
    @ObservationIgnored private var runde = 0
    @ObservationIgnored private var eingabeAn = false
    @ObservationIgnored private var startetGerade = false
    @ObservationIgnored private var ansageAn = false
    @ObservationIgnored private var letzteUebung: String?
    @ObservationIgnored private var letzterDruck = Date.distantPast
    @ObservationIgnored private var beobachter: [NSObjectProtocol] = []
    @ObservationIgnored private var suchtAirPods = false
    @ObservationIgnored private var fehlendeMessungen = 0
    @ObservationIgnored private var letzteRoute = ""
    @ObservationIgnored private var ersteSucheErledigt = false
    @ObservationIgnored private let demo = ProcessInfo.processInfo.arguments.contains("-airpods-demo")

    init() {
        stimme.delegate = stimmenBote
        stimmenBote.fertig = { [weak self] in
            Task { @MainActor in self?.ansageBeendet() }
        }
        let z = NotificationCenter.default
        beobachter.append(z.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.routeLesen() }
        })
        beobachter.append(z.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let roh = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            MainActor.assumeIsolated {
                guard let self, let roh, let typ = AVAudioSession.InterruptionType(rawValue: roh) else { return }
                if typ == .began { self.hoerenAbbrechen() }
            }
        })
        routeLesen()
        AirPodsProtokoll.schreibe("Stimmen: " + Self.deutscheStimmen.map { "\($0.name) [\($0.quality.rawValue)]" }.joined(separator: ", "))
    }

    // MARK: Ein/Aus

    /// Gleicht den Zustand mit Einstellungen, Route und offener Übung ab. Darf beliebig oft laufen.
    func pruefen(kern: ScottyKern, navigation: Navigation) {
        self.kern = kern
        let offen = kern.training.offeneUebung()
        suchtAirPods = offen != nil || navigation.blatt == .uebungWaehlen || !ersteSucheErledigt
        routeLesen()
        ersteSucheErledigt = true
        suchtAirPods = offen != nil || navigation.blatt == .uebungWaehlen
        if !suchtAirPods { kategorieZuruecksetzen() }
        // Ansagen nur mit AirPods im Ohr; Sprechen geht auch über das Mikro des iPhones.
        ansageAn = verbunden && suchtAirPods && kern.einstellungen.airpodsAnsage
        let eingabe = suchtAirPods && kern.einstellungen.airpodsEingabe
        if demo {
            if zustand != .hoert { zustand = eingabe ? .bereit : .aus }
        } else if eingabe, !eingabeAn, !startetGerade {
            startetGerade = true
            Task { await starten() }
        } else if !eingabe, eingabeAn {
            stoppen()
        }
        uebungAnsagen(offen, kern: kern)
    }

    /// Neue Übung (Foto, Wahl, Seitenwechsel): einmal ansagen.
    private func uebungAnsagen(_ o: OffeneUebung?, kern: ScottyKern) {
        guard let o else { letzteUebung = nil; return }
        let schluessel = "\(o.traegerId)|\(o.aufZweiter)|\(o.uebung ?? "")"
        guard schluessel != letzteUebung else { return }
        let ersteMeldung = letzteUebung == nil && o.bestaetigteSaetze.count + (o.andere?.bestaetigt ?? 0) > 0
        // Wechsel innerhalb von Super- oder Verbundsatz: nur der Name.
        let nurSeite = letzteUebung?.hasPrefix(o.traegerId + "|") == true && letzteUebung?.hasPrefix("\(o.traegerId)|\(o.aufZweiter)|") == false
        letzteUebung = schluessel
        if !ersteMeldung, zustand != .hoert { sagen(nurSeite ? (o.uebung ?? "Andere Übung") : kern.training.uebungsAnsage(o)) }
    }

    private static func istAirPods(_ p: AVAudioSessionPortDescription) -> Bool {
        [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains(p.portType) && p.portName.localizedCaseInsensitiveContains("airpods")
    }

    private func routeLesen() {
        if demo { verbunden = true; name = "AirPods Pro"; return }
        let s = AVAudioSession.sharedInstance()
        var gefunden = s.currentRoute.outputs.first(where: Self.istAirPods)?.portName
            ?? s.currentRoute.inputs.first(where: Self.istAirPods)?.portName
        // Verbunden, aber ohne laufenden Ton: Die AirPods stehen nur in der Liste der möglichen Mikrofone.
        if gefunden == nil, suchtAirPods, !eingabeAn, !startetGerade, !stimme.isSpeaking {
            if s.category != .playAndRecord { try? s.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP]) }
            gefunden = s.availableInputs?.first(where: Self.istAirPods)?.portName
        }
        // Beim Wechsel zwischen Hören und Sprechen fehlen die AirPods kurz.
        if gefunden == nil, eingabeAn, fehlendeMessungen < 3 {
            fehlendeMessungen += 1
            return
        }
        if gefunden != nil { fehlendeMessungen = 0 }
        verbunden = gefunden != nil
        name = gefunden
        let route = "AirPods \(gefunden ?? "keine") | Ausgang \(s.currentRoute.outputs.map(\.portName))"
        if route != letzteRoute {
            letzteRoute = route
            AirPodsProtokoll.schreibe(route)
        }
    }

    /// Ohne Übung soll Scotty keine Aufnahme-Einstellung behalten.
    private func kategorieZuruecksetzen() {
        let s = AVAudioSession.sharedInstance()
        guard !eingabeAn, !startetGerade, !stimme.isSpeaking, s.category == .playAndRecord else { return }
        try? s.setCategory(.ambient)
    }

    /// Für die Anzeige in den Einstellungen: einmal aktiv nachsehen.
    func jetztSuchen(kern: ScottyKern, navigation: Navigation) {
        suchtAirPods = true
        routeLesen()
        pruefen(kern: kern, navigation: navigation)
    }

    private func starten() async {
        defer { startetGerade = false }
        guard await Self.mikroErlaubt() else {
            zustand = .fehler("Mikrofon ist für Scotty nicht erlaubt.")
            return
        }
        guard await Self.spracheErlaubt() else {
            zustand = .fehler("Spracherkennung ist für Scotty nicht erlaubt.")
            return
        }
        guard erkenner?.isAvailable == true else {
            zustand = .fehler("Deutsche Spracherkennung ist gerade nicht verfügbar.")
            return
        }
        eingabeAn = true
        bereitMachen()
    }

    /// Wartestellung: Der Knopf „Sprechen“ ist bereit. Kein Ton läuft, die Audio-Sitzung gibt Scotty wieder frei,
    /// damit Musik weiterspielt.
    private func bereitMachen() {
        guard eingabeAn else { return }
        zustand = .bereit
        if !stimme.isSpeaking {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        AirPodsProtokoll.schreibe("Bereit, Route \(AVAudioSession.sharedInstance().currentRoute.outputs.first?.portName ?? "?")")
    }

    private func stoppen() {
        hoerenAbbrechen()
        motorStoppen()
        eingabeAn = false
        zustand = .aus
        if !stimme.isSpeaking {
            let s = AVAudioSession.sharedInstance()
            try? s.setActive(false, options: .notifyOthersOnDeactivation)
            try? s.setCategory(.ambient)
        }
        AirPodsProtokoll.schreibe("Gestoppt")
    }

    private func motorStoppen() {
        motor.inputNode.removeTap(onBus: 0)
        motor.stop()
    }

    // MARK: Hören

    /// Knopf „Sprechen“ bzw. „Fertig“ in der Leiste.
    func mikroUmschalten() {
        if demo {
            zustand = zustand == .hoert ? .bereit : .hoert
            return
        }
        // Doppeltipp zählt nur einmal.
        guard Zeitgeber.jetzt.timeIntervalSince(letzterDruck) > 0.5 else { return }
        letzterDruck = Zeitgeber.jetzt
        AirPodsProtokoll.schreibe("Knopf gedrückt, Zustand \(zustand)")
        switch zustand {
        case .bereit: Task { await hoerenBeginnen() }
        case .hoert: hoerenBeenden()
        default: break
        }
    }

    private func hoerenBeginnen() async {
        guard zustand == .bereit, let erkenner else { return }
        zustand = .hoert
        stimme.stopSpeaking(at: .immediate)
        letzterText = ""
        puffer.pegelZuruecksetzen()
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP])
            try s.setActive(true)
            if let p = s.availableInputs?.first(where: Self.istAirPods) { try? s.setPreferredInput(p) }
            let eingang = motor.inputNode
            let format = eingang.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw Fehler.keinMikrofon }
            eingang.removeTap(onBus: 0)
            Self.tapEinbauen(eingang, format: format, puffer: puffer)
            motor.prepare()
            try motor.start()
            AirPodsProtokoll.schreibe("Mikro offen, \(s.currentRoute.inputs.first?.portName ?? "?"), \(Int(format.sampleRate)) Hz")
            // Die AirPods brauchen einen Moment fürs Mikro, erst dann kommt der Ton „jetzt sprechen“.
            try? await Task.sleep(for: .milliseconds(350))
            guard zustand == .hoert else { return }
            startTon?.currentTime = 0
            startTon?.play()
            try? await Task.sleep(for: .milliseconds(180))
            guard zustand == .hoert else { return }
        } catch {
            AirPodsProtokoll.schreibe("Mikro fehlgeschlagen: \(error.localizedDescription)")
            motorStoppen()
            antwort = "Mikrofon ließ sich nicht öffnen."
            bereitMachen()
            sagen("Mikrofon ließ sich nicht öffnen.")
            return
        }
        runde += 1
        let meine = runde
        let r = SFSpeechAudioBufferRecognitionRequest()
        r.shouldReportPartialResults = true
        r.taskHint = .dictation
        r.requiresOnDeviceRecognition = erkenner.supportsOnDeviceRecognition
        r.contextualStrings = Array((kern?.training.katalog.map(\.uebung) ?? []).prefix(100)) + ["Kilo", "Wiederholungen", "Körpergewicht"]
        anfrage = r
        puffer.setze(r)
        hoertSeit = Zeitgeber.jetzt
        letzteAenderung = Zeitgeber.jetzt
        aufgabe = Self.erkennen(erkenner, r) { [weak self] text, fertig, fehler in
            Task { @MainActor in self?.teilErgebnis(text, fertig: fertig, fehler: fehler, runde: meine) }
        }
        AirPodsProtokoll.schreibe("Erkennung läuft, auf dem Gerät \(r.requiresOnDeviceRecognition)")
        // Ende von selbst: kurze Pause nach dem Gesagten, oder nichts gehört.
        Task {
            while meine == runde, zustand == .hoert {
                try? await Task.sleep(for: .milliseconds(200))
                guard meine == runde, zustand == .hoert else { return }
                let still = Zeitgeber.jetzt.timeIntervalSince(letzteAenderung), gesamt = Zeitgeber.jetzt.timeIntervalSince(hoertSeit)
                if (!letzterText.isEmpty && still > 1.3) || (letzterText.isEmpty && gesamt > 5) || gesamt > 12 {
                    hoerenBeenden()
                }
            }
        }
    }

    private func teilErgebnis(_ text: String?, fertig: Bool, fehler: String?, runde r: Int) {
        guard r == runde else { return }
        if let text, !text.isEmpty, text != letzterText {
            letzterText = text
            letzteAenderung = Zeitgeber.jetzt
        }
        if let fehler { AirPodsProtokoll.schreibe("Erkennung meldet: \(fehler)") }
        guard fertig else { return }
        if zustand == .hoert { hoerenBeenden() } else if zustand == .wertetAus { auswerten() }
    }

    private func hoerenBeenden() {
        guard zustand == .hoert else { return }
        puffer.setze(nil)
        anfrage?.endAudio()
        zustand = .wertetAus
        let meine = runde
        // Kommt das Endergebnis nicht, zählt das letzte Zwischenergebnis.
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            if meine == runde, zustand == .wertetAus { auswerten() }
        }
    }

    private func hoerenAbbrechen() {
        runde += 1
        puffer.setze(nil)
        aufgabe?.cancel()
        aufgabe = nil
        anfrage = nil
        if zustand == .hoert || zustand == .wertetAus {
            motorStoppen()
            zustand = eingabeAn ? .bereit : .aus
        }
    }

    private func auswerten() {
        runde += 1
        aufgabe?.cancel()
        aufgabe = nil
        anfrage = nil
        motorStoppen()
        let text = letzterText.trimmingCharacters(in: .whitespacesAndNewlines)
        let pegel = puffer.pegel
        AirPodsProtokoll.schreibe("Ausgewertet: „\(text)“, \(pegel.bloecke) Tonblöcke, Spitze \(String(format: "%.4f", pegel.spitze))")
        bereitMachen()
        guard !text.isEmpty else {
            antwort = "Nichts gehört."
            sagen("Nichts gehört.")
            return
        }
        gehoert = text
        do {
            let a = try kern?.training.spracheAnwenden(text) ?? "Scotty ist noch nicht bereit."
            antwort = a
            AirPodsProtokoll.schreibe("Antwort: \(a)")
            if let o = kern?.training.offeneUebung() { letzteUebung = "\(o.traegerId)|\(o.aufZweiter)|\(o.uebung ?? "")" }
            sagen(a)
        } catch {
            antwort = "Speichern hat nicht geklappt."
            sagen("Speichern hat nicht geklappt.")
        }
    }

    // MARK: Sprechen

    private func sagen(_ text: String) {
        guard ansageAn, verbunden, !demo else { return }
        if zustand != .hoert {
            let s = AVAudioSession.sharedInstance()
            try? s.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try? s.setActive(true)
        }
        sprich(text)
    }

    private func sprich(_ text: String) {
        let u = AVSpeechUtterance(string: text)
        u.voice = kern?.einstellungen.airpodsStimme.flatMap { AVSpeechSynthesisVoice(identifier: $0) } ?? Self.besteStimme
        u.rate = AVSpeechUtteranceDefaultSpeechRate
        stimme.stopSpeaking(at: .immediate)
        stimme.speak(u)
    }

    /// Eine Stimme aus den Einstellungen.
    struct Stimme: Identifiable, Hashable {
        let id: String
        let titel: String
    }

    /// Installierte deutsche Stimmen, beste zuerst, ohne Spaßstimmen.
    private static var deutscheStimmen: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("de") && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .sorted { $0.quality.rawValue != $1.quality.rawValue ? $0.quality.rawValue > $1.quality.rawValue : $0.name < $1.name }
    }

    private static var besteStimme: AVSpeechSynthesisVoice? {
        deutscheStimmen.first ?? AVSpeechSynthesisVoice(language: "de-DE")
    }

    var stimmen: [Stimme] {
        Self.deutscheStimmen.map { v in
            let guete = v.quality == .premium ? " (Premium)" : v.quality == .enhanced ? " (Erweitert)" : ""
            return Stimme(id: v.identifier, titel: v.name + guete)
        }
    }

    /// Probe in den Einstellungen, auch ohne offene Übung.
    func stimmeAnhoeren(kern: ScottyKern) {
        self.kern = kern
        guard zustand != .hoert, zustand != .wertetAus else { return }
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? s.setActive(true)
        sprich("40 Kilo, 10. Satz 2 gespeichert. Jetzt Seitheben.")
    }

    private func ansageBeendet() {
        guard zustand != .hoert, zustand != .wertetAus, !stimme.isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Außerhalb des Hauptthreads

    private enum Fehler: Error { case keinMikrofon }

    /// 16-Bit-WAV: ein leiser Ton, der weich ein- und ausklingt (Zeichen „jetzt sprechen“).
    nonisolated private static func wav(frequenz: Double, sekunden: Double) -> Data {
        let rate = 16_000, n = Int(Double(rate) * sekunden)
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + n * 2)); d.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(UInt32(n * 2))
        for i in 0..<n {
            let t = Double(i) / Double(rate)
            let huelle = min(1, min(Double(i), Double(n - i)) / 160)
            let w = frequenz == 0 ? 0 : sin(2 * .pi * frequenz * t) * 0.25 * huelle
            withUnsafeBytes(of: Int16(w * 32_767).littleEndian) { d.append(contentsOf: $0) }
        }
        return d
    }

    /// Der Audio-Thread ruft den Block auf: Er darf nicht zum MainActor gehören.
    nonisolated private static func tapEinbauen(_ eingang: AVAudioInputNode, format: AVAudioFormat, puffer: SprachPuffer) {
        eingang.installTap(onBus: 0, bufferSize: 1024, format: format) { daten, _ in
            puffer.anhaengen(daten)
        }
    }

    nonisolated private static func erkennen(_ e: SFSpeechRecognizer, _ r: SFSpeechAudioBufferRecognitionRequest,
                                             melden: @escaping @Sendable (String?, Bool, String?) -> Void) -> SFSpeechRecognitionTask {
        e.recognitionTask(with: r) { ergebnis, fehler in
            melden(ergebnis?.bestTranscription.formattedString, ergebnis?.isFinal == true || fehler != nil, fehler?.localizedDescription)
        }
    }

    nonisolated private static func mikroErlaubt() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    nonisolated private static func spracheErlaubt() async -> Bool {
        await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
    }
}

/// Übergibt Audio vom Echtzeit-Thread an die laufende Erkennung; ohne Erkennung wird nichts behalten.
private final class SprachPuffer: @unchecked Sendable {
    private let schloss = NSLock()
    private var ziel: SFSpeechAudioBufferRecognitionRequest?
    private var bloecke = 0
    private var spitze: Float = 0

    var pegel: (bloecke: Int, spitze: Float) {
        schloss.lock()
        defer { schloss.unlock() }
        return (bloecke, spitze)
    }

    func pegelZuruecksetzen() {
        schloss.lock()
        bloecke = 0
        spitze = 0
        schloss.unlock()
    }

    func setze(_ r: SFSpeechAudioBufferRecognitionRequest?) {
        schloss.lock()
        ziel = r
        schloss.unlock()
    }

    func anhaengen(_ daten: AVAudioPCMBuffer) {
        schloss.lock()
        let r = ziel
        if r != nil {
            bloecke += 1
            if let k = daten.floatChannelData?[0] {
                for i in 0..<Int(daten.frameLength) { spitze = max(spitze, abs(k[i])) }
            }
        }
        schloss.unlock()
        r?.append(daten)
    }
}

/// Kurzes Protokoll der AirPods-Abläufe in der App (ohne Ton), zum Auslesen bei Problemen.
enum AirPodsProtokoll {
    private static let schloss = NSLock()
    static var datei: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("airpods.log")
    }

    /// - Parameter ziel: nur für Tests ein anderer Ort.
    static func schreibe(_ text: String, in ziel: URL? = datei) {
        guard let ziel else { return }
        schloss.lock()
        defer { schloss.unlock() }
        let zeile = Zeitgeber.jetzt.formatted(.iso8601.time(includingFractionalSeconds: true)) + " " + text + "\n"
        var alt = (try? String(contentsOf: ziel, encoding: .utf8)) ?? ""
        if alt.count > 40_000 { alt = String(alt.suffix(20_000)) }
        try? Dateien.schreibeAtomar(Data((alt + zeile).utf8), nach: ziel)
    }
}

private final class StimmenBote: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    var fertig: (@Sendable () -> Void)?

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { fertig?() }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { fertig?() }
}

/// Kleine Leiste in den Sätzen und bei „Übung wählen“: Knopf „Sprechen“, und ob Scotty gerade zuhört.
struct AirPodsLeiste: View {
    @Environment(AirPodsTrainer.self) private var airpods

    var body: some View {
        if airpods.zustand != .aus {
            HStack(spacing: 10) {
                Image(systemName: airpods.verbunden ? "airpods.pro" : "mic")
                    .font(.title3)
                    .foregroundStyle(airpods.zustand == .hoert ? Color.red : Color.accentColor)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(titel).font(.subheadline.weight(.semibold))
                    if let unter {
                        Text(unter).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Spacer(minLength: 6)
                if istBereit {
                    Button { airpods.mikroUmschalten() } label: {
                        Label(airpods.zustand == .hoert ? "Fertig" : "Sprechen",
                              systemImage: airpods.zustand == .hoert ? "stop.fill" : "mic.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                            .padding(.horizontal, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(airpods.zustand == .hoert ? .red : .accentColor)
                    .accessibilityHint(airpods.zustand == .hoert ? "Beendet das Zuhören" : "Scotty hört zu, bis du eine kurze Pause machst")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
            .accessibilityElement(children: .contain)
        }
    }

    private var istBereit: Bool { airpods.zustand == .bereit || airpods.zustand == .hoert }

    private var titel: String {
        switch airpods.zustand {
        case .hoert: "Ich höre zu"
        case .wertetAus: "Einen Moment"
        case .fehler: "Sprechen geht gerade nicht"
        default: "Werte einsprechen"
        }
    }

    private var unter: String? {
        switch airpods.zustand {
        case .fehler(let f): f
        case .hoert: "Sprich jetzt, das Ende merke ich selbst"
        default: airpods.antwort ?? "Zum Beispiel: 40 Kilo, 10"
        }
    }
}
