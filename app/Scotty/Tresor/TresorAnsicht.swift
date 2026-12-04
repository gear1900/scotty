import CryptoKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Ich › Daten und KI › Tresor: verschlüsselte Kopie in einem selbst gewählten Ordner.
///
/// Die Ansicht hält keinen eigenen Zustand außer der Anzeige; alles kommt über Parameter und Closures, damit die
/// Hauptsitzung sie an `Einstellungen`, `Betriebsart` und `TresorSpiegel` anbindet.
public struct TresorAnsicht: View {
    /// Tresor an (Betriebsart `.tresor`)?
    @Binding var aktiv: Bool
    /// Ausdrückliche Zustimmung gegeben (Regel 5.1.2)? Wird beim ersten Einschalten gesetzt.
    @Binding var zugestimmt: Bool
    /// „Änderungen von außen immer übernehmen“.
    @Binding var immerUebernehmen: Bool
    let ordnerName: String?
    let zuletztGespiegelt: Date?
    let fehler: [String]
    /// Liefert den Wiederherstellungscode (erzeugt den Schlüssel bei Bedarf).
    let code: @MainActor () throws -> String
    /// Gewählter Ordner aus `.fileImporter` (Bookmark erzeugen und merken).
    let ordnerGewaehlt: @MainActor (URL) throws -> Void
    let neuerSchluessel: @MainActor () async throws -> Void
    let spiegelnJetzt: @MainActor () async -> Void
    /// „Aus einem Tresor wiederherstellen“ (entschlüsseln und für den nächsten Start bereitlegen).
    let wiederherstellen: @MainActor (URL, SymmetricKey, @escaping @Sendable (Int, Int) -> Void) async throws
        -> TresorWiederherstellung.Bericht
    /// Gewählten Tresor nach dem Wiederherstellen als eigenen weiterführen.
    let weiterfuehren: @MainActor (URL, SymmetricKey) throws -> Void
    /// Ergebnis der letzten Wiederherstellung.
    let letzteWiederherstellung: String?

    @State private var zustimmungFragen = false
    @State private var ordnerWaehlen = false
    @State private var codeSichtbar: String?
    @State private var kiFragen = false
    @State private var neuFragen = false
    @State private var arbeitet = false
    @State private var meldung: String?
    @State private var wiederherstellenOffen = false

    public init(aktiv: Binding<Bool>, zugestimmt: Binding<Bool>, immerUebernehmen: Binding<Bool>,
                ordnerName: String?, zuletztGespiegelt: Date?, fehler: [String] = [],
                code: @escaping @MainActor () throws -> String = { try TresorSchluessel.wiederherstellungscodeBereitstellen() },
                ordnerGewaehlt: @escaping @MainActor (URL) throws -> Void = { try TresorSpiegel.ordnerMerken($0) },
                neuerSchluessel: @escaping @MainActor () async throws -> Void,
                spiegelnJetzt: @escaping @MainActor () async -> Void,
                wiederherstellen: @escaping @MainActor (URL, SymmetricKey, @escaping @Sendable (Int, Int) -> Void) async throws
                    -> TresorWiederherstellung.Bericht = { _, _, _ in TresorWiederherstellung.Bericht() },
                weiterfuehren: @escaping @MainActor (URL, SymmetricKey) throws -> Void = { _, _ in },
                letzteWiederherstellung: String? = nil) {
        _aktiv = aktiv
        _zugestimmt = zugestimmt
        _immerUebernehmen = immerUebernehmen
        self.ordnerName = ordnerName
        self.zuletztGespiegelt = zuletztGespiegelt
        self.fehler = fehler
        self.code = code
        self.ordnerGewaehlt = ordnerGewaehlt
        self.neuerSchluessel = neuerSchluessel
        self.spiegelnJetzt = spiegelnJetzt
        self.wiederherstellen = wiederherstellen
        self.weiterfuehren = weiterfuehren
        self.letzteWiederherstellung = letzteWiederherstellung
    }

