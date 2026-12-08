-- Tests for 0.1.158: ways of disposal, price freshness, disenchant requirement, the started
-- route (progress, recipes, ranks, reload) and the synchronised planning list.
-- Usage: lua tools/test_route.lua   (from the repository root)
local fails = 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

local now = 1000000
time, date = function() return now end, os.date
Enum = { CraftingReagentType = { Basic = 1 } }
local bags = {}
C_Item = { GetItemCount = function(id) return bags[id] or 0 end, GetItemInfo = function() return nil end,
    RequestLoadItemDataByID = function() end, GetItemNameByID = function(id) return "Item " .. id end }
C_Spell = { GetSpellName = function(id) return "Rezept " .. id end }
C_TradeSkillUI = {}
GetMoneyString = function(v) return v .. "c" end
GetLocale = function() return "deDE" end
UnitLevel = function() return 60 end
UnitFactionGroup = function() return "Horde" end
ForeverCraftDB, ForeverCraftShopping = {}, {}

local CLOTH, BOLT, ROBE, DUST = 1, 2, 3, 4
local recipes = {
    [10] = { y = 20, g = 25, gray = 30, req = 1, out = BOLT, count = 2, reagents = { [CLOTH] = 2 } },
    [20] = { y = 40, g = 45, gray = 50, req = 1, out = ROBE, count = 1, reagents = { [BOLT] = 4 } },
}
local addon = { strings = { enUS = {} } }
addon.strings.deDE = {}
addon.GetText = function() return addon.strings.deDE end
local learned = { [10] = true }
addon.recipeBook = {
    get = function(id)
        local r = recipes[id]
        return r and { id = id, professionID = 197, outputItemID = r.out, outputMin = r.count, reagents = r.reagents,
            requiredSkill = r.req, requiredSkillVerified = true, teachingItemID = id == 20 and 900 or nil }
    end,
    summary = function(id) return addon.recipeBook.get(id) end,
    byProfession = function() return { 10, 20 } end,
    producing = function(item) return item == BOLT and { 10 } or {} end,
    sources = function() end,
    rankStatus = function() return {} end,
    professionRanks = function() return {} end,
    status = function(id) return learned[id] and "learned" or "unknown" end,
    onChange = function() end,
}
addon.collection = { name = function(id) return "Rezept " .. id end, professionIcons = {} }
addon.GetSkillThresholds = function(p) local r = recipes[p.recipeID]; return r.y, r.g, r.gray end
addon.GetEstimatedSkillChance = function(p, skill)
    local r = recipes[p.recipeID]
    if skill >= r.gray then return 0 end
    if skill < r.y then return 1 end
    return (r.gray - skill) / (r.gray - r.y)
