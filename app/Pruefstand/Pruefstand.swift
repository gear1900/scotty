import Foundation
import Observation
import UIKit

/// Ein Lauf, wie er in `Documents/Laeufe/` abgelegt wird (zum Auswerten am Mac).
struct Lauf: Codable, Sendable {
    var fallId: String
    var beginn: Date
    /// `text`, `modell`, `wahl`, `frage`, `kette`
    var schritt: String
    /// Bei „Ganze Mahlzeit“: 1 = erster Durchgang, 2 = neu bewertet, nachdem das Restaurant bekannt wurde.
    var durchgang: Int?
    var notiz: String
    var umfeld: [String]
    var restaurant: String?
    var schritte: [EssensProtokoll.Schritt]
    var ergebnis: GeraetAuswertung?
    var claude: Referenz?
    var geraet: String
    var fassung: String
    /// Regeln der Kette: `K5` (wie Scotty) oder `K6` (neu).
    var regeln: String?
    /// Restaurant, das dieses Foto selbst verraten hat, und woran.
    var erkanntesRestaurant: String?
    var erkanntWoran: String?
}

/// Was die Mahlzeit über sich weiß. Jedes Foto kann etwas beitragen; ändert sich das Wissen, werden die Fotos,
/// die mit älterem Wissen gerechnet wurden, neu gerechnet.
struct MahlzeitWissen: Codable, Hashable, Sendable {
    var restaurant: String?
    /// Woher: „Foto 17:10 · Text auf dem Foto“
    var quelle: String?
}

/// Ein Schritt im Ablauf einer Mahlzeit.
struct AblaufEreignis: Codable, Identifiable, Hashable, Sendable {
    var id: Int
    var fallId: String
    var fotoZeit: Date
    /// Neu gerechnet, weil die Mahlzeit inzwischen mehr weiß.
    var erneut: Bool
    /// Restaurant, mit dem gerechnet wurde (`nil` = noch unbekannt).
    var wissenDabei: String?
    var ergebnis: String
    var kcal: Double?
    var vorher: String?
    var vorherKcal: Double?
    /// Was die Mahlzeit durch dieses Foto gelernt hat.
    var gelernt: String?
}

struct MahlzeitAblauf: Codable, Sendable {
    var wissen = MahlzeitWissen()
    var ereignisse: [AblaufEreignis] = []
    /// Foto → Restaurant, mit dem es zuletzt gerechnet wurde (leer = ohne).
    var benutzt: [String: String] = [:]
    var runden: [String: Int] = [:]
    var fertig = false
}

/// Ein Foto im Vergleich: Ergebnis mit den alten Regeln (K5, wie Scotty) und den neuen (K6), dazu Claudes Wert.
struct VergleichZeile: Codable, Identifiable, Hashable, Sendable {
    var fallId: String
    var zeit: Date
    var notiz: String
    var claudeText: String?
    var claudeKcal: Double?
    var altText: String?
    var altKcal: Double?
    var neuText: String?
    var neuKcal: Double?
    var id: String { fallId }
}

/// Vorgabe fürs Restaurant beim Ketten-Lauf.
enum RestaurantVorgabe: String, CaseIterable, Identifiable {
    case automatisch = "Automatisch", keins = "Keins", mcdonalds = "McDonald's"
    var id: String { rawValue }
}

@MainActor
@Observable
final class Pruefstand {
    let faelle: [Fall]
    let mahlzeiten: [FallMahlzeit]
    /// Letztes Ketten-Ergebnis je Foto (seit dem Start der App).
    var ergebnisse: [String: GeraetAuswertung] = [:]
    /// Mitschrift des letzten Laufs je Foto.
    var mitschrift: [String: [EssensProtokoll.Schritt]] = [:]
    var laeuft: String?
    var laeuftWas = ""
    var mahlzeitLaeuft: String?
    var laeufeGespeichert = 0
    /// Regeln für die Kette: wie Scotty (K5) oder die neuen (K6).
    var regeln = EssensRegeln.k10
    /// Was „Alle Fotos vergleichen“ gegeneinander rechnet: bisherige gegen neue Regeln.
    static let vergleichPaar = [EssensRegeln.k8, EssensRegeln.k10]
    /// Ablauf je Mahlzeit (Wissen, Schritte).
    var ablaeufe: [String: MahlzeitAblauf] = [:]
    /// Teile (Posten-ids), die trotz Mahlzeit-Regel von Hand wieder mitgezählt werden.
    var trotzdem: Set<String> = []
    /// „Alle Fotos vergleichen“: läuft gerade, Fortschritt, Ergebnis (Fotos in Aufnahme-Reihenfolge).
    var vergleichLaeuft = false
    var vergleichStand = ""
    var vergleich: [VergleichZeile] = []

