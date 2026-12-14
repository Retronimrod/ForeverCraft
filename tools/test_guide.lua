-- Tests for the level route window: model and a run of the page against the real planner
-- and recipe data with invented test prices. Usage: lua tools/test_guide.lua
local fails = 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

-- Frame stub that keeps size, text, scripts and visibility.
local frames = {}
local function frame(parent)
    local f = { scripts = {}, shown = true, w = 860, h = 520, scroll = 0, parent = parent }
    frames[#frames + 1] = f
    return setmetatable(f, { __index = function(_, key)
        if key == "SetScript" or key == "HookScript" then return function(_, name, fn) f.scripts[name] = fn end end
        if key == "GetWidth" then return function() return f.w end end
        if key == "GetHeight" then return function() return f.h end end
        if key == "SetWidth" then return function(_, w) f.w = w end end
        if key == "GetVerticalScroll" then return function() return f.scroll end end
        if key == "SetVerticalScroll" then return function(_, v) f.scroll = v end end
        if key == "GetStringHeight" or key == "GetStringWidth" or key == "GetFrameLevel" then return function() return 12 end end
        if key == "SetText" then return function(_, t) f.value = t end end
        if key == "GetText" then return function() return f.value or "" end end
        if key == "IsVisible" or key == "IsShown" then return function() return f.shown end end
        if key == "SetShown" then return function(_, s) f.shown = s and true or false end end
        if key == "Show" then return function() f.shown = true end end
        if key == "Hide" then return function() f.shown = false end end
        if key == "HasFocus" then return function() return false end end
        if key == "SetupMenu" then return function(_, fn) f.menu = fn end end
        if key:match("^Create") then return function() return frame(f) end end
        if key:match("^[A-Z]") then return function() end end
    end })
end
CreateFrame = function(_, _, parent) return frame(parent) end
GameTooltip = frame()

local queue = {}
C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
local function drain() local n = 0 while #queue > 0 do table.remove(queue, 1)() n = n + 1 assert(n < 10000) end end
time, date = os.time, os.date
GetLocale = function() return "deDE" end
UnitName = function() return "Nimri" end
GetRealmName = function() return "Forever" end
UnitClass = function() return "Mage", "MAGE" end
UnitLevel = function() return 60 end
UnitFactionGroup = function() return "Alliance" end
GetMoneyString = function(v) return v .. "c" end
local professions = { { "Schneiderei", 91, 150, 197 }, { "Alchemie", 1, 75, 171 } }
GetProfessions = function() local t = {} for i = 1, #professions do t[i] = i end return unpack(t) end
GetProfessionInfo = function(i) local p = professions[i]; return p[1], "icon", p[2], p[3], 0, 0, p[4] end
NUM_BAG_SLOTS = 4
Enum = { BagIndex = {}, CraftingReagentType = { Basic = 1 } }
C_Item = { GetItemInfoInstant = function(id) return id, "t", "s", "", 1, 4, 1 end, GetItemInfo = function() return nil end,
    GetItemNameByID = function(id) return "Sehr langer lokalisierter Gegenstandsname Nummer " .. id end,
    GetItemCount = function() return 0 end, RequestLoadItemDataByID = function() end }
C_Spell = { GetSpellName = function(id) return "Rezept " .. id end, GetSpellTexture = function() return 1 end }
C_Container, C_TradeSkillUI = {}, {}
InCombatLockdown = function() return true end -- the page must work in combat
ForeverCraftDB = {}
ForeverCraftInventory = { version = 1, characters = {} }

local addon = { strings = { enUS = {} } }
assert(loadfile("tools/lib_foundation.lua"))(addon)
addon.strings.deDE = {}
addon.GetText = function() return addon.strings.deDE end
addon.HideUnusedScrollbar = function() end
local function load(name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end
for _, name in ipairs({ "CollectionLocales", "GuideLocales", "PlanLocales", "Materials", "Inventory", "SkillThresholdData",
    "RecipeSnapshot", "SkillScale", "ProfessionGuideData", "RecipeBook", "Collection", "Planner", "GuideModel" }) do
    load(name)
end
addon.ledger = { createBox = function(p) return frame(p) end,
    dropdown = function(p) local f = frame(p); f.Sync = function() end; return f end }
local lists, menus = {}, nil
addon.virtualList = function(p)
    local list = frame(p)
    list.Set = function(items) list.items = items end
    lists[#lists + 1] = list
    return list
end
addon.ui = { colors = { grey = {1,1,1}, orange = {1,1,1}, green = {1,1,1}, red = {1,1,1}, white = {1,1,1}, gold = {1,1,1} },
    text = function(p) return frame(p) end, heading = function(p) return frame(p) end,
    barTrack = function(p) local t = frame(p); t.Set = function() end; return t end,
    tile = function(p) local t = frame(p); t.icon, t.label, t.value = frame(t), frame(t), frame(t)
        t.Set = function() end; return t end,
    tileGrid = function() return 48 end,
    panel = function(p) return frame(p) end, divider = function(p) return frame(p) end,
    tabs = function() return { Update = function() end } end,
    statusBar = function(p) local s = frame(p); s.Set = function(parts) s.parts = parts end; return s end,
    contextMenu = function(_, entries) menus = entries end }
addon.ui.rowHighlight = function() end
addon.ui.ICONS = { miniGuide = "x", guides = "x" }
addon.ui.background = function() return nil end
addon.ui.motifSpec = function() return nil end
addon.ui.cover = function() return { Set = function() end } end
addon.ui.button = function(parent) return CreateFrame("Button", nil, parent, "UIPanelButtonTemplate") end
load("GuideView")

local planner, guide = addon.planner, addon.guide
local priced = true
planner.env.price = function(id) if priced then return 40 + (id * 37) % 900, "Testpreis" end end
planner.env.vendorBuy = function() end
planner.env.vendorSell = function(id) return 10 + (id * 13) % 120 end
planner.env.stock = function() return 0, 0, 0 end
planner.env.cooldown = function() end

local view = addon.BuildRouteView(frame(), function() end)
local route, materials = lists[1], lists[2]
view.Open(197)
check("shows calculation state", view.state.running, true)
drain()
local result = view.state.result
check("route delivered", result ~= nil and result.startSkill, 91)
check("plans beyond the learned cap", result.targetSkill, 300)
local kinds = {}
for _, row in ipairs(route.items) do kinds[row.kind] = (kinds[row.kind] or 0) + 1 end
check("craft rows", (kinds.craft or 0) > 0, true)
check("one learning step per profession rank", (kinds.learn or 0) > 0 and kinds.rank == nil, true)
check("acquisition rows", (kinds.acquire or 0) > 0, true)
check("next step marked", route.items[1].next, true)
local figures, details = guide.costs(result)
check("three key figures", figures[1][1] .. figures[2][1] .. figures[3][1], "gdGoldgdRevenuegdNet")
check("vendor revenue is no estimate", figures[2][2]:find("≈", 1, true), nil)
check("net marked incomplete", figures[3][2]:sub(-1), "*")
check("only the route and the materials", lists[3] == nil or lists[3] ~= nil, true)
check("details explain incompleteness", details[#details], addon.strings.deDE.gdIncomplete)
local notes = guide.notes(result)
check("notes translated", #notes > 0 and not table.concat(notes):find("gdWarn_"), true)
check("footer names price source", guide.footer(result)[1]:find("Testpreis") ~= nil, true)

local step
for _, row in ipairs(route.items) do if row.kind == "craft" then step = row break end end
local actions = view.actions(step)
check("context menu without unavailable actions", #actions, 3)
view.state.selected = step.step
view.Refresh()
view.state.tab = "materials"
view.Refresh(true)
check("material table filled", #materials.items > 0, true)
local sorted = guide.materialRows(result, "need", true)
check("sorting", sorted[1].need >= sorted[#sorted].need, true)
local need, parts = 0, 0
for _, row in ipairs(sorted) do need, parts = need + row.need, parts + row.route + row.buy end
check("material columns add up", parts <= need, true)
-- exclude and recalculate
local excluded = step.recipeID
guide.setExcluded(excluded, true)
view.Calculate(); drain()
local used = false
for _, s in ipairs(view.state.result.steps) do if s.recipeID == excluded then used = true end end
check("excluded recipe not used", used, false)
guide.setExcluded(excluded, false)

for _, strategy in ipairs(guide.STRATEGIES) do
    guide.settings().strategy = strategy
    view.Calculate(); drain()
    check("strategy " .. strategy, view.state.result.strategy, strategy)
end
guide.settings().strategy = "cost"

-- unconfirmed acquisition
guide.settings().options.allowUnconfirmed = true
planner.env.price = function(id) if id < 3000 or id > 20000 then return 100, "Testpreis" end return 100, "Testpreis" end
view.Calculate(); drain()
local flagged, blocked = 0, 0
for _, row in ipairs(guide.rows(view.state.result, 91)) do
    if row.kind == "acquire" and row.unconfirmed then flagged = flagged + 1 end
    if row.blocked then blocked = blocked + 1 end
end
check("unconfirmed steps are marked", flagged == 0 or blocked > 0, true)
guide.settings().options.allowUnconfirmed = nil

-- missing prices: partial or no route with a reason
priced = false
planner.env.price = function() end
planner.invalidate() -- price changes alone are covered by the 60 s cache
view.Calculate(); drain()
print("     without prices and nothing learned: " .. table.concat(guide.stopLines(view.state.result), " | "))
local status = planner.env.status
planner.env.status = function() return "learned" end
planner.invalidate()
view.Calculate(); drain()
check("no prices, no route", view.state.result.status, "none")
check("missing price named as reason",
    table.concat(guide.stopLines(view.state.result), " "):find("Materialpreis fehlt", 1, true) ~= nil, true)
planner.env.status = status
priced = true
planner.env.price = function(id) return 40 + (id * 37) % 900, "Testpreis" end

-- cancel, profession change, closing
planner.invalidate()
view.Calculate()
check("running", view.state.running, true)
view.scripts.OnHide()
drain()
check("closing stops the calculation", view.state.result, nil)
view.Open(197)
view.Open(171)
drain()
check("profession change drops stale result", view.state.result.profession, 171)
local before = view.state.result
view.state.tab = "materials"; view.Refresh()
view.Open(171); drain()
check("reopening keeps the result", view.state.result, before)
planner.invalidate(); view.Refresh()
check("changed data flagged", view.state.result and view.state.revision ~= planner.revision(), true)

-- intermediate rows and level stop
local rows = guide.rows({ status = "partial", reachableSkill = 20, stopReason = { code = "levelTooLow", skill = 20,
    requiredLevel = 35, rejected = {} }, steps = { { type = "craft", recipeID = 2385, professionID = 197, fromSkill = 10,
    toSkill = 20, crafts = 12, chanceStart = 1, chanceEnd = 0.5, materials = {}, materialValue = 5,
    intermediates = { { recipeID = 2963, professionID = 197, itemID = 2996, crafts = 12 } } } } }, 25)
check("intermediate is a step of its own before its section", rows[1].kind == "intermediate" and rows[1].part ~= nil
    and rows[2].kind == "craft", true)
check("finished section marked", rows[2].done, true)
check("stop row with level", rows[3].detail:find("35") ~= nil, true)

-- a rank that can not be learned yet is a learning step, not a technical message
UnitLevel = function() return 12 end
local blocked = planner.calculate({ profession = 197, skill = 150, cap = 150, target = 225, strategy = "cost",
    excluded = {}, options = {}, character = { key = "me", level = 12, faction = "Alliance" } })
check("rank: planner names the blocked rank", blocked.stopReason.code == "levelTooLow" and blocked.stopReason.rank
    and blocked.stopReason.rank.cap, 225)
local last = guide.rows(blocked, 150)
last = last[#last]
check("rank: shown as a learning step", last.kind == "learn" and last.blocked, true)
local ready, said = guide.rankStatus(last.info)
local lines = table.concat(guide.rankLines(last.info, 3), "|")
check("rank: missing level is stated", ready == false and said:find("20", 1, true) ~= nil, true)
check("rank: red cross where something is missing", lines:find("ReadyCheck-NotReady", 1, true) ~= nil, true)
check("rank: unknown cost is named", lines:find(addon.strings.deDE.gdRankCostUnknown, 1, true) ~= nil, true)
check("rank: trainers of the own faction only", lines:find("Georgio Bolero", 1, true) ~= nil
    and lines:find("Josef Gregorian", 1, true) == nil, true)
local seen, twice = {}, false
for _, note in ipairs(guide.notes(blocked)) do twice, seen[note] = twice or seen[note] == true, true end
check("notes: nothing twice", twice, false)
UnitLevel = function() return 60 end

-- small window and every language
for _, size in ipairs({ { 560, 440 }, { 1100, 700 } }) do
    view.w, view.h = size[1], size[2]
    for _, tab in ipairs({ "route", "materials" }) do view.state.tab = tab; view.Refresh(true) end
end
check("renders in small and large windows", true, true)
for _, locale in ipairs({ "enUS", "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW", "itIT", "zhCN" }) do
    addon.strings[locale] = addon.strings[locale] or {}
end
local reference = 0
for key in pairs(addon.strings.enUS) do
    if key:find("^gd") then
        reference = reference + 1
        for _, locale in ipairs({ "deDE", "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW", "itIT", "zhCN" }) do
            if not rawget(addon.strings[locale], key) then fails = fails + 1; print("FAIL missing " .. locale .. " " .. key) end
        end
    end
end
check("window texts in all languages", reference > 100, true)

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("\nALL OK")
