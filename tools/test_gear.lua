-- Regression tests for the gear upgrade rating (GearScore.lua). The real file is loaded together
-- with the real locale catalogs; the WoW API (item info, item stats, equipped items, talents,
-- hidden tooltip scan) is SIMULATED by the stubs below. Nothing here proves behaviour inside the
-- WoW Forever client (stat keys, tooltip colours, recipe list) - those checks are listed in
-- .claude-context/TESTING.md.
-- Usage: lua tools/test_gear.lua   (run from the repository root)

local failures, total = 0, 0
local function check(label, got, want)
    total = total + 1
    if got ~= want then
        failures = failures + 1
        print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else
        print(("ok   %s = %s"):format(label, tostring(got)))
    end
end
local function near(label, got, want)
    total = total + 1
    if type(got) ~= "number" or math.abs(got - want) > 1e-6 then
        failures = failures + 1
        print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else
        print(("ok   %s = %s"):format(label, tostring(got)))
    end
end

-- Simulated client ---------------------------------------------------------------------------
local world
local function resetWorld()
    world = {
        level = 20, class = "MAGE", className = "Magier", equipped = {}, spells = {}, talents = nil,
        requests = {}, items = {},
    }
end
resetWorld()

-- item = { name, equipLoc, ilvl, req, stats = { clientKey = value }, lines = { { text, r, g, b } },
--          loaded = true|false }
local function item(id, def)
    def.id = id
    if def.loaded == nil then def.loaded = true end
    def.lines = def.lines or {}
    world.items[id] = def
    return id
end

local function idOf(link)
    if type(link) == "number" then return link end
    return tonumber(tostring(link):match("item:(%d+)"))
end

GetLocale = function() return "deDE" end
UnitLevel = function() return world.level end
UnitClass = function() return world.className, world.class end
GetInventoryItemLink = function(_, slot)
    local id = world.equipped[slot]
    return id and ("|cffffffff|Hitem:" .. id .. "::::|h[" .. world.items[id].name .. "]|h|r") or nil
end
IsPlayerSpell = function(spellID) return world.spells[spellID] == true end
GetNumTalentTabs = function() return world.talents and #world.talents or 0 end
GetNumTalents = function() return 1 end
GetTalentInfo = function(tab) return "t", "i", 1, 1, world.talents[tab] end
GetTalentTabInfo = function(tab) return ({ "Arkan", "Feuer", "Frost" })[tab] end
ITEM_MIN_LEVEL = "Benötigt Stufe %d"
ITEM_SPELL_TRIGGER_ONUSE = "Benutzen:"
ITEM_SPELL_TRIGGER_ONEQUIP = "Anlegen:"
ITEM_SPELL_TRIGGER_ONPROC = "Trefferchance:"
ITEM_SET_BONUS = "Set: %s"
ITEM_UNIQUE = "Einzigartig"
ITEM_MOD_INTELLECT_SHORT = "Intelligenz"
RESISTANCE0_NAME = "Rüstung"
UIParent = {}
Enum = {}

