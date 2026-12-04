import CoreBluetooth
import Foundation
@preconcurrency import PolarBleSdk

/// Polar Loop über Polars offenes Bluetooth-SDK (ohne Polar-App, ohne Polar-Konto).
///
/// Das SDK legt beim Anlegen sofort einen `CBCentralManager` an – und der löst die Bluetooth-Frage von iOS aus.
/// Deshalb entsteht es erst beim ersten echten Zugriff (`suche`, `verbinde`), nie beim App-Start ohne Band.
/// Alle Rückrufe des SDK kommen auf der Hauptschlange an.
public final class PolarTreiber: BandTreiber, @unchecked Sendable {
    public let ereignisse: AsyncStream<BandEreignis>
    private let melde: AsyncStream<BandEreignis>.Continuation
    private let sperre = NSLock()
    private var _api: PolarBleApi?
    private var beobachter: Beobachter?
    /// Schon gelesene Trainingseinheiten (Pfad auf dem Band + Dateigröße): Eine Einheit ändert sich nicht mehr,
    /// sie muss nicht bei jedem Abgleich neu über Funk geholt werden.
    private var gelesenEinheiten: [String: (datum: String, einheit: BandEinheit?, punkte: [BandPulsPunkt], werte: Int,
                                            minuten: [BandMinute], sekunden: BandSekunden?)] = [:]

    public init() {
        (ereignisse, melde) = AsyncStream<BandEreignis>.makeStream()
    }

    private var api: PolarBleApi {
        sperre.withLock {
            if let _api { return _api }
            var neu = PolarBleApiDefaultImpl.polarImplementation(
                DispatchQueue.main,
                features: [.feature_hr, .feature_device_info, .feature_battery_info, .feature_polar_online_streaming,
                           .feature_polar_activity_data, .feature_polar_training_data, .feature_polar_temperature_data,
                           .feature_polar_sleep_data, .feature_polar_device_time_setup,
                           .feature_polar_device_control, .feature_polar_file_transfer,
                           .feature_polar_firmware_update])
            let b = Beobachter(melde: melde)
            neu.observer = b
            neu.powerStateObserver = b
            neu.deviceInfoObserver = b
            neu.deviceFeaturesObserver = b
            neu.automaticReconnection = true
            beobachter = b
            _api = neu
            melde.yield(.bluetooth(an: neu.isBlePowered))
            return neu
        }
    }

    public func suche() -> AsyncThrowingStream<BandFund, Error> {
        let quelle = api.searchForDevice(withNameContaining: "Polar")
        return AsyncThrowingStream { c in
            let aufgabe = Task {
                do {
                    for try await g in quelle {
                        c.yield(BandFund(id: g.deviceId, name: g.name, rssi: g.rssi))
                    }
                    c.finish()
                } catch {
                    c.finish(throwing: error)
                }
            }
            c.onTermination = { _ in aufgabe.cancel() }
        }
    }

    public func verbinde(_ id: String) {
        do {
            try api.connectToDevice(id)
        } catch {
            melde.yield(.getrennt(id: id, hinweis: "Verbinden nicht möglich: \(error.localizedDescription)"))
        }
    }

    public func trenne(_ id: String) {
        try? api.disconnectFromDevice(id)
    }

    public func pulsStrom(_ id: String) -> AsyncThrowingStream<PulsProbe, Error> {
        let quelle = api.startHrStreaming(id)
        return AsyncThrowingStream { c in
            let aufgabe = Task {
                do {
                    for try await paket in quelle {
                        // Ein Funkpaket kann mehrere Werte tragen; der letzte ist der neueste.
                        guard let w = paket.last else { continue }
                        let ohneKontakt = w.contactStatusSupported && !w.contactStatus
                        c.yield(PulsProbe(zeit: Zeitgeber.jetzt, puls: w.hr > 0 && !ohneKontakt ? Int(w.hr) : nil))
                    }
                    c.finish()
                } catch {
                    c.finish(throwing: error)
                }
            }
            c.onTermination = { _ in aufgabe.cancel() }
        }
    }

    // MARK: Gespeicherte Tage

