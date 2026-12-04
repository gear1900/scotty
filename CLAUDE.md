# Scotty – Wegweiser für die Arbeit mit Claude

Scotty ist ein Fitness-Logbuch fürs iPhone: Essen, Training, Schlaf und Körper an einem Ort, fotografieren statt tippen.
SwiftUI, Swift 6, iOS 27, Oberfläche nur Deutsch. Ausgewertet wird auf dem Gerät (Apples Sprachmodell); auf Wunsch prüft
Claude (Sonnet 5.5, App Attest) jedes Essensfoto und plant das Training. Dazu Watch-App, Widgets, Steuerungen,
Sperrkamera und die Test-App Prüfstand. Diese Datei liest Claude Code zuerst; sie gilt für Menschen genauso.

## Zuerst lesen

| Datei | Wofür |
|---|---|
| diese Datei | Karte, Bauregeln, Bauen und Testen, „fertig“ |
| `README.md` | was die App tut, Voraussetzungen, eigene Claude-Kennung, Grenzen |
| `docs/VERTRAG.md` | Datenformate (Eintrag, Tagesstand, Rückmeldung) und ihre Versionen |
| `docs/LIZENZEN.md` | Herkunft und Lizenzen von Paketen, Nährwerten, Bildern |

## Ordnerkarte

| Ordner | Inhalt |
|---|---|
| `app/Kern/` | Logik ohne Oberfläche. Kein eigenes Modul: wird in App und Prüfstand einkompiliert |
| `app/Kern/ScottyKern.swift` | steckt die Teile zusammen (Start, aktiv, anhalten, Tageswerte); Ansichten erreichen sie als `kern.training`, `kern.fotokette`, `kern.spiegel`. Neues in den passenden Teil |
| `app/Kern/Vertrag/` | Datenformate und Zeiten (`VertragsZeit`) |
| `app/Kern/Speicher/` | Einträge, Ablage, Stand lesen, `Dateien.schreibeAtomar`, `JSONFormat`, `Dateispiegel` |
| `app/Kern/Zentrale/` | Tagesstand auf dem Gerät (`GeraeteZentrale.rechne`, `TagRechner`, `wertung`) |
| `app/Kern/Consumer/` | Hintergrundlauf, Claude-Ablauf, Mahlzeiten, Bio-Tag |
| `app/Kern/Ernaehrung/` | Essens-Kette, Nährwerttabellen, Open Food Facts, Claude-Kontrolle |
| `app/Kern/Erkennung/` | `Fotokette` (neues Foto bis zum Eintrag), Foto-Art (Vision, Modell), Geräte, Modell-Verfügbarkeit |
| `app/Kern/Training/` | `Trainingssitzung` (offene Übung, Sätze, Sprache), Übungswahl, Trainingsplan mit Claude, Widgets |
| `app/Kern/Band/`, `Waage/`, `Gesundheit/` | Polar Loop, Renpho-Waage, Apple Health lesen und schreiben, Uhr über Health |
| `app/Kern/Texte/` | Sätze des Gerätemodells mit festen Leitplanken |
| `app/Kern/Erinnerung/`, `Wecker/`, `Woche/` | Erinnerungsregeln und `Erinnerungsdienst` (die App plant), Wecker, Wochenrückblick |
| `app/Kern/Tresor/` | verschlüsselter Spiegel für eine eigene KI, Wiederherstellung |
| `app/Kern/Profil/`, `Energie/`, `Analyse/`, `Labor/`, `Statusbild/`, `Standort/` | Ziele, Energiekurve, Analysen, Laborwerte, Statusbilder, Studio-Ort |
| `app/Kern/Einstellungen/` | `Einstellungen` (UserDefaults: Schalter, Trainingstage, Profil, Band, Einwilligungen) |
| `app/Kern/Uebersicht/` | Rechnungen der Seiten (`UebersichtRechnung`): Ziele, Verlauf, Training, Einträge |
| `app/Kern/Demo/` | Demo-Modus (`-demo <ziel>`) |
| `app/Scotty/Uebersicht/` | alle Seiten (Heute, Körper, Essen, Training, Ich …) |
| `app/Scotty/Kamera/`, `Eingabe/` | Schnellkamera, Sätze, Notiz, Text |
| `app/Scotty/Einrichtung/`, `Daten/`, `Tresor/` | erster Start, Gerätesperre, Daten und KI, Tresor-Seiten |
| `app/Scotty/Training/`, `Ernaehrung/` | Trainingsplan-Seiten, Mengen-Blatt, Claude-Durchsicht |
| `app/Scotty/Erinnerung/`, `Wecker/`, `Uhr/`, `Widgets/` | Mitteilungen planen, AlarmKit, Watch-Verbindung, Widget-Daten |
| `app/ScottyWatch/`, `app/GeteiltUhr/` | Apple-Watch-App und ihr Nachrichtenformat |
| `app/Steuerung/`, `app/Sperrkamera/`, `app/Geteilt*/` | Widgets, Steuerungen, Live-Aktivität, Sperrkamera, Geteiltes |
| `app/Pruefstand/` | Test-App für die Essens-Erkennung (Testfotos privat, nicht im Repo) |
| `app/Tests/`, `app/UITests/` | Swift Testing je Bereich eine Datei; Abläufe durch die Oberfläche (XCTest) |
| `werkzeuge/` | Prüfen, Bildschirm-Rundgang, Nährwert-Tabellen, Prüfstand-Skripte, `scotty-tresor` (Mac) |
| `zentrale/claude/` | Beispiel-Skill, mit dem Claude den Tresor auswertet, mit erfundenen Beispieldaten |

