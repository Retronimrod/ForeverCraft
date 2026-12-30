local _, addon = ...

-- Profitable crafting (0.1.231): what one craft of a learned recipe costs, what it sells for and how far the
-- figures can
-- be trusted. Nothing is stored twice: the recipes come from RecipeBook.lua, the buying prices from prices.quote
-- (level by
-- level, PriceBook.lua), the cut from Economy.lua, the stock from the bags and Deliveries.lua. The model only combines
-- them, in copper, and never invents a figure: a missing price stays missing (never 0), a missing quantity is never
-- filled with the last known price, an item whose tradeability is not confirmed is not "tradeable".
--
-- Two views of the same craft (they are never mixed):
--   economic cost   every reagent at today's replacement price, also the ones already in the bags -> profit
--   purchase        only what is still missing -> capital needed, net inflow after buying
-- profit = net sale - economic cost;  net inflow = net sale - purchase (not a profit).
--
-- Results are cached per character and recipe; a price change drops only the recipes that use or make the item
-- (dependency index), a full scan drops all of them and they are recomputed in slices of the shared time budget.

local M = {}
addon.craftProfit = M

local RANK = { unknown = 0, unreliable = 1, low = 2, medium = 3, high = 4 }
local NAMES = { "unknown", "unreliable", "low", "medium", "high" }
M.RANK = RANK
local THIN_PIECES = 3          -- fewer foreign pieces on offer than this: a thin market
local OUTLIER = 2              -- a price above this multiple of a historic market value is an outlier
local MAX_COPPER = 1e12

-- Environment: every outside fact comes through here, so the tests replace it piece by piece ------------------------
local env = {}
M.env = env

function env.now() return time() end
function env.recipe(recipeID) return addon.recipeBook and addon.recipeBook.get(recipeID) end
function env.summary(recipeID) return addon.recipeBook and addon.recipeBook.summary(recipeID) end
function env.currentKey() return addon.inventory and addon.inventory.currentKey() end
function env.characters() return addon.inventory and addon.inventory.db().characters or {} end
function env.byProfession(professionID)
    return addon.recipeBook and addon.recipeBook.byProfession(professionID) or {}
end
function env.quote(itemID, quantity) return addon.prices.quote(itemID, quantity) end
function env.cut() return addon.GetAuctionCutMultiplier() end
function env.fee(gross) return addon.AuctionFee(gross) or 0 end
function env.feeStatus() return select(2, addon.AuctionCut()) end
function env.tradeable(itemID) return addon.Tradeability(itemID) end
function env.itemName(itemID) return addon.GetLoadedItemName and addon.GetLoadedItemName(itemID) or nil end
function env.itemClass(itemID)
    local info = C_Item and C_Item.GetItemInfoInstant
    return info and select(6, info(itemID)) or nil
end
function env.vendor(itemID)
    local entry = ForeverCraftDB and ForeverCraftDB.vendorPrices and ForeverCraftDB.vendorPrices[itemID]
    if entry and type(entry.price) == "number" and entry.price > 0 then return entry.price, entry.at end
end
-- a market value from a source other than the own scan (TSM, Auctionator, Auctioneer): the only history there is
function env.history(itemID)
    local prices = addon.prices
    if not (prices and prices.order) then return end
    for _, source in ipairs(prices.order()) do
        if source ~= "ForeverCraft" and prices.enabled(source) then
            local info = prices.probe(source, itemID)
            if info and info.unit and info.unit > 0 and info.status ~= "outdated" then return info end
        end
    end
end
function env.have(itemID, key)
    if key == nil or key == env.currentKey() then
        local bags = C_Item.GetItemCount(itemID, false) or 0
        local onTheWay = addon.InTransit and addon.InTransit(itemID) or 0 -- confirmed mail and young own purchases
        return bags + onTheWay
    end
    local entry = addon.inventory and addon.inventory.counts(itemID)
    return entry and entry[key] and entry[key].bags or 0
end
function env.status(age) return addon.prices.status(age) end

