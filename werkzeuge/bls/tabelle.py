# Ergänzt app/Kern/Ernaehrung/Naehrwerte.json um ausgewählte Einträge des Bundeslebensmittelschlüssels (BLS 4.0,
# Max Rubner-Institut, CC BY 4.0). Werte je 100 g kommen aus app/Kern/Ernaehrung/BLS.json (Code → Werte); Name,
# Synonyme, Kategorie und Portionen sind hier von Hand gepflegt, weil der BLS keine Portionen und nur lange Namen kennt.
#
# Auswahl (2026-11-27): Gerichte und Backwaren, die im Alltag häufig vorkommen (schwäbisch, türkisch, Sushi, Fisch) und
# übliche deutsche Gerichte, die der USDA-Tabelle fehlen. Bewusst keine Einträge, deren Synonyme einen bestehenden
# Namen verdrängen würden (Test `BLSTabelleErweiterungTests`).
#
# Aufruf (idempotent; ersetzt alle Einträge mit Feld "bls"):  python3 werkzeuge/bls/tabelle.py
# Nach werkzeuge/naehrwerte/bau.py immer erneut laufen lassen, bau.py kennt die BLS-Einträge nicht.
import json, os

WURZEL = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BLS = os.path.join(WURZEL, "app/Kern/Ernaehrung/BLS.json")
ZIEL = os.path.join(WURZEL, "app/Kern/Ernaehrung/Naehrwerte.json")
QUELLE = "Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS) 4.0, Code %s (%s), CC BY 4.0"

