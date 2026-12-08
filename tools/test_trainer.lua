-- Trainer recipes in level routes: the alchemy case 134-150 (fire oil 7837 against lesser
-- magic resistance potion 3172) with real recipe data and invented test prices.
-- Usage: lua tools/test_trainer.lua   (from the repository root)
local fails = 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

time, date = os.time, os.date
Enum = { CraftingReagentType = { Basic = 1 } }
C_Item = { GetItemCount = function() return 0 end }
GetLocale = function() return "deDE" end
-- LibProfessionDB as installed: fire oil's required skill and its trainer are borrowed values.
local libCore = { [7837] = { requiredSkill = 130, reagents = { [6359] = 2, [3371] = 1 }, craftedItemId = 6371,
    difficulty = { 1, 150, 160, 170 } } }
local lib = {
    IsReady = function() return true end, GetMeta = function() return "deDE", "Forever" end,
    GetProfessions = function() return { 171 } end, GetRecipes = function() return libCore end,
    IsBorrowed = function(_, id) return id == 7837 end,
    GetRecipeSources = function(_, id) if id == 7837 then return { trainer = { { id = 1215 }, total = 12 } } end end,
}
LibStub = function(name) if name == "LibProfessionDB-1.0" then return lib end end

local addon = { strings = { enUS = {} } }
addon.strings.deDE = {}
addon.GetText = function() return addon.strings.deDE end
addon.GetLoadedItemName = function(id) return "Item " .. id end
local function load(name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end
for _, name in ipairs({ "CollectionLocales", "GuideLocales", "Materials", "SkillThresholdData", "RecipeSnapshot",
    "SkillScale", "ProfessionGuideData", "RecipeBook", "Collection", "Planner", "GuideModel" }) do load(name) end
addon.GetLoadedItemName = function(id) return "Item " .. id end
local book, p, guide = addon.recipeBook, addon.planner, addon.guide

local market = { [6359] = 40, [3371] = 4, [785] = 120, [3355] = 90, [3393] = 5500 }
local bags = { [6359] = 40, [3371] = 52, [785] = 60, [3355] = 20 }
local fireLearned = false
p.env.price = function(id) if market[id] then return market[id], "Testpreis" end return 5000, "Testpreis" end
p.env.vendorBuy = function() end
p.env.vendorSell = function(id) return id == 6371 and 40 or id == 3384 and 150 or 20 end
p.env.stock = function(id) return bags[id] or 0, 0, 0 end
p.env.cooldown = function() end
p.env.status = function(id) if id == 7837 and fireLearned then return "learned" end return "unlearned" end

local function request(extra)
    local r = { profession = 171, skill = 134, cap = 150, target = 150, strategy = "cost", excluded = {},
        options = {}, character = { key = "me", level = 17, faction = "Horde" } }
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end
local function calc(extra) p.invalidate(); return p.calculate(request(extra)) end
local function main(result)
    for _, s in ipairs(result.steps) do if s.type == "craft" then return s.recipeID, s end end
end
local function trainer(cost, level)
    ForeverCraftDB = cost and { trainerRecipes = { [7837] = { cost = cost, skill = 130, level = level,
        faction = "Horde", npc = "Testlehrer" } } } or {}
    for _, id in ipairs(book.byProfession(171)) do book.summary(id) end
    -- same reset a trainer visit performs
    book.summary(7837).requiredSkill = 130
    book.invalidate()
end

-- data
trainer(nil)
local record = book.get(7837)
check("fire oil materials", record.reagents[6359] == 2 and record.reagents[3371] == 1, true)
check("fire oil yellow threshold", record.yellow, 150)
check("borrowed requirement flagged", record.requiredSkillVerified, false)

-- the reported case: trainer known, cost unknown
local r = calc()
check("confirmed route avoids unpriced fire oil", main(r) ~= 7837, true)
local c = r.conditional
check("conditional alternative offered", c ~= nil, true)
local id, step = main(c.result)
check("conditional route uses fire oil", id, 7837)
check("16 crafts as at 100 percent", step.crafts, 16)
check("own materials: nothing to buy", c.result.costs.additionalGold, 0)
check("learning cost not counted as free in the result", c.result.costs.complete, false)
check("not executable", c.result.executable, false)
check("break even equals the net saving", c.breakEven, r.costs.netCost - c.result.costs.netCost)
check("own strategy limit is the gold saved", calc({ strategy = "own" }).conditional.breakEven, r.costs.additionalGold)
local info = p.explain(request(), 7837)
check("diagnosis names the reason", info.reason, "acquisitionUnknown")
check("diagnosis chance", info.chance, 1)
check("diagnosis owned snappers", info.materials[6359].have, 40)
local rows = guide.rows(r, 134)
check("no alternative box above the route", rows[1].kind ~= "conditional", true)
check("next step stays on the confirmed route", rows[1].next, true)
local mentioned = false
for _, note in ipairs(guide.notes(r)) do mentioned = mentioned or note:find(guide.text("gdCondWarn"), 1, true) ~= nil end
check("the other route is only mentioned in the notes", mentioned, true)

-- trainer cost known
trainer(900)
r = calc()
check("known cost: fire oil chosen", main(r), 7837)
check("learning cost charged once", r.costs.recipeCost, 900)
check("gold is only the learning cost", r.costs.additionalGold, 900)
check("executable", r.executable, true)
check("trainer requirement now confirmed", book.get(7837).requiredSkillVerified, true)

trainer(900000)
r = calc()
check("too expensive to learn: not used", main(r) ~= 7837, true)
trainer(900, 40)
r = calc()
check("level requirement respected", main(r) ~= 7837 and r.rejected ~= nil, true)

-- already learned
trainer(nil)
fireLearned = true
r = calc()
check("learned: fire oil without any fee", main(r) == 7837 and r.costs.recipeCost == 0, true)
check("learned: no conditional needed for it", r.conditional == nil or r.conditional.recipes[1] ~= 7837, true)
-- materials have to be bought
local stock = bags
bags = {}
r = calc()
check("materials bought", main(r) == 7837 and r.costs.additionalGold == 16 * (2 * 40 + 4), true)
check("owned or bought, same economic cost", r.costs.materialValue, 16 * (2 * 40 + 4))
bags, fireLearned = stock, false

-- trainer window capture (client APIs stubbed)
ForeverCraftDB = {}
C_TooltipInfo = { GetTrainerService = function(i) return i == 1 and { id = 7837 } or nil end }
C_Spell = { GetSpellName = function(i) return "Spell " .. i end }
IsTradeskillTrainer = function() return true end
GetNumTrainerServices = function() return 3 end
GetTrainerServiceInfo = function(i) return ({ "Spell 7837", "Spell 7179", "Unbekannt" })[i] end
GetTrainerServiceCost = function(i) return ({ 900, 450, 100 })[i] end
GetTrainerServiceSkillReq = function() return "Alchemie", 130 end
GetTrainerServiceLevelReq = function() return 0 end
UnitName = function() return "Testlehrer" end
UnitFactionGroup = function() return "Horde" end
check("trainer services recorded", book.recordTrainer(), 2)
check("cost stored by recipe", ForeverCraftDB.trainerRecipes[7837].cost, 900)
check("matched by name", ForeverCraftDB.trainerRecipes[7179].cost, 450)
check("no level requirement stored as zero", ForeverCraftDB.trainerRecipes[7837].level, nil)
IsTradeskillTrainer = function() return false end
check("class trainers ignored", book.recordTrainer(), 0)

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("\nALL OK")
