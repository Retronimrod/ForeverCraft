local _, addon = ...
local outputs
local requested = {}

function addon.InvalidateRecipes()
    outputs = nil
    if addon.recipeBook then addon.recipeBook.invalidate() end
end

local function schematic(recipeID)
    return C_TradeSkillUI.GetRecipeSchematic(recipeID, false)
end

local function requiredItems(data)
    local items, hasChoice = {}, false
    for _, slot in ipairs(data.reagentSlotSchematics or {}) do
        if slot.reagentType == Enum.CraftingReagentType.Basic then
            local reagents = slot.reagents or {}
            local itemID = #reagents == 1 and reagents[1].itemID
            if itemID and itemID > 0 and slot.quantityRequired and slot.quantityRequired > 0 then
                items[itemID] = (items[itemID] or 0) + slot.quantityRequired
            elseif #reagents > 0 then
                hasChoice = true
            end
        end
    end
    return items, hasChoice
end

addon.GetRequiredReagents = requiredItems

-- One view of a recipe for the planning list, the shopping list and the material panel. The
-- open profession window comes first; otherwise the recipe book (client, saved, ForeverData,
-- bundled data), which is also what the level guide calculates with.
-- -> { items, hasChoice, output, count (nil = unknown), name } or nil.
function addon.RecipeMaterials(recipeID)
    if not recipeID then return end
    local ok, data = pcall(schematic, recipeID)
    data = ok and data or nil
    local items, hasChoice = {}, false
    if data then items, hasChoice = requiredItems(data) end
    local record = addon.recipeBook and addon.recipeBook.get(recipeID)
    if data and (next(items) or hasChoice) then
        local count = data.quantityMin and data.quantityMin > 0 and data.quantityMin or record and record.outputMin
        local output = data.outputItemID and data.outputItemID > 0 and data.outputItemID
            or record and record.outputItemID
        return { items = items, hasChoice = hasChoice, output = output or nil, count = count, name = data.name }
    end
    if record and record.reagents and next(record.reagents) then
        return { items = record.reagents, hasChoice = record.hasChoice or false, output = record.outputItemID,
            count = record.outputMin, name = record.name }
    end
end

local function buildOutputIndex()
    local index = {}
    local getIDs = C_TradeSkillUI.GetAllRecipeIDs or C_TradeSkillUI.GetFilteredRecipeIDs
    for _, recipeID in ipairs(getIDs and getIDs() or {}) do
        local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
        if info and info.learned and not info.isRecraft then
            local data = schematic(recipeID)
            if data and not data.isRecraft and data.outputItemID and data.outputItemID > 0 and data.quantityMin and data.quantityMin > 0 then
                local items, hasChoice = requiredItems(data)
                if next(items) and not hasChoice then
                    local itemID = data.outputItemID
                    if index[itemID] == nil then
                        index[itemID] = { recipeID = recipeID, items = items, count = data.quantityMin }
                    else
                        index[itemID] = false
                    end
                end
            end
        end
    end
    return index
end

function addon.RememberIntermediateRecipes()
    if not ForeverCraftIntermediateRecipes or outputs then return end
    outputs = buildOutputIndex()
    for itemID, recipe in pairs(outputs) do ForeverCraftIntermediateRecipes[itemID] = recipe end
end

-- The one recipe of the character that makes an item: from the open profession, from what was
-- remembered of it, else a learned recipe of the recipe book with a known output quantity.
-- nil if there is none or more than one.
function addon.IntermediateRecipe(itemID)
    if outputs == nil and C_TradeSkillUI then
        local ok, built = pcall(buildOutputIndex)
        if ok and next(built) then outputs = built end
    end
    local seen = outputs and outputs[itemID]
    if seen == nil then seen = ForeverCraftIntermediateRecipes and ForeverCraftIntermediateRecipes[itemID] end
    if seen ~= nil then return seen or nil end
    local book = addon.recipeBook
    if not (book and book.producing and book.status) then return end
    local key = addon.inventory and addon.inventory.currentKey()
    local found
    for _, id in ipairs(book.producing(itemID)) do
        local summary = book.summary(id)
        if summary and book.status(id, key, summary.professionID) == "learned" then
            local data = addon.RecipeMaterials(id)
            if data and not data.hasChoice and data.count and data.output == itemID and not data.items[itemID] then
                if found then return end
                found = { recipeID = id, items = data.items, count = data.count }
            end
        end
    end
    return found
