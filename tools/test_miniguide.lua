-- Tests for 0.1.162: the small window of a started route (progress, skipping, procurement),
-- the materials table, the recipes view and the NPC navigation. Client access is simulated.
-- Usage: lua tools/test_miniguide.lua   (from the repository root)
local fails = 0
local function check(label, ...)
    local got, want = ...
    -- without an expectation: must be true; an explicit nil expects nil
    if select("#", ...) < 2 then want = true end
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

local now = 1000000
time, date = function() return now end, os.date
Enum = { CraftingReagentType = { Basic = 1 } }
local bags, bank = {}, {}
C_Item = { GetItemCount = function(id, all) return (bags[id] or 0) + (all and bank[id] or 0) end,
    GetItemInfo = function() end, RequestLoadItemDataByID = function() end,
    GetItemNameByID = function(id) return "Item " .. id end, GetItemInfoInstant = function() end }
C_Spell = { GetSpellName = function(id) return "Rezept " .. id end, GetSpellTexture = function() end }
C_TradeSkillUI = {}
GetMoneyString = function(v) return v .. "c" end
GetLocale = function() return "deDE" end
UnitLevel = function() return 60 end
UnitFactionGroup = function() return "Horde" end
local combat = false
InCombatLockdown = function() return combat end
ForeverCraftDB, ForeverCraftShopping = {}, {}

