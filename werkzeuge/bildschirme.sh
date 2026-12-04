#!/bin/bash
# Bildschirm-Rundgang: startet jedes Demo-Ziel (Liste `DemoModus.rundgang` in app/Kern/Demo/DemoDaten.swift) auf dem
# eigenen Simulator, wartet, bis die App „Ziel steht“ meldet (Marke `Application Support/Demo/demo-bereit`,
# `DemoModus.bereitDatei`, F25), mindestens aber 15 s ab dem Start und 3 s nach der Marke, und macht ein Bild. Die
# Bilder landen in build/bildschirme/<datum_uhrzeit>/, dazu ein Kontaktbogen (kontaktbogen.html). Ab dem zweiten Lauf
# zeigt der Bogen nur, was sich gegenüber dem letzten Lauf geändert hat (alt, neu, Unterschied rot), der Rest steht
# unten als Liste. Je Ziel entsteht 0,7 s später ein zweites Bild (bewegt/); was sich darin schon unterscheidet, zählt
# beim Vergleich nicht.
#
#   werkzeuge/bildschirme.sh                 alle Ziele, hell
#   werkzeuge/bildschirme.sh --dunkel        zusätzlich jedes Ziel dunkel
#   werkzeuge/bildschirme.sh --nur 'plan|mahlzeit'   nur Ziele, die auf das Muster passen (grep -E)
#   werkzeuge/bildschirme.sh --ohne-bauen    vorhandenen Build nehmen
#
# Feste Uhr für vergleichbare Bilder: -demo-zeit (Standard 2026-11-30T14:30, ändern mit DEMO_ZEIT=…), Zeitzone
# Europe/Berlin, Sprache Deutsch, Statusleiste 14:30 mit vollem Akku; Ziele auf „-abend“ am selben Tag um 21:15
# (Abendbericht ab 20:30, F32), AirPods gespielt (`-airpods-demo`: sonst fragt
# iOS beim ersten Blick auf die Kamera nach dem Mikrofon, und der Dialog liegt über jedem Bild). Simulator: Scotty-Bilder
# (eigener, wird angelegt). Abgeleitete Daten: build/bildschirme/dd.
set -euo pipefail
cd "$(dirname "$0")/.."
WURZEL=$PWD
SIM=${SCOTTY_BILDER_SIM:-Scotty-Bilder}
ZEIT=${DEMO_ZEIT:-2026-11-30T14:30}
WARTEN=${WARTEN:-15}
BUNDLE=de.jopfattheicher.scotty
DD=$WURZEL/build/bildschirme/dd

dunkel=0; muster=""; bauen=1
while [ $# -gt 0 ]; do
    case $1 in
        --dunkel) dunkel=1 ;;
        --nur) muster=$2; shift ;;
        --ohne-bauen) bauen=0 ;;
        *) echo "Unbekannt: $1" >&2; exit 2 ;;
    esac
    shift
done

# Ziele aus der Liste im Kern (eine Quelle für App, Test und Rundgang).
ziele=$(python3 -I - "$WURZEL/app/Kern/Demo/DemoDaten.swift" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r"static let rundgang: \[String\] = \[(.*?)\n    \]", text, re.S)
if not m:
    sys.exit("Liste DemoModus.rundgang nicht gefunden")
print("\n".join(re.findall(r'"([a-z0-9-]+)"', m.group(1))))
PY
)
[ -n "$muster" ] && ziele=$(echo "$ziele" | grep -E "$muster" || true)
anzahl=$(echo "$ziele" | grep -c . || true)
[ "$anzahl" -gt 0 ] || { echo "Keine Ziele."; exit 1; }

stempel=$(date +%Y-%m-%d_%H%M)
AUS=$WURZEL/build/bildschirme/$stempel
mkdir -p "$AUS/bewegt"
echo "Rundgang $stempel: $anzahl Ziele$([ $dunkel -eq 1 ] && echo ' (hell und dunkel)'), Uhr $ZEIT → build/bildschirme/$stempel/"

UDID=$(werkzeuge/simulator.sh "$SIM")
xcrun simctl boot "$UDID" 2> /dev/null || true
xcrun simctl bootstatus "$UDID" -b > /dev/null

if [ $bauen -eq 1 ]; then
    start=$SECONDS
    (cd app && xcodegen generate --quiet)
    if ! xcodebuild -project app/Scotty.xcodeproj -scheme Scotty -destination "platform=iOS Simulator,id=$UDID" \
        -derivedDataPath "$DD" build > "$AUS/bauen.log" 2>&1; then
        echo "ROT  Bauen: siehe build/bildschirme/$stempel/bauen.log"
        grep -E "error:" "$AUS/bauen.log" | sed "s|$WURZEL/||g" | awk '!g[$0]++' | head -5
        exit 1
    fi
    echo "ok   Bauen $((SECONDS - start)) s"
fi
APP=$(ls -d "$DD"/Build/Products/Debug-iphonesimulator/Scotty.app 2> /dev/null || true)
[ -n "$APP" ] || { echo "Kein Build in $DD (ohne --ohne-bauen laufen lassen)"; exit 1; }
# Frisch installieren: Die App merkt sich manches außerhalb der Demo (z. B. „Wochenrückblick gesehen“); so beginnt
# jeder Rundgang gleich.
xcrun simctl uninstall "$UDID" "$BUNDLE" 2> /dev/null || true
xcrun simctl install "$UDID" "$APP"
# Freigaben vorab (Mikrofon, Fotos, Ort …), sonst liegt der Systemdialog über jedem Bild.
xcrun simctl privacy "$UDID" grant all "$BUNDLE"
# Marke der App „Ziel steht“ (F25): Auf sie wird gewartet, nicht nur auf eine feste Zeit.
MARKE="$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data)/Library/Application Support/Demo/demo-bereit"
BEREIT_HOECHSTENS=${BEREIT_HOECHSTENS:-60}
NACH_MARKE=${NACH_MARKE:-3}

