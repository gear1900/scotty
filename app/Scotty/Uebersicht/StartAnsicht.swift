import SwiftUI

/// Erster Start und „Ziele ändern“: erst wählen, was man erreichen will, dann die Körperdaten, dann zeigt Scotty,
/// welche Tageswerte daraus werden. Bildschirmfüllend, ein Schritt je Seite, immer mit Weg zurück.
struct StartAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(\.dismiss) private var schliessen
    @State private var schritt = 0
    @State private var p = Profil()
    @State private var geladen = false
    @FocusState private var tippt: Bool
    /// Welche Walze offen ist (immer nur eine).
    @State private var walze: String?

    private let schritte = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            kopf
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch schritt {
                    case 0: ziele
                    case 1: koerper
                    default: ergebnis
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .onTapGesture { tippt = false }
            fuss
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .onAppear {
            guard !geladen else { return }
            geladen = true
            p = kern.einstellungen.profil
            if p.groesseCm == nil { p.groesseCm = kern.band.koerper?.groesseCm }
            if p.gewichtKg == nil { p.gewichtKg = kern.aktuellesGewicht }
            // Nur für Bildschirmfotos: Schritt 2 bzw. 3 mit Beispielangaben aufschlagen.
            if let demo = kern.demoZiel, demo.hasPrefix("start-") {
                p = Profil(name: "Mia", hauptziel: .abnehmen, nebenziele: [.uebung, .energie], zieluebung: "Klimmzug",
                           groesseCm: 168, gewichtKg: 68, geburtsjahr: 1996, geschlecht: .weiblich)
                schritt = demo == "start-koerper" ? 1 : 2
            }
        }
    }

    // MARK: Kopf und Fuß

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                if schritt > 0 {
                    Button {
                        withAnimation(.snappy) { schritt -= 1 }
                    } label: {
                        Label("Zurück", systemImage: "chevron.left")
                            .labelStyle(.titleAndIcon)
                    }
                }
                Spacer()
                Button(p.hatZiel || kern.einstellungen.profil.eingerichtet != nil ? "Abbrechen" : "Später") { abbrechen() }
            }
            .frame(minHeight: 44)
            HStack(spacing: 6) {
                ForEach(0..<schritte, id: \.self) { i in
                    Capsule()
                        .fill(i <= schritt ? Color.accentColor : Color(.systemFill))
                        .frame(height: 4)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Schritt \(schritt + 1) von \(schritte)")
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    private var fuss: some View {
        Button {
            tippt = false
            if schritt < schritte - 1 {
                withAnimation(.snappy) { schritt += 1 }
            } else {
                fertig()
            }
        } label: {
            Text(schritt < schritte - 1 ? "Weiter" : "Fertig")
        }
        .buttonStyle(AkzentKnopfStil(volleBreite: true, hoehe: 52))
        .disabled(!darfWeiter)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var darfWeiter: Bool {
        switch schritt {
        case 0: p.hauptziel != nil
        case 1: (kern.gemessenesGewicht ?? p.gewichtKg ?? 0) > 30
        default: true
        }
    }

    private func abbrechen() {
        // Beim allerersten Start merken, dass gefragt wurde – sonst käme die Frage bei jedem Öffnen wieder.
        if kern.einstellungen.profil.eingerichtet == nil {
            var alt = kern.einstellungen.profil
            alt.eingerichtet = Zeitgeber.jetzt
            kern.setzeProfil(alt)
        }
        schliessen()
    }

    private func fertig() {
        var neu = p
        neu.name = neu.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        if neu.name?.isEmpty == true { neu.name = nil }
        neu.zieluebung = neu.zieluebung?.trimmingCharacters(in: .whitespacesAndNewlines)
        if neu.zieluebung?.isEmpty == true || !neu.nebenziele.contains(.uebung) { neu.zieluebung = nil }
        neu.eingerichtet = Zeitgeber.jetzt
        kern.setzeProfil(neu)
        // Das Band braucht die Größe für seine eigene Rechnung: gleich mitschreiben, wenn es verbunden ist.
        if let cm = neu.groesseCm, let k = kern.band.koerper, k.groesseCm != cm, kern.band.zustand == .verbunden {
            Task { _ = await kern.band.koerperSchreiben(groesseCm: cm, gewichtKg: k.gewichtKg) }
        }
        schliessen()
    }

    // MARK: Schritt 1 – Ziele

    @ViewBuilder
    private var ziele: some View {
        titel("Was willst du erreichen?", "Wähl eine Richtung. Scotty leitet daraus deine Tageswerte ab.")
        VStack(spacing: 10) {
            ForEach(Profil.Hauptziel.allCases, id: \.self) { z in
                WahlZeile(titel: z.titel, text: z.text, gewaehlt: p.hauptziel == z, rund: true) {
                    p.hauptziel = z
                }
            }
        }
        Text("Was noch zählt")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 4)
        VStack(spacing: 10) {
            ForEach(Profil.Nebenziel.waehlbar, id: \.self) { n in
                WahlZeile(titel: n.titel, text: n.text, gewaehlt: p.nebenziele.contains(n), rund: false) {
                    if p.nebenziele.contains(n) { p.nebenziele.remove(n) } else { p.nebenziele.insert(n) }
                }
            }
            if p.nebenziele.contains(.uebung) {
                TextField("Welche Übung? (z. B. Klimmzug)", text: Binding(get: { p.zieluebung ?? "" }, set: { p.zieluebung = $0 }))
                    .focused($tippt)
                    .submitLabel(.done)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                    .karte()
            }
        }
    }

    // MARK: Schritt 2 – Körper

    @ViewBuilder
    private var koerper: some View {
        titel("Ein paar Angaben zu dir", "Damit schätzt Scotty deinen Verbrauch. Später ersetzt dein gemessener Verbrauch die Schätzung.")
        VStack(spacing: 0) {
            HStack {
                Text("Name")
                TextField("freiwillig", text: Binding(get: { p.name ?? "" }, set: { p.name = $0 }))
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity)
                    .focused($tippt)
                    .submitLabel(.done)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            // Die ganze Zeile ist Tippfläche, nicht nur der Text.
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.snappy) { walze = nil }
                tippt = true
            }
            Divider().padding(.leading, 16)
            WalzenFeld(titel: "Größe", wert: p.groesseCm.map { "\($0) cm" } ?? "antippen", aktiv: $walze) {
                Walzen.groesse(Binding(get: { p.groesseCm ?? 175 }, set: { p.groesseCm = $0 }))
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            Divider().padding(.leading, 16)
            if let gemessen = kern.gemessenesGewicht {
                // Es gibt eine Messung: anzeigen statt abfragen, sonst wäre der Regler ohne Wirkung.
                LabeledContent("Gewicht") { Text("\(Zahlformat.fest(gemessen)) kg") }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
            } else {
                WalzenFeld(titel: "Gewicht", wert: p.gewichtKg.map { "\(Zahlformat.ganz($0)) kg" } ?? "antippen", aktiv: $walze) {
                    Walzen.gewicht(Binding(get: { p.gewichtKg ?? 70 }, set: { p.gewichtKg = $0 }))
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
            }
            Divider().padding(.leading, 16)
            WalzenFeld(titel: "Geburtsjahr", wert: p.geburtsjahr.map { String($0) } ?? "antippen", aktiv: $walze) {
                Walzen.jahr(Binding(get: { p.geburtsjahr ?? Self.jahr - 30 }, set: { p.geburtsjahr = $0 }),
                            bereich: (Self.jahr - 95)...(Self.jahr - 14))
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
        }
        .karte()
        VStack(alignment: .leading, spacing: 8) {
            Text("Für die Formel")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            Picker("Geschlecht", selection: Binding(get: { p.geschlecht ?? .keineAngabe }, set: { p.geschlecht = $0 })) {
                ForEach(Profil.Geschlecht.allCases, id: \.self) { Text($0.titel).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        if kern.gemessenesGewicht != nil {
            Text("Das Gewicht ist deine letzte Messung. Scotty rechnet immer mit der neuesten.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    static var jahr: Int { VertragsZeit.jahr(Zeitgeber.jetzt) }

    // MARK: Schritt 3 – Ergebnis

    @ViewBuilder
    private var ergebnis: some View {
        let z = ZielRechnung.ableiten(profil: p, gewichtKg: kern.aktuellesGewicht ?? p.gewichtKg,
                                      verbrauchGemessen: kern.gemessenerVerbrauch,
                                      trainingstage: kern.einstellungen.trainingstage.count, jahr: Self.jahr)
        titel("Das wird daraus", "Deine Tageswerte. Du kannst sie jederzeit unter „Ich“ ändern.")
        if let z {
            if p.hauptziel != .halten {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Tempo")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("Tempo", selection: $p.tempo) {
                        ForEach(Profil.Tempo.allCases, id: \.self) { Text($0.titel).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                Kachel(etikett: Self.kcalEtikett(z), wert: Zahlformat.zahl(z.kcal ?? 0), einheit: "kcal")
                Kachel(etikett: "Eiweiß", wert: Zahlformat.zahl(z.eiweissG ?? 0), einheit: "g")
                Kachel(etikett: "Wasser", wert: UebersichtRechnung.liter(z.trinkenMl), einheit: "l")
                Kachel(etikett: "Koffein höchstens", wert: Zahlformat.zahl(z.koffeinMgMax ?? 0), einheit: "mg")
            }
            VStack(alignment: .leading, spacing: 16) {
                ForEach(EssenAnsicht.erklaerung(z, profil: p)) { a in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(a.titel)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(a.text)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .karte()
            if p.hauptziel == .abnehmen {
                KartenHinweis(symbol: "heart.text.square",
                              text: "Scotty ersetzt keine ärztliche Beratung. In der Schwangerschaft, in der Stillzeit, unter 18 oder bei einer Essstörung in der Vorgeschichte: bitte nicht auf eigene Faust abnehmen.")
                    .kartenInhalt()
            }
        } else {
            KartenHinweis(symbol: "scalemass", text: "Dafür braucht Scotty dein Gewicht. Geh einen Schritt zurück und trag es ein.")
                .kartenInhalt()
        }
    }

    static func kcalEtikett(_ z: TagesZiele) -> String {
        switch z.kcalArt {
        case .mindestens: "Kalorien mindestens"
        case .hoechstens: "Kalorien höchstens"
        case .bereich: "Kalorien ungefähr"
        }
    }

    private func titel(_ gross: String, _ klein: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(gross)
                .font(.largeTitle.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
            Text(klein)
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }
}

/// Eine Wahl als große Zeile: Titel, ein Satz, rechts der Haken. Ganze Fläche tippbar.
struct WahlZeile: View {
    let titel: String
    let text: String
    let gewaehlt: Bool
    /// Rund = eine von mehreren (Hauptziel), eckig = beliebig viele (Nebenziele).
    let rund: Bool
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(titel)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(text)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: gewaehlt ? (rund ? "checkmark.circle.fill" : "checkmark.square.fill") : (rund ? "circle" : "square"))
                    .font(.title2)
                    .foregroundStyle(gewaehlt ? Color.accentColor : Color(.tertiaryLabel))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(gewaehlt ? Color.accentColor : Color.clear, lineWidth: 2))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(gewaehlt ? .isSelected : [])
    }
}
