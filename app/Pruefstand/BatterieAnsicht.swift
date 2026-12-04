import SwiftUI

/// Fragen-Reihe: viele kleine Fragen an jedes Testfoto, um zu sehen, was das Sprachmodell kann und was nicht.
struct BatterieAnsicht: View {
    @Environment(Pruefstand.self) private var labor
    @Environment(BatterieLauf.self) private var lauf

    var body: some View {
        List {
            if lauf.batterien.isEmpty {
                Section {
                    Text("Keine Fragen-Reihe da. Am Mac „pruefstand-batterie.py bau“ laufen lassen und neu bauen, oder mit „auf“ eine Reihe aufspielen.")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(lauf.batterien, id: \.name) { b in
                let gesamt = lauf.anzahlSchritte(b, faelle: labor.faelle)
                let fertig = lauf.beantwortet[b.name] ?? 0
                Section {
                    LabeledContent("Fragen an alle Fotos", value: "\(gesamt)")
                    if lauf.laeuft == b.name {
                        VStack(alignment: .leading, spacing: 8) {
                            ProgressView(value: Double(lauf.erledigt), total: Double(max(lauf.gesamt, 1)))
                            Text("\(lauf.erledigt) von \(lauf.gesamt)")
                                .font(.subheadline.monospacedDigit())
                            Text(lauf.stand)
                                .font(.footnote)
                                .foregroundStyle(lauf.kuehlt ? .orange : .secondary)
                        }
                        Button("Anhalten", role: .destructive) { lauf.stoppen() }
                    } else {
                        if fertig > 0 { LabeledContent("Schon beantwortet", value: "\(fertig)") }
                        Button(fertig > 0 ? "Weitermachen" : "Starten") {
                            lauf.starten(b, faelle: labor.faelle)
                        }
                        .disabled(!bereit)
                        if fertig > 0 {
                            Button("Von vorn beginnen") {
                                lauf.starten(b, faelle: labor.faelle, neu: true)
                            }
                            .disabled(!bereit)
                        }
                    }
                } header: {
                    Text(b.name)
                } footer: {
                    Text(b.beschreibung ?? "")
                }
            }
            Section {
                EmptyView()
            } footer: {
                Text("Die App dabei offen und das iPhone am Kabel lassen. Wird es warm, kommt ein Anruf oder geht die App nach hinten, wartet die Reihe und macht danach weiter. Jede Antwort wird sofort abgelegt; nach einem Abbruch geht es mit „Weitermachen“ an derselben Stelle weiter. „Von vorn beginnen“ hebt die alte Datei auf.")
            }
            if !lauf.letzte.isEmpty {
                Section("Letzte Antworten") {
                    ForEach(lauf.letzte.reversed()) { z in
                        BatterieZeileAnsicht(zeile: z)
                    }
                }
            }
        }
        .navigationTitle("Fragen-Reihe")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if lauf.laeuft == nil { lauf.laden() } }
    }

    private var bereit: Bool { lauf.laeuft == nil && !labor.beschaeftigt && labor.modellDa }
}

private struct BatterieZeileAnsicht: View {
    let zeile: BatterieZeile

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(zeile.frage)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let r = zeile.richtig {
                    Image(systemName: r ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(r ? .green : .red)
                        .accessibilityLabel(r ? "richtig" : "falsch")
                }
                Text(String(format: "%.1f s", zeile.sekunden))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text(zeile.prompt)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(3)
            if let f = zeile.fehler {
                Text(f)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .lineLimit(4)
            } else {
                Text(zeile.antwort ?? "–")
                    .font(.callout)
            }
            if zeile.richtig == false {
                Text("Soll: \(zeile.erwartet ?? (zeile.enthaelt ?? []).joined(separator: " / "))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
