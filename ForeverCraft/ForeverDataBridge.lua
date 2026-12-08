local _, addon = ...

-- Optional, read-only bridge to the ForeverData library (API 1). ForeverCraft works without
-- it. Nothing is copied into SavedVariables; answers are cached for the session because the
-- library's data never changes while the game runs. nil always means "unknown".

local bridge = {}
addon.foreverData = bridge

local api
local cache = {}
-- Recipe rows are only needed while a record is built: keeping them would double the data.
local rows = setmetatable({}, { __mode = "v" })

-- Price classes, best first. None of them is the player's own price: "estimate" (current
-- base price) may be used for estimates, all others are references only.
local ORDER = { estimate = 1, historical = 2, standing = 3, discount = 4, currency = 5, unknown = 6 }
-- Derived from observations, not a confirmed game rule: neutral (4) and friendly (5) prices
-- matched in every comparable case, lower ones started at honored.
local BASE_PRICE_STANDING = 5
local FRESH = { current = true, confirmed = true }

function bridge.reset()
    api, cache = nil, {}
    rows = setmetatable({}, { __mode = "v" })
end

-- API table, or nil and "missing" (not installed or disabled) or "unsupported".
local function connect()
    if api then return api end
    local library = _G.ForeverData
    if type(library) ~= "table" or type(library.GetAPI) ~= "function" then return nil, "missing" end
    local ok, value = pcall(library.GetAPI, 1)
    if not ok or type(value) ~= "table" then return nil, "unsupported" end
    api = value
    return api
end

local function call(name, ...)
    local current = connect()
    if not current or type(current[name]) ~= "function" then return end
    local ok, value = pcall(current[name], ...)
    if ok then return value end
    bridge.lastError = value
end

local function cached(key, compute)
    if not connect() then return end -- never remember "not there": it may load later
    local value = cache[key]
    if value == nil then
        local ok, result = pcall(compute)
        if not ok then bridge.lastError = result end
        value = ok and result or false
        cache[key] = value
    end
    return value or nil
end

-- "available", "missing" or "unsupported", plus the library's meta data.
function bridge.status()
    local current, problem = connect()
    if not current then return problem end
    return "available", call("GetMeta")
end

function bridge.recipe(recipeID)
    if not connect() then return end
    local value = rows[recipeID]
    if value == nil then
        value = call("GetRecipe", recipeID) or false
        rows[recipeID] = value
    end
    return value or nil
end

-- True if a recipe row is at least as well founded as data of the given (bundled) build:
-- current or accepted for this build, or taken from the same or a newer build.
function bridge.leads(row, build)
    if not row or row.status == "stale" then return false end
    return FRESH[row.status] or (row.dataBuild or 0) >= (build or 0)
end

function bridge.isFresh(row)
    return row and FRESH[row.status] or false
end

-- { [professionID] = { recipeID, ... } }; empty for data sets without recipes.
function bridge.recipeIDs()
    local result = {}
    for _, professionID in ipairs(call("GetProfessions") or {}) do
        result[professionID] = call("GetProfessionRecipes", professionID)
    end
    return result
end

-- Recipe or recipe-source kinds ForeverData knows ("profession", "vendor", "quest" ...).
function bridge.recipeSources(recipeID)
    return cached("s" .. recipeID, function() return call("GetRecipeSources", recipeID) end)
end

function bridge.npc(npcID)
    return cached("n" .. npcID, function() return call("GetNPC", npcID) end)
end

-- "own" (usable by this faction), "other" or "unknown". Unknown is never neutral.
function bridge.access(npcFaction, playerFaction)
    if npcFaction == "Neutral" then return "own" end
    if (npcFaction ~= "Horde" and npcFaction ~= "Alliance") or not playerFaction then return "unknown" end
    return npcFaction == playerFaction and "own" or "other"
end

local function lowest(map)
    local standing
    for key in pairs(map or {}) do
        if not standing or key < standing then standing = key end
    end
    return standing, standing and map[standing]
end

