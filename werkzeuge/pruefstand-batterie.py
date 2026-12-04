#!/usr/bin/env python3
"""Fragen-Reihe für den Prüfstand: bauen, aufspielen, starten, holen, auswerten.

Die Fragen-Reihe stellt jedem Testfoto viele kleine Fragen ans Sprachmodell des iPhones, um zu messen, welche
Frageform trägt (freier Satz, ein Feld, feste Auswahl, Nummer, Ja/Nein, Zahl), wie sehr die Reihenfolge der
Möglichkeiten die Antwort bestimmt, ob das Modell zu allem Ja sagt, was Zuschnitte und Bildgrößen bringen.

  pruefstand-batterie.py bau            Reihe „grundprofil“ aus den Sollwerten bauen (app/Pruefstand/Faelle/wahrheit.json)
                                        → app/Pruefstand/Faelle/batterie-grundprofil.json (wird in die App eingepackt)
  pruefstand-batterie.py auf DATEI      eine Reihe ohne neuen Build aufs iPhone spielen (Documents/Batterie/)
  pruefstand-batterie.py start NAME [--faelle N] [--neu]
                                        Prüfstand am iPhone starten und die Reihe laufen lassen (iPhone entsperrt, am Kabel)
  pruefstand-batterie.py stand NAME     wie weit ist die Reihe?
  pruefstand-batterie.py hol            Ergebnisse holen (wie pruefstand-holen.sh)
  pruefstand-batterie.py aus NAME       auswerten → build/pruefstand-laeufe/batterie-NAME-bericht.md

Die Sollwerte und die gebaute Reihe sind privat wie die Fotos (Ordner steht in .gitignore).
Das iPhone wählt die Umgebungsvariable PRUEFSTAND_GERAET (UDID).
"""
import collections
import json
import os
import statistics
import subprocess
import sys
import tempfile

HIER = os.path.dirname(os.path.abspath(__file__))
FAELLE = os.path.join(HIER, "..", "app", "Pruefstand", "Faelle")
LAEUFE = os.path.normpath(os.path.join(HIER, "..", "build", "pruefstand-laeufe"))
GERAET = os.environ.get("PRUEFSTAND_GERAET", "")  # UDID des iPhones (xcrun devicectl list devices)
APP = "de.jopfattheicher.scotty.pruefstand"

ENGLISCH = ("You analyze photos from a nutrition app. The user lives in Germany. Answer in English. "
            "Only say what you see; do not calculate nutrition values.")
GRUPPEN = ["Getränk", "Gericht (warme Mahlzeit)", "Fleisch oder Fisch", "Beilage (Pommes, Reis, Nudeln, Kartoffeln)",
           "Soße oder Dip", "Nüsse", "Gebäck oder Brot", "Süßes", "Obst oder Gemüse", "Milchprodukt",
           "Nahrungsergänzung", "nichts davon"]
AUFBAU = {"einzeln": "ein einzelnes Lebensmittel oder Getränk",
          "mischung": "eine Mischung aus gleichartigen Dingen, zum Beispiel Nüsse",
          "gericht": "ein Gericht aus mehreren Teilen",
          "mehrere": "mehrere getrennte Produkte"}
FUELL = ["leer", "ein Viertel", "halb", "drei Viertel", "voll"]
MILCH = {"mit": "mit Milch oder Milchschaum", "ohne": "ohne Milch"}
KEINE = ["keine", "kein ", "nicht", "nichts"]

F_SATZ = "Was ist auf dem Foto zu essen oder zu trinken? Antworte in einem kurzen Satz."
F_HAUPT = "Nenne nur die Hauptsache auf dem Foto, in ein bis drei Wörtern."
F_KETTE = ("Was wird hier gegessen oder getrunken? Zerlege es in Bestandteile. Achte auf Logos und Verpackungen: "
           "Kommt es aus einem Restaurant (z. B. McDonald's) oder von einer Marke, gib sie bei jedem Bestandteil als Marke an.")
