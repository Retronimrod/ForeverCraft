## ForeverCraft 0.1.229

English

- New: the finance area is completely redesigned. A header (character, period, valuation, price source, refresh), a collapsible navigation (Overview, Wealth, My auctions, Income, Expenses, Transactions, Export), the page and a status bar. Everything is laid out dynamically from the window size (minimum 850 x 540); size, position and the navigation state are saved.
- New: one wealth calculation for every page. Cash, bags, bank, the expected NET value of active auctions, assigned pending proceeds and mailbox gold; gross, fees, deposits and tied-up capital are never added. Unknown values stay unknown and mark the sum as incomplete.
- New: "My auctions" with filters and a sortable list, plus a separate detail window (movable, scalable, dockable next to the finance window). The actions only open or search; nothing is bought or cancelled automatically.
- New: transactions as a large sortable table with filters, income and expense pages with category lists, and a CSV export (5 kinds, semicolon separated, protected against spreadsheet formulas) in the copyable window.
- New: the background work of the auction house scan and the price levels shares one time budget per frame (60 % of the frame time, at most 6 ms, less while moving or in combat) instead of a fixed 8 ms; the finance lists are cached and the overview no longer builds the whole history. /fcperf start | stop | report measures the work of ForeverCraft (off by default).

Deutsch

- Neu: Der Finanzbereich ist komplett neu gestaltet. Kopfzeile (Charakter, Zeitraum, Bewertung, Preisquelle, Aktualisieren), einklappbare Navigation (Übersicht, Vermögen, Meine Auktionen, Einnahmen, Ausgaben, Transaktionen, Export), Seite und Statusleiste. Alles richtet sich dynamisch nach der Fenstergröße (mindestens 850 x 540); Größe, Position und Navigationszustand werden gespeichert.
- Neu: Eine gemeinsame Vermögensberechnung für alle Seiten. Bargeld, Taschen, Bank, erwarteter NETTO-Wert aktiver Auktionen, eindeutig zugeordnete ausstehende Erlöse und Postfachgold; Brutto, Gebühren, Kautionen und gebundenes Kapital werden nie addiert. Unbekanntes bleibt unbekannt und kennzeichnet die Summe als unvollständig.
- Neu: "Meine Auktionen" mit Filtern und sortierbarer Liste sowie einem eigenen Detailfenster (verschiebbar, skalierbar, neben dem Finanzfenster andockbar). Die Aktionen öffnen oder suchen nur; es wird nichts automatisch gekauft oder abgebrochen.
- Neu: Transaktionen als große sortierbare Tabelle mit Filtern, Einnahmen- und Ausgabenseiten mit Kategorienlisten und ein CSV-Export (5 Arten, Semikolon-getrennt, gegen Tabellenkalkulations-Formeln geschützt) im kopierbaren Fenster.
- Neu: Die Hintergrundarbeit von Auktionshaus-Scan und Preisstufen teilt sich ein Zeitbudget pro Frame (60 % der Frame-Zeit, höchstens 6 ms, weniger in Bewegung oder im Kampf) statt fester 8 ms; die Finanzlisten werden zwischengespeichert und die Übersicht baut nicht mehr die ganze Historie auf. /fcperf start | stop | report misst die Arbeit von ForeverCraft (standardmäßig aus).

Compatibility: WoW Forever, Interface 16001. Tested with mocks only (geometry, behaviour, calculation, export; no in-game test yet): window sizes and scales, the detail window, the sorting of long lists and the CSV import into a spreadsheet are still to be checked in the client.

## ForeverCraft 0.1.228

English

- Fixed: the profession guide no longer plans a recipe that is already grey. The grey value reported by the client is now binding for the recipe scale, the route planner, the progress box and the shopping list, so a route never runs past the point where a recipe stops giving skill points.
- New: when a recipe of a started route turns grey (also after a reload or an update), the rest of the route is calculated again from your current skill and you are told which recipe comes next. Crafts already made stay on record; if no confirmed alternative exists you get a hint instead of a grey recipe.
- Craft counts that are only an estimate (chance below 100 %) are shown with a "~"; a manual craft of a grey recipe is still possible.
- New: /forevercraft skilldiag shows the skill route of a profession (skill, thresholds and their sources, planned crafts, validation, next recipes) in a copyable window.

