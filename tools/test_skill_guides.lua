-- 0.1.228: consistency of the skill data behind every profession guide (bundled snapshot, thresholds, trainer ranks) and of
-- the planned routes built from it. Fails on proven contradictions; data that merely carries no information (tier sets
-- of one value, missing tiers) is counted and listed as unconfirmed, never "fixed" with invented numbers.
-- Usage: lua tools/test_skill_guides.lua [-v]     (-v lists every finding)
local verbose = arg and arg[1] == "-v"
local fails, total = 0, 0
local function check(label, ok, detail)
    total = total + 1
    if not ok then fails = fails + 1; print(("FAIL %s%s"):format(label, detail and (" -- " .. tostring(detail)) or ""))
    else print("ok   " .. label) end
end

time = os.time
Enum = { CraftingReagentType = { Basic = 1 } }
C_Item = {}
ForeverCraftDB = {}
GetBuildInfo = function() return "1.60.1", "71427" end
C_Timer = { After = function() end }
local addon = {}
for _, name in ipairs({ "Materials", "SkillThresholdData", "RecipeSnapshot", "SkillScale", "ProfessionGuideData", "RecipeBook",
    "Planner" }) do assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end

local NAMES = { [171] = "Alchemie", [164] = "Schmiedekunst", [333] = "Verzauberkunst", [202] = "Ingenieurskunst",
    [182] = "Kräuterkunde", [165] = "Lederverarbeitung", [186] = "Bergbau", [393] = "Kürschnerei", [197] = "Schneiderei",
    [185] = "Kochkunst", [129] = "Erste Hilfe", [356] = "Angeln" }
