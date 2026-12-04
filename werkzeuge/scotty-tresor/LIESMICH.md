# scotty-tresor

Kleines Mac-Werkzeug für den verschlüsselten Scotty-Tresor (iPhone-App Scotty, Betriebsart „Mit verschlüsseltem Tresor“).
Es liest Dateien aus dem Tresor-Ordner (z. B. iCloud Drive › Scotty) und schreibt Rückmeldungen einer eigenen KI
zurück. Klartext gibt es nur auf stdout bzw. stdin, nie unverschlüsselt auf der Platte.

## Bauen

```sh
cd werkzeuge/scotty-tresor
swift build -c release
cp .build/release/scotty-tresor ~/bin/     # oder ein anderer Ordner im PATH
swift test                                # Format- und Code-Tests
```

Nur Foundation, CryptoKit und Security, kein Fremdcode, macOS 13 oder neuer.

## Einrichten (einmal)

1. In Scotty: Ich › Daten und KI › Tresor › „Code für eine eigene KI kopieren“ (kommt über die Zwischenablage auf den Mac).
2. Am Mac: `scotty-tresor einrichten` (Standardordner `~/Library/Mobile Documents/com~apple~CloudDocs/Scotty`)
   oder `scotty-tresor einrichten --ordner PFAD`.
3. Code einfügen (die Eingabe bleibt unsichtbar). Das Werkzeug prüft ihn gegen `tresor.json` und legt ihn im
   Schlüsselbund des Macs ab (Eintrag „Scotty-Tresor“). Den Ordner merkt es sich in `~/.config/scotty-tresor/ordner`.

Den Code nie in einen Chat eingeben. Eine KI braucht ihn nicht, sie ruft nur das Werkzeug auf.

## Befehle

| Befehl | Wirkung |
|---|---|
| `scotty-tresor liste` | alle Dateien (Pfad, Größe, Änderungszeit) |
| `scotty-tresor lesen Stand/stand.json` | Klartext nach stdout |
| `scotty-tresor schreiben Rueckmeldung/2026-11-26.json < datei.json` | stdin verschlüsselt ablegen, nur unter `Rueckmeldung/`, `.json` muss gültiges JSON sein |
| `scotty-tresor entsperren-pruefen` | prüft Schlüssel, Ordner und eine Datei; Rückgabe 0 = in Ordnung |
| `scotty-tresor vergessen` | Schlüssel aus dem Schlüsselbund entfernen |

Erzeugt Scotty einen neuen Schlüssel, scheitert `entsperren-pruefen`; dann `scotty-tresor einrichten` mit dem neuen Code.

## Format

`Sources/TresorKern/TresorFormat.swift` ist ein Symlink auf `app/Kern/Tresor/TresorFormat.swift`, App und Werkzeug
nutzen also dieselbe Datei. Jede Datei `<pfad>` liegt als `<pfad>.tresor`: 7 Byte `SCOTTY1`, dann AES-GCM-256
(Nonce 12 Byte, Chiffre, Tag 16 Byte); der relative Pfad ist als zusätzliche Daten mitgeprüft, vertauschte Dateien
fallen auf. `tresor.json` ist unverschlüsselt und enthält Format, Vertrag und einen Prüfwert des Schlüssels
(8 Hex-Zeichen), damit ein falscher Code sofort erkannt wird.

Wird das Werkzeug ohne das Repo weitergegeben, den Symlink durch eine Kopie ersetzen; der Test „Werkzeug nutzt
dieselbe Format-Datei wie die App“ meldet dann jede Abweichung.
