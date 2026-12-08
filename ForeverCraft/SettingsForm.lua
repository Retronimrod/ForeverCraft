local _, addon = ...

-- Form layout for the settings window (and any other page that wants one): a vertical flow of sections and rows.
-- A row has the label (and an optional hint) on the left and its control on the right; the height of every row is
-- measured from the real text, so long translations and narrow windows never overlap or cut anything.
--
--   local flow = form.flow(parent)             flow:Add(frame, gapBefore)       flow:Layout(width) -> height
--   form.section(parent)                       .SetTitle(text) .SetScope(text)
--   form.row(parent, { control = frame, controlWidth = n, hint = true })     .label .hint .SetLabel(text)
--   form.checkRow / form.dropdownRow / form.sliderRow / form.buttonRow / form.note / form.readOnly
-- Every row has Measure(width); Layout calls it, so nothing needs a fixed height.

local ui = addon.ui
local F = {}
addon.form = F

local function layout() return ui.theme.layout end

-- text that wraps inside `width` and reports its real height
local function measured(fontString, width)
    fontString:SetWidth(math.max(20, width))
    local height = fontString:GetStringHeight() or 0
    if height <= 0 and (fontString:GetText() or "") ~= "" then height = 14 end
    return height
end
F.measured = measured

local function fontString(parent, template, r, g, b)
    local text = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    text:SetWordWrap(true)
    if r then text:SetTextColor(r, g, b) end
    return text
end
F.fontString = fontString

