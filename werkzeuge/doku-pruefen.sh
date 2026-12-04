#!/bin/bash
# Doku-Wächter: hält CLAUDE.md und docs/ ehrlich gegenüber dem Code.
#   1. CLAUDE.md hat höchstens 150 Zeilen.
#   2. Jeder Pfad in Backticks in CLAUDE.md, docs/FUNKTIONEN.md, docs/FEHLER.md existiert (relativ zu Repo, app/,
#      app/Kern/ oder app/Scotty/, .swift darf fehlen) oder ist per .gitignore lokal. Pfade außerhalb des Repos
#      (Gerät, GitHub) ohne Backticks.
#   3. Jede Datei unter app/Kern steht in docs/FUNKTIONEN.md.
#   4. Jeder Verweis F<n>/B<n>/X<n> in FUNKTIONEN.md steht in FEHLER.md.
#   5. Grenze: Kern importiert kein SwiftUI/UIKit/ActivityKit/WidgetKit/AppIntents/AlarmKit, nennt keine Typen aus
#      app/Scotty und keine Typen der Erweiterungen aus app/Geteilt* (Live-Aktivität, Widgets, Intents, Wecker),
#      und benutzt kein Mitglied, das nur eine Erweiterung in app/Scotty an einen Kern-Typ hängt (Fall `Einheit.tag`).
#      Keine Ausnahmen (B9 behoben). Was Kern von der App braucht, läuft über Protokolle im Kern.
#   Im öffentlichen Export (werkzeuge/veroeffentlichen.sh) fehlen docs/FUNKTIONEN.md und docs/FEHLER.md: Dann prüft
#   der Wächter CLAUDE.md, die Grenze und den Speicherweg, die Punkte zu den fehlenden Dateien entfallen.
#   6. Ein Speicherweg (B8): auf die Platte schreibt nur Kern/Speicher/Dateien.swift, JSON-Kodierer baut nur
#      Kern/Speicher/JSONFormat.swift. Ausnahmen: Erweiterungen ohne Kern (SPEICHER_AUSNAHMEN), Tests, Mac-Skripte.
# Aufruf aus dem Repo: werkzeuge/doku-pruefen.sh   (Exit 0 = alles gut)
set -euo pipefail
cd "$(dirname "$0")/.."
exec python3 -I - "$PWD" <<'PY'
import os, re, sys

wurzel = sys.argv[1]
os.chdir(wurzel)
fehler = []

def lies(p):
    with open(p, encoding="utf-8") as f:
        return f.read()

# 1. Länge
n = lies("CLAUDE.md").count("\n")
if n > 150:
    fehler.append(f"CLAUDE.md hat {n} Zeilen (höchstens 150)")
print(f"{'ok ' if n <= 150 else 'ROT'} CLAUDE.md: {n} Zeilen")

# 2. Pfade (lokale Dateien, die .gitignore ausschließt, z. B. app/Konfiguration/lokal.xcconfig, zählen als vorhanden:
#    in einem frischen Arbeitsbaum fehlen sie absichtlich). Ohne eigenes Git (Export) liest ein leeres Hilfs-Repo die
#    .gitignore des Ordners.
import subprocess, tempfile
basen = ["", "app/", "app/Kern/", "app/Scotty/"]
eigenes_git = subprocess.run(["git", "rev-parse", "--show-toplevel"], cwd=wurzel, capture_output=True,
                             text=True).stdout.strip() == os.path.realpath(wurzel)
if eigenes_git:
    git_ignoriert = ["git"]
else:
    import atexit, shutil
    hilfe = tempfile.mkdtemp()
    atexit.register(shutil.rmtree, hilfe, True)
    subprocess.run(["git", "init", "-q", "--bare", os.path.join(hilfe, "git")], check=True)
    git_ignoriert = ["git", "-c", "core.excludesFile=/dev/null", "--git-dir=" + os.path.join(hilfe, "git"),
                     "--work-tree=" + wurzel]
def gibt_es(p):
    for b in basen:
        for s in ("", ".swift"):
            if os.path.exists(b + p + s):
                return True
    return subprocess.run(git_ignoriert + ["check-ignore", "-q", "--no-index", p], cwd=wurzel).returncode == 0

