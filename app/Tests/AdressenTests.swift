import Foundation
import Testing
@testable import Scotty

@Suite("Adressen und Release-Sperre")
struct AdressenTests {
    private static let appOrdner = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    @Test("Platzhalter werden erkannt, echte Adressen nicht")
    func platzhalter() {
        #expect(Adressen.istPlatzhalter("support@scotty.example.invalid"))
        #expect(Adressen.istPlatzhalter("https://scotty.example.invalid/support/"))
        #expect(Adressen.istPlatzhalter(""))
        #expect(!Adressen.istPlatzhalter("support@scotty.example.org"))
        #expect(!Adressen.istPlatzhalter("scotty-app.de"))
    }

    @Test("Eine Stelle: „Weiteres Gerät anfragen“ schreibt an die Support-Mail aus Adressen")
    @MainActor func eineStelle() throws {
        #expect(GeraetAnfragenKnopf.empfaenger == Adressen.supportMail)
        let url = try #require(GeraetAnfragenKnopf.mail(geraet: "Garmin"))
        #expect(url.absoluteString.hasPrefix("mailto:\(Adressen.supportMail)"))
        #expect(Adressen.datenschutz.scheme == "https")
        #expect(Adressen.support.scheme == "https")
    }

    @Test("Bauschritt in project.yml und Platzhalter in Adressen.swift passen zusammen")
    func bauschritt() throws {
        let yml = try String(contentsOf: Self.appOrdner.appendingPathComponent("project.yml"), encoding: .utf8)
        #expect(yml.contains("name: Platzhalter-Adressen prüfen"))
        #expect(yml.contains(#"[ "$CONFIGURATION" = "Release" ]"#))
        // Dasselbe Muster wie im Bauschritt: nur Zeilen mit Konstanten, nicht die Prüf-Funktion.
        let quelle = try String(contentsOf: Self.appOrdner.appendingPathComponent("Kern/Adressen.swift"), encoding: .utf8)
        let treffer = quelle.split(separator: "\n").filter {
            $0.range(of: #"^\s*public static let .*\.invalid"#, options: .regularExpression) != nil
        }
        // Solange Platzhalter drin sind, findet der Bauschritt genau die drei Konstanten; danach keine.
        #expect(treffer.count == (Adressen.enthaeltPlatzhalter ? 3 : 0))
    }

    @Test("F28: Jedes Swift-Paket aus project.yml hat seinen Lizenztext im Bündel und eine Zeile in Über Scotty")
    func paketLizenzen() throws {
        let yml = try String(contentsOf: Self.appOrdner.appendingPathComponent("project.yml"), encoding: .utf8)
        // Pakete: die eingerückten Namen unter `packages:` bis zum nächsten Schlüssel ohne Einrückung.
        let block = try #require(yml.components(separatedBy: "\npackages:\n").dropFirst().first)
            .components(separatedBy: "\n").prefix { $0.isEmpty || $0.hasPrefix(" ") || $0.hasPrefix("#") }
        let pakete = block.compactMap { zeile -> String? in
            guard zeile.hasPrefix("  "), !zeile.hasPrefix("   "), zeile.hasSuffix(":") else { return nil }
            return String(zeile.dropFirst(2).dropLast())
        }
        #expect(Set(pakete) == ["ClaudeForFoundationModels", "PolarBleSdk"])
        let ansicht = try String(contentsOf: Self.appOrdner.appendingPathComponent("Scotty/Uebersicht/UeberScottyAnsicht.swift"),
                                 encoding: .utf8)
        for paket in pakete {
            let url = try #require(Bundle.main.url(forResource: "Lizenz-\(paket)", withExtension: "txt"), "\(paket)")
            #expect(try String(contentsOf: url, encoding: .utf8).count > 500, "\(paket)")
            #expect(ansicht.contains("datei: \"Lizenz-\(paket)\""), "\(paket)")
        }
        // Claude for Foundation Models: Apache 2.0 verlangt den Lizenztext (§ 4 a), die Urheberzeile steht davor.
        let claude = try #require(Bundle.main.url(forResource: "Lizenz-ClaudeForFoundationModels", withExtension: "txt"))
        let text = try String(contentsOf: claude, encoding: .utf8)
        #expect(text.contains("Apache License") && text.contains("Version 2.0, January 2004"))
        #expect(ansicht.contains("vorspann: \"Copyright 2026 Anthropic PBC\""))
    }

    @Test("Open Food Facts bekommt die Support-Adresse aus Adressen als Kontakt")
    func userAgent() {
        let ua = OpenFoodFactsClient.userAgent
        #expect(ua.hasPrefix("Scotty/") && ua.hasSuffix("(\(Adressen.supportMail))"))
    }
}
