local _, addon = ...

-- Profession levelling routes (calculation only, no UI).
--
-- One planner for all strategies: a dynamic programme over skill points (state = skill and
-- recipe) proposes routes, a chronological simulation then evaluates them with real
-- material flow (produced intermediates, own stock, bought and sub-crafted reagents).
-- Passes that credit later demand for intermediates are kept only if the simulation says
-- they are better. The result is the cheapest route found, not a proven global minimum.
-- Skill-up chances are the linear estimate of SkillScale. A missing price is never zero.

local planner = {}
addon.planner = planner

planner.STRATEGIES = { cost = true, crafts = true, own = true }
planner.MIN_CHANCE = 0.15       -- below this a recipe is only used if nothing better exists
planner.FALLBACK_CHANCE = 0.02
local SWITCH_PENALTY = 100      -- copper, only steers the search, never reported
local UNKNOWN_FEE_PENALTY = 500 -- search only: avoids switching to unpriced recipes for nothing
local CRAFT_WEIGHT = 10000000   -- "crafts" strategy: one craft outweighs any realistic cost
local MAX_DEPTH = 5
local BUDGET_MS = 4
-- Auction sales are estimates: only this many pieces of one product are counted at the
-- auction price, and only prices that are not older than this many days.
planner.AUCTION_LIMIT = 20
planner.AUCTION_MAX_HOURS = 6
-- Net costs closer than this are comparable: then gold to spend and crafts decide.
local COMPARABLE, COMPARABLE_SHARE = 100, 0.01

-- Cooldowns are missing from the recipe data. These recipes (mooncloth and transmutes) are
-- assumed to have one, unconfirmed for WoW Forever, and are left out unless explicitly allowed.
planner.SUSPECTED_COOLDOWNS = {}
for _, id in ipairs({ 11479, 11480, 17187, 17559, 17560, 17561, 17562, 17563, 17564, 17565, 17566, 18560, 1317279 }) do
    planner.SUSPECTED_COOLDOWNS[id] = true
end

-- Client access, replaceable for tests --------------------------------------------------

local env = {}
planner.env = env

function env.price(itemID)
    if not addon.GetMarketEstimate then return end
    return addon.GetMarketEstimate(itemID, 1)
end

-- Own merchant visits first; else an observation from ForeverData (second return value).
function env.vendorBuy(itemID, faction)
    local entry = ForeverCraftDB and ForeverCraftDB.vendorPrices and ForeverCraftDB.vendorPrices[itemID]
    if entry then return entry.price end
    if addon.foreverData then return addon.foreverData.vendorUnitPrice(itemID, faction) end
end

function env.vendorSell(itemID)
    if not C_Item.GetItemInfo(itemID) then
        if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
        -- Only while the client does not know the item: a value declared on this very build.
        local data = addon.foreverData
        return data and data.sellValue and data.sellValue(itemID, GetBuildInfo and select(2, GetBuildInfo())) or nil
    end
    local price = select(11, C_Item.GetItemInfo(itemID))
    -- 0: the client knows the item and no vendor buys it; nil: unknown
    return type(price) == "number" and price >= 0 and price or nil
end

-- "current", "stale" (older than 60 minutes) or "unknown".
function env.priceState(itemID)
    return addon.PriceState and addon.PriceState(itemID) or "unknown"
end

-- -> net value of the expected materials, or nil and the reason.
function env.disenchant(itemID)
    if not addon.CharacterDisenchantValue then return end
    return addon.CharacterDisenchantValue(itemID)
end

-- true, false or nil (not known: the item data is missing or still loading)
function env.tradeable(itemID)
    local state = addon.Tradeability and addon.Tradeability(itemID)
    if state == "yes" then return true end
    if state == "no" then return false end
end

-- An auction price good enough to show a sales scenario with: a listing seen at most 6 hours ago. A computed market
-- value (TSM, Auctioneer) has no time; it stays in the scenario as an estimate and is counted as "age unknown".
function env.auctionReliable(itemID)
    local info = addon.prices and addon.prices.lookup(itemID)
    if not info then return true end
    if info.kind == "market" then return info.status ~= "outdated" end
    return info.reliable
end

-- bags (usable now), own bank, other characters
function env.stock(itemID)
    if not addon.inventory then return 0, 0, 0 end
    return addon.inventory.stock(itemID)
end

function env.status(recipeID, key, professionID)
    return addon.recipeBook.status(recipeID, key, professionID)
end

-- Only known while the client reports a running cooldown.
function env.cooldown(recipeID)
    local get = C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown
    if not get then return end
    local ok, seconds = pcall(get, recipeID)
    if ok and type(seconds) == "number" and not (issecretvalue and issecretvalue(seconds)) and seconds > 0 then
        return seconds
    end
end

function env.now() return time() end
function env.clock() return debugprofilestop and debugprofilestop() or os.clock() * 1000 end

-- Request -------------------------------------------------------------------------------

-- Request for the logged-in character; overrides (strategy, excluded, options, skill ...) win.
function planner.request(professionID, target, overrides)
    local key = addon.inventory.currentKey()
    local character = key and addon.inventory.db().characters[key] or {}
    local entry = character.professions and character.professions[professionID] or {}
    local request = {
        profession = professionID, target = target, skill = entry.skill, cap = entry.cap,
        strategy = "cost", excluded = {}, options = {},
        character = { key = key, level = character.level, faction = character.faction, specs = entry.specs },
    }
    for name, value in pairs(overrides or {}) do request[name] = value end
    return request
end

-- Calculation context -------------------------------------------------------------------

local function newContext(request, yield, report)
    return { report = report or function() end, request = request, options = request.options or {},
        excluded = request.excluded or {},
        character = request.character or {}, yield = yield, prices = {}, units = {}, sells = {},
        warnings = {}, warned = {}, chanceArgs = {} }
end