Deutsch

- Behoben: Der Berufs-Guide plant kein Rezept mehr, das bereits grau ist. Der vom Client gemeldete Grauwert gilt jetzt verbindlich für Fertigkeitsskala, Routenplanung, Fortschrittsbox und Einkaufsliste, damit eine Route nie über den Punkt hinausläuft, an dem ein Rezept keine Skillpunkte mehr gibt.
- Neu: Wird ein Rezept einer gestarteten Route grau (auch nach Reload oder Update), wird der Rest der Route ab deinem aktuellen Skill neu berechnet und du erfährst, welches Rezept als Nächstes kommt. Bereits hergestellte Mengen bleiben erhalten; gibt es keine bestätigte Alternative, erscheint ein Hinweis statt eines grauen Rezepts.
- Herstellungsmengen, die nur geschätzt sind (Chance unter 100 %), werden mit "~" angezeigt; eine bewusst manuelle Herstellung eines grauen Rezepts bleibt möglich.
- Neu: /forevercraft skilldiag zeigt die Skillroute eines Berufs (Skill, Schwellen samt Quelle, geplante Herstellungen, Prüfung, nächste Rezepte) in einem kopierbaren Fenster.

Compatibility: WoW Forever, Interface 16001. Tested with mocks only; the in-game check of the grey values and the re-planning is still open.

## ForeverCraft 0.1.227

English

- New: price levels. Searches and the full scan now keep the quantity per price, so the cost of buying n pieces runs through the real levels instead of the cheapest price times n. Your own pieces are taken out, a missing quantity is never priced, and every result says how far it can be trusted.
- New: real purchase costs are recorded for auction house purchases (commodities and single items) and merchant purchases, only after the client confirmed them. Failed, cancelled or repeated events record nothing, and goods that arrive by mail do not cost a second time.
- New: crafting passes costs on. The cost lots of the reagents are used up in order (oldest first) and become the cost of the crafted item; a cost that cannot be assigned clearly stays unknown, never zero.
- "My auctions": an auction reserves the cost of its items; a sale uses it exactly once, a cancelled or expired auction gives it back. Money really spent and estimates are shown apart, together with today's replacement value.
- /fcscan diag: new sections for price levels, purchase tracking, crafting costs, cost lots and cost coverage, with raw example values for the check on the client.

Deutsch

- Neu: Preisstufen. Suchen und der Vollscan speichern jetzt die Menge je Preis, sodass der Einkauf von n Stück durch die echten Stufen läuft statt günstigster Preis mal n. Eigene Stücke werden herausgerechnet, eine fehlende Menge wird nie bepreist, und jedes Ergebnis nennt seine Verlässlichkeit.
- Neu: Tatsächliche Einkaufskosten werden für Auktionshaus-Käufe (Commodities und Einzelgegenstände) und Händlerkäufe erfasst, erst nachdem der Client sie bestätigt hat. Fehlgeschlagene, abgebrochene oder wiederholte Ereignisse buchen nichts, und per Post eintreffende Ware kostet nicht ein zweites Mal.
- Neu: Die Herstellung gibt Kosten weiter. Die Kostenlose der Reagenzien werden der Reihe nach (älteste zuerst) verbraucht und werden zu den Kosten des hergestellten Gegenstands; eine nicht eindeutig zuordenbare Kostenbasis bleibt unbekannt, nie null.
- "Meine Auktionen": Eine Auktion reserviert die Kosten ihrer Gegenstände; ein Verkauf verbraucht sie genau einmal, eine abgebrochene oder abgelaufene Auktion gibt sie zurück. Tatsächlich gezahltes Geld und Schätzungen werden getrennt gezeigt, dazu der heutige Wiederbeschaffungswert.
- /fcscan diag: neue Abschnitte für Preisstufen, Einkaufserfassung, Herstellungskosten, Kostenlose und Kostenabdeckung, mit Rohwerten als Beispiel für die Prüfung im Client.

