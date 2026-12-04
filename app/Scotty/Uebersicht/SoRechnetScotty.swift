import Foundation

/// „So rechnet Scotty“ für Schlaf, Energie, Puls, Körperwerte und Labor: je Seite eine knappe, sachliche Erklärung,
/// nur mit dem, was der Code wirklich rechnet. Zahlen kommen, wo es sie als Konstante gibt, direkt aus dem Kern.
/// Die Erklärung für Essen steht bei `EssenAnsicht.erklaerung`.
enum SoRechnetScotty {
    private static func zahl(_ d: Double) -> String { Zahlformat.fest(d, stellen: d.rounded() == d ? 0 : 1) }

    // MARK: Schlaf

    static var schlaf: [RechnungsAbschnitt] {
        [
            RechnungsAbschnitt(
                titel: "Schlafdauer und Erholung",
                text: "Dauer, Phasen, HRV, Nachtpuls, Atmung und Hauttemperatur misst das Band. Die Erholung (Stufe 1 bis 6) rechnet das Band selbst; Scotty übersetzt sie nur in Worte, ab Stufe 4 gilt sie als gut. Ohne Band nimmt Scotty den Schlaf aus Apple Health: Stücke mit weniger als 90 Minuten Abstand sind eine Nacht, sie zählt zum Tag des Aufwachens."),
            RechnungsAbschnitt(
                titel: "Schlafschuld",
                text: "Summe aus Bedarf minus Schlaf über die letzten \(BandRechnung.schuldTage) Tage. Es zählen nur Nächte mit Messung, lange Nächte bauen ab, unter null geht es nicht. Eine Zahl gibt es ab 3 Nächten. Unter 1 Stunde heißt „ausgeschlafen“, unter 5 „leicht im Minus“, unter 10 „deutlich im Minus“, darüber „stark im Minus“."),
            RechnungsAbschnitt(
                titel: "Gelernter Schlafbedarf",
                text: "Mittel der Schlafdauer deiner guten Nächte der letzten \(BandRechnung.bedarfTage) Tage (ab 3 Stunden Schlaf; gut heißt Erholung ab Stufe 4, ohne Stufe eine HRV mindestens auf deinem Median). Scotty lernt ab \(BandRechnung.bedarfMindestNaechte) Nächten, davon \(BandRechnung.bedarfMindestGute) gute, in Viertelstunden zwischen 6,5 und 9,5 Stunden. Bis dahin gelten 8 Stunden oder dein eigener Wert.",
                marke: "Faustwert"),
            RechnungsAbschnitt(
                titel: "Hauttemperatur",
                text: "Median der Messungen im Schlaf gegen deinen Normalwert, den Median der bis zu \(BandRechnung.hautNaechteMax) Nächte davor. Eine Abweichung zeigt Scotty ab \(BandRechnung.hautNaechteMin) früheren Nächten; auffällig ab ±\(Zahlformat.fest(NachtKarte.hautAuffaelligAb, stellen: 1)) °C."),
        ]
    }

    // MARK: Energie

    static var energie: [RechnungsAbschnitt] {
        let halb = zahl(EnergieRechnung.halbwertStunden)
        let auf = Int(EnergieRechnung.aufnahmeStunden * 60)
        return [
            RechnungsAbschnitt(
                titel: "Energiekurve",
                text: "Ein Modell, keine Messung. Grundform über deinen Wachtag: vom Aufwachen laut Band bis zu deiner gewohnten Schlafenszeit (Median der Einschlafzeiten der letzten 14 Nächte), mit Anlauf am Morgen, Vormittagshoch, Nachmittagstief, Abendhoch und Runterfahren. Die Gewichte sind Faustwerte.",
                marke: "Modell"),
            RechnungsAbschnitt(
                titel: "Schlafdruck",
                text: "Jede Stunde, die dir letzte Nacht zum Bedarf fehlt, drückt die Kurve um 5 Punkte, ältere Schlafschuld um 1,5 je Stunde. Morgens wirkt das zu gut der Hälfte, abends voll."),
            RechnungsAbschnitt(
                titel: "Koffein",
                text: "Jedes Getränk mit Koffein wird über \(auf) Minuten aufgenommen und hat eine Halbwertszeit von \(halb) Stunden. Zur Schlafenszeit gelten höchstens \(zahl(EnergieRechnung.schlafGrenzeMg)) mg als unkritisch; eine Tasse rechnet Scotty mit \(zahl(EnergieRechnung.tasseMg)) mg. Koffein hebt die Kurve um höchstens 14 Punkte (100 mg etwa 6)."),
            RechnungsAbschnitt(
                titel: "Deine Rückmeldungen",
                text: "„Müde“ und „viel Energie“ sind die einzigen echten Anhaltspunkte. Scotty vergleicht sie mit der Kurve (ab 20 Rückmeldungen unter Analysen); die Kurve selbst lernt daraus nichts."),
        ]
    }

