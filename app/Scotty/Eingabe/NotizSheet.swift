import SwiftUI

/// Kopf der Eingabe-Sheets: Foto, Art, Zeitpunkt.
struct EintragsKopf: View {
    let eintrag: Eintrag

    var body: some View {
        HStack(spacing: 12) {
            EintragsMiniatur(eintrag: eintrag, kante: 64, eckenradius: 12)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Label(eintrag.art.name, systemImage: eintrag.art.symbol)
                    .font(.headline)
                    .labelStyle(.titleAndIcon)
                Text(Formate.zeitpunkt(eintrag.aufgenommen) + (eintrag.istNurText ? " · ohne Foto" : ""))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Sheet „Notiz“: Textfeld (Tastatur sofort offen, Diktat über das Mikrofon der Tastatur), Speichern/Abbrechen.
struct NotizSheet: View {
    let eintragId: String

    @Environment(ScottyKern.self) private var kern
    @Environment(\.dismiss) private var schliessen
    @State private var text = ""
    @State private var geladen = false
    @State private var fehler: String?
    @State private var gespeichert = 0
    /// `true`, sobald der Nutzer „Abbrechen“ oder „Speichern“ getippt hat.
    @State private var abgeschlossen = false
    @FocusState private var fokus: Bool

    private var eintrag: Eintrag? { kern.speicher.eintrag(eintragId) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let eintrag {
                        EintragsKopf(eintrag: eintrag)
                    }
                    TextField(nurText ? "Was möchtest du festhalten?" : "Was gehört zu diesem Foto?", text: $text, axis: .vertical)
                        .font(.body)
                        .lineLimit(5...14)
                        .focused($fokus)
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color(.secondarySystemGroupedBackground)))
                    Text("Zum Diktieren tippst du auf das Mikrofon der Tastatur.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.never)
            .background(Color(.systemGroupedBackground))
            .navigationTitle(nurText ? "Text" : "Notiz")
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
                        .disabled(eintrag == nil || (nurText && bereinigt.isEmpty))
                }
            }
            .alert("Nicht gespeichert", isPresented: Binding(get: { fehler != nil }, set: { if !$0 { fehler = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(fehler ?? "")
            }
        }
        .sensoryFeedback(.success, trigger: gespeichert)
        .onAppear {
            if !geladen {
                text = eintrag?.notiz ?? ""
                geladen = true
            }
            fokus = true
        }
        .presentationDetents([.large])
        // Mit getipptem Text schließt Wischen das Blatt nicht versehentlich.
        .interactiveDismissDisabled(geaendert)
        .onDisappear {
            // Von außen geschlossen (z. B. Aktionstaste „Foto aufnehmen“): Text nicht verlieren.
            // (Ein leerer Text eines Text-Eintrags wird vom Speicher abgewiesen – der alte Text bleibt.)
            if !abgeschlossen, geaendert { _ = try? kern.setzeNotiz(bereinigt, fuer: eintragId) }
        }
    }

    /// Text-Eintrag ohne Foto: der Text ist der ganze Eintrag und darf nicht leer werden.
    private var nurText: Bool { eintrag?.istNurText == true }

    private var bereinigt: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var geaendert: Bool { geladen && bereinigt != (eintrag?.notiz ?? "") }

    private func speichern() {
        do {
            try kern.setzeNotiz(bereinigt, fuer: eintragId)
            abgeschlossen = true
            gespeichert += 1
            schliessen()
        } catch {
            fehler = error.localizedDescription
        }
    }
}
