local _, addon = ...

-- A window with a scrollable, selectable, read-only text, for reports the player copies out (layout report, auction
-- house diagnosis). Movable through the window manager; buttons along the bottom are given by the caller.

function addon.CreateReportWindow(spec)
    local window = CreateFrame("Frame", nil, UIParent, "PortraitFrameTemplate")
    window:SetSize(spec.width, spec.height)
    window:SetPoint("CENTER")
    window:SetFrameStrata("FULLSCREEN_DIALOG")
    window:SetFrameLevel(600)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    addon.ui.brandPortrait(window)
    window.hint = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    window.hint:SetPoint("TOPLEFT", 64, -34)
    window.hint:SetPoint("TOPRIGHT", -16, -34)

    local bottom = spec.buttons and 44 or 14
    local scroll = CreateFrame("ScrollFrame", nil, window, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, -64)
    scroll:SetPoint("BOTTOMRIGHT", -34, bottom)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject("GameFontHighlightSmall")
    edit:SetWidth(spec.width - 55)
    edit:SetScript("OnEscapePressed", function() window:Hide() end)
    -- read only: typing restores the report
    edit:SetScript("OnTextChanged", function(self, user)
        if user then self:SetText(window.report) end
    end)
    scroll:SetScrollChild(edit)
    window:SetScript("OnSizeChanged", function(self, width)
        if width and width > 100 then self.edit:SetWidth(width - 55) end
    end)
    window.edit = edit

    function window.selectAll()
        window.edit:SetFocus()
        window.edit:HighlightText()
    end

    local previous
    for _, entry in ipairs(spec.buttons or {}) do
        local button = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
        button:SetSize(entry.width or 120, 24)
        button:SetText(entry.text)
        button:SetScript("OnClick", function() entry.onClick(window) end)
        if previous then button:SetPoint("LEFT", previous, "RIGHT", 6, 0)
        else button:SetPoint("BOTTOMLEFT", 14, 12) end
        previous = button
    end

    function window.setReport(title, hint, report)
        window.report = report
        window:SetTitle(addon.HeaderTitle and addon.HeaderTitle(title) or title)
        window.hint:SetText(hint)
        window.edit:SetText(report)
    end
    return window
end
