-- Window manager (Layout.lua), profile layer (Profile.lua), module manager (Modules.lua) and tooltip registry
-- (TooltipConfig.lua). Mock only: the fake frames record what the code asks of them; the real behaviour in the
-- client (drag feel, draw order, secure frames in combat) has to be looked at ingame.
-- Usage: lua tools/test_layout.lua   (from the repository root)
local fails = 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

-- client fakes ----------------------------------------------------------------------------------------------------------
local combat = false
InCombatLockdown = function() return combat end
UnitName = function() return "Tester" end
GetRealmName = function() return "Realm" end
UIParent = { GetWidth = function() return 1920 end, GetHeight = function() return 1080 end }
IsShiftKeyDown = function() return false end
IsControlKeyDown = function() return false end
IsAltKeyDown = function() return false end
local tickers = {}
C_Timer = { NewTicker = function(seconds, fn)
    local ticker = { seconds = seconds, fn = fn, cancelled = false }
    function ticker:Cancel() self.cancelled = true end
    tickers[#tickers + 1] = ticker
    return ticker
end, After = function() end }
local function liveTickers() local n = 0 for _, t in ipairs(tickers) do if not t.cancelled then n = n + 1 end end return n end

local function frame(width, height, protected)
    local f = { w = width, h = height, scale = 1, shown = false, hooks = {}, events = {}, points = {}, moving = false,
        scripts = {} }
    function f:GetWidth() return self.w end
    function f:GetHeight() return self.h end
    function f:GetScale() return self.scale end
    function f:SetScale(value) self.scale = value end
    function f:SetSize(w, h) self.w, self.h = w, h end
    function f:SetResizable() end
    function f:SetResizeBounds() end
    function f:StartSizing() self.sizing = true end
    function f:SetNormalTexture() end
    function f:SetHighlightTexture() end
    function f:SetPushedTexture() end
    function f:SetFrameLevel() end
    function f:GetFrameLevel() return 1 end
    function f:IsShown() return self.shown end
    function f:Show() self.shown = true; for _, fn in ipairs(self.hooks.OnShow or {}) do fn(self) end end
    function f:Hide() if self.shown then self.shown = false; for _, fn in ipairs(self.hooks.OnHide or {}) do fn(self) end end end
    function f:HookScript(name, fn) self.hooks[name] = self.hooks[name] or {}; table.insert(self.hooks[name], fn) end
    function f:SetScript(name, fn) self.scripts[name] = fn end
    function f:SetMovable() end
    function f:SetClampedToScreen() end
    function f:RegisterForDrag() end
    function f:IsProtected() return protected or false end
    function f:StartMoving() self.moving = true end
    function f:StopMovingOrSizing() self.moving = false end
    function f:ClearAllPoints() self.points = {} end
    function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function f:GetLeft() local p = self.points[1] if p and p[1] == "TOPLEFT" then return p[4] end end
    function f:GetTop() local p = self.points[1] if p and p[1] == "TOPLEFT" then return p[5] end end
    function f:RegisterEvent(e) self.events[e] = true end
    function f:RegisterUnitEvent(e) self.events[e] = true end
    function f:UnregisterEvent(e) self.events[e] = nil end
    return f
end
CreateFrame = function() return frame(10, 10) end

local addon = { strings = { enUS = {}, deDE = {} } }
addon.GetText = function() return addon.strings.enUS end
ForeverCraftDB = {}
for _, name in ipairs({ "Profile", "Modules", "Layout", "TooltipConfig" }) do
    assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon)
end
local W, M, T, P = addon.windows, addon.modules, addon.tooltipConfig, addon.profile

-- pure helpers ------------------------------------------------------------------------------------------------------------
check("scale: step rounding", W.clampScale(1.03), 1.05)
check("scale: lower limit", W.clampScale(0.2), 0.7)
check("scale: upper limit", W.clampScale(9), 1.5)
check("scale: garbage is nil", W.clampScale("x"), nil)
check("scale: default stays 1", W.clampScale(1), 1)
local left, top = W.clampPoint(-50, 5000, 400, 300, 1920, 1080)
check("clamp: left edge", left, 0)
check("clamp: top edge", top, 1080)
left, top = W.clampPoint(1900, 10, 400, 300, 1920, 1080)
check("clamp: right edge keeps the window inside", left, 1520)
check("clamp: bottom keeps the window inside", top, 300)
left = W.clampPoint(10, 500, 3000, 300, 1920, 1080)
check("clamp: a window larger than the screen sits at the edge", left, 0)

