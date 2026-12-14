-- Resolution independence (mock only, NOT an in-client test): the reagent spacing of the recipe pane under the
-- client's rounded anchor values, and the windows' automatic fit and saved sizes over screen sizes, UI scales and
-- ForeverCraft scales. UIParent's size in UI units is modelled as height 768 / UI scale, width by the aspect ratio.
-- Usage: lua tools/test_resolution.lua   (from the repository root)
local fails, passes = 0, 0
local function check(label, ok, detail)
    if ok then passes = passes + 1 else fails = fails + 1; print("FAIL " .. label .. " " .. tostring(detail or "")) end
end

local RESOLUTIONS = { { 1280, 720 }, { 1920, 1080 }, { 2560, 1440 }, { 2560, 1080 }, { 3440, 1440 },
    { 3840, 2160 }, { 5120, 1440 } }
local UI_SCALES = { 0.64, 0.7111, 0.8, 0.9, 1.0, 1.15 }
local FC_SCALES = { 0.7, 1.0, 1.25, 1.5 }

-- a value after a round trip through single precision pixels, as an engine stores anchor offsets
local function single(value)
    if value == 0 then return 0 end
    local mantissa, exponent = math.frexp(value)
    return math.ldexp(math.floor(mantissa * 16777216 + 0.5) / 16777216, exponent)
end

-- reagent spacing ------------------------------------------------------------------------------------------------
local addon = {}
assert(loadfile("ForeverCraft/ReagentSpace.lua"))("ForeverCraft", addon)
local space = addon.reagentSpace

local function block(factor, top, height)
    local b = { shown = true, anchor = { "TOPLEFT", "description", "BOTTOMLEFT", 0, -20 }, height = height }
    function b:GetPoint()
        local a = self.anchor
        return a[1], a[2], a[3], a[4], single(single(a[5] * factor) / factor)
    end
    function b:ClearAllPoints() end
    function b:SetPoint(...) self.anchor = { ... } end
    function b:IsShown() return self.shown end
    function b:GetBottom() return top + self.anchor[5] - self.height end
    return b
end

local inexact = 0
for _, resolution in ipairs(RESOLUTIONS) do
    for _, uiScale in ipairs(UI_SCALES) do
        local factor = resolution[2] / 768 * uiScale
        for _, native in ipairs({ -20, -50, -20.3 }) do
            local label = ("%dx%d ui %.4f native %s"):format(resolution[1], resolution[2], uiScale, native)
            local owner, reagents = {}, block(factor, 400, 100)
            reagents.anchor[5] = native
            for _ = 1, 25 do space.reserve(owner, reagents, 60) end
            local _, _, _, _, y = reagents:GetPoint()
            if y ~= owner.reagentAnchor.y then inexact = inexact + 1 end
            check("25 refreshes keep one offset: " .. label, math.abs(y - (native - 60)) < 0.01, y)
            space.reserve(owner, reagents, 26)
            check("smaller clearance from the game's offset: " .. label,
                math.abs(reagents.anchor[5] - (native - 26)) < 0.01, reagents.anchor[5])
            space.reserve(owner, reagents, 0)
            check("given back: " .. label, math.abs(reagents.anchor[5] - native) < 0.01, reagents.anchor[5])
            -- the game re-anchors on the next recipe (Init): its new offset is the new base
            reagents.anchor = { "TOPLEFT", "description", "BOTTOMLEFT", 0, -50 }
            space.reserve(owner, reagents, 60)
            check("new native anchor taken over: " .. label, math.abs(reagents.anchor[5] + 110) < 0.01)
        end
    end
end
check("the mock really rounds (otherwise the test proves nothing)", inexact > 0, inexact)

do -- room below: a long description leaves no room for the skill scale
    local form = { GetBottom = function() return 0 end }
    local owner, reagents = {}, block(1, 400, 100)
    check("fits with a short description", space.fits(owner, form, reagents, 60))
    reagents = block(1, 170, 100) -- bottom at 50 before the shift
    check("does not fit with a long description", not space.fits(owner, form, reagents, 60))
    check("the small clearance still fits", space.fits(owner, form, reagents, 26))
    reagents = block(1, 190, 100) -- bottom at 70
    space.reserve(owner, reagents, 60)
    check("the answer does not depend on what is applied already", space.fits(owner, form, reagents, 60))
    check("unknown geometry counts as fitting", space.fits(owner, {}, reagents, 60))
