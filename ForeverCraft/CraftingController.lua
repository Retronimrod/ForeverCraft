local _, addon = ...
-- Central crafting control for orders started from the planning list.
--
-- One state machine owns the order state. The planning list, the order panel on the
-- professions page and the progress window only DISPLAY it; none of them decides on
-- success or completion. Blizzard's own professions window does the crafting: the
-- player always clicks to start, ForeverCraft never casts, repeats or confirms on its own.
--
-- Plan accounting (ForeverCraftShopping) happens in exactly one place, OnSpellcast():
-- one confirmed UNIT_SPELLCAST_SUCCEEDED of a planned recipe = one craft, deduplicated
-- by castGUID. Clicks, cast starts, timers, window/recipe changes and failed or
-- interrupted casts never change the plan.

local craft = {}
addon.craft = craft

local S = {
    IDLE = "IDLE",
    OPENING_PROFESSION = "OPENING_PROFESSION",
    LOADING_RECIPE = "LOADING_RECIPE",
    VALIDATING = "VALIDATING",
    READY = "READY",
    CRAFTING = "CRAFTING",
    INTERRUPTED = "INTERRUPTED",
    COMPLETED = "COMPLETED",
    ERROR = "ERROR",
}
craft.STATES = S

-- Safety net only: preparation is driven by events (profession shown, recipe list
-- updated, recipe form initialised). Only an order for which the client never reported
-- any profession data is dropped after this time, so it does not wait forever.
local PREPARE_TIMEOUT = 20
-- A series that stopped without any cast event (no cast running for this long after
-- the last activity) is shown as interrupted. Display state only; plan counts are
-- never touched by it.
local IDLE_GRACE = 3
local MAX_RECIPE_REQUESTS = 3
local LOG_LIMIT = 400

local state, reason = S.IDLE, nil
local job
local lastError
local nextToken = 0
local listeners = {}
local seenCasts, seenOrder = {}, {}

local TAKE_PASSES = 3

local function secret(value)
    return issecretvalue and issecretvalue(value)
end

------------------------------------------------------------------------------
-- Environment: real client functions by default; Core.lua adds the professions
-- page accessors, tests replace everything with stubs.
------------------------------------------------------------------------------
local env = {}
craft.env = env

function env.now() return GetTime and GetTime() or 0 end
function env.after(seconds, callback)
    if C_Timer and C_Timer.After then C_Timer.After(seconds, callback) end
end
function env.inCombat() return InCombatLockdown and InCombatLockdown() or false end
function env.castingSpell()
    if not UnitCastingInfo then return nil end
    local name, _, _, _, _, _, _, _, spellID = UnitCastingInfo("player")
    if not name then return nil end
    if spellID == nil or secret(spellID) then return true end
    return spellID
end
function env.profession(recipeID)
    local lookup = C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoByRecipeID
    local info = lookup and lookup(recipeID)
    if not info then return nil end
    return info.parentProfessionID or info.professionID, info.parentProfessionName or info.professionName
end
function env.recipeName(recipeID)
    local info = C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(recipeID)
    local spellName = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(recipeID)
    return (info and info.name) or spellName or ("#" .. tostring(recipeID))
end
function env.cooldown(recipeID)
    local get = C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown
    if not get then return nil end
    local ok, seconds = pcall(get, recipeID)
    if ok and type(seconds) == "number" and not secret(seconds) and seconds > 0 then return seconds end
end
function env.schematic(recipeID)
    local get = C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic
    return get and get(recipeID, false)
end
-- Enchantments without a created item need a target and Blizzard's own confirmation
-- dialogs; they are prepared, but never started from ForeverCraft's buttons.
function env.isEnchant(recipeID, professionID)
    local info = C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(recipeID)
    if info and info.isEnchantingRecipe == true then return true end
    local data = env.schematic(recipeID)
    local output = data and data.outputItemID
    return professionID == 333 and (not output or output == 0)
end
-- Provided by Core.lua (the professions page): activeProfession(), selectedRecipeID(),
-- craftableCount(), createEnabled(), setQuantity(count), openRecipe(recipeID).
function env.activeProfession() return nil end
function env.selectedRecipeID() return nil end
function env.craftableCount() return nil end
function env.createEnabled() return false end
function env.setQuantity() return false end
function env.openRecipe() return false end
-- The profession data can be read: not while the client is exchanging it.
function env.dataReady()
    local trade = C_TradeSkillUI
    if trade and trade.IsDataSourceChanging and trade.IsDataSourceChanging() then return false end
    if trade and trade.IsTradeSkillReady and trade.IsTradeSkillReady() == false then return false end
    return true
end
function env.recipeInfo(recipeID)
    return C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(recipeID)
