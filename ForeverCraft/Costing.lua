local _, addon = ...

-- Cost lots (0.1.227): what the items of this character really cost. One FIFO queue of open lots per item and
-- character; moving items between bags, bank, slots and stacks never touches it (the queue knows the item, not the place).
--
-- A lot is something that really happened: n pieces for a total, bought or crafted. The total is kept, not a price per
-- piece, so that splitting a lot never loses a copper (the part that leaves gets floor(total * n / quantity), the rest
-- keeps the remainder). Fields:
--   seq    order of the lot (FIFO); a returned lot goes back to its place
--   qty    pieces left in the lot
--   total  money really spent for those pieces (the "known" cost)
--   est    estimated money for a part whose cost was not recorded (frozen when the lot was made, never repriced)
--   gap    true when part of the lot has no cost basis at all (neither recorded nor estimated)
--   kind   "purchase" | "crafted" | "mixed"
--   src    "auction" | "merchant" | "craft" | "manual"
--   q      quality of the assignment: "confirmed" | "quoted" | "verified" | "measured" | "range" | "manual"
--   transit  until when the piece is probably still in the mail (a purchase, a returned auction): reconciliation with the
--            bags does not remove it before
--
-- An auction reserves the lots of its pieces when it is posted (a hold first, bound to the auction as soon as it appears
-- in the own list). A sale uses the reserved lots exactly once; a cancelled or expired auction gives them back.
-- Pieces that were in the bags before anything was recorded have no lot: their cost stays unknown, never zero.
-- Stored in ForeverCraftFinance.assets[character].costs; completed lots are not kept (only a short list of the latest
-- sales for the later trade statistics).

local assets = addon.assets
local costing = {}
addon.costing = costing

local MAX_LOTS = 40            -- open lots per item; the two oldest are merged beyond that
local MAX_REALIZED = 60
local TRANSIT = 31 * 86400     -- mail keeps goods for 30 days
local HOLD_KEEP = 24 * 3600
local DEDUP = 10               -- seconds: the same reference twice is one purchase

local function now() return time() end

-- Storage -------------------------------------------------------------------------------------------------------------
local function root(key)
    local entry = assets.store(key)
    if not entry then return end
    local c = entry.costs
    if type(c) ~= "table" then
        c = {}
        entry.costs = c
    end
    c.pools, c.res, c.holds, c.real = c.pools or {}, c.res or {}, c.holds or {}, c.real or {}
    c.stats, c.seq = c.stats or {}, c.seq or 0
    -- 0.1.226 kept lots per piece in entry.costLots (nothing wrote them): carried over once as purchases
    if type(entry.costLots) == "table" then
        for itemID, list in pairs(entry.costLots) do
            for _, old in ipairs(list) do
                if type(old.qty) == "number" and type(old.unit) == "number" and old.qty > 0 and old.unit >= 0 then
                    c.seq = c.seq + 1
                    local pool = c.pools[itemID] or {}
                    c.pools[itemID] = pool
                    pool[#pool + 1] = { seq = c.seq, at = old.at or now(), qty = old.qty, total = old.unit * old.qty,
                        est = 0, kind = old.kind == "crafted" and "crafted" or "purchase", src = old.source or "manual",
                        q = "manual" }
                end
            end
        end
        entry.costLots = nil
    end
    return c, entry
end
costing.root = root

local function bump(c, name, amount)
    c.stats[name] = (c.stats[name] or 0) + (amount or 1)
end
costing.bump = function(key, name, amount)
    local c = root(key)
    if c then bump(c, name, amount) end
end

local function changed(itemID)
    if assets.invalidateCosts then assets.invalidateCosts() end
    if addon.prices and addon.prices.levels then addon.prices.levels.invalidate(itemID) end
    if addon.finance and addon.finance.onChange then addon.finance.onChange() end
end

-- Lots ----------------------------------------------------------------------------------------------------------------
local function copy(lot)
    local out = {}
    for field, value in pairs(lot) do out[field] = value end
    return out
end

local function joinKind(a, b)
    if a == b then return a end
    return "mixed"
end