-- Helpers
-- --------------------------------------------------------------------------------------------------------------
local function round(value)
    if value >= 0 then return math.floor(value + 0.5) end
    return -math.floor(-value + 0.5)
end
M.round = round

local function worse(a, b) if RANK[a] <= RANK[b] then return a end return b end
local function cap(current, limit) return worse(current, limit) end

-- counters for the diagnosis (reset by M.resetStats)
local stats = { calc = 0, hits = 0, ms = 0, longest = 0, reasons = {}, levels = 0 }
M.stats = stats
function M.resetStats()
    stats.calc, stats.hits, stats.ms, stats.longest, stats.levels = 0, 0, 0, 0, 0
    stats.reasons = {}
end

-- the lowest copper that sells for at least `needed` after the cut (the cut is rounded down per sale)
local function breakEven(needed)
    if needed <= 0 then return 0 end
    local gross = math.max(1, math.ceil(needed / math.max(0.01, env.cut())))
    local guard = 0
    while gross - env.fee(gross) < needed and guard < 50 do gross, guard = gross + 1, guard + 1 end
    guard = 0
    while gross > 1 and (gross - 1) - env.fee(gross - 1) >= needed and guard < 50 do
        gross, guard = gross - 1, guard + 1
    end
    return gross
end
M.breakEven = breakEven

