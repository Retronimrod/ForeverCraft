-- Tests for the equipment rows of the recipe list (0.1.160): arrow, name width, quality
-- colour and required level. Rows behave like Blizzard's ProfessionsRecipeListRecipeMixin
-- as far as these tests need it; everything else of the window is a stand-in.
-- Usage: lua tools/test_gearlist.lua   (from the repository root)
local fails = 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

local function frame()
    local f = {}
    return setmetatable(f, { __index = function(_, key)
        if key:match("^Create") then return function() return frame() end end
        if key == "GetWidth" or key == "GetHeight" or key == "GetFrameLevel" then return function() return 200 end end
        if key == "GetNumPoints" then return function() return 0 end end
        if key == "IsVisible" or key == "IsShown" then return function() return true end end
        if key == "ScrollBar" or key == "SearchBox" or key == "FilterDropdown" or key == "FilterButton" or key == "Background" then return nil end
        if key:match("^[A-Z]") then return function() end end
    end })
end
local function text()
    local f = { shown = true, value = "", width = 0 }
    function f:SetText(v) self.value = tostring(v) end
    function f:GetText() return self.value end
    function f:SetWidth(v) self.width = v end
    function f:GetStringWidth() return self.width end
    -- seven pixels a character, thirteen for the inline arrow
    function f:GetUnboundedStringWidth()
        local plain, arrows = self.value:gsub("|T.-|t ", "")
        return #plain * 7 + arrows * 13
    end
    function f:SetVertexColor(r, g, b) self.color = r .. "/" .. g .. "/" .. b end
    function f:SetTextColor(r, g, b) self.color = r .. "/" .. g .. "/" .. b end
    function f:SetShown(v) self.shown = v and true or false end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:IsShown() return self.shown end
    function f:SetJustifyH() end
    function f:SetPoint() end
    return f
end

local items = {
    [1] = { "Aschenstoffrobe", 2, 54, "INVTYPE_ROBE" },
    [2] = { "Traumzwirnweste", 3, 0, "INVTYPE_CHEST" },
    [3] = { "Wollstoffballen", 1, 0, "" },
    [4] = { "Rote Magiestoffweste", 4, 20, "INVTYPE_CHEST" },
}
local loaded, requested = {}, {}
C_Item = {
    GetItemInfo = function(id)
        if not loaded[id] then return nil end
        local item = items[id]
        return item[1], nil, item[2], 99, item[3]
    end,
    GetItemInfoInstant = function(id) return id, "", "", items[id][4] end,
    RequestLoadItemDataByID = function(id) requested[id] = true end,
}
ITEM_QUALITY_COLORS = { [1] = { r = 1, g = 1, b = 1 }, [2] = { r = 0, g = 1, b = 0 },
    [3] = { r = 0, g = 0, b = 1 }, [4] = { r = 1, g = 0, b = 1 } }
RED_FONT_COLOR, HIGHLIGHT_FONT_COLOR = { r = 1, g = 0.1, b = 0.1 }, { r = 1, g = 1, b = 1 }
UnitLevel = function() return 30 end
C_Timer = { After = function() end }
CreateFrame = function() return frame() end
GameTooltip = frame()
function hooksecurefunc(object, name, hook)
    local original = object[name]
    object[name] = function(...) original(...); hook(...) end
end
local initialized
ScrollUtil = { AddInitializedFrameCallback = function(_, fn) initialized = fn end }

local upgrades = { [1] = true }
local addon = { strings = { enUS = {} }, GetText = function() return {} end }
addon.gear = {
    ARROW = "arrow",
    RecipeOutput = function(recipeID) return recipeID end,
    IsGear = function(loc) return loc == "INVTYPE_ROBE" or loc == "INVTYPE_CHEST" end,
    IsUpgrade = function(recipe) return upgrades[recipe.recipeID] == true end,
}
assert(loadfile("ForeverCraft/GearUI.lua"))("ForeverCraft", addon)
local list = frame()
list.ScrollBox = frame()
addon.AttachGearUpgrades(frame(), frame(), list, nil)

local function row(width)
    local r = { Label = text(), Count = text(), SkillUps = { GetWidth = function() return 26 end }, width = width }
    r.Count.shown = false
    function r:GetWidth() return self.width end
    function r:GetElementData() return self.node end
    function r:CreateFontString() self.level = text(); return self.level end
    function r:SetLabelFontColors() self.Label:SetVertexColor(9, 9, 9) end
    function r:SetCraftableCount() end
    function r:HookScript(_, fn) self.resized = fn end
    function r:Init(node)
        self.node = node
        local info = node:GetData().recipeInfo
        self.Label:SetText(info.name)
        self:SetLabelFontColors()
        self.Label:SetWidth(math.min(self.width - 36, self.Label:GetUnboundedStringWidth()))
    end
    return r
end
local function node(id) return { GetData = function() return { recipeInfo = { recipeID = id, name = items[id][1] } } end } end
local function show(r, id) r:Init(node(id)); initialized(r, r.node) end

loaded = { true, true, true }
local r = row(300)
show(r, 1)
check("arrow kept in front", r.Label.value:find("|Tarrow", 1, true), 1)
check("name as wide as its text", r.Label.width, #"Aschenstoffrobe" * 7 + 13 + 1)
check("quality colour of the client", r.Label.color, "0/1/0")
check("required level, not the item level", r.level.value, "54")
check("level above the character is red", r.level.color, "1/0.1/0.1")
r:SetLabelFontColors()
check("colour stays after hovering", r.Label.color, "0/1/0")
r.width = 120; r.resized(r)
check("shortened only without room", r.Label.width, 120 - 21 - 28 - 20 - 4)
r.width = 400; r.resized(r)
check("whole name again when wider", r.Label.width, #"Aschenstoffrobe" * 7 + 13 + 1)
show(r, 2)
check("blue item", r.Label.color, "0/0/1")
check("no requirement: no invented level", r.level.shown, false)
show(r, 3)
check("no equipment: Blizzard's colour", r.Label.color, "9/9/9")
check("no equipment: no level", r.level.shown, false)
show(r, 4)
check("unknown item: no level", r.level.shown, false)
check("unknown item: requested", requested[4], true)
check("the answer is waited for", addon.gearUI.Waiting(4), true)
loaded[4] = true; initialized(r, r.node)
check("level once the item is known", r.level.value, "20")
check("level within reach is neutral", r.level.color, "1/1/1")
ForeverCraftDB = { gearArrows = false }
show(r, 1)
check("arrows off: facts stay", r.Label.value .. " " .. r.level.value, "Aschenstoffrobe 54")

-- The settings rows of the equipment page (dropdowns, weighting + editor buttons) are laid out by the form engine; their
-- heights, overlaps and widths are checked for every page in tools/test_layout.lua.

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("\nALL OK")
