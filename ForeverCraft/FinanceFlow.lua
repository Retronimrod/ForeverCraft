local _, addon = ...

-- Money flow pages of the finance window (0.1.229): income, expenses, the transaction table and the CSV export. They
-- all
-- read the saved bookings through FinanceModel.lua (period, character and method come from the header). Nothing here
-- books or changes an amount; the only write is the manual re-categorisation of one booking (category only).

local K, model, ui = addon.fin, addon.financeModel, addon.ui
local L, C = K.L, K.c
local text = K.text
local finance = addon.finance

addon.financePages = addon.financePages or {}

-- common helpers -----------------------------------------------------------------------------------------------------
-- "12", "12.5", "12,5" gold -> copper (nil when empty or not a number)
local function parseGold(value)
    value = (value or ""):gsub(",", "."):gsub("%s", "")
    if value == "" then
        return nil
    end
    local number = tonumber(value)
    if not number or number < 0 then
        return nil
    end
    return math.floor(number * 10000 + 0.5)
end
K.parseGold = parseGold

-- small input for an amount in gold (a label above is not needed: the placeholder tip says what it is)
local function amountBox(parent, width, tipKey, onChange)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetSize(width, L.control - 4)
    box:SetAutoFocus(false)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetTextInsets(6, 6, 0, 0)
    local token = 0
    box:HookScript("OnTextChanged", function(self, userInput)
        if userInput == false then
            return
        end
        token = token + 1
        local mine = token
        C_Timer.After(0.25, function()
            if mine == token and onChange then
                onChange(parseGold(self:GetText()))
            end
        end)
    end)
    box:SetScript("OnEnter", function(self)
        K.tooltip(self, text(tipKey), { text("finAmountHint") }, "ANCHOR_TOP")
    end)
    box:SetScript("OnLeave", K.hideTooltip)
    box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    box:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    function box.SetValue(copper)
        box:SetText(copper and tostring(copper / 10000) or "")
    end
    return box
end

local function timeOf(t)
    return date("%H:%M", t)
end

-- the columns of a booking list (income, expenses and the transaction page)
local function bookingColumns(options)
    options = options or {}
    local columns = {
        {
            id = "t",
            title = text("financeColDate"),
            justify = "LEFT",
            min = 92,
            defaultDescending = true,
            sortable = true,
            text = function(r)
                return date("%d.%m.%Y", r.t)
            end,
        },
        {
            id = "time",
            title = text("finColTime"),
            justify = "LEFT",
            min = 48,
            priority = 5,
            sortable = false,
            text = function(r)
                return timeOf(r.t)
            end,
        },
        {
            id = "name",
            title = text("financeColCharacter"),
            justify = "LEFT",
            min = 100,
            flex = 1,
            priority = 3,
            defaultDescending = false,
            text = function(r)
                return r.name
            end,
        },
        {
            id = "category",
            title = text("financeColCategory"),
            justify = "LEFT",
            min = 130,
            flex = 1.2,
            defaultDescending = false,
            icon = true,
            text = function(r)
                return K.categoryLabel(r.category)
            end,
        },
        {
            id = "d",
            title = text("financeColDescription"),
            justify = "LEFT",
            min = 150,
            flex = 3,
            priority = 4,
            defaultDescending = false,
            text = function(r)
                return r.tx.d or ""
            end,
        },
    }
    if options.split then
        columns[#columns + 1] = {
            id = "income",
            title = text("finColIncome"),
            justify = "RIGHT",
            min = 110,
            flex = 0.8,
            money = function(r)
                return r.a > 0 and r.a or nil
            end,
            color = function()
                return C.green
            end,
        }
        columns[#columns + 1] = {
            id = "expense",
            title = text("finColExpense"),
            justify = "RIGHT",
            min = 110,
            flex = 0.8,
            money = function(r)
                return r.a < 0 and -r.a or nil
            end,
            color = function()
                return C.red
            end,
        }
        columns[#columns + 1] = {
            id = "saldo",
            title = text("finColBalance"),
            justify = "RIGHT",
            min = 118,
            flex = 0.8,
            priority = 2,
            tip = text("finBalanceHint"),
            money = function(r)
                return r.saldo
            end,
            color = function()
                return C.muted
            end,
        }
    else
        columns[#columns + 1] = {
            id = "a",
            title = text("financeColAmount"),
            justify = "RIGHT",
            min = 120,
            flex = 1,
            money = function(r)
                return options.expense and -r.a or r.a
            end,
            color = function()
                return options.expense and C.red or C.green
            end,
        }
    end
    return columns
