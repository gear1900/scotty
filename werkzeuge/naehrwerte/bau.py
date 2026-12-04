# Baut app/Kern/Ernaehrung/Naehrwerte.json aus USDA FoodData Central SR Legacy (gemeinfrei).
import json, sys
idx = json.load(open(sys.argv[1]))
ziel = sys.argv[2]

def finde(prefix):
    if prefix.isdigit():
        return prefix, idx[prefix]
    k = [(fid, v) for fid, v in idx.items() if v["desc"].lower().startswith(prefix.lower())]
    if not k:
        return None, None
    k.sort(key=lambda x: len(x[1]["desc"]))
    return k[0]

# (id, name, synonyme, usda, portionen, kategorie, [optionen])
# portionen: "wort=menge;wort=menge" ; einheit ml bei Getränken (opt "ml", dichte d)
G = []
def e(i, name, syn, usda, port, kat, **o):
    G.append(dict(id=i, name=name, syn=syn, usda=usda, port=port, kat=kat, **o))

# --- Brot & Backwaren
e("vollkornbrot", "Vollkornbrot", "Vollkorn|Weizenvollkornbrot|Körnerbrot", "Bread, whole-wheat, commercially prepared", "1 Scheibe=45;2 Scheiben=90", "brot")
e("mischbrot", "Mischbrot", "Brot|Graubrot|Bauernbrot|Weizenmischbrot", "Bread, wheat", "1 Scheibe=45;2 Scheiben=90", "brot")
e("roggenbrot", "Roggenbrot", "Roggenmischbrot", "Bread, rye", "1 Scheibe=45;2 Scheiben=90", "brot")
e("pumpernickel", "Pumpernickel", "Schwarzbrot", "Bread, pumpernickel", "1 Scheibe=40", "brot")
e("mehrkornbrot", "Mehrkornbrot", "Dreikornbrot|Fünfkornbrot", "Bread, multi-grain (includes whole-grain)", "1 Scheibe=45", "brot")
e("toast", "Toastbrot", "Toast|Weißbrot|Sandwichbrot", "Bread, white, commercially prepared (includes", "1 Scheibe=25;2 Scheiben=50", "brot")
e("toast_getoastet", "Toast getoastet", "Toastscheibe", "Bread, white, commercially prepared, toasted", "1 Scheibe=22", "brot")
e("baguette", "Baguette", "Ciabatta|Weißbrot|Sauerteigbrot|Stangenweißbrot", "Bread, french or vienna (includes sourdough)", "1 Stück (1/4 Stange)=60;1 Scheibe=20", "brot")
e("broetchen", "Brötchen", "Semmel|Weck|Wecken|Schrippe|Kaiserbrötchen|Weizenbrötchen|Rundstück", "Rolls, hard (includes kaiser)", "1 Brötchen=55;2 Brötchen=110", "brot")
e("vollkornbroetchen", "Vollkornbrötchen", "Körnerbrötchen|Dinkelbrötchen", "Bread, whole-wheat, commercially prepared", "1 Brötchen=65", "brot", quelle_zusatz="Werte von Vollkornbrot")
e("burgerbroetchen", "Burgerbrötchen", "Hot-Dog-Brötchen|Bun|Burger Bun", "Rolls, hamburger or hotdog, plain", "1 Brötchen=50", "brot")
e("brezel", "Laugenbrezel", "Brezel|Breze|Brezn|Laugenstange|Laugenbrötchen", "Pretzels, soft", "1 Brezel=80", "brot")
e("croissant", "Croissant", "Buttercroissant|Hörnchen", "Croissants, butter", "1 Croissant=60", "backwaren")
e("bagel", "Bagel", "", "Bagels, plain, enriched, with calcium propionate (includes onion, poppy, sesame)", "1 Bagel=100", "brot")
e("knaeckebrot", "Knäckebrot", "Knäcke", "Crackers, crispbread, rye", "1 Scheibe=10;2 Scheiben=20", "brot")
e("pita", "Fladenbrot", "Pita|Pitabrot|Türkisches Brot", "Bread, pita, white, enriched", "1 Viertel Fladenbrot=100;1 Pita=60", "brot")
e("wrap", "Tortilla-Wrap", "Wrap|Weizentortilla|Tortilla", "Tortillas, ready-to-bake or -fry, flour, refrigerated", "1 Wrap=60", "brot")
e("haferflocken", "Haferflocken", "Hafer|Oats|Porridge trocken|Overnight Oats trocken", "Cereals, oats, regular and quick, not fortified, dry", "1 Portion=50;1 EL=10", "getreide")
e("haferbrei", "Haferbrei", "Porridge|Oatmeal|Haferschleim", "Cereals, oats, regular and quick and instant, unenriched, cooked with water", "1 Schale=250", "getreide")
e("muesli", "Müsli", "Früchtemüsli|Bircher|Bircher-Müsli|Basismüsli|Schokomüsli", "W:muesli", "1 Portion=60", "getreide")
e("granola", "Knuspermüsli", "Granola|Crunchy|Knuspermüsli Schoko", "172975", "1 Portion=50", "getreide")
e("cornflakes", "Cornflakes", "Frühstücksflocken|Flakes", "Cereals ready-to-eat, RALSTON Corn Flakes", "1 Portion=30", "getreide")
e("reiswaffel", "Reiswaffel", "Reiswaffeln", "Snacks, rice cakes, brown rice, plain", "1 Waffel=8", "snack")
e("zwieback", "Zwieback", "", "Zwieback", "1 Stück=10", "brot")

# --- Getreide, Beilagen
e("nudeln_gekocht", "Nudeln gekocht", "Nudeln|Pasta|Spaghetti|Penne|Fusilli|Makkaroni|Tagliatelle|Farfalle|Rigatoni", "Pasta, cooked, enriched, without added salt", "1 Teller=250;1 Portion Beilage=180;1 kleiner Teller=150", "beilage", rf="sosse")
e("nudeln_roh", "Nudeln roh", "Pasta trocken|Nudeln trocken|Spaghetti roh", "Pasta, dry, enriched", "1 Portion=100;1 kleine Portion=75", "beilage")
e("vollkornnudeln", "Vollkornnudeln gekocht", "Vollkornpasta|Vollkornspaghetti", "Pasta, whole-wheat, cooked", "1 Teller=250", "beilage", rf="sosse")
e("eiernudeln", "Eiernudeln gekocht", "Bandnudeln|Eierspätzle", "Noodles, egg, cooked, enriched, with added salt", "1 Teller=250", "beilage", rf="sosse")
e("spaetzle", "Spätzle", "Käsespätzle ohne Käse|Knöpfle", "Noodles, egg, cooked, enriched, with added salt", "1 Portion=200", "beilage", quelle_zusatz="Werte von gekochten Eiernudeln")
e("reisnudeln", "Reisnudeln gekocht", "Glasnudeln|Mie-Nudeln", "Rice noodles, cooked", "1 Portion=200", "beilage")
e("reis", "Reis gekocht", "Reis|Basmatireis|Jasminreis|Langkornreis|weißer Reis", "Rice, white, long-grain, regular, enriched, cooked", "1 Portion=180;1 Schale=150;1 Teller=250", "beilage")
e("reis_roh", "Reis roh", "Reis trocken|Reis ungekocht", "Rice, white, long-grain, regular, raw, enriched", "1 Portion=70", "beilage")
e("vollkornreis", "Vollkornreis gekocht", "Naturreis|brauner Reis", "Rice, brown, long-grain, cooked", "1 Portion=180", "beilage")
e("couscous", "Couscous gekocht", "Couscous", "Couscous, cooked", "1 Portion=180", "beilage")
e("bulgur", "Bulgur gekocht", "Bulgur", "Bulgur, cooked", "1 Portion=180", "beilage")
e("quinoa", "Quinoa gekocht", "Quinoa", "Quinoa, cooked", "1 Portion=180", "beilage")
e("kartoffeln", "Kartoffeln gekocht", "Kartoffel|Salzkartoffeln|Pellkartoffeln|Erdäpfel", "Potatoes, boiled, cooked in skin, flesh, without salt", "1 Kartoffel=80;1 Portion=250", "beilage")
e("ofenkartoffel", "Ofenkartoffel", "Backkartoffel|Folienkartoffel", "Potatoes, baked, flesh and skin, without salt", "1 Kartoffel=200", "beilage")
e("kartoffelpueree", "Kartoffelpüree", "Püree|Kartoffelbrei|Stampf", "Potatoes, mashed, home-prepared, whole milk and butter added", "1 Portion=200", "beilage")
e("pommes", "Pommes frites", "Pommes|Fritten|Fries|Pommes Frites", "Fast foods, potato, french fried in vegetable oil", "1 kleine Portion=100;1 mittlere Portion=150;1 große Portion=200", "beilage")
e("bratkartoffeln", "Bratkartoffeln", "Röstkartoffeln|Ofenkartoffeln Spalten|Kartoffelspalten|Wedges", "Potatoes, hash brown, home-prepared", "1 Portion=200", "beilage", rf="oel")
e("kroketten", "Kroketten", "Kartoffelkroketten", "Potatoes, frozen, french fried, par fried, extruded, prepared, heated in oven, without salt", "5 Stück=100", "beilage")
e("kartoffelsalat", "Kartoffelsalat", "Kartoffelsalat mit Mayo", "Potato salad, home-prepared", "1 Portion=200", "beilage")
e("kartoffelchips", "Kartoffelchips", "Chips|Crisps", "Snacks, potato chips, plain, salted", "1 Handvoll=30;1 Tüte 175 g=175", "snack")

