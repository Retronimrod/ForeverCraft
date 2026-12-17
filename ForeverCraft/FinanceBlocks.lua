local _, addon = ...

-- Smaller building blocks of the finance pages (0.1.229): scrolling page host, dropdown with a short button text,
-- label/value list, mini lists, category bars and an information note. Same rule as FinanceKit: explicit widths in,
-- used height out, no reading back of sizes from frames that were just anchored.

local ui, K = addon.ui, addon.fin
local L, C = K.L, K.c

-- Scrolling page host: the outer frame is the scroll frame, `content` is where a page puts its blocks. The room of the
-- scroll bar is always reserved, so the content width never changes while the content grows.
function K.scrollPage(parent)
    local host = {}
    host.frame = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    host.content = CreateFrame("Frame", nil, host.frame)
    host.content:SetSize(1, 1)
    host.frame:SetScrollChild(host.content)
    if addon.HideUnusedScrollbar then
        addon.HideUnusedScrollbar(host.frame)
    end
    host.frame:EnableMouseWheel(true)
    -- width and height of the area; returns the width the content can use
    function host.Layout(width, height, top)
        host.frame:ClearAllPoints()
        host.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(top or 0))
        host.width = math.max(200, width - L.scrollbar)
        host.frame:SetSize(host.width, height)
        host.content:SetWidth(host.width)
        host.height = height
        return host.width
    end
    -- the content is `used` units high (a page that is shorter than the area still fills the area)
    function host.SetUsed(used)
        host.content:SetHeight(math.max(used, host.height or 1))
        host.used = used
    end
    function host.ScrollTop()
        host.frame:SetVerticalScroll(0)
    end
    return host
end

-- Dropdown: the client's menu button with radio entries; the button can show a shorter text than the menu entry.
-- options() -> { {value, menuLabel}... }; buttonText() -> text for the closed button (optional, needs OverrideText)
function K.dropdown(parent, width, options, isSelected, select, buttonText)
    local control = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
    control:SetWidth(width)
    control:SetupMenu(function(_, root)
        for _, option in ipairs(options()) do
            root:CreateRadio(option[2], function()
                return isSelected(option[1])
            end, function()
                select(option[1])
            end, option[1])
        end
    end)
    function control.Sync()
        if control.GenerateMenu then
            control:GenerateMenu()
        end
        if buttonText and control.OverrideText then
            control:OverrideText(buttonText())
        end
    end
    control.kind = "dropdown"
    return control
end

-- Information note: a thin bronze bar and wrapped muted text. note.Place(x, y, width, text) returns the height.
function K.note(parent)
    local note = CreateFrame("Frame", nil, parent)
    note.bar = note:CreateTexture(nil, "ARTWORK")
    note.bar:SetColorTexture(C.bronze[1], C.bronze[2], C.bronze[3], 0.9)
    note.bar:SetWidth(2)
    note.bar:SetPoint("TOPLEFT", 0, 0)
    note.bar:SetPoint("BOTTOMLEFT", 0, 0)
    note.text = ui.text(note, "GameFontHighlightSmall", "LEFT", C.muted)
    note.text:SetWordWrap(true)
    note.text:SetPoint("TOPLEFT", 10, -2)
    function note.Place(x, y, width, message)
        note:ClearAllPoints()
        note:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
        note.text:SetWidth(width - 12)
        note.text:SetText(message or "")
        local height = math.max(16, math.ceil(note.text:GetStringHeight() or 14)) + 4
        note:SetSize(width, height)
        note:Show()
        return height
    end
    return note
end

