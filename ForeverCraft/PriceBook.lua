local _, addon = ...

-- Price levels and quantity-dependent buying prices (0.1.227). The own auction house scan knew the cheapest unit price
-- of an item; a real purchase of 1100 pieces runs through many price levels. This file keeps the levels (price, quantity,
-- own share) for the items that matter and answers "what does it cost to buy n pieces" with prices.quote.
--
-- Where the levels come from (never from a background scan, never from a request of its own):
--   search   the result of a search the player (or the list rescan) already made: complete when the client says so
--   full     the full scan (ReplicateItems), kept only for items of known recipes, the shopping list, own auctions and
--            items with cost lots; the stored depth is limited and a cut-off list is never treated as the whole market
-- A historical or computed market value (TSM, Auctioneer) is no proof of a quantity and never enters a quote.
--
-- Storage (inside the market of ForeverCraftPrices): market.book[itemID] = { search = rec, full = rec } with
--   rec = { at, commodity = true|false|nil, complete, lots, ownMode, lv = { u, q, o, n, w, u, q, o, n, w, ... },
--           nLevels, depth, trunc, gap, unconfirmed, rounded, variant }
-- lv is a flat list of five numbers per level (price, quantity, own quantity, offers, owners; 0 = unknown), sorted by
-- the unit price. For divisible goods (commodities) u is the price of one piece; for indivisible goods (lots) u is the
-- price of the whole lot and q its quantity.

local prices = addon.prices
local pb = {}
prices.levels = pb

local STRIDE = 5
local MAX_LEVELS, MIN_LEVELS, DEPTH_QTY = 16, 3, 2000
local MAX_READ = 400                  -- rows read from one search result
local MAX_SEARCH_ITEMS, MAX_FULL_ITEMS = 160, 4000
local KEEP_SECONDS = 7 * 86400
pb.LIMITS = { levels = MAX_LEVELS, depth = DEPTH_QTY, searchItems = MAX_SEARCH_ITEMS, fullItems = MAX_FULL_ITEMS }

-- Storage ---------------------------------------------------------------------------------------------------------
local function bookOf(marketKey, create)
    local market = prices.market(marketKey or prices.marketKey(), create)
    if not market then return end
    if type(market.book) ~= "table" then
        if not create then return end
        market.book = {}
    end
    return market.book
end
pb.root = bookOf

local function entryOf(itemID, marketKey, create)
    local book = bookOf(marketKey, create)
    if not book then return end
    local entry = book[itemID]
    if not entry and create then
        entry = {}
        book[itemID] = entry
    end
    return entry
end

-- Cache of answered quotes: one table per item so that a changed item is dropped without touching the others.
local memo = {}
function pb.invalidate(itemID)
    if itemID then memo[itemID] = nil else memo = {} end
end
do
    local original = prices.invalidate
    prices.invalidate = function(...)
        memo = {}
        return original(...)
    end
end

-- Commodity status ----------------------------------------------------------------------------------------------------
-- Only observed facts count: a commodity search result (commodity), an item search result (single item), the client's
-- own answer for an item key (GetItemKeyInfo.isCommodity) or for an item in the bags (GetItemCommodityStatus takes an
-- item location). The facts are kept in ForeverCraftPrices.classes because the class of an item does not change.
-- An item without such a fact stays unknown; nothing is inferred from the stack size.
local MAX_CLASSES = 3000
local function classes()
    local db = prices.db()
    if type(db.classes) ~= "table" then db.classes = {} end
    return db.classes
end

function pb.noteClass(itemID, commodity)
    if type(itemID) ~= "number" or type(commodity) ~= "boolean" then return end
    local store = classes()
    if store[itemID] == nil then
        store.count = (store.count or 0)
        if store.count >= MAX_CLASSES then return end
        store.count = store.count + 1
    end
    store[itemID] = commodity
end

local function commodityOf(itemID)
    local known = classes()[itemID]
    if known ~= nil then return known end
    local AH = rawget(_G, "C_AuctionHouse")
    if AH and AH.GetItemKeyInfo and AH.MakeItemKey then
        local okKey, key = pcall(AH.MakeItemKey, itemID)
        local ok, info = pcall(AH.GetItemKeyInfo, okKey and key or nil)
        if ok and type(info) == "table" and type(info.isCommodity) == "boolean" then
            pb.noteClass(itemID, info.isCommodity)
            return info.isCommodity
        end
    end
end
pb.commodityOf = commodityOf

