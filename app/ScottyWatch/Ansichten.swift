import SwiftUI

/// Gewicht deutsch: „42,5“, ganze Zahlen ohne Komma.
func kgText(_ kg: Double) -> String {
    kg.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "de_DE")))
}

func vorgabeText(_ v: UhrVorgabe) -> String {
    var teile: [String] = []
    switch (v.saetze, v.wiederholungen) {
    case let (s?, w?): teile.append("\(s) × \(w)")
    case let (s?, nil): teile.append("\(s) Sätze")
    case let (nil, w?): teile.append("\(w) Wdh.")
    default: break
    }
    if let kg = v.gewichtKg { teile.append(kg == 0 ? "Körpergewicht" : "\(kgText(kg)) kg") }
    return teile.joined(separator: " · ")
}

struct WurzelAnsicht: View {
    @Environment(TrainingsAblauf.self) private var ablauf

    var body: some View {
        @Bindable var ablauf = ablauf
        Group {
            switch ablauf.phase {
            case .bereit: HeuteAnsicht()
            case .satz, .pause: TrainingAnsicht()
            case .ende: EndeAnsicht()
            }
        }
        .sheet(isPresented: $ablauf.zeigtAuswahl) { AuswahlAnsicht() }
    }
}

// MARK: Heute

struct HeuteAnsicht: View {
    @Environment(TrainingsAblauf.self) private var ablauf

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        ablauf.trainingStarten()
                    } label: {
                        Label("Training starten", systemImage: "figure.strengthtraining.traditional")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .tint(.green)
                    .listRowBackground(Color.clear)
                    .buttonStyle(.borderedProminent)
                }
                if let plan = ablauf.plan {
                    Section {
                        if let hinweis = plan.hinweis, !hinweis.isEmpty {
                            Text(hinweis).font(.footnote).foregroundStyle(.secondary)
                        }
                        ForEach(plan.uebungen) { u in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(u.name).font(.headline)
                                let t = vorgabeText(u)
                                if !t.isEmpty { Text(t).font(.footnote).foregroundStyle(.secondary) }
                            }
                        }
                    } header: {
                        Text(plan.titel ?? "Heute")
                    }
                } else {
                    Section {
                        Text("Heute steht kein Plan an. Du wählst die Übungen beim Training.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } header: {
                        Text("Freies Training")
                    }
                }
            }
            .navigationTitle("Heute")
        }
    }
}

// MARK: Training

struct TrainingAnsicht: View {
    @Environment(TrainingsAblauf.self) private var ablauf
    @State private var seite = 1

    var body: some View {
        TabView(selection: $seite) {
            SteuerungAnsicht(seite: $seite).tag(0)
            Group {
                if case .pause(let bis) = ablauf.phase {
                    PauseAnsicht(bis: bis)
                } else {
                    SatzAnsicht()
                }
            }
            .tag(1)
        }
        .tabViewStyle(.page)
    }
}

/// Live-Werte des Workouts: Puls und aktive kcal.
struct WerteZeile: View {
    @Environment(TrainingsAblauf.self) private var ablauf

    var body: some View {
        HStack(spacing: 10) {
            Label(ablauf.workout.puls.map { "\(Int($0.rounded()))" } ?? "–", systemImage: "heart.fill")
                .foregroundStyle(.red)
            Label(ablauf.workout.kcal.map { "\(Int($0.rounded()))" } ?? "–", systemImage: "flame.fill")
                .foregroundStyle(.orange)
            Spacer(minLength: 0)
        }
        .font(.system(.footnote, design: .rounded).monospacedDigit().weight(.semibold))
        .labelStyle(.titleAndIcon)
    }
}

struct SatzAnsicht: View {
    @Environment(TrainingsAblauf.self) private var ablauf
    enum Feld: Hashable { case kg, wdh }
    @FocusState private var feld: Feld?

    var body: some View {
        @Bindable var ablauf = ablauf
        VStack(alignment: .leading, spacing: 6) {
            WerteZeile()
            Text(ablauf.aktuelle?.name ?? "Übung wählen")
                .font(.headline)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Text(satzZeile).font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                wert(kgText(ablauf.gewichtKg), einheit: "kg", feld: .kg)
                    .digitalCrownRotation($ablauf.gewichtKg, from: 0, through: 500, by: ablauf.schrittKg,
                                          sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
                wert("\(Int(ablauf.wiederholungen.rounded()))", einheit: "Wdh.", feld: .wdh)
                    .digitalCrownRotation($ablauf.wiederholungen, from: 0, through: 100, by: 1,
                                          sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            }
            Button {
                ablauf.satzFertig()
            } label: {
                Text("Satz fertig").font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .disabled(ablauf.aktuelle == nil)
        }
        .padding(.horizontal, 4)
        .onAppear { if feld == nil { feld = .kg } }
    }

    private var satzZeile: String {
        if let ziel = ablauf.satzZiel { return "Satz \(ablauf.satzNummer) von \(ziel)" }
        return "Satz \(ablauf.satzNummer)"
    }

    private func wert(_ text: String, einheit: String, feld f: Feld) -> some View {
        let aktiv = feld == f
        return VStack(spacing: 0) {
            Text(text)
                .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(einheit).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.2)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(aktiv ? Color.green : .clear, lineWidth: 2))
        .focusable(true)
        .focused($feld, equals: f)
        .onTapGesture { feld = f }
        .accessibilityLabel("\(text) \(einheit)")
        .accessibilityHint("Mit der Krone verstellen")
    }
}

struct PauseAnsicht: View {
    @Environment(TrainingsAblauf.self) private var ablauf
    let bis: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { kontext in
            let rest = max(0, bis.timeIntervalSince(kontext.date))
            let anteil = min(1, rest / Double(max(1, ablauf.pauseSekunden)))
            VStack(spacing: 6) {
                WerteZeile()
                ZStack {
                    Circle().stroke(Color.cyan.opacity(0.25), lineWidth: 8)
                    Circle().trim(from: 0, to: anteil)
                        .stroke(Color.cyan, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: anteil)
                    VStack(spacing: 0) {
                        Text("Pause").font(.caption2).foregroundStyle(.secondary)
                        Text(Duration.seconds(Int(rest.rounded(.up))).formatted(.time(pattern: .minuteSecond)))
                            .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                    }
                }
                .frame(maxHeight: .infinity)
                HStack(spacing: 6) {
                    Button("−15") { ablauf.pauseAendern(um: -15) }
                    Button("Weiter") { ablauf.pauseBeenden() }.tint(.cyan)
                    Button("+15") { ablauf.pauseAendern(um: 15) }
                }
                .font(.footnote.weight(.semibold))
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 4)
        }
    }
}

