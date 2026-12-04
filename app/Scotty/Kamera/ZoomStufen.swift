import Foundation

/// Schnellwahl-Stufen über dem Auslöser („0,5 · 1 · 2 · 5“), rein und getestet.
struct ZoomStufe: Equatable, Hashable, Sendable, Identifiable {
    /// Wert für die Anzeige („0,5×“), wie in der System-Kamera.
    var anzeige: Double
    /// `videoZoomFactor` des Geräts.
    var faktor: Double

    var id: Double { anzeige }

    /// „0,5“, „1“, „2“, „5“ (deutsches Komma, ohne überflüssige Null).
    var text: String { ZoomStufen.text(anzeige) }
}

enum ZoomStufen {
    /// Höchster Zoom für Pinch (Anzeige), darüber wird es nur noch unscharf.
    static let maxAnzeige: Double = 15

    /// Stufen aus den Gerätedaten: jedes Objektiv (Minimum + Umschaltpunkte) und zusätzlich „2×“, wenn das
    /// Hauptobjektiv bei „1×“ liegt (Ausschnitt aus dem 48-MP-Sensor bzw. digital) – wie in der System-Kamera.
    static func berechne(_ info: ZoomInfo) -> [ZoomStufe] {
        let m = info.anzeigeFaktor > 0 ? info.anzeigeFaktor : 1
        var faktoren = [info.min] + info.umschaltpunkte
        let haupt = faktoren.first { abs($0 * m - 1) < 0.01 }
        if let haupt, !faktoren.contains(where: { abs($0 * m - 2) < 0.01 }), haupt * 2 <= info.max {
            faktoren.append(haupt * 2)
        }
        let stufen = faktoren
            .filter { $0 >= info.min - 0.001 && $0 <= info.max + 0.001 }
            .map { ZoomStufe(anzeige: (($0 * m) * 10).rounded() / 10, faktor: $0) }
        var gesehen = Set<Double>()
        return stufen.sorted { $0.anzeige < $1.anzeige }.filter { gesehen.insert($0.anzeige).inserted }
    }

    /// Erlaubter `videoZoomFactor`-Bereich für Pinch.
    static func bereich(_ info: ZoomInfo) -> ClosedRange<Double> {
        let m = info.anzeigeFaktor > 0 ? info.anzeigeFaktor : 1
        return info.min...max(info.min, min(info.max, maxAnzeige / m))
    }

    /// Welche Stufe ist bei diesem Faktor „aktiv“ (die größte, die nicht über dem Faktor liegt)?
    static func aktiv(_ stufen: [ZoomStufe], faktor: Double) -> ZoomStufe? {
        stufen.last { $0.faktor <= faktor + 0.01 } ?? stufen.first
    }

    static func text(_ x: Double) -> String {
        Zahlformat.zahl(x, stellen: 1)
    }

    /// Beispielwerte (Simulator, Demo): Dreifach-Kamera mit 5×-Tele wie iPhone 16/17 Pro.
    static let beispiel = ZoomInfo(min: 1, max: 30, umschaltpunkte: [2, 10], anzeigeFaktor: 0.5)
}
