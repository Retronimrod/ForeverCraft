local _, addon = ...

-- Recipe collection logic: statistics, filters and marks on top of addon.recipeBook.
-- No own recipe data; the only stored value is ForeverCraftDB.recipeFavorites.

local collection = {}
addon.collection = collection

collection.ALL = "*all"
collection.professionOrder = { 171, 164, 333, 202, 165, 197, 185, 129, 186, 182, 393, 356 }
collection.professionIcons = {
    [171] = "Trade_Alchemy", [164] = "Trade_BlackSmithing", [333] = "Trade_Engraving", [202] = "Trade_Engineering",
    [165] = "Trade_LeatherWorking", [197] = "Trade_Tailoring", [185] = "INV_Misc_Food_15",
    [129] = "Spell_Holy_SealOfSacrifice", [186] = "Trade_Mining", [182] = "Trade_Herbalism",
    [393] = "INV_Misc_Pelt_Wolf_01", [356] = "Trade_Fishing",
}
collection.statuses = { "all", "learned", "unlearned", "unknown" }
collection.sourceKinds = { "all", "profession", "trainer", "vendor", "quest", "drop", "container", "item", "unknown" }
collection.skillRanges = { "all", { 1, 75 }, { 76, 150 }, { 151, 225 }, { 226, 300 }, "unknown" }

function collection.newFilters()
    return { query = "", status = "all", source = "all", skill = "all", quality = -1,
        favorites = false, hideForeign = false, category = nil }
end

function collection.isFavorite(recipeID)
    local marks = ForeverCraftDB and ForeverCraftDB.recipeFavorites
    return marks and marks[recipeID] == true or false
end

function collection.toggleFavorite(recipeID)
    if not ForeverCraftDB then return end
    ForeverCraftDB.recipeFavorites = ForeverCraftDB.recipeFavorites or {}
    ForeverCraftDB.recipeFavorites[recipeID] = not collection.isFavorite(recipeID) or nil
end

local function characters()
    return addon.inventory.db().characters
end

local function ownerKeys(who)
    if who ~= collection.ALL then return { who } end
    return addon.inventory.characterKeys()
end

-- Has any selected character a recorded entry (skill or recipes) for this profession?
function collection.recorded(professionID, who)
    for _, key in ipairs(ownerKeys(who)) do
        local character = characters()[key]
        local entry = character and character.professions and character.professions[professionID]
        if entry and entry.at then return true end
    end
    return false
end

-- Learned by any selected character wins; "unlearned" only if no character that has the
-- profession is still unrecorded for this recipe. Each recipe counts exactly once.
function collection.status(recipeID, professionID, who)
    if who ~= collection.ALL then return addon.recipeBook.status(recipeID, who, professionID) end
    local unlearned, unknown = false, false
    for _, key in ipairs(ownerKeys(who)) do
        local character = characters()[key]
        if character and character.professions and character.professions[professionID] then
            local status = addon.recipeBook.status(recipeID, key, professionID)
            if status == "learned" then return status end
            if status == "unlearned" then unlearned = true else unknown = true end
        end
    end
    return unlearned and not unknown and "unlearned" or "unknown"
end

