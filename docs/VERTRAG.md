# Datenvertrag App ↔ Zentrale (Version 1)

Verbindlich für beide Seiten. Alle Dateien UTF-8, JSON mit genau diesen Schlüsseln (ASCII, snake_case).
Zeiten: ISO 8601 mit Zeitzonen-Offset, z. B. `2026-11-18T19:03:57+01:00`. Unbekannte Schlüssel ignorieren
(vorwärtskompatibel), fehlende optionale Schlüssel wie `null` behandeln.

In Scotty ist die „Zentrale“ die App selbst (`Kern/Zentrale/`): Sie wertet auf dem iPhone aus und schreibt
`Stand/stand.json`. Eine eigene KI liest und schreibt dieselben Dateien nur über den Tresor (`werkzeuge/scotty-tresor`,
Beispiel in `zentrale/claude`); was sie zurückgibt, landet in `Rueckmeldung/`. Die Abschnitte unten stammen aus der
Zeit, in der ein Rechner neben dem iPhone die Zentrale war; Form und Schlüssel gelten unverändert.

## Ablageordner (lokal im App-Speicher, `Application Support/Scotty/Ablage/Documents/`)
```
Eingang/   schreibt nur die App      <id>.jpg  +  <id>.json
Stand/     schreibt die Zentrale     stand.json
```
Die App behält daneben ihre eigene Arbeitskopie der Einträge. Ist der Tresor an, spiegelt sie den ganzen Ablageordner
verschlüsselt in den gewählten Tresor-Ordner.

## Eintrag: `Eingang/<id>.json`
`id` = UUID in Kleinbuchstaben. Das Foto heißt `<id>.jpg` (JPEG, längste Kante höchstens 2048 px, Qualität ~0,8).
Die App schreibt die JSON bei jeder Änderung neu (atomar) und erhöht `revision`.

```json
{
  "vertrag": 1,
  "id": "3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11",
  "revision": 2,
  "aufgenommen": "2026-11-18T06:41:12+01:00",
  "geaendert": "2026-11-18T06:52:40+01:00",
  "foto": "3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11.jpg",
  "art_vermutung": "training",
  "art_quelle": "geraet",
  "notiz": "ging leicht",
  "im_studio": true,
  "training": {
    "uebung": "Bankdrücken",
    "uebung_quelle": "aehnlichkeit",
    "saetze": [
      {"gewicht_kg": 50.0, "wiederholungen": 8},
      {"gewicht_kg": 50.0, "wiederholungen": 8}
    ]
  },
  "geloescht": false
}
```
- `art_vermutung`: `essen` | `getraenk` | `training` | `waage` | `supplement` | `sonstiges`.
- `art_quelle`: `geraet` (automatisch erkannt) | `nutzer` (vom Nutzer gesetzt – dann gilt sie für die Zentrale als Tatsache).
- `notiz`: Freitext oder `""`.
- `im_studio`: `true`/`false`/`null` (kein Standort bekannt).
- `training`: `null`, solange keine Sätze eingetragen sind. `uebung_quelle`: `aehnlichkeit` | `plan` | `nutzer`.
  `gewicht_kg` darf `0` sein (Körpergewicht), Dezimalpunkt.
- `geloescht: true` = der Nutzer hat den Eintrag gelöscht; die Zentrale entfernt bzw. ignoriert alles zu dieser `id`.
- Genauere Koordinaten verlassen das Gerät nie.

Regel für die Zentrale: höchste `revision` je `id` gewinnt (Upsert). Eine JSON ohne zugehöriges Foto noch nicht
verarbeiten (das Foto kann noch unterwegs sein), beim nächsten Lauf erneut prüfen.

## Stand: `Stand/stand.json`
Die Zentrale schreibt die Datei atomar neu. Die App zeigt sie an und nutzt sie zum Vorbelegen; fehlt sie, zeigt
die App leere Zustände („Noch keine Auswertung“).

```json
{
  "vertrag": 1,
  "erzeugt": "2026-11-18T20:35:02+01:00",
  "ziele": {"kcal": 2300, "eiweiss_g": 125, "trinken_ml": 2500, "koffein_mg_max": 400},
  "heute": {
    "datum": "2026-11-18",
    "kcal": 1470, "eiweiss_g": 127, "kohlenhydrate_g": 100, "fett_g": 62,
    "trinken_ml": 800, "koffein_mg": 160, "letztes_koffein": "2026-11-18T14:10:00+01:00",
    "supplements": [{"name": "Kreatin", "genommen": false}],
    "scotty_notiz": "Eiweiß passt, es fehlen noch rund 800 kcal.",
    "mahlzeiten": [
      {"zeit": "2026-11-18T12:20:00+01:00", "titel": "Schweinefilet, Spätzle, Pilzrahmsoße",
       "kcal": 1040, "eiweiss_g": 67, "eintrag_id": null}
    ],
    "getraenke": [
      {"zeit": "2026-11-18T09:00:00+01:00", "titel": "Monster Rehab", "menge_ml": 500, "kcal": 50,
       "koffein_mg": 160, "eintrag_id": null}
    ]
  },
  "tage": [
    {"datum": "2026-11-18", "kcal": 1470, "eiweiss_g": 127, "trinken_ml": 800, "koffein_mg": 160,
     "trainiert": true}
  ],
  "gewicht": [
    {"datum": "2026-11-18", "kg": 77.0, "koerperfett_prozent": null}
  ],
  "training": {
    "plan_heute": {
      "titel": "Brust", "hinweis": "Bankdrücken: versuch 52,5 kg.",
      "uebungen": [{"uebung": "Bankdrücken", "saetze": 5, "wiederholungen": 8, "gewicht_kg": 52.5}]
    },
    "uebungen": [
      {"uebung": "Bankdrücken", "muskelgruppe": "Brust",
       "letzte": {"datum": "2026-11-16", "saetze": [{"gewicht_kg": 50.0, "wiederholungen": 8}]},
       "verlauf": [{"datum": "2026-11-16", "bestes_gewicht_kg": 50.0, "beste_wiederholungen": 8,
                    "volumen_kg": 2000.0}]}
    ],
    "einheiten": [
      {"datum": "2026-11-16", "titel": "Brust",
       "uebungen": [{"uebung": "Bankdrücken", "saetze": [{"gewicht_kg": 50.0, "wiederholungen": 8}]}]}
    ]
  },
  "verarbeitet": [
    {"id": "3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11", "revision": 2, "art": "training",
     "ergebnis": "Bankdrücken · 5 × 8 mit 50 kg"}
  ]
}
```
- `tage`: die letzten 90 Tage, älteste zuerst; `gewicht`: alle Messungen, älteste zuerst.
- `training.plan_heute`: `null` an Tagen ohne Training.
- `training.uebungen[].verlauf`: ein Punkt je Trainingstag, älteste zuerst. `letzte` dient zum Vorbelegen.
- `verarbeitet`: Einträge der letzten 30 Tage, die die Zentrale ausgewertet hat; `art` ist die endgültige Art,
  `ergebnis` ein kurzer Klartext für die Eintragsliste. Einträge, die nur abgeholt, aber noch nicht von Claude
  ausgewertet sind, stehen hier NICHT (die App zeigt sie als „wartet“).
