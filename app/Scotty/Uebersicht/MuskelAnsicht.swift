import SwiftUI

// Erholungskarte der Muskeln: eine Körperfigur von vorn und hinten, jeder Muskel in der Farbe seines Zustands
// (rot frisch trainiert, orange erholt sich, grün bereit). Faustregeln, keine Messung.

@MainActor
enum MuskelLage {
    static func regeln(_ kern: ScottyKern, jetzt: Date = Zeitgeber.jetzt) -> [MuskelRegel] {
        guard let training = kern.standLeser.stand?.training else { return [] }
        return MuskelRechnung.regelmaessigkeit(einheiten: training.einheiten, gruppeVon: MuskelRechnung.gruppen(training),
                                               katalogMuskeln: MuskelRechnung.katalogMuskeln(training),
                                               jetzt: jetzt, kalender: .current)
    }

    static func staende(_ kern: ScottyKern, jetzt: Date = Zeitgeber.jetzt) -> [MuskelStand] {
        guard let training = kern.standLeser.stand?.training else { return [] }
        return MuskelRechnung.staende(einheiten: training.einheiten, gruppeVon: MuskelRechnung.gruppen(training),
                                      katalogMuskeln: MuskelRechnung.katalogMuskeln(training),
                                      beginnMinuten: kern.einstellungen.trainingsbeginnMinuten, jetzt: jetzt,
                                      kalender: .current)
    }
}

extension MuskelStand.Zustand {
    var farbe: Color {
        switch self {
        case .frisch: Color(red: 0.90, green: 0.26, blue: 0.22)
        case .erholtSich: Color(red: 0.95, green: 0.62, blue: 0.15)
        case .bereit: Color(red: 0.25, green: 0.72, blue: 0.42)
        }
    }
}

extension MuskelRegel.Stufe {
    var farbe: Color {
        switch self {
        case .garNicht: Color(red: 0.90, green: 0.26, blue: 0.22)
        case .wenig: Color(red: 0.95, green: 0.62, blue: 0.15)
        case .regelmaessig: Color(red: 0.25, green: 0.72, blue: 0.42)
        }
    }
}

// MARK: - Figur

/// Körperfigur vorn und hinten. Gezeichnet in einem Raster von 200 × 440 je Ansicht.
struct MuskelFigur: View {
    /// Farbe je Muskel und der Text für VoiceOver.
    let farben: [Muskel: Color]
    let beschreibung: String
    /// Farbe für Muskeln ohne Eintrag in `farben`.
    var sonst: Color = MuskelStand.Zustand.bereit.farbe

    init(staende: [MuskelStand]) {
        farben = Dictionary(staende.map { ($0.muskel, $0.zustand.farbe) }, uniquingKeysWith: { a, _ in a })
        beschreibung = Self.beschreibung(staende)
    }

    /// Muskelbild einer Übung: Hauptmuskeln kräftig, mitarbeitende Muskeln heller, alles andere in Körperfarbe.
    init(zuordnung z: MuskelZuordnung) {
        var f: [Muskel: Color] = [:]
        for m in z.neben { f[m] = Self.nebenFarbe }
        for m in z.haupt { f[m] = Self.hauptFarbe }
        farben = f
        sonst = Color(.systemGray4)
        var teile: [String] = []
        if !z.haupt.isEmpty { teile.append("Hauptmuskeln: \(z.haupt.map(\.name).joined(separator: ", "))") }
        if !z.neben.isEmpty { teile.append("Arbeitet mit: \(z.neben.map(\.name).joined(separator: ", "))") }
        beschreibung = teile.joined(separator: ". ")
    }

    static let hauptFarbe = Color.accentColor
    static let nebenFarbe = Color.accentColor.opacity(0.38)