-- profile layer -----------------------------------------------------------------------------------------------------------
check("profile: account by default", P.mode(), "account")
W.setPosition("ledger", 100, 900)
check("profile: position stored in the account profile", ForeverCraftDB.profiles.account.layout.windows.ledger.left, 100)
P.setMode("character")
check("profile: character mode", P.mode(), "character")
check("profile: the character profile starts as a copy", W.position("ledger"), 100)
W.setPosition("ledger", 300, 800)
check("profile: character change does not touch the account profile",
    ForeverCraftDB.profiles.account.layout.windows.ledger.left, 100)
P.setMode("account")
check("profile: back to the account layout", W.position("ledger"), 100)

-- registered windows ------------------------------------------------------------------------------------------------------------
local f = frame(960, 580)
W.attach("ledger", f)
f:Show()
check("attach: saved position applied (top left, clamped)", f.points[1][4] == 100 and f.points[1][5] == 900, true)
check("attach: default scale 1", f.scale, 1)
W.setScale("ledger", 1.2)
check("scale: applied at once", f.scale, 1.2)
check("scale: remembered", W.ownScale("ledger"), 1.2)
W.setGlobalScale(0.8)
check("scale: a window of its own scale ignores the global one", f.scale, 1.2)
check("scale: another window follows the global scale", W.userScale("settings"), 0.8)
W.setGlobalScale(1)
W.resetScale("ledger")
check("scale: reset", f.scale, 1)

-- dragging, lock, save
f.scripts.OnDragStart(f)
check("drag: starts moving", f.moving, true)
f.points = { { "TOPLEFT", UIParent, "BOTTOMLEFT", 640, 700 } }
f.scripts.OnDragStop(f)
check("drag: stops", f.moving, false)
check("drag: position saved", W.position("ledger"), 640)
W.setLocked(true)
f.scripts.OnDragStart(f)
check("lock: no drag while locked", f.moving, false)
W.setLocked(false)

-- screen change: a window that no longer fits is pulled back
UIParent.GetWidth = function() return 800 end
W.applyAll()
-- automatic fit: the window is shown smaller and ends inside the screen; the chosen scale stays 1
check("resolution: pulled back inside", (f.points[1][4] + 960) * f.scale <= 800.5, true)
UIParent.GetWidth = function() return 1920 end
W.applyAll()

-- the close of the player vs. a close by the window itself
f:Hide()
check("state: closed by the player", W.state("ledger"), "closed")
W.newContext("ledger")
f:Show()
W.hideQuietly("ledger")
check("hideQuietly: not the player's close", W.mayAutoOpen("ledger"), true)
f:Show()
f:Hide()
check("a window the player closed does not open by itself", W.mayAutoOpen("ledger"), false)
W.newContext("ledger")
check("a new context forgets that close", W.mayAutoOpen("ledger"), true)

-- docking
local panel = frame(300, 200)
local docked = true
W.attach("planCompanion", panel, { onPlace = function() end, onDock = function(d) docked = d end })
check("dock: docked by default", W.isDocked("planCompanion"), true)
check("dock: a window that follows nothing cannot be docked", W.isDockable("ledger"), false)
panel.points = { { "TOPLEFT", UIParent, "BOTTOMLEFT", 500, 600 } }
panel.scripts.OnDragStart(panel)
panel.scripts.OnDragStop(panel)
check("dock: dragging frees it", W.isDocked("planCompanion"), false)
check("dock: the free position is kept", W.position("planCompanion"), 500)
W.setDocked("planCompanion", true)
check("dock: docking again drops the free position", W.hasPosition("planCompanion"), false)
check("dock: docked", W.isDocked("planCompanion"), true)
W.setPosition("planCompanion", 10, 900)
W.redockAll()
check("dock: redockAll", W.isDocked("planCompanion"), true)

-- combat: protected frames wait
local secure = frame(300, 200, true)
W.attach("miniGuide", secure, { customDrag = true, onPlace = function() end })
W.setScale("miniGuide", 1.3)
combat = true
W.setScale("miniGuide", 1.1)
check("combat: a protected frame is not scaled", secure.scale, 1.3)
combat = false

-- resets
W.setPosition("ledger", 50, 500)
W.setScale("ledger", 1.3)
W.resetLayout()
check("resetLayout: positions", W.hasPosition("ledger"), false)
check("resetLayout: scales", W.ownScale("ledger"), nil)

