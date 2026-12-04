import Foundation

/// Ein Vorschlag für die Frage „Nimmst du Nahrungsergänzungsmittel?“ (Einrichtung und „Ich“).
public struct SupplementVorschlag: Equatable, Sendable, Identifiable {
    public var name: String
    /// Übliche Tagesmenge als Vorbelegung; leer = „laut Packung“ (der Nutzer trägt seine ein).
    public var dosis: String
    /// Vorbelegte Uhrzeit, ab der erinnert wird.
    public var ab: Int
    /// Ein Satz, wofür es die meisten nehmen. Sachlich, ohne Versprechen.
    public var wofuer: String
    public var id: String { name }
}

/// Die Vorschlagsliste: was Leute, die trainieren, am häufigsten täglich nehmen. Bewusst kurz; alles andere
/// trägt man als eigenes Supplement ein. Eiweißpulver fehlt absichtlich, das zählt als Essen (Foto).
public enum SupplementKatalog {
    /// Erinnert wird zwischen dem Ende und dem Beginn der Ruhezeit.
    public static let stunden = Array(ErinnerungsRegeln.ruheBis..<ErinnerungsRegeln.ruheAb)
    public static let morgens = 8
    public static let abends = 20

    public static let vorschlaege: [SupplementVorschlag] = [
        .init(name: "Kreatin", dosis: "5 g", ab: morgens, wofuer: "Für Kraft und Muskelaufbau. Wirkt nur bei täglicher Einnahme."),
        .init(name: "Vitamin D", dosis: "", ab: morgens, wofuer: "Vor allem im Winter, wenn die Sonne fehlt."),
        .init(name: "Omega-3", dosis: "", ab: morgens, wofuer: "Fisch- oder Algenöl, am besten zu einer Mahlzeit."),
        .init(name: "Magnesium", dosis: "", ab: abends, wofuer: "Nehmen viele abends, etwa nach dem Training."),
        .init(name: "Zink", dosis: "", ab: abends, wofuer: "Oft zusammen mit Magnesium am Abend."),
        .init(name: "Vitamin B12", dosis: "", ab: morgens, wofuer: "Wichtig, wenn du vegan oder vegetarisch isst."),
        .init(name: "Multivitamin", dosis: "", ab: morgens, wofuer: "Ein Präparat für alles, meist zum Frühstück."),
        .init(name: "Eisen", dosis: "", ab: morgens, wofuer: "Nur, wenn ein Mangel festgestellt wurde."),
        .init(name: "Ashwagandha", dosis: "", ab: abends, wofuer: "Pflanzenextrakt, nehmen viele am Abend."),
        .init(name: "Melatonin", dosis: "", ab: abends, wofuer: "Vor dem Schlafen. Scotty erinnert bis 21 Uhr."),
    ]

    public static func vorschlag(_ name: String) -> SupplementVorschlag? {
        let n = Textform.suche(name)
        return vorschlaege.first { Textform.suche($0.name) == n }
    }

    /// Ein Supplement aus dem Vorschlag bzw. ein eigenes (dann morgens), mit dem Takt der übrigen.
    public static func neu(_ name: String, stuendlich: Bool) -> ErinnerungsSupplement {
        if let v = vorschlag(name) {
            return ErinnerungsSupplement(name: v.name, dosis: v.dosis, ab: v.ab, stuendlich: stuendlich)
        }
        return ErinnerungsSupplement(name: name, dosis: "", ab: morgens, stuendlich: stuendlich)
    }

    /// „Kreatin, Magnesium“ bzw. „keine“ für die Zeile in „Ich“.
    public static func kurz(_ liste: [ErinnerungsSupplement]) -> String {
        switch liste.count {
        case 0: "keine"
        case 1, 2: liste.map(\.name).joined(separator: ", ")
        default: "\(liste[0].name), \(liste[1].name) + \(liste.count - 2)"
        }
    }
}
