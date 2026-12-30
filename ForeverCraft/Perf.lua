local _, addon = ...

-- Performance (0.1.229): the shared time budget of the background work and an optional, default-off measurement
-- (/fcperf start | stop | reset | report). Nothing here runs on its own: no timer, no OnUpdate, no events.
--
-- 1. perf.slice(kind): how many milliseconds a slice of background work (the full scan, price levels, planner) may use
--    in this frame. It follows the real frame time (smoothed, with hysteresis), the situation (auction house open,
--    moving, combat, low frame rate) and what other slices already used in the same frame, so independent modules do
--    not add their budgets up.
-- 2. Measurement: sections with calls, total, self time, maximum, a coarse histogram (P95/P99) and the counts over
--    1/5/10/50 ms. Disabled, a section costs one boolean test; the wrappers of existing functions are only installed
--    while the measurement runs. Time comes from debugprofilestop() (milliseconds), which the client provides; the
--    global script profiler and the counters of other addons are never touched.

local perf = {}
addon.perf = perf

local clock = rawget(_G, "debugprofilestop")
local function now()
    return clock and clock() or (os.clock() * 1000)
end
perf.now = now

-- Budget -------------------------------------------------------------------------------------------------------------
-- Milliseconds per frame by kind and situation. The value is also limited to 60 % of the frame time, so a frame never
-- grows by more than 60 % because of background work: 144 fps (6.9 ms) gives 4.2 ms, 60 fps (16.7 ms) gives 6 ms.
local CAP = { scan = 6, levels = 5, background = 3 }
local MIN_MS, COMBAT_MS, MOVING_MS, LOW_FPS_MS, LOW_FPS = 1, 0.75, 2.5, 1.5, 25
local FLOOR_MS = 0.3 -- a slice always gets this much, so deferred work still progresses

local frameMs, lastBudget, lastStamp, spent = 16.7, {}, nil, 0
local sampledAt

-- A number the client protects ("secret") may not be compared or calculated with while the code is tainted. It is
-- recognised with issecretvalue() before any comparison and never read, converted or worked around. A value that is
-- missing, not a number or protected counts as "unknown" (nil).
local function plain(value)
    if type(value) ~= "number" then
        return nil
    end
    local secret = rawget(_G, "issecretvalue")
    if secret and secret(value) then
        return nil
    end
    return value
end
perf.plain = plain

local function framerate()
    local get = rawget(_G, "GetFramerate")
    return get and plain(get()) or nil
end

local function frameTime()
    local stamp = GetTime and plain(GetTime()) or 0
    if stamp ~= sampledAt then
        sampledAt = stamp
        local fps = framerate() or 60
        if fps < 1 then
            fps = 60
        end
        frameMs = frameMs + 0.2 * (1000 / fps - frameMs) -- smoothed, one sample per frame
    end
    return frameMs
end

-- the situation of the player (also read by the scan for its counters). An unknown speed (API missing, no number or a
-- protected value) is treated as "moving": the conservative, smaller budget applies. The check costs one API call and a
-- type test; there is no pcall and no retry.
function perf.isMoving()
    local getSpeed = rawget(_G, "GetUnitSpeed")
    if not getSpeed then
        return false
    end
    local speed = plain(getSpeed("player"))
    if speed == nil then
        return true
    end
    return speed > 0
end

function perf.inCombat()
    local locked = rawget(_G, "InCombatLockdown")
    return locked and locked() and true or false
end

-- The budget in ms for `kind` ("scan", "levels", "background") in the current situation.
function perf.budget(kind)
    local cap = CAP[kind] or CAP.background
    local ms = frameTime()
    local value = math.min(cap, math.max(MIN_MS, 0.6 * ms))
    if ms > 1000 / LOW_FPS then
        value = math.min(value, LOW_FPS_MS)
    end
    if perf.isMoving() then
        value = math.min(value, MOVING_MS)
    end
    local combat = perf.inCombat()
    if combat then
        value = math.min(value, COMBAT_MS)
    end
    -- stability: the budget only changes when the new value differs by more than 20 %
    local previous = lastBudget[kind]
    if previous and math.abs(value - previous) < 0.2 * previous and not combat then
        value = previous
    end
    lastBudget[kind] = value
    return value
end

