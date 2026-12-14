# ForeverCraft – Oberflächen-Designsystem (ab 0.1.190)

Stand: 2026-12-07. Quelle der Wahrheit ist der Code (`ForeverCraft/UIKit.lua`, `ForeverCraft/SettingsForm.lua`); dieses
Dokument beschreibt, wie die Teile zusammenpassen und wie man sie benutzt. **Nichts davon ist ingame geprüft** – die
Tests laufen gegen einen Fake-Client (siehe „Prüfung“).

## 1. Zentrale Werte (`ui.theme`)

| Gruppe | Werte |
| --- | --- |
| `space` | xs 2, sm 4, md 8, lg 12, xl 16 |
| `layout` | Außenabstand 16, Innenabstand 12, Standardzeile 30, Abstand zwischen Bedienelementen 6, Abstand zwischen Gruppen 16, Beschriftungsanteil 46 %, Mindestbreite Beschriftung 150 |
| `icon` | small 14, medium 18, large 24, row 32, nav 36 |
| `row` | compact 24, normal 30, tall 44 |
| `button` | Höhe 26, Innenabstand 16, Icon-Abstand 6, Mindestbreite 80, nur Icon 26 |
| Farben | warme dunkle Flächen, Bronzekanten, Goldakzente; Zeilen-Hover bronze (nie blau) |

## 2. Schaltflächen (`ui.button`)

Aufbau: dunkles Leder (`UI-DialogBox-Background`, je Art getönt), perlenartiger Bronze-/Messingrahmen
(`UI-Tooltip-Border`), helles Band oben und dunkles unten (plastische Wirkung), goldener Hover-Schein, gedrückt =
Bänder getauscht und Inhalt 1 px nach unten/rechts.

| Art | Zweck | Rahmen / Schrift |
| --- | --- | --- |
| `primary` | die eine Hauptaktion eines Bereichs (Start, Fertig) | Messing, goldene Schrift |
| `secondary` | normale Aktionen | Bronze, cremefarbene Schrift |
| `critical` | zerstörende Aktionen (Leeren, Zurücksetzen, Beenden) | Rostrot, immer mit Icon (nie nur Farbe), Zusatzzeile „Nicht rückgängig zu machen“ in Formularen |

Zustände je Art: normal, hover, pressed, selected, disabled. `SetDisabledReason(text)` zeigt im Tooltip, warum eine Aktion
gerade nicht geht. Zu langer Text wird nie abgeschnitten: `Fit(min, max)` bricht um und vergrößert die Höhe.

## 3. Formulare (`ForeverCraft/SettingsForm.lua`)

Eine Seite ist ein *Flow*: untereinander Abschnitte und Zeilen; jede Höhe wird aus dem echten Text gemessen
(`GetStringHeight`), keine festen Kartenhöhen.

- `form.section` – goldene Überschrift, Bereichs-Kennzeichen („(Konto)“/„(Charakter)“), Bronzelinie.
- `form.checkRow` – Beschriftung links, Kontrollkästchen rechts; die ganze Zeile ist klickbar.
- `form.dropdownRow` – Dropdown des Clients (wie Finanz- und Angebotsfenster) für Auswahlwerte.
- `form.sliderRow` – Schieberegler mit Strichen für jede diskrete Stufe und Wertanzeige (z. B. Angeln: 5 Stufen = 0–100 %).
- `form.buttonRow` – Schaltflächen nur für echte Aktionen; passt nichts neben die Beschriftung, rutschen sie darunter; zu
  breite Schaltflächen brechen um.
- `form.readOnly` – nur lesbarer Wert (z. B. erkannte Klasse/Skillung).
- `row:SetTip(fn)` – ein Tooltip für Zeile und Bedienelement (Wirkung, Geltungsbereich, „standardmäßig aus“, „wirkt sofort“);
  `row:SetUnavailable(grund)` dimmt die Zeile und nennt den Grund im Tooltip.

Neue Einstellung anlegen: Option in `settingPages` (Core.lua) eintragen, Texte `label`, `tip_<key>` in
`SettingsLocales.lua`/`DesignLocales.lua` ergänzen; Dropdowns/Slider als Zeilen in der Gruppe ergänzen und im
Aktualisierer der Seite den Wert setzen (siehe `dropdown(...)` in `buildSettings`).

## 4. Einstellungsfenster

- Kategorien links mit eigenem Icon je Seite, Gruppenlinien, goldener Balken + Hintergrund für die gewählte Seite,
  bronzener Hover.
- Suchfeld mit Lupe und Leeren-Schaltfläche.
- Seite „Einführung & Hilfe“: Einführung (Text + Startschaltfläche darunter), Über ForeverCraft (Logo, Entwickler, Version,
  Beschreibung, Link-Schaltfläche CurseForge samt kopierbarer Adresse), Changelog.
- Changelog: Daten in `ForeverCraft/Changelog.lua` (neuester Eintrag = Version der `.toc`, vom Test geprüft); nur
  Deutsch und Englisch ausgeschrieben, andere Sprachen zeigen Englisch. Die Seite scrollt als Ganzes.

