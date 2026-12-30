local _, addon = ...

-- 0.1.224: what this client really offers for the auction house and the mailbox, collected over several situations
-- and shown as one report to copy (/fcscan diag). It only listens and reads: no search, scan, purchase, posting or
-- mail action is ever started here. The one request is the list of the player's own auctions, asked when the report is
-- refreshed at an open auction house. No player names, mail subjects or mail texts are kept. The report is in English
-- on purpose: it is meant to be pasted to the developer.

local D = {}
addon.auctionDiag = D

local LOCALES = { "enUS", "deDE", "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW", "itIT", "zhCN" }
-- luacheck: push max_line_length 200
local texts = {
    adTitle = { "Auction house diagnosis", "Auktionshaus-Diagnose", "Diagnostic de l'hôtel des ventes", "Diagnóstico de la casa de subastas",
        "Diagnóstico da casa de leilões", "Диагностика аукциона", "경매장 진단", "拍賣場診斷", "Diagnosi della casa d'aste", "拍卖行诊断" },
    adHint = { "Data is collected while you use the auction house and mailbox. Ctrl+A, Ctrl+C copies it.",
        "Daten sammeln sich beim Benutzen von Auktionshaus und Briefkasten. Strg+A, Strg+C kopiert.",
        "Les données s'ajoutent à l'hôtel des ventes et à la boîte aux lettres. Ctrl+A, Ctrl+C pour copier.",
        "Los datos se recogen en la casa de subastas y el buzón. Ctrl+A, Ctrl+C para copiar.",
        "Os dados são coletados na casa de leilões e na caixa de correio. Ctrl+A, Ctrl+C copia.",
        "Данные собираются на аукционе и у почтового ящика. Ctrl+A, Ctrl+C — копировать.",
        "경매장과 우편함을 사용할 때 자료가 모입니다. Ctrl+A, Ctrl+C로 복사.",
        "使用拍賣場與信箱時會收集資料。按 Ctrl+A、Ctrl+C 複製。",
        "I dati si raccolgono alla casa d'aste e alla cassetta postale. Ctrl+A, Ctrl+C per copiare.",
        "使用拍卖行和邮箱时会收集数据。按 Ctrl+A、Ctrl+C 复制。" },
    adSelect = { "Select all", "Alles markieren", "Tout sélectionner", "Seleccionar todo", "Selecionar tudo", "Выделить всё", "모두 선택", "全選", "Seleziona tutto", "全选" },
    adRefresh = { "Refresh", "Aktualisieren", "Actualiser", "Actualizar", "Atualizar", "Обновить", "새로 고침", "重新整理", "Aggiorna", "刷新" },
    adReset = { "Reset", "Zurücksetzen", "Réinitialiser", "Restablecer", "Redefinir", "Сбросить", "초기화", "重設", "Reimposta", "重置" },
    adClose = { "Close", "Schließen", "Fermer", "Cerrar", "Fechar", "Закрыть", "닫기", "關閉", "Chiudi", "关闭" },
}
-- luacheck: pop
for key, values in pairs(texts) do
    for index, locale in ipairs(LOCALES) do
        local catalog = addon.strings[locale]
        if not catalog then
            catalog = setmetatable({}, { __index = addon.strings.enUS })
            addon.strings[locale] = catalog
        end
        catalog[key] = values[index]
    end
end

local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end

local prices = addon.prices
local MAX_SEARCH, MAX_OWNED, MAX_SAMPLES = 8, 25, 2

local SECTIONS = {
    { id = "general", title = "Client, APIs and price sources", how = "filled when the report is opened" },
    { id = "scan", title = "Full auction house scan", how = "open the auction house and start a full scan" },
    { id = "commodity", title = "Commodity status",
        how = "run a full scan or keep materials in your bags, then Refresh at the auction house" },
    { id = "search", title = "Search results (price levels)",
        how = "search materials and one piece of gear in the auction house" },
    { id = "owned", title = "Own auctions", how = "open your Auctions tab, or /fcscan diag at the auction house" },
    { id = "mail", title = "Mailbox and sales invoices", how = "open the mailbox and open one sale mail yourself" },
    { id = "prices", title = "Price source comparison", how = "Refresh after a scan" },
    { id = "assets", title = "Assets (auctions, proceeds, mailbox gold)",
        how = "open the auction house (own auctions) and the mailbox, then Refresh" },
    { id = "book", title = "My auctions (list, cost bases, events)",
        how = "open the auction house (own auctions), then Refresh" },
    { id = "levels", title = "Price levels", how = "search a material in the auction house, run a full scan, then Refresh" },
    { id = "purchases", title = "Purchase tracking", how = "buy one stack at the auction house or a merchant, then Refresh" },
    { id = "crafting", title = "Crafting costs", how = "craft any recipe once after buying its materials, then Refresh" },
    { id = "lots", title = "Cost lots", how = "after a purchase or a craft, Refresh" },
    { id = "coverage", title = "Cost coverage", how = "Refresh" },
    { id = "craftprofit", title = "Profitable crafting", how = "open the auction house window (/fcah), then Refresh" },
}
D.SECTIONS = SECTIONS

-- Storage ------------------------------------------------------------------------------------------------------
local function store()
    ForeverCraftDB = ForeverCraftDB or {}
    local db = ForeverCraftDB.auctionDiag
    if type(db) ~= "table" then db = {} ForeverCraftDB.auctionDiag = db end
    db.sections = db.sections or {}
    db.keep = db.keep or {}          -- what is merged across several visits
    return db
end

-- A later attempt without data never replaces a section that has data.
function D.put(id, lines, good)
    local sections = store().sections
    local old = sections[id]
    if not good and old and old.good then
        old.missed = time()
        return false
    end
    sections[id] = { at = time(), lines = lines, good = good and true or false }
    return true
end

function D.reset()
    if ForeverCraftDB then ForeverCraftDB.auctionDiag = nil end
end

local function yesNo(value)
    if value == nil then return "unknown" end
    return value and "yes" or "no"
end

local function money(value)
    if type(value) ~= "number" then return "?" end
    return tostring(value) .. "c"
end

local function call(fn, ...)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

local function itemName(itemID)
    local name = C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(itemID)
    return name or "not loaded"
end

local function itemLabel(itemID) return ("%d (%s)"):format(itemID, itemName(itemID)) end

local function ahOpen() return addon.auctionScan and addon.auctionScan.open and true or false end

