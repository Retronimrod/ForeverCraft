-- Disenchant manager: eligibility, values, protection, queue, secure click, history, locales.
-- Synthetic items and prices; says nothing about the real client. Usage: lua tools/test_disenchant.lua
local fails = 0
clock = 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

local now = 1000000
time, date = function() return now end, os.date
NUM_BAG_SLOTS = 0
local items = { -- id = { name, quality, class, vendor, bind, level }
    [11] = { "Zauberrobe", 2, 4, 100, 2, 20 }, [12] = { "Axt", 3, 2, 300, 2, 40 }, [13] = { "Gebundener Ring", 2, 4, 50, 1, 20 },
    [14] = { "Unklar", 4, 4, 10, 2, 10 }, [15] = { "Zu schwer", 3, 4, 10, 2, 60 }, [16] = { "Angel", 2, 2, 10, 2, 1, 20 },
    [17] = { "Winzig", 2, 4, 1, 2, 1 }, [18] = { "Questteil", 2, 4, 1, 4, 20 },
    [90] = { "Staub", 1, 7, 1, 0, 1, 12 }, [91] = { "Tuch", 1, 7, 1, 0, 1, 5 },
}
local function link(id, suffix) return "|Hitem:" .. id .. (suffix or "") .. "|h[" .. items[id][1] .. "]|h" end
local function idOf(value) return type(value) == "number" and value or tonumber(value:match("item:(%d+)")) end
local bags = {}
local function put(slot, id, guid, bound, suffix)
    bags[slot] = id and { itemID = id, hyperlink = link(id, suffix), quality = items[id][2], stackCount = 1,
        isBound = bound, guid = guid } or nil
end
local questSlots = {}
C_Container = { GetContainerNumSlots = function() return 20 end, GetContainerItemInfo = function(_, slot) return bags[slot] end,
    GetContainerItemQuestInfo = function(_, slot) return { isQuestItem = questSlots[slot] or false } end }
-- the client's table by class, quality and item level band, as Auctionator ships it for WoW Forever
local function bands() return { [2] = { [2] = { { 5, 200, 100, 1, 90 } }, [3] = { { 11, 280, 100, 1, 90 } } },
    [4] = { [2] = { { 5, 200, 100, 1, 90 } }, [3] = { { 11, 280, 100, 1, 90 } }, [4] = { { 40, 900, 100, 1, 90 } } } } end
Auctionator = { Constants = { DisenchantingProbability = bands() } }
local itemLevels = { [17] = 3 }
ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
C_Item = {
    GetItemGUID = function(place) return place.slot and bags[place.slot] and bags[place.slot].guid end,
    GetDetailedItemLevelInfo = function(value) local id = idOf(value); return itemLevels[id] or items[id][6] + 5 end,
    GetItemInfoInstant = function(value) local id = idOf(value); local i = items[id]
        return id, "", "", "", 1, i[3], i[7] or 0 end,
    GetItemInfo = function(value) local id = idOf(value); local i = items[id]
        return i[1], link(id), i[2], i[6] + 5, i[6], "", "", 1, "", 1, i[4], i[3], i[7] or 0, i[5] end,
    GetItemCount = function() return 0 end,
}
local spellKnown, combat = true, false
C_SpellBook = { IsSpellKnown = function() return spellKnown end }
InCombatLockdown = function() return combat end

