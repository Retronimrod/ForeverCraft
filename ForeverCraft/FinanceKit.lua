local _, addon = ...

-- Shared components of the finance window (0.1.229): layout constants, money display, key figure cards, section
-- headers, a virtual sortable table, empty states, a search box, a line chart, a stacked bar with legend, status
-- chips and
-- navigation buttons. Every finance page is built from these, so spacing, type and colours cannot drift apart.
-- Components never read saved data; they get explicit widths (a just re-anchored frame reports a stale size).

local ui = addon.ui
local K = {}
addon.fin = K

-- Layout constants (WoW UI units) ---------------------------------------------------------------------------------
K.L = {
    pad = 12, -- inner margin of the content area
    gap = 8, -- gap between cards / blocks
    gapSmall = 4,
    section = 24, -- height of a section header
    row = 26, -- table row
    rowCompact = 22,
    head = 24, -- table header
    scrollbar = 22, -- room of a visible scroll bar
    card = 72,
    cardHero = 92,
    cardMinWidth = 176,
    navWide = 176,
    navNarrow = 46,
    navRow = 34,
    navIcon = 22,
    header = 58,
    status = 26,
    icon = 18,
    iconLarge = 24,
    button = 24,
    control = 26,
    chart = 210,
    chartMin = 150,
}
local L = K.L

K.c = {
    gold = { 1, 0.82, 0 },
    white = { 1, 1, 1 },
    text = { 0.92, 0.88, 0.8 },
    muted = { 0.68, 0.64, 0.58 },
    green = { 0.35, 0.85, 0.35 },
    red = { 0.95, 0.35, 0.3 },
    yellow = { 1, 0.82, 0.2 },
    orange = { 1, 0.6, 0.2 },
    grey = { 0.6, 0.6, 0.6 },
    bronze = { 0.57, 0.41, 0.24 },
    surface = { 0.075, 0.058, 0.043, 0.88 },
    surfaceHover = { 0.14, 0.105, 0.07, 0.92 },
    edge = { 0.36, 0.27, 0.19, 1 },
    edgeStrong = { 0.78, 0.63, 0.41, 1 },
    selected = { 0.55, 0.4, 0.08, 0.34 },
    stripe = { 1, 1, 1, 0.035 },
}
local C = K.c
local WHITE = "Interface\\Buttons\\WHITE8X8"
local FLAT = { bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 }

function K.text(key, ...)
    local catalog = addon.GetText and addon.GetText() or {}
    local fallback = addon.strings and addon.strings.enUS or {}
    local value = catalog[key] or fallback[key] or key
    if select("#", ...) > 0 then
        return value:format(...)
    end
    return value
end
local text = K.text

function K.setColor(font, color)
    color = color or C.white
    font:SetTextColor(color[1], color[2], color[3])
end

-- Money -----------------------------------------------------------------------------------------------------------
local COIN = "Interface\\MoneyFrame\\UI-%sIcon"
local function icon(kind)
    return ("|T%s:0:0:2:0|t"):format(COIN:format(kind))
end

-- 1234567 -> "1.234.567" (German) / "1,234,567"
function K.group(number)
    local separator = (GetLocale and GetLocale() == "deDE") and "." or ","
    local digits = tostring(math.floor(number))
    local result = digits:reverse():gsub("(%d%d%d)", "%1" .. separator):reverse()
    if result:sub(1, 1) == separator then
        result = result:sub(2)
    end
    return result
end

