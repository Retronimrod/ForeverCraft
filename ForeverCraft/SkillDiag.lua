local _, addon = ...

-- /forevercraft skilldiag: report of the current skill route of one profession (0.1.228). Built only when asked for;
-- nothing is logged. English on purpose: it is meant to be pasted into a bug report. It shows the single skill verdict
-- (addon.GetSkillVerdict) that the recipe scale, the planner and the route tracker all use, and where each threshold
-- comes from.

local D = {}
addon.skillDiag = D

-- luacheck: globals SlashCmdList
local COLORS = { [0] = "orange", [1] = "yellow", [2] = "green", [3] = "gray" }   -- Enum.TradeskillRelativeDifficulty

local function value(v) return v == nil and "unknown" or tostring(v) end

local function recipeName(id)
    return addon.guide and addon.guide.recipeName and addon.guide.recipeName(id) or tostring(id)
end

local function selectedRecipe()
    local frame = _G.ProfessionsFrame
    local form = frame and frame.CraftingPage and frame.CraftingPage.SchematicForm
    local ok, info = pcall(function() return form and form.GetRecipeInfo and form:GetRecipeInfo() end)
    return ok and type(info) == "table" and info or nil
end

-- The recipe of the route's current craft section, if the profession has a started route.
local function routeCurrent(route, info)
    local step = info and info.current and route.result.steps[info.current]
    if step and step.type == "craft" then return step, info.current end
end