end

function addon.GetLoadedItemName(id)
    local name = C_Item.GetItemNameByID(id)
    if name then return name end
    if not requested[id] then
        requested[id] = true
        C_Item.RequestLoadItemDataByID(id)
    end
    -- A stored name in the client's language until the client has loaded its own.
    local data = addon.foreverData
    return data and data.itemName and data.itemName(id) or nil
end

local function itemName(id)
    return addon.GetLoadedItemName(id) or ("#" .. id)
end

local function orderedIDs(items)
    local ids = {}
    for id in pairs(items) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids
end

local function recipeProfession(recipeID, fallback)
    local lookup = C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoByRecipeID
    local info = lookup and lookup(recipeID)
    if not info or not info.professionID or info.professionID == 0 then info = fallback end
    if not info then
        local record = addon.recipeBook and addon.recipeBook.get(recipeID)
        return record and record.professionID or 0
    end
    return info.parentProfessionID or info.professionID or 0,
        info.parentProfessionName or info.professionName
end

local professionNames = {}

function addon.GetPlanProfessionName(entry)
    local id = entry.professionID
    local lookup = C_TradeSkillUI.GetProfessionInfoBySkillLineID
    if id and id > 0 and lookup and not professionNames[id] then
        local info = lookup(id)
        if info then
            professionNames[id] = info.parentProfessionName or info.professionName
        end
    end
    return (id and professionNames[id]) or entry.professionName
end

-- Open (still to craft) quantity of a plan entry. Target entries count crafts:
-- target = total planned crafts of this order, done = confirmed successful crafts.
function addon.GetPlanOpen(recipeID, entry)
    if type(entry) ~= "table" then return 0 end
    if entry.target then return math.max(0, entry.target - (entry.done or 0)) end
    return addon.GetLegacyPlanQuantity(recipeID, entry) or 0
end

-- Adds `quantity` crafts to the recipe's order. An order that is still open keeps
-- its confirmed crafts (done) and grows by the added amount; a finished or legacy
-- entry starts a fresh order, so historic crafts are never subtracted from a new plan.
-- Returns true plus the added amount and the new open quantity.
function addon.AddShoppingRecipe(plan, recipeID, quantity, profession)
    local data = addon.RecipeMaterials(recipeID)
    if not data or not next(data.items) then return false end
    local items = {}
    for itemID, count in pairs(data.items) do items[itemID] = count end
    quantity = math.max(1, math.min(9999, math.floor(tonumber(quantity) or 1)))
    local id, name = recipeProfession(recipeID, profession)
    local previous = plan[recipeID]
    local done, added = 0, quantity
    if type(previous) == "table" and previous.target and (previous.done or 0) < previous.target then
        done = previous.done or 0
        quantity = quantity + (previous.target - done)
    end
    local lookup = C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo
    local dataName = data.name or lookup and lookup(recipeID)
    plan[recipeID] = {
        items = {}, perCraft = items, done = done,
        professionID = id, professionName = name,
        recipeName = type(dataName) == "table" and dataName.name or dataName,
        output = data.output, outputCount = data.count,
    }
    if previous then
        local entry = plan[recipeID]
        entry.route, entry.parts, entry.routeProfession = previous.route, previous.parts, previous.routeProfession
        entry.need, entry.recipeItem = previous.need, previous.recipeItem
    end
    addon.SetPlanTarget(plan[recipeID], done + quantity)
    return true, added, addon.GetPlanOpen(recipeID, plan[recipeID])
end

-- Open crafts of an entry that came from a route.
local function routeOpen(entry)
    if type(entry) ~= "table" or not entry.route or not entry.target then return 0 end
    return math.max(0, math.min(entry.route, entry.target) - (entry.done or 0))
end

