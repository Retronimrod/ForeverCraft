-- Expected deliveries of bought materials (0.1.229 bugfix): a purchase that was recorded as "on the way" lowered the need
-- to buy for up to 30 days, also after the pieces had arrived and been used, or when they never came. MOCK ONLY.
-- Usage: lua tools/test_deliveries.lua   (from the repository root)
local fails, passes = 0, 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1 print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else passes = passes + 1 end
end

local CLOTH = 2589
local HOUR, DAY = 3600, 86400
local bags, queue, clock = {}, {}, 1800000000
time = function() return clock end
Enum = { CraftingReagentType = { Basic = 1 } }
C_Timer = { After = function(seconds, fn) queue[#queue + 1] = fn end }
local function run() local q = queue queue = {} for _, fn in ipairs(q) do fn() end end
C_Item = { GetItemCount = function(id) return bags[id] or 0 end, GetItemNameByID = function(id) return "Item " .. id end,
    RequestLoadItemDataByID = function() end, GetItemInfoInstant = function(id) return id end, GetItemInfo = function() end }
C_Spell, C_TradeSkillUI = { GetSpellName = function() end }, {}
InCombatLockdown = function() return false end
StaticPopupDialogs = {}
GetMoneyString = function(v) return v .. "c" end
GetLocale = function() return "enUS" end

local addon = { strings = { enUS = {} } }
assert(loadfile("tools/lib_foundation.lua"))(addon)
addon.GetText = function() return addon.strings.enUS end
local refreshed = 0
addon.RefreshPlanViews = function() refreshed = refreshed + 1 end
local function load(name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end
addon.ui = addon.ui or {}
for _, name in ipairs({ "GuideLocales", "PlanLocales", "DeliveryLocales", "Materials", "Deliveries" }) do load(name) end
local D = addon.deliveries
addon.GetLoadedItemName = function(id) return "Item " .. id end

local function plan(need) return { [1] = { items = { [CLOTH] = need }, perCraft = { [CLOTH] = need }, target = 1, done = 0, professionID = 197 } } end
ForeverCraftShopping = plan(100)
local function lacking()
    local _, sections = addon.GetShoppingLines(ForeverCraftShopping)
    local section = sections[1]
    return section and section.quantities[1] or 0
end
local function fresh(spec)
    ForeverCraftPurchases = spec
    bags = {}
    queue = {}
    ForeverCraftShopping = plan(100)
end
local function buy(quantity, ownedBefore)
    -- what SideShopping does when the dialog was confirmed and the success event arrives
    D.purchase(CLOTH, quantity, ownedBefore or bags[CLOTH] or 0)
end

-- mailbox mock ---------------------------------------------------------------------------------------------------
local mails, total = {}, nil
GetInboxNumItems = function() return #mails, total or #mails end
GetInboxHeaderInfo = function(i) return nil, nil, "S", "x", 0, 0, 1, #(mails[i].items or {}) end
GetInboxItem = function(i, a) local it = mails[i].items[a] if it then return "n", it[1], "t", it[2] end end
local function pickup(id, n) -- the player takes pieces out of the mailbox: only then do deliveries reach the bags
    D.onEvent("MAIL_SHOW") bags[id] = (bags[id] or 0) + n D.onEvent("BAG_UPDATE_DELAYED") run() D.onEvent("MAIL_CLOSED")
end
local function readMail() D.onEvent("MAIL_SHOW") D.onEvent("MAIL_INBOX_UPDATE") D.onEvent("MAIL_CLOSED") end

-- A: stale delivery ----------------------------------------------------------------------------------------------------
fresh({ [CLOTH] = { count = 80, last = 20, at = clock - 3 * DAY } })
bags[CLOTH] = 20
check("A legacy entry from days ago: need stays 80", lacking(), 80)
check("A ... counts nothing", addon.InTransit(CLOTH), 0)
check("A ... kept only as a note", D.info(CLOTH).stale, 80)
fresh({ [CLOTH] = { v = 2, count = 80, last = 20, at = clock - 3 * DAY, inMail = 0 } })
bags[CLOTH] = 20
check("A current format, no confirmation: need 80", lacking(), 80)
-- an entry of 0.1.229 has a renewed timestamp whose real age is unknown: not trusted even when it looks young
fresh({ [CLOTH] = { count = 80, last = 20, at = clock - HOUR } })
bags[CLOTH] = 20
check("A young legacy entry is NOT trusted either", lacking(), 80)
check("A ... kept as a note", D.info(CLOTH).stale, 80)

-- B, C, D, E, F ---------------------------------------------------------------------------------------------------------
fresh({}) bags[CLOTH] = 20
buy(80)
check("B confirmed purchase of 80: need 0", lacking(), 0)
pickup(CLOTH, 80)
check("C picked up completely: need 0", lacking(), 0)
check("C ... nothing on the way", addon.InTransit(CLOTH), 0)
fresh({}) bags[CLOTH] = 0
buy(100)
pickup(CLOTH, 50)
check("D half picked up, rest confirmed: need 0", lacking(), 0)
check("D ... 50 still counted", addon.InTransit(CLOTH), 50)
fresh({}) bags[CLOTH] = 100
check("E stock 100, planned 100: need 0", lacking(), 0)
bags[CLOTH] = 40
check("E 60 used: need 60", lacking(), 60)
check("E ... nothing on the way", addon.InTransit(CLOTH), 0)
fresh({}) bags[CLOTH] = 20
check("F failed purchase (never recorded): need 80", lacking(), 80)
check("F ... a success event without a confirmation records nothing", D.purchase(CLOTH, 0, 20), false)
check("F ... nor a negative or fractional amount", D.purchase(CLOTH, -5, 20) or D.purchase(CLOTH, 2.5, 20), false)

-- several purchases, repeated events -----------------------------------------------------------------------------------
fresh({}) bags[CLOTH] = 20
buy(40) buy(40)
check("two purchases of the same material add up", addon.InTransit(CLOTH), 80)
check("... need 0", lacking(), 0)

-- consumption right after pickup (the stack is used up before anything looks) -----------------------------------------------------
fresh({}) bags[CLOTH] = 20
buy(80)
pickup(CLOTH, 80)                            -- the bag event looks at once
bags[CLOTH] = 30                             -- everything used but 10
check("arrival seen before the consumption", addon.InTransit(CLOTH), 0)
check("... need 70, not lowered by a phantom delivery", lacking(), 70)
-- without the early look the old logic kept 50 "on the way": the entry now is gone as soon as the bags show the gain
fresh({}) bags[CLOTH] = 20
buy(80)
pickup(CLOTH, 80)
check("a look finds the arrival", addon.InTransit(CLOTH), 0)

-- bank withdrawal is no delivery
fresh({}) bags[CLOTH] = 20
buy(80)
addon.ExpectFromBank(CLOTH, 30) bags[CLOTH] = 50
addon.ArrivedFromBank(CLOTH)
check("pieces from the bank do not count as arrived purchases", addon.InTransit(CLOTH), 80)

-- mailbox ------------------------------------------------------------------------------------------------------------------
fresh({}) bags[CLOTH] = 20
buy(80)
mails, total = { { items = { { CLOTH, 30 } } }, { items = { { CLOTH, 20 }, { 99, 5 } } } }, nil
readMail()
local info = D.info(CLOTH)
check("mailbox: several attachments of one item are summed", info.mail, 50)
check("mailbox: the rest is only expected", info.expected, 30)
check("mailbox: confirmation time kept", info.seen ~= nil, true)
clock = clock + 2 * HOUR
readMail()
info = D.info(CLOTH)
check("complete read later: only the confirmed part stays", info.mail + info.expected, 50)
mails = {}
readMail()
check("a complete EMPTY mailbox is a valid state: nothing left on the way", addon.InTransit(CLOTH), 0)
fresh({}) bags[CLOTH] = 20
buy(80)
mails, total = {}, 5
clock = clock + 3 * HOUR
readMail()
check("a PARTIAL read removes nothing", addon.InTransit(CLOTH), 80)
mails, total = { { items = { { CLOTH, 80 } } } }, 3
readMail()
check("a partial read can confirm", D.info(CLOTH).mail, 80)
fresh({}) bags[CLOTH] = 20
buy(80)
mails, total = {}, nil
readMail()
check("a complete empty read right after the purchase keeps it (delivery delay)", addon.InTransit(CLOTH), 80)
-- the mailbox is read, then the player takes everything
fresh({}) bags[CLOTH] = 20
buy(80)
mails = { { items = { { CLOTH, 80 } } } }
readMail()
pickup(CLOTH, 80) mails = {}
readMail()
check("taken from the mailbox: nothing on the way", addon.InTransit(CLOTH), 0)

-- expiry, relog, junk --------------------------------------------------------------------------------------------------------------
fresh({}) bags[CLOTH] = 20
buy(80)
clock = clock + 11 * HOUR
check("11 h after the purchase it still counts", addon.InTransit(CLOTH), 80)
clock = clock + 2 * HOUR
check("13 h later without a confirmation it does not", addon.InTransit(CLOTH), 0)
check("... need back to 80", lacking(), 80)
check("... noted as stale", D.info(CLOTH).stale, 80)
-- confirmed in the mailbox: counts although old (the mail exists), up to the 30 days of the mail
fresh({}) bags[CLOTH] = 20
buy(80)
mails = { { items = { { CLOTH, 80 } } } }
readMail()
clock = clock + 5 * DAY
check("confirmed mail still counts after days", addon.InTransit(CLOTH), 80)
clock = clock + 26 * DAY
check("... but not after the mail has expired", addon.InTransit(CLOTH), 0)
fresh({ [CLOTH] = { count = -5, last = 0, at = clock }, [1] = { count = 1e9, last = 0, at = clock }, [2] = "x",
    [3] = { count = 5, last = 0 }, [4] = { count = 5, last = 0, at = clock + 10 * DAY }, junk = true })
D.migrate()
check("junk entries are removed, nothing breaks", next(ForeverCraftPurchases, nil) ~= nil and ForeverCraftPurchases[CLOTH] == nil
    and ForeverCraftPurchases[1] == nil and ForeverCraftPurchases[2] == nil and ForeverCraftPurchases[3] == nil
    and ForeverCraftPurchases[4] == nil and ForeverCraftPurchases.junk == nil, true)
fresh({ [CLOTH] = { count = 80, last = 20, at = clock - 20 * DAY } })
bags[CLOTH] = 20
D.migrate()
check("relog with an old record: moved to the notes", ForeverCraftPurchases[CLOTH] == nil and ForeverCraftPurchases.stale[CLOTH].count == 80, true)
check("... still 80 to buy", lacking(), 80)

-- manual correction -------------------------------------------------------------------------------------------------------------------
fresh({}) bags[CLOTH] = 20
buy(80)
ForeverCraftFinance = nil
local materials, pieces = D.reset(CLOTH)
check("reset of one material: counts", materials .. "/" .. pieces, "1/80")
check("... need 80 again", lacking(), 80)
check("... bags untouched", bags[CLOTH], 20)
check("... the plan untouched", ForeverCraftShopping[1].items[CLOTH], 100)
check("... no finance data created", ForeverCraftFinance, nil)
check("... the views are told", refreshed > 0, true)
fresh({ [CLOTH] = { count = 80, last = 20, at = clock - 3 * DAY }, [5] = { v = 3, lots = { { n = 3, at = clock, m = 0 } }, last = 0 } })
bags[CLOTH] = 20
D.migrate()
local m, p = D.cleanStale()
check("clean up outdated: only the stale note", m .. "/" .. p, "1/80")
check("... a young entry stays", addon.InTransit(5), 3)
check("reset of everything", select(1, D.reset()), 1)

-- the numbers of one material for the tooltips and the report ----------------------------------------------------------------------------
fresh({}) bags[CLOTH] = 20
buy(80)
mails = { { items = { { CLOTH, 30 } } } }
readMail()
local rows = addon.GetMaterialRows(ForeverCraftShopping)
check("materials table: confirmed part", rows[1].mail, 30)
check("materials table: on the way in total", rows[1].transit, 80)
check("materials table: still to get", rows[1].missing, 0)
for _, name in ipairs({ "DeliveryDiag" }) do load(name) end
local report = addon.deliveryDiag.text()
check("report: states the item", report:find("item 2589", 1, true) ~= nil, true)
check("report: confirmed and expected", report:find("confirmed in the mailbox: 30; expected: 50", 1, true) ~= nil, true)
check("report: filter by item", addon.deliveryDiag.text(12345):find("no record for item 12345", 1, true) ~= nil, true)

-- dudex93 follow-up: named materials, merchant, timestamps, a multi-day session ------------------------------------
local DREAMFOIL, KINGSBLOOD, FADELEAF, VIAL, MAGEROYAL = 13463, 3356, 3818, 3371, 2450
local named = { DREAMFOIL, KINGSBLOOD, FADELEAF, VIAL, MAGEROYAL }
local function itemTotal() local sum = 0 for k, e in pairs(ForeverCraftPurchases) do
    if type(k) == "number" then sum = sum + e.count end end return sum end
local function staleTotal() local sum = 0 for _, e in pairs(ForeverCraftPurchases.stale) do sum = sum + e.count end return sum end

-- merchant purchases never reach the delivery record (the merchant path has no PurchaseConfirmed/Result)
fresh({})
bags[VIAL] = 20 -- bought at the vendor: straight in the bags
D.onEvent("BAG_UPDATE_DELAYED") run()
check("merchant: nothing recorded", itemTotal(), 0)
check("merchant: nothing on the way", addon.InTransit(VIAL), 0)

-- a purchase must not renew an old unconfirmed one
fresh({}) bags[DREAMFOIL] = 0
D.purchase(DREAMFOIL, 20, 0)
clock = clock + 5 * HOUR
D.purchase(DREAMFOIL, 10, 0)
check("renew: both parts count, each with its own time", addon.InTransit(DREAMFOIL), 30)
clock = clock + 8 * HOUR -- 13 h after the first purchase, 8 h after the second
check("renew: the old 20 expired at their OWN time, the new 10 still count", addon.InTransit(DREAMFOIL), 10)
check("renew: old part kept as a note", D.info(DREAMFOIL).stale, 20)
clock = clock + 5 * HOUR
check("renew: the last part expires 12 h after ITS purchase", addon.InTransit(DREAMFOIL), 0)
-- purchases within the grace time still add up (several pages of one order)
fresh({}) bags[KINGSBLOOD] = 0
D.purchase(KINGSBLOOD, 20, 0) clock = clock + 600 D.purchase(KINGSBLOOD, 20, 0)
check("two quick purchases add up", addon.InTransit(KINGSBLOOD), 40)
-- purchases at a fixed interval for 48 h, never picked up and never seen in the mailbox: the amount that counts is
-- bounded by what was bought in the last EXPECT hours, the record stays small, and everything ends up stale
for _, minutes in ipairs({ 5, 15, 30, 59, 60, 61 }) do
    for _, quantities in ipairs({ { 7 }, { 3, 11, 5, 20 } }) do
        fresh({}) bags[FADELEAF] = 0
        local step, bought, k, maxLots, maxCount, ok = minutes * 60, {}, 0, 0, 0, true
        for elapsed = 0, 48 * HOUR, step do
            local q = quantities[k % #quantities + 1] k = k + 1
            D.purchase(FADELEAF, q, 0)
            bought[#bought + 1] = { at = clock, q = q }
            local allowed = 0
            for _, p in ipairs(bought) do if clock - p.at <= D.EXPECT then allowed = allowed + p.q end end
            local counted = addon.InTransit(FADELEAF)
            if counted > allowed then ok = false end
            local e = ForeverCraftPurchases[FADELEAF]
            maxLots, maxCount = math.max(maxLots, e and #e.lots or 0), math.max(maxCount, counted)
            clock = clock + step
        end
        local label = ("every %d min, pattern %d"):format(minutes, #quantities)
        check(label .. ": never more than bought in the last 12 h", ok, true)
        check(label .. ": record stays small (lots <= 24)", maxLots <= 24, true)
        clock = clock + 13 * HOUR
        check(label .. ": 13 h after the last purchase nothing counts", addon.InTransit(FADELEAF), 0)
    end
end
-- partly collected: pickup takes confirmed pieces, the rest keeps its own times
fresh({}) bags[FADELEAF] = 0
D.purchase(FADELEAF, 40, 0) clock = clock + 20 * 60
D.purchase(FADELEAF, 30, 0) clock = clock + 20 * 60
mails = { { items = { { FADELEAF, 40 } } } } readMail()
pickup(FADELEAF, 40) mails = {} readMail()
check("partial pickup: 30 still expected (a complete read within the first hour keeps them)", addon.InTransit(FADELEAF), 30)
clock = clock + 13 * HOUR
check("partial pickup: and they expire 12 h after their purchase", addon.InTransit(FADELEAF), 0)

-- independent gains must not consume a delivery
fresh({}) bags[KINGSBLOOD] = 0
D.purchase(KINGSBLOOD, 40, 0)
bags[KINGSBLOOD] = 15 D.onEvent("BAG_UPDATE_DELAYED") run()  -- farmed
bags[KINGSBLOOD] = 25 D.onEvent("BAG_UPDATE_DELAYED") run()  -- bought at a vendor / traded / crafted
addon.ExpectFromBank(KINGSBLOOD, 10) bags[KINGSBLOOD] = 35 D.onEvent("BAG_UPDATE_DELAYED") run() addon.ArrivedFromBank(KINGSBLOOD)
check("independent gains leave the delivery alone", addon.InTransit(KINGSBLOOD), 40)
mails = { { items = { { KINGSBLOOD, 40 } } } } readMail()
bags[KINGSBLOOD] = 15 D.onEvent("BAG_UPDATE_DELAYED") run()  -- farmed pieces used up again
pickup(KINGSBLOOD, 40)
check("the pickup alone settles the delivery", addon.InTransit(KINGSBLOOD), 0)
-- a complete, empty mailbox right after a confirmed purchase does not remove a delivery that is still to come
fresh({}) bags[DREAMFOIL] = 0
D.purchase(DREAMFOIL, 20, 0) clock = clock + 5 * 60
mails = {} readMail()
check("empty mailbox 5 min after the purchase: still expected", addon.InTransit(DREAMFOIL), 20)
clock = clock + 2 * HOUR mails = {} readMail()
check("empty mailbox 2 h after the purchase: gone", addon.InTransit(DREAMFOIL), 0)
-- a purchase that is in the bags at once is not expected
fresh({}) bags[VIAL] = 5
bags[VIAL] = 25 -- appeared before the success event
D.purchase(VIAL, 20, 5)
check("purchase already in the bags: nothing expected", addon.InTransit(VIAL), 0)
-- migration of 0.1.229 data: renewed timestamps are no proof
fresh({ [DREAMFOIL] = { count = 400, last = 0, at = clock - 60 }, [KINGSBLOOD] = { count = 90, last = 3, at = clock - 5 * HOUR },
    [FADELEAF] = { count = 25, last = 0, at = clock - 30 * DAY }, [VIAL] = { count = -1, last = 0, at = clock }, junk = {} })
D.onEvent("PLAYER_LOGIN")
check("0.1.229 data: nothing counts after the migration", addon.InTransit(DREAMFOIL) + addon.InTransit(KINGSBLOOD) + addon.InTransit(FADELEAF), 0)
check("0.1.229 data: kept as notes only", D.info(DREAMFOIL).stale + D.info(KINGSBLOOD).stale, 490)
local snapshot = ForeverCraftPurchases.stale[DREAMFOIL].count
D.onEvent("PLAYER_LOGIN") D.onEvent("PLAYER_LOGIN")
check("repeated migration changes nothing", ForeverCraftPurchases.stale[DREAMFOIL].count == snapshot and itemTotal() == 0, true)

-- multi-day session: purchase, pickup, crafting, consumption, vendor visits, relogs --------------------------------
fresh({})
for _, id in ipairs(named) do bags[id] = 0 end
local peak = 0
for day = 1, 12 do
    for i, id in ipairs(named) do
        local qty = 20 + i
        if day % 4 ~= 0 then
            D.purchase(id, qty, bags[id])              -- AH purchase
            clock = clock + 40 * 60
            if i ~= 3 or day % 3 ~= 0 then             -- most pickups happen, some never do
                mails = { { items = { { id, qty } } } } readMail()
                pickup(id, qty)                        -- take the mail
                mails = {} readMail()
            end
        end
        bags[id] = bags[id] + 10 D.onEvent("BAG_UPDATE_DELAYED") run() -- vendor purchase (Crystal Vial, ...)
        bags[id] = math.max(0, bags[id] - 30)          -- crafting / consumption
        D.onEvent("BAG_UPDATE_DELAYED") run()
    end
    clock = clock + 22 * HOUR
    if day % 2 == 0 then D.onEvent("PLAYER_LOGIN") end -- relog
    peak = math.max(peak, itemTotal())
end
local pending = 0
for _, id in ipairs(named) do pending = pending + addon.InTransit(id) end
check("session: what counts as on the way is bounded", pending <= 5 * 30, true)
check("session: peak of the stored amount stays small", peak <= 5 * 60, true)
clock = clock + 2 * DAY
for _, id in ipairs(named) do addon.InTransit(id) end
check("session: after two quiet days nothing counts", itemTotal(), 0)
clock = clock + 31 * DAY
D.cleanStale()
check("session: old notes are dropped", staleTotal(), 0)

-- many faulty entries from several days are cleaned up in one go at the login
local junk = {}
for id = 1000, 1060 do junk[id] = { count = 40, last = 0, at = clock - (id % 7 + 1) * DAY } end
junk[2000] = { count = -5, last = 0, at = clock } junk[2001] = "x" junk[2002] = { count = 1e9, last = 0, at = clock }
junk.mail = {}
fresh(junk) D.onEvent("PLAYER_LOGIN")
local left = 0 for id = 1000, 1060 do left = left + addon.InTransit(id) end
check("login cleanup: no old legacy entry counts", left, 0)
check("login cleanup: nonsense is removed", ForeverCraftPurchases[2000] == nil and ForeverCraftPurchases[2001] == nil
    and ForeverCraftPurchases[2002] == nil, true)


print(fails == 0 and ("ALL OK (%d checks)  [mock, not an in-client test]"):format(passes) or ("%d FAILED, %d ok"):format(fails, passes))
if fails > 0 then os.exit(1) end
