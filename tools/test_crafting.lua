-- Regression tests for the crafting control (CraftingController.lua) together with the
-- plan accounting in Materials.lua. The real files are loaded; only the WoW API and the
-- professions page are SIMULATED (stubs below). Nothing here proves behaviour inside
-- the WoW Forever client - those checks are listed in .claude-context/TESTING.md.
-- Usage: lua tools/test_crafting.lua   (run from the repository root)

local TAILORING, ENCHANTING = 197, 333
local BAG, BAG2, BOLT, ENCHANT, COOLDOWN, MULTI = 101, 102, 103, 104, 105, 106
local CLOTH, THREAD, DUST = 1001, 1002, 1003

Enum = { CraftingReagentType = { Basic = 1 } }
date = os.date

local recipes = {
    [BAG] = { profession = TAILORING, name = "Runecloth Bag", output = 5001, min = 1,
        reagents = { [CLOTH] = 5, [THREAD] = 1 } },
    [BAG2] = { profession = TAILORING, name = "Mooncloth Bag", output = 5002, min = 1,
        reagents = { [CLOTH] = 3 } },
    [BOLT] = { profession = TAILORING, name = "Bolt of Runecloth", output = 5003, min = 1,
        reagents = { [THREAD] = 4 } },
    [ENCHANT] = { profession = ENCHANTING, name = "Enchant Bracer - Stamina", output = nil, min = 1,
        reagents = { [DUST] = 2 } },
    [COOLDOWN] = { profession = TAILORING, name = "Mooncloth", output = 5005, min = 1,
        reagents = { [CLOTH] = 2 } },
    [MULTI] = { profession = TAILORING, name = "Spool of Thread", output = 5006, min = 3, max = 3,
        reagents = { [CLOTH] = 1 } },
}

local bags, bank = {}, {}

C_TradeSkillUI = {
    GetRecipeSchematic = function(id)
        local recipe = recipes[id]
        if not recipe then return nil end
        local slots = {}
        for itemID, count in pairs(recipe.reagents) do
            slots[#slots + 1] = { reagentType = 1, quantityRequired = count, reagents = { { itemID = itemID } } }
        end
        return { name = recipe.name, outputItemID = recipe.output, quantityMin = recipe.min,
            quantityMax = recipe.max or recipe.min, reagentSlotSchematics = slots }
    end,
    GetRecipeInfo = function(id)
        local recipe = recipes[id]
        return recipe and { recipeID = id, name = recipe.name, learned = true } or nil
    end,
    GetProfessionInfoByRecipeID = function(id)
        local recipe = recipes[id]
        return recipe and { professionID = recipe.profession, professionName = "P" .. recipe.profession } or nil
    end,
    GetProfessionInfoBySkillLineID = function() return nil end,
    GetAllRecipeIDs = function() return {} end,
}
C_Item = {
    GetItemNameByID = function() return nil end,
    RequestLoadItemDataByID = function() end,
    GetItemCount = function(id, includeBank)
        return (bags[id] or 0) + (includeBank and (bank[id] or 0) or 0)
    end,
}
C_Spell = { GetSpellName = function(id) return recipes[id] and recipes[id].name end }

ForeverCraftDB = { craftDebug = true }
ForeverCraftShopping = {}

local addon = {}
assert(loadfile("ForeverCraft/Materials.lua"))("ForeverCraft", addon)
assert(loadfile("ForeverCraft/CraftingController.lua"))("ForeverCraft", addon)
local craft = addon.craft
local S = craft.STATES

-- Simulated professions page and client state.
local world
local function resetWorld()
    world = { active = nil, selected = nil, craftable = nil, create = true, combat = false, casting = nil,
        cooldown = {}, now = 0, timers = {}, box = 1, openCalls = 0, openSelects = true }
end
resetWorld()
local env = craft.env
env.now = function() return world.now end
env.after = function(seconds, callback) world.timers[#world.timers + 1] = { at = world.now + seconds, run = callback } end
env.inCombat = function() return world.combat end
env.castingSpell = function() return world.casting end
env.cooldown = function(id) return world.cooldown[id] end
env.activeProfession = function() return world.active end
env.selectedRecipeID = function() return world.selected end
env.craftableCount = function() return world.craftable end
env.createEnabled = function() return world.create end
env.setQuantity = function(count) world.box = count; return true end
env.openRecipe = function(id)
    world.openCalls = world.openCalls + 1
    if world.openSelects then world.selected = id end
    return true
end

local function advance(seconds)
    world.now = world.now + seconds
    local due = {}
    for index = #world.timers, 1, -1 do
        if world.timers[index].at <= world.now then due[#due + 1] = table.remove(world.timers, index) end
    end
    for _, timer in ipairs(due) do timer.run() end
end

local guid = 0
local function succeed(id)
    guid = guid + 1
    world.casting = nil
    return craft.OnSpellcast("UNIT_SPELLCAST_SUCCEEDED", "Cast-" .. guid, id), "Cast-" .. guid
end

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
local function open(id) return addon.GetPlanOpen(id, ForeverCraftShopping[id]) end
local function stateIs() return (craft.GetState()) end

local function fresh()
    craft.Cancel("test")
    craft.Dismiss()
    resetWorld()
    for key in pairs(ForeverCraftShopping) do ForeverCraftShopping[key] = nil end
    bags, bank = {}, {}
end

local function readyOrder(id, craftable)
    world.active = recipes[id].profession
    world.craftable = craftable
    craft.Select(id)
    craft.Evaluate() -- the recipe form initialises after OpenRecipe (event in the client)
    return stateIs()
end

-- Runs a whole series through the controller as the client would report it.
local function craftSeries(id, count)
    assert(craft.BeginCraft(count))
    craft.OnCraftRecipe(id, count)
    for _ = 1, count do
        world.casting = id
        craft.OnSpellcast("UNIT_SPELLCAST_START", nil, id)
        succeed(id)
    end
end

print("-- 1: plan 1 and craft it -> order completed --")
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 1)
check("ready", readyOrder(BAG, 3), S.READY)
check("craftable limited to open", craft.GetJob().craftable, 1)
craftSeries(BAG, 1)
check("state", stateIs(), S.COMPLETED)
check("plan entry removed", ForeverCraftShopping[BAG], nil)
local done, target = craft.GetProgress()
check("progress done", done, 1)
check("progress target", target, 1)

print("-- 2: plan the same item again -> exactly 1 open --")
addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 1)
check("open after re-plan", open(BAG), 1)
check("done reset", ForeverCraftShopping[BAG].done, 0)

print("-- 3: 10 planned, materials for 5 -> 5 craftable --")
fresh()
bags[CLOTH], bags[THREAD] = 25, 9
addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 10)
local rows = addon.GetPlanRows(ForeverCraftShopping)
check("estimate from bags", rows[1].craftable, 5)
check("open", rows[1].open, 10)
bank[CLOTH], bank[THREAD] = 10, 5
rows = addon.GetPlanRows(ForeverCraftShopping)
check("estimate with bank", rows[1].craftableWithBank, 7)
check("controller ready", readyOrder(BAG, 5), S.READY)
check("controller craftable", craft.GetJob().craftable, 5)
check("default choice", craft.GetChoice(), 5)

