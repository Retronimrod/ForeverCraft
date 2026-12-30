-- Speed and memory of the crafting profit analysis (0.1.231) on the REAL price book: 2500 recipes, 7500 items,
-- 250000 and 400000 auction entries, several characters, repeated filters and sorts; cold and cached are measured
-- separately. MOCK ONLY: plain Lua 5.1 on this machine (os.clock), no client; the numbers show the order of magnitude
-- and guard against regressions, they are not a frame-time promise for the game.
-- Usage: lua tools/test_craftprofit_perf.lua [entries=250000,400000] (from the repository root)
local env = assert(loadfile("tools/lib_cost_env.lua"))()
env.quiet = true
local addon = env.addon
for _, name in ipairs({ "Locale", "Perf", "ClientLocales", "CraftLocales", "GearLocales", "CollectionLocales", "GuideLocales",
    "PlanLocales", "ForeverDataLocales", "Prices", "Materials", "Economy", "Finance", "Assets", "PriceBook", "Costing",
    "CostCapture", "AuctionScan", "AuctionBook", "CraftProfit" }) do env.load(name) end
addon.modules.init()
local M, pb = addon.craftProfit, addon.prices.levels
local E = M.env
local fails, passes = 0, 0
local function check(label, ok, detail)
    if ok then passes = passes + 1 else fails = fails + 1; print("FAIL " .. label .. " " .. tostring(detail or "")) end
end
local function kb() collectgarbage() collectgarbage() return collectgarbage("count") end
local function timed(fn, ...)
    local started = os.clock()
    fn(...)
    return (os.clock() - started) * 1000
end

local RECIPES, ITEMS, CHARACTERS = 2500, 7500, 3
local pb = addon.prices.levels
local SCENARIOS = { { 250000, 3900 }, { 400000, 3900 }, { 250000, 7500 }, { 400000, 7500 } }
local report = {}

