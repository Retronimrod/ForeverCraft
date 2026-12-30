local _, addon = ...

-- Module manager (addon.modules): which ForeverCraft features are on, what each needs, and what really stops when one
-- is switched off. A module owns its event frames and timers through M.listen / M.ticker; switching it off unregisters
-- the events, cancels the timers, runs its stop hook and closes its windows; switching it on registers them again and
-- runs its start hook. Saved data is never touched.
--
-- kind "feature": the player switches it (Settings > Modules).
--      "service": shared technical part; active while any active module needs it, never switched by hand.
--      "core":    cannot be switched off (professions window, navigation, settings).
-- requires: modules that must be active for this one to work. Switching a module on switches its requirements on;
-- switching one off switches its dependents off, after the player confirmed the list (M.dependents).

local M = {}
addon.modules = M

M.DEFINITIONS = {
    -- id, kind, requires, icon (ui.ICONS key), affects: what the module does (shown when switching it off)
    { id = "core", kind = "core" },
    { id = "recipes", kind = "service", icon = "overview" },
    { id = "prices", kind = "feature", icon = "auctionHouse" },
    { id = "guides", kind = "feature", requires = { "recipes" }, icon = "guides" },
    { id = "shopping", kind = "feature", requires = { "recipes" }, icon = "shopping" },
    { id = "planner", kind = "feature", requires = { "shopping" }, icon = "shopping" },
    { id = "merchant", kind = "feature", requires = { "shopping" }, icon = "shopping" },
    { id = "auction", kind = "feature", requires = { "shopping", "prices" }, icon = "auctionHouse" },
    { id = "scanner", kind = "feature", requires = { "auction" }, icon = "auctionHouse" },
    { id = "economy", kind = "feature", requires = { "prices" }, icon = "disenchant" },
    { id = "disenchant", kind = "feature", requires = { "prices" }, icon = "disenchant" },
    { id = "history", kind = "feature", icon = "bank" },
    { id = "offers", kind = "feature", requires = { "recipes" }, icon = "offers" },
    { id = "gear", kind = "feature", icon = "settings" },
    { id = "fishing", kind = "feature", icon = "settings" },
    { id = "bank", kind = "feature", icon = "bank" },
    { id = "finance", kind = "feature", requires = { "bank", "prices" }, icon = "finance" },
    { id = "auctionhouse", kind = "feature", requires = { "recipes", "prices" }, icon = "auctionHouse" },
    { id = "tooltips", kind = "feature", icon = "settings" },
    { id = "castbox", kind = "feature", icon = "miniGuide" },
}