-- the part of a lot that leaves: n pieces, with floor-balanced money so that part + rest equal the lot exactly
local function split(lot, n)
    if n >= lot.qty then
        local whole = copy(lot)
        lot.qty, lot.total, lot.est = 0, 0, 0
        return whole
    end
    local part = copy(lot)
    part.qty = n
    part.total = math.floor(lot.total * n / lot.qty)
    part.est = math.floor((lot.est or 0) * n / lot.qty)
    lot.total, lot.est, lot.qty = lot.total - part.total, (lot.est or 0) - part.est, lot.qty - n
    return part
end

local function mergeOldest(pool, c)
    while #pool > MAX_LOTS do
        local a, b = pool[1], pool[2]
        a.qty, a.total, a.est = a.qty + b.qty, a.total + b.total, (a.est or 0) + (b.est or 0)
        a.kind, a.gap = joinKind(a.kind, b.kind), a.gap or b.gap or nil
        a.transit = (a.transit and b.transit) and math.max(a.transit, b.transit) or nil
        table.remove(pool, 2)
        bump(c, "merged")
    end
end

-- Records pieces that were really paid for or crafted. total: money for ALL qty pieces.
-- opts: kind, src, q, est, gap, ref, transit, at
function costing.addLot(key, itemID, qty, total, opts)
    opts = opts or {}
    if type(itemID) ~= "number" or type(qty) ~= "number" or qty <= 0 or qty ~= math.floor(qty) then return false end
    if type(total) ~= "number" or total < 0 or total ~= math.floor(total) then return false end
    local c = root(key)
    if not c then return false end
    local at = opts.at or now()
    if opts.ref then
        c.recent = c.recent or {}
        for ref, when in pairs(c.recent) do if at - when > DEDUP then c.recent[ref] = nil end end
        if c.recent[opts.ref] then
            bump(c, "duplicates")
            return false
        end
        c.recent[opts.ref] = at
    end
    c.seq = c.seq + 1
    local pool = c.pools[itemID] or {}
    c.pools[itemID] = pool
    pool[#pool + 1] = { seq = c.seq, at = at, qty = qty, total = total, est = opts.est or 0, gap = opts.gap or nil,
        kind = opts.kind or "purchase", src = opts.src, q = opts.q, transit = opts.transit and (at + TRANSIT) or nil }
    mergeOldest(pool, c)
    changed(itemID)
    return true
end

