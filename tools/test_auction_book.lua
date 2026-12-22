-- 0.1.226: "My auctions" model (AuctionBook.lua): rows, cost basis, profit, time left, market position, filters.
-- Mock only; figures from the Forever client (0.1.224/0.1.225 reports). Usage: lua tools/test_auction_book.lua
-- Mock only: the client calls are invented around those figures. Usage: lua tools/test_assets.lua
local fails = 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

local clock, queue = 100000, {}
time = function() return math.floor(clock) end
GetTime = function() return clock end
date = os.date
C_Timer = { After = function(delay, fn) queue[#queue + 1] = { at = clock + delay, fn = fn } end }
local function advance(seconds)
    local target = clock + seconds
    for _, entry in ipairs(queue) do if entry.at <= target then entry.fn() end end
    queue = {}
    clock = target
end

local frames = {}
local function newFrame()
    local frame = { scripts = {}, events = {} }
    setmetatable(frame, { __index = function(_, key)
        if key == "RegisterEvent" then return function(self, event) self.events[event] = true end end
        if key == "UnregisterEvent" then return function(self, event) self.events[event] = nil end end
        if key == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
        if key == "SetText" then return function(self, value) self.text = value end end
        if key:match("^Create") then return function() return newFrame() end end
        -- 0.1.229 harness adaptation: the shared finance kit measures its frames and texts, so the stubs answer with numbers
        if key == "GetWidth" or key == "GetStringWidth" then return function(self) return self.width or 100 end end
        if key == "GetHeight" or key == "GetStringHeight" then return function(self) return self.height or 20 end end
        if key == "SetWidth" then return function(self, v) self.width = v end end
        if key == "SetHeight" then return function(self, v) self.height = v end end
        if key == "IsShown" or key == "IsVisible" then return function() return true end end
        if key:match("^[A-Z]") then return function() end end
    end })
    frames[#frames + 1] = frame
    return frame
end
CreateFrame = newFrame
SlashCmdList = {}
UnitFactionGroup = function() return "Horde" end
UnitExists = function() return true end
GetRealmName = function() return "Forever" end
GetNormalizedRealmName = function() return "Forever" end
GetMoneyString = function(value) return value .. "c" end
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
UIParent = newFrame()
UIParent.GetWidth, UIParent.GetHeight = function() return 1920 end, function() return 1080 end
GetLocale = function() return "enUS" end
UnitName = function() return "Me" end
GetBuildInfo = function() return "1.60.1", "71427", "", 16001 end
hooksecurefunc = function() end
local money = 5000
GetMoney = function() return money end
local function fire(event, ...)
    for _, frame in ipairs(frames) do
        if frame.events[event] and frame.scripts.OnEvent then frame.scripts.OnEvent(frame, event, ...) end
    end
end

local addon = {}
assert(loadfile("tools/lib_foundation.lua"))(addon)
local function load(name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end
for _, name in ipairs({ "Locale", "ClientLocales", "CraftLocales", "GearLocales", "CollectionLocales", "GuideLocales",
    "PlanLocales", "ForeverDataLocales", "Prices", "Materials" }) do load(name) end
C_Item = { GetItemInfo = function() return nil end, GetItemInfoInstant = function(id) return id, "", "", "", 0, 7, 5 end,
    RequestLoadItemDataByID = function() end }
local character = "Me-Forever"
local characters = { ["Me-Forever"] = { name = "Me", bags = {} }, ["Twink-Forever"] = { name = "Twink", bags = {} } }
addon.inventory = { currentKey = function() return character end, onChange = function() end,
    db = function() return { characters = characters } end }
load("Economy")
load("Finance")
load("Assets")
load("PriceBook")
load("Costing")
load("CostCapture")
load("AuctionScan")
load("AuctionBook")
load("AuctionDiag")
addon.modules.init()
local assets, finance, prices = addon.assets, addon.finance, addon.prices

Enum = { AuctionStatus = { Active = 0, Sold = 1 }, AuctionHouseTimeLeftBand = { Short = 0, Medium = 1, Long = 2, VeryLong = 3 } }
AUCTION_SOLD_MAIL_SUBJECT, AUCTION_EXPIRED_MAIL_SUBJECT = "Auction successful: %s", "Auction expired: %s"

local function reset(db)
    ForeverCraftDB = db or { auctionCutPercent = 5 }
    ForeverCraftFinance, ForeverCraftPrices = nil, nil
    prices.invalidate()
    character = "Me-Forever"
    assets.setOpen(false, false)
end

-- own auctions ---------------------------------------------------------------------------------------------------
local owned, commodity = {}, { [7079] = true, [4625] = true, [14047] = true, [14048] = true, [14046] = false, [1414] = false }
C_AuctionHouse = {
    GetNumOwnedAuctions = function() return #owned end,
    GetOwnedAuctionInfo = function(index) return owned[index] end,
    GetItemKeyInfo = function(key)
        if commodity[key.itemID] == nil then return nil end
        return { isCommodity = commodity[key.itemID] }
    end,
    IsThrottledMessageSystemReady = function() return true end,
}
local function auction(id, itemID, quantity, buyout, extra)
    local a = { auctionID = id, itemKey = { itemID = itemID }, quantity = quantity, buyoutAmount = buyout,
        status = 0, timeLeftSeconds = 40000 }
    for k, v in pairs(extra or {}) do a[k] = v end
    return a
end
local function openAuctionHouse() fire("AUCTION_HOUSE_SHOW") assets.setOpen(true) end

-- helpers -------------------------------------------------------------------------------------------------------------
local market = function() return prices.marketKey() end
local function book(keys) return assets.book(keys or "Me-Forever", market(), time()) end
local function setup(list)
    reset()
    money = 5000
    owned = list
    openAuctionHouse()
    fire("OWNED_AUCTIONS_UPDATED")
end
-- a lot that is recorded after an auction was read counts as if it had existed before the posting: the reservations are
-- released and made again (a real purchase always comes first; the reservation itself is tested in test_costing.lua)
local function lot(itemID, quantity, unit, kind)
    local ok = assets.recordCostLot(itemID, quantity, unit, kind or "crafted")
    if ok then
        local c = addon.costing.root("Me-Forever")
        for _, reservation in pairs(c.res[market()] or {}) do
            addon.costing.restore("Me-Forever", reservation.itemID, reservation.parts)
        end
        c.res[market()] = {}
        fire("OWNED_AUCTIONS_UPDATED")
    end
    return ok
end

-- the two real auctions: 4 x 402 + 2615 ------------------------------------------------------------------------------------
setup({ auction(1, 7079, 4, 402), auction(2, 4625, 1, 2615) })
local b = book()
check("rows", #b.rows, 2)
check("gross 4223", b.gross, 4223)
check("fees 80 + 130", b.fee, 210)
check("net 4013", b.net, 4013)
check("quantity 5", b.quantity, 5)
local overview = assets.overview({ "Me-Forever" }, "best")
check("the list and the overview agree: net", b.net, overview.byId.auctionNet.value)
check("the list and the overview agree: gross", b.gross, overview.byId.auctionGross.value)
check("the list and the overview agree: fee", b.fee, overview.byId.auctionFee.value)
check("the list and the overview agree: count", b.active, overview.byId.auctionCount.value)
check("no cost known: unknown, not zero", b.rows[1].cost.kind, "unknown")
check("no profit invented", b.rows[1].profit, nil)
check("profit kind unknown", b.rows[1].profitKind, "unknown")
check("capital stays zero rows", b.costUnknown, 2)
check("no coverage for the profit", b.profitRows, 0)
check("the selling price is no cost", b.rows[2].cost.total, nil)

-- the worked example: 5 rune cloth bags, cost 30000 each, price 60000, 5 % --------------------------------------------------------
setup({ auction(1, 7050, 5, 60000) })
commodity[7050] = true
fire("OWNED_AUCTIONS_UPDATED")
check("lot recorded", lot(7050, 5, 30000), true)
b = book()
local r = b.rows[1]
check("capital 150000", r.cost.total, 150000)
check("gross 300000", r.gross, 300000)
check("fee 15000", r.fee, 15000)
check("net 285000", r.net, 285000)
check("profit 135000", r.profit, 135000)
check("return 90 %", r.roi, 90)
check("a real cost is a potential profit", r.profitKind, "potential")
check("cost kind crafted", r.cost.kind, "crafted")
check("the lowest price covering the cost", r.minimum ~= nil and r.minimum * 5 - math.floor(r.minimum * 5 * 0.05 + 1e-6) >= 150000, true)
check("... and one copper less does not", (r.minimum - 1) * 5 - math.floor((r.minimum - 1) * 5 * 0.05 + 1e-6) < 150000, true)
check("totals: profit", b.profit, 135000)
check("totals: return", b.roi, 90)
check("estimated cut: profit is only an estimate", (function()
    ForeverCraftDB.auctionCutPercent = nil
    local x = book().rows[1].profitKind
    ForeverCraftDB.auctionCutPercent = 5
    return x end)(), "estimated")

-- a recorded cost never moves with the market ------------------------------------------------------------------------------------
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 99999 end, GetAuctionAgeByItemID = function() return 0 end } } }
ForeverCraftDB.priceSeen = { [7050] = time() }
prices.invalidate()
check("a new market price leaves the recorded cost alone", book().rows[1].cost.total, 150000)
Auctionator = nil

-- estimates ------------------------------------------------------------------------------------------------------------------------
setup({ auction(1, 7079, 4, 402) })
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 300 end, GetAuctionAgeByItemID = function() return 0 end } } }
ForeverCraftDB.priceSeen = { [7079] = time() - 60 }
prices.invalidate()
r = book().rows[1]
check("replacement cost is a cost estimate", r.cost.kind, "replacement")
check("... per piece from the market", r.cost.unit, 300)
check("... flagged as an estimate", r.cost.estimate, true)
check("profit of an estimate is an estimate", r.profitKind, "estimated")
ForeverCraftDB.priceSeen = { [7079] = time() }
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 402 end, GetAuctionAgeByItemID = function() return 0 end } } }
prices.invalidate()
check("a market price equal to the own price may be the own listing: no cost", book().rows[1].cost.kind, "unknown")
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 300 end, GetAuctionAgeByItemID = function() return 3 end } } }
ForeverCraftDB.priceSeen = nil
prices.invalidate()
check("an outdated market price is no cost basis", book().rows[1].cost.kind, "unknown")
Auctionator = nil
-- calculated from the recipe
addon.recipeBook = { producing = function(itemID) if itemID == 7079 then return { 555 } end return {} end,
    materials = function(id) if id == 555 then return { [2589] = 4, [2592] = 2 }, 1, 1, false end end }
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return id == 2589 and 100 or id == 2592 and 50 or nil end,
    GetAuctionAgeByItemID = function() return 0 end } } }
