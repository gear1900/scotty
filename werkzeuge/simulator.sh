#!/bin/bash
# Gibt die Kennung (UDID) des Simulators mit diesem Namen aus und legt ihn an, falls er fehlt
# (iPhone 17 Pro, neueste iOS-27-Laufzeit). Für pruefen.sh und bildschirme.sh; jede Sitzung nimmt ihren eigenen.
#
#   werkzeuge/simulator.sh Scotty-Pruefen
set -euo pipefail
name=${1:?Name des Simulators fehlt}

id=$(xcrun simctl list devices available -j | python3 -I -c '
import json, sys
for laufzeit, geraete in json.load(sys.stdin)["devices"].items():
    for g in geraete:
        if g["name"] == sys.argv[1] and ".iOS-" in laufzeit:
            print(g["udid"]); sys.exit(0)' "$name")

if [ -z "$id" ]; then
    laufzeit=$(xcrun simctl list runtimes available -j | python3 -I -c '
import json, sys
typ = "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro"
passend = [r for r in json.load(sys.stdin)["runtimes"]
           if r.get("platform") == "iOS" and r["version"].startswith("27")
           and any(t["identifier"] == typ for t in r.get("supportedDeviceTypes", []))]
passend.sort(key=lambda r: [int(x) for x in r["version"].split(".")])
print(passend[-1]["identifier"] if passend else "")')
    if [ -z "$laufzeit" ]; then
        echo "Fehler: keine iOS-27-Laufzeit für iPhone 17 Pro (Xcode › Settings › Components)" >&2
        exit 1
    fi
    id=$(xcrun simctl create "$name" "iPhone 17 Pro" "$laufzeit")
fi
echo "$id"