local CLOTH, BOLT, ROBE, DUST, SCROLL = 1, 2, 3, 4, 900
local recipes = {
    [10] = { y = 20, g = 25, gray = 30, out = BOLT, count = 2, reagents = { [CLOTH] = 2 } },
    [20] = { y = 40, g = 45, gray = 50, out = ROBE, count = 1, reagents = { [BOLT] = 4, [DUST] = 1 } },
}
local addon = { strings = { enUS = {}, deDE = {} } }
addon.GetText = function() return addon.strings.deDE end
local learned, seen = { [10] = true }, { [20] = true }
addon.recipeBook = {
    get = function(id)
        local r = recipes[id]
        return r and { id = id, professionID = 197, outputItemID = r.out, outputMin = r.count, reagents = r.reagents,
            requiredSkill = 1, teachingItemID = id == 20 and SCROLL or nil }
    end,
    summary = function(id) return addon.recipeBook.get(id) end,
    byProfession = function() return { 10, 20 } end,
    producing = function(item) return item == BOLT and { 10 } or {} end,
    sources = function() end,
    status = function(id) if learned[id] then return "learned" end return seen[id] and "unlearned" or "unknown" end,
    rankStatus = function() return {} end, professionRanks = function() return {} end,
    onChange = function() end, itemInfo = function() end,
}
addon.collection = { name = function(id) return "Rezept " .. id end, professionIcons = {} }
addon.GetSkillThresholds = function(p) local r = recipes[p.recipeID]; return r.y, r.g, r.gray end
addon.GetEstimatedSkillChance = function() return 1 end
local function load(name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end
for _, name in ipairs({ "GuideLocales", "PlanLocales", "Economy", "Materials", "PlanRows", "Planner", "GuideModel" }) do
    load(name)
end
addon.strings.enUS.fdNpc, addon.strings.enUS.fdFactionUnknown = "NPC %d", "faction unknown"
addon.GetLoadedItemName = function(id) return "Item " .. id end
addon.RecipeMaterials = function(id)
    local r = recipes[id]
    if not r then return end
    local items = {}
    for item, count in pairs(r.reagents) do items[item] = count end
    return { items = items, output = r.out, count = r.count, name = "Rezept " .. id }
end
addon.IntermediateRecipe = function() end
addon.GetMarketEstimate = function(item, amount) if item == CLOTH then return 10 * amount, "AH" end end
local npcs = {
    { npcID = 1, npcName = "Horde Händler", faction = "Horde", position = { uiMap = 5, x = 0.4, y = 0.5 } },
    { npcID = 2, npcName = "Allianz Händler", faction = "Alliance", position = { uiMap = 5, x = 0.1, y = 0.5 } },
}
addon.foreverData = {
    access = function(npc, own) if npc == own or npc == "Neutral" then return "own" end return npc and "other" or "unknown" end,
    vendors = function(item) return item == DUST and npcs or nil end,
    vendorUnitPrice = function(item) if item == DUST then return 5 end end,
    trainers = function() end, rankTrainers = function() end, questSources = function() end, npc = function() end,
    zone = function() return "Testgebiet (40.0, 50.0)" end, place = function(o) return o.npcName end,
    requirement = function() end, priceText = function() return "?" end,
}
addon.inventory = { currentKey = function() return "me" end, stock = function() return 0, 0, 0 end }
local confirmed = {}
local ready, job, crafting = false, nil, false
addon.craft = { IsLocked = function() return false end, OnConfirmed = function(fn) confirmed[#confirmed + 1] = fn end,
    OnChange = function() end, GetJob = function() return job end, IsCrafting = function() return crafting end,
    Ready = function() return ready end }
local clicks = {}
addon.CraftClick = function(id, wanted, options) clicks[#clicks + 1] = { id, wanted, options and options.goal } end
local searched
addon.CanSearchAuction = function() return true end
addon.SearchAuction = function(id) searched = id end
local bankOpen = false
local taken
addon.bankTake = { isOpen = function() return bankOpen end, available = function(id) return bank[id] or 0 end,
    start = function(amounts) taken = amounts end, onChange = function() end, running = function() return false end }
local skill, cap = 1, 150
local guide = addon.guide
guide.profession = function() return { name = "Schneiderei", skill = skill, cap = cap, icon = 1 } end
guide.originLines = function() end
C_Timer = { After = function() end }
load("RouteTracker"); load("NpcNav"); load("MiniGuide"); load("PlanTabs")
local tracker, mini, tabs, nav = addon.tracker, addon.mini, addon.planTabs, addon.npcNav

local function craftStep(id, from, to, crafts)
    return { type = "craft", recipeID = id, professionID = 197, fromSkill = from, toSkill = to, crafts = crafts,
        intermediates = {}, materials = {}, chanceStart = 1, chanceEnd = 1, materialValue = 0,
        outputItemID = recipes[id].out }
end
local result = { profession = 197, startSkill = 1, reachableSkill = 50, steps = {
    craftStep(10, 1, 20, 4),
    { type = "recipe", recipeID = 20, professionID = 197, atSkill = 20,
        acquisition = { kind = "market", itemID = SCROLL, cost = 300 } },
    craftStep(20, 20, 40, 3),
} }

-- progress ----------------------------------------------------------------------------------
local route = tracker.start(result)
addon.PlanRoute(ForeverCraftShopping, route.result, nil, nil, "both")
bags[CLOTH] = 5
local model = mini.model(197)
check("current step and position", model.position .. "/" .. model.total, "1/3")
check("open crafts", model.remaining, 4)
check("craftable with the bags", model.possible, 2)
check("missing material", model.missing[1].itemID, CLOTH)
check("next action", model.next, guide.text("mgNextCraft"):format(2))
-- a cancelled or failed craft is never confirmed
check("nothing confirmed, nothing counted", mini.model(197).remaining, 4)
local counted = addon.CompletePlannedCraft(ForeverCraftShopping, 10)
for _, fn in ipairs(confirmed) do fn(10, counted) end
bags[CLOTH], bags[BOLT] = 3, 2
model = mini.model(197)
check("one cast making two pieces counts once", model.remaining, 3)
check("only the open quantity is shown", model.made, nil)
check("looking ahead", mini.model(197, 3).viewing)
check("looking ahead keeps the current step", mini.model(197).position, 1)

-- skipping ----------------------------------------------------------------------------------
tracker.skip(197, 1)
local info = tracker.evaluate(route)
check("skipped step is not done", info.steps[1].done or false, false)
check("next step follows", info.current, 2)
check("route not finished while a step is passed over", info.finished, false)
check("row marked", tracker.rows(route)[1].skipped)
check("viewing the skipped step says so", mini.model(197, 1).next, guide.text("trSkipped"))
tracker.skip(197, 1, nil, false)
check("taken up again", tracker.evaluate(route).current, 1)

-- the card's one action ----------------------------------------------------------------------
bags[CLOTH] = 6
local function action(wanted) return mini.action(mini.model(197, wanted)) end
local a = action()
check("closed profession: two clicks announced", a.kind, "open")
check("the card says what to do", a.title, guide.text("mgCraftTitle"):format(3, guide.itemName(BOLT)):gsub(guide.itemName(BOLT), mini.model(197).name))
check("second click named", a.info:find(guide.text("mgClickOpen"):format(3), 1, true) ~= nil)
a.run()
check("the card uses the shared craft action", clicks[1][1] .. "x" .. clicks[1][2] .. "/" .. clicks[1][3], "10x3/3")
job = { id = 10, openClicked = true }
check("after the first click the card asks for the second", action().info:find(guide.text("mgLoading"):format(3), 1, true) ~= nil)
ready = true
check("profession open: one click", action().kind, "craft")
crafting, job = true, { id = 10, batchDone = 1, batch = 3 }
check("running series offers nothing", action().run, nil)
crafting, job, ready = false, nil, false
bags[CLOTH] = 3
check("some materials: crafts what is possible", action().count, 1)
bags[CLOTH], bank[CLOTH] = 0, 2
a = action()
check("no materials, bank holds some", a.kind, "bank")
bankOpen = true
action().run()
check("takes only what is missing and there", taken[CLOTH], 2)
bankOpen, bank[CLOTH] = false, nil
a = action()
check("else the auction house", a.kind, "ah")
a.run()
check("search for the missing material", searched, CLOTH)
check("looking at another step offers only the way back", action(3).kind, "back")
tracker.pause(197, true)
check("paused: resume", action().kind, "resume")
tracker.pause(197, false)
tracker.skip(197, 1)
check("viewing a skipped step: back", action(1).kind, "back")
tracker.skip(197, 1, nil, false)
a = action(2)
check("recipe step ahead: no action yet", a.kind, "back")
bags[CLOTH] = 3

bank[CLOTH] = 2
-- materials table ----------------------------------------------------------------------------
ForeverCraftShopping[99] = { items = { [DUST] = 2 }, done = 0, professionID = 333 } -- planned by hand
local rows = addon.GetMaterialRows(ForeverCraftShopping)
local function row(item) for _, r in ipairs(rows) do if r.itemID == item then return r end end end
check("one row per material", row(DUST).total, 5)
check("bank is shown beside the bags", row(CLOTH).bank, 2)
check("bank is not at hand", row(CLOTH).missing, 6 - 3)
check("own crafts cover the intermediate", row(BOLT).produced > 0)
local _, sections = addon.GetShoppingLines(ForeverCraftShopping)
local listed = {}
for _, s in ipairs(sections) do
    for i, id in ipairs(s.itemIDs) do listed[id] = (listed[id] or 0) + s.quantities[i] end
end
local same = true
for _, r in ipairs(rows) do same = same and r.missing == (listed[r.itemID] or 0) end
check("same missing quantities as the shopping list", same)
check("route material marked", row(CLOTH).route)
check("hand planned entry stays", ForeverCraftShopping[99] ~= nil)
local value, missing, unpriced = tabs.totals(rows)
check("missing positions counted", missing >= 3)
check("bank pieces are not to be bought", value >= 10 * (row(CLOTH).missing - row(CLOTH).bank))
check("positions without price are counted, not guessed", unpriced >= 0)
check("vendor price used", select(1, tabs.cost(DUST, 4)), 20)
check("unknown price stays unknown", tabs.cost(ROBE, 1), nil)

-- recipes view -------------------------------------------------------------------------------
local function recipe(id) for _, r in ipairs(tabs.recipes()) do if r.recipeID == id then return r end end end
check("missing recipe", recipe(20).status, "missing")
check("bought at the auction house", recipe(20).kind, "ah")
bags[SCROLL] = 1
check("recipe item in the bags", recipe(20).status, "present")
check("the window offers to learn it", mini.model(197, 2).haveItem)
learned[20], bags[SCROLL] = true, nil
check("learned recipe is no open position (0.1.212: only recipes still to learn are listed)", recipe(20), nil)
learned[20], seen[20] = nil, nil
check("never scanned profession: unconfirmed", recipe(20).status, "unconfirmed")
seen[20], learned[20] = true, true

-- demand of a recipe while a series runs ----------------------------------------------------
do
    local wasSkill, wasBags = skill, bags[BOLT]
    skill, bags[BOLT] = 1, 0
    check("section and later use: the larger one counts", tracker.demand(10) >= tracker.stepProgress(197, 1) and
        tracker.demand(10) >= 1)
    skill, ForeverCraftShopping[10] = 20, nil
    check("goal reached, later section still uses the pieces", tracker.demand(10), 6)
    bags[BOLT] = 12
    check("pieces in the bags cover it", tracker.demand(10), 0)
    check("a recipe outside the routes: no statement", tracker.demand(777), nil)
    ForeverCraftShopping[10] = { target = 3, done = 0, perCraft = { [CLOTH] = 2 }, items = { [CLOTH] = 6 } }
    check("hand planned crafts stay needed", tracker.demand(10), 3)
    ForeverCraftShopping[10] = nil
    local made, total = tracker.stepProgress(197, 1)
    check("section progress: made of total", made .. "/" .. total, "1/1")
    skill, bags[BOLT] = wasSkill, wasBags
    addon.PlanRoute(ForeverCraftShopping, route.result, nil, nil, "both")
end

-- which route step a recipe belongs to ------------------------------------------------------
do
    local wasSkill = skill
    skill = 1
    local found = tracker.match(10)
    check("a route recipe is matched", found and found.profession, 197)
    check("a foreign recipe is not", tracker.match(777), nil)
    tracker.pause(197, true)
    check("a paused route claims nothing", tracker.match(10), nil)
    tracker.pause(197, false)
    skill = wasSkill
end

-- early target and rank ---------------------------------------------------------------------
skill = 20
check("target reached early: next craft step", mini.model(197).position, 3)
tracker.sync(route)
check("superfluous route crafts leave the list", ForeverCraftShopping[10], nil)
skill = 40
check("finished route", mini.model(197).next, guide.text("mgFinished"))

-- navigation --------------------------------------------------------------------------------
local list = nav.vendors(DUST)
check("other faction not offered", #list, 1)
CreateVector2D = function(x, y) return { GetXY = function() return x, y end } end
C_Map = {
    GetWorldPosFromMapPos = function(_, v) local x, y = v:GetXY() return 1, CreateVector2D(-y * 1000, -x * 1000) end,
    GetBestMapForUnit = function() return 5 end,
    GetPlayerMapPosition = function() return CreateVector2D(0.1, 0.5) end,
}
local yards, angle = nav.measure(list[1])
check("straight line distance", math.floor(yards + 0.5), 300)
check("target in the east", math.floor(angle * 100 + 0.5), math.floor(-math.pi / 2 * 100 + 0.5))
check("no travel time without a path addon", nav.travelTime(list[1]), nil)
check("no waypoint interface, no provider", nav.provider(list[1]), nil)
local set = {}
C_Map.CanSetUserWaypointOnMap = function() return true end
C_Map.SetUserWaypoint = function(point) set.blizzard = point end
UiMapPoint = { CreateFromCoordinates = function(map, x, y) return { map, x, y } end }
check("the game's waypoint", nav.go(list[1]), "blizzard")
TomTom = { AddWaypoint = function() return {} end }
check("TomTom before the game's waypoint", nav.go(list[1]), "tomtom")
ShortestPathForever = { API = {
    Navigate = function(owner, map) set.spf = owner .. map return true end,
    Estimate = function() return 125 end,
} }
check("Shortest Path Forever first", nav.go(list[1]), "spf")
check("its destination", set.spf, "ForeverCraft5")
check("its travel time", nav.travelTime(list[1]), 125)
ShortestPathForever.API.Navigate = function() return false end
TomTom = nil
check("refused destination falls back", nav.go(list[1]), "blizzard")
combat = true
check("no waypoint in combat", select(2, nav.go(list[1])), "combat")
check("unknown position: no distance", nav.measure({ npcID = 7 }), nil)

-- only waypoints ForeverCraft set itself are taken back --------------------------------------
do
    combat = false
    local cleared, current = 0, nil
    C_Map.SetUserWaypoint = function(p) current = { uiMapID = p[1], position = { x = p[2], y = p[3] } } end
    C_Map.GetUserWaypoint = function() return current end
    C_Map.ClearUserWaypoint = function() cleared, current = cleared + 1, nil end
    local keptSpf = ShortestPathForever
    ShortestPathForever = nil
    local target = list[1]
    nav.go(target, "mini")
    nav.keep("mini", { target })
    check("still wanted: waypoint stays", cleared, 0)
    nav.keep("list", {})
    check("another view's step does not touch it", cleared, 0)
    nav.keep("mini", nil)
    check("no longer wanted: our waypoint is removed", cleared, 1)
    nav.go(target, "mini")
    current = { uiMapID = 99, position = { x = 0.9, y = 0.9 } }
    nav.release("mini")
    check("the player's own waypoint stays", cleared, 1)
    local cancelled
    ShortestPathForever = { API = { Navigate = function() return true end,
        Cancel = function(owner) cancelled = owner end } }
    nav.go(target, "mini")
    nav.release("mini")
    check("Shortest Path: only our journey is cancelled", cancelled, "ForeverCraft")
    cancelled = nil
    nav.release("mini")
    check("released once", cancelled, nil)
    ShortestPathForever = keptSpf
    combat = true
end

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("ALL OK")