# --- Milch, Käse, Ei
e("milch", "Milch 3,5 %", "Vollmilch|Milch|Kuhmilch", "Milk, whole, 3.25% milkfat, with added vitamin D", "1 Glas 0,25 l=250;1 Schuss=30;1 Tasse=200", "milch", ml=True, dichte=1.03)
e("milch_fettarm", "Milch 1,5 %", "fettarme Milch|Halbfettmilch", "Milk, reduced fat, fluid, 2% milkfat, with added vitamin A and vitamin D", "1 Glas 0,25 l=250;1 Schuss=30", "milch", ml=True, dichte=1.03)
e("milch_mager", "Magermilch", "entrahmte Milch|Milch 0,1 %|Milch 0,3 %", "Milk, nonfat, fluid, with added vitamin A and vitamin D (fat free or skim)", "1 Glas 0,25 l=250", "milch", ml=True, dichte=1.03)
e("buttermilch", "Buttermilch", "", "Milk, buttermilk, fluid, cultured, lowfat", "1 Glas 0,25 l=250;1 Becher 500 ml=500", "milch", ml=True, dichte=1.03)
e("kakao", "Kakao", "Schokomilch|Kakaogetränk|Kakao trinkfertig", "Milk, chocolate, fluid, commercial, reduced fat, with added vitamin A and vitamin D", "1 Glas 0,25 l=250;1 Tasse=200", "getraenk", ml=True, dichte=1.05)
e("kefir", "Kefir", "", "Kefir, lowfat, plain, LIFEWAY", "1 Glas 0,25 l=250;1 Becher 500 ml=500", "milch", ml=True, dichte=1.03)
e("hafermilch", "Haferdrink", "Hafermilch|Oatly|Haferdrink Barista", "W:hafermilch", "1 Glas 0,25 l=250;1 Schuss=30", "milch", ml=True)
e("sojadrink", "Sojadrink", "Sojamilch", "Soymilk, original and vanilla, with added calcium, vitamins A and D", "1 Glas 0,25 l=250", "milch", ml=True, dichte=1.03)
e("mandeldrink", "Mandeldrink ungesüßt", "Mandelmilch", "Beverages, almond milk, unsweetened, shelf stable", "1 Glas 0,25 l=250", "milch", ml=True)
e("joghurt", "Joghurt 3,5 %", "Naturjoghurt|Joghurt|Vollmilchjoghurt", "Yogurt, plain, whole milk", "1 Becher=150;1 Schale=200;1 EL=15", "milch")
e("joghurt_fettarm", "Joghurt 1,5 %", "fettarmer Joghurt|Joghurt mild", "Yogurt, plain, low fat", "1 Becher=150;1 Schale=200", "milch")
e("griechischer_joghurt", "Griechischer Joghurt 10 %", "Griechischer Joghurt|Joghurt griechische Art", "Yogurt, Greek, plain, whole milk", "1 Schale=150;1 EL=20", "milch", quelle_zusatz="US-Greek-Yogurt hat weniger Fett als deutscher 10-%-Joghurt")
e("fruchtjoghurt", "Fruchtjoghurt", "Erdbeerjoghurt|Joghurt mit Frucht", "Yogurt, fruit, low fat, 10 grams protein per 8 ounce", "1 Becher=150", "milch")
e("skyr", "Skyr", "Skyr natur", "W:skyr", "1 Becher=150;1 Schale=250;1 Becher 450 g=450", "milch")
e("magerquark", "Magerquark", "Quark|Speisequark mager", "W:magerquark", "1 Becher 250 g=250;1 Schale=150;1 EL=20", "milch")
e("speisequark", "Speisequark 20 %", "Quark 20 %|Sahnequark", "W:quark20", "1 Schale=150", "milch")
e("huettenkaese", "Hüttenkäse", "Körniger Frischkäse|Cottage Cheese", "Cheese, cottage, lowfat, 2% milkfat", "1 Becher=200;1 EL=20", "milch")
e("frischkaese", "Frischkäse", "Philadelphia|Doppelrahmfrischkäse", "Cheese, cream", "1 EL=20;1 Portion fürs Brot=25", "kaese")
e("frischkaese_leicht", "Frischkäse leicht", "Frischkäse light", "Cheese, cream, low fat", "1 EL=20", "kaese")
e("gouda", "Gouda", "Käse|Schnittkäse|Butterkäse|Tilsiter|Leerdammer", "Cheese, gouda", "1 Scheibe=25;2 Scheiben=50", "kaese")
e("edamer", "Edamer", "", "Cheese, edam", "1 Scheibe=25", "kaese")
e("emmentaler", "Emmentaler", "Bergkäse|Schweizer Käse|Appenzeller|Maasdamer", "Cheese, swiss", "1 Scheibe=25", "kaese")
e("cheddar", "Cheddar", "Burgerkäse|Schmelzkäsescheibe", "Cheese, cheddar (Includes", "1 Scheibe=20", "kaese")
e("mozzarella", "Mozzarella", "Büffelmozzarella|Pizzakäse", "Cheese, mozzarella, whole milk", "1 Kugel=125;1 Scheibe=25", "kaese")
e("parmesan", "Parmesan", "Grana Padano|Hartkäse gerieben|Reibekäse", "Cheese, parmesan, grated", "1 EL=7;1 Portion=15", "kaese")
e("feta", "Feta", "Schafskäse|Hirtenkäse|Weißkäse", "Cheese, feta", "1 Portion=50;1 Packung=200", "kaese")
e("camembert", "Camembert", "", "Cheese, camembert", "1 Ecke=30", "kaese")
e("brie", "Brie", "Weichkäse", "Cheese, brie", "1 Stück=30", "kaese")
e("ricotta", "Ricotta", "", "Cheese, ricotta, whole milk", "1 EL=25", "kaese")
e("butter", "Butter", "Süßrahmbutter|Kräuterbutter", "Butter, salted", "1 TL=5;1 Portion fürs Brot=10;1 EL=12", "fett")
e("margarine", "Margarine", "Halbfettmargarine|Streichfett|Rama", "Margarine-like, vegetable oil spread, 60% fat, tub", "1 TL=5;1 Portion fürs Brot=10", "fett")
e("sahne", "Sahne", "Schlagsahne|Rahm|Schlagobers", "Cream, fluid, heavy whipping", "1 Schuss=15;1 EL=15;1 Becher 200 g=200", "milch")
e("schmand", "Saure Sahne", "Schmand|Crème fraîche|Sauerrahm|Creme fraiche", "Cream, sour, cultured", "1 EL=20", "milch")
e("kaffeesahne", "Kaffeesahne", "Kondensmilch|Kaffeerahm", "Cream, fluid, light (coffee cream or table cream)", "1 Schuss=10;1 Kapsel=10", "milch")
e("ei", "Ei", "Hühnerei|Eier|rohes Ei", "Egg, whole, raw, fresh", "1 Ei (M)=55;2 Eier=110;3 Eier=165", "ei")
e("ei_gekocht", "Ei gekocht", "gekochtes Ei|Frühstücksei|hartgekochtes Ei", "Egg, whole, cooked, hard-boiled", "1 Ei=55;2 Eier=110", "ei")
e("spiegelei", "Spiegelei", "Spiegeleier|Setzei", "Egg, whole, cooked, fried", "1 Spiegelei=50;2 Spiegeleier=100", "ei", rf="oel")
e("ruehrei_pur", "Rührei (nur Ei)", "Eierspeise", "Egg, whole, cooked, scrambled", "aus 2 Eiern=120;aus 3 Eiern=180", "ei", rf="oel")
e("pochiertes_ei", "Pochiertes Ei", "verlorenes Ei", "Egg, whole, cooked, poached", "1 Ei=50", "ei")

