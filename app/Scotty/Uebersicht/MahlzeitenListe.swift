import SwiftUI

/// „Heute bisher“: eine Zeile je Mahlzeit (Fotos kurz hintereinander gehören zusammen), Training einzeln.
/// Ein Tipp öffnet die Mahlzeit mit Fotos, Notiz und ihren Teilen.
struct MahlzeitenListe: View {
    let bloecke: [MahlzeitBlock]
    let oeffnen: (String) -> Void
    @Environment(ScottyKern.self) private var kern
    @Environment(UebersichtZustand.self) private var zustand

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(bloecke.enumerated()), id: \.element.id) { i, b in
                if i > 0 { Divider().padding(.leading, 74) }
                zeile(b)
            }
        }
        .karte()
    }

    private func zeile(_ b: MahlzeitBlock) -> some View {
        let ids = b.eintragIds
        let titel = kern.mahlzeitName(b)
        let unter: String = {
            if b.istTraining { return [b.zeit.map(Formate.uhrzeit), b.teile.first?.details].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ") }
            var t = [b.zeit.map(Formate.uhrzeit)].compactMap { $0 }
            if let k = b.kcal { t.append("\(Zahlformat.zahl(k)) kcal") }
            if b.teile.count > 1 { t.append("\(b.teile.count) Teile") } else if let d = b.teile.first?.details, b.kcal == nil, !d.isEmpty { t.append(d) }
            return t.joined(separator: " · ")
        }()
        return Button {
            if b.istTraining || ids.isEmpty {
                if let id = ids.first { oeffnen(id) }
            } else {
                zustand.heutePfad.append(.mahlzeit(ids))
            }
        } label: {
            HStack(spacing: 12) {
                Miniaturen(ids: ids)
                VStack(alignment: .leading, spacing: 2) {
                    Text(titel).foregroundStyle(.primary).lineLimit(1)
                    Text(unter).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer(minLength: 8)
                if b.unsicher {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                        .accessibilityLabel("bitte prüfen")
                }
                if !ids.isEmpty {
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 64).contentShape(Rectangle())
        }
        .buttonStyle(ZeilenKnopfStil())
        .disabled(ids.isEmpty)
    }
}

/// Bis zu drei Fotos übereinander gefächert, 44 pt.
private struct Miniaturen: View {
    let ids: [String]
    var body: some View {
        ZStack {
            if ids.isEmpty {
                RoundedRectangle(cornerRadius: 8).fill(Color(.tertiarySystemFill))
                    .overlay(Image(systemName: "fork.knife").foregroundStyle(.secondary))
            }
            ForEach(Array(ids.prefix(3).enumerated().reversed()), id: \.element) { i, id in
                EintragsMiniaturNachId(id: id, kante: 44 - CGFloat(i) * 4, eckenradius: 8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(.secondarySystemGroupedBackground), lineWidth: i > 0 ? 0 : 0))
                    .offset(x: CGFloat(i) * 4, y: CGFloat(-i) * 3)
            }
        }
        .frame(width: 46, height: 46)
    }
}

/// Eine Mahlzeit: Fotos, Summe, die einzelnen Teile (Tipp = Menge/Teil ändern), Notizen und die Einträge.
struct MahlzeitDetail: View {
    let eintragIds: [String]
    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @Environment(UebersichtZustand.self) private var zustand
    @State private var notizOffen = false
    @State private var notizText = ""

    private var eintraege: [Eintrag] {
        eintragIds.compactMap { kern.speicher.eintrag($0) }.filter { !$0.geloescht }
    }

    /// Teile wie in „Heute bisher“; ist der Tag vorbei, aus den Auswertungen des iPhones.
    private var teile: [MahlzeitTeil] {
        let ids = Set(eintragIds)
        let heute = kern.standLeser.stand.flatMap { $0.heuteIstAktuell() ? $0.heute : nil }
        let posten = (heute.map(HeuteAnsicht.essenUndTrinken) ?? []).filter { ids.contains($0.eintragId ?? "") }
        let t = HeuteAnsicht.teile(posten, kern: kern)
        if !t.isEmpty { return t.sorted { ($0.zeit ?? .distantPast) < ($1.zeit ?? .distantPast) } }
        return eintraege.flatMap { e in
            (kern.geraetErgebnisse[e.id]?.posten ?? []).map { p in
                let titel = p.zeilenTitel
                return MahlzeitTeil(id: e.id + p.id, zeit: e.aufgenommen, titel: titel,
                                    details: p.kcal.map { "\(Zahlformat.zahl($0)) kcal" } ?? "", eintragId: e.id,
                                    unsicher: kern.teilUnsicher(eintragId: e.id, titel: titel), kcal: p.kcal,
                                    restZu: e.restZu)
            }
        }
    }

    var body: some View {
        let teile = teile
        let block = MahlzeitBlock(teile: teile)
        let titel = teile.isEmpty ? "Mahlzeit" : kern.mahlzeitName(block)
        List {
            fotos
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(block.kcal.map { Zahlformat.zahl($0) } ?? "–")
                            .font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                        Text("kcal").foregroundStyle(.secondary)
                    }
                    Text([eintraege.first.map { Formate.uhrzeit($0.aufgenommen) },
                          eintraege.count > 1 ? "\(eintraege.count) Fotos" : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            Section {
                if teile.isEmpty {
                    Text("Noch nicht ausgewertet.").foregroundStyle(.secondary)
                }
                ForEach(teile) { t in
                    Button {
                        if let id = t.eintragId { zustand.heutePfad.append(.eintrag(id)) }
                    } label: {
                        HStack(spacing: 10) {
                            if t.unsicher {
                                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(t.titel).foregroundStyle(.primary)
                                if t.unsicher {
                                    Text("Nicht sicher erkannt – bitte prüfen").font(.footnote).foregroundStyle(.orange)
                                }
                            }
                            Spacer(minLength: 8)
                            if let k = t.kcal {
                                Text("\(Zahlformat.zahl(k)) kcal").foregroundStyle(.secondary).monospacedDigit()
                            }
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t.titel + (t.unsicher ? ", nicht sicher erkannt" : "") + ", ändern")
                }
            } header: {
                Text("Teile")
            } footer: {
                Text("Tipp auf einen Teil: Foto, Auswertung und Menge ändern.")
            }
            Section {
                let notiz = mahlzeitNotiz
                if !notiz.isEmpty {
                    Text(notiz).fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    notizText = notiz
                    notizOffen = true
                } label: {
                    Label(notiz.isEmpty ? "Notiz zur ganzen Mahlzeit" : "Notiz ändern", systemImage: "square.and.pencil")
                }
            } header: {
                Text("Notiz zur Mahlzeit")
            } footer: {
                Text("Gilt für alle Teile, z. B. „alles von McDonald's, großes Menü“. Scotty bewertet danach alle Fotos dieser Mahlzeit neu. Notizen zu einem einzelnen Foto: oben aufs Foto tippen.")
            }
            if kern.claudeAktiv {
                Section {
                    Button {
                        kern.restVormerken(mahlzeit: eintragIds)
                        navigation.anfordern(.kamera)
                    } label: {
                        Label("Rest fotografieren", systemImage: "camera")
                    }
                } footer: {
                    Text("Was übrig bleibt, hier fotografieren: Claude zieht es von dieser Mahlzeit ab. Ein Foto, das du einfach so machst, zählt immer als neues Essen.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(titel)
        .navigationBarTitleDisplayMode(.inline)
        .alert("Notiz zur Mahlzeit", isPresented: $notizOffen) {
            TextField("z. B. alles von McDonald's", text: $notizText)
            Button("Abbrechen", role: .cancel) {}
            Button("Sichern") { kern.mahlzeitNotizSetzen(notizText, eintragIds: eintragIds) }
        } message: {
            Text("Scotty bewertet danach alle Fotos dieser Mahlzeit neu.")
        }
    }

    private var mahlzeitNotiz: String {
        eintragIds.lazy.compactMap { kern.mahlzeitNotizen[$0] }.first ?? ""
    }

    /// Foto mit Uhrzeit und, falls vorhanden, Anfang der Notiz unten links.
    private func fotoMitHinweis(_ e: Eintrag) -> some View {
        let notiz = e.notiz.trimmingCharacters(in: .whitespacesAndNewlines)
        return GrossesFoto(url: kern.fotoURL(fuer: e.id))
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 6) {
                    Text(Formate.uhrzeit(e.aufgenommen)).monospacedDigit()
                    Image(systemName: notiz.isEmpty ? "square.and.pencil" : "text.bubble")
                    if !notiz.isEmpty { Text(notiz).lineLimit(1) }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(Color.black.opacity(0.55)))
                .padding(10)
            }
    }

    @ViewBuilder
    private var fotos: some View {
        let mitFoto = eintraege.filter { $0.foto != nil }
        if mitFoto.count == 1, let e = mitFoto.first {
            Section {
                Button { zustand.heutePfad.append(.eintrag(e.id)) } label: { fotoMitHinweis(e) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Foto öffnen, Notiz und Auswertung")
                    .listRowInsets(EdgeInsets())
            }
        } else if mitFoto.count > 1 {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(mitFoto) { e in
                            Button { zustand.heutePfad.append(.eintrag(e.id)) } label: {
                                fotoMitHinweis(e)
                                    .frame(width: 240)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Foto von \(Formate.uhrzeit(e.aufgenommen)) öffnen, Notiz und Auswertung")
                        }
                    }
                    .padding(8)
                }
                .listRowInsets(EdgeInsets())
            }
        }
    }
}

/// Oben auf „Heute“: unsicher erkannte Teile prüfen.
struct PruefKarte: View {
    @Environment(ScottyKern.self) private var kern
    @State private var zustand = UebersichtZustand.shared

    var body: some View {
        let offen = kern.zuPruefen
        let claude = kern.claudeUnsicherHeute
        if !claude.isEmpty {
            // Mit Claude: nur was Claude ganz unsicher war, als Fotos zum Durchwischen.
            Button {
                zustand.durchsicht = claude.map(\.eintragId)
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.circle.fill").font(.title3).foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(claude.count == 1 ? "1 unsicher" : "\(claude.count) unsicher").font(.headline)
                        Text("Claude ist sich bei \(claude.count == 1 ? "einem Foto" : "\(claude.count) Fotos") nicht sicher. Tipp zum Durchsehen: „Passt“ oder eine Notiz dazu.")
                            .font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sheet(isPresented: Binding(get: { zustand.durchsicht != nil }, set: { if !$0 { zustand.durchsicht = nil } })) {
                ClaudeDurchsicht(eintragIds: zustand.durchsicht ?? [])
            }
        } else if kern.claudeAktiv {
            // Claude prüft alles; die Unsicherheit des iPhones allein ist kein Grund mehr für eine Karte.
            EmptyView()
        } else if let erster = offen.first {
            let namen = offen.flatMap(\.teile)
            Button {
                kern.mengeAnpassen(erster.auswertung.eintragId)
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.circle.fill").font(.title3).foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(namen.count == 1 ? "Bitte prüfen" : "\(namen.count) Sachen prüfen").font(.headline)
                        Text(namen.prefix(4).joined(separator: ", ") + (namen.count > 4 ? " …" : ""))
                            .font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Nicht sicher erkannt. Tipp, um Teile und Mengen zu bestätigen.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
