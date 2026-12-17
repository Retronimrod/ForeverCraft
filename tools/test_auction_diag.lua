-- 0.1.224: price age and source choice, tradeability, auction fee and the auction house diagnosis.
-- Mock only: what the Forever client really delivers is exactly what the diagnosis is there to find out.
-- Usage: lua tools/test_auction_diag.lua
local fails = 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

-- virtual clock -----------------------------------------------------------------------------------------------
local clock, queue = 1000, {}
time = function() return math.floor(clock) end
GetTime = function() return clock end
date = os.date
local hold, held = false, {}
C_Timer = { After = function(delay, fn)
    if hold and delay == 0 then held[#held + 1] = fn return end
    queue[#queue + 1] = { at = clock + delay, fn = fn }
end }
local function advance(seconds)
    local target = clock + seconds
    while true do
        local best
        for i, entry in ipairs(queue) do
            if entry.at <= target and (not best or entry.at < queue[best].at) then best = i end
        end
        if not best then break end
        local entry = table.remove(queue, best)
        clock = math.max(clock, entry.at)
        entry.fn()
    end
    clock = target
end

-- frames ------------------------------------------------------------------------------------------------------
local frames = {}
local function newFrame()
    local frame = { scripts = {}, events = {} }
    setmetatable(frame, { __index = function(_, key)
        if key == "RegisterEvent" then return function(self, event) self.events[event] = true end end
        if key == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
        if key == "SetText" then return function(self, value) self.text = value end end
        if key == "SetValue" then return function(self, value) self.value = value end end
        if key == "SetEnabled" then return function(self, value) self.enabled = value end end
        if key == "SetStatusBarColor" then return function(self, r) self.red = r end end
        if key:match("^Create") then return function() return newFrame() end end
        if key:match("^[A-Z]") then return function() end end
    end })
    frames[#frames + 1] = frame
    return frame
end
CreateFrame = newFrame
SlashCmdList = {}
UnitFactionGroup = function() return "Alliance" end
UnitExists = function() return true end
GetRealmName = function() return "Testrealm" end
GetNormalizedRealmName = function() return "Testrealm" end
GetMoneyString = function(value) return value .. "c" end
local said = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, line) said[#said + 1] = line end }
AuctionHouseFrame = newFrame()

GetLocale = function() return "enUS" end
local addon = {}
assert(loadfile("tools/lib_foundation.lua"))(addon)
local function load(name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon) end
for _, name in ipairs({ "Locale", "ClientLocales", "CraftLocales", "GearLocales", "CollectionLocales", "GuideLocales",
    "PlanLocales", "ForeverDataLocales", "Prices", "Materials" }) do load(name) end
local prices = addon.prices


local NOW = 100000
clock = NOW
UnitName = function() return "Me" end
UIParent = newFrame()
UIParent.GetWidth, UIParent.GetHeight = function() return 1920 end, function() return 1080 end
GetLocale = function() return "enUS" end
GetBuildInfo = function() return "1.60.1", "71309", "", 16001 end
local function frameFor(event)
    local list = {}
    for _, frame in ipairs(frames) do if frame.events[event] then list[#list + 1] = frame end end
    return list
end
local function fire(event, ...)
    for _, frame in ipairs(frameFor(event)) do
        if frame.scripts.OnEvent then frame.scripts.OnEvent(frame, event, ...) end
    end
end

-- item data: known, bound, quest, and one that is only loaded on request -----------------------------------------
local binds = { [1] = 0, [2] = 1, [3] = 4, [4] = 2 }
local requested = {}
local classes = { [1] = { 7, 5 }, [2] = { 2, 0 } }
C_Item = {
    GetItemInfo = function(item)
        local id = tonumber(item) or tonumber(tostring(item):match("item:(%d+)"))
        if binds[id] == nil then return nil end
        return "Item" .. id, nil, 1, 1, 1, "", "", 20, "", 0, 0, 0, 0, binds[id]
    end,
    GetItemInfoInstant = function(id) local c = classes[id] or { 15, 0 } return id, "", "", "", 0, c[1], c[2] end,
    RequestLoadItemDataByID = function(id) requested[#requested + 1] = id end,
}
load("Economy")
-- 0.1.225: the assets model (Assets.lua) is part of the report; a minimal character store stands in for Inventory.lua
addon.inventory = { currentKey = function() return "Me-Testrealm" end, onChange = function() end,
    db = function() return { characters = { ["Me-Testrealm"] = { name = "Me", bags = {} } } } end }
GetMoney = function() return 5000 end
hooksecurefunc = function() end
load("Finance")
load("Assets")
load("PriceBook")
load("Costing")
load("CostCapture")
load("Planner")
load("AuctionScan")
load("AuctionDiag")
load("ReportWindow")
addon.modules.init()
local D, env = addon.auctionDiag, addon.planner.env

-- age scale --------------------------------------------------------------------------------------------------------
for _, case in ipairs({ { 0, "current" }, { 1800, "current" }, { 1801, "limited" }, { 7200, "limited" },
    { 7201, "stale" }, { 21600, "stale" }, { 21601, "outdated" } }) do
    check("status at " .. case[1] .. " s", prices.status(case[1]), case[2])
end
check("no time: unknown", prices.status(nil), "unknown")

local function fresh(db)
    ForeverCraftDB, ForeverCraftPrices = db or {}, nil
    Auctionator, AucAdvanced, TSM_API = nil, nil, nil
    prices.invalidate()
end
local function ownScan(unit, age)
    local market = prices.market(prices.marketKey(), true)
    market.items[1], market.seen[1] = unit, time() - age
    prices.invalidate()
end
local function withAuctionator(unit, days)
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return unit end,
        GetAuctionAgeByItemID = function() return days end } } }
    prices.invalidate()
end
local function withAuctioneer(unit) AucAdvanced = { API = { GetMarketValue = function() return unit end } } prices.invalidate() end
local function withTSM(value) TSM_API = { GetCustomPriceValue = function() return value end } prices.invalidate() end

-- freshness per source
fresh(); ownScan(100, 60)
local info = prices.lookup(1)
check("own scan, fresh: reliable", info.reliable, true)
check("own scan, fresh: not an estimate", info.estimate, false)
check("availability stays unknown", info.available, nil)
fresh(); ownScan(100, 7 * 3600)
info = prices.lookup(1)
check("own scan, 7 h: outdated", info.status, "outdated")
check("own scan, 7 h: not reliable", info.reliable, false)
check("own scan, 7 h: still shown as estimate", info.unit, 100)
check("own scan, 7 h: not an offer", prices.lookup(1, "offer"), nil)
check("own scan, 7 h: planner does not count it", env.auctionReliable(1), false)
fresh(); withAuctionator(200, 0)
check("Auctionator 'today' without a seen time: unknown", prices.lookup(1).status, "unknown")
fresh(); withAuctionator(200, 0); ForeverCraftDB.priceSeen = { [1] = time() - 600 }; prices.invalidate()
check("Auctionator with a seen time: current", prices.lookup(1).status, "current")
fresh(); withAuctionator(200, 3)
check("Auctionator 3 days: outdated", prices.lookup(1).status, "outdated")
fresh(); withAuctioneer(300)
info = prices.lookup(1)
check("Auctioneer is a market value", info.kind, "market")
check("Auctioneer: no time", info.status, "unknown")
check("Auctioneer: never an offer", prices.lookup(1, "offer"), nil)
check("Auctioneer: stays in the sales scenario as estimate", env.auctionReliable(1), true)
fresh(); withTSM(400)
check("TSM DBMarket is a market value", prices.lookup(1).kind, "market")
ForeverCraftDB.tsmPrice = "DBMinBuyout"; prices.invalidate()
check("TSM DBMinBuyout is a listing", prices.lookup(1).kind, "offer")
check("TSM listing without a time: planner does not count it", env.auctionReliable(1), false)

-- priority against freshness
fresh(); ownScan(100, 7 * 3600); withAuctionator(200, 0); ForeverCraftDB.priceSeen = { [1] = time() - 60 }
ForeverCraftDB.priceOrder = { "ForeverCraft", "Auctionator" }; prices.invalidate()
info = prices.lookup(1)
check("an outdated first source gives way to a newer one", info.source, "Auctionator")
check("the skipped source is named", info.skipped, "ForeverCraft")
fresh(); ownScan(100, 5 * 3600); withAuctionator(200, 0); ForeverCraftDB.priceSeen = { [1] = time() - 60 }
ForeverCraftDB.priceOrder = { "ForeverCraft", "Auctionator" }; prices.invalidate()
check("a stale (5 h) first source gives way to a current price", prices.lookup(1).source, "Auctionator")
fresh(); ownScan(100, 3600); withAuctionator(200, 0); ForeverCraftDB.priceSeen = { [1] = time() - 60 }
ForeverCraftDB.priceOrder = { "ForeverCraft", "Auctionator" }; prices.invalidate()
check("a limited (1 h) first source keeps the player's order", prices.lookup(1).source, "ForeverCraft")
fresh(); ownScan(100, 7 * 3600); withAuctioneer(300)
ForeverCraftDB.priceOrder = { "ForeverCraft", "Auctioneer" }; prices.invalidate()
check("an unknown age does not push a price aside", prices.lookup(1).source, "ForeverCraft")
fresh(); ownScan(100, 7 * 3600); withAuctionator(200, 0); ForeverCraftDB.priceSeen = { [1] = time() - 60 }
ForeverCraftDB.priceOff = { Auctionator = true }; prices.invalidate()
check("a switched-off source is never used", prices.lookup(1).source, "ForeverCraft")
fresh(); ownScan(100, 60); withAuctioneer(300); ForeverCraftDB.priceOrder = { "Auctioneer" }; prices.invalidate()
check("an explicitly chosen first source is respected", prices.lookup(1).source, "Auctioneer")
check("an offer is still only a listing", prices.lookup(1, "offer").source, "ForeverCraft")
fresh()
check("no optional addon, no scan: no price", prices.lookup(1), nil)

-- tradeability -----------------------------------------------------------------------------------------------------
fresh()
local loaded = {}
addon.OnItemFacts(function(id) loaded[#loaded + 1] = id end)
check("no binding: tradeable", addon.Tradeability(1), "yes")
check("bound on pickup", addon.Tradeability(2), "no")
check("quest item", addon.Tradeability(3), "no")
check("planner: bound is false", env.tradeable(2), false)
check("data missing: loading, not tradeable", addon.Tradeability(9), "loading")
check("planner: loading is not tradeable", env.tradeable(9), nil)
addon.Tradeability(9)
check("asked only once", #requested, 1)
binds[9] = 0
fire("GET_ITEM_INFO_RECEIVED", 9, true)
check("after loading: tradeable", addon.Tradeability(9), "yes")
check("listeners are told once", #loaded, 1)
addon.Tradeability(8)
fire("GET_ITEM_INFO_RECEIVED", 8, false)
check("failed load: unknown", addon.Tradeability(8), "unknown")
check("no second request for a failed item", #requested, 2)

-- fee --------------------------------------------------------------------------------------------------------------
fresh()
local multiplier, status, origin = addon.AuctionCut()
check("without any knowledge the fee is a guess", status .. "/" .. origin, "estimated/fallback")
check("the guess keeps the old 5 %", multiplier, 0.95)
check("NetAuctionValue answers one value only", select("#", addon.NetAuctionValue(1000)), 1)
Auctionator = { Constants = { AfterAHCut = 0.9 } }
check("another addon's constant is a guess too", select(2, addon.AuctionCut()), "estimated")
Auctionator = nil
check("one invoice is recorded", addon.RecordAuctionInvoice(1000, 50, 50, 1000), true)
check("one invoice establishes nothing", addon.MeasuredAuctionCut(), nil)
check("the same invoice counts once", addon.RecordAuctionInvoice(1000, 50, 50, 1000), false)
check("figures that do not add up are refused", addon.RecordAuctionInvoice(2000, 10, 100, 1), false)
addon.RecordAuctionInvoice(2000, 30, 100, 1930)
addon.RecordAuctionInvoice(400, 0, 20, 380)
check("three agreeing invoices: measured", addon.MeasuredAuctionCut(), 5)
check("measured fee is used", select(2, addon.AuctionCut()), "measured")
check("the deposit is not part of the fee", addon.NetAuctionValue(1000), 950)
addon.RecordAuctionInvoice(1000, 0, 150, 850)
check("a disagreeing invoice voids the measurement", addon.MeasuredAuctionCut(), nil)
ForeverCraftDB.auctionCutPercent = 15
check("a configured fee counts first", select(2, addon.AuctionCut()), "configured")
check("configured 15 %", addon.NetAuctionValue(1000), 850)

-- diagnosis ---------------------------------------------------------------------------------------------------------
fresh()
check("missing AH API: the report still builds", pcall(D.collect), true)
check("the report lists open checks", D.text():find("[open] Full auction house scan", 1, true) ~= nil, true)

local auctions = { { itemID = 1, count = 20, buyout = 2000, owner = "Stranger" },
    { itemID = 1, count = 1, buyout = 150, owner = "Me" }, { itemID = 2, count = 1, buyout = 0, owner = "Other" } }
C_AuctionHouse = {
    ReplicateItems = function() end,
    GetNumReplicateItems = function() return #auctions end,
    GetReplicateItemInfo = function(index)
        local a = auctions[index]
        return "n", 1, a.count, 1, true, 1, 1, 10, 0, a.buyout, 0, false, nil, a.owner, nil, 0, a.itemID, true
    end,
}
fire("AUCTION_HOUSE_SHOW")
prices.db().fullScan = nil
addon.auctionScan.startFull()
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(3)
local report = D.text()
check("scan section is recorded", report:find("[done] Full auction house scan", 1, true) ~= nil, true)
check("counts stacks", report:find("entries with a stack above 1: 1", 1, true) ~= nil, true)
check("counts own auctions", report:find("own auctions recognised: 1", 1, true) ~= nil, true)
check("stack sample shows total and per piece", report:find("buyout 2000c, per piece 100c", 1, true) ~= nil, true)
check("no seller names in the report", report:find("Stranger", 1, true) == nil and report:find("Other", 1, true) == nil, true)

-- own auctions
Enum = { AuctionStatus = { Active = 0, Sold = 1 }, ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 } }
local owned = { { auctionID = 11, status = 0, quantity = 5, buyoutAmount = 100, itemKey = { itemID = 1 } },
    { auctionID = 12, status = 1, quantity = 1, buyoutAmount = 700, bidder = "Buyer", itemKey = { itemID = 2 } },
    { auctionID = 13, status = 0, quantity = 1, bidAmount = 5, itemKey = { itemID = 2 } } }
C_AuctionHouse.GetNumOwnedAuctions = function() return #owned end
C_AuctionHouse.GetOwnedAuctionInfo = function(i) return owned[i] end
local asked = 0
C_AuctionHouse.QueryOwnedAuctions = function() asked = asked + 1 end
fire("OWNED_AUCTIONS_UPDATED")
report = D.text()
check("own auctions recorded", report:find("status Sold: 1", 1, true) ~= nil and report:find("status Active: 2", 1, true) ~= nil, true)
check("both price readings, unconfirmed", report:find("100c if buyoutAmount is per auction, 500c if it is per piece", 1, true) ~= nil, true)
check("auction without buyout counted", report:find("active without buyout: 1", 1, true) ~= nil, true)
check("no bidder name", report:find("Buyer", 1, true), nil)
check("passive events ask nothing", asked, 0)
D.collect()
check("refresh at the auction house asks for the own auctions", asked, 1)

-- closing the auction house keeps the data
fire("AUCTION_HOUSE_CLOSED")
C_AuctionHouse.GetNumOwnedAuctions = function() return 0 end
D.collect()
check("own auctions survive closing the auction house", D.text():find("status Sold: 1", 1, true) ~= nil, true)
check("scan survives closing", D.text():find("[done] Full auction house scan", 1, true) ~= nil, true)
check("no request with a closed auction house", asked, 1)
fire("OWNED_AUCTIONS_UPDATED")
check("an empty later answer does not overwrite", D.text():find("status Sold: 1", 1, true) ~= nil, true)
D.scanFailed("full", "nothing")
check("a failed scan does not overwrite", D.text():find("entries with a stack above 1: 1", 1, true) ~= nil, true)

-- mailbox
AUCTION_SOLD_MAIL_SUBJECT, AUCTION_EXPIRED_MAIL_SUBJECT = "Auction successful: %s", "Auction expired: %s"
local mails = { { subject = "Auction successful: Cloth", money = 1000, items = 0,
        invoice = { "seller", "Cloth", "Buyer", 1000, 1000, 50, 50, 0, 0, 0, 1 } },
    { subject = "Auction expired: Ore", money = 0, items = 1 },
    { subject = "Hello from a friend", money = 7, items = 0 },
    { subject = "Auction successful: Herb", money = 0, items = 0,
        invoice = { "seller_temp_invoice", "Herb", "Buyer", 500, 500, 10, 25, 1, 14, 30, 1 } } }
GetInboxNumItems = function() return #mails, #mails end
GetInboxHeaderInfo = function(i) local m = mails[i] return nil, nil, "Sender", m.subject, m.money, 0, 1, m.items end
GetInboxInvoiceInfo = function(i) if mails[i].invoice then return unpack(mails[i].invoice) end end
fire("MAIL_SHOW")
fire("MAIL_INBOX_UPDATE")
report = D.text()
check("mails counted", report:find("mails loaded 4 of 4; with money 2 (together 1007c)", 1, true) ~= nil, true)
check("sale invoice with arithmetic", report:find("matches the mail money", 1, true) ~= nil, true)
check("pending invoice listed", report:find("seller_temp_invoice: item named", 1, true) ~= nil, true)
check("expired mail recognised", report:find("auction mail expired (with items): 1", 1, true) ~= nil, true)
check("no sender, buyer or subject", report:find("Sender", 1, true) == nil and report:find("Buyer", 1, true) == nil
    and report:find("friend", 1, true) == nil, true)
check("the invoice feeds the fee samples", #ForeverCraftDB.auctionCutSamples, 1)
fire("MAIL_CLOSED")
mails = {}
D.collect()
check("mail data survives closing the mailbox", D.text():find("matches the mail money", 1, true) ~= nil, true)
check("auction data survives the mailbox visit", D.text():find("status Sold: 1", 1, true) ~= nil, true)

-- module off and on
check("diagnosis listens", #frameFor("MAIL_INBOX_UPDATE") > 0, true)
local listening
for _, frame in ipairs(frameFor("MAIL_INBOX_UPDATE")) do listening = frame end
local registered = {}
listening.UnregisterEvent = function(_, event) registered[event] = false end
listening.RegisterEvent = function(_, event) registered[event] = true end
addon.modules.set("scanner", false)
check("switched off: events released", registered.MAIL_INBOX_UPDATE, false)
addon.modules.set("scanner", true)
check("switched on: events back", registered.MAIL_INBOX_UPDATE, true)

-- window, chat command, reset
addon.ui = addon.ui or {}
addon.ui.brandPortrait = function() end
said = {}
check("the report window opens", pcall(SlashCmdList.FCSCAN, "diag"), true)
check("no chat flood", #said, 0)
D.reset()
check("reset clears the collected data", D.text():find("[open] Own auctions", 1, true) ~= nil, true)
SlashCmdList.FCSCAN("cut 7")
check("chat sets the fee", ForeverCraftDB.auctionCutPercent, 7)
SlashCmdList.FCSCAN("cut auto")
check("chat clears it", ForeverCraftDB.auctionCutPercent, nil)

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("ALL OK")
