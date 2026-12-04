import SwiftUI

/// Sätze-Ansicht der offenen Übung (A7-Präzisierung): öffnet direkt nach einem Gerätefoto, Übung vorausgewählt
/// (antippen = Katalog), Werte vom letzten Mal bzw. geschätzt vorbelegt. Satz für Satz: der nächste offene Satz ist
/// hervorgehoben, ±-Tasten für Wiederholungen, großer Haken „Satz geschafft“. Jede Änderung wird sofort gespeichert;
/// in den Eintrag gehen nur bestätigte Sätze. „Kamera“ für das nächste Foto derselben Übung, „Fertig“ schließt ab.
struct SaetzeSheet: View {
    /// Ein Foto der Übung (die Sätze hängen am Träger der Gruppe).
    let eintragId: String

    @Environment(ScottyKern.self) private var kern
    @Environment(Navigation.self) private var navigation
    @Environment(\.dismiss) private var schliessen

    @State private var u: OffeneUebung?
    @State private var auswahlOffen = false
    @State private var gewichtEingabeOffen = false
    @State private var gewichtText = ""
    @State private var notizOffen = false
    @State private var notizText = ""
    @State private var vollbild: String?
    @State private var fehler: String?
    @State private var geschafft = 0
    @State private var rangfolge: [Uebungsrangfolge.Treffer] = []
    /// Letzter Wassereintrag aus dieser Ansicht (für „Zurück“).
    @State private var wasserId: String?
    @State private var wasserTipp = 0