- Zahlenfelder dürfen `null` sein, wenn unbekannt. Listen dürfen leer sein.

## Ergänzung 1.1 (2026-11-18, abwärtskompatibel, `vertrag` bleibt 1)

### Text-Eintrag ohne Foto
Für Vergessenes darf die App einen Eintrag ohne Foto ablegen: `Eingang/<id>.json` mit `"foto": null` und nicht
leerer `notiz`. Es gibt dann keine `<id>.jpg`. `art_vermutung` setzt der Nutzer in der App (dann `art_quelle: "nutzer"`)
oder sie bleibt `sonstiges`/`geraet`, und die Zentrale entscheidet aus dem Text. `aufgenommen` ist der Zeitpunkt,
den der Nutzer meint (Standard: jetzt, in der App änderbar). Die Zentrale verarbeitet solche Einträge sofort (wartet
nicht auf ein Foto) und kennzeichnet die Tabellenzeilen mit Quelle „Scotty-App (nur Text)“ und Sicherheit höchstens
`mittel`. Regel „JSON ohne Foto noch nicht verarbeiten“ gilt nur, wenn `foto` nicht `null` ist.

### Gesundheitsdaten: `Gesundheit/gesundheit.json` (schreibt nur die App)
Die App liest Apple Health (nur lesen) und schreibt die Datei atomar neu, bei jedem App-Start/Vordergrund und
nach jedem Foto, höchstens alle 15 Minuten. Immer die letzten 30 Tage, älteste zuerst; der heutige Tag ist
unvollständig. Unbekannte Werte `null`.
```json
{
  "vertrag": 1,
  "erzeugt": "2026-11-18T22:40:00+01:00",
  "tage": [
    {"datum": "2026-11-18", "schritte": 8421, "aktive_kcal": 512, "strecke_km": 6.1,
     "schlaf_min": 412, "schlaf_von": "2026-11-17T23:40:00+01:00", "schlaf_bis": "2026-11-18T06:05:00+01:00",
     "ruhepuls": 54, "hrv_ms": 62.0, "gewicht_kg": null, "koerperfett_prozent": null}
  ]
}
```
- `schlaf_*` gehört zu dem Tag, an dem man aufwacht. `gewicht_kg`: letzte Messung des Tages aus Health.
- Die Zentrale übernimmt `gewicht_kg` nur in `gewicht.csv`, wenn es für den Tag noch keine Messung gibt (Quelle „Apple Health“).

### Stand: neue optionale Felder
`heute.schritte`, `heute.aktive_kcal`, `heute.schlaf_min`, `heute.ruhepuls` und in `tage[]` je `schritte`,
`schlaf_min` (jeweils Zahl oder `null`). `ziele.schritte` (Standard 8000). Die App zeigt sie an, wenn vorhanden.

## Ergänzung 1.2 (2026-11-20, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: erstes echtes Training. Der Nutzer will im Studio nie eine Übung wählen müssen; Claude setzt am Ende alles aus
den Fotos zusammen.
- `training.uebung` darf `null` sein (= „Übung erkennt Claude aus den Fotos“), dann `uebung_quelle: "offen"`.
- `training.saetze[].gewicht_kg` darf `null` sein (= „steht auf dem Foto“ bzw. unbekannt). `0` bleibt Körpergewicht.
- Neues optionales Feld im Eintrag: `gruppe` (UUID oder `null`). Fotos, die zur selben Übung gehören (Gerät,
  Gewichtsstapel, Hantel-Beschriftung), tragen dieselbe `gruppe`; die Sätze hängen an genau einem Eintrag der
  Gruppe. Die App bildet Gruppen selbst (Trainingsmodus: aufeinanderfolgende Fotos, bis Sätze gespeichert sind
  oder der Nutzer „Nächste Übung“ wählt). Fehlt `gruppe`, gruppiert die Zentrale nach Zeit (Fotos bis 4 min Abstand vor
  dem nächsten Sätze-Eintrag bzw. bis zum nächsten Gerätefoto).
- Die Zentrale trägt je Gruppe EINE Übung in `training.csv` ein: Name aus allen Fotos der Gruppe + Notiz, Gewicht
  aus Stapel-/Hantelfoto, wenn in den Sätzen `null` oder offensichtlich falsch. Unsicheres steht in `notiz`.
