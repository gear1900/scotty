import Foundation

/// Ein Etikett der Bildklassifikation (Vision-Kennung + Sicherheit 0…1).
public struct Etikett: Sendable, Hashable {
    public var name: String
    public var sicherheit: Double

    public init(_ name: String, _ sicherheit: Double) {
        self.name = name
        self.sicherheit = sicherheit
    }
}

/// Umstände der Aufnahme.
public struct AufnahmeKontext: Sendable, Hashable {
    public var zeitpunkt: Date
    /// `nil` = Standort unbekannt.
    public var imStudio: Bool?
    /// Wochentage mit Training, `Calendar`-Zählung (1 = Sonntag … 7 = Samstag).
    public var trainingstage: Set<Int>
    public var kalender: Calendar

    public init(zeitpunkt: Date, imStudio: Bool?, trainingstage: Set<Int>, kalender: Calendar = .current) {
        self.zeitpunkt = zeitpunkt
        self.imStudio = imStudio
        self.trainingstage = trainingstage
        self.kalender = kalender
    }

    public var istTrainingstag: Bool {
        trainingstage.contains(kalender.component(.weekday, from: zeitpunkt))
    }

    public var stunde: Int { kalender.component(.hour, from: zeitpunkt) }
}

/// Ergebnis der Grob-Erkennung.
public struct ArtErgebnis: Sendable, Hashable {
    public var art: Art
    /// Punktzahl je Art (zur Nachvollziehbarkeit / Fehlersuche).
    public var punkte: [Art: Double]
}

/// Reine Entscheidungsfunktion: Etiketten + Kontext → `art_vermutung`.
///
/// Verfahren:
/// 1. Jedes Etikett zählt mit seiner Sicherheit für die Art, zu der es gehört (Tabellen unten,
///    Vision-Kennungen aus `ClassifyImageRequest.supportedIdentifiers`). Starke Hinweise zählen voll,
///    schwache (z. B. „Becher“, „Glas“, „Dose“) halb.
/// 2. Kontext: im Studio +0,25 für Training (nur wenn kein starker Essens-/Getränke-Hinweis);
///    Trainingstag +0,05 für Training; morgens (5–10 Uhr) +0,05 für Waage und Supplement;
///    zu Essenszeiten (11–14, 17–21 Uhr) +0,05 für Essen.
/// 3. Höchste Punktzahl gewinnt, wenn sie mindestens `mindestPunkte` erreicht; sonst „Sonstiges“ – auch im
///    Studio (das Studio ist seit A7 nur ein Hinweis, nie allein ausschlaggebend).
public enum ArtEntscheidung {
    public static let mindestPunkte = 0.15

    static let essen: Set<String> = [
        "food", "meal", "dessert", "fruit", "vegetable", "meat", "baked_goods", "bread", "white_bread", "cake",
        "cake_regular", "birthday_cake", "cupcake", "cookie", "pastry", "pizza", "pasta", "spaghetti", "salad",
        "sandwich", "hamburger", "hotdog", "burrito", "taco", "sushi", "rice", "risotto", "soup", "curry", "steak",
        "sausage", "salami", "ham", "bacon", "poultry", "grilled_chicken", "fried_chicken", "fries", "potato",
        "egg", "fried_egg", "scrambled_eggs", "omelet", "cheese", "yogurt", "oatmeal", "cereal", "pancake",
        "waffle", "muffin", "croissant", "bagel", "pretzel", "donut", "chocolate", "candy", "ice_cream",
        "frozen_dessert", "pudding", "pie", "cheesecake", "tiramisu", "seafood", "fish", "salmon", "tuna",
        "shellfish_prepared", "noodles", "ramen", "dumpling", "gyoza", "kebab", "shawarma", "falafel", "hummus",
        "stir_fry", "casserole", "quesadilla", "nachos", "tortilla", "meatball", "spareribs", "schnitzel",
        "banana", "apple", "oranges", "berry", "strawberry", "blueberry", "grape", "melon", "watermelon",
        "avocado", "tomato", "broccoli", "carrot", "cucumber", "lettuce", "spinach", "mushroom", "nut", "almond",
        "peanut", "cashew", "granola", "brownie", "biscuit", "scone", "crepe", "souffle", "tapas", "antipasti",
        "paella", "biryani", "naan", "pita", "wonton", "springroll", "tempura", "teriyaki", "souvlaki", "satay",
        "sauerkraut", "coleslaw", "edamame", "quinoa", "bean", "green_beans", "corn", "pea", "onion", "garlic",
        "condiment", "butter", "honey", "jelly", "pickle", "popcorn", "plate", "bowl", "cutlery", "fork",
        "spoon", "knife", "chopsticks", "tableware", "utensil", "dining_room", "restaurant",
    ]
    static let essenSchwach: Set<String> = [
        "plate", "bowl", "fork", "spoon", "knife", "chopsticks", "tableware", "utensil", "dining_room",
        "restaurant", "cutlery",
    ]

