-- Navigation rail (0.1.177): groups, separators, fit at every height, status badges and their tooltips.
local failures = 0
local function check(name, ok, detail)
    if ok then print("ok   " .. name) else failures = failures + 1; print("FAIL " .. name .. (detail and (": " .. tostring(detail)) or "")) end
end

local combat = false
local function frame(parent, width, height)
    local f = { parent = parent, points = {}, shown = true, w = width or 0, h = height or 0, scale = 1, level = 5, kids = {} }
    function f:Hide() self.shown = false end
    function f:Show() self.shown = true end
    function f:SetShown(v) self.shown = v and true or false end
    function f:IsShown() return self.shown end
    function f:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
    function f:RegisterEvent() end
    function f:SetScript(name, fn) self[name] = fn end
    function f:HookScript(name, fn) self[name] = fn end
    function f:GetParent() return self.parent end
    function f:ClearAllPoints() self.points = {} end
    function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function f:SetSize(w, h) self.w, self.h = w, h end
    function f:SetWidth(w) self.w = w end
    function f:SetHeight(h) self.h = h end
    function f:GetWidth() return self.w end
    function f:GetHeight() return self.h end
    function f:SetScale(s) self.scale = s end
    function f:GetScale() return self.scale end
    function f:GetFrameLevel() return self.level end
    function f:SetFrameLevel(v) self.level = v end
    function f:SetBackdrop() end
    function f:SetBackdropColor() end
    function f:SetBackdropBorderColor() end
    function f:SetColorTexture() end
    function f:SetTexture(v) self.texture = v end
    function f:SetText(v) self.text = v end
    function f:SetAllPoints() end
    function f:SetClampRectInsets(...) self.insets = { ... } end
    function f:CreateTexture() return frame(self) end
    function f:CreateFontString() return frame(self) end
    return f