-- FIFO: takes up to qty pieces from the oldest lots. -> parts, taken
function costing.take(key, itemID, qty)
    local c = root(key)
    local parts, taken = {}, 0
    local pool = c and c.pools[itemID]
    if not pool or qty <= 0 then return parts, 0 end
    local index = 1
    while index <= #pool and taken < qty do
        local lot = pool[index]
        local part = split(lot, math.min(qty - taken, lot.qty))
        parts[#parts + 1] = part
        taken = taken + part.qty
        if lot.qty <= 0 then table.remove(pool, index) else index = index + 1 end
    end
    if #pool == 0 then c.pools[itemID] = nil end
    if taken > 0 then changed(itemID) end
    return parts, taken
end

-- gives parts back to their places (a lot that was only partly taken joins its rest again)
function costing.restore(key, itemID, parts, transit)
    local c = root(key)
    if not c or #parts == 0 then return end
    local pool = c.pools[itemID] or {}
    c.pools[itemID] = pool
    for _, part in ipairs(parts) do
        if transit then part.transit = now() + TRANSIT end
        local placed
        for index, lot in ipairs(pool) do
            if lot.seq == part.seq then
                lot.qty, lot.total, lot.est = lot.qty + part.qty, lot.total + part.total, (lot.est or 0) + (part.est or 0)
                lot.gap = lot.gap or part.gap
                placed = true
                break
            end
            if lot.seq > part.seq then
                table.insert(pool, index, part)
                placed = true
                break
            end
        end
        if not placed then pool[#pool + 1] = part end
    end
    mergeOldest(pool, c)
    changed(itemID)
end

function costing.pool(key, itemID)
    local c = root(key)
    local pool = c and c.pools[itemID]
    local info = { qty = 0, total = 0, est = 0, lots = 0, gap = false }
    for _, lot in ipairs(pool or {}) do
        info.qty, info.total, info.est = info.qty + lot.qty, info.total + lot.total, info.est + (lot.est or 0)
        info.lots = info.lots + 1
        if lot.gap then info.gap = true end
    end
    return info
end

function costing.itemsWithLots(key)
    local c = root(key)
    local list = {}
    for itemID in pairs(c and c.pools or {}) do list[#list + 1] = itemID end
    table.sort(list)
    return list
end

-- sum of the parts: { qty, total, est, gap, kind }
local function sum(parts)
    local s = { qty = 0, total = 0, est = 0, gap = false }
    for _, part in ipairs(parts) do
        s.qty, s.total, s.est = s.qty + part.qty, s.total + part.total, s.est + (part.est or 0)
        if part.gap then s.gap = true end
        s.kind = s.kind and joinKind(s.kind, part.kind) or part.kind
    end
    return s
end
costing.sum = sum

-- Holds and reservations ------------------------------------------------------------------------------------------
-- A hold is made when an auction is posted (the call is seen, the auction does not exist in the list yet). It binds to
-- the auction when the own list shows it; a hold that finds no auction (post error) returns after a day, or at once on
-- AUCTION_HOUSE_POST_ERROR.
function costing.hold(key, market, itemID, qty)
    local c = root(key)
    if not c or type(itemID) ~= "number" or type(qty) ~= "number" or qty <= 0 then return end
    local parts, taken = costing.take(key, itemID, qty)
    c.holdSeq = (c.holdSeq or 0) + 1
    c.holds[c.holdSeq] = { itemID = itemID, qty = qty, taken = taken, parts = parts, at = now(), market = market }
    bump(c, "holds")
    return c.holdSeq
end

local function freeHold(c, id, key, giveBack)
    local hold = c.holds[id]
    if not hold then return end
    c.holds[id] = nil
    if giveBack and #hold.parts > 0 then costing.restore(key, hold.itemID, hold.parts, false) end
end

function costing.releaseNewestHold(key)
    local c = root(key)
    if not c then return false end
    local newest
    for id, hold in pairs(c.holds) do
        if not newest or hold.at >= c.holds[newest].at then newest = id end
    end
    if newest then freeHold(c, newest, key, true) bump(c, "holdsFailed") return true end
    return false
end

local function bindHold(c, record, market)
    local best
    for id, hold in pairs(c.holds) do
        if hold.itemID == record.itemID and hold.qty == record.quantity and (hold.market == nil or hold.market == market)
            and (not best or hold.at < c.holds[best].at) then
            best = id
        end
    end
    if not best then return end
    local hold = c.holds[best]
    c.holds[best] = nil
    return { itemID = record.itemID, qty = record.quantity, parts = hold.parts, taken = hold.taken, at = now(),
        via = "hold" }
end

local function realize(c, r, presumed)
    local s = sum(r.parts)
    c.real[#c.real + 1] = { at = now(), itemID = r.itemID, qty = s.qty, total = s.total, est = s.est,
        gap = s.gap or nil, short = r.qty - s.qty, presumed = presumed or nil }
    while #c.real > MAX_REALIZED do table.remove(c.real, 1) end
    bump(c, presumed and "settledPresumed" or "settled")
end

-- Release of one reservation: the lots return (to the mail: transit)
local function give(c, key, r)
    costing.restore(key, r.itemID, r.parts, true)
    bump(c, "released")
end

-- the oldest `count` pieces of one reservation go over to another
local function moveParts(from, to, count)
    while count > 0 and #from.parts > 0 do
        local part = from.parts[1]
        local piece = split(part, math.min(count, part.qty))
        to.parts[#to.parts + 1] = piece
        count = count - piece.qty
        if part.qty <= 0 then table.remove(from.parts, 1) end
    end
end

-- Called after every read of the own list (and before the rows are priced).
function costing.sync(key, market, list, at, readAt)
    local c = root(key)
    if not c then return end
    at = at or now()
    readAt = readAt or at
    c.res[market] = c.res[market] or {}
    local res = c.res[market]
    local seen = {}
    -- the oldest auction number gets the oldest lots
    local ordered = {}
    for _, record in ipairs(list or {}) do ordered[#ordered + 1] = record end
    -- an auction sold in part has two entries with one number: the sold one is handled first
    table.sort(ordered, function(a, b)
        if (a.id or 0) ~= (b.id or 0) then return (a.id or 0) < (b.id or 0) end
        return a.status == "sold" and b.status ~= "sold"
    end)
    local open = {} -- pieces of an auction number that are still listed
    for _, record in ipairs(ordered) do
        if record.id and record.status ~= "sold" then open[record.id] = record.quantity end
    end
    for _, record in ipairs(ordered) do
        local id = assets.entryID(record)
        if id and record.itemID and record.quantity then
            local kind = assets.classify(record, at)
            if (kind == "sold" or kind == "soldUnconfirmed") and id ~= record.id then
                -- the sold pieces take their lots out of the reservation of the listing they came from
                local base, have = res[record.id], res[id] and res[id].qty or 0
                if base and record.quantity > have then
                    local move = math.min(record.quantity - have, base.qty - (open[record.id] or 0))
                    if move > 0 then
                        local sold = res[id] or { itemID = base.itemID, qty = 0, parts = {}, taken = 0, at = at,
                            via = base.via }
                        moveParts(base, sold, move)
                        sold.qty = record.quantity
                        base.qty = base.qty - move
                        res[id] = sold
                        if base.qty <= 0 then res[record.id] = nil end
                    end
                end
            end
            if kind == "active" or kind == "sold" or kind == "soldUnconfirmed" or kind == "noBuyout"
                or kind == "unconfirmed" then
                seen[id] = true
                local r = res[id]
                if not r then
                    r = bindHold(c, record, market)
                    if not r then
                        local parts, taken = costing.take(key, record.itemID, record.quantity)
                        r = { itemID = record.itemID, qty = record.quantity, parts = parts, taken = taken, at = at,
                            via = "late" }
                    end
                    res[id] = r
                elseif record.quantity < r.qty then
                    -- a commodity auction can be bought in part: those pieces are sold, their lots are used up
                    local lost, consumed = r.qty - record.quantity, {}
                    while lost > 0 and #r.parts > 0 do
                        local part = r.parts[1]
                        local piece = split(part, math.min(lost, part.qty))
                        consumed[#consumed + 1] = piece
                        lost = lost - piece.qty
                        if part.qty <= 0 then table.remove(r.parts, 1) end
                    end
                    realize(c, { itemID = r.itemID, qty = r.qty - record.quantity, parts = consumed }, true)
                    r.qty = record.quantity
                end
                r.last = { status = (kind == "sold" or kind == "soldUnconfirmed") and "sold" or "active",
                    expiresAt = record.expiresAt }
                r.missAt = nil
            elseif kind == "cancelled" or kind == "expired" then
                seen[id] = true
                local r = res[id]
                if r then
                    res[id] = nil
                    give(c, key, r)
                end
            end
        end
    end
    for id, r in pairs(res) do
        if not seen[id] then
            local last = r.last or {}
            if last.expiresAt and at > last.expiresAt and last.status ~= "sold" then
                res[id] = nil
                give(c, key, r)
            else
                -- gone from the list: sold (or cancelled by other means). Only a LATER read that still misses it settles
                -- the reservation, so one empty or partial read cannot consume anything. Without a sold status it is
                -- "presumed".
                r.missAt = r.missAt or readAt
                if readAt > r.missAt then
                    res[id] = nil
                    realize(c, r, last.status ~= "sold")
                end
            end
        end
    end
    -- holds that never found an auction
    for id, hold in pairs(c.holds) do
        if at - hold.at > HOLD_KEEP then freeHold(c, id, key, true) bump(c, "holdsExpired") end
    end
end

function costing.onCancelled(key, market, auctionID)
    local c = root(key)
    local r = c and c.res[market] and c.res[market][auctionID]
    if r then
        c.res[market][auctionID] = nil
        give(c, key, r)
    end
end

-- what the lots of one auction cost: { covered, total, est, gap, kind, quality }
function costing.reservation(key, market, auctionID)
    local c = root(key)
    local r = c and c.res[market] and c.res[market][auctionID]
    if not r then return end
    local s = sum(r.parts)
    if s.qty == 0 then return end
    local quality
    for _, part in ipairs(r.parts) do
        if part.q == "quoted" or part.q == "range" or part.q == "measured" then quality = quality or part.q end
    end
    return { covered = s.qty, total = s.total, est = s.est, gap = s.gap, kind = s.kind, quality = quality,
        reserved = r.qty }
end

-- Stock reconciliation -----------------------------------------------------------------------------------------------------
-- Pieces that left the bags and the bank without being posted or crafted (vendor, disenchant, trade, mail, destroyed)
-- cannot be seen one by one. When the stock stays below the open lots for a while, the OLDEST lots are taken out (FIFO)
-- and counted as "unexplained". Lots in transit are exempt; a short deviation changes nothing.
local SUSPECT_AFTER = 10
local suspects = {}

local function heldOf(key, itemID)
    local bags = C_Item and C_Item.GetItemCount and C_Item.GetItemCount(itemID, false) or 0
    local bank = 0
    local counts = addon.inventory and addon.inventory.counts and addon.inventory.counts(itemID)
    local mine = counts and counts[key]
    if mine then bank = mine.bank or 0 end
    return bags + bank
end

function costing.reconcile(key, itemID, held, at)
    local c = root(key)
    local pool = c and c.pools[itemID]
    if not pool then
        suspects[itemID] = nil
        return 0
    end
    at = at or now()
    held = held or heldOf(key, itemID)
    local total, protected = 0, 0
    for _, lot in ipairs(pool) do
        total = total + lot.qty
        if lot.transit and lot.transit > at then protected = protected + lot.qty end
    end
    local short = total - protected - held
    if short <= 0 then
        suspects[itemID] = nil
        return 0
    end
    local mark = suspects[itemID]
    if not mark or mark.short ~= short then
        suspects[itemID] = { at = at, short = short }
        return 0
    end
    if at - mark.at < SUSPECT_AFTER then return 0 end
    suspects[itemID] = nil
    -- oldest lots that are not in transit go first
    local removed, index = 0, 1
    while index <= #pool and removed < short do
        local lot = pool[index]
        if lot.transit and lot.transit > at then
            index = index + 1
        else
            local part = split(lot, math.min(short - removed, lot.qty))
            removed = removed + part.qty
            if lot.qty <= 0 then table.remove(pool, index) else index = index + 1 end
        end
    end
    if #pool == 0 then c.pools[itemID] = nil end
    bump(c, "unexplainedQty", removed)
    bump(c, "unexplained")
    changed(itemID)
    return removed
end

function costing.reconcileAll(key, at)
    local c = root(key)
    if not c then return 0 end
    local total = 0
    for itemID in pairs(c.pools) do total = total + costing.reconcile(key, itemID, nil, at) end
    return total
end

-- A mail with goods was opened: those pieces are in the bags now
function costing.arrived(key, itemID, count)
    local c = root(key)
    local pool = c and c.pools[itemID]
    if not pool then return end
    local left = count or 0
    for _, lot in ipairs(pool) do
        if left > 0 and lot.transit then
            left = left - lot.qty
            lot.transit = nil
        end
    end
end

-- Coverage and figures for the report ----------------------------------------------------------------------------------------
-- cash: money really spent for the open pieces; estimated: frozen estimates for parts without a record. Both are
-- reported apart and never added into one figure here.
function costing.coverage(key)
    local c = root(key)
    local s = { items = 0, lots = 0, qty = 0, cash = 0, estimated = 0, gapLots = 0, reserved = 0, reservedQty = 0,
        holds = 0, covered = 0, stock = 0, realized = c and #c.real or 0, stats = c and c.stats or {} }
    if not c then return s end
    for itemID, pool in pairs(c.pools) do
        s.items = s.items + 1
        local poolQty = 0
        for _, lot in ipairs(pool) do
            s.lots, s.qty, s.cash, s.estimated = s.lots + 1, s.qty + lot.qty, s.cash + lot.total,
                s.estimated + (lot.est or 0)
            poolQty = poolQty + lot.qty
            if lot.gap then s.gapLots = s.gapLots + 1 end
        end
        local held = heldOf(key, itemID)
        s.stock = s.stock + math.max(held, poolQty)
        s.covered = s.covered + math.min(held, poolQty)
    end
    for _, market in pairs(c.res) do
        for _, r in pairs(market) do
            s.reserved = s.reserved + 1
            s.reservedQty = s.reservedQty + r.qty
        end
    end
    for _ in pairs(c.holds) do s.holds = s.holds + 1 end
    return s
end

-- The earliest recorded cost evidence of one item (diagnosis sample)
function costing.sample(key, itemID)
    local c = root(key)
    local pool = c and c.pools[itemID]
    if not pool or not pool[1] then return end
    local lot = pool[1]
    return { qty = lot.qty, total = lot.total, est = lot.est, kind = lot.kind, src = lot.src, q = lot.q }
end