alle_docs = ["CLAUDE.md", "docs/FUNKTIONEN.md", "docs/FEHLER.md"]
dateien = [d for d in alle_docs if os.path.exists(d)]
for d in sorted(set(alle_docs) - set(dateien)):
    print(f"–   {d} fehlt (öffentlicher Export): Punkte dazu entfallen")
fehlend = []
for d in dateien:
    for m in re.finditer(r"`([^`\n]+)`", lies(d)):
        t = m.group(1).strip()
        if "/" not in t or " " in t or t.startswith(("-", "http", "~", "/")) or any(c in t for c in "*<>…{}=|"):
            continue
        t = re.sub(r"(:\d+([–-]\d+)?(, ?\d+)*)$", "", t)      # Zeilenangaben
        t = re.sub(r"\.swift$", "", t)
        if not gibt_es(t):
            fehlend.append(f"{d}: `{t}`")
if fehlend:
    fehler += [f"Pfad fehlt: {x}" for x in fehlend]
print(f"{'ok ' if not fehlend else 'ROT'} Pfade: {len(fehlend)} fehlen")
for x in fehlend:
    print("    " + x)

# 3. Kern-Abdeckung
funk = lies("docs/FUNKTIONEN.md") if os.path.exists("docs/FUNKTIONEN.md") else None
ohne = []
for ordner, _, namen in os.walk("app/Kern" if funk is not None else "/nichts"):
    for name in namen:
        if name.endswith(".swift") and name[:-6] not in funk:
            ohne.append(os.path.join(ordner, name))
if ohne:
    fehler += [f"nicht in FUNKTIONEN.md: {x}" for x in sorted(ohne)]
if funk is not None:
    print(f"{'ok ' if not ohne else 'ROT'} Kern-Dateien in FUNKTIONEN.md: {len(ohne)} fehlen")
for x in sorted(ohne):
    print("    " + x)

# 4. Fehler-Verweise
if funk is not None and os.path.exists("docs/FEHLER.md"):
    liste = set(re.findall(r"^\| ([FBX]\d+) \|", lies("docs/FEHLER.md"), re.M))
    verweise = set(re.findall(r"\b([FBX]\d+)\b", funk))
    tot = sorted(verweise - liste)
    if tot:
        fehler += [f"Verweis ohne Eintrag in FEHLER.md: {x}" for x in tot]
    print(f"{'ok ' if not tot else 'ROT'} Verweise auf FEHLER.md: {len(tot)} ohne Eintrag {' '.join(tot)}")

# 5. Grenze Kern → App
def ohne_kommentare(text):
    text = re.sub(r'"""[\s\S]*?"""', '""', text)
    text = re.sub(r'"(?:\\.|[^"\\\n])*"', '""', text)
    text = re.sub(r"/\*[\s\S]*?\*/", "", text)
    return re.sub(r"//[^\n]*", "", text)

def swift_dateien(*ordner):
    for wurzel_ in ordner:
        for o, _, namen in os.walk(wurzel_):
            for name in sorted(namen):
                if name.endswith(".swift"):
                    yield os.path.join(o, name)

# Nur Typen auf oberster Ebene (Zeilenanfang), verschachtelte wie `AirPodsTrainer.Zustand` zählen nicht.
KOPF = r"^(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|internal|private|fileprivate|final|nonisolated)\s+)*(?:class|struct|enum|protocol|actor)\s+([A-Z]\w+)"
app_typen = set()
for p in swift_dateien("app/Scotty"):
    app_typen |= set(re.findall(KOPF, lies(p), re.M))
# Typen der Erweiterungen (Live-Aktivität, Widgets, Intents, Wecker), die in app/Geteilt* liegen: auch sie kennt Kern
# nicht (B9: `TrainingsKarteAttribute`). Geteilte Datenformate wie `WidgetStand` bleiben erlaubt.
SYSTEM = r"ActivityAttributes|AppIntent|LiveActivityIntent|CameraCaptureIntent|AlarmMetadata|Widget|WidgetBundle|ControlWidget|View"
for p in swift_dateien("app/Geteilt", "app/GeteiltWidgets", "app/GeteiltUhr"):
    app_typen |= set(re.findall(KOPF + r"\s*:[^{]*\b(?:" + SYSTEM + r")\b", lies(p), re.M))