end
_G.UIParent = frame(nil, 1920, 1080)
_G.CreateFrame = function(_, _, parent) return frame(parent) end
_G.InCombatLockdown = function() return combat end
local tooltip = { lines = {} }
_G.GameTooltip = { SetOwner = function() tooltip.lines = {} end, SetText = function(_, t) tooltip.title = t end,
    AddLine = function(_, line) tooltip.lines[#tooltip.lines + 1] = line end, Show = function() end, Hide = function() end }
_G.C_Timer = { After = function(_, fn) fn() end }
_G.ForeverCraftShopping = {}
_G.unpack = unpack

local addon = { strings = { enUS = {}, deDE = {} } }
addon.GetText = function() return addon.strings.deDE end
addon.strings.enUS.dummy = "x"
assert(loadfile("ForeverCraft/UIKit.lua"))("ForeverCraft", addon)

-- tabs as Blizzard's side tabs: 50 x 50 at scale 1
local function tab() return frame(nil, 50, 50) end
local function tabs(n) local list = {} for i = 1, n do list[i] = tab() end return list end
local function topOf(t) return -t.points[1][5] * t.scale end
local function height() return 50 end

local root = frame(UIParent, 900, 700)
local overview, guide, tool1, tool2, bank, finance = tab(), tab(), tab(), tab(), tab(), tab()
local professions = tabs(5)
table.maxn = table.maxn or function(t) local n = 0 for k in pairs(t) do if type(k) == "number" and k > n then n = k end end return n end
local rail = addon.ui.layoutRail(root, { { overview, guide }, professions, { tool1, tool2 }, { bank, finance } })
check("rail: created", rail ~= nil and root.ForeverCraftRail == rail)

local order = { overview, guide, professions[1], professions[2], professions[3], professions[4], professions[5],
    tool1, tool2, bank, finance }
local function ordered(list)
    for i = 2, #list do
        if not (topOf(list[i]) > topOf(list[i - 1])) then return false, i end
    end
    return true
end
check("rail: groups keep their order top down", ordered(order))
check("rail: icon is about 36", math.abs(overview:GetHeight() * overview.scale - 36) < 1.5, overview.scale)
local function gap(a, b) return topOf(b) - topOf(a) - a:GetHeight() * a.scale end
check("rail: tab gap inside a group 4", math.abs(gap(professions[1], professions[2]) - 4) < 0.6, gap(professions[1], professions[2]))
check("rail: group gap 16, clearly more than the tab gap", math.abs(gap(guide, professions[1]) - 16) < 1.5, gap(guide, professions[1]))
check("rail: one separator between every two groups", #rail.separators == 3 and rail.separators[3].shown)
check("rail: the rail covers all tabs", rail.h >= topOf(finance) + 36, rail.h)

-- empty groups (no learned profession) leave no double line
local bare = frame(UIParent, 900, 700)
local rail2 = addon.ui.layoutRail(bare, { { tab(), tab() }, {}, { tab() }, { tab(), tab() } })
local lines = 0
for _, line in ipairs(rail2.separators) do if line.shown then lines = lines + 1 end end
check("rail: an empty group adds no separator", lines == 2, lines)

-- a hidden tool tab leaves a hole in its group: the shopping tab must still be placed
local holeRoot = frame(UIParent, 900, 700)
local shopTab = tab()
addon.ui.layoutRail(holeRoot, { { tab() }, {}, { nil, shopTab }, { tab() } })
check("rail: a nil in a group does not drop the tabs after it", #shopTab.points == 1)

-- every height and a large group: all tabs fit inside the rail, none overlaps
local ok = true
for _, h in ipairs({ 300, 400, 500, 600, 800, 1200 }) do
    local r = frame(UIParent, 900, h)
    local list = tabs(14)
    local built = addon.ui.layoutRail(r, { { list[1], list[2] }, { list[3], list[4], list[5], list[6], list[7], list[8], list[9] },
        { list[10], list[11] }, { list[12], list[13], list[14] } })
    local fine = ordered(list)
    for i = 2, #list do
        if gap(list[i - 1], list[i]) < 0 then fine = false end
    end
    local last = list[#list]
    fine = fine and topOf(last) + last:GetHeight() * last.scale <= built.h + 0.01
    if not fine then ok = false; print("   height", h) end
end
check("rail: 14 tabs fit and never overlap from 300 to 1200 high", ok)
local small, big = frame(UIParent, 900, 400), frame(UIParent, 900, 900)
local a, b = tabs(14), tabs(14)
addon.ui.layoutRail(small, { a })
addon.ui.layoutRail(big, { b })
check("rail: the icon shrinks only when the window is low", a[1].scale < b[1].scale and math.abs(b[1].scale * 50 - 36) < 1.5)

-- status ----------------------------------------------------------------------------------------------------------
local STRINGS = addon.strings
addon.nav = { professionName = function(id) return id == 197 and "Schneiderei" or "Alchemie" end }
local routes = {}
addon.tracker = { db = function() return routes end, onChange = function(fn) addon.trackerChanged = fn end,
    evaluate = function(route) return { skill = route.skill, cap = 300, finished = route.finished } end }
addon.disenchant = { queue = {} }
addon.disenchantControl = { onChange = function() end }
assert(loadfile("ForeverCraft/Rail.lua"))("ForeverCraft", addon)
local R = addon.rail
addon.guideTab, addon.shoppingTab, addon.disenchantTab = frame(root), frame(root), frame(root)

R.apply()
check("badges: nothing without data", not addon.guideTab.railBadge.shown and not addon.shoppingTab.railBadge.shown
    and not addon.disenchantTab.railBadge.shown)
check("badges: no tooltip lines without data", #R.status("guide") == 0 and #R.status("shopping") == 0 and #R.status("disenchant") == 0)

routes[197] = { state = "active", skill = 120, result = { reachableSkill = 225, steps = {} } }
R.apply()
check("guide: a running route shows the play icon", addon.guideTab.railBadge.shown
    and addon.guideTab.railBadge.icon.texture:find("Play", 1, true) ~= nil)
local lines2 = R.status("guide")
check("guide: tooltip names state, profession, skill and target", lines2[1] == STRINGS.deDE.railGuideActive
    and lines2[2] == "Schneiderei: Skill 120, Ziel 225", lines2[2])
routes[197].state = "paused"
R.apply()
check("guide: a paused route shows the pause icon", addon.guideTab.railBadge.icon.texture:find("Pause", 1, true) ~= nil)
routes[171] = { state = "active", skill = 10, result = { steps = { { newCap = 75 } } } }
check("guide: a running route wins over a paused one", select(1, R.guide()) == "active" and select(2, R.guide()) == 171)
check("guide: the target falls back to the last step", R.status("guide")[2] == "Alchemie: Skill 10, Ziel 75", R.status("guide")[2])
routes[171].finished = true
routes[197].finished = true
R.apply()
check("guide: finished routes show nothing", not addon.guideTab.railBadge.shown)
routes[171], routes[197] = nil, nil

addon.disenchant.queue = { {}, {}, {} }
R.apply()
check("disenchant: counter of the queue", addon.disenchantTab.railBadge.count.text == "3" and addon.disenchantTab.railBadge.shown)
check("disenchant: tooltip", R.status("disenchant")[1] == STRINGS.deDE.railQueue:format(3))
addon.disenchant.queue = {}
R.apply()
check("disenchant: zero is not shown", not addon.disenchantTab.railBadge.shown)

addon.GetShoppingLines = function() return {}, { { itemIDs = { 1, 2, 3 } }, { itemIDs = { 3, 4 } } } end
R.apply()
check("shopping: distinct material positions", addon.shoppingTab.railBadge.count.text == "4", addon.shoppingTab.railBadge.count.text)
check("shopping: tooltip", R.status("shopping")[1] == STRINGS.deDE.railShopping:format(4))
addon.GetShoppingLines = function() return {}, {} end
R.apply()
check("shopping: an empty list shows nothing", not addon.shoppingTab.railBadge.shown)

-- the tooltip carries the status line
addon.ui.navTooltip(frame(), "Titel", "Beschreibung", nil, nil, { "Zeile eins", "Zeile zwei" })
check("tooltip: status lines follow the description", tooltip.lines[1] == "Beschreibung" and tooltip.lines[3] == "Zeile zwei")

-- texts in every language
local missing = {}
for _, key in ipairs({ "railGuideActive", "railGuidePaused", "railGuideLine", "railShopping", "railQueue" }) do
    for _, locale in ipairs({ "enUS", "deDE", "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW", "itIT", "zhCN" }) do
        if not rawget(STRINGS[locale], key) then missing[#missing + 1] = locale .. ":" .. key end
    end
end
check("texts: all ten catalogs", #missing == 0, missing[1])
check("texts: aliases", STRINGS.enGB == STRINGS.enUS and STRINGS.esMX == STRINGS.esES)

print(failures == 0 and "ALL OK" or (failures .. " FAILED"))
os.exit(failures == 0 and 0 or 1)
