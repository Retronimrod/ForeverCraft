local _, addon = ...

-- "Finances" tab of the ForeverCraft ledger (0.1.229, laid out new). This file is the shell: global header with the
-- selections, a vertical navigation on the left, the page area and one status bar. The pages themselves live in
-- FinanceOverview.lua (overview, wealth), FinanceFlow.lua (income, expenses, transactions, export) and
-- FinanceAuctions.lua; every figure comes from FinanceModel.lua. The selection of character, period and valuation
-- method stays while the player moves between the pages.

local ledger, finance, inventory, ui = addon.ledger, addon.finance, addon.inventory, addon.ui
local K, model = addon.fin, addon.financeModel
local L, C = K.L, K.c
local ALL = model.ALL
local FINANCE_ICON = ui.ICONS.finance
local retentions = { 30, 90, 365, 0 }
local text = K.text

addon.financePages = addon.financePages or {}

-- The sections in navigation order. Adding a later page (trade balance) means one entry here and one page factory in
-- addon.financePages; nothing else in the shell changes. A section without a factory is not shown.
local SECTIONS = {
    {
        id = "overview",
        icon = "Interface\\Icons\\INV_Misc_Book_09",
        controls = { "character", "period", "method", "source", "refresh" },
    },
    {
        id = "wealth",
        icon = "Interface\\Icons\\INV_Box_02",
        controls = { "character", "period", "method", "source", "refresh" },
    },
    { id = "myAuctions", icon = ui.ICONS.auctionHouse, controls = { "character", "refresh" }, noSubtitle = true },
    { id = "income", icon = "Interface\\Icons\\INV_Misc_Bag_08", controls = { "character", "period", "refresh" } },
    { id = "expense", icon = "Interface\\Icons\\INV_Misc_Coin_05", controls = { "character", "period", "refresh" } },
    { id = "transactions", icon = "Interface\\Icons\\INV_Scroll_03", controls = { "character", "period", "refresh" } },
    { id = "export", icon = "Interface\\Icons\\INV_Misc_Note_01", controls = { "character", "period" } },
}
-- which status items are shown on which page
local RELEVANT = {
    overview = { source = 1, ahAge = 1, inventory = 1, unvalued = 1, bank = 1, auctions = 1, reconcile = 1, module = 1 },
    wealth = { source = 1, ahAge = 1, inventory = 1, unvalued = 1, bank = 1, auctions = 1, module = 1 },
    myAuctions = { source = 1, ahAge = 1, marketAge = 1, mailAge = 1, auctions = 1, cost = 1, module = 1 },
    income = { reconcile = 1, tracking = 1, module = 1 },
    expense = { reconcile = 1, tracking = 1, module = 1 },
    transactions = { reconcile = 1, tracking = 1, module = 1 },
    export = { tracking = 1, module = 1 },
}
local SEVERITY = { error = 1, warn = 2, info = 3, unknown = 4, ok = 5 }
local TITLE_MIN, OPTIONS_WIDTH = 210, 96

local function setting(key, fallback)
    local value = ForeverCraftDB and ForeverCraftDB[key]
    if value == nil then
        return fallback
    end
    return value
end

local function classColor(class)
    local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if color then
        return color.r, color.g, color.b
    end
    return 1, 0.82, 0
end
local function colored(name, class)
    local r, g, b = classColor(class)
    return ("|cff%02x%02x%02x%s|r"):format(
        math.floor(r * 255 + 0.5),
        math.floor(g * 255 + 0.5),
        math.floor(b * 255 + 0.5),
        name
    )
end