local function trainerPrice(entry)
    local fresh = FRESH[entry.status] or false
    local standing, copper = lowest(entry.copper)
    if copper then
        if standing > BASE_PRICE_STANDING then
            return { class = "standing", copper = copper, standing = standing, fresh = fresh }
        end
        return { class = fresh and "estimate" or "historical", copper = copper, standing = standing, fresh = fresh }
    end
    local ranks = {}
    for rank in pairs(entry.discounted or {}) do ranks[#ranks + 1] = rank end
    table.sort(ranks)
    if ranks[1] then
        standing, copper = lowest(entry.discounted[ranks[1]])
        return { class = "discount", copper = copper, standing = standing, rank = ranks[1], fresh = fresh }
    end
    return { class = "unknown", fresh = fresh }
end

local function sortOffers(offers)
    table.sort(offers, function(a, b)
        if a.fresh ~= b.fresh then return a.fresh end
        if a.price.class ~= b.price.class then return ORDER[a.price.class] < ORDER[b.price.class] end
        local x, y = a.price.copper or 0, b.price.copper or 0
        if x ~= y then return x < y end
        return a.npcID < b.npcID
    end)
    return offers
end

local function withNPC(offer)
    local npc = bridge.npc(offer.npcID) or {}
    offer.npcName, offer.faction, offer.position = npc.name, npc.faction, npc.positions and npc.positions[1]
    offer.fresh = FRESH[offer.status] or false
    return offer
end

-- Every observed trainer of a spell (recipe or profession rank). Works without a recipe record.
function bridge.trainers(spellID)
    return cached("t" .. spellID, function()
        local offers = {}
        for _, entry in ipairs(call("GetTrainerOffers", spellID) or {}) do
            offers[#offers + 1] = withNPC({ npcID = entry.npcID, status = entry.status,
                requiredSkill = entry.requiredSkill, requiredLevel = entry.requiredLevel,
                professionID = entry.professionID, lastBuild = entry.lastBuild, price = trainerPrice(entry) })
        end
        return #offers > 0 and sortOffers(offers) or false
    end)
end

-- Learning requirements seen at trainers: skill, level, fresh (false = only historical).
function bridge.requirement(spellID)
    local offers = bridge.trainers(spellID)
    if not offers then return end
    for _, fresh in ipairs({ true, false }) do
        local skill, level
        for _, offer in ipairs(offers) do
            if offer.fresh == fresh then
                if offer.requiredSkill then skill = math.max(skill or 0, offer.requiredSkill) end
                if offer.requiredLevel then level = math.max(level or 0, offer.requiredLevel) end
            end
        end
        if skill or level then return skill, level, fresh end
    end
end

-- Price of one purchase at the base reputation. Copper only counts as a price if nothing else is due.
local function vendorPrice(entry)
    local fresh = FRESH[entry.status] or false
    local groups = {}
    for _, cost in ipairs(entry.costs or {}) do
        local key = (cost.bartering or "") .. ":" .. (cost.standing or 0)
        local group = groups[key]
        if not group then
            group = { standing = cost.standing, rank = cost.bartering, key = key, parts = {} }
            groups[key] = group
        end
        group.parts[#group.parts + 1] = cost
    end
    local best
    for _, group in pairs(groups) do
        local order = (group.rank and 1000 or 0) + (group.standing or 0)
        if not best or order < best.order or order == best.order and group.key < best.key then
            group.order, best = order, group
        end
    end
    if not best then return { class = "unknown", fresh = fresh } end
    local price = { standing = best.standing, rank = best.rank, fresh = fresh, parts = best.parts }
    if #best.parts > 1 or best.parts[1].kind ~= "copper" then price.class = "currency"
    else
        price.copper = best.parts[1].amount
        if best.rank then price.class = "discount"
        elseif (best.standing or 0) > BASE_PRICE_STANDING then price.class = "standing"
        else price.class = fresh and "estimate" or "historical" end
    end
    return price
end

function bridge.vendors(itemID)
    return cached("v" .. itemID, function()
        local offers = {}
        for _, entry in ipairs(call("GetVendorOffers", itemID) or {}) do
            offers[#offers + 1] = withNPC({ npcID = entry.npcID, status = entry.status, stack = entry.stack,
                limited = entry.limited, stockMax = entry.stockMax, lastBuild = entry.lastBuild,
                price = vendorPrice(entry) })
        end
        return #offers > 0 and sortOffers(offers) or false
    end)
