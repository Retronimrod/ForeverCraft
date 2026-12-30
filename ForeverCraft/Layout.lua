local _, addon = ...

-- Central window management (addon.windows): one registry for every standalone ForeverCraft window.
--   * position (per profile), clamped to the screen, kept across close / reload / restart / character change
--   * docked or free (only windows that really follow another window can be docked)
--   * scale per window (70-150 %, step 5 %) on top of a global scale
--   * size per window where the content follows the frame (resize grip), saved as the player's wish
--   * automatic fit: a window that does not fit the screen is shown smaller; the saved scale and size stay
-- All geometry is in UI units, never in physical pixels: a frame's size in its own units, its position and the
-- screen in UIParent units; the factor between the two is the frame's scale (every window is a child of UIParent).
--   * "manually closed" state so a companion window does not reopen on every data update
--   * layout edit mode with preview stubs (never the real windows, never a secure or action call)
-- Only ForeverCraft's own frames are touched; protected Blizzard frames are never moved or scaled here.
-- The store is the "layout" section of the active profile (Profile.lua).

local W = {}
addon.windows = W

W.SCALE_MIN, W.SCALE_MAX, W.SCALE_STEP = 0.70, 1.50, 0.05
-- the automatic fit may go below the smallest selectable scale, but not below a readable size
W.FIT_MIN, W.SCREEN_MARGIN = 0.40, 16

-- Declared at load time so the settings list shows every window, also those never opened this session.
-- width/height: size of the preview stub when the real frame does not exist yet.
-- module: module id (Modules.lua); a window of a disabled module is "unavailable".
-- dockable: follows another window while docked.   autoKey: ForeverCraftDB key of its "open automatically" option.
W.DECLARED = {
    { id = "ledger", title = "winLedger", module = "bank", width = 960, height = 580, extraHeight = 32,
        resize = { 850, 540, 1800, 1100 } },
    { id = "shopping", title = "winShopping", module = "shopping", width = 520, height = 560,
        resize = { 600, 380, 1100, 900 } },
    { id = "sideShopping", title = "winSideShopping", modules = { "merchant", "auction" }, dockable = true,
        autoKey = "merchantList", width = 340, height = 430 },
    { id = "planCompanion", title = "winPlanCompanion", module = "planner", dockable = true,
        autoKey = "planCompanion", autoOwn = true, width = 300, height = 220 },
    { id = "miniGuide", title = "winMiniGuide", module = "guides", width = 300, height = 200 },
    { id = "castbox", title = "winCastbox", module = "castbox", width = 340, height = 164 },
    { id = "offers", title = "winOffers", module = "offers", width = 940, height = 600 },
    { id = "offerRecipes", title = "winOfferRecipes", module = "offers", width = 560, height = 600,
        resize = { 500, 400, 900, 1000 } },
    { id = "gearEditor", title = "winGearEditor", module = "gear", width = 560, height = 540 },
    { id = "fishingLog", title = "winFishingLog", module = "fishing", autoKey = "fishingAutoOpen",
        width = 312, height = 287 },
    { id = "craftLog", title = "winCraftLog", width = 600, height = 440, resize = { 420, 300, 1100, 900 } },
    { id = "settings", title = "winSettings", width = 900, height = 620, resize = { 720, 440, 1300, 950 } },
    { id = "intro", title = "winIntro", width = 600, height = 470 },
    { id = "auctionDetail", title = "winAuctionDetail", module = "finance", dockable = true, width = 420, height = 540,
        resize = { 360, 380, 700, 1000 } },
    { id = "auctionHouse", title = "winAuctionHouse", module = "auctionhouse", dockable = true, width = 900,
        height = 600, resize = { 640, 420, 1500, 1000 } },
    { id = "craftDetail", title = "winCraftDetail", module = "auctionhouse", dockable = true, width = 520, height = 600,
        resize = { 440, 400, 800, 1000 } },
    { id = "auctionDiag", title = "winAuctionDiag", width = 640, height = 520, resize = { 520, 360, 1100, 900 } },
}

