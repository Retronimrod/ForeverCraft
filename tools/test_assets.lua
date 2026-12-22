-- 0.1.225: assets overview (Assets.lua), invoice bookkeeping (Finance.lua), market bound fee (Economy.lua) and the
-- mailbox part of the diagnosis, against the real figures reported from the Forever client (build 71427).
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

reset()
check("nothing read: unknown, not zero", assets.auctions("Me-Forever", prices.marketKey()), nil)
local before = assets.overview({ "Me-Forever" }, "best")
check("unknown auction net is nil", before.byId.auctionNet.value, nil)
check("unknown state", before.byId.auctionNet.state, "unknown")
check("unknown parts counted in the total", before.unknownParts > 0, true)
check("gold is known", before.byId.money.value, 5000)

-- reference from the client: commodity 7079, quantity 4, buyoutAmount 402 (unit price); 4625, quantity 1, 2615
owned = { auction(1, 7079, 4, 402), auction(2, 4625, 1, 2615) }
openAuctionHouse()
fire("OWNED_AUCTIONS_UPDATED")
local a = assets.auctions("Me-Forever", prices.marketKey())
check("two active auctions", a.active, 2)
check("gross of both: 4 x 402 + 2615", a.gross, 4223)
check("the full scan agrees: 1608 for 4 pieces", 4 * 402, 1608)
check("cut 5 %, rounded down per auction", a.fee, math.floor(1608 * 0.05) + math.floor(2615 * 0.05))
check("net = gross - cut", a.net, 4223 - 80 - 130)

-- other kinds
owned = { auction(1, 14046, 3, 900), auction(2, 1414, 1, 700), auction(3, 7079, 2, nil), auction(4, 99999, 5, 100) }
fire("OWNED_AUCTIONS_UPDATED")
a = assets.auctions("Me-Forever", prices.marketKey())
check("non-commodity with quantity above 1 is unconfirmed", a.unconfirmed, 2)
check("... and not valued", a.gross, 700)
check("single item of quantity 1 is counted", a.active, 1)
check("unknown commodity state with quantity above 1 is unconfirmed (item 99999 is among the 2)", a.unconfirmedRaw, 1000)
check("no buyout apart", a.noBuyout, 1)
local view = assets.overview({ "Me-Forever" }, "best")
check("unconfirmed counted for the view", view.flags.unconfirmed, 2)
check("net row partly unconfirmed", view.byId.auctionNet.state, "partial")

-- expiry
owned = { auction(1, 7079, 4, 402, { timeLeftSeconds = 600 }), auction(2, 4625, 1, 2615, { timeLeftSeconds = 7200 }) }
fire("OWNED_AUCTIONS_UPDATED")
advance(1000)
a = assets.auctions("Me-Forever", prices.marketKey())
check("an expired auction is not an asset", a.active, 1)
check("... it is counted as expired", a.expired, 1)
check("band without exact time is marked estimated", assets.normalize(
    { itemKey = { itemID = 4625 }, quantity = 1, buyoutAmount = 5, status = 0, timeLeft = 2 }, time()).leftEstimated, true)

-- a complete empty list replaces, an incomplete one does not
owned = {}
fire("OWNED_AUCTIONS_UPDATED")
check("complete empty list replaces the stock", assets.auctions("Me-Forever", prices.marketKey()).active, 0)
owned = { auction(1, 7079, 4, 402), auction(2, 4625, 1, 2615) }
fire("OWNED_AUCTIONS_UPDATED")
local good = assets.auctions("Me-Forever", prices.marketKey()).gross
local readInfo = C_AuctionHouse.GetOwnedAuctionInfo
C_AuctionHouse.GetOwnedAuctionInfo = function(index) if index == 2 then return nil end return owned[index] end
fire("OWNED_AUCTIONS_UPDATED")
check("an incomplete read keeps the valid data", assets.auctions("Me-Forever", prices.marketKey()).gross, good)
check("... and notes the failure", assets.auctions("Me-Forever", prices.marketKey()).failedWhy, "incomplete")
C_AuctionHouse.GetNumOwnedAuctions = function() return nil end
fire("OWNED_AUCTIONS_UPDATED")
check("a failed count keeps the data", assets.auctions("Me-Forever", prices.marketKey()).gross, good)
C_AuctionHouse.GetNumOwnedAuctions = function() return #owned end
C_AuctionHouse.GetOwnedAuctionInfo = readInfo
-- closed auction house: an empty answer cannot wipe anything
fire("AUCTION_HOUSE_CLOSED")
owned = {}
fire("OWNED_AUCTIONS_UPDATED")
check("closing the house keeps the stock; events while closed are ignored", assets.auctions("Me-Forever",
    prices.marketKey()).gross, good)
