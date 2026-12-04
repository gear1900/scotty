#!/bin/bash
# Läufe des Prüfstands vom iPhone auf den Mac holen (nur lesen; am iPhone bleibt alles liegen).
# Ziel: build/pruefstand-laeufe/ im Arbeitsbaum (nicht im Git).
set -euo pipefail
GERAET="${1:-${PRUEFSTAND_GERAET:?UDID des iPhones als erstes Argument oder in PRUEFSTAND_GERAET angeben}}"
ZIEL="$(cd "$(dirname "$0")/.." && pwd)/build/pruefstand-laeufe"
mkdir -p "$ZIEL"
xcrun devicectl device copy from --device "$GERAET" \
  --domain-type appDataContainer --domain-identifier de.jopfattheicher.scotty.pruefstand \
  --source Documents/Laeufe --destination "$ZIEL" >/dev/null
echo "$(find "$ZIEL" -name '*.json' | wc -l | tr -d ' ') Läufe in $ZIEL"
