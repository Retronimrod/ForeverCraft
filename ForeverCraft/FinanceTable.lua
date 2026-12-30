local _, addon = ...

-- Virtual sortable table of the finance window (0.1.229). Only the rows that fit are real frames; scrolling and
-- sorting change what they show. Columns have a minimum width, a flex share and a priority: when the window is too
-- narrow the columns of the highest priority number give way first (priority 0 never does). The table never creates
-- frames per data row and never sorts by itself: the owner sorts its list when the data or the sort key changes and
-- hands it over with SetData, so scrolling costs nothing but repainting a screenful of rows.

local ui, K = addon.ui, addon.fin
local L, C = K.L, K.c
local COLUMN_GAP = 6
local SIDE = 6

-- spec: columns, rowHeight, sortKey, descending, onSort(key, descending), onSelect(row), isSelected(row),
-- tooltip(owner, row), emptyIcon
-- optional (0.1.231, used by the crafting board): fitHeaders (a column is never narrower than its own heading, so a
-- heading is not cut to "Me..."), cellSize (font size of the cells), stripe (alpha of every second row), selectedColor
-- column: id, title, justify, min, max, flex, priority, sortable (default true), icon (item icon before the text),
--   text(row), money(row) -> copper (nil = unknown), signed, color(row) -> colour, tip (header tooltip line)
--   glyph(row) -> texture path (0.1.231): a small picture centred in the cell instead of text, glyphSize (default 18)
function K.table(parent, spec)
    local t = {
        cols = spec.columns,
        rowH = spec.rowHeight or L.row,
        sortKey = spec.sortKey,
        desc = spec.descending,
        list = {},
        rows = {},
        place = {},
        visible = {},
    }
    t.frame = CreateFrame("Frame", nil, parent)
    local head = CreateFrame("Frame", nil, t.frame)
    head:SetPoint("TOPLEFT", 0, 0)
    t.head = head
    head.bg = head:CreateTexture(nil, "BACKGROUND")
    head.bg:SetAllPoints()
    head.bg:SetColorTexture(0.16, 0.12, 0.07, 0.55)
    head.line = ui.divider(t.frame)
    head.line:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, 0)
    head.line:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", 0, 0)
    t.buttons = {}
    local ARROW_ROOM = 12
    -- the width a column needs: its own minimum, and with fitHeaders the width of the heading (+ arrow room)
    local probe
    local function minOf(column)
        if not spec.fitHeaders then
            return column.min
        end
        if column.headWidth == nil or column.headTitle ~= column.title then
            probe = probe or ui.text(head, "GameFontNormalSmall", "LEFT")
            probe:SetText(column.title or "")
            column.headTitle = column.title
            local arrow = column.sortable ~= false and ARROW_ROOM or 0
            column.headWidth = math.ceil(probe:GetStringWidth() or 0) + arrow + 6
            probe:SetText("")
        end
        return math.max(column.min, column.headWidth)
    end
    for index, column in ipairs(t.cols) do
        local button = CreateFrame("Button", nil, head)
        button.column = column
        button.label = ui.text(button, "GameFontNormalSmall", column.justify or "LEFT", C.gold)
        button.arrow = button:CreateTexture(nil, "ARTWORK")
        button.arrow:SetSize(9, 9)
        button.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
        button.arrow:Hide()
        button.hover = button:CreateTexture(nil, "BACKGROUND")
        button.hover:SetAllPoints()
        button.hover:SetColorTexture(1, 1, 1, 0.06)
        button.hover:Hide()
        button:SetScript("OnEnter", function(self)
            self.hover:Show()
            local title = column.fullTitle or column.title
            K.tooltip(
                self,
                title,
                { column.tip, column.sortable ~= false and K.text("finSortHint") or nil },
                "ANCHOR_TOP"
            )
        end)
        button:SetScript("OnLeave", function(self)
            self.hover:Hide()
            K.hideTooltip()
        end)
        button:SetScript("OnClick", function()
            if column.sortable == false then
                return
            end
            if t.sortKey == column.id then
                t.desc = not t.desc
            else
                t.sortKey, t.desc = column.id, column.defaultDescending ~= false and column.justify == "RIGHT"
            end
            if spec.onSort then
                spec.onSort(t.sortKey, t.desc)
            end
            t.Update()
        end)
        t.buttons[index] = button
    end
    t.body = CreateFrame("Frame", nil, t.frame)
    t.empty = K.empty(t.body, spec.emptyIcon)
    t.scroll = CreateFrame("ScrollFrame", nil, t.frame, "UIPanelScrollFrameTemplate")
    t.content = CreateFrame("Frame", nil, t.scroll)
    t.content:SetSize(1, 1)
    t.scroll:SetScrollChild(t.content)
    if addon.HideUnusedScrollbar then
        addon.HideUnusedScrollbar(t.scroll)
    end
    t.scroll:EnableMouseWheel(true)

    -- the columns that fit, and their widths ---------------------------------------------------------------------
    local function arrange(available)
        local visible = {}
        for _, column in ipairs(t.cols) do
            if not column.hidden then
                visible[column] = true
            end
        end
        local function need()
            local total, count = SIDE * 2, 0
            for _, column in ipairs(t.cols) do
                if visible[column] then
                    total = total + minOf(column)
                    count = count + 1
                end
            end
            return total + COLUMN_GAP * math.max(0, count - 1)
        end
        while need() > available do
            local drop
            for _, column in ipairs(t.cols) do
                if
                    visible[column]
                    and (column.priority or 0) > 0
                    and (not drop or column.priority >= drop.priority)
                then
                    drop = column
                end
            end
            if not drop then
                break
            end
            visible[drop] = nil
        end
        local widths, extra, flexTotal = {}, math.max(0, available - need()), 0
        for _, column in ipairs(t.cols) do
            if visible[column] then
                widths[column] = minOf(column)
                flexTotal = flexTotal + (column.flex or 0)
            end
        end
        for _ = 1, 2 do -- a second pass hands over what a column with a maximum could not take
            local given, rest = 0, 0
            for _, column in ipairs(t.cols) do
                if visible[column] and (column.flex or 0) > 0 and flexTotal > 0 then
                    local want = widths[column] + extra * column.flex / flexTotal
                    local cap = column.max or math.huge
                    local use = math.min(cap, want)
                    given = given + (use - widths[column])
                    widths[column] = use
                    if want > cap then
                        rest = rest + (want - cap)
                    else
                        rest = rest
                    end
                end
            end
            if rest < 1 then
                break
            end
            extra, flexTotal = rest, 0
            for _, column in ipairs(t.cols) do
                if visible[column] and (column.flex or 0) > 0 and widths[column] < (column.max or math.huge) then
                    flexTotal = flexTotal + column.flex
                end
            end
            if flexTotal == 0 then
                break
            end
        end
        local x, places = SIDE, {}
        for _, column in ipairs(t.cols) do
            if visible[column] then
                places[column.id] = { x = x, w = widths[column] }
                x = x + widths[column] + COLUMN_GAP
            end
        end
        return places
    end

    local function placeHeader()
        local arrowRoom = ARROW_ROOM
        for _, button in ipairs(t.buttons) do
            local column = button.column
            local place = t.place[column.id]
            if place then
                button:ClearAllPoints()
                button:SetPoint("TOPLEFT", head, "TOPLEFT", place.x - 2, 0)
                button:SetSize(place.w + 4, L.head)
                local sortable = column.sortable ~= false
                button.label:ClearAllPoints()
                button.label:SetPoint("LEFT", 2, 0)
                button.label:SetWidth(place.w - (sortable and arrowRoom or 0))
                button.label:SetText(column.title)
                button.label:SetHeight(L.head)
                local sorted = sortable and t.sortKey == column.id
                button.arrow:ClearAllPoints()
                button.arrow:SetPoint("RIGHT", button, "RIGHT", -2, 0)
                button.arrow:SetShown(sorted)
                if sorted then
                    button.arrow:SetTexCoord(0, 0.5625, t.desc and 0 or 1, t.desc and 1 or 0)
                end
                K.setColor(button.label, sorted and C.white or C.gold)
                button:EnableMouse(sortable)
                button:Show()
            else
                button:Hide()
            end
        end
    end

    local function makeRow(index)
        local row = CreateFrame("Button", nil, t.frame)
        row:SetHeight(t.rowH)
        row.stripe = row:CreateTexture(nil, "BACKGROUND")
        row.stripe:SetAllPoints()
        row.tint = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        row.tint:SetAllPoints()
        row.tint:Hide()
        row.selected = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        row.selected:SetAllPoints()
        local chosen = spec.selectedColor or C.selected
        row.selected:SetColorTexture(chosen[1], chosen[2], chosen[3], chosen[4])
        row.selected:Hide()
        ui.rowHighlight(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(spec.iconSize or L.icon, spec.iconSize or L.icon)
        row.cells = {}
        row.glyphs = {}
        for _, column in ipairs(t.cols) do
            if column.glyph then
                row.glyphs[column.id] = row:CreateTexture(nil, "ARTWORK")
            end
            row.cells[column.id] = ui.text(row, "GameFontHighlightSmall", column.justify or "LEFT")
            row.cells[column.id].truncates = column.money == nil -- names and descriptions end in "..."; money never does
        end
        row:SetScript("OnClick", function(self)
            if self.data and spec.onSelect then
                spec.onSelect(self.data, self)
            end
        end)
        row:SetScript("OnEnter", function(self)
            if self.data and spec.tooltip then
                spec.tooltip(self, self.data)
            end
        end)
        row:SetScript("OnLeave", function()
            K.hideTooltip()
        end)
        t.rows[index] = row
        return row
    end

    -- the font object's own face and flags at the size the owner asked for
    local function sized(cell)
        if spec.cellSize and cell.GetFont then
            local path, _, flags = cell:GetFont()
            if path then
                cell:SetFont(path, spec.cellSize, flags)
            end
        end
    end

    -- repaints the visible rows from the list (cheap; called while scrolling)
    function t.Paint()
        if not t.w then
            return
        end
        local rowH, capacity = t.rowH, t.capacity or 0
        local offset = t.scroll:GetVerticalScroll() or 0
        local maxFirst = math.max(1, #t.list - capacity + 1)
        local first = math.min(maxFirst, math.floor(offset / rowH + 0.5) + 1)
        for index = 1, capacity do
            local row = t.rows[index] or makeRow(index)
            local data = t.list[first + index - 1]
            row.data = data
            if data then
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", t.body, "TOPLEFT", 0, -(index - 1) * rowH)
                row:SetSize(t.avail, rowH)
                row.stripe:SetColorTexture(1, 1, 1, (first + index) % 2 == 0 and (spec.stripe or C.stripe[4]) or 0)
                row.selected:SetShown(spec.isSelected ~= nil and spec.isSelected(data) or false)
                local tint = spec.tint and spec.tint(data)
                if tint then
                    row.tint:SetColorTexture(tint[1], tint[2], tint[3], tint[4])
                end
                row.tint:SetShown(tint ~= nil)
                local iconColumn
                for _, column in ipairs(t.cols) do
                    local cell, place = row.cells[column.id], t.place[column.id]
                    if place then
                        local room = column.icon and ((spec.iconSize or L.icon) + 6) or 0
                        local left = place.x + room
                        local width = place.w - room
                        cell:ClearAllPoints()
                        cell:SetPoint("LEFT", row, "LEFT", left, 0)
                        cell:SetWidth(width)
                        cell:SetHeight(rowH)
                        cell:SetJustifyV("MIDDLE")
                        local glyph = row.glyphs[column.id]
                        if glyph then
                            local size = column.glyphSize or 18
                            glyph:ClearAllPoints()
                            glyph:SetSize(size, size)
                            glyph:SetPoint("CENTER", row, "LEFT", place.x + place.w / 2, 0)
                            glyph:SetTexture(column.glyph(data) or "Interface\\Icons\\INV_Misc_QuestionMark")
                            glyph:Show()
                            cell:SetText("")
                        elseif column.money then
                            local copper, estimated = column.money(data)
                            cell:SetFontObject("GameFontHighlightSmall")
                            sized(cell)
                            K.fitMoney(cell, copper, width, { signed = column.signed, estimated = estimated })
                        else
                            cell:SetFontObject("GameFontHighlightSmall")
                            sized(cell)
                            cell:SetText(column.text and column.text(data) or "")
                        end
                        K.setColor(cell, column.color and column.color(data) or (column.money and C.white or C.text))
                        cell:Show()
                        if column.paint then
                            column.paint(cell, data, row)
                        end
                        if column.icon then
                            iconColumn = place
                        end
                    else
                        cell:Hide()
                        if row.glyphs[column.id] then
                            row.glyphs[column.id]:Hide()
                        end
                    end
                end
                row.icon:SetShown(iconColumn ~= nil)
                if iconColumn then
                    row.icon:ClearAllPoints()
                    row.icon:SetPoint("LEFT", row, "LEFT", iconColumn.x, 0)
                    local textureOf = t.iconOf
                    row.icon:SetTexture(textureOf and textureOf(data) or "Interface\\Icons\\INV_Misc_QuestionMark")
                end
                row:Show()
            else
                row:Hide()
            end
        end
        for index = capacity + 1, #t.rows do
            t.rows[index]:Hide()
        end
    end

    -- positions the whole table and repaints; w/h of the table frame (set by the caller's anchors)
    function t.Layout(width, height)
        t.w, t.h = width, height
        t.frame:SetSize(width, height)
        head:SetSize(width, L.head)
        local bodyHeight = math.max(t.rowH, height - L.head - 1)
        local capacity = math.max(1, math.floor(bodyHeight / t.rowH))
        local needBar = #t.list > capacity
        t.avail = width - (needBar and L.scrollbar or 0)
        t.capacity = capacity
        t.bar = needBar
        t.place = arrange(t.avail)
        t.body:ClearAllPoints()
        t.body:SetPoint("TOPLEFT", t.frame, "TOPLEFT", 0, -(L.head + 1))
        t.body:SetSize(width, bodyHeight)
        t.scroll:ClearAllPoints()
        t.scroll:SetPoint("TOPLEFT", t.frame, "TOPLEFT", 0, -(L.head + 1))
        t.scroll:SetSize(t.avail, capacity * t.rowH)
        t.content:SetSize(t.avail, math.max(capacity * t.rowH, #t.list * t.rowH))
        local range = math.max(0, #t.list * t.rowH - capacity * t.rowH)
        if (t.scroll:GetVerticalScroll() or 0) > range then
            t.scroll:SetVerticalScroll(range)
        end
        placeHeader()
        t.Paint()
    end

    function t.Update()
        if t.w then
            t.Layout(t.w, t.h)
        end
    end
    function t.SetData(list)
        t.list = list or {}
        t.Update()
    end
    function t.ScrollTop()
        t.scroll:SetVerticalScroll(0)
    end
    function t.SetSort(key, descending)
        t.sortKey, t.desc = key, descending and true or false
    end
    function t.VisibleColumns()
        local ids = {}
        for _, column in ipairs(t.cols) do
            if t.place[column.id] then
                ids[#ids + 1] = column.id
            end
        end
        return ids
    end
    t.scroll:SetScript("OnVerticalScroll", function(self, offset)
        self:SetVerticalScroll(offset)
        t.Paint()
    end)
    t.scroll:SetScript("OnMouseWheel", function(self, delta)
        local range = math.max(0, #t.list * t.rowH - (t.capacity or 1) * t.rowH)
        local value = math.min(range, math.max(0, (self:GetVerticalScroll() or 0) - delta * t.rowH * 3))
        self:SetVerticalScroll(value)
        t.Paint()
    end)
    return t
end
