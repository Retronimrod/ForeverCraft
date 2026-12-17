local _, addon = ...

-- Shared recipe and profession queries. Nothing is stored twice: this file only combines
--   1. the game client (materials, output quantities, learned state),
--   2. ForeverData when installed (ForeverDataBridge.lua), where its row is at least as well
--      founded as the bundled data, plus its trainers and vendors,
--   3. the bundled WoW Forever snapshot (RecipeSnapshot.lua, SkillThresholdData.lua),
--   4. LibProfessionDB when installed and loaded for WoW Forever (optional reference),
-- plus trainer ranks (ProfessionGuideData.lua) and the characters in ForeverCraftInventory.
-- A recipe ID is the craft spell ID. A missing field always means "unknown", never
-- "none" or "free". Returned tables are shared caches: callers must not modify them.

local book = {}
addon.recipeBook = book

local SECONDARY = { [129] = true, [185] = true, [356] = true }
local GATHERING = { [182] = true, [186] = true, [356] = true, [393] = true }
local ENCHANTING = 333

local function foreverData()
    return addon.foreverData
end

local records = {}
local catalog, catalogHasLib
-- professionID -> specialization spell IDs of its recipes (static data; rebuilt with the index)
local specCache = {}
local listeners = {}

-- Called after the learned state of a character changed.
function book.onChange(callback)
    listeners[#listeners + 1] = callback
end

local function changed()
    for _, callback in ipairs(listeners) do callback() end
end

function book.invalidate()
    records = {}
end

local function snapshot()
    return addon.recipeSnapshot
end

local function library()
    local lib = LibStub and LibStub("LibProfessionDB-1.0", true)
    if lib and lib.IsReady and lib:IsReady() and lib.GetMeta and select(2, lib:GetMeta()) == "Forever"
        and lib.GetProfessions and lib.GetRecipes then
        return lib
    end
end

-- Static index over all known recipes, built once (again when the library becomes ready).
-- It never touches the client, so bulk queries stay cheap.
local function index()
    local lib = library()
    if catalog and (catalogHasLib or not lib) then return catalog end
    catalog, catalogHasLib = { entries = {}, byProfession = {} }, lib ~= nil
    records, specCache = {}, {}
    local function add(professionID, id, row, libRow)
        local entry = catalog.entries[id]
        if not entry then
            entry = { id = id, professions = {} }
            catalog.entries[id] = entry
        end
        local listed = false
        for _, known in ipairs(entry.professions) do listed = listed or known == professionID end
        if not listed then
            entry.professions[#entry.professions + 1] = professionID
            table.sort(entry.professions)
            local ids = catalog.byProfession[professionID] or {}
            catalog.byProfession[professionID] = ids
            ids[#ids + 1] = id
        end
        entry.row, entry.lib = row or entry.row, libRow or entry.lib
    end
    for professionID, rows in pairs(snapshot() and snapshot().professions or {}) do
        for id, row in pairs(rows) do add(professionID, id, row, nil) end
    end
    if lib then
        for _, professionID in ipairs(lib:GetProfessions()) do
            for id, row in pairs(lib:GetRecipes(professionID) or {}) do add(professionID, id, nil, row) end
        end
    end
    -- Recipes only ForeverData knows (none in data sets without recipes).
    for professionID, ids in pairs(foreverData() and foreverData().recipeIDs() or {}) do
        for _, id in ipairs(ids) do
            if not catalog.entries[id] then add(professionID, id) end
        end
    end
    for _, ids in pairs(catalog.byProfession) do table.sort(ids) end
    return catalog
end

-- ForeverData's recipe row; only fills fields the other sources leave open.
local function extra(entry)
    return entry.id and foreverData() and foreverData().recipe(entry.id) or nil
end

local function bundledBuild()
    local data = snapshot()
    return data and tonumber(data.build and data.build:match("(%d+)$")) or nil
end

-- One field from ForeverData (its row), the snapshot or the library, in that order if the
-- row is well founded; otherwise the snapshot first, and historical rows last. An unknown
-- value never hides a known one. -> value, source
local function choose(other, observed, bundled, external)
    local lead = other and foreverData() and foreverData().leads(other, bundledBuild())
    if lead and observed ~= nil then return observed, "foreverdata" end
    if bundled ~= nil then return bundled, "snapshot" end
    if other and other.status ~= "stale" and observed ~= nil then return observed, "foreverdata" end
    if external ~= nil then return external, "library" end
    if observed ~= nil then return observed, "foreverdata" end
end

local function filled(map)
    if map and next(map) then return map end
end

local function staticReagents(entry)
    local other, flat, reagents = extra(entry), entry.row and entry.row.r, nil
    if flat then
        reagents = {}
        for i = 1, #flat, 2 do reagents[flat[i]] = flat[i + 1] end
    end
    return choose(other, other and filled(other.reagents), reagents, entry.lib and filled(entry.lib.reagents))
end

local function staticOutput(entry)
    local other = extra(entry)
    return (choose(other, other and other.outputItemID, entry.row and entry.row.o,
        entry.lib and entry.lib.craftedItemId))
end

local function clientData(recipeID)
    local trade = C_TradeSkillUI
    if not trade then return end
    local info, schematic, profession
    if trade.GetRecipeInfo then
        local ok, value = pcall(trade.GetRecipeInfo, recipeID)
        info = ok and type(value) == "table" and value or nil
    end
    if trade.GetRecipeSchematic then
        local ok, value = pcall(trade.GetRecipeSchematic, recipeID, false)
        schematic = ok and type(value) == "table" and value or nil
    end
    if trade.GetProfessionInfoByRecipeID then
        local ok, value = pcall(trade.GetProfessionInfoByRecipeID, recipeID)
        if ok and type(value) == "table" then
            local id = value.parentProfessionID or value.professionID
            if id and id > 0 then profession = id end
        end
    end
    return info, schematic, profession
end

local function positive(value)
    return type(value) == "number" and value > 0 and value or nil
end

-- What a profession trainer showed the player: ForeverCraftDB.trainerRecipes[recipeID] =
-- { cost = copper, skill, level, npc, faction, at }. The client's own values.
function book.trainerData(recipeID)
    local saved = ForeverCraftDB and ForeverCraftDB.trainerRecipes
    return saved and saved[recipeID]
end

local function libraryBorrowed(recipeID)
    local database = library()
    return database and database.IsBorrowed and database:IsBorrowed(recipeID, "requiredSkill") and true or false
end

-- Required skill by priority: own trainer visit, current trainer observation (ForeverData),
-- then recipe data (ForeverData if current, newer or backed by a trainer; snapshot; library),
-- historical observation, borrowed values.
-- -> skill, verified, source, required level (all nil when unknown).
local function requirement(recipeID, entry)
    local row, lib = entry.row or {}, entry.lib or {}
    local data, other = foreverData(), extra(entry)
    local borrowed = lib.requiredSkill and libraryBorrowed(recipeID)
    local own = not borrowed and lib.requiredSkill or nil
    local value = other and other.requiredSkill
    local backed = value and other.origin and other.origin.requiredSkill
        and other.origin.requiredSkill.source == "eglink"
    local leads = value and data.leads(other, bundledBuild())
        and (data.isFresh(other) or backed or (other.dataBuild or 0) > (bundledBuild() or 0))
    local skill, verified, source
    if leads then
        skill, verified, source = value, data.isFresh(other) or backed or value == row.s, "foreverdata"
    elseif row.s then
        skill, verified, source = row.s, true, "snapshot"
    elseif own then
        skill, verified, source = own, true, "library"
    end
    local level
    if data then
        local seenSkill, seenLevel, fresh = data.requirement(recipeID)
        level = seenLevel
        if seenSkill and (fresh or not verified) then
            skill, verified, source = seenSkill, fresh, fresh and "foreverdata" or "historical"
        end
    end
    if not skill and value then skill, verified, source = value, false, "foreverdata" end
    if not skill and lib.requiredSkill then skill, verified, source = lib.requiredSkill, false, "library" end
    local seen = book.trainerData(recipeID)
    if seen then
        if seen.skill then skill, verified, source = seen.skill, true, "client" end
        level = seen.level or level
    end
    return skill, verified, source, level
end

-- Static fields only (no client calls), cheap enough for long lists; nil for unknown IDs.
function book.summary(recipeID)
    local entry = index().entries[recipeID]
    if not entry then return end
    if not entry.summary then
        local row, lib, found = entry.row or {}, entry.lib or {}, extra(entry)
        local other = found or {}
        entry.summary = {
            id = recipeID, professionID = entry.professions[1], professionIDs = entry.professions,
            outputItemID = staticOutput(entry), requiredSkill = (requirement(recipeID, entry)),
            orange = (choose(other, other.orange, row.d)),
            teachingItemID = (choose(other, other.teachingItemID, row.t, lib.itemId)),
            specialization = (choose(other, other.specialization, row.p, lib.requiredSpec)),
            enchantID = row.e or lib.enchantId, enchantSlot = row.w or lib.enchantSlot, autoLearned = row.a or nil,
        }
    end
    local seen = book.trainerData(recipeID)
    if seen and seen.skill then entry.summary.requiredSkill = seen.skill end
    return entry.summary
end

-- Full record of one recipe, or nil if no source knows it.
function book.get(recipeID)
    if type(recipeID) ~= "number" then return end
    local entry = index().entries[recipeID]
    local cached = records[recipeID]
    if cached then return cached end
    local info, schematic, clientProfession = clientData(recipeID)
    local clientItems, hasChoice
    if schematic and addon.GetRequiredReagents then clientItems, hasChoice = addon.GetRequiredReagents(schematic) end
    if not entry and not (clientProfession and (info or schematic)) then return end
    entry = entry or { id = recipeID, professions = { clientProfession } }

    local row, lib, other = entry.row or {}, entry.lib or {}, extra(entry) or {}
    local professionID = entry.professions[1]
    for _, id in ipairs(entry.professions) do
        if id == clientProfession then professionID = id end
    end
    local saved = book.recipeFacts(recipeID) or {}
    local minimum, maximum, outputSource = positive(schematic and schematic.quantityMin),
        positive(schematic and schematic.quantityMax), "client"
    if not minimum then minimum, maximum, outputSource = saved.min, saved.max, "clientSaved" end
    if not minimum then minimum, maximum, outputSource = positive(other.outputMin), positive(other.outputMax),
        "foreverdata" end
    local record = {
        id = recipeID, spellID = recipeID,
        professionID = professionID, professionIDs = entry.professions,
        secondary = SECONDARY[professionID] or false, gathering = GATHERING[professionID] or false,
        outputItemID = positive(schematic and schematic.outputItemID) or staticOutput(entry),
        outputMin = minimum, outputMax = maximum, outputSource = minimum and outputSource or nil,
        teachingItemID = (choose(extra(entry), other.teachingItemID, row.t, lib.itemId)),
        specialization = (choose(extra(entry), other.specialization, row.p, lib.requiredSpec)),
        -- A known cooldown; nil means unknown, never "none".
        cooldownSeconds = positive(other.cooldown), cooldownSeen = saved.cooldown or nil,
        dataStatus = other.status, dataBuild = other.dataBuild,
        materialsDiffer = other.flags and other.flags.materials_differ or nil,
        enchantID = row.e or lib.enchantId,
        enchantSlot = row.w or lib.enchantSlot,
        autoLearned = row.a or nil,
        name = info and info.name or nil,
    }
    if clientItems and (next(clientItems) or hasChoice) then
        record.reagents, record.hasChoice, record.reagentSource = clientItems, hasChoice or nil, "client"
    else
        local reagents, from = staticReagents(entry)
        record.reagents = reagents
        record.reagentSource = from
    end
    -- Enchantments and other services create no item in the bags.
    if record.outputItemID then record.kind = "item"
    elseif record.enchantID or professionID == ENCHANTING then record.kind = "enchant"
    else record.kind = "unknown" end

    record.requiredSkill, record.requiredSkillVerified, record.requirementSource, record.requiredLevel =
        requirement(recipeID, entry)
    record.orange = (choose(extra(entry), other.orange, row.d))
    if addon.GetSkillThresholds then
        local yellow, green, gray, approximate, from = addon.GetSkillThresholds({ recipeID = recipeID,
            maxTrivialLevel = info and info.maxTrivialLevel })
        record.yellow, record.green, record.gray, record.greenApproximate = yellow, green, gray, approximate
        record.thresholdSource = from
    end
    -- Contradicting requirement and thresholds: such a recipe is not optimised with. Resolved by
    -- the player's own trainer visit or a grey value from the client that fits the requirement.
    local contradicts = other.excludeFromSkillRoutes
        or record.gray and record.requiredSkill and record.requiredSkill > record.gray
    if contradicts then
        local seen = book.trainerData(recipeID)
        local trivial = info and positive(info.maxTrivialLevel)
        if not (seen and seen.skill and record.gray and seen.skill <= record.gray
            or trivial and record.requiredSkill and trivial > record.requiredSkill) then
            record.skillConflict = true
        end
    end
    records[recipeID] = record
    return record
end

-- Sorted recipe IDs of a profession (skill line ID). Do not modify the list.
function book.byProfession(professionID)
    return index().byProfession[professionID] or {}
end

-- Recipes that can be learned by `to` and still give skill points above `from`.
-- The second list holds recipes whose thresholds are unknown.
function book.inSkillRange(professionID, from, to)
    local matches, unknown = {}, {}
    for _, id in ipairs(book.byProfession(professionID)) do
        local record = book.get(id)
        local start = record.requiredSkill or record.orange
        if not start or not record.gray then
            unknown[#unknown + 1] = id
        elseif start <= to and record.gray > from then
            matches[#matches + 1] = id
        end
    end
    return matches, unknown
end

-- Reverse relations from the static data (e.g. which recipe makes the cloth bolt another uses).
local function relation(kind, itemID)
    local data = index()
    if not data[kind] then
        local map = {}
        local function add(item, id)
            map[item] = map[item] or {}
            map[item][#map[item] + 1] = id
        end
        for id, entry in pairs(data.entries) do
            if kind == "producing" then
                local output = staticOutput(entry)
                if output then add(output, id) end
            else
                for item in pairs(staticReagents(entry) or {}) do add(item, id) end
            end
        end
        for _, ids in pairs(map) do table.sort(ids) end
        data[kind] = map
    end
    return data[kind][itemID] or {}
end

function book.producing(itemID)
    return relation("producing", itemID)
end

function book.using(itemID)
    return relation("using", itemID)
end

-- reagents {itemID = quantity}, minimum and maximum output (nil when unknown), hasChoice.
function book.materials(recipeID)
    local record = book.get(recipeID)
    if not record then return end
    return record.reagents, record.outputMin, record.outputMax, record.hasChoice
end

function book.thresholds(recipeID)
    local record = book.get(recipeID)
    if not record then return end
    return record.orange, record.yellow, record.green, record.gray, record.greenApproximate
end

-- Skill-up chance 0..1 and true, because it is always a linear estimate, not a Blizzard value.
function book.skillUpEstimate(recipeID, skill)
    if not addon.GetEstimatedSkillChance then return end
    local chance = addon.GetEstimatedSkillChance({ recipeID = recipeID }, skill)
    if chance then return chance, true end
end

-- Known ways to obtain a recipe, or nil if unknown. verified = WoW Forever's own data;
-- unverified entries were borrowed by LibProfessionDB from other game versions.
-- A teaching item sold by vendors ForeverData observed (works without recipe records).
local function databaseVendors(record, known)
    local offers = record.teachingItemID and foreverData() and foreverData().vendors(record.teachingItemID)
    if not offers then return end
    local list, npcs = {}, {}
    for _, offer in ipairs(offers) do
        if not known[offer.npcID] then
            list[#list + 1] = offer
            npcs[#npcs + 1] = { id = offer.npcID, name = offer.npcName, faction = offer.faction }
        end
    end
    if #list > 0 then
        return { kind = "vendor", origin = "foreverdata", verified = true, itemID = record.teachingItemID,
            offers = list, npcs = npcs }
    end
end

-- Quests and loot ForeverData knows for the teaching item. Neither can be bought, so they carry
-- no offers and no cost: the planner treats them as unconfirmed ways to get the recipe.
local function databaseOrigins(record, list)
    local data = foreverData()
    local item = record.teachingItemID
    if not (data and data.questSources and item) then return end
    local quests = data.questSources(item)
    if quests then
        local npcs = {}
        for _, quest in ipairs(quests) do
            for _, giver in ipairs(quest.givers) do
                npcs[#npcs + 1] = { id = giver.npcID, name = giver.npcName, faction = giver.faction }
            end
        end
        list[#list + 1] = { kind = "quest", origin = "foreverdata", verified = true, itemID = item,
            quests = quests, npcs = npcs }
    end
    local creatures, containers = {}, {}
    for _, drop in ipairs(data.dropSources(item) or {}) do
        local into = (drop.kind == "object" or drop.kind == "item") and containers or creatures
        into[#into + 1] = drop
    end
    for _, pair in ipairs({ { "drop", creatures }, { "container", containers } }) do
        local kind, drops = pair[1], pair[2]
        if #drops > 0 then
            list[#list + 1] = { kind = kind, origin = "foreverdata", verified = true, itemID = item,
                drops = drops, npcs = {} }
        end
    end
end

function book.sources(recipeID)
    local record = book.summary(recipeID) or book.get(recipeID)
    if not record then return end
    local list, bundled, database = {}, snapshot(), library()
    if record.autoLearned or database and database.IsAutoTaughtRecipe and database:IsAutoTaughtRecipe(recipeID) then
        list[#list + 1] = { kind = "profession", verified = true }
    end
    if record.teachingItemID then
        list[#list + 1] = { kind = "item", itemID = record.teachingItemID, verified = true }
    end
    local sellers, known = {}, {}
    for _, entry in ipairs(bundled and bundled.vendors[recipeID] or {}) do
        local npc, cost = entry[1], {}
        for i = 2, #entry do
            local part = entry[i]
            cost[#cost + 1] = { copper = part.kind == "g" and part.n or nil,
                currencyID = part.kind == "c" and part.id or nil, itemID = part.kind == "i" and part.id or nil,
                amount = part.kind ~= "g" and part.n or nil }
        end
        local details = bundled.npcs[npc] or {}
        local observed = foreverData() and foreverData().npc(npc)
        known[npc] = true
        sellers[#sellers + 1] = { id = npc, name = details[1], faction = details[2] or observed and observed.faction,
            cost = #cost > 0 and cost or nil }
    end
    if #sellers > 0 then list[#list + 1] = { kind = "vendor", npcs = sellers, verified = true } end
    local seen = book.trainerData(recipeID)
    if seen then
        list[#list + 1] = { kind = "trainer", verified = true, cost = seen.cost, level = seen.level,
            faction = seen.faction, character = seen.character, npcs = { { id = 0, name = seen.npc,
                faction = seen.faction } } }
    end
    local observed = databaseVendors(record, known)
    if observed then
        list[#list + 1] = observed
        for _, offer in ipairs(observed.offers) do known[offer.npcID] = true end
    end
    local trainers = foreverData() and foreverData().trainers(recipeID)
    if trainers then
        local npcs = {}
        for i, offer in ipairs(trainers) do
            npcs[i] = { id = offer.npcID, name = offer.npcName, faction = offer.faction }
        end
        list[#list + 1] = { kind = "trainer", origin = "foreverdata", verified = true, offers = trainers, npcs = npcs }
    end
    databaseOrigins(record, list)
    local external = database and database.GetRecipeSources and database:GetRecipeSources(recipeID)
    if external then
        local verified = not (database.IsBorrowed and database:IsBorrowed(recipeID, "sources"))
        -- Observed trainers replace the library's borrowed trainer list.
        for _, kind in ipairs((seen or trainers) and { "vendor", "quest", "container", "drop" }
            or { "trainer", "vendor", "quest", "container", "drop" }) do
            local npcs = {}
            for _, npc in ipairs(external[kind] or {}) do
                if kind ~= "vendor" or not known[npc.id] then npcs[#npcs + 1] = npc end
            end
            if #npcs > 0 then
                list[#list + 1] = { kind = kind, npcs = npcs, total = external[kind].total, verified = verified }
            end
        end
    end
    -- Last resort: kinds ForeverData lists without further details.
    if #list == 0 and foreverData() then
        local kinds = {}
        for _, source in ipairs(foreverData().recipeSources(recipeID) or {}) do
            if not kinds[source.kind] then
                kinds[source.kind] = true
                list[#list + 1] = { kind = source.kind, origin = "foreverdata", verified = false, npcs = {} }
            end
        end
    end
    return #list > 0 and list or nil
end

-- Item properties come from the client and may still be loading (then nil).
function book.itemInfo(itemID)
    local getInfo = C_Item and C_Item.GetItemInfo
    if not itemID or not getInfo then return end
    local name, _, quality = getInfo(itemID)
    if not name then
        if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
        local data = foreverData()
        local stored = data and data.itemName and data.itemName(itemID)
        if not stored then return end
        local item = data.item(itemID) or {}
        return { name = stored, quality = item.quality, bindType = item.bindType, fromData = true,
            trade = addon.offers and addon.offers.itemStatus and addon.offers.itemStatus(itemID) or nil }
    end
    return { name = name, quality = quality, bindType = select(14, getInfo(itemID)),
        trade = addon.offers and addon.offers.itemStatus and addon.offers.itemStatus(itemID) or nil }
end

-- Trainer ranks of a profession for one faction ("Horde"/"Alliance").
function book.professionRanks(professionID, faction)
    local guide = addon.professionGuides and addon.professionGuides[professionID]
    if not guide then return end
    local ranks = {}
    for position, rank in ipairs(guide.ranks) do
        local source = rank.source or guide.trainers[rank.trainers]
        ranks[position] = { minimum = rank.minimum, cap = rank.cap, requiresSkill = rank.requiresSkill,
            requiresLevel = rank.requiresLevel, item = source.item, quest = source.quest,
            questSkill = source.skill, trainers = source[faction] or source.Neutral }
    end
    return ranks
end

-- Current skill, learned cap and the next rank to learn. Training costs are not known.
-- next is nil when the highest listed rank is already learned.
function book.rankStatus(professionID, skill, cap, level, faction)
    local ranks = book.professionRanks(professionID, faction)
    if not ranks or not positive(cap) or type(skill) ~= "number" then return end
    local status = { skill = skill, cap = cap, atCap = skill >= cap }
    for _, rank in ipairs(ranks) do
        if rank.cap > cap then
            status.next = rank
            if rank.requiresSkill then status.meetsSkill = skill >= rank.requiresSkill end
            if rank.requiresLevel and level then status.meetsLevel = level >= rank.requiresLevel end
            break
        end
    end
    return status
end

-- Learned state per character -------------------------------------------------------------
-- Stored in the existing character entry: character.professions[professionID] =
-- { skill, cap, listed, at, learned = {[recipeID]=true}, unlearned = {[recipeID]=true} }.
-- Only what the client explicitly reported is stored; everything else stays unknown.

local function character()
    return addon.inventory and addon.inventory.currentCharacter and addon.inventory.currentCharacter()
end

local function professionEntry(owner, professionID)
    owner.professions = owner.professions or {}
    local entry = owner.professions[professionID] or {}
    owner.professions[professionID] = entry
    return entry
end

-- Facts the client showed while the profession was open (the schematic may be unavailable
-- later): ForeverCraftDB.recipeFacts[recipeID] = { min, max, cooldown, gray, build }.
local function clientBuild()
    return GetBuildInfo and select(2, GetBuildInfo()) or nil
end

function book.recipeFacts(recipeID)
    local saved = ForeverCraftDB and ForeverCraftDB.recipeFacts
    local entry = saved and saved[recipeID]
    if entry and entry.build == clientBuild() then return entry end
end

-- Only positive values the client reported are kept; nothing is defaulted.
function book.recordFacts(recipeID, schematic, cooldown)
    if not ForeverCraftDB then return end
    local minimum = positive(schematic and schematic.quantityMin)
    local running = positive(cooldown)
    if not minimum and not running then return end
    local old = book.recipeFacts(recipeID) or {}
    local entry = { min = minimum or old.min, max = positive(schematic and schematic.quantityMax) or old.max,
        cooldown = running and true or old.cooldown, gray = old.gray, build = clientBuild() }
    if entry.min == old.min and entry.max == old.max and entry.cooldown == old.cooldown
        and entry.gray == old.gray then return end
    ForeverCraftDB.recipeFacts = ForeverCraftDB.recipeFacts or {}
    ForeverCraftDB.recipeFacts[recipeID] = entry
    records[recipeID] = nil
end

-- The grey value (maxTrivialLevel) the client reported for a recipe, as saved while the profession window answered
-- (same build). `live` also asks the open window. The client's value is binding for every skill decision. The saved
-- value is the default: the planner asks thousands of times and must not call into the client each time.
function book.clientGray(recipeID, live)
    if live and recipeID then
        local trade = C_TradeSkillUI
        if trade and trade.GetRecipeInfo then
            local ok, info = pcall(trade.GetRecipeInfo, recipeID)
            local value = ok and type(info) == "table" and positive(info.maxTrivialLevel)
            if value then return value, "client" end
        end
    end
    local entry = book.recipeFacts(recipeID)
    if entry and entry.gray then return entry.gray, "clientSaved" end
end

-- Saved once per recipe and build; a changed value replaces the old one and drops the cached record.
function book.recordGray(recipeID, gray, quiet)
    gray = positive(gray)
    if not (ForeverCraftDB and recipeID and gray) then return end
    local old = book.recipeFacts(recipeID)
    if old and old.gray == gray then return end
    ForeverCraftDB.recipeFacts = ForeverCraftDB.recipeFacts or {}
    local entry = old or { build = clientBuild() }
    entry.gray = gray
    ForeverCraftDB.recipeFacts[recipeID] = entry
    records[recipeID] = nil
    if not quiet then changed() end
    return true
end

-- For callers that record many values quietly.
function book.notifyChanged() changed() end

-- Name of the NPC the player is talking to, keyed by the id in its GUID.
function book.recordNPC()
    if not ForeverCraftDB or not UnitGUID or not UnitName then return end
    local guid, name = UnitGUID("npc"), UnitName("npc")
    if issecretvalue and (issecretvalue(guid) or issecretvalue(name)) then return end
    local kind, id = tostring(guid or ""):match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    if kind ~= "Creature" or type(name) ~= "string" or name == "" then return end
    ForeverCraftDB.npcNames = ForeverCraftDB.npcNames or {}
    ForeverCraftDB.npcNames[tonumber(id)] = { name = name, locale = GetLocale and GetLocale() or nil }
    return tonumber(id)
end

-- states: {[recipeID] = true (learned) | false (reported as not learned)} of an own,
-- open profession. Partial scans only update the recipes they contain.
function book.recordScan(professionID, states)
    local owner = professionID and character()
    if not owner or not next(states) then return end
    local entry = professionEntry(owner, professionID)
    entry.learned, entry.unlearned = entry.learned or {}, entry.unlearned or {}
    local differs = false
    for recipeID, learned in pairs(states) do
        local known, missing = learned and true or nil, not learned and true or nil
        differs = differs or entry.learned[recipeID] ~= known or entry.unlearned[recipeID] ~= missing
        entry.learned[recipeID], entry.unlearned[recipeID] = known, missing
    end
    entry.at = time()
    -- Reopening a profession repeats the same list: nothing to recalculate.
    if differs then changed() end
end

function book.recordLearned(recipeID)
    local record = book.get(recipeID)
    if record then book.recordScan(record.professionID, { [recipeID] = true }) end
end

-- Skill ranks of the current character; drops the data of professions that were unlearned.
function book.recordProfessions()
    local owner = character()
    if not owner or not GetProfessions then return end
    local current, count = {}, 0
    for _, slot in pairs({ GetProfessions() }) do
        local name, _, skill, cap, _, _, professionID = GetProfessionInfo(slot)
        if not name or not professionID then return end -- still loading
        current[professionID], count = { skill = skill, cap = cap }, count + 1
    end
    -- An empty list is indistinguishable from "not loaded yet": never delete on it.
    if count == 0 then return end
    local differs = false
    for professionID, entry in pairs(owner.professions or {}) do
        if entry.listed and not current[professionID] then
            owner.professions[professionID], differs = nil, true
        end
    end
    for professionID, values in pairs(current) do
        local entry = professionEntry(owner, professionID)
        differs = differs or entry.skill ~= values.skill or entry.cap ~= values.cap or not entry.listed
        entry.skill, entry.cap, entry.listed = values.skill, values.cap, true
        -- Specializations the current character verifiably has.
        if IsPlayerSpell then
            local specs = {}
            -- SKILL_LINES_CHANGED fires often: the recipes are only walked once per index, then the few specs
            local known = specCache[professionID]
            if not known then
                known = {}
                local listed = {}
                for _, id in ipairs(book.byProfession(professionID)) do
                    local spec = book.summary(id).specialization
                    if spec and not listed[spec] then listed[spec], known[#known + 1] = true, spec end
                end
                specCache[professionID] = known
            end
            for _, spec in ipairs(known) do
                if IsPlayerSpell(spec) then specs[spec] = true end
            end
            for id in pairs(specs) do differs = differs or not (entry.specs and entry.specs[id]) end
            for id in pairs(entry.specs or {}) do differs = differs or not specs[id] end
            entry.specs = specs
        end
    end
    -- SKILL_LINES_CHANGED fires often without any change.
    if differs then changed() end
end

local function characters()
    return addon.inventory and addon.inventory.db().characters or {}
end

-- "learned", "unlearned" or "unknown" (never scanned) for one character (default: current).
function book.status(recipeID, characterKey, professionID)
    local owner = characters()[characterKey or addon.inventory and addon.inventory.currentKey() or ""]
    local result = "unknown"
    for id, entry in pairs(owner and owner.professions or {}) do
        if not professionID or id == professionID then
            if entry.learned and entry.learned[recipeID] then return "learned" end
            if entry.unlearned and entry.unlearned[recipeID] then result = "unlearned" end
        end
    end
    return result
end

-- {[characterKey] = status} for every saved character.
function book.characterStatus(recipeID)
    local result = {}
    for key in pairs(characters()) do result[key] = book.status(recipeID, key) end
    return result
end

-- Trainer services ------------------------------------------------------------------------

local namesByRecipe
-- The trainer tooltip may carry the craft spell itself; otherwise the unique name decides.
local function serviceRecipe(position, name)
    local data = C_TooltipInfo and C_TooltipInfo.GetTrainerService and C_TooltipInfo.GetTrainerService(position)
    local id = data and tonumber(data.id)
    if id and (index().entries[id] or foreverData() and foreverData().isRankSpell(id)) then return id end
    if not name or not (C_Spell and C_Spell.GetSpellName) then return end
    if not namesByRecipe then
        namesByRecipe = {}
        for recipeID in pairs(index().entries) do
            local spell = C_Spell.GetSpellName(recipeID)
            if spell then
                if namesByRecipe[spell] == nil then namesByRecipe[spell] = recipeID
                else namesByRecipe[spell] = false end
            end
        end
    end
    return namesByRecipe[name] or nil
end

-- Reads only what the open profession trainer window lists; filters are left as they are.
function book.recordTrainer()
    if not ForeverCraftDB or not GetNumTrainerServices or not GetTrainerServiceCost then return 0 end
    if IsTradeskillTrainer and not IsTradeskillTrainer() then return 0 end
    local count = 0
    local npcID = book.recordNPC()
    for position = 1, GetNumTrainerServices() or 0 do
        local name = GetTrainerServiceInfo and GetTrainerServiceInfo(position)
        local recipeID = serviceRecipe(position, name)
        local cost = recipeID and GetTrainerServiceCost(position)
        -- A listed price of zero is shown for services already learned: keep the real price.
        if type(cost) == "number" and cost > 0 then
            local skill, level
            if GetTrainerServiceSkillReq then
                local _, rank = GetTrainerServiceSkillReq(position)
                skill = type(rank) == "number" and rank > 0 and rank or nil
            end
            if GetTrainerServiceLevelReq then
                local value = GetTrainerServiceLevelReq(position)
                level = type(value) == "number" and value > 0 and value or nil
            end
            ForeverCraftDB.trainerRecipes = ForeverCraftDB.trainerRecipes or {}
            -- The price holds for the character that saw it (reputation, talents).
            ForeverCraftDB.trainerRecipes[recipeID] = { cost = cost, skill = skill, level = level,
                npc = UnitName and UnitName("npc") or nil, npcID = npcID,
                character = addon.inventory and addon.inventory.currentKey and addon.inventory.currentKey() or nil,
                faction = UnitFactionGroup and UnitFactionGroup("player") or nil, at = time() }
            count = count + 1
        end
    end
    if count > 0 then
        for _, entry in pairs(index().entries) do entry.summary = nil end
        book.invalidate()
        changed()
    end
    return count
end

if CreateFrame then
    local trainer = CreateFrame("Frame")
    addon.modules.listen("recipes", trainer, { "TRAINER_SHOW", "TRAINER_UPDATE", "MERCHANT_SHOW" })
    local pending
    trainer:SetScript("OnEvent", function(_, event)
        if event == "MERCHANT_SHOW" then book.recordNPC() return end
        if pending then return end
        pending = true
        C_Timer.After(0.3, function() pending = false; book.recordTrainer() end)
    end)
    local events = CreateFrame("Frame")
    addon.modules.listen("recipes", events, { "PLAYER_LOGIN", "SKILL_LINES_CHANGED", "NEW_RECIPE_LEARNED" })
    addon.modules.hooks("recipes", function() C_Timer.After(1, book.recordProfessions) end)
    events:SetScript("OnEvent", function(_, event, recipeID)
        if event == "NEW_RECIPE_LEARNED" then
            book.invalidate()
            if recipeID then book.recordLearned(recipeID) end
        elseif event == "PLAYER_LOGIN" then
            C_Timer.After(5, book.recordProfessions)
        else
            book.recordProfessions()
        end
    end)
end
