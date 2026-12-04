import Charts
import SwiftUI

/// Bereich „Verlauf“: oben angeheftet der Zeitraum, dann „Schnitt im Zeitraum“ (eine Zeile je Größe) und
/// darunter die Diagramme in den Gruppen Körper, Essen und Bewegung.
struct VerlaufAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @Environment(UebersichtZustand.self) private var zustand
    /// Welche Gruppen die Seite zeigt. In den Bereichen „Körper“ und „Essen“ steht jeweils nur der eigene Teil.
    enum Teil { case alles, koerper, essen }
    var teil: Teil = .alles
    /// Eingebettet in einen Bereich: Titel und Leiste setzt der Bereich selbst.
    var eingebettet = false

    var body: some View {
        if eingebettet {
            inhalt
        } else {
            inhalt
                .navigationTitle("Verlauf")
                .uebersichtLeiste()
        }
    }

    private var inhalt: some View {
        let daten = self.daten
        return ScrollView {
            // Der Zeitraum-Schalter ist ein angehefteter Abschnittskopf: Er bleibt beim Scrollen stehen und lässt
            // den großen Titel in Ruhe (ein safeAreaInset oben verdrängt ihn unter iOS 26).
            LazyVStack(alignment: .leading, spacing: 24, pinnedViews: [.sectionHeaders]) {
                if daten.hatInhalt {
                    Section {
                        // Die Schnitte stehen in beiden Teil-Verläufen, damit beim Aufteilen nichts verloren geht.
                        schnittKarte(daten)
                            .padding(.horizontal, 16)
                        if teil != .essen {
                            koerper(daten)
                                .padding(.horizontal, 16)
                        }
                        if teil != .koerper {
                            essen(daten)
                                .padding(.horizontal, 16)
                        }
                        if teil != .essen {
                            bewegung(daten)
                                .padding(.horizontal, 16)
                        }
                        DemoUntenMarke()
                    } header: {
                        ZeitraumSchalter()
                    }
                } else {
                    LeerHinweis(
                        symbol: "chart.xyaxis.line",
                        titel: "Noch kein Verlauf",
                        text: "Sobald Scotty deine ersten Fotos ausgewertet hat, siehst du hier Gewicht, Kalorien und Eiweiß über die Wochen.",
                        knopf: ("Foto aufnehmen", "camera.fill", { withAnimation(.snappy) { navigation.anfordern(.kamera) } }))
                        .karte()
                        .padding(.horizontal, 16)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .demoAnker()
        .background(Color(.systemGroupedBackground))
        .refreshable { await kern.aktivGeworden() }
    }

    /// Alles, was die Seite zeigt, einmal je Aufbau gerechnet (Rechnung: `VerlaufRechnung.daten`).
    private var daten: VerlaufDaten {
        let gelesen = kern.standLeser.stand
        return VerlaufRechnung.daten(
            zeitraum: zustand.zeitraum,
            stand: gelesen,
            schritteTage: GesundheitsRechnung.schritteJeTag(stand: gelesen, gesundheit: kern.gesundheit.tage),
            bandTage: kern.band.gekoppelt ? kern.band.tage : [],
            messungen: kern.gewichtVerlauf,
            koerper: kern.waage.koerperTage(),
            ziele: kern.tagesZiele,
            bedarfMin: kern.einstellungen.schlafbedarfMinuten)
    }

    // MARK: Schnitt im Zeitraum

    @ViewBuilder
    private func schnittKarte(_ d: VerlaufDaten) -> some View {
        let zeilen = VerlaufRechnung.zeilen(d)
        if !zeilen.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                AbschnittsKopf("Schnitt im Zeitraum", zusatz: d.zeitraum.titel)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(zeilen) { z in
                        SchnittZeilenAnsicht(zeile: z)
                        Divider()
                    }
                    Text("Kalorien, Eiweiß und Schritte: Schnitt pro Tag, ohne heute.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .kartenInhalt()
            }
        }
    }

    // MARK: Gruppen

    private func koerper(_ d: VerlaufDaten) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            AbschnittsKopf("Körper")
            GewichtKarte(messungen: d.messungen, zeitraum: d.zeitraum)
            if !d.koerper.isEmpty {
                KoerperwerteKarte(tage: d.koerper, zeitraum: d.zeitraum)
            }
            RechnungsZeile(abschnitte: SoRechnetScotty.koerperwerte)
            if !d.naechte.isEmpty {
                schlafKarte(d)
            }
            if !d.hrv.isEmpty || !d.nachtpuls.isEmpty {
                ErholungKarte(hrv: d.hrv, nachtpuls: d.nachtpuls, zeitraum: d.zeitraum)
            }
        }
    }

    private func schlafKarte(_ d: VerlaufDaten) -> some View {
        let schnitt = UebersichtRechnung.schnitt(d.naechte)
        let schnittText = schnitt.map { UebersichtRechnung.dauerText(minuten: $0) }
        let bedarfText = UebersichtRechnung.dauerText(minuten: Double(d.bedarfMin))
        let anzahl = d.naechte.count
        return BalkenKarte(
            titel: "Schlaf je Nacht",
            punkte: d.naechte.map { UebersichtRechnung.Punkt(tag: $0.tag, wert: $0.wert / 60) },
            zeitraum: d.zeitraum,
            schnitt: schnittText,
            einheit: "",
            schnittZeile: anzahl == 1 ? "Eine Nacht im Zeitraum" : "Schnitt aus \(anzahl) Nächten",
            ziel: Double(d.bedarfMin) / 60,
            zielText: bedarfText,
            zielName: "Bedarf",
            heuteBlass: false,
            achse: { "\(Zahlformat.zahl($0, stellen: 1)) h" },
            fuss: VerlaufRechnung.schlafFuss(ersteNacht: d.ersteNacht, zeitraum: d.zeitraum),
            ansage: "Schnitt \(schnittText ?? "unbekannt"), Bedarf \(bedarfText)")
    }

    private func essen(_ d: VerlaufDaten) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            AbschnittsKopf("Essen")
            if d.kcal.isEmpty && d.eiweiss.isEmpty {
                KartenHinweis(symbol: "chart.bar", text: "In diesem Zeitraum gibt es noch keine ausgewerteten Tage.")
                    .kartenInhalt()
            } else {
                if !d.kcal.isEmpty {
                    tagesKarte(titel: "Kalorien je Tag", einheit: "kcal", punkte: d.kcal, ziel: d.kcalZiel, zeitraum: d.zeitraum)
                }
                if !d.eiweiss.isEmpty {
                    tagesKarte(titel: "Eiweiß je Tag", einheit: "g", punkte: d.eiweiss, ziel: d.eiweissZiel, zeitraum: d.zeitraum)
                }
            }
        }
    }

    @ViewBuilder
    private func bewegung(_ d: VerlaufDaten) -> some View {
        if d.hatSchritte {
            VStack(alignment: .leading, spacing: 12) {
                AbschnittsKopf("Bewegung")
                if d.schritte.isEmpty {
                    KartenHinweis(symbol: "figure.walk", text: "In diesem Zeitraum sind noch keine Schritte gezählt.")
                        .kartenInhalt()
                } else {
                    tagesKarte(titel: "Schritte je Tag", einheit: "Schritte", punkte: d.schritte, ziel: d.schritteZiel,
                               zeitraum: d.zeitraum)
                }
            }
        }
    }

    /// Balken je Tag mit Ziellinie; der laufende Tag ist blass und zählt nicht in den Schnitt.
    private func tagesKarte(titel: String, einheit: String, punkte: [UebersichtRechnung.Punkt], ziel: Double?,
                            zeitraum: UebersichtRechnung.Zeitraum) -> some View {
        let schnitt = UebersichtRechnung.schnitt(punkte, ohne: Calendar.current.startOfDay(for: Zeitgeber.jetzt))
        let schnittText = schnitt.map { Zahlformat.zahl($0) }
        let zielText = ziel.map { "\(Zahlformat.zahl($0)) \(einheit)" }
        return BalkenKarte(
            titel: titel,
            punkte: punkte,
            zeitraum: zeitraum,
            schnitt: schnittText,
            einheit: einheit,
            schnittZeile: "Schnitt pro Tag, ohne heute",
            ziel: ziel,
            zielText: zielText,
            zielName: "Ziel",
            heuteBlass: true,
            achse: { Zahlformat.zahl($0) },
            fuss: nil,
            ansage: "Schnitt \(schnittText ?? "noch offen") \(einheit), Ziel \(zielText ?? "nicht festgelegt")")
    }
}

