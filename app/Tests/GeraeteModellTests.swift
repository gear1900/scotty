import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif
import Testing
@testable import Scotty

/// Gerätesperre (Stufe 4): Apples Verfügbarkeit → Scottys Seiten, Test-Schalter, Simulator läuft weiter.
@MainActor
struct GeraeteModellTests {
    #if canImport(FoundationModels)
    @Test("Apples Gründe ergeben die drei Seiten; nur „ungeeignet“ und „aus“ sperren")
    func zuordnung() {
        #expect(GeraeteModell.zustand(.available) == .bereit)
        #expect(GeraeteModell.zustand(.unavailable(.deviceNotEligible)) == .geraetUngeeignet)
        #expect(GeraeteModell.zustand(.unavailable(.appleIntelligenceNotEnabled)) == .ausgeschaltet)
        #expect(GeraeteModell.zustand(.unavailable(.modelNotReady)) == .laedt)
        #expect(ModellZustand.allCases.filter(\.sperrt) == [.geraetUngeeignet, .ausgeschaltet])
    }

    @Test("F29: Apples Grund steht wörtlich unten auf der Seite und passt zum Zustand")
    func meldung() {
        let faelle: [SystemLanguageModel.Availability] = [
            .available, .unavailable(.deviceNotEligible), .unavailable(.appleIntelligenceNotEnabled),
            .unavailable(.modelNotReady),
        ]
        #expect(faelle.map { GeraeteModell.meldung($0) } == ["available", "deviceNotEligible", "appleIntelligenceNotEnabled", "modelNotReady"])
        for a in faelle { #expect(GeraeteModell.zustand(a).iosMeldung == GeraeteModell.meldung(a)) }
    }
    #endif

    @Test("F29: „Nicht bereit“ verspricht nicht nur Laden, sondern nennt Siri und den Weg in Settings (englisch)")
    func seiteNichtBereit() {
        // Gerätetest 1.12.: Siri aus → iOS meldete „nicht bereit“, die Seite sagte nur „wird vorbereitet“.
        let titel = GeraeteSperreAnsicht.titel(.laedt)
        let text = GeraeteSperreAnsicht.absaetze(.laedt).joined(separator: " ")
        #expect(!titel.contains("vorbereitet"))
        #expect(titel == "Apple Intelligence ist noch nicht bereit")
        #expect(text.contains("Settings › Apple Intelligence & Siri"))
        #expect(text.contains("Talk to Siri") && text.contains("Press Side Button for Siri"))
        #expect(text.contains("lädt"))
        // F30: Fotos von jetzt werden nachgeholt.
        #expect(text.contains("noch einmal aus, sobald das Modell bereit ist"))
        // „Aus“: Siri einschalten, Weg auf Englisch; ab iOS 27 gibt es keinen eigenen Apple-Intelligence-Schalter mehr.
        #expect(GeraeteSperreAnsicht.titel(.ausgeschaltet) == "Apple Intelligence ist aus")
        #expect(GeraeteSperreAnsicht.schritte.first == "Öffne Settings › Apple Intelligence & Siri.")
        #expect(GeraeteSperreAnsicht.schritte.contains { $0.contains("Talk to Siri") })
    }

    @Test("Test-Schalter: -modell-status <wert>, Unbekanntes und Fehlendes zählen nicht")
    func schalter() {
        #expect(GeraeteModell.testZustand(["Scotty", "-modell-status", "aus"]) == .ausgeschaltet)
        #expect(GeraeteModell.testZustand(["Scotty", "-modell-status", "ungeeignet"]) == .geraetUngeeignet)
        #expect(GeraeteModell.testZustand(["Scotty", "-modell-status", "laedt"]) == .laedt)
        #expect(GeraeteModell.testZustand(["Scotty", "-modell-status", "kaputt"]) == nil)
        #expect(GeraeteModell.testZustand(["Scotty", "-modell-status"]) == nil)
        #expect(GeraeteModell.testZustand(["Scotty"]) == nil)
    }

    @Test("Demo-Ziele der Sperrseite stellen den Zustand wie der Test-Schalter; der Rundgang kennt sie")
    func demoZiele() {
        #expect(GeraeteModell.testZustand(["Scotty", "-demo", "modell-laedt"]) == .laedt)
        #expect(GeraeteModell.testZustand(["Scotty", "-demo", "modell-aus"]) == .ausgeschaltet)
        #expect(GeraeteModell.testZustand(["Scotty", "-demo", "modell-ungeeignet"]) == .geraetUngeeignet)
        #expect(GeraeteModell.testZustand(["Scotty", "-demo", "heute"]) == nil)
        for ziel in GeraeteModell.demoZiele.keys { #expect(DemoModus.rundgang.contains(ziel), "\(ziel)") }
    }

    @Test("Im Simulator (und damit in den Tests) gilt das Modell als bereit")
    func simulator() {
        #if targetEnvironment(simulator)
        #expect(GeraeteModell.zustand == .bereit)
        #endif
    }
}