end

-- the lowered category labels and names are kept (a handful of distinct values for tens of thousands of bookings)
local lowered = setmetatable({}, { __mode = "k" })
local function lowerOf(kind, value)
    local bucket = lowered[kind]
    if not bucket then
        bucket = {}
        lowered[kind] = bucket
    end
    local result = bucket[value]
    if not result then
        result = value:lower()
        bucket[value] = result
    end
    return result
end
local LOWER_NAME, LOWER_CATEGORY = {}, {}
local SORT_KEYS = {
    t = function(r)
        return r.t
    end,
    name = function(r)
        return lowerOf(LOWER_NAME, r.name)
    end,
    category = function(r)
        return lowerOf(LOWER_CATEGORY, K.categoryLabel(r.category))
    end,
    d = function(r)
        return (r.tx.d or ""):lower()
    end,
    a = function(r)
        return math.abs(r.a)
    end,
    income = function(r)
        return r.a > 0 and r.a or nil
    end,
    expense = function(r)
        return r.a < 0 and -r.a or nil
    end,
    saldo = function(r)
        return r.saldo
    end,
}

-- one filtered and sorted list per (data version, scope, filter, sort); resizing or repainting reuses it
local function listFor(cache, scope, filter, sortKey, desc)
    local signature = table.concat({
        model.version(),
        model.scopeKey(scope),
        filter.kind or "",
        filter.category or "",
        filter.text or "",
        filter.min or "",
        filter.max or "",
        sortKey,
        desc and 1 or 0,
    }, "|")
    if cache.signature == signature then
        return cache.list
    end
    local list = model.transactions(scope, filter)
    local getter = SORT_KEYS[sortKey] or SORT_KEYS.t
    -- the model list is already newest first; only another order costs a sort
    if not (sortKey == "t" and desc) then
        K.sort(list, getter, desc)
    end
    cache.signature, cache.list = signature, list
    return list
end

