#!/usr/bin/env python3
"""Aus der BLS-Datei eine kleine Tabelle ziehen: Code, Name (de/en), kcal, Eiweiß, Fett, Kohlenhydrate, Zucker,
Ballaststoffe, Salz, Alkohol, Koffein je 100 g. Aufruf: python3 -I kurz.py BLS.xlsx ZIEL.json
Quelle: Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS), Version 4.0. CC BY 4.0.
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lesen  # noqa: E402

WERTE = {"kcal": "ENERCC ", "eiweiss": "PROT625 ", "fett": "FAT ", "kh": "CHO ", "ballast": "FIBT ", "alkohol": "ALC ",
         "zucker": "SUGAR ", "salz": "NACL ", "koffein": "CAFFN "}


def zahl(x):
    try:
        return round(float(x), 2)
    except (TypeError, ValueError):
        return None


def main(quelle, ziel):
    aus, spalten = [], {}
    for n, z in enumerate(lesen.zeilen(quelle)):
        if n == 0:
            for k, anfang in WERTE.items():
                spalten[k] = next((i for i, t in enumerate(z) if t.startswith(anfang) and "[" in t), None)
            fehlt = [k for k, i in spalten.items() if i is None]
            if fehlt:
                print("Spalte nicht gefunden:", fehlt, "| Kandidaten:", [t for t in z if any(w in t for w in ("ucker", "Salz", "offein"))][:8])
            continue
        if len(z) < 7 or not z[0]:
            continue
        e = {"code": z[0], "name": z[1], "en": z[2]}
        for k, i in spalten.items():
            if i is not None and i < len(z):
                e[k] = zahl(z[i])
        aus.append(e)
    with open(ziel, "w", encoding="utf-8") as f:
        json.dump({"quelle": "Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS), Version 4.0 — Deutsche "
                             "Nährstoffdatenbank. Karlsruhe. DOI: 10.25826/Data20251217-134202-0 (CC BY 4.0)",
                   "eintraege": aus}, f, ensure_ascii=False)
    print(len(aus), "Lebensmittel →", ziel)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
