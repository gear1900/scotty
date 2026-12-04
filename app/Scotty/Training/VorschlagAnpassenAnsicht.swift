import SwiftUI

/// Tagesvorschlag anpassen: Sätze, Wiederholungen und Gewicht ändern, Übungen entfernen, verschieben, hinzufügen,
/// oder Claude einen Wunsch für heute sagen („nur 30 Minuten“, „Schulter tut weh“) und neu vorschlagen lassen.
struct VorschlagAnpassenAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(\.dismiss) private var schliessen
    @State var vorschlag: TagesVorschlag
    @State private var wunsch = ""
    @State private var hinzufuegen = false

    var body: some View {
        NavigationStack {
            List {
                if kern.claudePlantAktiv {
                    Section {
                        TextField("z. B. nur 30 Minuten, Schulter schonen, mehr Bauch", text: $wunsch, axis: .vertical)
                            .lineLimit(1...3)
                        Button {
                            Task { await neuVorschlagen() }
                        } label: {
                            HStack {
                                Label("Neu vorschlagen", systemImage: "sparkles")
                                if kern.planArbeitet { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(wunsch.trimmingCharacters(in: .whitespaces).isEmpty || kern.planArbeitet)
                    } header: {
                        Text("Wunsch an Claude")
                    } footer: {
                        if let f = kern.planFehler { Text(f) }
                    }
                }

                Section {
                    ForEach($vorschlag.uebungen) { $u in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(u.uebung).font(.body.weight(.medium))
                            Stepper(value: $u.saetze, in: 1...10) { Text("\(u.saetze) Sätze").monospacedDigit() }
                            Stepper(value: $u.wiederholungen, in: 1...50) { Text("\(u.wiederholungen) Wiederholungen").monospacedDigit() }
                            HStack {
                                Text("Gewicht")
                                Spacer()
                                TextField("ohne", value: $u.gewichtKg, format: .number.precision(.fractionLength(0...1)))
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(maxWidth: 90)
                                Text("kg").foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { vorschlag.uebungen.remove(atOffsets: $0) }
                    .onMove { vorschlag.uebungen.move(fromOffsets: $0, toOffset: $1) }
                    Button {
                        hinzufuegen = true
                    } label: {
                        Label("Übung hinzufügen", systemImage: "plus")
                    }
                } header: {
                    Text(vorschlag.titel)
                } footer: {
                    Text("Wischen zum Entfernen, halten und ziehen zum Verschieben.")
                }
            }
            .navigationTitle("Anpassen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { schliessen() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen") {
                        var v = vorschlag
                        if v != kern.trainingsplan?.vorschlaege[v.datum] { v.quelle = .eigen }
                        kern.vorschlagUebernehmen(v)
                        schliessen()
                    }
                    .disabled(vorschlag.uebungen.isEmpty || kern.planArbeitet)
                }
            }
            .sheet(isPresented: $hinzufuegen) {
                UebungWaehlen(vorhanden: Set(vorschlag.uebungen.map(\.uebung))) { name in
                    let s = vorschlag.uebungen.first?.saetze ?? 3
                    let w = vorschlag.uebungen.first?.wiederholungen ?? 10
                    let letzte = kern.standLeser.stand?.training.uebungen.first { $0.uebung == name }?.letzte?.saetze
                    vorschlag.uebungen.append(VorschlagUebung(uebung: name, saetze: s, wiederholungen: w,
                                                              gewichtKg: letzte?.compactMap(\.gewichtKg).max(),
                                                              grund: "Von dir hinzugefügt."))
                }
            }
        }
    }

    private func neuVorschlagen() async {
        guard let tag = VertragsZeit.tag(vorschlag.datum) else { return }
        await kern.vorschlagHolen(fuer: tag, wunsch: wunsch)
        if let neu = kern.trainingsplan?.vorschlaege[vorschlag.datum] {
            vorschlag = neu
            wunsch = ""
        }
    }

    /// „3 × 10 · 40 kg“.
    static func werte(_ u: VorschlagUebung) -> String {
        let kg = u.gewichtKg.flatMap { $0 > 0 ? " · \(Zahlformat.gewicht($0)) kg" : nil } ?? ""
        return "\(u.saetze) × \(u.wiederholungen)\(kg)"
    }
}

/// Übung aus dem Katalog wählen, mit Suche.
private struct UebungWaehlen: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(\.dismiss) private var schliessen
    let vorhanden: Set<String>
    let gewaehlt: (String) -> Void
    @State private var suche = ""

    var body: some View {
        NavigationStack {
            let alle = kern.uebungsKatalog.filter { !vorhanden.contains($0) }
            let treffer = suche.isEmpty ? alle : alle.filter { $0.localizedCaseInsensitiveContains(suche) }
            List(treffer, id: \.self) { name in
                Button(name) {
                    gewaehlt(name)
                    schliessen()
                }
                .foregroundStyle(.primary)
            }
            .searchable(text: $suche, prompt: "Übung suchen")
            .navigationTitle("Übung hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { schliessen() } } }
        }
    }
}
