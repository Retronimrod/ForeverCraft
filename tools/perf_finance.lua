-- CPU time of the calculation and page code of the finance window with large data (0.1.229).
-- MOCK ONLY: plain Lua 5.1 on a geometry mock, measured with os.clock. These are NOT in-game numbers (no real frame
-- creation, no rendering, no client memory). They show how the work grows with the data and that the cached
-- layer and the virtual tables keep it flat. Usage: lua tools/perf_finance.lua   (from the repository root)
local H = assert(loadfile("tools/lib_finance_env.lua"))({ screen = { 1920, 1080 } })
local model, mock = H.model, H.mock
local function ms(fn, repeats)
    repeats = repeats or 1
    collectgarbage() collectgarbage()
    local start = os.clock()
    for _ = 1, repeats do fn() end
    return (os.clock() - start) * 1000 / repeats
end
local function frames() local n = 0 for _ in pairs(mock.all()) do n = n + 1 end return n end   -- all frames of the run so far (the mock never frees them)
local scope = { selected = model.ALL, period = "all", method = "best", custom = "" }

local function scenario(name, spec)
    local created = ms(function() H.fixture(spec) end)
    local row = { name = name }
    row.fixture = created
    row.wealthCold = ms(function() model.invalidate() model.wealth(scope) end)
    row.wealthCached = ms(function() model.wealth(scope) end, 200)
    row.flowCold = ms(function() model.invalidate() model.flow(scope) end)
    row.listCold = ms(function() model.invalidate() model.transactions(scope, {}) end)
    row.listFilter = ms(function() model.transactions(scope, { text = "booking 1", kind = "income" }) end, 5)
    row.seriesCold = ms(function() model.invalidate() model.series(scope) end)
    local page
    row.build = ms(function() page = H.build(1200, 760) end)
    row.framesAfterBuild = frames()
    page.state.period = "all"          -- the whole history in every table and chart
    local pages = {}
    for _, key in ipairs({ "overview", "wealth", "myAuctions", "income", "expense", "transactions", "export" }) do
        pages[key] = ms(function() H.go(page, key) end)
    end
    row.pages = pages
    H.go(page, "transactions")
    local grid = page.pages.transactions.table
    local toggle = 0
    row.sortClick = ms(function()
        toggle = toggle + 1
        local button = grid.buttons[toggle % 2 == 0 and 6 or 4]       -- income / category, as a click plus the page update
        button.scripts.OnClick(button) H.flush() page.render()
    end, 3)
    row.rowsInList = #grid.list
    row.rowFrames = #grid.rows
    row.scroll = ms(function() grid.scroll:SetVerticalScroll(grid.rowHeight and grid.rowHeight * 40 or 1000) grid.Paint() end, 20)
    row.framesAfterAll = frames()
    return row
end

local function show(row)
    print(("\n== %s"):format(row.name))
    print(("  fixture %.0f ms | wealth cold %.1f / cached %.3f ms | flow cold %.1f ms | list cold %.1f ms, filtered %.1f ms | series %.1f ms")
        :format(row.fixture, row.wealthCold, row.wealthCached, row.flowCold, row.listCold, row.listFilter, row.seriesCold))
    print(("  window build %.0f ms, %d frames | rows in list %d, frames in the table %d | sort %.1f ms | scroll step %.2f ms | frames after all pages %d")
        :format(row.build, row.framesAfterBuild, row.rowsInList, row.rowFrames, row.sortClick, row.scroll, row.framesAfterAll))
    local parts = {}
    for _, key in ipairs({ "overview", "wealth", "myAuctions", "income", "expense", "transactions", "export" }) do
        parts[#parts + 1] = ("%s %.0f"):format(key, row.pages[key])
    end
    print("  page switch (ms): " .. table.concat(parts, " | "))
end

print("finance performance on the MOCK (CPU time of plain Lua, NOT in-game numbers)")
show(scenario("1 character, 300 bookings, small inventory", { characters = 1, transactions = 300, items = 20, auctions = 10, days = 30 }))
show(scenario("20 characters, 500 bookings each (10,000), 1000 auctions", { characters = 20, transactions = 500, items = 60, auctions = 1000, days = 90 }))
show(scenario("5 characters, 10,000 bookings each (50,000), 1000 auctions", { characters = 5, transactions = 10000, items = 120, auctions = 1000, days = 365 }))
show(scenario("1 character, large bags and bank (400 items each)", { characters = 1, transactions = 2000, items = 400, auctions = 200, days = 60 }))
