import AppIntents
import Charts
import SwiftUI
import WidgetKit

private let gruen = Color(red: 0.259, green: 0.745, blue: 0.451)
/// Wie `Color.scottyHinweis` der App: über dem Kalorien-Limit (F17).
private let hinweis = Color(UIColor { $0.userInterfaceStyle == .dark
    ? UIColor(red: 1.0, green: 0.70, blue: 0.25, alpha: 1)
    : UIColor(red: 0.56, green: 0.34, blue: 0.0, alpha: 1) })

// MARK: Daten

struct StandEintrag: TimelineEntry {
    let date: Date
    let stand: WidgetStand?
    var beispiel = false

    /// Tageswerte nur, solange sie zu heute gehören.
    var kcal: Double? { gilt ? stand?.kcal : nil }
    var eiweiss: Double? { gilt ? stand?.eiweiss : nil }
    var trinken: Double { gilt ? stand?.trinkenMl ?? 0 : 0 }
    var kreatin: Bool { gilt && stand?.kreatin == true }
    /// Über dem Kalorien-Limit (Ziel „höchstens“): Balken in der Hinweisfarbe statt grün.
    var kcalFarbe: Color { gilt && stand?.kcalDrueber == true ? hinweis : gruen }
    private var gilt: Bool { stand?.tageswerteGelten(jetzt: date) == true }
}

struct StandQuelle: TimelineProvider {
    func placeholder(in context: Context) -> StandEintrag { StandEintrag(date: Date(), stand: .beispiel, beispiel: true) }

    func getSnapshot(in context: Context, completion: @escaping (StandEintrag) -> Void) {
        let s = WidgetAblage.lesen()
        completion(StandEintrag(date: Date(), stand: s ?? (context.isPreview ? .beispiel : nil), beispiel: s == nil))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StandEintrag>) -> Void) {
        let jetzt = Date()
        let s = WidgetAblage.lesen()
        var eintraege = [StandEintrag(date: jetzt, stand: s)]
        // Um Mitternacht-plus-Bio-Tag verschwinden die Tageswerte auch ohne App-Start.
        if let bis = s?.gueltigBis, bis > jetzt, bis < jetzt.addingTimeInterval(86_400 * 2) {
            eintraege.append(StandEintrag(date: bis, stand: s))
        }
        completion(Timeline(entries: eintraege, policy: .after(jetzt.addingTimeInterval(30 * 60))))
    }
}

private func anteil(_ wert: Double?, _ ziel: Double?) -> Double {
    guard let wert, let ziel, ziel > 0 else { return 0 }
    return min(1, wert / ziel)
}

private func dauer(_ min: Int?) -> String {
    guard let min else { return "–" }
    return "\(min / 60):" + String(format: "%02d", min % 60)
}

private func zahl(_ w: Double?) -> String {
    guard let w else { return "–" }
    return w.formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: "de_DE")))
}

private func erholungText(_ stufe: Int?) -> String {
    switch stufe {
    case nil: "keine Daten"
    case .some(...1): "sehr schwach"
    case 2: "schwach"
    case 3: "eingeschränkt"
    case 4: "in Ordnung"
    case 5: "gut"
    default: "sehr gut"
    }
}

private extension View {
    func widgetFlaeche() -> some View { containerBackground(for: .widget) { Color(.systemBackground) } }
}

private struct Balken: View {
    let titel: String
    let wert: String
    let anteil: Double
    var farbe: Color = gruen

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(titel).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(wert).font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            }
            Gauge(value: anteil) {}.gaugeStyle(.accessoryLinearCapacity).tint(farbe)
        }
    }
}

// MARK: Tag

struct TagWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.jopfattheicher.scotty.tag", provider: StandQuelle()) { e in
            TagAnsicht(e: e).widgetFlaeche()
        }
        .configurationDisplayName("Heute")
        .description("Kalorien, Eiweiß und Trinken gegen dein Ziel.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .systemSmall, .systemMedium, .systemLarge])
    }
}

private struct TagAnsicht: View {
    let e: StandEintrag
    @Environment(\.widgetFamily) private var familie

    private var s: WidgetStand? { e.stand }

