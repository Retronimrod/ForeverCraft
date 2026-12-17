local _, addon = ...

-- Wealth page of the finance window (0.1.229): the former pages "Wealth" and "Total assets" in one. The statement is
-- the
-- assets.overview calculation line by line (cash, bags, bank, auctions, proceeds, mailbox, total), followed by the
-- composition as a stacked bar, the development, the comparison of the characters and the valuation of the items.

local K, model, ui = addon.fin, addon.financeModel, addon.ui
local L, C = K.L, K.c
local text = K.text

addon.financePages = addon.financePages or {}

local PARTS = { -- the parts of the stacked bar: id, text key, colour
    { "money", "assetsRow_money", ui.barColors.money },
    { "bags", "assetsRow_bags", ui.barColors.bags },
    { "bank", "assetsRow_bank", ui.barColors.bank },
    { "auctionNet", "assetsRow_auctionNet", { 0.25, 0.65, 0.72 } },
    { "post", "finPartProceeds", { 0.82, 0.46, 0.2 } },
}
local VIEWS = { "total", "money", "bags", "bank" }
local VIEW_COLORS =
    { total = ui.barColors.total, money = ui.barColors.money, bags = ui.barColors.bags, bank = ui.barColors.bank }

local function qualityName(quality)
    if quality < 0 then
        return text("finAllQualities")
    end
    return _G["ITEM_QUALITY" .. quality .. "_DESC"] or tostring(quality)
end
local function className(classID)
    local get = C_Item and C_Item.GetItemClassInfo or rawget(_G, "GetItemClassInfo")
    return get and classID and get(classID) or tostring(classID)
end

