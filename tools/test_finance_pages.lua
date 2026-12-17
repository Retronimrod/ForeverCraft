-- Behaviour of the rebuilt finance window (0.1.229): navigation, selection, filters, sorting, tooltips, detail window, export,
-- module off/on. MOCK ONLY - real addon files on the geometry mock; no client, no real Blizzard templates.
-- Usage: lua tools/test_finance_pages.lua   (from the repository root)
local H = assert(loadfile("tools/lib_finance_env.lua"))({ screen = { 1920, 1080 } })
local G = assert(loadfile("tools/lib_geometry.lua"))(H.mock)
local addon, mock, model = H.addon, H.mock, H.model
local fails, passes = 0, 0
local function check(label, got, want)
    local ok
    if want == nil or (type(got) == "boolean" and type(want) ~= "boolean") then ok = got and true or false else ok = got == want end
    if ok then passes = passes + 1 else fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want))) end
end

local SECTIONS = { "overview", "wealth", "myAuctions", "income", "expense", "transactions", "export" }
local function fresh(spec, width, height)
    H.fixture(spec or { characters = 3, transactions = 80, items = 12, auctions = 8, unpriced = 3 })
    addon.profile.section("finance").navCollapsed = false
    local page = H.build(width or 1186, height or 694)
    H.go(page, "overview")
    return page
