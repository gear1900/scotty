import SwiftUI

/// Abends schnell durchsehen, wo Claude ganz unsicher war: ein Foto je Seite, wischen zum nächsten. „Passt“ nimmt das
/// Ausrufezeichen weg; eine Notiz geht zusammen mit dem Foto noch einmal an Claude. Mehr gibt es nicht zu tun.
struct ClaudeDurchsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(\.dismiss) private var dismiss
    /// Beim Öffnen festgehalten, damit die Seiten nicht springen, wenn eins erledigt ist.
    let eintragIds: [String]
    @State private var seite = 0
    @State private var erledigt: Set<String> = []

    var body: some View {
        NavigationStack {
            TabView(selection: $seite) {
                ForEach(Array(eintragIds.enumerated()), id: \.element) { i, id in
                    ClaudeDurchsichtSeite(eintragId: id, erledigt: erledigt.contains(id)) {
                        erledigt.insert(id)
                        weiter(nach: i)
                    }
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            .background(Color(.systemGroupedBackground))
            .navigationTitle(eintragIds.count == 1 ? "Ein Foto prüfen" : "Foto \(seite + 1) von \(eintragIds.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
            }
        }
    }

    private func weiter(nach i: Int) {
        if let n = eintragIds.indices.first(where: { $0 > i && !erledigt.contains(eintragIds[$0]) })
            ?? eintragIds.indices.first(where: { !erledigt.contains(eintragIds[$0]) }) {
            withAnimation { seite = n }
        } else {
            dismiss()
        }
    }
}

private struct ClaudeDurchsichtSeite: View {
    @Environment(ScottyKern.self) private var kern
    let eintragId: String
    let erledigt: Bool
    let fertig: () -> Void
    @State private var notiz = ""
    @State private var fehler: String?
    @FocusState private var tippt: Bool

    var body: some View {
        let a = kern.geraetErgebnisse[eintragId]
        let e = kern.speicher.eintrag(eintragId)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if e?.foto != nil {
                    GrossesFoto(url: kern.fotoURL(fuer: eintragId), hoehe: 300)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else if let e {
                    Text("„\(e.notiz)“").font(.title3)
                }
                if let a {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(a.beschreibung).font(.headline)
                        ForEach(a.posten) { p in
                            HStack {
                                Text(p.zeilenTitel)
                                Spacer(minLength: 8)
                                if let k = p.kcal { Text("\(Zahlformat.zahl(k)) kcal").monospacedDigit().foregroundStyle(.secondary) }
                            }
                            .font(.subheadline)
                        }
                        if let weg = a.claude?.weggelassen, !weg.isEmpty {
                            Text("Schon gezählt: " + weg.map(\.zeilenTitel).joined(separator: ", "))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        if let c = a.claude {
                            Label(c.grund, systemImage: "exclamationmark.circle.fill")
                                .font(.footnote).foregroundStyle(.orange)
                                .padding(.top, 2)
                            Text("Claude: \(Zahlformat.zahl(c.kcalVon)) bis \(Zahlformat.zahl(c.kcalBis)) kcal möglich · iPhone hatte \(Zahlformat.zahl(c.iphoneKcal)) kcal")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if erledigt {
                    Label("Erledigt", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else if let weg = a?.claude?.weggelassen, !weg.isEmpty {
                    // Claude hielt etwas für schon gezählt: dasselbe oder ein Nachschlag?
                    let alles = a?.posten.isEmpty ?? false
                    Button {
                        kern.claudePasst(eintragId)
                        fertig()
                    } label: {
                        Label(alles ? "Gleicher Teller, nicht zählen" : "Dasselbe, nicht zählen", systemImage: "checkmark")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    Button {
                        kern.claudeDochNeu(eintragId)
                        fertig()
                    } label: {
                        Label(alles ? "Neu dazu, zählen" : "Nachschlag, dazuzählen", systemImage: "plus")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        kern.claudePasst(eintragId)
                        fertig()
                    } label: {
                        Label("Passt", systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)

                    VStack(alignment: .leading, spacing: 8) {
                        TextField("Was stimmt nicht? Zum Beispiel „nur die Hälfte gegessen“", text: $notiz, axis: .vertical)
                            .lineLimit(1...4)
                            .focused($tippt)
                            .padding(10)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Button {
                            do {
                                try kern.claudeNotizErgaenzen(eintragId, notiz)
                                tippt = false
                                fertig()
                            } catch {
                                fehler = error.localizedDescription
                            }
                        } label: {
                            Label("Mit Notiz neu prüfen", systemImage: "arrow.clockwise").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .disabled(notiz.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if let fehler { Text(fehler).font(.footnote).foregroundStyle(.red) }
                    }
                }
            }
            .padding(16)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}