- `verarbeitet[].ergebnis` nennt die erkannte Übung, damit die App sie anzeigen und beim nächsten Mal für die
  Vorbelegung nutzen kann. Neu optional in `stand.json → training.uebungen[]`: `gruppe_ids` wird nicht benötigt.

## Ergänzung 1.3 (2026-11-20, abwärtskompatibel, `vertrag` bleibt 1)
Der Nutzer will nach einem Gerätefoto direkt die Sätze sehen, mit vorausgewählter Übung und Werten vom letzten Mal.
- Neu in `stand.json → training.katalog` (Liste, sortiert nach Muskelgruppe, dann Name; ~60 Einträge): alle
  Übungen/Geräte, die die App zur Auswahl anbietet.
```json
{"uebung": "Latziehen", "muskelgruppe": "Rücken", "geraet": "kabel", "tag": "fr", "schritt_kg": 7.0,
 "vorschlag": {"saetze": 5, "wiederholungen": 12, "gewicht_kg": 39.0, "quelle": "letztes_mal"}}
```
  `geraet`: `maschine` | `kabel` | `kurzhantel` | `langhantel` | `koerper` | `maschine_unterstuetzt` | `null`.
  `tag`: `mo` | `mi` | `fr` | `null` (an welchem Trainingstag die Übung üblich ist – für die Vorauswahl).
  `vorschlag.quelle`: `letztes_mal` (Arbeitsgewicht der letzten Einheit) | `schaetzung` (vorsichtiger Startwert).
  `schritt_kg`: übliche Gewichtsstufe (0 bei Körpergewicht). Bei `maschine_unterstuetzt` ist das Gewicht die
  Unterstützung (mehr = leichter) – die App beschriftet das Feld entsprechend.
- Die App darf weitere, vom Nutzer getippte Übungen lokal ergänzen; sie erscheinen nach der Auswertung im Katalog.
- Sätze dürfen je Satz verschiedene Gewichte haben (war schon so); ändert der Nutzer das Gewicht bei Satz n, gilt es
  in der App für alle folgenden, noch nicht ausgefüllten Sätze.

## Ergänzung 1.4 (2026-11-20, abwärtskompatibel, `vertrag` bleibt 1)
- Neues optionales Feld im Eintrag: `text_im_foto` – Liste kurzer Textzeilen, die die App auf dem Foto erkannt hat
  (Vision-Texterkennung auf dem Gerät, Revision 3; derzeit nur bei Trainingsfotos): höchstens 15 Zeilen, je höchstens
  60 Zeichen, sicherste zuerst, z. B. `["LAT PULLDOWN", "MATRIX G7-S33"]`. Fehlt der Schlüssel, wurde kein Text
  erkannt. Enthält nur Bildtext (Geräteschild, Hantel-Aufdruck, Etiketten), keine Personen- oder Standortdaten.
- Die Zentrale darf den Text für die Übungs- und Gewichtserkennung nutzen; er ist ein Hinweis, keine Tatsache
  (OCR-Fehler möglich). Eine Änderung von `text_im_foto` erhöht wie jede Änderung die `revision`.

## Ergänzung 1.5 (2026-11-21, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Polar Loop (Band ohne Display). Der Nutzer will die Polar-App nicht nutzen; die App liest das Band direkt per
Bluetooth (Polars offenes SDK) und legt die Tage für die Zentrale ab.

### Banddaten: `Gesundheit/band.json` (schreibt nur die App)
Geschrieben nach jedem Abgleich mit dem Band (nach dem Verbinden, beim Aktivwerden, höchstens alle 15 Minuten).
Die letzten 100 Tage (bis 2026-11-21: 30), älteste zuerst, nur Tage mit mindestens einem Wert; unbekannte Werte `null`.
```json
{
  "vertrag": 1,
  "erzeugt": "2026-11-21T10:00:00+01:00",
  "geraet": "Polar Loop A1B2C3D4",
  "akku_prozent": 82,
  "tage": [
    {"datum": "2026-11-21", "schritte": 300, "aktive_kcal": 40,
     "schlaf_min": 430, "schlaf_von": "2026-11-21T01:40:00+01:00", "schlaf_bis": "2026-11-21T09:10:00+01:00",
     "leicht_min": 250, "tief_min": 90, "rem_min": 90, "wach_min": 20,
     "hrv_ms": 61, "puls_nacht": 55, "atem_pro_min": 14.1, "erholung": 4,
     "puls_min": 49, "puls_max": 131, "puls_mittel": 68}
  ]
}
```
- Schlaf und Erholung gehören zum Tag des Aufwachens. `schlaf_min` = Zeit im Bett minus `wach_min`.
- `hrv_ms` = RMSSD-Mittel der Nacht, `puls_nacht` = 60000 / mittlerer Schlagabstand, `erholung` = Polars Stufe 1 … 6.
- `schlafbedarf_min` (oberste Ebene, optional): Der eingestellte Schlafbedarf je Nacht. Schlafschuld = Summe aus
  (Bedarf − `schlaf_min`) über die letzten 14 Nächte mit Messung, nie unter 0.
- `puls_*` aus den gespeicherten Rund-um-die-Uhr-Werten des Tages. Der Live-Puls wird nicht abgelegt.
- Die Zentrale schreibt daraus `band.csv` fort (Upsert nach `datum`, `null` überschreibt nichts).

### Bio-Tag: `heute` darf der Vortag sein
Der Tag endet mit dem Einschlafen laut Band, nicht um Mitternacht. `stand.json →
heute.datum` kann deshalb nach Mitternacht noch das Datum des Vortags tragen. Die App zeigt dieses `heute` weiter
als aktuell, wenn es vor 12 Uhr ist und `erzeugt` am heutigen Kalendertag liegt.