    /// Das SDK rechnet Tage in UTC: aus dem lokalen Kalendertag wird „Mitternacht UTC desselben Datums“.
    static let utc: Calendar = {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return k
    }()

    /// Kalendertag von `d` in der Zeitzone des Kalenders, immer gregorianisch gelesen (F37: der Gerätekalender kann
    /// buddhistisch sein, dann wäre das Jahr 2569).
    static func utcTag(_ d: Date, kalender: Calendar) -> Date {
        var g = Calendar(identifier: .gregorian)
        g.timeZone = kalender.timeZone
        let t = g.dateComponents([.year, .month, .day], from: d)
        return utc.date(from: DateComponents(year: t.year, month: t.month, day: t.day)) ?? d
    }

    static func text(utcTag d: Date) -> String {
        let t = utc.dateComponents([.year, .month, .day], from: d)
        return text(t) ?? ""
    }

    /// „HH:mm:ss.SS“ → Sekunde des Tages.
    static func sekunde(_ text: String?) -> Int? {
        guard let teile = text?.split(separator: ":"), teile.count == 3, let h = Int(teile[0]), let m = Int(teile[1]),
              let s = Int(teile[2].prefix(2)), (0..<24).contains(h), (0..<60).contains(m) else { return nil }
        return h * 3600 + m * 60 + s
    }

    static func text(_ t: DateComponents?) -> String? {
        guard let t, let j = t.year, let m = t.month, let d = t.day, j > 2000 else { return nil }
        return VertragsZeit.tagText(jahr: j, monat: m, tag: d)
    }

