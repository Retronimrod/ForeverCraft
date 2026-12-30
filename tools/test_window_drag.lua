-- Dragging the windows of the shared window manager (Layout.lua) with the real handlers of the auction house window,
-- the recipe detail window and the finance auction detail window. The client's StartMoving / StopMovingOrSizing is
-- simulated (cursor offset kept, anchored TOPLEFT to UIParent BOTTOMLEFT, clamped to the screen). Positions are compared
-- in SCREEN coordinates (offset x scale), not as stored anchors. MOCK ONLY - the real feel has to be checked ingame.
-- Usage: lua tools/test_window_drag.lua   (from the repository root)
local C = assert(loadfile("tools/lib_craft_env.lua"))({ screen = { 1920, 1080 } })
local addon, M, B, D, H, mock = C.addon, C.M, C.B, C.D, C.H, C.mock
local W = addon.windows
local fails, passes = 0, 0
local function check(label, ok, detail)
    if ok then passes = passes + 1 else fails = fails + 1; io.write("FAIL " .. label .. " " .. tostring(detail or "") .. "\n") end
end
local realPrint = print
print = function() end
C.fixture({ recipes = 40, professions = 3 })
ForeverCraftShopping = {}
PanelTemplates_SetNumTabs = function() end
PanelTemplates_SetTab = function() end

local screenW, screenH = 1920, 1080
local function setScreen(w, h) screenW, screenH = w, h; mock.setScreen(w, h) end

-- screen position of a frame's top left corner (the mock keeps boxes in the frame's own units)
local function screenOf(frame)
    local box = mock.box(frame)
    local scale = frame:GetScale() or 1
    return box.l * scale, box.t * scale, (box.r - box.l) * scale, (box.t - box.b) * scale
end

-- the simulated client drag --------------------------------------------------------------------------------------------
local cursor = { x = 0, y = 0 }
GetCursorPosition = function() return cursor.x, cursor.y end
local active
local function simulate(frame)
    if frame._simulated then return end
    frame._simulated = true
    function frame:StartMoving()
        local l, t = screenOf(self)
        active = { frame = self, l = l, t = t, cx = cursor.x, cy = cursor.y }
    end
    function frame:StopMovingOrSizing() active = nil end
end
local function moveCursor(dx, dy)
    cursor.x, cursor.y = cursor.x + dx, cursor.y + dy
    if not active then return end
    local frame = active.frame
    local scale = frame:GetScale() or 1
    local _, _, w, h = screenOf(frame)
    local l = math.max(0, math.min(screenW - w, active.l + (cursor.x - active.cx)))
    local t = math.min(screenH, math.max(h, active.t + (cursor.y - active.cy)))
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l / scale, t / scale)
end
local function near(a, b) return math.abs(a - b) <= 0.01 end
local function same(label, frame, l, t)
    local x, y = screenOf(frame)
    check(label, near(x, l) and near(y, t), ("got %.2f/%.2f want %.2f/%.2f"):format(x, y, l, t))
end

-- 1. the auction house window: all resolutions and scales ---------------------------------------------------------------------
local resolutions = { { 1280, 720 }, { 1920, 1080 }, { 2560, 1440 }, { 3440, 1440 }, { 3840, 2160 } }
local scales = { 0.7, 0.8, 0.9, 1.0, 1.1, 1.25, 1.5 }
local perturb -- what happens while the player holds the window

local function dragOnce(id, frame, dx, dy, label, perturbation)
    local l0, t0 = screenOf(frame)
    frame.scripts.OnDragStart(frame)
    check(label .. ": start does not move", select(1, screenOf(frame)) == l0 and select(2, screenOf(frame)) == t0)
    if dx ~= 0 or dy ~= 0 then moveCursor(dx, dy) end
    if perturbation then perturbation() end
    local mid = { screenOf(frame) }
    frame.scripts.OnDragStop(frame)
    local l1, t1 = screenOf(frame)
    check(label .. ": stop keeps the dragged place", near(l1, mid[1]) and near(t1, mid[2]),
        ("mid %.2f/%.2f end %.2f/%.2f"):format(mid[1], mid[2], l1, t1))
    return l0, t0, l1, t1
