import Foundation

/// Woher die Gesundheitswerte kommen. Auf dem iPhone `HealthKitQuelle`, im Simulator und im Demo
/// `BeispielGesundheit` (Apple Health hat im Simulator keine Daten).
public protocol GesundheitsQuelle: Sendable {
    /// Gibt es auf diesem Gerät Apple Health?
    var verfuegbar: Bool { get }
    /// Wurde die Erlaubnis schon einmal angefragt? (Ob der Nutzer Werte freigegeben hat, verrät HealthKit nicht.)
    func schonGefragt() async -> Bool
    /// Zeigt den Erlaubnis-Dialog von Apple Health (nur lesen).
    func erlaubnisAnfragen() async throws
    /// Liest alle Werte im Zeitraum (Tage nach `kalender`).
    func lese(von: Date, bis: Date, kalender: Calendar) async throws -> GesundheitsRohdaten
    /// Einzelne Pulsproben im Zeitraum (Puls im Training, je Runde). Leer, wenn die Quelle keine hat.
    func puls(von: Date, bis: Date) async throws -> [Messwert]
    /// Spur C: Schreiben nach Health (Essen, Getränke, Gewicht, Körperfett). `nil`, wenn die Quelle nichts schreibt.
    var schreiber: HealthSchreiber? { get }
    /// F13: Wann Health im Zeitraum schon Gewicht bzw. Körperfett aus einer anderen Quelle hat (Renpho-App, andere
    /// Waage), nicht von Scotty. Leer, wenn die Quelle das nicht weiß.
    func fremdeWaagenwerte(von: Date, bis: Date) async throws -> FremdeWaagenwerte
}

extension GesundheitsQuelle {
    public var schreiber: HealthSchreiber? { nil }
    public func puls(von: Date, bis: Date) async throws -> [Messwert] { [] }
    public func fremdeWaagenwerte(von: Date, bis: Date) async throws -> FremdeWaagenwerte { FremdeWaagenwerte() }
}

/// Zeitpunkte von Gewicht und Körperfett in Health aus anderen Quellen als Scotty (F13).
public struct FremdeWaagenwerte: Equatable, Sendable {
    public var gewicht: [Date]
    public var koerperfett: [Date]
    public init(gewicht: [Date] = [], koerperfett: [Date] = []) { self.gewicht = gewicht; self.koerperfett = koerperfett }
}

/// Beispielwerte (Simulator, Demo): 30 plausible Tage mit Schritten, Schlaf, Ruhepuls, HRV, Gewicht.
/// `mitUhr`: dazu was eine Uhr nach Health schreibt (Puls, Schlafphasen, ein Lauf je drei Tage) – im Demo für
/// Ziele mit „-ohne-band“, damit die Seiten den Ersatz fürs Band zeigen.
public final class BeispielGesundheit: GesundheitsQuelle, @unchecked Sendable {
    private let sperre = NSLock()
    private var gefragt: Bool
    private let mitUhr: Bool
    private let schreibt: Bool

    /// `schreibt`: Demo zeigt „In Apple Health schreiben“ bedienbar (`BeispielSchreiber` verwirft alles).
    public init(gefragt: Bool, mitUhr: Bool = false, schreibt: Bool = false) {
        self.gefragt = gefragt; self.mitUhr = mitUhr; self.schreibt = schreibt
    }

    public var schreiber: HealthSchreiber? { schreibt ? BeispielSchreiber() : nil }

    public var verfuegbar: Bool { true }

    public func schonGefragt() async -> Bool { sperre.withLock { gefragt } }

    public func erlaubnisAnfragen() async throws {
        try? await Task.sleep(for: .milliseconds(300))
        sperre.withLock { gefragt = true }
    }

    public func lese(von: Date, bis: Date, kalender: Calendar) async throws -> GesundheitsRohdaten {
        var r = Self.werte(von: von, bis: bis, kalender: kalender)
        if mitUhr { Self.uhrDazu(&r, von: von, bis: bis, kalender: kalender) }
        return r
    }

    public func puls(von: Date, bis: Date) async throws -> [Messwert] {
        guard mitUhr, bis > von else { return [] }
        // Alle 5 Sekunden ein Wert: Wellen von Satz und Pause um 115.
        return stride(from: 0.0, to: bis.timeIntervalSince(von), by: 5).map { t in
            Messwert(zeit: von.addingTimeInterval(t), wert: (115 + 25 * sin(t / 70) + 6 * sin(t / 9)).rounded())
        }
    }