# (id, Name, Synonyme mit |, BLS-Code, Portionen "wort=menge;…", Kategorie)
E = [
    # --- Backwaren und Kuchen
    ("boerek_spinat", "Börek mit Spinat und Schafskäse", "Börek|Spinat-Börek|Spinatbörek|Börek Spinat Käse|Blätterteigtasche mit Spinat", "X9A3000", "1 Stück=150;1 Stange=180", "backwaren"),
    ("boerek_hack", "Börek mit Hackfleisch", "Hackfleisch-Börek|Hackbörek|Blätterteigtasche mit Hackfleisch", "Y0A2000", "1 Stück=150", "backwaren"),
    ("blaetterteig_schinken_kaese", "Blätterteigtasche mit Käse und Schinken", "Schinken-Käse-Tasche|Käse-Schinken-Tasche|Schinken-Käse-Stange", "X9A3010", "1 Stück=110", "backwaren"),
    ("butterbrezel", "Butterbrezel", "Laugenbrezel mit Butter|Brezel mit Butter|Butterbreze|Butterbrezn|Butterbrezl", "X061410", "1 Brezel=110", "brot"),
    ("laugenstange_kaese", "Laugenstange mit Käse", "Käselaugenstange|Laugenbrötchen mit Käse|Laugengebäck mit Käse", "B723500", "1 Stück=100", "brot"),
    ("croissant_nougat", "Schokocroissant", "Schoko-Croissant|Nougatcroissant|Croissant mit Nuss-Nougat-Füllung|Croissant mit Schokolade", "D771700", "1 Croissant=80", "backwaren"),
    ("berliner", "Berliner", "Krapfen|Kreppel|Berliner mit Marmelade|Berliner Pfannkuchen", "D7A6200", "1 Stück=70", "kuchen"),
    ("muffin_schoko", "Schokomuffin", "Muffin|Schokoladenmuffin|Schoko-Muffin", "D400400", "1 Muffin=90", "kuchen"),
    ("brownie", "Brownie", "Brownies", "D4A2000", "1 Stück=60", "kuchen"),
    ("waffel", "Waffel", "Waffeln|Herzwaffel|Belgische Waffel", "D621000", "1 Waffel=60", "kuchen"),
    ("streuselkuchen", "Streuselkuchen", "Streusel|Butterstreusel", "D461500", "1 Stück=100", "kuchen"),
    ("bienenstich", "Bienenstich", "", "D461300", "1 Stück=100", "kuchen"),
    ("apfelstrudel", "Apfelstrudel", "Strudel|Wiener Apfelstrudel", "D540100", "1 Stück=150", "kuchen"),
    ("apfeltasche", "Apfeltasche", "Apfeltasche Blätterteig", "D7A7800", "1 Stück=110", "kuchen"),
    ("franzbroetchen", "Franzbrötchen", "", "D7A7200", "1 Stück=90", "kuchen"),
    ("zimtschnecke", "Zimtschnecke", "Zimtschnecken|Cinnamon Roll", "D7A5300", "1 Stück=90", "kuchen"),
    ("streuselschnecke", "Streuselschnecke", "", "D750200", "1 Stück=90", "kuchen"),
    ("rosinenbroetchen", "Rosinenbrötchen", "Rosinenschnecke|Rosinenweck", "D7A5500", "1 Brötchen=60", "kuchen"),
    ("amerikaner", "Amerikaner", "", "D750100", "1 Stück=80", "kuchen"),
    ("nussecke", "Nussecke", "Nussecken", "D733600", "1 Stück=80", "kuchen"),
    ("quarkbaellchen", "Quarkbällchen", "Quarkkrapfen", "D7A6600", "1 Stück=25;5 Stück=125", "kuchen"),
    # --- Schwäbisches und Deutsches
    ("maultaschen_geschmaelzt", "Maultaschen geschmälzt", "geschmälzte Maultaschen|Maultaschen in Butter|Maultaschen geröstet|Maultaschen mit Schmelze", "X760212", "1 Portion (2 große)=250;3 Stück=300", "gericht"),
    ("maultaschen_ei", "Maultaschen mit Ei", "Maultaschen gebraten mit Ei|Maultaschen mit Rührei|Maultaschen-Pfanne", "X760812", "1 Portion=300", "gericht"),
    ("maultaschen_zwiebeln", "Maultaschen mit Zwiebeln", "Maultaschen mit Schmelzzwiebeln|Maultaschen mit Röstzwiebeln", "X760312", "1 Portion=300", "gericht"),
    ("maultaschen_bruehe", "Maultaschen in Brühe", "Maultaschensuppe|Maultaschen in der Brühe", "X760912", "1 Teller=400", "suppe"),
    ("krautspaetzle", "Krautspätzle", "Spätzle mit Sauerkraut", "X711343", "1 Portion=350", "gericht"),
    ("linsen_spaetzle", "Linsen mit Spätzle", "Linsen und Spätzle|Linseneintopf mit Spätzle|Linsen mit Spätzle und Würstchen", "X463453", "1 Teller=400", "gericht"),
    ("schupfnudeln", "Schupfnudeln gebraten", "Schupfnudeln|Bubespitzle|Fingernudeln", "X659112", "1 Portion=250", "beilage"),
    ("kartoffelsalat_schwaebisch", "Kartoffelsalat schwäbisch", "Schwäbischer Kartoffelsalat|Kartoffelsalat mit Brühe|Kartoffelsalat mit Essig und Öl|Kartoffelsalat ohne Mayo", "X1A2010", "1 Portion=250", "beilage"),
    ("kartoffelpuffer", "Kartoffelpuffer", "Reibekuchen|Reiberdatschi|Kartoffelpfannkuchen|Latkes", "X655022", "1 Stück=80;3 Stück=240", "beilage"),
    ("roesti", "Rösti", "Berner Rösti|Kartoffelrösti", "X656362", "1 Portion=200", "beilage"),
    ("gnocchi", "Gnocchi", "Gnocchi gekocht", "K270032", "1 Portion=250", "beilage"),
    ("kartoffelknoedel", "Kartoffelknödel", "Kartoffelklöße|Klöße|Kloß|Thüringer Klöße", "K241232", "1 Kloß=100;2 Klöße=200", "beilage"),
    ("kartoffelgratin", "Kartoffelgratin", "Gratin|Kartoffelauflauf|Gratin dauphinois", "X640053", "1 Portion=250", "beilage"),
    ("flammkuchen", "Flammkuchen", "Flammkuchen Elsässer Art|Tarte flambée", "X934412", "1 Flammkuchen=350;1 Stück=90", "gericht"),
    ("zwiebelkuchen", "Zwiebelkuchen", "Zwiebelkuchen mit Speck", "X916163", "1 Stück=200", "gericht"),
    ("quiche", "Quiche", "Gemüsequiche", "X503412", "1 Stück=150", "gericht"),
    ("koenigsberger_klopse", "Königsberger Klopse", "Klopse|Fleischbällchen in Soße|Kalbsbällchen in Soße|Hackbällchen in Soße|Fleischklößchen in Soße", "Y036322", "1 Portion (4 Klopse)=250", "gericht"),
    ("sauerbraten", "Sauerbraten", "Sauerbraten mit Soße|Rheinischer Sauerbraten", "Y162212", "1 Portion=250", "gericht"),
    ("schlachtplatte", "Schlachtplatte", "Schlachtplatte mit Sauerkraut|Blut- und Leberwurst mit Sauerkraut|Schlachtschüssel", "Y015132", "1 Portion=450", "gericht"),
    ("wuerstchen_kartoffelsalat", "Würstchen mit Kartoffelsalat", "Wiener mit Kartoffelsalat|Würstchen und Kartoffelsalat|Bockwurst mit Kartoffelsalat", "Y914132", "1 Portion=350", "gericht"),
    ("bratwurst_kartoffelsalat", "Bratwurst mit Kartoffelsalat", "Rote Wurst mit Kartoffelsalat|Bratwurst und Kartoffelsalat", "Y942132", "1 Portion=350", "gericht"),
    # --- Fleisch und Wurst
    ("schnitzel_natur", "Schnitzel natur", "Schweineschnitzel natur|Naturschnitzel", "Y332212", "1 Schnitzel=150", "fleisch"),
    ("putenschnitzel_natur", "Putenschnitzel natur", "Putenschnitzel", "Y583212", "1 Schnitzel=150", "fleisch"),
    ("cordon_bleu", "Cordon bleu", "Cordon Bleu vom Schwein|Schnitzel Cordon bleu", "Y332832", "1 Stück=200", "fleisch"),
    ("gyros", "Gyros", "Gyros vom Schwein|Gyrosfleisch", "Y384112", "1 Portion=200", "fleisch"),
    ("leberkaese", "Leberkäse", "Fleischkäse|Leberkäs|Fleischkäs|Leberkäse gebraten", "W256162", "1 Scheibe=150", "wurst"),
    ("blutwurst", "Blutwurst", "Hausmacher Blutwurst|Schwarzwurst|Blunzn", "W343400", "1 Stück=130", "wurst"),
    ("leberwurst_hausmacher", "Hausmacher Leberwurst", "Leberwurst warm|Leberwurst vom Metzger|Hausmacher Leberwürste", "W880400", "1 Wurst=130;2 Würste=260", "wurst"),
    ("fleischsalat", "Fleischsalat", "Fleischsalat mit Mayo", "W985000", "1 Portion=100", "wurst"),
    # --- Fisch
    ("seelachs_paniert", "Seelachsfilet paniert", "Seelachs paniert|Fischfilet paniert|Backfisch|Fisch paniert|panierter Fisch", "Y623312", "1 Filet=160", "fisch"),
    ("fischfrikadelle", "Fischfrikadelle", "Fischfrikadellen|Fischbulette", "Y691432", "1 Stück=90", "fisch"),
    ("matjes", "Matjes mit Zwiebeln", "Matjes|Matjesfilet|Matjeshering", "Y610610", "1 Portion=150", "fisch"),
    ("schlemmerfilet", "Schlemmerfilet", "Schlemmerfilet Bordelaise|Fisch mit Kruste", "T935262", "1 Packung=380;1 halbe Packung=190", "fisch"),
    ("fisch_curry", "Fisch-Curry", "Fischcurry|Fish Curry|Curry mit Fisch|Goa Fisch Curry", "Y692423", "1 Portion=300", "gericht"),
    ("lammcurry", "Lammcurry", "Lamm-Curry|Curry mit Lamm", "Y446123", "1 Portion=300", "gericht"),
    ("sushi_lachs", "Sushi mit Lachs", "Lachs-Sushi|Lachs-Maki|Lachs-Nigiri|Maki mit Lachs|Nigiri mit Lachs", "Y627112", "1 Stück=30;6 Stück=180", "gericht"),
    ("sushi_vegetarisch", "Sushi vegetarisch", "Gemüse-Sushi|Avocado-Maki|Gurken-Maki|Maki vegetarisch", "X8A1090", "1 Stück=25;6 Stück=150", "gericht"),
    # --- Weitere Gerichte
    ("pizza_funghi", "Pizza Funghi", "Pizza mit Champignons|Pizza mit Pilzen", "X912133", "1 Pizza=350;1 Stück=90", "gericht"),
    ("pizza_vier_kaese", "Pizza Quattro Formaggi", "Vier-Käse-Pizza|Pizza vier Käse", "X912233", "1 Pizza=330;1 Stück=85", "gericht"),
    ("pizza_stagioni", "Pizza Quattro Stagioni", "Pizza Vier Jahreszeiten", "X914233", "1 Pizza=400;1 Stück=100", "gericht"),
    ("pizzabaguette", "Pizzabaguette", "Baguette überbacken|Pizza-Baguette", "X987112", "1 Stück=125", "gericht"),
    ("ravioli", "Ravioli in Tomatensoße", "Ravioli|Ravioli mit Fleischfüllung", "X703012", "1 Teller=300", "gericht"),
    ("tortellini", "Tortellini gekocht", "Tortellini|Tortelloni", "E609232", "1 Teller=250", "beilage"),
    ("risotto", "Risotto", "Risotto mit Parmesan|Risotto Milanese", "X850133", "1 Portion=300", "gericht"),
    ("fruehlingsrolle", "Frühlingsrolle", "Frühlingsrollen|Spring Roll", "X922143", "1 Stück=60;4 Stück=240", "gericht"),
    ("omelett", "Omelett", "Omelette|Eieromelett", "Y730163", "aus 2 Eiern=120;aus 3 Eiern=180", "fruehstueck"),
    ("omelett_kaese", "Käseomelett", "Omelett mit Käse", "Y730243", "aus 2 Eiern=140;aus 3 Eiern=200", "fruehstueck"),
    ("kartoffelsuppe", "Kartoffelsuppe", "Kartoffelcremesuppe", "X449613", "1 Teller=350", "suppe"),
    ("gulaschsuppe", "Gulaschsuppe", "", "X456133", "1 Teller=350", "suppe"),
    ("kuerbissuppe", "Kürbissuppe", "Kürbiscremesuppe", "X445863", "1 Teller=350", "suppe"),
    ("wurstsalat", "Wurstsalat", "Wurstsalat bayerisch|Wurstsalat mit Zwiebeln", "X1A7010", "1 Portion=250", "salat"),
    ("wurstsalat_schweizer", "Schweizer Wurstsalat", "Straßburger Wurstsalat|Wurstsalat mit Käse", "X1A7030", "1 Portion=250", "salat"),
    ("krautsalat", "Krautsalat", "Weißkrautsalat|Coleslaw", "X238310", "1 Portion=150", "salat"),
    # --- Soßen, Beilagen, Süßes
    ("pilzrahmsosse", "Pilzrahmsoße", "Pilzsoße|Champignonsoße|Champignonrahmsoße|Rahmsoße mit Pilzen|Jägersoße", "X322243", "1 Portion=150", "sosse"),
    ("remoulade", "Remoulade", "Remouladensoße|Remouladensauce", "Q999000", "1 EL=15;1 Schälchen=40", "sosse"),
    ("zwiebeln_gebraten", "Zwiebeln gebraten", "gebratene Zwiebeln|Schmelzzwiebeln|Röstzwiebeln frisch|Zwiebelschmelze", "X548163", "1 Portion=50", "gemuese"),
    ("griessbrei", "Grießbrei", "Grießpudding|Griesbrei", "X951113", "1 Schale=250", "suess"),
    ("rote_gruetze", "Rote Grütze", "", "Y855053", "1 Schale=150", "suess"),
]


