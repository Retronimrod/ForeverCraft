local _, addon = ...

-- One view history for the whole addon, used like a web browser. Every area registers how its
-- visible view is described and opened again; there is no second history anywhere.
--   provider.capture()      -> { key = identity of the view, ... } or nil (area not visible)
--   provider.restore(state) -> false if the view can not be opened right now
--   provider.path(state)    -> { { label, go = function or nil }, ... }
-- Areas call nav.observe() whenever they were shown, hidden or refreshed. Only a changed key
-- of an area makes a history entry, so automatic refreshes never do.
local nav = {}
addon.nav = nav

local LIMIT = 50
-- When several views report, the one nearest to the front comes first.
local ORDER = { "settings", "guide", "shopping", "bank", "finance", "collection", "disenchant", "native" }
local areas, lastKey, headers = {}, {}, {}
local history, index = {}, 0
local pending, queued, restoring = {}, false, nil

local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end
nav.text = text

function nav.register(area, provider) areas[area] = provider end

local function capture(area)
    local provider = areas[area]
    local state = provider and provider.capture()
    if state then state.area = area end
    return state
end

-- Keeps what changed inside the current view (scroll position, filters) before leaving it.
function nav.snapshot()
    local entry = history[index]
    local state = entry and capture(entry.area)
    if state and state.key == entry.key then history[index] = state end
end

