ForeverCraft 0.1.219 – WoW Forever

Installation
Den Ordner ForeverCraft aus der ZIP in Interface/AddOns deiner
WoW-Forever-Installation entpacken. Danach einloggen oder /reload eingeben.
Die Einstellungen erreichst du über das Zahnrad im Berufsfenster oder /forevercraft.
Dort kannst du die Anzeige und die Einkaufslisten einstellen und Auctionator
als bevorzugte Preisquelle wählen. Änderungen werden sofort gespeichert.

Handwerk anbieten
„Handwerk anbieten“ darunter postet das gespeicherte Angebot (aktives Profil) mit einem
Klick im eingestellten Kanal; der Untertitel zeigt Bereitschaft, Wartezeit oder einen
fehlenden Handelschat. Rechtsklick: Profil wechseln, Vorschau, konfigurieren.
Unten im Handwerkslog der Berufsübersicht öffnet „Angebot konfigurieren“ ein Fenster,
in dem du deine Berufe und besondere Rezepte für den Handelschat zusammenstellst:
Konditionen (gemeinsam oder pro Beruf, auch mit fester Vergütung in Gold, Silber
und Kupfer), Vorlage, Sprache der Nachricht und Kanal. Die Vorschau lässt sich
vor dem Senden bearbeiten und zeigt die Länge (höchstens 255 Zeichen).
ForeverCraft merkt sich Rezepte und Berufslink jedes Berufs, sobald du ihn einmal
öffnest; die Rezeptauswahl zeigt danach alle gewählten Berufe gemeinsam.
Rezepte, deren Ergebnis beim Aufheben gebunden wird, sind nicht auswählbar;
Verzauberungen schon. Eigene Vorlagen nutzen Platzhalter wie {berufe_skill}.
Profile speichern ein Angebot pro Charakter. Rechtsklick auf die Schaltfläche
listet die Profile, Shift + Linksklick veröffentlicht das letzte Angebot, wenn
das in den Einstellungen aktiviert ist. Gesendet wird nur per Klick; eine
lokale Wartezeit (60–300 Sekunden) verhindert versehentliche Doppelposts.
Der Handelschat wird über seinen Namen gefunden, nicht über die Kanalnummer.

Handwerksfenster
Die breitere Ansicht ist vorausgewählt. Bei wenig Platz wird die Breite
begrenzt. Schrifthöhe, Symbole und Fensterhöhe behalten ihre Größe.

Materialbedarf
Wähle ein Rezept und stelle die geplante Zahl der Herstellungsvorgänge mit den Pfeilen ein
oder tippe sie direkt ein.
Die Zahlen stehen direkt hinter den festen Reagenzien und zählen die
Gegenstände in den Taschen. Das Info-Symbol zeigt
die Zutaten für fehlende Zwischenprodukte, sofern ein gelerntes und eindeutig
zugeordnetes Rezept für sie gefunden wurde. Die Alpha berücksichtigt eine
Zwischenstufe. Wenn der Client nur gefilterte Rezepte bereitstellt, können
Suche und Filter das Zwischenrezept ausblenden.

Einkaufsliste
Über „Planen“ übernimmst du das Rezept mit der geplanten Menge; du bleibst dabei
in Beruf, Rezept, Rezeptliste, Suche und Filtern (die Schaltfläche bestätigt kurz
mit „Eingeplant“). In der Herstellungs-Ansicht der Liste öffnet „Zum Rezept“ den
Beruf und wählt das Rezept aus; hergestellt wird mit den Herstellen-Schaltflächen.
Rechts am Berufsfenster zeigt das Begleitfenster „Geplante Herstellungen“ die
offenen Einträge des geöffneten Berufs (nur eine Ansicht derselben Planung, mit
„Zum Rezept“ je Eintrag, ein-/ausklappbar über die kleine Schaltfläche oben rechts).
Erneutes Planen addiert die Menge zum offenen Auftrag dieses Rezepts;
ein bereits abgeschlossener Auftrag beginnt wieder bei null. Die Liste
summiert feste Reagenzien über alle Rezepte, zieht den Taschenbestand ab
und aktualisiert sich, wenn du Material bekommst. Sie wird pro Charakter
gespeichert. Mit /fclist kannst du sie jederzeit öffnen.
Die Einkaufsliste ist über den Taschen-Reiter an der rechten Seite des
Handwerksfensters erreichbar. Die Materialien sind nach Beruf gruppiert.
Bei gemeinsam verwendeten Reagenzien wird Taschenbestand einmal verteilt,
in der Reihenfolge der Berufs-IDs. Einträge bleiben beim Ausloggen erhalten.
Der Taschen-Reiter zeigt die Einkaufsliste als eigene Seite an. Die
Berufsabschnitte haben jeweils eine Überschrift und ein Berufssymbol.
Der Taschenbestand wird alle 30 Sekunden, bei Taschenänderungen und
nach dem Schließen von Händler, Briefkasten, Bank oder Gildenbank geprüft.
Die Anzeige enthält nur Fehlmengen. Bank und Gildenbank zählen erst, wenn
du Material daraus in deine Taschen nimmst.
Beim Öffnen von Händler oder Auktionshaus erscheint eine kompakte Liste
mit denselben Fehlmengen. Die Lupe im Auktionshaus sucht nach dem
Materialnamen in der WoW-Kaufansicht.
Beim Händler sind fehlende oder ausverkaufte Angebote grau. Der Kaufbutton
zeigt die Stückzahl für einen Klick. Vorrat, Stapel, Gold und Fehlmenge
begrenzen die Stückzahl. Angebote mit Sonderwährung bleiben deaktiviert.
Jede vom Spiel bestätigte erfolgreiche Herstellung (ein Herstellungsvorgang,
unabhängig von der Zahl erzeugter Gegenstände) zieht genau einen Vorgang vom
passenden Rezeptplan ab – auch wenn du das Rezept direkt im Berufsfenster
herstellst. Klicks, begonnene, abgebrochene oder fehlgeschlagene Herstellungen
ändern den Plan nie.
Die Skill-Skala enthält 2.516 Rezeptdatensätze für WoW Forever aus
LibProfessionDB 1.10.1. Lizenz: siehe LibProfessionDB-LICENSE.txt.
Ist LibProfessionDB separat installiert und aktiv, verwendet ForeverCraft
deren Forever-Skillgrenzen. Aktualisiere die Bibliothek über CurseForge
und lade die WoW-Oberfläche neu. Die mitgelieferten Daten dienen als Rückfall.
Die Grün-Grenze kann ein Richtwert sein (~). Bei unbekannten Rezepten
oder abweichender Grau-Grenze nutzt ForeverCraft nur die Grenze des Clients.

