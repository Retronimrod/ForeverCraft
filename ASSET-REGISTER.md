# ForeverCraft – Asset-Register (Stand 0.1.206)

Verbindliche Zuordnung aller 32 Pflichtgrafiken zu Containern und Darstellungsprofilen. Quelle der Maße: `ForeverCraft_UI_Analyse/assets_required.json` (Containermaße dort mit Basis D/P, Clientmessung offen). Code: `ui.ART_FILES`, `ui.BACKGROUNDS`, `ui.PROFESSION_ART`, `ui.PROFESSION_PLACEMENT`, `ui.SURFACE_PROFILES` in `UIKit.lua`.

## Integration einer neuen Grafik (vier Schritte, keine Layoutarbeit)
1. Datei (TGA, unkomprimiert, 24 oder 32 Bit, Zweierpotenz) nach `ForeverCraft/Art/` legen.
2. In `ui.ART_FILES` den Eintrag setzen: `FC_BG_<Name> = { scene = true, tex = { w, h }, focus = { fx, fy }, maxCrop = x, alpha = 0.9 }` (bei einem neuen Modulbild zusätzlich `ui.BACKGROUNDS.<key>.art = "FC_BG_<Name>"`; der alte Inselentwurf entfällt damit automatisch).
3. Profil zuweisen: `ui.BACKGROUNDS.<key>.profile` bzw. `ui.PROFESSION_PLACEMENT.<variant>.profile` (`decor`, `content`, `dense`).
4. `python tools/check_art.py <assets.json> ForeverCraft/Art` (Hash, Größe, Format) und `lua tools/test_shopping_ui.lua`; danach im Client prüfen.
Keine berufs- oder fensterspezifischen Renderfunktionen.

## Darstellungsparameter (alle Szenen)
- Ebenen im Container: dunkle Basis `#181411` (BACKGROUND, Sublevel s-1) → Szene (s) → Abdunklung nach Profil (s+1, vertikaler Verlauf oben dichter) → native Rahmentextur `common-insideframe` (BORDER, nur eigene Container) → Inhalte. Szene liegt mit Rahmenabstand `inset` im Container, nie darüber hinaus.
- Cover-Crop mit echtem Seitenverhältnis, Fokus `focus` (0 links/oben … 1 rechts/unten), Beschnitt höchstens `maxCrop`; darüber wird die Fläche am Fokus verkleinert (kein Strecken), die Basis bleibt sichtbar. Keine Vergrößerung der Datei; Texturinterpolation bei hohen Auflösungen ist unvermeidlich und wird nicht verschleiert.
- Szenenprofile (`ui.SCENE_PROFILES`): `tileWide` (Hauptberufe, 4:1, Fokus rechts, Beschnitt ≤ 25 %, Inset 6, Abdunklung decor), `tileTall` (Nebenberufe, 1:1, Fokus unten, ≤ 40 %, Inset 6, decor), `recipeDetail` (Berufsdetail, 1:1, ≤ 40 %, Inset 4, content), `page` (große Modulfenster, 2:1, ≤ 40 %, Inset 3, content), `info` (Tabellen/dichte Inhalte, 2:1, Inset 3, dense), `decor` (freie Flächen, decor), `craftLog` (Statistikspalte, 1:2, ≤ 20 %, Inset 6, Abdunklung log).
- Abdunklung (`ui.SURFACE_PROFILES`, oben/unten): decor 38/26 %, content 68/50 %, dense 85/76 %, log 62/18 % – Startwerte für die Clientabnahme; die Bilddateien werden nie abgedunkelt.
- Ein fehlendes oder nicht eingetragenes Asset ergibt `ui.motifSpec == nil`: keine Textur, kein Fehler, kein doppeltes Hintergrundbild; für noch nicht gelieferte Szenen gilt der ältere Inselentwurf (`ART_FILES` ohne `scene`).
- Neu berechnet wird nur bei `OnSizeChanged` bzw. beim Ansichtswechsel (`Layout`), nie pro Frame oder pro Datenaktualisierung; die Textur wird pro Container einmal erzeugt und wiederverwendet.