    private var fotos: [Eintrag] {
        guard let u, let t = kern.speicher.eintrag(u.traegerId) else { return [] }
        guard let g = t.gruppe else { return [t] }
        return Fotogruppen.mitglieder(g, in: kern.speicher.eintraege)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let u {
                    inhalt(u)
                } else {
                    ProgressView()
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Sätze")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        kern.training.uebungMitKameraFortsetzen()
                        schliessen()
                    } label: {
                        // iOS 26 blendet bei Label in der Leiste den Text aus – darum Symbol + Text.
                        HStack(spacing: 6) {
                            Image(systemName: "camera.fill")
                            Text("Kamera")
                        }
                        .font(.body.weight(.semibold))
                        .padding(.horizontal, 4)
                    }
                    // Ruhig gehalten (Glas der Leiste, Schrift in Textfarbe): Grün gehört hier allein „Satz geschafft“.
                    .tint(.primary)
                    .accessibilityHint("Noch ein Foto dieser Übung, zum Beispiel vom Gewichtsstapel")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: wasserEintragen) {
                        Image(systemName: "drop.fill")
                            .foregroundStyle(.blue)
                    }
                    .accessibilityLabel("Wasser, 0,5 Liter eintragen")
                    .accessibilityHint("Die Übung bleibt offen")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fertig") {
                        kern.training.uebungAbschliessen()
                        schliessen()
                    }
                    .fontWeight(.semibold)
                }
            }
            .modifier(SaetzeDialoge(gewichtTitel: u?.geraet == .maschineUnterstuetzt ? "Unterstützung" : "Gewicht",
                                    gewichtOffen: $gewichtEingabeOffen, gewichtText: $gewichtText,
                                    notizOffen: $notizOffen, notizText: $notizText, fehler: $fehler,
                                    gewichtUebernehmen: gewichtUebernehmen, notizSichern: notizSichern))
            .navigationDestination(isPresented: $auswahlOffen) {
                KatalogAuswahl(aktuell: u?.uebung, rangfolge: rangfolge, echteUebung: kern.training.katalogUebung(zuGetippt:)) { k, name in
                    // Getippte Namen werden zum echten Namen, wenn die Übung bekannt ist.
                    let echt = k ?? name.flatMap { kern.training.katalogUebung(zuGetippt: $0) }
                    aendern { $0.waehle(echt, name: echt == nil ? name : nil, jetzt: Zeitgeber.jetzt) }
                    auswahlOffen = false
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    wasserHinweis
                    AirPodsLeiste()
                }
            }
        }
        .sensoryFeedback(.success, trigger: geschafft)
        .sensoryFeedback(.impact(weight: .light), trigger: wasserTipp)
        .task(id: wasserTipp) {
            guard wasserTipp > 0 else { return }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation(.snappy) { wasserId = nil }
        }
        // Text auf dem Foto wird im Hintergrund gelesen; ändert er die Vorauswahl, hier übernehmen.
        .onChange(of: kern.training.trainingsmodus.regel.offen) { _, neu in
            guard let neu, neu.traegerId == u?.traegerId, neu != u else { return }
            withAnimation(.snappy) { u = neu }
        }
        .onAppear {
            if u == nil {
                u = kern.training.starteUebung(fuer: eintragId)
                rangfolge = kern.training.uebungsRangfolge(fuer: u)
                if DemoStart.zeigtUebungsauswahl(kern.demoZiel) { auswahlOffen = true }
            }
        }
        .presentationDetents([.large])
    }

    private struct VollbildId: Identifiable { let id: String }

    private func gewichtUebernehmen() {
        let t = gewichtText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        if t.isEmpty {
            aendern { $0.setzeGewicht(nil, abSatz: $0.aktuellerSatz ?? 0, jetzt: Zeitgeber.jetzt) }
        } else if let g = Double(t), g.isFinite {
            aendern { $0.setzeGewicht((min(max(0, g), 500) * 100).rounded() / 100, abSatz: $0.aktuellerSatz ?? 0, jetzt: Zeitgeber.jetzt) }
        } else {
            fehler = "„\(gewichtText)“ ist keine Zahl."
        }
    }

    private func notizSichern() {
        guard let id = u?.traegerId else { return }
        do { try kern.setzeNotiz(notizText.trimmingCharacters(in: .whitespacesAndNewlines), fuer: id) }
        catch { fehler = error.localizedDescription }
    }

    private func wasserEintragen() {
        do {
            let e = try kern.wasserEintragen()
            withAnimation(.snappy) { wasserId = e.id }
            wasserTipp += 1
        } catch { fehler = error.localizedDescription }
    }

    @ViewBuilder private var wasserHinweis: some View {
        if let id = wasserId {
            HStack(spacing: 8) {
                Image(systemName: "drop.fill").foregroundStyle(.blue)
                Text("Wasser 0,5 l eingetragen").font(.subheadline.weight(.medium))
                Spacer(minLength: 8)
                Button("Zurücknehmen") {
                    do { _ = try kern.loesche(id) } catch { fehler = error.localizedDescription }
                    withAnimation(.snappy) { wasserId = nil }
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
            }
            .padding(.horizontal, 14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// Ändern und sofort speichern.
    private func aendern(_ a: (inout OffeneUebung) -> Void) {
        guard var neu = u else { return }
        a(&neu)
        withAnimation(.snappy) { u = neu }
        do { try kern.training.aktualisiereUebung(neu) } catch { fehler = error.localizedDescription }
    }

    // MARK: Inhalt

    private func inhalt(_ u: OffeneUebung) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 12) {
                    kopf(u)
                    if u.istAusdauer {
                        ausdauerKarte(u)
                    } else {
                        if u.geraet != .koerper { gewichtKarte(u) }
                        saetzeKarte(u)
                    }
                    HStack(spacing: 8) {
                        if !u.istAusdauer {
                            Button { aendern { $0.satzDazu(jetzt: Zeitgeber.jetzt) } } label: { Label("Satz dazu", systemImage: "plus") }
                                .buttonStyle(FlaechenKnopfStil())
                            Button { aendern { $0.letztenWeg(jetzt: Zeitgeber.jetzt) } } label: { Label("Satz weg", systemImage: "minus") }
                                .buttonStyle(FlaechenKnopfStil())
                                .disabled(u.saetze.count <= 1 || u.saetze.last?.bestaetigt == true)
                        }
                        Spacer(minLength: 0)
                        Button {
                            notizText = kern.speicher.eintrag(u.traegerId)?.notiz ?? ""
                            notizOffen = true
                        } label: { Label("Notiz", systemImage: "square.and.pencil") }
                            .buttonStyle(FlaechenKnopfStil())
                    }
                    Text(u.istAusdauer ? "Jede Änderung ist sofort gespeichert. Alle Angaben sind freiwillig."
                                       : "Jede Änderung ist sofort gespeichert. Ausgewertet werden nur Sätze mit Haken.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(u.istAusdauer ? "Fertig" : "Später – Sätze nicht jetzt") { schliessen() }
                        .font(.subheadline)
                        .frame(minHeight: 44)
                }
                .padding(16)
            }
            .onAppear {
                // Erst ab Satz 4 nach unten rollen, sonst bleibt die Übung oben sichtbar.
                if let i = u.aktuellerSatz, i >= 3 { proxy.scrollTo("satz-\(i)", anchor: .center) }
            }
        }
    }

    /// Nie ein Zwang zu Sätzen: „Kein Training“ und „Foto verwerfen“ liegen im „…“-Menü neben der Übung
    /// (selten gebraucht, darum nicht vor der Eingabe); „Später“ geht per Wischen.
    private func ausweg(_ u: OffeneUebung) -> some View {
        let letztes = fotos.last
        return Menu {
            if letztes?.istNurText != true {
                Button {
                    guard let id = letztes?.id else { return }
                    do {
                        try kern.training.keinTraining(id)
                        navigation.vorschauFuer = id
                        schliessen()
                    } catch { fehler = error.localizedDescription }
                } label: {
                    Label("Kein Training", systemImage: "xmark.circle")
                }
            }
            if let art = u.verbund, (u.aufZweiter ? u.bestaetigteSaetze.count : (u.andere?.bestaetigt ?? 0)) == 0 {
                Button {
                    aendern { $0.entferneZweite(jetzt: Zeitgeber.jetzt) }
                } label: {
                    Label("\(art.titel) auflösen", systemImage: "xmark")
                }
            }
            Button(role: .destructive) {
                guard let id = letztes?.id else { return }
                Task {
                    _ = try? await kern.verwerfen(id)
                    schliessen()
                }
            } label: {
                Label(letztes?.istNurText == true ? "Übung löschen" : "Foto verwerfen", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Weitere Aktionen")
        .accessibilityHint("Kein Training oder Foto verwerfen")
    }

    private func kopf(_ u: OffeneUebung) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(fotos) { f in
                            Button { vollbild = f.id } label: { EintragsMiniatur(eintrag: f, kante: 56, eckenradius: 10) }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Foto von \(Formate.uhrzeit(f.aufgenommen)) groß ansehen")
                        }
                    }
                }
                ausweg(u)
            }
            Button {
                rangfolge = kern.training.uebungsRangfolge(fuer: u)
                auswahlOffen = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: u.uebung == nil ? "wand.and.stars" : "dumbbell.fill")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(u.uebung ?? "Übung offen")
                            .font(.headline)
                            .foregroundStyle(Color.primary)
                        Text(herkunft(u))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Text("ändern").font(.subheadline).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            verbundLeiste(u)
        }
        .padding(14)
        .karte()
    }

    /// Supersatz/Verbundsatz: ohne zweite Übung ein Menü, mit ihr ein Umschalter. Nach jedem geschafften Satz
    /// springt die Ansicht von selbst zur anderen Übung.
    @ViewBuilder private func verbundLeiste(_ u: OffeneUebung) -> some View {
        if let art = u.verbund, let andere = u.andere {
            VStack(alignment: .leading, spacing: 6) {
                Text(art.titel).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    // Feste Plätze: erste Übung links, zweite rechts, hervorgehoben ist die aktuelle.
                    let aktuell = seitenKnopf(name: u.uebung, geschafft: u.bestaetigteSaetze.count, gesamt: u.saetze.count, aktiv: true) {}
                    let wechsel = seitenKnopf(name: andere.uebung, geschafft: andere.bestaetigt, gesamt: andere.saetze.count, aktiv: false) {
                        aendern { $0.wechsleSeite(jetzt: Zeitgeber.jetzt) }
                    }
                    if u.aufZweiter {
                        wechsel
                        aktuell
                    } else {
                        aktuell
                        wechsel
                    }
                }
            }
        } else {
            Menu {
                ForEach(Verbundart.allCases, id: \.self) { a in
                    Button(a.titel) {
                        // Direkt zur Kamera für die zweite Übung; dort geht auch „Übung wählen“.
                        kern.training.zweitesFotoAnfordern(a)
                        navigation.bildschirm = .kamera
                        schliessen()
                    }
                }
            } label: {
                Label("Supersatz oder Verbundsatz", systemImage: "arrow.left.arrow.right")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
        }
    }

    private func seitenKnopf(name: String?, geschafft: Int, gesamt: Int, aktiv: Bool, aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name ?? "Übung offen")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(geschafft) von \(gesamt)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(Color.primary)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .padding(.horizontal, 10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(aktiv ? Color.accentColor.opacity(0.14) : Color(.tertiarySystemFill)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(aktiv ? Color.accentColor.opacity(0.5) : .clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(aktiv ? .isSelected : [])
        .accessibilityLabel("\(name ?? "Übung offen"), \(geschafft) von \(gesamt) Sätzen")
    }

    private func herkunft(_ u: OffeneUebung) -> String {
        let wer: String = switch u.uebungQuelle {
        case .offen: "erkennt Scotty aus den Fotos"
        case .aehnlichkeit: "am Gerät wiedererkannt"
        case .plan: "vorgeschlagen für heute"
        case .nutzer: "von dir gewählt"
        }
        let werte = u.bestaetigteSaetze.isEmpty ? (u.geschaetzt ? " · Werte geschätzt" : " · Werte wie letztes Mal") : ""
        // A9: warum vorgeschlagen („Schild erkannt“, „kommt freitags nach Latziehen“ …)
        if let grund = u.grund, u.uebungQuelle != .nutzer, u.uebung != nil { return grund + werte }
        return wer + werte
    }

    // MARK: Gewicht

    private func gewichtKarte(_ u: OffeneUebung) -> some View {
        let i = u.aktuellerSatz ?? max(0, u.saetze.count - 1)
        let g = u.saetze.indices.contains(i) ? u.saetze[i].gewichtKg : nil
        let unterstuetzt = u.geraet == .maschineUnterstuetzt
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(unterstuetzt ? "Unterstützung (mehr = leichter)" : "Gewicht")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("ab Satz \(i + 1) · Schritt \(Zahlformat.gewicht(u.schritt)) kg")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                WiederholTaste(symbol: "minus", beschriftung: "Gewicht weniger", groesse: 56, aktiv: g != nil) {
                    aendern { $0.gewicht(satz: i, -1, jetzt: Zeitgeber.jetzt) }
                }
                .background(Circle().fill(Color(.tertiarySystemFill)))
                Button {
                    gewichtText = g.map { Zahlformat.zahl($0, stellen: 2) } ?? ""   // zum Eintippen genau, nicht gerundet
                    gewichtEingabeOffen = true
                } label: {
                    VStack(spacing: 0) {
                        if let g {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(Zahlformat.gewicht(g))
                                    .font(.system(size: 36, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                Text("kg").font(.headline)
                            }
                        } else {
                            Text("steht auf dem Foto").font(.headline)
                        }
                        Text("antippen zum Eintippen").font(.caption).foregroundStyle(.secondary)
                    }
                    .foregroundStyle(Color.primary)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                WiederholTaste(symbol: "plus", beschriftung: "Gewicht mehr", groesse: 56) {
                    aendern { $0.gewicht(satz: i, 1, jetzt: Zeitgeber.jetzt) }
                }
                .background(Circle().fill(Color(.tertiarySystemFill)))
            }
            .foregroundStyle(Color.primary)
            if let vomFoto = u.gewichtVomFoto, vomFoto != g {
                Button {
                    aendern { $0.setzeGewicht(vomFoto, abSatz: i, jetzt: Zeitgeber.jetzt) }
                } label: {
                    Label("\(Zahlformat.gewicht(vomFoto)) kg vom Foto gelesen – übernehmen", systemImage: "text.viewfinder")
                        .font(.footnote)
                        .frame(minHeight: 36)
                }
            }
        }
        .padding(14)
        .karte()
    }

    // MARK: Sätze

    /// Laufband, Crosstrainer, Dehnen: keine Sätze. Dauer, Tempo und Steigung per Plus und Minus, alles freiwillig –
    /// den Puls und die Zeit misst das Band ohnehin mit.
    private func ausdauerKarte(_ u: OffeneUebung) -> some View {
        let a = u.ausdauer ?? Ausdauer()
        return VStack(alignment: .leading, spacing: 4) {
            Text("Ohne Sätze").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            ausdauerZeile("Dauer", wert: a.dauerMin.map { "\($0) min" }, weniger: "Kürzer", mehr: "Länger") { richtung in
                var n = a
                let neu = (a.dauerMin ?? (richtung > 0 ? 9 : 11)) + richtung
                n.dauerMin = neu < 1 ? nil : neu
                aendern { $0.setzeAusdauer(n, jetzt: Zeitgeber.jetzt) }
            }
            Divider()
            ausdauerZeile("Tempo", wert: a.tempoKmh.map { "\(Zahlformat.zahl($0, stellen: 1)) km/h" }, weniger: "Langsamer", mehr: "Schneller") { richtung in
                var n = a
                let neu = (a.tempoKmh ?? (richtung > 0 ? 5.5 : 6.5)) + 0.5 * Double(richtung)
                n.tempoKmh = neu < 0.5 ? nil : neu
                aendern { $0.setzeAusdauer(n, jetzt: Zeitgeber.jetzt) }
            }
            Divider()
            ausdauerZeile("Steigung", wert: a.steigungProzent.map { "\(Zahlformat.zahl($0, stellen: 1)) %" }, weniger: "Flacher", mehr: "Steiler") { richtung in
                var n = a
                let neu = (a.steigungProzent ?? (richtung > 0 ? -0.5 : 0.5)) + 0.5 * Double(richtung)
                n.steigungProzent = neu < 0 ? nil : neu
                aendern { $0.setzeAusdauer(n, jetzt: Zeitgeber.jetzt) }
            }
            Text("Zählt als Training. Puls und Dauer misst das Band mit, wenn du es trägst.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 6)
        }
        .padding(14)
        .karte()
    }

    private func ausdauerZeile(_ titel: String, wert: String?, weniger: String, mehr: String,
                               aendere: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(titel).font(.footnote).foregroundStyle(.secondary)
                Text(wert ?? "–")
                    .font(.system(.title2, design: .rounded).weight(.semibold))
                    .monospacedDigit()
            }
            Spacer()
            WiederholTaste(symbol: "minus", beschriftung: weniger, groesse: 48, aktiv: wert != nil) { aendere(-1) }
                .background(Circle().fill(Color(.tertiarySystemFill)))
            WiederholTaste(symbol: "plus", beschriftung: mehr, groesse: 48) { aendere(1) }
                .background(Circle().fill(Color(.tertiarySystemFill)))
        }
        .foregroundStyle(Color.primary)
        .frame(minHeight: 56)
        .accessibilityElement(children: .contain)
    }

    private func saetzeKarte(_ u: OffeneUebung) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Sätze").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                Text("\(u.bestaetigteSaetze.count) von \(u.saetze.count) geschafft")
                    .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
            ForEach(u.saetze.indices, id: \.self) { i in
                if i == u.aktuellerSatz {
                    aktuelleZeile(u, i).id("satz-\(i)")
                } else {
                    zeile(u, i).id("satz-\(i)")
                }
            }
            if u.aktuellerSatz == nil {
                Label(u.andere?.hatOffenenSatz == true ? "Diese Übung ist fertig. Oben zur anderen wechseln." : "Alle Sätze geschafft. Tippe „Fertig“ oder „Kamera“ für die nächste Übung.", systemImage: "checkmark.seal.fill")
                    .font(.subheadline)
                    .foregroundStyle(Color.accentColor)
                    .padding(.top, 4)
            }
        }
        .padding(14)
        .karte()
    }

    private func gewichtAnzeige(_ s: OffeneUebung.PlanSatz, _ u: OffeneUebung) -> String {
        if u.geraet == .koerper { return "Körpergewicht" }
        guard let g = s.gewichtKg else { return "Gewicht laut Foto" }
        return g == 0 ? "Körpergewicht" : "\(Zahlformat.gewicht(g)) kg"
    }

    private func zeile(_ u: OffeneUebung, _ i: Int) -> some View {
        let s = u.saetze[i]
        return Button {
            if s.bestaetigt { aendern { $0.oeffne(satz: i, jetzt: Zeitgeber.jetzt) } }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: s.bestaetigt ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(s.bestaetigt ? Color.accentColor : Color(.tertiaryLabel))
                Text("Satz \(i + 1)").font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(s.wiederholungen.map(String.init) ?? "–") × · \(gewichtAnzeige(s, u))")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(s.bestaetigt ? Color.primary : Color.secondary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!s.bestaetigt)
        .accessibilityLabel("Satz \(i + 1): \(s.wiederholungen.map { "\($0) Wiederholungen" } ?? "offen"), \(gewichtAnzeige(s, u)), \(s.bestaetigt ? "geschafft, antippen zum Ändern" : "noch offen")")
    }

    private func aktuelleZeile(_ u: OffeneUebung, _ i: Int) -> some View {
        let s = u.saetze[i]
        return VStack(spacing: 10) {
            HStack {
                Text("Satz \(i + 1)").font(.headline)
                Spacer()
                Text(gewichtAnzeige(s, u)).font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                WiederholTaste(symbol: "minus", beschriftung: "Weniger Wiederholungen", groesse: 60, aktiv: (s.wiederholungen ?? 0) > 1) {
                    aendern { $0.wiederholungen(satz: i, -1, jetzt: Zeitgeber.jetzt) }
                }
                .background(Circle().fill(Color(.tertiarySystemFill)))
                VStack(spacing: 0) {
                    Text(s.wiederholungen.map(String.init) ?? "–")
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("Wiederholungen").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                WiederholTaste(symbol: "plus", beschriftung: "Mehr Wiederholungen", groesse: 60) {
                    aendern { $0.wiederholungen(satz: i, 1, jetzt: Zeitgeber.jetzt) }
                }
                .background(Circle().fill(Color(.tertiarySystemFill)))
            }
            .foregroundStyle(Color.primary)
            Button {
                geschafft += 1
                aendern { $0.bestaetigeUndWeiter(satz: i, jetzt: Zeitgeber.jetzt) }
            } label: {
                Label("Satz geschafft", systemImage: "checkmark")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(AkzentKnopfStil(volleBreite: true, hoehe: 56))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.accentColor.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.accentColor.opacity(0.5), lineWidth: 1))
    }
}

/// Eingabe-Dialoge der Sätze-Ansicht (ausgelagert, damit der Compiler den Body schnell prüft).
private struct SaetzeDialoge: ViewModifier {
    let gewichtTitel: String
    @Binding var gewichtOffen: Bool
    @Binding var gewichtText: String
    @Binding var notizOffen: Bool
    @Binding var notizText: String
    @Binding var fehler: String?
    let gewichtUebernehmen: () -> Void
    let notizSichern: () -> Void

    func body(content: Content) -> some View {
        content
            .alert(gewichtTitel, isPresented: $gewichtOffen) {
                TextField("Kilogramm", text: $gewichtText)
                    .keyboardType(.decimalPad)
                Button("Übernehmen", action: gewichtUebernehmen)
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Zum Beispiel 18 oder 4,5. Leer lassen heißt: steht auf dem Foto. Gilt für diesen und alle folgenden Sätze.")
            }
            .alert("Notiz", isPresented: $notizOffen) {
                TextField("Notiz zur Übung", text: $notizText)
                Button("Sichern", action: notizSichern)
                Button("Abbrechen", role: .cancel) {}
            }
            .alert("Hat nicht geklappt", isPresented: Binding(get: { fehler != nil }, set: { if !$0 { fehler = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(fehler ?? "")
            }
    }
}
