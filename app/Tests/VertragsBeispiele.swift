// Die beiden JSON-Beispiele unten sind wörtlich aus docs/VERTRAG.md kopiert (erzeugt per Skript).
enum VertragsBeispiele {
    static let eintrag = #"""
{
  "vertrag": 1,
  "id": "3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11",
  "revision": 2,
  "aufgenommen": "2026-11-18T06:41:12+01:00",
  "geaendert": "2026-11-18T06:52:40+01:00",
  "foto": "3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11.jpg",
  "art_vermutung": "training",
  "art_quelle": "geraet",
  "notiz": "ging leicht",
  "im_studio": true,
  "training": {
    "uebung": "Bankdrücken",
    "uebung_quelle": "aehnlichkeit",
    "saetze": [
      {"gewicht_kg": 50.0, "wiederholungen": 8},
      {"gewicht_kg": 50.0, "wiederholungen": 8}
    ]
  },
  "geloescht": false
}
"""#

    static let stand = #"""
{
  "vertrag": 1,
  "erzeugt": "2026-11-18T20:35:02+01:00",
  "ziele": {"kcal": 2300, "eiweiss_g": 125, "trinken_ml": 2500, "koffein_mg_max": 400},
  "heute": {
    "datum": "2026-11-18",
    "kcal": 1470, "eiweiss_g": 127, "kohlenhydrate_g": 100, "fett_g": 62,
    "trinken_ml": 800, "koffein_mg": 160, "letztes_koffein": "2026-11-18T14:10:00+01:00",
    "supplements": [{"name": "Kreatin", "genommen": false}],
    "scotty_notiz": "Eiweiß passt, es fehlen noch rund 800 kcal.",
    "mahlzeiten": [
      {"zeit": "2026-11-18T12:20:00+01:00", "titel": "Schweinefilet, Spätzle, Pilzrahmsoße",
       "kcal": 1040, "eiweiss_g": 67, "eintrag_id": null}
    ],
    "getraenke": [
      {"zeit": "2026-11-18T09:00:00+01:00", "titel": "Monster Rehab", "menge_ml": 500, "kcal": 50,
       "koffein_mg": 160, "eintrag_id": null}
    ]
  },
  "tage": [
    {"datum": "2026-11-18", "kcal": 1470, "eiweiss_g": 127, "trinken_ml": 800, "koffein_mg": 160,
     "trainiert": true}
  ],
  "gewicht": [
    {"datum": "2026-11-18", "kg": 77.0, "koerperfett_prozent": null}
  ],
  "training": {
    "plan_heute": {
      "titel": "Brust", "hinweis": "Bankdrücken: versuch 52,5 kg.",
      "uebungen": [{"uebung": "Bankdrücken", "saetze": 5, "wiederholungen": 8, "gewicht_kg": 52.5}]
    },
    "uebungen": [
      {"uebung": "Bankdrücken", "muskelgruppe": "Brust",
       "letzte": {"datum": "2026-11-16", "saetze": [{"gewicht_kg": 50.0, "wiederholungen": 8}]},
       "verlauf": [{"datum": "2026-11-16", "bestes_gewicht_kg": 50.0, "beste_wiederholungen": 8,
                    "volumen_kg": 2000.0}]}
    ],
    "einheiten": [
      {"datum": "2026-11-16", "titel": "Brust",
       "uebungen": [{"uebung": "Bankdrücken", "saetze": [{"gewicht_kg": 50.0, "wiederholungen": 8}]}]}
    ]
  },
  "verarbeitet": [
    {"id": "3f0c1c2e-6a53-4a0e-9d0b-0f6f0a4f2b11", "revision": 2, "art": "training",
     "ergebnis": "Bankdrücken · 5 × 8 mit 50 kg"}
  ]
}
"""#

    /// Vertrag 1.1, `Gesundheit/gesundheit.json` – wörtlich aus docs/VERTRAG.md („Ergänzung 1.1“).
    static let gesundheit = #"""
{
  "vertrag": 1,
  "erzeugt": "2026-11-18T22:40:00+01:00",
  "tage": [
    {"datum": "2026-11-18", "schritte": 8421, "aktive_kcal": 512, "strecke_km": 6.1,
     "schlaf_min": 412, "schlaf_von": "2026-11-17T23:40:00+01:00", "schlaf_bis": "2026-11-18T06:05:00+01:00",
     "ruhepuls": 54, "hrv_ms": 62.0, "gewicht_kg": null, "koerperfett_prozent": null}
  ]
}
"""#
}
