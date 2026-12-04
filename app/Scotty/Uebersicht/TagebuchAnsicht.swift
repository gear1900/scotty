import SwiftUI

// MARK: - Kalender

/// Trainingstagebuch: ein Monat als Kalender, Trainingstage gefüllt. Ein Tipp öffnet die Einheit.
struct TagebuchKalender: View {
    let einheiten: [Einheit]
    @Environment(UebersichtZustand.self) private var zustand
    @State private var monat = Zeitgeber.jetzt
    private let kalender = Calendar.current

    var body: some View {
        let wochen = Tagebuch.monat(monat, einheiten: einheiten, heute: Zeitgeber.jetzt, kalender: kalender)
        let anzahl = wochen.joined().compactMap { $0?.einheit }.count
        VStack(spacing: 10) {
            HStack {
                Button { wechsle(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                    .accessibilityLabel("Vorheriger Monat")
                Spacer()
                VStack(spacing: 2) {
                    Text(monat.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "de_DE"))))
                        .font(.headline)
                    Text(anzahl == 1 ? "1 Training" : "\(anzahl) Trainings")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button { wechsle(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                    .accessibilityLabel("Nächster Monat")
                    .disabled(kalender.isDate(monat, equalTo: Zeitgeber.jetzt, toGranularity: .month))
            }
            .buttonStyle(.borderless)
            HStack(spacing: 0) {
                ForEach(Wochentage.kurzAbMontag, id: \.self) { t in
                    Text(t).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(Array(wochen.enumerated()), id: \.offset) { _, woche in
                HStack(spacing: 0) {
                    ForEach(Array(woche.enumerated()), id: \.offset) { _, tag in
                        zelle(tag).frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func wechsle(_ richtung: Int) {
        if let neu = kalender.date(byAdding: .month, value: richtung, to: monat) { withAnimation(.snappy) { monat = neu } }
    }

    @ViewBuilder private func zelle(_ tag: TagebuchTag?) -> some View {
        if let tag {
            if let e = tag.einheit {
                // Knopf statt NavigationLink: In einer Liste hängt der Link an jede Zelle einen Pfeil.
                Button {
                    zustand.trainingPfad.append(.einheit(e.id))
                } label: {
                    Text("\(tag.nummer)")
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.accentColor))
                }
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
                .accessibilityLabel("\(Formate.tagLang(tag.datum)), \(e.titel?.isEmpty == false ? e.titel! : "Training"), \(e.uebungen.count) Übungen")
            } else {
                Text("\(tag.nummer)")
                    .font(.body)
                    .monospacedDigit()
                    .foregroundStyle(tag.istHeute ? Color.accentColor : Color.secondary)
                    .frame(width: 38, height: 38)
                    .overlay(Circle().strokeBorder(tag.istHeute ? Color.accentColor : .clear, lineWidth: 1.5))
                    .frame(minHeight: 44)
                    .accessibilityLabel("\(Formate.tagLang(tag.datum)), kein Training")
            }
        } else {
            Color.clear.frame(height: 44)
        }
    }
}

// MARK: - Pulsverlauf

/// Pulskurve eines Zeitraums (Sekundenwerte vom Band, sonst aus Apple Health), darunter Mittel, Spitze und Tief.
struct PulsVerlaufKlein: View {
    let von: Date
    let bis: Date
    var hoehe: CGFloat = 90
    @Environment(ScottyKern.self) private var kern
    @State private var werte: [Int]?
    @State private var geladen = false

    var body: some View {
        Group {
            if let werte, let kurve = Self.glatt(werte), kurve.count >= 2 {
                VStack(alignment: .leading, spacing: 8) {
                    GeometryReader { g in
                        let lo = (kurve.min() ?? 0) - 3, hi = (kurve.max() ?? 1) + 3
                        Path { p in
                            for (i, w) in kurve.enumerated() {
                                let punkt = CGPoint(x: g.size.width * CGFloat(i) / CGFloat(kurve.count - 1),
                                                    y: g.size.height * CGFloat(1 - (w - lo) / max(1, hi - lo)))
                                if i == 0 { p.move(to: punkt) } else { p.addLine(to: punkt) }
                            }
                        }
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    }
                    .frame(height: hoehe)
                    .accessibilityHidden(true)
                    Text(Self.zeile(werte, von: von, bis: bis))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            } else if geladen {
                Text("Kein Puls für diese Zeit.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: von) {
            werte = await kern.pulsVerlauf(von: von, bis: bis)
            geladen = true
        }
    }

    /// Mittel über 15 Sekunden, auf höchstens 240 Punkte verdichtet (Nullen = keine Messung fallen heraus).
    nonisolated static func glatt(_ werte: [Int]) -> [Double]? {
        let gueltig = werte.filter { $0 > 0 }
        guard gueltig.count >= 30 else { return nil }
        let schritt = max(15, gueltig.count / 240)
        return stride(from: 0, to: gueltig.count, by: schritt).map { i in
            let stueck = gueltig[i..<min(gueltig.count, i + schritt)]
            return Double(stueck.reduce(0, +)) / Double(stueck.count)
        }
    }

    nonisolated static func zeile(_ werte: [Int], von: Date, bis: Date) -> String {
        let g = werte.filter { $0 > 0 }
        guard !g.isEmpty else { return "" }
        let mittel = Int((Double(g.reduce(0, +)) / Double(g.count)).rounded())
        return "\(Formate.uhrzeit(von))–\(Formate.uhrzeit(bis)) · Mittel \(mittel) · Spitze \(g.max() ?? 0) · Tief \(g.min() ?? 0)"
    }
}

// MARK: - Block (eine Übung oder ein Supersatz)

/// Die Runden eines Supersatzes/Verbundsatzes nebeneinander: je Zeile ein Satz beider Übungen.
struct VerbundRunden: View {
    let block: TrainingsBlock

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(0..<block.runden, id: \.self) { i in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(i + 1)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, alignment: .leading)
                    ForEach(Array(block.uebungen.enumerated()), id: \.offset) { _, u in
                        Text(i < u.saetze.count ? Self.kurz(u.saetze[i]) : "–")
                            .font(.subheadline)
                            .monospacedDigit()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(zeile(i))
            }
        }
    }

    private func zeile(_ i: Int) -> String {
        "Runde \(i + 1): " + block.uebungen.map { u in "\(u.uebung) \(i < u.saetze.count ? Self.kurz(u.saetze[i]) : "nichts")" }.joined(separator: ", ")
    }

    /// „10 × 40 kg“, „8 × Körper“, „8 × ?“
    static func kurz(_ s: Satz) -> String {
        guard let g = s.gewichtKg else { return "\(s.wiederholungen) × ?" }
        return g == 0 ? "\(s.wiederholungen) × Körper" : "\(s.wiederholungen) × \(Zahlformat.gewicht(g)) kg"
    }
}

/// Kleines Etikett „Supersatz“ / „Verbundsatz“.
struct VerbundEtikett: View {
    let art: Verbundart

    var body: some View {
        Text(art.titel)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.accentColor.opacity(0.14)))
    }
}
