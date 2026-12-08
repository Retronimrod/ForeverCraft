local _, addon = ...
-- Personal gear upgrades among the character's learned recipes (logic only; GearUI.lua draws).
--
-- Data sources, all read from the client, nothing guessed:
--   * Attributes: C_Item.GetItemStats / GetItemStats (Forever reports combat ratings as rating
--     points, e.g. "+14 critical strike rating" = 14).
--   * Item info: GetItemInfo (equip slot, item level, required level, class/subclass).
--   * One hidden tooltip scan per item: red requirement lines (class, armor or weapon skill,
--     profession, ...; the level line is checked separately), "Unique", and special effect
--     lines (Use:/Equip:/Chance on hit:/Set:) that the stat table may not represent.
-- An item whose data is not loaded yet is "pending": never an upgrade, never a downgrade.
-- Weights are recommendations (see defaultWeights) and can be changed per character and role.

local gear = {}
addon.gear = gear

gear.ROLES = { "tank", "healer", "melee", "ranged", "caster" }
gear.METHODS = { "weights", "ilvl" }
gear.THRESHOLDS = { 0, 1, 2, 5, 10, 15, 20 }
gear.ARROW = "Interface\\AddOns\\ForeverCraft\\Art\\UpgradeArrow"

-- Attributes -------------------------------------------------------------------------------------
-- Client stat key -> attribute ID. Combined spell power (ITEM_MOD_SPELL_POWER_SHORT) counts for
-- spell damage and healing alike and is handled in readStats.
local STAT_KEYS = {
    ITEM_MOD_STRENGTH_SHORT = "str", ITEM_MOD_AGILITY_SHORT = "agi", ITEM_MOD_STAMINA_SHORT = "sta",
    ITEM_MOD_INTELLECT_SHORT = "int", ITEM_MOD_SPIRIT_SHORT = "spi", RESISTANCE0_NAME = "armor",
    ITEM_MOD_ATTACK_POWER_SHORT = "ap", ITEM_MOD_MELEE_ATTACK_POWER_SHORT = "ap",
    ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rap",
    ITEM_MOD_CRIT_RATING_SHORT = "crit", ITEM_MOD_CRIT_MELEE_RATING_SHORT = "crit",
    ITEM_MOD_CRIT_RANGED_RATING_SHORT = "crit", ITEM_MOD_CRIT_SPELL_RATING_SHORT = "spellCrit",
    ITEM_MOD_HIT_RATING_SHORT = "hit", ITEM_MOD_HIT_MELEE_RATING_SHORT = "hit",
    ITEM_MOD_HIT_RANGED_RATING_SHORT = "hit", ITEM_MOD_HIT_SPELL_RATING_SHORT = "spellHit",
    ITEM_MOD_HASTE_RATING_SHORT = "haste", ITEM_MOD_EXPERTISE_RATING_SHORT = "expertise",
    ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT = "armorPen",
    ITEM_MOD_DODGE_RATING_SHORT = "dodge", ITEM_MOD_PARRY_RATING_SHORT = "parry",
    ITEM_MOD_BLOCK_RATING_SHORT = "block", ITEM_MOD_BLOCK_VALUE_SHORT = "blockValue",
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "defense",
    ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "sp", ITEM_MOD_SPELL_HEALING_DONE_SHORT = "heal",
    ITEM_MOD_ARCANE_SPELL_DAMAGE_DONE_SHORT = "spSchool", ITEM_MOD_FIRE_SPELL_DAMAGE_DONE_SHORT = "spSchool",
    ITEM_MOD_FROST_SPELL_DAMAGE_DONE_SHORT = "spSchool", ITEM_MOD_HOLY_SPELL_DAMAGE_DONE_SHORT = "spSchool",
    ITEM_MOD_NATURE_SPELL_DAMAGE_DONE_SHORT = "spSchool", ITEM_MOD_SHADOW_SPELL_DAMAGE_DONE_SHORT = "spSchool",
    ITEM_MOD_MANA_REGENERATION_SHORT = "mp5", ITEM_MOD_POWER_REGEN0_SHORT = "mp5",
    ITEM_MOD_HEALTH_REGEN_SHORT = "hp5", ITEM_MOD_HEALTH_REGENERATION_SHORT = "hp5",
    ITEM_MOD_HEALTH_SHORT = "health", ITEM_MOD_MANA_SHORT = "mana",
    ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "dps",
    RESISTANCE1_NAME = "resHoly", RESISTANCE2_NAME = "resFire", RESISTANCE3_NAME = "resNature",
    RESISTANCE4_NAME = "resFrost", RESISTANCE5_NAME = "resShadow", RESISTANCE6_NAME = "resArcane",
}
local COMBINED_SPELL_POWER = "ITEM_MOD_SPELL_POWER_SHORT"

