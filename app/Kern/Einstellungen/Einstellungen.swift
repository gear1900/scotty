import Foundation
import Observation

/// Lokale Einstellungen (UserDefaults): Studio, Trainingstage, Trainingszeit.
@MainActor
@Observable
public final class Einstellungen {
    @ObservationIgnored let speicher: UserDefaults

    /// Wochentage mit Training (`Calendar`-Zählung: 1 = Sonntag, 2 = Montag … 7 = Samstag). Standard: Mo, Mi, Fr.
    public var trainingstage: Set<Int> {
        didSet { speicher.set(Array(trainingstage).sorted(), forKey: "trainingstage") }
    }

    /// Übliche Trainingszeit als Minuten nach Mitternacht (Standard 06:30).
    public var trainingsbeginnMinuten: Int {
        didSet { speicher.set(trainingsbeginnMinuten, forKey: "trainingsbeginn") }
    }

    public var studio: StudioPunkt? {
        didSet {
            if let studio, let d = try? JSONFormat.kodierer(.knapp).encode(studio) {
                speicher.set(d, forKey: "studio")
            } else {
                speicher.removeObject(forKey: "studio")
            }
        }
    }

    /// Scotty hat die Apple-Health-Erlaubnis schon einmal angefragt (der Nutzer hat „verbinden“ getippt).
    /// Welche Werte freigegeben sind, verrät HealthKit beim Lesen nicht.
    public var gesundheitGefragt: Bool {
        didSet { speicher.set(gesundheitGefragt, forKey: "gesundheitGefragt") }
    }

    /// Vertrag 1.28: Betriebsart. `nil` = noch nie gewählt (dann setzt `ScottyKern` beim Start `allein`).
    public var betriebsart: Betriebsart? {
        didSet { speicher.set(betriebsart?.rawValue, forKey: "betriebsart") }
    }

    /// Rückmeldungen einer eigenen KI (Tresor) ohne Rückfrage übernehmen (Standard aus).
    public var immerUebernehmen: Bool {
        didSet { speicher.set(immerUebernehmen, forKey: "immerUebernehmen") }
    }

    /// Wann ein Tag endet: beim Einschlafen (Bio-Tag, Standard) oder um Mitternacht.
    public var tagEndetMitSchlaf: Bool {
        didSet { speicher.set(tagEndetMitSchlaf, forKey: "tagEndetMitSchlaf") }
    }

    /// Zustimmung zum Tresor (Regel 5.1.2) einmal gegeben.
    public var tresorZugestimmt: Bool {
        didSet { speicher.set(tresorZugestimmt, forKey: "tresorZugestimmt") }
    }

    /// Erinnerungen als Mitteilungen auf dem iPhone (Consumer-Fassung; in `mac` kommen sie per Telegram).
    public var erinnerungenAn: Bool {
        didSet { speicher.set(erinnerungenAn, forKey: "erinnerungenAn") }
    }

    /// Supplements, an die Scotty erinnert (Einrichtung bzw. „Ich“). `nil` = nie gefragt; dann gilt ein Kreatin,
    /// das der Stand nennt, siehe `ScottyKern.erinnerungsSupplements`. Leer = an keins.
    public var supplements: [ErinnerungsSupplement]? {
        didSet {
            if let s = supplements, let d = try? JSONFormat.kodierer(.knapp).encode(s) { speicher.set(d, forKey: "supplements") }
            else { speicher.removeObject(forKey: "supplements") }
        }
    }

    /// Supplement-Erinnerungen bis zum Abend verschoben bzw. Tage ausgesetzt (F16, Knöpfe in der Mitteilung).
    public var supplementPause: SupplementPause {
        didSet {
            if !supplementPause.leer, let d = try? JSONFormat.kodierer(.knapp).encode(supplementPause) {
                speicher.set(d, forKey: "supplementPause")
            } else {
                speicher.removeObject(forKey: "supplementPause")
            }
        }
    }

    /// Jedes Essens- und Getränkefoto zusätzlich von Claude prüfen lassen (Standard aus, nur mit Einwilligung).
    public var claudePruefen: Bool {
        didSet { speicher.set(claudePruefen, forKey: "claudePruefen") }
    }

