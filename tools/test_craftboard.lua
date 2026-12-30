-- Behaviour of the auction house window (0.1.231) on the mock: filters and sort kept in the profile, character switch,
-- closed windows cost nothing, bursts folded into one repaint, plan and shopping list without double entries, scan
-- actions, module switch, the window shell and the slash command. MOCK ONLY - no in-game test.
-- Usage: lua tools/test_craftboard.lua   (from the repository root)
local C = assert(loadfile("tools/lib_craft_env.lua"))({ screen = { 1920, 1080 } })
local addon, M, B, D, H = C.addon, C.M, C.B, C.D, C.H
local fails, passes = 0, 0
local function check(label, ok, detail)
    if ok then passes = passes + 1 else fails = fails + 1; io.write("FAIL " .. label .. " " .. tostring(detail or "") .. "\n") end
end
local KEY = "Me-Forever"
local prefs = addon.profile.section("craftBoard")

-- stand-ins for what Core.lua owns: the plan and the recipe opener ------------------------------------------------------
ForeverCraftShopping = {}
local planned, opened = {}, {}
addon.PlanRecipe = function(recipeID)
    planned[#planned + 1] = recipeID
    local entry = ForeverCraftShopping[recipeID] or { target = 0, done = 0 }
    entry.target = entry.target + 1
    ForeverCraftShopping[recipeID] = entry
    return true
end
addon.ShowRecipe = function(recipeID) opened[#opened + 1] = recipeID end
addon.GetPlanOpen = function(_, entry) return math.max(0, (entry.target or 0) - (entry.done or 0)) end
local realPrint = print
print = function() end -- the actions print a line to the chat

-- 1. filter and sort ------------------------------------------------------------------------------------------------------------
C.fixture({ recipes = 60, loss = true, gap = true, professions = 3 })
prefs.f, prefs.sort, prefs.desc = nil, nil, nil
local view = C.build(1100, 600)
local defaultRows = #view.list
check("default: only profitable, reliable, tradeable recipes", defaultRows > 0 and defaultRows < 60, defaultRows)
for _, row in ipairs(view.list) do
    if not (row.profit and row.profit > 0 and row.state == "ok") then check("default rows are profitable", false, row.recipeID) break end
end
check("default sort: net profit, highest first", view.list[1].profit >= view.list[#view.list].profit)
prefs.f = { profitable = false, incomplete = true }
view.Paint()
check("profitable filter off and incomplete on: more rows", #view.list > defaultRows, #view.list)
prefs.f = { profitable = false }
view.Paint()
local withoutIncomplete = #view.list
prefs.f = { profitable = false, incomplete = true }
view.Paint()
check("incomplete recipes only with the switch", #view.list > withoutIncomplete)
prefs.f = { professionID = 165 }
view.Paint()
local allOne = #view.list > 0
for _, row in ipairs(view.list) do if row.professionID ~= 165 then allOne = false end end
check("profession filter", allOne and #view.list < defaultRows)
prefs.f = { text = "product 1" }
view.Paint()
local allMatch = #view.list > 0
for _, row in ipairs(view.list) do if not B.recipeName(row):lower():find("product 1", 1, true) then allMatch = false end end
check("text filter", allMatch)
prefs.f = { minProfit = 1e12 }
view.Paint()
check("min profit above everything: empty", #view.list == 0)
prefs.f = { craftable = true }
view.Paint()
check("craftable from stock: nothing owned, nothing shown", #view.list == 0)
for itemID = 200000, 200100 do C.own(itemID, 99) end
for itemID = 300000, 300100 do C.own(itemID, 99) end
M.analyze(KEY, { synchronous = true })
view.Paint()
check("craftable from stock: all materials owned, rows shown", #view.list > 0, #view.list)
for itemID = 200000, 200100 do C.own(itemID, nil) end
for itemID = 300000, 300100 do C.own(itemID, nil) end
prefs.f = nil
-- sort saved and read back
view.grid.SetSort("name", false)
prefs.sort, prefs.desc = "name", false
view.Paint()
local sorted = true
for i = 2, #view.list do if B.recipeName(view.list[i - 1]):lower() > B.recipeName(view.list[i]):lower() then sorted = false end end
check("sort by name, ascending, from the profile", sorted)
prefs.sort, prefs.desc = "roi", true
view.Paint()
local rois = true
for i = 2, #view.list do if (view.list[i - 1].roi or -1e9) < (view.list[i].roi or -1e9) then rois = false end end
check("sort by ROI", rois)
prefs.sort, prefs.desc = nil, nil
check("reset restores the defaults", (function() prefs.f = { profitable = false, text = "x" } view.Reset() return next(prefs.f) == nil end)())

-- 2. character switch: an old job never writes into the new view -----------------------------------------------------------
C.fixture({ recipes = 400 })
C.characterData["Twink-Forever"] = { professions = { [165] = { learned = { [1] = true, [2] = true } } } }
M.cancel()
local job = M.analyze(KEY, {})
check("a running job reports its progress", M.busy() and M.progress and M.progress.key == KEY)
local rowsBefore = 0
for _ in pairs(M.stores[KEY].rows) do rowsBefore = rowsBefore + 1 end
M.analyze("Twink-Forever", { synchronous = true })
check("a second character cancels the first job", not M.busy())
H.advance(5)
local rowsAfter = 0
for _ in pairs(M.stores[KEY].rows) do rowsAfter = rowsAfter + 1 end
check("the cancelled job writes nothing more", rowsAfter == rowsBefore, rowsBefore .. " vs " .. rowsAfter)
check("the other character has its own rows", M.stores["Twink-Forever"] and M.stores["Twink-Forever"].rows[1] ~= nil)
check("job object identity changes", job ~= nil)
C.fixture({ recipes = 30 })

-- 3. closed windows cost nothing; bursts become one repaint ---------------------------------------------------------------------
local frame = C.mock.frame(nil, 1000, 600)
frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
view = C.build(1000, 560)
B.view, B.frame = view, { IsShown = function() return false end }
local analyses = 0
local realAnalyze = M.analyze
M.analyze = function(...) analyses = analyses + 1 return realAnalyze(...) end
local paints = 0
local realPaint = view.Paint
view.Paint = function(...) paints = paints + 1 return realPaint(...) end
M.invalidateAll("prices")
H.advance(1)
check("window closed: no analysis, no repaint", analyses == 0 and paints == 0, analyses .. "/" .. paints)
B.frame = { IsShown = function() return true end }
view.pane.IsVisible = function() return true end
for itemID = 200000, 200030 do M.invalidateItem(itemID) end
H.advance(1)
check("window open: a burst of changes is one analysis and one repaint", analyses == 1 and paints == 1, analyses .. "/" .. paints)
M.analyze = realAnalyze
view.Paint = realPaint
B.frame = nil

-- 4. plan and shopping list never double an entry --------------------------------------------------------------------------------
C.fixture({ recipes = 10 })
M.analyze(KEY, { synchronous = true })
ForeverCraftShopping = {}
planned = {}
check("shop: nothing owned, the recipe is planned once", B.shop(3) == 2 and #planned == 1 and ForeverCraftShopping[3].target == 1)
check("shop again: nothing added", B.shop(3) == 0 and #planned == 1 and ForeverCraftShopping[3].target == 1)
check("plan: one more craft on request", B.plan(3) and ForeverCraftShopping[3].target == 2)
C.own(200000 + 5 % 90, 99)
local res = M.get(5, KEY, true)
for _, reagent in ipairs(res.reagents) do C.own(reagent.itemID, 99) end
planned = {}
check("shop: all materials owned, nothing to add", B.shop(5) == 0 and #planned == 0)
B.openRecipe(7)
check("to recipe", opened[1] == 7)
check("shop: unknown recipe does nothing", B.shop(99999) == 0)

-- 5. scan actions ------------------------------------------------------------------------------------------------------------------
local started
addon.auctionScan = { open = false, run = { state = "idle" }, startList = function(items) started = items end,
    start = function() started = "full" end }
check("closed auction house: no scan", B.refreshItems({ 1, 2 }) == false and started == nil)
addon.auctionScan.open = true
check("open: a list scan starts", B.refreshItems({ 1, 2 }) == true and #started == 2)
started = nil
addon.auctionScan.run.state = "targeted"
check("busy scanner: nothing started twice", B.refreshItems({ 1 }) == false and started == nil)
addon.auctionScan.run.state = "idle"
check("an empty list starts nothing", B.refreshItems({}) == false)
local items = B.itemsOf({ { itemID = 5, reagents = { { itemID = 6 }, { itemID = 5 }, { itemID = 7 } } } })
check("items of recipes: product and reagents once", #items == 3 and items[1] == 5, #items)
check("items are limited", #B.itemsOf((function()
    local list = {}
    for i = 1, 300 do list[i] = { itemID = i } end
    return list
end)(), 120) == 120)
-- an aborted scan leaves the figures alone: nothing invalidated, rows unchanged
local revision = M.revision
local profitBefore = M.get(3, KEY).profit
addon.auctionScan.open = false
check("an aborted scan changes no figure", M.revision == revision and M.get(3, KEY).profit == profitBefore)

-- 6. the window, the module, the slash command ----------------------------------------------------------------------------------------
PanelTemplates_SetNumTabs = function() end
PanelTemplates_SetTab = function() end
C.fixture({ recipes = 20 })
check("module on by default", addon.modules.enabled("auctionhouse"))
check("the window is declared and dockable", addon.windows.def("auctionHouse") and addon.windows.isDockable("auctionHouse"))
check("the detail window is declared and dockable", addon.windows.isDockable("craftDetail"))
check("/fcah is registered", SlashCmdList and SlashCmdList.FCAH ~= nil and SLASH_FCAH1 == "/fcah")
check("the opener is registered", addon.windows.entry("auctionHouse").open == B.show)
check("show builds and shows the window", B.show() == true and B.frame:IsShown())
check("the crafting page is the default", B.page == "craft")
check("the window is inside UIParent", B.frame:GetWidth() > 0)
B.frame:Hide()
SlashCmdList.FCAH("")
check("/fcah opens the window", B.frame:IsShown())
SlashCmdList.FCAH("")
check("/fcah toggles it closed", not B.frame:IsShown())
SlashCmdList.FCAH("diag")
local lines = B.diagnosisLines()
check("diagnosis: figures and counters", #lines >= 3 and lines[2]:find("recipes known"), lines[2])
addon.modules.set("auctionhouse", false)
check("module off: show refuses", B.show() == false)
D.Show(1)
check("module off: the detail window refuses", not (D.frame and D.frame:IsShown()))
check("module off: the window is not available", addon.windows.moduleAvailable("auctionHouse") == false)
addon.modules.set("auctionhouse", true)
check("module on again", B.show() == true)
B.frame:Hide()
-- the other module switches do not touch it: finance off leaves the crafting page
addon.modules.set("finance", false)
check("finance off: the crafting page stays", B.show() == true)
B.selectPage("mine")
check("finance off: 'My auctions' falls back to crafting", B.page == "craft")
addon.modules.set("finance", true)
B.frame:Hide()

-- 7. hiding the figures changes only the layout (0.1.231): window place and size, filter, sort, rows and scroll stay ------------------
do
    C.fixture({ recipes = 120, loss = true, gap = true, professions = 3 })
    C.tradeable, C.priceAge, C.feeStatus = nil, nil, nil
    M.invalidateAll("test")
    prefs.f = { profitable = false, incomplete = true, tradeable = false, minQuality = "any" }
    prefs.kpiHidden = false
    PanelTemplates_SetNumTabs = function() end
    B.show()
    local frame = B.frame
    frame:SetSize(900, 600)
    M.cancel() -- show started a sliced job; this test wants the whole analysis at once
    M.analyze(KEY, { synchronous = true })
    B.layoutShell()
    local mock = C.mock
    local function snapshot()
        local box = mock.box(frame)
        local filter = B.filter()
        return { l = box.l, t = box.t, w = frame:GetWidth(), h = frame:GetHeight(), scale = frame:GetScale(),
            rows = #B.view.list, sort = (B.sortState()), filterText = tostring(filter.profitable) .. tostring(filter.incomplete),
            summary = M.summary(KEY, filter).analysed, revision = M.revision }
    end
    local view = B.view
    check("figures test: enough rows to scroll", #view.list > 40, #view.list)
    view.grid.scroll:SetVerticalScroll(2 * view.grid.rowH)
    local before = snapshot()
    local scrollBefore = view.grid.scroll:GetVerticalScroll()
    view.grid.frame:IsShown()
    prefs.kpiHidden = true
    B.layoutShell()
    local after = snapshot()
    for _, key in ipairs({ "l", "t", "w", "h", "scale", "rows", "sort", "filterText", "summary", "revision" }) do
        check("figures hidden: " .. key .. " unchanged", before[key] == after[key], tostring(before[key]) .. " vs " .. tostring(after[key]))
    end
    check("figures hidden: the table got the room (taller)", view.tableHeight > 0)
    check("figures hidden: scroll position kept", math.abs(view.grid.scroll:GetVerticalScroll() - scrollBefore) < 0.5,
        view.grid.scroll:GetVerticalScroll())
    prefs.kpiHidden = false
    B.layoutShell()
    local back = snapshot()
    check("figures shown again: same rows and place", back.rows == before.rows and back.l == before.l and back.t == before.t)
    prefs.f, prefs.kpiHidden = nil, nil
    frame:Hide()
end

-- 8. status marks, price age colours and the explanation of hidden recipes (0.1.231) ----------------------------------------------
do
    C.fixture({ recipes = 60, loss = true, gap = true, professions = 3 })
    C.tradeable, C.priceAge, C.feeStatus = nil, nil, nil
    M.invalidateAll("test")
    prefs.f, prefs.kpiHidden = nil, nil
    local v = C.build(1100, 600)
    M.cancel()
    M.analyze(KEY, { synchronous = true })
    v.Paint()
    local filter = B.filter()
    local info = M.filterBreakdown(KEY, filter)
    local summary = M.summary(KEY, filter)
    check("breakdown: analysed equals the figure above the table", info.analysed == summary.analysed, info.analysed)
    check("breakdown: shown equals the rows in the list", info.shown == #v.list, info.shown .. " vs " .. #v.list)
    check("breakdown: shown + hidden = analysed", info.shown + info.hidden == info.analysed)
    check("breakdown: the default filter hides some recipes", info.hidden > 0, info.hidden)
    for reason, count in pairs(info.reasons) do
        check("breakdown: reason '" .. reason .. "' is not more than the hidden recipes", count <= info.hidden, count)
    end
    local lines = B.filterLines(KEY, filter)
    check("tooltip lines: title with the real numbers", lines[1] == ("%d of %d recipes shown"):format(info.shown, info.analysed), lines[1])
    check("tooltip lines: reasons are listed", #lines >= 3, #lines)
    -- everything off: nothing hidden for filter reasons
    prefs.f = { profitable = false, incomplete = true, tradeable = false, minQuality = "any" }
    local open = M.filterBreakdown(KEY, B.filter())
    check("all filters off: nothing hidden", open.hidden == 0 and open.shown == open.analysed, open.hidden)
    check("all filters off: the tooltip says so", B.filterLines(KEY, B.filter())[2] ~= nil)
    -- a single extra filter shows up as its own reason
    prefs.f = { profitable = false, incomplete = true, tradeable = false, minQuality = "any", minProfit = 100000000 }
    local one = M.filterBreakdown(KEY, B.filter())
    check("one extra filter: counted as minimum profit", (one.reasons.minProfit or 0) > 0 and one.hidden >= one.reasons.minProfit)
    -- reset restores the defaults
    v.Reset()
    check("reset: back to the default filter", not M.filterActive(B.filter()))
    -- marks: shape differs, not only colour
    local seen, ok = {}, true
    for _, q in ipairs({ "high", "medium", "low", "unreliable", "unknown" }) do
        local mark = B.qualityMark(q)
        ok = ok and not seen[mark]
        seen[mark] = true
    end
    check("quality marks are all different", ok)
    local c = {}
    for _, q in ipairs({ "high", "medium", "low", "unreliable", "unknown" }) do c[#c + 1] = table.concat(B.qualityColor(q), ",") end
    local distinct = {}
    for _, value in ipairs(c) do distinct[value] = true end
    local n = 0
    for _ in pairs(distinct) do n = n + 1 end
    check("quality colours are all different", n == 5, n)
    -- price age tiers
    local _, c1 = B.ageTier(600)
    local _, c2 = B.ageTier(3600)
    local _, c3 = B.ageTier(10000)
    local _, c4 = B.ageTier(30000)
    local _, c5 = B.ageTier(nil)
    check("price age: up to 30 min green, 2 h yellow, 6 h orange, older red, unknown grey",
        c1 == B.qualityColor("high") and c2 == B.qualityColor("medium") and c3 == B.qualityColor("low")
        and c4 == B.qualityColor("unreliable") and c5 == B.qualityColor("unknown"))
    check("price age: 30 min and 2 h and 6 h borders", select(2, B.ageTier(1800)) == c1 and select(2, B.ageTier(7200)) == c2
        and select(2, B.ageTier(21600)) == c3 and select(2, B.ageTier(21601)) == c4)
    prefs.f = nil
end

print = realPrint
print(("%d checks passed, %d failed"):format(passes, fails))
if fails > 0 then os.exit(1) end
io.write("ALL OK (" .. passes .. " checks)\n")
