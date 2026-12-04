import AlarmKit

/// Leere Zusatzdaten für AlarmKit. Scotty braucht keine, der Typ ist aber Pflicht – und er muss in der App und in
/// der Widget-Erweiterung derselbe sein, damit die Karte „Schlummern“ zum Wecker passt.
struct WeckerMeta: AlarmMetadata {}