// MARK: - Zeitraum

/// Angehefteter Schalter „2 Wochen / 3 Monate“ in der Farbe der Seite.
private struct ZeitraumSchalter: View {
    @Environment(UebersichtZustand.self) private var zustand

    var body: some View {
        @Bindable var zustand = zustand
        Picker("Zeitraum", selection: $zustand.zeitraum.animation(.snappy)) {
            ForEach(UebersichtRechnung.Zeitraum.allCases) { z in
                Text(z.titel).tag(z)
            }
        }
        .pickerStyle(.segmented)
        .controlSize(.large)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color(.systemGroupedBackground))
    }
}

// MARK: - Schnitt-Zeile (Rechnung: `VerlaufRechnung` im Kern)

private struct SchnittZeilenAnsicht: View {
    let zeile: SchnittZeile

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(zeile.name)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 76, alignment: .leading)
            Text(zeile.wert)
                .font(.system(.headline, design: .rounded))
                .monospacedDigit()
            Spacer(minLength: 8)
            Text(zeile.rechts)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(zeile.name)
        .accessibilityValue("\(zeile.wert), \(zeile.rechts)")
    }
}

/// Titel innerhalb einer Diagrammkarte (die Gruppe darüber trägt den Abschnittskopf).
private struct KartenTitel: View {
    let titel: String

