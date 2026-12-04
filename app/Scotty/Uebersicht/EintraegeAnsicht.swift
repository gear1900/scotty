import SwiftUI
import UIKit

/// Bereich „Einträge“: alle Fotos nach Tagen, mit Art, Notiz bzw. Sätzen und Status.
struct EintraegeAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @State private var loeschKandidat: Eintrag?
    @State private var fehler: String?
    @State private var filter: EintragsFilter = .alle

    var body: some View {
        let alle = UebersichtRechnung.nachTagen(kern.speicher.eintraege, tagVon: kern.tagesZuordnung())
        let gruppen = gefiltert(alle)
        let wartend = EintragsStatus.wartend(kern.speicher.eintraege, status: kern.status(fuer:))
        List {
            if alle.isEmpty {
                Section {
                    LeerHinweis(
                        symbol: "photo.on.rectangle",
                        titel: "Noch keine Fotos",
                        text: "Alles, was du fotografierst, landet hier: Essen, Getränke, Geräte, Waage. Danach kannst du Notizen und Sätze ergänzen.",
                        knopf: ("Foto aufnehmen", "camera.fill", { withAnimation(.snappy) { navigation.anfordern(.kamera) } }))
                }
                .listRowInsets(EdgeInsets())
            } else {
                if wartend > 0 {
                    wartendAbschnitt(wartend)
                }
                filterAbschnitt
                if gruppen.isEmpty {
                    Section {
                        Text("Keine Einträge mit diesem Filter.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            ForEach(gruppen) { g in
                tagAbschnitt(g)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Einträge")
        .refreshable { await kern.aktivGeworden() }
        .uebersichtLeiste()
        .loeschRueckfrage(eintrag: $loeschKandidat) { e in
            do { try kern.loesche(e.id) } catch { fehler = error.localizedDescription }
        }
        .alert("Nicht gelöscht", isPresented: Binding(get: { fehler != nil }, set: { if !$0 { fehler = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(fehler ?? "")
        }
    }

    /// Ein Tag: Kopf mit Datum und Anzahl, darunter die Einträge.
    private func tagAbschnitt(_ g: UebersichtRechnung.TagesGruppe) -> some View {
        Section {
            // Fotos einer Übung (Gruppe, A7) stehen als ein Block: Hauptfoto + kleine Zusatzfotos.
            ForEach(Fotogruppen.bloecke(g.eintraege)) { block in
                let e = block.haupt
                NavigationLink(value: UebersichtZustand.Ziel.eintrag(e.id)) {
                    EintragsZeile(eintrag: e, status: kern.status(fuer: e), weitere: block.weitere)
                }
                .swipeActions(edge: .trailing) {
                    Button("Löschen", systemImage: "trash") { loeschKandidat = e }
                        .tint(.red)
                }
            }
        } header: {
            HStack {
                Text(UebersichtRechnung.tagTitel(g.tag, heute: kern.heutigerTag))
                Spacer()
                Text(Self.anzahlText(g.eintraege.count))
            }
        }
    }

    /// Nur wenn etwas wartet: eine Zeile, die auf den Filter „Wartet“ umschaltet.
    private func wartendAbschnitt(_ n: Int) -> some View {
        Section {
            Button {
                withAnimation(.snappy) { filter = .wartet }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "clock")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text("\(n) \(n == 1 ? "wartet" : "warten") auf Auswertung")
                        .font(.subheadline)
                        .foregroundStyle(Color.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Zeigt nur die wartenden Einträge")
        }
    }

    /// Filterzeile unter dem Titel: Alle · Essen · Getränk · Training · Waage · Supplement · Wartet.
    private var filterAbschnitt: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(EintragsFilter.allCases) { f in
                        filterKnopf(f)
                    }
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    private func filterKnopf(_ f: EintragsFilter) -> some View {
        let gewaehlt = filter == f
        return Button {
            withAnimation(.snappy) { filter = f }
        } label: {
            Text(f.titel)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(gewaehlt ? Color(.systemBackground) : Color.primary)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(Capsule().fill(gewaehlt ? Color.accentColor : Color(.secondarySystemGroupedBackground)))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Filter \(f.titel)")
        .accessibilityAddTraits(gewaehlt ? .isSelected : [])
    }

    /// Wendet den Filter auf die Tagesgruppen an; Tage ohne Treffer fallen weg.
    private func gefiltert(_ gruppen: [UebersichtRechnung.TagesGruppe]) -> [UebersichtRechnung.TagesGruppe] {
        guard filter != .alle else { return gruppen }
        return gruppen.compactMap { g -> UebersichtRechnung.TagesGruppe? in
            var kopie = g
            kopie.eintraege = g.eintraege.filter { passt($0) }
            return kopie.eintraege.isEmpty ? nil : kopie
        }
    }

    private func passt(_ e: Eintrag) -> Bool {
        let status = kern.status(fuer: e)
        switch filter {
        case .alle:
            return true
        case .wartet:
            return status.istWartend
        case .essen, .getraenk, .training, .waage, .supplement:
            return status.anzeigeArt(e) == filter.art
        }
    }

    /// Anzahl im Tageskopf, immer als Einträge: „1 Eintrag“, „11 Einträge“.
    private static func anzahlText(_ n: Int) -> String {
        n == 1 ? "1 Eintrag" : "\(n) Einträge"
    }
}

/// Auswahl der Filterzeile in „Einträge“.
private enum EintragsFilter: Hashable, CaseIterable, Identifiable {
    case alle, essen, getraenk, training, waage, supplement, wartet

    var id: Self { self }

    /// Art, auf die der Filter einschränkt (`nil` bei „Alle“ und „Wartet“).
    var art: Art? {
        switch self {
        case .essen: return Art.essen
        case .getraenk: return Art.getraenk
        case .training: return Art.training
        case .waage: return Art.waage
        case .supplement: return Art.supplement
        case .alle, .wartet: return nil
        }
    }

    var titel: String {
        switch self {
        case .alle: "Alle"
        case .wartet: "Wartet"
        case .essen, .getraenk, .training, .waage, .supplement: art?.name ?? ""
        }
    }
}

/// Zeile eines Eintrags: Miniatur, Art (+ Uhrzeit), Notiz/Sätze, Status.
struct EintragsZeile: View {
    let eintrag: Eintrag
    let status: EintragsStatus
    /// Weitere Fotos derselben Übung (Gruppe).
    var weitere: [Eintrag] = []
    @Environment(ScottyKern.self) private var kern

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            EintragsMiniatur(eintrag: eintrag, kante: 60, eckenradius: 10)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(anzeigeArt.name)
                        .font(.body.weight(.semibold))
                    if eintrag.istNurText {
                        Text("ohne Foto")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule().strokeBorder(Color(.separator), lineWidth: 1))
                            .fixedSize()
                    }
                    Spacer(minLength: 4)
                    Text(Formate.uhrzeit(eintrag.aufgenommen))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                if let info = UebersichtRechnung.kurzinfo(eintrag, titel: kern.training.uebungsTitel) {
                    // Sagt das Ergebnis der Auswertung schon dasselbe („5 g“ / „Kreatin 5 g“), reicht die Statuszeile.
                    if !stehtImErgebnis(info) {
                        Text(info)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                    }
                } else if eintrag.art == .training, !eintrag.istNurText {
                    Text("Übung offen · noch keine Sätze")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if !weitere.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(weitere.prefix(4)) { w in
                            EintragsMiniatur(eintrag: w, kante: 28, eckenradius: 6)
                        }
                        Text(weitere.count == 1 ? "+ 1 Foto dieser Übung" : "+ \(weitere.count) Fotos dieser Übung")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(weitere.count) weitere Fotos dieser Übung")
                }
                StatusZeile(status: status)
                let offen = kern.unsichereTeile(eintrag.id)
                if !offen.isEmpty {
                    Label("Bitte prüfen: " + offen.joined(separator: ", "), systemImage: "exclamationmark.circle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    /// Endgültige Art aus der Auswertung, solange der Nutzer sie nicht selbst gesetzt hat (Regel im Kern, B6).
    private var anzeigeArt: Art { status.anzeigeArt(eintrag) }

    /// Ob die Kurzinfo (Notiz bzw. Sätze) schon wörtlich im Ergebnis der Auswertung steht (Groß-/Kleinschreibung egal).
    private func stehtImErgebnis(_ info: String) -> Bool {
        guard case .ausgewertet(_, let ergebnis) = status, !ergebnis.isEmpty else { return false }
        let text = info.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        return ergebnis.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}

/// „Wartet auf Auswertung“ (Uhr) bzw. Ergebnis der Auswertung (Haken).
struct StatusZeile: View {
    let status: EintragsStatus

    var body: some View {
        switch status {
        case .wartet:
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "clock")
                Text("Wartet auf Auswertung")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        case .vorlaeufig(_, let ergebnis):
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "iphone")
                Text("Vorläufig: " + ErgebnisTeile(ergebnis).ohneQuelle)
                    .lineLimit(2)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        case .ausgewertet(_, let ergebnis):
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.accentColor)
                // Die Quelle steht auf der Detailseite; in der Liste bleibt die Zeile kurz.
                Text(ergebnis.isEmpty ? "Ausgewertet" : ErgebnisTeile(ergebnis).ohneQuelle)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .font(.footnote)
        }
    }
}

// MARK: - Eintrag im Detail

struct EintragDetail: View {
    let eintragId: String
    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @Environment(UebersichtZustand.self) private var zustand
    @Environment(\.dismiss) private var schliessen
    @State private var loeschKandidat: Eintrag?
    @State private var fehler: String?
    @State private var artGeaendert = 0

    private var eintrag: Eintrag? { kern.speicher.eintrag(eintragId) }

    var body: some View {
        Group {
            if let e = eintrag, !e.geloescht {
                inhalt(e)
            } else {
                LeerHinweis(symbol: "trash", titel: "Eintrag gelöscht",
                            text: "Dieses Foto ist gelöscht und zählt nicht mehr in der Auswertung.")
                    .frame(maxHeight: .infinity)
                    .background(Color(.systemGroupedBackground))
            }
        }
        .navigationTitle(eintrag.map { anzeigeArt($0).name } ?? "Eintrag")
        .navigationSubtitle(eintrag.map { Formate.zeitpunkt($0.aufgenommen) } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: artGeaendert)
        .loeschRueckfrage(eintrag: $loeschKandidat) { e in
            do {
                try kern.loesche(e.id)
                schliessen()
            } catch {
                fehler = error.localizedDescription
            }
        }
        .alert("Hat nicht geklappt", isPresented: Binding(get: { fehler != nil }, set: { if !$0 { fehler = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(fehler ?? "")
        }
    }

    /// Reihenfolge: Foto (niedrig) → Auswertung mit Korrekturweg → Details → Löschen.
    private func inhalt(_ e: Eintrag) -> some View {
        let status = kern.status(fuer: e)
        return List {
            if e.istNurText {
                auswertungAbschnitt(e, status, mitNotiz: false)
                notizAbschnitt(e)
            } else if e.art == .training {
                fotoAbschnitt(e)
                trainingAbschnitt(e, status)
                gruppenAbschnitt(e)
                notizAbschnitt(e)
            } else {
                fotoAbschnitt(e)
                auswertungAbschnitt(e, status, mitNotiz: true)
            }
            detailsAbschnitt(e)
            loeschAbschnitt(e)
            DemoUntenAbschnitt()
        }
        .listStyle(.insetGrouped)
        .demoAnker()
    }

    /// Foto als niedriger Streifen; Tipp öffnet das Vollbild.
    private func fotoAbschnitt(_ e: Eintrag) -> some View {
        Section {
            Button {
                zustand.vollbildFoto = e.id
            } label: {
                GrossesFoto(url: kern.fotoURL(fuer: e.id))
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                            .padding(10)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Foto vergrößern")
            .listRowInsets(EdgeInsets())
        }
    }

    /// Was erkannt wurde, groß; bei Fotos direkt darunter der Korrekturweg über die Notiz.
    private func auswertungAbschnitt(_ e: Eintrag, _ status: EintragsStatus, mitNotiz: Bool) -> some View {
        let notiz = e.notiz.trimmingCharacters(in: .whitespacesAndNewlines)
        return Section {
            AuswertungsKopf(status: status)
            if let a = kern.geraetErgebnisse[e.id], [.essen, .getraenk].contains(a.art), !a.posten.isEmpty {
                let offen = Set(kern.unsichereTeile(e.id))
                ForEach(a.posten) { p in
                    HStack(spacing: 8) {
                        if offen.contains(p.name) {
                            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                        }
                        Text(p.zeilenTitel)
                        Spacer(minLength: 8)
                        if let k = p.kcal { Text("\(Zahlformat.zahl(k)) kcal").foregroundStyle(.secondary).monospacedDigit() }
                    }
                    .font(.subheadline)
                    .accessibilityElement(children: .combine)
                }
                if let c = a.claude, c.revision == a.revision {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Von Claude geprüft · iPhone hatte \(Zahlformat.zahl(c.iphoneKcal)) kcal (\(c.iphoneBeschreibung))")
                        if let b = c.bekannt, !b.isEmpty { Text("Werte wie beim letzten Mal: \(b.joined(separator: ", "))") }
                        if c.unsicher, !c.geprueft { Text(c.grund).foregroundStyle(.orange) }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityElement(children: .combine)
                } else if kern.claudeAktiv {
                    Label("Claude prüft noch", systemImage: "hourglass").font(.footnote).foregroundStyle(.secondary)
                }
                Button {
                    kern.mengeAnpassen(e.id)
                } label: {
                    Label(offen.isEmpty ? "Teile und Mengen anpassen" : "Teile und Mengen prüfen", systemImage: "slider.horizontal.3")
                }
                .frame(minHeight: 44)
            }
            if mitNotiz {
                if !notiz.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Deine Notiz")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(notiz)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
                Button {
                    navigation.blatt = .notiz(e.id)
                } label: {
                    Label(notizKnopfTitel(leer: notiz.isEmpty, status), systemImage: "square.and.pencil")
                }
                .frame(minHeight: 44)
            }
        } header: {
            Text("Auswertung")
        }
    }

    private func notizKnopfTitel(leer: Bool, _ status: EintragsStatus) -> String {
        if status.istWartend { return leer ? "Notiz schreiben" : "Notiz ändern" }
        return leer ? "Stimmt nicht? Notiz ergänzen" : "Stimmt nicht? Notiz ändern"
    }

    /// Training: Übung und Ergebnis als Kopf, darunter die Sätze und „Sätze ändern“.
    private func trainingAbschnitt(_ e: Eintrag, _ status: EintragsStatus) -> some View {
        let ziel = Fotogruppen.saetzeZiel(fuer: e, in: kern.speicher.eintraege)
        let hatSaetze = !(ziel.training?.saetze.isEmpty ?? true) || ziel.training?.zweite != nil
        let ausdauer = ziel.training?.ausdauer
        return Section {
            AuswertungsKopf(status: status, titel: hatSaetze || ausdauer != nil ? (ziel.training.map(kern.training.uebungsTitel) ?? "Übung erkennt Scotty") : nil)
            if let t = ziel.training, hatSaetze {
                if let z = t.zweite {
                    Text(kern.training.echterName(t.uebung) ?? "Übung offen").font(.subheadline.weight(.semibold))
                    SatzListe(saetze: t.saetze)
                    Text("\(z.art.titel) mit \(kern.training.echterName(z.uebung) ?? "offener Übung")").font(.subheadline.weight(.semibold))
                    SatzListe(saetze: z.saetze)
                } else {
                    SatzListe(saetze: t.saetze)
                }
                PulsRundenListe(training: t, beginn: ziel.aufgenommen)
            } else if let ausdauer {
                LabeledContent("Ohne Sätze") { Text(ausdauer.text).monospacedDigit() }
            } else if e.istNurText {
                // Laufband, Dehnen und Ähnliches: Training ohne Sätze.
                Text("Zählt als Training. Sätze brauchst du dafür nicht.")
                    .foregroundStyle(.secondary)
            } else {
                Text("Noch keine Sätze eingetragen.")
                    .foregroundStyle(.secondary)
            }
            Button {
                navigation.blatt = .saetze(ziel.id)
            } label: {
                Label(SaetzeKnopf.titel(ziel.training), systemImage: "list.number")
            }
            .frame(minHeight: 44)
        } header: {
            Text("Auswertung")
        }
    }

    /// Verwaltung: Art, Zeitpunkt; der Ort nur beim Training.
    private func detailsAbschnitt(_ e: Eintrag) -> some View {
        Section {
            artMenue(e)
            LabeledContent(e.istNurText ? "Zeitpunkt" : "Aufgenommen", value: Formate.zeitpunkt(e.aufgenommen))
            if e.art == .training, let s = e.imStudio {
                LabeledContent("Ort", value: s ? "Im Studio" : "Nicht im Studio")
            }
        } header: {
            Text("Details")
        } footer: {
            Text(e.artQuelle == .nutzer ? "Die Art hast du selbst gewählt, Scotty übernimmt sie so."
                 : e.istNurText ? "Die Art erkennt Scotty aus dem Text. Du kannst sie auch selbst wählen."
                 : "Die Art hat das iPhone erkannt. Stimmt sie nicht, tippe darauf und wähle die richtige.")
        }
    }

    private func artMenue(_ e: Eintrag) -> some View {
        Menu {
            Picker("Art", selection: Binding(get: { e.art }, set: { neu in aendereArt(neu, e) })) {
                ForEach(Art.allCases, id: \.self) { a in
                    Label(a.name, systemImage: a.symbol).tag(a)
                }
            }
        } label: {
            HStack {
                Label("Art", systemImage: artAutomatisch(e) ? "wand.and.stars" : e.art.symbol)
                    .foregroundStyle(.primary)
                Spacer()
                Text(artAutomatisch(e) ? "Automatisch" : e.art.name)
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .tint(Color.primary)
        .accessibilityLabel("Art: \(e.art.name). Zum Ändern antippen.")
    }

    private func loeschAbschnitt(_ e: Eintrag) -> some View {
        Section {
            Button(role: .destructive) {
                loeschKandidat = e
            } label: {
                Label("Eintrag löschen", systemImage: "trash")
                    .foregroundStyle(.red)
            }
            .frame(minHeight: 44)
        }
    }

    /// Fotos derselben Übung und „Foto gehört zu anderer Übung“ (aus der Gruppe lösen).
    @ViewBuilder
    private func gruppenAbschnitt(_ e: Eintrag) -> some View {
        let andere = e.gruppe.map { Fotogruppen.mitglieder($0, in: kern.speicher.eintraege) }?.filter { $0.id != e.id } ?? []
        if !andere.isEmpty {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(andere) { a in
                            NavigationLink(value: UebersichtZustand.Ziel.eintrag(a.id)) {
                                EintragsMiniatur(eintrag: a, kante: 64, eckenradius: 10)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Foto von \(Formate.uhrzeit(a.aufgenommen)) öffnen")
                        }
                    }
                    .padding(.vertical, 4)
                }
                Button {
                    do { try kern.training.ausGruppeLoesen(e.id) } catch { fehler = error.localizedDescription }
                } label: {
                    Label("Foto gehört zu anderer Übung", systemImage: "rectangle.badge.minus")
                }
                .frame(minHeight: 44)
            } header: {
                Text("Fotos dieser Übung")
            } footer: {
                Text("Gehört dieses Foto nicht dazu, löse es heraus – es zählt dann als eigene Übung.")
            }
        }
    }

    /// Kopf des Abschnitts mit dem Text bzw. der Notiz (F23: stand als „Text(“ / „)Notiz“ da).
    static func notizKopf(_ e: Eintrag) -> String { e.istNurText ? "Text" : "Notiz" }

    private func notizAbschnitt(_ e: Eintrag) -> some View {
        Section {
            if e.notiz.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("Keine Notiz.")
                    .foregroundStyle(.secondary)
            } else {
                Text(e.notiz)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                navigation.blatt = .notiz(e.id)
            } label: {
                Label(e.istNurText ? "Text ändern" : e.notiz.isEmpty ? "Notiz schreiben" : "Notiz ändern",
                      systemImage: "square.and.pencil")
            }
            .frame(minHeight: 44)
        } header: {
            Text(Self.notizKopf(e))
        } footer: {
            if e.istNurText {
                Text("Ohne Foto – nachträglich notiert. Scotty wertet den Text aus.")
            }
        }
    }

    /// Wie in der Liste (Regel im Kern, B6).
    private func anzeigeArt(_ e: Eintrag) -> Art { kern.status(fuer: e).anzeigeArt(e) }

    /// Text-Eintrag, dessen Art noch niemand festgelegt hat: „Automatisch“ wie im Sheet „Nur Text“.
    private func artAutomatisch(_ e: Eintrag) -> Bool {
        e.istNurText && e.artQuelle == .geraet && e.art == .sonstiges
    }

    private func aendereArt(_ neu: Art, _ e: Eintrag) {
        guard neu != e.art else { return }
        artGeaendert += 1
        Task {
            do { try await kern.setzeArt(neu, fuer: e.id) } catch { fehler = error.localizedDescription }
        }
    }
}

/// Kopf der Auswertung im Detail: Ergebnis des Macs groß (Titel, darunter die Werte) oder klar „Wartet auf Auswertung“.
private struct AuswertungsKopf: View {
    @Environment(ScottyKern.self) private var kern
    let status: EintragsStatus
    /// Eigene Überschrift, solange noch kein Ergebnis da ist (z. B. die eingetragene Übung).
    var titel: String?

    var body: some View {
        switch status {
        case .wartet:
            wartet
        case .vorlaeufig(_, let ergebnis):
            VStack(alignment: .leading, spacing: 8) {
                ergebnisAnsicht(ErgebnisTeile(ergebnis))
                Label("Vorläufig",
                      systemImage: "iphone")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        case .ausgewertet(_, let ergebnis):
            ergebnisAnsicht(ErgebnisTeile(ergebnis))
        }
    }

    private var wartet: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let titel {
                Text(titel)
                    .font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Label("Wartet auf Auswertung", systemImage: "clock")
                .font(titel == nil ? Font.title3.weight(.semibold) : Font.subheadline.weight(.semibold))
            Text("Scotty rechnet das Ergebnis gleich auf deinem iPhone aus.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func ergebnisAnsicht(_ teile: ErgebnisTeile) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(teile.titel)
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            if !teile.werte.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 20) {
                        ForEach(Array(teile.werte.enumerated()), id: \.offset) { _, w in
                            wert(w).fixedSize()
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(teile.werte.enumerated()), id: \.offset) { _, w in
                            wert(w).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            if let quelle = teile.quelle {
                // Woher die Werte stammen (Etikett, Produktliste, Datenbank, geschätzt …).
                Text(quelle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func wert(_ text: String) -> some View {
        Text(text)
            .font(.system(.title2, design: .rounded).weight(.semibold))
            .monospacedDigit()
    }
}

/// Ergebnistext der Zentrale („Schweinefilet · 1040 kcal · 67 g Eiweiß · Quelle: geschätzt“) zerlegt in Titel,
/// Werte und Quelle. Die Quelle ist der Teil, der mit „Quelle:“ beginnt (Vertrag 1.7); sie fehlt bei älteren Einträgen.
struct ErgebnisTeile {
    let titel: String
    let werte: [String]
    /// Woher die Werte stammen, mit dem Wort „Quelle:“ davor – so wie es angezeigt wird.
    let quelle: String?

    init(_ ergebnis: String) {
        let teile = ergebnis.components(separatedBy: "·")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let istQuelle: (String) -> Bool = { $0.lowercased().hasPrefix("quelle:") }
        let ohne = teile.filter { !istQuelle($0) }
        titel = ohne.first ?? "Ausgewertet"
        werte = Array(ohne.dropFirst())
        quelle = teile.first(where: istQuelle)
    }

    /// Ergebnis ohne den Quellen-Teil (für die kurze Zeile in der Liste).
    var ohneQuelle: String { ([titel] + werte).joined(separator: " · ") }
}

/// Foto als Streifen in voller Breite und fester Höhe (füllend beschnitten), lädt im Hintergrund.
/// Das ganze Foto zeigt das Vollbild.
struct GrossesFoto: View {
    let url: URL
    var hoehe: CGFloat = 200
    @State private var bild: CGImage?

    var body: some View {
        Color(.secondarySystemFill)
            .frame(maxWidth: .infinity)
            .frame(height: hoehe)
            .overlay {
                if let bild {
                    Image(decorative: bild, scale: 1)
                        .resizable()
                        .scaledToFill()
                } else {
                    ProgressView()
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .task(id: url) {
                let u = url
                bild = await Task.detached(priority: .userInitiated) { Bildverkleinerung.vorschau(von: u, kante: 1400) }.value
            }
    }
}

// MARK: - Vollbild mit Zoom

/// Foto im Vollbild: mit zwei Fingern zoomen, doppelt tippen vergrößert, „Fertig“ schließt.
struct VollbildFoto: View {
    let url: URL
    @Environment(\.dismiss) private var schliessen
    @State private var bild: UIImage?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let bild {
                ZoomBild(bild: bild)
                    .ignoresSafeArea()
            } else {
                ProgressView().tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button {
                schliessen()
            } label: {
                Text("Fertig")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(Color.white))
            }
            .padding(.trailing, 16)
            .padding(.top, 8)
        }
        .statusBarHidden()
        .task(id: url) {
            let u = url
            let cg = await Task.detached(priority: .userInitiated) { Bildverkleinerung.vorschau(von: u, kante: 2048) }.value
            bild = cg.map { UIImage(cgImage: $0) }
        }
    }
}

/// UIScrollView mit Bild: Pinch-Zoom bis 5-fach, Doppeltipp wechselt zwischen ganz und 2,5-fach.
struct ZoomBild: UIViewRepresentable {
    let bild: UIImage

    func makeCoordinator() -> Koordinator { Koordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = ZoomScrollAnsicht()
        let koordinator = context.coordinator
        scroll.beiLayout = { [weak koordinator] s in koordinator?.anpassen(s) }
        scroll.backgroundColor = .black
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 5
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.delegate = context.coordinator
        let iv = UIImageView(image: bild)
        iv.contentMode = .scaleAspectFit
        iv.isUserInteractionEnabled = true
        iv.isAccessibilityElement = true
        iv.accessibilityLabel = "Foto"
        scroll.addSubview(iv)
        context.coordinator.bildAnsicht = iv
        let doppel = UITapGestureRecognizer(target: context.coordinator, action: #selector(Koordinator.doppeltipp(_:)))
        doppel.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doppel)
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        context.coordinator.bildAnsicht?.image = bild
    }

    /// Meldet jedes Layout, damit das Bild bei der echten Größe eingepasst wird.
    final class ZoomScrollAnsicht: UIScrollView {
        var beiLayout: ((UIScrollView) -> Void)?
        override func layoutSubviews() {
            super.layoutSubviews()
            beiLayout?(self)
        }
    }

    @MainActor
    final class Koordinator: NSObject, UIScrollViewDelegate {
        weak var bildAnsicht: UIImageView?
        private var letzteGroesse: CGSize = .zero

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { bildAnsicht }

        func scrollViewDidZoom(_ scrollView: UIScrollView) { zentrieren(scrollView) }

        func anpassen(_ scroll: UIScrollView) {
            guard scroll.bounds.size != letzteGroesse, scroll.bounds.width > 0 else { return }
            letzteGroesse = scroll.bounds.size
            scroll.zoomScale = 1
            bildAnsicht?.frame = CGRect(origin: .zero, size: scroll.bounds.size)
            scroll.contentSize = scroll.bounds.size
            zentrieren(scroll)
        }

        private func zentrieren(_ scroll: UIScrollView) {
            guard let v = bildAnsicht else { return }
            let dx = max(0, (scroll.bounds.width - v.frame.width) / 2)
            let dy = max(0, (scroll.bounds.height - v.frame.height) / 2)
            scroll.contentInset = UIEdgeInsets(top: dy, left: dx, bottom: dy, right: dx)
        }

        @objc func doppeltipp(_ g: UITapGestureRecognizer) {
            guard let scroll = g.view as? UIScrollView else { return }
            if scroll.zoomScale > 1.01 {
                scroll.setZoomScale(1, animated: true)
            } else {
                let p = g.location(in: bildAnsicht)
                let massstab: CGFloat = 2.5
                let w = scroll.bounds.width / massstab, h = scroll.bounds.height / massstab
                scroll.zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: true)
            }
        }
    }
}

// MARK: - Löschen mit Rückfrage

private struct LoeschRueckfrage: ViewModifier {
    @Environment(ScottyKern.self) private var kern
    @Binding var eintrag: Eintrag?
    let loeschen: (Eintrag) -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Eintrag löschen?",
            isPresented: Binding(get: { eintrag != nil }, set: { if !$0 { eintrag = nil } }),
            titleVisibility: .visible,
            presenting: eintrag
        ) { e in
            Button(e.istNurText ? "Text-Eintrag löschen" : "\(e.art.name)-Foto löschen", role: .destructive) { loeschen(e) }
            Button("Abbrechen", role: .cancel) {}
        } message: { e in
            Text(e.istNurText
                 ? "Der Eintrag verschwindet vom iPhone und aus der Auswertung. Das lässt sich nicht rückgängig machen."
                 : "Das Foto verschwindet vom iPhone und aus der Auswertung. Das lässt sich nicht rückgängig machen.")
        }
    }
}

extension View {
    func loeschRueckfrage(eintrag: Binding<Eintrag?>, loeschen: @escaping (Eintrag) -> Void) -> some View {
        modifier(LoeschRueckfrage(eintrag: eintrag, loeschen: loeschen))
    }
}