-- Label / value list (key figures). Rows are created on demand; Set(rows) with
-- { label, value | copper, color, signed, estimated, tip = {lines}, onClick }.
-- list.Layout(x, y, width) places and returns the height.
function K.figureList(parent)
    local list = { rows = {}, data = {} }
    list.frame = K.surface(parent)
    list.title = ui.heading(list.frame, "GameFontNormal")
    list.title:SetPoint("TOPLEFT", 12, -9)
    list.line = ui.divider(list.frame)
    local function row(index)
        local item = list.rows[index]
        if item then
            return item
        end
        item = CreateFrame("Button", nil, list.frame)
        item.label = ui.text(item, "GameFontHighlightSmall", "LEFT", C.text)
        item.label.truncates = true -- a long name ends in "..." by design (the tooltip has it in full)
        item.label:SetWordWrap(true)
        item.value = ui.text(item, "GameFontHighlight", "RIGHT")
        item.hover = item:CreateTexture(nil, "BACKGROUND")
        item.hover:SetAllPoints()
        item.hover:SetColorTexture(1, 1, 1, 0.05)
        item.hover:Hide()
        item:SetScript("OnEnter", function(self)
            self.hover:Show()
            if self.spec and (self.spec.tip or self.spec.copper ~= nil) then
                local lines = {}
                if self.spec.copper ~= nil then
                    lines[#lines + 1] = { K.text("finExact"), K.coins(self.spec.copper, { signed = self.spec.signed }) }
                end
                for _, line in ipairs(self.spec.tip or {}) do
                    lines[#lines + 1] = line
                end
                K.tooltip(self, self.spec.label, lines, "ANCHOR_RIGHT")
            end
        end)
        item:SetScript("OnLeave", function(self)
            self.hover:Hide()
            K.hideTooltip()
        end)
        item:SetScript("OnClick", function(self)
            if self.spec and self.spec.onClick then
                self.spec.onClick()
            end
        end)
        list.rows[index] = item
        return item
    end
    function list.Set(title, rows)
        list.heading, list.data = title, rows or {}
    end
    function list.Layout(x, y, width)
        local frame = list.frame
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
        list.title:SetText(list.heading or "")
        list.title:SetWidth(width - 24)
        list.line:ClearAllPoints()
        list.line:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -30)
        list.line:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -30)
        local top, inner = 36, width - 24
        for index, spec in ipairs(list.data) do
            local item = row(index)
            item.spec = spec
            if spec.copper ~= nil or spec.unknown then
                if spec.unknown or spec.copper == nil then
                    item.value:SetText("–")
                else
                    item.value:SetFontObject("GameFontHighlight")
                    K.fitMoney(
                        item.value,
                        spec.copper,
                        math.floor(inner * 0.55),
                        { signed = spec.signed, estimated = spec.estimated }
                    )
                end
            else
                item.value:SetFontObject("GameFontHighlight")
                item.value:SetText(spec.text or "")
            end
            K.setColor(item.value, spec.unknown and C.grey or spec.color)
            local valueWidth = math.min(math.ceil(item.value:GetStringWidth()) + 4, math.floor(inner * 0.62))
            item.value:ClearAllPoints()
            item.value:SetPoint("TOPRIGHT", item, "TOPRIGHT", 0, 0)
            item.value:SetWidth(valueWidth)
            item.label:ClearAllPoints()
            item.label:SetPoint("TOPLEFT", item, "TOPLEFT", 0, -2)
            item.label:SetWidth(math.max(40, inner - valueWidth - 10))
            item.label:SetText(spec.label or "")
            item.value:SetHeight(18)
            local height = math.max(L.rowCompact, math.ceil(item.label:GetStringHeight()) + 6)
            item:ClearAllPoints()
            item:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -top)
            item:SetSize(inner, height)
            item:EnableMouse(spec.tip ~= nil or spec.copper ~= nil or spec.onClick ~= nil)
            item:Show()
            top = top + height
        end
        for index = #list.data + 1, #list.rows do
            list.rows[index]:Hide()
        end
        local height = top + 8
        frame:SetSize(width, height)
        frame:Show()
        return height
    end
    return list
end