    let modellName = ModellArt.beschreibung
    let modellDa = EssensModellAuswahl.geraet() != nil
    private let produkte = Produktliste.mitGrundstock([])

    init() {
        faelle = FallLager.laden()
        mahlzeiten = FallLager.mahlzeiten(faelle)
        laeufeGespeichert = (try? FileManager.default.contentsOfDirectory(atPath: Self.ordner.path).count) ?? 0
    }

    var beschaeftigt: Bool { laeuft != nil || mahlzeitLaeuft != nil || vergleichLaeuft }

    func mahlzeit(von fall: Fall) -> FallMahlzeit? { mahlzeiten.first { $0.faelle.contains(fall) } }

    /// Was auf den übrigen Fotos derselben Mahlzeit erkannt wurde (wie `mahlzeitUmfeld` in Scotty).
    func umfeld(fuer fall: Fall) -> [String] {
        var gesehen = Set<String>()
        return (mahlzeit(von: fall)?.faelle ?? []).filter { $0.id != fall.id }
            .flatMap { ergebnisse[$0.id]?.posten.map(\.name).filter { $0 != "Unbekannt" } ?? [] }
            .filter { gesehen.insert($0).inserted }
    }

    // MARK: Mahlzeit-Regel: Teil mit eigenem Foto zählt nicht doppelt

    /// Teile, die in dieser Mahlzeit nicht mitzählen: Posten-id → Foto, auf dem das Teil für sich allein steht.
    func nebenteile(_ m: FallMahlzeit) -> [String: String] {
        guard regeln.eigenesFotoEinmal else { return [:] }
        let fotos = m.faelle.compactMap { f in ergebnisse[f.id].map { MahlzeitRegeln.Foto(id: f.id, posten: $0.posten) } }
        return MahlzeitRegeln.nebenteile(fotos).filter { !trotzdem.contains($0.key) }
    }

    /// Posten eines Fotos, die nicht mitzählen (mit dem Foto, das der Grund ist).
    func nichtGezaehlt(_ fall: Fall) -> [(posten: GeraetPosten, eigenesFoto: Fall)] {
        guard let m = mahlzeit(von: fall), let erg = ergebnisse[fall.id] else { return [] }
        let n = nebenteile(m)
        return erg.posten.compactMap { p in
            n[p.id].flatMap { id in m.faelle.first { $0.id == id } }.map { (p, $0) }
        }
    }

    /// Kalorien eines Fotos, wie sie in der Mahlzeit zählen (`nil` = noch nicht gelaufen).
    func gezaehlt(_ fall: Fall) -> Double? {
        guard let erg = ergebnisse[fall.id] else { return nil }
        let raus = Set(nichtGezaehlt(fall).map(\.posten.id))
        return erg.posten.filter { !raus.contains($0.id) }.compactMap(\.kcal).reduce(0, +)
    }

    // MARK: Einzelne Schritte

    /// Nur lesen: Strichcode und Text auf dem Foto (ohne Sprachmodell).
    func textLesen(_ fall: Fall) async {
        guard let jpeg = FallLager.jpeg(fall.id) else { return }
        let s = await mitMitschrift(fall, was: "Text lesen") {
            let leser = VisionEssensBildLeser()
            var start = Date()
            let codes = await leser.strichcodes(jpeg)
            EssensProtokoll.notiere("text", "Strichcode", ausgabe: codes.isEmpty ? "keiner" : codes.joined(separator: ", "),
                                    sekunden: Date().timeIntervalSince(start))
            start = Date()
            let text = await leser.text(jpeg)
            EssensProtokoll.notiere("text", "Text auf dem Foto",
                                    ausgabe: text.isEmpty ? "nichts gelesen" : text.joined(separator: " | "),
                                    sekunden: Date().timeIntervalSince(start))
        }.1
        speichere(Lauf(fall: fall, schritt: "text", schritte: s))
    }

