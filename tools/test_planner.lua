-- Tests for ForeverCraft/Planner.lua: controlled synthetic recipes, then real data with
-- invented test prices (never real market prices). Usage: lua tools/test_planner.lua
local fails = 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

time = os.time
Enum = { CraftingReagentType = { Basic = 1 } }
C_Item = {}
local function loadInto(addon, name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end

-- Synthetic world -------------------------------------------------------------------------
-- id = { yellow, green, gray, required, output, count, reagents, spec, source }
local function world(recipes)
    local addon = {}
    local ids, producing = {}, {}
    for id in pairs(recipes) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local r = recipes[id]
        if r.out then producing[r.out] = producing[r.out] or {}; table.insert(producing[r.out], id) end
    end
    local function record(id)
        local r = recipes[id]
        return { id = id, professionID = r.prof or 197, requiredSkill = r.req, requiredSkillVerified = r.req and true,
            outputItemID = r.out, outputMin = r.count, reagents = r.reagents, specialization = r.spec }
    end
    addon.recipeBook = {
        byProfession = function(p) local t = {} for _, id in ipairs(ids) do if (recipes[id].prof or 197) == p then t[#t + 1] = id end end return t end,
        summary = record, get = record,
        producing = function(item) return producing[item] or {} end,
        sources = function(id) return recipes[id].sources end,
        rankStatus = function(_, _, cap, level)
            local nextCap = ({ [75] = 150, [150] = 225 })[cap]
            if not nextCap then return {} end
            local need = ({ [150] = 10, [225] = 20 })[nextCap]
            return { next = { cap = nextCap, requiresSkill = cap - 25, requiresLevel = need }, meetsLevel = level and level >= need }
        end,
        onChange = function() end,
    }
    addon.GetSkillThresholds = function(p) local r = recipes[p.recipeID]; return r.y, r.g, r.gray end
    addon.GetEstimatedSkillChance = function(p, skill)
        local r = recipes[p.recipeID]
        if skill >= r.gray then return 0 end
        if skill < r.y then return 1 end
        return (r.gray - skill) / (r.gray - r.y)
    end
    addon.NetAuctionValue = function(v) return math.floor(v * 0.95) end
    loadInto(addon, "Planner")
    local p = addon.planner
    local data = { price = {}, vendor = {}, sell = {}, bags = {}, bank = {}, learned = {}, cooldown = {} }
    p.env.price = function(id) if data.price[id] then return data.price[id], "Test" end end
    p.env.vendorBuy = function(id) return data.vendor[id] end
    p.env.vendorSell = function(id) return data.sell[id] end
    p.env.stock = function(id) return data.bags[id] or 0, data.bank[id] or 0, 0 end
    p.env.status = function(id) return data.learned[id] and "learned" or "unknown" end
    p.env.cooldown = function(id) return data.cooldown[id] end
    return p, data, addon
end

local function request(skill, target, extra)
    local r = { profession = 197, skill = skill, cap = 75, target = target, strategy = "cost", excluded = {},
        options = {}, character = { key = "me", level = 60, faction = "Horde" } }
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end
local function crafts(result)
    local t = {}
    for _, s in ipairs(result.steps) do if s.type == "craft" then t[#t + 1] = s end end
    return t
end

local CLOTH, BOLT, BAG, THREAD, ORE = 1, 2, 3, 4, 5
local basic = {
    [10] = { y = 1, g = 2, gray = 3, req = 1, out = 100, count = 1, reagents = { [ORE] = 1 } },  -- grey from 3
    [11] = { y = 20, g = 25, gray = 30, req = 1, out = 101, count = 1, reagents = { [CLOTH] = 2 } }, -- orange
    [12] = { y = 5, g = 15, gray = 25, req = 1, out = 102, count = 1, reagents = { [THREAD] = 1 } }, -- yellow/green
}
local p, d = world(basic)
d.learned = { [10] = true, [11] = true, [12] = true }
d.price = { [CLOTH] = 100, [THREAD] = 100, [ORE] = 1 }
local r = p.calculate(request(10, 15))
check("complete route", r.status, "complete")
check("cheaper yellow recipe chosen", crafts(r)[1].recipeID, 12)
check("grey recipe never levels", crafts(r)[1].recipeID ~= 10, true)
check("expected crafts above points", crafts(r)[1].expectedCrafts > 5, true)
r = p.calculate(request(10, 15, { strategy = "crafts" }))
check("fewer crafts prefers orange", crafts(r)[1].recipeID, 11)
check("orange needs one craft per point", crafts(r)[1].crafts, 5)
d.price[CLOTH] = 10
check("price change switches recipe", crafts(p.calculate(request(10, 15)))[1].recipeID, 11)
d.price[CLOTH] = 100

-- worked example: cost 20, sell 5, chance 50 % -> 30 per point
local ex, e = world({ [20] = { y = 1, g = 10, gray = 21, req = 1, out = 200, count = 1, reagents = { [ORE] = 1 } } })
e.learned, e.price, e.sell = { [20] = true }, { [ORE] = 20 }, { [200] = 5 }
r = ex.calculate(request(11, 12))
check("chance 50 %", crafts(r)[1].chanceStart, 0.5)
check("net cost per point", r.costs.netCost, 30)

-- own materials
d.bags[CLOTH] = 100
r = p.calculate(request(10, 15, { strategy = "own" }))
check("own materials preferred", crafts(r)[1].recipeID, 11)
check("no extra gold", r.costs.additionalGold, 0)
check("own material keeps value", r.costs.ownMaterialValue, 1000)
d.bags, d.bank = {}, { [THREAD] = 100 }
r = p.calculate(request(10, 15))
check("bank not counted as usable", r.costs.additionalGold > 0, true)
check("bank shown separately", r.costs.bankMaterialValue, r.costs.additionalGold)
d.bank, d.bags = {}, { [THREAD] = 6 }
r = p.calculate(request(10, 20, { excluded = { [11] = true } }))
local used = 0
for _, s in ipairs(crafts(r)) do for _, line in pairs(s.materials) do used = used + line.fromBags end end
check("stock assigned only once", used, 6)
check("excluded recipe not used", crafts(r)[1].recipeID, 12)
d.bags = {}

-- intermediates: bolts first, then bags consuming them; no double revenue
local tail = {
    [30] = { y = 8, g = 10, gray = 12, req = 1, out = BOLT, count = 1, reagents = { [CLOTH] = 2 } },
    [31] = { y = 20, g = 25, gray = 30, req = 10, out = BAG, count = 1, reagents = { [BOLT] = 2 } },
    [32] = { y = 8, g = 10, gray = 12, req = 1, out = 300, count = 1, reagents = { [ORE] = 1 } },
}
p, d = world(tail)
d.learned = { [30] = true, [31] = true, [32] = true }
d.price, d.sell = { [CLOTH] = 10, [ORE] = 18, [BOLT] = 100 }, { [BOLT] = 5, [BAG] = 7 }
r = p.calculate(request(1, 14))
local list = crafts(r)
check("intermediate made as levelling step", list[1].recipeID, 30)
check("later step consumes route bolts", (list[#list].reused[BOLT] or 0) > 0, true)
local bolts = r.leftovers[BOLT] and r.leftovers[BOLT].quantity or 0
local made, consumed = 0, 0
for _, s in ipairs(list) do
    if s.recipeID == 30 then made = made + s.crafts end
    for _, i in ipairs(s.intermediates) do made = made + i.crafts end
    if s.recipeID == 31 then consumed = consumed + 2 * s.crafts end
end
check("consumed intermediates are not sold", bolts, math.max(0, made - consumed))
check("craft cheaper than buying", r.missing[BOLT], nil)

-- multi level dependency, output quantities and cycles
local deep = {
    [40] = { prof = 186, y = 1, g = 2, gray = 3, req = 1, out = 401, count = 2, reagents = { [ORE] = 1 } },
    [41] = { prof = 186, y = 1, g = 2, gray = 3, req = 1, out = 402, count = 1, reagents = { [401] = 3 } },
    [42] = { y = 30, g = 40, gray = 50, req = 1, out = 403, count = 1, reagents = { [402] = 1 } },
    [43] = { prof = 186, y = 1, g = 2, gray = 3, req = 1, out = ORE, count = 1, reagents = { [402] = 1 } },
}
p, d = world(deep)
d.learned = { [40] = true, [41] = true, [42] = true, [43] = true }
d.price = { [ORE] = 10 }
r = p.calculate(request(10, 11))
check("multi level route despite cycle", r.status, "complete")
check("ore for 3 parts at 2 per craft", r.missing[ORE], 2)
check("sub crafts listed", #crafts(r)[1].intermediates, 2)
check("surplus part stays leftover", r.leftovers[401].quantity, 1)

-- missing data
p, d = world(basic)
d.learned = { [11] = true, [12] = true }
r = p.calculate(request(10, 15))
check("missing prices: no route", r.status, "none")
check("missing price is the reason", r.stopReason.rejected.priceMissing, 2)
d.price = { [THREAD] = 100 }
r = p.calculate(request(10, 28))
check("partial route", r.status, "partial")
check("partial reach", r.reachableSkill, 25)
check("partial reason", r.stopReason.rejected.priceMissing, 1)

-- unlearned recipes, specialization, cooldown
local gated = {
    [50] = { y = 30, g = 40, gray = 50, req = 5, out = 500, count = 1, reagents = { [ORE] = 1 }, sources = { { kind = "trainer", verified = false, npcs = {} } } },
    [51] = { y = 30, g = 40, gray = 50, req = 5, out = 501, count = 1, reagents = { [ORE] = 9 }, sources = { { kind = "vendor", verified = true, npcs = { { id = 1, faction = "Horde", cost = { { copper = 300 } } } } } } },
    [52] = { y = 30, g = 40, gray = 50, req = 1, out = 502, count = 1, reagents = { [ORE] = 1 }, spec = 999 },
    [53] = { y = 30, g = 40, gray = 50, req = 1, out = 503, count = 1, reagents = { [ORE] = 1 } },
}
p, d = world(gated)
d.price, d.learned, d.cooldown = { [ORE] = 10 }, { [53] = true }, { [53] = 3600 }
r = p.calculate(request(10, 12))
check("only acquirable recipe used", crafts(r)[1].recipeID, 51)
check("recipe step with cost", r.steps[1].type == "recipe" and r.steps[1].cost, 300)
check("route executable", r.executable, true)
check("recipe cost in gold", r.costs.recipeCost, 300)
r = p.calculate(request(10, 12, { excluded = { [51] = true } }))
check("unknown acquisition blocks", r.status, "none")
check("reason acquisition", r.stopReason.rejected.acquisitionUnknown, 1)
check("reason specialization", r.stopReason.rejected.specialization, 1)
check("reason cooldown", r.stopReason.rejected.cooldown, 1)
r = p.calculate(request(10, 12, { excluded = { [51] = true }, options = { allowUnconfirmed = true } }))
check("tentative route on request", r.status, "complete")
check("tentative is not executable", r.executable, false)
r = p.calculate(request(10, 12, { character = { key = "me", level = 60, faction = "Alliance" } }))
check("other faction vendor unusable", r.status, "none")

-- suspected cooldown recipes
p, d = world({ [18560] = { y = 30, g = 40, gray = 50, req = 1, out = 700, count = 1, reagents = { [ORE] = 1 } } })
d.learned, d.price = { [18560] = true }, { [ORE] = 1 }
check("suspected cooldown left out", p.calculate(request(10, 12)).stopReason.rejected.suspectedCooldown, 1)
check("allowed on request", p.calculate(request(10, 12, { options = { allowSuspectedCooldowns = true } })).status, "complete")

-- ranks
p, d = world({ [60] = { y = 200, g = 220, gray = 240, req = 1, out = 600, count = 1, reagents = { [ORE] = 1 } } })
d.learned, d.price = { [60] = true }, { [ORE] = 1 }
r = p.calculate(request(70, 80))
local rank
for _, s in ipairs(r.steps) do if s.type == "rank" then rank = s end end
check("rank step at cap", rank and rank.atSkill, 75)
check("trainer cost unknown", r.costs.trainerCost == nil and r.costs.complete == false, true)
r = p.calculate(request(70, 80, { character = { key = "me", level = 5 } }))
check("level limit stops at cap", r.reachableSkill, 75)
check("level reason", r.stopReason.code, "levelTooLow")
r = p.calculate(request(70, 300))
check("unknown further rank", r.stopReason.code, "rankUnknown")
check("alternatives listed", type(crafts(r)[1].alternatives), "table")

-- coroutine runner: cache, cancel
local queue = {}
C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
local function drain() while #queue > 0 do table.remove(queue, 1)() end end
local first, second
p.start(request(10, 20), function(res) first = res end)
p.start(request(10, 30), function(res) second = res end)
drain()
check("older calculation cancelled", first, nil)
check("newest calculation delivered", second.targetSkill, 30)
local again
p.start(request(10, 30), function(res) again = res end)
check("identical request cached", again, second)
p.invalidate()
again = nil
p.start(request(10, 30), function(res) again = res end)
check("invalidate drops cache", again, nil)
drain()

-- Real data with invented prices ------------------------------------------------------------
local addon = {}
C_TradeSkillUI = nil
for _, name in ipairs({ "Materials", "SkillThresholdData", "RecipeSnapshot", "SkillScale", "ProfessionGuideData", "RecipeBook", "Planner" }) do loadInto(addon, name) end
local planner = addon.planner
-- Invented, deterministic test prices in copper.
planner.env.price = function(id) return 40 + (id * 37) % 900, "Testpreis" end
planner.env.vendorBuy = function() end
planner.env.vendorSell = function(id) return 10 + (id * 13) % 120 end
planner.env.stock = function() return 0, 0, 0 end
planner.env.cooldown = function() end
local function money(v) return ("%dg %ds %dc"):format(math.floor(v / 10000), math.floor(v / 100) % 100, math.floor(v) % 100) end

for _, mode in ipairs({ "known-requirement recipes learned", "nothing learned" }) do
    planner.env.status = function(id)
        if mode ~= "known-requirement recipes learned" then return "unknown" end
        local record = addon.recipeBook.get(id)
        return record.requiredSkill and record.requiredSkillVerified and "learned" or "unknown"
    end
    print("\n== Beispielrouten (erfundene Testpreise), " .. mode)
    for _, example in ipairs({ { 197, "Schneiderei" }, { 164, "Schmiedekunst" }, { 171, "Alchemie" }, { 333, "Verzauberkunst" } }) do
        for _, strategy in ipairs({ "cost", "crafts" }) do
            local start = os.clock()
            local res = planner.calculate({ profession = example[1], skill = 1, cap = 75, target = 300, strategy = strategy,
                excluded = {}, options = {}, character = { key = "me", level = 60, faction = "Alliance" } })
            local ms = (os.clock() - start) * 1000
            local n = #crafts(res)
            print(("%-15s %-6s %-8s bis %3d  Schritte %2d  Herstellungen %5s  Material %s  Erloes %s  netto %s  %.0f ms%s"):format(
                example[2], strategy, res.status, res.reachableSkill, n, tostring(res.totalCrafts or "-"),
                res.costs and money(res.costs.materialValue) or "-", res.costs and money(res.costs.revenue) or "-",
                res.costs and money(res.costs.netCost) or "-", ms, res.stopReason and ("  Ende: " .. res.stopReason.code) or ""))
            if mode == "known-requirement recipes learned" then
                check(example[2] .. " " .. strategy .. " reaches 300", res.reachableSkill, 300)
                local contiguous, at, grey = true, 1, false
                for _, s in ipairs(crafts(res)) do
                    contiguous = contiguous and s.fromSkill == at; at = s.toSkill
                    local _, _, g = addon.GetSkillThresholds({ recipeID = s.recipeID })
                    grey = grey or s.toSkill > g
                end
                check(example[2] .. " " .. strategy .. " contiguous, never grey", contiguous and not grey, true)
                check(example[2] .. " " .. strategy .. " within 3 s", ms < 3000, true)
            end
        end
    end
end

-- frame budget of the asynchronous runner on the largest profession
planner.env.status = function() return "learned" end
queue = {}
local slices, worst, done = 0, 0, nil
planner.start({ profession = 165, skill = 1, cap = 75, target = 300, strategy = "cost", excluded = {}, options = {},
    character = { key = "me", level = 60 } }, function(res) done = res end)
while #queue > 0 do
    local fn = table.remove(queue, 1)
    local t = os.clock(); fn(); local ms = (os.clock() - t) * 1000
    slices, worst = slices + 1, math.max(worst, ms)
end
print(("\nLederverarbeitung asynchron: %d Frames, laengster %.0f ms, Status %s"):format(slices, worst, done and done.status or "?"))
check("async completes", done and done.reachableSkill, 300)

-- Ties: each strategy has its own second and third criterion ----------------------------
do
    local function pick(recipes, prices, bags, strategy)
        local p, data = world(recipes)
        data.price, data.bags = prices, bags or {}
        for id in pairs(recipes) do data.learned[id] = true end
        local result = p.calculate(request(10, 15, { strategy = strategy }))
        local s = crafts(result)[1]
        return s and s.recipeID, result
    end
    local function r(reagents, yellow, gray) return { y = yellow or 20, g = 25, gray = gray or 30, req = 1,
        reagents = reagents } end
    -- same net cost and crafts, but one uses owned material: less gold decides
    local recipes = { [20] = r({ [1] = 1 }), [21] = r({ [2] = 1 }) }
    for _, strategy in ipairs({ "cost", "crafts", "own" }) do
        check(strategy .. ": equal cost and crafts, less gold wins", (pick(recipes, { [1] = 10, [2] = 10 },
            { [2] = 50 }, strategy)), 21)
    end
    -- same net cost and gold, fewer crafts decides: 31 always gives skill, 30 only sometimes
    recipes = { [30] = r({ [1] = 1 }, 5, 20), [31] = r({ [2] = 1 }, 20, 30) }
    local free = { [1] = 0.0001, [2] = 0.0001 }
    for _, strategy in ipairs({ "cost", "crafts", "own" }) do
        check(strategy .. ": equal costs, fewer crafts wins", (pick(recipes, free, {}, strategy)), 31)
    end
    -- same crafts: net cost before gold for "crafts", gold before net cost for "own"
    recipes = { [40] = r({ [1] = 1 }), [41] = r({ [2] = 1 }) }
    check("crafts: net cost before gold", (pick(recipes, { [1] = 10, [2] = 30 }, { [2] = 50 }, "crafts")), 40)
    check("own: gold before net cost", (pick(recipes, { [1] = 10, [2] = 30 }, { [2] = 50 }, "own")), 41)
    check("cost: net cost before gold", (pick(recipes, { [1] = 10, [2] = 30 }, { [2] = 50 }, "cost")), 40)
    -- a missing price is never a cheap route
    local chosen, result = pick(recipes, { [1] = 10 }, {}, "own")
    check("own: unpriced material is not zero gold", chosen == 40 and result.costs.additionalGold > 0, true)
end

-- Skill points from intermediates ------------------------------------------------------------
do
    -- 50 makes item 500 (still orange up to 30); 51 uses two of them
    local recipes = {
        [50] = { y = 30, g = 35, gray = 40, req = 1, out = 500, count = 1, reagents = { [ORE] = 1 } },
        [51] = { y = 30, g = 35, gray = 40, req = 1, out = 501, count = 1, reagents = { [500] = 2 } },
    }
    local function run(bags, price500)
        local p, data = world(recipes)
        data.price, data.bags = { [ORE] = 10, [500] = price500 }, bags or {}
        data.learned = { [50] = true, [51] = true }
        local result = p.calculate(request(10, 16, { excluded = { [50] = true } }))
        return result, crafts(result)[1]
    end
    -- excluding 50 also excludes it as an intermediate: bought, no points
    local result, step = run(nil, 10)
    check("bought intermediates give no points", step.crafts, 6)
    local p, data = world(recipes)
    data.price, data.learned = { [ORE] = 10, [500] = 500 }, { [50] = true, [51] = true }
    result = p.calculate(request(10, 16))
    local total = 0
    for _, s in ipairs(crafts(result)) do total = total + s.expectedCrafts end
    check("crafted intermediates count their points", total < 6, true)
    local noted
    for _, w in ipairs(result.warnings) do noted = noted or w.code == "intermediateSkill" end
    local used
    for _, s in ipairs(crafts(result)) do used = used or #s.intermediates > 0 end
    check("noted when used", not used or noted == true, true)
    data.bags = { [500] = 100 }
    p.invalidate()
    result = p.calculate(request(10, 16, { excluded = {} }))
    for _, s in ipairs(crafts(result)) do
        if s.recipeID == 51 then check("owned intermediates give no points", s.crafts, s.toSkill - s.fromSkill) end
    end
end

-- the route is chosen by the vendor result, not by possible auction sales -------------------------
do
    local q, data = world({
        [60] = { y = 20, g = 25, gray = 30, req = 1, out = 600, count = 1, reagents = { [1] = 1 } },
        [61] = { y = 20, g = 25, gray = 30, req = 1, out = 601, count = 1, reagents = { [1] = 1 } },
    })
    data.learned = { [60] = true, [61] = true }
    data.price = { [1] = 100, [600] = 100000, [601] = 1 }
    data.sell = { [600] = 5, [601] = 60 }
    local result = q.calculate(request(10, 15, { options = { auctionRevenue = true, disenchantRevenue = true } }))
    check("the better vendor product wins over auction gold", crafts(result)[1].recipeID, 61)
    check("its revenue is the vendor's", result.costs.revenue, 60 * crafts(result)[1].crafts)
    q.env.tradeable = function() return false end
    q.invalidate()
    result = q.calculate(request(10, 15))
    check("bound products have no auction scenario", result.costs.sales.auction.used, 0)
end

-- price sources of the totals: crafting cheaper than the vendor ---------------------------------
do
    local CLOTH_, BOLT_ = 1, 2
    local q, data, addon = world({
        [30] = { y = 20, g = 25, gray = 30, req = 1, out = 300, count = 1, reagents = { [BOLT_] = 1 } },
        [31] = { y = 1, g = 2, gray = 3, req = 1, out = BOLT_, count = 1, reagents = { [CLOTH_] = 2 } },
    })
    GetLocale = function() return "deDE" end
    date = os.date
    for _, name in ipairs({ "Locale", "GuideLocales", "PlanLocales", "GuideModel" }) do loadInto(addon, name) end
    data.learned = { [30] = true, [31] = true }
    local function run(prices, vendor, bags)
        data.price, data.vendor, data.bags = prices, vendor, bags or {}
        ForeverCraftDB = { vendorPrices = {} }
        for id, price in pairs(vendor) do ForeverCraftDB.vendorPrices[id] = { price = price } end
        q.invalidate()
        local result = q.calculate(request(10, 12))
        local names = {}
        for name in pairs(result.priceSources) do names[#names + 1] = name end
        table.sort(names)
        return table.concat(names, ","), addon.guide.footer(result)[1]
    end
    local used, line = run({ [CLOTH_] = 10 }, { [BOLT_] = 100 })
    check("crafting beats the vendor: only the auction counts", used, "Test")
    check("crafting beats the vendor: the footer does not say vendor", line, "Preisquelle: Test")
    used, line = run({}, { [BOLT_] = 100, [CLOTH_] = 10 })
    check("vendor reagents of a crafted material count", used, "vendor")
    check("vendor reagents of a crafted material: footer", line, "Preisquelle: H\195\164ndler")
    local notes = table.concat(addon.guide.notes(q.calculate(request(10, 12))), "|")
    check("no auction note for a vendor only route", notes:find(addon.GetText().gdWarn_noQuantityPrices, 1, true), nil)
    used = run({ [BOLT_] = 5 }, { [BOLT_] = 100, [CLOTH_] = 500 })
    check("discarded vendor prices do not count", used, "Test")
    used = run({}, { [BOLT_] = 100, [CLOTH_] = 10 }, { [BOLT_] = 50 })
    check("own stock valued by crafting names its reagents' source", used, "vendor")
    used = run({ [CLOTH_] = 900 }, { [BOLT_] = 100 })
    check("a discarded auction price does not count either", used, "vendor")
end

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("\nALL OK")