def portionen(text):
    aus = []
    for teil in [t for t in text.split(";") if t.strip()]:
        w, m = teil.rsplit("=", 1)
        aus.append({"wort": w.strip(), "menge": float(m)})
    return aus


bls = {x["c"]: x for x in json.load(open(BLS))["eintraege"]}
tab = json.load(open(ZIEL))
alt = [o for o in tab["eintraege"] if "bls" not in o]
alte_ids = {o["id"] for o in alt}
neu = []
for i, name, syn, code, port, kat in E:
    b = bls.get(code)
    if b is None: raise SystemExit("BLS-Code fehlt: %s (%s)" % (code, i))
    if i in alte_ids: raise SystemExit("id schon vergeben: %s" % i)
    neu.append({"id": i, "name": name, "synonyme": [s for s in syn.split("|") if s], "kategorie": kat,
                "einheit": "g", "getraenk": False,
                "kcal": round(b["k"]), "eiweiss": round(b["e"], 1), "kh": round(b["h"], 1), "fett": round(b["f"], 1),
                "quelle": QUELLE % (code, b["n"].strip()), "portionen": portionen(port), "bls": code})
ids = [o["id"] for o in alt + neu]
assert len(ids) == len(set(ids)), [i for i in ids if ids.count(i) > 1]

tab["eintraege"] = alt + neu
q = tab["quelle"].split(" Ausgewählte Gerichte")[0]
tab["quelle"] = q + (" Ausgewählte Gerichte und Backwaren (Feld bls): Max Rubner-Institut (2025), Bundeslebensmittelschlüssel"
                     " (BLS) 4.0, DOI 10.25826/Data20251217-134202-0, CC BY 4.0.")
kopf = {k: v for k, v in tab.items() if k != "eintraege"}
zeilen = ",\n".join("  " + json.dumps(o, ensure_ascii=False) for o in tab["eintraege"])
text = json.dumps(kopf, ensure_ascii=False, indent=1)[:-2] + ',\n "eintraege": [\n' + zeilen + "\n ]\n}\n"
json.loads(text)
open(ZIEL, "w").write(text)
print(len(alt), "eigene +", len(neu), "BLS-Einträge =", len(alt) + len(neu))