    /// Essen, Getränke, Gewicht und Körperfett nach Apple Health schreiben (Standard aus, Freigabe zum Schreiben nötig).
    public var healthSchreiben: Bool {
        didSet { speicher.set(healthSchreiben, forKey: "healthSchreiben") }
    }

    /// Einwilligung zur Kontrolle durch Claude einmal gegeben (Fotos und Notizen gehen an Anthropic).
    public var claudeZugestimmt: Bool {
        didSet { speicher.set(claudeZugestimmt, forKey: "claudeZugestimmt") }
    }

    /// Einwilligung, dass Claude Trainingsplan und Tagesvorschläge erstellt (Ziele, Körper, Training gehen an Anthropic).
    public var claudePlanZugestimmt: Bool {
        didSet { speicher.set(claudePlanZugestimmt, forKey: "claudePlanZugestimmt") }
    }

    /// Nach Essensfotos das Mengen-Blatt zeigen (Menge bestätigen).
    public var mengeFragen: Bool {
        didSet { speicher.set(mengeFragen, forKey: "mengeFragen") }
    }

    /// Kennung des gekoppelten Polar Loop (`nil` = kein Band gekoppelt).
    public var bandId: String? {
        didSet { speicher.set(bandId, forKey: "bandId") }
    }

    public var bandName: String? {
        didSet { speicher.set(bandName, forKey: "bandName") }
    }

    /// Nach jedem vollständigen Abgleich alles vom Band löschen, was älter als drei Tage ist (Standard an).
    /// Ohne Polar-App räumt sonst niemand auf, und das Band hat nur 15 MB.
    public var bandAufraeumen: Bool {
        didSet { speicher.set(bandAufraeumen, forKey: "bandAufraeumen") }
    }

    /// Schlafbedarf je Nacht in Minuten (Standard 8 Stunden) – Grundlage der Schlafschuld.
    public var schlafbedarfMinuten: Int {
        didSet { speicher.set(schlafbedarfMinuten, forKey: "schlafbedarfMinuten") }
    }

    /// Schlafbedarf aus den eigenen Nächten lernen (Standard an). Stellt der Nutzer den Bedarf von Hand, geht das aus.
    public var schlafbedarfLernen: Bool {
        didSet { speicher.set(schlafbedarfLernen, forKey: "schlafbedarfLernen") }
    }

    /// Blitz der Schnellkamera: "auto" (Standard), "an", "aus".
    public var blitz: String {
        didSet { speicher.set(blitz, forKey: "blitz") }
    }

    /// Nach jedem Foto eine Vorschau zum Prüfen zeigen (Standard an); aus = kurze Bestätigung wie früher.
    public var vorschauNachFoto: Bool {
        didSet { speicher.set(vorschauNachFoto, forKey: "vorschauNachFoto") }
    }

    /// Sprechen im Training: Knopf „Sprechen“ in den Sätzen (Standard an; mit AirPods über deren Mikro, sonst übers iPhone).
    public var airpodsEingabe: Bool {
        didSet { speicher.set(airpodsEingabe, forKey: "airpodsEingabe") }
    }

    /// AirPods im Training: Scotty sagt Übung und gespeicherte Sätze an (Standard an, wirkt nur mit verbundenen AirPods).
    public var airpodsAnsage: Bool {
        didSet { speicher.set(airpodsAnsage, forKey: "airpodsAnsage") }
    }

    /// Wer die App benutzt und was er erreichen will (siehe `Profil`). Leer = es gelten die Werte aus dem Stand (Standardwerte).
    public var profil: Profil {
        didSet {
            if let d = try? JSONFormat.kodierer(.knappIso).encode(profil) { speicher.set(d, forKey: "profil") }
        }
    }

    /// Darstellung: "system" (Standard, wie das iPhone), "hell" oder "dunkel".
    public var darstellung: String {
        didSet { speicher.set(darstellung, forKey: "darstellung") }
    }

    /// Stimme der Ansagen (Kennung von iOS); `nil` = die beste installierte deutsche Stimme.
    public var airpodsStimme: String? {
        didSet { speicher.set(airpodsStimme, forKey: "airpodsStimme") }
    }

    /// Montag der zuletzt angesehenen Woche im Wochenrückblick (`JJJJ-MM-TT`, leer = noch keine). Steht hier und nicht
    /// in `UserDefaults.standard`, damit die Demo (eigene Einstellungen) die echte Woche nicht als gesehen markiert (F26).
    public var storyGesehen: String {
        didSet { speicher.set(storyGesehen, forKey: "storyGesehen") }
    }

