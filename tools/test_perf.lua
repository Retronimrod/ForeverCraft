-- luacheck: ignore
-- 0.1.229 performance round: the shared budget, the optional measurement (/fcperf) and the full scan under that budget.
-- MOCK ONLY. Usage: lua tools/test_perf.lua   (from the repository root)
local env = assert(loadfile("tools/lib_cost_env.lua"))()
local addon = env.addon
local fails, passes = 0, 0
local NIL = {}
local function check(label, got, want)
    local ok
    if want == NIL then ok = got == nil elseif want == nil then ok = got and true or false else ok = got == want end
    if ok then passes = passes + 1 else fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want))) end
end
local function near(label, got, want, tolerance) check(label .. " (" .. tostring(got) .. ")", math.abs(got - want) <= (tolerance or 0.05), true) end

-- the clock the addon sees is virtual so the tests are exact
local virtual = 0
debugprofilestop = function() return virtual end
local fps, combat, speed, stamp = 60, false, 0, 100
GetFramerate = function() return fps end
InCombatLockdown = function() return combat end
GetUnitSpeed = function() return speed end
GetTime = function() return stamp end
for _, name in ipairs({ "Locale", "Perf", "ClientLocales", "CraftLocales", "GearLocales", "CollectionLocales", "GuideLocales",
    "PlanLocales", "ForeverDataLocales", "Prices", "Materials", "Economy", "Finance", "Assets", "PriceBook", "Costing",
    "CostCapture", "AuctionScan", "AuctionBook" }) do env.load(name) end
addon.modules.init()
local perf = addon.perf
check("the module exists", perf ~= nil)

-- 1. the budget -------------------------------------------------------------------------------------------------------------------------------
local function settle(frames)       -- lets the smoothed frame time follow the given frame rate
    for _ = 1, frames or 60 do stamp = stamp + 1 perf.budget("scan") end
end
settle(80)
near("60 fps: 6 ms (the cap)", perf.budget("scan"), 6, 0.01)
fps = 144 settle(80)
near("144 fps: about 60 % of the 6.9 ms frame (within the 20 % band)", perf.budget("scan"), 0.6 * 1000 / 144, 1.0)
check("... which is below the old fixed 8 ms", perf.budget("scan") < 8)
fps = 30 settle(80)
near("30 fps: the cap, not more", perf.budget("scan"), 6, 0.01)
fps = 15 settle(80)
check("a low frame rate (15 fps) shrinks the budget to 1.5 ms", perf.budget("scan") <= 1.5)
fps = 60 settle(80)
speed = 7
settle(5)
check("moving: at most 2.5 ms", perf.budget("scan") <= 2.5)
speed = 0 settle(5)
combat = true
check("combat: 0.75 ms", perf.budget("scan"), 0.75)
combat = false settle(5)
-- stability: a small wobble of the frame rate does not change the budget
fps = 60 settle(80)
local steady = perf.budget("scan")
fps = 57 settle(3)
check("a small change of the frame rate keeps the budget", perf.budget("scan"), steady)
check("every kind has a cap", perf.budget("levels") <= 5 and perf.budget("background") <= 3)

-- shared per frame: what one slice used is missing for the next slice of the same frame
fps = 60 settle(80)
stamp = stamp + 1
virtual = 1000
local limit1, budget1 = perf.slice("scan")
check("a slice gets its budget", limit1 - 1000, budget1)
virtual = 1000 + 5.5
perf.spend(1000)
local limit2 = perf.slice("levels")
check("the second slice of the same frame gets only the rest (>= the floor)", limit2 - virtual >= 0.299 and limit2 - virtual < 1.0, true)
stamp = stamp + 1
local limit3, budget3 = perf.slice("scan")
check("the next frame starts fresh", limit3 - virtual, budget3)

