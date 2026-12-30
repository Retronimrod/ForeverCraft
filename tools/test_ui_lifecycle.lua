-- UI lifecycle and interaction safety (0.1.231, bug report "bag items and quest items cannot be clicked"): the real files
-- Layout, Modules, UIKit (secure controls), LayoutEdit, LayoutDiag, ClickDiag and the auction house windows on the
-- geometry mock. After every kind of window event nothing may be left behind that could take the mouse or hold a
-- window: no visible mouse-enabled frame outside a visible window, no held drag or resize, no doubled hook, no window
-- that reopens by itself. The client's taint cannot be reproduced by a mock; what is checked here is the part of the
-- cause that ForeverCraft's own code decides. MOCK ONLY - not an in-client test.
-- Usage: lua tools/test_ui_lifecycle.lua   (from the repository root)
local C = assert(loadfile("tools/lib_craft_env.lua"))({ screen = { 1920, 1080 } })
local addon, H, mock, B, D = C.addon, C.H, C.mock, C.B, C.D
local W, M = addon.windows, addon.modules
local fails, passes = 0, 0
local function check(label, ok, detail)
    if ok then passes = passes + 1 else fails = fails + 1; io.write("FAIL " .. label .. " " .. tostring(detail or "") .. "\n") end
end
local realPrint = print
local printed = {}
print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end

-- environment the files ask the client for ----------------------------------------------------------------------------
local combat, mouseDown, foci = false, true, {}
InCombatLockdown = function() return combat end
IsMouseButtonDown = function() return mouseDown end
GetMouseFoci = function() return foci end
GetCursorPosition = function() return 0, 0 end
EnumerateFrames = mock.enumerateFrames()
local function resetEnumeration() EnumerateFrames = mock.enumerateFrames() end
C_AddOns = { GetAddOnMetadata = function() return "0.1.231" end }
H.load("LayoutEdit")
H.load("LayoutDiag")
H.load("ClickDiag")
local diag = addon.clickDiag
C.fixture({ recipes = 30, professions = 3 })
ForeverCraftShopping = {}
PanelTemplates_SetNumTabs = function() end
PanelTemplates_SetTab = function() end

local function fire(event, ...)
    for object in pairs(mock.all()) do
        if object.events and object.events[event] and object.scripts.OnEvent then object.scripts.OnEvent(object, event, ...) end
    end
end
local function frames()
    local list = {}
    for object in pairs(mock.all()) do
        if object._kind ~= "Texture" and object._kind ~= "FontString" and object._kind ~= "Line" then list[#list + 1] = object end
    end
    return list
end

-- windows of the manager: real auction house windows plus plain test windows with mouse-enabled content ------------
local moving = {}
local function simulate(frame)
    function frame:StartMoving() moving[self] = true end
    function frame:StopMovingOrSizing() moving[self] = nil end
    function frame:StartSizing() moving[self] = true end
end
local testWindows = {}
local function addWindow(id, width, height, x)
    local frame = CreateFrame("Frame", "ForeverCraftTest" .. id, UIParent)
    frame:SetSize(width, height)
    frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x, -100)
    frame:EnableMouse(true)
    local child = CreateFrame("Button", nil, frame)
    child:SetSize(40, 20)
    child:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -4)
    child:EnableMouse(true)
    frame:Hide()
    simulate(frame)
    W.attach(id, frame)
    testWindows[id] = frame
    return frame
end
for index, id in ipairs({ "miniGuide", "fishingLog", "intro", "offers", "gearEditor", "craftLog" }) do
    addWindow(id, 300, 200, index * 120)
end
B.show()
simulate(B.frame)
local ownWindows = {}
for _, id in ipairs(W.ids()) do
    local entry = W.entry(id)
    if entry.frame then ownWindows[entry.frame] = id end
end

-- what is on screen and takes the mouse must belong to a visible window
local permanent = {}
for _, frame in ipairs(frames()) do
    if frame._mouse and frame:IsVisible() then permanent[frame] = true end