Geplante Aufträge und fehlende Zutaten stehen im selben Fenster.
Jeder Auftrag zeigt „Noch offen“ und wie viele Herstellungen das Material in
den Taschen erlaubt (Schätzung; Bankmaterial separat). Das Mengenfeld setzt
die offene Menge; Aufträge lassen sich entfernen. Um bei einem Altauftrag die
Zielmenge zu bearbeiten, plane das Rezept mit der noch offenen Menge erneut.

Herstellen aus der Planungsliste
„Herstellen…“ öffnet bei Bedarf den passenden Beruf (ein Klick, weil das
Öffnen eines Berufs eine geschützte Aktion ist) und wählt das Rezept aus.
Auf der Rezeptseite gibt es keinen eigenen Auftragskasten: Hergestellt wird nur mit
den gewohnten Schaltflächen des Berufsfensters (Alle erstellen, Menge, Erstellen).
Kommst du über „Zum Rezept“ (Einkaufsliste oder Begleitfenster), steht die offene
Menge im Mengenfeld des Berufsfensters, begrenzt auf die aktuell herstellbare Menge
(laut Berufsfenster, inklusive Werkzeugen, Voraussetzungen und Abklingzeiten). Jede
bestätigte Herstellung wird der Planung angerechnet; mehr als noch geplant ist, wird
von ForeverCraft nie gestartet. Unterbrechungen (Bewegen, Abbrechen, fehlendes
Material, Kampf) lassen die offene Menge unverändert. Die Aufträge des geöffneten
Berufs stehen im Begleitfenster „Geplante Herstellungen“ rechts am Berufsfenster.
Das Begleitfenster sitzt hinter der Navigationsleiste des Berufsfensters; mit dem
Schließen-Knopf schließt du es für diese Sitzung, eine kleine Schaltfläche am Rand
des Berufsfensters öffnet es wieder. Während einer Herstellungsserie ist die
Castbar des Spiels ausgeblendet; stattdessen zeigt ForeverCraft seine Fortschrittsbox
(wie in den Guides). Andere Zauber behalten ihre Castbar.
Ein Fortschrittsfenster zeigt den aktuellen Vorgang, die gestartete Serie und
den gesamten Auftrag. Restzeiten sind Schätzungen.
Unter Einstellungen > Allgemein > Crafting-Diagnose lässt sich ein
Crafting-Protokoll aufzeichnen (standardmäßig aus) und zum Kopieren anzeigen.