-- legacy import never overwrites
W.importLegacy("offers", 33, 444)
W.importLegacy("offers", 99, 999)
check("legacy: first import wins", W.position("offers"), 33)

-- modules -----------------------------------------------------------------------------------------------------------------------
M.init()
check("modules: everything on by default", M.enabled("guides") and M.enabled("bank") and M.enabled("tooltips"), true)
check("modules: the shared recipe service runs for its users", M.enabled("recipes"), true)
local events = frame(1, 1)
M.listen("finance", events, { "PLAYER_MONEY", { "UNIT_SPELLCAST_SUCCEEDED", "player" } })
local ticker = M.ticker("finance", 1800, function() end)
check("listen: registered while the module runs", events.events.PLAYER_MONEY, true)
check("ticker: running", ticker.handle ~= nil and not ticker.handle.cancelled, true)
local started, stopped = 0, 0
M.hooks("finance", function() started = started + 1 end, function() stopped = stopped + 1 end)
local live = liveTickers()
M.set("finance", false)
check("off: events unregistered", next(events.events), nil)
check("off: timer cancelled", ticker.handle, nil)
check("off: stop hook ran once", stopped, 1)
check("off: the module is not running", M.enabled("finance"), false)
M.set("finance", false)
check("off twice: the stop hook does not run again", stopped, 1)
M.set("finance", true)
check("on: events registered again", events.events.PLAYER_MONEY and events.events.UNIT_SPELLCAST_SUCCEEDED, true)
check("on: one new timer, none doubled", liveTickers(), live)
check("on: start hook ran once", started, 1)
M.set("finance", true)
check("on twice: no second start", started, 1)

