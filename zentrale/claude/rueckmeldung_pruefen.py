#!/usr/bin/env python3
"""Prüft eine Rückmeldungs-JSON gegen den Vertrag (app/Kern/Vertrag/GeraetVertrag.swift, `Rueckmeldung`).

Aufruf:  python3 -I rueckmeldung_pruefen.py <datei.json | ->      ("-" = stdin)
Ausgabe: FEHLER-Zeilen (Exit 1) und HINWEIS-Zeilen (Exit 0). Exit 2 = Datei nicht lesbar / kein JSON.
Nur Standardbibliothek. Schreibt nichts.
"""
import datetime
import json
import re
import sys

ARTEN = {"essen", "getraenk", "training", "waage", "supplement", "sonstiges"}
QUELLEN = {"nutzer", "etikett", "strichcode", "produktliste", "tabelle", "schaetzung"}
ZEIT = re.compile(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(Z|[+-]\d{2}:\d{2})$")
DATUM = re.compile(r"^\d{4}-\d{2}-\d{2}$")
ZAHLFELDER = ("menge", "kcal", "eiweiss_g", "kohlenhydrate_g", "fett_g", "koffein_mg")


def ist_zahl(x):
    return isinstance(x, (int, float)) and not isinstance(x, bool)


def pruefe(doc):
    """Gibt (fehler, hinweise) zurück."""
    f, h = [], []
    if not isinstance(doc, dict):
        return ["Wurzel ist kein Objekt"], h
    if doc.get("vertrag") != 1 or isinstance(doc.get("vertrag"), bool):
        f.append("vertrag muss die Zahl 1 sein")
    e = doc.get("erzeugt")
    if not isinstance(e, str) or not ZEIT.match(e):
        f.append("erzeugt: ISO-8601 mit Zeitzone und ohne Sekundenbruchteile nötig, z. B. 2026-11-26T18:30:00+01:00")
    if not isinstance(doc.get("quelle"), str) or not doc.get("quelle", "").strip():
        f.append("quelle fehlt (Text, z. B. \"Claude\")")
    elif doc["quelle"] != "Claude":
        h.append("quelle ist nicht \"Claude\" (%s)" % doc["quelle"])
    if "scotty_notiz" in doc and doc["scotty_notiz"] is not None:
        if not isinstance(doc["scotty_notiz"], str) or not doc["scotty_notiz"].strip():
            f.append("scotty_notiz muss ein nicht leerer Text sein (oder weglassen)")
        elif len(doc["scotty_notiz"]) > 300:
            h.append("scotty_notiz ist lang (%d Zeichen), besser ein Satz" % len(doc["scotty_notiz"]))
        if not doc.get("datum"):
            f.append("scotty_notiz braucht datum (JJJJ-MM-TT)")
    if doc.get("datum") is not None:
        d = doc["datum"]
        try:
            if not isinstance(d, str) or not DATUM.match(d):
                raise ValueError
            datetime.date(int(d[:4]), int(d[5:7]), int(d[8:10]))
        except ValueError:
            f.append("datum muss ein echtes Datum JJJJ-MM-TT sein")
    ein = doc.get("eintraege")
    if not isinstance(ein, list):
        f.append("eintraege muss eine Liste sein")
        return f, h
    if not ein and not doc.get("scotty_notiz"):
        f.append("eintraege ist leer und es gibt keine scotty_notiz: nichts zu melden")
    ids = set()
    for i, eintrag in enumerate(ein):
        p = "eintraege[%d]" % i
        if not isinstance(eintrag, dict):
            f.append("%s ist kein Objekt" % p)
            continue
        eid = eintrag.get("eintrag_id")
        if not isinstance(eid, str) or not eid.strip():
            f.append("%s: eintrag_id fehlt" % p)
        elif eid in ids:
            f.append("%s: eintrag_id %s doppelt" % (p, eid))
        else:
            ids.add(eid)
            if eid != eid.lower():
                h.append("%s: eintrag_id sollte klein geschrieben sein" % p)
        rev = eintrag.get("revision")
        if rev is not None and (not isinstance(rev, int) or isinstance(rev, bool) or rev < 1):
            f.append("%s: revision muss eine ganze Zahl >= 1 sein (oder weglassen)" % p)
        art = eintrag.get("art")
        if art is not None and art not in ARTEN:
            f.append("%s: art \"%s\" unbekannt, erlaubt: %s" % (p, art, ", ".join(sorted(ARTEN))))
        erg = eintrag.get("ergebnis")
        if erg is not None and (not isinstance(erg, str) or not erg.strip()):
            f.append("%s: ergebnis muss ein nicht leerer Text sein (oder weglassen)" % p)
        posten = eintrag.get("posten")
        if posten is not None and not isinstance(posten, list):
            f.append("%s: posten muss eine Liste sein" % p)
            posten = None
        if art is None and posten is None and erg is None:
            f.append("%s: weder art noch posten noch ergebnis, der Eintrag sagt nichts" % p)
        if posten is not None and art in ("training", "waage", "sonstiges"):
            h.append("%s: posten bei art %s ist ungewöhnlich" % (p, art))
        if posten is not None and art in ("essen", "getraenk", "supplement") and not posten:
            f.append("%s: leere posten-Liste bei art %s" % (p, art))
        if art in ("essen", "getraenk") and isinstance(erg, str) and "Quelle:" not in erg:
            h.append("%s: ergebnis sollte mit \" · Quelle: <woher>\" enden" % p)
        for j, po in enumerate(posten or []):
            pruefe_posten(po, "%s.posten[%d]" % (p, j), f, h)
    return f, h


def pruefe_posten(po, p, f, h):
    if not isinstance(po, dict):
        f.append("%s ist kein Objekt" % p)
        return
    for k in ("id", "name", "einheit"):
        if not isinstance(po.get(k), str) or not po.get(k, "").strip():
            f.append("%s: %s fehlt (Text)" % (p, k))
    if not isinstance(po.get("ist_getraenk"), bool):
        f.append("%s: ist_getraenk fehlt (true/false)" % p)
    if po.get("quelle") not in QUELLEN:
        f.append("%s: quelle \"%s\" unbekannt, erlaubt: %s" % (p, po.get("quelle"), ", ".join(sorted(QUELLEN))))
    for k in ZAHLFELDER:
        v = po.get(k)
        if v is None:
            continue
        if not ist_zahl(v):
            f.append("%s: %s muss eine Zahl sein (oder weglassen)" % (p, k))
        elif v < 0:
            f.append("%s: %s ist negativ" % (p, k))
    if po.get("kcal") is None:
        h.append("%s: kcal fehlt" % p)
        return
    z = [po.get(k) for k in ("kcal", "eiweiss_g", "kohlenhydrate_g", "fett_g")]
    if not all(ist_zahl(x) and x >= 0 for x in z):
        return
    kcal, e, k, fe = z
    menge = po.get("menge")
    if ist_zahl(menge) and menge > 0 and po.get("einheit") in ("g", "ml"):
        if kcal > 9.5 * menge:
            f.append("%s: %s kcal bei %s %s ist physikalisch unmöglich (max. ~9 kcal je g)"
                     % (p, kcal, menge, po["einheit"]))
        if e + k + fe > menge * 1.02 + 1:
            f.append("%s: Makros (%.0f g) wiegen mehr als die Menge (%s %s)" % (p, e + k + fe, menge, po["einheit"]))
    if kcal > 4000:
        f.append("%s: %s kcal in einem Posten, das ist unplausibel" % (p, kcal))
    rechnung = 4 * e + 4 * k + 9 * fe
    # Alkohol, Ballaststoffe und Zuckeralkohole machen kleine Abweichungen normal: ±25 %, mindestens 15 kcal.
    spielraum = max(0.25 * max(kcal, rechnung), 15)
    if abs(kcal - rechnung) > spielraum:
        f.append("%s (%s): kcal %.0f passt nicht zu 4E+4K+9F = %.0f (erlaubt ±%.0f)"
                 % (p, po.get("name"), kcal, rechnung, spielraum))


def main(argv):
    if len(argv) != 2:
        print(__doc__.strip().splitlines()[2], file=sys.stderr)
        return 2
    try:
        text = sys.stdin.read() if argv[1] == "-" else open(argv[1], encoding="utf-8").read()
        doc = json.loads(text)
    except (OSError, ValueError) as ex:
        print("FEHLER: nicht lesbar: %s" % ex)
        return 2
    f, h = pruefe(doc)
    for x in f:
        print("FEHLER: " + x)
    for x in h:
        print("HINWEIS: " + x)
    if f:
        print("%d Fehler. Nicht schreiben." % len(f))
        return 1
    print("OK (%d Einträge, %d Hinweise)" % (len(doc.get("eintraege", [])), len(h)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