    /// Die Frage „Was ist das?“ ans Sprachmodell, genau wie in der Kette (mit Notiz, gelesenem Text und – wenn
    /// gewünscht – den Nachbarfotos als Hinweis).
    func modellFragen(_ fall: Fall, mitNachbarn: Bool) async {
        guard let jpeg = FallLager.jpeg(fall.id) else { return }
        let nachbarn = mitNachbarn ? umfeld(fuer: fall) : []
        let notiz = EssensAuswertung.modellNotiz(fall.notiz, umfeld: nachbarn)
        let art = fall.essensArt
        let vorn = regeln.nurVordergrund
        let s = await mitMitschrift(fall, was: "Modell fragen: Was ist das?") {
            guard let m = EssensModellAuswahl.geraet() else {
                EssensProtokoll.notiere("fehler", "Kein Sprachmodell", ausgabe: "Auf diesem Gerät läuft kein Sprachmodell.")
                return
            }
            let text = await VisionEssensBildLeser().text(jpeg)
            EssensProtokoll.notiere("text", "Text auf dem Foto", ausgabe: text.isEmpty ? "nichts gelesen" : text.joined(separator: " | "))
            if await m.bestandteile(jpeg: jpeg, notiz: notiz, text: text, art: art, nurVordergrund: vorn) == nil {
                EssensProtokoll.notiere("fehler", "Modell: Was ist das?", ausgabe: "Keine verwertbare Antwort.")
            }
        }.1
        speichere(Lauf(fall: fall, schritt: "modell", umfeld: nachbarn, schritte: s))
    }

    /// Die Frage „Welches Produkt?“ mit den Produkten eines Restaurants als Auswahl, wie in der Kette.
    func produktWaehlen(_ fall: Fall, restaurant: String) async {
        guard let jpeg = FallLager.jpeg(fall.id) else { return }
        let trinken = fall.essensArt == .getraenk
        let optionen = produkte.vonMarke(restaurant).filter { trinken == ($0.einheit == "ml") }.map(\.anzeigeName)
        let s = await mitMitschrift(fall, was: "Modell fragen: Welches Produkt?") {
            guard let m = EssensModellAuswahl.geraet() else {
                EssensProtokoll.notiere("fehler", "Kein Sprachmodell", ausgabe: "Auf diesem Gerät läuft kein Sprachmodell.")
                return
            }
            let i = await m.waehle(jpeg: jpeg, frage: "Auf dem Foto ist etwas von \(restaurant). Welches dieser Produkte ist es?",
                                   optionen: optionen)
            EssensProtokoll.notiere("ergebnis", "Auswahl", ausgabe: i.map { optionen[$0] } ?? "keins gewählt")
        }.1
        speichere(Lauf(fall: fall, schritt: "wahl", restaurant: restaurant, schritte: s))
    }

    /// Eigene Frage ans Sprachmodell zu diesem Foto.
    func freieFrage(_ fall: Fall, frage: String) async {
        guard let jpeg = FallLager.jpeg(fall.id) else { return }
        let s = await mitMitschrift(fall, was: "Eigene Frage") {
            let start = Date()
            let antwort = await PruefstandModell.frage(jpeg: jpeg, frage: frage)
            EssensProtokoll.notiere("modell", "Eigene Frage", eingabe: frage, ausgabe: antwort,
                                    sekunden: Date().timeIntervalSince(start))
        }.1
        speichere(Lauf(fall: fall, schritt: "frage", schritte: s))
    }

    // MARK: Ganze Kette

    /// Die ganze Kette für ein Foto, wie Scotty sie rechnet (Knopf auf der Foto-Seite).
    func kette(_ fall: Fall, mitNachbarn: Bool, vorgabe: RestaurantVorgabe) async {
        let nachbarn = mitNachbarn ? umfeld(fuer: fall) : []
        let restaurant: String? = switch vorgabe {
        case .automatisch: mahlzeit(von: fall).flatMap { ablaeufe[$0.id]?.wissen.restaurant } ?? EssensAuswertung.restaurant(umfeld: nachbarn)
        case .keins: nil
        case .mcdonalds: "McDonald's"
        }
        _ = await rechne(fall, umfeld: nachbarn, restaurant: restaurant, durchgang: nil)
    }