    init(_ titel: String) { self.titel = titel }

    var body: some View {
        Text(titel)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Gewicht

private struct GewichtKarte: View {
    @State private var auswahl: Date?
    let messungen: [Gewichtsmessung]
    let zeitraum: UebersichtRechnung.Zeitraum

    var body: some View {
        let alle = UebersichtRechnung.gewichtsPunkte(messungen)
        let ab = UebersichtRechnung.beginn(zeitraum)
        let mittel = UebersichtRechnung.gleitendesMittel(alle).filter { $0.tag >= ab }
        let punkte = alle.filter { $0.tag >= ab }
        VStack(alignment: .leading, spacing: 14) {
            KartenTitel("Gewicht")
            if let letzte = alle.last {
                kopf(letzte: letzte, punkte: punkte)
            }
            if punkte.isEmpty {
                KartenHinweis(symbol: "scalemass",
                              text: alle.isEmpty
                                ? "Noch keine Messung. Fotografiere morgens die Anzeige der Waage."
                                : "In diesem Zeitraum gibt es keine Messung. Fotografiere morgens die Anzeige der Waage.")
            } else {
                diagramm(punkte: punkte, mittel: mittel)
                legende
            }
        }
        .kartenInhalt()
    }

    private func kopf(letzte: UebersichtRechnung.Punkt, punkte: [UebersichtRechnung.Punkt]) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Zahlformat.fest(letzte.wert))
                        .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                    Text("kg")
                        .font(.headline)
                }
                Text("Zuletzt gewogen: \(Formate.tagKurz(letzte.tag))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let erste = punkte.first, punkte.count > 1 {
                let diff = letzte.wert - erste.wert
                VStack(alignment: .trailing, spacing: 2) {
                    Text((diff > 0 ? "+" : diff < 0 ? "−" : "±") + "\(Zahlformat.fest(abs(diff))) kg")
                        .font(.headline)
                        .monospacedDigit()
                    Text("seit \(Formate.tagMonat(erste.tag))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func diagramm(punkte: [UebersichtRechnung.Punkt], mittel: [UebersichtRechnung.Punkt]) -> some View {
        let werte = punkte.map(\.wert) + mittel.map(\.wert)
        let unten = ((werte.min() ?? 0) - 0.5).rounded(.down)
        let oben = ((werte.max() ?? 1) + 0.5).rounded(.up)
        return Chart {
            ForEach(punkte) { p in
                PointMark(x: .value("Tag", p.tag, unit: .day), y: .value("Gewicht", p.wert))
                    .symbolSize(zeitraum == .zweiWochen ? 40 : 18)
                    .foregroundStyle(Color(.systemGray2))
            }
            ForEach(mittel) { p in
                LineMark(x: .value("Tag", p.tag, unit: .day), y: .value("7-Tage-Mittel", p.wert))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .foregroundStyle(Color.accentColor)
            }
            if let p = DiagrammAuswahl.naechster(punkte, zu: auswahl, mitte: 43_200, zeit: { $0.tag }) {
                AuswahlMarke(x: p.tag, einheit: .day, titel: Formate.tagMonat(p.tag),
                             wert: "\(Zahlformat.zahl(p.wert, stellen: 1)) kg")
            }
        }
        .chartXSelection(value: $auswahl)
        .chartYScale(domain: unten...oben)
        .chartXScale(domain: UebersichtRechnung.beginn(zeitraum)...Calendar.current.startOfDay(for: Zeitgeber.jetzt).addingTimeInterval(86_400))
        .chartXAxis { datumsAchse(zeitraum) }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(Zahlformat.zahl(d, stellen: 1)) } }
            }
        }
        .frame(height: 200)
        .accessibilityLabel("Gewichtsverlauf")
        .accessibilityValue("\(punkte.count) Messungen, zuletzt \(Zahlformat.zahl(punkte.last?.wert ?? 0, stellen: 1)) Kilogramm")
    }

    private var legende: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                Circle().fill(Color(.systemGray2)).frame(width: 8, height: 8)
                Text("Messung")
            }
            HStack(spacing: 6) {
                Capsule().fill(Color.accentColor).frame(width: 16, height: 3)
                Text("Mittel der letzten 7 Tage")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }
}