end

for _, res in ipairs(resolutions) do
    setScreen(res[1], res[2])
    for _, userScale in ipairs(scales) do
        B.show()
        local frame = B.frame
        simulate(frame)
        W.setScale("auctionHouse", userScale)
        W.setDocked("auctionHouse", true)
        W.apply("auctionHouse")
        local tag = ("%dx%d s%.2f"):format(res[1], res[2], userScale)
        local _, _, fw, fh = screenOf(frame)
        -- docked start: no cursor movement, nothing moves, and it becomes free in place
        local l0, t0, l1, t1 = dragOnce("auctionHouse", frame, 0, 0, tag .. " docked, no movement")
        check(tag .. " no movement: same place", near(l0, l1) and near(t0, t1), ("%.2f/%.2f -> %.2f/%.2f"):format(l0, t0, l1, t1))
        check(tag .. " drag frees the window", not W.isDocked("auctionHouse"))
        -- horizontal, vertical, diagonal; several in a row; every move exact (if the screen has room)
        for index, step in ipairs({ { 60, 0 }, { 0, -45 }, { -35, 25 }, { 17, 11 } }) do
            local startL, startT = screenOf(frame)
            local expectL = math.max(0, math.min(screenW - fw, startL + step[1]))
            local expectT = math.min(screenH, math.max(fh, startT + step[2]))
            dragOnce("auctionHouse", frame, step[1], step[2], tag .. " move " .. index)
            same(tag .. " move " .. index .. ": exact", frame, expectL, expectT)
        end
        -- while held: a layout refresh, a profile change, a price update, a resize event and a late apply
        local heldL, heldT
        dragOnce("auctionHouse", frame, 40, -30, tag .. " perturbed", function()
            heldL, heldT = screenOf(frame)
            W.apply("auctionHouse")
            W.applyAll()
            B.layoutShell()
            M.invalidateAll()
            B.request("prices")
            if frame.scripts.OnSizeChanged then frame.scripts.OnSizeChanged(frame) end
            for _, fn in ipairs(addon.profile.listeners) do fn("account") end
            same(tag .. " held: nothing moved the window", frame, heldL, heldT)
        end)
        same(tag .. " perturbed: place kept after release", frame, heldL, heldT)
        -- late callbacks after DragStop never restore an old place
        W.apply("auctionHouse"); W.applyAll(); B.layoutShell(); B.dockPosition = B.dockPosition
        same(tag .. " late apply keeps the place", frame, heldL, heldT)
        -- the window survives close/open, page change, KPI hide/show, detail window
        frame:Hide(); frame:Show()
        same(tag .. " close and reopen", frame, heldL, heldT)
        B.selectPage("mine"); B.selectPage("craft")
        same(tag .. " page change", frame, heldL, heldT)
        D.Show(next(C.recipes))
        same(tag .. " detail opened", frame, heldL, heldT)
        frame:Hide()
        W.resetPosition("auctionHouse")
        W.setScale("auctionHouse", 1)
    end
end

-- 2. edges: dragging against every screen edge is clamped, never past it -----------------------------------------------------------
setScreen(1920, 1080)
B.show()
local frame = B.frame
simulate(frame)
W.setScale("auctionHouse", 1)
W.setPosition("auctionHouse", 500, 900)
W.apply("auctionHouse")
local _, _, fw, fh = screenOf(frame)
for _, edge in ipairs({ { -5000, 0, "left" }, { 5000, 0, "right" }, { 0, 5000, "top" }, { 0, -5000, "bottom" } }) do
    dragOnce("auctionHouse", frame, edge[1], edge[2], "edge " .. edge[3])
    local x, y = screenOf(frame)
    check("edge " .. edge[3] .. ": inside the screen", x >= -0.01 and y <= screenH + 0.01 and x + fw <= screenW + 0.01 and y - fh >= -0.01,
        ("%.1f/%.1f"):format(x, y))
    local savedLeft, savedTop = W.position("auctionHouse")
    check("edge " .. edge[3] .. ": the saved place is the visible place", near(savedLeft, x) and near(savedTop, y))
