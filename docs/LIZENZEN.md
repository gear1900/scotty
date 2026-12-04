# Lizenzen und Herkunft

Stand: 2026-11-28, Nachtrag 2026-12-02 (Claude for Foundation Models, Abschnitt 9; Repo-Lizenz MIT, Abschnitt 8).
Alle Lizenztexte und Seiten wurden an diesem Tag am Original gelesen, sofern in der Tabelle „ja“ steht. Fundstellen
stehen in jedem Abschnitt.

> **Kein Rechtsrat.** Diese Datei hat Claude zusammengestellt, kein Anwalt. Sie trennt überall zwischen dem, was im
> Lizenztext steht (**Text**, wörtlich zitiert), und der eigenen Lesart (**Lesart**). Die Lesart ist eine
> Arbeitsgrundlage für Entscheidungen des Anbieters, keine rechtliche Bewertung.

## Übersicht

| Bestandteil | Lizenz | Pflicht in der App | Pflicht im Repo | Geprüft am Original |
|---|---|---|---|---|
| Claude for Foundation Models 0.2.3 (Swift-Paket, Anthropic) | Apache 2.0, keine `NOTICE`-Datei | Urheberzeile „Copyright 2026 Anthropic PBC“ und Lizenztext zeigen (§ 4 a) | Nichts, solange das Paket nur eingebunden und nicht kopiert wird (Lesart) | ja (2.12.) |
| Polar BLE SDK 8.6.0 (Swift-Paket) | eigene Lizenz von Polar Electro Oy („Software Development Kit Limited License Agreement“) | Urheber- und Lizenzhinweis (§ 4.3, Kurzfassung); Lizenztext zeigen | Nichts, solange das SDK nur als Paket eingebunden und nicht kopiert wird (Lesart); kein Logo, keine Partnerschaft andeuten | ja |
| SwiftProtobuf 1.41.0 (über das SDK) | Apache 2.0 mit „Runtime Library Exception“ | keine (Ausnahme befreit den Binärcode von der Nennung); Nennung freiwillig | – | ja |
| Zip 2.1.2 (über das SDK) | MIT | Urheber- und Lizenzhinweis | – | ja |
| minizip (in Zip enthalten) | zlib-Lizenz laut Dateikopf | Nennung empfohlen | – | teilweise (Dateikopf ja, zlib-Lizenztext nicht) |
| Open Food Facts (Abfrage zur Laufzeit) | Datenbank ODbL 1.0, Einzelinhalte DbCL 1.0, Fotos CC BY-SA | Nennung „Open Food Facts“ mit Lizenz und Link | Nennung, falls OFF-Werte im Repo liegen (5 Einträge im Grundstock) | ja |
| Bundeslebensmittelschlüssel 4.0 (`BLS.json`, 79 Einträge in `Naehrwerte.json`) | CC BY 4.0 | Nennung MRI, Lizenz mit Link, Hinweis „verändert/gekürzt“ | dasselbe in README und in der Datei | ja |
| USDA FoodData Central SR Legacy (`Naehrwerte.json`) | gemeinfrei, CC0 1.0 | keine; Nennung erbeten | keine; Nennung erbeten | ja |
| Grundstock `Produktliste.swift` (18 Produkte) | Herstellerangaben, 5 aus Open Food Facts | wie Open Food Facts | wie Open Food Facts | Herkunft laut Code ja; Herstellerseiten nicht erneut abgerufen |
| `Restaurants.swift` McDonald's (34) | Herstellerangaben mcdonalds.com/de | – | – | Herkunft laut Code ja; Nutzungsbedingungen der Seite nein |
| `Restaurants.swift` Kaufland (4) | 2 × fddb-Nutzereintrag, 2 × Schätzung | – | – | Herkunft laut Code ja; fddb-Bedingungen nein |
| Übungsfilme (8 MP4, 4 Übungen) | eigene Arbeit (von Claude per Skript gezeichnet) | – | – | ja (Repo, Wissensbasis) |
| App-Symbol | eigene Arbeit (Skript `app/Skripte/erzeuge-icon.swift`) | – | – | ja |
| Renpho-Protokoll | eigene Mitschnitte; Vorlagen ble-scale-sync (GPL-3.0), renpho_fitness_scale_ble (MIT) | siehe Abschnitt 7 | siehe Abschnitt 7 | Lizenzen ja; Bewertung nein |

---

## 1. Polar BLE SDK

