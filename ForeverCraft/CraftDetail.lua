local _, addon = ...

-- 0.1.231: the calculation of one recipe in its own window (materials, economics, data quality, actions). It shows
-- exactly what CraftProfit.calc returned; nothing is calculated here.
local D = {}
addon.craftDetail = D
local M, B = addon.craftProfit, addon.craftBoard
local ui, K = addon.ui, addon.fin
local L, C = K.L, K.c
local text = K.text

D.recipeID = nil
local frame
local ACTIONS = { "recipe", "plan", "shop", "search", "materials", "sell" }
local ACTION_TEXT = {
    recipe = "cb_aRecipe", plan = "cb_aPlan", shop = "cb_aShop", search = "cb_aSearch",
    materials = "cb_aMaterials", sell = "cb_aSell",
}
local ROW = 22

local function current()
    if not D.recipeID then return nil end
    return M.get(D.recipeID, M.env.currentKey())
end

local function colorText(color, value)
    return ("|cff%02x%02x%02x%s|r"):format(math.floor(color[1] * 255 + 0.5), math.floor(color[2] * 255 + 0.5),
        math.floor(color[3] * 255 + 0.5), value)
end

-- the material rows and the economic lines the window shows, as plain data (the tests read this too) -----------
function D.model(res)
    local out = { materials = {}, lines = {}, trace = nil }
    for _, reagent in ipairs(res.reagents or {}) do
        out.materials[#out.materials + 1] = {
            itemID = reagent.itemID, need = reagent.quantity, have = reagent.have, missing = reagent.missing,
            unit = reagent.unit, total = reagent.total, source = reagent.source, complete = reagent.complete,
            quote = reagent.quote, age = reagent.age, buy = reagent.buy,
        }
    end
    local lines = out.lines
    local function add(label, copper, color, extra)
        lines[#lines + 1] = { label = label, copper = copper, color = color, extra = extra }
    end
    local owned = res.materialValue and res.purchase and res.materialValue - res.purchase or nil
    add(text("cb_eSellUnit"), res.sellUnit)
    add(text("cb_dOutput"), nil, nil, res.outputQty and tostring(res.outputQty) or "?")
    add(text("cb_eGross"), res.gross)
    add(text("cb_eFee"), res.fee, nil, res.feeEstimated and text("cb_eNoFeeExact") or nil)
    add(text("cb_eNet"), res.net)
    add(text("cb_eMaterial"), res.materialValue)
    add(text("cb_eOwned"), owned)
    add(text("cb_eBuy"), res.purchase)
    local marker = res.profit == nil and "[!]" or res.profit > 0 and "[+]" or res.profit < 0 and "[-]" or "[!]"
    add(text("cb_eProfit"), res.profit, res.profit and K.signColor(res.profit) or C.grey, marker)
    add(text("cb_eProfitItem"), res.profitPerItem, res.profitPerItem and K.signColor(res.profitPerItem) or C.grey)
    local roiText = res.roi and ("%.2f %%"):format(res.roi) or "-"
    add(text("cb_eRoi"), nil, res.roi and K.signColor(res.roi) or C.grey, roiText)
    add(text("cb_eBreak"), res.breakEven)
    add(text("cb_eMaxMat"), res.maxMaterial)
    add(text("cb_eInflow"), res.netInflow)
    add(text("cb_eDirect"), res.directSale)
    add(text("cb_eAdvantage"), res.advantage, res.advantage and K.signColor(res.advantage) or C.grey)
    add(text("cb_eMarketQty"), nil, nil, res.marketQty and tostring(res.marketQty) or "-")
    add(text("cb_eHistory"), res.history)
    add(text("cb_eCanCraft"), nil, nil, tostring(res.canCraft or 0))
    add(text("cb_eMaterialAge"), nil, nil, res.materialAge and B.ageText(res.materialAge) or text("cb_ageNone"))
    add(text("cb_eSellAge"), nil, nil, res.sellAge and B.ageText(res.sellAge) or text("cb_ageNone"))
    if res.gross and res.fee and res.net and res.materialValue and res.profit then
        out.trace = ("%s - %s = %s;  %s - %s = %s"):format(B.coin(res.gross), B.coin(res.fee), B.coin(res.net),
            B.coin(res.net), B.coin(res.materialValue), B.coin(res.profit, true))
    end
    return out
end

local function materialTip(owner, entry)
    local lines = {}
    if entry.quote and entry.quote.levels and #entry.quote.levels > 0 then
        lines[#lines + 1] = "|cffffd100" .. text("cb_dTipLevels") .. "|r"
        for index, level in ipairs(entry.quote.levels) do
            if index > 8 then break end
            lines[#lines + 1] = { tostring(level.quantity or 0) .. " x", B.coin(level.unit) }
        end
        if entry.quote.average then lines[#lines + 1] = { text("cb_dTipAverage"), B.coin(entry.quote.average) } end
        local removed = entry.quote.ownRemoved or 0
        if removed > 0 then lines[#lines + 1] = text("cb_dTipOwnRemoved", removed) end
        if entry.quote.missing and entry.quote.missing > 0 then
            lines[#lines + 1] = text("cb_dTipShort", entry.quote.evaluated or 0, entry.need)
        end
    elseif not entry.complete then
        lines[#lines + 1] = text("cb_dNoPrice")
    end
    if entry.age then
        lines[#lines + 1] = text("cb_agePrefix", B.ageText(entry.age) .. " (" .. (B.ageTier(entry.age)) .. ")")
    end
    K.tooltip(owner, B.itemName(entry.itemID), lines, "ANCHOR_RIGHT")
end

-- the window ----------------------------------------------------------------------------------------------------
local body

local function makeMaterialRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:EnableMouse(true)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 0, 0)
    row.name = ui.text(row, "GameFontHighlightSmall", "LEFT")
    row.name:SetWordWrap(false)
    row.name.truncates = true
    row.cells = {}
    for _, id in ipairs({ "need", "have", "missing", "unit", "total", "source" }) do
        row.cells[id] = ui.text(row, "GameFontHighlightSmall", id == "source" and "LEFT" or "RIGHT")
        row.cells[id]:SetWordWrap(false)
    end
    row:SetScript("OnEnter", function(self) if self.entry then materialTip(self, self.entry) end end)
    row:SetScript("OnLeave", K.hideTooltip)
    return row
end

local function makeLine(parent)
    local line = CreateFrame("Frame", nil, parent)
    line.label = ui.text(line, "GameFontDisableSmall", "LEFT", C.muted)
    line.label:SetWordWrap(false)
    line.label.truncates = true
    line.value = ui.text(line, "GameFontHighlightSmall", "RIGHT")
    line.value:SetWordWrap(false)
    return line
end

local function build()
    frame = CreateFrame("Frame", "ForeverCraftCraftDetailFrame", UIParent, "PortraitFrameTemplate")
    D.frame = frame
    frame:SetSize(520, 600)
    frame:SetPoint("CENTER", 300, 0)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    tinsert(UISpecialFrames, "ForeverCraftCraftDetailFrame")
    body = CreateFrame("Frame", nil, frame)
    body:SetPoint("TOPLEFT", 12, -62)
    body:SetPoint("BOTTOMRIGHT", -12, 12)
    frame.body = body

    body.icon = body:CreateTexture(nil, "ARTWORK")
    body.icon:SetSize(L.iconLarge + 8, L.iconLarge + 8)
    body.icon:SetPoint("TOPLEFT", 0, 0)
    body.name = ui.heading(body, "GameFontNormalLarge")
    body.name:SetPoint("TOPLEFT", body.icon, "TOPRIGHT", 8, -2)
    body.name:SetWordWrap(false)
    body.name.truncates = true
    body.sub = ui.text(body, "GameFontHighlightSmall", "LEFT", C.muted)
    body.sub:SetPoint("TOPLEFT", body.name, "BOTTOMLEFT", 0, -3)
    body.sub:SetWordWrap(true)
    body.sub:SetMaxLines(2)
    body.sub:SetJustifyV("TOP")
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
    body.matHeading = ui.heading(body.scroll.content, "GameFontNormal")
    body.matHeading:SetText(text("cb_dMaterials"))
    body.matHead = makeMaterialRow(body.scroll.content)
    body.matHead.icon:Hide()
    body.matRows = {}
    body.ecoHeading = ui.heading(body.scroll.content, "GameFontNormal")
    body.ecoHeading:SetText(text("cb_dEconomy"))
    body.lines = {}
    body.traceHeading = ui.text(body.scroll.content, "GameFontDisableSmall", "LEFT", C.muted)
    body.trace = ui.text(body.scroll.content, "GameFontHighlightSmall", "LEFT")
    body.trace:SetWordWrap(true)
    body.qualityHeading = ui.heading(body.scroll.content, "GameFontNormal")
    body.quality = ui.text(body.scroll.content, "GameFontHighlightSmall", "LEFT")
    body.quality:SetWordWrap(true)
    body.empty = ui.text(body, "GameFontHighlight", "CENTER", C.muted)
    body.empty:SetWordWrap(true)
    body.buttons = {}
    for _, id in ipairs(ACTIONS) do
        local button = ui.button(body, { kind = id == "recipe" and "primary" or "secondary" })
        button.id = id
        body.buttons[#body.buttons + 1] = button
        button:SetScript("OnClick", function() D.Act(id) end)
    end

    addon.windows.attach("craftDetail", frame, {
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
            if frame.dock then frame.dock.Refresh() end
            if addon.windows.isDocked("craftDetail") then D.Dock() end
        end,
    })
    ui.brandPortrait(frame)
    B.dockButton(frame, "craftDetail", nil, nil)
    frame:SetScript("OnSizeChanged", function() if frame:IsShown() then D.Layout() end end)
    frame:HookScript("OnShow", function()
        frame.dock.Refresh()
        D.Layout()
    end)
    frame:HookScript("OnHide", function() D.recipeID = nil end)
    -- a new frame is shown already: hidden once, so that the first Show runs OnShow (the hide is not a player's close)
    frame:Hide()
    local entry = addon.windows.entry("craftDetail")
    if entry then entry.userClosed = nil end
end

-- docked: right of the auction house window, left of it when the right side has no room
function D.Dock()
    if not frame then return end
    local host = B.frame
    frame:ClearAllPoints()
    if host and host:IsShown() then
        local hostScale, scale = host:GetEffectiveScale() or 1, frame:GetEffectiveScale() or 1
        local right = (host:GetRight() or 0) * hostScale
        local room = (UIParent:GetRight() or UIParent:GetWidth() or 0) * (UIParent:GetEffectiveScale() or 1) - right
        local need = (frame:GetWidth() or 520) * scale
        if room >= need + 6 or (host:GetLeft() or 0) * hostScale < need then
            frame:SetPoint("TOPLEFT", host, "TOPRIGHT", 4, 0)
        else
            frame:SetPoint("TOPRIGHT", host, "TOPLEFT", -4, 0)
        end
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 300, 0)
    end
end

function D.Layout()
    if not (frame and frame:IsShown()) then return end
    local res = current()
    local width, height = frame:GetWidth() - 24, frame:GetHeight() - 74
    frame:SetTitle(addon.HeaderTitle and addon.HeaderTitle(text("winCraftDetail")) or text("winCraftDetail"))
    local shown = res ~= nil
    for _, button in ipairs(body.buttons) do button:SetShown(shown) end
    body.scroll.frame:SetShown(shown)
    body.icon:SetShown(shown)
    body.name:SetShown(shown)
    body.sub:SetShown(shown)
    body.empty:SetShown(not shown)
    if not shown then
        body.empty:ClearAllPoints()
        body.empty:SetPoint("CENTER", body, "CENTER", 0, 20)
        body.empty:SetWidth(math.max(120, width - 40))
        body.empty:SetText(text("cb_dNoRecipe"))
        return
    end
    local headerHeight = L.iconLarge + 36
    local getIcon = C_Item and C_Item.GetItemIconByID
    body.icon:SetTexture(res.itemID and getIcon and getIcon(res.itemID) or "Interface\\Icons\\INV_Misc_QuestionMark")
    body.hit.itemID = res.itemID
    body.name:SetWidth(math.max(60, width - L.iconLarge - 20))
    body.name:SetText(B.recipeName(res))
    local tradeKey = res.tradeable == "yes" and "cb_dTradeable" or res.tradeable == "no" and "cb_dNotTradeable"
        or "cb_dTradeUnknown"
    local qualityLabel = text("cb_cQualityFull") .. ": " .. B.qualityText(res.quality)
    local parts = { B.professionName(res.professionID),
        text("cb_rowOutput", res.outputQty and tostring(res.outputQty) or "?"), text(tradeKey),
        colorText(B.qualityColor(res.quality), qualityLabel) }
    if res.cooldown and res.cooldown > 0 then
        parts[#parts + 1] = text("cb_dCooldown") .. ": " .. B.ageText(res.cooldown)
    elseif B.hasCooldown(res) then
        parts[#parts + 1] = text("cb_dCooldown") .. ": ?" -- the client showed one, its length is not known
    end
    body.sub:SetWidth(math.max(60, width - L.iconLarge - 20))
    body.sub:SetHeight(28)
    body.sub:SetText(table.concat(parts, "  |  "))

    -- the action buttons, at the bottom: as many in a row as fit
    local columns = width >= 560 and 3 or 2
    local buttonWidth
    local function measure()
        buttonWidth = math.floor((width - (columns - 1) * L.gap) / columns)
        local widest = 0
        for _, button in ipairs(body.buttons) do
            button:SetText(text(ACTION_TEXT[button.id]))
            button:SetWidth(buttonWidth)
            widest = math.max(widest, button:GetWidth())
        end
        return widest <= buttonWidth + 0.5
    end
    while not measure() and columns > 1 do columns = columns - 1 end
    if columns == 1 then measure() end
    local buttonRows = math.ceil(#body.buttons / columns)
    for index, button in ipairs(body.buttons) do
        local column, line = (index - 1) % columns, math.floor((index - 1) / columns)
        button:ClearAllPoints()
        button:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", column * (buttonWidth + L.gap), (buttonRows - 1 - line) * 26)
        button:SetHeight(22)
        local open = addon.auctionScan and addon.auctionScan.open
        local needsAH = button.id == "search" or button.id == "materials" or button.id == "sell"
        button:SetEnabled(not needsAH or open == true)
        button:SetDisabledReason(text("cb_openAH"))
    end
    local buttonsHeight = buttonRows * 26

    -- scroll area between the header and the buttons
    local areaTop = headerHeight + 6
    local areaHeight = math.max(60, height - areaTop - buttonsHeight - 8)
    local content = body.scroll.content
    local contentWidth = body.scroll.Layout(width, areaHeight, areaTop)
    local model = D.model(res)
    local y = 0
    body.matHeading:ClearAllPoints()
    body.matHeading:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
    y = y + 22

    -- material columns
    local showSource = contentWidth >= 520
    local fixed = { need = 38, have = 38, missing = 48, unit = 72, total = 80, source = showSource and 56 or 0 }
    local order = { "need", "have", "missing", "unit", "total", "source" }
    local nameWidth = contentWidth - 22 - 6
    for _, id in ipairs(order) do
        if fixed[id] > 0 then nameWidth = nameWidth - fixed[id] - 6 end
    end
    nameWidth = math.max(60, nameWidth)
    local function place(row, header)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        row:SetSize(contentWidth, ROW)
        row.name:ClearAllPoints()
        row.name:SetPoint("LEFT", row, "LEFT", header and 0 or 22, 0)
        row.name:SetWidth(nameWidth)
        local x = (header and 0 or 22) + nameWidth + 6
        for _, id in ipairs(order) do
            local cell = row.cells[id]
            cell:SetShown(fixed[id] > 0)
            if fixed[id] > 0 then
                cell:ClearAllPoints()
                cell:SetPoint("LEFT", row, "LEFT", x, 0)
                cell:SetWidth(fixed[id])
                x = x + fixed[id] + 6
            end
        end
    end
    local head = body.matHead
    place(head, true)
    head.name:SetText(text("cb_cItem"))
    head.name:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    for id, key in pairs({ need = "cb_dNeed", have = "cb_dHave", missing = "cb_dMissing", unit = "cb_dUnit",
        total = "cb_dTotal", source = "cb_dSource" }) do
        head.cells[id]:SetText(text(key))
        head.cells[id]:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    end
    y = y + ROW
    for index, entry in ipairs(model.materials) do
        local row = body.matRows[index]
        if not row then
            row = makeMaterialRow(content)
            body.matRows[index] = row
        end
        row.entry = entry
        place(row, false)
        row.icon:SetTexture(getIcon and getIcon(entry.itemID) or "Interface\\Icons\\INV_Misc_QuestionMark")
        row.name:SetText(B.itemName(entry.itemID))
        row.cells.need:SetText(tostring(entry.need))
        row.cells.have:SetText(tostring(entry.have or 0))
        local missing = entry.missing or 0
        row.cells.missing:SetText(tostring(missing))
        local c = missing > 0 and C.orange or C.green
        row.cells.missing:SetTextColor(c[1], c[2], c[3])
        row.cells.unit:SetText(entry.unit and B.coinShort(entry.unit) or colorText(C.grey, text("cb_dNoPrice")))
        row.cells.total:SetText(entry.total and B.coinShort(entry.total) or colorText(C.grey, text("cb_dNoPrice")))
        row.cells.source:SetText(entry.source == "vendor" and text("cb_srcVendor")
            or entry.source == "market" and text("cb_srcMarket") or text("cb_srcNone"))
        row:Show()
        y = y + ROW
    end
    for index = #model.materials + 1, #body.matRows do body.matRows[index]:Hide() end
    y = y + 8

    -- economics: label left, value right
    body.ecoHeading:ClearAllPoints()
    body.ecoHeading:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
    y = y + 22
    for index, entry in ipairs(model.lines) do
        local line = body.lines[index]
        if not line then
            line = makeLine(content)
            body.lines[index] = line
        end
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        line:SetSize(contentWidth, 18)
        line.value:ClearAllPoints()
        line.value:SetPoint("RIGHT", line, "RIGHT", 0, 0)
        line.value:SetWidth(math.floor(contentWidth * 0.5))
        line.label:ClearAllPoints()
        line.label:SetPoint("LEFT", line, "LEFT", 0, 0)
        line.label:SetWidth(math.floor(contentWidth * 0.5) - 6)
        line.label:SetText(entry.label)
        local value = entry.copper ~= nil and B.coin(entry.copper, entry.label == text("cb_eProfit")) or entry.extra
        if entry.copper ~= nil and entry.extra then value = entry.extra .. " " .. value end
        value = value or colorText(C.grey, text("cb_unknownValue"))
        line.value:SetText(entry.color and colorText(entry.color, value) or value)
        line:Show()
        y = y + 18
    end
    for index = #model.lines + 1, #body.lines do body.lines[index]:Hide() end
    y = y + 8

    body.traceHeading:ClearAllPoints()
    body.traceHeading:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
    body.traceHeading:SetText(text("cb_dTrace"))
    body.traceHeading:SetShown(model.trace ~= nil)
    body.trace:SetShown(model.trace ~= nil)
    if model.trace then
        y = y + 16
        body.trace:ClearAllPoints()
        body.trace:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        body.trace:SetWidth(contentWidth)
        body.trace:SetText(model.trace)
        y = y + math.max(14, body.trace:GetStringHeight() or 14) + 8
    end

    -- data quality with its reasons
    body.qualityHeading:ClearAllPoints()
    body.qualityHeading:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
    body.qualityHeading:SetText(text("cb_cQualityFull"))
    y = y + 22
    local quality = {}
    for _, line in ipairs(B.qualityLines(res)) do
        if type(line) == "table" then
            line = line[1] .. ": " .. colorText(B.qualityColor(res.quality), line[2])
        end
        quality[#quality + 1] = line
    end
    body.quality:ClearAllPoints()
    body.quality:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
    body.quality:SetWidth(contentWidth)
    body.quality:SetText(table.concat(quality, "\n"))
    y = y + math.max(14, body.quality:GetStringHeight() or 14) + 8
    body.scroll.SetUsed(y)
end

function D.Refresh()
    if frame and frame:IsShown() then D.Layout() end
end

function D.Show(recipeID)
    if not addon.modules.enabled("auctionhouse") then return end
    if not frame then build() end
    D.recipeID = recipeID
    if not frame:IsShown() then
        addon.windows.markOpened("craftDetail", "manual")
        frame:Show()
    else
        D.Layout()
    end
end

function D.Hide()
    if frame then frame:Hide() end
end

-- the actions of the buttons ----------------------------------------------------------------------------------
function D.Act(id)
    local res = current()
    if not res then return end
    if id == "recipe" then
        B.openRecipe(res.recipeID)
    elseif id == "plan" then
        B.plan(res.recipeID)
    elseif id == "shop" then
        B.shop(res.recipeID)
    elseif id == "search" then
        B.searchItem(res.itemID)
    elseif id == "materials" then
        B.refreshItems(B.itemsOf({ { reagents = res.reagents } }))
    elseif id == "sell" then
        B.refreshItems(res.itemID and { res.itemID } or {})
    end
end

if addon.windows and addon.windows.setOpener then
    addon.windows.setOpener("craftDetail", function()
        if D.recipeID then D.Show(D.recipeID) end
    end)
end
