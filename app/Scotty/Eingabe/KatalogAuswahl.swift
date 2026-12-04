import SwiftUI

/// Übungsauswahl aus dem Katalog (Vertrag 1.3): oben „Erkennt Claude“, dann „Passt wahrscheinlich“ (nach
/// Bildähnlichkeit, Gerätetyp, Trainingstag, heute erledigt, Häufigkeit), darunter der ganze Katalog nach
/// Muskelgruppe. Suche und eigene Eingabe. Auswahl ist nie Pflicht.
struct KatalogAuswahl: View {
    @Environment(ScottyKern.self) private var kern
    let aktuell: String?
    let rangfolge: [Uebungsrangfolge.Treffer]
    /// Echte Übung zu einem getippten Namen (auch vom Mac gelernt).
    var echteUebung: (String) -> KatalogUebung? = { _ in nil }
    /// Ohne Foto kann Claude die Übung nicht erkennen: dann fehlt die Zeile „Erkennt Claude“.
    var mitErkennung = true
    let waehlen: (KatalogUebung?, String?) -> Void

    @State private var suche = ""

    private var eingabe: String { suche.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var wahrscheinlich: [KatalogUebung] {
        Array(rangfolge.filter { $0.punkte > 0.5 }.prefix(Uebungsrangfolge.wahrscheinlichAnzahl).map(\.uebung))
    }

    private var gruppen: [(String, [KatalogUebung])] {
        var reihenfolge: [String] = []
        var nachGruppe: [String: [KatalogUebung]] = [:]
        for t in rangfolge.map(\.uebung).sorted(by: { ($0.muskelgruppe ?? "~") < ($1.muskelgruppe ?? "~") }) {
            let g = t.muskelgruppe ?? "Sonstige"
            if nachGruppe[g] == nil { reihenfolge.append(g) }
            nachGruppe[g, default: []].append(t)
        }
        return reihenfolge.map { g in (g, nachGruppe[g]!.sorted { $0.uebung.localizedCompare($1.uebung) == .orderedAscending }) }
    }

    private var treffer: [KatalogUebung] {
        let k = Textform.kompakt(eingabe)
        var liste = rangfolge.map(\.uebung).filter {
            $0.uebung.localizedStandardContains(eingabe)
                || (!k.isEmpty && ([$0.uebung] + $0.synonyme).contains { Textform.kompakt($0).contains(k) })
        }
        if let echt = bekannt {
            liste.removeAll { $0.uebung == echt.uebung }
            liste.insert(echt, at: 0)
        }
        return liste
    }

    /// Tippfehler: nahe Übungen, die die Suche nicht schon findet.
    private var meintestDu: [KatalogUebung] {
        guard bekannt == nil else { return [] }
        let schon = Set(treffer.map(\.uebung))
        return Uebungsname.aehnliche(eingabe, katalog: rangfolge.map(\.uebung)).filter { !schon.contains($0.uebung) }
    }

    /// Die Eingabe ist schon eine bekannte Übung, nur anders geschrieben.
    private var bekannt: KatalogUebung? {
        guard !eingabe.isEmpty else { return nil }
        return echteUebung(eingabe)
    }

    var body: some View {
        List {
            if eingabe.isEmpty {
                if mitErkennung {
                    Section {
                        Button { waehlen(nil, nil) } label: {
                            zeileInhalt(titel: "Erkennt Scotty",
                                        unter: "Scotty trägt die Übung anhand der Fotos ein.",
                                        symbol: "wand.and.stars", gewaehlt: aktuell == nil)
                        }
                    }
                }
                if !wahrscheinlich.isEmpty {
                    Section("Passt wahrscheinlich") {
                        ForEach(wahrscheinlich) { zeile($0) }
                    }
                }
                ForEach(gruppen, id: \.0) { g in
                    Section(g.0) {
                        ForEach(g.1) { zeile($0) }
                    }
                }
            } else {
                if !meintestDu.isEmpty {
                    Section("Meintest du?") {
                        ForEach(meintestDu) { zeile($0) }
                    }
                }
                if !treffer.isEmpty {
                    Section("Treffer") {
                        ForEach(treffer) { zeile($0) }
                    }
                }
                if bekannt == nil {
                    Section {
                        Button { waehlen(nil, eingabe) } label: {
                            zeileInhalt(titel: "„\(eingabe)“ als neue Übung", unter: nil, symbol: "plus.circle.fill", gewaehlt: false)
                        }
                    }
                }
            }
        }
        .searchable(text: $suche, placement: .navigationBarDrawer(displayMode: .always), prompt: "Suchen oder neue Übung eintippen")
        .onSubmit(of: .search) {
            guard !eingabe.isEmpty else { return }
            if let k = bekannt { waehlen(k, nil) } else { waehlen(nil, eingabe) }
        }
        .navigationTitle("Übung wählen")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func zeile(_ k: KatalogUebung) -> some View {
        Button { waehlen(k, nil) } label: {
            zeileInhalt(titel: k.uebung, unter: KatalogAuswahl.beschreibung(k), symbol: nil,
                        gewaehlt: Uebungsname.gleich(k.uebung, aktuell))
        }
    }

    static func beschreibung(_ k: KatalogUebung) -> String? {
        let geraet: String? = switch k.geraet {
        case .maschine: "Maschine"
        case .kabel: "Kabelzug"
        case .kurzhantel: "Kurzhantel"
        case .langhantel: "Langhantel"
        case .koerper: "Körpergewicht"
        case .maschineUnterstuetzt: "Maschine mit Unterstützung"
        case nil: nil
        }
        let letztes: String? = k.vorschlag.flatMap { v in
            guard let w = v.wiederholungen else { return nil }
            let g = v.gewichtKg.map { $0 == 0 ? "" : " mit \(Zahlformat.gewicht($0)) kg" } ?? ""
            return (v.geschaetzt ? "geschätzt " : "zuletzt ") + "\(v.saetze ?? 5) × \(w)\(g)"
        }
        let teile = [geraet, letztes].compactMap { $0 }
        return teile.isEmpty ? nil : teile.joined(separator: " · ")
    }

    private func zeileInhalt(titel: String, unter: String?, symbol: String?, gewaehlt: Bool) -> some View {
        HStack(spacing: 12) {
            if let symbol {
                Image(systemName: symbol).foregroundStyle(Color.accentColor).frame(width: 24)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(titel).foregroundStyle(Color.primary)
                if let unter {
                    Text(unter).font(.footnote).foregroundStyle(Color(.secondaryLabel))
                }
            }
            Spacer(minLength: 8)
            if gewaehlt {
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