Fundstelle: `Polar_SDK_License.txt` (92 Zeilen) und `ThirdPartySoftwareListing.txt` im Paket-Checkout
`SourcePackages/checkouts/polar-ble-sdk`, Version 8.6.0, Commit `a18720354a75dd5682e40351367976c6c9a96831`
(dasselbe wie in `Package.resolved`). Ganz gelesen am 2026-11-28. GitHub meldet für das Repo
`polarofficial/polar-ble-sdk` die Lizenz als „Other“.

### Was der Text sagt

**Nutzung, auch kommerziell** (Kurzfassung oben und § 1):
> „You are allowed to use the SDK for the development of software for your private as well as for commercial use“

> „to develop, test and commercialize (if You so select) Your Licensee Software“

**Pflicht: Hinweise** (Kurzfassung und § 4.3):
> „as long as you include the original copyright and license notice in any copy of the software/source“

> „You agree to make adequate copyright markings to the Licensee Products regarding the use of the Licensed Materials.“

**Weitergabe** (§ 3.1): erlaubt ist, das SDK
> „copy and distribute object code form of the Licensed Materials together with Developer Software to End-Users solely for purpose of enabling Data transfer between POLAR product and Developer Software.“

**Kosten** (§ 6): „Licensed Materials shall be offered free of charge“.

**Daten** (§ 3.2, § 3.3): nicht für medizinische Zwecke gedacht, Haftung dafür liegt beim Entwickler:
> „Licensed Materials and Polar's devices are not intended to be used in life critical, life supporting or medical purpose.“

> „You shall be responsible of the proper handling of Data, taking into consideration all applicable laws and regulations, including […] privacy and data protection laws.“

**Name und Logo „Polar“** (§ 2 „Logos“, § 4.4, § 9.3):
> „You may not use POLAR, Polar logo, POLAR's product names […] as a Developer Software trademark or trade name or for its marketing or advertising purposes, or indicate any association with Polar, express or implied, without Polar's specific written consent.“

> „You agree not to imply to third parties existence of any business relationship, partnership or affiliation with Polar or use Polar as a reference without Polar's prior written consent.“

**Vertraulichkeit** (§ 2, § 9.1): „Confidential Information“ umfasst ausdrücklich auch „Licensed Materials and its copies“.
Weitergabe ist verboten, ausgenommen Information, die
> „was in the public domain at the time of disclosure or later became part of the public domain“.

Rückmeldungen an Polar (§ 4.2) gehören Polar und gelten als Polars vertrauliche Information.

**Kündigung** (§ 10.2–10.4): Polar kann mit 90 Tagen Frist kündigen, bei nicht behobenem Verstoß nach 7 Tagen sofort.
Danach:
> „You shall cease the use of Licensed Materials […] and destroy and delete all copies“.

**Übertragung** (§ 12.5): „You shall not have the right to assign this Agreement to a third party without the prior written consent of Polar.“

**Recht** (§ 12.6): finnisches Recht, Gericht Oulu.

**Fremdsoftware im SDK** (`ThirdPartySoftwareListing.txt`): Protocol Buffers (BSD-artig, Google), RxSwift (MIT),
RxJava und RxAndroid (Apache 2.0), dazu der Apache-2.0-Text. Das iOS-Paket 8.6.0 hängt laut `Package.swift` aber nur
an `swift-protobuf` und `Zip`; RxSwift ist dort nicht eingebunden. Tatsächlich aufgelöst sind
`swift-protobuf` 1.41.0 (Apache 2.0, `LICENSE.txt` mit „Runtime Library Exception“, gelesen) und `Zip` 2.1.2 (MIT,
`LICENSE`, gelesen; enthält Quelltext von minizip, Dateikopf: „distributed under the terms of the same license as
zlib“).

### Lesart

- App im Store, kostenlos und später bezahlt: Der Text erlaubt das ausdrücklich, solange die Bedingungen eingehalten werden.
- Pflicht in der App: ein Urheber- und Lizenzhinweis. Die Lizenzdatei selbst nennt keine Urheberzeile; die Quelldateien
  tragen „Copyright © 2026 Polar Electro Oy. All rights reserved.“ Am sichersten: diese Zeile plus den vollen
  Lizenztext auf der Seite „Quellen und Lizenzen“.
- Öffentliches Repo mit dem SDK als Paket-Abhängigkeit: Das Repo enthält dann nur den Verweis (URL und Version in
  `project.yml`/`Package.resolved`), keine Kopie des SDK. Der Text regelt Kopien; ein Verweis ist keine. Das SDK selbst
  liegt öffentlich auf GitHub, fällt also unter die Ausnahme „public domain“ in § 9.1 a. Nicht machen: den SDK-Quelltext
  ins Repo kopieren (§ 3.1 erlaubt nur die Weitergabe als Objektcode).
