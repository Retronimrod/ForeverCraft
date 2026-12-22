local _, addon = ...

-- "My auctions" (0.1.226, rebuilt in 0.1.229), a page of the finance window. Layout only: every figure comes from
-- addon.assets.book() (AuctionBook.lua), the same data as the wealth statement. Nothing is bought, sold or cancelled
-- here, and opening the page never searches the auction house.
--
-- The page is fixed: compact key figures (can be folded away), one filter row and the list, which takes the rest of
-- the page; only the list rows scroll. The list is a virtual table (only the rows that fit exist as frames); the times
-- left run on the shared module timer (assets.onTick) and only repaint the visible rows while the page is shown. The
-- details of one auction open in their own window (FinanceAuctionDetail.lua).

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
local RESULTS = { "all", "profit", "loss" }
local STATUS = { "all", "active", "sold" }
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
local SOLD_TINT = { 0.2, 0.75, 0.25, 0.09 }
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t "
local KPI_HEIGHT, ICON = 44, 22
local MIN_ROWS = 5 -- fewer visible rows than this and the figures give way

local function sold(row)
    return row.state == "sold" or row.state == "soldUnconfirmed"
end

-- the item link without its square brackets; colour and tooltip stay
local function itemLabel(itemID)
    local get = C_Item and C_Item.GetItemInfo
    if get and itemID then
        local name, link = get(itemID)
        if link then
            return (link:gsub("|h%[(.-)%]|h", "|h%1|h"))
        end
        if name then
            return name
        end
    end
    return assets.itemName(itemID) or (itemID and ("item:" .. itemID) or "?")
end

local function rowKey(row)
    return tostring(row.char) .. ":" .. tostring(row.uid or row.id)
end

-- The time of one row and its colour. Active: how long it still runs (over 6 h green, over 1 h yellow, over 15 min
-- orange, up to 15 min red). Sold: how long until the payout, only from an exact time of the client; never a guess.
-- `elapsed` is the time since the list was read (the shared timer only repaints).
local function timeOf(row, elapsed)
    if row.state == "expired" then
        return text("abt_expired"), TIME_COLORS.grey
    end
    if sold(row) then
        if row.left == nil or row.accuracy ~= "exact" then
            return text("abt_unknown"), TIME_COLORS.grey
        end
        local left = row.left - (elapsed or 0)
        if left <= 0 then
            return text("abt_payoutDue"), C.green
        end
        return text("abt_payout"):format(assets.formatLeft(left, true)), C.green
    end
    if row.left == nil or row.state ~= "active" then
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

local function statusOf(row)
    if row.state == "sold" then
        return CHECK .. text("asv_sold"), C.green
    end
    local color = row.state == "active" and C.text
        or row.state == "soldUnconfirmed" and C.orange
        or row.state == "unconfirmed" and C.orange
        or C.grey
    return text("asv_" .. row.state), color
end

local function preference(key)
    return addon.profile and addon.profile.section and addon.profile.section("finance") or key
end