# --- Fleisch, Wurst
e("haehnchenbrust", "Hähnchenbrust", "Hühnerbrust|Hähnchenbrustfilet|Chicken|Hähnchen|Pute gebraten|Hühnchen", "Chicken, broilers or fryers, breast, meat only, cooked, roasted", "1 Filet=150;1 Portion=120", "fleisch", rf="oel")
e("haehnchenbrust_paniert", "Hähnchen paniert", "Chicken Nuggets|Nuggets|Chicken Wings paniert|Hähnchenschnitzel|Crispy Chicken", "Fast foods, chicken, breaded and fried, boneless pieces, plain", "6 Nuggets=100;1 Schnitzel=150", "fleisch")
e("haehnchenschenkel", "Hähnchenschenkel", "Hähnchenkeule|Chicken Thigh|Hühnerbein", "Chicken, broilers or fryers, thigh, meat only, cooked, roasted", "1 Schenkel ohne Knochen=100", "fleisch")
e("brathaehnchen", "Brathähnchen mit Haut", "Grillhähnchen|Hendl|halbes Hähnchen", "Chicken, broilers or fryers, meat and skin, cooked, roasted", "1 halbes Hähnchen (essbar)=300;1 Viertel=150", "fleisch")
e("putenbrust", "Putenbrust", "Pute|Truthahn|Putenschnitzel natur", "Turkey, whole, breast, meat only, cooked, roasted", "1 Schnitzel=150", "fleisch", rf="oel")
e("hackfleisch", "Hackfleisch Rind gebraten", "Rinderhack|Hack|Hackfleisch", "Beef, ground, 80% lean meat / 20% fat, crumbles, cooked, pan-browned", "1 Portion=125", "fleisch")
e("hackfleisch_mager", "Rinderhack mager gebraten", "Tatar|mageres Hack", "Beef, ground, 90% lean meat / 10% fat, crumbles, cooked, pan-browned", "1 Portion=125", "fleisch")
e("frikadelle", "Frikadelle", "Bulette|Fleischpflanzerl|Fleischküchle|Burger-Patty|Patty", "Beef, ground, 80% lean meat / 20% fat, patty, cooked, broiled", "1 Frikadelle=100;1 Patty=110", "fleisch", quelle_zusatz="Werte eines Rinderpatties, Brötchenanteil fehlt")
e("rindersteak", "Rindersteak", "Steak|Rumpsteak|Hüftsteak|Entrecote", "Beef, top sirloin, steak, separable lean only, trimmed to 1/8\" fat, all grades, cooked, broiled", "1 Steak=200", "fleisch", rf="oel")
e("rinderfilet", "Rinderfilet", "Filetsteak|Filet", "Beef, tenderloin, steak, separable lean only, trimmed to 1/8\" fat, all grades, cooked, broiled", "1 Steak=180", "fleisch")
e("schweinekotelett", "Schweinekotelett", "Kotelett|Schweinesteak|Nackensteak", "Pork, fresh, loin, center loin (chops), bone-in, separable lean only, cooked, broiled", "1 Kotelett=150", "fleisch", rf="oel")
e("schweinefilet", "Schweinefilet", "Schweinelende|Medaillons", "Pork, fresh, loin, tenderloin, separable lean only, cooked, roasted", "1 Portion=150", "fleisch")
e("schweinebraten", "Schweinebraten", "Krustenbraten|Braten", "Pork, fresh, shoulder, whole, separable lean and fat, cooked, roasted", "2 Scheiben=180", "fleisch", rf="sosse")
e("schnitzel_paniert", "Schnitzel paniert", "Wiener Schnitzel|Schweineschnitzel|Schnitzel", "Pork, fresh, loin, center loin (chops), bone-in, separable lean only, cooked, broiled", "1 Schnitzel=180", "fleisch", rf="sosse", zutaten="schweinekotelett=130;paniermehl=25;ei=10;oel=15")
e("speck", "Speck gebraten", "Bacon|Frühstücksspeck|Bauchspeck", "Pork, cured, bacon, pre-sliced, cooked, pan-fried", "1 Scheibe=8;3 Scheiben=24", "fleisch")
e("kochschinken", "Kochschinken", "Schinken|gekochter Schinken|Hinterschinken|Schinkenwurst", "Pork, cured, ham, boneless, extra lean and regular, unheated", "1 Scheibe=20;2 Scheiben=40", "wurst")
e("salami", "Salami", "Pfefferbeißer|Mettwurst|Chorizo|Peperoni-Salami", "Salami, dry or hard, pork, beef", "1 Scheibe=10;5 Scheiben=50", "wurst")
e("fleischwurst", "Fleischwurst", "Lyoner|Mortadella|Gelbwurst|Bierschinken|Fleischkäse|Leberkäse|Leberkas", "Bologna, beef and pork", "1 Scheibe=20;1 Scheibe Leberkäse=120", "wurst")
e("wiener", "Wiener Würstchen", "Würstchen|Wiener|Frankfurter|Bockwurst|Hot Dog Würstchen", "Frankfurter, meat and poultry, cooked, boiled", "1 Würstchen=50;1 Paar=100;1 Bockwurst=100", "wurst")
e("bratwurst", "Bratwurst", "Rostbratwurst|Thüringer|Nürnberger|Grillwurst|Krakauer", "Bratwurst, pork, cooked", "1 Bratwurst=120;3 Nürnberger=75", "wurst")
e("weisswurst", "Weißwurst", "", "Bratwurst, veal, cooked", "1 Weißwurst=80;1 Paar=160", "wurst")
e("leberwurst", "Leberwurst", "Leberpastete|Teewurst", "Liverwurst spread", "1 Portion fürs Brot=20", "wurst")
e("putenaufschnitt", "Putenaufschnitt", "Putenbrustaufschnitt|Hähnchenbrustaufschnitt", "Turkey, breast, smoked, lemon pepper flavor, 97% fat-free", "1 Scheibe=15;3 Scheiben=45", "wurst")
e("doenerfleisch", "Dönerfleisch", "Gyros|Gyrosfleisch|Kebab|Döner Fleisch", "W:doenerfleisch", "1 Portion=120", "fleisch")
e("lamm", "Lammfleisch", "Lammkotelett|Lammkeule", "172485", "1 Portion=150", "fleisch")
e("ente", "Entenbrust", "Ente", "Duck, domesticated, meat only, cooked, roasted", "1 Portion=150", "fleisch")

# --- Fisch
e("lachs", "Lachs", "Lachsfilet|Lachs gebraten|Ofenlachs", "Fish, salmon, Atlantic, farmed, cooked, dry heat", "1 Filet=125", "fisch", rf="oel")
e("raeucherlachs", "Räucherlachs", "geräucherter Lachs|Graved Lachs", "Fish, salmon, chinook, smoked", "1 Scheibe=20;1 Packung=100", "fisch")
e("thunfisch", "Thunfisch in Wasser", "Thunfisch|Thunfisch Dose|Thunfisch naturell", "Fish, tuna, light, canned in water, drained solids", "1 Dose (abgetropft)=130", "fisch")
e("thunfisch_oel", "Thunfisch in Öl", "", "Fish, tuna, light, canned in oil, drained solids", "1 Dose (abgetropft)=130", "fisch")
e("kabeljau", "Kabeljau", "Dorsch|Seelachs|Weißfisch|Fischfilet|Alaska-Seelachs|Rotbarsch", "Fish, cod, Atlantic, cooked, dry heat", "1 Filet=150", "fisch", rf="oel")
e("forelle", "Forelle", "Saibling", "Fish, trout, rainbow, farmed, cooked, dry heat", "1 Forelle (essbar)=150", "fisch")
e("makrele", "Makrele", "geräucherte Makrele", "Fish, mackerel, Atlantic, cooked, dry heat", "1 Filet=125", "fisch")
e("hering", "Bismarckhering", "Hering|Matjes|Rollmops|Brathering", "Fish, herring, Atlantic, pickled", "1 Filet=60", "fisch")
e("garnelen", "Garnelen", "Shrimps|Krabben|Scampi|Gambas|Crevetten", "Crustaceans, shrimp, cooked", "1 Portion=100", "fisch", rf="oel")
e("fischstaebchen", "Fischstäbchen", "Backfisch|Fisch paniert", "Fish, fish sticks, frozen, prepared", "1 Stäbchen=28;5 Stäbchen=140", "fisch")
e("sardinen", "Sardinen in Öl", "Ölsardinen", "Fish, sardine, Atlantic, canned in oil, drained solids with bone", "1 Dose=90", "fisch")
e("tilapia", "Tilapia", "Pangasius|Zander", "Fish, tilapia, cooked, dry heat", "1 Filet=150", "fisch")

# --- Pflanzliches Eiweiß, Hülsenfrüchte
e("tofu", "Tofu", "Tofu natur|Räuchertofu", "Tofu, raw, firm, prepared with calcium sulfate", "1 Portion=100;1 Packung=200", "eiweiss", rf="oel")
e("linsen", "Linsen gekocht", "Linsen|rote Linsen|Berglinsen", "Lentils, mature seeds, cooked, boiled, without salt", "1 Portion=200", "huelsen")
e("kichererbsen", "Kichererbsen", "Kichererbsen Dose", "Chickpeas (garbanzo beans, bengal gram), mature seeds, canned, drained solids", "1 Dose abgetropft=240;1 Portion=120", "huelsen")
e("kidneybohnen", "Kidneybohnen", "rote Bohnen", "Beans, kidney, all types, mature seeds, cooked, boiled, without salt", "1 Dose abgetropft=250;1 Portion=120", "huelsen")
e("schwarze_bohnen", "Schwarze Bohnen", "", "Beans, black, mature seeds, cooked, boiled, without salt", "1 Portion=120", "huelsen")
e("baked_beans", "Baked Beans", "weiße Bohnen in Tomatensoße", "Beans, baked, canned, plain or vegetarian", "1 halbe Dose=200", "huelsen")
e("edamame", "Edamame", "Sojabohnen", "Edamame, frozen, prepared", "1 Portion=100", "huelsen")
e("hummus", "Hummus", "Humus|Kichererbsenpüree", "Hummus, commercial", "1 EL=20;1 Portion=60", "aufstrich")
e("falafel", "Falafel", "", "Falafel, home-prepared", "1 Bällchen=17;5 Bällchen=85", "eiweiss")