C_Item = {
    GetItemInfo = function(link)
        local def = world.items[idOf(link)]
        if not def or not def.loaded then return nil end
        return def.name, "|Hitem:" .. def.id .. "|h[" .. def.name .. "]|h", 2, def.ilvl or 10, def.req or 1,
            "", "", 1, def.equipLoc, 134400, 0, def.classID or 4, def.subclassID or 1
    end,
    GetItemStats = function(link)
        local def = world.items[idOf(link)]
        if not def or not def.loaded then return nil end
        local copy = {}
        for key, value in pairs(def.stats or {}) do copy[key] = value end
        return copy
    end,
    GetItemInfoInstant = function(id)
        local def = world.items[idOf(id)]
        return def and def.id, nil, nil, def and def.equipLoc or ""
    end,
    RequestLoadItemDataByID = function(id) world.requests[#world.requests + 1] = id end,
}

-- Hidden tooltip scanner: line 1 is the item name, then the item's lines.
local function fontString(name)
    local font = { text = nil, r = 1, g = 1, b = 1, shown = false }
    function font:GetText() return self.text end
    function font:IsShown() return self.shown end
    function font:GetTextColor() return self.r, self.g, self.b end
    _G[name] = font
    return font
end
CreateFrame = function(_, name)
    local tip = { lines = 0 }
    for index = 1, 30 do
        fontString(name .. "TextLeft" .. index)
        fontString(name .. "TextRight" .. index)
    end
    function tip.SetOwner() end
    function tip:ClearLines()
        for index = 1, 30 do
            _G[name .. "TextLeft" .. index].shown = false
            _G[name .. "TextLeft" .. index].text = nil
        end
        self.lines = 0
    end
    function tip:SetHyperlink(link)
        local def = world.items[idOf(link)]
        if not def or not def.loaded or def.tooltipMissing then return end
        local all = { { def.name, 1, 1, 1 } }
        for _, line in ipairs(def.lines) do all[#all + 1] = line end
        for index, line in ipairs(all) do
            local font = _G[name .. "TextLeft" .. index]
            font.text, font.r, font.g, font.b, font.shown = line[1], line[2] or 1, line[3] or 1, line[4] or 1, true
        end
        self.lines = #all
    end
    function tip:NumLines() return self.lines end
    function tip.Hide() end
    return tip
end

local recipes = {}
C_TradeSkillUI = {
    GetRecipeSchematic = function(id) return recipes[id] and { outputItemID = recipes[id] } or nil end,
}

ForeverCraftDB = { language = "deDE" }
ForeverCraftGear = {}

local addon = {}
assert(loadfile("ForeverCraft/Locale.lua"))("ForeverCraft", addon)
assert(loadfile("ForeverCraft/ClientLocales.lua"))("ForeverCraft", addon)
assert(loadfile("ForeverCraft/CraftLocales.lua"))("ForeverCraft", addon)
assert(loadfile("ForeverCraft/GearLocales.lua"))("ForeverCraft", addon)
assert(loadfile("ForeverCraft/GearScore.lua"))("ForeverCraft", addon)
local gear = addon.gear

local function fresh()
    gear.Invalidate("character")
    gear.Invalidate("recipes")
end

local RED = { 1, 0.125, 0.125 }
local function red(text) return { text, RED[1], RED[2], RED[3] } end

-- Items ------------------------------------------------------------------------------------------
local OLD_ROBE = item(1, { name = "Alte Robe", equipLoc = "INVTYPE_ROBE", ilvl = 10,
    stats = { ITEM_MOD_INTELLECT_SHORT = 4, ITEM_MOD_STAMINA_SHORT = 2, RESISTANCE0_NAME = 20 } })
local NEW_ROBE = item(101, { name = "Neue Robe", equipLoc = "INVTYPE_ROBE", ilvl = 15, req = 10,
    stats = { ITEM_MOD_INTELLECT_SHORT = 8, ITEM_MOD_STAMINA_SHORT = 5, RESISTANCE0_NAME = 30 } })
local WEAK_ROBE = item(102, { name = "Schwache Robe", equipLoc = "INVTYPE_CHEST", ilvl = 12,
    stats = { ITEM_MOD_INTELLECT_SHORT = 1, RESISTANCE0_NAME = 21 } })
local PLATE = item(103, { name = "Plattenbrust", equipLoc = "INVTYPE_CHEST", ilvl = 20,
    stats = { ITEM_MOD_STRENGTH_SHORT = 10, RESISTANCE0_NAME = 200 }, lines = { red("Platte") } })
local HIGH = item(104, { name = "Hohe Robe", equipLoc = "INVTYPE_ROBE", ilvl = 30, req = 30,
    stats = { ITEM_MOD_INTELLECT_SHORT = 20 }, lines = { red("Benötigt Stufe 30") } })
local RING_A = item(5, { name = "Ring A", equipLoc = "INVTYPE_FINGER", ilvl = 15,
    stats = { ITEM_MOD_INTELLECT_SHORT = 6 }, lines = { { "Einzigartig" } } })
local RING_B = item(6, { name = "Ring B", equipLoc = "INVTYPE_FINGER", ilvl = 8,
    stats = { ITEM_MOD_INTELLECT_SHORT = 2 } })
local NEW_RING = item(105, { name = "Neuer Ring", equipLoc = "INVTYPE_FINGER", ilvl = 12,
    stats = { ITEM_MOD_INTELLECT_SHORT = 5 } })
local CLOAK = item(106, { name = "Umhang", equipLoc = "INVTYPE_CLOAK", ilvl = 5,
    stats = { RESISTANCE0_NAME = 8 } })
local LATE = item(107, { name = "Späte Robe", equipLoc = "INVTYPE_ROBE", ilvl = 15, loaded = false,
    stats = { ITEM_MOD_INTELLECT_SHORT = 9 } })
local USE_GOOD = item(108, { name = "Robe mit Effekt", equipLoc = "INVTYPE_ROBE", ilvl = 15,
    stats = { ITEM_MOD_INTELLECT_SHORT = 9, ITEM_MOD_STAMINA_SHORT = 4 }, lines = { { "Benutzen: Etwas Besonderes." } } })
local USE_WEAK = item(109, { name = "Schwache Effektrobe", equipLoc = "INVTYPE_ROBE", ilvl = 15,
    stats = { ITEM_MOD_INTELLECT_SHORT = 1 }, lines = { { "Benutzen: Etwas Besonderes." } } })
local OLD_WRIST = item(9, { name = "Alte Armschienen", equipLoc = "INVTYPE_WRIST", ilvl = 10,
    stats = { ITEM_MOD_INTELLECT_SHORT = 1 }, lines = { { "Trefferchance: Blitz." } } })
local NEW_WRIST = item(110, { name = "Neue Armschienen", equipLoc = "INVTYPE_WRIST", ilvl = 12,
    stats = { ITEM_MOD_INTELLECT_SHORT = 5 } })
local NOT_GEAR = item(111, { name = "Stoffballen", equipLoc = "", ilvl = 1, stats = {} })
local SHIRT = item(112, { name = "Hemd", equipLoc = "INVTYPE_BODY", ilvl = 1, stats = {} })
local SPELLPOWER = item(113, { name = "Zauberrobe", equipLoc = "INVTYPE_ROBE", ilvl = 15,
    stats = { ITEM_MOD_SPELL_POWER_SHORT = 10 } })
local MYSTERY = item(114, { name = "Seltsame Robe", equipLoc = "INVTYPE_ROBE", ilvl = 15,
    stats = { ITEM_MOD_INTELLECT_SHORT = 9, ITEM_MOD_SOMETHING_NEW_SHORT = 3 } })
local NO_TOOLTIP = item(115, { name = "Halbe Robe", equipLoc = "INVTYPE_ROBE", ilvl = 15, tooltipMissing = true,
    stats = { ITEM_MOD_INTELLECT_SHORT = 9 } })
-- Weapons
local SWORD = item(20, { name = "Schwert", equipLoc = "INVTYPE_WEAPON", ilvl = 10, classID = 2,
    stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10 } })
local DAGGER = item(21, { name = "Dolch", equipLoc = "INVTYPE_WEAPON", ilvl = 10, classID = 2,
    stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 8 } })