Compatibility: WoW Forever, Interface 16001. Tested with mocks only; the in-game check of the purchase and crafting events is still open.

## ForeverCraft 0.1.226

English

- New: "My auctions" in the finances tab: every own auction with quantity, unit price, tied-up capital, gross, cut, net, profit, remaining time and market position, with filters, search, sorting and a detail view. It uses the same data as "Total assets".
- Remaining times are kept as expiry times and run on after a reload or while the auction house is closed. An expired auction waits for confirmation and is not booked as sold.
- Cost basis is never guessed as 0: known, estimated (recipe materials, market price) and unknown costs are told apart, and profit is only shown for the part with a usable cost basis.
- Proceeds on their way: delivered or collected money is now subtracted from the pending amount instead of removing it altogether; amounts that cannot be matched are marked as unconfirmed.
- /fcscan diag: new section "My auctions" with counts, sums, cost bases, events used and a few anonymised sample auctions.

Deutsch

- Neu: "Meine Auktionen" im Finanzen-Tab: jede eigene Auktion mit Menge, Stückpreis, gebundenem Kapital, Brutto, Gebühr, Netto, Gewinn, Restlaufzeit und Marktposition, mit Filtern, Suche, Sortierung und Detailansicht. Sie nutzt dieselben Daten wie das Gesamtvermögen.
- Restlaufzeiten werden als Ablaufzeitpunkt gespeichert und laufen nach einem Reload oder bei geschlossenem Auktionshaus weiter. Eine abgelaufene Auktion wartet auf Bestätigung und wird nicht als verkauft gebucht.
- Die Kostenbasis wird nie als 0 geraten: bekannte, geschätzte (Rezeptmaterial, Marktpreis) und unbekannte Kosten sind getrennt, und ein Gewinn wird nur für den Teil mit verwertbarer Kostenbasis gezeigt.
- Ausstehende Erlöse: zugestelltes oder abgeholtes Geld wird jetzt vom ausstehenden Betrag abgezogen, statt ihn ganz zu entfernen; nicht zuordenbare Beträge sind als unbestätigt markiert.
- /fcscan diag: neuer Abschnitt "Meine Auktionen" mit Anzahlen, Summen, Kostenbasen, genutzten Ereignissen und einigen anonymisierten Beispielauktionen.

Compatibility: WoW Forever, Interface 16001. Tested with mocks only; in-game check is still open.

## ForeverCraft 0.1.225

English

- New: "Total assets" in the finances tab: gold, bags, bank, own auctions (gross, estimated cut, net), proceeds on their way and gold in the mailbox, each with time, source and data quality. Unknown values are shown as unknown, never as zero; a sale is counted in one place only.
- Sale invoices are booked in their parts (sale, cut, returned deposit); the deposit is no longer income. Earlier bookings stay as they are.
- The measured auction house cut belongs to its market and is rounded down per sale.
- A 5 hour old price no longer beats a 5 minute old one of a later price source.
- /fcscan diag: current mailbox snapshot, classification from observed search results, assets section, analysis of incomplete entries.

Deutsch

- Neu: "Gesamtvermögen" im Finanzen-Tab: Gold, Taschen, Bank, eigene Auktionen (brutto, geschätzte Gebühr, netto), ausstehende Verkaufserlöse und Briefkastengold, jeweils mit Stand, Quelle und Datenqualität. Unbekannte Werte erscheinen als unbekannt, nie als null; ein Verkauf wird nur an einer Stelle gezählt.
- Verkaufsrechnungen werden in ihre Teile gebucht (Verkauf, Gebühr, zurückgezahlte Kaution); die Kaution ist keine Einnahme mehr. Frühere Buchungen bleiben unverändert.
- Die gemessene AH-Gebühr gehört zu ihrem Markt und wird je Verkauf abgerundet.
- Ein 5 Stunden alter Preis schlägt nicht mehr einen 5 Minuten alten einer späteren Preisquelle.
- /fcscan diag: aktueller Briefkasten-Abzug, Klassifizierung aus beobachteten Suchergebnissen, Vermögensabschnitt, Auswertung unvollständiger Einträge.