- Name „Polar“: Store-Text und README nennen Polar nur, um zu sagen, womit Scotty zusammenarbeitet, und sagen „keine
  Partnerschaft“. Ob eine solche beschreibende Nennung („funktioniert mit dem Polar Loop“) schon „marketing or
  advertising purposes“ im Sinne von § 4.4 ist, sagt der Text nicht eindeutig. Kein Polar-Logo, kein Polar im Namen,
  Untertitel oder Symbol. Siehe offene Punkte.
- Daten: Scotty darf nicht als medizinisches Gerät auftreten; Datenschutz liegt beim Anbieter (deckt sich mit „alles bleibt
  auf dem Gerät“).
- Kündigung: Kündigt Polar, muss die Polar-Anbindung aus der App. Die App sollte auch ohne Band sinnvoll bleiben (tut sie heute).
- Übertragung: Soll Scotty später einer Firma gehören, braucht das die schriftliche Zustimmung von Polar.

## 2. Open Food Facts

Fundstellen (alle am 2026-11-28 gelesen):
- Nutzungsbedingungen: <https://world.openfoodfacts.org/terms-of-use> (Abschnitt „Terms and conditions for re-use“; laut Seite gilt im Zweifel die französische Fassung)
- API-Einführung: <https://openfoodfacts.github.io/openfoodfacts-server/api/>
- ODbL 1.0: <https://opendatacommons.org/licenses/odbl/1-0/>
- DbCL 1.0: <https://opendatacommons.org/licenses/dbcl/1-0/>

### Was der Text sagt

**Lizenzen** (Nutzungsbedingungen): „The Open Food Facts database is available under the Open Database License.
Individual contents of the database are available under the Database Contents License.“ Fotos: CC BY-SA.

**Nennung** (Nutzungsbedingungen, „Authorship and attribution“):
> „have to mention the licence and to attribute the authorship to Open Food Facts with a link to https://openfoodfacts.org […] or the product page“

**Weitergabe** (Nutzungsbedingungen): „Derivative works must be shared under the same conditions.“
ODbL § 4.4 b: „Extraction or Re-utilisation of the whole or a Substantial part of the Contents into a new database is
a Derivative Database“. ODbL § 4.3 gibt als Beispiel für den Hinweis bei einem „Produced Work“:
> „Contains information from DATABASE NAME, which is made available here under the Open Database License (ODbL).“

„Substantial“ heißt laut ODbL „substantial in terms of quantity or quality or a combination of both“; wiederholtes
systematisches Entnehmen kleiner Teile kann zusammen „Substantial“ sein.

**Schnittstelle** (API-Einführung):
> „The User-Agent should be in the form of AppName/Version (ContactEmail).“

> „15 req/min/IP address for all read product queries […] 10 req/min/IP address for all search queries […]; don't use it for a search-as-you-type feature“

> „If your requests come from your users directly (ex: mobile app), the rate limits apply per user.“

Erbeten (nicht Pflicht): das „API usage form“ ausfüllen. API v2 gilt als „Deprecated — still supported“, v3 ist
empfohlen. Volltextsuche läuft über `search.openfoodfacts.org` (Search-a-licious); eigene Grenzen dafür nennt die
Seite nicht.

### Was im Repo steckt

- Laufzeit (`app/Kern/Ernaehrung/OpenFoodFacts.swift`): Abfrage per Strichcode
  (`world.openfoodfacts.org/api/v2/product/…`) und Textsuche (`search.openfoodfacts.org/search`). User-Agent heute
  `Scotty/1.0 (iOS)`, also ohne Kontaktadresse. Treffer werden erst nach Bestätigung durch den Nutzer in dessen eigene
  Produktliste auf dem Gerät übernommen (Feld `quelle` = „Open Food Facts (EAN …)“).
- Mitgeliefert: 5 der 18 Grundstock-Produkte in `Produktliste.swift` tragen Werte aus Open Food Facts (ESN Isoclear,
  Paulaner Spezi Zero, Red Bull Orange Edition, Coca-Cola Original, Haydi Ayran); bei yfood Classic Choco steht OFF nur als
  Gegenprobe im Quellentext.
- `Naehrwerte.json` und `werkzeuge/naehrwerte/` (`bau.py`, `index.py`, `s.py`): keine Daten aus Open Food Facts; das
  Skript liest nur USDA-CSV-Dateien, jeder Eintrag hat ein Feld `quelle` (USDA, BLS oder Schätzung).
- `BLS.json`: keine OFF-Daten.

### Lesart

