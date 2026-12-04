import Foundation

/// Ein Produkt aus Open Food Facts (Werte je 100 g bzw. 100 ml). Datenbank-Lizenz ODbL; Quelle wird genannt.
public struct OFFProdukt: Hashable, Sendable {
    public var ean: String?
    public var name: String
    public var marke: String
    /// Packungsangabe wie geliefert („0,5 l“, „500 ml“, „30g“).
    public var menge: String?
    public var kcal: Double?
    public var eiweiss: Double?
    public var kh: Double?
    public var fett: Double?
    public var zucker: Double?
    public var koffeinMg: Double?

    public init(ean: String?, name: String, marke: String, menge: String?, kcal: Double?, eiweiss: Double?,
                kh: Double?, fett: Double?, zucker: Double? = nil, koffeinMg: Double? = nil) {
        self.ean = ean; self.name = name; self.marke = marke; self.menge = menge; self.kcal = kcal
        self.eiweiss = eiweiss; self.kh = kh; self.fett = fett; self.zucker = zucker; self.koffeinMg = koffeinMg
    }

    /// Alle vier Hauptwerte da und plausibel?
    public var istPlausibel: Bool {
        guard let k = kcal, let e = eiweiss, let c = kh, let f = fett else { return false }
        return Plausibilitaet.plausibel(kcal: k, eiweiss: e, kohlenhydrate: c, fett: f)
    }

    /// Packungsinhalt in g/ml und Einheit aus der Mengenangabe („0,5 l“ → 500 ml).
    public var packung: (menge: Double, einheit: String)? {
        guard let m = menge else { return nil }
        let a = MengenLeser.lies(m)
        guard let x = a.menge, let e = a.einheit, x > 0 else { return nil }
        return (x, e)
    }

    /// Für die Produktliste (erst nach Bestätigung durch den Nutzer übernehmen). `nil`, wenn Werte fehlen. Koffein nur,
    /// wenn es plausibel ist (`Plausibilitaet.koffein`, F35).
    public func alsProdukt(heute: Date = Zeitgeber.jetzt) -> ProduktEintrag? {
        guard let k = kcal, let e = eiweiss, let c = kh, let f = fett else { return nil }
        let p = packung
        let einheit = p?.einheit ?? "g"
        return ProduktEintrag(marke: marke, name: name, ean: ean, einheit: einheit, kcal: k, eiweiss: e,
                              kh: c, fett: f, zucker: zucker, koffeinMg: Plausibilitaet.koffein(koffeinMg, einheit: einheit),
                              packung: p?.menge,
                              quelle: "Open Food Facts" + (ean.map { " (EAN \($0))" } ?? ""),
                              geprueftAm: VertragsZeit.tagText(heute))
    }
}

/// Zugang zu Open Food Facts. Hinter einem Protokoll, damit Tests ohne Netz laufen.
public protocol OpenFoodFactsQuelle: Sendable {
    /// Produkt per Strichcode; `nil`, wenn unbekannt.
    func produkt(ean: String) async throws -> OFFProdukt?
    /// Textsuche (Marke + Name); nur Treffer mit kcal.
    func suche(_ text: String) async throws -> [OFFProdukt]
}

/// Liest die Antworten von Open Food Facts (reine Funktionen, testbar mit festem JSON).
public enum OFFLeser {
    static let felder = "code,product_name,product_name_de,brands,quantity,nutriments"

    /// Antwort von `/api/v2/product/<ean>.json`.
    public static func produkt(aus daten: Data) throws -> OFFProdukt? {
        guard let obj = try JSONSerialization.jsonObject(with: daten) as? [String: Any] else { return nil }
        guard (obj["status"] as? Int) == 1 || (obj["status"] as? String) == "success",
              let p = obj["product"] as? [String: Any] else { return nil }
        return produkt(p, ean: obj["code"] as? String)
    }

    /// Antwort von `search.openfoodfacts.org/search` (`hits`) oder `/cgi/search.pl` (`products`).
    public static func suche(aus daten: Data) throws -> [OFFProdukt] {
        guard let obj = try JSONSerialization.jsonObject(with: daten) as? [String: Any] else { return [] }
        let liste = (obj["hits"] as? [[String: Any]]) ?? (obj["products"] as? [[String: Any]]) ?? []
        return liste.compactMap { produkt($0, ean: nil) }.filter { $0.kcal != nil }
    }

