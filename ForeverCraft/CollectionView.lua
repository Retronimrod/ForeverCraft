local _, addon = ...

-- "Recipe collection" page: docked as a side tab of the professions window and as a page of
-- the ForeverCraft ledger window (addon.ledger). Lists only create the visible rows.

local ledger, collection = addon.ledger, addon.collection
local ALL = collection.ALL
local ICON = "Interface\\Icons\\INV_Misc_Book_09"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local ROW_HEIGHT, NAV_HEIGHT, LINE_HEIGHT = 34, 20, 18
local STATUS_ICON = {
    learned = "Interface\\RaidFrame\\ReadyCheck-Ready",
    unlearned = "Interface\\RaidFrame\\ReadyCheck-NotReady",
}
local SLOT_NAMES = {
    CHEST = "INVTYPE_CHEST", FEET = "INVTYPE_FEET", HANDS = "INVTYPE_HAND", WRIST = "INVTYPE_WRIST",
    BACK = "INVTYPE_CLOAK", SHIELD = "INVTYPE_SHIELD", WAIST = "INVTYPE_WAIST",
    WEAPON1H = "INVTYPE_WEAPON", WEAPON2H = "INVTYPE_2HWEAPON",
}

-- Shared by the docked and the window page, so both show the same selection.
local state = { filters = collection.newFilters(), expanded = {} }
local views = {}

local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key]
end

local function currentKey()
    return addon.inventory.currentKey()
end

local function professionName(id)
    local lookup = C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID
    local info = lookup and lookup(id)
    if info and info.professionName and info.professionName ~= "" then return info.professionName end
    local guide = addon.professionGuides[id]
    return guide and guide.names and guide.names[GetLocale() == "deDE" and 2 or 1] or tostring(id)
end

local function professionIcon(id)
    return "Interface\\Icons\\" .. (collection.professionIcons[id] or "INV_Misc_QuestionMark")
end

local function characterName(key)
    local character = addon.inventory.db().characters[key]
    return character and character.name or key
end

local function recipeIcon(summary)
    if summary.outputItemID then
        local icon = select(5, C_Item.GetItemInfoInstant(summary.outputItemID))
        if icon then return icon end
    end
    return C_Spell.GetSpellTexture(summary.id) or QUESTION
end

local function categoryName(key)
    if key == "e" then return text("colCategoryEnchant") end
    if key == "other" then return text("colCategoryOther") end
    local slot = key:match("^e:(.+)$")
    if slot then return _G[SLOT_NAMES[slot] or ""] or slot end
    local class, subclass = key:match("^c(%d+):?(%d*)$")
    local name
    if subclass and subclass ~= "" then
        name = C_Item.GetItemSubClassInfo and C_Item.GetItemSubClassInfo(tonumber(class), tonumber(subclass))
    else
        name = C_Item.GetItemClassInfo and C_Item.GetItemClassInfo(tonumber(class))
    end
    return name and name ~= "" and name or key
end

local function sourceLabel(recipeID)
    local info = collection.sourceInfo(recipeID)
    local label = text("colSource_" .. info.primary)
    if info.unverified then label = label .. " (" .. text("colUnverified") .. ")" end
    return label
end

local function refreshAll()
    for _, view in ipairs(views) do view.refresh() end
end

local function select_(recipeID)
    state.selected = recipeID
    refreshAll()
end

-- Context menu -------------------------------------------------------------------------

local function insertLink(link)
    if ChatFrameUtil and ChatFrameUtil.InsertLink and ChatFrameUtil.InsertLink(link) then return end
    if ChatEdit_InsertLink and ChatEdit_InsertLink(link) then return end
    print("ForeverCraft: " .. link)
end