check("data is shown outside the auction house", assets.overview({ "Me-Forever" }, "best").byId.auctionNet.value, 4013)
-- one query on opening, none in the background
local asked = 0
C_AuctionHouse.QueryOwnedAuctions = function() asked = asked + 1 end
fire("AUCTION_HOUSE_SHOW")
advance(2)
check("one request when the auction house opens", asked, 1)
advance(3600)
check("no background requests", asked, 1)

-- cancel
owned = { auction(1, 7079, 4, 402), auction(2, 4625, 1, 2615) }
assets.setOpen(true)
fire("OWNED_AUCTIONS_UPDATED")
assets.markCancelled(2)
a = assets.auctions("Me-Forever", prices.marketKey())
check("a cancelled auction leaves the active value", a.gross, 1608)
check("... and is counted as cancelled", a.cancelled, 1)

-- markets and characters stay apart
local market = prices.marketKey()
UnitFactionGroup = function() return "Alliance" end
ForeverCraftPrices = nil
prices.invalidate()
check("other market: nothing read there", assets.auctions("Me-Forever", prices.marketKey()), nil)
UnitFactionGroup = function() return "Horde" end
ForeverCraftPrices = nil
prices.invalidate()
check("back in the first market the data is there", assets.auctions("Me-Forever", market).gross, 1608)
check("another character has none", assets.auctions("Twink-Forever", market), nil)
character = "Twink-Forever"
owned = { auction(9, 7079, 10, 300) }
fire("OWNED_AUCTIONS_UPDATED")
check("switching character: own data", assets.auctions("Twink-Forever", market).gross, 3000)
check("... the first one is untouched", assets.auctions("Me-Forever", market).gross, 1608)
check("both together in the overview", assets.overview({ "Me-Forever", "Twink-Forever" }, "best").byId.auctionGross.value, 4608)
character = "Me-Forever"

-- invoices: eight real ones ----------------------------------------------------------------------------------------
-- quantity, gross (bid), deposit, cut (consignment), payout
local invoices = { { 6, 3600, 120, 180, 3540 }, { 1, 1009, 200, 50, 1159 }, { 1, 21598, 1, 1079, 20520 },
    { 8, 6000, 1200, 300, 6900 }, { 1, 5700, 80, 285, 5495 }, { 45, 22275, 3600, 1113, 24762 },
    { 17, 17000, 3400, 850, 19550 }, { 95, 257640, 38000, 12882, 282758 } }
local gross, cut, deposit, payout = 0, 0, 0, 0
for _, row in ipairs(invoices) do
    gross, cut, deposit, payout = gross + row[2], cut + row[4], deposit + row[3], payout + row[5]
    check("payout = bid + deposit - cut (" .. row[2] .. ")", row[2] + row[3] - row[4], row[5])
    check("cut = floor(bid * 5 / 100) (" .. row[2] .. ")", math.floor(row[2] * 5 / 100), row[4])
end
check("gross total", gross, 334822)
check("cut total", cut, 16739)
check("deposit total", deposit, 46601)
check("net without deposit", gross - cut, 318083)
check("real payout", payout, 364684)
reset()
for _, row in ipairs(invoices) do addon.RecordAuctionInvoice(row[2], row[3], row[4], row[5]) end
check("eight invoices establish the 5 % cut", addon.MeasuredAuctionCut(), 5)
ForeverCraftDB.auctionCutPercent = nil
for _, row in ipairs(invoices) do
    check("AuctionFee follows the client's rounding (" .. row[2] .. ")", addon.AuctionFee(row[2]), row[4])
end
local multiplier, status = addon.AuctionCut()
check("the measured cut is used", status, "measured")
check("multiplier", math.floor(multiplier * 100 + 0.5), 95)

-- the measurement is bound to its market
UnitFactionGroup = function() return "Alliance" end
ForeverCraftPrices = nil
prices.invalidate()
check("another market: no measured cut", addon.MeasuredAuctionCut(), nil)
check("an invoice of the other market counts once there", addon.RecordAuctionInvoice(3600, 120, 180, 3540), true)
UnitFactionGroup = function() return "Horde" end
ForeverCraftPrices = nil
prices.invalidate()
check("the first market keeps its samples", addon.MeasuredAuctionCut(), 5)
check("the same invoice opened again counts once", addon.RecordAuctionInvoice(3600, 120, 180, 3540), false)

