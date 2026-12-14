-- Tests for ForeverCraft/RecipeBook.lua with the real bundled data.
-- Usage: lua tools/test_recipebook.lua   (from the repository root)
local fails = 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

local player, professions = "Nimri", {}
UnitName = function() return player end
GetRealmName = function() return "Forever" end
UnitClass = function() return "Mage", "MAGE" end
UnitLevel = function() return 20 end
UnitFactionGroup = function() return "Horde" end
GetProfessions = function() local t = {} for i = 1, #professions do t[i] = i end return unpack(t) end
GetProfessionInfo = function(i) local p = professions[i]; return p[1], 0, p[2], p[3], 0, 0, p[4] end
time, date = os.time, os.date
NUM_BAG_SLOTS = 4
Enum = { BagIndex = {}, CraftingReagentType = { Basic = 1 } }
C_Item, C_Container, C_Timer = {}, {}, { After = function() end }
CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
ForeverCraftDB = {}
ForeverCraftInventory = { version = 1, characters = { ["Forever-Old"] = { name = "Old", bags = {} } } }

local addon = { strings = { enUS = {} } }
assert(loadfile("tools/lib_foundation.lua"))(addon)
addon.GetText = function() return addon.strings.enUS end
local function load(name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end
for _, name in ipairs({ "Materials", "Inventory", "SkillThresholdData", "RecipeSnapshot", "SkillScale",
    "ProfessionGuideData", "RecipeBook" }) do load(name) end
local book = addon.recipeBook

-- Snapshot consistency
local total, badReagent, badOrder, listed = 0, 0, 0, 0
for professionID, rows in pairs(addon.recipeSnapshot.professions) do
    listed = listed + #book.byProfession(professionID)
    for id, row in pairs(rows) do
        total = total + 1
        for i = 1, #(row.r or {}), 2 do
            if not (row.r[i] > 0 and row.r[i + 1] and row.r[i + 1] > 0) then badReagent = badReagent + 1 end
        end
        local tier = addon.skillThresholdData[id]
        if tier and row.d and row.d > tier[1] then badOrder = badOrder + 1 end
    end
end
check("all rows indexed", listed, total)
check("reagent pairs valid", badReagent, 0)
check("orange never above yellow", badOrder, 0)

-- Records and relations (2963 = Bolt of Linen Cloth, 2385 = Brown Linen Vest)
local bolt = book.get(2963)
check("profession", bolt.professionID, 197)
check("output item", bolt.outputItemID, 2996)
check("materials", bolt.reagents[2589], 2)
check("output quantity unknown without client", bolt.outputMin, nil)
check("auto learned source", book.sources(2963)[1].kind, "profession")
local vest = book.get(2385)
check("thresholds", vest.gray, 70)
check("intermediate relation", book.producing(next({ [2996] = true }))[1] ~= nil, true)
local usesBolt = false
for _, id in ipairs(book.using(2996)) do usesBolt = usesBolt or id == 2385 end
check("consumer relation", usesBolt, true)
local chance, estimated = book.skillUpEstimate(2385, 10)
check("estimate flagged", chance == 1 and estimated, true)
check("unknown recipe", book.get(1), nil)
check("unknown sources are nil", book.sources(1), nil)
local range = book.inSkillRange(197, 1, 1)
check("skill range", #range > 0, true)
check("duplicate upstream recipe is one record", #book.get(461692).professionIDs, 2)
local enchant = book.get(7418)
check("enchantment has no item", enchant.kind == "enchant" and enchant.outputItemID == nil, true)
local vendor
for _, source in ipairs(book.sources(25704) or {}) do if source.kind == "vendor" then vendor = source end end
check("vendor price", vendor and vendor.npcs[1].cost[1].copper, 450)

-- Client data wins over the snapshot
C_TradeSkillUI = { GetRecipeSchematic = function() return { outputItemID = 2996, quantityMin = 1, quantityMax = 2,
    reagentSlotSchematics = { { reagentType = 1, quantityRequired = 3, reagents = { { itemID = 2589 } } } } } end }
addon.InvalidateRecipes()
check("client materials", book.get(2963).reagents[2589], 3)
check("client output max", book.get(2963).outputMax, 2)
C_TradeSkillUI = nil
addon.InvalidateRecipes()

-- Ranks
local status = book.rankStatus(197, 75, 75, 5, "Horde")
check("next rank", status.next.cap, 150)
check("skill requirement met", status.meetsSkill, true)
check("level requirement missing", status.meetsLevel, false)
check("trainer listed", status.next.trainers[1][1], "Snang")
check("highest rank", book.rankStatus(197, 300, 300, 60, "Horde").next, nil)
check("unknown cap", book.rankStatus(197, 1, nil, 60, "Horde"), nil)

-- Learned state per character
check("never scanned", book.status(2963), "unknown")
professions = { { "Tailoring", 10, 75, 197 } }
book.recordProfessions()
check("profession without scan stays unknown", book.status(2963), "unknown")
book.recordScan(197, { [2963] = true, [2385] = false })
check("learned", book.status(2963), "learned")
check("explicitly unlearned", book.status(2385), "unlearned")
check("not in scan", book.status(2386), "unknown")
book.recordLearned(2385)
check("newly learned", book.status(2385), "learned")
book.recordScan(197, { [2386] = false })
check("partial scan keeps earlier data", book.status(2963), "learned")
check("other character unknown, not unlearned", book.characterStatus(2963)["Forever-Old"], "unknown")
player = "Alt"
check("per character", book.status(2963, "Forever-Nimri"), "learned")
player = "Nimri"
professions = {}
book.recordProfessions()
check("empty profession list deletes nothing", book.status(2963), "learned")
professions = { { "Mining", 1, 75, 186 } }
book.recordProfessions()
check("unlearned profession removed", book.status(2963), "unknown")
check("existing character data kept", ForeverCraftInventory.characters["Forever-Old"].name, "Old")

do
    local count = 0
    book.onChange(function() count = count + 1 end)
    book.recordScan(197, { [999001] = true })
    book.recordScan(197, { [999001] = true })
    check("a repeated scan does not invalidate", count <= 1, true)
    book.recordScan(197, { [999001] = false })
    check("a changed scan does", count >= 1, true)
end

-- specialization detection (0.1.184): the recipe list is walked once per profession, not at every SKILL_LINES_CHANGED
do
    local wantedProfession, wantedSpec
    for professionID, rows in pairs(addon.recipeSnapshot.professions) do
        for _, row in pairs(rows) do
            if row.p and not wantedSpec then wantedProfession, wantedSpec = professionID, row.p end
        end
    end
    if wantedSpec then
        local known = true
        IsPlayerSpell = function(id) return known and id == wantedSpec end
        professions = { { "Profession", 100, 150, wantedProfession } }
        book.recordProfessions()
        local entry = ForeverCraftInventory.characters["Forever-Nimri"].professions[wantedProfession]
        check("specialization of the profession is found", entry.specs and entry.specs[wantedSpec], true)
        known = false
        book.recordProfessions()
        check("a forgotten specialization is dropped again", entry.specs[wantedSpec], nil)
        known = true
        book.recordProfessions()
        check("and found again", entry.specs[wantedSpec], true)
        IsPlayerSpell = nil
    end
end

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("\nALL OK")
