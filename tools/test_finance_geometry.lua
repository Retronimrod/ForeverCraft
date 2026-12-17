-- Geometry of the rebuilt finance window (0.1.229). MOCK ONLY - NOT an in-client test: real addon files on the geometry mock
-- (tools/lib_uimock.lua), estimated text widths, invented data. It checks position, size, overlap, visibility and bounds of
-- everything the pages build; it cannot judge looks, fonts, textures or the real Blizzard templates.
-- Usage: lua tools/test_finance_geometry.lua   (from the repository root)
local H = assert(loadfile("tools/lib_finance_env.lua"))({ screen = { 1920, 1080 } })
local G = assert(loadfile("tools/lib_geometry.lua"))(H.mock)
local addon, W = H.addon, H.addon.windows
local fails, passes = 0, 0
local function check(label, ok, detail)
    if ok then passes = passes + 1 else fails = fails + 1; print("FAIL " .. label .. " " .. tostring(detail or "")) end
end

local SECTIONS = { "overview", "wealth", "myAuctions", "income", "expense", "transactions", "export" }
local RESOLUTIONS = { { 1280, 720 }, { 1366, 768 }, { 1600, 900 }, { 1920, 1080 }, { 2560, 1440 }, { 3440, 1440 }, { 3840, 2160 } }
local SCALES = { 0.70, 0.80, 0.90, 1.00, 1.10, 1.25, 1.50 }
local DATA = {
    normal = { characters = 3, transactions = 60, items = 12, auctions = 8, unpriced = 3 },
    empty = { characters = 1, transactions = 0, items = 0 },
    rich = { characters = 2, transactions = 30, items = 5, gold = 99999999999 },   -- 9,999,999g 99s 99c
    heavy = { characters = 20, transactions = 400, items = 60, auctions = 400, unpriced = 20 },
}
local LIMITS = W.def("ledger").resize