-- Start of a slice: returns the absolute time (ms) by which the slice should stop, and the budget it was given.
-- What other slices spent in the same frame is deducted (never below FLOOR_MS).
function perf.slice(kind)
    local budget = perf.budget(kind)
    local stamp = GetTime and plain(GetTime()) or 0
    local used = (stamp == lastStamp) and spent or 0
    local available = math.max(FLOOR_MS, budget - used)
    local start = now()
    perf.sliceStart, perf.sliceStamp = start, stamp
    return start + available, budget
end

-- End of a slice: what it used counts against the other slices of the same frame.
function perf.spend(startedAt)
    local stamp = GetTime and plain(GetTime()) or 0
    local used = now() - (startedAt or perf.sliceStart or now())
    if stamp == lastStamp then
        spent = spent + used
    else
        lastStamp, spent = stamp, used
    end
    return used
end

function perf.lastBudget(kind)
    return lastBudget[kind or "scan"]
end
function perf.frameMs()
    return frameMs
end

-- Measurement --------------------------------------------------------------------------------------------------------
local BOUNDS = { 0.1, 0.25, 0.5, 1, 2, 5, 10, 20, 50, 100, 250, 500, 1000 }
local sections, stack, counters = {}, {}, {}
perf.active = false
local startedAt

local function section(name)
    local s = sections[name]
    if not s then
        s = { calls = 0, total = 0, self = 0, max = 0, over1 = 0, over5 = 0, over10 = 0, over50 = 0, hist = {} }
        sections[name] = s
    end
    return s
end

