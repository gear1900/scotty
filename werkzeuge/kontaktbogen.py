#!/usr/bin/env python3
"""Kontaktbogen für den Bildschirm-Rundgang (werkzeuge/bildschirme.sh).

Erster Lauf: alle Bilder. Ab dem zweiten: nur Bilder, die sich gegenüber dem letzten vollständigen Lauf geändert haben
(alt, neu, Unterschied rot markiert), dazu neue und weggefallene Ziele; die gleichen stehen unten als Liste.

    python3 werkzeuge/kontaktbogen.py build/bildschirme/<lauf> --zeit 2026-11-30T14:30 --stand "…" --ziele heute …

Vergleich: Ein Bildpunkt zählt als anders, wenn ein Farbkanal um mehr als 24 abweicht; ein Bild als geändert, wenn
mehr als 0,02 % seiner Punkte anders sind (Kantenglättung bleibt so still). Der Home-Balken ganz unten zählt nicht
(iOS färbt ihn je nach Inhalt darunter um). Ohne Pillow: Vergleich Byte für Byte.
"""
import argparse
import html
import json
import os
import re
import shutil
import sys

try:
    from PIL import Image, ImageChops, ImageFilter
except ImportError:  # ohne Pillow: nur gleich/ungleich
    Image = None

SCHWELLE_PUNKT = 24
SCHWELLE_ANTEIL = 0.0002
HOME_BALKEN = 0.02   # unterster Anteil der Bildhöhe, den der Vergleich auslässt


def laeufe(wurzel):
    return sorted(d for d in os.listdir(wurzel)
                  if re.fullmatch(r"\d{4}-\d\d-\d\d_\d{4}", d) and os.path.exists(os.path.join(wurzel, d, "lauf.json")))


def unterschied(a, b):
    """Maske der Bildpunkte, die sich zwischen zwei gleich großen Bildern unterscheiden."""
    return ImageChops.difference(a, b).convert("L").point(lambda v: 255 if v > SCHWELLE_PUNKT else 0)


def bewegung(pfad, groesse):
    """Was sich im selben Lauf binnen 0,7 s bewegt hat (aus bewegt/), etwas verbreitert; sonst None."""
    zweit = os.path.join(os.path.dirname(pfad), "bewegt", os.path.basename(pfad))
    if not os.path.exists(zweit):
        return None
    a, b = Image.open(pfad).convert("RGB"), Image.open(zweit).convert("RGB")
    if a.size != b.size or a.size != groesse:
        return None
    return unterschied(a, b).filter(ImageFilter.MaxFilter(15))


def vergleiche(alt, neu, diff_datei):
    """Anteil geänderter Bildpunkte (0 = gleich). Schreibt bei Änderung ein Unterschiedsbild."""
    if Image is None:
        with open(alt, "rb") as a, open(neu, "rb") as b:
            return 0.0 if a.read() == b.read() else 1.0
    a = Image.open(alt).convert("RGB")
    b = Image.open(neu).convert("RGB")
    if a.size != b.size:
        return 1.0
    d = unterschied(a, b)
    for m in (bewegung(alt, a.size), bewegung(neu, b.size)):
        if m is not None:
            d = ImageChops.subtract(d, m)
    unten = int(d.size[1] * (1 - HOME_BALKEN))
    d.paste(0, (0, unten, d.size[0], d.size[1]))
    anteil = d.histogram()[255] / (d.size[0] * unten)
    if anteil > SCHWELLE_ANTEIL:
        blass = Image.blend(b, Image.new("RGB", b.size, (255, 255, 255)), 0.6)
        rot = Image.new("RGB", b.size, (230, 30, 30))
        Image.composite(rot, blass, d).save(diff_datei, optimize=True)
    return anteil


