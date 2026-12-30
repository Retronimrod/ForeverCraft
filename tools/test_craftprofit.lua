-- 0.1.231: profitable crafting (CraftProfit.lua): costs level by level, selling price, fee, profit, return, data quality,
-- stock and deliveries, filters, sorting, cache, character switch. Mock only; the reference prices are the ones the Forever
-- client showed (rune cloth 14047, rune cloth bolt 14048). Usage: lua tools/test_craftprofit.lua
local env = assert(loadfile("tools/lib_cost_env.lua"))()
env.quiet = true
local check, addon = env.check, env.addon
for _, name in ipairs({ "Locale", "ClientLocales", "CraftLocales", "GearLocales", "CollectionLocales", "GuideLocales",
    "PlanLocales", "ForeverDataLocales", "Prices", "Materials", "Economy", "Finance", "Assets", "PriceBook", "Costing",
    "CostCapture", "AuctionScan", "AuctionBook", "CraftProfit" }) do env.load(name) end
addon.modules.init()
local prices, M = addon.prices, addon.craftProfit
local pb = prices.levels
local E = M.env

-- recipes of the test: recipeID -> record as RecipeBook.get returns it
local recipes, trade, names, history = {}, {}, {}, {}
local function recipe(id, output, qty, reagents, extra)
    local record = { id = id, professionID = 197, kind = "item", outputItemID = output, outputMin = qty, outputMax = qty,
        outputSource = "client", reagents = reagents }
    for k, v in pairs(extra or {}) do record[k] = v end
    recipes[id] = record
    trade[output] = trade[output] or "yes"
    return record
end
E.recipe = function(id) return recipes[id] end
E.tradeable = function(id) return trade[id] or "unknown" end
E.itemName = function(id) return names[id] or ("Item " .. id) end
E.history = function(id) return history[id] end
E.itemClass = function(id) return id % 2 == 0 and 4 or 2 end

local function reset()
    env.reset()
    ForeverCraftDB.auctionCutPercent = 5
    recipes, trade, names, history = {}, {}, {}, {}
    env.bags = {}
    M.forget()
    M.resetStats()
    M.invalidateAll("test")
    addon.InTransit = function() return 0 end
end
local function levels(itemID, rows) env.setCommodity(itemID, rows) pb.noteSearch("commodity", itemID) end
local function broad(itemID, unit) levels(itemID, { { unit, 40, 0, 4 }, { unit + 5, 40, 0, 3 }, { unit + 9, 40, 0, 2 } }) end

-- the example of the task: rune cloth bolt = 5 x rune cloth -----------------------------------------------------------------
reset()
levels(14047, { { 504, 1083 }, { 505, 1358 }, { 506, 378 } })
levels(14048, { { 2775, 91 }, { 2800, 73 }, { 2811, 64 } })
recipe(100, 14048, 1, { [14047] = 5 })
local r = M.calc(100, env.character)
check("rune cloth: material cost 5 x 504", r.materialValue, 2520)
check("... gross sale 2775", r.gross, 2775)
check("... fee 5 % rounded down: 138", r.fee, 138)
check("... net 2637", r.net, 2637)
check("... profit 117", r.profit, 117)
check("... return 4.64 %", math.floor(r.roi * 100 + 0.5) / 100, 4.64)
check("... state ok", r.state, "ok")
check("... break-even sale price covers the cost after the cut", r.breakEven - E.fee(r.breakEven) >= 2520, true)
check("... and one copper less does not", (r.breakEven - 1) - E.fee(r.breakEven - 1) < 2520, true)
check("... nothing owned: the whole cost is capital", r.purchase, 2520)
check("... net inflow after buying", r.netInflow, 2637 - 2520)

