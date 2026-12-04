import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Ob Apples Sprachmodell auf diesem iPhone bereit ist. Scotty braucht es für die Essens-Erkennung; ohne Modell zeigt die
/// App beim Start eine klare Seite statt einer halben App (Fahrplan Stufe 4).
public enum ModellZustand: String, Sendable, CaseIterable {
    /// Modell da: Scotty startet normal.
    case bereit
    /// Das iPhone kann kein Apple Intelligence (vor iPhone 15 Pro).
    case geraetUngeeignet = "ungeeignet"
    /// Das iPhone kann es, iOS meldet Apple Intelligence aber als aus. Ab iOS 27 gibt es dafür keinen eigenen Schalter
    /// mehr; ein Entwicklerbericht (iOS 27 Beta 1) nennt als Ursache, dass Siri ganz aus ist.
    case ausgeschaltet = "aus"
    /// Eingeschaltet, das Modell wird noch geladen (oder ist aus einem anderen Grund gerade nicht bereit).
    ///
    /// F29 (Gerätetest 1.12.): Auch mit ausgeschaltetem Siri meldete iOS 27 „nicht bereit“ statt „aus“. Apple
    /// Intelligence selbst lässt sich ab iOS 27 nicht mehr ausschalten (Apples Doku „Detecting available Apple
    /// Foundation Models“); wer Siri ganz ausschaltet, schaltet damit auch das Sprachmodell ab. Die Seite nennt deshalb
    /// beide Ursachen.
    case laedt

    /// Sperrt der Zustand die App ganz? „Lädt“ sperrt nicht: Was ohne Modell geht, bleibt nutzbar.
    public var sperrt: Bool { self == .geraetUngeeignet || self == .ausgeschaltet }

    /// Apples Wort für diesen Zustand (`SystemLanguageModel.Availability`), für Test-Schalter und Demo.
    public var iosMeldung: String {
        switch self {
        case .bereit: "available"
        case .geraetUngeeignet: "deviceNotEligible"
        case .ausgeschaltet: "appleIntelligenceNotEnabled"
        case .laedt: "modelNotReady"
        }
    }
}

public enum GeraeteModell {
    /// Startargument für den Test-Schalter, z. B. `-modell-status aus` (nur Simulator und Debug-Builds).
    public static let testSchalter = "-modell-status"
    /// Demo-Ziele der Sperrseite (`-demo modell-laedt` …): wie der Test-Schalter, dazu im Bildschirm-Rundgang.
    public static let demoZiele: [String: ModellZustand] = [
        "modell-laedt": .laedt, "modell-aus": .ausgeschaltet, "modell-ungeeignet": .geraetUngeeignet,
    ]

    /// Zustand auf diesem Gerät. Nutzt dieselbe Abfrage wie die Erkennung (`SystemLanguageModel.default`).
    ///
    /// Im Simulator gibt es kein Modell; dort gilt „bereit“, damit App, Demo und Tests laufen (die Erkennung fällt
    /// dort ohnehin auf Vision zurück). Der Test-Schalter wirkt nur im Simulator und in Debug-Builds; im Release-Build
    /// für ein echtes iPhone ist er nicht einkompiliert.
    public static var zustand: ModellZustand {
        #if targetEnvironment(simulator) || DEBUG
        if let z = testZustand(ProcessInfo.processInfo.arguments) { return z }
        #endif
        #if targetEnvironment(simulator)
        return .bereit
        #elseif canImport(FoundationModels)
        return zustand(SystemLanguageModel.default.availability)
        #else
        return .geraetUngeeignet
        #endif
    }

    /// Was iOS wörtlich meldet, z. B. „modelNotReady“. Steht klein unten auf der Sperrseite: So lässt sich beim
    /// Gerätetest ablesen, welchen Grund iOS wirklich nennt (F29).
    public static var meldung: String {
        #if targetEnvironment(simulator) || DEBUG
        if let z = testZustand(ProcessInfo.processInfo.arguments) { return z.iosMeldung }
        #endif
        #if targetEnvironment(simulator)
        return "Simulator"
        #elseif canImport(FoundationModels)
        return meldung(SystemLanguageModel.default.availability)
        #else
        return "ohne FoundationModels"
        #endif
    }

    /// Wert des Test-Schalters (oder ein Demo-Ziel der Sperrseite) aus den Startargumenten; `nil` ohne oder mit
    /// unbekanntem Wert.
    public static func testZustand(_ argumente: [String]) -> ModellZustand? {
        if let ziel = DemoModus.ziel(argumente: argumente), let z = demoZiele[ziel] { return z }
        guard let i = argumente.firstIndex(of: testSchalter), argumente.indices.contains(i + 1) else { return nil }
        return ModellZustand(rawValue: argumente[i + 1])
    }

    #if canImport(FoundationModels)
    /// Apples Verfügbarkeit in Scottys drei Fälle. Unbekannte künftige Gründe sperren nicht, sie zählen wie „lädt“.
    public static func zustand(_ a: SystemLanguageModel.Availability) -> ModellZustand {
        switch a {
        case .available:
            return .bereit
        case .unavailable(let grund):
            switch grund {
            case .deviceNotEligible: return .geraetUngeeignet
            case .appleIntelligenceNotEnabled: return .ausgeschaltet
            case .modelNotReady: return .laedt
            @unknown default: return .laedt
            }
        }
    }

    /// Apples Verfügbarkeit als Wort, z. B. „modelNotReady“; künftige Gründe so, wie Swift sie ausgibt.
    public static func meldung(_ a: SystemLanguageModel.Availability) -> String {
        switch a {
        case .available:
            return "available"
        case .unavailable(let grund):
            switch grund {
            case .deviceNotEligible: return "deviceNotEligible"
            case .appleIntelligenceNotEnabled: return "appleIntelligenceNotEnabled"
            case .modelNotReady: return "modelNotReady"
            @unknown default: return "\(grund)"
            }
        }
    }
    #endif
}
