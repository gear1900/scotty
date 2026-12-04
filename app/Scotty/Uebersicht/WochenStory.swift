import SwiftUI

// Wochenrückblick als „Story“: bildschirmfüllende Karten, oben Fortschrittsstriche.
// Tipp rechts = weiter, Tipp links = zurück, nach 6 Sekunden geht es von selbst weiter,
// „X“ oder Wischen nach unten schließt. Immer dunkel und flach (keine Verläufe, kein Glas, kein Leuchten).

struct WochenStory: View {
    let rueckblick: WochenRueckblick
    /// Auf der letzten Karte: zu den früheren Wochen (`nil` = Knopf fehlt).
    var alleWochen: (() -> Void)?
    let schliessen: () -> Void

    @State private var index = 0
    @State private var fortschritt = 0.0
    @State private var pausiert = false
    @State private var halten: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduziert

    /// Sekunden, bis die nächste Karte von selbst kommt.
    private static let dauer = 6.0

    init(rueckblick: WochenRueckblick, alleWochen: (() -> Void)? = nil, schliessen: @escaping () -> Void) {
        self.rueckblick = rueckblick
        self.alleWochen = alleWochen
        self.schliessen = schliessen
    }

    private var karten: [WochenKarte] { rueckblick.karten }
    private var aktuelle: WochenKarte? { karten.indices.contains(index) ? karten[index] : nil }
    private var letzte: Bool { index >= karten.count - 1 }
    private var schrift: Color { (aktuelle?.betont ?? false) ? .black : .white }

