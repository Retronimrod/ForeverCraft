local _, addon = ...

-- Item-value evaluation for the tooltip extension: vendor price, auction house
-- value (via addon.GetMarketEstimate, Materials.lua) and disenchant value.
--
-- Disenchant data sources, in order of preference:
--   1. Auctionator's own Enchant module (Auctionator.Enchant.*), when Auctionator is
--      installed. This is Auctionator's real, shipped disenchant-probability table,
--      not data invented here.
--   2. The account-wide local log (ForeverCraftDisenchantLog) built from the player's
--      own actual disenchant results (see Disenchant.lua). Values from this source are
--      only ever an empirical average of observed outcomes, with the sample size always
--      shown alongside the estimate, and never claim a probability breakdown we have not
--      observed.
-- If neither source has data for an item, the disenchant value is simply unknown; no
-- placeholder or guessed number is produced.

local MIN_EMPIRICAL_SAMPLE = 5

-- Auction house cut ----------------------------------------------------------------------------------------
-- The client offers no call that tells the cut. What is known about it, best first:
--   "configured"  a percentage the player entered (/fcscan cut 5)
--   "measured"    several of the player's own sale invoices that agree with each other
--   "estimated"   Auctionator's constant, else the long-standing 5 % (a guess, shown as such)
-- The deposit is a different thing and never part of this figure.
local CUT_SAMPLES_NEEDED, CUT_SAMPLES_KEPT, CUT_MIN_BID = 3, 20, 100

local function sampleRate(sample) return math.floor(sample.consignment * 100 / sample.bid + 0.5) end