-- Opens a section; call perf.finish(name) at the end. Nothing happens while the measurement is off.
function perf.begin(name)
    if not perf.active then
        return false
    end
    if #stack > 40 then
        stack = {}
    end
    stack[#stack + 1] = { name = name, at = now(), child = 0 }
    return true
end

function perf.finish(name)
    if not perf.active then
        return
    end
    local top = #stack
    while top > 0 and stack[top].name ~= name do
        stack[top] = nil
        top = top - 1
    end -- a skipped finish (error) is dropped
    if top == 0 then
        return
    end
    local frame = stack[top]
    stack[top] = nil
    local elapsed = now() - frame.at
    if stack[top - 1] then
        stack[top - 1].child = stack[top - 1].child + elapsed
    end
    local s = section(name)
    s.calls, s.total, s.self = s.calls + 1, s.total + elapsed, s.self + (elapsed - frame.child)
    if elapsed > s.max then
        s.max = elapsed
    end
    if elapsed > 1 then
        s.over1 = s.over1 + 1
    end
    if elapsed > 5 then
        s.over5 = s.over5 + 1
    end
    if elapsed > 10 then
        s.over10 = s.over10 + 1
    end
    if elapsed > 50 then
        s.over50 = s.over50 + 1
    end
    local bucket = #BOUNDS + 1
    for index, bound in ipairs(BOUNDS) do
        if elapsed <= bound then
            bucket = index
            break
        end
    end
    s.hist[bucket] = (s.hist[bucket] or 0) + 1
end

-- named numbers (items per scan, steps ...): perf.count("scan.entries", n)
function perf.count(name, n)
    if not perf.active then
        return
    end
    counters[name] = (counters[name] or 0) + (n or 1)
end

-- Wraps existing functions while the measurement runs; the original is put back by stop().
local hooked = {}
local function relay(name, ...)
    perf.finish(name)
    return ...
end
local function hook(owner, key, name)
    local original = type(owner) == "table" and owner[key]
    if type(original) ~= "function" then
        return
    end
    for _, entry in ipairs(hooked) do
        if entry.owner == owner and entry.key == key then
            return
        end
    end
    hooked[#hooked + 1] = { owner = owner, key = key, original = original }
    owner[key] = function(...)
        if not perf.active then
            return original(...)
        end
        perf.begin(name)
        return relay(name, original(...))
    end
end

local function targets()
    local function at(path)
        local value = addon
        for part in path:gmatch("[^%.]+") do
            if type(value) ~= "table" then
                return nil
            end
            value = value[part]
        end
        return value
    end
    local list = {
        {
            "financeModel",
            {
                "wealth",
                "book",
                "characterRows",
                "itemRows",
                "history",
                "flow",
                "series",
                "transactions",
                "recent",
                "topItems",
                "expiring",
            },
            "model.",
        },
        { "financeExport", { "build" }, "export." },
        { "fin", { "sort" }, "finance.ui." },
        { "assets", { "overview", "book", "timeOf", "filterRows", "sortRows" }, "assets." },
        { "finance", { "summary", "series", "wealth", "record" }, "finance." },
        { "prices", { "quote", "invalidate", "market" }, "prices." },
        { "prices.levels", { "prepare", "commitFull", "noteSearch" }, "levels." },
        { "inventory", { "scanBags", "scanBank" }, "inventory." },
        { "costing", { "recordLot", "consume", "reserve" }, "costing." },
        { "planner", { "start", "request" }, "planner." },
        { "auctionDetail", { "Show", "Refresh", "Layout" }, "auctionDetail." },
        { "craftProfit", { "calc", "analyze", "cachedRows", "summary" }, "craft." },
        { "craftDetail", { "Show", "Refresh", "Layout" }, "craftDetail." },
    }
    return list, at
end

local function install()
    local list, at = targets()
    for _, group in ipairs(list) do
        local owner = at(group[1])
        for _, key in ipairs(group[2]) do
            hook(owner, key, group[3] .. key)
        end
    end
    -- the refresh after a scan lives on addon itself
    hook(addon, "RefreshShoppingPrices", "scan.refreshShoppingPrices")
end

local function uninstall()
    for _, entry in ipairs(hooked) do
        -- only put the original back when nobody replaced our wrapper in the meantime
        entry.owner[entry.key] = entry.original
    end
    hooked = {}
end

function perf.start()
    if perf.active then
        return false
    end
    perf.active, startedAt = true, GetTime and GetTime() or 0
    stack = {}
    install()
    return true
end

function perf.stop()
    if not perf.active then
        return false
    end
    uninstall()
    perf.active = false
    stack = {}
    perf.duration = (GetTime and GetTime() or 0) - (startedAt or 0)
    return true
end

function perf.reset()
    sections, counters, stack = {}, {}, {}
    startedAt = GetTime and GetTime() or 0
    perf.duration = nil
end

local function percentile(s, p)
    local target, seen = s.calls * p, 0
    for index = 1, #BOUNDS + 1 do
        seen = seen + (s.hist[index] or 0)
        if seen >= target then
            return BOUNDS[index] or s.max
        end
    end
    return s.max
end

-- The report as text (for the copyable window and for the tests).
function perf.report()
    local out = {}
    local function add(line)
        out[#out + 1] = line
    end
    add(
        "ForeverCraft performance (times in ms, measured with debugprofilestop; not a replacement for the client profiler)"
    )
    local running = perf.active and ((GetTime and GetTime() or 0) - (startedAt or 0)) or perf.duration
    add(
        ("measurement: %s%s | fps now %.0f, frame %.1f ms smoothed | background budget now: scan %.1f, other %.1f ms"):format(
            perf.active and "RUNNING" or "stopped",
            running and (", " .. ("%.0f s"):format(running)) or "",
            framerate() or 0,
            frameMs,
            perf.budget("scan"),
            perf.budget("background")
        )
    )
    add(
        "Totals of nested sections include their children; use the 'self' column to add up. P95/P99 are bucket upper bounds."
    )
    local names = {}
    for name in pairs(sections) do
        names[#names + 1] = name
    end
    table.sort(names, function(a, b)
        if sections[a].total ~= sections[b].total then
            return sections[a].total > sections[b].total
        end
        return a < b
    end)
    if #names == 0 then
        add("")
        add("No sections measured yet. /fcperf start, use the addon (finance window, scan, recipes), /fcperf report.")
    else
        add("")
        add(
            ("%-30s %7s %9s %9s %8s %8s %7s %7s %6s %5s %5s %5s"):format(
                "section",
                "calls",
                "total",
                "self",
                "avg",
                "max",
                "P95",
                "P99",
                ">1ms",
                ">5ms",
                ">10",
                ">50"
            )
        )
        for _, name in ipairs(names) do
            local s = sections[name]
            add(
                ("%-30s %7d %9.1f %9.1f %8.3f %8.2f %7.2f %7.2f %6d %5d %5d %5d"):format(
                    name,
                    s.calls,
                    s.total,
                    s.self,
                    s.total / math.max(1, s.calls),
                    s.max,
                    percentile(s, 0.95),
                    percentile(s, 0.99),
                    s.over1,
                    s.over5,
                    s.over10,
                    s.over50
                )
            )
        end
    end
    local keys = {}
    for name in pairs(counters) do
        keys[#keys + 1] = name
    end
    table.sort(keys)
    if #keys > 0 then
        add("")
        for _, name in ipairs(keys) do
            add(("%-30s %d"):format(name, counters[name]))
        end
    end
    local scan = addon.auctionScan and addon.auctionScan.metrics
    add("")
    if scan then
        add("last full scan (always recorded, a few counters per frame):")
        add(
            ("  server wait %.1f s | processing %.1f s (elapsed) | %d reading frames, Lua %.0f ms | commit %.1f ms"):format(
                scan.waited or 0,
                scan.processing or 0,
                scan.frames or 0,
                scan.cpu or 0,
                scan.commit or 0
            )
        )
        add(
            ("  entries %d, distinct items %d, price-level items %d (%d steps, %.0f ms)"):format(
                scan.entries or 0,
                scan.items or 0,
                scan.levelItems or 0,
                scan.levelSteps or 0,
                scan.levelMs or 0
            )
        )
        add(
            ("  per frame: avg %.2f, longest %.2f ms | budget avg %.2f, last %.2f ms | combat/moving frames %d/%d"):format(
                (scan.cpu or 0) / math.max(1, scan.frames or 0),
                scan.maxFrame or 0,
                (scan.budgetSum or 0) / math.max(1, scan.frames or 0),
                scan.lastBudget or 0,
                scan.combatFrames or 0,
                scan.movingFrames or 0
            )
        )
    else
        add("last full scan: none in this session")
    end
    return table.concat(out, "\n")
end

-- Window and slash command
-- ---------------------------------------------------------------------------------------------
local window
local function paint()
    if window then
        window.setReport("ForeverCraft performance", "/fcperf start | stop | reset | report", perf.report())
    end
end

local function show()
    if not addon.CreateReportWindow then
        print(perf.report())
        return
    end
    if not window then
        window = addon.CreateReportWindow({
            width = 760,
            height = 520,
            buttons = {
                {
                    text = "Select all",
                    width = 110,
                    onClick = function(self)
                        self.selectAll()
                    end,
                },
                { text = "Refresh", onClick = paint },
                {
                    text = "Reset",
                    onClick = function()
                        perf.reset()
                        paint()
                    end,
                },
                {
                    text = "Close",
                    onClick = function(self)
                        self:Hide()
                    end,
                },
            },
        })
    end
    paint()
    window:Show()
end

local function say(message)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cffffd200ForeverCraft|r " .. message)
    end
end

-- luacheck: globals SLASH_FCPERF1 SlashCmdList
SLASH_FCPERF1 = "/fcperf"
SlashCmdList.FCPERF = function(message)
    local word = (message or ""):lower():match("^%s*(%S*)")
    if word == "start" then
        say(
            perf.start() and "performance measurement started (off again with /fcperf stop; /reload also ends it)"
                or "already running"
        )
    elseif word == "stop" then
        say(perf.stop() and "performance measurement stopped; /fcperf report shows the result" or "was not running")
    elseif word == "reset" then
        perf.reset()
        say("measurement reset")
    elseif word == "boot" then
        -- measures the next login: switched on at PLAYER_LOGIN, off again after 90 s (the flag is used up at once)
        if ForeverCraftDB then
            ForeverCraftDB.perfBoot = not ForeverCraftDB.perfBoot or nil
        end
        say(
            ForeverCraftDB
                    and ForeverCraftDB.perfBoot
                    and "the next login will be measured for 90 s (/reload or relog), then /fcperf report"
                or "measuring the next login: off"
        )
    else
        show()
    end
end

-- /fcperf boot: the only event this module listens to, and only once
if CreateFrame then
    local boot = CreateFrame("Frame")
    boot:RegisterEvent("PLAYER_LOGIN")
    boot:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        if ForeverCraftDB and ForeverCraftDB.perfBoot then
            ForeverCraftDB.perfBoot = nil
            perf.reset()
            perf.start()
            if C_Timer and C_Timer.After then
                C_Timer.After(90, function()
                    if perf.stop() then
                        say("login measurement finished: /fcperf report")
                    end
                end)
            end
        end
    end)
end