Compatibility: WoW Forever, Interface 16001. Tested with mocks only; in-game check is still open.

---

## ForeverCraft 0.1.224

English

- New: /fcscan diag opens an auction house report to copy (what the client delivers at the auction house and the mailbox). It only reads; nothing is bought, posted or collected.
- Prices older than 6 hours are no longer used for sales scenarios, and an outdated first price source gives way to a newer one.
- Items whose data is not loaded yet are no longer treated as tradeable.
- A guessed auction house fee is shown as estimated; /fcscan cut <percent> sets your own.
- /fcscan diag only opens the report window (or says why it cannot); the technical call list is now /fcscan api.
- Prices now count as fresh for 30 minutes (before: 60).

Deutsch

- Neu: /fcscan diag öffnet einen kopierbaren Auktionshaus-Bericht (was der Client an Auktionshaus und Briefkasten liefert). Er liest nur; nichts wird gekauft, eingestellt oder abgeholt.
- Preise älter als 6 Stunden zählen nicht mehr in Verkaufsszenarien, und eine veraltete erste Preisquelle weicht einer neueren.
- Gegenstände, deren Daten noch nicht geladen sind, gelten nicht mehr als handelbar.
- Eine geschätzte AH-Gebühr ist als Schätzung gekennzeichnet; /fcscan cut <Prozent> legt deine eigene fest.
- /fcscan diag öffnet nur noch das Berichtsfenster (oder nennt den Grund); die technische Aufrufliste ist jetzt /fcscan api.
- Preise gelten jetzt 30 Minuten als aktuell (vorher 60).

Compatibility: WoW Forever, Interface 16001. Tested with mocks only; in-game check is still open.

---

## ForeverCraft 0.1.223

English

**Improved**
- Recipe pane: "Planned quantity" and the Plan button share the line of the "Reagents" heading when they fit there, so reagents and the optional slot sit higher. With a narrow pane, a long client language or a filled details panel they keep their own line.
- A long recipe description uses the full width (460 instead of 340) while the details panel beside it is empty.
- The skill scale needs less room and therefore fits more often.

Compatibility: WoW Forever, Interface 16001. No change to saved data. Tested with mocks only; in-game check is still open.

Deutsch

**Verbessert**
- Rezeptansicht: "Geplante Menge" und der Planen-Button teilen sich die Zeile der Überschrift "Reagenzien", wenn sie dort Platz haben; Reagenzien und optionaler Platz sitzen dadurch höher. Bei schmaler Ansicht, langer Client-Sprache oder gefülltem Details-Feld behalten sie ihre eigene Zeile.
- Eine lange Rezeptbeschreibung nutzt die volle Breite (460 statt 340), solange das Details-Feld daneben leer ist.
- Die Fertigkeitsskala braucht weniger Platz und passt dadurch öfter hinein.

Kompatibilität: WoW Forever, Interface 16001. Keine Änderung an gespeicherten Daten. Nur mit Mocks getestet; der Test im Spiel steht aus.

## ForeverCraft 0.1.222

English

**Fixed**
- **Skill scale and recipe information sliding out of the professions window:** ForeverCraft moves the game's reagent block down to make room for its own row. It recognised its own offset only by an exact number; the client returns anchor offsets rounded (depending on resolution and UI scale), so the offset was added again on every update. It is now compared with a tolerance and always computed from the game's own offset.
- A long recipe description now drops the skill scale instead of pushing the reagents over the bottom edge.
- The "Planned crafts" window and the merchant list mixed scales when placing themselves beside another window; they now stay clear of the window and its tabs at every scale.
- The "crafting progress box" module switch now really hides the box, and the game's cast bar stays when it is off.

