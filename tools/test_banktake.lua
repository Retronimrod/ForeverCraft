-- Tests for taking materials out of the opened bank (0.1.161). Containers and cursor behave
-- like the client's: split or pick up, then put down; counts change one tick later.
-- Usage: lua tools/test_banktake.lua   (from the repository root)
local fails = 0
local realPrint = print
local function check(label, got, want)
    if got ~= want then fails = fails + 1; realPrint(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else realPrint("ok   " .. label) end
end

local CLOTH, THREAD, DYE = 2589, 2320, 2605
local MAX = 20
local containers, cursor, queue, said, combat, bankOpen, refuse
local function stack(id, count) return { itemID = id, stackCount = count } end
local function world(bags, bank)
    containers = { [0] = { size = 4 }, [6] = { size = 10 } }
    for slot, s in pairs(bags) do containers[0][slot] = stack(s[1], s[2]) end
    for slot, s in pairs(bank) do containers[6][slot] = stack(s[1], s[2]) end
    cursor, queue, said, combat, bankOpen, refuse = nil, {}, {}, false, true, false
    ForeverCraftPurchases = {}
end
local function counted(bag, id)
    local total = 0
    for slot = 1, containers[bag].size do
        local s = containers[bag][slot]
        if s and s.itemID == id then total = total + s.stackCount end
    end
    return total
end

NUM_BAG_SLOTS = 0
Enum = { CraftingReagentType = { Basic = 1 }, BagIndex = {} }
bit = { band = function(a, b) return a == b and a or 0 end }
time = os.time
GetLocale = function() return "deDE" end
InCombatLockdown = function() return combat end
StaticPopupDialogs = {}
CreateFrame = nil
C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
local function run()
    local rounds = 0
    while #queue > 0 and rounds < 2000 do rounds = rounds + 1; table.remove(queue, 1)() end
end
C_Item = { GetItemCount = function(id) return counted(0, id) end, GetItemNameByID = function(id) return "Item " .. id end,
    GetItemMaxStackSizeByID = function() return MAX end, GetItemFamily = function() return 0 end,
    RequestLoadItemDataByID = function() end, GetItemInfoInstant = function(id) return id end }
C_Spell, C_TradeSkillUI = { GetSpellName = function() end }, {}
local function take(bag, slot, count)
    local s = containers[bag][slot]
    cursor = { itemID = s.itemID, stackCount = count, bag = bag, slot = slot }
    s.stackCount = s.stackCount - count
    if s.stackCount == 0 then containers[bag][slot] = nil end
end
C_Container = {
    GetContainerNumSlots = function(bag) return containers[bag] and containers[bag].size or 0 end,
    GetContainerItemInfo = function(bag, slot) return containers[bag] and containers[bag][slot] end,
    GetContainerNumFreeSlots = function() return 1, 0 end,
    SplitContainerItem = function(bag, slot, count) if not refuse then take(bag, slot, count) end end,
    PickupContainerItem = function(bag, slot)
        if refuse then return end
        if not cursor then take(bag, slot, containers[bag][slot].stackCount); return end
        local s = containers[bag][slot]
        if s then s.stackCount = s.stackCount + cursor.stackCount
        else containers[bag][slot] = stack(cursor.itemID, cursor.stackCount) end
        cursor = nil
    end,
}
GetCursorInfo = function() return cursor and "item" or nil end
ClearCursor = function() cursor = nil end

local addon = { strings = { enUS = {} } }
assert(loadfile("tools/lib_foundation.lua"))(addon)
addon.strings.deDE = {}
addon.GetText = function() return addon.strings.deDE end
local refreshed = 0
addon.RefreshPlanViews = function() refreshed = refreshed + 1 end
for _, name in ipairs({ "GuideLocales", "Materials", "Deliveries", "SideShopping", "BankTake" }) do
    assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon)
end
addon.GetLoadedItemName = function(id) return "Item " .. id end
addon.inventory = { isBankOpen = function() return bankOpen end, bankTabIDs = function() return { 6 } end,
    safe = function(fn) fn() end, currentKey = function() return "k" end }