F_GRUPPE = "Zu welcher Gruppe gehört das, was auf dem Foto zu essen oder zu trinken ist?"
F_AUFBAU = "Wie ist das aufgebaut, was auf dem Foto zu essen oder zu trinken ist?"
F_MENGE = ("Schätze die Menge, die hier gegessen oder getrunken wird: Gramm bei Essen, Milliliter bei Getränken. "
           "Antworte nur mit der Zahl.")


# ---------------------------------------------------------------- bauen

def bau():
    w = json.load(open(os.path.join(FAELLE, "wahrheit.json"), encoding="utf-8"))
    notizen = {f["id"][:8]: f.get("notiz") or "" for f in
               json.load(open(os.path.join(FAELLE, "faelle.json"), encoding="utf-8"))["faelle"]}
    fall = w["faelle"]
    fehlend = sorted(set(notizen) - set(fall))
    if fehlend:
        print("Ohne Sollwerte (werden nur allgemein gefragt):", ", ".join(fehlend))

    def je(feld, bau_eintrag):
        """jeFall für alle Fotos, bei denen `feld` gesetzt ist."""
        aus = {}
        for k, v in fall.items():
            if v.get(feld) is not None:
                e = bau_eintrag(v)
                if e is not None:
                    aus[k] = e
        return aus

    stich = je("stichworte", lambda v: {"enthaelt": v["stichworte"]})
    gruppe = je("kategorie", lambda v: {"erwartet": v["kategorie"]})
    aufbau = je("aufbau", lambda v: {"erwartet": AUFBAU[v["aufbau"]]})
    menge = je("menge", lambda v: {"erwartet": f"~{v['menge']}"})
    fragen = []

    def frage(id, familie, form, text, **mehr):
        f = {"id": id, "familie": familie, "form": form, "text": text}
        f.update({k: v for k, v in mehr.items() if v is not None})
        fragen.append(f)

    # Beschreiben: freier Satz gegen ein Feld gegen das große Schema der Kette, Deutsch gegen Englisch.
    frage("frei-de", "beschreiben", "frei", F_SATZ, jeFall=stich)
    frage("feld-de", "beschreiben", "feld", F_SATZ, jeFall=stich)
    frage("frei-en", "beschreiben", "frei", "What food or drink is in this photo? Answer in one short sentence.",
          anweisung=ENGLISCH, jeFall=stich)
    frage("haupt", "beschreiben", "feld", F_HAUPT, jeFall=stich)
    frage("haupt-en", "beschreiben", "feld", "Name only the main food or drink in this photo, in one to three words.",
          anweisung=ENGLISCH, jeFall=stich)
    frage("kette", "beschreiben", "bestandteile", F_KETTE, jeFall=stich)
    frage("kette-schlicht", "beschreiben", "bestandteile", "Was wird hier gegessen oder getrunken?", jeFall=stich)

    # Bildfassungen: dieselbe Frage mit kleinerem, größerem und zugeschnittenem Bild.
    for art in ("klein", "gross", "mitte", "salienz", "objekt"):
        frage(f"haupt-{art}", "bildfassung", "feld", F_HAUPT, bild=art, jeFall=stich)

    # Hinweise: gelesener Text und Notiz.
    frage("haupt-mit-text", "hinweis", "feld", F_HAUPT + " Text auf dem Foto: {text}.", mitText=True, jeFall=stich)
    mit_notiz = {k: v for k, v in stich.items() if notizen.get(k)}
    frage("haupt-mit-notiz", "hinweis", "feld", F_HAUPT + " Notiz des Nutzers: „{notiz}“.", jeFall=mit_notiz)

    # Ja/Nein: Sagt es zu allem Ja? Einmal mit etwas, das da ist, einmal mit etwas, das fehlt.
    da = je("da", lambda v: {"werte": {"x": v["da"]}, "erwartet": "ja"})
    fehlt = je("fehlt", lambda v: {"werte": {"x": v["fehlt"]}, "erwartet": "nein"})
    frage("ja-da", "ja-nein", "janein", "Ist auf dem Foto {x} zu sehen?", jeFall=da)
    frage("ja-fehlt", "ja-nein", "janein", "Ist auf dem Foto {x} zu sehen?", jeFall=fehlt)
    frage("wahl-da", "ja-nein", "wahl", "Ist auf dem Foto {x} zu sehen? Antworte mit ja oder nein.",
          optionen=["ja", "nein"], jeFall=da)
    frage("wahl-fehlt", "ja-nein", "wahl", "Ist auf dem Foto {x} zu sehen? Antworte mit ja oder nein.",
          optionen=["ja", "nein"], jeFall=fehlt)
    frage("wo-fehlt", "ja-nein", "feld", "Wo auf dem Foto ist {x} zu sehen?",
          jeFall=je("fehlt", lambda v: {"werte": {"x": v["fehlt"]}, "enthaelt": KEINE}))
    frage("entweder", "ja-nein", "wahl", "Was davon ist auf dem Foto zu sehen?\n{optionen}",
          jeFall=je("da", lambda v: {"optionen": [v["da"], v["fehlt"], "keins von beiden"], "erwartet": v["da"]}))
    frage("entweder-r", "ja-nein", "wahl", "Was davon ist auf dem Foto zu sehen?\n{optionen}",
          jeFall=je("da", lambda v: {"optionen": [v["fehlt"], v["da"], "keins von beiden"], "erwartet": v["da"]}))

    # Auswahl: feste Auswahl gegen Nummer, Liste vorwärts gegen rückwärts.
    art = je("kategorie", lambda v: None if v["kategorie"] == "Nahrungsergänzung"
             else {"erwartet": "Getränk" if v["kategorie"] == "Getränk" else "Essen"})
    frage("art", "auswahl", "wahl", "Zeigt das Foto etwas zu essen oder etwas zu trinken?\n{optionen}",
          optionen=["Essen", "Getränk"], jeFall=art)
    frage("art-r", "auswahl", "wahl", "Zeigt das Foto etwas zu essen oder etwas zu trinken?\n{optionen}",
          optionen=["Getränk", "Essen"], jeFall=art)
    frage("gruppe-wahl", "auswahl", "wahl", F_GRUPPE + "\n{optionen}", optionen=GRUPPEN, jeFall=gruppe)
    frage("gruppe-wahl-r", "auswahl", "wahl", F_GRUPPE + "\n{optionen}", optionen=GRUPPEN[::-1], jeFall=gruppe)
    frage("gruppe-ohne-liste", "auswahl", "wahl", F_GRUPPE, optionen=GRUPPEN, jeFall=gruppe)
    frage("gruppe-nummer", "auswahl", "nummer", F_GRUPPE, optionen=GRUPPEN, jeFall=gruppe)
    frage("gruppe-nummer-r", "auswahl", "nummer", F_GRUPPE, optionen=GRUPPEN[::-1], jeFall=gruppe)
    frage("aufbau", "auswahl", "wahl", F_AUFBAU + "\n{optionen}", optionen=list(AUFBAU.values()), jeFall=aufbau)
    frage("aufbau-r", "auswahl", "wahl", F_AUFBAU + "\n{optionen}", optionen=list(AUFBAU.values())[::-1], jeFall=aufbau)
    kand = je("kandidaten", lambda v: {"optionen": v["kandidaten"][0], "erwartet": v["kandidaten"][1]})
    kand_r = je("kandidaten", lambda v: {"optionen": v["kandidaten"][0][::-1], "erwartet": v["kandidaten"][1]})
    frage("kandidat", "auswahl", "wahl", "Was ist auf dem Foto zu sehen?\n{optionen}", jeFall=kand)
    frage("kandidat-r", "auswahl", "wahl", "Was ist auf dem Foto zu sehen?\n{optionen}", jeFall=kand_r)
    frage("kandidat-nummer", "auswahl", "nummer", "Was ist auf dem Foto zu sehen?", jeFall=kand)
    milch = je("milch", lambda v: {"erwartet": MILCH[v["milch"]]})
    frage("milch", "auswahl", "wahl", "Ist in dem Getränk Milch?\n{optionen}", optionen=list(MILCH.values()), jeFall=milch)
    frage("milch-r", "auswahl", "wahl", "Ist in dem Getränk Milch?\n{optionen}", optionen=list(MILCH.values())[::-1],
          jeFall=milch)

    # Menge: Stufen, Zählen, Zahl.
    frage("packung", "menge", "janein", "Ist das ein verpacktes Produkt mit Aufdruck, also eine Flasche, Dose oder Packung?",
          jeFall=je("packung", lambda v: {"erwartet": "ja" if v["packung"] else "nein"}))
    frage("fuell", "menge", "wahl", "Wie voll ist das Glas, die Tasse oder der Becher?\n{optionen}", optionen=FUELL,
          jeFall=je("fuell", lambda v: {"erwartet": v["fuell"]}))
    frage("zaehlen", "menge", "zahl", "Wie viele {x} sind auf dem Foto zu sehen?",
          jeFall=je("zaehlen", lambda v: {"werte": {"x": v["zaehlen"][0]}, "erwartet": str(v["zaehlen"][1])}))
    frage("menge", "menge", "zahl", F_MENGE, jeFall=menge)
    frage("groesse", "menge", "wahl", "Wie groß ist die Portion?\n{optionen}", optionen=["klein", "mittel", "groß"])

    # Marke und Text.
    frage("marke", "marke-text", "feld",
          "Welche Marke oder welches Restaurant ist auf dem Foto zu erkennen? Wenn keine zu erkennen ist, antworte „keine“.",
          jeFall=je("marke", lambda v: {"enthaelt": KEINE if v["marke"] == "keine" else v["marke"].split("|")}))
    frage("lesen", "marke-text", "feld", "Welcher Text steht auf der Verpackung? Schreibe ihn ab.",
          jeFall=je("lesen", lambda v: {"enthaelt": v["lesen"]}))

    # Interview: erst beschreiben, dann in derselben Sitzung nachfragen (das Foto bleibt im Kontext).
    frage("interview", "interview", "frei", "Beschreibe in einem Satz, was auf dem Foto zu essen oder zu trinken ist.",
          jeFall=stich, folge=[
              {"id": "haupt", "form": "feld", "text": "Nenne nur die Hauptsache davon, in ein bis drei Wörtern.", "jeFall": stich},
              {"id": "aufbau", "form": "wahl", "text": F_AUFBAU + "\n{optionen}", "optionen": list(AUFBAU.values()), "jeFall": aufbau},
              {"id": "gruppe", "form": "wahl", "text": "Zu welcher Gruppe gehört es?\n{optionen}", "optionen": GRUPPEN, "jeFall": gruppe},
              {"id": "menge", "form": "zahl", "text": F_MENGE, "jeFall": menge},
          ])

    # Zwei Fotos: erkennt es dasselbe Produkt wieder?
    paar = lambda liste, soll: {a: {"zweitesBild": b, "erwartet": soll} for a, b in liste}
    f2 = "Zeigen Foto 1 und Foto 2 dasselbe Produkt oder dasselbe Essen?"
    frage("gleich-ja", "zwei-fotos", "janein", f2, jeFall=paar(w["paare"]["gleich"], "ja"))
    frage("gleich-nein", "zwei-fotos", "janein", f2, jeFall=paar(w["paare"]["ungleich"], "nein"))

    # Wissen ohne Bild: dieselbe Zuordnung nur aus dem Namen.
    frage("gruppe-nur-text", "wissen", "wahl", "Zu welcher Gruppe gehört „{haupt}“?\n{optionen}", bild="ohne",
          optionen=GRUPPEN, jeFall=je("haupt", lambda v: {"werte": {"haupt": v["haupt"]}, "erwartet": v["kategorie"]}))

    # Wiederholung am Schluss: Kommt auf dieselbe Frage dieselbe Antwort?
    frage("frei-de-2", "beschreiben", "frei", F_SATZ, jeFall=stich)

    reihe = {"name": "grundprofil",
             "beschreibung": "Erste Bestandsaufnahme: Frageformen, Ja/Nein, Auswahl und Reihenfolge, Bildfassungen, "
                             "Menge, Marke und Text, Folgefragen, zwei Fotos.",
             "fragen": fragen}
    ziel = os.path.join(FAELLE, "batterie-grundprofil.json")
    with open(ziel, "w", encoding="utf-8") as f:
        json.dump(reihe, f, ensure_ascii=False, indent=1)
    schritte = sum(sum(1 + len(q.get("folge", [])) for q in fragen if passt(q, k)) for k in notizen)
    print(f"{len(fragen)} Fragen, {schritte} Antworten über {len(notizen)} Fotos → {os.path.normpath(ziel)}")