**New**
- Windows that do not fit the screen are shown smaller (can be turned off). Your chosen scale and size are not overwritten and return on a larger screen.
- Resize grip (bottom right) for bank & finance, shopping list, offer recipes, crafting log and settings; reset per window or all sizes. "Lock window positions" also locks sizes.
- The crafting progress box can be dragged directly while positions are not locked (the layout mode still works without crafting).
- Layout report: `/forevercraft diag` or Settings > Windows & layout. Screen, scales, window and content rectangles, overlaps past their areas, version and client build, ready to copy. Nothing is recorded unless you ask.

Compatibility: WoW Forever, Interface 16001. Saved data: the window layout can now also hold a size per window and the automatic-fit switch. Tested with mocks only; in-game checks at different resolutions are still open.

Deutsch

**Behoben**
- **Fertigkeitsskala und Rezeptinformationen rutschten aus dem Berufsfenster:** ForeverCraft schiebt den Reagenzienblock des Spiels nach unten, um Platz für die eigene Zeile zu schaffen. Den eigenen Abstand erkannte es nur an exakt gleichen Zahlen; der Client liefert Ankerwerte aber gerundet (abhängig von Auflösung und UI-Skalierung), sodass der Abstand bei jeder Aktualisierung erneut abgezogen wurde. Jetzt wird mit Toleranz verglichen und immer vom Originalwert des Spiels gerechnet.
- Eine lange Rezeptbeschreibung blendet jetzt die Fertigkeitsskala aus, statt die Reagenzien über den unteren Rand zu schieben.
- "Geplante Herstellungen" und die Händlerliste vermischten beim Platzieren neben einem anderen Fenster Skalierungen; sie bleiben nun bei jeder Skalierung neben dem Fenster und seinen Tabs.
- Der Modulschalter der Crafting-Fortschrittsbox blendet die Box jetzt wirklich aus; die Castbar des Spiels bleibt dann erhalten.

**Neu**
- Fenster, die nicht auf den Bildschirm passen, werden kleiner dargestellt (abschaltbar). Deine gewählte Skalierung und Größe werden nicht überschrieben und gelten auf größeren Bildschirmen wieder.
- Resize-Griff (unten rechts) für Bank & Finanzen, Einkaufsliste, Angebots-Rezepte, Crafting-Protokoll und Einstellungen; Größe je Fenster oder gesamt zurücksetzen. "Fensterpositionen sperren" sperrt auch die Größen.
- Die Crafting-Fortschrittsbox lässt sich direkt ziehen, solange die Positionen nicht gesperrt sind (der Layout-Modus funktioniert weiterhin ohne Herstellung).
- Layout-Bericht: `/forevercraft diag` oder Einstellungen > Fenster & Layout. Bildschirm, Skalierungen, Fenster- und Inhaltsrechtecke, Überschreitungen, Version und Clientbuild zum Kopieren. Ohne Aufruf wird nichts erfasst.

Kompatibilität: WoW Forever, Interface 16001. Gespeicherte Daten: Das Fensterlayout kann jetzt zusätzlich eine Größe je Fenster und den Schalter für die automatische Anpassung enthalten. Nur mit Mocks getestet; Ingame-Prüfungen bei verschiedenen Auflösungen stehen aus.

## ForeverCraft 0.1.221

English

**Fixed**
- **Lua error "Cannot anchor protected frames to regions" (UIKit restore):** the "Go to recipe" button of a planned craft (secure button) was anchored to the unprotected remove button. The client refuses that for protected frames, so the re-attach after combat failed, raised the error and stopped the restore of all later controls. The button is now anchored to its own row only; save and quantity controls are placed by offsets computed from its (text-dependent) width.
- A control the client still refuses stays parked (hidden, harmless) and is tried again with the next layout (the combat restore and the list layout use the same guarded attach).