    public var body: some View {
        Form {
            erklaerung
            Section {
                Toggle("Tresor verwenden", isOn: einschalten)
            } footer: {
                Text("Du kannst den Tresor jederzeit ausschalten. Deine Daten auf dem iPhone bleiben dabei erhalten.")
            }
            if aktiv {
                ordnerAbschnitt
                codeAbschnitt
                kiAbschnitt
                Section {
                    Toggle("Änderungen von außen immer übernehmen", isOn: $immerUebernehmen)
                } footer: {
                    Text("Aus: Scotty zeigt Rückmeldungen deiner KI als Vorschlag. An: Scotty übernimmt sie still. Feste Sicherheitsregeln gelten immer.")
                }
                standAbschnitt
                neuAbschnitt
            }
            wiederherstellenAbschnitt
        }
        .sheet(isPresented: $wiederherstellenOffen) {
            TresorWiederherstellenAnsicht(eigenerTresorAktiv: aktiv, vorbereiten: wiederherstellen,
                                          weiterfuehren: weiterfuehren)
        }
        .navigationTitle("Tresor")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $ordnerWaehlen, allowedContentTypes: [.folder]) { ergebnis in
            switch ergebnis {
            case .success(let url):
                do {
                    try ordnerGewaehlt(url)
                    jetztSpiegeln()
                } catch {
                    meldung = "Der Ordner lässt sich nicht merken: \(error.localizedDescription)"
                }
            case .failure(let error):
                meldung = error.localizedDescription
            }
        }
        .alert("Tresor einschalten?", isPresented: $zustimmungFragen) {
            Button("Zustimmen und einschalten") {
                zugestimmt = true
                aktiv = true
                if ordnerName == nil { ordnerWaehlen = true }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Scotty legt eine verschlüsselte Kopie deiner Daten (Einträge, Fotos, Gesundheits- und Laborwerte) in einem Ordner ab, den du gleich auswählst, zum Beispiel in iCloud Drive. Der Schlüssel bleibt in deinem Schlüsselbund. Wer den Ordner sieht, auch Apple, sieht nur Datensalat.")
        }
        .confirmationDialog("Code für eine eigene KI kopieren?", isPresented: $kiFragen, titleVisibility: .visible) {
            Button("Code kopieren") { kopieren() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Mit dem Code lassen sich alle Tresor-Daten lesen. Gibst du ihn einer KI (zum Beispiel Claude, ChatGPT oder einem Modell auf deinem eigenen Computer, über scotty-tresor), liest sie deine Daten im Klartext, und sie gehen an deren Anbieter.")
        }
        .confirmationDialog("Neuen Schlüssel erzeugen?", isPresented: $neuFragen, titleVisibility: .visible) {
            Button("Neuen Schlüssel erzeugen", role: .destructive) { schluesselErneuern() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Scotty verschlüsselt den Tresor neu. Der alte Code und jeder damit eingerichtete Zugang funktionieren danach nicht mehr. Schreib dir den neuen Code auf.")
        }
        .alert("Tresor", isPresented: Binding(get: { meldung != nil }, set: { if !$0 { meldung = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(meldung ?? "")
        }
    }

    // MARK: Abschnitte

    private var erklaerung: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label("Deine Daten, dein Schlüssel", systemImage: "lock.shield")
                    .font(.headline)
                Text("Der Tresor ist eine verschlüsselte Kopie deiner Daten aus Scotty in einem Ordner deiner Wahl. Er dient als Sicherung, bringt deine Daten aufs nächste iPhone und lässt auf Wunsch eine eigene KI mitlesen.")
                Text("Den Schlüssel hast nur du: im Schlüsselbund deiner Geräte und als Code zum Aufschreiben. Apple und alle anderen sehen im Ordner nur Datensalat.")
                Text("Wer den Code bekommt, kann alles lesen. Gibst du ihn einer KI, liest sie deine Daten im Klartext.")
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .padding(.vertical, 4)
        }
    }

    private var ordnerAbschnitt: some View {
        Section {
            LabeledContent("Ordner", value: ordnerName ?? "Noch nicht gewählt")
            Button(ordnerName == nil ? "Ordner wählen" : "Anderen Ordner wählen") { ordnerWaehlen = true }
        } header: {
            Text("Ablage")
        } footer: {
            Text("Zum Beispiel ein Ordner in iCloud Drive oder bei einem anderen Speicherdienst. In der Auswahl kannst du einen neuen Ordner anlegen.")
        }
    }

    private var codeAbschnitt: some View {
        Section {
            if let codeSichtbar {
                Text(codeSichtbar)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .privacySensitive()
                    .accessibilityLabel("Wiederherstellungscode")
                    .accessibilityValue(codeSichtbar)
                Button("Code kopieren", systemImage: "doc.on.doc") { kopieren() }
                Button("Code ausblenden", systemImage: "eye.slash") { self.codeSichtbar = nil }
            } else {
                Button("Code anzeigen", systemImage: "eye") { codeHolen() }
            }
        } header: {
            Text("Wiederherstellungscode")
        } footer: {
            Text("Schreib den Code auf Papier und bewahre ihn sicher auf. Ist der Schlüsselbund weg und der Code verloren, kann niemand den Tresor mehr öffnen, auch wir nicht.")
        }
    }

    private var kiAbschnitt: some View {
        Section {
            Button("Code für eine eigene KI kopieren", systemImage: "key") { kiFragen = true }
        } header: {
            Text("Zugang für eine eigene KI")
        } footer: {
            Text("Auf dem Computer, auf dem deine KI arbeitet, im Terminal „scotty-tresor einrichten“ ausführen und den Code einfügen, wenn danach gefragt wird. Der Code bleibt dort im Schlüsselbund. Gib ihn nie in einen Chat ein. Die Zwischenablage leert sich nach zwei Minuten.")
        }
    }

    private var standAbschnitt: some View {
        Section {
            LabeledContent("Zuletzt gespiegelt") {
                if let zuletztGespiegelt {
                    Text(zuletztGespiegelt, format: .relative(presentation: .named))
                } else {
                    Text("noch nie")
                }
            }
            Button {
                jetztSpiegeln()
            } label: {
                HStack {
                    Text("Jetzt spiegeln")
                    if arbeitet { Spacer(); ProgressView() }
                }
            }
            .disabled(arbeitet || ordnerName == nil)
            ForEach(fehler.prefix(5), id: \.self) { f in
                Label(f, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Stand")
        }
    }

    private var wiederherstellenAbschnitt: some View {
        Section {
            Button("Aus einem Tresor wiederherstellen", systemImage: "arrow.down.doc") { wiederherstellenOffen = true }
                .disabled(arbeitet)
        } header: {
            Text("Wiederherstellen")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Holt Einträge, Fotos, Auswertungen und Einstellungen aus einem Tresor-Ordner, etwa auf einem neuen iPhone. Was schon da ist, bleibt.")
                if let letzteWiederherstellung {
                    Text("Zuletzt: \(letzteWiederherstellung)")
                }
            }
        }
    }

    private var neuAbschnitt: some View {
        Section {
            Button("Neuen Schlüssel erzeugen", role: .destructive) { neuFragen = true }
                .disabled(arbeitet || ordnerName == nil)
        } footer: {
            Text("Entzieht allen den Zugang, die den alten Code haben, zum Beispiel deiner KI.")
        }
    }

    // MARK: Aktionen

    /// Erstes Einschalten nur mit ausdrücklicher Zustimmung.
    private var einschalten: Binding<Bool> {
        Binding(get: { aktiv }, set: { neu in
            if neu, !zugestimmt { zustimmungFragen = true } else { aktiv = neu }
        })
    }

    private func codeHolen() {
        do { codeSichtbar = try code() } catch { meldung = "Kein Schlüssel verfügbar: \(error.localizedDescription)" }
    }

    private func kopieren() {
        do {
            let c = try codeSichtbar ?? code()
            UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: c]],
                                          options: [.expirationDate: Zeitgeber.jetzt.addingTimeInterval(120)])
            meldung = "Code kopiert. Die Zwischenablage leert sich nach zwei Minuten."
        } catch {
            meldung = "Kein Schlüssel verfügbar: \(error.localizedDescription)"
        }
    }

    private func jetztSpiegeln() {
        guard !arbeitet else { return }
        arbeitet = true
        Task {
            await spiegelnJetzt()
            arbeitet = false
        }
    }

    private func schluesselErneuern() {
        arbeitet = true
        Task {
            do {
                try await neuerSchluessel()
                codeSichtbar = try? code()
                meldung = "Neuer Schlüssel erzeugt. Schreib dir den neuen Code auf und richte den Zugang deiner KI neu ein."
            } catch {
                meldung = "Neuer Schlüssel fehlgeschlagen: \(error.localizedDescription)"
            }
            arbeitet = false
        }
    }
}

#Preview {
    @Previewable @State var aktiv = true
    @Previewable @State var zugestimmt = true
    @Previewable @State var immer = false
    NavigationStack {
        TresorAnsicht(aktiv: $aktiv, zugestimmt: $zugestimmt, immerUebernehmen: $immer,
                      ordnerName: "Scotty", zuletztGespiegelt: Zeitgeber.jetzt.addingTimeInterval(-300),
                      code: { TresorCode.code(TresorFormat.neuerSchluessel()) },
                      ordnerGewaehlt: { _ in }, neuerSchluessel: {}, spiegelnJetzt: {})
    }
}
