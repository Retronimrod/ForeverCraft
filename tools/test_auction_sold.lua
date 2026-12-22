-- Sold auctions and the fixed "My auctions" page (0.1.229 bugfix). The figures are the ones of a real client report:
-- an Essence auction of 5 was sold in part (sold 4 for 120332, 1 still listed at 30083, BOTH with the same auction
-- number) and a Mooncloth was sold for 454084. MOCK ONLY: no client, no real fonts.
-- Usage: lua tools/test_auction_sold.lua   (from the repository root)
local H = assert(loadfile("tools/lib_finance_env.lua"))({ screen = { 1920, 1080 } })
local G = assert(loadfile("tools/lib_geometry.lua"))(H.mock)
local addon, mock, assets, prices = H.addon, H.mock, H.assets, H.prices
local fails, passes = 0, 0
local function check(label, got, want)
    local ok
    if want == nil then ok = got == nil else ok = got == want end
    if ok then passes = passes + 1
    else fails = fails + 1 print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want))) end
end

H.items[16203] = { name = "Greater Eternal Essence", value = 1000, class = 7 }
H.items[16204] = { name = "Illusion Dust", value = 300, class = 7 }
H.items[14343] = { name = "Small Brilliant Shard", value = 500, class = 7 }
H.items[14342] = { name = "Mooncloth", value = 4000, class = 7 }

local ESSENCE, DUST, SHARD, CLOTH = 16203, 16204, 14343, 14342
local function sold(id, item, quantity, total, left)
    return { id, item, quantity, total, extra = { status = 1, timeLeftSeconds = left } }
end
local function screenshot()
    return {
        sold(100, ESSENCE, 4, 120332, 3536),
        sold(103, CLOTH, 1, 454084, 2829),
        { 100, ESSENCE, 1, 30083 },
        { 101, DUST, 5, 1301 },
        { 102, SHARD, 1, 6088 },
    }
end
local function auctions() return assets.auctions("Me-Forever", prices.marketKey()) end
local function book() return assets.book("Me-Forever", nil, time()) end
local function rowOf(rows, item, state)
    for _, row in ipairs(rows) do if row.itemID == item and row.state == state then return row end end
end

-- 1. price meaning ---------------------------------------------------------------------------------------------------
H.fixture({ characters = 1 })
H.owned(screenshot())
local a = auctions()
check("active auctions", a.active, 3)
check("active items", a.quantity, 7)
check("active gross", a.gross, 42676)
check("active fees", a.fee, 2133)
check("active net", a.net, 40543)
check("sold auctions", a.sold, 2)
check("sold gross is what was delivered, not multiplied", a.soldGross, 574416)
check("sold net", a.soldNet, 545696)
local b = book()
check("pending proceeds", b.pending.value, 545696)
check("overview uses the same figure", assets.overview({ "Me-Forever" }, "best").byId.pending.value, 545696)
local essence = rowOf(b.rows, ESSENCE, "sold")
check("sold essence unit", essence.unit, 30083)
check("sold essence gross", essence.gross, 120332)
check("sold essence fee", essence.fee, 6016)
check("sold essence net", essence.net, 114316)
check("sold essence quantity", essence.quantity, 4)
check("sold essence meaning", essence.semantics, "total")
local cloth = rowOf(b.rows, CLOTH, "sold")
check("sold cloth net", cloth.net, 431380)
check("sold cloth fee", cloth.fee, 22704)
check("sold cloth unit", cloth.unit, 454084)
local rest = rowOf(b.rows, ESSENCE, "active")
check("the rest of the same auction is its own row", rest.quantity, 1)
check("... with the unit meaning", rest.semantics, "unit")
check("... and its own key", rest.uid ~= essence.uid, true)

-- both readings of the price field, chosen by what the client confirmed
local function meaning(status, commodity, quantity, raw)
    local r = assets.price({ status = status, commodity = commodity, quantity = quantity, buyout = raw })
    return tostring(r.total) .. "/" .. tostring(r.unit) .. "/" .. r.semantics
end
check("active commodity: per piece", meaning("active", true, 4, 402), "1608/402/unit")
check("sold commodity: total", meaning("sold", true, 4, 1608), "1608/402/total")
check("sold single piece: both readings equal", meaning("sold", false, 1, 700), "700/700/single")
check("sold non-commodity stack: unknown", meaning("sold", false, 4, 1608), "nil/nil/unknown")
check("sold, class unknown, stack: unknown", meaning("sold", nil, 4, 1608), "nil/nil/unknown")
check("active non-commodity stack: unknown", meaning("active", false, 4, 402), "nil/nil/unknown")

