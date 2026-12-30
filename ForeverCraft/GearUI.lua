local _, addon = ...
-- Gear upgrades in the professions window (GearScore.lua decides, this file draws):
--   * "Upgrades only" toggle next to the recipe list's filter button.
--   * Filter view: our own list on top of Blizzard's recipe list. Blizzard's list data is only
--     read (never changed, so the crafting path stays untainted), which keeps its search and
--     filters working: the view shows exactly the visible recipes that are upgrades.
--   * Optional arrow in front of upgrade recipes in Blizzard's own list.
--   * Comparison section in item tooltips of the open profession's crafted items.
--   * Settings group "Gear rating" and the weight editor.
-- Everything is event driven with cached results; nothing recalculates on a timer.

local gear = addon.gear
local gearUI = {}
addon.gearUI = gearUI

local root, page, list, form
local toggle, view, editor
local refreshPending
local outputSet
local categoryNames = {}
local decoratedInit = setmetatable({}, { __mode = "k" })

local ARROW_TAG = "|T" .. gear.ARROW .. ":13:13:0:0|t "
local WHITE = "Interface\\Buttons\\WHITE8X8"
local HIGHLIGHT = "Interface\\QuestFrame\\UI-QuestTitleHighlight"
local TOGGLE_BACKDROP = { bgFile = WHITE, edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 10,
    insets = { left = 2, right = 2, top = 2, bottom = 2 } }

local function t(key, ...)
    local L = addon.GetText()
    local value = L[key] or addon.strings.enUS[key] or key
    if select("#", ...) > 0 then return value:format(...) end
    return value
end

local function settingsDB() return ForeverCraftDB or {} end
local function filterOn() return settingsDB().gearFilter == true end
local function arrowsOn() return settingsDB().gearArrows ~= false end
local function tooltipOn() return addon.tooltipConfig.blockOn() and addon.tooltipConfig.on("gear") end

local function getItemLink(itemID)
    return C_Item and C_Item.GetItemInfo and select(2, C_Item.GetItemInfo(itemID)) or nil
end

-- Only the character's own professions: no linked, guild or NPC professions, no inspection.
local function ownProfession()
    if not page or not page:IsVisible() then return false end
    if form and form.isInspection then return false end
    local trade = C_TradeSkillUI
    for _, name in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting" }) do
        local fn = trade and trade[name]
        if fn then
            local ok, value = pcall(fn)
            if ok and value then return false end
        end
    end
    return true
end

local function roleName(role) return t("gearRole_" .. (role or "melee")) end

function gearUI.ProfileSummary()
    local p = gear.Profile()
    local method = p.method == "ilvl" and t("gearMethod_ilvl")
        or (p.custom and t("gearWeights_custom") or t("gearWeights_default"))
    return table.concat({ p.className or p.class or "?", roleName(p.role), method }, " · ")
end

local function selectedRecipeID()
    if not form or not form.GetRecipeInfo then return nil end
    local ok, info = pcall(form.GetRecipeInfo, form)
    return ok and type(info) == "table" and info.recipeID or nil
end

local function categoryName(id)
    if not id then return "" end
    local cached = categoryNames[id]
    if cached then return cached end
    local name = ""
    local trade = C_TradeSkillUI
    if trade and trade.GetCategoryInfo then
        local ok, info = pcall(trade.GetCategoryInfo, id)
        if ok and type(info) == "table" and type(info.name) == "string" then name = info.name end
    end
    categoryNames[id] = name
    return name
end

local function nodeData(node)
    if type(node) ~= "table" or not node.GetData then return nil end
    local ok, data = pcall(node.GetData, node)
    if ok and type(data) == "table" then return data end
end

