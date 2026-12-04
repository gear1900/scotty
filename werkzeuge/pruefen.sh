#!/bin/bash
# Ein Befehl für alles, Pflicht vor jedem Merge nach main (keine CI): Projekt erzeugen, alle Schemes bauen,
# Tests und UI-Tests auf dem eigenen Simulator, Abdeckung, Doku-Wächter. Eine Zeile je Schritt mit Dauer.
#
#   werkzeuge/pruefen.sh            alles
#   werkzeuge/pruefen.sh --schnell  ohne Gerät-Build und ohne UI-Tests (zwischendurch)
#   werkzeuge/pruefen.sh --mitternacht  dazu die Tests zweimal mit der Kern-Uhr auf 23:59 und 00:01 (+ rund 8 min)
#
# Exit 0 = alles grün. Protokolle: build/pruefen/protokoll/<schritt>.log, Ergebnisse: build/pruefen/*.xcresult.
# Simulator: Scotty-Pruefen (iPhone 17 Pro, iOS 27; wird angelegt, falls er fehlt). Kein anderer Lauf darf ihn
# gleichzeitig benutzen. Abgeleitete Daten: build/pruefen/dd (Simulator), build/pruefen/dd-geraet (Gerät).
# sauber-pruefen.sh: Funde in app/ und werkzeuge/ sind rot; Funde nur in privaten Docs zählen nicht (F21).
set -uo pipefail
cd "$(dirname "$0")/.."
WURZEL=$PWD
SIM=${SCOTTY_SIM:-Scotty-Pruefen}
AUS=$WURZEL/build/pruefen
PROT=$AUS/protokoll
DD=$AUS/dd
DD_GERAET=$AUS/dd-geraet
PROJEKT=$WURZEL/app/Scotty.xcodeproj
SCHNELL=0; MITTERNACHT=0
for a in "$@"; do
    case $a in
        --schnell) SCHNELL=1 ;;
        --mitternacht) MITTERNACHT=1 ;;
        *) echo "Unbekannt: $a" >&2; exit 2 ;;
    esac
done

