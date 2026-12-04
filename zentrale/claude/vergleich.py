#!/usr/bin/env python3
"""Vergleich App gegen Claude (nur am Mac, nie im Tresor, nie in der App).

  vergleich.py zeile --app <Geraet-Auswertung.json | -> --claude <datei.json> [--eintrag-id ID]
                     [--zeit ISO] [--notiz TEXT] [--grund TEXT] [--sicherheit-claude hoch|mittel|niedrig]
                     [--gewogen-kcal N] [--ordner DIR]
      Hängt eine Zeile an <ordner>/vergleich-<JJJJ-MM>.csv (gleicher Eintrag + Revision ersetzt die alte Zeile).
      --claude: eine Rückmeldung (dann --eintrag-id nötig, wenn mehrere Einträge), ein Rückmeldungs-Eintrag
      ({eintrag_id, art, posten}) oder nur eine Liste von Posten.
  vergleich.py bericht --woche JJJJ-Www [--ordner DIR]
      Schreibt <ordner>/vergleich-<JJJJ-Www>.md.
  vergleich.py selbsttest

Ordner Standard: ~/scotty-vergleich. Abweichung = App minus Claude (bzw. minus gewogener Wert).
Nur Standardbibliothek, läuft mit dem System-Python 3.9.
"""
import argparse
import csv
import datetime
import json
import os
import re
import statistics
import sys
import tempfile
from collections import Counter

SPALTEN = [
    "zeit", "eintrag", "revision", "art_app", "art_claude", "art_gleich", "weg_app",
    "app_kcal", "app_eiweiss", "app_kh", "app_fett",
    "claude_kcal", "claude_eiweiss", "claude_kh", "claude_fett",
    "abw_kcal", "abw_prozent", "abw_eiweiss",
    "sicherheit_app", "sicherheit_claude", "quelle_claude",
    "gewogen_kcal", "gewogen_text", "massstab", "grund",
]
BELEG_QUELLEN = {"etikett", "strichcode", "produktliste", "nutzer"}
UNTERGRENZE_KCAL = 50  # darunter zählt der Abstand in kcal, nicht Prozent
TOLERANZ = 20.0
STANDARD_ORDNER = "~/scotty-vergleich"
GEWOGEN = re.compile(r"gewogen\s*:\s*([^\n;]*)", re.IGNORECASE)
KCAL_ZAHL = re.compile(r"(\d+(?:[.,]\d+)?)\s*kcal", re.IGNORECASE)


# ---------- Rechnen ----------

def summe(posten, feld):
    werte = [p.get(feld) for p in posten if isinstance(p.get(feld), (int, float))]
    return round(sum(werte), 1) if werte else None


def werte(posten):
    return {"kcal": summe(posten, "kcal"), "eiweiss": summe(posten, "eiweiss_g"),
            "kh": summe(posten, "kohlenhydrate_g"), "fett": summe(posten, "fett_g")}


def parse_gewogen(notiz):
    """Notiz „gewogen: 412 kcal“ -> (text, kcal oder None)."""
    m = GEWOGEN.search(notiz or "")
    if not m:
        return "", None
    text = m.group(1).strip()
    k = KCAL_ZAHL.search(text)
    return text, (float(k.group(1).replace(",", ".")) if k else None)


def massstab(gewogen_kcal, quellen):
    if gewogen_kcal is not None:
        return "gewogen"
    if quellen and set(quellen) <= BELEG_QUELLEN:
        return "beleg"
    return "nah"


def abweichung(app, ref):
    if app is None or ref is None:
        return None, None
    d = round(app - ref, 1)
    return d, (round(d / ref * 100, 1) if ref else None)


def zahl(s):
    try:
        return float(s)
    except (TypeError, ValueError):
        return None


# ---------- Eingabe ----------

def lade_json(pfad):
    text = sys.stdin.read() if pfad == "-" else open(pfad, encoding="utf-8").read()
    return json.loads(text)


