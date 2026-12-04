#!/usr/bin/env python3
"""BLS-Tabelle (xlsx) ohne Zusatzpakete lesen: Arbeitsblätter, Kopfzeile, Zeilen.

Aufruf: python3 -I lesen.py DATEI.xlsx [--kopf]   (gibt Blattnamen, Spaltenzahl und die ersten Zeilen aus)
Als Modul: zeilen(pfad, blatt=0) liefert Listen mit Zellwerten (Text oder Zahl als Text).
Die xlsx-Datei ist ein Zip mit XML; hier wird nur gelesen, nichts ausgeführt.
"""
import re
import sys
import zipfile
import xml.etree.ElementTree as ET

NS = "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}"


def _spalte(ref):
    n = 0
    for c in re.match(r"[A-Z]+", ref).group(0):
        n = n * 26 + ord(c) - 64
    return n - 1


def blaetter(pfad):
    with zipfile.ZipFile(pfad) as z:
        wb = ET.fromstring(z.read("xl/workbook.xml"))
        return [s.get("name") for s in wb.iter(NS + "sheet")]


def zeilen(pfad, blatt=0):
    with zipfile.ZipFile(pfad) as z:
        texte = []
        if "xl/sharedStrings.xml" in z.namelist():
            with z.open("xl/sharedStrings.xml") as f:
                for _, el in ET.iterparse(f):
                    if el.tag == NS + "si":
                        texte.append("".join(t.text or "" for t in el.iter(NS + "t")))
                        el.clear()
        with z.open(f"xl/worksheets/sheet{blatt + 1}.xml") as f:
            for _, el in ET.iterparse(f):
                if el.tag != NS + "row":
                    continue
                zeile = []
                for c in el.iter(NS + "c"):
                    i = _spalte(c.get("r"))
                    v = c.find(NS + "v")
                    if c.get("t") == "inlineStr":
                        wert = "".join(t.text or "" for t in c.iter(NS + "t"))
                    elif v is None:
                        wert = ""
                    elif c.get("t") == "s":
                        wert = texte[int(v.text)]
                    else:
                        wert = v.text or ""
                    while len(zeile) <= i:
                        zeile.append("")
                    zeile[i] = wert
                el.clear()
                yield zeile


if __name__ == "__main__":
    pfad = sys.argv[1]
    print("Blätter:", blaetter(pfad))
    for n, z in enumerate(zeilen(pfad)):
        if n == 0:
            print(len(z), "Spalten")
            print(" | ".join(f"{i}:{t}" for i, t in enumerate(z[:60])))
        elif n <= 3:
            print([x[:28] for x in z[:16]])
        else:
            break