-- Mini list: a titled surface with up to N lines: icon, text, value. Set(title, rows, emptyText) with
-- rows { icon, text, value = text | copper, color, tip, onClick, link }.
function K.miniList(parent)
    local list = { rows = {}, data = {} }
    list.frame = K.surface(parent)
    list.title = ui.heading(list.frame, "GameFontNormal")
    list.title:SetPoint("TOPLEFT", 12, -9)
    list.empty = ui.text(list.frame, "GameFontHighlightSmall", "LEFT", C.muted)
    list.empty:SetWordWrap(true)
    list.line = ui.divider(list.frame)
    local ROW = 22
    local function row(index)
        local item = list.rows[index]
        if item then
            return item
        end
        item = CreateFrame("Button", nil, list.frame)
        item.icon = item:CreateTexture(nil, "ARTWORK")
        item.icon:SetSize(L.icon, L.icon)
        item.icon:SetPoint("LEFT", 0, 0)
        item.text = ui.text(item, "GameFontHighlightSmall", "LEFT", C.text)
        item.text.truncates = true
        item.value = ui.text(item, "GameFontHighlightSmall", "RIGHT")
        item.hover = item:CreateTexture(nil, "BACKGROUND")
        item.hover:SetAllPoints()
        item.hover:SetColorTexture(1, 1, 1, 0.05)
        item.hover:Hide()
        item:SetScript("OnEnter", function(self)
            self.hover:Show()
            local spec = self.spec
            if spec and spec.link then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetHyperlink(spec.link)
                GameTooltip:Show()
            elseif spec and spec.tip then
                K.tooltip(self, spec.text, spec.tip, "ANCHOR_RIGHT")
            end
        end)
        item:SetScript("OnLeave", function(self)
            self.hover:Hide()
            K.hideTooltip()
        end)
        item:SetScript("OnClick", function(self)
            if self.spec and self.spec.onClick then
                self.spec.onClick()
            end
        end)
        list.rows[index] = item
        return item
    end
    function list.Set(title, rows, emptyText)
        list.heading, list.data, list.emptyText = title, rows or {}, emptyText
    end
    function list.Layout(x, y, width, maxRows)
        local frame = list.frame
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
        list.title:SetText(list.heading or "")
        list.title:SetWidth(width - 24)
        list.line:ClearAllPoints()
        list.line:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -30)
        list.line:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -30)
        local top, inner = 36, width - 24
        local shown = math.min(#list.data, maxRows or 5)
        for index = 1, shown do
            local spec = list.data[index]
            local item = row(index)
            item.spec = spec
            item.icon:SetTexture(spec.icon or "Interface\\Icons\\INV_Misc_Coin_04")
            if spec.copper ~= nil then
                item.value:SetFontObject("GameFontHighlightSmall")
                K.fitMoney(
                    item.value,
                    spec.copper,
                    math.floor(inner * 0.5),
                    { signed = spec.signed, estimated = spec.estimated }
                )
            else
                item.value:SetText(spec.value or "")
            end
            K.setColor(item.value, spec.color)
            local valueWidth = math.min(math.ceil(item.value:GetStringWidth()) + 4, math.floor(inner * 0.55))
            item.value:ClearAllPoints()
            item.value:SetPoint("RIGHT", item, "RIGHT", 0, 0)
            item.value:SetWidth(valueWidth)
            item.text:ClearAllPoints()
            item.text:SetPoint("LEFT", item, "LEFT", L.icon + 6, 0)
            item.text:SetWidth(math.max(30, inner - valueWidth - L.icon - 14))
            item.text:SetText(spec.text or "")
            item:ClearAllPoints()
            item:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -top)
            item:SetSize(inner, ROW)
            item:EnableMouse(true)
            item:Show()
            top = top + ROW
        end
        for index = shown + 1, #list.rows do
            list.rows[index]:Hide()
        end
        list.empty:ClearAllPoints()
        if shown == 0 then
            list.empty:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -top)
            list.empty:SetWidth(inner)
            list.empty:SetText(list.emptyText or "")
            list.empty:Show()
            top = top + math.ceil(list.empty:GetStringHeight()) + 2
        else
            list.empty:Hide()
        end
        local height = top + 10
        frame:SetSize(width, height)
        frame:Show()
        return height
    end
    return list