Compatibility: WoW Forever, Interface 16001. Saved data unchanged. Tested with the fake client (mock now raises on illegal protected anchoring); in-game check still open (see TESTING).

Deutsch

**Behoben**
- **Lua-Fehler "Cannot anchor protected frames to regions" (UIKit, Wiederherstellen):** Der Button "Zum Rezept" einer geplanten Herstellung (sicherer Button) war am ungeschützten Entfernen-Button verankert. Das verweigert der Client für geschützte Frames; das Wiederanbringen nach dem Kampf schlug fehl, löste den Fehler aus und brach die Wiederherstellung aller weiteren Steuerelemente ab. Der Button ist jetzt nur noch an seiner eigenen Zeile verankert; Speichern und Mengenfeld werden über Offsets nach seiner (textabhängigen) Breite platziert.
- Ein Steuerelement, das der Client weiterhin ablehnt, bleibt geparkt (unsichtbar, harmlos) und wird beim nächsten Layout erneut versucht (Kampf-Wiederherstellung und Listenlayout nutzen dasselbe abgesicherte Anbringen).

Kompatibilität: WoW Forever, Interface 16001. Gespeicherte Daten unverändert. Mit dem Fake-Client getestet (Mock wirft jetzt bei unzulässiger Verankerung geschützter Frames); Ingame-Prüfung weiterhin offen (siehe TESTING).

## ForeverCraft 0.1.220

English

**New**
- **Windows & layout (Settings):** every ForeverCraft window (bank/finance, shopping list, merchant/auction list, planned crafts, mini guide, crafting progress box, craft offers, gear editor, fishing log, crafting log, settings, introduction) is registered with one window manager. Drag a window to move it; its position and scale (70-150 %, steps of 5 %) are kept per profile across closing, /reload, relog and character change, and are held inside the screen after resolution or UI-scale changes. Per-window scale, open, reset, a global scale, a lock, and "reset all positions / whole layout".
- **Docked or free:** the planned-crafts window and the merchant/auction list follow their window while docked. Dragging frees them (with a notice); a small lock symbol in the planned-crafts header docks it again; "Dock all again" in the settings does it for all.
- **Layout mode** (`/forevercraft layout` or the settings button): all windows as preview frames to move and scale, then save or cancel. The frames never run the real windows, so nothing is crafted, bought or queried from there. `/forevercraft reset` puts the windows back.
- **Modules (Settings):** whole features can be switched off - price sources, guides and overview, shopping list, planned crafts, merchant and auction house integration, auction scanner, profitability, disenchanting, crafting history, craft offers, gear comparison, fishing, bank and inventory tracking, finances, tooltip extensions, progress box. A module that is off unregisters its events, cancels its timers, closes its windows and leaves the navigation rail; saved data stays. Dependencies are shown and dependent modules are switched off together after you confirm. Shared services (recipes) run while a module needs them.
- **Tooltips (Settings):** every line ForeverCraft adds to item tooltips (vendor, auction, net, age, source, recommendation, gain, disenchant, material list, icons, gear comparison, stock on characters) has its own switch, plus master switch, one switch per category, heading on/off, "only with the detail key" and a preview. Lines that are off are not calculated; an empty block shows no heading and no blank line.
- **Profiles:** layout, module and tooltip choices live in a profile - one for the account, or one per character (copied from the account profile when chosen). Everything stays on as before after the update; old positions of the side list and the mini guide are taken over.
- Introduction and help mention the new pages. Translations: French, Spanish, Portuguese, Russian, Korean, Traditional Chinese for the settings tooltips, labels and the change log; the other new texts are English and German (other languages show English until translated).

Compatibility: WoW Forever, Interface 16001. Saved data is kept (new data only added). In-game checks are still open (see TESTING).

Deutsch