## Ergänzung 1.6 (2026-11-21, abwärtskompatibel, `vertrag` bleibt 1)
`heute.koffein_vortag` (schreibt die Zentrale, optional): Koffein-Getränke des Vortags als Übertrag, damit die App die
Restmenge im Körper über Mitternacht weiterrechnen kann. Liste, älteste zuerst, nur Getränke mit Koffein und Uhrzeit:
```json
"koffein_vortag": [{"zeit": "2026-11-20T16:50:00+01:00", "koffein_mg": 80}]
```
Fehlt das Feld oder ist es leer, rechnet die App nur mit `heute.getraenke`. Die App liest daraus nur `zeit` und `koffein_mg`.


## Ergänzung 1.7 (2026-11-21, abwärtskompatibel, `vertrag` bleibt 1)
`verarbeitet[].ergebnis` darf als **letzten** Teil die Herkunft der Werte tragen: `… · Quelle: <woher>`
(z. B. `Körfez Ayran 0,5 l · 170 kcal · Quelle: Etikett auf dem Foto`). Die App zeigt diesen Teil auf der Detailseite
klein unter den Werten und lässt ihn in der Liste weg. Fehlt er, ändert sich nichts. Bei Training bleibt der
Übungsname der erste Teil (1.4); eine Quelle ist dort nur nötig, wenn Gewichte vom Foto abgelesen statt getippt wurden.

## Ergänzung 1.8 (2026-11-22, abwärtskompatibel, `vertrag` bleibt 1)

`Gesundheit/befinden.json` (schreibt nur die App): Die Rückmeldungen des Nutzers zur Energie.

```json
{ "vertrag": 1, "erzeugt": "2026-11-22T14:12:00+01:00",
  "marken": [ { "zeit": "2026-11-22T14:10:00+01:00", "stufe": "muede" } ] }
```

- `stufe`: `muede` („sehr müde“) oder `energie` („viel Energie“). Älteste zuerst, die App hält höchstens 500.
- Die Zentrale gleicht das mit ihrem Befinden-Tagebuch `befinden.csv` ab (art `muede` / `viel_energie`, quelle „Scotty-App (Rückmeldung)“): Neues kommt dazu, in der App Gelöschtes fällt weg (nur Zeilen dieser quelle, letzte 60 Tage). Die Datei im Container liest sie nur.

## Ergänzung 1.9 (2026-11-23, abwärtskompatibel, `vertrag` bleibt 1)

Supersatz und Verbundsatz: Neues optionales Feld `training.zweite_uebung` im Eintrag. Fehlt der Schlüssel, ist es eine einzelne Übung.

```json
{ "uebung": "Bankdrücken", "uebung_quelle": "plan",
  "saetze": [ { "gewicht_kg": 40, "wiederholungen": 10 } ],
  "zweite_uebung": { "art": "supersatz", "uebung": "Seitheben Maschine", "uebung_quelle": "nutzer",
                     "saetze": [ { "gewicht_kg": 2.5, "wiederholungen": 10 } ] } }
```

- `art`: `supersatz` | `verbundsatz`. Es stehen nur bestätigte Sätze drin, ohne bestätigten Satz fehlt das Feld.
- Die Zentrale schreibt beide Übungen mit derselben `eintrag_id` in `training.csv` (je Übung `satz_nr` ab 1) und nennt die Art in `notiz`.
- `ergebnis` beginnt weiter mit dem Katalognamen der ersten Übung, danach ` · <Sätze> · <Art> mit <Katalogname der zweiten Übung> <Sätze>`. Daraus lernt die App, welcher getippte Name zu welcher Katalogübung gehört, und zeigt den echten Namen an. Die Einträge selbst ändert sie dafür nicht.
- Der Wasser-Knopf in der offenen Übung legt einen normalen Text-Eintrag an: `art_vermutung` `getraenk`, Notiz „Wasser 0,5 l“.

## Ergänzung 1.10 (2026-11-23, abwärtskompatibel, `vertrag` bleibt 1)

- `stand.json → training.katalog[]` hat optional `synonyme` (Liste von Schreibweisen aus `plan.json`). Die App zeigt vom Nutzer getippte Namen damit unter dem echten Katalognamen an und schlägt ihn bei der Eingabe vor. Die Einträge selbst bleiben unverändert.

## Ergänzung 1.11 (2026-11-23, abwärtskompatibel, `vertrag` bleibt 1)

- **Übung ohne Foto:** Der Knopf „Übung wählen“ und die AirPods-Sprache legen einen Text-Eintrag an: `"foto": null`, `art_vermutung` `training`, `art_quelle` `nutzer`, `gruppe` gesetzt, Notiz „Übung ohne Foto: <Name>“. Übung und bestätigte Sätze stehen wie immer in `training`. Die Zentrale nimmt sie aus `training`, nicht aus der Notiz.
- **Foto der zweiten Übung:** Nach „Supersatz“/„Verbundsatz“ liegt das nächste Foto in derselben `gruppe`. Es zeigt die Übung aus `training.zweite_uebung` und bekommt keine eigene Zeile in `training.csv`.

## Ergänzung 1.12 (2026-11-23, abwärtskompatibel, `vertrag` bleibt 1)

- Schnellknöpfe auf Sperrbildschirm und Widgets legen normale Text-Einträge an: Wasser wie bisher mit Notiz „Wasser 0,5 l“ (`getraenk`), Kreatin mit Notiz „Kreatin 5 g“ (`art_vermutung: supplement`, `art_quelle: nutzer`, höchstens einmal am Tag). Die Zentrale verbucht das Kreatin in `supplements.csv` und meldet es in `heute.supplements` als genommen, wie bei einem Foto.

