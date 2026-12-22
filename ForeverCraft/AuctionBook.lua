local _, addon = ...

-- "My auctions" (0.1.226): the list of the own auctions with cost basis, profit, time left and market position. It is
-- the same data as the assets overview (Assets.lua: the stored owned list, assets.classify), only looked at entry by
-- entry; there is no second auction database. The window part is FinanceAuctions.lua; later the main auction house tab
-- can use assets.book() as it is.
--
-- Cost basis, strictly kept apart (kind):
--   purchase    A: what was really paid (a lot of Costing.lua: AH purchase, merchant purchase)
--   crafted     B: what a crafting really cost (a lot made by CostCapture.lua when the item was crafted)
--   mixed       known cost plus an estimated part (reagents without a record, frozen at crafting time)
--   calculated  C: the reagents of the recipe at today's prices (one level, estimate)
--   replacement D: today's market price of the item (estimate, changes with the market)
--   material    E: reserved for the economic value of materials (0.1.227)
--   unknown     F: nothing usable; never zero
-- The own selling price is never a cost. Recorded lots never change when a new scan arrives; estimates do.
-- Only A and B are "known"; C and D are always shown as estimates.

local assets = addon.assets
local prices = addon.prices

local HOUR = 3600
local SOON = 2 * HOUR          -- "expires soon"
local COST_TTL = 60

-- Time left ------------------------------------------------------------------------------------------------------
-- green over 6 h, yellow over 1 h, orange over 15 min, red up to 15 min, grey expired or unknown
function assets.timeClass(left)
    if type(left) ~= "number" or left <= 0 then return "grey" end
    if left > 6 * HOUR then return "green" end
    if left > HOUR then return "yellow" end
    if left > 15 * 60 then return "orange" end
    return "red"
end

-- "1d 12h", "18h 24m", "2h 15m", "24m", "4m 32s"; an approximate time (a band of the client) never shows seconds
function assets.formatLeft(seconds, approximate)
    if type(seconds) ~= "number" then return nil end
    seconds = math.max(0, math.floor(seconds))
    local d, h = math.floor(seconds / 86400), math.floor(seconds % 86400 / 3600)
    local m, s = math.floor(seconds % 3600 / 60), seconds % 60
    if d > 0 then return ("%dd %dh"):format(d, h) end
    if h > 0 then return ("%dh %dm"):format(h, m) end
    if m >= 10 or approximate then return ("%dm"):format(math.max(m, approximate and 1 or 0)) end
    if m > 0 then return ("%dm %ds"):format(m, s) end
    return ("%ds"):format(s)
end

-- Cost lots ------------------------------------------------------------------------------------------------------
-- The lots live in Costing.lua (FIFO queue per item, reservations per auction). This is the interface of 0.1.226: a
-- unit cost for n pieces; the total n * unit is what is stored, so nothing is lost when the lot is split later.
function assets.recordCostLot(itemID, quantity, unitCost, kind, source, key)
    if type(itemID) ~= "number" or type(quantity) ~= "number" or quantity <= 0 then return false end
    if type(unitCost) ~= "number" or unitCost < 0 then return false end
    if kind ~= "purchase" and kind ~= "crafted" then return false end
    return addon.costing.addLot(key, itemID, quantity, math.floor(unitCost * quantity + 0.5),
        { kind = kind, src = source or "manual", q = "manual" })
end

-- Estimates ------------------------------------------------------------------------------------------------------
local cache = {}
function assets.invalidateCosts() cache = {} end
do
    local original = prices.invalidate
    prices.invalidate = function(...)
        cache = {}
        return original(...)
    end
end

local function priceOf(itemID)
    local info = prices.lookup(itemID)
    if info and info.status ~= "outdated" and info.unit and info.unit > 0 then return info end
end