def claude_eintrag(doc, eintrag_id):
    """Zieht {art, posten, eintrag_id} aus Rückmeldung, Eintrag oder Postenliste."""
    if isinstance(doc, list):
        return {"eintrag_id": eintrag_id, "art": None, "posten": doc}
    if "eintraege" in doc:
        liste = doc["eintraege"]
        if eintrag_id:
            liste = [e for e in liste if e.get("eintrag_id") == eintrag_id]
        if len(liste) != 1:
            raise ValueError("--eintrag-id nötig bzw. nicht gefunden (%d Treffer)" % len(liste))
        return liste[0]
    return doc


def zeile_bauen(app, claude, zeit, notiz="", grund="", sicherheit_claude="", gewogen_kcal=None):
    cposten = claude.get("posten") or []
    a, c = werte(app.get("posten") or []), werte(cposten)
    gtext, gk = parse_gewogen(notiz)
    if gewogen_kcal is not None:
        gk = gewogen_kcal
        gtext = gtext or "%g kcal" % gk
    quellen = sorted({p.get("quelle") for p in cposten if p.get("quelle")})
    ms = massstab(gk, quellen)
    ref = gk if gk is not None else c["kcal"]
    dk, dp = abweichung(a["kcal"], ref)
    de, _ = abweichung(a["eiweiss"], c["eiweiss"])
    art_a, art_c = app.get("art"), claude.get("art") or app.get("art")
    return {
        "zeit": zeit, "eintrag": app.get("eintrag_id") or claude.get("eintrag_id"),
        "revision": app.get("revision", ""), "art_app": art_a, "art_claude": art_c,
        "art_gleich": "ja" if art_a == art_c else "nein", "weg_app": app.get("weg", ""),
        "app_kcal": a["kcal"], "app_eiweiss": a["eiweiss"], "app_kh": a["kh"], "app_fett": a["fett"],
        "claude_kcal": c["kcal"], "claude_eiweiss": c["eiweiss"], "claude_kh": c["kh"], "claude_fett": c["fett"],
        "abw_kcal": dk, "abw_prozent": dp, "abw_eiweiss": de,
        "sicherheit_app": app.get("sicherheit", ""), "sicherheit_claude": sicherheit_claude,
        "quelle_claude": ";".join(quellen), "gewogen_kcal": "" if gk is None else gk,
        "gewogen_text": gtext, "massstab": ms, "grund": grund.strip(),
    }


def lese_zeilen(ordner):
    zeilen = []
    if os.path.isdir(ordner):
        for name in sorted(os.listdir(ordner)):
            if re.match(r"^vergleich-\d{4}-\d{2}\.csv$", name):
                with open(os.path.join(ordner, name), encoding="utf-8", newline="") as fh:
                    zeilen.extend(csv.DictReader(fh))
    return zeilen


def schreibe_zeile(ordner, z):
    os.makedirs(ordner, exist_ok=True)
    pfad = os.path.join(ordner, "vergleich-%s.csv" % z["zeit"][:7])
    vorhanden = []
    if os.path.exists(pfad):
        with open(pfad, encoding="utf-8", newline="") as fh:
            vorhanden = list(csv.DictReader(fh))
    # Wiederholter Lauf: gleicher Eintrag und gleiche Revision ersetzt die alte Zeile.
    vorhanden = [r for r in vorhanden if not (r["eintrag"] == str(z["eintrag"]) and r["revision"] == str(z["revision"]))]
    vorhanden.append({k: ("" if z[k] is None else z[k]) for k in SPALTEN})
    with open(pfad, "w", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=SPALTEN)
        w.writeheader()
        w.writerows(vorhanden)
    return pfad


# ---------- Bericht ----------

def iso_woche(zeit):
    d = datetime.datetime.fromisoformat(zeit.replace("Z", "+00:00")).date()
    j, w, _ = d.isocalendar()
    return "%d-W%02d" % (j, w)


def med(xs):
    return statistics.median(xs) if xs else None


def fmt(x, nachkomma=0, vorzeichen=False):
    if x is None:
        return "–"
    return (("{:+.%df}" if vorzeichen else "{:.%df}") % nachkomma).format(x)