-- Display order; `key` is the client's own localized label (global string), `fallback` is used
-- only when the client has none.
gear.STATS = {
    { id = "armor", key = "RESISTANCE0_NAME", fallback = "Armor" },
    { id = "str", key = "ITEM_MOD_STRENGTH_SHORT", fallback = "Strength" },
    { id = "agi", key = "ITEM_MOD_AGILITY_SHORT", fallback = "Agility" },
    { id = "sta", key = "ITEM_MOD_STAMINA_SHORT", fallback = "Stamina" },
    { id = "int", key = "ITEM_MOD_INTELLECT_SHORT", fallback = "Intellect" },
    { id = "spi", key = "ITEM_MOD_SPIRIT_SHORT", fallback = "Spirit" },
    { id = "ap", key = "ITEM_MOD_ATTACK_POWER_SHORT", fallback = "Attack Power" },
    { id = "rap", key = "ITEM_MOD_RANGED_ATTACK_POWER_SHORT", fallback = "Ranged Attack Power" },
    { id = "crit", key = "ITEM_MOD_CRIT_RATING_SHORT", fallback = "Critical Strike" },
    { id = "hit", key = "ITEM_MOD_HIT_RATING_SHORT", fallback = "Hit" },
    { id = "spellCrit", key = "ITEM_MOD_CRIT_SPELL_RATING_SHORT", fallback = "Spell Critical Strike" },
    { id = "spellHit", key = "ITEM_MOD_HIT_SPELL_RATING_SHORT", fallback = "Spell Hit" },
    { id = "haste", key = "ITEM_MOD_HASTE_RATING_SHORT", fallback = "Haste" },
    { id = "expertise", key = "ITEM_MOD_EXPERTISE_RATING_SHORT", fallback = "Expertise" },
    { id = "armorPen", key = "ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT", fallback = "Armor Penetration" },
    { id = "sp", key = "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT", fallback = "Spell Damage" },
    { id = "heal", key = "ITEM_MOD_SPELL_HEALING_DONE_SHORT", fallback = "Healing" },
    { id = "spSchool", text = "gearStat_spSchool" },
    { id = "mp5", key = "ITEM_MOD_MANA_REGENERATION_SHORT", fallback = "Mana Regeneration" },
    { id = "hp5", key = "ITEM_MOD_HEALTH_REGEN_SHORT", fallback = "Health Regeneration" },
    { id = "health", key = "ITEM_MOD_HEALTH_SHORT", fallback = "Health" },
    { id = "mana", key = "ITEM_MOD_MANA_SHORT", fallback = "Mana" },
    { id = "defense", key = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", fallback = "Defense" },
    { id = "dodge", key = "ITEM_MOD_DODGE_RATING_SHORT", fallback = "Dodge" },
    { id = "parry", key = "ITEM_MOD_PARRY_RATING_SHORT", fallback = "Parry" },
    { id = "block", key = "ITEM_MOD_BLOCK_RATING_SHORT", fallback = "Block" },
    { id = "blockValue", key = "ITEM_MOD_BLOCK_VALUE_SHORT", fallback = "Block Value" },
    { id = "dps", key = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT", fallback = "Damage per Second" },
    { id = "rdps", text = "gearStat_rdps" },
    { id = "resFire", key = "RESISTANCE2_NAME", fallback = "Fire Resistance" },
    { id = "resNature", key = "RESISTANCE3_NAME", fallback = "Nature Resistance" },
    { id = "resFrost", key = "RESISTANCE4_NAME", fallback = "Frost Resistance" },
    { id = "resShadow", key = "RESISTANCE5_NAME", fallback = "Shadow Resistance" },
    { id = "resArcane", key = "RESISTANCE6_NAME", fallback = "Arcane Resistance" },
    { id = "resHoly", key = "RESISTANCE1_NAME", fallback = "Holy Resistance" },
}
local STAT_BY_ID = {}
for index, stat in ipairs(gear.STATS) do
    stat.order = index
    STAT_BY_ID[stat.id] = stat
end

-- Attributes every item tooltip shows as plain stats; anything else usually comes from an
-- "Equip:" line, which is how unrepresented equip effects are detected.
local BASE_STATS = {
    str = true, agi = true, sta = true, int = true, spi = true, armor = true, dps = true,
    resFire = true, resNature = true, resFrost = true, resShadow = true, resArcane = true, resHoly = true,
}

local function text(key)
    local L = addon.GetText and addon.GetText() or {}
    local fallback = addon.strings and addon.strings.enUS or {}
    return L[key] or fallback[key] or key
end

function gear.StatLabel(id)
    local stat = STAT_BY_ID[id]
    if not stat then
        local value = _G[id]
        return type(value) == "string" and value ~= "" and not value:find("%", 1, true) and value or id
    end
    if stat.text then return text(stat.text) end
    local value = _G[stat.key]
    if type(value) == "string" and value ~= "" and not value:find("%", 1, true) then return value end
    return stat.fallback
end

-- Default weights (recommendations) -------------------------------------------------------------
-- Per point as the client reports it; combat ratings per rating point; weapon DPS per 1 DPS.
-- Built from classic mechanics (attack power per Strength/Agility per class, 14 attack power
-- = 1 weapon DPS) and the role's priorities while levelling. These are NOT verified WoW Forever
-- values and NOT taken from modern retail; the settings label them as recommendations.
local AP_PER_STR = { WARRIOR = 2, PALADIN = 2, SHAMAN = 2, DRUID = 2 }
local AP_PER_AGI = { ROGUE = 1, HUNTER = 1 }
local MANA_CLASS = {
    PALADIN = true, HUNTER = true, PRIEST = true, SHAMAN = true, MAGE = true, WARLOCK = true, DRUID = true,
}
local SPIRIT_CASTER = { PRIEST = 0.6, MAGE = 0.6, WARLOCK = 0.6, DRUID = 0.4, SHAMAN = 0.35, PALADIN = 0.2 }
local SPIRIT_HEALER = { PRIEST = 0.7, DRUID = 0.7, SHAMAN = 0.35, PALADIN = 0.2 }

local function resist(weights, value)
    for _, id in ipairs({ "resFire", "resNature", "resFrost", "resShadow", "resArcane", "resHoly" }) do
        weights[id] = value
    end
end

function gear.DefaultWeights(class, role)
    local apStr, apAgi = AP_PER_STR[class] or 1, AP_PER_AGI[class] or 0
    local mana = MANA_CLASS[class]
    local w
    if role == "tank" then
        w = { sta = 1.0, armor = 0.12, defense = 1.2, dodge = 1.0, parry = 0.8, block = 0.5, blockValue = 0.35,
            str = 0.3 * apStr, agi = 0.7, ap = 0.15, hit = 0.5, expertise = 0.5, crit = 0.2, haste = 0.2,
            dps = 2.5, rdps = 0.3, health = 0.1 }
        if class == "PALADIN" then w.int, w.mp5, w.sp = 0.2, 0.4, 0.2 end
        resist(w, 0.1)
    elseif role == "healer" then
        w = { heal = 1.0, sp = 0.1, int = 0.8, spi = SPIRIT_HEALER[class] or 0.5, mp5 = 1.4, sta = 0.3,
            crit = 0.3, spellCrit = 0.3, haste = 0.3, armor = 0.005, mana = 0.05, health = 0.03 }
        resist(w, 0.05)
    elseif role == "ranged" then
        w = { agi = 1.0, rap = 0.45, ap = 0.4, str = 0.05, sta = 0.45, crit = 0.7, hit = 0.8, haste = 0.45,
            armorPen = 0.25, rdps = 4.0, dps = 0.5, armor = 0.02, health = 0.045, spi = 0.1 }
        if mana then w.int, w.mp5 = 0.3, 0.4 end
        resist(w, 0.05)
    elseif role == "caster" then
        w = { sp = 1.0, spSchool = 0.5, int = 0.6, spi = SPIRIT_CASTER[class] or 0.5, sta = 0.5, crit = 0.6,
            spellCrit = 0.6, hit = 0.8, spellHit = 0.8, haste = 0.6, mp5 = 0.8, rdps = 1.5, armor = 0.005,
            health = 0.05, mana = 0.04 }
        resist(w, 0.05)
    else -- melee
        w = { str = 0.5 * apStr, agi = 0.5 * apAgi + 0.4, ap = 0.5, sta = 0.4, armor = 0.02, crit = 0.7,
            hit = 0.8, haste = 0.45, expertise = 0.6, armorPen = 0.25, dps = 7.0, rdps = 0.5, defense = 0.1,
            dodge = 0.1, parry = 0.1, health = 0.04, spi = 0.05 }
        if mana then w.int, w.mp5 = 0.15, 0.3 end
        if class == "SHAMAN" then w.sp = 0.05 end
        resist(w, 0.05)
    end
    return w
end

-- Character -------------------------------------------------------------------------------------
-- Talent tree index -> role (classic tree order, as the Forever client lists the trees).
local TREE_ROLES = {
    WARRIOR = { "melee", "melee", "tank" }, PALADIN = { "healer", "tank", "melee" },
    HUNTER = { "ranged", "ranged", "ranged" }, ROGUE = { "melee", "melee", "melee" },
    PRIEST = { "healer", "healer", "caster" }, SHAMAN = { "caster", "melee", "healer" },
    MAGE = { "caster", "caster", "caster" }, WARLOCK = { "caster", "caster", "caster" },
    DRUID = { "caster", "melee", "healer" },
}
-- Without talent points (below level 10).
local CLASS_ROLE = {
    WARRIOR = "melee", PALADIN = "melee", HUNTER = "ranged", ROGUE = "melee", PRIEST = "caster",
    SHAMAN = "melee", MAGE = "caster", WARLOCK = "caster", DRUID = "caster",
}

function gear.PlayerClass()
    if not UnitClass then return nil end
    local name, file = UnitClass("player")
    return file, name
end

local function talentTree()
    if type(GetNumTalentTabs) ~= "function" or type(GetNumTalents) ~= "function"
        or type(GetTalentInfo) ~= "function" then return nil end
    local ok, tabs = pcall(GetNumTalentTabs)
    if not ok or type(tabs) ~= "number" then return nil end
    local best, bestPoints = nil, 0
    for tab = 1, tabs do
        local points = 0
        local counted, count = pcall(GetNumTalents, tab)
        if counted and type(count) == "number" then
            for index = 1, count do
                local read, _, _, _, _, rank = pcall(GetTalentInfo, tab, index)
                if read and type(rank) == "number" then points = points + rank end
            end
        end
        if points > bestPoints then best, bestPoints = tab, points end
    end
    if not best then return nil end
    local name
    if type(GetTalentTabInfo) == "function" then
        local read, a, b = pcall(GetTalentTabInfo, best)
        if read then name = type(a) == "string" and a or type(b) == "string" and b or nil end
    end
    return best, name, bestPoints
end

-- -> role, tree name (or nil), tree index (or nil)
function gear.DetectRole(class)
    local tree, name = talentTree()
    local roles = TREE_ROLES[class or ""]
    if tree and roles and roles[tree] then return roles[tree], name, tree end
    return CLASS_ROLE[class or ""] or "melee", name, tree
end

local function knowsSpell(spellID)
    if IsPlayerSpell then
        local ok, known = pcall(IsPlayerSpell, spellID)
        if ok and known then return true end
    end
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
        if ok and known then return true end
    end
    return false
end

local DUAL_WIELD = 674
function gear.CanDualWield()
    return knowsSpell(DUAL_WIELD)
end

-- Profile (SavedVariablesPerCharacter ForeverCraftGear) ------------------------------------------
local function charDB()
    if type(ForeverCraftGear) ~= "table" then ForeverCraftGear = {} end
    return ForeverCraftGear
end
gear.CharDB = charDB

local profile
function gear.Profile()
    if profile then return profile end
    local db = charDB()
    local class, className = gear.PlayerClass()
    local detected, treeName = gear.DetectRole(class)
    local role = db.role
    local valid = false
    for _, value in ipairs(gear.ROLES) do if value == role then valid = true end end
    if not valid then role = nil end
    local method = db.method == "ilvl" and "ilvl" or "weights"
    local custom = db.useCustom == true and type(db.custom) == "table" and type(db.custom[role or detected]) == "table"
    local defaults = gear.DefaultWeights(class, role or detected)
    local weights = defaults
    if custom then
        weights = {}
        for id, value in pairs(defaults) do weights[id] = value end
        for id, value in pairs(db.custom[role or detected]) do
            if type(value) == "number" then weights[id] = value end
        end
    end
    local minUpgrade = tonumber(db.minUpgrade) or 0
    profile = {
        class = class, className = className, role = role or detected, roleAuto = role == nil,
        detectedRole = detected, tree = treeName, method = method, custom = custom and true or false,
        minUpgrade = minUpgrade >= 0 and minUpgrade or 0, weights = weights, defaults = defaults,
    }
    return profile
end

-- Item data -------------------------------------------------------------------------------------
local itemCache = {}
local pendingItems = {}

local function getInfo(item)
    if not (C_Item and C_Item.GetItemInfo) then return nil end
    return C_Item.GetItemInfo(item)
end

local function requestItem(item)
    local id = type(item) == "number" and item or tonumber(tostring(item):match("item:(%d+)"))
    if not id or pendingItems[id] then return end
    pendingItems[id] = true
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
end

local function readStats(link)
    if not (C_Item and C_Item.GetItemStats) then return nil end
    local ok, raw = pcall(C_Item.GetItemStats, link)
    if not ok or type(raw) ~= "table" then return nil end
    local stats, unknown = {}, {}
    for key, value in pairs(raw) do
        if type(value) == "number" and value ~= 0 then
            local id = STAT_KEYS[key]
            if id then
                stats[id] = (stats[id] or 0) + value
            elseif key == COMBINED_SPELL_POWER then
                stats.sp = (stats.sp or 0) + value
                stats.heal = (stats.heal or 0) + value
            else
                unknown[key] = value
            end
        end
    end
    return stats, unknown
end

local scanner, levelPattern
-- "NotGameTooltip" prefix: ForeverCraft's own tooltip additions skip this hidden scanner.
local SCANNER_NAME = "NotGameTooltipForeverCraftGearScan"

local function prefixOf(global, fallback)
    local value = _G[global]
    if type(value) ~= "string" or value == "" then value = fallback end
    return (value:gsub("%%s.*$", ""))
end

-- -> scan table or nil while the tooltip is not loaded for this very item
local function scanTooltip(link, name)
    if not scanner then
        if not CreateFrame then return nil end
        scanner = CreateFrame("GameTooltip", SCANNER_NAME, nil, "GameTooltipTemplate")
        local format = _G.ITEM_MIN_LEVEL
        if type(format) == "string" then
            local escaped = format:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0")
            levelPattern = "^" .. escaped:gsub("%%d", "(%%d+)") .. "$"
        end
    end
    scanner:SetOwner(UIParent, "ANCHOR_NONE")
    scanner:ClearLines()
    local ok = pcall(scanner.SetHyperlink, scanner, link)
    if not ok or scanner:NumLines() == 0 then scanner:Hide() return nil end
    local first = _G[SCANNER_NAME .. "TextLeft1"]
    if not first or first:GetText() ~= name then scanner:Hide() return nil end
    local triggers = {
        use = prefixOf("ITEM_SPELL_TRIGGER_ONUSE", "Use:"),
        equip = prefixOf("ITEM_SPELL_TRIGGER_ONEQUIP", "Equip:"),
        proc = prefixOf("ITEM_SPELL_TRIGGER_ONPROC", "Chance on hit:"),
        set = prefixOf("ITEM_SET_BONUS", "Set: %s"),
    }
    local unique = prefixOf("ITEM_UNIQUE", "Unique")
    local result = { red = false, unique = false, use = 0, equip = 0, proc = 0, set = 0 }
    for index = 2, scanner:NumLines() do
        for _, side in ipairs({ "Left", "Right" }) do
            local line = _G[SCANNER_NAME .. "Text" .. side .. index]
            local value = line and line:IsShown() and line:GetText()
            if value and value ~= "" then
                if not (levelPattern and value:match(levelPattern)) then
                    local r, g, b = line:GetTextColor()
                    if r and r > 0.99 and g < 0.15 and b < 0.15 then result.red = true end
                end
                if side == "Left" then
                    for kind, prefix in pairs(triggers) do
                        if prefix ~= "" and value:sub(1, #prefix) == prefix then result[kind] = result[kind] + 1 end
                    end
                    if value:sub(1, #unique) == unique then result.unique = true end
                end
            end
        end
    end
    scanner:Hide()
    return result
end

-- Item data for an item ID or link, or nil while anything is not loaded yet.
function gear.ItemData(item)
    if not item then return nil end
    local key = type(item) == "number" and ("item:" .. item) or item
    local cached = itemCache[key]
    if cached then return cached end
    local name, _, quality, itemLevel, requiredLevel, _, _, _, equipLoc, icon, _, classID, subclassID = getInfo(key)
    if not name then requestItem(item) return nil end
    local stats, unknown = readStats(key)
    if not stats then requestItem(item) return nil end
    local scan = scanTooltip(key, name)
    if not scan then requestItem(item) return nil end
    local effective = itemLevel
    local levelOf = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
    if levelOf then
        local ok, value = pcall(levelOf, key)
        if ok and type(value) == "number" and value > 0 then effective = value end
    end
    local nonBase = 0
    for id in pairs(stats) do
        if not BASE_STATS[id] then nonBase = nonBase + 1 end
    end
    local data = {
        key = key, id = tonumber(key:match("item:(%d+)")), name = name, quality = quality, icon = icon,
        equipLoc = equipLoc or "", classID = classID, subclassID = subclassID,
        itemLevel = effective or 0, requiredLevel = requiredLevel or 0,
        stats = stats, unknown = unknown, nonBase = nonBase,
        red = scan.red, unique = scan.unique, use = scan.use, equip = scan.equip, proc = scan.proc, set = scan.set,
    }
    -- Effects the stat table may not represent: use/proc/set lines always, equip lines when
    -- there are more of them than non-basic attributes.
    data.unrated = data.use > 0 or data.proc > 0 or data.set > 0 or data.equip > nonBase or next(unknown) ~= nil
    itemCache[key] = data
    if data.id then pendingItems[data.id] = nil end
    return data
end

-- Slots -----------------------------------------------------------------------------------------
local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 },
    INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 },
    INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}
gear.SLOTS = SLOTS

function gear.IsGear(equipLoc)
    return SLOTS[equipLoc or ""] ~= nil
end

local function equipped(slot)
    return GetInventoryItemLink and GetInventoryItemLink("player", slot) or nil
end

-- Stats as they count in a slot: ranged-slot DPS is ranged weapon DPS, an off-hand weapon hits
-- for half damage.
local function slotStats(data, slot, target)
    target = target or {}
    for id, value in pairs(data.stats) do
        if id == "dps" and slot == 18 then
            target.rdps = (target.rdps or 0) + value
        elseif id == "dps" and slot == 17 then
            target.dps = (target.dps or 0) + value * 0.5
        else
            target[id] = (target[id] or 0) + value
        end
    end
    return target
end

function gear.Score(stats, weights)
    local total = 0
    for id, value in pairs(stats) do total = total + value * (weights[id] or 0) end
    return total
end

-- Usability -------------------------------------------------------------------------------------
-- -> true or false, reason ("slot", "level", "requirement", "dualwield")
function gear.Usable(data)
    if not data or not SLOTS[data.equipLoc] then return false, "slot" end
    local level = UnitLevel and UnitLevel("player") or 0
    if (data.requiredLevel or 0) > level then return false, "level" end
    if data.red then return false, "requirement" end
    if data.equipLoc == "INVTYPE_WEAPONOFFHAND" and not gear.CanDualWield() then return false, "dualwield" end
    return true
end

-- Evaluation ------------------------------------------------------------------------------------
-- Result: { status = "upgrade" | "uncertain" | "none" | "unusable" | "pending" | "notgear",
--   reason, data, reference = { slot, parts = { { slot, data } }, empty }, current, new,
--   percent, diffs = { { id, value } }, notes = { key = true }, others = { { slot, data, score } } }
local results = {}

local function candidateSlots(data)
    local slots = SLOTS[data.equipLoc]
    if data.equipLoc == "INVTYPE_WEAPON" then
        if not gear.CanDualWield() then return { 16 } end
        -- A shield or held-in-off-hand item stays; a one-hander then only replaces the main hand.
        local link = equipped(17)
        local offhand = link and gear.ItemData(link)
        if offhand and offhand.equipLoc ~= "INVTYPE_WEAPON" and offhand.equipLoc ~= "INVTYPE_WEAPONOFFHAND" then
            return { 16 }
        end
    end
    return slots
end

-- One possible reference: the items the new one would replace in `slot`. nil while loading.
local function reference(data, slot)
    if data.equipLoc == "INVTYPE_2HWEAPON" then
        local parts = {}
        for _, part in ipairs({ 16, 17 }) do
            local link = equipped(part)
            if link then
                local current = gear.ItemData(link)
                if not current then return nil end
                parts[#parts + 1] = { slot = part, data = current }
            end
        end
        return { slot = 16, parts = parts, empty = #parts == 0 }
    end
    local link = equipped(slot)
    if not link and slot == 17 then
        -- An off-hand slot left empty by an equipped two-hander is not free.
        local main = equipped(16)
        local mainData = main and gear.ItemData(main)
        if main and not mainData then return nil end
        if mainData and mainData.equipLoc == "INVTYPE_2HWEAPON" then
            return { slot = 17, parts = { { slot = 16, data = mainData } }, empty = false }
        end
    end
    if not link then return { slot = slot, parts = {}, empty = true } end
    local current = gear.ItemData(link)
    if not current then return nil end
    return { slot = slot, parts = { { slot = slot, data = current } }, empty = false }
end

local function valueOf(ref, newData, method, weights)
    if method == "ilvl" then
        if ref then
            local best = 0
            for _, part in ipairs(ref.parts) do best = math.max(best, part.data.itemLevel or 0) end
            return best
        end
        return newData.itemLevel or 0
    end
    if ref then
        local stats = {}
        for _, part in ipairs(ref.parts) do slotStats(part.data, part.slot, stats) end
        return gear.Score(stats, weights)
    end
    return nil
end

function gear.Evaluate(item)
    local data = gear.ItemData(item)
    if not data then return { status = "pending" } end
    if not SLOTS[data.equipLoc] then return { status = "notgear", data = data } end
    local usable, why = gear.Usable(data)
    if not usable then return { status = "unusable", reason = why, data = data } end
    local p = gear.Profile()
    local refs = {}
    for _, slot in ipairs(candidateSlots(data)) do
        local ref = reference(data, slot)
        if not ref then return { status = "pending", data = data } end
        refs[#refs + 1] = ref
    end
    if data.unique then
        for _, ref in ipairs(refs) do
            for _, part in ipairs(ref.parts) do
                if part.data.id and part.data.id == data.id then
                    return { status = "none", reason = "equipped", data = data, reference = ref, notes = {} }
                end
            end
        end
    end
    local result = { data = data, notes = {}, others = {}, method = p.method }
    -- The weakest equipped item is the one worth replacing; an empty slot wins outright.
    local chosen, chosenValue
    for _, ref in ipairs(refs) do
        local value = ref.empty and -math.huge or valueOf(ref, data, p.method, p.weights)
        ref.value = value
        if not chosen or value < chosenValue then chosen, chosenValue = ref, value end
    end
    for _, ref in ipairs(refs) do
        if ref ~= chosen and not ref.empty then result.others[#result.others + 1] = ref end
    end
    result.reference = chosen
    local newValue
    if p.method == "ilvl" then
        newValue = data.itemLevel or 0
    else
        newValue = gear.Score(slotStats(data, chosen.slot), p.weights)
    end
    result.new = newValue
    -- Attribute differences (raw client values) for the tooltip.
    local before = {}
    for _, part in ipairs(chosen.parts) do
        for id, value in pairs(part.data.stats) do before[id] = (before[id] or 0) + value end
    end
    local seen, diffs = {}, {}
    for id, value in pairs(data.stats) do
        seen[id] = true
        local delta = value - (before[id] or 0)
        if math.abs(delta) > 1e-6 then diffs[#diffs + 1] = { id = id, value = delta } end
    end
    for id, value in pairs(before) do
        if not seen[id] and math.abs(value) > 1e-6 then diffs[#diffs + 1] = { id = id, value = -value } end
    end
    table.sort(diffs, function(a, b)
        local oa = STAT_BY_ID[a.id] and STAT_BY_ID[a.id].order or 999
        local ob = STAT_BY_ID[b.id] and STAT_BY_ID[b.id].order or 999
        if oa ~= ob then return oa < ob end
        return a.id < b.id
    end)
    result.diffs = diffs

    local refUnrated = false
    for _, part in ipairs(chosen.parts) do
        if part.data.unrated then refUnrated = true end
    end
    if data.unrated then result.notes.newEffects = true end
    if refUnrated then result.notes.currentEffects = true end

    if chosen.empty then
        result.status = "upgrade"
        result.notes.emptySlot = true
        return result
    end
    result.current = chosenValue
    local better = newValue > chosenValue + 1e-6
    if better and chosenValue > 0 then
        result.percent = (newValue - chosenValue) / chosenValue * 100
        if result.percent + 1e-9 < p.minUpgrade then
            better = false
            result.notes.belowThreshold = true
        end
    end
    if better then
        result.status = refUnrated and "uncertain" or "upgrade"
    elseif data.unrated then
        result.status = "uncertain"
    else
        result.status = "none"
    end
    return result
end

-- Cached by item; pending results are never cached.
function gear.Result(itemID)
    if not itemID then return nil end
    local cached = results[itemID]
    if cached then return cached end
    local result = gear.Evaluate(itemID)
    if result.status ~= "pending" then results[itemID] = result end
    return result
end

function gear.HasPending()
    return next(pendingItems) ~= nil
end

-- Recipes ---------------------------------------------------------------------------------------
local outputs = {} -- recipeID -> itemID or false (outputs never change)

function gear.RecipeOutput(recipeID)
    local known = outputs[recipeID]
    if known ~= nil then return known or nil end
    local trade = C_TradeSkillUI
    if not trade or not trade.GetRecipeSchematic then return nil end
    local ok, schematic = pcall(trade.GetRecipeSchematic, recipeID, false)
    if not ok or type(schematic) ~= "table" then return nil end
    local output = schematic.outputItemID
    if type(output) ~= "number" or output < 1 then output = false end
    outputs[recipeID] = output
    return output or nil
end

-- Only learned recipes of equipment count; the materials do not matter here.
function gear.RecipeResult(recipeInfo)
    if type(recipeInfo) ~= "table" or not recipeInfo.learned or not recipeInfo.recipeID then return nil end
    if recipeInfo.isRecraft then return nil end
    local output = gear.RecipeOutput(recipeInfo.recipeID)
    if not output then return nil end
    local instant = C_Item and C_Item.GetItemInfoInstant
    if instant then
        local ok, _, _, _, equipLoc = pcall(instant, output)
        if ok and equipLoc ~= nil and not SLOTS[equipLoc] then return nil end
    end
    return gear.Result(output), output
end

function gear.IsUpgrade(recipeInfo)
    local result = gear.RecipeResult(recipeInfo)
    return result ~= nil and result.status == "upgrade"
end

-- Invalidation ----------------------------------------------------------------------------------
-- kinds: "equipment" (results), "profile" (results + profile), "talents" (results + profile),
-- "character" (items + results + profile: level, skills, proficiencies), "recipes" (outputs).
function gear.Invalidate(kind)
    if kind == "recipes" then
        outputs = {}
        return
    end
    results = {}
    if kind ~= "equipment" then profile = nil end
    if kind == "character" then
        -- Items still waiting are requested again when they are needed next.
        itemCache, pendingItems = {}, {}
    end
end

-- Pending item data arrived: only results that were waiting can change, and those were never
-- cached, so nothing has to be cleared.
function gear.ItemLoaded(itemID)
    if itemID then pendingItems[itemID] = nil end
end

-- Formatting helpers shared by the UI -----------------------------------------------------------
function gear.FormatNumber(value, decimals)
    local L = addon.GetText and addon.GetText() or {}
    local separator = L.craftDecimal or "."
    local rounded
    if decimals and decimals > 0 then
        rounded = ("%." .. decimals .. "f"):format(value)
        rounded = rounded:gsub("%.?0+$", "")
    else
        rounded = tostring(math.floor(value + 0.5))
    end
    return (rounded:gsub("%.", separator))
end
