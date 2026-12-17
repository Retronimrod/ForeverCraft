-- luacheck: ignore
-- 0.1.229 performance round: per-frame cost of the full scan (frames, average, P95, maximum, frames over 5/10/50 ms).
-- SYNTHETIC performance test of the full scan with price levels (mock data, plain Lua 5.1, NOT an in-game measurement).
-- Usage: lua tools/perf_scan.lua [legacy] [entries ...]     default: 10000 100000 250000 400000, frame rates 30/60/144
-- Runs the real AuctionScan replicate path with a mock GetReplicateItemInfo. In the client the call per entry is the
-- expensive part (6.5 s for 227,988 entries = 28.5 us each, confirmed 0.1.222), plain Lua costs about 0.5 us. So the
-- clock the addon sees is VIRTUAL: real Lua time plus API_MS per entry read. The "modelled processing time" is
-- frames x (frame time at the given fps + work of that frame): a model of the scan, not a measurement of the client.
-- "legacy" loads AuctionScan with the 0.1.228 behaviour (fixed 8 ms per frame, clock read every 64 entries).
local env = assert(loadfile("tools/lib_cost_env.lua"))()
local addon = env.addon
local legacy = false
for _, a in ipairs(arg or {}) do if a == "legacy" then legacy = true end end
local API_MS = 0.0285
local virtual = 0
debugprofilestop = function() return os.clock() * 1000 + virtual end   -- the client has this; the time slices then really split the work
for _, name in ipairs({ "Locale", "Perf", "ClientLocales", "CraftLocales", "GearLocales", "CollectionLocales", "GuideLocales",
    "PlanLocales", "ForeverDataLocales", "Prices", "Materials", "Economy", "Finance", "Assets", "PriceBook", "Costing",
    "CostCapture", "AuctionScan", "AuctionBook" }) do
    if legacy and name == "AuctionScan" then
        local h = assert(io.open("ForeverCraft/AuctionScan.lua", "rb")) local src = h:read("*a") h:close()
        local n1, n2
        src, n1 = src:gsub('if perf and clock then limit, budget = perf.slice%("scan"%) end', 'if clock then limit, budget = clock() + 8, 8 end')
        src, n2 = src:gsub("local CHECK_EVERY = 16", "local CHECK_EVERY = 64")
        assert(n1 == 1 and n2 == 1, "legacy patch did not apply")
        assert(loadstring(src, "AuctionScan(legacy)"))("ForeverCraft", addon)
    else env.load(name) end
end
addon.modules.init()
local prices = addon.prices

local function serialisedSize(value, seen)
    local t = type(value)
    if t == "table" then
        seen = seen or {}
        if seen[value] then return 0 end
        seen[value] = true
        local n = 2
        for k, v in pairs(value) do n = n + serialisedSize(k, seen) + serialisedSize(v, seen) + 2 end
        return n
    elseif t == "string" then return #value + 2
    else return #tostring(value) end
end

local function run(total, fps, label)
    GetFramerate = function() return fps end
    env.reset()
    collectgarbage() collectgarbage()
    local memBefore = collectgarbage("count")
    math.randomseed(227)
    local items = 7248
    local entries, wanted = {}, {}
    for i = 1, total do
        local itemID = 1000 + math.floor(items * (math.random() ^ 2))   -- skewed: few items have many auctions
        local count = (math.random() < 0.27) and math.random(2, 200) or 1
        local unit = 50 + math.floor(math.random() ^ 3 * 5000)
        entries[i] = { itemID, count, unit * count, (i % 114000 == 0) and "Own" or nil }
    end
    for i = 1, 400 do wanted[1000 + math.floor(items * (math.random() ^ 2))] = 1 end
    ForeverCraftShopping = { [999] = { items = wanted } }
    C_AuctionHouse.ReplicateItems = function() end
    C_AuctionHouse.GetNumReplicateItems = function() return #entries end
    C_AuctionHouse.GetReplicateItemInfo = function(index)
        local e = entries[index]
        virtual = virtual + API_MS
        return "x", nil, e[2], nil, nil, nil, nil, 0, nil, e[3], nil, nil, nil, e[4], nil, nil, e[1], true
    end
    addon.auctionScan.open = true
    env.fire("AUCTION_HOUSE_SHOW")
    addon.auctionScan.cooldownLeft = function() return 0 end
    addon.auctionScan.start()
    env.advance(1)
    env.fire("REPLICATE_ITEM_LIST_UPDATE")
    env.frame(1)                        -- the quiet period ends; the first chunk is read right away
    local frames, market, total_cpu, modelled = {}, nil, 0, 0
    local step = 1 / fps
    for _ = 1, 400000 do
        local t0 = debugprofilestop()
        env.frame(step)
        local dt = debugprofilestop() - t0
        if dt > 0.05 then modelled = modelled + 1000 * step + dt end
        frames[#frames + 1] = dt
        total_cpu = total_cpu + dt
        market = prices.market(prices.marketKey())
        if market and market.full and market.full.total == total and not addon.auctionScan.busy then
            if addon.auctionScan.run.state == "idle" then break end
        end
    end
    local worked = {}
    for _, dt in ipairs(frames) do if dt > 0.05 then worked[#worked + 1] = dt end end
    table.sort(worked)
    local function at(p) return worked[math.max(1, math.ceil(#worked * p))] or 0 end
    local over = function(limit) local n = 0 for _, dt in ipairs(worked) do if dt > limit then n = n + 1 end end return n end
    local m = addon.auctionScan.metrics
    if m then print(string.format("    last scan record: commit %.1f ms (Lua, incl. the first slice of price levels), price levels %d items in %d slices %.0f ms, frames %d, longest frame %.2f ms",
        m.commit or -1, m.levelItems or 0, m.levelSteps or 0, m.levelMs or 0, m.frames, m.maxFrame)) end
    local memAfterScan = collectgarbage("count")
    entries = nil
    collectgarbage() collectgarbage()
    local memKept = collectgarbage("count") - memBefore
    print(string.format("%s %7d entries @%3d fps: ok=%s | modelled %.1f s | work %.0f ms in %d frames (avg %.2f, P95 %.2f, P99 %.2f, max %.2f ms) | >1ms %d >5ms %d >10ms %d >50ms %d | peak %.0f MB, kept %.1f MB",
        label or "", total, fps, tostring(market and market.full and market.full.total == total), modelled / 1000, total_cpu, #worked, total_cpu / math.max(1, #worked),
        at(0.95), at(0.99), worked[#worked] or 0, over(1), over(5), over(10), over(50), memAfterScan / 1024, memKept / 1024))
end

local sizes = {}
for _, a in ipairs(arg or {}) do if tonumber(a) then sizes[#sizes + 1] = tonumber(a) end end
if #sizes == 0 then sizes = { 10000, 100000, 250000, 400000 } end
print(("full scan on the MOCK, %s code path, API cost %.1f us per entry modelled (NOT in-game numbers; the server wait is not part of it)"):format(legacy and "LEGACY 0.1.228" or "0.1.229", API_MS * 1000))
for _, n in ipairs(sizes) do
    for _, fps in ipairs({ 30, 60, 144 }) do run(n, fps, arg and arg.label) end
end