end

-- windows ------------------------------------------------------------------------------------------------------
local screenWidth, screenHeight = 1365, 768
UIParent = { GetWidth = function() return screenWidth end, GetHeight = function() return screenHeight end }
InCombatLockdown = function() return false end
UnitName = function() return "Tester" end
GetRealmName = function() return "Realm" end
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end }

local function frame(width, height)
    local f = { w = width or 0, h = height or 0, scale = 1, shown = false, hooks = {}, scripts = {} }
    function f:GetWidth() return self.w end
    function f:GetHeight() return self.h end
    function f:SetSize(w, h) self.w, self.h = w, h end
    function f:GetScale() return self.scale end
    function f:SetScale(v) self.scale = v end
    function f:IsShown() return self.shown end
    function f:Show() self.shown = true; for _, fn in ipairs(self.hooks.OnShow or {}) do fn(self) end end
    function f:Hide() self.shown = false end
    function f:HookScript(n, fn) self.hooks[n] = self.hooks[n] or {}; table.insert(self.hooks[n], fn) end
    function f:SetScript(n, fn) self.scripts[n] = fn end
    function f:ClearAllPoints() self.point = nil end
    function f:SetPoint(...) self.point = { ... } end
    function f:GetLeft() return self.point and self.point[4] end
    function f:GetTop() return self.point and self.point[5] end
    function f:IsProtected() return false end
    function f:StartSizing() self.sizing = true end
    function f:StopMovingOrSizing() self.sizing = false end
    function f:GetFrameLevel() return 1 end
    for _, name in ipairs({ "SetMovable", "SetClampedToScreen", "RegisterForDrag", "SetResizable",
        "SetResizeBounds", "SetNormalTexture", "SetHighlightTexture", "SetPushedTexture", "SetFrameLevel",
        "RegisterEvent" }) do f[name] = function() end end
    return f
end
CreateFrame = function() return frame(1, 1) end

local game = { strings = { enUS = {} } }
game.GetText = function() return game.strings.enUS end
ForeverCraftDB = {}
assert(loadfile("tools/lib_foundation.lua"))(game)
local W = game.windows

local frames = {}
for _, def in ipairs(W.DECLARED) do
    frames[def.id] = frame(def.width, def.height)
    W.attach(def.id, frames[def.id])
end

local function place(width, height, uiScale)
    screenHeight = 768 / uiScale
    screenWidth = screenHeight * width / height
end

local function inside(id)
    local f, def = frames[id], W.def(id)
    local height = (f.h + (def.extraHeight or 0)) * f.scale
    if f.w * f.scale > screenWidth + 0.5 or height > screenHeight + 0.5 then return false end
    if not f.point or not f.point[4] then return true end
    local left, top = f.point[4] * f.scale, f.point[5] * f.scale
    return left >= -0.5 and left + f.w * f.scale <= screenWidth + 0.5 and top <= screenHeight + 0.5
        and top - f.h * f.scale >= -0.5
end

for _, resolution in ipairs(RESOLUTIONS) do
    for _, uiScale in ipairs(UI_SCALES) do
        for _, chosen in ipairs(FC_SCALES) do
            place(resolution[1], resolution[2], uiScale)
            W.setGlobalScale(chosen)
            for _, def in ipairs(W.DECLARED) do
                local id = def.id
                -- a saved place far to the bottom right, as after a larger screen
                W.setPosition(id, 5000, -100)
                W.apply(id)
                local label = ("%s %dx%d ui %.4f fc %.2f"):format(id, resolution[1], resolution[2], uiScale, chosen)
                check("inside the screen: " .. label, inside(id), frames[id].scale)
                local f = frames[id]
                local first = { f.scale, f.w, f.h, f.point[4], f.point[5] }
                W.apply(id)
                check("applying again changes nothing: " .. label, f.scale == first[1] and f.w == first[2]
                    and f.h == first[3] and f.point[4] == first[4] and f.point[5] == first[5])
            end
            check("the chosen scale is never overwritten", W.globalScale() == chosen, W.globalScale())
        end
    end
end