# --- Gemüse
e("tomate", "Tomate", "Tomaten|Cocktailtomaten|Kirschtomaten|Strauchtomaten", "Tomatoes, red, ripe, raw, year round average", "1 Tomate=120;5 Cocktailtomaten=80", "gemuese")
e("gurke", "Gurke", "Salatgurke|Gurken|Minigurke", "Cucumber, with peel, raw", "1/2 Gurke=200;1 Portion=100", "gemuese")
e("salat", "Blattsalat", "Salat|Kopfsalat|Eisbergsalat|grüner Salat|Feldsalat|Rucola|Lollo|Romanasalat|Pflücksalat", "Lettuce, green leaf, raw", "1 Schale=60;1 große Schale=120", "gemuese", rf="dressing")
e("eisberg", "Eisbergsalat", "Eisberg", "Lettuce, iceberg (includes crisphead types), raw", "1 Portion=80", "gemuese", rf="dressing")
e("karotte", "Karotte", "Möhre|Möhren|Karotten|Rüebli", "Carrots, raw", "1 Karotte=80", "gemuese")
e("karotte_gekocht", "Karotten gekocht", "Möhrengemüse", "Carrots, cooked, boiled, drained, without salt", "1 Portion=150", "gemuese")
e("paprika", "Paprika", "Paprikaschote|rote Paprika|Spitzpaprika", "Peppers, sweet, red, raw", "1 Paprika=150;1/2 Paprika=75", "gemuese")
e("paprika_gruen", "Grüne Paprika", "", "Peppers, sweet, green, raw", "1 Paprika=150", "gemuese")
e("zwiebel", "Zwiebel", "Zwiebeln|Röstzwiebeln roh", "Onions, raw", "1 Zwiebel=80", "gemuese")
e("brokkoli", "Brokkoli", "Broccoli", "Broccoli, cooked, boiled, drained, without salt", "1 Portion=150", "gemuese")
e("blumenkohl", "Blumenkohl", "Karfiol", "Cauliflower, cooked, boiled, drained, without salt", "1 Portion=150", "gemuese")
e("spinat", "Spinat", "Blattspinat|Babyspinat", "Spinach, cooked, boiled, drained, without salt", "1 Portion=150", "gemuese")
e("spinat_roh", "Babyspinat roh", "Spinat roh", "Spinach, raw", "1 Handvoll=30", "gemuese")
e("zucchini", "Zucchini", "Zucchetti", "Squash, summer, zucchini, includes skin, raw", "1 Zucchini=200;1 Portion=150", "gemuese", rf="oel")
e("aubergine", "Aubergine", "Melanzani", "Eggplant, raw", "1 Portion=150", "gemuese", rf="oel")
e("champignons", "Champignons", "Pilze|Champignon|Egerlinge", "Mushrooms, white, raw", "1 Portion=100", "gemuese", rf="oel")
e("mais", "Mais", "Mais Dose|Zuckermais", "Corn, sweet, yellow, canned, whole kernel, drained solids", "1 EL=20;1 kleine Dose=140", "gemuese")
e("erbsen", "Erbsen", "grüne Erbsen|Erbsen TK", "Peas, green, frozen, cooked, boiled, drained, without salt", "1 Portion=150", "gemuese")
e("bohnen_gruen", "Grüne Bohnen", "Brechbohnen|Prinzessbohnen|Bohnen", "Beans, snap, green, cooked, boiled, drained, without salt", "1 Portion=150", "gemuese")
e("weisskohl", "Weißkohl", "Kohl|Krautsalat ohne Dressing|Spitzkohl", "Cabbage, raw", "1 Portion=100", "gemuese")
e("rotkohl", "Rotkohl", "Blaukraut|Rotkraut", "Cabbage, red, cooked, boiled, drained, without salt", "1 Portion=150", "gemuese")
e("sauerkraut", "Sauerkraut", "", "Sauerkraut, canned, solids and liquids", "1 Portion=150", "gemuese")
e("spargel", "Spargel", "weißer Spargel|grüner Spargel", "Asparagus, cooked, boiled, drained", "1 Portion (500 g roh)=400;5 Stangen=100", "gemuese", rf="sosse")
e("avocado", "Avocado", "", "Avocados, raw, all commercial varieties", "1/2 Avocado=70;1 Avocado=140", "gemuese")
e("kohlrabi", "Kohlrabi", "", "Kohlrabi, raw", "1 Knolle=250", "gemuese")
e("radieschen", "Radieschen", "Rettich", "Radishes, raw", "5 Radieschen=50", "gemuese")
e("rosenkohl", "Rosenkohl", "Kohlsprossen", "Brussels sprouts, cooked, boiled, drained, with salt", "1 Portion=150", "gemuese")
e("lauch", "Lauch", "Porree", "Leeks, (bulb and lower leaf-portion), cooked, boiled, drained, without salt", "1 Portion=100", "gemuese")
e("kuerbis", "Kürbis", "Hokkaido|Butternut", "Pumpkin, cooked, boiled, drained, without salt", "1 Portion=200", "gemuese")
e("suesskartoffel", "Süßkartoffel", "Süsskartoffel|Batate", "Sweet potato, cooked, baked in skin, flesh, without salt", "1 Süßkartoffel=200", "beilage")
e("rote_bete", "Rote Bete", "Rote Beete|Rote Rübe", "Beets, cooked, boiled, drained", "1 Portion=100", "gemuese")
e("sellerie", "Staudensellerie", "Sellerie|Stangensellerie", "Celery, raw", "1 Stange=40", "gemuese")
e("gemuese_mix", "Gemüsemischung", "Gemüse|Mischgemüse|Pfannengemüse|Wokgemüse|Rahmgemüse ohne Rahm", "Vegetables, mixed, frozen, cooked, boiled, drained, without salt", "1 Portion=150;1 Teller=250", "gemuese", rf="oel")
e("tomaten_passiert", "Passierte Tomaten", "Tomatenpassata|Tomaten Dose|stückige Tomaten", "Tomatoes, red, ripe, canned, packed in tomato juice", "1 Portion=100", "gemuese")
e("gewuerzgurke", "Gewürzgurke", "Essiggurke|Cornichons|saure Gurke", "Pickles, cucumber, dill or kosher dill", "1 Gurke=40", "gemuese")
e("oliven", "Oliven", "schwarze Oliven|grüne Oliven", "Olives, ripe, canned (small-extra large)", "5 Oliven=20", "gemuese")
e("knoblauch", "Knoblauch", "Knoblauchzehe", "Garlic, raw", "1 Zehe=4", "gemuese")

# --- Obst
e("apfel", "Apfel", "Äpfel|Apfelschnitze", "Apples, raw, with skin", "1 Apfel=180;1 kleiner Apfel=130", "obst")
e("banane", "Banane", "Bananen", "Bananas, raw", "1 Banane=120;1 große Banane=140", "obst")
e("orange", "Orange", "Apfelsine|Orangen", "Oranges, raw, all commercial varieties", "1 Orange=180", "obst")
e("mandarine", "Mandarine", "Clementine|Mandarinen|Clementinen", "Tangerines, (mandarin oranges), raw", "1 Mandarine=70;2 Mandarinen=140", "obst")
e("weintrauben", "Weintrauben", "Trauben", "Grapes, red or green (European type, such as Thompson seedless), raw", "1 Handvoll=80;1 Schale=150", "obst")
e("erdbeeren", "Erdbeeren", "Erdbeere", "Strawberries, raw", "1 Schale=150;1 Handvoll=80", "obst")
e("heidelbeeren", "Heidelbeeren", "Blaubeeren|Blueberries", "Blueberries, raw", "1 Handvoll=60;1 Schale=125", "obst")
e("himbeeren", "Himbeeren", "Himbeere", "Raspberries, raw", "1 Schale=125", "obst")
e("brombeeren", "Brombeeren", "", "Blackberries, raw", "1 Schale=125", "obst")
e("beeren_mix", "Beerenmischung", "Beeren|TK-Beeren|Waldbeeren", "Raspberries, raw", "1 Portion=100", "obst", quelle_zusatz="Werte von Himbeeren")
e("birne", "Birne", "Birnen", "Pears, raw", "1 Birne=170", "obst")
e("pfirsich", "Pfirsich", "Pfirsiche|Plattpfirsich", "Peaches, yellow, raw", "1 Pfirsich=150", "obst")
e("nektarine", "Nektarine", "", "Nectarines, raw", "1 Nektarine=140", "obst")
e("kiwi", "Kiwi", "", "Kiwifruit, green, raw", "1 Kiwi=75", "obst")
e("ananas", "Ananas", "", "Pineapple, raw, all varieties", "1 Scheibe=80;1 Schale=150", "obst")
e("mango", "Mango", "", "Mangos, raw", "1/2 Mango=150;1 Mango=300", "obst")
e("wassermelone", "Wassermelone", "Melone", "Watermelon, raw", "1 Stück=300", "obst")
e("honigmelone", "Honigmelone", "Cantaloupe|Galiamelone|Zuckermelone", "Melons, cantaloupe, raw", "1 Stück=200", "obst")
e("kirschen", "Kirschen", "Süßkirschen", "Cherries, sweet, raw", "1 Handvoll=100", "obst")
e("pflaumen", "Pflaumen", "Zwetschgen|Zwetschen|Pflaume", "Plums, raw", "1 Pflaume=50;3 Pflaumen=150", "obst")
e("aprikose", "Aprikose", "Marille|Aprikosen", "Apricots, raw", "1 Aprikose=40", "obst")
e("zitrone", "Zitrone", "Limette|Zitronensaft", "Lemons, raw, without peel", "1 Spritzer=5", "obst")
e("grapefruit", "Grapefruit", "Pampelmuse", "Grapefruit, raw, pink and red, all areas", "1/2 Grapefruit=130", "obst")
e("granatapfel", "Granatapfel", "Granatapfelkerne", "Pomegranates, raw", "1 Handvoll Kerne=50", "obst")
e("rosinen", "Rosinen", "Sultaninen", "Raisins, dark, seedless", "1 EL=15;1 Handvoll=30", "obst")
e("datteln", "Datteln", "Medjool", "Dates, medjool", "1 Dattel=24;3 Datteln=72", "obst")
e("apfelmus", "Apfelmus", "Apfelmark", "Applesauce, canned, unsweetened, without added ascorbic acid", "1 Portion=100", "obst")
e("trockenobst", "Getrocknete Aprikosen", "Trockenobst|Softaprikosen", "Apricots, dried, sulfured, uncooked", "3 Stück=25", "obst")

# --- Nüsse, Samen
e("mandeln", "Mandeln", "Mandel", "Nuts, almonds", "1 Handvoll=25;10 Mandeln=12", "nuss")
e("walnuesse", "Walnüsse", "Walnuss|Walnusskerne", "Nuts, walnuts, english", "1 Handvoll=25", "nuss")
e("cashews", "Cashewkerne", "Cashews|Cashew", "Nuts, cashew nuts, dry roasted, without salt added", "1 Handvoll=25", "nuss")
e("haselnuesse", "Haselnüsse", "Haselnuss", "Nuts, hazelnuts or filberts", "1 Handvoll=25", "nuss")
e("erdnuesse", "Erdnüsse geröstet", "Erdnüsse|Erdnuss|Erdnüsse gesalzen", "Peanuts, all types, dry-roasted, with salt", "1 Handvoll=30", "nuss")
e("nussmix", "Nussmischung", "Studentenfutter ohne Rosinen|Nüsse|Nussmix|Nuss-Mix", "Nuts, mixed nuts, dry roasted, with peanuts, with salt added", "1 Handvoll=30", "nuss")
e("pistazien", "Pistazien", "", "Nuts, pistachio nuts, dry roasted, without salt added", "1 Handvoll=30", "nuss")
e("macadamia", "Macadamianüsse", "Macadamia", "Nuts, macadamia nuts, raw", "1 Handvoll=25", "nuss")
e("erdnussbutter", "Erdnussbutter", "Erdnussmus|Peanut Butter", "Peanut butter, smooth style, without salt", "1 EL=16;1 TL=6", "aufstrich")
e("chiasamen", "Chiasamen", "Chia", "Seeds, chia seeds, dried", "1 EL=12", "nuss")
e("leinsamen", "Leinsamen", "geschroteter Leinsamen", "Seeds, flaxseed", "1 EL=10", "nuss")
e("sonnenblumenkerne", "Sonnenblumenkerne", "", "Seeds, sunflower seed kernels, dried", "1 EL=10", "nuss")
e("kuerbiskerne", "Kürbiskerne", "", "Seeds, pumpkin and squash seed kernels, dried", "1 EL=10", "nuss")
e("sesam", "Sesam", "Sesamsamen", "Seeds, sesame seeds, whole, dried", "1 EL=9", "nuss")