## Ergänzung 1.13 (2026-11-23, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Der Polar Loop erkennt Training von selbst und zeichnet den Puls dann als eigene Trainingseinheit auf (ein
Wert je Sekunde); in dieser Zeit legt er keine Rund-um-die-Uhr-Werte ab. Die App liest diese Einheiten mit.

- `band.json → tage[].einheiten` (Liste, leer wenn keine): je Einheit
  `{"von": "2026-11-23T06:00:07+01:00", "min": 155, "puls_mittel": 131, "puls_max": 171}`. `von` = Beginn laut Band,
  `min` = Dauer in Minuten, Pulswerte `null`, wenn das Band keinen gültigen Wert hatte.
- Die App behält einmal gelesene Einheiten, auch wenn das Band sie nach drei Tagen löscht.
- `puls_max` des Tages ist mindestens der höchste `puls_max` seiner Einheiten; `puls_min`/`puls_mittel` kommen weiter
  aus den Fünf-Minuten-Werten der Tageskurve (in die der Puls der Einheiten einfließt).
- Die Zentrale schreibt daraus `band_training.csv` fort (Upsert nach `von`, nichts wird gelöscht).

## Ergänzung 1.14 (2026-11-23, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Das Band liefert auch die Hauttemperatur (alle fünf Minuten, ab Mitternacht) und Schritte je Minute.

- `band.json → tage[].haut_temp` (optional, sonst `null`): Hauttemperatur am Handgelenk in der Nacht, Median in °C
  über die Schlafzeit des Tages (ohne bekannte Nacht 1 bis 6 Uhr). Aussagekräftig ist nur die Abweichung vom eigenen
  Normalwert: Median der bis zu 28 Nächte davor, ab 7 Nächten; ab ±0,5 °C gilt die Nacht als auffällig.
- `tage[].einheiten[]` zusätzlich: `schritte` (Schritte während der Einheit, `null` wenn nicht gelesen),
  `mit_training` (`true`, wenn in die Zeit ein Trainings-Eintrag aus Scotty fällt) und `art`:
  `"training"` bei `mit_training`, sonst `"weg"` ab 30 Schritten je Minute, sonst `"bewegung"`; `null`, solange
  nichts davon bekannt ist.
- Die Zentrale schreibt `haut_temp` nach `band.csv` und `schritte`, `art` nach `band_training.csv`.

## Ergänzung 1.15 (2026-11-23, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Die Sekundenwerte des Pulses liegen nur auf dem Band und werden dort nach drei Tagen gelöscht.

- `Gesundheit/band_sekunden/<Beginn>.json` (schreibt nur die App, einmal je Einheit des Bandes, nie überschrieben):
  `{"von": "2026-11-23T05:50:48+01:00", "sekunden_je_wert": 1, "werte": [104, 105, …]}`; `0` = keine Messung.
  Dateiname = Beginn in Ortszeit ohne Doppelpunkte, z. B. `2026-11-23T05-50-48.json`. Die Datei umfasst die ganze
  Einheit des Bandes (mit Hin- und Heimweg), nicht nur den Trainingsteil.

## Ergänzung 1.16 (2026-11-23, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Puls je Runde im Krafttraining (Sekundenkurve des Bandes, Ergänzung 1.15).

- `training.saetze[]` und `training.zweite_uebung.saetze[]` dürfen `um` tragen: der Zeitpunkt, an dem der Nutzer den Satz in
  der App zum ersten Mal abgehakt hat (`"um": "2026-11-24T06:48:12+01:00"`). Der Schlüssel fehlt bei Sätzen ohne
  bekannte Uhrzeit (alle vor dem 2026-11-24, per Hand nachgetragene). Die Zentrale darf ihn ignorieren.
- Runde = Satz gleicher Nummer beider Übungen eines Supersatzes; ihre Zeit ist das spätere `um`. Die App rechnet je
  Runde aus der Sekundenkurve: Pause (voriges Abhaken bis zum tiefsten Puls), Start (tiefster Puls), Spitze
  (höchster Puls danach, bis 20 s nach dem Abhaken; geglättet über 15 s). Nur Anzeige, nichts davon wird abgelegt.
- Einheiten des Bandes: Gehminuten direkt vor dem Training, deren Puls höchstens 15 unter dem Trainingsmittel liegt,
  zählen als Aufwärmen zum Training (Laufband).

## Ergänzung 1.17 (2026-11-23, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Seite „Analysen“ in der App (Verbrauch, Nächte, Satzpausen, Energie) und der Wochenrückblick.

- `band.json → tage[].training_kcal`, `grund_kcal` (optional, sonst `null`): die Zähler des Bandes für aufgezeichnete
  Trainings und den Grundumsatz, neben `aktive_kcal`. Summe der drei = Tagesverbrauch laut Band (Formelwert).
- `Gesundheit/band_runden.json` (schreibt nur die App): Liste aller gemessenen Runden,
  `{"eintrag_id", "datum", "uebung", "nummer", "pause_sek", "start", "spitze", "wiederholungen", "wiederholungen_zweite"}`.
  Grundlage der Pausen-Analyse über Wochen.
- Die Analysen rechnet die App selbst. Jede nennt, wie viele Daten sie hat und braucht; unterhalb der Schwelle trägt
  sie den Hinweis „noch zu ungenau“ und fließt nirgends ein.

## Ergänzung 1.18 (2026-11-23, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Laufband, Crosstrainer, Dehnen und Ähnliches haben keine Sätze.

- `training.ausdauer` (optional): `{"dauer_min": 10, "tempo_kmh": 9.5, "steigung_prozent": 1}`, jeder Wert darf `null`
  sein. Ist der Schlüssel da, ist die Übung eine ohne Sätze; `saetze` ist dann leer. Die App setzt ihn, wenn der Name
  der Übung zu Ausdauer oder Dehnen gehört (Laufband, Crosstrainer, Ergometer, Rudermaschine, Stepper, Dehnen …).
