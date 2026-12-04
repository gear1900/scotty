import SwiftUI

/// Oben im Bereich Training: Vorschlag für heute bzw. morgen (übernehmen oder anpassen), die Wochenfrage ohne feste
/// Tage, und ohne Plan ein Hinweis, dass Scotty einen erstellen kann.
struct TagesVorschlagAbschnitt: View {
    @Environment(ScottyKern.self) private var kern
    @State private var zustand = UebersichtZustand.shared
    @State private var anpassen: TagesVorschlag?

    var body: some View {
        Group {
            if kern.trainingsplan == nil {
                if !AppKern.shared.istDemo { ohnePlan }
            } else {
                if kern.wocheOffen() { wochenFrage }
                if let tag = kern.vorschlagsTag() { vorschlag(tag) }
            }
        }
        .sheet(item: $anpassen) { v in
            VorschlagAnpassenAnsicht(vorschlag: v)
        }
    }

    private var ohnePlan: some View {
        Section {
            Button {
                zustand.planEinrichtung = false
                zustand.planOffen = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.title3).foregroundStyle(.tint).frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Trainingsplan erstellen lassen").font(.headline).foregroundStyle(.primary)
                        Text("Claude plant deine Woche aus deinen Zielen und schlägt dir jedes Training vor.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
        }
    }

    private var wochenFrage: some View {
        Section {
            Button {
                zustand.wocheOffen = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "calendar.badge.plus")
                        .font(.title3).foregroundStyle(.tint).frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Calendar.current.component(.weekday, from: Zeitgeber.jetzt) == 1 ? "Wann trainierst du nächste Woche?" : "Wann trainierst du diese Woche?").font(.headline).foregroundStyle(.primary)
                        Text("Leg deine \(kern.trainingsplan?.wunsch.proWoche ?? 3) Tage fest, dann steht der Plan.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func vorschlag(_ tag: Date) -> some View {
        let heute = Calendar.current.istHeute(tag)
        let v = kern.vorschlag(fuer: tag)
        // Heute übernommen: Dann zeigt „Heute geplant“ darunter den Plan mit Haken.
        if let v, !(heute && v.angenommen) {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(v.titel).font(.title2.weight(.semibold))
                        Spacer(minLength: 8)
                        if kern.planArbeitet { ProgressView() }
                        else if v.quelle == .claude { Label("Claude", systemImage: "sparkles").labelStyle(.iconOnly).foregroundStyle(.tint) }
                    }
                    if !v.hinweis.isEmpty {
                        Text(v.hinweis).font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if v.angenommen {
                        Label("Übernommen", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                    }
                }
                .padding(.vertical, 6)
                ForEach(v.uebungen) { u in
                    VorgabeZeile(name: u.uebung, werte: VorschlagAnpassenAnsicht.werte(u), grund: u.grund)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                }
                HStack(spacing: 10) {
                    if !v.angenommen, !v.uebungen.isEmpty {
                        Button {
                            kern.vorschlagUebernehmen(v)
                        } label: {
                            Text("Übernehmen").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    if !(kern.trainingsplan?.nurEMS ?? false) {
                        Button {
                            anpassen = v
                        } label: {
                            Text("Anpassen").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .controlSize(.large)
                .disabled(kern.planArbeitet)
                .padding(.vertical, 4)
            } header: {
                Text(heute ? "Vorschlag für heute" : "Vorschlag für morgen")
            } footer: {
                if let f = kern.planFehler { Text(f) }
                else if !v.angenommen, !v.uebungen.isEmpty {
                    Text("Übernommen steht er unter „Heute geplant“ und Scotty hakt ab, was du einträgst.")
                }
            }
            .task(id: v.datum + (v.quelle == .claude ? "c" : "l")) {
                await kern.vorschlagHolen(fuer: tag)
            }
        }
    }
}

/// Wochenfrage ohne feste Tage: „Wann trainierst du diese Woche?“
struct WochenFrageAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(\.dismiss) private var schliessen
    @State private var gewaehlt: Set<Int> = []
    private let woche = TrainingsplanRegeln.frageWoche(jetzt: Zeitgeber.jetzt)

    var body: some View {
        NavigationStack {
            let tage = TrainingsplanRegeln.tageDerWoche(woche, ab: Zeitgeber.jetzt)
            let soll = kern.trainingsplan?.wunsch.proWoche ?? 3
            List {
                Section {
                    ForEach(tage, id: \.self) { d in
                        let wt = Calendar.current.component(.weekday, from: d)
                        Button {
                            if gewaehlt.contains(wt) { gewaehlt.remove(wt) } else { gewaehlt.insert(wt) }
                        } label: {
                            HStack {
                                Text(d.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "de_DE"))))
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: gewaehlt.contains(wt) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(gewaehlt.contains(wt) ? Color.accentColor : Color(.tertiaryLabel))
                            }
                            .frame(minHeight: 44)
                        }
                        .tint(.primary)
                        .accessibilityAddTraits(gewaehlt.contains(wt) ? .isSelected : [])
                    }
                } header: {
                    Text("Wann trainierst du?")
                } footer: {
                    Text(gewaehlt.count == soll
                         ? "Genau wie geplant. Scotty schlägt dir an jedem dieser Tage ein Training vor."
                         : "Geplant sind \(soll)× pro Woche, gewählt \(gewaehlt.count). Geht auch, Scotty plant mit dem, was du wählst.")
                }
            }
            .navigationTitle("Deine Woche")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Später") { schliessen() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Festlegen") {
                        kern.wocheFestlegen(gewaehlt, woche: woche)
                        schliessen()
                    }
                    .disabled(gewaehlt.isEmpty)
                }
            }
            .onAppear {
                let schluessel = TrainingsplanRegeln.wochenSchluessel(woche)
                gewaehlt = Set(kern.trainingsplan?.wochen[schluessel] ?? Array(kern.einstellungen.trainingstage))
                let moeglich = Set(tage.map { Calendar.current.component(.weekday, from: $0) })
                gewaehlt.formIntersection(moeglich)
            }
        }
        .presentationDetents([.medium, .large])
    }
}