-- bookkeeping: deposit is not income ---------------------------------------------------------------------------------
reset()
local entry = finance.character("Me-Forever")
money = 100000
finance.moneyChanged(money)
local function book(row)
    local parts = finance.invoiceSplit("seller", row[2], row[3], row[4], row[5], "Item")
    finance.expect("auction", 1, row[5], "Item", 5, parts)
    money = money + row[5]
    finance.moneyChanged(money)
    return parts
end
local parts = finance.invoiceSplit("seller", 1009, 200, 50, 1159, "Item")
local partSum = 0
for _, part in ipairs(parts) do partSum = partSum + part.amount end
check("the parts add up to the payout", partSum, 1159)
check("sale, cut and returned deposit", #parts, 3)
check("no split for an invoice that does not add up", finance.invoiceSplit("seller", 1009, 200, 50, 1000, "x"), nil)
check("no split for a pending invoice", finance.invoiceSplit("seller_temp_invoice", 1009, 200, 50, 0, "x"), nil)
for _, row in ipairs(invoices) do book(row) end
local summary = finance.summary({ "Me-Forever" }, { from = clock - 86400, to = clock + 1 })
check("income 'auction' is the gross sale", summary.income.auction, gross)
check("the cut is an expense of its own", summary.expense.auctionFee, cut)
check("the returned deposit is a refund, not a sale", summary.income.refund, deposit)
check("the money total is the real payout", summary.totalIncome - summary.totalExpense, payout)
check("the reconciliation holds", finance.reconcile(entry, money), 0)

-- mailbox ----------------------------------------------------------------------------------------------------------
local mails = {}
local function mail(subject, amount, items, invoice) return { subject = subject, money = amount, items = items or 0, invoice = invoice } end
local total = 0
GetInboxNumItems = function() return #mails, total > 0 and total or #mails end
GetInboxHeaderInfo = function(i) local m = mails[i] return nil, nil, "Sender", m.subject, m.money, 0, 1, m.items end
GetInboxInvoiceInfo = function(i) if mails[i].invoice then return unpack(mails[i].invoice) end end
local function invoiceMail(row, name)
    return mail("Auction successful: Cloth", row[5], 0, { "seller", name, "Buyer", row[2], row[2], row[3], row[4], 0, 0, 0, row[1] })
end
reset()
mails = {}
for _, row in ipairs(invoices) do mails[#mails + 1] = invoiceMail(row, "Cloth") end
fire("MAIL_SHOW")
fire("MAIL_INBOX_UPDATE")
fire("MAIL_INBOX_UPDATE")
fire("MAIL_INBOX_UPDATE")
local m = assets.mail("Me-Forever")
check("triple event: the snapshot is the same", m.soldMails, 8)
check("mail money is the money really in the mails", m.soldMoney, payout)
check("invoice gross", m.gross, gross)
check("returned deposits", m.deposit, deposit)
check("cut", m.fee, cut)
check("snapshot complete", m.complete, true)
-- the item name arrives later: still eight
for _, mm in ipairs(mails) do mm.invoice[2] = nil end
fire("MAIL_INBOX_UPDATE")
for _, mm in ipairs(mails) do mm.invoice[2] = "Cloth" end
fire("MAIL_INBOX_UPDATE")
check("late item names do not create more invoices", assets.mail("Me-Forever").soldMails, 8)
addon.auctionDiag.collect()
local report = addon.auctionDiag.text()
local count = 0
for _ in report:gmatch("\n  mail %d+: seller:") do count = count + 1 end
check("the diagnosis lists each invoice once (8 mails)", count, 8)
check("mails loaded 8 of 8", report:find("mails loaded 8 of 8", 1, true) ~= nil, true)
-- two real sales with identical figures stay two
local samplesBefore = #ForeverCraftDB.auctionCutSamples
mails = { invoiceMail(invoices[1], "Cloth"), invoiceMail(invoices[1], "Cloth") }
fire("MAIL_INBOX_UPDATE")
m = assets.mail("Me-Forever")
check("identical real sales are two mails", m.soldMails, 2)
check("... and twice the money", m.soldMoney, 2 * 3540)
check("for the fee measurement the same figures are one sample", #ForeverCraftDB.auctionCutSamples, samplesBefore)
-- partly loaded mailbox
total = 5
mails = { invoiceMail(invoices[1], "Cloth"), mail("Hello", 7, 0) }
fire("MAIL_INBOX_UPDATE")
m = assets.mail("Me-Forever")
check("partial: marked incomplete", m.complete, false)
check("partial: other money as loaded", m.otherMoney, 7)
local ov = assets.overview({ "Me-Forever" }, "best")
check("partial: flagged for the view", ov.flags.incompleteMail, true)
check("partial: state partial", ov.byId.mailSold.state, "partial")
total = 0
-- taking one message
mails = { invoiceMail(invoices[1], "Cloth"), invoiceMail(invoices[2], "Aqua") }
fire("MAIL_INBOX_UPDATE")
assets.markTaken(1)
check("taking one: its money is gone at once", assets.mail("Me-Forever").soldMoney, 1159)
mails = { invoiceMail(invoices[2], "Aqua") }
fire("MAIL_INBOX_UPDATE")
check("... and the next event confirms it", assets.mail("Me-Forever").soldMoney, 1159)
mails = { invoiceMail(invoices[2], "Aqua"), mail("Gift", 500, 0) }
fire("MAIL_INBOX_UPDATE")
assets.markTaken(1) assets.markTaken(2)
check("taking everything", assets.mail("Me-Forever").soldMoney + assets.mail("Me-Forever").otherMoney, 0)
mails = {}
fire("MAIL_INBOX_UPDATE")
check("an empty mailbox is a real zero", assets.mail("Me-Forever").soldMoney, 0)
-- closed mailbox: events are ignored
fire("MAIL_CLOSED")
mails = { invoiceMail(invoices[1], "Cloth") }
fire("MAIL_INBOX_UPDATE")
check("no snapshot while the mailbox is closed", assets.mail("Me-Forever").soldMoney, 0)

-- proceeds on their way ----------------------------------------------------------------------------------------------
local function snapshotOf(list) owned = list assets.setOpen(true) fire("OWNED_AUCTIONS_UPDATED") assets.setOpen(false) end
reset()
-- the sales that were shown one by one: 24, 2, 2, 3, 5, 9 and 50 pieces at 2712 each = one invoice for 95 pieces
local soldList = {}
for i, quantity in ipairs({ 24, 2, 2, 3, 5, 9, 50 }) do
    -- a sold entry gives the total of the sold pieces, not the price of one
    soldList[#soldList + 1] = auction(i, 14048, quantity, quantity * 2712, { status = 1 })
end
snapshotOf(soldList)
a = assets.auctions("Me-Forever", prices.marketKey())
check("seven sold auctions", a.sold, 7)
check("sold gross: 95 pieces at 2712", a.soldGross, 257640)
local soldCut = 0
for _, quantity in ipairs({ 24, 2, 2, 3, 5, 9, 50 }) do soldCut = soldCut + math.floor(quantity * 2712 * 5 / 100) end
check("sold net with the 5 % cut per sale", a.soldNet, 257640 - soldCut)
local pending = assets.pending(a, nil)
check("pending counted from the sold auctions", pending.count, 7)
check("... flagged unconfirmed", pending.unconfirmed, true)
ov = assets.overview({ "Me-Forever" }, "best")
local totalBefore = ov.total
check("pending is part of the total", ov.byId.pending.value, a.soldNet)
-- the one common invoice arrives; the mailbox was read AFTER the list
advance(60)
mails = { invoiceMail(invoices[8], "Runecloth Bolt") }
assets.setOpen(nil, true)
fire("MAIL_INBOX_UPDATE")
ov = assets.overview({ "Me-Forever" }, "best")
check("delivered: the stale sold entries are not added again", ov.byId.pending.value, 0)
check("... the money counts once, from the mailbox", ov.byId.mailSold.value, 282758)
check("... the double counting risk is reported", ov.flags.duplicateRisk, true)
check("the total moved by the mailbox money only", ov.total, totalBefore - a.soldNet + 282758)
-- temp invoices win over sold auctions, never both
reset()
snapshotOf(soldList)
mails = { mail("Auction successful: Cloth", 0, 0, { "seller_temp_invoice", "Cloth", "Buyer", 5000, 5000, 200, 250, 1, 14, 30, 5 }) }
assets.setOpen(nil, true)
fire("MAIL_INBOX_UPDATE")
pending = assets.pending(assets.auctions("Me-Forever", prices.marketKey()), assets.mail("Me-Forever"))
check("a pending invoice is counted by its figures", pending.value, 5000 + 200 - 250)
check("the sold auctions are not added on top", pending.notAdded, 7)
check("risk recognised", pending.duplicateRisk, true)
-- sold entries that are too old are not proceeds
reset()
snapshotOf({ auction(1, 7079, 4, 1608, { status = 1 }) })
advance(3 * 3600)
check("a sold entry older than the delivery time is unknown, not money", assets.auctions("Me-Forever",
    prices.marketKey()).sold, 0)

-- total: no double counting, gross and net never together ---------------------------------------------------------------
reset()
money = 5000
snapshotOf({ auction(1, 7079, 4, 402), auction(2, 4625, 1, 2615) })
mails = { invoiceMail(invoices[2], "Aqua"), mail("Gift", 500, 0) }
assets.setOpen(nil, true)
fire("MAIL_INBOX_UPDATE")
ov = assets.overview({ "Me-Forever" }, "best")
check("net 4013", ov.byId.auctionNet.value, 4013)
check("gross is shown but not in the total", ov.byId.auctionGross.inTotal, false)
check("total = gold + net + mail money; bank unknown is left out", ov.total, 5000 + 4013 + 1159 + 500)
check("bank is unknown, not zero", ov.byId.bank.value, nil)
check("the unknown bank is counted as an unknown part", ov.unknownParts >= 1, true)
check("other mail money apart", ov.byId.mailOther.value, 500)

-- optional addons missing ----------------------------------------------------------------------------------------------
check("no TSM, Auctionator or Auctioneer needed", TSM_API == nil and Auctionator == nil and AucAdvanced == nil, true)

-- module off and on --------------------------------------------------------------------------------------------------------
local listening
for _, frame in ipairs(frames) do
    if frame.events.OWNED_AUCTIONS_UPDATED and frame.events.AUCTION_HOUSE_CLOSED and frame.events.MAIL_CLOSED then
        listening = frame
    end
end
check("the assets frame listens", listening ~= nil, true)
addon.modules.set("finance", false)
check("switched off: events released", listening.events.OWNED_AUCTIONS_UPDATED, nil)
addon.modules.set("finance", true)
check("switched on: events registered again", listening.events.OWNED_AUCTIONS_UPDATED, true)
check("data survives off and on", assets.auctions("Me-Forever", prices.marketKey()) ~= nil, true)

-- reload: everything is in the saved variables
local saved = ForeverCraftFinance
assets.setOpen(false, false)
check("saved under the finance variable, per character and market", type(saved.assets["Me-Forever"].markets[prices.marketKey()].list), "table")
check("no names or texts stored in the mailbox snapshot", saved.assets["Me-Forever"].mail.list[1].subject == nil
    and saved.assets["Me-Forever"].mail.list[1].sender == nil, true)

-- the pane: unknown stays unknown, known values are shown, every key has a text -----------------------------------------
load("AssetLocales")
load("FinanceAssets")
local gold, grey, white = { 1, 0.82, 0 }, { 0.6, 0.6, 0.6 }, { 1, 1, 1 }
local ui = { panel = newFrame, text = function() return newFrame() end,
    sectionHeading = function() local f = newFrame() f.SetHeaderText = function(self, t) self.header = t end return f end }
local function paneFor() return addon.CreateAssetsPane(newFrame(), { ui = ui, colors = { gold = gold, grey = grey, white = white,
    green = white, red = white }, money = function(c) return c .. "c" end }) end
reset()
local pane = paneFor()
pane.update({ "Me-Forever" }, "best", 600)
local byId = {}
for _, row in ipairs(pane.rows) do if row.spec.id then byId[row.spec.id] = row end end
check("unknown value shows the word, not 0", byId.auctionNet.value.text, "unknown")
check("unknown bank shows the word", byId.bank.value.text, "unknown")
check("the known gold is shown", byId.money.value.text, "5000c")
snapshotOf({ auction(1, 7079, 4, 402), auction(2, 4625, 1, 2615) })
pane.update({ "Me-Forever" }, "best", 600)
check("net value shown", byId.auctionNet.value.text, "4013c")
check("gross shown as information", byId.auctionGross.value.text, "4223c")
check("count shown", byId.auctionCount.value.text, "2")
check("tooltip explains the net value", byId.auctionNet.tip[1] ~= nil and byId.auctionNet.tip[1] ~= "assetsTip_auctionNet", true)
check("tooltip shows the calculation", byId.auctionNet.tip[2]:find("4223c", 1, true) ~= nil, true)
for _, locale in ipairs({ "enUS", "deDE", "frFR", "zhCN" }) do
    local catalog = addon.strings[locale]
    local missing = 0
    for key in pairs(addon.strings.enUS) do
        if key:match("^assets") or key == "financeSection_assets" then
            if catalog[key] == nil then missing = missing + 1 end
        end
    end
    check("no asset text missing in " .. locale, missing, 0)
end
check("German text", addon.strings.deDE.assetsRow_money, "Verfügbares Gold")

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("ALL OK")
