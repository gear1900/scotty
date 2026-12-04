import SwiftUI

/// „Ich“ ersetzt die alten Einstellungen. Sortiert nach dem, was man sucht, nicht nach dem Gerät, das es braucht:
/// Körper · Ziele · Training · Geräte · Aufnahme und Daten. Auf dieser Seite stehen nur Zeilen mit Wert; die
/// Erklärungen liegen auf den Unterseiten.
struct IchAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @Environment(UebersichtZustand.self) private var zustand
    @Environment(AirPodsTrainer.self) private var airpods
    @Environment(\.dismiss) private var schliessen
    @State private var zieleOffen = false

    var body: some View {
        @Bindable var einstellungen = kern.einstellungen
        let profil = kern.einstellungen.profil
        let z = kern.tagesZiele
        NavigationStack {
            List {
                Section {
                    kopf(profil, z)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
                }

                Section("Körper") {
                    NavigationLink {
                        KoerperdatenSeite()
                    } label: {
                        LabeledContent("Größe und Gewicht") { Text(Self.koerperKurz(profil, gewicht: kern.aktuellesGewicht)) }
                    }
                    NavigationLink {
                        SchlafbedarfSeite()
                    } label: {
                        LabeledContent("Schlafbedarf") {
                            Text(UebersichtRechnung.dauerText(minuten: Double(kern.einstellungen.schlafbedarfMinuten)))
                        }
                    }
                }

                Section {
                    if profil.hatZiel {
                        Text(profil.zielTitel.joined(separator: " · "))
                            .font(.body.weight(.medium))
                    } else {
                        Text("Noch kein Ziel gewählt. Mit Ziel, Größe und Gewicht rechnet Scotty deine Tageswerte.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    tageswerte(z)
                    Button(profil.hatZiel ? "Ziele ändern" : "Eigene Ziele wählen") { zieleOffen = true }
                } header: {
                    Text("Meine Ziele")
                } footer: {
                    if z.herkunft == .profil {
                        Text(z.verbrauchGemessen ? "Abgeleitet aus deinem gemessenen Verbrauch." : "Abgeleitet aus einer Schätzung deines Verbrauchs. Mit 14 Wiegetagen rechnet Scotty mit dem gemessenen.")
                    }
                }

                Section("Training") {
                    NavigationLink {
                        EinstellungenAnsicht(teil: .training)
                    } label: {
                        LabeledContent("Trainingstage") {
                            Text("\(kern.einstellungen.trainingstageText) · \(Self.uhrzeit(kern.einstellungen.trainingsbeginnMinuten))")
                        }
                    }
                    NavigationLink {
                        TrainingsplanAnsicht()
                    } label: {
                        LabeledContent("Trainingsplan") { Text(kern.trainingsplan?.name ?? "keiner") }
                    }
                }

                Section("Erinnern") {
                    NavigationLink {
                        SupplementeAnsicht()
                    } label: {
                        LabeledContent("Supplements") { Text(SupplementKatalog.kurz(kern.erinnerungsSupplements)) }
                    }
                }

                Section("Geräte") {
                    NavigationLink {
                        EinstellungenAnsicht(teil: .band)
                    } label: {
                        LabeledContent("Polar Loop") { Text(EinstellungenAnsicht.bandKurz(kern.band)) }
                    }
                    NavigationLink {
                        EinstellungenAnsicht(teil: .uhr)
                    } label: {
                        LabeledContent("Andere Uhr") { Text(UhrAbschnitt.kurz(kern)) }
                    }
                    NavigationLink {
                        WaageAnsicht()
                    } label: {
                        LabeledContent("Waage") { Text(WaageAnsicht.kurz(kern.waage)) }
                    }
                    NavigationLink {
                        EinstellungenAnsicht(teil: .airpods)
                    } label: {
                        LabeledContent("AirPods") { Text(airpods.name ?? "nicht verbunden") }
                    }
                    NavigationLink {
                        EinstellungenAnsicht(teil: .gesundheit)
                    } label: {
                        LabeledContent("Apple Health") { Text(Self.gesundheitKurz(kern.gesundheit.zustand)) }
                    }
                }

                Section("Aufnahme und Daten") {
                    NavigationLink {
                        EinstellungenAnsicht(teil: .kamera)
                    } label: {
                        LabeledContent("Kamera") { Text(kern.einstellungen.vorschauNachFoto ? "Vorschau an" : "Vorschau aus") }
                    }
                    Button {
                        zustand.einstellungenOffen = false
                        navigation.uebersichtBereich = .heute
                        zustand.heutePfad = [.eintraege]
                    } label: {
                        LabeledContent("Alle Einträge") { Text(Self.eintraegeKurz(kern)) }
                            .foregroundStyle(.primary)
                    }
                    Button {
                        zustand.einstellungenOffen = false
                        Task {
                            try? await Task.sleep(for: .milliseconds(550))
                            zustand.wochenOffen = true
                        }
                    } label: {
                        LabeledContent("Wochenrückblicke") { Text("alle Wochen") }
                            .foregroundStyle(.primary)
                    }
                    NavigationLink {
                        DatenAnsicht()
                    } label: {
                        LabeledContent("Daten und KI") { Text(Self.auswertungKurz(kern)) }
                    }
                }

                Section {
                    Toggle("Tag endet beim Einschlafen", isOn: Binding(
                        get: { kern.einstellungen.tagEndetMitSchlaf },
                        set: { kern.einstellungen.tagEndetMitSchlaf = $0
                               kern.spiegel.profilAblegen()
                               kern.consumerAnstossen() }))
                } header: {
                    Text("Tag")
                } footer: {
                    Text(kern.einstellungen.tagEndetMitSchlaf
                         ? "Was du nach Mitternacht isst, zählt noch zum Vortag, bis du schläfst (erkennt Scotty am Band oder an Apple Health)."
                         : "Jeder Tag endet um Mitternacht, egal wann du schlafen gehst.")
                }

                Section("Darstellung") {
                    Picker("Darstellung", selection: $einstellungen.darstellung) {
                        Text("wie das iPhone").tag("system")
                        Text("hell").tag("hell")
                        Text("dunkel").tag("dunkel")
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section {
                    NavigationLink {
                        UeberScottyAnsicht()
                    } label: {
                        LabeledContent("Über Scotty") { Text("Version \(UeberScottyAnsicht.version)") }
                    }
                }
                DemoUntenAbschnitt()
            }
            .demoAnker()
            .navigationTitle("Ich")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { schliessen() }
                        .fontWeight(.semibold)
                }
            }
            .fullScreenCover(isPresented: $zieleOffen) {
                StartAnsicht()
            }
            .navigationDestination(isPresented: Binding(get: { zustand.demoDatenOffen },
                                                        set: { zustand.demoDatenOffen = $0 })) {
                DatenAnsicht()
            }
            .navigationDestination(isPresented: Binding(get: { zustand.demoBandOffen },
                                                        set: { zustand.demoBandOffen = $0 })) {
                EinstellungenAnsicht(teil: .band)
            }
            .navigationDestination(isPresented: Binding(get: { zustand.demoUeberOffen },
                                                        set: { zustand.demoUeberOffen = $0 })) {
                UeberScottyAnsicht()
            }
            .navigationDestination(isPresented: Binding(get: { zustand.demoSupplementeOffen },
                                                        set: { zustand.demoSupplementeOffen = $0 })) {
                SupplementeAnsicht()
            }
        }
        .preferredColorScheme(Darstellung.schema(kern.einstellungen.darstellung))
    }

    // MARK: Teile

    private func kopf(_ profil: Profil, _ z: TagesZiele) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(Color(.tertiarySystemFill))
                if let buchstabe = profil.initiale {
                    Text(buchstabe).font(.title2.weight(.semibold))
                } else {
                    Image(systemName: "person.fill").font(.title2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 60, height: 60)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(profil.name ?? "Dein Profil")
                    .font(.title2.weight(.bold))
                Text(Self.koerperKurz(profil, gewicht: kern.aktuellesGewicht))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func tageswerte(_ z: TagesZiele) -> some View {
        WerteReihe {
            tageswert(StartAnsicht.kcalEtikett(z).replacingOccurrences(of: "Kalorien ", with: "kcal "), z.kcal.map { Zahlformat.zahl($0) })
            tageswert("Eiweiß", z.eiweissG.map { "\(Zahlformat.zahl($0)) g" })
            tageswert("Wasser", z.trinkenMl.map { "\(UebersichtRechnung.liter($0)) l" })
            tageswert("Koffein", z.koffeinMgMax.map { "\(Zahlformat.zahl($0)) mg" })
        }
        .padding(.vertical, 4)
    }

    private func tageswert(_ etikett: String, _ wert: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(etikett)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(wert ?? "–")
                .font(.system(.callout, design: .rounded).weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Kurztexte

    static func koerperKurz(_ p: Profil, gewicht: Double?) -> String {
        let teile = [p.groesseCm.map { "\($0) cm" }, gewicht.map { "\(Zahlformat.fest($0)) kg" }].compactMap { $0 }
        return teile.isEmpty ? "noch nicht eingetragen" : teile.joined(separator: " · ")
    }

    static func uhrzeit(_ minuten: Int) -> String {
        "\(String(format: "%02d", minuten / 60)):\(String(format: "%02d", minuten % 60))"
    }

    static func gesundheitKurz(_ z: Gesundheit.Zustand) -> String {
        switch z {
        case .verbunden: "verbunden"
        case .nichtVerbunden: "nicht verbunden"
        case .nichtVerfuegbar: "nicht verfügbar"
        }
    }

    @MainActor
    static func eintraegeKurz(_ kern: ScottyKern) -> String {
        let heute = kern.speicher.eintraege.filter { !$0.geloescht && Calendar.current.istHeute($0.aufgenommen) }.count
        let wartend = EintragsStatus.wartend(kern.speicher.eintraege, status: kern.status(fuer:))
        return wartend > 0 ? "\(heute) heute · \(wartend) warten" : "\(heute) heute"
    }

    @MainActor
    static func auswertungKurz(_ kern: ScottyKern) -> String {
        guard let erzeugt = kern.standLeser.stand?.erzeugt else { return "noch keine Auswertung" }
        return "ausgewertet \(Formate.imSatz(erzeugt))"
    }
}

/// Darstellung der App: wie das iPhone, hell oder dunkel.
enum Darstellung {
    static func schema(_ wert: String) -> ColorScheme? {
        switch wert {
        case "hell": .light
        case "dunkel": .dark
        default: nil
        }
    }
}

/// Größe, Gewicht, Geburtsjahr, Geschlecht und Name – an einer Stelle, egal welches Gerät sie braucht.
struct KoerperdatenSeite: View {
    @Environment(ScottyKern.self) private var kern
    @State private var p = Profil()
    @State private var geladen = false
    @State private var walze: String?

    var body: some View {
        Form {
            Section {
                TextField("Name (freiwillig)", text: Binding(get: { p.name ?? "" }, set: { p.name = $0.isEmpty ? nil : $0 }))
                WalzenFeld(titel: "Größe", wert: p.groesseCm.map { "\($0) cm" } ?? "antippen", aktiv: $walze) {
                    Walzen.groesse(Binding(get: { p.groesseCm ?? 175 }, set: { p.groesseCm = $0 }))
                }
                WalzenFeld(titel: "Geburtsjahr", wert: p.geburtsjahr.map { String($0) } ?? "antippen", aktiv: $walze) {
                    Walzen.jahr(Binding(get: { p.geburtsjahr ?? StartAnsicht.jahr - 30 }, set: { p.geburtsjahr = $0 }),
                                bereich: (StartAnsicht.jahr - 95)...(StartAnsicht.jahr - 14))
                }
                Picker("Geschlecht", selection: Binding(get: { p.geschlecht ?? .keineAngabe }, set: { p.geschlecht = $0 })) {
                    ForEach(Profil.Geschlecht.allCases, id: \.self) { Text($0.titel).tag($0) }
                }
            } footer: {
                Text("Aus Größe, Alter und Geschlecht schätzt Scotty deinen Grundumsatz. Das Band bekommt die Größe von hier.")
            }
            Section {
                if let gemessen = gemessenesGewicht {
                    LabeledContent("Gewicht") { Text("\(Zahlformat.fest(gemessen)) kg") }
                } else {
                    WalzenFeld(titel: "Gewicht", wert: p.gewichtKg.map { "\(Zahlformat.ganz($0)) kg" } ?? "antippen", aktiv: $walze) {
                        Walzen.gewicht(Binding(get: { p.gewichtKg ?? 70 }, set: { p.gewichtKg = $0 }))
                    }
                }
            } footer: {
                Text(gemessenesGewicht == nil
                     ? "Sobald es eine Messung gibt (Foto der Waage oder Apple Health), rechnet Scotty mit der."
                     : "Letzte Messung. Scotty rechnet immer mit der neuesten.")
            }
        }
        .navigationTitle("Größe und Gewicht")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !geladen else { return }
            geladen = true
            p = kern.einstellungen.profil
            if p.groesseCm == nil { p.groesseCm = kern.band.koerper?.groesseCm }
        }
        .onChange(of: p) { _, neu in
            guard geladen, neu != kern.einstellungen.profil else { return }
            kern.setzeProfil(neu)
        }
        .onDisappear {
            if let cm = p.groesseCm, let k = kern.band.koerper, k.groesseCm != cm, kern.band.zustand == .verbunden {
                Task { _ = await kern.band.koerperSchreiben(groesseCm: cm, gewichtKg: k.gewichtKg) }
            }
        }
    }

    /// Messung aus der Auswertung oder vom Band – nicht die eigene Angabe.
    private var gemessenesGewicht: Double? { kern.gemessenesGewicht }
}

/// Schlafbedarf: von Scotty gelernt oder von Hand gesetzt. Dieselben Zeilen wie auf der Schlaf-Seite.
struct SchlafbedarfSeite: View {
    var body: some View {
        Form {
            Section {
                SchlafbedarfZeilen()
            } footer: {
                Text("Gegen diesen Wert rechnet Scotty die Schlafschuld und die Energiekurve.")
            }
        }
        .navigationTitle("Schlafbedarf")
        .navigationBarTitleDisplayMode(.inline)
    }
}