function addon.CreateAuctionsPane(parent, env)
    local state = env.state
    state.filter, state.sort, state.descending = state.filter or "all", state.sort or "left", state.descending or false
    state.text = state.text or ""
    state.position, state.result = state.position or "all", state.result or "all"
    D = D or addon.auctionDetail
    local own = {}

    local view = { rows = {}, list = {} }
    local content = CreateFrame("Frame", nil, parent)
    content:SetAllPoints(parent)
    view.pane = content
    local cards = {}
    for index = 1, 6 do
        cards[index] = K.card(content, { compact = true })
    end
    view.cards = cards

    -- filters
    local function refresh()
        if env.refresh then
            env.refresh()
        end
    end
    local function change(key, value)
        state[key] = value
        if view.grid then
            view.grid.ScrollTop()
        end
        refresh()
    end
    local search = K.search(content, 170, function(value)
        change("text", value:lower())
    end)
    local function categoryName(category)
        local get = C_Item and C_Item.GetItemClassInfo or rawget(_G, "GetItemClassInfo")
        return get and get(category) or tostring(category)
    end
    local statusMenu = K.dropdown(content, 130, function()
        local list = {}
        for _, value in ipairs(STATUS) do
            list[#list + 1] = { value, text("asf_" .. value) }
        end
        return list
    end, function(value)
        return state.filter == value
    end, function(value)
        change("filter", value)
    end, function()
        return state.filter == "all" and text("aff_status") or text("asf_" .. state.filter)
    end)
    local categoryMenu = K.dropdown(content, 140, function()
        local list = { { 0, text("asf_all") } }
        for _, category in ipairs(view.categories or {}) do
            list[#list + 1] = { category, categoryName(category) }
        end
        return list
    end, function(value)
        return (state.category or 0) == value
    end, function(value)
        change("category", value ~= 0 and value or nil)
    end, function()
        return state.category and categoryName(state.category) or text("aff_category")
    end)

    -- everything else sits in one menu; its button says how many of its filters are on
    local function menuFilters()
        local active = {}
        if state.soon then
            active[#active + 1] = text("abf_soon")
        end
        if state.noCost then
            active[#active + 1] = text("abf_noCost")
        end
        if state.position ~= "all" then
            active[#active + 1] = text("abp_" .. state.position)
        end
        if state.result ~= "all" then
            active[#active + 1] = text("abf_" .. state.result)
        end
        return active
    end
    local filterMenu = CreateFrame("DropdownButton", nil, content, "WowStyle1DropdownTemplate")
    filterMenu:SetWidth(120)
    filterMenu:SetupMenu(function(_, root)
        if not root.CreateCheckbox then
            return
        end
        root:CreateCheckbox(text("abf_soon"), function()
            return state.soon == true
        end, function()
            change("soon", not state.soon)
        end)
        root:CreateCheckbox(text("abf_noCost"), function()
            return state.noCost == true
        end, function()
            change("noCost", not state.noCost)
        end)
        root:CreateCheckbox(text("abf_undercut"), function()
            return state.position == "undercut"
        end, function()
            change("position", state.position == "undercut" and "all" or "undercut")
        end)
        if root.CreateDivider then
            root:CreateDivider()
        end
        if root.CreateTitle then
            root:CreateTitle(text("aff_result"))
        end
        for _, value in ipairs(RESULTS) do
            root:CreateRadio(value == "all" and text("asf_all") or text("abf_" .. value), function()
                return state.result == value
            end, function()
                change("result", value)
            end, value)
        end
        if root.CreateDivider then
            root:CreateDivider()
        end
        if root.CreateTitle then
            root:CreateTitle(text("aff_position"))
        end
        for _, value in ipairs(POSITIONS) do
            root:CreateRadio(value == "all" and text("asf_all") or text("abp_" .. value), function()
                return state.position == value
            end, function()
                change("position", value)
            end, value)
        end
    end)
    function filterMenu.Sync()
        filterMenu:GenerateMenu()
        local count = #menuFilters()
        if filterMenu.OverrideText then
            filterMenu:OverrideText(count > 0 and text("aff_count"):format(count) or text("aff_button"))
        end
    end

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
    local figuresButton = ui.button(content, { kind = "secondary" })
    figuresButton:SetScript("OnClick", function()
        local profile = preference(own)
        profile.auctionFiguresHidden = not profile.auctionFiguresHidden
        refresh()
    end)
    view.controls = { search = search, status = statusMenu, category = categoryMenu, filter = filterMenu,
        reset = resetButton, figures = figuresButton }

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
    local function elapsed()
        return time() - (view.readAt or time())
    end
    local grid
    grid = K.table(content, {
        rowHeight = L.row,
        iconSize = ICON,
        sortKey = state.sort,
        descending = state.descending,
        isSelected = function(row)
            return state.selected == rowKey(row)
        end,
        tint = function(row)
            return sold(row) and SOLD_TINT or nil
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
            if row.expiresAt and (row.state == "active" or sold(row)) then
                local when = timeOf(row, elapsed())
                GameTooltip:AddLine(text(sold(row) and "abc_payout" or "abc_left") .. ": " .. when, 1, 1, 1)
                if row.accuracy == "band" then
                    GameTooltip:AddLine(text("abt_approx"), 0.7, 0.7, 0.7, true)
                end
            end
            if row.semantics == "unknown" and row.rawPrice then
                GameTooltip:AddLine(text("abd_rawNote"):format(K.coins(row.rawPrice)), 1, 0.6, 0.2, true)
            end
            if row.position then
                GameTooltip:AddLine(text("abc_position") .. ": " .. text("abp_" .. row.position), 1, 1, 1)
            end
            GameTooltip:AddLine(text("finOpenDetails"), 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end,
        emptyIcon = ui.ICONS and ui.ICONS.auctionHouse or nil,
        -- item, quantity, net and time never give way; the others go by their priority number (highest first)
        columns = {
            {
                id = "name",
                title = text("abc_name"),
                justify = "LEFT",
                min = 170,
                flex = 4,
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
                min = 46,
                text = function(r)
                    return r.quantity and tostring(r.quantity) or "?"
                end,
            },
            {
                id = "unit",
                title = text("abc_unit"),
                justify = "RIGHT",
                min = 80,
                flex = 1,
                priority = 3,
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
                min = 86,
                flex = 1,
                priority = 7,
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
                min = 96,
                flex = 1,
                priority = 8,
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
                min = 94,
                flex = 1,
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
                min = 86,
                flex = 1,
                priority = 2,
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
                min = 84,
                flex = 0.6,
                priority = 9,
                defaultDescending = false,
                text = function(r)
                    return r.position and text("abp_" .. r.position) or "–"
                end,
                color = function(r)
                    return POSITION_COLORS[r.position or "unknown"] or C.grey
                end,
            },
            {
                id = "status",
                title = text("abc_status"),
                justify = "LEFT",
                min = 76,
                priority = 1,
                defaultDescending = false,
                text = function(r)
                    return (statusOf(r))
                end,
                color = function(r)
                    return select(2, statusOf(r))
                end,
            },
            {
                id = "left",
                title = text("abc_time"),
                fullTitle = text("abc_timeFull"),
                justify = "RIGHT",
                min = 112,
                defaultDescending = false,
                text = function(r)
                    return (timeOf(r, elapsed()))
                end,
                color = function(r)
                    return select(2, timeOf(r, elapsed()))
                end,
            },
        },
    })
    grid.iconOf = function(row)
        return row.itemID and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(row.itemID)
    end
    view.grid = grid
    local footnote = ui.text(content, "GameFontDisableSmall", "LEFT", C.muted)
    footnote:SetWordWrap(false)
    footnote.truncates = true
    view.footnote = footnote

    -- the figures -------------------------------------------------------------------------------------------------
    local function coins(value)
        return value and K.coins(value) or text("abd_unknown")
    end
    local function specs(book, totals)
        local b = book or totals
        local known = book ~= nil
        local estimatedCut = known and book.meta and book.meta.cut == "estimated"
        local valued = known and (b.capitalKnown + b.capitalEstimated) or 0
        local coverage = known and b.active > 0 and text("akh_valued"):format(valued, b.active) or ""
        local basis = known and text("abs_cost"):format(b.capitalKnown, b.capitalEstimated, b.costUnknown) or nil
        local quality = known
                and text("akt_quality"):format(text(
                    "assetsQuality_"
                        .. ((b.unconfirmed + b.costUnknown + b.noBuyout + b.failed + b.unread > 0) and "partial" or "ok")
                ))
            or nil
        local list = {}
        local activeHint, activeNote = "", nil
        if known then
            activeHint = text("akh_items"):format(b.quantity)
            activeNote = b.expired > 0 and text("abs_expired"):format(b.expired)
                or b.unconfirmed > 0 and text("abs_unconfirmed"):format(b.unconfirmed)
                or b.noBuyout > 0 and text("abs_noBuyout"):format(b.noBuyout)
                or nil
        end
        list[1] = {
            label = text("akp_active"),
            text = known and tostring(b.active) or nil,
            unknown = not known,
            sub = activeHint,
            subColor = activeNote and C.orange or C.muted,
            onClick = function()
                change("filter", "active")
            end,
            tip = { text("assetsTip_auctionCount"), activeNote },
        }
        list[2] = {
            label = text("akp_capital"),
            copper = valued > 0 and b.capital or nil,
            unknown = valued == 0,
            estimated = known and b.capitalEstimated > 0,
            color = C.gold,
            sub = coverage,
            tip = { text("finCapitalExplain"), basis, text("akt_basis"), quality },
        }
        list[3] = {
            label = text("akp_net"),
            copper = known and b.net or nil,
            unknown = not known,
            color = C.gold,
            estimated = estimatedCut,
            sub = "",
            tip = known and {
                text("assetsTip_auctionNet"),
                { text("abm_gross"), coins(b.gross) },
                { text("abm_fee"), coins(b.fee) },
                { text("abm_deposit"), b.depositKnown > 0 and coins(b.deposit) or text("abd_unknown") },
                text("abs_depositCover"):format(b.depositKnown, b.active),
                estimatedCut and text("abx_cutEstimated") or text("finNetNotTotalTwice"),
            } or { text("finNotRead") },
        }
        local pending = known and b.pending or nil
        local unclear = pending and pending.notAdded or 0
        local reliable = pending ~= nil and (pending.count > 0 or unclear == 0)
        local hint = ""
        if pending then
            if unclear > 0 then
                hint = text("akh_unconfirmed"):format(unclear)
            elseif pending.count > 0 then
                hint = text("akh_sales"):format(pending.count)
            end
        end
        list[4] = {
            label = text("akp_pending"),
            copper = reliable and pending.value or nil,
            unknown = not reliable,
            color = reliable and pending.value > 0 and C.green or nil,
            sub = hint,
            subColor = unclear > 0 and C.orange or C.muted,
            onClick = function()
                change("filter", "sold")
            end,
            tip = { text("akt_pending"), pending and pending.ambiguous and text("abx_pendingNote") or nil,
                unclear > 0 and text("akt_unclear"):format(unclear) or nil },
        }
        local hasProfit = known and b.profitRows > 0
        list[5] = {
            label = text("akp_profit"),
            copper = hasProfit and b.profit or nil,
            unknown = not hasProfit,
            signed = true,
            estimated = hasProfit and b.profitEstimated,
            color = hasProfit and K.signColor(b.profit) or nil,
            sub = known and b.active > 0 and text("akh_valued"):format(b.profitRows, b.active) or "",
            tip = { text("finProfitExplain"), basis,
                hasProfit and b.roi and { text("abm_roi"), ("%.1f %%"):format(b.roi) } or nil,
                text("akt_basis"), quality },
        }
        list[6] = {
            label = text("akp_soon"),
            text = known and tostring(b.soon) or nil,
            unknown = not known,
            color = known and b.soon > 0 and C.gold or nil,
            sub = text("akh_soon"),
            onClick = function()
                change("soon", true)
            end,
            tip = { text("abs_soon") },
        }
        -- a tooltip line that does not apply is left out, not left as a gap
        for _, spec in ipairs(list) do
            if spec.tip then
                local lines = {}
                for i = 1, 8 do
                    if spec.tip[i] ~= nil then
                        lines[#lines + 1] = spec.tip[i]
                    end
                end
                spec.tip = lines
            end
        end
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

    local function filtersActive()
        return state.filter ~= "all" or state.category ~= nil or (state.text or "") ~= "" or #menuFilters() > 0
    end

    -- width/height: the size of the page area
    function view.update(keys, width, height)
        local book, totals
        if env.book then
            book, totals = env.book(keys)
        else
            book, totals = assets.book(keys, nil, time())
        end
        if book ~= view.book then
            view.readAt = time()
        end
        view.book = book
        local W = width
        local rows = book and book.rows or {}
        view.categories = {}
        local seen = {}
        for _, row in ipairs(rows) do
            if row.category and not seen[row.category] then
                seen[row.category] = true
                view.categories[#view.categories + 1] = row.category
            end
        end
        table.sort(view.categories)

        -- figures: six in one row when there is room, else three by two; folded away by choice or when the list would
        -- not show enough rows
        local hidden = preference(own).auctionFiguresHidden == true
        local per = W >= 1150 and 6 or W >= 480 and 3 or 2
        local lines = math.ceil(#cards / per)
        local figuresHeight = lines * KPI_HEIGHT + (lines - 1) * L.gapSmall
        local needed = figuresHeight + 6 + L.control + 6 + L.head + 1 + MIN_ROWS * L.row + 20
        local showFigures = not hidden and height >= needed
        local y = 0
        local specList = specs(book, totals)
        local cardWidth = math.floor((W - (per - 1) * L.gap) / per)
        for index, card in ipairs(cards) do
            if showFigures then
                local column, line = (index - 1) % per, math.floor((index - 1) / per)
                card:ClearAllPoints()
                card:SetPoint("TOPLEFT", content, "TOPLEFT", column * (cardWidth + L.gap),
                    -line * (KPI_HEIGHT + L.gapSmall))
                card.width = cardWidth
                card:SetSize(cardWidth, KPI_HEIGHT)
                card:Show()
                card.Set(specList[index])
            else
                card.spec = specList[index]
                card:Hide()
            end
        end
        view.figures = showFigures and figuresHeight or 0
        if showFigures then
            y = figuresHeight + 6
        end

        statusMenu.Sync()
        categoryMenu.Sync()
        filterMenu.Sync()
        resetButton:SetText(text("aff_reset"))
        figuresButton:SetText(text(showFigures and "aff_kpiHide" or "aff_kpiShow"))
        figuresButton:SetEnabled(hidden or showFigures) -- too low for both: the list wins, there is nothing to choose
        local controls = {
            { search, 170 },
            { statusMenu, 130 },
            { categoryMenu, 140 },
            { filterMenu, 120 },
        }
        local active = filtersActive()
        if active then
            controls[#controls + 1] = { resetButton, 100 }
        end
        resetButton:SetShown(active)
        controls[#controls + 1] = { figuresButton, 110 }
        y = K.flowControls(content, controls, 0, y, W) + 6

        view.list = filtered(rows)
        local footer = 18
        local tableHeight = math.max(L.head + 1 + 2 * L.row, height - y - footer)
        grid.frame:ClearAllPoints()
        grid.frame:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        grid.SetSort(state.sort, state.descending)
        grid.Layout(W, tableHeight)
        grid.SetData(view.list)
        view.tableTop, view.tableHeight = y, tableHeight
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
        y = y + tableHeight + 3

        -- one line under the list: what is shown, which filters are on, what is wrong
        local parts = {}
        if book then
            parts[#parts + 1] = text("aff_shown"):format(#view.list, #rows)
            local on = menuFilters()
            if state.filter ~= "all" then
                table.insert(on, 1, text("asf_" .. state.filter))
            end
            if state.category then
                on[#on + 1] = categoryName(state.category)
            end
            if (state.text or "") ~= "" then
                on[#on + 1] = "\"" .. state.text .. "\""
            end
            if #on > 0 then
                parts[#parts + 1] = "|cffffd100" .. text("aff_active"):format(table.concat(on, ", ")) .. "|r"
            end
            if book.failed > 0 then
                parts[#parts + 1] = text("abe_failed")
            end
        end
        parts[#parts + 1] = text("abx_hint")
        footnote:ClearAllPoints()
        footnote:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -y)
        footnote:SetWidth(W - 4)
        footnote:SetHeight(14)
        footnote:SetText(table.concat(parts, "  ·  "))
        if D == nil then
            D = addon.auctionDetail
        end
        if D then
            D.Refresh()
        end
        view.height = y + 14
        return view.height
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