ForeverCraftDB.priceSeen = { [2589] = time(), [2592] = time(), [7079] = time() }
assets.invalidateCosts() prices.invalidate()
r = book().rows[1]
check("calculated cost: 4 x 100 + 2 x 50", r.cost.unit, 500)
check("... kind calculated, an estimate", r.cost.kind .. tostring(r.cost.estimate), "calculatedtrue")
addon.recipeBook.materials = function() return { [2589] = 4, [9999] = 1 }, 1, 1, false end
assets.invalidateCosts() prices.invalidate()
check("a reagent without a price: no calculated cost", book().rows[1].cost.kind ~= "calculated", true)
addon.recipeBook = nil
Auctionator = nil

-- partly known cost: only the covered rows count -----------------------------------------------------------------------------------
setup({ auction(1, 7079, 4, 402), auction(2, 4625, 1, 2615), auction(3, 14046, 1, 9000) })
lot(7079, 4, 100, "purchase")
b = book()
check("known capital: 400", b.capital, 400)
check("1 known, 2 unknown", b.capitalKnown .. "/" .. b.costUnknown, "1/2")
check("profit only from the covered row", b.profit, (1608 - 80) - 400)
check("... with the net of that row only", b.profitNet, 1608 - 80)
check("coverage 1 of 3", b.profitRows .. "/" .. b.active, "1/3")
check("a purchase lot says purchase", b.rows[1].cost.kind, "purchase")

