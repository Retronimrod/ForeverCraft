local _, addon = ...

-- Follows a started level route. No second guide engine: a route is a stored copy of a
-- planner result plus the crafts confirmed since it was started. What is done is derived
-- from the character (skill, rank, learned recipes, bags) every time it is asked for, so
-- nothing has to be ticked off and nothing finished is planned again. The tracker only
-- watches: it never buys, crafts or sells.

local tracker = {}
addon.tracker = tracker

local listeners, recount = {}, {}

-- Client access, replaceable for tests.
local env = {}
tracker.env = env

function env.profession(professionID)
    local live = addon.guide.profession(professionID)
    if live then return live.skill, live.cap end
end

function env.learned(recipeID, professionID)
    local key = addon.inventory and addon.inventory.currentKey()
    return addon.recipeBook.status(recipeID, key, professionID) == "learned"
end

function env.count(itemID)
    return C_Item.GetItemCount(itemID, false) or 0
end

function env.chance(recipeID, skill)
    return addon.GetEstimatedSkillChance({ recipeID = recipeID }, skill)
end

-- true if no skill point is possible for this recipe at this skill (the client's grey value is binding).
function env.now() return time() end

function env.gray(recipeID, skill)
    if env.chance(recipeID, skill) == 0 then return true end
    return addon.GetSkillVerdict and addon.GetSkillVerdict({ recipeID = recipeID }, skill).state == "gray" or false
end

-- Per character (SavedVariablesPerCharacter), one route per profession.
function tracker.db()
    ForeverCraftRoutes = type(ForeverCraftRoutes) == "table" and ForeverCraftRoutes or {}
    ForeverCraftRoutes.professions = ForeverCraftRoutes.professions or {}
    return ForeverCraftRoutes.professions
end

function tracker.get(professionID)
    return professionID and tracker.db()[professionID] or nil
end

function tracker.onChange(callback) listeners[#listeners + 1] = callback end

local function changed(professionID)
    for _, callback in ipairs(listeners) do callback(professionID) end
end

local SKIP = { conditional = true, rejected = true, alternatives = true }

local function copy(value, seen)
    local kind = type(value)
    if kind == "string" or kind == "number" or kind == "boolean" then return value end
    if kind ~= "table" or seen[value] then return nil end
    seen[value] = true
    local result = {}
    for key, entry in pairs(value) do
        if not SKIP[key] then result[key] = copy(entry, seen) end
    end
    seen[value] = nil
    return result
end

function tracker.start(result)
    if not (result and result.profession and result.steps and #result.steps > 0) then return end
    local route = { state = "active", startedAt = time(), result = copy(result, {}), made = {}, partMade = {} }
    tracker.db()[result.profession] = route
    changed(result.profession)
    return route
end

function tracker.pause(professionID, paused)
    local route = tracker.get(professionID)
    if not route then return end
    route.state = paused and "paused" or "active"
    changed(professionID)
    if not paused then tracker.update() end
end

function tracker.stop(professionID)
    if not tracker.get(professionID) then return end
    tracker.db()[professionID] = nil
    changed(professionID)
end

local function record(recipeID)
    return addon.recipeBook.get(recipeID)
end

local function teachingItem(step)
    local way = step.acquisition
    local data = record(step.recipeID)
    return way and way.itemID or data and data.teachingItemID
end

-- Crafts still to do in a craft section: what was planned and not yet made; if the target
-- is not reached after that, as many as the chance suggests.
local function openCrafts(step, made, skill)
    if skill >= step.toSkill then return 0 end
    local left = (step.crafts or 0) - made
    if left > 0 then return left end
    local chance = math.max(0.05, step.chanceEnd or step.chanceStart or 1)
    return math.max(1, math.ceil((step.toSkill - math.max(skill, step.fromSkill)) / chance - 1e-9))
end

-- A step the player passed over: it stays open, it is only not the one to do next.
local function skipKey(i, p) return p and (i .. "." .. p) or tostring(i) end

function tracker.skip(professionID, i, p, skipped)
    local route = tracker.get(professionID)
    if not route or not i then return end
    route.skipped = route.skipped or {}
    route.skipped[skipKey(i, p)] = skipped ~= false and true or nil
    changed(professionID)
    tracker.update()
end

function tracker.isSkipped(route, i, p)
    local skipped = route.skipped
    return skipped ~= nil and (skipped[skipKey(i)] or p ~= nil and skipped[skipKey(i, p)]) and true or false
end

-- -> { skill, cap, steps[i] = state, current = step index or nil, part = part index,
--      finished, recalculate, skipped = open steps passed over }; nil if the profession is
--      not known to the character.
function tracker.evaluate(route)
    local result = route.result
    local skill, cap = env.profession(result.profession)
    if not skill then return end
    local info = { skill = skill, cap = cap, steps = {} }
    for i, step in ipairs(result.steps) do
        local state = {}
        info.steps[i] = state
        if step.type == "rank" then
            state.done = (cap or 0) >= step.newCap
        elseif step.type == "recipe" then
            state.done = env.learned(step.recipeID, step.professionID) and true or false
            if not state.done then
                local itemID = teachingItem(step)
                state.haveItem = itemID and env.count(itemID) > 0 or false
                -- a recipe whose section lies behind is not needed any more
                local needed = false
                for _, other in ipairs(result.steps) do
                    if other.type == "craft" and other.recipeID == step.recipeID and skill < other.toSkill then
                        needed = true
                    end
                end
                state.done = not needed
            end
        elseif step.type == "craft" then
            local made = route.made[i] or 0
            state.remaining = openCrafts(step, made, skill)
            -- a recipe that can not give a skill point any more is not planned further, whatever the stored route says
            if state.remaining > 0 and env.gray(step.recipeID, skill) then
                state.gray, state.remaining = true, 0
            end
            state.done = state.remaining == 0 and not state.gray
            -- the number of crafts is exact only if every craft is a sure skill point
            state.estimated = (step.chanceStart or 1) < 1 or (step.chanceEnd or 1) < 1 or nil
            state.parts = {}
            local data = record(step.recipeID)
            for p, part in ipairs(step.intermediates or {}) do
                local entry = { remaining = 0 }
                state.parts[p] = entry
                if not state.done then
                    local per = data and data.reagents and data.reagents[part.itemID]
                    local done = route.partMade[i] and route.partMade[i][p] or 0
                    if per then
                        -- only what the open crafts of the section still need and the bags lack
                        local partData = record(part.recipeID)
                        local yield = partData and partData.outputMin or 1
                        local lacking = per * state.remaining - env.count(part.itemID)
                        entry.remaining = math.max(0, math.ceil(lacking / yield - 1e-9))
                    else
                        entry.remaining = math.max(0, part.crafts - done)
                    end
                end
                entry.done = entry.remaining == 0
            end
        end
    end
    info.skipped = 0
    for i, state in ipairs(info.steps) do
        if not state.done then
            state.skipped = tracker.isSkipped(route, i)
            for p, part in ipairs(state.parts or {}) do
                part.skipped = not part.done and tracker.isSkipped(route, i, p)
            end
            if state.skipped then
                info.skipped = info.skipped + 1
            elseif not info.current then
                info.current = i
                for p, part in ipairs(state.parts or {}) do
                    if not part.done and not part.skipped then info.part = p break end
                end
            end
        end
    end
    -- a step passed over is not finished
    info.finished = info.current == nil and info.skipped == 0
    local step = info.current and result.steps[info.current]
    if step and step.type == "craft" then
        local state = info.steps[info.current]
        -- grey by now, or the skill is capped with no rank step to come
        info.recalculate = state.gray or env.chance(step.recipeID, skill) == 0 or cap ~= nil and skill >= cap
        if state.gray then info.gray = { step = info.current, recipeID = step.recipeID } end
    end
    -- any open, applicable section whose recipe went grey (also behind the current one)
    for i, step2 in ipairs(result.steps) do
        local state = info.steps[i]
        if state and state.gray and not info.gray then
            info.gray, info.recalculate = { step = i, recipeID = step2.recipeID }, true
        end
    end
    if info.finished and result.reachableSkill and skill < result.reachableSkill then info.recalculate = true end
    return info
end

-- Replaced by a new calculation: the stored route is checked against the character's current skill and, if one of its
-- recipes can not give a skill point any more, calculated again from the current skill. What was crafted stays on
-- record (route.history); the materials and money of the character, the finance history and manual plan entries are
-- not touched.
local pending = {}

local function firstCraft(result)
    for _, step in ipairs(result and result.steps or {}) do
        if step.type == "craft" then return step.recipeID end
    end
end

function tracker.replan(professionID, why)
    local route = tracker.get(professionID)
    if not route or route.state ~= "active" then return false end
    local started = pending[professionID]
    if started and env.now() - started < 60 then return false end
    local info = tracker.evaluate(route)
    local gray = info and info.gray
    if not gray then return false end
    local key = gray.recipeID .. "@" .. info.skill
    if route.replanKey == key then return false end   -- this very case was handled once: no loop
    if not (addon.planner and addon.guide and addon.planner.start) then return false end
    pending[professionID] = env.now()
    local old, skill = gray.recipeID, info.skill
    local request = addon.guide.request(professionID, route.result.targetSkill)
    addon.planner.start(request, function(result)
        pending[professionID] = nil
        if tracker.get(professionID) ~= route then return end
        route.replanKey = key
        local usable = result and result.steps and #result.steps > 0 and firstCraft(result)
            and result.status ~= "none"
        if usable then
            route.history = route.history or {}
            local made = {}
            for i, count in pairs(route.made) do made[i] = count end
            route.history[#route.history + 1] = { at = time(), skill = skill, recipeID = old, why = why or "gray",
                made = made }
            if #route.history > 10 then table.remove(route.history, 1) end
            route.result = copy(result, {})
            route.made, route.partMade, route.skipped = {}, {}, nil
            route.notice = { code = "replanned", skill = skill, from = old, to = firstCraft(result), at = time() }
        else
            route.notice = { code = "noAlternative", skill = skill, from = old, at = time() }
        end
        tracker.update()
        if usable and addon.PlanRouteResult and ForeverCraftShopping then
            local planned = false
            for _, entry in pairs(ForeverCraftShopping) do
                if type(entry) == "table" and entry.routeProfession == professionID then planned = true end
            end
            if planned then addon.PlanRouteResult(route.result, nil, "both") end
        end
        changed(professionID)
        tracker.say(route.notice)
    end)
    return true
end

-- The sentence for a route notice (a recipe change or the lack of an alternative); nil once it is a day old.
function tracker.noticeText(notice)
    if not (notice and addon.guide and addon.guide.text) then return end
    if notice.at and env.now() - notice.at > 86400 then return end
    local format = addon.guide.text(notice.code == "replanned" and "trReplanned" or "trNoAlternative")
    local name = addon.guide.recipeName
    if notice.code == "replanned" then return format:format(name(notice.from), notice.skill, name(notice.to)) end
    return format:format(name(notice.from), notice.skill)
end

-- The player is told once, in the chat, with the recipe names.
function tracker.say(notice)
    local line = tracker.noticeText(notice)
    if line then print("ForeverCraft: " .. line) end
end

-- What the open route still needs: [recipeID] = { crafts, parts = { {from, to, crafts} } }.
function tracker.open(route, info)
    info = info or tracker.evaluate(route)
    local open = {}
    local function add(recipeID, crafts, step)
        if crafts <= 0 then return end
        local entry = open[recipeID]
        if not entry then entry = { crafts = 0, parts = {} }; open[recipeID] = entry end
        entry.crafts = entry.crafts + crafts
        local last = entry.parts[#entry.parts]
        if last and last.from == step.fromSkill and last.to == step.toSkill then last.crafts = last.crafts + crafts
        else entry.parts[#entry.parts + 1] = { from = step.fromSkill, to = step.toSkill, crafts = crafts } end
    end
    for i, step in ipairs(route.result.steps) do
        local state = info and info.steps[i]
        if step.type == "craft" and state and not state.done then
            for p, part in ipairs(step.intermediates or {}) do add(part.recipeID, state.parts[p].remaining, step) end
            add(step.recipeID, state.remaining, step)
        end
    end
    return open
end

local function shallow(source)
    local result = {}
    for key, value in pairs(source) do result[key] = value end
    return result
end

-- What is left of a started route in the shape of a planner result, for taking it into the
-- list. -> result, map (stored step or intermediate -> its remaining copy)
function tracker.remaining(route, info)
    info = info or tracker.evaluate(route)
    if not info then return route.result, {} end
    local result, map = shallow(route.result), {}
    result.steps = {}
    for i, step in ipairs(route.result.steps) do
        local state = info.steps[i]
        if not state.done and (step.type == "craft" or step.type == "recipe") then
            local rest = shallow(step)
            if step.type == "craft" then
                rest.crafts, rest.intermediates = state.remaining, {}
                for p, part in ipairs(step.intermediates or {}) do
                    if state.parts[p].remaining > 0 then
                        local open = shallow(part)
                        open.crafts = state.parts[p].remaining
                        rest.intermediates[#rest.intermediates + 1], map[part] = open, open
                    end
                end
            end
            result.steps[#result.steps + 1], map[step] = rest, rest
        end
    end
    return result, map
end

-- The next craft lacks a material in the bags.
local function lacksMaterial(recipeID)
    local data = record(recipeID)
    for itemID, quantity in pairs(data and data.reagents or {}) do
        if env.count(itemID) < quantity then return true end
    end
    return false
end

-- The guide's own rows of the stored route, marked with what the character has done.
function tracker.rows(route, info)
    local guide, text = addon.guide, addon.guide.text
    local result = route.result
    info = info or tracker.evaluate(route)
    local rows = guide.rows(result)
    if not info then return rows end
    local index, parts = {}, {}
    for i, step in ipairs(result.steps) do
        index[step] = i
        for p, part in ipairs(step.intermediates or {}) do parts[part] = p end
    end
    local marked = false
    for _, row in ipairs(rows) do
        row.next, row.done, row.active = nil, nil, true
        local i = row.step and index[row.step]
        local state = i and info.steps[i]
        row.index, row.partIndex, row.skipped = i, row.kind == "intermediate" and parts[row.part] or nil, nil
        if row.kind == "intermediate" and state then
            local entry = state.parts[parts[row.part]]
            row.done = state.done or entry.done
            if not row.done then
                row.title = text("gdMake"):format(entry.remaining, guide.itemName(row.itemID))
            end
        elseif row.kind == "craft" and state then
            row.done = state.done
            if state.gray then
                row.title = guide.recipeName(row.recipeID)
                row.gray, row.blocked = true, nil
            elseif not row.done then
                local format = text("trCraft")
                if state.estimated then format = format:gsub("%%d", "~%%d", 1) end
                row.title = format:format(state.remaining, guide.recipeName(row.recipeID))
                row.numbers = text("trRange"):format(info.skill, row.to)
                row.estimated, row.blocked = state.estimated, nil
            end
        elseif row.kind == "acquire" and state then
            row.done = state.done
            if state.done then
                row.title = text("trLearned"):format(guide.recipeName(row.recipeID))
                row.unconfirmed = nil
            elseif state.haveItem then
                row.detail = text("trHaveRecipe")
            end
        elseif row.kind == "learn" then
            row.done = info.cap and info.cap >= row.info.cap or false
        end
        if not row.done and state then
            local entry = row.partIndex and state.parts and state.parts[row.partIndex]
            row.skipped = state.skipped or entry and entry.skipped or nil
        end
        if row.skipped then
            row.warn = text("trSkipped")
        elseif not row.done and row.kind ~= "stop" then
            if not marked then
                marked, row.next = true, route.state == "active"
                if row.kind == "craft" or row.kind == "intermediate" then
                    if not env.learned(row.recipeID, row.professionID) then row.warn = text("trNotLearned")
                    elseif lacksMaterial(row.recipeID) then row.warn = text("trLacksMaterial") end
                elseif row.kind == "learn" and addon.guide.rankStatus(row.info) == false then
                    row.warn = select(2, addon.guide.rankStatus(row.info))
                end
            elseif row.from and row.from > info.skill then
                row.waiting = true
            end
        end
        if row.gray then
            row.next, row.waiting = nil, nil
            row.warn = text("trGray"):format(info.skill)
        end
    end
    return rows, info
end

-- Made and total crafts of one section (or intermediate) of a route.
function tracker.stepProgress(professionID, i, p)
    local route = tracker.get(professionID)
    local info = route and i and tracker.evaluate(route)
    local state = info and info.steps[i]
    if not state then return end
    local entry = p and state.parts and state.parts[p]
    local made, left
    local estimated = not p and state.estimated or nil
    if p then
        made = route.partMade[i] and route.partMade[i][p] or 0
        left = entry and not state.done and entry.remaining or 0
    else
        made, left = route.made[i] or 0, state.remaining or 0
    end
    return made, made + left, estimated
end

-- The open step of an active route that this recipe belongs to: { profession, index, part? }.
function tracker.match(recipeID)
    local ids = {}
    for professionID in pairs(tracker.db()) do ids[#ids + 1] = professionID end
    table.sort(ids)
    for _, professionID in ipairs(ids) do
        local route = tracker.get(professionID)
        local info = route and route.state == "active" and tracker.evaluate(route)
        for i, step in ipairs(info and route.result.steps or {}) do
            local state = info.steps[i]
            if step.type == "craft" and not state.done then
                for p, part in ipairs(step.intermediates or {}) do
                    local entry = state.parts[p]
                    if part.recipeID == recipeID and not entry.done and (entry.remaining or 0) > 0 then
                        return { profession = professionID, index = i, part = p }
                    end
                end
                if step.recipeID == recipeID and (state.remaining or 0) > 0 then
                    return { profession = professionID, index = i }
                end
            end
        end
    end
end

-- Crafts of a recipe still needed: for the open sections' skill, for the pieces that later
-- sections and other planned crafts use (less what the bags hold), and hand planned crafts.
-- nil if no active route contains the recipe.
function tracker.demand(recipeID)
    local data = record(recipeID)
    local output = data and data.outputItemID
    local found, skillCrafts, used = false, 0, 0
    local function uses(other, crafts)
        local needs = output and other ~= recipeID and record(other)
        used = used + (needs and needs.reagents and needs.reagents[output] or 0) * crafts
    end
    for _, route in pairs(tracker.db()) do
        local info = route.state == "active" and tracker.evaluate(route)
        for i, step in ipairs(info and route.result.steps or {}) do
            local state = info.steps[i]
            if step.type == "craft" then
                if step.recipeID == recipeID then found = true end
                if not state.done then
                    if step.recipeID == recipeID then skillCrafts = skillCrafts + state.remaining end
                    uses(step.recipeID, state.remaining)
                end
                for p, part in ipairs(step.intermediates or {}) do
                    if part.recipeID == recipeID then found = true end
                    if not state.done then uses(part.recipeID, state.parts[p].remaining) end
                end
            end
        end
    end
    if not found then return end
    local manual = 0
    for id, entry in pairs(ForeverCraftShopping or {}) do
        if type(entry) == "table" and entry.target then
            local open = math.max(0, entry.target - (entry.done or 0))
            local routed = entry.route and math.max(0, math.min(entry.route, entry.target) - (entry.done or 0)) or 0
            local own = math.max(0, open - routed)
            if id == recipeID then manual = own
            elseif output and entry.perCraft then used = used + (entry.perCraft[output] or 0) * own end
        end
    end
    local yield = data and data.outputMin or 1
    local pieces = output and math.ceil(math.max(0, used - env.count(output)) / yield - 1e-9) or 0
    return math.max(skillCrafts, pieces) + manual
end

-- Lists -------------------------------------------------------------------------------------

local function locked(recipeID)
    return addon.craft and addon.craft.IsLocked and addon.craft.IsLocked(recipeID)
end

-- Brings the route entries of the planning and shopping list up to the open route.
function tracker.sync(route, info)
    local plan = ForeverCraftShopping
    if not (plan and route and route.state == "active" and addon.SyncRoutePlan) then return 0 end
    info = info or tracker.evaluate(route)
    if not info then return 0 end
    local open, profession = tracker.open(route, info), route.result.profession
    local changes = addon.SyncRoutePlan(plan, profession, open, locked)
    -- the last planned craft is counted, but the target is not reached yet
    for recipeID, owner in pairs(recount) do
        if owner == profession and not locked(recipeID) then
            local wanted = open[recipeID]
            if wanted and plan[recipeID] == nil
                and addon.AddShoppingRecipe(plan, recipeID, wanted.crafts, { professionID = profession }) then
                local entry = plan[recipeID]
                entry.routeProfession, entry.route, entry.parts = profession, entry.target, wanted.parts
                changes = changes + 1
            end
            recount[recipeID] = nil
        end
    end
    for recipeID, entry in pairs(plan) do
        if type(entry) == "table" and entry.routeProfession == profession and entry.recipeItem
            and env.learned(recipeID, profession) then
            entry.recipeItem, changes = nil, changes + 1
        end
    end
    return changes
end

-- Follows the character: lists and views. Nothing is calculated anew here.
function tracker.update()
    local changes = 0
    for professionID, route in pairs(tracker.db()) do
        local info = tracker.evaluate(route)
        if info then
            changes = changes + tracker.sync(route, info)
            changed(professionID)
            if info.gray then tracker.replan(professionID, "gray") end
        end
    end
    if changes > 0 and addon.RefreshPlanViews then addon.RefreshPlanViews() end
    return changes
end

local queued
function tracker.queue(delay)
    if queued or not next(tracker.db()) then return end
    queued = true
    C_Timer.After(delay or 0.5, function() queued = false; tracker.update() end)
end

-- One confirmed craft (never a started, cancelled or failed one). One cast counts once,
-- however many pieces it makes. It belongs to the current step if that uses the recipe.
function tracker.onCraft(recipeID, counted)
    for professionID, route in pairs(tracker.db()) do
        local info = tracker.evaluate(route)
        if info then
            local found
            -- steps the player passed over come last
            for _, passed in ipairs({ false, true }) do
                for i = 1, #route.result.steps do
                    local step, state = route.result.steps[i], info.steps[i]
                    if step.type == "craft" and not state.done and not found then
                        for p, part in ipairs(step.intermediates or {}) do
                            local entry = state.parts[p]
                            if part.recipeID == recipeID and not entry.done and not found
                                and (state.skipped or entry.skipped or false) == passed then
                                route.partMade[i] = route.partMade[i] or {}
                                route.partMade[i][p] = (route.partMade[i][p] or 0) + 1
                                found = true
                            end
                        end
                        if step.recipeID == recipeID and not found and (state.skipped or false) == passed then
                            route.made[i] = (route.made[i] or 0) + 1
                            found = true
                        end
                    end
                end
            end
            if found then
                if counted and ForeverCraftShopping and not ForeverCraftShopping[recipeID] then
                    recount[recipeID] = professionID
                end
                -- bags and skill follow a moment later
                tracker.queue(1)
                return true
            end
        end
    end
    return false
end

if addon.craft and addon.craft.OnConfirmed then addon.craft.OnConfirmed(tracker.onCraft) end

if CreateFrame then
    local events = CreateFrame("Frame")
    addon.modules.listen("guides", events, { "PLAYER_LOGIN", "SKILL_LINES_CHANGED", "NEW_RECIPE_LEARNED",
        "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED", "TRADE_SKILL_SHOW" })
    events:SetScript("OnEvent", function(_, event)
        tracker.queue(event == "PLAYER_LOGIN" and 5 or 0.5)
    end)
end

-- The client's grey values arrive while a profession window is open: the routes are checked against them then.
if addon.recipeBook and addon.recipeBook.onChange then
    addon.recipeBook.onChange(function() tracker.queue(1) end)
end
