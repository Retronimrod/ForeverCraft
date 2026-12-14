-- What the player reads as origin of a price: item tooltip, shopping tooltip, guide footer.
-- Usage: lua tools/test_price_labels.lua
local fails = 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

local lines = {}
local function permissive()
    return setmetatable({}, { __index = function(_, key)
        if key:match("^Create") then return permissive end
        if key:match("^[A-Z]") then return function() end end
    end })
end
CreateFrame = permissive
GameTooltip = setmetatable({ AddLine = function(_, value) lines[#lines + 1] = value end,
    AddDoubleLine = function(_, left, right) lines[#lines + 1] = left .. " " .. tostring(right) end },
    { __index = function() return function() end end })
GetLocale = function() return "deDE" end
GetMoneyString = function(value) return value .. "c" end
time, date = os.time, os.date
UnitFactionGroup = function() return "Alliance" end
C_Item = { GetItemIconByID = function() end, GetItemInfo = function() end, GetItemCount = function() return 0 end }
C_Spell, C_Timer = {}, { After = function() end }
local itemTooltip
TooltipDataProcessor = { AddTooltipPostCall = function(_, callback) itemTooltip = callback end }
Enum = { TooltipDataType = { Item = 0 }, BagIndex = {}, CraftingReagentType = { Basic = 1 } }
ForeverCraftDB = {}

IsShiftKeyDown, IsControlKeyDown, IsAltKeyDown = function() return false end, function() return false end, function() return false end
local addon = {}
assert(loadfile("tools/lib_foundation.lua"))(addon)
local function load(name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end
for _, name in ipairs({ "Locale", "ClientLocales", "CraftLocales", "GearLocales", "CollectionLocales", "GuideLocales",
    "PlanLocales", "ForeverDataLocales", "Prices", "Materials", "PlanTabs", "GuideModel", "EconomyTooltip" }) do
    load(name)
end
addon.planner = { AUCTION_LIMIT = 20, AUCTION_MAX_DAYS = 7 }
addon.inventory = nil

-- the real provider selection of Materials.lua against invented providers
local function providers(which)
    if addon.prices then addon.prices.invalidate() end
    Auctionator, AucAdvanced = nil, nil
    if which == "Auctionator" then
        Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 500 end } } }
    elseif which == "Auctioneer" then
        AucAdvanced = { API = { GetMarketValue = function() return 600 end } }
    end
end
addon.EvaluateItem = function()
    local gross, source = addon.GetMarketEstimate(1, 1)
    return { vendorGross = 10, auctionGross = gross, auctionSource = source, tradeable = true }
end
GameTooltip.GetItem = function() return "Thing", "item:1" end

local function has(text)
    for _, line in ipairs(lines) do
        if line:find(text, 1, true) then return true end
    end
    return false
end
local function shopping()
    lines = {}
    local copper, source = addon.planTabs.cost(1, 2)
    addon.planTabs.materialTooltip({ data = { itemID = 1, bags = 0, total = 2, bank = 0, transit = 0, produced = 0,
        missing = 2 }, source = source, _run = nil })
    return copper, source
end
local function footer(sources, materials, market)
    return addon.guide.footer({ priceSources = sources, materials = materials or {}, marketItems = market or {},
        unpriced = {}, calculatedAt = os.time() })[1]
end

for _, provider in ipairs({ "Auctionator", "Auctioneer" }) do
    providers(provider)
    ForeverCraftDB = {}
    local _, id = addon.GetMarketEstimate(1, 1)
    check(provider .. ": the provider id is unchanged", id, provider)
    lines = {}
    itemTooltip(GameTooltip)
    check(provider .. ": item tooltip names the source", has(addon.GetText().economySource:format(provider)), true)
    local copper, source = shopping()
    check(provider .. ": shopping price unchanged", copper, provider == "Auctionator" and 1000 or 1200)
    check(provider .. ": shopping id unchanged", source, provider)
    check(provider .. ": shopping tooltip names the source", has("Preis: " .. provider), true)
    check(provider .. ": guide footer", footer({ [provider] = true }), "Preisquelle: " .. provider)
end
check("both providers are listed", footer({ Auctionator = true, Auctioneer = true }),
    "Preisquelle: Auctionator, Auctioneer")
check("own scan and TSM are listed", footer({ ForeverCraft = true, TSM = true }),
    "Preisquelle: Eigener AH-Scan, TSM")

-- vendor price: from ForeverData in the shopping list and the route, from own visits in the route
providers(nil)
addon.foreverData = { vendorUnitPrice = function() return 7 end }
local copper = shopping()
check("vendor: shopping price", copper, 14)
check("vendor: shopping tooltip", has("Preis: Händler"), true)
check("vendor: footer of observed prices", footer({ ForeverData = true }), "Preisquelle: Händler")
check("vendor: footer of own visits", footer({ vendor = true }), "Preisquelle: Händler")
check("vendor and auction", footer({ Auctionator = true, ForeverData = true, vendor = true }),
    "Preisquelle: Auctionator, Händler")
ForeverCraftDB = { vendorPrices = { [5] = { price = 3 } } }
check("a stored vendor price alone is no origin", footer({}, { [5] = {} }), "Preisquelle: keine")

-- no price at all: no origin is claimed
addon.foreverData = nil
providers(nil)
lines = {}
itemTooltip(GameTooltip)
check("missing: item tooltip names no source", has("Preisquelle"), false)
local nothing, source = shopping()
check("missing: no shopping price", nothing, nil)
check("missing: no shopping source", source, nil)
check("missing: shopping tooltip claims nothing", has("Preis:"), false)
ForeverCraftDB = { vendorPrices = { [999] = { price = 3 } } }
check("missing: footer", footer({}, { [5] = {} }), "Preisquelle: keine")

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("ALL OK")