## Wie ein Tageswert entsteht

1. Foto oder Text → `Eintrag` im `EintragsSpeicher` (echter Speicher, `revision` steigt bei jeder Änderung).
2. Das iPhone wertet aus (`EssensAuswertung`, Training über `Uebungswahl`) → `GeraetAuswertung` je Eintrag.
3. Ist Claude an, ersetzt `ClaudeKontrolle.uebernehmen` die Posten in dieser Auswertung (Quelle `claude`); die
   iPhone-Posten bleiben gemerkt. Strichcode/Etikett-Treffer gelten Claude als Tatsache.
4. `GeraeteZentrale.rechne` baut den Tagesstand: je Eintrag `wertung` (Vorrang: angenommene Rückmeldung von außen,
   dann Geräte-Auswertung samt Claude), Dopplungen raus (`doppelteFotos`, 20 min), Summe je Bio-Tag (`TagRechner`).
5. Ergebnis Stand/stand.json in der Ablage → `StandLeser` → Ansichten. Ansichten rechnen nichts nach.

## Bauregeln

1. **Kern kennt keine Oberfläche:** kein `import SwiftUI`/`UIKit`, keine Typen und Erweiterungen aus `app/Scotty`.
   Braucht Kern etwas von der App, legt Kern ein Protokoll fest (`Erinnerungsdienst`). `doku-pruefen.sh` prüft das.
2. **Logik nach Kern, mit Test.** Ansichten zeigen nur an; Rechnungen in Ansichten sind Altlast, nicht nachahmen.
3. **Zeit ist ein Parameter** (`jetzt: Date = Zeitgeber.jetzt`), nie `Date()` in App und Kern. Tests nutzen feste
   Zeitpunkte (`Testzeit`), Europe/Berlin; Abläufe durch den Kern die Kern-Uhr `Zeitgeber.jetzt` (im Test fest).
4. **Eine Regel, eine Stelle.** Vor dem Schreiben suchen, ob es sie schon gibt: Tageskennung `VertragsZeit.tagText`,
   Wochentage `Wochentage`, Zahlen `Zahlformat`, Textvergleich `Textform`, Bio-Tag `TagRechner.bioTag`, Tageswerte
   `GeraeteZentrale.wertung`, geltende Art `Eintrag.geltendeArt`, Schritte `GesundheitsRechnung.schritte`.
5. **Dateien nur über `Dateien.schreibeAtomar`, JSON nur über `JSONFormat`** (`doku-pruefen.sh` wacht).
   Was der Tresor sichern soll, liegt in der Ablage (`Ablage.swift`).
6. **Außenwelt hinter Protokollen** mit Fake im Test: `ClaudeDienst`, `ClaudePlanDienst`, `EssensModell`,
   `GesundheitsQuelle`, `HealthSchreiber`, `BandTreiber`, `Erinnerungsdienst`.
7. **Jede sichtbare Funktion hat ein Demo-Ziel** (`Kern/Demo/DemoDaten.swift`, `Scotty/Uebersicht/UebersichtDemo.swift`).
8. Ausblenden nur über `app/Kern/Funktionen.swift`. Datenformat geändert → `docs/VERTRAG.md` mit.
9. **Nichts Persönliches ins Repo:** Testdaten erfinden, keine echten Fotos, Messwerte, Namen oder Kennungen.
   `werkzeuge/sauber-pruefen.sh` muss vor jedem Push grün sein.