## Katalog
| Asset-ID | Datei | Container | Registry | Profil | Fokus | maxCrop | Inset | Textur (min/empf.) | Status |
|---|---|---|---|---|---|---|---|---|---|
| A-PROF-ALCHEMY-WIDE | FC_BG_Prof_Alchemy_Wide.tga | C-OVERVIEW-PRIMARY (Blizzard PrimaryProfession1/2) | ui.motifSpec(<id>, "wide") | tileWide | 1, 0.5 | 0.25 | 6 | 1024x256 (min) / 2048x512 | geliefert (Client offen) |
| A-PROF-ALCHEMY-SQUARE | FC_BG_Prof_Alchemy.tga | C-RECIPE-DETAIL; C-OVERVIEW-SECONDARY (nur Kochkunst/Angeln/Erste Hilfe); C-GUIDE-PANEL rechte Box | ui.motifSpec(<id>, "detail"/"card") | recipeDetail (Detail) / tileTall (Kachel) | 0.5, 1 | 0.40 | 4 / 6 | 512x512 (min) / 1024x1024 | geliefert (Client offen) |
| A-PROF-BLACKSMITHING-WIDE | FC_BG_Prof_Blacksmithing_Wide.tga | C-OVERVIEW-PRIMARY (Blizzard PrimaryProfession1/2) | ui.motifSpec(<id>, "wide") | tileWide | 1, 0.5 | 0.25 | 6 | 1024x256 (min) / 2048x512 | geliefert (Client offen) |
| A-PROF-BLACKSMITHING-SQUARE | FC_BG_Prof_Blacksmithing.tga | C-RECIPE-DETAIL; C-OVERVIEW-SECONDARY (nur Kochkunst/Angeln/Erste Hilfe); C-GUIDE-PANEL rechte Box | ui.motifSpec(<id>, "detail"/"card") | recipeDetail (Detail) / tileTall (Kachel) | 0.5, 1 | 0.40 | 4 / 6 | 512x512 (min) / 1024x1024 | geliefert (Client offen) |
| A-PROF-ENCHANTING-WIDE | FC_BG_Prof_Enchanting_Wide.tga | C-OVERVIEW-PRIMARY (Blizzard PrimaryProfession1/2) | ui.motifSpec(<id>, "wide") | tileWide | 1, 0.5 | 0.25 | 6 | 1024x256 (min) / 2048x512 | geliefert (Client offen) |
| A-PROF-ENCHANTING-SQUARE | FC_BG_Prof_Enchanting.tga | C-RECIPE-DETAIL; C-OVERVIEW-SECONDARY (nur Kochkunst/Angeln/Erste Hilfe); C-GUIDE-PANEL rechte Box | ui.motifSpec(<id>, "detail"/"card") | recipeDetail (Detail) / tileTall (Kachel) | 0.5, 1 | 0.40 | 4 / 6 | 512x512 (min) / 1024x1024 | geliefert (Client offen) |
| A-PROF-ENGINEERING-WIDE | FC_BG_Prof_Engineering_Wide.tga | C-OVERVIEW-PRIMARY (Blizzard PrimaryProfession1/2) | ui.motifSpec(<id>, "wide") | tileWide | 1, 0.5 | 0.25 | 6 | 1024x256 (min) / 2048x512 | geliefert (Client offen) |
| A-PROF-ENGINEERING-SQUARE | FC_BG_Prof_Engineering.tga | C-RECIPE-DETAIL; C-OVERVIEW-SECONDARY (nur Kochkunst/Angeln/Erste Hilfe); C-GUIDE-PANEL rechte Box | ui.motifSpec(<id>, "detail"/"card") | recipeDetail (Detail) / tileTall (Kachel) | 0.5, 1 | 0.40 | 4 / 6 | 512x512 (min) / 1024x1024 | geliefert (Client offen) |
| A-PROF-HERBALISM-WIDE | FC_BG_Prof_Herbalism_Wide.tga | C-OVERVIEW-PRIMARY (Blizzard PrimaryProfession1/2) | ui.motifSpec(<id>, "wide") | tileWide | 1, 0.5 | 0.25 | 6 | 1024x256 (min) / 2048x512 | geliefert (Client offen) |
| A-PROF-HERBALISM-SQUARE | FC_BG_Prof_Herbalism.tga | C-RECIPE-DETAIL; C-OVERVIEW-SECONDARY (nur Kochkunst/Angeln/Erste Hilfe); C-GUIDE-PANEL rechte Box | ui.motifSpec(<id>, "detail"/"card") | recipeDetail (Detail) / tileTall (Kachel) | 0.5, 1 | 0.40 | 4 / 6 | 512x512 (min) / 1024x1024 | geliefert (Client offen) |
| A-PROF-LEATHERWORKING-WIDE | FC_BG_Prof_Leatherworking_Wide.tga | C-OVERVIEW-PRIMARY (Blizzard PrimaryProfession1/2) | ui.motifSpec(<id>, "wide") | tileWide | 1, 0.5 | 0.25 | 6 | 1024x256 (min) / 2048x512 | geliefert (Client offen) |
| A-PROF-LEATHERWORKING-SQUARE | FC_BG_Prof_Leatherworking.tga | C-RECIPE-DETAIL; C-OVERVIEW-SECONDARY (nur Kochkunst/Angeln/Erste Hilfe); C-GUIDE-PANEL rechte Box | ui.motifSpec(<id>, "detail"/"card") | recipeDetail (Detail) / tileTall (Kachel) | 0.5, 1 | 0.40 | 4 / 6 | 512x512 (min) / 1024x1024 | geliefert (Client offen) |
| A-PROF-MINING-WIDE | FC_BG_Prof_Mining_Wide.tga | C-OVERVIEW-PRIMARY (Blizzard PrimaryProfession1/2) | ui.motifSpec(<id>, "wide") | tileWide | 1, 0.5 | 0.25 | 6 | 1024x256 (min) / 2048x512 | geliefert (Client offen) |
| A-PROF-MINING-SQUARE | FC_BG_Prof_Mining.tga | C-RECIPE-DETAIL; C-OVERVIEW-SECONDARY (nur Kochkunst/Angeln/Erste Hilfe); C-GUIDE-PANEL rechte Box | ui.motifSpec(<id>, "detail"/"card") | recipeDetail (Detail) / tileTall (Kachel) | 0.5, 1 | 0.40 | 4 / 6 | 512x512 (min) / 1024x1024 | geliefert (Client offen) |
| A-PROF-SKINNING-WIDE | FC_BG_Prof_Skinning_Wide.tga | C-OVERVIEW-PRIMARY (Blizzard PrimaryProfession1/2) | ui.motifSpec(<id>, "wide") | tileWide | 1, 0.5 | 0.25 | 6 | 1024x256 (min) / 2048x512 | geliefert (Client offen) |
| A-PROF-SKINNING-SQUARE | FC_BG_Prof_Skinning.tga | C-RECIPE-DETAIL; C-OVERVIEW-SECONDARY (nur Kochkunst/Angeln/Erste Hilfe); C-GUIDE-PANEL rechte Box | ui.motifSpec(<id>, "detail"/"card") | recipeDetail (Detail) / tileTall (Kachel) | 0.5, 1 | 0.40 | 4 / 6 | 512x512 (min) / 1024x1024 | geliefert (Client offen) |
| A-PROF-TAILORING-WIDE | FC_BG_Prof_Tailoring_Wide.tga | C-OVERVIEW-PRIMARY (Blizzard PrimaryProfession1/2) | ui.motifSpec(<id>, "wide") | tileWide | 1, 0.5 | 0.25 | 6 | 1024x256 (min) / 2048x512 | geliefert (Client offen) |
| A-PROF-TAILORING-SQUARE | FC_BG_Prof_Tailoring.tga | C-RECIPE-DETAIL; C-OVERVIEW-SECONDARY (nur Kochkunst/Angeln/Erste Hilfe); C-GUIDE-PANEL rechte Box | ui.motifSpec(<id>, "detail"/"card") | recipeDetail (Detail) / tileTall (Kachel) | 0.5, 1 | 0.40 | 4 / 6 | 512x512 (min) / 1024x1024 | geliefert (Client offen) |
| A-PROF-COOKING-SQUARE | FC_BG_Prof_Cooking.tga | C-RECIPE-DETAIL; C-OVERVIEW-SECONDARY (nur Kochkunst/Angeln/Erste Hilfe); C-GUIDE-PANEL rechte Box | ui.motifSpec(<id>, "detail"/"card") | recipeDetail (Detail) / tileTall (Kachel) | 0.5, 1 | 0.40 | 4 / 6 | 512x512 (min) / 1024x1024 | geliefert (Client offen) |
| A-PROF-FISHING-SQUARE | FC_BG_Prof_Fishing.tga | C-RECIPE-DETAIL; C-OVERVIEW-SECONDARY (nur Kochkunst/Angeln/Erste Hilfe); C-GUIDE-PANEL rechte Box | ui.motifSpec(<id>, "detail"/"card") | recipeDetail (Detail) / tileTall (Kachel) | 0.5, 1 | 0.40 | 4 / 6 | 512x512 (min) / 1024x1024 | geliefert (Client offen) |
| A-PROF-FIRSTAID-SQUARE | FC_BG_Prof_FirstAid.tga | C-RECIPE-DETAIL; C-OVERVIEW-SECONDARY (nur Kochkunst/Angeln/Erste Hilfe); C-GUIDE-PANEL rechte Box | ui.motifSpec(<id>, "detail"/"card") | recipeDetail (Detail) / tileTall (Kachel) | 0.5, 1 | 0.40 | 4 / 6 | 512x512 (min) / 1024x1024 | geliefert (Client offen) |
| M-BANK | FC_BG_Bank.tga | C-BANK-MAIN (+ C-LEDGER-PAGE) | ui.BACKGROUNDS.bank | info | 0.5, 1 | 0.40 | 3 | 1024x512 (min) / 2048x1024 | geliefert (Client offen) |
| M-FINANCE | FC_BG_Finance.tga | C-FIN-MAIN | ui.BACKGROUNDS.finance | info | 0.5, 1 | 0.40 | 3 | 1024x512 / 2048x1024 | geliefert (Client offen) |
| M-SHOPPING | FC_BG_Shopping.tga | C-SHOP-WINDOW | ui.BACKGROUNDS.shopping | info | 0.5, 1 | 0.40 | 3 | 1024x512 / 2048x1024 | geliefert (Client offen) |
| M-GUIDES | FC_BG_Guides.tga | C-GUIDE-HOME / C-GUIDE-PANEL | ui.BACKGROUNDS.professionGuides | page | 0.5, 1 | 0.40 | 3 | 1024x512 / 2048x1024 | geliefert (Client offen) |
| M-ROUTE | FC_BG_Route.tga | C-GUIDE-ROUTE | ui.BACKGROUNDS.levelRoute | info | 0.5, 1 | 0.40 | 3 | 1024x512 / 2048x1024 | geliefert (Client offen) |
| M-DISENCHANT | FC_BG_Disenchant.tga | C-DE-PANEL | ui.BACKGROUNDS.disenchant | info | 0.5, 1 | 0.40 | 3 | 1024x512 / 2048x1024 | geliefert (Client offen) |
| M-OFFERS | FC_BG_Offers.tga | C-OFFER-WINDOW | ui.BACKGROUNDS.offers | page | 0.5, 1 | 0.40 | 3 | 1024x512 / 2048x1024 | geliefert (Client offen) |
| M-SETTINGS | FC_BG_Settings.tga | C-SETTINGS | ui.BACKGROUNDS.settings | page | 0.5, 1 | 0.40 | 3 | 1024x512 / 2048x1024 | geliefert (Client offen) |
| M-SIDEPANEL | FC_BG_SidePanel.tga | C-SIDE-PANEL | ui.BACKGROUNDS.shopping (SideShopping) | info | 0.5, 1 | 0.40 | 3 | 512x512 / 1024x1024 | geliefert (Client offen) |
| M-FISHING | FC_BG_Fishing.tga | C-FISHING | ui.BACKGROUNDS.fishing | page | 0.5, 1 | 0.40 | 3 | 512x512 / 1024x1024 | geliefert (Client offen) |
| M-CRAFTLOG | FC_BG_CraftLog.tga | C-CRAFTLOG | ui.BACKGROUNDS.craftLog | craftLog | 0.5, 1 | 0.20 | 6 | 512x1024 / 1024x2048 | geliefert (Client offen) |