local byId, order = {}, {}
for _, declaration in ipairs(W.DECLARED) do
    byId[declaration.id] = { id = declaration.id, def = declaration }
    order[#order + 1] = declaration.id
end

function W.ids() return order end
function W.entry(id) return byId[id] end
function W.def(id) return byId[id] and byId[id].def end

-- Texts: the active language, English where a catalog has no entry yet (LayoutLocales.lua).
function W.text(key, ...)
    local L = addon.GetText and addon.GetText() or {}
    local fallback = addon.strings and addon.strings.enUS or {}
    local value = L[key] or fallback[key] or key
    if select("#", ...) > 0 then return value:format(...) end
    return value
end

-- Pure helpers ----------------------------------------------------------------------------------------------------

-- Scale rounded to the step and held inside the limits. nil / garbage gives nil (= default).
function W.clampScale(value)
    value = tonumber(value)
    if not value or value ~= value then return nil end
    local steps = math.floor(value / W.SCALE_STEP + 0.5)
    value = steps * W.SCALE_STEP
    return math.min(W.SCALE_MAX, math.max(W.SCALE_MIN, math.floor(value * 100 + 0.5) / 100))
end

-- A top-left corner (in UIParent units) that keeps a window of the given scaled size inside the screen. A window
-- larger than the screen sits at the top-left edge. A small strip stays reachable.
function W.clampPoint(left, top, width, height, screenWidth, screenHeight)
    left, top = tonumber(left), tonumber(top)
    if not left or not top then return nil end
    local maxLeft = math.max(0, screenWidth - width)
    left = math.min(maxLeft, math.max(0, left))
    local minTop = math.min(screenHeight, height)
    top = math.min(screenHeight, math.max(minTop, top))
    return left, top
end

-- The largest scale at which a window of this size is still completely on the screen (nil when unknown).
function W.fitScale(width, height, screenWidth, screenHeight)
    width, height = tonumber(width), tonumber(height)
    if not width or not height or width <= 0 or height <= 0 then return nil end
    local fit = math.min((screenWidth - W.SCREEN_MARGIN) / width, (screenHeight - W.SCREEN_MARGIN) / height)
    return math.max(W.FIT_MIN, math.floor(fit * 100) / 100)
end

-- The size a window gets: the player's wish inside the window's limits and, if possible, inside the screen at this
-- scale. Below the minimum it does not shrink; the automatic fit takes over from there.
function W.fitSize(width, height, limits, scale, screenWidth, screenHeight, extraHeight)
    local minWidth, minHeight, maxWidth, maxHeight = limits[1], limits[2], limits[3], limits[4]
    local roomWidth = (screenWidth - W.SCREEN_MARGIN) / scale
    local roomHeight = (screenHeight - W.SCREEN_MARGIN) / scale - (extraHeight or 0)
    width = math.max(minWidth, math.min(width, maxWidth, roomWidth))
    height = math.max(minHeight, math.min(height, maxHeight, roomHeight))
    return math.floor(width + 0.5), math.floor(height + 0.5)
end

-- Store ------------------------------------------------------------------------------------------------------------

local function db()
    ForeverCraftDB = type(ForeverCraftDB) == "table" and ForeverCraftDB or {}
    return ForeverCraftDB
end

-- The layout section of the active profile (Profile.lua): { windows = {id = {left, top, scale, free}}, scale, locked }.
function W.profile()
    local layout = addon.profile.section("layout")
    layout.windows = layout.windows or {}
    return layout
end

function W.profileMode() return addon.profile.mode() end

function W.setProfileMode(mode)
    addon.profile.setMode(mode)
end

function W.copy(value) return addon.profile.copy(value) end

local function record(id, create)
    local windows = W.profile().windows
    if not windows[id] and create then windows[id] = {} end
    return windows[id]
end

function W.isLocked() return W.profile().locked == true end
function W.setLocked(value) W.profile().locked = value and true or false end

function W.globalScale() return W.clampScale(W.profile().scale) or 1 end
function W.setGlobalScale(value)
    W.profile().scale = W.clampScale(value) or 1
    W.applyAll()
end

-- The scale the player chose for the window alone (nil = follows the global scale).
function W.ownScale(id)
    local data = record(id)
    return data and W.clampScale(data.scale) or nil
end

-- What is applied to the frame: the window's own scale, else the global one.
function W.userScale(id) return W.ownScale(id) or W.globalScale() end

function W.setScale(id, value)
    local data = record(id, true)
    data.scale = W.clampScale(value)
    W.apply(id)
end

function W.position(id)
    local data = record(id)
    if data and data.left and data.top then return data.left, data.top end
end

function W.hasPosition(id) return W.position(id) ~= nil end

function W.setPosition(id, left, top)
    local data = record(id, true)
    data.left, data.top = left, top
    if W.isDockable(id) then data.free = true end
end

-- One-time import of a position kept by the window itself before this system existed (never overwrites).
function W.importLegacy(id, left, top, scale)
    local data = record(id, true)
    if not data.left and left and top then
        data.left, data.top = left, top
        if W.isDockable(id) then data.free = true end
    end
    if not data.scale and scale then data.scale = W.clampScale(scale) end
end

function W.autoFit() return W.profile().autoFit ~= false end
function W.setAutoFit(value)
    W.profile().autoFit = value and true or false
    W.applyAll()
end

function W.isResizable(id) return byId[id] ~= nil and byId[id].def.resize ~= nil end

-- The size the player dragged the window to (nil = the window's own size).
function W.savedSize(id)
    local data = record(id)
    if data and data.width and data.height then return data.width, data.height end
end

function W.setSize(id, width, height)
    local def = byId[id] and byId[id].def
    if not def or not def.resize then return end
    local data = record(id, true)
    data.width = math.floor(math.max(def.resize[1], math.min(def.resize[3], width)) + 0.5)
    data.height = math.floor(math.max(def.resize[2], math.min(def.resize[4], height)) + 0.5)
end

-- Docked / free -----------------------------------------------------------------------------------------------------

function W.isDockable(id) return byId[id] and byId[id].def.dockable == true end

-- A dockable window is docked until the player moves it or frees it.
function W.isDocked(id)
    if not W.isDockable(id) then return false end
    local data = record(id)
    return not (data and data.free)
end

function W.setDocked(id, docked)
    if not W.isDockable(id) then return end
    local data = record(id, true)
    data.free = not docked or nil
    if docked then
        data.left, data.top = nil, nil
    else
        -- freeing a window keeps it where it is; without this it would be placed by its (docked) default
        local frame = byId[id].frame
        if frame and frame.IsShown and frame:IsShown() then W.saveFrame(id) end
    end
    W.apply(id)
    local entry = byId[id]
    if entry.onDock then entry.onDock(docked) end
end

-- Visibility states ---------------------------------------------------------------------------------------------------
-- Runtime only (not saved): "closed" is the player's own close, "hidden" a temporary hide by another window.
-- Together with the module switch this gives the states: auto-open / manual / manually closed / hidden / unavailable.

-- A window needs its module (def.module), or any one of several (def.modules).
function W.moduleAvailable(id)
    local def = byId[id] and byId[id].def
    if not def or not addon.modules then return true end
    if def.modules then
        for _, module in ipairs(def.modules) do
            if addon.modules.enabled(module) then return true end
        end
        return false
    end
    if not def.module then return true end
    return addon.modules.enabled(def.module)
end

-- After a module was switched: windows whose module is gone close (not counted as the player's close).
function W.enforce()
    for _, id in ipairs(order) do
        if not W.moduleAvailable(id) then W.hideQuietly(id) end
    end
end

function W.state(id)
    local entry = byId[id]
    if not entry then return "unavailable" end
    if not W.moduleAvailable(id) then return "unavailable" end
    local frame = entry.frame
    if frame and frame:IsShown() then return entry.opened or "manual" end
    if entry.userClosed then return "closed" end
    if entry.tempHidden then return "hidden" end
    return "closed"
end

-- May the window open by itself (data update, merchant, auction house, ...)? Never after the player closed it.
function W.mayAutoOpen(id)
    local entry = byId[id]
    if not entry or not W.moduleAvailable(id) then return false end
    local def = entry.def
    if def.autoKey and db()[def.autoKey] == false then return false end
    return not entry.userClosed
end

-- A new context starts (merchant opened again, profession window reopened): the close of the last one is forgotten.
function W.newContext(id)
    local entry = byId[id]
    if entry then entry.userClosed = nil end
end

function W.markOpened(id, how)
    local entry = byId[id]
    if not entry then return end
    entry.opened = how or "manual"
    if how ~= "auto" then entry.userClosed = nil end
end

-- The window closes itself on purpose (module off, edit mode, another window takes its place): not the player's close.
function W.hideQuietly(id, reason)
    local entry = byId[id]
    if not entry or not entry.frame or not entry.frame:IsShown() then return end
    entry.quiet = true
    entry.frame:Hide()
    entry.quiet = nil
    entry.tempHidden = reason == "temp" or nil
end

-- Frame binding ---------------------------------------------------------------------------------------------

local function screenSize()
    return UIParent:GetWidth(), UIParent:GetHeight()
end

local pending = {}  -- applies that wait for the end of combat (protected frames)

-- Movement trace (off by default, switched by /fcmove): the last events of drags and placements, for the layout report.
-- Costs one table lookup per event while off; nothing is recorded per frame.
W.moveTrace = { on = false, log = {} }
local function geometry(frame)
    if not frame or not frame.GetLeft or not frame:GetLeft() then return "?" end
    local scale = frame.GetEffectiveScale and frame:GetEffectiveScale() or 1
    return ("left %.1f top %.1f (screen %.1f/%.1f) size %.0fx%.0f scale %.3f"):format(frame:GetLeft(), frame:GetTop(),
        frame:GetLeft() * scale, frame:GetTop() * scale, frame:GetWidth() or 0, frame:GetHeight() or 0,
        frame.GetScale and frame:GetScale() or 1)
end
local function trace(entry, what)
    local t = W.moveTrace
    if not t.on then return end
    local x, y = 0, 0
    if GetCursorPosition then x, y = GetCursorPosition() end
    local log = t.log
    log[#log + 1] = ("%s %s %s docked=%s cursor %.1f/%.1f UIParent scale %.3f"):format(entry.id, what,
        geometry(entry.frame), tostring(W.isDocked(entry.id)), x or 0, y or 0,
        UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1)
    if #log > 40 then table.remove(log, 1) end
end

local function blocked(frame)
    return InCombatLockdown and InCombatLockdown() and frame.IsProtected and frame:IsProtected()
end

-- The scale that is really applied: the player's choice, made smaller while the window would not fit the screen.
-- Nothing is stored, so the chosen scale returns as soon as the screen has room again.
function W.effectiveScale(id, frame)
    local scale = W.userScale(id)
    local entry = byId[id]
    frame = frame or entry and entry.frame
    if not frame or not W.autoFit() then return scale end
    local screenWidth, screenHeight = screenSize()
    local height = frame:GetHeight() or 0
    if height > 0 then height = height + (entry and entry.def.extraHeight or 0) end
    local fit = W.fitScale(frame:GetWidth(), height, screenWidth, screenHeight)
    return fit and math.min(scale, fit) or scale
end

-- The saved size of a resizable window, limited for the current screen. Without a saved size the window keeps what
-- its own code gave it.
local function applySize(entry)
    local limits, frame = entry.def.resize, entry.frame
    if not limits or entry.dragging or entry.sizing then return end
    local width, height = W.savedSize(entry.id)
    if not width then return end
    local screenWidth, screenHeight = screenSize()
    width, height = W.fitSize(width, height, limits, W.userScale(entry.id), screenWidth, screenHeight,
        entry.def.extraHeight)
    if math.abs((frame:GetWidth() or 0) - width) > 0.5 or math.abs((frame:GetHeight() or 0) - height) > 0.5 then
        frame:SetSize(width, height)
    end
end

-- Puts the frame where the profile says (clamped), at the profile's scale. A window without a saved position or
-- docked keeps whatever its own code placed (docked windows follow their parent).
function W.apply(id)
    local entry = byId[id]
    local frame = entry and entry.frame
    if not frame then return end
    if blocked(frame) then pending[id] = true return end
    -- the player holds the window: nothing may put it anywhere else (a late callback, a profile change, a data update).
    -- A drag whose mouse button is long released (OnDragStop never came) is ended here, never held for ever.
    if entry.dragging then
        if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") and W.finishDrag then
            W.finishDrag(entry, "stale")
        else
            entry.applyAfterDrag = true
            trace(entry, "apply skipped while dragging")
            return
        end
    end
    applySize(entry)
    local scale = W.effectiveScale(id)
    if not entry.def.keepScale then
        if entry.onScale then entry.onScale(scale) else frame:SetScale(scale) end
    end
    if W.isDocked(id) then
        if entry.onPlace then entry.onPlace(nil, nil) end
        return
    end
    local left, top = W.position(id)
    if not left then
        if entry.onPlace then entry.onPlace(nil, nil) end
        return
    end
    local frameScale = frame:GetScale() or 1
    local width, height = (frame:GetWidth() or 0) * frameScale, (frame:GetHeight() or 0) * frameScale
    local screenWidth, screenHeight = screenSize()
    left, top = W.clampPoint(left, top, width, height, screenWidth, screenHeight)
    if entry.onPlace then
        entry.onPlace(left, top)
    else
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / frameScale, top / frameScale)
    end
end

function W.applyAll()
    for _, id in ipairs(order) do W.apply(id) end
end
addon.profile.onChange(function() W.applyAll() end)

-- Remembers the position the frame has now (after a drag). Positions are kept in UIParent units.
function W.saveFrame(id)
    local entry = byId[id]
    local frame = entry and entry.frame
    if not frame or not frame:GetLeft() then return end
    local scale = frame:GetScale() or 1
    local left, top = frame:GetLeft() * scale, frame:GetTop() * scale
    local screenWidth, screenHeight = screenSize()
    left, top = W.clampPoint(left, top, (frame:GetWidth() or 0) * scale, (frame:GetHeight() or 0) * scale,
        screenWidth, screenHeight)
    if left then W.setPosition(id, left, top) end
end

local function notice(key)
    local L, fallback = addon.GetText and addon.GetText() or {}, addon.strings and addon.strings.enUS or {}
    local message = L[key] or fallback[key]
    if message and UIErrorsFrame and UIErrorsFrame.AddMessage then
        UIErrorsFrame:AddMessage(message, 1, 0.82, 0)
    end
end

-- The grip at the bottom right corner of a resizable window. Sizing is the client's own (StartSizing); only the
-- result is stored, once, when the mouse is released.
local function addGrip(entry)
    local frame, limits = entry.frame, entry.def.resize
    if not limits or not frame.SetResizable or not CreateFrame then return end
    frame:SetResizable(true)
    local grip = CreateFrame("Button", nil, frame)
    entry.grip = grip
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", -1, 1)
    grip:SetFrameLevel((frame.GetFrameLevel and frame:GetFrameLevel() or 1) + 30)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    local function stop()
        if not entry.sizing then return end
        entry.sizing = nil
        frame:StopMovingOrSizing()
        -- a plain click changes nothing; an unchanged, screen-limited size must not replace the wish
        local width, height = frame:GetWidth(), frame:GetHeight()
        if math.abs(width - entry.startWidth) > 0.5 or math.abs(height - entry.startHeight) > 0.5 then
            W.setSize(entry.id, width, height)
            W.saveFrame(entry.id)
            W.apply(entry.id)
        end
    end
    entry.stopSizing = stop
    grip:SetScript("OnMouseDown", function()
        if W.isLocked() or blocked(frame) then return end
        local screenWidth, screenHeight = screenSize()
        local scale = frame:GetScale() or 1
        if frame.SetResizeBounds then
            frame:SetResizeBounds(limits[1], limits[2],
                math.max(limits[1], math.min(limits[3], screenWidth / scale)),
                math.max(limits[2], math.min(limits[4], screenHeight / scale)))
        end
        entry.startWidth, entry.startHeight = frame:GetWidth(), frame:GetHeight()
        entry.sizing = true
        frame:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", stop)
end

-- The end of a drag (mouse released, or found stale): the place is kept, a dock is left, a late apply runs.
function W.finishDrag(entry, how)
    local frame = entry.frame
    if not entry.dragging then return end
    -- the client's own move is stopped unless the release already did it (OnDragStop)
    if how ~= "stop" and frame then pcall(frame.StopMovingOrSizing, frame) end
    entry.dragging = nil
    W.saveFrame(entry.id)
    trace(entry, "drag " .. how)
    if entry.onDock and not W.isDocked(entry.id) then entry.onDock(false) end
    if entry.applyAfterDrag then
        entry.applyAfterDrag = nil
        W.apply(entry.id)
    end
    trace(entry, "after drag")
end

-- Ends every drag and resize that is in progress (combat begins, emergency reset): the client's own move or size is
-- stopped, the state flags are cleared and nothing stays "held". Only ForeverCraft's own frames; a refusal of the
-- client
-- (protected frame in combat) is caught. -> number of interactions that were ended
function W.endInteractions()
    local ended = 0
    for _, id in ipairs(order) do
        local entry = byId[id]
        if entry and entry.sizing and entry.stopSizing then
            pcall(entry.stopSizing)
            entry.sizing = nil
            ended = ended + 1
        end
        if entry and entry.dragging then
            local frame = entry.frame
            if frame and not blocked(frame) then W.finishDrag(entry, "ended") else entry.dragging = nil end
            ended = ended + 1
        end
    end
    return ended
end

-- Applies that waited for the end of combat are dropped (emergency reset); the windows keep what they show now.
function W.discardPending()
    local count = 0
    for id in pairs(pending) do pending[id] = nil; count = count + 1 end
    return count
end

-- What is in progress now, for the interaction diagnosis.
function W.interactionState()
    local list = {}
    for _, id in ipairs(order) do
        local entry = byId[id]
        if entry and (entry.dragging or entry.sizing or pending[id]) then
            list[#list + 1] = ("%s:%s%s%s"):format(id, entry.dragging and "dragging " or "",
                entry.sizing and "sizing " or "", pending[id] and "pending" or "")
        end
    end
    return list
end

-- Binds a created frame to its registration: drag by the frame itself, save, scale, clamp, closed-by-player.
-- opts.customDrag: the window has its own drag code and calls W.setPosition itself.
-- opts.onPlace(left, top): the window places itself (left/top nil = its own default or its dock).
-- opts.onScale(scale): the window applies the scale itself (e.g. a docked window that follows its parent's scale).
-- opts.onDock(docked): called when the player docks or frees the window.
function W.attach(id, frame, opts)
    local entry = byId[id]
    if not entry then
        entry = { id = id, def = { id = id, title = id } }
        byId[id] = entry
        order[#order + 1] = id
    end
    opts = opts or {}
    entry.frame = frame
    entry.onPlace, entry.onScale, entry.onDock = opts.onPlace, opts.onScale, opts.onDock
    entry.baseWidth, entry.baseHeight = frame:GetWidth(), frame:GetHeight()
    if not opts.customDrag then
        frame:SetMovable(true)
        frame:SetClampedToScreen(true)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", function(self)
            if W.isLocked() or blocked(self) then return end
            if W.isDocked(id) then notice("winDetached") end
            trace(entry, "drag start")
            entry.dragging = true
            self:StartMoving()
        end)
        frame:SetScript("OnDragStop", function(self)
            pcall(self.StopMovingOrSizing, self)
            if not entry.dragging then return end
            W.finishDrag(entry, "stop")
        end)
    end
    frame:HookScript("OnShow", function()
        if addon.clickDiag then addon.clickDiag.note("show", id) end
        W.apply(id)
    end)
    frame:HookScript("OnHide", function()
        if addon.clickDiag then addon.clickDiag.note("hide", id) end
        if entry.stopSizing then entry.stopSizing() end
        if entry.dragging then
            pcall(frame.StopMovingOrSizing, frame)
            entry.dragging = nil
            entry.applyAfterDrag = nil
        end
        -- a hide the window did not ask for itself is the player's close (X button, Escape)
        if not entry.quiet and not W.editing then entry.userClosed = true end
        entry.opened = nil
    end)
    addGrip(entry)
    W.apply(id)
end

-- Resets ----------------------------------------------------------------------------------------------------

function W.resetPosition(id)
    local data = record(id)
    if data then data.left, data.top, data.free = nil, nil, nil end
    local entry = byId[id]
    if entry and entry.frame then
        if entry.onPlace then entry.onPlace(nil, nil)
        elseif entry.def.defaultPoint then
            entry.frame:ClearAllPoints()
            entry.frame:SetPoint(unpack(entry.def.defaultPoint))
        else
            entry.frame:ClearAllPoints()
            entry.frame:SetPoint("CENTER")
        end
        W.apply(id)
    end
end

function W.resetScale(id)
    local data = record(id)
    if data then data.scale = nil end
    W.apply(id)
end

-- Back to the window's own size; position and scale stay.
function W.resetSize(id)
    local data = record(id)
    if data then data.width, data.height = nil, nil end
    local entry = byId[id]
    local frame = entry and entry.frame
    if frame and entry.def.resize and entry.baseWidth and entry.baseWidth > 0 and not blocked(frame) then
        frame:SetSize(entry.baseWidth, entry.baseHeight)
    end
    W.apply(id)
end

function W.resetAllSizes()
    for _, id in ipairs(order) do
        if W.isResizable(id) then W.resetSize(id) end
    end
end

function W.resetAllPositions()
    for _, id in ipairs(order) do W.resetPosition(id) end
end

function W.resetLayout()
    local layout = W.profile()
    layout.windows, layout.scale, layout.locked, layout.autoFit = {}, 1, false, nil
    for _, id in ipairs(order) do
        W.resetPosition(id)
        if W.isResizable(id) then W.resetSize(id) end
    end
end

function W.redockAll()
    for _, id in ipairs(order) do
        if W.isDockable(id) and not W.isDocked(id) then W.setDocked(id, true) end
    end
end

-- Opening ---------------------------------------------------------------------------------------------------

-- Opens a window from the settings table, the minimap menu or a slash command. A window of a disabled module does
-- not open; the player is told why.
function W.open(id)
    local entry = byId[id]
    if not entry then return false end
    if not W.moduleAvailable(id) then
        notice("winModuleOff")
        return false
    end
    entry.userClosed = nil
    local open = entry.open or entry.def.open
    if type(open) == "function" then
        open()
        W.markOpened(id, "manual")
        return true
    end
    return false
end

-- The opener of a window (set by the file that owns the window).
function W.setOpener(id, fn)
    if byId[id] then byId[id].open = fn end
end

-- Events: the screen changed size / scale, or combat ended --------------------------------------------------
local events = CreateFrame and CreateFrame("Frame")
if events then
    for _, name in ipairs({ "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED", "PLAYER_REGEN_ENABLED",
        "PLAYER_REGEN_DISABLED", "PLAYER_ENTERING_WORLD" }) do
        pcall(events.RegisterEvent, events, name)
    end
    events:SetScript("OnEvent", function(_, event)
        if addon.clickDiag then addon.clickDiag.note(event) end
        if event == "PLAYER_REGEN_DISABLED" then
            -- a window that is held or resized when the lockdown starts is released: no half-finished interaction
            -- survives into combat (the late OnDragStop of a protected frame would be refused)
            W.endInteractions()
        elseif event == "PLAYER_REGEN_ENABLED" then
            local ids = {}
            for id in pairs(pending) do ids[#ids + 1] = id end
            for _, id in ipairs(ids) do pending[id] = nil; W.apply(id) end
        else
            W.applyAll()
        end
    end)
end
