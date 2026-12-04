import Foundation

// Spur A: Eine zentrale Stelle für Puls und Schlaf, die Band und Apple Health vereint. Die Ansichten fragen hier statt
// direkt beim Band; welche Quelle gilt, entscheidet `UhrRechnung` (getestet).

extension ScottyKern {
    // MARK: Puls im Training

    /// Pulsverlauf (Sekundenwerte) zwischen zwei Zeitpunkten: vom Band, wenn es für den Zeitraum eine Kurve hat,
    /// sonst aus Apple Health (Apple Watch, Amazfit über Zepp …). `nil`: nichts gemessen.
    public func pulsVerlauf(von: Date, bis: Date) async -> [Int]? {
        let ausBand = await band.pulsVerlauf(von: von, bis: bis)
        switch UhrRechnung.herkunft(bandHatWerte: ausBand != nil, healthVerbunden: gesundheit.zustand == .verbunden) {
        case .band: return ausBand
        case .health: return UhrRechnung.verlauf(await gesundheit.pulsProben(von: von, bis: bis), von: von, bis: bis)
        case nil: return nil
        }
    }

    /// Puls je Runde eines Trainings: vom Band, sonst aus Apple Health. Leer, solange nichts gemessen ist oder die
    /// Sätze keine Uhrzeit tragen.
    public func pulsRunden(_ training: TrainingsAngabe, beginn: Date) async -> [PulsRunde?] {
        let ausBand = await band.pulsRunden(training, beginn: beginn)
        switch UhrRechnung.herkunft(bandHatWerte: !ausBand.isEmpty, healthVerbunden: gesundheit.zustand == .verbunden) {
        case .band: return ausBand
        case .health:
            guard let f = UhrRechnung.rundenFenster(BandRechnung.rundenZeiten(training)) else { return [] }
            return UhrRechnung.pulsRunden(training, beginn: beginn, proben: await gesundheit.pulsProben(von: f.von, bis: f.bis))
        case nil: return []
        }
    }

    // MARK: Schlaf

    /// Schlaf kommt aus Apple Health, weil kein Band gekoppelt ist.
    public var schlafAusHealth: Bool { !band.gekoppelt }

    /// Nächte für Schlafseite und Erholung: vom Band, ohne Band aus Health (älteste zuerst).
    public var schlafTage: [BandTag] {
        UhrRechnung.schlafTage(band: band.tage, bandGekoppelt: band.gekoppelt, health: gesundheit.naechte)
    }

    /// Die jüngste Nacht mit Werten (wie `Band.letzteNacht`, aber auch ohne Band).
    public var letzteNacht: BandTag? {
        schlafTage.last { $0.schlafMin != nil || $0.hrvMs != nil }
    }

    /// Pulskurve einer Nacht (Schlüssel = Aufwachtag).
    public func nachtPulsKurve(_ datum: String) -> [NachtPulsPunkt]? {
        band.gekoppelt ? band.nachtPuls[datum] : gesundheit.nachtPuls[datum]
    }

    /// Schlafschuld der letzten 14 Nächte (Band oder Health).
    public func schlafschuld(jetzt: Date = Zeitgeber.jetzt) -> BandRechnung.Schlafschuld {
        BandRechnung.schlafschuld(tage: schlafTage, bedarfMin: einstellungen.schlafbedarfMinuten, jetzt: jetzt,
                                  kalender: band.kalender)
    }

    /// Gelernter Schlafbedarf (Band oder Health).
    public func gelernterBedarf(jetzt: Date = Zeitgeber.jetzt) -> BandRechnung.GelernterBedarf {
        BandRechnung.schlafbedarf(tage: schlafTage, jetzt: jetzt, kalender: band.kalender)
    }

    /// Übernimmt den gelernten Bedarf, wenn das Lernen an ist (mit Band macht das der Abgleich selbst).
    public func schlafbedarfNachfuehren(jetzt: Date = Zeitgeber.jetzt) {
        guard band.gekoppelt == false else { band.bedarfNachfuehren(jetzt: jetzt); return }
        guard einstellungen.schlafbedarfLernen, let m = gelernterBedarf(jetzt: jetzt).minuten,
              m != einstellungen.schlafbedarfMinuten else { return }
        einstellungen.schlafbedarfMinuten = m
    }

    // MARK: Geräte-Liste

    /// „Puls zuletzt 21:40 · Schlaf letzte Nacht · 2 Workouts diese Woche“ – was zuletzt aus Health ankam.
    public func uhrStatus(jetzt: Date = Zeitgeber.jetzt) -> String? {
        UhrRechnung.status(pulsZuletzt: gesundheit.pulsZuletzt, naechte: gesundheit.naechte, workouts: gesundheit.workouts,
                           jetzt: jetzt, kalender: gesundheit.kalender)
    }
}