-- The skill ranges that make up the open route crafts. Confirmed crafts count off the lowest.
local function openParts(entry, open)
    if open <= 0 then return {} end
    local parts, sum = {}, 0
    for _, part in ipairs(entry.parts or { { from = 0, to = 9999, crafts = open } }) do
        parts[#parts + 1] = { from = part.from, to = part.to, crafts = part.crafts }
        sum = sum + part.crafts
    end
    table.sort(parts, function(a, b) return a.from < b.from end)
    local done = math.max(0, sum - open)
    for _, part in ipairs(parts) do
        local used = math.min(done, part.crafts)
        part.crafts, done = part.crafts - used, done - used
    end
    for i = #parts, 1, -1 do
        if parts[i].crafts <= 0 then table.remove(parts, i) end
    end
    return parts
end

local function overlaps(a, list)
    for _, b in ipairs(list) do
        if a.from < b.to and b.from < a.to then return true end
    end
    return false
end

-- Takes craft steps of a calculated route into the plan, with their intermediates and the
-- quantities the guide calculated. selection: nil = whole route, one craft step, or a set
-- {[step or one of its intermediates] = true}.
-- mode: "plan" (default), "buy" (shopping list only, with a recipe item that
-- has to be bought) or "both". Each entry remembers the skill ranges it was filled from:
-- other ranges add up, an overlapping range is replaced, so importing again adds nothing;
-- manually planned crafts stay. Importing the whole route replaces everything of that
-- profession's route. skip(recipeID) -> true leaves an order untouched (running craft).
-- Nothing is ever bought here.
-- -> { sections, recipes, crafts, unlearned, failed }
function addon.PlanRoute(plan, result, selection, skip, mode)
    mode = mode or "plan"
    local whole = selection == nil
    local function chosen(step)
        if whole then return true end
        if selection.type then return step == selection end
        return selection[step] == true
    end
    local wanted, order, need = {}, {}, {}
    local book = addon.recipeBook
    local function add(recipeID, crafts, professionID, step)
        local item = wanted[recipeID]
        if not item then
            item = { parts = {}, professionID = professionID }
            wanted[recipeID], order[#order + 1] = item, recipeID
        end
        crafts = math.max(1, math.floor(crafts))
        local last = item.parts[#item.parts]
        local from, to = step.fromSkill or 0, step.toSkill or 9999
        if last and last.from == from and last.to == to then last.crafts = last.crafts + crafts
        else item.parts[#item.parts + 1] = { from = from, to = to, crafts = crafts } end
    end
    local sections = 0
    for _, step in ipairs(result and result.steps or {}) do
        if step.type == "recipe" and step.acquisition then
            local way = step.acquisition
            local itemID
            if way.kind == "market" or way.kind == "vendor" or way.kind == "item" then
                local record = book and book.get(step.recipeID)
                itemID = way.itemID or record and record.teachingItemID
            end
            need[step.recipeID] = { way = way.kind ~= "profession" and way.kind or nil,
                level = way.requiredLevel, unconfirmed = way.confirmed == false or nil, itemID = itemID }
        end
        if step.type == "craft" and chosen(step) then
            sections = sections + 1
            for _, part in ipairs(step.intermediates or {}) do
                add(part.recipeID, part.crafts, part.professionID, step)
            end
            add(step.recipeID, step.crafts, step.professionID, step)
        elseif step.type == "craft" and not selection.type then
            -- an intermediate selected without its section
            for _, part in ipairs(step.intermediates or {}) do
                if selection[part] == true then
                    sections = sections + 1
                    add(part.recipeID, part.crafts, part.professionID, step)
                end
            end
        end
    end
    local report = { sections = sections, recipes = 0, crafts = 0, unlearned = 0, failed = 0 }
    local key = addon.inventory and addon.inventory.currentKey()
    local profession = result and result.profession
    if whole then
        for recipeID, entry in pairs(plan) do
            if type(entry) == "table" and entry.routeProfession == profession and not wanted[recipeID]
                and routeOpen(entry) > 0 and not (skip and skip(recipeID)) then
                local rest = entry.target - routeOpen(entry)
                if rest > (entry.done or 0) then
                    entry.route, entry.parts, entry.routeProfession, entry.recipeItem = nil, nil, nil, nil
                    addon.SetPlanTarget(entry, rest)
                else
                    plan[recipeID] = nil
                end
            end
        end
    end
    for _, recipeID in ipairs(order) do
        local item = wanted[recipeID]
        local entry = plan[recipeID]
        local active = type(entry) == "table" and entry.target and (entry.done or 0) < entry.target
        local open = active and routeOpen(entry) or 0
        local parts = {}
        if active and not whole and entry.routeProfession == profession then
            for _, part in ipairs(openParts(entry, open)) do
                if not overlaps(part, item.parts) then parts[#parts + 1] = part end
            end
        end
        local added, total = 0, 0
        for _, part in ipairs(item.parts) do parts[#parts + 1], added = part, added + part.crafts end
        for _, part in ipairs(parts) do total = total + part.crafts end
        local ok = true
        if skip and skip(recipeID) then
            ok = false
        elseif active then
            local manual = math.max(0, entry.target - (entry.done or 0) - open)
            addon.SetPlanTarget(entry, (entry.done or 0) + manual + total)
            if mode ~= "buy" then entry.buyOnly = nil end
        else
            ok = addon.AddShoppingRecipe(plan, recipeID, total, { professionID = item.professionID })
            if ok then
                entry = plan[recipeID]
                entry.buyOnly, entry.recipeItem = mode == "buy" or nil, nil
            end
        end
        if ok then
            entry.parts, entry.routeProfession = parts, profession
            entry.route = (entry.done or 0) + total
            entry.need = need[recipeID] or entry.need
            report.recipes, report.crafts = report.recipes + 1, report.crafts + added
            if book and book.status(recipeID, key, item.professionID) ~= "learned" then
                report.unlearned = report.unlearned + 1
                if mode ~= "plan" and entry.need and entry.need.itemID then entry.recipeItem = entry.need.itemID end
            end
        else
            report.failed = report.failed + 1
        end
    end
    return report
end

-- Brings the route share of planned recipes up to what an active route still needs.
-- open[recipeID] = { crafts, parts }. Only entries taken over from that profession's route
-- are changed; manually planned crafts stay and nothing is added. -> number of changes
function addon.SyncRoutePlan(plan, profession, open, skip)
    local changes = 0
    for recipeID, entry in pairs(plan) do
        if type(entry) == "table" and entry.target and entry.routeProfession == profession
            and not (skip and skip(recipeID)) then
            local before = routeOpen(entry)
            local wanted = open[recipeID]
            local crafts = wanted and wanted.crafts or 0
            if crafts ~= before then
                changes = changes + 1
                local manual = math.max(0, entry.target - (entry.done or 0) - before)
                if manual + crafts <= 0 then
                    plan[recipeID] = nil
                else
                    if crafts > 0 then
                        entry.route, entry.parts = (entry.done or 0) + crafts, wanted.parts
                    else
                        entry.route, entry.parts, entry.routeProfession, entry.recipeItem = nil, nil, nil, nil
                    end
                    entry.target = (entry.done or 0) + manual + crafts
                    addon.SetPlanTarget(entry, entry.target)
                end
            end
        end
    end
    return changes
end

function addon.SetPlanTarget(entry, quantity)
    quantity = tonumber(quantity)
    if not entry.perCraft or not quantity then return end
    entry.target = math.max(entry.done, 1, math.min(9999, math.floor(quantity)))
    entry.items = {}
    for id, count in pairs(entry.perCraft) do
        local remaining = count * (entry.target - entry.done)
        if remaining > 0 then entry.items[id] = remaining end
    end
end

function addon.GetLegacyPlanQuantity(recipeID, entry)
    local data = addon.RecipeMaterials(recipeID)
    if not data then return end
    local perCraft = data.items
    local quantity
    for id, count in pairs(entry.items or {}) do
        local per = perCraft[id]
        if not per or count % per ~= 0 then return end
        local crafts = count / per
        if quantity and crafts ~= quantity then return end
        quantity = crafts
    end
    return quantity and quantity > 0 and quantity or nil
end

local function made(recipeID, entry)
    if type(entry) ~= "table" or not entry.target then return end
    local open = entry.target - (entry.done or 0)
    if open <= 0 then return end
    local output, count = entry.output, entry.outputCount
    if not (output and count) then
        local data = addon.RecipeMaterials(recipeID)
        output, count = data and data.output, data and data.count
    end
    -- A craft of an item recipe makes at least one: the level guide calculates with the same.
    if output then return output, open * (count or 1) end
end

-- {[itemID] = number} that open planned crafts will make. A pair of recipes that make each
-- other's material covers nothing: neither could be started from the plan alone.
function addon.PlannedProduction(plan)
    local makers, result = {}, {}
    for recipeID, entry in pairs(plan) do
        local output, count = made(recipeID, entry)
        if output then
            local before = makers[output] and makers[output].count or 0
            makers[output] = { items = entry.items or {}, count = before + count }
        end
    end
    for output, maker in pairs(makers) do
        local circular = false
        for material in pairs(maker.items) do
            circular = circular or material == output or makers[material] and makers[material].items[output] ~= nil
        end
        if not circular then result[output] = maker.count end
    end
    return result
end

-- Name of a way to get a recipe; every kind a route or a source can name has one.
function addon.SourceLabel(kind)
    local L = addon.GetText()
    local key = kind == "market" and "gdFrom_market" or ("colSource_" .. tostring(kind))
    return L[key] or addon.strings.enUS[key] or L.colSource_unknown or addon.strings.enUS.colSource_unknown
end

-- Why a planned recipe can not be crafted yet, as a note; nil if learned or unknown here.
function addon.PlanNote(recipeID, entry)
    local book = addon.recipeBook
    if not (book and entry.route) then return end
    local key = addon.inventory and addon.inventory.currentKey()
    if book.status(recipeID, key, entry.professionID) == "learned" then return end
    local L = addon.GetText()
    local function text(name) return L[name] or addon.strings.enUS[name] end
    local note = text("planNeedsLearning")
    local need = entry.need
    if need and need.way then note = note .. ": " .. addon.SourceLabel(need.way) end
    if need and need.level then note = note .. " · " .. text("gdNeedLevel"):format(need.level) end
    if need and need.unconfirmed then note = note .. " · " .. text("gdNeedUnconfirmed") end
    return note
end

function addon.GetPlanRows(plan)
    local rows, stock = {}, {}
    local coming = addon.PlannedProduction(plan)
    for id, entry in pairs(plan) do
        rows[#rows + 1] = { id = id, entry = entry }
    end
    table.sort(rows, function(a, b)
        local ap, bp = a.entry.professionID or 0, b.entry.professionID or 0
        if ap ~= bp then return ap < bp end
        return a.id < b.id
    end)
    local bankStock = {}
    for _, row in ipairs(rows) do
        local entry = row.entry
        local spellName = C_Spell and C_Spell.GetSpellName(row.id)
        row.name = spellName or entry.recipeName or ("#" .. row.id)
        row.finished = entry.target and entry.done >= entry.target
        row.missing = {}
        row.note = addon.PlanNote(row.id, entry)
        -- Estimate only: how many of the open crafts the fixed reagents in the bags
        -- (and, separately, bags + bank) allow. The professions window has the final
        -- word (tools, cooldowns, reagent choices) once the recipe is selected.
        row.open = entry.target and math.max(0, entry.target - entry.done) or nil
        if row.open and not entry.buyOnly and entry.perCraft and next(entry.perCraft) then
            local bags, withBank = row.open, row.open
            for _, id in ipairs(orderedIDs(entry.perCraft)) do
                local per = entry.perCraft[id]
                if per and per > 0 then
                    local owned = stock[id]
                    if owned == nil then owned = C_Item.GetItemCount(id, false) end
                    local banked = bankStock[id]
                    if banked == nil then banked = C_Item.GetItemCount(id, true) end
                    bags = math.min(bags, math.floor(owned / per))
                    withBank = math.min(withBank, math.floor(banked / per))
                end
            end
            row.craftable = math.max(0, bags)
            row.craftableWithBank = math.max(row.craftable, withBank)
            for id, per in pairs(entry.perCraft) do
                local banked = bankStock[id]
                if banked == nil then banked = C_Item.GetItemCount(id, true) end
                bankStock[id] = math.max(0, banked - per * row.open)
            end
        end
        for _, id in ipairs(orderedIDs(entry.items or {})) do
            local owned = stock[id]
            if owned == nil then owned = C_Item.GetItemCount(id, false) end
            local need = entry.items[id]
            stock[id] = math.max(0, owned - need)
            local short = math.max(0, need - owned)
            local own = math.min(short, coming[id] or 0)
            if own > 0 then coming[id], short = coming[id] - own, short - own end
            if short > 0 then
                row.missing[#row.missing + 1] = ("%d × %s"):format(short, itemName(id))
                    .. (addon.StockSuffix and addon.StockSuffix(id) or "")
            end
        end
    end
    return rows
end

-- Counts ONE confirmed successful craft (one cast, not the number of created items)
-- towards the recipe's plan. Only called by the crafting controller for a confirmed
-- UNIT_SPELLCAST_SUCCEEDED; never for clicks, cast starts, timers or failed casts.
function addon.CompletePlannedCraft(plan, recipeID)
    local entry = plan[recipeID]
    if type(entry) ~= "table" then return false end
    if entry.target then
        if entry.done >= entry.target then return false end
        entry.done = entry.done + 1
        if entry.done >= entry.target then
            -- Finished: drop the entry so a later AddShoppingRecipe() for the same
            -- recipe starts a fresh order (done = 0) instead of inheriting this one's
            -- done count from a stale, already-completed plan.
            plan[recipeID] = nil
        else
            addon.SetPlanTarget(entry, entry.target)
        end
        return true
    end

    local data = addon.RecipeMaterials(recipeID)
    if not data then return false end
    local perCraft = data.items
    local items = entry.items or entry
    local changed = false
    for itemID, count in pairs(perCraft) do
        if items[itemID] then
            local left = items[itemID] - count
            items[itemID] = left > 0 and left or nil
            changed = true
        end
    end
    if changed and not next(items) then plan[recipeID] = nil end
    return changed
end

function addon.CleanupFinishedPlans(plan)
    -- Migration for saves written before the CompletePlannedCraft fix above: a
    -- finished order (done >= target) could be left behind forever and would make
    -- the next AddShoppingRecipe() for that recipe inherit its done count. Remove
    -- only entries that are actually finished; open orders are left untouched.
    local removed = 0
    for recipeID, entry in pairs(plan) do
        if type(entry) == "table" and entry.target and entry.done and entry.done >= entry.target then
            plan[recipeID] = nil
            removed = removed + 1
        end
    end
    return removed
end

function addon.RemoveShoppingItem(plan, professionID, itemID)
    for recipeID, entry in pairs(plan) do
        if entry.professionID == professionID and entry.items then
            entry.items[itemID] = nil
            if entry.recipeItem == itemID then entry.recipeItem = nil end
            if entry.perCraft then
                entry.perCraft[itemID] = nil
                if entry.buyOnly and not next(entry.items) and not entry.recipeItem then plan[recipeID] = nil end
            elseif not next(entry.items) then plan[recipeID] = nil end
        end
    end
end

-- What can be counted on: the bags and confirmed purchases that are still on the way.
local function atHand(itemID)
    return C_Item.GetItemCount(itemID, false) + (addon.InTransit and addon.InTransit(itemID) or 0)
end

function addon.GetShoppingLines(plan)
    local groups, stock, lines, sections = {}, {}, {}, {}
    local totalNeeded, totalOwned = 0, 0
    local coming = addon.PlannedProduction(plan)
    for recipeID, entry in pairs(plan) do
        if not entry.items then
            local id, name = recipeProfession(recipeID)
            entry = { items = entry, professionID = id, professionName = name }
            plan[recipeID] = entry
        elseif entry.professionID == 0 then
            entry.professionID, entry.professionName = recipeProfession(recipeID)
        end
        local id = entry.professionID
        local group = groups[id]
        if not group then
            group = { name = addon.GetPlanProfessionName(entry), totals = {} }
            groups[id] = group
        end
        for itemID, count in pairs(entry.items) do
            group.totals[itemID] = (group.totals[itemID] or 0) + count
        end
        -- a recipe item taken over for buying, until the recipe is learned
        local scroll, book = entry.recipeItem, addon.recipeBook
        if scroll and not (book and addon.inventory
            and book.status(recipeID, addon.inventory.currentKey(), id) == "learned") then
            group.totals[scroll] = math.max(group.totals[scroll] or 0, 1)
        end
    end
    for _, id in ipairs(orderedIDs(groups)) do
        local group = groups[id]
        local rows, itemIDs, quantities = {}, {}, {}
        for _, itemID in ipairs(orderedIDs(group.totals)) do
            local owned = stock[itemID]
            if owned == nil then owned = atHand(itemID) end
            local needed = group.totals[itemID]
            -- what the bags do not cover and planned crafts will make is not to be bought
            local own = math.min(math.max(needed - owned, 0), coming[itemID] or 0)
            if own > 0 then coming[itemID], needed = coming[itemID] - own, needed - own end
            totalNeeded = totalNeeded + needed
            totalOwned = totalOwned + math.min(owned, needed)
            stock[itemID] = math.max(owned - needed, 0)
            if needed > owned then
                itemIDs[#itemIDs + 1] = itemID
                quantities[#quantities + 1] = needed - owned
                rows[#rows + 1] = ("%d × %s"):format(needed - owned, itemName(itemID))
                    .. (addon.StockSuffix and addon.StockSuffix(itemID) or "")
            end
        end
        if #rows > 0 then
            if #lines > 0 then lines[#lines + 1] = "" end
            lines[#lines + 1] = group.name or addon.GetText().unknownProfession
            sections[#sections + 1] = { id = id, name = lines[#lines], rows = rows, itemIDs = itemIDs, quantities = quantities }
            for _, row in ipairs(rows) do lines[#lines + 1] = row end
        end
    end
    for _, section in ipairs(sections) do
        section.alternatives = {}
        section.alternativeItems = {}
        section.intermediateCrafts = {}
        for index, id in ipairs(section.itemIDs) do
            local source = addon.IntermediateRecipe(id)
            if source and not source.items[id] then
                local crafts = math.ceil(section.quantities[index] / source.count)
                local parts, materials = {}, {}
                local craftable = crafts
                for _, materialID in ipairs(orderedIDs(source.items)) do
                    local owned = stock[materialID]
                    if owned == nil then owned = atHand(materialID) end
                    local perCraft = source.items[materialID]
                    craftable = math.min(craftable, math.floor(owned / perCraft))
                    local missing = math.max(0, perCraft * crafts - owned)
                    if missing > 0 then
                        local text = ("%d × %s"):format(missing, itemName(materialID))
                        parts[#parts + 1] = text
                        materials[#materials + 1] = { id = materialID, text = text, quantity = missing }
                    end
                end
                if craftable > 0 then
                    section.intermediateCrafts[index] = {
                        recipeID = source.recipeID, crafts = craftable, output = craftable * source.count,
                    }
                end
                section.alternativeItems[index] = materials
                local L = addon.GetText()
                section.alternatives[index] = #parts > 0 and table.concat(parts, "\n") or L.alternativeReady
            end
        end
    end
    return lines, sections, totalOwned, totalNeeded
end

-- One row per material of the whole plan, for the materials table. What is still missing is
-- exactly what GetShoppingLines lists (bags and purchases on the way counted, own planned
-- crafts deducted); the bank is shown beside it and never counted as at hand.
-- -> { {itemID, total, bags, bank, transit, produced, missing, professions, route} }
function addon.GetMaterialRows(plan)
    local totals, rows, scrolls = {}, {}, {}
    if not next(plan) then return rows end
    local _, sections = addon.GetShoppingLines(plan)
    local missing = {}
    for _, section in ipairs(sections) do
        for i, itemID in ipairs(section.itemIDs) do missing[itemID] = (missing[itemID] or 0) + section.quantities[i] end
    end
    local function row(itemID)
        local entry = totals[itemID]
        if not entry then
            entry = { itemID = itemID, total = 0, professions = {}, seen = {} }
            totals[itemID], rows[#rows + 1] = entry, entry
        end
        return entry
    end
    local function owner(entry, id, routed)
        if not entry.seen[id] then entry.seen[id], entry.professions[#entry.professions + 1] = true, id end
        entry.route = entry.route or routed or nil
    end
    for recipeID, planned in pairs(plan) do
        local id = planned.professionID or 0
        for itemID, count in pairs(planned.items or {}) do
            if count > 0 then
                local entry = row(itemID)
                entry.total = entry.total + count
                owner(entry, id, planned.routeProfession ~= nil)
            end
        end
        local scroll, book = planned.recipeItem, addon.recipeBook
        if scroll and not scrolls[scroll] and not (book and addon.inventory
            and book.status(recipeID, addon.inventory.currentKey(), id) == "learned") then
            scrolls[scroll] = true
            local entry = row(scroll)
            entry.total = math.max(entry.total, 1)
            owner(entry, id, planned.routeProfession ~= nil)
        end
    end
    for _, entry in ipairs(rows) do
        local itemID = entry.itemID
        entry.bags = C_Item.GetItemCount(itemID, false) or 0
        entry.bank = math.max(0, (C_Item.GetItemCount(itemID, true) or 0) - entry.bags)
        entry.transit = addon.InTransit and addon.InTransit(itemID) or 0
        local delivery = addon.deliveries and addon.deliveries.info(itemID)
        entry.mail, entry.stale = delivery and delivery.mail or 0, delivery and delivery.stale or 0
        entry.missing = missing[itemID] or 0
        entry.produced = math.max(0, entry.total - entry.bags - entry.transit - entry.missing)
        table.sort(entry.professions)
        entry.seen = nil
    end
    table.sort(rows, function(a, b)
        if (a.missing > 0) ~= (b.missing > 0) then return a.missing > 0 end
        return a.itemID < b.itemID
    end)
    return rows
end

function addon.GetMaterialLines(recipeID, quantity)
    local L = addon.GetText()
    if not recipeID then return { L.select } end
    local data = addon.RecipeMaterials(recipeID)
    if not data then return { L.loading } end

    local items, hasChoice = data.items, data.hasChoice
    local lines, intermediates, totals = {}, {}, {}
    for _, id in ipairs(orderedIDs(items)) do
        local needed = items[id] * quantity
        local owned = C_Item.GetItemCount(id, false)
        local missing = math.max(needed - owned, 0)
        if missing == 0 then
            lines[#lines + 1] = "|cff80c980" .. L.ready:format(itemName(id), owned, needed) .. "|r"
        else
            lines[#lines + 1] = "|cffff8080" .. L.missing:format(itemName(id), owned, needed, missing) .. "|r"
                .. (addon.StockSuffix and addon.StockSuffix(id) or "")
            local source = addon.IntermediateRecipe(id)
            if source and source.recipeID ~= recipeID and not source.items[id] then
                local crafts = math.ceil(missing / source.count)
                local amount = crafts * source.count
                intermediates[#intermediates + 1] = L.intermediate:format(amount, itemName(id))
                for inputID, count in pairs(source.items) do
                    totals[inputID] = (totals[inputID] or 0) + count * crafts
                end
            end
        end
    end
    if hasChoice then lines[#lines + 1] = L.unsupported end
    if #lines == 0 then lines[1] = L.none end
    local details = {}
    for _, line in ipairs(intermediates) do details[#details + 1] = line end
    for _, id in ipairs(orderedIDs(totals)) do
        details[#details + 1] = L.input:format(itemName(id), totals[id], C_Item.GetItemCount(id, false))
    end
    return lines, details
end


function addon.GetAuctioneerEstimate(itemID, quantity)
    local api = AucAdvanced and AucAdvanced.API
    if not api or not api.GetMarketValue then return end
    local ok, price = pcall(api.GetMarketValue, itemID)
    if ok and type(price) == "number" and price > 0 and price < math.huge then
        return math.floor(price * quantity + 0.5)
    end
end

-- Price of `quantity` pieces from the first source of the player's chain with a valid price (Prices.lua): own scan,
-- TSM, Auctionator, Auctioneer in the chosen order. Returns copper, source id and the lookup info (detail, age).
function addon.GetMarketEstimate(itemID, quantity)
    local info = addon.prices and addon.prices.lookup(itemID)
    if not info then return end
    return math.floor(info.unit * quantity + 0.5), info.source, info
end

function addon.GetRecipeMaterialEstimate(recipeID)
    local data = addon.RecipeMaterials(recipeID)
    if not data then return end
    local items, hasChoice = data.items, data.hasChoice
    if hasChoice or not next(items) then return end
    local total = 0
    for itemID, quantity in pairs(items) do
        local estimate = addon.GetMarketEstimate(itemID, quantity)
        if not estimate then return end
        total = total + estimate
    end
    return total
end
