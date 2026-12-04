import SwiftUI

/// Karte „Bewegung & Schlaf“ auf „Heute“: Schritte gegen das geltende Ziel (`TagesZiele`), Schlafdauer der letzten Nacht,
/// Ruhepuls. Werte aus `stand.json` (wenn die Zentrale sie für heute liefert), sonst direkt aus Apple Health.
/// Ist Apple Health nicht verbunden, steht dort ein dezenter Hinweis mit „Verbinden“.
struct BewegungAbschnitt: View {
    @Environment(ScottyKern.self) private var kern

    var body: some View {
        let g = kern.gesundheit
        var w = GesundheitsRechnung.heutigeWerte(stand: kern.standLeser.stand, gesundheit: g.tage, ziele: kern.tagesZiele)
        // Was Apple Health nicht hat, kommt vom Polar Loop (Schlaf und Nachtpuls liefert nur das Band).
        let vomBand = Self.ergaenze(&w, band: kern.band.heute)
        switch g.zustand {
        case .nichtVerfuegbar:
            if !w.istLeer { karte(w) }
        case .nichtVerbunden:
            if w.ausStand || vomBand { karte(w) } else { GesundheitVerbindenHinweis() }
        case .verbunden:
            karte(w)
        }
    }

    /// Füllt fehlende Werte aus dem heutigen Tag des Bandes. `true`, wenn etwas vom Band kam.
    static func ergaenze(_ w: inout HeutigeBewegung, band: BandTag?) -> Bool {
        guard let band else { return false }
        var etwas = false
        if w.schritte == nil, let s = GesundheitsRechnung.heutigeSchritte(w, band: band) { w.schritte = s; etwas = true }
        if w.schlafMin == nil, let s = band.schlafMin {
            w.schlafMin = Double(s); w.schlafVon = band.schlafVon; w.schlafBis = band.schlafBis; etwas = true
        }
        if w.ruhepuls == nil, let p = band.pulsNacht { w.ruhepuls = Double(p); etwas = true }
        return etwas
    }

    private func karte(_ w: HeutigeBewegung) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            AbschnittsKopf("Bewegung & Schlaf")
            VStack(alignment: .leading, spacing: 16) {
                if w.istLeer {
                    KartenHinweis(symbol: "heart.text.square",
                                  text: kern.gesundheit.gelesenUm == nil
                                    ? "Die Werte aus Apple Health werden gelesen."
                                    : "Apple Health liefert für heute noch keine Werte. Was Scotty lesen darf, stellst du in der Health-App unter Teilen › Apps › Scotty ein.")
                } else {
                    ZielWert(titel: "Schritte",
                             wert: w.schritte.map { Zahlformat.zahl($0) } ?? "–",
                             einheit: "",
                             zielZeile: "von \(Zahlformat.zahl(w.schritteZiel))",
                             anteil: UebersichtRechnung.anteil(w.schritte, ziel: w.schritteZiel),
                             hinweis: UebersichtRechnung.schritteText(w.schritte, ziel: w.schritteZiel))
                    Divider()
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 12) { schlaf(w); puls(w) }
                        VStack(alignment: .leading, spacing: 14) { schlaf(w); puls(w) }
                    }
                }
            }
            .kartenInhalt()
        }
    }

    private func schlaf(_ w: HeutigeBewegung) -> some View {
        kleinerWert(titel: "Schlaf letzte Nacht",
                    wert: w.schlafMin.map { UebersichtRechnung.dauerText(minuten: $0) } ?? "–",
                    zeile: zeitfenster(w) ?? (w.schlafMin == nil ? "keine Messung" : nil))
    }

    private func puls(_ w: HeutigeBewegung) -> some View {
        kleinerWert(titel: "Ruhepuls",
                    wert: w.ruhepuls.map { "\(Zahlformat.zahl($0)) /min" } ?? "–",
                    zeile: w.ruhepuls == nil ? "keine Messung" : "Schläge pro Minute")
    }

    private func zeitfenster(_ w: HeutigeBewegung) -> String? {
        guard let von = w.schlafVon, let bis = w.schlafBis else { return nil }
        return "\(Formate.uhrzeit(von)) bis \(Formate.uhrzeit(bis))"
    }

    private func kleinerWert(titel: String, wert: String, zeile: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titel)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .fixedSize()
            Text(wert)
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .fixedSize()
            if let zeile {
                Text(zeile)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Dezenter Hinweis, solange Apple Health nicht verbunden ist (Erlaubnis nur auf Knopfdruck, nie beim Start).
struct GesundheitVerbindenHinweis: View {
    @Environment(ScottyKern.self) private var kern

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "heart.text.square")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text("Verbinde Apple Health, dann stehen hier Schritte, Schlaf und Ruhepuls.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                Task { await kern.gesundheitVerbinden() }
            } label: {
                if kern.gesundheit.verbindet {
                    ProgressView()
                } else {
                    Text("Verbinden")
                }
            }
            .buttonStyle(FlaechenKnopfStil())
            .disabled(kern.gesundheit.verbindet)
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .karte()
    }
}
