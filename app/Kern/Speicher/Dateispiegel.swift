import Foundation

/// Spiegelt, was außerhalb der Einträge liegt, als Datei in den Ablageort (für den Tresor und eine eigene KI): Profil
/// mit den geltenden Tageswerten, Wecker, Laborwerte, Waage, Statusbilder und Befinden. Nur in der echten App, im Demo
/// nie. Profil und Wecker schreiben nur bei geändertem Inhalt und der Reihe nach, damit nie ein älterer Stand zuletzt
/// landet. Die Oberfläche erreicht ihn über `kern.spiegel`.
@MainActor
public final class Dateispiegel {
    /// `false` im Demo-Modus: dann wird nichts gespiegelt.
    let aktiv: Bool
    let ort: Ablageort
    let einstellungen: Einstellungen
    let waage: Waage
    let labor: LaborSpeicher
    let statusbilder: StatusbildSpeicher
    let wecker: WeckerSpeicher
    let band: Band
    let befinden: Befinden
    /// Die geltenden Tageswerte für `Profil/profil.json` (setzt `ScottyKern`, siehe `ScottyKern.tagesZiele`).
    var zieleQuelle: (() -> TagesZiele?)?
    private var profilSchreiben: Task<Void, Never>?
    private var weckerSchreiben: Task<Void, Never>?

    init(aktiv: Bool, ort: Ablageort, einstellungen: Einstellungen, waage: Waage, labor: LaborSpeicher,
         statusbilder: StatusbildSpeicher, wecker: WeckerSpeicher, band: Band, befinden: Befinden) {
        self.aktiv = aktiv
        self.ort = ort
        self.einstellungen = einstellungen
        self.waage = waage
        self.labor = labor
        self.statusbilder = statusbilder
        self.wecker = wecker
        self.band = band
        self.befinden = befinden
    }

    /// `Waage/messungen.json` in den Ablageort spiegeln (Vertrag 1.27) – nur in der echten App.
    public func waageSpiegeln() {
        guard aktiv else { return }
        let paare = [(waage.messungenDatei, ort.waageOrdner.appendingPathComponent("messungen.json"))]
        Task.detached(priority: .utility) {
            for (quelle, ziel) in paare {
                guard let daten = try? Data(contentsOf: quelle) else { continue }
                if let dort = try? Data(contentsOf: ziel), dort == daten { continue }
                try? Dateien.schreibeAtomar(daten, nach: ziel)
            }
        }
    }

    // MARK: Statusbilder

    /// Statusbilder in den Ablageort spiegeln (`Statusbilder/`, Vertrag 1.25) – nur in der echten App.
    public func statusbilderSpiegeln() {
        guard aktiv else { return }
        statusbilder.spiegeln(nach: ort.statusbilderOrdner)
    }

    // MARK: Laborwerte

    /// `Labor/labor.json` in den Ablageort spiegeln (Vertrag 1.26) – nur in der echten App.
    public func laborSpiegeln() {
        guard aktiv else { return }
        let quelle = labor.datei
        let ziel = ort.laborDatei
        Task.detached(priority: .utility) {
            guard let daten = try? Data(contentsOf: quelle) else { return }
            if let dort = try? Data(contentsOf: ziel), dort == daten { return }
            try? Dateien.schreibeAtomar(daten, nach: ziel)
        }
    }

    // MARK: Wecker

    /// Frische Nächte des Bandes ins Aufwach-Protokoll übernehmen und `wecker.json` nachziehen.
    public func weckerNachtragen() {
        wecker.nachtragen(band: band.tage, kalender: band.kalender)
        weckerAblegen()
    }

    /// `Gesundheit/wecker.json` schreiben (nur in der echten App, nur bei geändertem Inhalt, der Reihe nach).
    public func weckerAblegen() {
        guard aktiv, !(wecker.wecker.isEmpty && wecker.naechte.isEmpty) else { return }
        let e = JSONFormat.kodierer(.datei)
        let ziel = ort.weckerDatei
        guard let inhalt = try? e.encode(wecker.datei(jetzt: Date(timeIntervalSince1970: 0))) else { return }
        let signatur = ziel.path + "\n" + String(decoding: inhalt, as: UTF8.self)
        guard signatur != einstellungen.speicher.string(forKey: "weckerDateiSignatur") else { return }
        einstellungen.speicher.set(signatur, forKey: "weckerDateiSignatur")
        guard let daten = try? e.encode(wecker.datei()) else { return }
        let vorher = weckerSchreiben
        weckerSchreiben = Task.detached(priority: .utility) {
            await vorher?.value
            try? Dateien.schreibeAtomar(daten, nach: ziel)
        }
    }

    /// `Profil/profil.json` schreiben (nur in der echten App und nur, wenn schon etwas eingestellt wurde).
    public func profilAblegen() {
        let profil = einstellungen.profil
        guard aktiv, profil.hatZiel || profil.eingerichtet != nil, let z = zieleQuelle?() else { return }
        var datei = ProfilDatei(vertrag: 1, geaendert: Date(timeIntervalSince1970: 0), profil: profil, ziele: z.alsZiele,
                                kcalArt: z.kcalArt.rawValue, herkunft: z.herkunft.rawValue, verbrauchKcal: z.verbrauchKcal,
                                verbrauchGemessen: z.verbrauchGemessen, trainingstage: einstellungen.trainingstage.sorted())
        datei.tagEndet = einstellungen.tagEndetMitSchlaf ? "einschlafen" : "mitternacht"
        let e = JSONFormat.kodierer(.datei)
        // Nur schreiben, wenn sich am Inhalt etwas geändert hat (sonst spiegelt der Tresor bei jedem Öffnen neu).
        let ziel = ort.profilDatei
        guard let inhalt = try? e.encode(datei) else { return }
        let signatur = ziel.path + "\n" + String(decoding: inhalt, as: UTF8.self)
        guard signatur != einstellungen.speicher.string(forKey: "profilSignatur") else { return }
        einstellungen.speicher.set(signatur, forKey: "profilSignatur")
        datei.geaendert = Zeitgeber.jetzt
        guard let daten = try? e.encode(datei) else { return }
        // Der Reihe nach schreiben, damit nie ein älterer Stand zuletzt landet.
        let vorher = profilSchreiben
        profilSchreiben = Task.detached(priority: .utility) {
            await vorher?.value
            try? Dateien.schreibeAtomar(daten, nach: ziel)
        }
    }

    /// `befinden.json` nur in der echten App (im Demo gäbe es Beispielpunkte, die niemand auswerten soll).
    func befindenAblegen() {
        guard aktiv else { return }
        befinden.ort = ort
        Task { await befinden.schreiben() }
    }
}
