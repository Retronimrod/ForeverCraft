local _, addon = ...
-- luacheck: read_globals GetInboxItem

-- Purchases that are still on their way (0.1.229 bugfix). The shopping list, the materials table, the plan tabs and
-- the tooltips ask addon.InTransit(itemID) how many pieces of a confirmed auction purchase have not reached the
-- bags; that amount lowers what is still to buy. It must only ever count what can really still arrive, so every
-- amount has a state:
--   mail      seen in the mailbox by a read (the mail exists until it is taken, at most 30 days)
--   expected  bought, not seen in the mailbox (yet): counts for EXPECT seconds after ITS OWN purchase, then it
--             is "stale"
--   stale     recorded earlier, can no longer be confirmed: kept only to explain it, NEVER subtracted from the need
-- A complete mailbox read is the truth: what is not in it and was bought more than GRACE ago is gone (taken,
-- returned or never sent). A partial read only confirms, it never removes. A purchase is only ever delivered by
-- mail, so a bag gain counts as an arrival only while the mailbox is open (farming, merchants, trades, crafting and
-- the bank can not consume a delivery; the one exception is a purchase that shows up in the bags at once, which is
-- settled when it is recorded). Every purchase belongs to a lot with its own time (a lot gathers purchases made
-- within GRACE of its first one, at most MAX_LOTS lots per item): a later purchase never extends an older lot.
-- Storage: ForeverCraftPurchases (per character), [itemID] = { v = 3, lots = { { n, at, m } }, count, inMail, last,
-- at (latest purchase), arrived, seen, src }, ["stale"], ["mail"]. Entries of 0.1.229 and older (no lots, a renewed
-- timestamp) can not be trusted and are moved to "stale" once.
-- Nothing here buys, takes or sends anything; the mail is only read.

local D = {}
addon.deliveries = D

local HOUR = 3600
D.EXPECT = 12 * HOUR       -- a purchase this old may still be on its way (mail delay is about an hour)
D.GRACE = HOUR             -- a complete mailbox read younger than this after the purchase proves nothing yet
D.KEEP = 30 * 86400        -- mail is kept for 30 days
D.STALE_KEEP = 30 * 86400  -- explanations of stale amounts are dropped after this
local MAX_COUNT = 100000
local ATTACHMENTS = 12
local MAX_LOTS = 24
local mailOpen = false -- the mailbox window is open: the only way a delivery reaches the bags

local fromBank = {} -- pieces being moved out of the bank right now (BankTake.lua): not a delivery

local function now() return time() end

local function store()
    if type(ForeverCraftPurchases) ~= "table" then ForeverCraftPurchases = {} end
    local s = ForeverCraftPurchases
    if type(s.stale) ~= "table" then s.stale = {} end
    return s
end

local function whole(value)
    return type(value) == "number" and value == value and value > 0 and value <= MAX_COUNT
        and value == math.floor(value)
end

local function plausible(entry, t)
    return type(entry) == "table" and whole(entry.count) and type(entry.at) == "number" and entry.at > 0
        and entry.at <= t + 300 and type(entry.last) == "number"
end

-- an amount that can no longer be confirmed: kept apart, never counted
local function retire(itemID, count, at, why)
    if not whole(count) then return end
    local stale = store().stale
    local old = stale[itemID]
    if old then
        old.count = math.min(MAX_COUNT, old.count + count)
        old.at = math.max(old.at or 0, at or 0)
    else
        stale[itemID] = { count = count, at = at or 0, why = why }
    end
end