    public init(speicher: UserDefaults = .standard) {
        self.speicher = speicher
        airpodsStimme = speicher.string(forKey: "airpodsStimme")
        gesundheitGefragt = speicher.bool(forKey: "gesundheitGefragt")
        betriebsart = speicher.string(forKey: "betriebsart").flatMap(Betriebsart.init(rawValue:))
        immerUebernehmen = speicher.bool(forKey: "immerUebernehmen")
        tresorZugestimmt = speicher.bool(forKey: "tresorZugestimmt")
        tagEndetMitSchlaf = speicher.object(forKey: "tagEndetMitSchlaf") as? Bool ?? true
        erinnerungenAn = speicher.object(forKey: "erinnerungenAn") as? Bool ?? true
        mengeFragen = speicher.object(forKey: "mengeFragen") as? Bool ?? true
        claudePruefen = speicher.bool(forKey: "claudePruefen")
        healthSchreiben = speicher.bool(forKey: "healthSchreiben")
        claudeZugestimmt = speicher.bool(forKey: "claudeZugestimmt")
        claudePlanZugestimmt = speicher.bool(forKey: "claudePlanZugestimmt")
        supplements = speicher.data(forKey: "supplements").flatMap { try? JSONFormat.dekodierer(.knapp).decode([ErinnerungsSupplement].self, from: $0) }
        supplementPause = speicher.data(forKey: "supplementPause")
            .flatMap { try? JSONFormat.dekodierer(.knapp).decode(SupplementPause.self, from: $0) } ?? SupplementPause()
        bandId = speicher.string(forKey: "bandId")
        bandName = speicher.string(forKey: "bandName")
        bandAufraeumen = speicher.object(forKey: "bandAufraeumen") as? Bool ?? true
        schlafbedarfMinuten = speicher.object(forKey: "schlafbedarfMinuten") as? Int ?? 480
        schlafbedarfLernen = speicher.object(forKey: "schlafbedarfLernen") as? Bool ?? true
        vorschauNachFoto = speicher.object(forKey: "vorschauNachFoto") as? Bool ?? true
        airpodsEingabe = speicher.object(forKey: "airpodsEingabe") as? Bool ?? true
        airpodsAnsage = speicher.object(forKey: "airpodsAnsage") as? Bool ?? true
        blitz = speicher.string(forKey: "blitz") ?? "auto"
        darstellung = speicher.string(forKey: "darstellung") ?? "system"
        storyGesehen = speicher.string(forKey: "storyGesehen") ?? ""
        if let d = speicher.data(forKey: "profil"), let p = try? JSONFormat.dekodierer(.knappIso).decode(Profil.self, from: d) {
            profil = p
        } else {
            profil = Profil()
        }
        // Ohne Eintrag keine Trainingstage: Neue Nutzer legen sie in der Einrichtung oder unter „Ich“ fest (Stufe 4).
        trainingstage = Set(speicher.array(forKey: "trainingstage") as? [Int] ?? [])
        // Standard 06:30 (A7). Stand noch der alte Standard 18:00 drin, einmalig auf 06:30 umstellen.
        var beginn = speicher.object(forKey: "trainingsbeginn") as? Int ?? 6 * 60 + 30
        if beginn == 18 * 60, !speicher.bool(forKey: "trainingsbeginnUmgestellt") {
            beginn = 6 * 60 + 30
            speicher.set(beginn, forKey: "trainingsbeginn")
        }
        speicher.set(true, forKey: "trainingsbeginnUmgestellt")
        trainingsbeginnMinuten = beginn
        if let d = speicher.data(forKey: "studio") {
            studio = try? JSONFormat.dekodierer(.knapp).decode(StudioPunkt.self, from: d)
        } else {
            studio = nil
        }
    }

    /// Kurzer Klartext der Trainingstage, z. B. „Mo, Mi, Fr“.
    public var trainingstageText: String {
        let t = Wochentage.reihenfolge.filter(trainingstage.contains).map(Wochentage.kurz)
        return t.isEmpty ? "Keine" : t.joined(separator: ", ")
    }
}