    /// Uhr-Werte zu den Beispieltagen: Puls alle fünf Minuten (nachts tiefer), Phasen in jeder Nacht, Läufe.
    static func uhrDazu(_ r: inout GesundheitsRohdaten, von: Date, bis: Date, kalender: Calendar) {
        let start = max(kalender.startOfDay(for: von), bis.addingTimeInterval(-Double(UhrRechnung.pulsTage) * 86_400))
        var t = start
        while t <= bis {
            let stunde = Double(kalender.component(.hour, from: t)) + Double(kalender.component(.minute, from: t)) / 60
            let nacht = stunde < 6.5 || stunde > 23.3
            let wert = nacht ? 52 + 4 * sin(stunde) : 72 + 10 * sin(stunde / 2.5)
            r.puls5Min.append(Messwert(zeit: t, wert: wert.rounded()))
            t = t.addingTimeInterval(300)
        }
        r.pulsZuletzt = r.puls5Min.last?.zeit
        // Die Schlafstücke bekommen Phasen im Wechsel: leicht, tief, leicht, REM (je 15 min).
        r.schlaf = r.schlaf.flatMap { p -> [SchlafProbe] in
            guard p.art == .schlaf else { return [SchlafProbe(von: p.von, bis: p.bis, art: p.art, phase: .wach)] }
            var aus: [SchlafProbe] = []
            var a = p.von
            var n = 0
            while a < p.bis {
                let phase: Schlafphase = [.leicht, .tief, .leicht, .rem][n % 4]
                let e = min(p.bis, a.addingTimeInterval(15 * 60))
                aus.append(SchlafProbe(von: a, bis: e, art: .schlaf, phase: phase))
                a = e
                n += 1
            }
            return aus
        }
        var tag = kalender.startOfDay(for: von)
        var n = 0
        while tag <= bis {
            if n % 3 == 1, let beginn = kalender.date(byAdding: .minute, value: 18 * 60 + 10, to: tag), beginn < bis {
                r.workouts.append(UhrTraining(von: beginn, bis: beginn.addingTimeInterval(38 * 60), art: "Laufen",
                                              quelle: "Zepp", quelleKennung: "com.huami.watch", kcal: 410, streckeMeter: 6200))
            }
            guard let naechster = kalender.date(byAdding: .day, value: 1, to: tag) else { break }
            tag = naechster
            n += 1
        }
    }

    static func werte(von: Date, bis: Date, kalender: Calendar) -> GesundheitsRohdaten {
        var r = GesundheitsRohdaten()
        var tag = kalender.startOfDay(for: von)
        let heute = kalender.startOfDay(for: bis)
        var n = 0
        while tag <= heute {
            let datum = VertragsZeit.tagText(tag, zone: kalender.timeZone)
            let welle = sin(Double(n) / 2.7)
            let istHeute = tag == heute
            // Heute läuft noch: Anteil des Tages bis jetzt.
            let anteil = istHeute ? min(1, max(0.1, bis.timeIntervalSince(tag) / 86_400 * 1.15)) : 1
            let schritte = (8200 + 3100 * welle + Double((n * 37) % 900)) * anteil
            r.schritte[datum] = schritte.rounded()
            r.aktiveKcal[datum] = (schritte * 0.055).rounded()
            r.streckeMeter[datum] = schritte * 0.74
            r.ruhepuls[datum] = 55 + 3 * cos(Double(n) / 3.3)
            r.hrvMs[datum] = 58 + 9 * sin(Double(n) / 4.1)
            // Nacht vor diesem Tag: 23:20–23:55 ins Bett, 6:00–6:40 auf, 25 min wach mittendrin
            if let ein = kalender.date(byAdding: .minute, value: -40 + (n * 11) % 35, to: tag),
               let auf = kalender.date(byAdding: .minute, value: 6 * 60 + (n * 13) % 40, to: tag) {
                let mitte = ein.addingTimeInterval(auf.timeIntervalSince(ein) * 0.45)
                r.schlaf.append(SchlafProbe(von: ein, bis: mitte, art: .schlaf))
                r.schlaf.append(SchlafProbe(von: mitte, bis: mitte.addingTimeInterval(25 * 60), art: .wach))
                r.schlaf.append(SchlafProbe(von: mitte.addingTimeInterval(25 * 60), bis: auf, art: .schlaf))
            }
            if n % 3 == 0, let morgens = kalender.date(byAdding: .minute, value: 6 * 60 + 50, to: tag), morgens <= bis {
                r.gewichtKg.append(Messwert(zeit: morgens, wert: 77.6 - Double(n) * 0.02 + 0.3 * welle))
                r.koerperfettAnteil.append(Messwert(zeit: morgens, wert: 0.162 - Double(n) * 0.0003))
            }
            guard let naechster = kalender.date(byAdding: .day, value: 1, to: tag) else { break }
            tag = naechster
            n += 1
        }
        return r
    }
}

/// Schreiber für den Demo-Modus: erlaubt immer und verwirft, was er bekommt.
public struct BeispielSchreiber: HealthSchreiber {
    public init() {}
    public var verfuegbar: Bool { true }
    public func schreibErlaubnisAnfragen() async throws -> Bool { true }
    public func schreibe(_ probe: HealthProbe) async throws {}
    public func loesche(kennung: String) async throws {}
}