    var body: some View {
        switch familie {
        case .accessoryCircular:
            Gauge(value: anteil(e.kcal, s?.kcalZiel)) {
                Image(systemName: "fork.knife")
            } currentValueLabel: {
                Text(e.kcal.map { widgetZahl(($0 / 100).rounded() / 10) } ?? "–")
            }
            .gaugeStyle(.accessoryCircular)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("\(zahl(e.kcal)) / \(zahl(s?.kcalZiel)) kcal").font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                Text("\(zahl(e.eiweiss)) / \(zahl(s?.eiweissZiel)) g Eiweiß").font(.caption).lineLimit(1)
                Gauge(value: anteil(e.kcal, s?.kcalZiel)) {}.gaugeStyle(.accessoryLinearCapacity)
            }
        case .accessoryInline:
            Text("\(zahl(e.kcal)) kcal · \(zahl(e.eiweiss)) g Eiweiß")
        case .systemSmall:
            VStack(alignment: .leading, spacing: 8) {
                Text("Heute").font(.caption.weight(.semibold)).foregroundStyle(gruen)
                Text(zahl(e.kcal)).font(.title.weight(.bold)).monospacedDigit().minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Balken(titel: "kcal", wert: "\(Int(anteil(e.kcal, s?.kcalZiel) * 100)) %", anteil: anteil(e.kcal, s?.kcalZiel),
                       farbe: e.kcalFarbe)
                Balken(titel: "Eiweiß", wert: "\(zahl(e.eiweiss)) g", anteil: anteil(e.eiweiss, s?.eiweissZiel))
            }
        case .systemLarge:
            VStack(alignment: .leading, spacing: 14) {
                kopf
                werte
                Divider()
                HStack(spacing: 18) {
                    kennwert("Schlaf", dauer(s?.schlafMin))
                    kennwert("Erholung", erholungText(s?.erholung))
                    kennwert("Kreatin", e.kreatin ? "genommen" : "offen")
                }
                Spacer(minLength: 0)
                knoepfe
            }
        default:
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 8) { kopf; Spacer(minLength: 0); knoepfe }
                    .frame(maxWidth: 130)
                werte
            }
        }
    }

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Heute").font(.caption.weight(.semibold)).foregroundStyle(gruen)
            Text("\(zahl(e.kcal)) kcal").font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private var werte: some View {
        VStack(spacing: 9) {
            Balken(titel: "Kalorien", wert: "\(zahl(e.kcal)) / \(zahl(s?.kcalZiel))", anteil: anteil(e.kcal, s?.kcalZiel),
                   farbe: e.kcalFarbe)
            Balken(titel: "Eiweiß", wert: "\(zahl(e.eiweiss)) / \(zahl(s?.eiweissZiel)) g", anteil: anteil(e.eiweiss, s?.eiweissZiel))
            Balken(titel: "Trinken", wert: "\(widgetZahl((e.trinken / 100).rounded() / 10)) l", anteil: anteil(e.trinken, s?.trinkenZiel), farbe: .blue)
        }
    }

    private func kennwert(_ t: String, _ w: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.caption).foregroundStyle(.secondary)
            Text(w).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var knoepfe: some View { SchnellKnoepfe(kreatin: e.kreatin) }
}

private struct SchnellKnoepfe: View {
    let kreatin: Bool

    var body: some View {
        HStack(spacing: 6) {
            Button(intent: WasserEintragenIntent()) {
                HStack(spacing: 3) {
                    Image(systemName: "drop.fill")
                    Text("0,5 l").lineLimit(1).fixedSize()
                }
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 28)
            }
            .controlSize(.small)
            .buttonStyle(.bordered).tint(.blue)
            Button(intent: KreatinEintragenIntent()) {
                Image(systemName: kreatin ? "checkmark" : "pills.fill").frame(maxWidth: .infinity, minHeight: 28)
            }
            .controlSize(.small)
            .buttonStyle(.bordered).tint(gruen)
            .disabled(kreatin)
            .accessibilityLabel(kreatin ? "Kreatin genommen" : "Kreatin eintragen")
        }
    }
}

// MARK: Erholung

struct ErholungWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.jopfattheicher.scotty.erholung", provider: StandQuelle()) { e in
            ErholungAnsicht(e: e).widgetFlaeche()
        }
        .configurationDisplayName("Schlaf & Erholung")
        .description("Letzte Nacht laut Polar Loop.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .systemSmall])
    }
}

private struct ErholungAnsicht: View {
    let e: StandEintrag
    @Environment(\.widgetFamily) private var familie

    private var s: WidgetStand? { e.stand }
    private var schlafAnteil: Double { anteil(s?.schlafMin.map(Double.init), s.map { Double($0.schlafBedarfMin) }) }

    var body: some View {
        switch familie {
        case .accessoryCircular:
            Gauge(value: schlafAnteil) {
                Image(systemName: "moon.fill")
            } currentValueLabel: {
                Text(dauer(s?.schlafMin)).minimumScaleFactor(0.6)
            }
            .gaugeStyle(.accessoryCircular)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label(dauer(s?.schlafMin) + " h", systemImage: "moon.fill").font(.headline)
                Text("Erholung \(erholungText(s?.erholung))").font(.caption).lineLimit(1)
                Text("Puls \(s?.pulsNacht.map(String.init) ?? "–") · HRV \(s?.hrv.map(String.init) ?? "–")").font(.caption2).lineLimit(1)
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                Label("Schlaf", systemImage: "moon.fill").font(.caption.weight(.semibold)).foregroundStyle(.indigo)
                Text(dauer(s?.schlafMin) + " h").font(.title.weight(.bold)).monospacedDigit().minimumScaleFactor(0.7)
                Text(erholungText(s?.erholung)).font(.subheadline.weight(.medium)).lineLimit(1)
                Spacer(minLength: 0)
                Text("Puls \(s?.pulsNacht.map(String.init) ?? "–") · HRV \(s?.hrv.map(String.init) ?? "–")")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

// MARK: Schnellknöpfe

struct SchnellWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.jopfattheicher.scotty.schnell", provider: StandQuelle()) { e in
            SchnellAnsicht(e: e).widgetFlaeche()
        }
        .configurationDisplayName("Wasser & Kreatin")
        .description("Eintragen mit einem Tipp, ohne Scotty zu öffnen.")
        .supportedFamilies([.systemSmall])
    }
}

