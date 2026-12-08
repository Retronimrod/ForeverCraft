-- ForeverData integration: absent, unsupported and broken library, synthetic edge cases, both
-- real local data builds (skipped if ../ForeverData/dist is missing) and the alchemy case
-- 134-150. Market prices are invented test values.
-- Usage: lua tools/test_foreverdata.lua   (from the repository root)
local fails = 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

time, date = os.time, os.date
Enum = { CraftingReagentType = { Basic = 1 } }
C_Item = { GetItemCount = function() return 0 end, GetItemInfo = function() end }
GetLocale = function() return "deDE" end
UnitFactionGroup = function() return "Horde" end

local function newAddon()
    local addon = { strings = { enUS = {}, deDE = {} } }
    addon.GetText = function() return addon.strings.deDE end
    local function load(name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end
    for _, name in ipairs({ "CollectionLocales", "GuideLocales", "ForeverDataLocales", "Materials",
        "SkillThresholdData", "RecipeSnapshot", "SkillScale", "ProfessionGuideData", "ForeverDataBridge",
        "RecipeBook", "Collection", "Planner", "GuideModel" }) do load(name) end
    addon.GetLoadedItemName = function(id) return "Item " .. id end
    addon.inventory = { currentKey = function() return "me" end,
        db = function() return { characters = { me = { faction = "Horde", level = 30, professions = {} } } } end,
        stock = function() return 0, 0, 0 end }
    return addon
end

local market = { [6359] = 40, [3371] = 4, [785] = 120, [3355] = 90, [3393] = 5500 }
local function setup(addon, bags, learnedSet)
    local p = addon.planner
    p.env.price = function(id) if market[id] then return market[id], "Testpreis" end return 5000, "Testpreis" end
    p.env.vendorSell = function(id) return id == 6371 and 40 or id == 3384 and 150 or 20 end
    p.env.stock = function(id) return bags[id] or 0, 0, 0 end
    p.env.cooldown = function() end
    p.env.status = function(id) return learnedSet[id] and "learned" or "unlearned" end
end
local function request(faction, extra)
    local r = { profession = 171, skill = 134, cap = 150, target = 150, strategy = "cost", excluded = {},
        options = {}, character = { key = "me", level = 30, faction = faction } }
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end
-- the recipe item is not offered on the market: only its other sources count
local function unsold(addon, itemID)
    local price = addon.planner.env.price
    addon.planner.env.price = function(id) if id ~= itemID then return price(id) end end
end
local function calc(addon, faction, extra) addon.planner.invalidate(); return addon.planner.calculate(request(faction, extra)) end
local function uses(result, id)
    for _, s in ipairs(result.steps) do if s.type == "craft" and s.recipeID == id then return s end end
end
local function step(result, kind)
    for _, s in ipairs(result.steps) do if s.type == kind then return s end end
end
local function rejected(result, id)
    for _, entry in ipairs(result.rejected or {}) do if entry.id == id then return entry.reason end end
end
local bags = { [6359] = 40, [3371] = 32, [785] = 60, [3355] = 20 }

-- 1. library absent, unsupported, broken ------------------------------------------------------
ForeverData = nil
local addon = newAddon()
setup(addon, bags, {})
local data, book = addon.foreverData, addon.recipeBook
check("absent: status", data.status(), "missing")
check("absent: no trainers", data.trainers(7837), nil)
check("absent: recipe still known", book.get(7837) ~= nil, true)
check("absent: route calculates", calc(addon, "Horde").steps ~= nil, true)
check("absent: diagnosis works", #addon.guide.diagnose("7837") > 3, true)

ForeverData = { GetAPI = function() return nil, "unsupported api version" end }
data.reset()
check("unsupported API version", data.status(), "unsupported")
check("unsupported: no data, no error", data.vendorUnitPrice(3371, "Horde"), nil)

local function explode() error("broken") end
ForeverData = { GetAPI = function() return { GetTrainerOffers = explode, GetRecipe = explode, GetNPC = explode,
    GetProfessions = explode, GetVendorOffers = explode } end }
addon = newAddon()
setup(addon, bags, {})
check("broken library: recipe still works", addon.recipeBook.get(7837).reagents[6359], 2)
check("broken library: route works", calc(addon, "Horde").steps ~= nil, true)

-- 2. synthetic edge cases ---------------------------------------------------------------------
local npcs = { [1] = { faction = "Horde" }, [2] = { faction = "Alliance" }, [3] = {}, [4] = { faction = "Neutral" } }
local trainers, vendors, recipes = {}, {}, {}
local function offer(npc, copper, status, extra)
    local o = { npcID = npc, status = status or "current", requiredSkill = 130, copper = copper or {}, discounted = {} }
    for k, v in pairs(extra or {}) do o[k] = v end
    return o
end
local function sale(npc, amount, extra)
    local o = { npcID = npc, status = "current", stack = 5, limited = false,
        costs = { { standing = 5, kind = "copper", amount = amount }, { standing = 6, kind = "copper", amount = 1 } } }
    for k, v in pairs(extra or {}) do o[k] = v end
    return o
end
ForeverData = { GetAPI = function(version)
    if version ~= 1 then return end
    return {
        GetMeta = function() return { dataVersion = "test", apiVersion = 1, profile = "release" } end,
        GetProfessions = function() return {} end, GetProfessionRecipes = function() return {} end,
        GetRecipe = function(id) return recipes[id] end, GetRecipeSources = function() end,
        GetNPC = function(id) return npcs[id] end, GetProfessionRanks = function() end,
        GetTrainerOffers = function(id) return trainers[id] or {} end,
        GetVendorOffers = function(id) return vendors[id] or {} end,
    }
end }
local function scenario(list)
    trainers[7837] = list
    local a = newAddon()
    setup(a, bags, {})
    return a
end
addon = scenario({ offer(2, { [5] = 100 }) })
local r = calc(addon, "Horde")
check("other faction trainer is no source", uses(r, 7837) == nil and r.conditional == nil
    or uses(r, 7837) == nil and uses(r.conditional.result, 7837) == nil, true)
check("other faction: reason", rejected(r, 7837), "otherFaction")
r = calc(addon, "Alliance")
check("observed base price is only an estimate", uses(r, 7837), nil)
local c = r.conditional
check("estimate leads to a conditional route", c and uses(c.result, 7837) ~= nil, true)
check("estimate is named", c.estimate, 100)
check("estimate is not charged as known", c.result.costs.recipeCost == 0 and c.result.costs.complete == false, true)
check("break even from the real route costs", c.breakEven, math.floor(r.costs.netCost - c.result.costs.netCost + 0.5)
    == math.floor(c.breakEven + 0.5) and c.breakEven or -1)
local title, detail = addon.guide.conditionalLines(c)
check("guide shows limit and estimate", detail:find("100", 1, true) ~= nil and title ~= "", true)
r = calc(addon, "Alliance", { options = { allowUnconfirmed = true } })
check("allowed unconfirmed: estimate charged once and marked", uses(r, 7837) ~= nil and r.costs.recipeCost == 100
    and step(r, "recipe").acquisition.estimated and r.executable == false, true)
for label, case in pairs({
    ["unknown faction is not neutral"] = offer(3, { [5] = 100 }),
    ["historical price is no cost"] = offer(1, { [5] = 100 }, "stale"),
    ["other reputation is no cost"] = offer(1, { [7] = 90 }),
    ["discount talent price is no cost"] = offer(1, {}, "current", { discounted = { ["2"] = { [5] = 80 } } }),
    ["unknown price is not free"] = offer(1, {}),
}) do
    addon = scenario({ case })
    r = calc(addon, "Horde")
    check(label .. ": not in confirmed route", uses(r, 7837), nil)
    check(label .. ": conditional with open cost", r.conditional ~= nil and uses(r.conditional.result, 7837) ~= nil
        and r.conditional.result.costs.complete == false and step(r.conditional.result, "recipe").cost == nil, true)
end
addon = scenario({ offer(4, { [4] = 100 }) })
r = calc(addon, "Horde")
check("neutral trainer usable", r.conditional and uses(r.conditional.result, 7837) ~= nil, true)
addon = scenario({ offer(1, { [5] = 100 }, "current", { requiredLevel = 60 }) })
check("level requirement of observed trainer", rejected(calc(addon, "Horde"), 7837), "levelTooLow")
-- the player's own trainer visit: a known price for this character, an estimate for others
addon = scenario({ offer(1, { [5] = 10 }) })
ForeverCraftDB = {}
local revision = addon.planner.revision()
addon.recipeBook.onChange(addon.planner.invalidate)
IsTradeskillTrainer, GetNumTrainerServices = function() return true end, function() return 1 end
C_TooltipInfo = { GetTrainerService = function() return { id = 7837 } end }
GetTrainerServiceInfo, GetTrainerServiceCost = function() return "x" end, function() return 700 end
UnitName = function() return "Mein Lehrer" end
UnitGUID = function(unit) if unit == "npc" then return "Creature-0-1-2-3-1-000000AAAA" end end
addon.recipeBook.recordTrainer()
check("visit updates routes", addon.planner.revision() > revision, true)
r = addon.planner.calculate(request("Horde"))
check("own trainer price is a cost", uses(r, 7837) ~= nil and r.costs.recipeCost == 700 and r.executable, true)
check("npc name from the visit", addon.foreverData.place({ npcID = 1 }), "Mein Lehrer")
ForeverCraftDB.npcNames[1].locale = "frFR"
check("npc name of another language not used", addon.foreverData.place({ npcID = 1 }) ~= "Mein Lehrer", true)
ForeverCraftDB.trainerRecipes[7837].character = "someone else"
addon.recipeBook.invalidate()
r = calc(addon, "Horde")
check("another character's price is no cost", uses(r, 7837), nil)
check("another character's price is an estimate", r.conditional and r.conditional.estimate, 10)
UnitGUID = function() return "Player-1-2" end
check("players are not recorded as npcs", addon.recipeBook.recordNPC(), nil)
IsTradeskillTrainer, GetNumTrainerServices, C_TooltipInfo, GetTrainerServiceInfo, GetTrainerServiceCost = nil
UnitName, UnitGUID, ForeverCraftDB = nil

-- field priority: client > well founded ForeverData > bundled > library; unknown never hides
local function row(status, build, extraFields)
    local value = { status = status, dataBuild = build, flags = {}, reagents = { [6359] = 9 }, yellow = 151,
        green = 161, gray = 171, outputItemID = 6371 }
    for k, v in pairs(extraFields or {}) do value[k] = v end
    return value
end
local function priority(value)
    recipes[7837] = value
    local a = scenario({})
    local rec = a.recipeBook.get(7837)
    return rec.reagents[6359], rec.reagentSource, rec.gray, rec.thresholdSource, rec
end
local quantity, from, gray, tiers = priority(row("current", 71139))
check("current ForeverData materials win", quantity == 9 and from == "foreverdata", true)
check("current ForeverData thresholds win", gray == 171 and tiers == "foreverdata", true)
quantity, from = priority(row("unverified", 70938))
check("same build: ForeverData before bundled data", from, "foreverdata")
quantity, from, gray, tiers = priority(row("unverified", 70205))
check("older unconfirmed values do not override", quantity == 2 and from == "snapshot" and tiers == "snapshot", true)
quantity, from = priority(row("stale", 71139))
check("historical values do not override", from, "snapshot")
local rec = select(5, priority({ status = "current", dataBuild = 71139, flags = {} }))
check("unknown never hides known", rec.reagents[6359] == 2 and rec.gray == 170, true)
-- a recipe whose requirement the bundled data knows
local known, need
do
    local a = scenario({})
    for id, row in pairs(a.recipeSnapshot.professions[171]) do
        if row.s and (not known or id < known) then known, need = id, row.s end
    end
end
local function requirementOf(value)
    recipes[known] = value
    local result = scenario({}).recipeBook.get(known)
    recipes[known] = nil
    return result
end
check("unknown requirement keeps the known one", requirementOf({ status = "current", flags = {} }).requiredSkill, need)
check("unconfirmed requirement does not replace the bundled one", requirementOf({ status = "unverified",
    dataBuild = 70938, requiredSkill = need - 1, flags = {}, origin = {} }).requiredSkill, need)
rec = requirementOf({ status = "unverified", dataBuild = 70938, requiredSkill = need + 1, flags = {},
    origin = { requiredSkill = { source = "eglink" } } })
check("trainer backed requirement wins", rec.requiredSkill == need + 1 and rec.requirementSource, "foreverdata")
rec = requirementOf({ status = "stale", dataBuild = 71139, requiredSkill = need - 1, flags = {} })
check("historical requirement does not replace the bundled one", rec.requiredSkill, need)
LibStub = function() return { IsReady = function() return true end, GetMeta = function() return "x", "Forever" end,
    GetProfessions = function() return { 171 } end,
    GetRecipes = function() return { [7837] = { reagents = { [6359] = 5 }, difficulty = { 1, 140, 150, 160 } } } end } end
recipes[7837] = nil
rec = scenario({}).recipeBook.get(7837)
check("bundled data before the optional library", rec.reagents[6359] == 2 and rec.gray == 170, true)
LibStub = nil

-- output quantities seen while the profession was open
addon = scenario({})
ForeverCraftDB = {}
GetBuildInfo = function() return "1.60.1", "71139" end
addon.recipeBook.recordFacts(7837, { quantityMin = 0 })
check("no default quantity stored", ForeverCraftDB.recipeFacts, nil)
addon.recipeBook.recordFacts(7837, { quantityMin = 2, quantityMax = 3 })
rec = addon.recipeBook.get(7837)
check("saved client quantity used", rec.outputMin == 2 and rec.outputMax == 3 and rec.outputSource, "clientSaved")
GetBuildInfo = function() return "1.60.2", "72000" end
addon.recipeBook.invalidate()
check("quantity of another build ignored", addon.recipeBook.get(7837).outputMin, nil)
addon.recipeBook.recordFacts(7837, {}, 120)
check("seen cooldown recorded", addon.recipeBook.get(7837).cooldownSeen, true)
GetBuildInfo, ForeverCraftDB = nil

-- repeated queries do not grow memory
addon = scenario({ offer(1, { [5] = 100 }) })
local function used() collectgarbage("collect"); collectgarbage("collect"); return collectgarbage("count") end
local function read()
    for _, id in ipairs(addon.recipeBook.byProfession(171)) do addon.recipeBook.get(id); addon.recipeBook.sources(id) end
end
read()
local before = used()
for _ = 1, 20 do addon.recipeBook.invalidate(); read() end
check("no growth after 20 refreshes", used() - before < 64, true)

-- vendors
vendors[900] = { sale(2, 5), sale(3, 5), sale(1, 20), sale(1, 5, { limited = true }),
    sale(1, 5, { costs = { { standing = 5, kind = "currency", refID = 1, amount = 3 } } }) }
addon = scenario({})
data = addon.foreverData
check("vendor unit price: base price per stack", (data.vendorUnitPrice(900, "Horde")), 4)
check("vendor unit price: other faction", (data.vendorUnitPrice(900, "Alliance")), 1)
check("vendor unit price: unknown player faction", (data.vendorUnitPrice(900, nil)), nil)
vendors[901] = { sale(1, 5, { costs = { { standing = 5, kind = "item", refID = 7, amount = 1 } } }) }
check("alternative currency is not free", (data.vendorUnitPrice(901, "Horde")), nil)
vendors[902] = { sale(1, 20, { status = "stale" }) }
local price, info = data.vendorUnitPrice(902, "Horde")
check("historical vendor price marked", price == 4 and info.fresh == false, true)
ForeverCraftDB = { vendorPrices = { [900] = { price = 99 } } }
check("own vendor visit first", (addon.planner.env.vendorBuy(900, "Horde")), 99)
ForeverCraftDB = nil

-- contradicting data: general rule, no recipe ids
recipes[7837] = { requiredSkill = 130, excludeFromSkillRoutes = true, status = "unverified", flags = {} }
addon = scenario({ offer(1, { [5] = 100 }) })
r = calc(addon, "Horde")
check("flagged recipe not optimised", rejected(r, 7837), "dataConflict")
local listed
for _, id in ipairs(addon.recipeBook.byProfession(171)) do listed = listed or id == 7837 end
check("flagged recipe stays in the collection", listed, true)
recipes[7837] = nil
addon = scenario({ offer(1, { [5] = 100 }, "current", { requiredSkill = 175 }) })
check("requirement above grey is a conflict", addon.recipeBook.get(7837).skillConflict, true)

-- unknown output quantity and cooldown
addon = scenario({})
check("unknown output stays unknown", addon.recipeBook.get(7837).outputMin, nil)
check("unknown cooldown stays unknown", addon.recipeBook.get(7837).cooldownSeconds, nil)
check("suspected cooldown rule kept", addon.planner.SUSPECTED_COOLDOWNS[17187], true)
recipes[7837] = { cooldown = 3600, status = "unverified", flags = {} }
addon = scenario({ offer(1, { [5] = 100 }) })
check("known cooldown excluded", rejected(calc(addon, "Horde"), 7837), "suspectedCooldown")
recipes[7837] = nil

-- format placeholders of the new texts agree in every language
do
    local a = newAddon()
    local broken = {}
    local function shape(value) local t = {} for p in value:gmatch("%%[%d$]*([sd])") do t[#t + 1] = p end return table.concat(t) end
    for locale, catalog in pairs(a.strings) do
        for key, value in pairs(a.strings.enUS) do
            if (key:find("^fd") or key:find("^gdWarn_") or key == "gdTrainerCost") and rawget(catalog, key)
                and shape(rawget(catalog, key)) ~= shape(value) then broken[#broken + 1] = locale .. "." .. key end
        end
    end
    check("format placeholders match", table.concat(broken, " "), "")
end

-- 3. real data builds ---------------------------------------------------------------------------
local function library(profile)
    local folder = "../ForeverData/dist/" .. profile .. "/ForeverData"
    local toc = io.open(folder .. "/ForeverData.toc")
    if not toc then return false end
    ForeverData = nil
    local ns = {}
    for line in toc:read("*a"):gmatch("[^\r\n]+") do
        if line:match("%.lua$") and line:sub(1, 1) ~= "#" then
            assert(loadfile(folder .. "/" .. line:gsub("\\", "/")))("ForeverData", ns)
        end
    end
    toc:close()
    return true
end

local function alchemy(profile, faction)
    local a = newAddon()
    setup(a, bags, { [3172] = true })
    local out = {}
    for _, strategy in ipairs({ "cost", "crafts", "own" }) do
        out[strategy] = calc(a, faction, { strategy = strategy })
    end
    -- both routes on their own, same prices and stock
    local function only(id)
        local excluded = {}
        for _, other in ipairs(a.recipeBook.byProfession(171)) do if other ~= id then excluded[other] = true end end
        local result = calc(a, faction, { excluded = excluded })
        if not uses(result, id) and result.conditional then result = result.conditional.result end
        return result
    end
    for _, id in ipairs({ 7837, 3172 }) do
        local route = only(id)
        local s, costs = uses(route, id), route.costs
        print(("  [%s/%s] only %d: %s crafts, material value %s, gold %s, revenue %s, net %s%s, reaches %d"):format(
            profile, faction, id, s and s.crafts or "-", costs and math.floor(costs.materialValue) or "-",
            costs and math.floor(costs.additionalGold) or "-", costs and math.floor(costs.revenue) or "-",
            costs and math.floor(costs.netCost) or "-", costs and not costs.complete and " (incomplete)" or "",
            route.reachableSkill))
    end
    for _, strategy in ipairs({ "cost", "crafts", "own" }) do
        local result = out[strategy]
        local names = {}
        for _, s in ipairs(result.steps) do if s.type == "craft" then names[#names + 1] = s.recipeID .. "x" .. s.crafts end end
        local c = result.conditional
        print(("  [%s/%s] %s: %s, net %s | conditional %s break-even %s"):format(profile, faction, strategy,
            table.concat(names, "+"), result.costs and math.floor(result.costs.netCost) or "-",
            c and table.concat(c.recipes, ",") or "-", c and c.breakEven and math.floor(c.breakEven) or "-"))
    end
    return a, out
end

for _, profile in ipairs({ "release", "local" }) do
    if not library(profile) then
        print("skip " .. profile .. ": no local ForeverData build")
    else
        local a, horde = alchemy(profile, "Horde")
        local d = a.foreverData
        local state, meta = d.status()
        check(profile .. ": available", state == "available" and meta.profile, profile)
        local record = a.recipeBook.get(7837)
        check(profile .. ": requirement from observed trainer", record.requiredSkill == 130
            and record.requirementSource, "foreverdata")
        local seen = {}
        for _, o in ipairs(d.trainers(7837)) do seen[o.npcID] = o end
        check(profile .. ": Yelmak only with discount talent", seen[3347].price.class, "discount")
        check(profile .. ": Alliance base price is an estimate", seen[5499].price.class, "estimate")
        check(profile .. ": Horde: fire oil never confirmed without a base price", uses(horde.cost, 7837), nil)
        local c = horde.cost.conditional
        check(profile .. ": Horde: fire oil checked as conditional or rejected with a reason",
            c ~= nil and uses(c.result, 7837) ~= nil, true)
        if c then
            local acquire = step(c.result, "recipe").acquisition
            check(profile .. ": reference is a current Horde trainer", acquire.npcID, 3347)
            check(profile .. ": no discounted price used", acquire.cost == 0 and acquire.costUnknown, true)
            local rows = a.guide.rows(c.result, 134, horde.cost)
            local learnRow
            for _, row in ipairs(rows) do
                if row.kind == "acquire" then learnRow = row end
            end
            check(profile .. ": guide shows how to learn, with trainer and coordinates", learnRow ~= nil
                and learnRow.detail:find("%(%d") ~= nil, true)
        end
        local alliance, results = alchemy(profile, "Alliance")
        local vendorText = alliance.guide.vendorLines(3371)
        check(profile .. ": material vendors listed", vendorText ~= nil and #vendorText > 5, true)
        local info = alliance.planner.explain(request("Alliance"), 7837)
        check(profile .. ": Alliance: estimated learning cost", info.acquisition and info.acquisition.estimate, 1000)
        local ac = results.cost.conditional
        check(profile .. ": Alliance: conditional fire oil with estimate and limit", ac and uses(ac.result, 7837) ~= nil
            and ac.estimate == 1000 and ac.breakEven > ac.estimate, true)
        local same = horde.crafts.conditional
        check(profile .. ": fewest crafts shows the cheaper route with as few crafts", same and same.sameCrafts
            and same.breakEven > 0, true)
        for _, strategy in ipairs({ "cost", "crafts", "own" }) do
            local result = results[strategy]
            local lines = {}
            for itemID, m in pairs(result.materials) do
                lines[#lines + 1] = ("%d need %d bags %d buy %d"):format(itemID, m.need, m.fromBags, m.buy)
            end
            table.sort(lines)
            print(("  [%s/Alliance/%s] gold %d: %s"):format(profile, strategy, result.costs.additionalGold,
                table.concat(lines, "; ")))
        end
        check(profile .. ": diagnosis lists observed trainers", #alliance.guide.diagnose("7837") > 8, true)
        local vial = d.vendorUnitPrice(3371, "Alliance")
        check(profile .. ": vial price from observed vendors", vial, 4)
        check(profile .. ": collection query works", #(alliance.recipeBook.byProfession(171)) > 50, true)
        -- every profession: no errors over the whole catalog
        local flagged, conflicts, total = 0, 0, 0
        for _, professionID in ipairs({ 129, 164, 165, 171, 185, 197, 202, 333 }) do
            for _, id in ipairs(alliance.recipeBook.byProfession(professionID)) do
                local rec = alliance.recipeBook.get(id)
                alliance.recipeBook.sources(id)
                total = total + 1
                local observed = alliance.foreverData.recipe(id)
                if observed and observed.flags.skill_above_gray then
                    flagged = flagged + 1
                    if rec.skillConflict then conflicts = conflicts + 1 end
                end
            end
        end
        if profile == "local" then check("local: flagged recipes are all conflicts", flagged > 0 and flagged == conflicts, true) end
        local started = os.clock()
        for _, professionID in ipairs({ 164, 165, 171, 197, 202 }) do
            calc(alliance, "Alliance", { profession = professionID, skill = 1, cap = 75, target = 300 })
        end
        print(("  [%s] %d recipes checked; 5 routes 1-300 in %.2f s, memory %.1f MB"):format(profile, total,
            os.clock() - started, collectgarbage("count") / 1024))
    end
end

-- 4. ForeverData 0.9: quests, loot, sell values, names (synthetic) -------------------------------
do
    local scroll = 6663                                  -- teaching item of a synthetic recipe record
    local modules = { professions = true, quests = true, loot = true }
    local items = { [900] = { vendorSellCopper = 33, quality = 2, origin = { vendorSellCopper = { build = 71139 } } },
        [901] = { vendorSellCopper = 44, origin = { vendorSellCopper = { build = 70000 } } } }
    local function fake()
        local api = { GetMeta = function() return { dataVersion = "t", apiVersion = 1, profile = "local" } end,
            GetProfessions = function() return { 171 } end, GetProfessionRecipes = function() return { 999001 } end,
            GetRecipe = function(id)
                if id == 999001 then return { id = id, status = "current", dataBuild = 71139, professionIDs = { 171 },
                    reagents = { [6359] = 1 }, outputItemID = 900, outputMin = 3, teachingItemID = scroll, yellow = 150, green = 170,
                    gray = 190, requiredSkill = 130, flags = { materials_differ = true } } end
            end,
            GetRecipeSources = function() end, GetProfessionRanks = function() end,
            GetNPC = function(id) return { faction = id == 5 and "Alliance" or "Horde", name = "Test " .. id,
                positions = { { uiMap = 1, x = 0.5, y = 0.5 } } } end,
            GetTrainerOffers = function() return {} end, GetVendorOffers = function() return {} end,
            GetItem = function(id) return items[id] end,
            GetItemName = function(id, locale)
                if id == 900 then return "Gespeichert", locale == "deDE" and "data" or "unverified-language" end
                if id == 901 then return "Other language", "unverified-language" end
            end,
            HasModule = function(name) return modules[name] == true end,
            GetQuestsRewarding = function(id) return id == scroll and { 11 } or {} end,
            GetQuest = function() return { level = 30, minLevel = 25, givers = { { kind = "npc", id = 5 } },
                itemRewards = { { itemID = scroll, choice = true } } } end,
            GetQuestName = function() return "Testquest", "data" end,
            GetDropSources = function(id)
                if id ~= scroll then return end
                return { { kind = "npc", id = 7, drops = 1, windows = 4 },
                    { kind = "npc", id = 8, drops = 5, windows = 50, chance = 0.1 },
                    { kind = "object", id = 9, drops = 2, windows = 30, chance = 0.05 } }
            end,
            GetCreature = function() return { minLevel = 20, maxLevel = 22 } end,
        }
        return { GetAPI = function(v) if v == 1 then return api end end }
    end
    local oldBuild, oldInfo, oldNames = GetBuildInfo, C_Item.GetItemInfo, C_Item.GetItemNameByID
    GetBuildInfo = function() return "1.60.1", "71139" end
    C_Item.GetItemInfo = function() end
    C_Item.GetItemNameByID = function() end
    C_Item.RequestLoadItemDataByID = function() end
    ForeverData = fake()
    local a = newAddon()
    local d, p = a.foreverData, a.planner
    check("0.9: modules asked", d.hasModule("quests") and d.hasModule("loot"), true)
    check("0.9: sell value of the running build", p.env.vendorSell(900), 33)
    check("0.9: sell value of another build stays unknown", p.env.vendorSell(901), nil)
    check("0.9: sell value of an unknown item stays unknown", p.env.vendorSell(902), nil)
    C_Item.GetItemInfo = function() return "x", nil, 1, nil, nil, nil, nil, nil, nil, nil, 0 end
    check("0.9: a loaded client item wins, also without value", p.env.vendorSell(900), 0)
    C_Item.GetItemInfo = function() end
    check("0.9: stored name only in the own language", d.itemName(900) == "Gespeichert" and d.itemName(901) == nil, true)
    local info = a.recipeBook.itemInfo(900)
    check("0.9: item card while loading", info and info.name == "Gespeichert" and info.quality == 2, true)
    local kinds = {}
    for _, s in ipairs(a.recipeBook.sources(999001) or {}) do kinds[s.kind] = s end
    check("0.9: quest, drop and container sources", kinds.quest and kinds.drop and kinds.container and true, true)
    check("0.9: sources carry no offers or cost", kinds.quest.offers == nil and kinds.drop.offers == nil
        and kinds.drop.cost == nil, true)
    check("0.9: best observed chance first, unknown last", kinds.drop.drops[1].id == 8 and kinds.drop.drops[2].id == 7, true)
    local text = {}
    for _, line in ipairs(a.guide.originLines(999001) or {}) do text[#text + 1] = line end
    text = table.concat(text, "\n")
    check("0.9: quest line with level and giver", text:find("Testquest", 1, true) ~= nil
        and text:find("Test 5", 1, true) ~= nil, true)
    check("0.9: chance only where observed often enough", text:find("10.0%", 1, true) ~= nil
        and text:find("Chance unbekannt", 1, true) ~= nil, true)
    check("0.9: no guarantee stated", text:find("keine Garantie", 1, true) ~= nil, true)
    check("0.9: differing materials are named", a.recipeBook.get(999001).materialsDiffer, true)
    setup(a, bags, {})
    unsold(a, scroll)
    local result = calc(a, "Horde")
    check("0.9: a drop recipe is no confirmed route step", uses(result, 999001), nil)
    -- a data set without the modules, and an older library without the calls
    modules.quests, modules.loot = nil, nil
    ForeverData = fake()
    a = newAddon()
    check("0.9: missing modules mean no such sources", a.foreverData.questSources(scroll) == nil
        and a.foreverData.dropSources(scroll) == nil and a.guide.originLines(999001) == nil, true)
    ForeverData = { GetAPI = function() return { GetRecipe = function() end, GetProfessions = function() return {} end } end }
    a = newAddon()
    check("0.9: older library: nothing, no error", a.foreverData.hasModule("quests") == false
        and a.foreverData.sellValue(900, "71139") == nil and a.foreverData.itemName(900) == nil, true)
    ForeverData = nil
    a = newAddon()
    check("0.9: without library", a.planner.env.vendorSell(900) == nil and a.guide.originLines(999001) == nil, true)
    GetBuildInfo, C_Item.GetItemInfo, C_Item.GetItemNameByID = oldBuild, oldInfo, oldNames
end

-- 5. the local 0.9 data set ---------------------------------------------------------------------
if library("local") and ForeverData.GetAPI(1).HasModule then
    local api = ForeverData.GetAPI(1)
    GetBuildInfo = function() return "1.60.1", "71139" end
    C_Item.GetItemInfo, C_Item.GetItemNameByID = function() end, function() end
    C_Item.RequestLoadItemDataByID = function() end
    collectgarbage()
    local before = collectgarbage("count")
    local a = newAddon()
    local quantities, sells, quests, drops, differ, recipes = 0, 0, 0, 0, 0, 0
    local started = os.clock()
    for _, professionID in ipairs({ 129, 164, 165, 171, 185, 197, 202, 333 }) do
        for _, id in ipairs(a.recipeBook.byProfession(professionID)) do
            local record = a.recipeBook.get(id)
            recipes = recipes + 1
            if record.outputSource == "foreverdata" then quantities = quantities + 1 end
            if record.materialsDiffer then differ = differ + 1 end
            if record.outputItemID and a.planner.env.vendorSell(record.outputItemID) then sells = sells + 1 end
            for _, s in ipairs(a.recipeBook.sources(id) or {}) do
                if s.quests then quests = quests + 1 elseif s.drops then drops = drops + 1 end
            end
        end
    end
    local seconds = os.clock() - started
    print(("  [0.9 local, %s] %d recipes: quantity from ForeverData %d, sell value while unloaded %d, quest sources %d,"
        .. " loot sources %d, differing materials %d; %.2f s, +%.1f MB"):format(api.GetDataVersion(), recipes, quantities,
        sells, quests, drops, differ, seconds, (collectgarbage("count") - before) / 1024))
    check("0.9 local: quantities arrive", quantities > 300, true)
    check("0.9 local: sell values arrive", sells > 300, true)
    check("0.9 local: quest recipes found", quests > 20, true)
else
    print("  (no local ForeverData 0.9 package: skipped)")
end

-- 6. one calculation for guide, planning list and shopping list (0.1.150) ----------------------
local function counts(stock)
    C_TradeSkillUI = {}
    C_Item.GetItemCount = function(id) return stock[id] or 0 end
end
local function shopping(a, plan)
    local _, sections = a.GetShoppingLines(plan)
    local result = {}
    for _, section in ipairs(sections or {}) do
        for i, id in ipairs(section.itemIDs) do result[id] = (result[id] or 0) + section.quantities[i] end
    end
    return result
end
local function craftSteps(result)
    local list = {}
    for _, s in ipairs(result.steps) do if s.type == "craft" then list[#list + 1] = s end end
    return list
end
local function consistent(label, a, result)
    local c, gold, value = result.costs, 0, 0
    local wrong = {}
    for id, m in pairs(result.materials) do
        gold, value = gold + m.gold, value + m.value
        if m.need ~= m.fromRoute + m.fromBags + m.crafted + m.buy then wrong[#wrong + 1] = "need of " .. id end
    end
    local ranks = (c.knownRankCost or 0) + (c.estimatedRankCost or 0)
    local function near(x, y) return math.abs(x - y) < 0.5 end
    if not near(c.materialValue, value) then wrong[#wrong + 1] = "material value" end
    if not near(c.additionalGold, gold + c.recipeCost + ranks) then wrong[#wrong + 1] = "additional gold" end
    if not near(c.netCost, c.materialValue + c.recipeCost + ranks - c.revenue) then wrong[#wrong + 1] = "net cost" end
    local sold = 0
    for _, left in pairs(result.leftovers or {}) do sold = sold + (left.unitValue or 0) * left.quantity end
    if not near(sold, c.revenue) then wrong[#wrong + 1] = "revenue" end
    check(label .. ": costs add up", table.concat(wrong, ", "), "")
    -- the explanations show the planner's own figures, one different text per key figure
    local tips = a.guide.costTooltips(result)
    local function line(i, n) return tips[i][n][2] end
    check(label .. ": tooltip values", line(1, 1) == a.guide.money(c.missingMaterialValue)
        and line(3, 5) == a.guide.money(c.materialValue)
        and near(c.missingMaterialValue + c.recipeCost + ranks, c.additionalGold)
        and c.recipeTrainerCost <= c.recipeCost, true)
    local seen, distinct = {}, 0
    for _, tip in ipairs(tips) do
        local parts = {}
        for _, l in ipairs(tip) do parts[#parts + 1] = type(l) == "table" and (l[1] .. "=" .. l[2]) or l end
        local joined = table.concat(parts, "|")
        if not seen[joined] then seen[joined], distinct = true, distinct + 1 end
    end
    check(label .. ": three different explanations", distinct, 3)
end

if library("local") then
    local checked = 0
    GetBuildInfo = function() return "1.60.1", "71139" end
    for _, case in ipairs({ { 171, 1, 150 }, { 197, 1, 150 }, { 197, 200, 300 }, { 164, 1, 150 }, { 185, 1, 150 },
        { 202, 1, 150 } }) do
        local profession, from, to = case[1], case[2], case[3]
        local stock = { [2589] = 40, [2996] = 7, [3371] = 5, [2840] = 11, [4305] = 13, [14047] = 30 }
        local a = newAddon()
        local learned = {}
        for _, id in ipairs(a.recipeBook.byProfession(profession)) do learned[id] = true end
        setup(a, stock, learned)
        a.planner.env.vendorBuy = function() end
        counts(stock)
        a.inventory.stock = function(id) return stock[id] or 0, 0, 0 end
        a.recipeBook.status = function(id) return learned[id] and "learned" or "unlearned" end
        a.planner.invalidate()
        local result = a.planner.calculate({ profession = profession, skill = from, cap = to, target = to,
            strategy = "cost", excluded = {}, options = {}, character = { key = "me", level = 60, faction = "Horde" } })
        if result.costs and #craftSteps(result) > 0 then
            checked = checked + 1
            local label = profession .. " " .. from .. "-" .. result.reachableSkill
            consistent(label, a, result)
            local plan = {}
            local report = a.PlanRoute(plan, result)
            check(label .. ": every route recipe planned", report.failed, 0)
            local list, different = shopping(a, plan), {}
            for id, m in pairs(result.materials) do
                if (list[id] or 0) ~= m.buy then
                    different[#different + 1] = ("%d list %d guide %d"):format(id, list[id] or 0, m.buy)
                end
            end
            for id, n in pairs(list) do
                if not result.materials[id] then different[#different + 1] = id .. " only list " .. n end
            end
            table.sort(different)
            check(label .. ": shopping list equals the guide", table.concat(different, "; "), "")
            local before = shopping(a, plan)
            a.PlanRoute(plan, result)
            local same = true
            for id, n in pairs(shopping(a, plan)) do same = same and before[id] == n end
            check(label .. ": importing again adds nothing", same, true)
        end
    end
    check("local: routes compared", checked >= 4, true)
end

do
    ForeverData = nil
    local function recipe(items, output, count) return { reagents = items, outputItemID = output, outputMin = count,
        professionID = 197 } end
    local book = { [1] = recipe({ [10] = 2 }, 20, 1), [2] = recipe({ [20] = 3, [11] = 1 }, 30, 1),
        [3] = recipe({ [40] = 1 }, 41, 1), [4] = recipe({ [41] = 1 }, 40, 1), [5] = recipe({ [12] = 1 }, 50) }
    local a = newAddon()
    counts({ [20] = 2, [10] = 1 })
    a.recipeBook.get = function(id) return book[id] end
    a.recipeBook.status = function(id) return id == 2 and "unlearned" or "learned" end
    a.recipeBook.summary = function(id) return book[id] and { professionID = 197 } end
    a.recipeBook.producing = function(item) local l = {} for id, r in pairs(book) do if r.outputItemID == item then
        l[#l + 1] = id end end return l end
    local route = { profession = 197, steps = {
        { type = "recipe", recipeID = 2, acquisition = { kind = "quest", confirmed = false, requiredLevel = 25 } },
        { type = "craft", recipeID = 2, professionID = 197, crafts = 4,
            intermediates = { { recipeID = 1, professionID = 197, itemID = 20, crafts = 10 } } } } }
    local plan = {}
    a.AddShoppingRecipe(plan, 5, 3)
    local report = a.PlanRoute(plan, route)
    check("route: recipes, crafts, unlearned", report.recipes == 2 and report.crafts == 14 and report.unlearned == 1, true)
    local list = shopping(a, plan)
    -- 12 bolts needed: 2 in the bags, 10 planned; their cloth: 20, 1 in the bags
    check("route: planned intermediates are not bought again", list[20], nil)
    check("route: their materials once, bags counted once", list[10], 19)
    check("route: manual order stays", plan[5].target == 3 and list[12] == 3, true)
    local rows = a.GetPlanRows(plan)
    local note, boltsMissing
    for _, row in ipairs(rows) do
        if row.id == 2 then
            note = row.note
            for _, text in ipairs(row.missing) do if text:find("Item 20", 1, true) then boltsMissing = text end end
        end
    end
    check("route: unlearned recipe is marked with its requirement", note ~= nil and note:find("25", 1, true) ~= nil, true)
    check("route: job does not miss planned intermediates", boltsMissing, nil)
    a.AddShoppingRecipe(plan, 2, 2)                                  -- two manual crafts on top
    route.steps[2].crafts, route.steps[2].intermediates[1].crafts = 1, 3
    a.PlanRoute(plan, route)
    check("route: new quantities replace the old ones, manual stays", plan[2].target - plan[2].done, 3)
    plan[1].done = 1
    a.SetPlanTarget(plan[1], plan[1].target)
    a.PlanRoute(plan, { profession = 197, steps = { { type = "craft", recipeID = 2, professionID = 197, crafts = 1 } } })
    check("route: recipes no longer used leave the list", plan[1], nil)
    check("route: one section only touches nothing else", (a.PlanRoute(plan, route, route.steps[2])) ~= nil
        and plan[5].target, 3)
    local locked = a.PlanRoute(plan, route, nil, function(id) return id == 2 end)
    check("route: a running craft is not changed", locked.failed, 1)
    local circle = {}
    a.AddShoppingRecipe(circle, 3, 2)
    a.AddShoppingRecipe(circle, 4, 2)
    local both = shopping(a, circle)
    check("list: recipes making each other's material cover nothing", both[40] == 2 and both[41] == 2, true)
    local open = {}
    book[6] = recipe({ [50] = 3 }, 60, 1)
    counts({})
    a.AddShoppingRecipe(open, 5, 1)                                -- makes item 50, quantity unknown
    a.AddShoppingRecipe(open, 6, 1)
    check("list: unknown output quantity counts as at least one, like the guide", shopping(a, open)[50], 2)
    local found = a.IntermediateRecipe(20)
    check("intermediate: learned recipe without open profession", found and found.recipeID == 1 and found.count, 1)
    check("intermediate: unlearned recipe is not offered", a.IntermediateRecipe(30), nil)

    -- sections taken over one by one, several at once, and again (0.1.151)
    counts({})
    local function section(recipeID, crafts, from, to)
        return { type = "craft", recipeID = recipeID, professionID = 197, crafts = crafts, fromSkill = from, toSkill = to }
    end
    local one, two, three = section(1, 5, 1, 10), section(1, 7, 10, 20), section(2, 4, 20, 30)
    local r = { profession = 197, steps = { one, two,
        { type = "recipe", recipeID = 2, acquisition = { kind = "market", itemID = 777, confirmed = true } }, three } }
    local p = {}
    local function open(id) return p[id] and p[id].target - p[id].done or 0 end
    a.PlanRoute(p, r, one)
    check("section: planned", open(1), 5)
    a.PlanRoute(p, r, two)
    check("section: another section of the same recipe adds up", open(1), 12)
    a.PlanRoute(p, r, one)
    check("section: taken again adds nothing", open(1), 12)
    local report = a.PlanRoute(p, r, { [one] = true, [two] = true })
    check("section: several at once", report.sections == 2 and report.crafts == 12 and open(1) == 12, true)
    for _ = 1, 3 do a.CompletePlannedCraft(p, 1) end
    a.PlanRoute(p, r, two)
    check("section: confirmed crafts count off the first section", open(1), 9)
    local function again(crafts)                          -- the same part of the range, calculated anew
        local step = section(1, crafts, 4, 10)
        a.PlanRoute(p, { profession = 197, steps = { step } }, step)
    end
    again(3)
    check("section: a recalculated range replaces the old one", open(1), 10)
    a.AddShoppingRecipe(p, 1, 4)
    again(5)
    check("section: manual crafts stay", open(1), 16)
    a.PlanRoute(p, r)
    check("route: the whole route replaces all its sections", open(1), 16)
    p = {}
    report = a.PlanRoute(p, r, three, nil, "buy")
    check("buy: list only, with the recipe item", p[2].buyOnly == true and p[2].recipeItem == 777
        and report.unlearned == 1, true)
    check("buy: materials and recipe item to buy", shopping(a, p)[20] == 12 and shopping(a, p)[777] == 1, true)
    a.PlanRoute(p, r, three, nil, "buy")
    check("buy: taken again adds nothing", shopping(a, p)[20] == 12 and shopping(a, p)[777] == 1, true)
    a.PlanRoute(p, r, three, nil, "plan")
    check("plan after buy: becomes an order, nothing doubled", p[2].buyOnly == nil and open(2) == 4, true)
    p = {}
    a.PlanRoute(p, r, three)
    check("plan: no recipe item", p[2].recipeItem, nil)
    a.PlanRoute(p, r, three, nil, "both")
    check("both: order and recipe item", p[2].buyOnly == nil and p[2].recipeItem == 777 and open(2) == 4, true)
    p = {}
    a.PlanRoute(p, r, three, nil, "buy")
    for _, id in ipairs({ 777, 20, 11 }) do a.RemoveShoppingItem(p, 197, id) end
    check("buy: removed with its last item", p[2], nil)
    for _, kind in ipairs({ "trainer", "vendor", "market", "item", "quest", "drop", "container", "reputation",
        "something new" }) do
        a.PlanRoute(p, { profession = 197, steps = { { type = "recipe", recipeID = 2,
            acquisition = { kind = kind, confirmed = false } }, three } }, three)
        check("note for a recipe obtained by " .. kind, type(a.GetPlanRows(p)[1].note), "string")
    end
end

do
    -- quest recipes: faction and level decide, unknown stays unconfirmed
    local function library9(quest)
        local api = { GetMeta = function() return { dataVersion = "t", apiVersion = 1, profile = "local" } end,
            GetProfessions = function() return { 171 } end, GetProfessionRecipes = function() return { 999002 } end,
            GetRecipe = function(id) if id == 999002 then return { id = id, status = "current", dataBuild = 71139,
                professionIDs = { 171 }, reagents = { [6359] = 1 }, outputItemID = 901, outputMin = 1,
                teachingItemID = 800, requiredSkill = 1, yellow = 150, green = 175, gray = 200 } end end,
            GetRecipeSources = function() end, GetProfessionRanks = function() end, GetTrainerOffers = function() return {} end,
            GetVendorOffers = function() return {} end, GetItem = function() end, GetItemName = function() end,
            HasModule = function() return true end, GetDropSources = function() end,
            GetNPC = function(id) return { faction = id == 5 and "Alliance" or id == 6 and "Horde" or nil } end,
            GetQuestsRewarding = function(id) return id == 800 and { 1 } or {} end,
            GetQuest = function() return quest end, GetQuestName = function() end }
        ForeverData = { GetAPI = function(v) if v == 1 then return api end end }
    end
    local function route(quest, level)
        library9(quest)
        local a = newAddon()
        setup(a, bags, {})
        unsold(a, 800)
        counts({})
        a.planner.invalidate()
        local result = a.planner.calculate({ profession = 171, skill = 134, cap = 150, target = 140, strategy = "cost",
            excluded = { [7837] = true }, options = { allowUnconfirmed = true },
            character = { key = "me", level = level, faction = "Horde" } })
        local got = step(result, "recipe")
        local used = uses(result, 999002)
        return used and got and got.acquisition, rejected(result, 999002)
    end
    local acquire, why = route({ minLevel = 20, givers = { { kind = "npc", id = 5 } } }, 30)
    check("quest: giver of the other faction only", acquire == nil and why, "otherFaction")
    acquire, why = route({ minLevel = 45, givers = { { kind = "npc", id = 6 } } }, 30)
    check("quest: level too low", acquire == nil and why, "levelTooLow")
    -- as the only recipe with a market price for its material it has to be used
    local excluded = {}
    library9({ minLevel = 20, givers = { { kind = "npc", id = 6 } } })
    local a = newAddon()
    for _, id in ipairs(a.recipeBook.byProfession(171)) do if id ~= 999002 then excluded[id] = true end end
    setup(a, bags, {})
    unsold(a, 800)
    counts({})
    local result = a.planner.calculate({ profession = 171, skill = 134, cap = 150, target = 140, strategy = "cost",
        excluded = excluded, options = { allowUnconfirmed = true },
        character = { key = "me", level = 30, faction = "Horde" } })
    local got = step(result, "recipe")
    check("quest: usable but unconfirmed, with level", got and got.acquisition.confirmed == false
        and got.acquisition.requiredLevel, 20)
    check("quest: no learning cost is assumed", got and got.cost == nil and result.executable, false)
    local plan = {}
    a.PlanRoute(plan, result)
    check("quest: planned with its requirement", plan[999002] and plan[999002].need.level, 20)
    ForeverData = nil
end

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("\nALL OK")
