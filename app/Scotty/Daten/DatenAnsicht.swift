import SwiftUI

/// Ich › Daten und KI: Auswertung, Tresor, Erinnerungen, Mengenabfrage, Vorschläge einer eigenen KI.
/// Vertrag 1.28 (Consumer-Fassung).
struct DatenAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    /// Nur Demo `tresor`: die Tresor-Seite gleich aufschlagen.
    @State private var demoTresor = false

    var body: some View {
        @Bindable var einstellungen = kern.einstellungen
        let art = kern.betriebsart
        Form {
            Section {
                LabeledContent("Auswertung") { Text("auf diesem iPhone") }
                if let erzeugt = kern.standLeser.stand?.erzeugt {
                    LabeledContent("Zuletzt ausgewertet") { Text(Formate.imSatz(erzeugt)) }
                }
                if kern.geraetArbeitet {
                    LabeledContent("Gerade") { ProgressView() }
                }
            } footer: {
                Text("Scotty wertet auf diesem iPhone aus, mit Apples Sprachmodell auf dem Gerät. Ohne Konto, ohne eigenen Server. Nährwerte kommen aus Etikett, Strichcode (Open Food Facts) und einer Nährwerttabelle. Was Claude dafür bekommt, steht unten.")
            }

            ClaudeAbschnitt()

            HealthSchreibenAbschnitt()

            Section {
                NavigationLink {
                    tresorSeite
                } label: {
                    LabeledContent("Tresor") { Text(art == .tresor ? "an" : "aus") }
                }
            } footer: {
                Text("Verschlüsselte Kopie in einem Ordner deiner Wahl. Für Sicherung, ein zweites iPhone oder eine eigene KI.")
            }

            if !kern.offeneVorschlaege.isEmpty {
                Section("Vorschläge deiner KI") {
                    ForEach(kern.offeneVorschlaege, id: \.eintragId) { v in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(v.ergebnis ?? "Neue Werte für einen Eintrag")
                            if let e = kern.speicher.eintrag(v.eintragId) {
                                Text(Formate.imSatz(e.aufgenommen)).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button("Alle übernehmen") { kern.vorschlaegeAnnehmen(kern.offeneVorschlaege.map(\.eintragId)) }
                }
            }

            Section {
                Toggle("Erinnerungen", isOn: Binding(get: { kern.einstellungen.erinnerungenAn },
                                                     set: { kern.erinnerungenSchalten($0) }))
                Toggle("Menge nach dem Essensfoto bestätigen", isOn: $einstellungen.mengeFragen)
            } footer: {
                Text("Erinnerungen kommen als Mitteilung, zum Beispiel ans Trinken am Nachmittag, und um 20:30 ein kurzer Abendbericht. Höchstens wenige am Tag.")
            }

            AllesLoeschenAbschnitt()
        }
        .navigationTitle("Daten und KI")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $demoTresor) { tresorSeite }
        .task {
            guard UebersichtZustand.shared.demoTresorOffen else { return }
            UebersichtZustand.shared.demoTresorOffen = false
            try? await Task.sleep(for: .milliseconds(700))
            demoTresor = true
        }
    }

    private var tresorSeite: some View {
        @Bindable var einstellungen = kern.einstellungen
        return TresorAnsicht(
            aktiv: Binding(get: { kern.betriebsart == .tresor },
                           set: { kern.einstellungen.betriebsart = $0 ? .tresor : .allein
                                  if $0 { kern.consumerAnstossen() } }),
            zugestimmt: $einstellungen.tresorZugestimmt,
            immerUebernehmen: Binding(get: { kern.einstellungen.immerUebernehmen },
                                      set: { kern.einstellungen.immerUebernehmen = $0
                                             kern.consumerAnstossen() }),
            ordnerName: kern.demoZiel != nil ? "Scotty-Tresor" : TresorSpiegel.gemerkterOrdnerName,
            zuletztGespiegelt: kern.tresorZuletzt,
            fehler: kern.tresorFehler,
            neuerSchluessel: { try await kern.tresorNeuerSchluessel() },
            spiegelnJetzt: { await kern.tresorSpiegelnJetzt() },
            wiederherstellen: { ordner, schluessel, fortschritt in
                try await kern.tresorWiederherstellenVorbereiten(ordner: ordner, schluessel: schluessel,
                                                                 fortschritt: fortschritt)
            },
            weiterfuehren: { ordner, schluessel in
                try TresorSchluessel.speichern(schluessel)
                try TresorSpiegel.ordnerMerken(ordner)
                kern.einstellungen.tresorZugestimmt = true
                kern.einstellungen.betriebsart = .tresor
            },
            letzteWiederherstellung: UserDefaults.standard.string(forKey: TresorWiederherstellung.ergebnisSchluessel))
    }
}

