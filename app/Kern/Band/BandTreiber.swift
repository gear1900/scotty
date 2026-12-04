import Foundation

/// Woher die Banddaten kommen. Auf dem iPhone `PolarTreiber` (Bluetooth über Polars SDK), im Simulator und im
/// Demo `BeispielBand`.
public protocol BandTreiber: Sendable {
    /// Meldungen des Treibers (Verbindung, Akku …). Genau ein Abnehmer.
    var ereignisse: AsyncStream<BandEreignis> { get }
    /// Sucht Bänder in der Nähe. Der erste Aufruf fragt nach der Bluetooth-Erlaubnis.
    func suche() -> AsyncThrowingStream<BandFund, Error>
    /// Verbindet und hält die Verbindung (verbindet von selbst neu, wenn das Band wieder in Reichweite ist).
    func verbinde(_ id: String)
    func trenne(_ id: String)
    /// Live-Puls, etwa ein Wert pro Sekunde, bis der Strom beendet oder die Verbindung weg ist.
    func pulsStrom(_ id: String) -> AsyncThrowingStream<PulsProbe, Error>
    /// Liest die gespeicherten Tage im Zeitraum.
    func lese(_ id: String, von: Date, bis: Date, kalender: Calendar) async throws -> BandRohdaten
    /// Stellt die Uhr des Bandes (ohne Polar-App macht das sonst niemand).
    func uhrStellen(_ id: String) async throws
    /// Hat das Band seine Grunddaten (Größe, Gewicht …) schon bekommen? Ohne sie rechnet es weder Schlaf noch Aktivität.
    func eingerichtet(_ id: String) async throws -> Bool
    /// Zeichnet das Band gerade Schlaf auf? Solange das läuft, gibt es die Nacht noch nicht als fertiges Ergebnis.
    /// `nil`: Das Band sagt es nicht.
    func schlafLaeuft(_ id: String) async throws -> Bool?
    /// Beendet die Schlafaufzeichnung („ich bin wach“); danach rechnet das Band die Nacht fertig.
    func schlafBeenden(_ id: String) async throws
    /// Version der Software auf dem Band aus seiner Geräte-Datei (`BandGeraeteDatei`), `nil` wenn sie nicht lesbar ist.
    func firmwareVersion(_ id: String) async -> String?
    /// Fragt bei Polar nach, ob es neue Software fürs Band gibt (braucht Internet).
    func firmwarePruefen(_ id: String) async -> BandFirmwareStand
    /// Spielt die neueste Software aufs Band. Löscht dabei alle Tagesdaten auf dem Band (vorher abgleichen!);
    /// die Grunddaten sichert das SDK und spielt sie zurück. Dauert mehrere Minuten.
    func firmwareAktualisieren(_ id: String) -> AsyncStream<BandUpdateSchritt>
    /// Körperdaten vom Band (`nil`: noch nie gesetzt).
    func koerperLesen(_ id: String) async throws -> BandKoerper?
    /// Schreibt die Körperdaten aufs Band (Polars „Ersteinrichtung“; setzt dabei auch Uhr und Nutzerkennung).
    func koerperSchreiben(_ id: String, _ k: BandKoerper) async throws
    /// Freier Speicher auf dem Band als Anteil 0 … 1.
    func speicherFrei(_ id: String) async throws -> Double
    /// Löscht auf dem Band alle Tagesdaten vor `bis` (Speicher freigeben).
    func loescheTage(_ id: String, bis: Date) async throws
}

/// Beispielband (Simulator, Demo): verbindet sofort, Puls schwankt ruhig um 62, 30 plausible Tage.
public final class BeispielBand: BandTreiber, @unchecked Sendable {
    public let ereignisse: AsyncStream<BandEreignis>
    private let melde: AsyncStream<BandEreignis>.Continuation
    public static let kennung = "DEMO1234"
    /// Fester Puls für Bildschirmfotos (sonst schwankt er).
    private let ruhig: Bool
    private let sperre = NSLock()
    /// Beispiel für den Morgen: Das Band zeichnet noch Schlaf auf, die Nacht von heute fehlt bis „Schlaf beenden“.
    private var schlafOffen: Bool
    /// Wie beim echten Band: Während gelesen wird, weist es jeden zweiten Auftrag ab.
    private var liest = false
    /// Dauer einer Lesung (für Tests, die einen laufenden Abgleich brauchen).
    public var leseDauer: Duration = .zero
    private var updateDa: Bool
    /// Meldet die Version nicht über Bluetooth (wie der Polar Loop beim Gerätetest 1.12., F34).
    private let ohneDIS: Bool
    private var version = "1.0.0"
    private var koerper: BandKoerper? = BandKoerper(groesseCm: 182, gewichtKg: 80, schlafzielMin: 480,
                                                    geburt: Date(timeIntervalSince1970: 631_152_000), maennlich: true,
                                                    pulsMax: 185, ruhepuls: 60, vo2Max: 45, trainingsstufe: 20, alltag: 1)
    /// Zuletzt gelöscht bis (für Tests).
    public private(set) var geloeschtBis: Date?
    private var _koerperScheitert = false
    /// Für Tests: Das Band lehnt das Schreiben der Körperdaten ab (F33).
    public var koerperScheitert: Bool {
        get { sperre.withLock { _koerperScheitert } }
        set { sperre.withLock { _koerperScheitert = newValue } }
    }