-- Lots: one entry holds a few time-separated parts, { n = pieces, at = time of the FIRST purchase of the lot,
-- m = pieces of it confirmed in the mailbox }. A lot gathers purchases made within GRACE of its first one; its time
-- never moves, so a later purchase can not extend an older amount.
local function sanitize(entry, t)
    if type(entry.lots) ~= "table" then return false end
    local clean = {}
    for _, lot in ipairs(entry.lots) do
        if type(lot) == "table" and whole(lot.n) and type(lot.at) == "number" and lot.at > 0 and lot.at <= t + 300 then
            local m = type(lot.m) == "number" and lot.m >= 0 and math.min(lot.n, math.floor(lot.m)) or 0
            clean[#clean + 1] = { n = lot.n, at = lot.at, m = m }
        end
    end
    table.sort(clean, function(a, b) return a.at < b.at end)
    while #clean > MAX_LOTS do -- compact: the two oldest become one (it keeps the older, stricter time)
        clean[1] = { n = math.min(MAX_COUNT, clean[1].n + clean[2].n), at = clean[1].at, m = clean[1].m + clean[2].m }
        table.remove(clean, 2)
    end
    entry.lots = clean
    return #clean > 0
end

-- drops empty lots and recomputes count and inMail; false when nothing is left
local function settle(entry)
    local kept, count, mail = {}, 0, 0
    for _, lot in ipairs(entry.lots) do
        lot.m = math.min(lot.m, lot.n)
        if lot.n > 0 then kept[#kept + 1] = lot count, mail = count + lot.n, mail + lot.m end
    end
    entry.lots, entry.count, entry.inMail = kept, count, mail
    return count > 0
end

-- the confirmed pieces sit in the oldest lots (they were sent first)
local function setMail(entry, amount)
    for _, lot in ipairs(entry.lots) do
        lot.m = math.min(lot.n, amount)
        amount = amount - lot.m
    end
end

-- pieces that reached the bags through the mailbox: confirmed pieces first, then the others, oldest first
local function take(entry, amount)
    local taken = 0
    for _, confirmed in ipairs({ true, false }) do
        for _, lot in ipairs(entry.lots) do
            local k = math.min(amount - taken, confirmed and lot.m or (lot.n - lot.m))
            if k > 0 then
                lot.n = lot.n - k
                if confirmed then lot.m = lot.m - k end
                taken = taken + k
            end
        end
    end
    return taken
end

-- Brings one entry up to date and returns it, or nil when nothing is left that counts.
local function refresh(itemID, t)
    local s = store()
    local entry = s[itemID]
    if entry == nil then return nil end
    if type(entry) ~= "table" then s[itemID] = nil return nil end
    if entry.v ~= 3 then
        if entry.v == 2 and plausible(entry, t) then
            entry.lots, entry.v = { { n = entry.count, at = entry.at, m = tonumber(entry.inMail) or 0 } }, 3
        else
            -- 0.1.229 and older: one count with a timestamp that every later purchase renewed. Its real age is
            -- unknown, so it is not trusted for a single hour: a note only, never subtracted.
            if whole(entry.count) then
                retire(itemID, entry.count, type(entry.at) == "number" and entry.at or 0, "legacy")
            end
            s[itemID] = nil
            return nil
        end
    end
    if not sanitize(entry, t) then s[itemID] = nil return nil end
    local owned = C_Item.GetItemCount(itemID, false) or 0
    if type(entry.last) ~= "number" then entry.last = owned end
    if mailOpen and owned > entry.last then
        -- only the mailbox hands a delivery over; anything gained elsewhere (loot, vendor, trade, crafting, bank)
        -- never reaches here because the mailbox is closed then
        local gained = owned - entry.last
        local banked = math.min(gained, fromBank[itemID] or 0)
        if banked > 0 then fromBank[itemID] = fromBank[itemID] - banked end
        entry.arrived = (entry.arrived or 0) + take(entry, gained - banked)
    end
    entry.last = owned
    for _, lot in ipairs(entry.lots) do
        local age = t - lot.at
        if lot.m > 0 and age > D.KEEP then
            retire(itemID, lot.m, lot.at, "mailExpired")
            lot.n, lot.m = lot.n - lot.m, 0
        end
        if lot.n - lot.m > 0 and age > D.EXPECT then
            retire(itemID, lot.n - lot.m, lot.at, "expired")
            lot.n = lot.m
        end
    end
    if not settle(entry) then s[itemID] = nil return nil end
    return entry
end

-- -> { mail, expected, stale, arrived, at, seen, source } for one item (current numbers)
function D.info(itemID)
    local t = now()
    local entry = refresh(itemID, t)
    local stale = store().stale[itemID]
    local out = { mail = 0, expected = 0, stale = stale and stale.count or 0, staleAt = stale and stale.at }
    if entry then
        out.mail, out.expected = entry.inMail, entry.count - entry.inMail
        out.arrived, out.at, out.seen, out.source = entry.arrived or 0, entry.at, entry.seen, entry.src
        out.lots = #entry.lots
    end
    return out
end

-- -> pieces that can still arrive (what lowers the need)
function addon.InTransit(itemID)
    if not itemID then return 0 end
    local entry = refresh(itemID, now())
    return entry and entry.count or 0
end

-- A confirmed auction purchase. The pieces arrive by mail; when they are in the bags already (bags gained since the
-- order was confirmed) that part is not expected any more.
function D.purchase(itemID, quantity, ownedBefore)
    if type(itemID) ~= "number" or not whole(quantity) then return false end
    local t = now()
    local s = store()
    local entry = refresh(itemID, t)
    local owned = C_Item.GetItemCount(itemID, false) or 0
    local immediate = 0
    if type(ownedBefore) == "number" and owned > ownedBefore then
        immediate = math.min(quantity, owned - ownedBefore)
        immediate = immediate - math.min(immediate, fromBank[itemID] or 0)
    end
    local pieces = quantity - immediate
    if pieces > 0 then
        if not entry then
            entry = { v = 3, lots = {}, last = owned, at = t, src = "ah", count = 0, inMail = 0 }
            s[itemID] = entry
        end
        local lots = entry.lots
        local last = lots[#lots]
        if last and t >= last.at and t - last.at <= D.GRACE then
            last.n = math.min(MAX_COUNT, last.n + pieces)
        else
            lots[#lots + 1] = { n = pieces, at = t, m = 0 }
        end
        entry.at, entry.last = t, owned
        sanitize(entry, t)
        settle(entry)
    end
    return true
end

-- A withdrawal from the bank fills the bags without any purchase arriving.
function addon.ExpectFromBank(itemID, amount)
    addon.InTransit(itemID)
    fromBank[itemID] = amount
end

function addon.ArrivedFromBank(itemID)
    addon.InTransit(itemID)
    fromBank[itemID] = nil
end

local function total()
    local sum = 0
    for key, entry in pairs(store()) do
        if type(key) == "number" and type(entry) == "table" and whole(entry.count) then sum = sum + entry.count end
    end
    return sum
end

local function itemKeys()
    local keys = {}
    for key in pairs(store()) do if type(key) == "number" then keys[#keys + 1] = key end end
    table.sort(keys)
    return keys
end

-- The mailbox as it is now: the truth for everything that is bought and not in the bags. Called when the mailbox
-- content is announced; reads only. A partial list (not every mail loaded) can only confirm.
function D.mailRead(t)
    t = t or now()
    if not (GetInboxNumItems and GetInboxHeaderInfo and GetInboxItem) then return false end
    local shown, all = GetInboxNumItems()
    if type(shown) ~= "number" then return false end
    all = type(all) == "number" and all or shown
    local complete = shown >= all
    local counts = {}
    for index = 1, shown do
        local _, _, _, _, _, _, _, items = GetInboxHeaderInfo(index)
        if items and items ~= 0 then
            for attachment = 1, ATTACHMENTS do
                local ok, _, itemID, _, count = pcall(GetInboxItem, index, attachment)
                if ok and type(itemID) == "number" then
                    counts[itemID] = (counts[itemID] or 0) + (type(count) == "number" and count or 1)
                end
            end
        end
    end
    local s = store()
    s.mail = { at = t, complete = complete, shown = shown, total = all }
    local before = total()
    for _, itemID in ipairs(itemKeys()) do
        local entry = refresh(itemID, t)
        if entry then
            local found = math.min(entry.count, counts[itemID] or 0)
            if found > 0 then entry.seen = t end
            if complete then
                setMail(entry, found)
                -- bought long enough ago to be delivered, and not in the mailbox: it is gone
                for _, lot in ipairs(entry.lots) do
                    if t - lot.at > D.GRACE then lot.n = lot.m end
                end
            else
                setMail(entry, math.max(entry.inMail, found))
            end
            if not settle(entry) then s[itemID] = nil end
        end
    end
    if total() ~= before and addon.RefreshPlanViews then addon.RefreshPlanViews() end
    return true
end

-- Looks at every open entry (bags changed). Only entries that exist cost anything; a change refreshes the plan views.
function D.sweep()
    local before, t = total(), now()
    if before == 0 and not next(store().stale) then return end
    for _, itemID in ipairs(itemKeys()) do refresh(itemID, t) end
    if total() ~= before and addon.RefreshPlanViews then addon.RefreshPlanViews() end
end

-- Old data: entries without a state or with impossible numbers are checked once at login. Nothing else is touched.
function D.migrate()
    local t = now()
    local s = store()
    for _, itemID in ipairs(itemKeys()) do refresh(itemID, t) end
    for key in pairs(s) do
        if type(key) ~= "number" and key ~= "stale" and key ~= "mail" then s[key] = nil end -- unknown junk keys
    end
    for itemID, stale in pairs(s.stale) do
        if type(itemID) ~= "number" or type(stale) ~= "table" or not whole(stale.count)
            or t - (stale.at or 0) > D.STALE_KEEP then
            s.stale[itemID] = nil
        end
    end
end

-- Manual correction: forgets the EXPECTATION only (and the note about stale amounts). Bags, bank, bookings and costs
-- are not touched. -> number of materials, number of pieces
function D.reset(itemID)
    local s = store()
    local materials, pieces = 0, 0
    local function drop(key)
        local entry, stale = s[key], s.stale[key]
        if entry and whole(entry.count) then materials, pieces = materials + 1, pieces + entry.count end
        if (not entry) and stale and whole(stale.count) then materials, pieces = materials + 1, pieces + stale.count end
        s[key], s.stale[key] = nil, nil
    end
    if itemID then
        drop(itemID)
    else
        for _, key in ipairs(itemKeys()) do drop(key) end
        for key in pairs(s.stale) do drop(key) end
    end
    if addon.RefreshPlanViews then addon.RefreshPlanViews() end
    return materials, pieces
end

-- only what can no longer be confirmed; -> number of materials, number of pieces
function D.cleanStale()
    D.migrate()
    local s = store()
    local materials, pieces = 0, 0
    for key, stale in pairs(s.stale) do
        if whole(stale.count) then materials, pieces = materials + 1, pieces + stale.count end
        s.stale[key] = nil
    end
    return materials, pieces
end

-- Events ----------------------------------------------------------------------------------------------------------
local sweepQueued = false
function D.onEvent(event)
    if event == "PLAYER_LOGIN" then
        D.migrate()
    elseif event == "MAIL_SHOW" then
        D.sweep() -- the bags as they are now are the baseline for what the mailbox hands over
        mailOpen = true
    elseif event == "MAIL_CLOSED" then
        D.sweep() -- the last pickup still counts
        mailOpen = false
    elseif event == "MAIL_INBOX_UPDATE" then
        if mailOpen then D.mailRead() end
    elseif event == "BAG_UPDATE_DELAYED" then
        if sweepQueued or (total() == 0 and not next(store().stale)) then return end
        sweepQueued = true
        C_Timer.After(0.3, function()
            sweepQueued = false
            D.sweep()
        end)
    end
end

if rawget(_G, "CreateFrame") then
    local frame = CreateFrame("Frame")
    if frame.RegisterEvent then
        local events = { "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "MAIL_SHOW", "MAIL_CLOSED", "MAIL_INBOX_UPDATE" }
        for _, event in ipairs(events) do
            frame:RegisterEvent(event)
        end
        frame:SetScript("OnEvent", function(_, event) D.onEvent(event) end)
    end
end
