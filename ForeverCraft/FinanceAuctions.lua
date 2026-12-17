local _, addon = ...

-- "My auctions" (0.1.226, rebuilt in 0.1.229), a page of the finance window. Layout only: every figure comes from
-- addon.assets.book() (AuctionBook.lua), the same data as the wealth statement. Nothing is bought, sold or cancelled
-- here, and opening the page never searches the auction house.
--
-- The page shows the key figures, a filter bar and one full-width, sortable list. The list is a virtual table (only the
-- rows that fit exist as frames); the times left run on the shared module timer (assets.onTick) and only repaint the
-- visible rows while the page is shown. The details of one auction open in their own window (FinanceAuctionDetail.lua).

local assets = addon.assets
local K, ui = addon.fin, addon.ui
local L, C = K.L, K.c
local text = K.text
local D -- the detail window module (loaded after this file)

-- 64g 20s 3c in fixed colours, no coin pictures (kept for the diagnosis report and other callers)
local function coin(copper, signed)
    if copper == nil then
        return text("abd_unknown")
    end
    local sign = copper < 0 and "-" or (signed and copper > 0) and "+" or ""
    local value = math.floor(math.abs(copper) + 0.5)
    local gold, silver, rest = math.floor(value / 10000), math.floor(value % 10000 / 100), value % 100
    local parts = {}
    if gold > 0 then
        parts[#parts + 1] = ("|cffffd100%d|r|cffffd100g|r"):format(gold)
    end
    if gold > 0 or silver > 0 then
        parts[#parts + 1] = ("%d|cffc0c0c0s|r"):format(silver)
    end
    parts[#parts + 1] = ("%d|cffeda55fc|r"):format(rest)
    return sign .. table.concat(parts, " ")
end
addon.assets.coin = coin

local POSITIONS = { "all", "cheapest", "tie", "undercut", "noForeign", "stale", "incomplete", "unknown" }
local STATUS = { "all", "active", "sold" }
local RESULTS = { "all", "profit", "loss" }
local POSITION_COLORS = {
    cheapest = C.green,
    tie = C.yellow,
    undercut = C.red,
    noForeign = C.green,
    stale = C.grey,
    incomplete = C.grey,
    unknown = C.grey,
}
local TIME_COLORS = { green = C.green, yellow = C.yellow, orange = C.orange, red = C.red, grey = C.grey }

local function itemLabel(itemID)
    local get = C_Item and C_Item.GetItemInfo
    if get and itemID then
        local name, link = get(itemID)
        if link then
            return link
        end
        if name then
            return name
        end
    end
    return assets.itemName(itemID) or (itemID and ("item:" .. itemID) or "?")
end

local function rowKey(row)
    return tostring(row.char) .. ":" .. tostring(row.id)
end

-- one rule for the colour of the time left: over 6 h green, over 1 h yellow, over 15 min orange, up to 15 min red,
-- expired or unknown grey; `elapsed` is the time since the list was read (the shared timer only repaints)
local function timeOf(row, elapsed)
    if row.state == "expired" then
        return text("abt_expired"), TIME_COLORS.grey
    end
    if row.left == nil or row.state ~= "active" then
        if row.state == "sold" or row.state == "soldUnconfirmed" then
            return text("abst_sold"):match("^[^,]+"), TIME_COLORS.grey
        end
        return text("abt_unknown"), TIME_COLORS.grey
    end
    local left = math.max(0, row.left - (elapsed or 0))
    local value = assets.formatLeft(left, row.accuracy == "band")
    if row.accuracy == "band" then
        value = text("abt_upTo"):format(value)
    end
    return value, TIME_COLORS[assets.timeClass(left)] or TIME_COLORS.grey
end

assets.timeOf = timeOf

function addon.CreateAuctionsPane(parent, env)
    local state = env.state
    state.filter, state.sort, state.descending = state.filter or "all", state.sort or "left", state.descending or false
    state.text = state.text or ""
    state.position, state.result = state.position or "all", state.result or "all"
    D = D or addon.auctionDetail

    local view = { rows = {}, list = {} }
    local host = K.scrollPage(parent)
    view.pane = host.frame
    local content = host.content
    local sections = { K.section(content), K.section(content) }
    local cards = {}
    for index = 1, 9 do
        cards[index] = K.card(content, {})
    end

    -- filters
    local function refresh()
        if env.refresh then
            env.refresh()
        end
    end
    local search = K.search(content, 190, function(value)
        state.text = value:lower()
        refresh()
    end)
    local statusMenu = K.dropdown(content, 150, function()
        local list = {}
        for _, value in ipairs(STATUS) do
            list[#list + 1] = { value, text("abf_" .. value) }
        end
        return list
    end, function(value)
        return state.filter == value
    end, function(value)
        state.filter = value
        refresh()
    end)
    local categoryMenu = K.dropdown(content, 170, function()
        local list = { { 0, text("abf_categoryAll") } }
        local get = C_Item and C_Item.GetItemClassInfo or rawget(_G, "GetItemClassInfo")
        for _, category in ipairs(view.categories or {}) do
            list[#list + 1] = { category, get and get(category) or tostring(category) }
        end
        return list
    end, function(value)
        return (state.category or 0) == value
    end, function(value)
        state.category = value ~= 0 and value or nil
        refresh()
    end)
    local positionMenu = K.dropdown(content, 170, function()
        local list = {}
        for _, value in ipairs(POSITIONS) do
            list[#list + 1] = { value, value == "all" and text("finPositionAll") or text("abp_" .. value) }
        end
        return list
    end, function(value)
        return state.position == value
    end, function(value)
        state.position = value
        refresh()
    end)
    local resultMenu = K.dropdown(content, 150, function()
        local list = {}
        for _, value in ipairs(RESULTS) do
            list[#list + 1] = { value, value == "all" and text("finResultAll") or text("abf_" .. value) }
        end
        return list
    end, function(value)
        return state.result == value
    end, function(value)
        state.result = value
        refresh()
    end)
    local soonButton = ui.button(content, { kind = "secondary" })
    soonButton:SetScript("OnClick", function()
        state.soon = not state.soon
        refresh()
    end)
    local costButton = ui.button(content, { kind = "secondary" })
    costButton:SetScript("OnClick", function()
        state.noCost = not state.noCost
        refresh()
    end)
    local resetButton = ui.button(content, { kind = "secondary" })
    local function reset()
        state.filter, state.text, state.position, state.result = "all", "", "all", "all"
        state.category, state.soon, state.noCost = nil, false, false
        search.SetValue("")
    end
    resetButton:SetScript("OnClick", function()
        reset()
        refresh()
    end)
    view.Reset = reset

    -- the list
    local function lookup(key)
        for _, row in ipairs(view.list) do
            if rowKey(row) == key then
                local copy = {}
                for k, v in pairs(row) do
                    copy[k] = v
                end
                if copy.left and copy.state == "active" then
                    copy.left = math.max(0, copy.left - (time() - (view.readAt or time())))
                    copy.timeClass = assets.timeClass(copy.left)
                end
                return copy
            end
        end
        for _, row in ipairs(view.book and view.book.rows or {}) do
            if rowKey(row) == key then
                return row
            end
        end
    end
    view.lookup = lookup
    local function open(row)
        state.selected = rowKey(row)
        D = D or addon.auctionDetail
        if D then
            D.Show(state.selected, lookup)
        end
        view.grid.Paint()
    end
    local grid
    grid = K.table(content, {
        rowHeight = L.row,
        sortKey = state.sort,
        descending = state.descending,
        isSelected = function(row)
            return state.selected == rowKey(row)
        end,
        onSelect = open,
        onSort = function(key, desc)
            state.sort, state.descending = key, desc
            refresh()
        end,
        tooltip = function(owner, row)
            GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
            if row.itemID then
                GameTooltip:SetHyperlink("item:" .. row.itemID)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(text("abst_" .. row.state), 1, 0.82, 0)
            if row.expiresAt and row.state == "active" then
                local when = timeOf(row, time() - (view.readAt or time()))
                GameTooltip:AddLine(text("abc_left") .. ": " .. when, 1, 1, 1)
                if row.accuracy == "band" then
                    GameTooltip:AddLine(text("abt_approx"), 0.7, 0.7, 0.7, true)
                end
            end
            if row.position then
                GameTooltip:AddLine(text("abc_position") .. ": " .. text("abp_" .. row.position), 1, 1, 1)
            end
            GameTooltip:AddLine(text("finOpenDetails"), 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end,
        emptyIcon = ui.ICONS and ui.ICONS.auctionHouse or nil,
        columns = {
            {
                id = "name",
                title = text("abc_name"),
                justify = "LEFT",
                min = 160,
                flex = 3,
                icon = true,
                defaultDescending = false,
                text = function(r)
                    return itemLabel(r.itemID)
                end,
            },
            {
                id = "quantity",
                title = text("abc_quantity"),
                justify = "RIGHT",
                min = 44,
                priority = 6,
                text = function(r)
                    return r.quantity and tostring(r.quantity) or "?"
                end,
            },
            {
                id = "unit",
                title = text("abc_unit"),
                justify = "RIGHT",
                min = 100,
                flex = 1,
                priority = 4,
                money = function(r)
                    return r.unit
                end,
                color = function(r)
                    return r.unit == nil and C.grey or C.white
                end,
            },
            {
                id = "capital",
                title = text("abc_capital"),
                justify = "RIGHT",
                min = 104,
                flex = 1,
                priority = 3,
                money = function(r)
                    return r.cost and r.cost.total, r.cost and r.cost.estimate
                end,
                color = function(r)
                    return (r.cost and r.cost.total) and C.white or C.grey
                end,
            },
            {
                id = "gross",
                title = text("abc_gross"),
                justify = "RIGHT",
                min = 100,
                flex = 1,
                priority = 5,
                money = function(r)
                    return r.gross
                end,
                color = function(r)
                    return r.gross == nil and C.grey or C.white
                end,
            },
            {
                id = "net",
                title = text("abc_net"),
                justify = "RIGHT",
                min = 100,
                flex = 1,
                priority = 2,
                money = function(r)
                    return r.net, r.feeStatus == "estimated"
                end,
                color = function(r)
                    return r.net == nil and C.grey or C.white
                end,
            },
            {
                id = "profit",
                title = text("abc_profit"),
                justify = "RIGHT",
                min = 108,
                flex = 1,
                priority = 1,
                signed = true,
                money = function(r)
                    return r.profit, r.profitKind == "estimated"
                end,
                color = function(r)
                    return r.profit == nil and C.grey or K.signColor(r.profit)
                end,
            },
            {
                id = "position",
                title = text("finColPosition"),
                fullTitle = text("abc_position"),
                justify = "LEFT",
                min = 92,
                flex = 0.6,
                priority = 7,
                defaultDescending = false,
                text = function(r)
                    return text("abp_" .. (r.position or "unknown"))
                end,
                color = function(r)
                    return POSITION_COLORS[r.position or "unknown"] or C.grey
                end,
            },
            {
                id = "left",
                title = text("abc_left"),
                justify = "RIGHT",
                min = 84,
                defaultDescending = false,
                text = function(r)
                    return (timeOf(r, time() - (view.readAt or time())))
                end,
                color = function(r)
                    return select(2, timeOf(r, time() - (view.readAt or time())))
                end,
            },
        },
    })
    grid.iconOf = function(row)
        return row.itemID and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(row.itemID)
    end
    view.grid = grid
    local footnote = ui.text(content, "GameFontDisableSmall", "LEFT", C.muted)
    footnote:SetWordWrap(true)

    -- the figures -------------------------------------------------------------------------------------------------
    local function specs(book, totals)
        local b = book or totals
        local known = book ~= nil
        local list = {}
        local activeNote
        if known then
            activeNote = b.expired > 0 and text("abs_expired"):format(b.expired)
                or b.unconfirmed > 0 and text("abs_unconfirmed"):format(b.unconfirmed)
                or b.noBuyout > 0 and text("abs_noBuyout"):format(b.noBuyout)
                or nil
        end
        list[1] = {
            label = text("abm_active"),
            text = known and tostring(b.active) or nil,
            unknown = not known,
            sub = known and (activeNote or text("finItemsListed"):format(b.quantity)) or text("finNotRead"),
            subColor = activeNote and C.orange or C.muted,
            onClick = function()
                state.filter = "active"
                refresh()
            end,
            tip = { text("assetsTip_auctionCount") },
        }
        local costKnown = known and (b.capitalKnown + b.capitalEstimated) > 0
        list[2] = {
            label = text("abm_capital"),
            copper = costKnown and b.capital or nil,
            unknown = not costKnown,
            estimated = known and b.capitalEstimated > 0,
            color = C.gold,
            sub = known and text("abs_cost"):format(b.capitalKnown, b.capitalEstimated, b.costUnknown)
                or text("finNotRead"),
            tip = { text("finCapitalExplain") },
        }
        list[3] = {
            label = text("abm_gross"),
            copper = known and b.gross or nil,
            unknown = not known,
            sub = known and text("finGrossNote") or text("finNotRead"),
            tip = { text("finGrossExplain") },
        }
        local estimatedCut = known and book.meta and book.meta.cut == "estimated"
        list[4] = {
            label = text("finFeeShort"),
            copper = known and b.fee or nil,
            unknown = not known,
            estimated = estimatedCut,
            sub = estimatedCut and text("abx_cutEstimated"):match("^[^(]+") or "",
            tip = { text("finFeeExplain") },
        }
        list[5] = {
            label = text("abm_net"),
            copper = known and b.net or nil,
            unknown = not known,
            color = C.gold,
            estimated = estimatedCut,
            sub = known and text("abs_net") or text("finNotRead"),
            tip = { text("assetsTip_auctionNet"), text("finNetNotTotalTwice") },
        }
        local hasProfit = known and b.profitRows > 0
        list[6] = {
            label = text("abm_profit"),
            copper = hasProfit and b.profit or nil,
            unknown = not hasProfit,
            signed = true,
            estimated = hasProfit and b.profitEstimated,
            color = hasProfit and K.signColor(b.profit) or nil,
            sub = known
                    and (text("abs_profitCover"):format(b.profitRows, b.active) .. (b.roi and ("  ·  " .. ("%.1f %%"):format(
                        b.roi
                    )) or "") .. (b.profitEstimated and ("  ·  " .. text("abs_estimate")) or ""))
                or text("finNotRead"),
            tip = { text("finProfitExplain") },
        }
        local pending = b.pending
        list[7] = {
            label = text("abm_pending"),
            copper = pending and pending.value or nil,
            unknown = pending == nil,
            sub = pending and (pending.ambiguous or pending.count > 0) and text("abs_pending") or "",
            tip = { text("assetsTipPendingUnconfirmed") },
        }
        list[8] = {
            label = text("abm_soon"),
            text = known and tostring(b.soon) or nil,
            unknown = not known,
            color = known and b.soon > 0 and C.gold or nil,
            sub = known and text("abs_soon") or text("finNotRead"),
            onClick = function()
                state.soon = true
                refresh()
            end,
        }
        list[9] = {
            label = text("abm_deposit"),
            copper = known and b.depositKnown > 0 and b.deposit or nil,
            unknown = not (known and b.depositKnown > 0),
            sub = known and text("abs_depositCover"):format(b.depositKnown, b.active) or text("finNotRead"),
            tip = { text("finDepositNote") },
        }
        return list
    end

    local function filtered(rows)
        local list = rows
        local function narrow(options)
            list = assets.filterRows(list, options)
        end
        if state.filter ~= "all" then
            narrow({ filter = state.filter })
        end
        if state.result ~= "all" then
            narrow({ filter = state.result })
        end
        if state.soon then
            narrow({ filter = "soon" })
        end
        if state.noCost then
            narrow({ filter = "noCost" })
        end
        if state.position ~= "all" then
            local out = {}
            for _, row in ipairs(list) do
                if (row.position or "unknown") == state.position then
                    out[#out + 1] = row
                end
            end
            list = out
        end
        if (state.text or "") ~= "" or state.category then
            narrow({ text = state.text, category = state.category })
        end
        if list == rows then
            list = {}
            for index, row in ipairs(rows) do
                list[index] = row
            end
        end
        return assets.sortRows(list, state.sort, state.descending)
    end

    function view.Apply(options)
        local value = options and options.filter
        if value == nil then
            return
        end
        reset()
        if value == "active" or value == "sold" then
            state.filter = value
        elseif value == "soon" then
            state.soon = true
        elseif value == "noCost" then
            state.noCost = true
        elseif value == "profit" or value == "loss" then
            state.result = value
        elseif value == "undercut" then
            state.position = "undercut"
        end
    end

    -- width/height: the size of the page area
    function view.update(keys, width, height)
        local book, totals
        if env.book then
            book, totals = env.book(keys)
        else
            book, totals = assets.book(keys, nil, time())
        end
        local b = book or totals
        local W = host.Layout(width, height)
        if book ~= view.book then
            view.readAt = time()
        end
        view.book = book
        local y = 0
        y = y
            + sections[1].Place(
                0,
                y,
                W,
                text("finHeadingAuctions"),
                book
                        and text("abx_status"):format(
                            date("%d.%m. %H:%M", b.meta.at),
                            assets.formatLeft(math.max(0, time() - b.meta.at), time() - b.meta.at > 3600) or "?",
                            text(
                                "assetsQuality_"
                                    .. (
                                        (b.unconfirmed > 0 or b.costUnknown > 0 or b.failed > 0 or b.unread > 0)
                                            and "partial"
                                        or "ok"
                                    )
                            )
                        )
                    or nil
            )
            + 8
        local h = K.layoutCards(cards, content, 0, y, W)
        for index, spec in ipairs(specs(book, totals)) do
            cards[index].Set(spec)
        end
        y = y + h + 14
        y = y + sections[2].Place(0, y, W, text("finHeadingList")) + 8

        -- categories present in the list
        view.categories = {}
        local seen = {}
        for _, row in ipairs(book and book.rows or {}) do
            if row.category and not seen[row.category] then
                seen[row.category] = true
                view.categories[#view.categories + 1] = row.category
            end
        end
        table.sort(view.categories)
        statusMenu.Sync()
        categoryMenu.Sync()
        positionMenu.Sync()
        resultMenu.Sync()
        soonButton:SetText(text("finFilterSoon"))
        soonButton:SetSelected(state.soon)
        costButton:SetText(text("finFilterNoCost"))
        costButton:SetSelected(state.noCost)
        resetButton:SetText(text("finResetFilters"))
        local controls = {
            { search, 190 },
            { statusMenu, 150 },
            { categoryMenu, 170 },
            { positionMenu, 170 },
            { resultMenu, 150 },
            { soonButton, 170 },
            { costButton, 210 },
            { resetButton, 110 },
        }
        local rowTop = K.flowControls(content, controls, 0, y, W) - L.control
        y = rowTop + L.control + 10

        local rows = book and book.rows or {}
        view.list = filtered(rows)
        local tableHeight = math.max(L.head + 1 + 8 * L.row, height - y - 44)
        grid.frame:ClearAllPoints()
        grid.frame:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        grid.SetSort(state.sort, state.descending)
        grid.Layout(W, tableHeight)
        grid.SetData(view.list)
        -- empty states: the reason, not just "nothing"
        local reason
        if not addon.modules.enabled("finance") then
            reason = "abe_off"
        elseif not book then
            reason = totals and totals.failed > 0 and "abe_failedEmpty" or "abe_never"
        elseif #rows == 0 then
            reason = "abe_none"
        elseif #view.list == 0 then
            reason = "abe_noMatch"
        end
        if reason then
            grid.empty.Set({
                title = text(reason == "abe_noMatch" and "finNoMatchTitle" or "finNoAuctionsTitle"),
                message = text(reason),
                button = reason == "abe_noMatch" and {
                    text("finResetFilters"),
                    function()
                        reset()
                        refresh()
                    end,
                } or nil,
            })
        else
            grid.empty.Set(nil)
        end
        grid.frame:Show()
        y = y + tableHeight + 6

        -- note under the list
        local parts = {}
        if book then
            if b.failed > 0 then
                parts[#parts + 1] = text("abe_failed")
            end
            if b.pending and b.pending.ambiguous then
                parts[#parts + 1] = text("abx_pendingNote")
            end
        end
        parts[#parts + 1] = text("abx_hint")
        footnote:ClearAllPoints()
        footnote:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -y)
        footnote:SetWidth(W - 4)
        footnote:SetText(table.concat(parts, "  "))
        y = y + math.max(14, math.ceil(footnote:GetStringHeight() or 14)) + 8
        host.SetUsed(y)
        if D == nil then
            D = addon.auctionDetail
        end
        if D then
            D.Refresh()
        end
        view.height = y
        return y
    end

    -- the shared timer: only the visible rows and the open detail window repaint, only while shown
    assets.onTick(function()
        if parent:IsVisible() and view.pane:IsVisible() and grid.w then
            grid.Paint()
            if addon.auctionDetail then
                addon.auctionDetail.Refresh()
            end
        end
    end)
    return view
end

-- the page of the finance window
-- ----------------------------------------------------------------------------------------
addon.financePages = addon.financePages or {}
addon.financePages.myAuctions = function(area, env)
    local model = addon.financeModel
    local state = env.state.pages
    state.myAuctions = state.myAuctions or {}
    local view = addon.CreateAuctionsPane(area, {
        ui = ui,
        colors = C,
        ledger = env.ledger,
        state = state.myAuctions,
        refresh = env.refresh,
        book = function()
            local entry = model.book(env.scope())
            return entry.book, entry.totals
        end,
    })
    local page = { frame = view.pane, view = view, filters = state.myAuctions, table = view.grid }
    function page.Update(width, height)
        view.update(model.keysFor(env.scope().selected), width, height)
    end
    function page.Apply(options)
        view.Apply(options)
    end
    function page.ResetFilters()
        view.Reset()
    end
    return page
end
