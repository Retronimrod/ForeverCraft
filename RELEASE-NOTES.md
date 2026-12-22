## ForeverCraft 0.1.230 – Bugfix and stabilisation

English

- Fixed: materials recorded as "on the way" could lower the shopping need for days and grew with every purchase. Deliveries now count only while they can still arrive: every purchase has its own validity of 12 hours, a later purchase never extends an older one, and only pieces handed over by the mailbox count as arrived, so loot, vendor purchases, trades, crafting and bank withdrawals can no longer use up a delivery. A complete, empty mailbox removes what is not coming.
- New: deliveries recorded by earlier versions are not trusted and are cleaned up automatically at login. They stay only as a note, are never subtracted from what you need to buy, and show in the tooltip and the shopping list. Right-click a material in the shopping list to see its delivery status or reset it; the settings have "Clean up outdated" and "Reset all". Bags, bank, bookings and costs are never touched. /forevercraft inventorydiag prints a report for bug reports.
- Fixed: sold auctions were multiplied by their quantity again. A sold entry already reports the total; pending proceeds, gross, fee, net and profit are now right, and a partly sold auction is kept apart from its rest.
- Changed: "My auctions" shows six compact figures, one filter row and the list, which fills the page and is the only part that scrolls. New status column, payout time for sold auctions and separate data ages for own auctions, market prices and mailbox.
- Fixed: the disenchanting bag list no longer fails when the client cannot give the identity of an item.
- Changed: the texts added in this version are translated into every language of the addon.

Deutsch

- Behoben: Materialien, die als "unterwegs" erfasst waren, konnten den Einkaufsbedarf tagelang senken und wuchsen mit jedem Einkauf weiter. Lieferungen zählen jetzt nur, solange sie noch eintreffen können: Jeder Einkauf hat seine eigene Gültigkeit von 12 Stunden, ein späterer Einkauf verlängert einen älteren nie, und nur was der Briefkasten herausgibt, gilt als angekommen. Beute, Händlerkäufe, Handel, Herstellung und Banknahmen können eine Lieferung deshalb nicht mehr aufbrauchen. Ein vollständiger, leerer Briefkasten entfernt, was nicht mehr kommt.
- Neu: Lieferungen, die frühere Versionen erfasst haben, gelten als unzuverlässig und werden beim Einloggen automatisch bereinigt. Sie bleiben nur als Vermerk erhalten, werden nie vom Einkaufsbedarf abgezogen und stehen im Tooltip und in der Einkaufsliste. Per Rechtsklick auf ein Material der Einkaufsliste siehst du den Lieferstatus oder setzt ihn zurück; in den Einstellungen gibt es „Veraltete bereinigen“ und „Alle zurücksetzen“. Taschen, Bank, Buchungen und Kosten bleiben unberührt. /forevercraft inventorydiag gibt einen Bericht für Fehlermeldungen aus.
- Behoben: Verkaufte Auktionen wurden erneut mit der Menge multipliziert. Ein verkaufter Eintrag meldet bereits den Gesamtbetrag; ausstehende Erlöse, Brutto, Gebühr, Netto und Gewinn stimmen jetzt, und eine teilweise verkaufte Auktion bleibt von ihrem Rest getrennt.
- Geändert: „Meine Auktionen“ zeigt sechs kompakte Kennzahlen, eine Filterzeile und die Liste, die die Seite füllt und als einziges scrollt. Neue Statusspalte, Zeit bis zur Auszahlung bei Verkäufen und getrennte Datenalter für eigene Auktionen, Marktpreise und Postfach.
- Behoben: Die Entzauberungsliste der Taschen bricht nicht mehr ab, wenn der Client die Identität eines Gegenstands nicht liefert.
- Geändert: Die in dieser Version ergänzten Texte sind in alle Sprachen des Addons übersetzt.