addon.financePages.wealth = function(area, env)
    local page = {}
    local host = K.scrollPage(area)
    local content = host.content
    page.frame = host.frame
    local state = env.state.pages
    state.wealth = state.wealth
        or {
            view = "total",
            text = "",
            where = "all",
            classID = nil,
            quality = -1,
            unpriced = false,
            sortKey = "total",
            desc = true,
            charSort = "total",
            charDesc = true,
        }
    local fs = state.wealth

    local sections = { K.section(content), K.section(content), K.section(content) }
    -- statement
    local statementHost = CreateFrame("Frame", nil, content)
    local statement = addon.CreateAssetsPane(statementHost, {
        ui = ui,
        colors = C,
        money = function(copper)
            return K.coins(copper)
        end,
        surface = K.surface,
        noTitle = true,
    })
    -- composition
    local distribution = K.panel(content)
    local bar = K.stackedBar(distribution)
    bar:SetPoint("TOPLEFT", distribution, "TOPLEFT", 12, -42)
    distribution.note = ui.text(distribution, "GameFontDisableSmall", "LEFT", C.muted)
    distribution.note:SetWordWrap(true)
    -- development
    local history = K.panel(content)
    local chart = K.lineChart(history)
    chart:SetPoint("TOPLEFT", history, "TOPLEFT", 6, -34)
    local viewMenu = K.dropdown(history, 150, function()
        local list = {}
        for _, value in ipairs(VIEWS) do
            list[#list + 1] = { value, text("financeView_" .. value) }
        end
        return list
    end, function(value)
        return fs.view == value
    end, function(value)
        fs.view = value
        env.refresh()
    end)
    viewMenu:SetPoint("TOPRIGHT", history, "TOPRIGHT", -8, -4)
    history.note = ui.text(history, "GameFontDisableSmall", "LEFT", C.muted)
    history.note:SetWordWrap(true)

    -- character comparison
    local charTable
    charTable = K.table(content, {
        rowHeight = L.row,
        sortKey = fs.charSort,
        descending = fs.charDesc,
        onSort = function(key, desc)
            fs.charSort, fs.charDesc = key, desc
            env.refresh()
        end,
        onSelect = function(row)
            if row.isTotal then
                return
            end
            env.state.selected = row.key
            env.refresh()
        end,
        tooltip = function(owner, row)
            local lines = {
                { text("assetsRow_money"), K.coins(row.money) },
                { text("assetsRow_bags"), K.coins(row.bags) },
                { text("assetsRow_bank"), K.coins(row.bank) },
                { text("assetsRow_auctionNet"), K.coins(row.auctions) },
                { text("finPartProceeds"), K.coins(row.post) },
                { text("financeColTotal"), K.coins(row.total) },
            }
            if not row.isTotal then
                lines[#lines + 1] = "|cff999999" .. text("finClickCharacter") .. "|r"
            end
            K.tooltip(owner, row.name, lines, "ANCHOR_RIGHT")
        end,
        columns = {
            {
                id = "name",
                title = text("financeColCharacter"),
                justify = "LEFT",
                min = 150,
                flex = 3,
                defaultDescending = false,
                text = function(r)
                    return r.name
                end,
                color = function(r)
                    if r.isTotal then
                        return C.gold
                    end
                    local c = r.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[r.class]
                    return c and { c.r, c.g, c.b } or C.text
                end,
            },
            {
                id = "level",
                title = text("finColLevel"),
                justify = "RIGHT",
                min = 48,
                priority = 5,
                text = function(r)
                    return r.level and tostring(r.level) or ""
                end,
            },
            {
                id = "money",
                title = text("finColCash"),
                justify = "RIGHT",
                min = 108,
                flex = 1,
                priority = 0,
                money = function(r)
                    return r.money
                end,
            },
            {
                id = "bags",
                title = text("finColInventory"),
                justify = "RIGHT",
                min = 108,
                flex = 1,
                priority = 3,
                money = function(r)
                    return r.bags
                end,
            },
            {
                id = "bank",
                title = text("finColBank"),
                justify = "RIGHT",
                min = 108,
                flex = 1,
                priority = 2,
                money = function(r)
                    return r.bank
                end,
            },
            {
                id = "auctions",
                title = text("finColAuctions"),
                justify = "RIGHT",
                min = 108,
                flex = 1,
                priority = 4,
                money = function(r)
                    return r.auctions
                end,
            },
            {
                id = "post",
                title = text("finColMail"),
                justify = "RIGHT",
                min = 108,
                flex = 1,
                priority = 6,
                money = function(r)
                    return r.post
                end,
            },
            {
                id = "total",
                title = text("financeColTotal"),
                justify = "RIGHT",
                min = 124,
                flex = 1,
                priority = 0,
                money = function(r)
                    return r.total
                end,
                color = function(r)
                    return r.isTotal and C.gold or C.white
                end,
            },
        },
    })
    -- valuation of the items
    local search = K.search(content, 180, function(value)
        fs.text = value:lower()
        env.refresh()
    end)
    local whereMenu = K.dropdown(content, 140, function()
        return { { "all", text("finWhere_all") }, { "bags", text("finWhere_bags") }, { "bank", text("finWhere_bank") } }
    end, function(value)
        return fs.where == value
    end, function(value)
        fs.where = value
        env.refresh()
    end)
    local categoryMenu = K.dropdown(content, 170, function()
        local list = { { 0, text("finAllCategories") } }
        local seen = {}
        for _, row in ipairs(model.itemRows(env.scope())) do
            if row.classID and not seen[row.classID] then
                seen[row.classID] = true
                list[#list + 1] = { row.classID, className(row.classID) }
            end
        end
        table.sort(list, function(a, b)
            return a[1] < b[1]
        end)
        return list
    end, function(value)
        return (fs.classID or 0) == value
    end, function(value)
        fs.classID = value ~= 0 and value or nil
        env.refresh()
    end)
    local qualityMenu = K.dropdown(content, 140, function()
        local list = {}
        for quality = -1, 5 do
            list[#list + 1] = { quality, qualityName(quality) }
        end
        return list
    end, function(value)
        return fs.quality == value
    end, function(value)
        fs.quality = value
        env.refresh()
    end)
    local unpricedButton = ui.button(content, { kind = "secondary" })
    unpricedButton:SetScript("OnClick", function()
        fs.unpriced = not fs.unpriced
        env.refresh()
    end)
    local resetButton = ui.button(content, { kind = "secondary" })
    local function resetFilters()
        fs.text, fs.where, fs.classID, fs.quality, fs.unpriced = "", "all", nil, -1, false
        search.SetValue("")
    end
    resetButton:SetScript("OnClick", function()
        resetFilters()
        env.refresh()
    end)
    page.ResetFilters = resetFilters
    local itemTable
    itemTable = K.table(content, {
        rowHeight = L.row,
        sortKey = fs.sortKey,
        descending = fs.desc,
        onSort = function(key, desc)
            fs.sortKey, fs.desc = key, desc
            env.refresh()
        end,
        tooltip = function(owner, row)
            if row.link then
                GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
                GameTooltip:SetHyperlink(row.link)
                GameTooltip:Show()
            end
        end,
        emptyIcon = "Interface\\Icons\\INV_Misc_Bag_08",
        columns = {
            {
                id = "name",
                title = text("finColItem"),
                justify = "LEFT",
                min = 190,
                flex = 3,
                icon = true,
                defaultDescending = false,
                text = function(r)
                    return (r.count > 1 and (r.count .. "x ") or "") .. (r.link or r.name)
                end,
            },
            {
                id = "character",
                title = text("financeColCharacter"),
                justify = "LEFT",
                min = 110,
                flex = 1,
                priority = 3,
                defaultDescending = false,
                text = function(r)
                    return model.characterName(r.key)
                end,
            },
            {
                id = "where",
                title = text("finColWhere"),
                justify = "LEFT",
                min = 70,
                priority = 4,
                defaultDescending = false,
                text = function(r)
                    return text("finWhere_" .. r.where)
                end,
            },
            {
                id = "count",
                title = text("finColCount"),
                justify = "RIGHT",
                min = 56,
                priority = 2,
                text = function(r)
                    return tostring(r.count)
                end,
            },
            {
                id = "unit",
                title = text("finColUnit"),
                justify = "RIGHT",
                min = 118,
                flex = 1,
                money = function(r)
                    return r.unit
                end,
                color = function(r)
                    return r.unit == nil and C.grey or C.white
                end,
            },
            {
                id = "total",
                title = text("financeColTotal"),
                justify = "RIGHT",
                min = 130,
                flex = 1,
                money = function(r)
                    return r.total
                end,
                color = function(r)
                    return r.total == nil and C.grey or C.white
                end,
            },
        },
    })
    itemTable.iconOf = function(row)
        return C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(row.id)
    end
    page.charTable, page.itemTable, page.statement, page.bar, page.chart = charTable, itemTable, statement, bar, chart
    page.filters = fs

    function page.Apply(options)
        if options.filter == "unpriced" or options.filter == "unvalued" then
            fs.unpriced = true
            fs.where = "all"
        elseif options.filter == "bags" or options.filter == "bank" then
            fs.where = options.filter
        end
        page.scrollToItems = options.filter ~= nil
    end

    local function sortedCharacters(rows)
        local list, sums = {}, { money = 0, bags = 0, bank = 0, auctions = 0, post = 0, total = 0 }
        local known = {}
        for _, row in ipairs(rows) do
            list[#list + 1] = row
            for field in pairs(sums) do
                if row[field] ~= nil then
                    sums[field] = sums[field] + row[field]
                    known[field] = true
                end
            end
        end
        local key = fs.charSort
        K.sort(list, function(r)
            if key == "name" then
                return r.name:lower()
            end
            return r[key]
        end, fs.charDesc)
        local total = { total = sums.total, name = text("financeColTotal"), isTotal = true }
        for field in pairs(sums) do
            if field ~= "total" then
                total[field] = known[field] and sums[field] or nil
            end
        end
        list[#list + 1] = total
        return list
    end

    function page.Update(width, height)
        local W = host.Layout(width, height)
        local scope = env.scope()
        local wealth = model.wealth(scope)
        local entry = model.book(scope)
        local book = entry.book
        local extra
        if book and book.active > 0 then
            extra = {
                deposit = {
                    value = book.depositKnown > 0 and book.deposit or nil,
                    known = book.depositKnown,
                    count = book.active,
                    at = book.meta and book.meta.at,
                },
            }
        end
        local y = 0
        y = y + sections[1].Place(0, y, W, text("finHeadingStatement"), text("finStatementNote")) + 8
        local wide = W >= 900
        local leftWidth = wide and math.floor(W * 0.58) or W
        local rightWidth = wide and (W - leftWidth - L.gap) or W
        statementHost:ClearAllPoints()
        statementHost:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        statementHost:SetSize(leftWidth, 10)
        local statementHeight = statement.update(wealth.keys, scope.method, leftWidth, extra)
        statementHost:SetHeight(statementHeight)

        -- composition
        local segments, hidden = {}, 0
        for _, part in ipairs(PARTS) do
            local value
            if part[1] == "post" then
                local a, b, c = wealth.byId.pending, wealth.byId.mailSold, wealth.byId.mailOther
                if (a and a.value) or (b and b.value) or (c and c.value) then
                    value = ((a and a.value) or 0) + ((b and b.value) or 0) + ((c and c.value) or 0)
                end
            else
                value = wealth.byId[part[1]] and wealth.byId[part[1]].value
            end
            if value == nil then
                hidden = hidden + 1
            elseif value > 0 then
                segments[#segments + 1] = { id = part[1], label = text(part[2]), value = value, color = part[3] }
            end
        end
        bar.Set(segments)
        local barHeight = bar.Layout(rightWidth - 24)
        local noteText = (#segments == 0) and text("finDistributionEmpty")
            or (hidden > 0 and text("finDistributionUnknown"):format(hidden))
            or ""
        distribution.note:ClearAllPoints()
        distribution.note:SetPoint("TOPLEFT", distribution, "TOPLEFT", 12, -(42 + barHeight + 6))
        distribution.note:SetWidth(rightWidth - 24)
        distribution.note:SetText(noteText)
        local noteHeight = noteText ~= "" and math.ceil(distribution.note:GetStringHeight() or 14) + 6 or 0
        local distributionHeight = 42 + barHeight + noteHeight + 12
        local rightTop = wide and y or (y + statementHeight + L.gap)
        distribution.Place(
            wide and leftWidth + L.gap or 0,
            rightTop,
            rightWidth,
            distributionHeight,
            text("finHeadingDistribution")
        )

        -- development: as tall as the statement beside it (within limits)
        local historyTop = rightTop + distributionHeight + L.gap
        local historyHeight = wide and math.max(230, math.min(430, y + statementHeight - historyTop)) or 250
        history.Place(
            wide and leftWidth + L.gap or 0,
            historyTop,
            rightWidth,
            historyHeight,
            text("financeHeadingHistory")
        )
        viewMenu.Sync()
        viewMenu:SetWidth(150)
        history.note:ClearAllPoints()
        history.note:SetPoint("BOTTOMLEFT", history, "BOTTOMLEFT", 12, 6)
        history.note:SetWidth(rightWidth - 24)
        history.note:SetText(text("finHistoryNote"))
        local noteRoom = math.ceil(history.note:GetStringHeight() or 14) + 10
        chart.Layout(rightWidth - 12, math.max(90, historyHeight - 34 - noteRoom))
        chart.Set(model.history(scope, fs.view), VIEW_COLORS[fs.view], { emptyMessage = text("financeEmptyHistory") })
        y = math.max(y + statementHeight, historyTop + historyHeight) + 18
        if not wide then
            y = historyTop + historyHeight + 18
        end

        -- characters
        local characters = model.characterRows(scope)
        local showCharacters = scope.selected == model.ALL and #characters >= 2
        if showCharacters then
            y = y + sections[2].Place(0, y, W, text("finHeadingCharacters"), text("finCharactersNote")) + 8
            local list = sortedCharacters(characters)
            local rows = math.min(#list, 11)
            local tableHeight = L.head + 1 + rows * L.row
            charTable.frame:ClearAllPoints()
            charTable.frame:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
            charTable.SetSort(fs.charSort, fs.charDesc)
            charTable.Layout(W, tableHeight)
            charTable.SetData(list)
            charTable.frame:Show()
            y = y + tableHeight + 18
        else
            sections[2]:Hide()
            charTable.frame:Hide()
        end

        -- items
        y = y + sections[3].Place(0, y, W, text("finHeadingItems"), text("finItemsNote")) + 8
        page.itemsTop = y
        local controlsList = { search, whereMenu, categoryMenu, qualityMenu, unpricedButton, resetButton }
        local widths = { 180, 140, 170, 140, 160, 120 }
        unpricedButton:SetText(text(fs.unpriced and "finUnpricedOn" or "finUnpricedOff"))
        unpricedButton:SetSelected(fs.unpriced)
        resetButton:SetText(text("finResetFilters"))
        whereMenu.Sync()
        categoryMenu.Sync()
        qualityMenu.Sync()
        local entries = {}
        for index, control in ipairs(controlsList) do
            entries[index] = { control, widths[index] }
        end
        local rowTop = K.flowControls(content, entries, 0, y, W) - L.control
        y = rowTop + L.control + 10
        local all = model.itemRows(scope)
        local rows = model.filterItems(all, {
            where = fs.where ~= "all" and fs.where or nil,
            quality = fs.quality,
            classID = fs.classID,
            unpriced = fs.unpriced,
            text = fs.text,
        })
        local key = fs.sortKey
        K.sort(rows, function(r)
            if key == "name" then
                return r.name:lower()
            end
            if key == "character" then
                return model.characterName(r.key):lower()
            end
            if key == "where" then
                return r.where
            end
            return r[key]
        end, fs.desc)
        local visible = math.max(6, math.min(12, #rows))
        local tableHeight = L.head + 1 + visible * L.row
        itemTable.frame:ClearAllPoints()
        itemTable.frame:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        itemTable.SetSort(fs.sortKey, fs.desc)
        itemTable.Layout(W, tableHeight)
        itemTable.SetData(rows)
        local unpricedCount = 0
        for _, row in ipairs(all) do
            if row.unit == nil then
                unpricedCount = unpricedCount + 1
            end
        end
        if #all == 0 then
            itemTable.empty.Set({ title = text("finNoItemsTitle"), message = text("finNoItemsHint") })
        elseif #rows == 0 then
            itemTable.empty.Set({
                title = text("finNoMatchTitle"),
                message = text("finNoMatchHint"),
                button = {
                    text("finResetFilters"),
                    function()
                        resetFilters()
                        env.refresh()
                    end,
                },
            })
        else
            itemTable.empty.Set(nil)
        end
        itemTable.frame:Show()
        y = y + tableHeight + 8
        page.itemSummary = { total = #all, shown = #rows, unpriced = unpricedCount }
        host.SetUsed(y + 8)
        if page.scrollToItems then
            page.scrollToItems = false
            host.frame:SetVerticalScroll(math.max(0, page.itemsTop - 40))
        end
    end
    return page
end