    private func rechne(_ fall: Fall, umfeld nachbarn: [String], restaurant: String?, durchgang: Int?) async -> EssensErgebnis? {
        guard let jpeg = FallLager.jpeg(fall.id) else { return nil }
        var k = EssensAuswertung(produkte: produkte)
        k.umfeld = nachbarn
        k.restaurant = restaurant
        k.regeln = regeln
        let kette = k
        let notiz = fall.notiz.isEmpty ? nil : fall.notiz
        let art = fall.essensArt
        let id = fall.id
        let (erg, s) = await mitMitschrift(fall, was: "Ganze Kette") {
            await kette.auswerten(jpeg: jpeg, notiz: notiz, art: art, eintragId: id, revision: 1)
        }
        ergebnisse[fall.id] = erg.auswertung
        var lauf = Lauf(fall: fall, schritt: "kette", durchgang: durchgang, umfeld: nachbarn, restaurant: restaurant,
                        schritte: s, ergebnis: erg.auswertung)
        lauf.regeln = regeln.name
        lauf.erkanntesRestaurant = erg.restaurant
        lauf.erkanntWoran = erg.restaurantQuelle
        speichere(lauf)
        return erg
    }

    // MARK: Art und Supplement (F46, F47)

    /// Ein Foto, wie Scotty es ohne Nutzer einordnet: Vision-Text, Art vom Gerätemodell, Notiz vor Foto
    /// (`ArtEntscheidung.mitNotiz`), bei Supplements der Name (`SupplementName`, eigene Supplements des Nutzers),
    /// bei Essen und Getränken die Kette. Gestartet vom Mac mit `-art YES`; Ergebnis `Documents/Laeufe/<zeit>-art.json`.
    struct ArtZeile: Codable, Sendable {
        var fallId: String
        var notiz: String
        var text: [String]
        var modellArt: String?
        var art: String
        var supplement: String?
        var beschreibung: String?
        var kcal: Double?
        var posten: [String]
    }

    var artLaeuft = false

    func artUndSupplement(eigene: [String] = ["Kreatin"]) async {
        guard !beschaeftigt, !artLaeuft else { return }
        artLaeuft = true
        UIApplication.shared.isIdleTimerDisabled = true
        defer { artLaeuft = false; UIApplication.shared.isIdleTimerDisabled = false }
        var zeilen: [ArtZeile] = []
        for f in faelle {
            guard let jpeg = FallLager.jpeg(f.id) else { continue }
            let text = await BildAnalyse.text(fuer: jpeg)
            let modell = await ModellArt.art(fuer: jpeg, text: text)
            let art = ArtEntscheidung.mitNotiz(art: modell ?? f.essensArt, quelle: .geraet, notiz: f.notiz)
            var z = ArtZeile(fallId: f.id, notiz: f.notiz, text: text, modellArt: modell?.rawValue, art: art.rawValue, posten: [])
            if art == .supplement {
                let name = SupplementName.erkennen(notiz: f.notiz, packung: text, eigene: eigene)
                z.supplement = name
                z.beschreibung = SupplementName.beschreibung(name: name, notiz: f.notiz)
            } else if [.essen, .getraenk].contains(art) {
                var g = f
                g.art = art.rawValue
                let erg = await rechne(g, umfeld: [], restaurant: nil, durchgang: nil)
                z.beschreibung = erg?.auswertung.beschreibung
                z.posten = (erg?.auswertung.posten ?? []).map { p in
                    let menge = p.menge.map { "\(Int($0.rounded())) \(p.einheit) " } ?? ""
                    return "\(p.name) \(menge)\(Int((p.kcal ?? 0).rounded())) kcal"
                }
                z.kcal = erg?.auswertung.posten.compactMap(\.kcal).reduce(0, +)
            }
            zeilen.append(z)
        }
        schreibe(zeilen, name: "\(Self.stempel(Date()))-art.json")
    }

    // MARK: Mahlzeit Schritt für Schritt

    func ablauf(_ m: FallMahlzeit) -> MahlzeitAblauf { ablaeufe[m.id] ?? MahlzeitAblauf() }

    func ablaufZuruecksetzen(_ m: FallMahlzeit) {
        ablaeufe[m.id] = MahlzeitAblauf()
        for f in m.faelle {
            ergebnisse[f.id] = nil
            mitschrift[f.id] = nil
        }
    }

    /// Welches Foto ist als Nächstes dran? Zuerst Fotos, die mit älterem Wissen gerechnet wurden (höchstens dreimal
    /// je Foto), dann das nächste neue Foto.
    func naechstes(_ m: FallMahlzeit) -> (fall: Fall, erneut: Bool)? {
        let a = ablauf(m)
        let wissen = a.wissen.restaurant ?? ""
        if let f = m.faelle.first(where: { f in a.benutzt[f.id].map { $0 != wissen && (a.runden[f.id] ?? 0) < 3 } ?? false }) {
            return (f, true)
        }
        if let f = m.faelle.first(where: { a.benutzt[$0.id] == nil }) { return (f, false) }
        return nil
    }