-- 1b. protected ("secret") client values (0.1.231): never compared, an unknown speed gives the conservative budget -----------
-- A number cannot be made to fail on comparison in plain Lua, so the secret is a sentinel that would read as "standing
-- still" (negative) if it were compared: the conservative answer (moving) proves the protected path was taken.
local SECRET = -123.5
local realSecret = issecretvalue
issecretvalue = function(v) return v == SECRET end
local realGetSpeed = GetUnitSpeed
speed = 0
check("normal speed 0: not moving", perf.isMoving(), false)
speed = 7
check("normal speed 7: moving", perf.isMoving(), true)
speed = SECRET
check("protected speed: treated as moving (conservative)", perf.isMoving(), true)
fps = 60 settle(80)
check("protected speed: the budget is the moving budget", perf.budget("scan") <= 2.5, true)
speed = nil
check("missing speed (nil): conservative", perf.isMoving(), true)
speed = "fast"
check("speed of the wrong type: conservative", perf.isMoving(), true)
GetUnitSpeed = nil
check("no GetUnitSpeed in the client: not moving", perf.isMoving(), false)
GetUnitSpeed = realGetSpeed
speed = 0 settle(5)
-- a protected frame rate and clock never reach a comparison either
fps = SECRET
local okFps = pcall(function() settle(3) end)
check("protected frame rate: no error, smoothed value stays sane", okFps and perf.frameMs() > 0 and perf.frameMs() < 100, true)
fps = 60 settle(80)
local realStamp = GetTime
GetTime = function() return SECRET end
local okSlice = pcall(function() perf.slice("scan") perf.spend() end)
check("protected clock: slice/spend do not fail", okSlice, true)
GetTime = realStamp
check("without issecretvalue (older clients) normal values still work", (function()
    issecretvalue = nil
    speed = 7
    local r = perf.isMoving()
    speed = 0
    return r
end)(), true)
issecretvalue = realSecret