- Die Nennungspflicht greift sicher: in der App (Laufzeit-Abfrage) und für die 5 mitgelieferten Produkte.
- Weitergabe-Pflicht (Share-Alike): 5 Produkte aus einer Datenbank mit Millionen Einträgen sind der Menge nach kein
  „Substantial part“. Ob sie es der Qualität nach sind, sagt der Text nicht. Am saubersten ist eine von zwei Wegen:
  (a) die 5 Werte durch Herstellerangaben ersetzen (Quelle wie bei yfood), dann liegen keine OFF-Daten im Repo; oder
  (b) sie behalten, mit Nennung und ODbL-Hinweis an der Liste.
- Was ein Nutzer selbst aus OFF übernimmt, bleibt auf seinem Gerät; das ist keine öffentliche Weitergabe.
- User-Agent sollte eine Kontaktadresse tragen, sobald Scotty eine Support-Adresse hat.

## 3. Bundeslebensmittelschlüssel (BLS) 4.0

Fundstellen (am 2026-11-28 gelesen):
- FAQ: <https://blsdb.de/faq>, Fragen 16 und 17
- Datensatz mit DOI: <https://doi.org/10.25826/Data20251217-134202-0> → OpenAgrar, Eintrag `openagrar_mods_00112643`, Kennzeichen „CC BY 4.0“ mit Link auf <https://creativecommons.org/licenses/by/4.0/>
- CC BY 4.0, Rechtstext: <https://creativecommons.org/licenses/by/4.0/legalcode.en>, Abschnitt 3(a)

### Was der Text sagt

FAQ 17: „Die Daten können frei genutzt werden - für wissenschaftliche Forschung und Lehre, Ernährungsberatung und
-planung, App- und Softwareentwicklung sowie in der Lebensmittelindustrie.“

FAQ 16 (empfohlene Zitierweise, wörtlich):
> Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS), Version 4.0 — Deutsche Nährstoffdatenbank. Karlsruhe. DOI: 10.25826/Data20251217-134202-0

CC BY 4.0, 3(a)(1): bei Weitergabe, auch verändert, Urheber nennen, auf die Lizenz verweisen und
> „indicate if You modified the Licensed Material and retain an indication of any previous modifications“

3(a)(2): Das darf „in any reasonable manner based on the medium“ geschehen, z. B. über einen Link.

### Was im Repo steckt

- `app/Kern/Ernaehrung/BLS.json`: alle 7.140 Einträge, gekürzt auf Code, Name, kcal, Eiweiß, Fett, Kohlenhydrate.
  Feld `quelle` enthält die Zitierweise und „(CC BY 4.0)“, aber keinen Hinweis auf die Kürzung.
- `Naehrwerte.json`: 79 Einträge mit Werten aus dem BLS (Feld `bls`).
- `werkzeuge/bls/` baut beides aus der Rohdatei (Rohdatei nicht im Repo).
- `BLSTabelle.portion` setzt Portionsgrößen je Hauptgruppe; die stammen nicht aus dem BLS, sondern sind von Claude gesetzt (steht im Code).

### Lesart

Die gekürzte `BLS.json` darf ins öffentliche Repo und in die App, mit Nennung, Lizenzlink und einem Satz, dass sie
gekürzt ist. Fehlt heute: der Hinweis „gekürzt auf Energie und drei Hauptnährstoffe“ im Feld `quelle` und in der App.

## 4. USDA FoodData Central

Fundstelle: <https://fdc.nal.usda.gov/api-guide>, Abschnitt „Licensing“, gelesen am 2026-11-28. Die SR-Legacy-Daten
(April 2018) liegen unter <https://fdc.nal.usda.gov/download-datasets>; die Seite sagt: „SR Legacy is the final
release of the Standard Reference data type. These data will not be updated.“

### Was der Text sagt

> „USDA FoodData Central data are in the public domain and they are not copyrighted. They are published under CC0 1.0 Universal (CC0 1.0)“

> „No permission is needed for their use, but we request that users list FoodData Central as the source of the data“

Empfohlene Zitierweise (wörtlich, mit dem Zusatz der Seite, dass Jahr und Ausgabe sich ändern):
> U.S. Department of Agriculture, Agricultural Research Service. FoodData Central, 2019. fdc.nal.usda.gov.

### Was im Repo steckt

`Naehrwerte.json` (448 Einträge): 291 direkt aus SR Legacy (je mit FDC-Nummer), 58 aus USDA-Zutaten berechnet (10
davon „teils geschätzt“), 79 aus dem BLS, 20 geschätzt (siehe Abschnitt 5).

### Lesart