-- Items of typical kinds, chosen from what was really seen (scan, bags, shopping list) -----------------------------
local KINDS = { { "cloth", 7, 5 }, { "leather", 7, 6 }, { "metal and stone", 7, 7 }, { "herb", 7, 9 },
    { "enchanting material", 7, 12 }, { "consumable", 0 }, { "container", 1 }, { "weapon", 2 }, { "armor", 4 } }

local function kindOf(itemID)
    local get = C_Item and C_Item.GetItemInfoInstant
    if not get then return end
    local _, _, _, _, _, classID, subClassID = get(itemID)
    for _, kind in ipairs(KINDS) do
        if kind[2] == classID and (not kind[3] or kind[3] == subClassID) then return kind[1] end
    end
end

local function represent(reps, itemID)
    if type(itemID) ~= "number" then return end
    local kind = kindOf(itemID)
    if kind and not reps[kind] then reps[kind] = itemID end
end

local function bagItems(visit)
    local C = C_Container
    if not (C and C.GetContainerNumSlots and C.GetContainerItemID) then return end
    for bag = 0, 4 do
        for slot = 1, C.GetContainerNumSlots(bag) or 0 do
            local itemID = C.GetContainerItemID(bag, slot)
            if itemID then visit(itemID, bag, slot) end
        end
    end
end

local function representatives()
    local reps = store().keep.reps or {}
    store().keep.reps = reps
    bagItems(function(itemID) represent(reps, itemID) end)
    for _, entry in pairs(ForeverCraftShopping or {}) do
        for itemID in pairs(type(entry) == "table" and (entry.items or entry) or {}) do represent(reps, itemID) end
    end
    return reps
end

-- Full scan -----------------------------------------------------------------------------------------------------
local SAMPLE_KINDS = { "single", "stack", "no buyout", "incomplete info", "own auction", "no seller name" }

-- Fed by the scanner while it reads; keeps counters and a few list positions, never names or all rows.
function D.scanProbe()
    local probe = { samples = {}, single = {}, stacked = 0, named = 0, own = 0,
        partial = { n = 0, noItem = 0, noCount = 0, noBuyout = 0, noName = 0, noMinBid = 0, priceUsable = 0 },
        complete = { n = 0, noName = 0 } }
    -- asked once: this runs for every entry of the list
    local name = UnitName and UnitName("player")
    local withRealm = name and name .. "-"
    local function keep(kind, index)
        local list = probe.samples[kind] or {}
        probe.samples[kind] = list
        if #list < MAX_SAMPLES then list[#list + 1] = index end
    end
    function probe.add(index, itemID, count, buyout, hasAll, owner, entryName, minBid)
        -- which fields are missing in the entries the client marks "not all info" (hasAllInfo false)
        if hasAll == false then
            local p = probe.partial
            p.n = p.n + 1
            if not itemID then p.noItem = p.noItem + 1 end
            if not count then p.noCount = p.noCount + 1 end
            if not buyout then p.noBuyout = p.noBuyout + 1 end
            if not entryName then p.noName = p.noName + 1 end
            if not minBid then p.noMinBid = p.noMinBid + 1 end
            if itemID and count and count > 0 and buyout and buyout > 0 then p.priceUsable = p.priceUsable + 1 end
        else
            probe.complete.n = probe.complete.n + 1
            if not entryName then probe.complete.noName = probe.complete.noName + 1 end
        end
        if owner and owner ~= "" then
            probe.named = probe.named + 1
            if name and (owner == name or owner:find(withRealm, 1, true) == 1) then probe.own = probe.own + 1 keep("own auction", index) end
        else
            keep("no seller name", index)
        end
        if not itemID or not count or count <= 0 then return end
        if count > 1 then probe.stacked = probe.stacked + 1 end
        if not buyout or buyout <= 0 then keep("no buyout", index)
        else
            if count > 1 then keep("stack", index)
            else
                keep("single", index)
                local best = probe.single[itemID]
                if not best or buyout < best then probe.single[itemID] = buyout end
            end
        end
        if hasAll == false then keep("incomplete info", index) end
    end
    function probe.finish(staging, total, stats, seconds)
        local items, looked, reps = 0, 0, {}
        for itemID in pairs(staging) do
            items = items + 1
            if looked < 4000 then looked = looked + 1 represent(reps, itemID) end
        end
        local known = store().keep.reps or {}
        for kind, itemID in pairs(reps) do known[kind] = itemID end
        store().keep.reps = known
        local lines = {
            ("list entries %d, price taken %d, distinct items %d"):format(total, stats.used, items),
            ("without buyout %d, skipped (no item id %d, no stack size %d), incomplete info %d"):format(
                stats.noBuyout, stats.noItem, stats.badCount, stats.incomplete),
            ("entries with a stack above 1: %d (stack sizes %s)"):format(probe.stacked,
                probe.stacked > 0 and "delivered" or "not observed"),
            ("entries with a seller name: %d of %d; own auctions recognised: %d"):format(probe.named, total, probe.own),
            ("waited %.1f s for the list, processing %.1f s; 15 min between full scans is an assumption"):format(
                seconds.waited, seconds.processing),
            ("GetReplicateItemLink %s; item variants are merged by item id"):format(
                type(C_AuctionHouse.GetReplicateItemLink)),
            ("entries marked hasAllInfo=false: %d (complete: %d). Fields missing in them: item id %d, stack size %d, "
                .. "buyout %d, name %d, minBid %d; item id, stack size and buyout all present (price usable): %d"
                ):format(
                probe.partial.n, probe.complete.n, probe.partial.noItem, probe.partial.noCount,
                probe.partial.noBuyout, probe.partial.noName, probe.partial.noMinBid, probe.partial.priceUsable),
            "price field: buyoutPrice is the price of the whole stack (CONFIRMED for commodity 7079: count 4, "
                .. "buyoutPrice 1608 = 4 x 402); not checked for non-commodities",
            "samples (count, minBid, buyout, buyout/count, cheapest single of the same item):",
        }
        for _, kind in ipairs(SAMPLE_KINDS) do
            for _, index in ipairs(probe.samples[kind] or {}) do
                local ok, _, _, count, _, _, _, _, minBid, _, buyout, bid, _, _, owner, _, _, itemID, hasAll =
                    call(C_AuctionHouse.GetReplicateItemInfo, index)
                if ok and itemID then
                    lines[#lines + 1] = ("  [%s] item %d: count %s, minBid %s, buyout %s, per piece %s, single %s, "
                        .. "bid %s, seller name %s, hasAllInfo %s"):format(kind, itemID, tostring(count),
                        money(minBid), money(buyout),
                        type(count) == "number" and count > 0 and type(buyout) == "number"
                            and money(math.floor(buyout / count + 0.5)) or "?",
                        probe.single[itemID] and money(probe.single[itemID]) or "none", money(bid),
                        yesNo(owner ~= nil and owner ~= ""), tostring(hasAll))
                end
            end
        end
        probe.single = nil
        D.put("scan", lines, total > 0 and stats.used > 0)
    end
    return probe
