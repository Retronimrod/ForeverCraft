local _, addon = ...

-- Detail window of one own auction (0.1.229). One window, registered with the window manager ("auctionDetail"):
-- movable, scalable, resizable, position and size saved per profile, docked next to the finance window by default
-- (to its right, or to its left when there is no room) and free once the player drags it. It is never created twice;
-- selecting another auction in the list only changes what it shows. Nothing is bought, sold or cancelled here; the four
-- actions open the recipe, search the auction house (only while it is open), refresh a market price or plan the recipe.

local K, ui = addon.fin, addon.ui
local L, C = K.L, K.c
local text = K.text
local assets = addon.assets

local D = {}
addon.auctionDetail = D

local POSITION_COLORS = {
    cheapest = C.green,
    tie = C.yellow,
    undercut = C.red,
    noForeign = C.green,
    stale = C.grey,
    incomplete = C.grey,
    unknown = C.grey,
}
D.POSITION_COLORS = POSITION_COLORS

local function ageText(seconds)
    if not seconds then
        return "?"
    end
    return assets.formatLeft(math.max(0, seconds), seconds > 3600) or "?"
end

-- the text and colour of the time left: one rule for the list and the window (FinanceAuctions.lua)
function D.timeText(row, elapsed)
    return assets.timeOf(row, elapsed)
end