-- a list stored by the previous version (total multiplied) is priced again from the raw field
local state = assets.store("Me-Forever").markets[prices.marketKey()]
for _, record in ipairs(state.list) do
    if record.status == "sold" then record.priceRule, record.total, record.unit = nil, record.buyout * record.quantity, record.buyout end
end
check("stored list of the old version is corrected", auctions().soldNet, 545696)

-- a sold entry whose meaning is unclear is neither counted nor shown as a lower bound
C_AuctionHouse.GetItemKeyInfo = function() return { isCommodity = false } end
H.owned({ sold(200, ESSENCE, 4, 120332, 3000) })
C_AuctionHouse.GetItemKeyInfo = function() return { isCommodity = true } end
b = book()
check("unclear sale: not counted", b.pending.value, 0)
check("unclear sale: reported as unclear", b.pending.notAdded, 1)

-- 2. cost lots of a partly sold auction ------------------------------------------------------------------------------
H.fixture({ characters = 1 })
ForeverCraftCosts = nil
assets.recordCostLot(ESSENCE, 5, 20000, "purchase")
H.owned({ { 300, ESSENCE, 5, 30083 } })
local market = prices.marketKey()
local costing = addon.costing
local reserved = costing.reservation("Me-Forever", market, 300)
check("five pieces reserved", reserved and reserved.covered, 5)
H.advance(30)
H.owned({ sold(300, ESSENCE, 4, 120332, 3536), { 300, ESSENCE, 1, 30083 } })
local kept, gone = costing.reservation("Me-Forever", market, 300), costing.reservation("Me-Forever", market, "300:sold")
check("the rest keeps one piece", kept and kept.covered, 1)
check("the sold part holds four", gone and gone.covered, 4)
check("... with their cost", gone and gone.total, 80000)
b = book()
check("sold row uses its own cost", rowOf(b.rows, ESSENCE, "sold").cost.total, 80000)
check("sold row profit", rowOf(b.rows, ESSENCE, "sold").profit, 34316)
check("active row uses its own cost", rowOf(b.rows, ESSENCE, "active").cost.total, 20000)

-- 3. invoices of delivered sales -------------------------------------------------------------------------------------
H.fixture({ characters = 1 })
H.owned(screenshot())
H.advance(60)
local mails = { { money = 114316 + 40, invoice = { "seller", "Essence", "Buyer", 120332, 120332, 40, 6016, 0, 0, 0, 4 } } }
GetInboxNumItems = function() return #mails, #mails end
GetInboxHeaderInfo = function(i) return nil, nil, "S", "Auction successful: x", mails[i].money, 0, 1, 0 end
GetInboxInvoiceInfo = function(i) return unpack(mails[i].invoice) end
assets.setOpen(nil, true)
H.fire("MAIL_INBOX_UPDATE")
assets.setOpen(nil, false)
b = book()
check("a delivered sale is not counted twice", b.pending.value, 545696 - 114356)
check("... and the remainder is flagged as a lower bound", b.pending.ambiguous, true)
GetInboxNumItems = function() return 0, 0 end

-- 4. payout times ----------------------------------------------------------------------------------------------------
H.fixture({ characters = 1 })
H.owned(screenshot())
b = book()
local function time_(item, state_) return (assets.timeOf(rowOf(b.rows, item, state_), 0)) end
check("payout time of the essence", time_(ESSENCE, "sold"), "58m to payout")
check("payout time of the cloth", time_(CLOTH, "sold"), "47m to payout")
check("active time", time_(ESSENCE, "active"), "11h 6m")
H.owned({ { 400, CLOTH, 1, 454084, extra = { status = 1, timeLeftSeconds = false } } })
b = book()
check("no payout time: unknown, not invented", time_(CLOTH, "sold"), "unknown")
H.owned({ { 401, CLOTH, 1, 454084, extra = { status = 1, timeLeftSeconds = false, timeLeft = 1 } } })
b = book()
check("only a rough band: no payout time", time_(CLOTH, "sold"), "unknown")