-- dependencies
check("deps: dependents of price sources", #M.dependents("prices") >= 3, true)
local hasEconomy = false
for _, id in ipairs(M.dependents("prices")) do if id == "economy" then hasEconomy = true end end
check("deps: economy depends on prices", hasEconomy, true)
M.set("prices", false)
check("deps: switching prices off switches its dependents off", M.enabled("economy") or M.enabled("finance"), false)
check("deps: unrelated modules stay on", M.enabled("fishing"), true)
check("deps: switching economy on switches prices on", (function() M.set("economy", true); return M.enabled("prices") end)(), true)
M.resetDefaults()
-- service: switched on only while something needs it
for _, id in ipairs({ "guides", "shopping", "offers", "auctionhouse" }) do M.set(id, false) end
check("service: recipes idle when no module needs them", M.enabled("recipes"), false)
M.set("guides", true)
check("service: recipes run again", M.enabled("recipes"), true)
M.resetDefaults()

-- minimal selection
M.setAll(false)
local running = 0
for _, id in ipairs(M.ids()) do if M.kind(id) == "feature" and M.enabled(id) then running = running + 1 end end
check("minimal: no feature runs", running, 0)
check("minimal: the core stays", M.enabled("core"), true)
M.resetDefaults()

-- windows of a switched-off module
local fishing = frame(312, 287)
W.attach("fishingLog", fishing)
fishing:Show()
M.set("fishing", false)
check("module off: its window closes", fishing:IsShown(), false)
check("module off: the window is unavailable", W.state("fishingLog"), "unavailable")
check("module off: no auto-open", W.mayAutoOpen("fishingLog"), false)
M.set("fishing", true)
check("module on: the window may open by itself again", W.mayAutoOpen("fishingLog"), true)

-- tooltips ----------------------------------------------------------------------------------------------------------------------
check("tooltips: everything on by default", T.on("vendor") and T.on("stock") and T.on("gear"), true)
T.setSingle("vendor", false)
check("tooltips: a single switch", T.on("vendor"), false)
check("tooltips: the others stay", T.on("auction"), true)
T.setCategory("prices", false)
check("tooltips: category off hides its infos", T.on("auction"), false)
check("tooltips: category off keeps the single switch", T.single("auction"), true)
T.setCategory("prices", true)
check("tooltips: category on restores them", T.on("auction"), true)
check("tooltips: the single switch survived the round trip", T.on("vendor"), false)
T.setMaster(false)
check("tooltips: master off blocks everything", T.blockOn(), false)
T.setMaster(true)
M.set("economy", false)
check("tooltips: module off hides its lines", T.on("auction"), false)
check("tooltips: blockedBy says why", T.blockedBy("auction"), "module")
M.set("economy", true)
ForeverCraftDB.economyTooltip = false
check("tooltips: the old economy switch still counts", T.on("auction"), false)
ForeverCraftDB.economyTooltip = nil
T.resetDefaults()
check("tooltips: defaults restored", T.on("vendor"), true)
check("tooltips: detail breakdown off by default for 'always'", T.detailShown(), false)

-- tooltip lines: no heading when nothing is shown ---------------------------------------------------------------------------------
addon.GetText = function() return addon.strings.enUS end
addon.strings.enUS.economyHeading = "ForeverCraft"
addon.strings.enUS.economyVendor = "Vendor"
GetMoneyString = function(copper) return tostring(copper) end
C_Item = { GetItemIconByID = function() return nil end }
TooltipDataProcessor = nil
assert(loadfile("ForeverCraft/EconomyTooltip.lua"))("ForeverCraft", addon)
local drawn = {}
local tooltip = { AddLine = function(_, text) drawn[#drawn + 1] = text end,
    AddDoubleLine = function(_, left2, right2) drawn[#drawn + 1] = left2 .. "|" .. right2 end }
addon.EmitTooltipLines(tooltip, "economyHeading", {})
check("lines: nothing to show adds nothing (no heading, no blank line)", #drawn, 0)
local lines = addon.BuildEconomyLines({ vendorGross = 5 }, function(id) return id == "vendor" end, { show = false })
addon.EmitTooltipLines(tooltip, "economyHeading", lines)
check("lines: blank, heading, one line", #drawn, 3)
drawn = {}
T.setHeading(false)
addon.EmitTooltipLines(tooltip, "economyHeading", lines)
check("lines: heading can be left out", #drawn, 2)
T.setHeading(true)
lines = addon.BuildEconomyLines({ vendorGross = 5, auctionGross = 9 }, function() return false end, { show = false })
check("lines: every information off gives no line", #lines, 0)


-- layout edit mode ------------------------------------------------------------------------------------------------------------------
-- stubs are plain frames: nothing of the real windows runs, open windows are put away and come back
do
    local created = {}
    local function loose(base)
        return setmetatable(base, { __index = function(_, key)
            if not key:match("^%u") and key ~= "title" then return nil end
            return function() end
        end })
    end
    CreateFrame = function(_, _, _, template)
        local f2 = frame(100, 80)
        local mt = { __index = function(_, key)
            if not key:match("^%u") then return nil end   -- fields are nil, methods are no-ops
            return function(_, ...) if key == "CreateFontString" or key == "CreateTexture" then return loose({}) end end
        end }
        created[#created + 1] = f2
        return setmetatable(f2, mt)
    end
    addon.ui = { button = function() return loose(frame(50, 20)) end }
    UIErrorsFrame = { AddMessage = function() end }
    assert(loadfile("ForeverCraft/LayoutEdit.lua"))("ForeverCraft", addon)
    local E = addon.layoutEdit
    local real = frame(300, 200)
    W.attach("gearEditor", real)
    real:Show()
    local ranAction = false
    real.OnClick = function() ranAction = true end
    local before = #created
    E.start()
    check("edit: active", E.isActive(), true)
    check("edit: an open window is put away", real:IsShown(), false)
    check("edit: the put-away is not the player's close", W.mayAutoOpen("gearEditor"), true)
    check("edit: stubs were made", #created > before, true)
    check("edit: nothing of the real window ran", ranAction, false)
    W.setPosition("gearEditor", 200, 700)
    E.stop(false)
    check("edit: not active after saving", E.isActive(), false)
    check("edit: the window comes back", real:IsShown(), true)
    check("edit: the saved position holds", W.position("gearEditor"), 200)
    -- cancel restores the layout of the start
    E.start()
    W.setPosition("gearEditor", 900, 300)
    W.setScale("gearEditor", 1.4)
    E.stop(true)
    check("edit: cancel restores the position", W.position("gearEditor"), 200)
    check("edit: cancel restores the scale", W.ownScale("gearEditor"), nil)
    -- no layout mode in combat
    combat = true
    E.start()
    check("edit: not in combat", E.isActive(), false)
    combat = false
    -- combat starting during editing ends it
    E.start()
    check("edit: started again", E.isActive(), true)
    E.stop(false)
end

print(fails == 0 and "ALL OK" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