Ausrüstungsverbesserungen
Die Schaltfläche „Nur Verbesserungen“ (goldener Pfeil) neben dem Filter der
Rezeptliste zeigt nur erlernte Rezepte, deren Ergebnis du jetzt tragen kannst
(Stufe, Klasse, Rüstungs- und Waffenfertigkeit und weitere rote
Voraussetzungen im Tooltip) und das besser ist als dein getragener
Gegenstand. Materialien spielen keine Rolle; beim Aufheben gebundene
Gegenstände zählen mit. Suche und Filter des Berufsfensters bleiben aktiv,
leere Kategorien werden ausgeblendet. Ringe, Schmuckstücke und Waffen werden
mit beiden Plätzen verglichen, ein Zweihänder mit Haupt- und Nebenhand; ein
leerer Platz gilt als Verbesserung. Auch ohne Filter markiert ein kleiner
goldener Pfeil Verbesserungen vor dem Rezeptnamen (abschaltbar). Der Tooltip
des hergestellten Gegenstands zeigt den Vergleich mit Attributen, Punkten und
Empfehlung. Gegenstände mit nicht bewertbaren Spezialeffekten (Benutzen,
Trefferchance, Setbonus) gelten nie als eindeutige Verbesserung, und noch
nicht geladene Gegenstände werden erst nach dem Laden bewertet.
Unter Einstellungen > Ausrüstung: Rolle (automatisch aus den Talentpunkten
oder Tank, Heiler, Nahkampf-, Fernkampf-, Zauber-DD), Bewertung nach
Attributgewichtung oder Gegenstandsstufe, Standard- oder eigene Gewichtung
und eine optionale Mindestverbesserung (pro Charakter gespeichert). Die
Standardgewichtungen sind Empfehlungen, keine geprüften WoW-Forever-Werte;
Waffengeschwindigkeit und Verzauberungen werden nicht bewertet.

Handwerkslog und Angeln
In der Berufsübersicht stehen die Herstellungen und Skillzuwächse der
letzten sieben Kalendertage. Die Aufzeichnung erfolgt pro Charakter.
Unter Einstellungen > Angeln kannst du die Taste zum Auswerfen und
Einholen setzen und das automatische Öffnen des Fangbuchs einstellen.
Weitere Angaben und der Changelog stehen unter Einstellungen > Informationen.

Entzaubern
Der Reiter mit dem Entzaubern-Symbol erscheint unter Verzauberkunst, sobald du
Entzaubern gelernt hast. Der Reiter öffnet eine eigene Seite im Berufsfenster.
Hake Gegenstände aus deinen Taschen an (ein zweiter Klick nimmt sie wieder
heraus) und drücke dann immer den einen Button unten rechts: jeder Klick
entzaubert genau einen angehakten Gegenstand, links daneben steht der nächste.
Es gibt kein Zusatzfenster; Gegenstände, die später in die Taschen kommen,
gehören nicht zur Auswahl. Unter Tastaturbelegung > ForeverCraft kannst du
Entzaubern belegen. Bei geöffnetem Reiter löst jeder Tastendruck höchstens eine
Entzauberung aus. /fcdetime zeigt die gemessenen Zeiten der letzten Entzauberungen.
Die Taschenliste zeigt zu jedem Gegenstand den Wert seiner besten
Verkaufsoption. Der Button über der Liste schaltet durch Sortierung nach
Entzauberungswert oder erwartetem Mehrerlös sowie Filter für „Entzaubern/
Händler/Auktion empfohlen“ und „keine Bewertung möglich“. Schon
eingeplante Gegenstände bleiben dabei an ihrem Platz in der Warteschlange.

Gegenstandswert im Tooltip
Gegenstands-Tooltips zeigen zusätzlich Händlerwert, Auktionshauswert (nach
Gebühren) und Entzauberungswert mit einer Empfehlung, welche Option sich
am meisten lohnt. Umschalt gedrückt halten (unter Einstellungen > Gegenstandswert
wählbar) zeigt die einzelnen Materialien samt Menge und Preis.
Der Entzauberungswert stammt von Auctionator, sofern installiert. Ohne
Auctionator füllt sich die Schätzung aus deinen eigenen Entzauberungen –
bei zu wenigen eigenen Versuchen wird das deutlich als vorläufig gekennzeichnet
statt eine scheinbar sichere Zahl zu zeigen. Fehlen alle Datenquellen, bleibt
der Entzauberungswert leer statt einen falschen Wert zu erfinden.
Jede einzelne Anzeige lässt sich unter Einstellungen > Gegenstandswert
abschalten, bis hin zur gesamten Erweiterung.

Bank (ab 0.1.129)
/fcbank öffnet die Bankansicht. Sie zeigt die gespeicherte Bank jedes
Charakters dieses Accounts, auch ohne Bankier. Öffne die Bank pro Charakter
einmal, damit sie erfasst wird. Links wählst du den Charakter oder „Alle
Charaktere“, oben suchst, filterst und sortierst du. Gegenstands-Tooltips
zeigen den Bestand aller Charaktere. In Einkaufsliste und Materialplaner
steht bei fehlenden Materialien, wie viele auf der Bank oder bei anderen
Charakteren liegen. Einstellungen unter Einstellungen > Bank.

Finanzen (ab 0.1.130)
/fcfinance oder der Münz-Reiter im Berufsfenster. Geldbewegungen werden im
Hintergrund erfasst und nach Herkunft eingeordnet; Unklares steht unter
„Sonstige“ und lässt sich unter Transaktionen per „Kategorie ändern“
korrigieren. Links Charakter oder „Alle Charaktere“, oben Bereich,
Zeitraum und Bewertungsmethode. Transfers zwischen eigenen Charakteren
zählen nicht als Gewinn oder Verlust. Einstellungen unter Einstellungen >
Finanzen. Daten anderer Charaktere sind gespeicherte Stände, keine Live-Daten.