-- the same lot is never used twice; part of the pieces ----------------------------------------------------------------------------------------
setup({ auction(1, 7079, 3, 400), auction(2, 7079, 3, 410) })
lot(7079, 4, 100, "purchase")
b = book()
check("first auction fully covered", b.rows[1].cost.total, 300)
check("second one: 1 covered, the rest not estimable -> unknown", b.rows[2].cost.kind, "unknown")
check("no cost is counted twice", b.capital, 300)
-- partly covered with an estimate
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 50 end, GetAuctionAgeByItemID = function() return 0 end } } }
ForeverCraftDB.priceSeen = { [7079] = time() }
prices.invalidate()
b = book()
check("mixed: lot pieces plus estimated rest", b.rows[2].cost.kind, "mixed")
check("mixed is an estimate", b.rows[2].cost.estimate, true)
check("mixed total: 1 x 100 + 2 x 50", b.rows[2].cost.total, 200)
Auctionator = nil
-- partial sale: the cost follows the remaining quantity
setup({ auction(1, 7079, 10, 500) })
lot(7079, 10, 100, "crafted")
check("10 pieces cost 1000", book().rows[1].cost.total, 1000)
owned = { auction(1, 7079, 6, 500) }
fire("OWNED_AUCTIONS_UPDATED")
check("6 pieces left: cost 600", book().rows[1].cost.total, 600)
check("the sold 4 pieces used up their share of the lot, 6 stay reserved", addon.costing.reservation("Me-Forever", market(), 1).covered, 6)
check("a lot with a bad unit is refused", lot(7079, 1, -5), false)
check("a lot needs a purchase or crafted kind", assets.recordCostLot(7079, 1, 5, "guess"), false)

