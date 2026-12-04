import SwiftUI

/// Wecker planen: oben groß der nächste Wecker mit der passenden Einschlafzeit, darunter die Woche auf einen Blick,
/// die Wecker selbst und wie die letzten Nächte endeten (vom Wecker oder von selbst).
struct WeckerAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(\.openURL) private var oeffneURL
    @State private var planer = WeckerPlaner.shared
    @State private var bearbeite: Wecker?
    @State private var netzGesehen = UserDefaults.standard.bool(forKey: "weckerNetzGesehen")

    /// Wecker im System nachziehen (nur im Vordergrund aufrufen). Einmalige, die geklingelt haben, gehen aus
    /// (Regeln: `WeckerRechnung.sollAbgleichen`, `WeckerRechnung.nachAbgleich`).
    @MainActor
    static func stellen(_ kern: ScottyKern) async {
        guard WeckerRechnung.sollAbgleichen(demo: kern.demoZiel != nil, wecker: kern.wecker.wecker,
                                            gestellt: WeckerPlaner.shared.gestellt,
                                            erlaubt: WeckerPlaner.shared.erlaubnis == .erlaubt) else { return }
        let erledigt = await WeckerPlaner.shared.abgleichen(kern.wecker.wecker, kalender: kern.band.kalender)
        if !erledigt.isEmpty {
            kern.wecker.wecker = WeckerRechnung.nachAbgleich(kern.wecker.wecker, erledigt: erledigt)
        }
        kern.spiegel.weckerAblegen()
    }

    private var erlaubt: Bool { kern.demoZiel != nil || planer.erlaubnis == .erlaubt }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                naechsterKarte
                if !kern.wecker.wecker.isEmpty { wochenKarte }
                erlaubnisKarte
                ForEach(kern.wecker.wecker.sorted { $0.minuten < $1.minuten }) { w in
                    weckerKarte(w)
                }
                if erlaubt, !netzGesehen, kern.wecker.wecker.contains(where: \.an) { netzKarte }
                Button {
                    bearbeite = vorschlag
                } label: {
                    Label("Wecker hinzufügen", systemImage: "plus")
                }
                .buttonStyle(AkzentKnopfStil(volleBreite: true, hoehe: 50))
                .padding(.top, 4)
                aufwachKarte
                RechnungsZeile("Warum kein Schlafphasenwecker?", abschnitte: [
                    RechnungsAbschnitt(
                        titel: "Bewusst weggelassen",
                        text: "Ein Wecker, der dich im Leichtschlaf etwas früher weckt, klingt gut, bringt nach allem, was sich dazu finden lässt, aber wenig: Der Vorteil ist nicht belegt, und die Erkennung der Schlafphase in Echtzeit ist grob."),
                    RechnungsAbschnitt(
                        titel: "Was es kosten würde",
                        text: "Scotty müsste die ganze Nacht laufen und das Band live lesen. Das kostet Akku am iPhone und am Band, und reißt die Verbindung ab, klingelt doch nur der feste Wecker."),
                    RechnungsAbschnitt(
                        titel: "Was Scotty stattdessen macht",
                        text: "Der Wecker klingelt zur festen Zeit, zuverlässig über das System. Scotty hält fest, ob du vom Wecker oder von selbst aufgewacht bist, und zeigt dir, wann du einschlafen solltest, damit die Nacht reicht."),
                ])
                .padding(.top, 4)
                DemoUntenMarke()
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .demoAnker()
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Wecker")
        .sheet(item: $bearbeite) { w in
            WeckerBearbeiten(wecker: w, neu: !kern.wecker.wecker.contains { $0.id == w.id }, trainingstage: kern.einstellungen.trainingstage) { ergebnis in
                sichern(w, ergebnis)
            }
        }
        .task {
            // Nur für Bildschirmfotos: das Blatt „Wecker ändern“ aufschlagen.
            if kern.demoZiel == "wecker-aendern" { bearbeite = kern.wecker.wecker.first }
            guard kern.demoZiel == nil else { return }
            planer.pruefen()
            await Self.stellen(kern)
        }
    }

    /// Vorschlag für einen neuen Wecker: die Trainingstage, eine Dreiviertelstunde vor dem Training.
    private var vorschlag: Wecker {
        let e = kern.einstellungen
        if kern.wecker.wecker.isEmpty, !e.trainingstage.isEmpty {
            return Wecker(minuten: max(0, e.trainingsbeginnMinuten - 45), tage: e.trainingstage, name: "Training")
        }
        return Wecker(minuten: 7 * 60, tage: [])
    }

    private func sichern(_ alt: Wecker, _ ergebnis: WeckerBearbeiten.Ergebnis) {
        var liste = kern.wecker.wecker.filter { $0.id != alt.id }
        if case .sichern(let neu) = ergebnis { liste.append(neu) }
        kern.wecker.wecker = liste
        Task {
            if kern.demoZiel == nil, planer.erlaubnis == .unbekannt, liste.contains(where: \.an) { await planer.anfragen() }
            await Self.stellen(kern)
        }
    }

    // MARK: Nächster Wecker

    private var naechsterKarte: some View {
        TimelineView(.periodic(from: .now, by: 30)) { takt in
            let jetzt = Zeitgeber.von(takt.date)
            let k = kern.band.kalender
            VStack(alignment: .leading, spacing: 14) {
                if let n = WeckerRechnung.naechster(kern.wecker.wecker, jetzt: jetzt, kalender: k) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nächster Wecker")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(n.wecker.uhrzeit)
                            .font(.system(size: 68, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        Text("\(Self.tagName(n.zeit, jetzt: jetzt, kalender: k)) · \(WeckerRechnung.inText(von: jetzt, bis: n.zeit))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    Divider()
                    let bedarf = kern.einstellungen.schlafbedarfMinuten
                    let bett = WeckerRechnung.bettzeit(weckzeit: n.zeit, bedarfMin: bedarf)
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "bed.double.fill")
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(bett > jetzt ? "Spätestens um \(Formate.uhrzeit(bett)) einschlafen" : "Jetzt schlafen bringt noch \(UebersichtRechnung.dauerText(minuten: max(0, n.zeit.timeIntervalSince(jetzt) / 60)))")
                                .font(.body.weight(.medium))
                            Text("für deinen Schlafbedarf von \(UebersichtRechnung.dauerText(minuten: Double(bedarf)))")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Nächster Wecker")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text("Keiner")
                            .font(.system(size: 52, weight: .bold, design: .rounded))
                        Text(kern.wecker.wecker.isEmpty ? "Leg unten deinen ersten Wecker an." : "Alle Wecker sind aus. Du wachst von selbst auf.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .karte()
            .accessibilityElement(children: .combine)
        }
    }

    /// „Heute“, „Morgen“ oder der Wochentag.
    static func tagName(_ zeit: Date, jetzt: Date, kalender: Calendar) -> String {
        if kalender.isDate(zeit, inSameDayAs: jetzt) { return "Heute" }
        if let morgen = kalender.date(byAdding: .day, value: 1, to: jetzt), kalender.isDate(zeit, inSameDayAs: morgen) { return "Morgen" }
        return zeit.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "de_DE")))
    }

    // MARK: Woche

    private var wochenKarte: some View {
        let k = kern.band.kalender
        let heute = k.component(.weekday, from: Zeitgeber.jetzt)
        return HStack(alignment: .top, spacing: 0) {
            ForEach(Wochentage.reihenfolge, id: \.self) { tag in
                let zeit = kern.wecker.wecker.filter { $0.an && $0.tage.contains(tag) }.map(\.minuten).min()
                VStack(spacing: 6) {
                    Text(Wochentage.kurz(tag))
                        .font(.caption.weight(tag == heute ? .bold : .regular))
                        .foregroundStyle(tag == heute ? Color.primary : Color.secondary)
                    ZStack {
                        Circle()
                            .fill(zeit != nil ? Color.accentColor : Color.clear)
                        Circle()
                            .strokeBorder(zeit != nil ? Color.clear : Color(.systemFill), lineWidth: 2)
                        Image(systemName: zeit != nil ? "alarm.fill" : "moon.zzz")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(zeit != nil ? Color(.systemBackground) : Color(.tertiaryLabel))
                    }
                    .frame(width: 34, height: 34)
                    Text(zeit.map { String(format: "%02d:%02d", $0 / 60, $0 % 60) } ?? "frei")
                        .font(.caption2.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(zeit != nil ? Color.primary : Color.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Wochentage.lang(tag))
                .accessibilityValue(zeit.map { "Wecker um " + String(format: "%02d:%02d", $0 / 60, $0 % 60) } ?? "kein Wecker")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .karte()
    }

    // MARK: Erlaubnis und Netz

    @ViewBuilder
    private var erlaubnisKarte: some View {
        if kern.demoZiel == nil, !kern.wecker.wecker.isEmpty, planer.erlaubnis != .erlaubt {
            VStack(alignment: .leading, spacing: 10) {
                KartenHinweis(symbol: "exclamationmark.triangle",
                              text: planer.erlaubnis == .abgelehnt
                                ? "Wecker sind für Scotty nicht erlaubt. So klingelt nichts. Schalte „Wecker“ in den iOS-Einstellungen unter Scotty ein."
                                : "Damit die Wecker klingeln, braucht Scotty einmal deine Erlaubnis.")
                Button(planer.erlaubnis == .abgelehnt ? "Einstellungen öffnen" : "Wecker erlauben") {
                    if planer.erlaubnis == .abgelehnt {
                        if let url = URL(string: UIApplication.openSettingsURLString) { oeffneURL(url) }
                    } else {
                        Task {
                            await planer.anfragen()
                            await Self.stellen(kern)
                        }
                    }
                }
                .buttonStyle(AkzentKnopfStil())
            }
            .kartenInhalt()
        }
        if let fehler = planer.fehler {
            KartenHinweis(symbol: "exclamationmark.triangle", text: fehler)
                .kartenInhalt()
        }
    }

    private var netzKarte: some View {
        VStack(alignment: .leading, spacing: 10) {
            KartenHinweis(symbol: "lifepreserver",
                          text: "Für die ersten Nächte: Lass deinen Wecker in der Uhr-App zur Sicherheit stehen. Die Wecker aus Scotty sind neu und auf deinem iPhone noch nicht erprobt.")
            Button("Verstanden") {
                UserDefaults.standard.set(true, forKey: "weckerNetzGesehen")
                withAnimation(.snappy) { netzGesehen = true }
            }
            .buttonStyle(FlaechenKnopfStil())
        }
        .kartenInhalt()
    }

    // MARK: Ein Wecker

    private func weckerKarte(_ w: Wecker) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                bearbeite = w
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(w.uhrzeit)
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(w.an ? Color.primary : Color.secondary)
                    Text([w.name == w.tageText ? nil : w.name, w.tageText].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öffnet den Wecker zum Ändern")
            Toggle("Wecker \(w.uhrzeit)", isOn: Binding(
                get: { w.an },
                set: { an in
                    var neu = w
                    neu.an = an
                    sichern(w, .sichern(neu))
                }))
                .labelsHidden()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .karte()
    }

    // MARK: So bist du aufgewacht

    @ViewBuilder
    private var aufwachKarte: some View {
        let naechte = Array(kern.wecker.naechte.prefix(7))
        if !naechte.isEmpty {
            let selbst = naechte.filter { $0.art == .selbst }.count
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("So bist du aufgewacht")
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 8)
                    Text("\(selbst) von \(naechte.count) von selbst")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                VStack(spacing: 10) {
                    ForEach(naechte) { n in
                        HStack(spacing: 12) {
                            Image(systemName: n.art.symbol)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(n.art == .selbst ? Color.accentColor : Color.primary)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(n.art == .selbst ? Color.accentColor.opacity(0.15) : Color(.tertiarySystemFill)))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(n.art.text.prefix(1).uppercased() + n.art.text.dropFirst())
                                    .font(.body.weight(.medium))
                                Text(VertragsZeit.tag(n.datum).map(Formate.tagKurz) ?? n.datum)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(Formate.uhrzeit(n.aufgewacht))
                                    .font(.body.weight(.semibold))
                                    .monospacedDigit()
                                if let w = n.weckzeit {
                                    Text("Wecker \(Formate.uhrzeit(w))")
                                        .font(.footnote)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .karte()
            .padding(.top, 8)
        }
    }
}

// MARK: - Bearbeiten

/// Wecker anlegen oder ändern: Uhrzeit am Rad, Tage als sieben runde Knöpfe, Schnellwahl darüber.
struct WeckerBearbeiten: View {
    enum Ergebnis { case sichern(Wecker), loeschen }

    @State var wecker: Wecker
    let neu: Bool
    let trainingstage: Set<Int>
    let fertig: (Ergebnis) -> Void
    @Environment(\.dismiss) private var schliessen
    @State private var loeschenFragen = false

    private var zeit: Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: wecker.minuten / 60, minute: wecker.minuten % 60, second: 0, of: Zeitgeber.jetzt) ?? Zeitgeber.jetzt },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                wecker.minuten = (c.hour ?? 7) * 60 + (c.minute ?? 0)
            })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    DatePicker("Uhrzeit", selection: zeit, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                        .karte()

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Tage")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 0) {
                            ForEach(Wochentage.reihenfolge, id: \.self) { tag in
                                let an = wecker.tage.contains(tag)
                                Button {
                                    if an { wecker.tage.remove(tag) } else { wecker.tage.insert(tag) }
                                } label: {
                                    Text(Wochentage.kurz(tag))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(an ? Color(.systemBackground) : Color.primary)
                                        .frame(width: 40, height: 40)
                                        .background(Circle().fill(an ? Color.accentColor : Color(.tertiarySystemFill)))
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Wochentage.lang(tag))
                                .accessibilityAddTraits(an ? .isSelected : [])
                            }
                        }
                        // Sieben Kreise passen nur bis xxxLarge in eine Zeile; darüber bleibt die Größe (VoiceOver liest
                        // die vollen Tagesnamen).
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                if !trainingstage.isEmpty { schnell("Trainingstage", trainingstage) }
                                schnell("Werktags", [2, 3, 4, 5, 6])
                                schnell("Jeden Tag", [1, 2, 3, 4, 5, 6, 7])
                                schnell("Einmalig", [])
                            }
                        }
                        Text(wecker.tage.isEmpty ? "Klingelt einmal, am nächsten Morgen um \(wecker.uhrzeit)." : "Klingelt \(wecker.tage.count == 7 ? "jeden Tag" : (wecker.tageText == "Werktags" ? "werktags" : (wecker.tageText == "Wochenende" ? "am Wochenende" : wecker.tageText))) um \(wecker.uhrzeit).")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .karte()

                    TextField("Name (freiwillig)", text: Binding(get: { wecker.name ?? "" }, set: { wecker.name = $0.isEmpty ? nil : $0 }))
                        .padding(.horizontal, 16)
                        .frame(minHeight: 52)
                        .karte()

                    if !neu {
                        Button("Wecker löschen", role: .destructive) { loeschenFragen = true }
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .karte()
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(neu ? "Neuer Wecker" : "Wecker ändern")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { schliessen() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        var w = wecker
                        w.an = true
                        fertig(.sichern(w))
                        schliessen()
                    }
                    .fontWeight(.semibold)
                }
            }
            .confirmationDialog("Wecker löschen?", isPresented: $loeschenFragen, titleVisibility: .visible) {
                Button("Wecker löschen", role: .destructive) {
                    fertig(.loeschen)
                    schliessen()
                }
                Button("Abbrechen", role: .cancel) {}
            }
        }
    }

    private func schnell(_ titel: String, _ tage: Set<Int>) -> some View {
        let an = wecker.tage == tage
        return Button(titel) { wecker.tage = tage }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(an ? Color.accentColor : Color.primary)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(Capsule().fill(an ? Color.accentColor.opacity(0.15) : Color(.tertiarySystemFill)))
            .buttonStyle(.plain)
    }
}