## Änderungen gegenüber der UI-Analyse
- Keine Änderung an Bildabmessungen oder Seitenverhältnissen nötig. Bestätigt: breite Hauptberufskachel 2048×512 (4:1, links dunkle Erweiterung ist Teil der Datei), quadratisch 1024², Handwerkslog 512×1024 (1:2).
- Zusatz: Die breite Datei wird mit Rahmenabstand 6 (Blizzard-Kartenrahmen bleibt sichtbar), das Rezeptdetail mit 4 dargestellt. Fehlt eine 2:1-Szene, wird sie bei Containern mit Seitenverhältnis < 1,3 (Einstellungen) bis `maxCrop` 0,4 seitlich beschnitten.
- Nebenberufskacheln (Kochkunst, Angeln, Erste Hilfe) nutzen die quadratische Szene als Kachel (Profil `decor`); eine breite Variante ist dafür nicht nötig.

## Berufsstandard – Zuordnung der 21 Berufstexturen (Stand 0.1.205)
Technische Zuordnung nur über die Skilllinien-ID (`ui.PROFESSION_ART`), nie über Namen. Hauptberufskachel = `*_Wide` (2048×512, Profil `tileWide`); Rezeptdetail, Nebenberufskachel und Guide-Seite = quadratische Szene (1024×1024, Profile `recipeDetail` / `tileTall`). Bis zur Lieferung gilt der Inselmotiv-Fallback (`ART_FILES` ohne `scene`), kein Platzhalter.