end
local function texts(page) local list = {} for _, o in ipairs(G.texts(page.regions.area)) do list[#list + 1] = tostring(o._text) end return table.concat(list, "\n") end
local function buttonWith(root, label)
    local found
    mock.walk(root, function(o) if not found and (o._kind == "Button" or o._kind == "CheckButton") and o._text == label then found = o end end)
    return found
end
local function click(object) assert(object, "nothing to click") object.scripts.OnClick(object, "LeftButton") end
local function descendants(root, predicate)
    local list = {}
    mock.walk(root, function(o) if predicate(o) then list[#list + 1] = o end end)
    return list
end

-- 1. navigation ----------------------------------------------------------------------------------------------------------------------
local page = fresh()
check("seven sections are offered", #page.sections, 7)
for index, section in ipairs(page.sections) do check("section order " .. index, section.id, SECTIONS[index]) end
for _, section in ipairs(SECTIONS) do
    page.env.open(section)
    page.render()
    H.flush()
    check("open " .. section, page.shown.section.id, section)
end
-- the nav buttons are real buttons of the navigation, one is active
page.env.open("overview") page.render()
local navButtons = descendants(page.regions.nav, function(o) return o._kind == "Button" and rawget(o, "SetActive") ~= nil end)
check("navigation has one button per section", #navButtons, 7)
navButtons[3].scripts.OnClick(navButtons[3])
page.render()
check("a click on the navigation opens the section", page.shown.section.id, "myAuctions")
-- the collapse button saves the choice
local collapse
for _, o in ipairs(descendants(page.regions.nav, function(o) return o._kind == "Button" and rawget(o, "SetActive") == nil end)) do collapse = o end
local before = addon.profile.section("finance").navCollapsed == true
click(collapse)
H.flush()
check("collapse button saves the choice", addon.profile.section("finance").navCollapsed == true, not before)
click(collapse)
H.flush()

-- 2. the shared selection ---------------------------------------------------------------------------------------------------------------
page = fresh()
local characters = model.characters()
check("three characters known", #characters, 3)
page.state.selected = "Twink-Forever"
page.env.open("wealth") page.render()
local wealth = model.wealth(page.env.scope())
check("single character: the wealth page counts only this character", #wealth.keys, 1)
page.state.selected = model.ALL
page.env.open("wealth") page.render()
check("all characters: three keys", #model.wealth(page.env.scope()).keys, 3)
-- one wealth figure everywhere: overview card, statement, character table, my auctions
local scope = page.env.scope()
local total = model.wealth(scope).total
local sum = 0
for _, row in ipairs(model.characterRows(scope)) do sum = sum + row.total end
check("character table adds up to the total", sum, total)
check("the statement total is the overview calculation", model.wealth(scope).data.total, addon.assets.overview(model.allKeys(), scope.method).total)

-- 3. tooltips: every hover works and shows no raw key ---------------------------------------------------------------------------------------
local function hoverAll(root)
    local errors, raw = 0, 0
    for _, object in ipairs(descendants(root, function(o) return o.scripts and o.scripts.OnEnter and o:IsVisible() end)) do
        GameTooltip.lines, GameTooltip.title = {}, nil
        local ok = pcall(object.scripts.OnEnter, object)
        if not ok then errors = errors + 1 end
        local function scan(value)
            value = tostring(value or "")
            if value:match("^%l[%w_]+$") and (value:find("_") or value:find("%u")) then raw = raw + 1 end
        end
        scan(GameTooltip.title)
        for _, line in ipairs(GameTooltip.lines) do scan(line[1]) scan(line[2]) end
        if object.scripts.OnLeave then pcall(object.scripts.OnLeave, object) end
    end
    return errors, raw
end
for _, section in ipairs(SECTIONS) do
    page.env.open(section) page.render()
    local errors, raw = hoverAll(page.regions.area)
    check("hover on " .. section .. ": no error", errors, 0)
    check("hover on " .. section .. ": no raw text key", raw, 0)
end
local errors, raw = hoverAll(page.regions.header)
check("hover in the header: no error", errors, 0)
errors, raw = hoverAll(page.regions.status)
check("hover in the status bar: no error", errors, 0)
errors = hoverAll(page.regions.nav)
check("hover in the navigation: no error", errors, 0)

-- 4. sorting and filters of the lists -----------------------------------------------------------------------------------------------------
page = fresh({ characters = 2, transactions = 120, items = 12, auctions = 12, unpriced = 3 })
page.env.open("transactions") page.render()
local transactions = page.pages.transactions
local grid = transactions.table
check("transactions: rows are newest first", grid.list[1].t >= grid.list[#grid.list].t)
local headers = grid.buttons
local function sortBy(id)
    for _, button in ipairs(grid.buttons) do if button.column.id == id then button.scripts.OnClick(button) end end
    H.flush()
    page.render()
end
sortBy("income")
check("transactions: sorted by income, expenses last", grid.list[1].a > 0 and grid.list[#grid.list].a < 0)
local descending = grid.desc
sortBy("income")
check("transactions: the same column twice reverses", grid.desc, not descending)
local filter = transactions.filters
filter.kind = "income" page.render()
local allIncome = true
for _, row in ipairs(grid.list) do if row.a <= 0 then allIncome = false end end
check("transactions: income filter", allIncome and #grid.list > 0)
filter.kind = "expense" page.render()
local allExpense = true
for _, row in ipairs(grid.list) do if row.a >= 0 then allExpense = false end end
check("transactions: expense filter", allExpense and #grid.list > 0)
filter.kind = "all" filter.min = 20000 * 1 page.render()
local atLeast = true
for _, row in ipairs(grid.list) do if math.abs(row.a) < 20000 then atLeast = false end end
check("transactions: minimum amount", atLeast)
filter.min = nil filter.max = 5000 page.render()
local atMost = true
for _, row in ipairs(grid.list) do if math.abs(row.a) > 5000 then atMost = false end end
check("transactions: maximum amount", atMost)
transactions.ResetFilters()
page.render()
check("transactions: reset brings everything back", filter.kind == "all" and filter.min == nil and filter.max == nil and #grid.list > 100, #grid.list)
filter.text = "booking 7 " page.render()
check("transactions: partial text search", #grid.list > 0 and #grid.list < 120, #grid.list)
transactions.ResetFilters()
filter.text = "doesnotexistanywhere" page.render()
check("transactions: no match gives an empty list", #grid.list, 0)
check("... and an empty state with a reset button", grid.empty:IsShown())
transactions.ResetFilters() page.render()
-- a selected booking shows its details and can be re-categorised (category only, never the amount)
local row = grid.list[1]
local amount = row.a
grid.rows[1].scripts.OnClick(grid.rows[1])
check("a click selects a booking", transactions.filters.selected, row.tx)
local oldCategory = addon.finance.category(row.tx)
local changeButton
local changeLabel = addon.fin.text("financeRecategorize")
mock.walk(page.regions.area, function(o) if o._kind == "Button" and o._text == changeLabel and o:IsShown() then changeButton = changeButton or o end end)
check("the re-categorise button exists for a selected booking", changeButton ~= nil)
if changeButton then click(changeButton) H.flush() page.render() end
check("re-categorising changes the category", addon.finance.category(row.tx) ~= oldCategory)
check("... and never the amount", row.tx.a == amount)

-- 5. my auctions: filters, sorting, detail window --------------------------------------------------------------------------------------------
page.env.open("myAuctions") page.render()
local auctions = page.pages.myAuctions
local book = model.book(page.env.scope()).book
check("12 auctions read", book and #book.rows, 12)
check("the list shows all of them", #auctions.table.list, 12)
local state = auctions.filters
state.result = "profit" page.render()
check("profit filter: only profitable or none", (function() for _, r in ipairs(auctions.table.list) do if not (r.profit and r.profit > 0) then return false end end return true end)())
state.result = "all" state.soon = true page.render()
local soonOK = true
for _, r in ipairs(auctions.table.list) do if not r.soon then soonOK = false end end
check("soon filter: only auctions ending soon", soonOK)
state.soon = false state.noCost = true page.render()
local noCostOK = true
for _, r in ipairs(auctions.table.list) do if r.cost and r.cost.total then noCostOK = false end end
check("unknown cost filter", noCostOK)
auctions.ResetFilters() page.render()
check("reset brings every auction back", #auctions.table.list, 12)
state.text = "item 1" page.render()
check("partial search by name", #auctions.table.list > 0 and #auctions.table.list < 12, #auctions.table.list)
auctions.ResetFilters() page.render()
-- sort by time left
for _, button in ipairs(auctions.table.buttons) do if button.column.id == "left" then button.scripts.OnClick(button) end end
H.flush() page.render()
local ordered = true
for index = 2, #auctions.table.list do
    local a, b = auctions.table.list[index - 1].left, auctions.table.list[index].left
    if a and b and (auctions.table.desc and a < b or not auctions.table.desc and a > b) then ordered = false end
end
check("sorted by time left", ordered)
-- time left colours: > 6 h green, > 1 h yellow, > 15 min orange, <= 15 min red, unknown grey
local assets = H.assets
check("time left 7h green", assets.timeClass(7 * 3600), "green")
check("time left 3h yellow", assets.timeClass(3 * 3600), "yellow")
check("time left 30min orange", assets.timeClass(30 * 60), "orange")
check("time left 10min red", assets.timeClass(10 * 60), "red")
check("time left unknown grey", assets.timeClass(nil), "grey")
check("time left 15min red (border)", assets.timeClass(15 * 60), "red")
check("time left 1h yellow? no: exactly 1h is orange", assets.timeClass(3600), "orange")

-- the detail window: one window, updated by the next selection, saved geometry --------------------------------------------------------
local detail = addon.auctionDetail
check("detail window closed before the first click", detail.IsShown(), false)
auctions.table.rows[1].scripts.OnClick(auctions.table.rows[1])
check("a click on an auction opens the detail window", detail.IsShown(), true)
local firstFrame = detail.frame
local selected = detail.selected
auctions.table.rows[2].scripts.OnClick(auctions.table.rows[2])
check("the next click updates the same window", detail.frame == firstFrame and detail.selected ~= selected)
check("the window is registered with the window manager", addon.windows.entry("auctionDetail").frame == firstFrame)
check("the window is dockable and resizable", addon.windows.isDockable("auctionDetail") and addon.windows.isResizable("auctionDetail"))
check("the window shows the item name", G.find(firstFrame, "Item") ~= nil or G.find(firstFrame, "Globe") ~= nil)
local labels = { recipe = addon.fin.text("abb_recipe"), search = addon.fin.text("abb_search"), refresh = addon.fin.text("abb_refresh"), plan = addon.fin.text("abb_plan") }
local byId = {}
for _, button in ipairs(firstFrame.body.buttons) do byId[button.id] = button end
for id, label in pairs(labels) do
    check("action button " .. id .. " exists, labelled and visible", byId[id] ~= nil and byId[id]._text == label and byId[id]:IsShown(), byId[id] and byId[id]._text or "missing")
end
addon.auctionScan.open = false
detail.Refresh()
check("auction house closed: search is disabled", byId.search:IsEnabled(), false)
check("auction house closed: market price refresh is disabled", byId.refresh:IsEnabled(), false)
check("a disabled action explains itself on hover", (function()
    GameTooltip.lines, GameTooltip.title = {}, nil
    byId.search.scripts.OnEnter(byId.search)
    return GameTooltip.title == addon.fin.text("abb_needAH")
end)())
check("nothing is sold or cancelled by the actions (no such calls exist)", not addon.auctionDetail.Cancel and not addon.auctionDetail.Buy)
-- raw keys inside the window
local rawInWindow = 0
for _, o in ipairs(G.texts(firstFrame)) do
    local value = tostring(o._text)
    if value:match("^%l[%w_]+$") and (value:find("_") or value:find("%u")) then rawInWindow = rawInWindow + 1 end
end
check("the detail window shows no raw text key", rawInWindow, 0)
-- geometry of the window content at several sizes
for _, size in ipairs({ { 360, 380 }, { 420, 540 }, { 700, 600 } }) do
    firstFrame:SetSize(size[1], size[2])
    detail.Layout()
    local list = {}
    for _, name in ipairs({ "body" }) do
        local body = firstFrame.body
        for _, issue in ipairs(G.audit(body, { area = body })) do list[#list + 1] = issue end
        for _, pair in ipairs(G.textOverlaps(body)) do list[#list + 1] = { kind = "text overlap", text = G.label(pair[1]), detail = G.label(pair[2]) } end
    end
    check(("detail window %dx%d: no layout issue"):format(size[1], size[2]), #list == 0, #list > 0 and (list[1].kind .. " " .. list[1].text .. " " .. tostring(list[1].detail)) or nil)
end
detail.Close()
check("closing the window", detail.IsShown(), false)
check("... and reopening shows the same frame", (function() auctions.table.rows[1].scripts.OnClick(auctions.table.rows[1]) return detail.frame == firstFrame and detail.IsShown() end)())

-- 6. click-through from the overview ---------------------------------------------------------------------------------------------------------
page.env.open("overview") page.render()
local cards = page.pages.overview.cards
cards.auctions[1]:Click()
page.render()
check("the active-auctions card opens my auctions", page.shown.section.id, "myAuctions")
check("... with the active filter", page.pages.myAuctions.filters.filter, "active")
page.env.open("overview") page.render()
cards.wealth[3]:Click()
page.render()
check("the bag card opens the wealth page", page.shown.section.id, "wealth")
check("... with the bags filter", page.pages.wealth.filters.where, "bags")

-- 7. export ---------------------------------------------------------------------------------------------------------------------------------------
page = fresh({ characters = 2, transactions = 30, items = 5, auctions = 4 })
page.env.open("export") page.render()
local export = page.pages.export
local types = export.types(page.env.scope())
check("five export types", #types, 5)
for _, entry in ipairs(types) do
    local data = entry.build()
    check("export " .. entry.id .. " has data", data ~= nil and data.shown > 0, data and data.shown)
    if data then
        local header = data.csv:match("^[^\n]*")
        local columns, seen, unique = 0, {}, true
        for name in (header .. ";"):gmatch('"?([^;"]*)"?;') do
            columns = columns + 1
            if seen[name] then unique = false end
            seen[name] = true
        end
        check("export " .. entry.id .. ": headers are unique", unique)
        check("export " .. entry.id .. ": semicolon separated", columns > 2, columns)
        local lines = 0
        for _ in data.csv:gmatch("\n") do lines = lines + 1 end
        check("export " .. entry.id .. ": one line per row", lines, data.shown)
    end
end

-- 8. module off and on ----------------------------------------------------------------------------------------------------------------------------
page = fresh()
page.env.open("myAuctions") page.render()
addon.modules.set("finance", false)
local ok = pcall(function() for _, section in ipairs(SECTIONS) do page.env.open(section) page.render() end end)
check("a switched-off module does not break any page", ok)
addon.modules.set("finance", true)
ok = pcall(function() for _, section in ipairs(SECTIONS) do page.env.open(section) page.render() end end)
check("... and switching it on again works", ok)

if fails > 0 then print(("%d FAILED, %d ok"):format(fails, passes)); os.exit(1) end
print(("ALL OK (%d checks)  [mock, not an in-client test]"):format(passes))