-- The recipes Blizzard's list currently shows (search and filters applied), in its order, with
-- the category each one is listed under.
local function visibleRecipes()
    local entries, seen = {}, {}
    local scrollBox = list and list.ScrollBox
    local provider = scrollBox and scrollBox.GetDataProvider and scrollBox:GetDataProvider()
    if provider and provider.ForEach then
        local category
        local ok = pcall(provider.ForEach, provider, function(node)
            local data = nodeData(node)
            if not data then return end
            if type(data.categoryInfo) == "table" then
                category = data.categoryInfo.name
            elseif type(data.recipeInfo) == "table" then
                local recipe = data.recipeInfo
                if recipe.recipeID and not seen[recipe.recipeID] then
                    seen[recipe.recipeID] = true
                    entries[#entries + 1] = { info = recipe, category = category or categoryName(recipe.categoryID) }
                end
            end
        end, false)
        if ok then return entries end
        entries, seen = {}, {}
    end
    -- Fallback: the client's filtered recipe IDs (search and filters applied by the client); with
    -- only the unfiltered list available, the search text is matched against the recipe name.
    local trade = C_TradeSkillUI
    if not trade then return entries end
    local getIDs = trade.GetFilteredRecipeIDs or trade.GetAllRecipeIDs
    local search = list and list.SearchBox and list.SearchBox:GetText() or ""
    local needle = not trade.GetFilteredRecipeIDs and search ~= "" and search:lower() or nil
    for _, id in ipairs(getIDs and getIDs() or {}) do
        local info = trade.GetRecipeInfo(id)
        if info and not seen[id] and (not needle or (info.name or ""):lower():find(needle, 1, true)) then
            seen[id] = true
            entries[#entries + 1] = { info = info, category = categoryName(info.categoryID) }
        end
    end
    return entries
end

-- Crafted items of the open profession's learned recipes (for the tooltip section).
function gearUI.IsOutput(itemID)
    if not outputSet then
        local trade = C_TradeSkillUI
        if not trade or not trade.GetAllRecipeIDs then return false end
        outputSet = {}
        for _, recipeID in ipairs(trade.GetAllRecipeIDs() or {}) do
            local info = trade.GetRecipeInfo(recipeID)
            local output = info and info.learned and gear.RecipeOutput(recipeID)
            if output then outputSet[output] = true end
        end
    end
    return outputSet[itemID] == true
end

-- Toggle ---------------------------------------------------------------------------------------
local function styleToggle()
    if not toggle then return end
    local on = filterOn()
    if on then
        toggle:SetBackdropColor(0.30, 0.21, 0.05, 0.95)
        toggle:SetBackdropBorderColor(1, 0.82, 0.2, 1)
        toggle.label:SetTextColor(1, 0.85, 0.3)
        toggle.icon:SetVertexColor(1, 1, 1)
    else
        toggle:SetBackdropColor(0.06, 0.05, 0.04, 0.9)
        toggle:SetBackdropBorderColor(0.55, 0.45, 0.30, 1)
        toggle.label:SetTextColor(0.9, 0.86, 0.78)
        toggle.icon:SetVertexColor(0.8, 0.72, 0.55)
    end
    toggle.glow:SetShown(on)
    local usable = ownProfession()
    toggle:SetEnabled(usable)
    toggle:SetAlpha(usable and 1 or 0.5)
end

-- Label when it fits next to a search box of at least 100 px, otherwise the arrow alone.
local function layoutToggle()
    if not toggle then return end
    toggle.label:SetText(t("gearToggle"))
    local labelWidth = math.ceil(toggle.label:GetStringWidth() or 0) + 30
    local search = list.SearchBox
    local right = toggle.filter and toggle.filter:GetLeft() or (list:GetRight() and list:GetRight() - 8)
    local left = search and search:GetLeft()
    local showLabel = true
    if right and left then showLabel = right - 4 - labelWidth - 6 - left >= 100 end
    toggle.label:SetShown(showLabel)
    toggle:SetWidth(showLabel and labelWidth or 26)
    toggle.icon:ClearAllPoints()
    if showLabel then toggle.icon:SetPoint("LEFT", 7, 0) else toggle.icon:SetPoint("CENTER") end
    if search and toggle.searchWidth and left and right then
        local fit = right - 4 - toggle:GetWidth() - 6 - left
        search:SetWidth(math.max(60, math.min(toggle.searchWidth, fit)))
    end
end

local function toggleTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(t("gearToggle"), 1, 0.82, 0)
    if not ownProfession() then
        GameTooltip:AddLine(t("gearUnavailable"), 1, 0.4, 0.35, true)
    else
        GameTooltip:AddLine(t("gearToggleTip"), 1, 1, 1, true)
        GameTooltip:AddLine(filterOn() and t("gearToggleOn") or t("gearToggleOff"), 0.6, 0.9, 0.6, true)
        GameTooltip:AddLine(t("gearProfileLine", gearUI.ProfileSummary()), 0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
end

local function buildToggle()
    toggle = CreateFrame("Button", nil, list, "BackdropTemplate")
    toggle:SetBackdrop(TOGGLE_BACKDROP)
    toggle.filter = list.FilterDropdown or list.FilterButton
    if toggle.filter then
        -- Same height and vertical position as the filter button.
        toggle:SetPoint("TOPRIGHT", toggle.filter, "TOPLEFT", -4, 0)
        toggle:SetPoint("BOTTOMRIGHT", toggle.filter, "BOTTOMLEFT", -4, 0)
    else
        toggle:SetSize(26, 22)
        toggle:SetPoint("TOPRIGHT", list, "TOPRIGHT", -10, -8)
    end
    toggle:SetWidth(26)
    toggle:SetFrameLevel((toggle.filter or list):GetFrameLevel() + 2)
    toggle.glow = toggle:CreateTexture(nil, "ARTWORK")
    toggle.glow:SetTexture(gear.ARROW)
    toggle.glow:SetBlendMode("ADD")
    toggle.glow:SetAlpha(0.6)
    toggle.glow:SetSize(24, 24)
    toggle.icon = toggle:CreateTexture(nil, "OVERLAY")
    toggle.icon:SetTexture(gear.ARROW)
    toggle.icon:SetSize(14, 14)
    toggle.icon:SetPoint("LEFT", 7, 0)
    toggle.glow:SetPoint("CENTER", toggle.icon, "CENTER")
    toggle.label = toggle:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    toggle.label:SetPoint("LEFT", toggle.icon, "RIGHT", 4, 0)
    toggle:SetHighlightTexture(HIGHLIGHT, "ADD")
    toggle:SetScript("OnClick", function(self)
        ForeverCraftDB.gearFilter = not filterOn()
        gearUI.Refresh()
        if GameTooltip:IsOwned(self) then toggleTooltip(self) end
    end)
    toggle:SetScript("OnEnter", toggleTooltip)
    toggle:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- The search box ends where the filter button begins; it now ends at the toggle instead. A search
-- box with a single anchor gets a smaller width; any other layout stays untouched.
local function adoptSearch()
    local search, filter = list.SearchBox, toggle.filter
    if not search or not search.GetNumPoints then return end
    local points, anchored = {}, false
    for index = 1, search:GetNumPoints() do
        local point, relative, relativePoint, x, y = search:GetPoint(index)
        points[index] = { point, relative, relativePoint, x, y }
        if filter and relative == filter then anchored = true end
    end
    if anchored then
        for _, p in ipairs(points) do
            if p[2] == filter then search:SetPoint(p[1], toggle, p[3], p[4], p[5]) end
        end
    elseif #points == 1 then
        toggle.searchWidth = search:GetWidth()
    end
end

-- Filter view ----------------------------------------------------------------------------------
-- fixed column for the required character level; in Blizzard's rows left of the lock symbol
local LEVEL_WIDTH, LOCK_SPACE = 28, 20
local ROW_FONT = "GameFontHighlight"

local pendingInfo = {}

-- -> quality colour of the client and required character level of an equipment item; each
-- is nil while the client does not know it. A requirement of 0 is none: nothing is shown.
function gearUI.ItemFacts(itemID)
    if not (itemID and C_Item and C_Item.GetItemInfo) then return end
    local name, _, quality, _, level = C_Item.GetItemInfo(itemID)
    if not name then
        if not pendingInfo[itemID] and C_Item.RequestLoadItemDataByID then
            pendingInfo[itemID] = true
            C_Item.RequestLoadItemDataByID(itemID)
        end
        return
    end
    pendingInfo[itemID] = nil
    local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    return color, type(level) == "number" and level > 0 and level or nil
end

local function showLevel(label, level)
    label:SetShown(level ~= nil)
    if not level then return end
    label:SetText(level)
    local own = UnitLevel and UnitLevel("player")
    local color = own and own > 0 and level > own and RED_FONT_COLOR or HIGHLIGHT_FONT_COLOR
    if color then label:SetTextColor(color.r, color.g, color.b)
    else label:SetTextColor(1, 1, 1) end
end

local function levelLabel(parent, offset)
    local label = parent:CreateFontString(nil, "OVERLAY", ROW_FONT)
    label:SetWidth(LEVEL_WIDTH)
    label:SetJustifyH("RIGHT")
    label:SetPoint("RIGHT", parent, "RIGHT", -offset, 0)
    return label
end

local function heading(index)
    local item = view.headings[index]
    if item then return item end
    if _G.ProfessionsRecipeListCategoryMixin then
        item = CreateFrame("Button", nil, view.content, "ProfessionsRecipeListCategoryTemplate")
        item:EnableMouse(false)
        if item.RankBar then item.RankBar:Hide() end
        local collapse = item.GetCollapseButton and item:GetCollapseButton()
        if collapse then collapse:Hide() end
    else
        item = CreateFrame("Frame", nil, view.content)
        local label = item:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetPoint("LEFT", 6, 0)
        function item.SetHeaderText(_, value) label:SetText(value) end
    end
    item:SetHeight(25)
    view.headings[index] = item
    return item
end

local function openRecipe(recipeID)
    -- A running series keeps its recipe; the crafting controller owns that state.
    if addon.craft and addon.craft.IsCrafting and addon.craft.IsCrafting() then return end
    if C_TradeSkillUI and C_TradeSkillUI.OpenRecipe then C_TradeSkillUI.OpenRecipe(recipeID) end
    gearUI.Request()
end

local function recipeRow(index)
    local row = view.rows[index]
    if row then return row end
    row = CreateFrame("Button", nil, view.content)
    row:SetHeight(20)
    row:SetHighlightTexture(HIGHLIGHT, "ADD")
    row.selected = row:CreateTexture(nil, "BACKGROUND")
    row.selected:SetAllPoints()
    row.selected:SetColorTexture(1, 0.82, 0.3, 0.14)
    row.arrow = row:CreateTexture(nil, "ARTWORK")
    row.arrow:SetTexture(gear.ARROW)
    row.arrow:SetSize(13, 13)
    row.arrow:SetPoint("LEFT", 12, 0)
    row.level = levelLabel(row, 6)
    row.gain = row:CreateFontString(nil, "OVERLAY", ROW_FONT)
    row.gain:SetPoint("RIGHT", row, "RIGHT", -(LEVEL_WIDTH + 14), 0)
    row.gain:SetTextColor(0.35, 0.9, 0.35)
    row.name = row:CreateFontString(nil, "OVERLAY", ROW_FONT)
    row.name:SetPoint("LEFT", row.arrow, "RIGHT", 4, 0)
    row.name:SetPoint("RIGHT", row.gain, "LEFT", -6, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row:SetScript("OnClick", function(self) openRecipe(self.recipeID) end)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local link = self.output and getItemLink(self.output)
        if link then
            GameTooltip:SetHyperlink(link)
        elseif self.output and GameTooltip.SetItemByID then
            GameTooltip:SetItemByID(self.output)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    view.rows[index] = row
    return row
end

local function gainText(result)
    if result.reference and result.reference.empty then return t("gearNewSlot") end
    if result.percent then return t("gearPercent", gear.FormatNumber(result.percent, 1)) end
    return ""
end

local function buildView()
    local scrollBox = list.ScrollBox or list
    view = CreateFrame("Frame", nil, list)
    view:SetPoint("TOPLEFT", scrollBox, "TOPLEFT", 0, 0)
    view:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMLEFT", 0, 0)
    view:SetPoint("RIGHT", list.ScrollBar or scrollBox, "RIGHT", 0, 0)
    local level = scrollBox:GetFrameLevel()
    if list.ScrollBar then level = math.max(level, list.ScrollBar:GetFrameLevel()) end
    view:SetFrameLevel(level + 10)
    view:EnableMouse(true)
    view:Hide()
    local base = view:CreateTexture(nil, "BACKGROUND", nil, -2)
    base:SetAllPoints()
    base:SetColorTexture(0.055, 0.045, 0.035, 1)
    local nativeBackground = list.Background
    local atlas = nativeBackground and nativeBackground.GetAtlas and nativeBackground:GetAtlas()
    if atlas then
        local art = view:CreateTexture(nil, "BACKGROUND", nil, -1)
        art:SetAllPoints()
        art:SetAtlas(atlas)
    end
    view.icon = view:CreateTexture(nil, "ARTWORK")
    view.icon:SetTexture(gear.ARROW)
    view.icon:SetSize(16, 16)
    view.icon:SetPoint("TOPLEFT", 9, -7)
    view.title = view:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    view.title:SetPoint("LEFT", view.icon, "RIGHT", 5, 0)
    view.title:SetPoint("RIGHT", view, "RIGHT", -8, 0)
    view.title:SetJustifyH("LEFT")
    view.count = view:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    view.count:SetPoint("TOPLEFT", 10, -27)
    view.count:SetPoint("TOPRIGHT", -8, -27)
    view.count:SetJustifyH("LEFT")
    local divider = view:CreateTexture(nil, "ARTWORK")
    divider:SetColorTexture(0.57, 0.41, 0.24, 0.6)
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", 6, -43)
    divider:SetPoint("TOPRIGHT", -6, -43)
    local scroll = CreateFrame("ScrollFrame", nil, view, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 2, -47)
    scroll:SetPoint("BOTTOMRIGHT", -24, 4)
    view.scroll = scroll
    view.content = CreateFrame("Frame", nil, scroll)
    view.content:SetSize(1, 1)
    scroll:SetScrollChild(view.content)
    view:EnableMouseWheel(true)
    view:SetScript("OnMouseWheel", function(_, delta)
        local range = scroll:GetVerticalScrollRange() or 0
        scroll:SetVerticalScroll(math.max(0, math.min(range, scroll:GetVerticalScroll() - delta * 40)))
    end)
    view.empty = view:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    view.empty:SetPoint("TOPLEFT", 16, -70)
    view.empty:SetPoint("TOPRIGHT", -16, -70)
    view.empty:SetJustifyH("CENTER")
    view.empty:SetWordWrap(true)
    view.empty:SetTextColor(0.85, 0.8, 0.7)
    view.headings, view.rows = {}, {}
end

local function refreshView()
    if not view then return end
    local show = filterOn() and ownProfession() and list:IsVisible()
    view:SetShown(show)
    if not show then return end
    local groups, order = {}, {}
    local count, pending = 0, 0
    for _, entry in ipairs(visibleRecipes()) do
        local result, output = gear.RecipeResult(entry.info)
        if result and result.status == "upgrade" then
            local key = entry.category or ""
            if not groups[key] then
                groups[key] = {}
                order[#order + 1] = key
            end
            local group = groups[key]
            group[#group + 1] = { info = entry.info, output = output, result = result }
            count = count + 1
        elseif result and result.status == "pending" then
            pending = pending + 1
        end
    end
    local width = view.scroll:GetWidth()
    if not width or width < 50 then width = math.max(120, (view:GetWidth() or 200) - 28) end
    view.content:SetWidth(width)
    local selected = selectedRecipeID()
    local y, headingCount, rowCount = 0, 0, 0
    for _, key in ipairs(order) do
        headingCount = headingCount + 1
        local item = heading(headingCount)
        item:ClearAllPoints()
        item:SetPoint("TOPLEFT", 0, -y)
        item:SetPoint("TOPRIGHT", 0, -y)
        item:SetHeaderText(key ~= "" and key or (_G.OTHER or "Other"))
        item:Show()
        y = y + 26
        for _, entry in ipairs(groups[key]) do
            rowCount = rowCount + 1
            local row = recipeRow(rowCount)
            row.recipeID, row.output = entry.info.recipeID, entry.output
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", 0, -y)
            local name = entry.info.name or ""
            local optimal = Enum and Enum.TradeskillRelativeDifficulty and Enum.TradeskillRelativeDifficulty.Optimal
            if (entry.info.numSkillUps or 0) > 1 and optimal ~= nil and entry.info.relativeDifficulty == optimal then
                name = ("%s (%d)"):format(name, entry.info.numSkillUps)
            end
            row.name:SetText(name)
            local color, level = gearUI.ItemFacts(entry.output)
            if color then row.name:SetTextColor(color.r, color.g, color.b)
            else row.name:SetTextColor(0.95, 0.95, 0.95) end
            showLevel(row.level, level)
            row.gain:SetText(gainText(entry.result))
            row.selected:SetShown(selected == entry.info.recipeID)
            row:Show()
            y = y + 20
        end
        y = y + 4
    end
    for index = headingCount + 1, #view.headings do view.headings[index]:Hide() end
    for index = rowCount + 1, #view.rows do view.rows[index]:Hide() end
    view.content:SetHeight(math.max(1, y))
    view.title:SetText(t("gearActive"))
    local countText = count == 1 and t("gearFoundOne") or t("gearFound", count)
    if pending > 0 then countText = countText .. "  ·  " .. t("gearLoading", pending) end
    view.count:SetText(countText)
    view.empty:SetText(t("gearNone"))
    view.empty:SetShown(count == 0 and pending == 0)
end

-- Arrows in Blizzard's list ----------------------------------------------------------------------
-- Our own parts of Blizzard's pooled rows; nothing is written into the frames themselves.
local rowParts = setmetatable({}, { __mode = "k" })

local function recipeOf(frame, node)
    if type(node) ~= "table" then
        local ok, element = pcall(frame.GetElementData, frame)
        node = ok and element or nil
    end
    local data = nodeData(node)
    return data and type(data.recipeInfo) == "table" and data.recipeInfo or nil
end

local function equipmentOutput(recipe)
    if not recipe or not recipe.recipeID or recipe.isRecraft then return end
    local output = gear.RecipeOutput(recipe.recipeID)
    local instant = C_Item and C_Item.GetItemInfoInstant
    if not output or not instant then return end
    local ok, _, _, _, equipLoc = pcall(instant, output)
    if ok and gear.IsGear(equipLoc) then return output end
end

-- Equipment rows: arrow of an upgrade, name in its quality colour over all the free width,
-- required level in its own column. Blizzard measures the name before the arrow is added
-- and does not measure again when the list grows wider, so the width is set here.
local function decorateRow(frame, node)
    if type(frame) ~= "table" then return end
    local label = frame.Label
    if not label or not label.GetText or not frame.GetElementData then return end
    local recipe = recipeOf(frame, node)
    local current = label:GetText()
    if not current then return end
    local plain = current
    if plain:sub(1, #ARROW_TAG) == ARROW_TAG then plain = plain:sub(#ARROW_TAG + 1) end
    local wanted = plain
    if recipe and arrowsOn() and ownProfession() and gear.IsUpgrade(recipe) then wanted = ARROW_TAG .. plain end
    if wanted ~= current then label:SetText(wanted) end

    local output = equipmentOutput(recipe)
    local parts = rowParts[frame]
    if not output then
        if parts and parts.level then parts.level:Hide() end
        -- a pooled row that is no equipment any more: only undo our arrow's width
        if wanted ~= current and label.GetUnboundedStringWidth then
            label:SetWidth(label:GetUnboundedStringWidth())
        end
        return
    end
    if not parts then parts = {}; rowParts[frame] = parts end
    parts.level = parts.level or frame.CreateFontString and levelLabel(frame, LOCK_SPACE)
    if not parts.level then return end
    local color, level = gearUI.ItemFacts(output)
    if color then label:SetVertexColor(color.r, color.g, color.b) end
    showLevel(parts.level, level)
    local width = frame.GetWidth and frame:GetWidth() or 0
    if width < 60 or not label.GetUnboundedStringWidth then return end
    local skill = frame.SkillUps and frame.SkillUps:GetWidth() or 26
    local count = frame.Count and frame.Count:IsShown() and frame.Count:GetStringWidth() or 0
    -- the name starts behind the skill-up symbol (anchored at -9, 4 apart)
    local room = width - (skill - 5) - count - LEVEL_WIDTH - LOCK_SPACE - 4
    label:SetWidth(math.max(1, math.min(room, label:GetUnboundedStringWidth() + 1)))
end

-- Blizzard writes name, colour and width again on these occasions.
local function hookRow(frame)
    if type(frame) ~= "table" or decoratedInit[frame] or not frame.Init then return end
    decoratedInit[frame] = true
    local function again(self) decorateRow(self) end
    hooksecurefunc(frame, "Init", decorateRow)
    for _, method in ipairs({ "SetLabelFontColors", "SetCraftableCount" }) do
        if frame[method] then hooksecurefunc(frame, method, again) end
    end
    if frame.HookScript then frame:HookScript("OnSizeChanged", again) end
end

local function decorate(frame, node)
    hookRow(frame)
    decorateRow(frame, node)
end

local function decorateAll()
    local scrollBox = list and list.ScrollBox
    if not scrollBox then return end
    if scrollBox.ForEachFrame then
        pcall(scrollBox.ForEachFrame, scrollBox, function(frame) decorate(frame) end)
    elseif scrollBox.GetFrames then
        for _, frame in ipairs(scrollBox:GetFrames() or {}) do decorate(frame) end
    end
end

local function hookRows()
    local scrollBox = list.ScrollBox
    if not scrollBox then return end
    if ScrollUtil and ScrollUtil.AddInitializedFrameCallback then
        -- Called as (owner, frame, data) with an owner; accept (frame, data) as well.
        ScrollUtil.AddInitializedFrameCallback(scrollBox, function(first, second, third)
            if type(first) == "table" and first.Label then
                decorate(first, second)
            else
                decorate(second, third)
            end
        end, gearUI, false)
    end
    if scrollBox.SetDataProvider then hooksecurefunc(scrollBox, "SetDataProvider", function() gearUI.Request() end) end
end

-- Tooltip --------------------------------------------------------------------------------------
local function slotName(equipLoc)
    local value = _G[equipLoc or ""]
    return type(value) == "string" and value ~= "" and value or (equipLoc or "")
end

local function referenceText(ref, data)
    if not ref or ref.empty then return t("gearEmptySlot", slotName(data.equipLoc)) end
    local names = {}
    for _, part in ipairs(ref.parts) do
        local key = part.data.key
        names[#names + 1] = key and key:find("|H", 1, true) and key or ("[" .. (part.data.name or "?") .. "]")
    end
    return table.concat(names, " + ") .. " (" .. slotName(data.equipLoc) .. ")"
end

local function valueText(value, method)
    if method == "ilvl" then return t("gearItemLevel", gear.FormatNumber(value, 0)) end
    return t("gearPoints", gear.FormatNumber(value, 1))
end

local function thresholdText(value)
    return value > 0 and t("gearThresholdValue", value) or t("gearThresholdOff")
end

function gearUI.AddComparison(tooltip, itemID)
    local result = gear.Result(itemID)
    if not result or result.status == "notgear" then return end
    tooltip:AddLine(" ")
    if addon.tooltipConfig.heading() then tooltip:AddLine(t("gearTooltipTitle"), 1, 0.82, 0) end
    if result.status == "pending" then
        tooltip:AddLine(t("gearPending"), 0.6, 0.6, 0.6)
        return
    end
    local data = result.data
    if result.status == "unusable" then
        local line = result.reason == "level" and t("gearUnusable_level", data.requiredLevel or 0)
            or result.reason == "dualwield" and t("gearUnusable_dualwield") or t("gearUnusable_requirement")
        tooltip:AddLine(line, 1, 0.35, 0.3, true)
        return
    end
    local p = gear.Profile()
    tooltip:AddLine(t("gearComparedWith", referenceText(result.reference, data)), 1, 1, 1, true)
    if result.reason ~= "equipped" then
        for _, diff in ipairs(result.diffs or {}) do
            local decimals = (diff.id == "dps" or diff.id == "rdps") and 1 or 0
            local line = (diff.value > 0 and "+" or "-") .. gear.FormatNumber(math.abs(diff.value), decimals)
                .. " " .. gear.StatLabel(diff.id)
            if diff.value > 0 then tooltip:AddLine(line, 0.25, 0.9, 0.25) else tooltip:AddLine(line, 1, 0.3, 0.3) end
        end
        tooltip:AddLine(t("gearScoreTitle"), 1, 0.82, 0)
        tooltip:AddDoubleLine(t("gearScoreCurrent"), result.current and valueText(result.current, p.method) or "–",
            0.85, 0.85, 0.85, 1, 1, 1)
        tooltip:AddDoubleLine(t("gearScoreNew"), valueText(result.new or 0, p.method), 0.85, 0.85, 0.85, 1, 1, 1)
        for _, other in ipairs(result.others or {}) do
            local names = {}
            for _, part in ipairs(other.parts) do names[#names + 1] = part.data.name or "?" end
            tooltip:AddLine(t("gearOtherSlot", table.concat(names, " + "), valueText(other.value or 0, p.method)),
                0.7, 0.7, 0.7, true)
        end
        if (result.reference and result.reference.empty) or (result.percent and result.percent > 0) then
            tooltip:AddLine(t("gearGain", gainText(result)), 0.25, 0.9, 0.25)
        end
    end
    local verdict = result.status == "upgrade" and "upgrade" or result.status == "uncertain" and "uncertain" or "none"
    local r, g, b = 0.65, 0.65, 0.65
    if verdict == "upgrade" then r, g, b = 0.25, 0.9, 0.25 elseif verdict == "uncertain" then r, g, b = 1, 0.6, 0.2 end
    tooltip:AddLine(t("gearRecommend", t("gearVerdict_" .. verdict)), r, g, b)
    local notes = result.notes or {}
    if result.reason == "equipped" then tooltip:AddLine(t("gearNote_equipped"), 0.8, 0.8, 0.8, true) end
    if notes.emptySlot then tooltip:AddLine(t("gearNote_emptySlot"), 0.8, 0.8, 0.8, true) end
    if notes.newEffects then tooltip:AddLine(t("gearNote_newEffects"), 1, 0.6, 0.2, true) end
    if notes.currentEffects then tooltip:AddLine(t("gearNote_currentEffects"), 1, 0.6, 0.2, true) end
    if notes.belowThreshold then
        tooltip:AddLine(t("gearNote_belowThreshold", thresholdText(p.minUpgrade)), 0.8, 0.8, 0.8, true)
    end
    tooltip:AddLine(t("gearProfileLine", gearUI.ProfileSummary()), 0.55, 0.55, 0.55, true)
end

if TooltipDataProcessor and Enum and Enum.TooltipDataType then
    local post = addon.tooltipConfig.guard("gear", function(tooltip)
        if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
        if not tooltipOn() or not ownProfession() or type(tooltip.GetItem) ~= "function" then return end
        local _, link, id = tooltip:GetItem()
        id = id or (type(link) == "string" and tonumber(link:match("item:(%d+)")))
        if id and gearUI.IsOutput(id) then gearUI.AddComparison(tooltip, id) end
    end)
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, post)
end

-- Refresh --------------------------------------------------------------------------------------
function gearUI.Refresh()
    if list then
        styleToggle()
        refreshView()
        decorateAll()
    end
    gearUI.UpdateSettings()
    if editor and editor:IsShown() then gearUI.UpdateEditor() end
end

-- Coalesced and only while the professions window shows; it refreshes again when it opens.
function gearUI.Request()
    if refreshPending or not page or not page:IsVisible() then return end
    refreshPending = true
    C_Timer.After(0.05, function()
        refreshPending = false
        gearUI.Refresh()
    end)
end

function gearUI.Localize()
    if not list then return end
    layoutToggle()
    gearUI.Refresh()
end

-- Settings -------------------------------------------------------------------------------------
local function profileChanged()
    gear.Invalidate("profile")
    gearUI.Refresh()
end

-- Built by Core.lua's settings page as form rows (Core adds the returned rows to the page's flow):
-- detected class/tree (read-only), role, rating method, weighting + editor button, minimum upgrade.
function gearUI.BuildSettings(parent)
    local rows = addon.form
    local s = {}
    gearUI.settings = s
    local function labelOf(key) return (addon.GetText()[key] or addon.strings.enUS[key] or key) end
    -- tooltip of a gear row: title, text, and that the choice belongs to this character
    local function tip(titleKey, bodyKey)
        return function()
            return labelOf(titleKey), labelOf(bodyKey), { { labelOf("tipScope"):format(labelOf("setScope_character")) },
                { labelOf("tipImmediate"), 0.55, 0.85, 0.45 } }
        end
    end

    s.classRow = rows.readOnly(parent, 260)
    s.classRow:SetTip(tip("row_gearClass", "tip_gearClass"))

    local roleOptions = function()
        local entries = { { "auto", t("gearRoleAuto", roleName(gear.Profile().detectedRole)) } }
        for _, role in ipairs(gear.ROLES) do entries[#entries + 1] = { role, roleName(role) } end
        return entries
    end
    s.roleRow = rows.dropdownRow(parent, { width = 240, options = roleOptions,
        isSelected = function(value) return (gear.CharDB().role or "auto") == value end,
        select = function(value)
            local db = gear.CharDB()
            db.role = value ~= "auto" and value or nil
            profileChanged()
        end })
    s.roleRow:SetTip(tip("row_gearRole", "tip_gearRole"))

    s.methodRow = rows.dropdownRow(parent, { width = 240,
        options = function()
            local entries = {}
            for _, method in ipairs(gear.METHODS) do entries[#entries + 1] = { method, t("gearMethod_" .. method) } end
            return entries
        end,
        isSelected = function(value) return (gear.CharDB().method == "ilvl" and "ilvl" or "weights") == value end,
        select = function(value)
            gear.CharDB().method = value
            profileChanged()
        end })
    s.methodRow:SetTip(tip("row_gearMethod", "tip_gearMethod"))

    -- weighting: default / own, with the editor button next to it
    s.weights = addon.ui.button(parent, { kind = "secondary" })
    s.weights:SetScript("OnClick", function()
        local db = gear.CharDB()
        local p = gear.Profile()
        if p.custom then
            db.useCustom = false
        else
            db.custom = type(db.custom) == "table" and db.custom or {}
            if type(db.custom[p.role]) ~= "table" then
                local copy = {}
                for id, value in pairs(p.defaults) do copy[id] = value end
                db.custom[p.role] = copy
            end
            db.useCustom = true
        end
        profileChanged()
    end)
    s.edit = addon.ui.button(parent, { kind = "secondary" })
    s.edit:SetScript("OnClick", function() gearUI.ShowEditor() end)
    s.weightsRow = rows.buttonRow(parent, { s.weights, s.edit })
    s.weightsRow:SetTip(tip("row_gearWeights", "tip_gearWeights"))

    s.thresholdRow = rows.dropdownRow(parent, { width = 240,
        options = function()
            local entries = {}
            for _, value in ipairs(gear.THRESHOLDS) do entries[#entries + 1] = { value, thresholdText(value) } end
            return entries
        end,
        isSelected = function(value) return (tonumber(gear.CharDB().minUpgrade) or 0) == value end,
        select = function(value)
            gear.CharDB().minUpgrade = value
            profileChanged()
        end })
    s.thresholdRow:SetTip(tip("row_gearThreshold", "tip_gearThreshold"))
    s.rows = { s.classRow, s.roleRow, s.methodRow, s.weightsRow, s.thresholdRow }
    gearUI.UpdateSettings()
    return s.rows
end

function gearUI.LayoutSettings() end

function gearUI.UpdateSettings()
    local s = gearUI.settings
    if not s then return end
    local function label(key) return addon.GetText()[key] or addon.strings.enUS[key] or key end
    local p = gear.Profile()
    s.classRow:SetLabel(label("row_gearClass"))
    local classLine = t("gearClassLine", p.className or p.class or "?", p.tree or t("gearNoTree"))
    s.classRow:SetValue((classLine:gsub("^[^:]*:%s*", "")))
    s.roleRow:SetLabel(label("row_gearRole"))
    s.methodRow:SetLabel(label("row_gearMethod"))
    s.weightsRow:SetLabel(label("row_gearWeights"))
    s.thresholdRow:SetLabel(label("row_gearThreshold"))
    s.weights:SetText(p.custom and t("gearWeights_custom") or t("gearWeights_default"))
    s.edit:SetText(t("gearEditWeights"))
    s.edit:SetTooltip(t("gearEditWeights"), label("tip_gearEdit"))
    local weightsOnly = p.method == "weights"
    s.weights:SetEnabled(weightsOnly)
    s.edit:SetEnabled(weightsOnly)
    s.weights:SetDisabledReason(not weightsOnly and label("reasonWeightsOnly") or nil)
    s.edit:SetDisabledReason(not weightsOnly and label("reasonWeightsOnly") or nil)
    for _, row in ipairs({ s.roleRow, s.methodRow, s.thresholdRow }) do
        if row.menu and row.menu.Sync then row.menu.Sync() end
    end
end

-- Weight editor --------------------------------------------------------------------------------
local function commitWeight(input)
    local p = gear.Profile()
    local value = tonumber(((input:GetText() or ""):gsub(",", ".")))
    if not value then
        gearUI.UpdateEditor()
        return
    end
    value = math.max(-100, math.min(1000, value))
    if math.abs(value - (p.weights[input.stat] or 0)) < 1e-9 then return end
    local db = gear.CharDB()
    db.custom = type(db.custom) == "table" and db.custom or {}
    if not p.custom then
        -- Start the custom set from the weights shown right now.
        local copy = {}
        for id, weight in pairs(p.weights) do copy[id] = weight end
        db.custom[p.role] = copy
    end
    db.custom[p.role][input.stat] = value
    db.useCustom = true
    profileChanged()
end

local function buildEditor()
    editor = CreateFrame("Frame", nil, UIParent, "PortraitFrameTemplate")
    editor:SetSize(560, 540)
    if addon.nav then addon.nav.brand(editor) end
    editor:SetPoint("CENTER")
    editor:SetFrameStrata("FULLSCREEN_DIALOG")
    addon.ui.brandPortrait(editor)
    editor:SetClampedToScreen(true)
    editor:SetMovable(true)
    editor:EnableMouse(true)
    editor:RegisterForDrag("LeftButton")
    addon.windows.attach("gearEditor", editor)
    editor.hint = editor:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    editor.hint:SetPoint("TOPLEFT", 64, -32)
    editor.hint:SetPoint("TOPRIGHT", -16, -32)
    editor.hint:SetJustifyH("LEFT")
    editor.hint:SetWordWrap(true)
    local inset = CreateFrame("Frame", nil, editor, "BackdropTemplate")
    inset:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    inset:SetBackdropColor(0.055, 0.066, 0.08, 0.98)
    inset:SetBackdropBorderColor(0.36, 0.27, 0.19, 1)
    inset:SetPoint("TOPLEFT", 12, -72)
    inset:SetPoint("BOTTOMRIGHT", -12, 44)
    editor.inputs = {}
    local half = math.ceil(#gear.STATS / 2)
    for index, stat in ipairs(gear.STATS) do
        local column = index <= half and 0 or 1
        local line = index <= half and index - 1 or index - half - 1
        local label = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", 12 + column * 266, -12 - line * 22)
        label:SetWidth(176)
        label:SetJustifyH("LEFT")
        label:SetWordWrap(false)
        local input = CreateFrame("EditBox", nil, inset, "InputBoxTemplate")
        input:SetSize(58, 18)
        input:SetPoint("LEFT", label, "RIGHT", 10, 0)
        input:SetAutoFocus(false)
        input:SetMaxLetters(7)
        input.stat, input.label = stat.id, label
        input:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        input:SetScript("OnEscapePressed", function(self)
            self.cancel = true
            self:ClearFocus()
        end)
        input:SetScript("OnEditFocusLost", function(self)
            if self.cancel then
                self.cancel = nil
                gearUI.UpdateEditor()
            else
                commitWeight(self)
            end
        end)
        editor.inputs[#editor.inputs + 1] = input
    end
    editor.reset = addon.ui.button(editor, {})
    editor.reset:SetSize(220, 21)
    editor.reset:SetPoint("BOTTOMLEFT", 12, 14)
    editor.reset:SetScript("OnClick", function()
        local db = gear.CharDB()
        local p = gear.Profile()
        if type(db.custom) == "table" then db.custom[p.role] = nil end
        db.useCustom = false
        profileChanged()
    end)
    editor.done = addon.ui.button(editor, {})
    editor.done:SetSize(106, 21)
    editor.done:SetPoint("BOTTOMRIGHT", -12, 14)
    editor.done:SetScript("OnClick", function() editor:Hide() end)
end

function gearUI.UpdateEditor()
    if not editor then return end
    local p = gear.Profile()
    editor:SetTitle(addon.HeaderTitle(t("gearEditorTitle", (p.className or "") .. " · " .. roleName(p.role))))
    editor.hint:SetText(t("gearSettingsDetail") .. " " .. t("gearEditorHint"))
    for _, input in ipairs(editor.inputs) do
        input.label:SetText(gear.StatLabel(input.stat))
        if not input:HasFocus() then input:SetText(gear.FormatNumber(p.weights[input.stat] or 0, 3)) end
    end
    editor.reset:SetText(t("gearEditorReset"))
    editor.done:SetText(addon.GetText().done or addon.strings.enUS.done)
end

function gearUI.ShowEditor()
    if not editor then buildEditor() end
    gearUI.UpdateEditor()
    editor:Show()
end

function gearUI.Waiting(itemID)
    return itemID ~= nil and pendingInfo[itemID] == true
end

-- Attach and events ----------------------------------------------------------------------------
function addon.AttachGearUpgrades(frameRoot, craftingPage, recipeList, schematicForm)
    if list or not recipeList then return end
    root, page, list, form = frameRoot, craftingPage, recipeList, schematicForm
    buildToggle()
    adoptSearch()
    buildView()
    hookRows()
    list:HookScript("OnSizeChanged", function() C_Timer.After(0, layoutToggle) end)
    list:HookScript("OnShow", function()
        layoutToggle()
        gearUI.Request()
    end)
    page:HookScript("OnShow", gearUI.Request)
    if list.SearchBox then list.SearchBox:HookScript("OnTextChanged", gearUI.Request) end
    if form and form.Init then hooksecurefunc(form, "Init", gearUI.Request) end
    if root and root.HookScript then root:HookScript("OnHide", function() if editor then editor:Hide() end end) end
    C_Timer.After(0, function()
        layoutToggle()
        gearUI.Refresh()
    end)
end

local events = CreateFrame("Frame")
local EVENTS = {
    PLAYER_EQUIPMENT_CHANGED = "equipment",
    PLAYER_LEVEL_UP = "character", SKILL_LINES_CHANGED = "character",
    LEARNED_SPELL_IN_TAB = "character", LEARNED_SPELL_IN_SKILL_LINE = "character",
    CHARACTER_POINTS_CHANGED = "talents", PLAYER_TALENT_UPDATE = "talents", ACTIVE_TALENT_GROUP_CHANGED = "talents",
    NEW_RECIPE_LEARNED = "recipes", TRADE_SKILL_SHOW = "recipes", TRADE_SKILL_DATA_SOURCE_CHANGED = "recipes",
    TRADE_SKILL_LIST_UPDATE = "list",
    ITEM_DATA_LOAD_RESULT = "item", GET_ITEM_INFO_RECEIVED = "item",
}
-- Events this client does not know are skipped instead of raising an error.
for event in pairs(EVENTS) do pcall(events.RegisterEvent, events, event) end
events:SetScript("OnEvent", function(_, event, itemID)
    local kind = EVENTS[event]
    if kind == "item" then
        if not gear.HasPending() and not gearUI.Waiting(itemID) then return end
        gear.ItemLoaded(itemID)
    elseif kind == "recipes" then
        gear.Invalidate("recipes")
        outputSet, categoryNames = nil, {}
    elseif kind == "equipment" or kind == "character" or kind == "talents" then
        gear.Invalidate(kind)
    end
    gearUI.Request()
end)