end

-- Category bars (income sources / expense categories): icon, name, amount, share bar. Clicking a row selects the
-- category (the bookings below filter to it). list.Set({ {category, label, copper, share, count, icon} }, selected)
function K.categoryList(parent, color, onSelect)
    local list = { rows = {} }
    local ROW = 36
    local function row(index)
        local item = list.rows[index]
        if item then
            return item
        end
        item = CreateFrame("Button", nil, parent)
        item.icon = item:CreateTexture(nil, "ARTWORK")
        item.icon:SetSize(L.icon, L.icon)
        item.icon:SetPoint("TOPLEFT", 4, -3)
        item.name = ui.text(item, "GameFontHighlightSmall", "LEFT", C.text)
        item.name.truncates = true
        item.amount = ui.text(item, "GameFontHighlightSmall", "RIGHT")
        item.percent = ui.text(item, "GameFontNormalSmall", "RIGHT", C.muted)
        item.track = item:CreateTexture(nil, "ARTWORK")
        item.track:SetColorTexture(1, 1, 1, 0.08)
        item.fill = item:CreateTexture(nil, "OVERLAY")
        item.selected = item:CreateTexture(nil, "BACKGROUND")
        item.selected:SetAllPoints()
        item.selected:SetColorTexture(C.selected[1], C.selected[2], C.selected[3], C.selected[4])
        item.hover = item:CreateTexture(nil, "BACKGROUND")
        item.hover:SetAllPoints()
        item.hover:SetColorTexture(1, 1, 1, 0.05)
        item.hover:Hide()
        item:SetScript("OnEnter", function(self)
            self.hover:Show()
            local e = self.entry
            if e then
                K.tooltip(self, e.label, {
                    { K.text("finExact"), K.coins(e.copper) },
                    { K.text("finShare"), ("%.1f %%"):format(e.share * 100) },
                    { K.text("finCount"), tostring(e.count or 0) },
                    e.note,
                }, "ANCHOR_RIGHT")
            end
        end)
        item:SetScript("OnLeave", function(self)
            self.hover:Hide()
            K.hideTooltip()
        end)
        item:SetScript("OnClick", function(self)
            if onSelect and self.entry then
                onSelect(self.entry.category)
            end
        end)
        list.rows[index] = item
        return item
    end
    function list.Layout(x, y, width, entries, selected)
        local top = y
        for index, entry in ipairs(entries) do
            local item = row(index)
            item.entry = entry
            item:ClearAllPoints()
            item:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -top)
            item:SetSize(width, ROW)
            item.icon:SetTexture(entry.icon)
            item.selected:SetShown(selected == entry.category)
            item.amount:SetFontObject("GameFontHighlightSmall")
            K.fitMoney(item.amount, entry.copper, math.floor(width * 0.45), {})
            local amountWidth = math.min(math.ceil(item.amount:GetStringWidth()) + 4, math.floor(width * 0.5))
            item.amount:ClearAllPoints()
            item.amount:SetPoint("TOPRIGHT", item, "TOPRIGHT", -6, -4)
            item.amount:SetWidth(amountWidth)
            item.name:ClearAllPoints()
            item.name:SetPoint("TOPLEFT", item, "TOPLEFT", L.icon + 12, -5)
            item.name:SetWidth(math.max(30, width - amountWidth - L.icon - 26))
            item.name:SetText(entry.label)
            item.percent:ClearAllPoints()
            item.percent:SetPoint("BOTTOMRIGHT", item, "BOTTOMRIGHT", -6, 4)
            item.percent:SetWidth(40)
            item.percent:SetText(("%.0f %%"):format(entry.share * 100))
            local trackWidth = math.max(20, width - L.icon - 12 - 52)
            item.track:ClearAllPoints()
            item.track:SetPoint("BOTTOMLEFT", item, "BOTTOMLEFT", L.icon + 12, 6)
            item.track:SetSize(trackWidth, 6)
            item.fill:ClearAllPoints()
            item.fill:SetPoint("BOTTOMLEFT", item, "BOTTOMLEFT", L.icon + 12, 6)
            item.fill:SetSize(math.max(2, trackWidth * math.min(1, entry.share)), 6)
            item.fill:SetColorTexture(color[1], color[2], color[3], 0.95)
            item:EnableMouse(true)
            item:Show()
            top = top + ROW
        end
        for index = #entries + 1, #list.rows do
            list.rows[index]:Hide()
        end
        return top - y
    end
    list.ROW = ROW
    return list