Keine Pflicht; die Nennung ist erbeten und gehört trotzdem auf die Quellenseite. Zitierweise mit Ausgabe:
„U.S. Department of Agriculture, Agricultural Research Service. FoodData Central, SR Legacy (April 2018).
fdc.nal.usda.gov.“

## 5. Eigene Listen: Herkunft der Zahlen

Quelle: die Felder `quelle` in `Produktliste.swift`, `Restaurants.swift` und `Naehrwerte.json`, Stand des Repos
am 2026-11-28. Die Herstellerseiten wurden heute nicht erneut abgerufen.

### `Produktliste.swift` – Grundstock (18 Produkte)

| Gruppe | Anzahl | Herkunft |
|---|---|---|
| yfood Drinks | 9 | Herstellerseite yfood.com (geprüft 18.–28.11.) |
| yfood Classic Choco | 1 | Herstellerangaben über shop-apotheke.com (yfood.com war nicht erreichbar) |
| ESN, Paulaner, Red Bull, Coca-Cola, Haydi | 5 | Open Food Facts (Abschnitt 2); Koffein bei Spezi und Cola als „Richtwert“ |
| Körfez Ayran | 1 | Nährwerttabelle auf der Packung (eigenes Foto 21.11.) |
| Bürger Gemüse Maultaschen | 1 | Herstellerseite buerger.de |
| true fruits Smoothie green | 1 | Herstellerseite true-fruits.com; Koffein geschätzt aus 0,1 % Matcha |

### `Restaurants.swift` (38 Produkte)

| Gruppe | Anzahl | Herkunft |
|---|---|---|
| McDonald's Deutschland | 34 | offizielle Produktseiten mcdonalds.com/de, gelesen 26.11.; auf 100 g/ml umgerechnet |
| Kaufland Backshop: Pizza Salami, Hot Dog | 2 | **fddb.info-Nutzereinträge**, über Claude am 21.11. |
| Kaufland Backshop: Teigstange mit Hummus und Ajvar, Börek Spinat-Käse | 2 | **von Claude geschätzt** |

### `Naehrwerte.json` – reine Schätzungen (20)

Feld `quelle` = „Schätzung aus typischen Herstellerangaben (kein passender USDA-Eintrag)“: Müsli, Haferdrink, Skyr,
Magerquark, Speisequark 20 %, Dönerfleisch, Bratensoße, Sauce Hollandaise, Tzatziki, Spezi, Eistee, Smoothie, Bier
alkoholfrei, Radler, Hot Dog, Semmelknödel, Maultaschen, Sushi, Milchreis, Lahmacun. Welche Herstellerangaben gemeint
sind, ist nicht festgehalten.

### Kandidaten zum Entfernen oder Ersetzen

1. **Kaufland Pizza Salami und Hot Dog** (fddb-Nutzereinträge). fddb hat eigene Nutzungsbedingungen; die sind nicht
   gelesen. Ersatz: BLS (Pizza Salame 251 kcal, Hot Dog 231 kcal je 100 g laut Wissensbasis) oder ein Etikett-Foto.
2. **Kaufland Teigstange und Börek** (Schätzung von Claude). Ersatz: BLS (Blätterteigtaschen Spinat/Schafskäse) oder weglassen.
3. **Die 20 Schätzungen in `Naehrwerte.json`**: rechtlich kein Fremdmaterial (Lesart), aber ohne Beleg. Die meisten
   haben ein BLS-Gegenstück (Skyr, Quark, Maultaschen, Semmelknödel, Milchreis, Sushi, Hot Dog …); damit hätte jeder
   Eintrag eine belegte Quelle.
4. **Die 5 OFF-Werte im Grundstock**: nur, wenn der Anbieter keine ODbL-Daten im Repo haben will (Abschnitt 2).
5. **McDonald's**: Herstellerangaben sind belegt. Ob die Nutzungsbedingungen von mcdonalds.com das Abschreiben von
   Nährwerten in eine Liste regeln, ist nicht geprüft. Die Marke wird in der App nur zum Erkennen genutzt.

## 6. Übungsfilme und App-Symbol

**Übungsfilme** (`app/Scotty/Ressourcen/Uebungsfilme/`, 8 MP4: Bankdrücken, Kniebeuge, Klimmzug, Latzug, je dunkel
und hell): laut Commit `442c99c` im alten Repo („eigene Animationen“, 23.11.) und
den internen Notizen zum Übungsfilm von Claude mit einem eigenen Python-Skript
(`uebungsfilm.py`, nur Pillow) aus Beschreibungsdateien gezeichnet. Keine fremden Figuren oder Vorlagen; fertige GIFs
anderer Anbieter (ExerciseDB, FitnessProgramer, modusx) wurden ausdrücklich verworfen, weil „nicht frei nutzbar“.
Das Skript selbst liegt nicht im Repo, sondern nur in einem Sitzungsordner der Claude-App.