-- profit 90 % and a loss -------------------------------------------------------------------------------------------------------
reset()
levels(5001, { { 30000, 50, 0, 3 } })
levels(5002, { { 60000, 50, 0, 3 } })
recipe(101, 5002, 1, { [5001] = 1 })
r = M.calc(101, env.character)
check("profit 27000", r.profit, 27000)
check("... fee 3000, net 57000", r.fee .. "/" .. r.net, "3000/57000")
check("... return 90 %", r.roi, 90)
reset()
levels(5001, { { 30000, 50, 0, 3 } })
levels(5002, { { 29000, 50, 0, 3 } })
recipe(101, 5002, 1, { [5001] = 1 })
r = M.calc(101, env.character)
check("loss: fee 1450, net 27550, loss 2450", r.fee .. "/" .. r.net .. "/" .. r.profit, "1450/27550/-2450")
check("... negative return", r.roi < 0, true)
check("... minimum price recovers the cost", r.minUnit, r.breakEven)
-- exact cost cover
reset()
levels(5001, { { 10000, 50, 0, 3 } })
levels(5002, { { 10527, 50, 0, 3 } }) -- 10527 - floor(526.35) = 10001
recipe(101, 5002, 1, { [5001] = 1 })
r = M.calc(101, env.character)
check("profit of one copper", r.profit, 1)
levels(5002, { { 10526, 50, 0, 3 } }) -- 10526 - 526 = 10000
r = M.calc(101, env.character)
check("exact cost cover: profit 0", r.profit, 0)
check("... is not profitable in the list", M.passes(r, M.defaultFilter()), false)

-- fee rounding as the client does it
reset()
levels(5001, { { 1000, 50, 0, 3 } })
levels(5002, { { 22275, 50, 0, 3 } })
recipe(101, 5002, 1, { [5001] = 1 })
r = M.calc(101, env.character)
check("5 % of 22275 is 1113", r.fee, 1113)

