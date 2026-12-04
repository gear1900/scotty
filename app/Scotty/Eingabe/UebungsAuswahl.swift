import SwiftUI

/// Auswahl der Übung: heutiger Plan, bekannte Übungen, und neue Übungen per Freitext (Suchfeld).
struct UebungsAuswahl: View {
    @Environment(ScottyKern.self) private var kern
    let aktuell: String
    let plan: [String]
    let bekannte: [String]
    let waehlen: (String) -> Void
    /// „Claude erkennt sie aus den Fotos“ (A7): Übung offen lassen.
    var offenLassen: (() -> Void)?

    @State private var suche = ""

    private var eingabe: String { suche.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func passt(_ name: String) -> Bool {
        eingabe.isEmpty || name.localizedStandardContains(eingabe)
    }

    private var planTreffer: [String] { plan.filter(passt) }

    private var weitere: [String] {
        bekannte.filter { name in passt(name) && !plan.contains { Uebungsname.gleich($0, name) } }
    }

    private var exakterTreffer: String? {
        guard !eingabe.isEmpty else { return nil }
        return (plan + bekannte).first { Uebungsname.gleich($0, eingabe) }
    }

    var body: some View {
        List {
            if let offenLassen, eingabe.isEmpty {
                Section {
                    Button(action: offenLassen) {
                        HStack {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Erkennt Scotty").foregroundStyle(Color.primary)
                                    Text("Scotty trägt die Übung anhand der Fotos ein.")
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "wand.and.stars").foregroundStyle(Color.accentColor)
                            }
                            Spacer()
                            if aktuell.isEmpty {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                }
            }
            if !eingabe.isEmpty, exakterTreffer == nil {
                Section {
                    Button {
                        waehlen(eingabe)
                    } label: {
                        Label {
                            Text("„\(eingabe)“ als neue Übung")
                                .foregroundStyle(Color.primary)
                        } icon: {
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(Color.accentColor)
                        }
                        .frame(minHeight: 44)
                    }
                }
            }
            if !planTreffer.isEmpty {
                Section("Heute im Plan") {
                    ForEach(planTreffer, id: \.self, content: zeile)
                }
            }
            if !weitere.isEmpty {
                Section(eingabe.isEmpty ? "Alle Übungen" : "Treffer") {
                    ForEach(weitere, id: \.self, content: zeile)
                }
            }
            if eingabe.isEmpty, plan.isEmpty, bekannte.isEmpty {
                ContentUnavailableView("Noch keine Übungen",
                                       systemImage: "dumbbell",
                                       description: Text("Tipp oben den Namen der Übung ein."))
            }
        }
        .searchable(text: $suche, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Suchen oder neue Übung eintippen")
        .onSubmit(of: .search) {
            guard !eingabe.isEmpty else { return }
            waehlen(exakterTreffer ?? eingabe)
        }
        .navigationTitle("Übung wählen")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func zeile(_ name: String) -> some View {
        Button {
            waehlen(name)
        } label: {
            HStack {
                Text(name)
                    .foregroundStyle(Color.primary)
                Spacer()
                if Uebungsname.gleich(name, aktuell) {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityLabel("gewählt")
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
    }
}
