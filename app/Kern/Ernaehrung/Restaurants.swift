import Foundation

extension Produktliste {
    /// Restaurant-Produkte mit fester Portion (`packung`), Werte je 100 g/ml. Erkennt das Modell ein Restaurant (Logo),
    /// wählt es gezielt aus dieser Liste. McDonald's Deutschland: offizielle Produktseiten mcdonalds.com/de, gelesen am
    /// 26.11.2026 (Getränke auf die genannte Bechergröße gerechnet; Koffein steht dort nicht).
    public static let restaurants: [ProduktEintrag] = [
        m("Hamburger", "gericht", "g", 106, 244.3, 12.26, 27.36, 8.962, 6.509),
        m("Cheeseburger", "gericht", "g", 121, 253.7, 13.22, 24.79, 10.74, 6.116),
        m("Double Cheeseburger", "gericht", "g", 179, 257, 15.08, 17.32, 13.97, 4.469),
        m("Big Mac", "gericht", "g", 232, 234.9, 11.64, 18.1, 12.5, 3.707),
        m("Big Tasty Bacon", "gericht", "g", 359, 254, 13.65, 14.21, 15.88, 3.343),
        m("Hamburger Royal TS", "gericht", "g", 241, 222.4, 12.45, 14.94, 12.03, 3.651),
        m("Hamburger Royal Cheese", "gericht", "g", 213, 257.7, 15.49, 17.84, 13.62, 4.695),
        m("McChicken", "gericht", "g", 181, 249.2, 9.945, 27.07, 11.05, 4.365),
        m("Chickenburger", "gericht", "g", 127, 230.7, 8.661, 26.77, 6.85, 8.661),
        m("Fish Filet Classic", "gericht", "g", 156, 251.9, 10.9, 25.64, 11.54, 3.59),
        m("McWrap Chicken & Bacon", "gericht", "g", 241, 288.4, 11.62, 21.58, 17.01, 1.95),
        m("6 Chicken McNuggets", "fleisch", "g", 109, 245, 14.68, 16.51, 12.84, 0.7339),
        m("9 Chicken McNuggets", "fleisch", "g", 163, 246, 14.72, 16.56, 12.88, 0.7362),
        m("20 Chicken McNuggets", "fleisch", "g", 363, 245.7, 14.88, 16.53, 12.95, 0.7438),
        m("Pommes Frites klein", "beilage", "g", 80, 288.8, 3.5, 36.25, 13.75, 0.375),
        m("Pommes Frites mittel", "beilage", "g", 114, 288.6, 3.421, 35.96, 14.04, 0.3509),
        m("Pommes Frites groß", "beilage", "g", 160, 289.4, 3.438, 36.25, 13.75, 0.3125),
        // Dips und Tütchen ohne Portionsangabe im Namen (Portion steht in `packung`: Ketchup/Mayonnaise 20 ml, Dips
        // 25 ml) – sonst liest sich „Mayonnaise 20 ml (40 g)“ wie 20 ml, obwohl mit 40 gerechnet wurde.
        m("Ketchup", "sosse", "g", 23, 121.7, 1.739, 27.83, 0.4348, 18.7),
        m("Mayonnaise", "sosse", "g", 19, 742.1, 1.053, 2.105, 78.95, 2.105),
        m("Senf Sauce", "sosse", "g", 28, 210.7, 2.143, 22.86, 11.79, 20.36),
        m("Süßsauer Sauce", "sosse", "g", 30, 163.3, 0.3333, 36.67, 1, 32.33),
        m("Curry Sauce", "sosse", "g", 29, 162.1, 1.034, 34.48, 1.379, 33.1),
        m("Barbecue Sauce", "sosse", "g", 29, 165.5, 0.6897, 37.93, 1.034, 32.76),
        m("Coca-Cola 0,25 l", "getraenk", "ml", 250, 40, 0, 10, 0, 10),
        m("Coca-Cola 0,4 l", "getraenk", "ml", 400, 40, 0, 10, 0, 10),
        m("Coca-Cola 0,5 l", "getraenk", "ml", 500, 40, 0, 10, 0, 10),
        m("Coca-Cola Zero 0,4 l", "getraenk", "ml", 400, 0, 0, 0, 0, 0),
        m("Mezzo Mix 0,4 l", "getraenk", "ml", 400, 32, 0, 7.5, 0, 7.5),
        m("Fanta 0,4 l", "getraenk", "ml", 400, 37, 0, 9, 0, 8.75),
        m("Sprite Zero 0,4 l", "getraenk", "ml", 400, 1, 0, 0, 0, 0),
        m("McFlurry Cookie Dough", "suess", "g", 209, 216.7, 3.541, 34.45, 7.177, 24.4),
        m("McSundae Schoko", "suess", "g", 152, 187.5, 3.618, 30.26, 5.526, 28.29),
        m("Heiße Apfeltasche", "kuchen", "g", 80, 285, 2.875, 35, 15, 11.5),
        m("McMuffin Bacon & Egg", "fruehstueck", "g", 132, 225, 12.88, 19.7, 9.848, 1.742),
        // Kaufland Backshop, UNBESTÄTIGT (Entscheid 27.11.2026: trotzdem aufnehmen). Werte aus Claudes Auswertungen vom
        // 21. und 24.11.2026: Pizza Salami und Hot Dog nach Nutzereinträgen bei fddb.info, Teigstange und Börek
        // von Claude geschätzt. Portion = ein Stück wie verkauft. Ersetzen, sobald es belegte Werte gibt.
        k("Pizza Salami", "gericht", 125, 301, 10.3, 32, 14.1, 4.4, "fddb.info Nutzereintrag (unbestätigt), über Claude 21.11.2026"),
        k("Hot Dog", "gericht", 149, 236, 7.1, 28.1, 10.1, 4.6, "fddb.info Nutzereintrag Sorte Geflügel (unbestätigt), über Claude 21.11.2026"),
        k("Teigstange mit Hummus und Ajvar", "backwaren", 150, 288, 9.3, 38.7, 10.7, 2.7, "von Claude geschätzt (unbestätigt), 21.11.2026"),
        k("Börek Spinat-Käse", "backwaren", 180, 260, 8, 26, 14, 1.3, "von Claude geschätzt (unbestätigt), 21. und 24.11.2026"),
    ]

    private static func k(_ name: String, _ kategorie: String, _ portion: Double, _ kcal: Double, _ eiweiss: Double, _ kh: Double,
                          _ fett: Double, _ zucker: Double, _ quelle: String) -> ProduktEintrag {
        ProduktEintrag(marke: "Kaufland", name: name, markenAlias: ["Kaufland Backshop", "Kaufi"], einheit: "g", kcal: kcal,
                       eiweiss: eiweiss, kh: kh, fett: fett, zucker: zucker, packung: portion, kategorie: kategorie,
                       quelle: quelle, geprueftAm: "2026-11-27", unbestaetigt: true)
    }

    private static func m(_ name: String, _ kategorie: String, _ einheit: String, _ portion: Double, _ kcal: Double, _ eiweiss: Double,
                          _ kh: Double, _ fett: Double, _ zucker: Double) -> ProduktEintrag {
        ProduktEintrag(marke: "McDonald's", name: name, markenAlias: ["McDonalds", "Mc Donalds", "Mc Donald's", "McD"],
                       einheit: einheit, kcal: kcal, eiweiss: eiweiss, kh: kh, fett: fett, zucker: zucker, packung: portion,
                       kategorie: kategorie,
                       quelle: "mcdonalds.com/de Produktseite (je Portion, umgerechnet)", geprueftAm: "2026-11-26")
    }
}
