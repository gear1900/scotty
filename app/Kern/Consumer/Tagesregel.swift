import Foundation

extension ScottyKern {
    /// Ordnet Zeitpunkte ihrem Tag zu (Tagesanfang): Bio-Tag aus Band/Apple Health oder Mitternacht, je nach
    /// Einstellung „Tag endet beim Einschlafen“. Einmal holen und für viele Einträge benutzen.
    public func tagesZuordnung(kalender: Calendar = .current) -> (Date) -> Date {
        let r = TagRechner(kalender: kalender, gesundheit: gesundheit.tage, band: band.tage,
                           mitSchlaf: einstellungen.tagEndetMitSchlaf)
        return { zeit in VertragsZeit.tag(r.bioTag(zeit), zone: kalender.timeZone) ?? kalender.startOfDay(for: zeit) }
    }

    /// Der Tag, der gerade läuft (nach derselben Regel).
    public var heutigerTag: Date { tagesZuordnung()(Zeitgeber.jetzt) }
}