end
function env.itemCount(itemID) return C_Item.GetItemCount(itemID, false) or 0 end
-- Makes the professions window show the recipe if its own selection did not. -> shown
function env.showRecipe() return false end
function env.castSeconds(recipeID)
    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(recipeID)
    return info and info.castTime and info.castTime > 0 and info.castTime / 1000 or nil
end
-- The running cast of the player. -> spellID, start and end in milliseconds; nil if unreadable
function env.cast()
    if not UnitCastingInfo then return end
    local _, _, _, startMS, endMS, _, _, _, spellID = UnitCastingInfo("player")
    if not spellID or secret(spellID) or secret(startMS) or secret(endMS) then return end
    return spellID, startMS, endMS
end
-- Ends a craft series after the cast that is running. -> true if the client took it
function env.stopRepeat()
    local stop = C_TradeSkillUI and C_TradeSkillUI.StopRecipeRepeat or StopTradeSkillRepeat
    if not stop then return false end
    return (pcall(stop))
end
-- Crafts of a recipe the started routes and the plan still need; nil if no route has it.
function env.demand(recipeID) return addon.tracker and addon.tracker.demand and addon.tracker.demand(recipeID) end
-- The open step of an active route this recipe belongs to, or nil.
function env.routeOf(recipeID) return addon.tracker and addon.tracker.match and addon.tracker.match(recipeID) end
-- Crafts the route step of a series still needs; nil if the step is gone.
function env.routeOpen(route)
    local tracker = addon.tracker
    if not (tracker and tracker.stepProgress) then return end
    local made, total = tracker.stepProgress(route.profession, route.index, route.part)
    return total and total - made
end
-- The game's own craft call. It needs the player's click: only craft.Start() uses it.
function env.craftRecipe(recipeID, count)
    local run = C_TradeSkillUI and C_TradeSkillUI.CraftRecipe
    if not run then return false end
    return (pcall(run, recipeID, count))
end

------------------------------------------------------------------------------
-- Diagnostics (off by default, ForeverCraftDB.craftDebug)
------------------------------------------------------------------------------
function craft.LogEnabled()
    return ForeverCraftDB and ForeverCraftDB.craftDebug == true
end

