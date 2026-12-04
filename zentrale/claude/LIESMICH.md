# Scotty-Paket für Claude (Mac)

## Was das ist
Mit diesem Paket liest Claude die verschlüsselten Einträge deiner Scotty-App, wertet Essens- und
Getränkefotos selbst aus und schickt der App eine Rückmeldung. Die App wertet auch allein aus. Claude
prüft das nach und hält fest, wie nah die App liegt.

Im Paket:
- `skill/scotty/SKILL.md`: der Claude-Skill "scotty" (Ablauf, Sicherheitsregeln, tiefe Analyse).
- `rueckmeldung_pruefen.py`: prüft eine Rückmeldung, bevor sie in den Tresor geht.
- `vergleich.py`: Vergleichstabelle App gegen Claude und Wochenbericht (nur für dich am Mac).
- `beispieldaten/`: erfundene Daten zum Ausprobieren, ohne etwas Echtes.

## Installieren
1. Skill kopieren: `cp -R skill/scotty ~/.claude/skills/scotty` und die beiden Python-Dateien dazulegen:
   `cp rueckmeldung_pruefen.py vergleich.py ~/.claude/skills/scotty/`.
2. Werkzeug `scotty-tresor` bauen und einrichten (siehe `werkzeuge/scotty-tresor/`). Dann einmal
   `scotty-tresor einrichten`: Es fragt den Schlüssel aus der App ("Zugang für eine eigene KI") und den
   Tresor-Ordner. Der Schlüssel liegt danach im Schlüsselbund des Macs.
3. Optional: Datei mit eigenen Hinweisen (`~/scotty-daten/persoenlich.md`: Vorlieben, Unverträglichkeiten,
   feste Gläser). Claude liest sie zuerst.

## Ein Durchlauf
Sag Claude "Scotty auswerten". Claude schaut mit `scotty-tresor liste` nach neuen Einträgen und wertet
jedes Foto zuerst selbst aus, ohne die Werte der App zu kennen. Erst danach liest es die Auswertung der
App, hält den Unterschied in `~/scotty-vergleich/` fest und schreibt eine Rückmeldung nach `Rueckmeldung/`.
Die App übernimmt sie von selbst oder zeigt sie als Vorschlag, je nach Schalter in der App. Für mehr
Überblick sag "schau dir meine Woche an": Dann gibt es eine tiefe Analyse mit genau einem nächsten Schritt.

Ausprobieren ohne echte Daten: `python3 -I vergleich.py selbsttest` und
`python3 -I rueckmeldung_pruefen.py beispieldaten/Rueckmeldung/2026-03-11-1830.json`.

## Datenschutz
Wer den Schlüssel an Claude gibt, gibt Klartext an Anthropic: Fotos, Essen, Gewicht, Befinden, alles, was
im Tresor liegt, wird beim Auswerten gelesen und verarbeitet. Gib den Schlüssel nur, wenn du das willst.
Du entziehst ihn jederzeit in der App mit "Neuen Schlüssel erzeugen"; der alte Code am Mac ist dann
wertlos. Die Vergleichszahlen bleiben in `~/scotty-vergleich/` auf deinem Mac und kommen weder in den
Tresor noch in die App.