local GREATSWORD = item(120, { name = "Zweihänder", equipLoc = "INVTYPE_2HWEAPON", ilvl = 15, classID = 2,
    stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 15, ITEM_MOD_STRENGTH_SHORT = 6 } })
local OFFHAND = item(121, { name = "Linkshand", equipLoc = "INVTYPE_WEAPONOFFHAND", ilvl = 15, classID = 2,
    stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 9 } })
local NEW_SWORD = item(122, { name = "Neues Schwert", equipLoc = "INVTYPE_WEAPON", ilvl = 15, classID = 2,
    stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 9 } })
local OLD_BOW = item(30, { name = "Alter Bogen", equipLoc = "INVTYPE_RANGED", ilvl = 10, classID = 2,
    stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 5 } })
local NEW_BOW = item(130, { name = "Neuer Bogen", equipLoc = "INVTYPE_RANGED", ilvl = 15, classID = 2,
    stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10 } })

local function status(id) return gear.Evaluate(id).status end

-- Tests ------------------------------------------------------------------------------------------
print("-- character and weights --")
check("mage without talents is a caster", gear.DetectRole("MAGE"), "caster")
world.talents = { 0, 0, 5 }
check("warrior with protection points is a tank", gear.DetectRole("WARRIOR"), "tank")
world.talents = { 3, 7, 0 }
check("shaman with enhancement points is melee", gear.DetectRole("SHAMAN"), "melee")
local _, tree = gear.DetectRole("SHAMAN")
check("talent tree name read", tree, "Feuer")
world.talents = nil
check("warrior without talents is melee", gear.DetectRole("WARRIOR"), "melee")
near("warrior melee strength weight (2 AP per Strength)", gear.DefaultWeights("WARRIOR", "melee").str, 1.0)
near("rogue melee strength weight (1 AP per Strength)", gear.DefaultWeights("ROGUE", "melee").str, 0.5)
near("rogue melee agility weight", gear.DefaultWeights("ROGUE", "melee").agi, 0.9)
check("mage caster ignores strength", gear.DefaultWeights("MAGE", "caster").str, nil)
check("caster weighs spell damage", gear.DefaultWeights("MAGE", "caster").sp, 1.0)
check("healer weighs healing", gear.DefaultWeights("PRIEST", "healer").heal, 1.0)
local p = gear.Profile()
check("profile class automatic", p.class, "MAGE")
check("profile role automatic", p.role, "caster")
check("profile auto flag", p.roleAuto, true)
check("profile method default", p.method, "weights")
check("profile default weights", p.custom, false)

