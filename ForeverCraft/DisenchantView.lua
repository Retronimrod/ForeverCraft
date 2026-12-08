local _, addon = ...

-- The disenchant manager's pages (items, protected items, history). The selection on the items page is the queue: the
-- button at the bottom right disenchants one selected item per click. Frames only; every figure comes from
-- DisenchantModel.lua.

local M = addon.disenchant
local ui, ledger

local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end

local function money(copper)
    if not copper then return "–" end
    local sign = copper < 0 and "-" or ""
    copper = math.floor(math.abs(copper) + 0.5)
    return sign .. (GetMoneyString and GetMoneyString(copper) or tostring(copper))
end

local function qualityColor(quality)
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality or 1]
    return color and color.hex or "|cffffffff"
end

local function itemName(item) return qualityColor(item.quality) .. (item.name or ("#" .. tostring(item.itemID)))
    .. "|r" end

local function materialName(itemID)
    return addon.GetLoadedItemName and addon.GetLoadedItemName(itemID) or ("#" .. itemID)
end

local function icon(itemID)
    return C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- an estimate carries the sign for "about"; unknown stays a dash and is never a zero
local function estimate(copper)
    return copper and ("≈ " .. money(copper)) or "–"
end

local ADVICE_ICON = { vendor = "Interface\\GossipFrame\\VendorGossipIcon",
    auction = "Interface\\GossipFrame\\AuctioneerGossipIcon", disenchant = "spell" }

local ADVICE = { vendor = { "dmAdvVendor", "|cffffffff", "dmSayVendor" }, auction = { "dmAdvAuction", "|cff9fc3e8",
    "dmSayAuction" },
    disenchant = { "dmAdvDE", "|cffc9a8e8", "dmSayDE" }, none = { "dmAdvNone", "|cff999999", "dmSayNone" } }
local STATE = { stale = "dmStale", unknown = "dmAgeUnknown", current = "dmCurrent", missing = "dmMissing" }
local WARNING = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew"

local function stale(value, state)
    return state == "stale" and (value .. " |T" .. WARNING .. ":12:12|t") or value
end

local function categoryName(entry) return entry.own and entry.name or text("dmCat_" .. entry.key) end

local function categoryList(record)
    local names = {}
    for _, entry in ipairs(M.categories()) do
        if record.categories and record.categories[entry.key] then names[#names + 1] = categoryName(entry) end
    end
    return table.concat(names, ", ")
end

local function tooltip(owner, title)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title or "")
    return function(line, r, g, b) GameTooltip:AddLine(line, r or 0.9, g or 0.9, b or 0.9, true) end
end

local function hide() GameTooltip:Hide() end

-- Tooltips -------------------------------------------------------------------------------

local function materialsTooltip(owner, item)
    local add = tooltip(owner, text("dmColMats"))
    local materials = item.materials
    if not materials then add(text("dmNoMats")) GameTooltip:Show() return end
    for _, material in ipairs(materials.list) do
        local quality = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(material.itemID)
        add(qualityColor(quality) .. materialName(material.itemID) .. "|r", 1, 1, 1)
        local amount = material.min and (material.min == material.max and tostring(material.min)
            or material.min .. "–" .. material.max) or text("dmUnknown")
        local chance = material.chance and ("%.1f %%"):format(material.chance) or text("dmUnknown")
        add("  " .. text("dmMatChance"):format(chance) .. "  ·  " .. text("dmMatAmount"):format(amount))
        add("  " .. text("dmMatExpected"):format(material.expected and ("%.2f"):format(material.expected)
            or text("dmUnknown")))
        local value = material.unit and material.expected and addon.NetAuctionValue(material.unit * material.expected)
        add("  " .. text("dmMatPrice"):format(material.unit and money(material.unit) or text("dmMissing"))
            .. "  ·  " .. text("dmMatValue"):format(money(value or nil)))
        add("  " .. text(STATE[material.state] or "dmAgeUnknown"), 0.65, 0.65, 0.65)
    end
    if materials.source == "own" then
        add(text("dmSourceOwn"):format(materials.sample), 0.65, 0.65, 0.65)
        if materials.sample < addon.GetDisenchantMinimumSample() then add(text("dmSmallSample"), 1, 0.6, 0.2) end
    else add(text("dmSourceAuctionator"), 0.65, 0.65, 0.65) end
    add(text("dmMatNote"), 0.65, 0.65, 0.65)
    GameTooltip:Show()
end

