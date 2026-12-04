<h1 align="center">Scotty</h1>

<p align="center"><b>Beam up your life.</b></p>

<p align="center">
  <img alt="iOS 27 oder neuer, iPhone" src="https://img.shields.io/badge/iOS-27%2B%20iPhone-111111?logo=apple&logoColor=white">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white">
  <img alt="Daten bleiben auf dem iPhone" src="https://img.shields.io/badge/Daten-bleiben%20auf%20dem%20iPhone-2E7D32">
  <img alt="Oberfläche Deutsch" src="https://img.shields.io/badge/Sprache-Deutsch-6B7280">
  <img alt="Lizenz MIT" src="https://img.shields.io/badge/Lizenz-MIT-3B82F6">
  <img alt="Noch nicht im App Store" src="https://img.shields.io/badge/App%20Store-noch%20nicht-E3A008">
</p>

<p align="center">
  <a href="#was-scotty-ist">Was Scotty ist</a>
  &nbsp;·&nbsp; <a href="#was-auf-dem-iphone-bleibt">Was auf dem iPhone bleibt</a>
  &nbsp;·&nbsp; <a href="#bauen-und-testen">Bauen und testen</a>
  &nbsp;·&nbsp; <a href="#claude-einrichten-eigene-kennung">Claude einrichten</a>
  &nbsp;·&nbsp; <a href="#grenzen-ehrlich">Grenzen</a>
  &nbsp;·&nbsp; <a href="#lizenz">Lizenz</a>
</p>

<br>

<p align="center">
  <b>Ein Fitness-Logbuch fürs iPhone: Essen, Training und Schlaf an einem Ort, ausgewertet auf dem Gerät.</b><br>
  Fotografieren statt tippen. Kein Konto, kein eigener Server, keine Werbung.
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/bilder/heute-dunkel.png">
    <img alt="Heute: Kalorien, Eiweiß, Trinken und Bewegung des Tages" src="docs/bilder/heute.png" width="200">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/bilder/essen-dunkel.png">
    <img alt="Essen: Mahlzeiten des Tages mit Nährwerten" src="docs/bilder/essen.png" width="200">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/bilder/training-dunkel.png">
    <img alt="Training: Plan für heute mit Übungen und Werten" src="docs/bilder/training.png" width="200">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/bilder/koerper-dunkel.png">
    <img alt="Körper: Schlaf, Energie, Puls und Muskelbild" src="docs/bilder/koerper.png" width="200">
  </picture>
</p>

<p align="center"><sub>Bildschirme aus dem Demo-Modus mit erfundenen Beispieldaten. Die Seite folgt deinem Farbschema:
hell oder dunkel, wie die App.</sub></p>

> [!NOTE]
> **English:** Scotty is an iPhone fitness log for food, training, sleep and body. You take photos instead of typing;
> Apple's on-device language model works out what is on them, and nutrition values come from built-in tables (USDA,
> German BLS) and Open Food Facts. Optionally, Claude (Anthropic) double-checks every food photo and plans training;
> that needs your own App Attest client ID (see „Claude einrichten“). No account, no own server, no ads. The app is
> German only for now, and not yet in the App Store. Code under the MIT License; the name “Scotty”, the app icon and
> the nutrition data are not covered by it (see „Lizenz“). Requires Xcode 27, iOS 27 and an iPhone with Apple
> Intelligence for food recognition; tests run in the simulator without any account.

> [!IMPORTANT]
> **Noch nicht im App Store.** Dieses Repo ist der öffentliche Stand von Scotty. Entwickelt wird in einem privaten
> Arbeits-Repo; daraus entsteht dieser Stand ohne die Bau-Notizen und ohne die Geschichte davor.

## Was Scotty ist