-- Items that lie in the bags: the client names their status itself
function pb.classifyBags()
    local AH = rawget(_G, "C_AuctionHouse")
    local enum = Enum and Enum.ItemCommodityStatus
    if not (AH and AH.GetItemCommodityStatus and enum and ItemLocation and C_Container) then return 0 end
    local found = 0
    for bag = 0, (NUM_BAG_SLOTS or 4) + 1 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local itemID = info and info.itemID
            if itemID and classes()[itemID] == nil then
                local okLoc, location = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
                local ok, status = pcall(AH.GetItemCommodityStatus, okLoc and location or nil)
                if ok then
                    if status == enum.Commodity then pb.noteClass(itemID, true) found = found + 1
                    elseif status == enum.Item then pb.noteClass(itemID, false) found = found + 1 end
                end
            end
        end
    end
    return found
end

-- Wanted items (what the full scan keeps levels for) ------------------------------------------------------------------
local wanted, wantedState = {}, { complete = false, count = 0 }
pb.wantedState = wantedState

local function addWanted(set, itemID)
    if type(itemID) == "number" and not set[itemID] then
        set[itemID] = true
        wantedState.count = wantedState.count + 1
    end
end

local function addRecipe(set, recipeID)
    local book = addon.recipeBook
    if not (book and book.get) then return end
    local record = book.get(recipeID)
    if not record then return end
    addWanted(set, record.outputItemID)
    for itemID in pairs(record.reagents or {}) do addWanted(set, itemID) end
end