-- Only actions that are really possible for this recipe right now.
function collection.actions(recipeID, professionID)
    local summary = addon.recipeBook.summary(recipeID)
    if not summary then return {} end
    local entries = {}
    local function add(key, run) entries[#entries + 1] = { text(key), run } end
    add(collection.isFavorite(recipeID) and "colUnmark" or "colMark", function()
        collection.toggleFavorite(recipeID)
        refreshAll()
    end)
    local output = summary.outputItemID
    local link = output and select(2, C_Item.GetItemInfo(output))
    if link then add("colLink", function() insertLink(link) end) end
    local learned = addon.recipeBook.status(recipeID, currentKey(), professionID) == "learned"
    if learned and C_TradeSkillUI.OpenRecipe and addon.ProfessionWindowShows
        and addon.ProfessionWindowShows(professionID) then
        add("colOpen", function()
            if InCombatLockdown() then return end
            addon.CloseBank()
            C_TradeSkillUI.OpenRecipe(recipeID)
        end)
    end
    if learned then
        local reagents = addon.recipeBook.materials(recipeID)
        local record = addon.recipeBook.get(recipeID)
        if reagents and next(reagents) and record.reagentSource == "client" then
            add("colPlan", function() addon.PlanRecipe(recipeID, professionID) end)
        end
    end
    if addon.CanSearchAuction and addon.CanSearchAuction() then
        local recipeItem = not learned and summary.teachingItemID
        if recipeItem and addon.GetLoadedItemName(recipeItem) then
            add("colSearchRecipe", function() addon.SearchAuction(recipeItem) end)
        end
        if output and addon.GetLoadedItemName(output) then
            add("colSearchProduct", function() addon.SearchAuction(output) end)
        end
    end
    -- "Show on map" is not offered: no recipe source has recorded map coordinates yet.
    return entries
end

-- Detail lines -------------------------------------------------------------------------

local function sourceLines(add, recipeID, faction)
    local sources = addon.recipeBook.sources(recipeID)
    if not sources then add(text("colNoSource"), { color = "grey" }); return end
    local info = collection.sourceInfo(recipeID)
    for _, source in ipairs(sources) do
        local label = addon.SourceLabel(source.kind)
        if not source.verified then label = label .. " (" .. text("colUnverified") .. ")" end
        if source.offers then
            local data = addon.foreverData
            add(label .. " (ForeverData)")
            for i, offer in ipairs(data.sorted(source.offers, faction)) do
                if i > 4 then break end
                for _, line in ipairs(data.offerLines(offer, faction, source.kind == "vendor")) do
                    add(line[1], line[2] and { color = line[2] } or nil)
                end
            end
            if #source.offers > 4 then
                add("   " .. text("colMore"):format(#source.offers - 4), { color = "grey" })
            end
        elseif source.quests or source.drops then
            add(label .. " (ForeverData)")
            for _, line in ipairs(addon.foreverData.originLines(source, faction)) do
                add(line[1], line[2] and { color = line[2] } or nil)
            end
        elseif source.kind == "item" then
            local name = addon.GetLoadedItemName(source.itemID) or ("#" .. source.itemID)
            add(label .. ": " .. name, { itemID = source.itemID })
            if info.itemOnly then add(text("colItemOnly"), { color = "grey" }) end
            local item = addon.recipeBook.itemInfo(source.itemID)
            local bind = item and item.bindType
            if bind == 0 or bind == 2 or bind == 3 then add(text("colAuction"), { color = "grey" }) end
        else
            add(label)
            for i, npc in ipairs(source.npcs or {}) do
                if i > 4 then break end
                local line = "   " .. (npc.name or ("NPC " .. npc.id))
                local cost = npc.cost and npc.cost[1]
                if cost and cost.copper and GetMoneyString then line = line .. "  " .. GetMoneyString(cost.copper) end
                if cost and cost.currencyID then line = line .. ("  %dx #%d"):format(cost.amount, cost.currencyID) end
                add(line)
                if npc.faction and faction and npc.faction ~= faction then
                    local factionName = npc.faction == "Alliance" and (_G.FACTION_ALLIANCE or npc.faction)
                        or _G.FACTION_HORDE or npc.faction
                    add("   " .. text("colOtherFaction"):format(factionName), { color = "red" })
                end
            end
            local total = source.total or #(source.npcs or {})
            if total > 4 then add("   " .. text("colMore"):format(total - 4), { color = "grey" }) end
        end
    end
end

local function detailLines(recipeID, professionID)
    local lines = {}
    local function add(value, options)
        local line = options or {}
        line.text = value
        lines[#lines + 1] = line
    end
    local function head(key) add(text(key), { header = true }) end
    local record = addon.recipeBook.get(recipeID)
    if not record then return lines end
    local who = state.who
    local status = collection.status(recipeID, professionID, who)
    local _, unavailable = collection.specialization(addon.recipeBook.summary(recipeID), professionID, who, status)
    add(text("colStatus_" .. (unavailable and "unavailable" or status)),
        { color = status == "learned" and "green" or status == "unlearned" and "red" or "grey" })
    if record.outputItemID then
        local amount = text("colOutputUnknown")
        if record.outputMin then
            amount = record.outputMax and record.outputMax > record.outputMin
                and (record.outputMin .. "–" .. record.outputMax) or tostring(record.outputMin)
        end
        add(text("colOutput"):format(amount))
    elseif record.kind == "enchant" then
        add(text("colNoItem"))
    end

    head("colMaterials")
    local reagents = record.reagents
    if reagents and next(reagents) then
        local ids = {}
        for id in pairs(reagents) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            add(("%dx %s"):format(reagents[id], addon.GetLoadedItemName(id) or ("#" .. id)),
                { itemID = id, icon = select(5, C_Item.GetItemInfoInstant(id)) or QUESTION,
                    right = tostring(C_Item.GetItemCount(id, false)) })
        end
    else
        add(text("colMaterialsUnknown"), { color = "grey" })
    end
    if record.hasChoice then add(text("colChoice"), { color = "grey" }) end

    head("colThresholds")
    if record.gray then
        add(("|cffff8040%s|r   |cffffff00%s|r   |cff40bf40%s%s|r   |cff909090%s|r"):format(record.orange or "?",
            record.yellow or "?", record.greenApproximate and "~" or "", record.green or "?", record.gray))
    else
        add(text("colSkillUnknown"), { color = "grey" })
    end

    head("colRequirements")
    if record.requiredSkill then
        local value = text("colRequiredSkill"):format(record.requiredSkill)
        if not record.requiredSkillVerified then value = value .. " (" .. text("colUnverified") .. ")" end
        add(value)
    else
        add(text("colSkillUnknown"), { color = "grey" })
    end
    if record.specialization then
        add(text("colSpecialization"):format(C_Spell.GetSpellName(record.specialization) or record.specialization))
    end
    if record.requiredLevel then add(text("fdLevel"):format(record.requiredLevel)) end
    add(text("colOtherRequirements"), { color = "grey" })
    if record.dataStatus then
        add(addon.foreverData.statusText(record.dataStatus), { color = "grey" })
        if record.materialsDiffer then add(text("fdMaterialsDiffer"), { color = "grey" }) end
    end
    if record.skillConflict then add(text("fdConflict"), { color = "red" }) end

    head("colSources")
    local character = addon.inventory.db().characters[who ~= ALL and who or currentKey() or ""]
    sourceLines(add, recipeID, character and character.faction or UnitFactionGroup("player"))

    head("colKnownBy")
    local keys = collection.learnedBy(recipeID, professionID)
    for _, key in ipairs(keys) do add(characterName(key)) end
    if #keys == 0 then add(text("colKnownByNone"), { color = "grey" }) end
    return lines
end

-- View ---------------------------------------------------------------------------------

-- Vertical list that only creates as many rows as fit; create(parent) and paint(row, item).
-- height is one number for all rows or a function(item) for rows of different heights.
local function virtualList(parent, height, create, paint)
    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    addon.HideUnusedScrollbar(scroll)
    local rows, items, tops, total = {}, {}, {}, 0
    local variable = type(height) == "function"
    local function top(index) if variable then return tops[index] end return (index - 1) * height end
    local function size(index) if variable then return tops[index + 1] - tops[index] end return height end
    local function update()
        local offset, view = scroll:GetVerticalScroll() or 0, math.max(0, scroll:GetHeight())
        local first = 1
        if variable then
            while first < #items and tops[first + 1] <= offset do first = first + 1 end
        else
            first = math.floor(offset / height) + 1
        end
        local used, index = 0, first
        while items[index] and top(index) < offset + view + (variable and 1 or height) do
            used = used + 1
            local row = rows[used]
            if not row then row = create(content); rows[used] = row end
            row:SetHeight(size(index))
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -top(index))
            row:SetPoint("TOPRIGHT", 0, -top(index))
            paint(row, items[index])
            row:Show()
            index = index + 1
        end
        for i = used + 1, #rows do rows[i]:Hide() end
    end
    scroll:HookScript("OnVerticalScroll", update)
    scroll:HookScript("OnSizeChanged", update)
    function scroll.Set(list, width, reset)
        items = list
        if variable then
            tops, total = { 0 }, 0
            for i, item in ipairs(list) do
                total = total + height(item)
                tops[i + 1] = total
            end
        else
            total = #list * height
        end
        content:SetSize(math.max(1, width), math.max(1, total))
        local limit = math.max(0, total - scroll:GetHeight())
        if reset then scroll:SetVerticalScroll(0)
        elseif (scroll:GetVerticalScroll() or 0) > limit then scroll:SetVerticalScroll(limit) end
        update()
    end
    function scroll.TotalHeight() return total or 0 end
    return scroll
end

addon.virtualList = virtualList
addon.InsertLink = insertLink

local function itemTooltip(owner, itemID, spellID)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(itemID and ("item:" .. itemID) or ("spell:" .. spellID))
    GameTooltip:Show()
end

local function openMenu(owner, recipeID)
    addon.ui.contextMenu(owner, collection.actions(recipeID, state.profession))
end

local function createRecipeRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.active = row:CreateTexture(nil, "BACKGROUND")
    row.active:SetAllPoints()
    row.active:SetColorTexture(0.55, 0.4, 0.08, 0.35)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.star = CreateFrame("Button", nil, row)
    row.star:SetSize(18, 18)
    row.star:SetPoint("LEFT", 2, 0)
    row.star.texture = row.star:CreateTexture(nil, "ARTWORK")
    row.star.texture:SetAllPoints()
    row.star.texture:SetTexture("Interface\\Common\\ReputationStar")
    row.star.texture:SetTexCoord(0, 0.5, 0, 0.5)
    row.star:SetScript("OnClick", function()
        collection.toggleFavorite(row.recipeID)
        refreshAll()
    end)
    row.star:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(text(collection.isFavorite(row.recipeID) and "colUnmark" or "colMark"))
        GameTooltip:Show()
    end)
    row.star:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(26, 26)
    row.icon:SetPoint("LEFT", 24, 0)
    row.status = row:CreateTexture(nil, "ARTWORK")
    row.status:SetSize(15, 15)
    row.status:SetPoint("RIGHT", -6, 0)
    row.question = addon.ui.text(row, "GameFontNormalLarge", "CENTER", addon.ui.colors.grey)
    row.question:SetPoint("CENTER", row.status)
    row.question:SetText("?")
    row.skill = addon.ui.text(row, "GameFontHighlightSmall", "RIGHT")
    row.skill:SetPoint("RIGHT", row.status, "LEFT", -8, 0)
    row.skill:SetWidth(30)
    row.name = addon.ui.text(row, "GameFontHighlight")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 7, 1)
    row.name:SetPoint("RIGHT", row.skill, "LEFT", -6, 0)
    row.source = addon.ui.text(row, "GameFontHighlightSmall", "LEFT", addon.ui.colors.grey)
    row.source:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 7, -1)
    row.source:SetPoint("RIGHT", row.skill, "LEFT", -6, 0)
    row:SetScript("OnClick", function(self, button)
        if button == "RightButton" then openMenu(self, self.recipeID); return end
        select_(self.recipeID)
    end)
    row:SetScript("OnEnter", function(self)
        itemTooltip(self, self.itemID, self.recipeID)
        GameTooltip:AddLine(text("colRightClick"), 0.68, 0.68, 0.68)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

local function paintRecipeRow(row, item)
    row.recipeID, row.itemID = item.id, item.summary.outputItemID
    row.active:SetShown(state.selected == item.id)
    row.icon:SetTexture(recipeIcon(item.summary))
    row.icon:SetDesaturated(item.restricted)
    row.name:SetText(item.name)
    row.name:SetAlpha(item.restricted and 0.5 or 1)
    row.source:SetText(item.unavailable and text("colStatus_unavailable") or sourceLabel(item.id))
    row.skill:SetText(item.skill or "–")
    local icon = STATUS_ICON[item.status]
    row.status:SetShown(icon ~= nil and not item.unavailable)
    if icon then row.status:SetTexture(icon) end
    row.status:SetAlpha(item.status == "unlearned" and 0.65 or 1)
    row.question:SetShown(icon == nil or item.unavailable)
    row.star.texture:SetDesaturated(not item.favorite)
    row.star.texture:SetAlpha(item.favorite and 1 or 0.25)
end

local function createNavRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row.active = row:CreateTexture(nil, "BACKGROUND")
    row.active:SetAllPoints()
    row.active:SetColorTexture(0.55, 0.4, 0.08, 0.35)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.count = addon.ui.text(row, "GameFontHighlightSmall", "RIGHT", addon.ui.colors.grey)
    row.count:SetPoint("RIGHT", -4, 0)
    row.label = addon.ui.text(row, "GameFontNormalSmall")
    row:SetScript("OnClick", function(self)
        local entry = self.entry
        if entry.parent then
            -- A second click on the selected group folds it again.
            if state.filters.category == entry.key then state.expanded[entry.key] = not state.expanded[entry.key]
            else state.expanded[entry.key] = true end
        end
        state.filters.category = entry.key
        refreshAll()
    end)
    return row
end

local function paintNavRow(row, entry)
    row.entry = entry
    row.active:SetShown(state.filters.category == entry.key)
    local indent = entry.child and 20 or 6
    row.label:ClearAllPoints()
    row.label:SetPoint("LEFT", indent, 0)
    row.label:SetPoint("RIGHT", row.count, "LEFT", -4, 0)
    local mark = entry.parent and (state.expanded[entry.key] and "- " or "+ ") or ""
    row.label:SetText(mark .. entry.label)
    if entry.child then row.label:SetTextColor(0.95, 0.9, 0.8) else row.label:SetTextColor(1, 0.82, 0) end
    row.count:SetText(entry.count)
end

local function navEntries(categories)
    local parents, total = {}, 0
    for key, count in pairs(categories) do
        if not key:find(":") then
            parents[#parents + 1] = { key = key, label = categoryName(key), count = count }
            total = total + count
        end
    end
    table.sort(parents, function(a, b) return a.label < b.label end)
    local entries = { { label = text("colAllCategories"), count = total } }
    for _, parent in ipairs(parents) do
        local children = {}
        for key, count in pairs(categories) do
            if key:match("^(.-):") == parent.key then
                children[#children + 1] = { key = key, label = categoryName(key), count = count, child = true }
            end
        end
        table.sort(children, function(a, b) return a.label < b.label end)
        parent.parent = #children > 0
        entries[#entries + 1] = parent
        if state.expanded[parent.key] then
            for _, child in ipairs(children) do entries[#entries + 1] = child end
        end
    end
    return entries
end

local function ensureSelection()
    local current = currentKey()
    if not state.who then state.who = current or ALL end
    if state.who ~= ALL and state.who ~= current and not addon.inventory.db().characters[state.who] then
        state.who = ALL
    end
    if not state.profession then
        local character = addon.inventory.db().characters[current or ""]
        for _, id in ipairs(collection.professionOrder) do
            if character and character.professions and character.professions[id] then
                state.profession = id
                break
            end
        end
        state.profession = state.profession or collection.professionOrder[1]
    end
end

local function build(page)
    local ui = addon.ui
    local view = {}
    local refresh, lastKey

    -- Header: professions, character, progress.
    local professionButtons = {}
    for i, id in ipairs(collection.professionOrder) do
        local button = CreateFrame("Button", nil, page)
        button:SetSize(28, 28)
        button.icon = button:CreateTexture(nil, "ARTWORK")
        button.icon:SetAllPoints()
        button.icon:SetTexture(professionIcon(id))
        button.border = button:CreateTexture(nil, "OVERLAY")
        button.border:SetPoint("TOPLEFT", -9, 9)
        button.border:SetPoint("BOTTOMRIGHT", 9, -9)
        button.border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        button.border:SetBlendMode("ADD")
        button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        button:SetScript("OnClick", function()
            state.profession, state.selected = id, nil
            state.filters.category, state.expanded = nil, {}
            refreshAll()
        end)
        button:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(professionName(id))
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)
        button.id = id
        professionButtons[i] = button
    end

    local characterButton = ledger.dropdown(page, 190, function()
        local list = { { ALL, text("colAllCharacters") } }
        local current = currentKey()
        if current then list[#list + 1] = { current, text("colCurrent"):format(characterName(current)) } end
        for _, key in ipairs(addon.inventory.characterKeys()) do
            if key ~= current then list[#list + 1] = { key, characterName(key) } end
        end
        return list
    end, function(value) return state.who == value end,
        function(value) state.who = value; refreshAll() end)

    local progress = ui.barTrack(page, 18)
    local progressText = ui.text(progress, "GameFontHighlightSmall", "CENTER")
    progressText:SetPoint("CENTER")
    local progressHover = CreateFrame("Frame", nil, progress)
    progressHover:SetAllPoints()
    progressHover:EnableMouse(true)
    progressHover:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(text("colPreliminary"))
        for _, line in ipairs(view.reasons or {}) do GameTooltip:AddLine(line, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    progressHover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local counts = ui.text(page, "GameFontNormalSmall")
    local hint = ui.text(page, "GameFontHighlightSmall", "LEFT", ui.colors.orange)
    hint:SetWordWrap(true)

    -- Filters.
    local search = CreateFrame("EditBox", nil, page, "SearchBoxTemplate")
    search:SetSize(150, 22)
    local function choice(width, values, key, label)
        return ledger.dropdown(page, width, function()
            local list = {}
            for index, value in ipairs(values) do
                local stored = key == "skill" and index > 1 and index or value
                list[#list + 1] = { stored, label(value) }
            end
            return list
        end, function(value) return state.filters[key] == value end,
            function(value) state.filters[key] = value; refreshAll() end)
    end
    local statusButton = choice(140, collection.statuses, "status", function(value)
        return value == "all" and text("colStatusAll") or text("colStatus_" .. value)
    end)
    local sourceButton = choice(160, collection.sourceKinds, "source", function(value)
        return value == "all" and text("colSourceAll") or text("colSource_" .. value)
    end)
    local skillButton = choice(135, collection.skillRanges, "skill", function(value)
        if value == "all" then return text("colSkillAll") end
        if value == "unknown" then return text("colSkillUnknown") end
        return text("colSkillRange"):format(value[1], value[2])
    end)
    local moreButton = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
    moreButton:SetWidth(140)
    moreButton:SetupMenu(function(_, root)
        local function toggle(key)
            local function checked() return state.filters[key] end
            local function flip() state.filters[key] = not state.filters[key]; refreshAll() end
            if root.CreateCheckbox then root:CreateCheckbox(text(key == "favorites" and "colOnlyMarked"
                or "colHideForeign"), checked, flip)
            else root:CreateButton(text(key == "favorites" and "colOnlyMarked" or "colHideForeign"), flip) end
        end
        toggle("favorites")
        toggle("hideForeign")
        for quality = -1, 4 do
            local label = quality < 0 and text("bankQualityAll")
                or text("bankQualityMin"):format(_G["ITEM_QUALITY" .. quality .. "_DESC"] or quality)
            root:CreateRadio(label, function() return state.filters.quality == quality end,
                function() state.filters.quality = quality; refreshAll() end, quality)
        end
    end)
    moreButton:SetDefaultText(text("colFilters"))
    local reset = addon.ui.button(page, {})
    reset:SetSize(120, 22)
    reset:SetScript("OnClick", function()
        state.filters = collection.newFilters()
        search:SetText("")
        refreshAll()
    end)

    -- Body: categories, recipes, details.
    local nav = ledger.createBox(page)
    local middle = ledger.createBox(page)
    local detail = ledger.createBox(page)
    local navList = virtualList(nav, NAV_HEIGHT, createNavRow, paintNavRow)
    navList:SetPoint("TOPLEFT", 6, -8)
    navList:SetPoint("BOTTOMRIGHT", -26, 8)
    local recipeList = virtualList(middle, ROW_HEIGHT, createRecipeRow, paintRecipeRow)
    recipeList:SetPoint("TOPLEFT", 6, -8)
    recipeList:SetPoint("BOTTOMRIGHT", -26, 8)
    local empty = ui.text(middle, "GameFontHighlight", "CENTER", ui.colors.grey)
    empty:SetPoint("TOPLEFT", 20, -30)
    empty:SetPoint("TOPRIGHT", -20, -30)
    empty:SetWordWrap(true)

    local detailIcon = CreateFrame("Button", nil, detail)
    detailIcon:SetSize(38, 38)
    detailIcon:SetPoint("TOPLEFT", 10, -10)
    detailIcon.texture = detailIcon:CreateTexture(nil, "ARTWORK")
    detailIcon.texture:SetAllPoints()
    detailIcon:SetScript("OnEnter", function(self)
        if self.recipeID then itemTooltip(self, self.itemID, self.recipeID) end
    end)
    detailIcon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local detailName = ui.heading(detail, "GameFontNormal")
    detailName:SetPoint("TOPLEFT", detailIcon, "TOPRIGHT", 8, -2)
    detailName:SetPoint("RIGHT", detail, "RIGHT", -8, 0)
    detailName:SetHeight(34)
    detailName:SetWordWrap(true)
    local actions = addon.ui.button(detail, {})
    actions:SetSize(150, 22)
    actions:SetPoint("BOTTOM", 0, 10)
    actions:SetScript("OnClick", function(self) openMenu(self, state.selected) end)
    local detailEmpty = ui.text(detail, "GameFontHighlight", "CENTER", ui.colors.grey)
    detailEmpty:SetPoint("TOPLEFT", 14, -30)
    detailEmpty:SetPoint("TOPRIGHT", -14, -30)
    detailEmpty:SetWordWrap(true)
    local detailScroll = CreateFrame("ScrollFrame", nil, detail, "UIPanelScrollFrameTemplate")
    detailScroll:SetPoint("TOPLEFT", 8, -54)
    detailScroll:SetPoint("BOTTOMRIGHT", -26, 38)
    local detailContent = CreateFrame("Frame", nil, detailScroll)
    detailContent:SetSize(1, 1)
    detailScroll:SetScrollChild(detailContent)
    addon.HideUnusedScrollbar(detailScroll)
    local lineRows = {}

    local function paintDetail(width)
        local summary = state.selected and addon.recipeBook.summary(state.selected)
        detailEmpty:SetShown(not summary)
        detailEmpty:SetText(text("colSelect"))
        detailIcon:SetShown(summary ~= nil)
        detailName:SetShown(summary ~= nil)
        actions:SetShown(summary ~= nil)
        detailScroll:SetShown(summary ~= nil)
        if not summary then return end
        detailIcon.recipeID, detailIcon.itemID = state.selected, summary.outputItemID
        detailIcon.texture:SetTexture(recipeIcon(summary))
        detailName:SetText(collection.name(state.selected, summary))
        actions:SetText(text("colActions"))
        local lines, y = detailLines(state.selected, state.profession), 0
        for i, line in ipairs(lines) do
            local row = lineRows[i]
            if not row then
                row = CreateFrame("Frame", nil, detailContent)
                row.icon = row:CreateTexture(nil, "ARTWORK")
                row.icon:SetSize(16, 16)
                row.icon:SetPoint("TOPLEFT", 0, -1)
                row.right = ui.text(row, "GameFontHighlightSmall", "RIGHT", ui.colors.grey)
                row.right:SetPoint("TOPRIGHT", -2, -3)
                row.text = ui.text(row, "GameFontHighlightSmall")
                row.text:SetWordWrap(true)
                row:SetScript("OnEnter", function(self)
                    if self.itemID then itemTooltip(self, self.itemID) end
                end)
                row:SetScript("OnLeave", function() GameTooltip:Hide() end)
                lineRows[i] = row
            end
            local left = line.icon and 21 or 0
            row.itemID = line.itemID
            row:EnableMouse(line.itemID ~= nil)
            row.icon:SetShown(line.icon ~= nil)
            if line.icon then row.icon:SetTexture(line.icon) end
            row.right:SetText(line.right or "")
            row.text:SetFontObject(line.header and "GameFontNormal" or "GameFontHighlightSmall")
            local color = line.header and ui.colors.gold or ui.colors[line.color or "white"]
            row.text:SetTextColor(color[1], color[2], color[3])
            row.text:ClearAllPoints()
            row.text:SetPoint("TOPLEFT", left, -3)
            row.text:SetWidth(math.max(40, width - left - (line.right and 34 or 2)))
            row.text:SetText(line.text)
            if line.header and i > 1 then y = y + 8 end
            local height = math.max(LINE_HEIGHT, row.text:GetStringHeight() + 6)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -y)
            row:SetSize(width, height)
            row:Show()
            y = y + height
        end
        for i = #lines + 1, #lineRows do lineRows[i]:Hide() end
        detailContent:SetSize(width, math.max(1, y))
    end

    -- Places controls left to right and wraps; returns the used height.
    local function flow(controls, width, top)
        local x, y = 0, top
        for _, entry in ipairs(controls) do
            local control, extra = entry[1], entry[2] or 0
            local w = control:GetWidth() + extra
            if x > 0 and x + w > width then x, y = 0, y + 28 end
            control:ClearAllPoints()
            control:SetPoint("TOPLEFT", page, "TOPLEFT", 6 + x + extra, -y)
            x = x + w + 8
        end
        return y + 28
    end

    refresh = function()
        if not page:IsVisible() then return end
        ensureSelection()
        if ledger.observe then ledger.observe("collection") end
        local width, height = page:GetWidth(), page:GetHeight()
        if width <= 1 or height <= 1 then return end
        local filters, who, profession = state.filters, state.who, state.profession
        filters.query = search:GetText() or ""
        local rows, stats, categories = collection.query(profession, who, filters)

        -- The first row starts right of the window portrait, which reaches into the docked page.
        local x, y = 56, 4
        for _, button in ipairs(professionButtons) do
            if x + 30 > width - 6 then x, y = 6, y + 34 end
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", x, -y)
            local chosen = button.id == profession
            button.border:SetShown(chosen)
            button.icon:SetDesaturated(not chosen)
            x = x + 34
        end
        if x + 196 > width then x, y = 6, y + 34 end
        characterButton:ClearAllPoints()
        characterButton:SetPoint("TOPLEFT", math.max(x + 6, width - 196), -(y + 2))
        characterButton.Sync()
        y = y + 36

        local percent = stats.total > 0 and math.floor(stats.learned / stats.total * 100) or 0
        progress:ClearAllPoints()
        progress:SetPoint("TOPLEFT", 6, -y)
        progress:SetWidth(width - 12)
        progress.Set(stats.total > 0 and stats.learned / stats.total or 0, ui.colors.green, width - 12)
        progressText:SetText(professionName(profession) .. ": "
            .. text("colProgress"):format(stats.learned, stats.total, percent) .. " · " .. text("colPreliminary"))
        view.reasons = { text("colAvailability") }
        if stats.restricted > 0 then
            view.reasons[#view.reasons + 1] = text("colRestricted"):format(stats.restricted)
        end
        if stats.unknown > 0 then view.reasons[#view.reasons + 1] = text("colScanHint") end
        y = y + 22
        counts:ClearAllPoints()
        counts:SetPoint("TOPLEFT", 8, -y)
        counts:SetPoint("RIGHT", page, "RIGHT", -8, 0)
        counts:SetText(text("colCounts"):format(stats.learned, stats.unlearned, stats.unknown, stats.favorites))
        y = y + 16
        local needsScan = not collection.recorded(profession, who)
        hint:SetShown(needsScan)
        if needsScan then
            hint:ClearAllPoints()
            hint:SetPoint("TOPLEFT", 8, -y)
            hint:SetWidth(width - 16)
            hint:SetText(text("colScanHint"))
            y = y + hint:GetStringHeight() + 4
        end

        statusButton.Sync()
        sourceButton.Sync()
        skillButton.Sync()
        if moreButton.OverrideText then moreButton:OverrideText(text("colFilters")) end
        reset:SetText(text("colReset"))
        y = flow({ { search, 6 }, { statusButton }, { sourceButton }, { skillButton }, { moreButton }, { reset } },
            width - 12, y + 2)

        local navWidth = math.max(130, math.min(190, math.floor(width * 0.2)))
        local detailWidth = math.max(200, math.min(300, math.floor(width * 0.32)))
        local middleWidth = width - navWidth - detailWidth - 12
        for _, entry in ipairs({ { nav, 0, navWidth }, { middle, navWidth + 6, middleWidth },
            { detail, navWidth + middleWidth + 12, detailWidth } }) do
            entry[1]:ClearAllPoints()
            entry[1]:SetPoint("TOPLEFT", entry[2], -(y + 2))
            entry[1]:SetPoint("BOTTOMLEFT", entry[2], 0)
            entry[1]:SetWidth(entry[3])
        end

        -- Only a changed selection or filter moves the list back to the top.
        local key = table.concat({ profession, who, filters.query, filters.status, filters.source,
            tostring(filters.skill), filters.quality, tostring(filters.favorites), tostring(filters.hideForeign),
            tostring(filters.category) }, "|")
        local moved = key ~= lastKey
        lastKey = key
        navList.Set(navEntries(categories), navWidth - 32)
        recipeList.Set(rows, middleWidth - 32, moved)
        empty:SetShown(#rows == 0)
        empty:SetText(text("colEmpty"))
        paintDetail(detailWidth - 36)
    end
    view.refresh = refresh

    local pending
    local function queue(delay)
        if pending or not page:IsVisible() then return end
        pending = true
        C_Timer.After(delay or 0.05, function() pending = false; refresh() end)
    end
    view.queue = queue
    view.scrollTo = function(recipeID)
        local rows = collection.query(state.profession, state.who, state.filters)
        for i, row in ipairs(rows) do
            if row.id == recipeID then recipeList:SetVerticalScroll((i - 1) * ROW_HEIGHT) end
        end
    end
    search:HookScript("OnTextChanged", function() queue(0.2) end)
    page:SetScript("OnShow", function() queue(0) refresh() end)
    page:SetScript("OnSizeChanged", function() queue() end)
    -- Item data arrives late; coalesce into at most one refresh per half second.
    page:RegisterEvent("ITEM_DATA_LOAD_RESULT")
    page:RegisterEvent("BAG_UPDATE_DELAYED")
    page:SetScript("OnEvent", function() queue(0.5) end)
    views[#views + 1] = view
    page.refresh = refresh
    local function copy(source)
        local result = {}
        for key, value in pairs(source) do result[key] = value end
        return result
    end
    function page.navSave()
        return { profession = state.profession, selected = state.selected, who = state.who,
            filters = copy(state.filters) }, tostring(state.profession) .. ":" .. tostring(state.selected or "")
    end
    function page.navLoad(data)
        state.profession, state.selected, state.who = data.profession, data.selected, data.who
        state.filters = copy(data.filters)
        refreshAll()
        if state.selected then view.scrollTo(state.selected) end
    end
    function page.navPath(data)
        local history = addon.nav
        local path = { { label = history.text("navProfessions"), go = addon.OpenProfessionOverview },
            { label = history.professionName(data.profession) },
            { label = history.text("navRecipes"), go = data.selected and function()
                state.selected = nil
                refreshAll()
            end or nil } }
        if data.selected then
            path[4] = { label = collection.name(data.selected, addon.recipeBook.summary(data.selected)) }
        end
        return path
    end
end

addon.recipeBook.onChange(function()
    for _, view in ipairs(views) do view.queue() end
end)

-- Opens the collection at a recipe (entry point for later profession guides).
function addon.ShowRecipeInCollection(recipeID, professionID)
    local summary = addon.recipeBook.summary(recipeID)
    if not summary then return false end
    state.profession = professionID or summary.professionID
    state.filters, state.selected = collection.newFilters(), recipeID
    ensureSelection()
    ledger.show("collection")
    for _, view in ipairs(views) do
        view.refresh()
        view.scrollTo(recipeID)
    end
    return true
end

ledger.addPage("collection", "collectionTitle", build, ICON)
-- Not a main area: its tab only shows while recipes are open (from a profession or /fcrecipes).
ledger.pages[#ledger.pages].onDemand = true
local page = ledger.pages[#ledger.pages]
page.description, page.compact = "navCollectionDesc", true

SLASH_FOREVERCRAFTRECIPES1 = "/fcrecipes"
SlashCmdList.FOREVERCRAFTRECIPES = function()
    if ledger.frame and ledger.frame:IsShown() then ledger.frame:Hide() else ledger.show("collection") end
end
