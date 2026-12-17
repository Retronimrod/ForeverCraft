local _, addon = ...

-- Presentation model of the level route window: settings, requests and rows built from
-- addon.planner results. No calculation of its own.

local guide = {}
addon.guide = guide

guide.MAX_TARGET = 300
guide.STRATEGIES = { "cost", "crafts", "own" }
guide.OPTIONS = {
    { "allowUnconfirmed", "gdOptUnconfirmed" }, { "allowSuspectedCooldowns", "gdOptCooldown" },
}

function guide.text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end
local text = guide.text

local function language()
    local choice = ForeverCraftDB and ForeverCraftDB.language
    if not choice or choice == "auto" then choice = GetLocale() end
    return choice == "deDE" and 2 or 1
end

-- Saved choices (never an active route).
function guide.settings()
    ForeverCraftDB = ForeverCraftDB or {}
    local saved = ForeverCraftDB.guide
    if type(saved) ~= "table" then saved = {}; ForeverCraftDB.guide = saved end
    saved.strategy = addon.planner.STRATEGIES[saved.strategy] and saved.strategy or "cost"
    saved.target = type(saved.target) == "number" and saved.target or guide.MAX_TARGET
    saved.options = saved.options or {}
    saved.excluded = saved.excluded or {}
    return saved
end

function guide.option(key)
    return guide.settings().options[key] == true
end

function guide.toggleOption(key)
    local options = guide.settings().options
    options[key] = not options[key] or nil
end

function guide.setExcluded(recipeID, excluded)
    guide.settings().excluded[recipeID] = excluded or nil
end

