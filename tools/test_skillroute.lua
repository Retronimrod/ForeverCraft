-- 0.1.228: skill route validity: one skill verdict for scale, planner and route tracker; the client's grey value is binding.
-- Regression of the Heavy Sharpening Stone report (grey from 115 in the client, static guide target 125).
-- Mock only; no in-game run. Usage: lua tools/test_skillroute.lua
local fails, total = 0, 0
local function check(label, got, want)
    total = total + 1
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

time = os.time
Enum = { CraftingReagentType = { Basic = 1 } }
C_Item = {}
ForeverCraftDB = {}
GetBuildInfo = function() return "1.60.1", "71427" end
local function loadInto(addon, name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end

local queue = {}
C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
local function drain() local n = 0 while #queue > 0 and n < 100000 do n = n + 1 table.remove(queue, 1)() end end

-- world: recipes by id = { tiers = {y,g,gray}, req, out, reagents, sources, learned }, client grey values separately -----
local function world(recipes, clientGrays)
    local addon = {}
    addon.skillThresholdData = {}
    local ids, producing = {}, {}
    for id, r in pairs(recipes) do
        ids[#ids + 1] = id
        addon.skillThresholdData[id] = r.tiers
        if r.out then producing[r.out] = producing[r.out] or {}; table.insert(producing[r.out], id) end
    end
    table.sort(ids)
    local function record(id)
        local r = recipes[id]
        return { id = id, professionID = 164, requiredSkill = r.req, requiredSkillVerified = r.req and true,
            outputItemID = r.out, outputMin = 1, reagents = r.reagents, orange = r.req }
    end
    addon.recipeBook = {
        byProfession = function() local t = {} for _, id in ipairs(ids) do t[#t + 1] = id end return t end,
        summary = record, get = record, producing = function(item) return producing[item] or {} end,
        sources = function(id) return recipes[id].sources end,
        rankStatus = function() return {} end, onChange = function() end,
        clientGray = function(id) if clientGrays[id] then return clientGrays[id], "clientSaved" end end,
        status = function(id) return recipes[id].learned and "learned" or "unknown" end,
    }
    loadInto(addon, "SkillScale")
    addon.NetAuctionValue = function(v) return v end
    loadInto(addon, "Planner")
    local p = addon.planner
    p.env.price = function() return 100, "Test" end
    p.env.vendorBuy = function() end
    p.env.vendorSell = function() end
    p.env.stock = function() return 0, 0, 0 end
    p.env.status = function(id) return recipes[id].learned and "learned" or "unknown" end
    p.env.cooldown = function() end
    return addon, p
end
local function request(skill, target)
    return { profession = 164, skill = skill, cap = 150, target = target, strategy = "cost", excluded = {}, options = {},
        character = { key = "me", level = 60, faction = "Alliance" } }
end
local function crafts(result)
    local t = {}
    for _, s in ipairs(result.steps) do if s.type == "craft" then t[#t + 1] = s end end
    return t
end

local ORE = 5
-- 2674 is the real recipe: the bundled tiers are one value for yellow, green and gray (no information), the client says grey 115
local recipes = {
    [2674] = { tiers = { 125, 125, 125 }, req = 100, out = 2871, reagents = { [ORE] = 1 }, learned = true },
    [9001] = { tiers = { 100, 110, 125 }, req = 100, out = 9101, reagents = { [ORE] = 1 }, learned = true },   -- consistent tiers, grey 125 in the data
    [9002] = { tiers = { 105, 120, 135 }, req = 100, out = 9102, reagents = { [ORE] = 2 }, learned = true },
    [9003] = { tiers = { 110, 125, 140 }, req = 110, out = 9103, reagents = { [ORE] = 3 },
        sources = { { kind = "trainer", cost = 500, npcs = { { name = "Trainer" } } } } },
}
local grays = { [2674] = 115, [9001] = 115 }
local addon = world(recipes, grays)

-- 1. the single verdict, boundaries (grey from 115) ------------------------------------------------------------------------
local function verdict(id, skill) return addon.GetSkillVerdict({ recipeID = id }, skill) end
check("grey 115: skill 114 is still skillable", verdict(9001, 114).state, "skillable")
check("grey 115: skill 115 is grey", verdict(9001, 115).state, "gray")
check("grey 115: skill 116 is grey", verdict(9001, 116).state, "gray")
check("grey 115: skill 125 is grey", verdict(9001, 125).state, "gray")
check("grey 115: no chance at 115", addon.GetEstimatedSkillChance({ recipeID = 9001 }, 115), 0)
check("conflicting tiers: the client's grey wins", verdict(9001, 114).gray, 115)
check("conflicting tiers: the conflict is named", verdict(9001, 114).conflict, 125)
check("conflicting tiers: no invented chance", verdict(9001, 114).chance, nil)
check("the real recipe 2674 at 114: skillable", verdict(2674, 114).state, "skillable")
check("the real recipe 2674 at 115: grey (was planned to 125)", verdict(2674, 115).state, "gray")
check("the real recipe 2674: degenerate tiers flagged", verdict(2674, 100).degenerate, true)
check("the real recipe 2674: degenerate tiers give no chance", addon.GetEstimatedSkillChance({ recipeID = 2674 }, 100), nil)
check("scale and verdict agree on the grey value", select(3, addon.GetSkillThresholds({ recipeID = 2674 })), 115)
check("a recipe record of the window overrules a saved value",
    addon.GetSkillVerdict({ recipeID = 9001, maxTrivialLevel = 120 }, 119).state, "skillable")
check("consistent tiers without a client value: chance", math.floor(verdict(9002, 120).chance * 100 + 0.5), 100 - 0 - 50)
check("consistent tiers: orange below yellow", verdict(9002, 100).chance, 1)
check("consistent tiers: grey at the data's grey", verdict(9002, 135).state, "gray")
check("consistent tiers: one below grey is skillable", verdict(9002, 134).state, "skillable")
check("missing thresholds: unknown, not grey", addon.GetSkillVerdict({ recipeID = 777 }, 100).state, "unknown")
check("missing thresholds: no chance", addon.GetEstimatedSkillChance({ recipeID = 777 }, 100), nil)

-- 2. planner: never beyond grey, an alternative is planned -------------------------------------------------------------
do
    local _, p = world(recipes, grays)
    local r = p.calculate(request(115, 125))
    local list = crafts(r)
    local usesBad = false
    for _, s in ipairs(list) do if s.recipeID == 2674 or s.recipeID == 9001 then usesBad = true end end
    check("planner: no grey or conflicting recipe at skill 115", usesBad, false)
    check("planner: the route reaches 125 with an alternative", r.reachableSkill, 125)
    check("planner: first craft is a confirmed recipe (9002, learned)", list[1] and list[1].recipeID, 9002)
    local r2 = p.calculate(request(100, 125))
    local first = crafts(r2)[1]
    check("planner: from 100, the conflicting recipes are not planned either (no confirmed chance)",
        first and first.recipeID ~= 2674 and first.recipeID ~= 9001, true)
end

-- the alternative has to be learned at the trainer
do
    local only = { [2674] = recipes[2674], [9001] = recipes[9001], [9003] = recipes[9003] }
    local _, p = world(only, grays)
    local r = p.calculate(request(115, 125))
    local learn, craft
    for _, s in ipairs(r.steps) do
        if s.type == "recipe" and s.recipeID == 9003 then learn = s end
        if s.type == "craft" then craft = craft or s end
    end
    check("trainer alternative: planned", craft and craft.recipeID, 9003)
    check("trainer alternative: learned first", learn ~= nil, true)
end

-- no alternative at all: a plain end with a reason, never the grey recipe
do
    local only = { [2674] = recipes[2674], [9001] = recipes[9001] }
    local _, p = world(only, grays)
    local r = p.calculate(request(115, 125))
    check("no alternative: no craft step", #crafts(r), 0)
    check("no alternative: reachable stays at the skill", r.reachableSkill, 115)
    check("no alternative: a stop reason is given", r.stopReason ~= nil, true)
end

-- the client's grey inside the planned range: the section ends there
do
    local only = { [9005] = { tiers = { 100, 110, 120 }, req = 100, out = 9105, reagents = { [ORE] = 1 }, learned = true } }
    local _, p = world(only, { [9005] = 115 })     -- the client says grey 115, the data 120
    local r = p.calculate(request(105, 125))
    check("data 120 vs client 115: nothing planned on the contradicting tiers", r.reachableSkill, 105)
    local _, p2 = world(only, {})
    local r2 = p2.calculate(request(105, 125))
    local list = crafts(r2)
    check("consistent data without client value: the section ends at the grey value", list[#list].toSkill, 120)
    check("... and the route ends there", r2.reachableSkill, 120)
end

-- 3. route tracker ---------------------------------------------------------------------------------------------------------
local skill = 115
local function trackerWorld(replanResult)
    local a, p = world(recipes, grays)
    a.modules = { listen = function() end }
    a.guide = { profession = function() return { skill = skill, cap = 150 } end,
        text = function(key) return ({ trReplanned = "%s grey at %d; next %s", trNoAlternative = "%s grey at %d; none" })[key] or key end,
        recipeName = function(id) return "R" .. id end,
        request = function(_, target) return request(skill, target or 125) end }
    a.recipeBook.get = function(id)
        return { id = id, professionID = 164, reagents = recipes[id] and recipes[id].reagents or {}, outputMin = 1 }
    end
    local calls = 0
    p.start = function(_, done) calls = calls + 1; done(replanResult) end
    a.planner = p
    loadInto(a, "RouteTracker")
    local t = a.tracker
    t.env.profession = function() return skill, 150 end
    t.env.learned = function() return true end
    t.env.count = function() return 0 end
    ForeverCraftRoutes = nil
    local function route()
        return { profession = 164, startSkill = 115, reachableSkill = 125, targetSkill = 125, status = "complete",
            steps = { { type = "craft", recipeID = 2674, professionID = 164, fromSkill = 115, toSkill = 125, crafts = 10,
                chanceStart = 1, chanceEnd = 1, intermediates = {}, materialValue = 0 } } }
    end
    return a, t, route, function() return calls end
end

do
    local _, t, route = trackerWorld(nil)
    skill = 114
    local r = t.start(route())
    local info = t.evaluate(r)
    check("tracker: skill 114, the recipe is still open", info.steps[1].remaining > 0 and not info.steps[1].gray, true)
    check("tracker: skill 114, no recalculation", info.recalculate == true, false)
    skill = 115
    info = t.evaluate(r)
    check("tracker: skill 115, grey is detected", info.steps[1].gray, true)
    check("tracker: skill 115, no crafts left for the grey recipe", info.steps[1].remaining, 0)
    check("tracker: skill 115, recalculation needed", info.recalculate, true)
    check("tracker: skill 115, the grey recipe is named", info.gray.recipeID, 2674)
    check("tracker: no material demand of the grey section", next(t.open(r, info)), nil)
    skill = 125
    info = t.evaluate(r)
    check("tracker: skill 125, grey, nothing open", info.steps[1].remaining == 0 and next(t.open(r, info)) == nil, true)
end

-- green turns grey while crafting; a series that does not raise the skill
do
    local _, t, route = trackerWorld(nil)
    skill = 113
    local r = t.start(route())
    local seen = {}
    for s = 113, 116 do
        skill = s
        seen[#seen + 1] = t.evaluate(r).steps[1].gray and "g" or "o"
    end
    check("tracker: open at 113 and 114, grey from 115", table.concat(seen), "oogg")
    skill = 114
    r.made[1] = 12      -- more crafts than planned, the skill did not rise
    local info = t.evaluate(r)
    check("no skill gain: crafts continue as an estimate, not 0", info.steps[1].remaining >= 1, true)
    check("no skill gain: not grey", info.steps[1].gray, nil)
end

-- estimates: a chance below 100 % is shown as an estimate
do
    local _, t, route = trackerWorld(nil)
    skill = 100
    local bundle = route()
    bundle.steps[1].recipeID, bundle.steps[1].chanceStart, bundle.steps[1].chanceEnd = 9002, 1, 0.5
    bundle.steps[1].fromSkill, bundle.steps[1].toSkill, bundle.steps[1].crafts = 100, 120, 30
    local r = t.start(bundle)
    check("estimate: flagged", t.evaluate(r).steps[1].estimated, true)
    local _, _, estimated = t.stepProgress(164, 1)
    check("estimate: progress carries it", estimated, true)
    bundle.steps[1].chanceEnd = 1
    r = t.start(bundle)
    check("exact: not flagged when every craft is a sure point", t.evaluate(r).steps[1].estimated, nil)
end

-- re-planning: new route, crafted amounts kept in the history, once, no loop
do
    local alternative = { profession = 164, status = "complete", reachableSkill = 125, targetSkill = 125, startSkill = 115,
        steps = { { type = "craft", recipeID = 9002, professionID = 164, fromSkill = 115, toSkill = 125, crafts = 14,
            chanceStart = 0.6, chanceEnd = 0.3, intermediates = {}, materialValue = 0 } } }
    local _, t, route, calls = trackerWorld(alternative)
    skill = 115
    local r = t.start(route())
    r.made[1] = 43
    local told = {}
    local oldPrint = print
    print = function(line) told[#told + 1] = line end
    t.update()
    drain()
    print = oldPrint
    check("replan: the planner was asked once", calls(), 1)
    check("replan: the route has the new recipe", t.get(164).result.steps[1].recipeID, 9002)
    check("replan: the grey recipe is not open any more", t.open(t.get(164))[2674], nil)
    check("replan: the new recipe is open", t.open(t.get(164))[9002] ~= nil, true)
    check("replan: the made crafts stay in the history", t.get(164).history[1].made[1], 43)
    check("replan: the old recipe is on record", t.get(164).history[1].recipeID, 2674)
    check("replan: the player is told", t.get(164).notice.code, "replanned")
    check("replan: told in the chat once", #told, 1)
    t.update(); t.update(); drain()
    check("replan: no recalculation loop", calls(), 1)
end

do
    local _, t, route, calls = trackerWorld({ profession = 164, status = "none", steps = {}, reachableSkill = 115 })
    skill = 115
    local r = t.start(route())
    r.made[1] = 5
    local saved = r.result
    local oldPrint = print
    print = function() end
    t.update(); drain(); t.update(); drain()
    print = oldPrint
    check("no alternative: the route is kept", t.get(164).result == saved, true)
    check("no alternative: the player is told", t.get(164).notice.code, "noAlternative")
    check("no alternative: asked once only", calls(), 1)
    check("no alternative: the made crafts are kept", t.get(164).made[1], 5)
    check("no alternative: the grey recipe stays unplanned", next(t.open(t.get(164))), nil)
end

-- a paused route is not re-planned behind the player's back; another profession's route is untouched
do
    local result = { profession = 164, status = "complete", reachableSkill = 125, steps = { { type = "craft", recipeID = 9002,
        professionID = 164, fromSkill = 115, toSkill = 125, crafts = 5, chanceStart = 1, chanceEnd = 1, intermediates = {} } } }
    local _, t, route, calls = trackerWorld(result)
    skill = 115
    local r = t.start(route())
    t.pause(164, true)
    t.update(); drain()
    check("paused: not re-planned", calls(), 0)
    check("paused: the grey recipe is not offered", t.evaluate(r).steps[1].remaining, 0)
    local oldPrint = print
    print = function() end
    t.pause(164, false)
    drain()
    print = oldPrint
    check("resumed: re-planned", calls(), 1)
    t.db()[171] = { state = "active", startedAt = 1, made = {}, partMade = {}, result = { profession = 171, steps = {} } }
    t.env.profession = function(id) if id == 171 then return nil end return skill, 150 end
    t.update(); drain()
    check("profession change: the other route stays", t.get(171) ~= nil, true)
end

-- reload during an active route (saved route evaluated again); a manual craft of a grey recipe is not blocked
do
    local _, t, route = trackerWorld(nil)
    skill = 115
    t.start(route())
    ForeverCraftRoutes = { professions = { [164] = ForeverCraftRoutes.professions[164] } }
    local info = t.evaluate(t.get(164))
    check("reload: the saved route is checked again", info.recalculate, true)
    check("manual craft of a grey recipe: not blocked, counted without error", t.onCraft(2674, false), true)
end

-- 4. the bundled data -------------------------------------------------------------------------------------------------------------
do
    local real = {}
    loadInto(real, "SkillThresholdData")
    local degenerate, unordered = 0, 0
    for _, tiers in pairs(real.skillThresholdData) do
        if tiers[1] == tiers[2] and tiers[2] == tiers[3] then degenerate = degenerate + 1 end
        if tiers[1] > tiers[2] or tiers[2] > tiers[3] then unordered = unordered + 1 end
    end
    check("data: no tier set is out of order", unordered, 0)
    check("data: the degenerate tier sets are the known set", degenerate, 208)
end

print(("\n%d checks, %d failed"):format(total, fails))
if fails > 0 then os.exit(1) end
print("ALL OK")