-- several auctions of one item stay apart -------------------------------------------------------------------------------------------------------
setup({ auction(1, 7079, 4, 402), auction(2, 7079, 4, 402), auction(3, 7079, 2, 450) })
b = book()
check("three rows for one item", #b.rows, 3)
check("distinct ids", b.rows[1].id ~= b.rows[2].id, true)

-- time left ---------------------------------------------------------------------------------------------------------------------------------------
for _, case in ipairs({ { 7 * 3600, "green" }, { 6 * 3600 + 1, "green" }, { 6 * 3600, "yellow" }, { 3601, "yellow" }, { 3600, "orange" },
    { 901, "orange" }, { 900, "red" }, { 1, "red" }, { 0, "grey" }, { -5, "grey" } }) do
    check("class at " .. case[1] .. " s", assets.timeClass(case[1]), case[2])
end
check("nil is grey", assets.timeClass(nil), "grey")
check("1d 12h", assets.formatLeft(36 * 3600), "1d 12h")
check("18h 24m", assets.formatLeft(18 * 3600 + 24 * 60), "18h 24m")
check("2h 15m", assets.formatLeft(2 * 3600 + 15 * 60 + 40), "2h 15m")
check("24m", assets.formatLeft(24 * 60 + 9), "24m")
check("4m 32s", assets.formatLeft(4 * 60 + 32), "4m 32s")
check("an approximate time shows no seconds", assets.formatLeft(4 * 60 + 32, true), "4m")
check("seconds only", assets.formatLeft(45), "45s")
setup({ auction(1, 7079, 4, 402, { timeLeftSeconds = 7200 }), auction(2, 4625, 1, 2615, { timeLeftSeconds = 40000 }),
    auction(3, 7079, 1, 400, { timeLeftSeconds = false, timeLeft = 0 }) })
b = book()
check("exact time", b.rows[1].accuracy, "exact")
check("band time", b.rows[3].accuracy, "band")
check("soon: 2 h or less", b.soon, 2)
check("time left is computed from the stored end", b.rows[1].left, 7200)
-- the clock runs while the house is closed and after a reload
fire("AUCTION_HOUSE_CLOSED")
advance(3600)
check("one hour later, house closed", book().rows[1].left, 3600)
check("... the colour follows", book().rows[1].timeClass, "orange")
advance(3600 + 1)
b = book()
check("the end passed: expired, not sold", b.rows[1].state, "expired")
check("... not an active asset any more", b.active, 1)
check("... not a sale", b.sold, 0)
check("... no value counted", b.gross, 2615)
check("... grey", b.rows[1].timeClass, "grey")
check("the overview agrees", assets.overview({ "Me-Forever" }, "best").byId.auctionGross.value, b.gross)
-- reload: the same saved variables, a new session
local saved = ForeverCraftFinance
assets.setOpen(false, false)
ForeverCraftFinance = saved
check("after a reload the time still runs", book().rows[2].left, 40000 - 7201)

-- statuses -----------------------------------------------------------------------------------------------------------------------------------------------------
setup({ auction(1, 7079, 4, 402), auction(2, 4625, 1, 2615), auction(3, 14046, 2, 900), auction(4, 7079, 2, nil), auction(5, 7079, 1, 402, { status = 1 }) })
b = book()
check("active", b.active, 2)
check("sold", b.sold, 1)
check("unconfirmed", b.unconfirmed, 1)
check("no buyout", b.noBuyout, 1)
assets.markCancelled(2)
check("cancelled leaves the active ones", book().active, 1)

-- filters and sorting ---------------------------------------------------------------------------------------------------------------------------------------------------
setup({ auction(1, 7079, 4, 402, { timeLeftSeconds = 600 }), auction(2, 4625, 1, 2615, { timeLeftSeconds = 40000 }), auction(3, 7050, 5, 60000, { timeLeftSeconds = 90000 }) })
commodity[7050] = true
fire("OWNED_AUCTIONS_UPDATED")
lot(7050, 5, 30000, "crafted")
lot(4625, 1, 5000, "purchase")
b = book()
check("filter all", #assets.filterRows(b.rows, { filter = "all" }), 3)
check("filter soon", #assets.filterRows(b.rows, { filter = "soon" }), 1)
check("filter profit", #assets.filterRows(b.rows, { filter = "profit" }), 1)
check("filter loss", #assets.filterRows(b.rows, { filter = "loss" }), 1)
check("filter unknown cost", #assets.filterRows(b.rows, { filter = "noCost" }), 1)
check("filter active", #assets.filterRows(b.rows, { filter = "active" }), 3)
C_Item.GetItemNameByID = function(id) return ({ [7079] = "Kugel des Wassers", [4625] = "Feuerblüte", [7050] = "Runenstofftasche" })[id] end
check("part of a word finds it", #assets.filterRows(b.rows, { text = "wasser" }), 1)
check("search is case insensitive", #assets.filterRows(b.rows, { text = "TASCHE" }), 1)
local sorted = assets.sortRows(assets.filterRows(b.rows, {}), "profit", true)
check("sorted by profit, highest first", sorted[1].itemID, 7050)
check("unknown profit last", sorted[3].itemID, 7079)
sorted = assets.sortRows(assets.filterRows(b.rows, {}), "profit", false)
check("unknown profit last also ascending", sorted[3].itemID, 7079)
sorted = assets.sortRows(assets.filterRows(b.rows, {}), "name", false)
check("by name", sorted[1].itemID, 4625)
sorted = assets.sortRows(assets.filterRows(b.rows, {}), "left", false)
check("by time left", sorted[1].itemID, 7079)
sorted = assets.sortRows(assets.filterRows(b.rows, {}), "gross", true)
check("by gross value", sorted[1].itemID, 7050)

-- market position ---------------------------------------------------------------------------------------------------------------------------------------------------------
setup({ auction(1, 7079, 4, 402) })
local function levels(rows, count)
    C_AuctionHouse.GetNumCommoditySearchResults = function() return count or #rows end
    C_AuctionHouse.GetCommoditySearchResultInfo = function(_, i)
        local row = rows[i]
        return { unitPrice = row[1], quantity = row[2], numOwnerItems = row[3], containsOwnerItem = (row[3] or 0) > 0 }
    end
    fire("COMMODITY_SEARCH_RESULTS_UPDATED", 7079)
end
levels({ { 402, 274, 4 }, { 410, 100, 0 } })
r = book().rows[1]
check("the client example: 274 at 402 with 4 own is a tie", r.position, "tie")
check("270 foreign pieces on the level", r.positionInfo.quantity, 270)
levels({ { 380, 50, 0 }, { 402, 274, 4 } })
check("a cheaper foreign offer: undercut", book().rows[1].position, "undercut")
check("deviation in copper", book().rows[1].positionInfo.difference, 22)
levels({ { 402, 4, 4 }, { 430, 20, 0 } })
check("only own pieces on the first level: the next one decides, we are cheapest", book().rows[1].position, "cheapest")
levels({ { 402, 4, 4 } })
check("only own offers at all: no foreign offers known", book().rows[1].position, "noForeign")
levels({ { 402, 1, 1 }, { 403, 1, 1 }, { 404, 1, 1 }, { 405, 1, 1 }, { 406, 1, 1 }, { 407, 1, 1 }, { 408, 1, 1 } })
check("more levels than read: incomplete", book().rows[1].position, "incomplete")
levels({ { 402, 8, nil } })
C_AuctionHouse.GetCommoditySearchResultInfo = function() return { unitPrice = 402, quantity = 8, containsOwnerItem = true } end
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 7079)
check("own share unknown: incomplete, never a guess", book().rows[1].position, "incomplete")
levels({ { 380, 50, 0 } })
advance(prices.FRESH.stale + 10)
fire("AUCTION_HOUSE_SHOW")
check("old market data: stale", book().rows[1].position, "stale")
-- without level data: the full scan only knows the cheapest price
setup({ auction(1, 7079, 4, 402) })
local scanMarket = prices.market(prices.marketKey(), true)
scanMarket.items[7079], scanMarket.seen[7079] = 300, time() - 60
prices.invalidate()
check("a lower price that cannot be ours: undercut (partial knowledge)", book().rows[1].position, "undercut")
scanMarket.items[7079] = 402
check("the same price: could be only ours -> unknown", book().rows[1].position, "unknown")
scanMarket.items[7079] = nil
check("no data: unknown", book().rows[1].position, "unknown")

-- deposits: paired with the new auction ----------------------------------------------------------------------------------------------------------------------------------------------
setup({})
assets.notePost(7079, 4, 402)
assets.noteDeposit(24)
owned = { auction(11, 7079, 4, 402) }
fire("OWNED_AUCTIONS_UPDATED")
b = book()
check("the deposit is known after pairing", b.rows[1].deposit, 24)
check("payout = net + deposit", b.rows[1].payout, 1608 - 80 + 24)
check("the deposit is no profit: profit unaffected", b.rows[1].profit, nil)
owned = { auction(11, 7079, 3, 402) }
fire("OWNED_AUCTIONS_UPDATED")
check("the deposit stays with the auction after a partial sale", book().rows[1].deposit, 24)
owned = { auction(12, 7079, 4, 402) }
fire("OWNED_AUCTIONS_UPDATED")
check("an auction without a posting has no deposit (never invented)", book().rows[1].deposit, nil)
check("deposit unknown counted", book().depositUnknown, 1)

-- pending: the delivered one does not hide the one on its way -----------------------------------------------------------------------------------------------------------------------------
reset()
money = 5000
owned = { auction(1, 7079, 5, 5000, { status = 1 }), auction(2, 7079, 10, 10000, { status = 1 }) }
openAuctionHouse()
fire("OWNED_AUCTIONS_UPDATED")
assets.setOpen(false)
local a = assets.auctions("Me-Forever", market(), time())
check("A and B are sold", a.sold, 2)
local netA, netB = 5000 - math.floor(5000 * 0.05), 10000 - math.floor(10000 * 0.05)
check("both pending before any delivery", assets.pending(a, assets.mail("Me-Forever"), nil).value, netA + netB)
advance(60)
-- A is delivered: its payout (net + deposit 40) lies in the mailbox
mails = { { subject = "Auction successful: A", money = netA + 40, items = 0,
    invoice = { "seller", "A", "Buyer", 5000, 5000, 40, 250, 0, 0, 0, 5 } } }
GetInboxNumItems = function() return #mails, #mails end
GetInboxHeaderInfo = function(i) local m = mails[i] return nil, nil, "S", m.subject, m.money, 0, 1, m.items end
GetInboxInvoiceInfo = function(i) if mails[i].invoice then return unpack(mails[i].invoice) end end
assets.setOpen(nil, true)
fire("MAIL_INBOX_UPDATE")
local p = assets.pending(a, assets.mail("Me-Forever"), nil)
check("B stays pending after A was delivered", p.value, netB - 40)
check("... marked as ambiguous (lower bound)", p.ambiguous, true)
local ov = assets.overview({ "Me-Forever" }, "best")
check("the overview shows the same pending value", ov.byId.pending.value, p.value)
check("... and the delivered money in the mailbox", ov.byId.mailSold.value, netA + 40)
check("nothing counted twice: pending + mailbox <= both sales plus deposit", ov.byId.pending.value + ov.byId.mailSold.value, netA + netB)
-- A is taken: still B only
assets.markTaken(1)
mails = {}
fire("MAIL_INBOX_UPDATE")
check("A taken: B still pending, A not again", assets.overview({ "Me-Forever" }, "best").byId.pending.value, netB - 40)
check("... its money is no mailbox money", assets.overview({ "Me-Forever" }, "best").byId.mailSold.value, 0)
-- a fresh read of the list replaces all of it
owned = { auction(2, 7079, 10, 10000, { status = 1 }) }
assets.setOpen(true)
fire("OWNED_AUCTIONS_UPDATED")
check("a newer list: B pending in full", assets.overview({ "Me-Forever" }, "best").byId.pending.value, netB)

-- empty and incomplete lists --------------------------------------------------------------------------------------------------------------------------------------------------------
setup({ auction(1, 7079, 4, 402) })
owned = {}
fire("OWNED_AUCTIONS_UPDATED")
local rows = assets.rows("Me-Forever", market(), time())
check("a complete empty list is a real empty list", #rows, 0)
check("never read: nil", assets.rows("Twink-Forever", market(), time()), nil)
check("book of a never read character is nil", (assets.book("Twink-Forever", market(), time())), nil)

-- markets and characters, many auctions ----------------------------------------------------------------------------------------------------------------------------------------------------
setup({ auction(1, 7079, 4, 402) })
character = "Twink-Forever"
owned = { auction(9, 4625, 1, 2615) }
fire("OWNED_AUCTIONS_UPDATED")
b = assets.book({ "Me-Forever", "Twink-Forever" }, market(), time())
check("two characters in one list", #b.rows, 2)
check("... totals add up", b.gross, 1608 + 2615)
check("rows know their character", b.rows[1].char ~= b.rows[2].char, true)
character = "Me-Forever"
UnitFactionGroup = function() return "Alliance" end
ForeverCraftPrices = nil prices.invalidate()
check("another market has its own list", assets.rows("Me-Forever", prices.marketKey(), time()), nil)
UnitFactionGroup = function() return "Horde" end
ForeverCraftPrices = nil prices.invalidate()
setup({})
local many = {}
for i = 1, 400 do many[i] = auction(i, 7079 + (i % 7), 1 + i % 5, 100 + i) end
for i = 7079, 7085 do commodity[i] = true end
owned = many
fire("OWNED_AUCTIONS_UPDATED")
local started = os.clock()
b = book()
check("400 auctions evaluated", #b.rows, 400)
check("... quickly", os.clock() - started < 1, true)

-- events while the house is open ------------------------------------------------------------------------------------------------------------------------------------------------------------
setup({ auction(1, 7079, 4, 402) })
advance(5)
local asked = 0
C_AuctionHouse.QueryOwnedAuctions = function() asked = asked + 1 end
fire("AUCTION_HOUSE_AUCTION_CREATED") fire("AUCTION_HOUSE_AUCTION_CREATED") fire("AUCTION_CANCELED", 1)
advance(3)
check("three events cause one request", asked, 1)
check("a cancelled auction leaves at once", book().active, 0)
owned = { auction(1, 7079, 4, 402), auction(2, 4625, 1, 2615) }
fire("OWNED_AUCTIONS_UPDATED")
check("a new auction appears with the next list", book().active, 2)
fire("AUCTION_HOUSE_CLOSED")
fire("AUCTION_CANCELED", 2)
advance(3)
check("no request with a closed auction house", asked, 1)

-- module off and on --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
local shown = 0
assets.onTick(function() shown = shown + 1 end)
assets.tick()
check("one shared timer reaches the views", shown, 1)
addon.modules.set("finance", false)
addon.modules.set("finance", true)
check("data survives the module switch", book() ~= nil, true)

-- the pane and the diagnosis section --------------------------------------------------------------------------------------------------------------------------------------------------------------
load("AuctionBookLocales")
-- 0.1.229 harness adaptation: the list is built from the shared finance kit (FinanceKit/Table/Blocks), so those files are loaded
-- here too, on the same stub frames; every assertion below is unchanged. Real widgets are covered by test_finance_geometry/pages.
addon.ui = addon.ui or setmetatable({}, { __index = function(_, key) if not key:match("^%u") then return function() return newFrame() end end end })
for _, name in ipairs({ "FinanceKit", "FinanceTable", "FinanceChart", "FinanceBlocks", "FinanceModel", "FinanceAuctionDetail" }) do load(name) end
load("FinanceAuctions")
addon.HideUnusedScrollbar = function() end
local function paneUi()
    return { panel = function() return newFrame() end, text = function() return newFrame() end,
        button = function() return newFrame() end, divider = function() return newFrame() end, sectionHeading = function() return newFrame() end }
end
local function newPane()
    local ledger = { dropdown = function() return newFrame() end }
    local colors = { gold = { 1, 0.8, 0 }, grey = { 0.6, 0.6, 0.6 }, white = { 1, 1, 1 }, green = { 0, 1, 0 },
        red = { 1, 0, 0 } }
    return addon.CreateAuctionsPane(newFrame(), { ui = paneUi(), colors = colors, ledger = ledger, state = {},
        refresh = function() end })
end
setup({})
local pane = newPane()
check("pane exists", pane.pane ~= nil and pane.update ~= nil, true)
for _, size in ipairs({ { 1100, 500 }, { 700, 380 }, { 480, 300 } }) do
    check("empty list builds at " .. size[1], pcall(pane.update, { "Me-Forever" }, size[1], size[2]), true)
end
setup({ auction(1, 7079, 4, 402), auction(2, 4625, 1, 2615), auction(3, 14047, 20, 90, { timeLeftSeconds = 600 }) })
for _, size in ipairs({ { 1100, 500 }, { 700, 380 }, { 480, 300 } }) do
    local ok, err = pcall(pane.update, { "Me-Forever" }, size[1], size[2])
    check("filled list builds at " .. size[1] .. (ok and "" or (" " .. tostring(err))), ok, true)
end
local ok, err = pcall(pane.update, { "Me-Forever", "Twink-Forever" }, 900, 450)
check("two characters build " .. tostring(ok and "" or err), ok, true)
addon.modules.set("finance", false)
ok = pcall(pane.update, { "Me-Forever" }, 900, 450)
check("a stopped module does not break the pane", ok, true)
addon.modules.set("finance", true)
for _, locale in ipairs({ "enUS", "deDE", "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW", "zhCN" }) do
    local catalog, missing = addon.strings[locale], 0
    for key in pairs(addon.strings.enUS) do
        if (key:match("^ab[a-z]?_") or key == "financeSection_myAuctions") and catalog[key] == nil then missing = missing + 1 end
    end
    check("no auction list text missing in " .. locale, missing, 0)
end
check("German section name", addon.strings.deDE.financeSection_myAuctions, "Meine Auktionen")
setup({ auction(1, 7079, 4, 402), auction(2, 4625, 1, 2615) })
addon.auctionDiag.collect()
local text = addon.auctionDiag.text()
check("diagnosis has the section", text:find("My auctions", 1, true) ~= nil, true)
check("diagnosis shows the net", text:find("net 4013", 1, true) ~= nil, true)
check("diagnosis without player names", text:find("Twink", 1, true) == nil, true)

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("ALL OK")