-- 5. missing and estimated cost --------------------------------------------------------------------------------------
H.fixture({ characters = 1 })
H.items[ESSENCE].unpriced = true
H.owned({ { 500, ESSENCE, 1, 30083 } })
b = book()
check("no cost basis: nothing invented", rowOf(b.rows, ESSENCE, "active").profit, nil)
check("... counted as unknown", b.costUnknown, 1)
ForeverCraftDB.priceSeen = { [ESSENCE] = time() }
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) if id == ESSENCE then return 29998 end end,
    GetAuctionAgeByItemID = function() return 0 end } } }
prices.invalidate()
b = book()
local estimated = rowOf(b.rows, ESSENCE, "active")
check("estimate from the market price", estimated.cost.total, 29998)
check("... flagged", estimated.profitKind, "estimated")
check("... traceable", estimated.cost.trace and estimated.cost.trace.unit, 29998)
Auctionator, ForeverCraftDB.priceSeen = nil, nil
H.items[ESSENCE].unpriced = nil
prices.invalidate()

-- reference item of the earlier releases
H.owned({ { 600, 7079, 4, 402 } })
check("7079: four at 402", auctions().gross, 1608)

-- 6. the page --------------------------------------------------------------------------------------------------------
local function fresh(width, height)
    H.fixture({ characters = 1 })
    addon.profile.section("finance").navCollapsed = false
    addon.profile.section("finance").auctionFiguresHidden = nil
    H.owned(screenshot())
    local page = H.build(width, height)
    H.go(page, "myAuctions")
    return page, page.pages.myAuctions
end
local function visibleRows(view)
    local count = 0
    for _, row in ipairs(view.grid.rows) do if row:IsShown() then count = count + 1 end end
    return count
end
for _, size in ipairs({ { 836, 474 }, { 1186, 694 }, { 1786, 1034 } }) do
    local width, height = size[1], size[2]
    local label = width .. "x" .. height .. " "
    local page, auctionsPage = fresh(width, height)
    local view, grid = auctionsPage.view, auctionsPage.table
    local W, areaHeight = page.shown.areaWidth, page.shown.areaHeight
    check(label .. "the page itself does not scroll", view.height <= areaHeight, true)
    check(label .. "the table ends inside the page", view.tableTop + view.tableHeight <= areaHeight, true)
    check(label .. "all five auctions are visible", visibleRows(view), 5)
    check(label .. "no scroll bar for five rows", grid.bar, false)
    local columns = {}
    for _, id in ipairs(grid.VisibleColumns()) do columns[id] = true end
    for _, id in ipairs({ "name", "quantity", "net", "left" }) do
        check(label .. "column " .. id, columns[id], true)
    end
    local previous = 0
    for _, id in ipairs(grid.VisibleColumns()) do
        local place = grid.place[id]
        check(label .. "no overlap before " .. id, place.x >= previous, true)
        previous = place.x + place.w
    end
    check(label .. "columns inside the table", previous <= grid.avail, true)
    for name, control in pairs(view.controls) do
        if control:IsShown() then
            local _, _, _, x = control:GetPoint(1)
            check(label .. "control inside the page: " .. name, (x or 0) + control:GetWidth() <= W + 0.5, true)
        end
    end
    -- room for more rows than the five: capacity of the list
    print(("  %s page area %dx%d: figures %d high, table starts at %d, %d rows fit"):format(label, W, areaHeight,
        view.figures, view.tableTop, grid.capacity))
end