**App-Symbol** (`AppIcon.png`, 1024 × 1024): von `app/Skripte/erzeuge-icon.swift` (liegt im Repo) aus Linien und
einem Kreis erzeugt, grüner Grund, weiße Sucher-Ecken und Punkt. Bytegleich mit dem Stand vom 18.11. (Commit
`e1d321e` im alten Repo). Keine fremden Grafiken. Laut Fahrplan Stufe 4 bekommt Scotty noch ein neues Symbol; dessen
Herkunft muss dann hier nachgetragen werden.

**Lesart:** Beides ist eigene Arbeit vom Anbieter (mit Claude erstellt). Keine Fremdrechte erkennbar.

## 7. Renpho MorphoScan: Herkunft des Protokollwissens

Nur sachlich, keine Bewertung. Fundstellen: Kommentare in `app/Kern/Waage/WaagenProtokoll.swift` und
`WaagenBluetooth.swift`; Lizenzen per GitHub-API und Lizenzdatei am 2026-11-28 gelesen.

| Was | Woher laut Code | Lizenz der Quelle |
|---|---|---|
| iComon-„General“-Protokoll (Dienst FFB0), Rahmen, Prüfsumme | Mitschnitt in GitHub-Issue `ronnnnnnnnnnnnn/renpho_fitness_scale_ble#23` (von Nutzer Ni3kjm, 28.10.2026) | Repo: MIT („Copyright (c) 2026 Ron“). Für den Inhalt eines Issues gilt nicht automatisch die Repo-Lizenz. |
| Renpho-eigenes Protokoll (Dienst 1A10): Befehle, Aufbau der Widerstandsmeldung | `KristianP26/ble-scale-sync` (Adapter für die R-MSC04, Issues #117 und #497); an der eigenen R-MSC01 am 24.11. per Mitschnitt am iPhone bestätigt | GPL-3.0 |

**Körperfettformel entfernt (Entscheid vom 2026-11-28).** Bis dahin rechnete die App einen eigenen Fettwert mit der
Herstellerformel WLA25, deren Koeffizienten aus openScale (`Wla25BodyComposition.kt`, GPL-3.0) übernommen waren;
openScale schreibt im Dateikopf, die Formel sei aus der Bibliothek der Hersteller-App übertragen. Die Rechnung ist
aus dem Code entfernt. Scotty zeigt Körperfett, Skelettmuskel und Viszeralfett nur noch so, wie die Waage sie meldet;
die Magermasse ist Gewicht ohne den gemeldeten Fettanteil.

## 8. Lizenz für das Repo selbst

**Entschieden am 2026-12-02: MIT.** Name „Scotty“ und App-Symbol sind nicht mitlizenziert; die Nährwert-Daten
behalten ihre eigenen Lizenzen (USDA CC0, BLS CC BY 4.0, Open Food Facts ODbL). Die Abwägung davor:

- **MIT.** Jeder darf den Code nutzen, ändern und auch verkaufen, solange der Hinweis auf den Urheber erhalten bleibt. Der Anbieter kann Scotty trotzdem selbst bezahlt anbieten, aber ein Fremder könnte eine
  Kopie in den Store stellen (Name und Symbol schützt die MIT-Lizenz nicht, die sind Markensache).
- **Apache 2.0.** Wie MIT, dazu eine ausdrückliche Patentlizenz und eine `NOTICE`-Datei, die bei Weitergabe mitgehen
  muss. Für eine App ohne Patente bringt das gegenüber MIT wenig außer mehr Text.
- **„Quelle sichtbar, alle Rechte vorbehalten“** (keine Open-Source-Lizenz). Jeder kann lesen und prüfen, was die App
  tut, aber nichts übernehmen; der Anbieter behält alle Wege offen, auch eine bezahlte App ohne Nachbau. Nachteil: Beiträge von
  außen sind rechtlich unklar, und GitHub erlaubt laut eigenen Bedingungen trotzdem das Ansehen und Forken auf GitHub.

Spricht eine der Lizenzen oben dagegen? Polar nicht: Das Repo enthält das SDK nicht, nur den Verweis (Lesart). Open
Food Facts nur, wenn die 5 OFF-Werte drinbleiben und als „Derivative Database“ gelten würden; dann bräuchte genau diese
Liste ODbL, nicht das ganze Repo (Lesart). BLS (CC BY) und USDA (CC0) passen zu allen drei.

**Empfehlung damals (klar als Empfehlung, keine rechtliche Aussage):** MIT, aber erst, wenn die Kaufland-Einträge belegt
sind und die Nennungen unten in App und README stehen. Will der Anbieter eine bezahlte Fassung ernsthaft offenhalten und
Nachbauten im Store vermeiden, ist „Quelle sichtbar, alle Rechte vorbehalten“ die vorsichtigere Wahl; von dort lässt
sich später zu MIT wechseln, umgekehrt nicht für schon veröffentlichte Stände.

## 9. Claude for Foundation Models (Anthropic)

Fundstelle: `LICENSE`, `README.md` und `Package.swift` im Paket-Checkout
`SourcePackages/checkouts/ClaudeForFoundationModels`, Version 0.2.3 (Tag `0.2.3`, Commit
`0262e1a766c461a4268dcec656eca95dd74cebf8`, passt zu `exactVersion: 0.2.3` in `app/project.yml`). Dazu die Dateiliste
und die Lizenzangabe des Repos `anthropics/ClaudeForFoundationModels` über die GitHub-API. Gelesen am 2026-12-02.

### Was der Text sagt

- `LICENSE` ist die Apache License 2.0, bytegleich mit dem Text auf apache.org (SHA-256 `cfc7749b…3d30`); GitHub
  meldet `Apache-2.0`.
- Jede Quelldatei beginnt mit „Copyright 2026 Anthropic PBC“ und `SPDX-License-Identifier: Apache-2.0`; die README
  endet mit derselben Urheberzeile.
- Eine `NOTICE`-Datei gibt es weder im Checkout noch im Repo auf GitHub. Das Paket hat keine eigenen Abhängigkeiten.
- Apache 2.0, § 4 (a): **Text** „You must give any other recipients of the Work or Derivative Works a copy of this
  License“. § 4 (d) verlangt das Weitergeben einer `NOTICE`-Datei nur, wenn es eine gibt; § 6 gibt keine Rechte an
  Namen und Marken außer zur Angabe der Herkunft.
- Die Kennung für App Attest (`clid_…`) nennt die README „public configuration that is safe to include in the app
  binary“; sie kommt aus der Claude Console (App-Integrationen), gebunden an Team-ID und Bundle-ID.

### Lesart

- **In der App** (Binärform): Urheberzeile und Lizenztext mitgeben. Steht seit 2.12. unter Ich › Über Scotty ›
  Eingebundene Software, Volltext `app/Scotty/Ressourcen/Lizenzen/Lizenz-ClaudeForFoundationModels.txt`.
- **Im Repo:** nichts, solange das Paket nur per Adresse eingebunden und nicht kopiert wird (wie beim Polar-SDK).
- „Claude“ und „Anthropic“ nur als Herkunft nennen („prüft Claude von Anthropic“), keine Partnerschaft andeuten.
- Nebenbei, für den Datenschutz: Das Paket schickt bei jeder Anfrage einen User-Agent mit Bundle-ID und Version der
  App, Swift- und Betriebssystem-Version an Anthropic (`Sources/ClaudeAPI/Telemetry.swift`), keine Kennung des Nutzers.

## Offene Punkte für den Anbieter

1. **WLA25-Formel:** erledigt, die Rechnung ist entfernt (Abschnitt 7).
2. **Repo-Lizenz:** entschieden, MIT (2.12., Abschnitt 8).
3. **Kaufland-Einträge** (2 × fddb, 2 × Schätzung): durch BLS-Werte ersetzen oder entfernen.
4. **20 Schätzungen in `Naehrwerte.json`:** durch BLS-Werte ersetzen, wo es ein Gegenstück gibt?
5. **5 OFF-Werte im Grundstock:** behalten mit ODbL-Hinweis oder durch Herstellerangaben ersetzen.
6. **Nennung von „Polar“** in Store-Text und App: Reicht „funktioniert mit dem Polar Loop; keine Partnerschaft“, oder bei Polar schriftlich nachfragen (§ 4.4 verlangt „specific written consent“ für Marketing)?
7. **User-Agent für Open Food Facts:** Kontaktadresse ergänzen (`Scotty/1.0 (support@…)`), sobald die Support-Adresse steht; optional das „API usage form“ ausfüllen.
8. **Hinweis „gekürzt“** in `BLS.json` (Feld `quelle`) und auf der Quellenseite ergänzen.
9. **Seite „Über Scotty › Quellen und Lizenzen“** gibt es in der App noch nicht; Wortlaut unten. Dazu die Volltexte der Polar-Lizenz, MIT (Zip) und zlib (minizip) einbinden.
10. **Übertragung an eine Firma** bräuchte die Zustimmung von Polar (§ 12.5).
11. **Skript der Übungsfilme** (`uebungsfilm.py`) liegt nur in einem Sitzungsordner; für weitere Filme und als Herkunftsbeleg ins Repo holen?

## Wortlaut für „Über Scotty › Quellen und Lizenzen“

> **Quellen und Lizenzen**
>
> **Nährwerte**
>
> Produkte per Strichcode und Suche: Open Food Facts (openfoodfacts.org). Enthält Informationen aus Open Food Facts,
> die unter der Open Database License (ODbL) bereitstehen: opendatacommons.org/licenses/odbl/1-0/. Einzelne Inhalte
> stehen unter der Database Contents License (DbCL): opendatacommons.org/licenses/dbcl/1-0/. Scotty schickt dafür nur
> den Strichcode oder den gesuchten Produktnamen.
>
> Lebensmittel und Gerichte: Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS), Version 4.0 — Deutsche
> Nährstoffdatenbank. Karlsruhe. DOI: 10.25826/Data20251217-134202-0. Lizenz CC BY 4.0
> (creativecommons.org/licenses/by/4.0/). Scotty nutzt eine gekürzte Fassung: Name, Energie, Eiweiß, Fett und
> Kohlenhydrate je 100 g.
>
> Grundnahrungsmittel: U.S. Department of Agriculture, Agricultural Research Service. FoodData Central, SR Legacy
> (April 2018). fdc.nal.usda.gov. Gemeinfrei (CC0 1.0). Einige Gerichte sind aus diesen Zutaten berechnet.
>
> Markenprodukte und Restaurants: Angaben der Hersteller, Stand November 2026. Alle Nährwerte sind Richtwerte und
> ersetzen keine medizinische oder ernährungsfachliche Beratung.
>
> **Geräte**
>
> Polar BLE SDK, Copyright © Polar Electro Oy. Genutzt unter dem Polar Software Development Kit Limited License
> Agreement (Volltext unten). Polar und Polar Loop sind Marken der Polar Electro Oy. Scotty ist kein Produkt von Polar
> und steht in keiner Verbindung zu Polar.
>
> Renpho und MorphoScan sind Marken ihrer Inhaber. Scotty ist kein Produkt von Renpho und steht in keiner Verbindung zu Renpho.
>
> **Software von Dritten**
>
> Zip, Copyright (c) 2015 Roy Marmelstein, MIT-Lizenz (Volltext unten).
> MiniZip, Copyright (C) 1998–2010 Gilles Vollant, Even Rouault, Mathias Svensson, zlib-Lizenz (Volltext unten).
> SwiftProtobuf, Copyright (c) 2014–2016 Apple Inc. and the project authors, Apache-Lizenz 2.0 mit Runtime Library Exception.
> Claude for Foundation Models, Copyright 2026 Anthropic PBC, Apache-Lizenz 2.0 (Volltext unten).
>
> **Bilder**
>
> App-Symbol und Übungsfilme sind eigens für Scotty gezeichnet.
>
> [Volltexte: Polar-SDK-Lizenz · MIT (Zip) · zlib (MiniZip) · Apache 2.0 (SwiftProtobuf, Claude for Foundation Models)]

Hinweis zum Wortlaut: Der Satz zur Waage setzt voraus, dass Abschnitt 7 geklärt ist; je nach Entscheidung kommt dort
Die Urheberzeile von SwiftProtobuf steht so in den Quelldateien des Pakets
(z. B. `Sources/SwiftProtobuf/Message.swift`); eine `NOTICE`-Datei hat das Paket nicht.

## Nicht am Original geprüft

- Der Volltext der zlib-Lizenz (Zip liefert die im Kopf von minizip genannte `LICENSE`-Datei nicht mit).
- Nutzungsbedingungen von fddb.info, mcdonalds.com und der übrigen Herstellerseiten; die Herstellerwerte selbst wurden heute nicht erneut abgerufen.
- Grenzen und Bedingungen von `search.openfoodfacts.org` (Search-a-licious) über die API-Einführung hinaus; die OFF-Wiki-Seiten zur ODbL und zu den Nennungsrichtlinien.
- Apples Bedingungen für SF Symbols (die App nutzt Systemsymbole; nach allgemeinem Verständnis nicht im App-Symbol erlaubt, hier nicht nachgelesen).
- `zentrale/claude/` (Claude-Paket mit Beispieldaten) wurde für diese Datei nicht auf Fremdmaterial durchgesehen.
