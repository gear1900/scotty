import Foundation

/// Status eines Eintrags für die Eintragsliste.
public enum EintragsStatus: Sendable, Hashable {
    /// Noch nicht (oder seit der letzten Änderung noch nicht wieder) von der Zentrale ausgewertet.
    case wartet
    /// Ausgewertet; `art` ist die endgültige Art, `ergebnis` der Klartext der Zentrale.
    case ausgewertet(art: Art, ergebnis: String)
    /// Vertrag 1.28, Mac-Betrieb: Der Mac hat noch nicht ausgewertet, das iPhone schon (vorläufig).
    case vorlaeufig(art: Art, ergebnis: String)

    public var text: String {
        switch self {
        case .wartet: "Wartet auf Auswertung"
        case .ausgewertet(_, let ergebnis): ergebnis.isEmpty ? "Ausgewertet" : ergebnis
        case .vorlaeufig(_, let ergebnis): "Vorläufig: " + ergebnis
        }
    }

    /// Endgültige Art aus der Auswertung (`nil`, solange sie wartet oder nur vorläufig ist).
    public var ausgewerteteArt: Art? {
        if case .ausgewertet(let art, _) = self { return art }
        return nil
    }

    /// Welche Art Scotty zeigt und zählt (B6): Hat der Nutzer die Art selbst gesetzt, gilt seine; sonst die endgültige
    /// Art aus der Auswertung, solange es keine gibt, die des Eintrags.
    public func anzeigeArt(_ e: Eintrag) -> Art { e.geltendeArt(ausgewertet: ausgewerteteArt) }

    /// Wartet noch auf die endgültige Auswertung (auch wenn das iPhone schon vorläufig etwas hat).
    public var istWartend: Bool {
        switch self {
        case .ausgewertet: false
        case .wartet, .vorlaeufig: true
        }
    }
}

extension EintragsStatus {
    /// Zahl der sichtbaren Einträge, die noch auf die Auswertung warten (gelöschte zählen nicht).
    public static func wartend(_ eintraege: [Eintrag], status: (Eintrag) -> EintragsStatus) -> Int {
        eintraege.filter { !$0.geloescht && status($0).istWartend }.count
    }
}

extension Stand {
    /// „ausgewertet“, wenn `verarbeitet` die id mit mindestens der Revision des Eintrags enthält, sonst „wartet“.
    public func status(fuer eintrag: Eintrag) -> EintragsStatus {
        guard let v = verarbeitung(fuer: eintrag.id), v.revision >= eintrag.revision else { return .wartet }
        return .ausgewertet(art: v.art, ergebnis: v.ergebnis)
    }

    /// Erster Tag, den `verarbeitet` abdeckt: `heute` und die Tage davor bis `GeraeteZentrale.verarbeitetTage`.
    /// `nil` ohne `heute`.
    public func verarbeitetAb(kalender: Calendar = .current) -> Date? {
        guard let datum = heute?.datum, let tag = VertragsZeit.tag(datum, zone: kalender.timeZone) else { return nil }
        return kalender.date(byAdding: .day, value: -(GeraeteZentrale.verarbeitetTage - 1), to: tag)
    }

    /// Wie `status(fuer:)`, aber ein Eintrag vor dem Fenster von `verarbeitet` wartet nicht: Der Stand führt ihn nur
    /// nicht mehr auf, gerechnet ist er (F1: sonst zählten ab dem 31. Tag alle alten Einträge wieder als wartend).
    /// `tagVon` liefert den Bio-Tag (Tagesregel). Er ist der Kalendertag oder der Tag davor; gefragt wird darum nur
    /// am ersten Tag des Fensters.
    public func status(fuer eintrag: Eintrag, tagVon: (Date) -> Date, kalender: Calendar = .current) -> EintragsStatus {
        let s = status(fuer: eintrag)
        guard case .wartet = s, let ab = verarbeitetAb(kalender: kalender) else { return s }
        let kalendertag = kalender.startOfDay(for: eintrag.aufgenommen)
        let davor = kalendertag < ab || (kalendertag == ab && tagVon(eintrag.aufgenommen) < ab)
        return davor ? .ausgewertet(art: eintrag.art, ergebnis: "") : s
    }
}

extension Eintrag {
    /// Die eine Regel „welche Art gilt“ (B6): Die Art, die der Nutzer selbst gesetzt hat, geht der Auswertung vor;
    /// ohne Auswertung bleibt die Art des Eintrags. Für Liste und Detail (`EintragsStatus.anzeigeArt`) und den
    /// Tagesstand (`GeraeteZentrale.wertung`).
    public func geltendeArt(ausgewertet: Art?) -> Art {
        artQuelle == .nutzer ? art : (ausgewertet ?? art)
    }
}