-- 0. the audit itself: it must find what it is meant to find (otherwise "no issues" proves nothing) ---------------------------------------
do
    local mock = H.mock
    local root = mock.frame(nil, 300, 200)
    root:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
    local a = root:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    a:SetWordWrap(false) a:SetWidth(200) a:SetPoint("TOPLEFT", root, "TOPLEFT", 10, -10) a:SetText("First text over the other")
    local b = root:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b:SetWordWrap(false) b:SetWidth(200) b:SetPoint("TOPLEFT", root, "TOPLEFT", 20, -12) b:SetText("Second text")
    check("self-test: overlapping texts are found", #G.textOverlaps(root) == 1)
    local c = root:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    c:SetWordWrap(false) c:SetWidth(40) c:SetPoint("TOPLEFT", root, "TOPLEFT", 10, -100) c:SetText("A text far too wide for its box")
    local found = false
    for _, issue in ipairs(G.audit(root, { area = root })) do if issue.kind == "clipped" then found = true end end
    check("self-test: a clipped text is found", found)
    local d = root:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    d:SetWordWrap(false) d:SetWidth(100) d:SetPoint("TOPLEFT", root, "TOPLEFT", 250, -150) d:SetText("Leaves")
    local outside = false
    for _, issue in ipairs(G.audit(root, { area = root })) do if issue.kind == "outside" then outside = true end end
    check("self-test: an object outside its area is found", outside)
    local x = mock.create("Button", nil, root)
    x:SetSize(100, 30) x:SetPoint("TOPLEFT", root, "TOPLEFT", 0, -150)
    local y = mock.create("Button", nil, root)
    y:SetSize(100, 30) y:SetPoint("TOPLEFT", root, "TOPLEFT", 50, -160)
    check("self-test: overlapping clickable frames are found", #G.clickOverlaps(root) == 1)
end

-- 1. the window: size, scale and position over resolutions and scales ----------------------------------------------------------
-- UIParent's size in UI units: height 768 / UI scale (the same model as test_resolution.lua)
local pageSizes, windowOK, windowTotal = {}, 0, 0
local MARGIN_W, MARGIN_H = 14, 66        -- the page area inside the ledger frame (Bank.lua: 8/-60 and -6/6)
for _, resolution in ipairs(RESOLUTIONS) do
    for _, scale in ipairs(SCALES) do
        local uiScale = 0.7111
        local screenH = 768 / uiScale
        local screenW = screenH * resolution[1] / resolution[2]
        local width, height = W.fitSize(1200, 760, LIMITS, scale, screenW, screenH, 32)
        local frameScale = math.min(scale, W.fitScale(width, height + 32, screenW, screenH) or scale)
        windowTotal = windowTotal + 1
        local fits = width * frameScale <= screenW and (height + 32) * frameScale <= screenH
        check(("window fits the screen: %dx%d at %d%%"):format(resolution[1], resolution[2], scale * 100), fits,
            ("%.0fx%.0f scale %.2f in %.0fx%.0f"):format(width, height, frameScale, screenW, screenH))
        if fits then windowOK = windowOK + 1 end
        check(("window not below its minimum: %dx%d at %d%%"):format(resolution[1], resolution[2], scale * 100),
            width >= LIMITS[1] - 0.5 and height >= LIMITS[2] - 0.5)
        pageSizes[width - MARGIN_W .. "x" .. height - MARGIN_H] = { width - MARGIN_W, height - MARGIN_H }
    end
end
local extraSizes = { { 850 - MARGIN_W, 540 - MARGIN_H }, { 1200 - MARGIN_W, 760 - MARGIN_H }, { 1800 - MARGIN_W, 1100 - MARGIN_H },
    { 1000 - MARGIN_W, 600 - MARGIN_H }, { 1400 - MARGIN_W, 620 - MARGIN_H } }
for _, size in ipairs(extraSizes) do pageSizes[size[1] .. "x" .. size[2]] = size end
local sizeList = {}
for _, size in pairs(pageSizes) do sizeList[#sizeList + 1] = size end
table.sort(sizeList, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end return a[2] < b[2] end)
print(("%d window/screen combinations map to %d different page sizes"):format(windowTotal, #sizeList))

-- 2. the audit of one rendered page --------------------------------------------------------------------------------------------------
local function issuesOf(page)
    local list = {}
    for _, name in ipairs({ "header", "status", "nav", "area" }) do
        local root = page.regions[name]
        -- a text key that was never translated shows up as the key itself
        for _, object in ipairs(G.texts(root)) do
            local value = tostring(object._text)
            if value:match("^%l[%w_]+$") and (value:find("_") or value:find("%u")) then
                list[#list + 1] = { region = name, kind = "raw text key", text = value }
            end
        end
        for _, issue in ipairs(G.audit(root, { area = root })) do issue.region = name; list[#list + 1] = issue end
        for _, pair in ipairs(G.textOverlaps(root)) do
            list[#list + 1] = { region = name, kind = "text overlap", text = G.label(pair[1]), detail = G.label(pair[2]) }
        end
        for _, pair in ipairs(G.clickOverlaps(root)) do
            list[#list + 1] = { region = name, kind = "click overlap", text = G.label(pair[1]), detail = G.label(pair[2]) }
        end
    end
    return list
end

local function audit(label, page)
    local list = issuesOf(page)
    check(label, #list == 0, #list > 0 and (list[1].region .. ": " .. list[1].kind .. " " .. list[1].text .. " / " .. tostring(list[1].detail)
        .. (#list > 1 and (" (+" .. (#list - 1) .. ")") or "")) or nil)
    return #list
end

local function visibleSection(page) return page.shown.section and page.shown.section.id end

-- 3. matrix: data x sizes x sections x navigation ----------------------------------------------------------------------------------------
local realGetText = addon.GetText
local function restoreText() addon.GetText = realGetText end
local function profileSection() return addon.profile.section("finance") end
local function runMatrix(dataName, sizes, languages)
    H.fixture(DATA[dataName])
    for _, language in ipairs(languages or { "enUS" }) do
        addon.GetText = function() return addon.strings[language] end
        for _, size in ipairs(sizes) do
            for _, collapsed in ipairs({ false, true }) do
                profileSection().navCollapsed = collapsed
                local page = H.build(size[1], size[2])
                for _, section in ipairs(SECTIONS) do
                    H.go(page, section)
                    check(("%s/%s: section %s shown"):format(dataName, language, section), visibleSection(page) == section)
                    audit(("%s/%s %dx%d nav %s: %s"):format(dataName, language, size[1], size[2], collapsed and "collapsed" or "open", section), page)
                end
            end
        end
    end
    restoreText()
end


-- data sets at every size (English), German as well at the extreme sizes
runMatrix("normal", sizeList, { "enUS" })
runMatrix("normal", { sizeList[1], sizeList[math.ceil(#sizeList / 2)], sizeList[#sizeList] }, { "deDE", "frFR", "ruRU", "zhCN" })
runMatrix("empty", { sizeList[1], { 1186, 694 }, sizeList[#sizeList] }, { "enUS", "deDE" })
runMatrix("rich", { sizeList[1], { 1186, 694 } }, { "enUS", "deDE" })
runMatrix("heavy", { sizeList[1], { 1186, 694 }, sizeList[#sizeList] }, { "enUS" })

-- 3b. the pages really show their content (an empty page would pass every geometry check) ---------------------------------------------
do
    restoreText()
    H.fixture(DATA.normal)
    profileSection().navCollapsed = false
    local p = H.build(1186, 694)
    local function has(pattern) return G.find(p.regions.area, pattern) ~= nil end
    H.go(p, "overview")
    check("overview: total wealth card", has("Estimated total wealth") or has("at least"))
    check("overview: auction cards", has("Active auctions") and has("Capital tied up") and has("Expected net proceeds"))
    check("overview: flow cards", has("Surplus") or has("Deficit"))
    check("overview: key figures", has("Largest single income") and has("Top expense category"))
    H.go(p, "wealth")
    check("wealth: statement", has("Estimated total assets") and has("Value of the bags"))
    check("wealth: item table has rows", #p.pages.wealth.itemTable.list > 0, #p.pages.wealth.itemTable.list)
    check("wealth: character table has rows", #p.pages.wealth.charTable.list == 4, #p.pages.wealth.charTable.list)
    H.go(p, "myAuctions")
    check("my auctions: a list with rows", #p.pages.myAuctions.table.list == 8, #p.pages.myAuctions.table.list)
    H.go(p, "income")
    check("income: bookings listed", #p.pages.income.table.list > 0)
    H.go(p, "transactions")
    check("transactions: bookings listed", #p.pages.transactions.table.list > 0)
    H.go(p, "export")
    local buttons = 0
    H.mock.walk(p.regions.area, function(o) if o._kind == "Button" and o:IsVisible() and o._text == "Create CSV" then buttons = buttons + 1 end end)
    check("export: five export types", buttons == 5, buttons)
end

-- 4. behaviour of the shell ---------------------------------------------------------------------------------------------------------------
restoreText()
H.fixture(DATA.normal)
profileSection().navCollapsed = false
local page = H.build(1186, 694)
H.go(page, "overview")
check("navigation open at the default size", page.shown.collapsed == false)
local expandedWidth = G.visibleBox(page.regions.nav).w
profileSection().navCollapsed = true
page.render()
check("navigation collapsed by the saved choice", page.shown.collapsed == true)
check("collapsed navigation is narrow", G.visibleBox(page.regions.nav).w < expandedWidth / 2, G.visibleBox(page.regions.nav).w)
profileSection().navCollapsed = false
local narrow = H.build(740, 500)
H.go(narrow, "overview")
check("a narrow window compacts the navigation by itself", narrow.shown.collapsed == true)
check("... without touching the saved choice", profileSection().navCollapsed == false)
-- the selection stays when the page changes
page.state.selected = "Twink-Forever"
page.state.period = "7d"
for _, section in ipairs(SECTIONS) do
    H.go(page, section)
    check("selection kept on " .. section, page.state.selected == "Twink-Forever" and page.state.period == "7d")
end
page.state.selected = H.model.ALL

-- every control of the header is inside the header and never over another one
for _, section in ipairs(SECTIONS) do
    for _, size in ipairs({ { 850 - 14, 540 - 66 }, { 1186, 694 }, { 1786, 1034 } }) do
        local p = H.build(size[1], size[2])
        H.go(p, section)
        local box = G.visibleBox(p.regions.header)
        local list = {}
        for id, control in pairs(p.controls) do
            if control:IsVisible() then
                list[#list + 1] = control
                local b = H.mock.box(control)
                check(("header control %s inside the header (%s %d)"):format(id, section, size[1]), b.l >= box.l - 0.5 and b.r <= box.r + 0.5, ("%.0f..%.0f"):format(b.l, b.r))
            end
        end
        check(("header controls do not overlap (%s %d)"):format(section, size[1]), #G.overlaps(list) == 0)
    end
end

-- 5. tables: only as many row frames as fit, whatever the data volume ------------------------------------------------------------------
H.fixture({ characters = 2, transactions = 5000, items = 10, auctions = 50 })
local big = H.build(1186, 694)
H.go(big, "transactions")
local rowFrames = 0
H.mock.walk(big.regions.area, function(object) if object._kind == "Button" and object.data ~= nil then rowFrames = rowFrames + 1 end end)
check("10000 bookings: row frames stay at screen size", rowFrames > 0 and rowFrames <= 40, rowFrames)

if fails > 0 then print(("%d FAILED, %d ok"):format(fails, passes)); os.exit(1) end
print(("ALL OK (%d checks)  [geometry mock, not an in-client test]"):format(passes))