/// Ich › Daten und KI › Apple Health: Essen, Getränke, Gewicht, Körperfett und Band-Schritte dorthin schreiben (Standard aus).
private struct HealthSchreibenAbschnitt: View {
    @Environment(ScottyKern.self) private var kern
    @State private var keineFreigabe = false

    var body: some View {
        Section {
            Toggle("In Apple Health schreiben", isOn: Binding(
                get: { kern.einstellungen.healthSchreiben },
                set: { an in
                    guard an else { kern.einstellungen.healthSchreiben = false; return }
                    Task { keineFreigabe = !(await kern.healthSchreibenEinschalten()) }
                }))
            .disabled(!kern.gesundheit.kannSchreiben)
            if keineFreigabe {
                Label("Apple Health hat das Schreiben nicht erlaubt. Du kannst es in Health › Teilen › Apps › Scotty freigeben.",
                      systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(.orange)
            }
        } header: {
            Text("Apple Health")
        } footer: {
            Text(kern.gesundheit.kannSchreiben
                 ? "Scotty schreibt jede Mahlzeit und jedes Getränk als Essen (Energie, Eiweiß, Kohlenhydrate, Fett, Koffein, bei Wasser und Tee auch Wasser) sowie Gewicht und Körperfett von deiner Waage und die Schritte deines Bands in Fünf-Minuten-Stücken. Damit Health die Band-Schritte vor denen des iPhones nimmt: Health › Durchsuchen › Aktivität › Schritte › Datenquellen und Zugriff › Bearbeiten, Scotty nach oben ziehen. Wo das Band nichts zählte (abgelegt), nimmt Health das iPhone. Ändern oder Löschen in Scotty zieht in Health nach. Scotty fasst nur an, was es selbst geschrieben hat, und schreibt keine Werte zurück, die aus Health kommen. Schreibt deine Waagen-App schon nach Health, lass das dort aus, sonst steht dein Gewicht doppelt drin."
                 : "Geht nur auf einem echten iPhone mit Apple Health.")
        }
    }
}

/// Ich › Daten und KI › Kontrolle durch Claude: an/aus mit Einwilligung, Stand und letzter Fehler.
private struct ClaudeAbschnitt: View {
    @Environment(ScottyKern.self) private var kern
    @State private var fragen = false

    var body: some View {
        Section {
            Toggle("Jedes Foto von Claude prüfen", isOn: Binding(
                get: { kern.einstellungen.claudePruefen },
                set: { an in
                    if an, !kern.einstellungen.claudeZugestimmt { fragen = true; return }
                    kern.einstellungen.claudePruefen = an
                    if an { kern.consumerAnstossen() }
                }))
            .disabled(kern.claudeDienst == nil)
            if kern.claudeArbeitet {
                LabeledContent("Gerade") { ProgressView() }
            }
            if kern.claudeAktiv, let f = kern.claudeLetzterFehler {
                Label("Zuletzt nicht erreicht: \(f.prefix(120))", systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(.orange)
            }
        } header: {
            Text("Kontrolle durch Claude")
        } footer: {
            Text(kern.claudeHinweis
                 ?? "Das iPhone rechnet sofort, danach prüft Claude jedes Essens- und Getränkefoto und jeden Essenseintrag. Claudes Wert gilt, der des iPhones bleibt gespeichert. Produkte, die Scotty schon einmal über Strichcode oder Etikett erkannt hat, erkennt Claude wieder, samt Packungsgröße. Ein Ausrufezeichen gibt es nur, wenn Claude sich ganz unsicher ist. Foto, Notiz, Uhrzeit und die Namen deiner schon erkannten Produkte gehen dafür an Anthropic.")
        }
        .alert("Fotos von Claude prüfen lassen?", isPresented: $fragen) {
            Button("Zustimmen und einschalten") {
                kern.einstellungen.claudeZugestimmt = true
                kern.einstellungen.claudePruefen = true
                kern.consumerAnstossen()
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Scotty schickt jedes Essens- und Getränkefoto mit deiner Notiz, der Uhrzeit und den Namen der Produkte, die es bei dir schon erkannt hat, an Claude von Anthropic. Anthropic wertet es aus und schickt Nährwerte zurück. Gesundheits-, Labor- und Körperwerte bleiben auf dem iPhone. Du kannst es jederzeit ausschalten.")
        }
    }
}
