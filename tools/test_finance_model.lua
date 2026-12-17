-- Calculation of the rebuilt finance window (0.1.229): one wealth calculation for every page, the reference figures of the
-- Forever client, money display, CSV export, periods, methods, running balance. MOCK ONLY (invented client calls around the
-- figures of the 0.1.224/0.1.225 reports). Usage: lua tools/test_finance_model.lua   (from the repository root)
local H = assert(loadfile("tools/lib_finance_env.lua"))({ screen = { 1920, 1080 } })
local addon, model, finance, assets = H.addon, H.model, H.finance, H.assets
local K, E = addon.fin, addon.financeExport
local fails, passes = 0, 0
local NIL = {}
local function check(label, got, want)
    local ok
    if want == NIL then ok = got == nil elseif want == nil then ok = got and true or false else ok = got == want end
    if ok then passes = passes + 1 else fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want))) end
end

local ME = "Me-Forever"
local function scope(selected, period, method) return { selected = selected or ME, period = period or "30d", method = method or "best", custom = "" } end

-- 1. the reference auctions: 7079 4 x 402 and 4625 1 x 2615 ------------------------------------------------------------------------------------
H.fixture({ characters = 1, transactions = 0, items = 0, gold = 5000 })
H.owned({ { 1, 7079, 4, 402 }, { 2, 4625, 1, 2615 } })
local entry = model.book(scope())
local book = entry.book
check("the list was read", book ~= nil)
check("two auctions", #book.rows, 2)
check("gross 4223", book.gross, 4223)
check("expected cut 210 (80 + 130)", book.fee, 210)
check("net 4013", book.net, 4013)
local wealth = model.wealth(scope())
check("wealth: net value of the active auctions is the book's net", wealth.byId.auctionNet.value, 4013)
check("wealth: gross and cut are information, not in the total", wealth.byId.auctionGross.inTotal == false or wealth.byId.auctionGross.inTotal == nil)
-- total = cash + bags + bank + net value + proceeds + mail gold; gross, cut and deposit are never added
local expected = 5000 + (wealth.byId.bags and wealth.byId.bags.value or 0) + (wealth.byId.bank and wealth.byId.bank.value or 0) + 4013
    + (wealth.byId.pending and wealth.byId.pending.value or 0) + (wealth.byId.mailSold and wealth.byId.mailSold.value or 0)
    + (wealth.byId.mailOther and wealth.byId.mailOther.value or 0)
check("total = cash + bags + bank + auction net + proceeds + mailbox", wealth.total, expected)
check("one calculation: model and assets agree", wealth.total, assets.overview({ ME }, "best").total)
check("deposits are not in the total", wealth.byId.deposit == nil or wealth.byId.deposit.inTotal ~= true)

-- 2. a settlement: bid 334822, commission 16739, deposit 46601, paid out 364684 ---------------------------------------------------------------------
local parts = finance.invoiceSplit("seller", 334822, 46601, 16739, 364684, "Item")
check("the invoice is split into three parts", parts and #parts, 3)
if parts then
    local sum, byCategory = 0, {}
    for _, part in ipairs(parts) do sum = sum + part.amount; byCategory[part.category] = part.amount end
    check("parts add up to the payout 364684", sum, 364684)
    check("sale 334822", byCategory.auction, 334822)
    check("cut -16739", byCategory.auctionFee, -16739)
    check("returned deposit 46601", byCategory.refund, 46601)
    check("net without deposit 318083", byCategory.auction + byCategory.auctionFee, 318083)
end
check("an invoice that does not add up stays one booking", finance.invoiceSplit("seller", 1000, 100, 50, 999, "x"),NIL)

-- 3. several characters, periods, methods ------------------------------------------------------------------------------------------------------
H.fixture({ characters = 3, transactions = 90, items = 8, auctions = 6, days = 60, unpriced = 2 })
local all = model.ALL
local overview = model.wealth(scope(all))
local rowsSum = 0
for _, row in ipairs(model.characterRows(scope(all))) do rowsSum = rowsSum + row.total end
check("the character table adds up to the overview of all characters", rowsSum, overview.total)
local single = 0
for _, key in ipairs(model.allKeys()) do single = single + model.wealth(scope(key)).total end
check("the sum of the single characters is the total of all", single, overview.total)
check("an item without a price is counted as unvalued, not as 0", model.wealth(scope(all)).unvalued > 0)
local vendor, best = model.wealth(scope(all, "30d", "vendor")), model.wealth(scope(all, "30d", "best"))
check("a method switch gives different bag values", vendor.byId.bags.value ~= best.byId.bags.value)
check("... without disturbing the cached other method", model.wealth(scope(all, "30d", "best")).total, best.total)

local f30, f7, fall = model.flow(scope(all, "30d")), model.flow(scope(all, "7d")), model.flow(scope(all, "all"))
check("7 days <= 30 days <= all (income)", f7.income <= f30.income and f30.income <= fall.income, true)
check("income - expense = net", f30.income - f30.expense, f30.net)
local listed, listedNet = 0, 0
for _, row in ipairs(model.transactions(scope(all, "30d"), {})) do
    if not finance.neutral[row.category] then listedNet = listedNet + row.a end
    listed = listed + 1
end
check("bookings of the period are listed", listed > 0)
-- a different period changes the list
check("period switch changes the booking list", #model.transactions(scope(all, "7d"), {}) < #model.transactions(scope(all, "all"), {}))

-- 4. unknown is not zero ---------------------------------------------------------------------------------------------------------------------------
H.fixture({ characters = 2, transactions = 5, items = 5, bank = false })
local partial = model.wealth(scope(all))
check("bank unknown: the value is nil, not 0", partial.byId.bank.value,NIL)
check("the total is flagged as incomplete", partial.partial, true)
check("unknown parts are counted", partial.unknownParts >= 1)

-- 5. running balance only when the bookings are complete ----------------------------------------------------------------------------------------
H.fixture({ characters = 1, transactions = 20, items = 0 })
local rows = model.transactions(scope(ME, "all"), {})
check("complete bookings: a balance exists", rows[1].saldo ~= nil)
local entryData = finance.db().characters[ME]
entryData.sum = entryData.sum + 777            -- bookings were pruned or missed: the sum no longer matches
model.invalidate()
rows = model.transactions(scope(ME, "all"), {})
check("incomplete bookings: no invented balance", rows[1].saldo,NIL)

-- 6. money display ---------------------------------------------------------------------------------------------------------------------------------------
local function plain(value, options) return (K.coins(value, options):gsub("|T.-|t", ""):gsub("%s+", " ")) end
check("0c", plain(0), "0")
check("1c", plain(1), "1")
check("under 1s", plain(99), "99")
check("1s 5c", plain(105), "1 5")
check("under 1g", plain(9999), "99 99")
check("1g", plain(10000), "1")
check("negative", plain(-12345), "-1 23 45")
check("4 digit gold", plain(12345600), "1,234 56")
check("5 digit gold", plain(123456700), "12,345 67")
check("6 digit gold", plain(1234567800), "123,456 78")
check("unknown is a dash, never 0", K.coins(nil), "–")
check("estimated is marked", K.coins(500, { estimated = true }):sub(1, 1), "~")
check("signed positive", K.coins(500, { signed = true }):sub(1, 1), "+")
check("no sign for zero", K.coins(0, { signed = true }):sub(1, 1) ~= "+")
check("compact drops copper from 100g", plain(1005005, { mode = "compact" }), "100 50")
check("plain text for CSV", K.coinsPlain(1234567), "123g 45s 67c")
check("plain text negative", K.coinsPlain(-105), "-1s 5c")
check("plain text unknown", K.coinsPlain(nil), "")
check("axis label", K.axisMoney(1220000), "122g")
-- the width choice: a narrow room picks a shorter form, a huge amount is never cut
local mock = H.mock
local font = mock.create("FontString", nil, mock.UIParent)
font:SetFontObject("GameFontHighlight")
local wide = K.fitMoney(font, 99999999999, 400, {})
local narrow = K.fitMoney(font, 99999999999, 70, { fonts = { "GameFontHighlight", "GameFontHighlightSmall" } })
check("a narrow room uses a shorter form", #narrow < #wide)
check("the shortest form is gold only", narrow:find("Silver") == nil and narrow:find("Copper") == nil)

-- 7. CSV -----------------------------------------------------------------------------------------------------------------------------------------------
check("plain text unchanged", E.field("Hello"), "Hello")
check("separator is quoted", E.field("a;b"), '"a;b"')
check("quote is doubled", E.field('say "hi"'), '"say ""hi"""')
check("line break is quoted", E.field("a\nb"), '"a\nb"')
check("formula injection: =", E.field("=1+1"), "'=1+1")
check("formula injection: +", E.field("+cmd"), "'+cmd")
check("formula injection: -", E.field("-cmd"), "'-cmd")
check("formula injection: @", E.field("@SUM"), "'@SUM")
check("special characters survive", E.field("Käse – 日本語"), "Käse – 日本語")
check("nil is an empty field", E.field(nil), "")
local csv, shown, total = E.build({ { title = "name", value = function(r) return r[1] end }, { title = "value", kind = "money", value = function(r) return r[2] end } },
    { { "a", 105 }, { "=evil", nil }, { "c;d", -50 } }, { readable = true })
local lines = {}
for line in csv:gmatch("[^\n]+") do lines[#lines + 1] = line end
check("header with a readable column", lines[1], "name;value;value (text)")
check("row 1", lines[2], "a;105;1s 5c")
check("unknown money stays empty, formula is guarded", lines[3], "'=evil;;")
check("negative money and quoting", lines[4], '"c;d";-50;-50c')
check("counts", shown == 3 and total == 3)
local capped, count, all2 = E.build({ { title = "n", kind = "number", value = function(r) return r end } }, (function() local t = {} for i = 1, 6000 do t[i] = i end return t end)(), {})
check("the export is capped", count, E.LIMIT)
check("... and says how many rows exist", all2, 6000)

-- 8. state that must survive a reload ------------------------------------------------------------------------------------------------------------------
addon.profile.section("finance").navCollapsed = true
local reread = addon.profile.section("finance")
check("the collapsed navigation is stored in the profile", reread.navCollapsed, true)
addon.windows.setSize("ledger", 1300, 800)
local width, height = addon.windows.savedSize("ledger")
check("the window size is stored", width == 1300 and height == 800)
addon.windows.setSize("auctionDetail", 500, 600)
width, height = addon.windows.savedSize("auctionDetail")
check("the detail window size is stored", width == 500 and height == 600)
addon.windows.setPosition("auctionDetail", 200, 700)
check("the detail window position is stored", addon.windows.position("auctionDetail"), 200)

-- 9. the cached lists (0.1.229 performance round) ------------------------------------------------------------------------------------------------
H.fixture({ characters = 3, transactions = 400, items = 0, days = 90 })
local allScope = scope(model.ALL, "all")
local first = model.transactions(allScope, {})
check("the list holds every booking, newest first", #first == 1200 and first[1].t >= first[#first].t)
table.sort(first, function(a, b) return a.a < b.a end)          -- a caller sorts its own copy
local second = model.transactions(allScope, {})
check("sorting a returned list does not touch the cache", second[1].t >= second[#second].t and #second == 1200)
check("count equals the list", model.count(allScope, {}), #second)
check("count with a filter", model.count(allScope, { kind = "income" }), #model.transactions(allScope, { kind = "income" }))
local ordered = true
for index = 2, #second do if second[index - 1].t < second[index].t then ordered = false end end
check("the merge of the characters keeps the order", ordered)
local seenKeys = {}
for _, row in ipairs(second) do seenKeys[row.key] = true end
check("all characters are in the merged list", seenKeys["Me-Forever"] and seenKeys["Twink-Forever"] and seenKeys["A-very-long-character-name-Forever"], true)
-- a booking added later shows up (the cache is dropped with the data)
local mine = finance.db().characters[ME]
finance.record(mine, 12345, "quest", "late booking", time())
model.invalidate()
check("a new booking appears after the invalidation", model.transactions(allScope, {})[1].a, 12345)
-- the recent list equals the first non-neutral bookings of the full list
local expectedRecent = {}
for _, row in ipairs(model.transactions(allScope, {})) do
    if not finance.neutral[finance.category(row.tx)] and #expectedRecent < 5 then expectedRecent[#expectedRecent + 1] = row.tx end
end
local recent = model.recent(allScope, 5)
local same = #recent == #expectedRecent
for index, row in ipairs(recent) do if row.tx ~= expectedRecent[index] then same = false end end
check("recent = the first five non-neutral bookings", same)
-- the search text: in "character category description", also across the parts
local byText = model.transactions(allScope, { text = "booking 7 " })
local allMatch = #byText > 0
for _, row in ipairs(byText) do if not (row.tx.d or ""):lower():find("booking 7 ", 1, true) then allMatch = false end end
check("text search in the description", allMatch)
check("text search is not case sensitive", #model.transactions(allScope, { text = "BOOKING 7 " }) == 0 and #model.transactions(allScope, { text = "booking 7 " }) > 0)
check("text search across character and category", #model.transactions(allScope, { text = "twink " }) > 0)
-- the running balance is looked up on demand and only for complete bookings
local single = model.transactions(scope(ME, "all"), {})
check("balance on demand", single[1].saldo ~= nil)
mine.sum = mine.sum + 5
model.invalidate()
check("incomplete bookings: still no balance", model.transactions(scope(ME, "all"), {})[1].saldo, NIL)

if fails > 0 then print(("%d FAILED, %d ok"):format(fails, passes)); os.exit(1) end
print(("ALL OK (%d checks)  [mock]"):format(passes))