function guide.excludedList()
    local list = {}
    for id in pairs(guide.settings().excluded) do list[#list + 1] = id end
    table.sort(list)
    return list
end

-- Professions of the logged-in character that have recipes.
function guide.professions()
    local list = {}
    if not GetProfessions then return list end
    for _, slot in pairs({ GetProfessions() }) do
        local name, icon, skill, cap, _, _, id = GetProfessionInfo(slot)
        if name and id and #addon.recipeBook.byProfession(id) > 0 then
            list[#list + 1] = { id = id, name = name, icon = icon, skill = skill, cap = cap }
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

function guide.profession(id)
    for _, entry in ipairs(guide.professions()) do
        if entry.id == id then return entry end
    end
end

local function copy(source)
    local result = {}
    for key, value in pairs(source) do result[key] = value end
    return result
end

-- The target level of a profession: a value just chosen, else the one of its started route, else the saved one.
-- It never lies below the current skill; then the learned maximum (or the highest target) takes its place.
function guide.target(professionID, chosen)
    local route = addon.tracker and professionID and addon.tracker.get(professionID)
    local value = chosen or route and route.result and route.result.targetSkill or guide.settings().target
    local live = professionID and guide.profession(professionID)
    if live and live.skill and value < live.skill then
        value = live.cap and live.cap > live.skill and live.cap or guide.MAX_TARGET
    end
    return math.max(1, math.min(guide.MAX_TARGET, value))
end

function guide.request(professionID, target)
    local saved, live = guide.settings(), guide.profession(professionID)
    target = guide.target(professionID, target)
    local options = copy(saved.options)
    local request = addon.planner.request(professionID, target, {
        strategy = saved.strategy, options = options, excluded = copy(saved.excluded),
    })
    if live then request.skill, request.cap = live.skill, live.cap end
    request.character.level = UnitLevel and UnitLevel("player") or request.character.level
    request.character.faction = UnitFactionGroup and UnitFactionGroup("player") or request.character.faction
    return request
end

function guide.money(copper)
    if not copper then return "–" end
    local amount = math.floor(math.abs(copper) + 0.5)
    local value = GetMoneyString and GetMoneyString(amount) or tostring(amount)
    if copper <= -0.5 then return "-" .. value end
    return value
end

function guide.percent(from, to)
    local a, b = math.floor(from * 100 + 0.5), math.floor((to or from) * 100 + 0.5)
    if a == b then return a .. " %" end
    return a .. "–" .. b .. " %"
end

function guide.itemName(itemID)
    return addon.GetLoadedItemName(itemID) or ("#" .. itemID)
end

function guide.recipeName(recipeID)
    return addon.collection.name(recipeID, addon.recipeBook.summary(recipeID))
end

local function count(map)
    local total = 0
    for _ in pairs(map or {}) do total = total + 1 end
    return total
end

function guide.missingCount(step)
    local missing = 0
    for _, line in pairs(step.materials) do
        if line.buy > 0 then missing = missing + 1 end
    end
    return missing
end

local function acquisitionText(acquisition)
    local observed = acquisition.observed
    if acquisition.kind == "trainer" then
        local value = text("gdFrom_trainer")
        if observed then value = value .. ": " .. addon.foreverData.place(observed)
        elseif acquisition.npcName then value = value .. ": " .. acquisition.npcName end
        if acquisition.costUnknown then value = value .. " · " .. text("gdLearnUnknown") end
        if acquisition.estimate then
            value = value .. " · " .. text("gdCondEstimate"):format(guide.money(acquisition.estimate))
        end
        return value
    end
    if acquisition.confirmed == false then return text("gdFrom_unconfirmed") end
    if acquisition.kind == "vendor" then
        return text("gdFrom_vendor"):format(acquisition.npcName or ("NPC " .. tostring(acquisition.npcID)))
    end
    if acquisition.kind == "market" then return text("gdFrom_market") end
    if acquisition.kind == "profession" then return text("gdFrom_profession") end
    return text("gdFrom_unconfirmed")
end

local ACQUIRE = { market = "ah", item = "ah", vendor = "vendor", trainer = "trainer", quest = "quest",
    drop = "drop", container = "container", profession = "auto" }

-- The way to get a recipe in one line: source, name and area, price.
local function sourceLine(acquisition)
    local kind = ACQUIRE[acquisition.kind] or "unknown"
    local observed = acquisition.observed
    local parts = { text("gdAcq_" .. kind) }
    if kind == "vendor" or kind == "trainer" then
        if observed then parts[#parts + 1] = addon.foreverData.place(observed)
        elseif acquisition.npcName then parts[#parts + 1] = acquisition.npcName end
    end
    local cost = not acquisition.costUnknown and acquisition.cost and acquisition.cost > 0 and acquisition.cost
    if kind == "trainer" then
        if cost then parts[#parts + 1] = text("gdAcqFee"):format(guide.money(cost))
        elseif acquisition.estimate then
            parts[#parts + 1] = text("gdAcqFee"):format("≈ " .. guide.money(acquisition.estimate))
        elseif observed then parts[#parts + 1] = addon.foreverData.priceText(observed.price)
        else parts[#parts + 1] = text("gdLearnUnknown") end
    elseif kind == "ah" then
        if cost then parts[#parts + 1] = text("gdAcqBuy"):format(guide.money(cost)) end
    elseif kind == "vendor" then
        if cost then parts[#parts + 1] = guide.money(cost)
        elseif observed then parts[#parts + 1] = addon.foreverData.priceText(observed.price) end
    end
    if acquisition.requiredLevel then parts[#parts + 1] = text("gdNeedLevel"):format(acquisition.requiredLevel) end
    if acquisition.factionUnknownQuest then parts[#parts + 1] = text("fdFactionUnknown") end
    if acquisition.confirmed == false then parts[#parts + 1] = text("gdNeedUnconfirmed") end
    return table.concat(parts, "  ·  "), kind
end

-- Tooltip lines of an observed source: price with context, requirements, freshness, faction.
local function observedLines(observed, factionUnknown)
    if not observed then return end
    local data = addon.foreverData
    local lines = { data.place(observed), data.priceText(observed.price) }
    if observed.requiredSkill then lines[#lines + 1] = text("colRequiredSkill"):format(observed.requiredSkill) end
    if observed.requiredLevel then lines[#lines + 1] = text("fdLevel"):format(observed.requiredLevel) end
    lines[#lines + 1] = data.statusText(observed.status)
    if factionUnknown or not observed.faction then lines[#lines + 1] = text("fdFactionUnknown") end
    return lines
end

-- Quest and loot sources of a recipe as tooltip lines; nil if ForeverData knows none.
function guide.originLines(recipeID)
    local data = addon.foreverData
    if not (data and data.originLines) then return end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local lines = {}
    for _, source in ipairs(addon.recipeBook.sources(recipeID) or {}) do
        if source.quests or source.drops then
            lines[#lines + 1] = addon.SourceLabel(source.kind) .. " (ForeverData)"
            for _, line in ipairs(data.originLines(source, faction)) do lines[#lines + 1] = line[1] end
        end
    end
    return #lines > 0 and lines or nil
end

local FLAGS = { "acquisitionUnconfirmed", "statusUnknown", "requirementUnconfirmed", "outputAssumed",
    "revenueUnknown", "suspectedCooldown", "lowChance", "trainerPriceEstimated" }

-- The planner's warnings that concern the recipe of one step, as short words.
function guide.stepFlags(step, result)
    local found, flags = {}, {}
    for _, warning in ipairs(result and result.warnings or {}) do
        if warning.recipes and warning.recipes[step.recipeID] then found[warning.code] = true end
    end
    for _, code in ipairs(FLAGS) do
        if found[code] then flags[#flags + 1] = text("gdFlag_" .. code) end
    end
    return flags
end

-- Everything about learning one profession rank. entry = { cap, rank, cost, estimate, observed }
-- as the planner states it; trainers come from ForeverData and the rank data, for the player's
-- faction only. met: true / false, nil = unknown. Nothing is filled in that no source states.
function guide.rankInfo(professionID, entry)
    local rank = entry.rank or {}
    local live = guide.profession(professionID)
    local level = UnitLevel and UnitLevel("player")
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local data = addon.foreverData
    local offers, spellID
    if data and data.rankTrainers then offers, spellID = data.rankTrainers(professionID, entry.cap) end
    local needSkill, needLevel = rank.requiresSkill, rank.requiresLevel
    if spellID and data.requirement and not (needSkill and needLevel) then
        local seenSkill, seenLevel = data.requirement(spellID)
        needSkill, needLevel = needSkill or seenSkill, needLevel or seenLevel
    end
    local name = text("gdRank_" .. tostring(entry.cap))
    if name == "gdRank_" .. tostring(entry.cap) then name = tostring(entry.cap) end
    local info = { cap = entry.cap, professionID = professionID, name = name,
        professionName = live and live.name or (addon.nav and addon.nav.professionName(professionID)) or "",
        requirements = {}, facts = {},
        trainers = {}, missing = {} }
    for _, listed in ipairs(addon.recipeBook.professionRanks(professionID, faction) or {}) do
        if listed.cap == entry.cap then info.minimum = listed.minimum end
    end
    local function requirement(required, own, key, unknownKey, missingKey, shortKey)
        if not required then
            -- the first rank has no requirement; for later ones none is known
            if entry.cap > 75 then info.requirements[#info.requirements + 1] = { text = text(unknownKey) } end
            return
        end
        local met
        if own then met = own >= required end
        local short = text(shortKey):format(required)
        if met ~= true then
            short = short .. " " .. text("gdReqOwn"):format(own and tostring(own) or text("fdUnknown"))
        end
        info.requirements[#info.requirements + 1] = { met = met, short = short,
            text = text(key):format(required, own and tostring(own) or text("fdUnknown")) }
        if met == false then info.missing[#info.missing + 1] = text(missingKey):format(required) end
    end
    requirement(needSkill, live and live.skill, "gdRankNeedSkill", "gdRankSkillUnknown", "gdMissingSkill",
        "gdReqSkill")
    requirement(needLevel, level, "gdRankNeedLevel", "gdRankLevelUnknown", "gdMissingLevel", "gdReqLevel")
    local facts = info.facts
    facts[1] = text("gdRankNewCap"):format(entry.cap)
    if entry.cost then facts[2] = text("gdRankCost"):format(guide.money(entry.cost))
    elseif entry.estimate then facts[2] = text("gdRankCostEstimate"):format(guide.money(entry.estimate))
    elseif entry.observed and entry.observed.price and data then
        facts[2] = text("gdRankCostSeen"):format(data.priceText(entry.observed.price))
    else facts[2] = text("gdRankCostUnknown") end
    if rank.item then facts[#facts + 1] = text("gdRankItem"):format(rank.item[language()]) end
    if rank.quest then facts[#facts + 1] = text("gdRankQuest"):format(rank.quest[language()]) end

    local known = {}
    local function trainer(who, line)
        if who and not known[who] then
            known[who] = true
            info.trainers[#info.trainers + 1] = line
        end
    end
    local unsure = {}
    for _, offer in ipairs(offers or {}) do
        local access = data.access(offer.faction, faction)
        local place = data.place(offer)
        if not data.zone or not data.zone(offer.position) then place = place .. " – " .. text("gdRankNoPlace") end
        if access == "own" then trainer(offer.npcName or offer.npcID, place)
        elseif access == "unknown" then
            unsure[#unsure + 1] = { offer.npcName or offer.npcID, place .. " (" .. text("fdFactionUnknown") .. ")" }
        end
    end
    for _, listed in ipairs(rank.trainers or {}) do
        local place = listed[language() + 1]
        trainer(listed[1], listed[1] .. " – " .. (place or text("gdRankNoPlace"))
            .. (listed[4] and (" (" .. listed[4] .. ")") or ""))
    end
    if #info.trainers == 0 then
        for _, entry_ in ipairs(unsure) do trainer(entry_[1], entry_[2]) end
    end
    return info
end

-- The lines of a learning step: requirements with their mark, facts, then up to `limit` trainers.
local MARKS = { [true] = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t ",
    [false] = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:14|t ",
    unknown = "|TInterface\\RaidFrame\\ReadyCheck-Waiting:14|t " }

-- The requirements as marked, coloured texts: met green, missing red, unknown orange.
function guide.rankRequirements(info, short)
    local lines = {}
    for _, need in ipairs(info.requirements) do
        local color = need.met and "|cff80d080" or need.met == false and "|cffff6060" or "|cffff9933"
        local mark = need.met == nil and MARKS.unknown or MARKS[need.met]
        lines[#lines + 1] = mark .. color .. (short and need.short or need.text) .. "|r"
    end
    return lines
end

function guide.rankLines(info, limit)
    local lines = guide.rankRequirements(info)
    for _, fact in ipairs(info.facts) do lines[#lines + 1] = fact end
    lines[#lines + 1] = "|cffffd100" .. text("gdRankTrainers") .. "|r"
    if #info.trainers == 0 then lines[#lines + 1] = text("gdRankNoTrainer") end
    for i, line in ipairs(info.trainers) do
        if limit and i > limit then
            lines[#lines + 1] = text("gdRankMore"):format(#info.trainers - limit)
            break
        end
        lines[#lines + 1] = line
    end
    return lines
end

function guide.rankStatus(info)
    if #info.missing > 0 then return false, text("gdRankMissing"):format(table.concat(info.missing, ", ")) end
    for _, need in ipairs(info.requirements) do
        if need.met == nil then return nil, text("gdRankUnsure") end
    end
    return true, text("gdRankReady")
end

-- Rows of the route in the order they are carried out: what a craft section needs (recipe,
-- intermediates) is a step of its own before it. skillNow marks what is already behind.
function guide.rows(result, skillNow)
    local rows, unconfirmed, waiting = {}, {}, {}
    if not result then return rows end
    local function add(row)
        rows[#rows + 1] = row
        return row
    end
    local function attach(recipeID, row)
        waiting[recipeID] = waiting[recipeID] or {}
        table.insert(waiting[recipeID], row)
    end
    for _, step in ipairs(result.steps) do
        if step.type == "rank" then
            add({ kind = "learn", step = step, from = step.atSkill, done = skillNow and skillNow > step.atSkill,
                info = guide.rankInfo(result.profession, { cap = step.newCap, cost = step.cost,
                    estimate = step.estimate,
                    observed = step.observed, rank = { requiresSkill = step.requiresSkill,
                        requiresLevel = step.requiresLevel, item = step.item, quest = step.quest,
                        trainers = step.trainers } }) })
        elseif step.type == "recipe" then
            local confirmed = step.acquisition.confirmed ~= false
            if not confirmed then unconfirmed[step.recipeID] = true end
            local observed = step.acquisition.observed
            local lines = observedLines(observed, step.acquisition.factionUnknown)
            local done = skillNow and skillNow > step.atSkill
            local detail, kind = sourceLine(step.acquisition)
            if not confirmed and not observed and (kind == "quest" or kind == "drop" or kind == "container") then
                lines = guide.originLines(step.recipeID) or lines
            end
            attach(step.recipeID, { kind = "acquire", step = step, recipeID = step.recipeID, from = step.atSkill,
                professionID = step.professionID, unconfirmed = not confirmed, done = done,
                title = text((kind == "trainer" or kind == "auto") and "gdAcqLearn" or "gdGetRecipe")
                    :format(guide.recipeName(step.recipeID)),
                detail = detail, tooltip = lines })
        elseif step.type == "craft" then
            local done = skillNow and skillNow >= step.toSkill
            local children = waiting[step.recipeID] or {}
            waiting[step.recipeID] = nil
            for _, part in ipairs(step.intermediates) do
                children[#children + 1] = { kind = "intermediate", step = step, part = part,
                    recipeID = part.recipeID, professionID = part.professionID, itemID = part.itemID,
                    from = step.fromSkill, done = done,
                    title = text("gdMake"):format(part.crafts, guide.itemName(part.itemID)),
                    detail = text("gdPartLabel") }
            end
            local missing = guide.missingCount(step)
            local detail = text("gdCrafts"):format(step.crafts) .. "  ·  "
                .. text("gdChance"):format(guide.percent(step.chanceStart, step.chanceEnd))
                .. "  ·  " .. guide.money(step.materialValue) .. "  ·  "
                .. (missing > 0 and text("gdBuy"):format(missing) or text("gdReady"))
            for _, child in ipairs(children) do add(child) end
            local flags = guide.stepFlags(step, result)
            add({ kind = "craft", step = step, recipeID = step.recipeID, professionID = step.professionID,
                itemID = step.outputItemID, from = step.fromSkill, to = step.toSkill, done = done,
                unconfirmed = unconfirmed[step.recipeID] or #flags > 0, blocked = unconfirmed[step.recipeID],
                title = guide.recipeName(step.recipeID), detail = detail, missing = missing,
                numbers = text("gdCrafts"):format(step.crafts) .. "  ·  "
                    .. text("gdSkillupChance"):format(guide.percent(step.chanceStart, step.chanceEnd)),
                value = guide.money(step.materialValue), flags = flags })
        end
    end
    for _, list in pairs(waiting) do
        for _, row in ipairs(list) do add(row) end
    end
    for _, row in ipairs(rows) do
        if not row.done then
            row.next = true
            break
        end
    end
    -- Why the route ends, for the player. Counts of rejected recipes stay in the guide notes.
    local stop = result.stopReason
    if stop and result.status ~= "complete" then
        if stop.rank then
            add({ kind = "learn", from = stop.skill, blocked = true,
                info = guide.rankInfo(result.profession, stop.rank) })
        else
            local reason = text("gdStop_" .. stop.code)
            if stop.code == "levelTooLow" then reason = reason:format(stop.requiredLevel or 0) end
            add({ kind = "stop", from = stop.skill, title = text("gdStopTitle"):format(stop.skill or 0),
                detail = reason, hint = text("gdStopMore") })
        end
    end
    return rows
end

-- Headline and explanation of the planner's conditional alternative.
function guide.conditionalLines(conditional)
    local names = {}
    for i, id in ipairs(conditional.recipes) do
        if i > 3 then names[#names + 1] = "…" break end
        names[#names + 1] = guide.recipeName(id)
    end
    local parts = {}
    if conditional.further then
        parts[1] = text("gdCondFurther"):format(conditional.result.reachableSkill)
    elseif conditional.sameCrafts then
        parts[1] = text("gdCondSameCrafts"):format(guide.money(conditional.breakEven))
    elseif conditional.craftSaving and conditional.craftSaving > 0 and conditional.result.strategy == "crafts" then
        parts[1] = text("gdCondCrafts"):format(conditional.craftSaving)
    elseif conditional.breakEven then
        local key = conditional.result.strategy == "own" and "gdCondGold" or "gdCondWorth"
        parts[1] = text(key):format(guide.money(conditional.breakEven))
    else
        parts[1] = text("gdCondCrafts"):format(conditional.craftSaving)
    end
    if not conditional.further and conditional.goldSaving and conditional.netSaving then
        if conditional.goldSaving > 0 and conditional.netSaving < 0 then
            parts[#parts + 1] = text("gdLessGold")
        end
    end
    if conditional.estimate then
        parts[#parts + 1] = text("gdCondEstimate"):format(guide.money(conditional.estimate))
    end
    return text("gdCondTitle"):format(table.concat(names, ", ")), table.concat(parts, "  ·  ")
end

-- Where and why a route ends early.
function guide.stopLines(result)
    local stop = result and result.stopReason
    if not stop then return {} end
    local reason = text("gdStop_" .. stop.code)
    if stop.code == "levelTooLow" then reason = reason:format(stop.requiredLevel or 0) end
    local lines = {}
    if result.status == "partial" then lines[1] = text("gdEndsAt"):format(result.reachableSkill) end
    lines[#lines + 1] = reason
    local codes = {}
    for code in pairs(stop.rejected or {}) do codes[#codes + 1] = code end
    table.sort(codes)
    for _, code in ipairs(codes) do
        lines[#lines + 1] = text("gdReason_" .. code):format(stop.rejected[code])
    end
    return lines
end

-- Planner warning codes as readable notes, plus the known limits that affect this result.
function guide.notes(result)
    local notes = {}
    if not result then return notes end
    if guide.outdated(result) then notes[#notes + 1] = text("ecOutdated") end
    for _, warning in ipairs(result.warnings or {}) do
        local key = "gdWarn_" .. warning.code
        local value = text(key)
        if value:find("%%d") then value = value:format(warning.count) end
        -- a stored route may carry a warning this version no longer has
        if value ~= key then notes[#notes + 1] = value end
    end
    local auction = false                           -- the note is about auction prices only
    for source in pairs(result.priceSources or {}) do
        auction = auction or source ~= "vendor" and source ~= "ForeverData"
    end
    if auction then notes[#notes + 1] = text("gdWarn_noQuantityPrices") end
    if result.status ~= "complete" then
        for _, line in ipairs(guide.stopLines(result)) do notes[#notes + 1] = line end
    end
    if result.costs and not result.costs.complete then notes[#notes + 1] = text("gdIncomplete") end
    if result.conditional then
        local heading, explanation = guide.conditionalLines(result.conditional)
        notes[#notes + 1] = heading .. " " .. explanation .. " " .. text("gdCondWarn")
    end
    local seen, unique = {}, {}
    for _, note in ipairs(notes) do
        if not seen[note] then seen[note], unique[#unique + 1] = true, note end
    end
    return unique
end

local sortValues = {
    item = function(row) return row.name end,
    need = function(row) return row.need end,
    bags = function(row) return row.bags end,
    bank = function(row) return row.bank end,
    others = function(row) return row.others end,
    route = function(row) return row.route end,
    buy = function(row) return row.buy end,
    cost = function(row) return row.gold end,
}

-- Material table from the planner's route-wide lines.
function guide.materialRows(result, sortKey, descending)
    local rows = {}
    for itemID, line in pairs(result and result.materials or {}) do
        rows[#rows + 1] = { itemID = itemID, name = guide.itemName(itemID), need = line.need,
            bags = line.bagStock or 0, bank = line.bankStock or 0, others = line.others or 0,
            route = line.fromRoute + line.crafted, buy = line.buy, gold = line.gold,
            unpriced = line.unpriced }
    end
    local value = sortValues[sortKey] or sortValues.buy
    table.sort(rows, function(a, b)
        local x, y = value(a), value(b)
        if x == y then return a.itemID < b.itemID end
        if descending then return x > y end
        return x < y
    end)
    return rows
end

-- Observed vendors of a material the player has to buy: place, price, stack, stock, freshness.
-- Vendors usable by the faction come first; nil if ForeverData knows none.
function guide.vendorLines(itemID)
    local data = addon.foreverData
    local offers = data and data.vendors(itemID)
    if not offers then return end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local lines = { "ForeverData" }
    for i, offer in ipairs(data.sorted(offers, faction)) do
        if i > 3 then lines[#lines + 1] = text("colMore"):format(#offers - 3) break end
        for _, line in ipairs(data.offerLines(offer, faction, true)) do lines[#lines + 1] = line[1] end
    end
    return lines
end

-- Chat diagnostics: why is a recipe used or not (/fcroute <recipe id or name>).
function guide.diagnose(query)
    local professionID = guide.settings().lastProfession
    local recipeID = tonumber(query)
    if not recipeID and professionID and query and query ~= "" then
        for _, id in ipairs(addon.recipeBook.byProfession(professionID)) do
            if guide.recipeName(id):lower():find(query:lower(), 1, true) then recipeID = id break end
        end
    end
    local summary = recipeID and addon.recipeBook.summary(recipeID)
    if not summary then return { text("gdDiagUsage") } end
    professionID = summary.professionID
    local info = addon.planner.explain(guide.request(professionID), recipeID)
    local lines = { ("%s (#%d) · %s"):format(guide.recipeName(recipeID), recipeID,
        text("colStatus_" .. info.status)) }
    if info.requiredSkill then
        lines[#lines + 1] = text("colRequiredSkill"):format(info.requiredSkill)
            .. (info.requiredSkillVerified and "" or " (" .. text("colUnverified") .. ")")
    end
    if info.acquisition then
        lines[#lines + 1] = acquisitionText(info.acquisition)
            .. (info.acquisition.costUnknown and "" or " · " .. guide.money(info.acquisition.cost))
    end
    local data = addon.foreverData
    if data then
        local state, meta = data.status()
        lines[#lines + 1] = text("fdData"):format(state == "available" and meta and text("fdAvailable")
            :format(tostring(meta.dataVersion), meta.apiVersion or 1, tostring(meta.profile))
            or text(state == "unsupported" and "fdUnsupported" or "fdMissing"))
    end
    local fields = info.fields or {}
    local function from(source) return source and text("fdFrom_" .. source) or text("fdUnknown") end
    lines[#lines + 1] = text("fdFields"):format(from(fields.requirement), from(fields.materials), from(fields.output))
    if info.dataStatus then lines[#lines + 1] = text("fdData"):format(data.statusText(info.dataStatus)) end
    if info.skillConflict then lines[#lines + 1] = text("fdConflict") end
    local record = addon.recipeBook.get(info.recipeID)
    if record and record.materialsDiffer then lines[#lines + 1] = text("fdMaterialsDiffer") end
    for _, line in ipairs(guide.originLines(info.recipeID) or {}) do lines[#lines + 1] = line end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    for i, offer in ipairs(data and data.sorted(info.offers, faction) or {}) do
        if i > 4 then break end
        for _, line in ipairs(data.offerLines(offer, faction)) do lines[#lines + 1] = line[1] end
    end
    if info.chance then
        lines[#lines + 1] = text("gdChance"):format(guide.percent(info.chance))
            .. (info.expectedCrafts and " · " .. text("gdCrafts"):format(math.ceil(info.expectedCrafts - 1e-9)) or "")
    end
    for itemID, material in pairs(info.materials) do
        lines[#lines + 1] = ("%dx %s · %s %d · %s"):format(material.need, guide.itemName(itemID),
            text("gdMatBags"), material.have, material.unit and guide.money(material.unit) or text("gdNoPrice"))
    end
    lines[#lines + 1] = text("gdDetailValue"):format(info.materialCost and guide.money(info.materialCost)
        or text("gdNoPrice"))
    if info.netPerPoint then lines[#lines + 1] = text("gdPerPoint"):format(guide.money(info.netPerPoint)) end
    if info.reason then
        local key = "gdReason_" .. info.reason
        local reason = text(key)
        lines[#lines + 1] = text("gdNotConsidered") .. ": " .. (reason:gsub("%s*[:：]%s*%%d", ""))
    end
    return lines
end

local commands = _G.SlashCmdList
if commands then
    SLASH_FOREVERCRAFTROUTE1 = "/fcroute"
    commands.FOREVERCRAFTROUTE = function(query)
        for _, line in ipairs(guide.diagnose(query)) do print("ForeverCraft: " .. line) end
    end
end

-- A result stored by a version before 0.1.173 (a started route keeps its result): its sales still counted auction
-- and disenchant estimates and its sales record has another shape. Such figures are not shown; the route itself,
-- its steps and its progress stay as they are.
function guide.outdated(result)
    local costs = result and result.costs
    if not costs then return false end
    local vendor = costs.sales and costs.sales.vendor
    return not (vendor and type(vendor.unknown) == "number")
end

-- The conservative net result: vendor sales less the whole economic cost (own materials count with their value).
-- nil while a needed material has no price. upper: a cost is unknown, the real result can only be lower; lower: a
-- vendor value is unknown, it can only be higher.
function guide.netResult(result)
    local costs = result and result.costs
    if not costs or guide.outdated(result) or next(result.unpriced or {}) then return end
    local sales = costs.sales
    return -costs.netCost, costs.unknownCosts or false, sales ~= nil and sales.vendor.unknown > 0
end

-- "green" for a certain gain, "red" for a certain loss, else nil.
function guide.netColor(result)
    local value, upper, lower = guide.netResult(result)
    if not value then return end
    if value >= 0.5 and not upper then return "green" end
    if value <= -0.5 and not lower then return "red" end
end

local function netText(result)
    local value, upper, lower = guide.netResult(result)
    if not value then return text("gdNetUnknown") end
    local bound = upper and not lower and "≤ " or lower and not upper and "≥ " or ""
    return bound .. guide.money(value)
end

local COLORS = { green = "|cff40ff40", red = "|cffff4040" }

local function colored(color, value)
    return color and (COLORS[color] .. value .. "|r") or value
end

local function openRevenue(costs)
    return costs.sales ~= nil and costs.sales.vendor.unknown > 0
end

local function goldText(costs)
    return costs.additionalGold and guide.money(costs.additionalGold) .. (costs.complete and "" or " *") or "–"
end

-- Three key figures and the lines of the cost details.
function guide.costs(result)
    local costs = result and result.costs
    if not costs then return end
    if guide.outdated(result) then
        return { { "gdGold", goldText(costs) }, { "gdRevenue", "–" }, { "gdNet", "–" } }, { text("ecOutdated") }
    end
    local details = { text("gdOwnValue"):format(guide.money(costs.ownMaterialValue)) }
    if costs.bankMaterialValue > 0 then
        details[#details + 1] = text("gdBankValue"):format(guide.money(costs.bankMaterialValue))
    end
    details[#details + 1] = text("gdRecipeCost"):format(guide.money(costs.recipeCost))
    if (costs.knownRankCost or 0) > 0 then
        details[#details + 1] = text("gdTrainerCost"):format(guide.money(costs.knownRankCost))
    end
    if (costs.estimatedRankCost or 0) > 0 then
        details[#details + 1] = text("gdRankEstimated"):format(guide.money(costs.estimatedRankCost))
    end
    if not costs.trainerCost then details[#details + 1] = text("gdTrainerUnknown")
    elseif costs.trainerCost == 0 then details[#details + 1] = text("gdTrainerNone") end
    if not costs.complete then details[#details + 1] = text("gdIncomplete") end
    local _, upper, lower = guide.netResult(result)
    return {
        { "gdGold", guide.money(costs.additionalGold) .. (costs.complete and "" or " *") },
        { "gdRevenue", guide.money(costs.revenue) .. (openRevenue(costs) and " *" or "") },
        { "gdNet", netText(result) .. ((costs.complete and not upper and not lower) and "" or " *") },
    }, details
end

-- Why a scenario has no figure: the character's reason for disenchanting, else a dash.
local function noScenario(column)
    local reason = column.reasons and next(column.reasons)
    return reason and text("gdDE_" .. reason) or "–"
end

-- The explanation of the sales: what the vendor pays (the counted figure), and the two other ways as alternatives,
-- all from the planner's one disposal of the left-over products.
function guide.revenueLines(result)
    local costs = result.costs
    local sales, money, lines = costs.sales, guide.money, {}
    local function add(line) lines[#lines + 1] = line end
    local function counted(key, number) if number > 0 then add(text(key):format(number)) end end
    add({ text("ecVendor"), money(costs.revenue) .. (openRevenue(costs) and " *" or "") })
    if sales then
        counted("ecUnknownVendor", sales.vendor.unknown)
        counted("ecUnsellable", sales.vendor.unsellable)
        local auction, disenchant = sales.auction, sales.disenchant
        add({ text("ecAuction"), auction.used > 0 and text("ecAbout"):format(money(auction.value)) or "–" })
        if auction.used > 0 then counted("ecOpen", auction.open) end
        counted("ecNoAuction", auction.without)
        counted("ecOldAuction", auction.old)
        counted("ecStale", auction.stale)
        counted("ecUndated", auction.undated)
        add({ text("ecDisenchant"), disenchant.used > 0 and text("ecAbout"):format(money(disenchant.value))
            or noScenario(disenchant) })
        if disenchant.used > 0 then counted("ecOpen", disenchant.open) end
    end
    local ids = {}
    for itemID in pairs(result.leftovers or {}) do ids[#ids + 1] = itemID end
    table.sort(ids)
    for i, itemID in ipairs(ids) do
        if i > 10 then add(text("colMore"):format(#ids - 10)) break end
        local entry = result.leftovers[itemID]
        add({ entry.quantity .. " × " .. guide.itemName(itemID),
            not entry.value and text("gdTipNoValue") or entry.value == 0 and text("ecNotSold") or money(entry.value) })
    end
    if #ids == 0 then add(text("gdTipNoSales")) end
    add(text("ecAssumes"))
    add(text("ecAlternatives"))
    add(text("ecEstimate"))
    add(text("ecFees"):format(addon.planner.AUCTION_LIMIT, addon.planner.AUCTION_MAX_HOURS))
    add(text("gdTipUsedUp"))
    return lines
end

-- One explanation per key figure, in the order of guide.costs. Every number is a field of the
-- planner's result. A line is a string or { label, value }.
function guide.costTooltips(result)
    local costs = result and result.costs
    if not costs then return end
    if guide.outdated(result) then
        local note = { text("ecOutdated"), text("ecOutdatedKept") }
        return { { { "= " .. text("gdGold"), goldText(costs) }, text("ecOutdated") }, note, note }
    end
    local money = guide.money
    local function warnings(lines)
        local unpriced = count(result.unpriced)
        if unpriced > 0 then lines[#lines + 1] = text("gdTipUnpriced"):format(unpriced) end
        if not costs.complete then lines[#lines + 1] = text("gdIncomplete") end
        return lines
    end
    local gold = { { text("gdTipMissing"), money(costs.missingMaterialValue) },
        { text("gdTipRecipes"), money(costs.recipeCost - costs.recipeTrainerCost) },
        { text("gdTipRecipeTraining"), money(costs.recipeTrainerCost) },
        { text("gdTipRanks"), money(costs.knownRankCost) } }
    if costs.estimatedRankCost > 0 then
        gold[#gold + 1] = { text("gdTipRanksEstimated"), money(costs.estimatedRankCost) }
    end
    gold[#gold + 1] = { "= " .. text("gdGold"), money(costs.additionalGold) }
    gold[#gold + 1] = text("gdTipOwnFree")
    if not costs.trainerCost then gold[#gold + 1] = text("gdTrainerUnknown") end
    warnings(gold)

    local value, upper, lower = guide.netResult(result)
    -- another way instead of the vendor, against the very same costs
    local function scenario(key)
        local column = costs.sales and costs.sales[key]
        if not value then return text("gdNetUnknown") end
        if not column or column.used == 0 then return column and noScenario(column) or "–" end
        local other = column.value - (costs.netCost + costs.revenue)
        local color = other >= 0.5 and not upper and "green" or other <= -0.5 and "red" or nil
        return colored(color, text("ecAbout"):format((upper and "≤ " or "") .. money(other)))
    end
    local net = {
        { text("ecVendor"), colored(guide.netColor(result), netText(result)) },
        { text("ecNetAuction"), scenario("auction") },
        { text("ecNetDisenchant"), scenario("disenchant") },
        text("ecBasis"),
        { "- " .. text("gdMaterialValue"), money(costs.materialValue) },
        { "- " .. text("gdTipRecipes"), money(costs.recipeCost - costs.recipeTrainerCost) },
        { "- " .. text("gdTipRecipeTraining"), money(costs.recipeTrainerCost) },
        { "- " .. text("gdTipRanks"), money(costs.knownRankCost + costs.estimatedRankCost) },
        { "+ " .. text("gdShortRevenue"), money(costs.revenue) },
        text("gdTipEconomic"),
        text("ecOther"),
        text("ecNetNote"),
    }
    if upper then net[#net + 1] = text("ecUpper") end
    if lower then net[#net + 1] = text("ecLower") end
    return { gold, guide.revenueLines(result), warnings(net) }
end

-- Short mark below a key figure whose value is incomplete.
function guide.costCaptions(result)
    local costs = result and result.costs
    if not costs then return {} end
    if guide.outdated(result) then
        local mark = text("gdTileIncomplete")
        return { not costs.complete and mark or nil, mark, mark }
    end
    local open = not costs.complete and text("gdTileIncomplete") or nil
    local revenue = openRevenue(costs) and text("gdTileIncomplete") or nil
    return { open, revenue, open or revenue }
end

-- Prices -------------------------------------------------------------------------------------

-- The auction prices a route really rests on, by how old they are, and the missing ones.
function guide.priceCheck(result)
    local found = { current = {}, stale = {}, unknown = {}, missing = {} }
    for itemID in pairs(result and result.marketItems or {}) do
        local state = addon.PriceState and addon.PriceState(itemID) or "unknown"
        table.insert(found[state], itemID)
    end
    for itemID in pairs(result and result.unpriced or {}) do found.missing[#found.missing + 1] = itemID end
    return found
end

function guide.priceWarning(result)
    local found = guide.priceCheck(result)
    if #found.stale == 0 then return end
    local lines = { text("gdStaleText"), text("gdEstimateNote"),
        { text("gdPriceStale"), tostring(#found.stale) },
        { text("gdPriceCurrent"), tostring(#found.current) },
        { text("gdPriceUnknownTime"), tostring(#found.unknown) },
        { text("gdPriceMissing"), tostring(#found.missing) } }
    for i, itemID in ipairs(found.stale) do
        if i > 8 then lines[#lines + 1] = text("colMore"):format(#found.stale - 8) break end
        lines[#lines + 1] = guide.itemName(itemID)
    end
    return text("gdStaleShort"):format(#found.stale), lines, found
end

local function searchApi()
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    return api and api.MultiSearchExact
end

-- Searching needs the open auction house and is only ever started by the player's click.
function guide.canRefreshPrices()
    return searchApi() ~= nil and AuctionHouseFrame ~= nil and AuctionHouseFrame:IsShown() and true or false
end

function guide.refreshPrices(itemIDs)
    if not guide.canRefreshPrices() then return false end
    local names = {}
    for _, itemID in ipairs(itemIDs or {}) do
        local name = addon.GetLoadedItemName(itemID)
        if name then names[#names + 1] = name end
    end
    if #names == 0 then return false end
    return (pcall(searchApi(), "ForeverCraft", names))
end

-- Pure casting time of all crafts of the route, from the client's own cast times; waiting,
-- buying and travel are not part of it. -> seconds or nil, recipes without a known time.
function guide.craftTime(result)
    local seconds, unknown, seen = 0, 0, {}
    local function add(recipeID, crafts)
        local cast = addon.CastSeconds and addon.CastSeconds(recipeID)
        if cast then seconds = seconds + cast * crafts
        elseif not seen[recipeID] then seen[recipeID], unknown = true, unknown + 1 end
    end
    local any = false
    for _, step in ipairs(result and result.steps or {}) do
        if step.type == "craft" then
            any = true
            for _, part in ipairs(step.intermediates or {}) do add(part.recipeID, part.crafts) end
            add(step.recipeID, step.crafts)
        end
    end
    if not any or seconds <= 0 then return nil, unknown end
    return seconds, unknown
end

function guide.duration(seconds)
    if seconds < 90 then return text("gdTimeSec"):format(math.ceil(seconds)) end
    local minutes = math.ceil(seconds / 60)
    if minutes < 90 then return text("gdTimeMin"):format(minutes) end
    return text("gdTimeHour"):format(math.floor(minutes / 60), minutes % 60)
end

function guide.footer(result)
    local parts = {}
    if not result then return parts end
    local sources, named = {}, {}
    local function add(label)
        if not named[label] then named[label], sources[#sources + 1] = true, label end
    end
    for source in pairs(result.priceSources or {}) do add(addon.PriceSourceLabel(source)) end
    table.sort(sources)
    parts[#parts + 1] = text("gdPriceSource"):format(#sources > 0 and table.concat(sources, ", ")
        or text("gdPriceNone"))
    parts[#parts + 1] = text("gdCalculatedAt"):format(date("%H:%M", result.calculatedAt))
    local unpriced = count(result.unpriced)
    if unpriced > 0 then parts[#parts + 1] = text("gdUnpriced"):format(unpriced) end
    local oldest = guide.priceAge(result)
    if oldest then
        parts[#parts + 1] = text(oldest >= guide.OLD_PRICES and "gdOldPrices" or "gdPriceAge"):format(oldest)
    end
    return parts
end

guide.OLD_PRICES = 3

-- Age in days of the oldest auction price among the route's materials; nil if unknown.
function guide.priceAge(result)
    local oldest
    for itemID in pairs(result and result.materials or {}) do
        local age = addon.GetAuctionAge and addon.GetAuctionAge(itemID)
        if age and (not oldest or age > oldest) then oldest = age end
    end
    return oldest
end

-- Prices are old, missing for some material or there is no source at all.
function guide.pricesDoubtful(result)
    local age = guide.priceAge(result)
    return result ~= nil and (count(result.unpriced) > 0 or age ~= nil and age >= guide.OLD_PRICES
        or not next(result.priceSources or {})) or false
end

-- Closing line of a calculated route, from the planner's own totals.
function guide.total(result)
    if not (result and result.costs and (result.totalCrafts or 0) > 0) then return end
    local row = { kind = "total",
        title = text("gdTotalTitle"):format(result.startSkill, result.reachableSkill),
        detail = text("gdTotalCrafts"):format(result.totalCrafts) }
    local stop = result.stopReason
    -- a missing profession rank has its own step right above
    if stop and result.status ~= "complete" and not stop.rank then
        local reason = text("gdStop_" .. stop.code)
        if stop.code == "levelTooLow" then reason = reason:format(stop.requiredLevel or 0) end
        row.reason = text("gdTotalMissing"):format(result.targetSkill, reason)
    end
    return row
end