local page, auctionsPage = fresh(1186, 694)
local view, grid = auctionsPage.view, auctionsPage.table
check("default size: at least 8 rows fit", grid.capacity >= 8, true)
check("default size: status column", grid.place.status ~= nil, true)
check("header line without a second character name", page.regions.header.subtitle:GetText(), "")
check("six figures", #view.cards, 6)
check("active figure", view.cards[1].spec.text, "3")
check("... with the pieces", view.cards[1].spec.sub, "7 items")
check("net figure", view.cards[3].spec.copper, 40543)
check("pending figure", view.cards[4].spec.copper, 545696)
local function cell(rowIndex, column) return grid.rows[rowIndex].cells[column]:GetText() end
local seen = {}
for index = 1, 5 do
    local data = grid.rows[index].data
    seen[data.state] = (seen[data.state] or 0) + 1
    check("quantity shown in row " .. index, cell(index, "quantity"), tostring(data.quantity))
    check("no brackets in row " .. index, cell(index, "name"):find("[", 1, true) == nil or cell(index, "name"):find("|h[", 1, true) == nil, true)
    check("sold rows are tinted " .. index, grid.rows[index].tint:IsShown() and true or false, data.state == "sold")
end
check("two sold rows", seen.sold, 2)

-- hundreds of rows: only the rows scroll, the header and the figures stay
H.auctions(300)
page.env.open("myAuctions")
page.render()
local function top(object) local _, _, _, _, y = object:GetPoint(1) return y end
local headTop, cardTop = top(grid.head), top(view.cards[1])
grid.scroll:SetVerticalScroll(2600)
grid.Paint()
check("the header stays", top(grid.head), headTop)
check("the figures stay", top(view.cards[1]), cardTop)
check("the list scrolled", grid.rows[1].data ~= view.list[1], true)
check("frames only for the visible rows", #grid.rows <= grid.capacity, true)

-- folding the figures away is saved and gives the list the room
page, auctionsPage = fresh(1186, 694)
view, grid = auctionsPage.view, auctionsPage.table
local before = grid.capacity
view.controls.figures.scripts.OnClick(view.controls.figures, "LeftButton")
H.flush()
page.render()
check("figures folded away", view.cards[1]:IsShown() and true or false, false)
check("... saved", addon.profile.section("finance").auctionFiguresHidden, true)
check("... more rows", grid.capacity > before, true)
addon.profile.section("finance").auctionFiguresHidden = nil

-- filters are visible and resettable
page, auctionsPage = fresh(1186, 694)
view = auctionsPage.view
check("no reset button without a filter", view.controls.reset:IsShown() and true or false, false)
auctionsPage.filters.soon = true
page.render()
check("reset button with a filter", view.controls.reset:IsShown() and true or false, true)
check("the footer names the filter", view.footnote:GetText():find("Expiring soon", 1, true) ~= nil, true)
view.Reset()
page.render()
check("reset shows everything again", #view.list, 5)

-- the whole page with sold rows: nothing clipped or overlapping, also in German and at the smallest window
local realGetText = addon.GetText
for _, language in ipairs({ "enUS", "deDE" }) do
    addon.GetText = function() return addon.strings[language] end
    for _, size in ipairs({ { 836, 474 }, { 1186, 694 }, { 1786, 1034 } }) do
        local p, pane = fresh(size[1], size[2])
        local where = language .. " " .. size[1] .. "x" .. size[2]
        for _, name in ipairs({ "header", "status", "area" }) do
            local root = p.regions[name]
            for _, issue in ipairs(G.audit(root, { area = root })) do
                check(where .. " " .. name .. ": " .. issue.kind .. " " .. issue.text .. " " .. tostring(issue.detail), false, true)
            end
            for _, pair in ipairs(G.textOverlaps(root)) do
                check(where .. " " .. name .. ": overlap " .. G.label(pair[1]) .. " / " .. G.label(pair[2]), false, true)
            end
        end
        check(where .. ": audited", #pane.view.list, 5)
    end
end
addon.GetText = realGetText

-- 7. data ages -------------------------------------------------------------------------------------------------------
local function chip(p, id)
    for _, item in ipairs(p.shown.statusItems) do if item.id == id then return item end end
end
page = fresh(1186, 694)
prices.db().fullScan = { startedAt = time() - 90000, endsAt = time() - 89100 }
H.advance(15)
page.render()
check("own auctions are current", chip(page, "ahAge").text:find("Own auctions: 1[5-9]s ago") ~= nil, true)
check("... and ok", chip(page, "ahAge").level, "ok")
check("market prices have their own age", chip(page, "marketAge").text, "Market prices: 1d 1h ago")
check("... and warn", chip(page, "marketAge").level, "warn")
check("mailbox never read", chip(page, "mailAge").text, "Mailbox never read")
-- a second character with an older list
H.fixture({ characters = 2 })
H.setCurrent("Twink-Forever")
H.owned({ { 700, DUST, 1, 1301 } })
H.advance(86400)
H.setCurrent("Me-Forever")
H.owned(screenshot())
page = H.build(1186, 694)
H.go(page, "myAuctions")
page.env.state.selected = "*all"
page.render()
local own = chip(page, "ahAge")
check("all characters: the age of the newest read, older ones named", own.text:find("(1 older)", 1, true) ~= nil and own.text:find("1d", 1, true) == nil, true)

print(fails == 0 and ("ALL OK (%d checks)  [mock, not an in-client test]"):format(passes)
    or ("%d FAILED, %d ok"):format(fails, passes))
if fails > 0 then os.exit(1) end