local function recipeFor(itemID)
    local book = addon.recipeBook
    if not (book and book.producing and itemID) then
        return
    end
    local ok, list = pcall(book.producing, itemID)
    if not ok or type(list) ~= "table" then
        return
    end
    local ids = {}
    for _, value in pairs(list) do
        local id = type(value) == "number" and value or type(value) == "table" and value.id or nil
        if id then
            ids[#ids + 1] = id
        end
    end
    table.sort(ids)
    return ids[1]
end

-- the lines of the window: sections of { label, copper | text, color, estimated, signed }
function D.sections(row)
    local result = {}
    local function section(title)
        local entry = { title = title, lines = {} }
        result[#result + 1] = entry
        return function(label, value, color, extra)
            local line = { label = label, color = color }
            if type(value) == "number" then
                line.copper = value
            else
                line.text = value
            end
            for key, v in pairs(extra or {}) do
                line[key] = v
            end
            entry.lines[#entry.lines + 1] = line
        end
    end
    local cost = row.cost
    local estimate = cost and cost.estimate or false
    local add = section(text("finAuctionState"))
    local when, whenColor = D.timeText(row)
    add(text("abd_status"), text("abst_" .. row.state))
    local isSold = row.state == "sold" or row.state == "soldUnconfirmed"
    add(text(isSold and "abd_payoutIn" or "abd_left"), when, whenColor)
    add(text("abd_confirmed"), row.seen and date("%d.%m. %H:%M", row.seen) or nil)
    add(text("abd_quantity"), row.quantity and tostring(row.quantity) or nil)
    add(text("abd_deposit"), row.deposit)

    add = section(text("finAuctionPrice"))
    if row.semantics == "unknown" and row.rawPrice then
        add(text("abd_rawPrice"), row.rawPrice, C.orange)
    end
    add(text("abd_unit"), row.unit)
    add(text("abd_gross"), row.gross)
    add(text("abd_fee"), row.fee, nil, {
        suffix = row.feeStatus == "estimated" and (" (" .. text("abd_feeEstimated") .. ")") or nil,
        estimated = row.feeStatus == "estimated",
    })
    add(text("abd_net"), row.net, C.gold)
    add(text("abd_payout"), row.payout)
    add(text("abd_minimum"), row.minimum)

    add = section(text("finAuctionCost"))
    add(text("abd_costUnit"), cost and cost.unit and math.floor(cost.unit + 0.5) or nil, nil, { estimated = estimate })
    add(text("abd_costTotal"), cost and cost.total or nil, nil, { estimated = estimate })
    add(text("abd_costSource"), text("abk_" .. (cost and cost.kind or "unknown")))
    -- money really spent and estimates stay apart; a replacement value is today's price, never a cost
    if cost and cost.known ~= nil and (cost.known > 0 or (cost.estimated or 0) > 0) then
        add(text("abd_costKnown"), cost.known)
        add(text("abd_costEstimated"), (cost.estimated or 0) > 0 and cost.estimated or nil, nil, { estimated = true })
    end
    -- where an estimate comes from: the reagents or the market price behind it, and what it leaves out
    local trace = cost and cost.trace
    if trace then
        add(text("abd_traceBought"), (cost.known or 0) > 0 and cost.known or text("abd_traceNone"))
        if trace.parts then
            for _, part in ipairs(trace.parts) do
                local name = assets.itemName(part.itemID) or ("item:" .. part.itemID)
                add(text("abd_traceReagent"):format(tostring(part.quantity), name), part.unit * part.quantity, nil,
                    { estimated = true })
            end
        else
            add(text("abd_traceMarket"), trace.unit, nil, { estimated = true })
        end
        add(text("abd_traceAge"), trace.age and ageText(trace.age) or nil)
        if trace.parts then
            add(text("abd_traceLimits"), text("abd_traceIgnored"))
        end
    end
    local replacement = row.replacement
    if replacement then
        add(text("abd_replacement"), replacement.total, nil, { estimated = true })
        if cost and cost.total then
            local difference = replacement.total - cost.total
            add(text("abd_replacementDiff"), difference, K.signColor(difference), { signed = true })
        end
    end
    local per = row.profit and row.quantity and row.quantity > 0 and math.floor(row.profit / row.quantity) or nil
    local estimatedProfit = row.profitKind == "estimated"
    add(text("abd_profitUnit"), per, per and K.signColor(per) or nil, { signed = true, estimated = estimatedProfit })
    add(
        text("abd_profitTotal"),
        row.profit,
        row.profit and K.signColor(row.profit) or nil,
        { signed = true, estimated = estimatedProfit }
    )
    add(text("abd_roi"), row.roi and ("%.1f %%"):format(row.roi) or nil)

    add = section(text("finAuctionMarket"))
    local info = row.positionInfo or {}
    add(
        text("abd_position"),
        text("abp_" .. (row.position or "unknown")) .. (info.partial and " *" or ""),
        POSITION_COLORS[row.position or "unknown"]
    )
    add(text("abd_cheapest"), info.price)
    add(
        text("abd_diff"),
        info.difference,
        nil,
        { signed = true, suffix = info.percent and ((" (%+.1f %%)"):format(info.percent)) or nil }
    )
    add(text("abd_foreign"), info.quantity and tostring(info.quantity) or nil)
    add(text("abd_dataAge"), info.age and ageText(info.age) or nil)
    return result
end

-- the window ----------------------------------------------------------------------------------------------------------
local frame
local rowOf -- function(key) -> the current row of that auction (set by the list)
D.selected = nil

-- the shown name of the character (several characters share one window)
local function model_name(row)
    return addon.financeModel and addon.financeModel.characterName(row.char) or tostring(row.char)
end

local function makeLine(parent)
    local line = CreateFrame("Frame", nil, parent)
    line.label = ui.text(line, "GameFontDisableSmall", "LEFT", C.muted)
    line.label.truncates = true
    line.label:SetWordWrap(false)
    line.value = ui.text(line, "GameFontHighlightSmall", "RIGHT")
    line.value:SetWordWrap(false)
    return line
end

local function build()
    frame = CreateFrame("Frame", "ForeverCraftAuctionDetailFrame", UIParent, "PortraitFrameTemplate")
    D.frame = frame
    frame:SetSize(420, 540)
    frame:SetPoint("CENTER", 300, 0)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame.body = CreateFrame("Frame", nil, frame)
    frame.body:SetPoint("TOPLEFT", 12, -62)
    frame.body:SetPoint("BOTTOMRIGHT", -12, 12)
    tinsert(UISpecialFrames, "ForeverCraftAuctionDetailFrame")

    local body = frame.body
    body.icon = body:CreateTexture(nil, "ARTWORK")
    body.icon:SetSize(L.iconLarge + 8, L.iconLarge + 8)
    body.icon:SetPoint("TOPLEFT", 0, 0)
    body.name = ui.heading(body, "GameFontNormalLarge")
    body.name:SetPoint("TOPLEFT", body.icon, "TOPRIGHT", 8, -2)
    body.name:SetWordWrap(false)
    body.sub = ui.text(body, "GameFontHighlightSmall", "LEFT", C.muted)
    body.sub:SetPoint("TOPLEFT", body.name, "BOTTOMLEFT", 0, -3)
    body.sub:SetWordWrap(false)
    body.hit = CreateFrame("Button", nil, body)
    body.hit:SetAllPoints(body.icon)
    body.hit:SetScript("OnEnter", function(self)
        if self.itemID then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink("item:" .. self.itemID)
            GameTooltip:Show()
        end
    end)
    body.hit:SetScript("OnLeave", K.hideTooltip)

    body.scroll = K.scrollPage(body)
    body.buttons = {}
    for _, id in ipairs({ "recipe", "search", "refresh", "plan" }) do
        local button = ui.button(body, { kind = "secondary" })
        button.id = id
        button:SetText(text("abb_" .. id))
        body.buttons[#body.buttons + 1] = button
    end
    body.empty = ui.text(body, "GameFontHighlight", "CENTER", C.muted)
    body.empty:SetWordWrap(true)
    body.sections, body.lines = {}, {}

    -- docked (follows the finance window) or free (stays where the player put it)
    local dock = CreateFrame("Button", nil, frame)
    frame.dock = dock
    dock:SetSize(18, 18)
    dock:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -30, -4)
    dock:SetFrameLevel(frame:GetFrameLevel() + 6)
    dock.icon = dock:CreateTexture(nil, "ARTWORK")
    dock.icon:SetAllPoints()
    dock:SetHighlightTexture("Interface/Buttons/ButtonHilight-Square", "ADD")
    function dock.Refresh()
        dock.icon:SetTexture(
            addon.windows.isDocked("auctionDetail") and "Interface/Buttons/LockButton-Locked-Up"
                or "Interface/Buttons/LockButton-Unlocked-Up"
        )
    end
    dock:SetScript("OnClick", function()
        addon.windows.setDocked("auctionDetail", not addon.windows.isDocked("auctionDetail"))
        dock.Refresh()
        GameTooltip:Hide()
    end)
    dock:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local docked = addon.windows.isDocked("auctionDetail")
        GameTooltip:SetText(addon.windows.text(docked and "dockTipDocked" or "dockTipFree"))
        GameTooltip:AddLine(
            addon.windows.text(docked and "dockTipDockedHint" or "dockTipFreeHint"),
            1,
            0.85,
            0.64,
            true
        )
        GameTooltip:Show()
    end)
    dock:SetScript("OnLeave", K.hideTooltip)
    dock.Refresh()

    addon.windows.attach("auctionDetail", frame, {
        onPlace = function(left, top)
            if left and top then
                local scale = frame:GetScale() or 1
                frame:ClearAllPoints()
                frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / scale, top / scale)
            else
                D.Dock()
            end
        end,
        onDock = function()
            dock.Refresh()
            if addon.windows.isDocked("auctionDetail") then D.Dock() end
        end,
    })
    addon.ui.brandPortrait(frame)
    frame:SetScript("OnSizeChanged", function()
        if frame:IsShown() then
            D.Layout()
        end
    end)
    frame:HookScript("OnHide", function()
        D.selected = nil
    end)
    frame:HookScript("OnShow", function()
        dock.Refresh()
        D.Layout()
    end)
end

-- docked: right of the finance window, left of it when the right side has no room, otherwise at the screen edge
function D.Dock()
    if not frame then
        return
    end
    local host = addon.ledger and addon.ledger.frame
    frame:ClearAllPoints()
    if host and host:IsShown() then
        local hostScale, scale = host:GetEffectiveScale() or 1, frame:GetEffectiveScale() or 1
        local right = (host:GetRight() or 0) * hostScale
        local room = (UIParent:GetRight() or UIParent:GetWidth() or 0) * (UIParent:GetEffectiveScale() or 1) - right
        if
            room >= (frame:GetWidth() or 420) * scale + 6
            or (host:GetLeft() or 0) * hostScale < (frame:GetWidth() or 420) * scale
        then
            frame:SetPoint("TOPLEFT", host, "TOPRIGHT", 4, 0)
        else
            frame:SetPoint("TOPRIGHT", host, "TOPLEFT", -4, 0)
        end
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 300, 0)
    end