-- Materials and results of the recipes the account knows, the shopping list, own auctions, items with cost lots and
-- items that were searched before. The synchronous part is small; the recipes are walked in time slices while the
-- client prepares the list (it takes seconds), so no frame is held up.
function pb.prepare(onDone)
    wanted = {}
    wantedState.complete, wantedState.count = false, 0
    local set = wanted
    pcall(pb.classifyBags)
    for recipeID in pairs(ForeverCraftShopping or {}) do
        if type(recipeID) == "number" then addRecipe(set, recipeID) end
    end
    for _, entry in pairs(ForeverCraftShopping or {}) do
        if type(entry) == "table" and type(entry.items) == "table" then
            for itemID in pairs(entry.items) do addWanted(set, itemID) end
        end
    end
    local assets = addon.assets
    local key = addon.inventory and addon.inventory.currentKey and addon.inventory.currentKey()
    local store = assets and key and assets.store(key)
    local state = store and store.markets and store.markets[prices.marketKey()]
    for _, record in ipairs(state and state.list or {}) do addWanted(set, record.itemID) end
    if addon.costing then
        for _, itemID in ipairs(addon.costing.itemsWithLots()) do addWanted(set, itemID) end
    end
    for itemID, entry in pairs(bookOf(nil, false) or {}) do
        if entry.search then addWanted(set, itemID) end
    end
    -- learned recipes of every known character, in slices
    local queue = {}
    local characters = addon.inventory and addon.inventory.db and addon.inventory.db().characters or {}
    for _, character in pairs(characters) do
        for _, profession in pairs(character.professions or {}) do
            for recipeID in pairs(profession.learned or {}) do queue[#queue + 1] = recipeID end
        end
    end
    local position = 1
    local function slice()
        if wanted ~= set then return end   -- a newer preparation took over
        local clock = debugprofilestop
        local limit = clock and addon.perf and addon.perf.slice("background") or (clock and clock() + 4)
        local sliceStart = clock and clock()
        local steps = 0
        while position <= #queue do
            addRecipe(set, queue[position])
            position = position + 1
            steps = steps + 1
            if limit then
                if clock() >= limit then break end
            elseif steps >= 25 then
                break
            end
        end
        if sliceStart and addon.perf then addon.perf.spend(sliceStart) end
        if position > #queue then
            wantedState.complete = true
            if onDone then onDone(set) end
        else
            C_Timer.After(0, slice)
        end
    end
    slice()
    return set
end

function pb.wantedSet() return wanted end

-- Full scan staging ---------------------------------------------------------------------------------------------------
-- stage.add(itemID, count, buyout, owner) is called for every priced list entry of a wanted item. Entries of equal shape
-- are counted together, so the work per entry stays a few table operations.
function pb.newStage()
    local stage = { map = {}, wanted = wanted, items = 0, entries = 0, ownNames = 0 }
    local player = UnitName and UnitName("player") or nil
    local prefix = player and (player .. "-") or nil
    local map = stage.map
    function stage.add(itemID, count, buyout, owner)
        local shapes = map[itemID]
        if not shapes then
            shapes = {}
            map[itemID] = shapes
            stage.items = stage.items + 1
        end
        local key = buyout * 65536 + count
        local shape = shapes[key]
        if not shape then
            shape = { count, buyout, 0, 0 }
            shapes[key] = shape
        end
        shape[3] = shape[3] + 1
        stage.entries = stage.entries + 1
        if owner and player and (owner == player or owner:find(prefix, 1, true) == 1) then
            shape[4] = shape[4] + count
            stage.ownNames = stage.ownNames + count
        end
    end
    return stage
end

-- level list of one item from its shapes ---------------------------------------------------------------------------
local function pack(levels, nLevels)
    -- levels: array of { u, q, o, n, w } sorted; keep until the stored quantity is deep enough
    local flat, cum, kept = {}, 0, 0
    for _, level in ipairs(levels) do
        if kept >= MAX_LEVELS or (kept >= MIN_LEVELS and cum >= DEPTH_QTY) then break end
        flat[#flat + 1], flat[#flat + 2], flat[#flat + 3], flat[#flat + 4], flat[#flat + 5] =
            level[1], level[2], level[3], level[4], level[5]
        cum, kept = cum + level[2], kept + 1
    end
    return flat, kept < nLevels
end

local function recFromShapes(shapes, commodity)
    local list = {}
    for _, shape in pairs(shapes) do list[#list + 1] = shape end
    local rec = { lots = commodity ~= true }
    local levels = {}
    local depth, rounded, unconfirmed = 0, false, false
    if commodity == true then
        table.sort(list, function(a, b)
            local x, y = a[2] / a[1], b[2] / b[1]
            if x ~= y then return x < y end
            return a[1] > b[1]
        end)
        local byUnit = {}
        for _, shape in ipairs(list) do
            local count, buyout = shape[1], shape[2]
            if buyout % count ~= 0 then rounded = true end
            local unit = math.max(1, math.floor(buyout / count + 0.5))
            local level = byUnit[unit]
            if not level then
                level = { unit, 0, 0, 0, 0 }
                byUnit[unit] = level
                levels[#levels + 1] = level
            end
            level[2], level[3], level[4] = level[2] + count * shape[3], level[3] + shape[4], level[4] + shape[3]
            depth = depth + count * shape[3]
        end
    else
        table.sort(list, function(a, b)
            local x, y = a[2] / a[1], b[2] / b[1]
            if x ~= y then return x < y end
            return a[1] > b[1]
        end)
        for _, shape in ipairs(list) do
            local count, buyout = shape[1], shape[2]
            if count > 1 then unconfirmed = true end
            levels[#levels + 1] = { buyout, count, shape[4], shape[3], 0 }
            depth = depth + count * shape[3]
        end
    end
    rec.lv, rec.trunc = pack(levels, #levels)
    rec.nLevels, rec.depth, rec.rounded, rec.unconfirmed = #levels, depth, rounded or nil, unconfirmed or nil
    return rec
end

-- Commit of a full scan, in time slices. onDone(info) when everything is written.
function pb.commitFull(stage, at, info, onDone)
    local book = bookOf(nil, true)
    local fresh = {}
    local ids = {}
    for itemID in pairs(stage.map) do ids[#ids + 1] = itemID end
    local position, written, partialItems = 1, 0, 0
    local gap = info and info.gap or 0
    local steps, spentMs = 0, 0
    local function finishStage()
        -- items that had a full record before and are not in this scan lose it: the scan saw no offer for them
        for itemID, entry in pairs(book) do
            if entry.full and not fresh[itemID] then
                entry.full = nil
                if not entry.search then book[itemID] = nil end
            end
        end
        pb.prune(nil, at)
        memo = {}
        if onDone then onDone({ items = written, ownNames = stage.ownNames, wantedComplete = wantedState.complete,
            gap = gap, steps = steps, ms = spentMs }) end
    end
    local function slice()
        local clock = debugprofilestop
        local limit = clock and addon.perf and addon.perf.slice("levels") or (clock and clock() + 6)
        local sliceStart = clock and clock()
        local count = 0
        steps = steps + 1
        while position <= #ids do
            local itemID = ids[position]
            position = position + 1
            local commodity = commodityOf(itemID)
            local rec = recFromShapes(stage.map[itemID], commodity)
            rec.at, rec.commodity, rec.complete = at, commodity, true
            rec.ownMode = stage.ownNames > 0 and "names" or "none"
            rec.gap = gap > 0 and gap or nil
            local entry = book[itemID]
            if not entry then entry = {} book[itemID] = entry end
            entry.full = rec
            fresh[itemID] = true
            written = written + 1
            if not wantedState.complete then partialItems = partialItems + 1 end
            count = count + 1
            if limit then
                if clock() >= limit then break end
            elseif count >= 40 then
                break
            end
        end
        if sliceStart then
            local used = addon.perf and addon.perf.spend(sliceStart) or (clock() - sliceStart)
            spentMs = spentMs + used
        end
        if position > #ids then return finishStage() end
        C_Timer.After(0, slice)
    end
    slice()
end

-- Housekeeping: old records and an upper limit of items, search records of watched items last
function pb.prune(marketKey, now)
    now = now or time()
    local book = bookOf(marketKey, false)
    if not book then return end
    local searches, fulls = {}, 0
    for itemID, entry in pairs(book) do
        if entry.search and now - entry.search.at > KEEP_SECONDS then entry.search = nil end
        if entry.full and now - entry.full.at > KEEP_SECONDS then entry.full = nil end
        if not entry.search and not entry.full then
            book[itemID] = nil
        else
            if entry.search then searches[#searches + 1] = { itemID, entry.search.at } end
            if entry.full then fulls = fulls + 1 end
        end
    end
    if #searches > MAX_SEARCH_ITEMS then
        table.sort(searches, function(a, b) return a[2] > b[2] end)
        for index = MAX_SEARCH_ITEMS + 1, #searches do
            local itemID = searches[index][1]
            local entry = book[itemID]
            entry.search = nil
            if not entry.full then book[itemID] = nil end
        end
    end
    if fulls > MAX_FULL_ITEMS then
        local list = {}
        for itemID, entry in pairs(book) do if entry.full then list[#list + 1] = itemID end end
        table.sort(list)
        for index = MAX_FULL_ITEMS + 1, #list do
            local entry = book[list[index]]
            entry.full = nil
            if not entry.search then book[list[index]] = nil end
        end
    end
end

-- Targeted searches ---------------------------------------------------------------------------------------------------
local function call(fn, ...)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

-- The result the client holds for one item, as a record. Reads what is there; sends nothing.
local function readCommodity(itemID)
    local AH = rawget(_G, "C_AuctionHouse")
    if not (AH and AH.GetNumCommoditySearchResults and AH.GetCommoditySearchResultInfo) then return end
    local ok, count = call(AH.GetNumCommoditySearchResults, itemID)
    if not ok or type(count) ~= "number" or count <= 0 then return end
    local levels, byUnit, depth = {}, {}, 0
    local readRows = math.min(count, MAX_READ)
    for index = 1, readRows do
        local okRow, info = call(AH.GetCommoditySearchResultInfo, itemID, index)
        if not (okRow and type(info) == "table" and type(info.unitPrice) == "number"
            and type(info.quantity) == "number" and info.unitPrice > 0 and info.quantity > 0) then return end
        local level = byUnit[info.unitPrice]
        if not level then
            level = { info.unitPrice, 0, 0, 0, 0 }
            byUnit[info.unitPrice] = level
            levels[#levels + 1] = level
        end
        local own = info.numOwnerItems
        if type(own) ~= "number" then own = info.containsOwnerItem and info.quantity or 0 end
        level[2], level[3], level[4] = level[2] + info.quantity, level[3] + math.min(own, info.quantity), level[4] + 1
        level[5] = math.max(level[5], type(info.totalNumberOfOwners) == "number" and info.totalNumberOfOwners or 0)
        depth = depth + info.quantity
    end
    table.sort(levels, function(a, b) return a[1] < b[1] end)
    local full = true
    if AH.HasFullCommoditySearchResults then
        local okFull, has = call(AH.HasFullCommoditySearchResults, itemID)
        full = okFull and has == true
    end
    return levels, depth, full and readRows == count, true
end

local function readItems(itemKey)
    local AH = rawget(_G, "C_AuctionHouse")
    if not (AH and AH.GetNumItemSearchResults and AH.GetItemSearchResultInfo and itemKey) then return end
    local ok, count = call(AH.GetNumItemSearchResults, itemKey)
    if not ok or type(count) ~= "number" or count <= 0 then return end
    local shapes, depth, unconfirmed = {}, 0, false
    local readRows = math.min(count, MAX_READ)
    for index = 1, readRows do
        local okRow, info = call(AH.GetItemSearchResultInfo, itemKey, index)
        if not (okRow and type(info) == "table") then return end
        local buyout, quantity = info.buyoutAmount, info.quantity
        if type(buyout) == "number" and buyout > 0 and type(quantity) == "number" and quantity > 0 then
            local key = buyout * 65536 + quantity
            local shape = shapes[key]
            if not shape then
                shape = { quantity, buyout, 0, 0 }
                shapes[key] = shape
            end
            shape[3] = shape[3] + 1
            if info.containsOwnerItem then shape[4] = shape[4] + quantity end
            depth = depth + quantity
            if quantity > 1 then unconfirmed = true end
        end
    end
    local full = true
    if AH.HasFullItemSearchResults then
        local okFull, has = call(AH.HasFullItemSearchResults, itemKey)
        full = okFull and has == true
    end
    return shapes, depth, full and readRows == count, unconfirmed
end

-- Called when the client announces search results (events of the scanner); nothing is requested here.
-- kind "commodity": arg is the item id; "item": arg is the item key.
function pb.noteSearch(kind, arg)
    local itemID, rec
    if kind == "commodity" then
        itemID = arg
        if type(itemID) ~= "number" then return end
        local levels, _, complete = readCommodity(itemID)
        if not levels then return end
        rec = { lots = false }
        rec.lv, rec.trunc = pack(levels, #levels)
        rec.nLevels = #levels
        rec.depth = 0
        for _, level in ipairs(levels) do rec.depth = rec.depth + level[2] end
        rec.commodity, rec.complete, rec.ownMode = true, complete, "measured"
        pb.noteClass(itemID, true)
    elseif kind == "item" then
        local itemKey = type(arg) == "table" and arg or nil
        itemID = itemKey and itemKey.itemID
        if type(itemID) ~= "number" then return end
        local shapes, _, complete, unconfirmed = readItems(itemKey)
        if not shapes then return end
        rec = recFromShapes(shapes, false)
        rec.commodity, rec.complete, rec.ownMode = false, complete, "measured"
        rec.unconfirmed = unconfirmed or nil
        if (itemKey.itemLevel or 0) > 0 or (itemKey.itemSuffix or 0) > 0 then rec.variant = true end
        pb.noteClass(itemID, false)
    else
        return
    end
    local now = time()
    rec.at = now
    local entry = entryOf(itemID, nil, true)
    local old = entry.search
    -- a partial result never replaces a complete one that is still young
    if not rec.complete and old and old.complete and now - old.at < 600 then return end
    entry.search = rec
    pb.invalidate(itemID)
    pb.searchCount = (pb.searchCount or 0) + 1
    if pb.searchCount % 25 == 0 then pb.prune(nil, now) end
    return rec
end

-- Own quantities ------------------------------------------------------------------------------------------------------
-- Own pieces per level of a record, without ever counting a piece twice:
--   measured  the client reported the own quantity of every level (search): nothing else is used
--   names     the full scan carried the player's name on some entries: those levels are final, the rest below is used
--             only for levels without a name match
--   list      the own auctions of this character: counted only when the same price exists in the record and the
--             auction was in the market when the data was taken (posting time known, or seen before)
local function ownByList(itemID, rec, usedLevels)  -- -> own per level, uncertain, list unknown
    local assets = addon.assets
    local key = addon.inventory and addon.inventory.currentKey and addon.inventory.currentKey()
    local store = assets and key and assets.store(key)
    local state = store and store.markets and store.markets[prices.marketKey()]
    local result, uncertain = {}, false
    if not (state and state.list) then return result, false, true end
    local at = time()
    for _, record in ipairs(state.list) do
        if record.itemID == itemID and record.quantity and assets.classify(record, at) == "active" then
            -- in the market when the data was taken? posting time from the hook, else the first time it was seen listed
            local want = rec.lots and record.total or record.unit
            local index
            for i = 0, #rec.lv / STRIDE - 1 do
                local price = rec.lv[i * STRIDE + 1]
                if price == want and (not rec.lots or rec.lv[i * STRIDE + 2] == record.quantity) then
                    index = i + 1
                    break
                end
            end
            if index and not usedLevels[index] then
                if record.postedAt then
                    if record.postedAt <= rec.at then result[index] = (result[index] or 0) + record.quantity end
                elseif record.firstSeen and record.firstSeen <= rec.at then
                    result[index] = (result[index] or 0) + record.quantity
                else
                    uncertain = true
                end
            end
        end
    end
    return result, uncertain, false
end

-- Levels of a record as a list { unit|lot price, quantity, own, offers, owners } with the own share applied.
local function levelsOf(itemID, rec)
    local list = {}
    local count = #rec.lv / STRIDE
    local used = {}
    for i = 0, count - 1 do
        local base = i * STRIDE
        local own = rec.lv[base + 3]
        if own and own > 0 then used[i + 1] = true end
    end
    local byList, uncertain, unknownList, listed = {}, false, false, false
    if rec.ownMode ~= "measured" then
        byList, uncertain, unknownList = ownByList(itemID, rec, used)
        listed = next(byList) ~= nil
    end
    for i = 0, count - 1 do
        local base = i * STRIDE
        local own = rec.lv[base + 3] or 0
        if own == 0 and byList[i + 1] then own = byList[i + 1] end
        list[#list + 1] = { u = rec.lv[base + 1], q = rec.lv[base + 2], own = math.min(own, rec.lv[base + 2]),
            n = rec.lv[base + 4], w = rec.lv[base + 5] }
    end
    return list, { uncertain = uncertain, listed = listed, unknownList = unknownList }
end

-- Data quality --------------------------------------------------------------------------------------------------------
-- Not a probability of anything: it only says how far the figures can be trusted.
local GRADES = { "unreliable", "low", "medium", "high" }
local GRADE_INDEX = { unreliable = 1, low = 2, medium = 3, high = 4 }
pb.GRADES = GRADES

local function cap(current, limit)
    if GRADE_INDEX[limit] < GRADE_INDEX[current] then return limit end
    return current
end

-- facts: { status, complete, missing, confirmed, ownMode, ownUncertain, ownDetected, ownKnownNone, spread, src,
--          gap, variant, rounded, sourceKnown }
function pb.grade(facts)
    local reasons = {}
    local function why(key) reasons[#reasons + 1] = key end
    if facts.status == "unknown" then
        why("unknownAge")
        return "unknown", reasons
    end
    local grade = "high"
    if facts.status == "limited" then grade = cap(grade, "medium") why("ageLimited")
    elseif facts.status == "stale" then grade = cap(grade, "low") why("ageStale")
    elseif facts.status == "outdated" then grade = cap(grade, "unreliable") why("ageOutdated") end
    if facts.missing and facts.missing > 0 then grade = cap(grade, "low") why("quantityMissing") end
    if not facts.complete then grade = cap(grade, "low") why("incomplete") end
    if facts.confirmed == false then grade = cap(grade, "low") why("semanticsUnconfirmed") end
    if facts.variant then grade = cap(grade, "low") why("variants") end
    if facts.ownUncertain then grade = cap(grade, "low") why("ownUncertain") end
    if facts.src == "full" then
        if facts.ownDetected then grade = cap(grade, "medium") why("ownFromList") end
        if facts.ownUnknown then grade = cap(grade, "medium") why("ownUnknown") end
        if facts.gap and facts.gap > 0 then grade = cap(grade, "medium") why("skippedEntries") end
    end
    if facts.rounded then grade = cap(grade, "medium") why("rounded") end
    if facts.spread then
        local index = GRADE_INDEX[grade]
        if index > 1 then grade = GRADES[index - 1] end
        why("priceSpread")
    end
    return grade, reasons
end

-- Quote -----------------------------------------------------------------------------------------------------------------
local STATUS_RANK = { current = 4, limited = 3, stale = 2, outdated = 1, unknown = 0 }

-- The record to count on: the better age class wins, a complete targeted search before a full scan on a tie, and a
-- complete record before an incomplete one.
local function choose(entry, now)
    local best, bestKey
    for _, source in ipairs({ "search", "full" }) do
        local rec = entry[source]
        if rec then
            local status = prices.status(now - rec.at)
            local rank = STATUS_RANK[status] or 0
            local score = rank * 10 + (rec.complete and 5 or 0) + (source == "search" and 1 or 0)
            if not best or score > bestKey then best, bestKey = { rec = rec, source = source, status = status }, score end
        end
    end
    return best
end

local function roundDiv(total, quantity)
    return math.floor(total / quantity + 0.5)
end

-- prices.quote(itemID, quantity, options)
--   options.market   market key (default: the current one)
--   options.now      time (tests)
--   options.estimate false: no separate theoretical figure
-- Returns a table (never nil) with the buyable foreign quantity, what the evaluated quantity costs level by level, the
-- capital that is really needed and how far the figures can be trusted. A missing quantity is never filled with the last
-- known price; "theoretical" is a separate, marked figure from the general price lookup.
function prices.quote(itemID, quantity, options)
    options = options or {}
    local now = options.now or time()
    local marketKey = options.market or prices.marketKey()
    local result = { itemID = itemID, requested = quantity, evaluated = 0, missing = quantity or 0, available = 0,
        total = 0, capital = 0, levels = {}, reasons = {}, complete = false, exact = false, quality = "unknown",
        divisible = true }
    if type(itemID) ~= "number" or type(quantity) ~= "number" or quantity <= 0 or quantity ~= math.floor(quantity) then
        result.reasons[1] = "badRequest"
        return result
    end
    if not prices.enabled("ForeverCraft") then
        result.reasons[1] = "sourceOff"
        return result
    end
    local cacheKey = quantity .. "|" .. marketKey .. "|" .. (options.estimate == false and "n" or "e")
    local byItem = memo[itemID]
    local cached = byItem and byItem[cacheKey]
    if cached and cached.now == now then return cached.result end

    local entry = entryOf(itemID, marketKey, false)
    local pick = entry and choose(entry, now)
    local function theoretical()
        if options.estimate == false then return end
        local info = prices.lookup(itemID)
        if info and info.unit and info.unit > 0 then
            local rest = result.missing > 0 and result.missing or quantity
            result.theoretical = { unit = info.unit, quantity = rest, total = info.unit * rest, source = info.source,
                age = info.age, status = info.status, kind = info.kind }
        end
    end
    local function store()
        memo[itemID] = memo[itemID] or {}
        memo[itemID][cacheKey] = { now = now, result = result }
        return result
    end
    if not pick then
        result.reasons[1] = "noLevels"
        result.needsSearch = true
        theoretical()
        return store()
    end

    local rec = pick.rec
    result.source, result.at, result.age, result.status = pick.source, rec.at, now - rec.at, pick.status
    result.commodity, result.divisible = rec.commodity, not rec.lots
    local levels, ownInfo = levelsOf(itemID, rec)
    local ownRemoved = 0
    local needed = quantity
    local spreadLow, spreadHigh
    local available = 0
    local confirmed = true
    local lotsUsed = 0
    if not rec.lots then
        -- divisible: take piece by piece from the cheapest foreign pieces
        for _, level in ipairs(levels) do
            local foreign = level.q - level.own
            available = available + foreign
            ownRemoved = ownRemoved + level.own
            if needed > 0 and foreign > 0 then
                local take = math.min(needed, foreign)
                needed = needed - take
                result.levels[#result.levels + 1] = { unit = level.u, quantity = take, own = level.own,
                    available = foreign }
                result.total = result.total + take * level.u
                spreadLow = spreadLow or level.u
                spreadHigh = level.u
            end
        end
        result.capital = result.total
        result.evaluated = quantity - needed
    else
        -- indivisible: whole lots, cheapest piece price first; the capital is the price of the lots bought
        local consumed, bought = 0, 0
        local order = {}
        for _, level in ipairs(levels) do
            local lots = level.n > 0 and level.n or 1
            local ownLots = level.q > 0 and math.floor(level.own / level.q + 0.5) or 0
            local foreignLots = math.max(0, lots - ownLots)
            available = available + foreignLots * level.q
            ownRemoved = ownRemoved + level.own
            if foreignLots > 0 then order[#order + 1] = { price = level.u, quantity = level.q, lots = foreignLots } end
        end
        table.sort(order, function(a, b)
            local x, y = a.price / a.quantity, b.price / b.quantity
            if x ~= y then return x < y end
            return a.quantity > b.quantity
        end)
        local toCover = quantity
        for _, lot in ipairs(order) do
            if toCover <= 0 then break end
            local useLots = math.min(lot.lots, math.ceil(toCover / lot.quantity))
            for _ = 1, useLots do
                if toCover <= 0 then break end
                local used = math.min(toCover, lot.quantity)
                -- value of the used part of this lot, the rest stays with the left-over
                local value = used == lot.quantity and lot.price or math.floor(lot.price * used / lot.quantity)
                consumed, bought, toCover = consumed + value, bought + lot.price, toCover - used
                lotsUsed = lotsUsed + 1
                result.levels[#result.levels + 1] = { unit = roundDiv(lot.price, lot.quantity), quantity = used,
                    lot = lot.quantity, lotPrice = lot.price }
                if lot.quantity > 1 then confirmed = false end
                spreadLow = spreadLow or lot.price / lot.quantity
                spreadHigh = lot.price / lot.quantity
            end
        end
        needed = math.max(0, toCover)
        result.evaluated = quantity - needed
        result.total = consumed
        result.capital = bought
        result.consumedValue = consumed
        local stock = 0
        for _, used in ipairs(result.levels) do stock = stock + (used.lot or used.quantity) end
        result.restQuantity = stock - result.evaluated
        result.restValue = bought - consumed
        result.lots = lotsUsed
        if rec.unconfirmed then confirmed = false end
    end
    -- how broad the foreign supply is (nil: the stored levels do not say): offers and sellers that offer pieces
    do
        local offers, owners = 0, 0
        for _, level in ipairs(levels) do
            local foreign = rec.lots and (level.q > 0 and level.q or 1) or level.q - level.own
            if foreign > 0 then
                offers = level.n and level.n > 0 and offers and offers + level.n or nil
                owners = level.w and level.w > 0 and owners and owners + level.w or nil
            end
            if not offers and not owners then break end
        end
        result.offers, result.owners = offers, owners
    end
    result.available = available
    result.missing = quantity - result.evaluated
    result.ownRemoved = ownRemoved
    if result.evaluated > 0 then
        result.cheapest = result.levels[1].unit
        result.highest = result.levels[#result.levels].unit
        result.average = roundDiv(result.total, result.evaluated)
    end
    if result.missing > 0 then
        local reason = "insufficient"
        if not rec.complete then reason = "incompleteData"
        elseif rec.trunc then reason = "depthLimit" end
        result.reasons[#result.reasons + 1] = reason
        result.depthLimited = rec.trunc and rec.complete or nil
    end
    local spread = spreadLow and spreadHigh and spreadLow > 0 and spreadHigh > 2 * spreadLow
    local facts = { status = pick.status, complete = rec.complete and (result.missing == 0 or not rec.trunc),
        missing = result.missing, confirmed = confirmed, ownMode = rec.ownMode, ownUncertain = ownInfo.uncertain,
        ownDetected = ownInfo.listed, ownUnknown = ownInfo.unknownList, spread = spread, src = pick.source, gap = rec.gap, variant = rec.variant,
        rounded = rec.rounded }
    result.quality, result.qualityReasons = pb.grade(facts)
    for _, reason in ipairs(result.qualityReasons) do
        if reason ~= "ageLimited" then result.reasons[#result.reasons + 1] = reason end
    end
    result.ownMode = rec.ownMode
    result.confirmed = confirmed
    result.truncated = rec.trunc or nil
    result.known = { levels = rec.nLevels, depth = rec.depth, stored = #rec.lv / STRIDE }
    -- exact: the figures can be used as a purchase calculation (nothing missing, confirmed meaning, usable age)
    result.complete = result.missing == 0 and rec.complete == true
    result.exact = result.complete and confirmed and not ownInfo.uncertain
        and result.quality ~= "unreliable" and result.quality ~= "unknown" and not rec.variant
    if result.missing > 0 then theoretical() end
    return store()
end

-- Diagnosis figures ------------------------------------------------------------------------------------------------------
function pb.stats(marketKey)
    local book = bookOf(marketKey, false)
    local s = { items = 0, levels = 0, searchRecords = 0, fullRecords = 0, complete = 0, incomplete = 0,
        truncated = 0, own = 0, lots = 0, unconfirmed = 0, ownNames = 0, newest = nil, oldest = nil }
    for _, entry in pairs(book or {}) do
        s.items = s.items + 1
        for _, source in ipairs({ "search", "full" }) do
            local rec = entry[source]
            if rec then
                s[source == "search" and "searchRecords" or "fullRecords"] =
                    s[source == "search" and "searchRecords" or "fullRecords"] + 1
                s.levels = s.levels + #rec.lv / STRIDE
                if rec.complete then s.complete = s.complete + 1 else s.incomplete = s.incomplete + 1 end
                if rec.trunc then s.truncated = s.truncated + 1 end
                if rec.lots then s.lots = s.lots + 1 end
                if rec.unconfirmed then s.unconfirmed = s.unconfirmed + 1 end
                for i = 0, #rec.lv / STRIDE - 1 do s.own = s.own + (rec.lv[i * STRIDE + 3] or 0) end
                s.newest = math.max(s.newest or 0, rec.at)
                s.oldest = math.min(s.oldest or math.huge, rec.at)
            end
        end
    end
    return s
end

-- A few representative records with their raw values for the client validation
function pb.samples(limit, marketKey)
    local book = bookOf(marketKey, false)
    local out = {}
    local ids = {}
    for itemID in pairs(book or {}) do ids[#ids + 1] = itemID end
    table.sort(ids)
    for _, itemID in ipairs(ids) do
        if #out >= (limit or 3) then break end
        local entry = book[itemID]
        local rec = entry.search or entry.full
        local parts = {}
        for i = 0, math.min(2, #rec.lv / STRIDE - 1) do
            parts[#parts + 1] = ("%d x %d (own %d)"):format(rec.lv[i * STRIDE + 2], rec.lv[i * STRIDE + 1],
                rec.lv[i * STRIDE + 3] or 0)
        end
        out[#out + 1] = { itemID = itemID, source = entry.search and "search" or "full", complete = rec.complete,
            lots = rec.lots, levels = rec.nLevels, stored = #rec.lv / STRIDE, depth = rec.depth,
            first = table.concat(parts, ", ") }
    end
    return out
end
