import Foundation

/// Regeln, die erst auf der Ebene der ganzen Mahlzeit greifen (mehrere Fotos kurz hintereinander).
public enum MahlzeitRegeln {
    /// Ein Foto der Mahlzeit mit dem, was darauf erkannt wurde.
    public struct Foto: Sendable {
        public var id: String
        public var posten: [GeraetPosten]
        public init(id: String, posten: [GeraetPosten]) { self.id = id; self.posten = posten }
    }

    /// Restaurant und Art eines Postens, wenn er ein Restaurant-Produkt mit bekannter Art ist („McDonald's“, „gericht“).
    static func restaurantArt(_ p: GeraetPosten) -> (marke: String, art: String)? {
        guard let e = Produktliste.restaurants.first(where: { $0.anzeigeName == p.name }), let a = e.kategorie else { return nil }
        return (e.marke, a)
    }

    /// Teile, die nicht mitzählen, weil sie nur im Hintergrund eines anderen Fotos stehen (Entscheid 26.11.: Auf dem
    /// Pommes-Foto ragte die Burger-Schachtel ins Bild, das Modell zählte einen zweiten Burger).
    ///
    /// Regel: Hat ein Foto mehrere Teile und eins davon ist ein Restaurant-Produkt, für das es in derselben Mahlzeit
    /// ein eigenes Foto gibt (ein Foto mit genau einem Teil derselben Art vom selben Restaurant), zählt es auf dem
    /// Foto mit den mehreren Teilen nicht. Bewusst eng: nur Restaurant-Produkte mit gepflegter Art, nie der einzige
    /// Teil eines Fotos. Ergebnis: Posten-id → id des Fotos, auf dem das Teil für sich allein steht.
    public static func nebenteile(_ fotos: [Foto]) -> [String: String] {
        var eigene: [(foto: String, marke: String, art: String)] = []
        for f in fotos where f.posten.count == 1 {
            if let ra = restaurantArt(f.posten[0]) { eigene.append((f.id, ra.marke, ra.art)) }
        }
        guard !eigene.isEmpty else { return [:] }
        var aus: [String: String] = [:]
        for f in fotos where f.posten.count >= 2 {
            for p in f.posten {
                guard let ra = restaurantArt(p),
                      let e = eigene.first(where: { $0.foto != f.id && $0.marke == ra.marke && $0.art == ra.art }) else { continue }
                aus[p.id] = e.foto
            }
            // Nie alle Teile eines Fotos streichen: Dann bleibt das Foto, wie es ist.
            if f.posten.allSatisfy({ aus[$0.id] != nil }) { for p in f.posten { aus[p.id] = nil } }
        }
        return aus
    }
}