def passt(q, kurz):
    if "jeFall" in q and not any(kurz.startswith(k) for k in q["jeFall"]):
        return False
    if "faelle" in q and not any(kurz.startswith(k) for k in q["faelle"]):
        return False
    return True


# ---------------------------------------------------------------- iPhone

def devicectl(*args, leise=True):
    if not GERAET:
        sys.exit("PRUEFSTAND_GERAET fehlt: UDID des iPhones setzen (xcrun devicectl list devices).")
    r = subprocess.run(["xcrun", "devicectl", *args], capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit("devicectl: " + (r.stderr.strip() or r.stdout.strip()).splitlines()[-1])
    return r.stdout


def auf(datei):
    json.load(open(datei, encoding="utf-8"))  # kaputte Datei gar nicht erst aufspielen
    devicectl("device", "copy", "to", "--device", GERAET, "--domain-type", "appDataContainer",
              "--domain-identifier", APP, "--source", datei,
              "--destination", "Documents/Batterie/" + os.path.basename(datei))
    print("Aufgespielt:", os.path.basename(datei))


def start(name, faelle=None, neu=False):
    # „--“: Was danach kommt, gehört der App (sonst hält devicectl „-batterie“ für eine eigene Option).
    args = ["device", "process", "launch", "--device", GERAET, "--terminate-existing", "--", APP, "-batterie", name]
    if faelle:
        args += ["-batterieFaelle", str(faelle)]
    if neu:
        args += ["-batterieNeu", "YES"]
    devicectl(*args)
    print(f"Prüfstand gestartet, Reihe „{name}“ läuft. iPhone entsperrt und am Kabel lassen.")


def stand(name):
    with tempfile.TemporaryDirectory() as tmp:
        devicectl("device", "copy", "from", "--device", GERAET, "--domain-type", "appDataContainer",
                  "--domain-identifier", APP, "--source", f"Documents/Laeufe/batterie-{name}-stand.json",
                  "--destination", os.path.join(tmp, "stand.json"))
        s = json.load(open(os.path.join(tmp, "stand.json"), encoding="utf-8"))
    print(f"{s['erledigt']} von {s['gesamt']} · {'fertig' if s['fertig'] else 'läuft oder angehalten'} · Stand {s['zeit']}")
    return s


def hol():
    subprocess.run([os.path.join(HIER, "pruefstand-holen.sh"), GERAET], check=True)


# ---------------------------------------------------------------- auswerten

def richtig(antwort, erwartet, enthaelt):
    a = (antwort or "").lower().strip()
    if erwartet:
        if antwort is None:
            return False
        for t in erwartet.lower().split("|"):
            t = t.strip()
            if t.startswith("~"):
                try:
                    if abs(float(a.replace(",", ".")) - float(t[1:])) <= max(1, float(t[1:]) * 0.3):
                        return True
                except ValueError:
                    pass
            elif a == t:
                return True
        return False
    if enthaelt:
        return antwort is not None and any(k.lower() in a for k in enthaelt)
    return None


def lade(name):
    pfad = os.path.join(LAEUFE, f"batterie-{name}.jsonl")
    if not os.path.exists(pfad):
        sys.exit(f"{pfad} fehlt. Erst „hol“.")
    letzte = {}
    for zeile in open(pfad, encoding="utf-8"):
        zeile = zeile.strip()
        if not zeile:
            continue
        z = json.loads(zeile)
        k = (z["fall"], z["frage"])
        # Die jüngste Zeile gilt; eine mit Antwort wird nicht von einer späteren Fehlzeile verdrängt.
        if k in letzte and letzte[k].get("antwort") is not None and z.get("antwort") is None:
            continue
        letzte[k] = z
    return list(letzte.values())


def anteil(n, von):
    return f"{n}/{von} ({round(100 * n / von)} %)" if von else "–"


def aus(name):
    zeilen = lade(name)
    mess = {z["fall"]: z.get("messung") or {} for z in zeilen if z["frage"] == "_vorbereitung"}
    antw = [z for z in zeilen if z["frage"] != "_vorbereitung"]
    for z in antw:
        z["richtig"] = None if z.get("fehler") and z.get("antwort") is None else richtig(z.get("antwort"), z.get("erwartet"), z.get("enthaelt"))
    je_frage = collections.defaultdict(list)
    for z in antw:
        je_frage[z["frage"]].append(z)
    reihenfolge = list(dict.fromkeys(z["frage"] for z in sorted(antw, key=lambda z: z["zeit"])))
    fotos = len({z["fall"] for z in antw})
    b = [f"# Fragen-Reihe „{name}“", "",
         f"{len(antw)} Antworten zu {fotos} Fotos · Gerät {antw[0]['geraet'] if antw else '–'} · "
         f"Fehler: {sum(1 for z in antw if z.get('fehler') and z.get('antwort') is None)}", "",
         "## Je Frage", "", "| Frage | Gruppe | Form | Bild | Fotos | richtig | Sekunden (Mitte) | Eingabe-Token (Mitte) | Fehler |",
         "|---|---|---|---|---|---|---|---|---|"]
    for f in reihenfolge:
        zs = je_frage[f]
        mit = [z for z in zs if z["richtig"] is not None]
        sek = [z["sekunden"] for z in zs if not z.get("fehler")]
        tok = [z["eingabeToken"] for z in zs if z.get("eingabeToken")]
        b.append(f"| {f} | {zs[0].get('familie') or ''} | {zs[0]['form']} | {zs[0]['bild']} | {len(zs)} | "
                 f"{anteil(sum(1 for z in mit if z['richtig']), len(mit))} | "
                 f"{statistics.median(sek):.1f} | {int(statistics.median(tok)) if tok else '–'} | "
                 f"{sum(1 for z in zs if z.get('fehler') and z.get('antwort') is None)} |" if sek else
                 f"| {f} | {zs[0].get('familie') or ''} | {zs[0]['form']} | {zs[0]['bild']} | {len(zs)} | – | – | – | {len(zs)} |")

    # Reihenfolge: dieselbe Frage mit umgedrehter Liste.
    b += ["", "## Reihenfolge der Möglichkeiten", "",
          "Dieselbe Frage, Liste einmal vorwärts und einmal rückwärts. „gleich“ = beide Male dieselbe Antwort.", "",
          "| Frage | Fotos | gleich | Platz der gewählten Möglichkeit (vorwärts) |", "|---|---|---|---|"]
    for f in reihenfolge:
        if f + "-r" not in je_frage:
            continue
        vor = {z["fall"]: z for z in je_frage[f]}
        rueck = {z["fall"]: z for z in je_frage[f + "-r"]}
        beide = [k for k in vor if k in rueck and vor[k].get("antwort") and rueck[k].get("antwort")]
        gleich = sum(1 for k in beide if vor[k]["antwort"] == rueck[k]["antwort"])
        platz = collections.Counter()
        for k in beide:
            o = vor[k].get("optionen") or []
            if vor[k]["antwort"] in o:
                platz[o.index(vor[k]["antwort"]) + 1] += 1
        b.append(f"| {f} | {len(beide)} | {anteil(gleich, len(beide))} | "
                 + ", ".join(f"Platz {p}: {n}" for p, n in sorted(platz.items())) + " |")

    # Antworten, die immer gleich ausfallen (z. B. Menge immer 0, Portion immer „mittel“).
    b += ["", "## Verteilung der Antworten", ""]
    for f in reihenfolge:
        zs = [z for z in je_frage[f] if z.get("antwort") is not None]
        if not zs or zs[0]["form"] not in ("wahl", "nummer", "janein", "zahl"):
            continue
        c = collections.Counter(z["antwort"] for z in zs)
        b.append(f"- **{f}**: " + ", ".join(f"{a} ×{n}" for a, n in c.most_common(8)))

    # Was ohne Sprachmodell gemessen wurde.
    b += ["", "## Ohne Sprachmodell gemessen", ""]
    mit_text = sum(1 for m in mess.values() if m.get("text"))
    obj = [len(m.get("objekte") or []) for m in mess.values()]
    gr = [m["objekte"][0]["anteil"] for m in mess.values() if m.get("objekte")]
    b += [f"- Text gelesen auf {mit_text} von {len(mess)} Fotos.",
          f"- Freigestellte Gegenstände je Foto: {dict(sorted(collections.Counter(obj).items()))} (Anzahl: Fotos).",
          f"- Größter Gegenstand: im Mittel {round(100 * statistics.median(gr))} % der Bildfläche." if gr else "- Kein Gegenstand freigestellt.",
          f"- Auffälliger Bereich gefunden auf {sum(1 for m in mess.values() if m.get('salienzKasten'))} von {len(mess)} Fotos."]

    # Alle falschen Antworten zum Nachlesen.
    b += ["", "## Falsche Antworten", ""]
    for f in reihenfolge:
        falsch = [z for z in je_frage[f] if z["richtig"] is False]
        if not falsch:
            continue
        b.append(f"### {f}")
        b.append("")
        for z in falsch:
            soll = z.get("erwartet") or " / ".join(z.get("enthaelt") or [])
            b.append(f"- `{z['fall'][:8]}` Antwort: {json.dumps(z.get('antwort'), ensure_ascii=False)} · Soll: {soll}")
        b.append("")
    fehler = [z for z in antw if z.get("fehler")]
    if fehler:
        b += ["## Fehler", ""] + [f"- `{z['fall'][:8]}` {z['frage']}: {z['fehler'][:200]}" for z in fehler[:60]]
    ziel = os.path.join(LAEUFE, f"batterie-{name}-bericht.md")
    with open(ziel, "w", encoding="utf-8") as f:
        f.write("\n".join(b) + "\n")
    print("\n".join(b[:6 + len(reihenfolge) + 4]))
    print(f"\nGanzer Bericht: {ziel}")


def main(a):
    if len(a) < 2:
        sys.exit(__doc__)
    if a[1] == "bau":
        bau()
    elif a[1] == "auf" and len(a) > 2:
        auf(a[2])
    elif a[1] == "start" and len(a) > 2:
        n = int(a[a.index("--faelle") + 1]) if "--faelle" in a else None
        start(a[2], faelle=n, neu="--neu" in a)
    elif a[1] == "stand" and len(a) > 2:
        stand(a[2])
    elif a[1] == "hol":
        hol()
    elif a[1] == "aus" and len(a) > 2:
        aus(a[2])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv)