- Text-Einträge ohne gewählte Art, die nach Ausdauer, Aufwärmen oder Dehnen klingen, tragen `art_vermutung: training`.
- Die Zentrale trägt solche Einträge mit `dauer_min` in `training.csv` ein (ohne `satz_nr`); fehlt die Dauer, darf sie
  sie aus dem Text oder aus `band_training.csv` schätzen.

## Ergänzung 1.19 (2026-11-23, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Trainingstagebuch in der App (Kalender, Supersätze als ein Block, Pulsverlauf je Übung).

- `stand.json → training.einheiten[].uebungen[]` zusätzlich, jeweils `null` wenn unbekannt:
  `uhrzeit` („HH:MM“, früheste Zeile der Übung in `training.csv`), `verbund` (`"supersatz"` | `"verbundsatz"`) und
  `partner` (Name der zweiten Übung, aus der Notiz „Supersatz mit …“ / „Verbundsatz mit …“), `dauer_min` (Übungen
  ohne Sätze).
- Die App fasst zwei Übungen zu einem Block zusammen, sobald eine die andere als Partner nennt. Der Pulsverlauf eines
  Blocks reicht von seiner `uhrzeit` bis zur `uhrzeit` des nächsten Blocks (Sekundenkurve nach 1.15).

## Ergänzung 1.20 (2026-11-23, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Info je Übung in der App (Muskelbild, Hinweise zur Ausführung, typische Fehler).

- `stand.json → training.katalog[]` zusätzlich, alle optional; der Schlüssel fehlt, wenn `plan.json` nichts hinterlegt:
  - `muskeln_haupt`, `muskeln_neben`: Listen aus `brust`, `schultern`, `bizeps`, `trizeps`, `unterarme`, `bauch`,
    `oberer_ruecken`, `lat`, `unterer_ruecken`, `gesaess`, `quadrizeps`, `beinbeuger`, `waden` (die 13 Muskeln der
    Erholungskarte). Ein Muskel steht nur in einer der beiden Listen. Leere Listen heißen ausdrücklich „keine
    Muskeln“ (Dehnen, Laufband).
  - `muskel_hinweis`: ein Satz zu Muskeln, die die Figur nicht zeigt (z. B. Hüftbeuger).
  - `tipps`, `fehler`: je zwei bis vier kurze Sätze.
- Quelle in `plan.json → uebungen_katalog.<Übung>`: `"muskeln": {"haupt": [], "neben": [], "hinweis": ""}`, `"tipps"`,
  `"fehler"`. Die Zentrale lässt unbekannte Muskelschlüssel und leere Texte weg.
- Die App nimmt für Muskelbild, Erholungskarte und Regelmäßigkeit die Angabe des Katalogs. Fehlen beide
  Muskel-Listen, erkennt sie die Muskeln wie bisher am Namen der Übung und sagt das auf der Übungsseite dazu.

## Ergänzung 1.21 (2026-11-23, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Das Muskelbild war an der Schulter und am Oberschenkel zu grob (Rückmeldung aus dem Test).

- `muskeln_haupt` / `muskeln_neben` kennen zusätzlich `schulter_vorn`, `schulter_seite`, `schulter_hinten`,
  `adduktoren` (Oberschenkel innen) und `armbeuger` (Brachialis). Damit sind es 17 Muskeln.
- `schultern` aus 1.20 bleibt gültig und meint alle drei Teile der Schulter. Die Zentrale schreibt seit 1.21 nur
  noch die Teile.

## Ergänzung 1.22 (2026-11-23, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: eigene, selbst gezeichnete Animationen zur Ausführung.

- `stand.json → training.katalog[].film` (optional): Name der Animation, nur Kleinbuchstaben, Ziffern, `-` und `_`
  (z. B. `latzug`). Quelle: `plan.json → uebungen_katalog.<Übung>.film`.
- Die Filme liegen in der App (`Scotty/Ressourcen/Uebungsfilme/<film>.mp4` für dunkel, `<film>-hell.mp4` für hell).
  Fehlt der Schlüssel oder kennt die App den Film nicht, zeigt die Übungsseite den Platzhalter „Animation folgt“.

## Ergänzung 1.23 (2026-11-24, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: eigene Ziele in der App, damit sie auch für andere taugt (z. B. mit dem Ziel Abnehmen).

- **Neu `Profil/profil.json`** (schreibt nur die App, sobald jemand unter „Ich“ Ziele gewählt oder den ersten Start
  gesehen hat): `vertrag`, `geaendert`, `profil` (`name`, `hauptziel` = `aufbauen` | `abnehmen` | `halten`,
  `nebenziele` aus `uebung` | `energie` | `schlaf`, `zieluebung`, `tempo` = `sanft` | `normal`, `groesse_cm`,
  `gewicht_kg`, `geburtsjahr`, `geschlecht` = `weiblich` | `maennlich` | `keine_angabe`, `eigene_werte`,
  `eingerichtet`), `ziele` (dieselben Schlüssel wie `stand.json → ziele`: die Tageswerte, die die App gerade
  anzeigt), `kcal_art` (`mindestens` | `hoechstens` | `bereich`), `herkunft` (`profil` = aus den Zielen abgeleitet,
  `standard` = aus `stand.json` übernommen), `verbrauch_kcal`, `verbrauch_gemessen`, `trainingstage` (1 = Sonntag … 7 =
  Samstag).
- **Wer nichts einstellt, für den ändert sich nichts:** Ohne `hauptziel` gelten weiter `stand.json → ziele`, Kalorien
  als „mindestens“.