    // MARK: Puls

    static var puls: [RechnungsAbschnitt] {
        [
            RechnungsAbschnitt(
                titel: "Puls jetzt",
                text: "Kommt live vom Band, solange Scotty offen ist; ein Wert gilt 8 Sekunden. Eingeordnet wird er gegen deinen Nachtpuls (ohne Nacht 58): bis 7 darüber „Ruhe“, bis 24 „entspannt“, bis 49 „in Bewegung“, bis 79 „angestrengt“, sonst „sehr hoch“.",
                marke: "Faustwert"),
            RechnungsAbschnitt(
                titel: "Tagesverlauf und Einheiten",
                text: "Den Tag liefert das Band beim Abgleich. Eine Einheit des Bandes teilt Scotty in Weg und Training: Training reicht vom ersten bis zum letzten Eintrag in Scotty, an den Rändern verlängert, solange du nicht gehst (höchstens 20 Minuten)."),
            RechnungsAbschnitt(
                titel: "Puls je Runde",
                text: "Je Satz sucht Scotty in der Sekundenkurve des Bandes den größten Anstieg rund um das Abhaken: Fuß ist der Startpuls, Gipfel die Spitze, die Pause reicht von der vorigen Spitze bis zum Start. Spätes Abhaken verfälscht das nicht."),
            RechnungsAbschnitt(
                titel: "Erholung",
                text: "Der Ring auf „Heute“ ist der Schlaf der letzten Nacht geteilt durch deinen Bedarf. Das Wort darunter ist die Erholungsstufe des Bandes; ohne Stufe heißt es „genug Schlaf“, wenn höchstens 15 Minuten fehlen."),
        ]
    }

    // MARK: Körperwerte

    static var koerperwerte: [RechnungsAbschnitt] {
        [
            RechnungsAbschnitt(
                titel: "Gewicht",
                text: "Je Tag eine Messung: von der Waage (bevorzugt eine mit Körperwerten), sonst aus einem Foto der Waage oder aus Apple Health. Die Linie ist der Schnitt der letzten 7 Tage, weil das Gewicht von Tag zu Tag um rund ein halbes Kilo schwankt."),
            RechnungsAbschnitt(
                titel: "Körperfett, Fett- und Muskelmasse",
                text: "Meldet die Waage selbst einen Fettwert, nimmt Scotty ihn. Sonst schätzt Scotty ihn aus den zehn Widerständen der Waage (Rumpf, Arme, Beine bei zwei Frequenzen), Größe und Gewicht mit der Formel des Waagenherstellers. Fettmasse ist Gewicht mal Körperfett, Muskelmasse der Skelettmuskel, wie die Waage ihn meldet.",
                marke: "geschätzt"),
            RechnungsAbschnitt(
                titel: "Wie genau",
                text: "Messungen über Widerstand hängen stark von Wasser, Essen und Tageszeit ab. Ein einzelner Wert sagt wenig, die Richtung über Wochen viel. Am besten morgens, barfuß, vor dem Frühstück."),
        ]
    }

    // MARK: Labor

    static var labor: [RechnungsAbschnitt] {
        [
            RechnungsAbschnitt(
                titel: "Erkennen",
                text: "Der Dokumentenscanner von iOS fotografiert den Befund, die Texterkennung liest ihn auf dem iPhone. Scotty sucht darin \(LaborKatalog.alle.count) bekannte Werte an ihrem Namen, nimmt die erste Zahl danach mit Einheit und Bereich. Du prüfst die Werte, bevor sie gespeichert werden. Gespeichert werden nur die Werte, nicht das Foto."),
            RechnungsAbschnitt(
                titel: "Bereiche",
                text: "Steht ein Bereich auf dem Befund, gilt der. Sonst nimmt Scotty einen gängigen Richtwert für Erwachsene, getrennt nach Geschlecht, wo das üblich ist, aber nur bei gleicher Einheit. Ohne passenden Bereich ordnet Scotty den Wert nicht ein.",
                marke: "Richtwert"),
            RechnungsAbschnitt(
                titel: "Keine Diagnose",
                text: "Scotty zeigt nur, ob ein Wert unter, im oder über dem Bereich liegt. Bereiche unterscheiden sich je nach Labor, und ein einzelner Wert außerhalb ist noch kein Befund. Was ein Wert für dich bedeutet, klärt deine Ärztin oder dein Arzt."),
        ]
    }
}