    static func produkt(_ p: [String: Any], ean: String?) -> OFFProdukt? {
        let name = text(p["product_name_de"]) ?? text(p["product_name"]) ?? ""
        let marke: String
        if let a = p["brands"] as? [String] {
            marke = a.map { $0.replacingOccurrences(of: "xx:", with: "") }.first ?? ""
        } else {
            marke = (text(p["brands"]) ?? "").split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        }
        guard !name.isEmpty || !marke.isEmpty else { return nil }
        let n = p["nutriments"] as? [String: Any] ?? [:]
        var kcal = zahl(n["energy-kcal_100g"])
        if kcal == nil, let kj = zahl(n["energy-kj_100g"]) ?? zahl(n["energy_100g"]) { kcal = (kj / 4.184).rounded() }
        let koffein = zahl(n["caffeine_100g"]).map { ($0 * 1000 * 10).rounded() / 10 }
        return OFFProdukt(ean: text(p["code"]) ?? ean, name: name, marke: marke, menge: text(p["quantity"]),
                          kcal: kcal, eiweiss: zahl(n["proteins_100g"]), kh: zahl(n["carbohydrates_100g"]),
                          fett: zahl(n["fat_100g"]), zucker: zahl(n["sugars_100g"]), koffeinMg: koffein)
    }

    static func text(_ x: Any?) -> String? {
        guard let s = x as? String else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    static func zahl(_ x: Any?) -> Double? {
        if let d = x as? Double { return d }
        if let i = x as? Int { return Double(i) }
        if let n = x as? NSNumber { return n.doubleValue }
        if let s = x as? String { return Double(s.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }

    /// Bester Suchtreffer, wenn Marke UND Produktname passen und die Werte plausibel sind (wie am Mac).
    public static func passender(_ kandidaten: [OFFProdukt], marke: String, name: String) -> OFFProdukt? {
        let m = Suchtext.kernWoerter(marke)
        let n = Suchtext.kernWoerter(name).filter { w in !m.contains { Suchtext.gleich($0, w) } }
        var beste: (OFFProdukt, Double)?
        for k in kandidaten where k.istPlausibel {
            let km = Suchtext.kernWoerter(k.marke + " " + k.name)
            guard !m.isEmpty, m.allSatisfy({ w in km.contains { Suchtext.gleich($0, w) } }) else { continue }
            let g = n.isEmpty ? 0.5 : Suchtext.guete(frage: n, kandidat: Suchtext.kernWoerter(k.name))
            guard g >= 0.55 else { continue }
            if beste == nil || g > beste!.1 { beste = (k, g) }
        }
        return beste?.0
    }
}

/// Echter Zugang über das Netz. An Open Food Facts geht nur der Strichcode bzw. der Suchtext, keine Kennung des
/// Nutzers (eigener User-Agent, flüchtige Sitzung ohne Cookies und Cache).
public struct OpenFoodFactsClient: OpenFoodFactsQuelle {
    /// Open Food Facts bittet um „App/Version (Kontakt)“. Kontakt ist die Support-Adresse aus `Adressen` (eine Stelle).
    public static let userAgent = "Scotty/\(version) (\(Adressen.supportMail))"
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }
    public static let zeitlimit: TimeInterval = 6

    public init() {}

    static let sitzung: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = zeitlimit
        c.timeoutIntervalForResource = zeitlimit
        c.httpCookieAcceptPolicy = .never
        c.httpShouldSetCookies = false
        c.urlCache = nil
        c.httpAdditionalHeaders = ["User-Agent": userAgent]
        return URLSession(configuration: c)
    }()

    func hole(_ url: URL) async throws -> Data {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: Self.zeitlimit)
        r.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let (d, antwort) = try await Self.sitzung.data(for: r)
        if let h = antwort as? HTTPURLResponse, h.statusCode == 404 { return Data("{\"status\":0}".utf8) }
        guard let h = antwort as? HTTPURLResponse, (200..<300).contains(h.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return d
    }

    public func produkt(ean: String) async throws -> OFFProdukt? {
        let nur = ean.filter(\.isNumber)
        guard (8...14).contains(nur.count),
              let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(nur).json?fields=\(OFFLeser.felder)")
        else { return nil }
        return try OFFLeser.produkt(aus: try await hole(url))
    }

    public func suche(_ text: String) async throws -> [OFFProdukt] {
        var k = URLComponents(string: "https://search.openfoodfacts.org/search")!
        k.queryItems = [URLQueryItem(name: "q", value: String(text.prefix(80))),
                        URLQueryItem(name: "page_size", value: "8"),
                        URLQueryItem(name: "fields", value: OFFLeser.felder)]
        guard let url = k.url else { return [] }
        return try OFFLeser.suche(aus: try await hole(url))
    }
}
