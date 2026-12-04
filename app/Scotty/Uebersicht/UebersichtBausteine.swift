import SwiftUI

/// Navigationszustand innerhalb der Übersicht (Pfade je Bereich, Einstellungen, Vollbild-Foto).
/// Eigene Instanz neben `Navigation`, damit der Demo-Start Detailseiten direkt öffnen kann.
@MainActor
@Observable
final class UebersichtZustand {
    static let shared = UebersichtZustand()

    enum Ziel: Hashable, Sendable {
        case eintrag(String)
        /// Eine Mahlzeit aus einem oder mehreren Fotos (Einträge in Aufnahme-Reihenfolge).
        case mahlzeit([String])
        case uebung(String)
        case einheit(String)
        /// Eine Übung (oder ein Supersatz) in einem bestimmten Training: `block` ist `TrainingsBlock.id`.
        case block(einheit: String, block: String)
        /// Detailseite „Puls“ (Polar Loop).
        case puls
        /// Detailseite „Schlaf“ (letzte Nacht, Schlafschuld).
        case schlaf
        /// Detailseite „Energie“ (Energiekurve des Tages, Koffein im Körper).
        case energie
        /// Detailseite „Muskeln“ (Erholungskarte).
        case muskeln
        /// Seite „Analysen“: was Scotty aus den Daten liest, wie belastbar es schon ist und was es genauer macht.
        case analysen
        /// Laborwerte: Befund scannen, Werte mit Bereich.
        case labor
        /// Statusbilder: Aufnahme mit Umriss, Zeitraffer, Galerie.
        case statusbilder
        /// Wecker planen und sehen, ob man vom Wecker oder von selbst aufgewacht ist.
        case wecker
        /// Alle Einträge (Fotos und Texte) mit Filter – früher ein eigener Bereich.
        case eintraege
    }

    var heutePfad: [Ziel] = []
    var koerperPfad: [Ziel] = []
    var essenPfad: [Ziel] = []
    var trainingPfad: [Ziel] = []
    /// Blatt „Ich“ (Körper, Ziele, Training, Geräte, Aufnahme und Daten).
    var einstellungenOffen = false
    /// Erster Start bzw. „Ziele ändern“ (bildschirmfüllend).
    var startOffen = false
    /// Consumer-Erststart: drei Wege (einrichten, umsehen, loslegen).
    var willkommenOffen = false
    /// Nach „Ziele“ in der Einrichtung gleich Training und Geräte zeigen.
    var geraeteNachStart = false
    var geraeteOffen = false
    /// Schritt „Nimmst du Nahrungsergänzungsmittel?“ (zwischen Zielen und Geräten bzw. vom Hinweis auf „Heute“).
    var supplementeOffen = false
    /// „Aussetzen …“ in der Supplement-Mitteilung: Auswahl der Dauer (F16).
    var supplementPauseFragen = false
    /// Nur für Bildschirmfotos (`-demo supplements`, `supplements-pause`): Ich › Supplements aufgeschlagen.
    var demoSupplementeOffen = false
    /// Seite „Trainingsplan“ (Fragen bzw. Übersicht); in der Einrichtung nach Training und Geräte.
    var planOffen = false
    /// `planOffen` kommt aus der Einrichtung („Später“ statt „Schließen“).
    var planEinrichtung = false
    /// Einrichtung: nach Training und Geräte gleich den Trainingsplan anbieten.
    var planNachGeraete = false
    /// Blatt „Wann trainierst du diese Woche?“ (ohne feste Trainingstage).
    var wocheOffen = false
    /// Wochenrückblick als Story (bildschirmfüllend).
    var storyOffen = false
    /// Steht die Übersicht gerade auf dem Bildschirm? (Demo-Ziele warten darauf, bevor sie Blätter öffnen.)
    var sichtbar = false
    /// Welche Woche die Story zeigt: ein Zeitpunkt in der Woche danach (`nil` = die zuletzt abgeschlossene).
    var storyBezug: Date?
    /// Blatt mit allen Wochenrückblicken.
    var wochenOffen = false
    /// Körper und Essen: „Heute“ oder „Verlauf“.
    var koerperVerlauf = false
    var essenVerlauf = false