local function tooltipOf(owner, row)
    local lines = {
        { text("financeColCharacter"), row.name },
        { text("financeColCategory"), K.categoryLabel(row.category) },
        { text("finExact"), K.coins(row.a, { signed = true }) },
    }
    if row.tx.d and row.tx.d ~= "" then
        lines[#lines + 1] = row.tx.d
    end
    if finance.neutral[row.category] then
        lines[#lines + 1] = text("finTransferNote")
    end
    K.tooltip(owner, date("%d.%m.%Y %H:%M", row.t), lines, "ANCHOR_RIGHT")
end

-- income and expenses ------------------------------------------------------------------------------------------------
local function flowPage(kind)
    local isIncome = kind == "income"
    return function(area, env)
        local page = {}
        local host = K.scrollPage(area)
        local content = host.content
        page.frame = host.frame
        local state = env.state.pages
        state[kind] = state[kind] or { category = nil, text = "", min = nil, max = nil, sortKey = "t", desc = true }
        local fs = state[kind]
        local color = isIncome and C.green or C.red
        local sections = { K.section(content), K.section(content) }
        local cards = {}
        for index = 1, 4 do
            cards[index] = K.card(content, {})
        end
        local chartPanel = K.panel(content)
        local chart = K.columnChart(chartPanel)
        chart:SetPoint("TOPLEFT", chartPanel, "TOPLEFT", 6, -34)
        local categoryPanel = K.panel(content)
        local categories = K.categoryList(categoryPanel, color, function(category)
            fs.category = fs.category ~= category and category or nil
            env.refresh()
        end)
        local search = K.search(content, 190, function(value)
            fs.text = value:lower()
            env.refresh()
        end)
        local minBox = amountBox(content, 80, "finMinAmount", function(value)
            fs.min = value
            env.refresh()
        end)
        local maxBox = amountBox(content, 80, "finMaxAmount", function(value)
            fs.max = value
            env.refresh()
        end)
        local categoryMenu = K.dropdown(content, 190, function()
            local list = { { "*", text("finAllCategories") } }
            local summary = model.flow(env.scope()).summary
            local values = isIncome and summary.income or summary.expense
            for category in pairs(values) do
                list[#list + 1] = { category, K.categoryLabel(category) }
            end
            table.sort(list, function(a, b)
                return a[1] == "*" or (b[1] ~= "*" and a[2] < b[2])
            end)
            return list
        end, function(value)
            return (fs.category or "*") == value
        end, function(value)
            fs.category = value ~= "*" and value or nil
            env.refresh()
        end)
        local resetButton = ui.button(content, { kind = "secondary" })
        local function reset()
            fs.category, fs.text, fs.min, fs.max = nil, "", nil, nil
            search.SetValue("")
            minBox.SetValue(nil)
            maxBox.SetValue(nil)
        end
        resetButton:SetScript("OnClick", function()
            reset()
            env.refresh()
        end)
        page.ResetFilters = reset
        local cache = {}
        local bookings
        bookings = K.table(content, {
            rowHeight = L.row,
            sortKey = fs.sortKey,
            descending = fs.desc,
            tooltip = tooltipOf,
            onSort = function(key, desc)
                fs.sortKey, fs.desc = key, desc
                env.refresh()
            end,
            columns = bookingColumns({ expense = not isIncome }),
        })
        bookings.iconOf = function(row)
            return K.categoryIcon(row.category)
        end
        page.table, page.chart, page.categories, page.cards = bookings, chart, categories, cards
        page.filters = fs

        function page.Apply(options)
            if options.category then
                fs.category = options.category
            end
        end

        function page.Update(width, height)
            local W = host.Layout(width, height)
            local scope = env.scope()
            local flow = model.flow(scope)
            local summary = flow.summary
            local values = isIncome and summary.income or summary.expense
            local total = isIncome and flow.income or flow.expense
            local count = 0
            for key, amount in pairs(summary.counts) do
                if key:sub(1, 1) == (isIncome and "+" or "-") then
                    count = count + amount
                end
            end
            local largest = isIncome and flow.largestIn or flow.largestOut
            local topCategory, topValue = flow.topIncome, flow.topIncomeValue
            if not isIncome then
                topCategory, topValue = flow.topExpense, flow.topExpenseValue
            end
            local y = 0
            y = y
                + sections[1].Place(
                    0,
                    y,
                    W,
                    text(isIncome and "financeTile_income" or "financeTile_expense"),
                    text("financePeriod_" .. scope.period)
                )
                + 8
            local specs = {
                {
                    label = text(isIncome and "financeTile_income" or "financeTile_expense"),
                    copper = total,
                    color = total > 0 and color or C.white,
                    sub = text("finBookings"):format(count),
                    tip = { text("finFlowNote") },
                },
                {
                    label = text("finDailyAverage"),
                    copper = isIncome and flow.perDayIncome or flow.perDayExpense,
                    color = C.white,
                    sub = text("finPerDayDays"):format(math.floor(flow.days + 0.5)),
                },
                largest
                        and {
                            label = text(isIncome and "finLargestIn" or "finLargestOut"),
                            copper = math.abs(largest.tx.a),
                            color = color,
                            sub = K.categoryLabel(finance.category(largest.tx)),
                            tip = {
                                { text("financeColDate"), date("%d.%m.%Y %H:%M", largest.tx.t) },
                                { text("financeColCharacter"), model.characterName(largest.key) },
                                largest.tx.d,
                            },
                        }
                    or {
                        label = text(isIncome and "finLargestIn" or "finLargestOut"),
                        unknown = true,
                        sub = text("finNoBookings"),
                    },
                topCategory and {
                    label = text(isIncome and "finTopIncome" or "finTopExpense"),
                    text = K.categoryLabel(topCategory),
                    sub = total > 0 and ("%.0f %% · %s"):format(
                        topValue / total * 100,
                        K.coins(topValue, { mode = "compact" })
                    ) or "",
                } or {
                    label = text(isIncome and "finTopIncome" or "finTopExpense"),
                    unknown = true,
                    sub = text("finNoBookings"),
                },
            }
            local h = K.layoutCards(cards, content, 0, y, W)
            for index, spec in ipairs(specs) do
                cards[index].Set(spec)
            end
            y = y + h + 14

            -- chart and categories side by side (stacked when narrow)
            local entries = {}
            for category, amount in pairs(values) do
                entries[#entries + 1] = {
                    category = category,
                    label = K.categoryLabel(category),
                    copper = amount,
                    share = total > 0 and amount / total or 0,
                    count = summary.counts[(isIncome and "+" or "-") .. category] or 0,
                    icon = K.categoryIcon(category),
                }
            end
            table.sort(entries, function(a, b)
                if a.copper ~= b.copper then
                    return a.copper > b.copper
                end
                return a.category < b.category
            end)
            local stacked = W < 780
            local chartWidth = stacked and W or math.floor(W * 0.58)
            local sideWidth = stacked and W or W - chartWidth - L.gap
            local listHeight = math.max(120, #entries * categories.ROW + 44)
            local chartHeight = stacked and 220 or math.max(230, math.min(listHeight, 420))
            chartPanel.Place(
                0,
                y,
                chartWidth,
                chartHeight,
                text(isIncome and "financeHeadingIncomeChart" or "financeHeadingExpenseChart")
            )
            chart.Layout(chartWidth - 12, chartHeight - 40)
            local series = model.series(scope).series
            local buckets = {}
            local step = model.series(scope).step
            for _, bucket in ipairs(series) do
                local label = step == "hour" and date("%H:%M", bucket.t)
                    or step == "day" and date("%d.%m.", bucket.t)
                    or date("%m/%y", bucket.t)
                local title = step == "hour" and date("%d.%m. %H:00", bucket.t)
                    or step == "day" and date("%d.%m.%Y", bucket.t)
                    or date("%m/%Y", bucket.t)
                buckets[#buckets + 1] = { value = bucket[kind] or 0, label = label, title = title }
            end
            chart.Set(
                buckets,
                color,
                { emptyMessage = text(isIncome and "financeEmptyIncome" or "financeEmptyExpense") }
            )
            local sideTop = stacked and (y + chartHeight + L.gap) or y
            categoryPanel.Place(
                stacked and 0 or chartWidth + L.gap,
                sideTop,
                sideWidth,
                stacked and listHeight or chartHeight,
                text(isIncome and "financeHeadingIncomeSources" or "financeHeadingExpenseCategories")
            )
            if #entries == 0 then
                categories.Layout(8, 38, sideWidth - 16, {}, fs.category)
            else
                categories.Layout(8, 38, sideWidth - 16, entries, fs.category)
            end
            y = y + (stacked and (chartHeight + L.gap + listHeight) or chartHeight) + 16

            -- bookings
            y = y
                + sections[2].Place(
                    0,
                    y,
                    W,
                    text("finHeadingBookings"),
                    fs.category and text("finFilteredBy"):format(K.categoryLabel(fs.category)) or nil
                )
                + 8
            categoryMenu.Sync()
            resetButton:SetText(text("finResetFilters"))
            y = K.flowControls(
                content,
                { { search, 190 }, { categoryMenu, 190 }, { minBox, 80 }, { maxBox, 80 }, { resetButton, 120 } },
                0,
                y,
                W
            ) + 10
            local filter = { kind = kind, category = fs.category, text = fs.text, min = fs.min, max = fs.max }
            local list = listFor(cache, scope, filter, fs.sortKey, fs.desc)
            local visible = math.max(6, math.min(12, #list))
            local tableHeight = L.head + 1 + visible * L.row
            bookings.frame:ClearAllPoints()
            bookings.frame:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
            bookings.SetSort(fs.sortKey, fs.desc)
            bookings.Layout(W, tableHeight)
            bookings.SetData(list)
            if #list == 0 then
                local filtered = fs.category or fs.text ~= "" or fs.min or fs.max
                bookings.empty.Set(filtered and {
                    title = text("finNoMatchTitle"),
                    message = text("finNoMatchHint"),
                    button = {
                        text("finResetFilters"),
                        function()
                            reset()
                            env.refresh()
                        end,
                    },
                } or {
                    title = text("finNoBookingsTitle"),
                    message = text(isIncome and "financeEmptyIncome" or "financeEmptyExpense"),
                })
            else
                bookings.empty.Set(nil)
            end
            bookings.frame:Show()
            y = y + tableHeight + 8
            host.SetUsed(y + 8)
        end
        return page
    end
end

addon.financePages.income = flowPage("income")
addon.financePages.expense = flowPage("expense")

-- transactions -------------------------------------------------------------------------------------------------------
addon.financePages.transactions = function(area, env)
    local page = {}
    page.frame = CreateFrame("Frame", nil, area)
    local state = env.state.pages
    state.transactions = state.transactions
        or { kind = "all", category = nil, text = "", min = nil, max = nil, sortKey = "t", desc = true }
    local fs = state.transactions
    local search = K.search(page.frame, 200, function(value)
        fs.text = value:lower()
        env.refresh()
    end)
    local kindMenu = K.dropdown(page.frame, 150, function()
        local list = {}
        for _, value in ipairs({ "all", "income", "expense", "other" }) do
            list[#list + 1] = { value, text("financeFilter_" .. value) }
        end
        return list
    end, function(value)
        return fs.kind == value
    end, function(value)
        fs.kind = value
        env.refresh()
    end)
    local categoryMenu = K.dropdown(page.frame, 190, function()
        local list = { { "*", text("finAllCategories") } }
        local seen = {}
        for _, list2 in ipairs({ finance.income, finance.expense }) do
            for _, category in ipairs(list2) do
                if not seen[category] then
                    seen[category] = true
                    list[#list + 1] = { category, K.categoryLabel(category) }
                end
            end
        end
        for _, category in ipairs({ "transfer", "untracked" }) do
            list[#list + 1] = { category, K.categoryLabel(category) }
        end
        table.sort(list, function(a, b)
            return a[1] == "*" or (b[1] ~= "*" and a[2] < b[2])
        end)
        return list
    end, function(value)
        return (fs.category or "*") == value
    end, function(value)
        fs.category = value ~= "*" and value or nil
        env.refresh()
    end)
    local minBox = amountBox(page.frame, 80, "finMinAmount", function(value)
        fs.min = value
        env.refresh()
    end)
    local maxBox = amountBox(page.frame, 80, "finMaxAmount", function(value)
        fs.max = value
        env.refresh()
    end)
    local resetButton = ui.button(page.frame, { kind = "secondary" })
    local function reset()
        fs.kind, fs.category, fs.text, fs.min, fs.max = "all", nil, "", nil, nil
        search.SetValue("")
        minBox.SetValue(nil)
        maxBox.SetValue(nil)
    end
    resetButton:SetScript("OnClick", function()
        reset()
        env.refresh()
    end)
    page.ResetFilters = reset

    -- detail strip of the selected booking
    local detail = K.surface(page.frame)
    detail.title = ui.text(detail, "GameFontNormal", "LEFT", C.gold)
    detail.body = ui.text(detail, "GameFontHighlightSmall", "LEFT", C.text)
    detail.body:SetWordWrap(true)
    detail.amount = ui.text(detail, "GameFontHighlight", "RIGHT")
    detail.change = ui.button(detail, { kind = "secondary" })
    detail.hint = ui.text(detail, "GameFontDisableSmall", "LEFT", C.muted)
    detail.hint:SetWordWrap(true)

    local cache = {}
    local grid
    grid = K.table(page.frame, {
        rowHeight = L.row,
        sortKey = fs.sortKey,
        descending = fs.desc,
        tooltip = tooltipOf,
        onSort = function(key, desc)
            fs.sortKey, fs.desc = key, desc
            env.refresh()
        end,
        isSelected = function(row)
            return fs.selected == row.tx
        end,
        onSelect = function(row)
            fs.selected = fs.selected ~= row.tx and row.tx or nil
            fs.selectedKey = row.key
            page.Detail()
            grid.Paint()
        end,
        emptyIcon = "Interface\\Icons\\INV_Scroll_03",
        columns = bookingColumns({ split = true }),
    })
    grid.iconOf = function(row)
        return K.categoryIcon(row.category)
    end
    page.table, page.filters = grid, fs

    local function selectedRow()
        for _, row in ipairs(grid.list) do
            if row.tx == fs.selected then
                return row
            end
        end
    end
    detail.change:SetScript("OnClick", function()
        local row = selectedRow()
        if not row then
            return
        end
        local choices = {}
        for _, category in ipairs(row.a > 0 and finance.income or finance.expense) do
            choices[#choices + 1] = category
        end
        choices[#choices + 1] = "transfer"
        local current, nextCategory = finance.category(row.tx), choices[1]
        for index, category in ipairs(choices) do
            if category == current then
                nextCategory = choices[index % #choices + 1]
                break
            end
        end
        local entry = finance.db().characters[row.key]
        if entry then
            finance.recategorize(entry, row.tx, nextCategory)
        end
        env.refresh()
    end)

    function page.Detail()
        local row = selectedRow()
        detail.change:SetText(text("financeRecategorize"))
        if not row then
            detail.title:SetText(text("finDetailNone"))
            detail.body:SetText("")
            detail.amount:SetText("")
            detail.change:Hide()
            detail.hint:SetText(text("finDetailHint"))
            return
        end
        detail.title:SetText(date("%d.%m.%Y %H:%M", row.t) .. "  ·  " .. row.name)
        detail.body:SetText(
            K.categoryLabel(row.category) .. ((row.tx.d and row.tx.d ~= "") and ("  ·  " .. row.tx.d) or "")
        )
        K.fitMoney(detail.amount, row.a, 220, { signed = true })
        K.setColor(detail.amount, row.a > 0 and C.green or C.red)
        detail.change:Show()
        detail.hint:SetText(finance.neutral[row.category] and text("finTransferNote") or text("finRecategorizeNote"))
    end

    function page.Update(width, height)
        page.frame:ClearAllPoints()
        page.frame:SetPoint("TOPLEFT", area, "TOPLEFT", 0, 0)
        page.frame:SetSize(width, height)
        local scope = env.scope()
        categoryMenu.Sync()
        kindMenu.Sync()
        resetButton:SetText(text("finResetFilters"))
        local controlsBottom = K.flowControls(page.frame, {
            { search, 200 },
            { kindMenu, 150 },
            { categoryMenu, 190 },
            { minBox, 80 },
            { maxBox, 80 },
            { resetButton, 120 },
        }, 0, 0, width)
        local list = listFor(
            cache,
            scope,
            { kind = fs.kind, category = fs.category, text = fs.text, min = fs.min, max = fs.max },
            fs.sortKey,
            fs.desc
        )
        -- the balance column exists only where the bookings of one character are complete
        local balance = false
        if scope.selected ~= model.ALL then
            for index = 1, math.min(#list, 50) do
                if list[index].saldo ~= nil then
                    balance = true
                    break
                end
            end
        end
        for _, column in ipairs(grid.cols) do
            if column.id == "saldo" then
                column.hidden = not balance
            end
        end
        if fs.selected and not selectedRow() and fs.selectedKey then
            -- keep the selection only while the booking is still in the list
            local found
            for _, row in ipairs(list) do
                if row.tx == fs.selected then
                    found = true
                    break
                end
            end
            if not found then
                fs.selected = nil
            end
        end

        -- detail strip (bottom), count line, then the table takes what is left
        local detailHeight = 62
        local top = controlsBottom + 10
        local countLine = page.countLine or ui.text(page.frame, "GameFontDisableSmall", "LEFT", C.muted)
        page.countLine = countLine
        countLine:ClearAllPoints()
        countLine:SetPoint("TOPLEFT", page.frame, "TOPLEFT", 2, -top)
        countLine:SetWidth(width - 4)
        local totalCount = model.count(scope, {})
        countLine:SetText(text("finCountOf"):format(#list, totalCount))
        top = top + 18
        local tableHeight = math.max(L.head + 1 + L.row * 3, height - top - detailHeight - L.gap)
        grid.frame:ClearAllPoints()
        grid.frame:SetPoint("TOPLEFT", page.frame, "TOPLEFT", 0, -top)
        grid.SetSort(fs.sortKey, fs.desc)
        grid.Layout(width, tableHeight)
        grid.SetData(list)
        if #list == 0 then
            local filtered = fs.kind ~= "all" or fs.category or fs.text ~= "" or fs.min or fs.max
            grid.empty.Set(filtered and {
                title = text("finNoMatchTitle"),
                message = text("finNoMatchHint"),
                button = {
                    text("finResetFilters"),
                    function()
                        reset()
                        env.refresh()
                    end,
                },
            } or { title = text("finNoBookingsTitle"), message = text("financeEmptyTransactions") })
        else
            grid.empty.Set(nil)
        end
        grid.frame:Show()
        detail:ClearAllPoints()
        detail:SetPoint("TOPLEFT", page.frame, "TOPLEFT", 0, -(top + tableHeight + L.gap))
        detail:SetSize(width, detailHeight)
        local buttonWidth = 170
        detail.change:ClearAllPoints()
        detail.change:SetPoint("TOPRIGHT", detail, "TOPRIGHT", -8, -8)
        detail.change:SetSize(buttonWidth, 22)
        detail.amount:ClearAllPoints()
        detail.amount:SetPoint("TOPRIGHT", detail.change, "TOPLEFT", -10, -3)
        detail.amount:SetWidth(200)
        detail.title:ClearAllPoints()
        detail.title:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -8)
        detail.title:SetWidth(math.max(40, width - buttonWidth - 240))
        detail.body:ClearAllPoints()
        detail.body:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -26)
        detail.body:SetWidth(math.max(40, width - 20))
        detail.body:SetHeight(14)
        detail.hint:ClearAllPoints()
        detail.hint:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -43)
        detail.hint:SetWidth(math.max(40, width - 20))
        detail.hint:SetHeight(14)
        page.Detail()
        page.visibleCount, page.totalCount = #list, totalCount
    end
    return page
end

-- export -------------------------------------------------------------------------------------------------------------
-- CSV for the copy window: nothing is written to disk. Every type says what it contains and how many lines.
addon.financePages.export = function(area, env)
    local page = {}
    local host = K.scrollPage(area)
    local content = host.content
    page.frame = host.frame
    local state = env.state.pages
    state.export = state.export or { readable = false }
    local fs = state.export
    local sections = { K.section(content), K.section(content) }
    local note = K.note(content)
    local readable = ui.button(content, { kind = "secondary" })
    readable:SetScript("OnClick", function()
        fs.readable = not fs.readable
        env.refresh()
    end)
    local cards = {}
    for index = 1, 5 do
        local card = K.card(content, {})
        cards[index] = card
    end
    local buttons = {}
    for index = 1, 5 do
        buttons[index] = ui.button(content, { kind = "primary" })
    end
    local window

    local function show(title, hint, csv)
        window = window or addon.CreateReportWindow({ width = 760, height = 520 })
        window.setReport(title, hint, csv)
        window:Show()
        if window.selectAll then
            window.selectAll()
        end
    end

    -- the export types: id, title key, builder(scope) -> csv, shown, total, or nil when there is nothing to export
    local function types(scope)
        local E = addon.financeExport
        local options = { readable = fs.readable, categoryLabel = K.categoryLabel }
        local function fromList(builder, list, extra)
            if not list or #list == 0 then
                return nil
            end
            local opts = { readable = fs.readable, categoryLabel = K.categoryLabel }
            for k, v in pairs(extra or {}) do
                opts[k] = v
            end
            local csv, shown, total = builder(list, opts)
            return { csv = csv, shown = shown, total = total }
        end
        local transactionsFilter = env.state.pages.transactions or {}
        local result = {}
        result[1] = {
            id = "transactions",
            build = function()
                return fromList(
                    E.transactions,
                    model.transactions(scope, {
                        kind = transactionsFilter.kind,
                        category = transactionsFilter.category,
                        text = transactionsFilter.text,
                        min = transactionsFilter.min,
                        max = transactionsFilter.max,
                    }),
                    options
                )
            end,
            info = function()
                return text("finExportFilterInfo"):format(
                    transactionsFilter.kind and text("financeFilter_" .. transactionsFilter.kind)
                        or text("financeFilter_all"),
                    text("financePeriod_" .. scope.period)
                )
            end,
        }
        result[2] = {
            id = "incomeOnly",
            build = function()
                return fromList(E.transactions, model.transactions(scope, { kind = "income" }), options)
            end,
            info = function()
                return text("financePeriod_" .. scope.period)
            end,
        }
        result[3] = {
            id = "expenseOnly",
            build = function()
                return fromList(E.transactions, model.transactions(scope, { kind = "expense" }), options)
            end,
            info = function()
                return text("financePeriod_" .. scope.period)
            end,
        }
        result[4] = {
            id = "wealth",
            build = function()
                local wealth = model.wealth(scope)
                if not wealth.rows or #wealth.rows == 0 then
                    return nil
                end
                local csv, shown, total = E.wealth(wealth, {
                    readable = fs.readable,
                    rowLabel = function(id)
                        return text("assetsRow_" .. id)
                    end,
                })
                return { csv = csv, shown = shown, total = total }
            end,
            info = function()
                return text("finExportWealthInfo")
            end,
        }
        result[5] = {
            id = "auctions",
            build = function()
                local entry = model.book(scope)
                local book = entry and entry.book
                if not book or not book.rows or #book.rows == 0 then
                    return nil
                end
                return fromList(E.auctions, book.rows, { itemName = addon.assets.itemName })
            end,
            info = function()
                return text("finExportAuctionsInfo")
            end,
        }
        return result
    end

    function page.Update(width, height)
        local W = host.Layout(width, height)
        local scope = env.scope()
        local y = 0
        y = y + sections[1].Place(0, y, W, text("financeSection_export"), text("finExportSubtitle")) + 8
        y = y + note.Place(0, y, W, text("finExportNote")) + 10
        readable:SetText(text(fs.readable and "finReadableOn" or "finReadableOff"))
        readable:SetSelected(fs.readable)
        readable:ClearAllPoints()
        readable:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        readable:SetSize(260, L.control - 2)
        readable:SetScript("OnEnter", function(self)
            K.tooltip(self, text("finReadableTitle"), { text("finReadableHint") }, "ANCHOR_TOP")
        end)
        readable:SetScript("OnLeave", K.hideTooltip)
        y = y + L.control + 12
        y = y + sections[2].Place(0, y, W, text("finExportTypes")) + 8
        local list = types(scope)
        local perRow = math.max(1, math.min(3, math.floor((W + L.gap) / (270 + L.gap))))
        local cardWidth = math.floor((W - L.gap * (perRow - 1)) / perRow)
        local cardHeight = L.card + 4 + 24 + L.gap -- card, button below it, gap
        local column, rowTop = 0, y
        for index, entry in ipairs(list) do
            if column >= perRow then
                column, rowTop = 0, rowTop + cardHeight + L.gap
            end
            local card, button = cards[index], buttons[index]
            local count
            -- the count is cheap for the list types; the text itself is built only when the button is pressed
            if entry.id == "wealth" then
                local wealth = model.wealth(scope)
                count = wealth.rows and #wealth.rows or 0
            elseif entry.id == "auctions" then
                local book = model.book(scope).book
                count = book and book.rows and #book.rows or 0
            else
                local filter =
                    { kind = entry.id == "incomeOnly" and "income" or entry.id == "expenseOnly" and "expense" or nil }
                if entry.id == "transactions" then
                    local tf = env.state.pages.transactions or {}
                    filter = { kind = tf.kind, category = tf.category, text = tf.text, min = tf.min, max = tf.max }
                end
                count = model.count(scope, filter)
            end
            card:ClearAllPoints()
            card:SetPoint("TOPLEFT", content, "TOPLEFT", column * (cardWidth + L.gap), -rowTop)
            card:SetSize(cardWidth, L.card)
            local capped = count > addon.financeExport.LIMIT
            card.Set({
                label = text("finExportType_" .. entry.id),
                text = count > 0 and text("finLines"):format(count) or nil,
                unknown = count == 0,
                sub = count == 0 and text("finExportNothing")
                    or (capped and text("finExportCapped"):format(addon.financeExport.LIMIT) or entry.info()),
                subColor = capped and C.orange or C.muted,
                tip = { text("finExportTip_" .. entry.id) },
            })
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -4)
            button:SetText(text("finExportCreate"))
            button:SetSize(cardWidth, 24)
            button:SetEnabled(count > 0)
            button:SetScript("OnClick", function()
                local data = entry.build()
                if data then
                    show(
                        text("finExportType_" .. entry.id),
                        text("finExportWindowHint"):format(data.shown, data.total),
                        data.csv
                    )
                end
            end)
            button:Show()
            column = column + 1
            if index == #list then
                y = rowTop + cardHeight - L.gap
            end
        end
        host.SetUsed(y + 12)
    end
    page.types = types
    return page
end
