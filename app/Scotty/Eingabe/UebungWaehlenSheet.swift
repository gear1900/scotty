import SwiftUI

/// „Übung wählen“ aus der Kamera: für Geräte, die Scotty auf dem Foto nicht erkennt. Der Eintrag entsteht erst mit der
/// Auswahl; Abbrechen hinterlässt nichts. Wartet ein Supersatz auf seine zweite Übung, wird es diese.
struct UebungWaehlenSheet: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @Environment(\.dismiss) private var schliessen

    @State private var rangfolge: [Uebungsrangfolge.Treffer] = []
    @State private var fehler: String?

    var body: some View {
        NavigationStack {
            KatalogAuswahl(aktuell: "", rangfolge: rangfolge, echteUebung: kern.training.katalogUebung(zuGetippt:),
                           mitErkennung: false, waehlen: waehlen)
                .safeAreaInset(edge: .bottom) { AirPodsLeiste() }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Abbrechen") { schliessen() }
                    }
                }
                .alert("Hat nicht geklappt", isPresented: Binding(get: { fehler != nil }, set: { if !$0 { fehler = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(fehler ?? "")
                }
        }
        .onAppear {
            let offen = kern.training.offeneUebung()
            let erste = kern.training.wartetAufZweitesFoto() != nil ? offen?.aufHaupt.uebung : nil
            rangfolge = kern.training.uebungsRangfolge(fuer: nil).filter { !Uebungsname.gleich($0.uebung.uebung, erste) }
        }
        // Per Sprache gewählt: Die Sätze der neuen Übung öffnen.
        .onChange(of: kern.training.trainingsmodus.regel.offen?.traegerId) { _, neu in
            if let neu, kern.training.wartetAufZweitesFoto() == nil { navigation.blatt = .saetze(neu) }
        }
        .onChange(of: kern.training.trainingsmodus.regel.offen?.andere?.uebung) { _, neu in
            if neu != nil, let id = kern.training.offeneUebung()?.traegerId { navigation.blatt = .saetze(id) }
        }
        .presentationDetents([.large])
    }

    private func waehlen(_ k: KatalogUebung?, _ name: String?) {
        do {
            if let art = kern.training.wartetAufZweitesFoto(), let o = kern.training.offeneUebung() {
                try kern.training.zweiteUebungOhneFoto(k, name: name, art: art)
                navigation.blatt = .saetze(o.traegerId)
            } else {
                navigation.blatt = .saetze(try kern.training.uebungOhneFoto(k, name: name).traegerId)
            }
        } catch {
            fehler = error.localizedDescription
        }
    }
}