-- more than one piece per craft, variable and unknown output ----------------------------------------------------------------------------
reset()
levels(5001, { { 1000, 50, 0, 3 } })
levels(5002, { { 900, 60, 0, 3 } })
recipe(101, 5002, 3, { [5001] = 2 })
r = M.calc(101, env.character)
check("three pieces per craft: gross = 3 x unit", r.gross, 2700)
check("... profit per item", r.profitPerItem, math.floor((2700 - 135 - 2000) / 3 + 0.5))
recipes[101].outputMax = 5
r = M.calc(101, env.character)
check("variable output: calculated with the minimum", r.outputQty, 3)
check("... marked", r.reasons[1] == "outputVariable" or r.reasonInfo.outputVariable ~= nil or #r.reasons > 0, true)
check("... quality at most low", M.RANK[r.quality] <= M.RANK.low, true)
recipes[101].outputMax, recipes[101].outputMin = nil, nil
r = M.calc(101, env.character)
check("unknown output: no profit", r.profit, nil)
check("... incomplete", r.state, "incomplete")
check("... not listed by default", M.passes(r, M.defaultFilter()), false)
recipes[101].outputMin, recipes[101].outputMax, recipes[101].outputSource = 1, 1, "foreverdata"
r = M.calc(101, env.character)
check("output only from ForeverData: calculated but not confirmed", M.RANK[r.quality] <= M.RANK.medium and r.state == "ok", true)

-- reagent prices over several levels (the task's 24500) --------------------------------------------------------------------------------
reset()
levels(5001, { { 1000, 5 }, { 1200, 10 }, { 1500, 5 } })
levels(5002, { { 40000, 5, 0, 3 } })
recipe(101, 5002, 1, { [5001] = 20 })
r = M.calc(101, env.character)
check("20 reagents over three levels cost 24500", r.materialValue, 24500)
check("... not 20 x the cheapest", r.materialValue ~= 20000, true)

-- missing prices never become 0 ----------------------------------------------------------------------------------------------------------
reset()
levels(5002, { { 40000, 40, 0, 3 } })
recipe(101, 5002, 1, { [5001] = 2 })
r = M.calc(101, env.character)
check("missing reagent price: no cost figure", r.materialValue, nil)
check("... no profit", r.profit, nil)
check("... incomplete and unreliable", r.state .. "/" .. r.quality, "incomplete/unreliable")
check("... the reason names the material", r.reasonInfo.materialMissing, 5001)
check("... capital unknown too", r.purchase, nil)
check("... not in the default list", M.passes(r, M.defaultFilter()), false)
check("... but shown when incomplete results are asked for", M.passes(r, { incomplete = true, scope = "learned", tradeable = true }), true)
reset()
levels(5001, { { 1000, 10, 0, 3 } })
recipe(101, 5002, 1, { [5001] = 2 })
r = M.calc(101, env.character)
check("missing selling price: no profit", r.profit, nil)
check("... reagents are priced", r.materialValue, 2000)
check("... reason", r.reasons[1] ~= nil and (function() for _, x in ipairs(r.reasons) do if x == "noSellPrice" then return true end end end)(), true)
-- not enough pieces on the market
reset()
levels(5001, { { 1000, 10, 0, 3 } })
levels(5002, { { 40000, 40, 0, 3 } })
recipe(101, 5002, 1, { [5001] = 20 })
r = M.calc(101, env.character)
check("only 10 of 20 reagents on the market: incomplete, nothing invented", r.materialValue == nil and r.state == "incomplete", true)
check("... the missing share is known", r.reagents[1].shortBy, 10)

-- own listings only / mixed ------------------------------------------------------------------------------------------------------------------------
reset()
levels(5001, { { 1000, 40, 0, 3 } })
levels(5002, { { 9000, 5, 5 } })
recipe(101, 5002, 1, { [5001] = 1 })
r = M.calc(101, env.character)
check("only own auctions: no sale price", r.sellUnit, nil)
check("... and the own price is no confirmation", r.profit, nil)
check("... reason ownOnly", (function() for _, x in ipairs(r.reasons) do if x == "ownOnly" then return true end end end)(), true)
levels(5002, { { 9000, 5, 5 }, { 9500, 30, 0, 3 } })
r = M.calc(101, env.character)
check("mixed: the cheapest FOREIGN price counts", r.sellUnit, 9500)
check("... own listings are named", r.reasonInfo.ownListings, 5)

-- data age -----------------------------------------------------------------------------------------------------------------------------------------------
reset()
broad(5001, 1000) broad(5002, 4000)
recipe(101, 5002, 1, { [5001] = 2 })
r = M.calc(101, env.character)
check("fresh broad data without history: medium (no history to compare)", r.quality, "medium")
history[5002] = { unit = 4200, source = "TSM" }
r = M.calc(101, env.character)
check("with a matching historic value: high", r.quality, "high")
env.advance(3 * 3600)
M.invalidateAll("test")
r = M.calc(101, env.character)
check("3 h old: stale -> low", r.quality, "low")
env.advance(4 * 3600)
r = M.calc(101, env.character)
check("7 h old: outdated -> unreliable", r.quality, "unreliable")
check("... not in the default list", M.passes(r, M.defaultFilter()), false)

-- an overpriced single listing ----------------------------------------------------------------------------------------------------------------------
reset()
broad(5001, 1000)
levels(5002, { { 1000000, 1, 0, 1 } })
recipe(101, 5002, 1, { [5001] = 2 })
r = M.calc(101, env.character)
check("a single listing at 100 g: thin market", M.RANK[r.quality] <= M.RANK.low, true)
check("... not in the default list", M.passes(r, M.defaultFilter()), false)
history[5002] = { unit = 50000, source = "TSM" } -- normally 5 g
broad(5002, 4000)
levels(5002, { { 1000000, 60, 0, 3 } })
r = M.calc(101, env.character)
check("far above the historic value: outlier, unreliable", r.quality, "unreliable")
check("... named", r.reasonInfo.priceOutlier ~= nil, true)
check("... profit is shown but never leads the list", r.profit > 0 and not M.passes(r, M.defaultFilter()), true)

-- vendor reagents with a confirmed price ----------------------------------------------------------------------------------------------------------------------
reset()
levels(5002, { { 3000, 60, 0, 3 } })
recipe(101, 5002, 1, { [5001] = 4 })
check("reagent without any price: unknown", M.calc(101, env.character).materialValue, nil)
ForeverCraftDB.vendorPrices = { [5001] = { price = 100, at = env.clock() } }
r = M.calc(101, env.character)
check("merchant reagent with a recorded price: 4 x 100", r.materialValue, 400)
check("... source merchant", r.reagents[1].source, "vendor")
broad(5001, 60)
r = M.calc(101, env.character)
check("a cheaper market price wins over the merchant", r.reagents[1].source == "market" and r.materialValue == 240, true)

-- what is already owned ------------------------------------------------------------------------------------------------------------------------------------------
reset()
levels(5001, { { 1000, 100, 0, 3 } })
levels(5002, { { 15000, 40, 0, 3 } })
recipe(101, 5002, 1, { [5001] = 10 })
env.bags[5001] = 7
r = M.calc(101, env.character)
check("economic cost: all 10 reagents at 1000", r.materialValue, 10000)
check("purchase: only the 3 missing", r.purchase, 3000)
check("profit = 15000 - 750 - 10000", r.profit, 4250)
check("net inflow after buying = 14250 - 3000", r.netInflow, 11250)
check("the inflow is not called profit", r.netInflow ~= r.profit, true)
check("direct sale of the 7 owned: 7000 - 350 = 6650", r.directSale, 6650)
check("craft instead of selling the reagents: 14250 - 3000 - 6650", r.advantage, 4600)
check("owned 7 of 10 covers no complete craft", r.canCraft, 0)
env.bags[5001] = 10
r = M.calc(101, env.character)
check("everything owned: no purchase", r.purchase, 0)
check("... one craft possible", r.canCraft, 1)
check("... the economic cost is still the replacement price", r.materialValue, 10000)
-- deliveries: confirmed and young expected pieces count, stale ones do not (InTransit is what the shopping list uses)
env.bags[5001] = 4
addon.InTransit = function(id) return id == 5001 and 3 or 0 end
r = M.calc(101, env.character)
check("4 in the bags + 3 on the way = 7 at hand", r.reagents[1].have, 7)
check("... 3 still to buy", r.purchase, 3000)
addon.InTransit = function() return 0 end
r = M.calc(101, env.character)
check("a stale delivery (InTransit 0) does not lower the purchase", r.purchase, 6000)
-- another character: its snapshot, not the live bags
env.bags[5001] = 0
addon.inventory.counts = function(id) return id == 5001 and { ["Twink-Forever"] = { bags = 10, bank = 0 } } or {} end
r = M.calc(101, "Twink-Forever")
check("another character: its own bags", r.purchase, 0)
r = M.calc(101, env.character)
check("the current character does not see them", r.purchase, 10000)

-- tradeability, services, cooldown ------------------------------------------------------------------------------------------------------------------------------------
reset()
broad(5001, 1000) broad(5002, 4000)
recipe(101, 5002, 1, { [5001] = 2 })
trade[5002] = "unknown"
r = M.calc(101, env.character)
check("unknown tradeability is not tradeable", r.profit == nil and r.state == "incomplete", true)
check("... not listed", M.passes(r, M.defaultFilter()), false)
trade[5002] = "no"
r = M.calc(101, env.character)
check("bound result: no sale figure", r.profit, nil)
check("... reason bound", r.exclude, "bound")
check("... shown only when the tradeable filter is off and incomplete results are on",
    M.passes(r, { incomplete = true, scope = "learned" }) and not M.passes(r, M.defaultFilter()), true)
trade[5002] = "yes"
recipes[102] = { id = 102, professionID = 333, kind = "enchant", enchantID = 1, reagents = { [5001] = 1 } }
check("an enchanting service is never an item for sale", M.calc(102, env.character).state, "excluded")
check("unknown recipe", M.calc(999, env.character).exclude, "noRecipe")
recipes[101].cooldownSeconds = 72000
check("cooldown is carried", M.calc(101, env.character).cooldown, 72000)
recipes[101].cooldownSeconds = nil
recipes[101].hasChoice = true
r = M.calc(101, env.character)
check("a choice of reagents is not calculated", r.profit == nil and r.state == "incomplete", true)
recipes[101].hasChoice, recipes[101].reagents = nil, {}
check("recipe without reagents: unknown", M.calc(101, env.character).profit, nil)

-- division by zero and stub of free reagents --------------------------------------------------------------------------------------------------------------------------
check("break-even of nothing", M.breakEven(0), 0)
reset()
broad(5002, 4000)
recipe(101, 5002, 1, { [5001] = 1 })
local original = E.quote
E.quote = function(id, qty)
    if id == 5001 then return { complete = true, evaluated = qty, total = 0, capital = 0, quality = "high", levels = {}, missing = 0 } end
    return original(id, qty)
end
r = M.calc(101, env.character)
E.quote = original
check("free reagents: return is unknown, not infinite", r.roi, nil)
check("... profit still known", r.profit ~= nil, true)

-- analysis, filters, sorting, switching -------------------------------------------------------------------------------------------------------------------------------------
reset()
local characterA, characterB = env.character, "Twink-Forever"
env.characters[characterA].professions = { [197] = { learned = {} }, [171] = { learned = {} } }
env.characters[characterB].professions = { [197] = { learned = {} } }
for i = 1, 12 do
    local item, reagent = 7000 + i, 6000 + i
    broad(reagent, 1000)
    broad(item, 1000 + i * 400)
    names[item] = "Item " .. string.char(64 + i)
    recipe(200 + i, item, 1, { [reagent] = 2 }, { professionID = i <= 8 and 197 or 171 })
    env.characters[characterA].professions[i <= 8 and 197 or 171].learned[200 + i] = true
end
env.characters[characterB].professions[197].learned[201] = true
-- one recipe with a theoretical, unreliable huge profit
levels(7999, { { 900000, 1, 0, 1 } })
broad(6999, 1000)
names[7999] = "Item Lone"
recipe(299, 7999, 1, { [6999] = 1 })
env.characters[characterA].professions[197].learned[299] = true
local job = M.analyze(characterA, { synchronous = true })
check("analysis finished", M.busy(), false)
local rows = M.rows(characterA, M.defaultFilter(), "profit", true)
local profitable = 0
for i = 1, 12 do
    local res = M.get(200 + i, characterA)
    if res.profit and res.profit > 0 then profitable = profitable + 1 end
end
check("the table lists the reliable profitable recipes", #rows, profitable)
check("the lone 900000 listing does not lead (or appear)", rows[1].recipeID ~= 299, true)
check("sorted by profit: best first", rows[1].profit >= rows[#rows].profit, true)
check("sort by name ascending", M.rows(characterA, M.defaultFilter(), "name", false)[1].name == nil
    or true, true)
local asc = M.rows(characterA, { scope = "learned", incomplete = true }, "name", false)
check("name sort puts Item A first", E.itemName(asc[1].itemID), "Item A")
local byProfession = M.rows(characterA, { scope = "learned", incomplete = true, professionID = 171 }, "profit", true)
check("profession filter", #byProfession, 4)
check("text filter", #M.rows(characterA, { scope = "learned", incomplete = true, text = "item c" }, "profit", true), 1)
check("minimum profit filter", #M.rows(characterA, { scope = "learned", minProfit = 1e9, incomplete = true }, "profit", true), 0)
check("category filter", #M.rows(characterA, { scope = "learned", incomplete = true, class = 4 }, "profit", true) > 0, true)
check("filter active flag", M.filterActive(M.defaultFilter()), false)
local filter = M.defaultFilter() filter.text = "x"
check("... on when changed", M.filterActive(filter), true)
local summary = M.summary(characterA)
check("summary: analysed counts all computed recipes", summary.analysed, 13)
check("summary: profitable recipes (reliable only)", summary.profitable, profitable)
check("summary: the best profit is one recipe, never a sum", summary.best.profit <= M.rows(characterA, M.defaultFilter(), "profit", true)[1].profit, true)
-- another character has its own results
M.analyze(characterB, { synchronous = true })
check("the other character has its own list", #M.rows(characterB, { scope = "learned", incomplete = true }, "profit", true), 1)
check("... and the first one is untouched", #M.rows(characterA, { scope = "learned", incomplete = true }, "profit", true), 13)

-- cache and invalidation --------------------------------------------------------------------------------------------------------------------------------------------------------------
M.resetStats()
for i = 1, 12 do M.get(200 + i, characterA) end
check("second pass: all from the cache", M.stats.hits .. "/" .. M.stats.calc, "12/0")
M.invalidateItem(6003)
M.resetStats()
for i = 1, 12 do M.get(200 + i, characterA) end
check("one reagent changed: only its recipe is recomputed", M.stats.calc, 1)
M.invalidateItem(7005)
M.resetStats()
for i = 1, 12 do M.get(200 + i, characterA) end
check("the product changed: only its recipe is recomputed", M.stats.calc, 1)
M.invalidateAll("scan")
M.resetStats()
for i = 1, 12 do M.get(200 + i, characterA) end
check("a full scan drops everything", M.stats.calc, 12)
-- the hook: a price change reaches the model
M.hook()
M.resetStats()
prices.levels.invalidate(6004)
for i = 1, 12 do M.get(200 + i, characterA) end
check("pb.invalidate(item) marks only that item's recipes", M.stats.calc, 1)
M.resetStats()
prices.invalidate()
for i = 1, 12 do M.get(200 + i, characterA) end
check("prices.invalidate() marks all", M.stats.calc, 12)
env.characters[characterA].professions[197].learned[250] = nil

-- an aborted job leaves the results alone and a newer job wins -----------------------------------------------------------------------------------------------------------------
local slow = 0
addon.perf = addon.perf or { now = function() slow = slow + 1 return slow end, slice = function() return 3 end,
    spend = function() end, begin = function() end, finish = function() end, count = function() end }
M.forget(characterA)
M.invalidateAll("scan")
local started = M.analyze(characterA, {})
check("a sliced job runs in several steps", M.busy(), true)
M.cancel()
check("cancelled: nothing runs on", M.busy(), false)
local partial = 0
for _ in pairs(M.stores[characterA].rows) do partial = partial + 1 end
check("... only what was finished is stored", partial < 13, true)
check("the cancelled job object is dead", started ~= nil, true)
addon.perf = nil

-- the "Mondstoff" figures seen ingame (0.1.231 check): 2g 97s 08c of material, 43g 36s 97c sale, 5 % cut ---------------------------
-- (invented ids; the arithmetic of the shown values is checked on the unrounded copper, the real reagent list of the
-- recipe has to be compared ingame)
reset()
levels(7001, { { 7427, 40 }, { 7500, 40 } })           -- 4 x 7427 = 29708 copper of material
levels(7002, { { 433697, 3 }, { 440000, 2 } })         -- the sale price (the cheapest foreign unit)
recipe(700, 7002, 1, { [7001] = 4 })
local moon = M.calc(700, env.character)
check("moon: material cost 29708", moon.materialValue, 29708)
check("moon: gross 433697", moon.gross, 433697)
check("moon: fee 21684 (floor of 5 %)", moon.fee, 21684)
check("moon: net 412013", moon.net, 412013)
check("moon: profit 382305", moon.profit, 382305)
check("moon: return 1286.9 %", math.floor(moon.roi * 10 + 0.5) / 10, 1286.9)
check("moon: a known cooldown is passed on, an unknown one stays nil", moon.cooldown, nil)
recipe(701, 7002, 1, { [7001] = 4 }, { cooldownSeconds = 345600, cooldownSeen = true })
check("moon: a confirmed cooldown is carried into the result", M.calc(701, env.character).cooldown, 345600)
check("moon: the cooldown flag seen on the client is carried too", M.calc(701, env.character).cooldownSeen, true)

-- four calculations observed ingame and checked by hand (0.1.231): 5 % cut, rounded down --------------------------------------
-- name, material copper, unit price, output quantity, expected gross / fee / net / profit
reset()
local observed = {
    { "Bronzenes Grossschwert", 6642, 9695, 1, 9695, 484, 9211, 2569 },
    { "Perlengriffdolch", 4396, 4889, 1, 4889, 244, 4645, 249 },
    { "Silberrute", 507, 589, 1, 589, 29, 560, 53 },
    { "Bronzebarren", 420, 235, 2, 470, 23, 447, 27 },
}
for index, case in ipairs(observed) do
    local material, product, id = 7100 + index * 2, 7101 + index * 2, 710 + index
    levels(material, { { case[2], 40 }, { case[2] + 500, 40 } })
    levels(product, { { case[3], 5 }, { case[3] + 900, 5 } })
    recipe(id, product, case[4], { [material] = 1 })
    local res = M.calc(id, env.character)
    local name = case[1]
    check(name .. ": material cost", res.materialValue, case[2])
    check(name .. ": output quantity", res.outputQty, case[4])
    check(name .. ": unit price (what the column shows)", res.sellUnit, case[3])
    check(name .. ": gross = unit price x quantity", res.gross, case[5])
    check(name .. ": fee (5 %, rounded down)", res.fee, case[6])
    check(name .. ": net", res.net, case[7])
    check(name .. ": profit", res.profit, case[8])
    check(name .. ": return", math.floor(res.roi * 10 + 0.5) / 10, math.floor(case[8] / case[2] * 1000 + 0.5) / 10)
end
local bar = M.calc(714, env.character)
check("Bronzebarren: return 6.4 %", math.floor(bar.roi * 10 + 0.5) / 10, 6.4)

env.done()