    public func lese(_ id: String, von: Date, bis: Date, kalender: Calendar) async throws -> BandRohdaten {
        let api = self.api
        let a = Self.utcTag(von, kalender: kalender)
        let b = Self.utcTag(bis, kalender: kalender)
        var r = BandRohdaten()
        var letzterFehler: Error?

        // Polars Sync-Leitfaden: Erst „Sync-Start“ – dann schreibt das Band alles, was es noch im Speicher hält
        // (Puls, Schritte seit Mitternacht), in seine Dateien und schaltet auf schnelle Übertragung. Ohne das
        // liest man nur, was um Mitternacht abgelegt wurde.
        var syncStart = true
        do {
            try await api.sendInitializationAndStartSyncNotifications(identifier: id)
        } catch {
            syncStart = false
        }

        do {
            for s in try await api.getSteps(identifier: id, fromDate: a, toDate: b) where s.steps > 0 {
                r.schritte[Self.text(utcTag: s.date)] = s.steps
            }
        } catch { r.fehlt.append("Schritte"); letzterFehler = error }

        do {
            for k in try await api.getCalories(identifier: id, fromDate: a, toDate: b, caloriesType: .activity)
            where k.calories > 0 {
                r.aktiveKcal[Self.text(utcTag: k.date)] = k.calories
            }
        } catch { r.fehlt.append("Kalorien"); letzterFehler = error }
        // Das Band führt Trainings und Grundumsatz in eigenen Zählern; fehlen sie, ist das kein Fehler des Abgleichs.
        if let liste = try? await api.getCalories(identifier: id, fromDate: a, toDate: b, caloriesType: .training) {
            for k in liste where k.calories > 0 { r.trainingKcal[Self.text(utcTag: k.date)] = k.calories }
        }
        if let liste = try? await api.getCalories(identifier: id, fromDate: a, toDate: b, caloriesType: .bmr) {
            for k in liste where k.calories > 0 { r.grundKcal[Self.text(utcTag: k.date)] = k.calories }
        }

        do {
            for n in try await api.getSleep(identifier: id, fromDate: a, toDate: b) {
                guard let von = n.sleepStartTime, let bis = n.sleepEndTime, bis > von else { continue }
                let datum = Self.text(n.sleepResultDate) ?? VertragsZeit.tagText(bis, zone: kalender.timeZone)
                let phasen: [(sekunden: Int, phase: Schlafphase)] = (n.sleepWakePhases ?? []).compactMap { p in
                    guard let s = p.secondsFromSleepStart, let z = p.state else { return nil }
                    let phase: Schlafphase = switch z {
                    case .WAKE: .wach
                    case .REM: .rem
                    case .NONREM12: .leicht
                    case .NONREM3: .tief
                    case .UNKNOWN: .unbekannt
                    }
                    return (Int(s), phase)
                }
                r.naechte.append(BandNacht(von: von, bis: bis, datum: datum, phasen: phasen))
            }
        } catch { r.fehlt.append("Schlaf"); letzterFehler = error }

        do {
            for e in try await api.getNightlyRecharge(identifier: id, fromDate: a, toDate: b) {
                // `createdTimestamp` hat das SDK schon um die Zeitzone verschoben → als UTC lesen ergibt den Ortstag.
                let datum = Self.text(e.sleepResultDate) ?? Self.text(utcTag: e.createdTimestamp)
                r.erholung.append(BandErholung(datum: datum, hrvMs: e.meanNightlyRecoveryRMSSD,
                                               schlagAbstandMs: e.meanNightlyRecoveryRRI,
                                               atemAbstandMs: e.meanNightlyRecoveryRespirationInterval,
                                               stufe: e.recoveryIndicator))
            }
        } catch { r.fehlt.append("Erholung"); letzterFehler = error }

        var pulsBloecke = 0, langeBloecke = 0, langeWerte = 0, laengsterBlock = 0
        do {
            for tag in try await api.get247HrSamples(identifier: id, fromDate: a, toDate: b) {
                guard let datum = Self.text(tag.date) else { continue }
                // Ein Block trägt nur seine Startzeit; bei Belastung stecken darin viele Werte (einer je Sekunde).
                let bloecke: [(startSekunde: Int, werte: [Int])] = tag.samples.compactMap { probe in
                    guard let h = probe.time.hour, let m = probe.time.minute else { return nil }
                    return (h * 3600 + m * 60 + (probe.time.second ?? 0), probe.hrSamples.map { Int($0) })
                }
                pulsBloecke += bloecke.count
                for b in bloecke where b.werte.count > 1 {
                    langeBloecke += 1
                    langeWerte += b.werte.count
                    laengsterBlock = max(laengsterBlock, b.werte.count)
                }
                let punkte = BandRechnung.pulsAusBloecken(bloecke)
                if !punkte.isEmpty { r.puls[datum, default: []] += punkte }
            }
            r.puls = r.puls.mapValues { $0.sorted { $0.minute < $1.minute } }
        } catch { r.fehlt.append("Puls"); letzterFehler = error }

        // Nachts (und in Ruhe) speichert das Band Schlagabstände statt fertiger Pulswerte → daraus die Kurve füllen.
        var pulsWerte = "\(pulsBloecke) Messungen"
        if langeBloecke > 0 {
            pulsWerte += ", davon \(langeBloecke) bei Belastung mit \(langeWerte) Werten (längste \(laengsterBlock))"
        }
        var schlaege = 0
        do {
            for tag in try await api.get247PPiSamples(identifier: id, fromDate: a, toDate: b) {
                guard let datum = Self.text(tag.date) else { continue }
                var punkte: [BandPulsPunkt] = []
                for block in tag.samples {
                    guard let start = Self.sekunde(block.startTime), let werte = block.ppiValueList else { continue }
                    let status = block.statusList ?? []
                    schlaege += werte.count
                    let abstaende = werte.enumerated().map { i, ms in
                        let s = i < status.count ? status[i] : nil
                        let gut = s.map { $0.skinContact == .SKIN_CONTACT_DETECTED && $0.intervalStatus == .INTERVAL_IS_ONLINE } ?? true
                        return (ms: Int(ms), gueltig: gut)
                    }
                    punkte += BandRechnung.pulsAusAbstaenden(startSekunde: start, abstaende: abstaende)
                }
                if !punkte.isEmpty { r.puls[datum] = BandRechnung.mischePuls(r.puls[datum] ?? [], punkte) }
            }
            r.gelesen = "Puls \(pulsWerte) · Herzschläge \(schlaege)"
        } catch {
            r.gelesen = "Puls \(pulsWerte) · Herzschläge nicht lesbar"
        }

        // Erkennt das Band ein Training, zeichnet es den Puls als Trainingseinheit auf und legt in dieser Zeit
        // keine Rund-um-die-Uhr-Werte ab (Lücken vom 23.11.: 06:00–08:35 und 14:00–15:40, jeweils nach hohem Puls).
        // Der Puls dieser Einheiten füllt die Kurve; gebraucht wird nur der heutige Tag.
        do {
            var einheiten = 0, werteGesamt = 0
            // Alle Tage, die noch auf dem Band liegen: So kommen auch Einheiten von gestern in `band.json`.
            for verweis in try await api.getTrainingSessionReferences(identifier: id, fromDate: von, toDate: bis) {
                let schluessel = "\(verweis.path)#\(verweis.fileSize)"
                var gelesen = sperre.withLock { gelesenEinheiten[schluessel] }
                if gelesen == nil {
                    let sitzung = try await api.getTrainingSession(identifier: id, trainingSessionReference: verweis)
                    let t = kalender.dateComponents([.hour, .minute, .second], from: verweis.date)
                    var start = (t.hour ?? 0) * 3600 + (t.minute ?? 0) * 60 + (t.second ?? 0)
                    var punkte: [BandPulsPunkt] = []
                    var alle: [Int] = []
                    var schrittweite = 1.0
                    for uebung in sitzung.exercises.sorted(by: { $0.index < $1.index }) {
                        guard let (werte, schritt) = Self.trainingsPuls(uebung), !werte.isEmpty else { continue }
                        punkte += BandRechnung.pulsAusBloecken([(start, werte)], sekundenJeWert: schritt)
                        start += Int(Double(werte.count) * schritt)
                        alle += werte
                        schrittweite = schritt
                    }
                    let neu = (datum: VertragsZeit.tagText(verweis.date, zone: kalender.timeZone),
                               einheit: BandRechnung.einheit(von: verweis.date, werte: alle, sekundenJeWert: schrittweite),
                               punkte: punkte, werte: alle.count,
                               minuten: BandRechnung.minuten(werte: alle, sekundenJeWert: schrittweite),
                               sekunden: alle.isEmpty ? nil : BandSekunden(von: verweis.date, sekundenJeWert: schrittweite, werte: alle))
                    sperre.withLock { gelesenEinheiten[schluessel] = neu }
                    gelesen = neu
                }
                guard let g = gelesen else { continue }
                einheiten += 1
                werteGesamt += g.werte
                if let e = g.einheit {
                    r.einheiten[g.datum, default: []].append(e)
                    r.einheitVerlauf[e.von] = g.minuten
                    if let s = g.sekunden { r.einheitSekunden.append(s) }
                }
                if !g.punkte.isEmpty { r.puls[g.datum] = BandRechnung.mischePuls(g.punkte, r.puls[g.datum] ?? []) }
            }
            if einheiten > 0 { r.gelesen = (r.gelesen ?? "") + " · Trainings \(einheiten) mit \(werteGesamt) Pulswerten" }
            else { r.gelesen = (r.gelesen ?? "") + " · kein Training auf dem Band" }
        } catch {
            r.gelesen = (r.gelesen ?? "") + " · Trainings nicht lesbar (\(error.localizedDescription))"
        }

        // Schritte je Minute: für Apple Health (die Zeit, in der das Band getragen wurde) und um die erkannten
        // Einheiten zu beschriften und Hin- und Heimweg vom Training zu trennen. Immer lesen, auch ohne Einheit.
        do {
            let abTag = a
            var abschnitte: [(beginn: Date, sekunden: Int, schritte: [Int])] = []
            for tag in try await api.getActivitySampleData(identifier: id, fromDate: abTag, toDate: b) {
                for teil in tag.polarActivityDataList {
                    guard let s = teil.samples, let schritte = s.stepSamples, s.stepRecordingInterval > 0 else { continue }
                    abschnitte.append((s.startTime, s.stepRecordingInterval, schritte.map { Int($0) }))
                }
            }
            r.schrittAbschnitte = abschnitte
            var beschriftet = 0
            for (d, liste) in r.einheiten {
                r.einheiten[d] = liste.map { e in
                    var e = e
                    e.schritte = BandRechnung.schritte(von: e.von, bis: e.bis, abschnitte: abschnitte)
                    if e.schritte != nil { beschriftet += 1 }
                    return e
                }
            }
            let erster = abschnitte.map(\.beginn).min().map { VertragsZeit.text($0) } ?? "–"
            r.gelesen = (r.gelesen ?? "") + " · Schritte je Minute ab \(erster), \(beschriftet) Einheiten beschriftet"
        } catch {
            r.gelesen = (r.gelesen ?? "") + " · Minuten-Aktivität nicht lesbar"
        }

        // Hauttemperatur am Handgelenk (eine Datei je Tag; fehlt sie, liefert das SDK für den Tag nichts).
        do {
            var teile: [String] = []
            for tag in try await api.getSkinTemperature(identifier: id, fromDate: a, toDate: b) {
                guard let tagDatum = tag.date, let liste = tag.skinTemperatureList, !liste.isEmpty else { continue }
                let proben: [(sekunde: Int, grad: Double)] = liste.compactMap { p in
                    guard let ms = p.recordingTimeDeltaMs, let grad = p.temperature else { return nil }
                    return (Int(ms / 1000), Double(grad))
                }
                let datum = Self.text(utcTag: tagDatum)
                r.hautTemperatur[datum] = proben
                let grad = proben.map(\.grad)
                teile.append("\(datum.suffix(5)): \(proben.count) Werte, \(proben.map(\.sekunde).min() ?? 0)–\(proben.map(\.sekunde).max() ?? 0) s, "
                             + String(format: "%.1f–%.1f °C", grad.min() ?? 0, grad.max() ?? 0))
            }
            r.gelesen = (r.gelesen ?? "") + (teile.isEmpty ? " · keine Hauttemperatur auf dem Band"
                                                           : " · Hauttemperatur " + teile.joined(separator: "; "))
        } catch {
            r.gelesen = (r.gelesen ?? "") + " · Hauttemperatur nicht lesbar"
        }

        try? await api.sendTerminateAndStopSyncNotifications(identifier: id)
        if !syncStart { r.gelesen = (r.gelesen ?? "") + " · Band war nicht bereit (Sync-Start abgelehnt)" }

        // Hat gar nichts geklappt, ist das ein Fehler (Verbindung weg, Band nicht bereit) – sonst zählt, was da ist.
        if r.fehlt.count == 5, let letzterFehler { throw letzterFehler }
        return r
    }

