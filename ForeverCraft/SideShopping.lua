local _, addon = ...
local panel, host, mode
local rows = {}

function addon.HideUnusedScrollbar(scroll)
    local function update(self)
        if self.ScrollBar then self.ScrollBar:SetShown(self:GetVerticalScrollRange() > 0.5) end
    end
    scroll:HookScript("OnScrollRangeChanged", update)
    scroll:HookScript("OnShow", update)
    update(scroll)
end

function addon.CreateMaterialBranch(parent, anchor, point)
    local stem = parent:CreateTexture(nil, "ARTWORK")
    stem:SetColorTexture(0.64, 0.48, 0.28, 0.8)
    stem:SetSize(1, 8)
    stem:SetPoint("TOPLEFT", anchor, point, -10, 0)
    local elbow = parent:CreateTexture(nil, "ARTWORK")
    elbow:SetColorTexture(0.64, 0.48, 0.28, 0.8)
    elbow:SetSize(7, 1)
    elbow:SetPoint("BOTTOMLEFT", stem, "BOTTOMLEFT")
    return stem, elbow
end

local ROW, PANEL_WIDTH, PANEL_HEIGHT, MIN_WIDTH, MIN_HEIGHT = 38, 420, 440, 340, 240

local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end

local function itemName(itemID)
    return addon.GetLoadedItemName and addon.GetLoadedItemName(itemID) or C_Item.GetItemNameByID(itemID)
end

-- One line below the list; also in the chat, so nothing is lost when the window is closed.
local function say(message)
    if panel and panel.status then panel.status:SetText(message or "") end
    if message then print("ForeverCraft: " .. message) end
end

-- Confirmed auction purchases that have not reached the bags yet: Deliveries.lua (addon.InTransit, addon.deliveries).
-- Right click on a material of the list: show the delivery status, or forget the expected delivery of this one material
-- (only that note; items, bookings and costs stay).
function addon.DeliveryStatus(itemID)
    local info = addon.deliveries.info(itemID)
    local name = itemName(itemID) or ("item:" .. itemID)
    if info.mail + info.expected + info.stale == 0 then return text("dlNone"):format(name) end
    return text("dlStatus"):format(name, info.mail, info.expected, info.stale)
end

function addon.DeliveryMenu(owner, itemID)
    if not (addon.deliveries and itemID) then return end
    local menus = rawget(_G, "MenuUtil")
    local function show() print("ForeverCraft: " .. addon.DeliveryStatus(itemID)) end
    local function reset()
        local materials, pieces = addon.deliveries.reset(itemID)
        local message = materials > 0 and text("dlResetDone"):format(materials, pieces) or text("dlResetNothing")
        print("ForeverCraft: " .. message)
    end
    if not (menus and menus.CreateContextMenu) then return show() end
    menus.CreateContextMenu(owner, function(_, root)
        if root.CreateTitle then root:CreateTitle(text("dlMenuTitle")) end
        root:CreateButton(text("dlMenuShow"), show)
        root:CreateButton(text("dlMenuReset"), reset)
    end)
end

local ordered
-- the buy view being filled in: { itemID, quantity, filled, hold, waiting }
local wanted

-- The player confirmed a purchase in Blizzard's dialog (only observed, never started here).
function addon.PurchaseConfirmed(itemID, quantity)
    wanted = nil
    ordered = { itemID = itemID, quantity = quantity, owned = C_Item.GetItemCount(itemID, false) or 0, at = time() }
end

function addon.PurchaseResult(succeeded)
    local bought = ordered
    ordered = nil
    if not bought or time() - (bought.at or 0) > 120 then return end -- an order without a result is forgotten
    if not succeeded then say(text("ahPurchaseFailed")); return end
    if addon.deliveries then addon.deliveries.purchase(bought.itemID, bought.quantity, bought.owned) end
    say(nil)
    if addon.RefreshPlanViews then addon.RefreshPlanViews() end
end