# --- Fette, Soßen, Aufstriche
e("oel", "Öl", "Olivenöl|Rapsöl|Sonnenblumenöl|Bratöl|Speiseöl|Pflanzenöl", "Oil, olive, salad or cooking", "1 TL=5;1 EL=10;2 EL=20", "fett")
e("mayonnaise", "Mayonnaise", "Mayo|Majo|Remoulade|Aioli", "Salad dressing, mayonnaise, regular", "1 EL=15;1 Portion zu Pommes=25", "sosse")
e("tomatenmark", "Tomatenmark", "Tomatenpüree", "Tomato products, canned, paste, without salt added", "1 EL=15;1 TL=5", "zutat")
e("ketchup", "Ketchup", "Tomatenketchup|Currysoße|Curryketchup", "Catsup", "1 EL=15;1 Portion zu Pommes=25", "sosse")
e("senf", "Senf", "mittelscharfer Senf|süßer Senf", "Mustard, prepared, yellow", "1 TL=5", "sosse")
e("tomatensosse", "Tomatensoße", "Tomatensauce|Marinara|Pastasoße|Nudelsoße", "Sauce, pasta, spaghetti/marinara, ready-to-serve", "1 Portion=125;1 Kelle=100", "sosse")
e("bratensosse", "Bratensoße", "Soße|Sauce|Jus|dunkle Soße|Rahmsoße", "W:bratensosse", "1 Portion=80", "sosse")
e("hollandaise", "Sauce Hollandaise", "Hollandaise", "W:hollandaise", "1 Portion=50", "sosse")
e("dressing", "Salatdressing", "Dressing|Vinaigrette|Joghurtdressing|Salatsoße|Italian Dressing", "Salad dressing, italian dressing, commercial, regular", "1 EL=15;1 Portion=30", "sosse")
e("bbq_sosse", "Barbecuesoße", "BBQ-Soße|BBQ Sauce", "Sauce, barbecue", "1 EL=17", "sosse")
e("sojasosse", "Sojasoße", "Sojasauce|Shoyu", "Soy sauce made from soy and wheat (shoyu)", "1 EL=16", "sosse")
e("pesto", "Pesto", "Pesto Genovese|Basilikumpesto", "Sauce, pesto, ready-to-serve, refrigerated", "1 EL=15;1 Portion=40", "sosse")
e("tzatziki", "Tzatziki", "Knoblauchsoße|Joghurtsoße|Dönersoße", "W:tzatziki", "1 Portion=50;1 EL=20", "sosse")
e("honig", "Honig", "", "Honey", "1 TL=8;1 EL=20", "suess")
e("marmelade", "Marmelade", "Konfitüre|Gelee|Fruchtaufstrich", "Jams and preserves", "1 TL=8;1 Portion fürs Brot=20", "suess")
e("nussnougatcreme", "Nuss-Nougat-Creme", "Nutella|Schokocreme|Nougatcreme", "Chocolate-flavored hazelnut spread", "1 TL=8;1 Portion fürs Brot=20", "suess")
e("zucker", "Zucker", "Haushaltszucker|Würfelzucker", "Sugars, granulated", "1 TL=4;1 Würfel=3;1 EL=12", "suess")
e("ahornsirup", "Ahornsirup", "Sirup|Agavendicksaft", "Syrups, maple", "1 EL=20", "suess")
e("paniermehl", "Paniermehl", "Semmelbrösel|Panade", "Bread, crumbs, dry, grated, plain", "1 EL=8", "zutat")
e("mehl", "Weizenmehl", "Mehl|Mehl Type 405", "Wheat flour, white, all-purpose, enriched, bleached", "1 EL=10", "zutat")

# --- Süßes, Snacks
e("milchschokolade", "Milchschokolade", "Schokolade|Vollmilchschokolade|Schoki", "Candies, milk chocolate", "1 Riegel (4 Stück)=25;1 Tafel=100;1 Stück=6", "suess")
e("zartbitter", "Zartbitterschokolade", "dunkle Schokolade|Bitterschokolade|Halbbitter", "Candies, semisweet chocolate", "1 Riegel (4 Stück)=25;1 Tafel=100", "suess")
e("zartbitter_70", "Schokolade 70 %", "Edelbitter|70 % Kakao", "Chocolate, dark, 70-85% cacao solids", "1 Riegel (4 Stück)=25;1 Tafel=100", "suess")
e("gummibaerchen", "Gummibärchen", "Fruchtgummi|Haribo|Gummibären|Weingummi", "Candies, gumdrops, starch jelly pieces", "1 Handvoll=25;1 Tüte 200 g=200", "suess")
e("kekse", "Kekse", "Butterkekse|Plätzchen|Keks", "Cookies, butter, commercially prepared, enriched", "1 Keks=8;5 Kekse=40", "suess")
e("schokokekse", "Schokoladenkekse", "Cookies|Schoko-Cookies|Chocolate Chip Cookies", "Cookies, chocolate chip, commercially prepared, regular, lower fat", "1 Cookie=15;1 großer Cookie=50", "suess")
e("haferkekse", "Haferkekse", "Hafercookies", "Cookies, oatmeal, commercially prepared, regular", "1 Keks=15", "suess")
e("muesliriegel", "Müsliriegel", "Haferriegel|Granola-Riegel|Cerealienriegel", "Snacks, granola bars, hard, plain", "1 Riegel=25", "snack")
e("schokoriegel", "Schokoriegel", "Mars|Snickers|Twix|Riegel", "Candies, MARS SNACKFOOD US, SNICKERS Bar", "1 Riegel=50", "suess")
e("kitkat", "KitKat", "Waffelriegel|Kit Kat", "Candies, KIT KAT Wafer Bar", "1 Riegel=42", "suess")
e("eis", "Speiseeis Vanille", "Eis|Eiscreme|Vanilleeis|Eiskugel|Kugel Eis", "Ice creams, vanilla", "1 Kugel=60;2 Kugeln=120;1 Becher=150", "suess")
e("schokoeis", "Schokoladeneis", "Schokoeis", "Ice creams, chocolate", "1 Kugel=60", "suess")
e("kaesekuchen", "Käsekuchen", "Cheesecake|Quarkkuchen", "Cake, cheesecake, commercially prepared", "1 Stück=120", "kuchen")
e("schokokuchen", "Schokoladenkuchen", "Schokokuchen|Brownie|Schokotorte", "Cake, chocolate, commercially prepared with chocolate frosting, in-store bakery", "1 Stück=100", "kuchen")
e("ruehrkuchen", "Rührkuchen", "Marmorkuchen|Sandkuchen|Kuchen|Gugelhupf|Zitronenkuchen", "Cake, pound, commercially prepared, butter (includes fresh and frozen)", "1 Stück=80", "kuchen")
e("apfelkuchen", "Apfelkuchen", "gedeckter Apfelkuchen|Apfeltasche|Obstkuchen", "Pie, apple, commercially prepared, enriched flour", "1 Stück=120", "kuchen")
e("donut", "Donut", "Krapfen|Berliner|Pfannkuchen (Berliner)", "Doughnuts, yeast-leavened, glazed, enriched (includes honey buns)", "1 Stück=70", "kuchen")
e("plunder", "Plundergebäck", "Plunder|Zimtschnecke|Franzbrötchen|Nussschnecke|Puddingbrezel|Rosinenschnecke", "Danish pastry, fruit, enriched (includes apple, cinnamon, raisin, lemon, raspberry, strawberry)", "1 Stück=90", "kuchen")
e("pudding", "Schokopudding", "Pudding|Vanillepudding|Grießpudding|Dessert", "Puddings, chocolate, ready-to-eat", "1 Becher=125", "suess")
e("popcorn", "Popcorn", "", "Snacks, popcorn, oil-popped, microwave, regular flavor, no trans fat", "1 Schale=30;1 Kinotüte klein=60", "snack")
e("salzstangen", "Salzstangen", "Brezeln (Knabber)|Salzbrezeln|Knabbergebäck", "Snacks, pretzels, hard, plain, salted", "1 Handvoll=30", "snack")
e("tortillachips", "Tortilla-Chips", "Nachos|Nacho-Chips", "Snacks, tortilla chips, plain, white corn, salted", "1 Handvoll=30;1 Tüte=125", "snack")
e("cracker", "Cracker", "Kräcker|Salzcracker", "Crackers, standard snack-type, regular", "5 Cracker=15", "snack")
e("marshmallow", "Marshmallows", "Mäusespeck", "Candies, marshmallows", "1 Stück=7", "suess")