-- Flow ---------------------------------------------------------------------------------------------------------
function F.flow(parent)
    local flow = { parent = parent, items = {}, height = 0 }
    function flow:Add(frame, gapBefore)
        self.items[#self.items + 1] = { frame = frame, gap = gapBefore }
        return frame
    end
    function flow:Layout(width)
        width = width or self.width or parent:GetWidth() or 400
        self.width = width
        local y = 0
        for _, item in ipairs(self.items) do
            local frame = item.frame
            if not frame.hidden then
                if frame.Measure then frame.Measure(width) end
                y = y + (item.gap or layout().gap)
                frame:ClearAllPoints()
                frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
                frame:SetWidth(width)
                frame:Show()
                y = y + frame:GetHeight()
            else
                frame:Hide()
            end
        end
        self.height = y
        return y
    end
    return flow
end

-- Section: gold heading, optional scope tag on the right, a bronze rule underneath ----------------------------------
function F.section(parent)
    local section = CreateFrame("Frame", nil, parent)
    section.title = fontString(section, "GameFontNormal")
    section.title:SetWordWrap(false)
    section.scope = fontString(section, "GameFontDisableSmall")
    section.scope:SetJustifyH("RIGHT")
    section.scope:SetWordWrap(false)
    section.line = ui.divider(section)
    section.line:SetPoint("BOTTOMLEFT", 0, 0)
    section.line:SetPoint("BOTTOMRIGHT", 0, 0)
    function section.SetTitle(_, text) section.title:SetText(text or "") end
    function section.SetScope(_, text) section.scope:SetText(text or "") end
    function section.Measure(width)
        section.scope:ClearAllPoints()
        section.scope:SetPoint("BOTTOMRIGHT", section, "BOTTOMRIGHT", 0, 6)
        local scopeWidth = (section.scope:GetText() or "") ~= "" and math.ceil(section.scope:GetStringWidth()) + 8 or 0
        section.title:ClearAllPoints()
        section.title:SetPoint("BOTTOMLEFT", section, "BOTTOMLEFT", 0, 6)
        section.title:SetWidth(math.max(40, width - scopeWidth))
        section:SetHeight(26)
    end
    section:SetHeight(26)
    return section
end

-- Plain wrapped text (group description, notes) ------------------------------------------------------------------
function F.note(parent, template, r, g, b)
    local frame = CreateFrame("Frame", nil, parent)
    frame.text = fontString(frame, template or "GameFontHighlightSmall", r or 0.80, g or 0.72, b or 0.59)
    frame.text:SetPoint("TOPLEFT", 0, 0)
    function frame.SetText(_, text) frame.text:SetText(text or ""); frame.hidden = (text or "") == "" end
    function frame.Measure(width)
        local height = measured(frame.text, width)
        frame:SetHeight(math.max(1, math.ceil(height)))
    end
    frame:SetHeight(14)
    return frame
end

-- Row: label left, control right ----------------------------------------------------------------------------------
-- opts.control: a frame (given its size by the caller or opts.controlWidth/controlHeight)
-- opts.stack: always put the control under the label (wide controls)
function F.row(parent, opts)
    opts = opts or {}
    local L = layout()
    local row = CreateFrame("Frame", nil, parent)
    row:EnableMouse(true)
    row.hover = row:CreateTexture(nil, "BACKGROUND")
    row.hover:SetAllPoints()
    row.hover:SetColorTexture(ui.theme.hover[1], ui.theme.hover[2], ui.theme.hover[3], 0.10)
    row.hover:Hide()
    row.label = fontString(row, "GameFontHighlight")
    row.hint = fontString(row, "GameFontHighlightSmall", 0.68, 0.64, 0.56)
    row.control = opts.control
    row.controlWidth = opts.controlWidth
    if row.control then row.control:SetParent(row) end

    function row.SetLabel(_, text) row.label:SetText(text or "") end
    function row.SetHint(_, text) row.hint:SetText(text or "") end
    -- a row that cannot be used right now says why (tooltip) and looks dimmed
    function row.SetUnavailable(_, reason)
        row.reason = reason
        row.label:SetTextColor(reason and 0.62 or 1, reason and 0.58 or 1, reason and 0.52 or 1)
        local control = row.control
        if control and control.SetEnabled then control:SetEnabled(not reason) end
    end

    function row.Measure(width)
        local control = row.control
        local controlWidth = control and (row.controlWidth or control:GetWidth() or 0) or 0
        local controlHeight = control and (row.controlHeight or control:GetHeight() or 0) or 0
        local pad = 4
        local labelWidth = width - controlWidth - L.gap * 2 - 4
        local stacked = control and (opts.stack or row.forceStack or labelWidth < L.minLabel)
        if not control or stacked then labelWidth = width - 4 end
        local labelHeight = (row.label:GetText() or "") ~= "" and measured(row.label, labelWidth) or 0
        local hintHeight = (row.hint:GetText() or "") ~= "" and measured(row.hint, labelWidth) or 0
        local textHeight = labelHeight + (hintHeight > 0 and (hintHeight + (labelHeight > 0 and 2 or 0)) or 0)
        local height
        row.label:ClearAllPoints()
        row.hint:ClearAllPoints()
        if control then control:ClearAllPoints() end
        if stacked then
            height = pad + textHeight + (textHeight > 0 and L.gap or 0) + controlHeight + pad
            row.label:SetPoint("TOPLEFT", 4, -pad)
            row.hint:SetPoint("TOPLEFT", 4, -pad - labelHeight - (labelHeight > 0 and 2 or 0))
            control:SetPoint("TOPLEFT", opts.stackIndent or 4, -(pad + textHeight + (textHeight > 0 and L.gap or 0)))
            row.control:SetWidth(math.min(controlWidth, width - 8))
        else
            height = math.max(L.row, textHeight + 2 * pad, controlHeight + 2 * pad)
            row.label:SetPoint("TOPLEFT", 4, -(height - textHeight) / 2)
            row.hint:SetPoint("TOPLEFT", 4, -(height - textHeight) / 2 - labelHeight - (labelHeight > 0 and 2 or 0))
            if control then control:SetPoint("TOPRIGHT", row, "TOPRIGHT", -2, -(height - controlHeight) / 2) end
        end
        row.stacked = stacked
        row:SetHeight(math.ceil(height))
    end

    -- one tooltip for the row and its control: what it does, who it applies to, why it is unavailable
    function row.SetTip(_, build)
        row.tipBuilder = build
    end
    local function show(self)
        row.hover:Show()
        if not row.tipBuilder then return end
        local title, body, extra = row.tipBuilder()
        if not title then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 0.82, 0)
        if body and body ~= "" then GameTooltip:AddLine(body, 1, 1, 1, true) end
        for _, line in ipairs(extra or {}) do
            GameTooltip:AddLine(line[1], line[2] or 0.68, line[3] or 0.68, line[4] or 0.68, true)
        end
        if row.reason then GameTooltip:AddLine(row.reason, 1, 0.55, 0.45, true) end
        GameTooltip:Show()
    end
    local function hide()
        if row.MouseIsOver and row:MouseIsOver() then return end
        row.hover:Hide()
        GameTooltip:Hide()
    end
    row:SetScript("OnEnter", show)
    row:SetScript("OnLeave", hide)
    local control = row.control
    if control and control.HookScript and control.GetObjectType and control:GetObjectType() ~= "Button" then
        row.control:HookScript("OnEnter", show)
        row.control:HookScript("OnLeave", hide)
    end
    row:SetHeight(L.row)
    return row