-- What the shopping list still lacks of an item right now.
local function needed(itemID)
    local _, sections = addon.GetShoppingLines(ForeverCraftShopping or {})
    local total, partial = 0, 0
    for _, section in ipairs(sections or {}) do
        for index, id in ipairs(section.itemIDs) do
            if id == itemID then total = total + section.quantities[index] end
        end
        for _, materials in pairs(section.alternativeItems or {}) do
            for _, material in ipairs(materials) do
                if material.id == itemID then partial = math.max(partial, material.quantity) end
            end
        end
    end
    return total > 0 and total or partial
end

local function nameSearch(itemID, quantity)
    local searchBar = host.SearchBar
    local name = itemName(itemID)
    if not name then say(text("ahLoading")); return end
    if not searchBar or not searchBar.StartSearch then say(text("ahUnsupported")); return end
    if host.GetCategoriesList then host:GetCategoriesList():SetSelectedCategory(nil) end
    if host.SetDisplayMode and AuctionHouseFrameDisplayMode then
        host:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
    end
    if searchBar.FilterButton and searchBar.FilterButton.Reset then searchBar.FilterButton:Reset() end
    searchBar:SetSearchText(name)
    searchBar:StartSearch()
    say(text("ahManual"):format(quantity, name))
end

-- ten seconds for the offers, three more to outlast Blizzard's own refreshes
local FILL_TICK, FILL_WAIT, FILL_HOLD = 0.25, 40, 12

local function available(itemID)
    local AH = C_AuctionHouse
    if not (AH.GetNumCommoditySearchResults and AH.GetCommoditySearchResultInfo) then return end
    local total = 0
    for index = 1, AH.GetNumCommoditySearchResults(itemID) or 0 do
        local info = AH.GetCommoditySearchResultInfo(itemID, index)
        if info then total = total + (info.quantity or 0) - (info.numOwnerItems or 0) end
    end
    return total
end

local function fullResults(itemID)
    local has = C_AuctionHouse.HasFullCommoditySearchResults
    return not has or has(itemID) and true or false
end

local function buyDisplay(itemID)
    local frame = host and host.CommoditiesBuyFrame
    if not frame or not frame:IsShown() then return end
    local display = frame.BuyDisplay
    if display and display.GetItemID and display:GetItemID() ~= itemID then return end
    return display
end

local function shownQuantity(display)
    local source = display.GetQuantitySelected and display or display.QuantityInput
    local get = source and (source.GetQuantitySelected or source.GetQuantity)
    if not get then return end
    local ok, value = pcall(get, source)
    if ok then return value end
end

-- Blizzard's offer list keeps the selected quantity and writes it into the field on every
-- refresh. So the quantity goes through the event its own input box uses; list, field and
-- prices then agree.
local function setQuantity(display, quantity)
    local mixin = AuctionHouseFrameMixin
    local event = mixin and mixin.Event and mixin.Event.CommoditiesQuantitySelectionChanged
    if event and host.TriggerEvent then return (pcall(host.TriggerEvent, host, event, quantity)) end
    if display.SetQuantitySelected then return (pcall(display.SetQuantitySelected, display, quantity)) end
    return false
end

-- Typing ends our part: the player's quantity is never overwritten.
local function watchInput(display)
    local box = display.QuantityInput and display.QuantityInput.InputBox
    if not box or not box.HookScript or box.ForeverCraftHooked then return end
    box.ForeverCraftHooked = true
    box:HookScript("OnTextChanged", function(_, userInput)
        if userInput then wanted = nil end
    end)
end