for _, scenario in ipairs(SCENARIOS) do
    local entries, pool = scenario[1], scenario[2]
    env.reset()
    ForeverCraftDB.auctionCutPercent = 5
    M.forget()
    M.resetStats()
    local before = kb()
    -- the market: ITEMS commodities with entries/ITEMS auction entries each, written like a full scan does it (stage and
    -- commit; the price book keeps levels for at most MAX_FULL_ITEMS items)
    local perItem = math.floor(entries / ITEMS)
    local stage = pb.newStage()
    local built = timed(function()
        for itemID = 1, ITEMS do
            env.commodity[itemID] = true
            local unit = 100 + (itemID * 37) % 5000
            for level = 1, perItem do
                local count = 1 + (level * 7) % 40
                stage.add(itemID, count, (unit + level * 3) * count, "Seller" .. level % 5)
            end
        end
        local finished
        pb.commitFull(stage, time(), {}, function() finished = true end)
        local guard = 0
        while not finished and guard < 5000 do guard = guard + 1 env.advance(1) end
    end)
    local stored = 0
    for itemID = 1, ITEMS do if addon.prices.quote(itemID, 1).complete then stored = stored + 1 end end
    local marketKB = kb() - before
    -- recipes: product and three materials from the pool; several characters share the recipes
    local recipes, learned = {}, {}
    for id = 1, RECIPES do
        recipes[id] = { id = id, professionID = 165 + id % 6, kind = "item", outputItemID = (id * 3) % pool + 1,
            outputMin = 1 + id % 3, outputMax = 1 + id % 3, outputSource = "client",
            reagents = { [(id * 5) % pool + 1] = 2, [(id * 11) % pool + 1] = 3, [(id * 17) % pool + 1] = 1 } }
    end
    local characters = {}
    for c = 1, CHARACTERS do
        local key = (c == 1 and "Me" or ("Alt" .. c)) .. "-Forever"
        local professions = {}
        for p = 165, 170 do professions[p] = { learned = {} } end
        for id = 1, RECIPES do
            if (id + c) % c == 0 or c == 1 then professions[recipes[id].professionID].learned[id] = true end
        end
        characters[key] = { professions = professions }
    end
    E.recipe = function(id) return recipes[id] end
    E.characters = function() return characters end
    E.currentKey = function() return "Me-Forever" end
    E.tradeable = function() return "yes" end
    E.itemName = function(id) return "Item " .. id end
    E.itemClass = function(id) return id % 6 end
    E.history = function() return nil end
    E.have = function(id) return id % 13 == 0 and 5 or 0 end
    addon.InTransit = function() return 0 end

    -- cold: nothing cached
    M.forget()
    M.resetStats()
    M.invalidateAll("perf")
    local base = kb()
    local cold = timed(function() M.analyze("Me-Forever", { synchronous = true }) end)
    local storeKB = kb() - base
    local diag = M.diagnosis("Me-Forever")
    check(("%d entries: every recipe analysed"):format(entries), diag.known == RECIPES, diag.known)
    if pool <= 4000 then
        check(("%d entries, %d items: the prices are really used"):format(entries, pool), diag.complete > RECIPES * 0.9,
            ("complete %d, incomplete %d"):format(diag.complete, diag.incomplete))
    else
        -- more items than the price book keeps levels for: the others are reported as incomplete, never priced at 0
        check(("%d entries, %d items: the price book keeps %d items, the rest is incomplete"):format(entries, pool, stored),
            stored <= 4000 and diag.incomplete > 0 and diag.complete > 0, ("stored %d, complete %d"):format(stored, diag.complete))
    end
    -- cached: the same analysis again
    local cached = timed(function() M.analyze("Me-Forever", { synchronous = true }) end)
    -- filter and sort, repeated: first the rows are built, then they come from the row cache
    local filters = {
        M.defaultFilter(),
        { text = "item 1", scope = "learned", tradeable = true, incomplete = true },
        { professionID = 167, scope = "learned", profitable = true, minQuality = "low" },
        { scope = "learned", craftable = true, tradeable = true, incomplete = true },
        { scope = "learned", minProfit = 10000, minRoi = 5, maxCapital = 1000000, maxAge = 7200 },
    }
    local sorts = { "profit", "roi", "name", "cost", "price", "quality", "purchase", "market" }
    local sortMs, sorts_n, rowsShown = 0, 0, 0
    for _, filter in ipairs(filters) do
        for _, sortKey in ipairs(sorts) do
            for _, desc in ipairs({ true, false }) do
                local rows
                sortMs = sortMs + timed(function() rows = M.rows("Me-Forever", filter, sortKey, desc) end)
                sorts_n, rowsShown = sorts_n + 1, rowsShown + #rows
            end
        end
    end
    local rowCache = timed(function()
        for _ = 1, 200 do M.cachedRows("Me-Forever", filters[1], "profit", true) end
    end)
    local summary = timed(function() for _ = 1, 20 do M.summary("Me-Forever", filters[1]) end end)
    -- one price changes: only the recipes that use the item are recomputed
    M.resetStats()
    M.invalidateItem(37)
    local partial = timed(function() M.analyze("Me-Forever", { synchronous = true }) end)
    local partialCalc = M.stats.calc
    -- all prices change: a full recompute (what a scan causes), sliced work is the same total
    M.resetStats()
    M.invalidateAll("scan")
    local full = timed(function() M.analyze("Me-Forever", { synchronous = true }) end)
    local longest = M.stats.longest or 0
    -- several characters
    local others = timed(function()
        for key in pairs(characters) do
            if key ~= "Me-Forever" then M.analyze(key, { synchronous = true }) end
        end
    end)
    local allKB = kb() - base
    report[#report + 1] = { entries = entries, pool = pool, stored = stored, complete = diag.complete, built = built, marketKB = marketKB, cold = cold, cached = cached,
        sortMs = sortMs / sorts_n, ops = sorts_n, rowCache = rowCache / 200, summary = summary / 20, partial = partial,
        partialCalc = partialCalc, full = full, longest = longest, storeKB = storeKB, allKB = allKB, others = others,
        shown = rowsShown / sorts_n }
    check(("%d entries: cached analysis is far cheaper than the cold one"):format(entries), cached < cold / 5,
        ("%.1f vs %.1f ms"):format(cached, cold))
    check(("%d entries: a changed item recomputes only its recipes"):format(entries), partialCalc > 0 and partialCalc < 40,
        partialCalc)
    check(("%d entries: cached rows are quick"):format(entries), rowCache / 200 < 2, rowCache / 200)
    check(("%d entries: no single calculation is slow"):format(entries), longest < 50, longest)
    check(("%d entries: the result memory stays moderate"):format(entries), storeKB < 60000, storeKB)
end

print("Mock measurement, plain Lua 5.1 (os.clock), not a client measurement:")
for _, r in ipairs(report) do
    print(("  %d entries, %d items offered (%d with levels), %d recipes, %d complete:"):format(r.entries, ITEMS, r.stored,
        RECIPES, r.complete))
    print(("    market built %.0f ms, %.0f KB | cold analysis %.0f ms (%.3f ms/recipe), longest calc %.2f ms")
        :format(r.built, r.marketKB, r.cold, r.cold / RECIPES, r.longest))
    print(("    cached analysis %.1f ms | after 1 changed item %.1f ms (%d recalculated) | full recompute %.0f ms")
        :format(r.cached, r.partial, r.partialCalc, r.full))
    print(("    filter+sort (cold rows) %.2f ms avg over %d ops, %.0f rows avg | cached rows %.4f ms | summary %.2f ms")
        :format(r.sortMs, r.ops, r.shown, r.rowCache, r.summary))
    print(("    memory of the results: %.0f KB for 1 character, %.0f KB for %d characters | other characters %.0f ms")
        :format(r.storeKB, r.allKB, CHARACTERS, r.others))
end
print(("%d checks passed, %d failed"):format(passes, fails))
if fails > 0 then os.exit(1) end
print("ALL OK (" .. passes .. " checks)")
