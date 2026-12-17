-- luacheck: ignore
-- 0.1.229 performance round: before/after of the algorithms that were changed, on the same data in the same process.
-- MOCK ONLY (plain Lua CPU time, os.clock, 1 ms resolution on Windows): these are NOT in-game numbers. The "before"
-- variants are copies of the 0.1.229 first-build code, the "after" variants call the real addon functions.
-- Usage: lua tools/perf_ab.lua [bookings per character]   (default 10000, 5 characters = 50,000 bookings; 7 runs, median)
local H = assert(loadfile("tools/lib_finance_env.lua"))({ screen = { 1920, 1080 } })
local model, finance, K = H.model, H.finance, H.addon.fin
local perCharacter = tonumber((arg or {})[1]) or 10000
H.fixture({ characters = 5, transactions = perCharacter, items = 20, days = 365 })
local scope = { selected = model.ALL, period = "all", method = "best", custom = "" }
local RUNS = 7

local function median(list) table.sort(list) return list[math.ceil(#list / 2)], list[1], list[#list] end
local function measure(fn, setup)
    local times = {}
    for run = 1, RUNS do
        if setup then setup() end
        collectgarbage() collectgarbage()
        local start = os.clock()
        fn()
        times[#times + 1] = (os.clock() - start) * 1000
    end
    return median(times)
end
local function line(name, before, after)
    print(("%-46s before %8.1f ms (min %.0f, max %.0f) | after %8.1f ms (min %.0f, max %.0f) | x%.1f"):format(name,
        before[1], before[2], before[3], after[1], after[2], after[3], before[1] / math.max(after[1], 0.5)))
end
local function pack(a, b, c) return { a, b, c } end

local total = 0
for _, entry in pairs(finance.db().characters) do total = total + #entry.transactions end
print(("A/B on the MOCK, %d bookings, %d characters, median of %d runs (NOT in-game numbers)"):format(total, 5, RUNS))

-- 1. sorting by a computed key (category label): the key was read twice per comparison -----------------------------------------
local rows = model.transactions(scope, {})
local function legacySort(list, getter, descending)
    local order = {}
    for index, row in ipairs(list) do order[row] = index end
    table.sort(list, function(a, b)
        local x, y = getter(a), getter(b)
        if x == nil or y == nil then
            if x == nil and y == nil then return order[a] < order[b] end
            return x ~= nil
        end
        if x == y then return order[a] < order[b] end
        if descending then return x > y end
        return x < y
    end)
    return list
end
local getter = function(r) return K.categoryLabel(r.category):lower() end
local function copyRows() local c = {} for i = 1, #rows do c[i] = rows[i] end return c end
local copy
local b1 = pack(measure(function() legacySort(copy, getter, false) end, function() copy = copyRows() end))
local memo = {}
local memoGetter = function(r)       -- as FinanceFlow keeps the lowered labels
    local label = K.categoryLabel(r.category)
    local lowerLabel = memo[label]
    if not lowerLabel then lowerLabel = label:lower() memo[label] = lowerLabel end
    return lowerLabel
end
local a1 = pack(measure(function() K.sort(copy, memoGetter, false) end, function() copy = copyRows() end))
line("sort by category label", b1, a1)

-- 2. the list of all bookings, newest first: one sort of everything against a merge of the ordered lists -------------------------
local function legacyBase()
    local list = {}
    for _, key in ipairs(model.allKeys()) do
        local entry = finance.db().characters[key]
        local sum = 0                       -- the old code built the running balance of every character up front
        for _, tx in ipairs(entry.transactions) do sum = sum + tx.a end
        local map, running = {}, entry.base or 0
        if sum == (entry.sum or 0) then for _, tx in ipairs(entry.transactions) do running = running + tx.a map[tx] = running end end
        for _, tx in ipairs(entry.transactions) do list[#list + 1] = { tx = tx, key = key, t = tx.t, a = tx.a, saldo = map[tx] } end
    end
    table.sort(list, function(a, b)
        if a.t ~= b.t then return a.t > b.t end
        return tostring(a.key) < tostring(b.key)
    end)
    return list
end
local b2 = pack(measure(legacyBase))
local a2 = pack(measure(function() model.transactions(scope, {}) end, function() model.invalidate() end))
line("all bookings newest first (cold)", b2, a2)

-- 3. the same list asked again (pages, counters, export) ----------------------------------------------------------------------
model.invalidate()
model.transactions(scope, {})
local b3 = pack(measure(function() model.buildTransactions(scope, {}) end))
local a3 = pack(measure(function() model.transactions(scope, {}) end))
line("the same list asked a second time", b3, a3)
local c3b = pack(measure(function() return #model.buildTransactions(scope, {}) end))
local c3a = pack(measure(function() return model.count(scope, {}) end))
line("only the number of bookings", c3b, c3a)

-- 4. the five newest bookings (overview) ----------------------------------------------------------------------------------------
local function legacyRecent()
    local result = {}
    for _, row in ipairs(model.buildTransactions(scope, { kind = "all" })) do
        if not finance.neutral[row.category] then
            result[#result + 1] = row
            if #result >= 5 then break end
        end
    end
    return result
end
local b4 = pack(measure(legacyRecent, function() model.invalidate() end))
local a4 = pack(measure(function() model.recent(scope, 5) end, function() model.invalidate() end))
line("five newest bookings (overview, cold)", b4, a4)

-- 5. text search ------------------------------------------------------------------------------------------------------------------
local function legacySearch(text)
    local label = model.categoryLabel or function(category) return category end
    local result = {}
    for _, row in ipairs(rows) do
        local haystack = (model.characterName(row.key) .. " " .. label(finance.category(row.tx)) .. " " .. (row.tx.d or "")):lower()
        if haystack:find(text, 1, true) then result[#result + 1] = row end
    end
    return result
end
model.transactions(scope, {})
local b5 = pack(measure(function() legacySearch("booking 17") end))
local a5 = pack(measure(function() model.buildTransactions(scope, { text = "booking 17" }) end))   -- includes the pass over the cached base list
line("text search (uncached)", b5, a5)