-- copper -> text with the client's coin icons. nil = unknown ("–", never zero).
-- mode: "full" (exact), "compact" (no copper from 100g, gold only from 1000g), "gold" (gold only)
function K.coins(copper, options)
    options = options or {}
    if copper == nil then
        return "–"
    end
    local value = math.floor(math.abs(copper) + 0.5)
    local sign = copper < 0 and value > 0 and "-" or (options.signed and value > 0) and "+" or ""
    local gold, silver, rest = math.floor(value / 10000), math.floor(value % 10000 / 100), value % 100
    local mode = options.mode or "full"
    local parts = {}
    if mode == "gold" and gold > 0 then
        parts[1] = K.group(gold) .. icon("Gold")
    elseif mode == "compact" and gold >= 1000 then
        parts[1] = K.group(gold) .. icon("Gold")
    else
        if gold > 0 then
            parts[#parts + 1] = K.group(gold) .. icon("Gold")
        end
        if silver > 0 or (gold > 0 and rest > 0 and mode ~= "compact") then
            parts[#parts + 1] = silver .. icon("Silver")
        end
        local dropCopper = mode == "compact" and gold >= 100
        if (rest > 0 and not dropCopper) or (gold == 0 and silver == 0) then
            parts[#parts + 1] = rest .. icon("Copper")
        end
    end
    return (options.prefix or (options.estimated and "~" or "")) .. sign .. table.concat(parts, " ")
end

-- the same for plain text (CSV, chat): 12g 34s 56c
function K.coinsPlain(copper)
    if copper == nil then
        return ""
    end
    local value = math.floor(math.abs(copper) + 0.5)
    local gold, silver, rest = math.floor(value / 10000), math.floor(value % 10000 / 100), value % 100
    local parts = {}
    if gold > 0 then
        parts[#parts + 1] = gold .. "g"
    end
    if gold > 0 or silver > 0 then
        parts[#parts + 1] = silver .. "s"
    end
    parts[#parts + 1] = rest .. "c"
    return (copper < 0 and value > 0 and "-" or "") .. table.concat(parts, " ")
end

-- Sets a money value into a font string with the most exact variant that fits `width`. fonts: font objects from the
-- preferred to the smallest size. Returns the text that was set.
function K.fitMoney(font, copper, width, options)
    options = options or {}
    local fonts = options.fonts
    local modes = { "full", "compact", "gold" }
    local last
    for _, object in ipairs(fonts or { false }) do
        if object then
            font:SetFontObject(object)
        end
        for _, mode in ipairs(modes) do
            local o = { signed = options.signed, estimated = options.estimated, prefix = options.prefix, mode = mode }
            last = K.coins(copper, o)
            font:SetText(last)
            if font:GetStringWidth() <= width then
                return last
            end
        end
    end
    return last
end

-- compact axis labels without icons: 1.2kg is avoided, gold values stay readable ("122g", "41g 69s", "55s")
function K.axisMoney(copper)
    local value = math.floor(math.abs(copper) + 0.5)
    local gold, silver = math.floor(value / 10000), math.floor(value % 10000 / 100)
    local sign = copper < 0 and "-" or ""
    if gold >= 100 or (gold > 0 and silver == 0) then
        return sign .. K.group(gold) .. "g"
    end
    if gold > 0 then
        return ("%s%dg %ds"):format(sign, gold, silver)
    end
    if silver > 0 then
        return ("%s%ds"):format(sign, silver)
    end
    return ("%s%dc"):format(sign, value)
end

-- signed colour: positive green, negative red, zero neutral
function K.signColor(value)
    if value == nil then
        return C.grey
    end
    if value > 0 then
        return C.green
    elseif value < 0 then
        return C.red
    end
    return C.white
end

-- Tooltips ---------------------------------------------------------------------------------------------------------
function K.tooltip(owner, title, lines, anchor)
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    GameTooltip:SetText(title or "", 1, 0.82, 0)
    for _, line in ipairs(lines or {}) do
        if type(line) == "table" then
            GameTooltip:AddDoubleLine(line[1], line[2], 0.8, 0.8, 0.8, 1, 1, 1)
        else
            GameTooltip:AddLine(line, 1, 1, 1, true)
        end
    end
    GameTooltip:Show()
end
function K.hideTooltip()
    GameTooltip:Hide()
end

-- Surfaces and headers ---------------------------------------------------------------------------------------------
-- Flat dark surface with a thin bronze edge: used for cards and tables (one frame, no nested ornament).
function K.surface(parent, strong)
    local frame = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    frame:SetBackdrop(FLAT)
    frame:SetBackdropColor(C.surface[1], C.surface[2], C.surface[3], C.surface[4])
    local edge = strong and C.edgeStrong or C.edge
    frame:SetBackdropBorderColor(edge[1], edge[2], edge[3], edge[4])
    return frame
end

-- gold title with a thin line below; Place(x, y, width, text) returns the height
function K.section(parent)
    local header = CreateFrame("Frame", nil, parent)
    header.label = ui.heading(header, "GameFontNormal")
    header.label:SetPoint("BOTTOMLEFT", 2, 5)
    header.note = ui.text(header, "GameFontDisableSmall", "RIGHT", C.muted)
    header.note.truncates = true
    header.note:SetPoint("BOTTOMRIGHT", -2, 5)
    header.line = ui.divider(header)
    header.line:SetPoint("BOTTOMLEFT", 0, 0)
    header.line:SetPoint("BOTTOMRIGHT", 0, 0)
    function header.Place(x, y, width, title, note)
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
        header:SetSize(width, L.section)
        header.label:SetText(title or "")
        header.note:SetText(note or "")
        header.note:SetWidth(math.max(40, width * 0.5))
        header.label:SetWidth(math.max(40, width - 8))
        header:Show()
        return L.section
    end
    return header
end

-- Key figure cards ---------------------------------------------------------------------------------------------------
-- card.Set{ label, copper | text, color, sub, subColor, estimated, tip = {title?, lines}, onClick, unknown }
function K.card(parent, options)
    options = options or {}
    local card = CreateFrame("Button", nil, parent, "BackdropTemplate")
    card:SetBackdrop(FLAT)
    card.hero = options.hero
    card.span = options.hero and 2 or 1
    card.accent = card:CreateTexture(nil, "ARTWORK")
    card.accent:SetWidth(3)
    card.accent:SetPoint("TOPLEFT", 0, 0)
    card.accent:SetPoint("BOTTOMLEFT", 0, 0)
    card.hover = card:CreateTexture(nil, "BACKGROUND")
    card.hover:SetAllPoints()
    card.hover:SetColorTexture(1, 0.82, 0.4, 0.07)
    card.hover:Hide()
    card.label = ui.text(card, "GameFontNormalSmall", "LEFT", options.hero and C.gold or C.muted)
    card.label:SetPoint("TOPLEFT", 12, -8)
    card.value = ui.text(card, options.hero and "GameFontHighlightHuge" or "GameFontHighlightLarge", "LEFT")
    card.sub = ui.text(card, "GameFontDisableSmall", "LEFT", C.muted)
    card.sub:SetWordWrap(true) -- the second line takes what does not fit the first (never cut off mid-word)
    card.sub:SetMaxLines(2)
    card.sub:SetJustifyV("BOTTOM")
    card.sub:SetPoint("BOTTOMLEFT", 12, 6)
    card.sub:SetHeight(26)
    local fill = options.hero and C.surfaceHover or C.surface
    card:SetBackdropColor(fill[1], fill[2], fill[3], fill[4])
    local edge = options.hero and C.edgeStrong or C.edge
    card:SetBackdropBorderColor(edge[1], edge[2], edge[3], edge[4])
    card.accent:SetColorTexture(
        options.hero and 1 or C.bronze[1],
        options.hero and 0.82 or C.bronze[2],
        options.hero and 0 or C.bronze[3],
        options.hero and 0.9 or 0.8
    )
    card.fonts = options.hero and { "GameFontHighlightHuge", "GameFontHighlightLarge", "GameFontHighlight" }
        or { "GameFontHighlightLarge", "GameFontHighlight", "GameFontHighlightSmall" }
    -- compact (0.1.229, "My auctions"): label on top, the value below it, a short hint right of the value
    if options.compact then
        card.label:ClearAllPoints()
        card.label:SetPoint("TOPLEFT", 10, -6)
        card.sub:SetWordWrap(false)
        card.sub:SetMaxLines(1)
        card.sub:ClearAllPoints()
        card.sub:SetPoint("BOTTOMRIGHT", -8, 7)
        card.sub:SetHeight(14)
        card.sub:SetJustifyH("RIGHT")
        card.fonts = { "GameFontHighlight", "GameFontHighlightSmall" }
    end
    card:SetScript("OnEnter", function(self)
        if self.onClick then
            self.hover:Show()
        end
        local spec = self.spec
        if not spec then
            return
        end
        local lines = {}
        if spec.copper ~= nil then
            lines[#lines + 1] = { text("finExact"), K.coins(spec.copper, { signed = spec.signed }) }
        end
        if spec.estimated then
            lines[#lines + 1] = text("finEstimateHint")
        end
        for _, line in ipairs(spec.tip or {}) do
            lines[#lines + 1] = line
        end
        if self.onClick then
            lines[#lines + 1] = "|cff999999" .. text("finClickHint") .. "|r"
        end
        K.tooltip(self, spec.label, lines, "ANCHOR_BOTTOM")
    end)
    card:SetScript("OnLeave", function(self)
        self.hover:Hide()
        K.hideTooltip()
    end)
    card:SetScript("OnClick", function(self)
        if self.onClick then
            self.onClick()
        end
    end)
    function card.Set(spec)
        card.spec = spec
        card.onClick = spec.onClick
        card:EnableMouse(true)
        card.label:SetText(spec.label or "")
        local width = (card.width or card:GetWidth()) - 24
        card.label:SetWidth(math.max(20, width))
        card.sub:SetWidth(math.max(20, width))
        card.sub:SetText(spec.sub or "")
        K.setColor(card.sub, spec.subColor or C.muted)
        card.value:ClearAllPoints()
        if options.compact then
            width = (card.width or card:GetWidth()) - 18
            card.label:SetWidth(math.max(20, width))
            local hint = (spec.sub and spec.sub ~= "") and math.ceil(card.sub:GetStringWidth()) + 2 or 0
            hint = math.min(hint, math.floor(width * 0.45))
            card.sub:SetWidth(math.max(1, hint))
            width = width - hint - (hint > 0 and 4 or 0)
            card.value:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 10, 7)
        else
            card.value:SetPoint("TOPLEFT", card, "TOPLEFT", 12, card.hero and -27 or -23)
        end
        if spec.copper ~= nil or spec.unknown then
            if spec.unknown or spec.copper == nil then
                card.value:SetFontObject(card.fonts[2])
                card.value:SetText("–")
                K.setColor(card.value, C.grey)
            else
                K.fitMoney(
                    card.value,
                    spec.copper,
                    width,
                    { fonts = card.fonts, signed = spec.signed, estimated = spec.estimated, prefix = spec.prefix }
                )
                K.setColor(card.value, spec.color)
            end
        else
            ui.fit(card.value, spec.text or "", width, card.fonts)
            K.setColor(card.value, spec.color)
        end
    end
    return card
end

-- Places cards in rows: as many per row as `minWidth` allows; a hero card spans two columns while there are three or
-- more per row. Returns the used height.
function K.layoutCards(cards, parent, x, y, width, options)
    options = options or {}
    local gap = L.gap
    local minWidth = options.minWidth or L.cardMinWidth
    local per = math.max(1, math.min(#cards, math.floor((width + gap) / (minWidth + gap))))
    local columnWidth = (width - gap * (per - 1)) / per
    local column, top, rowHeight = 0, y, 0
    local rows = {}
    for _, card in ipairs(cards) do
        local span = math.min(card.span or 1, per >= 3 and 2 or 1)
        if column + span > per then
            column, top = 0, top + rowHeight + gap
            rowHeight = 0
        end
        local height = card.hero and L.cardHero or L.card
        rowHeight = math.max(rowHeight, height)
        local w = span * columnWidth + (span - 1) * gap
        card:ClearAllPoints()
        card.width = w
        card:SetPoint("TOPLEFT", parent, "TOPLEFT", x + column * (columnWidth + gap), -top)
        card:SetSize(w, height)
        card.rowTop = top
        rows[#rows + 1] = card
        column = column + span
    end
    -- one height per row, so cards in a row end evenly
    for _, card in ipairs(rows) do
        local rowMax = 0
        for _, other in ipairs(rows) do
            if other.rowTop == card.rowTop then
                rowMax = math.max(rowMax, other:GetHeight())
            end
        end
        card:SetHeight(rowMax)
        card.value:ClearAllPoints()
    end
    return top + rowHeight - y, per
end

-- Empty states
-- ---------------------------------------------------------------------------------------------------------
-- empty.Set({ title, message, button = { text, onClick } }) or Set(nil) to hide
function K.empty(parent, iconPath)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetAllPoints()
    frame.icon = frame:CreateTexture(nil, "ARTWORK")
    frame.icon:SetSize(L.iconLarge + 8, L.iconLarge + 8)
    frame.icon:SetPoint("CENTER", frame, "CENTER", 0, 44)
    frame.icon:SetTexture(iconPath or "Interface\\Icons\\INV_Misc_Note_01")
    frame.icon:SetDesaturated(true)
    frame.icon:SetAlpha(0.55)
    frame.title = ui.text(frame, "GameFontNormal", "CENTER", C.gold)
    frame.title:SetWordWrap(true)
    frame.title:SetPoint("TOP", frame.icon, "BOTTOM", 0, -8)
    frame.message = ui.text(frame, "GameFontHighlight", "CENTER", C.text)
    frame.message:SetWordWrap(true)
    frame.message:SetPoint("TOP", frame.title, "BOTTOM", 0, -6)
    frame.button = ui.button(frame, { kind = "secondary" })
    frame.button:SetPoint("TOP", frame.message, "BOTTOM", 0, -12)
    frame.button:Hide()
    frame:Hide()
    function frame.Set(spec)
        if type(spec) == "string" then
            spec = { message = spec }
        end
        if not spec then
            frame:Hide()
            return
        end
        local width = math.max(120, math.min(440, (frame:GetWidth() or 300) - 40))
        frame.title:SetWidth(width)
        frame.title:SetText(spec.title or "")
        frame.title:SetShown(spec.title ~= nil)
        frame.message:SetWidth(width)
        frame.message:SetText(spec.message or "")
        frame.message:ClearAllPoints()
        frame.message:SetPoint("TOP", spec.title and frame.title or frame.icon, "BOTTOM", 0, -6)
        if spec.button then
            frame.button:SetText(spec.button[1])
            frame.button:SetScript("OnClick", spec.button[2])
            frame.button:Show()
        else
            frame.button:Hide()
        end
        frame:Show()
    end
    return frame
end

-- Search box with a short delay (no rebuild per key stroke). Returns the box; box.Value() is the lower-case query.
function K.search(parent, width, onChange)
    local box = CreateFrame("EditBox", nil, parent, "SearchBoxTemplate")
    box:SetSize(width, L.control - 4)
    box:SetAutoFocus(false)
    local token = 0
    box:HookScript("OnTextChanged", function(self, userInput)
        if userInput == false then
            return
        end
        token = token + 1
        local mine = token
        C_Timer.After(0.15, function()
            if mine == token and onChange then
                onChange(self:GetText() or "")
            end
        end)
    end)
    function box.Value()
        return ((box:GetText() or ""):lower())
    end
    function box.SetValue(value)
        box:SetText(value or "")
    end
    return box
end

-- Status chips
-- -----------------------------------------------------------------------------------------------------------
-- A level is never told by colour alone: each has its own symbol (check, hourglass question, triangle, cross, dash).
K.LEVELS = {
    ok = { color = C.green, icon = "Interface\\RaidFrame\\ReadyCheck-Ready" },
    info = { color = C.yellow, icon = "Interface\\RaidFrame\\ReadyCheck-Waiting" },
    warn = { color = C.orange, icon = "Interface\\DialogFrame\\DialogAlertIcon" },
    error = { color = C.red, icon = "Interface\\RaidFrame\\ReadyCheck-NotReady" },
    unknown = { color = C.grey, icon = "Interface\\RaidFrame\\ReadyCheck-Waiting", desaturate = true },
}
function K.chip(parent)
    local chip = CreateFrame("Button", nil, parent)
    chip:SetHeight(L.status - 4)
    chip.icon = chip:CreateTexture(nil, "ARTWORK")
    chip.icon:SetSize(14, 14)
    chip.icon:SetPoint("LEFT", 2, 0)
    chip.label = ui.text(chip, "GameFontHighlightSmall", "LEFT")
    chip.label:SetPoint("LEFT", chip.icon, "RIGHT", 4, 0)
    chip.hover = chip:CreateTexture(nil, "BACKGROUND")
    chip.hover:SetAllPoints()
    chip.hover:SetColorTexture(1, 1, 1, 0.06)
    chip.hover:Hide()
    chip:SetScript("OnEnter", function(self)
        if self.onClick then
            self.hover:Show()
        end
        if self.tipLines then
            K.tooltip(self, self.tipTitle, self.tipLines, "ANCHOR_TOP")
        end
    end)
    chip:SetScript("OnLeave", function(self)
        self.hover:Hide()
        K.hideTooltip()
    end)
    chip:SetScript("OnClick", function(self)
        if self.onClick then
            self.onClick()
        end
    end)
    -- Width of the chip for its text (measured, so a row of chips can be placed without overlap)
    function chip.Set(level, label, tipTitle, tipLines, onClick)
        local info = K.LEVELS[level] or K.LEVELS.unknown
        chip.icon:SetTexture(info.icon)
        chip.icon:SetDesaturated(info.desaturate == true)
        chip.label:SetText(label)
        K.setColor(chip.label, info.color)
        chip.tipTitle, chip.tipLines, chip.onClick = tipTitle, tipLines, onClick
        chip.level = level
        chip.natural = math.ceil(chip.label:GetStringWidth()) + 26
        chip:EnableMouse(true)
    end
    function chip.SetWidthTo(width)
        chip:SetWidth(width)
        chip.label:SetWidth(math.max(10, width - 24))
    end
    return chip
end

-- Navigation button
-- ---------------------------------------------------------------------------------------------------------
-- nav.Set(iconPath, label, description); nav.SetActive(flag); nav.SetCompact(flag)
function K.navButton(parent)
    local button = CreateFrame("Button", nil, parent)
    button:SetHeight(L.navRow)
    button.active = button:CreateTexture(nil, "BACKGROUND")
    button.active:SetAllPoints()
    button.active:SetColorTexture(0.62, 0.45, 0.1, 0.30)
    button.active:Hide()
    button.bar = button:CreateTexture(nil, "ARTWORK")
    button.bar:SetColorTexture(1, 0.82, 0, 1)
    button.bar:SetWidth(3)
    button.bar:SetPoint("TOPLEFT", 0, -3)
    button.bar:SetPoint("BOTTOMLEFT", 0, 3)
    button.bar:Hide()
    button.hover = button:CreateTexture(nil, "BACKGROUND")
    button.hover:SetAllPoints()
    button.hover:SetColorTexture(1, 1, 1, 0.07)
    button.hover:Hide()
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetSize(L.navIcon, L.navIcon)
    button.label = ui.text(button, "GameFontNormal", "LEFT", C.text)
    button.label:SetPoint("LEFT", button.icon, "RIGHT", 10, 0)
    button.label:SetPoint("RIGHT", button, "RIGHT", -6, 0)
    button.badge = ui.text(button, "GameFontNormalSmall", "RIGHT", C.orange)
    button:SetScript("OnEnter", function(self)
        self.hover:Show()
        K.tooltip(self, self.title, { self.description }, "ANCHOR_RIGHT")
    end)
    button:SetScript("OnLeave", function(self)
        self.hover:Hide()
        K.hideTooltip()
    end)
    function button.Set(texture, title, description)
        button.icon:SetTexture(texture)
        button.title, button.description = title, description
        button.label:SetText(title)
    end
    function button.SetActive(flag)
        button.activeState = flag
        button.active:SetShown(flag)
        button.bar:SetShown(flag)
        button.label:SetFontObject(flag and "GameFontHighlight" or "GameFontNormal")
        K.setColor(button.label, flag and C.white or C.gold)
        button.icon:SetDesaturated(false)
        button.icon:SetAlpha(flag and 1 or 0.85)
    end
    function button.SetCompact(flag)
        button.icon:ClearAllPoints()
        if flag then
            button.icon:SetPoint("CENTER", button, "CENTER", 1, 0)
        else
            button.icon:SetPoint("LEFT", button, "LEFT", 12, 0)
        end
        button.label:SetShown(not flag)
    end
    return button
end

-- Sorting
-- ---------------------------------------------------------------------------------------------------------------
-- Stable sort by a value getter; unknown values (nil) always go last, ties keep the earlier order.
function K.sort(list, getter, descending)
    -- the key of every row is read once (not twice per comparison): 50,000 bookings need about 800,000 comparisons
    local order, keys = {}, {}
    for index, row in ipairs(list) do
        order[row] = index
        keys[row] = getter(row)
    end
    table.sort(list, function(a, b)
        local x, y = keys[a], keys[b]
        if x == nil or y == nil then
            if x == nil and y == nil then
                return order[a] < order[b]
            end
            return x ~= nil
        end
        if x == y then
            return order[a] < order[b]
        end
        if descending then
            return x > y
        end
        return x < y
    end)
    return list
end