end

-- Titled surface: the frame of a chart or a block, with the gold title at the top left and a thin line below it.
-- panel.Place(x, y, width, height, title) positions it; the area under the title is panel.inner (x = 8, y = -34).
function K.panel(parent)
    local panel = K.surface(parent)
    panel.heading = ui.heading(panel, "GameFontNormal")
    panel.heading:SetPoint("TOPLEFT", 12, -9)
    panel.line = ui.divider(panel)
    panel.line:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -30)
    panel.line:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, -30)
    function panel.Place(x, y, width, height, title)
        panel:ClearAllPoints()
        panel:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
        panel:SetSize(width, height)
        panel.heading:SetWidth(math.max(40, width - 24))
        panel.heading:SetText(title or "")
        panel:Show()
    end
    return panel
end

-- Controls in a row that wraps: list of { control, width }. A button grows with its text (a translation is never cut
-- off),
-- so its real width is read after the width is set; the wrap decision uses the real widths. Returns the bottom y.
function K.flowControls(parent, list, x0, y, width)
    local x, rowTop = 0, y
    for _, entry in ipairs(list) do
        local control, w = entry[1], entry[2]
        control:SetWidth(w)
        if control.kind ~= "dropdown" then
            w = math.max(w, control:GetWidth() or w)
        end
        if x > 0 and x + w > width then
            x, rowTop = 0, rowTop + L.control + 6
        end
        control:ClearAllPoints()
        control:SetPoint("TOPLEFT", parent, "TOPLEFT", x0 + x, -rowTop)
        if control.kind ~= "dropdown" and control.SetHeight then
            control:SetHeight(L.control - 2)
        end
        control:Show()
        x = x + w + L.gap
    end
    return rowTop + L.control
end

-- Category icons and names of the money flow (one place for the overview, income, expense and transaction pages)
K.UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_Coin_04"
K.categoryIcons = {
    quest = "Interface\\GossipFrame\\ActiveQuestIcon",
    loot = "Interface\\Icons\\INV_Misc_Bag_10",
    vendor = "Interface\\GossipFrame\\VendorGossipIcon",
    auction = "Interface\\Icons\\INV_Misc_Coin_03",
    auctionFee = "Interface\\Icons\\INV_Misc_Coin_06",
    trade = "Interface\\Icons\\INV_Misc_Bag_07",
    mail = "Interface\\Icons\\INV_Letter_15",
    refund = "Interface\\Icons\\INV_Misc_Coin_02",
    guildbank = "Interface\\Icons\\INV_Box_04",
    classTrainer = "Interface\\GossipFrame\\TrainerGossipIcon",
    professionTrainer = "Interface\\GossipFrame\\TrainerGossipIcon",
    repair = "Interface\\Icons\\Trade_BlackSmithing",
    flight = "Interface\\GossipFrame\\TaxiGossipIcon",
    bank = "Interface\\GossipFrame\\BankerGossipIcon",
    talent = "Interface\\Icons\\INV_Misc_Book_09",
    transfer = "Interface\\Icons\\INV_Letter_15",
    otherIncome = "Interface\\Icons\\INV_Misc_Coin_04",
    otherExpense = "Interface\\Icons\\INV_Misc_Coin_04",
    untracked = "Interface\\Icons\\INV_Misc_Coin_04",
}
function K.categoryIcon(category)
    return K.categoryIcons[category] or K.UNKNOWN_ICON
end
function K.categoryLabel(category)
    return K.text("financeCategory_" .. tostring(category))
end