    /// Pulswerte einer aufgezeichneten Übung und ihr Abstand in Sekunden. Neuere Bänder speichern Unterschiede von
    /// Wert zu Wert ab einem Stützpunkt (`samplesAdvanced`), ältere die Werte selbst.
    static func trainingsPuls(_ uebung: PolarExercise) -> (werte: [Int], sekundenJeWert: Double)? {
        if let s = uebung.samples, !s.heartRateSamples.isEmpty {
            let i = s.recordingInterval
            let sekunden = Double(i.hours) * 3600 + Double(i.minutes) * 60 + Double(i.seconds) + Double(i.millis) / 1000
            return (s.heartRateSamples.map { Int($0) }, sekunden > 0 ? sekunden : 1)
        }
        guard let liste = uebung.samplesAdvanced?.exerciseIntervalledSample2List
            .first(where: { $0.sampleType == .sampleTypeHeartRate && !$0.heartRateSamples.isEmpty }) else { return nil }
        let stuetzen = Dictionary(liste.syncPoint.map { (Int($0.index), Int($0.heartRateSample)) }, uniquingKeysWith: { a, _ in a })
        return (BandRechnung.ausUnterschieden(liste.heartRateSamples.map { Int($0) }, stuetzen: stuetzen),
                liste.recordingIntervalMs > 0 ? Double(liste.recordingIntervalMs) / 1000 : 1)
    }