def kennzahlen(zeilen):
    """Kennzahlen einer Gruppe. Bezugswert: gewogen, sonst Claude."""
    n = len(zeilen)
    abs_kcal, sign_kcal, abs_ei, prozent = [], [], [], []
    klein = []
    for r in zeilen:
        a, ref = zahl(r["app_kcal"]), zahl(r["gewogen_kcal"]) if r["gewogen_kcal"] else zahl(r["claude_kcal"])
        if a is None or ref is None:
            continue
        d = a - ref
        abs_kcal.append(abs(d))
        sign_kcal.append(d)
        e = zahl(r["abw_eiweiss"])
        if e is not None:
            abs_ei.append(abs(e))
        if ref >= UNTERGRENZE_KCAL:
            prozent.append(abs(d) / ref * 100)
        else:
            klein.append(abs(d))
    innen = sum(1 for p in prozent if p <= TOLERANZ)
    return {"n": n, "n_kcal": len(abs_kcal), "med_abs_kcal": med(abs_kcal), "med_kcal": med(sign_kcal),
            "med_abs_ei": med(abs_ei), "med_prozent": med(prozent), "n_prozent": len(prozent), "innen": innen,
            "n_klein": len(klein), "med_klein": med(klein)}


def zeile_md(name, k):
    anteil = "%d von %d (%d %%)" % (k["innen"], k["n_prozent"], round(100 * k["innen"] / k["n_prozent"])) \
        if k["n_prozent"] else "–"
    klein = "%s kcal (%d)" % (fmt(k["med_klein"]), k["n_klein"]) if k["n_klein"] else "–"
    return "| %s | %d | %s | %s | %s | %s | %s |" % (
        name, k["n"], fmt(k["med_abs_kcal"]), fmt(k["med_kcal"], 0, True), fmt(k["med_abs_ei"], 1), anteil, klein)


KOPF = ("| | Einträge | Median Abstand kcal | Tendenz kcal (App minus Maßstab) | Median Abstand Eiweiß g "
        "| innerhalb ±20 % (ab 50 kcal) | unter 50 kcal: Abstand (Anzahl) |\n|---|---|---|---|---|---|---|")


def bericht(ordner, woche):
    alle = lese_zeilen(ordner)
    zeilen = [r for r in alle if iso_woche(r["zeit"]) == woche]
    out = ["# Vergleich App gegen Claude, %s" % woche, "",
           "Nur für dich am Mac. Abstand = App minus Maßstab. Maßstab ist der gewogene Wert, sonst Claudes Wert.", ""]
    if not zeilen:
        out.append("Keine Einträge in dieser Woche.")
    else:
        art = sum(1 for r in zeilen if r["art_gleich"] == "ja")
        out += ["Einträge: %d, davon gleiche Art erkannt: %d (%d %%)." % (len(zeilen), art, round(100 * art / len(zeilen))), "",
                "## Gesamt", "", KOPF, zeile_md("alle", kennzahlen(zeilen)), "", "## Nach Weg der App", "", KOPF]
        for weg in sorted({r["weg_app"] or "unbekannt" for r in zeilen}):
            out.append(zeile_md(weg, kennzahlen([r for r in zeilen if (r["weg_app"] or "unbekannt") == weg])))
        out += ["", "## Nach Maßstab", "",
                "Hart zuerst: gewogen vor Strichcode/Etikett (Claudes Wert stammt aus einer echten Quelle) vor "
                "„nah an Claude“ (Claudes Wert ist selbst geschätzt).", "", KOPF]
        namen = {"gewogen": "gewogen", "beleg": "Strichcode/Etikett", "nah": "nah an Claude"}
        for ms in ("gewogen", "beleg", "nah"):
            g = [r for r in zeilen if r["massstab"] == ms]
            if g:
                out.append(zeile_md(namen[ms], kennzahlen(g)))
        gw = [r for r in zeilen if r["massstab"] == "gewogen"]
        if gw:
            out += ["", "### Gewogene Mahlzeiten: App und Claude je gegen den gewogenen Wert", "",
                    "| | Median Abstand kcal |", "|---|---|"]
            ak = [abs(zahl(r["app_kcal"]) - zahl(r["gewogen_kcal"])) for r in gw if zahl(r["app_kcal"]) is not None]
            ck = [abs(zahl(r["claude_kcal"]) - zahl(r["gewogen_kcal"])) for r in gw if zahl(r["claude_kcal"]) is not None]
            out += ["| App | %s |" % fmt(med(ak)), "| Claude | %s |" % fmt(med(ck))]
        gruende = Counter(r["grund"] for r in zeilen if r["grund"])
        out += ["", "## Häufigste Gründe für Abweichungen", ""]
        out += ["- %s (%dx)" % (g, c) for g, c in gruende.most_common(5)] or ["- keine Gründe festgehalten"]
        ns = len(zeilen)
        out += ["", "## Wie viel das hergibt", "",
                ("Mit %d Einträgen ist das nur ein erster Eindruck." % ns) if ns < 30 else
                ("%d Einträge: für das Gesamtbild brauchbar, je Weg oft noch dünn." % ns),
                "Je Weg sollten es etwa 20 Einträge sein, bevor man eine Zahl öffentlich nennt, "
                "und gewogene Mahlzeiten sind der einzige echte Beleg."]
    pfad = os.path.join(ordner, "vergleich-%s.md" % woche)
    os.makedirs(ordner, exist_ok=True)
    with open(pfad, "w", encoding="utf-8") as fh:
        fh.write("\n".join(out) + "\n")
    return pfad