print("-- 4: 10 planned, interrupted after 4 -> 6 open --")
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 10)
readyOrder(BAG, 10)
assert(craft.BeginCraft(10))
craft.OnCraftRecipe(BAG, 10)
for _ = 1, 4 do world.casting = BAG; succeed(BAG) end
world.casting = BAG
craft.OnSpellcast("UNIT_SPELLCAST_INTERRUPTED", "Cast-int", BAG)
world.casting = nil
check("state", stateIs(), S.INTERRUPTED)
check("open after 4 of 10", open(BAG), 6)
check("done", ForeverCraftShopping[BAG].done, 4)
world.craftable = 6
craft.Evaluate()
check("can resume", craft.CanCraft(), true)
check("resume choice = open", craft.GetChoice(), 6)

print("-- 5: more materials than needed -> no overproduction --")
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 3)
readyOrder(BAG, 50)
check("craftable = open", craft.GetJob().craftable, 3)
check("4 refused", (craft.BeginCraft(4)), false)
craft.SetChoice(99)
check("choice clamped", craft.GetChoice(), 3)

print("-- 6: other profession open / window opening --")
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 2)
world.active = nil
craft.Select(BAG)
check("waits for profession", stateIs(), S.OPENING_PROFESSION)
world.active = ENCHANTING
craft.Evaluate()
check("other profession -> still opening", stateIs(), S.OPENING_PROFESSION)
world.active, world.craftable = TAILORING, 2
craft.Evaluate()
craft.Evaluate()
check("profession open -> recipe requested and ready", stateIs(), S.READY)
check("OpenRecipe called once", world.openCalls, 1)

print("-- 7: recipe switched by the player -> never crafts the wrong recipe --")
world.selected = BOLT
craft.Evaluate()
check("state", stateIs(), S.LOADING_RECIPE)
check("no automatic reselect", world.openCalls, 1)
check("craft refused", (craft.BeginCraft(1)), false)
craft.RequestRecipe()
craft.Evaluate()
check("reselect on request", stateIs(), S.READY)

