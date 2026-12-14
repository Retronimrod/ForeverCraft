-- Tests for the recipe collection (logic and a smoke run of the page) with the real data.
-- Usage: lua tools/test_collection.lua   (from the repository root)
local fails = 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

-- Generic frame stub: remembers size, text, scripts and shown state.
local function frame()
    local f = { scripts = {}, shown = true, w = 860, h = 520, scroll = 0 }
    return setmetatable(f, { __index = function(_, key)
        if key == "SetScript" or key == "HookScript" then return function(_, name, fn) f.scripts[name] = fn end end
        if key == "GetWidth" then return function() return f.w end end
        if key == "GetHeight" then return function() return f.h end end
        if key == "SetWidth" then return function(_, w) f.w = w end end
        if key == "GetVerticalScroll" then return function() return f.scroll end end
        if key == "SetVerticalScroll" then return function(_, v) f.scroll = v end end
        if key == "GetStringHeight" then return function() return 12 end end
        if key == "SetText" then return function(_, t) f.value = t end end
        if key == "GetText" then return function() return f.value or "" end end
        if key == "IsVisible" then return function() return f.shown end end
        if key == "SetShown" then return function(_, s) f.shown = s and true or false end end
        if key == "Show" then return function() f.shown = true end end
        if key == "Hide" then return function() f.shown = false end end
        if key:match("^Create") then return function() return frame() end end
        if key:match("^[A-Z]") then return function() end end
    end })
end
CreateFrame = function() return frame() end
GameTooltip = frame()
local player = "Nimri"
UnitName = function() return player end
GetRealmName = function() return "Forever" end
UnitClass = function() return "Mage", "MAGE" end
UnitLevel = function() return 20 end
UnitFactionGroup = function() return "Horde" end
GetLocale = function() return "deDE" end
time, date = os.time, os.date
NUM_BAG_SLOTS = 4
Enum = { BagIndex = {}, CraftingReagentType = { Basic = 1 } }
C_Item = { GetItemInfoInstant = function(id) return id, "t", "s", "", 1, 4, id % 3 end,
    GetItemInfo = function() return nil end, GetItemNameByID = function(id) return "Item " .. id end,
    GetItemCount = function() return 0 end, RequestLoadItemDataByID = function() end }
C_Spell = { GetSpellName = function(id) return "Recipe " .. id end, GetSpellTexture = function() return 1 end }
C_Container, C_TradeSkillUI, C_Timer = {}, {}, { After = function(_, fn) fn() end }
SlashCmdList = {}
ForeverCraftDB = {}
ForeverCraftInventory = { version = 1, characters = {
    ["Forever-Nimri"] = { name = "Nimri", faction = "Horde", professions = { [197] = { at = 1,
        learned = { [2963] = true }, unlearned = { [2385] = true } } } },
    ["Forever-Alt"] = { name = "Alt", faction = "Horde", professions = { [197] = { at = 1,
        learned = { [2963] = true, [2385] = true }, unlearned = {} } } },
    ["Forever-New"] = { name = "New", faction = "Horde" },
} }