print("-- item data --")
fresh()
local data = gear.ItemData(NEW_ROBE)
check("stats mapped (int)", data.stats.int, 8)
check("stats mapped (armor)", data.stats.armor, 30)
check("no special effects", data.unrated, false)
local sp = gear.ItemData(SPELLPOWER)
check("combined spell power -> spell damage", sp.stats.sp, 10)
check("combined spell power -> healing", sp.stats.heal, 10)
check("unknown client stat marks item unrated", gear.ItemData(MYSTERY).unrated, true)
check("use effect marks item unrated", gear.ItemData(USE_GOOD).unrated, true)
check("tooltip not loaded -> no data", gear.ItemData(NO_TOOLTIP), nil)
check("unique line read", gear.ItemData(RING_A).unique, true)

print("-- usability --")
fresh()
world.equipped = { [5] = OLD_ROBE }
check("red armor line -> unusable", status(PLATE), "unusable")
check("unusable reason requirement", gear.Evaluate(PLATE).reason, "requirement")
check("required level above character -> unusable", gear.Evaluate(HIGH).reason, "level")
check("red level line alone does not count as requirement", gear.ItemData(HIGH).red, false)
world.level = 30
fresh()
check("level reached -> usable", status(HIGH), "upgrade")
world.level = 20
fresh()
check("shirt is not upgrade gear", status(SHIRT), "notgear")
check("non-equipment is not gear", status(NOT_GEAR), "notgear")
check("off-hand weapon without dual wield -> unusable", gear.Evaluate(OFFHAND).reason, "dualwield")