local function firstRecipe(itemID)
    local book = addon.recipeBook
    if not (book and book.producing) then return end
    local ok, list = pcall(book.producing, itemID)
    if not ok or type(list) ~= "table" then return end
    local ids = {}
    for _, value in pairs(list) do
        local id = type(value) == "number" and value or type(value) == "table" and value.id or nil
        if id then ids[#ids + 1] = id end
    end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local reagents, minimum, maximum, hasChoice = book.materials(id)
        if type(reagents) == "table" and next(reagents) and not hasChoice then
            return id, reagents, minimum, maximum
        end
    end
end

-- C then D, or nil. ownUnit: a market price equal to the own selling price may be the own listing: no cost then.
local function estimate(itemID, ownUnit)
    local key = itemID .. "|" .. tostring(ownUnit)
    local hit = cache[key]
    if hit and time() - hit.at < COST_TTL then return hit.info or nil end
    local info
    local recipeID, reagents, minimum, maximum = firstRecipe(itemID)
    if recipeID then
        local total, complete, oldest, parts = 0, true, 0, {}
        for reagentID, quantity in pairs(reagents) do
            local price = priceOf(reagentID)
            if price then
                total = total + price.unit * quantity
                oldest = math.max(oldest, price.age or 0)
                parts[#parts + 1] = { itemID = reagentID, quantity = quantity, unit = price.unit, age = price.age,
                    source = price.source }
            else
                complete = false
            end
        end
        local output = (minimum and maximum) and (minimum + maximum) / 2 or minimum or 1
        if complete and output > 0 then
            table.sort(parts, function(a, b) return a.itemID < b.itemID end)
            info = { unit = math.floor(total / output + 0.5), kind = "calculated", recipeID = recipeID, age = oldest,
                source = "recipe", parts = parts, output = output }
        end
    end
    if not info then
        local price = priceOf(itemID)
        if price and price.unit ~= ownUnit then
            info = { unit = price.unit, kind = "replacement", age = price.age, source = price.source }
        end
    end
    cache[key] = { at = time(), info = info or false }
    return info
end

-- The cost basis of one row. lot = what the reservation of the auction holds (Costing.lua): known money, an estimate frozen
-- at crafting time, a gap flag. -> { total, unit, kind, estimate, known, estimated, covered, detail } or { kind = "unknown" }
-- "known" is money really spent; "estimated" is never mixed into it. A part without any basis is never counted as 0.
local function costOf(row, lot)
    local quantity = row.quantity or 0
    if quantity <= 0 then return { kind = "unknown" } end
    local covered = lot and lot.covered or 0
    if lot and lot.gap then
        return { kind = "unknown", detail = "partial", known = lot.total, estimated = lot.est or 0, covered = covered }
    end
    if lot and covered >= quantity then
        local est = lot.est or 0
        local total = lot.total + est
        return { total = total, unit = total / quantity, kind = est > 0 and "mixed" or lot.kind or "purchase",
            estimate = est > 0, known = lot.total, estimated = est, covered = covered, quality = lot.quality,
            lotKind = lot.kind }
    end
    local rest = quantity - covered
    local guess = estimate(row.itemID, row.unit)
    if lot and guess then
        local estimated = (lot.est or 0) + guess.unit * rest
        local total = lot.total + estimated
        return { total = total, unit = total / quantity, kind = "mixed", estimate = true, recipeID = guess.recipeID,
            trace = guess, detail = guess.kind, age = guess.age, known = lot.total, estimated = estimated,
            covered = covered,
            quality = lot.quality, lotKind = lot.kind }
    end
    if lot then return { kind = "unknown", detail = "partial", known = lot.total, estimated = lot.est or 0,
        covered = covered } end
    if guess then
        local total = guess.unit * quantity
        return { total = total, unit = guess.unit, kind = guess.kind, estimate = true, recipeID = guess.recipeID,
            trace = guess,
            age = guess.age, detail = guess.source, known = 0, estimated = total, covered = 0 }
    end
    return { kind = "unknown" }
end

-- Economics -----------------------------------------------------------------------------------------------------
-- the lowest unit price at which the net proceeds (with the real, rounded-down cut) cover the cost; copper steps
function assets.minimumPrice(cost, quantity)
    if type(cost) ~= "number" or cost <= 0 or type(quantity) ~= "number" or quantity <= 0 then return nil end
    local multiplier = addon.GetAuctionCutMultiplier()
    if multiplier <= 0 then return nil end
    local function net(unit)
        local gross = unit * quantity
        return gross - (addon.AuctionFee(gross) or 0)
    end
    local unit = math.max(1, math.floor(cost / quantity / multiplier))
    local guard = 0
    while unit > 1 and net(unit - 1) >= cost and guard < 10000 do unit, guard = unit - 1, guard + 1 end
    while net(unit) < cost and guard < 20000 do unit, guard = unit + 1, guard + 1 end
    return unit
end

local function economics(row, cut)
    local gross = row.gross
    row.fee = addon.AuctionFee(gross) or 0
    row.net = gross - row.fee
    row.feeStatus = cut
    row.payout = row.deposit and (row.net + row.deposit) or nil
    local cost = row.cost
    if cost and cost.total and cost.total > 0 then
        row.profit = row.net - cost.total
        row.roi = row.profit / cost.total * 100
        row.minimum = assets.minimumPrice(cost.total, row.quantity)
        -- actual: cost really paid and the cut measured or set; estimated: anything guessed; nothing else is "actual"
        row.profitKind = (not cost.estimate and cut ~= "estimated") and "potential" or "estimated"
    elseif cost and cost.total == 0 then
        row.profit, row.profitKind = row.net, "potential"
    else
        row.profitKind = "unknown"
    end
end

-- Market position ----------------------------------------------------------------------------------------------
-- cheapest, tie, undercut, noForeign, stale, incomplete, unknown. The own quantity is taken out of every price level
-- before anything is compared: a level that only holds own pieces is skipped.
local function levelPosition(row, level, at)
    local age = at - level.at
    if age > prices.FRESH.stale then return "stale", { age = age } end
    local rows = level.rows
    for _, entry in ipairs(rows) do
        if entry.own == nil and entry.has then return "incomplete", { age = age } end
        local foreign = entry.q - (entry.own or 0)
        if foreign > 0 then
            local detail = { price = entry.u, quantity = foreign, age = age, difference = row.unit - entry.u,
                percent = (row.unit - entry.u) / entry.u * 100 }
            if row.unit < entry.u then return "cheapest", detail end
            if row.unit == entry.u then return "tie", detail end
            return "undercut", detail
        end
    end
    if level.count > #rows then return "incomplete", { age = age } end
    return "noForeign", { age = age }
end

function assets.position(row, state, at)
    if row.state ~= "active" or not row.unit then return "unknown", {} end
    local level = state and state.levels and state.levels[row.itemID]
    if level and row.record.commodity == true then return levelPosition(row, level, at) end
    -- without own/foreign separation only one thing is certain: a lower price that is not ours exists
    local unit, age = prices.scanned(row.itemID)
    if unit and age and row.unit > unit then
        if age > prices.FRESH.stale then return "stale", { age = age } end
        return "undercut", { price = unit, age = age, difference = row.unit - unit,
            percent = (row.unit - unit) / unit * 100, partial = true }
    end
    return "unknown", {}
end

-- Today's market price of the pieces of an auction (what buying them again would cost), kept apart from the cost basis.
-- A price that equals the own selling price may be the own listing and is not used.
function assets.replacement(row)
    local info = priceOf(row.itemID)
    if not (info and row.quantity and info.unit ~= row.unit) then return end
    return { unit = info.unit, total = info.unit * row.quantity, age = info.age, source = info.source }
end

-- Rows ------------------------------------------------------------------------------------------------------------
local nameCache = {}
function assets.itemName(itemID)
    local name = nameCache[itemID]
    if name then return name end
    name = addon.GetLoadedItemName and addon.GetLoadedItemName(itemID)
        or C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
    if name then nameCache[itemID] = name end
    return name
end

local function classOf(itemID)
    local get = C_Item and C_Item.GetItemInfoInstant
    if not get then return end
    return (select(6, get(itemID)))
end

-- Every entry of the owned list, evaluated for `at`. -> rows, meta (nil when the list was never read)
function assets.rows(key, market, at)
    at = at or time()
    market = market or (prices.marketKey())
    local entry = assets.store(key)
    local state = entry and entry.markets[market]
    if not (state and state.list) then return nil end
    local _, cut = addon.AuctionCut()
    local rows = {}
    for _, record in ipairs(state.list) do
        local kind = assets.classify(record, at)
        local row = { record = record, id = record.id, itemID = record.itemID, quantity = record.quantity,
            state = kind, unit = record.unit, deposit = record.deposit, expiresAt = record.expiresAt,
            accuracy = record.accuracy or (record.leftEstimated and "band" or nil), seen = record.seen,
            commodity = record.commodity, uid = assets.entryID(record), semantics = record.semantics,
            rawPrice = record.buyout }
        if record.expiresAt then
            row.left = record.expiresAt - at
            row.timeClass = kind == "expired" and "grey" or assets.timeClass(row.left)
            row.soon = kind == "active" and row.left <= SOON
        else
            row.timeClass = "grey"
        end
        if kind == "active" or kind == "sold" then row.gross = record.total end
        rows[#rows + 1] = row
    end
    local ckey = key or (addon.inventory and addon.inventory.currentKey())
    pcall(addon.costing.sync, ckey, market, state.list, at, state.at)
    for _, row in ipairs(rows) do
        if row.gross then
            local lot = (row.state == "active" or row.state == "sold") and row.uid
                and addon.costing.reservation(ckey, market, row.uid) or nil
            row.cost = costOf(row, lot)
            row.replacement = assets.replacement(row)
            economics(row, cut)
            if row.state == "active" then row.position, row.positionInfo = assets.position(row, state, at) end
        end
        row.category = row.itemID and classOf(row.itemID) or nil
    end
    return rows, { at = state.at, age = at - state.at, failedAt = state.failedAt, failedWhy = state.failedWhy,
        cut = cut, market = market }
end

-- The figures above the list, from the rows (so they equal the overview), with how much of them is known.
-- keys: one character key or a list of them; the rows of all of them are in one list (row.char tells which).
function assets.book(keys, market, at)
    at = at or time()
    if type(keys) ~= "table" then keys = { keys } end
    local t = { rows = {}, active = 0, quantity = 0, gross = 0, fee = 0, net = 0, sold = 0, expired = 0,
        unconfirmed = 0, noBuyout = 0, soon = 0, capital = 0, capitalKnown = 0, capitalEstimated = 0,
        costKnown = 0, costEstimated = 0,
        costUnknown = 0, deposit = 0, depositKnown = 0, depositUnknown = 0, profit = 0, profitRows = 0,
        profitNet = 0, profitCost = 0, profitEstimated = false, undercut = 0, payout = 0,
        pending = { value = 0, count = 0, ambiguous = false, duplicateRisk = false, notAdded = 0 },
        read = 0, unread = 0, failed = 0 }
    for _, key in ipairs(keys) do
        local rows, meta = assets.rows(key, market, at)
        local entry = assets.store(key)
        if rows then
            t.read = t.read + 1
            t.meta = t.meta or { at = meta.at, newest = meta.at, cut = meta.cut, market = meta.market, reads = {} }
            t.meta.at = math.min(t.meta.at, meta.at) -- the oldest read
            t.meta.newest = math.max(t.meta.newest, meta.at)
            t.meta.reads[#t.meta.reads + 1] = { char = key, at = meta.at }
            if meta.failedAt then t.failed = t.failed + 1 t.meta.failedWhy = meta.failedWhy end
            for _, row in ipairs(rows) do
                row.char = key
                t.rows[#t.rows + 1] = row
            end
        else
            t.unread = t.unread + 1
        end
        local p = assets.pending(assets.auctions(key, market, at), assets.mail(key), entry and entry.takenSold)
        t.pending.value, t.pending.count = t.pending.value + p.value, t.pending.count + p.count
        t.pending.notAdded = t.pending.notAdded + p.notAdded
        t.pending.ambiguous = t.pending.ambiguous or p.ambiguous
        t.pending.duplicateRisk = t.pending.duplicateRisk or p.duplicateRisk
    end
    if t.read == 0 then return nil, t end
    for _, row in ipairs(t.rows) do
        if row.state == "active" then
            t.active, t.quantity = t.active + 1, t.quantity + (row.quantity or 0)
            t.gross, t.fee, t.net = t.gross + row.gross, t.fee + row.fee, t.net + row.net
            if row.soon then t.soon = t.soon + 1 end
            if row.position == "undercut" then t.undercut = t.undercut + 1 end
            if row.deposit then t.deposit, t.depositKnown = t.deposit + row.deposit, t.depositKnown + 1
            else t.depositUnknown = t.depositUnknown + 1 end
            local cost = row.cost
            if cost and cost.total then
                t.capital = t.capital + cost.total
                t.costKnown, t.costEstimated = t.costKnown + (cost.known or 0), t.costEstimated + (cost.estimated or 0)
                if cost.estimate then t.capitalEstimated = t.capitalEstimated + 1
                else t.capitalKnown = t.capitalKnown + 1 end
                if row.profit then
                    t.profit, t.profitRows = t.profit + row.profit, t.profitRows + 1
                    t.profitNet, t.profitCost = t.profitNet + row.net, t.profitCost + cost.total
                    if row.profitKind == "estimated" then t.profitEstimated = true end
                end
            else
                t.costUnknown = t.costUnknown + 1
            end
        elseif row.state == "sold" or row.state == "soldUnconfirmed" then
            t.sold = t.sold + 1
        elseif row.state == "expired" then
            t.expired = t.expired + 1
        elseif row.state == "unconfirmed" then
            t.unconfirmed = t.unconfirmed + 1
        elseif row.state == "noBuyout" then
            t.noBuyout = t.noBuyout + 1
        end
    end
    t.roi = t.profitCost > 0 and t.profit / t.profitCost * 100 or nil
    t.payout = t.depositKnown == t.active and t.active > 0 and (t.net + t.deposit) or nil
    return t
end

-- Filters and sorting -------------------------------------------------------------------------------------------
-- Only filters that the data can answer: the "undercut" one needs a market position, "unknown cost" a missing basis.
assets.FILTERS = { "all", "active", "sold", "soon", "undercut", "profit", "loss", "noCost" }

local function matches(row, filter)
    if filter == "all" then return true end
    if filter == "active" then return row.state == "active" end
    if filter == "sold" then return row.state == "sold" or row.state == "soldUnconfirmed" end
    if filter == "soon" then return row.soon == true end
    if filter == "undercut" then return row.position == "undercut" end
    if filter == "profit" then return row.profit ~= nil and row.profit > 0 end
    if filter == "loss" then return row.profit ~= nil and row.profit < 0 end
    if filter == "noCost" then return row.state == "active" and (not row.cost or row.cost.total == nil) end
    return true
end

function assets.filterRows(rows, options)
    options = options or {}
    local out = {}
    local text = options.text and options.text:lower() or ""
    for _, row in ipairs(rows) do
        local ok = matches(row, options.filter or "all")
        if ok and options.category and row.category ~= options.category then ok = false end
        if ok and text ~= "" then
            local name = (assets.itemName(row.itemID) or ""):lower()
            ok = name:find(text, 1, true) ~= nil
        end
        if ok then out[#out + 1] = row end
    end
    return out
end

assets.COLUMNS = { "name", "quantity", "unit", "gross", "capital", "profit", "roi", "left" }
local function sortValue(row, column)
    if column == "name" then return (assets.itemName(row.itemID) or ("item:" .. tostring(row.itemID))):lower() end
    if column == "quantity" then return row.quantity end
    if column == "status" then return row.state end
    if column == "unit" then return row.unit end
    if column == "gross" then return row.gross end
    if column == "capital" then return row.cost and row.cost.total end
    if column == "net" then return row.net end
    if column == "profit" then return row.profit end
    if column == "position" then
        local rank = { undercut = 1, tie = 2, cheapest = 3, noForeign = 4, stale = 5, incomplete = 6, unknown = 7 }
        return rank[row.position or "unknown"] or 7
    end
    if column == "roi" then return row.roi end
    if column == "left" then return row.left end
end

-- Unknown values go to the end in either direction; ties keep the order of the list (auction number)
function assets.sortRows(rows, column, descending)
    local function before(a, b)
        local x, y = sortValue(a, column), sortValue(b, column)
        if x == nil or y == nil then
            if x == nil and y == nil then return (a.id or 0) < (b.id or 0) end
            return x ~= nil
        end
        if x == y then return (a.id or 0) < (b.id or 0) end
        if descending then return x > y end
        return x < y
    end
    table.sort(rows, before)
    return rows
end
