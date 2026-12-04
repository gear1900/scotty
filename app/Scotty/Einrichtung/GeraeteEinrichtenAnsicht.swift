import SwiftUI

/// Letzter Schritt der Einrichtung (nach Ziel und Körper), im selben Stil wie `StartAnsicht`:
/// Trainingstage zum Antippen, Uhrzeit, Geräte mit „Verbinden“ oder „Später“, dazu „Weiteres Gerät anfragen“.
struct GeraeteEinrichtenAnsicht: View {
    @Environment(ScottyKern.self) private var kern
    @Environment(AirPodsTrainer.self) private var airpods
    @Environment(\.dismiss) private var schliessen
    @State private var zeitOffen = false

    /// Wochentage in der Anzeige-Reihenfolge (`Calendar`: 1 = Sonntag).
    private static let tage: [(nummer: Int, kurz: String)] = Wochentage.reihenfolge.map { ($0, Wochentage.kurz($0)) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                kopf
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        titel
                        training
                        geraete
                        anfrage
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                Button("Fertig") { schliessen() }
                    .buttonStyle(AkzentKnopfStil(volleBreite: true, hoehe: 52))
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    // MARK: Kopf

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Spacer()
                Button("Später") { schliessen() }
            }
            .frame(minHeight: 44)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    private var titel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Training und Geräte")
                .font(.largeTitle.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
            Text("Damit Scotty zur richtigen Zeit erinnert und Schlaf und Schritte kennt. Alles geht auch später.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }

    // MARK: Training

    private var training: some View {
        @Bindable var e = kern.einstellungen
        return VStack(alignment: .leading, spacing: 10) {
            abschnitt("Wann trainierst du meistens?")
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    ForEach(Self.tage, id: \.nummer) { t in
                        let an = e.trainingstage.contains(t.nummer)
                        Button {
                            if an { e.trainingstage.remove(t.nummer) } else { e.trainingstage.insert(t.nummer) }
                        } label: {
                            Text(t.kurz)
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(an ? Color(.systemBackground) : Color.primary)
                                .background(Circle().fill(an ? Color.accentColor : Color(.tertiarySystemFill)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(t.kurz)
                        .accessibilityAddTraits(an ? .isSelected : [])
                    }
                }
                .padding(12)
                Divider().padding(.leading, 16)
                DatePicker("Uhrzeit", selection: Binding(
                    get: { EinstellungenAnsicht.datum(minuten: e.trainingsbeginnMinuten) },
                    set: { e.trainingsbeginnMinuten = EinstellungenAnsicht.minuten(von: $0) }),
                           displayedComponents: .hourAndMinute)
                    .environment(\.locale, Locale(identifier: "de_DE"))
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
            }
            .karte()
        }
    }

    // MARK: Geräte

    private var geraete: some View {
        VStack(alignment: .leading, spacing: 10) {
            abschnitt("Deine Geräte")
            VStack(spacing: 0) {
                geraetZeile("Apple Health", "heart.fill", .pink, IchAnsicht.gesundheitKurz(kern.gesundheit.zustand),
                            fertig: kern.gesundheit.zustand == .verbunden) { EinstellungenAnsicht(teil: .gesundheit) }
                Divider().padding(.leading, 60)
                geraetZeile("Polar Loop", "circle.dashed", .blue, EinstellungenAnsicht.bandKurz(kern.band),
                            fertig: kern.band.zustand != .nichtGekoppelt) { EinstellungenAnsicht(teil: .band) }
                Divider().padding(.leading, 60)
                // Amazfit, Garmin, Apple Watch: alles, was die Uhr nach Apple Health schreibt.
                geraetZeile("Andere Uhr über Apple Health", "applewatch", .green, uhrStand,
                            fertig: UhrAbschnitt.kommtAn(kern)) { EinstellungenAnsicht(teil: .uhr) }
                Divider().padding(.leading, 60)
                geraetZeile("Renpho-Waage", "scalemass.fill", .orange, WaageAnsicht.kurz(kern.waage),
                            fertig: false) { WaageAnsicht() }
                Divider().padding(.leading, 60)
                geraetZeile("AirPods", "airpodspro", .gray, airpods.name ?? "nicht verbunden",
                            fertig: airpods.name != nil) { EinstellungenAnsicht(teil: .airpods) }
            }
            .karte()
            Text("Unterwegs oder gerade nicht zur Hand? Später unter Ich › Geräte.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }

    /// Unter „Andere Uhr“: was zuletzt aus Health kam, sonst für welche Uhren die Zeile gedacht ist.
    private var uhrStand: String {
        UhrAbschnitt.kommtAn(kern) ? (kern.uhrStatus() ?? "") : "Amazfit, Garmin, Apple Watch"
    }

    private func geraetZeile<Ziel: View>(_ name: String, _ symbol: String, _ farbe: Color, _ stand: String,
                                         fertig: Bool, @ViewBuilder ziel: @escaping () -> Ziel) -> some View {
        NavigationLink {
            ziel()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(farbe))
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).foregroundStyle(.primary)
                    Text(stand).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(fertig ? "Verbunden" : "Verbinden")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(fertig ? Color.secondary : Color.accentColor)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var anfrage: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeraetAnfragenKnopf()
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .karte()
            Text("Dein Band, deine Uhr oder Waage fehlt? Sag Bescheid, welches Gerät du nutzt.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }

    private func abschnitt(_ text: String) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
    }
}

/// „Weiteres Gerät anfragen“: vorausgefüllte Mail. Der Nutzer sieht vor dem Senden, was rausgeht
/// (nur Gerätename, iPhone-Modell, App-Version – keine Gesundheitsdaten).
struct GeraetAnfragenKnopf: View {
    @Environment(\.openURL) private var oeffnen
    @State private var fragen = false
    @State private var name = ""

    /// Empfänger der Anfragen: die Support-Mail aus `Adressen` (dort steht auch der Platzhalter).
    static var empfaenger: String { Adressen.supportMail }

    var body: some View {
        Button {
            fragen = true
        } label: {
            Label("Weiteres Gerät anfragen", systemImage: "plus.bubble")
                .font(.body.weight(.medium))
        }
        .alert("Welches Gerät?", isPresented: $fragen) {
            TextField("z. B. Garmin Forerunner 265", text: $name)
            Button("Mail vorbereiten") {
                if let url = Self.mail(geraet: name) { oeffnen(url) }
                name = ""
            }
            Button("Abbrechen", role: .cancel) { name = "" }
        } message: {
            Text("Scotty öffnet eine Mail an den Entwickler. Du siehst sie vor dem Senden.")
        }
    }

    static func mail(geraet: String) -> URL? {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let modell = UIDevice.current.model + " · iOS " + UIDevice.current.systemVersion
        let g = geraet.trimmingCharacters(in: .whitespacesAndNewlines)
        let betreff = "Scotty: Gerät anfragen" + (g.isEmpty ? "" : " – \(g)")
        let text = """
        Gerät: \(g.isEmpty ? "(bitte eintragen)" : g)
        Wofür ich es nutze (Schlaf, Puls, Gewicht …):

        –
        App \(version), \(modell)
        """
        var k = URLComponents()
        k.scheme = "mailto"
        k.path = empfaenger
        k.queryItems = [URLQueryItem(name: "subject", value: betreff), URLQueryItem(name: "body", value: text)]
        return k.url
    }
}