## Bauen und testen

```bash
werkzeuge/pruefen.sh            # alles: xcodegen, Scotty+Watch+Erweiterungen, Prüfstand, Gerät, Tests, UI-Tests, Doku
werkzeuge/pruefen.sh --schnell  # zwischendurch (ohne Gerät, ohne UI); --mitternacht: Tests zusätzlich um 23:59/00:01
werkzeuge/bildschirme.sh        # Rundgang: jedes Demo-Ziel als Bild, Kontaktbogen zeigt nur Geändertes
werkzeuge/sauber-pruefen.sh     # nichts Persönliches, keine Schlüssel, keine fremden Bilder
```

- Braucht Xcode 27 und XcodeGen. `pruefen.sh` nutzt den Simulator `Scotty-Pruefen` und `build/pruefen/`,
  `bildschirme.sh` `Scotty-Bilder` und `build/bildschirme/`. Laufen zwei Sitzungen gleichzeitig (z. B. je ein
  `git worktree`), bekommt jede ihren Simulator: `SCOTTY_SIM=Scotty-<thema>`.
- Einzelne Tests: `xcodebuild test … -only-testing:ScottyTests/<Datei>`.
- Aufs iPhone spielen braucht `app/Konfiguration/lokal.xcconfig` (nicht im Git) mit `DEVELOPMENT_TEAM` und, für
  Claude, `SCOTTY_CLAUDE_CLIENT_ID`. Ohne Kennung ist Claude in der App aus. Mit eigenem Apple-Konto auch die
  Bundle-ID und die App-Gruppe ersetzen (README, „Auf ein eigenes iPhone“).
- Demo ansehen: `xcrun simctl launch <sim> <bundle-id> -demo heute -demo-zeit 2026-11-30T14:30`, 15 s warten, dann
  Bild. Neues Demo-Ziel → in `DemoModus.rundgang` eintragen (ein Test prüft, dass die App es kennt).
- Nur am echten iPhone: Apples Bildmodell, Claude (App Attest), Bluetooth, HealthKit, Kamera, Mitteilungen.
- Prüfstand bauen: Ordner `app/Pruefstand/Faelle` muss existieren (leer genügt), Schema `ScottyPruefstand`.

## Am iPhone

- Installieren erst nach `BUILD SUCCEEDED`. Bei gesperrtem iPhone liefert `devicectl` Lesefehler.
- Daten lesen: `xcrun devicectl device copy from --domain-type appDataContainer`. Der echte Speicher ist
  `Library/Application Support/Scotty/Eintraege/<id>.json`; der Ordner Ablage/Documents ist nur der Spiegel.
- Neu bewerten: App beenden, Eintrag mit `revision` + 1 zurückschreiben, App öffnen.
- Absturzberichte: `xcrun devicectl device info files --domain-type systemCrashLogs`, dann `copy from`.

## Git

- Jede Änderung auf einem eigenen Zweig; nur eigene Dateien stagen (kein `git add -A`), `git status` lesen.
- Nie `git stash`, `reset --hard` oder Force-Push über fremde Arbeit.
- Keine Geheimnisse committen: `lokal.xcconfig`, Schlüssel, Profile und Testfotos stehen in `.gitignore`.

## Ablauf einer Änderung und „fertig“

Vorher drei Sätze: was gebaut wird, welche Dateien, woran man sieht, dass es geht. Fertig ist es erst, wenn:

1. `werkzeuge/pruefen.sh` grün ist (Tests, UI-Tests, Gerät-Build, Prüfstand, Doku).
2. Das Bild der Änderung angesehen ist (Demo-Ziel, `bildschirme.sh --nur <ziel> --dunkel`: hell und dunkel).
3. `werkzeuge/doku-pruefen.sh` und `werkzeuge/sauber-pruefen.sh` grün sind.
4. Was nur am echten iPhone geht, ehrlich als ungeprüft benannt ist, bis es dort lief.

## Zusammenarbeit

- Sichtbares (Verhalten, Texte, was gezeigt wird) ist eine Produktfrage: erst fragen, mit klarer Empfehlung.
  Technik selbst entscheiden. Klare Fehler beheben statt fragen.
- Nichts streichen, ausblenden oder verschieben ohne Rückfrage.
- Ergebnis zuerst und kurz; belegen statt behaupten (Testausgabe, Bild, Zahl).