# Uhr je Ziel: Ziele auf „-abend“ laufen um 21:15 desselben Tages, alle anderen zu DEMO_ZEIT.
zeit_fuer() { # <ziel>
    case $1 in
        *-abend) echo "${ZEIT%T*}T21:15" ;;
        *) echo "$ZEIT" ;;
    esac
}
statusleiste() { # <zeit>
    xcrun simctl status_bar "$UDID" override --time "${1#*T}" --dataNetwork wifi --wifiMode active --wifiBars 3 \
        --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 > /dev/null
}
statusleiste "$ZEIT"

starte() { # <ziel>
    local zeit
    zeit=$(zeit_fuer "$1")
    [ "$zeit" != "$ZEIT" ] && statusleiste "$zeit"
    SIMCTL_CHILD_TZ=Europe/Berlin xcrun simctl launch --terminate-running-process "$UDID" "$BUNDLE" \
        -demo "$1" -demo-zeit "$zeit" -airpods-demo -AppleLanguages "(de)" -AppleLocale de_DE > /dev/null
}

# Ein Bild, das unter der Statusleiste nur eine Farbe hat (App noch nicht gezeichnet)?
leer() {
    python3 -I -c '
import sys
try:
    from PIL import Image
except ImportError:
    sys.exit(1)
b = Image.open(sys.argv[1]).convert("L")
b = b.crop((0, int(b.height * 0.08), b.width, b.height))
lo, hi = b.getextrema()
sys.exit(0 if hi - lo < 8 else 1)' "$1"
}

# Wartet nach dem Start auf die Marke (höchstens BEREIT_HOECHSTENS s), dann mindestens WARTEN s ab dem Start und
# NACH_MARKE s nach der Marke (Übergänge, Scrollen). Ohne Marke: Hinweis, Bild trotzdem.
warte_bereit() { # <ziel>
    local start=$SECONDS i bis
    for ((i = 0; i < BEREIT_HOECHSTENS * 10; i++)); do
        [ -f "$MARKE" ] && break
        sleep 0.1
    done
    [ -f "$MARKE" ] || echo "  keine Bereit-Marke nach ${BEREIT_HOECHSTENS} s: $1"
    bis=$((start + WARTEN))
    [ $((SECONDS + NACH_MARKE)) -gt $bis ] && bis=$((SECONDS + NACH_MARKE))
    [ $bis -gt $SECONDS ] && sleep $((bis - SECONDS))
    return 0
}

bild() { # <ziel> <hell|dunkel>
    local ziel=$1 modus=$2 name
    name="$ziel.png"
    [ "$modus" = dunkel ] && name="$ziel~dunkel.png"
    rm -f "$MARKE"
    starte "$ziel"
    warte_bereit "$ziel"
    xcrun simctl io "$UDID" screenshot --type=png "$AUS/$name" > /dev/null 2>&1
    if leer "$AUS/$name"; then   # einmal nachfassen, länger warten
        rm -f "$MARKE"
        starte "$ziel"
        warte_bereit "$ziel"
        sleep "$WARTEN"
        xcrun simctl io "$UDID" screenshot --type=png "$AUS/$name" > /dev/null 2>&1
        leer "$AUS/$name" && echo "  leer: $ziel ($modus)"
    fi
    # Zweites Bild 0,7 s später: Was sich darin schon bewegt (Live-Puls, Cursor, Fortschritt), vergleicht der Bogen nicht.
    sleep 0.7
    xcrun simctl io "$UDID" screenshot --type=png "$AUS/bewegt/$name" > /dev/null 2>&1
    [ "$(zeit_fuer "$ziel")" != "$ZEIT" ] && statusleiste "$ZEIT"
    return 0
}

# Aufwärmen: Der erste Start nach dem Hochfahren zeichnet in 15 s oft noch nichts.
starte heute
sleep 20

start=$SECONDS
n=0
for modus in hell dunkel; do
    [ "$modus" = dunkel ] && [ $dunkel -eq 0 ] && continue
    xcrun simctl ui "$UDID" appearance "$([ "$modus" = hell ] && echo light || echo dark)"
    for ziel in $ziele; do
        n=$((n + 1))
        printf '\r%3d/%d  %-28s' "$n" "$(( anzahl * (1 + dunkel) ))" "$ziel"
        bild "$ziel" "$modus" || echo "  Bild fehlt: $ziel ($modus)"
    done
done
printf '\r%-60s\r' ""
xcrun simctl terminate "$UDID" "$BUNDLE" 2> /dev/null || true
xcrun simctl ui "$UDID" appearance light
xcrun simctl status_bar "$UDID" clear
echo "ok   $n Bilder in $((SECONDS - start)) s"

if [ "$(git rev-parse --show-toplevel 2> /dev/null)" = "$(pwd -P)" ]; then
    git_stand="$(git rev-parse --abbrev-ref HEAD) @ $(git rev-parse --short HEAD)$(git diff --quiet HEAD || echo ' + Änderungen')"
else
    git_stand="ohne Git"
fi
python3 -I werkzeuge/kontaktbogen.py "$AUS" --zeit "$ZEIT" --stand "$git_stand" --ziele $ziele
