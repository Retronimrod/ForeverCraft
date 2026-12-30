local _, addon = ...

-- Interaction diagnosis (/fcdebug) and the emergency UI reset (/fcresetui, 0.1.231).
--
-- Why it exists: a player reported that bag items and clickable quest items could not be used until ForeverCraft was
-- disabled. The cause is not proven. Two kinds of cause are possible and this file tells them apart in the running
-- client: (1) a ForeverCraft frame that takes the mouse above the normal interface, (2) taint / blocked protected
-- actions.
--
-- What it does and does not do:
--   * It only READS: frames, their geometry and flags, the frames under the mouse (GetMouseFoci / GetMouseFocus, at
--     most ten times a second, only while /fcdebug clicks is on, at most 120 seconds),
--     ADDON_ACTION_BLOCKED / _FORBIDDEN
--     (function and addon name only). No click hook, no secure function is replaced, no click is simulated, no secret
--     value is read, nothing private (chat, mail, names of other players) is stored.
--   * While off it costs nothing per frame: no OnUpdate, two rare events and a ring of 60 small notes that the window
--     manager fills when a window shows, hides or combat starts and ends.
--   * The report is English on purpose (it is pasted into bug reports), like the layout report.
-- /fcresetui changes only ForeverCraft's own temporary state (see addon.ResetUI); saved data stays untouched.

local D = {}
addon.clickDiag = D

local SAMPLE_EVERY, SAMPLE_FOR, MAX_SEEN, MAX_BLOCKED, RING = 0.1, 120, 40, 12, 60
local W = addon.windows

-- Notes: what happened to the UI lately -----------------------------------------------------------------------------
-- A ring of reused tables: no allocation after the first rounds, nothing formatted until the report is read.
local notes, noteCount = {}, 0
function D.note(kind, detail)
    noteCount = noteCount + 1
    local index = (noteCount - 1) % RING + 1
    local slot = notes[index]
    if not slot then slot = {}; notes[index] = slot end
    slot.at = GetTime and GetTime() or 0
    slot.kind, slot.detail = kind, detail
    slot.combat = InCombatLockdown and InCombatLockdown() or false
end

