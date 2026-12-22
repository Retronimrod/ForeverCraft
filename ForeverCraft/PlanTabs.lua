-- The shopping and farming list in three views: materials, planned crafts and recipes. All
-- three read the one plan (ForeverCraftShopping) and the started routes; nothing is stored
-- here but the view looked at last.
local _, addon = ...
local tabs = {}
addon.planTabs = tabs

tabs.KEYS = { "materials", "crafts", "recipes" }
local TITLES = { materials = "tabMaterials", crafts = "tabCrafts", recipes = "tabRecipes" }
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local BOX = "Interface\\Icons\\INV_Box_02"
local SEARCH = "Interface\\Common\\UI-Searchbox-Icon"
local VENDOR = "Interface\\GossipFrame\\VendorGossipIcon"
local HAMMER = "Interface\\Icons\\Trade_BlackSmithing"
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t"
-- Geometry of the list, in one place: row heights, icon size, the width of the actions column and of the cost column.
local MATERIAL_HEIGHT, RECIPE_HEIGHT, ACTIONS, COST, ITEM_ICON = 30, 40, 110, 112, 24
local HEAD_HEIGHT, TAB_GAP = 24, 8

local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end

local function money(copper)
    return GetMoneyString and GetMoneyString(copper) or tostring(copper)
end

local function colored(code, value) return "|cff" .. code .. value .. "|r" end

local function count(itemID) return C_Item.GetItemCount(itemID, false) or 0 end

local function itemName(itemID)
    return addon.GetLoadedItemName(itemID) or ("#" .. itemID)
end

local function itemIcon(itemID)
    return itemID and C_Item.GetItemInfoInstant and select(5, C_Item.GetItemInfoInstant(itemID)) or QUESTION
end

local function qualityColor(itemID)
    local info = C_Item.GetItemInfo
    local quality = info and select(3, info(itemID))
    return quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality] or nil
end

-- Cost column: three different answers that must not look alike. Nothing missing = no further cost (green); the rest
-- is covered by the own bank = nothing to buy; a price = the estimate; no price known = "no price", never a zero.
function tabs.costText(data, copper)
    if data.missing <= 0 then return colored("7aed75", text("tabCostNone")) end
    if data.missing <= data.bank then return colored("ffd24d", text("tabCostBank")) end
    if copper then return money(copper) end
    return colored("a0a0a0", text("tabNoPrice"))
end

function tabs.selected()
    local key = ForeverCraftDB and ForeverCraftDB.planTab
    return TITLES[key] and key or "materials"
end

function tabs.select(key)
    if not TITLES[key] then return end
    ForeverCraftDB = ForeverCraftDB or {}
    ForeverCraftDB.planTab = key
end

-- Data ---------------------------------------------------------------------------------------

-- Cheapest known way to buy the missing pieces. -> copper, source name; nil if unknown
function tabs.cost(itemID, amount)
    if amount <= 0 then return end
    local copper, source, info
    if GetMoneyString then copper, source, info = addon.GetMarketEstimate(itemID, amount) end
    local bridge = addon.foreverData
    local unit = bridge and bridge.vendorUnitPrice
        and bridge.vendorUnitPrice(itemID, UnitFactionGroup and UnitFactionGroup("player"))
    if unit then
        local vendor = math.ceil(unit * amount)
        if not copper or vendor < copper then copper, source, info = vendor, text("mgVendorSource"), nil end
    end
    return copper, source, info
end

-- -> estimated rest of the purchase, missing positions, positions without any price
function tabs.totals(rows)
    local value, missing, unpriced = 0, 0, 0
    for _, row in ipairs(rows) do
        if row.missing > 0 then
            missing = missing + 1
            -- pieces in the own bank need not be bought
            local buy = math.max(0, row.missing - row.bank)
            if buy > 0 then
                local copper = tabs.cost(row.itemID, buy)
                if copper then value = value + copper else unpriced = unpriced + 1 end
            end
        end
    end
    return value, missing, unpriced
end