local addon = { strings = { enUS = {}, deDE = {} } }
assert(loadfile("tools/lib_foundation.lua"))(addon)
local function load(name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end
load("DisenchantLocales")
load("DisenchantModel")
local M = addon.disenchant

-- the client's tooltip says nothing in WoW Forever: only an explicit entry here makes it speak
local states, skill = {}, 150
addon.EnchantingSkill = function() return spellKnown and skill or nil end
addon.DisenchantSkillState = function(id) return states[id] or "unknown" end
local market = { [11] = 200, [12] = 100, [13] = 9999, [90] = 500 }
local priceState = {}
addon.GetMarketEstimate = function(id, n) return market[id] and market[id] * n end
addon.NetAuctionValue = function(v) return v and math.floor(v * 0.95) end
addon.PriceState = function(id) return priceState[id] or "current" end
local deValue = { [11] = 475, [12] = 200, [13] = 475 }
addon.EvaluateItem = function(value)
    local id = idOf(value)
    return { vendorGross = items[id][4], tradeable = items[id][5] ~= 1, auctionNet = addon.NetAuctionValue(market[id]),
        disenchantNet = deValue[id], disenchant = deValue[id] and { confident = true } or nil }
end
addon.GetDisenchantMaterials = function() return { source = "auctionator", list = { { itemID = 90, chance = 100, min = 1, max = 1, expected = 1 } } } end
local logged = 0
addon.RecordDisenchantResult = function() logged = logged + 1 end
local bank = {}
addon.inventory = { currentKey = function() return "Forever-A" end,
    db = function() return { characters = { ["Forever-A"] = { bank = { at = now, tabs = { { items = bank } } } } } } end }

put(1, 11, "g-robe"); put(2, 12, "g-axe"); put(3, 13, "g-ring", true); put(4, 14, "g-unclear"); put(5, 15, "g-heavy")
put(6, 16, "g-rod"); put(7, 11, "g-robe2", false, ":999"); put(9, 17, "g-tiny"); put(11, 18, "g-quest")
questSlots[11] = true

local scan = M.scan()
local function names(list) local t = {} for _, i in ipairs(list) do t[#t + 1] = i.guid end table.sort(t) return table.concat(t, ",") end
check("only confirmed disenchantable gear is listed", names(scan.items), "g-axe,g-ring,g-robe,g-robe2")
check("unconfirmed items are kept apart", names(scan.unclear), "g-tiny,g-unclear")
local byGuid = {} for _, i in ipairs(scan.items) do byGuid[i.guid] = i end
check("quality comes from the item", byGuid["g-axe"].quality, 3)
check("confirmed by the client's table, not by a tooltip line", byGuid["g-robe"].basis, "table")
check("vendor value", byGuid["g-robe"].vendor, 100)
check("auction value after the cut", byGuid["g-robe"].auction, 190)
check("disenchant value", byGuid["g-robe"].de, 475)
check("surplus over the vendor", byGuid["g-robe"].upside, 375)
check("soulbound: no auction", byGuid["g-ring"].auctionAllowed, false)
check("soulbound: no auction value", byGuid["g-ring"].auction, nil)
check("disenchanting recommended", byGuid["g-robe"].advice, "disenchant")
check("vendor recommended", byGuid["g-axe"].advice, "vendor")
priceState[90] = "stale"
check("stale material price: no recommendation", M.evaluate(byGuid["g-robe"]).advice, nil)
check("and it is marked", byGuid["g-robe"].deState, "stale")
priceState[90] = nil
M.evaluate(byGuid["g-robe"])
check("alphabetical by default", M.sort(scan.items, "name")[1].guid, "g-axe")
check("by disenchant value, highest first", M.sort(scan.items, "de", true)[3].guid ~= "g-axe", true)
check("unknown values last", M.sort(scan.items, "auction", true)[#scan.items].guid, "g-ring")
check("search", #M.filter(scan.items, { search = "zauber" }), 2)
check("only soulbound", names(M.filter(scan.items, { binding = "bound" })), "g-ring")
check("minimum surplus", names(M.filter(scan.items, { minUpside = 400 })), "g-ring")
check("by quality and class", names(M.filter(scan.items, { quality = 3, class = 2 })), "g-axe")
spellKnown = false
check("without the spell nothing is listed", #M.scan().items, 0)
spellKnown = true

-- detection (0.1.176): class, quality and item level, the client and Auctionator speak against it -------------
local function stateOf(slot) local item = M.read(0, slot); return M.state(item), item end
check("a green of level 25 with skill 150 and a silent tooltip", stateOf(1), "met")
check("a blue weapon", stateOf(2), "met")
check("an epic is not in the table: unconfirmed", stateOf(4), "unknown")
check("an item level below the first band: unconfirmed", stateOf(9), "unknown")
check("a quest item cannot be disenchanted", stateOf(11), "no")
check("too little skill for the item level", select(1, stateOf(5)), "low")
check("and the skill it asks", select(2, M.state(M.read(0, 5))), 225)
skill = 300
check("with skill 300 the same item is fine", stateOf(5), "met")
skill = 150
states[11] = "no"
check("the client saying no wins over the table", stateOf(1), "no")
states[11] = "low"
check("the client saying low wins as well", stateOf(1), "low")
states[11] = "met"
check("the client saying yes is the basis", select(3, M.state(M.read(0, 1))), "client")
states[11] = nil
Auctionator.Enchant = { DisenchantStatus = function() return { isDisenchantable = false } end }
check("Auctionator saying no wins", stateOf(1), "no")
Auctionator.Enchant = nil
Auctionator.Constants = nil
check("without Auctionator's table: the green band still holds", stateOf(1), "met")
check("without it an epic stays unconfirmed", stateOf(4), "unknown")
check("without it an item below the band stays unconfirmed", stateOf(9), "unknown")
Auctionator = { Constants = { DisenchantingProbability = bands() } }
itemLevels[12] = 285
check("above the table's reach: unconfirmed", stateOf(2), "unknown")
itemLevels[12] = nil
check("unconfirmed items cannot be queued", M.enqueue({ M.read(0, 4), M.read(0, 9), M.read(0, 11) }), 0)
check("a second-spec item stays out even though the table confirms it", (function()
    M.protect(M.read(0, 1), "item", { "secondspec" })
    local listed = false
    for _, item in ipairs(M.scan().items) do listed = listed or item.guid == "g-robe" end
    local queued = M.enqueue({ M.read(0, 1) })
    M.unprotect("item", "g-robe")
    return not listed and queued == 0
end)(), true)

-- queue and protection ------------------------------------------------------------------
check("queue takes confirmed items", M.enqueue(scan.items), 4)
check("unconfirmed items never get in", M.enqueue(scan.unclear), 0)
M.protect(byGuid["g-robe"], "item", { "secondspec" })
check("protecting a queued item removes it at once", M.queuedAt("g-robe"), nil)
check("the other copy with other properties stays", M.queuedAt("g-robe2") ~= nil, true)
check("protected items cannot be queued", M.enqueue({ byGuid["g-robe"] }), 0)
check("protected items leave the list", names(M.scan().items), "g-axe,g-ring,g-robe2")
check("recommended selection ignores protected", names(M.recommended(scan.items)), "g-ring,g-robe2")
bags[1], bags[10] = nil, bags[1]
check("moved to another slot: still protected", M.protection(M.read(0, 10)), "item")
bank[1] = { guid = "g-robe", id = 11 }; bags[10] = nil
check("in the bank: protection kept and traceable", M.protectedList()[1].record.where, "bank")
local saved = ForeverCraftDisenchant
load("DisenchantModel"); M = addon.disenchant
check("after a reload the protection is read from the saved table", ForeverCraftDisenchant == saved
    and M.db().items["g-robe"].categories.secondspec, true)
bank[1] = nil
put(8, 11, "g-new")
check("same link while the protected copy is nowhere: blocked", M.protection(M.read(0, 8)), "unclear")
check("and it cannot be queued", M.enqueue({ M.read(0, 8) }), 0)
M.unprotect("item", "g-robe")
check("only the explicit removal ends it", M.protection(M.read(0, 8)), nil)
M.protect(M.read(0, 8), "id")
check("protecting the item id covers every copy", M.protection(M.read(0, 7)), "id")
M.unprotect("id", 11)
local key = M.createCategory("  Twink ")
check("own category", M.categories()[9].name, "Twink")
M.protect(M.read(0, 7), "item", { key, "raid" })
M.renameCategory(key, "Zweit")
check("renamed", M.db().custom[key], "Zweit")
M.deleteCategory(key)
check("deleting a category keeps the protection", M.db().items["g-robe2"] ~= nil and M.db().items["g-robe2"].categories.raid, true)
check("filter by category", #M.filterProtected(M.protectedList(), "", "raid"), 1)
M.unprotect("item", "g-robe2")

-- validation before the click -------------------------------------------------------------
M.clear(); M.enqueue({ M.read(0, 2) })
check("ready item", M.validate(M.queue[1]).slot, 2)
bags[12], bags[2] = bags[2], nil
check("found again after moving", M.validate(M.queue[1]).slot, 12)
bags[12].isLocked = true
check("locked", select(2, M.validate(M.queue[1])), "locked")
bags[12].isLocked = nil
states[12] = "low"
check("skill no longer enough", select(2, M.validate(M.queue[1])), "unfit")
states[12] = nil
local held = bags[12]; bags[12] = nil
check("gone", select(2, M.validate(M.queue[1])), "missing")
bags[12] = held
local groups, sum = M.queueView()
check("queue sums", sum.count == 1 and sum.vendor == 300 and sum.de == 200 and sum.upside == -100, true)
M.skip(); M.remove("g-axe")
check("removed", #M.queue, 0)

-- secure click and confirmed results ------------------------------------------------------
local events, attributes, timers = nil, {}, {}
clock = 100
CreateFrame = function(_, name)
    local frame = { scripts = {}, attr = {} }
    return setmetatable(frame, { __index = function(_, method)
        if method == "SetScript" then return function(_, script, fn) frame.scripts[script] = fn; if script == "OnEvent" then events = fn end end end
        if method == "SetAttribute" then return function(_, k, v) frame.attr[k] = v end end
        return function() end
    end })
end
SlashCmdList, GetTime = {}, function() return clock end
RegisterStateDriver, wipe = function() end, function(t) for k in pairs(t) do t[k] = nil end end
C_Spell = { GetSpellName = function() return "Entzaubern" end, GetSpellTexture = function() return 1 end }
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
UnitCastingInfo, SpellIsTargeting = function() end, function() return false end
local loot = {}
GetNumLootItems = function() return #loot end
GetLootSlotInfo = function(i) return "", "", loot[i][2] end
GetLootSlotLink = function(i) return link(loot[i][1]) end
addon.RegisterSecureControl = function() end
addon.GetText = function() return addon.strings.deDE end
ForeverCraftDB = {}
load("Disenchant")
local control = addon.disenchantControl
local button = control.secureButton("x", nil, function() return true end)
local function click() button.scripts.PreClick(button, "LeftButton", false) end
M.clear(); M.enqueue({ M.read(0, 12) })
combat = true; click()
check("nothing in combat", control.pending, nil)
combat = false
M.protect(M.read(0, 12), "item")
check("protection empties the queue before any click", #M.queue, 0)
M.unprotect("item", "g-axe"); M.enqueue({ M.read(0, 12) })
click()
check("a click targets exactly the checked slot", button.attr.type == "spell" and button.attr["target-slot"], 12)
click()
check("no second action while one runs", button.attr.type, nil)
events(nil, "UNIT_SPELLCAST_INTERRUPTED", "player", "c", 13262)
check("interrupted: nothing recorded, item stays queued", control.pending == nil and #M.queue == 1 and #M.db().history, 0)
click()
events(nil, "UNIT_SPELLCAST_SUCCEEDED", "player", "c", 13262)
check("cast over: the item counts as done at once, the bags need not have changed", control.pending == nil
    and control.isConsumed("g-axe") and #M.queue, 0)
loot = { { 91, 3 } }
events(nil, "LOOT_OPENED")
check("success is booked at once; other loot is no result", #M.db().history == 1 and M.db().history[1].open
    and next(M.db().history[1].materials) == nil, true)
loot = { { 90, 2 } }
events(nil, "LOOT_OPENED")
bags[12] = nil
events(nil, "BAG_UPDATE_DELAYED")
local entry = M.db().history[1]
check("recorded once, with the received materials", entry and entry.materials[90], 2)
check("with vendor value and estimate from before", entry and entry.vendor == 300 and entry.estimate == 200, true)
check("material value after the cut", entry and entry.value, 950)
check("queue entry is gone", #M.queue, 0)
events(nil, "BAG_UPDATE_DELAYED")
check("never twice", #M.db().history == 1 and logged, 1)
local stats = M.stats(M.history({ days = 7 }))
check("statistics", stats.count == 1 and stats.surplus == 650 and stats.expected[90].received, 2)
check("filter by character", #M.history({ character = "Forever-B" }), 0)
check("no finance entry is made", ForeverCraftFinance, nil)
for _ = 1, M.HISTORY_LIMIT + 5 do M.record({ itemID = 12 }, { [90] = 1 }) end
check("history is limited", #M.db().history, M.HISTORY_LIMIT)
now = now + 40 * 86400
M.clearHistory(30)
check("old entries can be removed", #M.db().history, 0)

-- the selection is the queue: three items, one click each, nothing is chained or remembered ------------------------
do
    for k in pairs(bags) do bags[k] = nil end
    M.clear(); control.pending, control.session, control.awaiting, control.cancelled = nil, nil, {}, nil
    put(1, 12, "s-1", false, ":1"); put(2, 12, "s-2", false, ":2"); put(3, 11, "s-3", false, ":3")
    put(4, 11, "s-new", false, ":4")        -- a bag item that appears later: not selected, never touched
    local function chosen() local list = {} for slot = 1, 3 do list[#list + 1] = M.read(0, slot) end return list end
    local function post() button.scripts.PostClick(button) end
    local function cast() events(nil, "UNIT_SPELLCAST_START", "player", "c", 13262) clock = clock + 3
        events(nil, "UNIT_SPELLCAST_SUCCEEDED", "player", "c", 13262) end
    check("the queue is the selection", M.syncQueue(chosen(), nil), 3)
    check("a new bag item does not join", M.queuedAt("s-new"), nil)
    local now_, of, open = control.progress()
    check("nothing runs yet: no progress shown", now_, nil)
    click()
    check("first click: the first selected item", button.attr["target-slot"] == 1 and control.pending.guid, "s-1")
    now_, of, open = control.progress()
    check("progress while running: item 1 of 3, 3 open", now_ == 1 and of == 3 and open == 3, true)
    post(); click()
    check("a fast second click does nothing", button.attr.type, nil)
    post()
    cast()
    check("cast over: free at once, the bags need not have changed", control.pending, nil)
    check("the finished copy is still in its slot but done", bags[1] ~= nil and control.isConsumed("s-1"), true)
    check("one of three done, the next one is on", #M.queue == 2 and M.queue[1].guid, "s-2")
    check("selecting again does not bring the finished copy back", control.sync(chosen(), M.bagItems()), 2)
    now_, of, open = control.progress()
    check("progress after the first: item 2 of 3, 2 open", now_ == 2 and of == 3 and open == 2, true)
    post()
    check("nothing is chained: no cast without the next click", button.attr.type, nil)
    clock = clock + 0.2
    bags[1] = nil
    events(nil, "BAG_UPDATE_DELAYED")
    control.sync(chosen(), M.bagItems())
    check("once out of the bags the finished copy is forgotten", control.isConsumed("s-1"), false)
    loot = { { 90, 2 } }
    events(nil, "LOOT_OPENED")
    check("loot that arrives after the release is attached to its cast", M.db().history[#M.db().history].materials[90], 2)
    local at = control.timings[#control.timings]
    check("the steps are timed", (at.click and at.started and at.succeeded and at.gone and at.released and at.next)
        ~= nil, true)
    check("release is in the same instant as the cast end", at.released - at.succeeded, 0)
    check("the item was used up a little later", math.abs(at.gone - at.succeeded - 0.2) < 1e-9, true)
    check("the signal that ended it is kept", at.signal, "event")
    -- second item: the cast is cancelled, no success counted, the item is still next
    click()
    check("second click: the second item", control.pending.guid, "s-2")
    events(nil, "UNIT_SPELLCAST_INTERRUPTED", "player", "c", 13262)
    check("cancelled cast: free again, nothing recorded", control.pending == nil and #M.queue == 2
        and control.session.done, 1)
    check("and it says so", control.cancelled ~= nil, true)
    post()
    -- moved: found in its new slot, exactly that copy is targeted
    bags[5], bags[2] = bags[2], nil
    click()
    check("moved item: its slot now", button.attr["target-slot"], 5)
    events(nil, "UNIT_SPELLCAST_FAILED", "player", "c", 13262)
    post()
    -- replaced: another copy in the slot is never disenchanted
    bags[5] = nil; put(5, 12, "s-other", false, ":9")
    click()
    check("replaced item: nothing is cast", button.attr.type == nil and control.pending == nil, true)
    check("the vanished entry is gone from the queue", M.queuedAt("s-2"), nil)
    check("the replacement never joined", M.queuedAt("s-other"), nil)
    -- protected in the meantime
    M.protect(M.read(0, 3), "item", { "mainspec" })
    check("protection removes the selected item", M.queuedAt("s-3"), nil)
    click()
    check("nothing left to cast", button.attr.type == nil and control.pending == nil and #M.queue, 0)
    control.refresh()
    check("the session ends with the last item", control.session == nil and control.finishedCount, 1)
    -- a cast the server never started frees the button after a short wait
    M.unprotect("item", "s-3")
    M.syncQueue({ M.read(0, 3) }, nil)
    click()
    local before = #timers
    check("pending after the click", control.pending ~= nil, true)
    clock = clock + 2
    timers[before - 1]()
    check("never started: free again after the short wait", control.pending, nil)
    events(nil, "UNIT_SPELLCAST_START", "player", "c", 13262)
    -- /fcdetime lists the measurements
    local lines = {}
    local keptPrint = print
    print = function(text) lines[#lines + 1] = text end
    SlashCmdList["FCDETIME"]()
    print = keptPrint
    check("/fcdetime prints a line per measured attempt", #lines >= 1 and lines[1]:find("released", 1, true) ~= nil, true)
end

-- the wait after the first disenchant (0.1.186): whichever signal comes, the button is free in the same step -------------
do
    for k in pairs(bags) do bags[k] = nil end
    M.clear(); control.pending, control.session, control.awaiting, control.cancelled = nil, nil, {}, nil
    for guid in pairs(control.consumed) do control.consumed[guid] = nil end
    put(1, 12, "w-1", false, ":11"); put(2, 12, "w-2", false, ":12"); put(3, 12, "w-3", false, ":13")
    local function chosen() local list = {} for slot = 1, 3 do list[#list + 1] = M.read(0, slot) end return list end
    local function post() button.scripts.PostClick(button) end
    -- 1. the cast event never comes, but the enchanting loot of the started cast proves it
    M.syncQueue(chosen(), nil)
    click(); events(nil, "UNIT_SPELLCAST_START", "player", "c", 13262)
    check("1: running", control.openCondition(), "cast running")
    loot = { { 90, 1 } }
    events(nil, "LOOT_OPENED")
    check("1: the loot of a started cast ends it", control.pending == nil and control.released.signal, "loot")
    check("1: next item identified at once", #M.queue == 2 and M.queue[1].guid, "w-2")
    check("1: and its result is recorded", M.db().history[#M.db().history].materials[90], 1)
    post()
    -- 2. neither event: the copy leaving its slot after the cast ends is enough
    bags[1] = nil
    M.syncQueue(chosen(), nil)
    click(); events(nil, "UNIT_SPELLCAST_START", "player", "c", 13262)
    check("2: still in its slot: nothing to settle", control.pending ~= nil, true)
    events(nil, "BAG_UPDATE_DELAYED")
    check("2: a move or an early change books nothing before the cast time", control.pending ~= nil, true)
    clock = clock + 3
    bags[2] = nil
    events(nil, "BAG_UPDATE_DELAYED")
    check("2: used up: done by the bags", control.pending == nil and control.released.signal, "bags")
    post()
    -- 3. a started cast with no event and the item still there: no result, free again after the cast time
    M.syncQueue(chosen(), nil)
    click(); events(nil, "UNIT_SPELLCAST_START", "player", "c", 13262)
    local timer = timers[#timers]
    timer()
    check("3: item still in its slot: not counted, free, item stays next", control.pending == nil
        and control.cancelled ~= nil and M.queue[1].guid, "w-3")
    post()
    -- 4. a started cast with no event, the item gone when the timer looks
    control.cancelled = nil
    click(); events(nil, "UNIT_SPELLCAST_START", "player", "c", 13262)
    timer = timers[#timers]
    bags[3] = nil
    timer()
    check("4: gone: done by the timer", control.pending == nil and control.released.signal, "timer")
    check("4: nothing left", #M.queue, 0)
    -- the open condition is named, the log can be switched on
    check("no open condition when idle", control.openCondition(), nil)
    LootFrame = { IsShown = function() return true end }
    check("a loot window that stays open is named", control.openCondition(), "loot window open")
    LootFrame = nil
    local lines = {}
    local keptPrint = print
    print = function(text) lines[#lines + 1] = text end
    SlashCmdList["FCDETIME"]("on")
    control.trace("probe")
    SlashCmdList["FCDETIME"]("off")
    print = keptPrint
    check("/fcdetime on prints the steps", table.concat(lines, "|"):find("probe", 1, true) ~= nil, true)
    control.tracing = false
end

-- the history over the whole way (0.1.188): two items, late loot, entries stay, reload keeps them --------------------------
do
    for k in pairs(bags) do bags[k] = nil end
    M.clear(); M.db().history = {}; logged = 0
    control.pending, control.session, control.awaiting, control.cancelled, control.lootAt = nil, nil, {}, nil, nil
    for guid in pairs(control.consumed) do control.consumed[guid] = nil end
    ForeverCraftDB.economyLogDisenchant = nil
    put(1, 12, "h-1", false, ":21"); put(2, 11, "h-2", false, ":22")
    local function chosen() local list = {} for slot = 1, 2 do list[#list + 1] = M.read(0, slot) end return list end
    local function post() button.scripts.PostClick(button) end
    local function cast() events(nil, "UNIT_SPELLCAST_START", "player", "c", 13262) clock = clock + 3
        events(nil, "UNIT_SPELLCAST_SUCCEEDED", "player", "c", 13262) end
    M.syncQueue(chosen(), nil)
    -- a click that is cancelled books nothing
    click(); events(nil, "UNIT_SPELLCAST_START", "player", "c", 13262)
    events(nil, "UNIT_SPELLCAST_INTERRUPTED", "player", "c", 13262); post()
    check("cancelled cast: no entry", #M.db().history, 0)
    -- a move books nothing either
    bags[5], bags[1] = bags[1], nil
    M.syncQueue(chosen(), nil)
    bags[1], bags[5] = bags[5], nil
    check("a move: no entry", #M.db().history, 0)
    M.syncQueue(chosen(), nil)
    -- first item
    click(); cast(); post()
    check("first cast: one entry at once", #M.db().history, 1)
    local first = M.db().history[1]
    check("with the character, the time and the original item", first.character == "Forever-A" and first.at == now
        and first.itemID == 12 and first.link:find("item:12", 1, true) ~= nil, true)
    check("and no materials yet", first.open == true and next(first.materials) == nil, true)
    -- second item right away, before the loot of the first has come
    click()
    check("the next click works without any wait", button.attr["target-slot"], 2)
    events(nil, "UNIT_SPELLCAST_START", "player", "c", 13262)
    loot = { { 90, 2 } }
    events(nil, "LOOT_READY")
    check("late loot of the first goes to the first entry", first.materials[90] == 2 and first.open == nil
        and control.pending ~= nil, true)
    clock = clock + 3
    events(nil, "UNIT_SPELLCAST_SUCCEEDED", "player", "c", 13262); post()
    check("second cast: a second entry", #M.db().history, 2)
    local second = M.db().history[2]
    check("it is the second item, still without loot", second.itemID == 11 and second.open == true, true)
    -- the loot of the second comes by chat only (the window gave nothing readable)
    clock = clock + 5
    LOOT_ITEM_SELF = "You receive loot: %s."
    LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
    events(nil, "CHAT_MSG_LOOT", "You receive loot: |cff1eff00|Hitem:90:0|h[Staub]|h|rx3.")
    timers[#timers]()
    check("the chat line completes the entry of the second", second.materials[90] == 3 and second.open == nil, true)
    check("each entry holds only its own materials", first.materials[90] == 2 and second.materials[90] == 3, true)
    check("two results in the economy log", logged, 2)
    -- prices missing: the line exists all the same
    addon.GetMarketEstimate = function() return nil end
    put(3, 12, "h-3", false, ":23")
    M.syncQueue({ M.read(0, 3) }, nil)
    click(); cast(); post()
    loot = { { 90, 1 } }
    events(nil, "LOOT_OPENED")
    local third = M.db().history[3]
    check("no price data: entry and materials are there, the value is not", third and third.materials[90] == 1
        and third.value == nil, true)
    addon.GetMarketEstimate = function(id, n) return market[id] and market[id] * n end
    -- shown by the statistics
    local stats = M.stats(M.history(nil))
    check("history count", stats.count, 3)
    check("materials by item", stats.materials[90] == 6, true)
    -- a reload keeps them
    local saved = ForeverCraftDisenchant
    load("DisenchantModel"); M = addon.disenchant
    check("after a reload all three entries are read from the saved table", #M.history({}) == 3
        and ForeverCraftDisenchant == saved, true)
    -- the log can be switched off
    ForeverCraftDB.economyLogDisenchant = false
    put(4, 12, "h-4", false, ":24")
    control.pending = nil
    M.syncQueue({ M.read(0, 4) }, nil)
    click(); cast(); post()
    check("with the log switched off nothing is booked", #M.db().history, 3)
    ForeverCraftDB.economyLogDisenchant = nil
end

-- every text exists in every catalog with the same placeholders
local function marks(value) local t = {} for m in value:gmatch("%%[sd]") do t[#t + 1] = m end return table.concat(t) end
load("DisenchantLocales")
local wrong = {}
local source = assert(io.open("ForeverCraft/DisenchantView.lua", "rb")):read("*a")
for used in source:gmatch('"(dm[%w_]+)"') do
    if not used:match("_$") and not addon.strings.enUS[used] then wrong[#wrong + 1] = used end
end
for locale, strings in pairs(addon.strings) do
    for k, v in pairs(addon.strings.enUS) do
        if not rawget(strings, k) and locale ~= "enGB" and locale ~= "esMX" then wrong[#wrong + 1] = locale .. " " .. k
        elseif strings[k] and marks(strings[k]) ~= marks(v) then wrong[#wrong + 1] = locale .. " " .. k .. " placeholders" end
    end
end
check("texts complete", table.concat(wrong, ", "), "")

-- a client without C_Item.GetItemGUID, or one that raises an error for a location, must not break the list
do
    local kept = C_Item.GetItemGUID
    C_Item.GetItemGUID = nil
    check("no GetItemGUID: nothing is identified, no error", select(2, pcall(M.guidAt, {})) == nil and pcall(M.bagItems), true)
    C_Item.GetItemGUID = function() error("bad location") end
    check("an error for a location is swallowed", pcall(M.bagItems), true)
    C_Item.GetItemGUID = kept
end

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("\nALL OK")