print("-- comparison --")
fresh()
world.equipped = { [5] = OLD_ROBE }
local result = gear.Evaluate(NEW_ROBE)
check("better robe is an upgrade", result.status, "upgrade")
check("compared with equipped chest", result.reference.parts[1].data.id, OLD_ROBE)
check("weaker robe is no upgrade", status(WEAK_ROBE), "none")
local w = gear.Profile().weights
local currentScore = 4 * w.int + 2 * w.sta + 20 * w.armor
local newScore = 8 * w.int + 5 * w.sta + 30 * w.armor
near("current score", result.current, currentScore)
near("new score", result.new, newScore)
near("percent", result.percent, (newScore - currentScore) / currentScore * 100)
local diffs = {}
for _, diff in ipairs(result.diffs) do diffs[diff.id] = diff.value end
check("diff armor", diffs.armor, 10)
check("diff intellect", diffs.int, 4)
check("diff stamina", diffs.sta, 3)
check("diff order starts with armor", result.diffs[1].id, "armor")

fresh()
world.equipped = {}
local empty = gear.Evaluate(CLOAK)
check("empty slot -> upgrade", empty.status, "upgrade")
check("empty slot flagged", empty.reference.empty, true)
check("empty slot note", empty.notes.emptySlot, true)

fresh()
world.equipped = { [11] = RING_A, [12] = RING_B }
local ring = gear.Evaluate(NEW_RING)
check("ring compared with both rings: upgrade over the weaker", ring.status, "upgrade")
check("ring reference is the weaker ring", ring.reference.parts[1].data.id, RING_B)
check("other ring listed", ring.others[1] and ring.others[1].parts[1].data.id, RING_A)
check("unique ring already equipped -> none", gear.Evaluate(RING_A).reason, "equipped")
world.equipped = { [11] = RING_A }
fresh()
check("one ring slot empty -> upgrade", gear.Evaluate(NEW_RING).reference.empty, true)

print("-- special effects --")
fresh()
world.equipped = { [5] = OLD_ROBE, [9] = OLD_WRIST }
local effect = gear.Evaluate(USE_GOOD)
check("better stats + use effect -> still upgrade", effect.status, "upgrade")
check("note on unrated new effects", effect.notes.newEffects, true)
check("worse stats + use effect -> uncertain, never upgrade", status(USE_WEAK), "uncertain")
local wrist = gear.Evaluate(NEW_WRIST)
check("equipped item with unrated proc -> uncertain", wrist.status, "uncertain")
check("note on unrated current effects", wrist.notes.currentEffects, true)
check("unknown stat with better known stats -> upgrade", status(MYSTERY), "upgrade")

print("-- loading --")
fresh()
world.equipped = { [5] = OLD_ROBE }
world.requests = {}
local late = gear.Result(LATE)
check("unloaded item -> pending", late.status, "pending")
check("pending requested from the client", world.requests[1], LATE)
check("pending noted", gear.HasPending(), true)
world.items[LATE].loaded = true
gear.ItemLoaded(LATE)
check("after loading: rated (pending was not cached)", gear.Result(LATE).status, "upgrade")
check("nothing pending any more", gear.HasPending(), false)
fresh()
world.items[OLD_ROBE].loaded = false
check("equipped item not loaded -> pending, not upgrade", status(NEW_ROBE), "pending")
world.items[OLD_ROBE].loaded = true

print("-- profile options --")
fresh()
world.equipped = { [5] = OLD_ROBE }
ForeverCraftGear.minUpgrade = 500
gear.Invalidate("profile")
local below = gear.Evaluate(NEW_ROBE)
check("below minimum improvement -> none", below.status, "none")
check("below minimum noted", below.notes.belowThreshold, true)
ForeverCraftGear.minUpgrade = nil
ForeverCraftGear.method = "ilvl"
gear.Invalidate("profile")
check("item level method: higher level -> upgrade", status(WEAK_ROBE), "upgrade")
near("item level method compares levels", gear.Evaluate(WEAK_ROBE).current, 10)
ForeverCraftGear.method = nil
ForeverCraftGear.useCustom = true
ForeverCraftGear.custom = { caster = { int = 0, sta = 0, armor = -1 } }
gear.Invalidate("profile")
check("custom weights used", gear.Profile().custom, true)
check("custom weights change the verdict", status(NEW_ROBE), "none")
ForeverCraftGear.useCustom = nil
ForeverCraftGear.custom = nil
ForeverCraftGear.role = "tank"
gear.Invalidate("profile")
check("manual role", gear.Profile().role, "tank")
check("manual role is not automatic", gear.Profile().roleAuto, false)
ForeverCraftGear.role = nil
gear.Invalidate("profile")