function craft.Log(text, ...)
    if not craft.LogEnabled() then return end
    if select("#", ...) > 0 then
        local ok, formatted = pcall(string.format, text, ...)
        text = ok and formatted or text
    end
    local log = ForeverCraftDB.craftLog
    if type(log) ~= "table" then
        log = {}
        ForeverCraftDB.craftLog = log
    end
    log[#log + 1] = (date and date("%H:%M:%S") or "") .. "  " .. tostring(text)
    while #log > LOG_LIMIT do table.remove(log, 1) end
end

function craft.GetLog()
    local log = ForeverCraftDB and ForeverCraftDB.craftLog
    return type(log) == "table" and log or {}
end

function craft.ClearLog()
    if ForeverCraftDB then ForeverCraftDB.craftLog = {} end
end

------------------------------------------------------------------------------
-- State helpers
------------------------------------------------------------------------------
function craft.OnChange(callback) listeners[#listeners + 1] = callback end

-- callback(recipeID, countedToPlan): once per confirmed craft, after the plan was updated.
local confirmed = {}
function craft.OnConfirmed(callback) confirmed[#confirmed + 1] = callback end

local notifying
local function notify()
    if notifying then return end
    notifying = true
    for _, callback in ipairs(listeners) do callback(state, job) end
    notifying = false
end

local function setState(new, why)
    if new ~= state or why ~= reason then
        craft.Log("State %s -> %s%s", state, new, why and (" (" .. why .. ")") or "")
    end
    state, reason = new, why
    notify()
end

function craft.GetState() return state, reason end
function craft.GetJob() return job end
function craft.GetLastError() return lastError end

function craft.IsActive() return job ~= nil and state ~= S.IDLE end
function craft.IsCrafting() return state == S.CRAFTING end
function craft.IsLocked(recipeID) return state == S.CRAFTING and job ~= nil and job.id == recipeID end

local function plan() return ForeverCraftShopping end

-- Open crafts of the order: plan orders read the live plan entry, intermediate crafts
-- (materials for a planned recipe) carry their own goal.
function craft.GetOpen(order)
    order = order or job
    if not order then return 0 end
    if order.kind == "intermediate" then return math.max(0, order.goal - order.made) end
    local current = plan()
    return addon.GetPlanOpen(order.id, current and current[order.id]) or 0
end

-- target / done of the whole order (for the progress display).
function craft.GetProgress(order)
    order = order or job
    if not order then return 0, 0 end
    if order.kind == "intermediate" then return order.made, order.goal end
    local entry = plan() and plan()[order.id]
    if type(entry) == "table" and entry.target then return entry.done or 0, entry.target end
    -- Finished orders are removed from the plan; the order itself remembers its size.
    return order.finalDone or 0, order.finalTarget or 0
end

function craft.GetYield(recipeID)
    local data = env.schematic(recipeID)
    local low = data and tonumber(data.quantityMin) or 1
    local high = data and tonumber(data.quantityMax) or low
    if low < 1 then low = 1 end
    if high < low then high = low end
    return low, high
end

local function rememberCast(guid)
    if not guid or secret(guid) then return true end
    if seenCasts[guid] then return false end
    seenCasts[guid] = true
    seenOrder[#seenOrder + 1] = guid
    if #seenOrder > 64 then seenCasts[table.remove(seenOrder, 1)] = nil end
    return true
end

local function fail(why)
    if job then
        lastError = { id = job.id, name = job.name, reason = why }
        craft.Log("Order %s failed: %s", job.name, why)
    end
    job = nil
    setState(S.ERROR, why)
end

function craft.Cancel(why)
    if not job and state == S.IDLE then return end
    craft.Log("Order ended: %s (%s)", job and job.name or "-", why or "player")
    job, lastError = nil, nil
    setState(S.IDLE, why)
end

-- Clears a shown error or completed order once the player has seen it.
function craft.Dismiss()
    if state == S.ERROR or state == S.COMPLETED then
        job, lastError = nil, nil
        setState(S.IDLE)
    end
end

------------------------------------------------------------------------------
-- Selecting an order
------------------------------------------------------------------------------
-- options.goal: number of crafts for an intermediate craft (not a plan entry).
function craft.Select(recipeID, options)
    options = options or {}
    if not recipeID then return false, "recipe_unknown" end
    if state == S.CRAFTING then
        craft.Log("Select %s ignored: a series is still running", tostring(recipeID))
        return false, "busy"
    end
    nextToken = nextToken + 1
    local professionID, professionName = env.profession(recipeID)
    local order = {
        token = nextToken, id = recipeID, name = options.name or env.recipeName(recipeID),
        kind = options.goal and "intermediate" or "plan", goal = options.goal, made = 0,
        professionID = professionID, professionName = professionName,
        requests = 0, generation = 0, batch = 0, batchDone = 0, sessionDone = 0, craftable = 0,
        autoSelect = not options.silent,
    }
    job, lastError = order, nil
    craft.Log("Order selected: %s", order.name)
    craft.Log("Recipe ID: %s · profession %s (%s) · kind %s", tostring(recipeID),
        tostring(professionID), tostring(professionName), order.kind)
    local open = craft.GetOpen(order)
    craft.Log("Open quantity: %d", open)
    if open < 1 then fail("nothing_open"); return false, "nothing_open" end
    if not professionID then fail("recipe_unknown"); return false, "recipe_unknown" end
    order.manual = env.isEnchant(recipeID, professionID) and true or false
    if order.manual then craft.Log("Enchantment: prepared only, started with Blizzard's button") end
    local active = env.activeProfession()
    setState(active == professionID and S.LOADING_RECIPE or S.OPENING_PROFESSION)
    env.after(PREPARE_TIMEOUT, function()
        if job == order and not order.reached and not order.dataSeen
            and (state == S.OPENING_PROFESSION or state == S.LOADING_RECIPE or state == S.VALIDATING) then
            fail("timeout")
        end
    end)
    craft.Evaluate()
    return true
end

-- Player asked to show the order's recipe again (after selecting another one).
function craft.RequestRecipe()
    if not job or state == S.CRAFTING then return end
    job.requests, job.requestedAt, job.autoSelect = 0, nil, true
    craft.Evaluate()
end

-- One request per delivery of profession data: while the client is still loading, a request
-- is lost, and repeating it right away cannot help.
local function requestRecipe(order)
    if order.requests >= MAX_RECIPE_REQUESTS or order.requestedAt == order.generation then return end
    if not env.dataReady() then return end
    order.requests, order.requestedAt = order.requests + 1, order.generation
    local ok = env.openRecipe(order.id)
    craft.Log("OpenRecipe(%s) request %d -> %s", tostring(order.id), order.requests, tostring(ok))
end

------------------------------------------------------------------------------
-- Evaluation: called on every relevant event (profession shown, recipe list
-- updated, recipe form initialised, bags changed, combat ended, ...).
------------------------------------------------------------------------------
function craft.Evaluate()
    local order = job
    if not order or state == S.CRAFTING or state == S.COMPLETED then return end
    local open = craft.GetOpen(order)
    if open < 1 then
        if order.sessionDone > 0 then
            setState(S.COMPLETED)
        else
            craft.Cancel("order_removed")
        end
        return
    end
    local active = env.activeProfession()
    if not active then
        -- Window not (yet) open: keep waiting while it is being opened, otherwise the
        -- order ends; the plan itself is unchanged.
        if state ~= S.OPENING_PROFESSION then craft.Cancel("window_closed") end
        return
    end
    if active ~= order.professionID then
        setState(S.OPENING_PROFESSION, order.recipeShown and "other_profession" or nil)
        return
    end
    local selected = env.selectedRecipeID()
    if selected ~= order.id then
        -- Until the order's recipe was shown once, ForeverCraft selects it (again on
        -- each relevant event, a few times at most). Afterwards a different recipe is
        -- the player's choice and is never overridden.
        if order.recipeShown and not order.autoSelect then
            setState(S.LOADING_RECIPE, "other_recipe")
            return
        end
        setState(S.LOADING_RECIPE, order.requests >= MAX_RECIPE_REQUESTS and "recipe_not_selected" or nil)
        requestRecipe(order)
        return
    end
    if not order.recipeShown then
        order.recipeShown = true
        craft.Log("Recipe selected")
    end
    order.autoSelect = false
    local why
    local craftable = env.craftableCount()
    if env.inCombat() then
        why = "combat"
    elseif env.cooldown(order.id) then
        why = "cooldown"
    elseif type(craftable) ~= "number" then
        if state ~= S.INTERRUPTED then setState(S.VALIDATING, "loading") end
        return
    elseif craftable < 1 then
        why = "no_materials"
    elseif not order.manual and not env.createEnabled() then
        why = "blizzard_disabled"
    end
    order.reached = true
    local previous = order.craftable
    order.craftable = why and 0 or math.min(open, craftable)
    if not why and order.craftableLogged ~= order.craftable then
        order.craftableLogged = order.craftable
        craft.Log("Craftable: %d (professions window %d, open %d)", order.craftable, craftable, open)
    end
    if order.craftable > 0 then
        order.choice = math.max(1, math.min(order.choice or order.craftable, order.craftable))
    end
    -- The open quantity goes into the professions window's own quantity box (capped to what can be crafted
    -- now); a few passes, because the window may reset the box while it finishes showing the recipe.
    if not why and not order.manual and (order.takeQuantity or 0) > 0 and order.craftable > 0
        and not env.castingSpell() then
        order.takeQuantity = order.takeQuantity - 1
        env.setQuantity(order.craftable)
    end
    local new = why and S.ERROR or (state == S.INTERRUPTED and S.INTERRUPTED or S.READY)
    if new == state and (why or reason) == reason and previous ~= order.craftable then
        notify()
    end
    setState(new, why or (new == S.INTERRUPTED and reason or nil))
end

function craft.CanCraft()
    return job ~= nil and not job.manual and (state == S.READY or state == S.INTERRUPTED) and job.craftable > 0
end

function craft.SetChoice(count)
    if not job then return end
    count = math.floor(tonumber(count) or 1)
    local new = math.max(1, math.min(count, math.max(1, job.craftable)))
    if new ~= job.choice then
        job.choice = new
        notify()
    end
end

function craft.GetChoice()
    return job and job.choice or 1
end

------------------------------------------------------------------------------
-- Starting a series: called from the PreClick of ForeverCraft's craft buttons,
-- right before the secure click on Blizzard's own Create button.
------------------------------------------------------------------------------
-- Every series, however it was started: whether it belongs to a route decides which display
-- shows it. ownClick: started through ForeverCraft, which may then end a surplus.
local function beginSeries(order, ownClick)
    order.route = env.routeOf(order.id)
    order.autoStop = ownClick and order.route ~= nil or nil
    order.dropped, order.excess, order.followed = nil, nil, nil
    order.takeQuantity = nil
    -- a cast time measured earlier may be outdated by now
    order.castDuration = nil
end

-- A craft of a route recipe that no order describes (professions window, other order shown,
-- after a reload): it gets one, so every display reads the same state. -> order or nil
local function adopt(recipeID, count)
    if not env.routeOf(recipeID) then return end
    if job and job.id == recipeID and state ~= S.IDLE then return job end
    if job and state == S.CRAFTING then
        -- the client casts one recipe at a time: the other series is over
        job.batch, job.batchDone = 0, 0
        setState(S.INTERRUPTED, "series_stopped")
    end
    local planned = addon.GetPlanOpen(recipeID, plan() and plan()[recipeID]) or 0
    if not craft.Select(recipeID, { silent = true, goal = planned < 1 and count or nil }) then return end
    -- the client is crafting it, so the recipe is there
    job.reached = true
    return job
end

function craft.BeginCraft(count)
    local order = job
    count = math.floor(tonumber(count) or 0)
    local why
    if not order then
        why = "no_order"
    elseif order.manual then
        why = "manual"
    elseif state ~= S.READY and state ~= S.INTERRUPTED then
        why = "state_" .. state
    end
    if not why then
        craft.Evaluate()
        if state ~= S.READY and state ~= S.INTERRUPTED then why = reason or ("state_" .. state) end
    end
    if not why then
        if env.castingSpell() then
            why = "casting"
        elseif env.selectedRecipeID() ~= order.id then
            why = "wrong_recipe"
        elseif count < 1 or count > order.craftable then
            why = "quantity"
        elseif not env.setQuantity(count) then
            why = "quantity_box"
        end
    end
    if why then
        craft.Log("Craft request %d refused: %s", count, why)
        if order and state ~= S.CRAFTING then notify() end
        return false, why
    end
    order.batch, order.batchDone, order.apiConfirmed = count, 0, false
    order.lastActivity = env.now()
    beginSeries(order, true)
    craft.Log("Craft started: %d (open %d)", count, craft.GetOpen(order))
    setState(S.CRAFTING)
    return true
end

-- Hook of C_TradeSkillUI.CraftRecipe / CraftEnchant (when the client has them): the
-- real number of casts Blizzard started. Also picks up series that the player started
-- with Blizzard's own button while the order is shown.
function craft.OnCraftRecipe(recipeID, numCasts)
    if secret(recipeID) or secret(numCasts) then return end
    craft.Log("API CraftRecipe(%s, %s)", tostring(recipeID), tostring(numCasts))
    numCasts = math.max(1, math.floor(tonumber(numCasts) or 1))
    local order = job
    local known = order ~= nil and recipeID == order.id
    if known and state == S.CRAFTING then
        order.apiConfirmed = true
        if numCasts ~= order.batch then
            craft.Log("Blizzard started %d instead of %d", numCasts, order.batch)
            order.batch = numCasts
        end
        notify()
    elseif known and (state == S.READY or state == S.INTERRUPTED or state == S.ERROR) or adopt(recipeID, numCasts) then
        -- the game's own button
        order = job
        beginSeries(order, false)
        order.batch, order.batchDone, order.apiConfirmed = numCasts, 0, true
        order.lastActivity = env.now()
        craft.Log("Series started with the game's button: %d", numCasts)
        setState(S.CRAFTING)
    end
end

local function finishBatch()
    local order = job
    local open = craft.GetOpen(order)
    craft.Log("Series finished: %d / %d · open %d", order.batchDone, order.batch, open)
    order.batch, order.batchDone = 0, 0
    if open < 1 then
        setState(S.COMPLETED)
    else
        order.takeQuantity = TAKE_PASSES
        setState(S.VALIDATING)
        craft.Evaluate()
    end
end

------------------------------------------------------------------------------
-- Crafting from a click: the shared action of the route card, the list and the planned
-- crafts. It does not depend on what the professions window has selected or filtered:
-- the recipe is named by its ID in the game's own craft call.
------------------------------------------------------------------------------
-- The recipe's profession is open and its data is loaded.
function craft.Ready(recipeID)
    local professionID = recipeID and env.profession(recipeID)
    if not professionID or env.activeProfession() ~= professionID or not env.dataReady() then return false end
    return env.recipeInfo(recipeID) ~= nil
end

-- Crafts the bags allow, from the game's schematic. -> number, or nil and "loading"/"choice"
function craft.CountFor(recipeID)
    local data = env.schematic(recipeID)
    if not data or not addon.GetRequiredReagents then return nil, "loading" end
    local items, hasChoice = addon.GetRequiredReagents(data)
    if hasChoice then return nil, "choice" end
    local possible
    for itemID, per in pairs(items or {}) do
        if per > 0 then possible = math.min(possible or math.huge, math.floor(env.itemCount(itemID) / per)) end
    end
    if not possible then return nil, "loading" end
    return possible
end

-- A click asked for the profession and it is still not shown (also while another profession
-- is): the next click casts the profession spell.
function craft.OpenFailed(recipeID)
    return job ~= nil and job.id == recipeID and job.openClicked == true
        and env.activeProfession() ~= job.professionID and env.dataReady()
end

-- The visible window shows the recipe that is being crafted. Not over a recipe the player
-- clicked, and outside a series only until the order's recipe was shown once.
function craft.SyncShown()
    local order = job
    if not order or order.browsing or state ~= S.CRAFTING
        and (order.recipeShown or not order.openClicked) then return end
    if env.activeProfession() ~= order.professionID or not env.dataReady() then return end
    if env.selectedRecipeID() == order.id then return end
    craft.Log("Showing recipe %s in the window", tostring(order.id))
    env.showRecipe(order.id)
end

-- The player clicked a recipe in the window's list: that choice stays.
function craft.PlayerChose(recipeID)
    if job then job.browsing = recipeID ~= job.id or nil end
    if job and recipeID ~= job.id then job.takeQuantity = nil end
end

-- Profession data arrived or changed.
function craft.OnData()
    local order = job
    if not order then return end
    order.generation, order.dataSeen = order.generation + 1, true
    craft.Evaluate()
    craft.SyncShown()
end

-- Seconds of one craft, the one basis of every time shown: the cast measured in the running
-- series, else the client's current cast time of the recipe. Both include modifiers.
function craft.Duration(recipeID)
    if state == S.CRAFTING and job and job.id == recipeID and job.castDuration then return job.castDuration end
    return env.castSeconds(recipeID)
end

-- One source for every progress display. completed: confirmed crafts of the series; running:
-- the number of the craft being cast, if one is. open: crafts still to make, of the route step
-- or the whole order, which may be more than this series holds. seconds: casting time of those.
function craft.Progress()
    local order = job
    if not order then return end
    local result = { id = order.id, name = order.name, crafting = state == S.CRAFTING, batch = order.batch,
        completed = order.batchDone, dropped = order.dropped, excess = order.excess }
    if not result.crafting then return result end
    local spellID, startMS, endMS = env.cast()
    if spellID == order.id and type(startMS) == "number" and type(endMS) == "number" and endMS > startMS then
        local duration = (endMS - startMS) / 1000
        order.castDuration = duration
        result.castLeft = math.min(duration, math.max(0, endMS / 1000 - env.now()))
        result.fraction = 1 - result.castLeft / duration
        result.running = math.min(order.batchDone + 1, order.batch)
    end
    result.open = order.route and env.routeOpen(order.route) or craft.GetOpen(order)
    local duration = craft.Duration(order.id)
    local waiting = math.max(0, result.open - (result.running and 1 or 0))
    if duration then result.seconds = (result.castLeft or 0) + waiting * duration end
    return result
end

-- Ends the running series after the current cast. -> true if the client took it
local function endSeries(why)
    local order = job
    local casting = env.castingSpell() == order.id and 1 or 0
    local dropped = order.batch - order.batchDone - casting
    if dropped <= 0 or not env.stopRepeat() then return false end
    order.batch, order.excess = order.batchDone + casting, nil
    craft.Log("Series ended after %d (%s), %d dropped", order.batch, why, dropped)
    if why == "goal" then order.dropped = dropped end
    if casting == 0 then
        order.batch, order.batchDone = 0, 0
        setState(craft.GetOpen(order) < 1 and S.COMPLETED or S.VALIDATING)
        craft.Evaluate()
    else
        notify()
    end
    return true
end

-- From a click of the player.
function craft.Stop()
    if not job or state ~= S.CRAFTING then return false end
    return endSeries("player")
end

-- A series of a started route that has become longer than needed: once nothing is needed
-- beyond the running cast it is ended; if the client cannot, the surplus is only reported.
function craft.CheckGoal()
    local order = job
    if not order or state ~= S.CRAFTING or not order.route then return end
    local needed = env.demand(order.id)
    if not needed then return end
    local left = order.batch - order.batchDone
    local casting = env.castingSpell() == order.id and 1 or 0
    -- a series the player started in the game's window is only reported, never ended
    if order.autoStop and needed <= casting and left > casting and endSeries("goal") then return end
    local excess = left > needed and left - needed or nil
    if excess ~= order.excess then
        order.excess = excess
        notify()
    end
end

local function openFor(order)
    order.autoSelect, order.openClicked = true, true
    order.requests, order.requestedAt = 1, order.generation
    local ok = env.openRecipe(order.id)
    craft.Log("Open recipe %s on click -> %s", tostring(order.id), tostring(ok))
end

-- Navigation only (the "go to recipe" buttons of the list and the companion window): selects the plan
-- order of the recipe and shows it in the professions window, opening the profession first if needed.
-- It never crafts: the craft buttons stay the only way to start a series, and nothing is counted here.
-- -> "shown" | "opened" (the profession is still loading, the recipe follows) | "combat" | "busy"
--    | "nothing_open" | "recipe_unknown" | "unlearned"
function craft.Show(recipeID)
    if not recipeID then return "recipe_unknown" end
    if env.inCombat() then return "combat" end
    if state == S.CRAFTING then return "busy" end
    local planned = addon.GetPlanOpen(recipeID, plan() and plan()[recipeID]) or 0
    if planned < 1 then return "nothing_open" end
    local order = job
    if not order or order.id ~= recipeID or order.kind == "intermediate"
        or state == S.COMPLETED or state == S.ERROR and not order.reached then
        local ok, why = craft.Select(recipeID)
        if not ok then return why end
        order = job
        if not order then return "recipe_unknown" end
    end
    order.browsing, order.dropped, order.excess = nil, nil, nil
    order.takeQuantity = TAKE_PASSES
    local ready = craft.Ready(recipeID)
    if ready then
        local info = env.recipeInfo(recipeID)
        if info.learned == false then return "unlearned" end
    end
    openFor(order)
    craft.Evaluate()
    return ready and "shown" or "opened"
end

-- Only from a click of the player. wanted: how many are still needed. options.goal: an
-- order of its own with that many crafts, used if the plan holds fewer.
-- -> "started", count | "opened" (click again) | "manual" | "no_materials" | "unlearned"
--    | "combat" | "busy" | "cooldown" | "casting" | "loading" | "nothing_open" | "failed"
--    | "recipe_unknown"
function craft.Start(recipeID, wanted, options)
    if not recipeID then return "recipe_unknown" end
    if env.inCombat() then return "combat" end
    if state == S.CRAFTING then return "busy" end
    local planned = addon.GetPlanOpen(recipeID, plan() and plan()[recipeID]) or 0
    local goal = options and options.goal
    if goal and planned >= goal then goal = nil end
    if not goal and planned < 1 then return "nothing_open" end
    local order = job
    if not order or order.id ~= recipeID or (order.kind == "intermediate") ~= (goal ~= nil)
        or state == S.COMPLETED or state == S.ERROR and not order.reached then
        local ok, why = craft.Select(recipeID, goal and { goal = goal } or nil)
        if not ok then return why end
        order = job
        if not order then return "failed" end
    end
    order.browsing, order.dropped, order.excess = nil, nil, nil
    if not craft.Ready(recipeID) then
        openFor(order)
        return "opened"
    end
    local info = env.recipeInfo(recipeID)
    if info.learned == false then return "unlearned" end
    local fit, why = craft.CountFor(recipeID)
    if order.manual or why == "choice" then
        openFor(order)
        return "manual"
    end
    if env.cooldown(recipeID) then return "cooldown" end
    if not fit then return "loading" end
    if fit < 1 then return "no_materials" end
    local count = math.min(math.floor(tonumber(wanted) or craft.GetOpen(order)), fit, craft.GetOpen(order))
    if count < 1 then return "nothing_open" end
    if env.castingSpell() then return "casting" end
    -- show the recipe in the window; crafting does not wait for it
    if env.selectedRecipeID() ~= recipeID then env.openRecipe(recipeID) end
    if not env.craftRecipe(recipeID, count) then
        craft.Log("CraftRecipe(%s, %d) refused", tostring(recipeID), count)
        return "failed"
    end
    order.batch, order.batchDone, order.apiConfirmed = count, 0, true
    beginSeries(order, true)
    order.reached, order.autoSelect = true, false
    order.recipeShown = env.selectedRecipeID() == recipeID or nil
    order.craftable, order.lastActivity = count, env.now()
    craft.Log("Craft started by click: %d (wanted %s)", count, tostring(wanted))
    setState(S.CRAFTING)
    craft.SyncShown()
    return "started", count
end

------------------------------------------------------------------------------
-- Cast events (unit "player"): UNIT_SPELLCAST_START / _SUCCEEDED / _INTERRUPTED /
-- _FAILED with the payload (unit, castGUID, spellID).
------------------------------------------------------------------------------
function craft.OnSpellcast(event, castGUID, spellID)
    if spellID == nil or secret(spellID) then return false end
    -- a route recipe cast without the craft call being seen (e.g. after a reload)
    if event == "UNIT_SPELLCAST_START" and not (job and job.id == spellID
        and (state == S.CRAFTING or state == S.READY or state == S.INTERRUPTED)) and adopt(spellID, 1) then
        beginSeries(job, false)
        job.batch, job.batchDone, job.lastActivity = 1, 0, env.now()
        setState(S.CRAFTING)
    end
    local order = job
    local isOrder = order ~= nil and spellID == order.id
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        if not rememberCast(castGUID) then
            craft.Log("Duplicate success ignored (castGUID %s)", tostring(castGUID))
            return false
        end
        -- Every confirmed craft of a planned recipe counts once towards its plan,
        -- whether it was started from an order or by hand in the professions window.
        local current = plan()
        local entry = current and current[spellID]
        local beforeDone, beforeTarget = type(entry) == "table" and entry.done, type(entry) == "table" and entry.target
        local counted = current and addon.CompletePlannedCraft(current, spellID) or false
        for _, callback in ipairs(confirmed) do callback(spellID, counted) end
        if counted and isOrder and beforeTarget and not current[spellID] then
            order.finalDone, order.finalTarget = (beforeDone or 0) + 1, beforeTarget
        end
        if not isOrder then
            if counted then craft.Log("Craft outside the order counted to the plan: %s", tostring(spellID)) end
            if counted then notify() end
            return counted
        end
        if order.kind == "intermediate" then order.made = order.made + 1 end
        order.sessionDone = order.sessionDone + 1
        order.lastActivity = env.now()
        -- bags and skill follow a moment later
        if order.route then env.after(0.2, craft.CheckGoal) end
        if state == S.CRAFTING then
            order.batchDone = order.batchDone + 1
            craft.Log("Craft %d confirmed (castGUID %s) · open %d",
                order.batchDone, tostring(castGUID), craft.GetOpen(order))
            if order.batchDone >= order.batch or craft.GetOpen(order) < 1 then
                finishBatch()
            else
                notify()
            end
        else
            craft.Log("Craft confirmed outside a series · open %d", craft.GetOpen(order))
            if craft.GetOpen(order) < 1 then setState(S.COMPLETED) else notify(); craft.Evaluate() end
        end
        return true
    end
    if not isOrder then return false end
    if event == "UNIT_SPELLCAST_START" then
        order.lastActivity = env.now()
        if order.route then env.after(0, craft.CheckGoal) end
        if state ~= S.CRAFTING and (state == S.READY or state == S.INTERRUPTED) then
            -- Started with Blizzard's own button and the client has no CraftRecipe hook.
            beginSeries(order, false)
            order.batch, order.batchDone = 1, 0
            craft.Log("Cast started with the game's button")
            setState(S.CRAFTING)
        end
        return false
    end
    if (event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_FAILED") and state == S.CRAFTING then
        if castGUID and not secret(castGUID) and seenCasts[castGUID] then return false end
        -- A refused extra click while the same craft is still casting is not an interruption.
        if event == "UNIT_SPELLCAST_FAILED" and env.castingSpell() == order.id then return false end
        local why = event == "UNIT_SPELLCAST_FAILED" and "failed" or "interrupted"
        craft.Log("Craft %s · confirmed %d of %d · open %d", why, order.batchDone, order.batch, craft.GetOpen(order))
        order.batch, order.batchDone = 0, 0
        setState(S.INTERRUPTED, why)
        craft.Evaluate()
    end
    return false
end

-- Called while the progress display is shown. Ends a series that stopped without a
-- cast event; never changes plan counts.
function craft.CheckIdle()
    local order = job
    if state ~= S.CRAFTING or not order then return end
    if env.castingSpell() == order.id then
        order.lastActivity = env.now()
        return
    end
    if env.now() - (order.lastActivity or 0) < IDLE_GRACE then return end
    local why = order.batchDone == 0 and not order.apiConfirmed and "not_started" or "series_stopped"
    craft.Log("No cast running: %s · confirmed %d of %d", why, order.batchDone, order.batch)
    order.batch, order.batchDone = 0, 0
    setState(S.INTERRUPTED, why)
    craft.Evaluate()
end

-- Plan edited elsewhere (quantity changed, row removed, list cleared).
function craft.OnPlanChanged()
    if addon.rail then addon.rail.refresh() end
    if job and state ~= S.CRAFTING then craft.Evaluate() end
end

------------------------------------------------------------------------------
-- Event wiring (skipped in the offline tests, which call the handlers directly)
------------------------------------------------------------------------------
if CreateFrame then
    local frame = CreateFrame("Frame")
    for _, event in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED",
        "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED" }) do
        frame:RegisterUnitEvent(event, "player")
    end
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:SetScript("OnEvent", function(_, event, _, castGUID, spellID)
        if event == "PLAYER_REGEN_DISABLED" then
            if job and state ~= S.CRAFTING then craft.Evaluate() end
            return
        end
        craft.OnSpellcast(event, castGUID, spellID)
    end)
    -- profession data: looked at after Blizzard's own handlers ran
    local data = CreateFrame("Frame")
    for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED" }) do
        pcall(data.RegisterEvent, data, event)
    end
    local queued
    data:SetScript("OnEvent", function()
        if queued then return end
        queued = true
        env.after(0, function() queued = false; craft.OnData() end)
    end)
    local skills = CreateFrame("Frame")
    pcall(skills.RegisterEvent, skills, "SKILL_LINES_CHANGED")
    skills:SetScript("OnEvent", function() env.after(0.3, craft.CheckGoal) end)
    local trade = C_TradeSkillUI
    local function started(recipeID, numCasts) craft.OnCraftRecipe(recipeID, numCasts) end
    if hooksecurefunc and trade then
        if type(trade.CraftRecipe) == "function" then hooksecurefunc(trade, "CraftRecipe", started) end
        if type(trade.CraftEnchant) == "function" then hooksecurefunc(trade, "CraftEnchant", started) end
    end
end