-- Looks at the buy view once. An empty or growing result list is no verdict; only the end
-- of the waiting time is. Buying stays the player's click on Blizzard's button.
local function apply(job, last)
    if wanted ~= job or job.waiting then return end
    if not host or not host:IsVisible() then wanted = nil; return end
    local display = buyDisplay(job.itemID)
    if not display then
        if job.filled then wanted = nil end
        return
    end
    watchInput(display)
    if job.filled then
        local shown = shownQuantity(display)
        -- anything but our value or Blizzard's reset to 1 was chosen by the player
        if shown and shown ~= job.filled and shown > 1 then wanted = nil
        else setQuantity(display, job.filled) end
        return
    end
    local offered = available(job.itemID)
    if offered == 0 then return end
    if offered and offered < job.quantity and not last and not fullResults(job.itemID) then return end
    local quantity = offered and math.min(job.quantity, offered) or job.quantity
    if not setQuantity(display, quantity) or (shownQuantity(display) or quantity) ~= quantity then return end
    job.filled, job.hold = quantity, FILL_HOLD
    if quantity < job.quantity then say(text("ahPartial"):format(quantity, job.quantity))
    else say(text("ahReady"):format(quantity)) end
end

local function giveUp(job)
    local AH, offered = C_AuctionHouse, available(job.itemID)
    local answered = AH.HasSearchResults and AH.HasSearchResults(AH.MakeItemKey(job.itemID))
    if offered == 0 and answered and fullResults(job.itemID) then
        say(text("ahNone"):format(itemName(job.itemID) or job.itemID))
    elseif offered and offered > 0 then
        say(text("ahManual"):format(job.quantity, itemName(job.itemID) or job.itemID))
    else
        say(text("ahNoAnswer"):format(job.quantity))
    end
end

local function watch(job, tick)
    C_Timer.After(FILL_TICK, function()
        if wanted ~= job then return end
        if job.filled then job.hold = job.hold - 1 end
        apply(job, tick >= FILL_WAIT)
        if wanted ~= job then return end
        if job.filled and job.hold <= 0 then wanted = nil
        elseif not job.filled and tick >= FILL_WAIT then
            wanted = nil
            giveUp(job)
        else watch(job, tick + 1) end
    end)
end

-- Offers arrived or changed; Blizzard's own handlers run first. Some events name no item.
function addon.AuctionResults(itemID)
    local job = wanted
    if not job or itemID and job.itemID ~= itemID then return end
    C_Timer.After(0, function() apply(job) end)
end

local function openBuyView(itemID, quantity)
    local AH = C_AuctionHouse
    if not (AH and AH.MakeItemKey and AH.GetItemKeyInfo and host.SelectBrowseResult and host.CommoditiesBuyFrame) then
        return false
    end
    local key = AH.MakeItemKey(itemID)
    local info = AH.GetItemKeyInfo(key)
    if not info then
        local job = { itemID = itemID, quantity = quantity, waiting = true }
        wanted = job
        say(text("ahLoading"))
        return true
    end
    -- a buy view that is already up would not ask for the new item
    if host.CommoditiesBuyFrame:IsShown() and host.SetDisplayMode and AuctionHouseFrameDisplayMode then
        host:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
    end
    local job = info.isCommodity and { itemID = itemID, quantity = quantity } or nil
    wanted = job
    local ok = pcall(host.SelectBrowseResult, host,
        { itemKey = key, minPrice = 0, totalQuantity = 0, containsOwnerItem = false })
    if not ok then wanted = nil; return false end
    if not job then say(text("ahSingle"))
    else
        say(text("ahSearching"))
        watch(job, 1)
    end
    return true
end

local function searchAuction(itemID)
    if InCombatLockdown() then say(text("ahCombat")); return end
    if mode ~= "auction" or not host or not host:IsVisible() then say(text("ahClosed")); return end
    local quantity = math.max(1, needed(itemID))
    if not openBuyView(itemID, quantity) then nameSearch(itemID, quantity) end
end

function addon.SideShoppingShown() return panel ~= nil and panel:IsVisible() and true or false end

function addon.CanSearchAuction()
    return mode == "auction" and host ~= nil and host:IsVisible() and true or false
end

addon.SearchAuction = searchAuction

