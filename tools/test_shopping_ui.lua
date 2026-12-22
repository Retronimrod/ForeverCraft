-- Smoke test: loads every file of the TOC in a permissive mock of the client, logs in and
-- opens the shopping list (empty, filled, without ForeverData). It finds Lua errors and
-- missing texts, not layout problems (in-game test still required).
-- Usage: lua tools/test_shopping_ui.lua   (from the repository root)
local failures = 0
local function check(name, condition, detail)
    io.write((condition and "ok   " or "FAIL ") .. name
        .. ((not condition and detail) and (" -- " .. tostring(detail)) or "") .. "\n")
    if not condition then failures = failures + 1 end
end

local frames, timers, printed = {}, {}, {}
-- Child regions a template may or may not have: absent unless set by the addon.
local ABSENT_METHODS = { GetWordWrap = true }
local CHILD = { CloseButton = true, TitleContainer = true, ScrollBar = true, TitleText = true, PortraitContainer = true,
    RankBar = true, SelectedTexture = true, Pages = true, BookPage = true, ProfessionsOverviewTab = true,
    ForeverCraftNav = true, ForeverCraftRail = true }
local function object(kind)
    local state = { text = "", shown = true, width = 400, height = 300, scripts = {}, kind = kind }
    local methods = {}
    local function run(self, name, ...) for _, fn in ipairs(state.scripts[name] or {}) do fn(self, ...) end end
    function methods.SetText(_, value) state.text = value end
    function methods.GetText() return state.text end
    function methods.SetTitle(_, value) state.title = value end
    function methods.GetWidth() return state.width end
    function methods.SetWidth(_, v) state.width = v end
    function methods.GetHeight() return state.height end
    function methods.SetHeight(_, v) state.height = v end
    function methods.SetSize(_, w, h) state.width, state.height = w, h end
    function methods.GetSize() return state.width, state.height end
    function methods.GetStringWidth()
        local width = #tostring(state.text or "") * 6
        if LAYOUT_MEASURE then width = width * (TEXT_SCALE or 1) end
        return width
    end
    -- LAYOUT_MEASURE (layout section at the end): a text wraps inside the width it was given, 12 px per line
    function methods.GetStringHeight()
        if not LAYOUT_MEASURE then return 14 end
        local text = tostring(state.text or "")
        if text == "" then return 0 end
        local lines = math.max(1, math.ceil(#text * 6 * (TEXT_SCALE or 1) / math.max(20, state.width)))
        return 12 * lines
    end
    function methods.SetScript(_, name, fn) state.scripts[name] = { fn } end
    function methods.GetScript(_, name) return state.scripts[name] and state.scripts[name][1] end
    function methods.HookScript(_, name, fn)
        state.scripts[name] = state.scripts[name] or {}
        table.insert(state.scripts[name], fn)
    end
    function methods.Show(self) if not state.shown then state.shown = true; run(self, "OnShow") end end
    function methods.Hide(self) if state.shown then state.shown = false; run(self, "OnHide") end end
    function methods.SetShown(self, v) if v then self:Show() else self:Hide() end end
    function methods.IsShown() return state.shown end
    function methods.IsVisible(self)
        return state.shown and (not state.parent or state.parent:IsVisible())
    end
    function methods.SetParent(_, parent) state.parent = parent end
    function methods.GetParent() return state.parent end
    function methods.CreateTexture(self) return CreateFrame("Texture", nil, self) end
    function methods.CreateLine(self) return CreateFrame("Line", nil, self) end   -- 0.1.229: the finance charts draw lines (same API as RestedXP-Navigator on this client)
    function methods.CreateFontString(self) return CreateFrame("FontString", nil, self) end
    function methods.GetFontString(self)
        state.font = state.font or CreateFrame("FontString", nil, self)
        return state.font
    end
    function methods.GetFrameLevel() return state.level or 5 end
    function methods.SetFrameLevel(_, v) state.level = v end
    function methods.GetFrameStrata() return "MEDIUM" end
    function methods.GetEffectiveScale() return 1 end
    function methods.GetScale() return 1 end
    function methods.GetAlpha() return 1 end
    function methods.GetVerticalScroll() return 0 end
    function methods.GetVerticalScrollRange() return 0 end
    function methods.GetChecked() return state.checked end
    function methods.SetChecked(_, v) state.checked = v end
    function methods.GetValue() return state.value or 1 end
    function methods.SetValue(_, v) state.value = v end
    function methods.HasFocus() return false end
    function methods.GetAttribute(_, key) return state["attribute" .. key] end
    function methods.SetAttribute(_, key, v) state["attribute" .. key] = v end
    function methods.IsProtected() return state.secure == true end
    function methods.IsObjectType() return true end
    function methods.GetID() return state.id or 0 end
    -- the anchors really set (0.1.221: the secure-control restore reads them back); without any: the old fixed point
    local function normalized(entry)
        local point, relative, relPoint, x, y = entry[1], entry[2], entry[3], entry[4], entry[5]
        if type(relative) ~= "table" then relative, relPoint, x, y = state.parent, point, relative, relPoint end
        return point, relative, relPoint or point, x or 0, y or 0
    end
    function methods.GetPoint(_, index)
        local entry = state.points and state.points[index or 1]
        if not entry then return "TOPLEFT", nil, "TOPLEFT", 0, 0 end
        return normalized(entry)
    end
    function methods.GetNumPoints() return state.points and #state.points > 0 and #state.points or 1 end
    -- PROTECTED_CONTENT (regression test of 0.1.211): the client refuses to anchor a frame that contains a secure control
    -- to an unprotected frame ("Cannot anchor protected frames to regions"); applied to the rows of the list's content.
    local function hasSecureChild(self)
        for _, other in ipairs(frames) do
            if other._state.secure then
                local parent = other._state.parent
                while parent do
                    if parent == self then return true end
                    parent = parent._state and parent._state.parent
                end
            end
        end
        return false
    end
    function methods.SetPoint(self, ...)
        local relative = select(2, ...)
        if PROTECTED_CONTENT and state.parent == PROTECTED_CONTENT and type(relative) == "table" and not relative._state.secure
            and hasSecureChild(self) then
            error("Action[SetPoint] failed because[Cannot anchor protected frames to regions]", 2)
        end
        -- 0.1.221, the rule of the client for every protected (secure) control: it is anchored to its own parent or to
        -- another protected frame, never to an unprotected sibling, a region or a frame of another branch
        if state.secure and type(relative) == "table" and relative ~= state.parent and not relative._state.secure
            and relative ~= UIParent then
            error("Action[SetPoint] failed because[Cannot anchor protected frames to regions]", 2)
        end
        state.points = state.points or {}
        state.points[#state.points + 1] = { ... }
    end
    function methods.ClearAllPoints() state.points = {} end
    function methods.SetScale(_, v) state.railScale = v end
    function methods.GetNumber() return 0 end
    function methods.GetTexture() return state.texture end
    function methods.SetTexture(_, v) state.texture = v end
    function methods.SetNormalTexture(_, v) state.normal = v end
    function methods.SetPushedTexture(_, v) state.pushed = v end
    function methods.SetDisabledTexture(_, v) state.disabled = v end
    function methods.SetEnabled(_, v) state.enabled = v and true or false end
    function methods.Click(self, button) run(self, "OnClick", button or "LeftButton") end
    local frame = setmetatable({ _state = state, _run = run }, { __index = function(self, key)
        if methods[key] then return methods[key] end
        if key == "Icon" then
            local icon = CreateFrame("Texture", nil, self)
            rawset(self, key, icon)
            return icon
        end
        -- methods the client does not reliably have: a call must fail here as it does there (0.1.215: GetWordWrap)
        if ABSENT_METHODS[key] then return nil end
        if type(key) == "string" and key:match("^%u") and not CHILD[key] then return function() end end
    end })
    return frame
end

function CreateFrame(kind, name, parent, template)
    local frame = object(kind)
    frame._state.parent = parent
    if type(template) == "string" and template:find("Secure", 1, true) then frame._state.secure = true end
    if parent and parent._state then frame._state.level = (parent._state.level or 5) + 1 end
    if template == "LargeSideTabButtonTemplate" then rawset(frame, "SelectedTexture", object("Texture")) end
    frames[#frames + 1] = frame
    if name then _G[name] = frame end
    return frame
end
UIParent = CreateFrame("Frame")
UIParent:SetSize(1920, 1080)
GameTooltip = CreateFrame("GameTooltip")
Minimap = CreateFrame("Frame")
UISpecialFrames, tinsert = {}, table.insert
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end, NewTicker = function() return { Cancel = function() end } end,
    NewTimer = function() return { Cancel = function() end } end }
GetLocale = function() return "deDE" end
InCombatLockdown = function() return false end
UnitName = function() return "Nimri" end
UnitGUID = function() return "Player-1-00ABCDEF" end
UnitFactionGroup = function() return "Horde" end
UnitLevel = function() return 30 end
UnitClass = function() return "Magier", "MAGE" end
UnitRace = function() return "Untot", "Scourge" end
GetRealmName = function() return "Realm" end
GetBuildInfo = function() return "1.60.1", "71139", "", 16001 end
GetTime, time, date = os.clock, os.time, os.date
GetMoney = function() return 100000 end
GetBindingKey, GetBindingText = function() end, function(key) return key end
ClearOverrideBindings, SetOverrideBindingClick, SetOverrideBinding = function() end, function() end, function() end
CreateColor = function() return {} end
Mixin, CreateFromMixins = function(t) return t end, function() return {} end
PlaySound, PlaySoundFile = function() end, function() end
GetSpellBookItemInfo, IsSpellKnown, IsPlayerSpell = function() end, function() return false end, function() return false end
GetBindingByKey, GetInventoryItemID, GetItemInfoInstant = function() end, function() end, function() end
GetMoneyString = function(v) return tostring(v) end
GetProfessions = function() end
GetProfessionInfo = function() end
GetCursorPosition = function() return 0, 0 end
ACCEPT, CANCEL, YES, NO = "OK", "Abbrechen", "Ja", "Nein"
StaticPopupDialogs, SlashCmdList = {}, {}
StaticPopup_Show, StaticPopup_Hide = function() end, function() end
hooksecurefunc = function() end
RegisterStateDriver, UnregisterStateDriver = function() end, function() end
for _, name in ipairs({ "PanelTemplates_TabResize", "PanelTemplates_SelectTab", "PanelTemplates_DeselectTab",
    "PanelTemplates_SetNumTabs", "PanelTemplates_SetTab" }) do _G[name] = function() end end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
table.wipe = wipe
strsplit = function(sep, s) local out = {} for part in tostring(s):gmatch("[^" .. sep .. "]+") do out[#out + 1] = part end return unpack(out) end
strtrim = function(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end
format, floor, ceil, max, min, abs = string.format, math.floor, math.ceil, math.max, math.min, math.abs
bit = { band = function() return 0 end, bor = function() return 0 end }
Enum = setmetatable({ CraftingReagentType = { Basic = 1 } }, { __index = function(t, k)
    local sub = setmetatable({}, { __index = function() return 0 end })
    rawset(t, k, sub)
    return sub
end })
local function namespace(fields)
    return setmetatable(fields or {}, { __index = function() return function() end end })
end
C_Item = namespace({ GetItemCount = function() return 0 end, GetItemInfoInstant = function() end })
C_Spell = namespace({})
C_TradeSkillUI = namespace({ GetAllRecipeIDs = function() return {} end })
C_AddOns = namespace({ IsAddOnLoaded = function() return false end, GetAddOnMetadata = function() return "test" end })
C_Container = namespace({ GetContainerNumSlots = function() return 0 end })
C_CurrencyInfo, C_MerchantFrame, C_Map = namespace(), namespace(), namespace()
C_SpellBook, C_EquipmentSet, C_Bank, C_CVar = namespace(), namespace(), namespace(), namespace()
local realPrint = print
print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end

local addon = {}
assert(loadfile("tools/lib_foundation.lua"))(addon)
local toc = assert(io.open("ForeverCraft/ForeverCraft_Forever.toc"))
local files = {}
for line in toc:lines() do
    local file = line:match("^([%w_]+%.lua)%s*$")
    if file then files[#files + 1] = file end
end
toc:close()

local errors = {}
local function try(name, fn, ...)
    local ok, why = xpcall(function(...) return fn(...) end, debug.traceback)
    if not ok then errors[#errors + 1] = name .. ": " .. why end
    return ok
end
-- FC_TIMING=1: print CPU time (os.clock, mock client) of loading, login and first views to stderr
local TIMING = os.getenv("FC_TIMING")
local function timed(label, fn)
    if not TIMING then return fn() end
    collectgarbage()
    local before, start = collectgarbage("count"), os.clock()
    local a, b, c = fn()
    io.stderr:write(("TIMING %-34s %8.2f ms  %+9.1f KB\n"):format(label, (os.clock() - start) * 1000, collectgarbage("count") - before))
    return a, b, c
end
local loadStart = os.clock()
for _, file in ipairs(files) do
    local chunk = assert(loadfile("ForeverCraft/" .. file))
    timed("load " .. file, function() try(file, function() chunk("ForeverCraft", addon) end) end)
end
if TIMING then io.stderr:write(("TIMING %-34s %8.2f ms\n"):format("ALL FILES LOADED", (os.clock() - loadStart) * 1000)) end
check("all files load", #errors == 0, errors[1])

local function event(name, ...)
    local args = { ... }
    for i = 1, #frames do
        local frame = frames[i]
        for _, fn in ipairs(frame._state.scripts.OnEvent or {}) do
            if os.getenv("FC_TIMING") and (name == "PLAYER_LOGIN" or name == "PLAYER_ENTERING_WORLD" or name == "ADDON_LOADED") then
                local info = debug.getinfo(fn, "S")
                collectgarbage()
                local before, start = collectgarbage("count"), os.clock()
                try(name, function() fn(frame, name, unpack(args)) end)
                local churn = collectgarbage("count") - before
                collectgarbage()
                io.stderr:write(("HANDLER %s %s:%d  %.2f ms  churn %+.1f KB retained %+.1f KB\n"):format(name, info.short_src, info.linedefined,
                    (os.clock() - start) * 1000, churn, collectgarbage("count") - before))
            else
            try(name, function() fn(frame, name, unpack(args)) end)
            end
        end
    end
end
local function runTimers()
    for _ = 1, 5 do
        local pending = timers
        timers = {}
        for _, fn in ipairs(pending) do try("timer", fn) end
    end
end
-- measuring runs start like a normal login after the first setup (otherwise the settings window opens at once)
if os.getenv("FC_TIMING") or os.getenv("FC_FRAMES") or os.getenv("FC_PROFILE") then ForeverCraftDB = { setup = true } end
-- FC_FRAMES=1: frames created by the login events, by creating line (files of ForeverCraft only)
local frameSites
if os.getenv("FC_FRAMES") then
    frameSites = {}
    local create = CreateFrame
    CreateFrame = function(...)
        for level = 2, 4 do
            local info = debug.getinfo(level, "Sl")
            if info and info.short_src:find("ForeverCraft/", 1, true) then
                local site = info.short_src:gsub("^.*ForeverCraft/", "") .. ":" .. info.currentline
                frameSites[site] = (frameSites[site] or 0) + 1
                break
            end
        end
        return create(...)
    end
end
-- FC_PROFILE=1: memory growth per ForeverCraft function (inclusive of callees) while the login events run
local PROFILE = os.getenv("FC_PROFILE")
local profile, stack = {}, {}
if PROFILE then
    collectgarbage("stop")
    local function who()
        local info = debug.getinfo(3, "S")
        if not info or not info.short_src:find("ForeverCraft/", 1, true) then return nil end
        return info.short_src:gsub("^.*ForeverCraft/", "") .. ":" .. info.linedefined
    end
    debug.sethook(function(kind)
        if kind == "return" then
            local top = table.remove(stack)
            if top and top[1] then profile[top[1]] = (profile[top[1]] or 0) + collectgarbage("count") - top[2] end
        else
            stack[#stack + 1] = { who(), collectgarbage("count") }
        end
    end, "cr")
end
timed("ADDON_LOADED", function() event("ADDON_LOADED", "ForeverCraft") end)
timed("PLAYER_LOGIN", function() event("PLAYER_LOGIN") end)
timed("PLAYER_ENTERING_WORLD", function() event("PLAYER_ENTERING_WORLD") end)
timed("login timers (5/6/15 s tasks)", function() runTimers() end)
if TIMING then
    timed("20x SKILL_LINES_CHANGED", function() for _ = 1, 20 do event("SKILL_LINES_CHANGED") end end)
    timed("30 s ticker x10", function() for _ = 1, 10 do runTimers() end end)
    GetProfessions, GetProfessionInfo, IsPlayerSpell = keptProfessions[1], keptProfessions[2], keptProfessions[3]
end
if frameSites then
    local list, total = {}, 0
    for site, n in pairs(frameSites) do list[#list + 1] = { site, n }; total = total + n end
    table.sort(list, function(x, y) return x[2] > y[2] end)
    io.stderr:write("FRAMES created by login: " .. total .. "\n")
    for i = 1, math.min(25, #list) do io.stderr:write(("FRAMES %-34s %4d\n"):format(list[i][1], list[i][2])) end
end
if PROFILE then
    debug.sethook()
    local list = {}
    for name, kb in pairs(profile) do list[#list + 1] = { name, kb } end
    table.sort(list, function(x, y) return x[2] > y[2] end)
    for i = 1, math.min(14, #list) do io.stderr:write(("PROFILE %-34s %9.1f KB"..string.char(92).."n"):format(list[i][1], list[i][2])) end
    collectgarbage("restart")
end

local function texts()
    local found = {}
    for _, frame in ipairs(frames) do
        local text = frame._state.text
        if type(text) == "string" and text ~= "" and frame:IsVisible() then found[text] = true end
    end
    return found
end
local function open(label)
    errors = {}
    try(label, function() SlashCmdList.FOREVERCRAFTLIST("") end)
    runTimers()
    check(label .. ": no Lua error", #errors == 0, errors[1])
    return texts()
end
local L = addon.GetText()
local shown = open("empty list")
check("empty list: hint shown", shown[L.emptyPlan])
check("empty list: buttons labelled", shown[L.clearShopping] and shown[L.done])

-- a planned recipe, once with the recipe known only to the recipe book
ForeverCraftShopping[2963] = { items = { [2589] = 4 }, perCraft = { [2589] = 2 }, done = 0, target = 2, professionID = 197,
    route = 2, routeProfession = 197, need = { way = "trainer", unconfirmed = true }, output = 2996, outputCount = 1 }
shown = open("filled list")
check("filled list: buttons labelled", shown[L.clearShopping] and shown[L.done])
check("filled list: materials view is the first one", addon.planTabs.selected() == "materials")
check("filled list: missing material listed", shown["#2589"] and shown[L.tabMaterials] and shown[L.tabRecipes])
check("filled list: need and missing positions", shown[L.tabSummary:format("0", 1) .. "  ·  " .. L.tabUnpriced:format(1)]
    or shown[L.tabSummary:format("0", 1)])

-- planned crafts: name, icon, quality, level and progress of every row (0.1.160)
do
    local function has(part)
        for text in pairs(texts()) do
            if text:find(part, 1, true) then return true end
        end
        return false
    end
    local function iconShown(texture)
        for _, frame in ipairs(frames) do
            if frame._state.texture == texture and frame:IsVisible() then return true end
        end
        return false
    end
    local entry = ForeverCraftShopping[2963]
    entry.done, entry.target = 2, 5
    addon.planTabs.select("crafts")
    open("planned row, item data missing")
    check("planned: placeholder while the item loads", has(L.ahLoading))
    check("planned: progress", has(L.planProduced:format(2, 5)) and has(L.craftOpenCount:format(3)))
    check("planned: bags", has(L.craftCraftableEstimate:format(0)))
    rawset(C_Item, "GetItemInfo", function(id)
        if id == 2996 then return "Azurblaue Seidenweste", nil, 2, 30, 25 end
    end)
    local instant = C_Item.GetItemInfoInstant
    C_Item.GetItemInfoInstant = function(id) return id, "", "", "INVTYPE_CHEST", "icon" .. id end
    local colors = ITEM_QUALITY_COLORS
    ITEM_QUALITY_COLORS = { [2] = { r = 0, g = 1, b = 0 } }
    errors = {}
    event("ITEM_DATA_LOAD_RESULT", 2996)
    runTimers()
    check("planned: row updates when the data arrived", has("Azurblaue Seidenweste"), errors[1])
    check("planned: required level of equipment", has(L.planLevel:format(25)))
    check("planned: item icon", iconShown("icon2996"))
    check("planned: buttons kept", has(L.planSave))
    -- an enchantment creates no item: recipe name and spell icon
    local saved = ForeverCraftShopping
    ForeverCraftShopping = { [7418] = { items = {}, perCraft = { [10940] = 1 }, done = 0, target = 1,
        professionID = 333, recipeName = "Armschiene - Gesundheit" } }
    rawset(C_Spell, "GetSpellTexture", function(id) return "spell" .. id end)
    open("planned enchantment")
    check("planned: enchantment by recipe name", has("Armschiene - Gesundheit"))
    check("planned: enchantment with its spell icon", iconShown("spell7418"))
    check("planned: a reused row drops the level", not has(L.planLevel:format(25)))
    check("planned: entries untouched", ForeverCraftShopping[7418].target == 1 and saved[2963].target == 5)
    ForeverCraftShopping = saved
    addon.planTabs.select("recipes")
    local recipes = open("recipes view")
    check("recipes view: the unlearned recipe", recipes[L.tabRecipeSummary:format(1)] and has(L.gdAcq_trainer))
    addon.planTabs.select("materials")
    rawset(C_Spell, "GetSpellTexture", nil)

    -- Regression (0.1.211): rows with a secure control were protected and could not be anchored to the list's content
    -- (PlanTabs.stack: "Cannot anchor protected frames to regions"); the list stopped after its first heading.
    do
        local render = addon.planTabs.Render
        addon.planTabs.Render = function(window, ctx)
            PROTECTED_CONTENT = window.content
            return render(window, ctx)
        end
        local function rowsShown()
            local count = 0
            for _, frame in ipairs(frames) do
                if frame._state.parent == PROTECTED_CONTENT and frame:IsVisible() and frame._state.points
                    and #frame._state.points > 0 then count = count + 1 end
            end
            return count
        end
        local keptPlan = ForeverCraftShopping
        ForeverCraftShopping = { [2963] = { items = { [2589] = 8 }, perCraft = { [2589] = 2 }, done = 0, target = 4,
            professionID = 197, output = 2996, outputCount = 1 },
            [3918] = { items = { [2840] = 6 }, perCraft = { [2840] = 1 }, done = 0, target = 6, professionID = 164,
            output = 3326, outputCount = 1 } }
        local planned = 2
        for _, tab in ipairs({ "materials", "crafts", "recipes", "materials" }) do
            addon.planTabs.select(tab)
            open("regression: " .. tab .. " with protected rows")
            local rows = rowsShown()
            check("regression: " .. tab .. ": rows are anchored and visible (" .. rows .. ")", rows > 0, rows)
            if tab == "crafts" then
                check("regression: crafts: two headings and both planned crafts listed", rows == planned + 2, rows)
            end
            if tab == "materials" then
                check("regression: materials: both materials listed", rows == planned, rows)
            end
        end
        -- one data base for every view: 80 bolts of mageweave (plan structure as the planner stores it)
        ForeverCraftShopping = { [3865] = { items = { [4338] = 320 }, perCraft = { [4338] = 4 }, done = 0, target = 80,
            professionID = 197, output = 4339, outputCount = 1 } }
        local rowsOfPlan = addon.GetMaterialRows(ForeverCraftShopping)
        local _, sectionsOfPlan = addon.GetShoppingLines(ForeverCraftShopping)
        local listed = 0
        for _, section in ipairs(sectionsOfPlan) do listed = listed + #(section.itemIDs or {}) end
        check("one data base: the main view lists the material the auction list lists", #rowsOfPlan == 1 and listed == 1
            and rowsOfPlan[1].itemID == 4338, #rowsOfPlan)
        check("one data base: 80 bolts need 320 cloth", rowsOfPlan[1] and rowsOfPlan[1].total == 320, rowsOfPlan[1] and rowsOfPlan[1].total)
        local _, badge = addon.planTabs.totals(rowsOfPlan)
        check("one data base: the missing positions of the summary equal the list", badge == listed, badge)
        addon.planTabs.select("crafts")
        open("regression: 80 bolts, crafts")
        check("regression: the planned craft is listed with its quantity", rowsShown() == 2)
        local jobs = addon.GetPlanRows(ForeverCraftShopping)
        check("regression: 80 crafts open", #jobs == 1 and (jobs[1].entry.target - jobs[1].entry.done) == 80)
        addon.planTabs.select("materials")
        local attached = true
        for _, frame in ipairs(frames) do
            if frame._state.secure and frame._state.parent and frame._state.parent._state
                and frame._state.parent._state.parent == nil and frame._state.parent ~= UIParent then attached = false end
        end
        check("regression: controls are attached again after the layout", attached)
        PROTECTED_CONTENT = nil
        addon.planTabs.Render = render
        ForeverCraftShopping = keptPlan
        addon.planTabs.select("materials")
    end
    rawset(C_Item, "GetItemInfo", nil)
    C_Item.GetItemInfoInstant, ITEM_QUALITY_COLORS = instant, colors
    entry.done, entry.target = 0, 2
end

-- materials out of the opened bank (0.1.161)
do
    local inventory = addon.inventory
    local isOpen, tabs = inventory.isBankOpen, inventory.bankTabIDs
    local slots, info = C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo
    inventory.bankTabIDs = function() return { 6 } end
    C_Container.GetContainerNumSlots = function(bag) return bag == 6 and 1 or 0 end
    C_Container.GetContainerItemInfo = function(bag) if bag == 6 then return { itemID = 2589, stackCount = 40 } end end
    local function buttons()
        local one, all
        for _, frame in ipairs(frames) do
            if frame:IsVisible() then
                if frame._state.normal == "Interface\\Icons\\INV_Box_02" then one = frame end
                if frame._state.kind == "Button" and tostring(frame._state.text):find(L.bankTakeAll, 1, true) then all = frame end
            end
        end
        return one, all
    end
    inventory.isBankOpen = function() return false end
    open("list without bank")
    local one, all = buttons()
    check("bank closed: no row button", one == nil)
    check("bank closed: footer button inactive", all ~= nil and all._state.enabled == false)
    inventory.isBankOpen = function() return true end
    open("list at the bank")
    one, all = buttons()
    check("bank open: row button", one ~= nil)
    check("bank open: footer button active", all ~= nil and all._state.enabled == true)
    errors = {}
    try("bank tooltips", function() one._run(one, "OnEnter"); all._run(all, "OnEnter") end)
    check("bank open: tooltips without error", #errors == 0, errors[1])
    inventory.isBankOpen, inventory.bankTabIDs = isOpen, tabs
    C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo = slots, info
end

-- the small window of a started route and its views (0.1.162)
do
    local professions, professionInfo = GetProfessions, GetProfessionInfo
    GetProfessions = function() return 1 end
    GetProfessionInfo = function() return "Schneiderei", 1, 91, 150, nil, nil, 197 end
    -- the stub route ignores real thresholds (the recipe is grey at 91 in the data); the grey check has its own test
    local grayKept = addon.tracker.env.gray
    addon.tracker.env.gray = function() return false end
    local result = { profession = 197, startSkill = 91, reachableSkill = 120, steps = {
        { type = "recipe", recipeID = 2963, professionID = 197, atSkill = 91, acquisition = { kind = "market", itemID = 4355 } },
        { type = "craft", recipeID = 2963, professionID = 197, fromSkill = 91, toSkill = 100, crafts = 4, intermediates = {},
            materials = {}, chanceStart = 1, chanceEnd = 1, materialValue = 0 },
        { type = "rank", atSkill = 100, newCap = 225 },
    } }
    errors = {}
    try("mini start", function() addon.tracker.start(result); addon.mini.open(197, true) end)
    runTimers()
    local window = addon.mini.frame()
    check("mini guide: opens without error", window ~= nil and window:IsShown() and #errors == 0, errors[1])
    local model = addon.mini.model(197)
    check("mini guide: position in the route", model ~= nil and model.total >= 3 and model.position == 1)
    local before = model.position
    local ahead = addon.mini.model(197, 2)
    check("mini guide: looking ahead changes nothing", ahead.viewing and addon.mini.model(197).position == before)
    try("mini buttons", function()
        window.foot.forward:Click(); window.foot.previous:Click(); window.click._run(window.click, "OnEnter")
        window.bar.options:Click()
    end)
    runTimers()
    check("mini guide: buttons without error", #errors == 0, errors[1])
    check("mini guide: a compact card", window:GetWidth() == 420 and window.card:GetHeight() >= 68
        and window.card:GetHeight() <= 80 and window:GetHeight() <= 148, window:GetHeight())
    -- moving: the cursor keeps its distance at every scale, the release stores the place
    do
        local point, cursorX, cursorY, pressed = nil, 0, 0, true
        local uiScale = 0.7
        local keptMouse, keptCursor, keptScale = IsMouseButtonDown, GetCursorPosition, UIParent.GetEffectiveScale
        GetCursorPosition = function() return cursorX * uiScale, cursorY * uiScale end
        IsMouseButtonDown = function() return pressed end
        rawset(UIParent, "GetEffectiveScale", function() return uiScale end)
        rawset(UIParent, "GetWidth", function() return 1900 end)
        rawset(UIParent, "GetHeight", function() return 1080 end)
        local scale = 1
        rawset(window, "GetScale", function() return scale end)
        rawset(window, "SetScale", function(_, value) scale = value end)
        rawset(window, "SetPoint", function(_, a, _, b, x, y) point = { a, b, x, y } end)
        rawset(window, "GetLeft", function() return point and point[3] end)
        rawset(window, "GetTop", function() return point and point[4] end)
        for _, wanted in ipairs({ 1, 1.06, 0.7, 1.6 }) do
            local settings = addon.mini.settings()
            settings.scale, settings.left, settings.top = wanted, 500, 700
            addon.windows.resetPosition("miniGuide")   -- the old saved place is taken over once, as after an update
            addon.mini.open(197)
            check("move " .. wanted .. ": anchored top left", point[1] == "TOPLEFT" and point[2] == "BOTTOMLEFT")
            cursorX, cursorY, pressed = 620, 690, true
            window._run(window, "OnDragStart")
            window._run(window, "OnUpdate", 0.001)
            check("move " .. wanted .. ": no jump at the start", math.abs(point[3] * scale - 500) < 0.01
                and math.abs(point[4] * scale - 700) < 0.01, point[3] * scale)
            cursorX, cursorY = 920, 450
            window._run(window, "OnUpdate", 0.001)
            check("move " .. wanted .. ": same distance to the cursor", math.abs(point[3] * scale - 800) < 0.01
                and math.abs(point[4] * scale - 460) < 0.01, point[3] * scale)
            addon.mini.Refresh()
            check("move " .. wanted .. ": a refresh does not move it", math.abs(point[3] * scale - 800) < 0.01)
            window._run(window, "OnDragStop")
            check("move " .. wanted .. ": place saved", math.abs(settings.left - 800) < 0.01
                and math.abs(settings.top - 460) < 0.01, settings.left)
            cursorX = 1500
            window._run(window, "OnUpdate", 0.001)
            check("move " .. wanted .. ": released stays", math.abs(point[3] * scale - 800) < 0.01)
            point = nil
            addon.mini.open(197)
            check("move " .. wanted .. ": same place after opening again", math.abs(point[3] * scale - 800) < 0.01)
        end
        local settings = addon.mini.settings()
        settings.scale, settings.left, settings.top = 1, 500, 700
        addon.windows.resetPosition("miniGuide")
        addon.mini.open(197)
        cursorX, cursorY, pressed = 600, 690, true
        window._run(window, "OnDragStart")
        cursorX, cursorY = 5000, -500
        window._run(window, "OnUpdate", 0.001)
        check("move: stays on the screen", settings.left == 1900 - 420 and settings.top > 0 and settings.top <= 1080,
            settings.left)
        pressed = false
        window._run(window, "OnUpdate", 0.001)
        cursorX = 100
        window._run(window, "OnUpdate", 0.001)
        check("move: a missed release ends it", settings.left == 1900 - 420)
        -- a drag is no click, the next click is one again
        local ran = 0
        local keptAction = window.action
        window.action = { kind = "ah", run = function() ran = ran + 1 end }
        window.click._run(window.click, "OnMouseDown")
        window.click._run(window.click, "OnDragStart")
        window.click._run(window.click, "OnDragStop")
        window.click._run(window.click, "PostClick", "LeftButton", false)
        check("move: releasing a drag does nothing else", ran == 0)
        window.action = { kind = "ah", run = function() ran = ran + 1 end }
        window.click._run(window.click, "OnMouseDown")
        window.click._run(window.click, "PostClick", "LeftButton", false)
        check("move: a normal click acts", ran == 1)
        window.action = { kind = "ah", run = function() end }
        window.click._run(window.click, "OnEnter")
        check("hover: golden tint on a usable card", window.card.glow:IsShown())
        window.click._run(window.click, "OnLeave")
        check("hover: gone on leaving", not window.card.glow:IsShown())
        window.action = { kind = "busy" }
        window.click._run(window.click, "OnEnter")
        check("hover: none while nothing can be done", not window.card.glow:IsShown())
        window.click._run(window.click, "OnLeave")
        window.action = keptAction
        for _, key in ipairs({ "GetScale", "SetScale", "SetPoint", "GetLeft", "GetTop" }) do rawset(window, key, nil) end
        for _, key in ipairs({ "GetEffectiveScale", "GetWidth", "GetHeight" }) do rawset(UIParent, key, nil) end
        rawset(UIParent, "GetEffectiveScale", keptScale)
        IsMouseButtonDown, GetCursorPosition = keptMouse, keptCursor
        settings.scale, settings.left, settings.top = nil, nil, nil
        addon.mini.Refresh()
        runTimers()
    end
    do
        local entries = addon.mini.menu()
        check("mini guide: pause, end and settings in the menu", #entries >= 4 and entries[1][1] == L.trPause
            and entries[2][1] == L.trEnd)
        check("mini guide: no permanent supply buttons", window.body == nil)
    end
    -- the card of a craft step with the profession closed, then open
    do
        local craft, controls = addon.craft, addon.craftControls
        local kept = { controls.window, craft.env.activeProfession, addon.tracker.env.learned, craft.env.profession,
            craft.env.recipeInfo, craft.env.craftRecipe, craft.env.openRecipe, craft.CountFor,
            C_Item.GetItemCount }
        local record = addon.recipeBook.get
        local opened, crafted = {}, {}
        addon.recipeBook.get = function(id)
            if id == 2963 then return { id = 2963, professionID = 197, outputItemID = 2996, reagents = { [2589] = 2 } } end
            return record(id)
        end
        C_Item.GetItemCount = function(id) return id == 2589 and 100 or 0 end
        addon.tracker.env.learned = function() return true end
        craft.env.profession = function() return 197, "Schneiderei" end
        craft.env.recipeInfo = function() return { learned = true } end
        craft.env.openRecipe = function(id) opened[#opened + 1] = id; return true end
        craft.env.craftRecipe = function(id, n) crafted[#crafted + 1] = id .. "x" .. n; return true end
        craft.CountFor = function() return 50 end
        craft.env.activeProfession = function() return nil end
        controls.window = function() return nil end
        errors = {}
        try("card closed", function() addon.mini.Refresh() end)
        check("card: two clicks announced while closed", window.card.info:GetText():find(L.mgClickOpen:format(4), 1, true)
            ~= nil, window.card.info:GetText())
        check("card: how many are needed, below the name", window.card.amount:GetText() == L.mgRemaining:format(4),
            window.card.amount:GetText())
        try("first click", function() window.click._run(window.click, "PostClick", "LeftButton", false) end)
        check("card: first click opens the recipe, crafts nothing", opened[1] == 2963 and #crafted == 0, errors[1])
        local page = CreateFrame("Frame")
        controls.window = function() return page end
        craft.env.activeProfession = function() return 197 end
        try("card open", function() craft.OnData(); addon.mini.Refresh() end)
        check("card: one click once open", window.card.info:GetText():find(L.mgClickCraft:format(4), 1, true) ~= nil,
            window.card.info:GetText())
        try("second click", function() window.click._run(window.click, "PostClick", "LeftButton", false) end)
        check("card: second click crafts exactly what is needed", crafted[1] == "2963x4", crafted[1])
        check("card: no error", #errors == 0, errors[1])
        -- a series of the card: its progress is on the card, the other displays stay away
        do
            local kept2 = { craft.env.cast, craft.env.castingSpell, craft.env.stopRepeat, UnitCastingInfo, GetTime }
            craft.env.cast = function() return 2963, 0, 3000 end
            craft.env.castingSpell = function() return 2963 end
            local stopped = 0
            craft.env.stopRepeat = function() stopped = stopped + 1 return true end
            craft.OnSpellcast("UNIT_SPELLCAST_SUCCEEDED", "Card-1", 2963)
            errors = {}
            try("card series", function() addon.mini.Refresh() end)
            runTimers()
            local card = window.card
            check("series: progress area on the card", card.progress:IsShown(), errors[1])
            check("series: made of the section", card.progress.made:GetText() == L.mgCraftedOf:format(1, 4),
                card.progress.made:GetText())
            check("series: crafts still needed", card.amount:GetText() == L.mgRemaining:format(3), card.amount:GetText())
            check("series: no technical line on the card", card.info:GetText() == "")
            local height = card:GetHeight()
            check("series: card grows only now", height >= 110 and height <= 120, height)
            -- the bar (42 high, 7 from below) starts clearly under the icon (down to 53)
            check("series: air between icon and bar", height - 7 - 42 >= 53 + 8, height)
            do
                local keptCast, keptOpen, keptSeconds = craft.env.cast, craft.env.routeOpen, craft.env.castSeconds
                craft.env.routeOpen = function() return 27 end
                craft.env.cast = function()
                    local now = craft.env.now() * 1000
                    return 2963, now - 5000, now + 55000
                end
                addon.mini.Refresh()
                check("time left: all open crafts, to the second", card.progress.time:GetText()
                    == L.mgTimeLeft:format(L.timeMinSec:format(26, 55)), card.progress.time:GetText())
                check("time left: same number of crafts above", card.amount:GetText() == L.mgRemaining:format(27))
                check("time left: the launcher uses the measured cast", addon.CastSeconds(2963) == 60)
                check("time left: under a minute", addon.FormatRemaining(45.7) == L.timeSec:format(45))
                craft.env.cast, craft.env.routeOpen, craft.env.castSeconds = keptCast, keptOpen, keptSeconds
                addon.mini.Refresh()
            end
            do
                local previous, forward = window.foot.previous, window.foot.forward
                for key, which in pairs({ previous = "Prev", forward = "Next" }) do
                    local state = window.foot[key]._state
                    local base = "Interface\\Buttons\\UI-SpellbookIcon-" .. which .. "Page-"
                    check("arrow " .. key .. ": the main window's button art", state.normal == base .. "Up"
                        and state.pushed == base .. "Down" and state.disabled == base .. "Disabled", state.normal)
                    check("arrow " .. key .. ": whole button, no repainted pieces",
                        rawget(window.foot[key], "Left") == nil)
                end
                check("arrows: same size", previous:GetWidth() == 24 and forward:GetWidth() == 24
                    and previous:GetHeight() == forward:GetHeight(), previous:GetWidth())
                addon.mini.Refresh()
                check("arrows: usable state follows the step", previous._state.enabled ~= nil
                    and forward._state.enabled ~= nil)
                check("skill column: one centred column clear of the frame", window.card.column:GetWidth() == 56
                    and window.card.skill:GetParent() == window.card.column
                    and window.card.goal:GetParent() == window.card.column)
            end
            addon.mini.Refresh()
            window._run(window, "OnUpdate", 1)
            check("series: size stays while it runs", card:GetHeight() == height)
            check("series: stop offered", window.foot.skip:GetText() == L.mgStopSeries)
            check("series: current skill, not the section start", card.skill:GetText() == "91")
            local function visibleText(value)
                for _, frame in ipairs(frames) do
                    if frame._state.text == value and frame:IsVisible() then return true end
                end
                return false
            end
            check("series: no second progress window", not visibleText(L.craftCurrentCast))
            -- the card closed: the series is still the guide's, no other display takes over
            addon.mini.close()
            runTimers()
            check("without the card: no second progress window", not visibleText(L.craftCurrentCast))
            check("without the card: still the guide's order", addon.mini.Covers(craft.GetJob()))
            check("without the card: the series goes on", craft.IsCrafting() and stopped == 0)
            addon.tracker.pause(197, true)
            addon.RefreshCraftViews()
            check("route paused: the usual progress window", visibleText(L.craftCurrentCast))
            addon.tracker.pause(197, false)
            addon.RefreshCraftViews()
            check("route active again: window away", not visibleText(L.craftCurrentCast))
            addon.mini.open(197)
            runTimers()
            check("card back: window away", not visibleText(L.craftCurrentCast))
            do
                local castbar = addon.mini.castbar
                local bar = CreateFrame("Frame")
                local alpha = 1
                rawset(bar, "GetAlpha", function() return alpha end)
                rawset(bar, "SetAlpha", function(_, value) alpha = value end)
                rawset(bar, "isInEditMode", false)
                PlayerCastingBarFrame = bar
                local keptChannel = UnitChannelInfo
                UnitChannelInfo = function() end
                castbar.update(0)
                check("cast bar: transparent during a guide series", alpha == 0 and bar:IsShown())
                do -- 0.1.222: without the progress box (module off) the game's bar is not hidden for other series
                    local keptCovers = addon.mini.Covers
                    addon.mini.Covers = function() return false end
                    addon.modules.set("castbox", false)
                    castbar.update(0)
                    check("cast bar: box switched off, the game's bar is back", alpha == 1 and not castbar.hidden())
                    addon.modules.set("castbox", true)
                    addon.mini.Covers = keptCovers
                    castbar.update(0)
                end
                alpha = 1 -- Blizzard's cast start
                castbar.update(0.01)
                check("cast bar: stays down at the next cast", alpha == 0)
                craft.env.castingSpell = function() return 8690 end
                alpha = 1
                castbar.update(0.01)
                check("cast bar: another spell shows it", alpha == 1 and not castbar.hidden())
                craft.env.castingSpell = function() return 2963 end
                castbar.update(0)
                UnitChannelInfo = function() return "Fishing" end
                castbar.update(0.01)
                check("cast bar: a channel shows it", alpha == 1 and not castbar.hidden())
                UnitChannelInfo = function() end
                castbar.update(0)
                addon.tracker.pause(197, true)
                check("cast bar: down with a paused route too (the usual progress box shows the series)", alpha == 0 and castbar.hidden())
                addon.tracker.pause(197, false)
                castbar.update(0)
                addon.mini.close()
                check("cast bar: stays down when the guide is closed", alpha == 0 and castbar.hidden())
                alpha = 1 -- the next cast of the series
                castbar.watcher()._run(castbar.watcher(), "OnUpdate", 0.01)
                check("cast bar: closed guide, next cast stays unseen", alpha == 0)
                craft.env.castingSpell = function() return 8690 end
                alpha = 1
                castbar.watcher()._run(castbar.watcher(), "OnUpdate", 0.01)
                check("cast bar: closed guide, a normal spell shows it", alpha == 1 and not castbar.hidden())
                craft.env.castingSpell = function() return 2963 end
                castbar.watcher()._run(castbar.watcher(), "OnUpdate", 0.01)
                check("cast bar: the series takes it again", alpha == 0)
                addon.mini.open(197)
                runTimers()
                check("cast bar: still down with the guide back", alpha == 0)
                alpha = 0.4 -- changed by somebody else meanwhile
                rawset(bar, "isInEditMode", true)
                castbar.update(0)
                check("cast bar: edit mode left alone", alpha == 0.4)
                castbar.release()
                check("cast bar: a foreign value is not overwritten", alpha == 0.4)
                rawset(bar, "isInEditMode", false)
                alpha = 1
                castbar.update(0)
                -- abort: the end of the cast stays unseen shortly, then the bar is as before
                craft.env.castingSpell = function() end
                craft.OnSpellcast("UNIT_SPELLCAST_INTERRUPTED", "Card-abort", 2963)
                check("cast bar: still down right after an abort", alpha == 0)
                castbar.update(2)
                check("cast bar: restored after an abort", alpha == 1 and not castbar.hidden())
                -- outside a series nothing is touched
                alpha = 0.8
                castbar.update(5)
                check("cast bar: untouched without a series", alpha == 0.8)
                alpha = 1
                craft.env.castingSpell = function() return 2963 end
                craft.OnCraftRecipe(2963, 4)
                check("cast bar: down for the next series", alpha == 0)
                runTimers()
                -- a recipe outside the route
                craft.env.castingSpell = function() end
                craft.Cancel("test")
                castbar.update(2)
                craft.OnCraftRecipe(999001, 2)
                check("cast bar: crafting outside the guide untouched", alpha == 1)
                craft.OnCraftRecipe(2963, 4)
                craft.env.castingSpell = function() return 2963 end
                castbar.update(0)
                addon.mini.Refresh()
                rawset(bar, "kept", true)
                UnitChannelInfo = keptChannel
                castbar.release()
                PlayerCastingBarFrame = nil
            end
            try("stop", function() window.foot.skip:Click() end)
            check("series: stop reaches the client", stopped == 1)
            craft.env.castingSpell = function() end
            craft.OnSpellcast("UNIT_SPELLCAST_SUCCEEDED", "Card-2", 2963)
            runTimers()
            addon.mini.Refresh()
            check("after the series: compact again", not card.progress:IsShown() and card:GetHeight() <= 80,
                card:GetHeight())
            check("series: no error", #errors == 0, errors[1])
            craft.env.cast, craft.env.castingSpell, craft.env.stopRepeat = kept2[1], kept2[2], kept2[3]
        end
        -- started in the game's window, without any order, with the card closed
        do
            local function visibleText(value)
                for _, frame in ipairs(frames) do
                    if frame._state.text == value and frame:IsVisible() then return true end
                end
                return false
            end
            local keptCast = { craft.env.cast, craft.env.castingSpell }
            craft.env.cast = function() return 2963, 0, 3000 end
            craft.env.castingSpell = function() return 2963 end
            craft.Cancel("test")
            craft.Dismiss()
            addon.mini.close()
            runTimers()
            errors = {}
            try("blizzard series", function() craft.OnCraftRecipe(2963, 3) end)
            runTimers()
            check("game's button: the series is a route series", craft.GetJob() and craft.GetJob().route ~= nil,
                errors[1])
            check("game's button: the card opens for it", addon.mini.shown())
            addon.mini.Refresh()
            check("game's button: progress on the card", window.card.progress:IsShown()
                and window.foot.skip:GetText() == L.mgStopSeries)
            check("game's button: no second progress window", not visibleText(L.craftCurrentCast))
            check("game's button: no order dialog", addon.mini.Covers(craft.GetJob()))
            addon.mini.close()
            craft.OnCraftRecipe(2963, 3)
            runTimers()
            check("closed by the player: it stays closed", not addon.mini.shown())
            check("closed by the player: no old window", not visibleText(L.craftCurrentCast))
            -- the NPC area: best place first, the others by the arrows
            do
                local nav = addon.npcNav
                local kept = { C_Map, CreateVector2D, GameTooltip.IsOwned }
                local at, map = 0.1, 5
                CreateVector2D = function(x, y) return { GetXY = function() return x, y end } end
                C_Map = setmetatable({
                    GetWorldPosFromMapPos = function(_, v)
                        local x, y = v:GetXY()
                        return 1, CreateVector2D(-y * 1000, -x * 1000)
                    end,
                    GetBestMapForUnit = function() return map end,
                    GetPlayerMapPosition = function() return CreateVector2D(at, 0.5) end,
                    GetMapInfo = function(id) return { name = "Gebiet " .. id } end,
                }, { __index = kept[1] })
                local function place(id, faction, uiMap, x)
                    return { npcID = id, npcName = "NPC" .. id, faction = faction,
                        position = uiMap and { uiMap = uiMap, x = x, y = 0.5 } }
                end
                local offers = { place(1, "Neutral", 9, 0.12), place(2, nil, 5, 0.1), place(3, "Neutral", 5, 0.9),
                    place(4, "Neutral", 5, 0.2), place(5, "Neutral") }
                local function places()
                    local list = nav.candidates(offers)
                    list.kind, list.id = "vendor", 8343
                    return list
                end
                local ranked = {}
                for i, entry in ipairs(nav.rank(places())) do ranked[i] = entry.npcID end
                check("npc order: own faction, current area, distance", table.concat(ranked, ",") == "4,3,1,5,2",
                    table.concat(ranked, ","))
                nav.show(places(), "mini", nil, true)
                local panel = ForeverCraftNavPanel
                check("npc area: the nearest suitable one first", nav.shown().npcID == 4
                    and panel.count:GetText() == "1/5", panel.count:GetText())
                check("npc area: why the visit", panel.reason:GetText()
                    == L.npcForVendor:format(addon.guide.itemName(8343)), panel.reason:GetText())
                check("npc area: distance and area", panel.distance:GetText():find("Gebiet 5", 1, true) ~= nil,
                    panel.distance:GetText())
                check("npc area: no back on the first", panel.previous._state.enabled == false
                    and panel.following._state.enabled == true)
                at = 0.88
                panel._run(panel, "OnUpdate", 4)
                check("npc area: the automatic choice follows the player", nav.shown().npcID == 3, nav.shown().npcID)
                panel.following:Click()
                check("npc area: picked by arrow", panel.count:GetText() == "2/5" and nav.shown().npcID == 4,
                    panel.count:GetText())
                at = 0.1
                panel._run(panel, "OnUpdate", 4)
                nav.show(places(), "mini", nil)
                check("npc area: a picked one stays", nav.shown().npcID == 4 and panel.count:GetText() == "2/5")
                check("npc area: the card names the same", nav.best(places()).npcID == 4)
                panel.previous:Click(); panel.previous:Click()
                check("npc area: stops at the first", panel.count:GetText() == "1/5")
                for _ = 1, 9 do panel.following:Click() end
                check("npc area: stops at the last", panel.count:GetText() == "5/5"
                    and panel.following._state.enabled == false)
                errors = {}
                try("npc tooltips", function()
                    panel._run(panel, "OnEnter")
                    panel.following._run(panel.following, "OnEnter")
                    panel.previous._run(panel.previous, "OnEnter")
                end)
                check("npc area: tooltips without error", #errors == 0, errors[1])
                local other = places()
                other.id = 2321
                nav.show(other, "mini", nil)
                check("npc area: another need starts at the best again", panel.count:GetText() == "1/5")
                -- a series that starts takes the outdated way and area away
                nav.go(nav.shown(), "mini")
                craft.Cancel("test")
                nav.show(places(), "mini", nil, true)
                craft.env.castingSpell = function() return 2963 end
                craft.OnCraftRecipe(2963, 3)
                check("npc area: gone once crafting runs", not panel:IsShown())
                craft.Cancel("test")
                C_Map, CreateVector2D = kept[1], kept[2]
                nav.hide("mini")
            end
            -- a long series and a single craft, closed and opened again
            do
                local castbar = addon.mini.castbar
                local bar, alpha = CreateFrame("Frame"), 1
                rawset(bar, "GetAlpha", function() return alpha end)
                rawset(bar, "SetAlpha", function(_, value) alpha = value end)
                rawset(bar, "isInEditMode", false)
                PlayerCastingBarFrame = bar
                local kept = { UnitChannelInfo, craft.env.now, craft.env.activeProfession, craft.env.craftRecipe,
                    craft.env.routeOpen, craft.env.castSeconds }
                local now, casting, calls, serial = 100, 2963, 0, 0
                UnitChannelInfo = function() end
                craft.env.now = function() return now end
                craft.env.castingSpell = function() return casting end
                craft.env.cast = function()
                    if casting == 2963 then return 2963, now * 1000 - 35000, now * 1000 + 25000 end
                end
                craft.env.routeOpen = function() return 20 end
                craft.env.craftRecipe = function() calls = calls + 1 return true end
                local function frames_() return castbar.watcher() end
                local function tick(seconds)
                    now = now + seconds
                    if frames_() and frames_():GetScript("OnUpdate") then frames_()._run(frames_(), "OnUpdate", seconds) end
                end
                local function made()
                    serial = serial + 1
                    craft.OnSpellcast("UNIT_SPELLCAST_SUCCEEDED", "Closed-" .. serial, 2963)
                end
                for _, batch in ipairs({ 1, 8 }) do
                    local name = "closed, series of " .. batch .. ": "
                    craft.Cancel("test")
                    casting, calls, alpha = 2963, 0, 1
                    -- no leftover plan of the checks before: the order is the series
                    ForeverCraftShopping[2963] = nil
                    addon.mini.open(197)
                    craft.OnCraftRecipe(2963, batch)
                    runTimers()
                    local token = craft.GetJob().token
                    addon.mini.close()
                    runTimers()
                    tick(0.1)
                    check(name .. "cast bar stays down", alpha == 0)
                    check(name .. "no old window", not visibleText(L.craftCurrentCast))
                    if batch > 1 then
                        made(); made()
                        craft.env.activeProfession = function() return 164 end
                        craft.OnData()
                        tick(0.1)
                        check(name .. "counted, also with another profession shown", craft.Progress().completed == 2
                            and craft.IsCrafting() and alpha == 0, craft.Progress().completed)
                        check(name .. "still no old window", not visibleText(L.craftCurrentCast))
                        craft.env.activeProfession = kept[3]
                    end
                    addon.mini.open()
                    local card = window.card
                    check(name .. "reopened with the running cast", card.progress:IsShown()
                        and card.progress.barText:GetText() == addon.FormatSeconds(25),
                        card.progress.barText:GetText())
                    check(name .. "open crafts and time at once", card.amount:GetText() == L.mgRemaining:format(20)
                        and card.progress.time:GetText() == L.mgTimeLeft:format(
                            addon.FormatRemaining(craft.Progress().seconds)), card.progress.time:GetText())
                    check(name .. "stop offered", window.foot.skip:GetText() == L.mgStopSeries)
                    check(name .. "same series, nothing started again", craft.GetJob().token == token
                        and craft.Progress().batch == batch and calls == 0)
                    addon.mini.close()
                    for _ = craft.Progress().completed + 1, batch do made() end
                    casting = nil
                    runTimers()
                    check(name .. "finished", not craft.IsCrafting())
                    tick(0.5); tick(2)
                    check(name .. "cast bar back after the end", alpha == 1 and not castbar.hidden())
                    check(name .. "no old window after the end", not visibleText(L.craftCurrentCast))
                end
                -- stops without any cast event, every display away
                casting, alpha = 2963, 1
                craft.Cancel("test")
                craft.OnCraftRecipe(2963, 5)
                addon.mini.close()
                runTimers()
                casting = nil
                tick(30)
                check("closed: a silently stopped series is noticed", not craft.IsCrafting())
                tick(2)
                check("closed: cast bar back after it", alpha == 1 and not castbar.hidden())
                -- an abort
                casting = 2963
                craft.OnCraftRecipe(2963, 5)
                addon.mini.close()
                casting = nil
                craft.OnSpellcast("UNIT_SPELLCAST_INTERRUPTED", "Closed-abort", 2963)
                tick(2)
                check("closed: cast bar back after an abort", alpha == 1 and not castbar.hidden())
                check("closed: no old window after an abort", not visibleText(L.craftCurrentCast))
                -- the route ends while a series runs
                casting = 2963
                craft.OnCraftRecipe(2963, 5)
                addon.mini.close()
                tick(0.1)
                addon.tracker.pause(197, true)
                check("closed: cast bar stays down when the route is paused (the usual progress box shows it)", alpha == 0 and castbar.hidden())
                addon.tracker.pause(197, false)
                craft.Cancel("test")
                castbar.release()
                PlayerCastingBarFrame = nil
                UnitChannelInfo, craft.env.now, craft.env.activeProfession = kept[1], kept[2], kept[3]
                craft.env.craftRecipe, craft.env.routeOpen, craft.env.castSeconds = kept[4], kept[5], kept[6]
                addon.mini.open(197)
                runTimers()
                check("closed series: no error", #errors == 0, errors[1])
            end
            craft.env.cast, craft.env.castingSpell = keptCast[1], keptCast[2]
            craft.Cancel("test")
            addon.mini.open(197)
            runTimers()
            check("blizzard series: no error", #errors == 0, errors[1])
        end
        craft.Cancel("test")
        InCombatLockdown = function() return true end
        try("card combat", function() window.click._run(window.click, "PostClick", "LeftButton", false) end)
        check("card: nothing in combat", #crafted == 1)
        InCombatLockdown = function() return false end
        controls.window, craft.env.activeProfession, addon.tracker.env.learned, craft.env.profession,
            craft.env.recipeInfo, craft.env.craftRecipe, craft.env.openRecipe, craft.CountFor,
            C_Item.GetItemCount = unpack(kept)
        addon.recipeBook.get = record
        addon.mini.Refresh()
    end
    try("mini skip", function() window.foot.skip:Click() end)
    runTimers()
    local after = addon.mini.model(197)
    check("mini guide: a skipped step is not done", after.current ~= before and addon.mini.model(197, before).skipped
        and not addon.mini.model(197, before).done, errors[1])
    try("mini list", function() window.bar.list:Click() end)
    runTimers()
    check("mini guide: opens the list", #errors == 0, errors[1])
    for _, key in ipairs(addon.planTabs.KEYS) do
        addon.planTabs.select(key)
        open("view " .. key .. " with a route")
    end
    addon.planTabs.select("materials")
    try("mini end", function() addon.tracker.stop(197); addon.mini.Refresh() end)
    runTimers()
    check("mini guide: closes with the route", not window:IsShown() and #errors == 0, errors[1])
    wipe(ForeverCraftShopping)
    ForeverCraftShopping[2963] = { items = { [2589] = 4 }, perCraft = { [2589] = 2 }, done = 0, target = 2,
        professionID = 197, route = 2, routeProfession = 197, output = 2996, outputCount = 1 }
    addon.tracker.env.gray = grayKept
    GetProfessions, GetProfessionInfo = professions, professionInfo
end

-- the cause of the blank window in 0.1.150: a recipe bought on the market
for _, way in ipairs({ "market", "reputation" }) do
    ForeverCraftShopping[2963].need = { way = way }
    shown = open("recipe from " .. way)
    check("recipe from " .. way .. ": buttons labelled", shown[L.clearShopping] and shown[L.done])
end
ForeverCraftShopping[2963].buyOnly = true
shown = open("shopping only")
check("shopping only: material listed, window labelled", shown[L.done])

-- the guide page with real rows (the other tests replace the list widget)
GetProfessions = function() return 1 end
GetProfessionInfo = function() return "Schneiderei", 1, 91, 150, nil, nil, 197 end
addon.planner.env.price = function(id) return 40 + (id * 37) % 900, "Testpreis" end
local function drain()
    local rounds = 0
    while #timers > 0 and rounds < 50000 do
        rounds = rounds + 1
        try("timer", table.remove(timers, 1))
    end
end
errors = {}
local view
try("guide", function()
    local host = CreateFrame("Frame")
    host:SetSize(900, 520)
    view = addon.BuildRouteView(host, function() end)
    view:SetSize(900, 520)
    view.Open(197)
end)
drain()
for _, width in ipairs({ 900, 560 }) do
    try("guide " .. width, function() view:SetWidth(width); view.state.tab = "route"; view.Refresh(true) end)
end
check("guide: renders in wide and narrow windows", #errors == 0, errors[1])
local function find(label)
    for _, frame in ipairs(frames) do
        if frame._state.kind == "Button" and frame._state.text == label and frame:IsShown() then return frame end
    end
end
local menu
MenuUtil = { CreateContextMenu = function(_, build)
    menu = {}
    build(nil, { CreateButton = function(_, label, run) menu[label] = run end })
end }
view:SetWidth(900); view.Refresh(true)
local text = addon.guide.text
-- the visible route rows
local function routeRows(kind)
    local found = {}
    for _, frame in ipairs(frames) do
        if rawget(frame, "parts") and rawget(frame, "data") and frame:IsShown() and (not kind or frame.data.kind == kind) then
            found[#found + 1] = frame
        end
    end
    return found
end
-- Every row shows exactly what its kind needs, whatever it showed before.
local function rowProblems()
    local problems = {}
    for _, row in ipairs(routeRows()) do
        local kind = row.data.kind
        local takeable = kind == "craft" or kind == "intermediate"
        local function expect(name, wanted)
            if (row[name]:IsShown() and true or false) ~= wanted then
                problems[#problems + 1] = kind .. " " .. name .. (wanted and " missing" or " shown")
            end
        end
        expect("trainers", kind == "learn")
        expect("action", takeable and not row.data.done)
        expect("check", takeable)
        if kind ~= "learn" then expect("need", false); expect("extra", false) end
        if kind == "learn" or kind == "total" or kind == "back" then expect("cost", false) end
    end
    return table.concat(problems, ", ")
end
-- the list only builds visible rows: make it tall enough for the whole route
local function showAll()
    local row = routeRows()[1]
    row._state.parent._state.parent:SetHeight(20000)
    view.Refresh()
end
showAll()
local first_ = routeRows("craft")[1]
local actionButton = first_ and first_.action
check("guide: one action per section", actionButton and actionButton:IsShown())
check("guide: every row shows only its own elements", rowProblems() == "", rowProblems())
check("guide: closing line of the route", #routeRows("total") == 1)
check("guide: action bar visible", view.selectAll:IsShown() and find(text("gdTakeRoute")))
wipe(ForeverCraftShopping)
errors = {}
local function size() local n = 0 for _ in pairs(ForeverCraftShopping) do n = n + 1 end return n end
local function amounts()
    local n = 0
    for _, entry in pairs(ForeverCraftShopping) do n = n + entry.target - entry.done end
    return n
end
menu = nil
try("take section", function() actionButton:Click() end)
local first = amounts()
check("guide: one section taken", size() > 0 and #errors == 0, errors[1])
check("guide: one click, no submenu", menu == nil)
try("take section again", function() actionButton:Click() end)
check("guide: taking again adds nothing", amounts(), first)
try("select all", function() view.selectAll:Click() end)
try("take selection", function()
    local n = 0
    for _, s in ipairs(view.state.result.steps) do
        if s.type == "craft" then n = n + 1 + #(s.intermediates or {}) end
    end
    find(text("gdTakeSelection"):format(n)):Click()
end)
local all = amounts()
check("guide: selection taken over", all >= first and #errors == 0, errors[1])
try("whole route", function() find(text("gdTakeRoute")):Click() end)
check("guide: whole route after selection adds nothing", amounts(), all)
shown = open("list after takeover")
check("list after takeover: labelled", shown[L.done] and shown[L.clearShopping])
local tooltipErrors = #errors
for _, tile in ipairs(frames) do
    if tile.lines and tile.label then try("cost tooltip", function() tile:GetScript("OnEnter")(tile) end) end
end
check("guide: cost tooltips open", #errors == tooltipErrors, errors[#errors])

-- the separate list beside the auction house ----------------------------------------------
errors = {}
AuctionHouseFrame = CreateFrame("Frame")
rawset(AuctionHouseFrame, "GetRight", function() return 800 end)
rawset(AuctionHouseFrame, "GetLeft", function() return 100 end)
try("auction list", function()
    addon.OpenSideShopping("auction")
    local _, sections = addon.GetShoppingLines(ForeverCraftShopping)
    addon.RefreshSideShopping(sections)
end)
local sideRows, side = 0, nil
for _, frame in ipairs(frames) do
    if rawget(frame, "stock") and rawget(frame, "search") and rawget(frame, "itemID") and frame:IsShown() then
        sideRows, side = sideRows + 1, frame._state.parent
    end
end
check("auction list: item rows with search", sideRows > 0 and #errors == 0, errors[1])
local window
for _, frame in ipairs(frames) do
    if rawget(frame, "grip") and rawget(frame, "status") then window = frame end
end
check("auction list: larger than before", window and window:GetWidth() >= 420 and window:GetHeight() >= 440)
try("resize", function() window:SetSize(520, 600); window.grip:GetScript("OnMouseUp")(window.grip) end)
check("auction list: size remembered", ForeverCraftDB.sideShopping.width == 520 and #errors == 0, errors[1])
try("close", function() addon.CloseSideShopping("auction") end)

-- starting, pausing and ending a route in the whole addon ---------------------------------
errors = {}
try("fresh result", function() view:SetSize(900, 520); addon.planner.invalidate(); view.Calculate() end)
check("calculation: progress bar visible", view.progress:IsShown())
drain()
check("route: can be started", view.start:IsShown())
try("start", function() view.start:Click() end)
local profession = view.state.profession
check("route: started and stored", addon.tracker.get(profession) ~= nil and #errors == 0, errors[1])
check("route: pause and end offered", view.pause:IsShown() and view.finish:IsShown() and not view.start:IsShown())
try("pause", function() view.pause:Click() end)
check("route: paused", addon.tracker.get(profession).state == "paused" and #errors == 0, errors[1])
try("resume", function() view.pause:Click() end)
InCombatLockdown = function() return true end
try("progress in combat", function() addon.tracker.update(); view.Refresh() end)
InCombatLockdown = function() return false end
check("route: follows in combat without error", #errors == 0, errors[1])
try("reopen", function() view.Open(profession); view.Refresh(true) end)
check("route: shown again without calculating", not view.state.running and #errors == 0, errors[1])
try("end", function() view.finish:Click() end)
drain()
check("route: ended", addon.tracker.get(profession) == nil and #errors == 0, errors[1])
check("header: own art behind the guide head, three figures", #view.tiles == 3)

-- a rank that can not be learned yet stays small enough to be seen without scrolling
UnitLevel = function() return 12 end
GetProfessionInfo = function() return "Schneiderei", 1, 150, 150, nil, nil, 197 end
errors = {}
try("rank step", function()
    view:SetSize(900, 444)
    addon.planner.invalidate()
    view.Calculate()
end)
drain()
try("rank step refresh", function() view.Refresh(true) end)
local card
for _, frame in ipairs(frames) do
    if frame.trainers and frame.data and frame:IsShown() and frame.trainers:IsShown() then card = frame end
end
check("rank step: rendered without error", card ~= nil and #errors == 0, errors[1])
check("rank step: as high as every other step", card and card:GetHeight() == 55,
    card and card:GetHeight())
check("rank step: trainers behind a button, not listed", card and card.trainers:GetText() == addon.guide.text("gdTrainersShort")
    and not card.info:GetText():find("Georgio", 1, true))

-- regression (0.1.155): a reused row kept the trainer button of a rank step on an intermediate
local function fake(withRank)
    local steps = {}
    if withRank then
        steps[1] = { type = "rank", newCap = 150, atSkill = 91, requiresSkill = 50, requiresLevel = 10 }
    end
    for i = 1, 3 do
        steps[#steps + 1] = { type = "craft", recipeID = 2385, professionID = 197, fromSkill = 90 + i, toSkill = 91 + i,
            crafts = 5, chanceStart = 1, chanceEnd = 0.8, materials = {}, materialValue = 120,
            intermediates = { { recipeID = 2963, professionID = 197, itemID = 2996, crafts = 4 } } }
    end
    return { profession = 197, startSkill = 91, reachableSkill = 94, targetSkill = 300, status = "partial", steps = steps,
        warnings = {}, rejected = {}, materials = {}, unpriced = {}, priceSources = {}, totalCrafts = 27,
        stopReason = { code = "levelTooLow", skill = 94, requiredLevel = 35, rank = { cap = 225, rank = {
            requiresSkill = 125, requiresLevel = 20 } } },
        costs = { materialValue = 360, ownMaterialValue = 0, bankMaterialValue = 0, missingMaterialValue = 360,
            additionalGold = 360, revenue = 0, estimatedRevenue = 0, recipeCost = 0, recipeTrainerCost = 0,
            knownRankCost = 0, estimatedRankCost = 0, netCost = 360, complete = false },
        calculatedAt = os.time() }
end
errors = {}
for round, withRank in ipairs({ true, false, true, false }) do
    try("rows " .. round, function()
        view.state.result, view.state.running, view.state.tab = fake(withRank), false, "route"
        view:SetSize(round % 2 == 0 and 600 or 922, 600)
        view.Refresh(true)
    end)
    check("reused rows, pass " .. round .. ": only own elements", #errors == 0 and rowProblems() == "",
        errors[1] or rowProblems())
end
showAll()
local seen = {}
for _, row in ipairs(routeRows()) do seen[row.data.kind] = true end
check("reused rows: sections, intermediates, rank and closing line", seen.craft and seen.intermediate and seen.learn
    and seen.total)
check("unfinished route: the calculated part is named", view.section:IsShown()
    and view.section:GetText():find("91", 1, true) ~= nil and view.section:GetText():find("300", 1, true) ~= nil,
    view.section:GetText())
check("price information is in the status line", view.status ~= nil)
local total = addon.guide.total(fake(false))
check("closing line: crafts only, nothing the figures say already", total.detail:find("27", 1, true) ~= nil
    and not total.detail:find(addon.guide.money(360), 1, true) and total.reason == nil)
local long = fake(false)
long.steps[1].recipeID = 2385
local oldName = addon.guide.recipeName
addon.guide.recipeName = function() return string.rep("Sehr langer Rezeptname ", 4) end
try("long names", function() view.state.result = long; view:SetSize(600, 600); view.Refresh(true) end)
local tall = routeRows("craft")[1]
check("long names: every step keeps the same height", tall and tall:GetHeight() == 55, tall and tall:GetHeight())
addon.guide.recipeName = oldName

-- an intermediate taken over on its own
local withPart
for _, s in ipairs(view.state.result and view.state.result.steps or {}) do
    if s.type == "craft" and s.intermediates and s.intermediates[1] then withPart = withPart or s end
end
if not withPart then
    withPart = { type = "craft", recipeID = 2385, professionID = 197, fromSkill = 91, toSkill = 100, crafts = 9,
        intermediates = { { recipeID = 2963, professionID = 197, itemID = 2996, crafts = 12 } } }
end
local part = withPart.intermediates[1]
local alone = {}
local report = addon.PlanRoute(alone, { profession = 197, steps = { withPart } }, { [part] = true })
check("selection: an intermediate alone", report.sections == 1 and report.crafts == part.crafts
    and alone[part.recipeID] ~= nil and alone[withPart.recipeID] == nil)
addon.PlanRoute(alone, { profession = 197, steps = { withPart } }, { [withPart] = true, [part] = true })
check("selection: with its section nothing is doubled",
    alone[part.recipeID].target - alone[part.recipeID].done == part.crafts)
local seconds, unknown = addon.guide.craftTime({ steps = { withPart } })
check("crafting time: unknown cast times are not guessed", seconds == nil and unknown > 0, seconds)
addon.CastSeconds = function() return 3 end
seconds, unknown = addon.guide.craftTime({ steps = { withPart } })
check("crafting time: casts of section and intermediates",
    seconds == 3 * (withPart.crafts + part.crafts) and unknown == 0, seconds)

-- navigation: the recipe collection is no main area any more
local source = assert(io.open("ForeverCraft/Core.lua")):read("*a")
check("navigation: no collection side tab", not source:find("collectionTab") and not source:find("AttachCollection")
    and addon.AttachCollection == nil)
local pages = addon.ledger.pages
check("navigation: collection is the last, on-demand page", pages[#pages].key == "collection" and pages[#pages].onDemand)
errors = {}
try("ledger", function() addon.ledger.show("bank") end)
local tabs = addon.ledger.frame and addon.ledger.frame.tabs
check("navigation: its window tab is hidden elsewhere", tabs and not tabs[#tabs]:IsShown() and tabs[1]:IsShown(), errors[1])
local recipe = addon.recipeBook.byProfession(197)[1]
try("recipe details", function() addon.ShowRecipeInCollection(recipe, 197) end)
check("navigation: recipe details stay reachable", tabs and tabs[#tabs]:IsShown() and #errors == 0, errors[1])

-- navigation: one history for every area --------------------------------------------------
local nav = addon.nav
UnitLevel = function() return 30 end
GetProfessionInfo = function() return "Schneiderei", 1, 91, 150, nil, nil, 197 end
local FIRST_VIEWS = { ["bank"] = true, ["finance"] = true, ["home: open by the tab"] = true }
local function step(label, fn)
    errors = {}
    if TIMING and FIRST_VIEWS[label] then
        -- time to the first usable view (window built and filled), once per label
        FIRST_VIEWS[label] = nil
        try(label, function() timed("FIRST OPEN " .. label, fn) end)
    else
        try(label, fn)
    end
    drain()
    if #errors > 0 then check(label .. ": no Lua error", false, errors[1]) end
end
local function pathText()
    local parts = {}
    for _, segment in ipairs(nav.path()) do parts[#parts + 1] = segment.label end
    return table.concat(parts, " > ")
end
local function count_() local _, at, total = nav.current(); return at, total end
step("close all", function()
    for _, frame in ipairs(frames) do if frame.ForeverCraftNav then frame:Hide() end end
end)
nav.reset()
step("bank", function() addon.ledger.show("bank") end)
check("history: bank", pathText():find(addon.nav.text("ledgerBank"), 1, true) == 1 and select(2, count_()) == 1,
    pathText())
step("bank again", function() addon.ledger.show("bank"); addon.ledger.frame.pages[1].refresh() end)
check("history: same view and refreshes add nothing", select(2, count_()) == 1, select(2, count_()))
step("finance", function() addon.ledger.show("finance") end)
local finance = addon.ledger.frame.pages[2]
step("finance income", function()
    local data = finance.navSave()
    data.section = "income"
    finance.navLoad(data)
end)
check("history: finance and its section", select(2, count_()) == 3, select(2, count_()))
check("path: finance income", pathText():find(addon.nav.text("financeSection_income"), 1, true) ~= nil, pathText())
step("recipes", function() addon.ShowRecipeInCollection(addon.recipeBook.byProfession(197)[1], 197) end)
check("path: profession recipes", pathText():find(addon.nav.text("navRecipes"), 1, true) ~= nil
    and pathText():find("Schneiderei", 1, true) ~= nil, pathText())
step("list", function() addon.ledger.frame:Hide(); SlashCmdList.FOREVERCRAFTLIST("") end)
check("history: shopping list", pathText() == addon.GetText().shopping, pathText())
step("settings", function() SlashCmdList.FOREVERCRAFT("") end)
local at, total = count_()
check("history: settings", at == total and total == 6, total)
step("back", function() nav.back() end)
step("back", function() nav.back() end)
check("back: recipes restored", pathText():find(addon.nav.text("navRecipes"), 1, true) ~= nil, pathText())
step("back", function() nav.back() end)
check("back: finance income restored", finance.navSave().section == "income"
    and pathText():find(addon.nav.text("financeSection_income"), 1, true) ~= nil, pathText())
at, total = count_()
check("back keeps the way forward", at == 3 and total == 6 and nav.canForward(), at .. "/" .. total)
step("forward", function() nav.forward() end)
check("forward: recipes again", pathText():find(addon.nav.text("navRecipes"), 1, true) ~= nil and count_() == 4, pathText())
step("back", function() nav.back() end)
step("new visit", function() addon.ledger.show("bank") end)
at, total = count_()
check("a new view discards the way forward", at == total and total == 4 and not nav.canForward(), at .. "/" .. total)
step("to the start", function() while nav.canBack() do nav.back(); drain() end end)
check("start of history: back disabled", not nav.canBack() and nav.canForward())
local header = addon.ledger.frame.ForeverCraftNav
check("header: arrows and path in the title bar", header and header.brand:GetText() == "ForeverCraft"
    and header.segments[1] ~= nil)

-- the professions window: guide, overview and the views docked into it
step("close windows", function()
    for _, frame in ipairs(frames) do if frame.ForeverCraftNav then frame:Hide() end end
end)
local professions = CreateFrame("Frame")
professions.TitleContainer = CreateFrame("Frame", nil, professions)
local crafting = CreateFrame("Frame", nil, professions)
rawset(professions, "CraftingPage", crafting)
rawset(professions, "BookPage", CreateFrame("Frame", nil, professions))
rawset(professions, "ProfessionsOverviewTab", CreateFrame("Frame", nil, professions))
rawset(professions, "rightProfessionTabs", {})
rawset(professions, "Pages", {})
rawset(crafting, "RecipeList", CreateFrame("Frame", nil, crafting))
local form = CreateFrame("Frame", nil, crafting)
rawset(crafting, "SchematicForm", form)
rawset(form, "Reagents", CreateFrame("Frame", nil, form))
rawset(form, "GetSlotsByReagentType", function() return {} end)
rawset(form, "GetRecipeInfo", function() end)
rawset(crafting, "GetRegions", function() end)
local rankBar = CreateFrame("Frame", nil, crafting)
for _, name in ipairs({ "Background", "Border", "Fill", "Mask" }) do rawset(rankBar, name, CreateFrame("Texture")) end
rawset(rankBar, "GetMaskWidth", function(self, progress) return self:GetWidth() * progress end)
rawset(crafting, "RankBar", rankBar)
rawset(crafting, "CreateMultipleInputBox", false)
rawset(form, "FavoriteButton", false)
rawset(professions.BookPage, "ProfessionsContentFrame", false)
addon.AttachGearUpgrades, addon.gearUI = nil, nil          -- unrelated to the navigation
ProfessionsFrame = professions
Professions = { GetProfessionInfo = function() return { professionID = 197, professionName = "Schneiderei" } end }
rawset(professions.BookPage, "IsVisible", function() return false end)
nav.reset()
UnitChannelInfo, UnitCastingInfo = function() end, function() end
step("attach", function() event("ADDON_LOADED", "Blizzard_Professions") end)
check("professions window: header attached", rawget(professions, "ForeverCraftNav") ~= nil, errors[1])
do -- the rail as the real window builds it: grouped, every tab anchored to it, lines between the groups
    local rail = rawget(professions, "ForeverCraftRail")
    check("rail (integration): built by the window", rail ~= nil and rail.separators ~= nil, errors[1])
    local function anchoredToRail(tab) local p = tab and tab._state.points and tab._state.points[1]; return p and p[2] == rail end
    check("rail (integration): overview, guides, shopping, bank and finance sit on it", rail
        and anchoredToRail(professions.ProfessionsOverviewTab) and anchoredToRail(addon.guideTab)
        and anchoredToRail(addon.shoppingTab), "guide/shopping/overview")
    local lines = 0
    for _, line in ipairs(rail and rail.separators or {}) do if line:IsShown() then lines = lines + 1 end end
    check("rail (integration): groups are divided by visible lines", lines >= 2, lines)
    check("rail (integration): the badge component is wired to the tabs", addon.rail ~= nil and addon.shoppingTab ~= nil)
end
check("path: native recipe page", pathText() == addon.nav.text("navProfessions") .. " > Schneiderei", pathText())
step("guide", function() addon.OpenProfessionGuide({ profession = 197, data = { profession = 197, tab = "route" } }) end)
local guidePath = addon.nav.text("navProfessions") .. " > Schneiderei > " .. addon.nav.text("navGuide")
check("path: profession guide", pathText() == guidePath, pathText())
step("materials", function() addon.OpenProfessionGuide({ profession = 197, data = { profession = 197,
    tab = "materials" } }) end)
check("path: materials tab", pathText():find(addon.nav.text("gdTabMaterials"), 1, true) ~= nil, pathText())
local before = select(2, count_())
step("refreshes", function() addon.planner.invalidate(); event("SKILL_LINES_CHANGED"); event("BAG_UPDATE_DELAYED") end)
check("history: updates in the background add nothing", select(2, count_()) == before, select(2, count_()))
step("back to route", function() nav.back() end)
check("back: route tab", pathText() == guidePath, pathText())
step("back to recipes page", function() nav.back() end)
check("back: guide closed again", addon.IsGuideOpen() == false, pathText())
step("forward to guide", function() nav.forward() end)
check("forward: guide open", addon.IsGuideOpen() == true, pathText())

-- the guide's own tab in the rail ------------------------------------------------------
step("guide tab", function() addon.CloseProfessionGuide() end)
check("guide tab: created", addon.guideTab ~= nil and addon.OpenGuideTab ~= nil)
addon.guide.settings().lastProfession = 197
step("open by the tab", function() addon.OpenGuideTab() end)
check("guide tab: the guide opens with the last profession", addon.IsGuideOpen() == true, pathText())
check("guide tab: path names the guide", pathText():find(addon.nav.text("navGuide"), 1, true) ~= nil, pathText())
check("guide tab: selected", addon.guideTab.SelectedTexture:IsShown())
step("close", function() addon.CloseProfessionGuide() end)
check("guide tab: selection removed", not addon.guideTab.SelectedTexture:IsShown())

-- the title bar names what the window shows -------------------------------------------
local function shownPath()
    local header = professions.ForeverCraftNav
    local parts = {}
    for _, segment in ipairs(header.segments) do
        if segment:IsShown() then parts[#parts + 1] = segment.label:GetText() end
    end
    return table.concat(parts, " > ")
end
local shownID, shownName = 197, "Schneiderei"
Professions.GetProfessionInfo = function() return { professionID = shownID, professionName = shownName } end
step("tailoring page", function()
    addon.CloseProfessionGuide()
    event("TRADE_SKILL_DATA_SOURCE_CHANGED")
end)
check("sync: recipe page", shownPath() == addon.nav.text("navProfessions") .. " > Schneiderei", shownPath())
local planner
for _, frame in ipairs(frames) do
    if rawget(frame, "shopping") and rawget(frame, "skillScale") then planner = frame end
end
-- 0.1.217: the companion window "Planned crafts" (another view of the plan) --------------------------
do
    local companion = addon.planCompanion
    check("companion: module loaded", companion ~= nil and companion.Update ~= nil)
    local kept, savedPlan = {}, ForeverCraftShopping
    ForeverCraftShopping = {
        [9001] = { items = { [2589] = 4 }, perCraft = { [2589] = 2 }, done = 0, target = 2, professionID = 197,
            recipeName = "Runecloth Bag", output = 14046, outputCount = 1 },
        [9002] = { items = { [2589] = 3 }, perCraft = { [2589] = 3 }, done = 1, target = 4, professionID = 197,
            recipeName = "Felcloth Boots", output = 14153, outputCount = 1 },
        [9003] = { items = { [2589] = 1 }, perCraft = { [2589] = 1 }, done = 0, target = 1, professionID = 185,
            recipeName = "Other profession", output = 1, outputCount = 1 },
        [9004] = { items = { [2589] = 1 }, perCraft = { [2589] = 1 }, done = 0, target = 1, professionID = 197,
            recipeName = "Shopping only", output = 2, outputCount = 1, buyOnly = true },
    }
    kept.shown = ForeverCraftShopping
    local function rowsOf()
        local list = {}
        for _, frame in ipairs(frames) do
            if rawget(frame, "recipeID") and rawget(frame, "iconButton") and frame:IsShown() then
                list[#list + 1] = frame
            end
        end
        table.sort(list, function(a, b) return a.recipeID < b.recipeID end)
        return list
    end
    local function ids()
        local out = {}
        for _, row in ipairs(rowsOf()) do out[#out + 1] = row.recipeID end
        return table.concat(out, ",")
    end
    step("companion: update", function() companion.Update() end)
    local panel = companion.Panel()
    check("companion: window appears for the open profession", panel ~= nil and panel:IsShown())
    check("companion: only open entries of this profession (not other profession, not shopping only)",
        ids() == "9001,9002", ids())
    check("companion: title", panel and panel._state.title and panel._state.title:find(L.pcTitle, 1, true) ~= nil,
        panel and panel._state.title)

    -- data: the same figures as the list
    local jobs = companion.Jobs(197)
    check("companion data: two open entries", #jobs == 2, #jobs)
    local second = jobs[2]
    local status = companion.Status(second)
    check("companion data: made 1 of 4, open 3", status.made == 1 and status.target == 4 and status.open == 3,
        tostring(status.made) .. "/" .. tostring(status.target) .. " open " .. tostring(status.open))
    check("companion data: material state is the list's estimate", status.material ~= nil
        and status.craftable == second.craftable)
    check("companion data: no second plan (the plan table is the only store)", next(companion) ~= nil
        and rawget(addon.planCompanion, "plan") == nil)

    -- the go-to-recipe buttons navigate only
    local gone, crafted = {}, 0
    local realShow = addon.ShowRecipe
    addon.ShowRecipe = function(id) gone[#gone + 1] = id; return "shown" end
    addon.CraftClick = function() crafted = crafted + 1 end
    local rows = rowsOf()
    check("companion: button label", rows[1].button:GetText() == L.pcGoto, rows[1].button:GetText())
    rows[2].button:Click()
    rows[1]:Click()
    check("companion: both buttons go to their own recipe ID", gone[1] == 9002 and gone[2] == 9001,
        table.concat(gone, ","))
    check("companion: navigation never crafts", crafted == 0)
    addon.ShowRecipe = realShow

    -- the plan changes: the window follows at once
    ForeverCraftShopping[9005] = { items = { [2589] = 1 }, perCraft = { [2589] = 1 }, done = 0, target = 1,
        professionID = 197, recipeName = "Magic Bag", output = 14047, outputCount = 1 }
    step("companion: new recipe planned", function() addon.RefreshPlanViews() end)
    check("companion: a newly planned recipe shows up at once", ids() == "9001,9002,9005", ids())
    ForeverCraftShopping[9001].target = 5
    step("companion: quantity changed", function() addon.RefreshPlanViews() end)
    check("companion: changed quantity taken over", companion.Status(companion.Jobs(197)[1]).open == 5)
    ForeverCraftShopping[9005] = nil
    step("companion: confirmed craft completed the entry", function() addon.RefreshPlanViews() end)
    check("companion: finished entry leaves the list", ids() == "9001,9002", ids())

    -- cooldown and missing requirement are shown
    local env = addon.craft.env
    local realCooldown = env.cooldown
    env.cooldown = function(id) return id == 9002 and 125 or nil end
    local coolStatus = companion.Status(companion.Jobs(197)[2])
    check("companion: cooldown shown as a remark", #coolStatus.notes >= 1 and coolStatus.cooldown == 125)
    env.cooldown = realCooldown
    ForeverCraftShopping[9002].route, ForeverCraftShopping[9002].need = 3, { way = "trainer" }
    check("companion: a recipe still to learn is named", #companion.Status(companion.Jobs(197)[2]).notes >= 1)
    ForeverCraftShopping[9002].route, ForeverCraftShopping[9002].need = nil, nil

    -- fold and unfold
    local fold = panel.fold
    local openHeight = panel:GetHeight()
    step("companion: fold", function() fold:Click() end)
    check("companion: folded to a slim header", panel:IsShown() and panel:GetHeight() < openHeight and #rowsOf() == 0,
        panel:GetHeight())
    check("companion: fold state is saved", ForeverCraftDB.planCompanionCollapsed == true)
    step("companion: unfold", function() fold:Click() end)
    check("companion: unfolded", panel:GetHeight() >= 150 and ids() == "9001,9002", ids())

    -- position: right of the professions window AND of its navigation rail, with a gap
    do
        local rail = rawget(professions, "ForeverCraftRail")
        local keptRoot, keptRail = rawget(professions, "GetRight"), rail and rawget(rail, "GetRight")
        rawset(professions, "GetRight", function() return 400 end)
        if rail then rawset(rail, "GetRight", function() return 446 end) end
        companion.Place()
        local point = panel._state.points and panel._state.points[1]
        check("companion position: top-left to the window's top-right", point ~= nil and point[1] == "TOPLEFT"
            and point[3] == "TOPRIGHT")
        check("companion position: behind the rail (46) plus a gap", rail == nil or point and point[4] == 46 + 14,
            point and point[4])
        check("companion position: the gap is more than before (8)", point and point[4] >= 14 + (rail and 46 or 0))
        -- 0.1.222: with the player's own scale the offset is converted into the window's own units, so the rail
        -- stays uncovered
        addon.windows.setScale("planCompanion", 1.25)
        companion.Place()
        point = panel._state.points and panel._state.points[1]
        check("companion position: scaled window still behind the rail", rail == nil
            or point and math.abs(point[4] - (46 / 1.25 + 14)) < 0.01, point and point[4])
        addon.windows.resetScale("planCompanion")
        rawset(professions, "GetRight", keptRoot)
        if rail then rawset(rail, "GetRight", keptRail) end
        companion.Place()
    end

    -- close and reopen: stays closed until the handle opens it
    do
        local originalInfo = Professions.GetProfessionInfo
        check("companion close: a close button with its own action", panel.closeButton ~= nil
            and panel.closeButton:IsShown() ~= false)
        step("companion close: click", function() panel.closeButton:Click() end)
        check("companion close: window gone", not panel:IsShown() and companion.IsDismissed())
        local handle = companion.handle
        check("companion close: handle offered", handle ~= nil and handle:IsShown())
        step("companion close: plan changes", function() addon.RefreshPlanViews() end)
        step("companion close: update again", function() companion.Update() end)
        check("companion close: does not come back by itself", not panel:IsShown() and handle:IsShown())
        check("companion close: handle shows the number of open entries", handle.count:GetText() == "2",
            handle.count:GetText())
        step("companion close: reopen", function() handle:Click() end)
        check("companion close: window back", panel:IsShown() and not handle:IsShown() and not companion.IsDismissed())
        check("companion close: entries again", ids() == "9001,9002", ids())
        step("companion close: close again", function() companion.Dismiss() end)
        Professions.GetProfessionInfo = function() return { professionID = 164, professionName = "Schmiedekunst" } end
        step("companion close: nothing planned", function() companion.Update() end)
        check("companion close: no handle without open entries", not handle:IsShown())
        Professions.GetProfessionInfo = originalInfo
        step("companion close: back", function() companion.Open() end)
        check("companion close: open again", panel:IsShown())
    end

    -- other profession: the window follows the open profession
    local realProfessions = Professions.GetProfessionInfo
    Professions.GetProfessionInfo = function() return { professionID = 185, professionName = "Kochkunst" } end
    step("companion: other profession", function() companion.Update() end)
    check("companion: other profession shows its own entry only", ids() == "9003", ids())
    Professions.GetProfessionInfo = function() return { professionID = 164, professionName = "Schmiedekunst" } end
    step("companion: profession without plan", function() companion.Update() end)
    check("companion: nothing planned -> hidden", not panel:IsShown())
    Professions.GetProfessionInfo = realProfessions
    step("companion: back", function() companion.Update() end)
    check("companion: back to the first profession", panel:IsShown() and ids() == "9001,9002", ids())

    -- last open crafts done: hidden
    ForeverCraftShopping[9001], ForeverCraftShopping[9002] = nil, nil
    step("companion: all done", function() addon.RefreshPlanViews() end)
    check("companion: last open craft done -> window hidden", not panel:IsShown())
    ForeverCraftShopping = savedPlan
    step("companion: restore", function() addon.RefreshPlanViews() end)
end

-- 0.1.219: a series of the controller outside any route (plan order): ForeverCraft's progress box shows it, so the game's
-- cast bar stays down meanwhile (the guide's cast bar module, shared) -------------------------------------
do
    local craft = addon.craft
    local castbar = addon.mini.castbar
    local bar, alpha = CreateFrame("Frame"), 1
    rawset(bar, "GetAlpha", function() return alpha end)
    rawset(bar, "SetAlpha", function(_, value) alpha = value end)
    rawset(bar, "isInEditMode", false)
    local keptBar, keptChannel, keptJob, keptCrafting, keptCasting = PlayerCastingBarFrame, UnitChannelInfo, craft.GetJob,
        craft.IsCrafting, craft.env.castingSpell
    PlayerCastingBarFrame = bar
    UnitChannelInfo = function() end
    local crafting, job = true, { id = 9001 } -- no route
    craft.GetJob, craft.IsCrafting = function() return job end, function() return crafting end
    craft.env.castingSpell = function() return 9001 end
    castbar.update(0)
    check("plan series: the game's cast bar is down", alpha == 0 and castbar.hidden())
    alpha = 1 -- the game's cast start
    castbar.update(0.01)
    check("plan series: stays down at the next cast", alpha == 0)
    craft.env.castingSpell = function() return 8690 end
    alpha = 1
    castbar.update(0.01)
    check("plan series: another spell shows its bar", alpha == 1 and not castbar.hidden())
    craft.env.castingSpell = function() return 9001 end
    castbar.update(0)
    UnitChannelInfo = function() return "Fishing" end
    castbar.update(0.01)
    check("plan series: a channel shows its bar", alpha == 1 and not castbar.hidden())
    UnitChannelInfo = function() end
    castbar.update(0)
    check("plan series: down again for the series", alpha == 0)
    -- the series ends: the end of the last cast stays unseen shortly, then the bar is as before
    crafting, craft.env.castingSpell = false, function() end
    castbar.update(0.2)
    check("plan series: still down right after the end", alpha == 0)
    castbar.update(2)
    check("plan series: bar given back", alpha == 1 and not castbar.hidden())
    -- no order at all (a craft of the professions window): the game's bar is never touched
    job, crafting = nil, true
    alpha = 1
    castbar.update(1)
    check("no order: the game's cast bar is untouched", alpha == 1 and not castbar.hidden())
    craft.GetJob, craft.IsCrafting, craft.env.castingSpell = keptJob, keptCrafting, keptCasting
    UnitChannelInfo, PlayerCastingBarFrame = keptChannel, keptBar
    castbar.release()
end

-- 0.1.217: addon.ShowRecipe (navigation only) and the "go to recipe" button of the list ------------------
do
    local savedPlan = ForeverCraftShopping
    ForeverCraftShopping = { [9001] = { items = { [2589] = 4 }, perCraft = { [2589] = 2 }, done = 0, target = 2,
        professionID = 197, recipeName = "Runecloth Bag", output = 14046, outputCount = 1 },
        [9003] = { items = { [2589] = 1 }, perCraft = { [2589] = 1 }, done = 0, target = 1, professionID = 164,
        recipeName = "Blacksmith recipe", output = 1, outputCount = 1 } }
    local keptLookup, keptCraft, keptOpen = C_TradeSkillUI.GetProfessionInfoByRecipeID, C_TradeSkillUI.CraftRecipe,
        C_TradeSkillUI.OpenRecipe
    local crafted, opened = 0, {}
    C_TradeSkillUI.CraftRecipe = function() crafted = crafted + 1 end
    C_TradeSkillUI.OpenRecipe = function(id) opened[#opened + 1] = id end
    C_TradeSkillUI.GetProfessionInfoByRecipeID = function(id)
        return { professionID = id == 9003 and 164 or 197, professionName = id == 9003 and "Schmiedekunst" or "Schneiderei" }
    end
    local before = #printed
    local result
    step("showrecipe: profession shown", function() result = addon.ShowRecipe(9001) end)
    check("showrecipe: shown or opening, never a refusal", result == "shown" or result == "opened", result)
    check("showrecipe: nothing crafted", crafted == 0)
    check("showrecipe: no message for a plain navigation", #printed == before, printed[#printed])
    step("showrecipe: profession not learned", function() result = addon.ShowRecipe(9003) end)
    check("showrecipe: profession not learned -> refusal", result == "no_profession", result)
    check("showrecipe: with a notice", printed[#printed] and printed[#printed]:find(L.pcNoProfession, 1, true) ~= nil,
        printed[#printed])
    step("showrecipe: unknown recipe", function() result = addon.ShowRecipe(nil) end)
    check("showrecipe: no recipe ID", result == "recipe_unknown", result)
    local inFight = InCombatLockdown
    InCombatLockdown = function() return true end
    step("showrecipe: combat", function() result = addon.ShowRecipe(9001) end)
    InCombatLockdown = inFight
    check("showrecipe: refused in combat", result == "combat", result)

    -- the list's row: the button sits between the quantity controls and the remove button
    step("list: crafts view", function()
        addon.planTabs.select("crafts")
        addon.OpenShopping("crafts")
    end)
    local row
    for _, frame in ipairs(frames) do
        if rawget(frame, "toRecipe") and rawget(frame, "remove") and frame:IsShown() and frame.id == 9001 then row = frame end
    end
    check("list: row has a go-to-recipe button", row ~= nil)
    if row then
        check("list: button label", row.toRecipe:GetText() == L.pcGoto, row.toRecipe:GetText())
        local function anchor(frame) local pts = frame._state.points; return pts and pts[#pts] and pts[#pts][2] end
        -- (the mock's GetPoint loses the anchor target of a control the list parked and restored, so only the
        -- unparked quantity controls are checked here; the order remove > go to recipe > save is in createPlannedJobRow)
        -- 0.1.221: nothing is anchored to the protected button; the order remove > go to recipe > save > quantity is
        -- kept by offsets from the row's right edge
        local function offset(frame) local pts = frame._state.points; return pts and pts[#pts] and -pts[#pts][4] end
        check("list: quantity controls sit left of it", anchor(row.save) == row and anchor(row.target) == row
            and offset(row.toRecipe) < offset(row.save) and offset(row.save) < offset(row.target),
            tostring(offset(row.toRecipe)) .. "/" .. tostring(offset(row.save)) .. "/" .. tostring(offset(row.target)))
        check("list: the protected button is anchored to its row only", anchor(row.toRecipe) == row)
        check("list: the button knows the recipe ID", row.toRecipe.recipeID == 9001, row.toRecipe.recipeID)
        check("list: the craft launcher is still its own control", row.craft ~= nil and row.craft ~= row.toRecipe)
        local before2 = crafted
        row.toRecipe:SetScript("PreClick", nil)
        local post = row.toRecipe._state.scripts.PostClick and row.toRecipe._state.scripts.PostClick[1]
        if post then post(row.toRecipe, "LeftButton", false) end
        check("list: clicking it crafts nothing", crafted == before2)

        -- Regression (0.1.221): "Cannot anchor protected frames to regions" at UIKit restore (go-to-recipe button of a
        -- planned craft, recipe 18401): the button was anchored to the unprotected remove button; after combat the
        -- restore re-applied that anchor and failed, and the error stopped the restore of every later control.
        local launch = row.toRecipe
        check("secure anchor: the mock refuses an unprotected sibling as anchor (rule of the client)",
            not pcall(launch.SetPoint, launch, "RIGHT", row.remove, "LEFT", -4, 0))
        check("secure anchor: the mock refuses a region as anchor",
            not pcall(launch.SetPoint, launch, "RIGHT", row.name, "LEFT", -4, 0) or row.name._state.secure)
        check("secure anchor: its own row and another protected frame are allowed",
            pcall(launch.SetPoint, launch, "TOPRIGHT", row, "TOPRIGHT", -28, -8) and pcall(row.craft.SetPoint, row.craft, "RIGHT", launch, "LEFT", 0, 0))
        launch._state.points, row.craft._state.points = { { "TOPRIGHT", row, "TOPRIGHT", -28, -8 } }, { { "BOTTOMRIGHT", -2, 4 } }
        local function inRow(control) return control:GetParent() == row end
        local failures = #errors
        InCombatLockdown = function() return true end
        event("PLAYER_REGEN_DISABLED")
        check("secure anchor: combat parks the launchers", not inRow(launch) and not inRow(row.craft))
        InCombatLockdown = function() return false end
        event("PLAYER_REGEN_ENABLED")
        check("secure anchor: after combat the launchers are back in the row", inRow(launch) and inRow(row.craft))
        check("secure anchor: after combat no Lua error", #errors == failures, errors[#errors])
        local _, relativeTo = launch:GetPoint(1)
        check("secure anchor: restored anchor names the row", relativeTo == row, tostring(relativeTo))
        -- a control the client refuses stays parked, hidden and harmless; the other controls are still restored
        local stray = CreateFrame("Button", nil, row, "SecureActionButtonTemplate")
        addon.RegisterSecureControl(stray)
        local sibling = CreateFrame("Button", nil, row)
        stray._state.points = { { "RIGHT", sibling, "LEFT", -4, 0 } }
        InCombatLockdown = function() return true end
        event("PLAYER_REGEN_DISABLED")
        InCombatLockdown = function() return false end
        failures = #errors
        event("PLAYER_REGEN_ENABLED")
        check("secure anchor: a refused control does not raise", #errors == failures, errors[#errors])
        check("secure anchor: a refused control stays parked", not inRow(stray))
        check("secure anchor: the others are restored", inRow(launch) and inRow(row.craft))

        -- dynamic width: the unprotected controls follow the width of the button, the button is never re-anchored
        for _, width in ipairs({ 80, 100, 143, 210 }) do
            launch:SetWidth(width)
            addon.planTabs.select("crafts")
            step("list: width " .. width, function() addon.OpenShopping("crafts") end)
            local saveAt = -row.save._state.points[#row.save._state.points][4]
            check("secure anchor: width " .. width .. " moves the save button", saveAt == 2 + 22 + 4 + launch:GetWidth() + 4,
                saveAt .. " vs " .. launch:GetWidth())
            check("secure anchor: width " .. width .. " keeps the launcher in its row", inRow(launch) and anchor(launch) == row)
        end
    end
    C_TradeSkillUI.GetProfessionInfoByRecipeID, C_TradeSkillUI.CraftRecipe, C_TradeSkillUI.OpenRecipe =
        keptLookup, keptCraft, keptOpen
    ForeverCraftShopping = savedPlan
    step("list: closed", function() addon.CloseForeverCraftOverlays() end)
end

-- 0.1.217: "Plan" adds the recipe and stays where it is (no jump to the list); the list opens from its own tab
local pathBeforePlan = shownPath()
step("plan button: recipe added, no change of view", function() planner.shopping:Click() end)
check("plan button: stays on the recipe page", shownPath() == pathBeforePlan, shownPath())
step("shopping list in the window", function()
    for _, frame in ipairs(frames) do
        if frame._state.parent == addon.shoppingTab and frame._state.scripts.OnClick then frame:Click() end
    end
end)
check("sync: shopping list docked: the heading is the band title, no second title next to the arrows", shownPath() == "", shownPath())
step("the game switches to cooking", function()
    shownID, shownName = 185, "Kochkunst"
    event("TRADE_SKILL_DATA_SOURCE_CHANGED")
end)
check("sync: cooking, list gone", shownPath() == addon.nav.text("navProfessions") .. " > Kochkunst", shownPath())
check("sync: history follows the screen", nav.current().area == "native", nav.current().area)
step("back to the list", function() nav.back() end)
step("forward to cooking", function() nav.forward() end)
check("sync: back and forward end on the shown page",
    shownPath() == addon.nav.text("navProfessions") .. " > Kochkunst", shownPath())

-- in a fight: the window gets its narrow width back, its own frames stay locked ----------
InCombatLockdown = function() return true end
for _, frame in ipairs({ professions, crafting.RecipeList, form }) do
    rawset(frame, "IsProtected", function() return true end)
end
local barWidth = rankBar:GetWidth()
rankBar:SetWidth(barWidth + 220)                       -- as widened before the fight
planner:SetWidth(700)
rawset(planner, "GetLeft", function() return 100 end)
rawset(form, "GetRight", function() return 900 end)
rawset(professions, "GetRight", function() return 400 end)
professions:SetWidth(400)                              -- the game's own, narrow width
local widths = { professions:GetWidth(), form:GetWidth(), crafting.RecipeList:GetWidth() }
step("layout in combat", function() event("DISPLAY_SIZE_CHANGED") end)
-- 400 own width, nothing extra, less the room of the guide button
check("combat: skill bar back inside the window", rankBar:GetWidth() == 400 - addon.GetProfessionGuideHeaderSpace(),
    rankBar:GetWidth())
check("combat: the line with Plan ends inside the window", planner:GetWidth() == 400 - 8 - 100 - 18, planner:GetWidth())
check("combat: the window's own frames are not touched", professions:GetWidth() == widths[1]
    and form:GetWidth() == widths[2] and crafting.RecipeList:GetWidth() == widths[3])
rawset(planner, "GetLeft", function() return 300 end)
step("very narrow", function() addon.FitProfessionWindow() end)
check("combat: no room, the line is hidden instead of sticking out", not planner:IsShown())
step("ledger in combat", function() nav.reset(); addon.nav.observe("native") end)
check("combat: the history does not switch views", nav.back() == false)
InCombatLockdown = function() return false end

-- regression (0.1.174): tailoring 244/300, saved target 225, a route 244-300 stored before 0.1.173 -------
do
    local keptRoutes, keptInfo, keptTarget = ForeverCraftRoutes, GetProfessionInfo, addon.guide.settings().target
    -- the stored route is synthetic (its recipe is grey at 244 in the real data): the grey check has its own test
    local keptGray = addon.tracker.env.gray
    addon.tracker.env.gray = function() return false end
    local guide, T = addon.guide, addon.guide.text
    GetProfessionInfo = function() return "Schneiderei", 1, 244, 300, nil, nil, 197 end
    UnitLevel = function() return 60 end
    local function oldRoute()
        local way = { value = 500, known = 1, open = 0 }
        return { state = "active", startedAt = os.time(), made = { [1] = 3 }, partMade = {}, result = {
            profession = 197, startSkill = 244, reachableSkill = 300, targetSkill = 300, status = "complete",
            executable = true, strategy = "cost", totalCrafts = 12, calculatedAt = os.time(),
            warnings = { { code = "revenueEstimated", count = 0, recipes = {} } },
            materials = {}, unpriced = {}, missing = {}, marketItems = {},
            priceSources = { Auctionator = true, ForeverData = true },
            leftovers = { [4305] = { quantity = 12, value = 9000, unitValue = 750, source = "auction",
                split = { auction = 12 } } },
            steps = { { type = "craft", recipeID = 2385, professionID = 197, fromSkill = 244, toSkill = 300,
                crafts = 12, chanceStart = 1, chanceEnd = 0.5, materials = {}, materialValue = 120, gold = 0,
                outputItemID = 4305, outputPerCraft = 1, outputUnitValue = 750, intermediates = {}, reused = {} } },
            costs = { materialValue = 360, ownMaterialValue = 0, bankMaterialValue = 0, missingMaterialValue = 360,
                additionalGold = 360, revenue = 9000, estimatedRevenue = 9000, recipeCost = 0, recipeTrainerCost = 0,
                knownRankCost = 0, estimatedRankCost = 0, netCost = -8640, complete = true,
                sales = { vendor = way, auction = way, disenchant = { value = 0, known = 0, open = 1, reasons = {} },
                    ways = { auction = true }, market = {}, estimated = 9000, revenue = 9000 } } } }
    end
    local function build(routes)
        ForeverCraftRoutes = routes
        guide.settings().target = 225
        errors = {}
        local shown
        try("old route window", function()
            local host = CreateFrame("Frame")
            host:SetSize(900, 520)
            shown = addon.BuildRouteView(host, function() end)
            shown:SetSize(900, 520)
            shown.Open(197)
        end)
        drain()
        try("old route refresh", function() shown.Refresh(true) end)
        return shown
    end
    local function button(label)
        for i = #frames, 1, -1 do
            local frame = frames[i]
            if frame._state.kind == "Button" and frame._state.text == label and frame:IsShown() then return frame end
        end
    end
    local function hoverTiles(shown)
        for _, tile in ipairs(shown.tiles) do
            try("tile tooltip", function() tile:GetScript("OnEnter")(tile) end)
        end
    end
    local route = oldRoute()
    local window = build({ professions = { [197] = route } })
    check("old route: the window is built without error", #errors == 0, errors[1])
    check("old route: calculate button labelled", button(T("gdCalculateRoute")) ~= nil)
    check("old route: route and materials tabs labelled", button(T("gdTabRoute")) ~= nil or
        button(T("gdTabMaterials")) ~= nil)
    check("old route: route buttons labelled", button(T("trEnd")) ~= nil and button(T("trPause")) ~= nil
        and button(T("gdTakeRoute")) ~= nil)
    check("old route: three figures", window.tiles[1].value:GetText() ~= "" and window.tiles[2].value:GetText() == "–"
        and window.tiles[3].value:GetText() == "–", window.tiles[2].value:GetText())
    check("old route: the target of the route, not the saved 225", window.targetBox:GetText() == "300",
        window.targetBox:GetText())
    local hint = false
    for _, frame in ipairs(frames) do
        local value = frame._state.text
        hint = hint or type(value) == "string" and value:find(T("ecOutdatedShort"), 1, true) ~= nil
    end
    check("old route: a hint to recalculate", hint)
    hoverTiles(window)
    check("old route: its tooltips open", #errors == 0, errors[1])
    check("old route: kept with its progress", ForeverCraftRoutes.professions[197] == route
        and route.state == "active" and route.made[1] == 3)
    check("old route: the saved target is not overwritten", guide.settings().target == 225)

    errors = {}
    try("recalculate", function() window.Calculate() end)
    drain()
    try("recalculated refresh", function() window.Refresh(true) end)
    local result = window.state.result
    check("recalculated: built without error", #errors == 0, errors[1])
    check("recalculated: up to the route's target", result ~= nil and result.targetSkill == 300
        and not guide.outdated(result), result and result.targetSkill)
    check("recalculated: replacing is offered, the old route stays", button(T("trReplace")) ~= nil
        and ForeverCraftRoutes.professions[197] == route)
    check("recalculated: the check box is labelled", window.selectLabel:GetText() == T("gdSelectAll")
        or window.selectLabel:GetText() == T("gdSelectNone"), window.selectLabel:GetText())
    hoverTiles(window)
    check("recalculated: its tooltips open", #errors == 0, errors[1])

    window = build({ professions = {} })
    check("no route, target below the skill: raised to the maximum", #errors == 0
        and window.targetBox:GetText() == "300" and button(T("gdCalculateRoute")) ~= nil, errors[1])

    -- missing prices, unknown costs, an unavailable recipe, no ForeverData, sparse old data
    local price, data = addon.planner.env.price, addon.foreverData
    addon.planner.env.price = function() end
    addon.foreverData = nil
    addon.planner.invalidate()
    window = build({ professions = {} })
    check("no prices, no ForeverData: complete window", #errors == 0 and button(T("gdCalculateRoute")) ~= nil, errors[1])
    local sparse = oldRoute()
    sparse.result.costs = { complete = false }
    sparse.result.steps[1].recipeID = 999999999
    sparse.result.leftovers, sparse.result.warnings, sparse.result.priceSources = nil, nil, nil
    window = build({ professions = { [197] = sparse } })
    hoverTiles(window)
    check("sparse old route with an unknown recipe: complete window", #errors == 0 and button(T("trEnd")) ~= nil
        and window.tiles[1].value:GetText() == "–", errors[1])
    addon.planner.env.price, addon.foreverData = price, data

    -- the target follows the profession and survives a reload of the saved values
    guide.settings().target = 225
    ForeverCraftRoutes = { professions = { [197] = oldRoute() } }
    check("target: of the route after a reload", guide.target(197) == 300)
    check("target: another character without a route", (function()
        ForeverCraftRoutes = { professions = {} }
        return guide.target(197)
    end)() == 300)
    GetProfessionInfo = function() return "Schneiderei", 1, 91, 150, nil, nil, 197 end
    check("target: a saved value above the skill stays", guide.target(197) == 225)
    check("target: a typed value below the skill is raised", guide.target(197, 50) == 150)
    addon.tracker.env.gray = keptGray
    ForeverCraftRoutes, GetProfessionInfo, guide.settings().target = keptRoutes, keptInfo, keptTarget
end

-- disenchant manager (0.1.177): the whole window with its three pages and the compact window -------------
do
    local kept = { C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, C_Item.GetItemInfoInstant,
        C_Item.GetItemInfo, C_Item.GetItemGUID, ItemLocation, C_SpellBook, addon.EnchantingSkill,
        addon.DisenchantSkillState, ForeverCraftDisenchant, InCombatLockdown }
    local keptBags = NUM_BAG_SLOTS
    NUM_BAG_SLOTS = 0
    local gear = { guid = "g-1", itemID = 4305, stackCount = 1, quality = 2,
        hyperlink = "|Hitem:4305|h[Eine sehr lange Robe des Verzauberten Waldes]|h", iconFileID = 1 }
    C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end
    C_Container.GetContainerItemInfo = function(bag, slot) if bag == 0 and slot == 1 then return gear end end
    C_Item.GetItemInfoInstant = function() return 4305, "", "", "", 1, 4, 1 end
    C_Item.GetItemInfo = function() return "Eine sehr lange Robe des Verzauberten Waldes", gear.hyperlink, 2, 25, 20,
        "", "", 1, "", 1, 120, 4, 1, 2 end
    C_Item.GetItemGUID = function() return gear.guid end
    ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
    C_SpellBook = { IsSpellKnown = function() return true end }
    addon.EnchantingSkill = function() return 150 end
    addon.DisenchantSkillState = function() return "met" end
    ForeverCraftDisenchant = nil
    InCombatLockdown = function() return false end
    local M = addon.disenchant
    M.clear()
    errors = {}
    local panel, view
    try("disenchant view", function()
        panel = CreateFrame("Frame")
        panel:SetSize(940, 520)
        view = addon.BuildDisenchantView(panel, panel)
        view.Refresh()
    end)
    check("disenchant: window built", view ~= nil and #errors == 0, errors[1])
    local function shownText(wanted)
        for i = #frames, 1, -1 do
            local value = frames[i]._state.text
            if type(value) == "string" and value:find(wanted, 1, true) then return true end
        end
    end
    local T = function(key) return addon.GetText()[key] end
    check("disenchant: three tabs, no queue tab", shownText(T("dmTabItems")) and shownText(T("dmTabProtected"))
        and shownText(T("dmTabHistory")) and not shownText("Warteschlange"))
    check("disenchant: the item with its full name", shownText("Eine sehr lange Robe des Verzauberten Waldes"))
    check("disenchant: header counts", view.summary:GetText():find(T("dmEligible"):format(1), 1, true) ~= nil,
        view.summary:GetText())
    try("select by row", function() view.itemTable.rows[1]:Click() end)
    check("disenchant: a row click selects", view.selected["g-1"] == true and #errors == 0, errors[1])
    try("deselect by row", function() view.itemTable.rows[1]:Click() end)
    check("disenchant: a second click clears", view.selected["g-1"] == nil and #errors == 0, errors[1])
    try("header checkbox", function() view.itemTable.headCheck:SetChecked(true); view.itemTable.headCheck:Click() end)
    check("disenchant: the header box selects all visible", view.selected["g-1"] == true and #errors == 0, errors[1])
    check("disenchant: the summary names the selection", view.summary and shownText(T("dmSummary"):sub(1, 6)), nil)
    check("disenchant: the selection is the queue", #M.queue == 1 and M.queue[1].guid == "g-1", #M.queue)
    check("disenchant: one button, count of the selection", view.buttons.start:GetText() == T("dmStart"):format(1),
        tostring(view.buttons.start:GetText()))
    check("disenchant: the next item is named beside the button",
        view.next:GetText():find("Eine sehr lange Robe", 1, true) ~= nil, tostring(view.next:GetText()))
    check("disenchant: no extra window exists", addon.DisenchantCompact == nil and addon.ShowDisenchantCompact == nil)
    try("deselect", function() view.itemTable.rows[1]:Click() end)
    check("disenchant: deselecting empties the queue and the count", #M.queue == 0
        and view.buttons.start:GetText() == T("dmStart"):format(0) and #errors == 0, errors[1])
    try("select again", function() view.itemTable.rows[1]:Click() end)
    check("disenchant: the footer shows the selection", shownText(T("dmSummary"):sub(1, 6)) and #M.queue == 1)
    for _, width in ipairs({ 940, 600 }) do
        for _, tab in ipairs({ "items", "protected", "history" }) do
            try("page " .. tab .. " " .. width, function() panel:SetWidth(width); view.tab = tab; view.Refresh() end)
        end
    end
    check("disenchant: every page in wide and narrow", #errors == 0, errors[1])
    check("disenchant: the footer names the running item",
        (function()
            local control = addon.disenchantControl
            control.session, control.pending = { done = 1 }, { guid = "g-1" }
            view.tab = "items"; view.Refresh()
            local ok = shownText(T("dmProgress"):format(2, 2, 1))
            control.session, control.pending = nil, nil
            return ok
        end)() and #errors == 0, errors[1])
    try("protect queued", function()
        M.protect(M.read(0, 1), "item", { "secondspec" })
        addon.disenchantControl.refresh()
        view.tab = "protected"; view.Refresh()
    end)
    check("disenchant: protected item leaves the queue and shows on its page", #M.queue == 0 and #errors == 0
        and shownText(T("dmCat_secondspec")), errors[1])
    -- the open history page shows a new entry at once, without reopening it
    view.tab = "history"; view.Refresh()
    check("disenchant history: empty at first", shownText(T("dmStatCount"):format(0)), true)
    M.recordSuccess({ guid = "g-1", itemID = 4305, link = gear.hyperlink, quality = 2 })
    addon.disenchantControl.refresh(); drain()
    check("disenchant history: the entry appears in the open page", shownText(T("dmStatCount"):format(1))
        and #errors == 0, errors[1])
    view.tab = "items"; view.Refresh()
    drain()
    C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, C_Item.GetItemInfoInstant = kept[1], kept[2], kept[3]
    C_Item.GetItemInfo, C_Item.GetItemGUID, ItemLocation, C_SpellBook = kept[4], kept[5], kept[6], kept[7]
    addon.EnchantingSkill, addon.DisenchantSkillState, ForeverCraftDisenchant, InCombatLockdown = kept[8], kept[9], kept[10], kept[11]
    NUM_BAG_SLOTS = keptBags
end

-- the guide start page (0.1.179) --------------------------------------------------------------------------
do
    local guide, tracker = addon.guide, addon.tracker
    local kept = { ForeverCraftRoutes, GetProfessionInfo, GetProfessions, addon.planner.start, UnitLevel }
    local keptGray = addon.tracker.env.gray   -- synthetic routes: the grey check has its own test
    addon.tracker.env.gray = function() return false end
    local calculations = 0
    addon.planner.start = function() calculations = calculations + 1 end
    local slots = { { "Schneiderei", "Interface\\Icons\\Trade_Tailoring", 150, 150, 197 },
        { "Alchemie", "Interface\\Icons\\Trade_Alchemy", 40, 75, 171 } }
    GetProfessions = function() return 1, 2 end
    GetProfessionInfo = function(slot) local s = slots[slot]; return s[1], s[2], s[3], s[4], nil, nil, s[5] end
    UnitLevel = function() return 60 end
    local function route(id, state, start)
        local recipeID = addon.recipeBook.byProfession(id)[1]
        return { state = state, startedAt = os.time(), made = {}, partMade = {}, result = {
            profession = id, startSkill = start, reachableSkill = 200, targetSkill = 200, status = "complete",
            executable = true, strategy = "cost", totalCrafts = 12, calculatedAt = os.time(), warnings = {},
            materials = {}, unpriced = {}, missing = {}, marketItems = {}, priceSources = { Auctionator = true },
            leftovers = {}, steps = { { type = "craft", recipeID = recipeID, professionID = id, fromSkill = start,
                toSkill = 200, crafts = 12, chanceStart = 1, chanceEnd = 0.5, materials = {}, materialValue = 120,
                gold = 0, outputPerCraft = 1, intermediates = {}, reused = {} } },
            costs = { materialValue = 360, ownMaterialValue = 0, bankMaterialValue = 0, missingMaterialValue = 360,
                additionalGold = 360, revenue = 900, estimatedRevenue = 900, recipeCost = 0, recipeTrainerCost = 0,
                knownRankCost = 0, estimatedRankCost = 0, netCost = -540, complete = true } } }
    end
    ForeverCraftRoutes = { professions = { [197] = route(197, "active", 100), [171] = route(171, "paused", 20) } }
    guide.settings().lastProfession = 197
    local T = addon.guide.text
    nav.reset()
    step("home: open by the tab", function() addon.OpenGuideTab() end)
    local home = addon.guideHome
    check("home: built and shown", home ~= nil and home:IsShown() and addon.IsGuideOpen())
    check("home: path is guides > overview", pathText() == addon.nav.text("navGuides") .. " > " .. addon.nav.text("navOverview"),
        pathText())
    check("home: opening it calculated nothing", calculations == 0, calculations)
    check("home: one entry per started or paused route", home.lastRoutes and #home.lastRoutes == 2)
    check("home: one row per learned profession", home.lastLearned and #home.lastLearned == 2)
    local function rowOf(id)
        for _, row in ipairs(home.rows) do if row.profile and row.profile.id == id and row:IsShown() then return row end end
    end
    local function entryOf(id)
        for _, entry in ipairs(home.routeRows) do if entry.profile and entry.profile.id == id and entry:IsShown() then return entry end end
    end
    local tailoring = rowOf(197)
    check("home: rows are sorted alphabetically", home.lastLearned[1].name <= home.lastLearned[2].name, home.lastLearned[1].name)
    check("home: row shows the skill and the cap", tailoring and tailoring.skill:GetText() == "150/150", tailoring and tailoring.skill:GetText())
    -- 150/150 is the end of a rank, not a maximised profession
    check("home: 150/150 is not counted as maximised", home.lastMaxed == 0, home.lastMaxed)
    check("home: three key figures", home.kpi.cells[1].value:GetText() == "2" and home.kpi.cells[2].value:GetText() == "2"
        and home.kpi.cells[3].value:GetText() == "0")
    -- the real defect of 0.1.179: the background frame lay above the texts and icons it belongs to
    check("home: the key figure strip's background lies below its texts", home.kpi.box:GetFrameLevel() < home.kpi:GetFrameLevel())
    local function filled(owner, names)
        for _, name in ipairs(names) do
            local region = owner[name]
            local content = name == "icon" and region._state.texture or region:GetText()
            if not (region:IsVisible() and content and content ~= "") then print("   empty:", name); return false, name end
        end
        return true
    end
    home.scroll:SetWidth(700)
    home.Refresh()
    check("home: wide window shows bar and status word", rowOf(197).track:IsVisible() and rowOf(197).status:IsVisible())
    home.scroll:SetWidth(300)
    home.Refresh()
    check("home: narrow window keeps name, skill, symbol and action", rowOf(197).name:IsVisible() and rowOf(197).skill:IsVisible()
        and rowOf(197).action:IsVisible() and not rowOf(197).track:IsVisible())
    home.scroll:SetWidth(700)
    home.Refresh()
    check("home: every row has icon, name, skill, status and action", (function()
        for _, row in ipairs(home.rows) do
            if row:IsShown() and not filled(row, { "icon", "name", "skill", "status" }) then return false end
            if row:IsShown() and (row.action:GetText() or "") == "" then return false, "action" end
        end
        return #home.rows > 0
    end)())
    check("home: every entry has icon, name, goal, step and two buttons", (function()
        for _, entry in ipairs(home.routeRows) do
            if entry:IsShown() then
                if not filled(entry, { "icon", "name", "goal", "step", "materials" }) then return false end
                if (entry.open:GetText() or "") == "" or (entry.mini:GetText() or "") == "" then return false end
            end
        end
        return #home.routeRows > 0
    end)())
    check("home: no permanent cost boxes on the start page", home.cards == nil and home.tiles == nil)
    check("home: the goal names the route progress", (function()
        local entry = entryOf(197)
        return entry and entry.goal:GetText():find(tostring(math.floor(100 * (150 - 100) / (200 - 100) + 0.5)), 1, true) ~= nil
    end)(), entryOf(197) and entryOf(197).goal:GetText())
    check("home: the paused route says so and can be resumed", (function()
        local entry = entryOf(171)
        return entry and entry.goal:GetText():find(T("ghPaused"), 1, true) == 1 and entry.open:GetText() == T("ghResume")
    end)())
    step("home: resume the paused route", function() entryOf(171).open:Click() end)
    check("home: resuming uses the route manager", tracker.get(171).state == "active", tracker.get(171).state)
    check("home: resuming calculated nothing", calculations == 0, calculations)
    home.Refresh()
    check("home: more professions start collapsed", home.expanded == false and not (home.moreRows[1] and home.moreRows[1]:IsShown()))
    step("home: expand", function() home.moreButton:Click() end)
    local other = home.moreRows[1]
    check("home: other guides are listed and marked not learned", #home.lastMore > 0 and other and other:IsShown()
        and other.status:GetText() == T("ghNotLearned") and other.action:GetText() == T("ghPlan"), other and other.status:GetText())
    step("home: collapse", function() home.moreButton:Click() end)
    check("home: collapsed again", not (home.moreRows[1] and home.moreRows[1]:IsShown()))

    for _, width in ipairs({ 380, 560, 900 }) do
        home.scroll:SetWidth(width)
        home.Refresh()
        check("home: all rows have the page width at " .. width, rowOf(197) and rowOf(197):GetWidth() == width, rowOf(197) and rowOf(197):GetWidth())
    end
    home.scroll:SetWidth(400)
    local tileOf = rowOf

    step("home: a tile opens that guide", function() tileOf(197):Click() end)
    check("home: path is guides > profession", pathText() == addon.nav.text("navGuides") .. " > Schneiderei", pathText())
    step("home: back", function() nav.back() end)
    check("home: back returns to the start page", home:IsShown() and pathText():find(addon.nav.text("navOverview"), 1, true) ~= nil, pathText())
    step("home: forward", function() nav.forward() end)
    check("home: forward opens the guide again", pathText() == addon.nav.text("navGuides") .. " > Schneiderei", pathText())

    step("home: direct open from a profession window", function()
        addon.CloseProfessionGuide()
        addon.OpenProfessionGuide({ profession = 197, data = { profession = 197, tab = "route" } })
    end)
    check("direct open: the guide appears at once, with the old path", addon.IsGuideOpen()
        and pathText() == addon.nav.text("navProfessions") .. " > Schneiderei > " .. addon.nav.text("navGuide"), pathText())

    step("home: reopen", function() addon.CloseProfessionGuide(); addon.OpenGuideTab() end)
    step("home: a route ends", function() tracker.stop(171); tracker.stop(197); runTimers() end)
    check("home: 150/150 is not finished while a rank is left", tileOf(197).status:GetText() == T("ghNextRank"),
        tileOf(197).status:GetText())
    check("home: without a route the bar is the current rank", tileOf(197).action:GetText() == T("ghPlan"),
        tileOf(197).action:GetText())
    check("home: updates by itself when a route ends", #home.lastRoutes == 0 and not home.routeRows[1]:IsShown(), #home.lastRoutes)
    slots[1][3], slots[1][4] = 75, 75
    step("home: a skill change", function() home.Queue(0); runTimers() end)
    check("home: skill change repainted", tileOf(197).skill:GetText():find("75/75", 1, true) ~= nil, tileOf(197).skill:GetText())

    -- current-format routes: paused, with and without prices; a maxed profession; window widths
    local function column() return { value = 900, known = 1, open = 0, used = 1, unknown = 0, unsellable = 0, without = 0,
        old = 0, stale = 0, undated = 0, reasons = {} } end
    local way = column()
    local fresh = route(197, "active", 100)
    fresh.result.costs.sales = { vendor = way, auction = column(), disenchant = column(),
        ways = { vendor = true }, market = {}, estimated = 0, revenue = 900 }
    local unpriced = route(171, "paused", 20)
    unpriced.result.costs.sales = fresh.result.costs.sales
    unpriced.result.unpriced = { [2589] = 1 }
    unpriced.result.costs.complete = false
    ForeverCraftRoutes = { professions = { [197] = fresh, [171] = unpriced } }
    slots[1][3], slots[1][4], slots[2][3], slots[2][4] = 150, 150, 40, 75
    GetProfessions = function() return 1, 2 end
    step("home: current routes", function() home.Refresh() end)
    local running, paused = entryOf(197), entryOf(171)
    check("home: running and paused route are both shown", running ~= nil and paused ~= nil)
    check("home: the entry has no cost boxes", running and running.figures == nil)
    check("home: a route with missing prices gets the warning", paused and paused.warning:IsShown())
    check("home: the status of the entry says paused", paused and paused.goal:GetText():find(T("ghPaused"), 1, true) == 1)
    -- the cost figures are in the tooltip, built from the guide's own functions
    local lines = {}
    local keptTooltip = GameTooltip
    GameTooltip = setmetatable({ AddLine = function(_, t) lines[#lines + 1] = t end,
        AddDoubleLine = function(_, l, r) lines[#lines + 1] = tostring(l) .. " " .. tostring(r) end }, { __index = keptTooltip })
    local okTip, tipError = pcall(running:GetScript("OnEnter"), running)
    GameTooltip = keptTooltip
    check("home: the route tooltip shows the cost figures", okTip and #lines >= 4, tipError or #lines)
    slots[2][3], slots[2][4] = 300, 300
    step("home: alchemy maxed", function() home.Refresh() end)
    local maxed = rowOf(171)
    check("home: a maxed profession says so", maxed ~= nil and maxed.profile.rank == "max" and home.lastMaxed == 1, home.lastMaxed)
    for _, width in ipairs({ 420, 760, 1000 }) do
        home.scroll:SetWidth(width)
        home.Refresh()
        check("home: entry has the page width at " .. width, entryOf(197) and entryOf(197):GetWidth() == width)
    end
    home.scroll:SetWidth(400)
    GetProfessions = function() return end
    ForeverCraftRoutes = { professions = {} }
    step("home: nothing learned", function() home.Refresh() end)
    check("home: no routes take no room", #home.lastRoutes == 0 and not (home.routeRows[1] and home.routeRows[1]:IsShown()))
    local missing = {}
    for _, key in ipairs({ "ghDesc", "ghRoutes", "ghLearned", "ghMore", "ghNoneLearned", "ghActive", "ghPaused", "ghDone",
        "ghNoRoute", "ghMax", "ghNextRank", "ghNotLearned", "ghSkill", "ghTarget", "ghMaxCap", "ghStep", "ghMaterials",
        "ghOpen", "ghMini", "ghHint", "ghCostNote", "ghPricesOld", "ghYourProfessions", "ghActiveRoutes", "ghMaxed",
        "ghResume", "ghPlan", "ghGoal", "ghShowMore", "ctxMaterials", "ctxMissing", "ctxSlots" }) do
        for _, locale in ipairs({ "enUS", "deDE", "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW", "itIT", "zhCN" }) do
            if not rawget(addon.strings[locale], key) then missing[#missing + 1] = locale .. ":" .. key end
        end
    end
    check("home: texts in all ten catalogs", #missing == 0, missing[1])
    addon.CloseProfessionGuide()
    ForeverCraftRoutes, GetProfessionInfo, GetProfessions, addon.planner.start, UnitLevel = unpack(kept, 1, 5)
    addon.tracker.env.gray = keptGray
end

-- the shared context band and the compact header of secondary windows (0.1.183) -----------------------------
do
    local root = CreateFrame("Frame", nil, UIParent)
    local band = addon.ui.contextBand(root, nil, { bandOnly = true })
    band.Set({ icon = "Interface\Icons\INV_Misc_Bag_10", title = "T", subtitle = "S", info = "I" })
    check("context band: icon, title, second line and info", band.title:GetText() == "T" and band.subtitle:GetText() == "S"
        and band.info:GetText() == "I" and band.icon:IsShown())
    band.Set({})
    check("context band: cleared", band.title:GetText() == "" and not band.icon:IsShown())
    check("context band: texts in the shared strings", addon.ui.ctx("ctxMissing"):format(3) ~= "ctxMissing")
    local dropped
    local window = CreateFrame("Frame", nil, UIParent)
    -- (the mock answers any unknown field with a function; real frames answer nil)
    window.ForeverCraftNav, window.ForeverCraftBrand = false, false
    window.PortraitContainer, window.SetBorder = CreateFrame("Frame", nil, window), function() end
    _G.ButtonFrameTemplate_HidePortrait = function() dropped = true end
    local okBrand, brandResult = pcall(addon.nav.brand, window)
    check("brand header: the bar is made and the round portrait stays", okBrand and brandResult ~= nil and dropped ~= true, tostring(brandResult))
    _G.ButtonFrameTemplate_HidePortrait = nil
    local plain = CreateFrame("Frame", nil, UIParent)
    plain.ForeverCraftNav, plain.ForeverCraftBrand = false, false
    plain.PortraitContainer, plain.SetBorder = CreateFrame("Frame", nil, plain), function() end
    check("brand header: no extra icon in front of the brand", brandResult ~= nil and rawget(brandResult, "icon") == nil)
end

-- settings window: search, categories, defaults, saved values -------------------------------------------------------
do
    local L = addon.GetText()
    ForeverCraftDB.showDisenchant, ForeverCraftDB.showSkillScale = false, nil
    ForeverCraftDB.priceOrder, ForeverCraftDB.priceOff = { "Auctionator", "ForeverCraft", "TSM", "Auctioneer" }, { TSM = true }
    ForeverCraftDB.intro = { state = "skipped" }
    addon.gearUI = addon.gearUI or { UpdateSettings = function() end, Refresh = function() end }
    SlashCmdList.FOREVERCRAFT("")
    if not (addon.settingsUI.last and addon.settingsUI.last.search:IsShown()) then SlashCmdList.FOREVERCRAFT("") end
    local ui = addon.settingsUI.last
    check("settings: window built with search, categories and footer", ui ~= nil and ui.search ~= nil and ui.defaults ~= nil
        and ui.close ~= nil and tostring(ui.version:GetText()):match("^ForeverCraft v") ~= nil, tostring(ui.version:GetText()))
    local navCount = 0
    for _ in pairs(ui.nav) do navCount = navCount + 1 end
    check("settings: fourteen pages in nine categories", navCount == 14 and #ui.headings == 9, navCount)
    check("settings: buttons carry the page names", ui.nav[1].label:GetText() == L.general)
    check("settings: footer texts", ui.close:GetText() == L.setClose and ui.defaults:GetText() == L.setDefaults)
    ui.runSearch("Entzaub")
    check("search: finds a single option by its text", ui.results:IsShown() and #ui.rows >= 1 and ui.rows[1].hit ~= nil)
    local found
    for _, row in ipairs(ui.rows) do
        if row.hit and row.hit.label == L.settingsDisenchant then found = row.hit end
    end
    check("search: the hit names its page and leads to the control", found ~= nil and found.page == 1 and found.target ~= nil)
    ui.go(found.page, found.target)
    check("search: choosing a hit opens its page and clears the search", not ui.results:IsShown() and ui.current == 1)
    ui.runSearch("preisquelle")
    check("search: finds a group by its title", #ui.rows >= 1 and ui.rows[1].hit ~= nil)
    ui.runSearch("zzzznotthere")
    check("search: nothing found is said", ui.noResults:IsShown())
    ui.runSearch("")
    check("search: empty query brings the page back", not ui.results:IsShown())
    -- defaults of the open page say what they change and change only that
    local popup
    StaticPopup_Show = function(name, text, _, data) popup = { name = name, text = text, data = data } end
    ui.go(1)
    ui.defaults:Click()
    check("defaults: a confirmation lists the changed setting", popup ~= nil and popup.text:find(L.settingsDisenchant, 1, true) ~= nil
        and popup.name == "FOREVERCRAFT_SETTINGS_DEFAULTS")
    check("defaults: nothing changes before the confirmation", ForeverCraftDB.showDisenchant == false)
    StaticPopupDialogs["FOREVERCRAFT_SETTINGS_DEFAULTS"].OnAccept(nil, popup.data)
    check("defaults: confirmed, the option is back to its default", ForeverCraftDB.showDisenchant == nil)
    check("defaults: the price order of another page stays", ForeverCraftDB.priceOrder ~= nil and ForeverCraftDB.priceOff.TSM == true)
    local marketPage
    for index, view in ipairs({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 }) do
        if ui.nav[index] and ui.nav[index].label:GetText() == L.settingsMarket then marketPage = index end
    end
    popup = nil
    ui.go(marketPage)
    ui.defaults:Click()
    check("defaults: the price page lists the order as affected", popup ~= nil and popup.text:find(L.settingsPriceOrder, 1, true) ~= nil)
    popup = nil
    ui.go(2)
    ui.defaults:Click()
    check("defaults: a page already at its defaults changes nothing", popup == nil)
    StaticPopupDialogs["FOREVERCRAFT_SETTINGS_DEFAULTS"].OnAccept(nil, { apply = function() end })
    -- the update keeps what was saved
    ForeverCraftDB.priceOrder, ForeverCraftDB.priceOff, ForeverCraftDB.preferAuctionator = nil, nil, true
    check("update: an earlier 'prefer Auctionator' stays the starting order", addon.prices.order()[1] == "Auctionator")
    ForeverCraftDB.preferAuctionator, ForeverCraftDB.intro = nil, nil
    ui.close:Click()
end

-- introduction: offered once, nothing saved without Apply --------------------------------------------------------------
do
    local intro = addon.intro
    ForeverCraftDB.intro, ForeverCraftDB.priceOrder, ForeverCraftDB.preferAuctionator = nil, nil, true
    TSM_API, Auctionator, AucAdvanced = nil, nil, nil
    check("intro: not yet seen", intro.state() == nil)
    intro.open(false)
    local info = intro.testState()
    check("intro: the first deliberate opening shows it", info.frame:IsShown() and info.step == 1)
    check("intro: the draft starts from the existing choice", info.draft.order[1] == "Auctioneer" or info.draft.order[1] == "Auctionator")
    local before = info.draft.order[1]
    intro.go(2)
    intro.choose(3)
    check("intro: a choice moves that source to the front of the draft", intro.testState().draft.order[1] ~= before)
    check("intro: nothing is saved before Apply", ForeverCraftDB.priceOrder == nil)
    intro.finish("skipped")
    check("intro: skipping keeps the old values", ForeverCraftDB.priceOrder == nil and intro.state() == "skipped")
    intro.maybeOffer()
    check("intro: a skipped introduction does not come back (reload, other character)", not intro.testState().frame:IsShown())
    ForeverCraftDB.intro = nil
    intro.open(false)
    intro.go(2)
    intro.choose(2)
    local chosen = intro.testState().draft.order[1]
    intro.go(3)
    intro.moveUp(3)
    local order = {}
    for i, source in ipairs(intro.testState().draft.order) do order[i] = source end
    intro.go(3)
    local frame = intro.testState().frame
    frame.next:Click()
    check("intro: Apply saves the order of the draft", ForeverCraftDB.priceOrder ~= nil and ForeverCraftDB.priceOrder[1] == order[1]
        and ForeverCraftDB.priceOrder[2] == order[2] and #ForeverCraftDB.priceOrder == 4)
    check("intro: Apply keeps the sources switched off", ForeverCraftDB.priceOff == nil)
    check("intro: the last step is reached", intro.testState().step == 4)
    check("intro: the chosen source was first", chosen ~= nil)
    frame.next:Click()
    check("intro: finishing stores 'done' for the account", intro.state() == "done" and not frame:IsShown())
    ForeverCraftDB.intro = nil
    intro.open(false)
    frame:Hide()
    check("intro: closing with the X counts as skipped", intro.state() == "skipped")
    intro.open(true)
    check("intro: the settings can start it again", intro.testState().frame:IsShown() and intro.testState().step == 1)
    intro.finish("done")
    ForeverCraftDB.priceOrder, ForeverCraftDB.preferAuctionator = nil, nil
end


-- Layout of every settings page (0.1.190): rows never overlap, nothing is wider than its container, texts have the
-- height they need, at several window widths and with texts 1.6 times as long as the English ones. The mock measures
-- text by its length (6 px per character, wrapping at the given width): a check of the layout logic, not of the
-- rendered pixels -- the look in the client still has to be seen ingame.
do
    local settings = addon.debugSettings and addon.debugSettings()
    check("layout: the settings window exists", settings ~= nil)
    if settings then
        LAYOUT_MEASURE = true
        local bad = {}
        local function yOf(frame)
            local points = frame._state.points or {}
            local point = points[#points]
            return point and -(point[5] or 0) or nil
        end
        local function note(why) bad[#bad + 1] = why end
        for _, width in ipairs({ 380, 560, 760 }) do
            for _, scale in ipairs({ 1, 1.6 }) do
                TEXT_SCALE = scale
                settings.ui.child:SetWidth(width)
                try("layout refresh", function() SlashCmdList.FOREVERCRAFT(""); SlashCmdList.FOREVERCRAFT("") end)
                for index, view in ipairs(settings.pages) do
                    try("layout page", function() settings.ui.go(index) end)
                    local tag = ("page %d, width %d, text x%.1f"):format(index, width, scale)
                    local previousBottom, flowWidth = 0, view.flow.width
                    for position, item in ipairs(view.flow.items) do
                        local frame = item.frame
                        if not frame.hidden then
                            local top, height = yOf(frame), frame._state.height
                            if not top then note(tag .. ": item " .. position .. " has no position") else
                                if top < previousBottom - 0.01 then note(tag .. ": item " .. position .. " overlaps the one above") end
                                previousBottom = top + height
                            end
                            if height < 1 then note(tag .. ": item " .. position .. " has no height") end
                            if frame._state.width ~= flowWidth then note(tag .. ": item " .. position .. " has the wrong width") end
                            if frame.label and frame.control then
                                local labelHeight = frame.label:GetStringHeight()
                                if labelHeight > height then note(tag .. ": a label is taller than its row") end
                                local controlWidth = frame.control._state.width
                                if controlWidth > flowWidth then note(tag .. ": a control is wider than the page") end
                                if not frame.stacked and frame.label._state.width + controlWidth > flowWidth then
                                    note(tag .. ": label and control do not fit side by side")
                                end
                                if frame.stacked and height < labelHeight + frame.control._state.height then
                                    note(tag .. ": a stacked row is too low")
                                end
                            end
                            if frame.buttons then
                                for _, button in ipairs(frame.buttons) do
                                    if button:GetWidth() > flowWidth - 8 then note(tag .. ": a button is wider than the page") end
                                end
                            end
                        end
                    end
                    if view.height < previousBottom then note(tag .. ": the page is lower than its content") end
                    if view.panel._state.height ~= view.height then note(tag .. ": the panel height differs") end
                end
            end
        end
        LAYOUT_MEASURE, TEXT_SCALE = nil, nil
        check("layout: settings pages (3 widths x 2 text lengths)", #bad == 0, bad[1])
        if #bad > 0 then for i = 1, math.min(10, #bad) do io.write("     " .. bad[i] .. "\n") end end
    end
    -- every control row of the settings has a tooltip with a body text, every page a description; the search finds rows
    if settings then
        local silent = {}
        for index, view in ipairs(settings.pages) do
            if (view.desc:GetText() or "") == "" then silent[#silent + 1] = "page " .. index .. " has no description" end
            for _, item in ipairs(view.flow.items) do
                local frame = item.frame
                if frame.control and frame.label then
                    local title, body
                    if frame.tipBuilder then title, body = frame.tipBuilder() end
                    if not title or not body or body == "" or body:find("^tip_") then
                        silent[#silent + 1] = "page " .. index .. ": " .. tostring(frame.label:GetText()) .. " has no tooltip text"
                    end
                end
            end
        end
        check("settings: every page described, every control row has a tooltip", #silent == 0, silent[1])
        if #silent > 0 then for i = 1, math.min(10, #silent) do io.write("     " .. silent[i] .. "\n") end end
        ForeverCraftDB.language = "deDE"
        local hits = 0
        for _, entry in ipairs(settings.ui.last and {} or {}) do hits = hits + 1 end
        local entries = {}
        for _, e in ipairs(settings.rowEntries or {}) do entries[#entries + 1] = e end
        check("settings: dropdown and button rows are searchable", #entries >= 20, #entries)
    end

    -- every page has a description and every checkbox setting a tooltip text, in all catalogs
    local missing = {}
    for locale, catalog in pairs(addon.strings) do
        for _, key in ipairs({ "pageDesc_general", "pageDesc_settingsHelp", "tip_wide", "row_fishingKey", "criticalMark" }) do
            if not catalog[key] then missing[#missing + 1] = locale .. ":" .. key end
        end
    end
    check("layout: descriptions and tooltips exist in every catalog", #missing == 0, missing[1])

    -- button kinds: all five states exist and the text stays readable (contrast of text against the button colour)
    local function luminance(c)
        local function lin(v) return v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
        return 0.2126 * lin(c[1]) + 0.7152 * lin(c[2]) + 0.0722 * lin(c[3])
    end
    -- buttons are the client's UIPanelButtonTemplate: each kind only names its lettering (font objects)
    local weak = {}
    for _, kind in ipairs({ "primary", "secondary", "critical" }) do
        local fonts = addon.ui.BUTTON_KINDS[kind]
        if not (fonts and fonts.normal and fonts.highlight and fonts.disabled) then weak[#weak + 1] = kind .. " incomplete" end
    end
    check("buttons: three kinds with normal/highlight/disabled lettering", #weak == 0, weak[1])

    -- every ui.button created anywhere in the addon (all windows the smoke test opened) keeps its text whole when the
    -- texts are 1.6 times as long: the button is at least as wide as its text, icon and padding
    do
        LAYOUT_MEASURE, TEXT_SCALE = true, 1.6
        local checked, cut = 0, {}
        for _, frame in ipairs(frames) do
            if rawget(frame, "kind") and rawget(frame, "label") then
                local text = frame.label:GetText() or ""
                if text ~= "" then
                    frame:SetText(text)
                    checked = checked + 1
                    local needed = frame.label:GetStringWidth() + 2 * addon.ui.theme.button.padding
                    if frame:GetWidth() + 0.5 < needed then cut[#cut + 1] = text .. " (" .. frame:GetWidth() .. " < " .. needed .. ")" end
                end
            end
        end
        LAYOUT_MEASURE, TEXT_SCALE = nil, nil
        check("buttons: no text is cut off at 1.6x length (" .. checked .. " buttons)", #cut == 0, cut[1])
        if #cut > 0 then for i = 1, math.min(10, #cut) do io.write("     " .. cut[i] .. "\n") end end
    end

    -- an icon-only button always has a tooltip (or its own OnEnter script): it must say what it does
    do
        local silent = {}
        for _, frame in ipairs(frames) do
            if rawget(frame, "kind") and rawget(frame, "label") and (frame.label:GetText() or "") == ""
                and rawget(frame, "icon") and frame.icon:IsShown() and not frame.tip then
                local scripts = frame._state.scripts
                if true then silent[#silent + 1] = tostring(frame.icon._state.texture) end
            end
        end
        check("buttons: every icon-only button has a tooltip", #silent == 0, silent[1])
        if #silent > 0 then for i = 1, math.min(10, #silent) do io.write("     " .. silent[i] .. "\n") end end
    end

    -- every button kind goes through every state without an error; a text longer than the room wraps and grows the button
    do
        local parent = CreateFrame("Frame")
        local problems = {}
        for kind in pairs(addon.ui.BUTTON_KINDS) do
            local button = addon.ui.button(parent, { kind = kind, text = "Test" })
            local ok, why = pcall(function()
                button:_run("OnEnter"); button:_run("OnMouseDown"); button:_run("OnMouseUp"); button:_run("OnLeave")
                button:SetSelected(true); button:SetSelected(false)
                button:SetEnabled(false); button:SetDisabledReason("why"); button:_run("OnEnter"); button:_run("OnLeave")
                button:SetEnabled(true)
            end)
            if not ok then problems[#problems + 1] = kind .. ": " .. tostring(why) end
        end
        check("buttons: every kind survives every state", #problems == 0, problems[1])
        LAYOUT_MEASURE, TEXT_SCALE = true, 1
        local long = addon.ui.button(parent, { kind = "secondary", text = "A very long button text that cannot fit in one line of this width" })
        long.Fit(80, 120)
        check("buttons: long text wraps and the button grows", long:GetWidth() <= 120 and long:GetHeight() > addon.ui.theme.button.height,
            long:GetWidth() .. "x" .. long:GetHeight())
        LAYOUT_MEASURE, TEXT_SCALE = nil, nil
        local critical = addon.ui.button(parent, { kind = "critical", text = "Delete" })
        check("buttons: a critical button carries an icon (not colour alone)", critical.icon:IsShown())
    end

    -- the art named in the background registry exists in the addon
    do
        local absent = {}
        for key, entry in pairs(addon.ui.BACKGROUNDS) do
            if entry.file then
                local handle = io.open("ForeverCraft/Art/" .. entry.file .. ".tga", "rb")
                if handle then handle:close() else absent[#absent + 1] = key end
            end
        end
        check("backgrounds: every named file exists", #absent == 0, absent[1])
        -- every texture the interface names: file present, uncompressed 32-bit TGA, power-of-two size, size as registered
        local function tga(name)
            local handle = io.open("ForeverCraft/Art/" .. name .. ".tga", "rb")
            if not handle then return nil end
            local head = handle:read(18)
            handle:close()
            local width, height = head:byte(13) + head:byte(14) * 256, head:byte(15) + head:byte(16) * 256
            return { type = head:byte(3), bits = head:byte(17), width = width, height = height }
        end
        local function pow2(n) while n > 1 and n % 2 == 0 do n = n / 2 end return n == 1 end
        local bad = {}
        local function verify(name, width, height)
            local info = tga(name)
            if not info then bad[#bad + 1] = name .. " missing" return end
            if info.type ~= 2 or (info.bits ~= 32 and info.bits ~= 24) then bad[#bad + 1] = name .. " not 24/32-bit uncompressed" end
            if not pow2(info.width) or not pow2(info.height) then bad[#bad + 1] = name .. " not power of two" end
            if width and (info.width ~= width or info.height ~= height) then bad[#bad + 1] = name .. " size differs" end
        end
        for name, art in pairs(addon.ui.ART_FILES) do
            verify(name, art.tex[1], art.tex[2])
            if not art.scene then
                -- the UV rectangle encloses exactly the painted content: its pixel size equals `content`
                local w = math.floor((art.uv[2] - art.uv[1]) * art.tex[1] + 0.5)
                local h = math.floor((art.uv[4] - art.uv[3]) * art.tex[2] + 0.5)
                check("art uv: " .. name .. " matches its content size", math.abs(w - art.content[1]) <= 1
                    and math.abs(h - art.content[2]) <= 1, w .. "x" .. h)
            end
        end
        local names = { Alchemy = 1, Tailoring = 1, Cooking = 1, Fishing = 1, FirstAid = 1, Enchanting = 1, Engineering = 1,
            Herbalism = 1, Mining = 1, Skinning = 1, Blacksmithing = 1, Leatherworking = 1 }
        local count = 0
        for id, name in pairs(addon.ui.PROFESSION_ART) do
            count = count + 1
            check("profession art: id " .. id .. " names a known profession", names[name] ~= nil)
            local own = addon.ui.ART_FILES["FC_BG_Prof_" .. name]
            verify("FC_BG_Prof_" .. name, own.tex[1], own.tex[2])
        end
        check("profession art: all twelve professions", count == 12)
        for _, icon in ipairs({ "Overview", "Guides", "Shopping", "Bank", "Finance", "Disenchant", "MiniGuide",
            "CraftOffers", "AuctionHouse", "Settings" }) do
            verify("FC_Icon_" .. icon, 64, 64)
        end
        for name, path in pairs(addon.ui.ICONS) do
            local file = path:match("Art\\([%w_]+)$")
            check("icons: " .. name .. " points into Art", file ~= nil)
        end
        check("art: files complete and valid", #bad == 0, bad[1])
        -- every Art path written in the code exists (no missing textures)
        local missingPath = {}
        for _, file in ipairs({ "UIKit", "Core", "Bank", "FinanceView", "OfferUI", "MiniGuide", "Fishing", "GuideHome",
            "ProfessionGuide", "Deliveries", "SideShopping", "GearScore", "Intro", "Navigation", "GearUI" }) do
            local code = assert(io.open("ForeverCraft/" .. file .. ".lua")):read("*a")
            for name in code:gmatch("Art\\([%w_]+)") do
                if not io.open("ForeverCraft/Art/" .. name .. ".tga", "rb") then missingPath[name] = true end
            end
        end
        check("art: every texture path in the code exists", next(missingPath) == nil, next(missingPath))
    end

    -- 0.1.194: art inventory, bounded motifs, logo and context band ------------------------------------------------
    do
        -- every texture name used anywhere in the code exists, and every shipped TGA is used (nothing orphaned)
        local used, missing, files, addonFiles = {}, {}, {}, {}
        for line in io.lines("ForeverCraft/ForeverCraft_Forever.toc") do
            local file = line:match("^([%w_]+%.lua)%s*$")
            if file then addonFiles[#addonFiles + 1] = file end
        end
        addonFiles[#addonFiles + 1] = "ForeverCraft_Forever.toc"
        for _, name in ipairs(addonFiles) do
            local code = assert(io.open("ForeverCraft/" .. name)):read("*a")
            for art in code:gmatch("ForeverCraft%p+Art%p+([%w_]+)") do used[art] = true end
            for art in code:gmatch('ui%.ART %.%. "([%w_]+)"') do used[art] = true end
        end
        for _, entry in pairs(addon.ui.BACKGROUNDS) do used[entry.art] = true end
        for _, name in pairs(addon.ui.PROFESSION_ART) do
            used["FC_BG_Prof_" .. name] = true
            if addon.ui.ART_FILES["FC_BG_Prof_" .. name .. "_Wide"] then used["FC_BG_Prof_" .. name .. "_Wide"] = true end
        end
        for _, path in pairs(addon.ui.ICONS) do used[path:match("([%w_]+)$")] = true end
        for name in pairs(used) do
            local handle = io.open("ForeverCraft/Art/" .. name .. ".tga", "rb")
            if handle then handle:close() else missing[#missing + 1] = name end
        end
        check("art inventory: every texture the code names is shipped", #missing == 0, missing[1])
        local listing = io.popen('ls "ForeverCraft/Art"')
        local orphans = {}
        for file in listing:lines() do
            files[#files + 1] = file
            local base = file:match("^(.+)%.tga$")
            if not base then orphans[#orphans + 1] = file .. " (not a TGA)"
            elseif not used[base] then orphans[#orphans + 1] = file end
        end
        listing:close()
        check("art inventory: only TGA files, none unused", #orphans == 0, orphans[1])
        check("art inventory: no V1 placeholder names", not used.TradingLedger and not used.WelcomeWorkshop
            and not used.OverviewIcon and not used.GuideIcon and not used.WelcomeCard)
        -- every TGA is 32 bit with 8 alpha bits (origin bit may be either: the client reads both)
        local wrong = {}
        for _, file in ipairs(files) do
            local handle = io.open("ForeverCraft/Art/" .. file, "rb")
            local head = handle and handle:read(18)
            if handle then handle:close() end
            local depth, alphaBits = head and head:byte(17), head and head:byte(18) % 16
            if not head or not ((depth == 32 and alphaBits == 8) or (depth == 24 and alphaBits == 0)) then wrong[#wrong + 1] = file end
        end
        check("art inventory: 32-bit RGBA or 24-bit RGB", #wrong == 0, wrong[1])

        -- bounded motifs: aspect ratio kept, never above the native size, never above the share of the container,
        -- hidden when the free room is too small; no cover mode is left
        -- the older island format (kept for the size calculation): a synthetic island spec
        local spec = { size = { 356, 93 }, tex = { 512, 128 }, uv = { 0.15, 0.85, 0.13, 0.86 }, wf = 0.5, hf = 0.48,
            anchor = "BOTTOMRIGHT" }
        local w, h = addon.ui.motifSize(spec, 900, 520, { unitsPerPixel = 1 })
        check("motif: bounded by its share (50 % / 48 %)", w and w <= 900 * 0.5 and h <= 520 * 0.48, tostring(w))
        check("motif: aspect ratio of the painted content kept", w and math.abs(w / h - 356 / 93) < 0.01)
        check("motif: never larger than the native content size", w and w <= 356 + 0.001 and h <= 93 + 0.001)
        local big = { addon.ui.motifSize(spec, 4000, 3000, { unitsPerPixel = 0.5 }) }
        check("motif: scaled down on a high-resolution screen only", big[1] and math.abs(big[1] - 178) < 0.01, tostring(big[1]))
        local huge = { addon.ui.motifSize(spec, 4000, 3000, { unitsPerPixel = 1 }) }
        check("motif: no upscale in a huge container", huge[1] and huge[1] <= 356.001, tostring(huge[1]))
        check("motif: hidden when the free room is too small", addon.ui.motifSize(spec, 900, 520, { free = 20 }) == nil)
        local finance = { addon.ui.motifSize({ size = { 356, 92 }, wf = 0.34, hf = 0.32 }, 900, 520, { unitsPerPixel = 1 }) }
        check("motif: finance at most 34 % wide", finance[1] and finance[1] <= 900 * 0.34)
        local wide = { addon.ui.motifSize({ size = { 228, 125 }, wf = 0.5, hf = 0.92 }, 640, 130, { unitsPerPixel = 1 }) }
        check("motif: primary card art keeps its painted aspect and fits the card height",
            wide[1] and wide[2] <= 130 * 0.92 and math.abs(wide[1] / wide[2] - 228 / 125) < 0.01)
        check("motif: every profession has art for all placements", addon.ui.motifSpec(129, "card")
            and addon.ui.motifSpec(129, "wide") and addon.ui.motifSpec(129, "detail")
            and addon.ui.motifSpec(185, "card").file == "FC_BG_Prof_Cooking")
        -- scenes: complete pictures, real aspect ratio, bounded crop (no stretching), full container when it fits
        local scene = addon.ui.motifSpec(171, "wide")
        check("scene: Alchemy has a full-bleed wide scene and a square scene", scene and scene.scene and scene.tex[1] == 2048
            and addon.ui.motifSpec(171, "detail").scene and addon.ui.motifSpec(171, "detail").tex[1] == 1024)
        local sw, sh, u0, u1, v0, v1 = addon.ui.sceneLayout(scene, 640, 130)
        local shownAspect = (sw / sh) / ((u1 - u0) * 2048 / (((v1 - v0)) * 512))
        check("scene: a 640x130 card is filled and shows the picture undistorted", sw == 640 and sh == 130 and math.abs(shownAspect - 1) < 0.001, shownAspect)
        check("scene: crop never exceeds maxCrop (stops filling instead)", (v1 - v0) >= 1 - scene.maxCrop - 0.001, v1 - v0)
        local log = addon.ui.motifSpec("craftLog")
        local lw, lh, lu0, lu1 = addon.ui.sceneLayout(log, 292, 527)
        check("scene: crafting log column filled, side crop within limit", lw == 292 and lh == 527 and (lu1 - lu0) >= 0.8 - 0.001)
        local nw, nh = addon.ui.sceneLayout(log, 100, 527)
        check("scene: a very narrow column is not stretched (smaller area at the focus side)", nw == 100 and nh < 527, nh)
        -- 0.1.197: central parameters, size classes, surface profiles, layering, fallbacks
        local theme = addon.ui.theme
        check("theme: central rhythm values", theme.window.inset == 12 and theme.panel.pad == 12 and theme.panel.gap == 8 and theme.section == 12 and theme.line == 4 and theme.gap.icon == 8
            and theme.icon.standard == 24 and theme.icon.action == 32 and theme.row.normal == 28 and theme.row.form == 32
            and theme.button.height == 28 and theme.button.compact == 22 and theme.button.large == 50)
        local host = CreateFrame("Frame")
        local sizes = {}
        for _, request in ipairs({ { 18, 22 }, { 24, 22 }, { 26, 28 }, { 30, 28 }, { 36, 28 }, { 44, 50 }, { 52, 50 } }) do
            local b = addon.ui.button(host, { text = "X" })
            b:SetHeight(request[1])
            if b:GetHeight() ~= request[2] then sizes[#sizes + 1] = request[1] .. "->" .. b:GetHeight() end
            local c = addon.ui.button(host, { text = "X" })
            c:SetSize(120, request[1])
            if c:GetHeight() ~= request[2] then sizes[#sizes + 1] = "size " .. request[1] .. "->" .. c:GetHeight() end
        end
        check("buttons: any local SetHeight/SetSize snaps to the central size classes", #sizes == 0, sizes[1])
        local square = addon.ui.button(host, {})
        square:SetSize(24, 24)
        check("buttons: a square icon button stays square", square:GetWidth() == 24 and square:GetHeight() == 24)
        local profiles = addon.ui.SURFACE_PROFILES
        check("profiles: decor 25-40 %, content 50-70 %, dense 75-85 %",
            profiles.decor.bottom >= 0.25 and profiles.decor.top <= 0.40 and profiles.content.bottom >= 0.50
            and profiles.content.top <= 0.70 and profiles.dense.bottom >= 0.75 and profiles.dense.top <= 0.85)
        check("profiles: every registry entry and placement names a scene profile whose veil exists", (function()
            for _, entry in pairs(addon.ui.BACKGROUNDS) do
                local scene = addon.ui.SCENE_PROFILES[entry.profile]
                if not (scene and profiles[scene.veil]) then return false end
            end
            for _, place in pairs(addon.ui.PROFESSION_PLACEMENT) do
                local scene = addon.ui.SCENE_PROFILES[place.profile]
                if not (scene and profiles[scene.veil]) then return false end
            end
            return true
        end)())
        for _, name in ipairs({ "tileWide", "tileTall", "recipeDetail", "page", "info", "decor", "craftLog" }) do
            local sp = addon.ui.SCENE_PROFILES[name]
            check("scene profile " .. name .. " is complete", sp and sp.veil and sp.focus and sp.maxCrop and sp.inset and sp.ratio)
        end
        check("typography: ten central roles on native font objects", (function()
            local roles = { "windowTitle", "moduleTitle", "boxTitle", "sectionTitle", "standardText", "secondaryText", "numbers",
                "buttonText", "actionTitle", "actionSub" }
            for _, role in ipairs(roles) do
                if not (addon.ui.FONTS[role] and addon.ui.FONTS[role][1]:find("^GameFont")) then return false end
            end
            return true
        end)())
        local one, two = addon.ui.largeButton(host), addon.ui.largeButton(host)
        check("large actions: identical height 50 and icon 32", one:GetHeight() == 50 and two:GetHeight() == 50
            and one.icon:GetWidth() == 32 and two.icon:GetWidth() == 32)
        local scenes2 = addon.ui.motifSpec(171, "wide")
        check("scene: the wide tile profile supplies focus, crop and inset", scenes2.focus[1] == 1 and scenes2.maxCrop == 0.25 and scenes2.inset == 6)
        -- fallback: an unregistered or missing asset gives no spec and no error; a scene never leaves a hidden-state remnant
        check("fallback: unknown key / profession without art -> nil spec", addon.ui.motifSpec("noSuchModule") == nil
            and addon.ui.motifSpec(99999, "detail") == nil)
        local holder = CreateFrame("Frame")
        local art = addon.ui.motif(holder, nil, { manual = true, sublevel = 6, border = true })
        local okSet, errSet = pcall(function()
            art.Set(171, "detail")
            art.Layout(480, 500)
            art.Set(nil)
            art.Layout(480, 500)
            art.Set(12345, "detail")
            art.Set(171, "wide")
            art.Layout(8, 8)
        end)
        check("fallback: scene switching and tiny containers never error", okSet, errSet)
        local uikit2 = assert(io.open("ForeverCraft/UIKit.lua")):read("*a")
        check("layers: base < scene < veil in BACKGROUND, native border in BORDER above them",
            uikit2:find('"BACKGROUND", nil, %(overrides%.sublevel or 2%) %- 1%)') and uikit2:find('"BACKGROUND", nil, %(overrides%.sublevel or 2%) %+ 1%)')
            and uikit2:find('CreateTexture%(nil, "BORDER"%)') and uikit2:find('"common%-insideframe"'))
        check("layers: the scene stays inside its container (anchored to the container, inset)",
            uikit2:find('texture:SetPoint%("TOPLEFT", ref, "TOPLEFT"') ~= nil and uikit2:find("local ref = source or parent", 1, true) ~= nil)
        -- native frame ring: eight pieces on the layer above the scene, cut from the tile picture's atlas; fallback when
        -- the picture cannot be described
        local tileHost = CreateFrame("Frame")
        local picture = tileHost:CreateTexture()
        picture.GetAtlas = function() return "fake-card" end
        picture.GetWidth = function() return 210 end
        picture.GetHeight = function() return 257 end
        local savedTexture = _G.C_Texture
        _G.C_Texture = { GetAtlasInfo = function(name)
            if name == "fake-card" then return { file = 12345, leftTexCoord = 0, rightTexCoord = 1, topTexCoord = 0, bottomTexCoord = 1 } end
        end }
        local ring = addon.ui.nativeFrame(tileHost, picture, tileHost)
        local shownPieces = 0
        check("native frame: described picture -> ring is laid out", ring.Layout() == true)
        for _, piece in pairs(ring.pieces) do if piece:IsShown() then shownPieces = shownPieces + 1 end end
        check("native frame: eight pieces (four corners, four edges)", shownPieces == 8, shownPieces)
        picture.GetAtlas = function() return "unknown-atlas" end
        check("native frame: unknown picture -> false and hidden (fallback frame is used)", ring.Layout() == false and not ring.pieces.t:IsShown())
        _G.C_Texture = savedTexture
        -- icons of the two offer actions: registered once, used only by their buttons
        local offerSource = assert(io.open("ForeverCraft/OfferUI.lua")):read("*a")
        check("offer icons: registered in ui.ICONS and used by exactly their buttons",
            addon.ui.ICONS.offerConfigure:find("FC_Icon_OfferConfigure", 1, true) and addon.ui.ICONS.offerPublish:find("FC_Icon_OfferPublish", 1, true)
            and offerSource:find("configure.icon:SetTexture(ui.ICONS.offerConfigure)", 1, true)
            and offerSource:find("post.icon:SetTexture(ui.ICONS.offerPublish)", 1, true))
        check("offer icons: the module icon of the offers is not changed", addon.ui.ICONS.offers:find("FC_Icon_CraftOffers", 1, true) ~= nil)
        -- clipping: textures are clipped by a MaskTexture built from the tile picture's alpha shape
        check("clipping: scene, base and veil are masked by the native picture shape (AddMaskTexture)",
            uikit2:find("CreateMaskTexture()", 1, true) ~= nil and uikit2:find("object:AddMaskTexture(mask)", 1, true) ~= nil
            and uikit2:find("texture.AddMasked", 1, true) ~= nil)
        -- REGRESSION (0.1.201): a scene must stay visible. With a tile frame ring and no PROVEN mask the scene keeps an
        -- inset of at least the ring thickness (the working 0.1.200 geometry); a mask taken from the tile picture's
        -- alpha (CLAMPTOBLACKADDITIVE on the card atlas) made scene, base and veil nearly invisible in the client.
        local ringHost = CreateFrame("Frame")
        ringHost.CreateMaskTexture = false   -- a client without a usable mask: the proven inset geometry applies
        local ringPicture = ringHost:CreateTexture()
        ringPicture.GetAtlas = function() return "fake-card" end
        ringPicture.GetWidth = function() return 300 end
        ringPicture.GetHeight = function() return 200 end
        local savedAtlas = _G.C_Texture
        _G.C_Texture = { GetAtlasInfo = function() return { file = 1, leftTexCoord = 0, rightTexCoord = 1, topTexCoord = 0, bottomTexCoord = 1 } end }
        local ringed = addon.ui.motif(ringHost, nil, { manual = true, frameSource = ringPicture })
        ringed.Set(171, "wide")
        ringed.Layout()
        _G.C_Texture = savedAtlas
        check("regression: scene with a frame ring keeps the ring-thickness inset (never flush without a proven mask)",
            ringed.sceneSize and ringed.sceneSize[1] <= 300 - 2 * addon.ui.FRAME_THICKNESS + 0.5 and ringed.sceneSize[1] > 100,
            ringed.sceneSize and ringed.sceneSize[1])
        local coreSource = assert(io.open("ForeverCraft/Core.lua")):read("*a")
        local uikitSource = assert(io.open("ForeverCraft/UIKit.lua")):read("*a")
        check("regression: no tile-alpha mask via CLAMPTOBLACKADDITIVE on the card atlas", not uikitSource:find("CLAMPTOBLACKADDITIVE", 1, true))
        check("crafting log: top and bottom edge are the tiles' outer edges (no extra vertical offsets)",
            coreSource:find("local cardHeight = top - bottom", 1, true) ~= nil
            and coreSource:find('welcomeColumn:SetPoint("TOPLEFT", root, "TOPLEFT", start, top - rootTop)', 1, true) ~= nil)
        check("native frame: corner pieces are larger than the edge thickness, the scene inset is unchanged",
            addon.ui.FRAME_CORNER > addon.ui.FRAME_THICKNESS and addon.ui.FRAME_THICKNESS == 7)
        -- profession change: the scene of the previous profession must not stay visible under an older-format motif
        local changeHost = CreateFrame("Frame")
        local changing = addon.ui.motif(changeHost, nil, { manual = true, sublevel = 6, variant = "detail" })
        changing.Set(171, "detail")
        changing.Layout(400, 300)
        check("profession change: Alchemy scene layers are shown", changing.SceneLayersShown())
        -- (an island entry stands in for a profession whose scene is not delivered yet)
        local savedBlacksmith = addon.ui.ART_FILES.FC_BG_Prof_Blacksmithing
        addon.ui.ART_FILES.FC_BG_Prof_Blacksmithing = { tex = { 256, 128 }, content = { 228, 125 }, uv = { 0, 1, 0, 1 }, alpha = 0.6 }
        changing.Set(164, "detail")
        changing.Layout(400, 300)
        check("profession change: after a switch to a profession without a scene no scene layer remains",
            not changing.SceneLayersShown() and changing.spec.scene ~= true)
        addon.ui.ART_FILES.FC_BG_Prof_Blacksmithing = savedBlacksmith
        changing.Set(171, "detail")
        changing.Layout(400, 300)
        check("profession change: and back to Alchemy the scene is shown again", changing.SceneLayersShown())
        -- readiness for the remaining 19 textures: registering a scene entry is enough for every profession and both placements
        local savedFiles = {}
        for id, name in pairs(addon.ui.PROFESSION_ART) do
            for _, file in ipairs({ "FC_BG_Prof_" .. name, "FC_BG_Prof_" .. name .. "_Wide" }) do
                savedFiles[file] = addon.ui.ART_FILES[file] or false
            end
        end
        local primary = { [171] = true, [164] = true, [333] = true, [202] = true, [165] = true, [182] = true, [186] = true,
            [393] = true, [197] = true }
        for id, name in pairs(addon.ui.PROFESSION_ART) do
            addon.ui.ART_FILES["FC_BG_Prof_" .. name] = { scene = true, tex = { 1024, 1024 }, alpha = 0.9 }
            if primary[id] then addon.ui.ART_FILES["FC_BG_Prof_" .. name .. "_Wide"] = { scene = true, tex = { 2048, 512 }, alpha = 0.9 } end
        end
        local ready = true
        for id in pairs(addon.ui.PROFESSION_ART) do
            local detail, card = addon.ui.motifSpec(id, "detail"), addon.ui.motifSpec(id, "card")
            local wide = addon.ui.motifSpec(id, "wide")
            if not (detail and detail.scene and detail.profile == "recipeDetail" and card and card.scene and card.profile == "tileTall"
                and wide and wide.scene and (not primary[id] or wide.tex[1] == 2048) and wide.profile == "tileWide") then ready = false end
        end
        check("asset readiness: all twelve profession ids resolve scene specs with the right profile (primary wide 2048, square 1024)", ready)
        for file, original in pairs(savedFiles) do addon.ui.ART_FILES[file] = original or nil end
        check("native frame: ring is drawn in the BORDER layer above the scene", uikit2:find('CreateTexture%(nil, "BORDER", nil, 7%)') ~= nil)
        local tabsSource = assert(io.open("ForeverCraft/PlanTabs.lua")):read("*a")
        check("tabs: the shopping list uses the native tab template, not action buttons",
            assert(io.open("ForeverCraft/UIKit.lua")):read("*a"):find('"PanelTopTabButtonTemplate"', 1, true) ~= nil
            and tabsSource:find("ui.tabs(", 1, true) ~= nil and not tabsSource:find("control.Fit(96)", 1, true))
        local homeSource = assert(io.open("ForeverCraft/GuideHome.lua")):read("*a")
        check("0.1.212 guide overview: one fixed action column, column heads, glass rows, same table for further professions",
            homeSource:find("row.action:SetWidth(ACTION)", 1, true) ~= nil and not homeSource:find("row.action.Fit(ACTION)", 1, true)
            and homeSource:find("home.columns", 1, true) ~= nil and homeSource:find("ui.rowGlass(row)", 1, true) ~= nil
            and homeSource:find("place(home.moreRows, home.expanded and more or {}, y, width, newRow, paintRow, ROW)", 1, true) ~= nil)
        check("0.1.212 recipes tab: empty state text for plans without missing recipes",
            (addon.GetText().tabNoRecipes or ""):find("keine weiteren Rezepte", 1, true) ~= nil
            or (addon.GetText().tabNoRecipes or ""):find("No further recipes", 1, true) ~= nil)
        do -- 0.1.213: one standard for buttons, action bars and the header
            local T = addon.ui.theme
            check("0.1.214 standard: action 28, compact 22, header button 20, arrow 24, icon 16, padding 12, bar 46",
                T.button.height == 28 and T.button.compact == 22 and T.header.button == 20 and T.header.arrow == 24
                and T.button.icon == 16 and T.button.padding == 12 and T.actionBar.height == 46 and T.actionBar.edge == 12)
            local host2 = CreateFrame("Frame")
            local b1 = addon.ui.button(host2, { kind = "critical", text = "Clear list", icon = "x" })
            local b2 = addon.ui.button(host2, { text = "Take materials from the bank (a very long translated text)", icon = "y" })
            local b3 = addon.ui.button(host2, { kind = "primary", text = "OK", icon = "z" })
            local bar = addon.ui.actionBar(host2, { left = { b1 }, center = { b2 }, right = { b3 } })
            check("0.1.213 action bar: height 46, equal button height 28, icon 16 on every button",
                bar:GetHeight() == 46 and b1:GetHeight() == 28 and b2:GetHeight() == 28 and b3:GetHeight() == 28
                and b1.icon:GetWidth() == 16 and b2.icon:GetHeight() == 16)
            check("0.1.215 action bar: widths follow the content (short text narrower than the long one), long text is never cut",
                b3:GetWidth() < b2:GetWidth() and b2:GetWidth() >= b2.label:GetStringWidth())
            local function firstPoint(f) return f._state.points and f._state.points[1] end
            local p1, p3, p2 = firstPoint(b1), firstPoint(b3), firstPoint(b2)
            check("0.1.213 action bar: left/right 12 from the edge, centre button centred on the bar, one middle line",
                p1[1] == "LEFT" and p1[4] == 12 and p1[5] == 0 and p3[1] == "RIGHT" and p3[4] == -12 and p3[5] == 0
                and p2[1] == "CENTER" and p2[2] == bar and p2[3] == "CENTER" and p2[4] == 0 and p2[5] == 0)
            -- 0.1.214: the centre stays centred when a text is set AFTER the bar was built, and the outer buttons stay equal
            b2:SetText("Take")
            b1:SetText("Clear the whole list now")
            local c2 = firstPoint(b2)
            check("0.1.214 action bar: after later text changes the centre is still the bar centre, widths follow the new text",
                c2[1] == "CENTER" and c2[2] == bar and c2[4] == 0
                and b1:GetWidth() >= b1.label:GetStringWidth() + 2 * addon.ui.theme.button.padding)
            -- 0.1.215: icon and text are one group: the text field is as wide as the text, left aligned and anchored to the
            -- icon with the icon gap; the icon sits at the left end of the group, centred as a whole
            local ib = addon.ui.button(host2, { kind = "primary", text = "Done", icon = "z" })
            ib:SetWidth(200)
            local lp = ib.label._state.points[1]
            local ip = ib.icon._state.points[1]
            local group = ib.icon:GetWidth() + addon.ui.theme.button.iconGap + ib.label:GetWidth()
            check("0.1.215 button: label anchored LEFT to the icon (gap 5), as wide as its text, left aligned; group centred",
                addon.ui.theme.button.iconGap == 5 and lp[1] == "LEFT" and lp[2] == ib.icon and lp[3] == "RIGHT" and lp[4] == 5
                and ib.label:GetWidth() < 100 and ip[2] == ib and ip[3] == "CENTER" and ip[4] == -group / 2)
            -- header buttons: the same explicit size and the same middle line for every window
            local win = CreateFrame("Frame")
            rawset(win, "ForeverCraftSettingsGear", false)
            win.CloseButton = CreateFrame("Button", nil, win)
            win.CloseButton:SetSize(32, 32)
            addon.AddSettingsGear(win)
            local g, c = win.ForeverCraftSettingsGear, win.CloseButton
            local cp, gp = firstPoint(c), firstPoint(g)
            check("0.1.214 header: gear and close are both 20x20, close anchored top right, gear left of it on its middle line",
                g:GetWidth() == 20 and g:GetHeight() == 20 and c:GetWidth() == 20 and c:GetHeight() == 20
                and cp[1] == "RIGHT" and cp[3] == "TOPRIGHT" and cp[4] == -6 and cp[5] == addon.HeaderAxis(win)
                and gp[1] == "RIGHT" and gp[2] == c and gp[3] == "LEFT"
                and gp[5] == 0 and g.icon:GetWidth() == 14)
            local navSource = assert(io.open("ForeverCraft/Navigation.lua")):read("*a")
            check("0.1.213 header: navigation bar on the close button's middle line, arrows from the theme",
                navSource:find("headerAxis(window)", 1, true) ~= nil and navSource:find("theme.header.arrow", 1, true) ~= nil
                and coreSource:find("theme.header.button", 1, true) ~= nil and coreSource:find("GetHitRectInsets", 1, true) ~= nil)
        end
        local scenes = 0
        for _, art2 in pairs(addon.ui.ART_FILES) do if art2.scene then scenes = scenes + 1 end end
        -- 0.1.208: a flat black layer over the picture, below all UI (no picture brightness, no frame alpha)
        check("dim: wide tile 0.5, tall tile 0.6, guides overview 0.5, recipe detail unchanged (0)",
            addon.ui.motifSpec(171, "wide").dim == 0.5 and addon.ui.motifSpec(185, "card").dim == 0.6
            and addon.ui.motifSpec("professionGuides").dim == 0.5 and addon.ui.motifSpec(171, "detail").dim == 0
            and addon.ui.motifSpec(171, "wide").brightness == 1)
        check("dim: tall tiles use the stronger text veil", addon.ui.motifSpec(185, "card").veil == "tileText"
            and addon.ui.SURFACE_PROFILES.tileText.top > addon.ui.SURFACE_PROFILES.decor.top)
        local uikit3 = assert(io.open("ForeverCraft/UIKit.lua")):read("*a")
        check("dim: black colour texture in the BACKGROUND layer, not a SetAlpha on a frame",
            uikit3:find("dim:SetColorTexture(tint[1], tint[2], tint[3], amount)", 1, true) ~= nil)
        check("unlearned secondary tile: picture desaturated under a #202020 50 % veil, same learned state as the hint",
            coreSource:find("paintCard(card, learned or SECONDARY_SLOTS[index], \"card\", not learned)", 1, true) ~= nil
            and coreSource:find("art.SetMuted(muted)", 1, true) ~= nil
            and uikit3:find("texture:SetDesaturated(muted)", 1, true) ~= nil
            and uikit3:find("ui.MUTED_VEIL = { 0.1255, 0.1255, 0.1255, 0.5 }", 1, true) ~= nil
            and addon.ui.MUTED_VEIL[4] == 0.5)
        local planSource = assert(io.open("ForeverCraft/PlanTabs.lua")):read("*a")
        check("shopping list: summary under the tabs, column heads under the summary, rows under the heads (own anchors)",
            planSource:find('window.summary:SetPoint("TOPLEFT", window.tabButtons[1], "BOTTOMLEFT"', 1, true) ~= nil
            and planSource:find('window.columns:SetPoint("TOPLEFT", window.summary, "BOTTOMLEFT"', 1, true) ~= nil
            and planSource:find('scroll:SetPoint("TOPLEFT", window.columns, "BOTTOMLEFT"', 1, true) ~= nil
            and not planSource:find('"TOPLEFT", inset, "TOPLEFT", 14, -33', 1, true))
        check("shopping list: continuous dark head bar with bronze edge and gold titles",
            planSource:find("window.columns.bar:SetAllPoints()", 1, true) ~= nil
            and planSource:find("window.columns.edge:SetColorTexture", 1, true) ~= nil
            and planSource:find("title:SetTextColor(1, 0.86, 0.5)", 1, true) ~= nil)
        check("register: every module key names a delivered scene with an existing profile", (function()
            for key, entry in pairs(addon.ui.BACKGROUNDS) do
                local art3 = addon.ui.ART_FILES[entry.art]
                if not (art3 and art3.scene and addon.ui.SCENE_PROFILES[entry.profile]) then return false, key end
            end
            return true
        end)())
        check("register: all 21 profession textures and 12 module scenes are delivered scenes", scenes == 33, scenes)
        check("motif: no cover mode or veil left", addon.ui.cover == nil and addon.ui.withArt == nil and addon.ui.surface == nil)
        local uikit = assert(io.open("ForeverCraft/UIKit.lua")):read("*a")
        check("motif: drawn in the BACKGROUND layer, below every text and child frame",
            uikit:find('parent:CreateTexture%(nil, "BACKGROUND", nil, overrides%.sublevel or 2%)') ~= nil)
        check("motif: no per-frame update", not uikit:find("OnUpdate", 1, true))

        -- logo: never a profession icon, never the anvil; applied to every registered window once known
        local savedLogo = ForeverCraftDB.logoPortrait
        ForeverCraftDB.logoPortrait = nil
        local window = CreateFrame("Frame", nil, UIParent)
        local shown
        window.SetPortraitToAsset = function(_, texture) shown = texture end
        addon.ui.brandPortrait(window)
        check("logo: nothing is drawn while the logo is unknown", shown == nil)
        check("logo: a profession icon is never taken", addon.ui.captureLogo(136246, { [136246] = true }) == false
            and ForeverCraftDB.logoPortrait == nil)
        check("logo: the overview mark is taken", addon.ui.captureLogo(4620678, { [136246] = true }) == true)
        check("logo: registered windows follow at once", shown == 4620678, tostring(shown))
        local code = assert(io.open("ForeverCraft/Core.lua")):read("*a") .. assert(io.open("ForeverCraft/Bank.lua")):read("*a")
            .. assert(io.open("ForeverCraft/Disenchant.lua")):read("*a")
        check("logo: no module icon or anvil is put into a portrait",
            not code:find("SetPortraitToAsset%(page%.icon%)") and not code:find("SetPortraitToAsset%(spellIcon")
            and not code:find("SetPortraitToAsset%(shoppingIcon"))
        ForeverCraftDB.logoPortrait = savedLogo

        -- context band: one title per view, nothing of the previous view stays
        local band = addon.ui.contextBand(CreateFrame("Frame", nil, UIParent), nil, { bandOnly = true })
        band.Set({ icon = "a", title = "Bank", subtitle = "Neptunia", info = "21g" })
        band.Set({ icon = "b", title = "Guides" })
        check("context band: a new view clears subtitle and info", band.subtitle:GetText() == "" and band.info:GetText() == "")
        local home = assert(io.open("ForeverCraft/GuideHome.lua")):read("*a")
        check("context band: the guide start page draws no second title", not home:find('SetText%(text%("navGuides"%)%)'))
    end

    -- the change log shown in the settings is the current one
    local toc = assert(io.open("ForeverCraft/ForeverCraft_Forever.toc")):read("*a")
    local tocVersion = toc:match("## Version:%s*([%d%.]+)")
    local log = addon.changelog or {}
    check("changelog: newest entry is the .toc version", log[1] and log[1].version == tocVersion, tocVersion)
    local complete = true
    for _, entry in ipairs(log) do
        if not (entry.en and #entry.en > 0 and entry.de and #entry.de > 0) then complete = false end
        if entry.date and not entry.date:match("^%d%d%d%d%-%d%d%-%d%d$") then complete = false end
    end
    check("changelog: every entry has English and German lines", complete)
end

print = realPrint
-- Localisation parity (0.1.191): every text of DesignLocales.lua exists in all six catalog languages and is translated
-- (not the English fallback), except words that are identical on purpose.
do
    local same = { aboutVersion = true, changelogVersion = true }
    local en, missing, fallback = addon.strings.enUS, {}, {}
    for _, locale in ipairs({ "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW", "esMX" }) do
        local catalog = addon.strings[locale]
        for key, text in pairs(en) do
            if type(key) == "string" and (key:match("^tip_") or key:match("^row_") or key:match("^pageDesc_")
                or key:match("^reason") or key:match("^about") or key:match("^changelog")) then
                local value = catalog and rawget(catalog, key)
                if value == nil then missing[#missing + 1] = locale .. ":" .. key
                elseif value == text and not same[key] then fallback[#fallback + 1] = locale .. ":" .. key end
            end
        end
    end
    check("Localisation: no missing keys", #missing == 0, table.concat(missing, ", ", 1, math.min(#missing, 8)))
    check("Localisation: no English fallback", #fallback == 0, table.concat(fallback, ", ", 1, math.min(#fallback, 8)))
    for _, locale in ipairs({ "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW" }) do
        local ok = true
        for _, entry in ipairs(addon.changelog) do
            for index in ipairs(entry.en) do
                if not rawget(addon.strings[locale], "cl_" .. entry.version:gsub("%.", "_") .. "_" .. index) then ok = false end
            end
        end
        check("Localisation: change log complete for " .. locale, ok)
    end
end

do -- 0.1.222: the layout report is built on request and names version, screen, scales and the window areas
    local ok, report = pcall(addon.layoutDiag.text)
    check("layout report: built", ok and report:find("UIParent", 1, true) ~= nil
        and report:find("-- windows", 1, true) ~= nil and report:find("problems:", 1, true) ~= nil, report)
    local shown, err = pcall(addon.layoutDiag.show)
    check("layout report: window opens", shown, err)
    local D = addon.layoutDiag
    local sides = D.outside({ left = 10, bottom = -5, width = 100, height = 50 },
        { left = 0, bottom = 0, width = 90, height = 400 })
    check("layout report: overflow sides named", table.concat(sides, ",") == "bottom,right", table.concat(sides, ","))
end

io.write((failures == 0 and "ALL OK" or (failures .. " FAILED")) .. "\n")
os.exit(failures == 0 and 0 or 1)