    public init(ruhig: Bool = false, schlafLaeuft: Bool = false, updateDa: Bool = false, ohneDIS: Bool = false) {
        self.ruhig = ruhig
        schlafOffen = schlafLaeuft
        self.updateDa = updateDa
        self.ohneDIS = ohneDIS
        (ereignisse, melde) = AsyncStream<BandEreignis>.makeStream()
        melde.yield(.bluetooth(an: true))
    }

    public func suche() -> AsyncThrowingStream<BandFund, Error> {
        AsyncThrowingStream { c in
            let aufgabe = Task {
                try? await Task.sleep(for: .milliseconds(900))
                c.yield(BandFund(id: Self.kennung, name: "Polar Loop DEMO1234", rssi: -48))
            }
            c.onTermination = { _ in aufgabe.cancel() }
        }
    }

    public func verbinde(_ id: String) {
        melde.yield(.verbindet(id: id))
        let ohneDIS = ohneDIS
        Task { [melde] in
            try? await Task.sleep(for: .milliseconds(400))
            melde.yield(.verbunden(id: id, name: "Polar Loop DEMO1234"))
            melde.yield(.akku(prozent: 82))
            if !ohneDIS { melde.yield(.firmware(version: "1.0.0")) }
            melde.yield(.laedt(false))
            melde.yield(.pulsBereit(id: id))
            melde.yield(.datenBereit(id: id))
        }
    }

    public func trenne(_ id: String) { melde.yield(.getrennt(id: id, hinweis: nil)) }

    public static func puls(_ t: TimeInterval) -> Int {
        Int((62 + 5 * sin(t / 9) + 2.5 * sin(t / 2.3) + 1.5 * sin(t / 0.9)).rounded())
    }

    public func pulsStrom(_ id: String) -> AsyncThrowingStream<PulsProbe, Error> {
        let ruhig = ruhig
        return AsyncThrowingStream { c in
            let aufgabe = Task {
                let start = Zeitgeber.jetzt
                // Vorlauf, damit die Kurve im Demo sofort gefüllt ist.
                for s in stride(from: -BandRechnung.verlaufSekunden, to: 0, by: 1) {
                    c.yield(PulsProbe(zeit: start.addingTimeInterval(s), puls: Self.puls(s + 400)))
                }
                while !Task.isCancelled {
                    let t = Zeitgeber.jetzt.timeIntervalSince(start)
                    c.yield(PulsProbe(zeit: Zeitgeber.jetzt, puls: ruhig ? 64 : Self.puls(t + 400)))
                    try? await Task.sleep(for: .seconds(1))
                }
            }
            c.onTermination = { _ in aufgabe.cancel() }
        }
    }

    public func lese(_ id: String, von: Date, bis: Date, kalender: Calendar) async throws -> BandRohdaten {
        sperre.withLock { liest = true }
        defer { sperre.withLock { liest = false } }
        if leseDauer > .zero { try? await Task.sleep(for: leseDauer) }
        var r = Self.werte(von: von, bis: bis, kalender: kalender)
        if sperre.withLock({ schlafOffen }) {
            let heute = VertragsZeit.tagText(bis, zone: kalender.timeZone)
            r.naechte.removeAll { $0.datum == heute }
            r.erholung.removeAll { $0.datum == heute }
        }
        return r
    }

    public func schlafLaeuft(_ id: String) async throws -> Bool? { sperre.withLock { schlafOffen } }
    public func schlafBeenden(_ id: String) async throws {
        try sperre.withLock {
            if liest { throw BandBesetzt() }
            schlafOffen = false
        }
    }

    struct BandBesetzt: LocalizedError {
        var errorDescription: String? { "Das Band ist gerade mit einem anderen Auftrag beschäftigt." }
    }

    public func firmwareVersion(_ id: String) async -> String? { sperre.withLock { version } }