| Bereich | Was die App tut |
|---|---|
| **Essen** | Foto von Mahlzeit, Getränk oder Packung, auf Wunsch mit Notiz. Das iPhone erkennt, was es ist (Apples Sprachmodell auf dem Gerät, Texterkennung, Strichcode), und schlägt die Werte in eigenen Tabellen nach. Kalorien, Eiweiß, Kohlenhydrate, Fett, Wasser und Koffein gegen das Tagesziel. **Optional prüft Claude** jedes Essensfoto; mehrere Fotos einer Mahlzeit zählt es nur einmal. |
| **Training** | Foto vom Gerät im Studio: Die App schlägt die Übung vor und belegt die Sätze mit den Werten vom letzten Mal. Supersätze, Ausdauergeräte mit Dauer, Trainingstagebuch, Muskelbild mit Erholung. Trainingsplan mit Tagesvorschlag (mit Claude oder nach festen Regeln). Apple-Watch-App fürs Training. |
| **Schlaf und Puls** | Polar Loop direkt per Bluetooth (Polar BLE SDK, ohne Polar-App): Schlaf, Puls jetzt, Tageskurve, Herzfrequenzvariabilität, Hauttemperatur, Schlafschuld. Ohne Band liest die App Bewegung und Schlaf aus Apple Health. |
| **Körper** | Waage Renpho MorphoScan direkt per Bluetooth: Gewicht und Körperwerte; Verlauf von Gewicht, Muskeln und Fett. Apple Health lesen (auch Puls und Workouts einer anderen Uhr) und auf Wunsch schreiben (Essen, Gewicht, Körperfett, Band-Schritte). |
| **Energie** | Energiekurve über den Tag, Koffein im Körper, Rückmeldungen „sehr müde“ und „viel Energie“. |
| **Erinnern** | Mitteilungen ans Trinken, an Supplements, ein kurzer Abendbericht. |
| **Erster Start** | Einrichten in wenigen Schritten, „Erst mal umsehen“ mit Beispieldaten oder direkt loslegen. |

Dazu gehören zwei Erweiterungen (Steuerung für Kamerataste, Kontrollzentrum und Sperrbildschirm; Kamera auf dem
Sperrbildschirm), Widgets, eine Live-Aktivität fürs Training und die Test-App **Prüfstand** für die
Essens-Erkennung (Schema `ScottyPruefstand`, wird nie eingereicht).

## Was auf dem iPhone bleibt

- **Alles, was du erfasst**, liegt im Datenordner der App auf dem iPhone: Fotos, Einträge, Sätze, Werte von Band
  und Waage, Profil und Ziele. Es gibt kein Konto und keinen Server des Herstellers.
- **Auswertung auf dem Gerät.** Fotos und Texte versteht Apples Sprachmodell auf dem iPhone
  (`FoundationModels`, `SystemLanguageModel.default`).
- **Verbindungen ins Netz:**
  - Open Food Facts: eine Strichcode-Nummer oder, wenn ein Produkt nicht in den eigenen Listen steht, ein kurzer
    Suchbegriff aus Marke, Sorte und Name. Kein Foto, keine Kennung des Nutzers.
  - **Nur wenn eingeschaltet (Ich › Daten und KI, mit Einwilligung):** Claude von Anthropic bekommt Essensfotos mit
    Notiz und die Antworten zum Trainingsplan. Anmeldung per App Attest, kein Konto, höchstens 80 Anfragen am Tag.
    Das geht nur in einem Build mit Claude-Kennung (siehe unten); ohne sie ist Claude aus.
  - Polar: Nur nach Tipp auf „Nach Update suchen“ gehen Band-Kennung und Firmware-Stand an Polar.
- **Apple Health** wird gelesen. Geschrieben wird nur, wenn „In Apple Health schreiben“ an ist.
- **Standort** nur für „Hier ist mein Studio“; der Punkt bleibt auf dem iPhone.
- **Tresor (optional):** Wer die Daten mit einer eigenen KI auswerten lassen will, schaltet den Tresor ein. Die
  App spiegelt ihre Daten verschlüsselt (AES-GCM, Schlüssel im Schlüsselbund) in einen Ordner, den man selbst
  wählt. Das Werkzeug [`werkzeuge/scotty-tresor`](werkzeuge/scotty-tresor) liest und schreibt ihn am Mac; ein
  Beispiel für Claude liegt in [`zentrale/claude`](zentrale/claude). Wer den Schlüssel an eine fremde KI gibt,
  gibt ihr den Klartext.

## Voraussetzungen

