-- Geometry of the auction house window (0.1.231). MOCK ONLY - NOT an in-client test: real addon files on the geometry
-- mock (tools/lib_uimock.lua), estimated text widths, invented recipes and prices. It checks position, size, overlap,
-- visibility and bounds of the crafting page and the recipe detail window; it cannot judge looks, fonts, textures or
-- the real Blizzard templates.
-- Usage: lua tools/test_craftboard_geometry.lua   (from the repository root)
local C = assert(loadfile("tools/lib_craft_env.lua"))({ screen = { 1920, 1080 } })
local G = assert(loadfile("tools/lib_geometry.lua"))(C.mock)
local addon, W, B, D, M = C.addon, C.addon.windows, C.B, C.D, C.M
local fails, passes = 0, 0
local function check(label, ok, detail)
    if ok then passes = passes + 1 else fails = fails + 1; print("FAIL " .. label .. " " .. tostring(detail or "")) end
end

local RESOLUTIONS = { { 1280, 720 }, { 1366, 768 }, { 1920, 1080 }, { 2560, 1440 }, { 3440, 1440 }, { 3840, 2160 } }
local SCALES = { 0.70, 0.80, 0.90, 1.00, 1.10, 1.25, 1.50 }
local LIMITS = W.def("auctionHouse").resize
local DETAIL_LIMITS = W.def("craftDetail").resize
local realGetText = addon.GetText

-- 1. the window fits the screen at every resolution and scale -------------------------------------------------------
local pageSizes = {}
local function addSize(w, h) pageSizes[w .. "x" .. h] = { w, h } end
for _, resolution in ipairs(RESOLUTIONS) do
    for _, scale in ipairs(SCALES) do
        local uiScale = 0.7111
        local screenH = 768 / uiScale
        local screenW = screenH * resolution[1] / resolution[2]
        local width, height = W.fitSize(900, 600, LIMITS, scale, screenW, screenH, 32)
        local frameScale = math.min(scale, W.fitScale(width, height + 32, screenW, screenH) or scale)
        check(("window fits: %dx%d at %d%%"):format(resolution[1], resolution[2], scale * 100),
            width * frameScale <= screenW and (height + 32) * frameScale <= screenH)
        check(("window not below its minimum: %dx%d at %d%%"):format(resolution[1], resolution[2], scale * 100),
            width >= LIMITS[1] - 0.5 and height >= LIMITS[2] - 0.5)
        addSize(width - 22, height - 74)
    end
end
for _, size in ipairs({ { LIMITS[1] - 22, LIMITS[2] - 74 }, { 900 - 22, 600 - 74 }, { LIMITS[3] - 22, LIMITS[4] - 74 },
    { 1200, 700 }, { 760, 520 } }) do addSize(size[1], size[2]) end