print("-- cache and invalidation --")
fresh()
world.equipped = { [5] = OLD_ROBE }
check("cached result", gear.Result(NEW_ROBE).status, "upgrade")
world.equipped = { [5] = NEW_ROBE }
check("cache kept until an event", gear.Result(NEW_ROBE).status, "upgrade")
gear.Invalidate("equipment")
check("equipment change recalculates", gear.Result(NEW_ROBE).status, "none")

print("-- weapons --")
world.class, world.className = "WARRIOR", "Krieger"
fresh()
world.equipped = { [16] = SWORD, [17] = DAGGER }
world.spells[674] = true
local twoHand = gear.Evaluate(GREATSWORD)
check("two-hander compared with main and off hand", #twoHand.reference.parts, 2)
local mw = gear.Profile().weights
near("two-hander reference score (off hand at half damage)", twoHand.current, 10 * mw.dps + 8 * 0.5 * mw.dps)
check("two-hander verdict", twoHand.status, "upgrade")
local oneHand = gear.Evaluate(NEW_SWORD)
check("one-hander with dual wield compares both hands", oneHand.reference.slot, 17)
world.spells[674] = nil
fresh()
check("one-hander without dual wield compares main hand only", gear.Evaluate(NEW_SWORD).reference.slot, 16)
check("off-hand weapon usable with dual wield", (function()
    world.spells[674] = true
    fresh()
    return gear.Evaluate(OFFHAND).status ~= "unusable"
end)(), true)
world.equipped = { [16] = GREATSWORD }
fresh()
local offWithTwoHand = gear.Evaluate(OFFHAND)
check("off hand while a two-hander is worn is not an empty slot", offWithTwoHand.reference.empty, false)
check("off hand alone does not beat the two-hander", offWithTwoHand.status, "none")

world.class, world.className = "HUNTER", "Jäger"
fresh()
world.equipped = { [18] = OLD_BOW }
local bow = gear.Evaluate(NEW_BOW)
check("ranged weapon uses ranged DPS weight", bow.status, "upgrade")
near("ranged weapon score", bow.new, 10 * gear.Profile().weights.rdps)

print("-- recipes --")
fresh()
world.class, world.className = "MAGE", "Magier"
world.equipped = { [5] = OLD_ROBE }
recipes[501], recipes[502], recipes[503] = NEW_ROBE, NOT_GEAR, WEAK_ROBE
check("learned recipe of an upgrade", gear.IsUpgrade({ recipeID = 501, learned = true }), true)
check("unlearned recipe never counts", gear.IsUpgrade({ recipeID = 501, learned = false }), false)
check("recipe without gear output", gear.RecipeResult({ recipeID = 502, learned = true }), nil)
check("learned recipe without upgrade", gear.IsUpgrade({ recipeID = 503, learned = true }), false)
check("recipe without output item", gear.RecipeResult({ recipeID = 999, learned = true }), nil)

print("-- formatting --")
check("German decimal separator", gear.FormatNumber(33.333, 1), "33,3")
check("whole numbers without decimals", gear.FormatNumber(24.0, 1), "24")
check("rounding", gear.FormatNumber(2.5, 0), "3")
check("client label used", gear.StatLabel("int"), "Intelligenz")
check("own label for school damage", gear.StatLabel("spSchool"), "Zauberschaden (eine Schule)")
check("fallback label", gear.StatLabel("agi"), "Agility")

print("")
if failures == 0 then
    print(("ALL OK (%d checks)"):format(total))
    os.exit(0)
else
    print(("%d FAILURE(S) of %d"):format(failures, total))
    os.exit(1)
end