end

-- 3. freeing with the lock button keeps the place; docking again returns to the dock ---------------------------------------------------
W.resetPosition("auctionHouse")
W.setDocked("auctionHouse", true)
local l0, t0 = screenOf(frame)
W.setDocked("auctionHouse", false)
same("lock button: freeing keeps the window where it is", frame, l0, t0)
check("lock button: saved", W.hasPosition("auctionHouse"))
W.setDocked("auctionHouse", true)
check("docking again drops the free place", not W.hasPosition("auctionHouse"))

-- 4. /reload: the saved place is applied again at the same screen place ------------------------------------------------------------------
W.setScale("auctionHouse", 1.25)
dragOnce("auctionHouse", frame, 120, -80, "before reload")
local rl, rt = screenOf(frame)
frame:Hide()
frame.points = nil
frame:ClearAllPoints()
frame:SetPoint("CENTER")
W.apply("auctionHouse")
same("reload: same screen place at scale 1.25", frame, rl, rt)

-- 5. resize and then drag ---------------------------------------------------------------------------------------------------------------
frame:Show()
frame:SetSize(1000, 640)
dragOnce("auctionHouse", frame, -30, 20, "after resize")
local sx, sy, sw, sh = screenOf(frame)
check("size unchanged by a drag", near(sw, 1000 * 1.25) and near(sh, 640 * 1.25), ("%.1f x %.1f"):format(sw, sh))
check("scale unchanged by a drag", frame:GetScale() == 1.25)

-- 6. the detail window follows the board while docked, and is freed independently ------------------------------------------------------
W.resetPosition("auctionHouse"); W.resetPosition("craftDetail")
W.setScale("auctionHouse", 1); W.setScale("craftDetail", 0.9)
frame:Show()
D.Show(next(C.recipes))
local detail = D.frame or addon.craftDetail.frame or rawget(_G, "ForeverCraftCraftDetailFrame")
if detail then
    simulate(detail)
    local bl, bt = screenOf(frame)
    local dl, dt = screenOf(detail)
    dragOnce("craftDetail", detail, 70, 40, "detail window")
    same("detail drag does not move the board", frame, bl, bt)
    check("detail is free after its drag", not W.isDocked("craftDetail"))
    local el, et = screenOf(detail)
    check("detail moved by the cursor distance", near(el, dl + 70) or el + 0.01 >= dl + 70 - 0.01 or screenW - 520 <= el + 0.01, ("%.1f vs %.1f"):format(el, dl))
    -- board moves, a free detail window does not follow, a docked one would
    dragOnce("auctionHouse", frame, -100, 0, "board with a free detail window")
    same("free detail window stays", detail, el, et)
else
    check("detail frame found", false)
end

-- 7. the movement trace records only when switched on -----------------------------------------------------------------------------------
W.moveTrace.on = false; W.moveTrace.log = {}
dragOnce("auctionHouse", frame, 5, 5, "trace off")
check("trace off: nothing recorded", #W.moveTrace.log == 0)
W.moveTrace.on = true
dragOnce("auctionHouse", frame, 5, 5, "trace on")
check("trace on: start, stop and after are recorded", #W.moveTrace.log >= 3, #W.moveTrace.log)
local report = table.concat((addon.layoutDiag and addon.layoutDiag.lines and select(1, addon.layoutDiag.lines()) or {}), "\n")
W.moveTrace.on = false

print = realPrint
print(("test_window_drag: %d ok, %d failed"):format(passes, fails))
os.exit(fails == 0 and 0 or 1)
