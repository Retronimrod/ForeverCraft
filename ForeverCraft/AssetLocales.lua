local _, addon = ...

-- 0.1.225: texts of the "Total assets" section (FinanceAssets.lua), English and German. The other catalogs get the
-- English text until they are translated, so no key is ever missing (the window then shows English there).
local LOCALES = { "enUS", "deDE", "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW", "itIT", "zhCN" }
-- luacheck: push max_line_length 300
local texts = {
    financeSection_assets = { "Total assets", "Gesamtvermögen" },
    assetsHeadingCash = { "Gold and items", "Gold und Gegenstände" },
    assetsHeadingAuctions = { "Own auctions (active)", "Eigene Auktionen (aktiv)" },
    assetsHeadingProceeds = { "Sold and mailbox", "Verkauft und Briefkasten" },
    assetsHeadingTotal = { "Result", "Ergebnis" },

    assetsRow_money = { "Available gold", "Verfügbares Gold" },
    assetsRow_bags = { "Value of the bags", "Taschenwert" },
    assetsRow_bank = { "Value of the bank", "Bankwert" },
    assetsRow_auctionCount = { "Active auctions", "Aktive Auktionen" },
    assetsRow_auctionGross = { "Gross value of active auctions", "Bruttowert aktiver Auktionen" },
    assetsRow_auctionFee = { "Estimated auction house cut", "Geschätzte AH-Verkaufsgebühren" },
    assetsRow_auctionNet = { "Expected net value of active auctions", "Erwarteter Nettoverkaufswert aktiver Auktionen" },
    assetsRow_noBuyout = { "Auctions without instant buy (not valued)", "Angebote ohne Sofortkauf (nicht bewertet)" },
    assetsRow_unconfirmed = { "Auctions with unconfirmed price meaning (not valued)", "Angebote mit unbestätigter Preisbedeutung (nicht bewertet)" },
    assetsRow_pending = { "Proceeds on their way", "Ausstehende Verkaufserlöse" },
    assetsRow_mailSold = { "Collectable gold from auction sales", "Abholbares Gold aus AH-Verkäufen" },
    assetsRow_mailOther = { "Other collectable mailbox gold", "Sonstiges abholbares Briefkastengold" },
    assetsRow_total = { "Estimated total assets", "Geschätztes Gesamtvermögen" },

    assetsTip_money = { "The gold the character has right now. Gold already collected from the mailbox is part of it and is never counted again.",
        "Das Gold, das der Charakter jetzt hat. Bereits aus dem Briefkasten abgeholtes Gold ist darin enthalten und wird nie ein zweites Mal gezählt." },
    assetsTip_bags = { "Value of the bag contents from the last inventory snapshot, by the valuation method chosen above. Items without a price are not counted as zero value.",
        "Wert des Tascheninhalts aus dem letzten Inventarabzug, nach der oben gewählten Bewertungsmethode. Gegenstände ohne Preis zählen nicht als Wert null." },
    assetsTip_bank = { "Value of the bank contents from the last time the bank was open. Without a bank snapshot the value is unknown, not zero.",
        "Wert des Bankinhalts vom letzten Öffnen der Bank. Ohne Bankabzug ist der Wert unbekannt, nicht null." },
    assetsTip_auctionCount = { "Own auctions that are still running, read from the auction house when it was open. Expired and cancelled auctions are not counted.",
        "Eigene Auktionen, die noch laufen, gelesen im geöffneten Auktionshaus. Abgelaufene und abgebrochene Auktionen werden nicht gezählt." },
    assetsTip_auctionGross = { "Instant-buy price times quantity of the active auctions. Shown for information only: it is NOT part of the total (the net value is), so gross and net are never added.",
        "Sofortkaufpreis mal Menge der aktiven Auktionen. Nur zur Information: Er gehört NICHT zur Gesamtsumme (der Nettowert schon), Brutto und Netto werden nie zusammengerechnet." },
    assetsTip_auctionFee = { "Estimated cut of the auction house, rounded down per auction. It follows your setting (/fcscan cut) or the cut measured from your own sale invoices in this market.",
        "Geschätzte Verkaufsgebühr des Auktionshauses, je Auktion abgerundet. Sie folgt deiner Einstellung (/fcscan cut) oder der aus eigenen Verkaufsrechnungen gemessenen Gebühr dieses Marktes." },
    assetsTip_auctionNet = { "Gross value minus the estimated cut. The deposit is left out on purpose: it is lost if an auction expires. This is an estimate, not money you have.",
        "Bruttowert abzüglich der geschätzten Gebühr. Die Kaution bleibt bewusst unberücksichtigt: Sie ist bei einer ablaufenden Auktion verloren. Das ist eine Schätzung, kein vorhandenes Geld." },
    assetsTip_noBuyout = { "Auctions that only have a bid price. No value is invented for them; they are not part of the total.",
        "Auktionen, die nur einen Gebotspreis haben. Für sie wird kein Wert erfunden; sie zählen nicht zur Gesamtsumme." },
    assetsTip_unconfirmed = { "Stacks of items that are not commodities: what the client reports as price (per stack or per piece) is not confirmed. They are kept out of every total until it is.",
        "Stapel von Gegenständen, die keine Massengüter sind: Ob der gemeldete Preis je Stapel oder je Stück gilt, ist nicht bestätigt. Sie bleiben aus jeder Summe heraus, bis das geklärt ist." },
    assetsTip_pending = { "Sales that are done but not yet delivered. Counted from ONE source only (pending sale invoices, otherwise sold auctions), never both, and never together with the same sale in the mailbox.",
        "Verkäufe, die abgeschlossen, aber noch nicht zugestellt sind. Gezählt wird nur aus EINER Quelle (ausstehende Verkaufsrechnungen, sonst verkaufte Auktionen), nie aus beiden und nie zusammen mit demselben Verkauf im Briefkasten." },
    assetsTip_mailSold = { "Money that lies in sale mails right now (sale price plus returned deposit minus the cut), as the mails really contain it. Taking the mail turns it into available gold.",
        "Geld, das jetzt in Verkaufsmails liegt (Verkaufspreis plus zurückgezahlte Kaution minus Gebühr), so wie die Mails es tatsächlich enthalten. Beim Abholen wird es zu verfügbarem Gold." },
    assetsTip_mailOther = { "Money in other mails (returned bids, gifts, other characters). Counted as it lies in the mailbox.",
        "Geld in anderen Mails (zurückgezahlte Gebote, Geschenke, andere Charaktere). Gezählt wird, was im Briefkasten liegt." },
    assetsTip_total = { "Gold + bags + bank + net value of active auctions + proceeds on their way + mailbox gold. Parts that are unknown are left out, never counted as zero.",
        "Gold + Taschen + Bank + Nettowert aktiver Auktionen + ausstehende Erlöse + Briefkastengold. Unbekannte Teile bleiben außen vor und zählen nie als null." },

    assetsUnknown = { "unknown", "unbekannt" },
    assetsUpdated = { "Updated: %s", "Stand: %s" },
    assetsSource = { "Source: %s", "Quelle: %s" },
    assetsQuality = { "Data: %s", "Daten: %s" },
    assetsQuality_ok = { "confirmed", "bestätigt" },
    assetsQuality_partial = { "partly unconfirmed or incomplete", "teils unbestätigt oder unvollständig" },
    assetsQuality_unknown = { "unknown", "unbekannt" },
    assetsSrc_money = { "character gold", "Gold des Charakters" },
    assetsSrc_inventory = { "inventory snapshot", "Inventarabzug" },
    assetsSrc_auctions = { "own auctions (auction house)", "eigene Auktionen (Auktionshaus)" },
    assetsSrc_pending = { "pending invoices or sold auctions (unconfirmed)", "ausstehende Rechnungen oder verkaufte Auktionen (unbestätigt)" },
    assetsSrc_mail = { "mailbox", "Briefkasten" },

    assetsTipUnknown = { "Not read yet. Open the auction house or the mailbox once with this character.",
        "Noch nicht gelesen. Öffne mit diesem Charakter einmal das Auktionshaus beziehungsweise den Briefkasten." },
    assetsTipTotalUnknown = { "%d part(s) are unknown and not included.", "%d Teil(e) sind unbekannt und nicht enthalten." },
    assetsTipPendingUnconfirmed = { "Sold auctions report their total; the cut is calculated. Treat the amount as an estimate until the invoice arrives.",
        "Verkaufte Auktionen melden ihren Gesamtbetrag; die Gebühr ist berechnet. Bis zur Rechnung als Schätzung verstehen." },
    assetsTipNetCalc = { "Calculation: gross %s - cut %s = %s", "Berechnung: brutto %s - Gebühr %s = %s" },

    assetsNoteFormula = { "Active auctions are estimated assets. Sold items are counted separately and a sale is never counted in two places.",
        "Aktive Auktionen sind geschätzte Vermögenswerte. Verkaufte Gegenstände werden getrennt gezählt, und ein Verkauf erscheint nie an zwei Stellen." },
    assetsNoteDuplicate = { "Possible double counting recognised: sold auctions and mailbox or invoices describe the same sales. Only one source is counted.",
        "Mögliche Doppelzählung erkannt: Verkaufte Auktionen und Briefkasten beziehungsweise Rechnungen beschreiben dieselben Verkäufe. Es wird nur eine Quelle gezählt." },
    assetsNoteMailPartial = { "The mailbox is only partly loaded: mailbox gold is a lower bound.",
        "Der Briefkasten ist nur teilweise geladen: Das Briefkastengold ist eine Untergrenze." },
    assetsNoteNeverRead = { "For some characters the auction house or the mailbox was never read: those values are unknown, not zero.",
        "Bei einigen Charakteren wurden Auktionshaus oder Briefkasten noch nie gelesen: Diese Werte sind unbekannt, nicht null." },
}
-- luacheck: pop

for key, values in pairs(texts) do
    for _, locale in ipairs(LOCALES) do
        local catalog = addon.strings[locale]
        if not catalog then
            catalog = setmetatable({}, { __index = addon.strings.enUS })
            addon.strings[locale] = catalog
        end
        catalog[key] = locale == "deDE" and values[2] or values[1]
    end
end