end
local function load(name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end
local auctionAge = {}
Auctionator = { API = { v1 = { GetAuctionAgeByItemID = function(_, id) return auctionAge[id] end } } }
for _, name in ipairs({ "GuideLocales", "Economy", "Materials", "Planner", "GuideModel" }) do load(name) end
addon.GetLoadedItemName = function(id) return "Item " .. id end
addon.recipeBook.status = function(id) return learned[id] and "learned" or "unknown" end
addon.inventory = { currentKey = function() return "me" end, stock = function() return 0, 0, 0 end }
local confirmed
addon.craft = { IsLocked = function() return false end, OnConfirmed = function(fn) confirmed = fn end }
local skill, cap = 1, 75
local guide, planner = addon.guide, addon.planner
guide.profession = function() return { name = "Schneiderei", skill = skill, cap = cap, icon = 1 } end
C_Timer = { After = function() end }
load("RouteTracker")
local tracker = addon.tracker

-- ways of disposal ------------------------------------------------------------------------
local data = { price = {}, sell = {}, de = {}, reliable = true }
planner.env.price = function(id) if data.price[id] then return data.price[id], "Test" end end
planner.env.vendorBuy = function() end
planner.env.vendorSell = function(id) return data.sell[id] end
planner.env.disenchant = function(id) if data.de[id] then return data.de[id] end return nil, "skillUnknown" end
planner.env.auctionReliable = function() return data.reliable end
planner.env.tradeable = function() return true end
planner.env.stock = function(id) return bags[id] or 0, 0, 0 end
planner.env.status = function(id) return learned[id] and "learned" or "unknown" end
planner.env.cooldown = function() end
local function request(options)
    return { profession = 197, skill = 1, cap = 75, target = 11, strategy = "cost", excluded = {},
        options = options or { auctionRevenue = true, disenchantRevenue = true },
        character = { key = "me", level = 60, faction = "Horde" } }
end
data.price = { [CLOTH] = 10, [BOLT] = 1000 }
data.sell = { [BOLT] = 3 }
local function shownNet(result)
    local lines = {}
    for _, line in ipairs(guide.costTooltips(result)[3]) do if type(line) == "table" then lines[line[1]] = line[2] end end
    return lines
end
local r = planner.calculate(request())
local bolts = r.leftovers[BOLT]
local made = bolts.quantity
check("surplus is counted", made > 0, true)
check("only the vendor is counted", r.costs.revenue, 3 * made)
check("net uses the vendor revenue", r.costs.netCost, r.costs.materialValue + r.costs.recipeCost - 3 * made)
check("auction scenario: limited, the rest to the vendor", r.costs.sales.auction.value,
    math.min(made, planner.AUCTION_LIMIT) * 950 + math.max(0, made - planner.AUCTION_LIMIT) * 3)
check("scenarios are not added to the revenue", r.costs.revenue < r.costs.sales.auction.value, true)
check("auction profit, vendor loss", r.costs.netCost > 0 and r.costs.sales.auction.value > r.costs.materialValue, true)
check("the figure is the loss", guide.costs(r)[3][2]:sub(1, 1), "-")
check("the figure is red", guide.netColor(r), "red")
local shown = shownNet(r)
check("tooltip: vendor result is the figure", shown[guide.text("ecVendor")]:find(guide.costs(r)[3][2], 1, true) ~= nil, true)
check("tooltip: the auction result is a green estimate", shown[guide.text("ecNetAuction")]:find("|cff40ff40", 1, true), 1)
check("tooltip: reason for disenchanting", shown[guide.text("ecNetDisenchant")], guide.text("gdDE_skillUnknown"))
check("revenue tooltip counts the same", guide.costTooltips(r)[2][1][2], guide.costs(r)[2][2])
check("no auction source in the footer", r.priceSources.Test, true)   -- the cloth is bought there
check("auction prices of products are not route materials", r.marketItems[BOLT], nil)

data.reliable = false
planner.invalidate()
r = planner.calculate(request())
check("an unreliable auction price earns nothing", r.costs.sales.auction.used, 0)
check("it is named as too old", r.costs.sales.auction.old, 1)
data.de[BOLT] = 40
planner.invalidate()
r = planner.calculate(request())
check("disenchanting is a scenario only", r.costs.revenue, 3 * made)
check("disenchant scenario", r.costs.sales.disenchant.value, 40 * made)
data.sell[BOLT] = 0
planner.invalidate()
r = planner.calculate(request())
check("unsellable is known", r.costs.sales.vendor.unsellable, 1)
check("unsellable brings nothing", r.costs.revenue, 0)
check("and the result is certain", guide.costs(r)[3][2]:find("≥", 1, true), nil)
data.sell[BOLT] = nil
planner.invalidate()
r = planner.calculate(request())
check("unknown vendor value is not zero", r.costs.sales.vendor.unknown, 1)
check("the revenue is marked", guide.costs(r)[2][2]:sub(-1), "*")
check("the net is a lower bound", guide.costs(r)[3][2]:sub(1, #"≥"), "≥")
check("a loss that may be smaller is not red", guide.netColor(r), nil)
data.sell[BOLT] = 100000
planner.invalidate()
r = planner.calculate(request())
r.costs.unknownCosts = true
check("unknown costs: no certain gain", guide.netColor(r), nil)
check("unknown costs: upper bound", guide.costs(r)[3][2]:sub(1, #"≤"), "≤")
r.costs.unknownCosts = false
check("a certain gain is green without a plus", guide.netColor(r) == "green" and guide.costs(r)[3][2]:sub(1, 1) ~= "+", true)
data.reliable, data.de, data.sell = true, {}, { [BOLT] = 3 }

-- price freshness ----------------------------------------------------------------------------
ForeverCraftDB.priceSeen = nil
check("no time known", addon.PriceState(CLOTH), "unknown")
auctionAge[CLOTH] = 2
check("seen days ago is stale", addon.PriceState(CLOTH), "stale")
addon.RecordPriceSeen(tostring(CLOTH))
check("just written is current", addon.PriceState(CLOTH), "current")
now = now + 3601
check("older than an hour is stale", addon.PriceState(CLOTH), "stale")
local short = guide.priceWarning({ marketItems = { [CLOTH] = true }, unpriced = {} })
check("warning names the stale price", short, guide.text("gdStaleShort"):format(1))
check("no warning for prices the route does not use", guide.priceWarning({ marketItems = {}, unpriced = {} }), nil)

-- disenchant requirement ------------------------------------------------------------------
local enchanting = nil
GetProfessions = function() return 1 end
GetProfessionInfo = function() if enchanting then return "VZ", 1, enchanting, 300, 0, 0, 333 end end
check("without enchanting unknown", addon.DisenchantSkillState(ROBE), "unknown")
enchanting = 100
check("requirement not documented", addon.DisenchantSkillState(ROBE), "unknown")
addon.RecordDisenchantResult(ROBE, { [DUST] = 1 })
check("own disenchant proves the skill", addon.DisenchantSkillState(ROBE), "met")
ITEM_DISENCHANT_MIN_SKILL = "Disenchanting requires %s (%d)"
C_TooltipInfo = { GetItemByID = function() return { lines = { { leftText = "Disenchanting requires Enchanting (150)" } } } end }
check("the client tooltip decides", addon.DisenchantSkillState(ROBE), "low")
C_TooltipInfo, GetProfessions = nil, nil

-- started route ----------------------------------------------------------------------------
skill, cap = 1, 75
bags = {}
local result = { profession = 197, startSkill = 1, targetSkill = 100, reachableSkill = 100, steps = {
    { type = "craft", recipeID = 10, professionID = 197, fromSkill = 1, toSkill = 11, crafts = 10, chanceStart = 1,
        chanceEnd = 1, materials = {}, materialValue = 0, outputItemID = BOLT, intermediates = {} },
    { type = "rank", professionID = 197, atSkill = 11, newCap = 150 },
    { type = "recipe", recipeID = 20, professionID = 197, atSkill = 11,
        acquisition = { kind = "market", cost = 50, confirmed = true } },
    { type = "craft", recipeID = 20, professionID = 197, fromSkill = 11, toSkill = 14, crafts = 3, chanceStart = 1,
        chanceEnd = 1, materials = {}, materialValue = 0, outputItemID = ROBE,
        intermediates = { { recipeID = 10, professionID = 197, itemID = BOLT, crafts = 6, quantity = 12 } } },
} }
result.conditional = { result = result }
local route = tracker.start(result)
check("route stored without the other proposal", route.result.conditional, nil)
check("stored per profession", tracker.get(197), route)
addon.PlanRoute(ForeverCraftShopping, route.result, nil, nil, "both")
ForeverCraftShopping[10].target = ForeverCraftShopping[10].target + 5      -- added by hand
local manual = ForeverCraftShopping[10].target - ForeverCraftShopping[10].route
local info = tracker.evaluate(route)
check("first step is current", info.current, 1)
check("open crafts", info.steps[1].remaining, 10)
local function craftOnce(id)
    local counted = addon.CompletePlannedCraft(ForeverCraftShopping, id)
    confirmed(id, counted)
end
craftOnce(10)
check("one cast counts once, however much it makes", tracker.evaluate(route).steps[1].remaining, 9)
check("rows name what is left", tracker.rows(route)[1].title, guide.text("trCraft"):format(9, "Rezept 10"))
skill = 11 -- target reached after fewer crafts than planned
info = tracker.evaluate(route)
check("target reached: step done", info.steps[1].done, true)
check("next is the rank", info.current, 2)
tracker.sync(route)
local entry = ForeverCraftShopping[10]
check("superfluous crafts leave the list", entry.route - entry.done, 6)
check("manual crafts stay", entry.target - entry.route, manual)
check("nothing is doubled by a second sync", tracker.sync(route), 0)
cap = 150
check("new rank detected", tracker.evaluate(route).current, 3)
bags[900] = 1
check("recipe item in the bags", tracker.evaluate(route).steps[3].haveItem, true)
check("row says not learned yet", tracker.rows(route)[3].detail, guide.text("trHaveRecipe"))
learned[20] = true
info = tracker.evaluate(route)
check("learning is detected", info.current, 4)
check("intermediates come first", info.part, 1)
tracker.sync(route)
check("learned recipe leaves the shopping list", ForeverCraftShopping[20].recipeItem, nil)
bags[BOLT] = 2
check("intermediates in the bags are not made again", tracker.evaluate(route).steps[4].parts[1].remaining, 5)
bags[BOLT] = 12
check("enough in the bags", tracker.evaluate(route).steps[4].parts[1].done, true)
tracker.pause(197, true)
local highlighted = 0
for _, row in ipairs(tracker.rows(route)) do if row.next then highlighted = highlighted + 1 end end
check("paused: nothing highlighted", highlighted, 0)
check("paused: lists untouched", tracker.sync(route), 0)
route.state = "active"
for _ = 1, 3 do craftOnce(20) end
check("planned crafts made but target open: more needed", tracker.evaluate(route).steps[4].remaining >= 1, true)
tracker.sync(route)
check("the list gets the additional craft", ForeverCraftShopping[20] ~= nil and ForeverCraftShopping[20].route >= 1, true)
-- a reload keeps the stored table; the state is read from the character again
local saved = ForeverCraftRoutes
load("RouteTracker")
tracker = addon.tracker
ForeverCraftRoutes = saved
check("route survives a reload", tracker.get(197) ~= nil, true)
skill = 14
info = tracker.evaluate(tracker.get(197))
check("finished steps are not planned again", info.finished, true)
check("short of the aim: calculate again", info.recalculate, true)
skill = 100
check("finished", tracker.evaluate(tracker.get(197)).recalculate, nil)
tracker.stop(197)
check("route ended", tracker.get(197), nil)

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("\nALL OK")