# --- Getränke (je 100 ml)
e("wasser", "Wasser", "Mineralwasser|Sprudel|Leitungswasser|stilles Wasser|Sprudelwasser|Wasser mit Kohlensäure|Selters", "Beverages, water, tap, drinking", "1 Glas 0,25 l=250;1 Flasche 0,5 l=500;1 Flasche 0,75 l=750;1 Flasche 1 l=1000;1 Flasche 1,5 l=1500", "getraenk", ml=True)
e("cola", "Cola", "Coca-Cola|Coke|Pepsi|Cola normal", "Beverages, carbonated, cola, regular", "1 Glas 0,25 l=250;1 Dose 0,33 l=330;1 Flasche 0,5 l=500", "getraenk", ml=True, dichte=1.04)
e("cola_zero", "Cola Zero", "Coke Zero|Cola light|Pepsi Max|Diet Coke|Cola ohne Zucker", "Beverages, carbonated, low calorie, cola or pepper-type, with aspartame, contains caffeine", "1 Glas 0,25 l=250;1 Dose 0,33 l=330;1 Flasche 0,5 l=500", "getraenk", ml=True)
e("limonade", "Limonade", "Fanta|Sprite|Orangenlimonade|Zitronenlimonade|Limo|7up|Brause", "Beverages, carbonated, orange", "1 Glas 0,25 l=250;1 Dose 0,33 l=330;1 Flasche 0,5 l=500", "getraenk", ml=True, dichte=1.04)
e("limo_zero", "Limonade zuckerfrei", "Fanta Zero|Sprite Zero|Spezi Zero|Limo Zero|Zero", "Beverages, carbonated, low calorie, other than cola or pepper,  without caffeine", "1 Glas 0,25 l=250;1 Flasche 0,5 l=500", "getraenk", ml=True)
e("spezi", "Spezi", "Cola-Mix|Mezzo Mix|Cola-Orange", "W:spezi", "1 Glas 0,25 l=250;1 Flasche 0,5 l=500", "getraenk", ml=True)
e("eistee", "Eistee", "Ice Tea|Pfirsich-Eistee", "W:eistee", "1 Glas 0,25 l=250;1 Flasche 0,5 l=500;1 Packung 1,5 l=1500", "getraenk", ml=True)
e("ginger_ale", "Ginger Ale", "Ginger Beer", "Beverages, carbonated, ginger ale", "1 Dose 0,33 l=330", "getraenk", ml=True, dichte=1.03)
e("tonic", "Tonic Water", "Bitter Lemon|Tonic", "Beverages, carbonated, tonic water", "1 Flasche 0,2 l=200", "getraenk", ml=True, dichte=1.03)
e("apfelsaft", "Apfelsaft", "Apfelsaft naturtrüb|Saft", "Apple juice, canned or bottled, unsweetened, without added ascorbic acid", "1 Glas 0,25 l=250;1 Glas 0,2 l=200", "getraenk", ml=True, dichte=1.04)
e("apfelschorle", "Apfelschorle", "Apfelsaftschorle|Schorle|Saftschorle", "Apple juice, canned or bottled, unsweetened, without added ascorbic acid", "1 Glas 0,25 l=250;1 Glas 0,4 l=400;1 Flasche 0,5 l=500", "getraenk", ml=True, faktor=0.5, quelle_zusatz="halb Apfelsaft, halb Wasser")
e("orangensaft", "Orangensaft", "O-Saft|Organgensaft|frisch gepresster Orangensaft|Multivitaminsaft", "Orange juice, raw", "1 Glas 0,25 l=250;1 Glas 0,2 l=200", "getraenk", ml=True, dichte=1.04)
e("traubensaft", "Traubensaft", "", "Grape juice, canned or bottled, unsweetened, without added ascorbic acid", "1 Glas 0,2 l=200", "getraenk", ml=True, dichte=1.06)
e("tomatensaft", "Tomatensaft", "Gemüsesaft", "Tomato juice, canned, without salt added", "1 Glas 0,2 l=200", "getraenk", ml=True, dichte=1.02)
e("kokoswasser", "Kokoswasser", "", "Beverages, Coconut water, ready-to-drink, unsweetened", "1 Packung 0,33 l=330", "getraenk", ml=True)
e("smoothie", "Smoothie", "Fruchtsmoothie", "W:smoothie", "1 Flasche 0,25 l=250", "getraenk", ml=True)
e("kaffee", "Kaffee schwarz", "Kaffee|Filterkaffee|Americano|Café crème|Cafe Creme|Lungo", "Beverages, coffee, brewed, prepared with tap water", "1 Tasse=200;1 Becher=300", "getraenk", ml=True)
e("espresso", "Espresso", "Ristretto|Doppio", "Beverages, coffee, brewed, espresso, restaurant-prepared", "1 Espresso=30;1 Doppio=60", "getraenk", ml=True)
e("entkoffeiniert", "Kaffee entkoffeiniert", "koffeinfreier Kaffee|Decaf", "Beverages, coffee, brewed, prepared with tap water, decaffeinated", "1 Tasse=200", "getraenk", ml=True)
e("tee", "Schwarztee", "Tee|Schwarzer Tee|Earl Grey|Grüntee|grüner Tee|Chai ohne Milch", "Beverages, tea, black, brewed, prepared with tap water", "1 Tasse=250;1 Becher=350", "getraenk", ml=True)
e("kraeutertee", "Kräutertee", "Pfefferminztee|Kamillentee|Früchtetee|Ingwertee|Rooibos|Fencheltee", "Beverages, tea, herb, other than chamomile, brewed", "1 Tasse=250;1 Becher=350", "getraenk", ml=True)
e("energydrink", "Energydrink", "Red Bull|Monster|Energy|Rockstar", "Beverages, Energy drink, RED BULL", "1 Dose 0,25 l=250;1 Dose 0,5 l=500", "getraenk", ml=True, dichte=1.04)
e("energydrink_zero", "Energydrink zuckerfrei", "Red Bull Sugarfree|Monster Ultra|Energy Zero|Red Bull Zero", "Beverages, Energy drink, RED BULL, sugar free, with added caffeine, niacin, pantothenic acid, vitamins B6 and B12", "1 Dose 0,25 l=250;1 Dose 0,5 l=500", "getraenk", ml=True)
e("bier", "Bier", "Pils|Helles|Weizen|Weißbier|Hefeweizen|Export|Lager|Kölsch|Alt", "Alcoholic beverage, beer, regular, all", "1 Flasche 0,33 l=330;1 Flasche 0,5 l=500;1 Maß=1000;1 Glas 0,4 l=400", "getraenk", ml=True, dichte=1.01)
e("bier_alkoholfrei", "Bier alkoholfrei", "Alkoholfreies Bier|alkoholfreies Weizen|0,0", "W:bier_af", "1 Flasche 0,33 l=330;1 Flasche 0,5 l=500", "getraenk", ml=True)
e("radler", "Radler", "Alster|Alsterwasser", "W:radler", "1 Flasche 0,5 l=500;1 Flasche 0,33 l=330", "getraenk", ml=True)
e("rotwein", "Rotwein", "Wein rot|Merlot|Spätburgunder", "Alcoholic beverage, wine, table, red", "1 Glas 0,2 l=200;1 Glas 0,1 l=100;1 Flasche 0,75 l=750", "getraenk", ml=True, dichte=0.99)
e("weisswein", "Weißwein", "Wein|Riesling|Grauburgunder|Weinschorle (pur)", "Alcoholic beverage, wine, table, white", "1 Glas 0,2 l=200;1 Glas 0,1 l=100;1 Flasche 0,75 l=750", "getraenk", ml=True, dichte=0.99)
e("rose", "Roséwein", "Rosé", "Alcoholic beverages, wine, rose", "1 Glas 0,2 l=200", "getraenk", ml=True, dichte=0.99)
e("sekt", "Sekt", "Prosecco|Champagner|Crémant", "Alcoholic beverage, wine, table, white", "1 Glas 0,1 l=100", "getraenk", ml=True, dichte=0.99, quelle_zusatz="Werte von Weißwein")
e("spirituose", "Spirituose 40 %", "Schnaps|Wodka|Whisky|Gin|Rum|Korn|Obstler", "Alcoholic beverage, distilled, all (gin, rum, vodka, whiskey) 80 proof", "1 Schnapsglas 2 cl=20;1 Longdrink-Anteil 4 cl=40", "getraenk", ml=True, dichte=0.95)
e("sportgetraenk", "Sportgetränk", "Isostar|Powerade|Gatorade|isotonisches Getränk", "Beverages, COCA-COLA, POWERADE, lemon-lime flavored, ready-to-drink", "1 Flasche 0,5 l=500", "getraenk", ml=True)

# --- Fertiges / Fast Food (USDA als Ganzes)
e("pizza_margherita", "Pizza Margherita", "Pizza|Käsepizza|Tiefkühlpizza|Pizza Käse", "Pizza, cheese topping, regular crust, frozen, cooked", "1 ganze Pizza=350;1/2 Pizza=175;1 Stück=100", "gericht")
e("pizza_salami", "Pizza Salami", "Salamipizza|Pizza Peperoni|Pizza Diavolo", "Fast Food, Pizza Chain, 14\" pizza, pepperoni topping, regular crust", "1 ganze Pizza=380;1 Stück=100", "gericht")
e("hamburger", "Hamburger", "Burger", "Fast foods, hamburger; single, regular patty; with condiments", "1 Burger=110", "gericht")
e("cheeseburger", "Cheeseburger", "", "Fast foods, cheeseburger; single, regular patty, with condiments", "1 Burger=120", "gericht")
e("big_mac", "Big Mac", "Doppelburger|Whopper", "McDONALD'S, BIG MAC", "1 Burger=215", "gericht", quelle_zusatz="US-Rezept")
e("chicken_burger", "Chickenburger", "Hähnchenburger|McChicken|Chicken Sandwich", "Fast foods, chicken fillet sandwich, plain with pickles", "1 Burger=180", "gericht")
e("sandwich", "Sandwich", "Sub|Baguette belegt|Belegtes Brötchen|Subway", "Fast foods, submarine sandwich, cold cut on white bread with lettuce and tomato", "1 Sandwich (15 cm)=230;1 belegtes Brötchen=150", "gericht")
e("hotdog", "Hot Dog", "Hotdog", "W:hotdog", "1 Hot Dog=100", "gericht")
e("taco", "Taco", "Tacos", "Fast foods, taco with beef, cheese and lettuce, hard shell", "1 Taco=170", "gericht")
e("burrito", "Burrito", "Wrap gefüllt", "Fast foods, burrito, with beans and cheese", "1 Burrito=200", "gericht")
e("zwiebelringe", "Zwiebelringe", "Onion Rings", "Fast foods, onion rings, breaded and fried", "1 Portion=100", "beilage")
e("nachos_kaese", "Nachos mit Käse", "Nachos überbacken", "Fast foods, nachos, with cheese", "1 Portion=200", "gericht")
e("lasagne", "Lasagne", "Lasagne Bolognese", "Lasagna, cheese, frozen, prepared", "1 Portion=350", "gericht")
e("tomatensuppe", "Tomatensuppe", "", "Soup, tomato, canned, prepared with equal volume water, commercial", "1 Teller=300;1 Tasse=250", "suppe")
e("huehnersuppe", "Hühnersuppe", "Nudelsuppe|Hühnernudelsuppe|Hühnerbrühe mit Nudeln", "Soup, chicken noodle, canned, prepared with equal volume water", "1 Teller=300", "suppe")
e("gemuesesuppe", "Gemüsesuppe", "Gemüseeintopf|Minestrone", "Soup, vegetable with beef broth, canned, prepared with equal volume water", "1 Teller=300", "suppe")
e("erbsensuppe", "Erbseneintopf", "Erbsensuppe", "Soup, pea, green, canned, prepared with equal volume water", "1 Teller=350", "suppe")
e("linsensuppe", "Linsensuppe", "Linseneintopf|Linsen mit Spätzle (nur Linsen)", "Soup, lentil with ham, canned, ready-to-serve", "1 Teller=350", "suppe")
e("bruehe", "Brühe", "Gemüsebrühe|Fleischbrühe|Bouillon|Consommé", "Soup, vegetable broth, ready to serve", "1 Tasse=250", "suppe")
e("milchshake", "Milchshake", "Shake|Vanilleshake", "BURGER KING, Vanilla Shake", "1 Becher 0,3 l=300", "getraenk", ml=True, dichte=1.08)
e("whey", "Whey-Proteinpulver", "Proteinpulver|Eiweißpulver|Whey|Protein", "173180", "1 Messlöffel=30;2 Messlöffel=60", "eiweiss")
e("kokosmilch", "Kokosmilch", "Kokosnussmilch", "Nuts, coconut milk, canned (liquid expressed from grated meat and water)", "1 Dose 400 ml=400;1 Portion=100", "zutat")
e("knoedel", "Semmelknödel", "Knödel|Kartoffelknödel|Klöße|Kloß", "W:knoedel", "1 Knödel=120;2 Knödel=240", "beilage", rf="sosse")
e("maultaschen", "Maultaschen", "Maultasche", "W:maultaschen", "1 Maultasche=60;4 Maultaschen=240", "gericht", rf="oel")
e("sushi", "Sushi", "Maki|Nigiri|Inside-Out|California Roll", "W:sushi", "1 Stück=25;8 Stück=200;12 Stück=300", "gericht")
e("milchreis", "Milchreis", "", "W:milchreis", "1 Schale=250", "suess")
e("lahmacun", "Lahmacun", "türkische Pizza", "W:lahmacun", "1 Lahmacun=180", "gericht")