# ---------- Selbsttest ----------

def _posten(name, kcal, e, k, f, quelle, menge=100):
    return {"id": name, "name": name, "menge": menge, "einheit": "g", "kcal": kcal, "eiweiss_g": e,
            "kohlenhydrate_g": k, "fett_g": f, "ist_getraenk": False, "quelle": quelle}


def selbsttest():
    fehler = []

    def pruefe(bed, text):
        if not bed:
            fehler.append(text)

    with tempfile.TemporaryDirectory() as t:
        def eintrag(eid, art, weg, app_p, cl_p, zeit, **kw):
            app = {"eintrag_id": eid, "revision": 1, "art": art, "weg": weg, "sicherheit": "mittel", "posten": app_p}
            cl = {"eintrag_id": eid, "art": art, "posten": cl_p}
            return schreibe_zeile(t, zeile_bauen(app, cl, zeit, **kw))

        eintrag("e1", "essen", "bestandteile", [_posten("a", 150, 10, 15, 5, "schaetzung")],
                [_posten("a", 120, 10, 15, 2.5, "schaetzung")], "2026-11-23T12:00:00+01:00", grund="Öl nicht erkannt")
        eintrag("e2", "essen", "strichcode", [_posten("b", 200, 20, 10, 7, "strichcode")],
                [_posten("b", 200, 20, 10, 8, "strichcode")], "2026-11-24T08:00:00+01:00")
        eintrag("e3", "essen", "text", [_posten("c", 600, 25, 80, 17, "schaetzung")],
                [_posten("c", 525, 20, 85, 12, "schaetzung")], "2026-11-24T19:00:00+01:00",
                notiz="Curry, gewogen: 540 kcal", grund="Menge zu groß geschätzt")
        eintrag("e4", "getraenk", "text", [_posten("d", 40, 0, 10, 0, "schaetzung")],
                [_posten("d", 45, 0, 11, 0, "etikett")], "2026-11-25T10:00:00+01:00", grund="Menge zu groß geschätzt")
        # Wiederholung ersetzt statt zu verdoppeln
        eintrag("e1", "essen", "bestandteile", [_posten("a", 150, 10, 15, 5, "schaetzung")],
                [_posten("a", 120, 10, 15, 2.5, "schaetzung")], "2026-11-23T12:00:00+01:00", grund="Öl nicht erkannt")
        # andere Woche (Monatswechsel)
        eintrag("e5", "essen", "etikett", [_posten("x", 100, 5, 10, 4, "etikett")],
                [_posten("x", 100, 5, 10, 4, "etikett")], "2026-12-01T09:00:00+01:00")
        zeilen = lese_zeilen(t)
        pruefe(len(zeilen) == 5, "erwartet 5 Zeilen, da %d" % len(zeilen))
        z3 = [r for r in zeilen if r["eintrag"] == "e3"][0]
        pruefe(z3["massstab"] == "gewogen" and zahl(z3["gewogen_kcal"]) == 540, "gewogen nicht erkannt: %r" % z3)
        pruefe(zahl(z3["abw_kcal"]) == 60, "Abweichung gegen gewogen falsch: %s" % z3["abw_kcal"])
        z1 = [r for r in zeilen if r["eintrag"] == "e1"][0]
        pruefe(zahl(z1["abw_kcal"]) == 30 and zahl(z1["abw_prozent"]) == 25, "e1 Abweichung falsch: %r" % z1)
        pruefe(sorted(os.listdir(t)) == ["vergleich-2026-11.csv", "vergleich-2026-12.csv"], "Monatsdateien: %s" % os.listdir(t))
        pfad = bericht(t, "2026-W48")
        md = open(pfad, encoding="utf-8").read()
        pruefe("Einträge: 4" in md, "Bericht zählt nicht 4 Einträge")
        pruefe("Menge zu groß geschätzt (2x)" in md, "häufigster Grund fehlt")
        pruefe("| App | 60 |" in md and "| Claude | 15 |" in md, "gewogener Vergleich falsch:\n" + md)
        pruefe("unter 50 kcal" in md and "5 kcal (1)" in md, "Kleinmengen falsch")
        pruefe(parse_gewogen("gewogen: 350 g") == ("350 g", None), "gewogen in g")
        pruefe(parse_gewogen("kein Hinweis") == ("", None), "ohne gewogen")
        pruefe(iso_woche("2026-12-01T09:00:00+01:00") == "2026-W49", "ISO-Woche")
    if fehler:
        for f in fehler:
            print("SELBSTTEST FEHLER:", f)
        return 1
    print("Selbsttest OK")
    return 0