- **Mit `hauptziel`** rechnet die App die Tageswerte selbst (`Kern/Profil/ZielRechnung.swift`): Verbrauch gemessen
  (ab 14 Wiegetagen) oder nach Mifflin-St Jeor geschätzt; Aufbauen +275 kcal, Abnehmen −550 kcal (höchstens ein
  Viertel des Verbrauchs, nie unter Grundumsatz bzw. 1.200/1.500 kcal, auch nicht mit eigenem Wert), Halten ±150
  kcal; „sanft“ ist jeweils die Hälfte. Alles Faustwerte.
- Eine eigene KI soll `ziele` und `kcal_art` aus `profil.json` übernehmen, wenn `herkunft` = `profil` ist. Das
  Beispielpaket in `zentrale/` tut das. Optional neu in `stand.json → ziele`: `kcal_art`.
- **Geplant, noch nicht geliefert: `Stand/woche.json`** für den Wochenrückblick als Story (`von`, `bis`, `karten[]`
  mit `art`, `kicker`, `zahl`, `satz`, `text`, `reife`, `saeulen`, `linie`, `reihen`, `betont`; Typen in
  `Kern/Woche/WochenKarten.swift`). Bis dahin baut die App die Karten selbst aus `stand.json` und den Banddaten.

## Ergänzung 1.24 (2026-11-24, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Scotty als Wecker, Stufe 1 (Wecker planen, „vom Wecker oder von selbst aufgewacht“).

- **Neu `Gesundheit/wecker.json`** (schreibt nur die App, nur bei geändertem Inhalt): `vertrag`, `geaendert`,
  `wecker[]` (`id`, `minuten` nach Mitternacht, `tage` mit 1 = Sonntag … 7 = Samstag, leer = einmalig, `an`, `name`,
  `fenster_min` für Stufe 2, bisher immer 0) und `naechte[]` (`datum` des Aufwachens, `aufgewacht`, `weckzeit` oder
  `null`, `art` = `selbst` | `wecker` | `weitergeschlafen`), neueste zuerst, höchstens 60.
- **Regel für `art`** (`Kern/Wecker/Wecker.swift`, beide Grenzen sind Faustwerte): ohne Wecker an dem Tag `selbst`;
  Aufwachen laut Band mehr als 5 Minuten vor der Weckzeit `selbst`; bis 30 Minuten danach `wecker`; später
  `weitergeschlafen`. Eine Nacht wird einmal festgehalten (Aufwachen höchstens 36 Stunden her) und nie neu gerechnet.
- Die Wecker klingeln über AlarmKit als Systemwecker; gestellt werden sie nur bei offener App.
## Ergänzung 1.25 (2026-11-24, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Statusbilder für einen Zeitraffer.

- **Neu Ordner `Statusbilder/`** (schreibt nur die App): je Aufnahme `JJJJ-MM-TT_HHMMSS.jpg` (Ortszeit), Hochformat 3:4,
  längste Kante höchstens 1.800 Pixel, Frontkamera gespiegelt gespeichert. Das sind keine Einträge: Sie liegen nicht in
  `Eingang/`, haben kein JSON und werden nicht ausgewertet. Löscht man ein Bild in der App, verschwindet es auch hier.
- Später soll die Waage bzw. ein zweites iPhone dieselbe Reihe füllen können: gleiches Namensschema, gleicher Ordner.

## Ergänzung 1.26 (2026-11-24, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Laborwerte in der App.

- **Neu `Labor/labor.json`** (schreibt nur die App): Liste der Befunde, je Befund `id`, `datum` (Tag der Abnahme),
  `quelle` (`scan` | `hand`) und `werte[]` mit `kennung` (aus dem Katalog in `Kern/Labor/Labor.swift`, z. B.
  `ferritin`, `tsh`, `vitamin_d`), `wert`, `einheit` und, wenn auf dem Befund vorhanden, `von`/`bis` als
  Referenzbereich. Das Foto des Befunds wird nicht gespeichert.
- Die App ordnet einen Wert gegen den Bereich des Befunds ein; fehlt er, gegen einen üblichen Bereich aus dem Katalog,
  aber nur bei gleicher Einheit. Das ist eine Einordnung, keine Diagnose.
## Ergänzung 1.27 (2026-11-24, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Scotty liest die Körperfettwaage (Renpho MorphoScan R-MSC01) direkt per Bluetooth, ohne Renpho-App.

- **Neu `Waage/messungen.json`** (schreibt nur die App): Liste, älteste zuerst, je Messung `zeit` (ISO 8601, Uhr der
  Waage), `gewicht_kg`, optional `impedanz_20khz` und `impedanz_100khz` (je fünf Werte in Ohm: Rumpf, linker Arm, rechter
  Arm, linkes Bein, rechtes Bein; 0 = nicht gemessen), `koerperfett_waage`, `skelettmuskel_prozent`, `viszeralfett`
  (Werte der Waage für das Gastprofil, das Scotty ihr mit Größe und letztem Gewicht schickt). Scotty rechnet
  keinen eigenen Fettwert aus den Widerständen; die Magermasse ist nur Gewicht ohne den gemeldeten Fettanteil.
- Die R-MSC01 spricht Renphos 55-AA-Protokoll (Dienst 1A10, Befehle an 2A11; am Gerät bestätigt), Aufbau in
  `Kern/Waage/WaagenProtokoll.swift → RenphoProtokoll`.
- Die Rohpakete der Waage zeigt die App nur auf der Waagen-Seite (im Speicher, höchstens 40); eine Datei
  `Waage/roh.txt` gibt es in Scotty nicht.
- In der App gilt je Tag die erste Waagenmessung (morgens) und ersetzt für diesen Tag den Wert aus `stand.json →
  gewicht` (Kachel, Verlauf, Verbrauchsrechnung).
- Je Tag zählt die erste volle Messung (mit Körperwerten), sonst die erste.
- Statusbild: Mit dem Schalter „Waage“ in der Statusbild-Kamera löst Scotty beim Draufsteigen selbst aus und sichert das
  Bild ohne Rückfrage (Bildschirm bleibt dabei an).
