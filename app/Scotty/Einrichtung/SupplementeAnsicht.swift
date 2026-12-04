import SwiftUI

/// „Nimmst du Nahrungsergänzungsmittel, an die ich dich erinnern soll?“
/// Schritt der Einrichtung (zwischen Ziel und Geräten, bildschirmfüllend) und Seite unter „Ich“.
/// Vorschläge zum Antippen, eigenes per Textfeld; je gewähltem Supplement Uhrzeit und Menge.
struct SupplementeAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(\.dismiss) private var schliessen
    /// `true`: Schritt der Einrichtung mit „Weiter“ und „Später“. `false`: Seite in „Ich“, speichert sofort.
    var einrichtung = false

    @State private var liste: [ErinnerungsSupplement] = []
    @State private var stuendlich = true
    @State private var eigenes = ""
    @State private var geladen = false
    @FocusState private var tippt: Bool

    var body: some View {
        Group {
            if einrichtung {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Spacer()
                        Button("Später") { schliessen() }
                    }
                    .frame(minHeight: 44)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
                    inhalt
                    Button(liste.isEmpty ? "Ich nehme keine" : "Weiter") {
                        kern.setzeSupplements(liste)
                        schliessen()
                    }
                    .buttonStyle(AkzentKnopfStil(volleBreite: true, hoehe: 52))
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
                }
            } else {
                inhalt
                    .navigationTitle("Supplements")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .onAppear {
            guard !geladen else { return }
            geladen = true
            liste = kern.erinnerungsSupplements
            stuendlich = liste.first?.stuendlich ?? true
        }
    }

    private var inhalt: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(einrichtung ? "Nimmst du Nahrungsergänzungsmittel?" : "Woran soll ich dich erinnern?")
                        .font(einrichtung ? .largeTitle.weight(.bold) : .title2.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Tippe an, woran ich dich erinnern soll. Ich melde mich, bis du es abgehakt oder fotografiert hast.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 8)

                if !einrichtung, !kern.erinnerungsSupplements.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SupplementPauseZeile()
                            .background(Color(.secondarySystemGroupedBackground),
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        Text(SupplementPauseZeile.hinweis)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 14)
                    }
                }

                block("Häufig genommen") {
                    ForEach(Array(SupplementKatalog.vorschlaege.enumerated()), id: \.element.id) { i, v in
                        if i > 0 { Divider().padding(.leading, 52) }
                        zeile(name: v.name, wofuer: v.wofuer)
                    }
                }

                block("Etwas anderes") {
                    ForEach(eigene, id: \.name) { s in
                        zeile(name: s.name, wofuer: nil)
                        Divider().padding(.leading, 52)
                    }
                    HStack(spacing: 12) {
                        Image(systemName: "plus.circle").font(.title3).foregroundStyle(.tint).frame(width: 28)
                        TextField("Name, zum Beispiel Curcuma", text: $eigenes)
                            .focused($tippt)
                            .submitLabel(.done)
                            .onSubmit(eigenesDazu)
                        if !eigenes.trimmingCharacters(in: .whitespaces).isEmpty {
                            Button("Hinzufügen", action: eigenesDazu).font(.subheadline.weight(.semibold))
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 52)
                }

                if !liste.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Stündlich nachfragen", isOn: $stuendlich)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 52)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        Text(stuendlich
                             ? "Ab der eingestellten Uhrzeit jede Stunde, bis es eingetragen ist. Nachts von 21 bis 7 Uhr ist Ruhe."
                             : "Einmal am Tag zur eingestellten Uhrzeit.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 14)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: stuendlich) { _, neu in
            for i in liste.indices { liste[i].stuendlich = neu }
        }
        .onChange(of: liste) { _, neu in
            // In „Ich“ gilt jede Änderung sofort; in der Einrichtung erst mit „Weiter“.
            if !einrichtung, geladen, neu != kern.erinnerungsSupplements || kern.einstellungen.supplements == nil {
                kern.setzeSupplements(neu)
            }
        }
    }

    /// Gewählte Supplements, die nicht in der Vorschlagsliste stehen.
    private var eigene: [ErinnerungsSupplement] {
        liste.filter { SupplementKatalog.vorschlag($0.name) == nil }
    }

    private func index(_ name: String) -> Int? {
        let n = Textform.suche(name)
        return liste.firstIndex { Textform.suche($0.name) == n }
    }

    private func block<Inhalt: View>(_ titel: String, @ViewBuilder _ inhalt: () -> Inhalt) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(titel).font(.headline)
            VStack(alignment: .leading, spacing: 0) { inhalt() }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    /// Eine Zeile zum An- und Abwählen; gewählt klappt sie Uhrzeit und Menge auf.
    @ViewBuilder
    private func zeile(name: String, wofuer: String?) -> some View {
        let i = index(name)
        Button {
            if let i { liste.remove(at: i) } else { liste.append(SupplementKatalog.neu(name, stuendlich: stuendlich)) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: i != nil ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(i != nil ? Color.accentColor : Color(.tertiaryLabel))
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.body).foregroundStyle(.primary)
                    if let wofuer {
                        Text(wofuer).font(.footnote).foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(i != nil ? .isSelected : [])
        if let i {
            HStack(spacing: 12) {
                Picker("Erinnern ab", selection: $liste[i].ab) {
                    ForEach(SupplementKatalog.stunden, id: \.self) { h in Text("ab \(h) Uhr").tag(h) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                Spacer(minLength: 0)
                TextField("Menge, z. B. 5 g", text: $liste[i].dosis)
                    .multilineTextAlignment(.trailing)
                    .submitLabel(.done)
                    .frame(maxWidth: 170)
            }
            .padding(.leading, 44)
            .padding(.trailing, 14)
            .frame(minHeight: 44)
        }
    }

    private func eigenesDazu() {
        let name = eigenes.trimmingCharacters(in: .whitespacesAndNewlines)
        eigenes = ""
        guard !name.isEmpty, index(name) == nil else { return }
        liste.append(SupplementKatalog.neu(name, stuendlich: stuendlich))
    }
}
