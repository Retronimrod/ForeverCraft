-- Test environment of the auction house window (0.1.231): the real files CraftProfit, CraftBoard and CraftDetail on the
-- geometry mock with invented recipes and prices that are fed through CraftProfit.env. MOCK ONLY: no client, no real
-- fonts, text widths are estimates; nothing here is an in-game test.
-- Usage: local C = assert(loadfile("tools/lib_craft_env.lua"))({ screen = {1920, 1080} })
--   C.fixture{ recipes = 200, kinds = true }   fills the recipes of "Me-Forever"
--   local view = C.build(w, h)                 the crafting page in a host of that size (analysis done)
local H = assert(loadfile("tools/lib_finance_env.lua"))(...)
local addon = H.addon
H.load("CraftBoardLocales")
H.load("CraftProfit")
H.load("CraftBoard")
H.load("CraftDetail")
local M, B, D = addon.craftProfit, addon.craftBoard, addon.craftDetail
local env = M.env
local C = { H = H, M = M, B = B, D = D, addon = addon, mock = H.mock }

local KEY = "Me-Forever"
local recipes, prices, names, owned = {}, {}, {}, {}
C.recipes, C.prices = recipes, prices

env.now = function() return time() end
env.currentKey = function() return KEY end
env.recipe = function(id) return recipes[id] end
env.summary = function(id) return recipes[id] end
env.characters = function() return C.characterData end
env.byProfession = function(pid)
    local list = {}
    for id, rec in pairs(recipes) do if rec.professionID == pid then list[#list + 1] = id end end
    table.sort(list)
    return list
end
env.itemName = function(id) return names[id] end
env.itemClass = function(id) return id % 5 end
env.cut = function() return 0.95 end
env.fee = function(gross) return math.floor(gross * 0.05) end
env.feeStatus = function() return C.feeStatus or "configured" end
env.tradeable = function(id) return C.tradeable and C.tradeable[id] or "yes" end
env.vendor = function() return nil end
env.history = function() return nil end
env.have = function(id) return owned[id] or 0 end
env.status = function(age)
    if not age then return "unknown" end
    return age <= 1800 and "current" or age <= 7200 and "limited" or age <= 21600 and "stale" or "outdated"
end
-- the quote of an invented item: price[itemID] = unit copper (nil: no price); one level, age 5 minutes
env.quote = function(id, quantity)
    local unit = prices[id]
    if not unit then
        return { evaluated = 0, missing = quantity, available = 0, levels = {}, complete = false,
            quality = "unreliable", status = "unknown", reasons = {} }
    end
    local age = C.priceAge or 300
    return { total = unit * quantity, capital = unit * quantity, evaluated = quantity, missing = 0, available = 50,
        levels = { { unit = unit, quantity = quantity, own = 0 } }, cheapest = unit, average = unit, quality = "high",
        status = env.status(age), age = age, complete = true, exact = true, ownRemoved = 0, reasons = {}, offers = 6,
        owners = 4 }
end

-- spec: recipes (count), long (every 7th name is very long), huge (big amounts), loss (every 4th recipe loses money),
-- gap (every 9th reagent has no price), professions (count, default 3)
function C.fixture(spec)
    spec = spec or {}
    for id in pairs(recipes) do recipes[id] = nil end
    for id in pairs(prices) do prices[id] = nil end
    for id in pairs(names) do names[id] = nil end
    for id in pairs(owned) do owned[id] = nil end
    local count, pros = spec.recipes or 30, spec.professions or 3
    local learned = {}
    for p = 1, pros do learned[164 + p] = { learned = {} } end
    for index = 1, count do
        local pid = 164 + (index - 1) % pros + 1
        local product, a, b = 100000 + index, 200000 + index % 90, 300000 + index % 70
        names[product] = (spec.long and index % 7 == 0)
            and ("Ein außergewöhnlich langer Gegenstandsname für gefertigte Waren " .. index) or ("Product " .. index)
        names[a], names[b] = "Reagent A" .. a, "Reagent B" .. b
        local reagentPrice = (spec.huge and 9000000 or 500) + index % 40 * 37
        if not (spec.gap and index % 9 == 0) then prices[a] = reagentPrice end
        prices[b] = reagentPrice + 120
        local cost = (prices[a] or 0) * 3 + prices[b] * 2
        prices[product] = (spec.loss and index % 4 == 0) and math.floor(cost * 0.4) or math.floor(cost * 1.6) + 100
        recipes[index] = { kind = "item", recipeID = index, outputItemID = product, outputMin = 1, outputMax = 1,
            outputSource = "client", reagents = { [a] = 3, [b] = 2 }, professionID = pid, name = "Recipe " .. index }
        learned[pid].learned[index] = true
    end
    C.characterData = { [KEY] = { professions = learned } }
    M.forget()
    M.invalidateAll("fixture")
    B.selected = nil
    return count
end

function C.own(itemID, count) owned[itemID] = count; M.invalidateItem(itemID) end

-- the page in a host frame; the analysis runs at once
function C.build(width, height)
    local host = H.mock.frame(nil, width, height)
    host:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 8, -60)
    local page = H.mock.frame(host, width, height)
    local view = B.build(page)
    M.analyze(KEY, { synchronous = true })
    view.host = page
    view.Layout(width, height)
    H.flush()
    return view
end

return C
