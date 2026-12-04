import SwiftUI

/// Sheet „Nur Text“: für Vergessenes ohne Foto (Ausnahme von Leitsatz 1, Vertrag 1.1 `foto: null`).
/// Tastatur sofort offen, Art wählbar (Standard: automatisch – dann entscheidet der Mac aus dem Text),
/// Zeitpunkt (Standard: jetzt, änderbar), Speichern.
struct TextSheet: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @Environment(\.dismiss) private var schliessen

    @State private var text = ""
    /// `nil` = automatisch.
    @State private var art: Art?
    @State private var zeitpunkt = Zeitgeber.jetzt
    /// Solange der Nutzer den Zeitpunkt nicht anfasst, gilt der Moment des Speicherns.
    @State private var zeitGeaendert = false
    @State private var fehler: String?
    @State private var gespeichert = 0
    @State private var abgeschlossen = false
    @FocusState private var fokus: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Was hast du vergessen zu fotografieren?", text: $text, axis: .vertical)
                        .lineLimit(4...12)
                        .focused($fokus)
                        .accessibilityLabel("Text")
                } footer: {
                    Text("Zum Diktieren tippst du auf das Mikrofon der Tastatur.")
                }

                Section {
                    Picker(selection: $art) {
                        Label("Automatisch", systemImage: "wand.and.stars").tag(Art?.none)
                        ForEach(Art.allCases) { a in
                            Label(a.name, systemImage: a.symbol).tag(Art?.some(a))
                        }
                    } label: {
                        Text("Art")
                    }
                    .pickerStyle(.menu)
                    DatePicker("Zeitpunkt", selection: Binding(
                        get: { zeitpunkt },
                        set: { zeitpunkt = $0; zeitGeaendert = true }),
                               in: ...Zeitgeber.jetzt.addingTimeInterval(60),
                               displayedComponents: [.date, .hourAndMinute])
                        .environment(\.locale, Locale(identifier: "de_DE"))
                } footer: {
                    Text(art == nil
                         ? "Bei „Automatisch“ erkennt Scotty die Art aus dem Text. Der Eintrag wird als „ohne Foto“ gekennzeichnet."
                         : "Der Eintrag wird als „ohne Foto“ gekennzeichnet.")
                }
            }
            .navigationTitle("Nur Text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") {
                        abgeschlossen = true
                        schliessen()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern", action: speichern)
                        .fontWeight(.semibold)
                        .disabled(bereinigt.isEmpty)
                }
            }
            .alert("Nicht gespeichert", isPresented: Binding(get: { fehler != nil }, set: { if !$0 { fehler = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(fehler ?? "")
            }
        }
        .sensoryFeedback(.success, trigger: gespeichert)
        .onAppear { fokus = true }
        .task {
            // In einem Form sitzt der Fokus manchmal erst nach dem Einblenden.
            try? await Task.sleep(for: .milliseconds(350))
            if !fokus { fokus = true }
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(!bereinigt.isEmpty)
        .onDisappear {
            // Von außen geschlossen (z. B. Aktionstaste): getippten Text nicht verlieren.
            if !abgeschlossen, !bereinigt.isEmpty { _ = try? anlegen() }
        }
    }

    private var bereinigt: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    @discardableResult
    private func anlegen() throws -> Eintrag {
        try kern.neuerText(bereinigt, art: art, zeitpunkt: zeitGeaendert ? zeitpunkt : Zeitgeber.jetzt)
    }

    private func speichern() {
        do {
            let e = try anlegen()
            abgeschlossen = true
            gespeichert += 1
            navigation.hinweis = Navigation.Hinweis(
                text: "Notiert, ohne Foto" + (Calendar.current.istHeute(e.aufgenommen) && !zeitGeaendert
                                             ? "." : " (\(Formate.zeitpunkt(e.aufgenommen)))."),
                symbol: "checkmark.circle")
            schliessen()
        } catch {
            fehler = error.localizedDescription
        }
    }
}
