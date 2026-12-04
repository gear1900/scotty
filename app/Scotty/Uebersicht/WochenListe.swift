import SwiftUI

/// Wochenrückblicke zum Wiederansehen. Scotty baut sie aus den vorhandenen Daten, es wird nichts eigens abgelegt:
/// So weit die Daten zurückreichen, so viele Wochen gibt es.
@MainActor
enum WochenArchiv {
    struct Woche: Identifiable, Hashable {
        /// Ein Zeitpunkt in der Woche NACH der gezeigten (damit baut `WochenKarten.bauen` genau diese Woche).
        var bezug: Date
        var montag: Date
        var nummer: Int
        var zeitraum: String
        var kurz: String
        var id: Date { montag }
    }

    /// Die letzten Wochen mit Daten, neueste zuerst.
    static func wochen(_ kern: ScottyKern, jetzt: Date = Zeitgeber.jetzt, hoechstens: Int = 12) -> [Woche] {
        let k = kern.band.kalender
        return (0..<hoechstens).compactMap { i -> Woche? in
            guard let bezug = k.date(byAdding: .day, value: -7 * i, to: jetzt),
                  let r = rueckblick(kern, bezug: bezug) else { return nil }
            let montag = WochenKarten.montagDerLetztenWoche(jetzt: bezug, kalender: k)
            var teile: [String] = []
            if let essen = r.karten.first(where: { $0.id == "essen" }), let z = essen.zahl { teile.append("\(z) kcal") }
            if let training = r.karten.first(where: { $0.id == "training" }), let z = training.zahl {
                teile.append("\(z) \(z == "1" ? "Einheit" : "Einheiten")")
            }
            if let schlaf = r.karten.first(where: { $0.id == "schlaf" }), let z = schlaf.zahl { teile.append(z) }
            return Woche(bezug: bezug, montag: montag, nummer: WochenKarten.wochenNummer(montag, kalender: k),
                         zeitraum: WochenKarten.zeitraumText(montag: montag, kalender: k), kurz: teile.joined(separator: " · "))
        }
    }

    static func rueckblick(_ kern: ScottyKern, bezug: Date) -> WochenRueckblick? {
        WochenKarten.bauen(stand: kern.standLeser.stand, band: kern.band.tage, profil: kern.einstellungen.profil,
                           ziele: kern.tagesZiele, befinden: kern.befinden.marken,
                           schlafbedarfMin: kern.einstellungen.schlafbedarfMinuten, jetzt: bezug, kalender: kern.band.kalender)
    }
}

/// Rundes Symbol oben links mit der Kalenderwoche: ein Tipp spielt den Rückblick der letzten Woche. Der Ring ist
/// grün, solange er noch nicht angesehen wurde. Lange drücken zeigt alle Wochen.
struct WochenKnopf: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(UebersichtZustand.self) private var zustand

    var body: some View {
        if let woche = WochenArchiv.wochen(kern, hoechstens: 1).first {
            let neu = kern.einstellungen.storyGesehen != VertragsZeit.tagText(woche.montag)
            Button {
                zustand.storyBezug = woche.bezug
                zustand.storyOffen = true
            } label: {
                VStack(spacing: -2) {
                    Text("KW")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                    Text("\(woche.nummer)")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                .frame(width: 34, height: 34)
                .overlay(Circle().strokeBorder(neu ? Color.accentColor : Color(.systemFill), lineWidth: 2.5))
            }
            .accessibilityLabel("Wochenrückblick Kalenderwoche \(woche.nummer)")
            .accessibilityValue(neu ? "neu" : "schon angesehen")
            .accessibilityHint("Spielt den Rückblick ab. Lange drücken zeigt alle Wochen.")
            .contextMenu {
                Button {
                    zustand.wochenOffen = true
                } label: {
                    Label("Alle Wochen", systemImage: "calendar")
                }
            }
        }
    }
}

/// Blatt mit allen Wochen: oben die neueste groß, darunter die früheren.
struct WochenListe: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(UebersichtZustand.self) private var zustand
    @Environment(\.dismiss) private var schliessen

    var body: some View {
        let wochen = WochenArchiv.wochen(kern)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if wochen.isEmpty {
                        KartenHinweis(symbol: "calendar", text: "Noch kein Rückblick. Nach der ersten vollen Woche mit Einträgen steht er hier.")
                            .kartenInhalt()
                    }
                    ForEach(wochen) { w in
                        Button {
                            // Erst dieses Blatt schließen, dann die Story öffnen (zwei Blätter zugleich zeigt iOS nicht).
                            schliessen()
                            Task {
                                try? await Task.sleep(for: .milliseconds(550))
                                zustand.storyBezug = w.bezug
                                zustand.storyOffen = true
                            }
                        } label: {
                            HStack(spacing: 14) {
                                VStack(spacing: -2) {
                                    Text("KW")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.secondary)
                                    Text("\(w.nummer)")
                                        .font(.system(size: 18, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(.primary)
                                }
                                .frame(width: 48, height: 48)
                                .overlay(Circle().strokeBorder(
                                    kern.einstellungen.storyGesehen < VertragsZeit.tagText(w.montag) ? Color.accentColor : Color(.systemFill),
                                    lineWidth: 3))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(w.zeitraum)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    if !w.kurz.isEmpty {
                                        Text(w.kurz)
                                            .font(.footnote)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "play.fill")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .padding(.horizontal, 14)
                            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(KachelKnopfStil())
                        .accessibilityLabel("Kalenderwoche \(w.nummer), \(w.zeitraum)")
                        .accessibilityHint("Spielt den Rückblick ab")
                    }
                    if !wochen.isEmpty {
                        Text("Scotty baut die Rückblicke aus deinen Daten. So weit die Auswertung zurückreicht, so viele Wochen gibt es.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                            .padding(.top, 4)
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Wochenrückblicke")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { schliessen() }.fontWeight(.semibold)
                }
            }
        }
    }
}