// MARK: - Körperwerte der Waage

/// Muskelmasse, Fettmasse und Körperfett untereinander, je eine kleine Linie mit dem Wert an jedem Punkt
/// (Vorbild: der Reiter „Verlauf“ der InBody-App). Bei drei Monaten ohne Zahlen an den Punkten, dafür antippbar.
private struct KoerperwerteKarte: View {
    @State private var auswahl: [String: Date] = [:]
    let tage: [KoerperTag]
    let zeitraum: UebersichtRechnung.Zeitraum

    private struct Reihe: Identifiable {
        var name: String
        var einheit: String
        var punkte: [UebersichtRechnung.Punkt]
        var id: String { name }
    }

    var body: some View {
        let ab = UebersichtRechnung.beginn(zeitraum)
        let reihen = [
            Reihe(name: "Muskelmasse", einheit: "kg", punkte: VerlaufRechnung.koerperPunkte(tage, \.muskelKg)),
            Reihe(name: "Fettmasse", einheit: "kg", punkte: VerlaufRechnung.koerperPunkte(tage, \.fettKg)),
            Reihe(name: "Körperfett", einheit: "%", punkte: VerlaufRechnung.koerperPunkte(tage, \.fettProzent)),
        ].filter { !$0.punkte.isEmpty }
        VStack(alignment: .leading, spacing: 14) {
            KartenTitel("Muskeln und Fett")
            if reihen.allSatisfy({ r in !r.punkte.contains { $0.tag >= ab } }) {
                KartenHinweis(symbol: "figure.stand",
                              text: "In diesem Zeitraum gibt es keine Messung mit Körperwerten. Bleib auf der Waage stehen und halte die Griffe, bis sie fertig ist.")
            } else {
                ForEach(Array(reihen.enumerated()), id: \.element.id) { i, r in
                    if i > 0 { Divider() }
                    teil(r, letzte: r.punkte[r.punkte.count - 1], imZeitraum: r.punkte.filter { $0.tag >= ab })
                }
                Text("Geschätzt, von der Waage. Es zählt die Richtung über Wochen.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .kartenInhalt()
    }

    private func teil(_ r: Reihe, letzte: UebersichtRechnung.Punkt, imZeitraum punkte: [UebersichtRechnung.Punkt]) -> some View {
        let unterschied: String? = punkte.count > 1
            ? "\(VerlaufRechnung.mitVorzeichen(letzte.wert - punkte[0].wert, einheit: r.einheit == "%" ? "Punkte" : r.einheit)) seit \(Formate.tagMonat(punkte[0].tag))"
            : nil
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(r.name)
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 8)
                if let unterschied {
                    Text(unterschied)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(Zahlformat.fest(letzte.wert))
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                    Text(r.einheit)
                        .font(.subheadline)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .accessibilityElement(children: .combine)
            if !punkte.isEmpty {
                linie(r, punkte)
                    .accessibilityLabel(r.name)
                    .accessibilityValue("\(punkte.count) Messungen, zuletzt \(Zahlformat.fest(letzte.wert)) \(r.einheit)" + (unterschied.map { ", \($0)" } ?? ""))
            }
        }
    }

    private func linie(_ r: Reihe, _ punkte: [UebersichtRechnung.Punkt]) -> some View {
        let werte = punkte.map(\.wert)
        let lo = werte.min() ?? 0, hi = werte.max() ?? 1
        // Mindestens ein Kilogramm bzw. ein Prozentpunkt Spanne, damit kleine Schwankungen nicht wie Sprünge aussehen;
        // oben Platz für die Zahlen an den Punkten.
        let spanne = max(hi - lo, 1)
        let mitte = (lo + hi) / 2
        let beschriftet = zeitraum == .zweiWochen
        let heute = Calendar.current.startOfDay(for: Zeitgeber.jetzt)
        let gewaehlt = Binding<Date?>(get: { auswahl[r.name] }, set: { auswahl[r.name] = $0 })
        return Chart {
            ForEach(punkte) { p in
                LineMark(x: .value("Tag", p.tag, unit: .day), y: .value(r.name, p.wert))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    .foregroundStyle(Color.accentColor)
            }
            // Bei täglichem Wiegen stoßen die Zahlen aneinander: dann nur jeder zweite Punkt, vom letzten aus gezählt.
            ForEach(Array(punkte.enumerated()), id: \.element.id) { i, p in
                let letzter = i == punkte.count - 1
                if beschriftet, punkte.count <= 8 || (punkte.count - 1 - i) % 2 == 0 {
                    PointMark(x: .value("Tag", p.tag, unit: .day), y: .value(r.name, p.wert))
                        .symbolSize(letzter ? 56 : 30)
                        .foregroundStyle(Color.accentColor)
                        .annotation(position: .top, spacing: 3) {
                            Text(Zahlformat.fest(p.wert))
                                .font(.system(size: 10, weight: letzter ? .semibold : .regular, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(letzter ? Color.primary : Color.secondary)
                                .fixedSize()
                        }
                } else {
                    PointMark(x: .value("Tag", p.tag, unit: .day), y: .value(r.name, p.wert))
                        .symbolSize(letzter ? 40 : 12)
                        .foregroundStyle(Color.accentColor)
                }
            }
            if !beschriftet, let p = DiagrammAuswahl.naechster(punkte, zu: gewaehlt.wrappedValue, mitte: 43_200, zeit: { $0.tag }) {
                AuswahlMarke(x: p.tag, einheit: .day, titel: Formate.tagMonat(p.tag), wert: "\(Zahlformat.fest(p.wert)) \(r.einheit)")
            }
        }
        .chartXSelection(value: gewaehlt)
        .chartYScale(domain: (mitte - spanne * 0.75)...(mitte + spanne * (beschriftet ? 1.05 : 0.75)))
        .chartXScale(domain: UebersichtRechnung.beginn(zeitraum)...heute.addingTimeInterval(86_400))
        .chartXAxis { datumsAchse(zeitraum) }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(Zahlformat.zahl(d, stellen: 1)) } }
            }
        }
        .frame(height: 110)
    }
}

