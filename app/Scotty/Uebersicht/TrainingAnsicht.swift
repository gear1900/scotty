import Charts
import SwiftUI

/// Bereich „Training“: heutiger Plan mit erledigt/offen, letzte Einheiten (Rückblick), alle Übungen (→ Entwicklung).
struct TrainingAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @Environment(\.dynamicTypeSize) private var schrift
    /// „Letzte Einheiten“ zeigt zuerst drei Zeilen; aufgeklappt alle.
    @State private var alleEinheiten = false

    private var stand: Stand? { kern.standLeser.stand }

    var body: some View {
        List {
            TagesVorschlagAbschnitt()
            if let stand {
                planAbschnitt(stand)
                einheitenAbschnitt(stand)
                MuskelAbschnitt()
                uebungenAbschnitt(stand)
                DemoUntenAbschnitt()
            } else {
                Section {
                    LeerHinweis(
                        symbol: "dumbbell",
                        titel: "Noch keine Trainingsdaten",
                        text: "Fotografiere im Studio das Gerät und trag danach die Sätze ein. Nach der Auswertung siehst du hier deinen Plan und den Verlauf jeder Übung.",
                        knopf: ("Foto aufnehmen", "camera.fill", { withAnimation(.snappy) { navigation.anfordern(.kamera) } }))
                }
                .listRowInsets(EdgeInsets())
            }
        }
        .listStyle(.insetGrouped)
        .demoAnker()
        .navigationTitle("Training")
        .refreshable { await kern.aktivGeworden() }
        .uebersichtLeiste()
    }

    // MARK: Plan

    /// Sobald heute trainiert wurde, steht hier das echte Training statt des Plans.
    @ViewBuilder
    private func gemachtAbschnitt(_ t: UebersichtRechnung.TagesTraining) -> some View {
        Section {
            HStack(alignment: .firstTextBaseline) {
                Text(t.titel).font(.title2.weight(.semibold))
                Spacer(minLength: 8)
                Text(t.kurztext).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
            // Supersätze und Verbundsätze stehen als ein Block: beide Namen, ein Etikett, die Runden nebeneinander.
            ForEach(Tagebuch.bloecke(t.alsEinheit, kalender: .current)) { b in
                if let art = b.verbund {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title2)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(b.titel).font(.body.weight(.medium))
                                VerbundEtikett(art: art)
                            }
                        }
                        VerbundRunden(block: b).padding(.leading, 40)
                    }
                    .padding(.vertical, 4)
                } else if let u = b.uebungen.first {
                    NavigationLink(value: UebersichtZustand.Ziel.uebung(u.uebung)) {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title2)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(u.uebung).font(.body.weight(.medium))
                                Text(u.saetze.isEmpty ? (u.dauerMin.map { "\($0) min" } ?? "ohne Sätze") : Formate.saetze(u.saetze))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        } header: {
            Text(t.laeuft ? "Training läuft" : "Heute trainiert")
        }
        if !t.offen.isEmpty {
            Section {
                ForEach(t.offen, id: \.uebung) { u in
                    NavigationLink(value: UebersichtZustand.Ziel.uebung(u.uebung)) {
                        PlanZeile(status: .init(uebung: u, erledigt: nil))
                    }
                }
            } header: {
                Text("Noch im Vorschlag")
            } footer: {
                Text("Nur ein Vorschlag. Er verschwindet 30 Minuten nach deinem letzten Satz.")
            }
        }
    }

    @ViewBuilder
    private func planAbschnitt(_ stand: Stand) -> some View {
        let echt = UebersichtRechnung.tagesTraining(plan: stand.heuteIstAktuell() ? stand.training.planHeute : nil,
                                                    eintraege: kern.speicher.eintraege, einheiten: stand.training.einheiten,
                                                    name: kern.training.echterName)
        if !echt.gemacht.isEmpty {
            gemachtAbschnitt(echt)
        } else if let plan = stand.training.planHeute, stand.heuteIstAktuell() {
            let status = UebersichtRechnung.planStatus(plan, eintraege: kern.speicher.eintraege)
            let erledigt = status.filter { $0.erledigt != nil }.count
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(plan.titel.isEmpty ? "Training" : plan.titel)
                            .font(.title2.weight(.semibold))
                        Spacer(minLength: 8)
                        Text("\(erledigt) von \(status.count) erledigt")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    ZielBalken(anteil: status.isEmpty ? 0 : Double(erledigt) / Double(status.count), hoehe: 6)
                        .padding(.vertical, 4)
                    if let hinweis = plan.hinweis, !hinweis.isEmpty {
                        Text(hinweis)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)

                ForEach(status) { s in
                    NavigationLink(value: UebersichtZustand.Ziel.uebung(s.uebung.uebung)) {
                        PlanZeile(status: s)
                    }
                }
            } header: {
                Text("Heute geplant")
            } footer: {
                Text(erledigt == status.count
                     ? "Alles erledigt. Gute Arbeit."
                     : "Erledigt ist eine Übung, sobald du zu einem Foto von heute Sätze eingetragen hast.")
            }
        } else {
            Section("Heute") {
                HStack(alignment: .top, spacing: 12) {
                    // Große Schrift: Symbol weg, es würde über dem Text liegen.
                    if !schrift.isAccessibilitySize {
                        Image(systemName: "bed.double")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .frame(width: 28)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Heute ist kein Training geplant")
                            .font(.headline)
                        Text(naechstesTrainingText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var naechstesTrainingText: String {
        let e = kern.einstellungen
        guard let d = UebersichtRechnung.naechstesTraining(tage: e.trainingstage, beginnMinuten: e.trainingsbeginnMinuten) else {
            return "Noch keine Trainingstage festgelegt. Du wählst sie unter Ich › Training."
        }
        let tag = Calendar.current.istHeute(d) ? "heute"
            : Calendar.current.istMorgen(d) ? "morgen"
            : d.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "de_DE")))
        return "Nächstes Training: \(tag) um \(Formate.uhrzeit(d)) Uhr."
    }

    // MARK: Übungen

    @ViewBuilder
    private func uebungenAbschnitt(_ stand: Stand) -> some View {
        Section {
            if stand.training.uebungen.isEmpty {
                Text("Noch keine Übung ausgewertet. Trag nach dem Training die Sätze zum Foto vom Gerät ein.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            }
            ForEach(sortierteUebungen(stand)) { u in
                NavigationLink(value: UebersichtZustand.Ziel.uebung(u.uebung)) {
                    UebungsZeile(uebung: u)
                }
            }
        } header: {
            Text("Übungen")
        }
    }

    private func sortierteUebungen(_ stand: Stand) -> [UebungsStand] {
        stand.training.uebungen.sorted {
            let a = $0.verlauf.last?.datum ?? $0.letzte?.datum ?? ""
            let b = $1.verlauf.last?.datum ?? $1.letzte?.datum ?? ""
            return a == b ? $0.uebung.localizedCompare($1.uebung) == .orderedAscending : a > b
        }
    }

    // MARK: Einheiten

    @ViewBuilder
    private func einheitenAbschnitt(_ stand: Stand) -> some View {
        let einheiten = stand.training.einheiten.sorted { $0.datum > $1.datum }
        if !einheiten.isEmpty {
            Section("Trainingstagebuch") {
                TagebuchKalender(einheiten: einheiten)
            }
            Section("Letzte Einheiten") {
                ForEach(alleEinheiten ? einheiten : Array(einheiten.prefix(3))) { e in
                    NavigationLink(value: UebersichtZustand.Ziel.einheit(e.id)) {
                        einheitZeile(e)
                    }
                }
                if einheiten.count > 3 {
                    Button {
                        withAnimation(.snappy) { alleEinheiten.toggle() }
                    } label: {
                        Text(alleEinheiten ? "Nur die letzten drei zeigen" : "Alle \(einheiten.count) Einheiten zeigen")
                    }
                }
            }
        }
    }

    private func einheitZeile(_ e: Einheit) -> some View {
        let saetze = e.uebungen.reduce(0) { $0 + $1.saetze.count }
        let dauer = e.uebungen.compactMap(\.dauerMin).reduce(0, +)
        // Nur Workouts einer Uhr aus Apple Health: Dauer und Quelle statt „0 Sätze“.
        let quellen = Set(e.uebungen.compactMap(\.quelle))
        let teile: [String?] = saetze == 0 && dauer > 0
            ? [e.tag.map(Formate.tagKurz), "\(dauer) min", quellen.count == 1 ? quellen.first.map { "von \($0)" } : nil]
            : [e.tag.map(Formate.tagKurz),
               "\(e.uebungen.count) \(e.uebungen.count == 1 ? "Übung" : "Übungen")",
               "\(saetze) \(saetze == 1 ? "Satz" : "Sätze")"]
        return VStack(alignment: .leading, spacing: 2) {
            Text(e.titel?.isEmpty == false ? e.titel! : "Training")
                .font(.body.weight(.medium))
            Text(teile.compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

/// Zeile einer Plan-Übung: Haken/Kreis, Name, Vorgabe bzw. eingetragene Sätze.
private struct PlanZeile: View {
    let status: UebersichtRechnung.PlanStatus

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: status.erledigt != nil ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(status.erledigt != nil ? Color.accentColor : Color(.tertiaryLabel))
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.uebung.uebung)
                    .font(.body.weight(.medium))
                if let t = status.erledigt {
                    Text("Erledigt: \(Formate.saetze(t.saetze))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Vorgabe: \(UebersichtRechnung.planText(status.uebung))")
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                } else {
                    Text("Offen · \(UebersichtRechnung.planText(status.uebung))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// Zeile einer Übung: Name, Muskelgruppe, Bestwert, kleine Verlaufslinie.
private struct UebungsZeile: View {
    let uebung: UebungsStand

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(uebung.uebung)
                    .font(.body.weight(.medium))
                Text([uebung.muskelgruppe, "Bestwert \(UebersichtRechnung.bestText(UebersichtRechnung.bester(uebung)))"]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            MiniVerlauf(uebung: uebung)
                .frame(width: 64, height: 28)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 2)
    }
}

/// Kleine Linie der letzten Bestwerte (Gewicht bzw. Wiederholungen bei Körpergewicht).
private struct MiniVerlauf: View {
    let uebung: UebungsStand

    var body: some View {
        let koerper = UebersichtRechnung.istKoerpergewicht(uebung)
        let punkte = uebung.verlauf.suffix(10).enumerated().compactMap { i, p -> (Int, Double)? in
            let w = koerper ? p.besteWiederholungen.map(Double.init) : p.bestesGewichtKg
            return w.map { (i, $0) }
        }
        if punkte.count > 1 {
            Chart(punkte, id: \.0) { p in
                LineMark(x: .value("Nr", p.0), y: .value("Wert", p.1))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    .foregroundStyle(Color.accentColor)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: .automatic(includesZero: false))
        }
    }
}

// MARK: - Übung im Detail

extension UebersichtZustand.Ziel {
    /// Navigationsziel einer Leistungszeile (`UebersichtRechnung.Leistung.Ziel`).
    init(_ ziel: UebersichtRechnung.Leistung.Ziel) {
        switch ziel {
        case let .eintrag(id): self = .eintrag(id)
        case let .einheit(id): self = .einheit(id)
        case let .block(einheit, block): self = .block(einheit: einheit, block: block)
        }
    }
}

struct UebungDetail: View {
    let name: String
    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @Environment(UebersichtZustand.self) private var zustand
    @State private var ansicht: Ansicht = .gewicht
    @State private var auswahl: Date?

    enum Ansicht: String, CaseIterable, Identifiable {
        case gewicht, volumen
        var id: String { rawValue }
    }

    private var uebung: UebungsStand? { kern.standLeser.stand?.training.uebung(name) }

    private typealias Leistung = UebersichtRechnung.Leistung

    /// Alle Leistungen dieser Übung, neueste zuerst (Rechnung: `UebersichtRechnung.leistungen`).
    private var leistungen: [Leistung] {
        UebersichtRechnung.leistungen(name, eintraege: kern.speicher.eintraege, wartet: { kern.status(fuer: $0).istWartend },
                                      einheiten: kern.standLeser.stand?.training.einheiten ?? [], letzte: uebung?.letzte,
                                      kalender: kern.band.kalender)
    }

    var body: some View {
        let alle = leistungen
        return List {
            zuletztAbschnitt(alle.first)
            if let u = uebung {
                kopf(u)
                diagrammAbschnitt(u)
            } else {
                Section {
                    Text("Zu dieser Übung gibt es noch keine ausgewertete Entwicklung. Sie erscheint nach der nächsten Auswertung.")
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                }
            }
            UebungInfoAbschnitte(name: name, katalog: kern.standLeser.stand?.training.katalogEintrag(name),
                                 gruppe: uebung?.muskelgruppe)
            fruehereAbschnitt(Array(alle.dropFirst()))
            DemoUntenAbschnitt()
        }
        .listStyle(.insetGrouped)
        .demoAnker()
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.large)
    }

    // MARK: Zuletzt

    /// „Heute“, „Gestern“, sonst „Mo., 16.11.“.
    private static func tagWort(_ d: Date) -> String {
        let k = Calendar.current
        if k.istHeute(d) { return "Heute" }
        if k.istGestern(d) { return "Gestern" }
        return Formate.tagKurz(d)
    }

    /// Zeile, die zu einem Training führt. Liegt die Seite schon im Stapel (man kam von dort), springt die App
    /// zurück, statt sie noch einmal zu öffnen – sonst läuft man im Kreis.
    private func zielKnopf<Inhalt: View>(_ ziel: Leistung.Ziel, @ViewBuilder inhalt: () -> Inhalt) -> some View {
        Button {
            zustand.geheZu(UebersichtZustand.Ziel(ziel), in: navigation.uebersichtBereich)
        } label: {
            HStack(spacing: 8) {
                inhalt()
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Ganz oben: die neueste Leistung in Kurzform („Gestern: 5 × 8 mit 52,5 kg“) – im Studio zählt das letzte Mal.
    @ViewBuilder
    private func zuletztAbschnitt(_ l: Leistung?) -> some View {
        if let l {
            Section {
                if let ziel = l.ziel {
                    zielKnopf(ziel) { zuletztZeile(l) }
                } else {
                    zuletztZeile(l)
                }
            } header: {
                Text("Zuletzt")
            }
        }
    }

    private func zuletztZeile(_ l: Leistung) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(Self.tagWort(l.zeit)): \(Formate.saetze(l.saetze))")
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            EinzelSaetze(saetze: l.saetze)
            if let volumen = volumenText(l.saetze) {
                Text("\(volumen) Volumen")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if l.wartet {
                WartetMarke()
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    /// Ältere Leistungen unter dem Diagramm, eine Zeile je Tag; wartende Einträge mit Uhr-Symbol.
    @ViewBuilder
    private func fruehereAbschnitt(_ liste: [Leistung]) -> some View {
        if !liste.isEmpty {
            Section {
                ForEach(liste.prefix(12)) { l in
                    if let ziel = l.ziel {
                        zielKnopf(ziel) { fruehereZeile(l) }
                    } else {
                        fruehereZeile(l)
                    }
                }
            } header: {
                Text("Frühere Einheiten")
            }
        }
    }

    private func fruehereZeile(_ l: Leistung) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.tagWort(l.zeit))
                    .font(.body.weight(.medium))
                Text(Formate.saetze(l.saetze))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                EinzelSaetze(saetze: l.saetze)
                if l.wartet {
                    WartetMarke()
                }
            }
            Spacer(minLength: 8)
            if let volumen = volumenText(l.saetze) {
                Text(volumen)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    // MARK: Kennzahlen

    private func kopf(_ u: UebungsStand) -> some View {
        let koerper = UebersichtRechnung.istKoerpergewicht(u)
        let bester = UebersichtRechnung.bester(u)
        let maxVolumen = u.verlauf.compactMap(\.volumenKg).max()
        return Section {
            HStack(spacing: 0) {
                kennzahl(koerper ? "Beste Wiederholungen" : "Bestes Gewicht",
                         koerper ? (bester?.besteWiederholungen.map { "\($0)" } ?? "–")
                                 : (bester?.bestesGewichtKg.map { "\(Zahlformat.gewicht($0)) kg" } ?? "–"),
                         unter: koerper ? "mit Körpergewicht" : bester?.besteWiederholungen.map { "× \($0) Wiederholungen" })
                Divider().padding(.vertical, 4)
                if koerper {
                    let gesamt = u.letzte?.saetze.reduce(0) { $0 + $1.wiederholungen }
                    kennzahl("Zuletzt zusammen", gesamt.map { "\($0)" } ?? "–", unter: "Wiederholungen in allen Sätzen")
                        .padding(.leading, 16)
                } else {
                    kennzahl("Größtes Volumen", maxVolumen.map { "\(Zahlformat.zahl($0)) kg" } ?? "–", unter: "in einer Einheit")
                        .padding(.leading, 16)
                }
            }
            .padding(.vertical, 6)
        } footer: {
            Text([u.muskelgruppe, "\(u.verlauf.count) Einheiten ausgewertet"].compactMap { $0 }.joined(separator: " · "))
        }
    }

    private func kennzahl(_ titel: String, _ wert: String, unter: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titel)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(wert)
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let unter {
                Text(unter)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func diagrammAbschnitt(_ u: UebungsStand) -> some View {
        let koerper = UebersichtRechnung.istKoerpergewicht(u)
        // Ohne Zusatzgewicht ist das Volumen (Gewicht × Wiederholungen) bedeutungslos: nur Wiederholungen zeigen.
        let zeige = koerper ? Ansicht.gewicht : ansicht
        Section {
            if !koerper {
                Picker("Ansicht", selection: $ansicht.animation(.snappy)) {
                    Text("Bestes Gewicht").tag(Ansicht.gewicht)
                    Text("Volumen").tag(Ansicht.volumen)
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)
                .padding(.top, 4)
            }

            let punkte: [(Date, Double)] = u.verlauf.compactMap { p in
                guard let tag = p.tag else { return nil }
                let w: Double? = switch zeige {
                case .gewicht: koerper ? p.besteWiederholungen.map(Double.init) : p.bestesGewichtKg
                case .volumen: p.volumenKg
                }
                return w.map { (tag, $0) }
            }
            if punkte.isEmpty {
                Text("Noch keine Werte.")
                    .foregroundStyle(.secondary)
            } else {
                let gewaehlt = DiagrammAuswahl.naechster(punkte, zu: auswahl, mitte: 43_200, zeit: { $0.0 })
                Chart {
                    ForEach(punkte, id: \.0) { p in
                        if zeige == .volumen {
                            BarMark(x: .value("Tag", p.0, unit: .day), y: .value("Volumen", p.1))
                                .foregroundStyle(Color.accentColor)
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                        } else {
                            LineMark(x: .value("Tag", p.0, unit: .day), y: .value("Wert", p.1))
                                .interpolationMethod(.monotone)
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .foregroundStyle(Color.accentColor)
                            PointMark(x: .value("Tag", p.0, unit: .day), y: .value("Wert", p.1))
                                .symbolSize(36)
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    if let g = gewaehlt {
                        AuswahlMarke(x: g.0, einheit: .day, titel: Formate.tagMonat(g.0),
                                     wert: zeige == .volumen ? "\(Zahlformat.zahl(g.1)) kg Volumen"
                                         : koerper ? "\(Zahlformat.zahl(g.1)) Wdh." : "\(Zahlformat.zahl(g.1, stellen: 1)) kg")
                    }
                }
                .chartXSelection(value: $auswahl)
                .chartYScale(domain: .automatic(includesZero: zeige == .volumen))
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { v in
                        AxisGridLine()
                        AxisValueLabel {
                            if let d = v.as(Date.self) { Text(Formate.tagMonat(d)) }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                        AxisGridLine()
                        AxisValueLabel { if let d = v.as(Double.self) { Text(Zahlformat.zahl(d, stellen: 1)) } }
                    }
                }
                .frame(height: 200)
                .padding(.vertical, 8)
                .accessibilityLabel(zeige == .volumen ? "Volumen je Einheit" : "Bestwert je Einheit")
            }
        } header: {
            Text("Entwicklung")
        } footer: {
            Text(zeige == .volumen
                 ? "Volumen heißt: Gewicht mal Wiederholungen, über alle Sätze einer Einheit zusammengezählt."
                 : koerper ? "Meiste Wiederholungen in einem Satz, je Einheit."
                           : "Schwerster Satz je Einheit.")
        }
    }
}

/// Muskeln und Ausführung einer Übung (Vertrag 1.20): Muskelbild mit Haupt- und mitarbeitenden Muskeln, dazu kurze
/// Hinweise und typische Fehler aus dem Übungskatalog. Ohne Angaben im Katalog bleibt nur das am Namen erkannte Bild.
struct UebungInfoAbschnitte: View {
    let name: String
    let katalog: KatalogUebung?
    let gruppe: String?
    @Environment(\.colorScheme) private var farbschema

    var body: some View {
        let z = MuskelRechnung.zuordnung(uebung: name, katalog: katalog, gruppe: gruppe)
        if !z.leer || katalog?.muskelHinweis != nil {
            Section {
                if !z.leer {
                    VStack(alignment: .center, spacing: 10) {
                        MuskelFigur(zuordnung: z)
                            .frame(height: 230)
                        HStack(spacing: 14) {
                            legende(MuskelFigur.hauptFarbe, "Hauptmuskel")
                            if !z.neben.isEmpty { legende(MuskelFigur.nebenFarbe, "arbeitet mit") }
                        }
                        .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    if !z.haupt.isEmpty { muskelZeile("Hauptmuskeln", z.haupt) }
                    if !z.neben.isEmpty { muskelZeile("Arbeiten mit", z.neben) }
                }
                if let h = katalog?.muskelHinweis {
                    Text(h)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text("Muskeln")
            } footer: {
                if !z.ausKatalog {
                    Text("Am Namen der Übung erkannt, im Übungskatalog steht dazu noch nichts.")
                }
            }
        }
        // Ausführung: zuerst die Animation (oder ihr Platzhalter), darunter die Hinweise.
        if let k = katalog {
            Section("Ausführung") {
                if let url = UebungsFilme.datei(k.film, hell: farbschema == .light) {
                    UebungsFilm(url: url, name: name)
                        .listRowInsets(EdgeInsets())
                } else {
                    UebungsFilmPlatzhalter()
                }
                ForEach(Array(k.tipps.enumerated()), id: \.offset) { _, t in
                    punkt("checkmark.circle.fill", .green, t)
                }
            }
        }
        if let k = katalog, !k.fehler.isEmpty {
            Section("Typische Fehler") {
                ForEach(Array(k.fehler.enumerated()), id: \.offset) { _, t in
                    punkt("xmark.circle.fill", .red, t)
                }
            }
        }
    }

    private func legende(_ farbe: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(farbe).frame(width: 9, height: 9)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func muskelZeile(_ titel: String, _ liste: [Muskel]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titel)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(liste.map(\.name).joined(separator: ", "))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func punkt(_ symbol: String, _ farbe: Color, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(farbe)
                .accessibilityHidden(true)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}

/// Volumen der Sätze als Text („2.700 kg“); ohne Gewicht (Körpergewicht, Gewicht laut Foto) `nil`.
private func volumenText(_ saetze: [Satz]) -> String? {
    let v = saetze.volumenKg
    return v > 0 ? "\(Zahlformat.zahl(v)) kg" : nil
}

/// Einzelne Sätze kompakt untereinander – nur wenn sich die Gewichte unterscheiden. Bei gleichem Gewicht sagt
/// die Kurzform („5 × 8 mit 52,5 kg“, „5 Sätze: 12, 11, 10, 9, 8 mit 25 kg“) schon alles.
private struct EinzelSaetze: View {
    let saetze: [Satz]

    var body: some View {
        if Set(saetze.map(\.gewichtKg)).count > 1 {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(Array(saetze.enumerated()), id: \.offset) { i, s in
                    Text("Satz \(i + 1): \(SatzListe.text(s))")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
    }
}

/// Kleine Marke für eigene Einträge, die die Zentrale noch nicht ausgewertet hat.
private struct WartetMarke: View {
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "clock")
                .accessibilityHidden(true)
            Text("Eingetragen, wartet auf Auswertung")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}

/// Sätze untereinander: „Satz 1   52,5 kg × 8“.
/// Puls je Runde aus den Sekundenwerten des Bandes: Pause, tiefster Puls vor der Runde, Spitze. Erscheint erst,
/// wenn das Band die Einheit geliefert hat und die Sätze eine Uhrzeit tragen (ab 2026-11-24).
struct PulsRundenListe: View {
    @Environment(ScottyKern.self) private var kern
    let training: TrainingsAngabe
    let beginn: Date
    @State private var runden: [PulsRunde?] = []

    var body: some View {
        Group {
            if !runden.isEmpty {
                Text("Puls je Runde").font(.subheadline.weight(.semibold))
                ForEach(Array(runden.enumerated()), id: \.offset) { i, r in
                    HStack {
                        Text("Runde \(i + 1)")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(Self.text(r))
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .task(id: training) { runden = await kern.pulsRunden(training, beginn: beginn) }
    }

    /// „Pause 1:40 · Start 128 · Spitze 162“, in der ersten Runde ohne Pause; „keine Messung“, wo nichts da ist.
    static func text(_ r: PulsRunde?) -> String {
        guard let r else { return "keine Messung" }
        var teile: [String] = []
        if let p = r.pauseSek { teile.append("Pause \(p / 60):\(String(format: "%02d", p % 60))") }
        teile.append("Start \(r.start)")
        teile.append("Spitze \(r.spitze)")
        return teile.joined(separator: " · ")
    }
}

struct SatzListe: View {
    let saetze: [Satz]

    var body: some View {
        ForEach(Array(saetze.enumerated()), id: \.offset) { i, s in
            HStack {
                Text("Satz \(i + 1)")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(Self.text(s))
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// Ein Satz im Klartext: „52,5 kg × 8“, „Körpergewicht × 12“, „Gewicht laut Foto × 8“.
    static func text(_ s: Satz) -> String {
        guard let g = s.gewichtKg else { return "Gewicht laut Foto × \(s.wiederholungen)" }
        return g == 0 ? "Körpergewicht × \(s.wiederholungen)" : "\(Zahlformat.gewicht(g)) kg × \(s.wiederholungen)"
    }
}

// MARK: - Einheit im Detail

struct EinheitDetail: View {
    let einheitId: String
    @Environment(ScottyKern.self) private var kern

    private var einheit: Einheit? { kern.standLeser.stand?.training.einheiten.first { $0.id == einheitId } }

    var body: some View {
        List {
            if let e = einheit {
                let bloecke = Tagebuch.bloecke(e, kalender: kern.band.kalender)
                if let training = Tagebuch.trainingsZeit(e, bloecke: bloecke, bandTage: kern.band.tage) {
                    Section {
                        PulsVerlaufKlein(von: training.von, bis: training.bis, hoehe: 120)
                    } header: {
                        Text("Puls im Training")
                    }
                }
                // Je Block ein Abschnitt: eine Übung oder beide Übungen eines Supersatzes.
                ForEach(bloecke) { b in
                    Section {
                        ForEach(Array(b.uebungen.enumerated()), id: \.offset) { _, u in
                            // Führt zu dieser Übung in DIESEM Training (Sätze, Puls, Vergleich), nicht zur Übung allgemein.
                            NavigationLink(value: UebersichtZustand.Ziel.block(einheit: e.id, block: b.id)) {
                                b.verbund == nil ? AnyView(uebungZeile(u)) : AnyView(paarZeile(u))
                            }
                        }
                        if b.verbund != nil, b.runden > 0 { VerbundRunden(block: b) }
                        if let von = b.beginn, !b.ohneSaetze || b.uebungen.first?.dauerMin != nil {
                            PulsVerlaufKlein(von: von, bis: Tagebuch.blockEnde(b, von: von))
                        }
                    } header: {
                        if let art = b.verbund { VerbundEtikett(art: art) }
                    }
                }
                Section {
                } footer: {
                    Text(zusammen(e))
                }
            } else {
                Text("Diese Einheit ist nicht mehr in der Auswertung.")
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(einheit.map { $0.titel?.isEmpty == false ? $0.titel! : "Training" } ?? "Einheit")
        .navigationSubtitle(einheit?.tag.map(Formate.tagLang) ?? "")
    }

    /// Name, Kurzform der Sätze („5 × 8 mit 67,5 kg“), rechts das Volumen. Einzelne Sätze nur bei verschiedenen Gewichten.
    private func uebungZeile(_ u: EinheitsUebung) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(u.uebung)
                    .font(.body.weight(.medium))
                Text(Self.kurzform(u))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                EinzelSaetze(saetze: u.saetze)
            }
            Spacer(minLength: 8)
            if let volumen = volumenText(u.saetze) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(volumen)
                        .font(.body)
                        .monospacedDigit()
                    Text("Volumen")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    /// „5 × 8 mit 67,5 kg“; ohne Sätze die Dauer, bei Workouts aus Apple Health mit Quelle: „38 min · von Zepp“.
    static func kurzform(_ u: EinheitsUebung) -> String {
        guard u.saetze.isEmpty, let dauer = u.dauerMin else { return Formate.saetze(u.saetze) }
        return ["\(dauer) min", u.quelle.map { "von \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }

    /// Übung im Supersatz: nur der Name und die Kurzform; die Sätze stehen darunter nebeneinander.
    private func paarZeile(_ u: EinheitsUebung) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(u.uebung).font(.body.weight(.medium))
            Text(Formate.saetze(u.saetze)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    /// Fußzeile der Einheit: „5 Übungen · 23 Sätze · zusammen 9.800 kg Volumen“.
    private func zusammen(_ e: Einheit) -> String {
        let saetze = e.uebungen.flatMap(\.saetze)
        var teile = ["\(e.uebungen.count) \(e.uebungen.count == 1 ? "Übung" : "Übungen")",
                     "\(saetze.count) \(saetze.count == 1 ? "Satz" : "Sätze")"]
        if let volumen = volumenText(saetze) { teile.append("zusammen \(volumen) Volumen") }
        return teile.joined(separator: " · ")
    }
}
