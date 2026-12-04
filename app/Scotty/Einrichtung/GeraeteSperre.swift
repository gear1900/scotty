import Observation
import SwiftUI

/// Prüft beim Start und bei jeder Rückkehr in die App, ob Apples Sprachmodell bereit ist (`GeraeteModell.zustand`).
/// Solange es lädt, wird alle paar Sekunden neu nachgesehen.
@MainActor
@Observable
final class ModellPruefung {
    static let shared = ModellPruefung()

    private(set) var zustand: ModellZustand = GeraeteModell.zustand
    /// Was iOS wörtlich meldet (klein unten auf der Seite, F29).
    private(set) var meldung: String = GeraeteModell.meldung
    /// „Lädt“: Der Nutzer will schon loslegen. Die Seite kommt in dieser Sitzung nicht wieder.
    var weiterOhneModell = false
    @ObservationIgnored private var warten: Task<Void, Never>?

    /// Seite statt App? Sperrende Fälle immer, „lädt“ bis zum Tipp auf „Schon mal loslegen“.
    var zeigtSeite: Bool { zustand.sperrt || (zustand == .laedt && !weiterOhneModell) }

    func pruefen() {
        zustand = GeraeteModell.zustand
        meldung = GeraeteModell.meldung
        guard zustand == .laedt, warten == nil else { return }
        warten = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self else { return }
                self.zustand = GeraeteModell.zustand
                self.meldung = GeraeteModell.meldung
                if self.zustand != .laedt { self.warten = nil; return }
            }
        }
    }
}

/// Eine klare Seite statt einer halben App: iPhone ohne Apple Intelligence, Apple Intelligence aus, Modell lädt noch.
/// Wege in die Einstellungen stehen auf Englisch (Entscheid in F29: Testgeräte sind englisch eingestellt).
struct GeraeteSperreAnsicht: View {
    let zustand: ModellZustand
    /// Was iOS wörtlich meldet, z. B. „modelNotReady“; klein unten, damit man es beim Gerätetest ablesen kann.
    var meldung: String = ""
    /// Nur bei „lädt“: trotzdem in die App.
    var weiter: () -> Void = {}
    @Environment(\.openURL) private var oeffnen

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: symbol)
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text(Self.titel(zustand))
                    .font(.largeTitle.bold())
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Self.absaetze(zustand), id: \.self) { a in
                    Text(a)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if zustand == .ausgeschaltet { wegInDieEinstellungen }
                if zustand == .laedt {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Scotty sieht alle paar Sekunden nach.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                if !meldung.isEmpty {
                    Text("Meldung von iOS: \(meldung)")
                        .font(.footnote.monospaced())
                        .foregroundStyle(.tertiary)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
            .padding(.top, 32)
        }
        .safeAreaInset(edge: .bottom) { knopf }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .task {
            // Bildschirm-Rundgang: Die Seite steht, sobald sie gezeichnet ist (sonst wartet er bis zur Zeitgrenze).
            if let ziel = DemoModus.ziel(), GeraeteModell.demoZiele[ziel] != nil { DemoModus.bereitMelden(ziel) }
        }
    }

    private var symbol: String {
        switch zustand {
        case .geraetUngeeignet: "iphone.slash"
        case .ausgeschaltet: "apple.intelligence"
        default: "arrow.down.circle"
        }
    }

    static func titel(_ zustand: ModellZustand) -> String {
        switch zustand {
        case .geraetUngeeignet: "Scotty braucht ein iPhone mit Apple Intelligence"
        case .ausgeschaltet: "Apple Intelligence ist aus"
        default: "Apple Intelligence ist noch nicht bereit"
        }
    }

    static func absaetze(_ zustand: ModellZustand) -> [String] {
        switch zustand {
        case .geraetUngeeignet:
            ["Scotty erkennt Essen auf deinen Fotos mit Apples Sprachmodell, das auf dem iPhone selbst läuft. Dieses iPhone hat es nicht.",
             "Apple Intelligence gibt es auf dem iPhone 15 Pro und 15 Pro Max und auf allen iPhone ab dem iPhone 16."]
        case .ausgeschaltet:
            ["Scotty erkennt Essen auf deinen Fotos mit Apples Sprachmodell, das auf dem iPhone selbst läuft. Dein iPhone kann das, iOS meldet aber, dass Apple Intelligence aus ist. Meist liegt das an Siri: Ist Siri ganz aus, ist auch das Sprachmodell aus."]
        default:
            ["Scotty erkennt Essen auf deinen Fotos mit Apples Sprachmodell, das auf dem iPhone selbst läuft. iOS meldet gerade, dass es noch nicht bereit ist.",
             "Meist lädt das iPhone das Modell noch. Das passiert einmal und kann einige Minuten dauern, mit WLAN und am Ladekabel geht es schneller.",
             "Dauert es länger, prüfe unter Settings › Apple Intelligence & Siri, ob Siri an ist („Talk to Siri“ oder „Press Side Button for Siri“). Ist Siri ganz aus, gibt iOS das Modell nicht frei.",
             "Du kannst schon loslegen: Training, Schlaf, Körper und Essen per Text gehen jetzt schon. Fotos von jetzt wertet Scotty noch einmal aus, sobald das Modell bereit ist."]
        }
    }

    /// Schritte auf der Seite „aus“ (Wege in Settings auf Englisch, F29).
    static let schritte = [
        "Öffne Settings › Apple Intelligence & Siri.",
        "Schalte Siri ein: „Talk to Siri“ oder „Press Side Button for Siri“.",
        "Gibt es dort einen Schalter „Apple Intelligence“, schalte ihn auch ein.",
        "Komm zurück zu Scotty.",
    ]

    private var wegInDieEinstellungen: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("So geht es").font(.headline)
            ForEach(Array(Self.schritte.enumerated()), id: \.offset) { i, schritt in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(i + 1).").font(.body.monospacedDigit().weight(.semibold)).foregroundStyle(.tint)
                    Text(schritt).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            Text("Danach lädt das iPhone das Modell, das kann eine Weile dauern. Scotty merkt es von selbst.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private var knopf: some View {
        switch zustand {
        case .ausgeschaltet:
            hauptKnopf("Einstellungen öffnen") {
                if let url = URL(string: UIApplication.openSettingsURLString) { oeffnen(url) }
            }
            .accessibilityHint("Öffnet die Einstellungen. Siri findest du dort unter Apple Intelligence & Siri.")
        case .laedt:
            hauptKnopf("Schon mal loslegen", aktion: weiter)
        default:
            EmptyView()
        }
    }

    private func hauptKnopf(_ titel: String, aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            Text(titel)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 50)
        }
        .buttonStyle(.borderedProminent)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }
}

#Preview("Ungeeignet") { GeraeteSperreAnsicht(zustand: .geraetUngeeignet) }
#Preview("Aus") { GeraeteSperreAnsicht(zustand: .ausgeschaltet) }
#Preview("Lädt") { GeraeteSperreAnsicht(zustand: .laedt, meldung: "modelNotReady") }