local function noteList()
    local list = {}
    for number = math.max(1, noteCount - RING + 1), noteCount do list[#list + 1] = notes[(number - 1) % RING + 1] end
    return list
end

-- Blocked actions (the client's own warning events) ------------------------------------------------------------------
local blocked = {}
local function text(value)
    local ok, result = pcall(tostring, value)
    return ok and result:sub(1, 80) or "?"
end

-- Ownership ---------------------------------------------------------------------------------------------------------
local function isFrame(value)
    return type(value) == "table" and pcall(function() return value.GetObjectType end)
        and type(value.GetObjectType) == "function"
end

-- Every frame reachable from the addon table (bounded), the window registry and the named globals "ForeverCraft*".
-- Children of such a frame are owned too (decided by walking the parent chain). Built on demand, never kept.
local function collectOwned()
    local set, visited, nodes = {}, {}, 0
    local function walk(table_, depth)
        if depth > 4 or visited[table_] or nodes > 6000 then return end
        visited[table_] = true
        for key, value in pairs(table_) do
            nodes = nodes + 1
            if key ~= "strings" and type(value) == "table" then
                if isFrame(value) then set[value] = true else walk(value, depth + 1) end
            end
        end
    end
    walk(addon, 0)
    for _, id in ipairs(W and W.ids() or {}) do
        local entry = W.entry(id)
        if entry and entry.frame then set[entry.frame] = true end
    end
    for name, value in pairs(_G) do
        if type(name) == "string" and name:find("^ForeverCraft") and isFrame(value) then set[value] = true end
    end
    return set
end

local function nameOf(frame)
    local ok, name = pcall(function() return frame.GetName and frame:GetName() end)
    return ok and name or nil
end

local function parentOf(frame)
    local ok, parent = pcall(function() return frame.GetParent and frame:GetParent() end)
    return ok and parent or nil
end

-- true and the owned frame it belongs to, when the frame or an ancestor is ForeverCraft's
local function ownerOf(frame, set)
    local current, guard = frame, 0
    while current and guard < 20 do
        if set[current] then return current end
        local name = nameOf(current)
        if name and name:find("^ForeverCraft") then return current end
        current, guard = parentOf(current), guard + 1
    end
end

-- Frame description ---------------------------------------------------------------------------------------------------
local function label(frame)
    if frame == UIParent then return "UIParent" end
    local name = nameOf(frame)
    if name then return name end
    local ok, debugName = pcall(function() return frame.GetDebugName and frame:GetDebugName() end)
    if ok and debugName then return debugName end
    local kind = pcall(function() return frame:GetObjectType() end) and frame:GetObjectType() or "Frame"
    return "<anonymous " .. text(kind) .. ">"
end

local function chain(frame)
    local names, current, guard = {}, parentOf(frame), 0
    while current and guard < 6 do
        if current == UIParent then names[#names + 1] = "UIParent"; break end
        names[#names + 1] = label(current)
        current, guard = parentOf(current), guard + 1
    end
    return table.concat(names, " < ")
end

local function describe(frame)
    local info = { label = label(frame), chain = chain(frame) }
    local function get(method, ...)
        local ok, a, b, c, d = pcall(function(...) return frame[method](frame, ...) end, ...)
        if ok then return a, b, c, d end
    end
    info.type = get("GetObjectType")
    info.shown, info.visible = get("IsShown"), get("IsVisible")
    info.mouse = get("IsMouseEnabled")
    info.alpha = get("GetAlpha")
    info.effective = get("GetEffectiveAlpha") or info.alpha
    info.strata, info.level = get("GetFrameStrata"), get("GetFrameLevel")
    info.protected = get("IsProtected")
    local width, height = get("GetWidth"), get("GetHeight")
    local scale = get("GetEffectiveScale") or 1
    local base = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
    local factor = scale / (base ~= 0 and base or 1)
    local left, bottom = get("GetLeft"), get("GetBottom")
    if width and height then
        info.width, info.height = width * factor, height * factor
        info.left, info.bottom = left and left * factor, bottom and bottom * factor
    end
    info.scale = get("GetScale")
    return info
end

local function money(value) return value and ("%.0f"):format(value) or "?" end

local function formatInfo(info)
    return ("%s [%s] shown=%s mouse=%s alpha=%s eff=%s %s/%d at %s,%s size %sx%s%s%s"):format(info.label,
        text(info.type), text(info.visible), text(info.mouse), info.alpha and ("%.2f"):format(info.alpha) or "?",
        info.effective and ("%.2f"):format(info.effective) or "?", text(info.strata), info.level or 0,
        money(info.left), money(info.bottom), money(info.width), money(info.height),
        info.protected and " PROTECTED" or "", info.chain ~= "" and ("  parents: " .. info.chain) or "")
end

-- What the frame is, for the question "does a ForeverCraft frame lie above a bag or quest item?"
local BAG = { "^ContainerFrame", "^BagItem", "Baganator", "^BackpackTokenFrame", "^ArkInventory", "^Bagnon",
    "^AdiBags", "^BetterBags", "^Combuctor" }
local QUEST = { "^ObjectiveTracker", "QuestObjective", "^QuestItem", "^QuestLog", "^ScenarioObjective", "^WatchFrame",
    "^QuestWatch" }
local function matches(frame, patterns)
    local current, guard = frame, 0
    while current and guard < 8 do
        local name = nameOf(current)
        if name then
            for _, pattern in ipairs(patterns) do if name:find(pattern) then return name end end
        end
        current, guard = parentOf(current), guard + 1
    end
end

-- Mouse sampling -----------------------------------------------------------------------------------------------------
local sampler, state
local function fociList()
    local many = rawget(_G, "GetMouseFoci")
    if many then
        local ok, list = pcall(many)
        if ok and type(list) == "table" then return list end
    end
    local one = rawget(_G, "GetMouseFocus")
    if one then
        local ok, frame = pcall(one)
        if ok then return frame and { frame } or {} end
    end
end

local function newState()
    return { samples = 0, started = GetTime and GetTime() or 0, seen = {}, order = {}, over = {}, overOrder = {},
        topOwned = 0, bagSamples = 0, questSamples = 0, aboveBag = 0, aboveQuest = 0, supported = true }
end

local function sample()
    local list = fociList()
    if not list then state.supported = false; D.stop("the client offers no mouse focus function"); return end
    local set = state.owned
    state.samples = state.samples + 1
    local top = list[1]
    if top then
        local entry = state.seen[top]
        if not entry then
            if #state.order >= MAX_SEEN then
                state.other = state.other or { count = 0, info = { label = "(more frames)" } }
                entry = state.other
            else
                entry = { count = 0, info = describe(top), owned = ownerOf(top, set) ~= nil }
                state.seen[top] = entry
                state.order[#state.order + 1] = top
            end
        end
        entry.count = entry.count + 1
        if entry.owned then state.topOwned = state.topOwned + 1 end
    end
    -- first owned frame in the stack and the first bag / quest frame: owned above them is the thing we look for
    local ownedAt, bagAt, bagName, questAt, questName
    for index, frame in ipairs(list) do
        if not ownedAt and ownerOf(frame, set) then ownedAt = index end
        if not bagAt then
            local name = matches(frame, BAG)
            if name then bagAt, bagName = index, name end
        end
        if not questAt then
            local name = matches(frame, QUEST)
            if name then questAt, questName = index, name end
        end
    end
    if bagAt then state.bagSamples = state.bagSamples + 1 end
    if questAt then state.questSamples = state.questSamples + 1 end
    local function above(kind, at, name, counter)
        if not (ownedAt and at and ownedAt < at) then return end
        state[counter] = state[counter] + 1
        local frame = list[ownedAt]
        local key = kind .. ":" .. label(frame)
        if not state.over[key] and #state.overOrder < 12 then
            state.over[key] = { kind = kind, below = name, info = describe(frame), owner = label(ownerOf(frame, set)) }
            state.overOrder[#state.overOrder + 1] = key
        end
    end
    above("bag", bagAt, bagName, "aboveBag")
    above("quest", questAt, questName, "aboveQuest")
end

function D.start()
    if D.active() then return false end
    state = newState()
    state.owned = collectOwned()
    sampler = sampler or CreateFrame("Frame")
    local passed, total = 0, 0
    sampler:SetScript("OnUpdate", function(_, elapsed)
        passed, total = passed + (elapsed or 0), total + (elapsed or 0)
        if total >= SAMPLE_FOR then D.stop("time limit of " .. SAMPLE_FOR .. " seconds reached"); return end
        if passed < SAMPLE_EVERY then return end
        passed = 0
        if not pcall(sample) then D.stop("sampling failed") end
    end)
    D.note("diag", "mouse sampling on")
    return true
end

function D.stop(reason)
    local running = D.active()
    if sampler then sampler:SetScript("OnUpdate", nil) end
    if running then
        D.note("diag", "mouse sampling off")
        if reason then print("ForeverCraft: mouse sampling stopped (" .. reason .. ")") end
    end
    return running
end

function D.active() return sampler ~= nil and sampler:GetScript("OnUpdate") ~= nil end

function D.reset()
    D.stop()
    state, noteCount = nil, 0
    for index in pairs(notes) do notes[index] = nil end
    for index in pairs(blocked) do blocked[index] = nil end
end

-- Report ------------------------------------------------------------------------------------------------------------
local function screenSize() return UIParent:GetWidth() or 0, UIParent:GetHeight() or 0 end

local function enumerate(visit)
    local enum = rawget(_G, "EnumerateFrames")
    if not enum then return false end
    local frame, count = enum(), 0
    while frame and count < 80000 do
        local forbidden = false
        if frame.IsForbidden then
            local ok, result = pcall(frame.IsForbidden, frame)
            forbidden = not ok or result
        end
        if not forbidden then pcall(visit, frame) end
        frame, count = enum(frame), count + 1
    end
    return true
end

local function snapshot()
    local set = collectOwned()
    local width, height = screenSize()
    local screenArea = math.max(1, width * height)
    local data = { owned = set, ownedMouse = {}, suspects = {}, secure = {}, enumerated = false }
    data.enumerated = enumerate(function(frame)
        if frame == UIParent or frame == rawget(_G, "WorldFrame") then return end
        local visible = frame.IsVisible and frame:IsVisible()
        if not (visible and frame.IsMouseEnabled and frame:IsMouseEnabled()) then return end
        local info = describe(frame)
        local area = (info.width or 0) * (info.height or 0)
        local owner = ownerOf(frame, set)
        local faint = (info.effective or 1) < 0.05
        local large = area > screenArea * 0.4
        if owner then
            info.suspect = faint and "invisible but takes the mouse" or large and "covers a large part of the screen"
                or nil
            data.ownedMouse[#data.ownedMouse + 1] = info
        elseif (faint or large) and parentOf(frame) == UIParent then
            info.area = area
            info.suspect = faint and "invisible but takes the mouse" or "covers a large part of the screen"
            data.suspects[#data.suspects + 1] = info
        end
    end)
    table.sort(data.ownedMouse, function(a, b) return (a.suspect and 1 or 0) > (b.suspect and 1 or 0) end)
    table.sort(data.suspects, function(a, b) return (a.area or 0) > (b.area or 0) end)
    return data
end

local function windowLines(add)
    local shown, hidden = 0, 0
    for _, id in ipairs(W.ids()) do
        local entry = W.entry(id)
        local frame = entry and entry.frame
        if frame and frame:IsShown() then
            shown = shown + 1
            local info = describe(frame)
            add("  %s: state=%s %s%s%s", id, W.state(id), formatInfo(info), entry.dragging and " DRAGGING" or "",
                entry.sizing and " SIZING" or "")
        elseif frame then hidden = hidden + 1 end
    end
    add("  (%d more ForeverCraft windows exist and are hidden)", hidden)
    return shown
end

local function secureLines(add)
    local controls, parked = {}, {}
    if addon.SecureControlState then controls, parked = addon.SecureControlState() end
    local extra = { "ForeverCraftFishingCast", "ForeverCraftDisenchantAction" }
    local list = {}
    for _, control in ipairs(controls) do list[#list + 1] = control end
    for _, name in ipairs(extra) do
        local frame = rawget(_G, name)
        if frame then list[#list + 1] = frame end
    end
    local visible, armed, parkedCount = 0, 0, 0
    for _, control in ipairs(list) do
        local ok, isVisible = pcall(control.IsVisible, control)
        local type_ = control.GetAttribute and select(2, pcall(control.GetAttribute, control, "type")) or nil
        if parked[control] then parkedCount = parkedCount + 1 end
        if ok and isVisible then
            visible = visible + 1
            if type_ then armed = armed + 1 end
            add("  %s type=%s%s", formatInfo(describe(control)), text(type_), parked[control] and " PARKED" or "")
        end
    end
    add("  secure controls: %d registered, %d visible, %d visible with an action set, %d parked (detached for combat)",
        #list, visible, armed, parkedCount)
end

function D.lines()
    local lines = {}
    local function add(pattern, ...) lines[#lines + 1] = select("#", ...) > 0 and pattern:format(...) or pattern end
    local meta = C_AddOns and C_AddOns.GetAddOnMetadata
    add("ForeverCraft interaction report - version %s", (meta and meta("ForeverCraft", "Version")) or "?")
    if GetBuildInfo then
        local version, build, _, interface = GetBuildInfo()
        add("Client %s build %s interface %s", text(version), text(build), text(interface))
    end
    local combat = InCombatLockdown and InCombatLockdown()
    add("Combat lockdown: %s", tostring(combat and true or false))
    local width, height = screenSize()
    local uiScale = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
    add("UIParent %.0fx%.0f, scale %.3f", width, height, uiScale)
    local cursor = rawget(_G, "GetCursorInfo") and GetCursorInfo()
    add("Cursor holds: %s, spell targeting: %s", cursor and text(cursor) or "nothing",
        tostring(rawget(_G, "SpellIsTargeting") and SpellIsTargeting() and true or false))

    local data = snapshot()
    add("-- modules")
    local modules = {}
    if addon.modules then
        for _, id in ipairs(addon.modules.ids()) do
            modules[#modules + 1] = id .. "=" .. (addon.modules.enabled(id) and "on" or "OFF")
        end
    end
    add("  %s", table.concat(modules, " "))

    add("-- visible ForeverCraft windows")
    local shown = windowLines(add)
    add("-- interaction states")
    add("  layout edit mode: %s", tostring(W.editing == true))
    local states = W.interactionState()
    add("  held / waiting windows: %s", #states > 0 and table.concat(states, ", ") or "none")
    add("  mouse sampling: %s", D.active() and "ON" or "off")

    add("-- secure action buttons")
    secureLines(add)

    add("-- ForeverCraft frames that are visible AND take the mouse: %d%s", #data.ownedMouse,
        data.enumerated and "" or " (EnumerateFrames is not available: only windows and secure buttons are listed)")
    for index, info in ipairs(data.ownedMouse) do
        if index > 40 then add("  ... %d more", #data.ownedMouse - 40) break end
        add("  %s%s", info.suspect and ("SUSPECT (" .. info.suspect .. ") ") or "", formatInfo(info))
    end
    add("-- top-level frames of unknown owner that are invisible or very large and take the mouse: %d", #data.suspects)
    add("   (they may belong to Blizzard or another addon; this list does not accuse anyone)")
    for index, info in ipairs(data.suspects) do
        if index > 15 then add("  ... %d more", #data.suspects - 15) break end
        add("  %s", formatInfo(info))
    end

    add("-- tooltip")
    local tooltip = rawget(_G, "GameTooltip")
    if tooltip then
        local owner = tooltip.GetOwner and tooltip:GetOwner()
        add("  GameTooltip shown=%s owner=%s%s", text(tooltip:IsShown()), owner and label(owner) or "none",
            owner and ownerOf(owner, data.owned) and " (ForeverCraft)" or "")
    end

    add("-- mouse focus now")
    local list = fociList()
    if not list then add("  the client offers no mouse focus function")
    else
        for index, frame in ipairs(list) do
            if index > 6 then break end
            local mine = ownerOf(frame, data.owned) and "  <- ForeverCraft" or ""
            add("  %d. %s%s", index, formatInfo(describe(frame)), mine)
        end
        if #list == 0 then add("  no frame under the mouse (world)") end
    end
    if state then
        add("-- mouse sampling: %d samples in %.0f s", state.samples, (GetTime and GetTime() or 0) - state.started)
        add("  ForeverCraft frame was topmost: %d of %d samples", state.topOwned, state.samples)
        add("  samples with a bag button under the mouse: %d, ForeverCraft frame ABOVE it: %d", state.bagSamples,
            state.aboveBag)
        add("  samples with a quest tracker button under the mouse: %d, ForeverCraft frame ABOVE it: %d",
            state.questSamples, state.aboveQuest)
        for _, key in ipairs(state.overOrder) do
            local found = state.over[key]
            add("  ABOVE %s (%s): %s  [ForeverCraft owner: %s]", found.kind, text(found.below), formatInfo(found.info),
                found.owner)
        end
        add("  topmost frames seen (most often first):")
        local sorted = {}
        for _, frame in ipairs(state.order) do sorted[#sorted + 1] = state.seen[frame] end
        table.sort(sorted, function(a, b) return a.count > b.count end)
        for index, entry in ipairs(sorted) do
            if index > 15 then break end
            add("    %4d x %s%s", entry.count, formatInfo(entry.info), entry.owned and "  <- ForeverCraft" or "")
        end
        if state.samples == 0 then add("  (nothing sampled yet: move over the affected bag and quest buttons)") end
    else
        add("-- mouse sampling: not run (/fcdebug clicks, then move over the affected bag and quest buttons)")
    end

    add("-- blocked or forbidden addon actions reported by the client (last %d)", MAX_BLOCKED)
    if #blocked == 0 then add("  none since login or the last /fcdebug reset") end
    for _, entry in ipairs(blocked) do
        add("  %.1f %s addon=%s function=%s combat=%s", entry.at, entry.event, entry.addon, entry.func,
            tostring(entry.combat))
    end

    add("-- recent ForeverCraft state changes (oldest first, at most %d)", RING)
    local origin = GetTime and GetTime() or 0
    for _, note in ipairs(noteList()) do
        add("  -%.1fs %s %s%s", origin - note.at, note.kind, text(note.detail or ""), note.combat and " [combat]" or "")
    end

    add("-- reading")
    local findings = 0
    for _, info in ipairs(data.ownedMouse) do
        if info.suspect then findings = findings + 1; add("  ! %s: %s", info.label, info.suspect) end
    end
    if state and (state.aboveBag > 0 or state.aboveQuest > 0) then
        findings = findings + 1
        add("  ! a ForeverCraft frame was above a bag or quest button while the mouse was there")
    end
    if #blocked > 0 then add("  ! the client reported %d blocked or forbidden action(s) (see above)", #blocked) end
    if findings == 0 then
        add("  no ForeverCraft overlay found at this moment. If clicks are blocked right now, the cause is probably")
        add("  not a frame on top (taint, another addon, cursor state): send this report together with the list of")
        add("  active addons and whether /reload or /fcresetui changed anything.")
    end
    add("  windows visible: %d", shown)
    return lines
end

-- The same in short, for the chat (a player whose clicks are blocked can still type).
function D.summary()
    local data = snapshot()
    local lines, suspicious = {}, 0
    local function add(pattern, ...) lines[#lines + 1] = pattern:format(...) end
    for _, info in ipairs(data.ownedMouse) do if info.suspect then suspicious = suspicious + 1 end end
    add("ForeverCraft: %d visible frames take the mouse, %d of them suspicious; %d unknown-owner overlays",
        #data.ownedMouse, suspicious, #data.suspects)
    local listed = 0
    for _, info in ipairs(data.ownedMouse) do
        if info.suspect and listed < 6 then listed = listed + 1; add("  SUSPECT %s: %s", info.label, info.suspect) end
    end
    if state then
        add("  mouse sampling: %d samples, ForeverCraft above bag button %d x, above quest button %d x", state.samples,
            state.aboveBag, state.aboveQuest)
    end
    add("  blocked addon actions reported: %d. Full report: /fcdebug report", #blocked)
    return lines
end

local window
function D.show()
    if not addon.CreateReportWindow then return end
    local report = table.concat(D.lines(), "\n")
    if not window then
        window = addon.CreateReportWindow({ width = 760, height = 520 })
        window:SetMovable(true)
        window:RegisterForDrag("LeftButton")
        window:SetScript("OnDragStart", window.StartMoving)
        window:SetScript("OnDragStop", window.StopMovingOrSizing)
    end
    window.setReport("Interaction report", "Select all, copy (Ctrl+C) and paste into the bug report.", report)
    window:Show()
    window.edit:SetFocus()
    window.edit:HighlightText()
end

-- Emergency UI reset -------------------------------------------------------------------------------------------------
-- Only ForeverCraft's own temporary state. Not touched: saved variables, profiles, window positions, scale and size,
-- finance, price and recipe data, other addons' frames, the cursor, key bindings. It cannot remove taint.
function addon.ResetUI()
    local combat = InCombatLockdown and InCombatLockdown()
    local result = { closed = 0, ended = 0, pending = 0, overlays = 0, tooltip = 0 }
    if W.editing and addon.layoutEdit then
        pcall(addon.layoutEdit.stop, true)
        result.edit = true
    end
    result.ended = W.endInteractions()
    result.pending = W.discardPending()
    if not combat and addon.CloseForeverCraftOverlays then pcall(addon.CloseForeverCraftOverlays) end
    for _, id in ipairs(W.ids()) do
        local entry = W.entry(id)
        local frame = entry and entry.frame
        if frame and frame:IsShown() then
            local locked = combat and frame.IsProtected and frame:IsProtected()
            if not locked then
                pcall(W.hideQuietly, id)
                if not frame:IsShown() then result.closed = result.closed + 1 end
            else result.skipped = (result.skipped or 0) + 1 end
        end
    end
    result.nav = addon.npcNav and addon.npcNav.reset and addon.npcNav.reset() or false
    result.handle = addon.planCompanion and addon.planCompanion.ResetTransient
        and addon.planCompanion.ResetTransient() or false
    local set = collectOwned()
    local tooltip = rawget(_G, "GameTooltip")
    local owner = tooltip and tooltip.GetOwner and tooltip:GetOwner()
    if owner and ownerOf(owner, set) then pcall(tooltip.Hide, tooltip); result.tooltip = 1 end
    -- an own frame that is shown, takes the mouse and is invisible (alpha 0) is an overlay without a purpose
    for frame in pairs(set) do
        local ok = pcall(function()
            if frame:IsShown() and frame.IsMouseEnabled and frame:IsMouseEnabled()
                and (frame:GetEffectiveAlpha() or 1) < 0.02 and not (frame.IsProtected and frame:IsProtected()) then
                frame:EnableMouse(false)
                result.overlays = result.overlays + 1
            end
        end)
        if not ok then result.failed = (result.failed or 0) + 1 end
    end
    D.note("resetui", ("closed=%d ended=%d overlays=%d"):format(result.closed, result.ended, result.overlays))
    print(("ForeverCraft: UI reset - %d window(s) closed, %d drag/resize ended, %d waiting update(s) dropped, "
        .. "%d invisible mouse overlay(s) switched off%s%s."):format(result.closed, result.ended, result.pending,
        result.overlays, (result.nav or result.handle) and ", navigation panel and plan handle removed" or "",
        combat and " (combat: protected windows were left alone)" or ""))
    print("ForeverCraft: settings, profiles, window positions and all data are unchanged. This does not remove taint:"
        .. " if clicks stay blocked, use /fcdebug clicks, /fcdebug report and /reload.")
    local cursor = rawget(_G, "GetCursorInfo") and GetCursorInfo()
    if cursor then print("ForeverCraft: the cursor holds '" .. text(cursor) .. "' (not changed by the reset).") end
    return result
end

-- Events and commands -------------------------------------------------------------------------------------------------
if CreateFrame then
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("ADDON_ACTION_BLOCKED")
    frame:RegisterEvent("ADDON_ACTION_FORBIDDEN")
    frame:SetScript("OnEvent", function(_, event, name, func)
        table.insert(blocked, { at = GetTime and GetTime() or 0, event = event, addon = text(name), func = text(func),
            combat = InCombatLockdown and InCombatLockdown() or false })
        if #blocked > MAX_BLOCKED then table.remove(blocked, 1) end
        D.note("blocked", text(name) .. " " .. text(func))
    end)
end

local HELP = {
    "ForeverCraft interaction diagnosis (nothing runs until you ask):",
    "  /fcdebug clicks  - records the frames under the mouse for up to 120 s; move over a bag and a quest item",
    "  /fcdebug report  - opens the copyable report (and a short summary here in the chat)",
    "  /fcdebug chat    - the report in the chat, for when the window cannot be clicked",
    "  /fcdebug reset   - forgets the recording, the notes and the blocked-action list",
    "  /fcdebug stop    - stops the recording",
    "  /fcresetui       - closes ForeverCraft windows and clears temporary UI state (no saved data is changed)",
}

local function command(message)
    local word = (message or ""):lower():match("^%s*(%S*)") or ""
    if word == "clicks" then
        if D.start() then
            print("ForeverCraft: recording the frames under the mouse for up to " .. SAMPLE_FOR
                .. " seconds. Move over an affected bag item and quest item, then /fcdebug report.")
        else print("ForeverCraft: the recording is already running (/fcdebug stop ends it).") end
    elseif word == "report" then
        for _, line in ipairs(D.summary()) do print(line) end
        D.show()
    elseif word == "chat" then
        for _, line in ipairs(D.lines()) do print(line) end
    elseif word == "reset" then
        D.reset()
        print("ForeverCraft: diagnosis data cleared.")
    elseif word == "stop" then
        if D.active() then D.stop("stopped by /fcdebug stop") else print("ForeverCraft: no recording is running.") end
    else
        for _, line in ipairs(HELP) do print(line) end
    end
end
D.command = command

-- luacheck: globals SLASH_FCDEBUG1 SLASH_FCRESETUI1 SlashCmdList
if SlashCmdList then
    SLASH_FCDEBUG1 = "/fcdebug"
    SlashCmdList["FCDEBUG"] = command
    SLASH_FCRESETUI1 = "/fcresetui"
    SlashCmdList["FCRESETUI"] = function() addon.ResetUI() end
end
