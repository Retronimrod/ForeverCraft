-- Shared mock environment of the 0.1.227 tests (price levels, cost lots, purchase and crafting capture).
-- Mock only: the client calls are invented around the figures of the Forever client (1.60.1, build 71427).
-- Usage: local env = assert(loadfile("tools/lib_cost_env.lua"))()
local env = {}

env.fails, env.checks = 0, 0
function env.check(label, got, want)
    env.checks = env.checks + 1
    if got ~= want then
        env.fails = env.fails + 1
        print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    elseif not env.quiet then
        print("ok   " .. label)
    end
end

function env.done()
    if env.fails > 0 then print(env.fails .. " FAILED of " .. env.checks) os.exit(1) end
    print("ALL OK (" .. env.checks .. " checks)")
end

-- clock and timers
local clock, queue = 1000000, {}
env.clock = function() return clock end
time = function() return math.floor(clock) end
GetTime = function() return clock end
date = os.date
C_Timer = {
    After = function(delay, fn) queue[#queue + 1] = { at = clock + delay, fn = fn } end,
    NewTicker = function(seconds, fn) return { Cancel = function() end, seconds = seconds, fn = fn } end,
}
-- one client frame: only the timers that are due NOW run; what they queue (C_Timer.After(0)) waits for the next frame
function env.frame(seconds)
    local target = clock + seconds
    local due = {}
    for index = #queue, 1, -1 do
        if queue[index].at <= target then table.insert(due, 1, table.remove(queue, index)) end
    end
    table.sort(due, function(a, b) return a.at < b.at end)
    clock = target
    for _, entry in ipairs(due) do entry.fn() end
end
function env.advance(seconds)
    local target = clock + seconds
    local guard = 0
    while guard < 10000 do
        guard = guard + 1
        local nextIndex
        for index, entry in ipairs(queue) do
            if entry.at <= target and (not nextIndex or entry.at < queue[nextIndex].at) then nextIndex = index end
        end
        if not nextIndex then break end
        local entry = table.remove(queue, nextIndex)
        clock = math.max(clock, entry.at)
        entry.fn()
    end
    clock = target
end

-- frames
env.frames = {}
local function newFrame()
    local frame = { scripts = {}, events = {} }
    setmetatable(frame, { __index = function(_, key)
        if key == "RegisterEvent" or key == "RegisterUnitEvent" then
            return function(self, event) self.events[event] = true end
        end
        if key == "UnregisterEvent" then return function(self, event) self.events[event] = nil end end
        if key == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
        if key == "SetText" then return function(self, value) self.text = value end end
        if key:match("^Create") then return function() return newFrame() end end
        if key:match("^[A-Z]") then return function() end end
    end })
    env.frames[#env.frames + 1] = frame
    return frame
end
CreateFrame = newFrame
function env.fire(event, ...)
    for _, frame in ipairs(env.frames) do
        if frame.events[event] and frame.scripts.OnEvent then frame.scripts.OnEvent(frame, event, ...) end
    end
end

SlashCmdList = {}
UnitFactionGroup = function() return "Horde" end
UnitExists = function() return true end
UnitName = function() return "Me" end
GetRealmName = function() return "Forever" end
GetNormalizedRealmName = function() return "Forever" end
GetMoneyString = function(value) return value .. "c" end
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
UIParent = newFrame()
UIParent.GetWidth, UIParent.GetHeight = function() return 1920 end, function() return 1080 end
GetLocale = function() return "enUS" end
GetBuildInfo = function() return "1.60.1", "71427", "", 16001 end
NUM_BAG_SLOTS = 4
wipe = function(t) for key in pairs(t) do t[key] = nil end return t end

-- hooks: every hooksecurefunc call is kept so a test can run the "post-hook" of a function
env.hooks = {}
hooksecurefunc = function(a, b, c)
    local target, name, fn = a, b, c
    if type(a) == "string" then target, name, fn = _G, a, b end
    env.hooks[#env.hooks + 1] = { target = target, name = name, fn = fn }
end
function env.callHook(target, name, ...)
    for _, hook in ipairs(env.hooks) do
        if hook.target == target and hook.name == name then hook.fn(...) end
    end
end

-- money and items
env.money = 1000000
GetMoney = function() return env.money end
env.bags = {}       -- itemID -> count in the bags
env.bank = {}       -- itemID -> count in the bank (snapshot)
C_Item = {
    GetItemCount = function(itemID) return env.bags[itemID] or 0 end,
    GetItemInfo = function(itemID) return "Item" .. itemID, nil, 1, 1, 1, "x", "y", env.stack and env.stack[itemID] or 200 end,
    GetItemInfoInstant = function(id) return id, "", "", "", 0, 7, 5 end,
    RequestLoadItemDataByID = function() end,
}
env.stack = {}

-- the addon table, foundation and the files named by the test
env.addon = {}
assert(loadfile("tools/lib_foundation.lua"))(env.addon)
function env.load(name)
    assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", env.addon)
end

env.character = "Me-Forever"
env.characters = { ["Me-Forever"] = { name = "Me", bags = {}, professions = {} },
    ["Twink-Forever"] = { name = "Twink", bags = {}, professions = {} } }
env.addon.inventory = {
    currentKey = function() return env.character end,
    onChange = function() end,
    db = function() return { characters = env.characters } end,
    counts = function(itemID)
        local result = {}
        if env.bank[itemID] then result["Me-Forever"] = { bags = env.bags[itemID] or 0, bank = env.bank[itemID] } end
        return result
    end,
}

Enum = { AuctionStatus = { Active = 0, Sold = 1 }, AuctionHouseTimeLeftBand = { Short = 0, Medium = 1, Long = 2, VeryLong = 3 },
    ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 } }

-- the price levels the mocked client holds for searches: itemID -> { rows = {...}, full = bool }
env.search = {}
env.itemSearch = {}
env.owned = {}
env.commodity = {}
C_AuctionHouse = {
    GetNumCommoditySearchResults = function(itemID) local r = env.search[itemID] return r and #r.rows or 0 end,
    GetCommoditySearchResultInfo = function(itemID, index) return env.search[itemID].rows[index] end,
    HasFullCommoditySearchResults = function(itemID) local r = env.search[itemID] return r and r.full ~= false end,
    MakeItemKey = function(itemID, level) return { itemID = itemID, itemLevel = level or 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
    GetItemKeyInfo = function(key)
        if env.commodity[key.itemID] == nil then return nil end
        return { isCommodity = env.commodity[key.itemID] }
    end,
    GetNumItemSearchResults = function(key) local r = env.itemSearch[key.itemID] return r and #r.rows or 0 end,
    GetItemSearchResultInfo = function(key, index) return env.itemSearch[key.itemID].rows[index] end,
    HasFullItemSearchResults = function(key) local r = env.itemSearch[key.itemID] return r and r.full ~= false end,
    GetNumOwnedAuctions = function() return #env.owned end,
    GetOwnedAuctionInfo = function(index) return env.owned[index] end,
    IsThrottledMessageSystemReady = function() return true end,
    QueryOwnedAuctions = function() end,
    StartCommoditiesPurchase = function() end,
    ConfirmCommoditiesPurchase = function() end,
    CancelCommoditiesPurchase = function() end,
    PlaceBid = function() end,
    PostCommodity = function() end,
    PostItem = function() end,
    CancelAuction = function() end,
}

function env.auction(id, itemID, quantity, buyout, extra)
    local info = { auctionID = id, itemKey = { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 },
        quantity = quantity, buyoutAmount = buyout, bidAmount = 0, status = Enum.AuctionStatus.Active,
        timeLeftSeconds = 40000 }
    for field, value in pairs(extra or {}) do info[field] = value end
    return info
end

-- commodity rows: { unit, quantity, own = number }
function env.setCommodity(itemID, rows, full)
    local list = {}
    for _, row in ipairs(rows) do
        list[#list + 1] = { itemID = itemID, unitPrice = row[1], quantity = row[2], numOwnerItems = row[3] or 0,
            containsOwnerItem = (row[3] or 0) > 0, totalNumberOfOwners = row[4] or 1, auctionID = #list + 1 }
    end
    env.search[itemID] = { rows = list, full = full }
    env.commodity[itemID] = true
end

function env.reset()
    ForeverCraftDB = { auctionCutPercent = 5 }
    ForeverCraftFinance, ForeverCraftPrices, ForeverCraftShopping = nil, nil, nil
    env.search, env.itemSearch, env.owned, env.commodity = {}, {}, {}, {}
    env.bags, env.bank = {}, {}
    env.money = 1000000
    env.character = "Me-Forever"
    env.addon.prices.invalidate()
    if env.addon.assets then env.addon.assets.setOpen(false, false) end
    if env.addon.costCapture then
        env.addon.costCapture.state.commodity, env.addon.costCapture.state.items = nil, {}
        env.addon.costCapture.state.merchant, env.addon.costCapture.state.lastDone = nil, nil
        env.addon.costCapture.stats = {}
    end
end

return env