    public func uhrStellen(_ id: String) async throws {
        try await api.setLocalTime(id, time: Zeitgeber.jetzt, zone: TimeZone.current)
    }

    public func eingerichtet(_ id: String) async throws -> Bool {
        try await api.isFtuDone(id)
    }

    public func schlafLaeuft(_ id: String) async throws -> Bool? {
        switch try await api.getSleepRecordingStatus(identifier: id, timeoutMs: 8_000) {
        case .enabled: true
        case .disabled: false
        case .unknown: nil
        }
    }

    public func schlafBeenden(_ id: String) async throws {
        try await api.stopSleepRecording(identifier: id)
    }

    /// Liest `/DEVICE.BPB` wie das SDK für seine Update-Prüfung (die beim Gerätetest 1.12. lief, also ist die Datei
    /// lesbar). `readFile` nennt Polar experimentell; scheitert es, bleibt die Version leer.
    public func firmwareVersion(_ id: String) async -> String? {
        guard let daten = try? await api.readFile(identifier: id, filePath: BandGeraeteDatei.pfad) else { return nil }
        return BandGeraeteDatei.version(daten)
    }

    public func firmwarePruefen(_ id: String) async -> BandFirmwareStand {
        do {
            for try await s in api.checkFirmwareUpdate(id) {
                switch s {
                case .checkFwUpdateAvailable(let version, _): return .verfuegbar(version: version)
                case .checkFwUpdateNotAvailable: return .aktuell
                case .checkFwUpdateFailed(let details): return .unklar(details)
                }
            }
            return .unklar("Keine Antwort von Polar.")
        } catch {
            return .unklar(error.localizedDescription)
        }
    }