// MARK: - Kleine Anzeigen für Körper und Schlaf

/// Zeile unter der Schlaf-Kachel: der nächste Wecker. Führt zur Wecker-Seite.
struct WeckerZeile: View {
    @Environment(ScottyKern.self) private var kern
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            TimelineView(.periodic(from: .now, by: 60)) { takt in
                let k = kern.band.kalender
                let n = WeckerRechnung.naechster(kern.wecker.wecker, jetzt: Zeitgeber.von(takt.date), kalender: k)
                HStack(spacing: 12) {
                    Image(systemName: n == nil ? "alarm" : "alarm.fill")
                        .foregroundStyle(n == nil ? Color.secondary : Color.accentColor)
                        .frame(width: 24)
                    Text("Wecker")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text(n.map { "\(WeckerAnsicht.tagName($0.zeit, jetzt: Zeitgeber.von(takt.date), kalender: k)) \($0.wecker.uhrzeit)" } ?? "keiner")
                        .font(.body)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .buttonStyle(KachelKnopfStil())
        .accessibilityHint("Öffnet die Wecker")
    }
}

/// „Vom Wecker geweckt“ / „Von selbst aufgewacht“ zu einer Nacht des Bandes – nur, wenn Scotty es festgehalten hat.
struct AufwachMarke: View {
    @Environment(ScottyKern.self) private var kern
    let nacht: BandTag

    var body: some View {
        if let wach = nacht.schlafBis,
           let n = kern.wecker.nacht(VertragsZeit.tagText(wach, zone: kern.band.kalender.timeZone)) {
            HStack(spacing: 6) {
                Image(systemName: n.art.symbol)
                Text(n.art == .selbst ? "Von selbst aufgewacht" : (n.art == .wecker ? "Vom Wecker geweckt" : "Nach dem Wecker weitergeschlafen"))
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(n.art == .selbst ? Color.accentColor : Color.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(n.art == .selbst ? Color.accentColor.opacity(0.15) : Color(.tertiarySystemFill)))
            .accessibilityElement(children: .combine)
        }
    }
}