-- the wish comes back on a larger screen
W.setGlobalScale(1)
W.resetLayout()
W.setScale("ledger", 1.5)
W.setSize("ledger", 1300, 900)
place(1280, 720, 1)
W.applyAll()
check("small screen: shown smaller", frames.ledger.scale < 1.5 and inside("ledger"), frames.ledger.scale)
place(3840, 2160, 0.5)
W.applyAll()
local width, height = W.savedSize("ledger")
check("large screen: scale restored", frames.ledger.scale == 1.5, frames.ledger.scale)
check("large screen: size restored", frames.ledger.w == 1300 and frames.ledger.h == 900, frames.ledger.w)
check("saved size untouched", width == 1300 and height == 900)
W.setAutoFit(false)
place(1280, 720, 1)
W.applyAll()
check("automatic fit off: the chosen scale applies", frames.ledger.scale == 1.5, frames.ledger.scale)
W.setAutoFit(true)

-- the grip: a click stores nothing, a drag stores the size, lock prevents it
place(1920, 1080, 0.8)
W.resetLayout()
local entry = W.entry("settings")
local f = frames.settings
check("resizable window has a grip", entry.grip ~= nil and W.entry("fishingLog").grip == nil)
entry.grip.scripts.OnMouseDown(); entry.grip.scripts.OnMouseUp()
check("a click on the grip stores no size", W.savedSize("settings") == nil)
entry.grip.scripts.OnMouseDown(); f:SetSize(1000, 700); entry.grip.scripts.OnMouseUp()
check("a drag stores the size", select(1, W.savedSize("settings")) == 1000)
W.setLocked(true)
f.sizing = false
entry.grip.scripts.OnMouseDown()
check("locked: no sizing", not f.sizing)
W.setLocked(false)
W.resetSize("settings")
check("reset size: the window's own size", f.w == 900 and f.h == 620 and W.savedSize("settings") == nil)
W.setSize("settings", 50, 50)
check("limits: minimum held", select(1, W.savedSize("settings")) == 720)

-- recipe pane: the row beside the reagent heading and the full description width ------------------------------
do
    local function frame(values)
        local f = values or {}
        f.points = {}
        function f:ClearAllPoints() self.points = {} end
        function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
        function f:IsShown() return self.shown ~= false end
        function f:IsVisible() return self.shown ~= false end
        function f:GetWidth() return self.w end
        function f:SetWidth(w) self.w = w end
        function f:SetHeight(h) self.h = h end
        function f:GetStringHeight() return math.ceil(3400 / self.w) * 12 end
        function f:GetStringWidth() return self.textWidth end
        function f:GetText() return self.text end
        function f:GetLeft() return self.left end
        return f
    end
    local details = frame({ Label = frame({ text = "" }), CraftingChoicesContainer = frame({ shown = false }) })
    local form = frame({ w = 537, left = 0, Details = details, Description = frame({ w = 340 }) })
    function form:GetDescriptionWidth() return details:IsShown() and 340 or 460 end
    local reagents = frame({ left = 28, Label = frame({ textWidth = 72 }) })
    space.widenDescription(form)
    check("empty details panel: full width", form.Description.w == 460 and form.Description.h == 97,
        form.Description.h)
    details.Label.text = "Details"
    space.widenDescription(form)
    check("filled details panel: the game's width", form.Description.w == 340)
    local row, scale = frame(), frame()
    local plain, scaled = space.placeRow(row, scale, form, reagents, 320)
    check("filled details panel: own line", plain == 26 and scaled == 60 and row.points[1][2] == reagents)
    details.Label.text = ""
    plain, scaled = space.placeRow(row, scale, form, reagents, 320)
    check("beside the heading", plain == 0 and scaled == 32 and row.points[1][2] == reagents.Label
        and row.points[1][4] == 86 and scale.points[1][2] == reagents and #row.points == 1)
    plain = space.placeRow(row, scale, form, reagents, 420)
    check("too long for the heading line: own line again",
        plain == 26 and row.points[1][2] == reagents and scale.points[1][2] == row and #row.points == 1)
    local owner, block2 = {}, block(1, 400, 100)
    space.reserve(owner, block2, 32)
    space.reserve(owner, block2, 0)
    check("no room needed: the game's own place", block2.anchor[5] == -20)
end

io.write((fails == 0 and ("ALL OK (" .. passes .. " checks)") or (fails .. " FAILED")) .. "\n")
os.exit(fails == 0 and 0 or 1)
