import SwiftUI

// MARK: Liste

/// Start: alle Testfotos, nach Mahlzeiten gebündelt (neueste zuerst).
struct FallListe: View {
    @Environment(Pruefstand.self) private var labor
    @Environment(BatterieLauf.self) private var batterie

    var body: some View {
        List {
            Section {
                LabeledContent("Sprachmodell", value: labor.modellDa ? "bereit" : "fehlt")
                LabeledContent("Gespeicherte Läufe", value: "\(labor.laeufeGespeichert)")
            } footer: {
                Text(labor.modellDa ? labor.modellName
                     : "Ohne Sprachmodell (Simulator oder älteres iPhone) läuft nur die Texterkennung.")
            }
            Section {
                @Bindable var labor = labor
                Picker("Regeln", selection: $labor.regeln) {
                    Text("Scotty (K5)").tag(EssensRegeln.k5)
                    Text("K6").tag(EssensRegeln.k6)
                    Text("K7").tag(EssensRegeln.k7)
                    Text("K8").tag(EssensRegeln.k8)
                    Text("K9").tag(EssensRegeln.k9)
                    Text("K10").tag(EssensRegeln.k10)
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Regeln")
            } footer: {
                Text(labor.regeln == .k5
                     ? "So rechnet Scotty heute."
                     : labor.regeln == .k10
                     ? "K8, dazu kennt die eigene Tabelle rund 80 Gerichte und Backwaren aus dem Bundeslebensmittelschlüssel (Börek, Maultaschen geschmälzt, Königsberger Klopse, Schupfnudeln …) mit eigenen Namen und Portionen. Sie gelten auf allen Wegen, auch in den kleinen Fragen."
                     : labor.regeln == .k9
                     ? "K8, dazu der Bundeslebensmittelschlüssel (7.140 deutsche Lebensmittel und Gerichte) als Stufe vor der blinden Schätzung: Passt die eigene Tabelle nicht oder nur ungefähr, wählt das Modell am Foto unter den passenden Einträgen. Die Portion ist dabei ein Faustwert."
                     : labor.regeln == .k8
                     ? "K7, dazu liest die Kette Notizen besser: Versteht die Wortsuche die Notiz nicht, zieht das Modell das genannte Essen heraus. Was in einem Satz mit „nicht“ steht, zählt nicht mit. Bei „nur …“ zählt vom Foto nur das gemeinte Teil."
                     : labor.regeln == .k7
                     ? "K6, dazu: Ein einzelnes Lebensmittel bestimmt das Modell über kleine Fragen mit fester Auswahl (Aufbau, Gruppe, Eintrag der Tabelle, mit Gegenprobe). Markenprodukte zählen über den Text auf der Packung. Auswahl immer als feste Auswahl statt Nummer. Mengen kommen nie vom Modell."
                     : "Neu: Kennt die Mahlzeit das Restaurant, zählt der Text auf der Verpackung direkt und das Restaurant geht vor der Marke vom Modell. Das Modell bekommt nur das Wissen der Mahlzeit. Was schon ein eigenes Foto hat, zählt nicht doppelt. Ohne Hinweis gilt die mittlere Größe. Notizen werden Zutat für Zutat gelesen.")
            }
            Section {
                Button {
                    Task { await labor.allesVergleichen() }
                } label: {
                    HStack {
                        Label("Alle Fotos vergleichen", systemImage: "checklist")
                        Spacer()
                        if labor.vergleichLaeuft { ProgressView() }
                    }
                }
                .disabled(labor.beschaeftigt || !labor.modellDa)
                if !labor.vergleich.isEmpty {
                    NavigationLink("Vergleich ansehen", value: Ziel.vergleich)
                }
            } footer: {
                Text(labor.vergleichLaeuft ? labor.vergleichStand
                     : "Rechnet alle \(labor.faelle.count) Fotos erst mit \(Pruefstand.vergleichPaar[0].name), dann mit \(Pruefstand.vergleichPaar[1].name). Dauert einige Minuten, die App dabei offen lassen.")
            }
            Section {
                NavigationLink(value: Ziel.batterie) {
                    HStack {
                        Label("Fragen-Reihe", systemImage: "list.bullet.clipboard")
                        Spacer()
                        if batterie.laeuft != nil {
                            Text("\(batterie.erledigt) von \(batterie.gesamt)")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                            ProgressView()
                        }
                    }
                }
            } footer: {
                Text("Viele kleine Fragen an jedes Foto, um zu sehen, was das Sprachmodell kann und was nicht.")
            }
            if labor.faelle.isEmpty {
                Section {
                    Text("Keine Testfotos eingepackt. Am Mac „pruefstand-faelle.py“ laufen lassen und neu bauen.")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(labor.mahlzeiten) { m in
                Section {
                    if m.faelle.count > 1 {
                        NavigationLink(value: m) {
                            HStack {
                                Label("Mahlzeit Schritt für Schritt", systemImage: "list.number")
                                Spacer()
                                if labor.mahlzeitLaeuft == m.id { ProgressView() }
                            }
                        }
                    }
                    ForEach(m.faelle) { f in
                        NavigationLink(value: f) { FallZeile(fall: f) }
                    }
                } header: {
                    Text("\(Zahl.tag(m.beginn)) · \(Zahl.uhrzeit(m.beginn))" + (m.faelle.count > 1 ? " · \(m.faelle.count) Fotos" : ""))
                } footer: {
                    if m.faelle.count > 1 { MahlzeitSumme(mahlzeit: m) }
                }
            }
        }
        .navigationTitle("Prüfstand")
        .navigationDestination(for: Fall.self) { FallDetail(fall: $0) }
        .navigationDestination(for: FallMahlzeit.self) { MahlzeitAblaufAnsicht(mahlzeit: $0) }
        .navigationDestination(for: Ziel.self) { ziel in
            switch ziel {
            case .vergleich: VergleichAnsicht()
            case .batterie: BatterieAnsicht()
            }
        }
    }
}

enum Ziel: Hashable { case vergleich, batterie }

// MARK: Vergleich alt gegen neu gegen Claude

struct VergleichAnsicht: View {
    @Environment(Pruefstand.self) private var labor

    var body: some View {
        let z = labor.vergleich
        let mitClaude = z.filter { $0.claudeKcal != nil }
        List {
            Section {
                LabeledContent(Pruefstand.vergleichPaar[0].name, value: "\(mitClaude.filter { Zahl.passt($0.altKcal, $0.claudeKcal) == true }.count) von \(mitClaude.count) passen")
                LabeledContent(Pruefstand.vergleichPaar[1].name, value: "\(mitClaude.filter { Zahl.passt($0.neuKcal, $0.claudeKcal) == true }.count) von \(mitClaude.count) passen")
            } header: {
                Text("Fotos, die zu Claude passen")
            } footer: {
                Text("Passt heißt: höchstens 10 % oder 25 kcal neben Claudes Wert.")
            }
            Section("Summe aller Fotos") {
                LabeledContent(Pruefstand.vergleichPaar[0].name, value: "\(Zahl.kcal(mitClaude.compactMap(\.altKcal).reduce(0, +))) kcal")
                LabeledContent(Pruefstand.vergleichPaar[1].name, value: "\(Zahl.kcal(mitClaude.compactMap(\.neuKcal).reduce(0, +))) kcal")
                LabeledContent("Claude", value: "\(Zahl.kcal(mitClaude.compactMap(\.claudeKcal).reduce(0, +))) kcal")
            }
            Section {
                ForEach(z) { zeile in
                    if let f = labor.faelle.first(where: { $0.id == zeile.fallId }) {
                        NavigationLink(value: f) { VergleichZeileAnsicht(zeile: zeile) }
                    }
                }
            } header: {
                Text("Jedes Foto: \(Pruefstand.vergleichPaar[0].name) · \(Pruefstand.vergleichPaar[1].name) · Claude")
            }
        }
        .navigationTitle("Vergleich")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct VergleichZeileAnsicht: View {
    let zeile: VergleichZeile

    var body: some View {
        HStack(spacing: 12) {
            Miniatur(id: zeile.fallId, kante: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(zeile.neuText ?? "–").lineLimit(2)
                Text("\(Zahl.tag(zeile.zeit)) \(Zahl.uhrzeit(zeile.zeit)) · Claude: \(zeile.claudeText ?? "–")")
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                if zeile.altText != zeile.neuText {
                    Text("\(Pruefstand.vergleichPaar[0].name): \(zeile.altText ?? "–")").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                wert(zeile.altKcal, fett: false)
                wert(zeile.neuKcal, fett: true)
                Text(Zahl.kcal(zeile.claudeKcal)).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .padding(.vertical, 2)
    }

    private func wert(_ kcal: Double?, fett: Bool) -> some View {
        HStack(spacing: 4) {
            if let p = Zahl.passt(kcal, zeile.claudeKcal) {
                Image(systemName: p ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.footnote).foregroundStyle(p ? .green : .orange)
            }
            Text(Zahl.kcal(kcal)).font(fett ? .body.weight(.semibold) : .footnote).monospacedDigit()
                .foregroundStyle(fett ? .primary : .secondary)
        }
    }
}

// MARK: Mahlzeit Schritt für Schritt

/// Der Ablauf einer Mahlzeit: Foto für Foto, mit dem, was die Mahlzeit inzwischen weiß. Lernt sie etwas Neues
/// (z. B. „McDonald's“), werden die früheren Fotos damit neu gerechnet.
struct MahlzeitAblaufAnsicht: View {
    let mahlzeit: FallMahlzeit
    @Environment(Pruefstand.self) private var labor

    var body: some View {
        let a = labor.ablauf(mahlzeit)
        let dran = labor.naechstes(mahlzeit)
        List {
            Section {
                LabeledContent("Restaurant", value: a.wissen.restaurant ?? "noch unbekannt")
                LabeledContent("Regeln", value: labor.regeln.name)
            } header: {
                Text("Was die Mahlzeit weiß")
            } footer: {
                if let q = a.wissen.quelle { Text("Erkannt an: \(q)") }
            }

            Section {
                Button {
                    Task { await labor.ablaufSchritt(mahlzeit) }
                } label: {
                    Label(schrittTitel(dran, a), systemImage: "forward.frame.fill")
                }
                .disabled(labor.beschaeftigt || dran == nil)
                Button {
                    Task { await labor.ablaufDurchlaufen(mahlzeit) }
                } label: {
                    HStack {
                        Label("Alles durchlaufen", systemImage: "play.fill")
                        Spacer()
                        if labor.mahlzeitLaeuft == mahlzeit.id { ProgressView() }
                    }
                }
                .disabled(labor.beschaeftigt || dran == nil)
                Button(role: .destructive) {
                    labor.ablaufZuruecksetzen(mahlzeit)
                } label: {
                    Label("Von vorn anfangen", systemImage: "arrow.counterclockwise")
                }
                .disabled(labor.beschaeftigt || a.ereignisse.isEmpty)
            }

            Section {
                if a.ereignisse.isEmpty {
                    Text("Noch nichts gerechnet.").foregroundStyle(.secondary)
                }
                ForEach(a.ereignisse) { e in
                    if let f = mahlzeit.faelle.first(where: { $0.id == e.fallId }) {
                        NavigationLink(value: f) {
                            EreignisZeile(ereignis: e, claude: f.claude?.kcal, letztes: letztes(e, a),
                                          gezaehlt: letztes(e, a) ? labor.gezaehlt(f) : nil,
                                          ohne: letztes(e, a) ? labor.nichtGezaehlt(f).map(\.posten.name) : [])
                        }
                    }
                }
                if let id = labor.laeuft, let f = mahlzeit.faelle.first(where: { $0.id == id }) {
                    HStack(spacing: 12) {
                        ProgressView().frame(width: 44)
                        Text("Foto \(Zahl.uhrzeit(f.zeit)) wird gerechnet …").foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Ablauf")
            } footer: {
                if a.fertig { Text("Fertig: Kein Foto hat mehr etwas Neues zur Mahlzeit beigetragen.") }
            }

            Section("Summe") {
                let gelaufen = mahlzeit.faelle.compactMap { labor.gezaehlt($0) }
                let iphone = gelaufen.reduce(0, +)
                LabeledContent("iPhone (\(gelaufen.count) von \(mahlzeit.faelle.count) Fotos)", value: "\(Zahl.kcal(iphone)) kcal")
                LabeledContent("Claude", value: "\(Zahl.kcal(mahlzeit.claudeKcal)) kcal")
            }

            let raus = mahlzeit.faelle.flatMap { f in labor.nichtGezaehlt(f).map { (f, $0.posten, $0.eigenesFoto) } }
            if !raus.isEmpty {
                Section {
                    ForEach(raus, id: \.1.id) { f, p, eigenes in
                        NavigationLink(value: f) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(p.name) · \(Zahl.kcal(p.kcal)) kcal")
                                Text("auf Foto \(Zahl.uhrzeit(f.zeit)) im Hintergrund, hat ein eigenes Foto (\(Zahl.uhrzeit(eigenes.zeit)))")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Nicht gezählt")
                } footer: {
                    Text("Auf der Foto-Seite kannst du ein Teil wieder mitzählen.")
                }
            }
        }
        .navigationTitle("\(Zahl.tag(mahlzeit.beginn)) · \(Zahl.uhrzeit(mahlzeit.beginn))")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func schrittTitel(_ dran: (fall: Fall, erneut: Bool)?, _ a: MahlzeitAblauf) -> String {
        guard let dran else { return a.ereignisse.isEmpty ? "Nächster Schritt" : "Alles gerechnet" }
        let zeit = Zahl.uhrzeit(dran.fall.zeit)
        if dran.erneut { return "Foto \(zeit) neu rechnen (jetzt mit \(a.wissen.restaurant ?? "neuem Wissen"))" }
        return "Foto \(zeit) rechnen"
    }

    /// Ist das der letzte (gültige) Stand dieses Fotos?
    private func letztes(_ e: AblaufEreignis, _ a: MahlzeitAblauf) -> Bool {
        a.ereignisse.last { $0.fallId == e.fallId }?.id == e.id
    }
}

private struct EreignisZeile: View {
    let ereignis: AblaufEreignis
    let claude: Double?
    let letztes: Bool
    /// Kalorien, wie sie in der Mahlzeit zählen (nur beim letzten Stand des Fotos).
    var gezaehlt: Double?
    /// Teile, die nicht mitzählen, weil sie ein eigenes Foto haben.
    var ohne: [String] = []

    var body: some View {
        HStack(spacing: 12) {
            Miniatur(id: ereignis.fallId, kante: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(ereignis.ergebnis.isEmpty ? "Nichts erkannt" : ereignis.ergebnis).lineLimit(2)
                    .foregroundStyle(letztes ? .primary : .secondary)
                Text(unterzeile).font(.footnote).foregroundStyle(.secondary)
                if let g = ereignis.gelernt {
                    Label("Neu für die Mahlzeit: \(g)", systemImage: "lightbulb.fill")
                        .font(.footnote).foregroundStyle(.green)
                }
                if !ohne.isEmpty {
                    Label("Nicht gezählt: \(ohne.joined(separator: ", ")) (eigenes Foto)", systemImage: "minus.circle")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 4) {
                    if letztes, let p = Zahl.passt(gezaehlt ?? ereignis.kcal, claude) {
                        Image(systemName: p ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(p ? .green : .orange)
                    }
                    Text(Zahl.kcal(gezaehlt ?? ereignis.kcal)).font(.body.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(letztes ? .primary : .secondary)
                        .strikethrough(!letztes)
                }
                Text(Zahl.kcal(claude)).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .padding(.vertical, 2)
    }

    private var unterzeile: String {
        var t = [Zahl.uhrzeit(ereignis.fotoZeit)]
        if ereignis.erneut {
            t.append("neu gerechnet mit \(ereignis.wissenDabei ?? "neuem Wissen")")
            if let v = ereignis.vorher { t.append("vorher: \(v.isEmpty ? "nichts" : v) \(Zahl.kcal(ereignis.vorherKcal)) kcal") }
        } else {
            t.append(ereignis.wissenDabei.map { "mit \($0)" } ?? "ohne Vorwissen")
        }
        return t.joined(separator: " · ")
    }
}

/// Summe der Mahlzeit: iPhone (soweit gelaufen) gegen Claude.
private struct MahlzeitSumme: View {
    let mahlzeit: FallMahlzeit
    @Environment(Pruefstand.self) private var labor

    var body: some View {
        let gelaufen = mahlzeit.faelle.compactMap { labor.gezaehlt($0) }
        let iphone = gelaufen.reduce(0, +)
        let claude = Zahl.kcal(mahlzeit.claudeKcal)
        if gelaufen.isEmpty {
            Text("Claude: \(claude) kcal")
        } else {
            Text("iPhone: \(Zahl.kcal(iphone)) kcal (\(gelaufen.count) von \(mahlzeit.faelle.count) Fotos) · Claude: \(claude) kcal")
        }
    }
}

private struct Miniatur: View {
    let id: String
    var kante: CGFloat = 56
    @State private var bild: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(Color(.tertiarySystemFill))
            if let bild {
                Image(uiImage: bild).resizable().scaledToFill()
            }
        }
        .frame(width: kante, height: kante)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .task(id: id) {
            let id = id
            bild = await Task.detached { FallLager.bild(id, kante: 200) }.value
        }
    }
}

private struct FallZeile: View {
    let fall: Fall
    @Environment(Pruefstand.self) private var labor

    var body: some View {
        let erg = labor.ergebnisse[fall.id]
        let iphone = labor.gezaehlt(fall)
        HStack(spacing: 12) {
            Miniatur(id: fall.id)
            VStack(alignment: .leading, spacing: 2) {
                Text(erg.map { $0.posten.map(\.name).joined(separator: ", ") } ?? "Noch nicht gelaufen")
                    .foregroundStyle(erg == nil ? .secondary : .primary)
                    .lineLimit(2)
                Text([Zahl.uhrzeit(fall.zeit), fall.notiz.isEmpty ? nil : "„\(fall.notiz)“"].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                if let c = fall.claude {
                    Text("Claude: \(c.text)").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if labor.laeuft == fall.id {
                ProgressView()
            } else {
                VStack(alignment: .trailing, spacing: 2) {
                    HStack(spacing: 4) {
                        if let p = Zahl.passt(iphone, fall.claude?.kcal) {
                            Image(systemName: p ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .foregroundStyle(p ? .green : .orange)
                                .accessibilityLabel(p ? "passt zu Claude" : "weicht von Claude ab")
                        }
                        Text(Zahl.kcal(iphone)).font(.body.weight(.semibold)).monospacedDigit()
                    }
                    Text(Zahl.kcal(fall.claude?.kcal)).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: Ein Foto

struct FallDetail: View {
    let fall: Fall
    @Environment(Pruefstand.self) private var labor
    @State private var bild: UIImage?
    @State private var mitNachbarn = true
    @State private var vorgabe: RestaurantVorgabe = .automatisch
    @State private var frage = "Was steht auf der Verpackung? Welches Restaurant oder welche Marke ist das?"

    var body: some View {
        let erg = labor.ergebnisse[fall.id]
        let schritte = (labor.mitschrift[fall.id] ?? []).sorted { $0.nr < $1.nr }
        let laeuftHier = labor.laeuft == fall.id
        List {
            Section {
                if let bild {
                    Image(uiImage: bild).resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 340)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }
                LabeledContent("Aufgenommen", value: "\(Zahl.tag(fall.zeit)), \(Zahl.uhrzeit(fall.zeit))")
                LabeledContent("Art laut Scotty", value: fall.essensArt == .getraenk ? "Getränk" : "Essen")
                if !fall.notiz.isEmpty { zeile("Deine Notiz", fall.notiz, nil) }
                if let c = fall.claude { zeile("Claude (Maßstab)", c.text, c.kcal) }
                if let c = fall.app { zeile("Scotty bisher", c.text, c.kcal) }
            }

            Section {
                knopf("Text lesen", "text.viewfinder") { await labor.textLesen(fall) }
                knopf("Modell fragen: Was ist das?", "questionmark.bubble") {
                    await labor.modellFragen(fall, mitNachbarn: mitNachbarn)
                }
                knopf("Modell fragen: Welches McDonald's-Produkt?", "list.bullet") {
                    await labor.produktWaehlen(fall, restaurant: "McDonald's")
                }
            } header: {
                Text("Einzelne Schritte")
            } footer: {
                Text("„Text lesen“ läuft ohne Sprachmodell. Die beiden Fragen sind genau die, die Scotty dem Modell stellt.")
            }

            Section {
                TextField("Frage ans Modell", text: $frage, axis: .vertical).lineLimit(2...5)
                knopf("Eigene Frage stellen", "text.bubble") { await labor.freieFrage(fall, frage: frage) }
                    .disabled(frage.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: {
                Text("Eigene Frage")
            }

            Section {
                Toggle("Nachbarfotos als Hinweis", isOn: $mitNachbarn)
                Picker("Restaurant", selection: $vorgabe) {
                    ForEach(RestaurantVorgabe.allCases) { Text($0.rawValue).tag($0) }
                }
                knopf("Kette laufen lassen", "play.fill") {
                    await labor.kette(fall, mitNachbarn: mitNachbarn, vorgabe: vorgabe)
                }
            } header: {
                Text("Ganze Kette (Regeln: \(labor.regeln.name))")
            } footer: {
                let nachbarn = labor.umfeld(fuer: fall)
                Text(nachbarn.isEmpty ? "Noch kein anderes Foto dieser Mahlzeit gelaufen."
                     : "Bisher in dieser Mahlzeit erkannt: \(nachbarn.joined(separator: ", "))")
            }

            if let erg {
                Section("Ergebnis") {
                    let raus = labor.nichtGezaehlt(fall)
                    ForEach(erg.posten) { p in
                        let eigenes = raus.first { $0.posten.id == p.id }?.eigenesFoto
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.zeilenTitel).strikethrough(eigenes != nil)
                                    .foregroundStyle(eigenes == nil ? .primary : .secondary)
                                if let eigenes {
                                    Text("Nicht gezählt: hat ein eigenes Foto (\(Zahl.uhrzeit(eigenes.zeit)))")
                                        .font(.footnote).foregroundStyle(.secondary)
                                } else {
                                    Text("Quelle: \(GeraetAuswertung.quelleText(p.quelle))").font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 8)
                            Text("\(Zahl.kcal(p.kcal)) kcal").monospacedDigit().foregroundStyle(.secondary)
                                .strikethrough(eigenes != nil)
                        }
                        if eigenes != nil {
                            Button("Trotzdem mitzählen") { labor.trotzdem.insert(p.id) }
                        } else if labor.trotzdem.contains(p.id) {
                            Button("Wieder nicht mitzählen") { labor.trotzdem.remove(p.id) }
                        }
                    }
                    let summe = labor.gezaehlt(fall) ?? 0
                    HStack {
                        Text("iPhone").fontWeight(.semibold)
                        Spacer()
                        if let p = Zahl.passt(summe, fall.claude?.kcal) {
                            Image(systemName: p ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .foregroundStyle(p ? .green : .orange)
                        }
                        Text("\(Zahl.kcal(summe)) kcal").fontWeight(.semibold).monospacedDigit()
                    }
                    if let c = fall.claude?.kcal {
                        LabeledContent("Claude", value: "\(Zahl.kcal(c)) kcal")
                    }
                }
            }

            Section {
                if schritte.isEmpty && !laeuftHier {
                    Text("Noch nichts gelaufen. Starte oben einen Schritt.").foregroundStyle(.secondary)
                }
                ForEach(schritte) { SchrittZeile(schritt: $0) }
                if laeuftHier {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("\(labor.laeuftWas) läuft …").foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Mitschrift")
            } footer: {
                if !schritte.isEmpty { Text("Jeder Lauf wird gespeichert und später am Mac ausgewertet.") }
            }
        }
        .navigationTitle(Zahl.uhrzeit(fall.zeit))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: fall.id) {
            let id = fall.id
            bild = await Task.detached { FallLager.bild(id, kante: 1200) }.value
        }
    }

    private func zeile(_ titel: String, _ text: String, _ kcal: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(titel).font(.footnote).foregroundStyle(.secondary)
                Spacer()
                if let kcal { Text("\(Zahl.kcal(kcal)) kcal").font(.footnote).monospacedDigit().foregroundStyle(.secondary) }
            }
            Text(text).font(.subheadline).textSelection(.enabled)
        }
    }

    private func knopf(_ titel: String, _ symbol: String, _ arbeit: @escaping @MainActor () async -> Void) -> some View {
        Button {
            Task { await arbeit() }
        } label: {
            Label(titel, systemImage: symbol)
        }
        .disabled(labor.beschaeftigt)
    }
}

/// Ein Schritt der Mitschrift: was geschah, was hineinging, was herauskam, wie lange es dauerte.
private struct SchrittZeile: View {
    let schritt: EssensProtokoll.Schritt
    @State private var ganz = false

    private var symbol: (String, Color) {
        switch schritt.art {
        case "text": ("text.viewfinder", .blue)
        case "modell": ("sparkles", .purple)
        case "ergebnis": ("checkmark.circle.fill", .green)
        case "fehler": ("exclamationmark.triangle.fill", .orange)
        default: ("arrow.triangle.branch", .secondary)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: symbol.0).foregroundStyle(symbol.1).frame(width: 22)
                Text(schritt.was).font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                if let s = schritt.sekunden {
                    Text("\(s.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "de_DE")))) s")
                        .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            if let e = schritt.eingabe, !e.isEmpty {
                Text(e).font(.footnote).foregroundStyle(.secondary).lineLimit(ganz ? nil : 4)
            }
            if let a = schritt.ausgabe, !a.isEmpty {
                Text(a).font(.footnote.monospaced()).lineLimit(ganz ? nil : 8)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { ganz.toggle() }
        .textSelection(.enabled)
        .accessibilityElement(children: .combine)
    }
}
