import Testing
@testable import Scotty

/// Training → Übung in diesem Training → „Alles zu …“ → „Zuletzt“ darf nicht im Kreis laufen.
@MainActor
@Suite("Zurückspringen statt neu öffnen")
struct GeheZuTests {
    @Test("Liegt die Seite schon im Stapel, springt die App dorthin zurück")
    func zurueck() {
        let z = UebersichtZustand()
        let block = UebersichtZustand.Ziel.block(einheit: "e1", block: "Bankdrücken")
        z.trainingPfad = [.einheit("e1"), block]
        z.geheZu(.uebung("Bankdrücken"), in: .training)
        #expect(z.trainingPfad == [.einheit("e1"), block, .uebung("Bankdrücken")])
        // „Zuletzt“ auf der Übungsseite zeigt auf denselben Block: zurück statt ein viertes Blatt.
        z.geheZu(block, in: .training)
        #expect(z.trainingPfad == [.einheit("e1"), block])
        // „Ganzes Training“ vom Block aus: zurück zur Einheit.
        z.geheZu(.einheit("e1"), in: .training)
        #expect(z.trainingPfad == [.einheit("e1")])
    }

    @Test("Eine andere Seite wird ganz normal geöffnet, andere Bereiche bleiben unberührt")
    func neu() {
        let z = UebersichtZustand()
        z.heutePfad = [.eintraege]
        z.trainingPfad = [.uebung("Bankdrücken")]
        z.geheZu(.block(einheit: "e0", block: "Bankdrücken"), in: .training)
        #expect(z.trainingPfad.count == 2)
        #expect(z.heutePfad == [.eintraege])
    }
}