## Ergänzung 1.29 (2026-11-29, Spur A, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Andere Uhr über Apple Health (Amazfit über Zepp, Garmin, Apple Watch) statt Polar Loop.

- `stand.json → training.einheiten[].uebungen[]` zusätzlich `quelle` (optional, fehlt sonst): Workout aus Apple Health,
  Quelle im Klartext („Apple Watch“, „Zepp“). Solche Übungen haben keine Sätze, dafür `uhrzeit` und `dauer_min`; der
  Name ist die Art („Laufen“, „Radfahren“, „Krafttraining“ …, zweite gleicher Art am Tag „Laufen (2)“). Gibt es an dem
  Tag schon eine Scotty-Einheit, hängt das Workout daran; sonst eigene Einheit mit der Art als Titel. Der Tag zählt in
  `tage[].trainiert`.
- Regel gegen Dopplung: Workouts mit `sourceRevision.source.bundleIdentifier` beginnend mit `de.jopfattheicher.scotty`
  (App, Watch-App) zählen nie; ebenso keine, in deren Zeitraum ±15 min ein Scotty-Eintrag der Art Training liegt.
- Workouts werden nicht als Eintrag in `Geraet/eintraege/` abgelegt; sie stehen nur im Stand.
- `gesundheit.json → tage[].aktive_kcal`: die aktive Energie aus Health, mindestens aber die Summe der Kalorien
  fremder Workouts des Tages (nie beides addiert).
- Puls im Training, Puls je Runde, Nachtpuls, Schlafphasen: ohne Band bzw. ohne Bandwerte für den Zeitraum nimmt die
  App Apple Health. Diese Werte bleiben im Speicher der App, eine neue Datei gibt es nicht.

## Ergänzung 1.30 (2026-11-29, Spur C, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Scotty schreibt Essen, Getränke, Gewicht und Körperfett nach Apple Health (Schalter „In Apple Health schreiben“
unter Ich › Daten und KI, Standard aus). Keine neue Datei im Ablageort, nichts im Vertrag der Zentrale ändert sich.

- Je Eintrag mit gültiger Auswertung (Revision gleich oder neuer): `HKCorrelation` vom Typ `.food` zur Aufnahmezeit mit
  `dietaryEnergyConsumed`, `dietaryProtein`, `dietaryCarbohydrates`, `dietaryFatTotal`, `dietaryCaffeine` und
  `dietaryWater` (nur aus Getränken unter 5 kcal, in ml). Werte, die fehlen oder 0 sind, werden nicht geschrieben.
- Seit 1.12.2026 (F10) zählt dabei dieselbe Regel wie im Tagesstand (`GeraeteZentrale.gewertet`): die Wertung je
  Eintrag (eine angenommene Rückmeldung geht vor der Auswertung der App), Essen, Getränke und Supplements; doppelte
  Fotos einer Mahlzeit (20 Minuten) werden nicht geschrieben bzw. gelöscht. Ein Rest-Foto hat keine eigene Probe, sein
  (negativer) Wert wird bei der Probe des Tellers abgezogen (`rest_zu`). So stimmen die kcal in Health mit dem Tag in
  Scotty überein.
- Waage: je Messung der letzten 30 Tage `bodyMass` und, wenn die Waage Körperfett meldet, `bodyFatPercentage`. Werte, die
  aus Health stammen, werden nie zurückgeschrieben.
- Sync-Kennungen (`HKMetadataKeySyncIdentifier`, an Korrelation und Proben): `scotty.essen.<eintrag-id>`,
  `scotty.gewicht.<unixsekunden>`, `scotty.koerperfett.<unixsekunden>`; `HKMetadataKeySyncVersion` = Revision des Eintrags
  (bei Änderung ohne neue Revision: letzte Version + 1, Waage: 1). Änderung = alte Fassung löschen, neue schreiben;
  gelöschter Eintrag (oder Auswertung ohne Essen) und von der Waage gelöschte Messung = Löschen per Sync-Kennung.
- Zuletzt Geschriebenes merkt `health-geschrieben.json` im App-Ordner (nicht im Ablageort, nicht im Tresor).

## Ergänzung 1.31 (2026-12-01, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Der Trainingsplan fehlte im Tresor (F11).

- **Neu `Trainingsplan/plan.json`** (schreibt nur die App): der Trainingsplan mit Einheiten, Tagesvorschlägen und den
  für jede Woche gewählten Tagen. Bis 1.12.2026 lag die Datei neben der Ablage; die App zieht sie beim Start einmal um.
  Die Form ist die von `Trainingsplan` in `Kern/Training/Trainingsplan.swift` (Swift-Schlüssel wie im Code, Zeiten
  ISO 8601); sie ist für die Sicherung gedacht, nicht als fester Vertrag für andere Leser.
- Eine Wiederherstellung aus dem Tresor legt die Datei zurück, wenn sie fehlt (wie alle übrigen Dateien der Ablage).

## Ergänzung 1.32 (2026-12-04, abwärtskompatibel, `vertrag` bleibt 1)
Anlass: Uhr-Workouts unter 20 Minuten zählen nicht fürs Muskelbild (Entscheid 4.12.); `dauer_min` ist gerundet, 19:59
stünde dort als 20.

- `stand.json → training.einheiten[].uebungen[]` zusätzlich `dauer_sek` (optional, ganze Sekunden, abgeschnitten): die
  genaue Dauer eines Workouts aus Apple Health (nur Übungen mit `quelle`). `dauer_min` bleibt wie bisher (gerundet,
  für die Anzeige). Fehlt `dauer_sek` (ältere Stände), gilt `dauer_min` × 60.