end

function D.scanFailed(kind, message)
    if kind == "full" then D.put("scan", { "last attempt did not complete: " .. tostring(message) }, false) end
end

-- What a successful observation says about an item: commodity or single item, and which call said so. A search
-- result that was delivered is a real answer; a direct call that returned nothing stays "not available" below.
local MAX_CLASS = 24
local function noteClass(itemID, commodity, via)
    if type(itemID) ~= "number" or type(commodity) ~= "boolean" then return end
    local known = store().keep.class or {}
    store().keep.class = known
    if not known[itemID] then
        local count = 0
        for _ in pairs(known) do count = count + 1 end
        if count >= MAX_CLASS then return end
    end
    known[itemID] = { commodity = commodity, via = via, at = time() }
end

-- Commodity status ------------------------------------------------------------------------------------------------
local function commodityText(status)
    local enum = Enum and Enum.ItemCommodityStatus
    if enum then
        for name, value in pairs(enum) do if value == status then return name end end
    end
    return tostring(status)
end

local function collectCommodity()
    local AH = C_AuctionHouse
    if not AH then return end
    local lines, confirmed = {}, 0
    local bagged = {}
    bagItems(function(itemID, bag, slot) bagged[itemID] = bagged[itemID] or { bag, slot } end)
    local reps = representatives()
    for _, kind in ipairs(KINDS) do
        local itemID = reps[kind[1]]
        if not itemID then
            lines[#lines + 1] = kind[1] .. ": no example item seen yet"
        else
            local fromKey, fromBag = "not available", "not in the bags"
            local ok, key = call(AH.MakeItemKey, itemID)
            if ok then
                local okInfo, info = call(AH.GetItemKeyInfo, key)
                if okInfo and type(info) == "table" and info.isCommodity ~= nil then
                    fromKey, confirmed = yesNo(info.isCommodity), confirmed + 1
                else
                    fromKey = "not loaded"
                end
            end
            local place = bagged[itemID]
            if place and ItemLocation and ItemLocation.CreateFromBagAndSlot then
                local okStatus, status = call(AH.GetItemCommodityStatus,
                    ItemLocation:CreateFromBagAndSlot(place[1], place[2]))
                if okStatus then fromBag, confirmed = commodityText(status),
                    confirmed + 1 else fromBag = "call failed" end
            end
            lines[#lines + 1] = ("%s: item %s - GetItemKeyInfo.isCommodity %s, GetItemCommodityStatus %s"):format(
                kind[1], itemLabel(itemID), fromKey, fromBag)
        end
    end
    local observed = {}
    for itemID, entry in pairs(store().keep.class or {}) do observed[#observed + 1] = { itemID, entry } end
    table.sort(observed, function(a, b) return a[1] < b[1] end)
    if #observed > 0 then
        lines[#lines + 1] = "classified through observed calls (not a direct check of the item):"
        for _, pair in ipairs(observed) do
            lines[#lines + 1] = ("  %s: %s - via %s"):format(itemLabel(pair[1]),
                pair[2].commodity and "COMMODITY" or "SINGLE ITEM", pair[2].via)
        end
        confirmed = confirmed + #observed
    end
    D.put("commodity", lines, confirmed > 0)
end

-- Search results: what the client delivers when the player (or the list rescan) searches ---------------------------
local function searchKept()
    local keep = store().keep
    keep.search = keep.search or {}
    return keep.search
end

local function recordSearch(itemID, lines)
    local kept = searchKept()
    for index = #kept, 1, -1 do
        if kept[index].id == itemID then table.remove(kept, index) end
    end
    kept[#kept + 1] = { id = itemID, at = time(), lines = lines }
    while #kept > MAX_SEARCH do table.remove(kept, 1) end
    local all = {}
    for _, entry in ipairs(kept) do
        for _, line in ipairs(entry.lines) do all[#all + 1] = line end
    end
    D.put("search", all, true)
end

local function onCommodityResults(itemID)
    local AH = C_AuctionHouse
    local ok, count = call(AH and AH.GetNumCommoditySearchResults, itemID)
    if not ok or not count or count == 0 then return end
    noteClass(itemID, true, "C_AuctionHouse.GetNumCommoditySearchResults (search result)")
    local lines = { ("item %s: COMMODITY, %d price rows, full result %s"):format(itemLabel(itemID), count,
        yesNo(AH.HasFullCommoditySearchResults and AH.HasFullCommoditySearchResults(itemID))) }
    for index = 1, math.min(count, 3) do
        local okInfo, info = call(AH.GetCommoditySearchResultInfo, itemID, index)
        if okInfo and info then
            local row = "  unitPrice %s, quantity %s, sellers %s, containsOwnerItem %s, own quantity %s"
            lines[#lines + 1] = row:format(money(info.unitPrice), tostring(info.quantity),
                tostring(info.totalNumberOfOwners), yesNo(info.containsOwnerItem), tostring(info.numOwnerItems))
        end
    end
    recordSearch(itemID, lines)
end

local function onItemResults(key)
    local AH = C_AuctionHouse
    if type(key) ~= "table" or not key.itemID then return end
    local ok, count = call(AH and AH.GetNumItemSearchResults, key)
    if not ok or not count or count == 0 then return end
    noteClass(key.itemID, false, "C_AuctionHouse.GetNumItemSearchResults (search result)")
    local lines = { ("item %s: SINGLE ITEM, %d auctions, item level %s, suffix %s"):format(itemLabel(key.itemID),
        count, tostring(key.itemLevel), tostring(key.itemSuffix)) }
    for index = 1, math.min(count, 3) do
        local okInfo, info = call(AH.GetItemSearchResultInfo, key, index)
        if okInfo and info then
            lines[#lines + 1] = ("  buyout %s, bid %s, quantity %s, containsOwnerItem %s"):format(
                money(info.buyoutAmount), money(info.bidAmount), tostring(info.quantity),
                yesNo(info.containsOwnerItem))
        end
    end
    recordSearch(key.itemID, lines)
end

-- Own auctions ----------------------------------------------------------------------------------------------------
local function statusName(status)
    local enum = Enum and Enum.AuctionStatus
    if enum then
        for name, value in pairs(enum) do if value == status then return name end end
    end
    return "status " .. tostring(status)
end

local function collectOwned()
    local AH = C_AuctionHouse
    local ok, count = call(AH and AH.GetNumOwnedAuctions)
    if not ok or type(count) ~= "number" then
        return D.put("owned", { "GetNumOwnedAuctions is not available" }, false)
    end
    local lines, byStatus, soldLines = {}, {}, {}
    local asGiven, timesQuantity, noBuyout, stacks = 0, 0, 0, 0
    for index = 1, count do
        local okInfo, info = call(AH.GetOwnedAuctionInfo, index)
        if okInfo and type(info) == "table" then
            local name = statusName(info.status)
            byStatus[name] = (byStatus[name] or 0) + 1
            local itemID = info.itemKey and info.itemKey.itemID
            local quantity = info.quantity or 1
            if quantity > 1 then stacks = stacks + 1 end
            local active = name == "Active"
            if active and info.buyoutAmount and info.buyoutAmount > 0 then
                asGiven = asGiven + info.buyoutAmount
                timesQuantity = timesQuantity + info.buyoutAmount * quantity
            elseif active then
                noBuyout = noBuyout + 1
            end
            if index <= MAX_OWNED then
                local okKey, keyInfo = call(AH.GetItemKeyInfo, info.itemKey)
                if okKey and type(keyInfo) == "table" then
                    noteClass(itemID, keyInfo.isCommodity, "C_AuctionHouse.GetOwnedAuctionInfo + GetItemKeyInfo")
                end
                lines[#lines + 1] = ("  id %s, item %s, commodity %s, %s, quantity %d, buyout %s, bid %s, "
                    .. "time left %s s (band %s), has bidder %s"):format(tostring(info.auctionID), tostring(itemID),
                    yesNo(okKey and keyInfo and keyInfo.isCommodity), name, quantity, money(info.buyoutAmount),
                    money(info.bidAmount), tostring(info.timeLeftSeconds), tostring(info.timeLeft),
                    yesNo(info.bidder ~= nil))
            end
            if name == "Sold" then
                -- every plain field the client delivers for a sold entry, so the price meaning can be checked
                local fields = {}
                for key, value in pairs(info) do
                    local kind = type(value)
                    if kind == "number" or kind == "boolean" then -- no names
                        fields[#fields + 1] = tostring(key) .. "=" .. tostring(value)
                    end
                end
                table.sort(fields)
                soldLines[#soldLines + 1] = ("  sold id %s: %s"):format(tostring(info.auctionID),
                    table.concat(fields, ", "))
            end
        end
    end
    local summary = { ("auctions listed: %d; with a quantity above 1: %d"):format(count, stacks) }
    for name, number in pairs(byStatus) do summary[#summary + 1] = ("status %s: %d"):format(name, number) end
    summary[#summary + 1] = ("expired auctions: %s"):format("not part of this list unless a status says so")
    summary[#summary + 1] = ("active without buyout: %d"):format(noBuyout)
    summary[#summary + 1] = ("value of active buyouts, both readings: %s if buyoutAmount is per auction, "
        .. "%s if it is per piece"):format(money(asGiven), money(timesQuantity))
    for _, line in ipairs(soldLines) do summary[#summary + 1] = line end
    summary[#summary + 1] = "SOLD commodity: buyoutAmount is the TOTAL of the sold pieces (seen: one auction "
        .. "listed twice, sold quantity 4 with 120332 next to the active rest with 30083). Check it against the sale "
        .. "invoice: its bid should equal this buyoutAmount"
    summary[#summary + 1] = "CONFIRMED for commodities: ACTIVE buyoutAmount is the price of ONE piece (item 7079: "
        .. "quantity 4, buyoutAmount 402 = 1608 in the full scan). "
        .. "NOT confirmed for non-commodities with a quantity above 1: "
        .. "those are kept apart in the assets section and never added to a total"
    for _, line in ipairs(lines) do summary[#summary + 1] = line end
    D.put("owned", summary, count > 0)
end

local function queryOwned()
    local AH = C_AuctionHouse
    if not (ahOpen() and AH and AH.QueryOwnedAuctions) then return end
    if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then return end
    pcall(AH.QueryOwnedAuctions, {})
end

-- Mailbox ----------------------------------------------------------------------------------------------------------
local mailOpen = false
if addon.modules and addon.modules.hooks then
    addon.modules.hooks("scanner", nil, function() mailOpen = false end)
end

local function collectMail()
    if not (GetInboxNumItems and GetInboxHeaderInfo) then
        return D.put("mail", { "the inbox calls are not available" }, false)
    end
    local shown, total = GetInboxNumItems()
    shown, total = shown or 0, total or shown or 0
    -- 0.1.225: one snapshot of the mails that exist NOW. Nothing accumulates between visits, so the same mail seen by
    -- several events (or again after the item name has loaded) is listed once; two real sales with equal figures are
    -- two mails and stay two lines. The deduplication of the fee samples is a different thing (Economy.lua).
    local withMoney, moneySum, invoiceMissing, kinds = 0, 0, 0, {}
    local invoiceLines = {}
    for index = 1, shown do
        local _, _, _, subject, amount, _, _, items = GetInboxHeaderInfo(index)
        amount = amount or 0
        if amount > 0 then withMoney, moneySum = withMoney + 1, moneySum + amount end
        local kind = addon.assets.mailKind(subject)
        if kind then
            local label = kind .. ((items or 0) > 0 and " (with items)" or "")
            kinds[label] = (kinds[label] or 0) + 1
        end
        if GetInboxInvoiceInfo then
            local invoiceType, item, _, bid, buyout, deposit, consignment, delay, hour, minute, count =
                GetInboxInvoiceInfo(index)
            if invoiceType then
                local line = ("mail %d: %s: item %s, count %s, bid %s, buyout %s, deposit %s, consignment %s, "
                    .. "mail money %s, delay %s, eta %s:%s"):format(index, invoiceType,
                    item and "named" or "no name yet", tostring(count), money(bid), money(buyout), money(deposit),
                    money(consignment), money(amount), tostring(delay), tostring(hour), tostring(minute))
                if invoiceType == "seller" and type(bid) == "number" and bid > 0 and deposit and consignment then
                    line = line .. (", bid+deposit-consignment %s (%s), cut %.2f %% of bid, "
                        .. "floor(bid*5/100) %s"):format(
                        money(bid + deposit - consignment),
                        bid + deposit - consignment == amount and "matches the mail money" or "DIFFERS",
                        consignment * 100 / bid, money(math.floor(bid * 5 / 100)))
                    if addon.RecordAuctionInvoice then addon.RecordAuctionInvoice(bid, deposit, consignment, amount) end
                end
                invoiceLines[#invoiceLines + 1] = line
            elseif kind == "sold" then
                invoiceMissing = invoiceMissing + 1
            end
        end
    end
    local lines = { ("mails loaded %d of %d; with money %d (together %s)"):format(shown, total, withMoney,
        money(moneySum)), shown >= total and "mailbox snapshot: complete"
        or "mailbox snapshot: PARTIAL, sums are a lower bound" }
    local order = {}
    for label in pairs(kinds) do order[#order + 1] = label end
    table.sort(order)
    for _, label in ipairs(order) do lines[#lines + 1] = ("  auction mail %s: %d"):format(label, kinds[label]) end
    lines[#lines + 1] = ("GetInboxInvoiceInfo: %s; sale mails without invoice data: %d (open them yourself)"):format(
        type(GetInboxInvoiceInfo), invoiceMissing)
    local measured, samples = nil, 0
    if addon.MeasuredAuctionCut then measured, samples = addon.MeasuredAuctionCut() end
    lines[#lines + 1] = ("usable sale invoices for the cut in this market: %d; measured cut: %s"):format(samples,
        measured and (measured .. " %") or "not established (needs 3 that agree)")
    lines[#lines + 1] = ("invoices in the mailbox now (%d):"):format(#invoiceLines)
    for _, line in ipairs(invoiceLines) do lines[#lines + 1] = "  " .. line end
    D.put("mail", lines, shown > 0 or #invoiceLines > 0)
end

-- General facts and price comparison --------------------------------------------------------------------------------
local function functionNames(object)
    local names = {}
    for name, value in pairs(object or {}) do
        if type(value) == "function" then names[#names + 1] = tostring(name) end
    end
    table.sort(names)
    return #names > 0 and table.concat(names, ", ") or "none"
end

local function collectGeneral()
    local lines = {}
    local function add(line) lines[#lines + 1] = line end
    local meta = C_AddOns and C_AddOns.GetAddOnMetadata
    add("ForeverCraft " .. tostring(meta and meta("ForeverCraft", "Version") or "?"))
    if GetBuildInfo then
        local version, build, _, interface = GetBuildInfo()
        add(("client %s build %s interface %s, locale %s"):format(tostring(version), tostring(build),
            tostring(interface), GetLocale and GetLocale() or "?"))
    end
    add(("realm %s, market %s, time %s, auction house open %s"):format(tostring(prices.realmName()),
        prices.marketKey(), date("%Y-%m-%d %H:%M:%S", time()), yesNo(ahOpen())))
    local market = prices.market(prices.marketKey())
    local full = market and market.full
    add(full and ("last complete scan %s (%s old): %d auctions, %d items"):format(date("%Y-%m-%d %H:%M", full.at),
        prices.ageText(math.max(0, time() - full.at)), full.auctions or 0, full.items or 0)
        or "no complete scan stored for this market")
    if addon.auctionScan then
        addon.auctionScan.diagnose(function(...) add(table.concat({ ... }, " ")) end)
    end
    add("TSM_API functions: " .. functionNames(rawget(_G, "TSM_API")))
    add("Auctionator.API.v1 functions: " .. functionNames(Auctionator and Auctionator.API and Auctionator.API.v1))
    add("AucAdvanced.API functions: " .. functionNames(AucAdvanced and AucAdvanced.API))
    add("price source order: " .. table.concat(prices.order(), ", "))
    if addon.AuctionCut then
        local multiplier, status, origin = addon.AuctionCut()
        add(("auction house cut used: %.1f %% (%s, %s); deposit: not part of it"):format((1 - multiplier) * 100,
            status, origin))
    end
    D.put("general", lines, true)
end

local TSM_PROBES = { "DBMarket", "DBMinBuyout", "DBRegionMarketAvg", "DBRecent", "DBRegionSaleRate",
    "DBRegionSoldPerDay" }

local function craftedExamples(limit)
    local found = {}
    local book, inventory = addon.recipeBook, addon.inventory
    if not (book and book.byProfession and inventory) then return found end
    local key = inventory.currentKey()
    local character = key and inventory.db().characters[key]
    local ids = {}
    for professionID in pairs(character and character.professions or {}) do ids[#ids + 1] = professionID end
    table.sort(ids)
    for _, professionID in ipairs(ids) do
        for _, recipeID in ipairs(book.byProfession(professionID)) do
            local record = book.get(recipeID)
            if record and record.outputItemID then
                found[#found + 1] = record.outputItemID
                if #found >= limit then return found end
                break
            end
        end
    end
    return found
end

local function collectPrices()
    local items, seen = {}, {}
    local function want(itemID)
        if itemID and not seen[itemID] and #items < 8 then seen[itemID], items[#items + 1] = true, itemID end
    end
    for _, itemID in ipairs(craftedExamples(2)) do want(itemID) end
    local reps = representatives()
    for _, kind in ipairs(KINDS) do want(reps[kind[1]]) end
    if #items == 0 then return D.put("prices", { "no example item known yet" }, false) end
    local lines, priced = {}, 0
    for _, itemID in ipairs(items) do
        lines[#lines + 1] = "item " .. itemLabel(itemID)
        for _, source in ipairs(prices.SOURCES) do
            local state
            if not prices.available(source) then state = "not installed"
            elseif not prices.enabled(source) then state = "switched off in the settings"
            else
                local info = prices.probe(source, itemID)
                if info then
                    priced = priced + 1
                    state = ("%s per piece, %s%s, age %s, status %s, recommendable %s, quantity unknown"):format(
                        money(info.unit), info.kind == "offer" and "listing seen" or "market value",
                        info.detail and (" " .. info.detail) or "",
                        info.age and (math.floor(info.age) .. " s") or "unknown", info.status, yesNo(info.reliable))
                else
                    state = source == "ForeverCraft" and "no price for this item in the own scan" or "no price"
                end
            end
            lines[#lines + 1] = ("  %s: %s"):format(source, state)
        end
        local api = rawget(_G, "TSM_API")
        if prices.tsmAvailable() then
            local parts = {}
            local itemString = "i:" .. itemID
            for _, expression in ipairs(TSM_PROBES) do
                local okValid, valid = call(api.IsCustomPriceValid, expression)
                local ok, value = call(api.GetCustomPriceValue, expression, itemString)
                parts[#parts + 1] = ("%s=%s%s"):format(expression, ok and tostring(value) or "error",
                    okValid and valid == false and " (invalid)" or "")
            end
            lines[#lines + 1] = "  TSM raw: " .. table.concat(parts, ", ")
        end
    end
    D.put("prices", lines, priced > 0)
end

-- Assets: what the finances tab counts, and where double counting could hide ---------------------------------------
local function collectAssets()
    local assets = addon.assets
    if not assets then return D.put("assets", { "Assets.lua is not loaded" }, false) end
    local key = addon.inventory and addon.inventory.currentKey()
    if not key then return D.put("assets", { "no character" }, false) end
    if ahOpen() then pcall(assets.captureOwned) end
    local at = time()
    local a, m = assets.auctions(key, nil, at), assets.mail(key)
    local pending = assets.pending(a, m, assets.store(key).takenSold)
    local lines = {}
    local function add(line) lines[#lines + 1] = line end
    if a then
        add(("own auctions read %s ago (%s)"):format(prices.ageText(a.age) or "?",
            a.failedAt and ("last attempt failed: " .. tostring(a.failedWhy)) or "last read complete"))
        add(("active confirmed: %d, gross %s, estimated cut %s, estimated net %s"):format(a.active, money(a.gross),
            money(a.fee), money(a.net)))
        add(("active without buyout: %d; active with unconfirmed price meaning (non-commodity, quantity above 1): "
            .. "%d (raw %s, not counted)"):format(a.noBuyout, a.unconfirmed, money(a.unconfirmedRaw)))
        add(("expired %d, cancelled %d, state unknown %d; time left estimated from a band: %d"):format(a.expired,
            a.cancelled, a.unknown, a.estimatedTime))
        add(("sold auctions in the list: %d, gross %s, estimated net %s, price unclear %d"):format(
            a.sold, money(a.soldGross), money(a.soldNet), a.soldUnconfirmed))
    else
        add("own auctions: never read for this market (open the auction house)")
    end
    if m then
        add(("mailbox read %s ago: %d of %d loaded (%s)"):format(prices.ageText(at - m.at) or "?", m.shown, m.total,
            m.complete and "complete" or "PARTIAL, figures are a lower bound"))
        add(("delivered sale mails: %d, money %s; of these invoices %d: gross %s, deposits returned %s, cut %s"):format(
            m.soldMails, money(m.soldMoney), m.invoices, money(m.gross), money(m.deposit), money(m.fee)))
        add(("other mail money: %d mails, %s"):format(m.otherMails, money(m.otherMoney)))
        add(("pending invoices (seller_temp_invoice, UNCONFIRMED): %d, %s; mails not assignable: %d"):format(
            m.tempCount, money(m.tempNet), m.unmatched))
    else
        add("mailbox: never read (open the mailbox)")
    end
    add(("proceeds on their way counted: %s from %s (%d); not added: %d%s"):format(money(pending.value),
        pending.source or "no source", pending.count, pending.notAdded,
        pending.duplicateRisk and " - DOUBLE COUNTING RISK recognised, the second source is left out" or ""))
    D.put("assets", lines, a ~= nil or m ~= nil)
end

-- My auctions: the figures of the list, cost bases and the events that feed it ----------------------------------------
local BOOK_EVENTS = { "AUCTION_HOUSE_SHOW (owned query)", "OWNED_AUCTIONS_UPDATED", "AUCTION_CANCELED",
    "AUCTION_HOUSE_AUCTION_CREATED", "COMMODITY_SEARCH_RESULTS_UPDATED", "MAIL_INBOX_UPDATE" }
local MAX_BOOK_SAMPLES = 3

local function collectBook()
    local assets = addon.assets
    if not (assets and assets.book) then return D.put("book", { "AuctionBook.lua is not loaded" }, false) end
    local key = addon.inventory and addon.inventory.currentKey()
    if not key then return D.put("book", { "no character" }, false) end
    local at = time()
    local t = assets.book(key, nil, at)
    if not t then
        return D.put("book", { "own auctions never read for this market (open the auction house)" }, false)
    end
    local lines = {}
    local function add(line) lines[#lines + 1] = line end
    add(("read %s ago; active %d (quantity %d), sold/pending %d, expired %d, unconfirmed %d, without buyout %d"):format(
        prices.ageText(at - t.meta.at) or "?", t.active, t.quantity, t.sold, t.expired, t.unconfirmed, t.noBuyout))
    add(("gross %s, cut %s, net %s, tied-up capital %s, known deposits %s (%d of %d)"):format(money(t.gross),
        money(t.fee), money(t.net), money(t.capital), money(t.deposit), t.depositKnown, t.active))
    add(("profit %s over %d auctions with a usable cost basis%s"):format(money(t.profit), t.profitRows,
        t.profitEstimated and " (partly estimated)" or ""))
    add(("cost bases: known %d, estimated %d, unknown %d"):format(t.capitalKnown, t.capitalEstimated, t.costUnknown))
    add(("proceeds on their way %s (%d), not assignable %d%s%s"):format(money(t.pending.value), t.pending.count,
        t.pending.notAdded, t.pending.ambiguous and ", AMBIGUOUS" or "",
        t.pending.duplicateRisk and ", DOUBLE COUNTING RISK recognised" or ", no double counting"))
    add("events used: " .. table.concat(BOOK_EVENTS, ", "))
    add("not confirmed on the client: the sale invoice of a partly sold auction, AUCTION_CANCELED, "
        .. "AUCTION_HOUSE_AUCTION_CREATED")
    for i = 1, math.min(MAX_BOOK_SAMPLES, #t.rows) do
        local r = t.rows[i]
        add(("sample %d: item %s, quantity %s, unit %s, state %s, left %s (%s), cost %s%s"):format(i,
            tostring(r.itemID), tostring(r.quantity), tostring(r.unit), tostring(r.state), tostring(r.left),
            tostring(r.accuracy), tostring(r.cost and r.cost.total),
            r.cost and r.cost.estimate and " estimated" or ""))
    end
    D.put("book", lines, true)
end

-- Price levels, purchases, crafting costs, cost lots and coverage (0.1.227) ------------------------------------------------
local function costKey() return addon.inventory and addon.inventory.currentKey and addon.inventory.currentKey() end

local function stat(c, name) return c and c.stats and c.stats[name] or 0 end

local function collectLevels()
    local pb = prices.levels
    if not pb then return D.put("levels", { "PriceBook.lua is not loaded" }, false) end
    local s = pb.stats()
    local lines = {}
    local function add(line) lines[#lines + 1] = line end
    local market = prices.market(prices.marketKey())
    local full = market and market.full
    add(("items with price levels: %d (search records %d, full scan records %d); stored levels: %d"):format(s.items,
        s.searchRecords, s.fullRecords, s.levels))
    add(("complete records: %d, incomplete: %d, cut off at the storage limit: %d, indivisible (lots): %d, price meaning unconfirmed: %d"):format(
        s.complete, s.incomplete, s.truncated, s.lots, s.unconfirmed))
    add(("own pieces recognised in the stored levels: %d (search: measured by the client; full scan: by name %s, otherwise from the own auction list)"):format(
        s.own, tostring(full and full.levelsOwnNames or 0)))
    add(("limits: %d levels or %d pieces of depth per item, %d search items, %d scan items; wanted list: %d items, %s"):format(
        pb.LIMITS.levels, pb.LIMITS.depth, pb.LIMITS.searchItems, pb.LIMITS.fullItems, pb.wantedState.count,
        pb.wantedState.complete and "complete" or "NOT complete"))
    add(("last full scan wrote levels for %s items%s"):format(tostring(full and full.levels or "no"),
        full and full.levelsPartial and " (wanted list was incomplete at that time)" or ""))
    add("events used: COMMODITY_SEARCH_RESULTS_UPDATED, ITEM_SEARCH_RESULTS_UPDATED, REPLICATE_ITEM_LIST_UPDATE (no request of its own)")
    add("APIs used: C_AuctionHouse.GetNumCommoditySearchResults / GetCommoditySearchResultInfo / HasFullCommoditySearchResults, "
        .. "GetNumItemSearchResults / GetItemSearchResultInfo / HasFullItemSearchResults, GetItemKeyInfo, GetItemCommodityStatus (item location)")
    for _, sample in ipairs(pb.samples(3)) do
        add(("sample item %d: %s record, complete %s, lots %s, levels %d (stored %d), depth %s, first levels: %s"):format(
            sample.itemID, sample.source, yesNo(sample.complete), yesNo(sample.lots), sample.levels, sample.stored,
            tostring(sample.depth), sample.first))
        local quote = prices.quote(sample.itemID, 20)
        add(("  quote of 20: evaluated %d, missing %d, total %s, capital %s, quality %s, exact %s, reasons %s"):format(
            quote.evaluated, quote.missing, money(quote.total), money(quote.capital), tostring(quote.quality),
            yesNo(quote.exact), table.concat(quote.reasons, "/")))
    end
    D.put("levels", lines, s.items > 0)
end

local function collectPurchases()
    local c = addon.costing and addon.costing.root(costKey())
    if not c then return D.put("purchases", { "no cost data for this character" }, false) end
    local lines = {}
    local function add(line) lines[#lines + 1] = line end
    add(("auction purchases recorded %d (failed %d, cancelled %d, abandoned %d, not assignable %d, price mismatch %d, duplicate events ignored %d)"):format(
        stat(c, "purchasesRecorded"), stat(c, "purchasesFailed"), stat(c, "purchasesCancelled"),
        stat(c, "purchasesAbandoned"), stat(c, "purchasesUnassigned"), stat(c, "purchasesMismatch"), stat(c, "duplicates") + stat(c, "duplicateEvents")))
    add(("merchant purchases recorded %d (failed %d, not assignable %d, paid with something else than money %d)"):format(
        stat(c, "merchantRecorded"), stat(c, "merchantFailed"), stat(c, "merchantUnassigned"), stat(c, "merchantNotMoney")))
    add("events used: COMMODITY_PRICE_UPDATED, COMMODITY_PURCHASE_SUCCEEDED, COMMODITY_PURCHASED, COMMODITY_PURCHASE_FAILED, "
        .. "AUCTION_HOUSE_PURCHASE_COMPLETED, ITEM_PURCHASED, AUCTION_HOUSE_POST_ERROR; read-only hooks: C_AuctionHouse.StartCommoditiesPurchase / "
        .. "ConfirmCommoditiesPurchase / CancelCommoditiesPurchase / PlaceBid, BuyMerchantItem, TakeInboxItem, AutoLootMailItem")
    add("NOT confirmed on the client: the order and payload of the purchase events, whether COMMODITY_PRICE_UPDATED arrives before the confirmation, "
        .. "whether GetMoney already shows the payment one second after the success event, ITEM_PURCHASED / AUCTION_HOUSE_PURCHASE_COMPLETED for single items")
    local cc = addon.costCapture
    for _, kind in ipairs({ "purchase", "merchant" }) do
        for _, line in ipairs(cc and cc.samples[kind] or {}) do add(kind .. " sample: " .. line) end
    end
    D.put("purchases", lines, stat(c, "purchasesRecorded") + stat(c, "merchantRecorded") + stat(c, "purchasesUnassigned")
        + stat(c, "purchasesFailed") + stat(c, "merchantUnassigned") > 0)
end

local function collectCrafting()
    local c = addon.costing and addon.costing.root(costKey())
    if not c then return D.put("crafting", { "no cost data for this character" }, false) end
    local lines = {}
    local function add(line) lines[#lines + 1] = line end
    add(("crafts recorded %d (with a part of the cost basis missing %d), cancelled or nothing used %d, partial queue %d, unclear %d, no cost basis at all %d"):format(
        stat(c, "craftsRecorded"), stat(c, "craftsPartialBasis"), stat(c, "craftsCancelled"), stat(c, "craftsPartial"),
        stat(c, "craftsUnclear"), stat(c, "craftsNoBasis")))
    add("events used: UNIT_SPELLCAST_START / SUCCEEDED / INTERRUPTED / FAILED / FAILED_QUIET (player, spell id = recipe id as in the workshop log); "
        .. "the cost is only passed on when the bags show reagents used and the item received as the recipe says")
    add("NOT confirmed on the client: that every craft sends START and SUCCEEDED with the recipe id, when the bags change after a craft, "
        .. "recipes with variable output or optional reagents (these are never booked)")
    local cc = addon.costCapture
    for _, line in ipairs(cc and cc.samples.craft or {}) do add("craft sample: " .. line) end
    D.put("crafting", lines, stat(c, "craftsRecorded") + stat(c, "craftsUnclear") + stat(c, "craftsCancelled") > 0)
end

local function collectLots()
    local costing = addon.costing
    local key = costKey()
    local c = costing and costing.root(key)
    if not c then return D.put("lots", { "no cost data for this character" }, false) end
    local s = costing.coverage(key)
    local lines = {}
    local function add(line) lines[#lines + 1] = line end
    add(("open lots %d for %d items, %d pieces; money really spent %s; estimated parts %s (never added to the money)"):format(
        s.lots, s.items, s.qty, money(s.cash), money(s.estimated)))
    add(("lots with a part without any basis: %d; reserved by auctions: %d auctions, %d pieces; holds waiting for their auction: %d"):format(
        s.gapLots, s.reserved, s.reservedQty, s.holds))
    add(("settled sales %d (presumed %d), released lots %d, merged lots %d, latest sales kept: %d (limit 60)"):format(
        stat(c, "settled"), stat(c, "settledPresumed"), stat(c, "released"), stat(c, "merged"), s.realized))
    local shown = 0
    for _, itemID in ipairs(costing.itemsWithLots(key)) do
        if shown >= 3 then break end
        shown = shown + 1
        local lot = costing.sample(key, itemID)
        local pool = costing.pool(key, itemID)
        add(("sample item %d: %d lots, %d pieces, total %s; oldest lot %d pieces for %s (%s, %s, %s)"):format(itemID,
            pool.lots, pool.qty, money(pool.total), lot.qty, money(lot.total), tostring(lot.kind), tostring(lot.src),
            tostring(lot.q)))
    end
    D.put("lots", lines, s.lots > 0 or s.reserved > 0 or stat(c, "settled") > 0)
end

local function collectCoverage()
    local costing = addon.costing
    local key = costKey()
    local c = costing and costing.root(key)
    if not c then return D.put("coverage", { "no cost data for this character" }, false) end
    local s = costing.coverage(key)
    local lines = {}
    local function add(line) lines[#lines + 1] = line end
    add(("stock of items that have lots: %d pieces, of these with a recorded cost basis %d (%s)"):format(s.stock, s.covered,
        s.stock > 0 and ("%d %%"):format(math.floor(s.covered * 100 / s.stock + 0.5)) or "no stock"))
    add(("stock deviations: %d times pieces left without a record, %d pieces taken out of the oldest lots"):format(
        stat(c, "unexplained"), stat(c, "unexplainedQty")))
    local reasons = {}
    local t = addon.assets.book(key, nil, time())
    if t then
        add(("own auctions: cost basis known %d, estimated %d, unknown %d"):format(t.capitalKnown, t.capitalEstimated, t.costUnknown))
        add(("tied-up capital %s: known money %s, estimated %s"):format(money(t.capital), money(t.costKnown), money(t.costEstimated)))
        for _, row in ipairs(t.rows) do
            if row.cost and row.cost.kind == "unknown" then
                local why = row.cost.detail == "partial" and "recorded cost covers only part of the pieces or has a part without basis"
                    or "no lot and no usable estimate (no recipe price, no market price)"
                reasons[why] = (reasons[why] or 0) + 1
            end
        end
        for why, number in pairs(reasons) do add(("reason for missing cost basis (%d auctions): %s"):format(number, why)) end
    else
        add("own auctions never read for this market")
    end
    add("pieces that were in the bags before recording started have no lot: their cost stays unknown, never zero; goods received by mail or trade get no cost basis")
    D.put("coverage", lines, true)
end

-- 0.1.231: figures of the crafting profit analysis and the traceable calculation of the selected recipe
local function collectCraftProfit()
    local board = addon.craftBoard
    if not (board and board.diagnosisLines) then return end
    local lines = board.diagnosisLines()
    lines[#lines + 1] = "selected recipe:"
    for _, line in ipairs(board.traceLines(board.selected)) do lines[#lines + 1] = line end
    D.put("craftprofit", lines, board.selected ~= nil)
end

-- Report ----------------------------------------------------------------------------------------------------------
-- Collects what can be read right now; earlier data of places that are not open stays.
function D.collect()
    for _, step in ipairs({ collectGeneral, collectCommodity, collectPrices, collectAssets, collectBook, collectLevels, collectPurchases,
        collectCrafting, collectLots, collectCoverage, collectCraftProfit }) do
        local ok, err = pcall(step)
        if not ok then D.put("general", { "collecting failed: " .. tostring(err) }, false) end
    end
    if ahOpen() then
        pcall(collectOwned)
        queryOwned()
    end
    if mailOpen then pcall(collectMail) end
end

function D.text()
    local sections = store().sections
    local out = { "ForeverCraft auction house diagnosis - no player names or mail texts are included", "",
        "Checks:" }
    for _, section in ipairs(SECTIONS) do
        local data = sections[section.id]
        out[#out + 1] = data and data.good and ("  [done] %s (%s)"):format(section.title,
            date("%Y-%m-%d %H:%M", data.at)) or ("  [open] %s - %s"):format(section.title, section.how)
    end
    for _, section in ipairs(SECTIONS) do
        local data = sections[section.id]
        out[#out + 1] = ""
        out[#out + 1] = "== " .. section.title
        if data then
            out[#out + 1] = ("recorded %s%s%s"):format(date("%Y-%m-%d %H:%M:%S", data.at),
                data.good and "" or " (no usable data)",
                data.missed and (", a later attempt without data was ignored " .. date("%H:%M", data.missed)) or "")
            for _, line in ipairs(data.lines) do out[#out + 1] = line end
        else
            out[#out + 1] = "not checked yet"
        end
    end
    return table.concat(out, "\n")
end

local window
local function paint() window.setReport(text("adTitle"), text("adHint"), D.text()) end

local function build()
    window = addon.CreateReportWindow({ width = 640, height = 520, buttons = {
        { text = text("adSelect"), width = 150, onClick = function(self) self.selectAll() end },
        { text = text("adRefresh"), onClick = function() D.collect() paint() end },
        { text = text("adReset"), onClick = function() D.reset() D.collect() paint() end },
        { text = text("adClose"), onClick = function(self) self:Hide() end },
    } })
    D.window = window
    if addon.windows then addon.windows.attach("auctionDiag", window) end
end

function D.show()
    D.collect()
    if not window then build() end
    paint()
    window:Show()
    window.selectAll()
end

local function refreshShown()
    if not (window and window.IsShown and window:IsShown()) then return end
    -- data that arrives late must not undo the selection the player is about to copy
    local selected = window.edit.HasFocus and window.edit:HasFocus()
    paint()
    if selected then window.selectAll() end
end

-- Events: passive, only while the scanner module runs ---------------------------------------------------------------
if CreateFrame then
    local frame = CreateFrame("Frame")
    addon.modules.listen("scanner", frame, { "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED",
        "OWNED_AUCTIONS_UPDATED", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED" })
    frame:SetScript("OnEvent", function(_, event, arg)
        if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then onCommodityResults(arg)
        elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then onItemResults(arg)
        elseif event == "OWNED_AUCTIONS_UPDATED" then collectOwned()
        elseif event == "MAIL_CLOSED" then mailOpen = false
        else
            mailOpen = true
            collectMail()
        end
        refreshShown()
    end)
end