# ---------- Aufruf ----------

def main(argv):
    p = argparse.ArgumentParser(description="Vergleich App gegen Claude")
    sub = p.add_subparsers(dest="cmd", required=True)
    gemeinsam = argparse.ArgumentParser(add_help=False)
    gemeinsam.add_argument("--ordner", default=STANDARD_ORDNER)
    z = sub.add_parser("zeile", parents=[gemeinsam])
    z.add_argument("--app", required=True)
    z.add_argument("--claude", required=True)
    z.add_argument("--eintrag-id")
    z.add_argument("--zeit")
    z.add_argument("--notiz", default="")
    z.add_argument("--grund", default="")
    z.add_argument("--sicherheit-claude", default="", choices=["", "hoch", "mittel", "niedrig"])
    z.add_argument("--gewogen-kcal", type=float)
    b = sub.add_parser("bericht", parents=[gemeinsam])
    b.add_argument("--woche", required=True)
    sub.add_parser("selbsttest")
    a = p.parse_args(argv)
    if a.cmd == "selbsttest":
        return selbsttest()
    ordner = os.path.expanduser(a.ordner)
    if a.cmd == "bericht":
        if not re.match(r"^\d{4}-W\d{2}$", a.woche):
            print("Woche im Format JJJJ-Www, z. B. 2026-W48", file=sys.stderr)
            return 2
        print(bericht(ordner, a.woche))
        return 0
    try:
        app = lade_json(a.app)
        claude = claude_eintrag(lade_json(a.claude) if a.claude != "-" else json.load(sys.stdin), a.eintrag_id)
    except (OSError, ValueError) as ex:
        print("FEHLER: %s" % ex, file=sys.stderr)
        return 2
    zeit = a.zeit or app.get("erzeugt") or datetime.datetime.now().astimezone().isoformat(timespec="seconds")
    print(schreibe_zeile(ordner, zeile_bauen(app, claude, zeit, a.notiz, a.grund, a.sicherheit_claude, a.gewogen_kcal)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
