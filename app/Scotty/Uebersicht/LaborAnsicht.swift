import SwiftUI

/// Laborwerte: Befund mit der Kamera scannen, erkannte Werte prüfen, danach jeder Wert mit seinem Bereich als Balken.
/// Auffällige Werte stehen oben, der Rest nach Gruppen. Scotty ordnet ein, stellt aber keine Diagnose.
struct LaborAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @State private var scannerOffen = false
    @State private var liest = false
    @State private var entwurf: Befund?
    @State private var detail: Laborwert?
    @State private var hinweis: String?
    @State private var loeschen: Befund?

    private var weiblich: Bool { kern.einstellungen.profil.geschlecht == .weiblich }

    private var ohneScanner: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        kern.demoZiel != nil || !LaborScanner.verfuegbar
        #endif
    }

    var body: some View {
        let aktuell = kern.labor.aktuell
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if aktuell.isEmpty {
                    leer
                } else {
                    ueberblick(aktuell)
                    let auffaellig = aktuell.filter { [.darunter, .darueber].contains(LaborKatalog.lage($0.wert, weiblich: weiblich)) }
                    if !auffaellig.isEmpty { gruppe("Außerhalb des Bereichs", auffaellig) }
                    ForEach(LaborMarker.Gruppe.allCases, id: \.self) { g in
                        let werte = aktuell.filter { (LaborKatalog.marker($0.wert.kennung)?.gruppe ?? .sonstige) == g }
                        if !werte.isEmpty { gruppe(g.rawValue, werte) }
                    }
                    knoepfe
                    befundListe
                    Text("Scotty zeigt, wo ein Wert liegt, und stellt keine Diagnose.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                RechnungsZeile(abschnitte: SoRechnetScotty.labor)
                if let hinweis {
                    KartenHinweis(symbol: "exclamationmark.triangle", text: hinweis)
                        .kartenInhalt()
                }
                DemoUntenMarke()
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .demoAnker()
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Laborwerte")
        .overlay {
            if liest {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Befund wird gelesen …").font(.subheadline)
                }
                .padding(24)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
            }
        }
        .fullScreenCover(isPresented: $scannerOffen) {
            LaborScanner { seiten in
                scannerOffen = false
                guard let seiten, !seiten.isEmpty else { return }
                liest = true
                Task {
                    let zeilen = await LaborErkennung.zeilen(seiten)
                    liest = false
                    auswerten(zeilen)
                }
            }
            .ignoresSafeArea()
        }
        .sheet(item: $entwurf) { b in
            LaborPruefen(befund: b, weiblich: weiblich) { ergebnis in
                if let ergebnis {
                    kern.labor.sichern(ergebnis)
                    kern.spiegel.laborSpiegeln()
                }
            }
        }
        .sheet(item: $detail) { w in
            LaborDetail(wert: w, weiblich: weiblich)
        }
        .confirmationDialog("Diesen Befund löschen?", isPresented: Binding(get: { loeschen != nil }, set: { if !$0 { loeschen = nil } }),
                            titleVisibility: .visible) {
            Button("Befund löschen", role: .destructive) {
                if let b = loeschen {
                    kern.labor.loeschen(b)
                    kern.spiegel.laborSpiegeln()
                }
                loeschen = nil
            }
            Button("Abbrechen", role: .cancel) { loeschen = nil }
        }
        .onAppear {
            // Nur für Bildschirmfotos: Prüfblatt bzw. Detail aufschlagen.
            if kern.demoZiel == "labor-pruefen" { auswerten(LaborErkennung.beispiel) }
            if kern.demoZiel == "labor-wert" { detail = kern.labor.aktuell.first { $0.wert.kennung == "ferritin" }?.wert }
        }
    }

    private func scannen() {
        hinweis = nil
        if ohneScanner { auswerten(LaborErkennung.beispiel) } else { scannerOffen = true }
    }

    private func auswerten(_ zeilen: [String]) {
        let werte = LaborLeser.lies(zeilen)
        if werte.isEmpty {
            hinweis = "Auf dem Foto hat Scotty keinen bekannten Laborwert erkannt. Versuch es mit besserem Licht und dem ganzen Blatt im Bild, oder trag die Werte von Hand ein."
            return
        }
        entwurf = Befund(datum: LaborLeser.datum(zeilen) ?? VertragsZeit.tagText(Zeitgeber.jetzt), werte: werte, quelle: "scan")
    }

    // MARK: Leer

    private var leer: some View {
        VStack(spacing: 16) {
            Image(systemName: "doc.text.viewfinder")
                .font(.system(size: 56, weight: .regular))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text("Blutwerte auf einen Blick")
                .font(.title2.weight(.bold))
            Text("Fotografiere deinen Laborbefund. Scotty liest die Werte direkt auf dem iPhone, du prüfst sie kurz, und danach siehst du jeden Wert mit seinem Bereich und wie er sich über die Zeit entwickelt.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            knoepfe
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .karte()
    }

    private var knoepfe: some View {
        VStack(spacing: 10) {
            Button {
                scannen()
            } label: {
                Label("Befund scannen", systemImage: "doc.text.viewfinder")
            }
            .buttonStyle(AkzentKnopfStil(volleBreite: true, hoehe: 50))
            Button("Von Hand eintragen") {
                entwurf = Befund(datum: VertragsZeit.tagText(Zeitgeber.jetzt), werte: [], quelle: "hand")
            }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 44)
        }
        .padding(.top, 4)
    }

    // MARK: Überblick

    private func ueberblick(_ aktuell: [(datum: String, wert: Laborwert)]) -> some View {
        let lagen = aktuell.map { LaborKatalog.lage($0.wert, weiblich: weiblich) }
        let gut = lagen.filter { $0 == .imBereich }.count
        let ausserhalb = lagen.filter { $0 == .darunter || $0 == .darueber }.count
        let letzter = kern.labor.befunde.first
        return VStack(alignment: .leading, spacing: 12) {
            Text("Letzter Befund")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(letzter.flatMap { VertragsZeit.tag($0.datum) }.map(Formate.tagLang) ?? "–")
                .font(.system(.title, design: .rounded).weight(.bold))
            GeometryReader { g in
                HStack(spacing: 3) {
                    if gut > 0 {
                        Capsule().fill(Color.accentColor).frame(width: max(8, (g.size.width - 3) * CGFloat(gut) / CGFloat(max(1, gut + ausserhalb))))
                    }
                    if ausserhalb > 0 { Capsule().fill(Color.scottyHinweis) }
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
            WerteReihe {
                zahl("\(gut)", "im Bereich", .accentColor)
                zahl("\(ausserhalb)", "außerhalb", ausserhalb > 0 ? .scottyHinweis : .secondary)
                zahl("\(aktuell.count)", aktuell.count == 1 ? "Wert" : "Werte", .primary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .karte()
        .accessibilityElement(children: .combine)
    }

    private func zahl(_ wert: String, _ etikett: String, _ farbe: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(wert)
                .font(.system(.title2, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(farbe)
            Text(etikett)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Werte

    private func gruppe(_ titel: String, _ werte: [(datum: String, wert: Laborwert)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(titel)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 6)
            ForEach(Array(werte.enumerated()), id: \.element.wert.kennung) { i, eintrag in
                if i > 0 { Divider().padding(.leading, 14) }
                Button {
                    detail = eintrag.wert
                } label: {
                    LaborZeile(wert: eintrag.wert, davor: davor(eintrag.wert.kennung), weiblich: weiblich)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ZeilenKnopfStil())
            }
        }
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .karte()
    }

    /// Derselbe Wert aus dem Befund davor (für den Pfeil).
    private func davor(_ kennung: String) -> Laborwert? {
        let v = kern.labor.verlauf(kennung)
        return v.count >= 2 ? v[v.count - 2].wert : nil
    }

    // MARK: Befunde

    @ViewBuilder
    private var befundListe: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Befunde")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 6)
            ForEach(Array(kern.labor.befunde.enumerated()), id: \.element.id) { i, b in
                if i > 0 { Divider().padding(.leading, 14) }
                HStack(spacing: 12) {
                    Button {
                        entwurf = b
                    } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(VertragsZeit.tag(b.datum).map(Formate.tagLang) ?? b.datum)
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                            Text("\(b.werte.count) \(b.werte.count == 1 ? "Wert" : "Werte") · \(b.quelle == "scan" ? "gescannt" : "von Hand")")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Öffnet den Befund zum Ändern")
                    Button {
                        loeschen = b
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Befund löschen")
                }
                .padding(.leading, 14)
                .padding(.trailing, 4)
                .frame(minHeight: 52)
            }
        }
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .karte()
    }
}

// MARK: - Bausteine

/// Wo ein Wert in seinem Bereich liegt: Spur, hervorgehobene Zone „im Bereich“, Punkt für den Wert.
struct BereichsBalken: View {
    let wert: Double
    let von: Double?
    let bis: Double?
    var hoehe: CGFloat = 8

    /// Zone (Anteil der Spur) und Lage des Punkts (0…1).
    static func lage(wert: Double, von: Double?, bis: Double?) -> (zoneVon: Double, zoneBis: Double, punkt: Double)? {
        switch (von, bis) {
        case let (a?, b?) where b > a:
            let spanne = b - a
            return (0.25, 0.75, min(1, max(0, (wert - (a - spanne / 2)) / (spanne * 2))))
        case let (nil, b?) where b > 0:
            return (0, 2.0 / 3.0, min(1, max(0, wert / (b * 1.5))))
        case let (a?, nil) where a > 0:
            return (1.0 / 3.0, 1, min(1, max(0, (wert - a * 0.5) / (a * 1.5))))
        default:
            return nil
        }
    }

    var body: some View {
        if let l = Self.lage(wert: wert, von: von, bis: bis) {
            let drin = (von.map { wert >= $0 } ?? true) && (bis.map { wert <= $0 } ?? true)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.systemFill))
                    Capsule().fill(Color.accentColor.opacity(0.35))
                        .frame(width: g.size.width * (l.zoneBis - l.zoneVon))
                        .offset(x: g.size.width * l.zoneVon)
                    Circle()
                        .fill(drin ? Color.accentColor : Color.scottyHinweis)
                        .overlay(Circle().strokeBorder(Color(.secondarySystemGroupedBackground), lineWidth: 2))
                        .frame(width: hoehe + 8, height: hoehe + 8)
                        .offset(x: (g.size.width - hoehe - 8) * l.punkt)
                }
                .frame(height: hoehe + 8)
            }
            .frame(height: hoehe + 8)
            .accessibilityHidden(true)
        }
    }
}

/// Eine Zeile: Name, Wert mit Einheit, Lage als Wort, Balken, Pfeil zum Befund davor.
struct LaborZeile: View {
    let wert: Laborwert
    let davor: Laborwert?
    let weiblich: Bool

    var body: some View {
        let b = LaborKatalog.bereich(wert, weiblich: weiblich)
        let lage = LaborKatalog.lage(wert, weiblich: weiblich)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(LaborKatalog.name(wert.kennung))
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                if let davor, LaborLeser.einheitGleich(davor.einheit, wert.einheit), abs(wert.wert - davor.wert) > 0.0001 {
                    Image(systemName: wert.wert > davor.wert ? "arrow.up.right" : "arrow.down.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(wert.wert > davor.wert ? "gestiegen" : "gesunken")
                }
                Text(Self.zahl(wert.wert))
                    .font(.system(.body, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(wert.einheit)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            BereichsBalken(wert: wert.wert, von: b.von, bis: b.bis)
            HStack {
                Text(lage.text)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(lage == .imBereich ? Color.accentColor : (lage == .ohneBereich ? Color.secondary : Color.scottyHinweis))
                Spacer(minLength: 8)
                if let text = Self.bereichText(b.von, b.bis) {
                    Text(text)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    static func zahl(_ x: Double) -> String { Zahlformat.zahl(x, stellen: 2) }

    /// „30 bis 300“, „bis 200“, „ab 40“
    static func bereichText(_ von: Double?, _ bis: Double?) -> String? {
        switch (von, bis) {
        case let (a?, b?): "\(zahl(a)) bis \(zahl(b))"
        case let (nil, b?): "bis \(zahl(b))"
        case let (a?, nil): "ab \(zahl(a))"
        default: nil
        }
    }
}

// MARK: - Ein Wert im Detail

struct LaborDetail: View {
    let wert: Laborwert
    let weiblich: Bool
    @Environment(ScottyKern.self) private var kern
    @Environment(\.dismiss) private var schliessen

    var body: some View {
        let marker = LaborKatalog.marker(wert.kennung)
        let b = LaborKatalog.bereich(wert, weiblich: weiblich)
        let lage = LaborKatalog.lage(wert, weiblich: weiblich)
        let verlauf = kern.labor.verlauf(wert.kennung)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(LaborZeile.zahl(wert.wert))
                                .font(.system(size: 56, weight: .bold, design: .rounded))
                                .monospacedDigit()
                            Text(wert.einheit)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text(lage.text.prefix(1).uppercased() + lage.text.dropFirst())
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(lage == .imBereich ? Color.accentColor : (lage == .ohneBereich ? Color.secondary : Color.scottyHinweis))
                        BereichsBalken(wert: wert.wert, von: b.von, bis: b.bis, hoehe: 10)
                        if let text = LaborZeile.bereichText(b.von, b.bis) {
                            Text("\(b.vomBefund ? "Bereich laut Befund" : "Üblicher Bereich"): \(text) \(wert.einheit)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Für diese Einheit kennt Scotty keinen Bereich. Trag den Bereich vom Befund ein, dann ordnet Scotty den Wert ein.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .karte()

                    if let marker {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Wofür der Wert steht")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Text(marker.satz)
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .karte()
                    }

                    if verlauf.count > 1 {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Verlauf")
                                .font(.subheadline.weight(.semibold))
                            MiniLinie(werte: verlauf.map(\.wert.wert), hoehe: 70)
                            ForEach(Array(verlauf.reversed().enumerated()), id: \.offset) { _, v in
                                HStack {
                                    Text(VertragsZeit.tag(v.datum).map(Formate.tagKurz) ?? v.datum)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(LaborZeile.zahl(v.wert.wert)) \(v.wert.einheit)")
                                        .monospacedDigit()
                                }
                                .font(.subheadline)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .karte()
                    }
                    Text("Ein einzelner Wert außerhalb des Bereichs ist noch kein Befund. Besprich ihn mit deiner Ärztin oder deinem Arzt.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(LaborKatalog.name(wert.kennung))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { schliessen() }.fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Befund prüfen

/// Nach dem Scan (oder von Hand): Datum und Werte prüfen, ändern, ergänzen, dann sichern.
struct LaborPruefen: View {
    @State var befund: Befund
    let weiblich: Bool
    let fertig: (Befund?) -> Void
    @Environment(\.dismiss) private var schliessen
    @State private var texte: [String: String] = [:]

    private var datum: Binding<Date> {
        Binding(get: { VertragsZeit.tag(befund.datum) ?? Zeitgeber.jetzt }, set: { befund.datum = VertragsZeit.tagText($0) })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Tag der Abnahme", selection: datum, in: ...Zeitgeber.jetzt, displayedComponents: .date)
                } footer: {
                    Text(befund.quelle == "scan" ? "Scotty hat \(befund.werte.count) \(befund.werte.count == 1 ? "Wert" : "Werte") erkannt. Vergleich sie kurz mit dem Blatt, die Texterkennung kann sich verlesen." : "Trag die Werte von deinem Befund ein.")
                }
                Section("Werte") {
                    ForEach(befund.werte) { w in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(LaborKatalog.name(w.kennung))
                                Text(LaborZeile.bereichText(w.von, w.bis).map { "Bereich \($0)" } ?? "ohne Bereich auf dem Befund")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            TextField("Wert", text: Binding(
                                get: { texte[w.kennung] ?? LaborZeile.zahl(w.wert) },
                                set: { neu in
                                    texte[w.kennung] = neu
                                    if let x = Double(neu.replacingOccurrences(of: ",", with: ".")),
                                       let i = befund.werte.firstIndex(where: { $0.kennung == w.kennung }) {
                                        befund.werte[i].wert = x
                                    }
                                }))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                                .frame(width: 84)
                            Text(w.einheit)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .frame(width: 52, alignment: .leading)
                        }
                        .frame(minHeight: 44)
                    }
                    .onDelete { stellen in befund.werte.remove(atOffsets: stellen) }
                    Menu {
                        ForEach(LaborMarker.Gruppe.allCases, id: \.self) { g in
                            let frei = LaborKatalog.alle.filter { m in m.gruppe == g && !befund.werte.contains { $0.kennung == m.kennung } }
                            if !frei.isEmpty {
                                Menu(g.rawValue) {
                                    ForEach(frei) { m in
                                        Button(m.name) {
                                            let b = m.bereich(weiblich: weiblich)
                                            befund.werte.append(Laborwert(kennung: m.kennung, wert: b.von ?? b.bis ?? 0, einheit: m.einheit))
                                            texte[m.kennung] = ""
                                        }
                                    }
                                }
                            }
                        }
                    } label: {
                        Label("Wert hinzufügen", systemImage: "plus")
                            .frame(minHeight: 44)
                    }
                }
            }
            .navigationTitle("Befund prüfen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") {
                        fertig(nil)
                        schliessen()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        fertig(befund)
                        schliessen()
                    }
                    .fontWeight(.semibold)
                    .disabled(befund.werte.isEmpty)
                }
            }
        }
    }
}

/// Zeile unter „Körper“: der letzte Befund in Kurzform. Führt zu den Laborwerten.
struct LaborKurzZeile: View {
    @Environment(ScottyKern.self) private var kern
    let aktion: () -> Void

    var body: some View {
        let aktuell = kern.labor.aktuell
        let weiblich = kern.einstellungen.profil.geschlecht == .weiblich
        let ausserhalb = aktuell.filter { [.darunter, .darueber].contains(LaborKatalog.lage($0.wert, weiblich: weiblich)) }.count
        Button(action: aktion) {
            HStack(spacing: 12) {
                Image(systemName: "drop.fill")
                    .foregroundStyle(aktuell.isEmpty ? Color.secondary : Color.accentColor)
                    .frame(width: 24)
                Text("Laborwerte")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(aktuell.isEmpty ? "Befund scannen" : (ausserhalb == 0 ? "alle im Bereich" : "\(ausserhalb) außerhalb"))
                    .font(.body)
                    .foregroundStyle(ausserhalb > 0 ? Color.scottyHinweis : Color.secondary)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(KachelKnopfStil())
        .accessibilityHint("Öffnet die Laborwerte")
    }
}