mkdir -p "$PROT"
rm -f "$PROT"/*.log
rm -rf "$AUS"/*.xcresult
rot=0
gesamt=$SECONDS

zeile() { printf '%-4s %-24s %5ss  %s\n' "$1" "$2" "$3" "$4"; }

# schritt <kennung> <titel> <befehl …>: Ausgabe ins Protokoll, eine Zeile Ergebnis. Bei Rot die ersten Fehlerzeilen.
schritt() {
    local kennung=$1 titel=$2
    shift 2
    local start=$SECONDS
    "$@" > "$PROT/$kennung.log" 2>&1
    local code=$?
    local dauer=$((SECONDS - start))
    if [ $code -eq 0 ]; then
        zeile ok "$titel" "$dauer" "$(info "$kennung")"
    else
        rot=1
        zeile ROT "$titel" "$dauer" "$(info "$kennung") → build/pruefen/protokoll/$kennung.log"
        grep -E "error:|✘|^ROT|Fehler:" "$PROT/$kennung.log" \
            | grep -vE "^Test Suite|commands failed:|BUILD FAILED|TEST FAILED|Failed frontend command" \
            | sed "s|$WURZEL/||g" | awk '!gesehen[$0]++' | head -10 | cut -c1-220 | sed 's/^/       /'
    fi
    return $code
}

uebersprungen() { zeile "–" "$1" 0 "übersprungen: $2"; }

# Kurzinfo hinter einer Zeile.
info() {
    case $1 in
        scotty|pruefstand|geraet)
            local w
            w=$(grep -E "^/.*: warning:" "$PROT/$1.log" | sort -u | wc -l | tr -d ' ')
            [ "$w" != "0" ] && echo "$w Warnungen"
            ;;
        tests|uitests) ergebnis "$AUS/$1.xcresult" ;;
        tests-2359|tests-0001)
            echo "$(ergebnis "$AUS/$1.xcresult"), Kern-Uhr im Lauf $(grep -o 'Uhr des Kerns im Testlauf: [0-9T:+-]*' \
                "$PROT/$1.log" | head -1 | cut -d' ' -f6 | cut -c1-16)" ;;
        abdeckung) cat "$PROT/abdeckung.log" 2>/dev/null | tail -1 ;;
        doku) tail -1 "$PROT/doku.log" ;;
    esac
}

# Testzahlen aus einem Ergebnisbündel: „547 grün“ bzw. „545 grün, 2 rot“.
ergebnis() {
    [ -d "$1" ] || return 0
    xcrun xcresulttool get test-results summary --path "$1" --compact 2>/dev/null | python3 -I -c '
import json, sys
try:
    s = json.load(sys.stdin)
except Exception:
    sys.exit(0)
teile = ["%d grün" % s.get("passedTests", 0)]
if s.get("failedTests"): teile.append("%d rot" % s["failedTests"])
if s.get("skippedTests"): teile.append("%d übersprungen" % s["skippedTests"])
print(", ".join(teile))'
}

projekt() {
    command -v xcodegen > /dev/null || { echo "Fehler: xcodegen fehlt (brew install xcodegen)"; return 1; }
    mkdir -p app/Pruefstand/Faelle   # Prüfstand-Fotos sind privat; leer genügt zum Bauen
    (cd app && xcodegen generate --quiet)
}

bauen() { xcodebuild -project "$PROJEKT" -derivedDataPath "$DD" "$@"; }

# Abdeckung der Kern-Dateien aus dem Testlauf (zählt nicht als Rot).
abdeckung() {
    xcrun xccov view --report --json "$AUS/tests.xcresult" > "$AUS/abdeckung.json" || return 1
    python3 -I - "$AUS/abdeckung.json" "$WURZEL" <<'PY'
import json, os, sys
bericht = json.load(open(sys.argv[1]))
kern = os.path.join(sys.argv[2], "app", "Kern") + os.sep
dateien = {}
for ziel in bericht.get("targets", []):
    for d in ziel.get("files", []):
        if d["path"].startswith(kern):
            alt = dateien.get(d["path"])
            if alt is None or d["coveredLines"] > alt["coveredLines"]:
                dateien[d["path"]] = d
zeilen = sum(d["executableLines"] for d in dateien.values())
gedeckt = sum(d["coveredLines"] for d in dateien.values())
null = sorted(os.path.relpath(p, kern) for p, d in dateien.items() if d["coveredLines"] == 0 and d["executableLines"] > 0)
for p, d in sorted(dateien.items(), key=lambda x: x[1]["lineCoverage"]):
    print(f"{d['lineCoverage'] * 100:5.1f} %  {d['coveredLines']:5}/{d['executableLines']:<5} {os.path.relpath(p, kern)}")
print(f"Kern {gedeckt * 100 // max(zeilen, 1)} % der Zeilen ({len(dateien)} Dateien, {len(null)} ohne Abdeckung)")
PY
}

# Stand: Zweig und Commit; im öffentlichen Export (Ordner ohne eigenes Git) nur der Ordner.
if [ "$(git rev-parse --show-toplevel 2> /dev/null)" = "$(pwd -P)" ]; then
    echo "Prüfen: $(git rev-parse --abbrev-ref HEAD) @ $(git rev-parse --short HEAD)$(git diff --quiet HEAD || echo ' + Änderungen')"
else
    echo "Prüfen: $WURZEL (ohne Git)"
fi

if ! schritt projekt "Projekt erzeugen" projekt; then
    echo "Abbruch: ohne Projekt geht nichts weiter."
    exit 1
fi

UDID=$(werkzeuge/simulator.sh "$SIM") || { zeile ROT "Simulator $SIM" 0 "ließ sich nicht anlegen"; exit 1; }
SIMZIEL="platform=iOS Simulator,id=$UDID"

schritt scotty "Bauen Scotty (Sim)" \
    bauen build-for-testing -scheme Scotty -destination "$SIMZIEL"
scotty_ok=$?
schritt pruefstand "Bauen Prüfstand" \
    bauen build -scheme ScottyPruefstand -destination "generic/platform=iOS Simulator"
if [ $SCHNELL -eq 0 ]; then
    schritt geraet "Gerät-Build" \
        xcodebuild -project "$PROJEKT" -derivedDataPath "$DD_GERAET" build -scheme Scotty \
        -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO
else
    uebersprungen "Gerät-Build" "--schnell"
fi

if [ $scotty_ok -eq 0 ]; then
    schritt tests "Tests ($SIM)" \
        bauen test-without-building -scheme Scotty -destination "$SIMZIEL" -only-testing:ScottyTests \
        -resultBundlePath "$AUS/tests.xcresult"
    # Mitternacht: dieselben Tests, die Uhr des Kerns (`Zeitgeber`) beginnt um 23:59 bzw. 00:01 (Europe/Berlin).
    if [ $MITTERNACHT -eq 1 ]; then
        for t in 2359 0001; do
            jetzt=$([ $t = 2359 ] && echo 2026-11-30T23:59:00 || echo 2026-12-01T00:01:00)
            export TEST_RUNNER_SCOTTY_JETZT=$jetzt   # xcodebuild reicht TEST_RUNNER_* ohne Vorsilbe an die Tests
            schritt tests-$t "Tests Uhr ${t:0:2}:${t:2:2}" \
                bauen test-without-building -scheme Scotty -destination "$SIMZIEL" -only-testing:ScottyTests \
                -resultBundlePath "$AUS/tests-$t.xcresult"
        done
        unset TEST_RUNNER_SCOTTY_JETZT
    fi
    if [ $SCHNELL -eq 0 ]; then
        schritt uitests "UI-Tests ($SIM)" \
            bauen test-without-building -scheme Scotty -destination "$SIMZIEL" -only-testing:ScottyUITests \
            -resultBundlePath "$AUS/uitests.xcresult"
    else
        uebersprungen "UI-Tests" "--schnell"
    fi
    if [ -d "$AUS/tests.xcresult" ]; then
        start=$SECONDS
        abdeckung > "$PROT/abdeckung.log" 2>&1
        zeile info "Abdeckung" $((SECONDS - start)) "$(tail -1 "$PROT/abdeckung.log") → build/pruefen/protokoll/abdeckung.log"
    fi
    xcrun simctl shutdown "$UDID" > /dev/null 2>&1
else
    uebersprungen "Tests" "Scotty baut nicht"
fi

schritt doku "Doku-Wächter" werkzeuge/doku-pruefen.sh

start=$SECONDS
werkzeuge/sauber-pruefen.sh > "$PROT/sauber.log" 2>&1
# Funde in Code und Werkzeugen sind rot (sie gingen sonst in die öffentliche Fassung); private Docs zählen nicht (F21).
code_funde=$(grep -cE '^    (app|werkzeuge)/' "$PROT/sauber.log")
if [ "$code_funde" -gt 0 ]; then
    rot=1
    zeile ROT "sauber-pruefen" $((SECONDS - start)) "$code_funde Funde in app/ oder werkzeuge/ → build/pruefen/protokoll/sauber.log"
    grep -E '^    (app|werkzeuge)/' "$PROT/sauber.log" | head -10 | cut -c1-200 | sed 's/^    /       /'
else
    zeile info "sauber-pruefen" $((SECONDS - start)) "$(grep -c '^✗' "$PROT/sauber.log") Fundgruppen nur in privaten Docs (F21)"
fi

if [ $rot -eq 0 ]; then
    echo "GRÜN nach $((SECONDS - gesamt)) s"
else
    echo "ROT nach $((SECONDS - gesamt)) s"
fi
exit $rot
