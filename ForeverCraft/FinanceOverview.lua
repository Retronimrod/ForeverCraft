local _, addon = ...

-- Overview page of the finance window (0.1.229). Wealth, auction house and money flow at a glance, then the wealth
-- development and the key figures, then short lists. All figures come from FinanceModel.lua: the total is the one
-- assets.overview calculation, the same the wealth page and the own auctions use.

local K, model, ui = addon.fin, addon.financeModel, addon.ui
local L, C = K.L, K.c
local text = K.text
local assets = addon.assets
model.categoryLabel = K.categoryLabel

addon.financePages = addon.financePages or {}

local function ageOf(at)
    if not at then
        return nil
    end
    return text("assetsUpdated"):format(date("%d.%m. %H:%M", at))
end

-- the cards of the overview and what each one shows --------------------------------------------------------------
local function wealthSpecs(wealth, env)
    local byId = wealth.byId
    local function known(id)
        return byId[id] and byId[id].value
    end
    local partial = wealth.partial
    local hero = {
        label = text("finTotalAssets"),
        copper = wealth.total,
        prefix = partial and text("finAtLeast") or nil,
        color = K.c.gold,
        sub = partial and text("finTotalPartial"):format(wealth.unknownParts) or text("finTotalBasis"),
        subColor = partial and C.orange or C.muted,
        tip = { text("finTotalExplain"), partial and text("assetsTipTotalUnknown"):format(wealth.unknownParts) or nil },
        onClick = function()
            env.open("wealth")
        end,
    }
    local money = {
        label = text("finCash"),
        copper = known("money"),
        sub = ageOf(byId.money and byId.money.at) or "",
        tip = { text("assetsTip_money") },
        onClick = function()
            env.open("wealth")
        end,
    }
    local bags = {
        label = text("finInventoryValue"),
        copper = known("bags"),
        unknown = known("bags") == nil,
        sub = known("bags") == nil and text("finNoData")
            or (wealth.unvalued > 0 and text("financeStatusUnvalued"):format(wealth.unvalued))
            or ageOf(byId.bags.at),
        subColor = wealth.unvalued > 0 and C.orange or C.muted,
        tip = { text("assetsTip_bags") },
        onClick = function()
            env.open("wealth", { filter = "bags" })
        end,
    }
    local bank = {
        label = text("finBankValue"),
        copper = known("bank"),
        unknown = known("bank") == nil,
        sub = known("bank") == nil and text("finNoBank") or ageOf(byId.bank.at),
        tip = { text("assetsTip_bank") },
        onClick = function()
            env.open("wealth", { filter = "bank" })
        end,
    }
    return { hero, money, bags, bank }
end

local function auctionSpecs(wealth, bookEntry, env)
    local byId, book = wealth.byId, bookEntry.book
    local function known(id)
        return byId[id] and byId[id].value
    end
    local active = byId.auctionCount
    local count = book and book.active or (active and active.value)
    local activeSpec = {
        label = text("finActiveAuctions"),
        text = count ~= nil and tostring(count) or nil,
        unknown = count == nil,
        sub = count == nil and text("finNotRead") or (book and text("finItemsListed"):format(book.quantity) or ""),
        tip = { text("assetsTip_auctionCount") },
        onClick = function()
            env.open("myAuctions", { filter = "active" })
        end,
    }
    local capital = book and (book.capitalKnown + book.capitalEstimated) > 0 and book.capital or nil
    local capitalSpec = {
        label = text("finCapitalTied"),
        copper = capital,
        unknown = capital == nil,
        estimated = book and book.capitalEstimated > 0 or false,
        sub = book and text("abs_cost"):format(book.capitalKnown, book.capitalEstimated, book.costUnknown)
            or text("finNotRead"),
        tip = { text("finCapitalExplain") },
        onClick = function()
            env.open("myAuctions", { filter = "all" })
        end,
    }
    local net = known("auctionNet")
    local netSpec = {
        label = text("finExpectedNet"),
        copper = net,
        unknown = net == nil,
        estimated = book and book.meta and book.meta.cut == "estimated",
        sub = net ~= nil and text("abs_net") or text("finNotRead"),
        tip = { text("assetsTip_auctionNet") },
        onClick = function()
            env.open("myAuctions", { filter = "active" })
        end,
    }
    local pending, mailSold = known("pending"), known("mailSold")
    local proceeds = (pending ~= nil or mailSold ~= nil) and ((pending or 0) + (mailSold or 0)) or nil
    local proceedsSpec = {
        label = text("finProceeds"),
        copper = proceeds,
        unknown = proceeds == nil,
        sub = proceeds ~= nil and text("finProceedsSplit"):format(
            K.coins(pending or 0, { mode = "compact" }),
            K.coins(mailSold or 0, { mode = "compact" })
        ) or text("finNotRead"),
        tip = {
            { text("assetsRow_pending"), K.coins(pending) },
            { text("assetsRow_mailSold"), K.coins(mailSold) },
            text("assetsTipPendingUnconfirmed"),
        },
        onClick = function()
            env.open("wealth")
        end,
    }
    return { activeSpec, capitalSpec, netSpec, proceedsSpec }
