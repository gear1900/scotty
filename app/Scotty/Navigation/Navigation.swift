import Foundation
import Observation

/// Zentraler Navigationszustand der App. Ihn nutzen die Schnellkamera (A2), die Übersicht (A3) und die
/// App-Intents: Ein Intent ruft `anfordern(_:)` auf – egal ob die App kalt startet oder schon läuft.
/// Solange der Kern noch nicht verbunden ist (Kaltstart), bleibt die Anfrage liegen und wird beim
/// Verbinden aufgelöst.
@MainActor
@Observable
final class Navigation {
    /// Die eine Instanz für App und Intents.
    static let shared = Navigation()

    /// Was den ganzen Bildschirm füllt.
    enum Bildschirm: Hashable, Sendable {
        case kamera
        case uebersicht
    }

    /// Bereiche der Übersicht: nach den Fragen der Nutzer sortiert, nicht nach Datenquelle.
    enum UebersichtBereich: String, CaseIterable, Hashable, Sendable {
        case heute, koerper, essen, training
    }

    /// Sheet über dem aktuellen Bildschirm.
    enum Blatt: Identifiable, Hashable, Sendable {
        case notiz(String)
        case saetze(String)
        /// „Nur Text“: neuer Eintrag ohne Foto.
        case text
        /// „Übung wählen“ statt eines Fotos.
        case uebungWaehlen

        var id: String {
            switch self {
            case .notiz(let id): "notiz-\(id)"
            case .saetze(let id): "saetze-\(id)"
            case .text: "text"
            case .uebungWaehlen: "uebung-waehlen"
            }
        }

        var eintragId: String? {
            switch self {
            case .notiz(let id), .saetze(let id): id
            case .text, .uebungWaehlen: nil
            }
        }
    }

    /// Was angefordert werden kann (von Intents, Knöpfen, Demo-Start).
    enum Ziel: Hashable, Sendable {
        case kamera
        case uebersicht(UebersichtBereich?)
        /// Notiz zum letzten Foto (höchstens `Navigation.frischeFenster` alt).
        case notizZumLetztenFoto
        /// Sätze zum letzten Trainingsfoto (höchstens `Navigation.frischeFenster` alt).
        case saetzeZumLetztenTraining
        case notiz(String)
        case saetze(String)
        /// Passende Eingabe zu einem Eintrag: Training → Sätze, sonst Notiz.
        case eingabe(String)
        /// „Nur Text“ (neuer Eintrag ohne Foto) über der Schnellkamera.
        case text
    }

    /// Kurzer Hinweis, z. B. wenn es noch kein Foto gibt. `id` ändert sich bei jedem neuen Hinweis.
    struct Hinweis: Identifiable, Hashable, Sendable {
        let id = UUID()
        var text: String
        var symbol: String
    }

    /// Ergebnis einer Auflösung (rein, testbar).
    struct Aufloesung: Hashable, Sendable {
        var bildschirm: Bildschirm
        var blatt: Blatt?
        var bereich: UebersichtBereich?
        var hinweis: String?
    }

    /// Wie alt das „letzte“ Foto für die Intents höchstens sein darf.
    static let frischeFenster: TimeInterval = 12 * 3600

    /// Start über das App-Symbol landet auf „Heute“. Die Kamera kommt nur über Kamerataste, Aktionstaste,
    /// Sperrbildschirm oder den Kamera-Knopf (`anfordern(.kamera)`).
    var bildschirm: Bildschirm = .uebersicht
    var blatt: Blatt?
    var uebersichtBereich: UebersichtBereich = .heute
    var hinweis: Hinweis?
    /// „Kein Training“: Kamera soll für diesen Eintrag die normale Vorschau zeigen.
    var vorschauFuer: String?

    /// Anfrage, die noch auf den Kern wartet (Kaltstart über einen Intent).
    private(set) var offeneAnfrage: Ziel?
    @ObservationIgnored private weak var kern: ScottyKern?

    init() {}

    /// Verbindet den Kern; eine liegengebliebene Anfrage wird jetzt aufgelöst.
    func verbinde(_ kern: ScottyKern) {
        self.kern = kern
        if let anfrage = offeneAnfrage {
            offeneAnfrage = nil
            anwenden(anfrage, kern: kern)
        }
    }

    /// Ein Ziel anfordern. Ohne verbundenen Kern wird es vorgemerkt.
    func anfordern(_ ziel: Ziel) {
        guard let kern else {
            offeneAnfrage = ziel
            return
        }
        anwenden(ziel, kern: kern)
    }

    private func anwenden(_ ziel: Ziel, kern: ScottyKern) {
        let a = Self.aufloesen(ziel, eintraege: kern.speicher.eintraege)
        bildschirm = a.bildschirm
        if let bereich = a.bereich { uebersichtBereich = bereich }
        blatt = a.blatt
        // Offene Übung: Kamera (Kamerataste, Aktionstaste, Sperrbildschirm) öffnet direkt wieder die Sätze.
        if ziel == .kamera, let id = Self.offeneUebungOeffnen(kern) { blatt = .saetze(id) }
        hinweis = a.hinweis.map { Hinweis(text: $0, symbol: "info.circle") }
    }