**Neu**
- **Fenster & Layout (Einstellungen):** Jedes ForeverCraft-Fenster (Bank/Finanzen, Einkaufsliste, Händler-/Auktionshaus-Liste, Geplante Herstellungen, Mini-Guide, Crafting-Fortschrittsbox, Handwerksangebote, Ausrüstungs-Editor, Angel-Protokoll, Crafting-Protokoll, Einstellungen, Einführung) ist bei einer gemeinsamen Fensterverwaltung registriert. Fenster per Ziehen verschieben; Position und Skalierung (70-150 %, 5-%-Schritte) bleiben je Profil nach Schließen, /reload, Neuanmeldung und Charakterwechsel erhalten und werden nach Auflösungs- oder UI-Skalierungs-Änderung im Bildschirm gehalten. Je Fenster: Skalierung, Öffnen, Zurücksetzen; dazu globale Skalierung, Sperre sowie „Alle Positionen / ganzes Layout zurücksetzen“.
- **Angedockt oder frei:** Das Fenster Geplante Herstellungen und die Händler-/Auktionshaus-Liste folgen ihrem Fenster, solange sie angedockt sind. Ziehen löst sie (mit Hinweis); ein kleines Schloss-Symbol in der Kopfzeile von Geplante Herstellungen dockt es wieder an; „Alle neu andocken“ in den Einstellungen macht das für alle.
- **Layout-Modus** (`/forevercraft layout` oder Knopf in den Einstellungen): alle Fenster als Vorschau-Rahmen zum Verschieben und Skalieren, danach Speichern oder Abbrechen. Die Rahmen führen die echten Fenster nie aus, es wird also nichts hergestellt, gekauft oder abgefragt. `/forevercraft reset` setzt die Fenster zurück.
- **Module (Einstellungen):** Ganze Funktionen lassen sich ausschalten - Preisquellen, Guides und Übersicht, Einkaufsliste, Geplante Herstellungen, Händler- und Auktionshaus-Integration, AH-Scanner, Wirtschaftlichkeit, Entzaubern, Herstellungsverlauf, Handwerksangebote, Ausrüstungsvergleich, Angeln, Bank- und Inventarerfassung, Finanzen, Tooltip-Erweiterungen, Fortschrittsbox. Ein ausgeschaltetes Modul meldet seine Ereignisse ab, stoppt seine Timer, schließt seine Fenster und verlässt die Navigationsleiste; gespeicherte Daten bleiben. Abhängigkeiten werden angezeigt, abhängige Module nach Bestätigung mit ausgeschaltet. Gemeinsame Dienste (Rezepte) laufen, solange ein Modul sie braucht.
- **Tooltips (Einstellungen):** Jede Zeile, die ForeverCraft in Gegenstands-Tooltips ergänzt (Händler, Auktion, Netto, Alter, Quelle, Empfehlung, Mehrwert, Entzaubern, Materialliste, Symbole, Ausrüstungsvergleich, Bestand bei Charakteren), hat einen eigenen Schalter; dazu Hauptschalter, ein Schalter je Kategorie, Überschrift ein/aus, „nur mit Detailtaste“ und eine Vorschau. Ausgeschaltete Zeilen werden nicht berechnet; ein leerer Block zeigt weder Überschrift noch Leerzeile.
- **Profile:** Layout, Module und Tooltip-Auswahl liegen in einem Profil - eines für den Account oder eines je Charakter (beim Wählen aus dem Account-Profil kopiert). Nach dem Update bleibt alles wie bisher eingeschaltet; alte Positionen der Seitenliste und des Mini-Guides werden übernommen.
- Einführung und Hilfe erwähnen die neuen Seiten. Übersetzungen: Französisch, Spanisch, Portugiesisch, Russisch, Koreanisch, Traditionelles Chinesisch für die Tooltips und Beschriftungen der Einstellungen und das Änderungsprotokoll; die übrigen neuen Texte gibt es auf Englisch und Deutsch (andere Sprachen zeigen bis zur Übersetzung Englisch).

Kompatibilität: WoW Forever, Interface 16001. Gespeicherte Daten bleiben erhalten (nur neue Daten kommen hinzu). Ingame-Prüfungen stehen noch aus (siehe TESTING).

---