if CreateFrame then
    local events = CreateFrame("Frame")
    addon.modules.listen("auction", events, { "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_RECEIVED",
        "COMMODITY_SEARCH_RESULTS_ADDED", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
        "ITEM_KEY_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT" })
    events:SetScript("OnEvent", function(_, event, arg)
        if event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED" then
            addon.AuctionResults(arg)
        elseif event == "COMMODITY_SEARCH_RESULTS_RECEIVED" then addon.AuctionResults()
        elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then addon.PurchaseResult(true)
        elseif event == "COMMODITY_PURCHASE_FAILED" then addon.PurchaseResult(false)
        elseif event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
            local job = wanted
            if job and job.waiting and job.itemID == arg and host and host:IsVisible() then
                wanted = nil
                openBuyView(job.itemID, job.quantity)
            end
        elseif panel and panel:IsVisible() and not panel.queued then
            panel.queued = true
            C_Timer.After(0.3, function()
                panel.queued = false
                if ForeverCraftShopping then
                    local _, sections = addon.GetShoppingLines(ForeverCraftShopping)
                    addon.RefreshSideShopping(sections)
                end
            end)
        end
    end)
    if hooksecurefunc and C_AuctionHouse and C_AuctionHouse.ConfirmCommoditiesPurchase then
        hooksecurefunc(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(itemID, quantity)
            addon.PurchaseConfirmed(itemID, quantity)
        end)
    end
end

local pendingPurchase

local function merchantOffers()
    local offers = {}
    for index = 1, GetMerchantNumItems() do
        local link = GetMerchantItemLink(index)
        local id = link and tonumber(link:match("item:(%d+)"))
        if id then
            local info = C_MerchantFrame.GetItemInfo(index)
            if info then
                local standard = info.isPurchasable and not info.hasExtendedCost and not info.currencyID
                if not offers[id] or standard and not offers[id].standard then
                    offers[id] = { index = index, info = info, standard = standard }
                end
            end
        end
    end
    return offers
end

local function purchasableQuantity(offer, missing)
    if not offer or not offer.standard then return 0 end
    local info = offer.info
    local bundle = math.max(1, info.stackCount)
    local limit = math.min(missing, GetMerchantItemMaxStack(offer.index) or 0)
    if info.numAvailable >= 0 then limit = math.min(limit, info.numAvailable) end
    if info.price > 0 then limit = math.min(limit, math.floor(GetMoney() / info.price) * bundle) end
    return math.floor(limit / bundle) * bundle
end

local function currentPurchase(row)
    if pendingPurchase or mode ~= "merchant" or not host or not host:IsVisible() then return end
    local _, sections = addon.GetShoppingLines(ForeverCraftShopping)
    local missing = 0
    for _, section in ipairs(sections) do
        if section.id == row.professionID then
            for index, id in ipairs(section.itemIDs) do
                if id == row.itemID then missing = section.quantities[index] end
            end
            break
        end
    end
    local offer = merchantOffers()[row.itemID]
    local amount = purchasableQuantity(offer, missing)
    if amount == 0 then return end
    return offer, amount, math.ceil(offer.info.price * amount / math.max(1, offer.info.stackCount))
end

local function confirmPurchase(row)
    local offer, amount, price = currentPurchase(row)
    if not offer or amount ~= row.amount or price ~= row.price then return end
    pendingPurchase = true
    BuyMerchantItem(offer.index, amount)
    C_Timer.After(0.8, function()
        pendingPurchase = false
        local _, current = addon.GetShoppingLines(ForeverCraftShopping)
        addon.RefreshSideShopping(current)
    end)
end

StaticPopupDialogs["FOREVERCRAFT_CONFIRM_MERCHANT_BUY"] = {
    text = "%s", button1 = ACCEPT, button2 = CANCEL,
    timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function(_, data) confirmPurchase(data) end,
}

