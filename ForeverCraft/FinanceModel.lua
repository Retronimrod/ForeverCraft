local _, addon = ...

-- Calculation layer of the finance window (0.1.229). No frames here. Every figure the pages show comes from this file,
-- and it calls the existing sources only: addon.assets.overview for wealth (Assets.lua, the one wealth calculation of
-- 0.1.225), addon.assets.book for the own auctions (AuctionBook.lua / Costing.lua), addon.finance for money flow
-- (Finance.lua). It stores nothing and invents nothing: it caches results until the data changes.
--
-- A "scope" is what the player selected: { selected = "*all" | character key, period = key, custom = "dd.mm.yyyy -
-- dd.mm.yyyy", method = valuation method }. Overview, wealth and my auctions all ask for the same scope, so the same
-- data and settings always give the same figures.

local finance, inventory, assets = addon.finance, addon.inventory, addon.assets
local M = {}
addon.financeModel = M

M.ALL = "*all"
M.PERIODS = { "24h", "7d", "30d", "month", "lastMonth", "year", "all", "custom" }
local TTL = 30

-- Caching ---------------------------------------------------------------------------------------------------------
local cache, version, listeners = {}, 0, {}
local function now()
    return time()
end

function M.invalidate()
    version = version + 1
    cache = {}
    for _, fn in ipairs(listeners) do
        fn()
    end
end
function M.version()
    return version
end
function M.onChange(fn)
    listeners[#listeners + 1] = fn
end

local function cached(kind, key, build, ttl)
    local slot = cache[kind]
    if not slot then
        slot = {}
        cache[kind] = slot
    end
    local entry = slot[key]
    if entry and (not ttl or now() - entry.at < ttl) then
        return entry.value
    end
    local value = build()
    slot[key] = { value = value, at = now() }
    return value
end

-- Characters and keys -------------------------------------------------------------------------------------------------
function M.allKeys()
    local keys, seen = {}, {}
    for _, key in ipairs(inventory.characterKeys and inventory.characterKeys() or {}) do
        keys[#keys + 1] = key
        seen[key] = true
    end
    for key in pairs(finance.db().characters) do
        if not seen[key] then
            keys[#keys + 1] = key
        end
    end
    table.sort(keys)
    return keys
end

function M.keysFor(selected)
    if selected ~= M.ALL then
        return { selected }
    end
    return M.allKeys()
end

function M.moneyOf(key)
    local character = inventory.db().characters[key]
    local entry = finance.db().characters[key]
    if key == inventory.currentKey() and GetMoney then
        return GetMoney()
    end
    return (entry and entry.lastMoney) or (character and character.money) or 0
end

-- One entry per known character for the character selection: name, level, class, realm, available gold.
function M.characters()
    local list = {}
    local realms, names = {}, {}
    for _, key in ipairs(M.allKeys()) do
        local character = inventory.db().characters[key]
        local name = character and character.name or key
        names[name] = (names[name] or 0) + 1
        list[#list + 1] = {
            key = key,
            name = name,
            level = character and character.level,
            class = character and character.class,
            realm = character and character.realm,
            money = M.moneyOf(key),
            current = key == inventory.currentKey(),
        }
    end
    for _, entry in ipairs(list) do
        entry.ambiguous = names[entry.name] > 1
        realms[entry.realm or ""] = true
    end
    local count = 0
    for _ in pairs(realms) do
        count = count + 1
    end
    for _, entry in ipairs(list) do
        entry.showRealm = entry.ambiguous or count > 1
    end
    return list
end

-- Periods -------------------------------------------------------------------------------------------------------------
function M.range(period, custom)
    local current = now()
    local today = date("*t", current)
    local function at(y, m, d)
        return time({ year = y, month = m, day = d, hour = 0 })
    end
    if period == "24h" then
        return { from = current - 86400, to = current }
    end
    if period == "7d" then
        return { from = current - 7 * 86400, to = current }
    end
    if period == "30d" then
        return { from = current - 30 * 86400, to = current }
    end
    if period == "month" then
        return { from = at(today.year, today.month, 1), to = current }
    end
    if period == "lastMonth" then
        local y, m = today.year, today.month - 1
        if m == 0 then
            y, m = y - 1, 12
        end
        return { from = at(y, m, 1), to = at(today.year, today.month, 1) - 1 }
    end
    if period == "year" then
        return { from = at(today.year, 1, 1), to = current }
    end
    if period == "custom" and custom then
        local d1, m1, y1, d2, m2, y2 = custom:match("(%d+)%.(%d+)%.(%d+)%s*%-%s*(%d+)%.(%d+)%.(%d+)")
        if d1 then
            return {
                from = at(tonumber(y1), tonumber(m1), tonumber(d1)),
                to = at(tonumber(y2), tonumber(m2), tonumber(d2)) + 86399,
                valid = true,
            }
        end
    end
    local first = current
    for _, entry in pairs(finance.db().characters) do
        for day in pairs(entry.daily) do
            local y, m, d = day:match("^(%d+)-(%d+)-(%d+)$")
            if y then
                first = math.min(first, at(tonumber(y), tonumber(m), tonumber(d)))
            end
        end
    end
    return { from = first, to = current }
end

-- text of a custom range that does not parse (the page shows a hint instead of silently using "all")
function M.customValid(custom)
    return custom ~= nil and custom:match("^%s*%d+%.%d+%.%d+%s*%-%s*%d+%.%d+%.%d+%s*$") ~= nil
end

local function scopeKey(scope)
    return table.concat(M.keysFor(scope.selected), ",")
        .. "|"
        .. tostring(scope.period)
        .. "|"
        .. tostring(scope.custom or "")
        .. "|"
        .. tostring(scope.method)
end
M.scopeKey = scopeKey

-- Wealth: the one calculation
-- ---------------------------------------------------------------------------------------------
-- total = cash + valued bags + valued bank + expected NET value of active auctions + proceeds on their way + sale money
-- in the mailbox + other mailbox money. The gross auction value, the fee, the deposit and the capital tied up are shown
-- next to it but are never part of the sum (assets.overview marks each row with inTotal).
function M.wealth(scope)
    return cached("wealth", scopeKey(scope), function()
        local keys = M.keysFor(scope.selected)
        local data = assets.overview(keys, scope.method)
        local unvalued = 0
        for _, key in ipairs(keys) do
            unvalued = unvalued + (finance.wealth(key, scope.method).unvalued or 0)
        end
        local result = {
            keys = keys,
            data = data,
            byId = data.byId,
            rows = data.rows,
            total = data.total,
            partial = data.unknownParts > 0,
            unknownParts = data.unknownParts,
            flags = data.flags,
            unvalued = unvalued,
        }
        for _, entry in ipairs(data.rows) do
            if entry.inTotal and entry.value and data.total > 0 then
                entry.share = entry.value / data.total
            end
        end
        return result
    end, TTL)
end

-- the figures of the own auctions (same rows as the overview): nil when the list was never read
function M.book(scope)
    return cached("book", table.concat(M.keysFor(scope.selected), ","), function()
        local book, totals = assets.book(M.keysFor(scope.selected), nil, now())
        return { book = book, totals = totals }
    end, TTL)
end

-- Per character: every part of the total, so the table adds up to the overview of "all characters".
function M.characterRows(scope)
    return cached("characters", scopeKey(scope), function()
        local rows = {}
        for _, key in ipairs(M.keysFor(M.ALL)) do
            local data = assets.overview({ key }, scope.method)
            local byId = data.byId
            local character = inventory.db().characters[key]
            local function value(id)
                return byId[id] and byId[id].value
            end
            local mail = value("mailSold") ~= nil or value("mailOther") ~= nil or value("pending") ~= nil
            local post = mail and ((value("pending") or 0) + (value("mailSold") or 0) + (value("mailOther") or 0))
                or nil
            rows[#rows + 1] = {
                key = key,
                name = character and character.name or key,
                level = character and character.level,
                class = character and character.class,
                realm = character and character.realm,
                money = value("money"),
                bags = value("bags"),
                bank = value("bank"),
                auctions = value("auctionNet"),
                post = post,
                total = data.total,
                unknownParts = data.unknownParts,
            }
        end
        return rows
    end, TTL)
end

-- Items of bags and bank with their values
-- -----------------------------------------------------------------------------------
function M.itemRows(scope)
    return cached("items", scopeKey(scope), function()
        local rows = {}
        local function add(key, item, where)
            local unit = finance.unitValue(item.link, scope.method, item.bound)
            local count = item.count or 1
            local classID = C_Item
                and C_Item.GetItemInfoInstant
                and select(6, C_Item.GetItemInfoInstant(item.id or item.link))
            rows[#rows + 1] = {
                key = key,
                id = item.id,
                link = item.link,
                count = count,
                unit = unit,
                total = unit and unit * count or nil,
                where = where,
                quality = item.quality or -1,
                classID = classID,
                bound = item.bound,
                name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(item.id))
                    or (item.link and item.link:match("%[(.-)%]"))
                    or tostring(item.id),
            }
        end
        for _, key in ipairs(M.keysFor(scope.selected)) do
            local character = inventory.db().characters[key]
            for _, item in ipairs(character and character.bags or {}) do
                add(key, item, "bags")
            end
            for _, item in ipairs(finance.bankItems(character)) do
                add(key, item, "bank")
            end
        end
        return rows
    end, TTL)
end

-- filter: { where = "bags"|"bank", quality = n, classID = n, unpriced = true, text = "lower case" }
function M.filterItems(rows, filter)
    local result = {}
    filter = filter or {}
    for _, row in ipairs(rows) do
        local ok = true
        if filter.where and row.where ~= filter.where then
            ok = false
        end
        if ok and filter.quality and filter.quality >= 0 and row.quality ~= filter.quality then
            ok = false
        end
        if ok and filter.classID and row.classID ~= filter.classID then
            ok = false
        end
        if ok and filter.unpriced and row.unit ~= nil then
            ok = false
        end
        if ok and filter.text and filter.text ~= "" and not row.name:lower():find(filter.text, 1, true) then
            ok = false
        end
        if ok then
            result[#result + 1] = row
        end
    end
    return result
end

-- History points
-- -----------------------------------------------------------------------------------------------------------
-- Several characters are summed with each one's latest snapshot so far. The snapshots hold cash, bags and bank as they
-- were at that time; the auction part is NOT added afterwards (no invented history).
function M.history(scope, view)
    return cached("history", scopeKey(scope) .. "|" .. tostring(view), function()
        local keys, period = M.keysFor(scope.selected), M.range(scope.period, scope.custom)
        local perCharacter, times = {}, {}
        for _, key in ipairs(keys) do
            local entry = finance.db().characters[key]
            perCharacter[key] = entry and entry.snapshots or {}
            for _, s in ipairs(perCharacter[key]) do
                if s.t >= period.from and s.t <= period.to then
                    times[#times + 1] = s.t
                end
            end
        end
        table.sort(times)
        local function valueOf(s)
            if view == "money" then
                return s.money
            end
            if view == "bags" then
                return s.bags
            end
            if view == "bank" then
                return s.bank
            end
            return s.money + s.bags + s.bank
        end
        local points, cursor = {}, {}
        for _, key in ipairs(keys) do
            cursor[key] = 0
        end
        local last
        for _, t in ipairs(times) do
            if t ~= last then
                last = t
                local total = 0
                for _, key in ipairs(keys) do
                    local list = perCharacter[key]
                    local index = cursor[key]
                    while list[index + 1] and list[index + 1].t <= t do
                        index = index + 1
                    end
                    cursor[key] = index
                    if list[index] then
                        total = total + valueOf(list[index])
                    end
                end
                points[#points + 1] = { t = t, v = total }
            end
        end
        return points
    end, 300)
end

-- Money flow
-- -----------------------------------------------------------------------------------------------------------------
function M.flow(scope)
    return cached("flow", scopeKey(scope), function()
        local keys, period = M.keysFor(scope.selected), M.range(scope.period, scope.custom)
        local summary = finance.summary(keys, period)
        local days = math.max(1, (period.to - period.from) / 86400)
        local result = {
            summary = summary,
            period = period,
            days = days,
            keys = keys,
            income = summary.totalIncome,
            expense = summary.totalExpense,
            net = summary.net,
            perDayIncome = summary.totalIncome / days,
            perDayExpense = summary.totalExpense / days,
            perDayNet = summary.net / days,
        }
        local bestIn, bestOut
        for _, key in ipairs(keys) do
            local entry = finance.db().characters[key]
            for _, tx in ipairs(entry and entry.transactions or {}) do
                if tx.t >= period.from and tx.t <= period.to and not finance.neutral[finance.category(tx)] then
                    if tx.a > 0 and (not bestIn or tx.a > bestIn.tx.a) then
                        bestIn = { tx = tx, key = key }
                    end
                    if tx.a < 0 and (not bestOut or tx.a < bestOut.tx.a) then
                        bestOut = { tx = tx, key = key }
                    end
                end
            end
        end
        result.largestIn, result.largestOut = bestIn, bestOut
        local function top(values)
            local best, bestValue
            for category, amount in pairs(values) do
                if not bestValue or amount > bestValue or (amount == bestValue and category < best) then
                    best, bestValue = category, amount
                end
            end
            return best, bestValue
        end
        result.topIncome, result.topIncomeValue = top(summary.income)
        result.topExpense, result.topExpenseValue = top(summary.expense)
        return result
    end, TTL)
end

function M.series(scope)
    return cached("series", scopeKey(scope), function()
        local series, step = finance.series(M.keysFor(scope.selected), M.range(scope.period, scope.custom))
        return { series = series, step = step }
    end, TTL)
end

-- Transactions
-- ----------------------------------------------------------------------------------------------------------------
-- Running balance of one character: only when the saved transactions are complete (their sum equals the stored sum),
-- so a
-- pruned history never shows a made-up balance.
local function computeBalances(key)
    local entry = finance.db().characters[key]
    if not entry or entry.base == nil then
        return nil
    end
    local sum = 0
    for _, tx in ipairs(entry.transactions) do
        sum = sum + tx.a
    end
    if sum ~= (entry.sum or 0) then
        return nil
    end
    local result, running = {}, entry.base
    for _, tx in ipairs(entry.transactions) do
        running = running + tx.a
        result[tx] = running
    end
    return result
end

-- kept per data version (false = the bookings are not complete); the map is only built when a balance is asked for
local function balances(key)
    return cached("balances", key, function()
        return computeBalances(key) or false
    end) or nil
end

-- a booking row; its balance is looked up when it is read (50,000 rows do not each cost a table entry up front)
local rowMeta = {
    __index = function(row, field)
        if field ~= "saldo" then
            return nil
        end
        local map = balances(row.key)
        return map and map[row.tx] or nil
    end,
}
local function newRow(tx, key)
    return setmetatable({ tx = tx, key = key, t = tx.t, a = tx.a }, rowMeta)
end

local function baseTransactions(scope)
    return cached("transactions", scopeKey(scope), function()
        local keys, period = M.keysFor(scope.selected), M.range(scope.period, scope.custom)
        -- newest first. Every character keeps its bookings in the order they happened (oldest first), so each list
        -- is read
        -- backwards and the lists are merged pairwise; only a list that is not in order is sorted. This replaces one
        -- sort
        -- of all bookings (about 150 ms for 50,000) by a linear pass.
        local function before(a, b)
            if a.t ~= b.t then
                return a.t > b.t
            end
            return tostring(a.key) < tostring(b.key)
        end
        local lists = {}
        for _, key in ipairs(keys) do
            local entry = finance.db().characters[key]
            local source = entry and entry.transactions or {}
            local list, ordered, last = {}, true, nil
            for index = #source, 1, -1 do
                local tx = source[index]
                if last and tx.t > last then
                    ordered = false
                end
                last = tx.t
                if tx.t >= period.from and tx.t <= period.to then
                    list[#list + 1] = newRow(tx, key)
                end
            end
            if not ordered then
                table.sort(list, before)
            end
            if #list > 0 then
                lists[#lists + 1] = list
            end
        end
        while #lists > 1 do
            local merged = {}
            for index = 1, #lists, 2 do
                local left, right = lists[index], lists[index + 1]
                if not right then
                    merged[#merged + 1] = left
                else
                    local result, i, j, nl, nr = {}, 1, 1, #left, #right
                    while i <= nl and j <= nr do
                        if before(right[j], left[i]) then
                            result[#result + 1] = right[j]
                            j = j + 1
                        else
                            result[#result + 1] = left[i]
                            i = i + 1
                        end
                    end
                    for k = i, nl do
                        result[#result + 1] = left[k]
                    end
                    for k = j, nr do
                        result[#result + 1] = right[k]
                    end
                    merged[#merged + 1] = result
                end
            end
            lists = merged
        end
        return lists[1] or {}
    end, TTL)
end

local function characterName(key)
    local character = inventory.db().characters[key]
    return character and character.name or key
end
M.characterName = characterName

-- filter: { kind = "all"|"income"|"expense"|"other", category, text (lower case), min, max (copper, absolute amount) }
-- The filtered list is kept per (data, scope, filter): the pages, the counters and the export ask for the same lists
-- again and
-- again. Callers get their own array (they sort it); the rows are shared and must not be changed.
local filteredKept = 0
local function filtered(scope, filter)
    local signature = table.concat({
        scopeKey(scope),
        filter.kind or "",
        filter.category or "",
        filter.text or "",
        filter.min or "",
        filter.max or "",
    }, "|")
    local slot = cache.filtered
    if not slot or slot.version ~= version or filteredKept > 8 then
        slot = { version = version, entries = {} }
        cache.filtered, filteredKept = slot, 0
    end
    local entry = slot.entries[signature]
    if entry and now() - entry.at < TTL then
        return entry.list
    end
    local list = M.buildTransactions(scope, filter)
    slot.entries[signature] = { list = list, at = now() }
    filteredKept = filteredKept + 1
    return list
end

function M.transactions(scope, filter)
    local source = filtered(scope, filter or {})
    local copy = {}
    for index = 1, #source do
        copy[index] = source[index]
    end
    return copy
end

-- how many bookings match (no copy)
function M.count(scope, filter)
    return #filtered(scope, filter or {})
end

function M.buildTransactions(scope, filter)
    filter = filter or {}
    local label = M.categoryLabel or function(category)
        return category
    end
    local prefixCache = {}
    local spaced = filter.text and filter.text:find(" ", 1, true) ~= nil
    local result = {}
    for _, row in ipairs(baseTransactions(scope)) do
        local tx = row.tx
        local category = finance.category(tx)
        local neutral = finance.neutral[category]
        local ok = true
        local kind = filter.kind or "all"
        if kind == "income" then
            ok = tx.a > 0 and not neutral
        elseif kind == "expense" then
            ok = tx.a < 0 and not neutral
        elseif kind == "other" then
            ok = category == "otherIncome" or category == "otherExpense" or neutral ~= nil
        end
        if ok and filter.category and category ~= filter.category then
            ok = false
        end
        local amount = math.abs(tx.a)
        if ok and filter.min and amount < filter.min then
            ok = false
        end
        if ok and filter.max and amount > filter.max then
            ok = false
        end
        if ok and filter.text and filter.text ~= "" then
            -- the text is searched in "character category description"; the first two parts are kept per pair, so
            -- only the
            -- description is lowered per booking (a match across the parts needs a space in the search text)
            local prefixes = prefixCache[row.key]
            if not prefixes then
                prefixes = {}
                prefixCache[row.key] = prefixes
            end
            local prefix = prefixes[category]
            if not prefix then
                prefix = (characterName(row.key) .. " " .. label(category) .. " "):lower()
                prefixes[category] = prefix
            end
            local description = (tx.d or ""):lower()
            ok = prefix:find(filter.text, 1, true) ~= nil or description:find(filter.text, 1, true) ~= nil
            if not ok and spaced then
                ok = (prefix .. description):find(filter.text, 1, true) ~= nil
            end
        end
        if ok then
            row.category, row.name = category, characterName(row.key)
            result[#result + 1] = row
        end
    end
    return result
end

-- Status of the data
-- --------------------------------------------------------------------------------------------------------------
function M.priceSource()
    local prices = addon.prices
    if not prices then
        return nil
    end
    for _, source in ipairs(prices.order()) do
        if
            prices.enabled(source)
            and prices.available(source)
            and (source ~= "ForeverCraft" or (prices.market(prices.marketKey()) or {}).full)
        then
            return source
        end
    end
end
addon.PriceSourceName = M.priceSource

-- Age of the newest stored data of the selected characters (inventory, bank)
function M.dataTime(keys)
    local newest = 0
    for _, key in ipairs(keys) do
        local character = inventory.db().characters[key]
        newest = math.max(
            newest,
            character and character.bagsAt or 0,
            character and character.bank and character.bank.at or 0
        )
    end
    return newest > 0 and newest or nil
end

-- Items of the lists for the lower area of the overview
-- --------------------------------------------------------------------
function M.expiring(scope, limit)
    local entry = M.book(scope)
    local list = {}
    for _, row in ipairs(entry.book and entry.book.rows or {}) do
        if row.state == "active" and row.soon then
            list[#list + 1] = row
        end
    end
    table.sort(list, function(a, b)
        return (a.left or 0) < (b.left or 0)
    end)
    while #list > (limit or 3) do
        list[#list] = nil
    end
    return list
end

function M.topItems(scope, limit)
    local rows = {}
    for _, row in ipairs(M.itemRows(scope)) do
        if row.total then
            rows[#rows + 1] = row
        end
    end
    table.sort(rows, function(a, b)
        return a.total > b.total
    end)
    while #rows > (limit or 3) do
        rows[#rows] = nil
    end
    return rows
end

function M.recent(scope, limit)
    -- the newest bookings without building the list of all of them: one pointer per character, read backwards
    limit = limit or 5
    local period = M.range(scope.period, scope.custom)
    local heads = {}
    for _, key in ipairs(M.keysFor(scope.selected)) do
        local entry = finance.db().characters[key]
        if entry and entry.transactions then
            heads[#heads + 1] = { key = key, list = entry.transactions, at = #entry.transactions }
        end
    end
    local result = {}
    while #result < limit do
        local best
        for _, head in ipairs(heads) do
            -- skip what is neutral (transfers, deposits) or outside the period
            while head.at > 0 do
                local tx = head.list[head.at]
                if tx.t > period.to or finance.neutral[finance.category(tx)] then
                    head.at = head.at - 1
                elseif tx.t < period.from then
                    head.at = 0
                else
                    break
                end
            end
            if head.at > 0 then
                local tx = head.list[head.at]
                if
                    not best
                    or tx.t > best.list[best.at].t
                    or (tx.t == best.list[best.at].t and tostring(head.key) < tostring(best.key))
                then
                    best = head
                end
            end
        end
        if not best then
            break
        end
        local tx = best.list[best.at]
        best.at = best.at - 1
        local row = newRow(tx, best.key)
        row.category, row.name = finance.category(tx), characterName(best.key)
        result[#result + 1] = row
    end
    return result
end

-- Invalidation: any change of the saved data drops the caches; the pages repaint on demand
-- ---------------------------------------
do
    local previous = finance.onChange
    finance.onChange = function(...)
        if previous then
            previous(...)
        end
        M.invalidate()
    end
    if inventory.onChange then
        inventory.onChange(function()
            M.invalidate()
        end)
    end
    local prices = addon.prices
    if prices and prices.invalidate then
        local original = prices.invalidate
        prices.invalidate = function(...)
            M.invalidate()
            return original(...)
        end
    end
end
