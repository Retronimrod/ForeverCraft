local _, addon = ...

-- 0.1.229 bugfix: texts of the expected deliveries (Deliveries.lua), English and German; the other catalogs get the
-- English text.
local LOCALES = { "enUS", "deDE", "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW", "itIT", "zhCN" }
-- luacheck: push max_line_length 400
local texts = {
    dlMail = { "In the mailbox (confirmed): %d", "Im Briefkasten bestätigt: %d" },
    dlStale = { "%d earlier recorded as on the way. The delivery could not be confirmed, so it is not subtracted from what you need to buy.", "%d wurden früher als unterwegs erfasst. Der Lieferstatus konnte nicht bestätigt werden und wird deshalb nicht vom Einkaufsbedarf abgezogen." },
    dlStaleShort = { "%d unconfirmed (not subtracted)", "%d unbestätigt (nicht abgezogen)" },
    dlMenuTitle = { "Expected delivery", "Erwartete Lieferung" },
    dlMenuShow = { "Show delivery status", "Lieferstatus anzeigen" },
    dlMenuReset = { "Reset expected delivery", "Erwartete Lieferung zurücksetzen" },
    dlStatus = { "%s: %d in the mailbox (confirmed), %d expected, %d unconfirmed (not subtracted)", "%s: %d im Briefkasten bestätigt, %d erwartet, %d unbestätigt (nicht abgezogen)" },
    dlNone = { "%s: no delivery is recorded.", "%s: keine Lieferung erfasst." },
    dlResetDone = { "%d materials (%d pieces) of expected delivery were forgotten. Bags, bank, bookings and costs are unchanged.", "%d Materialien (%d Stück) Liefererwartung wurden vergessen. Taschen, Bank, Buchungen und Kosten sind unverändert." },
    dlResetNothing = { "No expected deliveries were recorded.", "Es waren keine erwarteten Lieferungen erfasst." },
    dlCleanDone = { "%d outdated delivery entries (%d pieces) removed. They were no longer subtracted from your need.", "%d veraltete Lieferungen (%d Stück) bereinigt. Sie wurden schon nicht mehr vom Bedarf abgezogen." },
    row_deliveries = { "Expected deliveries", "Erwartete Lieferungen", "Livraisons attendues", "Entregas esperadas", "Entregas esperadas", "Ожидаемые поставки", "예상 배송", "預期的運送", "Consegne attese", "预期的运送" },
    tip_deliveries = { "Cleans up or forgets the notes about purchased materials that are still on the way. Only these notes change; items, bookings and costs stay.",
        "Bereinigt oder vergisst die Vermerke zu gekauften Materialien, die noch unterwegs sein sollen. Nur diese Vermerke ändern sich; Gegenstände, Buchungen und Kosten bleiben.",
        "Nettoie ou oublie les notes sur les matériaux achetés encore en route. Seules ces notes changent ; objets, écritures et coûts restent.",
        "Limpia u olvida las notas sobre materiales comprados que siguen en camino. Solo cambian estas notas; objetos, asientos y costes se conservan.",
        "Limpa ou esquece as anotações sobre materiais comprados que ainda estão a caminho. Só essas anotações mudam; itens, lançamentos e custos permanecem.",
        "Очищает или забывает записи о купленных материалах, которые якобы ещё в пути. Меняются только эти записи; предметы, проводки и расходы остаются.",
        "배송 중이라고 기록된 구매 재료의 메모를 정리하거나 지웁니다. 이 메모만 바뀌며 아이템, 장부, 비용은 그대로입니다.",
        "清理或清除已購材料「仍在運送中」的記錄。只會變更這些記錄；物品、帳目與成本不受影響。",
        "Pulisce o dimentica le note sui materiali acquistati ancora in arrivo. Cambiano solo queste note; oggetti, registrazioni e costi restano.",
        "清理或清除已购材料“仍在运送中”的记录。仅更改这些记录；物品、账目和成本不受影响。" },
    dlButtonClean = { "Clean up outdated", "Veraltete bereinigen" },
    dlButtonReset = { "Reset all", "Alle zurücksetzen" },
    dlTipClean = { "Removes only the notes about deliveries that could not be confirmed any more. Items, bookings and costs are not touched.", "Entfernt nur die Vermerke zu Lieferungen, die nicht mehr bestätigt werden konnten. Gegenstände, Buchungen und Kosten bleiben unberührt." },
    dlTipReset = { "Forgets every expected material delivery of this character, so the shopping list counts only what is in your bags. Items, bookings and purchase costs are not touched.", "Vergisst alle erwarteten Materiallieferungen dieses Charakters; die Einkaufsliste zählt dann nur, was in deinen Taschen ist. Gegenstände, Buchungen und Einkaufskosten bleiben unberührt." },
}
-- luacheck: pop

for key, values in pairs(texts) do
    for index, locale in ipairs(LOCALES) do
        local catalog = addon.strings[locale]
        if not catalog then
            catalog = setmetatable({}, { __index = addon.strings.enUS })
            addon.strings[locale] = catalog
        end
        catalog[key] = values[index] or values[1]
    end
end
