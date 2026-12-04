import SwiftUI

/// Ich › Über Scotty: Version, Hinweis zur Gesundheit, Quellen der Nährwerte, eingebundene Software, Kontakt.
/// Die Adressen kommen aus `Adressen` (Kern), nicht von hier.
struct UeberScottyAnsicht: View {
    static var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Scotty").font(.title2.weight(.bold))
                    Text("Fitness-Logbuch für Essen, Training und Schlaf. Ausgewertet wird auf diesem iPhone, auf Wunsch prüft Claude von Anthropic.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
                LabeledContent("Version", value: Self.version)
            }

            Section {
                Label {
                    Text("Scotty ist kein Medizinprodukt und ersetzt keine ärztliche Beratung, Diagnose oder Behandlung. Alle Werte sind Schätzungen aus Fotos, Messgeräten und Faustformeln. Wie Scotty rechnet, steht auf jeder Seite unter „So rechnet Scotty“.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "stethoscope").foregroundStyle(.secondary)
                }
            } header: {
                Text("Gesundheit")
            }

            Section {
                QuellenZeile(titel: "Open Food Facts",
                             text: "Produkte über Strichcode und Suche, live abgefragt. Daten © Open-Food-Facts-Mitwirkende, verfügbar unter der Open Database License (ODbL 1.0).",
                             links: [("openfoodfacts.org", "https://world.openfoodfacts.org"),
                                     ("ODbL 1.0", "https://opendatacommons.org/licenses/odbl/1-0/")])
                QuellenZeile(titel: "Bundeslebensmittelschlüssel 4.0",
                             text: "Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS), Version 4.0 – Deutsche Nährstoffdatenbank. Karlsruhe. DOI: 10.25826/Data20251217-134202-0. Lizenz CC BY 4.0. Scotty nutzt ausgewählte Gerichte und Backwaren, auf die eigenen Portionen umgerechnet.",
                             links: [("DOI 10.25826/Data20251217-134202-0", "https://doi.org/10.25826/Data20251217-134202-0"),
                                     ("CC BY 4.0", "https://creativecommons.org/licenses/by/4.0/deed.de")])
                QuellenZeile(titel: "USDA FoodData Central",
                             text: "U.S. Department of Agriculture, Agricultural Research Service: FoodData Central, SR Legacy (April 2018). Gemeinfrei (CC0). Grundtabelle der Nährwerte; Gerichte daraus berechnet.",
                             links: [("fdc.nal.usda.gov", "https://fdc.nal.usda.gov")])
            } header: {
                Text("Quellen der Nährwerte")
            } footer: {
                Text("Dazu kommen die Werte vom Etikett auf deinem Foto und eine kleine eigene Produktliste mit Herstellerangaben.")
            }

            Section {
                NavigationLink {
                    LizenzText(titel: "Polar BLE SDK", datei: "Lizenz-PolarBleSdk",
                               vorspann: "Copyright © 2026 Polar Electro Oy. All rights reserved.")
                } label: {
                    SoftwareZeile(name: "Polar BLE SDK 8.6.0", text: "Verbindung zum Polar Loop. Polar Electro Oy, eigene Lizenz. Keine Partnerschaft mit Polar.")
                }
                NavigationLink {
                    LizenzText(titel: "SwiftProtobuf", datei: "Lizenz-SwiftProtobuf", vorspann: nil)
                } label: {
                    SoftwareZeile(name: "SwiftProtobuf", text: "Von Polar BLE SDK genutzt. Apple Inc., Apache License 2.0.")
                }
                NavigationLink {
                    LizenzText(titel: "Zip", datei: "Lizenz-Zip", vorspann: nil)
                } label: {
                    SoftwareZeile(name: "Zip", text: "Von Polar BLE SDK genutzt. Roy Marmelstein, MIT-Lizenz; enthält minizip (zlib-Lizenz).")
                }
                NavigationLink {
                    LizenzText(titel: "Claude for Foundation Models", datei: "Lizenz-ClaudeForFoundationModels",
                               vorspann: "Copyright 2026 Anthropic PBC")
                } label: {
                    SoftwareZeile(name: "Claude for Foundation Models 0.2.3", text: "Verbindung zu Claude, wenn die Prüfung durch Claude an ist. Anthropic PBC, Apache License 2.0.")
                }
            } header: {
                Text("Eingebundene Software")
            }

            Section {
                Link(destination: Adressen.datenschutz) {
                    Label("Datenschutz", systemImage: "hand.raised")
                }
                Link(destination: Adressen.support) {
                    Label("Hilfe und Support", systemImage: "questionmark.circle")
                }
                if let mail = Adressen.supportMailURL {
                    Link(destination: mail) {
                        Label(Adressen.supportMail, systemImage: "envelope")
                    }
                }
            } header: {
                Text("Kontakt")
            } footer: {
                Text("Scotty hat kein Konto und keinen eigenen Server. Was du schreibst, siehst du in deiner Mail-App vor dem Senden.")
            }
            DemoUntenAbschnitt()
        }
        .demoAnker()
        .navigationTitle("Über Scotty")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct QuellenZeile: View {
    let titel: String
    let text: String
    let links: [(String, String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titel).font(.body.weight(.medium))
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(links, id: \.1) { titel, adresse in
                if let url = URL(string: adresse) {
                    Link(titel, destination: url).font(.subheadline)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct SoftwareZeile: View {
    let name: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.body.weight(.medium))
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}

/// Voller Lizenztext aus dem App-Bündel (`Scotty/Ressourcen/Lizenzen`).
private struct LizenzText: View {
    let titel: String
    let datei: String
    let vorspann: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let vorspann { Text(vorspann).font(.subheadline.weight(.semibold)) }
                Text(Self.laden(datei))
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .navigationTitle(titel)
        .navigationBarTitleDisplayMode(.inline)
    }

    static func laden(_ datei: String) -> String {
        guard let url = Bundle.main.url(forResource: datei, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "Lizenztext nicht gefunden." }
        return text
    }
}
