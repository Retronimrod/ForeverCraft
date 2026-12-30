local _, addon = ...

-- 0.1.231: the auction house window. "Crafting" shows which recipes pay off (the figures come from CraftProfit.lua,
-- the prices from the existing price book); "My auctions" is the page of the finance window, shown here too.
-- build(parent) makes the crafting page; the window around it is made on first use (B.show).
local B = {}
addon.craftBoard = B
local M = addon.craftProfit
local ui, K = addon.ui, addon.fin
local L, C = K.L, K.c
local text = K.text

B.fallback = {}
local function prefs()
    local profile = addon.profile
    local section = profile and profile.section and profile.section("craftBoard")
    return section or B.fallback
end

local function coin(copper, signed)
    if copper == nil then return text("cb_unknownValue") end
    return addon.assets and addon.assets.coin and addon.assets.coin(copper, signed) or tostring(copper)
end
B.coin = coin

-- the same for narrow cells: very large amounts show their gold only
function B.coinShort(copper, signed)
    if copper ~= nil and math.abs(copper) >= 100000000 then
        local gold = math.floor(math.abs(copper) / 10000)
        return ("%s|cffffd100%dg|r"):format(copper < 0 and "-" or (signed and "+" or ""), gold)
    end
    return coin(copper, signed)
end

-- Filter and sort (kept in the profile) -----------------------------------------------------------------------
local QUALITY_CHOICES = { "any", "low", "medium", "high" }
local PROFIT_CHOICES = { 0, 10000, 100000, 500000, 1000000 }
local ROI_CHOICES = { 0, 5, 10, 25, 50 }
local CAPITAL_CHOICES = { 0, 100000, 500000, 1000000, 5000000 }
local AGE_CHOICES = { 0, 1800, 7200, 21600 }

local function overrides()
    local p = prefs()
    p.f = p.f or {}
    return p.f
end

function B.filter()
    local o = prefs().f or {}
    local f = M.defaultFilter()
    f.text = (o.text or ""):lower()
    f.scope = o.learned == false and "professions" or "learned"
    f.profitable = o.profitable ~= false
    f.tradeable = o.tradeable ~= false
    f.incomplete = o.incomplete == true
    f.craftable = o.craftable == true or nil
    f.professionID = o.professionID
    f.class = o.class
    f.minProfit = o.minProfit
    f.minRoi = o.minRoi
    f.maxCapital = o.maxCapital
    f.maxAge = o.maxAge
    local q = o.minQuality or "medium"
    f.minQuality = q ~= "any" and q or nil
    return f
end

function B.sortState()
    local p = prefs()
    local key = p.sort or "profit"
    local desc = p.desc
    if desc == nil then desc = key ~= "name" and key ~= "profession" end
    return key, desc
end

-- how many of the filters in the menu differ from the defaults
local function menuCount(f)
    local n = 0
    for _, field in ipairs({ "minProfit", "minRoi", "maxCapital", "maxAge" }) do
        if f[field] then n = n + 1 end
    end
    if f.incomplete then n = n + 1 end
    if f.minQuality ~= "medium" then n = n + 1 end
    return n
end
B.menuCount = menuCount

-- Texts that belong to the figures -------------------------------------------------------------------------------
local function ageText(seconds)
    if seconds == nil then return text("cb_ageNone") end
    if seconds < 3600 then return text("cb_ageMin", math.max(1, math.floor(seconds / 60))) end
    if seconds < 86400 then return text("cb_ageHour", math.floor(seconds / 3600)) end
    return text("cb_ageDay", math.floor(seconds / 86400))
end
B.ageText = ageText

function B.ageTier(seconds)
    local fresh = addon.prices and addon.prices.FRESH or { current = 1800, limited = 7200, stale = 21600 }
    if seconds == nil then return text("cb_ageNone"), C.grey end
    if seconds <= fresh.current then return text("cb_ageCurrent"), C.green end
    if seconds <= fresh.limited then return text("cb_ageLimited"), C.yellow end
    if seconds <= fresh.stale then return text("cb_ageStale"), C.orange end
    return text("cb_ageOutdated"), C.red
end

-- "|cffrrggbb" for a colour table (text colour in a line that also holds other colours)
function B.hex(color)
    return ("|cff%02x%02x%02x"):format(math.floor(color[1] * 255 + 0.5), math.floor(color[2] * 255 + 0.5),
        math.floor(color[3] * 255 + 0.5))
end

local QUALITY_COLORS = { high = C.green, medium = C.yellow, low = C.orange, unreliable = C.red, unknown = C.grey }
function B.qualityColor(quality) return QUALITY_COLORS[quality or "unknown"] or C.grey end
function B.qualityText(quality) return text("cb_q_" .. (quality or "unknown")) end

-- the compact mark in the list: the colour and the shape differ (never colour alone); the words are in the tooltip
local QUALITY_MARKS = { high = "+++", medium = "++", low = "+", unreliable = "!", unknown = "?" }
function B.qualityMark(quality) return QUALITY_MARKS[quality or "unknown"] or "?" end