    /// Geht zu einer Seite, ohne im Kreis zu laufen: Liegt sie im Bereich schon im Stapel, springt die App dorthin
    /// zurück, statt sie ein zweites Mal obendrauf zu legen.
    func geheZu(_ ziel: Ziel, in bereich: Navigation.UebersichtBereich) {
        func tu(_ pfad: inout [Ziel]) {
            if let i = pfad.lastIndex(of: ziel) {
                pfad.removeSubrange((i + 1)...)
            } else {
                pfad.append(ziel)
            }
        }
        switch bereich {
        case .heute: tu(&heutePfad)
        case .koerper: tu(&koerperPfad)
        case .essen: tu(&essenPfad)
        case .training: tu(&trainingPfad)
        }
    }

    /// Öffnet eine Detailseite im Bereich, der gerade vorn ist.
    func oeffne(_ ziel: Ziel, in bereich: Navigation.UebersichtBereich) {
        switch bereich {
        case .heute: heutePfad.append(ziel)
        case .koerper: koerperPfad.append(ziel)
        case .essen: essenPfad.append(ziel)
        case .training: trainingPfad.append(ziel)
        }
    }
    /// Sheet „Polar Loop koppeln“.
    var bandKoppelnOffen = false
    /// Eintrag, dessen Foto gerade im Vollbild steht.
    var vollbildFoto: String?
    var zeitraum: UebersichtRechnung.Zeitraum = .zweiWochen
    /// Nur für Bildschirmfotos (`-demo …-unten`): lange Seiten starten am unteren Ende.
    var demoUnten = false
    /// Nur für Bildschirmfotos (`-demo heute-mitte`): Seite in der Mitte aufschlagen.
    var demoMitte = false
    /// Claude-Durchsicht offen mit diesen Einträgen (Karte „unsicher“ auf Heute, Demo `claude-durchsicht`).
    var durchsicht: [String]?
    /// Nur für Bildschirmfotos (`-demo plan-anpassen`): dieser Tagesvorschlag im Blatt „Anpassen“.
    var demoAnpassen: TagesVorschlag?
    /// Nur für Bildschirmfotos (`-demo daten`, `-demo tresor`): Ich › Daten und KI (› Tresor) aufgeschlagen.
    var demoDatenOffen = false
    var demoTresorOffen = false
    /// Nur für Bildschirmfotos (`-demo band`, `band-fehler`, `band-unten`): Ich › Polar Loop aufgeschlagen.
    var demoBandOffen = false
    /// Nur für Bildschirmfotos (`-demo ueber-scotty`, `ueber-scotty-unten`): Ich › Über Scotty aufgeschlagen.
    var demoUeberOffen = false
}

extension View {
    /// Startet die Seite unten, wenn der Demo-Start das verlangt (sonst wie gewohnt oben).
    func demoAnker() -> some View {
        modifier(DemoAnker())
    }
}

private struct DemoAnker: ViewModifier {
    @Environment(UebersichtZustand.self) private var zustand
    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            // Neu starten, sobald der Demo-Start die Marke setzt: Die Seite steht oft schon vorher.
            content.task(id: zustand.demoUnten || zustand.demoMitte) {
                guard zustand.demoUnten || zustand.demoMitte else { return }
                for _ in 0..<6 {
                    try? await Task.sleep(for: .milliseconds(500))
                    if zustand.demoMitte {
                        proxy.scrollTo(DemoUntenMarke.mitte, anchor: .top)
                    } else {
                        proxy.scrollTo(DemoUntenMarke.kennung, anchor: .bottom)
                    }
                }
            }
        }
    }
}

/// Unsichtbare Marke am Seitenende für `demoAnker()` (nur im Demo-Modus eingefügt).
struct DemoUntenMarke: View {
    static let kennung = "demo-unten"
    static let mitte = "demo-mitte"
    var id = kennung
    var body: some View {
        Color.clear.frame(height: 1).id(id).accessibilityHidden(true)
    }
}

/// Fügt am Ende einer Liste/eines Formulars die Demo-Marke ein (nur im Demo-Modus).
struct DemoUntenAbschnitt: View {
    @Environment(UebersichtZustand.self) private var zustand
    var body: some View {
        if zustand.demoUnten {
            Section {
                DemoUntenMarke()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
        }
    }
}

// MARK: - Karten und Zeilen

/// Abschnittskopf über einer Karte (wie die Kopfzeilen einer gruppierten Liste, aber etwas kräftiger).
struct AbschnittsKopf: View {
    let titel: String
    var zusatz: String?