**0.1.196 (Szenen und native Buttons):**
- Buttons: `ui.button` basiert auf dem Client-Template `UIPanelButtonTemplate` (Rahmen, Hover, Pressed, Disabled, Highlight vom Spiel). Rollen nur über Schriftobjekte: primär weiß (`GameFontHighlight`), sekundär Gold (`GameFontNormal`), kritisch rot mit Icon. `ui.BUTTON_SKIN`, `ui.buildSkin` und `FC_Button_*` sind entfernt; die großen Angebotsbuttons (OfferUI.lua `actionButton`) nutzen dasselbe Template. Nicht umgestellt: eigene Reiter (`ui.tabs`), eigener Slider, Header-Zahnrad (kein belegtes natives Pendant).
- Szenen: `ui.ART_FILES[...] = { scene = true, tex, focus, maxCrop, alpha }` = vollflächiges Bild mit echtem Seitenverhältnis (`ui.sceneLayout`: Cover-Crop mit Fokus, Beschnitt höchstens `maxCrop`, darüber wird nicht gestreckt, sondern die Fläche am Fokus verkleinert; dunkle Basis #181411 darunter). `ui.motifSpec(id,"wide")` nimmt `FC_BG_Prof_<Name>_Wide`, `card/detail` die quadratische Szene. Ausgeliefert: `FC_BG_Prof_Alchemy` (1024², Rezeptdetail, Guide-Seite), `FC_BG_Prof_Alchemy_Wide` (2048×512, Hauptberufskachel), `FC_BG_CraftLog` (512×1024, 24 Bit, Handwerkslog-Spalte). Szenen haben Vorrang vor dem nativen Kartenmotiv. Die übrigen 29 Pflichtgrafiken fehlen noch; bis dahin gelten die kleinen Inselmotive des Painted Patch (Eintrag ohne `scene`). Austausch datengetrieben: Datei ablegen, Eintrag in `ui.ART_FILES` auf `scene = true` setzen.
- Die drei Dateien stammen unverändert aus `ForeverCraft_Hintergruende_Teilpaket/Art` (SHA-256, Größe und Bittiefe gegen `assets.json` geprüft; Lieferstatus „technisch geprüft, Client offen“). `tools/png2tga.py` bleibt als Hilfswerkzeug für künftige PNG-Lieferungen. Texturen > 1024 px sind im Client noch nicht bestätigt.

**0.1.197 – GUI-Fundament:**
- **Zentrale Werte** (`ui.theme`): Fensterrand 14, Panel-Innenabstand 12, Panelabstand 10, Controlabstand 6, Icon-Text-Abstand 8; Schaltflächenklassen normal 26 / kompakt 22 / groß 42, Quadrat-Icon-Button bis 28; Tabellenzeile 28, Formularzeile 32; Standard-Icon 24, Aktions-Icon 32. Lokale `SetHeight/SetSize` auf `ui.button` rasten auf die Klassen ein (≤ 24 kompakt, ≥ 36 groß, sonst normal); nur umbrochener Text darf den Button vergrößern.
- **Ebenen** einer Szene: Basis #181411 → Bild → Abdunklung (`ui.SURFACE_PROFILES`: decor 38/26 %, content 68/50 %, dense 85/76 %, oben/unten) → nativer Rahmen (`common-insideframe`, BORDER, nur eigene Container) → Inhalte. Blizzard-eigene Container (Karten, Rezeptdetail) behalten ihren Rahmen über einen Rahmenabstand (Karte 6, Detail 4).
- **Große Aktionen**: eine Komponente (`actionButton`, OfferUI.lua), Höhe `theme.button.large`, Icon 32, Titel `GameFontHighlight`, Untertitel `GameFontNormalSmall`, Block mittig; Angebots- und Scan-Buttons nutzen sie. Eine zurückhaltendere native Variante ist nicht belegt (nur `UIPanelButtonTemplate`, `SharedButtonSmallTemplate`, `UIPanelDynamicResizeButtonTemplate` sind in Forever-Addons nachgewiesen) und nicht erfunden.
- **Reiter**: native `PanelTopTabButtonTemplate` (ui.tabs und Einkaufsliste). **Header**: Zahnrad ist ein quadratischer Icon-Button in Höhe des Schließen-Knopfs.
- **Handwerkslog**: Flow-Layout (Überschrift/Zeitraum mittig, Statistiken linksbündig, gleiche Abschnittsabstände), feste Angebotsbuttons unten, eigener Rahmen.
- **Offen (Client)**: Berufskarten (Icon/Name/Rang/Balken/Verlernen) werden von Blizzard gebaut; ihre Kindframes sind nicht vermessen, deshalb wurde dort nichts verschoben (Messung per `/fcdiag mouse`). Rezeptliste-Rahmenangleichung, Mengensteuerung (NumericInputSpinner) und Filter-/Suchfeld-Feinabgleich ebenfalls erst nach Clientmessung.
- Asset-Register: `ASSET-REGISTER.md`.

**0.1.198 – Komponentensystem (verbindlich):**
- **Abstände** (`ui.theme`): Fensterrand 12, Boxabstand 8, Boxen-/Panel-Innenabstand 12, Abschnittsabstand 12, Textzeilenabstand 4, Icon–Text 8, Controlabstand 6, unterer Rand 12.
- **Schriftrollen** (`ui.FONTS`, `ui.applyFont`): windowTitle/moduleTitle `GameFontNormalLarge`, boxTitle `GameFontNormal`, sectionTitle `GameFontNormalSmall`, standardText `GameFontHighlightSmall`, secondaryText `GameFontHighlightSmall` (warm hell, nicht Disabled-Grau), numbers `GameFontHighlight`, buttonText `GameFontNormal`, actionTitle `GameFontHighlight`, actionSub `GameFontNormalSmall`. Eingesetzt: Handwerkslog, große Aktionsbuttons.
- **Schaltflächentypen:** normale Aktion = `UIPanelButtonTemplate` (rot, nativ); große Funktion = `ui.largeButton` (dunkles Panel nach ForeverGuild-Rezept: `UI-DialogBox-Background`-Tönung, `UI-Tooltip-Border`, Bronzerand, Hover `auctionhouse-nav-button-highlight`; Ausnahme-Dokumentation: kein anderes großes natives Buttontemplate ist im Forever-Client belegt, keine eigenen Grafiken); Reiter = `PanelTopTabButtonTemplate`; Dropdown = `WowStyle1DropdownTemplate`; Suche = `SearchBoxTemplate`; Mengenfeld = `NumericInputSpinnerTemplate` (Mengenzeile im Rezeptdetail: Controlhöhe 26, Spinner 22/40, Planen 26); kritische Aktion = rote Schrift + Icon.
- **Szenenprofile** (`ui.SCENE_PROFILES`): tileWide, tileTall, recipeDetail, page, info, decor, craftLog (Fokus, Beschnitt, Inset, Seitenverhältnis, Abdunklung); Abdunklung `ui.SURFACE_PROFILES` decor 38/26, content 68/50, dense 85/76, log 62/18 %.
- **Rahmenvarianten:** (a) Hauptfenster = PortraitFrameTemplate; (b) Inhaltsbereich/Box eigener Container = `common-insideframe` (BORDER, über Szene und Abdunklung); (c) Blizzard-Kachel/Detail = nativer Rahmen bleibt über Rahmenabstand 6/4 sichtbar; (d) Abschnitt = Trennlinie `ui.divider`. **Offen/bewusst nicht geändert:** die Blizzard-Karten (Haupt-/Nebenberufe) haben einen eigenen, unvermessenen Rahmen; die Angleichung von Handwerkslog und Karten sowie das Karten-Layout (Icon/Name/Rang/Balken/Verlernen) setzen Clientmessungen voraus (`/fcdiag mouse`). Die Kosteninformationen im Rezeptdetail („Zum herstellen“, „Gewinn“) stammen von Auctionator, nicht von ForeverCraft. Das rote X an der Filter-Schaltfläche entspricht Blizzards eigenem Filter-Zurücksetzen-Knopf der Rezeptliste (ForeverCraft erzeugt kein X dort; Herkunft per `/fcdiag mouse` zu bestätigen).

**0.1.199 – Rahmen unter Szenen:** Ursache des fehlenden Alchimie-Rahmens: der Blizzard-Kartenrahmen ist Teil des eigenen Kartenhintergrunds (BACKGROUND); die opake Szene (Sublevel 6) lag darüber und verdeckte ihn. Zentrale Lösung `ui.nativeFrame(dest, source, anchor)` (UIKit.lua): der äußere Ring (12 Einheiten, acht Teile: vier Ecken, vier Kanten) des Kartenbilds wird per `C_Texture.GetAtlasInfo` aus dessen Atlas geschnitten und in der BORDER-Ebene (Sublevel 7) über Szene und Abdunklung neu gezeichnet; Rahmenfarbe, -stärke und Ecken sind dadurch identisch zur Schneiderei-Kachel. Szene, Basis und Abdunklung liegen um den Ring (Inset ≥ 12) relativ zum Kartenbild. `paintCard` übergibt das Kartenbild (`frameSource`) für jeden Beruf; das Handwerkslog nutzt denselben Ring der Nebenberufskachel (`frameCopy`), Fallback `common-insideframe`, wenn das Bild kein beschreibbarer Atlas ist. Große Aktionsbuttons: Höhe 50, Icon 32, Innenabstand 12, Icon–Text 10, Titel–Untertitel 4, Buttonabstand 8, durchgehender Goldrahmen (`UI-DialogBox-Gold-Border`), Grund `#2b2016`.
Messung offen: ob der Ring bei allen Karten exakt den vollen Kartenrahmen trifft (Dicke 12 ist eine Annahme, Clientprüfung).

**0.1.200 – Clipping und Angebotsicons:** Ein Rahmen-Frame kann Texturen nicht per `SetClipsChildren` begrenzen; Texturen werden nur von einer `MaskTexture` (im Client belegt: Fishing.lua `edgeMask`) begrenzt. `ui.motif` erzeugt deshalb (bei `frameSource`/`frameCopy`) eine Maske aus dem Alpha-Umriss des Kachelbilds (`mask:SetAtlas`) und wendet sie auf Szene, Basis und Abdunklung an (`AddMaskTexture`, weitere Texturen des Containers über `texture.AddMasked`, z. B. die Grundfarbe des Handwerkslogs). Die Szene füllt damit die ganze Kachelform (Inset 0, unter dem Ring), nichts ragt über runde Ecken; der Ring (`ui.nativeFrame`) liegt oberhalb. Fehlt Atlas oder Masken-API, gilt der bisherige Fallback (Inset = Ringdicke). Beim Handwerkslog ist die Maske die gedehnte Kachelform (Ecken minimal elliptisch). Annahme (Clientprüfung): das Kachelbild hat innen volles Alpha und außen transparenten Rand. Icons: `ui.ICONS.offerConfigure` (Hammer und Feder) und `ui.ICONS.offerPublish` (zwei Goldmünzen), ausschließlich in den beiden Angebotsbuttons; 64×64, 32 Bit, unverändert aus dem Paket (SHA-256 geprüft).

## 00000. Nicht erlernte Nebenberufe (0.1.210)
Core.lua `paintCard(card, id, variant, muted)`: findet `cardSkillLine` (aus `GetProfessions`/`GetProfessionInfo`, dieselbe Quelle wie der Lehrerhinweis) keine Skilllinie, bleibt das Berufsbild (Slot-Zuordnung `SECONDARY_SLOTS` 185/356/129), `ui.motif` setzt `texture:SetDesaturated(true)` und legt die `dim`-Fläche in `ui.MUTED_VEIL` (#202020, 50 %, Startwert) über das Bild, unter Titel/Hinweis/Rahmen. Bei erlerntem Beruf: `SetMuted(false)`, `SetDesaturated(false)`, reguläre Abdunklung (tileTall 60 % schwarz). Ersetzt die deckende Fläche aus 0.1.209.

## 0000. Kontrast und Tabellenkopf (0.1.208)
Die Bildhelligkeit aus 0.1.207 ist durch eine flache schwarze Fläche (`dim`, `SetColorTexture(0,0,0,a)`, BACKGROUND Sublevel s+1, über Bild und Abdunklung, unter aller UI) ersetzt: `tileWide` 0,5, `tileTall` 0,6 (zusätzlich Profil `tileText`), `professionGuides` 0,5 (mit Abdunklungsprofil `decor` statt `content`, damit die Summe nicht zu dunkel wird); `recipeDetail` und übrige 0. Kein Alpha auf Fenster/Kachel. Einkaufsliste: `window.columns` ist eine Kopfleiste (Höhe 20, Grund 0,11/0,075/0,045 bei 0,96, 1-px-Unterkante bronze 0,62/0,43/0,2, Schrift 1/0,86/0,5); sichtbar, sobald der Reiter Materialien aktiv ist (auch bei leerer Liste); Spaltenanker unverändert (Gegenstand links, Zahlen rechtsbündig an den Wertspalten).

## 000. Helligkeit und Einkaufsliste (0.1.207, ersetzt durch 0.1.208)
Bildhelligkeit ist ein Faktor auf der Bildtextur (`SetVertexColor(b, b, b, alpha)`), kein Alpha auf Fenster/Kachel; Text, Balken, Icons und Buttons sind andere Regionen und bleiben unverändert. Parameter: Profil `tileWide` 0,75 (Hauptberufskacheln, −25 %), `tileTall` 0,6 (Nebenberufskacheln, −40 %), Eintrag `professionGuides` 0,7 (Guide-Übersicht, −30 %); `recipeDetail` und die übrigen Profile 1,0. Nebenberufskacheln: Abdunklungsprofil `tileText` (58/36 %, oben dichter, wo der Fließtext steht, z. B. Angeln) statt `decor`. Die Stärke ist Startwert für die Clientabnahme (Einstellung nur in `ui.SCENE_PROFILES` / `ui.BACKGROUNDS`). Einkaufsliste (PlanTabs.lua `tabs.Build`): vier Zeilen, jede an der darüber verankert: Reiter → Zusammenfassung (unter der Unterkante des ersten Reiters, Abstand 6) → Spaltenkopf (Abstand 6) → Scrollliste (Abstand 4); Leertext unter dem Spaltenkopf. Ursache der Überlagerung: feste Offsets (-5 Reiter, -33 Zusammenfassung) bei einem höheren nativen Reiter.

## 00. Integration der Szenen (0.1.206)
Alle 21 Berufstexturen und 12 Modulszenen aus dem Paket „Hintergrundgrafiken_0.1.205“ sind über `ui.ART_FILES` (alle `scene = true`) und `ui.BACKGROUNDS` / `ui.PROFESSION_ART` eingebunden; Hashes, Größen und Bittiefen gegen das Paketmanifest geprüft (`tools/check_art.py`). Der Rahmen-/Szenenstandard aus Abschnitt 0 ist unverändert. Änderungen nur an der Zentrale: Szenen folgen immer der tatsächlichen Containergröße (Hosts übergeben nur Hinweise), Modulprofile (`page`, `info`, `decor`, `panelInfo`, `panelContent`) haben Inset 0 (der Rahmen des Containers liegt darüber), neue 1:1-Profile für Seitenpanel/Auktionshaus (`panelInfo`) und Angelprotokoll (`panelContent`), Hook `onLayer` (Angelprotokoll maskiert Basis und Abdunklung mit seiner Rundungsmaske). Händler-/AH-Panel: `sidePanel` bzw. `auctionHouse`. Optional nicht eingebaut: Collection, Intro (keine Container). Art-Verzeichnis 107 MB unkomprimiert.

## 0. Abgenommener Berufsstandard (Referenz ab 0.1.205 – nicht mehr verändern)
Referenz: Alchimie-Kachel, Alchimie-Rezeptdetail, Handwerkslog der Hauptübersicht (im Client abgenommen, Stand 0.1.204).
- **Rahmen:** nativer Ring aus dem Bild der Blizzard-Kachel (`ui.nativeFrame`): Kanten `ui.FRAME_THICKNESS = 7`, Ecken `ui.FRAME_CORNER = 14`, acht Teile in BORDER Sublevel 7, über Szene und Abdunklung; Fallback `common-insideframe`. Handwerkslog nutzt den Ring der Nebenberufskachel (`frameCopy`).
- **Hintergrund:** `ui.motif` mit Szenenprofil: Basis #181411 (BACKGROUND s−1) → Szene (s, Alpha 0,9, echtes Seitenverhältnis, Fokus/Beschnitt aus `ui.SCENE_PROFILES`) → Abdunklung (s+1, `ui.SURFACE_PROFILES`: decor 38/26 %, content 68/50 %, dense 85/76 %, log 62/18 %, oben/unten); Szene beginnt mit Inset = max(Profil-Inset, Ringdicke 7) im Kachelbild (Anker `frameSource`), keine Maske. Sublevel s: Kachel/Detail 6, sonst 2.
- **Profile:** tileWide (Fokus rechts/Mitte, ≤ 25 %, Inset 6), tileTall (unten, ≤ 40 %), recipeDetail (unten, ≤ 40 %, Inset 4), craftLog (unten, ≤ 20 %, Inset 6), page/info/decor (unten, ≤ 40 %, Inset 3).
- **Boxen:** Handwerkslog Oberkante/Höhe = äußere Kanten der Kacheln (`cardHeight = top - bottom`, kein Versatz); Angebotsbuttons Höhe 50, Icon 32, Innenabstand 12, Icon–Text 10, Titel–Untertitel 4, Buttonabstand 8, Rand `UI-DialogBox-Gold-Border`, Grund #2b2016; Zahnrad quadratisch in Höhe des Schließen-Knopfs; Schaltflächenklassen 26/22/50; Abstände ui.theme (12/8/12/12/4/8/6/12).
- **Schriften:** `ui.FONTS` (zehn Rollen). **Icons:** `ui.ICONS` (Angebot: `offerConfigure`, `offerPublish`).
- **Zuordnung:** nur über Skilllinien-ID (`ui.PROFESSION_ART`); die 21 Berufstexturen siehe `ASSET-REGISTER.md`. Neue Berufsbilder = Datei + Registereintrag, kein Code. Konkurrierende Altebenen: Szene hat Vorrang vor dem nativen Kartenbild (liegt darunter verdeckt), Rezeptdetail ersetzt Blizzards Berufsatlas durch den neutralen, Levelroute blendet den Ersatz-Atlas aus, sobald `levelRoute` eine Szene hat; beim Berufswechsel blendet `ui.motif` Basis, Abdunklung und Ring einer vorherigen Szene aus, wenn ein Beruf ohne Szene folgt (Test `profession change`).

**0.1.204 – Rahmenecken:** `ui.nativeFrame` schneidet die vier Eckstücke jetzt mit `ui.FRAME_CORNER = 14` (Kanten weiter `ui.FRAME_THICKNESS = 7`). Grund: Die runde Innenkontur der nativen Ecke reicht über 7 Einheiten hinaus; die quadratische Szenenecke (beginnt bei 7) schnitt sie an. Ein größeres Stück desselben Kachelbilds zeichnet die Kontur vollständig und überdeckt dabei nur die Szenenecke selbst; Szene (Größe, Position, Koordinaten), Maske (keine) und Rahmenoptik sind unverändert. Gilt für Berufskacheln und Handwerkslog. Fällt `GetAtlasInfo` aus oder ist das Bild zu klein (< 2 × 14 + 4), bleibt wie bisher der Ersatzrahmen. Die Kantenstücke laufen zwischen den Ecken, ohne Überlappung.

**0.1.203 – Dunkler Streifen (Messung):** Aus einem Ingame-Screenshot von 0.1.202 (Karte 640 Einheiten breit, Skalierung 1) abgelesen: Der native Rahmen liegt etwa 2–7 Einheiten vom Bildrand der Kachel, Szenenbeginn war bei 12; dazwischen blieben rund 6 Einheiten dunkles Innere der Ringteile (UIKit.lua `ui.FRAME_THICKNESS` = 12 → Ring und Szenen-Inset). Korrektur: nur der zentrale Wert `ui.FRAME_THICKNESS = 7` (Ring und Szenen-Inset, Karten und Handwerkslog teilen ihn); keine Maske, keine neue Technik, Geometrie sonst unverändert. Restunsicherheit: ±1 Einheit (Screenshot-Messung); ist der Rahmen dicker, überdeckt die Szene dessen innersten Rand, ist er dünner, bleibt ein Spalt von 1–2 Einheiten. Feinjustierung nur über diesen einen Wert.

**0.1.202 – Regression 0.1.201 zurückgenommen (maßgeblich, ersetzt den Absatz zu 0.1.201):** Ursache: `UIKit.lua`, `ui.motif` → `sceneMask`/Layout. In 0.1.201 wurde (1) die Maske aus dem Alpha-Umriss des Kachelbilds jetzt tatsächlich gesetzt (`mask:SetTexture(file, "CLAMPTOBLACKADDITIVE" …)` + Atlas-Koordinaten; in 0.1.200 schlug `MaskTexture:SetAtlas` still fehl und es galt der Inset-Fallback) und (2) die Szene ohne Inset unter den Ring gelegt. Der Kachel-Atlas ist als Maske ungeeignet (sein Alpha deckt nur Rahmen/Rand), wodurch Szene, Basis und Abdunklung fast vollständig ausgeblendet wurden. Zurückgenommen sind Maske und Inset 0 (UIKit.lua und `framed` in ProfessionGuide.lua stehen wieder auf dem Stand 0.1.200). Geometrie: Szene mit Ring = Inset ≥ Ringdicke 12 (der kleine dunkle Abstand zur Rahmenkante bleibt bewusst bestehen, bis die Ringdicke im Client vermessen ist); eine Maske darf nur mit nachgewiesener Client-Kompatibilität wieder eingeführt werden. Der Test `regression: …` erkennt künftig CLAMPTOBLACKADDITIVE-Masken auf dem Kachelatlas und eine Szene ohne Ring-Inset. Handwerkslog: Oberkante = Oberkante der oberen Kachel, Höhe = Oberkante bis Unterkante der Kacheln (frühere Versätze -6/-10 entfernt).

## 5. Grafiken (ab 0.1.195: gemalter Patch „Painted Patch“)

**0.1.195:** Die Vektor-Hintergründe aus V2 sind durch die gemalten Motivausschnitte des „Painted Patch“ ersetzt
(22 Dateien, bytegleich zum Manifest). Jede Textur ist ein transparent aufgefülltes Zweierpotenz-Bild: `ui.ART_FILES`
führt je Datei `tex` (Texturgröße), `content` (echte Illustration in nativen Pixeln) und `uv` (links, rechts, oben,
unten); `ui.motif` zeigt nur das UV-Rechteck, begrenzt auf `content` in **physischen** Pixeln (nie hochskaliert),
Anteil am Container (`wf`/`hf`) und freie Fläche. Alpha = Startwert des Manifests (0,55–0,69), weiße Tönung.
Pro Beruf gibt es nur noch eine Datei `FC_BG_Prof_<Name>` (256×128, Karte und breite Variante waren identisch); die
Varianten `card`/`detail`/`wide` unterscheiden sich nur in der Platzierung. Das Angelprotokoll nutzt `FC_BG_Prof_Fishing`.
Nicht ausgeliefert (kein Ziel / identisch): Overview, MiniGuide, AuctionScanner, RecipeDetails, CraftLogWide,
DisenchantCompact, FC_BG_Fishing (= Prof_Fishing), alle `_Wide`-Dateien. Die Pixelgrößen sind klein (≤ 356 × 97,
Berufe ≤ 231 × 125): wo mehr Wirkung gewünscht ist, fehlt eine höher aufgelöste Einzelillustration.
Die beiden Angebotsbuttons nutzen über `ui.buildSkin` dasselbe 9-Slice wie `ui.button`.

Alle Texturen liegen in `ForeverCraft/Art/` (nur TGA, 32 Bit RGBA, Zweierpotenz). Hintergründe aus ArtPack V2 sind
bytegenau aus dem Paket übernommen (`tools/check_art.py <assets.json> ForeverCraft/Art` prüft SHA-256, Größe,
Format; mit drittem Argument zusätzlich die installierte Kopie). Keine Tonwertänderung, kein Hochskalieren
(`art_tone.py` ist entfernt).

**Mechanik** (`UIKit.lua`): `ui.BACKGROUNDS` (Modul-ID → Datei, Größe, Anker, Breiten-/Höhenanteil, Alpha),
`ui.PROFESSION_ART` (Skilllinien-ID → Name), `ui.PROFESSION_PLACEMENT` (card/detail/wide), `ui.ICONS`,
`ui.motif(parent, key|id, opts)` / `ui.background(parent, key, opts)`, `ui.motifSize` (reine Rechnung, getestet),
`ui.freeGap(frame)` (größte freie Zone in fremden Frames). Motiv = begrenzte, proportionale Fläche („contain“):
Seitenverhältnis fest, höchstens Anteil des Containers, nie größer als die native Pixelgröße (über
`GetPhysicalScreenSize` und effektive Skalierung), verborgen, wenn der freie Platz nicht reicht (Mindestbreite 48).
Ebene: `BACKGROUND`, Sublevel 2 (Blizzard-Karten/Rezeptdetail: 6) – über der Grundfläche, unter allen Texten, Icons
und Kind-Frames; keine Maus, kein OnUpdate, Neuberechnung nur bei Größen-/Inhaltsänderung. Die Panels behalten
ihre normale Fläche (kein durchscheinender Schleier mehr).

| Modul-ID | Datei | Fenster / Platz | max. Breite / Höhe | Alpha | Freie-Fläche-Regel |
| --- | --- | --- | --- | --- | --- |
| `professionGuides` | FC_BG_ProfessionGuides | Guide-Startseite, unten rechts | 50 % / 48 % | 0,35 | unter der letzten Tabellenzeile |
| `levelRoute` | FC_BG_LevelRoute | Levelroute, unten rechts | 50 % / 48 % | 0,35 | unter der letzten Routenzeile, links neben Detailbereich; aus bei Materialtabelle |
| `shopping` | FC_BG_ShoppingList | Einkaufsliste (Fenster/angedockt, einmal) und Händler-Panel | 50 % / 48 % | 0,35 | unter der letzten Zeile |
| `auctionHouse` | FC_BG_AuctionHouse | Einkaufsliste am Auktionshaus | 50 % / 48 % | 0,35 | unter der letzten Zeile, über der Scan-Leiste |
| `bank` | FC_BG_Bank | Bank, Hauptbereich (nicht Charakterliste) | 50 % / 48 % | 0,35 | unter dem letzten Bankfach, über der Statuszeile |
| `finance` | FC_BG_Finance | Finanzen, Hauptbereich | 34 % / 32 % | 0,28 | nur unter dem Ende des gezeigten Abschnitts; bei vollen Abschnitten (Diagramm/Kennzahlen) verborgen |
| `disenchant` | FC_BG_Disenchant | Entzauberungsverwaltung | 50 % / 48 % | 0,35 | unter der letzten Tabellenzeile |
| `offers` | FC_BG_CraftOffers | Angebotsfenster, rechte Spalte | 50 % / 48 % | 0,35 | zwischen letzter Zeile (Warnung) und „Posten“ |
| `craftLog` | FC_BG_CraftLog | Handwerkslog-Spalte der Übersicht | 88 % / 46 % | 0,42 | zwischen Skillzuwachs und den Angebotsbuttons |
| `fishing` | FC_BG_Fishing | Angelprotokoll (mit Rundungsmaske) | 50 % / 48 % | 0,35 | unter der Fangliste |
| `settings` | FC_BG_Settings | Einstellungen, Inhaltsbereich | 33 % / 35 % | 0,25 | nur unter kurzen Seiten; aus bei Suche |

Berufe (12, Skilllinien-ID): 171 Alchemy, 164 Blacksmithing, 333 Enchanting, 202 Engineering, 165 Leatherworking,
182 Herbalism, 186 Mining, 393 Skinning, 185 Cooking, 356 Fishing, 129 FirstAid, 197 Tailoring.
- Übersicht, Hauptberufe (Blizzard `PrimaryProfession1/2`): `_Wide` über die ganze Karte (rechts verankert, 4:1,
  Alpha 0,40); Zuordnung über das Berufsicon der Karte (`GetProfessionInfo`).
- Übersicht, Nebenberufe (`SecondaryProfession1..3` = Kochkunst, Angeln, Erste Hilfe): Kachel unten zentriert,
  88 % / 74 %, Alpha 0,42, nur in der größten freien Zone der Karte (`ui.freeGap`).
- Rezeptdetail (Blizzard `SchematicForm`) und Berufsseite des Guide-Fensters: Kachel „detail“ unten rechts, 70 % / 70 %,
  nur in freier Zone. Blizzards berufsspezifisches Rezept-Hintergrundbild (`Professions-Recipe-Background-<Beruf>`)
  wird dabei durch die neutrale Variante ersetzt, damit kein Motiv doppelt erscheint. Hat der Client kein solches
  Bild bzw. ist das Kartenmotiv Teil des Kartenrahmens, wird kein zweites Motiv ergänzt.
- Guide-Startseite: keine Berufsmotive in Tabellenzeilen (Lesbarkeit).

Nicht ausgeliefert (kein geeignetes Ziel): FC_BG_Overview (Übersicht hat keine freie Fläche: Karten + Handwerkslog),
FC_BG_RecipeDetails (kein eigenes Rezeptfenster; Berufskachel wird genutzt), FC_BG_MiniGuide (Fenster ist auf seine
Karte zugeschnitten), FC_BG_AuctionScanner (Scan-Leiste voll belegt; AH-Panel hat bereits `auctionHouse`),
FC_BG_DisenchantCompact (kein kompaktes Fenster), FC_BG_CraftLogWide (Log ist hoch).

**Logo:** `ui.captureLogo` übernimmt einmalig das Portrait, das der Client auf der Übersichtsseite des Berufsfensters
setzt (kein Berufsicon), und merkt es sich in `ForeverCraftDB.logoPortrait` (Anzeige-Cache). Alle eigenen Fenster
(`ui.brandPortrait`) und jede Ansicht des Berufsfensters (`ui.applyLogo`, Post-Hook auf `SetPortraitToAsset`) zeigen es.
Bis die Übersicht einmal geöffnet war, ist das Logo unbekannt (Portrait bleibt dann unverändert). Der Amboss
`ForeverCraftIcon.tga` bleibt nur das Symbol der Addon-Liste (TOC `IconTexture`).

**Icons** (`ui.ICONS`, 64×64): overview, guides (Buch), shopping (Ledertasche, V2), bank, finance, disenchant,
miniGuide, offers, auctionHouse (AH-Scan-Schaltfläche, Einstellungskategorie Preise), settings (Kategorie Allgemein).
Kontextband und Rail zeigen Modulicons, das Portrait nie.

**Schaltflächen:** 9-Slice aus `FC_Button_*` (`ui.BUTTON_SKIN`), Höhen normal 26 / kompakt 22 / groß 30, Mindesthöhe 20.

## 6. Prüfung

`lua tools/test_shopping_ui.lua` enthält den Abschnitt „Layout“: für jede Einstellungsseite bei Breiten 380/560/760 und
Texten in normaler sowie 1,6-facher Länge: keine Überlappung der Zeilen, nichts breiter als sein Container, Texthöhe
passt, gestapelte Zeilen hoch genug, Seitenhöhe = Inhalt; dazu alle Schaltflächenarten in allen Zuständen, Kontrast von
Text zu Schaltfläche, Umbruch langer Schaltflächentexte, Hintergrunddateien vorhanden, Changelog aktuell.

**Nicht geprüft** (nur im Client möglich): tatsächliche Pixelwirkung, Textbreiten der echten Schriften, UI-Skalierungen,
Rahmenebenen im Zusammenspiel mit Blizzard-Fenstern, Kampfsperre, das Verhalten der Client-Dropdowns, die Wirkung von
`ProfessionsOverviewTab.Icon`.


## 0.1.212 – gemeinsame Komponenten

- `ui.tabs` (Reiterleiste: Anker, Abstand, Grundlinie, eine Schriftgröße), `ui.rowGlass` (halbtransparente Zeilenfläche), `ui.categoryHeading` (Kategorieleiste mit Icon), `addon.AddSettingsGear`/`addon.SyncHeaderButtons` (Header-Knöpfe, zentral für alle Fenster). Keine fensterspezifischen Korrekturen.
- Berufsübersicht: feste Spalten (Name flexibel; rechts Aktion, Status, Balken, Fertigkeit), Spaltenköpfe über der Tabelle.
- Geschützt und unverändert: Hintergrundflächen, Rahmenringe/Ecken, Szenen-Abdunklung.


## 0.1.213 – verbindlicher Schaltflächen-, Aktionsleisten- und Header-Standard

| Element | Wert (UI-Einheiten) | Quelle |
|---|---|---|
| Aktionsschaltfläche / kompakt / groß | 28 / 22 / 50 (unverändert) | `ui.theme.button` |
| Header-Schaltfläche | 24 × 24 | `ui.theme.header.button` |
| Navigationspfeil | 20 × 20 | `ui.theme.header.arrow` |
| Kleine Icon-Schaltfläche | 22 × 22 | `ui.theme.header.iconButton` |
| Button-Icon, Icon-Text-Abstand, Innenabstand | 16, 8, 12 | `ui.theme.button` |
| Aktionsleiste | 46 hoch, 12 Seitenabstand, 10 Abstand, Mindestbreite 100 | `ui.theme.actionBar`, `ui.actionBar` |

- Icon und Text bilden einen zentrierten Block; die Breite folgt dem Text. Lokale Größenaufrufe rasten auf die Klassen ein.
- Header: Pfadleiste auf der gemessenen Mittelachse der nativen Schließen-Schaltfläche; Einstellungen übernehmen deren sichtbare Texturgröße und Trefferfläche.
- Geschützt und unverändert: Hintergründe, Rahmen/Ecken, Hauptübersicht, Kacheln, Handwerkslog, große Angebotsbuttons, Logo, rechte Navigation.


## 0.1.214 – Korrektur Header-Schaltflächen, Pfeile, Aktionsleiste (ersetzt die Header-Werte aus 0.1.213)

| Element | Wert | Anmerkung |
|---|---|---|
| Zahnrad und Schließen | 20 × 20, Schließen TOPRIGHT -6/-5, Zahnrad links, Abstand 4, Trefferfläche des Schließen-Knopfs, Zahnrad-Icon 14 | `ui.theme.header`, `addon.SyncHeaderButtons` (einzige Stelle) |
| Navigationspfeile | 24 × 24, 10 zum Namen, 2 untereinander, 10 zum Pfad | Navigation.lua |
| Aktionsleiste | 46, Buttons 28, außen gleich breit (≥ 100), Mitte per CENTER an der Leiste | `ui.actionBar`, rechnet bei Text-/Icon-Änderung neu |
| Deaktiviert | Template-Grafik + graue Schrift, Icon entsättigt, Alpha 0,75 | keine zusätzliche Abdunklung |

- Ursachen: Texturregion ≠ sichtbare Grafik (Messung ungeeignet); Mitte aus veralteten Breiten berechnet; dreifache Abdunklung; Template-Textanker unbestätigt (Blockanordnung bei OnShow erneut).
- Prüfwerkzeug: `/fcgeom` (Framegröße, Normaltextur/Atlas, Anker, Icon, Text, Parent).


## 0.1.215 – Icon+Text-Gruppe, Fußleiste, Header der Einkaufsliste

- Schaltfläche mit Icon: Gruppe Icon · 5 · Text, Textfeld so breit wie der Text und linksbündig am Icon, Gruppe zentriert (`ui.button`). Deaktiviert: hellgraue Schrift (0,72), sonst nur die Template-Abdunklung.
- Fußleiste: Breiten nach Inhalt (12 Innenabstand), Höhe 28, Mitte per CENTER an der Leiste (ersetzt „gleiche Außenbreiten“ aus 0.1.214).
- Header: angedockte Liste ohne Pfad (Titel im Kontextband); Mittellinie `addon.HeaderAxis`, Schließen mit RIGHT auf dieser Linie, Zahnrad links davon, Pfeile und Pfad auf derselben Linie.

## 0.1.220 – Fenster, Module, Tooltips (gemeinsame Bausteine)
- **Fensterverwaltung** (`Layout.lua`, `addon.windows`): jedes eigenständige Fenster wird mit `windows.attach(id, frame, opts)` angebunden (Ziehen am Fensterkörper, Speichern je Profil, Skalierung 70–150 % in 5-%-Schritten, Begrenzung auf den Bildschirm, „vom Spieler geschlossen“-Zustand). Neue Fenster werden in `windows.DECLARED` eingetragen und rufen `attach` – keine eigenen Ziehen-/Speichern-Lösungen mehr.
- **Andocken:** nur Fenster mit `dockable = true`, die wirklich einem anderen Fenster folgen (Geplante Herstellungen, Händler-/AH-Liste). Das Kopfsymbol (Schloss) nutzt `Interface/Buttons/LockButton-*`, Tooltip aus `dockTip*`.
- **Layout-Modus** (`LayoutEdit.lua`): nur Vorschau-Rahmen im ForeverCraft-Stil (Goldrahmen, dunkler Grund), Leiste oben mit Speichern/Abbrechen/Alles zurücksetzen/Sperre; echte Fenster werden währenddessen weggeräumt und danach wiederhergestellt.
- **Einstellungsseiten** (`LayoutSettings.lua`): „Fenster & Layout“, „Module“, „Tooltips“ als eigene Kategorien; gleiche Formularbausteine (`addon.form`, `ui.button`), Gruppen mit `custom = "windows" | "modules" | "tooltips"`. Zeilen mit Hinweis/Tooltip, nicht verfügbare Zeilen gedimmt mit Grund.
- **Texte:** neue Texte in `LayoutLocales.lua` (Englisch, Deutsch, plus die sechs Katalogsprachen für `tip_`/`row_`/`pageDesc_`); fehlende Schlüssel fallen auf Englisch zurück.

## 0.1.222 – Auflösungsunabhängigkeit (verbindlich für neue Fenster)

- Nur UI-Einheiten, nie physische Pixel. Größe eines Frames in seinen Einheiten, Position und Bildschirm in UIParent-Einheiten; Faktor ist die Frame-Skalierung. Kanten eines anderen Fensters vor dem Vergleich mit dessen Skalierung umrechnen.
- Zurückgelesene Anker nie exakt vergleichen (Client rundet) und nie als Ausgangswert weiterrechnen (ReagentSpace.lua).
- Fenstergröße beim Erzeugen ist die Entwurfsgröße, nicht vom Bildschirm abhängig; das Einpassen übernimmt Layout.lua (`effectiveScale`).
- Größenänderbar nur, wenn der Inhalt an den Rändern verankert ist: `resize = { minB, minH, maxB, maxH }` in `windows.DECLARED`.
- Blizzards Rezeptbereich wird nicht in einen eigenen Scrollbereich umgehängt; bei Platzmangel entfällt ForeverCrafts optionale Zeile.

## 0.1.223 – Rezeptansicht: Höhe sparen

- Eigene Zeilen im Blizzard-Rezeptbereich zuerst in freien Raum legen (hier: neben die Reagenzien-Überschrift); den Block des Spiels nur verschieben, wenn dort kein Platz ist (`ReagentSpace.placeRow`).
- Beschreibung 460 statt 340 breit, solange das Details-Feld keinen Inhalt hat (`ReagentSpace.widenDescription`).
