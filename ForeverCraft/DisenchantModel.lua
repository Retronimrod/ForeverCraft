local _, addon = ...

-- Disenchant manager without any frames: which items may be disenchanted, what each way brings, what is protected,
-- the queue and the history of confirmed results. All values come from the evaluation the rest of ForeverCraft uses
-- (Economy.lua); nothing is calculated a second way.

local M = {}
addon.disenchant = M

M.SPELL = 13262
M.HISTORY_LIMIT = 500
M.DEFAULT_CATEGORIES = { "mainspec", "secondspec", "pvp", "raid", "resist", "transmog", "favorite", "other" }

local WEAPON, ARMOR, FISHING_POLE = 2, 4, 20
local ENCHANTING_GOODS_CLASS, ENCHANTING_GOODS = 7, 12

-- Account wide: protection, own categories, history. Survives reload, relog and character change.
function M.db()
    if type(ForeverCraftDisenchant) ~= "table" then ForeverCraftDisenchant = {} end
    local db = ForeverCraftDisenchant
    db.version = db.version or 1
    db.items = db.items or {}        -- protected single copies by item GUID
    db.ids = db.ids or {}            -- protected item ids
    db.custom = db.custom or {}      -- own categories: key -> name
    db.nextCategory = db.nextCategory or 1
    db.history = db.history or {}
    return db
end

local function characterKey()
    return addon.inventory and addon.inventory.currentKey and addon.inventory.currentKey() or nil
end

local function readable(value)
    if value == nil or issecretvalue and issecretvalue(value) then return nil end
    return value
end

-- The identity of an item, or nil: the client may not offer the function, refuse the location or return a secret value.
local function guidOf(location)
    if not (C_Item and C_Item.GetItemGUID) then return nil end
    local ok, guid = pcall(C_Item.GetItemGUID, location)
    if not ok then return nil end
    return readable(guid)
end

-- Bags ----------------------------------------------------------------------------------

-- One weapon or armour piece in a bag slot with its identity, or nil. Eligibility is decided separately.
function M.read(bag, slot)
    local data = C_Container.GetContainerItemInfo(bag, slot)
    if not data or not data.hyperlink or not data.itemID then return end
    if not data.quality or data.quality < 2 or data.quality > 4 or (data.stackCount or 1) ~= 1 then return end
    local _, _, _, _, icon, class, subclass = C_Item.GetItemInfoInstant(data.itemID)
    if class ~= WEAPON and class ~= ARMOR then return end
    if class == WEAPON and subclass == FISHING_POLE then return end
    local guid = guidOf(ItemLocation:CreateFromBagAndSlot(bag, slot))
    if not guid then return end
    local name, _, _, itemLevel, required = C_Item.GetItemInfo(data.hyperlink)
    -- the level the item really has (upgrades, scaling), as the disenchant tables count it
    local levelOf = C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo
    local shown = levelOf and levelOf(data.hyperlink)
    if type(shown) == "number" and shown > 0 then itemLevel = shown end
    local info = C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot)
    return { guid = guid, bag = bag, slot = slot, link = data.hyperlink, itemID = data.itemID, quality = data.quality,
        bound = data.isBound and true or false, locked = data.isLocked and true or false,
        texture = data.iconFileID or icon, class = class,
        quest = info and (info.isQuestItem or info.questID) and true or false,
        name = name or data.hyperlink:match("%[(.-)%]") or ("#" .. data.itemID), itemLevel = itemLevel,
        required = required }
end

-- The GUID of the item at a location, or nil (empty slot, secret value).
function M.guidAt(location) return guidOf(location) end

