#!/bin/bash
# Prüft alle getrackten Dateien auf Persönliches und Geheimes, bevor etwas veröffentlicht wird.
# Läuft vor jedem Push. Endet mit Fehler (Exit 1), sobald es etwas findet.
#
#   werkzeuge/sauber-pruefen.sh
#
# Gesucht wird nach: Namen, Mail-Adressen, Geräte-UDIDs, privaten IP-Adressen, Pfaden unter /Users/,
# Schlüsseln und Token (auch Team-ID), privaten Dateien und Bilddateien außerhalb der erlaubten Ordner.
# Geprüft wird der Inhalt der Arbeitskopie aller Dateien, die git kennt (also auch frisch mit `git add`
# vorgemerkte). Neue Testdaten immer erfinden; echte Fotos, Messwerte oder Essensdaten gehören nicht ins Repo.
# In einem Ordner ohne eigenes Git (Export von werkzeuge/veroeffentlichen.sh) gelten alle Dateien, die ein neues
# Repo dort mit `git add .` aufnähme (.gitignore des Ordners, keine globalen Ausnahmen).
set -euo pipefail
cd "$(dirname "$0")/.."
wurzel=$(pwd -P)

funde=0
puffer="$(mktemp)"
leer=""
trap 'rm -f "$puffer"; if [ -n "$leer" ]; then rm -rf "$leer"; fi' EXIT

# Titel; die Fundzeilen stehen in $puffer.
melde() {
    if [ -s "$puffer" ]; then
        echo "✗ $1"
        sed 's/^/    /' "$puffer"
        funde=$((funde + 1))
    fi
}

if [ "$(git rev-parse --show-toplevel 2> /dev/null)" = "$wurzel" ]; then
    dateien() { git ls-files -z; }
else
    leer=$(mktemp -d)
    git init -q --bare "$leer/git"
    dateien() {
        git -c core.excludesFile=/dev/null --git-dir="$leer/git" --work-tree="$wurzel" \
            ls-files -z --others --exclude-standard
    }
fi

# Textdateien zeilenweise mit Perl durchsuchen (läuft auf jedem Mac, ohne grep -P). Binärdateien fallen weg.
# $1 = Perl-Code; er bekommt die Zeile in $_ und liefert bei einem Fund wahr. Ergebnis landet in $puffer.
suche() {
    dateien | xargs -0 perl -ne '
        BEGIN { my $m = shift @ARGV; $test = eval "sub { $m }" or die "Muster kaputt: $@" }
        if (-B $ARGV) { close ARGV; next }
        if ($test->()) { chomp; print "$ARGV:$.: " . substr($_, 0, 160) . "\n" }
    } continue { close ARGV if eof' "$1" > "$puffer"
}

# Dateinamen filtern: $1 = erweiterter Ausdruck (grep -E), $2 = optional Ausnahme. Ergebnis in $puffer.
namen() {
    dateien | tr '\0' '\n' | grep -E "$1" | { if [ -n "${2:-}" ]; then grep -vE "$2"; else cat; fi; } > "$puffer" || true
}

# Erlaubte Kennungen mit dem Familiennamen: die Bundle-ID von Scotty samt Erweiterungen, Tests und App-Gruppe
# (de.jopfatt…heicher.scotty…), dazu ihr Anfang als bundleIdPrefix in app/project.yml.
OHNE_KENNUNG='$t =~ s/\bde\.jopfatt(?:)heicher\.scotty\b//g;
              $t =~ s/bundleIdPrefix: de\.jopfatt(?:)heicher\b//;'

# 1. Namen (Anbieter und Testpersonen aus der Bauzeit)
suche "my \$t = \$_; $OHNE_KENNUNG \$t =~ /pfatt(?:)heicher|\\bJos?\\b|\\bJohannes\\b|\\bRuth\\b|\\bJan\\b/"
melde "Namen"

# 2. Mail-Adressen (erlaubt sind nur die Beispiel-Domains nach RFC 2606: example.com/.org/.net, .invalid)
suche 'my @m = /[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}/g;
       scalar grep { !/@(?:[a-z0-9-]+\.)*(?:example\.(?:com|org|net)|invalid)$/i } @m'
melde "Mail-Adressen"