print("-- 8: recipe on cooldown --")
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, COOLDOWN, 1)
world.cooldown[COOLDOWN] = 3600
readyOrder(COOLDOWN, 4)
local _, why = craft.GetState()
check("blocked", stateIs(), S.ERROR)
check("reason", why, "cooldown")
check("craft refused", (craft.BeginCraft(1)), false)
world.cooldown[COOLDOWN] = nil
craft.Evaluate()
check("ready after cooldown", stateIs(), S.READY)

print("-- 9: several items per craft -> crafts counted, not items --")
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, MULTI, 4)
readyOrder(MULTI, 10)
check("yield", (craft.GetYield(MULTI)), 3)
craftSeries(MULTI, 2)
check("open crafts", open(MULTI), 2)

print("-- 10: enchantment -> prepared, started only with Blizzard's button --")
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, ENCHANT, 2)
readyOrder(ENCHANT, 5)
check("manual mode", craft.GetJob().manual, true)
check("no ForeverCraft craft button", craft.CanCraft(), false)
check("BeginCraft refused", (craft.BeginCraft(1)), false)
craft.OnCraftRecipe(ENCHANT, 1)
check("game's button tracked", stateIs(), S.CRAFTING)
succeed(ENCHANT)
check("enchant counted once", open(ENCHANT), 1)

print("-- 11: double click and duplicate events --")
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 5)
readyOrder(BAG, 5)
check("first click", (craft.BeginCraft(2)), true)
check("second click refused", (craft.BeginCraft(2)), false)
world.casting = BAG
local _, cast = succeed(BAG)
check("duplicate success ignored", (craft.OnSpellcast("UNIT_SPELLCAST_SUCCEEDED", cast, BAG)), false)
check("counted once", open(BAG), 4)
world.casting = BAG
check("refused re-click is no interruption", (craft.OnSpellcast("UNIT_SPELLCAST_FAILED", "Cast-x", BAG)), false)
check("still crafting", stateIs(), S.CRAFTING)
check("select while crafting refused", (craft.Select(BAG2)), false)
succeed(BAG)
check("series of 2 finished -> ready", stateIs(), S.READY)

print("-- 12: delayed recipe data --")
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 2)
world.active, world.openSelects = TAILORING, false
craft.Select(BAG)
check("loading", stateIs(), S.LOADING_RECIPE)
craft.Evaluate(); craft.Evaluate(); craft.Evaluate()
check("one request per delivery of data", world.openCalls, 1)
craft.OnData()
check("asked again when new data arrived", world.openCalls, 2)
craft.OnData(); craft.OnData(); craft.OnData()
check("requests capped", world.openCalls, 3)
world.selected = BAG
craft.Evaluate()
check("data not loaded yet", stateIs(), S.VALIDATING)
world.craftable = 2
craft.Evaluate()
check("ready once data arrives", stateIs(), S.READY)
advance(30)
check("timeout ignored after ready", stateIs(), S.READY)
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 2)
addon.AddShoppingRecipe(ForeverCraftShopping, BAG2, 2)
world.active, world.openSelects = TAILORING, false
craft.Select(BAG)
advance(10)
world.openSelects = true
craft.Select(BAG2)
world.craftable = 2
craft.Evaluate()
craft.Evaluate()
advance(15)
check("old timeout does not touch the new order", stateIs(), S.READY)
check("new order", craft.GetJob().id, BAG2)
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 2)
world.active, world.openSelects = TAILORING, false
craft.Select(BAG)
advance(21)
check("timeout -> error", stateIs(), S.ERROR)
check("temporary order cleared", craft.GetJob(), nil)
check("plan untouched", open(BAG), 2)

print("-- 13: interface reload keeps the plan --")
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 10)
readyOrder(BAG, 10)
assert(craft.BeginCraft(10))
for _ = 1, 3 do succeed(BAG) end
local saved = ForeverCraftShopping
local reloaded = {}
assert(loadfile("ForeverCraft/Materials.lua"))("ForeverCraft", reloaded)
assert(loadfile("ForeverCraft/CraftingController.lua"))("ForeverCraft", reloaded)
reloaded.CleanupFinishedPlans(saved)
check("open after reload", reloaded.GetPlanOpen(BAG, saved[BAG]), 7)
check("new session starts idle", (reloaded.craft.GetState()), S.IDLE)

print("-- 14: several planned recipes stay separate --")
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 3)
addon.AddShoppingRecipe(ForeverCraftShopping, BAG2, 4)
readyOrder(BAG, 3)
assert(craft.BeginCraft(2))
world.casting = BAG
succeed(BAG)
succeed(BAG2) -- crafted by hand in between
check("BAG open", open(BAG), 2)
check("BAG2 open", open(BAG2), 3)
check("order series unaffected", craft.GetJob().batchDone, 1)
check("order still crafting", stateIs(), S.CRAFTING)