private struct SchnellAnsicht: View {
    let e: StandEintrag

    var body: some View {
        VStack(spacing: 8) {
            Balken(titel: "Trinken", wert: "\(widgetZahl((e.trinken / 100).rounded() / 10)) l",
                   anteil: anteil(e.trinken, e.stand?.trinkenZiel), farbe: .blue)
            Button(intent: WasserEintragenIntent()) {
                Label("Wasser 0,5 l", systemImage: "drop.fill").font(.caption.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.bordered).tint(.blue)
            Button(intent: KreatinEintragenIntent()) {
                Label(e.kreatin ? "Genommen" : "Kreatin", systemImage: e.kreatin ? "checkmark" : "pills.fill")
                    .font(.caption.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.bordered).tint(gruen).disabled(e.kreatin)
        }
    }
}

// MARK: Gewicht

struct GewichtWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.jopfattheicher.scotty.gewicht", provider: StandQuelle()) { e in
            GewichtAnsicht(e: e).widgetFlaeche()
        }
        .configurationDisplayName("Gewicht")
        .description("Dein 7-Tage-Schnitt und der Verlauf.")
        .supportedFamilies([.accessoryRectangular, .systemSmall, .systemMedium])
    }
}

private struct GewichtAnsicht: View {
    let e: StandEintrag
    @Environment(\.widgetFamily) private var familie

    private var punkte: [WidgetStand.GewichtPunkt] { Array((e.stand?.gewicht ?? []).suffix(30)) }
    private var schnitt: String { e.stand?.gewichtSchnitt.map { String(format: "%.1f", $0).replacingOccurrences(of: ".", with: ",") + " kg" } ?? "– kg" }

    var body: some View {
        switch familie {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(schnitt).font(.headline).monospacedDigit()
                Text("Schnitt 7 Tage").font(.caption2)
                verlauf
            }
        default:
            VStack(alignment: .leading, spacing: 4) {
                Text("Gewicht").font(.caption.weight(.semibold)).foregroundStyle(gruen)
                Text(schnitt).font(.title2.weight(.bold)).monospacedDigit().minimumScaleFactor(0.7)
                Text("Schnitt 7 Tage").font(.caption2).foregroundStyle(.secondary)
                verlauf
            }
        }
    }

    @ViewBuilder private var verlauf: some View {
        if punkte.count >= 2, let lo = punkte.map(\.kg).min(), let hi = punkte.map(\.kg).max() {
            Chart(punkte) {
                LineMark(x: .value("Tag", $0.datum), y: .value("kg", $0.kg)).interpolationMethod(.monotone)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: (lo - 0.3)...(hi + 0.3))
            .foregroundStyle(gruen)
            .accessibilityLabel("Gewichtsverlauf, \(punkte.count) Messungen")
        } else {
            Spacer(minLength: 0)
            if familie != .accessoryRectangular {
                Text("Kurve ab zwei Messungen").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: Nächstes Training

struct NaechstesTrainingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.jopfattheicher.scotty.training", provider: StandQuelle()) { e in
            NaechstesTrainingAnsicht(e: e).widgetFlaeche()
        }
        .configurationDisplayName("Nächstes Training")
        .description("Wann du das nächste Mal im Studio bist.")
        .supportedFamilies([.accessoryInline, .accessoryRectangular, .systemSmall])
    }
}

private struct NaechstesTrainingAnsicht: View {
    let e: StandEintrag
    @Environment(\.widgetFamily) private var familie

    private var termin: Date? { e.stand?.naechstesTraining }
    private var tag: String { termin?.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "de_DE"))) ?? "Kein Training" }
    private var kurz: String { termin?.formatted(.dateTime.weekday(.abbreviated).hour().minute().locale(Locale(identifier: "de_DE"))) ?? "kein Termin" }
    private var uhr: String { termin?.formatted(.dateTime.hour().minute().locale(Locale(identifier: "de_DE"))) ?? "" }

    var body: some View {
        switch familie {
        case .accessoryInline:
            Label("Training \(kurz)", systemImage: "dumbbell.fill")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label("Training", systemImage: "dumbbell.fill").font(.caption)
                Text(tag).font(.headline).lineLimit(1)
                Text(uhr).font(.caption)
            }
        default:
            VStack(alignment: .leading, spacing: 4) {
                Label("Training", systemImage: "dumbbell.fill").font(.caption.weight(.semibold)).foregroundStyle(gruen)
                Spacer(minLength: 0)
                Text(tag).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(uhr).font(.title2.weight(.semibold)).monospacedDigit()
            }
        }
    }
}