    /// Einen Schritt weiter: ein Foto rechnen (oder neu rechnen) und festhalten, was die Mahlzeit dabei lernt.
    @discardableResult
    func ablaufSchritt(_ m: FallMahlzeit) async -> Bool {
        guard laeuft == nil else { return false }
        guard let (f, erneut) = naechstes(m) else {
            if var a = ablaeufe[m.id], !a.fertig {
                a.fertig = true
                ablaeufe[m.id] = a
                speichereAblauf(m, a)
            }
            return false
        }
        var a = ablauf(m)
        let wissen = a.wissen.restaurant
        let vorher = ergebnisse[f.id]
        guard let erg = await rechne(f, umfeld: umfeld(fuer: f), restaurant: wissen, durchgang: (a.runden[f.id] ?? 0) + 1) else { return false }
        a.benutzt[f.id] = wissen ?? ""
        a.runden[f.id, default: 0] += 1
        var gelernt: String?
        if a.wissen.restaurant == nil, let r = erg.restaurant {
            let woran = erg.restaurantQuelle ?? "erkannt"
            a.wissen = MahlzeitWissen(restaurant: r, quelle: "Foto \(Zahl.uhrzeit(f.zeit)) · \(woran)")
            gelernt = "\(r) (\(woran))"
            // Stand der Name im Text, hat das Foto das Restaurant für sich selbst schon benutzt. Hat es das Modell am
            // Logo erkannt, wird auch dieses Foto mit dem neuen Wissen noch einmal gerechnet (Größe, Auswahl nach Art).
            if erg.restaurantQuelle == "Text auf dem Foto" { a.benutzt[f.id] = r }
        }
        let p = erg.auswertung.posten
        a.ereignisse.append(AblaufEreignis(
            id: a.ereignisse.count + 1, fallId: f.id, fotoZeit: f.zeit, erneut: erneut, wissenDabei: wissen,
            ergebnis: p.map(\.name).joined(separator: ", "), kcal: p.compactMap(\.kcal).reduce(0, +),
            vorher: erneut ? vorher?.posten.map(\.name).joined(separator: ", ") : nil,
            vorherKcal: erneut ? vorher?.posten.compactMap(\.kcal).reduce(0, +) : nil, gelernt: gelernt))
        ablaeufe[m.id] = a
        return true
    }

    /// Alle Schritte hintereinander, bis sich nichts mehr ändert.
    func ablaufDurchlaufen(_ m: FallMahlzeit) async {
        guard !beschaeftigt else { return }
        mahlzeitLaeuft = m.id
        defer { mahlzeitLaeuft = nil }
        while await ablaufSchritt(m) {}
    }

    // MARK: Alle Fotos vergleichen

    /// Rechnet jede Mahlzeit erst mit den alten Regeln (wie Scotty), dann mit den neuen, und stellt beides neben
    /// Claudes Werte. Dauert ein paar Minuten; der Bildschirm bleibt so lange an.
    func allesVergleichen() async {
        guard !beschaeftigt else { return }
        vergleichLaeuft = true
        UIApplication.shared.isIdleTimerDisabled = true
        let vorher = regeln
        defer {
            regeln = vorher
            vergleichLaeuft = false
            vergleichStand = ""
            UIApplication.shared.isIdleTimerDisabled = false
        }
        var zeilen: [String: VergleichZeile] = [:]
        for f in faelle {
            zeilen[f.id] = VergleichZeile(fallId: f.id, zeit: f.zeit, notiz: f.notiz, claudeText: f.claude?.text, claudeKcal: f.claude?.kcal)
        }
        let reihenfolge = Array(mahlzeiten.reversed())   // älteste zuerst
        for (durchgang, r) in Self.vergleichPaar.enumerated() {
            regeln = r
            for (n, m) in reihenfolge.enumerated() {
                vergleichStand = "\(r.name): Mahlzeit \(n + 1) von \(reihenfolge.count)"
                ablaufZuruecksetzen(m)
                mahlzeitLaeuft = m.id
                while await ablaufSchritt(m) {}
                mahlzeitLaeuft = nil
                for f in m.faelle {
                    let namen = ergebnisse[f.id]?.posten.map(\.name).joined(separator: ", ")
                    if durchgang == 0 {
                        zeilen[f.id]?.altText = namen
                        zeilen[f.id]?.altKcal = gezaehlt(f)
                    } else {
                        zeilen[f.id]?.neuText = namen
                        zeilen[f.id]?.neuKcal = gezaehlt(f)
                    }
                }
            }
        }
        vergleich = faelle.compactMap { zeilen[$0.id] }
        schreibe(vergleich, name: "\(Self.stempel(Date()))-vergleich-\(Self.vergleichPaar[0].name)-\(Self.vergleichPaar[1].name).json")
    }

