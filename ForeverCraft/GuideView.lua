local _, addon = ...

-- Level route window inside the profession guide panel. All numbers come from
-- addon.planner via addon.guide; nothing here is protected, so it works in combat.

local guide = addon.guide
local text = guide.text
local MATERIAL_HEIGHT, DETAIL_WIDTH = 22, 270
-- Route list: steps of one height with one column layout.
local CARD_HEIGHT, GAP, ICON, ACTION_WIDTH = 52, 3, 32, 30
local GEAR = "Interface\\AddOns\\ForeverCraft\\Art\\SettingsGear"
local GOLD_EDGE = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local ICONS = {
    trainer = "Interface\\GossipFrame\\TrainerGossipIcon",
    acquire = "Interface\\Icons\\INV_Scroll_03",
    rankItem = "Interface\\Icons\\INV_Misc_Book_09",
    stop = "Interface\\RaidFrame\\ReadyCheck-NotReady",
}
local TAKE = "Interface\\Icons\\INV_Misc_Bag_08"
local WARNING = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew"
local CHECK = "Interface\\RaidFrame\\ReadyCheck-Ready"
local COLUMNS = {
    { "item", "gdMatItem" }, { "need", "gdMatNeed", 56 }, { "bags", "gdMatBags", 56 }, { "bank", "gdMatBank", 50 },
    { "others", "gdMatOthers", 50 }, { "route", "gdMatRoute", 62 }, { "buy", "gdMatBuy", 60 },
    { "cost", "gdMatCost", 92 },
}

local function recipeIcon(recipeID)
    local summary = addon.recipeBook.summary(recipeID)
    local output = summary and summary.outputItemID
    local icon = output and select(5, C_Item.GetItemInfoInstant(output))
    return icon or C_Spell.GetSpellTexture(recipeID) or QUESTION
end

local function itemIcon(itemID)
    return select(5, C_Item.GetItemInfoInstant(itemID)) or QUESTION
end

local function professionBackground(id)
    local atlases = { [171] = "Alchemy", [164] = "Blacksmithing", [185] = "Cooking", [333] = "Enchanting",
        [202] = "Engineering", [165] = "Leatherworking", [186] = "Mining", [197] = "Tailoring" }
    local atlas = atlases[id] and ("Professions-Recipe-Background-" .. atlases[id])
    if atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then return atlas end
    return "Professions-Recipe-Background"
end

local function tooltip(owner, itemID, recipeID, extra)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if itemID then GameTooltip:SetHyperlink("item:" .. itemID)
    elseif recipeID then GameTooltip:SetHyperlink("spell:" .. recipeID)
    else GameTooltip:SetText(extra or "") ; extra = nil end
    if extra then GameTooltip:AddLine(extra, 0.68, 0.68, 0.68, true) end
    GameTooltip:Show()
end

local function hideTooltip() GameTooltip:Hide() end

local function button(parent, width, height)
    local control = addon.ui.button(parent, {})
    control:SetSize(width, height or 22)
    return control
end

-- Dark panel in a golden frame.
local function framed(parent, edge)
    local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    box:SetBackdrop({ edgeFile = GOLD_EDGE, edgeSize = edge or 12 })
    box.fill = box:CreateTexture(nil, "BACKGROUND")
    box.fill:SetPoint("TOPLEFT", 3, -3)
    box.fill:SetPoint("BOTTOMRIGHT", -3, 3)
    box.fill:SetColorTexture(0.075, 0.052, 0.036, 0.94)
    box:SetBackdropBorderColor(0.62, 0.47, 0.24, 0.85)
    return box
end

local function canOpen(recipeID, professionID)
    return C_TradeSkillUI.OpenRecipe and addon.ProfessionWindowShows and addon.ProfessionWindowShows(professionID)
        and addon.recipeBook.status(recipeID, addon.inventory.currentKey(), professionID) == "learned"
end

local function openRecipe(recipeID)
    if InCombatLockdown() then return end
    if addon.CloseProfessionGuide then addon.CloseProfessionGuide() end
    C_TradeSkillUI.OpenRecipe(recipeID)
end