end

-- Check box on the right of its label ---------------------------------------------------------------------------
function F.checkRow(parent)
    local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    check:SetSize(26, 26)
    local row = F.row(parent, { control = check })
    row.controlWidth, row.controlHeight = 26, 26
    row.check = check
    check:HookScript("OnEnter", function() row.hover:Show() end)
    check:HookScript("OnLeave", function() if not (row.MouseIsOver and row:MouseIsOver()) then row.hover:Hide() end end)
    -- the whole row is clickable, not just the small box
    row:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" and check:IsEnabled() then check:Click() end
    end)
    return row
end

-- Dropdown (the client's own dropdown, the same as the finance and offer windows use) --------------------------------
function F.dropdownRow(parent, opts)
    local menu = addon.ledger.dropdown(parent, opts.width or 220, opts.options, opts.isSelected, opts.select)
    menu:SetHeight(26)
    local row = F.row(parent, { control = menu })
    row.controlWidth, row.controlHeight = opts.width or 220, 26
    row.menu = menu
    return row
end

-- Slider with discrete steps and a value label ------------------------------------------------------------------------
-- opts: min, max, step, format(value) -> text, get() -> value, set(value), width
function F.slider(parent, opts)
    local frame = CreateFrame("Frame", nil, parent)
    local width = opts.width or 230
    frame:SetSize(width, 26)
    frame.value = fontString(frame, "GameFontHighlight")
    frame.value:SetJustifyH("RIGHT")
    frame.value:SetWordWrap(false)
    frame.value:SetPoint("RIGHT", 0, 0)
    frame.value:SetWidth(54)
    local slider = CreateFrame("Slider", nil, frame)
    slider:SetOrientation("HORIZONTAL")
    slider:SetPoint("LEFT", 0, 0)
    slider:SetSize(width - 62, 18)
    slider:SetMinMaxValues(opts.min, opts.max)
    slider:SetValueStep(opts.step or 1)
    if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
    slider.track = slider:CreateTexture(nil, "BACKGROUND")
    slider.track:SetPoint("LEFT", 0, 0)
    slider.track:SetPoint("RIGHT", 0, 0)
    slider.track:SetHeight(4)
    slider.track:SetColorTexture(0.05, 0.035, 0.02, 1)
    slider.fill = slider:CreateTexture(nil, "BORDER")
    slider.fill:SetPoint("LEFT", 0, 0)
    slider.fill:SetHeight(4)
    slider.fill:SetColorTexture(0.85, 0.64, 0.33, 1)
    slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    local thumb = slider:GetThumbTexture()
    if thumb then thumb:SetSize(20, 26) end
    -- the discrete steps: one tick per value, so the control shows what it can be set to
    slider.ticks = {}
    local steps = math.floor(((opts.max - opts.min) / (opts.step or 1)) + 0.5)
    for index = 0, steps do
        local tick = slider:CreateTexture(nil, "ARTWORK")
        tick:SetSize(1, 8)
        tick:SetColorTexture(0.57, 0.41, 0.24, 0.9)
        slider.ticks[index + 1] = tick
    end
    local function place()
        local usable = math.max(1, slider:GetWidth() - 20)
        for index, tick in ipairs(slider.ticks) do
            tick:ClearAllPoints()
            tick:SetPoint("CENTER", slider, "LEFT", 10 + usable * (index - 1) / math.max(1, steps), 0)
        end
    end
    local function refresh(value)
        value = value or opts.get()
        frame.value:SetText(opts.format and opts.format(value) or tostring(value))
        local fraction = (value - opts.min) / math.max(1e-9, opts.max - opts.min)
        slider.fill:SetWidth(math.max(1, (slider:GetWidth() - 20) * fraction + 10))
    end
    slider:SetScript("OnValueChanged", function(_, value, user)
        value = math.floor(value / (opts.step or 1) + 0.5) * (opts.step or 1)
        refresh(value)
        if user ~= false and not frame.syncing then opts.set(value) end
    end)
    function frame.Sync()
        frame.syncing = true
        slider:SetValue(opts.get())
        frame.syncing = false
        place()
        refresh()
    end
    frame.slider = slider
    slider:HookScript("OnSizeChanged", place)
    return frame
end

function F.sliderRow(parent, opts)
    local control = F.slider(parent, opts)
    local row = F.row(parent, { control = control })
    row.controlWidth, row.controlHeight = opts.width or 230, 26
    row.slider = control
    return row
end

-- Row with one or more action buttons on the right (buttons only for real actions) ---------------------------------
function F.buttonRow(parent, buttons, opts)
    local holder = CreateFrame("Frame", nil, parent)
    local width = 0
    for index, button in ipairs(buttons) do
        button:SetParent(holder)
        button:ClearAllPoints()
        if index == 1 then button:SetPoint("LEFT", holder, "LEFT", 0, 0)
        else button:SetPoint("LEFT", buttons[index - 1], "RIGHT", layout().gap, 0) end
    end
    -- natural width of the buttons; with `maxWidth` (the room there is) a long text wraps instead of being cut
    function holder.Fit(maxWidth)
        width = 0
        local height = ui.theme.button.height
        local each = maxWidth and math.floor((maxWidth - (#buttons - 1) * layout().gap) / #buttons) or nil
        for index, button in ipairs(buttons) do
            if button.Fit and not button.fixedWidth then button.Fit(opts and opts.minWidth, each) end
            width = width + button:GetWidth() + (index > 1 and layout().gap or 0)
            height = math.max(height, button:GetHeight() or 0)
        end
        holder:SetSize(math.max(1, width), height)
        return width, height
    end
    holder.Fit()
    local row = F.row(parent, { control = holder, stack = opts and opts.stack })
    local measure = row.Measure
    row.Measure = function(rowWidth)
        local natural = holder.Fit()
        local controlWidth, controlHeight = natural, holder:GetHeight()
        -- no room next to the label: the buttons go under it, and wrap if even that is too narrow
        local label = (row.label:GetText() or "") ~= ""
        if natural > rowWidth - 8 or (label and natural > rowWidth - layout().minLabel - 2 * layout().gap - 4) then
            row.forceStack = true
            controlWidth, controlHeight = holder.Fit(rowWidth - 8)
        else
            row.forceStack = false
        end
        row.controlWidth, row.controlHeight = controlWidth, controlHeight
        measure(rowWidth)
    end
    row.buttons = buttons
    return row
end

-- Read-only value (detected values, key binding in use, ...) ---------------------------------------------------------
function F.readOnly(parent, width)
    local value = fontString(parent, "GameFontNormal", 0.95, 0.9, 0.78)
    value:SetJustifyH("RIGHT")
    value:SetWordWrap(true)
    value:SetJustifyV("MIDDLE")
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(width or 220, 22)
    value:SetParent(holder)
    value:SetAllPoints(holder)
    holder.value = value
    local row = F.row(parent, { control = holder })
    row.controlWidth, row.controlHeight = width or 220, 22
    -- a detected value that is longer than its column wraps; the row grows with it (relayout measures real text)
    function row.SetValue(_, text)
        value:SetText(text or "")
        local needed = math.ceil(value:GetStringHeight() or 0)
        row.controlHeight = math.max(22, needed + 4)
        holder:SetHeight(row.controlHeight)
    end
    return row
end
