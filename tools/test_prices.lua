-- Price sources (Prices.lua) and the own auction house scan (AuctionScan.lua) against an invented client.
-- Mock only: the real Forever auction house still has to be tested ingame (see .claude-context/PHASE_B_ANALYSE.md).
-- Usage: lua tools/test_prices.lua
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

-- login: the module must not walk stored prices
local source = assert(io.open("ForeverCraft/Prices.lua")):read("*a")
check("Prices.lua loads without walking the stored markets", source:find("pairs%(market") == nil
    and source:find("pairs%(db%.markets") == nil and source:find("pairs%(.-%.items%)") == nil, true)

-- source chain --------------------------------------------------------------------------------------------------
local function fresh(db)
    ForeverCraftDB, ForeverCraftPrices = db or {}, nil
    Auctionator, AucAdvanced, TSM_API = nil, nil, nil
    prices.invalidate()
end
local function again() prices.invalidate() end
local function withAuctionator(unit, age)
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return unit end,
        GetAuctionAgeByItemID = function() return age end } } }
end
local function withAuctioneer(unit) AucAdvanced = { API = { GetMarketValue = function() return unit end } } end
local function withTSM(value, valid)
    TSM_API = { GetCustomPriceValue = function(expression, itemString)
        TSM_API.lastExpression, TSM_API.lastItem = expression, itemString
        return value
    end, IsCustomPriceValid = function() return valid ~= false end,
    ToItemString = function(link) return "i:" .. link:match("%d+") end }
end

