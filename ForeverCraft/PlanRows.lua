-- One planned craft in the shopping and farming list: icon with quality border, name,
-- required level, progress and what the bags allow. The plan itself (Materials.lua) and the
-- controls of the row (Core.lua) stay where they are; this file only shows an entry.
local _, addon = ...
local planRows = {}
addon.planRows = planRows

local ICON, LEFT, CONTROLS, MIN_HEIGHT = 32, 40, 196, 50
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local BORDER = "Interface\\Common\\WhiteIconFrame"

-- item and spell IDs whose data is still on its way
local waiting = {}

local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end

local function positive(value)
    return type(value) == "number" and value > 0 and value or nil
end

-- The item a planned recipe creates: saved with the entry, else from the client and the
-- recipe data (ForeverData through the recipe book). Enchantments have none.
function planRows.Output(recipeID, entry)
    local output = positive(entry and entry.output)
    if output then return output end
    local record = addon.recipeBook and addon.recipeBook.get(recipeID)
    if record and positive(record.outputItemID) then return record.outputItemID end
    local data = addon.RecipeMaterials and addon.RecipeMaterials(recipeID)
    return data and positive(data.output) or nil
end

-- -> { itemID, name, icon, color, level } of a row; color and level only when known.
function planRows.Facts(job)
    local recipeID = job.id
    local itemID = planRows.Output(recipeID, job.entry)
    local recipeName = job.name
    if recipeName == "#" .. recipeID then
        recipeName = nil
        waiting[recipeID] = true
        if C_Spell and C_Spell.RequestLoadSpellData then C_Spell.RequestLoadSpellData(recipeID) end
    end
    local spellIcon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(recipeID)
    if not itemID then
        return { name = recipeName or text("ahLoading"), icon = spellIcon or QUESTION }
    end
    local facts = { itemID = itemID }
    local getInfo = C_Item and C_Item.GetItemInfo
    local name, quality, level, _
    if getInfo then name, _, quality, _, level = getInfo(itemID) end
    if name then
        waiting[itemID] = nil
    else
        waiting[itemID] = true
        if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
        local stored = addon.recipeBook and addon.recipeBook.itemInfo(itemID)
        if stored then name, quality = stored.name, stored.quality end
    end
    facts.name = name or recipeName or text("ahLoading")
    local instant = C_Item and C_Item.GetItemInfoInstant
    local equipLoc, icon
    if instant then _, _, _, equipLoc, icon = instant(itemID) end
    facts.icon = icon or spellIcon or QUESTION
    facts.color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality] or nil
    -- a requirement of 0 is none; only equipment shows one
    if addon.gear and addon.gear.IsGear(equipLoc) then facts.level = positive(level) end
    return facts
end

local function tooltip(self)
    if not (self.itemID or self.id) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.itemID then GameTooltip:SetHyperlink("item:" .. self.itemID)
    elseif GameTooltip.SetSpellByID then GameTooltip:SetSpellByID(self.id) end
    GameTooltip:Show()
end

local function line(row, font)
    local label = row:CreateFontString(nil, "OVERLAY", font)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(true)
    return label
end

-- Adds the shown parts to a row frame; called once per pooled row.
function planRows.Attach(row)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ICON, ICON)
    row.icon:SetPoint("TOPLEFT", 0, -6)
    row.border = row:CreateTexture(nil, "OVERLAY")
    row.border:SetTexture(BORDER)
    row.border:SetAllPoints(row.icon)
    row.name = line(row, "GameFontHighlight")
    if row.name.SetMaxLines then row.name:SetMaxLines(2) end
    row.info = line(row, "GameFontHighlightSmall")
    row.divider = row:CreateTexture(nil, "ARTWORK")
    row.divider:SetColorTexture(0.57, 0.41, 0.24, 0.4)
    row.divider:SetHeight(1)
    row.divider:SetPoint("BOTTOMLEFT", 0, 0)
    row.divider:SetPoint("BOTTOMRIGHT", 0, 0)
    row:EnableMouse(true)
    row:SetScript("OnEnter", tooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function place(row, label, y, reserve)
    label:ClearAllPoints()
    label:SetPoint("TOPLEFT", row, "TOPLEFT", LEFT, -y)
    label:SetPoint("TOPRIGHT", row, "TOPRIGHT", -reserve, -y)
end

local function heightOf(label)
    local height = label.GetStringHeight and label:GetStringHeight() or 0
    return math.max(12, height or 0)
end

local function colored(code, value) return "|cff" .. code .. value .. "|r" end

-- Fills every part (rows are reused) and returns the height the row needs: the name and one
-- line of figures, beside them the controls.
-- notes: further remarks behind the figures (kind of order, running order, recipe to learn)
function planRows.Update(row, job, notes)
    local facts = planRows.Facts(job)
    row.id, row.itemID = job.id, facts.itemID
    row.icon:SetTexture(facts.icon)
    local color = facts.color
    row.border:SetShown(color ~= nil)
    if color then
        row.border:SetVertexColor(color.r, color.g, color.b)
        row.name:SetTextColor(color.r, color.g, color.b)
    elseif facts.itemID then
        row.name:SetTextColor(1, 1, 1)
    else
        row.name:SetTextColor(1, 0.82, 0)
    end
    row.name:SetText(facts.name)
    place(row, row.name, 7, CONTROLS)

    local entry, parts = job.entry, {}
    if facts.level then
        local own = UnitLevel and UnitLevel("player")
        local value = text("planLevel"):format(facts.level)
        parts[1] = own and own > 0 and facts.level > own and colored("ff2121", value) or value
    end
    if entry.target then
        parts[#parts + 1] = text("planProduced"):format(entry.done or 0, entry.target)
    else
        parts[#parts + 1] = text("planLegacy")
    end
    if job.quantity then parts[#parts + 1] = text("craftOpenCount"):format(job.quantity) end
    local craftable = job.craftable
    if craftable then
        local status = text("craftCraftableEstimate"):format(craftable)
        if (job.craftableWithBank or 0) > craftable then
            status = status .. " " .. text("craftCraftableBank"):format(job.craftableWithBank - craftable)
        end
        parts[#parts + 1] = colored(craftable > 0 and "7aed75" or "ffbf61", status)
    end
    for _, note in ipairs(notes or {}) do parts[#parts + 1] = note end
    row.info:SetText(table.concat(parts, "  ·  "))
    row.info:SetTextColor(0.9, 0.86, 0.78)
    local y = math.max(24, 7 + heightOf(row.name) + 3)
    place(row, row.info, y, CONTROLS)

    local height = math.max(MIN_HEIGHT, y + heightOf(row.info) + 6)
    row:SetHeight(height)
    return height
end

-- Set by the window that shows the rows; called once after awaited data arrived.
planRows.onData = nil

local queued
function planRows.Arrived(id)
    if not id or not waiting[id] then return end
    waiting[id] = nil
    if queued or not planRows.onData then return end
    queued = true
    C_Timer.After(0.1, function()
        queued = false
        planRows.onData()
    end)
end

if CreateFrame then
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED", "SPELL_DATA_LOAD_RESULT" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, _, id) planRows.Arrived(id) end)
end