local function formatMerchantPrice(copper)
    if GetMoneyString then return GetMoneyString(copper) end
    return addon.GetText().merchantPriceFallback:format(
        math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

local function buyFromList(row)
    local offer, amount, price = currentPurchase(row)
    if not offer then return end
    local name = C_Item.GetItemNameByID(row.itemID) or offer.info.name or ("#" .. row.itemID)
    local question = addon.GetText().confirmMerchantBuy:format(amount, name, formatMerchantPrice(price))
    StaticPopup_Show("FOREVERCRAFT_CONFIRM_MERCHANT_BUY", question, nil, {
        itemID = row.itemID, professionID = row.professionID, amount = amount, price = price,
    })
end

local function itemTooltip(self)
    if not self.itemID then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("item:" .. self.itemID)
    GameTooltip:Show()
end

local function makeRow()
    local row = CreateFrame("Button", nil, panel.content)
    row:SetHeight(ROW)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.line = row:CreateTexture(nil, "ARTWORK")
    row.line:SetHeight(1)
    row.line:SetPoint("BOTTOMLEFT", 4, 0)
    row.line:SetPoint("BOTTOMRIGHT", -4, 0)
    row.line:SetColorTexture(0.57, 0.41, 0.24, 0.4)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(24, 24)
    row.title = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.title:SetJustifyH("LEFT")
    row.title:SetWordWrap(false)
    row.stock = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.stock:SetJustifyH("LEFT")
    row.stock:SetWordWrap(false)
    row.branchStem, row.branchElbow = addon.CreateMaterialBranch(row, row.icon, "TOPLEFT")
    row.search = addon.ui.button(row, {})
    row.search:SetSize(34, 24)
    row.search:SetPoint("RIGHT", -4, 0)
    local lens = row.search:CreateTexture(nil, "OVERLAY")
    lens:SetSize(15, 15)
    lens:SetPoint("CENTER")
    lens:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    row.search:SetScript("OnClick", function() searchAuction(row.itemID) end)
    row.search:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(addon.GetText().searchAuction)
        GameTooltip:AddLine(text("ahSearchTip"), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row.search:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.buy = addon.ui.button(row, {})
    row.buy:SetSize(90, 24)
    row.buy:SetPoint("RIGHT", -4, 0)
    row.buy:SetScript("OnClick", function() buyFromList(row) end)
    if row.HookScript then
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:HookScript("OnClick", function(self, button)
            if button == "RightButton" and self.itemID then addon.DeliveryMenu(self, self.itemID) end
        end)
    end
    row:SetScript("OnEnter", itemTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

local function qualityColor(itemID)
    local quality = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(itemID)
    local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if color then return color.r, color.g, color.b end
    return 1, 1, 1
end

-- Second line: what lies elsewhere and is not at hand, and what was bought but not arrived.
local function stockLine(itemID)
    local parts = {}
    local cross = not ForeverCraftDB or ForeverCraftDB.shoppingCrossCharacter ~= false
    if cross and addon.inventory then
        local _, bank, others = addon.inventory.stock(itemID)
        if (bank or 0) > 0 then parts[#parts + 1] = text("ahBank"):format(bank) end
        if (others or 0) > 0 then parts[#parts + 1] = text("ahOthers"):format(others) end
    end
    local delivery = addon.deliveries and addon.deliveries.info(itemID) or { mail = 0, expected = 0, stale = 0 }
    if delivery.mail > 0 then parts[#parts + 1] = text("dlMail"):format(delivery.mail) end
    if delivery.expected > 0 then parts[#parts + 1] = text("ahTransit"):format(delivery.expected) end
    if delivery.stale > 0 then parts[#parts + 1] = text("dlStaleShort"):format(delivery.stale) end
    return table.concat(parts, "  ·  ")
end

function addon.RefreshSideShopping(sections)
    if not panel or not panel:IsVisible() then return end
    local L = addon.GetText()
    panel:SetTitle(addon.HeaderTitle(L.sideShopping))
    local count = 0
    local offers = mode == "merchant" and merchantOffers() or {}
    -- entry = { heading, icon } or { itemID, quantity, indent } or { note }
    local function addRow(entry)
        count = count + 1
        local row = rows[count] or makeRow()
        rows[count] = row
        local itemID = entry.itemID
        row.itemID, row.professionID = itemID, entry.professionID
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -(count - 1) * ROW)
        row:SetPoint("TOPRIGHT", panel.content, "TOPRIGHT", 0, -(count - 1) * ROW)
        local indent = entry.indent and 22 or 4
        local icon = entry.icon or itemID and select(5, C_Item.GetItemInfoInstant(itemID))
            or itemID and "Interface\\Icons\\INV_Misc_QuestionMark"
        row.icon:SetShown(icon ~= nil)
        row.icon:SetTexture(icon)
        row.icon:ClearAllPoints()
        row.icon:SetPoint("LEFT", indent, 0)
        row.branchStem:SetShown(entry.indent == true)
        row.branchElbow:SetShown(entry.indent == true)
        local offer = itemID and offers[itemID]
        local buying = mode == "merchant" and itemID ~= nil and not entry.indent
        local searchable = mode == "auction" and itemID ~= nil
        local right = buying and -100 or searchable and -46 or -6
        local left = icon and indent + 32 or 6
        local second = itemID and stockLine(itemID) or ""
        local title = entry.heading or entry.note
        if itemID then
            title = "|cffffffff" .. entry.quantity .. " ×|r " .. (itemName(itemID) or text("ahLoading"))
        end
        row.title:SetFontObject(entry.heading and "GameFontNormal" or "GameFontHighlight")
        row.title:SetText(title or "")
        row.title:ClearAllPoints()
        row.title:SetPoint("LEFT", left, second ~= "" and 7 or 0)
        row.title:SetPoint("RIGHT", row, "RIGHT", right, second ~= "" and 7 or 0)
        row.stock:SetShown(second ~= "")
        row.stock:SetText(second)
        row.stock:ClearAllPoints()
        row.stock:SetPoint("LEFT", left, -9)
        row.stock:SetPoint("RIGHT", row, "RIGHT", right, -9)
        if entry.heading then row.title:SetTextColor(1, 0.82, 0)
        elseif buying and (not offer or offer.info.numAvailable == 0) then row.title:SetTextColor(0.48, 0.46, 0.43)
        elseif itemID then row.title:SetTextColor(qualityColor(itemID))
        else row.title:SetTextColor(0.78, 0.66, 0.49) end
        local canBuy = buying and purchasableQuantity(offer, entry.quantity) or 0
        row.buy:SetShown(buying)
        row.buy:SetText(canBuy > 0 and L.buyQuantity:format(canBuy) or L.buyUnavailable)
        row.buy:SetEnabled(canBuy > 0 and not pendingPurchase)
        row.search:SetShown(searchable)
        row.search:SetEnabled(searchable)
        row:Show()
    end

    for _, section in ipairs(sections or {}) do
        local icon = section.id > 0 and C_TradeSkillUI.GetTradeSkillTexture(section.id)
        addRow({ heading = section.name, icon = icon or "Interface\\Icons\\INV_Misc_Bag_10" })
        for index, itemID in ipairs(section.itemIDs) do
            addRow({ itemID = itemID, quantity = section.quantities[index], professionID = section.id })
            local materials = section.alternativeItems and section.alternativeItems[index]
            if materials and #materials > 0 then
                for _, material in ipairs(materials) do
                    addRow({ itemID = material.id, quantity = material.quantity, indent = true })
                end
            elseif section.alternatives and section.alternatives[index] then
                addRow({ note = section.alternatives[index], indent = true })
            end
        end
    end
    panel.emptyText:SetText(L.sideShoppingEmpty or "")
    panel.emptyText:SetShown(count == 0)
    for index = count + 1, #rows do rows[index]:Hide() end
    panel.content:SetHeight(math.max(1, count * ROW))
    local insetHeight = panel.inset:GetHeight() or 0
    local used = count > 0 and count * ROW or (panel.emptyText:GetStringHeight() or 0) + 12
    panel.art.Layout(panel.inset:GetWidth(), insetHeight, { free = insetHeight - 6 - used - 8 })
    panel.scroll:SetVerticalScroll(math.min(panel.scroll:GetVerticalScroll(), panel.scroll:GetVerticalScrollRange()))
end

local function saved()
    ForeverCraftDB = ForeverCraftDB or {}
    ForeverCraftDB.sideShopping = ForeverCraftDB.sideShopping or {}
    return ForeverCraftDB.sideShopping
end

local function createPanel()
    panel = CreateFrame("Frame", nil, UIParent, "PortraitFrameTemplate")
    addon.AddSettingsGear(panel)
    panel:Hide()
    panel:SetSize(PANEL_WIDTH, PANEL_HEIGHT)
    addon.ui.brandPortrait(panel)
    panel:SetFrameStrata("DIALOG")
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    -- moved and sized by the player; both are remembered
    panel:SetMovable(true)
    panel:SetResizable(true)
    if panel.SetResizeBounds then panel:SetResizeBounds(MIN_WIDTH, MIN_HEIGHT, 700, 900) end
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", panel.StartMoving)
    -- the position belongs to the window manager (Layout.lua); the size stays here
    local function remember()
        panel:StopMovingOrSizing()
        local place = saved()
        place.width, place.height = panel:GetWidth(), panel:GetHeight()
    end

    local inset = CreateFrame("Frame", nil, panel)
    inset:SetPoint("TOPLEFT", 8, -51)
    inset:SetPoint("BOTTOMRIGHT", -8, 26)
    local base = inset:CreateTexture(nil, "BACKGROUND")
    base:SetAllPoints()
    base:SetColorTexture(33 / 255, 25 / 255, 19 / 255, 1)
    -- the list's motif (crates and bag at the merchant, hammer and coins at the auction house), bottom right, only
    -- below the last row (RefreshSideShopping lays it out); the scan footer has no art of its own
    panel.art = addon.ui.motif(inset, "sidePanel", { manual = true })
    -- the empty list explains itself on several lines, in a readable light colour (not a cut-off single row)
    panel.emptyText = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    panel.emptyText:SetPoint("TOPLEFT", 10, -12)
    panel.emptyText:SetPoint("RIGHT", inset, "RIGHT", -12, 0)
    panel.emptyText:SetJustifyH("LEFT")
    panel.emptyText:SetWordWrap(true)
    panel.emptyText:SetTextColor(0.92, 0.86, 0.74)
    panel.emptyText:Hide()
    panel.status = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.status:SetPoint("BOTTOMLEFT", 12, 9)
    panel.status:SetPoint("BOTTOMRIGHT", -26, 9)
    panel.status:SetJustifyH("LEFT")
    panel.status:SetWordWrap(false)
    local grip = CreateFrame("Button", nil, panel)
    panel.grip = grip
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -4, 4)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() panel:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", remember)
    -- hidden while the corner is held (merchant closed): the client's own sizing ends with the window
    panel:HookScript("OnHide", function() pcall(panel.StopMovingOrSizing, panel) end)

    local scroll = CreateFrame("ScrollFrame", nil, inset, "UIPanelScrollFrameTemplate")
    panel.scroll = scroll
    scroll:SetPoint("TOPLEFT", 4, -6)
    scroll:SetPoint("BOTTOMRIGHT", -21, 5)
    local content = CreateFrame("Frame", nil, scroll)
    panel.content = content
    content:SetSize(PANEL_WIDTH - 45, 1)
    scroll:SetScrollChild(content)
    addon.HideUnusedScrollbar(scroll)
    scroll:HookScript("OnSizeChanged", function(self) content:SetWidth(self:GetWidth()) end)

    -- the auction house scan sits in a fixed footer under the material rows (AuctionScan.lua keeps text and state)
    panel.inset = inset
    -- one complete window in front or behind the other addon windows (see ui.windowStack)
    if addon.ui and addon.ui.windowStack then addon.ui.windowStack(panel) end
    -- docked: beside the merchant / auction house window; free: where the player put it (window manager)
    addon.windows.attach("sideShopping", panel, { onPlace = function(left, top)
        panel:ClearAllPoints()
        if left and top then
            local scale = panel:GetScale() or 1
            panel:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / scale, top / scale)
            return
        end
        local owner = host
        if not owner then panel:SetPoint("CENTER") return end
        local ownerScale = owner:GetEffectiveScale() / UIParent:GetEffectiveScale()
        local right = (owner:GetRight() or 0) * ownerScale
        local ownerLeft = (owner:GetLeft() or 0) * ownerScale
        local need = (panel:GetWidth() + 8) * (panel:GetScale() or 1)
        if UIParent:GetWidth() - right < need and ownerLeft > UIParent:GetWidth() - right then
            panel:SetPoint("TOPRIGHT", owner, "TOPLEFT", -8, 0)
        else
            panel:SetPoint("TOPLEFT", owner, "TOPRIGHT", 8, 0)
        end
    end })
    if addon.auctionScan and addon.ActionButton then
        local footer = addon.auctionScan.buildFooter(panel)
        panel.scanFooter = footer
        footer:SetPoint("BOTTOMLEFT", 10, 28)
        footer:SetPoint("BOTTOMRIGHT", -10, 28)
        footer:Hide()
    end
end

-- The footer only exists at the auction house; the material rows keep the rest of the height.
local function applyMode(kind)
    local footer = panel.scanFooter
    local showFooter = footer ~= nil and kind == "auction"
    local lift = showFooter and addon.auctionScan.FOOTER_HEIGHT + 6 or 0
    panel.inset:ClearAllPoints()
    panel.inset:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -51)
    panel.inset:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -8, 26 + lift)
    if footer then footer:SetShown(showFooter) end
    local minHeight = MIN_HEIGHT + lift
    if panel.SetResizeBounds then panel:SetResizeBounds(MIN_WIDTH, minHeight, 700, 900) end
    if (panel:GetHeight() or 0) < minHeight then panel:SetHeight(minHeight) end
end

function addon.OpenSideShopping(kind)
    local owner = kind == "auction" and _G.AuctionHouseFrame or kind == "merchant" and _G.MerchantFrame
    if not owner or not owner:IsVisible() then return false end
    if not panel then createPanel() end
    if not owner.ForeverCraftSideShoppingHook then
        owner.ForeverCraftSideShoppingHook = true
        owner:HookScript("OnHide", function(self)
            if host == self then panel:Hide() end
        end)
    end
    host, mode = owner, kind
    if panel and panel.art then panel.art.Set(kind == "auction" and "auctionHouse" or "sidePanel") end
    panel.status:SetText("")
    local place = saved()
    panel:SetSize(math.max(MIN_WIDTH, place.width or PANEL_WIDTH), math.max(MIN_HEIGHT, place.height or PANEL_HEIGHT))
    -- a position kept by an older version becomes the free position of the layout, once
    if place.left and place.top and not place.layoutMigrated then
        place.layoutMigrated = true
        addon.windows.importLegacy("sideShopping", place.left, place.top)
    end
    applyMode(kind)
    addon.windows.apply("sideShopping")
    panel:Show()
    return true
end

function addon.CloseSideShopping(kind)
    if panel and mode == kind then panel:Hide() end
    if kind == "merchant" then StaticPopup_Hide("FOREVERCRAFT_CONFIRM_MERCHANT_BUY") end
end

-- switching the merchant or auction house integration off closes its list at once
addon.modules.hooks("merchant", nil, function() addon.CloseSideShopping("merchant") end)
addon.modules.hooks("auction", nil, function() addon.CloseSideShopping("auction") end)
