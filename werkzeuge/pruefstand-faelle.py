#!/usr/bin/env python3
"""Testfälle für den Prüfstand einpacken.

Kopiert die Essens- und Getränkefotos der genannten Tage aus einem Ablageordner der App nach
`app/Pruefstand/Faelle/` und schreibt `faelle.json` dazu: Uhrzeit, Notiz, den Maßstab (z. B. gewogene oder von
einer starken KI ausgewertete Werte) und das bisherige Ergebnis der App. Nur lesen, an den Quellen wird nichts
geändert. Die Fotos sind privat und stehen in `.gitignore`.

Aufruf:  pruefstand-faelle.py --quelle ORDNER [--massstab ORDNER] [JJJJ-MM-TT ...]
         (ohne Tage: heute und die zwei Tage davor)

  --quelle    Ablageordner mit `Eingang/` (Einträge und Fotos) und `Geraet/eintraege/` (Ergebnis der App),
              z. B. ein entschlüsselter Tresor.
  --massstab  Ordner mit `eintraege.csv`/`getraenke.csv` (Spalten `eintrag_id`, `beschreibung` bzw. `getraenk`,
              `kcal`) und optional `vergleich/referenz-*.csv`. Ohne Angabe bleibt der Maßstab leer.
"""
import argparse
import csv
import datetime
import glob
import json
import os
import shutil
import sys

ZIEL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "app", "Pruefstand", "Faelle")


def zahl(x):
    try:
        return float(str(x).replace(",", "."))
    except (TypeError, ValueError):
        return None


def massstab_zeilen(ordner):
    """eintrag_id → Liste (Beschreibung, kcal) aus den Tabellen des Maßstabs und den Referenzdateien."""
    # Essen und Getränke mit Kalorien stehen in eintraege.csv; Getränke ohne (Wasser) nur in getraenke.csv.
    # Darum getrennt sammeln: Gibt es Zeilen aus eintraege.csv, gelten nur die.
    essen, trinken = {}, {}

    def merke(datei, z):
        i = (z.get("eintrag_id") or "").strip().lower()
        if not i:
            return
        ziel = trinken if datei == "getraenke.csv" else essen
        paar = (z.get("beschreibung") or z.get("getraenk") or "", zahl(z.get("kcal")))
        if paar not in ziel.setdefault(i, []):
            ziel[i].append(paar)

    for name in ("eintraege.csv", "getraenke.csv"):
        pfad = os.path.join(ordner, name)
        if not os.path.exists(pfad):
            continue
        with open(pfad, newline="", encoding="utf-8") as f:
            for z in csv.DictReader(f):
                merke(name, z)
    # Referenz für Tage, deren Zeilen zum Testen aus den Tabellen genommen wurden (erste Spalte = Dateiname).
    for pfad in sorted(glob.glob(os.path.join(ordner, "vergleich", "referenz-*.csv"))):
        kopf = {}
        with open(pfad, newline="", encoding="utf-8") as f:
            for zeile in csv.reader(f):
                if not zeile:
                    continue
                datei, rest = zeile[0], zeile[1:]
                if rest and rest[0] == "datum":
                    kopf[datei] = rest
                    continue
                merke(datei, dict(zip(kopf.get(datei, []), rest)))
    return {**trinken, **essen}


def app_ergebnis(quelle, eintrag_id):
    pfad = os.path.join(quelle, "Geraet", "eintraege", f"{eintrag_id}.json")
    if not os.path.exists(pfad):
        return None
    try:
        a = json.load(open(pfad, encoding="utf-8"))
    except (OSError, ValueError):
        return None
    posten = a.get("posten") or []
    if not posten:
        return None
    kcal = [p["kcal"] for p in posten if p.get("kcal") is not None]
    return {"text": ", ".join(p.get("name", "?") for p in posten), "kcal": sum(kcal) if kcal else None,
            "fassung": a.get("modell", "")}


def main(argv):
    ap = argparse.ArgumentParser(description="Testfälle für den Prüfstand einpacken.")
    ap.add_argument("--quelle", required=True, help="Ablageordner mit Eingang/ und Geraet/eintraege/")
    ap.add_argument("--massstab", help="Ordner mit eintraege.csv/getraenke.csv (optional)")
    ap.add_argument("tage", nargs="*", help="Tage als JJJJ-MM-TT")
    args = ap.parse_args(argv[1:])
    quelle = os.path.expanduser(args.quelle)
    tage = args.tage
    if not tage:
        heute = datetime.date.today()
        tage = [(heute - datetime.timedelta(days=n)).isoformat() for n in (2, 1, 0)]
    massstab = massstab_zeilen(os.path.expanduser(args.massstab)) if args.massstab else {}
    os.makedirs(ZIEL, exist_ok=True)
    for alt in glob.glob(os.path.join(ZIEL, "*.jpg")):
        os.remove(alt)
    faelle = []
    for pfad in glob.glob(os.path.join(quelle, "Eingang", "*.json")):
        try:
            e = json.load(open(pfad, encoding="utf-8"))
        except (OSError, ValueError):
            continue
        if e.get("geloescht") or not e.get("foto") or e.get("art_vermutung") not in ("essen", "getraenk"):
            continue
        if e.get("aufgenommen", "")[:10] not in tage:
            continue
        foto = os.path.join(quelle, "Eingang", e["foto"])
        if not os.path.exists(foto):
            print("Foto fehlt:", e["foto"])
            continue
        shutil.copyfile(foto, os.path.join(ZIEL, f"{e['id']}.jpg"))
        fall = {"id": e["id"], "zeit": e["aufgenommen"], "art": e["art_vermutung"], "notiz": e.get("notiz") or ""}
        zeilen = massstab.get(e["id"].lower())
        if zeilen:
            kcal = [k for _, k in zeilen if k is not None]
            fall["claude"] = {"text": " + ".join(t for t, _ in zeilen), "kcal": sum(kcal) if kcal else None}
        app = app_ergebnis(quelle, e["id"])
        if app:
            fall["app"] = app
        faelle.append(fall)
    faelle.sort(key=lambda f: f["zeit"])
    with open(os.path.join(ZIEL, "faelle.json"), "w", encoding="utf-8") as f:
        json.dump({"erzeugt": datetime.datetime.now().astimezone().isoformat(timespec="seconds"), "faelle": faelle},
                  f, ensure_ascii=False, indent=1)
    ohne = sum(1 for f in faelle if "claude" not in f)
    print(f"{len(faelle)} Fälle aus {', '.join(tage)} nach {os.path.normpath(ZIEL)} ({ohne} ohne Maßstab)")


if __name__ == "__main__":
    main(sys.argv)