    static let getraenk: Set<String> = [
        "drink", "beverage", "coffee", "tea_drink", "juice", "smoothie", "milkshake", "soda", "beer", "wine",
        "red_wine", "white_wine", "sparkling_wine", "cocktail", "liquor", "margarita", "martini", "mojito",
        "sangria", "tequila", "bubble_tea", "water", "liquid", "bottle", "wine_bottle", "drinking_glass", "cup",
        "mug", "jug", "thermos", "straw_drinking", "teapot", "kettle", "decanter", "keg", "can",
    ]
    static let getraenkSchwach: Set<String> = [
        "water", "liquid", "bottle", "drinking_glass", "cup", "mug", "jug", "thermos", "straw_drinking",
        "teapot", "kettle", "decanter", "keg", "can",
    ]

    static let training: Set<String> = [
        "barbell", "dumbbell", "health_club", "workout", "treadmill", "gymnastics", "sports_equipment",
        "weight_lifting", "exercise", "fitness", "gym", "kettlebell", "rowing_machine", "machine", "bench",
        "boxing", "kickboxing", "martial_arts", "yoga", "rock_climbing", "sport", "athletics",
    ]
    static let trainingSchwach: Set<String> = [
        "machine", "bench", "sport", "athletics", "sports_equipment", "yoga",
    ]

    static let waage: Set<String> = ["weight_scale", "scale", "bathroom_scale"]
    static let waageSchwach: Set<String> = []

    static let supplement: Set<String> = [
        "medicine", "pill", "pills", "capsule", "tablet_medicine", "vitamin", "supplement", "jar", "container",
        "sugar_cube", "powder",
    ]
    static let supplementSchwach: Set<String> = ["jar", "container", "sugar_cube", "powder"]

    static func gewicht(_ name: String) -> (Art, Double)? {
        let n = name.lowercased()
        if waage.contains(n) { return (.waage, waageSchwach.contains(n) ? 0.5 : 1.2) }
        if training.contains(n) { return (.training, trainingSchwach.contains(n) ? 0.5 : 1) }
        if supplement.contains(n) { return (.supplement, supplementSchwach.contains(n) ? 0.4 : 1) }
        if getraenk.contains(n) { return (.getraenk, getraenkSchwach.contains(n) ? 0.5 : 1) }
        if essen.contains(n) { return (.essen, essenSchwach.contains(n) ? 0.4 : 1) }
        return nil
    }

    /// Art, mit der ein Foto ausgewertet wird (F47, „die Notiz geht vor dem Foto“): Hat das Gerät ein Supplement oder
    /// „Sonstiges“ vermutet und nennt die Notiz sicher Essen oder ein Getränk („Neue majo“), gilt die Notiz. Hat der
    /// Nutzer die Art selbst gesetzt, bleibt sie; unsichere Notizen („Nur halber Löffel“) ändern nichts.
    public static func mitNotiz(art: Art, quelle: ArtQuelle, notiz: String) -> Art {
        guard quelle == .geraet, [.supplement, .sonstiges].contains(art) else { return art }
        let t = notiz.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return art }
        let e = TextRegeln.einordnen(t)
        guard e.sicher, e.befinden == nil, [.essen, .getraenk].contains(e.art) else { return art }
        return e.art
    }

    /// Entscheidet die Art.
    public static func entscheide(etiketten: [Etikett], kontext: AufnahmeKontext) -> ArtErgebnis {
        var punkte: [Art: Double] = [:]
        var starkEssenOderTrinken = false
        // „machine“ kommt auch bei Laptop, Kaffeemaschine & Co. (A8: Glas vor Laptop → machine 0,69). Zählt dann nicht.
        let elektronik = etiketten.contains { ["consumer_electronics", "computer", "appliance", "laptop"].contains($0.name) && $0.sicherheit >= 0.2 }
        for e in etiketten where e.sicherheit > 0 {
            if elektronik, e.name == "machine" { continue }
            guard let (art, faktor) = gewicht(e.name) else { continue }
            punkte[art, default: 0] += e.sicherheit * faktor
            if (art == .essen || art == .getraenk), faktor >= 1, e.sicherheit >= 0.3 { starkEssenOderTrinken = true }
        }

        // Kontext
        // Studio nur als Hinweis, nie allein ausschlaggebend (Vereinfachung nach A7): nur wenn Vision schon etwas
        // Trainingsartiges sieht.
        if kontext.imStudio == true, !starkEssenOderTrinken, punkte[.training, default: 0] > 0 { punkte[.training, default: 0] += 0.25 }
        if kontext.istTrainingstag, punkte[.training, default: 0] > 0 { punkte[.training, default: 0] += 0.05 }
        let h = kontext.stunde
        if (5..<10).contains(h) {
            if punkte[.waage, default: 0] > 0 { punkte[.waage, default: 0] += 0.05 }
            if punkte[.supplement, default: 0] > 0 { punkte[.supplement, default: 0] += 0.05 }
        }
        if (11..<14).contains(h) || (17..<21).contains(h), punkte[.essen, default: 0] > 0 {
            punkte[.essen, default: 0] += 0.05
        }

        // Feste Reihenfolge bei Gleichstand: Waage, Supplement, Training, Getränk, Essen.
        let reihenfolge: [Art] = [.waage, .supplement, .training, .getraenk, .essen]
        var beste: (Art, Double)?
        for art in reihenfolge {
            let p = punkte[art, default: 0]
            if p > (beste?.1 ?? 0) { beste = (art, p) }
        }
        if let (art, p) = beste, p >= mindestPunkte {
            return ArtErgebnis(art: art, punkte: punkte)
        }
        return ArtErgebnis(art: .sonstiges, punkte: punkte)
    }
}
