import SwiftUI

/// Alle Analysen für die Seite – gerechnet aus dem, was gerade da ist.
@MainActor
enum AnalysenLage {
    static func alle(_ kern: ScottyKern, jetzt: Date = Zeitgeber.jetzt) -> [Analyse] {
        let b = kern.band
        let k = b.kalender
        let stand = kern.standLeser.stand

        // Energiekurve zum Zeitpunkt einer Rückmeldung (ohne Koffein, mit der Nacht des jeweiligen Tages).
        func kurve(_ t: Date) -> (wert: Double, tagesmittel: Double)? {
            let tag = EnergieRechnung.tag(tage: b.tage, schuldMin: 0, bedarfMin: kern.einstellungen.schlafbedarfMinuten,
                                          jetzt: t, kalender: k)
            guard let wert = EnergieRechnung.energie(um: t, tag: tag) else { return nil }
            let proben = stride(from: 0.0, through: tag.stunden, by: 0.5).compactMap {
                EnergieRechnung.energie(um: tag.aufgewacht.addingTimeInterval($0 * 3600), tag: tag)
            }
            guard !proben.isEmpty else { return nil }
            return (wert, proben.reduce(0, +) / Double(proben.count))
        }
        let heute = stand.flatMap { $0.heuteIstAktuell(jetzt: jetzt) ? $0.heute : nil }
        let dosen = ((heute?.koffeinVortag ?? []) + (heute?.getraenke ?? [])).compactMap { g -> KoffeinDosis? in
            guard let zeit = g.zeit, let mg = g.koffeinMg, mg > 0 else { return nil }
            return KoffeinDosis(zeit: zeit, mg: mg)
        }
        let mg = EnergieRechnung.koffein(dosen, um: jetzt)

        return [
            Analysen.verbrauchAnalyse(tage: stand?.tage ?? [], gewicht: kern.gewichtVerlauf, zielKcal: kern.tagesZiele.kcal,
                                      // Die Summe der Band-Zähler ist unglaubwürdig hoch (23.11.: 894 aktiv + 3.258 Training +
                                      // 1.615 Grundumsatz = 5.767 kcal; das Band zählt jeden Weg als Training). Bis geklärt ist,
                                      // was sich überschneidet, steht sie nicht als Vergleich in der Analyse.
                                      bandKcal: nil, richtung: kern.tagesZiele.herkunft == .profil ? kern.einstellungen.profil.hauptziel : nil, jetzt: jetzt, kalender: k),
            Analysen.nachtAnalyse(band: b.tage, tage: stand?.tage ?? [], kalender: k),
            Analysen.pausenAnalyse(b.runden),
            Analysen.energieAnalyse(marken: kern.befinden.marken, koffeinMg: mg, koffeinSchub: EnergieRechnung.koffeinSchub(mg: mg),
                                    kurve: kurve, kalender: k),
        ]
    }
}

// MARK: - Seite „Analysen“

struct AnalysenDetail: View {
    @Environment(ScottyKern.self) private var kern

    var body: some View {
        let alle = AnalysenLage.alle(kern)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Scotty rechnet von Anfang an mit allem, was da ist. Solange eine Analyse noch zu wenig Daten hat, steht das groß darüber, und ihr Ergebnis fließt nirgends ein. Mit mehr Daten wird sie von selbst genauer.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(alle) { AnalyseKarte(analyse: $0) }
                BesserWerden(alle: alle)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Analysen")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Eine Analyse: Titel, bei zu wenig Daten der große Hinweis mit Fortschritt, das Ergebnis, die Grenze.
struct AnalyseKarte: View {
    let analyse: Analyse

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AbschnittsKopf(analyse.titel)
            VStack(alignment: .leading, spacing: 14) {
                if let hinweis = analyse.vorlaeufigText {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(hinweis, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                        ProgressView(value: analyse.reife.anteil)
                            .tint(.orange)
                            .accessibilityLabel("Datenlage")
                            .accessibilityValue(analyse.reife.text)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.12)))
                } else {
                    Label("Genug Daten: \(analyse.reife.text)", systemImage: "checkmark.circle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.green)
                }
                ForEach(Array(analyse.zeilen.enumerated()), id: \.offset) { i, zeile in
                    Text(zeile)
                        .font(i == 0 ? .body.weight(.medium) : .subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let grenze = analyse.grenze {
                    Divider()
                    Text(grenze)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .kartenInhalt()
        }
    }
}

/// Welche Angaben die Analysen genauer machen – die noch lernenden zuerst.
struct BesserWerden: View {
    let alle: [Analyse]

    var body: some View {
        let offen = alle.filter { !$0.reife.reif } + alle.filter(\.reife.reif)
        VStack(alignment: .leading, spacing: 10) {
            AbschnittsKopf("Was die Analysen genauer macht")
            VStack(alignment: .leading, spacing: 16) {
                ForEach(offen) { a in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(a.titel)
                            .font(.subheadline.weight(.semibold))
                        ForEach(a.tipps, id: \.self) { tipp in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: "circle.fill")
                                    .font(.system(size: 5))
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                                Text(tipp)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .kartenInhalt()
        }
    }
}
