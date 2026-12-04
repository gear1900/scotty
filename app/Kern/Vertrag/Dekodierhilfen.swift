import Foundation

/// Nachsichtiges Lesen nach Vertrag: unbekannte Schlüssel werden ignoriert, fehlende oder `null` gelten als „unbekannt“,
/// Zahlen dürfen als Ganz- oder Kommazahl kommen, einzelne kaputte Listenelemente werden übersprungen.
struct Nachsichtig<T: Decodable>: Decodable {
    let wert: T?
    init(from decoder: Decoder) throws {
        wert = try? T(from: decoder)
    }
}

extension KeyedDecodingContainer {
    func zahl(_ k: Key) -> Double? {
        if let d = try? decodeIfPresent(Double.self, forKey: k) { return d }
        if let s = try? decodeIfPresent(String.self, forKey: k) {
            return Double(s.replacingOccurrences(of: ",", with: "."))
        }
        return nil
    }

    func ganz(_ k: Key) -> Int? {
        if let i = try? decodeIfPresent(Int.self, forKey: k) { return i }
        if let d = zahl(k), d.isFinite { return Int(d.rounded()) }
        return nil
    }

    func text(_ k: Key) -> String? {
        (try? decodeIfPresent(String.self, forKey: k)) ?? nil
    }

    func wahr(_ k: Key) -> Bool? {
        if let b = try? decodeIfPresent(Bool.self, forKey: k) { return b }
        if let i = try? decodeIfPresent(Int.self, forKey: k) { return i != 0 }
        return nil
    }

    func zeit(_ k: Key) -> Date? {
        text(k).flatMap(VertragsZeit.datum)
    }

    func objekt<T: Decodable>(_ k: Key, als: T.Type = T.self) -> T? {
        (try? decodeIfPresent(Nachsichtig<T>.self, forKey: k))?.wert
    }

    func liste<T: Decodable>(_ k: Key, von: T.Type = T.self) -> [T] {
        guard let roh = try? decodeIfPresent([Nachsichtig<T>].self, forKey: k) else { return [] }
        return roh.compactMap(\.wert)
    }
}
