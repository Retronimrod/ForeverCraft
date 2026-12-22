-- Tests for 0.1.159: buy view of the auction house with the missing quantity, confirmed
-- purchases against the bags, and the sign of the net result.
-- Usage: lua tools/test_auction.lua   (from the repository root)
local fails = 0
local realPrint_ = print
local function check(label, got, want)
    if got ~= want then fails = fails + 1; realPrint_(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else realPrint_("ok   " .. label) end
end

local CLOTH = 2589
local bags, queue, said, combat = {}, {}, {}, false
local realPrint = print
time = os.time
Enum = { CraftingReagentType = { Basic = 1 } }
C_Timer = { After = function(seconds, fn) queue[#queue + 1] = { seconds, fn } end }
local function run(limit)
    local pending = queue
    queue = {}
    for _, entry in ipairs(pending) do
        if entry[1] <= (limit or 1) then entry[2]() else queue[#queue + 1] = entry end
    end
end
C_Item = { GetItemCount = function(id) return bags[id] or 0 end, GetItemNameByID = function(id) return "Item " .. id end,
    RequestLoadItemDataByID = function() end, GetItemInfoInstant = function(id) return id end, GetItemInfo = function() end }
C_Spell, C_TradeSkillUI = { GetSpellName = function() end }, {}
InCombatLockdown = function() return combat end
StaticPopupDialogs = {}
GetMoneyString = function(v) return v .. "c" end
GetLocale = function() return "deDE" end

local addon = { strings = { enUS = {} } }
assert(loadfile("tools/lib_foundation.lua"))(addon)
addon.strings.deDE = {}
addon.GetText = function() return addon.strings.deDE end
addon.RefreshPlanViews = function() end
local function load(name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end
addon.ui = addon.ui or {}
addon.ui.background = addon.ui.background or function() return nil end
addon.ui.cover = addon.ui.cover or function() return { Set = function() end } end
addon.ui.ICONS = addon.ui.ICONS or { miniGuide = "x", guides = "x" }
addon.ui.brandPortrait = addon.ui.brandPortrait or function() end
addon.ui.applyLogo = addon.ui.applyLogo or function() end
addon.ui.motif = addon.ui.motif or function() return { Set = function() end, Layout = function() end, Hide = function() end } end
for _, name in ipairs({ "GuideLocales", "Materials", "Deliveries", "SideShopping" }) do load(name) end
addon.GetLoadedItemName = function(id) return "Item " .. id end

ForeverCraftShopping = { [1] = { items = { [CLOTH] = 823 }, perCraft = { [CLOTH] = 823 }, target = 1, done = 0,
    professionID = 197 } }
local function lacking()
    local _, sections = addon.GetShoppingLines(ForeverCraftShopping)
    local section = sections[1]
    if not section then return 0 end
    return section.quantities[1] or 0
end

-- confirmed purchases --------------------------------------------------------------------
check("needed", lacking(), 823)
addon.PurchaseConfirmed(CLOTH, 200)
addon.PurchaseResult(true)
check("part purchase on the way lowers the need", lacking(), 623)
addon.deliveries.onEvent("MAIL_SHOW") -- a delivery reaches the bags only through the mailbox
bags[CLOTH] = 200
addon.deliveries.sweep() addon.deliveries.onEvent("MAIL_CLOSED")
check("arrival in the bags does not lower it a second time", lacking(), 623)
check("nothing left on the way", addon.InTransit(CLOTH), 0)
-- the bags can be ahead of the success event
addon.PurchaseConfirmed(CLOTH, 100)
bags[CLOTH] = 300
addon.PurchaseResult(true)
check("bags first, event second: counted once", lacking(), 523)
addon.PurchaseConfirmed(CLOTH, 500)
addon.PurchaseResult(false)
check("failed purchase changes nothing", lacking(), 523)
addon.PurchaseResult(true)
check("an unannounced success changes nothing", lacking(), 523)
-- an order that never got a result is forgotten after 2 minutes: a late event books nothing, and it is not
-- handed to a newer order of the same material either
do
    local realTime, shift = time, 0
    time = function() return realTime() + shift end
    addon.PurchaseConfirmed(CLOTH, 40)
    shift = 300
    addon.PurchaseResult(true)
    check("a late success event of an expired order books nothing", lacking(), 523)
    addon.PurchaseResult(true)
    check("... and is not reused for a later event", lacking(), 523)
    addon.PurchaseConfirmed(CLOTH, 30)
    shift = 310
    addon.PurchaseResult(true)
    check("the newer order books its own amount once", lacking(), 493)
    addon.PurchaseResult(true)
    check("... a repeated success event books nothing again", lacking(), 493)
    time = realTime
end
check("manual entries stay", ForeverCraftShopping[1] ~= nil, true)

-- buy view ----------------------------------------------------------------------------------
-- Blizzard's behaviour as in its Forever interface source: the offer list holds the selected
-- quantity and writes it into the field on every refresh; typing goes the same way.
local selected, shownBuy, searched
local offered, full, loaded = 0, true, false
local listQuantity, field, price = 1, 1, 0
local typed -- hook on the input box
local display
local function show(n)
    if loaded then n = math.min(n, offered) end
    field, price = n, loaded and n * 7 or 0
end
local function refresh() -- the list redraws: results arrived or changed
    show(listQuantity)
end
display = {
    GetItemID = function() return selected end,
    GetQuantitySelected = function() return field end,
    SetQuantitySelected = function(_, n) show(n) end,
    QuantityInput = { InputBox = { HookScript = function(_, _, fn) typed = fn end } },
}
local function type_(n)
    listQuantity = n; show(n)
    if typed then typed(nil, true) end
end
AuctionHouseFrameMixin = { Event = { CommoditiesQuantitySelectionChanged = "quantity" } }
C_AuctionHouse = {
    MakeItemKey = function(id) return { itemID = id } end,
    GetItemKeyInfo = function() return { isCommodity = true, itemName = "Wollstoff" } end,
    GetNumCommoditySearchResults = function() return loaded and offered > 0 and 1 or 0 end,
    GetCommoditySearchResultInfo = function() return { quantity = offered, numOwnerItems = 0 } end,
    HasSearchResults = function() return loaded end,
    HasFullCommoditySearchResults = function() return loaded and full end,
}
local buyFrame = { IsShown = function() return shownBuy end, BuyDisplay = display }
AuctionHouseFrame = { IsVisible = function() return true end, CommoditiesBuyFrame = buyFrame,
    SelectBrowseResult = function(_, info) selected, shownBuy, listQuantity, field = info.itemKey.itemID, true, 1, 1 end,
    TriggerEvent = function(_, _, n) listQuantity = n; show(n) end,
    SearchBar = { SetSearchText = function(_, v) searched = v end, StartSearch = function() end },
    HookScript = function() end, GetEffectiveScale = function() return 1 end, GetRight = function() return 100 end,
    GetLeft = function() return 0 end }
local function frame()
    local f = { shown = false }
    return setmetatable(f, { __index = function(_, key)
        if key == "IsVisible" or key == "IsShown" then return function() return f.shown end end
        if key == "Show" then return function() f.shown = true end end
        if key == "Hide" then return function() f.shown = false end end
        if key == "SetText" then return function(_, v) f.value = v end end
        if key == "GetWidth" or key == "GetHeight" then return function() return 400 end end
        if key == "GetEffectiveScale" then return function() return 1 end end
        if key == "GetVerticalScroll" or key == "GetVerticalScrollRange" then return function() return 0 end end
        if key:match("^Create") then return function() return frame() end end
        if key == "ScrollBar" or key == "ForeverCraftSideShoppingHook" then return nil end
        if key:match("^[A-Z]") then return function() end end
    end })
end
UIParent = frame()
CreateFrame = function() return frame() end
addon.AddSettingsGear = function() end
print = function(line) said[#said + 1] = line end
local function lastSaid() return said[#said] or "" end
local function saidSince(mark, key)
    local message = addon.strings.deDE[key]:format(key == "ahNone" and "Item " .. CLOTH or offered, 72)
    for index = mark + 1, #said do
        if said[index]:find(message, 1, true) then return true end
    end
    return false
end
local function ticks(n) for _ = 1, n do run(1) end end
local function open()
    queue, selected, shownBuy, loaded, typed = {}, nil, false, false, nil
    display.QuantityInput.InputBox.ForeverCraftHooked = nil
    listQuantity, field, price = 1, 1, 0
    addon.SearchAuction(CLOTH)
end
local function results() loaded = true; refresh(); addon.AuctionResults(CLOTH) end

open()
check("closed auction house is said", lastSaid():find(addon.strings.deDE.ahClosed, 1, true) ~= nil, true)
addon.OpenSideShopping("auction")

-- 72 needed, 738 offered; an empty first event and late results
bags[CLOTH], ForeverCraftShopping[1].items[CLOTH], ForeverCraftShopping[1].perCraft[CLOTH] = 0, 72, 72
ForeverCraftPurchases = {}
offered = 738
local mark = #said
open()
check("item chosen by its id", selected, CLOTH)
addon.AuctionResults(CLOTH); ticks(3)
check("empty first event: no verdict", saidSince(mark, "ahNone"), false)
check("quantity waits for the results", field, 1)
ticks(12); results(); ticks(1)
check("needed quantity filled in", field, 72)
check("kept by the offer list", listQuantity, 72)
check("total price shown", price, 72 * 7)
refresh()
check("a refresh of Blizzard's does not reset it", field, 72)
listQuantity, field = 1, 1; ticks(1)
check("a reset to 1 is put back", field, 72)
type_(5); ticks(20); addon.AuctionResults(CLOTH); ticks(2)
check("the player's own quantity stays", field, 5)

-- typed before the results arrived
open(); addon.AuctionResults(CLOTH); ticks(2)
type_(9); results(); ticks(20)
check("typed early: never overwritten", field, 9)

-- a row of the offer list chosen by the player
open(); results(); ticks(1)
listQuantity = 200; show(200); ticks(5)
check("a chosen offer row stays", field, 200)

-- not enough offered
offered, mark = 40, #said
open(); results(); ticks(1)
check("not enough offered: all of it", field, 40)
check("and said so", saidSince(mark, "ahPartial"), true)

-- results still loading page by page
offered, full, mark = 30, false, #said
open(); results(); ticks(2)
check("partial page: wait", field, 1)
check("partial page: nothing claimed yet", saidSince(mark, "ahPartial"), false)
offered, full = 738, true; results(); ticks(1)
check("all pages: the needed quantity", field, 72)

offered, mark = 0, #said
open(); results(); ticks(3)
check("nothing offered: not claimed at once", saidSince(mark, "ahNone"), false)
ticks(45)
check("nothing offered: said after waiting", saidSince(mark, "ahNone"), true)

offered, mark = 738, #said
open(); ticks(45)
check("no answer is not 'no offers'", saidSince(mark, "ahNone"), false)
check("no answer is said", lastSaid():find(addon.strings.deDE.ahNoAnswer:format(72), 1, true) ~= nil, true)

open(); results(); ticks(1)
addon.PurchaseConfirmed(CLOTH, 72); field, listQuantity = 1, 1; ticks(5)
check("after the confirmed purchase nothing is refilled", field, 1)
addon.PurchaseResult(false)

combat = true
open()
check("not in combat", selected, nil)
combat = false
C_AuctionHouse = nil
open()
check("without the buy view the name is searched", searched, "Item " .. CLOTH)

-- net result --------------------------------------------------------------------------------
print = realPrint
addon.planner = { AUCTION_LIMIT = 20, AUCTION_MAX_DAYS = 7 }
load("GuideModel")
local guide = addon.guide
local function result(net, unpriced)
    return { unpriced = unpriced or {}, priceSources = {}, costs = { sales = { vendor = { unknown = 0, unsellable = 0 },
        auction = { used = 0, without = 0, old = 0, stale = 0, undated = 0 }, disenchant = { used = 0, reasons = {} } }, materialValue = 100, recipeCost = 0,
        recipeTrainerCost = 0, knownRankCost = 0, estimatedRankCost = 0, trainerCost = 0, additionalGold = 10,
        ownMaterialValue = 90, bankMaterialValue = 0, missingMaterialValue = 10, 
        revenue = 100 - net, netCost = net, complete = true } }
end
check("profit: no sign", guide.costs(result(-25))[3][2], "25c")
check("loss: minus", guide.costs(result(40))[3][2], "-40c")
check("own materials are not free", guide.netResult(result(40)), -40)
check("balanced", guide.netResult(result(0)), 0)
check("unknown instead of zero", guide.costs(result(40, { [1] = true }))[3][2], addon.strings.deDE.gdNetUnknown)
local tip = guide.costTooltips(result(-25))[3]
check("tooltip starts with the shown result", tip[1][2]:find(guide.costs(result(-25))[3][2], 1, true) ~= nil, true)

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("\nALL OK")