function ledger.buildFinance(page)
    local state = {
        selected = ALL,
        section = "overview",
        period = setting("financeDefaultPeriod", "30d"),
        method = setting("financeDefaultMethod", "best"),
        custom = date("%d.%m.%Y", time() - 30 * 86400) .. " - " .. date("%d.%m.%Y"),
        pages = {},
    }
    local pagesByKey, shown = {}, {}
    local render, schedule, go
    local profile = function()
        return addon.profile.section("finance")
    end
    local env = { state = state, ledger = ledger, model = model }

    function env.scope()
        return { selected = state.selected, period = state.period, custom = state.custom, method = state.method }
    end
    function env.open(section, options)
        go(section, options)
    end

    -- Regions ---------------------------------------------------------------------------------------------------------
    local header = CreateFrame("Frame", nil, page)
    header:SetPoint("TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", 0, 0)
    header:SetHeight(L.header)
    header.icon = header:CreateTexture(nil, "ARTWORK")
    header.icon:SetSize(L.iconLarge + 6, L.iconLarge + 6)
    header.icon:SetPoint("TOPLEFT", 6, -8)
    header.title = ui.heading(header, "GameFontNormalLarge")
    header.title:SetPoint("TOPLEFT", header.icon, "TOPRIGHT", 10, 0)
    header.subtitle = ui.text(header, "GameFontHighlightSmall", "LEFT", C.muted)
    header.subtitle:SetPoint("TOPLEFT", header.title, "BOTTOMLEFT", 0, -4)
    header.line = ui.divider(header)
    header.line:SetPoint("BOTTOMLEFT", 0, 0)
    header.line:SetPoint("BOTTOMRIGHT", 0, 0)

    local status = CreateFrame("Frame", nil, page)
    status:SetPoint("BOTTOMLEFT", 0, 0)
    status:SetPoint("BOTTOMRIGHT", 0, 0)
    status:SetHeight(L.status)
    status.line = ui.divider(status)
    status.line:SetPoint("TOPLEFT", 0, 0)
    status.line:SetPoint("TOPRIGHT", 0, 0)
    status.chips = {}
    status.more = K.chip(status)

    local navBox = ledger.createBox(page)
    navBox:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -L.gap)
    navBox:SetPoint("BOTTOMLEFT", status, "TOPLEFT", 0, L.gap)
    local contentBox = ledger.createBox(page)
    contentBox:SetPoint("TOPLEFT", navBox, "TOPRIGHT", L.gap, 0)
    contentBox:SetPoint("BOTTOMRIGHT", status, "TOPRIGHT", 0, L.gap)
    local area = CreateFrame("Frame", nil, contentBox)
    area:SetPoint("TOPLEFT", 8, -8)
    area:SetPoint("BOTTOMRIGHT", -8, 8)
    env.area = area

    -- Navigation
    -- ----------------------------------------------------------------------------------------
    local navButtons, available = {}, {}
    for _, section in ipairs(SECTIONS) do
        if addon.financePages[section.id] then
            available[#available + 1] = section
        end
    end
    for index, section in ipairs(available) do
        local button = K.navButton(navBox)
        button.Set(section.icon, text("financeSection_" .. section.id), text("finNavDesc_" .. section.id))
        button:SetScript("OnClick", function()
            go(section.id)
        end)
        navButtons[index] = button
    end
    local collapse = CreateFrame("Button", nil, navBox)
    collapse:SetSize(L.button, L.button)
    collapse:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up")
    collapse:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Down")
    collapse:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    collapse:SetScript("OnEnter", function(self)
        K.tooltip(self, text("finNavToggle"), { text("finNavToggleHint") }, "ANCHOR_RIGHT")
    end)
    collapse:SetScript("OnLeave", K.hideTooltip)
    collapse:SetScript("OnClick", function()
        profile().navCollapsed = not profile().navCollapsed
        schedule()
    end)

    -- Header controls
    -- ----------------------------------------------------------------------------------------
    local controls = {}
    local function periodOptions()
        local list = {}
        for _, value in ipairs(model.PERIODS) do
            list[#list + 1] = { value, text("financePeriod_" .. value) }
        end
        return list
    end
    local function methodOptions()
        local list = {}
        for _, value in ipairs(finance.methods) do
            list[#list + 1] = { value, text("financeMethod_" .. value) }
        end
        return list
    end
    local function characterOptions()
        local list = { { ALL, text("finAllCharacters"):format(#model.allKeys()) } }
        for _, entry in ipairs(model.characters()) do
            local label = colored(entry.name, entry.class)
                .. (entry.showRealm and entry.realm and ("|cff999999-" .. entry.realm .. "|r") or "")
                .. (entry.level and ("  |cffb0b0b0" .. text("finLevel"):format(entry.level) .. "|r") or "")
                .. "  "
                .. K.coins(entry.money, { mode = "compact" })
            list[#list + 1] = { entry.key, label }
        end
        return list
    end
    local function characterButtonText()
        if state.selected == ALL then
            return text("finAllCharacters"):format(#model.allKeys())
        end
        local character = inventory.db().characters[state.selected]
        return colored(character and character.name or state.selected, character and character.class)
    end
    controls.character = K.dropdown(header, 230, characterOptions, function(value)
        return state.selected == value
    end, function(value)
        state.selected = value
        state.transaction = nil
        schedule()
    end, characterButtonText)
    controls.character.width, controls.character.compactWidth = 230, 180
    controls.period = K.dropdown(header, 150, periodOptions, function(value)
        return state.period == value
    end, function(value)
        state.period = value
        schedule()
    end)
    controls.period.width = 150
    controls.method = K.dropdown(header, 190, methodOptions, function(value)
        return state.method == value
    end, function(value)
        state.method = value
        finance.resetValues()
        if ledger.resetValues then
            ledger.resetValues()
        end
        model.invalidate()
        schedule()
    end)
    controls.method.width = 190
    controls.custom = CreateFrame("EditBox", nil, header, "InputBoxTemplate")
    controls.custom:SetSize(170, 20)
    controls.custom:SetAutoFocus(false)
    controls.custom.width = 176
    controls.custom:SetScript("OnEnterPressed", function(self)
        state.custom = self:GetText()
        self:ClearFocus()
        schedule()
    end)
    controls.custom:SetScript("OnEditFocusLost", function(self)
        if self:GetText() ~= state.custom then
            state.custom = self:GetText()
            schedule()
        end
    end)
    controls.custom:SetScript("OnEnter", function(self)
        K.tooltip(self, text("financePeriod_custom"), { text("finCustomHint") }, "ANCHOR_BOTTOM")
    end)
    controls.custom:SetScript("OnLeave", K.hideTooltip)
    controls.source = ui.button(header, { kind = "secondary" })
    controls.source.width = 170
    controls.source:SetScript("OnClick", function()
        if addon.windows then
            addon.windows.open("settings")
        end
    end)
    controls.source:SetScript("OnEnter", function(self)
        K.tooltip(self, text("finPriceSource"), { text("finPriceSourceHint") }, "ANCHOR_BOTTOM")
    end)
    controls.source:SetScript("OnLeave", K.hideTooltip)
    controls.refresh = ui.button(header, { kind = "secondary", icon = "Interface\\Buttons\\UI-RefreshButton" })
    controls.refresh:SetSize(L.control, L.control)
    controls.refresh.width = L.control
    controls.refresh:SetScript("OnClick", function()
        finance.resetValues()
        if ledger.resetValues then
            ledger.resetValues()
        end
        if addon.prices and addon.prices.invalidate then
            addon.prices.invalidate()
        end
        model.invalidate()
        if addon.assets and addon.assets.requestRefresh then
            addon.assets.requestRefresh(0.2)
        end
        render()
    end)
    controls.refresh:SetTooltip(text("finRefresh"), text("finRefreshHint")) -- icon-only: the kit shows the tooltip
    controls.options = ui.button(header, { kind = "secondary" })
    controls.options:SetSize(OPTIONS_WIDTH, L.control)
    controls.options:SetScript("OnClick", function(self)
        local menus = _G.MenuUtil
        if not (menus and menus.CreateContextMenu) then
            if addon.windows then
                addon.windows.open("settings")
            end
            return
        end
        menus.CreateContextMenu(self, function(_, root)
            for _, id in ipairs(shown.overflow or {}) do
                if id == "source" then
                    root:CreateButton(
                        text("finPriceSourceMenu"):format(model.priceSource() or text("financeStatusVendorOnly")),
                        function()
                            addon.windows.open("settings")
                        end
                    )
                else
                    local label = id == "character" and text("finCharacter")
                        or id == "period" and text("finPeriod")
                        or text("finMethod")
                    local sub = root:CreateButton(label)
                    local list = id == "character" and characterOptions()
                        or id == "period" and periodOptions()
                        or methodOptions()
                    for _, option in ipairs(list) do
                        local current = id == "character" and state.selected
                            or id == "period" and state.period
                            or state.method
                        sub:CreateRadio(option[2], function()
                            return current == option[1]
                        end, function()
                            if id == "character" then
                                state.selected = option[1]
                            elseif id == "period" then
                                state.period = option[1]
                            else
                                state.method = option[1]
                                finance.resetValues()
                                model.invalidate()
                            end
                            schedule()
                        end)
                    end
                end
            end
            local current = pagesByKey[state.section]
            if current and current.ResetFilters then
                root:CreateButton(text("finResetFilters"), function()
                    current.ResetFilters()
                    schedule()
                end)
            end
            root:CreateButton(text("finOptionsOpen"), function()
                if addon.windows then
                    addon.windows.open("settings")
                end
            end)
        end)
    end)
    controls.options:SetScript("OnEnter", function(self)
        K.tooltip(self, text("finOptions"), { text("finOptionsHint") }, "ANCHOR_BOTTOM")
    end)
    controls.options:SetScript("OnLeave", K.hideTooltip)
    local ORDER = { "character", "period", "custom", "method", "source", "refresh" }
    local PRIORITY = { "character", "period", "custom", "refresh", "method", "source" }
    local widthOf = { character = 230, period = 150, custom = 176, method = 190, source = 170, refresh = L.control }

    -- width: the full width of the page; returns the x where the controls start
    local function layoutHeader(width, section)
        local wanted = {}
        for _, id in ipairs(section.controls) do
            wanted[id] = true
        end
        if wanted.period and state.period == "custom" then
            wanted.custom = true
        end
        local compact = width < 980
        widthOf.character = compact and 180 or 230
        -- the two buttons grow with their text (a translation never gets cut off), so they are measured first
        local source = model.priceSource() or text("financeStatusVendorOnly")
        if #source > 24 then
            source = source:sub(1, 23) .. "…"
        end
        controls.source:SetText(text("finPriceSourceButton"):format(source))
        controls.source:SetWidth(170)
        widthOf.source = controls.source:GetWidth()
        controls.options:SetText(text("finOptions"))
        controls.options:SetWidth(OPTIONS_WIDTH)
        local optionsWidth = controls.options:GetWidth()
        local budget = width - TITLE_MIN - 16 - optionsWidth - L.gap
        local chosen, overflow, used = {}, {}, 0
        for _, id in ipairs(PRIORITY) do
            if wanted[id] then
                local w = widthOf[id]
                if used + w + L.gap <= budget or id == "custom" and chosen.period then
                    chosen[id] = true
                    used = used + w + L.gap
                elseif id ~= "refresh" and id ~= "custom" then
                    overflow[#overflow + 1] = id
                end
            end
        end
        for _, id in ipairs(ORDER) do
            controls[id]:Hide()
        end
        local x = width - 6 - optionsWidth
        controls.options:ClearAllPoints()
        controls.options:SetPoint("TOPLEFT", header, "TOPLEFT", x, -16)
        controls.options:Show()
        local start = x
        for index = #ORDER, 1, -1 do
            local id = ORDER[index]
            if chosen[id] then
                local w = widthOf[id]
                start = start - L.gap - w
                local control = controls[id]
                control:ClearAllPoints()
                control:SetPoint("TOPLEFT", header, "TOPLEFT", start, id == "custom" and -19 or -16)
                if id ~= "refresh" and id ~= "source" then
                    control:SetWidth(w)
                end
                control:Show()
            end
        end
        shown.overflow = overflow
        shown.controlsLeft = start
        return start
    end

    -- Status bar
    -- ----------------------------------------------------------------------------------------
    local function statusItems(section)
        local scope = env.scope()
        local relevant = RELEVANT[section] or {}
        local items = {}
        local function add(id, level, label, title, lines, target)
            if relevant[id] then
                items[#items + 1] =
                    { id = id, level = level, text = label, title = title, lines = lines, target = target }
            end
        end
        if not addon.modules.enabled("finance") then
            add(
                "module",
                "error",
                text("finStatusModuleOff"),
                text("finStatusModuleOff"),
                { text("finStatusModuleOffHint") }
            )
            return items
        end
        local wealth = model.wealth(scope)
        local keys = wealth.keys
        local source = model.priceSource()
        add(
            "source",
            source and "ok" or "info",
            source and text("financeStatusSource"):format(source) or text("financeStatusVendorOnly"),
            text("finPriceSource"),
            { text("financeMethodNote"):format(text("financeMethod_" .. state.method), wealth.unvalued) }
        )
        local entry = model.book(scope)
        local book, totals = entry.book, entry.totals
        -- own auctions, market prices and the mailbox each have their own time: never mixed into one age
        local function ago(at)
            local age = math.max(0, time() - at)
            return addon.assets.formatLeft(age, age >= 600) or "?", age
        end
        local function levelOf(age)
            return age <= 3600 and "ok" or age <= 86400 and "info" or "warn"
        end
        if book and book.meta then
            local label, age = ago(book.meta.newest or book.meta.at)
            local lines, older = {}, 0
            for _, read in ipairs(book.meta.reads or {}) do
                if (book.meta.newest or read.at) - read.at > 3600 then
                    older = older + 1
                end
                lines[#lines + 1] = text("finStatusOwnChar"):format(model.characterName(read.char), (ago(read.at)))
            end
            lines[#lines + 1] = text("abx_status"):format(
                date("%d.%m. %H:%M", book.meta.newest or book.meta.at),
                label,
                text("assetsQuality_" .. (book.unconfirmed + book.failed + book.unread > 0 and "partial" or "ok"))
            )
            add(
                "ahAge",
                levelOf(age),
                text("finStatusAhAge"):format(label) .. (older > 0 and text("finStatusOlder"):format(older) or ""),
                text("finAhData"),
                lines
            )
        else
            add("ahAge", "unknown", text("finStatusNoAh"), text("finAhData"), { text("abe_never") }, "myAuctions")
        end
        local scan = addon.prices and addon.prices.db and addon.prices.db().fullScan
        local levelsAt, mailAt
        for _, key in ipairs(keys) do
            local stored = addon.assets.store(key)
            local mail = stored and stored.mail
            if mail and mail.at and (not mailAt or mail.at > mailAt) then
                mailAt = mail.at
            end
            local market = stored and book and book.meta and stored.markets[book.meta.market]
            for _, levels in pairs(market and market.levels or {}) do
                if not levelsAt or levels.at > levelsAt then
                    levelsAt = levels.at
                end
            end
        end
        local marketLines = { text("finStatusMarketHint") }
        if levelsAt then
            marketLines[#marketLines + 1] = text("finStatusLevels"):format((ago(levelsAt)))
        end
        if scan and scan.startedAt then
            local label, age = ago(scan.startedAt)
            add("marketAge", levelOf(age), text("finStatusMarket"):format(label), text("finMarketData"), marketLines)
        else
            add("marketAge", "unknown", text("finStatusNoMarket"), text("finMarketData"), marketLines)
        end
        if mailAt then
            local label, age = ago(mailAt)
            add("mailAge", age <= 86400 and "ok" or "info", text("finStatusMail"):format(label), text("finMailData"), {
                date("%d.%m. %H:%M", mailAt),
            })
        else
            add("mailAge", "unknown", text("finStatusNoMail"), text("finMailData"), {})
        end
        local newest = model.dataTime(keys)
        if newest then
            add(
                "inventory",
                "ok",
                text("financeStatusUpdated"):format(date("%d.%m. %H:%M", newest)),
                text("finInventoryData"),
                { text("finInventoryDataHint") }
            )
        else
            add(
                "inventory",
                "warn",
                text("finStatusNoInventory"),
                text("finInventoryData"),
                { text("finInventoryDataHint") }
            )
        end
        if wealth.unvalued > 0 then
            add(
                "unvalued",
                "warn",
                text("financeStatusUnvalued"):format(wealth.unvalued),
                text("finUnvalued"),
                { text("finUnvaluedHint") },
                "wealth"
            )
        else
            add("unvalued", "ok", text("financeStatusComplete"), text("finUnvalued"), { text("finUnvaluedOk") })
        end
        local flags = wealth.flags
        if flags.noBankData > 0 then
            add(
                "bank",
                "warn",
                text("finStatusBank"):format(flags.noBankData),
                text("finBankData"),
                { text("finBankDataHint") }
            )
        end
        local pendingNotes = (flags.unconfirmed or 0) + (flags.noBuyout or 0) + (flags.expired or 0)
        if pendingNotes > 0 then
            add(
                "auctions",
                "info",
                text("finStatusAuctions"):format(pendingNotes),
                text("finAuctionData"),
                { text("finAuctionDataHint") },
                "myAuctions"
            )
        end
        if book then
            if book.costUnknown > 0 then
                add(
                    "cost",
                    "warn",
                    text("finStatusCostUnknown"):format(book.costUnknown),
                    text("finCostData"),
                    { text("finCostDataHint") }
                )
            elseif book.capitalEstimated > 0 then
                add(
                    "cost",
                    "info",
                    text("finStatusCostEstimated"):format(book.capitalEstimated),
                    text("finCostData"),
                    { text("finCostDataHint") }
                )
            end
        end
        if totals and totals.failed and totals.failed > 0 then
            add("auctions", "error", text("abe_failed"), text("finAuctionData"), { text("abe_failedEmpty") })
        end
        if state.selected == inventory.currentKey() and finance.db().characters[state.selected] then
            local difference = finance.reconcile(finance.db().characters[state.selected], GetMoney())
            if difference and difference ~= 0 then
                add(
                    "reconcile",
                    "warn",
                    text("financeReconcileDiff"):format(K.coinsPlain(difference)),
                    text("finReconcile"),
                    { text("finReconcileHint") }
                )
            end
        end
        if ForeverCraftDB and ForeverCraftDB.financeTracking == false then
            add("tracking", "error", text("finStatusTrackingOff"), text("finTracking"), { text("finTrackingHint") })
        end
        table.sort(items, function(a, b)
            -- on "My auctions" the age of the own list always comes first: it must not slide into the "+n" chip
            if section == "myAuctions" and (a.id == "ahAge") ~= (b.id == "ahAge") then
                return a.id == "ahAge"
            end
            if SEVERITY[a.level] ~= SEVERITY[b.level] then
                return SEVERITY[a.level] < SEVERITY[b.level]
            end
            return a.id < b.id
        end)
        return items
    end

    local function layoutStatus(width, section)
        local items = statusItems(section)
        local budget = width - 12
        local x, hidden = 6, {}
        for _, chip in ipairs(status.chips) do
            chip:Hide()
        end
        status.more:Hide()
        local MORE = 60
        for index, item in ipairs(items) do
            local chip = status.chips[index]
            if not chip then
                chip = K.chip(status)
                status.chips[index] = chip
            end
            chip.Set(item.level, item.text, item.title, item.lines, item.target and function()
                go(item.target, { filter = item.id })
            end or nil)
            local w = math.min(chip.natural, 300)
            local reserve = (index < #items) and MORE or 0
            if x + w <= budget - reserve + 6 then
                chip.SetWidthTo(w)
                chip:ClearAllPoints()
                chip:SetPoint("LEFT", status, "LEFT", x, -1)
                chip:Show()
                x = x + w + 14
            else
                hidden[#hidden + 1] = item
            end
        end
        if #hidden > 0 then
            local worst = "ok"
            local lines = {}
            for _, item in ipairs(hidden) do
                if SEVERITY[item.level] < SEVERITY[worst] then
                    worst = item.level
                end
                lines[#lines + 1] = { item.text, "" }
            end
            status.more.Set(worst, ("+%d"):format(#hidden), text("finStatusMore"), lines)
            status.more.SetWidthTo(MORE)
            status.more:ClearAllPoints()
            status.more:SetPoint("LEFT", status, "LEFT", x, -1)
            status.more:Show()
        end
        shown.statusItems, shown.statusHidden = items, hidden
    end

    -- Pages
    -- ----------------------------------------------------------------------------------------
    local function pageFor(id)
        local current = pagesByKey[id]
        if not current then
            current = addon.financePages[id](area, env)
            pagesByKey[id] = current
        end
        return current
    end

    -- who and what period: as much as fits next to the controls (the controls themselves show the choices)
    local function subtitleCandidates()
        local scope = env.scope()
        local who = state.selected == ALL and text("finAllCharacters"):format(#model.allKeys())
            or model.characterName(state.selected)
        local def = shown.section
        if def and def.noSubtitle then -- the character selection says it once
            return { "" }
        end
        local uses = {}
        for _, id in ipairs(def and def.controls or {}) do
            uses[id] = true
        end
        local full = { who }
        if uses.period then
            full[#full + 1] = text("financePeriod_" .. state.period)
        end
        if uses.method then
            full[#full + 1] = text("financeMethod_" .. scope.method)
        end
        local list = {}
        for count = #full, 1, -1 do
            list[#list + 1] = table.concat(full, "  ·  ", 1, count)
        end
        list[#list + 1] = ""
        return list
    end

    -- the layout and the content of the current page (one pass, no timers)
    function render()
        if not page:IsVisible() then
            shown.dirty = true
            return
        end
        shown.dirty = false
        if page.pushContext then
            page.pushContext()
        end
        local pageWidth, pageHeight = page:GetWidth(), page:GetHeight()
        local section
        for _, entry in ipairs(available) do
            if entry.id == state.section then
                section = entry
            end
        end
        section = section or available[1]
        state.section = section.id
        shown.section = section
        -- navigation
        local collapsed = profile().navCollapsed == true or pageWidth < 760
        local navWidth = collapsed and L.navNarrow or L.navWide
        navBox:SetWidth(navWidth)
        for index, button in ipairs(navButtons) do
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", navBox, "TOPLEFT", 6, -(8 + (index - 1) * (L.navRow + 2)))
            button:SetSize(navWidth - 12, L.navRow)
            button.SetCompact(collapsed)
            button.SetActive(available[index].id == section.id)
        end
        collapse:ClearAllPoints()
        collapse:SetPoint("BOTTOM", navBox, "BOTTOM", 0, 6)
        local arrow = collapsed and "Next" or "Prev"
        collapse:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. arrow .. "Page-Up")
        collapse:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. arrow .. "Page-Down")
        collapse:SetShown(pageWidth >= 760)
        shown.navWidth, shown.collapsed = navWidth, collapsed
        -- header
        header.icon:SetTexture(section.icon)
        local start = layoutHeader(pageWidth, section)
        header.title:SetWidth(math.max(40, start - 52 - L.gap))
        header.title:SetText(text("financeSection_" .. section.id))
        local subtitleWidth = math.max(40, start - 52 - L.gap)
        header.subtitle:SetWidth(subtitleWidth)
        for _, candidate in ipairs(subtitleCandidates()) do
            header.subtitle:SetText(candidate)
            if candidate == "" or header.subtitle:GetStringWidth() <= subtitleWidth then
                break
            end
        end
        controls.character.Sync()
        controls.period.Sync()
        controls.method.Sync()
        if
            controls.custom:IsShown()
            and controls.custom:GetText() ~= state.custom
            and not controls.custom:HasFocus()
        then
            controls.custom:SetText(state.custom)
        end
        -- the area and the page
        local areaWidth = math.max(300, pageWidth - navWidth - L.gap - 16)
        local areaHeight = math.max(120, pageHeight - L.header - L.status - 2 * L.gap - 16)
        for id, current in pairs(pagesByKey) do
            if id ~= section.id then
                current.frame:Hide()
            end
        end
        local current = pageFor(section.id)
        current.frame:Show()
        local measuring = addon.perf and addon.perf.begin("finance.page." .. section.id)
        current.Update(areaWidth, areaHeight)
        if measuring then
            addon.perf.finish("finance.page." .. section.id)
        end
        layoutStatus(pageWidth, section.id)
        shown.areaWidth, shown.areaHeight = areaWidth, areaHeight
        if ledger.observe then
            ledger.observe("finance")
        end
    end

    local scheduled = false
    function schedule()
        if scheduled then
            return
        end
        scheduled = true
        C_Timer.After(0.05, function()
            scheduled = false
            if page:IsVisible() then
                render()
            else
                shown.dirty = true
            end
        end)
    end
    env.refresh = schedule
    env.render = render

    function go(section, options)
        for _, entry in ipairs(available) do
            if entry.id == section then
                state.section, state.transaction = section, nil
                local target = pageFor(section)
                if target.Apply then
                    target.Apply(options or {})
                end
                render()
                return
            end
        end
    end

    model.onChange(function()
        if page:IsVisible() then
            schedule()
        else
            shown.dirty = true
        end
    end)
    page:SetScript("OnShow", function()
        finance.resetValues()
        model.invalidate()
        render()
    end)
    page:SetScript("OnSizeChanged", function()
        schedule()
    end)
    page.refresh = schedule
    page.render = render
    page.isDirty = function()
        return shown.dirty
    end
    page.state, page.shown, page.env, page.controls = state, shown, env, controls
    page.pages = pagesByKey
    page.regions = { header = header, status = status, nav = navBox, content = contentBox, area = area }

    -- the grey context band of the docked window: the character and the period shown
    function page.context()
        local character = state.selected ~= ALL and inventory.db().characters[state.selected]
        return {
            title = character and (character.name or state.selected) or text("finAllCharactersShort"),
            subtitle = text("financePeriod_" .. tostring(state.period)),
        }
    end
    local SAVED = { "selected", "section", "period", "method", "custom" }
    function page.navSave()
        local data = {}
        for _, key in ipairs(SAVED) do
            data[key] = state[key]
        end
        return data, tostring(state.selected) .. ":" .. tostring(state.section)
    end
    function page.navLoad(data)
        local method = state.method
        for _, key in ipairs(SAVED) do
            if data[key] ~= nil then
                state[key] = data[key]
            end
        end
        state.transaction = nil
        if method ~= state.method then
            finance.resetValues()
        end
        render()
    end
    function page.navPath(data)
        local path = {
            {
                label = text("ledgerFinance"),
                go = function()
                    state.selected, state.section, state.transaction = ALL, "overview", nil
                    render()
                end,
            },
        }
        if data.selected ~= ALL then
            local character = inventory.db().characters[data.selected]
            path[#path + 1] = {
                label = character and character.name or tostring(data.selected),
                go = function()
                    state.section, state.transaction = "overview", nil
                    render()
                end,
            }
        end
        path[#path + 1] = { label = text("financeSection_" .. data.section) }
        return path
    end
    page.sections = available
end

StaticPopupDialogs["FOREVERCRAFT_CONFIRM_FINANCE_DELETE"] = {
    text = "%s",
    button1 = ACCEPT,
    button2 = CANCEL,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    showAlert = true,
    OnAccept = function(_, key)
        local characters = finance.db().characters
        if key == ALL then
            wipe(characters)
        else
            characters[key] = nil
        end
        if finance.onChange then
            finance.onChange()
        end
    end,
}

function ledger.confirmFinanceReset(key)
    local character = key ~= ALL and inventory.db().characters[key]
    local message = key == ALL and text("financeResetConfirm")
        or text("financeResetCharacterConfirm"):format(character and character.name or key)
    StaticPopup_Show("FOREVERCRAFT_CONFIRM_FINANCE_DELETE", message, nil, key)
end
ledger.ALL = ALL
ledger.financeRetentions = retentions
ledger.financePeriods = model.PERIODS

function addon.AttachFinance(root, closeOthers, nativeHeader)
    return ledger.attach(root, closeOthers, nativeHeader, "finance")
end

ledger.addPage("finance", "ledgerFinance", ledger.buildFinance, FINANCE_ICON)
ledger.pages[#ledger.pages].description = "navFinanceDesc"
ledger.pages[#ledger.pages].defaultSize = { 1200, 760 }

SLASH_FOREVERCRAFTFINANCE1 = "/fcfinance"
SlashCmdList.FOREVERCRAFTFINANCE = function()
    if ledger.frame and ledger.frame:IsShown() then
        ledger.frame:Hide()
    else
        ledger.show("finance")
    end
end