    init(_ titel: String, zusatz: String? = nil) {
        self.titel = titel
        self.zusatz = zusatz
    }

    var body: some View {
        // Passt der Zusatz nicht mehr daneben (große Schrift), steht er darunter.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                titelText.fixedSize()
                Spacer(minLength: 8)
                zusatzText?.fixedSize()
            }
            VStack(alignment: .leading, spacing: 2) {
                titelText
                zusatzText
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
        .accessibilityAddTraits(.isHeader)
    }

    private var titelText: some View { Text(titel).font(.title3.weight(.semibold)) }
    private var zusatzText: Text? { zusatz.map { Text($0).font(.subheadline).foregroundStyle(.secondary) } }
}

/// Ruhiger Fortschrittsbalken: graue Spur, Füllung in der Akzentfarbe.
struct ZielBalken: View {
    let anteil: Double
    var hoehe: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.systemFill))
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: anteil <= 0 ? 0 : max(hoehe, geo.size.width * anteil))
            }
        }
        .frame(height: hoehe)
        .accessibilityHidden(true)
    }
}

/// Großer Wert gegen ein Ziel: „1.470 von 2.300 kcal“, Balken, „noch 830 kcal bis zum Ziel“.
struct ZielWert: View {
    let titel: String
    let wert: String
    let einheit: String
    let zielZeile: String?
    let anteil: Double
    let hinweis: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titel)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) { zahl; ziel }
                VStack(alignment: .leading, spacing: 2) { zahl; ziel }
            }
            ZielBalken(anteil: anteil)
            Text(hinweis)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(titel)
        .accessibilityValue("\(wert) \(einheit) \(zielZeile ?? ""), \(hinweis)")
    }

    private var zahl: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(wert)
                .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                .monospacedDigit()
            Text(einheit)
                .font(.headline)
        }
        .fixedSize()
    }

    @ViewBuilder private var ziel: some View {
        if let zielZeile {
            Text(zielZeile)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }
}

/// Leerer Zustand: Symbol, Titel, Klartext, was als Nächstes passiert, optional ein Knopf.
struct LeerHinweis: View {
    let symbol: String
    let titel: String
    let text: String
    var knopf: (titel: String, symbol: String, aktion: () -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .regular))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(titel)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(text)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let knopf {
                Button(action: knopf.aktion) {
                    Label(knopf.titel, systemImage: knopf.symbol)
                }
                .buttonStyle(AkzentKnopfStil())
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: 420)
        .padding(.horizontal, 24)
        .padding(.vertical, 32)
        .frame(maxWidth: .infinity)
    }
}

/// Kleine Karte mit Hinweis, wenn innerhalb eines Bereichs etwas fehlt (z. B. keine Gewichtsmessung).
struct KartenHinweis: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Leiste der Übersicht

/// Leiste jeder Übersichtsseite: rechts „Ich“ (Körper, Ziele, Geräte, Daten). Die Kamera hat ihren eigenen Knopf
/// in der Leiste unten.
struct UebersichtLeiste: ViewModifier {
    @Environment(ScottyKern.self) private var kern
    @Environment(UebersichtZustand.self) private var zustand

    func body(content: Content) -> some View {
        content
            .toolbar {
                // Oben links: der Wochenrückblick als rundes Symbol mit der Kalenderwoche.
                ToolbarItem(placement: .topBarLeading) {
                    WochenKnopf()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        zustand.einstellungenOffen = true
                    } label: {
                        if let buchstabe = kern.einstellungen.profil.initiale {
                            Text(buchstabe)
                                .font(.body.weight(.semibold))
                        } else {
                            Image(systemName: "person.fill")
                        }
                    }
                    .accessibilityLabel("Ich")
                    .accessibilityHint("Körper, Ziele, Geräte und Daten")
                }
            }
    }
}

extension View {
    func uebersichtLeiste() -> some View { modifier(UebersichtLeiste()) }

    /// Inhalt einer Karte mit Standard-Innenabstand.
    func kartenInhalt() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .karte()
    }
}