end

-- Planning price of one unit from an accessible vendor with unlimited supply and a known
-- base price. Current observations win over historical ones. -> copper, info or nil.
function bridge.vendorUnitPrice(itemID, faction)
    local found = cached("u" .. itemID .. (faction or ""), function()
        local best
        for _, offer in ipairs(bridge.vendors(itemID) or {}) do
            local class, stack = offer.price.class, offer.stack
            if (class == "estimate" or class == "historical") and offer.limited ~= true and stack and stack > 0
                and offer.price.copper > 0 and bridge.access(offer.faction, faction) == "own" then
                local unit = offer.price.copper / stack
                if not best or offer.fresh and not best.fresh or offer.fresh == best.fresh and unit < best.unit then
                    best = { unit = unit, fresh = offer.fresh, npcID = offer.npcID, stack = stack }
                end
            end
        end
        return best or false
    end)
    if found then return found.unit, found end
end

local function ranksOf(professionID)
    return cached("k" .. professionID, function() return call("GetProfessionRanks", professionID) end)
end

-- Offers and spell of the rank that raises the cap to `cap`.
function bridge.rankTrainers(professionID, cap)
    for _, rank in ipairs(ranksOf(professionID) or {}) do
        if rank.maxSkill == cap and rank.spellID then return bridge.trainers(rank.spellID), rank.spellID end
    end
end

function bridge.isRankSpell(spellID)
    local spells = cached("ranks", function()
        local result = {}
        for _, professionID in ipairs(call("GetProfessions") or {}) do
            for _, rank in ipairs(ranksOf(professionID) or {}) do
                if rank.spellID then result[rank.spellID] = true end
            end
        end
        return result
    end)
    return spells and spells[spellID] or false
end

-- Items, quests and loot (ForeverData 0.9: modules "quests" and "loot") ------------------------

function bridge.hasModule(name)
    return cached("m" .. name, function() return call("HasModule", name) == true end) or false
end

function bridge.item(itemID)
    return cached("i" .. itemID, function() return call("GetItem", itemID) end)
end

-- A stored name in the client's own language only; another language is not shown in its place.
local function storedName(call_, id)
    local locale = GetLocale and GetLocale()
    if not locale then return end
    local name, from = nil, nil
    local current = connect()
    if current and type(current[call_]) == "function" then
        local ok, a, b = pcall(current[call_], id, locale)
        if ok then name, from = a, b end
    end
    if from == "data" then return name end
end

function bridge.itemName(itemID)
    return cached("in" .. itemID, function() return storedName("GetItemName", itemID) end)
end

-- Vendor sell value per unit, only if it was declared on the running client build.
function bridge.sellValue(itemID, build)
    local item = bridge.item(itemID)
    local value = item and item.vendorSellCopper
    local origin = item and item.origin and item.origin.vendorSellCopper
    if value and value > 0 and origin and build and origin.build == tonumber(build) then return value end
end

local function located(npcID)
    local npc = bridge.npc(npcID) or {}
    return { npcID = npcID, npcName = npc.name, faction = npc.faction, position = npc.positions and npc.positions[1] }
end