local bankTake = addon.bankTake
print = function(line) said[#said + 1] = line end
local function heard(key, ...)
    local message = addon.strings.deDE[key]
    if select("#", ...) > 0 then message = message:format(...) end
    for _, line in ipairs(said) do if line:find(message, 1, true) then return true end end
    return false
end
local function plan(items, other)
    ForeverCraftShopping = { [1] = { items = items, perCraft = items, target = 1, done = 0, professionID = 197 } }
    if other then ForeverCraftShopping[2] = { items = other, perCraft = other, target = 1, done = 0, professionID = 165 } end
end

-- 20 needed, 5 in the bags, 40 in the bank: take 15
world({ { CLOTH, 5 } }, { { CLOTH, 20 }, { CLOTH, 20 } })
plan({ [CLOTH] = 20 })
local summary = bankTake.summary()
check("only what is missing", summary.total, 15)
check("covered completely", summary.covered, 1)
check("nothing left to get", summary.rest, 0)
check("nothing moves by itself", counted(0, CLOTH), 5)
bankTake.start(summary.amounts); run()
check("bags afterwards", counted(0, CLOTH), 20)
check("a part of a stack, not the whole one", counted(6, CLOTH), 25)
check("need is gone, nothing counted twice", bankTake.summary().total + bankTake.summary().rest, 0)
check("cursor is empty", cursor, nil)
check("views refreshed", refreshed > 0, true)
check("reported", heard("bankTakeDone", 15), true)

-- several stacks, shared by two professions, partly available
world({}, { { CLOTH, 7 }, { CLOTH, 4 }, { CLOTH, 9 }, { THREAD, 3 } })
plan({ [CLOTH] = 12, [THREAD] = 5 }, { [CLOTH] = 6, [DYE] = 2 })
summary = bankTake.summary()
check("shared material added up", summary.amounts[CLOTH], 18)
check("partly available", summary.amounts[THREAD], 3)
check("positions", summary.positions, 3)
check("covered", summary.covered, 1)
check("rest to get", summary.rest, 4)
bankTake.start(summary.amounts); run()
check("several stacks", counted(0, CLOTH), 18)
check("bank keeps the surplus", counted(6, CLOTH), 2)
check("partial material", counted(0, THREAD), 3)

-- single material
world({}, { { CLOTH, 20 }, { THREAD, 20 } })
plan({ [CLOTH] = 3, [THREAD] = 3 })
bankTake.start({ [THREAD] = 3 }); run()
check("single: only that one", counted(0, THREAD) .. "/" .. counted(0, CLOTH), "3/0")

-- no room: one empty slot, two materials
world({ { 1, 1 }, { 1, 1 }, { 1, 1 } }, { { CLOTH, 20 }, { THREAD, 20 } })
plan({ [CLOTH] = 3, [THREAD] = 3 })
bankTake.start(bankTake.summary().amounts); run()
check("what fits is taken", counted(0, THREAD) + counted(0, CLOTH), 3)
check("no room is said", heard("bankTakeNoSpace"), true)
check("the rest stays in the bank", counted(6, THREAD) + counted(6, CLOTH), 37)

-- a full bag with a started stack still takes pieces
world({ { CLOTH, 18 }, { 1, 1 }, { 1, 1 }, { 1, 1 } }, { { CLOTH, 20 } })
plan({ [CLOTH] = 25 })
bankTake.start(bankTake.summary().amounts); run()
check("started stack filled up", counted(0, CLOTH), 20)

-- a confirmed purchase that is still in the mail stays on the way
world({}, { { CLOTH, 20 } })
plan({ [CLOTH] = 30 })
addon.PurchaseConfirmed(CLOTH, 20); addon.PurchaseResult(true)
check("purchase on the way lowers the need", bankTake.summary().total, 10)
bankTake.start(bankTake.summary().amounts); run()
check("withdrawn pieces are no arrival", addon.InTransit(CLOTH), 20)
check("need covered once", bankTake.summary().rest, 0)

-- the client does not move anything
world({}, { { CLOTH, 20 } })
plan({ [CLOTH] = 3 })
refuse = true
bankTake.start({ [CLOTH] = 3 }); run()
check("refused: stopped", heard("bankTakeStopped"), true)
check("refused: nothing claimed", heard("bankTakeDone", 3), false)
check("refused: not stuck", bankTake.running(), false)

world({}, { { CLOTH, 20 } })
plan({ [CLOTH] = 3 })
cursor = { itemID = 9, stackCount = 1 }
check("occupied cursor: not started", bankTake.start({ [CLOTH] = 3 }), false)
check("the player's cursor item stays", cursor.itemID, 9)
cursor, combat = nil, true
check("not in combat", bankTake.start({ [CLOTH] = 3 }), false)
combat, bankOpen = false, false
check("bank closed", bankTake.start({ [CLOTH] = 3 }), false)
check("closed: nothing offered", bankTake.summary().total, 0)

-- bank closed between two transfers
world({}, { { CLOTH, 2 }, { CLOTH, 2 } })
plan({ [CLOTH] = 4 })
bankTake.start({ [CLOTH] = 4 })
bankOpen = false; run()
check("closed midway: stops", counted(0, CLOTH), 2)
check("closed midway: said", heard("bankTakeInterrupted"), true)

-- an active guide route that is not in the list counts once
world({}, { { CLOTH, 20 } })
plan({ [CLOTH] = 4 })
local route = { state = "active" }
addon.tracker = { db = function() return { [197] = route } end, evaluate = function() return {} end,
    remaining = function() return {} end }
addon.PlanRoute = function(copy) copy[5] = { items = { [CLOTH] = 6 }, perCraft = { [CLOTH] = 6 }, target = 1, done = 0,
    professionID = 197 } end
check("active route included", bankTake.summary().total, 10)
check("the list itself is untouched", ForeverCraftShopping[5], nil)
route.state = "paused"
check("paused route not", bankTake.summary().total, 4)

if fails > 0 then realPrint(fails .. " FAILED"); os.exit(1) end
realPrint("\nALL OK")
