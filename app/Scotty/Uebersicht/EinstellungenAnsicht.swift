import SwiftUI

/// Einstellungen: Training, Studio-Standort, Kamera, AirPods, Apple Health und Polar Loop.
struct EinstellungenAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(\.dismiss) private var schliessen
    @Environment(\.openURL) private var oeffneURL
    @Environment(UebersichtZustand.self) private var zustand
    @Environment(AirPodsTrainer.self) private var airpods
    @State private var misst = false
    @State private var studioMeldung: String?
    @State private var studioFehler: String?
    @State private var entfernenFragen = false
    @State private var gemerkt = 0
    @State private var liestHealth = false
    @State private var updateFragen = false
    @State private var koerperGroesse: Int?
    @State private var bandVergessenFragen = false

    /// Die Unterseiten von „Ich“. Jede zeigt nur ihre Abschnitte; die Erklärtexte stehen hier, nicht auf „Ich“.
    enum Teil: Hashable {
        case training, kamera, airpods, gesundheit, band, uhr

        var titel: String {
            switch self {
            case .training: "Training"
            case .kamera: "Kamera"
            case .airpods: "AirPods"
            case .gesundheit: "Apple Health"
            case .band: "Polar Loop"
            case .uhr: "Andere Uhr"
            }
        }
    }

    var teil: Teil = .training

    var body: some View {
        Group {
            if teil == .band, kern.band.zustand != .nichtGekoppelt {
                bandSeite
            } else {
                Form {
                    switch teil {
                    case .training:
                        trainingAbschnitt
                        studioAbschnitt
                    case .kamera: kameraAbschnitt
                    case .airpods: airpodsAbschnitt
                    case .gesundheit: gesundheitAbschnitt
                    case .band: bandAbschnitt
                    case .uhr: UhrAbschnitt()
                    }
                    DemoUntenAbschnitt()
                }
                .demoAnker()
                .navigationTitle(teil.titel)
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .modifier(StudioRueckfragen(gemerkt: gemerkt, entfernenFragen: $entfernenFragen, studioMeldung: $studioMeldung))
    }
}

/// Rückmeldung und Rückfrage rund ums Studio (ausgelagert, damit `body` übersichtlich bleibt).
private struct StudioRueckfragen: ViewModifier {
    @Environment(ScottyKern.self) private var kern
    let gemerkt: Int
    @Binding var entfernenFragen: Bool
    @Binding var studioMeldung: String?

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(.success, trigger: gemerkt)
            .confirmationDialog("Studio entfernen?", isPresented: $entfernenFragen, titleVisibility: .visible) {
                Button("Studio entfernen", role: .destructive) {
                    kern.einstellungen.studio = nil
                    studioMeldung = "Studio entfernt."
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Neue Fotos werden dann nicht mehr als „im Studio“ markiert, bis du den Ort neu merkst.")
            }
    }
}

extension EinstellungenAnsicht {
    // MARK: Studio

    private var studioAbschnitt: some View {
        let e = kern.einstellungen
        let berechtigung = kern.ortung.berechtigung
        return Section {
            HStack(spacing: 12) {
                Image(systemName: e.studio != nil ? "mappin.circle.fill" : "mappin.slash.circle")
                    .font(.title2)
                    .foregroundStyle(e.studio != nil ? Color.accentColor : Color.secondary)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.studio != nil ? "Studio ist gemerkt" : "Noch kein Studio gemerkt")
                        .font(.body.weight(.medium))
                    Text(studioZustand(e.studio, berechtigung))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)

            Button {
                Task { await merken() }
            } label: {
                HStack(spacing: 10) {
                    if misst {
                        ProgressView()
                        Text("Standort wird bestimmt …")
                    } else {
                        Image(systemName: "location.fill")
                        Text(e.studio == nil ? "Hier ist mein Studio" : "Hier ist mein Studio (neu merken)")
                    }
                }
                .frame(minHeight: 44)
            }
            .disabled(misst)

            if berechtigung == .abgelehnt {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { oeffneURL(url) }
                } label: {
                    Label("Standort in den iPhone-Einstellungen erlauben", systemImage: "gear")
                        .frame(minHeight: 44)
                }
            }

            if e.studio != nil {
                Button(role: .destructive) {
                    entfernenFragen = true
                } label: {
                    Text("Studio entfernen")
                        .foregroundStyle(.red)
                        .frame(minHeight: 44)
                }
                .disabled(misst)
            }
        } header: {
            Text("Studio")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if let studioFehler {
                    Text(studioFehler).foregroundStyle(.red)
                } else if let studioMeldung {
                    Text(studioMeldung).foregroundStyle(Color.accentColor)
                }
                Text("Stehst du im Studio, tippe einmal auf „Hier ist mein Studio“. Fotos, die du dort machst, erkennt das iPhone dann eher als Training. Der genaue Ort bleibt auf dem iPhone.")
            }
        }
    }

    private func studioZustand(_ studio: StudioPunkt?, _ b: StudioOrtung.Berechtigung) -> String {
        var teile: [String] = []
        if let studio {
            teile.append("Gemerkt am \(studio.gemerktAm.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "de_DE"))))")
        }
        switch b {
        case .erlaubt: teile.append("Standort ist erlaubt.")
        case .abgelehnt: teile.append("Scotty darf den Standort nicht verwenden.")
        case .nichtGefragt:
            teile.append(studio == nil ? "Beim ersten Merken fragt das iPhone nach dem Standort."
                                       : "Der Standort ist noch nicht erlaubt, deshalb prüft Scotty ihn bei Fotos noch nicht.")
        }
        return teile.joined(separator: ". ")
    }

    private func merken() async {
        misst = true
        studioFehler = nil
        studioMeldung = nil
        defer { misst = false }
        do {
            try await kern.ortung.merkeStudio(in: kern.einstellungen)
            studioMeldung = "Gemerkt. Fotos an diesem Ort zählen ab jetzt als „im Studio“."
            gemerkt += 1
        } catch {
            studioFehler = error.localizedDescription
        }
    }

    // MARK: Training

    private var trainingAbschnitt: some View {
        @Bindable var e = kern.einstellungen
        return Section {
            NavigationLink {
                TrainingstageAuswahl()
            } label: {
                LabeledContent("Trainingstage", value: e.trainingstageText)
            }
            DatePicker("Uhrzeit", selection: Binding(
                get: { Self.datum(minuten: e.trainingsbeginnMinuten) },
                set: { e.trainingsbeginnMinuten = Self.minuten(von: $0) }),
                       displayedComponents: .hourAndMinute)
                .environment(\.locale, Locale(identifier: "de_DE"))
        } header: {
            Text("Training")
        } footer: {
            Text("An Trainingstagen rund um diese Uhrzeit erkennt das iPhone Gerätefotos leichter als Training.")
        }
    }

    static func datum(minuten: Int) -> Date {
        Calendar.current.date(bySettingHour: minuten / 60, minute: minuten % 60, second: 0, of: Zeitgeber.jetzt) ?? Zeitgeber.jetzt
    }

    static func minuten(von d: Date) -> Int {
        let k = Calendar.current.dateComponents([.hour, .minute], from: d)
        return (k.hour ?? 0) * 60 + (k.minute ?? 0)
    }

    // MARK: Kamera

    private var kameraAbschnitt: some View {
        @Bindable var e = kern.einstellungen
        return Section {
            Toggle("Vorschau nach jedem Foto", isOn: $e.vorschauNachFoto)
                .frame(minHeight: 44)
                .id(DemoUntenMarke.mitte)
        } header: {
            Text("Kamera")
        } footer: {
            Text(e.vorschauNachFoto
                 ? "Nach dem Auslösen siehst du das Foto groß, kannst es prüfen, eine Notiz dazuschreiben oder neu aufnehmen. Gespeichert ist es sofort."
                 : "Nach dem Auslösen erscheint nur eine kurze Bestätigung, die Kamera ist sofort wieder bereit.")
        }
    }

    // MARK: AirPods

    private var airpodsAbschnitt: some View {
        @Bindable var e = kern.einstellungen
        return Section {
            Toggle("Knopf „Sprechen“ im Training", isOn: $e.airpodsEingabe)
                .frame(minHeight: 44)
            Toggle("Ansagen im Ohr", isOn: $e.airpodsAnsage)
                .frame(minHeight: 44)
            Picker("Stimme", selection: $e.airpodsStimme) {
                Text("Beste verfügbare").tag(String?.none)
                ForEach(airpods.stimmen) { Text($0.titel).tag(String?.some($0.id)) }
            }
            .frame(minHeight: 44)
            Button("Stimme anhören") { airpods.stimmeAnhoeren(kern: kern) }
                .frame(minHeight: 44)
            LabeledContent("Jetzt", value: airpods.name ?? "Keine AirPods verbunden")
                .onAppear { airpods.jetztSuchen(kern: kern, navigation: Navigation.shared) }
        } header: {
            Text("Sprechen im Training")
        } footer: {
            Text("Bei offener Übung und offener App tippst du in den Sätzen auf „Sprechen“ und sagst zum Beispiel „40 Kilo, 10“. Scotty hört nur bis zur nächsten kurzen Pause zu, mit AirPods über deren Mikrofon, sonst über das des iPhones. Der Ton wird nicht gespeichert. Ansagen im Ohr gibt es nur mit verbundenen AirPods. Bei gesperrtem iPhone trägst du Sätze über die Knöpfe auf dem Sperrbildschirm ein. Natürlichere Stimmen lädst du in den iPhone-Einstellungen unter Bedienungshilfen › Gesprochene Inhalte › Stimmen › Deutsch.")
        }
    }

    // MARK: Apple Health

    private var gesundheitAbschnitt: some View {
        let g = kern.gesundheit
        return Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: g.zustand == .verbunden ? "heart.text.square.fill" : "heart.text.square")
                    .font(.title2)
                    .foregroundStyle(g.zustand == .verbunden ? Color.accentColor : Color.secondary)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.gesundheitTitel(g.zustand))
                        .font(.body.weight(.medium))
                    Text(Self.gesundheitText(g.zustand))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)

            switch g.zustand {
            case .nichtVerbunden:
                Button {
                    Task { await kern.gesundheitVerbinden() }
                } label: {
                    HStack(spacing: 10) {
                        if g.verbindet { ProgressView() } else { Image(systemName: "link") }
                        Text(g.verbindet ? "Wird verbunden …" : "Apple Health verbinden")
                    }
                    .frame(minHeight: 44)
                }
                .disabled(g.verbindet)
            case .verbunden:
                LabeledContent("Zuletzt gelesen") {
                    Text(g.gelesenUm.map { Formate.zeitpunkt($0) } ?? "noch nicht")
                }
                Button {
                    Task {
                        liestHealth = true
                        await g.aktualisieren(ort: kern.ort, erzwingen: true)
                        liestHealth = false
                    }
                } label: {
                    HStack(spacing: 10) {
                        if liestHealth { ProgressView() } else { Image(systemName: "arrow.clockwise") }
                        Text(liestHealth ? "Wird gelesen …" : "Jetzt lesen")
                    }
                    .frame(minHeight: 44)
                }
                .disabled(liestHealth)
                Button {
                    if let url = URL(string: "x-apple-health://") { oeffneURL(url) }
                } label: {
                    Label("Freigaben in der Health-App ändern", systemImage: "arrow.up.forward.app")
                        .frame(minHeight: 44)
                }
            case .nichtVerfuegbar:
                EmptyView()
            }
        } header: {
            Text("Apple Health")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if let fehler = g.fehler {
                    Text(fehler).foregroundStyle(.red)
                }
                Text("Scotty liest aus Health: Schritte, aktive Energie, Strecke, Schlaf, Puls, Ruhepuls, Herzfrequenzvariabilität, Workouts, Gewicht und Körperfett. "
                     + (kern.einstellungen.healthSchreiben
                        ? "Du hast erlaubt, dass Scotty Mahlzeiten, Getränke, Gewicht, Körperfett und die Schritte des Bands nach Health schreibt (Ich › Daten und KI). "
                        : "Mit „In Apple Health schreiben“ (Ich › Daten und KI) kann Scotty Mahlzeiten, Getränke, Gewicht, Körperfett und die Schritte des Bands auch nach Health schreiben. ")
                     + "Die Werte bleiben auf deinem iPhone.")
            }
        }
    }

    static func gesundheitTitel(_ z: Gesundheit.Zustand) -> String {
        switch z {
        case .verbunden: "Verbunden"
        case .nichtVerbunden: "Nicht verbunden"
        case .nichtVerfuegbar: "Auf diesem Gerät nicht verfügbar"
        }
    }

    static func gesundheitText(_ z: Gesundheit.Zustand) -> String {
        switch z {
        case .verbunden:
            "Was Scotty lesen darf, legst du in der Health-App unter Teilen › Apps › Scotty fest."
        case .nichtVerbunden:
            "Tippe auf „Apple Health verbinden“. Das iPhone fragt dann, welche Werte Scotty lesen darf."
        case .nichtVerfuegbar:
            "Dieses Gerät hat keine Health-App."
        }
    }

    // MARK: Polar Loop

    /// Körperdaten auf dem Band: Das Gewicht führt Scotty selbst nach, die Größe lässt sich hier ändern.
    @ViewBuilder
    private func bandKoerper(_ b: Band) -> some View {
        if let k = b.koerper {
            let groesse = koerperGroesse ?? k.groesseCm
            LabeledContent("Gewicht") {
                Text(k.gewichtKg.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "de_DE"))) + " kg")
            }
            WalzenFeld(titel: "Größe", wert: "\(groesse) cm") {
                Walzen.groesse(Binding(get: { groesse }, set: { koerperGroesse = $0; b.koerperMeldung = nil }))
            }
            if groesse != k.groesseCm {
                Button {
                    Task {
                        if await b.koerperSchreiben(groesseCm: groesse, gewichtKg: k.gewichtKg) { koerperGroesse = nil }
                    }
                } label: {
                    HStack(spacing: 10) {
                        if b.schreibtKoerper { ProgressView() } else { Image(systemName: "square.and.arrow.down") }
                        Text(b.schreibtKoerper ? "Wird geschrieben …" : "Größe aufs Band schreiben")
                    }
                    .frame(minHeight: 44)
                }
                .disabled(b.schreibtKoerper || b.gleichtAb || b.zustand != .verbunden)
            }
            if let m = b.koerperMeldung {
                Label {
                    Text(m.text).foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: m.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(m.ok ? Color.green : Color.orange)
                }
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
        } else {
            Text("Noch nicht vom Band gelesen.")
                .foregroundStyle(.secondary)
        }
    }

    /// Software des Bandes: Version, nach Update suchen, Update einspielen (ersetzt dafür die Polar-App).
    @ViewBuilder
    private func bandSoftware(_ b: Band) -> some View {
        LabeledContent("Software") {
            Text(Self.softwareText(b))
        }
        if let schritt = b.updateSchritt {
            HStack(spacing: 10) {
                if b.updateLaeuft { ProgressView() }
                Text(schritt.text)
                    .font(.subheadline)
                    .foregroundStyle(Self.istFehler(schritt) ? .red : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(minHeight: 44)
        }
        if case .verfuegbar(let version) = b.firmwareStand, !b.updateLaeuft {
            Button {
                updateFragen = true
            } label: {
                Label("Update \(version) einspielen", systemImage: "arrow.down.circle")
                    .frame(minHeight: 44)
            }
            .disabled(b.updateSperre != nil || b.gleichtAb)
            .confirmationDialog("Band aktualisieren?", isPresented: $updateFragen, titleVisibility: .visible) {
                Button("Jetzt aktualisieren") {
                    UIApplication.shared.isIdleTimerDisabled = true
                    Task {
                        await b.firmwareAktualisieren()
                        UIApplication.shared.isIdleTimerDisabled = false
                    }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Dauert etwa 10 Minuten. Scotty gleicht vorher ab, denn das Update löscht die Tagesdaten auf dem Band. Lass Scotty offen und das Band neben dem iPhone.")
            }
            if let sperre = b.updateSperre {
                Text(sperre).font(.footnote).foregroundStyle(.secondary)
            }
        } else if !b.updateLaeuft {
            Button {
                Task { await b.firmwarePruefen() }
            } label: {
                HStack(spacing: 10) {
                    if b.firmwarePrueft { ProgressView() } else { Image(systemName: "magnifyingglass") }
                    Text(b.firmwarePrueft ? "Fragt bei Polar nach …" : "Nach Update suchen")
                }
                .frame(minHeight: 44)
            }
            .disabled(b.firmwarePrueft || b.zustand != .verbunden)
        }
    }

    static func softwareText(_ b: Band) -> String { softwareText(version: b.firmwareVersion, stand: b.firmwareStand) }

    /// Ohne Versionsnummer kein „unbekannt · aktuell“ (F34), sondern was Scotty wirklich weiß.
    static func softwareText(version: String?, stand: BandFirmwareStand?) -> String {
        guard let version else {
            switch stand {
            case .aktuell: return "aktuell laut Polar"
            case .verfuegbar(let neu): return "\(neu) verfügbar"
            case .unklar: return "Prüfung fehlgeschlagen"
            case nil: return "noch nicht gelesen"
            }
        }
        switch stand {
        case .aktuell: return "\(version) · aktuell"
        case .verfuegbar(let neu): return "\(version) · \(neu) verfügbar"
        case .unklar: return "\(version) · Prüfung fehlgeschlagen"
        case nil: return version
        }
    }

    static func istFehler(_ s: BandUpdateSchritt) -> Bool {
        if case .fehlgeschlagen = s { return true }
        return false
    }

    /// In den Einstellungen nur eine Zeile; alles Weitere liegt auf der Unterseite.
    private var bandAbschnitt: some View {
        let b = kern.band
        return Section {
            if b.zustand == .nichtGekoppelt {
                bandStatus(b)
                Button {
                    // Erst das Blatt „Ich“ schließen, dann das Koppeln-Sheet öffnen (zwei Sheets zugleich zeigt iOS nicht).
                    zustand.einstellungenOffen = false
                    Task {
                        try? await Task.sleep(for: .milliseconds(550))
                        zustand.bandKoppelnOffen = true
                    }
                } label: {
                    Label("Band suchen und koppeln", systemImage: "magnifyingglass")
                        .frame(minHeight: 44)
                }
            } else {
                NavigationLink {
                    bandSeite
                } label: {
                    LabeledContent("Polar Loop") { Text(Self.bandKurz(b)) }
                        .frame(minHeight: 44)
                }
            }
        } header: {
            Text("Band")
        } footer: {
            if let fehler = b.fehler { Text(fehler).foregroundStyle(.red) }
        }
    }

    static func bandKurz(_ b: Band) -> String {
        switch b.zustand {
        case .verbunden: b.akku.map { "verbunden · \($0) %" } ?? "verbunden"
        case .verbindet: "wird verbunden …"
        case .getrennt: "nicht in Reichweite"
        case .bluetoothAus: "Bluetooth ist aus"
        case .nichtGekoppelt: "nicht gekoppelt"
        }
    }

    private func bandStatus(_ b: Band) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: b.zustand == .verbunden ? "heart.circle.fill" : "heart.circle")
                .font(.title2)
                .foregroundStyle(b.zustand == .verbunden ? Color.accentColor : Color.secondary)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.bandTitel(b))
                    .font(.body.weight(.medium))
                Text(Self.bandText(b))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    /// Unterseite „Polar Loop“: Status · Körperdaten · Speicher · Software · Diagnose · Band vergessen.
    private var bandSeite: some View {
        let b = kern.band
        @Bindable var einstellungen = kern.einstellungen
        return Form {
            if b.zustand == .nichtGekoppelt {
                Section { bandStatus(b) }
            } else {
                Section {
                    bandStatus(b)
                    if let akku = b.akku {
                        LabeledContent("Akku") { Text("\(akku) %" + (b.laedt == true ? " · lädt" : "")) }
                    }
                    LabeledContent("Letzter Abgleich") {
                        Text(b.gleichtAb ? "läuft …" : (b.abgeglichenUm.map { Formate.zeitpunkt($0) } ?? "noch nicht"))
                    }
                    Button {
                        Task { await b.abgleichen(erzwingen: true) }
                    } label: {
                        HStack(spacing: 10) {
                            if b.gleichtAb { ProgressView() } else { Image(systemName: "arrow.clockwise") }
                            Text(b.gleichtAb ? "Wird gelesen …" : "Jetzt abgleichen")
                        }
                        .frame(minHeight: 44)
                    }
                    .disabled(b.gleichtAb || b.zustand != .verbunden)
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if let hinweis = b.hinweis { Text(hinweis).foregroundStyle(.orange) }
                        if let fehler = b.fehler { Text(fehler).foregroundStyle(.red) }
                        Text("Scotty liest das Band direkt per Bluetooth. Der Live-Puls läuft nur, solange Scotty offen ist.")
                    }
                }

                Section {
                    bandKoerper(b)
                        .onChange(of: b.koerperMeldung) { _, m in
                            if let m { AccessibilityNotification.Announcement(m.text).post() }
                        }
                    WalzenFeld(titel: "Schlafbedarf",
                               wert: UebersichtRechnung.dauerText(minuten: Double(einstellungen.schlafbedarfMinuten))) {
                        Walzen.dauer(Binding(get: { einstellungen.schlafbedarfMinuten },
                                             set: { einstellungen.schlafbedarfLernen = false
                                                    einstellungen.schlafbedarfMinuten = max(360, $0) }))
                    }
                } header: {
                    Text("Körperdaten auf dem Band")
                } footer: {
                    Text("Mit diesen Werten rechnet das Band Kalorien und Aktivität. Das Gewicht übernimmt Scotty beim Abgleich aus deiner letzten Messung, sobald es um 1 kg abweicht. Der Schlafbedarf ist zugleich das Schlafziel auf dem Band und die Grundlage der Schlafschuld.")
                }

                Section {
                    if let frei = b.speicherFrei {
                        LabeledContent("Frei") { Text("\(Int((frei * 100).rounded())) %") }
                    }
                    Toggle("Automatisch aufräumen", isOn: $einstellungen.bandAufraeumen)
                } header: {
                    Text("Speicher")
                } footer: {
                    Text("Nach jedem vollständigen Abgleich löscht Scotty auf dem Band alles, was älter als drei Tage ist. Die Tage bleiben in Scotty erhalten.")
                }

                Section("Software") {
                    bandSoftware(b)
                }

                if b.gelesen != nil || !b.fehlt.isEmpty {
                    Section("Diagnose") {
                        if let gelesen = b.gelesen {
                            LabeledContent("Zuletzt gelesen") { Text(gelesen) }
                        }
                        if !b.fehlt.isEmpty {
                            LabeledContent("Noch nicht geliefert") { Text(b.fehlt.joined(separator: ", ")) }
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        bandVergessenFragen = true
                    } label: {
                        Label("Band vergessen", systemImage: "xmark.circle")
                            .frame(minHeight: 44)
                    }
                    .confirmationDialog("Band in Scotty vergessen?", isPresented: $bandVergessenFragen, titleVisibility: .visible) {
                        Button("Band vergessen", role: .destructive) { b.entkoppeln() }
                        Button("Abbrechen", role: .cancel) {}
                    } message: {
                        Text("Scotty liest dann keinen Puls und keinen Schlaf mehr. Die schon abgelegten Tage bleiben erhalten.")
                    }
                }
            }
            DemoUntenAbschnitt()
        }
        .demoAnker()
        .navigationTitle("Polar Loop")
        .navigationBarTitleDisplayMode(.inline)
    }

    static func bandTitel(_ b: Band) -> String {
        switch b.zustand {
        case .nichtGekoppelt: "Kein Band gekoppelt"
        case .verbunden: "\(b.name ?? "Polar Loop") ist verbunden"
        case .verbindet: "\(b.name ?? "Polar Loop") wird verbunden …"
        case .getrennt: "\(b.name ?? "Polar Loop") ist nicht in Reichweite"
        case .bluetoothAus: "Bluetooth ist aus"
        }
    }

    static func bandText(_ b: Band) -> String {
        switch b.zustand {
        case .nichtGekoppelt: "Tippe auf „Band suchen und koppeln“ und halte das iPhone ans Band."
        case .verbunden: "Puls live auf „Heute“. Schlaf und Schritte kommen beim Abgleich."
        case .verbindet: "Das dauert ein paar Sekunden."
        case .getrennt: "Sobald das Band in der Nähe ist, verbindet Scotty von selbst."
        case .bluetoothAus: "Schalte Bluetooth im Kontrollzentrum ein."
        }
    }
}

/// Auswahl der Trainingstage (Montag zuerst), Häkchen je Tag.
private struct TrainingstageAuswahl: View {
    @Environment(ScottyKern.self) private var kern

    private static let tage: [(Int, String)] = Wochentage.reihenfolge.map { ($0, Wochentage.lang($0)) }

    var body: some View {
        let e = kern.einstellungen
        List {
            Section {
                ForEach(Self.tage, id: \.0) { nummer, name in
                    Button {
                        if e.trainingstage.contains(nummer) {
                            e.trainingstage.remove(nummer)
                        } else {
                            e.trainingstage.insert(nummer)
                        }
                    } label: {
                        HStack {
                            Text(name).foregroundStyle(.primary)
                            Spacer()
                            if e.trainingstage.contains(nummer) {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(e.trainingstage.contains(nummer) ? .isSelected : [])
                }
            } footer: {
                Text("Gewählt: \(e.trainingstageText)")
            }
        }
        .navigationTitle("Trainingstage")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: e.trainingstage)
    }
}