local function push(state)
    if history[index] and history[index].key == state.key then
        history[index] = state
        return
    end
    for i = #history, index + 1, -1 do history[i] = nil end
    history[#history + 1] = state
    if #history > LIMIT then table.remove(history, 1) end
    index = #history
end

function nav.flush()
    local list = pending
    pending, queued = {}, false
    local chosen
    for _, area in ipairs(list) do
        local state = capture(area)
        if not state then
            lastKey[area] = nil
        elseif lastKey[area] ~= state.key then
            lastKey[area], chosen = state.key, state
        elseif history[index] and history[index].key == state.key then
            history[index] = state
        end
    end
    -- The current entry may have left the screen (closed, covered, switched by the game)
    -- while what replaced it was already known: then that is the current view now.
    local current = history[index]
    if not chosen and current and not restoring then
        local state = capture(current.area)
        if not state or state.key ~= current.key then
            for i = #list, 1, -1 do
                chosen = chosen or capture(list[i])
            end
            for _, area in ipairs(ORDER) do
                chosen = chosen or capture(area)
            end
        end
    end
    if chosen and not restoring then
        lastKey[chosen.area] = chosen.key
        push(chosen)
    end
    nav.refresh()
end

function nav.observe(area)
    pending[#pending + 1] = area
    if queued then return end
    queued = true
    C_Timer.After(0, nav.flush)
end

local function go(target)
    local entry = history[target]
    local provider = entry and areas[entry.area]
    if not provider then return false end
    nav.snapshot()
    entry = history[target]
    local token = {}
    restoring = token
    local opened = provider.restore(entry) ~= false
    if opened then index, lastKey[entry.area] = target, entry.key end
    -- what the restored view reports while it builds up is no new visit
    C_Timer.After(0.1, function()
        if restoring == token then restoring = nil end
    end)
    nav.refresh()
    return opened
end

function nav.canBack() return index > 1 end
function nav.canForward() return index < #history end
function nav.back() return nav.canBack() and go(index - 1) end
function nav.forward() return nav.canForward() and go(index + 1) end
function nav.current() return history[index], index, #history end

function nav.reset()
    history, index, lastKey, pending, restoring = {}, 0, {}, {}, nil
end

local function pathOf(entry)
    local provider = entry and areas[entry.area]
    return provider and provider.path(entry) or {}
end

function nav.path() return pathOf(history[index]) end

function nav.professionName(id)
    local guide = addon.guide and addon.guide.profession(id)
    if guide and guide.name then return guide.name end
    local lookup = C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID
    local info = lookup and id and lookup(id)
    if info and info.professionName and info.professionName ~= "" then return info.professionName end
    local known = id and addon.professionGuides and addon.professionGuides[id]
    return known and known.names and known.names[GetLocale() == "deDE" and 2 or 1] or tostring(id or "")
end

-- Header --------------------------------------------------------------------------------

local ARROWS = "Interface\\Buttons\\UI-SpellbookIcon-"

-- The one back/forward button of ForeverCraft, also used by the mini guide and its NPC area.
-- which: "Prev" or "Next"
function nav.pageArrow(parent, which)
    local control = CreateFrame("Button", nil, parent)
    local size = addon.ui and addon.ui.theme and addon.ui.theme.header.arrow or 20
    control:SetSize(size, size)
    control:SetNormalTexture(ARROWS .. which .. "Page-Up")
    control:SetPushedTexture(ARROWS .. which .. "Page-Down")
    control:SetDisabledTexture(ARROWS .. which .. "Page-Disabled")
    control:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    return control
end

-- The common middle line of the header: the vertical centre of the client's close button (the reference of the
-- header buttons), measured from the window's top edge; a fixed value until the client has laid the button out.
local function headerAxis(window)
    return addon.HeaderAxis(window)
end

local function arrow(bar, which, label, run, can, offset)
    local control = nav.pageArrow(bar, which)
    control:SetScript("OnClick", function() run() end)
    control:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(text(label))
        local target = history[index + offset]
        if can() and target then
            local parts = {}
            for _, segment in ipairs(pathOf(target)) do parts[#parts + 1] = segment.label end
            local provider = areas[target.area]
            -- a view that keeps its path empty (the docked list) is named by its title
            if #parts == 0 and provider and provider.title then parts[1] = provider.title(target) end
            if #parts > 0 then GameTooltip:AddLine(table.concat(parts, " > "), 1, 1, 1, true) end
        end
        GameTooltip:Show()
    end)
    control:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return control
end

local function segmentButton(bar)
    local control = CreateFrame("Button", nil, bar)
    control:SetHeight(18)
    control.label = control:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    control.label:SetPoint("LEFT")
    control.label:SetPoint("RIGHT")
    control.label:SetJustifyH("LEFT")
    control.label:SetWordWrap(false)
    control:SetScript("OnClick", function(self)
        if self.go then
            nav.snapshot()
            self.go()
        end
    end)
    control:SetScript("OnEnter", function(self)
        if self.go then self.label:SetTextColor(1, 0.82, 0) end
    end)
    control:SetScript("OnLeave", function(self)
        self.label:SetTextColor(1, 1, 1, self.go and 0.8 or 1)
    end)
    return control
end

local function width(font) return math.ceil(font:GetStringWidth() or 0) end

-- The view a window shows right now. The path never comes from the history: it has to
-- match what is on the screen.
local function shownState(header)
    for _, area in ipairs(ORDER) do
        local state = capture(area)
        if state and (not header.owns or header.owns(area, state)) then return state end
    end
end

local function paint(header)
    local window, bar = header.window, header.bar
    if not window:IsShown() then return end
    -- room at the right: settings, close and the divider between navigation and window actions
    local inset = (header.inset and header.inset() or 58) + 6
    bar:ClearAllPoints()
    local axis = headerAxis(window)
    bar:SetPoint("LEFT", window, "TOPLEFT", header.left, axis)
    bar:SetPoint("RIGHT", window, "TOPRIGHT", -inset, axis)
    local locked = InCombatLockdown and InCombatLockdown()
    header.back:SetEnabled(nav.canBack() and not locked)
    header.forward:SetEnabled(nav.canForward() and not locked)
    local path = pathOf(shownState(header))
    local space = (window:GetWidth() or 600) - header.left - inset - width(header.brand) - header.iconWidth - 62
    -- leading parts give way first; the current view always stays
    local widths, total = {}, 0
    for i, segment in ipairs(path) do
        local button = header.segments[i]
        if not button then
            button = segmentButton(bar)
            button.separator = bar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            header.segments[i] = button
        end
        button.label:SetText(segment.label)
        widths[i] = width(button.label) + 2
        total = total + widths[i] + 14
    end
    local first = 1
    while total > space and first < #path do
        total = total - widths[first] - 14
        first = first + 1
    end
    local previous = header.forward
    for i, button in ipairs(header.segments) do
        local segment = path[i]
        local shown = segment ~= nil and i >= first
        button:SetShown(shown)
        button.separator:SetShown(shown)
        if shown then
            button.separator:SetText(i == first and (first > 1 and "... >" or "") or ">")
            button.separator:ClearAllPoints()
            button.separator:SetPoint("LEFT", previous, "RIGHT", i == first and 10 or 4, 0)
            button:ClearAllPoints()
            button:SetPoint("LEFT", button.separator, "RIGHT", 4, 0)
            button:SetWidth(math.max(20, math.min(widths[i], space)))
            button.go = i < #path and segment.go or nil
            button.label:SetTextColor(1, 1, 1, button.go and 0.8 or 1)
            previous = button
        end
    end
end

function nav.refresh()
    for _, header in ipairs(headers) do paint(header) end
end

-- Puts brand, arrows and path into the title bar of a window. inset() -> space to keep free
-- at the right (settings and close buttons, other title bar controls).
-- owns(area, state) -> true if that view is shown in this window.
-- Every window keeps its round portrait area; it carries the ForeverCraft logo
-- (module icons belong to the context band)
-- (only if the client has Blizzard's own function for it; otherwise the portrait stays and no second icon is drawn).
function nav.attach(window, inset, owns)
    if not window or window.ForeverCraftNav then return end
    local bar = CreateFrame("Frame", nil, window)
    bar:SetHeight((addon.ui and addon.ui.theme.header.height or 24))
    local close = window.CloseButton
    if close then
        bar:SetFrameStrata(close:GetFrameStrata())
        bar:SetFrameLevel(close:GetFrameLevel() + 1)
    else
        bar:SetFrameLevel(window:GetFrameLevel() + 25)
    end
    -- the window's own title would lie behind the path
    if window.TitleContainer then window.TitleContainer:SetAlpha(0) end
    local header = { window = window, bar = bar, inset = inset, owns = owns, segments = {},
        left = 62, iconWidth = 0 }
    header.brand = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    -- the round portrait area carries the ForeverCraft logo; the brand is text only, the module is named by the path
    header.brand:SetPoint("LEFT", bar, "LEFT", 0, 0)
    header.brand:SetText("ForeverCraft")
    header.back = arrow(bar, "Prev", "navBack", nav.back, nav.canBack, -1)
    header.back:SetPoint("LEFT", header.brand, "RIGHT", 10, 0)
    header.forward = arrow(bar, "Next", "navForward", nav.forward, nav.canForward, 1)
    header.forward:SetPoint("LEFT", header.back, "RIGHT", 2, 0)
    window.ForeverCraftNav = header
    headers[#headers + 1] = header
    window:HookScript("OnShow", function() paint(header) end)
    window:HookScript("OnSizeChanged", function() paint(header) end)
    paint(header)
    return header
end

-- Secondary windows (crafting log, gear editor, offers): the same compact header, without a history. Only windows
-- wide enough for it call this, and only if the portrait can be dropped; otherwise the window stays as it was.
function nav.brand(window)
    if not window or window.ForeverCraftNav or window.ForeverCraftBrand then return end
    local bar = CreateFrame("Frame", nil, window)
    bar:SetHeight((addon.ui and addon.ui.theme.header.height or 24))
    bar:SetPoint("LEFT", window, "TOPLEFT", 62, headerAxis(window))
    bar:SetPoint("RIGHT", window, "TOPRIGHT", -64, headerAxis(window))
    local close = window.CloseButton
    if close then
        bar:SetFrameStrata(close:GetFrameStrata())
        bar:SetFrameLevel(close:GetFrameLevel() + 1)
    else
        bar:SetFrameLevel(window:GetFrameLevel() + 25)
    end
    local nativeTitle = window.TitleContainer and window.TitleContainer.TitleText
    if window.TitleContainer then window.TitleContainer:SetAlpha(0) end
    local brand = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    brand:SetPoint("LEFT", bar, "LEFT", 0, 0)
    brand:SetText("ForeverCraft")
    local separator = bar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    separator:SetPoint("LEFT", brand, "RIGHT", 8, 0)
    separator:SetText(">")
    local label = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", separator, "RIGHT", 4, 0)
    label:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)
    local function sync()
        local title = nativeTitle and nativeTitle:GetText() or ""
        label:SetText((title:gsub("^ForeverCraft%s*[^%w%s]*%s*", "")))
    end
    if window.SetTitle then hooksecurefunc(window, "SetTitle", sync) end
    window:HookScript("OnShow", sync)
    window.ForeverCraftBrand = bar
    window:HookScript("OnShow", function()
        local axis = headerAxis(window)
        bar:ClearAllPoints()
        bar:SetPoint("LEFT", window, "TOPLEFT", 62, axis)
        bar:SetPoint("RIGHT", window, "TOPRIGHT", -64, axis)
    end)
    sync()
    return bar
end

-- Views can not be changed in a fight: the arrows say so.
local combat = CreateFrame("Frame")
combat:RegisterEvent("PLAYER_REGEN_DISABLED")
combat:RegisterEvent("PLAYER_REGEN_ENABLED")
combat:SetScript("OnEvent", function()
    C_Timer.After(0, nav.refresh)
end)