// MARK: - Balken je Tag

/// Balken je Tag (oder je Nacht) mit gestrichelter Linie für Ziel bzw. Bedarf. Wird nur mit Werten gezeigt.
private struct BalkenKarte: View {
    @State private var auswahl: Date?
    let titel: String
    let punkte: [UebersichtRechnung.Punkt]
    let zeitraum: UebersichtRechnung.Zeitraum
    /// Kopfzahl; `nil`, solange es noch keinen abgeschlossenen Tag gibt.
    let schnitt: String?
    let einheit: String
    let schnittZeile: String
    let ziel: Double?
    let zielText: String?
    let zielName: String
    /// Der laufende Tag wird blass gezeichnet (er zählt nicht in den Schnitt).
    let heuteBlass: Bool
    let achse: (Double) -> String
    let fuss: String?
    let ansage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            KartenTitel(titel)
            kopf
            diagramm
            legende
            if let fuss {
                Text(fuss)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .kartenInhalt()
    }

    private var kopf: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                if let schnitt {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(schnitt)
                            .font(.system(.title, design: .rounded).weight(.semibold))
                            .monospacedDigit()
                        if !einheit.isEmpty {
                            Text(einheit)
                                .font(.headline)
                        }
                    }
                    Text(schnittZeile)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Den Schnitt gibt es, sobald ein Tag abgeschlossen ist.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if let zielText {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(zielText)
                        .font(.headline)
                        .monospacedDigit()
                    Text(zielName)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var diagramm: some View {
        let heute = Calendar.current.startOfDay(for: Zeitgeber.jetzt)
        let ecke: CGFloat = zeitraum == .zweiWochen ? 4 : 1
        return Chart {
            ForEach(punkte) { p in
                BarMark(x: .value("Tag", p.tag, unit: .day), y: .value(titel, p.wert))
                    .foregroundStyle(Color.accentColor.opacity(deckkraft(p.tag, heute: heute)))
                    .clipShape(RoundedRectangle(cornerRadius: ecke, style: .continuous))
            }
            if let ziel {
                RuleMark(y: .value(zielName, ziel))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(Color.primary.opacity(0.6))
            }
            if let p = DiagrammAuswahl.naechster(punkte, zu: auswahl, mitte: 43_200, zeit: { $0.tag }) {
                AuswahlMarke(x: p.tag, einheit: .day, titel: Formate.tagMonat(p.tag), wert: "\(achse(p.wert)) \(einheit)")
            }
        }
        .chartXSelection(value: $auswahl)
        .chartXScale(domain: UebersichtRechnung.beginn(zeitraum)...heute.addingTimeInterval(86_400))
        .chartXAxis { datumsAchse(zeitraum) }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(achse(d)) } }
            }
        }
        .frame(height: 180)
        .accessibilityLabel(titel)
        .accessibilityValue(ansage)
    }

    private func deckkraft(_ tag: Date, heute: Date) -> Double {
        heuteBlass && Calendar.current.isDate(tag, inSameDayAs: heute) ? 0.4 : 1
    }

    private var legende: some View {
        HStack(spacing: 16) {
            if ziel != nil {
                HStack(spacing: 6) {
                    Capsule()
                        .stroke(Color.primary.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                        .frame(width: 16, height: 1.5)
                    Text(zielName)
                }
            }
            if heuteBlass {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(Color.accentColor.opacity(0.4)).frame(width: 10, height: 10)
                    Text("Heute (läuft noch)")
                }
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }
}

// MARK: - HRV und Nachtpuls

/// Zwei kleine Linien untereinander: HRV und Puls im Schlaf, je Nacht vom Band.
private struct ErholungKarte: View {
    @State private var hrvAuswahl: Date?
    @State private var pulsAuswahl: Date?
    let hrv: [UebersichtRechnung.Punkt]
    let nachtpuls: [UebersichtRechnung.Punkt]
    let zeitraum: UebersichtRechnung.Zeitraum

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            KartenTitel("HRV und Nachtpuls")
            if !hrv.isEmpty {
                teil(name: "HRV", einheit: "ms",
                     erklaerung: "Herzfrequenzvariabilität in der Nacht, in Millisekunden. Höher heißt meist: besser erholt.",
                     punkte: hrv, farbe: Color.accentColor)
            }
            if !hrv.isEmpty && !nachtpuls.isEmpty {
                Divider()
            }
            if !nachtpuls.isEmpty {
                teil(name: "Nachtpuls", einheit: "Schläge pro Minute",
                     erklaerung: "Mittlerer Puls im Schlaf. Niedriger heißt meist: besser erholt.",
                     punkte: nachtpuls, farbe: Color(.systemGray))
            }
        }
        .kartenInhalt()
    }

    private func teil(name: String, einheit: String, erklaerung: String, punkte: [UebersichtRechnung.Punkt],
                      farbe: Color) -> some View {
        let schnitt = UebersichtRechnung.schnitt(punkte) ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Capsule().fill(farbe).frame(width: 16, height: 3)
                    .accessibilityHidden(true)
                Text(name)
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 8)
                Text("Schnitt \(Zahlformat.zahl(schnitt)) \(einheit)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            linie(punkte, name: name, farbe: farbe, kurz: name == "HRV" ? "ms" : "bpm",
                  auswahl: name == "HRV" ? $hrvAuswahl : $pulsAuswahl)
                .accessibilityLabel(name)
                .accessibilityValue("\(punkte.count) Nächte, Schnitt \(Zahlformat.zahl(schnitt)) \(einheit)")
            Text(erklaerung)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func linie(_ punkte: [UebersichtRechnung.Punkt], name: String, farbe: Color, kurz: String,
                       auswahl: Binding<Date?>) -> some View {
        let werte = punkte.map(\.wert)
        let unten = max(0, ((werte.min() ?? 0) - 3).rounded(.down))
        let oben = ((werte.max() ?? 1) + 3).rounded(.up)
        let heute = Calendar.current.startOfDay(for: Zeitgeber.jetzt)
        return Chart {
            ForEach(punkte) { p in
                LineMark(x: .value("Tag", p.tag, unit: .day), y: .value(name, p.wert))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    .foregroundStyle(farbe)
            }
            ForEach(punkte) { p in
                PointMark(x: .value("Tag", p.tag, unit: .day), y: .value(name, p.wert))
                    .symbolSize(zeitraum == .zweiWochen ? 30 : 12)
                    .foregroundStyle(farbe)
            }
            if let p = DiagrammAuswahl.naechster(punkte, zu: auswahl.wrappedValue, mitte: 43_200, zeit: { $0.tag }) {
                AuswahlMarke(x: p.tag, einheit: .day, titel: Formate.tagMonat(p.tag), wert: "\(Zahlformat.zahl(p.wert)) \(kurz)")
            }
        }
        .chartXSelection(value: auswahl)
        .chartYScale(domain: unten...oben)
        .chartXScale(domain: UebersichtRechnung.beginn(zeitraum)...heute.addingTimeInterval(86_400))
        .chartXAxis { datumsAchse(zeitraum) }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(Zahlformat.zahl(d)) } }
            }
        }
        .frame(height: 110)
    }
}

/// Datumsachse: bei 2 Wochen alle drei Tage mit Datum, bei 3 Monaten monatlich.
@AxisContentBuilder
func datumsAchse(_ zeitraum: UebersichtRechnung.Zeitraum) -> some AxisContent {
    if zeitraum == .zweiWochen {
        AxisMarks(values: .stride(by: .day, count: 3)) { v in
            AxisGridLine()
            AxisValueLabel(centered: true) {
                if let d = v.as(Date.self) {
                    Text(d.formatted(.dateTime.day().month(.defaultDigits).locale(Locale(identifier: "de_DE"))))
                }
            }
        }
    } else {
        AxisMarks(values: .stride(by: .month)) { v in
            AxisGridLine()
            AxisValueLabel {
                if let d = v.as(Date.self) {
                    Text(d.formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: "de_DE"))))
                }
            }
        }
    }
}
