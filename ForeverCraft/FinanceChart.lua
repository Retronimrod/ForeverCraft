local _, addon = ...

-- Charts of the finance window (0.1.229): a line chart for stored history points, a column chart for money flow over
-- time and a stacked bar with legend for the composition of the wealth. No chart runs a timer while it is hidden; the
-- hover cursor of the line chart uses an OnUpdate only while the mouse is over the plot.

local ui, K = addon.ui, addon.fin
local C = K.c

-- Axis ticks ------------------------------------------------------------------------------------------------------
-- "Nice" tick values from lo to hi: about `count` steps of 1, 2, 2.5 or 5 times a power of ten (in copper).
function K.niceTicks(lo, hi, count)
    count = count or 4
    if hi <= lo then
        hi = lo + 1
    end
    local raw = (hi - lo) / count
    local power = 10 ^ math.floor(math.log10(raw))
    local step = power
    for _, factor in ipairs({ 1, 2, 2.5, 5, 10 }) do
        step = factor * power
        if raw <= step then
            break
        end
    end
    local first, last = math.floor(lo / step) * step, math.ceil(hi / step) * step
    local ticks = {}
    for value = first, last + step * 0.5, step do
        ticks[#ticks + 1] = value
    end
    return ticks, first, last
end

-- At most `n` points, always including the first and the last: the last point of each horizontal bucket is kept
function K.thin(points, n)
    if #points <= n or n < 3 then
        return points
    end
    local result, size = { points[1] }, (#points - 1) / (n - 1)
    for i = 2, n - 1 do
        result[#result + 1] = points[math.floor(1 + (i - 1) * size + 0.5)]
    end
    result[#result + 1] = points[#points]
    return result
end

local function timeFormat(span)
    if span <= 2 * 86400 then
        return "%H:%M"
    end
    if span <= 70 * 86400 then
        return "%d.%m."
    end
    return "%m/%y"
end

-- Line chart ---------------------------------------------------------------------------------------------------------
-- chart.Layout(width, height); chart.Set(points = { {t, v}... }, color, { emptyMessage }); chart.plot (frame)
function K.lineChart(parent)
    local chart = CreateFrame("Frame", nil, parent)
    chart.plot = CreateFrame("Frame", nil, chart)
    chart.background = chart.plot:CreateTexture(nil, "BACKGROUND")
    chart.background:SetAllPoints()
    chart.background:SetColorTexture(0.04, 0.03, 0.02, 0.45)
    chart.guides, chart.yLabels, chart.xLabels, chart.lines, chart.dots = {}, {}, {}, {}, {}
    chart.cursor = chart.plot:CreateTexture(nil, "OVERLAY")
    chart.cursor:SetWidth(1)
    chart.cursor:SetColorTexture(1, 0.82, 0.4, 0.5)
    chart.cursor:Hide()
    chart.marker = chart.plot:CreateTexture(nil, "OVERLAY")
    chart.marker:SetSize(9, 9)
    chart.marker:Hide()
    chart.empty = K.empty(chart.plot)
    chart.hit = CreateFrame("Frame", nil, chart.plot)
    chart.hit:SetAllPoints()
    chart.hit:EnableMouse(true)
    chart.points = {}

    local function nearest(x)
        local best, bestDistance
        for _, point in ipairs(chart.shown or {}) do
            local d = math.abs(point.x - x)
            if not bestDistance or d < bestDistance then
                best, bestDistance = point, d
            end
        end
        return best
    end
    local function track(self)
        local left = chart.plot:GetLeft()
        if not left or not GetCursorPosition then
            return
        end
        local scale = chart.plot.GetEffectiveScale and chart.plot:GetEffectiveScale() or 1
        local x = GetCursorPosition() / scale - left
        local point = nearest(x)
        if not point then
            return
        end
        chart.cursor:ClearAllPoints()
        chart.cursor:SetPoint("TOP", chart.plot, "TOPLEFT", point.x, 0)
        chart.cursor:SetPoint("BOTTOM", chart.plot, "BOTTOMLEFT", point.x, 0)
        chart.cursor:Show()
        chart.marker:ClearAllPoints()
        chart.marker:SetPoint("CENTER", chart.plot, "BOTTOMLEFT", point.x, point.y)
        chart.marker:Show()
        if chart.hovered ~= point then
            chart.hovered = point
            K.tooltip(self, date("%d.%m.%Y %H:%M", point.t), { K.coins(point.v), chart.note }, "ANCHOR_CURSOR_RIGHT")
        end
    end
    chart.hit:SetScript("OnEnter", function(self)
        self:SetScript("OnUpdate", track)
    end)
    chart.hit:SetScript("OnLeave", function(self)
        self:SetScript("OnUpdate", nil)
        chart.cursor:Hide()
        chart.marker:Hide()
        chart.hovered = nil
        K.hideTooltip()
    end)

    local function line(index)
        local item = chart.lines[index]
        if not item then
            item = chart.plot:CreateLine(nil, "ARTWORK")
            item:SetThickness(2)
            chart.lines[index] = item
        end
        return item
    end
    local function dot(index)
        local item = chart.dots[index]
        if not item then
            item = chart.plot:CreateTexture(nil, "OVERLAY")
            chart.dots[index] = item
        end
        return item
    end
    local function label(list, index, justify)
        local item = list[index]
        if not item then
            item = ui.text(chart, "GameFontDisableSmall", justify, C.muted)
            list[index] = item
        end
        return item
    end

    function chart.Layout(width, height)
        chart.width, chart.height = width, height
        chart:SetSize(width, height)
    end

    -- Draws the points. Returns true when a line was drawn.
    function chart.Set(points, color, options)
        options = options or {}
        chart.note = options.note
        for _, item in ipairs(chart.lines) do
            item:Hide()
        end
        for _, item in ipairs(chart.dots) do
            item:Hide()
        end
        for _, item in ipairs(chart.guides) do
            item:Hide()
        end
        for _, item in ipairs(chart.yLabels) do
            item:Hide()
        end
        for _, item in ipairs(chart.xLabels) do
            item:Hide()
        end
        chart.shown, chart.hovered = {}, nil
        chart.cursor:Hide()
        chart.marker:Hide()
        local width, height = chart.width or 300, chart.height or 180
        local enough = #points >= 2
        -- value range: padded, never flat (a constant series is drawn as a visible line in the middle)
        local lo, hi = math.huge, -math.huge
        for _, point in ipairs(points) do
            lo, hi = math.min(lo, point.v), math.max(hi, point.v)
        end
        if not enough then
            lo, hi = 0, 10000
        end
        if hi - lo < 1 then
            local pad = math.max(math.abs(hi) * 0.05, 10000)
            lo, hi = lo - pad, hi + pad
        else
            local pad = (hi - lo) * 0.08
            lo, hi = lo - pad, hi + pad
        end
        if lo < 0 and points[1] and not options.signed then
            lo = math.min(0, lo)
        end
        local ticks, first, last = K.niceTicks(math.max(lo, options.signed and lo or 0), hi, 4)
        lo, hi = first, last
        -- y labels decide the left margin of the plot
        local widest = 0
        for index, value in ipairs(ticks) do
            local font = label(chart.yLabels, index, "RIGHT")
            font:SetText(enough and K.axisMoney(value) or "")
            font:Show()
            widest = math.max(widest, math.ceil(font:GetStringWidth()))
        end
        local plotLeft, plotRight, plotTop, plotBottom = widest + 14, 14, 10, 24
        local plotWidth = math.max(20, width - plotLeft - plotRight)
        local plotHeight = math.max(20, height - plotTop - plotBottom)
        chart.plot:ClearAllPoints()
        chart.plot:SetPoint("TOPLEFT", chart, "TOPLEFT", plotLeft, -plotTop)
        chart.plot:SetSize(plotWidth, plotHeight)
        chart.empty.Set(not enough and (options.emptyMessage or "") or nil)
        local function yOf(value)
            return (value - lo) / (hi - lo) * plotHeight
        end
        for index, value in ipairs(ticks) do
            local guide = chart.guides[index]
            if not guide then
                guide = chart.plot:CreateTexture(nil, "BACKGROUND")
                guide:SetHeight(1)
                chart.guides[index] = guide
            end
            local y = yOf(value)
            guide:ClearAllPoints()
            guide:SetPoint("BOTTOMLEFT", chart.plot, "BOTTOMLEFT", 0, y)
            guide:SetPoint("BOTTOMRIGHT", chart.plot, "BOTTOMRIGHT", 0, y)
            guide:SetColorTexture(0.85, 0.7, 0.45, index == 1 and 0.32 or 0.12)
            guide:SetShown(true)
            local font = chart.yLabels[index]
            font:ClearAllPoints()
            font:SetPoint("RIGHT", chart.plot, "BOTTOMLEFT", -6, y)
            font:SetWidth(widest + 2)
        end
        if not enough then
            return false
        end

        local minT, maxT = points[1].t, points[#points].t
        local span = math.max(1, maxT - minT)
        local thinned = K.thin(points, math.max(8, math.floor(plotWidth / 4)))
        local pad = 5
        local usable = plotWidth - 2 * pad
        local previous
        for index, point in ipairs(thinned) do
            local x = pad + (point.t - minT) / span * usable
            local y = yOf(point.v)
            chart.shown[#chart.shown + 1] = { x = x, y = y, t = point.t, v = point.v }
            if previous then
                local segment = line(index)
                segment:SetColorTexture(color[1], color[2], color[3], 0.95)
                segment:SetStartPoint("BOTTOMLEFT", chart.plot, previous.x, previous.y)
                segment:SetEndPoint("BOTTOMLEFT", chart.plot, x, y)
                segment:Show()
            end
            if #thinned <= 40 or index == #thinned then
                local marker = dot(index)
                local size = index == #thinned and 8 or 5
                marker:SetSize(size, size)
                marker:ClearAllPoints()
                marker:SetPoint("CENTER", chart.plot, "BOTTOMLEFT", x, y)
                marker:SetColorTexture(color[1], color[2], color[3], 1)
                marker:Show()
            end
            previous = chart.shown[#chart.shown]
        end
        -- time labels: as many as fit without touching (about 90 units each)
        local count = math.max(2, math.min(6, math.floor(plotWidth / 90)))
        local format = timeFormat(span)
        for index = 1, count do
            local fraction = (index - 1) / (count - 1)
            local font = label(chart.xLabels, index, "CENTER")
            font:SetText(date(format, minT + span * fraction))
            font:ClearAllPoints()
            font:SetPoint("TOP", chart.plot, "BOTTOMLEFT", pad + fraction * usable, -6)
            font:Show()
        end
        return true
    end
    return chart
end

-- Column chart of one money flow over time buckets
-- ------------------------------------------------------------------------
-- chart.Set(series = { {t, value}... }, color, { step, emptyMessage }): bars sit in equal slots, tooltips name the day
function K.columnChart(parent)
    local chart = K.lineChart(parent)
    local base = chart.Set
    chart.bars = {}
    chart.hit:SetScript("OnEnter", nil)
    chart.hit:SetScript("OnLeave", nil)
    chart.hit:EnableMouse(false)
    function chart.Set(series, color, options)
        options = options or {}
        for _, bar in ipairs(chart.bars) do
            bar:Hide()
        end
        local any = false
        local maxValue = 0
        for _, bucket in ipairs(series) do
            maxValue = math.max(maxValue, bucket.value)
            if bucket.value > 0 then
                any = true
            end
        end
        -- reuse the axis of the line chart with an invisible two point series (0 .. max)
        local points = { { t = 0, v = 0 }, { t = 1, v = maxValue } }
        base(points, color, { emptyMessage = nil })
        for _, item in ipairs(chart.lines) do
            item:Hide()
        end
        for _, item in ipairs(chart.dots) do
            item:Hide()
        end
        for _, item in ipairs(chart.xLabels) do
            item:Hide()
        end
        chart.empty.Set(not any and (options.emptyMessage or "") or nil)
        if not any then
            for _, item in ipairs(chart.yLabels) do
                item:Hide()
            end
            for _, item in ipairs(chart.guides) do
                item:Hide()
            end
            return false
        end
        local width, height = chart.plot:GetWidth(), chart.plot:GetHeight()
        local ticks = K.niceTicks(0, maxValue, 4)
        local top = ticks[#ticks]
        local slot = width / math.max(1, #series)
        local barWidth = math.floor(math.max(2, math.min(22, slot * 0.64)))
        for index, bucket in ipairs(series) do
            local bar = chart.bars[index]
            if not bar then
                bar = CreateFrame("Frame", nil, chart.plot)
                bar.fill = bar:CreateTexture(nil, "ARTWORK")
                bar.fill:SetAllPoints()
                bar:EnableMouse(true)
                bar:SetScript("OnEnter", function(self)
                    K.tooltip(self, self.title, { K.coins(self.value) }, "ANCHOR_RIGHT")
                end)
                bar:SetScript("OnLeave", K.hideTooltip)
                chart.bars[index] = bar
            end
            bar.value, bar.title = bucket.value, bucket.title
            bar:ClearAllPoints()
            bar:SetPoint("BOTTOMLEFT", chart.plot, "BOTTOMLEFT", (index - 0.5) * slot - barWidth / 2, 0)
            bar:SetSize(barWidth, math.max(bucket.value > 0 and 2 or 0, bucket.value / top * height))
            bar.fill:SetColorTexture(color[1], color[2], color[3], 0.92)
            bar:SetShown(bucket.value > 0)
        end
        for index = #series + 1, #chart.bars do
            chart.bars[index]:Hide()
        end
        local count = math.max(2, math.min(6, math.floor(width / 90), #series))
        for index = 1, count do
            local source = series[count == 1 and 1 or math.floor(1 + (index - 1) * (#series - 1) / (count - 1) + 0.5)]
            local font = chart.xLabels[index] or ui.text(chart, "GameFontDisableSmall", "CENTER", C.muted)
            chart.xLabels[index] = font
            font:SetText(source.label or "")
            font:ClearAllPoints()
            local slotIndex = count == 1 and 1 or math.floor(1 + (index - 1) * (#series - 1) / (count - 1) + 0.5)
            font:SetPoint("TOP", chart.plot, "BOTTOMLEFT", (slotIndex - 0.5) * slot, -6)
            font:Show()
        end
        return true
    end
    return chart
end

-- Stacked bar with legend
-- ---------------------------------------------------------------------------------------------------
-- bar.Set(segments = { {id, label, value, color, text}... }) -> only positive, known values; bar.Layout(width)
-- returns the
-- height used (bar + legend rows, wrapped to the width)
function K.stackedBar(parent)
    local bar = CreateFrame("Frame", nil, parent)
    bar.track = bar:CreateTexture(nil, "BACKGROUND")
    bar.track:SetColorTexture(1, 1, 1, 0.07)
    bar.segments, bar.legend = {}, {}
    local BAR = 20
    local function tip(self)
        K.tooltip(self, self.title, {
            { K.text("finExact"), K.coins(self.value) },
            { K.text("finShare"), ("%.1f %%"):format(self.share * 100) },
        }, "ANCHOR_TOP")
    end
    function bar.Set(segments, emptyText)
        bar.data, bar.emptyText = segments, emptyText
    end
    function bar.Layout(width)
        bar:SetWidth(width)
        local total = 0
        for _, s in ipairs(bar.data or {}) do
            total = total + s.value
        end
        bar.track:ClearAllPoints()
        bar.track:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
        bar.track:SetSize(width, BAR)
        for _, item in ipairs(bar.segments) do
            item:Hide()
        end
        for _, item in ipairs(bar.legend) do
            item:Hide()
        end
        local x = 0
        for index, segment in ipairs(bar.data or {}) do
            local part = bar.segments[index]
            if not part then
                part = CreateFrame("Frame", nil, bar)
                part.fill = part:CreateTexture(nil, "ARTWORK")
                part.fill:SetAllPoints()
                part:EnableMouse(true)
                part:SetScript("OnEnter", tip)
                part:SetScript("OnLeave", K.hideTooltip)
                bar.segments[index] = part
            end
            local share = total > 0 and segment.value / total or 0
            local w = index == #bar.data and (width - x)
                or math.max(share > 0 and 2 or 0, math.floor(share * width + 0.5))
            part.title, part.value, part.share = segment.label, segment.value, share
            part:ClearAllPoints()
            part:SetPoint("TOPLEFT", bar, "TOPLEFT", x, 0)
            part:SetSize(math.max(1, w), BAR)
            part.fill:SetColorTexture(segment.color[1], segment.color[2], segment.color[3], 0.95)
            part:SetShown(w > 0)
            x = x + w
        end
        -- legend: swatch, name, percentage; wraps to further lines instead of overflowing
        local lx, ly, rowHeight = 0, BAR + 10, 16
        for index, segment in ipairs(bar.data or {}) do
            local item = bar.legend[index]
            if not item then
                item = CreateFrame("Frame", nil, bar)
                item.swatch = item:CreateTexture(nil, "ARTWORK")
                item.swatch:SetSize(10, 10)
                item.swatch:SetPoint("LEFT", 0, 0)
                item.text = ui.text(item, "GameFontHighlightSmall", "LEFT", C.text)
                item.text:SetPoint("LEFT", item.swatch, "RIGHT", 6, 0)
                bar.legend[index] = item
            end
            local share = total > 0 and segment.value / total or 0
            item.text:SetText(("%s  %.0f %%"):format(segment.label, share * 100))
            item.swatch:SetColorTexture(segment.color[1], segment.color[2], segment.color[3], 1)
            local w = math.min(width, math.ceil(item.text:GetStringWidth()) + 28)
            if lx > 0 and lx + w > width then
                lx, ly = 0, ly + rowHeight
            end
            item.text:SetWidth(w - 18)
            item:ClearAllPoints()
            item:SetPoint("TOPLEFT", bar, "TOPLEFT", lx, -ly)
            item:SetSize(w, rowHeight - 2)
            item:Show()
            lx = lx + w + 14
        end
        local height = (bar.data and #bar.data > 0) and (ly + rowHeight) or BAR
        bar:SetHeight(height)
        return height
    end
    return bar
end