local function pickProfession(professionID)
    if professionID then return professionID end
    local tracker = addon.tracker
    local ids = {}
    for id in pairs(tracker and tracker.db() or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids[1]
end

-- The recipes the character already knows that give a skill point at this skill, best chance first. A diagnostic list,
-- not the planner's choice.
function D.alternatives(professionID, skill, excludeID, limit)
    local book, found = addon.recipeBook, {}
    if not (book and professionID and skill) then return found end
    local key = addon.inventory and addon.inventory.currentKey and addon.inventory.currentKey()
    for _, id in ipairs(book.byProfession(professionID)) do
        if id ~= excludeID and book.status(id, key, professionID) == "learned" then
            local verdict = addon.GetSkillVerdict({ recipeID = id }, skill)
            if verdict.state == "skillable" and verdict.chance and verdict.chance > 0 then
                found[#found + 1] = { id = id, chance = verdict.chance, gray = verdict.gray }
            end
        end
    end
    table.sort(found, function(a, b)
        if a.chance ~= b.chance then return a.chance > b.chance end
        if a.gray ~= b.gray then return a.gray < b.gray end
        return a.id < b.id
    end)
    for index = #found, (limit or 5) + 1, -1 do found[index] = nil end
    return found
end

function D.lines(professionID)
    local lines = { "ForeverCraft skill diagnosis" }
    local function add(text, ...) lines[#lines + 1] = select("#", ...) > 0 and text:format(...) or text end
    professionID = pickProfession(professionID)
    local live = professionID and addon.guide and addon.guide.profession(professionID)
    local route = professionID and addon.tracker and addon.tracker.get(professionID)
    local info = route and addon.tracker.evaluate(route)
    local skill = live and live.skill or info and info.skill
    add("Profession: %s (%s)", live and live.name or "unknown", value(professionID))
    add("Skill: %s / max %s", value(skill), value(live and live.cap or info and info.cap))
    local selected = selectedRecipe()
    local step, stepIndex = nil, nil
    if route then step, stepIndex = routeCurrent(route, info) end
    local recipeID = step and step.recipeID or selected and selected.recipeID
    add("Route: %s", route and ("%s, target %s, reachable %s"):format(route.state, value(route.result.targetSkill),
        value(route.result.reachableSkill)) or "none started")
    if not recipeID then
        add("Current recipe: none (no route step and no recipe selected)")
        return lines
    end
    local record = addon.recipeBook and addon.recipeBook.get(recipeID)
    add("Current recipe: %s (recipe ID %s, spell ID %s)%s", recipeName(recipeID), recipeID, recipeID,
        step and " [route step]" or " [selected in the window]")
    if selected and selected.recipeID == recipeID and selected.relativeDifficulty ~= nil then
        add("Client color now: %s", COLORS[selected.relativeDifficulty] or value(selected.relativeDifficulty))
    else
        add("Client color now: not available (recipe not selected in an open profession window)")
    end
    local verdict = addon.GetSkillVerdict({ recipeID = recipeID }, skill)
    local clientGray = verdict.clientGray
    local orange = record and record.orange
    add("Orange from: %s (source: %s)", value(orange), orange and "snapshot" or "none")
    add("Yellow from: %s (source: %s)", value(verdict.yellow), verdict.yellow and verdict.source or "none usable")
    add("Green from: %s (source: %s)", value(verdict.green), verdict.green and verdict.source or "none usable")
    add("Gray from: %s (source: %s)", value(verdict.gray), verdict.grayFrom or "none")
    add("Client gray (maxTrivialLevel): %s", value(clientGray))
    if verdict.degenerate then
        add("Note: the bundled tiers are one value for yellow, green and gray: no information, no chance estimate")
    end
    if verdict.conflict then
        add("Note: the bundled gray (%s) contradicts the client's (%s): the client wins", verdict.conflict,
            value(clientGray))
    end
    if step then
        add("Static guide range: %s to %s (%s crafts planned)", step.fromSkill, step.toSkill, value(step.crafts))
        local upper = step.toSkill
        if verdict.gray and verdict.gray < upper then upper = verdict.gray end
        add("Effective range: %s to %s%s", step.fromSkill, upper, upper < step.toSkill and " (cut at gray)" or "")
        local state = info.steps[stepIndex]
        local points = skill and route.result.targetSkill and math.max(0, route.result.targetSkill - skill)
        add("Skill points still needed to the target: %s", value(points))
        add("Crafts still planned: %s%s (made %s)", value(state and state.remaining),
            state and state.estimated and " (estimate, chance below 100%)" or "", value(route.made[stepIndex] or 0))
    else
        add("Static guide range: none for this recipe")
    end
    local result
    if verdict.state == "gray" then result = "INVALID: gray at this skill, no skill point possible"
    elseif verdict.state == "skillable" then
        result = verdict.chance
            and ("valid, skill-up chance about %d%% (linear estimate)"):format(math.floor(verdict.chance * 100 + 0.5))
            or "possible, but the chance is unknown (thresholds not confirmed)"
    else result = "unknown: no usable gray value" end
    add("Validation: %s", result)
    local notice = route and route.notice
    local last = route and route.history and route.history[#route.history]
    if notice then
        local to = notice.to and recipeName(notice.to) or "none"
        add("Last recipe change: %s at skill %s (%s -> %s)", notice.code, value(notice.skill),
            recipeName(notice.from), to)
    elseif last then
        add("Last recipe change: gray at skill %s", value(last.skill))
    else
        add("Last recipe change: none")
    end
    local list = D.alternatives(professionID, skill, recipeID, 5)
    if #list == 0 then add("Next suitable known recipes: none confirmed")
    else
        add("Next suitable known recipes (best chance first):")
        for _, entry in ipairs(list) do
            add("  %s (%s): about %d%%, gray at %s", recipeName(entry.id), entry.id,
                math.floor(entry.chance * 100 + 0.5), value(entry.gray))
        end
    end
    return lines
end

function D.text(professionID) return table.concat(D.lines(professionID), "\n") end

local window
function D.show(professionID)
    local text = D.text(professionID)
    if not addon.CreateReportWindow then print(text) return end
    if not window then
        window = addon.CreateReportWindow({ width = 560, height = 420 })
        window:SetMovable(true)
        window:RegisterForDrag("LeftButton")
        window:SetScript("OnDragStart", window.StartMoving)
        window:SetScript("OnDragStop", window.StopMovingOrSizing)
    end
    window.setReport("ForeverCraft skill route", "Select all (Ctrl+A) and copy (Ctrl+C).", text)
    window:Show()
    window.edit:SetFocus()
    window.edit:HighlightText()
end

-- /forevercraft skilldiag: the handler of Core is wrapped, Core itself stays as it is.
if SlashCmdList and SlashCmdList.FOREVERCRAFT then
    local original = SlashCmdList.FOREVERCRAFT
    SlashCmdList.FOREVERCRAFT = function(message, ...)
        if (message or ""):lower():match("^%s*(%S*)") == "skilldiag" then return D.show() end
        return original(message, ...)
    end
end
