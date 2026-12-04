import CryptoKit
import SwiftUI
import UIKit

/// „Aus einem Tresor wiederherstellen“: Ordner wählen, Code eingeben (entfällt, wenn der Schlüssel schon im
/// Schlüsselbund liegt), prüfen, entschlüsseln. Übernommen wird beim nächsten Start (`TresorWiederherstellung`).
struct TresorWiederherstellenAnsicht: View {
    /// Läuft gerade ein eigener Tresor? Dann wird der gewählte nicht weitergeführt.
    let eigenerTresorAktiv: Bool
    let vorbereiten: @MainActor (URL, SymmetricKey, @escaping @Sendable (Int, Int) -> Void) async throws
        -> TresorWiederherstellung.Bericht
    /// Gewählten Tresor als eigenen weiterführen (Schlüssel und Ordner merken, Tresor einschalten).
    let weiterfuehren: @MainActor (URL, SymmetricKey) throws -> Void

    @Environment(\.dismiss) private var schliessen
    @State private var ordnerWaehlen = false
    @State private var ordner: URL?
    @State private var code = ""
    @State private var schluessel: SymmetricKey?
    @State private var vorschau: TresorWiederherstellung.Vorschau?
    @State private var ausSchluesselbund = false
    @State private var weiter = false
    @State private var arbeitet = false
    @State private var fortschritt: (Int, Int)?
    @State private var bericht: TresorWiederherstellung.Bericht?
    @State private var fehler: String?

    var body: some View {
        NavigationStack {
            Form {
                if let bericht {
                    fertig(bericht)
                } else {
                    ordnerAbschnitt
                    if ordner != nil, vorschau == nil { codeAbschnitt }
                    if let vorschau { startAbschnitt(vorschau) }
                }
                if let fehler {
                    Section {
                        Label(fehler, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle("Wiederherstellen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(bericht == nil ? "Abbrechen" : "Fertig") { schliessen() }
                        .disabled(arbeitet)
                }
            }
            .fileImporter(isPresented: $ordnerWaehlen, allowedContentTypes: [.folder]) { ergebnis in
                switch ergebnis {
                case .success(let url): ordnerGewaehlt(url)
                case .failure(let error): fehler = error.localizedDescription
                }
            }
            .interactiveDismissDisabled(arbeitet)
        }
    }

    // MARK: Abschnitte

    private var ordnerAbschnitt: some View {
        Section {
            if let ordner {
                LabeledContent("Ordner", value: ordner.lastPathComponent)
            }
            Button(ordner == nil ? "Tresor-Ordner wählen" : "Anderen Ordner wählen") { ordnerWaehlen = true }
                .disabled(arbeitet)
        } footer: {
            Text("Der Ordner, in dem tresor.json liegt, zum Beispiel iCloud Drive › Scotty. Auch der Export einer anderen App im selben Format geht.")
        }
    }

    private var codeAbschnitt: some View {
        Section {
            TextField("Wiederherstellungscode", text: $code, axis: .vertical)
                .font(.system(.body, design: .monospaced))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .privacySensitive()
            Button("Code einfügen", systemImage: "doc.on.clipboard") {
                if let s = UIPasteboard.general.string { code = s }
            }
            Button("Prüfen") { codePruefen() }
                .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } header: {
            Text("Code")
        } footer: {
            Text("Der Code, den du beim Einrichten des Tresors aufgeschrieben hast (54 Zeichen).")
        }
    }

    private func startAbschnitt(_ v: TresorWiederherstellung.Vorschau) -> some View {
        Section {
            LabeledContent("Dateien", value: "\(v.dateien)")
            LabeledContent("Zuletzt geschrieben") {
                Text(v.geschrieben, format: .dateTime.day().month().year().hour().minute())
            }
            if ausSchluesselbund {
                Label("Schlüssel aus deinem Schlüsselbund", systemImage: "key")
                    .foregroundStyle(.secondary)
            }
            if !eigenerTresorAktiv {
                Toggle("Diesen Tresor danach weiterführen", isOn: $weiter)
            }
            Button {
                starten()
            } label: {
                HStack {
                    Text("Wiederherstellen")
                    if arbeitet {
                        Spacer()
                        if let f = fortschritt { Text("\(f.0) von \(f.1)").monospacedDigit().foregroundStyle(.secondary) }
                        ProgressView()
                    }
                }
            }
            .disabled(arbeitet)
        } footer: {
            Text("Scotty ergänzt nur: Was es auf diesem iPhone schon gibt, bleibt, auch Einstellungen. Neue Einträge, Fotos, Auswertungen und fehlende Einstellungen kommen dazu.")
        }
    }

    private func fertig(_ b: TresorWiederherstellung.Bericht) -> some View {
        Section {
            Label("\(b.entschluesselt) Dateien bereit", systemImage: "checkmark.circle")
            Text("Schließe Scotty jetzt ganz (im App-Umschalter nach oben wischen) und öffne es wieder. Erst beim nächsten Start übernimmt Scotty die Daten, damit nichts gegen die laufende App arbeitet.")
            if !b.fehler.isEmpty {
                Text("\(b.fehler.count) Dateien ließen sich nicht lesen: " + b.fehler.prefix(3).joined(separator: "; "))
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
    }

    // MARK: Aktionen

    private func mitZugriff<T>(_ url: URL, _ arbeit: () throws -> T) rethrows -> T {
        let zugriff = url.startAccessingSecurityScopedResource()
        defer { if zugriff { url.stopAccessingSecurityScopedResource() } }
        return try arbeit()
    }

    private func ordnerGewaehlt(_ url: URL) {
        fehler = nil
        vorschau = nil
        schluessel = nil
        ausSchluesselbund = false
        ordner = url
        do {
            _ = try mitZugriff(url) { try TresorWiederherstellung.info(url) }
        } catch {
            fehler = error.localizedDescription
            return
        }
        // Liegt der passende Schlüssel schon im (iCloud-)Schlüsselbund, braucht es keinen Code.
        if let k = try? TresorSchluessel.laden(),
           let v = try? mitZugriff(url, { try TresorWiederherstellung.pruefen(ordner: url, schluessel: k) }) {
            schluessel = k
            vorschau = v
            ausSchluesselbund = true
        }
        weiter = !eigenerTresorAktiv
    }

    private func codePruefen() {
        guard let ordner else { return }
        fehler = nil
        do {
            let k = try TresorSchluessel.ausCode(code)
            vorschau = try mitZugriff(ordner) { try TresorWiederherstellung.pruefen(ordner: ordner, schluessel: k) }
            schluessel = k
            code = ""
        } catch {
            fehler = error.localizedDescription
        }
    }

    private func starten() {
        guard let ordner, let schluessel else { return }
        arbeitet = true
        fehler = nil
        Task {
            do {
                let b = try await vorbereiten(ordner, schluessel) { i, n in
                    Task { @MainActor in fortschritt = (i, n) }
                }
                if weiter, !eigenerTresorAktiv {
                    do { try weiterfuehren(ordner, schluessel) } catch {
                        fehler = "Wiederhergestellt, aber der Tresor lässt sich nicht weiterführen: \(error.localizedDescription)"
                    }
                }
                bericht = b
            } catch {
                fehler = error.localizedDescription
            }
            arbeitet = false
        }
    }
}