W = {  # je 100 g/ml: kcal, eiweiss, kh, fett, koffein
 "hafermilch": (46, 1.0, 6.6, 1.5, None), "skyr": (63, 11.0, 4.0, 0.2, None), "magerquark": (67, 12.0, 4.0, 0.3, None),
 "quark20": (109, 12.0, 3.5, 5.0, None), "doenerfleisch": (215, 18.0, 3.0, 15.0, None), "tzatziki": (110, 4.0, 4.0, 9.0, None),
 "bratensosse": (40, 1.0, 5.0, 1.8, None), "spezi": (40, 0.0, 10.0, 0.0, 6.0), "eistee": (28, 0.0, 6.9, 0.0, 2.0),
 "smoothie": (55, 0.6, 12.0, 0.2, None), "bier_af": (25, 0.4, 5.5, 0.0, None), "radler": (40, 0.3, 6.5, 0.0, None),
 "knoedel": (180, 6.0, 30.0, 4.0, None), "maultaschen": (190, 8.0, 25.0, 6.0, None), "sushi": (145, 5.0, 28.0, 1.5, None),
 "hollandaise": (300, 1.0, 5.0, 30.0, None), "hotdog": (250, 10.0, 22.0, 13.0, None), "muesli": (360, 9.5, 63.0, 6.5, None), "milchreis": (115, 3.5, 19.0, 3.0, None), "lahmacun": (210, 9.0, 30.0, 6.0, None),
}
WQUELLE = "Schätzung aus typischen Herstellerangaben (kein passender USDA-Eintrag)"

# Gerichte: (id, name, synonyme, zutaten "id=g;...", portionen (leer = 1 Portion = Summe), kategorie, getraenk, rf)
D = []
def g(i, name, syn, zut, kat="gericht", ml=False, rf=None, port=""):
    D.append(dict(id=i, name=name, syn=syn, zut=zut, kat=kat, ml=ml, rf=rf, port=port))
g("schnitzel_pommes", "Schnitzel mit Pommes", "Schnitzel Pommes|Wiener Schnitzel mit Pommes", "schnitzel_paniert=180;pommes=150;ketchup=20", rf="sosse")
g("jaegerschnitzel", "Jägerschnitzel", "Schnitzel mit Pilzsoße|Rahmschnitzel", "schnitzel_paniert=180;bratensosse=100;champignons=60")
g("doener", "Döner", "Döner Kebab|Döner im Brot|Dönertasche|Kebab|Gyros Pita", "pita=100;doenerfleisch=120;salat=30;tomate=30;zwiebel=15;tzatziki=50")
g("dueruem", "Dürüm", "Dürüm Döner|Yufka|Döner Wrap", "wrap=90;doenerfleisch=130;salat=40;tomate=30;zwiebel=15;tzatziki=50")
g("doener_teller", "Dönerteller mit Pommes", "Dönerteller|Döner Box|Dönerbox|Gyros Teller", "doenerfleisch=150;pommes=150;salat=50;tomate=30;tzatziki=60")
g("falafel_duerum", "Falafel-Dürüm", "Falafel Wrap|Falafel im Brot", "wrap=90;falafel=100;salat=50;tomate=30;hummus=40")
g("falafel_teller", "Falafelteller", "Falafel mit Hummus", "falafel=120;hummus=60;pita=60;salat=50;tomate=40")
g("spaghetti_bolognese", "Spaghetti Bolognese", "Bolognese|Nudeln mit Hackfleischsoße|Spaghetti Bolo|Pasta Bolognese", "nudeln_gekocht=250;hackfleisch=80;tomatensosse=120;parmesan=5;oel=5")
g("spaghetti_tomate", "Nudeln mit Tomatensoße", "Spaghetti Napoli|Pasta Pomodoro|Nudeln mit Soße", "nudeln_gekocht=250;tomatensosse=125;parmesan=5")
g("carbonara", "Spaghetti Carbonara", "Carbonara|Pasta Carbonara", "nudeln_gekocht=250;speck=30;ei=30;parmesan=15;sahne=20")
g("pasta_pesto", "Nudeln mit Pesto", "Pasta Pesto|Pesto-Nudeln", "nudeln_gekocht=250;pesto=40;parmesan=5")
g("kaesespaetzle", "Käsespätzle", "Kässpätzle|Kasspatzn|Käsknöpfle", "spaetzle=250;emmentaler=60;zwiebel=20;butter=10")
g("currywurst", "Currywurst", "Currywurst ohne Pommes", "bratwurst=120;ketchup=60", rf=None)
g("currywurst_pommes", "Currywurst mit Pommes", "Currywurst Pommes|Curry Pommes", "bratwurst=120;ketchup=60;pommes=150;mayonnaise=25")
g("pommes_rotweiss", "Pommes rot-weiß", "Pommes Schranke|Pommes mit Ketchup und Mayo|Pommes Mayo", "pommes=150;mayonnaise=25;ketchup=25")
g("bratwurst_broetchen", "Bratwurst im Brötchen", "Rote Wurst|Bratwurstbrötchen|Wurst im Brötchen", "broetchen=55;bratwurst=120;senf=10")
g("leberkaesweck", "Leberkäsbrötchen", "Leberkäsweck|Leberkässemmel|Fleischkäsbrötchen", "broetchen=55;fleischwurst=120;senf=10")
g("fischbroetchen", "Fischbrötchen", "Matjesbrötchen|Bismarckbrötchen", "broetchen=55;hering=60;zwiebel=10")
g("muesli_milch", "Müsli mit Milch", "Müsli mit Milch|Cornflakes mit Milch|Müsli", "muesli=60;milch_fettarm=150", kat="fruehstueck")
g("muesli_joghurt", "Müsli mit Joghurt und Obst", "Joghurt mit Müsli|Joghurt-Bowl", "muesli=50;joghurt=150;beeren_mix=50", kat="fruehstueck")
g("porridge_milch", "Porridge mit Milch", "Haferbrei mit Milch|Haferflocken mit Milch|Porridge", "haferflocken=50;milch=200", kat="fruehstueck")
g("overnight_oats", "Overnight Oats", "Overnight-Oats", "haferflocken=50;milch=150;joghurt=50;beeren_mix=50", kat="fruehstueck")
g("quark_beeren", "Quark mit Beeren", "Magerquark mit Obst|Quark mit Früchten", "magerquark=250;beeren_mix=100;honig=10", kat="fruehstueck")
g("ruehrei", "Rührei", "Rührei mit Butter|Scrambled Eggs", "ei=165;butter=5;milch=15", kat="fruehstueck", port="aus 2 Eiern=123;aus 3 Eiern=185;aus 4 Eiern=247")
g("ruehrei_speck", "Rührei mit Speck", "Eier mit Speck|Bacon and Eggs", "ei=165;speck=30;butter=5", kat="fruehstueck")
g("ruehrei_toast", "Rührei auf Toast", "Rühreibrot", "ei=110;butter=5;toast=50", kat="fruehstueck")
g("kaesebrot", "Käsebrot", "Brot mit Käse|Butterbrot mit Käse", "mischbrot=45;butter=8;gouda=25", kat="brotzeit", port="1 Scheibe=78;2 Scheiben=156")
g("wurstbrot", "Wurstbrot", "Brot mit Wurst|Salamibrot", "mischbrot=45;butter=8;salami=20", kat="brotzeit", port="1 Scheibe=73;2 Scheiben=146")
g("schinkenbrot", "Schinkenbrot", "Brot mit Schinken", "mischbrot=45;butter=8;kochschinken=30", kat="brotzeit", port="1 Scheibe=83;2 Scheiben=166")
g("nutellabrot", "Nutellabrot", "Brot mit Nutella|Nutella-Brötchen", "mischbrot=45;butter=5;nussnougatcreme=20", kat="brotzeit", port="1 Scheibe=70;2 Scheiben=140")
g("kaesebroetchen", "Käsebrötchen", "Brötchen mit Käse", "broetchen=55;butter=8;gouda=25", kat="brotzeit")
g("schinkenbroetchen", "Schinkenbrötchen", "Brötchen mit Wurst|Wurstbrötchen|Salamibrötchen", "broetchen=55;butter=8;kochschinken=30", kat="brotzeit")
g("marmeladenbroetchen", "Brötchen mit Marmelade", "Marmeladenbrötchen|Butter und Marmelade|Honigbrötchen", "broetchen=55;butter=8;marmelade=20", kat="brotzeit")
g("avocadobrot", "Avocadobrot", "Avocado-Toast|Avocadotoast", "vollkornbrot=50;avocado=70;ei=0", kat="brotzeit")
g("salat_gemischt", "Gemischter Salat", "Beilagensalat|Salatteller|Salat mit Dressing", "salat=80;tomate=60;gurke=60;karotte=30;dressing=30", kat="salat")
g("salat_haehnchen", "Salat mit Hähnchen", "Hähnchensalat|Chicken Salad|Salat mit Putenstreifen", "salat=100;tomate=50;gurke=50;haehnchenbrust=120;dressing=30", kat="salat")
g("griechischer_salat", "Griechischer Salat", "Bauernsalat|Hirtensalat|Salat mit Feta", "salat=50;tomate=100;gurke=80;feta=60;oliven=20;zwiebel=20;oel=10", kat="salat")
g("obstsalat", "Obstsalat", "Fruchtsalat", "apfel=60;banane=50;orange=50;weintrauben=40", kat="obst")
g("haehnchen_reis", "Hähnchen mit Reis und Gemüse", "Hähnchen mit Reis|Chicken Rice|Reis mit Hähnchen", "haehnchenbrust=150;reis=180;gemuese_mix=150;oel=10")
g("haehnchen_curry", "Hähnchen-Curry mit Reis", "Curry|Chicken Curry|Thai Curry|Curry mit Reis", "reis=180;haehnchenbrust=120;kokosmilch=100;gemuese_mix=80")
g("gebratener_reis", "Gebratener Reis", "Bratreis|Fried Rice|Nasi Goreng", "reis=250;ei=50;gemuese_mix=80;oel=15;sojasosse=10")
g("gebratene_nudeln", "Gebratene Nudeln", "Bami Goreng|Mie Goreng|Asia-Nudeln|Wok-Nudeln", "eiernudeln=250;gemuese_mix=80;haehnchenbrust=60;oel=15;sojasosse=10")
g("poke_bowl", "Poke Bowl", "Bowl|Lachs-Bowl|Sushi Bowl", "reis=150;lachs=100;avocado=50;edamame=50;gurke=40;sojasosse=10")
g("chili", "Chili con Carne", "Chili", "hackfleisch=100;kidneybohnen=80;tomaten_passiert=150;mais=30;zwiebel=30;oel=5")
g("gulasch", "Gulasch", "Rindergulasch|Gulasch mit Soße", "rindersteak=150;zwiebel=50;tomaten_passiert=50;oel=10;bratensosse=100")
g("schweinebraten_knoedel", "Schweinebraten mit Knödel", "Schweinebraten mit Klößen|Braten mit Knödel und Rotkohl|Sonntagsbraten", "schweinebraten=180;knoedel=120;bratensosse=100;rotkohl=150")
g("bratkartoffeln_spiegelei", "Bratkartoffeln mit Spiegelei", "Bauernfrühstück|Bratkartoffeln mit Ei", "bratkartoffeln=250;spiegelei=100")
g("spargel_teller", "Spargel mit Kartoffeln und Hollandaise", "Spargel mit Schinken|Spargelteller", "spargel=400;kartoffeln=200;hollandaise=60;kochschinken=60")
g("backfisch_kartoffelsalat", "Backfisch mit Kartoffelsalat", "Fisch mit Kartoffelsalat|Fish and Chips", "fischstaebchen=150;kartoffelsalat=200")
g("pfannkuchen", "Pfannkuchen", "Pfannkuchen|Eierkuchen|Palatschinken|Crêpe|Pancake", "mehl=40;milch=80;ei=30;oel=5", kat="suess", port="1 Pfannkuchen=155;2 Pfannkuchen=310")
g("kaiserschmarrn", "Kaiserschmarrn", "Schmarrn", "mehl=60;milch=120;ei=100;zucker=20;butter=15;rosinen=15", kat="suess")
g("proteinshake_wasser", "Proteinshake mit Wasser", "Proteinshake|Eiweißshake|Shake mit Wasser|Whey mit Wasser", "whey=30;wasser=300", kat="getraenk", ml=True, port="1 Shake=330")
g("proteinshake_milch", "Proteinshake mit Milch", "Eiweißshake mit Milch|Whey mit Milch", "whey=30;milch_fettarm=300", kat="getraenk", ml=True, port="1 Shake=330")
g("cappuccino", "Cappuccino", "Cappu|Flat White", "espresso=30;milch=120", kat="getraenk", ml=True, port="1 Tasse=150;1 großer Becher=300")
g("latte_macchiato", "Latte Macchiato", "Latte|Caffè Latte|Milchkaffee|Café au lait", "espresso=30;milch=250", kat="getraenk", ml=True, port="1 Glas=280;1 großer Becher 0,4 l=400")
g("kaffee_milch", "Kaffee mit Milch", "Kaffee mit Schuss Milch|Kaffee weiß", "kaffee=200;milch=20", kat="getraenk", ml=True, port="1 Tasse=220;1 Becher=330")
g("weinschorle", "Weinschorle", "Schorle weiß|Spritzer|Gespritzter", "weisswein=125;wasser=125", kat="getraenk", ml=True, port="1 Glas 0,25 l=250;1 Glas 0,5 l=500")