-- Price of one reagent
-- -------------------------------------------------------------------------------------------------------
-- cost of `quantity` pieces: the cheaper of the market quote and a confirmed merchant price; nil when neither can
-- supply it
local function costOf(itemID, quantity)
    local quote = env.quote(itemID, quantity)
    stats.levels = stats.levels + (quote.levels and #quote.levels or 0)
    local marketComplete = quote.complete and quote.evaluated == quantity and quote.total
    local vendorUnit, vendorAt = env.vendor(itemID)
    local vendor = vendorUnit and math.ceil(vendorUnit * quantity - 1e-6) or nil
    if vendor and (not marketComplete or vendor <= marketComplete) then
        return { total = vendor, capital = vendor, source = "vendor", quality = "high", quote = quote,
            age = vendorAt and (env.now() - vendorAt) or nil }
    end
    if marketComplete then
        return { total = quote.total, capital = quote.capital, source = "market", quality = quote.quality,
            quote = quote, age = quote.age }
    end
    return { quote = quote, source = nil, quality = "unreliable", missing = quote.missing }
end

local function reagentOf(itemID, quantity, key)
    local have = env.have(itemID, key)
    local used = math.min(have, quantity)
    local missing = quantity - used
    local row = { itemID = itemID, quantity = quantity, have = have, used = used, missing = missing }
    local full = costOf(itemID, quantity)
    row.quote, row.source, row.age = full.quote, full.source, full.age
    if full.total then
        row.total, row.quality, row.complete = full.total, full.quality, true
        row.unit = full.total / quantity
    else
        row.complete, row.quality, row.shortBy = false, "unreliable", full.missing
    end
    if missing == 0 then
        row.buy, row.buyComplete = 0, true
    else
        local part = costOf(itemID, missing)
        if part.total then
            row.buy, row.buyComplete, row.buyQuote, row.buySource = part.capital, true, part.quote, part.source
        else
            row.buyComplete, row.buyQuote = false, part.quote
        end
    end
    return row
end

-- Whole calculation of one recipe
-- --------------------------------------------------------------------------------------
-- -> result table, state "ok" (computed), "incomplete" (something is unknown: no profit figure) or "excluded" (not an
-- item that is sold: never listed). Figures that are unknown are nil, never 0.
function M.calc(recipeID, key)
    local started = addon.perf and addon.perf.now and addon.perf.now()
    local t = env.now()
    local res = { recipeID = recipeID, reasons = {}, reagents = {}, state = "incomplete", quality = "unknown",
        character = key, at = t, reasonInfo = {} }
    local function why(reason, info)
        for _, existing in ipairs(res.reasons) do if existing == reason then return end end
        res.reasons[#res.reasons + 1] = reason
        if info ~= nil then res.reasonInfo[reason] = info end
    end
    local function finish()
        stats.calc = stats.calc + 1
        if res.state ~= "ok" then
            local first = res.exclude or res.reasons[1] or "unknown"
            stats.reasons[first] = (stats.reasons[first] or 0) + 1
        end
        if started and addon.perf.now then
            local used = addon.perf.now() - started
            stats.ms = stats.ms + used
            if used > stats.longest then stats.longest = used end
        end
        return res
    end

    local rec = env.recipe(recipeID)
    if not rec then res.state, res.exclude = "excluded", "noRecipe" return finish() end
    res.professionID, res.name, res.cooldown = rec.professionID, rec.name, rec.cooldownSeconds
    res.cooldownSeen = rec.cooldownSeen -- the client showed a cooldown for this recipe (duration may be unknown)
    if rec.kind == "enchant" or rec.enchantID then res.state, res.exclude = "excluded", "service" return finish() end
    if rec.kind ~= "item" or not rec.outputItemID then
        res.state, res.exclude = "excluded", "noOutput"
        return finish()
    end
    res.itemID = rec.outputItemID
    res.class = env.itemClass(rec.outputItemID)

    -- what one craft yields
    local minimum, maximum = rec.outputMin, rec.outputMax
    if not (type(minimum) == "number" and minimum > 0) then
        res.exclude = "noOutputQty"
        why("outputUnknown")
    else
        local top = (type(maximum) == "number" and maximum >= minimum) and maximum or minimum
        res.outputMin, res.outputMax = minimum, top
        res.outputQty, res.outputSource = minimum, rec.outputSource
        if res.outputMax > minimum then why("outputVariable") end
    end

    -- tradeability: missing item data is never "tradeable"
    local trade = env.tradeable(rec.outputItemID)
    res.tradeable = trade
    if trade == "no" then res.exclude = res.exclude or "bound" why("bound")
    elseif trade ~= "yes" then res.exclude = res.exclude or "tradeUnknown" why("tradeUnknown") end

    -- reagents
    local reagents = rec.reagents
    if rec.hasChoice then why("reagentChoice") res.exclude = res.exclude or "reagentChoice" end
    if not reagents or not next(reagents) then
        why("noReagents")
        res.exclude = res.exclude or "noReagents"
        res.quality = "unknown"
        return finish()
    end
    local ids = {}
    for itemID in pairs(reagents) do ids[#ids + 1] = itemID end
    table.sort(ids)
    local complete, buyComplete, worst = true, true, "high"
    local value, capital, oldest = 0, 0, nil
    local canCraft = math.huge
    local usedHave = {}
    for _, itemID in ipairs(ids) do
        local quantity = reagents[itemID]
        if type(quantity) ~= "number" or quantity <= 0 then
            complete, buyComplete = false, false
            why("reagentQuantity")
        else
            local row = reagentOf(itemID, quantity, key)
            res.reagents[#res.reagents + 1] = row
            canCraft = math.min(canCraft, math.floor(row.have / quantity))
            if row.complete then
                value = value + row.total
                worst = worse(worst, row.quality)
            else
                complete = false
                why("materialMissing", itemID)
            end
            if row.buyComplete then capital = capital + row.buy else buyComplete = false end
            if row.age then oldest = math.max(oldest or 0, row.age) end
            if row.complete and row.quote and (row.quote.status == "outdated") then why("materialOld") end
            if row.complete and row.quote and row.quote.status == "stale" then why("materialStale") end
            if row.source == "market" and row.quote and row.quote.reasons then
                for _, reason in ipairs(row.quote.reasons) do
                    if reason == "priceSpread" then why("materialSpread") end
                end
            end
            usedHave[#usedHave + 1] = row
        end
    end
    if #res.reagents == 0 then res.state = "incomplete" res.exclude = res.exclude or "noReagents" return finish() end
    res.canCraft = canCraft == math.huge and 0 or canCraft
    res.complete, res.buyComplete = complete, buyComplete
    if complete then res.materialValue = value end
    if buyComplete then res.purchase = capital end
    res.materialAge = oldest

    -- selling price: the cheapest FOREIGN listing (own listings are removed by the quote); never a guess
    local quality = complete and worst or "unreliable"
    local sell
    if res.outputQty then
        sell = env.quote(rec.outputItemID, 1)
        res.sellQuote = sell
        stats.levels = stats.levels + (sell.levels and #sell.levels or 0)
        res.sellAge, res.marketQty = sell.age, sell.available
    end
    local unit = sell and sell.evaluated and sell.evaluated > 0 and sell.cheapest or nil
    if sell and not unit then
        why((sell.ownRemoved or 0) > 0 and (sell.available or 0) == 0 and "ownOnly" or "noSellPrice")
    end
    if unit then
        res.sellUnit, res.sellSource = unit, sell.source
        quality = worse(quality, sell.quality or "unknown")
        if (sell.status == "outdated") then why("sellOld") elseif sell.status == "stale" then why("sellStale") end
        if (sell.ownRemoved or 0) > 0 then why("ownListings", sell.ownRemoved) end
        local pieces = sell.available or 0
        if pieces < THIN_PIECES then why("thinMarket", pieces) quality = cap(quality, "low")
        elseif sell.owners == 1 then why("singleSeller") quality = cap(quality, "low")
        elseif sell.offers == 1 then why("singleOffer") quality = cap(quality, "low") end
        local history = env.history(rec.outputItemID)
        if history then
            res.history = { unit = history.unit, source = history.source }
            if unit > history.unit * OUTLIER then
                why("priceOutlier", unit / history.unit)
                quality = cap(quality, "unreliable")
            end
        else
            why("noHistory")
            quality = cap(quality, "medium")
        end
    end
    if res.outputQty then
        if res.outputMax > res.outputMin then quality = cap(quality, "low")
        elseif res.outputSource ~= "client" and res.outputSource ~= "clientSaved" then
            why("outputUnconfirmed") quality = cap(quality, "medium")
        end
    end
    if env.feeStatus() == "estimated" then
        res.feeEstimated = true
        why("feeEstimated")
        quality = cap(quality, "medium")
    end
    if trade ~= "yes" or not res.outputQty or res.exclude == "reagentChoice" then
        quality = "unknown"
    elseif not complete then
        quality = "unreliable"
    end
    res.quality = quality

    -- money
    local sellable = unit and res.outputQty and trade == "yes" and not rec.hasChoice
    if sellable then
        local gross = unit * res.outputQty
        if gross > MAX_COPPER then why("implausible") sellable = false end
        if sellable then
            res.gross = gross
            res.fee = env.fee(gross)
            res.net = gross - res.fee
        end
    end
    if res.net and complete then
        res.profit = res.net - value
        res.profitPerItem = round(res.profit / res.outputQty)
        res.roi = value > 0 and res.profit / value * 100 or nil
        res.breakEven = breakEven(value)
        res.minUnit = math.ceil(res.breakEven / res.outputQty)
        res.maxMaterial = res.net
        res.state = "ok"
        if buyComplete then res.netInflow = res.net - capital end
        if res.quality == "unknown" then res.state = "incomplete" end
    end

    -- comparison with selling the reagents already owned
    if res.complete and res.net then
        local direct, known = 0, true
        for _, row in ipairs(usedHave) do
            if row.used > 0 then
                local q = env.quote(row.itemID, 1)
                local usable = q.status ~= "outdated" and q.status ~= "unknown"
                if q.evaluated and q.evaluated > 0 and q.cheapest and usable then
                    direct = direct + (row.used * q.cheapest - env.fee(row.used * q.cheapest))
                else
                    known = false
                end
            end
        end
        local usedAny = false
        for _, row in ipairs(usedHave) do if row.used > 0 then usedAny = true end end
        if usedAny and known and buyComplete then
            res.directSale = direct
            res.advantage = res.net - capital - direct
        end
    end
    return finish()
end

-- Characters, recipes
-- ---------------------------------------------------------------------------------------------------
-- learned recipes of one character: { recipeID = professionID }, sorted list
function M.learned(key, professionID)
    local owner = env.characters()[key or env.currentKey() or ""]
    local list, by = {}, {}
    for id, entry in pairs(owner and owner.professions or {}) do
        if (not professionID or id == professionID) and type(entry) == "table" then
            for recipeID in pairs(entry.learned or {}) do
                if not by[recipeID] then by[recipeID] = id list[#list + 1] = recipeID end
            end
        end
    end
    table.sort(list)
    return list, by
end

function M.professions(key)
    local owner = env.characters()[key or env.currentKey() or ""]
    local list = {}
    for id, entry in pairs(owner and owner.professions or {}) do
        if type(entry) == "table" and next(entry.learned or {}) then list[#list + 1] = id end
    end
    table.sort(list)
    return list
end

-- Cache and dependency index
-- ---------------------------------------------------------------------------------------------
-- store[key] = { rows = { [recipeID] = result }, dirty = { [recipeID] = true }, generation, usedBy = { [itemID] =
-- { recipeID = true } } }
local stores = {}
local generation = 1
M.stores = stores

local function storeOf(key)
    local store = stores[key]
    if not store then
        store = { rows = {}, dirty = {}, usedBy = {} }
        stores[key] = store
    end
    return store
end

local function index(store, recipeID, res)
    local function add(itemID)
        local set = store.usedBy[itemID]
        if not set then set = {} store.usedBy[itemID] = set end
        set[recipeID] = true
    end
    if res.itemID then add(res.itemID) end
    for _, row in ipairs(res.reagents or {}) do add(row.itemID) end
end

-- one result, from the cache when nothing it depends on changed
function M.get(recipeID, key, force)
    local store = storeOf(key)
    local cached = store.rows[recipeID]
    if cached and not force and not store.dirty[recipeID] and cached.gen == generation then
        stats.hits = stats.hits + 1
        return cached
    end
    local res = M.calc(recipeID, key)
    res.gen = generation
    store.rows[recipeID] = res
    store.dirty[recipeID] = nil
    index(store, recipeID, res)
    return res
end

local listeners = {}
function M.onChange(callback) listeners[#listeners + 1] = callback end
local function changed(reason)
    M.revision = (M.revision or 0) + 1
    for _, callback in ipairs(listeners) do callback(reason) end
end
M.revision = 0

-- everything depends on prices, stock or recipes: all recipes are recomputed (in slices) when they are asked for
function M.invalidateAll(reason)
    generation = generation + 1
    M.sorted = nil
    changed(reason or "all")
end

-- one item changed (a search result of an item, a purchase): only the recipes that use or make it
function M.invalidateItem(itemID)
    if not itemID then return M.invalidateAll("price") end
    for _, store in pairs(stores) do
        local set = store.usedBy[itemID]
        if set then for recipeID in pairs(set) do store.dirty[recipeID] = true end end
    end
    M.sorted = nil
    changed("item")
end

function M.forget(key)
    if key then stores[key] = nil else for k in pairs(stores) do stores[k] = nil end end
    M.sorted = nil
end

-- Background analysis
-- ---------------------------------------------------------------------------------------------------
-- One job at a time: switching the character or the scope cancels the running one; a result of a cancelled job never
-- reaches the store (the job token is checked before every step).
local job
M.progress = nil

local function clock() return addon.perf and addon.perf.now and addon.perf.now() or nil end

local function scopeList(key, scope, professionID)
    local list, by = M.learned(key, professionID)
    if scope == "professions" then
        -- every recipe of the professions the character has: the unlearned ones are marked
        local seen = {}
        for _, id in ipairs(list) do seen[id] = true end
        for _, pid in ipairs(M.professions(key)) do
            if not professionID or pid == professionID then
                for _, recipeID in ipairs(env.byProfession(pid)) do
                    if not seen[recipeID] then seen[recipeID] = true list[#list + 1] = recipeID by[recipeID] = pid end
                end
            end
        end
        table.sort(list)
    end
    return list, by
end

local function finishJob(current)
    if job ~= current then return end
    job = nil
    M.progress = nil
    changed("done")
end

local function step(current)
    if job ~= current then return end
    local limit = not current.sync and addon.perf and addon.perf.slice and addon.perf.slice("background") or nil
    local began = clock()
    if addon.perf and addon.perf.begin then addon.perf.begin("craft.step") end
    local store = storeOf(current.key)
    local n = 0
    while current.cursor <= #current.list do
        local recipeID = current.list[current.cursor]
        current.cursor = current.cursor + 1
        local cached = store.rows[recipeID]
        if not (cached and not store.dirty[recipeID] and cached.gen == generation) then
            local res = M.calc(recipeID, current.key)
            if job ~= current then return end
            res.learned = current.learned[recipeID] == true
            res.gen = generation
            store.rows[recipeID] = res
            store.dirty[recipeID] = nil
            index(store, recipeID, res)
        else
            stats.hits = stats.hits + 1
        end
        n = n + 1
        if limit and clock() >= limit then break end
        if not limit and not current.sync and n >= 200 then break end
    end
    if addon.perf and addon.perf.finish then
        addon.perf.finish("craft.step")
        addon.perf.count("craft.recipes", n)
    end
    if began and addon.perf then addon.perf.spend(began) end
    M.progress = { done = current.cursor - 1, total = #current.list, key = current.key }
    if current.cursor > #current.list then
        finishJob(current)
    else
        changed("progress")
        if C_Timer and C_Timer.After then C_Timer.After(0, function() step(current) end) end
    end
end

-- start (or continue) the analysis of a character. Returns the job; synchronous = true runs it at once (tests,
-- small lists).
function M.analyze(key, options)
    options = options or {}
    key = key or env.currentKey()
    local scope = options.scope or "learned"
    local list, by = scopeList(key, scope, options.professionID)
    local learnedSet = {}
    for _, id in ipairs((M.learned(key))) do learnedSet[id] = true end
    if job and job.key == key and job.scope == scope and job.professionID == options.professionID
        and job.generation == generation then
        return job
    end
    storeOf(key)
    local current = { key = key, list = list, by = by, cursor = 1, scope = scope, professionID = options.professionID,
        learned = learnedSet, generation = generation }
    job = current
    current.sync = options.synchronous == true
    step(current)
    return current
end

function M.cancel() job = nil M.progress = nil end
function M.busy() return job ~= nil end

-- Rows for the table
-- ----------------------------------------------------------------------------------------------------
-- filter: text, professionID, class, tradeable (bool), profitable, craftable, minProfit, minRoi, maxCapital, minQuality
-- (name), maxAge (seconds), incomplete (show them), scope ("learned"|"professions")
function M.defaultFilter()
    return { text = "", tradeable = true, profitable = true, minQuality = "medium", incomplete = false,
        scope = "learned" }
end

function M.filterActive(filter)
    local base = M.defaultFilter()
    for field, value in pairs(base) do if filter[field] ~= value then return true end end
    for _, field in ipairs({ "professionID", "class", "craftable", "minProfit", "minRoi", "maxCapital", "maxAge" }) do
        if filter[field] ~= nil and filter[field] ~= false then return true end
    end
    return false
end

local function nameOf(res)
    return (res.itemID and env.itemName(res.itemID)) or res.name or tostring(res.recipeID)
end

local function passes(res, filter)
    if res.state == "excluded" then return false end
    if filter.scope ~= "professions" and res.learned == false then return false end
    if filter.professionID and res.professionID ~= filter.professionID then return false end
    if filter.class and res.class ~= filter.class then return false end
    if filter.tradeable and res.tradeable ~= "yes" then return false end
    if res.state ~= "ok" then return filter.incomplete == true and (not filter.tradeable or res.tradeable == "yes") end
    if filter.profitable and not (res.profit and res.profit > 0) then return false end
    if filter.craftable and (res.purchase or 1) > 0 then return false end
    if filter.minProfit and (res.profit or 0) < filter.minProfit then return false end
    if filter.minRoi and (res.roi or -1e9) < filter.minRoi then return false end
    if filter.maxCapital and (res.purchase or math.huge) > filter.maxCapital then return false end
    if filter.minQuality and RANK[res.quality] < RANK[filter.minQuality] then return false end
    if filter.maxAge then
        local age = math.max(res.materialAge or 0, res.sellAge or 0)
        if res.sellAge == nil and res.materialAge == nil or age > filter.maxAge then return false end
    end
    if filter.text and filter.text ~= "" then
        if not nameOf(res):lower():find(filter.text, 1, true) then return false end
    end
    return true
end
M.passes = passes

local SORT = {
    name = function(r) return nameOf(r):lower() end,
    profession = function(r) return r.professionID or 0 end,
    output = function(r) return r.outputQty or 0 end,
    cost = function(r) return r.materialValue end,
    price = function(r) return r.sellUnit end,
    profit = function(r) return r.profit end,
    roi = function(r) return r.roi end,
    quality = function(r) return RANK[r.quality] or 0 end,
    purchase = function(r) return r.purchase end,
    fee = function(r) return r.fee end,
    craftable = function(r) return r.canCraft or 0 end,
    market = function(r) return r.marketQty end,
}
M.SORT = SORT

-- list of result rows; the default sort puts reliable results first (an unreliable theoretical gain never leads)
function M.rows(key, filter, sortKey, descending)
    local store = storeOf(key)
    filter = filter or M.defaultFilter()
    sortKey = sortKey or "profit"
    local out = {}
    for _, res in pairs(store.rows) do
        if passes(res, filter) then out[#out + 1] = res end
    end
    local getter = SORT[sortKey] or SORT.profit
    local function tier(r) return RANK[r.quality] >= RANK.medium and 0 or 1 end
    table.sort(out, function(a, b)
        if sortKey == "profit" then
            local ta, tb = tier(a), tier(b)
            if ta ~= tb then return ta < tb end
        end
        local x, y = getter(a), getter(b)
        if x == nil and y == nil then return a.recipeID < b.recipeID end
        if x == nil then return false end -- unknown values always last
        if y == nil then return true end
        if x == y then return a.recipeID < b.recipeID end
        if descending then return x > y end
        return x < y
    end)
    return out
end

-- the same rows again for the same filter, sort and data: the table asks on every repaint of the list
local rowCache = {}
function M.cachedRows(key, filter, sortKey, descending)
    local signature = {}
    for field, value in pairs(filter or {}) do signature[#signature + 1] = field .. "=" .. tostring(value) end
    table.sort(signature)
    local id = key .. "|" .. table.concat(signature, ",") .. "|" .. tostring(sortKey) .. "|" .. tostring(descending)
    local hit = rowCache[id]
    if hit and hit.revision == M.revision then return hit.rows end
    local rows = M.rows(key, filter, sortKey, descending)
    rowCache = { [id] = { revision = M.revision, rows = rows } }
    return rows
end

-- Figures above the table (never a sum over recipes: they share reagents and market offers)
function M.summary(key, filter)
    local store = storeOf(key)
    local out = { analysed = 0, profitable = 0, incomplete = 0, best = nil }
    local scoped = {}
    for k, v in pairs(filter or M.defaultFilter()) do scoped[k] = v end
    scoped.profitable, scoped.minQuality, scoped.incomplete, scoped.minProfit, scoped.minRoi, scoped.maxCapital,
        scoped.craftable, scoped.maxAge = nil, nil, true, nil, nil, nil, nil, nil
    for _, res in pairs(store.rows) do
        if res.state ~= "excluded" and passes(res, scoped) then
            out.analysed = out.analysed + 1
            if res.state == "ok" then
                if res.profit > 0 and RANK[res.quality] >= RANK.medium then
                    out.profitable = out.profitable + 1
                    if not out.best or res.profit > out.best.profit then out.best = res end
                end
            else
                out.incomplete = out.incomplete + 1
            end
        end
    end
    return out
end

-- Why recipes are hidden (0.1.231): over the same recipes the figures above the table count ("analysed"), how many the
-- active filters hide and for which reasons. One recipe can fail several filters, so the reasons are NOT a sum: only
-- shown/analysed/hidden are exact totals. Recipes that are not tradeable are counted apart (they are not in "analysed"
-- while the tradeable filter is on).
function M.filterBreakdown(key, filter)
    local store = storeOf(key)
    filter = filter or M.defaultFilter()
    local scoped = {}
    for k, v in pairs(filter) do scoped[k] = v end
    scoped.profitable, scoped.minQuality, scoped.incomplete, scoped.minProfit, scoped.minRoi, scoped.maxCapital,
        scoped.craftable, scoped.maxAge = nil, nil, true, nil, nil, nil, nil, nil
    local out = { analysed = 0, shown = 0, hidden = 0, notTradeable = 0, reasons = {} }
    local why = out.reasons
    local function add(reason) why[reason] = (why[reason] or 0) + 1 end
    for _, res in pairs(store.rows) do
        if res.state ~= "excluded" then
            if passes(res, scoped) then
                out.analysed = out.analysed + 1
                if passes(res, filter) then
                    out.shown = out.shown + 1
                else
                    out.hidden = out.hidden + 1
                    if res.state ~= "ok" then
                        add("incomplete")
                    else
                        if filter.profitable and not (res.profit and res.profit > 0) then add("notProfitable") end
                        if filter.craftable and (res.purchase or 1) > 0 then add("craftable") end
                        if filter.minProfit and (res.profit or 0) < filter.minProfit then add("minProfit") end
                        if filter.minRoi and (res.roi or -1e9) < filter.minRoi then add("minRoi") end
                        if filter.maxCapital and (res.purchase or math.huge) > filter.maxCapital then
                            add("maxCapital")
                        end
                        if filter.minQuality and RANK[res.quality] < RANK[filter.minQuality] then add("quality") end
                        if filter.maxAge then
                            local age = math.max(res.materialAge or 0, res.sellAge or 0)
                            if res.sellAge == nil and res.materialAge == nil or age > filter.maxAge then add("age") end
                        end
                    end
                end
            elseif filter.tradeable and res.tradeable ~= "yes" then
                local loose = {}
                for k, v in pairs(scoped) do loose[k] = v end
                loose.tradeable = false
                if passes(res, loose) then out.notTradeable = out.notTradeable + 1 end
            end
        end
    end
    return out
end

-- Diagnosis ------------------------------------------------------------------------------------------------------
-- -----------
function M.diagnosis(key)
    local store = storeOf(key or env.currentKey())
    local out = { known = 0, learned = 0, tradeable = 0, complete = 0, profitable = 0, incomplete = 0, reasons = {},
        calc = stats.calc, hits = stats.hits, ms = stats.ms, longest = stats.longest, levels = stats.levels }
    for _, res in pairs(store.rows) do
        out.known = out.known + 1
        if res.learned ~= false then out.learned = out.learned + 1 end
        if res.tradeable == "yes" then out.tradeable = out.tradeable + 1 end
        if res.state == "ok" then
            out.complete = out.complete + 1
            if res.profit > 0 and RANK[res.quality] >= RANK.medium then out.profitable = out.profitable + 1 end
        else
            out.incomplete = out.incomplete + 1
            local reason = res.exclude or res.reasons[1] or "unknown"
            out.reasons[reason] = (out.reasons[reason] or 0) + 1
        end
    end
    return out
end

-- Events: prices and stock change what is calculated
-- ---------------------------------------------------------------------
function M.hook()
    if M.hooked then return end
    M.hooked = true
    local prices = addon.prices
    if prices and prices.invalidate then
        local original = prices.invalidate
        prices.invalidate = function(...)
            M.invalidateAll("prices")
            return original(...)
        end
        if prices.levels and prices.levels.invalidate then
            local levels = prices.levels
            local inner = levels.invalidate
            levels.invalidate = function(itemID, ...)
                M.invalidateItem(itemID)
                return inner(itemID, ...)
            end
        end
    end
    if addon.inventory and addon.inventory.onChange then
        addon.inventory.onChange(function() M.invalidateAll("stock") end)
    end
    if addon.recipeBook and addon.recipeBook.onChange then
        addon.recipeBook.onChange(function() M.invalidateAll("recipes") end)
    end
end

M.NAMES = NAMES