def main():
    p = argparse.ArgumentParser()
    p.add_argument("ordner")
    p.add_argument("--zeit", default="")
    p.add_argument("--stand", default="")
    p.add_argument("--ziele", nargs="*", default=[])
    a = p.parse_args()

    ordner = os.path.abspath(a.ordner)
    wurzel = os.path.dirname(ordner)
    name = os.path.basename(ordner)
    bilder = sorted(f for f in os.listdir(ordner) if f.endswith(".png"))
    reihenfolge = {z: i for i, z in enumerate(a.ziele)}
    bilder.sort(key=lambda f: (reihenfolge.get(f[:-4].split("~")[0], 10_000), f))

    frueher = [l for l in laeufe(wurzel) if l < name]
    vorher = frueher[-1] if frueher else None
    teil = False
    if vorher:
        with open(os.path.join(wurzel, vorher, "lauf.json"), encoding="utf-8") as f:
            alt_lauf = json.load(f)
        alt_bilder = set(alt_lauf["bilder"])
        # Ein Teil-Lauf (--nur) vergleicht nur seine Ziele; „weg“ gibt es dann nicht. Gezählt werden Ziele, nicht
        # Bilder: Ein Teil-Lauf mit --dunkel hat Bilder, die der hell-Lauf davor nicht hatte.
        def ziele(namen):
            return {n[:-4].split("~")[0] for n in namen}
        teil = ziele(bilder) < ziele(alt_bilder)

    geaendert, neu, gleich, weg = [], [], [], []
    if vorher:
        os.makedirs(os.path.join(ordner, "unterschied"), exist_ok=True)
        for b in bilder:
            alt_pfad = os.path.join(wurzel, vorher, b)
            if not os.path.exists(alt_pfad):
                neu.append(b)
                continue
            anteil = vergleiche(alt_pfad, os.path.join(ordner, b), os.path.join(ordner, "unterschied", b))
            (geaendert if anteil > SCHWELLE_ANTEIL else gleich).append((b, anteil))
        if not teil:
            weg = sorted(alt_bilder - set(bilder))
        # Alte Bilder für den Bogen daneben legen (der Bogen soll allein lesbar bleiben).
        if geaendert or weg:
            os.makedirs(os.path.join(ordner, "vorher"), exist_ok=True)
            for b, _ in geaendert:
                shutil.copy2(os.path.join(wurzel, vorher, b), os.path.join(ordner, "vorher", b))
            for b in weg:
                shutil.copy2(os.path.join(wurzel, vorher, b), os.path.join(ordner, "vorher", b))

    with open(os.path.join(ordner, "lauf.json"), "w", encoding="utf-8") as f:
        json.dump({"bilder": bilder, "zeit": a.zeit, "stand": a.stand, "vorher": vorher,
                   "geaendert": [b for b, _ in geaendert], "neu": neu, "weg": weg}, f, ensure_ascii=False, indent=1)

    def titel(b):
        z = b[:-4]
        return z.replace("~dunkel", " (dunkel)")

    def karte(b, quelle="", unter=""):
        q = html.escape(quelle + b)
        return (f'<figure><a href="{q}"><img loading="lazy" src="{q}" alt=""></a>'
                f'<figcaption><b>{html.escape(titel(b))}</b>{unter}</figcaption></figure>')

    teile = []
    if not vorher:
        kopf = f"Erster Lauf: {len(bilder)} Bilder"
        teile.append('<section><div class="raster">' + "".join(karte(b) for b in bilder) + "</div></section>")
    else:
        kopf = (f"Verglichen mit {vorher}: {len(geaendert)} geändert, {len(neu)} neu, {len(weg)} weg, "
                f"{len(gleich)} gleich" + (" (Teil-Lauf)" if teil else ""))
        if geaendert:
            zeilen = []
            for b, anteil in sorted(geaendert, key=lambda x: -x[1]):
                prozent = f"{anteil * 100:.2f} % der Punkte" if Image is not None else "anders"
                diff = (f'<figure><a href="unterschied/{html.escape(b)}"><img loading="lazy" src="unterschied/'
                        f'{html.escape(b)}" alt=""></a><figcaption>Unterschied</figcaption></figure>'
                        if os.path.exists(os.path.join(ordner, "unterschied", b)) else "")
                zeilen.append(f'<div class="vergleich"><h3>{html.escape(titel(b))} <span>{prozent}</span></h3>'
                              f'<div class="drei">{karte(b, "vorher/", " · vorher")}{karte(b, "", " · jetzt")}{diff}'
                              f"</div></div>")
            teile.append("<section><h2>Geändert</h2>" + "".join(zeilen) + "</section>")
        if neu:
            teile.append('<section><h2>Neu</h2><div class="raster">' + "".join(karte(b) for b in neu) + "</div></section>")
        if weg:
            teile.append('<section><h2>Weg</h2><div class="raster">'
                         + "".join(karte(b, "vorher/") for b in weg) + "</div></section>")
        if not (geaendert or neu or weg):
            teile.append('<section><p class="ruhig">Nichts geändert.</p></section>')
        if gleich:
            teile.append('<section><h2>Gleich</h2><p class="liste">'
                         + ", ".join(f'<a href="{html.escape(b)}">{html.escape(titel(b))}</a>' for b, _ in gleich)
                         + "</p></section>")

    seite = f"""<!doctype html>
<html lang="de"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Scotty · Rundgang {html.escape(name)}</title>
<style>
:root {{ color-scheme: light dark; --grund: #f4f4f2; --karte: #fff; --text: #1d1d1f; --leise: #6e6e73; --linie: #d8d8d4; }}
@media (prefers-color-scheme: dark) {{ :root {{ --grund: #161617; --karte: #222224; --text: #f2f2f2; --leise: #9a9aa0; --linie: #38383c; }} }}
* {{ box-sizing: border-box; }}
body {{ margin: 0; padding: 28px 32px 60px; background: var(--grund); color: var(--text);
        font: 15px/1.45 -apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, sans-serif; }}
header {{ margin-bottom: 26px; }}
h1 {{ font-size: 24px; margin: 0 0 4px; letter-spacing: -0.01em; }}
header p {{ margin: 2px 0; color: var(--leise); }}
header .zahl {{ color: var(--text); font-weight: 600; }}
h2 {{ font-size: 17px; margin: 30px 0 12px; padding-bottom: 6px; border-bottom: 1px solid var(--linie); }}
h3 {{ font-size: 15px; margin: 0 0 8px; }}
h3 span {{ font-weight: 400; color: var(--leise); }}
.raster {{ display: grid; grid-template-columns: repeat(auto-fill, minmax(170px, 1fr)); gap: 18px 14px; }}
.drei {{ display: grid; grid-template-columns: repeat(3, minmax(0, 220px)); gap: 14px; }}
.vergleich {{ margin-bottom: 26px; }}
figure {{ margin: 0; }}
img {{ width: 100%; display: block; border-radius: 14px; border: 1px solid var(--linie); background: var(--karte); }}
figcaption {{ font-size: 12.5px; color: var(--leise); margin-top: 6px; word-break: break-word; }}
figcaption b {{ color: var(--text); font-weight: 600; }}
.liste {{ color: var(--leise); line-height: 1.8; }}
.liste a {{ color: inherit; }}
.ruhig {{ color: var(--leise); }}
</style></head><body>
<header><h1>Bildschirm-Rundgang {html.escape(name)}</h1>
<p class="zahl">{html.escape(kopf)}</p>
<p>Stand {html.escape(a.stand)} · Uhr der Demo {html.escape(a.zeit)} · Europe/Berlin · iPhone 17 Pro</p></header>
{"".join(teile)}
</body></html>
"""
    ziel = os.path.join(ordner, "kontaktbogen.html")
    with open(ziel, "w", encoding="utf-8") as f:
        f.write(seite)
    print(kopf)
    print(f"Kontaktbogen: {os.path.relpath(ziel)}")


if __name__ == "__main__":
    sys.exit(main())