end

function D.Layout()
    if not (frame and frame:IsShown()) then
        return
    end
    local body = frame.body
    local width, height = frame:GetWidth() - 24, frame:GetHeight() - 74
    local row = D.selected and rowOf and rowOf(D.selected)
    frame:SetTitle(addon.HeaderTitle and addon.HeaderTitle(text("abd_title")) or text("abd_title"))
    local headerHeight = L.iconLarge + 14
    for _, button in ipairs(body.buttons) do
        button:SetShown(row ~= nil)
    end
    for _, section in ipairs(body.sections) do
        section.heading:Hide()
    end
    for _, line in ipairs(body.lines) do
        line:Hide()
    end
    body.scroll.frame:SetShown(row ~= nil)
    body.icon:SetShown(row ~= nil)
    body.name:SetShown(row ~= nil)
    body.sub:SetShown(row ~= nil)
    body.empty:SetShown(row == nil)
    if not row then
        body.empty:ClearAllPoints()
        body.empty:SetPoint("CENTER", body, "CENTER", 0, 20)
        body.empty:SetWidth(math.max(120, width - 40))
        body.empty:SetText(text("abd_none"))
        return
    end
    -- header: icon, name, state
    local getIcon = C_Item and C_Item.GetItemIconByID
    body.icon:SetTexture(row.itemID and getIcon and getIcon(row.itemID) or "Interface\\Icons\\INV_Misc_QuestionMark")
    body.hit.itemID = row.itemID
    body.name:SetWidth(math.max(60, width - L.iconLarge - 20))
    body.name:SetText(assets.itemName(row.itemID) or ("item:" .. tostring(row.itemID)))
    body.sub:SetWidth(math.max(60, width - L.iconLarge - 20))
    body.sub:SetText(text("abst_" .. row.state) .. "  ·  " .. model_name(row))

    -- buttons: four in a row when wide, two by two, one under the other when a translation needs more room; a button
    -- grows
    -- with its text, so the real width is read before the arrangement is chosen
    D.Arm(row)
    local columnsOfButtons = width >= 560 and 4 or 2
    local buttonWidth
    local function measure()
        buttonWidth = math.floor((width - (columnsOfButtons - 1) * L.gap) / columnsOfButtons)
        local widest = 0
        for _, button in ipairs(body.buttons) do
            button:SetWidth(buttonWidth)
            widest = math.max(widest, button:GetWidth())
        end
        return widest <= buttonWidth + 0.5
    end
    while not measure() and columnsOfButtons > 1 do
        columnsOfButtons = columnsOfButtons == 4 and 2 or 1
    end
    if columnsOfButtons == 1 then
        measure()
    end
    local buttonRows = math.ceil(#body.buttons / columnsOfButtons)
    local buttonsHeight = buttonRows * 26
    for index, button in ipairs(body.buttons) do
        local column, line = (index - 1) % columnsOfButtons, math.floor((index - 1) / columnsOfButtons)
        button:ClearAllPoints()
        button:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", column * (buttonWidth + L.gap), (buttonRows - 1 - line) * 26)
        button:SetHeight(22)
    end

    -- the lines, in one or two columns, inside a scroll area between the header and the buttons
    local areaTop = headerHeight + 6
    local areaHeight = math.max(60, height - areaTop - buttonsHeight - 8)
    local contentWidth = body.scroll.Layout(width, areaHeight, areaTop)
    local columns = contentWidth >= 520 and 2 or 1
    local columnWidth = math.floor((contentWidth - (columns - 1) * L.gap) / columns)
    local sections = D.sections(row)
    local content = body.scroll.content
    local heights = {}
    for column = 1, columns do
        heights[column] = 0
    end
    local lineIndex = 0
    for index, section in ipairs(sections) do
        local entry = body.sections[index]
        if not entry then
            entry = { heading = ui.heading(content, "GameFontNormal") }
            entry.line = ui.divider(content)
            body.sections[index] = entry
        end
        -- the next section goes under the shorter column
        local column = 1
        for c = 2, columns do
            if heights[c] < heights[column] then
                column = c
            end
        end
        local x = (column - 1) * (columnWidth + L.gap)
        local y = heights[column]
        entry.heading:ClearAllPoints()
        entry.heading:SetPoint("TOPLEFT", content, "TOPLEFT", x + 2, -y)
        entry.heading:SetWidth(columnWidth - 4)
        entry.heading:SetText(section.title)
        entry.heading:Show()
        y = y + 20
        for _, data in ipairs(section.lines) do
            lineIndex = lineIndex + 1
            local line = body.lines[lineIndex] or makeLine(content)
            body.lines[lineIndex] = line
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", content, "TOPLEFT", x, -y)
            line:SetSize(columnWidth, 18)
            local labelWidth = math.floor(columnWidth * 0.42)
            line.label:ClearAllPoints()
            line.label:SetPoint("LEFT", line, "LEFT", 4, 0)
            line.label:SetWidth(labelWidth - 4)
            line.label:SetText(data.label)
            line.value:ClearAllPoints()
            line.value:SetPoint("RIGHT", line, "RIGHT", -4, 0)
            line.value:SetWidth(columnWidth - labelWidth - 8)
            if data.copper ~= nil then
                line.value:SetFontObject("GameFontHighlightSmall")
                K.fitMoney(
                    line.value,
                    data.copper,
                    columnWidth - labelWidth - 8,
                    { signed = data.signed, estimated = data.estimated }
                )
                K.setColor(line.value, data.color or C.white)
            elseif data.text ~= nil then
                line.value:SetFontObject("GameFontHighlightSmall")
                line.value:SetText(data.text .. (data.suffix or ""))
                K.setColor(line.value, data.color or C.white)
            else
                line.value:SetText(text("abd_unknown"))
                K.setColor(line.value, C.grey)
            end
            line:Show()
            y = y + 18
        end
        heights[column] = y + 10
    end
    local used = 0
    for column = 1, columns do
        used = math.max(used, heights[column])
    end
    body.scroll.SetUsed(used)
end

-- actions
function D.Arm(row)
    local body = frame.body
    local recipeID = recipeFor(row.itemID)
    local scan = addon.auctionScan
    local open = scan and scan.open and true or false
    local function arm(id, enabled, reason, onClick)
        local button
        for _, b in ipairs(body.buttons) do
            if b.id == id then
                button = b
            end
        end
        button:SetEnabled(enabled and true or false)
        button:SetScript("OnClick", enabled and onClick or nil)
        button:SetScript("OnEnter", function(self)
            if enabled then
                return
            end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(reason, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", K.hideTooltip)
    end
    arm("recipe", recipeID ~= nil and addon.ShowRecipe ~= nil, text("abb_noRecipe"), function()
        addon.ShowRecipe(recipeID)
    end)
    local searchable = open and rawget(_G, "AuctionHouseFrame") ~= nil
    arm("search", searchable, text("abb_needAH"), function()
        local house = rawget(_G, "AuctionHouseFrame")
        local searchBar = house and house.SearchBar
        local name = assets.itemName(row.itemID)
        if searchBar and searchBar.SearchBox and name then
            searchBar.SearchBox:SetText(name)
            if searchBar.StartSearch then
                pcall(searchBar.StartSearch, searchBar)
            end
        end
    end)
    local scanning = open and scan.startList and addon.modules.enabled("scanner")
    arm("refresh", scanning and true or false, open and text("abb_noScan") or text("abb_needAH"), function()
        scan.startList({ row.itemID })
    end)
    local professionID = recipeID and addon.recipeBook.get and (addon.recipeBook.get(recipeID) or {}).professionID
    arm("plan", recipeID ~= nil and addon.PlanRecipe ~= nil, text("abb_noRecipe"), function()
        addon.PlanRecipe(recipeID, professionID)
    end)
end

-- opens (or updates) the window for one auction; `lookup(key)` gives the current row of an auction
function D.Show(key, lookup)
    if not addon.windows.moduleAvailable("auctionDetail") then
        return false
    end
    rowOf = lookup or rowOf
    D.selected = key
    if not frame then
        build()
    end
    local entry = addon.windows.entry("auctionDetail")
    if entry then
        entry.userClosed = nil
    end
    if not frame:IsShown() then
        frame:Show()
        if addon.windows.markOpened then
            addon.windows.markOpened("auctionDetail", "manual")
        end
        D.Dock()
    end
    D.Layout()
    return true
end

function D.Select(key)
    D.selected = key
    if frame and frame:IsShown() then
        D.Layout()
    end
end

function D.Close()
    if frame then
        frame:Hide()
    end
end
function D.IsShown()
    return frame ~= nil and frame:IsShown()
end

-- repaint (data changed or the shared minute timer): only while shown
function D.Refresh()
    if frame and frame:IsShown() then
        D.Layout()
    end
end
assets.onTick(function()
    D.Refresh()
end)

addon.windows.setOpener("auctionDetail", function()
    if addon.ledger and addon.ledger.show then
        addon.ledger.show("finance")
    end
end)