# 3. Geräte-UDIDs: iPhone (00008xxx-…) und Simulator-Kennungen (UUID in Großbuchstaben).
#    Erfundene Kennungen der Tests stehen in ERFUNDEN; neue erfundene Kennungen dort ergänzen.
ERFUNDEN='3F0C1C2E-6A53-4A0E-9D0B-0F6F0A4F2B11|AAAAAAAA-1111-2222-3333-444444444444|11111111-2222-3333-4444-555555555555|AAAAAAAA-1111-4AAA-8AAA-000000000001'
suche "my \$t = \$_; \$t =~ s/(?:$ERFUNDEN)//g;
       \$t =~ /\\b0000[0-9A-F]{4}-[0-9A-F]{16}\\b/ || \$t =~ /\\b[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}\\b/"
melde "Geräte-UDIDs"

# 4. Private Netzadressen (RFC 1918 und der Bereich 100.64/10, den Tailscale nutzt)
suche '/(?<![\d.])(?:192\.168|10\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01])|100\.(?:6[4-9]|[7-9]\d|1[01]\d|12[0-7]))\.\d{1,3}\.\d{1,3}(?![\d.])/
       || /(?<![\d.])192\.168\.\d/'
melde "Private IP-Adressen"

# 5. Pfade in ein Benutzerverzeichnis
suche 'm{/Users/[A-Za-z]}'
melde "Pfade unter /Users/"

# 6. Schlüssel, Token, Team-ID
suche '/ sk-ant-[A-Za-z0-9_-]{10,}
       | \bgh[pousr]_[A-Za-z0-9]{20,}
       | github_pat_[A-Za-z0-9_]{20,}
       | \bAKIA[0-9A-Z]{16}\b
       | -----BEGIN\x20(?:[A-Z]+\x20)*PRIVATE\x20KEY-----
       | \bxox[abprs]-[A-Za-z0-9-]{10,}
       | \b\d{8,10}:AA[A-Za-z0-9_-]{30,}
       | \bAIza[0-9A-Za-z_-]{35}\b
       | DEVELOPMENT_TEAM\s*[=:]\s*"?[A-Z0-9]{10}\b
       | (?i: (?:api[_-]?key|secret|passwor[dt]|token) \s*[=:]\s* ["\x27] [A-Za-z0-9_\/+=-]{16,} ["\x27] )
       /x'
melde "Schlüssel und Token"

# 7. Private Dateien, die nie ins Repo gehören
namen '(^|/)(lokal\.xcconfig|\.env(\..*)?|persoenlich\.md|[^/]*\.(p8|p12|mobileprovision|key|pem))$|(^|/)Pruefstand/Faelle/'
melde "Private Dateien"

# 8. Bilder und Filme nur in den erlaubten Ordnern (App-Symbol und Farben von iPhone und Uhr, selbst gezeichnete
#    Übungsfilme) und Bildschirmfotos für die README aus dem Demo-Modus (docs/bilder, nur erfundene Daten).
namen '\.([Pp][Nn][Gg]|[Jj][Pp][Ee]?[Gg]|[Hh][Ee][Ii][CcFf]|[Gg][Ii][Ff]|[Ww][Ee][Bb][Pp]|[Tt][Ii][Ff][Ff]?|[Bb][Mm][Pp]|[Mm][Pp]4|[Mm][Oo][Vv]|[Mm]4[Vv]|[Dd][Nn][Gg])$' \
      '^app/Scotty/Ressourcen/(Assets\.xcassets|Uebungsfilme)/|^app/ScottyWatch/Assets\.xcassets/|^docs/bilder/'
melde "Bilddateien außerhalb der erlaubten Ordner"

# 9. Der alte App-Name (Groß und klein, auch in Dateinamen). Die App heißt Scotty; Ausnahmen gibt es keine mehr.
#    Diese Datei selbst wird übersprungen: Sie nennt das Muster.
ALT='[Cc][Oo][Aa][Cc][Hh]'
suche "return 0 if \$ARGV eq 'werkzeuge/sauber-pruefen.sh'; /$ALT/"
melde "Alter App-Name"
namen "$ALT"
melde "Alter App-Name in Dateinamen"

if [ "$funde" -gt 0 ]; then
    echo "sauber-pruefen: Funde in $funde Prüfung(en). So nicht veröffentlichen."
    exit 1
fi
echo "sauber-pruefen: $(dateien | tr -cd '\0' | wc -c | tr -d ' ') getrackte Dateien geprüft, kein Fund."