    public func firmwarePruefen(_ id: String) async -> BandFirmwareStand {
        sperre.withLock { updateDa } ? .verfuegbar(version: "2.0.0") : .aktuell
    }

    public func firmwareAktualisieren(_ id: String) -> AsyncStream<BandUpdateSchritt> {
        AsyncStream { c in
            let aufgabe = Task { [weak self] in
                for schritt in [BandUpdateSchritt.laedt, .sichert, .schreibt, .schliesstAb] {
                    c.yield(schritt)
                    try? await Task.sleep(for: .milliseconds(30))
                }
                self?.sperre.withLock {
                    self?.updateDa = false
                    self?.version = "2.0.0"
                }
                if self?.ohneDIS == false { self?.melde.yield(.firmware(version: "2.0.0")) }
                c.yield(.fertig)
                c.finish()
            }
            c.onTermination = { _ in aufgabe.cancel() }
        }
    }

    public func uhrStellen(_ id: String) async throws {}
    public func eingerichtet(_ id: String) async throws -> Bool { true }
    public func speicherFrei(_ id: String) async throws -> Double { 0.87 }
    public func loescheTage(_ id: String, bis: Date) async throws { sperre.withLock { geloeschtBis = bis } }
    public func koerperLesen(_ id: String) async throws -> BandKoerper? { sperre.withLock { koerper } }
    public func koerperSchreiben(_ id: String, _ k: BandKoerper) async throws {
        try sperre.withLock {
            if _koerperScheitert { throw BandBesetzt() }
            koerper = k
        }
    }

    static func werte(von: Date, bis: Date, kalender: Calendar) -> BandRohdaten {
        var r = BandRohdaten()
        var tag = kalender.startOfDay(for: von)
        let heute = kalender.startOfDay(for: bis)
        var n = 0
        while tag <= heute {
            let datum = VertragsZeit.tagText(tag, zone: kalender.timeZone)
            let welle = sin(Double(n) / 2.7)
            let istHeute = tag == heute
            let anteil = istHeute ? min(1, max(0.1, bis.timeIntervalSince(tag) / 86_400 * 1.15)) : 1
            r.schritte[datum] = Int(((8200 + 3100 * welle + Double((n * 37) % 900)) * anteil).rounded())
            r.aktiveKcal[datum] = Int(((430 + 160 * welle) * anteil).rounded())
            if let ein = kalender.date(byAdding: .minute, value: -35 + (n * 11) % 30, to: tag),
               let auf = kalender.date(byAdding: .minute, value: 6 * 60 + 10 + (n * 47) % 125, to: tag) {
                let dauer = Int(auf.timeIntervalSince(ein))
                // Vier Zyklen: leicht → tief → leicht → REM, dazwischen zweimal kurz wach.
                var phasen: [(sekunden: Int, phase: Schlafphase)] = []
                let zyklus = dauer / 4
                for z in 0..<4 {
                    let s = z * zyklus
                    phasen.append((s, .leicht))
                    phasen.append((s + zyklus * 25 / 100, z < 2 ? .tief : .leicht))
                    phasen.append((s + zyklus * 55 / 100, .leicht))
                    phasen.append((s + zyklus * 75 / 100, .rem))
                    if z == 1 || z == 2 { phasen.append((s + zyklus * 95 / 100, .wach)) }
                }
                r.naechte.append(BandNacht(von: ein, bis: auf, datum: datum, phasen: phasen))
                r.erholung.append(BandErholung(datum: datum, hrvMs: Int((58 + 9 * sin(Double(n) / 4.1)).rounded()),
                                               schlagAbstandMs: Int((1120 + 60 * cos(Double(n) / 3.3)).rounded()),
                                               atemAbstandMs: 4250, stufe: 3 + (n % 3)))
            }
            let endMinute = istHeute ? max(5, Int(bis.timeIntervalSince(tag) / 60)) : 1440
            r.puls[datum] = stride(from: 0, to: endMinute, by: 5).map { m in
                let stunde = Double(m) / 60
                // Nachts um 54, tagsüber um 70, morgens um halb sieben ein Training.
                var p = stunde < 6.3 ? 54 + 3 * sin(stunde * 1.7) : 70 + 8 * sin(stunde * 0.9 + Double(n))
                if stunde >= 6.6 && stunde <= 7.7 { p = 118 + 22 * sin((stunde - 6.6) * 9) }
                return BandPulsPunkt(minute: m, puls: Int(p.rounded()))
            }
            guard let naechster = kalender.date(byAdding: .day, value: 1, to: tag) else { break }
            tag = naechster
            n += 1
        }
        return r
    }
}