    init(regeln: [MuskelRegel]) {
        farben = Dictionary(regeln.map { ($0.muskel, $0.stufe.farbe) }, uniquingKeysWith: { a, _ in a })
        func namen(_ s: MuskelRegel.Stufe) -> String { regeln.filter { $0.stufe == s }.map(\.muskel.name).joined(separator: ", ") }
        var teile: [String] = []
        if !namen(.garNicht).isEmpty { teile.append("Gar nicht trainiert: \(namen(.garNicht))") }
        if !namen(.wenig).isEmpty { teile.append("Kommt zu kurz: \(namen(.wenig))") }
        if !namen(.regelmaessig).isEmpty { teile.append("Regelmäßig: \(namen(.regelmaessig))") }
        beschreibung = teile.joined(separator: ". ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ansicht(vorn: true)
            ansicht(vorn: false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(beschreibung)
    }

    static func beschreibung(_ staende: [MuskelStand]) -> String {
        func namen(_ z: MuskelStand.Zustand) -> String { staende.filter { $0.zustand == z }.map(\.muskel.name).joined(separator: ", ") }
        var teile: [String] = []
        if !namen(.frisch).isEmpty { teile.append("Frisch trainiert: \(namen(.frisch))") }
        if !namen(.erholtSich).isEmpty { teile.append("Erholt sich: \(namen(.erholtSich))") }
        teile.append(teile.isEmpty ? "Alle Muskeln bereit" : "Alles andere bereit")
        return teile.joined(separator: ". ")
    }

    private func ansicht(vorn: Bool) -> some View {
        VStack(spacing: 6) {
            Canvas { kontext, groesse in
                let s = min(groesse.width / 200, groesse.height / 440)
                let versatz = CGAffineTransform(translationX: (groesse.width - 200 * s) / 2, y: 0).scaledBy(x: s, y: s)
                // Jedes Körperteil einzeln füllen: Gespiegelte Formen laufen andersherum und würden sich in einem
                // gemeinsamen Pfad dort auslöschen, wo sie sich überlappen.
                for teil in Self.koerper {
                    kontext.fill(teil.applying(versatz), with: .color(Color(.systemGray4)))
                }
                for (muskel, pfad) in vorn ? Self.vorn : Self.hinten {
                    let p = pfad.applying(versatz)
                    kontext.fill(p, with: .color(farben[muskel] ?? sonst))
                    // Dünne Fuge in Körperfarbe, damit sich benachbarte Muskeln absetzen.
                    kontext.stroke(p, with: .color(Color(.systemGray4)), lineWidth: 1)
                }
            }
            .aspectRatio(200.0 / 440.0, contentMode: .fit)
            Text(vorn ? "Vorn" : "Hinten")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Formen

    /// Geschlossene, weich gerundete Form durch die Punkte (Catmull-Rom-Kurve).
    private static func form(_ p: [(CGFloat, CGFloat)]) -> Path {
        let q = p.map { CGPoint(x: $0.0, y: $0.1) }
        let n = q.count
        var pfad = Path()
        guard n > 2 else { return pfad }
        pfad.move(to: q[0])
        for i in 0..<n {
            let a = q[(i + n - 1) % n], b = q[i], c = q[(i + 1) % n], d = q[(i + 2) % n]
            pfad.addCurve(to: c,
                          control1: CGPoint(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6),
                          control2: CGPoint(x: c.x - (d.x - b.x) / 6, y: c.y - (d.y - b.y) / 6))
        }
        pfad.closeSubpath()
        return pfad
    }

    private static func gespiegelt(_ p: Path) -> Path {
        p.applying(CGAffineTransform(translationX: 200, y: 0).scaledBy(x: -1, y: 1))
    }

    /// Dasselbe noch einmal auf der anderen Körperseite.
    private static func beide(_ p: Path) -> Path {
        var r = p
        r.addPath(gespiegelt(p))
        return r
    }

    private static func beide(_ teile: [[(CGFloat, CGFloat)]]) -> Path {
        var r = Path()
        for t in teile { r.addPath(beide(form(t))) }
        return r
    }

    /// Umriss des Körpers: Kopf, Hals, Rumpf, Arme, Beine.
    private static let koerper: [Path] = {
        var p: [Path] = []
        p.append(Path(ellipseIn: CGRect(x: 83, y: 8, width: 34, height: 42)))
        p.append(form([(91, 44), (109, 44), (112, 64), (88, 64)]))
        let links: [(CGFloat, CGFloat)] = [(88, 60), (74, 68), (60, 74), (50, 84), (52, 104), (58, 120), (62, 150),
                                           (66, 180), (63, 206), (58, 230), (58, 250)]
        let rumpf = links + [(100, 262)] + links.reversed().map { (200 - $0.0, $0.1) } + [(100, 58)]
        p.append(form(rumpf))
        let arm: [(CGFloat, CGFloat)] = [(52, 78), (42, 90), (36, 120), (32, 148), (27, 172), (22, 202), (19, 234),
                                         (16, 256), (19, 275), (28, 277), (33, 258), (33, 240), (38, 210), (42, 184),
                                         (46, 164), (51, 138), (56, 114), (60, 98), (60, 84)]
        let bein: [(CGFloat, CGFloat)] = [(58, 236), (54, 268), (55, 298), (59, 326), (60, 342), (56, 364), (56, 384),
                                          (61, 406), (64, 420), (58, 431), (66, 438), (82, 437), (85, 428), (80, 420),
                                          (84, 398), (88, 376), (86, 354), (86, 338), (91, 308), (96, 276), (99, 254),
                                          (84, 236)]
        p.append(form(arm))
        p.append(gespiegelt(form(arm)))
        p.append(form(bein))
        p.append(gespiegelt(form(bein)))
        return p
    }()

    // Schultermuskel in zwei Streifen je Ansicht: außen der seitliche Teil, innen der vordere (vorn) bzw. hintere (hinten).
    private static let schulterAussen = beide(form([(51, 77.5), (45, 83), (40, 97), (42, 113), (45.5, 111), (46, 97), (49, 86)]))
    private static let schulterInnen = beide(form([(59, 75), (53, 77.5), (50.5, 87), (47.5, 97), (47, 110), (51, 106.5), (56.5, 95), (61, 82)]))
    private static let unterarm = beide(form([(33, 170), (26, 190), (22, 216), (24, 238), (31, 239), (36, 214), (41, 187), (41, 172)]))

    private static let vorn: [(Muskel, Path)] = {
        var bauch = Path()
        for (y, h, x) in [(CGFloat(124), CGFloat(16), CGFloat(86)), (143, 16, 86), (162, 16, 86.5), (181, 24, 88)] {
            bauch.addRoundedRect(in: CGRect(x: x, y: y, width: 98.6 - x, height: h), cornerSize: CGSize(width: 4.5, height: 4.5))
        }
        bauch.addPath(form([(66, 128), (80, 124), (83, 150), (83, 192), (75, 206), (68, 188), (65, 156)]))   // schräge Bauchmuskeln
        return [
            (.brust, beide(form([(63, 82), (98, 84), (98.5, 112), (90, 119), (74, 119), (62, 110), (58, 96)]))),
            (.schulterVorn, schulterInnen),
            (.schulterSeite, schulterAussen),
            (.bizeps, beide(form([(46, 112), (40.5, 128), (41, 148), (43.5, 162), (48, 153), (52, 132), (52, 116)]))),
            // Armbeuger: schmaler Streifen außen am Oberarm, unter dem Bizeps.
            (.armbeuger, beide(form([(36.5, 134), (33.5, 150), (31.5, 162), (35, 169), (40, 161), (39.5, 147), (39, 136)]))),
            (.unterarme, unterarm),
            (.bauch, beide(bauch)),
            (.quadrizeps, beide([
                [(60, 250), (56, 280), (58, 312), (65, 331), (70, 318), (70, 280), (68, 252)],      // außen
                [(72, 246), (82, 246), (85, 290), (80, 328), (73, 328), (71, 290)],                 // Mitte
                [(86, 292), (91, 302), (90, 324), (85, 335), (82, 318), (85, 302)],                 // innen über dem Knie
            ])),
            (.adduktoren, beide(form([(86, 249), (97, 260), (95, 280), (91, 298), (87, 286)]))),    // Innenseite
            (.waden, beide([
                [(60, 350), (57, 372), (60, 400), (66, 404), (70, 376), (68, 350)],
                [(80, 350), (86, 366), (84, 390), (79, 398), (77, 372)],
            ])),
        ]
    }()

    private static let hinten: [(Muskel, Path)] = {
        let trapez = form([(100, 56), (110, 66), (128, 74), (142, 80), (124, 92), (108, 120), (100, 150),
                           (92, 120), (76, 92), (58, 80), (72, 74), (90, 66)])
        var oben = trapez
        oben.addPath(beide(form([(62, 92), (76, 97), (88, 119), (81, 125), (65, 115), (58, 101)])))        // Schulterblatt
        return [
            (.lat, beide(form([(60, 117), (80, 129), (94, 151), (96, 187), (86, 197), (72, 179), (64, 151)]))),
            (.obererRuecken, oben),
            (.untererRuecken, beide(form([(89, 197), (98.5, 192), (98.5, 230), (90, 228), (86, 212)]))),
            (.schulterHinten, schulterInnen),
            (.schulterSeite, schulterAussen),
            (.trizeps, beide(form([(46, 108), (38, 124), (36, 146), (40, 163), (47, 159), (53, 136), (53, 116)]))),
            (.unterarme, unterarm),
            (.gesaess, beide(form([(62, 233), (80, 229), (98.5, 237), (98.5, 262), (84, 272), (66, 268), (58, 250)]))),
            (.beinbeuger, beide([
                [(60, 277), (70, 275), (72, 310), (68, 335), (62, 327), (57, 300)],
                [(76, 277), (92, 275), (92, 306), (86, 335), (78, 335), (75, 306)],
            ])),
            (.waden, beide([
                [(59, 347), (68, 345), (71, 372), (67, 395), (61, 389), (56, 366)],
                [(73, 345), (85, 349), (87, 370), (82, 393), (75, 395), (73, 370)],
            ])),
        ]
    }()
}

/// Legende: drei Punkte mit Klartext.
struct MuskelLegende: View {
    var body: some View {
        HStack(spacing: 14) {
            ForEach([MuskelStand.Zustand.frisch, .erholtSich, .bereit], id: \.rawValue) { z in
                HStack(spacing: 6) {
                    Circle().fill(z.farbe).frame(width: 9, height: 9)
                    Text(z.text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct MuskelRegelLegende: View {
    var body: some View {
        HStack(spacing: 14) {
            ForEach([MuskelRegel.Stufe.garNicht, .wenig, .regelmaessig], id: \.rawValue) { s in
                HStack(spacing: 6) {
                    Circle().fill(s.farbe).frame(width: 9, height: 9)
                    Text(s.text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Abschnitt im Training-Tab

struct MuskelAbschnitt: View {
    @Environment(ScottyKern.self) private var kern

    var body: some View {
        let staende = MuskelLage.staende(kern)
        if staende.contains(where: { $0.zuletzt != nil }) {
            Section {
                NavigationLink(value: UebersichtZustand.Ziel.muskeln) {
                    VStack(alignment: .center, spacing: 10) {
                        MuskelFigur(staende: staende)
                            .frame(height: 250)
                        MuskelLegende()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .accessibilityHint("Öffnet die Muskeln im Einzelnen")
            } header: {
                Text("Muskeln")
            }
        }
    }
}

// MARK: - Seite „Muskeln“

struct MuskelDetail: View {
    @Environment(ScottyKern.self) private var kern
    /// Umschalter: Erholung (heute) oder Regelmäßigkeit (letzte vier Wochen).
    @AppStorage("muskelnRegelmaessigkeit") private var zeigtRegeln = false

    var body: some View {
        let staende = MuskelLage.staende(kern)
        let regeln = MuskelLage.regeln(kern)
        List {
            Section {
                VStack(alignment: .center, spacing: 12) {
                    Picker("Ansicht", selection: $zeigtRegeln) {
                        Text("Erholung").tag(false)
                        Text("Regelmäßigkeit").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if zeigtRegeln {
                        MuskelFigur(regeln: regeln)
                            .frame(height: 330)
                        MuskelRegelLegende()
                    } else {
                        MuskelFigur(staende: staende)
                            .frame(height: 330)
                        MuskelLegende()
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            if zeigtRegeln {
                regelAbschnitt("Gar nicht trainiert", regeln.filter { $0.stufe == .garNicht })
                regelAbschnitt("Kommt zu kurz", regeln.filter { $0.stufe == .wenig })
                regelAbschnitt("Regelmäßig", regeln.filter { $0.stufe == .regelmaessig })
                Section {
                    EmptyView()
                } footer: {
                    Text("Ausgewertet werden alle Einheiten der letzten vier Wochen. Sätze zählen voll, wenn der Muskel bei der Übung Hauptmuskel ist, und halb, wenn er nur mitarbeitet. „Kommt zu kurz“ heißt: weniger als 4 Sätze je Woche, oder in weniger als der Hälfte der Wochen Hauptmuskel. Die 4 Sätze sind ein Faustwert; für Muskelaufbau werden meist eher 10 Sätze je Woche empfohlen. Welche Muskeln eine Übung trifft, steht im Übungskatalog; fehlt die Angabe dort, erkennt Scotty sie am Namen der Übung.")
                }
            } else {
                abschnitt("Frisch trainiert", staende.filter { $0.zustand == .frisch })
                abschnitt("Erholt sich", staende.filter { $0.zustand == .erholtSich })
                abschnitt("Bereit", staende.filter { $0.zustand == .bereit })
                Section {
                    EmptyView()
                } footer: {
                    Text("Faustregeln, keine Messung: Ein Muskel gilt bis 24 Stunden nach dem Training als frisch trainiert, bis 72 Stunden als in Erholung (Muskelkater ist oft am zweiten Tag am stärksten), danach als bereit. Hat er bei einer Übung nur mitgearbeitet, gilt er einen Tag lang als in Erholung. Welche Muskeln eine Übung trifft, steht im Übungskatalog; fehlt die Angabe dort, erkennt Scotty sie am Namen der Übung. Sätze zählen die letzten 7 Tage, der Schnitt die 4 Wochen davor. Gezählt werden ausgewertete Einheiten.")
                }
            }
            DemoUntenAbschnitt()
        }
        .demoAnker()
        .navigationTitle("Muskeln")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func regelAbschnitt(_ titel: String, _ liste: [MuskelRegel]) -> some View {
        if !liste.isEmpty {
            Section(titel) {
                ForEach(liste.sorted { $0.saetzeJeWoche < $1.saetzeJeWoche }) { r in
                    HStack(alignment: .center, spacing: 12) {
                        Circle()
                            .fill(r.stufe.farbe)
                            .frame(width: 10, height: 10)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.muskel.name)
                                .font(.body.weight(.medium))
                            Text(Self.regelZeile(r))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Text(r.zuletzt.map { Formate.tagKurz($0) } ?? "noch nie")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// „6,5 Sätze je Woche · in 3 von 4 Wochen“.
    static func regelZeile(_ r: MuskelRegel) -> String {
        guard r.saetzeJeWoche > 0 else { return "kein Satz in vier Wochen" }
        var t = "\(Zahlformat.zahl(r.saetzeJeWoche, stellen: 1)) Sätze je Woche"
        if r.wochenDran == 0 {
            t += " · nur mitgearbeitet"
        } else if r.wochen > 1 {
            t += " · in \(r.wochenDran) von \(r.wochen) Wochen"
        }
        return t
    }

    @ViewBuilder
    private func abschnitt(_ titel: String, _ liste: [MuskelStand]) -> some View {
        if !liste.isEmpty {
            Section(titel) {
                ForEach(liste) { s in
                    zeile(s)
                }
            }
        }
    }

    private func zeile(_ s: MuskelStand) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Circle()
                .fill(s.zustand.farbe)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(s.muskel.name)
                    .font(.body.weight(.medium))
                Text(Self.unterzeile(s))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(s.zuletzt.map { Formate.tagKurz($0) } ?? "noch nie")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    static func unterzeile(_ s: MuskelStand) -> String {
        var t = s.saetzeWoche == 1 ? "1 Satz diese Woche" : "\(s.saetzeWoche) Sätze diese Woche"
        if let schnitt = s.schnittWoche {
            t += " · Schnitt \(Zahlformat.zahl(schnitt, stellen: 1))"
        }
        return t
    }
}