function B.qualityLegend()
    local parts = {}
    for _, level in ipairs({ "high", "medium", "low", "unreliable", "unknown" }) do
        parts[#parts + 1] = B.hex(B.qualityColor(level)) .. B.qualityMark(level) .. "|r " .. B.qualityText(level)
    end
    return table.concat(parts, "   ")
end

-- the original profession icon (the same files the recipe book uses); a question mark for an unknown profession
function B.professionIcon(id)
    local icons = addon.collection and addon.collection.professionIcons
    return "Interface\\Icons\\" .. (icons and icons[id] or "INV_Misc_QuestionMark")
end

local function itemName(itemID)
    return M.env.itemName(itemID) or ("item:" .. tostring(itemID))
end
B.itemName = itemName

function B.recipeName(res)
    return (res.itemID and M.env.itemName(res.itemID)) or res.name or tostring(res.recipeID)
end

-- a recipe with a cooldown the client or the data confirmed (nil / false: unknown, never "none")
function B.hasCooldown(res)
    return (res.cooldown or 0) > 0 or res.cooldownSeen == true
end

-- the name shown in the list: a small dot in front of a recipe with a confirmed cooldown (details in the tooltip)
function B.rowName(res)
    local name = B.recipeName(res)
    if B.hasCooldown(res) then return "|cff66ccff\226\128\162|r " .. name end
    return name
end

local function reasonText(res, reason)
    local info = res.reasonInfo and res.reasonInfo[reason]
    local key = "cb_r_" .. reason
    if reason == "materialMissing" then return text(key, itemName(info)) end
    if reason == "ownListings" or reason == "thinMarket" then return text(key, tonumber(info) or 0) end
    if reason == "priceOutlier" then return text(key, tonumber(info) or 0) end
    return text(key)
end
B.reasonText = reasonText

-- the concrete reasons behind a data quality (the tooltip of every level)
function B.qualityLines(res)
    local lines = { { text("cb_cQualityFull"), B.qualityMark(res.quality) .. " " .. B.qualityText(res.quality) } }
    if res.exclude == "service" then lines[#lines + 1] = text("cb_x_service") end
    for _, reason in ipairs(res.reasons or {}) do lines[#lines + 1] = "- " .. reasonText(res, reason) end
    if #(res.reasons or {}) == 0 and res.state == "ok" then lines[#lines + 1] = text("cb_r_ok") end
    if res.materialAge or res.sellAge then
        local tier = B.ageTier(math.max(res.materialAge or 0, res.sellAge or 0))
        lines[#lines + 1] = text("cb_agePrefix", ageText(math.max(res.materialAge or 0, res.sellAge or 0)) .. " ("
            .. tier .. ")")
    end
    return lines
end

-- why recipes are hidden: the counts come from the filter logic itself (M.filterBreakdown); the reasons overlap
local REASON_ORDER = { "notProfitable", "incomplete", "minProfit", "minRoi", "maxCapital", "quality", "age",
    "craftable" }
local REASON_KEY = { notProfitable = "cb_fsNotProfitable", incomplete = "cb_fsIncomplete", minProfit = "cb_fsMinProfit",
    minRoi = "cb_fsMinRoi", maxCapital = "cb_fsMaxCapital", quality = "cb_fsQuality", age = "cb_fsAge",
    craftable = "cb_fsStock" }
function B.filterLines(key, filter)
    local info = M.filterBreakdown(key, filter)
    local lines = { text("cb_fsTitle", info.shown, info.analysed) }
    if info.hidden == 0 and info.notTradeable == 0 then
        lines[#lines + 1] = text("cb_fsNone")
        return lines, info
    end
    lines[#lines + 1] = text("cb_fsHidden")
    for _, reason in ipairs(REASON_ORDER) do
        local count = info.reasons[reason]
        if count and count > 0 then lines[#lines + 1] = "- " .. text(REASON_KEY[reason], count) end
    end
    if info.notTradeable > 0 then lines[#lines + 1] = "- " .. text("cb_fsNotTradeable", info.notTradeable) end
    return lines, info
end

function B.filterTooltip(owner, key, filter)
    local lines = B.filterLines(key, filter)
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:AddLine(lines[1], 1, 1, 1)
    for index = 2, #lines do GameTooltip:AddLine(lines[index], 0.85, 0.85, 0.85, true) end
    if M.filterActive(filter) then GameTooltip:AddLine(text("cb_fsReset", text("cb_reset")), 1, 0.82, 0, true) end
    GameTooltip:Show()
end

-- the money of one craft in the tooltip: material, unit price x quantity, fee, net, profit, return (whole craft)
function B.economyLines(res)
    local function money(label, copper, color)
        if copper == nil then return end
        GameTooltip:AddDoubleLine(label, coin(copper), 1, 0.82, 0, color and color[1] or 1, color and color[2] or 1,
            color and color[3] or 1)
    end
    if res.outputQty then
        GameTooltip:AddDoubleLine(text("cb_cOutputFull"), tostring(res.outputQty), 1, 0.82, 0, 1, 1, 1)
    end
    money(text("cb_tMaterial"), res.materialValue)
    money(text("cb_tUnit"), res.sellUnit)
    money(text("cb_tGross"), res.gross)
    if res.fee ~= nil then
        local label = text("cb_cFee")
        if res.feeEstimated then label = label .. " (" .. text("cb_tEstimated") .. ")" end
        GameTooltip:AddDoubleLine(label, coin(res.fee), 1, 0.82, 0, 1, 1, 1)
    end
    money(text("cb_tNet"), res.net)
    if res.profit ~= nil then
        GameTooltip:AddDoubleLine(text("cb_cProfit"), coin(res.profit, true), 1, 0.82, 0,
            K.signColor(res.profit)[1], K.signColor(res.profit)[2], K.signColor(res.profit)[3])
    end
    if res.roi ~= nil then
        GameTooltip:AddDoubleLine(text("cb_cRoi"), ("%.1f %%"):format(res.roi), 1, 0.82, 0, 1, 1, 1)
    end
end

local function professionName(id)
    return addon.nav and addon.nav.professionName and addon.nav.professionName(id) or tostring(id or "")
end
B.professionName = professionName

local function scanOpen()
    return addon.auctionScan and addon.auctionScan.open == true
end

local function lastScan()
    local prices = addon.prices
    local market = prices and prices.market and prices.market(prices.marketKey())
    local full = market and market.full
    return full and full.at or nil
end

local function sourceName()
    local prices = addon.prices
    if not prices or not prices.order then return "-" end
    for _, source in ipairs(prices.order()) do
        if prices.enabled(source) then return source end
    end
    return "-"
end

local function characterName(key)
    return tostring(key or ""):match("^[^%-]+") or tostring(key or "")
end

-- Actions ------------------------------------------------------------------------------------------------------
local function say(message)
    print("ForeverCraft: " .. message)
end

-- the items a refresh asks the auction house about: the product and the materials of the given results
function B.itemsOf(list, limit)
    local out, seen = {}, {}
    limit = limit or 120
    for _, res in ipairs(list) do
        local function add(itemID)
            if itemID and not seen[itemID] and #out < limit then
                seen[itemID] = true
                out[#out + 1] = itemID
            end
        end
        add(res.itemID)
        for _, reagent in ipairs(res.reagents or {}) do add(reagent.itemID) end
    end
    return out
end

-- a targeted price update (needs the open auction house; one list, never single queries on opening)
function B.refreshItems(items)
    if not scanOpen() then
        say(text("cb_openAH"))
        return false
    end
    if #items == 0 then return false end
    local scan = addon.auctionScan
    if scan.run and scan.run.state ~= "idle" then return false end
    say(text("cb_scanStarted", #items))
    scan.startList(items)
    return true
end

function B.searchItem(itemID)
    if not scanOpen() then
        say(text("cb_openAH"))
        return false
    end
    local frame = rawget(_G, "AuctionHouseFrame")
    local name = itemID and M.env.itemName(itemID)
    if not (frame and frame.SearchBar and name) then return false end
    frame.SearchBar.SearchBox:SetText(name)
    if frame.SearchBar.StartSearch then frame.SearchBar:StartSearch() end
    return true
end

-- one more craft in the plan (an order that is already planned grows by one craft; never a second entry)
function B.plan(recipeID)
    if not (addon.PlanRecipe and recipeID) then return false end
    local res = M.get(recipeID, M.env.currentKey())
    if addon.PlanRecipe(recipeID, res and res.professionID) then
        say(text("cb_planAdded", res and B.recipeName(res) or tostring(recipeID)))
        return true
    end
    return false
end

-- The missing materials of one craft go to the shopping list by planning the craft: the list counts the stock and
-- the deliveries on the way itself (0.1.230). Nothing is added when nothing is missing or when the recipe already
-- has an open order, so pressing the button twice never doubles an entry.
function B.shop(recipeID)
    local res = M.get(recipeID, M.env.currentKey(), true)
    if not (res and res.state ~= "excluded" and #res.reagents > 0) then return 0 end
    local missing = 0
    for _, reagent in ipairs(res.reagents) do
        if (reagent.missing or 0) > 0 then missing = missing + 1 end
    end
    local plan = rawget(_G, "ForeverCraftShopping")
    local entry = plan and plan[recipeID]
    local open = entry and addon.GetPlanOpen and addon.GetPlanOpen(recipeID, entry) or 0
    if missing == 0 or open > 0 then
        say(text("cb_shopNothing"))
        return 0
    end
    if addon.PlanRecipe and addon.PlanRecipe(recipeID, res.professionID) then
        say(text("cb_shopAdded", missing))
        return missing
    end
    return 0
end

function B.openRecipe(recipeID)
    if addon.ShowRecipe and recipeID then addon.ShowRecipe(recipeID) end
end

-- Window shell helpers (also used by the detail window) -------------------------------------------------------
function B.dockButton(frame, id, anchor, afterChange)
    local dock = CreateFrame("Button", nil, frame)
    frame.dock = dock
    dock:SetSize(18, 18)
    if anchor then
        dock:SetPoint("RIGHT", anchor, "LEFT", -10, 0)
    else
        dock:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -30, -4)
    end
    dock:SetFrameLevel(frame:GetFrameLevel() + 6)
    dock.icon = dock:CreateTexture(nil, "ARTWORK")
    dock.icon:SetAllPoints()
    dock:SetHighlightTexture("Interface/Buttons/ButtonHilight-Square", "ADD")
    function dock.Refresh()
        dock.icon:SetTexture(addon.windows.isDocked(id) and "Interface/Buttons/LockButton-Locked-Up"
            or "Interface/Buttons/LockButton-Unlocked-Up")
    end
    dock:SetScript("OnClick", function()
        addon.windows.setDocked(id, not addon.windows.isDocked(id))
        dock.Refresh()
        if afterChange then afterChange() end
        GameTooltip:Hide()
    end)
    dock:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local docked = addon.windows.isDocked(id)
        GameTooltip:SetText(addon.windows.text(docked and "dockTipDocked" or "dockTipFree"))
        local hint = addon.windows.text(docked and "dockTipDockedHint" or "dockTipFreeHint")
        GameTooltip:AddLine(hint, 1, 0.85, 0.64, true)
        GameTooltip:Show()
    end)
    dock:SetScript("OnLeave", K.hideTooltip)
    dock.Refresh()
    return dock
end

-- The crafting page ---------------------------------------------------------------------------------------------
local KPI_HEIGHT, ICON, MIN_ROWS = 44, 24, 4
local ROW, CELL_SIZE = 28, 11 -- table row height and font size of the cells (was 26 / 10)

-- A quiet toggle for filters: dark when off, brown with a golden edge when on, a bronze wash under the mouse. The red
-- panel buttons stay for the actions that matter (scan, refresh).
local CHIP = {
    off = { bg = { 0.08, 0.08, 0.09, 0.9 }, edge = { 0.32, 0.30, 0.28, 1 }, text = { 0.72, 0.70, 0.66 } },
    on = { bg = { 0.30, 0.20, 0.06, 0.92 }, edge = { 0.95, 0.74, 0.22, 1 }, text = { 1, 0.86, 0.45 } },
    hover = { bg = { 0.22, 0.15, 0.07, 0.95 }, edge = { 0.72, 0.52, 0.22, 1 }, text = { 1, 0.93, 0.7 } },
    disabled = { bg = { 0.07, 0.07, 0.08, 0.7 }, edge = { 0.2, 0.2, 0.2, 1 }, text = { 0.45, 0.45, 0.45 } },
}
local function chip(parent)
    local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
    button.kind = "chip"
    button:SetHeight(L.control - 2)
    local flat = "Interface\\Buttons\\WHITE8X8"
    button:SetBackdrop({ bgFile = flat, edgeFile = flat, edgeSize = 1 })
    button.label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.label:SetPoint("CENTER", 0, 0)
    button.label:SetWordWrap(false)
    local state = { on = false, hover = false, enabled = true }
    local function paint()
        local look = CHIP.off
        if not state.enabled then look = CHIP.disabled
        elseif state.hover then look = CHIP.hover
        elseif state.on then look = CHIP.on end
        button:SetBackdropColor(look.bg[1], look.bg[2], look.bg[3], look.bg[4])
        button:SetBackdropBorderColor(look.edge[1], look.edge[2], look.edge[3], look.edge[4])
        button.label:SetTextColor(look.text[1], look.text[2], look.text[3])
    end
    local rawSetWidth = button.SetWidth
    -- the width always follows the text (the caller's width is only a request)
    button.SetWidth = function(self, _)
        rawSetWidth(self, math.max(64, math.ceil(button.label:GetStringWidth()) + 24))
    end
    button.SetText = function(self, value)
        button.label:SetText(value or "")
        button.SetWidth(self)
    end
    button.GetText = function() return button.label:GetText() end
    button.SetSelected = function(_, flag) state.on = flag and true or false; paint() end
    button.IsSelected = function() return state.on end
    button.SetEnabled = function(_, flag)
        state.enabled = flag and true or false
        button:EnableMouse(state.enabled)
        paint()
    end
    button:HookScript("OnEnter", function() state.hover = true; paint() end)
    button:HookScript("OnLeave", function() state.hover = false; paint() end)
    paint()
    return button
end
B.chip = chip

function B.build(parent)
    local view = { rows = {}, w = 0, h = 0 }
    local content = CreateFrame("Frame", nil, parent)
    content:SetAllPoints(parent)
    view.pane = content

    local meta = ui.text(content, "GameFontHighlightSmall", "LEFT", C.text)
    meta:SetWordWrap(false)
    meta.truncates = true
    view.meta = meta

    local function change(field, value)
        overrides()[field] = value
        if view.grid then view.grid.ScrollTop() end
        B.request("filter")
    end
    view.change = change

    -- header: profession, scan and refresh
    local professionMenu = K.dropdown(content, 160, function()
        local list = { { 0, text("cb_allProfessions") } }
        for _, id in ipairs(M.professions(view.key or M.env.currentKey())) do
            list[#list + 1] = { id, professionName(id) }
        end
        return list
    end, function(value)
        return (overrides().professionID or 0) == value
    end, function(value)
        change("professionID", value ~= 0 and value or nil)
    end, function()
        local id = overrides().professionID
        return id and professionName(id) or text("cb_fProfession")
    end)
    local scanButton = ui.button(content, { kind = "primary" })
    scanButton:SetScript("OnClick", function()
        if scanOpen() and addon.auctionScan.start then addon.auctionScan.start() else say(text("cb_openAH")) end
    end)
    local refreshButton = ui.button(content, { kind = "secondary" })
    refreshButton:SetScript("OnClick", function()
        B.refreshItems(B.itemsOf(view.list or {}))
    end)
    for _, pair in ipairs({ { scanButton, "cb_tipScanFull" }, { refreshButton, "cb_tipScanRefresh" } }) do
        pair[1]:HookScript("OnEnter", function(self)
            local closed = not scanOpen() and "|cffff8040" .. text("cb_openAH") .. "|r" or nil
            K.tooltip(self, self:GetText(), { text(pair[2]), closed },
                "ANCHOR_BOTTOM")
        end)
        pair[1]:HookScript("OnLeave", K.hideTooltip)
    end

    -- the four figures
    local cards = {}
    for index = 1, 4 do cards[index] = K.card(content, { compact = true }) end
    view.cards = cards
    local kpiButton = chip(content)
    kpiButton:SetScript("OnClick", function()
        local p = prefs()
        p.kpiHidden = not p.kpiHidden
        B.request("layout")
    end)

    -- filters
    local search = K.search(content, 170, function(value) change("text", value:lower()) end)
    view.search = search
    search.SetValue(prefs().f and prefs().f.text or "")
    local categoryMenu = K.dropdown(content, 140, function()
        local list = { { 0, text("cb_fAll") } }
        for _, class in ipairs(view.classes or {}) do
            local get = C_Item and C_Item.GetItemClassInfo or rawget(_G, "GetItemClassInfo")
            list[#list + 1] = { class, get and get(class) or tostring(class) }
        end
        return list
    end, function(value)
        return (overrides().class or 0) == value
    end, function(value)
        change("class", value ~= 0 and value or nil)
    end, function()
        local class = overrides().class
        if not class then return text("cb_fCategory") end
        local get = C_Item and C_Item.GetItemClassInfo or rawget(_G, "GetItemClassInfo")
        return get and get(class) or tostring(class)
    end)
    local toggles = {}
    for _, spec in ipairs({
        { "learned", "cb_fLearned", true }, { "profitable", "cb_fProfitable", true },
        { "tradeable", "cb_fTradeable", true }, { "craftable", "cb_fStock", false },
    }) do
        local button = chip(content)
        button.field, button.textKey, button.default = spec[1], spec[2], spec[3]
        button:SetScript("OnClick", function(self)
            local o = overrides()
            local current = o[self.field]
            if current == nil then current = self.default end
            change(self.field, not current)
        end)
        toggles[#toggles + 1] = button
    end
    local moreMenu = CreateFrame("DropdownButton", nil, content, "WowStyle1DropdownTemplate")
    moreMenu:SetWidth(130)
    moreMenu:SetupMenu(function(_, root)
        if not root.CreateRadio then return end
        local function group(title, field, choices, label)
            if root.CreateTitle then root:CreateTitle(title) end
            for _, value in ipairs(choices) do
                local stored = value ~= 0 and value or nil
                root:CreateRadio(stored and label(stored) or text("cb_fAny"), function()
                    return overrides()[field] == stored
                end, function()
                    change(field, stored)
                end, value)
            end
        end
        group(text("cb_fMinProfit"), "minProfit", PROFIT_CHOICES, function(v) return coin(v) end)
        group(text("cb_fMinRoi"), "minRoi", ROI_CHOICES, function(v) return v .. " %" end)
        group(text("cb_fMaxCapital"), "maxCapital", CAPITAL_CHOICES, function(v) return coin(v) end)
        if root.CreateTitle then root:CreateTitle(text("cb_fMinQuality")) end
        for _, value in ipairs(QUALITY_CHOICES) do
            root:CreateRadio(value == "any" and text("cb_fAny") or B.qualityText(value), function()
                return (overrides().minQuality or "medium") == value
            end, function()
                change("minQuality", value)
            end, value)
        end
        group(text("cb_fMaxAge"), "maxAge", AGE_CHOICES, function(v)
            return text(v <= 1800 and "cb_age30" or v <= 7200 and "cb_age2h" or "cb_age6h")
        end)
        if root.CreateDivider then root:CreateDivider() end
        if root.CreateCheckbox then
            root:CreateCheckbox(text("cb_fIncomplete"), function()
                return overrides().incomplete == true
            end, function()
                change("incomplete", not overrides().incomplete)
            end)
        end
    end)
    local resetButton = chip(content)
    local function reset()
        prefs().f = {}
        search.SetValue("")
    end
    view.Reset = reset
    resetButton:SetScript("OnClick", function()
        reset()
        B.request("filter")
    end)

    local status = ui.text(content, "GameFontHighlightSmall", "LEFT", C.orange)
    status:SetWordWrap(false)
    status.truncates = true
    local footnote = ui.text(content, "GameFontDisableSmall", "LEFT", C.muted)
    footnote:SetWordWrap(false)
    footnote.truncates = true
    -- the line is also the hover area for "why are recipes hidden"
    local footHit = CreateFrame("Frame", nil, content)
    footHit:EnableMouse(true)
    footHit:SetScript("OnEnter", function(self) B.filterTooltip(self, view.key, B.filter()) end)
    footHit:SetScript("OnLeave", K.hideTooltip)
    moreMenu:HookScript("OnEnter", function(self)
        if M.filterActive(B.filter()) then B.filterTooltip(self, view.key, B.filter()) end
    end)
    moreMenu:HookScript("OnLeave", K.hideTooltip)

    -- the table ---------------------------------------------------------------------------------------------
    local function money(field, estimated)
        return function(r) return r[field], estimated and estimated(r) or nil end
    end
    local function grey(field)
        return function(r) return r[field] == nil and C.grey or C.white end
    end
    local grid
    grid = K.table(content, {
        rowHeight = ROW,
        iconSize = ICON,
        fitHeaders = true,
        cellSize = CELL_SIZE,
        stripe = 0.065,
        selectedColor = { 0.85, 0.62, 0.12, 0.38 },
        sortKey = (B.sortState()),
        descending = select(2, B.sortState()),
        isSelected = function(row) return B.selected == row.recipeID end,
        onSelect = function(row)
            B.selected = row.recipeID
            if addon.craftDetail then addon.craftDetail.Show(row.recipeID) end
            grid.Paint()
        end,
        onSort = function(key, desc)
            local p = prefs()
            p.sort, p.desc = key, desc
            B.request("sort")
        end,
        tooltip = function(owner, row)
            GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
            if row.itemID then GameTooltip:SetHyperlink("item:" .. row.itemID) end
            GameTooltip:AddLine(B.recipeName(row), 1, 1, 1)
            GameTooltip:AddDoubleLine(text("cb_cProfession"), professionName(row.professionID), 1, 0.82, 0, 1, 1, 1)
            if B.hasCooldown(row) then
                local known = row.cooldown and row.cooldown > 0
                GameTooltip:AddDoubleLine(text("cb_dCooldown"), known and B.ageText(row.cooldown) or "?",
                    0.4, 0.8, 1, 1, 1, 1)
            end
            GameTooltip:AddLine(" ")
            B.economyLines(row)
            GameTooltip:AddLine(" ")
            for _, line in ipairs(B.qualityLines(row)) do
                if type(line) == "table" then
                    GameTooltip:AddDoubleLine(line[1], line[2], 1, 0.82, 0, B.qualityColor(row.quality)[1],
                        B.qualityColor(row.quality)[2], B.qualityColor(row.quality)[3])
                else
                    GameTooltip:AddLine(line, 0.85, 0.85, 0.85, true)
                end
            end
            GameTooltip:AddLine(text("cb_openDetails"), 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end,
        emptyIcon = ui.ICONS and ui.ICONS.auctionHouse or nil,
        columns = {
            { id = "name", title = text("cb_cItem"), justify = "LEFT", min = 210, flex = 8, max = 480, icon = true,
                defaultDescending = false, text = function(r) return B.rowName(r) end },
            { id = "profession", title = text("cb_cProfShort"), fullTitle = text("cb_cProfession"), justify = "CENTER",
                min = 44, priority = 8, defaultDescending = false, glyph = function(r)
                    return B.professionIcon(r.professionID)
                end, glyphSize = 20 },
            { id = "output", title = text("cb_cOutput"), fullTitle = text("cb_cOutputFull"), justify = "RIGHT",
                min = 54,
                priority = 7, text = function(r) return r.outputQty and tostring(r.outputQty) or "?" end },
            { id = "cost", title = text("cb_cCost"), justify = "RIGHT", min = 104, flex = 1, priority = 2,
                money = money("materialValue"), color = grey("materialValue") },
            { id = "price", title = text("cb_cPrice"), justify = "RIGHT", min = 96, flex = 1, priority = 3,
                money = money("sellUnit"), color = grey("sellUnit") },
            { id = "profit", title = text("cb_cProfit"), justify = "RIGHT", min = 100, flex = 1, priority = 4,
                signed = true, money = money("profit"),
                color = function(r) return r.profit == nil and C.grey or K.signColor(r.profit) end },
            { id = "roi", title = text("cb_cRoi"), justify = "RIGHT", min = 62, priority = 5,
                text = function(r) return r.roi and ("%.1f %%"):format(r.roi) or "-" end,
                color = function(r) return r.roi == nil and C.grey or K.signColor(r.roi) end },
            { id = "quality", title = text("cb_cQuality"), fullTitle = text("cb_cQualityFull"),
                min = 50, justify = "CENTER", tip = B.qualityLegend(),
                priority = 6, text = function(r) return B.qualityMark(r.quality) end,
                color = function(r) return B.qualityColor(r.quality) end },
            { id = "purchase", title = text("cb_cPurchase"), justify = "RIGHT", min = 86, flex = 0.6, priority = 9,
                money = money("purchase"), color = grey("purchase") },
            { id = "fee", title = text("cb_cFee"), justify = "RIGHT", min = 80, flex = 0.6, priority = 10,
                money = money("fee", function(r) return r.feeEstimated end), color = grey("fee") },
            { id = "craftable", title = text("cb_cStock"), justify = "RIGHT", min = 100, priority = 11,
                text = function(r) return tostring(r.canCraft or 0) end },
            { id = "market", title = text("cb_cMarket"), justify = "RIGHT", min = 92, priority = 12,
                text = function(r) return r.marketQty and tostring(r.marketQty) or "-" end,
                color = function(r) return r.marketQty and C.white or C.grey end },
        },
    })
    grid.iconOf = function(row)
        return row.itemID and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(row.itemID)
    end
    view.grid = grid

    -- Layout and painting ------------------------------------------------------------------------------------
    local function setTexts()
        scanButton:SetText(text("cb_scanFull"))
        refreshButton:SetText(text("cb_scanRefresh"))
        resetButton:SetText(text("cb_reset"))
        local o = prefs().f or {}
        for _, button in ipairs(toggles) do
            button:SetText(text(button.textKey))
            local value = o[button.field]
            if value == nil then value = button.default end
            button:SetSelected(value)
        end
        local open = scanOpen()
        local busy = addon.auctionScan and addon.auctionScan.run and addon.auctionScan.run.state ~= "idle"
        scanButton:SetEnabled(open and not busy)
        refreshButton:SetEnabled(open and not busy and #(view.list or {}) > 0)
        scanButton:SetDisabledReason(text("cb_openAH"))
        refreshButton:SetDisabledReason(text("cb_openAH"))
    end

    local function specs(summary)
        local list = {}
        list[1] = { label = text("cb_kAnalysed"), text = tostring(summary.analysed), tip = { text("cb_tipNoSum") } }
        list[2] = { label = text("cb_kProfitable"), text = tostring(summary.profitable), color = C.green,
            tip = { text("cb_tipNoSum") } }
        list[3] = { label = text("cb_kIncomplete"), text = tostring(summary.incomplete),
            color = summary.incomplete > 0 and C.orange or C.muted,
            onClick = function() change("incomplete", not overrides().incomplete) end }
        local best = summary.best
        list[4] = { label = text("cb_kBest"), copper = best and best.profit or nil, unknown = best == nil,
            color = C.green,
            sub = best and B.recipeName(best) or "", signed = true,
            tip = { text("cb_kbestSub"), best and { text("cb_cItem"), B.recipeName(best) } or nil },
            onClick = best and function()
                B.selected = best.recipeID
                if addon.craftDetail then addon.craftDetail.Show(best.recipeID) end
            end or nil }
        return list
    end

    function view.Paint()
        if not (view.w and view.w > 0) then return end
        local key = M.env.currentKey()
        view.key = key
        local w, h = view.w, view.h
        local f = B.filter()
        local sortKey, desc = B.sortState()
        if addon.perf and addon.perf.begin then addon.perf.begin("craft.rows") end
        local rows = M.cachedRows(key, f, sortKey, desc)
        local summary = M.summary(key, f)
        if addon.perf and addon.perf.finish then addon.perf.finish("craft.rows") end
        view.list, view.summary = rows, summary
        if view.classRevision ~= M.revision then
            view.classRevision = M.revision
            local seen, classes = {}, {}
            local store = M.stores[key]
            local newest
            for _, res in pairs(store and store.rows or {}) do
                if res.class and not seen[res.class] then seen[res.class] = true classes[#classes + 1] = res.class end
                for _, age in ipairs({ res.materialAge or -1, res.sellAge or -1 }) do
                    if age >= 0 and (not newest or age < newest) then newest = age end
                end
            end
            view.newestAt = newest and (M.env.now() - newest) or nil
            table.sort(classes)
            view.classes = classes
        end

        setTexts()
        professionMenu.Sync()
        categoryMenu.Sync()
        moreMenu:GenerateMenu()
        local count = menuCount(f)
        if moreMenu.OverrideText then
            moreMenu:OverrideText(count > 0 and text("cb_fMoreN", count) or text("cb_fMore"))
        end

        -- meta line
        local at = lastScan()
        local age = at and (M.env.now() - at) or nil
        local _, tint = B.ageTier(age)
        local scanned = at and (date("%Y-%m-%d %H:%M", at) .. " " .. B.hex(tint) .. "(" .. ageText(age) .. ")|r")
            or text("cb_neverScanned")
        -- single price lookups (a refresh) can be newer than the full scan: shown apart, never mixed in
        local single = view.newestAt
        if at and single and (M.env.now() - single) < age - 600 then
            local _, newTint = B.ageTier(M.env.now() - single)
            scanned = scanned .. " - " .. text("cb_agePrices", B.hex(newTint) .. ageText(M.env.now() - single) .. "|r")
        end
        meta:SetText(("%s: %s  |  %s  |  %s"):format(text("cb_character"), characterName(key),
            text("cb_source", sourceName()), text("cb_lastScan", scanned)))
        meta:ClearAllPoints()
        meta:SetPoint("TOPLEFT", content, "TOPLEFT", 2, 0)
        meta:SetWidth(math.max(40, w - 4))
        meta:SetHeight(14)
        local y = 18

        -- header controls
        local head = { { professionMenu, 160 }, { scanButton, 150 }, { refreshButton, 150 } }
        y = K.flowControls(content, head, 0, y, w) + 4

        -- the figures give way when the table would get too small
        local hidden = prefs().kpiHidden == true
        local per = w >= 700 and 4 or 2
        local lines = math.ceil(#cards / per)
        local figuresHeight = lines * KPI_HEIGHT + (lines - 1) * L.gapSmall
        local filterLines = w >= 900 and 1 or w >= 560 and 2 or 3
        local reserve = filterLines * (L.control + 6) + 26 + L.head + 1 + MIN_ROWS * ROW + 20
        local showFigures = not hidden and (h - y) >= figuresHeight + 6 + reserve
        local specList = specs(summary)
        local cardWidth = math.floor((w - (per - 1) * L.gap) / per)
        for index, card in ipairs(cards) do
            if showFigures then
                local column, line = (index - 1) % per, math.floor((index - 1) / per)
                card:ClearAllPoints()
                local top = y + line * (KPI_HEIGHT + L.gapSmall)
                card:SetPoint("TOPLEFT", content, "TOPLEFT", column * (cardWidth + L.gap), -top)
                card.width = cardWidth
                card:SetSize(cardWidth, KPI_HEIGHT)
                card:Show()
                card.Set(specList[index])
            else
                card.spec = specList[index]
                card:Hide()
            end
        end
        if showFigures then y = y + figuresHeight + 6 end
        kpiButton:SetText(text(showFigures and "cb_kpiHide" or "cb_kpiShow"))
        kpiButton:SetEnabled(hidden or showFigures)

        -- filters
        local controls = { { search, 170 }, { categoryMenu, 140 } }
        for _, button in ipairs(toggles) do controls[#controls + 1] = { button, 0 } end
        controls[#controls + 1] = { moreMenu, 130 }
        local active = M.filterActive(f)
        resetButton:SetShown(active)
        if active then controls[#controls + 1] = { resetButton, 0 } end
        controls[#controls + 1] = { kpiButton, 0 }
        y = K.flowControls(content, controls, 0, y, w) + 6

        -- progress of the analysis, or a hint
        local progress = M.progress
        local message, color
        if progress and progress.key == key then
            message, color = text("cb_progress", progress.done, progress.total), C.gold
        end
        status:ClearAllPoints()
        if message then
            status:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -y)
            status:SetWidth(math.max(40, w - 4))
            status:SetHeight(14)
            status:SetText(message)
            status:SetTextColor(color[1], color[2], color[3])
            status:Show()
            y = y + 18
        else
            status:Hide()
        end

        local footer = 18
        local tableHeight = math.max(L.head + 1 + 2 * ROW, h - y - footer)
        grid.frame:ClearAllPoints()
        grid.frame:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        grid.SetSort(sortKey, desc)
        grid.Layout(w, tableHeight)
        grid.SetData(rows)
        view.tableTop, view.tableHeight = y, tableHeight

        if #rows == 0 and not message then
            local spec = { title = text("cb_emptyTitle") }
            if summary.analysed == 0 then
                spec.message = text("cb_emptyNone")
            elseif summary.incomplete == summary.analysed then
                spec.message = text("cb_noPrices")
            else
                spec.message = text("cb_emptyFiltered")
                spec.button = { text("cb_reset"), function() reset() B.request("filter") end }
            end
            grid.empty.Set(spec)
        else
            grid.empty.Set(nil)
        end
        grid.frame:Show()

        local parts = { text("cb_shown", #rows, summary.analysed) }
        if active then parts[#parts + 1] = "|cffffd100" .. text("cb_filtersOn") .. "|r" end
        if not scanOpen() then parts[#parts + 1] = text("cb_openAH") end
        footnote:ClearAllPoints()
        footnote:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -(y + tableHeight + 3))
        footnote:SetWidth(math.max(40, w - 4))
        footnote:SetHeight(14)
        footnote:SetText(table.concat(parts, "  |  "))
        footHit:ClearAllPoints()
        footHit:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -(y + tableHeight + 3))
        footHit:SetSize(math.max(40, math.min(w - 4, 360)), 14)
        view.used = y + tableHeight + 3 + 14
        return view.used
    end

    -- size of the page area; paints
    function view.Layout(w, h)
        view.w, view.h = w, h
        return view.Paint()
    end
    return view
end

-- Refresh control: closed windows cost nothing, bursts of changes are folded into one repaint -------------------
local pending = false
local analysisKey

function B.analyze(force)
    local key = M.env.currentKey()
    if not key then return end
    local f = B.filter()
    if force or analysisKey ~= key or not M.busy() then
        analysisKey = key
        M.analyze(key, { scope = f.scope })
    end
end

function B.visible()
    return B.frame ~= nil and B.frame:IsShown() and B.view ~= nil and B.view.pane:IsVisible()
end

local needAnalyze, needScope = false, false
function B.request(reason)
    if not B.visible() then return end
    if reason == "filter" then
        needScope = true
    elseif reason ~= "progress" and reason ~= "done" and reason ~= "layout" and reason ~= "sort" then
        needAnalyze = true
    end
    if pending then return end
    pending = true
    C_Timer.After(reason == "filter" and 0 or 0.2, function()
        pending = false
        local analyze, scoped = needAnalyze, needScope
        needAnalyze, needScope = false, false
        if not B.visible() then return end
        if scoped and B.filter().scope ~= B.lastScope then
            B.lastScope = B.filter().scope
            B.analyze(true)
        elseif analyze then
            B.analyze(false)
        end
        B.view.Paint()
        if addon.craftDetail then addon.craftDetail.Refresh() end
    end)
end

M.onChange(function(reason)
    if B.visible() then B.request(reason) end
end)

-- Events: item data that arrives later (tradeability, names) and the auction house opening or closing (the buttons that
-- need it). Only items that some recipe uses cause work; a closed window does nothing visible.
local function usedByRecipe(itemID)
    for _, store in pairs(M.stores) do
        if store.usedBy[itemID] then return true end
    end
    return false
end
local events = CreateFrame("Frame")
addon.modules.listen("auctionhouse", events, { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "GET_ITEM_INFO_RECEIVED" })
events:SetScript("OnEvent", function(_, event, itemID)
    if event == "GET_ITEM_INFO_RECEIVED" then
        if type(itemID) == "number" and usedByRecipe(itemID) then M.invalidateItem(itemID) end
        return
    end
    -- the scanner sets its own "open" flag on the same event: look a moment later
    C_Timer.After(0.3, function()
        if B.visible() then B.request("layout") end
        if addon.craftDetail then addon.craftDetail.Refresh() end
    end)
end)
B.events = events

-- The window ---------------------------------------------------------------------------------------------------
local PAGES = { "craft", "mine" }

local function pageEnabled(page)
    local pages = addon.financePages
    return page == "craft" or (addon.modules.enabled("finance") and pages ~= nil and pages.myAuctions ~= nil)
end

function B.layoutShell()
    local frame = B.frame
    if not (frame and frame:IsShown()) then return end
    local w, h = frame:GetWidth() - 22, frame:GetHeight() - 74
    if B.page == "mine" and B.minePage then
        B.minePage.Update(w, h)
    elseif B.view then
        B.view.Layout(w, h + 6) -- the crafting page starts 6 closer to the title bar than the other page
    end
end

function B.selectPage(page)
    local frame = B.frame
    if not frame then return end
    if not pageEnabled(page) then page = "craft" end
    B.page = page
    if frame.tabs[2] then frame.tabs[2]:SetShown(pageEnabled("mine")) end
    prefs().page = page
    frame.craftArea:SetShown(page == "craft")
    frame.mineArea:SetShown(page == "mine")
    for index, key in ipairs(PAGES) do
        if key == page then PanelTemplates_SetTab(frame, index) end
    end
    if page == "mine" and not B.minePage then
        local state = { pages = {} }
        B.mineState = state
        B.minePage = addon.financePages.myAuctions(frame.mineArea, {
            state = state,
            ledger = addon.ledger,
            refresh = function() B.layoutShell() end,
            scope = function() return { selected = M.env.currentKey() } end,
        })
    end
    if page == "craft" then
        B.analyze(false)
    end
    B.layoutShell()
end

function B.dockPosition()
    local frame = B.frame
    if not frame then return end
    local host = rawget(_G, "ProfessionsFrame")
    frame:ClearAllPoints()
    if host and host:IsShown() then
        frame:SetPoint("TOPLEFT", host, "TOPRIGHT", 4, 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

local function build()
    local frame = CreateFrame("Frame", "ForeverCraftAuctionHouseFrame", UIParent, "PortraitFrameTemplate")
    B.frame = frame
    frame:SetSize(900, 600)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    tinsert(UISpecialFrames, "ForeverCraftAuctionHouseFrame")
    frame.craftArea = CreateFrame("Frame", nil, frame)
    frame.craftArea:SetPoint("TOPLEFT", 10, -58)
    frame.craftArea:SetPoint("BOTTOMRIGHT", -12, 10)
    frame.mineArea = CreateFrame("Frame", nil, frame)
    frame.mineArea:SetPoint("TOPLEFT", 10, -64)
    frame.mineArea:SetPoint("BOTTOMRIGHT", -12, 10)
    frame.mineArea:Hide()
    B.view = B.build(frame.craftArea)

    frame.tabs = {}
    for index, key in ipairs(PAGES) do
        local tab = CreateFrame("Button", "ForeverCraftAuctionHouseFrameTab" .. index, frame, "PanelTabButtonTemplate")
        tab:SetID(index)
        tab:SetText(text(key == "craft" and "cb_tabCraft" or "cb_tabMine"))
        if index == 1 then
            tab:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 12, 2)
        else
            tab:SetPoint("LEFT", frame.tabs[index - 1], "RIGHT", -16, 0)
        end
        tab:SetScript("OnClick", function(self) B.selectPage(PAGES[self:GetID()]) end)
        frame.tabs[index] = tab
    end
    PanelTemplates_SetNumTabs(frame, #PAGES)

    frame:SetTitle(addon.HeaderTitle and addon.HeaderTitle(text("winAuctionHouse")) or text("winAuctionHouse"))
    addon.windows.attach("auctionHouse", frame, {
        onPlace = function(left, top)
            if left and top then
                local scale = frame:GetScale() or 1
                frame:ClearAllPoints()
                frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / scale, top / scale)
            else
                B.dockPosition()
            end
        end,
        onDock = function()
            if frame.dock then frame.dock.Refresh() end
            -- freed by the player (drag, lock button): the window stays where it is
            if addon.windows.isDocked("auctionHouse") then B.dockPosition() end
        end,
    })
    if addon.ui.brandPortrait then addon.ui.brandPortrait(frame) end
    local container = frame.PortraitContainer
    local portrait = type(container) == "table" and container.portrait or nil
    if portrait and addon.ui.ICONS and addon.ui.ICONS.auctionHouse then
        portrait:SetTexture(addon.ui.ICONS.auctionHouse)
    end
    if addon.AddSettingsGear then addon.AddSettingsGear(frame) end
    B.dockButton(frame, "auctionHouse", frame.ForeverCraftSettingsGear)
    frame:SetScript("OnSizeChanged", function()
        if frame:IsShown() then B.layoutShell() end
    end)
    frame:SetScript("OnShow", function()
        frame.dock.Refresh()
        B.selectPage(prefs().page == "mine" and "mine" or "craft")
    end)
    frame:HookScript("OnHide", function()
        M.cancel()
        analysisKey = nil
    end)
    -- a new frame is shown already: hidden once, so that the first Show runs OnShow (the hide is not a player's close)
    frame:Hide()
    local entry = addon.windows.entry("auctionHouse")
    if entry then entry.userClosed = nil end
end

function B.show()
    if not addon.modules.enabled("auctionhouse") then return false end
    if not B.frame then build() end
    B.frame:Show()
    B.frame:Raise()
    return true
end

function B.toggle()
    if B.frame and B.frame:IsShown() then
        B.frame:Hide()
        return
    end
    if addon.windows.open("auctionHouse") == false then return end
end

if addon.windows and addon.windows.setOpener then addon.windows.setOpener("auctionHouse", B.show) end

-- a short text report of the profitable-crafting figures (the diagnosis window and /fcah diag use it)
function B.diagnosisLines()
    local key = M.env.currentKey()
    local d = M.diagnosis(key)
    local lines = { text("cb_diagTitle") }
    lines[#lines + 1] = ("recipes known %d, learned %d, tradeable %d"):format(d.known, d.learned, d.tradeable)
    lines[#lines + 1] = ("complete %d, incomplete %d, profitable (reliable) %d"):format(d.complete, d.incomplete,
        d.profitable)
    lines[#lines + 1] = ("calculations %d, cache hits %d, %.1f ms total, longest %.2f ms"):format(d.calc, d.hits,
        d.ms or 0, d.longest or 0)
    local reasons = {}
    for reason, n in pairs(d.reasons) do reasons[#reasons + 1] = reason .. "=" .. n end
    table.sort(reasons)
    if #reasons > 0 then lines[#lines + 1] = "incomplete by: " .. table.concat(reasons, ", ") end
    return lines
end

-- one calculation, traceable step by step (plain numbers in copper; no names of players)
function B.traceLines(recipeID)
    local key = M.env.currentKey()
    local res = recipeID and M.get(recipeID, key)
    if not res then return { "no recipe selected" } end
    local lines = { ("recipe %d, product %s, state %s, quality %s"):format(recipeID, tostring(res.itemID), res.state,
        res.quality) }
    for _, reagent in ipairs(res.reagents or {}) do
        lines[#lines + 1] = ("  material %d: need %d, have %d, missing %d, unit %s, total %s, source %s"):format(
            reagent.itemID, reagent.quantity, reagent.have or 0, reagent.missing or 0, tostring(reagent.unit),
            tostring(reagent.total), tostring(reagent.source))
    end
    lines[#lines + 1] = ("  material value %s, to buy %s, output %s, sale unit %s"):format(tostring(res.materialValue),
        tostring(res.purchase), tostring(res.outputQty), tostring(res.sellUnit))
    lines[#lines + 1] = ("  gross %s - fee %s = net %s; net - material value = profit %s; roi %s"):format(
        tostring(res.gross), tostring(res.fee), tostring(res.net), tostring(res.profit), tostring(res.roi))
    if #(res.reasons or {}) > 0 then lines[#lines + 1] = "  reasons: " .. table.concat(res.reasons, ", ") end
    return lines
end

-- the side tab on the rail of the professions window: it opens and closes this window
function addon.AttachAuctionHouse(root)
    if B.tab then return B.tab end
    local tab = CreateFrame("Frame", nil, root, "LargeSideTabButtonTemplate")
    B.tab = tab
    tab.fillToInterior = true
    tab:SetFrameStrata("DIALOG")
    tab.Icon:SetTexture(addon.ui.ICONS.auctionHouse)
    tab.SelectedTexture:Hide()
    local click = CreateFrame("Button", nil, tab)
    click:SetAllPoints()
    click:SetScript("OnEnter", function(self)
        addon.ui.navTooltip(self, text("winAuctionHouse"), text("cb_tipNav"))
    end)
    click:SetScript("OnLeave", function() GameTooltip:Hide() end)
    click:SetScript("OnClick", function()
        if InCombatLockdown() then return end
        B.toggle()
    end)
    return tab
end

-- luacheck: globals SLASH_FCAH1 SlashCmdList
SLASH_FCAH1 = "/fcah"
SlashCmdList["FCAH"] = function(message)
    message = (message or ""):lower():match("^%s*(.-)%s*$")
    if message == "diag" then
        for _, line in ipairs(B.diagnosisLines()) do print(line) end
        return
    end
    B.toggle()
end

if M.hook then M.hook() end