kern_typen = set()
for p in swift_dateien("app/Kern"):
    # in Kern auch verschachtelte Typen: gleichnamige Typen in Kern sind kein Grenzverstoß
    kern_typen |= set(re.findall(KOPF.replace("^", "^\\s*"), lies(p), re.M))
app_typen -= kern_typen

# Mitglieder je Typ, mit vollem Namen (`Reihenfolge.Einheit` ist nicht `Einheit`). Gezählt wird, was im Block auf
# oberster Ebene steht; Rümpfe von Funktionen und verschachtelte Typen nicht.
DEKL = re.compile(r"\b(class|struct|enum|protocol|actor|extension)\s+([A-Z][\w.]*)")
MITGLIED = re.compile(r"\b(func|var|let|case)\s+`?([A-Za-z_]\w*)")

def block_ende(text, auf):
    tiefe = 0
    for j in range(auf, len(text)):
        if text[j] == "{":
            tiefe += 1
        elif text[j] == "}":
            tiefe -= 1
            if tiefe == 0:
                return j
    return len(text)

def oberste_ebene(rumpf):
    flach, tiefe = [], 0
    for z in rumpf:
        if z == "{":
            tiefe += 1
        elif z == "}":
            tiefe -= 1
        elif tiefe == 0:
            flach.append(z)
    return "".join(flach)

def typ_bloecke(text):
    """[(voller Name, ist Erweiterung, Mitglieder {name: statisch})] einer Datei (ohne Kommentare)."""
    roh = []
    for m in DEKL.finditer(text):
        auf = text.find("{", m.end())
        kopf = text[m.end():auf]
        if auf < 0 or len(kopf) > 400 or any(z in kopf for z in "{};"):
            continue
        roh.append((m.start(), auf, block_ende(text, auf), m.group(1), m.group(2)))
    aus = []
    for start, auf, ende, art, name in roh:
        aussen = [n for s, a, e, _, n in roh if a < start and e > start]
        voll = ".".join(aussen + [name])
        glieder = {}
        for zeile in oberste_ebene(text[auf + 1:ende]).split("\n"):
            m = MITGLIED.search(zeile)
            if m and not (art == "extension" and m.group(1) == "case"):
                glieder[m.group(2)] = bool(re.search(r"\b(static|class)\s", zeile[:m.start()]))
        aus.append((voll, art == "extension", glieder, start))
    return aus

kern_text = {p: ohne_kommentare(lies(p)) for p in swift_dateien("app/Kern")}
kern_glieder = {}
for text in kern_text.values():
    for voll, _, glieder, _ in typ_bloecke(text):
        kern_glieder.setdefault(voll, set()).update(glieder)

# Mitglieder, die nur eine Erweiterung in app/Scotty an einen Kern-Typ hängt (z. B. früher `extension Einheit { var tag }`)
app_glieder = []
for p in swift_dateien("app/Scotty"):
    text = ohne_kommentare(lies(p))
    for voll, erweiterung, glieder, start in typ_bloecke(text):
        if not erweiterung or voll not in kern_glieder or text.rfind("\n", 0, start) + 1 != start:
            continue
        for name, statisch in glieder.items():
            if name not in kern_glieder[voll]:
                app_glieder.append((voll, name, statisch, p))

verstoesse = []
for p, text in sorted(kern_text.items()):
    if re.search(r"^\s*import\s+(SwiftUI|UIKit|ActivityKit|WidgetKit|AppIntents|AlarmKit)\b", text, re.M):
        verstoesse.append(f"{p}: importiert ein Oberflächen- oder Erweiterungs-Framework")
    for t in sorted(app_typen):
        if re.search(r"\b" + re.escape(t) + r"\b", text):
            verstoesse.append(f"{p}: nennt App-Typ {t}")