print("-- 15: plan changes --")
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 10)
for _ = 1, 3 do addon.CompletePlannedCraft(ForeverCraftShopping, BAG) end
local added = select(2, addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 5))
check("added", added, 5)
check("target", ForeverCraftShopping[BAG].target, 15)
check("done kept", ForeverCraftShopping[BAG].done, 3)
check("open", open(BAG), 12)
readyOrder(BAG, 12)
assert(craft.BeginCraft(2))
check("row locked while crafting", craft.IsLocked(BAG), true)
check("other row not locked", craft.IsLocked(BAG2), false)
craft.Cancel("test")
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 4)
readyOrder(BAG, 4)
ForeverCraftShopping[BAG] = nil
craft.OnPlanChanged()
check("removed plan ends order", stateIs(), S.IDLE)

print("-- 16: window closed / combat / series stopped --")
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 4)
readyOrder(BAG, 4)
world.active = nil
craft.Evaluate()
check("closed window ends waiting order", stateIs(), S.IDLE)
check("plan kept", open(BAG), 4)
readyOrder(BAG, 4)
world.combat = true
craft.Evaluate()
check("combat blocks", stateIs(), S.ERROR)
check("combat refuses craft", (craft.BeginCraft(1)), false)
world.combat = false
craft.Evaluate()
check("ready after combat", stateIs(), S.READY)
assert(craft.BeginCraft(3))
world.casting = BAG
succeed(BAG)
world.casting = nil
advance(4)
craft.CheckIdle()
check("stopped series -> interrupted", stateIs(), S.INTERRUPTED)
check("counts untouched by watchdog", open(BAG), 3)
world.active = TAILORING
world.closeDuringCraft = true
assert(craft.BeginCraft(1))
world.active = nil
craft.Evaluate()
check("closing the window does not end a running series", stateIs(), S.CRAFTING)
world.casting = BAG
succeed(BAG)
check("success after closing still counted", open(BAG), 2)

print("-- 17: intermediate craft order --")
fresh()
craft.Select(BOLT, { goal = 2 })
world.active, world.craftable = TAILORING, 5
craft.Evaluate()
craft.Evaluate()
check("intermediate ready", stateIs(), S.READY)
check("limited to goal", craft.GetJob().craftable, 2)
craftSeries(BOLT, 2)
check("intermediate completed", stateIs(), S.COMPLETED)

print("-- 18: missing materials during a series --")
fresh()
addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 5)
readyOrder(BAG, 5)
assert(craft.BeginCraft(5))
world.casting = BAG
succeed(BAG)
world.casting, world.craftable = nil, 0
craft.OnSpellcast("UNIT_SPELLCAST_FAILED", "Cast-f", BAG)
check("blocked, rest kept", stateIs(), S.ERROR)
check("open", open(BAG), 4)

