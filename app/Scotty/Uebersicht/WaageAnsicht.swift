import SwiftUI

/// Die Körperfettwaage: koppeln, live mitwiegen, Messungen ansehen. Scotty spricht direkt mit der Waage, die
/// Renpho-App braucht es nicht.
struct WaageAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @State private var vergessenFragen = false
    @State private var rohOffen = false

    var body: some View {
        let w = kern.waage
        Form {
            if w.gekoppelt {
                jetztAbschnitt(w)
                if let m = w.letzte { letzteAbschnitt(m) }
                verlaufAbschnitt(w)
                technikAbschnitt(w)
            } else {
                koppelnAbschnitt(w)
            }
        }
        .navigationTitle("Waage")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.success, trigger: w.messungen.count)
        .onDisappear { w.sucheBeenden() }
        .confirmationDialog("Waage vergessen?", isPresented: $vergessenFragen, titleVisibility: .visible) {
            Button("Waage vergessen", role: .destructive) { w.vergessen() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Scotty verbindet sich dann nicht mehr mit der Waage. Die Messungen bleiben.")
        }
    }

    // MARK: Koppeln

    @ViewBuilder
    private func koppelnAbschnitt(_ w: Waage) -> some View {
        Section {
            if w.suchtGerade {
                if w.funde.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Suche … Tipp kurz auf die Waage, damit sie aufwacht.")
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44)
                }
                ForEach(w.funde) { f in
                    Button { w.koppeln(f) } label: {
                        HStack {
                            Image(systemName: f.passend ? "scalemass.fill" : "dot.radiowaves.left.and.right")
                                .foregroundStyle(f.passend ? Color.accentColor : Color.secondary)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.name).foregroundStyle(.primary)
                                if f.passend { Text("sieht nach deiner Waage aus").font(.footnote).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            Text("Koppeln").foregroundStyle(Color.accentColor)
                        }
                        .frame(minHeight: 44)
                    }
                }
                Button("Suche beenden") { w.sucheBeenden() }
            } else {
                Button {
                    w.sucheStarten()
                } label: {
                    Label("Waage suchen und koppeln", systemImage: "magnifyingglass")
                        .frame(minHeight: 44)
                }
            }
        } header: {
            Text("Waage koppeln")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Für die Renpho MorphoScan. Waage einschalten oder kurz antippen, dann suchen. Nicht zusätzlich mit der Renpho-App koppeln: Die Waage spricht immer nur mit einem Handy.")
                if let h = w.hinweis { Text(h).foregroundStyle(.red) }
                verbindungsHinweis(w)
            }
        }
    }

    // MARK: Gekoppelt

    @ViewBuilder
    private func jetztAbschnitt(_ w: Waage) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                if let kg = w.liveKg {
                    Text("Wiegt …").font(.subheadline).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(Zahlformat.fest(kg, stellen: 1))
                            .font(.system(size: 56, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("kg").font(.title2).foregroundStyle(.secondary)
                    }
                    Text("Stehen bleiben und die Griffe halten, bis die Messung fertig ist.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text(Self.zustandText(w)).font(.headline)
                    Text(w.verbindung == .verbunden
                         ? "Stell dich barfuß drauf und halte die Griffe."
                         : "Steig einfach drauf. Scotty verbindet sich von selbst, auch wenn die App im Hintergrund ist.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
            .animation(.default, value: w.liveKg)
        } header: {
            Text(w.name ?? "Waage")
        } footer: {
            verbindungsHinweis(w)
        }
    }

    @ViewBuilder
    private func letzteAbschnitt(_ m: WaagenMessung) -> some View {
        Section {
            LabeledContent("Gewicht", value: "\(Zahlformat.fest(m.gewichtKg, stellen: 1)) kg")
            if let f = m.koerperfettWaage {
                LabeledContent("Körperfett (Waage)", value: "\(Zahlformat.fest(f, stellen: 1)) %")
            }
            if let ffm = m.magermasseKg {
                LabeledContent("Magermasse (aus Gewicht und Körperfett)", value: "\(Zahlformat.fest(ffm, stellen: 1)) kg")
            }
            if let s = m.skelettmuskelProzent {
                LabeledContent("Skelettmuskel (Waage)", value: "\(Zahlformat.fest(s, stellen: 1)) %")
            }
            if let v = m.viszeralfett {
                LabeledContent("Viszeralfett (Waage)", value: "\(v)")
            }
            if let r = m.impedanz20 {
                LabeledContent("Widerstand 20 kHz", value: Self.ohm(r))
            }
            if let r = m.impedanz100 {
                LabeledContent("Widerstand 100 kHz", value: Self.ohm(r))
            }
        } header: {
            Text("Letzte Messung · \(m.zeit.formatted(date: .abbreviated, time: .shortened))")
        } footer: {
            if m.impedanz20 == nil {
                Text("Die Waage hat nur das Gewicht gemeldet. Die Körperwerte kommen etwa 15 Sekunden nach dem Gewicht – barfuß stehen bleiben und die Griffe halten, bis sie da sind.")
            } else {
                Text("Körperfett ist eine grobe Schätzung aus den Widerständen. Brauchbar ist der Verlauf, nicht der einzelne Wert. Reihenfolge der Widerstände: Rumpf, linker Arm, rechter Arm, linkes Bein, rechtes Bein.")
            }
        }
    }

    @ViewBuilder
    private func verlaufAbschnitt(_ w: Waage) -> some View {
        if w.messungen.count > 1 {
            Section("Messungen") {
                ForEach(w.messungen.reversed().prefix(30)) { m in
                    HStack {
                        Text(m.zeit.formatted(date: .abbreviated, time: .shortened))
                        Spacer()
                        if let f = m.koerperfett {
                            Text("\(Zahlformat.fest(f, stellen: 1)) %").foregroundStyle(.secondary).monospacedDigit()
                        }
                        Text("\(Zahlformat.fest(m.gewichtKg, stellen: 1)) kg").monospacedDigit()
                    }
                    .swipeActions { Button("Löschen", role: .destructive) { w.loeschen(m) } }
                }
            }
        }
    }

    @ViewBuilder
    private func technikAbschnitt(_ w: Waage) -> some View {
        Section {
            if Funktionen.waagenRohdaten {
                DisclosureGroup("Rohdaten (\(w.roh.count))", isExpanded: $rohOffen) {
                    if w.roh.isEmpty {
                        Text("Noch nichts empfangen.").foregroundStyle(.secondary)
                    }
                    ForEach(Array(w.roh.reversed().enumerated()), id: \.offset) { _, zeile in
                        Text(zeile).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }
            }
            Button("Waage vergessen", role: .destructive) { vergessenFragen = true }
        } header: {
            Text(Funktionen.waagenRohdaten ? "Technik" : "Waage")
        } footer: {
            if Funktionen.waagenRohdaten { Text("Die Pakete der Waage bleiben auf deinem iPhone.") }
        }
    }

    // MARK: Hilfen

    @ViewBuilder
    private func verbindungsHinweis(_ w: Waage) -> some View {
        switch w.verbindung {
        case .bluetoothAus: Text("Bluetooth ist aus.").foregroundStyle(.red)
        case .keineErlaubnis: Text("Scotty darf Bluetooth nicht nutzen. Erlauben unter Einstellungen › Scotty › Bluetooth.").foregroundStyle(.red)
        default: EmptyView()
        }
    }

    static func zustandText(_ w: Waage) -> String {
        switch w.verbindung {
        case .verbunden: "Verbunden"
        case .wartet: "Wartet auf die Waage"
        case .bluetoothAus: "Bluetooth aus"
        case .keineErlaubnis: "Keine Bluetooth-Erlaubnis"
        case .nichtGekoppelt: "Nicht gekoppelt"
        }
    }

    static func kurz(_ w: Waage) -> String {
        guard w.gekoppelt else { return "nicht gekoppelt" }
        if let m = w.letzte { return "\(Zahlformat.fest(m.gewichtKg, stellen: 1)) kg · \(Formate.tagKurz(m.zeit))" }
        return w.verbindung == .verbunden ? "verbunden" : "gekoppelt"
    }

    static func ohm(_ r: [Double]) -> String {
        r.map { Zahlformat.ganz($0) }.joined(separator: " · ") + " Ω"
    }
}
