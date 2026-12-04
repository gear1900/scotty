import SwiftUI

/// „Soll Scotty dir einen Trainingsplan erstellen?“ – in der Einrichtung nach Training und Geräte, sonst unter
/// Ich › Training und auf der Seite Training. Ohne Plan die Fragen, mit Plan die Übersicht (Split, Einheiten, Gründe).
struct TrainingsplanAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(\.dismiss) private var schliessen
    /// In der Einrichtung: „Später“ statt „Schließen“, eigener Kopf.
    var einrichtung = false

    @State private var wunsch = TrainingsWunsch()
    @State private var neuPlanen = false
    @State private var zustimmungFragen = false
    @State private var loeschenFragen = false

    private static let tage: [(nummer: Int, kurz: String)] = Wochentage.reihenfolge.map { ($0, Wochentage.kurz($0)) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button(einrichtung && kern.trainingsplan == nil ? "Später" : "Schließen") { schliessen() }
                    .disabled(kern.planArbeitet)
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 20)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if kern.planArbeitet, kern.trainingsplan == nil || neuPlanen {
                            arbeitet
                        } else if let plan = kern.trainingsplan, !neuPlanen {
                            uebersicht(plan)
                        } else {
                            fragen
                        }
                        if UebersichtZustand.shared.demoUnten { DemoUntenMarke() }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                .task {
                    // Demo `plan-fragen`: unten aufschlagen.
                    guard UebersichtZustand.shared.demoUnten else { return }
                    for _ in 0..<3 {
                        try? await Task.sleep(for: .milliseconds(500))
                        proxy.scrollTo(DemoUntenMarke.kennung, anchor: .bottom)
                    }
                }
            }
            unten
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear(perform: vorbelegen)
        .alert("Trainingsplan von Claude erstellen lassen?", isPresented: $zustimmungFragen) {
            Button("Zustimmen und planen") {
                kern.einstellungen.claudePlanZugestimmt = true
                erstellen(mitClaude: true)
            }
            Button("Ohne Claude (Grundplan)") { erstellen(mitClaude: false) }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Scotty schickt deine Ziele, Geschlecht, Alter, Größe, Gewicht, deine Antworten hier und deine letzten Trainings an Claude von Anthropic. Claude plant daraus deine Woche und später die einzelnen Tage. Essen, Schlaf, Labor- und Gesundheitswerte bleiben auf dem iPhone. Du kannst den Plan jederzeit löschen.")
        }
        .confirmationDialog("Plan löschen?", isPresented: $loeschenFragen, titleVisibility: .visible) {
            Button("Plan löschen", role: .destructive) { kern.planLoeschen() }
        } message: {
            Text("Deine Trainings bleiben, nur der Plan und die Vorschläge verschwinden.")
        }
    }

    // MARK: Fragen

    @ViewBuilder
    private var fragen: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Soll Scotty dir einen Trainingsplan erstellen?")
                .font(.largeTitle.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
            Text("Aus deinen Zielen und ein paar Antworten plant Claude deine Woche. An jedem Trainingstag bekommst du einen Vorschlag mit einem kurzen Grund je Übung, den du übernimmst oder anpasst.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !kern.einstellungen.profil.zielTitel.isEmpty {
                Label("Deine Ziele: " + kern.einstellungen.profil.zielTitel.joined(separator: ", "), systemImage: "target")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
        }
        .padding(.top, 8)

        gruppe("Wo trainierst du?") {
            ForEach(TrainingsWunsch.Art.allCases, id: \.self) { a in
                WahlZeile(titel: a.titel, text: a.text, gewaehlt: wunsch.art == a, rund: true) { wunsch.art = a }
            }
        }

        if wunsch.art != .ems {
            gruppe("Wie viel Erfahrung hast du?") {
                Picker("Erfahrung", selection: $wunsch.erfahrung) {
                    ForEach(TrainingsWunsch.Erfahrung.allCases, id: \.self) { Text($0.titel).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            gruppe("Wie hart soll es sein?") {
                ForEach(TrainingsWunsch.Intensitaet.allCases, id: \.self) { i in
                    WahlZeile(titel: i.titel, text: i.text, gewaehlt: wunsch.intensitaet == i, rund: true) { wunsch.intensitaet = i }
                }
            }
            gruppe("Wie lange pro Training?") {
                Picker("Dauer", selection: $wunsch.minuten) {
                    ForEach([30, 45, 60, 90], id: \.self) { Text("\($0) min").tag($0) }
                }
                .pickerStyle(.segmented)
            }
        }

        gruppe("Wann trainierst du?") {
            Picker("Tage", selection: $wunsch.festeTage) {
                Text("Feste Tage").tag(true)
                Text("Jede Woche neu").tag(false)
            }
            .pickerStyle(.segmented)
            if wunsch.festeTage {
                tageWahl
                Text(kern.einstellungen.trainingstage.isEmpty
                     ? "Tipp die Tage an, an denen du meistens trainierst."
                     : "\(kern.einstellungen.trainingstage.count)× pro Woche. Mindestens ein Tag Pause dazwischen tut gut.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
            } else {
                Stepper(value: $wunsch.proWoche, in: 1...6) {
                    Text("\(wunsch.proWoche)× pro Woche").monospacedDigit()
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .karte()
                Text("Scotty fragt dich sonntags um 18:30, an welchen Tagen du in der kommenden Woche trainierst. So steht es fest, bevor die Woche losgeht.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
        }

        gruppe("Worauf soll Scotty achten?") {
            TextField("z. B. Knie schonen, Fokus Klimmzug, kein Kreuzheben", text: $wunsch.hinweis, axis: .vertical)
                .lineLimit(2...4)
                .padding(14)
                .karte()
            Text("Freiwillig. Verletzungen, Lieblingsübungen, was du nicht magst.")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
        }

        if let hinweis = kern.claudePlanHinweis {
            Label(hinweis, systemImage: "info.circle")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var tageWahl: some View {
        @Bindable var e = kern.einstellungen
        return HStack(spacing: 6) {
            ForEach(Self.tage, id: \.nummer) { t in
                let an = e.trainingstage.contains(t.nummer)
                Button {
                    if an { e.trainingstage.remove(t.nummer) } else { e.trainingstage.insert(t.nummer) }
                } label: {
                    Text(t.kurz)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(an ? Color(.systemBackground) : Color.primary)
                        .background(Circle().fill(an ? Color.accentColor : Color(.tertiarySystemFill)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.kurz)
                .accessibilityAddTraits(an ? .isSelected : [])
            }
        }
        .padding(12)
        .karte()
    }

    private var arbeitet: some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large)
            Text("Claude plant deine Woche …").font(.headline)
            Text("Das dauert meist eine halbe Minute.").font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 120)
    }

    // MARK: Übersicht

    @ViewBuilder
    private func uebersicht(_ plan: Trainingsplan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(plan.quelle == .claude ? "Dein Plan von Claude" : "Dein Grundplan")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
            Text(plan.name)
                .font(.largeTitle.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
            Text(plan.erklaerung)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(tageText(plan))
                .font(.footnote).foregroundStyle(.secondary).padding(.top, 2)
        }
        .padding(.top, 8)
        if let f = kern.planFehler {
            Label(f, systemImage: "exclamationmark.triangle")
                .font(.footnote).foregroundStyle(.orange)
        }
        ForEach(Array(plan.einheiten.enumerated()), id: \.offset) { i, e in
            VStack(alignment: .leading, spacing: 10) {
                Text(plan.einheiten.count > 1 ? "Einheit \(i + 1)" : "Einheit")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 4)
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(e.titel).font(.title3.weight(.semibold))
                        if !e.fokus.isEmpty { Text(e.fokus).font(.subheadline).foregroundStyle(.secondary) }
                    }
                    .padding(16)
                    ForEach(e.uebungen) { u in
                        Divider().padding(.leading, 16)
                        VorgabeZeile(name: u.uebung, werte: "\(u.saetze) × \(u.wiederholungen)", grund: u.grund)
                    }
                }
                .karte()
            }
        }
        Text(plan.quelle == .claude
             ? "An jedem Trainingstag passt Claude die Einheit an dein letztes Training an: mehr Gewicht, wenn alles geklappt hat."
             : "An jedem Trainingstag steigert Scotty das Gewicht, sobald du alle Sätze geschafft hast.")
            .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
        Button("Plan löschen", role: .destructive) { loeschenFragen = true }
            .font(.subheadline)
            .padding(.horizontal, 4)
    }

    private func tageText(_ plan: Trainingsplan) -> String {
        if plan.wunsch.festeTage {
            return "Trainingstage: \(kern.einstellungen.trainingstageText) um \(IchAnsicht.uhrzeit(kern.einstellungen.trainingsbeginnMinuten)) Uhr"
        }
        return "\(plan.wunsch.proWoche)× pro Woche, die Tage legst du sonntags fest"
    }

    // MARK: Unten

    @ViewBuilder
    private var unten: some View {
        if kern.planArbeitet, kern.trainingsplan == nil || neuPlanen {
            EmptyView()
        } else if kern.trainingsplan != nil, !neuPlanen {
            VStack(spacing: 10) {
                Button(einrichtung ? "Fertig" : "Passt so") { schliessen() }
                    .buttonStyle(AkzentKnopfStil(volleBreite: true, hoehe: 52))
                Button("Neu planen") {
                    vorbelegen()
                    neuPlanen = true
                }
                .font(.body.weight(.medium))
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12)
        } else {
            Button(kern.trainingsplan == nil ? "Plan erstellen" : "Neu planen") { planenTippen() }
                .buttonStyle(AkzentKnopfStil(volleBreite: true, hoehe: 52))
                .disabled(wunsch.festeTage && kern.einstellungen.trainingstage.isEmpty)
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12)
        }
    }

    // MARK: Ablauf

    private func vorbelegen() {
        if let p = kern.trainingsplan { wunsch = p.wunsch; return }
        let p = kern.einstellungen.profil
        if p.hauptziel == .aufbauen { wunsch.intensitaet = .mittel }
        if !kern.einstellungen.trainingstage.isEmpty { wunsch.proWoche = kern.einstellungen.trainingstage.count }
    }

    private func planenTippen() {
        if kern.claudePlaner != nil, !kern.einstellungen.claudePlanZugestimmt {
            zustimmungFragen = true
        } else {
            erstellen(mitClaude: kern.claudePlaner != nil)
        }
    }

    private func erstellen(mitClaude: Bool) {
        var w = wunsch
        if w.festeTage { w.proWoche = max(1, kern.einstellungen.trainingstage.count) }
        if w.art == .ems { w.minuten = 20 }
        Task {
            // Für Vorschlag und Sonntagsfrage braucht Scotty Mitteilungen; einmal fragen, wenn noch nie gefragt.
            if await ErinnerungsPlaner.shared.erlaubnisStatus() == .notDetermined {
                _ = await ErinnerungsPlaner.shared.erlaubnisAnfragen()
            }
            await kern.planErstellen(w, mitClaude: mitClaude)
            neuPlanen = false
        }
    }

    private func gruppe<Inhalt: View>(_ titel: String, @ViewBuilder inhalt: () -> Inhalt) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(titel)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            inhalt()
        }
    }
}

/// Eine Übung mit Werten und dem Grund darunter.
struct VorgabeZeile: View {
    let name: String
    let werte: String
    let grund: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.body.weight(.medium))
                Spacer(minLength: 8)
                Text(werte).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            if !grund.isEmpty {
                Text(grund)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}
