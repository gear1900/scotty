#!/usr/bin/env python3
"""Die kleine BLS-Tabelle für die App schreiben (`app/Kern/Ernaehrung/BLS.json`): je Eintrag Code, Name, kcal,
Eiweiß, Fett, Kohlenhydrate je 100 g. Aufruf: python3 -I app.py bls-kurz.json ZIEL.json
Quelle und Lizenz stehen in der Datei und müssen in der App genannt werden (CC BY 4.0).
"""
import json
import sys

d = json.load(open(sys.argv[1], encoding="utf-8"))
aus = [{"c": e["code"], "n": e["name"], "k": e["kcal"], "e": e.get("eiweiss") or 0, "f": e.get("fett") or 0,
        "h": e.get("kh") or 0} for e in d["eintraege"] if e.get("kcal") is not None and e.get("name")]
with open(sys.argv[2], "w", encoding="utf-8") as f:
    json.dump({"quelle": d["quelle"], "eintraege": aus}, f, ensure_ascii=False, separators=(",", ":"))
print(len(aus), "Einträge")