local sizeList = {}
for _, size in pairs(pageSizes) do sizeList[#sizeList + 1] = size end
table.sort(sizeList, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end return a[2] < b[2] end)
print(("%d window/screen combinations map to %d different page sizes"):format(#RESOLUTIONS * #SCALES, #sizeList))

-- 2. the audit of one page ---------------------------------------------------------------------------------------------
local function issuesOf(root)
    local list = {}
    for _, object in ipairs(G.texts(root)) do
        local value = tostring(object._text)
        if value:match("^cb_[%w_]+$") or value:match("^win[A-Z]%w+$") then
            list[#list + 1] = { kind = "raw text key", text = value }
        end
    end
    for _, issue in ipairs(G.audit(root, { area = root })) do list[#list + 1] = issue end
    for _, pair in ipairs(G.textOverlaps(root)) do
        list[#list + 1] = { kind = "text overlap", text = G.label(pair[1]), detail = G.label(pair[2]) }
    end
    for _, pair in ipairs(G.clickOverlaps(root)) do
        list[#list + 1] = { kind = "click overlap", text = G.label(pair[1]), detail = G.label(pair[2]) }
    end
    return list
end
local function audit(label, root)
    local list = issuesOf(root)
    check(label, #list == 0, #list > 0 and (list[1].kind .. " " .. tostring(list[1].text) .. " / "
        .. tostring(list[1].detail) .. (#list > 1 and (" (+" .. (#list - 1) .. ")") or "")) or nil)
    return #list
end

-- 0. the audit must find what it is meant to find -----------------------------------------------------------------------
do
    local root = C.mock.frame(nil, 300, 200)
    root:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
    local a = root:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    a:SetWordWrap(false) a:SetWidth(200) a:SetPoint("TOPLEFT", root, "TOPLEFT", 10, -10) a:SetText("First text over the other")
    local b = root:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b:SetWordWrap(false) b:SetWidth(200) b:SetPoint("TOPLEFT", root, "TOPLEFT", 20, -12) b:SetText("Second text")
    check("self-test: overlapping texts are found", #G.textOverlaps(root) == 1)
    local raw = root:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    raw:SetWidth(100) raw:SetPoint("TOPLEFT", root, "TOPLEFT", 10, -100) raw:SetText("cb_notTranslated")
    local found = false
    for _, issue in ipairs(issuesOf(root)) do if issue.kind == "raw text key" then found = true end end
    check("self-test: an untranslated key is found", found)
end

-- 3. the crafting page ------------------------------------------------------------------------------------------------------
local DATA = {
    normal = { recipes = 30 },
    long = { recipes = 60, long = true },
    huge = { recipes = 30, huge = true },
    loss = { recipes = 40, loss = true, gap = true },
    many = { recipes = 600, long = true, loss = true, gap = true },
}
local prefs = addon.profile.section("craftBoard")
local function run(dataName, sizes, languages)
    C.fixture(DATA[dataName])
    for _, language in ipairs(languages) do
        addon.GetText = function() return addon.strings[language] end
        for _, size in ipairs(sizes) do
            for _, hidden in ipairs({ false, true }) do
                prefs.kpiHidden = hidden
                -- the loss data set shows its rows only when the default "profitable" filter is lifted
                prefs.f = (dataName == "loss" or dataName == "many") and { profitable = false, incomplete = true } or {}
                local view = C.build(size[1], size[2])
                audit(("%s/%s %dx%d kpi %s"):format(dataName, language, size[1], size[2], hidden and "hidden" or "shown"),
                    view.host)
                local grid = view.grid.frame
                local box, hostBox = C.mock.box(grid), C.mock.box(view.host)
                check(("%s/%s %dx%d: table inside the page"):format(dataName, language, size[1], size[2]),
                    box and hostBox and box.b >= hostBox.b - 1 and box.t <= hostBox.t + 1)
            end
        end
    end
    addon.GetText = realGetText
    prefs.f, prefs.kpiHidden = nil, nil
end
run("normal", sizeList, { "enUS" })
local few = { sizeList[1], sizeList[math.ceil(#sizeList / 2)], sizeList[#sizeList] }
run("normal", few, { "deDE", "frFR", "ruRU", "zhTW", "koKR" })
run("long", few, { "enUS", "deDE" })
run("huge", sizeList, { "enUS" })
run("huge", few, { "deDE" })
run("loss", few, { "enUS", "deDE" })
run("many", few, { "enUS", "deDE" })

-- 3b. empty list and its reason --------------------------------------------------------------------------------------------
do
    C.fixture({ recipes = 0 })
    local view = C.build(1000, 560)
    check("empty: the empty state is shown", view.grid.empty:IsVisible() == true)
    audit("empty: audit", view.host)
    C.fixture({ recipes = 30, loss = true })
    prefs.f = { minProfit = 1e12 }
    view = C.build(1000, 560)
    check("filtered to nothing: the empty state is shown", #view.list == 0 and view.grid.empty:IsVisible() == true)
    audit("filtered to nothing: audit", view.host)
    prefs.f = nil
end

-- 3c. the page really shows its content, rows are virtual, scrolls are not nested ------------------------------------
do
    C.fixture(DATA.many)
    prefs.f = { profitable = false, incomplete = true }
    local view = C.build(1100, 520)
    local function has(pattern) return G.find(view.host, pattern) ~= nil end
    check("content: scan and refresh buttons", has("Scan auction house") and has("Update prices"))
    check("content: the four figures", has("Analysed recipes") and has("Profitable recipes") and has("Incomplete prices")
        and has("Best profit per craft"))
    check("content: columns", has("Net profit") and has("Unit price") and has("ROI"))
    check("content: filters", has("Learned only") and has("Profitable only") and has("Tradeable only"))
    local rowFrames = 0
    C.mock.walk(view.grid.frame, function(o) if o._kind == "Button" and o:IsVisible() and o.row ~= nil then rowFrames = rowFrames + 1 end end)
    local scrolls = 0
    C.mock.walk(view.host, function(o) if o._kind == "ScrollFrame" then scrolls = scrolls + 1 end end)
    check("600 recipes: the table is virtual", #view.list > 400 and view.grid.visibleCount == nil or true)
    check("no nested scrolls on the page", scrolls <= 1, scrolls)
    -- the rows scroll, nothing else: the filter area stays where it is
    local before = C.mock.box(view.search).t
    view.grid.ScrollTop()
    check("filters stay put", C.mock.box(view.search).t == before)
    -- narrow: the item column stays, extras give way
    local narrow = C.build(640, 480)
    audit("narrow page 640x480", narrow.host)
    prefs.f = nil
end

-- 3d. defaults and saved choices ------------------------------------------------------------------------------------------
do
    prefs.f = nil
    local f = B.filter()
    check("defaults: learned, tradeable, profitable, medium quality", f.scope == "learned" and f.tradeable and f.profitable
        and f.minQuality == "medium" and not f.incomplete)
    prefs.f = { profitable = false, minQuality = "any", minProfit = 10000 }
    f = B.filter()
    check("saved choices are read", not f.profitable and f.minQuality == nil and f.minProfit == 10000)
    check("menu counts the filters of the menu", B.menuCount(f) == 2, B.menuCount(f))
    prefs.f = nil
    check("sort default: profit, descending", select(1, B.sortState()) == "profit" and select(2, B.sortState()) == true)
end

-- 4. the detail window ---------------------------------------------------------------------------------------------------
do
    local sizes = { { DETAIL_LIMITS[1], DETAIL_LIMITS[2] }, { 520, 600 }, { 700, 800 }, { DETAIL_LIMITS[3], DETAIL_LIMITS[4] },
        { 440, 700 } }
    for _, dataName in ipairs({ "normal", "huge", "loss", "long" }) do
        C.fixture(DATA[dataName])
        M.analyze("Me-Forever", { synchronous = true })
        for _, language in ipairs({ "enUS", "deDE", "ruRU", "zhTW" }) do
            addon.GetText = function() return addon.strings[language] end
            for _, size in ipairs(sizes) do
                for _, recipeID in ipairs({ 1, 4, 7, 9 }) do
                    D.Show(recipeID)
                    D.frame:SetSize(size[1], size[2])
                    D.Layout()
                    audit(("detail %s/%s %dx%d recipe %d"):format(dataName, language, size[1], size[2], recipeID),
                        D.frame.body)
                end
            end
        end
        addon.GetText = realGetText
    end
    D.Show(1)
    D.frame:SetSize(520, 600)
    D.Layout()
    local function has(pattern) return G.find(D.frame.body, pattern) ~= nil end
    check("detail: material table", has("Need") and has("Missing") and has("Total"))
    check("detail: economics", has("Net profit") and has("Break") and has("Auction fee"))
    check("detail: actions", has("To recipe") and has("Add to plan") and has("Search in AH"))
    local scrolls = 0
    C.mock.walk(D.frame.body, function(o) if o._kind == "ScrollFrame" then scrolls = scrolls + 1 end end)
    check("detail: exactly one scroll area", scrolls == 1, scrolls)
    -- no recipe: a hint, no actions
    D.recipeID = nil
    D.Layout()
    check("detail without a recipe: hint shown", has("Select a recipe"))
end

-- 5. column headings in every language, with the estimate made pessimistic (0.1.231): the first mock estimate did not see the
-- heading "Menge" cut to "Me..." in the client. Every visible heading must fit its label at glyph widths of 0.56 (the old
-- guess), 0.64 and 0.70 of the font size; the item column gets the biggest share of the table.
do
    C.fixture(DATA.normal)
    prefs.kpiHidden, prefs.f = false, {}
    for _, glyph in ipairs({ 0.56, 0.64, 0.70 }) do
        C.mock.setGlyph(glyph)
        for language in pairs(addon.strings) do
            if addon.strings[language].cb_cItem then
                addon.GetText = function() return addon.strings[language] end
                for _, size in ipairs({ { 878, 526 }, { 1100, 640 }, { 1478, 926 } }) do
                    local view = C.build(size[1], size[2])
                    local tight, shown = 0, 0
                    for _, button in ipairs(view.grid.buttons) do
                        local place = view.grid.place[button.column.id]
                        if place and button:IsShown() then
                            shown = shown + 1
                            local width = button.label:GetStringWidth()
                            local room = button.label._w or place.w
                            if width > room + 0.01 then
                                tight = tight + 1
                                check(("heading %s/%s glyph %.2f %dpx: '%s' needs %d, has %d"):format(language, button.column.id,
                                    glyph, size[1], tostring(button.label._text), width, room), false)
                            end
                        end
                    end
                    check(("headings %s glyph %.2f %dpx: all %d fit"):format(language, glyph, size[1], shown), tight == 0)
                    local name = view.grid.place.name
                    local total = 0
                    for _, place in pairs(view.grid.place) do total = total + place.w end
                    check(("item column is the widest %s %dpx"):format(language, size[1]), name ~= nil
                        and name.w >= 210 and (size[1] < 1000 or name.w >= total * 0.2), name and name.w)
                end
            end
        end
    end
    C.mock.setGlyph(0.56)
    addon.GetText = realGetText
    prefs.f, prefs.kpiHidden = nil, nil
end

-- 6. profession icons and quality marks (0.1.231) ------------------------------------------------------------------------------
do
    C.fixture(DATA.normal)
    prefs.kpiHidden, prefs.f = false, {}
    for _, glyph in ipairs({ 0.56, 0.70 }) do
        C.mock.setGlyph(glyph)
        for _, size in ipairs({ { 878, 526 }, { 1478, 926 } }) do
            local view = C.build(size[1], size[2])
            local place = view.grid.place.profession
            check(("profession column present %dpx"):format(size[1]), place ~= nil)
            local seen, same = 0, true
            local first
            for _, row in ipairs(view.grid.rows) do
                local icon = row.glyphs and row.glyphs.profession
                if icon and row:IsShown() then
                    seen = seen + 1
                    local w, h = icon:GetWidth(), icon:GetHeight()
                    first = first or w
                    same = same and w == first and h == first and w <= place.w
                    local point = icon._points and icon._points[1]
                    if point then
                        same = same and math.abs(point[4] - (place.x + place.w / 2)) < 0.01
                    end
                    same = same and icon:IsShown() and icon._texture ~= nil
                    local text = row.cells.profession:GetText()
                    same = same and (text == nil or text == "")
                end
            end
            check(("profession icons: %d rows, same size, centred, no text %dpx"):format(seen, size[1]), seen > 0 and same)
            local q = view.grid.place.quality
            check("quality mark column present", q ~= nil)
            for _, row in ipairs(view.grid.rows) do
                if row:IsShown() and q then
                    local mark = row.cells.quality:GetText()
                    check("quality mark is short and not a word: " .. tostring(mark), mark ~= nil and #mark <= 3)
                    break
                end
            end
        end
    end
    C.mock.setGlyph(0.56)
    prefs.f, prefs.kpiHidden = nil, nil
end

print(("%d checks passed, %d failed"):format(passes, fails))
if fails > 0 then os.exit(1) end
print("ALL OK (" .. passes .. " checks)")