function addon.BuildRouteView(parent, onTraining)
    local ui, ledger = addon.ui, addon.ledger
    local view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints()
    view:Hide()
    local state = { tab = "route", sort = "buy", descending = true, checked = {} }
    view.state = state
    local refresh, calculate

    -- Header: the profession in the window's grey header area, right of its portrait -------
    local head = CreateFrame("Frame", nil, view)
    local profession = CreateFrame("Button", nil, head)
    profession:SetSize(42, 42)
    profession:SetPoint("TOPLEFT", 11, -11)
    profession.texture = profession:CreateTexture(nil, "ARTWORK")
    profession.texture:SetAllPoints()
    addon.ui.rowHighlight(profession)
    local title = ui.heading(head, "GameFontNormalLarge")
    local skillText = ui.text(head, "GameFontHighlight")
    local targetLabel = ui.text(head, "GameFontNormal")
    local target = CreateFrame("EditBox", nil, head, "NumericInputSpinnerTemplate")
    target:SetWidth(40)
    target:SetAutoFocus(false)
    target:SetMaxLetters(3)
    target.clampIfInputExceedsRange = true
    target:SetMinMaxValues(1, guide.MAX_TARGET)
    local function applyTarget()
        local value = tonumber(target:GetText())
        target:ClearFocus()
        if value and value ~= guide.target(state.profession, state.target) then
            value = guide.target(state.profession, value)
            state.target, guide.settings().target = value, value
            calculate()
        end
    end
    target:SetScript("OnEnterPressed", applyTarget)
    target:SetScript("OnEscapePressed", target.ClearFocus)

    view.targetBox, view.selectLabel = target, nil
    local strategy = ledger.dropdown(view, 220, function()
        local list = {}
        for _, key in ipairs(guide.STRATEGIES) do list[#list + 1] = { key, text("gdStrategy_" .. key) } end
        return list
    end, function(value) return guide.settings().strategy == value end,
        function(value) guide.settings().strategy = value; calculate() end)
    strategy:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        for _, key in ipairs(guide.STRATEGIES) do
            GameTooltip:AddLine(text("gdStrategy_" .. key), 1, 0.82, 0)
            GameTooltip:AddLine(text("gdStrategyTip_" .. key), 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    strategy:HookScript("OnLeave", hideTooltip)

    -- Options behind a cog: choices, the trainer overview and excluded recipes.
    local function optionsMenu(_, menu)
        for _, entry in ipairs(guide.OPTIONS) do
            local key = entry[1]
            local function checked() return guide.option(key) end
            local function flip()
                guide.toggleOption(key)
                calculate()
            end
            if menu.CreateCheckbox then menu:CreateCheckbox(text(entry[2]), checked, flip)
            else menu:CreateButton(text(entry[2]), flip) end
        end
        local excluded = guide.excludedList()
        local function hiding() return guide.settings().hideDone == true end
        local function flipDone()
            guide.settings().hideDone = not hiding() or nil
            refresh()
        end
        if menu.CreateCheckbox then menu:CreateCheckbox(text("trHideDone"), hiding, flipDone)
        else menu:CreateButton(text("trHideDone"), flipDone) end
        if menu.CreateDivider then menu:CreateDivider() end
        menu:CreateButton(text("gdTraining"), function() onTraining() end)
        if #excluded == 0 then
            menu:CreateButton(text("gdExcludedNone"), function() end)
        else
            if menu.CreateTitle then menu:CreateTitle(text("gdExcluded")) end
            for _, id in ipairs(excluded) do
                menu:CreateButton(guide.recipeName(id), function()
                    guide.setExcluded(id, false)
                    calculate()
                end)
            end
        end
    end
    local options = button(head, 26, 24)
    local cog = options:CreateTexture(nil, "OVERLAY")
    cog:SetSize(15, 15)
    cog:SetPoint("CENTER")
    cog:SetTexture(GEAR)
    options:SetScript("OnClick", function(self)
        local menus = _G.MenuUtil
        if menus and menus.CreateContextMenu then menus.CreateContextMenu(self, optionsMenu) end
    end)
    options:SetScript("OnEnter", function(self) tooltip(self, nil, nil, text("gdOptions")) end)
    options:SetScript("OnLeave", hideTooltip)
    view.OptionsMenu = optionsMenu
    local run = button(view, 140, 24)

    -- Key figures: the summary tiles of the bank and finance pages.
    -- One line per figure: icon, label at the left, amount at the right.
    local function figureTile(icon, highlighted)
        local tile = ui.tile(view, icon, highlighted, true)
        tile:EnableMouse(true)
        tile.icon:ClearAllPoints()
        tile.icon:SetPoint("LEFT", 10, 0)
        tile.label:ClearAllPoints()
        tile.label:SetPoint("LEFT", tile.icon, "RIGHT", 7, 0)
        tile.label:SetJustifyH("LEFT")
        tile.value:ClearAllPoints()
        tile.value:SetPoint("RIGHT", tile, "RIGHT", -10, 0)
        tile.value:SetJustifyH("RIGHT")
        return tile
    end
    local tiles = {
        figureTile("Interface\\Icons\\INV_Misc_Coin_01"), figureTile("Interface\\Icons\\INV_Misc_Coin_03"),
        figureTile("Interface\\Icons\\INV_Misc_Note_01", true),
    }
    view.tiles = tiles
    local tileFrame = CreateFrame("Frame", nil, view)
    tileFrame:SetSize(1, 1)
    -- which part of the wanted range the figures belong to, if not all of it
    local section = ui.text(view, "GameFontNormalSmall", "CENTER", ui.colors.orange)
    view.section = section
    local TILE_HEIGHT, TILE_GAP = 32, 6

    local function stringWidth(font) return math.ceil(font:GetStringWidth() or 0) end

    -- Three equal boxes side by side; one below the other when a label or an amount would
    -- not fit into a third. -> the used height
    local function paintTiles(y, width, shown, figures, explanations, captions)
        local keys = { "gdShortGold", "gdShortRevenue", "gdShortNet" }
        local titles = { "gdGold", "gdRevenue", "gdNet" }
        local C = ui.colors
        local net = guide.netColor(shown)
        local colors = { C.white, C.white, net == "green" and C.green or net == "red" and C.red or C.white }
        local wanted = 0
        for i, tile in ipairs(tiles) do
            local figure = figures and figures[i]
            -- incomplete or estimated: a star here, said in the tooltip
            tile.label:SetText(text(keys[i]) .. (captions[i] and " |cffff9933*|r" or ""))
            tile.value:SetFontObject("GameFontHighlight")
            tile.value:SetText(figure and figure[2]:gsub(" %*$", "") or "–")
            tile.value:SetTextColor(colors[i][1], colors[i][2], colors[i][3])
            tile.title = text(titles[i])
            tile.lines = explanations and explanations[i]
            wanted = math.max(wanted, stringWidth(tile.label) + stringWidth(tile.value) + 59)
        end
        local full = width - 12
        local third = math.floor((full - 2 * TILE_GAP) / 3)
        -- before the boxes are stacked, the amounts are tried in the smaller font
        if wanted > third then
            wanted = 0
            for _, tile in ipairs(tiles) do
                tile.value:SetFontObject("GameFontHighlightSmall")
                wanted = math.max(wanted, stringWidth(tile.label) + stringWidth(tile.value) + 59)
            end
        end
        local stacked = wanted > third
        tileFrame:ClearAllPoints()
        tileFrame:SetPoint("TOPLEFT", view, "TOPLEFT", 6, 0)
        for i, tile in ipairs(tiles) do
            local boxWidth = stacked and full or third
            tile:ClearAllPoints()
            tile:SetSize(boxWidth, TILE_HEIGHT)
            tile:SetPoint("TOPLEFT", tileFrame, "TOPLEFT", stacked and 0 or (i - 1) * (third + TILE_GAP),
                -(y + (stacked and (i - 1) * (TILE_HEIGHT + 3) or 0)))
            if stringWidth(tile.label) + stringWidth(tile.value) + 59 > boxWidth then
                tile.value:SetFontObject("GameFontHighlightSmall")
            end
        end
        return stacked and 3 * TILE_HEIGHT + 6 or TILE_HEIGHT
    end

    -- Warnings: only a yellow triangle; hover sums up, a click opens the texts.
    local notes = CreateFrame("Button", nil, head)
    notes:SetSize(24, 24)
    local triangle = notes:CreateTexture(nil, "ARTWORK")
    triangle:SetAllPoints()
    triangle:SetTexture(WARNING)
    addon.ui.rowHighlight(notes)
    notes:SetScript("OnEnter", function(self)
        local list = self.lines or {}
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(text("gdNotes"):format(#list))
        for i = 1, math.min(3, #list) do GameTooltip:AddLine("• " .. list[i], 1, 1, 1, true) end
        for _, line in ipairs(self.footer or {}) do GameTooltip:AddLine(line, 0.6, 0.6, 0.6, true) end
        GameTooltip:AddLine(text("gdNotesOpen"), 0.68, 0.68, 0.68, true)
        GameTooltip:Show()
    end)
    notes:SetScript("OnLeave", hideTooltip)
    notes:SetScript("OnClick", function()
        state.showNotes = not state.showNotes or nil
        if state.showNotes then state.selected, state.tab = nil, "route" end
        GameTooltip:Hide()
        refresh()
    end)

    -- Each key figure explains its own calculation.
    for _, tile in ipairs(tiles) do
        tile:SetScript("OnEnter", function(self)
            if not self.lines then return end
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText(self.title or "")
            for _, line in ipairs(self.lines) do
                if type(line) == "table" then GameTooltip:AddDoubleLine(line[1], line[2], 1, 0.82, 0, 1, 1, 1)
                else GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true) end
            end
            GameTooltip:Show()
        end)
        tile:SetScript("OnLeave", hideTooltip)
    end

    profession:SetScript("OnClick", function(self)
        local entries = {}
        for _, entry in ipairs(self.list or {}) do
            entries[#entries + 1] = { entry.name, function() view.Open(entry.id) end }
        end
        ui.contextMenu(self, entries)
    end)
    profession:SetScript("OnEnter", function(self) tooltip(self, nil, nil, text("gdSwitchProfession")) end)
    profession:SetScript("OnLeave", hideTooltip)

    -- Content ---------------------------------------------------------------------------
    local content = ledger.createBox(view)
    local background = content:CreateTexture(nil, "BACKGROUND", nil, 1)
    background:SetPoint("TOPLEFT", 3, -3)
    background:SetPoint("BOTTOMRIGHT", -3, 3)
    background:SetAlpha(0.55)
    local tabs = ui.tabs(content, { "route", "materials" }, function(key)
        return text(key == "route" and "gdTabRoute" or "gdTabMaterials")
    end, function(key)
        if addon.nav then addon.nav.snapshot() end
        state.tab = key
        refresh(true)
    end)
    -- filter row and status line as on the bank and finance pages
    local filterLine = ui.divider(content)
    filterLine:SetPoint("TOPLEFT", 10, -36)
    filterLine:SetPoint("TOPRIGHT", -10, -36)
    local status = ui.statusBar(content)
    status:SetPoint("BOTTOMLEFT", 12, 6)
    status:SetPoint("BOTTOMRIGHT", -12, 6)
    view.status = status
    strategy:SetFrameLevel(content:GetFrameLevel() + 3)
    run:SetFrameLevel(content:GetFrameLevel() + 3)
    local message = ui.text(content, "GameFontHighlight", "CENTER")
    message:SetPoint("TOPLEFT", 30, -70)
    message:SetPoint("TOPRIGHT", -30, -70)
    message:SetWordWrap(true)

    -- Progress of the calculation between strategy and button: the share really done of the
    -- current phase; without one the bar only runs.
    local progress = CreateFrame("StatusBar", nil, content)
    progress:SetHeight(14)
    progress:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    progress:SetStatusBarColor(0.85, 0.62, 0.12)
    progress:SetMinMaxValues(0, 1)
    progress:SetFrameLevel(content:GetFrameLevel() + 3)
    local track = progress:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(0, 0, 0, 0.55)
    progress.label = ui.text(progress, "GameFontHighlightSmall", "CENTER")
    progress.label:SetPoint("LEFT", 4, 0)
    progress.label:SetPoint("RIGHT", -4, 0)
    progress:Hide()
    view.progress = progress
    local running = 0
    progress:SetScript("OnUpdate", function(self, elapsed)
        if not self.endless then return end
        running = (running + (elapsed or 0) * 0.8) % 1
        self:SetValue(running)
    end)
    local function paintProgress()
        local phase = state.phase
        progress:SetShown(state.running or state.succeeded or false)
        if state.succeeded then
            progress.endless = false
            progress:SetValue(1)
            progress.label:SetText(text("gdDoneCalc"))
            return
        end
        if not state.running then return end
        local label = phase and text("gdPhase_" .. phase.name) or text("gdCalculating")
        if phase and phase.total and phase.total > 0 then
            local share = math.min(1, phase.done / phase.total)
            progress.endless = false
            progress:SetValue(share)
            label = label .. "  " .. math.floor(share * 100) .. " %"
        else
            progress.endless = true
        end
        progress.label:SetText(label)
    end

    -- Outdated prices: one line above the list, details in its tooltip.
    local warning = CreateFrame("Button", nil, content)
    warning:SetHeight(20)
    warning:SetFrameLevel(content:GetFrameLevel() + 3)
    local sign = warning:CreateTexture(nil, "ARTWORK")
    sign:SetSize(14, 14)
    sign:SetPoint("LEFT", 2, 0)
    sign:SetTexture(WARNING)
    warning.text = ui.text(warning, "GameFontNormalSmall", "LEFT", ui.colors.orange)
    warning.text:SetPoint("LEFT", 22, 0)
    warning.text:SetPoint("RIGHT", -150, 0)
    warning.update = button(warning, 140, 20)
    warning.update:SetPoint("RIGHT")
    local function warningTip(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(text("gdStaleTitle"))
        for _, line in ipairs(warning.lines or {}) do
            if type(line) == "table" then GameTooltip:AddDoubleLine(line[1], line[2], 1, 0.82, 0, 1, 1, 1)
            else GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true) end
        end
        if not guide.canRefreshPrices() then GameTooltip:AddLine(text("gdUpdateNeedsAH"), 1, 0.6, 0.2, true) end
        GameTooltip:Show()
    end
    warning:SetScript("OnEnter", warningTip)
    warning:SetScript("OnLeave", hideTooltip)
    warning.update:SetScript("OnEnter", warningTip)
    warning.update:SetScript("OnLeave", hideTooltip)
    warning.update:SetScript("OnClick", function()
        if state.updated then calculate()
        elseif guide.refreshPrices(warning.items) then state.searched = true end
    end)
    warning:Hide()
    view.warning = warning

    -- The started route of the shown profession, unless the player looks at a new proposal.
    local function activeRoute()
        local route = addon.tracker and addon.tracker.get(state.profession)
        if route and not state.proposal then return route end
    end

    local function shownResult()
        local route = activeRoute()
        if route then return route.result, route end
        return state.result
    end

    local function craftSteps()
        local list = {}
        local shown = shownResult()
        for _, step in ipairs(shown and shown.steps or {}) do
            if step.type == "craft" then list[#list + 1] = step end
        end
        return list
    end

    local function exclude(recipeID)
        guide.setExcluded(recipeID, true)
        state.selected = nil
        calculate()
    end

    -- Takes sections into the shopping and farming list; selection nil = whole route. Of a
    -- started route only what is still open is taken.
    local function take(selection)
        local shown, route = shownResult()
        if not shown or not addon.PlanRouteResult then return end
        if route then
            local rest, map = addon.tracker.remaining(route)
            if selection then
                if selection.type then selection = map[selection]
                else
                    local set = {}
                    for entry in pairs(selection) do
                        if map[entry] then set[map[entry]] = true end
                    end
                    selection = set
                end
                if not selection then return end
            end
            shown = rest
        end
        local report, said = addon.PlanRouteResult(shown, selection, "both")
        if not report then return end
        if selection and not selection.type then state.checked = {} end
        local token = {}
        state.feedback, state.feedbackToken = said, token
        refresh()
        C_Timer.After(8, function()
            if state.feedbackToken == token then state.feedback = nil; refresh() end
        end)
    end

    -- Everything that can be checked: sections and their intermediates.
    local function selectable()
        local list = {}
        for _, step in ipairs(craftSteps()) do
            for _, part in ipairs(step.intermediates or {}) do list[#list + 1] = part end
            list[#list + 1] = step
        end
        return list
    end

    local function checkedSteps()
        local set, n = {}, 0
        for _, entry in ipairs(selectable()) do
            if state.checked[entry] then set[entry], n = true, n + 1 end
        end
        return set, n
    end

    local function actions(row)
        local entries = {}
        local function add(key, callback) entries[#entries + 1] = { text(key), callback } end
        local recipeID, professionID = row.recipeID, row.professionID or state.profession
        if row.kind == "craft" then
            add("gdShowDetails", function() state.selected = row.step; state.tab = "route"; refresh() end)
        end
        add("gdShowCollection", function() addon.ShowRecipeInCollection(recipeID, professionID) end)
        local shown = shownResult()
        if addon.PlanRouteResult and shown and #craftSteps() > 0 then
            if row.step and row.step.type == "craft" then
                add("gdPlanStep", function() take(row.step) end)
            end
            add("gdPlanRoute", function() take(nil) end)
        end
        if canOpen(recipeID, professionID) then add("colOpen", function() openRecipe(recipeID) end) end
        add("gdExclude", function() exclude(recipeID) end)
        local summaryData = addon.recipeBook.summary(recipeID)
        local link = summaryData and summaryData.outputItemID
            and select(2, C_Item.GetItemInfo(summaryData.outputItemID))
        if link and addon.InsertLink then add("colLink", function() addon.InsertLink(link) end) end
        return entries
    end
    view.actions = actions

    -- Route list: flat rows in the order they are carried out.
    local compact, listWidth = false, 600

    -- Every step uses the same columns: box | skill range | icon | text | cost | action.
    local function columnsOfRow()
        if compact then return { range = 60, icon = 94, text = 134, cost = 96 } end
        return { range = 72, icon = 108, text = 150, cost = 124 }
    end

    local function rowHeight() return CARD_HEIGHT + GAP end

    -- State of a step as a short coloured text.
    local function sectionState(data)
        if data.done then return "|cff9d9d9d" .. text("gdDone") .. "|r" end
        if data.blocked then return "|cffff9933" .. text("gdBlocked") .. "|r" end
        if data.warn then return "|cffff9933" .. data.warn .. "|r" end
        local ready = (data.missing or 0) > 0 and text("gdBuy"):format(data.missing)
            or ("|cff59d959" .. text("gdReady") .. "|r")
        if data.unconfirmed then
            return ready .. "  ·  |cffff9933" .. text("gdCardUnconfirmed") .. ": "
                .. table.concat(data.flags or {}, ", ") .. "|r"
        end
        return ready
    end

    -- -> the second and third line of a step
    local function rowLines(data)
        local second, third = data.kind == "craft" and data.numbers or data.detail or "", data.reason
        if data.done then second = text("gdDone") .. "  ·  " .. second
        elseif data.blocked and data.kind == "craft" then
            second = "|cffff9933" .. text("gdBlocked") .. "|r  ·  " .. second
        elseif data.kind == "craft" and data.unconfirmed then
            second = second .. "  ·  |cffff9933" .. text("gdCardUnconfirmed") .. "|r"
        end
        if data.warn and not data.done then third = data.warn end
        if data.hint then third = third or ("|cff9d9d9d" .. data.hint .. "|r") end
        return second, third
    end

    local function createRouteRow(listParent)
        local row = CreateFrame("Button", nil, listParent)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.card = CreateFrame("Frame", nil, row)
        row.card:SetFrameLevel(row:GetFrameLevel())
        row.card.fill = row.card:CreateTexture(nil, "BACKGROUND")
        row.card.fill:SetAllPoints()
        -- the line belongs to the row itself, so no neighbour can paint over it
        row.line = ui.divider(row)
        row.line:SetPoint("BOTTOMLEFT", 4, 1)
        row.line:SetPoint("BOTTOMRIGHT", -4, 1)
        row.card.marker = row.card:CreateTexture(nil, "ARTWORK")
        row.card.marker:SetWidth(2)
        row.card.marker:SetPoint("TOPLEFT", 0, -4)
        row.card.marker:SetPoint("BOTTOMLEFT", 0, 4)
        row.card.marker:SetColorTexture(1, 0.82, 0, 0.9)
        addon.ui.rowHighlight(row)
        local face = CreateFrame("Frame", nil, row)
        face:SetAllPoints(row.card)
        face:SetFrameLevel(row:GetFrameLevel() + 1)
        row.face = face
        -- Everything a row can show; each paint starts with all of it hidden.
        row.parts = {}
        local function part(name, region)
            row[name] = region
            row.parts[#row.parts + 1] = region
            return region
        end
        part("check", CreateFrame("CheckButton", nil, face, "UICheckButtonTemplate")):SetSize(24, 24)
        row.check:SetScript("OnClick", function(self)
            local data = row.data
            if data.kind ~= "craft" and data.kind ~= "intermediate" then return end
            state.checked[data.part or data.step] = self:GetChecked() and true or nil
            refresh()
        end)
        part("range", ui.text(face, "GameFontNormal", "CENTER"))
        part("icon", face:CreateTexture(nil, "ARTWORK"))
        part("badge", face:CreateTexture(nil, "OVERLAY")):SetSize(14, 14)
        row.badge:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 5, -4)
        part("title", ui.text(face, "GameFontNormal"))
        part("info", ui.text(face, "GameFontHighlightSmall"))
        part("reason", ui.text(face, "GameFontHighlightSmall", "LEFT", ui.colors.orange))
        part("need", ui.text(face, "GameFontHighlightSmall"))
        part("extra", ui.text(face, "GameFontHighlightSmall"))
        part("cost", ui.text(face, "GameFontHighlight", "RIGHT"))
        -- One action per step: it opens the three places the step can be taken to.
        part("action", CreateFrame("Button", nil, face, "BackdropTemplate")):SetSize(28, 28)
        row.action:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 10 })
        row.action:SetBackdropBorderColor(0.78, 0.63, 0.41, 0.8)
        local symbol = row.action:CreateTexture(nil, "ARTWORK")
        symbol:SetPoint("TOPLEFT", 4, -4)
        symbol:SetPoint("BOTTOMRIGHT", -4, 4)
        symbol:SetTexture(TAKE)
        symbol:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.action:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        row.action:SetScript("OnClick", function()
            local data = row.data
            if data.kind ~= "craft" and data.kind ~= "intermediate" then return end
            local step, single = data.step, data.part
            take(single and { [single] = true } or step)
        end)
        row.action:SetScript("OnEnter", function(self)
            self:SetBackdropBorderColor(1, 0.82, 0.3, 1)
            tooltip(self, nil, nil, text("gdAddShopMenu") .. "\n|cffffffff" .. text("gdActionTip") .. "|r")
        end)
        row.action:SetScript("OnLeave", function(self)
            self:SetBackdropBorderColor(0.78, 0.63, 0.41, 0.8)
            hideTooltip()
        end)
        part("trainers", button(face, 120, 24))
        row.trainers:SetScript("OnClick", function()
            local data = row.data
            if data.kind == "learn" then onTraining(data.info.professionID, data.info.cap) end
        end)
        row.trainers:SetScript("OnEnter", function(self)
            local data = row.data
            if data.kind ~= "learn" then return end
            local count = #data.info.trainers
            tooltip(self, nil, nil, text("gdShowTrainers") .. "\n|cffffffff"
                .. (count > 0 and text("gdRankTrainerCount"):format(count) or text("gdRankNoTrainer")) .. "|r")
        end)
        row.trainers:SetScript("OnLeave", hideTooltip)
        row:SetScript("OnClick", function(self, which)
            local data = self.data
            if which == "RightButton" then
                if data.recipeID then ui.contextMenu(self, actions(data)) end
                return
            end
            if data.kind == "craft" then
                state.selected = state.selected ~= data.step and data.step or nil
                state.showNotes = nil
                refresh()
            end
        end)
        row:SetScript("OnEnter", function(self)
            local data = self.data
            if data.kind == "learn" then
                tooltip(self, nil, nil, text("gdRankNext"):format(data.info.name) .. "\n"
                    .. table.concat(guide.rankLines(data.info), "\n"))
                return
            end
            local lines = { data.title }
            if data.kind == "craft" then
                lines[#lines + 1] = text("gdCardMaterials"):format(data.value)
                lines[#lines + 1] = (sectionState(data))
            end
            if data.detail and data.detail ~= "" then lines[#lines + 1] = data.detail end
            if data.reason then lines[#lines + 1] = data.reason end
            if data.warn then lines[#lines + 1] = data.warn end
            for _, line in ipairs(data.flags or {}) do lines[#lines + 1] = line end
            for _, line in ipairs(data.tooltip or {}) do lines[#lines + 1] = line end
            if data.hint then lines[#lines + 1] = data.hint end
            if data.recipeID then lines[#lines + 1] = text("colRightClick") end
            tooltip(self, data.itemID, data.recipeID, table.concat(lines, "\n"))
        end)
        row:SetScript("OnLeave", hideTooltip)
        return row
    end

    local function icons_(data)
        if data.kind == "learn" or data.kind == "rank" then
            local live = guide.profession(state.profession)
            return live and live.icon or ("Interface\\Icons\\" .. addon.collection.professionIcons[state.profession])
        elseif data.kind == "craft" then return recipeIcon(data.recipeID)
        elseif data.kind == "intermediate" then return itemIcon(data.itemID) end
        return ICONS[data.kind]
    end

    local function show(region, point, x, y)
        region:Show()
        region:ClearAllPoints()
        region:SetPoint(point, x, y)
    end

    local function textLine(region, left, y, width, value)
        show(region, "TOPLEFT", left, y)
        region:SetWidth(width)
        region:SetWordWrap(false)
        region:SetText(value)
        -- a text that is longer than its column shrinks (down to 80 %) instead of being cut; the tooltip has the rest
        local _, base = region:GetFont()
        if base then
            region.baseSize = region.baseSize or base
            region:SetTextHeight(region.baseSize)
            local natural = region:GetStringWidth() or 0
            if natural > width and natural > 0 then
                region:SetTextHeight(math.max(region.baseSize * 0.8, math.floor(region.baseSize * width / natural)))
            end
        end
    end

    local function paintRouteRow(row, data)
        row.data = data
        local kind = data.kind
        local takeable = kind == "craft" or kind == "intermediate"
        local col = columnsOfRow()
        local area = math.max(120, listWidth - col.text - col.cost - ACTION_WIDTH - 16)
        for _, region in ipairs(row.parts) do region:Hide() end
        row.card:ClearAllPoints()
        row.card:SetPoint("TOPLEFT", 0, 0)
        row.card:SetPoint("BOTTOMRIGHT", 0, GAP)

        row.icon:SetSize(ICON, ICON)
        show(row.icon, "LEFT", col.icon, 0)
        if kind ~= "total" then
            row.range:SetWidth(col.range)
            row.range:SetText(kind == "craft" and (data.from .. "–" .. data.to) or tostring(data.from or ""))
            show(row.range, "LEFT", 30, 0)
        end
        row.icon:SetTexture(icons_(data) or (kind == "total" and "Interface\\Icons\\INV_Misc_Note_01") or QUESTION)
        row.icon:SetDesaturated(data.done or data.waiting or false)
        if takeable then
            row.check:SetChecked(state.checked[data.part or data.step] == true)
            if not data.active then show(row.check, "LEFT", 6, 0) end
            -- a finished step has nothing left to take to the shopping list
            if not data.done then show(row.action, "RIGHT", -6, 0) end
        end

        if kind == "learn" then
            textLine(row.title, col.text, -6, area, text("gdRankTitle"):format(data.info.professionName,
                data.info.name) .. (data.done and ("   |cff9d9d9d" .. text("gdDone") .. "|r") or ""))
            textLine(row.need, col.text, -23, area, table.concat(guide.rankRequirements(data.info, true), "    "))
            textLine(row.info, col.text, -37, area, table.concat(data.info.facts, "  ·  "))
            row.trainers:SetText(text("gdTrainersShort"))
            row.trainers:SetWidth(col.cost + ACTION_WIDTH - 6)
            show(row.trainers, "RIGHT", -6, 0)
        else
            local second, third = rowLines(data)
            if kind ~= "craft" and kind ~= "intermediate" then area = math.max(120, listWidth - col.text - 14) end
            textLine(row.title, col.text, third and -6 or -10, area, data.title)
            textLine(row.info, col.text, third and -23 or -29, area, second)
            if third then textLine(row.reason, col.text, -37, area, third) end
            if takeable and not data.done then
                local cost = kind == "craft" and data.value or data.cost and guide.money(data.cost)
                if cost then
                    row.cost:SetWidth(col.cost)
                    row.cost:SetText(cost)
                    show(row.cost, "RIGHT", -(ACTION_WIDTH + 12), 0)
                end
            end
        end
        -- All steps look alike; their state is a small symbol on the icon.
        local badge = data.done and CHECK
            or (kind == "stop" or kind == "learn" and data.blocked) and ICONS.stop
            or (data.warn or data.unconfirmed) and WARNING
        if badge then
            row.badge:SetTexture(badge)
            row.badge:Show()
        end
        row.card.marker:SetShown(data.next == true and not data.blocked)
        local selected = state.selected and kind == "craft" and state.selected == data.step
        if selected or data.active and data.next then row.card.fill:SetColorTexture(0.55, 0.4, 0.08, 0.35)
        elseif kind == "total" then row.card.fill:SetColorTexture(0, 0, 0, 0.5)
        else row.card.fill:SetColorTexture(0, 0, 0, 0.28) end
        row:SetAlpha(data.done and 0.8 or data.waiting and 0.8 or 1)
    end

    local routeList = addon.virtualList(content, rowHeight, createRouteRow, paintRouteRow)
    -- Map and compass (Art/FC_BG_LevelRoute.tga), bottom right, only below the last route row; never behind rows,
    -- the material table or the detail pane.
    local routeArt = ui.background(content, "levelRoute", { manual = true, offsetY = 22 })

    -- Material table.
    local headers = {}
    local header = CreateFrame("Frame", nil, content)
    header:SetHeight(20)
    for _, column in ipairs(COLUMNS) do
        local control = CreateFrame("Button", nil, header)
        control:SetHeight(20)
        control.label = ui.text(control, "GameFontNormalSmall", column[3] and "RIGHT" or "LEFT")
        control.label:SetAllPoints()
        control:SetScript("OnClick", function()
            if state.sort == column[1] then state.descending = not state.descending
            else state.sort, state.descending = column[1], column[1] ~= "item" end
            refresh(true)
        end)
        control:SetScript("OnEnter", function(self) tooltip(self, nil, nil, text("gdMatHint")) end)
        control:SetScript("OnLeave", hideTooltip)
        headers[column[1]] = control
    end

    -- Visible columns and their right offsets; narrow windows drop alts, then bank.
    local function columns(width)
        local hidden = {}
        if width < 620 then hidden.others = true end
        if width < 540 then hidden.bank = true end
        local placed, right = {}, 4
        for i = #COLUMNS, 2, -1 do
            local column = COLUMNS[i]
            if not hidden[column[1]] then
                placed[column[1]] = { right = right, width = column[3] }
                right = right + column[3] + 6
            end
        end
        return placed, right
    end

    local layoutColumns, columnsWidth = {}, 4
    local function createMaterialRow(listParent)
        local row = CreateFrame("Button", nil, listParent)
        addon.ui.rowHighlight(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(18, 18)
        row.icon:SetPoint("LEFT", 2, 0)
        row.item = ui.text(row, "GameFontHighlightSmall")
        row.item:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.cells = {}
        for i = 2, #COLUMNS do row.cells[COLUMNS[i][1]] = ui.text(row, "GameFontHighlightSmall", "RIGHT") end
        row:SetScript("OnEnter", function(self)
            local vendors = self.buy and guide.vendorLines(self.itemID)
            tooltip(self, self.itemID, nil, vendors and table.concat(vendors, "\n"))
        end)
        row:SetScript("OnLeave", hideTooltip)
        return row
    end
    local function paintMaterialRow(row, data)
        row.itemID, row.buy = data.itemID, data.buy > 0
        row.icon:SetTexture(itemIcon(data.itemID))
        row.item:SetText(data.name)
        row.item:SetPoint("RIGHT", row, "RIGHT", -columnsWidth, 0)
        for key, cell in pairs(row.cells) do
            local place = layoutColumns[key]
            cell:SetShown(place ~= nil)
            if place then
                cell:ClearAllPoints()
                cell:SetPoint("RIGHT", row, "RIGHT", -place.right, 0)
                cell:SetWidth(place.width)
            end
        end
        row.cells.need:SetText(data.need)
        row.cells.bags:SetText(data.bags)
        row.cells.bank:SetText(data.bank)
        row.cells.others:SetText(data.others)
        row.cells.route:SetText(data.route > 0 and ("|cff80c0ff" .. data.route .. "|r") or "–")
        row.cells.buy:SetText(data.buy > 0 and ("|cffff9060" .. data.buy .. "|r") or "|cff80d080–|r")
        row.cells.cost:SetText(data.unpriced and text("gdNoPrice") or data.gold > 0 and guide.money(data.gold) or "–")
    end
    local materialList = addon.virtualList(content, MATERIAL_HEIGHT, createMaterialRow, paintMaterialRow)

    -- Detail box beside the route.
    local detail = ledger.createBox(content)
    detail:SetFrameLevel(content:GetFrameLevel() + 5)
    local detailBase = detail:CreateTexture(nil, "BACKGROUND", nil, -1)
    detailBase:SetAllPoints()
    detailBase:SetColorTexture(0.09, 0.065, 0.046, 1)
    local detailClose = CreateFrame("Button", nil, detail, "UIPanelCloseButton")
    detailClose:SetSize(22, 22)
    detailClose:SetPoint("TOPRIGHT", -3, -3)
    detailClose:SetScript("OnClick", function() state.selected, state.showNotes = nil, nil; refresh() end)
    local detailActions = button(detail, 150)
    detailActions:SetPoint("BOTTOM", 0, 8)
    local detailScroll = CreateFrame("ScrollFrame", nil, detail, "UIPanelScrollFrameTemplate")
    detailScroll:SetPoint("TOPLEFT", 10, -28)
    detailScroll:SetPoint("BOTTOMRIGHT", -28, 36)
    local detailContent = CreateFrame("Frame", nil, detailScroll)
    detailContent:SetSize(1, 1)
    detailScroll:SetScrollChild(detailContent)
    addon.HideUnusedScrollbar(detailScroll)
    local detailText = ui.text(detailContent, "GameFontHighlightSmall")
    detailText:SetPoint("TOPLEFT")
    detailText:SetWordWrap(true)
    detailText:SetSpacing(3)
    detail:Hide()

    local function detailLines(step)
        local record = addon.recipeBook.get(step.recipeID)
        local lines = { "|cffffd100" .. guide.recipeName(step.recipeID) .. "|r",
            step.fromSkill .. "–" .. step.toSkill .. "  ·  " .. text("gdCrafts"):format(step.crafts),
            text("gdChance"):format(guide.percent(step.chanceStart, step.chanceEnd)), "",
            "|cffffd100" .. text("colMaterials") .. "|r" }
        local ids = {}
        for id in pairs(record and record.reagents or {}) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local line = step.materials[id]
            local need = record.reagents[id] * step.crafts
            local buy = line and line.buy > 0 and ("  |cffff9060(" .. text("gdMatBuy") .. ": " .. line.buy
                .. ")|r") or ""
            lines[#lines + 1] = need .. "x " .. guide.itemName(id) .. buy
        end
        lines[#lines + 1] = ""
        lines[#lines + 1] = text("gdDetailValue"):format(guide.money(step.materialValue))
        -- a value stored by an older version may be an auction estimate, not what a vendor pays
        if step.outputUnitValue and not guide.outdated((shownResult())) then
            lines[#lines + 1] = text("gdDetailSale"):format(guide.money(step.outputUnitValue))
        end
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cffffd100" .. text("colRequirements") .. "|r"
        if record and record.requiredSkill then
            lines[#lines + 1] = text("colRequiredSkill"):format(record.requiredSkill)
                .. (record.requiredSkillVerified and "" or " (" .. text("colUnverified") .. ")")
        else
            lines[#lines + 1] = text("colSkillUnknown")
        end
        if record and record.specialization then
            lines[#lines + 1] = text("colSpecialization"):format(C_Spell.GetSpellName(record.specialization)
                or record.specialization)
        end
        if step.outputItemID and record and not record.outputMin then
            lines[#lines + 1] = "|cffaaaaaa" .. text("colOutputUnknown") .. "|r"
        end
        lines[#lines + 1] = "|cffaaaaaa" .. text("colOtherRequirements") .. "|r"
        return table.concat(lines, "\n")
    end

    detailActions:SetScript("OnClick", function(self)
        local step = state.selected
        if step then
            ui.contextMenu(self, actions({ kind = "craft", step = step, recipeID = step.recipeID,
                professionID = step.professionID }))
        end
    end)

    -- Action area: always visible below the route ---------------------------------------
    local bar = CreateFrame("Frame", nil, view)
    bar:SetHeight(28)
    bar:SetPoint("BOTTOMLEFT", 6, 4)
    bar:SetPoint("BOTTOMRIGHT", -6, 4)
    local selectAll = CreateFrame("CheckButton", nil, bar, "UICheckButtonTemplate")
    selectAll:SetSize(24, 24)
    selectAll:SetPoint("LEFT", 4, 0)
    local selectLabel = ui.text(bar, "GameFontNormal")
    selectLabel:SetPoint("LEFT", selectAll, "RIGHT", 4, 0)
    selectAll:SetScript("OnClick", function()
        local all = selectable()
        local _, n = checkedSteps()
        local check = n < #all
        state.checked = {}
        if check then
            for _, entry in ipairs(all) do state.checked[entry] = true end
        end
        refresh()
    end)
    view.selectAll, view.selectLabel = selectAll, selectLabel
    local takeRoute = button(bar, 200, 24)
    takeRoute:SetPoint("RIGHT", -4, 0)
    takeRoute:SetScript("OnClick", function() take(nil) end)
    local takeSelection = button(bar, 200, 24)
    takeSelection:SetPoint("RIGHT", takeRoute, "LEFT", -8, 0)
    takeSelection:SetScript("OnClick", function() take((checkedSteps())) end)
    -- Starting, pausing and ending the route.
    local start, pause, finish = button(bar, 130, 24), button(bar, 110, 24), button(bar, 110, 24)
    start:SetKind("primary")
    finish:SetKind("critical")
    takeRoute:SetKind("primary")
    view.start, view.pause, view.finish = start, pause, finish
    local function say(words)
        local token = {}
        state.feedback, state.feedbackToken = words, token
        refresh()
        C_Timer.After(8, function()
            if state.feedbackToken == token then state.feedback = nil; refresh() end
        end)
    end
    start:SetScript("OnClick", function()
        if activeRoute() then return end
        if state.proposal and not state.result then state.proposal = nil; refresh(true); return end
        local result = state.result
        if not (result and addon.tracker and addon.tracker.start(result)) then return end
        state.proposal, state.checked, state.selected = nil, {}, nil
        if addon.PlanRouteResult then addon.PlanRouteResult(result, nil, "both") end
        addon.tracker.update()
        say(text("trStarted"))
        if addon.mini then addon.mini.open(result.profession, true) end
    end)
    local small = button(bar, 110, 24)
    small:SetIcon(addon.ui.ICONS.miniGuide)
    view.small = small
    small:SetScript("OnClick", function()
        if activeRoute() and addon.mini then addon.mini.open(state.profession) end
    end)
    pause:SetScript("OnClick", function()
        local route = activeRoute()
        if route then addon.tracker.pause(state.profession, route.state == "active"); refresh() end
    end)
    finish:SetScript("OnClick", function()
        if state.proposal then state.proposal = nil
        else addon.tracker.stop(state.profession) end
        refresh(true)
        if not state.result and not activeRoute() and not state.running then calculate() end
    end)

    -- Confirmation of a takeover, shown just above the action area.
    local toast = framed(view)
    toast:SetHeight(34)
    toast:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 8, 2)
    toast:SetPoint("BOTTOMRIGHT", bar, "TOPRIGHT", -8, 2)
    toast:SetFrameLevel(view:GetFrameLevel() + 40)
    toast.fill:SetColorTexture(0.04, 0.12, 0.04, 0.97)
    toast.text = ui.text(toast, "GameFontHighlight", "CENTER", ui.colors.green)
    toast.text:SetPoint("LEFT", 10, 0)
    toast.text:SetPoint("RIGHT", -10, 0)
    toast:Hide()
    local function fitButton(control, label, limit)
        control:SetText(label)
        local font = control:GetFontString()
        local wanted = math.ceil(font and font:GetStringWidth() or 100) + 36
        control:SetWidth(math.max(math.min(150, limit), math.min(limit, wanted)))
        if font then
            font:SetWidth(control:GetWidth() - 12)
            font:SetWordWrap(false)
        end
    end
    local function place(control, width, right, label)
        fitButton(control, label, width)
        control:ClearAllPoints()
        control:SetPoint("RIGHT", bar, "RIGHT", -right, 0)
        control:Show()
        return right + control:GetWidth() + 8
    end
    -- -> the space the route area has to leave free at the bottom
    local function refreshBar(width, visible)
        local steps = visible and craftSteps() or {}
        local route = visible and activeRoute()
        bar:SetShown(#steps > 0)
        toast:SetShown(state.feedback ~= nil)
        toast.text:SetText(state.feedback or "")
        if #steps == 0 then return 4 end
        for _, control in ipairs({ start, pause, finish, takeRoute, takeSelection, selectAll, small }) do
            control:Hide()
        end
        selectLabel:SetShown(not route)
        if route then
            local limit = math.floor((width - 40) / 4)
            local right = place(finish, limit, 4, text("trEnd"))
            -- a completed route cannot be paused or resumed: only ending it (or taking it over) still makes sense
            local _, routeProgress = addon.tracker.rows(route)
            if not (routeProgress and routeProgress.finished) then
                right = place(pause, limit, right, text(route.state == "active" and "trPause" or "trResume"))
            end
            right = place(small, limit, right, text("mgTitle"))
            place(takeRoute, limit, right, text("gdTakeRoute"))
            return 36
        end
        local _, n = checkedSteps()
        local limit = math.floor((width - 150) / 3)
        local all = n > 0 and n >= #selectable()
        selectAll:Show()
        selectAll:SetChecked(all)
        selectLabel:SetText(text(all and "gdSelectNone" or "gdSelectAll"))
        local kept = state.proposal and addon.tracker.get(state.profession)
        local right = place(start, limit, 4, text(kept and "trReplace" or "trStart"))
        if kept then right = place(finish, limit, right, text("trBack")) end
        right = place(takeRoute, limit, right, text("gdTakeRoute"))
        if not kept then place(takeSelection, limit, right, text("gdTakeSelection"):format(n)) end
        takeSelection:SetEnabled(n > 0)
        return 36
    end

    -- Layout and refresh ----------------------------------------------------------------
    refresh = function(reset)
        if not view:IsVisible() then return end
        local width, height = view:GetWidth(), view:GetHeight()
        if width <= 1 or height <= 1 then return end
        local professions = guide.professions()
        local live
        for _, entry in ipairs(professions) do
            if entry.id == state.profession then live = entry end
        end

        -- Header area: icon, name, level and target; warning and cog at its right.
        local shown = shownResult()
        local route = activeRoute()
        local rows, tracked
        if route then rows, tracked = addon.tracker.rows(route) end
        local list = guide.notes(shown)
        local footer = guide.footer(shown)
        local stale = not route and state.result and state.revision ~= addon.planner.revision()
        if stale then table.insert(list, 1, text("gdStale")) end
        local noticeLine = route and addon.tracker.noticeText(route.notice)
        if tracked and tracked.recalculate and not noticeLine then table.insert(list, 1, text("trRecalc")) end
        if noticeLine then table.insert(list, 1, noticeLine) end
        notes:SetShown(#list > 0)
        notes.lines, notes.footer = list, footer
        local headWidth = width - 56
        head:ClearAllPoints()
        head:SetPoint("BOTTOMLEFT", view, "TOPLEFT", 56, 3)
        head:SetPoint("BOTTOMRIGHT", view, "TOPRIGHT", -4, 3)
        head:SetHeight(44)
        profession:ClearAllPoints()
        profession:SetPoint("LEFT", head, "LEFT", 4, 0)
        profession:SetSize(36, 36)
        profession.texture:SetTexture(live and live.icon or QUESTION)
        profession.list = professions
        options:ClearAllPoints()
        options:SetPoint("RIGHT", head, "RIGHT", -6, 0)
        notes:ClearAllPoints()
        notes:SetPoint("RIGHT", options, "LEFT", -8, 0)
        title:ClearAllPoints()
        title:SetPoint("TOPLEFT", head, "TOPLEFT", 48, -5)
        title:SetWidth(math.max(80, headWidth - 130))
        title:SetText(live and live.name or "")
        skillText:SetText(live and text("gdSkillLine"):format(live.skill, live.cap) or "")
        local skillWidth = math.ceil(skillText:GetStringWidth() or 90) + 4
        skillText:ClearAllPoints()
        skillText:SetPoint("TOPLEFT", head, "TOPLEFT", 48, -27)
        skillText:SetWidth(skillWidth)
        targetLabel:SetText(text("gdTarget"))
        local labelWidth = math.ceil(targetLabel:GetStringWidth() or 30)
        targetLabel:ClearAllPoints()
        targetLabel:SetPoint("LEFT", skillText, "RIGHT", 16, 0)
        target:ClearAllPoints()
        target:SetPoint("LEFT", targetLabel, "LEFT", labelWidth + 30, 0)
        -- a started route shows its own target; a value typed here belongs to the new calculation
        if not target:HasFocus() then
            target:SetText(tostring(guide.target(state.profession, not route and state.target or nil)))
        end
        local y = 6

        -- One line above the figures: the state of a started route, or that a calculated one
        -- ends before the wanted target.
        local line
        if route and tracked then
            if tracked.finished then line = text("trFinished"):format(tracked.skill)
            else
                line = text(route.state == "active" and "trActive" or "trPaused")
                    :format(shown.startSkill, shown.reachableSkill)
            end
            if tracked.recalculate then line = line .. "  ·  " .. text("trRecalc") end
            if guide.outdated(shown) then line = line .. "  ·  |cffff9933" .. text("ecOutdatedShort") .. "|r" end
        elseif shown and shown.targetSkill and shown.reachableSkill and shown.reachableSkill < shown.targetSkill then
            line = shown.reachableSkill > shown.startSkill
                and text("gdSection"):format(shown.startSkill, shown.reachableSkill, shown.targetSkill)
                or text("gdSectionNone"):format(shown.targetSkill)
        end
        section:SetShown(line ~= nil)
        if line then
            section:ClearAllPoints()
            section:SetPoint("TOPLEFT", view, "TOPLEFT", 8, -y)
            section:SetPoint("TOPRIGHT", view, "TOPRIGHT", -8, -y)
            section:SetText(line)
            y = y + 16
        end
        -- the tabs of the list box need their own height below the figures
        y = y + paintTiles(y, width, shown, guide.costs(shown), guide.costTooltips(shown),
            guide.costCaptions(shown)) + 30
        -- Blizzard's per-profession atlas is only the stand-in until the level-route scene is delivered: with the
        -- scene in place it must not be drawn as a second background
        local routeScene = ui.motifSpec("levelRoute")
        if routeScene and routeScene.scene then
            background:Hide()
        else
            background:SetAtlas(professionBackground(state.profession))
            background:Show()
        end
        tabs.Update(state.tab)

        -- Filter row inside the box: strategy left, progress between, calculation right.
        run:SetText(text(state.running and "gdCancel" or "gdCalculateRoute"))
        local runFont = run:GetFontString()
        run:SetWidth(math.max(130, math.ceil(runFont and runFont:GetStringWidth() or 100) + 30))
        local strategyWidth = math.max(150, math.min(200, width - run:GetWidth() - 50))
        strategy:SetWidth(strategyWidth)
        strategy.Sync()
        strategy:ClearAllPoints()
        strategy:SetPoint("TOPLEFT", content, "TOPLEFT", 12, -7)
        run:ClearAllPoints()
        run:SetPoint("TOPRIGHT", content, "TOPRIGHT", -12, -7)
        progress:ClearAllPoints()
        progress:SetPoint("LEFT", strategy, "RIGHT", 10, 0)
        progress:SetPoint("RIGHT", run, "LEFT", -10, 0)
        paintProgress()

        -- Status line: price source, age of the prices, time of the calculation.
        local parts = {}
        for _, entry in ipairs(footer) do parts[#parts + 1] = entry end
        if stale then table.insert(parts, 1, "|cffff9933" .. text("gdStale") .. "|r") end
        if shown and guide.pricesDoubtful(shown) and parts[1] then
            parts[#parts] = "|cffff9933" .. parts[#parts] .. "|r"
        end
        status.Set(parts, text("gdPriceTitle"))

        local note
        if #professions == 0 then note = text("gdNoProfession")
        elseif not route then
            if state.running then note = text("gdCalculating")
            elseif state.cancelled then note = text("gdCancelled")
            elseif state.failed then note = text("gdFailed")
            elseif state.result and #state.result.steps == 0 and state.result.status == "complete" then
                note = guide.stopLines(state.result)[1]
            end
        end
        message:SetShown(note ~= nil)
        message:SetText(note or "")

        -- Outdated prices of this very route.
        local short, lines, found
        if shown and not note then short, lines, found = guide.priceWarning(shown) end
        if state.updated and shown and not note then short = short or text("gdUpdated") end
        warning:SetShown(short ~= nil)
        local offset = short and 20 or 0
        if short then
            warning.lines, warning.items = lines, found and found.stale or {}
            warning.text:SetText(state.updated and text("gdUpdated") or short)
            warning:ClearAllPoints()
            warning:SetPoint("TOPLEFT", content, "TOPLEFT", 10, -39)
            warning:SetPoint("TOPRIGHT", content, "TOPRIGHT", -12, -39)
            warning.update:SetText(text(state.updated and "gdRecalculate" or "gdUpdatePrices"))
            warning.update:SetEnabled(state.updated or guide.canRefreshPrices())
        end

        local result = not note and shown or nil
        local innerWidth = width - 8
        local showDetail = result and state.tab == "route" and (state.selected ~= nil or state.showNotes == true)
        -- The route area takes everything between the tabs and the action area (if any).
        content:ClearAllPoints()
        content:SetPoint("TOPLEFT", 4, -y)
        content:SetPoint("BOTTOMRIGHT", -4, refreshBar(width, result ~= nil))
        local detailWidth = math.min(DETAIL_WIDTH, innerWidth - 40)
        routeList:SetShown(result and state.tab == "route" or false)
        detail:SetShown(showDetail or false)
        header:SetShown(result and state.tab == "materials" or false)
        materialList:SetShown(result and state.tab == "materials" or false)
        if routeArt then routeArt:Hide() end

        if result and state.tab == "route" then
            local beside = showDetail and innerWidth - detailWidth >= 380
            routeList:ClearAllPoints()
            routeList:SetPoint("TOPLEFT", 8, -40 - offset)
            routeList:SetPoint("BOTTOMRIGHT", beside and -(detailWidth + 30) or -28, 28)
            listWidth = innerWidth - 36 - (beside and detailWidth + 4 or 0)
            compact = listWidth < 640
            local steps = route and rows or guide.rows(result, live and live.skill)
            if guide.settings().hideDone then
                local open = {}
                for _, row in ipairs(steps) do
                    if not row.done then open[#open + 1] = row end
                end
                steps = open
            end
            if not route then steps[#steps + 1] = guide.total(result) end
            routeList.Set(steps, listWidth, reset)
            if routeArt then
                local boxHeight = content:GetHeight() or 0
                routeArt.Layout(beside and listWidth or innerWidth, boxHeight, { hidden = showDetail and not beside,
                    free = boxHeight - (40 + offset) - routeList.TotalHeight() - 28 - 8 })
                if beside and routeArt.shown then
                    routeArt:ClearAllPoints()
                    routeArt:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -(detailWidth + 36), 28)
                end
            end
            if showDetail then
                detail:ClearAllPoints()
                detail:SetPoint("TOPRIGHT", -3, -3)
                detail:SetPoint("BOTTOMRIGHT", -3, 3)
                detail:SetWidth(detailWidth)
                detailActions:SetText(text("colActions"))
                detailActions:SetShown(state.selected ~= nil)
                detailText:SetWidth(detailWidth - 42)
                local shownNotes = notes.lines or {}
                detailText:SetText(state.selected and detailLines(state.selected)
                    or ("|cffffd100" .. text("gdNotes"):format(#shownNotes) .. "|r\n\n• "
                        .. table.concat(shownNotes, "\n\n• ") .. "\n\n|cff9d9d9d"
                        .. table.concat(notes.footer or {}, "\n") .. "|r"))
                detailContent:SetSize(detailWidth - 40, math.max(1, detailText:GetStringHeight() + 6))
            end
        elseif result and state.tab == "materials" then
            layoutColumns, columnsWidth = columns(innerWidth)
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", 8, -42 - offset)
            header:SetPoint("TOPRIGHT", -28, -42 - offset)
            for _, column in ipairs(COLUMNS) do
                local control, spot = headers[column[1]], layoutColumns[column[1]]
                control.label:SetText(text(column[2]))
                control:ClearAllPoints()
                if not column[3] then
                    control:SetPoint("LEFT", header, "LEFT", 26, 0)
                    control:SetPoint("RIGHT", header, "RIGHT", -columnsWidth, 0)
                    control:Show()
                elseif spot then
                    control:SetPoint("RIGHT", header, "RIGHT", -spot.right, 0)
                    control:SetWidth(spot.width)
                    control:Show()
                else
                    control:Hide()
                end
            end
            materialList:ClearAllPoints()
            materialList:SetPoint("TOPLEFT", 8, -64 - offset)
            materialList:SetPoint("BOTTOMRIGHT", -28, 28)
            materialList.Set(guide.materialRows(result, state.sort, state.descending), innerWidth - 32, reset)
        end

        if addon.nav then addon.nav.observe("guide") end
    end
    view.Refresh = refresh

    -- What a history entry keeps of this page, and how it is brought back.
    function view.NavState()
        if not state.profession then return end
        local wanted = state.restore
        return { profession = state.profession, tab = state.tab, sort = state.sort, descending = state.descending,
            scroll = wanted and wanted.scroll or routeList:GetVerticalScroll() or 0 }
    end
    local function applyRestore()
        local data = state.restore
        if not data or state.running then return end
        state.restore = nil
        refresh(true)
        routeList:SetVerticalScroll(data.scroll or 0)
    end

    local function cancel()
        if not state.running then return end
        addon.planner.cancel()
        state.job, state.running, state.cancelled, state.phase = nil, false, true, nil
        -- no proposal came of it: back to the started route
        if not state.result then state.proposal = nil end
    end

    calculate = function()
        if not state.profession or not view:IsShown() then return end
        -- next to a started route a new calculation is only a proposal
        if addon.tracker and addon.tracker.get(state.profession) then state.proposal = true end
        local job = {}
        state.job, state.running, state.cancelled, state.failed = job, true, nil, nil
        state.result, state.selected, state.phase, state.succeeded = nil, nil, nil, nil
        state.checked, state.showNotes, state.feedback = {}, nil, nil
        state.updated, state.searched = nil, nil
        guide.settings().lastProfession = state.profession
        refresh(true)
        addon.planner.start(guide.request(state.profession, state.target), function(result)
            if state.job ~= job then return end
            state.job, state.running = nil, false
            state.result, state.failed = result, result == nil or nil
            state.revision = addon.planner.revision()
            state.phase, state.succeeded = nil, result ~= nil or nil
            refresh(true)
            applyRestore()
            if state.succeeded then
                C_Timer.After(1.5, function()
                    if state.job == nil and state.succeeded then state.succeeded = nil; paintProgress() end
                end)
            end
        end, function(name, done, total)
            if state.job ~= job then return end
            state.phase = { name = name, done = done, total = total }
            paintProgress()
        end)
    end
    view.Calculate = calculate

    run:SetScript("OnClick", function()
        if state.running then cancel(); refresh()
        else
            -- A manual recalculation never returns the cached route.
            addon.planner.invalidate()
            applyTarget()
            if not state.running then calculate() end
        end
    end)

    -- Selects a profession (default: kept or first) and calculates only when needed.
    function view.Open(professionID)
        local professions = guide.professions()
        local wanted = professionID or state.profession
        local found
        for _, entry in ipairs(professions) do
            if entry.id == wanted then found = entry end
        end
        found = found or professions[1]
        view:Show()
        if not found then
            cancel()
            state.profession, state.result = nil, nil
            refresh(true)
            return
        end
        if found.id ~= state.profession then
            cancel()
            state.profession, state.result, state.selected, state.cancelled = found.id, nil, nil, nil
            state.target = nil
            state.checked, state.showNotes, state.feedback = {}, nil, nil
            state.proposal, state.succeeded, state.updated = nil, nil, nil
        end
        -- a started route is shown as stored; nothing is calculated for it
        if activeRoute() then
            addon.tracker.queue(0)
            refresh()
        elseif not state.result and not state.running then calculate() else refresh() end
    end

    local pending
    local function queue(delay)
        if pending or not view:IsVisible() then return end
        pending = true
        C_Timer.After(delay, function() pending = false; refresh() end)
    end
    view:SetScript("OnShow", function() queue(0) end)
    function view.NavLoad(professionID, data)
        data = data or {}
        state.restore = data
        state.tab, state.selected, state.showNotes = data.tab == "materials" and "materials" or "route", nil, nil
        state.sort, state.descending = data.sort or state.sort, data.descending ~= false
        view.Open(professionID)
        applyRestore()
    end

    -- Closing the window stops a running calculation; nothing keeps working in the background.
    view:SetScript("OnHide", function()
        if state.running then
            cancel()
            state.cancelled = nil
        end
    end)
    view:SetScript("OnSizeChanged", function() queue(0.05) end)
    if addon.tracker then addon.tracker.onChange(function() queue(0.2) end) end
    -- a price of this route was just written: offer to calculate again
    if addon.OnPriceSeen then
        addon.OnPriceSeen(function(itemID)
            local shown = state.searched and shownResult()
            if shown and shown.marketItems and shown.marketItems[itemID] then
                state.updated, state.searched = true, nil
                addon.planner.invalidate()
                queue(1)
            end
        end)
    end
    view:RegisterEvent("ITEM_DATA_LOAD_RESULT")
    view:RegisterEvent("SKILL_LINES_CHANGED")
    view:SetScript("OnEvent", function() queue(0.5) end)
    return view
end