# Der Vergleich geht über den Namen: Benutzt Kern `.name` irgendwo (statische Mitglieder nur als `Typ.name`), zählt
# das, auch wenn dort ein gleichnamiges Mitglied eines anderen Typs gemeint ist. Dann das Mitglied nach Kern holen oder
# in der App anders nennen.
for voll, name, statisch, quelle in app_glieder:
    typ = voll.split(".")[-1]
    muster = (r"\b" + re.escape(typ) + r"\s*\.\s*" if statisch else r"\.\s*") + re.escape(name) + r"\b"
    nutzer = [p for p, text in sorted(kern_text.items()) if re.search(muster, text)]
    if nutzer:
        zugriff = f"{typ}.{name}" if statisch else f".{name}"
        verstoesse.append(f"App-Erweiterung {voll}.{name} ({quelle}): Kern benutzt {zugriff} in {len(nutzer)} Dateien "
                          f"(z. B. {', '.join(nutzer[:3])}) – nach Kern holen oder in der App anders nennen")
if verstoesse:
    fehler += verstoesse
print(f"{'ok ' if not verstoesse else 'ROT'} Grenze Kern → App: {len(verstoesse)} Verstöße "
      f"({len(app_typen)} App-Typen, {len(app_glieder)} App-Erweiterungen an Kern-Typen geprüft)")
for x in verstoesse:
    print("    " + x)

# 6. Ein Speicherweg. Erweiterungen, die den Kern nicht einbinden, behalten ihren kleinen Weg (docs/FEHLER.md B8).
SCHREIBEN = re.compile(r"\.write\(\s*(?:to|toFile|contentsOf)\s*:|FileHandle\(\s*forWritingTo|createFile\(\s*atPath")
JSON = re.compile(r"\bJSON(?:En|De)coder\(\s*\)")
SPEICHER_AUSNAHMEN = {
    # Widget-Stand: App und Steuerung (ohne Kern) teilen die Datei.
    "app/GeteiltWidgets/WidgetDaten.swift": {"schreiben", "json"},
    # Sperrbildschirm-Kamera (ohne Kern): Foto mit Dateischutz bis zur ersten Entsperrung.
    "app/Sperrkamera/SperrKamera.swift": {"schreiben"},
    # Nachrichten iPhone ↔ Uhr (die Watch-App hat keinen Kern), keine Datei.
    "app/GeteiltUhr/UhrNachricht.swift": {"json"},
}
eigene = {"app/Kern/Speicher/Dateien.swift": {"schreiben"}, "app/Kern/Speicher/JSONFormat.swift": {"json"}}
abseits, ausnahmen_gesehen = [], set()
for ordner, _, namen in os.walk("app"):
    if ordner.startswith(("app/Tests", "app/UITests", "app/Skripte")) or ".xcodeproj" in ordner:
        continue
    for name in namen:
        if not name.endswith(".swift"):
            continue
        p = os.path.join(ordner, name)
        text = ohne_kommentare(lies(p))
        for art, muster in (("schreiben", SCHREIBEN), ("json", JSON)):
            if not muster.search(text) or art in eigene.get(p, set()):
                continue
            if art in SPEICHER_AUSNAHMEN.get(p, set()):
                ausnahmen_gesehen.add(p)
            else:
                abseits.append(f"{p}: {'schreibt an Dateien.schreibeAtomar vorbei' if art == 'schreiben' else 'baut einen eigenen JSON-Kodierer (JSONFormat nehmen)'}")
fehler += abseits
print(f"{'ok ' if not abseits else 'ROT'} Ein Speicherweg: {len(abseits)} Stellen abseits, Ausnahmen: {len(ausnahmen_gesehen)}")
for x in abseits:
    print("    " + x)
for x in sorted(set(SPEICHER_AUSNAHMEN) - ausnahmen_gesehen):
    print(f"    Hinweis: Ausnahme {x} wird nicht mehr gebraucht, aus SPEICHER_AUSNAHMEN streichen")

print("Doku-Wächter: " + ("alles gut" if not fehler else f"{len(fehler)} Probleme"))
sys.exit(1 if fehler else 0)
PY