fresh()
check("nothing available: no price", addon.GetMarketEstimate(7, 1), nil)
withAuctionator(500); withAuctioneer(600)
again()
local copper, src = addon.GetMarketEstimate(7, 3)
check("default order keeps Auctioneer first", src, "Auctioneer")
check("quantity multiplies the unit price", copper, 1800)
fresh({ preferAuctionator = true }); withAuctionator(500); withAuctioneer(600)
check("earlier preference 'prefer Auctionator' is adopted", select(2, addon.GetMarketEstimate(7, 1)), "Auctionator")
check("order lists every source once", #prices.order(), 4)

fresh({ priceOrder = { "TSM", "Auctionator" } }); withAuctionator(500); withAuctioneer(600); withTSM(900)
local tsmCopper, tsmSource, tsmInfo = addon.GetMarketEstimate(7, 2)
check("TSM first when the player says so", tsmSource, "TSM")
check("TSM value used per piece", tsmCopper, 1800)
check("TSM expression is the preset DBMarket", TSM_API.lastExpression, "DBMarket")
check("TSM item string", TSM_API.lastItem, "i:7")
check("TSM detail names the expression", tsmInfo.detail, "DBMarket")
check("a TSM market value is labelled as one", prices.describe(tsmInfo), "TSM, market value")
ForeverCraftDB.tsmPrice = "DBMinBuyout"; prices.invalidate()
addon.GetMarketEstimate(7, 1)
check("chosen TSM price expression is passed on", TSM_API.lastExpression, "DBMinBuyout")

for _, bad in ipairs({ "nil", "zero", "huge", "string" }) do
    fresh({ priceOrder = { "TSM", "Auctionator" } }); withAuctionator(500)
    withTSM(({ nil, 0, math.huge, "x" })[({ ["nil"] = 1, zero = 2, huge = 3, string = 4 })[bad]])
    check("TSM without a valid value (" .. bad .. ") passes on to Auctionator", select(2, addon.GetMarketEstimate(7, 1)), "Auctionator")
end
fresh({ priceOrder = { "TSM", "Auctionator" } }); withAuctionator(500); withTSM(900, false)
check("an invalid TSM expression passes on", select(2, addon.GetMarketEstimate(7, 1)), "Auctionator")
fresh({ priceOrder = { "TSM", "Auctionator" } }); withAuctionator(500)
TSM_API = { GetCustomPriceValue = function() error("boom") end }
check("a failing TSM call passes on", select(2, addon.GetMarketEstimate(7, 1)), "Auctionator")
fresh({ priceOrder = { "TSM", "Auctionator" }, priceOff = { TSM = true } }); withAuctionator(500); withTSM(900)
check("a switched-off source is skipped", select(2, addon.GetMarketEstimate(7, 1)), "Auctionator")
fresh({ showMarketPrices = false }); withAuctionator(500)
check("market prices off: no price", addon.GetMarketEstimate(7, 1), nil)
fresh({ priceOrder = { "Auctionator" } }); withAuctionator(nil); withAuctioneer(600)
check("the sources not listed follow the chosen ones", select(2, addon.GetMarketEstimate(7, 1)), "Auctioneer")

fresh(); withAuctionator(500, 2)
local info = select(3, addon.GetMarketEstimate(7, 1))
check("Auctionator age (days) becomes seconds", info.age, 2 * 86400)
check("source line with age", prices.describe(info), "Auctionator, 2 d old, outdated")

-- age beats order: an own-scan price of 5 hours must not win against Auctionator's of 5 minutes
local function ownScan(unit, secondsAgo)
    local key = prices.marketKey()
    ForeverCraftPrices = { markets = { [key] = { items = { [7] = unit }, seen = { [7] = time() - secondsAgo } } } }
    prices.invalidate()
end
fresh({ priceOrder = { "ForeverCraft", "Auctionator" }, priceSeen = { [7] = time() - 300 } }); withAuctionator(500, 0)
ownScan(900, 5 * 3600)
local aged = select(3, addon.GetMarketEstimate(7, 1))
check("5 min old price beats a 5 h old one of an earlier source", aged.source, "Auctionator")
check("the passed-over source is named", aged.skipped, "ForeverCraft")
ownScan(900, 600)
check("a current first source stays first", select(2, addon.GetMarketEstimate(7, 1)), "ForeverCraft")
ownScan(900, 5 * 3600); ForeverCraftDB.priceSeen = nil; prices.invalidate()
check("a later price of unknown age does not push a 5 h old one aside", select(2, addon.GetMarketEstimate(7, 1)),
    "ForeverCraft")
-- a historical market value never counts as a purchasable offer
fresh({ priceOrder = { "TSM", "Auctionator" } }); withTSM(900)
check("a TSM market value is no offer", prices.lookup(7, "offer"), nil)

-- own scan -------------------------------------------------------------------------------------------------------
load("AuctionScan")
-- the older tests start scans back to back: they clear the cooldown first; the cooldown tests switch that off
local realStartFull, enforceCooldown = addon.auctionScan.startFull, false
addon.auctionScan.startFull = function()
    if not enforceCooldown then prices.db().fullScan = nil end
    return realStartFull()
end
local events
for _, frame in ipairs(frames) do if frame.events.AUCTION_HOUSE_SHOW then events = frame end end
check("scan registers the auction house events", events ~= nil and events.events.REPLICATE_ITEM_LIST_UPDATE, true)
local function fire(event, ...) events.scripts.OnEvent(events, event, ...) end

local auctions = {}
local replicateCalls = 0
C_AuctionHouse = {
    ReplicateItems = function() replicateCalls = replicateCalls + 1 end,
    GetNumReplicateItems = function() return #auctions end,
    GetReplicateItemInfo = function(index)
        local a = auctions[index]
        return "n", 1, a.count, 1, true, 1, 1, 0, 0, a.buyout, 0, false, nil, "o", "o", 0, a.itemID, a.hasAll ~= false
    end,
}
local function auction(itemID, count, buyout, hasAll) auctions[#auctions + 1] = { itemID = itemID, count = count, buyout = buyout, hasAll = hasAll } end
local function key() return prices.marketKey() end

fresh()
fire("AUCTION_HOUSE_SHOW")
check("kind of the market is detected", prices.marketKey(), "Testrealm|Alliance")
auction(10, 20, 2000)   -- stack of 20: 100 per piece
auction(10, 1, 150)     -- single: 150
auction(10, 5, 400)     -- 80 per piece: cheapest
auction(11, 1, 0)       -- bid only: no instant buy
auction(12, 3, 1000)    -- 333.33 -> 333
auction(13, 1, 500, false) -- no full info
addon.scanRefreshed = 0
function addon.RefreshShoppingPrices() addon.scanRefreshed = addon.scanRefreshed + 1 end
addon.auctionScan.startFull()
check("a full scan asks for the replicate list once", replicateCalls, 1)
check("scan is waiting", addon.auctionScan.run.state, "waiting")
addon.auctionScan.startFull()
check("a second click does not start another scan", replicateCalls, 1)
check("nothing stored before the scan completed", prices.market(key()), nil)
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(0.3); fire("REPLICATE_ITEM_LIST_UPDATE")        -- list arrives in parts: wait for quiet
advance(0.5)
check("reading has not started while events keep coming", addon.auctionScan.run.state, "waiting")
advance(1)
advance(1)
check("scan completed", addon.auctionScan.run.state, "idle")
local market = prices.market(key())
check("cheapest instant buy per piece (stack of 5)", market.items[10], 80)
check("bid-only auction is not a price", market.items[11], nil)
check("unit price of a stack is rounded", market.items[12], 333)
check("an auction with incomplete item info but a buyout keeps its price", market.items[13], 500)
check("captured auctions counted", market.full.auctions, 5)
check("items counted", market.full.items, 3)
check("time of the complete scan", market.full.at >= 1000 and market.full.at <= time(), true)
check("list views are refreshed", addon.scanRefreshed, 1)
local own = addon.GetMarketEstimate(10, 7)
check("own scan feeds GetMarketEstimate with the quantity", own, 560)
check("own scan is the default first source", select(2, addon.GetMarketEstimate(10, 1)), "ForeverCraft")
local scanAt = market.full.at
check("data age of the own scan", prices.age(10), time() - scanAt)
advance(125)
check("age grows with time", prices.age(10), time() - scanAt)
check("age is about two minutes", prices.age(10) >= 125, true)
check("age label", prices.ageText(125), "2 min")
check("age label hours", prices.ageText(7300), "2 h")

-- an aborted scan keeps the previous state
auctions = {}
for _ = 1, 1000 do auction(10, 1, 50) end
hold = true
addon.auctionScan.startFull()
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(0.7)
check("the first chunk was read, the rest waits for the next frame", #held, 1)
check("reading is under way", addon.auctionScan.run.state, "reading")
fire("AUCTION_HOUSE_CLOSED")
hold = false
for _, fn in ipairs(held) do fn() end
held = {}
advance(5)
check("closing the auction house aborts the scan", addon.auctionScan.run.state, "idle")
check("aborted scan keeps the old price", prices.market(key()).items[10], 80)
check("aborted scan keeps the old time", prices.market(key()).full.at, scanAt)
fire("AUCTION_HOUSE_SHOW")
addon.auctionScan.startFull()
advance(50)
check("no data within the timeout ends the scan", addon.auctionScan.run.state, "idle")
check("a scan without data keeps the old price", prices.market(key()).items[10], 80)

-- a completed scan replaces the state wholesale
auctions = {}
auction(10, 1, 50)
addon.auctionScan.startFull()
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(3)
check("complete scan replaces the old state", prices.market(key()).items[10], 50)
check("items of the old scan that are gone vanish", prices.market(key()).items[12], nil)

-- the other market and realm are separate
GetNormalizedRealmName = function() return "Otherrealm" end
check("another realm has its own market", select(1, addon.GetMarketEstimate(10, 1)), nil)
GetNormalizedRealmName = function() return "Testrealm" end
prices.setKind("Neutral")
check("another market kind on the same realm is separate", addon.GetMarketEstimate(10, 1), nil)
prices.setKind("Alliance")
check("the first market is untouched", addon.GetMarketEstimate(10, 1), 50)

-- shopping list scan -------------------------------------------------------------------------------------------------
ForeverCraftShopping = { [900] = { items = { [10] = 2, [20] = 1, [30] = 1 } } }
local answers = { [10] = { { unitPrice = 70 } }, [20] = {}, [30] = false }   -- 30: the client never answers
local throttled = false
local searched = {}
C_AuctionHouse.MakeItemKey = function(itemID) return { itemID = itemID } end
C_AuctionHouse.IsThrottledMessageSystemReady = function() return not throttled end
C_AuctionHouse.SendSearchQuery = function(itemKey) searched[#searched + 1] = itemKey.itemID end
C_AuctionHouse.GetNumCommoditySearchResults = function(itemID) return answers[itemID] and #answers[itemID] or 0 end
C_AuctionHouse.GetCommoditySearchResultInfo = function(itemID, index) return answers[itemID][index] end
C_AuctionHouse.HasFullCommoditySearchResults = function() return true end
prices.market(key()).items[20] = 999       -- an old price that the query will find gone
prices.market(key()).items[30] = 888       -- an old price for an item that never answers
addon.auctionScan.startList()
check("list scan sends the first query", searched[1], 10)
throttled = true
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 10)
advance(2)
check("the next query waits while the client is throttled", #searched, 1)
throttled = false
advance(1)
check("the next query follows when the client allows it", searched[2], 20)
fire("COMMODITY_SEARCH_RESULTS_UPDATED", 20)
advance(1)
check("third query", searched[3], 30)
advance(13)
check("the list scan ended", addon.auctionScan.run.state, "idle")
local m = prices.market(key())
check("targeted price stored per piece", m.items[10], 70)
check("targeted price time", m.seen[10] ~= nil, true)
check("an item with no offers loses its old price", m.items[20], nil)
check("an item without an answer keeps its old price", m.items[30], 888)
check("fresh targeted price age", prices.age(10) ~= nil and prices.age(10) < 30, true)

-- list scan aborted by closing
addon.auctionScan.startList()
fire("AUCTION_HOUSE_CLOSED")
check("closing aborts the list scan", addon.auctionScan.run.state, "idle")

-- footer of the shopping list: one status for buttons, /fcscan start and the list scan -----------------------------
addon.ActionButton = function()
    local button = newFrame()
    button.icon, button.title, button.sub = newFrame(), newFrame(), newFrame()
    return button
end
fire("AUCTION_HOUSE_SHOW")
prices.db().fullScan = nil
fire("AUCTION_HOUSE_SHOW")
addon.ui = addon.ui or {}
addon.ui.background = addon.ui.background or function() return nil end
addon.ui.cover = addon.ui.cover or function() return { Set = function() end } end
addon.ui.ICONS = addon.ui.ICONS or { miniGuide = "x", guides = "x" }
addon.ui.theme = addon.ui.theme or { button = { large = 42 } }
addon.ui.brandPortrait = addon.ui.brandPortrait or function() end
addon.ui.applyLogo = addon.ui.applyLogo or function() end
addon.ui.motif = addon.ui.motif or function() return { Set = function() end, Layout = function() end, Hide = function() end } end
local footer = addon.auctionScan.buildFooter(newFrame())
local bar, view = footer.bar, addon.auctionScan.view
check("idle: both buttons are ready", footer.full.enabled ~= false and footer.list.enabled ~= false, true)
check("idle: button titles", footer.full.title.text .. "|" .. footer.list.title.text, "Scan auction house|Rescan list items")
check("idle: second lines", footer.full.sub.text, "Capture prices for the whole auction house")
check("idle: the last complete scan is shown", footer.message.text:find("Last complete scan", 1, true) ~= nil, true)
check("idle: footer is above the screen edge handling", addon.auctionScan.FOOTER_HEIGHT > 100, true)

-- the reported flow: start -> wait for data -> no data -> message stays -> start again
fire("AUCTION_HOUSE_CLOSED")
fire("AUCTION_HOUSE_SHOW")
fire("AUCTION_HOUSE_CLOSED")
said = {}
SlashCmdList.FCSCAN("start")
check("start without an open auction house says so", said[1] ~= nil and said[1]:find("Open the auction house", 1, true) ~= nil, true)
check("the footer is not started by that", view.phase, "idle")
fire("AUCTION_HOUSE_SHOW")
auctions, replicateCalls, said = {}, 0, {}
SlashCmdList.FCSCAN("start")
check("chat start sends the replicate request", replicateCalls, 1)
check("chat start gives feedback in the chat", said[1] ~= nil and said[1]:find("Full scan started", 1, true) ~= nil, true)
check("the chat scan shows in the same bar: waiting text", bar.label.text, "Waiting for data from the auction house …  0 s")
check("waiting: the bar is animated", bar.scripts.OnUpdate ~= nil, true)
check("waiting: no percentage before the total is known", bar.label.text:find("%%") == nil, true)
check("waiting: both start buttons are locked", footer.full.enabled == false and footer.list.enabled == false, true)
advance(12)
bar.scripts.OnUpdate(bar, 0.5)
check("waiting: elapsed seconds in the bar", bar.label.text:find("12 s", 1, true) ~= nil, true)
check("the animation moves the bar", bar.value ~= nil and bar.value > 0, true)
footer.full.scripts.OnClick()
check("a click while running does not start a second request", replicateCalls, 1)
advance(50)
check("no data: the scan ends", addon.auctionScan.run.state, "idle")
check("no data: the animation stops", bar.scripts.OnUpdate, nil)
check("no data: the bar says it was not completed", bar.label.text, "Scan not completed")
check("no data: the reason names the seconds waited", footer.message.text, "No answer from the auction house within 45 seconds.")
check("no data: buttons are usable again", footer.full.enabled == true and footer.list.enabled == true, true)
check("no data: the old price state is untouched", prices.market(key()).items[10], 70)
advance(30)
check("the message stays visible", footer.message.text:find("within 45 seconds", 1, true) ~= nil, true)
-- try again with the button; this time data arrives
for _ = 1, 1000 do auction(10, 1, 40) end
footer.full.scripts.OnClick()
check("retry sends a new request", replicateCalls, 2)
fire("REPLICATE_ITEM_LIST_UPDATE")
hold = true
advance(0.7)
check("reading: total known, percentage shown", bar.label.text, "400 of 1,000 auctions · 40 %")
check("reading: bar shows the processed share", bar.value, 0.4)
check("reading: no animation any more", bar.scripts.OnUpdate, nil)
hold = false
for _, fn in ipairs(held) do fn() end
held = {}
advance(1)
check("success: bar full", bar.value, 1)
check("success: processed auctions in the bar", bar.label.text, "1,000 auctions processed")
check("success: green", bar.red < 0.5, true)
check("success: message counts auctions", footer.message.text:find("Scan complete: 1000 auctions", 1, true) ~= nil, true)
check("success: new price stored", prices.market(key()).items[10], 40)
check("success: the list rescan is ready, the full scan waits for its cooldown", footer.list.enabled == true and footer.full.enabled == false, true)

-- closing the auction house during a run: old state stays, reason readable
local before = prices.market(key()).full.at
auctions = {}
for _ = 1, 900 do auction(10, 1, 5) end
hold = true
footer.full.scripts.OnClick()
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(0.7)
fire("AUCTION_HOUSE_CLOSED")
hold = false
for _, fn in ipairs(held) do fn() end
held = {}
advance(3)
check("close during reading: failed state", view.phase, "failed")
check("close during reading: reason", footer.message.text, "Scan aborted. The previous result was kept.")
check("close during reading: price kept", prices.market(key()).items[10], 40)
check("close during reading: time kept", prices.market(key()).full.at, before)
fire("AUCTION_HOUSE_SHOW")
check("reopening resets the footer to the last scan line", footer.message.text:find("Last complete scan", 1, true) ~= nil, true)

-- list scan through the same bar
C_AuctionHouse.MakeItemKey = function(itemID) return { itemID = itemID } end
C_AuctionHouse.IsThrottledMessageSystemReady = function() return true end
local sent = {}
C_AuctionHouse.SendSearchQuery = function(itemKey) sent[#sent + 1] = itemKey.itemID end
C_AuctionHouse.GetNumCommoditySearchResults = function() return 1 end
C_AuctionHouse.GetCommoditySearchResultInfo = function() return { unitPrice = 9 } end
C_AuctionHouse.HasFullCommoditySearchResults = function() return true end
ForeverCraftShopping = { [900] = { items = { [10] = 200, [20] = 1, [30] = 5 } } }   -- quantities do not count
footer.list.scripts.OnClick()
check("list: starts at 0 of 3", bar.label.text, "0 of 3 materials checked")
check("list: both buttons are locked", footer.full.enabled == false and footer.list.enabled == false, true)
fire("COMMODITY_SEARCH_RESULTS_UPDATED", sent[1])
check("list: one finished material counts once", bar.label.text, "1 of 3 materials checked")
advance(1)
fire("COMMODITY_SEARCH_RESULTS_UPDATED", sent[2])
advance(1)
check("list: two of three", bar.label.text, "2 of 3 materials checked")
fire("AUCTION_HOUSE_CLOSED")
check("list closed during the run: failed", view.phase, "failed")
check("list closed during the run: reason", footer.message.text, "Scan aborted. The previous result was kept.")
check("list closed: nothing queued any more", addon.auctionScan.run.state, "idle")
fire("AUCTION_HOUSE_SHOW")
sent = {}
footer.list.scripts.OnClick()
fire("COMMODITY_SEARCH_RESULTS_UPDATED", sent[1]); advance(1)
fire("COMMODITY_SEARCH_RESULTS_UPDATED", sent[2]); advance(1)
fire("COMMODITY_SEARCH_RESULTS_UPDATED", sent[3]); advance(1)
check("list success: bar", bar.label.text, "3 of 3 materials checked")
check("list success: full", bar.value, 1)
check("list success: message", footer.message.text, "List rescan complete: 3 of 3 items have a price")
check("list success: prices stored", prices.market(key()).items[20], 9)
ForeverCraftShopping = {}
footer.list.scripts.OnClick()
check("list: empty shopping list is explained", footer.message.text:find("no materials", 1, true) ~= nil, true)
check("list: nothing was started", addon.auctionScan.run.state, "idle")
check("thousands separator", addon.auctionScan.group(3800) .. "|" .. addon.auctionScan.group(12), "3,800|12")
fire("AUCTION_HOUSE_CLOSED")

-- timeout path: late events, a second attempt, an empty answer ----------------------------------------------------------
do
    local lines = {}
    DEFAULT_CHAT_FRAME = { AddMessage = function(_, line) lines[#lines + 1] = line end }
    SlashCmdList.FCSCAN("log")
    local function joined() return table.concat(lines, " | ") end
    fire("AUCTION_HOUSE_SHOW")
    auctions = {}
    for _ = 1, 50 do auction(10, 1, 33) end
    local keep = prices.market(key()).items[10]
    local keepAt = prices.market(key()).full.at
    local calls = replicateCalls
    -- first attempt: no event at all
    addon.auctionScan.startFull()
    advance(46)
    check("timeout: message names the wait", addon.auctionScan.view.message, "No answer from the auction house within 45 seconds.")
    check("timeout: one compact log line with the facts", joined():find("replicate abort (no answer): 45.0 s since ReplicateItems(); no REPLICATE_ITEM_LIST_UPDATE; last complete scan:", 1, true) ~= nil, true)
    check("timeout: it names the age and size of the last complete scan", joined():find("entries", 1, true) ~= nil and joined():find(" ago, ", 1, true) ~= nil, true)
    check("timeout: the last price state is kept", prices.market(key()).items[10] == keep and prices.market(key()).full.at == keepAt, true)
    -- a late event while nothing runs is ignored
    fire("REPLICATE_ITEM_LIST_UPDATE")
    advance(2)
    check("late event after the timeout is ignored", addon.auctionScan.run.state, "idle")
    check("late event is logged as ignored", joined():find("while idle", 1, true) ~= nil and joined():find(": ignored", 1, true) ~= nil, true)
    check("late event does not touch the stored prices", prices.market(key()).items[10], keep)
    -- second attempt, then the late answer of the first one arrives: it counts for the running attempt
    addon.auctionScan.startFull()
    check("second attempt sends its own request", replicateCalls, calls + 2)
    advance(3)
    fire("REPLICATE_ITEM_LIST_UPDATE")
    check("late answer during a second attempt carries a note", joined():find("this may be its late answer", 1, true) ~= nil, true)
    advance(3)
    check("the second attempt completes with that list", addon.auctionScan.view.phase, "done")
    -- a second attempt that gets nothing says the same thing again, with its own numbers
    addon.auctionScan.startFull()
    advance(46)
    check("second timeout: same reason, own log line", addon.auctionScan.view.phase == "failed"
        and addon.auctionScan.view.message:find("within 45 seconds", 1, true) ~= nil, true)
    -- an answer without entries is a different message, after a short grace period
    local saved = auctions
    auctions = {}
    addon.auctionScan.startFull()
    advance(2)
    fire("REPLICATE_ITEM_LIST_UPDATE")
    advance(2)
    check("empty answer: still waiting during the grace period", addon.auctionScan.run.state, "waiting")
    advance(5)
    check("empty answer: own message", addon.auctionScan.view.message, "Answer received, but no entries are available.")
    check("empty answer: log line shows the event and count 0", joined():find("replicate abort (answered with no entries)", 1, true) ~= nil
        and joined():find("last count 0", 1, true) ~= nil, true)
    check("empty answer: the old state is kept", prices.market(key()).items[10], 33)
    -- an empty answer followed by the real list works
    addon.auctionScan.startFull()
    advance(1)
    fire("REPLICATE_ITEM_LIST_UPDATE")
    advance(2)
    auctions = saved
    fire("REPLICATE_ITEM_LIST_UPDATE")
    advance(3)
    check("empty answer, then the list: the scan completes", addon.auctionScan.view.phase, "done")
    SlashCmdList.FCSCAN("log")
    DEFAULT_CHAT_FRAME = { AddMessage = function(_, line) said[#said + 1] = line end }
    fire("AUCTION_HOUSE_CLOSED")
end

-- counting: every entry lands in exactly one reason; timing is logged separately
do
    local lines = {}
    DEFAULT_CHAT_FRAME = { AddMessage = function(_, line) lines[#lines + 1] = line end }
    SlashCmdList.FCSCAN("log")
    auctions = {}
    auction(1, 10, 1000)           -- price taken
    auction(2, 1, 50, false)       -- price taken, item info incomplete
    auction(3, 1, 0)               -- valid auction, bid only
    auction(4, 1, nil)             -- no buyout value at all
    auction(nil, 1, 100)           -- no item id
    auction(6, 0, 100)             -- no stack size
    auction(7, nil, 100)           -- no stack size
    fire("AUCTION_HOUSE_SHOW")
    addon.auctionScan.startFull()
    advance(7)                     -- the answer takes seven seconds
    fire("REPLICATE_ITEM_LIST_UPDATE")
    advance(3)
    local joined = table.concat(lines, " | ")
    check("log: time until the answer event", joined:find("first REPLICATE_ITEM_LIST_UPDATE 7.0 s after ReplicateItems()", 1, true) ~= nil, true)
    check("log: processing time is logged separately", joined:find("processing took", 1, true) ~= nil, true)
    check("log: reasons add up", joined:find("sum 7 of 7", 1, true) ~= nil and joined:find("MISMATCH", 1, true) == nil, true)
    check("log: one line with every reason", joined:find("price taken 2 (of these 1 with incomplete item info), without instant buy 2, no item id 1, no stack size 2", 1, true) ~= nil, true)
    local m = prices.market(key())
    check("counted: used auctions", m.full.auctions, 2)
    check("counted: the whole list is in total", m.full.total, 7)
    check("counted: skipped means unreadable only", addon.auctionScan.view.message:find("3 auctions without readable data", 1, true) ~= nil, true)
    local count = 0
    for _ in joined:gmatch("reasons:") do count = count + 1 end
    check("log: the reasons are printed once per scan", count, 1)
    SlashCmdList.FCSCAN("log")
    DEFAULT_CHAT_FRAME = { AddMessage = function(_, line) said[#said + 1] = line end }
    fire("AUCTION_HOUSE_CLOSED")
end

-- 15-minute cooldown of the full scan -------------------------------------------------------------------------------
do
    enforceCooldown = true
    fire("AUCTION_HOUSE_SHOW")
    local footerC = addon.auctionScan.buildFooter(newFrame())
    local function db() return prices.db() end
    db().fullScan = nil
    auctions = {}
    for _ = 1, 50 do auction(10, 1, 21) end
    said, replicateCalls = {}, 0
    SlashCmdList.FCSCAN("start")
    local calledAt = time()
    check("cooldown: a click starts nothing yet", db().fullScan, nil)
    advance(3)
    fire("REPLICATE_ITEM_LIST_UPDATE")
    check("cooldown: the confirming event starts it, counted from the request", db().fullScan.endsAt, calledAt + 900)
    advance(3)
    check("cooldown: the scan itself completed", addon.auctionScan.view.phase, "done")
    check("cooldown: kept apart from the time of the stored prices", db().fullScan.startedAt < prices.market(key()).full.at, true)
    -- five minutes after the request
    advance(300 - (time() - calledAt))
    footerC.scripts.OnUpdate(footerC, 1)
    local left = addon.auctionScan.cooldownLeft()
    check("cooldown: about ten minutes are left after five", left, 600)
    check("cooldown: the title stays readable", footerC.full.title.text, "Scan auction house")
    check("cooldown: the second line shows the rest", footerC.full.sub.text, "Available again in 10:00")
    check("cooldown: the button is locked", footerC.full.enabled, false)
    check("cooldown: the list rescan stays available", footerC.list.enabled, true)
    said, replicateCalls = {}, 0
    footerC.full.scripts.OnClick()
    SlashCmdList.FCSCAN("start")
    SlashCmdList.FCSCAN("full")
    check("cooldown: click and both chat commands send no request", replicateCalls, 0)
    check("cooldown: chat names the rest time", said[1] ~= nil and said[1]:find("blocked for another 10:00", 1, true) ~= nil, true)
    check("cooldown: the same message for each", #said, 3)
    check("cooldown: no scan state was entered", addon.auctionScan.run.state, "idle")
    -- the countdown ticks and frees the button by itself
    check("cooldown: the footer counts down while it runs", footerC.scripts.OnUpdate ~= nil, true)
    advance(300)
    footerC.scripts.OnUpdate(footerC, 1)
    check("cooldown: it counts down", footerC.full.sub.text, "Available again in 5:00")
    advance(299)
    footerC.scripts.OnUpdate(footerC, 1)
    check("cooldown: last second", footerC.full.sub.text, "Available again in 0:01")
    check("cooldown: still blocked a second before the end", footerC.full.enabled, false)
    advance(1)
    footerC.scripts.OnUpdate(footerC, 1)
    check("cooldown: free again at the end", footerC.full.enabled, true)
    check("cooldown: the normal second line returns", footerC.full.sub.text, "Capture prices for the whole auction house")
    check("cooldown: the countdown stops", footerC.scripts.OnUpdate, nil)
    SlashCmdList.FCSCAN("start")
    check("cooldown: a new request is sent after the end", replicateCalls, 1)
    fire("AUCTION_HOUSE_CLOSED")
    advance(1)

    -- /reload and another character: the state lives in the account-wide saved variable
    fire("AUCTION_HOUSE_SHOW")
    db().fullScan = { startedAt = time() - 300, endsAt = time() + 600, source = "own" }
    local saved, originalSlash = ForeverCraftPrices, SlashCmdList.FCSCAN
    local toc = assert(io.open("ForeverCraft/ForeverCraft_Forever.toc")):read("*a")
    check("reload: ForeverCraftPrices is an account-wide saved variable",
        toc:match("## SavedVariables:[^\n]*ForeverCraftPrices") ~= nil
        and toc:match("## SavedVariablesPerCharacter:[^\n]*ForeverCraftPrices") == nil, true)
    local reloaded = {}
    reloaded.ActionButton = addon.ActionButton
    assert(loadfile("tools/lib_foundation.lua"))(reloaded)
    local function loadAgain(name) assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", reloaded) end
    for _, name in ipairs({ "Locale", "ClientLocales", "CraftLocales", "GearLocales", "CollectionLocales", "GuideLocales",
        "PlanLocales", "ForeverDataLocales", "Prices", "Materials", "AuctionScan" }) do loadAgain(name) end
    ForeverCraftPrices = saved
    SlashCmdList.FCSCAN = originalSlash
    check("reload: the rest time survives", reloaded.auctionScan.cooldownLeft(), 600)
    reloaded.ui = addon.ui
    local footerR = reloaded.auctionScan.buildFooter(newFrame())
    check("reload: the button is locked with the rest time", footerR.full.enabled == false
        and footerR.full.sub.text == "Available again in 10:00", true)
    replicateCalls = 0
    reloaded.auctionScan.startFull()
    check("reload: no request", replicateCalls, 0)
    ForeverCraftPrices = saved
    fire("AUCTION_HOUSE_CLOSED")

    -- a full scan of another addon (Auctionator) starts the same cooldown
    db().fullScan = nil
    fire("AUCTION_HOUSE_SHOW")
    said, replicateCalls = {}, 0
    check("foreign: no cooldown before", addon.auctionScan.cooldownLeft(), 0)
    fire("REPLICATE_ITEM_LIST_UPDATE")           -- the mock list has entries; nobody of ours asked
    check("foreign: the event starts the cooldown", addon.auctionScan.cooldownLeft(), 900)
    check("foreign: it is marked as such", db().fullScan.source, "foreign")
    SlashCmdList.FCSCAN("start")
    check("foreign: our own start is blocked", replicateCalls, 0)
    fire("REPLICATE_ITEM_LIST_UPDATE")
    check("foreign: a second event does not extend it", addon.auctionScan.cooldownLeft(), 900)
    advance(901)
    check("foreign: expires after 15 minutes", addon.auctionScan.cooldownLeft(), 0)

    -- attempts without a list start nothing
    db().fullScan = nil
    replicateCalls = 0
    SlashCmdList.FCSCAN("start")
    advance(46)
    check("unsuccessful: a timeout starts no cooldown", db().fullScan, nil)
    fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
    check("unsuccessful: THROTTLED_SYSTEM_READY starts none", db().fullScan, nil)
    footerC.scripts.OnUpdate = footerC.scripts.OnUpdate or function() end
    fire("AUCTION_HOUSE_SHOW")
    check("unsuccessful: the button is usable again", footerC.full.enabled, true)
    local realCount = C_AuctionHouse.GetNumReplicateItems
    C_AuctionHouse.GetNumReplicateItems = function() return 0 end
    SlashCmdList.FCSCAN("start")
    advance(1)
    fire("REPLICATE_ITEM_LIST_UPDATE")
    advance(8)
    check("unsuccessful: an empty answer starts none", db().fullScan, nil)
    C_AuctionHouse.GetNumReplicateItems = realCount
    SlashCmdList.FCSCAN("start")
    check("unsuccessful: a retry is sent at once", replicateCalls, 3)
    -- a late answer of our own timed-out request confirms it with the request time
    advance(46)
    local sentAt = time() - 46
    fire("REPLICATE_ITEM_LIST_UPDATE")
    check("late own answer: counted from the request", db().fullScan ~= nil and db().fullScan.endsAt == sentAt + 900, true)
    check("late own answer: marked as own", db().fullScan.source, "own")
    db().fullScan = nil
    enforceCooldown = false
    fire("AUCTION_HOUSE_CLOSED")
end

-- a client without the calls
C_AuctionHouse = {}
fire("AUCTION_HOUSE_SHOW")
addon.auctionScan.startFull()
check("without the API nothing starts", addon.auctionScan.run.state, "idle")
SlashCmdList.FCSCAN("diag")
check("the diagnostic prints", #said > 5, true)

-- layering of the settings window against the side shopping list (source check: the mock has no draw order)
do
    local core = assert(io.open("ForeverCraft/Core.lua")):read("*a")
    local side = assert(io.open("ForeverCraft/SideShopping.lua")):read("*a")
    local build = core:match("local function buildSettings%(%).-settings:SetClampedToScreen")
    check("settings window is in a higher strata than the side list",
        build ~= nil and build:find('settings:SetFrameStrata%("FULLSCREEN_DIALOG"%)') ~= nil
        and side:find('panel:SetFrameStrata%("DIALOG"%)') ~= nil, true)
    check("settings window has a high frame level and an opaque backing",
        build ~= nil and build:find("settings:SetFrameLevel%(500%)") ~= nil and build:find("backing:SetColorTexture") ~= nil, true)
end

-- text parity of the new keys
local keys = { "scanButton", "scanListButton", "scanWaiting", "scanDone", "scanLast", "scanNever",
    "scanAborted", "scanNoData", "scanUnsupported", "scanBusy", "scanSkipped", "settingsPriceOrder", "settingsPriceOrderDetail",
    "settingsPriceOn", "settingsPriceOff", "settingsPriceMissing", "settingsTsmValue", "priceOwnScan", "pxMin", "pxHour",
    "pxDay", "pxAgeLine", "scanListDone", "scanStarted", "scanNotOpen", "scanFullSub", "scanListSub", "scanBarFull", "scanBarList",
    "scanBarDone", "scanBarFailed", "scanListEmpty", "scanNumSep", "scanSeconds", "scanNoAnswer", "scanNoEntries", "scanCooldownLeft", "scanCooldownChat" }
for _, locale in ipairs({ "enUS", "deDE", "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW", "itIT", "zhCN" }) do
    local missing = 0
    for _, name in ipairs(keys) do if rawget(addon.strings[locale], name) == nil then missing = missing + 1 end end
    check("all new keys in " .. locale, missing, 0)
end

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("ALL OK")
