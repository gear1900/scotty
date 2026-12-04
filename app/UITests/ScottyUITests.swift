import XCTest

/// Abläufe durch die echte Oberfläche (Stufe 2 und 3 des Aufräumplans). Jeder startet die App im Demo-Modus mit fester
/// Uhr (`-demo-zeit`): eigener Datenordner, Demo-Einstellungen frisch, die echten Daten bleiben unberührt.
/// Gesucht wird nach sichtbaren Texten; ändern sich Knopftexte, muss der Test mit.
@MainActor
final class ScottyUITests: XCTestCase {

    // MARK: 1. Texteintrag

    func testTexteintragLandetInDenEintraegen() {
        let app = starte("text")
        let feld = textfeld("Text", in: app)
        XCTAssertTrue(feld.waitForExistence(timeout: 20), "Blatt „Nur Text“ fehlt")
        feld.tap()
        feld.typeText("Proteinriegel vergessen")
        app.buttons["Speichern"].tap()
        XCTAssertTrue(element(app, enthaelt: "Notiert, ohne Foto").waitForExistence(timeout: 5), "Hinweis fehlt")

        // Kamera › Heute › „Alle n“ › Liste der Einträge
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Heute")).firstMatch.tap()
        let alle = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Alle ")).firstMatch
        XCTAssertTrue(scrolle(bis: alle, in: app), "„Alle Einträge“ auf Heute fehlt")
        alle.tap()
        let zeile = element(app, enthaelt: "Proteinriegel vergessen")
        XCTAssertTrue(zeile.waitForExistence(timeout: 10), "Neuer Eintrag fehlt in der Liste")
        XCTAssertTrue(element(app, enthaelt: "ohne Foto").exists)
    }

    // MARK: 2. Sätze eintragen

    func testSaetzeEintragen() {
        let app = starte("saetze")
        let geschafft = app.buttons["Satz geschafft"]
        XCTAssertTrue(geschafft.waitForExistence(timeout: 20), "Blatt „Sätze“ fehlt")
        geschafft.tap()
        XCTAssertTrue(element(app, enthaelt: "1 von").waitForExistence(timeout: 5), "Erster Satz nicht gezählt")
        geschafft.tap()
        XCTAssertTrue(element(app, enthaelt: "2 von").waitForExistence(timeout: 5), "Zweiter Satz nicht gezählt")
        app.buttons["Fertig"].tap()
        // Zurück auf der Kamera: Leiste „Letztes Foto“ mit zwei gespeicherten Sätzen.
        XCTAssertTrue(element(app, enthaelt: "Sätze ergänzen (2)").waitForExistence(timeout: 10),
                      "Kamera zeigt die Sätze nicht")
    }

    // MARK: 3. Eintrag löschen

    func testEintragLoeschen() {
        let app = starte("eintraege")
        let zeile = element(app, enthaelt: "halbe Portion Spätzle")
        XCTAssertTrue(zeile.waitForExistence(timeout: 20), "Mittagessen fehlt in der Liste")
        zeile.swipeLeft()
        app.buttons["Löschen"].tap()
        let bestaetigen = app.buttons["Essen-Foto löschen"]
        XCTAssertTrue(bestaetigen.waitForExistence(timeout: 5), "Rückfrage fehlt")
        bestaetigen.tap()
        XCTAssertTrue(zeile.waitForNonExistence(timeout: 5), "Eintrag steht noch in der Liste")
    }

    // MARK: 4. Einrichtung durchklicken

