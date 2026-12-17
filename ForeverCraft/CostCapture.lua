local _, addon = ...
-- luacheck: read_globals GetInboxItem

-- Recording of real costs (0.1.227): purchases at the auction house and at merchants, and the cost that flows into a
-- crafted item. Everything here only LISTENS (events and read-only post-hooks); nothing is bought, confirmed, posted or
-- crafted for the player, and no protected function is touched.
--
-- Rules that hold for every path:
--   * a price query or an attempt is no purchase: a cost lot exists only after the client reported success
--   * a failed, cancelled or abandoned attempt records nothing
--   * one transaction is one lot, however many events announce it; goods that arrive by mail never record anything
--   * what cannot be assigned unambiguously is not recorded as a cost; it is counted (and sampled) for the diagnosis
--
-- Sources (documented in the Blizzard UI of build 71309, observed on the client only where /fcscan diag says so):
--   commodity   StartCommoditiesPurchase / ConfirmCommoditiesPurchase (hooks), COMMODITY_PRICE_UPDATED,
--               COMMODITY_PURCHASE_SUCCEEDED, COMMODITY_PURCHASED, COMMODITY_PURCHASE_FAILED
--   single item PlaceBid (hook), AUCTION_HOUSE_PURCHASE_COMPLETED, ITEM_PURCHASED
--   merchant    BuyMerchantItem (hook) checked against the real change of money and item count
--   crafting    UNIT_SPELLCAST_* of the player for a known recipe, checked against the real change of the bags

local costing = addon.costing
local prices = addon.prices

local cap = {}
addon.costCapture = cap

local FINAL_DELAY = 1.0        -- seconds the money and the bags get to follow the success event
local MERCHANT_WAIT = 1.5
local CRAFT_IDLE = 1.5
local DUPLICATE_WINDOW = 5

cap.stats = {}                 -- this session only; the lasting figures are in costing (per character)
local samples = {}
cap.samples = samples
local MAX_SAMPLES = 6

local function key() return addon.inventory and addon.inventory.currentKey and addon.inventory.currentKey() end

local function count(name, n)
    cap.stats[name] = (cap.stats[name] or 0) + (n or 1)
    costing.bump(key(), name, n)
end