| Skilllinie | Beruf | Datei | Größe | Einsatz | Profil | Status |
|---|---|---|---|---|---|---|
| 171 | Alchimie | `FC_BG_Prof_Alchemy_Wide.tga` | 2048×512 | Hauptberufskachel | tileWide | geliefert (Client offen) |
| 171 | Alchimie | `FC_BG_Prof_Alchemy.tga` | 1024×1024 | Rezeptdetail, Guide-Seite | recipeDetail | geliefert (Client offen) |
| 197 | Schneiderei | `FC_BG_Prof_Tailoring_Wide.tga` | 2048×512 | Hauptberufskachel | tileWide | geliefert (0.1.206, Client offen) |
| 197 | Schneiderei | `FC_BG_Prof_Tailoring.tga` | 1024×1024 | Rezeptdetail, Guide-Seite | recipeDetail | geliefert (0.1.206, Client offen) |
| 333 | Verzauberkunst | `FC_BG_Prof_Enchanting_Wide.tga` | 2048×512 | Hauptberufskachel | tileWide | geliefert (0.1.206, Client offen) |
| 333 | Verzauberkunst | `FC_BG_Prof_Enchanting.tga` | 1024×1024 | Rezeptdetail, Guide-Seite | recipeDetail | geliefert (0.1.206, Client offen) |
| 164 | Schmiedekunst | `FC_BG_Prof_Blacksmithing_Wide.tga` | 2048×512 | Hauptberufskachel | tileWide | geliefert (0.1.206, Client offen) |
| 164 | Schmiedekunst | `FC_BG_Prof_Blacksmithing.tga` | 1024×1024 | Rezeptdetail, Guide-Seite | recipeDetail | geliefert (0.1.206, Client offen) |
| 202 | Ingenieurskunst | `FC_BG_Prof_Engineering_Wide.tga` | 2048×512 | Hauptberufskachel | tileWide | geliefert (0.1.206, Client offen) |
| 202 | Ingenieurskunst | `FC_BG_Prof_Engineering.tga` | 1024×1024 | Rezeptdetail, Guide-Seite | recipeDetail | geliefert (0.1.206, Client offen) |
| 165 | Lederverarbeitung | `FC_BG_Prof_Leatherworking_Wide.tga` | 2048×512 | Hauptberufskachel | tileWide | geliefert (0.1.206, Client offen) |
| 165 | Lederverarbeitung | `FC_BG_Prof_Leatherworking.tga` | 1024×1024 | Rezeptdetail, Guide-Seite | recipeDetail | geliefert (0.1.206, Client offen) |
| 182 | Kräuterkunde | `FC_BG_Prof_Herbalism_Wide.tga` | 2048×512 | Hauptberufskachel | tileWide | geliefert (0.1.206, Client offen) |
| 182 | Kräuterkunde | `FC_BG_Prof_Herbalism.tga` | 1024×1024 | Rezeptdetail, Guide-Seite | recipeDetail | geliefert (0.1.206, Client offen) |
| 186 | Bergbau | `FC_BG_Prof_Mining_Wide.tga` | 2048×512 | Hauptberufskachel | tileWide | geliefert (0.1.206, Client offen) |
| 186 | Bergbau | `FC_BG_Prof_Mining.tga` | 1024×1024 | Rezeptdetail, Guide-Seite | recipeDetail | geliefert (0.1.206, Client offen) |
| 393 | Kürschnerei | `FC_BG_Prof_Skinning_Wide.tga` | 2048×512 | Hauptberufskachel | tileWide | geliefert (0.1.206, Client offen) |
| 393 | Kürschnerei | `FC_BG_Prof_Skinning.tga` | 1024×1024 | Rezeptdetail, Guide-Seite | recipeDetail | geliefert (0.1.206, Client offen) |
| 185 | Kochkunst | `FC_BG_Prof_Cooking.tga` | 1024×1024 | Rezeptdetail, Guide-Seite, Nebenberufskachel | recipeDetail / tileTall | geliefert (0.1.206, Client offen) |
| 356 | Angeln | `FC_BG_Prof_Fishing.tga` | 1024×1024 | Rezeptdetail, Guide-Seite, Nebenberufskachel | recipeDetail / tileTall | geliefert (0.1.206, Client offen) |
| 129 | Erste Hilfe | `FC_BG_Prof_FirstAid.tga` | 1024×1024 | Rezeptdetail, Guide-Seite, Nebenberufskachel | recipeDetail / tileTall | geliefert (0.1.206, Client offen) |