local data, snapshot = addon.skillThresholdData, addon.recipeSnapshot.professions
local findings, perProfession = {}, {}
local function note(profession, kind, id, detail)
    local list = perProfession[profession] or {}
    perProfession[profession] = list
    list[kind] = (list[kind] or 0) + 1
    findings[#findings + 1] = { profession = profession, kind = kind, id = id, detail = detail }
end

local seenIDs = {}
for profession, recipes in pairs(snapshot) do
    local stats = perProfession[profession] or {}
    perProfession[profession] = stats
    stats.recipes = 0
    for id, row in pairs(recipes) do
        stats.recipes = stats.recipes + 1
        seenIDs[id] = profession
        local tiers = data[id]
        if not tiers then note(profession, "noTiers", id, "no skill tiers (planner and scale have no estimate)")
        else
            local y, g, gray = tiers[1], tiers[2], tiers[3]
            if y > g or g > gray then note(profession, "unordered", id, ("tiers %s/%s/%s"):format(y, g, gray)) end
            if y == g and g == gray then
                note(profession, "degenerate", id, ("yellow = green = gray = %s (no information)"):format(y))
            end
            if row.s and row.s > gray then note(profession, "requirementAboveGray", id, ("requires %s, gray %s"):format(row.s, gray)) end
            if row.d and row.d > gray then note(profession, "orangeAboveGray", id, ("orange %s, gray %s"):format(row.d, gray)) end
            if row.d and row.d > y and not (y == g and g == gray) then
                note(profession, "orangeAboveYellow", id, ("orange %s, yellow %s"):format(row.d, y))
            end
        end
    end
end
local orphans = 0
for id in pairs(data) do
    if not seenIDs[id] then orphans = orphans + 1; note(0, "tiersWithoutRecipe", id, "tier set without a recipe row") end
end

print(("\n%-16s %7s %8s %11s %9s %12s %9s"):format("profession", "recipes", "noTiers", "degenerate", "unordered", "reqAboveGray", "orangeHi"))
local order = {}
for profession in pairs(perProfession) do if profession ~= 0 then order[#order + 1] = profession end end
table.sort(order)
local totals = {}
for _, profession in ipairs(order) do
    local s = perProfession[profession]
    print(("%-16s %7d %8d %11d %9d %12d %9d"):format(NAMES[profession] or profession, s.recipes or 0, s.noTiers or 0,
        s.degenerate or 0, s.unordered or 0, s.requirementAboveGray or 0, s.orangeAboveGray or 0))
    for k, v in pairs(s) do totals[k] = (totals[k] or 0) + v end
end
print(("%-16s %7d %8d %11d %9d %12d %9d"):format("sum", totals.recipes or 0, totals.noTiers or 0, totals.degenerate or 0,
    totals.unordered or 0, totals.requirementAboveGray or 0, totals.orangeAboveGray or 0))
if verbose then
    table.sort(findings, function(a, b)
        if a.profession ~= b.profession then return a.profession < b.profession end
        if a.kind ~= b.kind then return a.kind < b.kind end
        return a.id < b.id
    end)
    for _, f in ipairs(findings) do print(("  %s | %s | %s | %s"):format(NAMES[f.profession] or f.profession, f.kind, f.id, f.detail)) end
end

-- hard contradictions ------------------------------------------------------------------------------------------------------
check("no tier set is out of order", (totals.unordered or 0) == 0)
check("no recipe requires more than its gray value", (totals.requirementAboveGray or 0) == 0)
check("no orange value above gray", (totals.orangeAboveGray or 0) == 0)
check("every tier set belongs to a recipe row", orphans == 0, orphans)

-- the verdict of the central function agrees with the bundled tiers where the client gives no other value --------------------
do
    local differs = 0
    for id, tiers in pairs(data) do
        local at = tiers[3]
        local below = addon.GetSkillVerdict({ recipeID = id }, at - 1)
        local on = addon.GetSkillVerdict({ recipeID = id }, at)
        if on.state ~= "gray" or below.state ~= "skillable" then differs = differs + 1 end
    end
    check("every recipe: skillable one below its gray value, gray at it (no off-by-one)", differs == 0, differs)
end

-- trainer ranks: contiguous, requirements reachable -----------------------------------------------------------------------------
do
    local problems = {}
    for id, guide in pairs(addon.professionGuides) do
        local previous
        for index, rank in ipairs(guide.ranks) do
            if previous then
                if rank.minimum ~= previous.cap + 1 then problems[#problems + 1] = ("%s rank %d: gap or overlap"):format(id, index) end
                if rank.requiresSkill and rank.requiresSkill > previous.cap then
                    problems[#problems + 1] = ("%s rank %d: requires %d above the previous cap %d"):format(id, index, rank.requiresSkill, previous.cap)
                end
            end
            previous = rank
        end
    end
    check("trainer ranks: contiguous and reachable", #problems == 0, problems[1])
end

-- routes on the real data (planner, own invented prices): contiguous, never beyond the gray value, ends are explained -----------
do
    local planner = addon.planner
    planner.env.price = function(id) return 40 + (id * 37) % 900, "test" end
    planner.env.vendorBuy = function() end
    planner.env.vendorSell = function(id) return 10 + (id * 13) % 120 end
    planner.env.stock = function() return 0, 0, 0 end
    planner.env.cooldown = function() end
    planner.env.status = function(id)
        local record = addon.recipeBook.get(id)
        return record.requiredSkill and record.requiredSkillVerified and "learned" or "unknown"
    end
    local checked, sections, bad = 0, 0, {}
    for _, profession in ipairs({ 164, 197, 165, 171, 202, 333, 185, 129 }) do
        local result = planner.calculate({ profession = profession, skill = 1, cap = 75, target = 300, strategy = "cost",
            excluded = {}, options = {}, character = { key = "me", level = 60, faction = "Alliance" } })
        local at = 1
        for _, step in ipairs(result.steps) do
            if step.type == "craft" then
                sections = sections + 1
                local verdict = addon.GetSkillVerdict({ recipeID = step.recipeID }, step.toSkill - 1)
                if step.fromSkill ~= at then bad[#bad + 1] = ("%s: gap before %s (%s ends at %s)"):format(profession, step.recipeID, step.fromSkill, at) end
                at = step.toSkill
                if step.toSkill > (verdict.gray or 0) then bad[#bad + 1] = ("%s: %s planned to %s, gray %s"):format(profession, step.recipeID, step.toSkill, tostring(verdict.gray)) end
                if verdict.degenerate then bad[#bad + 1] = ("%s: %s planned on degenerate tiers"):format(profession, step.recipeID) end
                if verdict.state ~= "skillable" then bad[#bad + 1] = ("%s: %s not skillable inside its section"):format(profession, step.recipeID) end
            end
        end
        checked = checked + 1
        if result.reachableSkill ~= 300 and not result.stopReason then bad[#bad + 1] = ("%s: ends at %s without a reason"):format(profession, result.reachableSkill) end
        print(("route %-14s -> %3s, %2d craft sections%s"):format(NAMES[profession], tostring(result.reachableSkill), #(function() local n = {} for _, s in ipairs(result.steps) do if s.type == "craft" then n[#n + 1] = s end end return n end)(),
            result.stopReason and ("  (ends: " .. tostring(result.stopReason.code) .. ")") or ""))
    end
    check("routes: contiguous, within gray, only on usable tiers, ends explained", #bad == 0, bad[1])
    check("routes: all eight professions calculated", checked == 8)
end

print(("\n%d checks, %d failed"):format(total, fails))
if fails > 0 then os.exit(1) end
print("ALL OK")