-- What other characters hold of an item: lines "name: n". Never counted as available.
local function others(itemID)
    local inventory, lines = addon.inventory, {}
    if not inventory or not inventory.counts then return lines end
    local byCharacter, own = inventory.counts(itemID) or {}, inventory.currentKey()
    for _, key in ipairs(inventory.characterKeys()) do
        local entry = key ~= own and byCharacter[key]
        if entry then lines[#lines + 1] = ("%s: %d"):format(key, entry.bags + entry.bank) end
    end
    return lines
end

local ORDER = { vendor = 1, trainer = 2, quest = 3, drop = 4, container = 5, item = 6, profession = 7 }

local function bestSource(recipeID)
    local best
    for _, source in ipairs(addon.recipeBook.sources and addon.recipeBook.sources(recipeID) or {}) do
        if ORDER[source.kind] and (not best or ORDER[source.kind] < ORDER[best]) then best = source.kind end
    end
    return best
end

local function recipeStatus(recipeID, professionID, itemID, unconfirmed)
    local book = addon.recipeBook
    local status = book.status(recipeID, addon.inventory and addon.inventory.currentKey(), professionID)
    if status == "learned" then return "learned" end
    if itemID and count(itemID) > 0 then return "present" end
    if status == "unknown" or unconfirmed then return "unconfirmed" end
    return "missing"
end

-- Recipes planned crafts or started routes still need; those learned meanwhile are shown as
-- done for as long as their route lists them.
-- -> { {recipeID, professionID, status, kind, itemID, places, skill, cost, route} }
function tabs.recipes()
    local list, known = {}, {}
    local function add(recipeID, professionID, way)
        if known[recipeID] then return end
        local kind, itemID, places = addon.mini.acquisition(recipeID, way)
        local status = recipeStatus(recipeID, professionID, itemID, way and way.confirmed == false)
        -- the active list only shows what is still to be learned; a learned recipe is no open position
        -- (the history stays in the finished guide), whether a plan or a route named it
        if status == "learned" then return end
        local summary = addon.recipeBook.summary and addon.recipeBook.summary(recipeID)
            or addon.recipeBook.get(recipeID)
        local entry = { recipeID = recipeID, professionID = professionID, way = way, kind = kind, itemID = itemID,
            places = places, status = status, skill = summary and summary.requiredSkill }
        if way and way.cost and way.cost > 0 and not way.costUnknown then entry.cost = way.cost
        elseif kind == "ah" or kind == "vendor" then entry.cost = itemID and tabs.cost(itemID, 1) or nil
        elseif kind == "trainer" then
            local offer = places[1] and addon.foreverData and addon.foreverData.trainers(recipeID)
            local price = offer and offer[1] and offer[1].price
            if price and price.class == "estimate" then entry.cost = price.copper end
        end
        known[recipeID], list[#list + 1] = entry, entry
    end
    for _, professionID in ipairs(addon.mini.routes()) do
        local route = addon.tracker.get(professionID)
        local info = addon.tracker.evaluate and addon.tracker.evaluate(route)
        if not (info and info.finished) then        -- a finished route needs no further recipe
            for _, step in ipairs(route.result.steps) do
                if step.type == "recipe" then
                    add(step.recipeID, step.professionID or professionID, step.acquisition)
                    if known[step.recipeID] then known[step.recipeID].route = true end
                end
            end
        end
    end
    local planned = {}
    for recipeID, entry in pairs(ForeverCraftShopping or {}) do
        if type(entry) == "table" and entry.items then planned[#planned + 1] = recipeID end
    end
    table.sort(planned)
    for _, recipeID in ipairs(planned) do
        local entry = ForeverCraftShopping[recipeID]
        local need = entry.need
        local kind = need and need.way or bestSource(recipeID)
        add(recipeID, entry.professionID, { kind = kind, itemID = need and need.itemID,
            confirmed = not (need and need.unconfirmed) }, true)
    end
    local rank = { present = 1, missing = 2, unconfirmed = 3, learned = 4 }
    table.sort(list, function(a, b)
        if a.status ~= b.status then return rank[a.status] < rank[b.status] end
        return a.recipeID < b.recipeID
    end)
    return list
end

-- "1 planned recipe  ·  3 open crafts": recipe positions and the quantity to craft are different things.
function tabs.craftSummary(recipes, openCrafts)
    return text(recipes == 1 and "tabCraftRecipeOne" or "tabCraftRecipeMany"):format(recipes) .. "  ·  "
        .. text(openCrafts == 1 and "tabCraftOpenOne" or "tabCraftOpenMany"):format(openCrafts)
end

-- What stands between the materials and a craft right now (materials are only one of the reasons): the recipe is not
-- learned, the skill is too low, the client reports a cooldown. Only what the client reports is shown; the cooldown is
-- read from the recipe info when it carries one (not every client version does) and then limits "craftable now" to 0.
function tabs.readiness(job)
    local notes = {}
    local recipeID, entry = job.id, job.entry
    local professionID = entry.professionID
    local status = recipeStatus(recipeID, professionID, nil, false)
    if status ~= "learned" and status ~= "unconfirmed" then
        notes[#notes + 1] = colored("ff6a55", text("tabNotLearned"))
        job.blocked = true
    end
    local summary = addon.recipeBook.summary and addon.recipeBook.summary(recipeID)
    local live = professionID and addon.guide and addon.guide.profession and addon.guide.profession(professionID)
    if summary and summary.requiredSkill and live and live.skill and live.skill < summary.requiredSkill then
        notes[#notes + 1] = colored("ffbf61", text("tabNeedSkill"):format(summary.requiredSkill))
    end
    local info = C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(recipeID)
    local left = type(info) == "table" and tonumber(info.cooldown) or nil
    if left and left > 0 then
        local timeText = SecondsToTime and SecondsToTime(left) or tostring(left)
        notes[#notes + 1] = colored("ffbf61", text("tabCooldown"):format(timeText))
        job.craftable, job.craftableWithBank = 0, 0
    end
    return notes
end

-- Note of a planned craft: what kind of order it is.
function tabs.jobKind(job)
    local notes = tabs.readiness(job)
    local output = addon.planRows.Output(job.id, job.entry)
    if output then
        for recipeID, other in pairs(ForeverCraftShopping or {}) do
            if recipeID ~= job.id and type(other) == "table" and other.items and other.items[output] then
                notes[#notes + 1] = text("tabIntermediate")
                break
            end
        end
    end
    local entry = job.entry
    if entry.routeProfession then
        local live = addon.guide and addon.guide.profession(entry.routeProfession)
        notes[#notes + 1] = text("tabRoute"):format(live and live.name or entry.professionName or "")
    end
    return notes
end

-- Widgets ------------------------------------------------------------------------------------

local function label(parent, font, justify)
    local value = parent:CreateFontString(nil, "OVERLAY", font)
    value:SetJustifyH(justify or "LEFT")
    value:SetWordWrap(false)
    return value
end

local function hideTip() GameTooltip:Hide() end

local function iconButton(parent, texture, onClick, hint)
    local control = CreateFrame("Button", nil, parent)
    control:SetSize(18, 18)
    control:SetNormalTexture(texture)
    control:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    control:SetMotionScriptsWhileDisabled(true)
    control:SetScript("OnClick", onClick)
    control:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        hint()
        GameTooltip:Show()
    end)
    control:SetScript("OnLeave", hideTip)
    return control
end

local function enable(control, on)
    control:SetEnabled(on and true or false)
    control:SetAlpha(on and 1 or 0.35)
end

-- Tab strip (the shared ui.tabs), a summary line and the head bar above the scrolling list. Every tab starts its
-- content at the same place: strip, one baseline, summary, head bar, rows - each anchored to the one above.
function tabs.Build(window, refresh)
    local inset, scroll = window.inset, window.scroll
    window.tabStrip = addon.ui.tabs(inset, tabs.KEYS, function(key) return text(TITLES[key]) end, function(key)
        tabs.select(key)
        scroll:SetVerticalScroll(0)
        refresh()
    end, { anchor = { "TOPLEFT", inset, "TOPLEFT", 12, -6 }, gap = 4, baseline = 4 })
    window.tabButtons = window.tabStrip
    window.summary = label(inset, "GameFontNormalSmall")
    window.summary:SetHeight(14)
    window.summary:SetPoint("TOPLEFT", window.tabButtons[1], "BOTTOMLEFT", 4, -TAB_GAP)
    window.summary:SetPoint("RIGHT", inset, "RIGHT", -14, 0)
    window.columns = CreateFrame("Frame", nil, inset)
    window.columns:SetPoint("TOPLEFT", window.summary, "BOTTOMLEFT", 0, -6)
    window.columns:SetPoint("RIGHT", inset, "RIGHT", -25, 0)
    window.columns:SetHeight(HEAD_HEIGHT)
    -- one continuous head bar over the whole table width: nearly opaque dark brown, bronze lower edge
    window.columns.bar = window.columns:CreateTexture(nil, "BACKGROUND")
    window.columns.bar:SetAllPoints()
    window.columns.bar:SetColorTexture(0.11, 0.075, 0.045, 0.96)
    window.columns.edge = window.columns:CreateTexture(nil, "BORDER")
    window.columns.edge:SetPoint("BOTTOMLEFT", 0, 0)
    window.columns.edge:SetPoint("BOTTOMRIGHT", 0, 0)
    window.columns.edge:SetHeight(1)
    window.columns.edge:SetColorTexture(0.62, 0.43, 0.2, 0.9)
    window.columns.labels = {}
    for i = 1, 7 do
        local title = label(window.columns, "GameFontNormalSmall", i == 1 and "LEFT" or "RIGHT")
        title:SetTextColor(1, 0.86, 0.5)
        window.columns.labels[i] = title
    end
    window.empty:ClearAllPoints()
    window.empty:SetPoint("TOPLEFT", window.columns, "BOTTOMLEFT", 0, -8)
    window.empty:SetPoint("RIGHT", window, "RIGHT", -16, 0)
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", window.columns, "BOTTOMLEFT", 0, -2)
    scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -25, 8)
end

-- Right edges of the number columns, from the right: need, bags, bank, missing, cost.
-- Width of each number column: at least what four digits need, and as wide as its heading in the current language
-- (set by columnTitles), so a longer translation is never cut off.
tabs.widths = { need = 38, bags = 38, bank = 38, missing = 42 }

-- right[key] = distance of the column's right edge from the row's right edge; the head bar and every row call this
-- with the same width, so heads and rows share one geometry. The actions sit at the far right (ACTIONS wide).
function tabs.layout(width)
    local cost = width >= 440 and COST or 0
    local W = tabs.widths
    local right = { cost = ACTIONS + 4 }
    right.missing = right.cost + cost + (cost > 0 and 4 or 0)
    right.bank = right.missing + W.missing + 2
    right.bags = right.bank + W.bank + 2
    right.need = right.bags + W.bags + 2
    return right, cost, math.max(60, width - right.need - W.need - 2 - 30)
end

-- shown: "materials" (all column titles), "crafts"/"recipes" (the same bar, one title: where the rows begin is equal)
local function columnTitles(window, width, shown, titleKey)
    window.columns:SetShown(true)
    local list = window.columns.labels
    list[1]:ClearAllPoints()
    list[1]:SetPoint("LEFT", shown == "materials" and (ITEM_ICON + 4) or 12, 0)
    if shown ~= "materials" then
        list[1]:SetText(text(titleKey))
        for i = 2, 7 do list[i]:SetText("") end
        return
    end
    -- the headings decide the column widths first
    for i, key in ipairs({ "need", "bags", "bank", "missing" }) do
        local value = list[i + 1]
        value:SetWidth(300)
        value:SetText(text(({ "gdMatNeed", "gdMatBags", "gdMatBank", "tabMissing" })[i]))
        tabs.widths[key] = math.max(key == "missing" and 42 or 38, math.ceil(value:GetStringWidth() or 0) + 4)
    end
    local right, cost = tabs.layout(width)
    list[1]:SetText(text("gdMatItem"))
    local W = tabs.widths
    for i, column in ipairs({ { "need", "gdMatNeed", W.need }, { "bags", "gdMatBags", W.bags },
        { "bank", "gdMatBank", W.bank },
        { "missing", "tabMissing", W.missing }, { "cost", "gdMatCost", cost } }) do
        local value = list[i + 1]
        value:ClearAllPoints()
        value:SetPoint("RIGHT", window.columns, "RIGHT", -right[column[1]], 0)
        value:SetWidth(math.max(1, column[3]))
        value:SetText(column[3] > 0 and text(column[2]) or "")
    end
    local actions = list[7]
    actions:ClearAllPoints()
    actions:SetPoint("RIGHT", window.columns, "RIGHT", -6, 0)
    actions:SetWidth(ACTIONS - 6)
    actions:SetJustifyH("RIGHT")
    actions:SetText(text("tabActions"))
end

local function materialTooltip(self)
    local data = self.data
    if not data then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("item:" .. data.itemID)
    local function add(value, r, g, b) GameTooltip:AddLine(value, r or 1, g or 1, b or 1, true) end
    add(text("tabHave"):format(data.bags, data.total))
    if data.bank > 0 then add(text("mgInBank"):format(data.bank), 1, 0.82, 0.3) end
    if (data.mail or 0) > 0 then add(text("dlMail"):format(data.mail), 0.7, 0.85, 1) end
    local expected = data.transit - (data.mail or 0)
    if expected > 0 then add(text("tabTransit"):format(expected), 0.7, 0.85, 1) end
    if (data.stale or 0) > 0 then add(text("dlStale"):format(data.stale), 1, 0.7, 0.3) end
    if data.produced > 0 then add(text("tabProduced"):format(data.produced), 0.7, 0.85, 1) end
    if data.missing > 0 then add(text("tabToGet"):format(data.missing), 1, 0.45, 0.35) end
    local list = others(data.itemID)
    if #list > 0 then
        add(text("tabOthers"), 0.7, 0.7, 0.7)
        for _, line in ipairs(list) do add("  " .. line, 0.7, 0.7, 0.7) end
    end
    if self.source then
        local origin = addon.prices and addon.prices.describe(self.sourceInfo) or addon.PriceSourceLabel(self.source)
        add(text("tabPriceFrom"):format(origin), 0.7, 0.7, 0.7)
    end
    GameTooltip:Show()
end

tabs.materialTooltip = materialTooltip -- for the tests

local function materialRow(content, refresh)
    local row = CreateFrame("Frame", nil, content)
    row:SetHeight(MATERIAL_HEIGHT)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
        self.hover:Show()
        materialTooltip(self)
    end)
    row:SetScript("OnLeave", function(self)
        self.hover:Hide()
        GameTooltip:Hide()
    end)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ITEM_ICON, ITEM_ICON)
    row.icon:SetPoint("LEFT")
    row.hover = row:CreateTexture(nil, "BACKGROUND")
    row.hover:SetAllPoints()
    row.hover:SetColorTexture(1, 0.82, 0.3, 0.10)
    row.hover:Hide()
    row.name = label(row, "GameFontHighlight")
    row.need, row.bags, row.bank = label(row, "GameFontHighlightSmall", "RIGHT"),
        label(row, "GameFontHighlightSmall", "RIGHT"), label(row, "GameFontHighlightSmall", "RIGHT")
    row.missing = label(row, "GameFontHighlight", "RIGHT")
    row.cost = label(row, "GameFontHighlightSmall", "RIGHT")
    row.divider = row:CreateTexture(nil, "ARTWORK")
    row.divider:SetColorTexture(0.57, 0.41, 0.24, 0.30)
    row.divider:SetHeight(1)
    row.divider:SetPoint("BOTTOMLEFT")
    row.divider:SetPoint("BOTTOMRIGHT")
    row.remove = CreateFrame("Button", nil, row, "UIPanelCloseButton")
    row.remove:SetSize(18, 18)
    row.remove:SetPoint("RIGHT", 2, 0)
    row.remove:SetMotionScriptsWhileDisabled(true)
    row.remove:SetScript("OnClick", function()
        for _, professionID in ipairs(row.data.professions) do
            addon.RemoveShoppingItem(ForeverCraftShopping, professionID, row.data.itemID)
        end
        refresh()
    end)
    row.remove:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(row.data.route and text("tabNoRemove") or addon.GetText().removeShoppingItem,
            1, 1, 1, true)
        GameTooltip:Show()
    end)
    row.remove:SetScript("OnLeave", hideTip)
    row.vendor = iconButton(row, VENDOR, function()
        addon.npcNav.show(row.places, "list", addon.mini.shown() and addon.mini.frame() or nil, true)
    end, function()
        GameTooltip:AddLine(text("mgShowNPC"))
        local first = addon.npcNav.best(row.places)
        if first then
            local name, place = addon.npcNav.describe(first)
            GameTooltip:AddLine(name .. " – " .. place, 1, 1, 1, true)
        end
    end)
    row.auction = iconButton(row, SEARCH, function() addon.SearchAuction(row.data.itemID) end, function()
        if addon.CanSearchAuction() then
            GameTooltip:AddLine(text("tabSearch"):format(math.max(1, row.data.missing)))
        else
            GameTooltip:AddLine(text("mgNeedAH"), 1, 0.82, 0.5, true)
        end
    end)
    row.take = iconButton(row, BOX, function() addon.bankTake.start({ [row.data.itemID] = row.takeAmount }) end,
        function()
            GameTooltip:AddLine(text(addon.bankTake.running() and "bankTakeRunning" or "bankTakeOne")
                :format(row.takeAmount))
        end)
    -- crafting the material itself: the secure launcher of the list, as a small icon
    row.make = CreateFrame("Frame", nil, row)
    row.make:SetSize(20, 20)
    row.make.craft = addon.craftControls.launcher(row.make, 20)
    row.make.craft:SetPoint("CENTER")
    row.make.craft:SetText("")
    local hammer = row.make.craft:CreateTexture(nil, "OVERLAY")
    hammer:SetSize(14, 14)
    hammer:SetPoint("CENTER")
    hammer:SetTexture(HAMMER)
    row.make.craft:HookScript("OnEnter", function()
        if not row.offer then return end
        GameTooltip:AddLine(addon.GetText().planCraft:format(row.offer.output))
        if row.alternativeText then
            GameTooltip:AddLine(addon.GetText().craftAlternative)
            GameTooltip:AddLine(row.alternativeText, 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    return row
end

local function updateMaterial(row, data, ctx, width)
    row.data = data
    local right, cost, nameWidth = tabs.layout(width)
    row.icon:SetTexture(itemIcon(data.itemID))
    row.name:ClearAllPoints()
    row.name:SetPoint("LEFT", ITEM_ICON + 4, 0)
    row.name:SetWidth(nameWidth)
    -- planned crafts of the list will make (a part of) it
    local own = data.produced > 0 and ("  |T" .. HAMMER .. ":12|t") or ""
    row.name:SetText(itemName(data.itemID) .. own)
    local color = qualityColor(data.itemID)
    if color then row.name:SetTextColor(color.r, color.g, color.b) else row.name:SetTextColor(1, 1, 1) end
    local function column(value, key, size, words)
        value:ClearAllPoints()
        value:SetPoint("RIGHT", row, "RIGHT", -right[key], 0)
        value:SetWidth(math.max(1, size))
        value:SetShown(size > 0)
        value:SetText(words)
    end
    local W = tabs.widths
    column(row.need, "need", W.need, tostring(data.total))
    column(row.bags, "bags", W.bags, tostring(data.bags))
    column(row.bank, "bank", W.bank, data.bank > 0 and colored(data.missing > 0 and "ffd24d" or "ffffff", data.bank)
        or colored("808080", "0"))
    column(row.missing, "missing", W.missing, data.missing > 0 and colored("ff6a55", data.missing) or CHECK)
    local copper, source, info = tabs.cost(data.itemID, math.max(0, data.missing - data.bank))
    row.source, row.sourceInfo = source, info
    column(row.cost, "cost", cost, tabs.costText(data, copper))

    -- actions, from the right
    row.remove:SetShown(true)
    enable(row.remove, not data.route)
    row.takeAmount = math.min(data.missing, ctx.banked[data.itemID] or 0)
    row.places = addon.npcNav.vendors(data.itemID)
    local offer, alternative = ctx.offers[data.itemID], ctx.alternatives[data.itemID]
    row.offer, row.alternativeText = offer, alternative
    local x = 20
    local function place(control, shown)
        control:SetShown(shown)
        if not shown then return end
        control:ClearAllPoints()
        control:SetPoint("RIGHT", row, "RIGHT", -x, 0)
        x = x + 22
    end
    place(row.auction, data.missing > 0)
    enable(row.auction, addon.CanSearchAuction())
    place(row.vendor, data.missing > 0 and #row.places > 0)
    place(row.take, row.takeAmount > 0)
    enable(row.take, not addon.bankTake.running())
    place(row.make, offer ~= nil)
    addon.craftControls.bind(row.make, offer and offer.recipeID, offer and { goal = offer.crafts },
        offer and offer.crafts)
end

local function recipeRow(content)
    local row = CreateFrame("Frame", nil, content)
    row:SetHeight(RECIPE_HEIGHT)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
        local data = self.data
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if data.itemID then GameTooltip:SetHyperlink("item:" .. data.itemID)
        else GameTooltip:SetHyperlink("spell:" .. data.recipeID) end
        if data.kind == "quest" or data.kind == "drop" then
            for _, line in ipairs(addon.guide.originLines(data.recipeID) or {}) do
                GameTooltip:AddLine(type(line) == "table" and line[1] or line, 0.9, 0.86, 0.78, true)
            end
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", hideTip)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(30, 30)
    row.icon:SetPoint("LEFT")
    row.name = label(row, "GameFontHighlight")
    row.name:SetPoint("TOPLEFT", 38, -6)
    row.name:SetPoint("TOPRIGHT", -150, -6)
    row.info = label(row, "GameFontHighlightSmall")
    row.info:SetPoint("TOPLEFT", 38, -22)
    row.info:SetPoint("TOPRIGHT", -150, -22)
    row.divider = row:CreateTexture(nil, "ARTWORK")
    row.divider:SetColorTexture(0.57, 0.41, 0.24, 0.4)
    row.divider:SetHeight(1)
    row.divider:SetPoint("BOTTOMLEFT")
    row.divider:SetPoint("BOTTOMRIGHT")
    row.action = addon.ui.button(row, {})
    row.action:SetSize(140, 21)
    row.action:SetPoint("RIGHT", -2, 0)
    row.action:SetMotionScriptsWhileDisabled(true)
    row.action:SetScript("OnClick", function() if row.run then row.run() end end)
    row.action:SetScript("OnEnter", function(self)
        if not row.hint then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(row.hint, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row.action:SetScript("OnLeave", hideTip)
    row.use = CreateFrame("Button", nil, row, "UIPanelButtonTemplate,SecureActionButtonTemplate")
    row.use:SetSize(140, 21)
    row.use:SetPoint("RIGHT", -2, 0)
    row.use:RegisterForClicks("LeftButtonUp")
    row.use:SetAttribute("useOnKeyDown", false)
    addon.RegisterSecureControl(row.use)
    return row
end

local STATUS = { learned = "7aed75", present = "7aed75", missing = "ff6a55", unconfirmed = "ffbf61" }
local SOURCE = { ah = "ah", vendor = "vendor", trainer = "trainer", quest = "quest", drop = "drop",
    auto = "auto" }

local function updateRecipe(row, data)
    row.data = data
    local name = addon.guide.recipeName(data.recipeID)
    row.icon:SetTexture(data.itemID and itemIcon(data.itemID) or C_Spell.GetSpellTexture(data.recipeID) or QUESTION)
    row.name:SetText(name)
    local color = data.itemID and qualityColor(data.itemID)
    if color then row.name:SetTextColor(color.r, color.g, color.b) else row.name:SetTextColor(1, 0.82, 0) end
    local parts = { colored(STATUS[data.status], text("tabStatus_" .. data.status)) }
    if data.skill then parts[#parts + 1] = text("colRequiredSkill"):format(data.skill) end
    local source = text("gdAcq_" .. (SOURCE[data.kind] or "unknown"))
    local first = addon.npcNav.best(data.places)
    if first then source = source .. ": " .. addon.npcNav.name(first) end
    parts[#parts + 1] = source
    if data.cost then parts[#parts + 1] = money(data.cost) end
    row.info:SetText(table.concat(parts, "  ·  "))

    row.run, row.hint = nil, nil
    local use = data.status == "present" and data.itemID
    row.use:SetShown(use and true or false)
    if use then
        row.use:SetAttribute("type", "item")
        row.use:SetAttribute("item", "item:" .. data.itemID)
        row.use:SetText(text("mgUseRecipe"))
    end
    local key, on
    if data.status == "learned" or use then key = nil
    elseif data.kind == "ah" then
        key, on = "mgSearchAH", addon.CanSearchAuction() and data.itemID ~= nil
        if not on then row.hint = text("mgNeedAH") end
        row.run = function() addon.SearchAuction(data.itemID) end
    elseif first then
        key, on = "mgShowNPC", true
        row.run = function()
            addon.npcNav.show(data.places, "list", addon.mini.shown() and addon.mini.frame() or nil, true)
        end
    elseif addon.ShowRecipeInCollection then
        key, on = "mgCollection", true
        row.run = function() addon.ShowRecipeInCollection(data.recipeID, data.professionID) end
    end
    row.action:SetShown(key ~= nil)
    if key then
        row.action:SetText(text(key))
        row.action:SetEnabled(on and true or false)
    end
end

-- Category heading of a profession: the shared ui.categoryHeading (native bar, icon, gold name, collapse sign).
local function heading(window, content, refresh)
    return addon.ui.categoryHeading(content, function(self)
        window.collapsed[self.professionID] = not window.collapsed[self.professionID]
        refresh()
    end)
end

local function setHeading(control, professionID, name, collapsed)
    control.professionID = professionID
    local icons = addon.collection and addon.collection.professionIcons
    local file = icons and icons[professionID]
    addon.ui.setCategoryHeading(control, name, collapsed, "Interface\\Icons\\" .. (file or "INV_Misc_QuestionMark"))
end

-- A row that contains a secure control is protected, and the client refuses to anchor a protected frame to an
-- unprotected one ("Action[SetPoint] failed because[Cannot anchor protected frames to regions]", PlanTabs.stack, which
-- aborted the whole list after its first heading). While a row is filled and anchored its secure controls are
-- detached, so the row is an ordinary frame; they are attached again afterwards (best effort: a control the client
-- still refuses stays parked and the row stays visible).
local function guarded(row, work)
    local controls = {}
    -- explicit appends: a table constructor with a nil first entry would end ipairs at once
    if row.make and row.make.craft then controls[#controls + 1] = row.make.craft end
    if row.craft then controls[#controls + 1] = row.craft end
    if row.toRecipe then controls[#controls + 1] = row.toRecipe end
    if row.use then controls[#controls + 1] = row.use end
    for _, control in ipairs(controls) do
        if addon.DetachSecure then addon.DetachSecure(control) end
    end
    local ok, result = pcall(work)
    -- every control, not only the ones detached here: one an earlier attach was refused for is tried again
    for _, control in ipairs(controls) do addon.AttachSecure(control) end
    if not ok then error(result, 0) end
    return result
end

local function pooled(pool, index, create)
    local row = pool[index]
    if not row then
        row = create()
        pool[index] = row
    end
    return row
end

local function stack(row, content, y)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
    row:SetPoint("TOPRIGHT", content, "TOPRIGHT", -4, -y)
    row:Show()
end

-- ctx: sections (GetShoppingLines), banked, refresh, createJobRow(parent), updateJobRow(row, job)
function tabs.Render(window, ctx)
    if not window.tabButtons then tabs.Build(window, ctx.refresh) end
    local content = window.content
    window.pools = window.pools or { materials = {}, jobs = {}, headings = {}, recipes = {} }
    local pools, selected = window.pools, tabs.selected()
    local width = content:GetWidth()
    window.tabStrip.Update(selected)
    local used = { materials = 0, jobs = 0, headings = 0, recipes = 0 }
    local y, empty, summary = 0, nil
    columnTitles(window, width, selected, TITLES[selected])

    if selected == "materials" then
        local rows = ForeverCraftShopping and addon.GetMaterialRows(ForeverCraftShopping) or {}
        ctx.offers, ctx.alternatives = {}, {}
        for _, section in ipairs(ctx.sections or {}) do
            for i, itemID in ipairs(section.itemIDs or {}) do
                ctx.offers[itemID] = ctx.offers[itemID] or section.intermediateCrafts and section.intermediateCrafts[i]
                ctx.alternatives[itemID] = ctx.alternatives[itemID] or section.alternatives and section.alternatives[i]
            end
        end
        local value, missing, unpriced = tabs.totals(rows)
        summary = text("tabSummary"):format(money(value), missing)
        if unpriced > 0 then summary = summary .. "  ·  " .. text("tabUnpriced"):format(unpriced) end
        for _, data in ipairs(rows) do
            used.materials = used.materials + 1
            local row = pooled(pools.materials, used.materials,
                function() return materialRow(content, ctx.refresh) end)
            guarded(row, function()
                updateMaterial(row, data, ctx, width)
                stack(row, content, y)
            end)
            y = y + MATERIAL_HEIGHT
        end
        if #rows == 0 then empty = text("tabNoMaterials") end
    elseif selected == "crafts" then
        local groups, order, open = {}, {}, 0
        for _, job in ipairs(addon.GetPlanRows(ForeverCraftShopping or {})) do
            if not job.finished and not job.entry.buyOnly then
                local id = job.entry.professionID or 0
                if not groups[id] then
                    groups[id], order[#order + 1] = {}, id
                end
                job.quantity = job.entry.target and job.entry.target - job.entry.done
                    or addon.GetLegacyPlanQuantity(job.id, job.entry)
                open = open + (job.quantity or 0)
                table.insert(groups[id], job)
            end
        end
        table.sort(order)
        local total = 0
        for _, id in ipairs(order) do
            local jobs = groups[id]
            total = total + #jobs
            used.headings = used.headings + 1
            local title = pooled(pools.headings, used.headings,
                function() return heading(window, content, ctx.refresh) end)
            local collapsed = window.collapsed[id] == true
            setHeading(title, id, addon.GetPlanProfessionName(jobs[1].entry) or addon.GetText().unknownProfession,
                collapsed)
            stack(title, content, y)
            y = y + addon.ui.CATEGORY_HEIGHT + 4
            for _, job in ipairs(collapsed and {} or jobs) do
                used.jobs = used.jobs + 1
                local row = pooled(pools.jobs, used.jobs, function() return ctx.createJobRow(content) end)
                local height = guarded(row, function()
                    stack(row, content, y)
                    return ctx.updateJobRow(row, job, tabs.jobKind(job))
                end)
                y = y + height + 2
            end
        end
        summary = tabs.craftSummary(total, open)
        if total == 0 then empty = text("tabNoCrafts") end
    else
        local rows, open = tabs.recipes(), 0
        for _, data in ipairs(rows) do
            if data.status ~= "learned" then open = open + 1 end
            used.recipes = used.recipes + 1
            local row = pooled(pools.recipes, used.recipes, function() return recipeRow(content) end)
            guarded(row, function()
                updateRecipe(row, data)
                stack(row, content, y)
            end)
            y = y + RECIPE_HEIGHT
        end
        summary = text("tabRecipeSummary"):format(open)
        if #rows == 0 then empty = text("tabNoRecipes") end
    end

    for kind, pool in pairs(pools) do
        for index = used[kind] + 1, #pool do pool[index]:Hide() end
    end
    window.summary:SetText(summary)
    if ForeverCraftShopping and next(ForeverCraftShopping) == nil and selected ~= "recipes" then
        empty = addon.GetText().emptyPlan or addon.strings.enUS.emptyPlan
    end
    window.empty:SetText(empty or "")
    window.empty:SetShown(empty ~= nil)
    content:SetHeight(math.max(1, y))
    if window.motif and window.inset then
        local height = window.inset:GetHeight() or 0
        local occupied = 66 + y + (empty and (window.empty:GetStringHeight() or 0) + 8 or 0)
        window.motif.Layout(window.inset:GetWidth(), height, { free = height - occupied - 8 })
    end
end

-- recipes become learned, items arrive: the open list follows
if CreateFrame then
    local events = CreateFrame("Frame")
    local queued
    for _, event in ipairs({ "NEW_RECIPE_LEARNED", "SKILL_LINES_CHANGED", "AUCTION_HOUSE_SHOW",
        "AUCTION_HOUSE_CLOSED" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function()
        if queued then return end
        queued = true
        C_Timer.After(0.8, function()
            queued = false
            if addon.RefreshPlanViews then addon.RefreshPlanViews() end
        end)
    end)
end