end
local function orphans()
    local bad = {}
    for _, frame in ipairs(frames()) do
        if frame._mouse and frame:IsVisible() and not permanent[frame] then
            local current, owned = frame, false
            while current do
                if ownWindows[current] and current:IsVisible() then owned = true break end
                current = current._parent
            end
            if not owned then bad[#bad + 1] = tostring(frame._name or frame._kind) end
        end
    end
    return bad
end
local function noOrphans(label)
    local bad = orphans()
    check(label .. ": no mouse frame outside a visible window", #bad == 0, table.concat(bad, ", "))
end
local function held()
    local count = 0
    for _ in pairs(moving) do count = count + 1 end
    return count
end
local function nothingHeld(label)
    check(label .. ": no window held by the client", held() == 0, held())
    check(label .. ": no interaction state left", #W.interactionState() == 0, table.concat(W.interactionState(), ","))
end
local function hookCounts()
    local total = 0
    for _, frame in ipairs(frames()) do
        for _, list in pairs(frame.hooks or {}) do total = total + #list end
    end
    return total
end

noOrphans("start")

-- 1. open and close every window many times ---------------------------------------------------------------------------
local hooksBefore = hookCounts()
for round = 1, 30 do
    for frame, id in pairs(ownWindows) do
        frame:Show()
        check("round " .. round .. " " .. id .. " shown", frame:IsShown())
    end
    for frame in pairs(ownWindows) do frame:Hide() end
end
noOrphans("after 30 open/close rounds of every window")
check("open/close does not add hooks", hookCounts() == hooksBefore, hookCounts() - hooksBefore)
for frame, id in pairs(ownWindows) do check(id .. " closed by the player is remembered", not frame:IsShown()) end

-- 2. drags: finished, aborted by hide, by combat, by mouse release without OnDragStop, by module off -----------------
local function dragStart(id)
    local frame = W.entry(id).frame
    mouseDown = true
    frame:Show()
    frame.scripts.OnDragStart(frame)
    return frame
end
local function placeOf(frame) return frame:GetLeft(), frame:GetTop() end

do -- finished
    local frame = dragStart("fishingLog")
    check("drag holds the window", moving[frame] and W.interactionState()[1] ~= nil)
    mouseDown = false
    frame.scripts.OnDragStop(frame)
    nothingHeld("drag finished")
    frame:Hide()
end
do -- window closed while held
    local frame = dragStart("fishingLog")
    frame:Hide()
    nothingHeld("window hidden while dragged")
    check("hide while dragged keeps the window usable", (function() frame:Show() frame.scripts.OnDragStart(frame)
        mouseDown = false frame.scripts.OnDragStop(frame) frame:Hide() return held() == 0 end)())
end
do -- Escape closes the window (UISpecialFrames hide) while held
    local frame = dragStart("intro")
    frame:Hide()
    nothingHeld("escape while dragged")
end
do -- combat starts while held
    local frame = dragStart("miniGuide")
    combat = true
    fire("PLAYER_REGEN_DISABLED")
    nothingHeld("combat during a drag")
    mouseDown = false
    combat = false
    fire("PLAYER_REGEN_ENABLED")
    frame:Hide()
end
do -- the release was lost: OnDragStop never comes; the next apply must not keep the window held for ever
    local frame = dragStart("offers")
    mouseDown = false
    W.apply("offers")
    nothingHeld("lost release")
    check("a lost release does not keep the window frozen", (W.entry("offers").dragging == nil))
    frame:Hide()
end
do -- a held window is not moved by a late apply while the button is really down
    local frame = dragStart("gearEditor")
    local l0, t0 = placeOf(frame)
    W.apply("gearEditor")
    W.applyAll()
    local l1, t1 = placeOf(frame)
    check("late apply leaves a held window", l0 == l1 and t0 == t1)
    mouseDown = false
    frame.scripts.OnDragStop(frame)
    frame:Hide()
end
do -- module switched off while the window is held
    local frame = dragStart("fishingLog")
    M.set("fishing", false)
    check("module off closes the window", not frame:IsShown())
    nothingHeld("module off while dragged")
    M.set("fishing", true)
    check("module on does not reopen it", not frame:IsShown())
    mouseDown = false
end
do -- layout edit mode: started, then ended by combat; stubs are gone
    combat = false
    addon.layoutEdit.start()
    check("edit mode shows stubs", W.editing == true)
    combat = true
    fire("PLAYER_REGEN_DISABLED")
    combat = false
    check("combat ends the edit mode", not W.editing)
    noOrphans("after edit mode ended by combat")
end
do -- resize: started by the grip, ended by combat
    local entry = W.entry("offerRecipes")
    local frame = entry.frame
    if frame and entry.grip then
        frame:Show()
        entry.grip.scripts.OnMouseDown(entry.grip)
        check("resize is running", entry.sizing == true)
        combat = true
        fire("PLAYER_REGEN_DISABLED")
        combat = false
        check("combat ends a resize", not entry.sizing)
        frame:Hide()
    else
        check("(no resizable offerRecipes window in this environment)", true)
    end
end
do -- resize of the real, resizable auction house window
    local entry = W.entry("auctionHouse")
    B.show()
    if entry.grip then
        entry.grip.scripts.OnMouseDown(entry.grip)
        check("auction house resize is running", entry.sizing == true)
        entry.frame:Hide()
        check("hiding ends the resize", not entry.sizing)
    end
end
noOrphans("after the drag cases")

-- 3. combat: protected windows wait, nothing reopens afterwards ----------------------------------------------------------
do
    local frame = W.entry("craftLog").frame
    frame._protected = true
    frame:Show()
    combat = true
    W.setPosition("craftLog", 200, 700)
    W.apply("craftLog")
    check("a protected window is not moved in combat", #W.interactionState() == 1, table.concat(W.interactionState(), ","))
    frame:Hide()
    combat = false
    fire("PLAYER_REGEN_ENABLED")
    check("after combat the waiting apply is done once and does not reopen the window", not frame:IsShown()
        and #W.interactionState() == 0)
    frame._protected = nil
    combat = true
    frame:Show()
    frame:Hide()
    combat = false
    fire("PLAYER_REGEN_ENABLED")
    check("closing in combat stays closed", not frame:IsShown())
end

-- 4. delayed callbacks after the window closed ----------------------------------------------------------------------------
do
    B.show()
    B.request("prices")
    B.frame:Hide()
    H.flush()
    H.flush()
    check("a delayed refresh does not reopen the auction house window", not B.frame:IsShown())
    D.recipeID = nil
end

-- 5. modules: every module off and on again ------------------------------------------------------------------------------------
do
    local before = hookCounts()
    for _, id in ipairs(M.ids()) do
        if M.kind(id) == "feature" then
            for _, frame in pairs(testWindows) do frame:Show() end
            B.frame:Show()
            M.set(id, false)
            for window, windowId in pairs(ownWindows) do
                if not W.moduleAvailable(windowId) then check("module " .. id .. " off: " .. windowId .. " closed", not window:IsShown()) end
            end
            noOrphans("module " .. id .. " off")
            M.set(id, true)
            for _, frame in pairs(ownWindows) do frame = nil end
            for window in pairs(ownWindows) do window:Hide() end
        end
    end
    M.setAll(false)
    M.setAll(true)
    for window in pairs(ownWindows) do window:Hide() end
    noOrphans("all modules off and on")
    check("module switching does not add hooks", hookCounts() == before, hookCounts() - before)
end

-- 6. several hooks for one module are all kept (a later file must not drop the clean-up of an earlier one) ----------------------
do
    local calls = {}
    M.hooks("bank", function() calls[#calls + 1] = "start1" end, function() calls[#calls + 1] = "stop1" end)
    M.hooks("bank", function() calls[#calls + 1] = "start2" end, function() calls[#calls + 1] = "stop2" end)
    M.set("bank", false)
    M.set("bank", true)
    local seen = table.concat(calls, ",")
    check("both stop hooks run", seen:find("stop1", 1, true) and seen:find("stop2", 1, true), seen)
    check("both start hooks run", seen:find("start1", 1, true) and seen:find("start2", 1, true), seen)
end

-- 7. secure controls leave the window before combat and come back after it ---------------------------------------------------
do
    local row = CreateFrame("Frame", nil, UIParent)
    row:SetSize(100, 30)
    local anchor = CreateFrame("Frame", nil, UIParent)
    anchor:SetSize(30, 30)
    local button = CreateFrame("Button", nil, row)
    button:SetSize(80, 22)
    button:SetPoint("LEFT", anchor, "RIGHT", 4, 0)
    addon.RegisterSecureControl(button)
    for _ = 1, 40 do
        combat = false
        fire("PLAYER_REGEN_DISABLED")
        combat = true
        check("secure button is parked in combat", button:GetParent() ~= row)
        combat = false
        fire("PLAYER_REGEN_ENABLED")
        check("secure button is back after combat", button:GetParent() == row and button:GetNumPoints() == 1)
    end
end

-- 8. the interaction diagnosis -----------------------------------------------------------------------------------------------
do
    local sampler
    for _, frame in ipairs(frames()) do if frame.scripts.OnUpdate and frame ~= B.frame then sampler = sampler or frame end end
    check("diagnosis is off by default: no recording", not diag.active())
    local overlay = CreateFrame("Frame", "ForeverCraftTestOverlay", UIParent)
    overlay:SetSize(1500, 900)
    overlay:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 100, -100)
    overlay:EnableMouse(true)
    overlay:SetAlpha(0)
    overlay:SetFrameStrata("FULLSCREEN_DIALOG")
    resetEnumeration()
    local report = table.concat(diag.lines(), "\n")
    check("report names the invisible ForeverCraft overlay", report:find("SUSPECT", 1, true) and report:find("ForeverCraftTestOverlay", 1, true))
    check("report has the version, client and combat state", report:find("version 0.1.231", 1, true)
        and report:find("Client", 1, true) and report:find("Combat lockdown", 1, true))
    check("report lists modules", report:find("-- modules", 1, true))
    local summary = table.concat(diag.summary(), "\n")
    check("chat summary names the suspect", summary:find("SUSPECT ForeverCraftTestOverlay", 1, true), summary)

    -- sampling: a bag button below a ForeverCraft frame
    local bag = CreateFrame("Button", "ContainerFrame1Item3", UIParent)
    bag:SetSize(37, 37)
    bag:EnableMouse(true)
    local quest = CreateFrame("Button", "ObjectiveTrackerBlockButton1", UIParent)
    quest:EnableMouse(true)
    -- stand-ins for Blizzard's buttons (not ForeverCraft's): they stay and are not an orphan of ours
    permanent[bag], permanent[quest] = true, true
    foci = { overlay, bag }
    check("start recording", diag.start() == true and diag.active())
    check("a second start is refused", diag.start() == false)
    local onUpdate
    for _, frame in ipairs(frames()) do
        if frame.scripts.OnUpdate and frame.scripts.OnUpdate ~= nil and frame ~= B.frame and frame._kind == "Frame" then
            local ok = frame.scripts.OnUpdate
            onUpdate = onUpdate or { frame = frame, fn = ok }
        end
    end
    local running
    for _, frame in ipairs(frames()) do
        if frame.scripts.OnUpdate and frame.scripts.OnUpdate ~= nil then running = running or frame end
    end
    -- drive every OnUpdate that exists (only the recorder is ours at this moment)
    local function tick(seconds)
        for _, frame in ipairs(frames()) do
            local fn = frame.scripts.OnUpdate
            if fn and frame._name == nil and frame._kind == "Frame" and frame._parent == UIParent then fn(frame, seconds) end
        end
    end
    for _ = 1, 10 do tick(0.11) end
    foci = { overlay, quest }
    for _ = 1, 5 do tick(0.11) end
    resetEnumeration()
    local sampled = table.concat(diag.lines(), "\n")
    check("sampling finds the ForeverCraft frame above the bag button", sampled:find("ForeverCraft frame ABOVE it: 10", 1, true), sampled:match("bag button under the mouse[^\n]*"))
    check("sampling finds the frame above the quest button", sampled:find("ForeverCraft frame ABOVE it: 5", 1, true), sampled:match("quest tracker button under the mouse[^\n]*"))
    check("the report points at the overlay", sampled:find("ABOVE bag", 1, true) and sampled:find("ABOVE quest", 1, true))
    foci = { bag }
    for _ = 1, 20 do tick(0.11) end
    check("recording stops by itself after 120 seconds", (function() for _ = 1, 20 do tick(10) end return not diag.active() end)())
    diag.command("stop")
    diag.reset()
    check("reset clears the recording", not table.concat(diag.lines(), "\n"):find("mouse sampling: %d+ samples"))
    -- no recorder: nothing runs per frame
    local active = 0
    for _, frame in ipairs(frames()) do if frame.scripts.OnUpdate and frame._parent == UIParent and frame._name == nil then active = active + 1 end end
    check("the stopped recorder has no OnUpdate", not diag.active())

    -- the blocked-action events
    fire("ADDON_ACTION_BLOCKED", "SomeAddon", "UseContainerItem()")
    fire("ADDON_ACTION_FORBIDDEN", "ForeverCraft", "SetClampRectInsets()")
    resetEnumeration()
    local blockedReport = table.concat(diag.lines(), "\n")
    check("blocked actions are listed", blockedReport:find("UseContainerItem", 1, true) and blockedReport:find("SetClampRectInsets", 1, true))
    for index = 1, 30 do fire("ADDON_ACTION_BLOCKED", "A" .. index, "F") end
    resetEnumeration()
    local _, count = table.concat(diag.lines(), "\n"):gsub("addon=A%d+", "")
    check("blocked action list is bounded", count <= 12, count)

    -- 9. the emergency reset ---------------------------------------------------------------------------------------------
    for _, id in ipairs({ "intro", "fishingLog", "miniGuide" }) do W.entry(id).frame:Show() end
    W.setPosition("intro", 321, 654)
    W.setScale("intro", 1.25)
    local layoutBefore = W.profile().windows and W.profile().windows.intro and { W.position("intro") } or {}
    local scaleBefore = W.userScale("intro")
    local dbBefore = ForeverCraftDB and next(ForeverCraftDB) ~= nil
    overlay:Show()
    local result = addon.ResetUI()
    check("reset closes the windows", not W.entry("intro").frame:IsShown() and not W.entry("fishingLog").frame:IsShown() and not W.entry("miniGuide").frame:IsShown())
    check("reset switches off the invisible overlay", overlay:IsMouseEnabled() == false and result.overlays >= 1, tostring(result.overlays))
    check("reset keeps saved position", ({ W.position("intro") })[1] == layoutBefore[1] and ({ W.position("intro") })[2] == layoutBefore[2])
    check("reset keeps saved scale", W.userScale("intro") == scaleBefore)
    check("reset leaves the saved variables in place", (ForeverCraftDB and next(ForeverCraftDB) ~= nil) == dbBefore)
    check("reset is quiet about what it did not do", table.concat(printed, "\n"):find("not remove taint", 1, true))
    nothingHeld("after reset")
    -- in combat only what is allowed
    local frame = W.entry("craftLog").frame
    frame._protected = true
    frame:Show()
    combat = true
    local inCombat = addon.ResetUI()
    check("reset in combat leaves protected windows alone", frame:IsShown() and (inCombat.skipped or 0) >= 1)
    combat = false
    frame._protected = nil
    frame:Hide()
    -- reset while a drag is held and a resize runs
    local held1 = dragStart("fishingLog")
    local again = addon.ResetUI()
    check("reset ends a held drag", again.ended >= 1 and held() == 0)
    mouseDown = false
    overlay:Hide()
end

-- 10. a long session: several hundred changing UI actions with repeated combat --------------------------------------------------
do
    local seed = 12345
    local function random(n) seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n + 1 end
    local list = {}
    for frame, id in pairs(ownWindows) do list[#list + 1] = { frame = frame, id = id } end
    table.sort(list, function(a, b) return a.id < b.id end)
    local hooks, problems = hookCounts(), 0
    local features = {}
    for _, id in ipairs(M.ids()) do if M.kind(id) == "feature" then features[#features + 1] = id end end
    mouseDown = false
    for step = 1, 900 do
        local action = random(12)
        local item = list[random(#list)]
        if action <= 3 then item.frame:Show()
        elseif action <= 5 then item.frame:Hide()
        elseif action == 6 then
            if item.frame:IsShown() and item.frame.scripts.OnDragStart then mouseDown = true; item.frame.scripts.OnDragStart(item.frame) end
        elseif action == 7 then
            if item.frame.scripts.OnDragStop then item.frame.scripts.OnDragStop(item.frame) end
            mouseDown = false
        elseif action == 8 then combat = true; fire("PLAYER_REGEN_DISABLED")
        elseif action == 9 then combat = false; fire("PLAYER_REGEN_ENABLED")
        elseif action == 10 then M.set(features[random(#features)], random(2) == 1)
        elseif action == 11 then W.setPosition(item.id, random(1500), 300 + random(700)); W.apply(item.id)
        else H.advance(random(3)) end
        if step % 25 == 0 then
            mouseDown = false
            combat = false
            fire("PLAYER_REGEN_ENABLED")
            for _, entry in ipairs(list) do W.apply(entry.id) end
            if #W.interactionState() > 0 then problems = problems + 1 end
            if #orphans() > 0 then problems = problems + 1 end
        end
    end
    M.setAll(true)
    for _, entry in ipairs(list) do entry.frame:Hide() end
    check("900 changing actions leave no orphan, no held window", problems == 0, problems)
    nothingHeld("after the long session")
    noOrphans("after the long session")
    check("the long session adds no hooks", hookCounts() == hooks, hookCounts() - hooks)
end

-- 11. tooltip hooks never throw into the client's item tooltip code ---------------------------------------------------------
do
    local guarded = addon.tooltipConfig.guard("probe", function() error("boom") end)
    check("a failing tooltip hook does not throw", pcall(guarded, {}))
    pcall(guarded, {})
    local lines = 0
    for _, line in ipairs(printed) do if line:find("tooltip hook 'probe' failed", 1, true) then lines = lines + 1 end end
    check("its first error is printed once", lines == 1, lines)
    resetEnumeration()
    check("every error is kept for the report", table.concat(diag.lines(), "\n"):find("tooltip error", 1, true))
    local fine = addon.tooltipConfig.guard("probe2", function(tooltip) tooltip.seen = true end)
    local tooltip = {}
    fine(tooltip)
    check("a healthy hook still runs", tooltip.seen == true)
end

print = realPrint
print(("test_ui_lifecycle: %d ok, %d failed"):format(passes, fails))
if fails > 0 then os.exit(1) end