| Wofür | Was |
|---|---|
| Bauen | Mac mit **Xcode 27** (iOS-27-SDK), [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) |
| Tests | ein iOS-Simulator (iOS 27); kein Apple-Konto, kein Netz außer zum Laden der Pakete |
| Essens-Erkennung | iPhone mit **Apple Intelligence** (iPhone 15 Pro, iPhone 16 und neuer), eingeschaltet, iOS 27 für Bilder im Sprachmodell. Ohne Apple Intelligence zeigt die App beim Start nur eine Seite, die das sagt. |
| Claude (optional) | eigenes Konto in der Claude Console und eine Kennung für App Attest, siehe [Claude einrichten](#claude-einrichten-eigene-kennung) |
| Band, Waage | Polar Loop; Renpho MorphoScan (R-MSC01) |
| Auf ein iPhone spielen | eigenes Apple-Entwicklerkonto, siehe [Auf ein eigenes iPhone](#auf-ein-eigenes-iphone) |

Xcode lädt beim ersten Bauen zwei Swift-Pakete: das Polar BLE SDK (8.6.0) und Claude for Foundation Models (0.2.3).

## Bauen und testen

```bash
cd app
mkdir -p Pruefstand/Faelle   # Ordner für private Testfotos des Prüfstands; leer genügt
xcodegen generate
xcodebuild test -project Scotty.xcodeproj -scheme Scotty \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

Ohne `lokal.xcconfig` baut der Simulator trotzdem (`#include?` in `Konfiguration/Basis.xcconfig`). Die Tests
(Swift Testing) brauchen weder Netz noch Gerät; Sprachmodell, Claude, Health und Band werden dort durch feste
Antworten ersetzt. Wer am Code arbeitet, mit oder ohne Claude Code, liest zuerst [`CLAUDE.md`](CLAUDE.md): Karte,
Bauregeln und was „fertig“ heißt.

Weitere Wege:

```bash
# Alles auf einmal prüfen (bauen, Tests, UI-Tests, Gerät-Build, Doku)
werkzeuge/pruefen.sh

# Jeden Bildschirm als Bild, Kontaktbogen in build/bildschirme/<datum_uhrzeit>/kontaktbogen.html
werkzeuge/bildschirme.sh

# Demo-Modus mit Beispieldaten, z. B. für Bildschirmfotos (Ziele: heute, essen, training, schlaf, …;
# alle stehen in DemoModus.rundgang); -demo-zeit stellt die Uhr der App fest
xcrun simctl launch booted de.jopfattheicher.scotty -demo heute -demo-zeit 2026-11-30T14:30

# Seiten der Gerätesperre ansehen (nur Simulator und Debug-Builds; Werte: ungeeignet, aus, laedt)
xcrun simctl launch booted de.jopfattheicher.scotty -modell-status aus

# Prüfstand für die Essens-Erkennung bauen (eigene App, eigene Daten)
xcodebuild build -project app/Scotty.xcodeproj -scheme ScottyPruefstand \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'

# Tresor-Werkzeug für den Mac
swift test --package-path werkzeuge/scotty-tresor

# Vor jedem Push: nichts Persönliches, keine Schlüssel
werkzeuge/sauber-pruefen.sh
```

## Claude einrichten (eigene Kennung)

Die Kontrolle durch Claude läuft über Anthropics Paket
[Claude for Foundation Models](https://github.com/anthropics/ClaudeForFoundationModels) und meldet sich per
**App Attest** an: Die App enthält keinen API-Schlüssel, und es gibt keinen eigenen Server. Jede Installation
weist bei Apple nach, dass sie eine echte, unveränderte Kopie ist; abgerechnet wird über den Arbeitsbereich in der
Claude Console, zu dem die Kennung gehört. **Dieses Repo enthält keine Kennung.** Ohne sie ist Claude in der App
aus, der Schalter unter Ich › Daten und KI sagt das, und der Trainingsplan entsteht nach festen Regeln.

1. Konto in der [Claude Console](https://platform.claude.com) anlegen und die Abrechnung einrichten. Wer die
   Kosten begrenzen will, nimmt dafür einen eigenen Arbeitsbereich mit Ausgabenlimit.
2. Im Arbeitsbereich unter **App integrations** (für den Standard-Arbeitsbereich:
   [platform.claude.com/settings/workspaces/default/app-integrations](https://platform.claude.com/settings/workspaces/default/app-integrations))
   die App registrieren: Team-ID deines Apple-Entwicklerkontos und die Bundle-ID der App. Die Console gibt eine
   Kennung der Form `clid_…` aus. Laut Anthropic ist sie öffentlich und darf in der App stehen; sie gilt nur für
   diese Team-ID und Bundle-ID.
3. In `app/Konfiguration/lokal.xcconfig` (steht in `.gitignore`) eintragen:

   ```
   DEVELOPMENT_TEAM = <deine Team-ID>
   SCOTTY_CLAUDE_CLIENT_ID = clid_…
   ```

   Xcode schreibt die Kennung beim Bauen in die `Info.plist` (Schlüssel `ScottyClaudeClientID`), die App liest sie
   von dort.
4. Die Berechtigung „App Attest“ steht schon in `app/Scotty/Scotty.entitlements` (Umgebung `development`; für den
   App Store `production`). App Attest gibt es nur auf echten Geräten, im Simulator bleibt Claude aus.

Scotty schickt höchstens 80 Anfragen je Tag und Gerät (`ClaudeKontrolle.tagesLimit`), das Modell ist Sonnet 5.5.

## Auf ein eigenes iPhone

1. `app/Konfiguration/lokal.xcconfig` mit `DEVELOPMENT_TEAM = <deine Team-ID>` anlegen (Claude: siehe oben).
2. Bundle-ID und App-Gruppe gehören dem ursprünglichen Konto. Mit eigenem Konto `de.jopfattheicher.scotty` überall
   durch eine eigene Kennung ersetzen, auch `group.de.jopfattheicher.scotty` (in `app/project.yml`, den
   `.entitlements`-Dateien und einigen Quelldateien, zu finden mit
   `grep -rl de.jopfattheicher.scotty app werkzeuge`). Danach `xcodegen generate`.
3. In Xcode das Schema `Scotty` auf das iPhone bauen. HealthKit, App Groups und App Attest legt die automatische
   Signierung an.

## Aufbau

| Ordner | Inhalt |
|---|---|
| `app/Scotty` | die App (SwiftUI): Seiten, Kamera, Sätze, Sprache, Einrichtung |
| `app/ScottyWatch`, `app/GeteiltUhr` | Apple-Watch-App fürs Training und ihr Nachrichtenformat |
| `app/Kern` | Logik ohne Oberfläche: Essens-Kette, Nährwerte, Training, Band, Waage, Energie, Erinnerungen, Tresor, Datenvertrag |
| `app/Geteilt`, `app/GeteiltWidgets`, `app/Steuerung`, `app/Sperrkamera` | Erweiterungen und was sie mit der App teilen |
| `app/Pruefstand` | Test-App für die Essens-Erkennung (Testfotos sind privat und nicht im Repo) |
| `app/Tests`, `app/UITests` | Tests (Swift Testing) und Abläufe durch die Oberfläche (XCTest) |
| `CLAUDE.md` | Wegweiser für die Arbeit am Code (auch mit Claude Code): Karte, Bauregeln, Bauen und Testen |
| `docs/VERTRAG.md` | Datenvertrag: Dateien, Felder und ihre Versionen |
| `docs/LIZENZEN.md` | Herkunft und Lizenzen von Paketen, Nährwerten, Bildern, Waagen-Protokoll |
| `docs/bilder` | Bildschirme für diese Seite (Demo-Modus) |
| `werkzeuge/naehrwerte`, `werkzeuge/bls` | bauen die Nährwerttabelle der App aus USDA und BLS |
| `werkzeuge/scotty-tresor` | Mac-Werkzeug für den Tresor (Swift-Paket) |
| `werkzeuge/pruefstand-*` | Testfälle einpacken, Fragen-Reihen aufs iPhone spielen, Läufe holen |
| `werkzeuge/pruefen.sh`, `werkzeuge/bildschirme.sh`, `werkzeuge/sauber-pruefen.sh` | alles prüfen; Bildschirm-Rundgang; nichts Persönliches |
| `zentrale/claude` | Beispiel-Skill, mit dem Claude den Tresor auswertet, samt erfundener Beispieldaten |

## Quellen der Nährwerte

| Quelle | Wofür | Lizenz |
|---|---|---|
| USDA FoodData Central, SR Legacy (April 2018) | Grundtabelle (`app/Kern/Ernaehrung/Naehrwerte.json`) | gemeinfrei (CC0) |
| Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS), Version 4.0 — Deutsche Nährstoffdatenbank. Karlsruhe. DOI: [10.25826/Data20251217-134202-0](https://doi.org/10.25826/Data20251217-134202-0) | ausgewählte Gerichte und Backwaren in der Tabelle, dazu `BLS.json` | CC BY 4.0 |
| [Open Food Facts](https://world.openfoodfacts.org) | Produkte über Strichcode oder Suche, live abgefragt | ODbL |
| Herstellerangaben | Grundstock bekannter Produkte (`Produktliste.swift`), McDonald's Deutschland laut mcdonalds.com/de | Quelle je Eintrag im Code |

Einige Backshop-Einträge sind ausdrücklich als **unbestätigt** markiert (Schätzwerte); sie gelten höchstens als
„mittel sicher“.

## Grenzen, ehrlich

- **Die Essens-Erkennung schätzt.** An 90 Alltagsfotos lagen 65 von 81 bewerteten Fotos im Rahmen einer
  Vergleichsauswertung; deren Maßstab war selbst geschätzt, nicht gewogen. Teller mit mehreren Teilen und
  Portionsgrößen sind die Schwäche, Packungen mit Strichcode oder Etikett die Stärke. Unsichere Ergebnisse
  zeigt die App als unsicher an.
- **Ohne Apple Intelligence keine Essens-Erkennung.** Der App Store kann Geräte ohne Apple Intelligence nicht
  ausschließen (`UIRequiredDeviceCapabilities` hat keinen passenden Wert); die App sagt es beim Start selbst:
  eigene Seiten für „iPhone kann es nicht“, „Apple Intelligence ist aus“ und „Modell lädt noch“.
- **Claude kostet und braucht eine eigene Kennung.** Ohne Kennung ist Claude aus; mit Kennung zahlt der Inhaber
  des Arbeitsbereichs jede Anfrage. Die Prüfung durch Claude ist an Alltagsfotos gemessen, nicht an gewogenen
  Mahlzeiten.
- **Der Simulator hat kein Bildmodell und kein App Attest.** Was die Essens-Erkennung und Claude am Gerät tun,
  prüft nur ein echtes iPhone.
- **Vieles ist erst im Simulator geprüft.** Am iPhone bestätigt sind u. a. Kamera, Sätze nach dem Gerätefoto,
  Polar Loop koppeln und Live-Puls, Apple Health lesen, Waage mit voller Körpermessung, Kamera auf dem
  Sperrbildschirm, Claude-Kontrolle, Health schreiben, Tresor-Wiederherstellung, Wecker. Die **Watch-App ist noch
  nie an einer Uhr gelaufen**, der Tresor-Spiegel nie an einem Gerät. Größte Schriftstufe ist auf den Hauptseiten
  im Simulator angesehen; VoiceOver ist nur über die Bezeichnungen geprüft, nicht mit eingeschaltetem VoiceOver.
- **Die Waage spricht ein selbst entschlüsseltes Protokoll** (nicht vom Hersteller unterstützt). Eine neue
  Firmware kann es brechen.
- **Körperfett, Skelettmuskel und Viszeralfett** zeigt Scotty so, wie die Waage sie meldet. Eine eigene Rechnung aus
  den Widerständen gibt es nicht.
- **Sprechen im Training** geht nur bei offener App über den Knopf „Sprechen“ (kein Hintergrund-Audio, App-Store-Regel
  2.5.4); bei gesperrtem iPhone helfen die Knöpfe der Live-Aktivität.
- **Bundle-ID und App-Gruppe stehen fest im Code** (siehe [Auf ein eigenes iPhone](#auf-ein-eigenes-iphone)).
- **Die Testfotos des Prüfstands fehlen.** Es sind private Alltagsfotos; der Prüfstand baut ohne sie, misst aber
  erst mit eigenen Fällen etwas.
- **Nur Deutsch.** Texte stehen fest im Code; die Übersetzbarkeit kommt vor Englisch.
- **Keine automatischen Prüfungen auf GitHub.** Geprüft wird lokal mit `werkzeuge/pruefen.sh`.
- **Keine medizinische Beratung.** Die Werte sind Schätzungen für den Alltag und ersetzen keine ärztliche
  Beratung.

## Lizenz

Der Code steht unter der [MIT-Lizenz](LICENSE). **Nicht mitlizenziert** sind der Name „Scotty“ und das App-Symbol
(`app/Scotty/Ressourcen/Assets.xcassets`, `app/ScottyWatch/Assets.xcassets`): Wer den Code für eine eigene App nimmt,
gibt ihr einen eigenen Namen und ein eigenes Symbol. Die Nährwert-Daten behalten ihre eigenen Lizenzen (USDA CC0,
BLS CC BY 4.0, Open Food Facts ODbL, siehe oben). Die Pakete, die Xcode beim Bauen lädt (Polar BLE SDK, Claude for
Foundation Models und was sie mitbringen), haben ihre eigenen Lizenzen; Scotty zeigt sie unter Ich › Über Scotty ›
Eingebundene Software. Herkunft und Lesart aller Lizenzen: [`docs/LIZENZEN.md`](docs/LIZENZEN.md) (kein Rechtsrat).

Polar und Polar Loop sind Marken der Polar Electro Oy, Renpho und MorphoScan Marken ihrer Inhaber, Claude eine
Marke von Anthropic. Scotty ist kein Produkt dieser Firmen und steht in keiner Verbindung zu ihnen.
