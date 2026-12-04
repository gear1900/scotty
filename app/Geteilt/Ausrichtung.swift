import CoreGraphics
import CoreMotion
import Foundation

/// Lage des iPhones für die Aufnahme-Drehung. Die App-Oberfläche ist nur Hochformat, also kommt die Lage nicht aus
/// der Oberfläche, sondern aus der Schwerkraft (Beschleunigungssensor). Rein und getestet.
///
/// Gravitation in Gerätekoordinaten (x nach rechts, y nach oben, z aus dem Bildschirm heraus):
/// aufrecht im Hochformat y ≈ −1, auf dem Kopf y ≈ +1, nach links gekippt (Oberkante links) x ≈ −1,
/// nach rechts gekippt x ≈ +1, flach mit dem Bildschirm nach oben z ≈ −1 bzw. nach unten z ≈ +1.
enum Aufnahmelage: Equatable, Sendable {
    case hochformat
    case kopfueber
    /// Oberkante zeigt nach links (UIDeviceOrientation.landscapeLeft).
    case querLinks
    /// Oberkante zeigt nach rechts (UIDeviceOrientation.landscapeRight).
    case querRechts

    /// Ab diesem Anteil der Schwerkraft auf z gilt das iPhone als flach (Teller von oben, Waage am Boden):
    /// dann ist die Lage uneindeutig und die letzte eindeutige bleibt.
    static let flachSchwelle = 0.8
    /// Um nicht zwischen hoch und quer zu flattern, muss die neue Achse deutlich überwiegen.
    static let ueberhang = 0.15

    /// Neue Lage aus der Schwerkraft; bei flachem oder uneindeutigem Halten bleibt `letzte`.
    static func aus(x: Double, y: Double, z: Double, letzte: Aufnahmelage = .hochformat) -> Aufnahmelage {
        guard abs(z) < flachSchwelle else { return letzte }
        let ax = abs(x), ay = abs(y)
        let istQuer = letzte == .querLinks || letzte == .querRechts
        // Wechsel nur mit Überhang (Hysterese), sonst bleibt die bisherige Ausrichtung.
        if ax > ay + (istQuer ? -ueberhang : ueberhang) {
            return x < 0 ? .querLinks : .querRechts
        }
        if ay > ax + (istQuer ? ueberhang : -ueberhang) {
            return y < 0 ? .hochformat : .kopfueber
        }
        return letzte
    }

    /// `videoRotationAngle` für die Rückkamera (Sensor liegt quer, Oberkante links = 0°).
    var winkelRueckkamera: CGFloat {
        switch self {
        case .hochformat: 90
        case .querLinks: 0
        case .kopfueber: 270
        case .querRechts: 180
        }
    }
}

/// Misst die Lage laufend über den Beschleunigungssensor (keine Erlaubnis nötig). Thread-sicher.
final class LageMesser: @unchecked Sendable {
    private let sensor = CMMotionManager()
    private let sperre = NSLock()
    private var lage: Aufnahmelage = .hochformat
    private var letzte: CMAcceleration?
    private var unruhe: Double = 0
    private let warteschlange: OperationQueue = {
        let q = OperationQueue()
        q.name = "de.jopfattheicher.scotty.lage"
        q.maxConcurrentOperationCount = 1
        return q
    }()

    var aktuell: Aufnahmelage { sperre.withLock { lage } }
    /// Änderung der Beschleunigung zwischen den letzten Messungen (g) – klein = ruhig gehalten.
    var bewegung: Double { sperre.withLock { unruhe } }

    func starten() {
        guard sensor.isAccelerometerAvailable, !sensor.isAccelerometerActive else { return }
        sensor.accelerometerUpdateInterval = 0.03
        sensor.startAccelerometerUpdates(to: warteschlange) { [weak self] daten, _ in
            guard let self, let a = daten?.acceleration else { return }
            self.sperre.withLock {
                self.lage = Aufnahmelage.aus(x: a.x, y: a.y, z: a.z, letzte: self.lage)
                if let l = self.letzte {
                    let d = ((a.x - l.x) * (a.x - l.x) + (a.y - l.y) * (a.y - l.y) + (a.z - l.z) * (a.z - l.z)).squareRoot()
                    // geglättet, damit ein einzelner Ausreißer nicht zählt
                    self.unruhe = self.unruhe * 0.5 + d * 0.5
                }
                self.letzte = a
            }
        }
    }

    func anhalten() {
        if sensor.isAccelerometerActive { sensor.stopAccelerometerUpdates() }
    }
}

/// Wann ausgelöst wird (rein, getestet): sofort, wenn Fokus/Belichtung stehen und das iPhone ruhig ist; sonst
/// höchstens `maxWarten` (nach frischem Start der Kamera `maxWartenStart`) warten und dann trotzdem auslösen.
enum KameraRuhe {
    /// Längste Belichtungszeit je Objektiv (Sekunden): Ultraweitwinkel ohne optische Stabilisierung und f/2.2
    /// verwackelt bei 1/30 s – lieber höhere ISO. Tele ist lang, darum kurz.
    static func maxBelichtung(ultraweit: Bool, tele: Bool) -> Double {
        if ultraweit { return 1.0 / 120 }
        if tele { return 1.0 / 125 }
        return 1.0 / 60
    }

    /// `.quality` (Mehrbild-Fusion, dauert auf dem Gerät spürbar länger) nur bei wenig Licht; sonst `.balanced`.
    static func qualitaetNoetig(iso: Float, belichtung: Double) -> Bool {
        iso >= 800 || belichtung >= 1.0 / 50
    }

    static let maxWarten: TimeInterval = 0.3
    /// Im Nahbereich (Ultraweitwinkel/Makro) wirkt jede Bewegung stärker.
    static let maxWartenNah: TimeInterval = 0.5
    static let maxWartenStart: TimeInterval = 0.8
    /// Mit Sofortauslösung wird nur direkt nach dem Start gewartet, und nur auf Fokus und Belichtung.
    static let maxWartenSofortStart: TimeInterval = 0.4
    /// Änderung der Beschleunigung zwischen zwei Messungen (in g), unter der das iPhone als ruhig gilt.
    static let ruhigSchwelle = 0.04

    /// Bei wenig Licht (Studio) verwackelt jede Bewegung: etwas länger aufs Stillhalten warten.
    static let maxWartenDunkel: TimeInterval = 0.7

    static func wartezeit(frischGestartet: Bool, nah: Bool = false, dunkel: Bool = false) -> TimeInterval {
        let basis = frischGestartet ? maxWartenStart : (nah ? maxWartenNah : maxWarten)
        return dunkel ? max(basis, maxWartenDunkel) : basis
    }

    static func bereit(justiert: Bool, bewegung: Double, seitStart: TimeInterval, frischGestartet: Bool, nah: Bool = false,
                       dunkel: Bool = false) -> Bool {
        if seitStart >= wartezeit(frischGestartet: frischGestartet, nah: nah, dunkel: dunkel) { return true }
        return !justiert && bewegung < ruhigSchwelle
    }
}