local function adviceTooltip(owner, item)
    local entry = ADVICE[item.advice or "none"]
    local add = tooltip(owner, text(entry[3]))
    GameTooltip:AddDoubleLine(text("dmColVendor"), money(item.vendor), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine(text("dmColAuction"), item.auctionAllowed and money(item.auction)
        or text("dmNotTradeable"),
        1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine(text("dmColDE"), money(item.de), 1, 0.82, 0, 1, 1, 1)
    add(text("dmSurplus"):format(money(item.upside)))
    if item.auctionState then add(text("dmColAuction") .. ": " .. text(STATE[item.auctionState]), 0.65, 0.65, 0.65) end
    add(text("dmColDE") .. ": " .. text(STATE[item.deState] or "dmAgeUnknown"), 0.65, 0.65, 0.65)
    add(text("dmEstimateHint"), 1, 0.75, 0.4)
    add(text("dmDestroys"), 1, 0.45, 0.35)
    GameTooltip:Show()
end

local function itemTooltip(owner, item, extra)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if item.bag then GameTooltip:SetBagItem(item.bag,
        item.slot) elseif item.link then GameTooltip:SetHyperlink(item.link) end
    if extra then GameTooltip:AddLine(extra, 1, 0.75, 0.4, true) end
    GameTooltip:Show()
end

-- Generic table --------------------------------------------------------------------------

-- columns: { key, label, width (nil = takes the rest), justify, sort = key }
local function buildTable(parent, columns, rowHeight, fill, onSort, onCheckAll)
    local list = { rows = {}, columns = columns }
    local head = CreateFrame("Frame", nil, parent)
    head:SetHeight(18)
    list.head = head
    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    list.scroll = scroll
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    if addon.HideUnusedScrollbar then addon.HideUnusedScrollbar(scroll) end
    local line = ui.divider(head)
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    for _, column in ipairs(columns) do
        local button = CreateFrame("Button", nil, head)
        button:SetHeight(18)
        button.label = ui.text(button, "GameFontNormalSmall", column.justify or "LEFT")
        button.label:SetAllPoints()
        if column.sort then button:SetScript("OnClick", function() onSort(column.sort) end) end
        if column.kind == "check" and onCheckAll then
            list.headCheck = CreateFrame("CheckButton", nil, button, "UICheckButtonTemplate")
            list.headCheck:SetSize(20, 20)
            list.headCheck:SetPoint("CENTER")
            list.headCheck:SetScript("OnClick", function(self) onCheckAll(self:GetChecked() == true) end)
        end
        column.button = button
    end

    function list.setHeadChecked(checked)
        if list.headCheck then list.headCheck:SetChecked(checked and true or false) end
    end

    local function place(width)
        -- a fixed column is at least as wide as its heading; the item column takes what is left
        for _, column in ipairs(columns) do
            if column.width and column.label and column.kind ~= "check" then
                local needed = column.button.label:GetStringWidth() or 0
                column.size = math.max(column.width, math.ceil(needed) + 10)
            else
                column.size = column.width
            end
        end
        local fixed = 0
        for _, column in ipairs(columns) do fixed = fixed + (column.size or 0) + 6 end
        local rest = math.max(110, width - fixed)
        local x = 2
        for _, column in ipairs(columns) do
            column.x, column.size = x, column.size or rest
            x = x + column.size + 6
        end
    end

    local function row(index)
        local frame = list.rows[index]
        if frame then return frame end
        frame = CreateFrame("Button", nil, content)
        frame:SetHeight(rowHeight)
        frame:SetPoint("TOPLEFT", 0, -(index - 1) * rowHeight)
        local hover = frame:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(0.63, 0.44, 0.19, 0.16)
        local rule = ui.divider(frame)
        rule:SetPoint("BOTTOMLEFT")
        rule:SetPoint("BOTTOMRIGHT")
        rule:SetAlpha(0.45)
        frame.cells = {}
        for _, column in ipairs(columns) do
            local cell
            if column.kind == "check" then
                cell = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
            elseif column.kind == "item" or column.kind == "materials" or column.kind == "button" then
                cell = CreateFrame("Button", nil, frame)
                cell:SetScript("OnLeave", hide)
                if column.kind == "item" then
                    cell.icon = cell:CreateTexture(nil, "ARTWORK")
                    cell.icon:SetSize(rowHeight - 6, rowHeight - 6)
                    cell.icon:SetPoint("LEFT")
                    cell.label = ui.text(cell, "GameFontHighlightSmall")
                    cell.label:SetPoint("LEFT", cell.icon, "RIGHT", 6, 0)
                    cell.label:SetPoint("RIGHT")
                    cell.label:SetWordWrap(true)
                    cell.label:SetMaxLines(2)
                elseif column.kind == "materials" then
                    cell.icons = {}
                    for i = 1, 4 do
                        cell.icons[i] = cell:CreateTexture(nil, "ARTWORK")
                        cell.icons[i]:SetSize(20, 20)
                        cell.icons[i]:SetPoint("LEFT", (i - 1) * 23, 0)
                    end
                    cell.label = ui.text(cell, "GameFontDisableSmall")
                    cell.label:SetPoint("LEFT")
                else
                    cell.icon = cell:CreateTexture(nil, "ARTWORK")
                    cell.icon:SetSize(20, 20)
                    cell.icon:SetPoint("CENTER")
                    cell.label = ui.text(cell, "GameFontHighlightSmall", column.justify or "LEFT")
                    cell.label:SetAllPoints()
                end
            else
                cell = ui.text(frame, "GameFontHighlightSmall", column.justify or "LEFT")
            end
            frame.cells[column.key] = cell
        end
        list.rows[index] = frame
        return frame
    end

    function list.show(entries, width)
        width = math.max(300, width)
        for _, column in ipairs(columns) do
            column.button.label:SetText(column.label and text(column.label) or "")
        end
        place(width - 26)
        for _, column in ipairs(columns) do
            column.button:ClearAllPoints()
            column.button:SetPoint("LEFT", head, "LEFT", column.x, 0)
            column.button:SetWidth(column.size)
        end
        content:SetWidth(width - 26)
        for index, entry in ipairs(entries) do
            local frame = row(index)
            frame:SetWidth(width - 26)
            for _, column in ipairs(columns) do
                local cell = frame.cells[column.key]
                cell:ClearAllPoints()
                cell:SetPoint("LEFT", frame, "LEFT", column.x, 0)
                if column.kind == "check" then cell:SetSize(20, 20)
                else
                    cell:SetWidth(column.size)
                    if column.kind then cell:SetHeight(rowHeight - 2) end
                end
            end
            fill(frame, frame.cells, entry)
            frame:Show()
        end
        for index = #entries + 1, #list.rows do list.rows[index]:Hide() end
        content:SetHeight(math.max(1, #entries * rowHeight))
        if list.onFilled then list.onFilled(#entries * rowHeight) end
    end
    return list
end

local function setItem(cell, item, label, extra)
    cell.icon:SetTexture(item.texture or icon(item.itemID))
    cell.label:SetText(label or itemName(item))
    cell:SetScript("OnEnter", function(self) itemTooltip(self, item, extra) end)
end

local function setMaterials(cell, item)
    local list = item.materials and item.materials.list or {}
    for i, texture in ipairs(cell.icons) do
        texture:SetShown(list[i] ~= nil)
        if list[i] then texture:SetTexture(icon(list[i].itemID)) end
    end
    cell.label:SetText(#list == 0 and text("dmUnknown") or "")
    cell:SetScript("OnEnter", function(self) materialsTooltip(self, item) end)
end

local function pushButton(parent, width, onClick)
    local button = addon.ui.button(parent, {})
    button:SetSize(width, 22)
    button:SetScript("OnClick", onClick)
    return button
end

local function label(button, value)
    button:SetText(value)
    local font = button.GetFontString and button:GetFontString()
    local needed = font and font.GetStringWidth and font:GetStringWidth()
    if needed then button:SetWidth(math.max(70, math.ceil(needed) + 24)) end
end

-- Popups ---------------------------------------------------------------------------------

StaticPopupDialogs["FOREVERCRAFT_DISENCHANT_NAME"] = {
    text = "%s", button1 = ACCEPT, button2 = CANCEL, hasEditBox = true, maxLetters = 30, timeout = 0, whileDead = true,
    hideOnEscape = true,
    OnAccept = function(self, data)
        local box = self.editBox or self.EditBox
        if data and box then data(box:GetText()) end
    end,
}
StaticPopupDialogs["FOREVERCRAFT_DISENCHANT_CONFIRM"] = {
    text = "%s", button1 = ACCEPT, button2 = CANCEL, timeout = 0, whileDead = true, hideOnEscape = true,
        showAlert = true,
    OnAccept = function(_, data) if data then data() end end,
}
local function ask(question, run) StaticPopup_Show("FOREVERCRAFT_DISENCHANT_CONFIRM", question, nil, run) end
local function askName(question, run) StaticPopup_Show("FOREVERCRAFT_DISENCHANT_NAME", question, nil, run) end

-- Main view -------------------------------------------------------------------------------

local LEVELS = { { 1, 19 }, { 20, 39 }, { 40, 49 }, { 50, 60 } }
local VALUES = { 0, 10000, 50000, 100000, 500000, 1000000 }

-- host: the frame that carries the profession header art; rank: its skill bar (both optional)
function addon.BuildDisenchantView(panel, host, rank)
    ui, ledger = addon.ui, addon.ledger
    local control = addon.disenchantControl
    local view = { tab = "items", sort = "name", descending = false, selected = {}, filter = {}, historyFilter = {},
        protectedFilter = {} }
    local refresh

    local summary = ui.text(host or panel, "GameFontHighlight")
    if rank then summary:SetPoint("LEFT", rank, "RIGHT", 18, 0)
    else summary:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -6) end
    summary:SetPoint("RIGHT", (host or panel), "RIGHT", -12, 0)

    local box = ledger.createBox(panel)
    -- crystals (Art/FC_BG_Disenchant.tga), bottom right of the box, only below the last table row (see onFilled)
    local motif = ui.background(box, "disenchant", { manual = true })
    view.motif = motif
    box:SetPoint("TOPLEFT", 4, rank and -30 or -30)
    box:SetPoint("BOTTOMRIGHT", -4, 4)
    local KEYS = { "items", "protected", "history" }
    local TITLES = { items = "dmTabItems", protected = "dmTabProtected", history = "dmTabHistory" }
    local tabs = ui.tabs(box, KEYS, function(key) return text(TITLES[key]) end,
        function(key) view.tab = key; refresh() end)
    view.tabs = tabs

    local pages = {}
    for _, key in ipairs(KEYS) do
        local page = CreateFrame("Frame", nil, box)
        page:SetPoint("TOPLEFT", 4, -4)
        page:SetPoint("BOTTOMRIGHT", -4, 4)
        page:Hide()
        pages[key] = page
    end
    view.pages = pages
    local function empty(page)
        local note = ui.text(page, "GameFontHighlight", "CENTER", ui.colors.muted)
        note:SetPoint("CENTER")
        note:SetPoint("LEFT", 20, 0)
        note:SetPoint("RIGHT", -20, 0)
        note:SetWordWrap(true)
        return note
    end
    local function dropdown(page, width, options, isSelected, select)
        return ledger.dropdown(page, width, options, isSelected, function(value) select(value); refresh() end)
    end
    local function search(page, apply)
        local edit = CreateFrame("EditBox", nil, page, "SearchBoxTemplate")
        edit:SetSize(160, 22)
        edit:SetAutoFocus(false)
        edit:HookScript("OnTextChanged", function(self) apply(self:GetText() or ""); refresh() end)
        return edit
    end

    -- Items -------------------------------------------------------------------------------
    local items = pages.items
    local filter = view.filter
    local find = search(items, function(value) filter.search = value end)
    local qualityDrop = dropdown(items, 130, function()
        local list = { { 0, text("dmAllQuality") } }
        for q = 2, 4 do list[#list + 1] = { q, _G["ITEM_QUALITY" .. q .. "_DESC"] or tostring(q) } end
        return list
    end, function(v) return (filter.quality or 0) == v end, function(v) filter.quality = v ~= 0 and v or nil end)

    -- Everything else is behind one menu; its label says how many of those filters are on.
    local function active()
        local n = 0
        for _, on in ipairs({ filter.class, view.level, filter.binding, filter.advice, filter.minValue,
            filter.minUpside, view.unclear }) do
            if on then n = n + 1 end
        end
        return n
    end
    local filterDrop = CreateFrame("DropdownButton", nil, items, "WowStyle1DropdownTemplate")
    filterDrop:SetWidth(120)
    local function radio(parent, label_, selected, set)
        parent:CreateRadio(label_, selected, function() set(); refresh(); return MenuResponse
            and MenuResponse.Refresh end)
    end
    local function valueLabel(value) return value and money(value) or text("dmAnyValue") end
    filterDrop:SetupMenu(function(_, root)
        local kind = root:CreateButton(text("dmFilterKind"))
        radio(kind, text("dmAllKinds"), function() return filter.class == nil end, function() filter.class = nil end)
        radio(kind, text("dmWeapons"), function() return filter.class == 2 end, function() filter.class = 2 end)
        radio(kind, text("dmArmor"), function() return filter.class == 4 end, function() filter.class = 4 end)
        local level = root:CreateButton(text("dmFilterLevel"))
        radio(level, text("dmAllLevels"), function() return view.level == nil end, function()
            view.level, filter.minRequired, filter.maxRequired = nil, nil, nil
        end)
        for i, range in ipairs(LEVELS) do
            radio(level, text("dmLevelRange"):format(range[1], range[2]), function() return view.level == i end,
                function()
                view.level, filter.minRequired, filter.maxRequired = i, range[1], range[2]
            end)
        end
        local bind = root:CreateButton(text("dmFilterBinding"))
        radio(bind, text("dmAllBinding"), function() return filter.binding == nil end,
            function() filter.binding = nil end)
        radio(bind, text("dmBound"), function() return filter.binding == "bound" end,
            function() filter.binding = "bound" end)
        radio(bind, text("dmTradeable"), function() return filter.binding == "tradeable" end,
            function() filter.binding = "tradeable" end)
        local advice = root:CreateButton(text("dmFilterAdvice"))
        radio(advice, text("dmAllAdvice"), function() return filter.advice == nil end,
            function() filter.advice = nil end)
        for _, key in ipairs({ "vendor", "auction", "disenchant", "none" }) do
            radio(advice, text(ADVICE[key][1]), function() return filter.advice == key end,
                function() filter.advice = key end)
        end
        for _, entry in ipairs({ { "dmFilterMinValue", "minValue" }, { "dmFilterMinUpside", "minUpside" } }) do
            local sub = root:CreateButton(text(entry[1]))
            for _, value in ipairs(VALUES) do
                local stored = value > 0 and value or nil
                radio(sub, valueLabel(stored), function() return filter[entry[2]] == stored end,
                    function() filter[entry[2]] = stored end)
            end
        end
        root:CreateCheckbox(text("dmFilterUnclear"):format(view.unclearCount or 0),
            function() return view.unclear == true end,
            function() view.unclear = not view.unclear or nil; refresh() end)
        root:CreateDivider()
        root:CreateButton(text("dmFilterReset"), function()
            view.filter = {}
            filter = view.filter
            view.level, view.unclear = nil, nil
            refresh()
        end)
    end)
    -- the label stays "Filter", with the number of menu filters in force
    -- (the translator would be asked once per selected radio entry and print the label for each of them)
    if filterDrop.SetSelectionText then
        filterDrop:SetSelectionText(function() return view.filterText or "" end)
    elseif filterDrop.SetSelectionTranslator then
        filterDrop:SetSelectionTranslator(function() return view.filterText or "" end)
    end
    -- a dropdown is as wide as its longest text, so no label is cut in any language
    local meter = ui.text(items, "GameFontHighlight")
    meter:Hide()
    local function fit(drop, labels, minimum)
        local widest = 0
        for _, value in ipairs(labels) do
            meter:SetText((value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
            widest = math.max(widest, meter:GetStringWidth() or 0)
        end
        drop:SetWidth(math.max(minimum, math.ceil(widest) + 50))
    end

    local warning = CreateFrame("Button", nil, items)
    warning:SetSize(22, 22)
    local sign = warning:CreateTexture(nil, "ARTWORK")
    sign:SetAllPoints()
    sign:SetTexture(WARNING)
    warning:SetScript("OnEnter", function(self)
        local add = tooltip(self, text("dmWarnTitle"))
        for _, line in ipairs(self.lines or {}) do add(line) end
        add(text("dmWarnNote"), 0.65, 0.65, 0.65)
        GameTooltip:Show()
    end)
    warning:SetScript("OnLeave", hide)
    warning:Hide()
    view.warning = warning

    local visible, pickable = {}, {}
    local function selectedItems()
        local list = {}
        for _, item in ipairs(visible) do
            if view.selected[item.guid] and item.state == "met" and not control.isConsumed(item.guid) then
                list[#list + 1] = item
            end
        end
        return list
    end
    local function protectMenu(owner, targets)
        local entries = { { text("dmProtectCopy"), function()
            for _, item in ipairs(targets) do M.protect(item, "item") end
            control.refresh()
        end }, { text("dmProtectID"), function()
            for _, item in ipairs(targets) do M.protect(item, "id") end
            control.refresh()
        end } }
        for _, category in ipairs(M.categories()) do
            entries[#entries + 1] = { text("dmCopyAs"):format(categoryName(category)), function()
                for _, item in ipairs(targets) do M.protect(item, "item", { category.key }) end
                control.refresh()
            end }
        end
        ui.contextMenu(owner, entries)
    end
    -- a right click on a selected item works on the whole selection
    local function menuFor(owner, item)
        local targets = selectedItems()
        local inside = false
        for _, chosen in ipairs(targets) do inside = inside or chosen.guid == item.guid end
        protectMenu(owner, inside and #targets > 1 and targets or { item })
    end
    local function toggle(item)
        if item.state ~= "met" then return end
        view.selected[item.guid] = not view.selected[item.guid] or nil
        refresh()
    end

    local itemTable = buildTable(items, {
        { key = "check", kind = "check", width = 24 },
        { key = "name", kind = "item", label = "dmColItem", sort = "name" },
        { key = "vendor", label = "dmColVendor", width = 84, justify = "RIGHT", sort = "vendor" },
        { key = "auction", label = "dmColAuction", width = 90, justify = "RIGHT", sort = "auction" },
        { key = "mats", kind = "materials", label = "dmColMats", width = 94, sort = "materials" },
        { key = "de", label = "dmColDE", width = 90, justify = "RIGHT", sort = "de" },
        { key = "advice", kind = "button", label = "dmColAdvice", width = 44, justify = "CENTER", sort = "advice" },
        { key = "lock", kind = "button", width = 26 },
    }, 34, function(frame, cells, item)
        local queued = M.queuedAt(item.guid) ~= nil
        local can = item.state == "met"
        cells.check:SetEnabled(can)
        cells.check:SetChecked(can and view.selected[item.guid] == true)
        cells.check:SetScript("OnClick", function() toggle(item) end)
        frame:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        frame:SetScript("OnClick", function(self, button)
            if button == "RightButton" then menuFor(self, item) else toggle(item) end
        end)
        setItem(cells.name, item, itemName(item) .. (queued and " |cff9fc3e8•|r" or ""),
            not can and text("dmUnclearHint") or item.basis == "table" and text("dmBasisTable") or nil)
        cells.name:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        cells.name:SetScript("OnClick", function(self, button)
            if button == "RightButton" then menuFor(self, item)
            elseif IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick and item.link then
                HandleModifiedItemClick(item.link)
            else toggle(item) end
        end)
        cells.vendor:SetText(money(item.vendor))
        cells.auction:SetText(item.auctionAllowed and stale(estimate(item.auction), item.auctionState)
            or "|cff888888×|r")
        setMaterials(cells.mats, item)
        local doubt = item.de and not item.deConfident and " ?" or ""      -- too small a sample of own results
        cells.de:SetText(stale(estimate(item.de), item.deState) .. doubt)
        local advice = ADVICE[item.advice or "none"]
        local texture = ADVICE_ICON[item.advice or "none"]
        cells.advice.icon:SetShown(texture ~= nil)
        if texture then cells.advice.icon:SetTexture(texture == "spell" and control.icon() or texture) end
        cells.advice.label:SetText(texture and "" or "|cff999999–|r")
        cells.advice:SetScript("OnEnter", function(self) adviceTooltip(self, item) end)
        cells.lock.label:SetText("")
        cells.lock.icon:SetShown(true)
        cells.lock.icon:SetTexture("Interface\\Buttons\\LockButton-Unlocked-Up")
        cells.lock:SetScript("OnClick", function(self) protectMenu(self, { item }) end)
        cells.lock:SetScript("OnEnter", function(self) tooltip(self, text("dmProtectCopy")); GameTooltip:Show() end)
        frame:SetAlpha(can and 1 or 0.65)
        return advice
    end, function(key)
        if view.sort == key then view.descending = not view.descending
        else view.sort, view.descending = key, key ~= "name" and key ~= "advice" end
        refresh()
    end, function(checked)
        view.selected = {}
        if checked then
            for _, item in ipairs(pickable) do view.selected[item.guid] = true end
        end
        refresh()
    end)
    view.itemTable = itemTable
    local itemEmpty = empty(items)

    -- Bottom of the page: the footer line, and one row with "select recommended", the state of the next item and the
    -- one button that disenchants (always in the same place).
    local totals = ui.text(items, "GameFontHighlight", "CENTER")
    totals:SetWordWrap(true)
    totals:SetMaxLines(2)
    local recommended = pushButton(items, 160, function()
        view.selected = {}
        for _, item in ipairs(M.recommended(visible)) do view.selected[item.guid] = true end
        refresh()
    end)
    recommended:SetPoint("BOTTOMLEFT", 8, 4)
    local start = control.secureButton("ForeverCraftDisenchantAction", items, function()
        return items:IsVisible() and panel:IsVisible()
    end)
    start:SetSize(180, 24)
    start:SetPoint("BOTTOMRIGHT", -8, 3)
    totals:SetPoint("BOTTOMLEFT", items, "BOTTOMLEFT", 8, 34)
    totals:SetPoint("BOTTOMRIGHT", items, "BOTTOMRIGHT", -8, 34)
    totals:SetHeight(30)
    totals:SetJustifyV("MIDDLE")
    -- left of the button: the next item (or the one being disenchanted) above, below it the cast bar or a short state
    local nextLine = ui.text(items, "GameFontHighlight", "RIGHT")
    nextLine:SetPoint("TOPRIGHT", start, "TOPLEFT", -12, 4)
    nextLine:SetPoint("TOPLEFT", recommended, "TOPRIGHT", 12, 4)
    nextLine:SetHeight(16)
    local subLine = ui.text(items, "GameFontHighlightSmall", "RIGHT")
    subLine:SetPoint("BOTTOMRIGHT", start, "BOTTOMLEFT", -12, -1)
    subLine:SetPoint("BOTTOMLEFT", recommended, "BOTTOMRIGHT", 12, -1)
    subLine:SetHeight(14)
    subLine:SetTextColor(0.78, 0.74, 0.66)
    local castBar
    do
        local controls = addon.craftControls
        local track
        if controls and controls.progressTrack then
            track, castBar, view.castText = controls.progressTrack(items, 14)
        else
            track = CreateFrame("Frame", nil, items)
            track:SetHeight(14)
            castBar = CreateFrame("StatusBar", nil, track)
            castBar:SetAllPoints()
            castBar:SetMinMaxValues(0, 1)
            view.castText = ui.text(track, "GameFontHighlightSmall", "CENTER")
            view.castText:SetPoint("CENTER")
        end
        track:SetPoint("BOTTOMRIGHT", start, "BOTTOMLEFT", -12, -1)
        track:SetPoint("BOTTOMLEFT", recommended, "BOTTOMRIGHT", 12, -1)
        track:Hide()
        view.castTrack = track
    end
    view.subLine = subLine
    view.buttons = { recommended = recommended, start = start }
    view.next = nextLine

    local function castRemaining()
        local name, _, _, started, finished = UnitCastingInfo("player")
        if not (name and control.busy() and finished) then return end
        return math.max(0, finished / 1000 - GetTime()), math.max(1, (finished - started) / 1000)
    end
    local function tickCast()
        local seconds, total = castRemaining()
        if not seconds then items:SetScript("OnUpdate", nil); refresh(); return end
        castBar:SetValue(1 - seconds / total)
        view.castText:SetText(text("dmRunning") .. " " .. text("dmRemaining"):format(("%.1f"):format(seconds)))
    end

    -- The state next to the button: who is next, what runs, why the button is off. The button is on exactly when the
    -- next item of the selection is in the bags, unlocked and fit, and no cast is running; the click itself checks
    -- everything again.
    function view.paintNext(found)
        local entry = M.queue[1]
        local current
        if entry then
            for _, item in ipairs(found.items) do
                if item.guid == entry.guid then current = item end
            end
        end
        local seconds = castRemaining()
        local busy = control.busy()
        local name = entry and itemName({ quality = entry.quality, name = entry.name, itemID = entry.itemID }) or ""
        local sub, why = "", nil
        if busy then
            nextLine:SetText(entry and text("dmRunningItem"):format(name) or text("dmRunning"))
        elseif entry then
            nextLine:SetText(text("dmNextItem"):format(name))
            why = not M.hasSpell() and "unfit" or not current and "missing" or current.locked and "locked"
                or (LootFrame and LootFrame:IsShown()) and "loot" or nil
            if why then sub = "|cffffa040" .. text("dmStatus_" .. why) .. "|r" end
        else
            nextLine:SetText("")
        end
        local last = control.last
        if not busy and not why then
            if control.cancelled then sub = "|cffffa040" .. text("dmCancelled") .. "|r"
            elseif last and (GetTime and GetTime() or 0) - last.at < 10 then
                local parts = {}
                for itemID, quantity in pairs(last.entry.materials) do
                    parts[#parts + 1] = ("|T%s:14:14|t %d× %s"):format(tostring(icon(itemID)), quantity,
                        materialName(itemID))
                end
                sub = text("dmReceived") .. " " .. table.concat(parts, ", ")
            elseif #control.awaiting > 0 then sub = text("dmWaitLoot")
            elseif not entry and control.finishedCount then
                sub = text("dmAllDone"):format(control.finishedCount)
            end
        end
        view.castTrack:SetShown(seconds ~= nil)
        subLine:SetShown(seconds == nil)
        subLine:SetText(sub)
        items:SetScript("OnUpdate", seconds and tickCast or nil)
        if seconds then tickCast() end
        if not InCombatLockdown() then
            local ready = current ~= nil and not busy and not why and M.hasSpell()
            start:SetEnabled(ready)
            -- diagnosis: the one condition that is still open, named once per change
            local open = entry and not ready
                and (control.openCondition() or why or (not current and "item not in bags")) or nil
            if open ~= view.lastOpen then
                view.lastOpen = open
                if open then control.trace("button off: " .. tostring(open)) end
            end
            local released = control.released
            if ready and released and (GetTime and GetTime() or 0) - (released.releasedAt or 0) < 5 then
                control.stamp(released, "enabled")
            end
        end
    end

    -- Protected ---------------------------------------------------------------------------
    local guarded = pages.protected
    local find2 = search(guarded, function(value) view.protectedFilter.search = value end)
    local categoryDrop = dropdown(guarded, 160, function()
        local list = { { "", text("dmAllCategories") } }
        for _, entry in ipairs(M.categories()) do list[#list + 1] = { entry.key, categoryName(entry) } end
        return list
    end, function(v) return (view.protectedFilter.category or "") == v end,
        function(v) view.protectedFilter.category = v ~= "" and v or nil end)
    local manage = pushButton(guarded, 120, function(self)
        local entries = { { text("dmNewCategory"), function()
            askName(text("dmCategoryName"), function(name) M.createCategory(name); refresh() end)
        end } }
        for _, entry in ipairs(M.categories()) do
            if entry.own then
                entries[#entries + 1] = { text("dmRenameCategory"):format(entry.name), function()
                    askName(text("dmCategoryName"), function(name) M.renameCategory(entry.key, name); refresh() end)
                end }
                entries[#entries + 1] = { text("dmDeleteCategory"):format(entry.name), function()
                    M.deleteCategory(entry.key)
                    view.protectedFilter.category = nil
                    refresh()
                end }
            end
        end
        ui.contextMenu(self, entries)
    end)
    local function guardedMenu(owner, entry)
        local record = entry.record
        local entries = { { text("dmUnprotect"), function()
            ask(text("dmUnprotectAsk"):format(record.name or "?"), function()
                M.unprotect(entry.scope, entry.key)
                control.refresh()
            end)
        end } }
        for _, category in ipairs(M.categories()) do
            local on = record.categories and record.categories[category.key]
            entries[#entries + 1] = { (on and "[x] " or "[ ] ") .. categoryName(category), function()
                M.assign(entry.scope, entry.key, category.key, not on)
                refresh()
            end }
        end
        ui.contextMenu(owner, entries)
    end
    local WHERE = { bags = "dmWhereBags", bank = "dmWhereBank", equipped = "dmWhereEquipped" }
    local guardedTable = buildTable(guarded, {
        { key = "name", kind = "item", label = "dmColItem" },
        { key = "categories", label = "dmColCategories", width = 170 },
        { key = "level", label = "dmColLevel", width = 46, justify = "RIGHT" },
        { key = "place", label = "dmColPlace", width = 130 },
        { key = "seen", label = "dmColSeen", width = 92 },
        { key = "lock", kind = "button", width = 26 },
    }, 34, function(frame, cells, entry)
        local record = entry.record
        local item = { itemID = record.itemID, link = record.link, name = record.name, quality = record.quality,
            texture = record.texture }
        setItem(cells.name, item, itemName(item) .. " |cff999999("
            .. text(entry.scope == "id" and "dmScopeID" or "dmScopeCopy") .. ")|r")
        cells.name:SetScript("OnClick", function(self) guardedMenu(self, entry) end)
        cells.categories:SetText(categoryList(record))
        cells.level:SetText(record.required and record.required > 0 and tostring(record.required) or "–")
        local place = entry.found and WHERE[record.where] and text(WHERE[record.where]) or text("dmNotFound")
        local who = record.character and record.character:match("%-(.+)$")
        cells.place:SetText(place .. (who and (" · " .. who) or ""))
        cells.seen:SetText(record.seenAt and date("%d.%m. %H:%M", record.seenAt) or "–")
        cells.lock.label:SetText("")
        cells.lock.icon:Show()
        cells.lock.icon:SetTexture("Interface\\Buttons\\LockButton-Locked-Up")
        cells.lock:SetScript("OnClick", function(self) guardedMenu(self, entry) end)
        frame:SetScript("OnClick", function(self) guardedMenu(self, entry) end)
    end, function() end)
    view.guardedTable = guardedTable
    local guardedEmpty = empty(guarded)

    -- History -----------------------------------------------------------------------------
    local past = pages.history
    local characterDrop = dropdown(past, 170, function()
        local list = { { "", text("dmAllCharacters") } }
        for _, key in ipairs(M.historyCharacters()) do list[#list + 1] = { key, key:match("%-(.+)$") or key } end
        return list
    end, function(v) return (view.historyFilter.character or "") == v end,
        function(v) view.historyFilter.character = v ~= "" and v or nil end)
    local periodDrop = dropdown(past, 150, function()
        return { { 0, text("dmAllTime") }, { 1, text("dmDays"):format(1) }, { 7, text("dmDays"):format(7) },
            { 30, text("dmDays"):format(30) } }
    end, function(v) return (view.historyFilter.days or 0) == v end,
        function(v) view.historyFilter.days = v ~= 0 and v or nil end)
    local statsLine = ui.text(past, "GameFontHighlightSmall")
    statsLine:SetWordWrap(true)
    statsLine:SetJustifyV("TOP")
    local pastTable = buildTable(past, {
        { key = "date", label = "dmColDate", width = 92 },
        { key = "who", label = "dmColChar", width = 90 },
        { key = "name", kind = "item", label = "dmColItem" },
        { key = "got", label = "dmReceived", width = 190 },
        { key = "value", label = "dmColValue", width = 90, justify = "RIGHT" },
    }, 34, function(_, cells, entry)
        cells.date:SetText(date("%d.%m. %H:%M", entry.at))
        cells.who:SetText(entry.character and entry.character:match("%-(.+)$") or "–")
        setItem(cells.name, { itemID = entry.itemID, link = entry.link, quality = entry.quality,
            name = entry.link and entry.link:match("%[(.-)%]") })
        local parts = {}
        for itemID, quantity in pairs(entry.materials or {}) do
            parts[#parts + 1] = ("%d× |T%s:16:16|t"):format(quantity, tostring(icon(itemID)))
        end
        cells.got:SetText(#parts == 0 and "|cff999999–|r" or table.concat(parts, "  "))
        cells.value:SetText(estimate(entry.value))
    end, function() end)
    view.pastTable = pastTable
    local pastEmpty = empty(past)
    local prune = pushButton(past, 170, function() ask(text("dmPrune"),
        function() M.clearHistory(30); refresh() end) end)
    prune:SetPoint("BOTTOMLEFT", 8, 4)
    local wipeAll = pushButton(past, 130, function() ask(text("dmClearAsk"),
        function() M.clearHistory(); refresh() end) end)
    wipeAll:SetPoint("LEFT", prune, "RIGHT", 8, 0)
    -- deletes the whole history: marked as a critical action (red frame and icon, not colour alone)
    if wipeAll.SetKind then wipeAll:SetKind("critical") end
    local assets = ui.text(past, "GameFontDisableSmall")
    assets:SetPoint("LEFT", wipeAll, "RIGHT", 10, 0)
    assets:SetPoint("RIGHT", past, "RIGHT", -8, 0)
    assets:SetWordWrap(true)
    assets:SetMaxLines(2)

    -- Layout and refresh --------------------------------------------------------------------
    local function placeTable(list, page, top, bottom, width, entries)
        list.head:ClearAllPoints()
        list.head:SetPoint("TOPLEFT", page, "TOPLEFT", 4, -top)
        list.head:SetPoint("TOPRIGHT", page, "TOPRIGHT", -4, -top)
        list.scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -26, bottom)
        list.show(entries, width - 8)
    end

    local refreshing
    -- the motif only in the room the shown table leaves free below its last row
    local function placeMotif(list, total, tab)
        if not motif or view.tab ~= tab then return end
        local top, bottom = list.scroll and list.scroll:GetTop(), box:GetBottom()
        if not top or not bottom then motif:Hide() return end
        motif.Layout(box:GetWidth(), box:GetHeight(), { free = top - bottom - total - 8 })
    end
    itemTable.onFilled = function(total) placeMotif(itemTable, total, "items") end
    guardedTable.onFilled = function(total) placeMotif(guardedTable, total, "protected") end
    pastTable.onFilled = function(total) placeMotif(pastTable, total, "history") end

    refresh = function()
        if refreshing or not panel:IsVisible() or InCombatLockdown() then return end
        refreshing = true
        local width = math.max(560, panel:GetWidth() - 16)
        local found = M.scan()
        local info = C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID
            and C_TradeSkillUI.GetProfessionInfoBySkillLineID(333)
        local cap = info and info.maxSkillLevel
        local skill = addon.EnchantingSkill()
        local level = skill and (cap and cap > 0 and (skill .. "/" .. cap) or tostring(skill)) or "–"
        summary:SetText(table.concat({ text("dmSkill"):format(level), text("dmEligible"):format(#found.items),
            text("dmProtectedCount"):format(#M.protectedList()) }, "   ·   "))
        local old, missing, undated = 0, 0, 0
        for _, item in ipairs(found.items) do
            if item.auctionState == "stale" or item.deState == "stale" then old = old + 1
            elseif item.auctionState == "missing" or item.deState == "missing" then missing = missing + 1
            elseif item.auctionState == "unknown" or item.deState == "unknown" then undated = undated + 1 end
        end
        local lines = {}
        if old > 0 then lines[#lines + 1] = text("dmWarnStale"):format(old) end
        if missing > 0 then lines[#lines + 1] = text("dmWarnMissing"):format(missing) end
        if undated > 0 then lines[#lines + 1] = text("dmWarnUnknown"):format(undated) end
        warning.lines = lines
        warning:SetShown(view.tab == "items" and (old > 0 or missing > 0))
        tabs.Update(view.tab)
        for key, page in pairs(pages) do page:SetShown(key == view.tab) end

        if view.tab == "items" then
            local source = {}
            for _, item in ipairs(found.items) do source[#source + 1] = item end
            view.unclearCount = #found.unclear
            if view.unclear then
                for _, item in ipairs(found.unclear) do source[#source + 1] = item end
            end
            visible = M.sort(M.filter(source, filter), view.sort, view.descending)
            pickable = {}
            local present = {}
            for _, item in ipairs(visible) do
                present[item.guid] = true
                if item.state == "met" then pickable[#pickable + 1] = item end
            end
            for guid in pairs(view.selected) do
                if not present[guid] then view.selected[guid] = nil end
            end
            for guid in pairs(view.selected) do
                if control.isConsumed(guid) then view.selected[guid] = nil end
            end
            local chosen = selectedItems()
            control.sync(chosen, found.bags)
            local extra = active()
            view.filterText = extra > 0 and ("|cffffd100" .. text("dmFilterOn"):format(extra) .. "|r")
                or text("dmFilter")
            if filterDrop.GenerateMenu then filterDrop:GenerateMenu() end
            if not (filterDrop.SetSelectionText or filterDrop.SetSelectionTranslator) and filterDrop.SetDefaultText then
                filterDrop:SetDefaultText(view.filterText)
            end
            qualityDrop.Sync()
            local qualityLabels = { text("dmAllQuality") }
            for q = 2, 4 do qualityLabels[#qualityLabels + 1] = _G["ITEM_QUALITY" .. q .. "_DESC"] or tostring(q) end
            fit(qualityDrop, qualityLabels, 130)
            fit(filterDrop, { text("dmFilter"), text("dmFilterOn"):format(9) }, 100)
            warning:ClearAllPoints()
            warning:SetPoint("TOPRIGHT", items, "TOPRIGHT", -8, -6)
            find:ClearAllPoints()
            find:SetPoint("TOPLEFT", items, "TOPLEFT", 8, -6)
            qualityDrop:ClearAllPoints()
            qualityDrop:SetPoint("LEFT", find, "RIGHT", 10, 0)
            filterDrop:ClearAllPoints()
            filterDrop:SetPoint("LEFT", qualityDrop, "RIGHT", 10, 0)
            local vendor, de, openDE = 0, 0, 0
            for _, item in ipairs(chosen) do
                vendor = vendor + (item.vendor or 0)
                if item.de then de = de + item.de else openDE = openDE + 1 end
            end
            local progressNow, progressOf, open = control.progress()
            if progressNow then
                -- while working through the selection: which item is on and how many of the selection are left
                totals:SetText(text("dmProgress"):format(progressNow, progressOf, open))
            else
                totals:SetText(text("dmSummary"):format(#chosen, money(vendor), estimate(de) .. (openDE > 0 and " *"
                    or "")))
            end
            local count = #M.queue
            label(recommended, text("dmSelectRec"))
            recommended:SetWidth(math.max(recommended:GetWidth(), 160))
            start:SetText(text("dmStart"):format(count))
            view.paintNext(found)
            itemTable.setHeadChecked(#pickable > 0 and #chosen == #pickable)
            placeTable(itemTable, items, 36, 70, width, visible)
            itemEmpty:SetShown(#visible == 0)
            itemEmpty:SetText(text(not M.hasSpell() and "dmNoSkill" or #found.unclear > 0 and "dmOnlyUnclear"
                or "dmEmptyItems"))
        elseif view.tab == "protected" then
            categoryDrop.Sync()
            label(manage, text("dmManage"))
            find2:ClearAllPoints()
            find2:SetPoint("TOPLEFT", guarded, "TOPLEFT", 8, -6)
            categoryDrop:ClearAllPoints()
            categoryDrop:SetPoint("LEFT", find2, "RIGHT", 10, 0)
            manage:ClearAllPoints()
            manage:SetPoint("LEFT", categoryDrop, "RIGHT", 10, 0)
            local list = M.filterProtected(M.protectedList(), view.protectedFilter.search,
                view.protectedFilter.category)
            placeTable(guardedTable, guarded, 36, 6, width, list)
            guardedEmpty:SetShown(#list == 0)
            guardedEmpty:SetText(text("dmEmptyProtected"))
        else
            characterDrop.Sync()
            periodDrop.Sync()
            characterDrop:ClearAllPoints()
            characterDrop:SetPoint("TOPLEFT", past, "TOPLEFT", 8, -6)
            periodDrop:ClearAllPoints()
            periodDrop:SetPoint("LEFT", characterDrop, "RIGHT", 10, 0)
            local entries = M.history(view.historyFilter)
            local stats = M.stats(entries)
            local got = {}
            for itemID, quantity in pairs(stats.materials) do
                got[#got + 1] = ("%d× %s"):format(quantity, materialName(itemID))
            end
            table.sort(got)
            local compare = {}
            for itemID, row in pairs(stats.expected) do
                compare[#compare + 1] = ("%s %.1f/%d"):format(materialName(itemID), row.expected, row.received)
            end
            table.sort(compare)
            local out = { table.concat({ text("dmStatCount"):format(stats.count),
                text("dmStatVendor"):format(money(stats.vendor)), text("dmStatValue"):format(estimate(stats.value)),
                text("dmStatSurplus"):format(stats.surplusCount > 0 and estimate(stats.surplus) or "–") }, "   ·   ") }
            if #got > 0 then out[#out + 1] = text("dmReceived") .. " " .. table.concat(got, ", ") end
            if #compare > 0 then
                out[#out + 1] = text("dmStatCompare"):format(stats.compared) .. " " .. table.concat(compare, ", ")
            end
            statsLine:ClearAllPoints()
            statsLine:SetPoint("TOPLEFT", 8, -40)
            statsLine:SetWidth(width - 16)
            statsLine:SetText(table.concat(out, "\n"))
            local height = math.min(90, math.max(14, statsLine:GetStringHeight() or 14))
            statsLine:SetHeight(height)
            placeTable(pastTable, past, 40 + height + 8, 34, width, entries)
            pastEmpty:SetShown(#entries == 0)
            pastEmpty:SetText(text("dmEmptyHistory"))
            label(prune, text("dmPrune"))
            label(wipeAll, text("dmClearAll"))
            assets:SetText(text("dmAssets"))
        end
        refreshing = false
    end
    view.Refresh = refresh
    view.summary = summary
    control.onChange(refresh)
    panel:HookScript("OnSizeChanged", refresh)
    return view
end