-- Quests that reward an item (a recipe scroll), nil if none is known.
function bridge.questSources(itemID)
    if not bridge.hasModule("quests") then return end
    return cached("q" .. itemID, function()
        local list = {}
        for _, id in ipairs(call("GetQuestsRewarding", itemID) or {}) do
            local quest = call("GetQuest", id)
            if quest then
                local entry = { id = id, name = storedName("GetQuestName", id), level = quest.level,
                    minLevel = quest.minLevel, givers = {} }
                for _, reward in ipairs(quest.itemRewards or {}) do
                    if reward.itemID == itemID then entry.choice = reward.choice end
                end
                for _, giver in ipairs(quest.givers or {}) do
                    if giver.kind == "npc" then entry.givers[#entry.givers + 1] = located(giver.id) end
                end
                list[#list + 1] = entry
            end
        end
        table.sort(list, function(a, b)
            if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
            return a.id < b.id
        end)
        return #list > 0 and list or false
    end)
end

-- Where an item was seen to drop. A chance is an observation, never a guarantee; without
-- enough observations only the counts exist. Best observed first.
function bridge.dropSources(itemID)
    if not bridge.hasModule("loot") then return end
    return cached("d" .. itemID, function()
        local list = {}
        for _, drop in ipairs(call("GetDropSources", itemID) or {}) do
            local entry = { kind = drop.kind, id = drop.id, chance = drop.chance, drops = drop.drops,
                windows = drop.windows }
            if drop.kind == "npc" then
                local place = located(drop.id)
                entry.npcID, entry.npcName, entry.position = drop.id, place.npcName, place.position
                local creature = call("GetCreature", drop.id)
                if creature then entry.minLevel, entry.maxLevel = creature.minLevel, creature.maxLevel end
            end
            list[#list + 1] = entry
        end
        table.sort(list, function(a, b)
            if (a.chance or -1) ~= (b.chance or -1) then return (a.chance or -1) > (b.chance or -1) end
            if (a.windows or 0) ~= (b.windows or 0) then return (a.windows or 0) > (b.windows or 0) end
            return a.id < b.id
        end)
        return #list > 0 and list or false
    end)
end

-- Texts --------------------------------------------------------------------------------------

local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end

local function money(copper)
    return GetMoneyString and GetMoneyString(copper) or tostring(copper)
end

function bridge.zone(position)
    if not position or not position.uiMap then return end
    local name
    if C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, position.uiMap)
        name = ok and type(info) == "table" and info.name or nil
    end
    name = name or ("#" .. position.uiMap)
    if position.x and position.y then
        return ("%s (%.1f, %.1f)"):format(name, position.x * 100, position.y * 100)
    end
    return name
end

-- "Name – Zone (x, y)"
function bridge.place(offer)
    -- A name the player has seen on this client beats the library's; without both, the id.
    local seen = ForeverCraftDB and ForeverCraftDB.npcNames and ForeverCraftDB.npcNames[offer.npcID]
    local own = seen and GetLocale and seen.locale == GetLocale() and seen.name or nil
    local value = own or offer.npcName or text("fdNpc"):format(offer.npcID)
    local zone = bridge.zone(offer.position)
    return zone and (value .. " – " .. zone) or value
end

local function standingName(standing)
    return standing and (_G["FACTION_STANDING_LABEL" .. standing] or tostring(standing)) or "?"
end

function bridge.priceText(price)
    if not price then return text("fdPriceUnknown") end
    if price.class == "estimate" then return text("fdPriceEstimate"):format(money(price.copper)) end
    if price.class == "historical" then return text("fdPriceHistorical"):format(money(price.copper)) end
    if price.class == "standing" then
        return text("fdPriceStanding"):format(money(price.copper), standingName(price.standing))
    end
    if price.class == "discount" then return text("fdPriceDiscount"):format(money(price.copper)) end
    if price.class == "currency" then
        local parts = {}
        for _, part in ipairs(price.parts or {}) do
            if part.kind == "copper" then parts[#parts + 1] = money(part.amount)
            else
                local name = part.kind == "item" and part.refID and addon.GetLoadedItemName
                    and addon.GetLoadedItemName(part.refID)
                parts[#parts + 1] = ("%dx %s"):format(part.amount or 0, name or ("#" .. (part.refID or "?")))
            end
        end
        return text("fdPriceCurrency"):format(table.concat(parts, " + "))
    end
    return text("fdPriceUnknown")
end

function bridge.statusText(status)
    local key = status and ("fdState_" .. status)
    return key and text(key) or text("fdUnknown")
end

local function factionName(faction)
    if faction == "Alliance" then return _G.FACTION_ALLIANCE or faction end
    if faction == "Horde" then return _G.FACTION_HORDE or faction end
    return faction
end

-- Detail lines { text, color } of one trainer or vendor offer for the recipe collection.
function bridge.offerLines(offer, playerFaction, vendor)
    local lines = { { "   " .. bridge.place(offer) } }
    local function add(value, color) lines[#lines + 1] = { "      " .. value, color or "grey" } end
    local price = bridge.priceText(offer.price)
    if vendor and offer.stack and offer.stack > 1 then price = price .. " · " .. text("fdStack"):format(offer.stack) end
    add(price)
    if offer.requiredSkill then add(text("colRequiredSkill"):format(offer.requiredSkill)) end
    if offer.requiredLevel then add(text("fdLevel"):format(offer.requiredLevel)) end
    if vendor and offer.limited then add(text("fdLimited"), "red") end
    add(bridge.statusText(offer.status))
    local access = bridge.access(offer.faction, playerFaction)
    if access == "other" then add(text("colOtherFaction"):format(factionName(offer.faction)), "red")
    elseif access == "unknown" then add(text("fdFactionUnknown"))
    end
    return lines
end

local SHOWN = 3

local function dropName(drop)
    if drop.kind == "npc" then
        local value = bridge.place(drop)
        if drop.minLevel then
            local level = drop.maxLevel and drop.maxLevel ~= drop.minLevel and (drop.minLevel .. "-" .. drop.maxLevel)
                or tostring(drop.minLevel)
            value = value .. " · " .. text("fdMobLevel"):format(level)
        end
        return value
    elseif drop.kind == "fishing" then
        return text("fdFishing"):format(bridge.zone({ uiMap = drop.id }) or ("#" .. drop.id))
    elseif drop.kind == "item" then
        local name = addon.GetLoadedItemName and addon.GetLoadedItemName(drop.id)
        return text("fdFromItem"):format(name or ("#" .. drop.id))
    end
    return text("fdObject"):format(drop.id)
end

-- Detail lines { text, color } of a quest or loot source entry of the recipe book.
function bridge.originLines(source, playerFaction)
    local lines = {}
    local function add(value, color) lines[#lines + 1] = { value, color } end
    local list = source.quests or source.drops or {}
    for i, entry in ipairs(list) do
        if i > SHOWN then add("   " .. text("colMore"):format(#list - SHOWN), "grey") break end
        if source.quests then
            local value = "   " .. (entry.name or text("fdQuest"):format(entry.id))
            if entry.level then value = value .. " · " .. text("fdQuestLevel"):format(entry.level) end
            add(value)
            if entry.minLevel then add("      " .. text("fdLevel"):format(entry.minLevel), "grey") end
            if entry.choice then add("      " .. text("fdQuestChoice"), "grey") end
            local giver = bridge.sorted(entry.givers, playerFaction)[1]
            if giver then
                add("      " .. bridge.place(giver), "grey")
                if bridge.access(giver.faction, playerFaction) == "other" then
                    add("      " .. text("colOtherFaction"):format(factionName(giver.faction)), "red")
                end
            end
        else
            add("   " .. dropName(entry))
            if entry.chance then
                local chance = text("fdDropChance"):format(entry.chance * 100, entry.drops or 0, entry.windows or 0)
                add("      " .. chance, "grey")
            else
                add("      " .. text("fdDropCounts"):format(entry.drops or 0, entry.windows or 0), "grey")
            end
        end
    end
    if source.drops then add("      " .. text("fdDropNote"), "grey") end
    return lines
end

-- Offers usable by the faction first, then unknown, then the other faction.
function bridge.sorted(offers, playerFaction)
    local rank, list = { own = 1, unknown = 2, other = 3 }, {}
    for i, offer in ipairs(offers or {}) do
        list[i] = { offer, rank[bridge.access(offer.faction, playerFaction)], i }
    end
    table.sort(list, function(a, b)
        if a[2] ~= b[2] then return a[2] < b[2] end
        return a[3] < b[3]
    end)
    for i, entry in ipairs(list) do list[i] = entry[1] end
    return list
end
