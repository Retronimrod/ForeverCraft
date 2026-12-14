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