local addon = { strings = { enUS = {} } }
assert(loadfile("tools/lib_foundation.lua"))(addon)
addon.GetText = function() return addon.strings.deDE end
addon.HeaderTitle = function(v) return v end
addon.HideUnusedScrollbar = function() end
addon.professionGuides = {}
local function load(name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end
addon.strings.deDE = {}
for _, name in ipairs({ "CollectionLocales", "Materials", "Inventory", "SkillThresholdData", "RecipeSnapshot",
    "SkillScale", "RecipeBook", "Collection" }) do load(name) end
local pages, build = {}, nil
addon.ledger = { pages = pages, addPage = function(key, _, fn) pages[#pages + 1] = { key = key }; build = fn end,
    createBox = function() return frame() end, dropdown = function() return frame() end,
    show = function() end, attach = function() return "tab" end }
addon.ui = { colors = { grey = {1,1,1}, orange = {1,1,1}, green = {1,1,1}, red = {1,1,1}, white = {1,1,1}, gold = {1,1,1} },
    text = function() return frame() end, heading = function() return frame() end,
    barTrack = function() local t = frame(); t.Set = function() end; return t end,
    contextMenu = function() end, button = function() return frame() end }
load("CollectionView")
local c = addon.collection

local function stats(profession, who, filters)
    local rows, s, cats = c.query(profession, who, filters or c.newFilters())
    return s, rows, cats
end

local total = 0
for _, id in ipairs(c.professionOrder) do
    local s, rows = stats(id, c.ALL)
    total = total + #rows
    check("profession " .. id .. " lists all recipes", #rows, #addon.recipeBook.byProfession(id))
    assert(s.total + s.restricted == #rows)
end
check("all rows", total, 2517)

local s = stats(197, "Forever-Nimri")
check("learned", s.learned, 1)
check("missing only when reported", s.unlearned, 1)
check("rest unknown", s.unknown, s.total - 2)
check("specialization recipes handled", s.total + s.restricted, #addon.recipeBook.byProfession(197))
local all = stats(197, c.ALL)
check("all characters count once", all.learned, 2)
check("all view no missing", all.unlearned, 0)
local fresh = stats(197, "Forever-New")
check("unscanned character has no missing", fresh.unlearned, 0)
check("unscanned flagged", c.recorded(197, "Forever-New"), false)
check("known by two", #c.learnedBy(2963, 197), 2)
check("duplicate recipe in both professions",
    c.status(461692, 197, c.ALL) == "unknown" and c.status(461692, 165, c.ALL) == "unknown", true)
ForeverCraftInventory.characters["Forever-Nimri"].professions[165] = { at = 1, learned = { [461692] = true } }
check("status stays per profession", c.status(461692, 197, "Forever-Nimri"), "unknown")
check("learned in its profession", c.status(461692, 165, "Forever-Nimri"), "learned")

local f = c.newFilters()
f.status = "learned"
check("status filter", select(2, stats(197, "Forever-Nimri", f))[1].id, 2963)
f.query = "recipe 2385"
check("combined filters", #select(2, stats(197, "Forever-Nimri", f)), 0)
f.status = "all"
check("search", select(2, stats(197, "Forever-Nimri", f))[1].id, 2385)
f = c.newFilters()
c.toggleFavorite(2385)
f.favorites = true
check("marked filter", #select(2, stats(197, c.ALL, f)), 1)
c.toggleFavorite(2385)
check("mark removed", ForeverCraftDB.recipeFavorites[2385], nil)
f = c.newFilters()
f.source = "unknown"
local _, unknownRows = stats(197, c.ALL, f)
check("unknown sources exist", #unknownRows > 0, true)
check("unknown source label", c.sourceInfo(unknownRows[1].id).primary, "unknown")
local vendorOnly
for _, id in ipairs(addon.recipeBook.byProfession(197)) do
    if c.sourceInfo(id).vendorFaction == "Alliance" then vendorOnly = id break end
end
if vendorOnly then
    f = c.newFilters()
    f.hideForeign = true
    local hidden = true
    for _, row in ipairs(select(2, stats(197, "Forever-Nimri", f))) do hidden = hidden and row.id ~= vendorOnly end
    check("other-faction vendor recipes can be hidden", hidden, true)
end
f = c.newFilters()
local _, _, categories = stats(197, c.ALL, f)
local key = next(categories)
f.category = key
check("category filter count", #select(2, stats(197, c.ALL, f)), categories[key])

-- Page smoke test: build, show, select, menu.
local page = frame()
build(page)
page.scripts.OnShow()
check("show recipe entry point", addon.ShowRecipeInCollection(2963, 197), true)
local actions = c.actions(2963, 197)
check("no impossible actions", #actions, 1)
addon.ProfessionWindowShows = function() return true end
C_TradeSkillUI.OpenRecipe = function() end
check("open offered for learned", #c.actions(2963, 197), 2)
check("not offered for unlearned", #c.actions(2385, 197), 1)
for _, id in ipairs(c.professionOrder) do addon.ShowRecipeInCollection(addon.recipeBook.byProfession(id)[1], id) end
check("all professions rendered", true, true)

local start = os.clock()
for _ = 1, 20 do c.query(165, c.ALL, c.newFilters()) end
local ms = (os.clock() - start) / 20 * 1000
print(("largest profession query: %.1f ms"):format(ms))
check("query fast enough", ms < 50, true)

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("\nALL OK")