local function warn(ctx, code, recipeID)
    local entry = ctx.warned[code]
    if not entry then
        entry = { code = code, recipes = {}, count = 0 }
        ctx.warned[code] = entry
        ctx.warnings[#ctx.warnings + 1] = entry
    end
    if recipeID and not entry.recipes[recipeID] then
        entry.recipes[recipeID], entry.count = true, entry.count + 1
    end
end

local function marketPrice(ctx, itemID)
    local cached = ctx.prices[itemID]
    if cached == nil then
        local price, source = env.price(itemID)
        cached = price and price > 0 and { price = price, source = source } or false
        ctx.prices[itemID] = cached
    end
    if cached then return cached.price, cached.source end
end

local function cooldownBlocks(ctx, recipeID)
    if env.cooldown(recipeID) then return "cooldown" end
    if planner.SUSPECTED_COOLDOWNS[recipeID] and not ctx.options.allowSuspectedCooldowns then
        return "suspectedCooldown"
    end
end

local function learned(ctx, recipeID, professionID)
    return env.status(recipeID, ctx.character.key, professionID) == "learned"
end

-- Cheapest way to obtain one unit: vendor (observed), market estimate, or own crafting with a
-- learned recipe of any profession. Returns nil if no price is known. Cycle safe.
local function unit(ctx, itemID, stack, depth)
    local cached = ctx.units[itemID]
    if cached ~= nil then return cached or nil, false end
    stack, depth = stack or {}, depth or 0
    local best, truncated
    local vendor, observed = env.vendorBuy(itemID, ctx.character.faction)
    if vendor then best = { cost = vendor, how = "vendor", source = observed and "ForeverData" or "vendor",
        observed = observed } end
    local market, source = marketPrice(ctx, itemID)
    if market and (not best or market < best.cost) then best = { cost = market, how = "market", source = source } end
    if depth >= MAX_DEPTH or stack[itemID] then
        truncated = true
    else
        stack[itemID] = true
        local book = addon.recipeBook
        for _, id in ipairs(book.producing(itemID)) do
            local summary = book.summary(id)
            local professionID = summary and summary.professionID
            if summary and not ctx.excluded[id] and learned(ctx, id, professionID) and not cooldownBlocks(ctx, id) then
                local record = book.get(id)
                -- Sub-crafting is only calculated with a known output quantity.
                if record and record.reagents and next(record.reagents) and not record.hasChoice
                    and record.outputMin and not record.skillConflict then
                    local total, complete, parts = 0, true, {}
                    for reagent, quantity in pairs(record.reagents) do
                        local sub, cut = unit(ctx, reagent, stack, depth + 1)
                        truncated = truncated or cut
                        if sub then total, parts[#parts + 1] = total + sub.cost * quantity, sub
                        else complete = false break end
                    end
                    local cost = complete and total / record.outputMin
                    if cost and (not best or cost < best.cost) then
                        best = { cost = cost, how = "craft", recipeID = id, professionID = professionID,
                            output = record.outputMin, reagents = record.reagents, parts = parts }
                    end
                end
            end
        end
        stack[itemID] = nil
    end
    -- Results cut short by a cycle or the depth limit depend on the path: do not reuse them.
    if not truncated then ctx.units[itemID] = best or false end
    return best, truncated
end

-- Every way to turn one unit of a product into gold. A way without a known value is nil.
local function disposal(ctx, itemID)
    local found = ctx.sells[itemID]
    if found then return found end
    found = { vendor = env.vendorSell(itemID) }
    local tradeable = env.tradeable(itemID)
    if tradeable then
        local market, source = marketPrice(ctx, itemID)
        found.auction = market and addon.NetAuctionValue and addon.NetAuctionValue(market) or nil
        found.reliable = found.auction ~= nil and env.auctionReliable(itemID, source) and true or false
    elseif tradeable == false then
        found.bound = true
    end
    found.disenchant, found.disenchantReason = env.disenchant(itemID)
    ctx.sells[itemID] = found
    return found
end

-- What a product brings for certain: the NPC vendor, and nothing else. Auction sales and disenchanting are only
-- shown as scenarios; they neither choose a route nor enter its totals.
local function sellValue(ctx, itemID)
    local value = disposal(ctx, itemID).vendor
    return value, value and "vendor" or nil
end

-- The left-over products: what the vendor pays (counted) and, as alternatives that are never added up, what each
-- other way would bring. In a scenario every piece counts once: that way where it is worth more than the vendor
-- (auction: a limited number per item), else the vendor value.
local function dispose(ctx, pool)
    local leftovers = {}
    local sum = { revenue = 0, vendor = { value = 0, unknown = 0, unsellable = 0 },
        auction = { value = 0, used = 0, open = 0, without = 0, old = 0, stale = 0, undated = 0 },
        disenchant = { value = 0, used = 0, open = 0, reasons = {} } }
    for itemID, quantity in pairs(pool) do
        if quantity > 0 then
            local ways = disposal(ctx, itemID)
            local vendor = ways.vendor
            local entry = { quantity = quantity, unitValue = vendor, value = vendor and vendor * quantity,
                bound = ways.bound }
            if not vendor then sum.vendor.unknown = sum.vendor.unknown + 1
            else
                if vendor == 0 then sum.vendor.unsellable = sum.vendor.unsellable + 1 end
                sum.vendor.value = sum.vendor.value + entry.value
            end
            local function scenario(name, worth, units)
                local column = sum[name]
                if worth and (not vendor or worth > vendor) then
                    if quantity > units and not vendor then column.open = column.open + 1 end
                    entry[name] = units * worth + (quantity - units) * (vendor or 0)
                    column.value, column.used = column.value + entry[name], column.used + 1
                    return true
                end
                if vendor then
                    entry[name] = entry.value
                    column.value = column.value + entry.value
                else column.open = column.open + 1 end
            end
            local auction = sum.auction
            if ways.auction and not ways.reliable then auction.old = auction.old + 1
            elseif not ways.auction and not ways.bound then auction.without = auction.without + 1 end
            local sellable = math.min(quantity, planner.AUCTION_LIMIT)
            if scenario("auction", ways.reliable and ways.auction or nil, sellable) then
                local state = env.priceState(itemID)
                if state == "stale" then auction.stale = auction.stale + 1
                elseif state ~= "current" then auction.undated = auction.undated + 1 end
            end
            scenario("disenchant", ways.disenchant, quantity)
            if ways.disenchantReason then sum.disenchant.reasons[ways.disenchantReason] = true end
            leftovers[itemID] = entry
        end
    end
    sum.revenue = sum.vendor.value
    return leftovers, sum
end

local REFERENCE = { estimate = 1, historical = 2, standing = 3, discount = 4, currency = 5, unknown = 6 }

local function addEstimate(found, copper, entry, name)
    if not found.estimate or copper < found.estimate.copper then
        found.estimate = { copper = copper, entry = entry, name = name }
    end
end

-- Observed trainers and teaching-item vendors of ForeverData. None of their prices is the
-- player's own: a current base price of a usable, unlimited source is an estimate, the rest
-- a reference. Neither makes a route confirmed.
local function observedOffers(ctx, source, found)
    local data = addon.foreverData
    for _, entry in ipairs(source.offers) do
        local access = data.access(entry.faction, ctx.character.faction)
        local price, trainer = entry.price, source.kind == "trainer"
        if access == "other" then found.otherFaction = true
        elseif trainer and entry.requiredLevel and ctx.character.level
            and ctx.character.level < entry.requiredLevel then
            found.tooLow = true
        else
            if access == "own" and price.class == "estimate" and entry.limited ~= true
                and (trainer or (entry.stack or 1) == 1) then
                addEstimate(found, price.copper, entry)
            end
            found.buyable = found.buyable or source.kind
            found.hint = found.hint or source.kind
            local rank = (access == "own" and 0 or 100) + (entry.fresh and 0 or 10) + REFERENCE[price.class]
            if not found.rank or rank < found.rank
                or rank == found.rank and (price.copper or 0) < (found.reference.price.copper or 0) then
                found.rank, found.reference, found.factionUnknown = rank, entry, access ~= "own" or nil
            end
        end
    end
end

-- A recipe given by quests (ForeverData): usable only through a quest whose giver the faction
-- can reach and whose level the character has. Unknown stays unconfirmed.
local function questOffers(ctx, source, found)
    local faction, level = ctx.character.faction, ctx.character.level
    for _, quest in ipairs(source.quests) do
        local own, unknown = false, #quest.givers == 0
        for _, giver in ipairs(quest.givers) do
            local access = addon.foreverData.access(giver.faction, faction)
            own, unknown = own or access == "own", unknown or access == "unknown"
        end
        if not (own or unknown) then
            found.otherFaction = true
        elseif quest.minLevel and level and level < quest.minLevel then
            found.tooLow = true
            found.needLevel = math.min(found.needLevel or quest.minLevel, quest.minLevel)
        else
            found.hint = found.hint or "quest"
            local need = found.quest or {}
            if quest.minLevel and (not need.level or quest.minLevel < need.level) then need.level = quest.minLevel end
            need.factionUnknown = need.factionUnknown or not own or nil
            need.levelUnchecked = need.levelUnchecked or quest.minLevel and not level or nil
            found.quest, found.questUsable = need, true
        end
    end
end

-- How an unlearned recipe can be obtained with sufficiently known cost.
local function acquisition(ctx, summary)
    local sources = addon.recipeBook.sources(summary.id)
    local best
    local faction = ctx.character.faction
    local found = {}
    function found.offer(entry)
        if not best or entry.cost < best.cost then best = entry end
    end
    -- A recipe item whose origin is known is judged by that origin (quest faction and level).
    local described = {}
    for _, source in ipairs(sources or {}) do
        if source.kind ~= "item" and source.itemID then described[source.itemID] = true end
    end
    for _, source in ipairs(sources or {}) do
        if source.offers then
            observedOffers(ctx, source, found)
        elseif source.quests then
            questOffers(ctx, source, found)
        elseif source.kind == "profession" then
            found.offer({ kind = "profession", cost = 0 })
        elseif source.kind == "vendor" then
            for _, npc in ipairs(source.npcs) do
                local cost = npc.cost and npc.cost[1]
                if cost and cost.copper and #npc.cost == 1 and (not npc.faction or npc.faction == faction)
                    and source.verified then
                    found.offer({ kind = "vendor", cost = cost.copper, npcID = npc.id, npcName = npc.name })
                else
                    found.hint = "vendor"
                    if npc.faction and npc.faction ~= "Neutral" and npc.faction ~= faction then
                        found.otherFaction = true
                    end
                end
            end
        elseif source.kind == "trainer" and source.cost then
            if source.faction and source.faction ~= faction then
                found.buyable, found.otherFaction = found.buyable or "trainer", true
            elseif source.level and ctx.character.level and ctx.character.level < source.level then
                found.tooLow = true
            else
                local npc = source.npcs and source.npcs[1]
                if source.character and ctx.character.key and source.character ~= ctx.character.key then
                    -- Another character's price: reputation and talents may differ.
                    found.buyable = "trainer"
                    addEstimate(found, source.cost, nil, npc and npc.name)
                else
                    found.offer({ kind = "trainer", cost = source.cost, npcName = npc and npc.name })
                end
            end
        elseif source.kind == "item" then
            local price, priceSource = marketPrice(ctx, source.itemID)
            if price then
                found.offer({ kind = "market", cost = price, itemID = source.itemID, source = priceSource })
            elseif not described[source.itemID] then found.hint = found.hint or "item" end
        else
            local usable = false
            for _, npc in ipairs(source.npcs or {}) do
                usable = usable or not npc.faction or npc.faction == "Neutral" or npc.faction == faction
            end
            if source.kind == "trainer" then
                if usable or not source.npcs then found.buyable = "trainer" else found.otherFaction = true end
            end
            found.hint = found.hint or source.kind
        end
    end
    if best then
        best.confirmed = true
        return best
    end
    if found.tooLow and not found.questUsable and not found.buyable then return nil, "levelTooLow" end
    local buyable = found.buyable or (found.hint == "vendor" and not found.otherFaction and "vendor") or nil
    local function uncertain(kind)
        local estimate = found.estimate
        local entry = estimate and estimate.entry or found.reference
        return { kind = kind, cost = 0, confirmed = false, costUnknown = true, estimate = estimate and estimate.copper,
            observed = entry, npcID = entry and entry.npcID,
            requiredLevel = kind == "quest" and found.quest and found.quest.level or nil,
            factionUnknownQuest = kind == "quest" and found.quest and found.quest.factionUnknown or nil,
            npcName = entry and entry.npcName or estimate and estimate.name,
            factionUnknown = not (estimate and estimate.entry) and found.factionUnknown or nil }
    end
    -- Conditional comparison: it can be bought, only the price is not established (never "free").
    if ctx.conditional and buyable then return uncertain(buyable) end
    if ctx.options.allowUnconfirmed and (found.hint or found.estimate) then
        local result = uncertain(found.hint or buyable)
        -- An estimate is charged as such; without one the cost stays open.
        if result.estimate then result.cost, result.costUnknown, result.estimated = result.estimate, nil, true end
        return result
    end
    if buyable then ctx.conditionable = true
    elseif found.otherFaction and not found.hint then return nil, "otherFaction" end
end

local function collectCandidates(ctx, first, limit)
    local book, request = addon.recipeBook, ctx.request
    local candidates, rejected = {}, {}
    local function reject(reason, id, from, to)
        rejected[#rejected + 1] = { reason = reason, id = id, from = from, to = to }
    end
    local ids = book.byProfession(request.profession)
    for number, id in ipairs(ids) do
        ctx.report("recipes", number, #ids)
        local summary = book.summary(id)
        local probe = { recipeID = id }
        local _, _, gray = addon.GetSkillThresholds(probe)
        if gray and gray > first then
            local status = env.status(id, ctx.character.key, request.profession)
            local known = status == "learned"
            local record = book.get(id)
            local learnSkill = record.requiredSkill or record.orange
            -- A learned recipe is never held back by a missing or borrowed requirement.
            if known and (not learnSkill or record.requiredSkill and not record.requiredSkillVerified) then
                learnSkill = 0
            end
            local from = math.max(first, learnSkill or first)
            if from < limit then
                if ctx.excluded[id] then
                    reject("excluded", id, from, gray)
                elseif record.skillConflict then
                    reject("dataConflict", id, from, gray)
                elseif not learnSkill then
                    reject("requirementUnknown", id, from, gray)
                elseif record.specialization and not known
                    and not (ctx.character.specs and ctx.character.specs[record.specialization]) then
                    reject("specialization", id, from, gray)
                elseif not record.reagents or not next(record.reagents) or record.hasChoice then
                    reject("materialsUnknown", id, from, gray)
                elseif cooldownBlocks(ctx, id) then
                    reject(cooldownBlocks(ctx, id), id, from, gray)
                elseif (record.cooldownSeconds or record.cooldownSeen)
                    and not ctx.options.allowSuspectedCooldowns then
                    reject("suspectedCooldown", id, from, gray)
                else
                    local acquire, why
                    if not known then acquire, why = acquisition(ctx, summary) end
                    if not known and not acquire then
                        reject(why or "acquisitionUnknown", id, from, gray)
                    else
                        local cost, priced, spend = 0, true, 0
                        for reagent, quantity in pairs(record.reagents) do
                            local price = unit(ctx, reagent)
                            if price then
                                cost = cost + price.cost * quantity
                                if (env.stock(reagent) or 0) < quantity then spend = spend + price.cost * quantity end
                            else priced = false end
                        end
                        if not priced and request.strategy ~= "own" then
                            reject("priceMissing", id, from, gray)
                        else
                            local output = record.outputItemID
                            candidates[#candidates + 1] = {
                                id = id, record = record, reagents = record.reagents, status = status,
                                from = from, gray = gray, probe = probe, acquire = acquire,
                                cost = priced and cost or nil, spend = spend, output = output,
                                count = output and (record.outputMin or 1) or 0,
                                sell = output and sellValue(ctx, output) or nil,
                            }
                        end
                    end
                end
            end
        end
        ctx.yield()
    end
    return candidates, rejected
end

local function chanceAt(candidate, skill)
    if skill < candidate.from or skill >= candidate.gray then return 0 end
    return addon.GetEstimatedSkillChance(candidate.probe, skill) or 0
end

-- chances[skill][candidate index]; stops at the first point nothing can cover.
local function chanceTable(ctx, candidates, first, limit)
    local table_, reach = {}, first
    for skill = first, limit - 1 do
        ctx.report("chances", skill - first + 1, limit - first)
        local row, best = {}, 0
        for i, candidate in ipairs(candidates) do
            local chance = chanceAt(candidate, skill)
            if chance >= planner.FALLBACK_CHANCE then
                row[i] = chance
                if chance > best then best = chance end
            end
        end
        if best == 0 then break end
        if best >= planner.MIN_CHANCE then
            for i, chance in pairs(row) do
                if chance < planner.MIN_CHANCE then row[i] = nil end
            end
        end
        table_[skill], reach = row, skill + 1
        ctx.yield()
    end
    return table_, reach
end

-- Skill points expected from the intermediates crafted for one craft of a recipe (own
-- profession, thresholds permitting) and the number of those extra crafts.
local function intermediateGain(ctx, reagents, skill, factor, depth)
    local points, crafts = 0, 0
    for reagent, quantity in pairs(reagents) do
        local price = unit(ctx, reagent)
        if price and price.how == "craft" and depth < MAX_DEPTH then
            local times = factor * quantity / price.output
            crafts = crafts + times
            if price.professionID == ctx.request.profession then
                local chance = addon.GetEstimatedSkillChance({ recipeID = price.recipeID }, skill)
                points = points + times * (chance or 0)
            end
            local deeper, more = intermediateGain(ctx, price.reagents, skill, times, depth + 1)
            points, crafts = points + deeper, crafts + more
        end
    end
    return points, crafts
end

local function gain(ctx, candidate, skill)
    local cache = candidate.gain
    if not cache then cache = {}; candidate.gain = cache end
    local entry = cache[skill]
    if not entry then
        entry = { intermediateGain(ctx, candidate.reagents, skill, 1, 0) }
        cache[skill] = entry
    end
    return entry[1], entry[2]
end

local function netPerCraft(candidate, skill, credit)
    local revenue = candidate.sell or 0
    local wanted = credit and candidate.output and credit[candidate.output]
    if wanted and skill < wanted.untilSkill and wanted.cost > revenue then revenue = wanted.cost end
    return (candidate.cost or 0) - revenue * candidate.count
end

local function pointScore(ctx, candidate, skill, chance, credit)
    local net = math.max(netPerCraft(candidate, skill, credit), 0)
    -- The small terms only decide ties: gold to spend, then crafts.
    local gold = (candidate.spend or 0) * 1e-6
    local points, extra = gain(ctx, candidate, skill)
    if ctx.request.strategy == "crafts" then return (CRAFT_WEIGHT * (1 + extra) + net + gold) / (chance + points) end
    return (net + gold + 0.001) / (chance + points)
end

local function acquireScore(candidate)
    local acquire = candidate.acquire
    if not acquire then return 0 end
    return acquire.cost + (acquire.costUnknown and UNKNOWN_FEE_PENALTY or 0)
end

-- Dynamic programme: path[skill] = candidate index.
local function solve(ctx, candidates, chances, first, reach, credit)
    local choice, nextValue = {}, nil
    for skill = reach - 1, first, -1 do
        ctx.report("route", reach - skill, reach - first)
        local best1, index1, best2, index2
        for i, value in pairs(nextValue or {}) do
            local entering = value + acquireScore(candidates[i]) + SWITCH_PENALTY
            if not best1 or entering < best1 or entering == best1 and i < index1 then
                best2, index2, best1, index1 = best1, index1, entering, i
            elseif not best2 or entering < best2 or entering == best2 and i < index2 then
                best2, index2 = entering, i
            end
        end
        local values, follow = {}, {}
        for i, chance in pairs(chances[skill]) do
            local usable = candidates[i].cost ~= nil
            if usable then
                local tail, target = 0, nil
                if nextValue then
                    tail, target = nextValue[i], nextValue[i] and i
                    local other, otherIndex = best1, index1
                    if otherIndex == i then other, otherIndex = best2, index2 end
                    if other and (not tail or other < tail) then tail, target = other, otherIndex end
                end
                if not nextValue or target then
                    values[i] = pointScore(ctx, candidates[i], skill, chance, credit) + tail
                    follow[i] = target
                end
            end
        end
        if not next(values) then return end
        choice[skill], nextValue = follow, values
        ctx.yield()
    end
    local current, total
    for i, value in pairs(nextValue or {}) do
        local entering = value + acquireScore(candidates[i])
        if not total or entering < total or entering == total and i < current then current, total = i, entering end
    end
    if not current then return end
    local path = {}
    for skill = first, reach - 1 do
        path[skill] = current
        current = choice[skill][current]
    end
    return path, reach
end

-- Forward choice for "own materials": the cheapest additional gold with the stock still left.
local function greedyOwn(ctx, candidates, chances, first, reach)
    local stock, owned, path, previous = {}, {}, {}, nil
    local function left(itemID)
        if not stock[itemID] then stock[itemID] = env.stock(itemID) or 0 end
        return stock[itemID]
    end
    for skill = first, reach - 1 do
        ctx.report("route", skill - first + 1, reach - first)
        local best, bestScore
        for i, chance in pairs(chances[skill]) do
            local candidate = candidates[i]
            local gold, value, usable = 0, 0, true
            for reagent, quantity in pairs(candidate.reagents) do
                local need = quantity / (chance + gain(ctx, candidate, skill))
                local price = unit(ctx, reagent)
                local missing = math.max(0, need - left(reagent))
                if missing > 0 then
                    if price then gold = gold + missing * price.cost else usable = false end
                end
                if price then value = value + need * price.cost end
            end
            if usable then
                if candidate.acquire and not owned[i] then gold = gold + acquireScore(candidate) end
                local net = math.max(value - (candidate.sell or 0) * candidate.count / chance, 0)
                local score = gold * 1000 + net + (i ~= previous and SWITCH_PENALTY or 0) + 1 / chance
                if not bestScore or score < bestScore or score == bestScore and i < best then
                    best, bestScore = i, score
                end
            end
        end
        if not best then return next(path) and path, skill end
        local candidate = candidates[best]
        local made = 1 / (chances[skill][best] + gain(ctx, candidate, skill))
        for reagent, quantity in pairs(candidate.reagents) do
            stock[reagent] = math.max(0, left(reagent) - quantity * made)
        end
        if candidate.output then stock[candidate.output] = left(candidate.output) + candidate.count * made end
        owned[best], previous, path[skill] = true, best, best
        ctx.yield()
    end
    return path, reach
end

-- Simulation ----------------------------------------------------------------------------

local function segments(candidates, chances, path, first, reach, breaks)
    local list, current = {}, nil
    for skill = first, reach - 1 do
        local index = path[skill]
        if not current or current.index ~= index or breaks[skill] then
            current = { index = index, candidate = candidates[index], from = skill, expected = 0,
                chanceStart = chances[skill][index] }
            list[#list + 1] = current
        end
        local chance = chances[skill][index]
        current.to, current.chanceEnd = skill + 1, chance
        current.expected = current.expected + 1 / chance
    end
    for _, segment in ipairs(list) do segment.crafts = math.ceil(segment.expected - 1e-9) end
    return list
end

-- Expected crafts of a segment. Intermediates that are already there (stock or surplus of
-- earlier steps) are used first and give no skill points.
local function expectedCrafts(ctx, segment, chances, pool, bags)
    local candidate, free = segment.candidate, 0
    for reagent, quantity in pairs(candidate.reagents) do
        local price = unit(ctx, reagent)
        if price and price.how == "craft" then
            local have = (pool[reagent] or 0) + (bags[reagent] or env.stock(reagent) or 0)
            free = math.max(free, have / quantity)
        end
    end
    local expected, bonus = 0, false
    for skill = segment.from, segment.to - 1 do
        local chance = chances[skill][segment.index]
        local points = gain(ctx, candidate, skill)
        local plain, open = 1 / chance, 1
        if free > 0 then
            local used = math.min(free, plain)
            free, expected, open = free - used, expected + used, 1 - used * chance
        end
        if open > 1e-9 then
            expected = expected + open / (chance + points)
            bonus = bonus or points > 0
        end
    end
    return expected, bonus
end

-- Notes where the prices behind a taken decision came from; a crafted price stands for those of its reagents.
local function noteSources(totals, price)
    if not price then return end
    if price.how == "craft" then
        for _, part in ipairs(price.parts) do noteSources(totals, part) end
    elseif price.source then
        totals.sources[price.source] = true
    end
end

local function simulate(ctx, list, chances)
    local pool, bags, bank = {}, {}, {}
    local totals = { materialValue = 0, ownValue = 0, bankValue = 0, additionalGold = 0, revenue = 0,
        recipeCost = 0, recipeTrainerCost = 0, crafts = 0, unpriced = {}, missing = {},
        observed = {}, market = {}, sources = {} }
    totals.unknownCost = false
    local demand, acquired = {}, {}

    local function supply(segment, itemID, quantity, stack, into)
        local line = into[itemID]
        if not line then
            line = { need = 0, fromRoute = 0, fromBags = 0, bank = 0, others = 0, buy = 0, crafted = 0,
                gold = 0, value = 0, bagStock = 0, bankStock = 0 }
            into[itemID] = line
        end
        line.need = line.need + quantity
        local used = math.min(quantity, pool[itemID] or 0)
        if used > 0 then
            pool[itemID], quantity = pool[itemID] - used, quantity - used
            line.fromRoute = line.fromRoute + used
            segment.reused[itemID] = (segment.reused[itemID] or 0) + used
        end
        if quantity <= 0 then return end

        local price = unit(ctx, itemID)
        if price and price.how == "market" then totals.market[itemID] = true end
        local have, inBank, others = env.stock(itemID)
        if not bags[itemID] then bags[itemID], bank[itemID] = have or 0, inBank or 0 end
        line.others, line.bagStock, line.bankStock = others or 0, have or 0, inBank or 0
        local own = math.min(quantity, bags[itemID])
        if own > 0 then
            bags[itemID], quantity = bags[itemID] - own, quantity - own
            line.fromBags = line.fromBags + own
            if price then
                noteSources(totals, price)
                totals.ownValue = totals.ownValue + own * price.cost
                totals.materialValue = totals.materialValue + own * price.cost
                line.value = line.value + own * price.cost
            else
                totals.unpriced[itemID], line.unpriced = true, true
            end
        end
        if quantity <= 0 then return end

        -- Demand that is not covered yet: worth producing earlier while it still gives skill.
        demand[itemID] = segment.from
        if price and price.how == "craft" and not stack[itemID] then
            local crafts = math.ceil(quantity / price.output - 1e-9)
            line.crafted = line.crafted + quantity
            stack[itemID] = true
            local ids = {}
            for reagent in pairs(price.reagents) do ids[#ids + 1] = reagent end
            table.sort(ids)
            for _, reagent in ipairs(ids) do
                supply(segment, reagent, price.reagents[reagent] * crafts, stack, into)
            end
            stack[itemID] = nil
            totals.crafts = totals.crafts + crafts
            segment.intermediates[#segment.intermediates + 1] = { recipeID = price.recipeID,
                professionID = price.professionID, itemID = itemID, crafts = crafts, quantity = quantity }
            pool[itemID] = (pool[itemID] or 0) + crafts * price.output - quantity
            return
        end
        -- Bank stock is not usable directly: shown separately, still counted as missing.
        local stored = math.min(quantity, bank[itemID])
        if stored > 0 then
            bank[itemID] = bank[itemID] - stored
            line.bank = line.bank + stored
            if price then
                totals.bankValue = totals.bankValue + stored * price.cost
                noteSources(totals, price)
            end
        end
        line.buy = line.buy + quantity
        totals.missing[itemID] = (totals.missing[itemID] or 0) + quantity
        local direct, observed
        if price and price.how ~= "craft" then
            direct, observed = price.cost, price.observed
            noteSources(totals, price)
        else
            direct, observed = env.vendorBuy(itemID, ctx.character.faction)
            if direct then
                noteSources(totals, { source = observed and "ForeverData" or "vendor" })
            else
                local source
                direct, source = marketPrice(ctx, itemID)
                if direct then
                    totals.market[itemID] = true
                    noteSources(totals, { source = source })
                end
            end
        end
        if observed then totals.observed[itemID] = observed end
        if direct then
            totals.additionalGold = totals.additionalGold + quantity * direct
            totals.materialValue = totals.materialValue + quantity * direct
            line.gold, line.value = line.gold + quantity * direct, line.value + quantity * direct
        else
            totals.unpriced[itemID], line.unpriced = true, true
        end
    end

    for number, segment in ipairs(list) do
        ctx.report("check", number, #list)
        local candidate = segment.candidate
        segment.reused, segment.intermediates, segment.materials = {}, {}, {}
        if candidate.acquire and not acquired[candidate.id] then
            acquired[candidate.id], segment.acquire = true, candidate.acquire
            totals.recipeCost = totals.recipeCost + candidate.acquire.cost
            totals.unknownCost = totals.unknownCost or candidate.acquire.costUnknown or false
            local way = candidate.acquire
            if way.cost > 0 and (way.kind == "vendor" or way.kind == "market") then
                noteSources(totals, { source = way.kind == "vendor" and "vendor" or way.source })
            end
            if candidate.acquire.kind == "trainer" then
                totals.recipeTrainerCost = totals.recipeTrainerCost + candidate.acquire.cost
            end
        end
        segment.expected, segment.bonus = expectedCrafts(ctx, segment, chances, pool, bags)
        segment.crafts = math.ceil(segment.expected - 1e-9)
        local ids = {}
        for reagent in pairs(candidate.reagents) do ids[#ids + 1] = reagent end
        table.sort(ids)
        for _, reagent in ipairs(ids) do
            supply(segment, reagent, candidate.reagents[reagent] * segment.crafts, {}, segment.materials)
        end
        totals.crafts = totals.crafts + segment.crafts
        segment.gold, segment.value = 0, 0
        for _, line in pairs(segment.materials) do
            segment.gold, segment.value = segment.gold + line.gold, segment.value + line.value
        end
        if candidate.output then
            pool[candidate.output] = (pool[candidate.output] or 0) + candidate.count * segment.crafts
        end
        ctx.yield()
    end
    -- Only what no later step consumed can be sold or disenchanted.
    local leftovers, sales = dispose(ctx, pool)
    totals.leftovers, totals.sales = leftovers, sales
    totals.revenue = sales.revenue
    totals.additionalGold = totals.additionalGold + totals.recipeCost
    totals.netCost = totals.materialValue + totals.recipeCost - totals.revenue
    return totals, demand
end

-- Ranking of two simulated routes, compared element by element. Missing prices and unknown
-- learning costs come first: they must never make a route look cheaper.
local function ranking(ctx, totals, list)
    local unpriced, open, seen = 0, 0, {}
    for _ in pairs(totals.unpriced) do unpriced = unpriced + 1 end
    if not ctx.conditional then
        for _, segment in ipairs(list) do
            local candidate = segment.candidate
            if candidate.acquire and candidate.acquire.costUnknown and not seen[candidate.id] then
                seen[candidate.id], open = true, open + 1
            end
        end
    end
    local function copper(value) return math.floor(value + 0.5) end
    local net, gold, crafts = copper(totals.netCost), copper(totals.additionalGold), totals.crafts
    local strategy = ctx.request.strategy
    if strategy == "crafts" then return { unpriced, open, crafts, net, gold } end
    if strategy == "own" then return { unpriced, open, gold, net, crafts } end
    return { unpriced, open, net, gold, crafts }
end

local function better(a, b, net)
    for i = 1, #a do
        local comparable = i == net
            and math.abs(a[i] - b[i]) <= math.max(COMPARABLE, COMPARABLE_SHARE * math.abs(b[i]))
            and (a[4] ~= b[4] or a[5] ~= b[5])
        if a[i] ~= b[i] and not comparable then return a[i] < b[i] end
    end
    return false
end

-- Ranks ---------------------------------------------------------------------------------

-- Learning cost of a rank: the player's own trainer visit (known), else a ForeverData base
-- price (estimate), else a reference. -> known, estimate offer, reference offer
local function rankFee(ctx, cap)
    local data = addon.foreverData
    if not data then return end
    local offers, spellID = data.rankTrainers(ctx.request.profession, cap)
    local seen = spellID and addon.recipeBook.trainerData and addon.recipeBook.trainerData(spellID)
    if seen and seen.cost and (not seen.faction or seen.faction == ctx.character.faction)
        and (not seen.character or not ctx.character.key or seen.character == ctx.character.key) then
        return seen.cost
    end
    local estimate, reference, rank
    for _, entry in ipairs(offers or {}) do
        local access = data.access(entry.faction, ctx.character.faction)
        if access == "own" and entry.price.class == "estimate" then
            if not estimate or entry.price.copper < estimate.price.copper then estimate = entry end
        elseif access ~= "other" then
            local value = (access == "own" and 0 or 100) + (entry.fresh and 0 or 10) + REFERENCE[entry.price.class]
            if not rank or value < rank then reference, rank = entry, value end
        end
    end
    return nil, estimate, reference
end

-- Highest reachable skill, the rank steps on the way and why it ends early.
local function rankLimit(ctx)
    local request, level = ctx.request, ctx.character.level
    local cap, ranks = request.cap, {}
    while cap < request.target do
        local status = addon.recipeBook.rankStatus(request.profession, cap, cap, level, ctx.character.faction)
        local rank = status and status.next
        if not rank then return cap, ranks, "rankUnknown" end
        if status.meetsLevel == false then
            local fee, estimate, reference = rankFee(ctx, rank.cap)
            return cap, ranks, "levelTooLow", rank.requiresLevel, { cap = rank.cap, rank = rank, cost = fee,
                estimate = estimate and estimate.price.copper, observed = estimate or reference }
        end
        if rank.requiresLevel and not level then warn(ctx, "levelUnknown") end
        ranks[#ranks + 1] = { at = cap, cap = rank.cap, rank = rank }
        cap = rank.cap
    end
    return request.target, ranks
end

local function alternatives(ctx, candidates, chances, segment)
    local list = {}
    ctx.yield()
    for i, chance in pairs(chances[segment.from]) do
        local candidate = candidates[i]
        if i ~= segment.index and candidate.cost then
            local crafts = 0
            for skill = segment.from, segment.to - 1 do
                local value = chances[skill][i]
                if not value then crafts = nil break end
                crafts = crafts + 1 / (value + gain(ctx, candidate, skill))
            end
            local gold, value = 0, 0
            for reagent, quantity in pairs(candidate.reagents) do
                local price = unit(ctx, reagent)
                local need = quantity * math.ceil((crafts or 1 / chance) - 1e-9)
                if price then
                    value = value + need * price.cost
                    gold = gold + math.max(0, need - (env.stock(reagent) or 0)) * price.cost
                end
            end
            list[#list + 1] = { recipeID = candidate.id, chance = chance, expectedCrafts = crafts,
                additionalGold = crafts and gold, materialValue = crafts and value,
                netPerCraft = netPerCraft(candidate, segment.from),
                netCostPerPoint = netPerCraft(candidate, segment.from) / (chance + gain(ctx, candidate, segment.from)),
                materials = candidate.reagents, acquisition = candidate.acquire,
                availability = candidate.acquire and (candidate.acquire.confirmed and "acquirable" or "unconfirmed")
                    or "learned", order = pointScore(ctx, candidate, segment.from, chance) }
        end
    end
    table.sort(list, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.recipeID < b.recipeID
    end)
    for i = #list, 4, -1 do list[i] = nil end
    return list
end

local function emptyResult(ctx, reason)
    local request = ctx.request
    return { profession = request.profession, startSkill = request.skill, targetSkill = request.target,
        reachableSkill = request.skill, strategy = request.strategy, status = "none", executable = false,
        steps = {}, stopReason = { code = reason, skill = request.skill }, warnings = ctx.warnings,
        calculatedAt = env.now() }
end

local function calculate(ctx)
    local request = ctx.request
    if not planner.STRATEGIES[request.strategy] then return emptyResult(ctx, "strategyUnknown") end
    if type(request.skill) ~= "number" or type(request.cap) ~= "number" then
        return emptyResult(ctx, "skillUnknown")
    end
    if request.target <= request.skill then
        local result = emptyResult(ctx, "targetReached")
        result.status, result.executable = "complete", true
        return result
    end
    local limit, ranks, limitReason, requiredLevel, blockedRank = rankLimit(ctx)
    if limit <= request.skill then
        local result = emptyResult(ctx, limitReason)
        result.stopReason.requiredLevel, result.stopReason.rank = requiredLevel, blockedRank
        return result
    end

    local first = request.skill
    local candidates, rejected = collectCandidates(ctx, first, limit)
    local chances, reach = chanceTable(ctx, candidates, first, limit)
    -- Candidates without a price cannot be used by the dynamic programme.
    local priced = reach
    for skill = first, reach - 1 do
        local any = false
        for i in pairs(chances[skill]) do any = any or candidates[i].cost ~= nil end
        if not any then priced = skill break end
    end

    local breaks = {}
    for _, rank in ipairs(ranks) do breaks[rank.at] = true end
    local best
    local function consider(path, upTo)
        if not path or upTo <= first then return end
        local list = segments(candidates, chances, path, first, upTo, breaks)
        local totals, demand = simulate(ctx, list, chances)
        local value = ranking(ctx, totals, list)
        local net = request.strategy == "cost" and 3 or nil
        if not best or upTo > best.reach or upTo == best.reach and better(value, best.score, net) then
            best = { list = list, totals = totals, score = value, reach = upTo }
        end
        return demand
    end

    local credit = {}
    local path, upTo = solve(ctx, candidates, chances, first, priced)
    local demand = consider(path, upTo)
    for _ = 1, 2 do
        if not demand then break end
        local added = false
        for itemID, untilSkill in pairs(demand) do
            local price = unit(ctx, itemID)
            if price and (not credit[itemID] or credit[itemID].untilSkill < untilSkill) then
                credit[itemID], added = { cost = price.cost, untilSkill = untilSkill }, true
            end
        end
        if not added then break end
        path, upTo = solve(ctx, candidates, chances, first, priced, credit)
        demand = consider(path, upTo)
    end
    if request.strategy == "own" then consider(greedyOwn(ctx, candidates, chances, first, reach)) end

    local result = emptyResult(ctx, nil)
    result.stopReason = nil
    result.rejected = rejected
    local achieved = best and best.reach or first
    result.reachableSkill = achieved
    result.status = achieved >= request.target and "complete" or achieved > first and "partial" or "none"
    if achieved < request.target then
        local code = achieved >= limit and limitReason or "noRecipe"
        local counts, recipes = {}, {}
        for _, entry in ipairs(rejected) do
            if entry.from <= achieved and entry.to > achieved then
                counts[entry.reason] = (counts[entry.reason] or 0) + 1
                recipes[#recipes + 1] = { recipeID = entry.id, reason = entry.reason }
            end
        end
        if code == "noRecipe" and achieved < reach then code = "priceMissing" end
        result.stopReason = { code = code, skill = achieved, requiredLevel = requiredLevel,
            rank = code == "levelTooLow" and blockedRank or nil, rejected = counts, recipes = recipes }
    end
    if not best then return result end

    local executable = true
    local rankIndex = 1
    local totals = best.totals
    local trainerUnknown, rankFees, rankEstimates = false, 0, 0
    for _, segment in ipairs(best.list) do
        while ranks[rankIndex] and ranks[rankIndex].at <= segment.from do
            local entry = ranks[rankIndex]
            local rank = entry.rank
            local fee, estimate, reference = rankFee(ctx, entry.cap)
            result.steps[#result.steps + 1] = { type = "rank", professionID = request.profession,
                atSkill = segment.from, newCap = entry.cap, requiresSkill = rank.requiresSkill,
                requiresLevel = rank.requiresLevel, item = rank.item, quest = rank.quest,
                trainers = rank.trainers, cost = fee, estimate = estimate and estimate.price.copper,
                observed = estimate or reference }
            if fee then rankFees = rankFees + fee
            elseif estimate then
                rankEstimates = rankEstimates + estimate.price.copper
                warn(ctx, "trainerPriceEstimated", -entry.cap)
            else trainerUnknown = true end
            rankIndex = rankIndex + 1
        end
        local candidate = segment.candidate
        local record = candidate.record
        if segment.acquire then
            executable = executable and segment.acquire.confirmed
            result.steps[#result.steps + 1] = { type = "recipe", recipeID = candidate.id,
                professionID = request.profession, atSkill = segment.from, acquisition = segment.acquire,
                cost = segment.acquire.confirmed and segment.acquire.cost or nil }
            if not segment.acquire.confirmed then warn(ctx, "acquisitionUnconfirmed", candidate.id) end
            if candidate.status == "unknown" then warn(ctx, "statusUnknown", candidate.id) end
            if segment.acquire.estimated then warn(ctx, "trainerPriceEstimated", candidate.id) end
        end
        if candidate.output and not record.outputMin then warn(ctx, "outputAssumed", candidate.id) end
        if record.requiredSkill and not record.requiredSkillVerified then
            warn(ctx, "requirementUnconfirmed", candidate.id)
        end
        if candidate.output and not candidate.sell then warn(ctx, "revenueUnknown", candidate.id) end
        if planner.SUSPECTED_COOLDOWNS[candidate.id] then warn(ctx, "suspectedCooldown", candidate.id) end
        if segment.chanceEnd < planner.MIN_CHANCE then warn(ctx, "lowChance", candidate.id) end
        if segment.bonus then warn(ctx, "intermediateSkill") end
        result.steps[#result.steps + 1] = {
            type = "craft", recipeID = candidate.id, professionID = request.profession,
            fromSkill = segment.from, toSkill = segment.to, expectedCrafts = segment.expected,
            crafts = segment.crafts, chanceStart = segment.chanceStart, chanceEnd = segment.chanceEnd,
            estimated = true, outputItemID = candidate.output, outputPerCraft = candidate.count,
            materials = segment.materials, reused = segment.reused, intermediates = segment.intermediates,
            gold = segment.gold, materialValue = segment.value, outputUnitValue = candidate.sell,
            netPerCraft = netPerCraft(candidate, segment.from),
            netCostPerPoint = netPerCraft(candidate, segment.from)
                / (segment.chanceStart + gain(ctx, candidate, segment.from)),
            alternatives = alternatives(ctx, candidates, chances, segment),
        }
    end
    result.executable = executable and true or false

    -- Route-wide material lines, summed from the steps.
    local materials = {}
    for _, segment in ipairs(best.list) do
        for itemID, line in pairs(segment.materials) do
            local sum = materials[itemID]
            if not sum then
                sum = { need = 0, fromRoute = 0, fromBags = 0, bank = 0, buy = 0, crafted = 0, gold = 0, value = 0 }
                materials[itemID] = sum
            end
            for _, field in ipairs({ "need", "fromRoute", "fromBags", "bank", "buy", "crafted", "gold", "value" }) do
                sum[field] = sum[field] + line[field]
            end
            sum.others, sum.bagStock, sum.bankStock = line.others, line.bagStock, line.bankStock
            sum.unpriced = sum.unpriced or line.unpriced
        end
    end
    result.materials, result.unpriced = materials, totals.unpriced

    if trainerUnknown then warn(ctx, "trainerCostUnknown") end
    if next(totals.unpriced) then warn(ctx, "ownMaterialUnpriced") end
    warn(ctx, "chancesEstimated")
    warn(ctx, "toolsUnknown")
    warn(ctx, "requirementsIncomplete") -- reputation, quests, stations, inactive cooldowns
    local current, historical = 0, 0
    for _, info in pairs(totals.observed) do
        if info.fresh then current = current + 1 else historical = historical + 1 end
    end
    if current + historical > 0 then
        warn(ctx, "vendorDatabase")
        ctx.warned.vendorDatabase.count = current + historical
    end
    if historical > 0 then
        warn(ctx, "vendorHistorical")
        ctx.warned.vendorHistorical.count = historical
    end
    for _, segment in ipairs(best.list) do
        local way = segment.acquire
        if way and way.kind == "market" then
            local record = segment.candidate.record
            local itemID = way.itemID or record.teachingItemID
            if itemID then totals.market[itemID] = true end
        end
    end
    result.marketItems = totals.market
    result.priceSources = totals.sources            -- only what went into the totals shown
    result.totalCrafts = totals.crafts
    result.missing, result.leftovers = totals.missing, totals.leftovers
    local complete = not trainerUnknown and rankEstimates == 0 and not next(totals.unpriced) and executable
        and true or false
    result.costs = {
        materialValue = totals.materialValue, ownMaterialValue = totals.ownValue,
        bankMaterialValue = totals.bankValue, additionalGold = totals.additionalGold + rankFees + rankEstimates,
        revenue = totals.revenue, sales = totals.sales,
        -- a trainer or recipe price that is not known at all: the real result can only be lower
        unknownCosts = trainerUnknown or totals.unknownCost,
        recipeCost = totals.recipeCost, recipeTrainerCost = totals.recipeTrainerCost,
        missingMaterialValue = totals.materialValue - totals.ownValue,
        trainerCost = not trainerUnknown and rankEstimates == 0 and rankFees or nil,
        knownRankCost = rankFees, estimatedRankCost = rankEstimates,
        netCost = totals.netCost + rankFees + rankEstimates,
        complete = complete,
    }
    return result
end

-- Conditional alternative --------------------------------------------------------------

local function unknownFees(result)
    local recipes = {}
    for _, step in ipairs(result.steps) do
        if step.type == "recipe" and step.acquisition.costUnknown then recipes[#recipes + 1] = step.recipeID end
    end
    return recipes
end

-- What the other route saves before its open learning costs, by the strategy's goal.
-- breakEven is the total of those costs up to which the other route is still preferable.
local function comparison(main, other)
    local recipes, estimate, estimated = unknownFees(other), 0, true
    if #recipes == 0 or other.reachableSkill < main.reachableSkill then return end
    for _, step in ipairs(other.steps) do
        if step.type == "recipe" and step.acquisition.costUnknown then
            if step.acquisition.estimate then estimate = estimate + step.acquisition.estimate
            else estimated = false end
        end
    end
    local further = other.reachableSkill > main.reachableSkill
    local info = { result = other, recipes = recipes, further = further, estimate = estimated and estimate or nil }
    if further or not (main.costs and other.costs) then return further and info or nil end
    -- A material without a price must not make the other route look cheaper.
    for itemID in pairs(other.unpriced or {}) do
        if not (main.unpriced and main.unpriced[itemID]) then return end
    end
    info.netSaving = main.costs.netCost - other.costs.netCost
    info.goldSaving = main.costs.additionalGold - other.costs.additionalGold
    info.craftSaving = main.totalCrafts - other.totalCrafts
    local strategy = main.strategy
    if strategy == "cost" and info.netSaving > 0 then info.breakEven = info.netSaving
    elseif strategy == "own" and info.goldSaving > 0 then info.breakEven = info.goldSaving
    elseif strategy == "crafts" and info.craftSaving >= 0 and info.netSaving > 0 then
        info.breakEven, info.sameCrafts = info.netSaving, info.craftSaving == 0
    elseif not (strategy == "crafts" and info.craftSaving > 0) then return end
    return info
end

local function plan(request, yield, report)
    local ctx = newContext(request, yield, report)
    local result = calculate(ctx)
    if ctx.conditionable and not (request.options or {}).allowUnconfirmed then
        local second = newContext(request, yield, report)
        second.conditional = true
        result.conditional = comparison(result, calculate(second))
    end
    return result
end

-- Why one recipe is (not) used: facts for diagnostics, calculated like the route itself.
function planner.explain(request, recipeID)
    local ctx = newContext(request, function() end)
    ctx.conditional = true
    local book = addon.recipeBook
    local record = book.get(recipeID)
    if not record then return { recipeID = recipeID, reason = "unknownRecipe" } end
    local yellow, _, gray = addon.GetSkillThresholds({ recipeID = recipeID })
    local info = { recipeID = recipeID, status = env.status(recipeID, ctx.character.key, request.profession),
        requiredSkill = record.requiredSkill, requiredSkillVerified = record.requiredSkillVerified,
        yellow = yellow, gray = gray, materials = {}, materialCost = 0,
        fields = { requirement = record.requirementSource, materials = record.reagentSource,
            output = record.outputSource },
        thresholdSource = record.thresholdSource, dataStatus = record.dataStatus,
        skillConflict = record.skillConflict,
        offers = addon.foreverData and addon.foreverData.trainers(recipeID) }
    -- A profession the character does not have: facts only, no calculation.
    if type(request.skill) ~= "number" then return info end
    local candidates, rejected = collectCandidates(ctx, request.skill, request.target)
    for _, entry in ipairs(rejected) do
        if entry.id == recipeID then info.reason = entry.reason end
    end
    for _, candidate in ipairs(candidates) do
        if candidate.id == recipeID then
            info.acquisition = candidate.acquire
            local skill = math.max(request.skill, candidate.from)
            info.chance = chanceAt(candidate, skill)
            if info.chance > 0 then info.netPerPoint = netPerCraft(candidate, skill) / info.chance end
            local crafts = 0
            for point = skill, request.target - 1 do
                local chance = chanceAt(candidate, point)
                if chance == 0 then crafts = nil break end
                crafts = crafts + 1 / (chance + gain(ctx, candidate, point))
            end
            info.expectedCrafts = crafts
            if candidate.acquire and not candidate.acquire.confirmed then info.reason = "acquisitionUnknown" end
        end
    end
    if not info.reason and not info.chance then info.reason = gray and gray <= request.skill and "grey" or "notYet" end
    local times = math.ceil((info.expectedCrafts or 1) - 1e-9)
    for itemID, quantity in pairs(record.reagents or {}) do
        local price = unit(ctx, itemID)
        local have = env.stock(itemID) or 0
        info.materials[itemID] = { need = quantity * times, have = have, unit = price and price.cost }
        if price and info.materialCost then info.materialCost = info.materialCost + quantity * times * price.cost
        else info.materialCost = nil end
    end
    return info
end

-- Public API ----------------------------------------------------------------------------

-- Synchronous calculation (tests, small ranges).
function planner.calculate(request)
    return plan(request, function() end)
end

local generation, revision, cache = 0, 0, {}

function planner.revision()
    return revision
end

-- Prices, stock or learned recipes changed: cached and running results are outdated.
function planner.invalidate()
    revision, cache = revision + 1, {}
end

local function signature(request)
    local parts = {}
    local function add(value)
        if type(value) ~= "table" then parts[#parts + 1] = tostring(value) return end
        local keys = {}
        for key in pairs(value) do keys[#keys + 1] = key end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        parts[#parts + 1] = "{"
        for _, key in ipairs(keys) do
            parts[#parts + 1] = tostring(key)
            add(value[key])
        end
        parts[#parts + 1] = "}"
    end
    add(request)
    return table.concat(parts, ";")
end

function planner.cancel()
    generation = generation + 1
end

-- Calculates over several frames and calls done(result) or done(nil, error). Starting a new
-- calculation cancels the previous one; identical requests are answered from the cache.
-- progress(phase, done, total) is called once per frame with the work really done.
function planner.start(request, done, progress)
    generation = generation + 1
    local mine, key = generation, signature(request)
    local hit = cache[key]
    if hit and env.now() - hit.calculatedAt < 60 then done(hit) return end
    local started, startRevision = env.clock(), revision
    local function pause()
        if env.clock() - started > BUDGET_MS then coroutine.yield() end
    end
    local phase, doneCount, total
    local function report(name, count, of) phase, doneCount, total = name, count, of end
    local thread = coroutine.create(function() return plan(request, pause, report) end)
    local function step()
        if mine ~= generation then return end
        if revision ~= startRevision then planner.start(request, done, progress) return end
        started = env.clock()
        local ok, result = coroutine.resume(thread)
        if not ok then done(nil, tostring(result))
        elseif coroutine.status(thread) == "dead" then
            cache[key] = result
            done(result)
        else
            if progress and phase then progress(phase, doneCount, total) end
            C_Timer.After(0, step)
        end
    end
    C_Timer.After(0, step)
end

-- Vendor purchase prices as seen at merchants (the client offers no other source).
local function recordMerchant()
    if not ForeverCraftDB or not C_MerchantFrame or not GetMerchantNumItems then return end
    local changed = false
    for index = 1, GetMerchantNumItems() do
        local link = GetMerchantItemLink(index)
        local id = link and tonumber(link:match("item:(%d+)"))
        local info = id and C_MerchantFrame.GetItemInfo(index)
        -- Gold purchases with unlimited supply only.
        if info and info.price and info.price > 0 and not info.hasExtendedCost and not info.currencyID
            and (info.numAvailable or -1) < 0 then
            ForeverCraftDB.vendorPrices = ForeverCraftDB.vendorPrices or {}
            local price = info.price / math.max(1, info.stackCount or 1)
            local entry = ForeverCraftDB.vendorPrices[id]
            if not entry or entry.price ~= price then
                ForeverCraftDB.vendorPrices[id] = { price = price, at = env.now() }
                changed = true
            end
        end
    end
    if changed then planner.invalidate() end
end

if CreateFrame then
    local events = CreateFrame("Frame")
    addon.modules.listen("shopping", events, { "MERCHANT_SHOW", "MERCHANT_UPDATE" })
    events:SetScript("OnEvent", recordMerchant)
end
if addon.recipeBook then addon.recipeBook.onChange(planner.invalidate) end
if addon.OnItemFacts then addon.OnItemFacts(planner.invalidate) end
-- Bags are rescanned often; results are only outdated when a count really changed.
local function stockSignature()
    local parts = {}
    for key, character in pairs(addon.inventory.db().characters or {}) do
        local counts = {}
        local function add(items)
            for _, item in ipairs(items or {}) do
                if item.id then counts[item.id] = (counts[item.id] or 0) + (item.count or 1) end
            end
        end
        add(character.bags)
        for _, tab in pairs(character.bank and character.bank.tabs or {}) do add(tab.items) end
        for id, count in pairs(counts) do parts[#parts + 1] = key .. ":" .. id .. ":" .. count end
    end
    table.sort(parts)
    return table.concat(parts, ";")
end

if addon.inventory then
    local known
    addon.inventory.onChange(function()
        local now = addon.inventory.db and stockSignature()
        if not now or now ~= known then
            known = now
            planner.invalidate()
        end
    end)
end
