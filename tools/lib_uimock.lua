-- Geometry mock of the WoW frame API (NOT the client): frames, textures and font strings with real anchor
-- resolution, so a test can measure position, size, overlap, overflow and visibility of a built layout. Text widths are
-- ESTIMATED from the font size (average glyph width), so every text check carries a safety margin; nothing here is a
-- visual or in-client acceptance.
-- Usage: local mock = assert(loadfile("tools/lib_uimock.lua"))(); mock.install({ screen = {1920, 1080} })
--   mock.frame(parent, w, h)         a plain visible frame with a size and a TOPLEFT point on the parent
--   mock.box(frame)                  { l, r, t, b, w, h } in screen units (y up), nil when not anchored
--   mock.visible(frame)              shown itself and all parents shown
--   mock.walk(root, fn)              depth first over frames and regions (fn(object, depth))
local mock = {}
local epoch = 0
local screenW, screenH = 1920, 1080
local all = setmetatable({}, { __mode = "k" })

local FONT_SIZE = { Small = 11, Normal = 13, Large = 16, Huge = 20, Huge2 = 24 }
local function fontSize(name)
    name = tostring(name or "GameFontNormal")
    if name:find("Huge") then return name:find("Huge2") and FONT_SIZE.Huge2 or FONT_SIZE.Huge end
    if name:find("Large") then return FONT_SIZE.Large end
    if name:find("Small") then return FONT_SIZE.Small end
    return FONT_SIZE.Normal
end
local GLYPH = 0.56   -- average advance of a glyph as a share of the font size

local Region = {}
Region.__index = function(self, key)
    local value = Region[key]
    if value ~= nil then return value end
    if type(key) == "string" and key:match("^[A-Z]") then return function() end end
end

local function bump() epoch = epoch + 1 end