    private func speichereAblauf(_ m: FallMahlzeit, _ a: MahlzeitAblauf) {
        struct Datei: Codable {
            var mahlzeit: String
            var beginn: Date
            var regeln: String
            var wissen: MahlzeitWissen
            var ereignisse: [AblaufEreignis]
            var iphoneKcal: Double
            var claudeKcal: Double?
            /// Kalorien ohne die Mahlzeit-Regel und die Teile, die sie gestrichen hat.
            var iphoneKcalAlleTeile: Double
            var nichtGezaehlt: [String]
        }
        let alle = m.faelle.compactMap { ergebnisse[$0.id] }.flatMap(\.posten).compactMap(\.kcal).reduce(0, +)
        let summe = m.faelle.compactMap { gezaehlt($0) }.reduce(0, +)
        let raus = m.faelle.flatMap { f in nichtGezaehlt(f).map { "\($0.posten.name) auf Foto \(Zahl.uhrzeit(f.zeit)) (eigenes Foto \(Zahl.uhrzeit($0.eigenesFoto.zeit)))" } }
        let d = Datei(mahlzeit: m.id, beginn: m.beginn, regeln: regeln.name, wissen: a.wissen, ereignisse: a.ereignisse,
                      iphoneKcal: summe, claudeKcal: m.claudeKcal, iphoneKcalAlleTeile: alle, nichtGezaehlt: raus)
        schreibe(d, name: "\(Self.stempel(Date()))-\(m.id.prefix(8))-mahlzeit-\(regeln.name).json")
    }

    // MARK: Mitschrift und Ablage

    private func mitMitschrift<T: Sendable>(_ fall: Fall, was: String,
                                            _ arbeit: @escaping @Sendable () async -> T) async -> (T, [EssensProtokoll.Schritt]) {
        laeuft = fall.id
        laeuftWas = was
        mitschrift[fall.id] = []
        let id = fall.id
        let p = EssensProtokoll { [weak self] s in
            Task { @MainActor in
                guard let self, !(self.mitschrift[id] ?? []).contains(where: { $0.nr == s.nr }) else { return }
                self.mitschrift[id, default: []].append(s)
            }
        }
        let wert = await EssensProtokoll.$aktuell.withValue(p) { await arbeit() }
        mitschrift[id] = p.schritte
        laeuft = nil
        return (wert, p.schritte)
    }

    static var ordner: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Laeufe", isDirectory: true)
    }

    private static func stempel(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return f.string(from: d)
    }

    private func speichere(_ lauf: Lauf) {
        schreibe(lauf, name: "\(Self.stempel(lauf.beginn))-\(lauf.fallId.prefix(8))-\(lauf.schritt).json")
    }

    private func schreibe(_ wert: some Encodable, name: String) {
        guard let d = try? JSONFormat.kodierer(.geraet).encode(wert) else { return }
        if (try? Dateien.schreibeAtomar(d, nach: Self.ordner.appendingPathComponent(name))) != nil { laeufeGespeichert += 1 }
    }
}

extension Lauf {
    @MainActor
    init(fall: Fall, schritt: String, durchgang: Int? = nil, umfeld: [String] = [], restaurant: String? = nil,
         schritte: [EssensProtokoll.Schritt], ergebnis: GeraetAuswertung? = nil) {
        var info = utsname()
        uname(&info)
        let typ = withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        self.init(fallId: fall.id, beginn: Date(), schritt: schritt, durchgang: durchgang, notiz: fall.notiz,
                  umfeld: umfeld, restaurant: restaurant, schritte: schritte, ergebnis: ergebnis, claude: fall.claude,
                  geraet: "\(typ) · iOS \(UIDevice.current.systemVersion)", fassung: ScottyKern.kettenFassung)
    }
}