function M.bagItems()
    local list = {}
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local item = M.read(bag, slot)
            if item then list[#list + 1] = item end
        end
    end
    return list
end

local function equippedGUIDs()
    local found = {}
    if not (ItemLocation and ItemLocation.CreateFromEquipmentSlot) then return found end
    for slot = 1, 19 do
        local location = ItemLocation:CreateFromEquipmentSlot(slot)
        if not C_Item.DoesItemExist or C_Item.DoesItemExist(location) then
            local guid = guidOf(location)
            if guid then found[guid] = true end
        end
    end
    return found
end

-- Where every identified item was last seen: current bags and equipment, then the inventory snapshots
-- (bags, equipment, bank) of all characters. -> guid -> { where, character, at }
function M.whereabouts(bagList)
    local found, current = {}, characterKey()
    local characters = addon.inventory and addon.inventory.db and addon.inventory.db().characters or {}
    local function note(guid, where, key, at)
        if guid and not found[guid] then found[guid] = { where = where, character = key, at = at } end
    end
    local now = time()
    for _, item in ipairs(bagList or M.bagItems()) do note(item.guid, "bags", current, now) end
    for guid in pairs(equippedGUIDs()) do note(guid, "equipped", current, now) end
    for key, character in pairs(characters) do
        for _, tab in ipairs(character.bank and character.bank.tabs or {}) do
            for _, item in ipairs(tab.items or {}) do note(item.guid, "bank", key, character.bank.at) end
        end
        if key ~= current then
            for _, item in ipairs(character.bags or {}) do note(item.guid, "bags", key, character.bagsAt) end
            for _, item in ipairs(character.equipped or {}) do note(item.guid, "equipped", key, character.bagsAt) end
        end
    end
    return found
end

-- Protection ----------------------------------------------------------------------------

-- Why an item must not be disenchanted: "item" (this copy), "id" (every copy of the item), "unclear" (a protected
-- copy with exactly this link cannot be found anywhere, so this one could be it) or nil.
function M.protection(item, known)
    local db = M.db()
    if db.items[item.guid] then return "item" end
    if db.ids[item.itemID] then return "id" end
    for guid, record in pairs(db.items) do
        if record.link == item.link and guid ~= item.guid then
            known = known or M.whereabouts()
            if not known[guid] then return "unclear" end
        end
    end
end

local function categoriesOf(record, keys)
    record.categories = record.categories or {}
    for _, key in ipairs(keys or {}) do record.categories[key] = true end
end

-- scope "item": this copy; "id": every copy. Categories are added to those it has.
function M.protect(item, scope, categories)
    local db = M.db()
    local store, key = db.items, item.guid
    if scope == "id" then store, key = db.ids, item.itemID end
    if not key then return end
    local record = store[key] or { protectedAt = time() }
    record.itemID, record.link, record.name = item.itemID, item.link, item.name
    record.quality, record.required, record.texture = item.quality, item.required, item.texture
    record.character, record.seenAt = characterKey(), time()
    record.where = item.bag and "bags" or item.where or record.where
    categoriesOf(record, categories)
    store[key] = record
    M.purgeQueue()
    return record
end

-- The only way a protection ends: asked for explicitly.
function M.unprotect(scope, key)
    local db = M.db()
    if scope == "id" then db.ids[key] = nil else db.items[key] = nil end
end

function M.assign(scope, key, category, on)
    local db = M.db()
    local record = (scope == "id" and db.ids or db.items)[key]
    if not record then return end
    record.categories = record.categories or {}
    record.categories[category] = on and true or nil
end

-- All protected entries, with the place they were last seen; a missing item keeps its protection.
function M.protectedList()
    local db, known, list = M.db(), M.whereabouts(), {}
    for guid, record in pairs(db.items) do
        local place = known[guid]
        if place then record.where, record.character, record.seenAt = place.where, place.character, place.at
            or record.seenAt end
        list[#list + 1] = { scope = "item", key = guid, record = record, found = place ~= nil }
    end
    for itemID, record in pairs(db.ids) do
        local found
        for guid, place in pairs(known) do
            local single = db.items[guid]
            if single and single.itemID == itemID then found = place end
        end
        for _, item in ipairs(M.bagItems()) do
            if item.itemID == itemID then
                found = { where = "bags", character = characterKey(), at = time() }
            end
        end
        if found then record.where, record.character, record.seenAt = found.where, found.character, found.at end
        list[#list + 1] = { scope = "id", key = itemID, record = record, found = found ~= nil }
    end
    table.sort(list, function(a, b)
        local an, bn = a.record.name or "", b.record.name or ""
        if an ~= bn then return an < bn end
        return tostring(a.key) < tostring(b.key)
    end)
    return list
end

function M.filterProtected(list, search, category)
    local result, needle = {}, search and search:lower() or ""
    for _, entry in ipairs(list) do
        local record = entry.record
        if (needle == "" or (record.name or ""):lower():find(needle, 1, true))
            and (not category or record.categories and record.categories[category]) then
            result[#result + 1] = entry
        end
    end
    return result
end

-- Categories ----------------------------------------------------------------------------

function M.categories()
    local list, own = {}, {}
    for _, key in ipairs(M.DEFAULT_CATEGORIES) do list[#list + 1] = { key = key } end
    for key, name in pairs(M.db().custom) do own[#own + 1] = { key = key, name = name, own = true } end
    table.sort(own, function(a, b) return a.name < b.name end)
    for _, entry in ipairs(own) do list[#list + 1] = entry end
    return list
end

local function clean(name)
    name = type(name) == "string" and name:gsub("|", ""):match("^%s*(.-)%s*$") or ""
    return name ~= "" and name or nil
end

function M.createCategory(name)
    name = clean(name)
    if not name then return end
    local db = M.db()
    local key = "c" .. db.nextCategory
    db.nextCategory, db.custom[key] = db.nextCategory + 1, name
    return key
end

function M.renameCategory(key, name)
    local db = M.db()
    name = clean(name)
    if db.custom[key] and name then db.custom[key] = name; return true end
end

-- Items stay protected when their category goes away.
function M.deleteCategory(key)
    local db = M.db()
    if not db.custom[key] then return end
    db.custom[key] = nil
    for _, store in ipairs({ db.items, db.ids }) do
        for _, record in pairs(store) do
            if record.categories then record.categories[key] = nil end
        end
    end
end

-- Eligibility and value -------------------------------------------------------------------

function M.hasSpell()
    if C_SpellBook and C_SpellBook.IsSpellKnown then return C_SpellBook.IsSpellKnown(M.SPELL) end
    return IsPlayerSpell and IsPlayerSpell(M.SPELL) or false
end

-- WoW Forever has no client call that tells whether an item can be disenchanted, and its item tooltip gives no
-- line for it. What the client does have is the table of what a disenchant yields, by item class, quality and item
-- level band (weapons and armour, uncommon and rare). Whether the character's skill is enough is left to the server;
-- Classic's rule is the best known guess and a refusal costs nothing: the game simply does not cast.
local BAND = { [2] = { 5, 200 }, [3] = { 11, 280 } }    -- the table's reach in item levels, if Auctionator's is missing

-- The skill Classic asks for an item of this level: any up to 20, then 25 more with every 5 levels, at most 300.
function M.skillFor(level)
    if type(level) ~= "number" or level <= 20 then return 1 end
    return math.min(300, 25 * (math.floor((level - 21) / 5) + 1))
end

-- Is this class, quality and item level in the client's table? Epics and everything outside are not confirmed.
function M.covered(class, quality, level)
    if (class ~= WEAPON and class ~= ARMOR) or not BAND[quality] or type(level) ~= "number" then return false end
    local constants = Auctionator and Auctionator.Constants
    local rows = constants and constants.DisenchantingProbability
    rows = rows and rows[class] and rows[class][quality]
    if rows then
        for _, row in pairs(rows) do
            if level >= row[1] and level <= row[2] then return true end
        end
        return false
    end
    return level >= BAND[quality][1] and level <= BAND[quality][2]
end

-- "met" (may be queued), "low" (skill too low), "no" (cannot be disenchanted), "noSkill" (this character cannot
-- disenchant), "unknown" (nothing confirms it: never queued, e.g. epics or an item level outside the table).
-- -> state, needed skill, basis ("client" tooltip or earlier result, "table" class/quality/level)
function M.state(item)
    local skill = M.hasSpell() and addon.EnchantingSkill()
    if not skill then return "noSkill" end
    if item.quest then return "no" end
    local enchant = Auctionator and Auctionator.Enchant
    if enchant and enchant.DisenchantStatus then
        local info = { C_Item.GetItemInfo(item.link) }
        local ok, status = pcall(enchant.DisenchantStatus, info)
        if ok and status and status.isDisenchantable == false then return "no" end
    end
    -- what the client itself says wins, in either direction
    local said, needed = addon.DisenchantSkillState(item.itemID, item.bag, item.slot)
    if said == "no" or said == "low" then return said, needed end
    if said == "met" then return "met", needed, "client" end
    if not M.covered(item.class, item.quality, item.itemLevel) then return "unknown" end
    local required = M.skillFor(item.itemLevel)
    if skill < required then return "low", required end
    return "met", required, "table"
end

local WORST = { missing = 4, stale = 3, unknown = 2, current = 1 }
local function worse(a, b)
    if not a or WORST[b] > WORST[a] then return b end
    return a
end

-- Fills item with values (copper per piece, nil = unknown), price states, materials and a recommendation.
function M.evaluate(item)
    local evaluation = addon.EvaluateItem(item.link)
    item.vendor = evaluation and evaluation.vendorGross
    item.auctionAllowed = not item.bound and (not evaluation or evaluation.tradeable)
    item.auction = item.auctionAllowed and evaluation and evaluation.auctionNet or nil
    local disenchant = evaluation and evaluation.disenchant
    item.de = evaluation and evaluation.disenchantNet or nil
    item.deConfident = disenchant and disenchant.confident ~= false or false
    item.auctionState = item.auction and (addon.PriceState(item.itemID)) or (item.auctionAllowed and "missing") or nil
    item.materials = addon.GetDisenchantMaterials and addon.GetDisenchantMaterials(item.link) or nil
    local deState
    for _, material in ipairs(item.materials and item.materials.list or {}) do
        material.unit = addon.GetMarketEstimate(material.itemID, 1)
        material.state = material.unit and (addon.PriceState(material.itemID)) or "missing"
        deState = worse(deState, material.state)
    end
    item.deState = item.de and (deState or "unknown") or "missing"
    item.upside = item.de and item.vendor and item.de - item.vendor or nil
    item.advice = M.advise(item)
    return item
end

-- "vendor", "auction", "disenchant" or nil (no reliable recommendation). An auction based way is only recommended on
-- prices that are neither missing nor older than an hour; the vendor only if every other way is known.
function M.advise(item)
    local vendor = item.vendor
    if not vendor then return nil end
    local best, value = "vendor", vendor
    if item.auction and item.auction > value then best, value = "auction", item.auction end
    if item.de and item.de > value then best = "disenchant" end
    if best == "auction" then
        if item.auctionState == "stale" or item.auctionState == "missing" then return nil end
    elseif best == "disenchant" then
        if not item.deConfident or item.deState == "stale" or item.deState == "missing" then return nil end
    elseif not item.de or item.auctionAllowed and not item.auction then
        return nil
    end
    return best
end

-- The normal list: only items this character can disenchant and that are not protected. Also returned: items whose
-- eligibility nothing confirms (shown only on request, never queued) and the number of protected ones in the bags.
function M.scan()
    local bags = M.bagItems()
    local known = M.whereabouts(bags)
    local list, unclear, protected = {}, {}, 0
    for _, item in ipairs(bags) do
        local reason = M.protection(item, known)
        if reason then protected = protected + 1
        else
            item.state, item.needed, item.basis = M.state(item)
            if item.state == "met" then list[#list + 1] = M.evaluate(item)
            elseif item.state == "unknown" then unclear[#unclear + 1] = M.evaluate(item) end
        end
    end
    return { items = list, unclear = unclear, protected = protected, bags = bags }
end

-- Filters and sorting -------------------------------------------------------------------

local function best(item) return math.max(item.vendor or 0, item.auction or 0, item.de or 0) end

-- filter: search, quality, class (2 or 4), minRequired, maxRequired, advice ("vendor", ..., "none"), minValue,
-- minUpside (copper), binding ("bound" or "tradeable")
function M.filter(items, filter)
    local result, needle = {}, (filter.search or ""):lower()
    for _, item in ipairs(items) do
        local required = item.required or 0
        if (needle == "" or item.name:lower():find(needle, 1, true))
            and (not filter.quality or item.quality == filter.quality)
            and (not filter.class or item.class == filter.class)
            and (not filter.minRequired or required >= filter.minRequired)
            and (not filter.maxRequired or required <= filter.maxRequired)
            and (not filter.advice or (item.advice or "none") == filter.advice)
            and (not filter.minValue or best(item) >= filter.minValue)
            and (not filter.minUpside or item.upside and item.upside >= filter.minUpside)
            and (not filter.binding or (filter.binding == "bound") == item.bound) then
            result[#result + 1] = item
        end
    end
    return result
end

local ADVICE_ORDER = { disenchant = 1, auction = 2, vendor = 3 }
local SORT = {
    name = function(item) return item.name:lower() end,
    quality = function(item) return item.quality end,
    level = function(item) return item.required end,
    vendor = function(item) return item.vendor end,
    auction = function(item) return item.auction end,
    de = function(item) return item.de end,
    upside = function(item) return item.upside end,
    advice = function(item) return ADVICE_ORDER[item.advice or ""] end,
    materials = function(item) return item.materials and item.materials.list[1] and item.materials.list[1].itemID end,
}

-- Unknown values always sort last; equal ones by name.
function M.sort(items, key, descending)
    local read = SORT[key] or SORT.name
    local result = {}
    for i, item in ipairs(items) do result[i] = item end
    table.sort(result, function(a, b)
        local x, y = read(a), read(b)
        if x ~= y then
            if x == nil then return false end
            if y == nil then return true end
            if descending then return x > y end
            return x < y
        end
        local an, bn = a.name:lower(), b.name:lower()
        if an ~= bn then return an < bn end
        return a.guid < b.guid
    end)
    return result
end

function M.recommended(items)
    local result = {}
    for _, item in ipairs(items) do
        if item.state == "met" and item.advice == "disenchant"
            and not M.protection(item) then result[#result + 1] = item end
    end
    return result
end

-- Queue (this session) ------------------------------------------------------------------

local queue = {}
M.queue = queue

local function queuedAt(guid)
    for i, entry in ipairs(queue) do
        if entry.guid == guid then return i end
    end
end
M.queuedAt = queuedAt

-- Only confirmed, unprotected items get in, whoever asks. -> number added
function M.enqueue(items)
    local added, known = 0, M.whereabouts()
    for _, item in ipairs(items) do
        if not queuedAt(item.guid) and not M.protection(item, known) and M.state(item) == "met" then
            queue[#queue + 1] = { guid = item.guid, itemID = item.itemID, link = item.link, name = item.name,
                texture = item.texture, quality = item.quality }
            added = added + 1
        end
    end
    return added
end

-- The queue is exactly the player's selection, in the order of the list; the item whose cast is running stays first.
-- Items that were not selected never get in, deselected ones leave. -> number of entries
function M.syncQueue(items, runningGuid)
    local wanted, order = {}, {}
    for _, item in ipairs(items) do wanted[item.guid] = item end
    local old = {}
    for _, entry in ipairs(queue) do old[entry.guid] = entry end
    M.clear()
    if runningGuid and wanted[runningGuid] then order[1] = wanted[runningGuid] end
    for _, item in ipairs(items) do
        if item.guid ~= runningGuid then order[#order + 1] = item end
    end
    local known = M.whereabouts()
    for _, item in ipairs(order) do
        if old[item.guid] or (not M.protection(item, known) and M.state(item) == "met") then
            queue[#queue + 1] = old[item.guid] or { guid = item.guid, itemID = item.itemID, link = item.link,
                name = item.name, texture = item.texture, quality = item.quality }
        end
    end
    return #queue
end

function M.remove(guid)
    local i = queuedAt(guid)
    if i then table.remove(queue, i) end
end

function M.removeLink(link)
    for i = #queue, 1, -1 do
        if queue[i].link == link then table.remove(queue, i) end
    end
end

function M.clear()
    for i = #queue, 1, -1 do queue[i] = nil end
end

function M.skip()
    if #queue > 1 then queue[#queue + 1] = table.remove(queue, 1) end
end

function M.purgeQueue()
    local db = M.db()
    for i = #queue, 1, -1 do
        local entry = queue[i]
        if db.items[entry.guid] or db.ids[entry.itemID] then table.remove(queue, i) end
    end
end

-- The bag item of a queue entry as it is right now, or nil and why it may not be disenchanted:
-- "protected", "unclear", "missing" (not in the bags, equipped or banked), "locked", "unfit".
function M.validate(entry, bags)
    local current
    bags = bags or M.bagItems()
    for _, item in ipairs(bags) do
        if item.guid == entry.guid then current = item end
    end
    local db = M.db()
    if db.items[entry.guid] or db.ids[entry.itemID] then return nil, "protected" end
    if not current then return nil, "missing" end
    local reason = M.protection(current, M.whereabouts(bags))
    if reason then return nil, reason == "unclear" and "unclear" or "protected" end
    if current.locked then return nil, "locked" end
    if M.state(current) ~= "met" then return nil, "unfit" end
    return current
end

-- Entries with their current state, identical items grouped, and the sums of the whole queue.
function M.queueView(running)
    local bags = M.bagItems()
    local groups, byKey = {}, {}
    local sum = { count = 0, vendor = 0, vendorUnknown = 0, de = 0, deUnknown = 0, upside = 0, upsideUnknown = 0 }
    for _, entry in ipairs(queue) do
        local item, why = M.validate(entry, bags)
        local shown = item and M.evaluate(item) or M.evaluate({ guid = entry.guid, itemID = entry.itemID,
            link = entry.link, name = entry.name, quality = entry.quality, texture = entry.texture })
        local status = running == entry.guid and "running" or why or "ready"
        local key = entry.link .. "|" .. status
        local group = byKey[key]
        if not group then
            group = { item = shown, status = status, count = 0, link = entry.link, guids = {} }
            byKey[key], groups[#groups + 1] = group, group
        end
        group.count = group.count + 1
        group.guids[#group.guids + 1] = entry.guid
        sum.count = sum.count + 1
        for _, field in ipairs({ "vendor", "de", "upside" }) do
            if shown[field] then sum[field] = sum[field] + shown[field]
            else sum[field .. "Unknown"] = sum[field .. "Unknown"] + 1 end
        end
    end
    return groups, sum
end

-- History -------------------------------------------------------------------------------

-- Loot is only taken as the result of a disenchant if it consists of enchanting materials alone.
function M.isDisenchantLoot(loot)
    if not loot or not next(loot) then return false end
    for itemID in pairs(loot) do
        local _, _, _, _, _, class, subclass = C_Item.GetItemInfoInstant(itemID)
        if class ~= ENCHANTING_GOODS_CLASS or subclass ~= ENCHANTING_GOODS then return false end
    end
    return true
end

-- What was known before the cast, kept for the history entry.
function M.snapshot(item)
    M.evaluate(item)
    local expected
    if item.materials then
        expected = {}
        for _, material in ipairs(item.materials.list) do
            if material.expected then expected[material.itemID] = material.expected end
        end
    end
    return { guid = item.guid, itemID = item.itemID, link = item.link, quality = item.quality,
        itemLevel = item.itemLevel, vendor = item.vendor, estimate = item.de, expected = expected }
end

-- A confirmed disenchant is booked when its cast has succeeded, with what was known before the cast; the loot is
-- added to the very same entry whenever it arrives. Missing prices never keep the entry from existing.
function M.recordSuccess(before)
    if not before then return end
    local entry = { at = time(), character = characterKey(), guid = before.guid, itemID = before.itemID,
        link = before.link, quality = before.quality, itemLevel = before.itemLevel, vendor = before.vendor,
        estimate = before.estimate, expected = before.expected, materials = {}, open = true }
    local history = M.db().history
    history[#history + 1] = entry
    while #history > M.HISTORY_LIMIT do table.remove(history, 1) end
    return entry
end

-- The loot of that disenchant: materials and amounts, and their value where every price is known.
function M.completeEntry(entry, loot)
    if not entry or not M.isDisenchantLoot(loot) then return false end
    local value, open = 0, false
    local materials = {}
    for itemID, quantity in pairs(loot) do
        materials[itemID] = quantity
        local ok, price = pcall(addon.GetMarketEstimate, itemID, quantity)
        local net = ok and price and addon.NetAuctionValue and addon.NetAuctionValue(price)
        if net then value = value + net else open = true end
    end
    entry.materials, entry.open = materials, nil
    entry.value = not open and value or nil
    return true
end

-- Both at once: a disenchant whose loot is known right away.
function M.record(before, loot)
    if not before or not M.isDisenchantLoot(loot) then return end
    local entry = M.recordSuccess(before)
    M.completeEntry(entry, loot)
    return entry
end

-- filter: character, days
function M.history(filter)
    local result = {}
    local since = filter and filter.days and time() - filter.days * 86400
    local history = M.db().history
    for i = #history, 1, -1 do
        local entry = history[i]
        if (not filter or not filter.character or entry.character == filter.character)
            and (not since or entry.at >= since) then
            result[#result + 1] = entry
        end
    end
    return result
end

function M.clearHistory(olderThanDays)
    local db = M.db()
    if not olderThanDays then db.history = {}; return end
    local since, kept = time() - olderThanDays * 86400, {}
    for _, entry in ipairs(db.history) do
        if entry.at >= since then kept[#kept + 1] = entry end
    end
    db.history = kept
end

function M.historyCharacters()
    local seen, list = {}, {}
    for _, entry in ipairs(M.db().history) do
        if entry.character and not seen[entry.character] then seen[entry.character], list[#list + 1] = true,
            entry.character end
    end
    table.sort(list)
    return list
end

-- Sums of history entries. Materials are things owned, not money earned: nothing here is booked as income.
function M.stats(entries)
    local result = { count = #entries, vendor = 0, vendorUnknown = 0, value = 0, valueUnknown = 0, surplus = 0,
        surplusCount = 0, materials = {}, expected = {}, compared = 0 }
    for _, entry in ipairs(entries) do
        if entry.vendor then result.vendor = result.vendor + entry.vendor
        else result.vendorUnknown = result.vendorUnknown + 1 end
        if entry.value then result.value = result.value + entry.value
        else result.valueUnknown = result.valueUnknown + 1 end
        if entry.value and entry.vendor then
            result.surplus, result.surplusCount = result.surplus + entry.value - entry.vendor, result.surplusCount + 1
        end
        for itemID, quantity in pairs(entry.materials or {}) do
            result.materials[itemID] = (result.materials[itemID] or 0) + quantity
        end
        -- expected against received only where an expectation was known before
        if entry.expected and not entry.open then
            result.compared = result.compared + 1
            for itemID, quantity in pairs(entry.expected) do
                local row = result.expected[itemID] or { expected = 0, received = 0 }
                row.expected, result.expected[itemID] = row.expected + quantity, row
            end
            for itemID, quantity in pairs(entry.materials or {}) do
                local row = result.expected[itemID] or { expected = 0, received = 0 }
                row.received, result.expected[itemID] = row.received + quantity, row
            end
        end
    end
    return result
end