    /// Reine Auflösung eines Ziels gegen die sichtbaren Einträge (neueste zuerst).
    static func aufloesen(_ ziel: Ziel, eintraege: [Eintrag], jetzt: Date = Zeitgeber.jetzt) -> Aufloesung {
        // Text-Einträge haben kein Foto: Sie zählen nicht als „letztes Foto“.
        func frisch(_ e: Eintrag) -> Bool {
            !e.geloescht && !e.istNurText && jetzt.timeIntervalSince(e.aufgenommen) <= frischeFenster
        }
        switch ziel {
        case .kamera:
            return Aufloesung(bildschirm: .kamera)
        case .uebersicht(let bereich):
            return Aufloesung(bildschirm: .uebersicht, bereich: bereich)
        case .notizZumLetztenFoto:
            guard let e = eintraege.first(where: frisch) else {
                return Aufloesung(bildschirm: .kamera,
                                  hinweis: "Noch kein aktuelles Foto. Nimm zuerst eins auf, dann kannst du es kommentieren.")
            }
            return Aufloesung(bildschirm: .kamera, blatt: .notiz(e.id))
        case .saetzeZumLetztenTraining:
            guard let e = eintraege.first(where: { frisch($0) && $0.art == .training }) else {
                return Aufloesung(bildschirm: .kamera,
                                  hinweis: "Noch kein Trainingsfoto. Fotografiere zuerst das Gerät, dann trägst du die Sätze ein.")
            }
            return Aufloesung(bildschirm: .kamera, blatt: .saetze(Fotogruppen.saetzeZiel(fuer: e, in: eintraege).id))
        case .notiz(let id):
            return Aufloesung(bildschirm: .kamera, blatt: .notiz(id))
        case .saetze(let id):
            return Aufloesung(bildschirm: .kamera, blatt: .saetze(id))
        case .eingabe(let id):
            let e = eintraege.first { $0.id == id }
            return Aufloesung(bildschirm: .kamera, blatt: e.map { eingabeBlatt($0, eintraege: eintraege) } ?? .notiz(id))
        case .text:
            return Aufloesung(bildschirm: .kamera, blatt: .text)
        }
    }

    /// Passendes Blatt zu einem Eintrag: Training mit Foto oder „Übung wählen“ (Text mit Gruppe) → Sätze (am Träger
    /// seiner Gruppe), sonst (auch „Nur Text“) Notiz.
    static func eingabeBlatt(_ e: Eintrag, eintraege: [Eintrag] = []) -> Blatt {
        guard e.art == .training, !e.istNurText || e.gruppe != nil else { return .notiz(e.id) }
        return .saetze(Fotogruppen.saetzeZiel(fuer: e, in: eintraege).id)
    }

    /// Träger der offenen Übung, wenn die App sie (wieder) zeigen soll: nicht während der Nutzer gerade über „Kamera“ ein
    /// weiteres Foto dieser Übung macht.
    static func offeneUebungOeffnen(_ kern: ScottyKern, jetzt: Date = Zeitgeber.jetzt) -> String? {
        guard let o = kern.training.offeneUebung(jetzt: jetzt), o.wiederZeigen else { return nil }
        if let bis = o.fortsetzenBis, jetzt <= bis { return nil }
        return o.traegerId
    }

    /// Nach der Vorschau eines anderen Fotos (Wasser zwischen den Sätzen): zurück in die offene Übung.
    func zurOffenenUebung() {
        guard let kern, blatt == nil, let o = kern.training.offeneUebung(), o.wiederZeigen else { return }
        blatt = .saetze(o.traegerId)
    }

    /// Beim Aktivwerden der App: offene Übung zeigen, wenn gerade nichts anderes offen ist.
    func offeneUebungZeigen() {
        guard let kern, blatt == nil, bildschirm == .kamera, let id = Self.offeneUebungOeffnen(kern) else { return }
        blatt = .saetze(id)
    }

    /// App geht in den Hintergrund: Beim nächsten Öffnen über das App-Symbol soll „Heute“ stehen, nicht die Kamera.
    /// Ausnahmen: ein offenes Blatt (Eingabe läuft) und eine offene Übung (im Studio geht es an der Kamera weiter).
    func inDenHintergrund() {
        guard blatt == nil, bildschirm == .kamera, kern?.training.offeneUebung() == nil else { return }
        bildschirm = .uebersicht
        uebersichtBereich = .heute
    }

    /// Öffnet eine Eingabe über dem aktuellen Bildschirm (ohne den Bildschirm zu wechseln) – z. B. aus der Übersicht.
    func zeigeEingabe(fuer eintrag: Eintrag) {
        blatt = Self.eingabeBlatt(eintrag, eintraege: kern?.speicher.eintraege ?? [])
    }
}