-- 2. the measurement ---------------------------------------------------------------------------------------------------------------------------
check("off by default", perf.active, false)
check("a section costs nothing while off", perf.begin("x"), false)
perf.finish("x")
check("... and records nothing", perf.report():find("x ", 1, true), NIL)
addon.financeModel = { wealth = function() virtual = virtual + 3 return "wealth" end }
local original = addon.financeModel.wealth
check("start", perf.start(), true)
check("start twice is refused", perf.start(), false)
check("the function is wrapped while measuring", addon.financeModel.wealth ~= original)
check("the result passes through unchanged", addon.financeModel.wealth(), "wealth")
perf.begin("outer")
virtual = virtual + 4
perf.begin("inner")
virtual = virtual + 6
perf.finish("inner")
perf.finish("outer")
perf.begin("lost")                       -- never finished (an error in between)
perf.begin("after")
perf.finish("after")
local report = perf.report()
check("the report says it is running", report:find("RUNNING", 1, true) ~= nil)
check("the wrapped function is listed", report:find("model.wealth", 1, true) ~= nil)
local function row(name) return report:match("\n" .. name:gsub("%.", "%%.") .. "%s+(%d+)%s+([%d%.]+)%s+([%d%.]+)") end
local _, totalOuter, selfOuter = row("outer")
check("outer: total includes the inner section", tonumber(totalOuter), 10)
check("outer: self does not", tonumber(selfOuter), 4)
local _, totalInner = row("inner")
check("inner: 6 ms", tonumber(totalInner), 6)
check("an unfinished section does not break the next one", row("after") ~= nil)
perf.count("scan.entries", 5) perf.count("scan.entries", 7)
check("counters add up", perf.report():find("scan.entries%s+12") ~= nil)
check("stop", perf.stop(), true)
check("the original function is back", addon.financeModel.wealth, original)
check("the report says it stopped", perf.report():find("stopped", 1, true) ~= nil)
perf.begin("late")
check("nothing is recorded after stop", perf.report():find("late", 1, true), NIL)
perf.reset()
check("reset clears the sections", perf.report():find("outer", 1, true), NIL)
-- the slash command
local said = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, message) said[#said + 1] = message end }
SlashCmdList.FCPERF("start")
check("/fcperf start", perf.active, true)
SlashCmdList.FCPERF("stop")
check("/fcperf stop", perf.active, false)
check("both confirm in the chat", #said, 2)
check("slash registered", SLASH_FCPERF1, "/fcperf")

-- 3. the full scan under the budget ----------------------------------------------------------------------------------------------------------
local prices = addon.prices
local function makeEntries(total, seed)
    math.randomseed(seed)
    local entries = {}
    for i = 1, total do
        local itemID = 1000 + math.floor(2000 * math.random() ^ 2)
        local count = (math.random() < 0.3) and math.random(2, 50) or 1
        entries[i] = { itemID, count, (50 + math.floor(math.random() ^ 3 * 5000)) * count, (i % 9000 == 0) and "Me" or nil }
    end
    return entries
end
local current
C_AuctionHouse.ReplicateItems = function() end
C_AuctionHouse.GetNumReplicateItems = function() return #current end
C_AuctionHouse.GetReplicateItemInfo = function(index)
    local e = current[index]
    virtual = virtual + 0.0285
    return "x", nil, e[2], nil, nil, nil, nil, 0, nil, e[3], nil, nil, nil, e[4], nil, nil, e[1], true
end
addon.auctionScan.cooldownLeft = function() return 0 end
local function startScan(entries, frameFps, keep)
    if not keep then env.reset() end
    current, fps = entries, frameFps
    addon.auctionScan.open = true
    env.fire("AUCTION_HOUSE_SHOW")
    addon.auctionScan.start()
    env.advance(1)
    env.fire("REPLICATE_ITEM_LIST_UPDATE")
    env.frame(1)
end
local function runScan(entries, frameFps, between)
    startScan(entries, frameFps)
    local frames, longest = 0, 0
    for _ = 1, 100000 do
        local t0 = virtual
        stamp = stamp + 1
        env.frame(1 / frameFps)
        longest = math.max(longest, virtual - t0)
        frames = frames + 1
        if between then between(frames) end
        if addon.auctionScan.run.state == "idle" then break end
    end
    return frames, longest
end
local entries = makeEntries(60000, 229)
local framesSlow, longestSlow = runScan(entries, 144)
local marketA = prices.market(prices.marketKey())
local fullA = marketA.full
check("scan at 144 fps completed", fullA and fullA.total, 60000)
local itemsA, minA = 0, {}
for itemID, unit in pairs(marketA.items) do itemsA = itemsA + 1 minA[itemID] = unit end
local framesFast, longestFast = runScan(entries, 30)
local marketB = prices.market(prices.marketKey())
local itemsB, same = 0, true
for itemID, unit in pairs(marketB.items) do itemsB = itemsB + 1 if minA[itemID] ~= unit then same = false end end
check("the same prices whatever the frame rate", same and itemsA == itemsB, true)
check("the same count of auctions used", marketB.full.auctions, fullA.auctions)
check("a high frame rate uses smaller slices (more frames)", framesSlow > framesFast)
check("no frame of the scan exceeds the cap by more than one check interval", longestSlow <= 6.6 and longestFast <= 6.6)
local m = addon.auctionScan.metrics
check("metrics of the last scan: entries", m and m.entries, 60000)
check("metrics: frames and longest frame", m and m.frames > 0 and m.maxFrame > 0, true)
check("metrics: a commit time", m and m.commit ~= nil and m.commit >= 0)
check("metrics: server wait and processing", m and m.waited ~= nil and m.processing ~= nil)
check("the report shows the last scan", perf.report():find("last full scan (always recorded", 1, true) ~= nil)

-- combat during the scan slows it down but never stops it
local combatEntries = makeEntries(30000, 7)
local framesCalm = runScan(combatEntries, 60)
local framesCombat = runScan(combatEntries, 60, function() combat = true end)
combat = false
check("combat: smaller slices, the scan still finishes", framesCombat > framesCalm and prices.market(prices.marketKey()).full.total == 30000)
check("combat frames are counted", addon.auctionScan.metrics.combatFrames > 0)

-- an interrupted scan (auction house closed) leaves the earlier data untouched
runScan(entries, 60)
local kept = prices.market(prices.marketKey())
local keptAt, keptItems = kept.full.at, kept.items
startScan(makeEntries(40000, 99), 60, true)
stamp = stamp + 1
env.frame(1 / 60)
check("a scan is under way", addon.auctionScan.run.state, "reading")
env.fire("AUCTION_HOUSE_CLOSED")
for _ = 1, 20 do stamp = stamp + 1 env.frame(1 / 60) end
check("closing the auction house ends it", addon.auctionScan.run.state, "idle")
local after = prices.market(prices.marketKey())
check("the earlier complete scan is unchanged", after.full.at == keptAt and after.items == keptItems and after.full.total == 60000, true)
check("the measurement is off again", perf.active, false)

if fails > 0 then print(("%d FAILED, %d ok"):format(fails, passes)) os.exit(1) end
print(("ALL OK (%d checks)  [mock]"):format(passes))