print("-- log --")
check("log written", #craft.GetLog() > 10, true)
ForeverCraftDB.craftDebug = false
local before = #craft.GetLog()
craft.Log("not recorded")
check("log off by default flag respected", #craft.GetLog(), before)

print("-- 19: regression 0.1.163, 28 bolts of silk cloth from the route card --")
do
    local SILK, BANNER, SILKCLOTH = 3839, 900001, 4306
    recipes[SILK] = { profession = TAILORING, name = "Bolt of Silk Cloth", output = 4305, min = 1,
        reagents = { [SILKCLOTH] = 4 } }
    recipes[BANNER] = { profession = TAILORING, name = "Faction Banner", output = 5900, min = 1,
        reagents = { [THREAD] = 1 } }
    local crafted, loading
    env.dataReady = function() return not loading end
    env.craftRecipe = function(id, count) crafted[#crafted + 1] = { id, count }; return true end
    local function reset()
        fresh()
        crafted, loading = {}, false
        bags[SILKCLOTH] = 112
    end

    -- window closed: the first click opens, nothing is crafted yet
    reset()
    local result = craft.Start(SILK, 28, { goal = 28 })
    check("closed window: first click opens", result, "opened")
    check("the game is asked for exactly this recipe", world.openCalls, 1)
    check("nothing crafted by the first click", #crafted, 0)
    check("no click, no window yet: the spell may help next time", craft.OpenFailed(SILK), true)
    -- the window comes up with another recipe selected while the data is still loading
    world.active, world.selected, world.openSelects, loading = TAILORING, BANNER, false, true
    craft.OnData(); craft.Evaluate(); craft.Evaluate()
    check("no requests while the data loads", world.openCalls, 1)
    advance(60)
    check("a late delivery is no timeout", stateIs() ~= S.ERROR, true)
    loading = false
    craft.OnData()
    check("asked again once the data is there", world.openCalls, 2)
    -- the recipe stays unselected (an active filter hides it): crafting does not care
    check("ready although another recipe is selected", craft.Ready(SILK), true)
    local status, count = craft.Start(SILK, 28, { goal = 28 })
    check("second click starts", status, "started")
    check("exactly 28", count, 28)
    check("crafted by recipe ID, not by selection", crafted[1][1] .. "x" .. crafted[1][2], SILK .. "x28")
    check("series running", stateIs(), S.CRAFTING)
    check("a click during the series starts nothing", craft.Start(SILK, 28, { goal = 28 }), "busy")
    world.casting = SILK
    succeed(SILK)
    check("one confirmed craft: 27 left", craft.GetOpen(craft.GetJob()), 27)
    craft.OnSpellcast("UNIT_SPELLCAST_INTERRUPTED", "Cast-abort", SILK)
    check("abort: the open quantity stays", craft.GetOpen(craft.GetJob()), 27)
    check("abort: the series is over", craft.IsCrafting(), false)
    bags[SILKCLOTH] = 108
    status, count = craft.Start(SILK, 27, { goal = 27 })
    check("again: the rest at once", status .. count, "started27")

    -- window already open: one click
    reset()
    world.active, world.selected = TAILORING, SILK
    status, count = craft.Start(SILK, 28, { goal = 28 })
    check("open window: one click", status .. count, "started28")
    check("selected recipe is not asked for again", world.openCalls, 0)

    reset()
    world.active, world.selected, bags[SILKCLOTH] = TAILORING, BANNER, 21
    status, count = craft.Start(SILK, 28, { goal = 28 })
    check("only what the materials allow", status .. count, "started5")
    reset()
    world.active, bags[SILKCLOTH] = TAILORING, 3
    check("missing materials", craft.Start(SILK, 28, { goal = 28 }), "no_materials")
    check("nothing sent to the game", #crafted, 0)
    reset()
    world.active, world.combat = TAILORING, true
    check("combat", craft.Start(SILK, 28, { goal = 28 }), "combat")
    check("nothing sent in combat", #crafted, 0)

    -- a planned craft counts against its plan; a route needing more gets an order of its own
    reset()
    world.active = TAILORING
    addon.AddShoppingRecipe(ForeverCraftShopping, SILK, 10)
    status, count = craft.Start(SILK, 10)
    check("planned craft", status .. count, "started10")
    world.casting = SILK
    succeed(SILK)
    check("plan counts it once", open(SILK), 9)
    reset()
    world.active = TAILORING
    addon.AddShoppingRecipe(ForeverCraftShopping, SILK, 2)
    status, count = craft.Start(SILK, 28, { goal = 28 })
    check("route needs more than planned", status .. count, "started28")
    -- switching to another step's recipe
    craft.Cancel("test")
    bags[THREAD] = 3
    status, count = craft.Start(BANNER, 2, { goal = 2 })
    check("next step: its own recipe", crafted[#crafted][1], BANNER)
    env.craftRecipe = function() return false end
    craft.Cancel("test")
    check("refused by the game", craft.Start(BANNER, 1, { goal = 1 }), "failed")
end

print("-- 20: 0.1.164, shown recipe, one way of counting, goal reached early --")
do
    local SILK, BANNER, SILKCLOTH = 3839, 900001, 4306
    local shown, casting, demand, stops, canStop
    env.dataReady = function() return true end
    env.craftRecipe = function() return true end
    env.cast = function() if casting then return casting, world.now * 1000 - 1000, world.now * 1000 + 2000 end end
    env.castSeconds = function() return 3 end
    env.castingSpell = function() return casting end
    env.demand = function() return demand end
    env.stopRepeat = function() if canStop then stops = stops + 1 end return canStop end
    env.showRecipe = function(id) shown[#shown + 1] = id; world.selected = id; return true end
    local route, inRoute = { profession = TAILORING, index = 1 }, true
    env.routeOf = function(id) if inRoute and id == SILK then return route end end
    local function reset()
        inRoute = true
        fresh()
        shown, casting, demand, stops, canStop = {}, nil, nil, 0, true
        bags[SILKCLOTH] = 400
        world.active, world.selected, world.openSelects = TAILORING, BANNER, false
    end

    -- the window keeps another recipe although the game was asked: it is told directly
    reset()
    craft.Start(SILK, 53, { goal = 53, route = route })
    check("window shows the crafted recipe", world.selected, SILK)
    -- a later list update brings the old selection back during the series
    world.selected = BANNER
    craft.OnData()
    check("still the crafted recipe after a list update", world.selected, SILK)
    craft.PlayerChose(BANNER)
    world.selected = BANNER
    craft.OnData()
    check("a recipe the player clicked stays", world.selected, BANNER)

    -- completed and running are different numbers
    reset()
    craft.Start(SILK, 53, { goal = 53, route = route })
    for _ = 1, 3 do casting = SILK; succeed(SILK) end
    casting = SILK
    local progress = craft.Progress()
    check("completed", progress.completed, 3)
    check("running", progress.running, 4)
    check("batch", progress.batch, 53)
    check("time of the rest", progress.seconds, 2 + 49 * 3)
    casting = nil
    check("between casts nothing is running", craft.Progress().running, nil)
    craft.OnSpellcast("UNIT_SPELLCAST_INTERRUPTED", "Cast-moved", SILK)
    check("an aborted craft is not completed", craft.GetJob().sessionDone, 3)

    -- the skill goal comes early and nothing else needs the pieces
    reset()
    craft.Start(SILK, 53, { goal = 53, route = route })
    for _ = 1, 36 do casting = SILK; succeed(SILK) end
    casting, demand = SILK, 5
    craft.CheckGoal()
    check("pieces still needed later: nothing is dropped", stops, 0)
    check("the surplus is reported", craft.Progress().excess, 17 - 5)
    demand = 1
    craft.CheckGoal()
    check("only the running cast is needed: the series ends behind it", stops, 1)
    check("running cast is kept", craft.Progress().batch, 37)
    check("dropped", craft.Progress().dropped, 16)
    succeed(SILK)
    check("series over after it", craft.IsCrafting(), false)

    reset()
    craft.Start(SILK, 10, { goal = 10, route = route })
    casting, demand, canStop = SILK, 0, false
    craft.CheckGoal()
    check("a client without stopping: reported only", craft.Progress().excess, 10)
    check("series keeps its length", craft.Progress().batch, 10)

    reset()
    craft.Start(SILK, 10, { goal = 10, route = route })
    casting = SILK
    check("stop by click", craft.Stop(), true)
    check("keeps the running cast", craft.Progress().batch, 1)

    -- outside a route nothing is ever ended on its own
    reset()
    inRoute = false
    craft.Start(SILK, 10, { goal = 10 })
    casting, demand = SILK, 0
    craft.CheckGoal()
    check("normal series untouched", stops, 0)
    check("not marked as route series", craft.GetJob().route, nil)

    -- every entry point: the series itself carries the route
    reset()
    craft.Start(SILK, 10, { goal = 10 })
    check("started by any ForeverCraft click: route series", craft.GetJob().route, route)
    craft.OnSpellcast("UNIT_SPELLCAST_INTERRUPTED", "Cast-b", SILK)
    craft.OnCraftRecipe(SILK, 4)
    check("the game's own button: also a route series", craft.GetJob().route, route)
    casting, demand = SILK, 0
    craft.CheckGoal()
    check("but never ended on its own", stops, 0)
    check("only reported", craft.Progress().excess, 4)

    -- the professions window, no order at all (also after a reload)
    reset()
    ForeverCraftShopping[SILK] = { items = {}, perCraft = { [SILKCLOTH] = 4 }, done = 0, target = 9,
        professionID = TAILORING }
    craft.OnCraftRecipe(SILK, 5)
    check("no order: one is made for the route recipe", craft.GetJob() and craft.GetJob().id, SILK)
    check("series of the game's count", craft.Progress().batch, 5)
    check("crafting", craft.IsCrafting(), true)
    casting = SILK; succeed(SILK)
    check("counted once", craft.Progress().completed, 1)
    check("plan counted once", ForeverCraftShopping[SILK].done, 1)

    -- only the cast is seen
    reset()
    craft.OnSpellcast("UNIT_SPELLCAST_START", "Cast-r", SILK)
    check("a cast alone starts the display", craft.IsCrafting(), true)
    check("one craft known", craft.Progress().batch, 1)

    -- another order is shown or still running: the route recipe takes over
    reset()
    readyOrder(BANNER, 3)
    craft.OnCraftRecipe(SILK, 2)
    check("route recipe replaces another order", craft.GetJob().id, SILK)
    reset()
    inRoute = false
    craft.OnCraftRecipe(SILK, 2)
    check("outside a route without an order: nothing taken over", craft.GetJob(), nil)

    -- abort and start again
    reset()
    craft.Start(SILK, 10, { goal = 10 })
    craft.OnSpellcast("UNIT_SPELLCAST_INTERRUPTED", "Cast-c", SILK)
    check("aborted", craft.GetState(), "INTERRUPTED")
    craft.Start(SILK, 10, { goal = 10 })
    check("started again", craft.IsCrafting(), true)
    check("from zero", craft.Progress().completed, 0)
    env.routeOf = function() end
end

print("-- 21: time left covers every open craft, not only the running series --")
do
    local SILK, SILKCLOTH = 3839, 4306
    local openCrafts, castMS, leftMS, casting
    local route = { profession = TAILORING, index = 1 }
    env.routeOf = function(id) if id == SILK then return route end end
    env.routeOpen = function() return openCrafts end
    env.castSeconds = function() return 60 end
    env.cast = function()
        if casting then
            local now = world.now * 1000
            return casting, now + leftMS - castMS, now + leftMS
        end
    end
    env.castingSpell = function() return casting end
    env.demand = function() end
    local function seconds() return math.floor(craft.Progress().seconds * 10 + 0.5) / 10 end
    local function reset()
        fresh()
        casting, castMS = nil, 60000
        bags[SILKCLOTH] = 400
        world.active, world.selected = TAILORING, SILK
    end

    -- Stormcloth shoulders: 27 open, the series holds 13 of them
    reset()
    openCrafts = 27
    craft.Start(SILK, 13, { goal = 27 })
    casting, leftMS = SILK, 55000
    check("series shorter than the open crafts", craft.Progress().batch, 13)
    check("27 open, 55 s left: 26:55", seconds(), 26 * 60 + 55)
    -- three made, 24 open, 25.1 s left
    for done = 1, 3 do casting = SILK; openCrafts = 27 - done; succeed(SILK) end
    casting, leftMS = SILK, 25100
    check("three made", craft.Progress().completed, 3)
    check("24 open, 25.1 s left: 23:25.1", seconds(), 23 * 60 + 25.1)
    leftMS = 12000
    check("counts down with the cast", seconds(), 23 * 60 + 12)
    casting = nil
    check("between casts: every open craft in full", seconds(), 24 * 60)
    casting, leftMS, castMS = SILK, 50000, 54000
    check("a modified cast time counts for all", seconds(), 50 + 23 * 54)
    check("one basis for other views", craft.Duration(SILK), 54)
    openCrafts = 0
    check("nothing open any more: only the running cast", seconds(), 50)
    -- a new series does not inherit the measured time
    craft.OnSpellcast("UNIT_SPELLCAST_INTERRUPTED", "Cast-mod", SILK)
    casting, openCrafts = nil, 24
    check("outside a series: the client's time", craft.Duration(SILK), 60)
    craft.Start(SILK, 5, { goal = 24 })
    check("new series: no outdated measurement", seconds(), 24 * 60)

    -- without a route: the whole planned order
    reset()
    env.routeOf = function() end
    addon.AddShoppingRecipe(ForeverCraftShopping, SILK, 27)
    craft.Start(SILK, 13)
    casting, leftMS = SILK, 55000
    check("planned order: series of 13", craft.Progress().batch, 13)
    check("planned order: all 27 counted", seconds(), 26 * 60 + 55)
    craft.Cancel("test")
end

-- 0.1.217: "go to recipe" (craft.Show) only navigates: it selects the order and the recipe, opens the profession
-- when needed, never crafts and never counts anything
do
    fresh()
    -- the block before this one replaced these two
    env.castingSpell = function() return world.casting end
    env.routeOf = function() end
    local crafted = 0
    env.craftRecipe = function() crafted = crafted + 1; return true end
    addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 1)
    addon.AddShoppingRecipe(ForeverCraftShopping, BAG2, 3)
    addon.AddShoppingRecipe(ForeverCraftShopping, MULTI, 2)
    bags[CLOTH], bags[THREAD] = 40, 5
    world.active, world.craftable = TAILORING, 5

    check("show: profession open -> shown", craft.Show(BAG2), "shown")
    check("show: recipe selected by ID", world.selected, BAG2)
    check("show: order is the shown recipe", craft.GetJob().id, BAG2)
    check("show: open quantity from the plan", craft.GetOpen(), 3)
    check("show: no craft started", crafted, 0)
    check("show: nothing counted", ForeverCraftShopping[BAG2].done, 0)
    check("show: state ready, not crafting", craft.IsCrafting(), false)
    check("show: choice = open quantity", craft.GetChoice(), 3)

    -- between several planned recipes
    check("show: other recipe", craft.Show(BAG), "shown")
    check("show: other recipe selected", world.selected, BAG)
    check("show: its own open quantity", craft.GetOpen(), 1)
    check("show: recipe with several results per craft", craft.Show(MULTI), "shown")
    check("show: that recipe's open crafts (not items)", craft.GetOpen(), 2)
    check("show: still nothing crafted", crafted, 0)

    -- another profession open: the profession is opened first, the recipe follows
    fresh()
    addon.AddShoppingRecipe(ForeverCraftShopping, ENCHANT, 1)
    world.active = TAILORING
    check("show: other profession -> opened", craft.Show(ENCHANT), "opened")
    check("show: state while the profession opens", stateIs(), S.OPENING_PROFESSION)
    world.active, world.craftable = ENCHANTING, 5
    craft.OnData()
    check("show: recipe selected after the profession opened", world.selected, ENCHANT)

    -- refusals
    fresh()
    check("show: recipe not in the plan", craft.Show(BAG), "nothing_open")
    check("show: no recipe", craft.Show(nil), "recipe_unknown")
    addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 1)
    world.combat = true
    check("show: refused in combat", craft.Show(BAG), "combat")
    world.combat = false
    C_TradeSkillUI.GetRecipeInfo = (function(base)
        return function(id) local info = base(id); if info and id == BAG then info.learned = false end; return info end
    end)(C_TradeSkillUI.GetRecipeInfo)
    world.active, world.craftable = TAILORING, 5
    craft.Select(BAG)
    check("show: recipe not learned", craft.Show(BAG), "unlearned")
    C_TradeSkillUI.GetRecipeInfo = function(id)
        local recipe = recipes[id]
        return recipe and { recipeID = id, name = recipe.name, learned = true } or nil
    end

    -- a running series is never disturbed
    fresh()
    addon.AddShoppingRecipe(ForeverCraftShopping, BAG, 2)
    addon.AddShoppingRecipe(ForeverCraftShopping, BAG2, 2)
    bags[CLOTH], bags[THREAD] = 40, 5
    world.active, world.craftable = TAILORING, 5
    env.craftRecipe = function() return true end
    check("show: series started by the craft button", craft.Start(BAG, 2), "started")
    check("show: refused while a series runs", craft.Show(BAG2), "busy")
    check("show: the series' order is kept", craft.GetJob().id, BAG)
    -- only the confirmed cast counts, never the navigation
    succeed(BAG)
    check("show: one confirmed cast counted", ForeverCraftShopping[BAG].done, 1)
    succeed(BAG)
    check("show: last confirmed cast removes the entry", ForeverCraftShopping[BAG], nil)
    check("show: the other entry untouched", ForeverCraftShopping[BAG2].done, 0)

    -- the open quantity goes into the professions window's own quantity box, capped to what can be crafted
    fresh()
    env.castingSpell = function() return world.casting end
    addon.AddShoppingRecipe(ForeverCraftShopping, BAG2, 4)
    bags[CLOTH], bags[THREAD] = 40, 5
    world.active, world.craftable, world.box = TAILORING, 5, nil
    check("take: shown", craft.Show(BAG2), "shown")
    check("take: box = open quantity", world.box, 4)
    fresh()
    addon.AddShoppingRecipe(ForeverCraftShopping, BAG2, 4)
    world.active, world.craftable, world.box = TAILORING, 2, nil
    craft.Show(BAG2)
    check("take: box capped to the craftable quantity", world.box, 2)
    fresh()
    addon.AddShoppingRecipe(ForeverCraftShopping, BAG2, 4)
    world.active, world.craftable, world.box = TAILORING, 0, nil
    craft.Show(BAG2)
    check("take: nothing craftable -> box untouched", world.box, nil)
    -- progress: after a confirmed craft the box follows the remaining open quantity
    fresh()
    addon.AddShoppingRecipe(ForeverCraftShopping, BAG2, 3)
    bags[CLOTH], bags[THREAD] = 40, 5
    world.active, world.craftable, world.box = TAILORING, 5, nil
    craft.Show(BAG2)
    check("take: first box", world.box, 3)
    env.craftRecipe = function() return true end
    check("take: series by the craft button", craft.Start(BAG2, 1), "started")
    succeed(BAG2)
    check("take: progress counted", ForeverCraftShopping[BAG2].done, 1)
    check("take: box follows the remaining open quantity", world.box, 2)
    -- another recipe chosen by the player: no more overriding
    fresh()
    addon.AddShoppingRecipe(ForeverCraftShopping, BAG2, 3)
    world.active, world.craftable, world.box = TAILORING, 5, nil
    craft.Show(BAG2)
    world.box = 7
    craft.PlayerChose(BAG)
    craft.Evaluate()
    check("take: player's own choice is not overridden", world.box, 7)

    -- cooldown: shown, navigation still possible
    fresh()
    addon.AddShoppingRecipe(ForeverCraftShopping, COOLDOWN, 1)
    world.active, world.craftable = TAILORING, 5
    world.cooldown[COOLDOWN] = 3600
    check("show: recipe on cooldown can be shown", craft.Show(COOLDOWN), "shown")
    check("show: cooldown is the reason it can not craft", select(2, craft.GetState()), "cooldown")
    check("show: cooldown does not count anything", ForeverCraftShopping[COOLDOWN].done, 0)
    fresh()
end

print("")
if failures == 0 then
    print(("ALL OK (%d checks)"):format(total))
    os.exit(0)
else
    print(("%d FAILURE(S) of %d"):format(failures, total))
    os.exit(1)
end