function collection.learnedBy(recipeID, professionID)
    local keys = {}
    for _, key in ipairs(addon.inventory.characterKeys()) do
        if addon.recipeBook.status(recipeID, key, professionID) == "learned" then keys[#keys + 1] = key end
    end
    return keys
end

-- For specialization recipes: counted (learned or specialization verified) and, if not
-- counted, whether the specialization is verifiably missing.
function collection.specialization(summary, professionID, who, status)
    local spec = summary.specialization
    if not spec or status == "learned" then return true, false end
    local verified = false
    for _, key in ipairs(ownerKeys(who)) do
        local character = characters()[key]
        local entry = character and character.professions and character.professions[professionID]
        if entry and entry.specs then
            if entry.specs[spec] then return true, false end
            verified = true
        end
    end
    return false, verified
end

local sourceCache, sourceCacheKey = {}, nil

function collection.invalidateSources()
    sourceCache = {}
end

-- { kinds = {kind=true}, primary = kind, itemOnly, unverified, vendorFaction }
function collection.sourceInfo(recipeID)
    -- LibProfessionDB may become ready after the first lookup.
    local lib = LibStub and LibStub("LibProfessionDB-1.0", true)
    local ready = lib and lib.IsReady and lib:IsReady() or false
    if ready ~= sourceCacheKey then sourceCache, sourceCacheKey = {}, ready end
    local info = sourceCache[recipeID]
    if info then return info end
    info = { kinds = {} }
    local onlyVendor, faction, mixed = true, nil, false
    for _, source in ipairs(addon.recipeBook.sources(recipeID) or {}) do
        info.kinds[source.kind] = true
        if not info.primary or info.primary == "item" then
            info.primary, info.unverified = source.kind, not source.verified
        end
        if source.kind == "vendor" then
            for _, npc in ipairs(source.npcs) do
                if not npc.faction or faction and faction ~= npc.faction then mixed = true end
                faction = faction or npc.faction
            end
        elseif source.kind ~= "item" then
            onlyVendor = false
        end
    end
    if not info.primary then
        info.primary = "unknown"
        info.kinds.unknown = true
    end
    info.itemOnly = info.primary == "item"
    if onlyVendor and info.kinds.vendor and not mixed then info.vendorFaction = faction end
    sourceCache[recipeID] = info
    return info
end

local names = {}
function collection.name(recipeID, summary)
    local name = names[recipeID]
    if name then return name end
    name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(recipeID)
    if not name and summary and summary.outputItemID then name = addon.GetLoadedItemName(summary.outputItemID) end
    names[recipeID] = name
    return name or ("#" .. recipeID)
end

local requested = {}
-- Quality of the produced item; nil while the client has not loaded it.
function collection.quality(itemID)
    if not itemID then return end
    local _, _, quality = C_Item.GetItemInfo(itemID)
    if not quality and not requested[itemID] and C_Item.RequestLoadItemDataByID then
        requested[itemID] = true
        C_Item.RequestLoadItemDataByID(itemID)
    end
    return quality
end

-- Category path of a recipe: parent key and (optional) child key.
function collection.category(summary)
    if summary.outputItemID then
        local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(summary.outputItemID)
        if classID then
            return "c" .. classID, subclassID and ("c" .. classID .. ":" .. subclassID) or nil
        end
    elseif summary.enchantID or summary.professionID == 333 then
        return "e", summary.enchantSlot and ("e:" .. summary.enchantSlot) or nil
    end
    return "other"
end

local function skillMatches(range, skill)
    if range == "all" then return true end
    local bounds = collection.skillRanges[range]
    if type(bounds) ~= "table" then return skill == nil end
    return skill ~= nil and skill >= bounds[1] and skill <= bounds[2]
end

local function textMatches(query, id, summary)
    if collection.name(id, summary):lower():find(query, 1, true) then return true end
    local item = summary.outputItemID and addon.GetLoadedItemName(summary.outputItemID)
    return item and item:lower():find(query, 1, true) and true or false
end

-- Returns the filtered rows (sorted by skill and name), statistics over the whole
-- profession (independent of filters) and recipe counts per category key.
function collection.query(professionID, who, filters)
    local rows, categories = {}, {}
    local stats = { total = 0, learned = 0, unlearned = 0, unknown = 0, restricted = 0, favorites = 0 }
    local character = characters()[who ~= collection.ALL and who or addon.inventory.currentKey() or ""]
    local faction = character and character.faction or UnitFactionGroup("player")
    local query = (filters.query or ""):lower()
    for _, id in ipairs(addon.recipeBook.byProfession(professionID)) do
        local summary = addon.recipeBook.summary(id)
        local status = collection.status(id, professionID, who)
        local counted, unavailable = collection.specialization(summary, professionID, who, status)
        local favorite = collection.isFavorite(id)
        if counted then
            stats.total = stats.total + 1
            stats[status] = stats[status] + 1
        else
            stats.restricted = stats.restricted + 1
        end
        if favorite then stats.favorites = stats.favorites + 1 end

        local skill = summary.requiredSkill or summary.orange
        local keep = (filters.status == "all" or filters.status == status and counted)
            and (not filters.favorites or favorite)
            and skillMatches(filters.skill, skill)
        local source
        if keep and (filters.source ~= "all" or filters.hideForeign) then
            source = collection.sourceInfo(id)
            keep = (filters.source == "all" or source.kinds[filters.source] == true)
                and not (filters.hideForeign and source.vendorFaction and source.vendorFaction ~= faction)
        end
        if keep and filters.quality >= 0 then
            local quality = collection.quality(summary.outputItemID)
            keep = quality ~= nil and quality >= filters.quality
        end
        if keep and query ~= "" then keep = textMatches(query, id, summary) end
        if keep then
            local parent, child = collection.category(summary)
            categories[parent] = (categories[parent] or 0) + 1
            if child then categories[child] = (categories[child] or 0) + 1 end
            local selected = filters.category
            if not selected or selected == parent or selected == child then
                rows[#rows + 1] = { id = id, summary = summary, status = status, skill = skill, favorite = favorite,
                    restricted = not counted, unavailable = unavailable, name = collection.name(id, summary) }
            end
        end
    end
    table.sort(rows, function(a, b)
        if (a.skill or 9999) ~= (b.skill or 9999) then return (a.skill or 9999) < (b.skill or 9999) end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    return rows, stats, categories
end
