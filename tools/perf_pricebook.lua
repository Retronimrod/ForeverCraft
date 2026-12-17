-- luacheck: ignore
-- 0.1.227: SYNTHETIC performance test of the full scan with price levels (mock data, plain Lua 5.1, NOT an in-game measurement).
-- Usage: lua tools/perf_pricebook.lua [entries ...]     default: 250000 400000
-- Runs the real AuctionScan replicate path with mock GetReplicateItemInfo and reports CPU time, memory and stored size.
local env = assert(loadfile("tools/lib_cost_env.lua"))()
local addon = env.addon
for _, name in ipairs({ "Locale", "ClientLocales", "CraftLocales", "GearLocales", "CollectionLocales", "GuideLocales",
    "PlanLocales", "ForeverDataLocales", "Prices", "Materials", "Economy", "Finance", "Assets", "PriceBook", "Costing",
    "CostCapture", "AuctionScan", "AuctionBook" }) do env.load(name) end
addon.modules.init()
local prices = addon.prices
debugprofilestop = function() return os.clock() * 1000 end   -- the client has this; the time slices then really split the work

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

local function run(total)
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
        return "x", nil, e[2], nil, nil, nil, nil, 0, nil, e[3], nil, nil, nil, e[4], nil, nil, e[1], true
    end
    addon.auctionScan.open = true
    env.fire("AUCTION_HOUSE_SHOW")
    addon.auctionScan.cooldownLeft = function() return 0 end
    local c0 = os.clock()
    addon.auctionScan.start()
    env.advance(1)
    env.fire("REPLICATE_ITEM_LIST_UPDATE")
    local market
    for _ = 1, 20000 do
        env.advance(0.05)
        market = prices.market(prices.marketKey())
        if market and market.full and market.full.total == total then break end
    end
    local cpu = os.clock() - c0
    if not market then print("scan state", addon.auctionScan.state and addon.auctionScan.state()) end
    local memAfterScan = collectgarbage("count")
    entries = nil
    collectgarbage() collectgarbage()
    local memKept = collectgarbage("count") - memBefore
    local stats = prices.levels.stats()
    local q0 = os.clock()
    local quotes = 0
    for itemID in pairs(wanted) do prices.quote(itemID, 20) quotes = quotes + 1 end
    local quoteMs = (os.clock() - q0) * 1000 / math.max(1, quotes)
    local book = prices.db().markets[prices.marketKey()]
    print(string.format("%d entries: scan finished=%s, cpu %.2f s (mock, plain Lua), peak %.0f MB, kept after GC %.1f MB",
        total, tostring(market.full and market.full.total == total), cpu, memAfterScan / 1024, memKept / 1024))
    print(string.format("   book records: search=%s full=%s levels-in-full-scan=%s, serialised SavedVariables of the market ~ %.0f KB, quote %.3f ms/item over %d items",
        tostring(stats.searchRecords), tostring(stats.fullRecords), tostring(market.full and market.full.levels), serialisedSize(book) / 1024, quoteMs, quotes))
end

local sizes = {}
for _, a in ipairs(arg or {}) do sizes[#sizes + 1] = tonumber(a) end
if #sizes == 0 then sizes = { 250000, 400000 } end
for _, n in ipairs(sizes) do run(n) end
