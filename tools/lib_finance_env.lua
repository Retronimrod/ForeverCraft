-- Test environment of the finance window (0.1.229): the real addon files (UIKit, Bank host, FinanceView and the pages) on
-- the geometry mock (lib_uimock.lua) with invented but plausible data. MOCK ONLY: no client, no real fonts. Text widths
-- are estimates. Usage:
--   local H = assert(loadfile("tools/lib_finance_env.lua"))({ screen = {1920, 1080} })
--   local page = H.build(1186, 694)        -- the finance page in a host frame of that size (UI units)
--   H.go(page, "overview")                 -- section, then page.render() has run
-- H.fixture{ characters = n, transactions = n, auctions = n, items = n, gold = copper } fills the data.
local options = ...
options = options or {}
local mock = assert(loadfile("tools/lib_uimock.lua"))()
mock.install({ screen = options.screen or { 1920, 1080 } })

local H = { mock = mock }
local clock, queue = 1700000000, {}
-- like the client: time() is the mocked clock, time(table) converts a date (the mock must not ignore the table)
time = function(spec) if spec then return os.time(spec) end return math.floor(clock) end
GetTime = function() return clock end
date = os.date
C_Timer = { After = function(delay, fn) queue[#queue + 1] = { at = clock + delay, fn = fn } end,
    NewTicker = function() return { Cancel = function() end } end }
function H.advance(seconds)
    local target = clock + seconds
    local due = {}
    for _, entry in ipairs(queue) do if entry.at <= target then due[#due + 1] = entry end end
    queue = {}
    for _, entry in ipairs(due) do entry.fn() end
    clock = target
end
function H.flush() H.advance(1) end
function H.now() return time() end

hooksecurefunc = function() end
GetBuildInfo = function() return "1.60.1", "71427", "", 16001 end
GetLocale = function() return "enUS" end
UnitName = function() return "Me" end
UnitFactionGroup = function() return "Horde" end
UnitExists = function() return true end
GetRealmName = function() return "Forever" end
GetNormalizedRealmName = function() return "Forever" end
GetMoneyString = function(value) return value .. "c" end
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
InCombatLockdown = function() return false end
UISpecialFrames = {}
SlashCmdList = {}
StaticPopupDialogs = {}
StaticPopup_Show = function() end
SLASH_FCFINANCE1 = nil
RAID_CLASS_COLORS = { WARRIOR = { r = 0.78, g = 0.61, b = 0.43 }, MAGE = { r = 0.25, g = 0.78, b = 0.92 },
    PRIEST = { r = 1, g = 1, b = 1 }, HUNTER = { r = 0.67, g = 0.83, b = 0.45 } }
Enum = { AuctionStatus = { Active = 0, Sold = 1 }, AuctionHouseTimeLeftBand = { Short = 0, Medium = 1, Long = 2, VeryLong = 3 } }
AUCTION_SOLD_MAIL_SUBJECT, AUCTION_EXPIRED_MAIL_SUBJECT = "Auction successful: %s", "Auction expired: %s"
ITEM_QUALITY0_DESC, ITEM_QUALITY1_DESC, ITEM_QUALITY2_DESC = "Poor", "Common", "Uncommon"
ITEM_QUALITY3_DESC, ITEM_QUALITY4_DESC, ITEM_QUALITY5_DESC = "Rare", "Epic", "Legendary"
local money = 0
GetMoney = function() return money end
function H.setMoney(value) money = value end

local addon = { strings = { enUS = {} } }
H.addon = addon
assert(loadfile("tools/lib_foundation.lua"))(addon)
local function load(name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end
H.load = load
for _, name in ipairs({ "Locale", "Perf", "ClientLocales", "CraftLocales", "GearLocales", "CollectionLocales", "GuideLocales",
    "PlanLocales", "ForeverDataLocales", "Prices", "SettingsLocales", "LayoutLocales", "AssetLocales", "AuctionBookLocales",
    "FinanceLocales", "DesignLocales", "Materials" }) do load(name) end

-- items: id -> name, vendor value, class
local ITEMS = {}
for index = 1, 80 do
    ITEMS[1000 + index] = { name = (index % 7 == 0) and ("An extremely long item name of the kind that some crafted goods have " .. index) or ("Item " .. index),
        value = 100 + index * 37, class = index % 5 }
end
ITEMS[7079] = { name = "Globe of Water", value = 400, class = 7 }
ITEMS[4625] = { name = "Firebloom", value = 2600, class = 7 }
H.items = ITEMS
local function link(id) return ("|cffffffff|Hitem:%d::::::::|h[%s]|h|r"):format(id, ITEMS[id] and ITEMS[id].name or ("Item " .. id)) end
H.link = link
C_Item = {
    GetItemInfo = function(id) if ITEMS[id] then return ITEMS[id].name, link(id) end end,
    GetItemNameByID = function(id) return ITEMS[id] and ITEMS[id].name end,
    GetItemIconByID = function() return "Interface\\Icons\\INV_Misc_QuestionMark" end,
    GetItemInfoInstant = function(id) return id, "", "", "", 0, ITEMS[type(id) == "number" and id or 0] and ITEMS[id].class or 7, 5 end,
    RequestLoadItemDataByID = function() end,
    GetItemClassInfo = function(id) return "Class " .. tostring(id) end,
}

local character = "Me-Forever"
local characters = {}
addon.inventory = { currentKey = function() return character end, onChange = function() end,
    characterKeys = function()
        local keys = {}
        for key in pairs(characters) do keys[#keys + 1] = key end
        table.sort(keys)
        return keys
    end,
    db = function() return { characters = characters } end }
H.characters = characters
function H.setCurrent(key) character = key end

load("Economy")
load("Finance")
load("Assets")
load("PriceBook")
load("Costing")
load("CostCapture")
load("AuctionScan")
load("AuctionBook")
-- the valuation: every known item is worth its vendor value (the real economy needs the client's price addons)
addon.EvaluateItem = function(itemLink)
    local id = tonumber(tostring(itemLink):match("item:(%d+)"))
    local item = id and ITEMS[id]
    if not item or item.unpriced then return nil end
    return { vendorGross = item.value, auctionGross = item.value * 2, auctionNet = item.value * 1.8,
        recommendation = { bestNet = item.value * 1.5 } }
end
addon.modules.init()
local assets, finance, prices = addon.assets, addon.finance, addon.prices
H.assets, H.finance, H.prices = assets, finance, prices

C_AuctionHouse = { GetNumOwnedAuctions = function() return 0 end, GetOwnedAuctionInfo = function() end,
    GetItemKeyInfo = function() return { isCommodity = true } end, IsThrottledMessageSystemReady = function() return true end }

-- the interface
load("ReportWindow")
load("UIKit")
load("Bank")
for _, name in ipairs({ "FinanceKit", "FinanceTable", "FinanceChart", "FinanceBlocks", "FinanceModel", "FinanceExport",
    "FinanceAssets", "FinanceOverview", "FinanceWealth", "FinanceFlow", "FinanceAuctionDetail", "FinanceAuctions",
    "FinanceView" }) do load(name) end
H.model = addon.financeModel
H.ledger = addon.ledger

-- data -----------------------------------------------------------------------------------------------------------------------
local CLASSES = { "WARRIOR", "MAGE", "PRIEST", "HUNTER" }
local CATEGORIES_IN = { "quest", "loot", "vendor", "auction", "trade", "mail", "refund" }
local CATEGORIES_OUT = { "vendor", "repair", "flight", "auctionFee", "classTrainer", "mail" }

-- spec: characters, transactions (per character), auctions (current character), items (per bag and bank), gold, days,
-- unpriced (number of items without price), bank (true: bank read)
function H.fixture(spec)
    spec = spec or {}
    ForeverCraftDB = ForeverCraftDB or {}
    ForeverCraftFinance = nil
    ForeverCraftPrices = nil
    prices.invalidate()
    for key in pairs(characters) do characters[key] = nil end
    local count = spec.characters or 2
    local names = { "Me", "Twink", "A-very-long-character-name", "Bank", "Alt5" }
    for index = 1, count do
        local key = (index == 1 and "Me" or (names[index] or ("Char" .. index))) .. "-Forever"
        local items, bankItems = {}, {}
        for i = 1, spec.items or 0 do
            items[#items + 1] = { id = 1000 + (i - 1) % 80 + 1, link = link(1000 + (i - 1) % 80 + 1), count = 1 + i % 20, quality = i % 5 }
        end
        for i = 1, (spec.items or 0) do
            bankItems[#bankItems + 1] = { id = 1000 + (i * 3) % 80 + 1, link = link(1000 + (i * 3) % 80 + 1), count = 1 + i % 7, quality = i % 4 }
        end
        for i = 1, spec.unpriced or 0 do
            ITEMS[5000 + i] = { name = "Unpriced " .. i, unpriced = true, class = 9 }
            items[#items + 1] = { id = 5000 + i, link = link(5000 + i), count = 1, quality = 1 }
        end
        characters[key] = { name = (names[index] or ("Char" .. index)), level = 20 + index * 7, class = CLASSES[(index - 1) % 4 + 1],
            realm = "Forever", money = spec.gold or 5000000, bags = items,
            bank = (spec.bank ~= false) and { tabs = { { items = bankItems } } } or nil }
        local entry = finance.character(key)
        entry.lastMoney = spec.gold or 5000000
        entry.base = 0
        for i = 1, spec.transactions or 0 do
            local income = i % 3 ~= 0
            local amount = (income and 1 or -1) * (((i * 7919) % 90000) + 100 + (index * 13))
            local category = income and CATEGORIES_IN[i % #CATEGORIES_IN + 1] or CATEGORIES_OUT[i % #CATEGORIES_OUT + 1]
            finance.record(entry, amount, category, "Booking " .. i .. " with a description", time() - (i * 22200) % ((spec.days or 30) * 86400))
        end
        table.sort(entry.transactions, function(a, b) return a.t < b.t end)
        for s = 1, 12 do
            entry.snapshots[#entry.snapshots + 1] = { t = time() - (12 - s) * 86400 * 2, money = (spec.gold or 5000000) - s * 20000,
                bags = 120000 + s * 3000, bank = 90000, unvalued = 0, method = "best" }
        end
    end
    character = "Me-Forever"
    money = spec.gold or 5000000
    H.model.invalidate()
    if spec.auctions then H.auctions(spec.auctions) end
end

local owned = {}
C_AuctionHouse.GetNumOwnedAuctions = function() return #owned end
C_AuctionHouse.GetOwnedAuctionInfo = function(index) return owned[index] end
C_AuctionHouse.GetItemKeyInfo = function(key) return { isCommodity = true } end
local function fire(event, ...)
    for frame in pairs(mock.all()) do
        if frame.events and frame.events[event] and frame.scripts.OnEvent then frame.scripts.OnEvent(frame, event, ...) end
    end
end
H.fire = fire
-- list of { id, itemID, quantity, buyout, extra = {...} }: the owned auctions the client reports; the auction house is open
function H.owned(list)
    owned = {}
    ForeverCraftDB = ForeverCraftDB or {}
    if ForeverCraftDB.auctionCutPercent == nil then ForeverCraftDB.auctionCutPercent = 5 end
    assets.setOpen(false, false)
    for index, entry in ipairs(list) do
        local a = { auctionID = entry[1], itemKey = { itemID = entry[2] }, quantity = entry[3], buyoutAmount = entry[4], status = 0,
            timeLeftSeconds = 40000 }
        for k, v in pairs(entry.extra or {}) do a[k] = v end
        owned[index] = a
    end
    assets.setOpen(true)
    fire("AUCTION_HOUSE_SHOW")
    fire("OWNED_AUCTIONS_UPDATED")
    H.model.invalidate()
end
function H.auctions(count)
    local list = {}
    for i = 1, count do
        list[i] = { i, 1000 + (i % 80) + 1, 1 + i % 5, 500 + (i * 53) % 9000, extra = { timeLeftSeconds = 600 + (i * 977) % 170000 } }
    end
    H.owned(list)
end

-- the page -------------------------------------------------------------------------------------------------------------------
function H.build(width, height)
    local host = mock.frame(nil, width, height)
    host:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 8, -60)
    local page = mock.frame(host, width, height)
    local builder
    for _, entry in ipairs(addon.ledger.pages or {}) do if entry.key == "finance" then builder = entry.build end end
    assert(builder, "the finance page is not registered")
    builder(page)
    H.page = page
    return page
end

function H.go(page, section, options)
    page.env.open(section, options)
    page.render()
    H.flush()
end

return H
