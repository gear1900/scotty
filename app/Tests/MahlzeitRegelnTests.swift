import Foundation
import Testing
@testable import Scotty

// Mahlzeit-Regel: Ein Teil, das in derselben Mahlzeit ein eigenes Foto hat, zählt im Hintergrund eines anderen
// Fotos nicht noch einmal (McDonald's-Abend 26.11.: Burger-Schachtel in der Ecke des Pommes-Fotos).

@Suite("Mahlzeit: Teile im Hintergrund zählen nicht doppelt")
struct MahlzeitRegelnTests {
    private func p(_ name: String, _ kcal: Double = 100) -> GeraetPosten {
        GeraetPosten(name: name, menge: 100, einheit: "g", kcal: kcal, istGetraenk: false, quelle: .produktliste)
    }

    @Test("Burger hat ein eigenes Foto: Der Burger auf dem Pommes-Foto zählt nicht, die Pommes schon")
    func hintergrundBurger() {
        let burger = p("McDonald's Hamburger Royal TS", 536)
        let neben = p("McDonald's Hamburger", 259), pommes = p("McDonald's Pommes Frites mittel", 329)
        let n = MahlzeitRegeln.nebenteile([.init(id: "a", posten: [burger]), .init(id: "b", posten: [neben, pommes])])
        #expect(n == [neben.id: "a"])
    }

    @Test("Ohne eigenes Foto bleibt alles: Burger und Pommes auf einem Foto zählen beide")
    func ohneEigenesFoto() {
        let n = MahlzeitRegeln.nebenteile([.init(id: "b", posten: [p("McDonald's Hamburger"), p("McDonald's Pommes Frites mittel")]),
                                           .init(id: "c", posten: [p("McDonald's 6 Chicken McNuggets")])])
        #expect(n.isEmpty)
    }

    @Test("Zwei Einzelfotos derselben Art zählen beide (zwei Dips, zwei Burger)")
    func zweiEinzelfotos() {
        let n = MahlzeitRegeln.nebenteile([.init(id: "a", posten: [p("McDonald's Senf Sauce")]),
                                           .init(id: "b", posten: [p("McDonald's Senf Sauce")]),
                                           .init(id: "c", posten: [p("McDonald's Hamburger Royal TS")]),
                                           .init(id: "d", posten: [p("McDonald's Cheeseburger")])])
        #expect(n.isEmpty)
    }

    @Test("Nur Restaurant-Produkte: Teller mit Schnitzel und Pommes bleibt, auch wenn es ein Pommes-Foto gibt")
    func nurRestaurant() {
        let n = MahlzeitRegeln.nebenteile([.init(id: "a", posten: [p("Pommes frites")]),
                                           .init(id: "b", posten: [p("Schnitzel"), p("Pommes frites")])])
        #expect(n.isEmpty)
    }

    @Test("Nie alle Teile eines Fotos streichen")
    func nieAlles() {
        let n = MahlzeitRegeln.nebenteile([.init(id: "a", posten: [p("McDonald's Hamburger Royal TS")]),
                                           .init(id: "b", posten: [p("McDonald's Pommes Frites klein")]),
                                           .init(id: "c", posten: [p("McDonald's Hamburger"), p("McDonald's Pommes Frites mittel")])])
        #expect(n.isEmpty)
    }
}