local function sample(kind, line)
    samples[kind] = samples[kind] or {}
    local list = samples[kind]
    list[#list + 1] = line
    while #list > MAX_SAMPLES do table.remove(list, 1) end
end

local function itemCount(itemID)
    return C_Item and C_Item.GetItemCount and C_Item.GetItemCount(itemID, false) or 0
end

local function stackSize(itemID)
    local get = C_Item and C_Item.GetItemInfo
    if not get then return end
    local ok, _, _, _, _, _, _, _, stack = pcall(get, itemID)
    return ok and type(stack) == "number" and stack or nil
end

local function record(itemID, qty, total, opts)
    local k = key()
    if not k then return false end
    local ok = costing.addLot(k, itemID, qty, total, opts)
    if ok then count(opts.src == "auction" and "purchasesRecorded" or opts.src == "merchant" and "merchantRecorded"
        or "recorded") end
    return ok
end

-- Auction house: commodities ------------------------------------------------------------------------------------------------
local state = { items = {} }
cap.state = state

function cap.startCommodity(itemID, quantity)
    if state.commodity and not state.commodity.done and state.commodity.confirmed then
        count("purchasesAbandoned")
    end
    state.commodity = { itemID = itemID, quantity = quantity, at = time() }
end

-- the price the client announces for the quantity of the attempt; after the confirmation it is no longer used
function cap.priceUpdated(unit, total)
    local pc = state.commodity
    if pc and not pc.confirmed and type(total) == "number" then pc.unit, pc.total = unit, total end
end

function cap.confirmCommodity(itemID, quantity)
    local pc = state.commodity
    if not (pc and pc.itemID == itemID) then
        -- confirmed without a seen start: the price is unknown, a purchase can still be measured
        pc = { itemID = itemID, quantity = quantity, at = time(), noStart = true }
        state.commodity = pc
    end
    pc.confirmed, pc.confirmQty, pc.moneyBefore, pc.confirmedAt = true, quantity, GetMoney(), time()
end

function cap.cancelCommodity()
    local pc = state.commodity
    if pc and not pc.done then count(pc.confirmed and "purchasesAbandoned" or "purchasesCancelled") end
    state.commodity = nil
end

local function finalizeCommodity(pc)
    if pc.done then return end
    pc.done = true
    if state.commodity == pc then state.commodity = nil end
    state.lastDone = { at = time(), itemID = pc.itemID }
    local qty = pc.eventQty or pc.confirmQty
    if not (qty and qty > 0) then return count("purchasesUnassigned") end
    local quoteFits = pc.total and pc.quantity == qty and pc.confirmQty == qty
    local delta = pc.moneyBefore and pc.moneyBefore - GetMoney() or nil
    if delta and delta <= 0 then delta = nil end
    local total, quality
    if quoteFits and delta == pc.total then total, quality = pc.total, "confirmed"
    elseif quoteFits then
        total, quality = pc.total, "quoted"
        if delta then
            count("purchasesMismatch")
            sample("purchase", ("commodity %d x %d: quote %d, money change %d"):format(pc.itemID, qty, pc.total, delta))
        end
    elseif delta and not pc.total then
        total, quality = delta, "measured"
    end
    if not total then
        count("purchasesUnassigned")
        sample("purchase", ("commodity %d x %s: no usable price (quote %s, money change %s)"):format(pc.itemID,
            tostring(qty), tostring(pc.total), tostring(delta)))
        return
    end
    local ok = record(pc.itemID, qty, total, { kind = "purchase", src = "auction", q = quality, transit = true,
        ref = ("ah:c:%d:%d:%d"):format(pc.itemID, qty, pc.confirmedAt or 0) })
    if ok then
        sample("purchase", ("commodity %d x %d for %d (%s)"):format(pc.itemID, qty, total, quality))
    end
end

-- COMMODITY_PURCHASE_SUCCEEDED (no payload) and COMMODITY_PURCHASED (itemID, quantity) announce the same purchase
function cap.commoditySucceeded(itemID, quantity)
    local pc = state.commodity
    if not (pc and pc.confirmed) or (itemID and pc.itemID ~= itemID) then
        local last = state.lastDone
        if last and time() - last.at <= DUPLICATE_WINDOW then return count("duplicateEvents") end
        return count("purchasesUnassigned")
    end
    if quantity then pc.eventQty = quantity end
    if pc.finalizing then return count("duplicateEvents") end
    pc.finalizing = true
    C_Timer.After(FINAL_DELAY, function() finalizeCommodity(pc) end)
end

function cap.commodityFailed()
    local pc = state.commodity
    if pc then
        pc.done = true
        state.commodity = nil
        count("purchasesFailed")
    end
end

-- Auction house: single items -----------------------------------------------------------------------------------------------
-- The result of the search the player is looking at carries quantity and item of an auction id
function cap.noteItemKey(itemKey) state.itemKey = itemKey end

local function findResult(auctionID)
    local AH = rawget(_G, "C_AuctionHouse")
    local itemKey = state.itemKey
    if not (AH and AH.GetNumItemSearchResults and AH.GetItemSearchResultInfo and itemKey) then return end
    local ok, total = pcall(AH.GetNumItemSearchResults, itemKey)
    if not ok or type(total) ~= "number" then return end
    for index = 1, math.min(total, 400) do
        local okRow, info = pcall(AH.GetItemSearchResultInfo, itemKey, index)
        if okRow and type(info) == "table" and info.auctionID == auctionID then return info end
    end
end

function cap.bid(auctionID, amount)
    if type(auctionID) ~= "number" or type(amount) ~= "number" then return end
    local info = findResult(auctionID)
    state.items[auctionID] = { amount = amount, at = time(), moneyBefore = GetMoney(),
        itemID = info and info.itemKey and info.itemKey.itemID or nil, quantity = info and info.quantity or nil,
        buyout = info and info.buyoutAmount or nil }
end

local function finalizeItem(auctionID, pi)
    if pi.done then return end
    pi.done = true
    state.items[auctionID] = nil
    state.lastDone = { at = time(), itemID = pi.itemID or pi.eventItem }
    local itemID = pi.itemID or pi.eventItem
    local quantity = pi.quantity
    if not quantity and itemID and stackSize(itemID) == 1 then quantity = 1 end
    -- a bid that is no buyout is no purchase; a missing quantity cannot be guessed for stackable goods
    if pi.buyout and pi.amount < pi.buyout then return count("purchasesCancelled") end
    if not (itemID and quantity) then
        count("purchasesUnassigned")
        sample("purchase", ("item purchase %s: item %s, quantity %s"):format(tostring(auctionID), tostring(itemID),
            tostring(quantity)))
        return
    end
    local delta = pi.moneyBefore - GetMoney()
    local quality = delta == pi.amount and "confirmed" or "quoted"
    if delta > 0 and delta ~= pi.amount then
        count("purchasesMismatch")
        sample("purchase", ("item %d: price %d, money change %d"):format(itemID, pi.amount, delta))
    end
    if record(itemID, quantity, pi.amount, { kind = "purchase", src = "auction", q = quality, transit = true,
        ref = ("ah:i:%d"):format(auctionID) }) then
        sample("purchase", ("item %d x %d for %d (%s)"):format(itemID, quantity, pi.amount, quality))
    end
end

function cap.itemCompleted(auctionID)
    local pi = state.items[auctionID]
    if not pi then
        local last = state.lastDone
        if last and time() - last.at <= DUPLICATE_WINDOW then return count("duplicateEvents") end
        return count("purchasesUnassigned")
    end
    if pi.completed then return count("duplicateEvents") end
    pi.completed = true
    C_Timer.After(FINAL_DELAY, function() finalizeItem(auctionID, pi) end)
end

function cap.itemPurchased(itemID)
    local newest
    for _, pi in pairs(state.items) do
        if pi.completed and not pi.done and (not newest or pi.at >= newest.at) then newest = pi end
    end
    if newest then newest.eventItem = itemID end
end

-- Merchants -----------------------------------------------------------------------------------------------------------------
function cap.buyMerchant(index)
    local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo and C_MerchantFrame.GetItemInfo(index)
    local link = GetMerchantItemLink and GetMerchantItemLink(index)
    local itemID = link and tonumber(tostring(link):match("item:(%d+)"))
    if not (type(info) == "table" and itemID) then return count("merchantUnassigned") end
    if info.hasExtendedCost or type(info.price) ~= "number" or info.price <= 0 then return count("merchantNotMoney") end
    local group = state.merchant and state.merchant[itemID]
    if group and not group.done then
        group.requests = group.requests + 1
        group.stamp = group.stamp + 1
    else
        group = { itemID = itemID, bundle = math.max(1, info.stackCount or 1), price = info.price, requests = 1,
            moneyBefore = GetMoney(), countBefore = itemCount(itemID), stamp = 1, at = time() }
        state.merchant = state.merchant or {}
        state.merchant[itemID] = group
    end
    local stamp = group.stamp
    C_Timer.After(MERCHANT_WAIT, function()
        if group.done or group.stamp ~= stamp then return end
        group.done = true
        state.merchant[itemID] = nil
        local gained = itemCount(itemID) - group.countBefore
        local paid = group.moneyBefore - GetMoney()
        if gained <= 0 or paid <= 0 then return count("merchantFailed") end
        local bundles = gained / group.bundle
        if bundles ~= math.floor(bundles) or paid ~= bundles * group.price then
            count("merchantUnassigned")
            sample("merchant", ("item %d: +%d pieces, -%d money, price %d per %d"):format(itemID, gained, paid,
                group.price, group.bundle))
            return
        end
        if record(itemID, gained, paid, { kind = "purchase", src = "merchant", q = "verified",
            ref = ("m:%d:%d:%d"):format(itemID, gained, group.at) }) then
            sample("merchant", ("item %d x %d for %d (verified)"):format(itemID, gained, paid))
        end
    end)
end

-- Crafting --------------------------------------------------------------------------------------------------------------------
local session

local function snapshot(recipe)
    local counts = {}
    for itemID in pairs(recipe.reagents) do counts[itemID] = itemCount(itemID) end
    counts[recipe.outputItemID] = itemCount(recipe.outputItemID)
    return counts
end

local function usable(recipeID)
    local book = addon.recipeBook
    local record_ = book and book.get and book.get(recipeID)
    if not record_ or record_.kind ~= "item" or not record_.outputItemID or record_.hasChoice then return end
    if not record_.reagents or not next(record_.reagents) then return end
    if record_.reagents[record_.outputItemID] then return end
    return record_
end

function cap.finalizeCraft()
    local s = session
    session = nil
    if not s then return end
    local k = key()
    if not k then return end
    local after = snapshot(s.recipe)
    local runs, valid = nil, true
    for itemID, need in pairs(s.recipe.reagents) do
        local used = s.before[itemID] - after[itemID]
        local times = 0
        if used > 0 then
            if used % need == 0 then times = used / need else valid = false end
        elseif used < 0 then
            valid = false
        end
        if runs == nil then runs = times elseif runs ~= times then valid = false end
    end
    if valid and runs == 0 then return count("craftsCancelled") end   -- nothing was used: nothing happened
    local gain = after[s.recipe.outputItemID] - s.before[s.recipe.outputItemID]
    local minimum, maximum = s.recipe.outputMin, s.recipe.outputMax
    local quality
    if valid and runs <= s.succeeded and minimum then
        if maximum == nil or maximum == minimum then
            if gain == runs * minimum then quality = "verified" end
        elseif gain >= runs * minimum and gain <= runs * maximum then
            quality = "range"
        end
    end
    if valid and runs < s.succeeded then count("craftsPartial") end
    -- the reagents are gone in any case: their lots leave the queue
    local totals = { total = 0, est = 0, gap = false }
    local shorts = {}
    if valid and runs > 0 then
        for itemID, need in pairs(s.recipe.reagents) do
            local parts, taken = costing.take(k, itemID, runs * need)
            local sum = costing.sum(parts)
            totals.total, totals.est = totals.total + sum.total, totals.est + sum.est
            if sum.gap then totals.gap = true end
            if taken < runs * need then shorts[itemID] = runs * need - taken end
        end
    end
    if not (quality and valid and runs > 0 and gain > 0) then
        count("craftsUnclear")
        sample("craft", ("recipe %d: runs %s, succeeded %d, output change %d (expected %s-%s), cost lots taken: %d"):format(
            s.recipe.id, tostring(runs), s.succeeded, gain, tostring(minimum), tostring(maximum), totals.total))
        return
    end
    -- reagents without a recorded cost: estimated at today's market price, kept apart from the money really spent
    local estimated, gap = totals.est, totals.gap
    local missing = 0
    for itemID, quantity in pairs(shorts) do
        missing = missing + quantity
        local info = prices.lookup(itemID)
        if info and info.status ~= "outdated" and info.unit and info.unit > 0 then
            estimated = estimated + info.unit * quantity
        else
            gap = true
        end
    end
    if totals.total == 0 and estimated == 0 then
        count("craftsNoBasis")
        return
    end
    if costing.addLot(k, s.recipe.outputItemID, gain, totals.total,
        { kind = "crafted", src = "craft", q = quality, est = estimated, gap = gap or nil }) then
        count("craftsRecorded")
        if missing > 0 then count("craftsPartialBasis") end
        sample("craft", ("recipe %d: %d runs, %d x item %d, cost %d (+ estimated %d%s), %s"):format(s.recipe.id, runs,
            gain, s.recipe.outputItemID, totals.total, estimated, gap and ", part unknown" or "", quality))
    end
end

local function touch()
    if not session then return end
    session.token = session.token + 1
    local token = session.token
    C_Timer.After(CRAFT_IDLE, function()
        if session and session.token == token then cap.finalizeCraft() end
    end)
end

function cap.castStart(spellID)
    local recipe = usable(spellID)
    if session and (not recipe or session.recipe.id ~= spellID) then cap.finalizeCraft() end
    if not recipe then return end
    if not session then
        session = { recipe = recipe, before = snapshot(recipe), succeeded = 0, failed = 0, token = 0 }
    end
    touch()
end

function cap.castSucceeded(spellID)
    if session and session.recipe.id == spellID then
        session.succeeded = session.succeeded + 1
        touch()
    end
end

function cap.castStopped(spellID)
    if session and session.recipe.id == spellID then
        session.failed = session.failed + 1
        touch()
    end
end

function cap.session() return session end

-- Mail: goods that arrive are no new purchase, they only end the "in the mail" state of a lot --------------------------------
function cap.mailTaken(index)
    local k = key()
    if not (k and GetInboxItem) then return end
    for attachment = 1, 12 do
        local ok, _, itemID, _, itemCount_ = pcall(GetInboxItem, index, attachment)
        if ok and type(itemID) == "number" then costing.arrived(k, itemID, itemCount_) end
    end
end

-- Stock reconciliation (pieces that left without a record) ----------------------------------------------------------------------
function cap.reconcile()
    local k = key()
    if k then costing.reconcileAll(k) end
end

-- Events and hooks ----------------------------------------------------------------------------------------------------------------
function cap.onEvent(event, a, b, c)
    if issecretvalue and event:sub(1, 15) == "UNIT_SPELLCAST_" and issecretvalue(c) then return end
    if event == "COMMODITY_PRICE_UPDATED" then cap.priceUpdated(a, b)
    elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then cap.commoditySucceeded()
    elseif event == "COMMODITY_PURCHASED" then cap.commoditySucceeded(a, b)
    elseif event == "COMMODITY_PURCHASE_FAILED" then cap.commodityFailed()
    elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then cap.itemCompleted(a)
    elseif event == "ITEM_PURCHASED" then cap.itemPurchased(a)
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then cap.noteItemKey(type(a) == "table" and a or nil)
    elseif event == "AUCTION_HOUSE_CLOSED" then
        if state.commodity and not state.commodity.done then cap.cancelCommodity() end
        state.items = {}
    elseif event == "AUCTION_HOUSE_POST_ERROR" then
        local k = key()
        if k and costing.releaseNewestHold(k) then count("postFailed") end
    elseif event == "UNIT_SPELLCAST_START" then cap.castStart(c)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then cap.castSucceeded(c)
    elseif event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_FAILED"
        or event == "UNIT_SPELLCAST_FAILED_QUIET" then
        cap.castStopped(c)
    end
end

if CreateFrame and addon.modules then
    local frame = CreateFrame("Frame")
    addon.modules.listen("finance", frame, { "COMMODITY_PRICE_UPDATED", "COMMODITY_PURCHASE_SUCCEEDED",
        "COMMODITY_PURCHASED", "COMMODITY_PURCHASE_FAILED", "AUCTION_HOUSE_PURCHASE_COMPLETED", "ITEM_PURCHASED",
        "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_POST_ERROR",
        { "UNIT_SPELLCAST_START", "player" }, { "UNIT_SPELLCAST_SUCCEEDED", "player" },
        { "UNIT_SPELLCAST_INTERRUPTED", "player" }, { "UNIT_SPELLCAST_FAILED", "player" },
        { "UNIT_SPELLCAST_FAILED_QUIET", "player" } })
    frame:SetScript("OnEvent", function(_, event, a, b, c) cap.onEvent(event, a, b, c) end)
    addon.modules.ticker("finance", 60, cap.reconcile)
    addon.modules.hooks("finance", nil, function() state.commodity, state.items, session = nil, {}, nil end)

    local installed
    local function installHooks()
        if installed then return end
        installed = true
        local function on() return addon.modules.enabled("finance") end
        local AH = rawget(_G, "C_AuctionHouse")
        if AH then
            if AH.StartCommoditiesPurchase then
                hooksecurefunc(AH, "StartCommoditiesPurchase", function(itemID, quantity)
                    if on() then cap.startCommodity(itemID, quantity) end
                end)
            end
            if AH.ConfirmCommoditiesPurchase then
                hooksecurefunc(AH, "ConfirmCommoditiesPurchase", function(itemID, quantity)
                    if on() then cap.confirmCommodity(itemID, quantity) end
                end)
            end
            if AH.CancelCommoditiesPurchase then
                hooksecurefunc(AH, "CancelCommoditiesPurchase", function() if on() then cap.cancelCommodity() end end)
            end
            if AH.PlaceBid then
                hooksecurefunc(AH, "PlaceBid", function(auctionID, amount)
                    if on() then cap.bid(auctionID, amount) end
                end)
            end
        end
        if rawget(_G, "BuyMerchantItem") then
            hooksecurefunc("BuyMerchantItem", function(index) if on() then cap.buyMerchant(index) end end)
        end
        if rawget(_G, "TakeInboxItem") then
            hooksecurefunc("TakeInboxItem", function(index) if on() then cap.mailTaken(index) end end)
        end
        if rawget(_G, "AutoLootMailItem") then
            hooksecurefunc("AutoLootMailItem", function(index) if on() then cap.mailTaken(index) end end)
        end
    end
    local loader = CreateFrame("Frame")
    loader:RegisterEvent("PLAYER_ENTERING_WORLD")
    loader:SetScript("OnEvent", installHooks)
    cap.installHooks = installHooks
end