local byId, order = {}, {}
for _, definition in ipairs(M.DEFINITIONS) do
    byId[definition.id] = definition
    order[#order + 1] = definition.id
    definition.requires = definition.requires or {}
end

function M.ids() return order end
function M.def(id) return byId[id] end
function M.kind(id) return byId[id] and byId[id].kind end

-- Saved switches --------------------------------------------------------------------------------------------
-- profile section "modules": { [id] = false } for a module the player switched off; absent = on (every feature was on
-- before this system existed, so an update changes nothing).

local function switches()
    return addon.profile.section("modules")
end

-- Is the module switched on by the player (features) / always (core)?
function M.switchedOn(id)
    local definition = byId[id]
    if not definition then return false end
    if definition.kind ~= "feature" then return true end
    return switches()[id] ~= false
end

-- Users of a module: the features that list it in requires, directly.
local function users(id)
    local list = {}
    for _, other in ipairs(order) do
        for _, required in ipairs(byId[other].requires) do
            if required == id then list[#list + 1] = other end
        end
    end
    return list
end

-- Is the module running? A feature runs when switched on and everything it requires runs; a service runs while any
-- module that needs it runs; core always.
local resolving = {}
M.ready = false  -- the saved variables exist only after ADDON_LOADED; until then every module counts as running
function M.enabled(id)
    local definition = byId[id]
    if not definition or not M.ready then return true end
    if definition.kind == "core" then return true end
    if resolving[id] then return false end
    resolving[id] = true
    local result
    if definition.kind == "service" then
        result = false
        for _, user in ipairs(users(id)) do
            if M.enabled(user) then result = true break end
        end
    else
        result = M.switchedOn(id)
        if result then
            for _, required in ipairs(definition.requires) do
                -- a shared service runs because this module wants it: it never blocks the module
                if byId[required].kind ~= "service" and not M.enabled(required) then result = false break end
            end
        end
    end
    resolving[id] = nil
    return result
end
M.active = M.enabled

-- Modules that stop when `id` is switched off: every feature that requires it, directly or not, and is running now.
function M.dependents(id)
    local list, seen = {}, {}
    local function walk(current)
        for _, user in ipairs(users(current)) do
            if not seen[user] then
                seen[user] = true
                if byId[user].kind == "feature" and M.switchedOn(user) then list[#list + 1] = user end
                walk(user)
            end
        end
    end
    walk(id)
    return list
end

-- Modules that are switched on together with `id` (its requirements that are off), without services.
function M.requirements(id)
    local list, seen = {}, {}
    local function walk(current)
        for _, required in ipairs(byId[current].requires) do
            if not seen[required] then
                seen[required] = true
                if byId[required].kind == "feature" and not M.switchedOn(required) then list[#list + 1] = required end
                walk(required)
            end
        end
    end
    walk(id)
    return list
end

-- Lifecycle -------------------------------------------------------------------------------------------------

local owned = {}      -- id -> { frames = { {frame, events} }, tickers = { {seconds, fn, handle} } }
local started = {}    -- id -> hook functions
local running = {}    -- id -> last known state, so a change is noticed once

local function own(id)
    owned[id] = owned[id] or { frames = {}, tickers = {} }
    return owned[id]
end

-- An event is a name, or { name, unit } for a unit event (RegisterUnitEvent).
local function register(frame, event)
    if type(event) == "table" then pcall(frame.RegisterUnitEvent, frame, event[1], event[2])
    else pcall(frame.RegisterEvent, frame, event) end
end
local function unregister(frame, event)
    pcall(frame.UnregisterEvent, frame, type(event) == "table" and event[1] or event)
end

-- The module's event frame: registers the events when the module runs, remembers them for switching.
function M.listen(id, frame, events)
    local entry = own(id)
    entry.frames[#entry.frames + 1] = { frame = frame, events = events }
    if M.enabled(id) then
        for _, event in ipairs(events) do register(frame, event) end
    end
end

-- A repeating timer that exists only while the module runs. fn runs every `seconds`.
function M.ticker(id, seconds, fn)
    local entry = own(id)
    local record = { seconds = seconds, fn = fn }
    entry.tickers[#entry.tickers + 1] = record
    if M.enabled(id) and C_Timer and C_Timer.NewTicker then
        record.handle = C_Timer.NewTicker(seconds, fn)
    end
    return record
end

-- Start / stop hooks of a module (state that is not an event or a timer: a hidden frame, a cache).
-- Several files may hook the same module: every hook is kept (a later one must not drop an earlier clean-up).
function M.hooks(id, onStart, onStop)
    started[id] = started[id] or {}
    table.insert(started[id], { start = onStart, stop = onStop })
end

local function stop(id)
    local entry = owned[id]
    if entry then
        for _, item in ipairs(entry.frames) do
            for _, event in ipairs(item.events) do unregister(item.frame, event) end
        end
        for _, record in ipairs(entry.tickers) do
            if record.handle then record.handle:Cancel() record.handle = nil end
        end
    end
    for _, hook in ipairs(started[id] or {}) do
        if hook.stop then pcall(hook.stop) end
    end
end

local function start(id)
    local entry = owned[id]
    if entry then
        for _, item in ipairs(entry.frames) do
            for _, event in ipairs(item.events) do register(item.frame, event) end
        end
        for _, record in ipairs(entry.tickers) do
            if not record.handle and C_Timer and C_Timer.NewTicker then
                record.handle = C_Timer.NewTicker(record.seconds, record.fn)
            end
        end
    end
    for _, hook in ipairs(started[id] or {}) do
        if hook.start then pcall(hook.start) end
    end
end

-- Brings every module to the state the switches say (after a switch, a profile change or at login).
function M.sync()
    for _, id in ipairs(order) do
        local now = M.enabled(id)
        if running[id] == nil then
            running[id] = now
            if not now then stop(id) end
        elseif running[id] ~= now then
            running[id] = now
            if now then start(id) else stop(id) end
        end
    end
    if addon.windows then addon.windows.enforce() end
    if addon.ModulesChanged then addon.ModulesChanged() end
end

-- Switch one module. Switching on also switches on what it requires; switching off also switches off its dependents
-- (the settings window asks the player first, using M.dependents / M.requirements).
function M.set(id, on)
    local definition = byId[id]
    if not definition or definition.kind ~= "feature" then return false end
    local data = switches()
    if on then
        data[id] = nil
        for _, required in ipairs(M.requirements(id)) do data[required] = nil end
    else
        for _, user in ipairs(M.dependents(id)) do data[user] = false end
        data[id] = false
    end
    M.sync()
    return true
end

function M.setAll(on)
    local data = switches()
    for _, id in ipairs(order) do
        if byId[id].kind == "feature" then
            if on then data[id] = nil else data[id] = false end
        end
    end
    M.sync()
end

function M.resetDefaults()
    local data = switches()
    for key in pairs(data) do data[key] = nil end
    M.sync()
end

addon.profile.onChange(function() M.sync() end)

-- Called once the saved variables exist (Core.lua, after ADDON_LOADED): modules switched off never start.
function M.init()
    M.ready = true
    for _, id in ipairs(order) do running[id] = nil end
    M.sync()
end
