local _, addon = ...

-- What the "About" page of the settings shows as the change log: the newest entry first. Keep the first entry equal to
-- the version in the .toc (tools/test_changelog.lua checks that), and write what changed in the player's words.
-- `date` is only set where the day of the build is known. English and German are written out; every other language
-- shows the English lines.
-- luacheck: push max_line_length 400
addon.changelog = {
    { version = "0.1.231", date = "2026-12-22",
        en = {
            "New: the auction house window (side tab with the auction house icon, or /fcah). It works without the auction house: it then uses the stored prices and shows how old they are. Move, scale, resize and dock it like the other windows; it can be switched off in the settings.",
            "New: \"Crafting\" shows which of your learned recipes pay off. Material cost is calculated level by level from the real offers, the auction fee is taken from the measured cut, and net profit, return and data quality are shown per recipe, sorted by profit with unreliable results never on top. Filters " ..
                "for profession, category, tradeable, craftable from stock, minimum profit, return, capital and price age are saved in your profile.",
            "New: a recipe window with materials (need, have, missing, price, source), the whole calculation step by step (owned materials versus materials still to buy, break-even price, net inflow) and the actions: to the recipe, add to the plan, missing materials to the shopping list, search in the auction " ..
                "house and update prices. Nothing is bought, sold or crafted automatically.",
            "Changed: a single overpriced offer, your own offers and stale prices never produce a recommendation; the figures name their reasons in a tooltip. Profits of several recipes are never added up, because they share materials and market offers.",
            "Fixed: the data update workflow now names the missing repository secret CURSEFORGE_API_KEY instead of failing with an unclear error.",
            "Fixed: the new windows (auction house, recipe details, auction details) no longer jump back to their docked place when you let go of them; " ..
                "a window you hold stays exactly where the mouse put it, and late layout updates cannot move it. Freeing a window with the lock button keeps it where it is. " ..
                "/fcmove records the next drags for the layout report.",
            "Changed: the crafting table is easier to read: a more compact header, solid filter buttons instead of red ones, taller rows with a larger font, a wider item column, " ..
                "column headings that always fit (\"Qty\" is no longer cut), and a small dot in front of recipes with a known cooldown.",
            "Changed: the texts added in this version are translated into every language of the addon.",
            "Fixed: a Lua error in the background budget (\"attempt to compare ... a secret number value\"): a protected movement speed is no longer compared or calculated with; " ..
                "when the state is unknown, the smaller budget for a moving character is used.",
            "Changed: the crafting table shows the profession as its original icon (full name in the tooltip), the data quality as a short mark (+++, ++, +, !, ?) with colour, " ..
                "\"Unit price\" instead of \"Sale price\" (the tooltip lists quantity, gross sale, fee, net proceeds, profit and return of the whole craft), " ..
                "the age of the prices in the header in green, yellow, orange or red, and a tooltip on the filters that tells why recipes are hidden.",
            "Fixed: layout mode failed with a Lua error as soon as it started, left a control bar behind and closed the open windows for good. It now starts cleanly, and a start that fails removes everything it built.",
            "Fixed: a window that is held with the mouse when combat starts, or whose mouse release got lost, is let go at once instead of staying held; waiting layout updates can be dropped safely, a module that several files clean up after now runs every clean-up, and the profession tab rail no longer changes a protected window in combat.",
            "Changed: the item tooltip additions (prices, stock, gear comparison) can no longer pass an error on into the game's own tooltip code.",
            "New: /fcdebug clicks, /fcdebug report, /fcdebug chat, /fcdebug reset and /fcdebug stop: an optional diagnosis for bag items or quest items that cannot be clicked (off by default, only reads, nothing private is stored), and /fcresetui, which closes ForeverCraft windows and clears temporary UI state without changing any saved data.",
        },
        de = {
            "Neu: das Auktionshaus-Fenster (Seitenreiter mit dem Auktionshaus-Symbol oder /fcah). Es funktioniert auch ohne Auktionshaus: Dann nutzt es die gespeicherten Preise und zeigt ihr Alter. Verschieben, skalieren, Größe ändern und andocken wie bei den anderen Fenstern; in den Einstellungen abschaltbar.",
            "Neu: „Herstellung“ zeigt, welche deiner gelernten Rezepte sich lohnen. Die Materialkosten werden Stufe für Stufe aus den echten Angeboten berechnet, die Auktionsgebühr stammt aus dem gemessenen Abzug, Nettogewinn, Rendite und Datenqualität stehen je Rezept in der Tabelle, sortiert nach Gewinn, " ..
                "unzuverlässige Ergebnisse nie oben. Filter für Beruf, Kategorie, handelbar, aus Bestand herstellbar, Mindestgewinn, Rendite, Kapital und Preisalter werden im Profil gespeichert.",
            "Neu: ein Rezeptfenster mit Materialien (Bedarf, Vorrat, Fehlmenge, Preis, Quelle), der ganzen Rechnung Schritt für Schritt (vorhandene Materialien gegen noch zu kaufende, Break-even-Preis, Netto-Zufluss) und den Aktionen: zum Rezept, in den Plan, Fehlendes auf die Einkaufsliste, im Auktionshaus " ..
                "suchen und Preise aktualisieren. Es wird nichts automatisch gekauft, verkauft oder hergestellt.",
            "Geändert: Ein einzelnes überhöhtes Angebot, deine eigenen Angebote und veraltete Preise führen nie zu einer Empfehlung; die Zahlen nennen ihre Gründe in einem Tooltip. Gewinne mehrerer Rezepte werden nie addiert, weil sie Materialien und Marktangebote teilen.",
            "Behoben: Der Workflow für die Datenaktualisierung nennt jetzt das fehlende Repository-Secret CURSEFORGE_API_KEY, statt mit einem unklaren Fehler abzubrechen.",
            "Behoben: Die neuen Fenster (Auktionshaus, Rezeptdetails, Auktionsdetails) springen beim Loslassen nicht mehr an ihren angedockten Platz zurück; " ..
                "ein gehaltenes Fenster bleibt genau dort, wo die Maus es hinbringt, und späte Layout-Aktualisierungen können es nicht verschieben. Das Lösen mit dem Schloss-Knopf lässt das Fenster an seinem Platz. " ..
                "/fcmove zeichnet die nächsten Verschiebungen für den Layout-Bericht auf.",
            "Geändert: Die Herstellungstabelle ist besser lesbar: kompakterer Kopf, dezente Filterknöpfe statt roter, höhere Zeilen mit größerer Schrift, breitere Gegenstandsspalte, " ..
                "Spaltenüberschriften, die immer passen („Menge“ wird nicht mehr abgeschnitten), und ein kleiner Punkt vor Rezepten mit bekannter Abklingzeit.",
            "Geändert: Die in dieser Version ergänzten Texte sind in alle Sprachen des Addons übersetzt.",
            "Behoben: ein Lua-Fehler im Hintergrund-Budget („attempt to compare ... a secret number value“): eine geschützte Bewegungsgeschwindigkeit wird nicht mehr verglichen oder verrechnet; " ..
                "ist der Zustand unbekannt, gilt das kleinere Budget für eine bewegte Figur.",
            "Geändert: Die Herstellungstabelle zeigt den Beruf als Originalsymbol (voller Name im Tooltip), die Datenqualität als kurze Marke (+++, ++, +, !, ?) mit Farbe, " ..
                "„Stückpreis“ statt „Verkaufspreis“ (der Tooltip nennt Menge, Bruttoverkauf, Gebühr, Nettoerlös, Gewinn und Rendite der ganzen Herstellung), " ..
                "das Alter der Preise in der Kopfzeile in Grün, Gelb, Orange oder Rot und einen Tooltip an den Filtern, der erklärt, warum Rezepte ausgeblendet sind.",
            "Behoben: Der Layout-Modus brach beim Start mit einem Lua-Fehler ab, ließ eine Bedienleiste zurück und schloss die offenen Fenster dauerhaft. Er startet jetzt sauber, und ein fehlgeschlagener Start entfernt alles, was er aufgebaut hat.",
            "Behoben: Ein Fenster, das beim Kampfbeginn mit der Maus gehalten wird oder dessen Loslassen verloren ging, wird sofort freigegeben, statt „gehalten“ zu bleiben; wartende Layout-Aktualisierungen lassen sich sicher verwerfen, ein Modul, das mehrere Dateien aufräumen, führt jetzt jedes Aufräumen aus, und die Reiterleiste des Berufefensters ändert im Kampf kein geschütztes Fenster mehr.",
            "Geändert: Die Ergänzungen der Gegenstands-Tooltips (Preise, Bestand, Ausrüstungsvergleich) können einen Fehler nicht mehr in den Tooltip-Code des Spiels weiterreichen.",
            "Neu: /fcdebug clicks, /fcdebug report, /fcdebug chat, /fcdebug reset und /fcdebug stop: eine optionale Diagnose für Taschen- oder Questgegenstände, die sich nicht anklicken lassen (standardmäßig aus, liest nur, nichts Privates wird gespeichert), sowie /fcresetui, das ForeverCraft-Fenster schließt und temporäre Oberflächenzustände löscht, ohne gespeicherte Daten zu ändern.",
        } },
    { version = "0.1.230", date = "2026-12-22",
        en = {
            "Fixed: materials recorded as \"on the way\" could lower the shopping need for days and grew with every purchase. " ..
                "Deliveries now count only while they can still arrive: every purchase has its own validity of 12 hours, a later purchase never extends an older one, and only pieces handed over by the mailbox count as arrived, so loot, vendor purchases, trades, crafting and bank withdrawals can no longer use up a delivery. " ..
                "A complete, empty mailbox removes what is not coming.",
            "New: deliveries recorded by earlier versions are not trusted and are cleaned up automatically at login. They stay only as a note, are never subtracted from what you need to buy, and show in the tooltip and the shopping list. " ..
                "Right-click a material in the shopping list to see its delivery status or reset it; the settings have \"Clean up outdated\" and \"Reset all\". Bags, bank, bookings and costs are never touched. /forevercraft inventorydiag prints a report for bug reports.",
            "Fixed: sold auctions were multiplied by their quantity again. A sold entry already reports the total; pending proceeds, gross, fee, net and profit are now right, and a partly sold auction is kept apart from its rest.",
            "Changed: \"My auctions\" shows six compact figures, one filter row and the list, which fills the page and is the only part that scrolls. New status column, payout time for sold auctions and separate data ages for own auctions, market prices and mailbox.",
            "Fixed: the disenchanting bag list no longer fails when the client cannot give the identity of an item.",
            "Changed: the texts added in this version are translated into every language of the addon.",
        },
        de = {
            "Behoben: Materialien, die als \"unterwegs\" erfasst waren, konnten den Einkaufsbedarf tagelang senken und wuchsen mit jedem Einkauf weiter. " ..
                "Lieferungen zählen jetzt nur, solange sie noch eintreffen können: Jeder Einkauf hat seine eigene Gültigkeit von 12 Stunden, ein späterer Einkauf verlängert einen älteren nie, und nur was der Briefkasten herausgibt, gilt als angekommen. " ..
                "Beute, Händlerkäufe, Handel, Herstellung und Banknahmen können eine Lieferung deshalb nicht mehr aufbrauchen. Ein vollständiger, leerer Briefkasten entfernt, was nicht mehr kommt.",
            "Neu: Lieferungen, die frühere Versionen erfasst haben, gelten als unzuverlässig und werden beim Einloggen automatisch bereinigt. Sie bleiben nur als Vermerk erhalten, werden nie vom Einkaufsbedarf abgezogen und stehen im Tooltip und in der Einkaufsliste. " ..
                "Per Rechtsklick auf ein Material der Einkaufsliste siehst du den Lieferstatus oder setzt ihn zurück; in den Einstellungen gibt es „Veraltete bereinigen“ und „Alle zurücksetzen“. Taschen, Bank, Buchungen und Kosten bleiben unberührt. " ..
                "/forevercraft inventorydiag gibt einen Bericht für Fehlermeldungen aus.",
            "Behoben: Verkaufte Auktionen wurden erneut mit der Menge multipliziert. Ein verkaufter Eintrag meldet bereits den Gesamtbetrag; ausstehende Erlöse, Brutto, Gebühr, Netto und Gewinn stimmen jetzt, und eine teilweise verkaufte Auktion bleibt von ihrem Rest getrennt.",
            "Geändert: „Meine Auktionen“ zeigt sechs kompakte Kennzahlen, eine Filterzeile und die Liste, die die Seite füllt und als einziges scrollt. Neue Statusspalte, Zeit bis zur Auszahlung bei Verkäufen und getrennte Datenalter für eigene Auktionen, Marktpreise und Postfach.",
            "Behoben: Die Entzauberungsliste der Taschen bricht nicht mehr ab, wenn der Client die Identität eines Gegenstands nicht liefert.",
            "Geändert: Die in dieser Version ergänzten Texte sind in alle Sprachen des Addons übersetzt.",
        } },
    { version = "0.1.229", date = "2026-12-16",
        en = {
            "New: the finance area is completely redesigned. A header (character, period, valuation, price source, refresh), a collapsible navigation (Overview, Wealth, My auctions, Income, Expenses, Transactions, Export), the page and a status bar. Everything is laid out dynamically from the window size (minimum 850 x 540); size, position and the navigation state are saved.",
            "New: one wealth calculation for every page. Cash, bags, bank, the expected NET value of active auctions, assigned pending proceeds and mailbox gold; gross, fees, deposits and tied-up capital are never added. Unknown values stay unknown and mark the sum as incomplete.",
            "New: \"My auctions\" with filters and a sortable list, plus a separate detail window (movable, scalable, dockable next to the finance window). The actions only open or search; nothing is bought or cancelled automatically.",
            "New: transactions as a large sortable table with filters, income and expense pages with category lists, and a CSV export (5 kinds, semicolon separated, protected against spreadsheet formulas) in the copyable window.",
            "New: the background work of the auction house scan and the price levels shares one time budget per frame (60 % of the frame time, at most 6 ms, less while moving or in combat) instead of a fixed 8 ms; the finance lists are cached and the overview no longer builds the whole history. /fcperf start | stop | report measures the work of ForeverCraft (off by default).",
        },
        de = {
            "Neu: Der Finanzbereich ist komplett neu gestaltet. Kopfzeile (Charakter, Zeitraum, Bewertung, Preisquelle, Aktualisieren), einklappbare Navigation (Übersicht, Vermögen, Meine Auktionen, Einnahmen, Ausgaben, Transaktionen, Export), Seite und Statusleiste. Alles richtet sich nach der Fenstergröße (mindestens 850 x 540); Größe, Position und Navigation werden gespeichert.",
            "Neu: Eine gemeinsame Vermögensberechnung für alle Seiten. Bargeld, Taschen, Bank, erwarteter NETTO-Wert aktiver Auktionen, eindeutig zugeordnete ausstehende Erlöse und Postfachgold; Brutto, Gebühren, Kautionen und gebundenes Kapital werden nie addiert. Unbekanntes bleibt unbekannt und kennzeichnet die Summe als unvollständig.",
            "Neu: \"Meine Auktionen\" mit Filtern und sortierbarer Liste sowie einem eigenen Detailfenster (verschiebbar, skalierbar, neben dem Finanzfenster andockbar). Die Aktionen öffnen oder suchen nur; es wird nichts automatisch gekauft oder abgebrochen.",
            "Neu: Transaktionen als große sortierbare Tabelle mit Filtern, Einnahmen- und Ausgabenseiten mit Kategorienlisten und ein CSV-Export (5 Arten, Semikolon-getrennt, gegen Tabellenkalkulations-Formeln geschützt) im kopierbaren Fenster.",
            "Neu: Die Hintergrundarbeit von Auktionshaus-Scan und Preisstufen teilt sich ein Zeitbudget pro Frame (60 % der Frame-Zeit, höchstens 6 ms, weniger in Bewegung oder im Kampf) statt fester 8 ms; die Finanzlisten werden zwischengespeichert und die Übersicht baut nicht mehr die ganze Historie auf. /fcperf start | stop | report misst die Arbeit von ForeverCraft (standardmäßig aus).",
        } },
    { version = "0.1.228", date = "2026-12-15",
        en = {
            "Fixed: the profession guide no longer plans a recipe that is already grey. The grey value reported by the client is now binding for the recipe scale, the route planner, the progress box and the shopping list, so a route never runs past the point where a recipe stops giving skill points.",
            "New: when a recipe of a started route turns grey (also after a reload or an update), the rest of the route is calculated again from your current skill and you are told which recipe comes next. Crafts already made stay on record; if no confirmed alternative exists you get a hint instead of a grey recipe.",
            "Craft counts that are only an estimate (chance below 100 %) are shown with a \"~\"; a manual craft of a grey recipe is still possible.",
            "New: /forevercraft skilldiag shows the skill route of a profession (skill, thresholds and their sources, planned crafts, validation, next recipes) in a copyable window.",
        },
        de = {
            "Behoben: Der Berufs-Guide plant kein Rezept mehr, das bereits grau ist. Der vom Client gemeldete Grauwert gilt jetzt verbindlich für Fertigkeitsskala, Routenplanung, Fortschrittsbox und Einkaufsliste, damit eine Route nie über den Punkt hinausläuft, an dem ein Rezept keine Skillpunkte mehr gibt.",
            "Neu: Wird ein Rezept einer gestarteten Route grau (auch nach Reload oder Update), wird der Rest der Route ab deinem aktuellen Skill neu berechnet und du erfährst, welches Rezept als Nächstes kommt. Bereits hergestellte Mengen bleiben erhalten; gibt es keine bestätigte Alternative, erscheint ein Hinweis statt eines grauen Rezepts.",
            "Herstellungsmengen, die nur geschätzt sind (Chance unter 100 %), werden mit \"~\" angezeigt; eine bewusst manuelle Herstellung eines grauen Rezepts bleibt möglich.",
            "Neu: /forevercraft skilldiag zeigt die Skillroute eines Berufs (Skill, Schwellen samt Quelle, geplante Herstellungen, Prüfung, nächste Rezepte) in einem kopierbaren Fenster.",
        } },
    { version = "0.1.227", date = "2026-12-15",
        en = {
            "New: price levels. Searches and the full scan now keep the quantity per price, so the cost of buying n pieces runs through the real levels instead of the cheapest price times n. Your own pieces are taken out, a missing quantity is never priced, and every result says how far it can be trusted.",
            "New: real purchase costs are recorded for auction house purchases (commodities and single items) and merchant purchases, only after the client confirmed them. Failed, cancelled or repeated events record nothing, and goods that arrive by mail do not cost a second time.",
            "New: crafting passes costs on. The cost lots of the reagents are used up in order (oldest first) and become the cost of the crafted item; a cost that cannot be assigned clearly stays unknown, never zero.",
            "\"My auctions\": an auction reserves the cost of its items; a sale uses it exactly once, a cancelled or expired auction gives it back. Money really spent and estimates are shown apart, together with today's replacement value.",
            "/fcscan diag: new sections for price levels, purchase tracking, crafting costs, cost lots and cost coverage, with raw example values for the check on the client.",
        },
        de = {
            "Neu: Preisstufen. Suchen und der Vollscan speichern jetzt die Menge je Preis, sodass der Einkauf von n Stück durch die echten Stufen läuft statt günstigster Preis mal n. Eigene Stücke werden herausgerechnet, eine fehlende Menge wird nie bepreist, und jedes Ergebnis nennt seine Verlässlichkeit.",
            "Neu: Tatsächliche Einkaufskosten werden für Auktionshaus-Käufe (Commodities und Einzelgegenstände) und Händlerkäufe erfasst, erst nachdem der Client sie bestätigt hat. Fehlgeschlagene, abgebrochene oder wiederholte Ereignisse buchen nichts, und per Post eintreffende Ware kostet nicht ein zweites Mal.",
            "Neu: Die Herstellung gibt Kosten weiter. Die Kostenlose der Reagenzien werden der Reihe nach (älteste zuerst) verbraucht und werden zu den Kosten des hergestellten Gegenstands; eine nicht eindeutig zuordenbare Kostenbasis bleibt unbekannt, nie null.",
            "\"Meine Auktionen\": Eine Auktion reserviert die Kosten ihrer Gegenstände; ein Verkauf verbraucht sie genau einmal, eine abgebrochene oder abgelaufene Auktion gibt sie zurück. Tatsächlich gezahltes Geld und Schätzungen werden getrennt gezeigt, dazu der heutige Wiederbeschaffungswert.",
            "/fcscan diag: neue Abschnitte für Preisstufen, Einkaufserfassung, Herstellungskosten, Kostenlose und Kostenabdeckung, mit Rohwerten als Beispiel für die Prüfung im Client.",
        } },
    { version = "0.1.226", date = "2026-12-15",
        en = {
            "New: \"My auctions\" in the finances tab: every own auction with quantity, unit price, tied-up capital, gross, cut, net, profit, remaining time and market position, with filters, search, sorting and a detail view. It uses the same data as \"Total assets\".",
            "Remaining times are kept as expiry times and run on after a reload or while the auction house is closed. An expired auction waits for confirmation and is not booked as sold.",
            "Cost basis is never guessed as 0: known, estimated (recipe materials, market price) and unknown costs are told apart, and profit is only shown for the part with a usable cost basis.",
            "Proceeds on their way: delivered or collected money is now subtracted from the pending amount instead of removing it altogether; amounts that cannot be matched are marked as unconfirmed.",
            "/fcscan diag: new section \"My auctions\" with counts, sums, cost bases, events used and a few anonymised sample auctions.",
        },
        de = {
            "Neu: \"Meine Auktionen\" im Finanzen-Tab: jede eigene Auktion mit Menge, Stückpreis, gebundenem Kapital, Brutto, Gebühr, Netto, Gewinn, Restlaufzeit und Marktposition, mit Filtern, Suche, Sortierung und Detailansicht. Sie nutzt dieselben Daten wie das Gesamtvermögen.",
            "Restlaufzeiten werden als Ablaufzeitpunkt gespeichert und laufen nach einem Reload oder bei geschlossenem Auktionshaus weiter. Eine abgelaufene Auktion wartet auf Bestätigung und wird nicht als verkauft gebucht.",
            "Die Kostenbasis wird nie als 0 geraten: bekannte, geschätzte (Rezeptmaterial, Marktpreis) und unbekannte Kosten sind getrennt, und ein Gewinn wird nur für den Teil mit verwertbarer Kostenbasis gezeigt.",
            "Ausstehende Erlöse: zugestelltes oder abgeholtes Geld wird jetzt vom ausstehenden Betrag abgezogen, statt ihn ganz zu entfernen; nicht zuordenbare Beträge sind als unbestätigt markiert.",
            "/fcscan diag: neuer Abschnitt \"Meine Auktionen\" mit Anzahlen, Summen, Kostenbasen, genutzten Ereignissen und einigen anonymisierten Beispielauktionen.",
        } },
    { version = "0.1.225", date = "2026-12-15",
        en = {
            "New: \"Total assets\" in the finances tab: gold, bags, bank, own auctions (gross, cut, net), proceeds on their way and gold in the mailbox, each with its time, source and data quality. Unknown values are shown as unknown, never as zero, and a sale is never counted twice.",
            "Sale invoices are now booked in their parts: sale, auction house cut and returned deposit. The deposit is no longer income; the money total is unchanged. Earlier bookings are not changed.",
            "The measured auction house cut now belongs to the market it was measured in; the cut is rounded down per sale like the client does.",
            "A 5 hour old price no longer wins against a 5 minute old one of a later price source.",
            "/fcscan diag: mailbox shown as the current snapshot (no duplicate invoices), items classified through observed search results, assets section, analysis of entries with incomplete info.",
        },
        de = {
            "Neu: \"Gesamtvermögen\" im Finanzen-Tab: Gold, Taschen, Bank, eigene Auktionen (brutto, Gebühr, netto), ausstehende Verkaufserlöse und Briefkastengold, jeweils mit Stand, Quelle und Datenqualität. Unbekannte Werte erscheinen als unbekannt, nie als null, und ein Verkauf wird nie doppelt gezählt.",
            "Verkaufsrechnungen werden jetzt in ihre Teile gebucht: Verkauf, AH-Gebühr und zurückgezahlte Kaution. Die Kaution ist keine Einnahme mehr; die Geldsumme bleibt gleich. Frühere Buchungen werden nicht verändert.",
            "Die gemessene AH-Gebühr gehört jetzt zu dem Markt, in dem sie gemessen wurde; die Gebühr wird je Verkauf wie im Client abgerundet.",
            "Ein 5 Stunden alter Preis schlägt nicht mehr einen 5 Minuten alten Preis einer späteren Preisquelle.",
            "/fcscan diag: Briefkasten als aktueller Abzug (keine doppelten Rechnungen), Gegenstandsklassen aus beobachteten Suchergebnissen, Vermögensabschnitt, Auswertung unvollständiger Einträge.",
        } },
    { version = "0.1.224", date = "2026-12-14",
        en = {
            "New: /fcscan diag opens an auction house report to copy (what the client delivers at the auction house and the mailbox). It only reads; nothing is bought, posted or collected.",
            "Prices older than 6 hours are no longer used for sales scenarios, and an outdated first price source gives way to a newer one.",
            "Items whose data is not loaded yet are no longer treated as tradeable.",
            "A guessed auction house fee is shown as estimated; /fcscan cut <percent> sets your own.",
            "Prices now count as fresh for 30 minutes (before: 60).",
        },
        de = {
            "Neu: /fcscan diag öffnet einen kopierbaren Auktionshaus-Bericht (was der Client an Auktionshaus und Briefkasten liefert). Er liest nur; nichts wird gekauft, eingestellt oder abgeholt.",
            "Preise älter als 6 Stunden zählen nicht mehr in Verkaufsszenarien, und eine veraltete erste Preisquelle weicht einer neueren.",
            "Gegenstände, deren Daten noch nicht geladen sind, gelten nicht mehr als handelbar.",
            "Eine geschätzte AH-Gebühr ist als Schätzung gekennzeichnet; /fcscan cut <Prozent> legt deine eigene fest.",
            "Preise gelten jetzt 30 Minuten als aktuell (vorher 60).",
        } },
    { version = "0.1.223", date = "2026-12-13",
        en = {
            "Recipe pane: \"Planned quantity\" and the Plan button now share the line of the reagent heading, so reagents and the optional slot sit higher.",
            "A long recipe description uses the full width while the details panel beside it is empty and needs fewer lines.",
            "The skill scale needs less room and fits more often.",
        },
        de = {
            "Rezeptansicht: \"Geplante Menge\" und der Planen-Button stehen jetzt in der Zeile der Reagenzien-Überschrift, dadurch sitzen Reagenzien und optionaler Platz höher.",
            "Eine lange Rezeptbeschreibung nutzt die volle Breite, solange das Details-Feld daneben leer ist, und braucht weniger Zeilen.",
            "Die Fertigkeitsskala braucht weniger Platz und passt öfter hinein.",
        } },
    { version = "0.1.222", date = "2026-12-12",
        en = {
            "Fix: at some resolutions and UI scales the skill scale and everything below it slid further down on every update until it left the professions window.",
            "A long recipe description now drops the skill scale instead of pushing the reagents over the bottom edge.",
            "Windows that do not fit the screen are shown smaller; your chosen scale and size are kept.",
            "Bank & finance, shopping list, offer recipes, crafting log and settings can be resized at the bottom right corner.",
            "The crafting progress box can be dragged directly (unless positions are locked), and switching its module off now really hides it.",
            "Fix: \"Planned crafts\" and the merchant list no longer cover the professions window or its tabs when the window or ForeverCraft is scaled.",
            "New layout report for display problems: /forevercraft diag (copy and attach it to your report).",
        },
        de = {
            "Fehlerbehebung: Bei manchen Auflösungen und UI-Skalierungen rutschten die Fertigkeitsskala und alles darunter bei jeder Aktualisierung weiter nach unten, bis sie das Berufsfenster verließen.",
            "Eine lange Rezeptbeschreibung blendet jetzt die Fertigkeitsskala aus, statt die Reagenzien über den unteren Rand zu schieben.",
            "Fenster, die nicht auf den Bildschirm passen, werden kleiner dargestellt; deine gewählte Skalierung und Größe bleiben erhalten.",
            "Bank & Finanzen, Einkaufsliste, Angebots-Rezepte, Crafting-Protokoll und Einstellungen lassen sich an der rechten unteren Ecke in der Größe ziehen.",
            "Die Crafting-Fortschrittsbox lässt sich direkt ziehen (außer bei gesperrten Positionen), und das Ausschalten ihres Moduls blendet sie jetzt wirklich aus.",
            "Fehlerbehebung: \"Geplante Herstellungen\" und Händlerliste verdecken bei skaliertem Fenster nicht mehr das Berufsfenster oder seine Tabs.",
            "Neuer Layout-Bericht für Darstellungsprobleme: /forevercraft diag (kopieren und der Meldung beilegen).",
        } },
    { version = "0.1.221", date = "2026-12-11",
        en = {
            "Fix: the \"Go to recipe\" button of a planned craft no longer raises the Lua error \"Cannot anchor protected frames to regions\" (UIKit restore). The protected button is anchored to its "
                .. "own row only; the quantity, save and remove controls follow its width. A control the client still refuses after combat stays parked and is tried again with the next layout, instead of stopping the restore of all the others.",
        },
        de = {
            "Fehlerbehebung: Der Button \"Zum Rezept\" einer geplanten Herstellung löst den Lua-Fehler \"Cannot anchor protected frames to regions\" (UIKit, Wiederherstellen) nicht mehr aus. Der "
                .. "geschützte Button ist nur noch an seiner eigenen Zeile verankert; Mengenfeld, Speichern und Entfernen richten sich nach seiner Breite. Ein Steuerelement, das der Client nach dem Kampf noch ablehnt, bleibt geparkt und wird beim nächsten Layout erneut versucht, statt die Wiederherstellung aller anderen abzubrechen.",
        },
    },
    { version = "0.1.220", date = "2026-12-11",
        en = {
            "New settings page \"Windows & layout\": every ForeverCraft window can be moved by dragging, scaled (70-150 %), locked, reset and opened from one list. Positions and scales stay after closing, /reload and relog."
                .. " Windows that follow another window (planned crafts, merchant and auction house list) can be docked or free; dragging frees them, the small lock symbol docks them again. \"/forevercraft layout\" shows all windows as frames to arrange (nothing is started from there).",
            "New settings page \"Modules\": whole features can be switched off. Their events, timers and windows stop completely and the saved data stays; if other modules need one, they are listed first and switched off together after you confirm.",
            "New settings page \"Tooltips\": every line ForeverCraft adds to item tooltips has its own switch, plus a master switch, one switch per category, the heading and a preview. Lines that are off are not even calculated, and no empty heading or blank line appears.",
            "Layout, modules and tooltip choices belong to a profile: shared by the account or, if you like, one per character. Everything stays on as before after the update.",
        },
        de = {
            "Neue Einstellungsseite \"Fenster & Layout\": Jedes ForeverCraft-Fenster lässt sich per Ziehen verschieben, skalieren (70-150 %), sperren, zurücksetzen und aus einer Liste öffnen. Positionen und Skalierungen bleiben nach Schließen, /reload und Neuanmeldung erhalten."
                .. " Fenster, die einem anderen folgen (Geplante Herstellungen, Händler- und Auktionshaus-Liste), können angedockt oder frei sein; Ziehen löst sie, das kleine Schloss-Symbol dockt sie wieder an. \"/forevercraft layout\" zeigt alle Fenster als Rahmen zum Anordnen (von dort wird nichts gestartet).",
            "Neue Einstellungsseite \"Module\": Ganze Funktionen lassen sich ausschalten. Ihre Ereignisse, Timer und Fenster ruhen dann vollständig, die gespeicherten Daten bleiben; braucht ein anderes Modul das ausgeschaltete, wird es vorher aufgelistet und nach deiner Bestätigung mit ausgeschaltet.",
            "Neue Einstellungsseite \"Tooltips\": Jede Zeile, die ForeverCraft in Gegenstands-Tooltips ergänzt, hat einen eigenen Schalter, dazu ein Hauptschalter, ein Schalter je Kategorie, die Überschrift und eine Vorschau. Ausgeschaltete Zeilen werden nicht einmal berechnet, und es erscheint keine leere Überschrift oder Leerzeile.",
            "Layout, Module und Tooltip-Auswahl gehören zu einem Profil: gemeinsam für den Account oder auf Wunsch eines je Charakter. Nach dem Update bleibt alles wie bisher eingeschaltet.",
        } },
    { version = "0.1.219", date = "2026-12-09",
        en = {
            "Window \"Planned crafts\": placed clearly further right, behind the navigation rail of the professions window, with a small gap. It closes with its close button and stays closed; a small button at the edge of the professions window opens it again.",
            "Crafting: the game's cast bar is hidden during a series and replaced by ForeverCraft's progress box (the same as in the guides); other spells keep their bar.",
        },
        de = {
            "Fenster \"Geplante Herstellungen\": sitzt deutlich weiter rechts, hinter der Navigationsleiste des Berufsfensters, mit etwas Abstand. Es lässt sich mit der Schließen-Schaltfläche schließen und bleibt dann zu; eine kleine Schaltfläche am Rand des Berufsfensters öffnet es wieder.",
            "Herstellen: Die Castbar des Spiels wird während einer Serie ausgeblendet und durch die Fortschrittsbox von ForeverCraft ersetzt (dieselbe wie in den Guides); andere Zauber behalten ihre Leiste.",
        } },
    { version = "0.1.218", date = "2026-12-09",
        en = {
            "Recipe page: the extra order box below the recipe details is gone. Crafting is done only with the professions window's usual buttons (Create All, quantity, Create). When you come from the shopping list or the companion window, the open quantity is taken into the quantity box, limited to what can be crafted now; "
                .. "confirmed crafts are still counted to the plan.",
        },
        de = {
            "Rezeptseite: Der zusätzliche Auftragskasten unter den Rezeptdetails entfällt. Hergestellt wird nur mit den gewohnten Schaltflächen des Berufsfensters (Alle erstellen, Menge, Erstellen). Kommst du aus der Einkaufsliste oder dem Begleitfenster, wird die offene Menge ins Mengenfeld übernommen, begrenzt auf die aktuell herstellbare Menge; "
                .. "bestätigte Herstellungen werden weiterhin der Planung angerechnet.",
        } },
    { version = "0.1.217", date = "2026-12-09",
        en = {
            "Planning no longer jumps to the shopping list: \"Plan\" adds the recipe to the existing plan and keeps the open profession, the selected recipe, the scroll position, search, filters and open categories. The button confirms with \"Planned\" for a moment.",
            "Shopping and farming list, crafts: a new \"Go to recipe\" button between the quantity controls and the remove button opens the profession, selects the recipe and shows its details; the open quantity is taken from the plan. Crafting stays with the existing craft buttons.",
            "New companion window \"Planned crafts\" at the right edge of the professions window: the open entries of the open profession with item icon and tooltip, quality colour, made/planned, open quantity, material state, cooldown or missing requirement and a \"Go to recipe\" button. " ..
            "It follows the plan, the bags and confirmed crafts, hides itself when nothing is open, scrolls when long, stays on screen and can be folded with the small button at its top right.",
        },
        de = {
            "Das Einplanen springt nicht mehr zur Einkaufsliste: \"Planen\" fügt das Rezept der bestehenden Planung hinzu und behält den geöffneten Beruf, das gewählte Rezept, die Scrollposition, Suche, Filter und geöffnete Kategorien. Die Schaltfläche bestätigt kurz mit \"Eingeplant\".",
            "Einkaufs- und Farmliste, Herstellungen: Eine neue Schaltfläche \"Zum Rezept\" zwischen den Mengensteuerungen und dem Entfernen-Button öffnet den Beruf, wählt das Rezept aus und zeigt dessen Details; die offene Menge kommt aus der Planung. Hergestellt wird weiter mit den vorhandenen Herstellen-Schaltflächen.",
            "Neues Begleitfenster \"Geplante Herstellungen\" rechts am Berufsfenster: die offenen Einträge des geöffneten Berufs mit Gegenstandsicon und Tooltip, Qualitätsfarbe, hergestellt/geplant, offener Menge, Materialstatus, Abklingzeit oder fehlender Voraussetzung und einer Schaltfläche \"Zum Rezept\". " ..
            "Es folgt der Planung, den Taschen und bestätigten Herstellungen, blendet sich aus, wenn nichts offen ist, scrollt bei vielen Einträgen, bleibt im sichtbaren Bereich und lässt sich über die kleine Schaltfläche oben rechts ein- und ausklappen.",
        } },
    { version = "0.1.216", date = "2026-12-08",
        en = {
            "Shopping and farming list: the material table, the column heads and the button labels are visible again. A call of a text function the client does not have stopped the list while it was built (after the title, before the buttons and rows).",
        },
        de = {
            "Einkaufs- und Farmliste: Materialtabelle, Spaltenköpfe und Schaltflächenbeschriftungen werden wieder angezeigt. Der Aufruf einer Textfunktion, die der Client nicht hat, hat den Aufbau der Liste angehalten (nach dem Titel, vor Schaltflächen und Zeilen).",
        } },
    { version = "0.1.215", date = "2026-12-08",
        en = {
            "Shopping and farming list, bottom bar: icon and text of every button are one group centred in the button with a 5 pixel gap (the text field used to span the whole button, which pushed the text away from the icon); the button widths follow their content, all three have the same height and padding; the disabled bank button stays readable.",
            "Shopping and farming list, header: the name is shown once, as the page heading in the content area, no longer a second time next to the arrows; back, forward, settings and close sit on the middle line of the title bar.",
        },
        de = {
            "Einkaufs- und Farmliste, Fußleiste: Icon und Text jeder Schaltfläche bilden eine in der Schaltfläche zentrierte Gruppe mit 5 Pixel Abstand (das Textfeld überspannte bisher die ganze Schaltfläche und schob den Text vom Icon weg); die Breiten richten sich nach dem Inhalt, alle drei haben dieselbe Höhe und denselben Innenabstand; die deaktivierte Bank-Schaltfläche bleibt lesbar.",
            "Einkaufs- und Farmliste, Header: Der Name steht einmal als Seitenüberschrift im Inhaltsbereich und nicht mehr zusätzlich neben den Pfeilen; Zurück, Vor, Einstellungen und Schließen liegen auf der Mittellinie der Titelleiste.",
        } },
    { version = "0.1.214", date = "2026-12-08",
        en = {
            "Header: the settings and close buttons are now both 20 x 20 (too big before) on one line at the top right, with the same hit area; the back and forward arrows are 24 with more space to the name and the path.",
            "Action bar of the shopping list: the bank button is anchored to the exact centre of the bar and stays there when texts change later; the outer buttons are equally wide; disabled buttons are no longer darkened twice.",
            "New /fcgeom command: prints the real sizes, anchors, icon and text positions of the header and action buttons for checking in the game.",
        },
        de = {
            "Header: Einstellungen und Schließen sind jetzt beide 20 × 20 (vorher zu groß) auf einer Linie oben rechts, mit derselben Trefferfläche; die Zurück-/Vorwärts-Pfeile sind 24 groß mit mehr Abstand zu Namen und Pfad.",
            "Aktionsleiste der Einkaufsliste: Die Bank-Schaltfläche ist exakt an der Mitte der Leiste verankert und bleibt dort, auch wenn Texte später geändert werden; die äußeren Schaltflächen sind gleich breit; deaktivierte Schaltflächen werden nicht mehr doppelt abgedunkelt.",
            "Neuer Befehl /fcgeom: gibt die tatsächlichen Größen, Anker, Icon- und Textpositionen der Header- und Aktionsschaltflächen zur Prüfung im Spiel aus.",
        } },
    { version = "0.1.213", date = "2026-12-08",
        en = {
            "Buttons: one size standard for the whole addon - action buttons 28, compact 22, header buttons 24, navigation arrows 20, small icon buttons 22, button icons 16, 12 inner padding. Icon and text sit as one block centred in the button and widen it for longer translations.",
            "Action bar of the shopping and farming list: 46 high, all three buttons 28 high on one middle line, the bank action exactly centred, 12 from the side edges; short actions share a minimum width.",
            "Header: logo, name, back/forward arrows and path share one middle line with the settings and close buttons; the settings button takes the hit area of the close button.",
        },
        de = {
            "Schaltflächen: ein Größenstandard für das ganze Addon – Aktionsschaltflächen 28, kompakt 22, Header-Schaltflächen 24, Navigationspfeile 20, kleine Icon-Schaltflächen 22, Button-Icons 16, 12 Innenabstand. Icon und Text bilden einen zentrierten Block und weiten die Schaltfläche bei längeren Übersetzungen.",
            "Aktionsleiste der Einkaufs- und Farmliste: 46 hoch, alle drei Schaltflächen 28 hoch auf einer Mittelachse, die Bankaktion exakt zentriert, 12 Abstand zu den Seitenkanten; kurze Aktionen teilen eine Mindestbreite.",
            "Header: Logo, Name, Zurück/Vorwärts-Pfeile und Pfad liegen auf einer Mittelachse mit Einstellungen und Schließen; die Einstellungsschaltfläche übernimmt die Trefferfläche der Schließen-Schaltfläche.",
        } },
    { version = "0.1.212", date = "2026-12-08",
        en = {
            "Tabs of the shopping and farming list: one tab strip (native tabs) for all three views, one column head over materials, crafts and recipes, and rows of one height with the same controls. Materials show the cost as a clear state (price, none, in bank, no price) and a highlight on hover.",
            "Crafts: each craft shows whether it can be made now (materials, learned recipe, skill level) and a summary like \"1 planned recipe · 3 open crafts\". Recipes lists only recipes your plans still need and you have not learned; otherwise it says that no further recipes are needed.",
            "Profession overview: fixed columns with a column head, half-transparent row surfaces over the picture, and the other professions in the same table layout. The gear button and the close button of every ForeverCraft window now share one size and spacing.",
        },
        de = {
            "Reiter der Einkaufs- und Farmliste: eine Reiterleiste (native Reiter) für alle drei Ansichten, ein Spaltenkopf über Materialien, Herstellungen und Rezepten sowie Zeilen gleicher Höhe mit denselben Steuerelementen. Materialien zeigen die Kosten als klaren Zustand (Preis, Keine, Auf der Bank, kein Preis) und heben die Zeile beim Überfahren hervor.",
            "Herstellungen: Jede Herstellung zeigt, ob sie jetzt möglich ist (Materialien, erlerntes Rezept, Fertigkeit), und eine Zusammenfassung wie „1 geplantes Rezept · 3 offene Herstellungen“. Rezepte listet nur Rezepte, die deine Planungen noch brauchen und die du nicht erlernt hast; sonst steht dort, dass keine weiteren Rezepte benötigt werden.",
            "Berufsübersicht: feste Spalten mit Spaltenkopf, halbtransparente Zeilenflächen über dem Bild und die weiteren Berufe im gleichen Tabellenlayout. Zahnrad- und Schließen-Knopf aller ForeverCraft-Fenster haben jetzt dieselbe Größe und denselben Abstand.",
        } },
    { version = "0.1.211", date = "2026-12-08",
        en = {
            "Shopping and farming list: the materials, planned crafts and recipes are visible again. The client refused to place the rows that hold a craft button, which stopped the list after its first heading; the rows are now placed first and their buttons attached afterwards.",
            "The profession headings of the crafts view use the game's own category bar (dark brown, gold name, collapse symbol at the right edge) with the profession icon.",
        },
        de = {
            "Einkaufs- und Farmliste: Materialien, geplante Herstellungen und Rezepte werden wieder angezeigt. Der Client hat sich geweigert, die Zeilen mit einem Herstellen-Knopf zu platzieren, wodurch die Liste nach der ersten Überschrift abbrach; die Zeilen werden jetzt zuerst platziert und ihre Knöpfe danach angehängt.",
            "Die Berufsüberschriften der Herstellungsansicht nutzen die native Kategorieleiste des Spiels (dunkelbraun, goldener Name, Auf-/Zuklappsymbol am rechten Rand) mit dem Berufsicon.",
        } },
    { version = "0.1.210", date = "2026-12-07",
        en = {
            "Profession overview: a secondary profession you have not learned yet keeps its picture, but desaturated under a half-transparent dark grey veil; name, hint text and frame keep their colours. When you learn it, the tile shows the coloured picture again on the next refresh.",
        },
        de = {
            "Berufsübersicht: Ein noch nicht erlernter Nebenberuf behält sein Bild, aber entsättigt unter einem halbtransparenten dunkelgrauen Schleier; Name, Hinweistext und Rahmen behalten ihre Farben. Sobald er erlernt ist, zeigt die Kachel beim nächsten Aktualisieren wieder das farbige Bild.",
        } },
    { version = "0.1.209", date = "2026-12-07",
        en = {
            "Profession overview: a secondary profession you have not learned yet shows a solid dark grey surface (#202020) instead of its picture; name, hint text and frame stay visible. As soon as you learn it, its tile switches to the profession picture on the next refresh.",
        },
        de = {
            "Berufsübersicht: Ein noch nicht erlernter Nebenberuf zeigt statt seines Bildes eine deckende dunkelgraue Fläche (#202020); Name, Hinweistext und Rahmen bleiben sichtbar. Sobald er erlernt ist, wechselt seine Kachel beim nächsten Aktualisieren auf das Berufsmotiv.",
        } },
    { version = "0.1.208", date = "2026-12-07",
        en = {
            "Stronger contrast: a flat black layer lies over the picture and below all text, icons and bars - 50 % for the guides overview and the main profession tiles, 60 % for the secondary tiles, so the Fishing hint reads at once.",
            "Shopping list: the column titles (Item, Need, Bags, Bank, Missing, Cost) sit on one continuous dark brown head bar with a bronze lower edge and warm gold text, also when the list is empty.",
        },
        de = {
            "Stärkerer Kontrast: Eine schwarze Fläche liegt über dem Bild und unter allen Texten, Icons und Balken - 50 % bei der Guide-Übersicht und den Hauptberufskacheln, 60 % bei den Nebenberufskacheln, damit der Angeln-Hinweis sofort lesbar ist.",
            "Einkaufsliste: Die Spaltentitel (Gegenstand, Bedarf, Taschen, Bank, Fehlt, Kosten) stehen auf einer durchgehenden dunkelbraunen Kopfzeile mit bronzefarbener Unterkante und warmgoldener Schrift, auch bei leerer Liste.",
        } },
    { version = "0.1.207", date = "2026-12-07",
        en = {
            "Calmer backgrounds: the guides overview picture is 30 % dimmer, the main profession tiles 25 % and the secondary tiles 40 % (picture only - text, bars and buttons keep their brightness); the secondary tiles also get a stronger veil behind their text. The recipe detail keeps its approved look.",
            "Shopping list: tabs, summary, column heads and rows each have their own row, every row anchored to the one above, so the summary no longer lies under the tabs.",
        },
        de = {
            "Ruhigere Hintergründe: Das Bild der Guide-Übersicht ist 30 % dunkler, die Hauptberufskacheln 25 % und die Nebenberufskacheln 40 % (nur das Bild - Text, Balken und Schaltflächen behalten ihre Helligkeit); die Nebenberufskacheln erhalten zusätzlich eine stärkere Abdunklung hinter dem Text. Das Rezeptdetail behält seine abgenommene Darstellung.",
            "Einkaufsliste: Reiter, Zusammenfassung, Tabellenkopf und Zeilen haben je eine eigene Zeile, jede am Ende der darüberliegenden verankert; die Zusammenfassung liegt nicht mehr unter den Reitern.",
        } },
    { version = "0.1.206", date = "2026-12-07",
        en = {
            "All profession pictures are integrated: wide scenes for the nine main professions, square scenes for recipe details, guide pages and the three secondary professions, through the same register and the approved scene profile.",
            "New module scenes for the guides, level route, shopping list, merchant and auction panel, bank, finance, disenchanting, offers, fishing log and settings; the older small motifs are removed.",
        },
        de = {
            "Alle Berufsbilder sind integriert: breite Szenen für die neun Hauptberufe, quadratische Szenen für Rezeptdetails, Guide-Seiten und die drei Nebenberufe, über dasselbe Register und das abgenommene Szenenprofil.",
            "Neue Modulszenen für Guides, Levelroute, Einkaufsliste, Händler- und Auktionshaus-Panel, Bank, Finanzen, Entzauberung, Angebote, Angelprotokoll und Einstellungen; die älteren kleinen Motive sind entfernt.",
        } },
    { version = "0.1.205", date = "2026-12-07",
        en = {
            "Profession standard: the approved Alchemy tile, recipe detail and crafting log are the reference for all twelve professions; every profession resolves its scenes by skill line id through the same register, so new profession pictures only need a file and a register entry.",
            "Fix for profession changes: when a profession without a scene follows one with a scene, the previous scene's base, veil and frame ring no longer stay visible; the level route drops Blizzard's stand-in atlas as soon as its scene exists.",
        },
        de = {
            "Berufsstandard: Die abgenommene Alchimie-Kachel, das Rezeptdetail und das Handwerkslog sind die Referenz für alle zwölf Berufe; jeder Beruf löst seine Szenen über die Skilllinien-ID aus demselben Register auf, neue Berufsbilder brauchen nur eine Datei und einen Registereintrag.",
            "Korrektur beim Berufswechsel: Folgt auf einen Beruf mit Szene einer ohne, bleiben Grundfläche, Abdunklung und Rahmenring der vorherigen Szene nicht mehr sichtbar; die Levelroute lässt Blizzards Ersatz-Atlas weg, sobald ihre Szene vorhanden ist.",
        } },
    { version = "0.1.204", date = "2026-12-07",
        en = {
            "Frame corners: the four corner pieces of the native frame ring are cut larger (14 units) than its edges (7), so the rounded inner corner is drawn completely and the scene's square corner no longer cuts into it. Scene size, position and coordinates are unchanged.",
        },
        de = {
            "Rahmenecken: Die vier Eckstücke des nativen Rahmenrings werden größer geschnitten (14 Einheiten) als seine Kanten (7), sodass die runde Innenecke vollständig gezeichnet wird und die eckige Szenenecke sie nicht mehr anschneidet. Größe, Position und Koordinaten der Szene sind unverändert.",
        } },
    { version = "0.1.203", date = "2026-12-07",
        en = {
            "Dark band between frame and scene (Alchemy tile, crafting log): the frame ring was cut 12 units deep, but the native trim is only about 7 units thick, so the ring's own dark interior stayed as a band. The ring and the scene start now share one central value of 7 units.",
        },
        de = {
            "Dunkler Streifen zwischen Rahmen und Szene (Alchimie-Kachel, Handwerkslog): Der Rahmenring wurde 12 Einheiten tief geschnitten, der native Rahmen ist aber nur etwa 7 Einheiten dick, sodass das dunkle Innere des Rings als Streifen stehen blieb. Ring und Szenenbeginn teilen sich jetzt einen zentralen Wert von 7 Einheiten.",
        } },
    { version = "0.1.202", date = "2026-12-07",
        en = {
            "Fixed: the Alchemy scene and the crafting log background were almost invisible. The picture-shaped mask and the zero inset of the last version are withdrawn; the proven scene geometry (inside the frame ring) is back.",
            "The crafting log now takes its top and bottom edge from the same outer edges as the profession tiles (no extra offsets).",
        },
        de = {
            "Behoben: Die Alchimie-Szene und der Handwerkslog-Hintergrund waren fast unsichtbar. Die Maske aus dem Kachelumriss und der Innenabstand 0 der letzten Version sind zurückgenommen; die bewährte Szenengeometrie (innerhalb des Rahmenrings) ist wieder da.",
            "Das Handwerkslog nimmt Ober- und Unterkante jetzt von denselben äußeren Kanten wie die Berufskacheln (keine zusätzlichen Versätze).",
        } },
    { version = "0.1.201", date = "2026-12-07",
        en = {
            "Scene backgrounds: an attempt at flush edges (picture-shaped mask, no inset) made the scenes nearly invisible; it was withdrawn in 0.1.202.",
        },
        de = {
            "Szenenhintergründe: Ein Versuch bündiger Kanten (Maske aus dem Kachelumriss, kein Innenabstand) machte die Szenen fast unsichtbar; er wurde in 0.1.202 zurückgenommen.",
        } },
    { version = "0.1.200", date = "2026-12-07",
        en = {
            "Scenes are now clipped to the exact shape of their tile: a mask built from the tile picture's own outline keeps the picture, its base and the veil inside the rounded corners, with the frame ring drawn above (profession tiles and the crafting log).",
            "New icons for the two offer actions: hammer and quill for configuring, two gold coins for offering your crafts.",
        },
        de = {
            "Szenen werden jetzt exakt auf die Form ihrer Kachel begrenzt: eine Maske aus dem Umriss des Kachelbilds hält Bild, Grundfläche und Abdunklung innerhalb der runden Ecken, der Rahmenring liegt darüber (Berufskacheln und Handwerkslog).",
            "Neue Icons für die beiden Angebotsaktionen: Hammer und Feder zum Konfigurieren, zwei Goldmünzen zum Anbieten.",
        } },
    { version = "0.1.199", date = "2026-12-07",
        en = {
            "Profession tiles with a full-bleed scene keep their native frame: the outer ring of the tile's own picture is redrawn above the scene (one central mechanism for every profession, no special case).",
            "The crafting log uses the same ring as the secondary-profession tiles, so it looks like an equal box of the overview.",
            "The two large offer buttons are taller (50), with a continuous gold frame, a slightly lighter dark-brown face, icon 32, 12 padding, 10 between icon and text and 8 between the buttons.",
        },
        de = {
            "Berufskacheln mit flächiger Szene behalten ihren nativen Rahmen: der äußere Ring des eigenen Kachelbilds wird über der Szene neu gezeichnet (ein zentraler Mechanismus für jeden Beruf, keine Sonderlösung).",
            "Das Handwerkslog nutzt denselben Ring wie die Nebenberufskacheln und wirkt dadurch als gleichwertige Box der Übersicht.",
            "Die beiden großen Angebotsbuttons sind höher (50), mit durchgehendem goldenem Rahmen, etwas hellerem dunkelbraunem Grund, Icon 32, Innenabstand 12, 10 zwischen Icon und Text und 8 zwischen den Buttons.",
        } },
    { version = "0.1.198", date = "2026-12-07",
        en = {
            "Central typography (ten font roles) and one spacing model; the crafting log uses them: heading and period as a head group, left-aligned statistics, calmer veil so the scene shows in the free middle.",
            "Both large offer buttons are one dark component (dialog panel, bronze edge, auction-house highlight) with identical size, icon, fonts and text block; they no longer use the red action frame.",
            "Quantity row in the recipe details: label, minus/plus, amount, info icon and Plan button share one row of control height with larger hit areas.",
            "Scene profiles (wide tile, tall tile, recipe detail, page, information, decorative, crafting log) define focus, crop, frame inset and veil in one place.",
        },
        de = {
            "Zentrale Typografie (zehn Schriftrollen) und ein Abstandsmodell; das Handwerkslog nutzt sie: Überschrift und Zeitraum als Kopfgruppe, linksbündige Statistiken, ruhigere Abdunklung, damit die Szene in der freien Mitte sichtbar bleibt.",
            "Beide großen Angebotsbuttons sind eine dunkle Komponente (Dialogfläche, Bronzerand, Auktionshaus-Hervorhebung) mit identischer Größe, Icon, Schrift und Textblock; sie nutzen den roten Aktionsrahmen nicht mehr.",
            "Mengenzeile im Rezeptdetail: Beschriftung, Minus/Plus, Menge, Info-Icon und Planen-Schaltfläche liegen in einer Zeile von Controlhöhe mit größeren Trefferflächen.",
            "Szenenprofile (breite Kachel, hohe Kachel, Rezeptdetail, Seite, Information, dekorativ, Handwerkslog) legen Fokus, Beschnitt, Rahmenabstand und Abdunklung an einer Stelle fest.",
        } },
    { version = "0.1.197", date = "2026-12-07",
        en = {
            "GUI foundation: central spacing and size values; every button snaps to three size classes (normal, compact, large), so a window can no longer shrink or stretch it; the gear and close button form one header unit.",
            "Scenes keep their frame: dark base, picture, content veil by information density (decorative, content, dense) and the native inset frame on top; the crafting log column has its own frame and a calm, left-aligned layout with fixed offer buttons at the bottom.",
            "Both large offer buttons come from one component (same size, icon and fonts); the shopping list uses native tabs.",
        },
        de = {
            "GUI-Fundament: zentrale Abstände und Größen; jede Schaltfläche rastet auf drei Größenklassen ein (normal, kompakt, groß), ein Fenster kann sie nicht mehr verkleinern oder strecken; Zahnrad und Schließen bilden eine Kopfeinheit.",
            "Szenen behalten ihren Rahmen: dunkle Basis, Bild, Abdunklung nach Informationsdichte (dekorativ, Inhalt, dicht) und darüber der native Rahmen; die Handwerkslog-Spalte hat einen eigenen Rahmen und einen ruhigen, linksbündigen Aufbau mit festen Angebotsbuttons unten.",
            "Beide großen Angebotsbuttons stammen aus einer Komponente (gleiche Größe, gleiches Icon, gleiche Schrift); die Einkaufsliste nutzt native Reiter.",
        } },
    { version = "0.1.196", date = "2026-12-07",
        en = {
            "Buttons now use the game's own button frame (hover, pressed and disabled states are the client's); the custom brass skin is gone. Primary actions have white lettering, critical ones red lettering with an icon.",
            "First painted full-bleed scenes: Alchemy (wide profession card, recipe details and guide page) and the crafting log column fill their whole area with the picture instead of a small motif.",
            "The two offer buttons are built on the same native frame.",
        },
        de = {
            "Schaltflächen nutzen jetzt den originalen Button-Rahmen des Spiels (Hover-, Gedrückt- und Deaktiviert-Zustand stammen vom Client); der eigene Messing-Skin entfällt. Primäre Aktionen haben weiße, kritische rote Schrift mit Icon.",
            "Erste gemalte Vollflächen-Szenen: Alchimie (breite Berufskachel, Rezeptdetail und Guide-Seite) und die Handwerkslog-Spalte füllen ihre gesamte Fläche mit dem Bild statt mit einem kleinen Motiv.",
            "Die beiden Angebotsbuttons basieren auf demselben nativen Rahmen.",
        } },
    { version = "0.1.195", date = "2026-12-07",
        en = {
            "Painted artwork for all twelve professions and the windows (replaces the vector backgrounds): small motifs in their original size, shown in free room only and never enlarged.",
            "The two offer buttons now use the same brass button frame as all other buttons.",
            "Settings: long category names and the detected class line are no longer cut off; the finance key figures wrap instead of being truncated, as do the money lines of the character list.",
        },
        de = {
            "Gemalte Grafiken für alle zwölf Berufe und die Fenster (ersetzen die Vektor-Hintergründe): kleine Motive in Originalgröße, nur in freien Flächen und nie vergrößert.",
            "Die beiden Angebotsbuttons nutzen jetzt denselben Messingrahmen wie alle anderen Schaltflächen.",
            "Einstellungen: Lange Kategorienamen und die erkannte Klassenzeile werden nicht mehr abgeschnitten; die Finanz-Kennzahlen und die Geldzeilen der Charakterliste brechen um statt zu kürzen.",
        } },
    { version = "0.1.194", date = "2026-12-07",
        en = {
            "One logo: every ForeverCraft window and every view of the professions window shows the round ForeverCraft logo of the overview; module and profession icons no longer replace it.",
            "The profession guides show their title once; the route view keeps only its own profession heading.",
            "New artwork, drawn for the final sizes: small motifs placed only in free room (bottom right, never behind tables, charts or figures), the twelve professions on the overview cards and in the recipe details.",
            "Readable empty lists, gold column headings in the shopping list, taller buttons (Plan, Open, Profession guide) and the new bag icon for the shopping list.",
        },
        de = {
            "Ein Logo: Jedes ForeverCraft-Fenster und jede Ansicht des Berufsfensters zeigt das runde ForeverCraft-Logo der Übersicht; Modul- und Berufssymbole ersetzen es nicht mehr.",
            "Die Berufs-Guides zeigen ihren Titel nur noch einmal; die Routenansicht behält nur ihre eigene Berufsüberschrift.",
            "Neue Grafiken in Zielgröße: kleine Motive nur in freien Flächen (unten rechts, nie hinter Tabellen, Diagrammen oder Kennzahlen), die zwölf Berufe auf den Übersichtskarten und in den Rezeptdetails.",
            "Lesbare Hinweise bei leeren Listen, goldene Spaltenüberschriften in der Einkaufsliste, höhere Schaltflächen (Planen, Öffnen, Berufs-Guide) und das neue Taschen-Symbol der Einkaufsliste.",
        } },
    { version = "0.1.193", date = "2026-12-07",
        en = {
            "Headers: the round header area shows the ForeverCraft logo in every window; the small icon in front of the name is gone. Module icons appear only in the context band and the navigation.",
            "Backgrounds are visible now: bank, finance, crafting log and the profession rows no longer hide behind opaque panels, and the pictures are brighter; the guide dashboard shows the crafting book.",
            "New button design: brass frame with bevelled corners and one image per state, as a nine-slice that never distorts; primary, secondary and critical stay distinguishable.",
            "The open-guide, mini guide and disenchanting icons are used consistently; all module icons are listed in one place.",
        },
        de = {
            "Header: Der runde Headerbereich zeigt in jedem Fenster das ForeverCraft-Logo; das kleine Symbol vor dem Namen entfällt. Modulsymbole erscheinen nur im Kontextbereich und in der Navigation.",
            "Hintergründe sind jetzt sichtbar: Bank, Finanzen, Handwerkslog und die Berufszeilen verschwinden nicht mehr hinter deckenden Flächen, die Bilder sind heller; das Guide-Dashboard zeigt das Handwerksbuch.",
            "Neues Schaltflächendesign: Messingrahmen mit abgeschrägten Ecken und je einem Bild pro Zustand, als 9-Slice ohne Verzerrung; primär, sekundär und kritisch bleiben unterscheidbar.",
            "Die Symbole für Guide öffnen, Mini-Guide und Entzauberung werden einheitlich genutzt; alle Modulsymbole sind an einer Stelle verzeichnet.",
        } },
    { version = "0.1.192", date = "2026-12-07",
        en = {
            "Final artwork: backgrounds for the guides, level route, shopping list, bank, finance, disenchanting, offers, fishing log, mini guide, settings and auction house, and for all twelve professions.",
            "New icons for overview, shopping list, bank, finance, offers and mini guide; the ForeverCraft logo stays.",
            "The pictures sit behind all texts and controls, keep their proportions and are kept dim so tables stay readable.",
        },
        de = {
            "Finale Grafiken: Hintergründe für Guides, Levelroute, Einkaufsliste, Bank, Finanzen, Entzauberung, Angebote, Angelprotokoll, Mini-Guide, Einstellungen und Auktionshaus sowie für alle zwölf Berufe.",
            "Neue Symbole für Übersicht, Einkaufsliste, Bank, Finanzen, Angebote und Mini-Guide; das ForeverCraft-Logo bleibt.",
            "Die Bilder liegen hinter allen Texten und Bedienelementen, behalten ihre Proportionen und sind gedämpft, damit Tabellen lesbar bleiben.",
        } },
    { version = "0.1.191", date = "2026-12-07",
        en = {
            "Profession guide routes: fixed columns for skill range, icon, recipe and actions; long names shrink instead of being cut off; finished steps stay readable and offer no actions.",
            "Every button grows with its text in all windows, so no label is truncated in any language.",
            "Settings: search also finds dropdowns and buttons; every control has a tooltip, including the character scope.",
            "Translations for French, Spanish, Portuguese, Russian, Korean and Traditional Chinese added for all new texts, including this change log.",
        },
        de = {
            "Berufsguide-Routen: feste Spalten für Skillbereich, Symbol, Rezept und Aktionen; lange Namen werden verkleinert statt abgeschnitten; erledigte Schritte bleiben lesbar und bieten keine Aktionen.",
            "Jede Schaltfläche wächst in allen Fenstern mit ihrem Text, damit in keiner Sprache eine Beschriftung abgeschnitten wird.",
            "Einstellungen: Die Suche findet auch Dropdowns und Schaltflächen; jedes Bedienelement hat einen Tooltip, auch mit Charakter-Geltungsbereich.",
            "Übersetzungen für Französisch, Spanisch, Portugiesisch, Russisch, Koreanisch und Traditionelles Chinesisch für alle neuen Texte inklusive dieses Changelogs.",
        } },
    { version = "0.1.190", date = "2026-12-07",
        en = {
            "New button design: dark leather, bronze frame, raised look, golden hover and a visibly pressed state; three kinds (primary, secondary, critical).",
            "Settings rebuilt as forms: labels left, controls right (check boxes, dropdowns, a stepped slider, key binding), heights follow the text.",
            "Every setting has a tooltip; every page has a description; categories have icons; the search has a magnifier and a clear button.",
            "Introduction, About and Changelog pages rewritten; the Introduction button no longer covers the text.",
            "Shopping list: one action bar (clear, take materials, done) with reasons shown for unavailable actions.",
        },
        de = {
            "Neues Schaltflächendesign: dunkles Leder, Bronzerahmen, plastische Wirkung, goldener Mouseover und deutlich gedrückter Zustand; drei Arten (primär, sekundär, kritisch).",
            "Einstellungen als Formulare: Beschriftung links, Bedienelement rechts (Kontrollkästchen, Dropdowns, gestufter Schieberegler, Tastenbelegung), Höhen folgen dem Text.",
            "Jede Einstellung hat einen Tooltip, jede Seite eine Beschreibung, Kategorien haben Icons, die Suche hat Lupe und Löschen-Schaltfläche.",
            "Seiten Einführung, Über und Changelog neu aufgebaut; die Einführungs-Schaltfläche verdeckt den Text nicht mehr.",
            "Einkaufsliste: eine Aktionsleiste (Leeren, Materialien entnehmen, Fertig) mit Begründung für nicht verfügbare Aktionen.",
        } },
    { version = "0.1.188",
        en = {
            "Disenchant history: every disenchant is booked as soon as the cast succeeded; the loot is added to the same entry when it arrives.",
            "History entries are saved and survive /reload.",
        },
        de = {
            "Entzauberungsverlauf: Jedes Entzaubern wird gebucht, sobald der Zauber gelungen ist; die Beute wird demselben Eintrag hinzugefügt.",
            "Verlaufseinträge werden gespeichert und bleiben nach /reload erhalten.",
        } },
    { version = "0.1.187",
        en = {
            "No more wait after the first disenchant: the next item is on as soon as the cast ends.",
            "The footer names what is still open; /fcdetime shows the measured steps.",
        },
        de = {
            "Keine Wartezeit mehr nach dem ersten Entzaubern: Der nächste Gegenstand ist dran, sobald der Zauber endet.",
            "Die Fußzeile nennt, was noch offen ist; /fcdetime zeigt die gemessenen Schritte.",
        } },
    { version = "0.1.186",
        en = {
            "Disenchanting in the main window with one button; safety checks at every click.",
            "Settings rebuilt with search, categories and per-page defaults; skippable introduction with first-time price source setup.",
            "Layout fixes in Equipment settings and in the Disenchant tab.",
        },
        de = {
            "Entzaubern im Hauptfenster mit einer Schaltfläche; Sicherheitsprüfungen bei jedem Klick.",
            "Einstellungen mit Suche, Kategorien und Standardwerten pro Seite; überspringbare Einführung mit Ersteinrichtung der Preisquelle.",
            "Layoutkorrekturen in den Ausrüstungseinstellungen und im Entzauberungs-Tab.",
        } },
}
-- luacheck: pop