    var body: some View {
        ZStack {
            ((aktuelle?.betont ?? false) ? Color.accentColor : Color.black)
                .ignoresSafeArea()

            if let karte = aktuelle {
                WochenKartenAnsicht(karte: karte)
                    .id(index)
                    .padding(.horizontal, 24)
                    .padding(.top, 88)
                    .padding(.bottom, letzte ? 112 : 48)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(karte.sprechtext)
            }

            // Eine Fläche für alles, wie bei Instagram: Tipp ins linke Drittel = zurück, sonst weiter; halten = Pause;
            // nach rechts wischen = zurück, nach links = weiter, nach unten = schließen. Liegt über dem Inhalt und
            // unter „X“ und „Fertig“. Eine einzige Geste, damit sich Tippen und Halten nicht gegenseitig schlucken.
            GeometryReader { g in
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { _ in
                                guard halten == nil else { return }
                                halten = Task {
                                    try? await Task.sleep(for: .milliseconds(280))
                                    if !Task.isCancelled { pausiert = true }
                                }
                            }
                            .onEnded { w in
                                halten?.cancel()
                                halten = nil
                                let gehalten = pausiert
                                pausiert = false
                                let dx = w.translation.width, dy = w.translation.height
                                if dy > 120, abs(dx) < dy { schliessen(); return }
                                if abs(dx) > 50, abs(dx) > abs(dy) {
                                    if dx > 0 { zurueck() } else { weiter() }
                                    return
                                }
                                guard !gehalten, abs(dx) < 20, abs(dy) < 20 else { return }
                                if w.startLocation.x < g.size.width / 3 { zurueck() } else { weiter() }
                            }
                    )
            }
            .padding(.top, 120)
            // Für VoiceOver zwei Knöpfe ohne eigene Berührung (die Geste oben bleibt die einzige).
            HStack(spacing: 0) {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .accessibilityElement()
                    .accessibilityLabel("Zurück")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { zurueck() }
                Color.clear
                    .frame(maxWidth: .infinity)
                    .accessibilityElement()
                    .accessibilityLabel("Weiter")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { weiter() }
            }
            .allowsHitTesting(false)
            .padding(.top, 120)

            VStack(spacing: 0) {
                fortschrittsstriche
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                HStack {
                    Spacer()
                    Button(action: schliessen) {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(schrift)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Schließen")
                    .padding(.trailing, 8)
                }
                Spacer(minLength: 0)
                if letzte {
                    VStack(spacing: 6) {
                        Button("Fertig", action: schliessen)
                            .buttonStyle(AkzentKnopfStil(volleBreite: true, hoehe: 52))
                        if let alleWochen {
                            Button("Frühere Wochen ansehen", action: alleWochen)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(minHeight: 44)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
                }
            }
        }
        .preferredColorScheme(.dark)
        .task(id: index) { await laufen() }
    }

    // MARK: Fortschritt

    private var fortschrittsstriche: some View {
        HStack(spacing: 4) {
            ForEach(karten.indices, id: \.self) { i in
                Capsule()
                    .fill(schrift.opacity(0.3))
                    .overlay(alignment: .leading) {
                        GeometryReader { g in
                            Capsule()
                                .fill(schrift)
                                .frame(width: g.size.width * anteil(i))
                        }
                    }
                    .frame(height: 3)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Karte \(index + 1) von \(karten.count)")
    }

    private func anteil(_ i: Int) -> Double {
        if i < index { return 1 }
        if i == index { return reduziert || letzte ? 1 : min(1, fortschritt) }
        return 0
    }

    /// Zählt die sechs Sekunden in kleinen Schritten (damit Anhalten durch Halten geht) und blättert dann weiter.
    private func laufen() async {
        fortschritt = 0
        // Unter VoiceOver nie von selbst blättern: Die Karte würde wechseln, während sie vorgelesen wird.
        guard !reduziert, !letzte, !UIAccessibility.isVoiceOverRunning else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
            if Task.isCancelled { return }
            if pausiert { continue }
            fortschritt += 0.05 / Self.dauer
            if fortschritt >= 1 {
                weiter()
                return
            }
        }
    }

    private func weiter() {
        if index < karten.count - 1 { index += 1 }
    }

    private func zurueck() {
        if index > 0 {
            index -= 1
        } else {
            fortschritt = 0
        }
    }
}

// MARK: - Eine Karte

private struct WochenKartenAnsicht: View {
    let karte: WochenKarte

    @State private var sichtbar = false
    @Environment(\.accessibilityReduceMotion) private var reduziert
    @ScaledMetric(relativeTo: .largeTitle) private var zahlGroesse = 80
    @ScaledMetric(relativeTo: .title) private var satzGroesse = 28
    @ScaledMetric(relativeTo: .callout) private var textGroesse = 16
    @ScaledMetric(relativeTo: .subheadline) private var kickerGroesse = 15

    private var schrift: Color { karte.betont ? .black : .white }
    private var leise: Color { karte.betont ? Color.black.opacity(0.7) : Color.white.opacity(0.65) }
    /// Balken in der Akzentfarbe; auf der betonten (grünen) Karte schwarz.
    private var balken: Color { karte.betont ? .black : .accentColor }
    private var gezeigt: Bool { sichtbar || reduziert }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Spacer(minLength: 0)
            Text(karte.kicker)
                .font(.system(size: kickerGroesse, weight: .bold))
                .foregroundStyle(karte.betont ? Color.black : Color.accentColor)
                .einblenden(gezeigt, nach: 0.05, bewegt: !reduziert)

            if let zahl = karte.zahl, !zahl.isEmpty {
                Text(zahl)
                    .font(.system(size: zahlGroesse, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(schrift)
                    .lineLimit(1)
                    .minimumScaleFactor(0.35)
                    .einblenden(gezeigt, nach: 0.2, bewegt: !reduziert)
            }

            Text(karte.satz)
                .font(.system(size: karte.art == .titel ? satzGroesse * 1.7 : satzGroesse, weight: .bold))
                .foregroundStyle(schrift)
                .minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
                .einblenden(gezeigt, nach: 0.4, bewegt: !reduziert)

            Group {
                if let reife = karte.reife, !reife.isEmpty {
                    Text(reife)
                        .font(.system(size: textGroesse * 0.85, weight: .medium))
                        .foregroundStyle(leise)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .overlay(Capsule().strokeBorder(leise.opacity(0.6), lineWidth: 1))
                }
                if !karte.saeulen.isEmpty {
                    Saeulen(werte: karte.saeulen, linie: karte.linie, farbe: balken, schrift: schrift, leise: leise, wachsen: gezeigt)
                        .padding(.top, 14)
                        .accessibilityHidden(true)
                }
                if !karte.reihen.isEmpty {
                    Reihen(werte: karte.reihen, farbe: balken, schrift: schrift, leise: leise, wachsen: gezeigt)
                        .padding(.top, 14)
                        .accessibilityHidden(true)
                }
            }
            .einblenden(gezeigt, nach: 0.5, bewegt: !reduziert)

            if let text = karte.text, !text.isEmpty {
                Text(text)
                    .font(.system(size: textGroesse))
                    .foregroundStyle(leise)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                    .einblenden(gezeigt, nach: 0.7, bewegt: !reduziert)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { sichtbar = true }
    }
}

private extension View {
    /// Gleitet gestaffelt von unten ein; ohne Bewegung (Bewegung reduzieren) steht es sofort da.
    func einblenden(_ sichtbar: Bool, nach verzoegerung: Double, bewegt: Bool) -> some View {
        opacity(sichtbar ? 1 : 0)
            .offset(y: sichtbar || !bewegt ? 0 : 28)
            .animation(bewegt ? .easeOut(duration: 0.55).delay(verzoegerung) : nil, value: sichtbar)
    }
}

// MARK: - Grafiken

/// Senkrechte Balken mit optionaler Ziellinie. Die Skala beginnt knapp unter dem kleinsten Wert, damit man die
/// Unterschiede zwischen den Tagen sieht; über jeder Säule steht ihr Wert. Die Säulen wachsen nacheinander.
private struct Saeulen: View {
    let werte: [WochenKarte.Wert]
    let linie: Double?
    let farbe: Color
    let schrift: Color
    let leise: Color
    let wachsen: Bool

    private let hoehe: CGFloat = 150

    private var oben: Double { max(werte.map(\.wert).max() ?? 0, linie ?? 0, 1) * 1.04 }
    private var unten: Double {
        let kleinster = min(werte.map(\.wert).min() ?? 0, linie ?? .greatestFiniteMagnitude)
        return kleinster > oben * 0.5 ? kleinster * 0.7 : 0
    }

    private func anteil(_ x: Double) -> CGFloat { CGFloat(max(0, min(1, (x - unten) / max(0.0001, oben - unten)))) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(Array(werte.enumerated()), id: \.offset) { i, w in
                    VStack(spacing: 6) {
                        ZStack(alignment: .bottom) {
                            Color.clear
                            VStack(spacing: 3) {
                                Text(Zahlformat.zahl(w.wert, stellen: w.wert < 300 ? 1 : 0))
                                    .font(.system(size: 11, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(leise)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.5)
                                    .opacity(wachsen ? 1 : 0)
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(farbe.opacity(linie.map { w.wert >= $0 } ?? true ? 1 : 0.55))
                                    .frame(height: wachsen ? max(3, (hoehe - 18) * anteil(w.wert)) : 0)
                            }
                            .animation(.spring(duration: 0.7, bounce: 0.2).delay(0.55 + 0.07 * Double(i)), value: wachsen)
                        }
                        .frame(height: hoehe)
                        Text(w.name)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(leise)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            if let linie, linie > 0 {
                GeometryReader { g in
                    let y = 18 + (hoehe - 18) * (1 - anteil(linie))
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: g.size.width, y: y))
                    }
                    .stroke(schrift.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    Text("Ziel \(Zahlformat.zahl(linie))")
                        .font(.system(size: 10, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(schrift)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(farbe == .black ? Color.white.opacity(0.35) : Color.black.opacity(0.75)))
                        .position(x: 34, y: y)
                }
                .frame(height: hoehe)
                .opacity(wachsen ? 1 : 0)
                .animation(.easeOut(duration: 0.4).delay(1.1), value: wachsen)
            }
        }
    }
}

/// Waagrechte Balken (z. B. Sätze je Muskelgruppe) auf einer leisen Spur; sie wachsen nacheinander.
private struct Reihen: View {
    let werte: [WochenKarte.Wert]
    let farbe: Color
    let schrift: Color
    let leise: Color
    let wachsen: Bool

    private var groesster: Double { max(werte.map(\.wert).max() ?? 0, 1) }

    var body: some View {
        VStack(spacing: 12) {
            ForEach(Array(werte.enumerated()), id: \.offset) { i, w in
                HStack(spacing: 10) {
                    Text(w.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(w.wert > 0 ? schrift : leise)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: 96, alignment: .leading)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(schrift.opacity(0.14))
                            Capsule()
                                .fill(farbe)
                                .frame(width: wachsen && w.wert > 0 ? max(10, g.size.width * CGFloat(w.wert / groesster)) : 0)
                                .animation(.spring(duration: 0.7, bounce: 0.2).delay(0.55 + 0.08 * Double(i)), value: wachsen)
                        }
                    }
                    .frame(height: 12)
                    Text(Zahlformat.zahl(w.wert))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(w.wert > 0 ? schrift : leise)
                        .frame(minWidth: 28, alignment: .trailing)
                }
            }
        }
    }
}

// MARK: - Vorlesetext

extension WochenKarte {
    /// Eine Karte als ein Satz für VoiceOver.
    var sprechtext: String {
        var teile: [String] = [kicker]
        if let zahl, !zahl.isEmpty { teile.append(zahl) }
        teile.append(satz)
        if let text, !text.isEmpty { teile.append(text) }
        if let reife, !reife.isEmpty { teile.append(reife) }
        if !saeulen.isEmpty {
            teile.append(saeulen.map { "\($0.name) \(Zahlformat.zahl($0.wert, stellen: 1))" }.joined(separator: ", "))
        }
        if let linie { teile.append("Ziel \(Zahlformat.zahl(linie))") }
        if !reihen.isEmpty {
            teile.append(reihen.map { "\($0.name) \(Zahlformat.zahl($0.wert))" }.joined(separator: ", "))
        }
        return teile.joined(separator: ". ")
    }
}

// MARK: - Zeile für die Startseite

/// „Deine Woche ist da“ – öffnet die Story.
struct WochenStoryKarte: View {
    let rueckblick: WochenRueckblick
    let oeffnen: () -> Void

    init(rueckblick: WochenRueckblick, oeffnen: @escaping () -> Void) {
        self.rueckblick = rueckblick
        self.oeffnen = oeffnen
    }

    private var kopf: [String] {
        (rueckblick.karten.first?.kicker ?? "Woche").components(separatedBy: " · ")
    }

    var body: some View {
        Button(action: oeffnen) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(kopf[0])
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                    Text("Deine Woche ist da")
                        .font(.headline)
                        .foregroundStyle(Color.primary)
                    if kopf.count > 1 {
                        Text(kopf[1])
                            .font(.subheadline)
                            .foregroundStyle(Color.secondary)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.secondary)
                    .accessibilityHidden(true)
            }
            .kartenInhalt()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Deine Woche ist da, \(kopf.joined(separator: ", "))")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Vorschau

#Preview("Story") {
    WochenStory(rueckblick: WochenRueckblick(von: "2026-11-16", bis: "2026-11-22", karten: [
        WochenKarte(id: "titel", art: .titel, kicker: "KW 47 · 16. bis 22. November", satz: "Deine Woche.",
                    text: "Tippe rechts für weiter, links für zurück."),
        WochenKarte(id: "essen", kicker: "Essen", zahl: "2.611", satz: "kcal am Tag. Das sind 114 % deines Ziels.",
                    text: "Eiweiß im Schnitt 128 g. Dein Kalorienziel war an 5 von 6 Tagen erreicht.",
                    saeulen: [.init(name: "Mo", wert: 2400), .init(name: "Di", wert: 2800), .init(name: "Mi", wert: 2650),
                              .init(name: "Do", wert: 2100), .init(name: "Fr", wert: 3000), .init(name: "Sa", wert: 2700)],
                    linie: 2300),
        WochenKarte(id: "training", kicker: "Training", zahl: "4", satz: "Einheiten, 55 Sätze.",
                    text: "Brust und Schultern kamen diese Woche nicht dran.",
                    reihen: [.init(name: "Rücken", wert: 20), .init(name: "Beine", wert: 18), .init(name: "Arme", wert: 12),
                             .init(name: "Brust", wert: 0), .init(name: "Schultern", wert: 0)]),
        WochenKarte(id: "ziel", art: .ziel, kicker: "Dein Ziel: Klimmzüge schaffen", zahl: "7",
                    satz: "Wiederholungen am Stück.", betont: true),
        WochenKarte(id: "schlaf", kicker: "Schlaf", zahl: "5 h 25 min", satz: "im Schnitt.", text: "HRV im Schnitt 48 ms.",
                    reife: "lernt noch · 2 von 3 Nächten",
                    saeulen: [.init(name: "Sa", wert: 5.2), .init(name: "So", wert: 5.6)]),
        WochenKarte(id: "naechste", art: .naechste, kicker: "Nächste Woche", satz: "Eine Sache: Brust wieder mitnehmen.",
                    text: "Brust kam diese Woche nicht dran."),
    ]), schliessen: {})
}