-- One seller invoice. Only an invoice whose own figures add up is used; the same one counts once.
function addon.RecordAuctionInvoice(bid, deposit, consignment, money)
    if not ForeverCraftDB then return false end
    for _, value in ipairs({ bid, deposit, consignment, money }) do
        if type(value) ~= "number" or value < 0 then return false end
    end
    if bid < CUT_MIN_BID or consignment <= 0 or consignment >= bid or money ~= bid + deposit - consignment then
        return false
    end
    local samples = ForeverCraftDB.auctionCutSamples or {}
    ForeverCraftDB.auctionCutSamples = samples
    -- 0.1.225: a sample belongs to the market it was measured in (older samples have none and count everywhere)
    local market = addon.prices and addon.prices.marketKey and addon.prices.marketKey() or nil
    for _, sample in ipairs(samples) do
        if sample.bid == bid and sample.deposit == deposit and sample.consignment == consignment
            and (sample.market == nil or market == nil or sample.market == market) then return false end
    end
    samples[#samples + 1] = { bid = bid, deposit = deposit, consignment = consignment, market = market }
    while #samples > CUT_SAMPLES_KEPT do table.remove(samples, 1) end
    return true
end

-- the samples that count for one market (the current one without an argument)
local function marketSamples(market)
    local all = ForeverCraftDB and ForeverCraftDB.auctionCutSamples
    if type(all) ~= "table" then return {} end
    market = market or (addon.prices and addon.prices.marketKey and addon.prices.marketKey()) or nil
    local list = {}
    for _, sample in ipairs(all) do
        if sample.market == nil or market == nil or sample.market == market then list[#list + 1] = sample end
    end
    return list
end

-- Percent, number of samples; nil while there are too few or they disagree (e.g. a neutral auction house).
function addon.MeasuredAuctionCut(market)
    local samples = marketSamples(market)
    if #samples < CUT_SAMPLES_NEEDED then return nil, #samples end
    local rate = sampleRate(samples[1])
    for _, sample in ipairs(samples) do
        if sampleRate(sample) ~= rate or math.abs(sample.consignment - sample.bid * rate / 100) > 1 then
            return nil, #samples
        end
    end
    return rate, #samples
end

-- multiplier (share of the sale that is paid out), status, origin
function addon.AuctionCut()
    local percent = ForeverCraftDB and tonumber(ForeverCraftDB.auctionCutPercent)
    if percent and percent >= 0 and percent < 100 then return 1 - percent / 100, "configured", "player" end
    local measured = addon.MeasuredAuctionCut()
    if measured then return 1 - measured / 100, "measured", "invoices" end
    local constants = Auctionator and Auctionator.Constants
    local value = constants and constants.AfterAHCut
    if type(value) == "number" and value > 0 and value <= 1 then return value, "estimated", "Auctionator" end
    return 0.95, "estimated", "fallback"
end

function addon.GetAuctionCutMultiplier()
    return (addon.AuctionCut())
end

-- Can an item be sold to other players? ------------------------------------------------------------------------
-- "yes", "no", "loading" (the client was asked for the item data) or "unknown". Missing data is never "yes".
local TRADEABLE_BINDS = { [0] = "yes", [2] = "yes", [3] = "yes", [1] = "no", [4] = "no", [7] = "no", [8] = "no",
    [9] = "no" }
local pending, failed, waiting, factListeners, loader = {}, {}, 0, {}, nil

function addon.OnItemFacts(callback) factListeners[#factListeners + 1] = callback end

local function bindOf(item)
    local get = C_Item and C_Item.GetItemInfo
    if get then return (select(14, get(item))) end
end

local function onItemLoaded(_, _, itemID, success)
    if not pending[itemID] then return end
    pending[itemID], waiting = nil, waiting - 1
    if waiting == 0 then loader:UnregisterEvent("GET_ITEM_INFO_RECEIVED") end
    -- answered without the binding: do not ask again
    if success == false or bindOf(itemID) == nil then failed[itemID] = true return end
    for _, callback in ipairs(factListeners) do callback(itemID) end
end

function addon.Tradeability(item)
    local bind = bindOf(item)
    if bind ~= nil then return TRADEABLE_BINDS[bind] or "unknown" end
    local itemID = type(item) == "number" and item or tonumber(tostring(item):match("item:(%d+)"))
    if not itemID or failed[itemID] or not (C_Item and C_Item.RequestLoadItemDataByID) or not CreateFrame then
        return "unknown"
    end
    if not pending[itemID] then
        if not loader then
            loader = CreateFrame("Frame")
            loader:SetScript("OnEvent", onItemLoaded)
        end
        if waiting == 0 then loader:RegisterEvent("GET_ITEM_INFO_RECEIVED") end
        pending[itemID], waiting = true, waiting + 1
        C_Item.RequestLoadItemDataByID(itemID)
    end
    return "loading"
end

-- The cut of one sale in copper. The observed rounding of the client is down (floor): 5 % of 1009 is 50, of 22275
-- is 1113 (eight real invoices). The deposit is a different thing and never part of it.
function addon.AuctionFee(gross)
    if type(gross) ~= "number" or gross <= 0 then return nil end
    return math.floor(gross * (1 - addon.GetAuctionCutMultiplier()) + 1e-6)
end

function addon.NetAuctionValue(gross)
    if type(gross) ~= "number" or gross <= 0 then return nil end
    return math.floor(gross * addon.GetAuctionCutMultiplier() + 0.5)
end

-- lootItems is { [materialItemID] = quantity, ... } for everything looted from a
-- SINGLE disenchant. The sample count is incremented exactly once per call so that a
-- disenchant yielding several distinct materials does not inflate the sample size.
function addon.RecordDisenchantResult(sourceItemID, lootItems)
    if not sourceItemID or not lootItems or not next(lootItems) then return end
    ForeverCraftDisenchantLog = type(ForeverCraftDisenchantLog) == "table" and ForeverCraftDisenchantLog or {}
    local entry = ForeverCraftDisenchantLog[sourceItemID]
    if not entry then
        entry = { count = 0, materials = {} }
        ForeverCraftDisenchantLog[sourceItemID] = entry
    end
    entry.count = entry.count + 1
    -- how often each material appeared, counted from version 0.1.175 on: only these samples carry a frequency
    entry.hitSamples = (entry.hitSamples or 0) + 1
    entry.hits = entry.hits or {}
    for lootItemID, quantity in pairs(lootItems) do
        if type(lootItemID) == "number" and type(quantity) == "number" and quantity > 0 then
            entry.hits[lootItemID] = (entry.hits[lootItemID] or 0) + 1
        end
    end
    -- the lowest enchanting skill this item was really disenchanted with
    local skill = addon.EnchantingSkill()
    if skill and (not entry.minSkill or skill < entry.minSkill) then entry.minSkill = skill end
    for lootItemID, quantity in pairs(lootItems) do
        if type(lootItemID) == "number" and type(quantity) == "number" and quantity > 0 then
            entry.materials[lootItemID] = (entry.materials[lootItemID] or 0) + quantity
        end
    end
end

-- priceFn(itemID, quantity) -> copper or nil, matching addon.GetMarketEstimate's signature.
function addon.GetEmpiricalDisenchantValue(sourceItemID, priceFn)
    local log = ForeverCraftDisenchantLog
    local entry = log and log[sourceItemID]
    if not entry or entry.count <= 0 then return nil end
    local total, breakdown, complete = 0, {}, true
    local ids = {}
    for itemID in pairs(entry.materials) do ids[#ids + 1] = itemID end
    table.sort(ids)
    for _, itemID in ipairs(ids) do
        local totalQuantity = entry.materials[itemID]
        local avgQuantity = totalQuantity / entry.count
        local unitPrice = priceFn and priceFn(itemID, 1)
        if unitPrice then
            total = total + avgQuantity * unitPrice
        else
            complete = false
        end
        breakdown[#breakdown + 1] = { itemID = itemID, avgQuantity = avgQuantity, unitPrice = unitPrice }
    end
    return {
        gross = complete and math.floor(total + 0.5) or nil,
        sampleSize = entry.count,
        confident = entry.count >= MIN_EMPIRICAL_SAMPLE,
        breakdown = breakdown,
        source = "empirical",
    }
end

function addon.GetDisenchantMinimumSample()
    return MIN_EMPIRICAL_SAMPLE
end

-- What disenchanting an item can bring. -> { source = "auctionator"|"own", sample, list = { { itemID, chance (percent
-- or nil), min, max, expected (pieces per disenchant) } } } or nil. Auctionator's table lists fixed amounts with a
-- probability each; it ships with Auctionator and is not confirmed for WoW Forever. The own log knows averages and,
-- for newer entries, how often a material appeared - never a range.
function addon.GetDisenchantMaterials(itemLink)
    if not itemLink then return nil end
    local itemID = C_Item.GetItemInfoInstant(itemLink)
    local constants = Auctionator and Auctionator.Constants
    local probabilities = constants and constants.DisenchantingProbability
    local levelOf = C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo
    if probabilities and levelOf then
        local info = { C_Item.GetItemInfo(itemLink) }
        local level = levelOf(itemLink)
        local rows = info[12] and probabilities[info[12]] and probabilities[info[12]][info[3]]
        for _, row in pairs(level and rows or {}) do
            if level >= row[1] and level <= row[2] then
                local list, byID = {}, {}
                for x = 3, #row, 3 do
                    local chance, amount, material = row[x], row[x + 1], row[x + 2]
                    if type(chance) == "number" and chance > 0 and type(amount) == "number" and material then
                        local entry = byID[material]
                        if not entry then
                            entry = { itemID = material, chance = 0, min = amount, max = amount, expected = 0 }
                            byID[material], list[#list + 1] = entry, entry
                        end
                        entry.chance, entry.expected = entry.chance + chance, entry.expected + chance * amount / 100
                        entry.min, entry.max = math.min(entry.min, amount), math.max(entry.max, amount)
                    end
                end
                if #list == 0 then return nil end
                table.sort(list, function(a, b)
                    if a.chance ~= b.chance then return a.chance > b.chance end
                    return a.itemID < b.itemID
                end)
                return { source = "auctionator", list = list }
            end
        end
    end
    local entry = itemID and ForeverCraftDisenchantLog and ForeverCraftDisenchantLog[itemID]
    if not entry or (entry.count or 0) <= 0 then return nil end
    local list = {}
    for material, total in pairs(entry.materials) do
        local samples = entry.hitSamples or 0
        list[#list + 1] = { itemID = material, expected = total / entry.count,
            chance = samples >= MIN_EMPIRICAL_SAMPLE and (entry.hits[material] or 0) * 100 / samples or nil }
    end
    table.sort(list, function(a, b) return a.itemID < b.itemID end)
    return { source = "own", sample = entry.count, list = list }
end

-- Builds the sell-option comparison. Each of vendor/auction/disenchant is either nil
-- (value unknown/not applicable) or { net = copper, confident = bool }. "confident"
-- defaults to true (vendor and Auctionator-sourced AH/DE values are always treated as
-- confident; an empirical disenchant estimate with too small a sample is not).
-- Returns nil if fewer than one option has a known, confident value, otherwise
-- { bestKey, bestNet, upside } where upside is nil when there is nothing to compare
-- the best option against.
function addon.BuildRecommendation(options)
    local known = {}
    for _, key in ipairs({ "vendor", "auction", "disenchant" }) do
        local option = options[key]
        if option and type(option.net) == "number" and option.net > 0 and option.confident ~= false then
            known[#known + 1] = { key = key, net = option.net }
        end
    end
    if #known == 0 then return nil end
    table.sort(known, function(a, b) return a.net > b.net end)
    local best = known[1]
    local second = known[2]
    if not second then
        return { bestKey = best.key, bestNet = best.net, upside = nil }
    end
    if best.net - second.net <= 0 then
        return { bestKey = best.key, bestNet = best.net, upside = 0, tie = true }
    end
    return { bestKey = best.key, bestNet = best.net, upside = best.net - second.net }
end

function addon.GetVendorValue(itemLink, stackCount)
    stackCount = stackCount or 1
    local itemInfo = itemLink and { C_Item.GetItemInfo(itemLink) }
    local sellPrice = itemInfo and itemInfo[11]
    if type(sellPrice) == "number" and sellPrice > 0 then return sellPrice * stackCount end
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api and api.GetVendorPriceByItemLink then
        local ok, price = pcall(api.GetVendorPriceByItemLink, "ForeverCraft", itemLink)
        if ok and type(price) == "number" and price > 0 then return price * stackCount end
    end
end

-- itemInfo is the { C_Item.GetItemInfo(itemLink) } array; classID/quality are read
-- from indices 12/3 as documented for C_Item.GetItemInfo.
function addon.GetDisenchantValue(itemLink, itemInfo)
    local enchant = Auctionator and Auctionator.Enchant
    if enchant and enchant.DisenchantStatus and enchant.GetDisenchantAuctionPrice then
        local status = enchant.DisenchantStatus(itemInfo)
        if status and status.isDisenchantable then
            local gross = enchant.GetDisenchantAuctionPrice(itemLink, itemInfo)
            local breakdown = enchant.GetDisenchantBreakdown and enchant.GetDisenchantBreakdown(itemLink, itemInfo)
            return {
                canDisenchant = true,
                gross = type(gross) == "number" and gross > 0 and gross or nil,
                confident = true,
                source = "auctionator",
                breakdownLines = breakdown,
            }
        end
        return { canDisenchant = false }
    end

    local itemID = itemLink and select(1, C_Item.GetItemInfoInstant(itemLink))
    local empirical = itemID and addon.GetEmpiricalDisenchantValue(itemID, addon.GetMarketEstimate)
    if empirical then
        empirical.canDisenchant = true
        return empirical
    end
    return nil
end

-- Days since this item was last seen on the auction house (Auctionator's own age
-- tracking), or nil if unknown/not installed. Never guessed.
function addon.GetAuctionAge(itemID)
    local own = addon.prices and addon.prices.lookup(itemID)
    if own and own.source == "ForeverCraft" and own.age then return own.age / 86400 end
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not api or not api.GetAuctionAgeByItemID or not itemID then return nil end
    local ok, age = pcall(api.GetAuctionAgeByItemID, "ForeverCraft", itemID)
    if ok and type(age) == "number" then return age end
end

-- Price freshness -------------------------------------------------------------------------
-- Auctionator reports the age of a price in days only. The time of day is known for the
-- prices that were written while ForeverCraft was running.
addon.PRICE_FRESH_SECONDS = addon.prices and addon.prices.FRESH.current or 1800
local PRICE_MEMORY = 86400
local priceListeners = {}

function addon.OnPriceSeen(callback) priceListeners[#priceListeners + 1] = callback end

function addon.RecordPriceSeen(key)
    local id = tonumber(key) or type(key) == "string" and tonumber(key:match("^g:(%d+)"))
    if not id or not ForeverCraftDB then return end
    ForeverCraftDB.priceSeen = ForeverCraftDB.priceSeen or {}
    ForeverCraftDB.priceSeen[id] = time()
    for _, callback in ipairs(priceListeners) do callback(id) end
end

-- "current" (at most 30 minutes), "stale" (older) or "unknown" (no time known), of the price a lookup would use.
-- prices.status() tells the finer steps.
function addon.PriceState(itemID)
    local info = addon.prices and addon.prices.lookup(itemID)
    if info then
        if not info.age then return "unknown" end
        return info.age <= addon.PRICE_FRESH_SECONDS and "current" or "stale", info.age
    end
    local seen = ForeverCraftDB and ForeverCraftDB.priceSeen and ForeverCraftDB.priceSeen[itemID]
    if seen then
        local seconds = time() - seen
        return seconds <= addon.PRICE_FRESH_SECONDS and "current" or "stale", seconds
    end
    local days = addon.GetAuctionAge and addon.GetAuctionAge(itemID)
    if days and days >= 1 then return "stale", days * 86400 end
    return "unknown"
end

local function watchPrices()
    local database = Auctionator and Auctionator.Database
    if not (database and database.SetPrice and hooksecurefunc) then return false end
    hooksecurefunc(database, "SetPrice", function(_, key) addon.RecordPriceSeen(key) end)
    return true
end

if CreateFrame then
    local events = CreateFrame("Frame")
    events:RegisterEvent("PLAYER_LOGIN")
    events:SetScript("OnEvent", function()
        local seen = ForeverCraftDB and ForeverCraftDB.priceSeen
        for id, at in pairs(seen or {}) do
            if time() - at > PRICE_MEMORY then seen[id] = nil end
        end
        if not watchPrices() and C_Timer then C_Timer.After(5, watchPrices) end
    end)
end

-- Disenchanting by the logged-in character ------------------------------------------------

function addon.EnchantingSkill()
    if not GetProfessions then return end
    for _, slot in pairs({ GetProfessions() }) do
        local _, _, skill, _, _, _, id = GetProfessionInfo(slot)
        if id == 333 then return skill end
    end
end

local function asPattern(format_)
    local pattern = format_:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0")
    pattern = pattern:gsub("%%%d?%$?s", ".-"):gsub("%%%d?%$?d", "(%%d+)")
    return pattern
end

-- Whether the character's skill is enough: "met", "low", "no" (not disenchantable) or
-- "unknown". Only the client's own item tooltip or an own successful disenchant counts.
function addon.DisenchantSkillState(itemID, bag, slot)
    local skill = addon.EnchantingSkill()
    if not skill then return "unknown" end
    -- the tooltip of the very copy in the bag, else the one of the item
    local ok, data = false, nil
    if bag and C_TooltipInfo and C_TooltipInfo.GetBagItem then ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
    elseif C_TooltipInfo and C_TooltipInfo.GetItemByID then ok, data = pcall(C_TooltipInfo.GetItemByID, itemID) end
    for _, line in ipairs(ok and data and data.lines or {}) do
        local value = line.leftText
        if type(value) == "string" and not (issecretvalue and issecretvalue(value)) then
            if ITEM_DISENCHANT_NOT_DISENCHANTABLE and value == ITEM_DISENCHANT_NOT_DISENCHANTABLE then return "no" end
            if ITEM_DISENCHANT_ANY_SKILL and value == ITEM_DISENCHANT_ANY_SKILL then return "met" end
            local needed = ITEM_DISENCHANT_MIN_SKILL and tonumber(value:match(asPattern(ITEM_DISENCHANT_MIN_SKILL)))
            if needed then return skill >= needed and "met" or "low", needed end
        end
    end
    local entry = ForeverCraftDisenchantLog and ForeverCraftDisenchantLog[itemID]
    if entry and entry.minSkill and skill >= entry.minSkill then return "met", entry.minSkill end
    return "unknown"
end

-- Net auction value of the materials one item is expected to give, for this character.
-- -> copper, or nil and why: "noEnchanting", "notDisenchantable", "skillLow",
-- "skillUnknown", "priceUnknown".
function addon.CharacterDisenchantValue(itemID)
    if not addon.EnchantingSkill() then return nil, "noEnchanting" end
    local info = { C_Item.GetItemInfo(itemID) }
    local link = info[2]
    if not link then return nil, "priceUnknown" end
    local ok, value = pcall(addon.GetDisenchantValue, link, info)
    if not ok then return nil, "priceUnknown" end
    if not value or value.canDisenchant == false then return nil, "notDisenchantable" end
    local state = addon.DisenchantSkillState(itemID)
    if state == "no" then return nil, "notDisenchantable" end
    if state == "low" then return nil, "skillLow" end
    if state ~= "met" then return nil, "skillUnknown" end
    if not value.gross or value.confident == false then return nil, "priceUnknown" end
    return addon.NetAuctionValue(value.gross)
end

-- Sort/filter modes for the disenchant panel's bag list (Disenchant.lua), cycled through
-- by a single button. "default" is the panel's original bag order (unchanged).
addon.disenchantSortOrder = {
    "default", "disenchantValue", "upside", "disenchantRecommended",
    "vendorRecommended", "auctionRecommended", "noData",
}

-- rows is a list of { evaluation = <addon.EvaluateItem result or nil>, ... }; other
-- fields are preserved as-is. Returns a new, possibly filtered and/or reordered list;
-- never mutates the input. Unknown modes behave like "default" (no-op).
function addon.SortDisenchantRows(rows, mode)
    if mode == "disenchantValue" then
        local sorted = {}
        for i, row in ipairs(rows) do sorted[i] = row end
        table.sort(sorted, function(a, b)
            local av = a.evaluation and a.evaluation.disenchant and a.evaluation.disenchant.gross or -1
            local bv = b.evaluation and b.evaluation.disenchant and b.evaluation.disenchant.gross or -1
            return av > bv
        end)
        return sorted
    elseif mode == "upside" then
        local sorted = {}
        for i, row in ipairs(rows) do sorted[i] = row end
        table.sort(sorted, function(a, b)
            local au = a.evaluation and a.evaluation.recommendation and a.evaluation.recommendation.upside or -1
            local bu = b.evaluation and b.evaluation.recommendation and b.evaluation.recommendation.upside or -1
            return au > bu
        end)
        return sorted
    elseif mode == "disenchantRecommended" or mode == "vendorRecommended" or mode == "auctionRecommended" then
        local key = mode == "disenchantRecommended" and "disenchant"
            or mode == "vendorRecommended" and "vendor" or "auction"
        local filtered = {}
        for _, row in ipairs(rows) do
            local rec = row.evaluation and row.evaluation.recommendation
            if rec and rec.bestKey == key then filtered[#filtered + 1] = row end
        end
        return filtered
    elseif mode == "noData" then
        local filtered = {}
        for _, row in ipairs(rows) do
            if not (row.evaluation and row.evaluation.recommendation) then filtered[#filtered + 1] = row end
        end
        return filtered
    end
    return rows
end

-- Locale key per sort mode, for the disenchant panel's sort/filter button label.
addon.disenchantSortLabelKeys = {
    default = "settingsEconomySortDefault",
    disenchantValue = "settingsEconomySortDisenchantValue",
    upside = "settingsEconomySortUpside",
    disenchantRecommended = "settingsEconomySortDisenchantRecommended",
    vendorRecommended = "settingsEconomySortVendorRecommended",
    auctionRecommended = "settingsEconomySortAuctionRecommended",
    noData = "settingsEconomySortNoData",
}

function addon.KnowsEnchanting()
    local lookup = C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID
    local info = lookup and lookup(333)
    return info and info.maxSkillLevel and info.maxSkillLevel > 0 or false
end

-- Full evaluation for one item link, gathering vendor/auction/disenchant values and a
-- recommendation. Returns nil if the item cannot be identified at all.
function addon.EvaluateItem(itemLink, stackCount)
    if not itemLink then return nil end
    stackCount = stackCount or 1
    local itemInfo = { C_Item.GetItemInfo(itemLink) }
    if not itemInfo[1] then return nil end
    local itemID = C_Item.GetItemInfoInstant(itemLink)
    local state = addon.Tradeability(itemLink)
    -- nil: not known (yet); only a confirmed "yes" is priced
    local tradeable
    if state == "yes" then tradeable = true elseif state == "no" then tradeable = false end

    local vendorGross = addon.GetVendorValue(itemLink, stackCount)
    local auctionGross, auctionSource, auctionAge, auctionInfo
    if tradeable and itemID then
        auctionGross, auctionSource, auctionInfo = addon.GetMarketEstimate(itemID, stackCount)
        auctionAge = addon.GetAuctionAge(itemID)
    end
    local auctionNet = addon.NetAuctionValue(auctionGross)

    local disenchant = addon.GetDisenchantValue(itemLink, itemInfo)
    local disenchantNet, disenchantConfident
    if disenchant and disenchant.gross then
        disenchantNet = addon.NetAuctionValue(disenchant.gross)
        disenchantConfident = disenchant.confident ~= false
    end

    local recommendation = addon.BuildRecommendation({
        vendor = vendorGross and { net = vendorGross, confident = true },
        auction = auctionNet and { net = auctionNet, confident = true },
        disenchant = disenchantNet and { net = disenchantNet, confident = disenchantConfident },
    })

    return {
        itemLink = itemLink,
        tradeable = tradeable,
        vendorGross = vendorGross,
        auctionGross = auctionGross,
        auctionNet = auctionNet,
        auctionSource = auctionSource,
        auctionInfo = auctionInfo,
        auctionAge = auctionAge,
        disenchant = disenchant,
        disenchantNet = disenchantNet,
        knowsEnchanting = addon.KnowsEnchanting(),
        recommendation = recommendation,
    }
end
