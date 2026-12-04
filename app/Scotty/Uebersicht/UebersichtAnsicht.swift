import SwiftUI

/// Übersicht mit den Bereichen Heute · Körper · Essen · Training und einem eigenen Kamera-Knopf in der Leiste.
/// Oben rechts auf jeder Seite „Ich“ (Körper, Ziele, Geräte, Daten). Der gewählte Bereich steht in
/// `Navigation.uebersichtBereich`.
struct UebersichtAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @State private var zustand = UebersichtZustand.shared

    /// Reiter der Leiste: die vier Bereiche und die Kamera. Die Kamera ist kein Bereich, sondern eine Aktion.
    private enum Reiter: Hashable {
        case bereich(Navigation.UebersichtBereich)
        case kamera
    }

    private var auswahl: Binding<Reiter> {
        Binding(
            get: { .bereich(navigation.uebersichtBereich) },
            set: { neu in
                switch neu {
                case .bereich(let b): navigation.uebersichtBereich = b
                case .kamera: withAnimation(.snappy) { navigation.anfordern(.kamera) }
                }
            })
    }

    /// Ändert sich, wenn die Mitteilungen des Trainingsplans neu geplant werden müssen.
    private var planMitteilungsSchluessel: String {
        let p = kern.trainingsplan
        let angenommen = p?.vorschlaege.values.filter(\.angenommen).map(\.datum).sorted().joined() ?? ""
        return [p.map { "\($0.erstellt.timeIntervalSince1970)" } ?? "-", p?.wochen.keys.sorted().joined() ?? "",
                angenommen, kern.einstellungen.trainingstage.sorted().map(String.init).joined(),
                String(kern.einstellungen.trainingsbeginnMinuten), VertragsZeit.tagText(Zeitgeber.jetzt)].joined(separator: "|")
    }

    var body: some View {
        @Bindable var zustand = zustand
        TabView(selection: auswahl) {
            Tab("Heute", systemImage: "sun.max", value: Reiter.bereich(.heute)) {
                NavigationStack(path: $zustand.heutePfad) {
                    HeuteAnsicht()
                        .zieleDerUebersicht()
                }
            }
            Tab("Körper", systemImage: "heart", value: Reiter.bereich(.koerper)) {
                NavigationStack(path: $zustand.koerperPfad) {
                    KoerperAnsicht()
                        .zieleDerUebersicht()
                }
            }
            Tab("Essen", systemImage: "fork.knife", value: Reiter.bereich(.essen)) {
                NavigationStack(path: $zustand.essenPfad) {
                    EssenAnsicht()
                        .zieleDerUebersicht()
                }
            }
            Tab("Training", systemImage: "dumbbell", value: Reiter.bereich(.training)) {
                NavigationStack(path: $zustand.trainingPfad) {
                    TrainingAnsicht()
                        .zieleDerUebersicht()
                }
            }
            // Ein Tipp öffnet die Kamera, der Bereich dahinter bleibt, wie er war. Bewusst ohne `role: .search`: Mit der
            // Rolle sagte VoiceOver „Suchen“ statt „Kamera“ (Stufe 4).
            Tab("Kamera", systemImage: "camera.fill", value: Reiter.kamera) {
                Color(.systemGroupedBackground).ignoresSafeArea()
            }
        }
        .environment(zustand)
        .sheet(isPresented: $zustand.einstellungenOffen) {
            IchAnsicht()
                .environment(zustand)
        }
        .sheet(isPresented: $zustand.wochenOffen) {
            WochenListe()
                .environment(zustand)
        }
        .sheet(item: $zustand.demoAnpassen) { v in
            VorschlagAnpassenAnsicht(vorschlag: v)
        }
        .sheet(isPresented: $zustand.bandKoppelnOffen) {
            BandKoppelnSheet()
        }
        .fullScreenCover(isPresented: $zustand.startOffen, onDismiss: {
            // Einrichtung: nach den Zielen die Supplements, danach Training und Geräte.
            if zustand.geraeteNachStart { zustand.supplementeOffen = true }
        }) {
            StartAnsicht()
                .environment(zustand)
        }
        // F16: „Aussetzen …“ aus der Supplement-Mitteilung.
        .confirmationDialog("Supplement-Erinnerungen aussetzen", isPresented: $zustand.supplementPauseFragen,
                            titleVisibility: .visible) {
            SupplementPauseAuswahl()
        } message: {
            Text(SupplementPauseZeile.hinweis)
        }
        .fullScreenCover(isPresented: $zustand.supplementeOffen, onDismiss: {
            if zustand.geraeteNachStart {
                zustand.geraeteNachStart = false
                zustand.planNachGeraete = true
                zustand.geraeteOffen = true
            }
        }) {
            SupplementeAnsicht(einrichtung: true)
        }
        .fullScreenCover(isPresented: $zustand.willkommenOffen, onDismiss: {
            if zustand.geraeteNachStart { zustand.startOffen = true }
        }) {
            WillkommenAnsicht(einrichten: { zustand.geraeteNachStart = true })
                .environment(zustand)
        }
        // Eigene Seite im Stil der Einrichtung; braucht `zustand` für die Unterseiten (sonst Absturz).
        .fullScreenCover(isPresented: $zustand.geraeteOffen, onDismiss: {
            // Einrichtung: zum Schluss „Soll Scotty dir einen Trainingsplan erstellen?“
            if zustand.planNachGeraete {
                zustand.planNachGeraete = false
                zustand.planEinrichtung = true
                zustand.planOffen = true
            }
        }) {
            GeraeteEinrichtenAnsicht()
                .environment(zustand)
        }
        .fullScreenCover(isPresented: $zustand.planOffen) {
            TrainingsplanAnsicht(einrichtung: zustand.planEinrichtung)
        }
        .sheet(isPresented: $zustand.wocheOffen) {
            WochenFrageAnsicht()
        }
        // Mitteilungen des Trainingsplans neu planen, sobald sich Plan, Tage oder Uhrzeit ändern.
        .task(id: planMitteilungsSchluessel) {
            await TrainingsplanMitteilungen.planen(kern)
        }
        .onDisappear { zustand.sichtbar = false }
        .onAppear {
            zustand.sichtbar = true
            ErinnerungsAnzeige.beiTipp = { ziel in
                Navigation.shared.bildschirm = .uebersicht
                Navigation.shared.uebersichtBereich = .training
                if ziel == "woche" { UebersichtZustand.shared.wocheOffen = true }
            }
        }
        .fullScreenCover(isPresented: $zustand.storyOffen) {
            if let r = WochenArchiv.rueckblick(kern, bezug: zustand.storyBezug ?? Zeitgeber.jetzt) {
                WochenStory(rueckblick: r, alleWochen: {
                    zustand.storyOffen = false
                    Task {
                        try? await Task.sleep(for: .milliseconds(550))
                        zustand.wochenOffen = true
                    }
                }) { zustand.storyOffen = false }
                // Angesehen: Der Ring am Symbol wird grau, sobald die neueste Woche einmal offen war.
                .onAppear { if r.von > kern.einstellungen.storyGesehen { kern.einstellungen.storyGesehen = r.von } }
            } else {
                LeerHinweis(symbol: "calendar", titel: "Noch kein Rückblick",
                            text: "Für die letzte Woche gibt es noch keine Daten.",
                            knopf: ("Schließen", "xmark", { zustand.storyOffen = false }))
            }
        }
        // Frisch eingerichtet (keine Einträge, keine Auswertung, nie gefragt): einmal nach den Zielen fragen.
        .task {
            guard kern.demoZiel == nil else { return }
            for _ in 0..<40 where !kern.bereit { try? await Task.sleep(for: .milliseconds(100)) }
            try? await Task.sleep(for: .seconds(1))
            let p = kern.einstellungen.profil
            if AppKern.shared.einrichtenNachDemo {
                AppKern.shared.einrichtenNachDemo = false
                zustand.geraeteNachStart = true
                zustand.startOffen = true
                return
            }
            // Die App schreibt selbst einen Stand; der zählt nicht als „schon benutzt“. Erst die drei Wege.
            if p.eingerichtet == nil, !p.hatZiel, kern.speicher.eintraege.isEmpty {
                zustand.willkommenOffen = true
            }
        }
        // Morgens, wenn das Band das Aufstehen noch nicht bemerkt hat: einmal fragen statt eines Dauerknopfs.
        .alert("Schon wach?", isPresented: Binding(get: { kern.band.wachFrageOffen },
                                                   set: { if !$0 { kern.band.wachFrageSpaeter() } })) {
            Button("Ja, bin wach") { Task { await kern.band.schlafBeenden() } }
            Button("Noch nicht", role: .cancel) { kern.band.wachFrageSpaeter() }
        } message: {
            Text("Das Band zeichnet noch Schlaf auf. Wenn du wach bist, schließt Scotty die Nacht ab und holt sie.")
        }
        .fullScreenCover(item: Binding(
            get: { zustand.vollbildFoto.map(VollbildFotoZiel.init) },
            set: { zustand.vollbildFoto = $0?.id })) { ziel in
            VollbildFoto(url: kern.fotoURL(fuer: ziel.id))
        }
    }
}

private struct VollbildFotoZiel: Identifiable {
    let id: String
}

private struct ZieleDerUebersicht: ViewModifier {
    func body(content: Content) -> some View {
        content.navigationDestination(for: UebersichtZustand.Ziel.self) { ziel in
            switch ziel {
            case .eintrag(let id): EintragDetail(eintragId: id)
            case .mahlzeit(let ids): MahlzeitDetail(eintragIds: ids)
            case .uebung(let name): UebungDetail(name: name)
            case .einheit(let id): EinheitDetail(einheitId: id)
            case .block(let einheit, let block): BlockDetail(einheitId: einheit, blockId: block)
            case .puls: PulsDetail()
            case .schlaf: SchlafDetail()
            case .energie: EnergieDetail()
            case .muskeln: MuskelDetail()
            case .analysen: AnalysenDetail()
            case .eintraege: EintraegeAnsicht()
            case .wecker: WeckerAnsicht()
            case .statusbilder: StatusbilderAnsicht()
            case .labor: LaborAnsicht()
            }
        }
    }
}

private extension View {
    func zieleDerUebersicht() -> some View { modifier(ZieleDerUebersicht()) }
}