local function newObject(kind, parent)
    local object = setmetatable({ _kind = kind, _parent = parent, _points = {}, _shown = true, _children = {},
        _regions = {}, scripts = {}, hooks = {}, events = {}, _alpha = 1 }, Region)
    all[object] = true
    if parent then
        local list = (kind == "Texture" or kind == "FontString" or kind == "Line") and parent._regions or parent._children
        list[#list + 1] = object
    end
    bump()
    return object
end

-- points ---------------------------------------------------------------------------------------------------------------
function Region:SetPoint(point, a, b, c, d)
    local rel, relPoint, x, y = self._parent, point, 0, 0
    if type(a) == "table" or type(a) == "string" then
        rel = type(a) == "string" and rawget(_G, a) or a
        if type(b) == "string" then relPoint, x, y = b, c or 0, d or 0
        else relPoint, x, y = point, b or 0, c or 0 end
    elseif type(a) == "number" then x, y = a, b or 0 end
    -- replaces an earlier point of the same name (as the client does)
    for i, p in ipairs(self._points) do if p[1] == point then table.remove(self._points, i) break end end
    self._points[#self._points + 1] = { point, rel, relPoint, x, y }
    bump()
end
function Region:ClearAllPoints() self._points = {}; bump() end
function Region:SetAllPoints(rel)
    rel = rel or self._parent
    self._points = { { "TOPLEFT", rel, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", rel, "BOTTOMRIGHT", 0, 0 } }
    bump()
end
function Region:GetNumPoints() return #self._points end
function Region:GetPoint(index)
    local p = self._points[index or 1]
    if p then return p[1], p[2], p[3], p[4], p[5] end
end
function Region:SetSize(w, h) self._w, self._h = w, h; bump() end
function Region:SetWidth(w) self._w = w; bump() end
function Region:SetHeight(h) self._h = h; bump() end
function Region:SetScale(s) self._scale = s end
function Region:GetScale() return self._scale or 1 end
function Region:GetParent() return self._parent end
function Region:SetParent(parent)
    local old = self._parent
    if old then
        for _, list in ipairs({ old._children, old._regions }) do
            for index, child in ipairs(list) do if child == self then table.remove(list, index) break end end
        end
    end
    self._parent = parent
    if parent then
        local list = (self._kind == "Texture" or self._kind == "FontString" or self._kind == "Line") and parent._regions
            or parent._children
        list[#list + 1] = self
    end
    bump()
end
function Region:GetName() return self._name end
function Region:SetAlpha(a) self._alpha = a end
function Region:GetAlpha() return self._alpha end

-- text -------------------------------------------------------------------------------------------------------------------
local function plain(text)
    text = tostring(text or "")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    return text
end
-- width of one line in units; a texture escape counts as one font height
local function lineWidth(line, size)
    local icons = 0
    line = line:gsub("|T.-|t", function() icons = icons + 1 return "" end)
    line = line:gsub("|H.-|h(.-)|h", "%1")
    local width = 0
    for index = 1, #line do
        local byte = line:byte(index)
        if byte < 0x80 then width = width + size * GLYPH
        elseif byte >= 0xE0 then width = width + size       -- lead byte of a 3 byte (CJK) character
        elseif byte >= 0xC0 then width = width + size * GLYPH end
    end
    return width + icons * size
end
local function measure(text, size)
    local widest = 0
    for line in (plain(text) .. "\n"):gmatch("(.-)\n") do widest = math.max(widest, lineWidth(line, size)) end
    return widest
end
function Region:SetText(text) self._text = text == nil and "" or tostring(text); bump() end
function Region:GetText() return self._text end
function Region:SetFontObject(name) self._font = name; bump() end
function Region:GetFontObject() return self._font end
function Region:SetFont(_, size) self._size = size; bump() end
function Region:GetFont() return "Fonts\\FRIZQT__.TTF", self._size or fontSize(self._font), "" end
function Region:SetJustifyH(value) self._justifyH = value end
function Region:SetJustifyV(value) self._justifyV = value end
function Region:SetWordWrap(value) self._wrap = value and true or false end
function Region:SetNonSpaceWrap() end
function Region:SetMaxLines(value) self._maxLines = value end
function Region:SetTextColor(r, g, b) self._color = { r, g, b } end
function Region:GetStringWidth()
    return math.ceil(measure(self._text, self._size or fontSize(self._font)))
end
-- wrapped height: lines needed at the given width
local function textLines(self, width)
    local size = self._size or fontSize(self._font)
    if not self._wrap or not width or width <= 0 then
        local count = 1
        for _ in plain(self._text):gmatch("\n") do count = count + 1 end
        return count
    end
    local lines = 0
    for paragraph in (plain(self._text) .. "\n"):gmatch("(.-)\n") do
        local current, count = 0, 1
        for word in paragraph:gmatch("%S+") do
            local w = lineWidth(word, size) + size * 0.3
            if current > 0 and current + w > width then count = count + 1 current = 0 end
            current = current + w
        end
        lines = lines + count
    end
    return math.max(1, lines)
end
function Region:GetStringHeight()
    local size = self._size or fontSize(self._font)
    local width = self._w
    if not width then local box = mock.box(self) width = box and box.w end
    return textLines(self, width) * (size + 2)
end

-- textures -------------------------------------------------------------------------------------------------------------
function Region:SetTexture(value) self._texture = value end
function Region:GetTexture() return self._texture end
function Region:SetColorTexture(r, g, b, a) self._colorTexture = { r, g, b, a } end
function Region:SetAtlas(value) self._atlas = value end
function Region:SetVertexColor() end
function Region:SetThickness() end
function Region:SetStartPoint(point, rel, x, y) self._start = { point, rel, x, y } end
function Region:SetEndPoint(point, rel, x, y) self._end = { point, rel, x, y } end

-- visibility -------------------------------------------------------------------------------------------------------------
function Region:Show() if not self._shown then self._shown = true; bump(); if self.scripts.OnShow then self.scripts.OnShow(self) end
    for _, fn in ipairs(self.hooks.OnShow or {}) do fn(self) end end end
function Region:Hide() if self._shown then self._shown = false; bump(); if self.scripts.OnHide then self.scripts.OnHide(self) end
    for _, fn in ipairs(self.hooks.OnHide or {}) do fn(self) end end end
function Region:SetShown(value) if value then self:Show() else self:Hide() end end
function Region:IsShown() return self._shown end
function Region:IsVisible()
    local node = self
    while node do
        if not node._shown then return false end
        node = node._parent
    end
    return true
end
function Region:SetEnabled(value) self._enabled = value ~= false end
function Region:IsEnabled() return self._enabled ~= false end
function Region:Enable() self._enabled = true end
function Region:Disable() self._enabled = false end
function Region:EnableMouse(value) self._mouse = value and true or false end
function Region:IsMouseEnabled() return self._mouse end
-- interaction state (0.1.231): what the interaction diagnosis and the emergency reset read
function Region:GetObjectType() return self._kind end
function Region:GetEffectiveAlpha()
    local alpha, current = 1, self
    while current do alpha = alpha * (current._alpha or 1); current = current._parent end
    return alpha
end
function Region:GetEffectiveScale()
    local scale, current = 1, self
    while current do scale = scale * (current._scale or 1); current = current._parent end
    return scale
end
function Region:IsProtected() return self._protected == true end
function Region:IsForbidden() return false end
function Region:GetChildren() return unpack(self._children) end
function Region:SetAttribute(name, value) self._attributes = self._attributes or {}; self._attributes[name] = value end
function Region:GetAttribute(name) return self._attributes and self._attributes[name] end
function Region:SetFrameLevel(value) self._level = value end
function Region:GetFrameLevel() return self._level or ((self._parent and self._parent:GetFrameLevel() or 0) + 1) end
function Region:SetFrameStrata(value) self._strata = value end
function Region:GetFrameStrata() return self._strata or (self._parent and self._parent:GetFrameStrata()) or "MEDIUM" end

-- scripts and events --------------------------------------------------------------------------------------------------------
function Region:SetScript(name, fn) self.scripts[name] = fn end
function Region:GetScript(name) return self.scripts[name] end
function Region:HookScript(name, fn) self.hooks[name] = self.hooks[name] or {}; table.insert(self.hooks[name], fn) end
function Region:RegisterEvent(event) self.events[event] = true end
function Region:UnregisterEvent(event) self.events[event] = nil end
function Region:UnregisterAllEvents() self.events = {} end
function Region:RegisterForClicks() end
function Region:RegisterForDrag() end
function Region:Click() if self.scripts.OnClick and self:IsEnabled() then self.scripts.OnClick(self, "LeftButton") end end
function Region:CreateTexture() return newObject("Texture", self) end
function Region:CreateFontString(_, _, template)
    local fs = newObject("FontString", self)
    fs._font = template
    fs._wrap = true
    return fs
end
function Region:CreateLine() return newObject("Line", self) end
function Region:SetBackdrop() end
function Region:SetBackdropBorderColor() end
function Region:SetBackdropColor() end
function Region:GetFontString()
    if not self._label then self._label = newObject("FontString", self) self._label._wrap = false end
    return self._label
end
function Region:SetNormalFontObject() end
function Region:SetHighlightFontObject() end
function Region:SetDisabledFontObject() end
function Region:SetHighlightTexture() end
function Region:GetHighlightTexture() if not self._hl then self._hl = newObject("Texture", self) end return self._hl end
function Region:SetFocus() end
function Region:ClearFocus() end
function Region:SetAutoFocus() end
function Region:SetScrollChild(child)
    self._scrollChild = child
    child._points = { { "TOPLEFT", self, "TOPLEFT", 0, 0 } }
    bump()
end
function Region:GetScrollChild() return self._scrollChild end
function Region:SetVerticalScroll(value)
    self._scroll = math.max(0, value or 0)
    local child = self._scrollChild
    if child then child._points = { { "TOPLEFT", self, "TOPLEFT", 0, self._scroll } } end
    bump()
end
function Region:GetVerticalScroll() return self._scroll or 0 end
function Region:GetVerticalScrollRange()
    local child, box = self._scrollChild, mock.box(self)
    if not child or not box then return 0 end
    return math.max(0, (child._h or 0) - box.h)
end
function Region:SetMovable() end
function Region:SetResizable() end
function Region:SetClampedToScreen() end

-- geometry ---------------------------------------------------------------------------------------------------------------
local function horizontal(point)
    if point:find("LEFT") then return "l" elseif point:find("RIGHT") then return "r" end
    return "c"
end
local function vertical(point)
    if point:find("TOP") then return "t" elseif point:find("BOTTOM") then return "b" end
    return "m"
end

local resolving = {}
local function resolve(object)
    if object._box and object._boxEpoch == epoch then return object._box end
    if object == mock.UIParent then
        object._box = { l = 0, r = screenW, t = screenH, b = 0, w = screenW, h = screenH }
        object._boxEpoch = epoch
        return object._box
    end
    if resolving[object] or #object._points == 0 then return nil end
    resolving[object] = true
    local l, r, t, b, cx, cy
    for _, p in ipairs(object._points) do
        local rel = p[2] or object._parent
        local box = rel and rel ~= object and resolve(rel)
        if box then
            local relPoint = p[3] or p[1]
            local ax = ({ l = box.l, r = box.r, c = (box.l + box.r) / 2 })[horizontal(relPoint)]
            local ay = ({ t = box.t, b = box.b, m = (box.t + box.b) / 2 })[vertical(relPoint)]
            local px, py = ax + p[4], ay + p[5]
            local h, v = horizontal(p[1]), vertical(p[1])
            if h == "l" then l = px elseif h == "r" then r = px else cx = px end
            if v == "t" then t = py elseif v == "b" then b = py else cy = py end
        end
    end
    resolving[object] = nil
    local w, h = object._w, object._h
    if object._kind == "FontString" then
        if not w and not (l and r) then w = object:GetStringWidth() end
        if not h then h = ((object._size or fontSize(object._font)) + 2) * textLines(object, w or (l and r and r - l)) end
    end
    if l and r then w = r - l end
    if t and b then h = t - b end
    w, h = w or 0, h or 0
    if not l then
        if r then l = r - w elseif cx then l = cx - w / 2 end
    end
    if not r and l then r = l + w end
    if not t then
        if b then t = b + h elseif cy then t = cy + h / 2 end
    end
    if not b and t then b = t - h end
    if not (l and r and t and b) then return nil end
    object._box = { l = l, r = r, t = t, b = b, w = r - l, h = t - b }
    object._boxEpoch = epoch
    return object._box
end
function mock.box(object) return resolve(object) end
function Region:GetWidth() local box = resolve(self) return box and box.w or self._w or 0 end
function Region:GetHeight() local box = resolve(self) return box and box.h or self._h or 0 end
function Region:GetLeft() local box = resolve(self) return box and box.l end
function Region:GetRight() local box = resolve(self) return box and box.r end
function Region:GetTop() local box = resolve(self) return box and box.t end
function Region:GetBottom() local box = resolve(self) return box and box.b end
function Region:GetCenter() local box = resolve(self) if box then return (box.l + box.r) / 2, (box.t + box.b) / 2 end end

function mock.visible(object) return object:IsVisible() end

function mock.walk(root, fn, depth)
    depth = depth or 0
    fn(root, depth)
    for _, region in ipairs(root._regions) do fn(region, depth + 1) end
    for _, child in ipairs(root._children) do mock.walk(child, fn, depth + 1) end
end

-- the clip rectangle a scroll frame imposes on its descendants (nil when none)
function mock.clip(object)
    local node, rect = object._parent, nil
    while node do
        if node._kind == "ScrollFrame" then
            local box = resolve(node)
            if box then
                if not rect then rect = { l = box.l, r = box.r, t = box.t, b = box.b }
                else rect = { l = math.max(rect.l, box.l), r = math.min(rect.r, box.r),
                    t = math.min(rect.t, box.t), b = math.max(rect.b, box.b) } end
            end
        end
        node = node._parent
    end
    return rect
end

-- frames ---------------------------------------------------------------------------------------------------------------
local TEMPLATE_KIND = { UIPanelScrollFrameTemplate = "ScrollFrame" }
function mock.create(kind, name, parent, template)
    parent = parent or mock.UIParent
    local object = newObject(kind or "Frame", parent)
    if name then object._name = name; rawset(_G, name, object) end
    if TEMPLATE_KIND[template] then object._kind = TEMPLATE_KIND[template] end
    if kind == "ScrollFrame" or template == "UIPanelScrollFrameTemplate" then
        object._kind = "ScrollFrame"
        object.ScrollBar = newObject("Frame", object)
    end
    if template == "InputBoxTemplate" or template == "SearchBoxTemplate" then
        object._kind = "EditBox"
        function object:GetText() return self._text or "" end
    end
    if template == "UIPanelButtonTemplate" then object._kind = "Button" end
    if kind == "DropdownButton" or template == "WowStyle1DropdownTemplate" then
        object._kind = "Dropdown"
        function object:SetupMenu(fn) self._menu = fn end
        function object:GenerateMenu() end
    end
    return object
end

function mock.frame(parent, w, h)
    local f = mock.create("Frame", nil, parent)
    f:SetSize(w, h)
    f:SetPoint("TOPLEFT", parent or mock.UIParent, "TOPLEFT", 0, 0)
    return f
end

function mock.install(opts)
    opts = opts or {}
    screenW, screenH = (opts.screen or { 1920, 1080 })[1], (opts.screen or { 1920, 1080 })[2]
    mock.UIParent = nil
    mock.UIParent = newObject("Frame", nil)
    UIParent = mock.UIParent
    bump()
    CreateFrame = mock.create
    GameTooltip = setmetatable({ lines = {} }, { __index = function(_, key)
        if key == "SetText" then return function(self, text) self.title = text; self.lines = {} end end
        if key == "AddLine" or key == "AddDoubleLine" then return function(self, a, b) self.lines[#self.lines + 1] = { a, b } end end
        return function() end
    end })
    wipe = wipe or function(t) for k in pairs(t) do t[k] = nil end return t end
    tinsert = tinsert or table.insert
    unpack = unpack or table.unpack
    return mock
end

function mock.setScreen(w, h) screenW, screenH = w, h; bump() end
-- average glyph advance as a share of the font size (default 0.56); a larger value is the pessimistic case
function mock.setGlyph(value) GLYPH = value or 0.56; bump() end
function mock.bump() bump() end
-- EnumerateFrames over every frame the mock has made (textures and font strings are not frames)
function mock.enumerateFrames()
    local list = {}
    for object in pairs(all) do
        if object._kind ~= "Texture" and object._kind ~= "FontString" and object._kind ~= "Line" then
            list[#list + 1] = object
        end
    end
    local at = {}
    for index, object in ipairs(list) do at[object] = index end
    return function(previous) return list[(previous and at[previous] or 0) + 1] end
end
function mock.all() return all end
function mock.measure(text, fontName) return measure(text, fontSize(fontName)) end
return mock