def r(x, n=1):
    return None if x is None else round(x + 0.0, n)

def portionen(text):
    aus = []
    for teil in [t for t in text.split(";") if t.strip()]:
        w, m = teil.rsplit("=", 1)
        aus.append({"wort": w.strip(), "menge": float(m)})
    return aus

eintraege, nach_id, fehlt = [], {}, []
for x in G:
    o = {"id": x["id"], "name": x["name"], "synonyme": [s for s in x["syn"].split("|") if s],
         "kategorie": x["kat"], "einheit": "ml" if x.get("ml") else "g", "getraenk": bool(x.get("ml"))}
    if x["usda"].startswith("W:"):
        k, p, kh, f, kf = W[x["usda"][2:]]
        o.update(kcal=k, eiweiss=p, kh=kh, fett=f)
        if kf is not None: o["koffein_mg"] = kf
        o["quelle"] = WQUELLE
    else:
        fid, v = finde(x["usda"])
        if fid is None:
            fehlt.append((x["id"], x["usda"])); continue
        fak = x.get("dichte", 1.0) * x.get("faktor", 1.0)
        o.update(kcal=r(v.get("kcal", 0) * fak, 0), eiweiss=r(v.get("p", 0) * fak), kh=r(v.get("kh", 0) * fak), fett=r(v.get("f", 0) * fak))
        if v.get("koff"): o["koffein_mg"] = r(v["koff"] * fak, 0)
        q = "USDA FoodData Central SR Legacy, FDC %s (%s)" % (fid, v["desc"])
        if x.get("ml"): q += ", je 100 g auf 100 ml umgerechnet" + (" (Dichte %.2f)" % x["dichte"] if x.get("dichte") else "")
        if x.get("quelle_zusatz"): q += "; " + x["quelle_zusatz"]
        o["quelle"] = q
    o["portionen"] = portionen(x["port"])
    if x.get("rf"): o["rueckfrage"] = x["rf"]
    eintraege.append(o); nach_id[o["id"]] = o

for f in fehlt: print('FEHLT', f)
# Schnitzel paniert als Gericht neu berechnen (Zutaten gehen vor)
def gericht(i, name, syn, zut, kat, ml, rf, port):
    teile = []
    for t in zut.split(";"):
        z, m = t.split("="); m = float(m)
        if m <= 0: continue
        if z not in nach_id: raise SystemExit("Zutat fehlt: %s in %s" % (z, i))
        teile.append((nach_id[z], m))
    summe = sum(m for _, m in teile)
    def s(feld):
        return sum((z.get(feld) or 0) * m / 100 for z, m in teile) * 100 / summe
    o = {"id": i, "name": name, "synonyme": [x for x in syn.split("|") if x], "kategorie": kat,
         "einheit": "ml" if ml else "g", "getraenk": ml,
         "kcal": r(s("kcal"), 0), "eiweiss": r(s("eiweiss")), "kh": r(s("kh")), "fett": r(s("fett"))}
    kf = s("koffein_mg")
    if kf > 0: o["koffein_mg"] = r(kf, 0)
    geschaetzt = any(z["quelle"] == WQUELLE for z, _ in teile)
    o["quelle"] = "berechnet aus Zutaten (USDA FoodData Central SR Legacy" + (", teils geschätzt" if geschaetzt else "") + ")"
    o["zutaten"] = [{"id": z["id"], "menge": m} for z, m in teile]
    o["portionen"] = portionen(port) if port else [{"wort": "1 Portion", "menge": summe}]
    if rf: o["rueckfrage"] = rf
    return o

sz = gericht("schnitzel_paniert", "Schnitzel paniert", "Wiener Schnitzel|Schweineschnitzel|Schnitzel|Putenschnitzel paniert", "schweinekotelett=130;paniermehl=25;ei=10;oel=15", "fleisch", False, "sosse", "1 Schnitzel=180;1 kleines Schnitzel=130")
for k, o in enumerate(eintraege):
    if o["id"] == "schnitzel_paniert": eintraege[k] = sz
nach_id["schnitzel_paniert"] = sz
for x in D:
    o = gericht(x["id"], x["name"], x["syn"], x["zut"], x["kat"], x["ml"], x["rf"], x["port"])
    eintraege.append(o); nach_id[o["id"]] = o

if fehlt:
    for f in fehlt: print("FEHLT", f)
    raise SystemExit(1)
ids = [o["id"] for o in eintraege]
assert len(ids) == len(set(ids)), [i for i in ids if ids.count(i) > 1]
aus = {"version": 1, "stand": "2026-11-26",
       "quelle": "USDA, Agricultural Research Service. FoodData Central, SR Legacy (April 2018), gemeinfrei (CC0). "
                 "Gerichte aus diesen Zutaten berechnet; wenige Einträge ohne USDA-Gegenstück geschätzt (Feld quelle).",
       "hinweis": "Werte je 100 g bzw. je 100 ml (einheit). Mengen der Portionen sind typische Werte.",
       "eintraege": eintraege}
kopf = {k: v for k, v in aus.items() if k != "eintraege"}
zeilen = ",\n".join("  " + json.dumps(o, ensure_ascii=False) for o in eintraege)
text = json.dumps(kopf, ensure_ascii=False, indent=1)[:-2] + ',\n "eintraege": [\n' + zeilen + "\n ]\n}\n"
json.loads(text)
open(ziel, "w").write(text)
print(len(eintraege), "Einträge,", sum(1 for o in eintraege if "zutaten" in o), "Gerichte,", sum(1 for o in eintraege if o["quelle"] == WQUELLE), "geschätzt")