    public func firmwareAktualisieren(_ id: String) -> AsyncStream<BandUpdateSchritt> {
        // Der Strom des SDK ist nicht als Sendable markiert; er wird nur in der einen Aufgabe unten gelesen.
        let kiste = Kiste(wert: api.updateFirmware(id))
        return AsyncStream { c in
            let aufgabe = Task {
                do {
                    for try await s in kiste.wert {
                        switch s {
                        case .fetchingFwUpdatePackage: c.yield(.laedt)
                        case .preparingDeviceForFwUpdate: c.yield(.sichert)
                        case .writingFwUpdatePackage: c.yield(.schreibt)
                        case .finalizingFwUpdate: c.yield(.schliesstAb)
                        case .fwUpdateCompletedSuccessfully: c.yield(.fertig)
                        case .fwUpdateNotAvailable: c.yield(.nichtNoetig)
                        case .fwUpdateFailed(let details): c.yield(.fehlgeschlagen(details))
                        }
                    }
                } catch {
                    c.yield(.fehlgeschlagen(error.localizedDescription))
                }
                c.finish()
            }
            c.onTermination = { _ in aufgabe.cancel() }
        }
    }

    public func speicherFrei(_ id: String) async throws -> Double {
        let s = try await api.getDiskSpace(id)
        guard s.totalSpace > 0 else { return 1 }
        return Double(s.freeSpace) / Double(s.totalSpace)
    }

    public func loescheTage(_ id: String, bis: Date) async throws {
        let ende = Self.utcTag(bis, kalender: .current)
        guard let start = Self.utc.date(byAdding: .day, value: -400, to: ende) else { return }
        try await api.deleteDeviceDateFolders(id, fromDate: start, toDate: ende)
        // Der Rund-um-die-Uhr-Puls liegt nicht in den Tagesordnern, sondern in eigenen Dateien.
        try? await api.deleteStoredDeviceData(id, dataType: .AUTO_SAMPLE, until: ende)
    }

    public func koerperLesen(_ id: String) async throws -> BandKoerper? {
        guard let k = try await api.getUserPhysicalConfiguration(id) else { return nil }
        return BandKoerper(groesseCm: Int(k.height.rounded()), gewichtKg: Double((k.weight * 10).rounded() / 10),
                           schlafzielMin: k.sleepGoalMinutes, geburt: k.birthDate, maennlich: k.gender == .male,
                           pulsMax: k.maxHeartRate, ruhepuls: k.restingHeartRate, vo2Max: k.vo2Max,
                           trainingsstufe: k.trainingBackground, alltag: k.typicalDay.rawValue)
    }