21 Texturen: alle 21 geliefert (Paket „Hintergrundgrafiken_0.1.205“, SHA-256 gegen `assets.json` geprüft). Integration je Datei: Datei nach `Art/`, `ui.ART_FILES`-Eintrag `{ scene = true, tex = { w, h }, alpha = 0.9 }` (ersetzt den Inseleintrag desselben Namens), `python tools/check_art.py` und Test `asset readiness` / Inventurtest. Kein weiterer Code.

## Stand 0.1.206 – eingebaute Szenen (33)
12 Modul-Szenen (`ui.BACKGROUNDS`): Guides `FC_BG_Guides` (page), Route `FC_BG_Route` (info), Shopping `FC_BG_Shopping` (info), SidePanel `FC_BG_SidePanel` (panelInfo, Händler), Auction `FC_BG_Auction` (panelInfo, Auktionshaus-Modus des Panels), Bank (info), Finance (info), Disenchant (info), Offers (page), Settings (page), Fishing `FC_BG_Fishing` (panelContent, Angelprotokoll), CraftLog (craftLog). Nicht eingebaut: `FC_BG_Collection` und `FC_BG_Intro` (optional; Sammlung und Einführung haben keinen Hintergrund-Container). Die alten Inselmotive (`FC_BG_ProfessionGuides/LevelRoute/ShoppingList/CraftOffers/AuctionHouse` und die kleinen Berufsbilder) sind aus `Art/` entfernt. Neue Profile: `panelInfo`, `panelContent` (1:1). Module/Profile ohne eigenen Rahmen-Inset (Inset 0, der Container-Rahmen liegt darüber).
Paketgröße `Art/`: 107 MB (unkomprimierte TGAs); eine spätere BLP-Konvertierung ist ohne Codeänderung möglich (Pfad ohne Endung).