/// Linke Seite im Training: Übung wechseln, Training beenden.
struct SteuerungAnsicht: View {
    @Environment(TrainingsAblauf.self) private var ablauf
    @Binding var seite: Int
    @State private var fragtEnde = false

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Button {
                    ablauf.naechsteUebung()
                    seite = 1
                } label: {
                    VStack(spacing: 2) {
                        Label("Nächste Übung", systemImage: "forward.fill").font(.headline)
                        if let n = ablauf.naechstePlanUebung {
                            Text(n.name).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                Button {
                    ablauf.zeigtAuswahl = true
                    seite = 1
                } label: {
                    Label("Übung wählen", systemImage: "list.bullet").frame(maxWidth: .infinity)
                }
                Button(role: .destructive) {
                    fragtEnde = true
                } label: {
                    Label("Training beenden", systemImage: "xmark").frame(maxWidth: .infinity)
                }
                .tint(.red)
                Text("\(ablauf.satzAnzahl) \(ablauf.satzAnzahl == 1 ? "Satz" : "Sätze") gespeichert")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .confirmationDialog("Training beenden?", isPresented: $fragtEnde, titleVisibility: .visible) {
            Button("Beenden und speichern") { Task { await ablauf.trainingBeenden() } }
            Button("Weiter trainieren", role: .cancel) {}
        }
    }
}

// MARK: Auswahl

struct AuswahlAnsicht: View {
    @Environment(TrainingsAblauf.self) private var ablauf

    var body: some View {
        NavigationStack {
            List {
                let offen = ablauf.offenePlanUebungen
                if !offen.isEmpty {
                    Section("Plan") {
                        ForEach(offen) { zeile($0) }
                    }
                }
                Section("Alle Übungen") {
                    ForEach(ablauf.alleUebungen) { zeile($0) }
                }
            }
            .navigationTitle("Übung")
        }
    }

    private func zeile(_ v: UhrVorgabe) -> some View {
        Button {
            ablauf.waehle(v)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(v.name).font(.headline)
                let t = vorgabeText(v)
                if !t.isEmpty { Text(t).font(.footnote).foregroundStyle(.secondary) }
            }
        }
    }
}

// MARK: Ende

struct EndeAnsicht: View {
    @Environment(TrainingsAblauf.self) private var ablauf

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Gut gemacht!").font(.title3.weight(.semibold))
                if let t = ablauf.fertig {
                    zeile("clock", .yellow, Duration.seconds(max(0, t.ende.timeIntervalSince(t.beginn)))
                        .formatted(.time(pattern: .hourMinuteSecond)))
                    zeile("dumbbell.fill", .green, "\(t.uebungen.count) Übungen · \(t.satzAnzahl) Sätze")
                    if let k = t.kcal { zeile("flame.fill", .orange, "\(Int(k.rounded())) kcal aktiv") }
                    if let p = t.pulsMittel { zeile("heart.fill", .red, "Ø \(Int(p.rounded())) Puls") }
                    Text(status(t)).font(.footnote).foregroundStyle(.secondary)
                }
                Button("Fertig") { ablauf.zurueckZumStart() }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
            }
            .padding(.horizontal, 4)
        }
    }

    private func zeile(_ symbol: String, _ farbe: Color, _ text: String) -> some View {
        Label {
            Text(text).font(.body.monospacedDigit())
        } icon: {
            Image(systemName: symbol).foregroundStyle(farbe)
        }
    }

    private func status(_ t: WatchTraining) -> String {
        var s: [String] = []
        s.append(t.inHealth ? "In Apple Health gespeichert." : "Nicht in Apple Health gespeichert.")
        if t.uebungen.isEmpty {
            s.append("Keine Sätze, darum nichts fürs iPhone.")
        } else {
            s.append("Die Sätze gehen an Scotty auf deinem iPhone, auch wenn es gerade nicht in der Nähe ist.")
        }
        return s.joined(separator: " ")
    }
}