    func testEinrichtungDurchklicken() {
        let app = starte("willkommen")
        XCTAssertTrue(app.staticTexts["Willkommen bei Scotty"].waitForExistence(timeout: 20), "Willkommen fehlt")
        knopf(app, beginntMit: "Einrichten").tap()

        XCTAssertTrue(app.staticTexts["Was willst du erreichen?"].waitForExistence(timeout: 10))
        knopf(app, beginntMit: "Muskeln aufbauen").tap()
        app.buttons["Weiter"].tap()
        XCTAssertTrue(app.staticTexts["Ein paar Angaben zu dir"].waitForExistence(timeout: 5))
        app.buttons["Weiter"].tap()   // Gewicht kommt von der Beispielwaage
        XCTAssertTrue(app.staticTexts["Das wird daraus"].waitForExistence(timeout: 5))
        app.buttons["Fertig"].tap()

        XCTAssertTrue(app.staticTexts["Nimmst du Nahrungsergänzungsmittel?"].waitForExistence(timeout: 10))
        // „Später“: Die Demo kennt schon Supplements, „Weiter“ fragte dann nach Mitteilungen (Systemdialog).
        app.buttons["Später"].tap()
        XCTAssertTrue(app.staticTexts["Training und Geräte"].waitForExistence(timeout: 10))
        app.buttons["Fertig"].tap()
        XCTAssertTrue(app.staticTexts["Soll Scotty dir einen Trainingsplan erstellen?"].waitForExistence(timeout: 10))
        app.buttons["Später"].tap()

        // Fertig eingerichtet: Heute ist zu sehen, kein Schritt der Einrichtung mehr offen.
        XCTAssertTrue(app.staticTexts["Soll Scotty dir einen Trainingsplan erstellen?"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Heute"].waitForExistence(timeout: 5), "Heute fehlt nach der Einrichtung")
    }

    // MARK: 5. Schalter in „Daten und KI“

    func testSchalterInDatenUndKI() {
        let app = starte("ich")
        XCTAssertTrue(app.navigationBars["Ich"].waitForExistence(timeout: 20), "Ich fehlt")
        let daten = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Daten und KI")).firstMatch
        XCTAssertTrue(scrolle(bis: daten, in: app), "Zeile „Daten und KI“ fehlt")
        daten.tap()
        XCTAssertTrue(app.navigationBars["Daten und KI"].waitForExistence(timeout: 5))

        let schalter = app.switches["Menge nach dem Essensfoto bestätigen"]
        XCTAssertTrue(scrolle(bis: schalter, in: app), "Schalter fehlt")
        let vorher = schalter.value as? String
        umschalten(schalter)
        XCTAssertNotEqual(schalter.value as? String, vorher, "Schalter hat nicht umgeschaltet")
        umschalten(schalter)
        XCTAssertEqual(schalter.value as? String, vorher, "Schalter kam nicht zurück")
    }

    // MARK: 6. Demo-Ziele zeigen, was sie versprechen

    /// F24: `-demo uebung` öffnete nur die Sätze, nicht die Übungsauswahl darüber.
    func testDemoUebungZeigtUebungsauswahl() {
        let app = starte("uebung")
        XCTAssertTrue(app.navigationBars["Übung wählen"].waitForExistence(timeout: 20), "Übungsauswahl fehlt")
    }

    // MARK: Helfer

    private func starte(_ ziel: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", ziel, "-demo-zeit", "2026-11-30T14:30",
                               "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment["TZ"] = "Europe/Berlin"
        app.launch()
        return app
    }

    /// Mehrzeiliges Textfeld (SwiftUI `TextField(axis: .vertical)`) oder einzeiliges.
    private func textfeld(_ name: String, in app: XCUIApplication) -> XCUIElement {
        let mehrzeilig = app.textViews[name]
        return mehrzeilig.waitForExistence(timeout: 20) ? mehrzeilig : app.textFields[name]
    }

    private func element(_ app: XCUIApplication, enthaelt text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func knopf(_ app: XCUIApplication, beginntMit text: String) -> XCUIElement {
        let k = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
        XCTAssertTrue(k.waitForExistence(timeout: 10), "Knopf „\(text)“ fehlt")
        return k
    }

    /// Wischt nach oben, bis das Element antippbar ist (Listen laden Zeilen erst beim Scrollen).
    private func scrolle(bis ziel: XCUIElement, in app: XCUIApplication) -> Bool {
        for _ in 0..<10 {
            if ziel.exists, ziel.isHittable { return true }
            app.swipeUp()
        }
        return ziel.exists && ziel.isHittable
    }

    /// Tippt den Schalter selbst an (nicht die Zeile).
    private func umschalten(_ schalter: XCUIElement) {
        let innen = schalter.switches.firstMatch
        if innen.exists {
            innen.tap()
        } else {
            schalter.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
    }
}