    public func koerperSchreiben(_ id: String, _ roh: BandKoerper) async throws {
        let k = roh.gestutzt
        let zeit = ISO8601DateFormatter()
        zeit.formatOptions = [.withInternetDateTime]
        zeit.timeZone = TimeZone(secondsFromGMT: 0)
        let konfig = PolarFirstTimeUseConfig(
            gender: k.maennlich ? .male : .female, birthDate: k.geburt, height: Float(k.groesseCm),
            weight: Float(k.gewichtKg), maxHeartRate: k.pulsMax, vo2Max: k.vo2Max, restingHeartRate: k.ruhepuls,
            trainingBackground: PolarFirstTimeUseConfig.TrainingBackground(rawValue: k.trainingsstufe) ?? .occasional,
            deviceTime: zeit.string(from: Zeitgeber.jetzt),
            typicalDay: PolarFirstTimeUseConfig.TypicalDay(rawValue: k.alltag) ?? .mostlySitting,
            sleepGoalMinutes: k.schlafzielMin)
        try await api.doFirstTimeUse(id, ftuConfig: konfig)
    }
}

/// Reicht einen nicht als Sendable markierten SDK-Wert in genau eine Aufgabe.
private struct Kiste<T>: @unchecked Sendable {
    let wert: T
}

/// Nimmt die Rückrufe des SDK an und reicht sie als `BandEreignis` weiter.
private final class Beobachter: PolarBleApiObserver, PolarBleApiPowerStateObserver, PolarBleApiDeviceInfoObserver,
                                PolarBleApiDeviceFeaturesObserver, @unchecked Sendable {
    let melde: AsyncStream<BandEreignis>.Continuation

    init(melde: AsyncStream<BandEreignis>.Continuation) { self.melde = melde }

    func deviceConnecting(_ identifier: PolarDeviceInfo) {
        melde.yield(.verbindet(id: identifier.deviceId))
    }

    func deviceConnected(_ identifier: PolarDeviceInfo) {
        melde.yield(.verbunden(id: identifier.deviceId, name: identifier.name))
    }

    func deviceDisconnected(_ identifier: PolarDeviceInfo, info: PolarBleDisconnectInfo) {
        let hinweis: String? = switch info.recoveryAction {
        case .removePairingAndPairAgain:
            "Die Kopplung passt nicht mehr. Entferne das Band in den iPhone-Einstellungen unter Bluetooth und kopple es hier neu."
        case .retryPairing:
            "Die Kopplung hat nicht geklappt. Halte das iPhone direkt ans Band und versuche es noch einmal."
        default:
            nil
        }
        melde.yield(.getrennt(id: identifier.deviceId, hinweis: hinweis))
    }

    func deviceDisconnected(_ identifier: PolarDeviceInfo, pairingError: Bool) {}

    func blePowerOn() { melde.yield(.bluetooth(an: true)) }
    func blePowerOff() { melde.yield(.bluetooth(an: false)) }

    func batteryLevelReceived(_ identifier: String, batteryLevel: UInt) {
        melde.yield(.akku(prozent: Int(batteryLevel)))
    }

    func batteryChargingStatusReceived(_ identifier: String, chargingStatus: BleBasClient.ChargeState) {
        switch chargingStatus {
        case .charging: melde.yield(.laedt(true))
        case .dischargingActive, .dischargingInactive: melde.yield(.laedt(false))
        case .unknown: break
        }
    }

    func disInformationReceived(_ identifier: String, uuid: CBUUID, value: String) {
        // 2A26 = Firmware Revision String.
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        if uuid == CBUUID(string: "2A26"), !v.isEmpty { melde.yield(.firmware(version: v)) }
    }
    func disInformationReceivedWithKeysAsStrings(_ identifier: String, key: String, value: String) {}

    func bleSdkFeatureReady(_ identifier: String, feature: PolarBleSdkFeature) {
        switch feature {
        case .feature_hr: melde.yield(.pulsBereit(id: identifier))
        case .feature_polar_activity_data: melde.yield(.datenBereit(id: identifier))
        default: break
        }
    }
}