end

local function flowSpecs(flow)
    local income, expense, net = flow.income, flow.expense, flow.net
    return {
        {
            label = text("financeTile_income"),
            copper = income,
            color = income > 0 and C.green or C.white,
            tip = { text("finFlowNote") },
        },
        {
            label = text("financeTile_expense"),
            copper = -expense,
            signed = true,
            color = expense > 0 and C.red or C.white,
            tip = { text("finFlowNote") },
        },
        {
            label = text(net >= 0 and "finSurplus" or "finDeficit"),
            copper = net,
            signed = true,
            color = K.signColor(net),
            tip = { text("finFlowNote") },
        },
        {
            label = text("finPerDay"),
            copper = flow.perDayNet,
            signed = true,
            color = K.signColor(flow.perDayNet),
            sub = text("finPerDayDays"):format(math.floor(flow.days + 0.5)),
            tip = { text("finFlowNote") },
        },
    }
end

local function figureRows(flow, wealth, characters, env)
    local rows = {}
    local function describe(entry)
        if not entry then
            return nil
        end
        return {
            { text("financeColDate"), date("%d.%m.%Y %H:%M", entry.tx.t) },
            { text("financeColCategory"), K.categoryLabel(addon.finance.category(entry.tx)) },
            { text("financeColCharacter"), model.characterName(entry.key) },
            entry.tx.d,
        }
    end
    rows[#rows + 1] = {
        label = text("finAvgIncome"),
        copper = flow.perDayIncome,
        color = flow.perDayIncome > 0 and C.green or C.white,
    }
    rows[#rows + 1] = {
        label = text("finAvgExpense"),
        copper = -flow.perDayExpense,
        signed = true,
        color = flow.perDayExpense > 0 and C.red or C.white,
    }
    rows[#rows + 1] =
        { label = text("finAvgNet"), copper = flow.perDayNet, signed = true, color = K.signColor(flow.perDayNet) }
    local function single(label, entry, sign)
        if not entry then
            return { label = label, unknown = true }
        end
        return {
            label = label,
            copper = sign * entry.tx.a,
            signed = true,
            color = sign > 0 and C.green or C.red,
            tip = describe(entry),
        }
    end
    rows[#rows + 1] = single(text("finLargestIn"), flow.largestIn, 1)
    rows[#rows + 1] = single(text("finLargestOut"), flow.largestOut, -1)
    local function top(label, category, value)
        if not category then
            return { label = label, unknown = true }
        end
        return { label = label, text = K.categoryLabel(category), tip = { { text("financeAmount"), K.coins(value) } } }
    end
    rows[#rows + 1] = top(text("finTopIncome"), flow.topIncome, flow.topIncomeValue)
    rows[#rows + 1] = top(text("finTopExpense"), flow.topExpense, flow.topExpenseValue)
    if #wealth.keys > 1 then
        local best
        for _, row in ipairs(characters) do
            if not best or row.total > best.total then
                best = row
            end
        end
        rows[#rows + 1] = best
                and {
                    label = text("finRichest"),
                    text = best.name,
                    tip = { { text("finTotalAssets"), K.coins(best.total) } },
                    onClick = function()
                        env.open("wealth")
                    end,
                }
            or { label = text("finRichest"), unknown = true }
    end
    if flow.summary.transfers ~= 0 then
        rows[#rows + 1] = {
            label = text("finTransfersFig"),
            copper = flow.summary.transfers,
            signed = true,
            tip = { text("finTransferNote") },
        }
    end
    return rows
end

-- the overview page ----------------------------------------------------------------------------------------------
addon.financePages.overview = function(area, env)
    local page = {}
    local host = K.scrollPage(area)
    local content = host.content
    page.frame = host.frame
    local sections =
        { K.section(content), K.section(content), K.section(content), K.section(content), K.section(content) }
    local function cards(list)
        local result = {}
        for index, hero in ipairs(list) do
            result[index] = K.card(content, { hero = hero })
        end
        return result
    end
    local wealthCards = cards({ true, false, false, false })
    local auctionCards = cards({ false, false, false, false })
    local flowCards = cards({ false, false, false, false })
    local chartPanel = K.panel(content)
    local chart = K.lineChart(chartPanel)
    chart:SetPoint("TOPLEFT", chartPanel, "TOPLEFT", 6, -34)
    chartPanel.note = ui.text(chartPanel, "GameFontDisableSmall", "LEFT", C.muted)
    chartPanel.note:SetWordWrap(true)
    local figures = K.figureList(content)
    local lists = { K.miniList(content), K.miniList(content), K.miniList(content), K.miniList(content) }
    page.cards = { wealth = wealthCards, auctions = auctionCards, flow = flowCards }
    page.chart, page.figures, page.lists = chart, figures, lists

    function page.Update(width, height)
        local W = host.Layout(width, height)
        local scope = env.scope()
        local wealth, flow, bookEntry = model.wealth(scope), model.flow(scope), model.book(scope)
        local characters = model.characterRows(scope)
        local y = 0
        y = y + sections[1].Place(0, y, W, text("finHeadingWealth")) + 8
        local h = K.layoutCards(wealthCards, content, 0, y, W)
        for index, spec in ipairs(wealthSpecs(wealth, env)) do
            wealthCards[index].Set(spec)
        end
        y = y + h + 14
        y = y + sections[2].Place(0, y, W, text("finHeadingAuctions")) + 8
        h = K.layoutCards(auctionCards, content, 0, y, W)
        for index, spec in ipairs(auctionSpecs(wealth, bookEntry, env)) do
            auctionCards[index].Set(spec)
        end
        y = y + h + 14
        y = y + sections[3].Place(0, y, W, text("financeHeadingFlow"), text("financePeriod_" .. scope.period)) + 8
        h = K.layoutCards(flowCards, content, 0, y, W)
        for index, spec in ipairs(flowSpecs(flow)) do
            flowCards[index].Set(spec)
        end
        y = y + h + 14

        -- history chart and key figures side by side (stacked when narrow)
        y = y + sections[4].Place(0, y, W, text("finHeadingDevelopment")) + 8
        local stacked = W < 760
        local chartWidth = stacked and W or math.floor(W * 0.64)
        local figuresWidth = stacked and W or W - chartWidth - L.gap
        figures.Set(text("financeHeadingFigures"), figureRows(flow, wealth, characters, env))
        local figuresHeight =
            figures.Layout(stacked and 0 or chartWidth + L.gap, y + (stacked and 0 or 0), figuresWidth)
        local chartHeight = stacked and math.max(L.chart, 190) or math.max(L.chart, figuresHeight)
        if stacked then
            chartPanel.Place(0, y, chartWidth, chartHeight, text("financeHeadingHistory"))
            figures.frame:ClearAllPoints()
            figures.frame:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(y + chartHeight + L.gap))
        else
            chartPanel.Place(0, y, chartWidth, chartHeight, text("financeHeadingHistory"))
        end
        local points = model.history(scope, "total")
        chartPanel.note:ClearAllPoints()
        chartPanel.note:SetPoint("BOTTOMLEFT", chartPanel, "BOTTOMLEFT", 12, 6)
        chartPanel.note:SetWidth(chartWidth - 24)
        chartPanel.note:SetText(text("finHistoryNote"))
        local noteHeight = math.ceil(chartPanel.note:GetStringHeight() or 14) + 10
        chart.Layout(chartWidth - 12, math.max(90, chartHeight - 34 - noteHeight))
        chart.Set(points, ui.barColors.total, { emptyMessage = text("financeEmptyHistory") })
        y = y + (stacked and (chartHeight + L.gap + figuresHeight) or chartHeight) + 14

        -- further information
        y = y + sections[5].Place(0, y, W, text("finHeadingMore")) + 8
        local recent, items, soon = model.recent(scope, 5), model.topItems(scope, 4), model.expiring(scope, 4)
        local recentRows, itemRows, soonRows, hintRows = {}, {}, {}, {}
        for _, row in ipairs(recent) do
            recentRows[#recentRows + 1] = {
                icon = K.categoryIcon(row.category),
                text = date("%d.%m. ", row.t) .. K.categoryLabel(row.category),
                copper = row.a,
                signed = true,
                color = K.signColor(row.a),
                onClick = function()
                    env.open("transactions")
                end,
            }
        end
        for _, row in ipairs(items) do
            local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(row.id)
            itemRows[#itemRows + 1] = {
                icon = icon,
                text = (row.count > 1 and (row.count .. "x ") or "") .. row.name,
                copper = row.total,
                link = row.link,
                onClick = function()
                    env.open("wealth")
                end,
            }
        end
        for _, row in ipairs(soon) do
            local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(row.itemID)
            soonRows[#soonRows + 1] = {
                icon = icon,
                text = (assets.itemName(row.itemID) or "?"),
                value = assets.formatLeft(row.left, row.accuracy == "band") or "?",
                color = row.timeClass == "red" and C.red or row.timeClass == "orange" and C.orange or C.yellow,
                onClick = function()
                    env.open("myAuctions", { filter = "soon" })
                end,
            }
        end
        if wealth.unvalued > 0 then
            hintRows[#hintRows + 1] = {
                icon = "Interface\\DialogFrame\\DialogAlertIcon",
                text = text("financeStatusUnvalued"):format(wealth.unvalued),
                value = "",
                onClick = function()
                    env.open("wealth", { filter = "unpriced" })
                end,
            }
        end
        if wealth.flags.noBankData > 0 then
            hintRows[#hintRows + 1] = {
                icon = "Interface\\DialogFrame\\DialogAlertIcon",
                text = text("finStatusBank"):format(wealth.flags.noBankData),
                value = "",
            }
        end
        if wealth.flags.noAuctionData > 0 then
            hintRows[#hintRows + 1] = {
                icon = "Interface\\RaidFrame\\ReadyCheck-Waiting",
                text = text("finStatusAuctionsNever"):format(wealth.flags.noAuctionData),
                value = "",
            }
        end
        lists[1].Set(text("finRecent"), recentRows, text("financeEmptyTransactions"))
        lists[2].Set(text("financeHeadingItems"), itemRows, text("finNoItems"))
        lists[3].Set(text("finExpiring"), soonRows, text("finNoExpiring"))
        lists[4].Set(text("finHints"), hintRows, text("finNoHints"))
        local per = math.max(1, math.min(4, math.floor((W + L.gap) / (250 + L.gap))))
        local columnWidth = (W - L.gap * (per - 1)) / per
        local rowTop, rowHeight, column = y, 0, 0
        local placed = {}
        for index, list in ipairs(lists) do
            if column >= per then
                column, rowTop, rowHeight = 0, rowTop + rowHeight + L.gap, 0
            end
            local used = list.Layout(column * (columnWidth + L.gap), rowTop, columnWidth, 5)
            placed[#placed + 1] = { list = list, top = rowTop, height = used }
            rowHeight = math.max(rowHeight, used)
            column = column + 1
            if index == #lists then
                y = rowTop + rowHeight
            end
        end
        for _, entry in ipairs(placed) do
            local same = 0
            for _, other in ipairs(placed) do
                if other.top == entry.top then
                    same = math.max(same, other.height)
                end
            end
            entry.list.frame:SetHeight(same)
        end
        host.SetUsed(y + 8)
    end
    return page
end
