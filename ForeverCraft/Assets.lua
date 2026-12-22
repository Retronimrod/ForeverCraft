local _, addon = ...

-- Assets overview (0.1.225): own auctions, proceeds on their way and gold in the mailbox, next to gold, bags and bank.
-- Data only; the "Assets" section of the finances tab (FinanceView.lua) paints it.
--
-- What is known (client data of WoW Forever 1.60.1, build 71427):
--   GetOwnedAuctionInfo of a COMMODITY gives the price of ONE piece (buyoutAmount 402 for quantity 4 -> 1608).
--   A SOLD commodity entry gives the TOTAL of the sold pieces (0.1.229, client data: auction 678427542 was listed
--   twice, "Sold" quantity 4 buyoutAmount 120332 and "Active" quantity 1 buyoutAmount 30083 = 120332 / 4). Its
--   timeLeftSeconds is the time until the payout. Both entries carry the SAME auctionID.
--   The price semantics of a non-commodity with a quantity above 1 is NOT confirmed: such an auction is kept apart as
--   "unconfirmed" and never added to a total. A quantity of 1 is unambiguous.
--   The sale invoice pays bid + deposit - consignment (cut: floor(bid * 5 / 100) in the tested market).
-- Not confirmed yet: the invoice type "seller_temp_invoice". It is supported through the interface that exists and
-- marked as unconfirmed.
--
-- A sale is counted in exactly one place: active auction, OR sold (proceeds on their way), OR mail money. See
-- assets.pending for the rules. Gold that was collected is part of the character's gold and is never added again.

local assets = {}
addon.assets = assets

local HOUR = 3600
local MAX_AUCTIONS = 500
local STALE_ACTIVE = 48 * HOUR      -- an active list without expiry data older than this is not counted
local PENDING_MAX_AGE = 2 * HOUR    -- a sold auction is delivered within about an hour; later it is "unknown"

local function now() return time() end

-- Storage (ForeverCraftFinance.assets[character]: .markets[market] = auctions, .mail) -----------------------------
local function root()
    local db = addon.finance.db()
    if type(db.assets) ~= "table" then db.assets = {} end
    return db.assets
end

local function store(key)
    key = key or (addon.inventory and addon.inventory.currentKey())
    if not key then return end
    local all = root()
    local entry = all[key]
    if type(entry) ~= "table" then entry = {} all[key] = entry end
    entry.markets = entry.markets or {}
    return entry
end
assets.store = store

local function marketKey()
    return addon.prices and addon.prices.marketKey and addon.prices.marketKey() or "default"
end

local function call(fn, ...)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

local function enumName(enum, value)
    if type(enum) == "table" then
        for name, number in pairs(enum) do if number == value then return name end end
    end
end

-- Own auctions ---------------------------------------------------------------------------------------------------
-- upper limit of the client's time left bands, used only when no exact time is delivered
local BAND_SECONDS = { Short = 30 * 60, Medium = 2 * HOUR, Long = 12 * HOUR, VeryLong = 48 * HOUR }

-- The ONE place that turns the price field of the client (record.buyout) into money. Every view, total and export
-- reads record.unit and record.total; nothing else multiplies or divides an auction price.
--   "unit"   active commodity: the field is the price of one piece
--   "total"  sold commodity: the field is what the sold pieces brought together (unit is the average)
--   "single" one piece: both readings are the same
--   "unknown" / "noBuyout": no unit and no total
local PRICE_RULE = 2
function assets.price(record)
    local raw, quantity = record.buyout, record.quantity
    record.priceRule = PRICE_RULE
    record.unit, record.total = nil, nil
    if not raw then
        record.semantics = "noBuyout"
    elseif record.status == "active" and record.commodity == true and quantity then
        record.unit, record.total, record.semantics = raw, raw * quantity, "unit"
    elseif quantity == 1 then
        record.unit, record.total, record.semantics = raw, raw, "single"
    elseif record.status == "sold" and record.commodity == true and quantity and quantity > 0 then
        record.unit, record.total, record.semantics = math.floor(raw / quantity + 0.5), raw, "total"
    else
        record.semantics = "unknown"
    end
    return record
end

-- A commodity auction sold in part is listed twice under one auctionID: the sold pieces and the rest. This is the key
-- that keeps the two apart (cost reservation, list selection).
function assets.entryID(record)
    if record.status == "sold" and record.id then return record.id .. ":sold" end
    return record.id
end

-- One entry of the owned list in the form that is stored. Nothing is guessed: what the client does not deliver
-- stays nil.
function assets.normalize(info, at)
    local AH = C_AuctionHouse
    local record = { seen = at }
    record.id = info.auctionID
    local key = info.itemKey
    record.itemID = type(key) == "table" and key.itemID or nil
    if type(key) == "table" then
        record.key = { itemID = key.itemID, itemLevel = key.itemLevel, itemSuffix = key.itemSuffix,
            battlePetSpeciesID = key.battlePetSpeciesID }
    end
    record.quantity = type(info.quantity) == "number" and info.quantity or nil
    local statusName = enumName(Enum and Enum.AuctionStatus, info.status)
    record.status = statusName == "Active" and "active" or statusName == "Sold" and "sold" or "unknown"
    record.statusRaw = info.status
    -- commodity or not: asked of the client for this very item; nil when it says nothing
    if AH and key then
        local ok, keyInfo = call(AH.GetItemKeyInfo, key)
        if ok and type(keyInfo) == "table" and type(keyInfo.isCommodity) == "boolean" then
            record.commodity = keyInfo.isCommodity
        end
    end
    local buyout = type(info.buyoutAmount) == "number" and info.buyoutAmount > 0 and info.buyoutAmount or nil
    record.buyout = buyout
    record.bid = type(info.bidAmount) == "number" and info.bidAmount or nil
    assets.price(record)
    if type(info.timeLeftSeconds) == "number" and info.timeLeftSeconds >= 0 then
        record.left, record.expiresAt, record.accuracy = info.timeLeftSeconds, at + info.timeLeftSeconds, "exact"
    else
        local band = enumName(Enum and Enum.AuctionHouseTimeLeftBand, info.timeLeft)
        if band and BAND_SECONDS[band] then
            record.left, record.expiresAt, record.leftEstimated = BAND_SECONDS[band], at + BAND_SECONDS[band], true
            record.accuracy = "band"
        end
    end
    return record
end

local function failed(state, why, at)
    state.failedAt, state.failedWhy = at, why
    return false, why
end

-- Reads the whole owned list. A complete list (also an empty one) replaces what was stored; an incomplete or failed
-- read changes nothing but the note about the failure. Call only after the client announced the list (event).
function assets.captureOwned(at)
    at = at or now()
    local AH = C_AuctionHouse
    local entry = store()
    if not entry then return false, "no character" end
    local market = marketKey()
    local state = entry.markets[market]
    if type(state) ~= "table" then state = {} entry.markets[market] = state end
    if not (AH and AH.GetNumOwnedAuctions and AH.GetOwnedAuctionInfo) then return failed(state, "api", at) end
    local ok, count = call(AH.GetNumOwnedAuctions)
    if not ok or type(count) ~= "number" or count < 0 then return failed(state, "count", at) end
    local list = {}
    local before = {}
    for _, old in ipairs(state.list or {}) do if old.id then before[assets.entryID(old)] = old end end
    for index = 1, math.min(count, MAX_AUCTIONS) do
        local okInfo, info = call(AH.GetOwnedAuctionInfo, index)
        if not (okInfo and type(info) == "table") then return failed(state, "incomplete", at) end
        list[#list + 1] = assets.normalize(info, at)
    end
    local open = {}
    for _, record in ipairs(list) do
        if record.id and record.status ~= "sold" then open[record.id] = true end
    end
    -- what was learned about an auction when it was posted stays with it; the deposit is not repeated on the sold part
    -- of an auction whose rest is still listed
    for _, record in ipairs(list) do
        local old = record.id and before[assets.entryID(record)]
        if not old and record.status == "sold" and record.id and not open[record.id] then old = before[record.id] end
        if old then record.deposit, record.postedAt, record.firstSeen = old.deposit, old.postedAt, old.firstSeen end
        record.firstSeen = record.firstSeen or at
    end
    if count > MAX_AUCTIONS then return failed(state, "too many", at) end
    assets.matchPostings(entry, list, at)
    state.list, state.at, state.failedAt, state.failedWhy = list, at, nil, nil
    -- the cost lots of the auctions follow what the client says: new auctions reserve theirs, vanished ones settle
    if addon.costing then pcall(addon.costing.sync, addon.inventory and addon.inventory.currentKey(), market, list, at, at) end
    if addon.finance.onChange then addon.finance.onChange() end
    return true
end

-- A cancelled auction is not active any more, whatever the list says until it is read again.
function assets.markCancelled(auctionID)
    local entry = store()
    local state = entry and entry.markets[marketKey()]
    if not (state and state.list) then return end
    for _, record in ipairs(state.list) do
        if record.id == auctionID and record.status ~= "sold" then record.status = "cancelled" end
    end
    if addon.costing then pcall(addon.costing.onCancelled, nil, marketKey(), auctionID) end
    if addon.finance.onChange then addon.finance.onChange() end
end

-- Mailbox --------------------------------------------------------------------------------------------------------
local MAIL_SUBJECTS = { { "expired", "AUCTION_EXPIRED_MAIL_SUBJECT" }, { "cancelled", "AUCTION_REMOVED_MAIL_SUBJECT" },
    { "sold", "AUCTION_SOLD_MAIL_SUBJECT" }, { "won", "AUCTION_WON_MAIL_SUBJECT" },
    { "outbid", "AUCTION_OUTBID_MAIL_SUBJECT" } }

-- kind of an auction mail from the client's own subject format; the subject itself is never stored
function assets.mailKind(subject)
    if type(subject) ~= "string" then return end
    for _, entry in ipairs(MAIL_SUBJECTS) do
        local format_ = _G[entry[2]]
        if type(format_) == "string" then
            local pattern = format_:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%s", ".*")
                :gsub("%%%d%$s", ".*"):gsub("%%d", "%%d+")
            if subject:match("^" .. pattern) then return entry[1] end
        end
    end
end

-- One snapshot of the mails that are loaded right now, replacing the previous one. The same mail seen again by a
-- second event is the same snapshot entry: there is no list that grows with every event. Names and texts are not kept.
function assets.captureMail(at)
    at = at or now()
    if not (GetInboxNumItems and GetInboxHeaderInfo) then return false, "api" end
    local entry = store()
    if not entry then return false, "no character" end
    local shown, total = GetInboxNumItems()
    if type(shown) ~= "number" then return false, "count" end
    total = type(total) == "number" and total or shown
    local list = {}
    for index = 1, shown do
        local _, _, _, subject, money, _, _, items = GetInboxHeaderInfo(index)
        local record = { kind = assets.mailKind(subject), money = type(money) == "number" and money or 0,
            items = type(items) == "number" and items or 0 }
        if GetInboxInvoiceInfo then
            local ok, invoiceType, _, _, bid, _, deposit, consignment, _, _, _, count = call(GetInboxInvoiceInfo, index)
            if ok and invoiceType then
                record.invoice, record.bid, record.deposit, record.consignment, record.count =
                    invoiceType, bid, deposit, consignment, count
            end
        end
        list[index] = record
    end
    entry.mail = { at = at, shown = shown, total = math.max(total, shown), complete = shown >= total, list = list }
    if addon.finance.onChange then addon.finance.onChange() end
    return true
end

-- Money taken from a mail: it is gone from the snapshot at once, the next inbox event confirms it.
function assets.markTaken(index)
    local entry = store()
    local mail = entry and entry.mail
    local record = mail and mail.list and mail.list[index]
    if record then
        -- sale money that was taken after the auction list was read is no longer pending either
        if (record.money or 0) > 0 and (record.kind == "sold" or record.invoice == "seller") then
            entry.takenSold = entry.takenSold or {}
            entry.takenSold[#entry.takenSold + 1] = { at = now(), amount = record.money }
            while #entry.takenSold > 50 do table.remove(entry.takenSold, 1) end
        end
        record.money, record.taken = 0, true
    end
    if addon.finance.onChange then addon.finance.onChange() end
end

-- What happens when an auction is posted: the item, quantity and price of the call and the deposit that left the gold a
-- moment later (Finance.lua reports the money change). Matched to the new entry of the owned list by item, quantity
-- and unit price; an entry without a match keeps an unknown deposit. Nothing here touches the protected posting.
local POSTING_KEEP = 3 * 86400
function assets.notePost(itemID, quantity, unit)
    local entry = store()
    if not (entry and type(itemID) == "number" and type(quantity) == "number") then return end
    entry.postings = entry.postings or {}
    entry.postings[#entry.postings + 1] = { at = now(), itemID = itemID, quantity = quantity, unit = unit }
    while #entry.postings > 60 do table.remove(entry.postings, 1) end
    -- the pieces of the posting leave the stock: their cost lots are held until the auction shows up in the list
    if addon.costing then pcall(addon.costing.hold, nil, marketKey(), itemID, quantity) end
end

function assets.noteDeposit(amount)
    local entry = store()
    local last = entry and entry.postings and entry.postings[#entry.postings]
    if last and not last.deposit and now() - last.at <= 15 and type(amount) == "number" and amount >= 0 then
        last.deposit = amount
    end
end

function assets.matchPostings(entry, list, at)
    local postings = entry.postings
    if not postings or #postings == 0 then return end
    for index = #postings, 1, -1 do
        if at - postings[index].at > POSTING_KEEP then table.remove(postings, index) end
    end
    for _, record in ipairs(list) do
        if record.deposit == nil and record.status == "active" then
            for _, posting in ipairs(postings) do
                if not posting.claimed and posting.deposit and posting.itemID == record.itemID
                    and posting.quantity == record.quantity
                    and (posting.unit == nil or posting.unit == record.buyout) then
                    record.deposit, record.postedAt, posting.claimed = posting.deposit, posting.at, true
                    break
                end
            end
        end
    end
end

-- Calculation ----------------------------------------------------------------------------------------------------
local function grossFee(total)
    local fee = addon.AuctionFee and addon.AuctionFee(total) or 0
    return fee or 0
end

-- The one place that decides what an entry of the owned list is NOW. The overview, the list and the report all use it,
-- so they can never disagree: "cancelled", "sold" (price known), "soldUnconfirmed", "expired" (the end time has passed;
-- not confirmed by a new read, never booked as a sale), "noBuyout", "unconfirmed" (price meaning unclear), "active",
-- "unknown".
function assets.classify(record, at)
    -- lists stored by an older version keep the raw field, so they are priced again by the current rule
    if record.priceRule ~= PRICE_RULE and record.buyout ~= nil then assets.price(record) end
    local kind = record.status
    if kind == "cancelled" then return "cancelled" end
    if kind == "sold" then
        if at - record.seen > PENDING_MAX_AGE then return "unknown" end
        return record.total and "sold" or "soldUnconfirmed"
    end
    if kind ~= "active" then return "unknown" end
    if record.expiresAt and at > record.expiresAt then return "expired" end
    if not record.expiresAt and at - record.seen > STALE_ACTIVE then return "unknown" end
    if record.semantics == "noBuyout" then return "noBuyout" end
    if record.semantics == "unknown" then return "unconfirmed" end
    return "active"
end

-- The own auctions of one character in one market. nil when nothing was ever read.
function assets.auctions(key, market, at)
    at = at or now()
    local entry = store(key)
    local state = entry and entry.markets[market or marketKey()]
    if not (state and state.list) then return nil end
    local result = { at = state.at, age = at - state.at, failedAt = state.failedAt, failedWhy = state.failedWhy,
        active = 0, gross = 0, fee = 0, net = 0, unconfirmed = 0, unconfirmedRaw = 0, noBuyout = 0, expired = 0,
        cancelled = 0, unknown = 0, sold = 0, soldGross = 0, soldNet = 0, soldUnconfirmed = 0, estimatedTime = 0,
        quantity = 0 }
    for _, record in ipairs(state.list) do
        local kind = assets.classify(record, at)
        if kind == "active" then
            local fee = grossFee(record.total)
            result.active = result.active + 1
            result.quantity = result.quantity + (record.quantity or 0)
            result.gross = result.gross + record.total
            result.fee = result.fee + fee
            result.net = result.net + record.total - fee
            if record.leftEstimated then result.estimatedTime = result.estimatedTime + 1 end
        elseif kind == "sold" then
            local fee = grossFee(record.total)
            result.sold = result.sold + 1
            result.soldGross = result.soldGross + record.total
            result.soldNet = result.soldNet + record.total - fee
        elseif kind == "unconfirmed" then
            result.unconfirmed = result.unconfirmed + 1
            result.unconfirmedRaw = result.unconfirmedRaw + (record.buyout or 0)
        else
            result[kind] = (result[kind] or 0) + 1
        end
    end
    return result
end

-- Money and invoices of the mailbox snapshot. nil when it was never read.
function assets.mail(key)
    local entry = store(key)
    local mail = entry and entry.mail
    if not (mail and mail.list) then return nil end
    local result = { at = mail.at, complete = mail.complete, shown = mail.shown, total = mail.total,
        soldMoney = 0, soldMails = 0, otherMoney = 0, otherMails = 0, tempCount = 0, tempNet = 0,
        deposit = 0, fee = 0, gross = 0, invoices = 0, unmatched = 0 }
    for _, record in ipairs(mail.list) do
        local money = record.money or 0
        if record.invoice == "seller_temp_invoice" then
            if type(record.bid) == "number" and type(record.deposit) == "number"
                and type(record.consignment) == "number" then
                result.tempCount = result.tempCount + 1
                result.tempNet = result.tempNet + record.bid + record.deposit - record.consignment
            else
                result.unmatched = result.unmatched + 1
            end
        elseif money > 0 then
            if record.kind == "sold" or record.invoice == "seller" then
                result.soldMoney, result.soldMails = result.soldMoney + money, result.soldMails + 1
                if record.invoice == "seller" and type(record.bid) == "number" then
                    result.invoices = result.invoices + 1
                    result.gross = result.gross + record.bid
                    result.deposit = result.deposit + (record.deposit or 0)
                    result.fee = result.fee + (record.consignment or 0)
                end
            else
                result.otherMoney, result.otherMails = result.otherMoney + money, result.otherMails + 1
            end
        elseif record.kind == "sold" and not record.invoice then
            -- a sale mail with neither money nor invoice figures: nothing to count, nothing to assign
            result.unmatched = result.unmatched + 1
        end
    end
    return result
end

-- Proceeds on their way, counted from ONE source so that a sale is never added twice:
--   1. invoices of the type seller_temp_invoice in the mailbox (figures from the client, unconfirmed type)
--   2. otherwise the sold own auctions (a quantity times a price, cut estimated, deposit left out) MINUS the sale money
--      that was delivered after the list was read (in the mailbox now, or taken since). A delivered sale and a pending
--      one are told apart by amount, not by guesswork: with 50 delivered and 100 on their way, 100 stay pending. The
--      amount is a lower bound (a delivered payout contains the deposit, and older sales in the mailbox are
--      subtracted too), so it is flagged as ambiguous whenever something was subtracted.
-- The other source is reported as "not added". Everything here is unconfirmed on the Forever client.
function assets.pending(auctions, mail, taken)
    local result = { value = 0, count = 0, source = nil, unconfirmed = true, notAdded = 0, duplicateRisk = false,
        delivered = 0, ambiguous = false }
    local soldCount = auctions and (auctions.sold + auctions.soldUnconfirmed) or 0
    if mail and mail.tempCount > 0 then
        result.value, result.count, result.source = mail.tempNet, mail.tempCount, "invoice"
        if soldCount > 0 then result.notAdded, result.duplicateRisk = soldCount, true end
    elseif auctions and soldCount > 0 then
        local delivered = 0
        if mail and mail.at > auctions.at then delivered = delivered + mail.soldMoney end
        for _, entry in ipairs(taken or {}) do
            if entry.at > auctions.at then delivered = delivered + entry.amount end
        end
        result.delivered = delivered
        result.notAdded = auctions.soldUnconfirmed
        result.count, result.source = auctions.sold, "auctions"
        result.value = math.max(0, auctions.soldNet - delivered)
        if delivered > 0 then
            result.ambiguous, result.duplicateRisk = true, true
            if result.value == 0 then result.count, result.source = 0, "delivered" end
        end
    end
    return result
end

-- One character: every figure with its own state. state "ok" confirmed data, "partial" (known but incomplete or
-- containing unconfirmed parts), "unknown" (never read). A value of nil is unknown, never zero.
function assets.character(key, method, at)
    at = at or now()
    local character = addon.inventory.db().characters[key]
    local wealth = addon.finance.wealth(key, method)
    local market = marketKey()
    local auctions, mail = assets.auctions(key, market, at), assets.mail(key)
    local pending = assets.pending(auctions, mail, store(key).takenSold)
    local out = { key = key, market = market, auctions = auctions, mail = mail, pending = pending }
    out.money = wealth.money
    out.moneyAt = at
    out.bags, out.bagsAt = character and character.bags and wealth.bags or nil, character and character.bagsAt
    local bank = character and character.bank
    out.bank, out.bankAt = bank and wealth.bank or nil, bank and bank.at
    out.unvalued = wealth.unvalued
    return out
end

-- The overview of one or more characters: rows, each with value (copper or nil), count, state, newest data time and
-- whether it is part of the total. The gross value of active auctions is shown but NEVER part of the total (the net
-- value is), so gross and net are never added together.
function assets.overview(keys, method, at)
    at = at or now()
    local rows, byId = {}, {}
    local function row(id, spec)
        spec.id = id
        rows[#rows + 1] = spec
        byId[id] = spec
        return spec
    end
    local sums = {}
    local function add(id, value, newestAt, state, count)
        local entry = sums[id] or { known = false, value = 0, count = 0, partial = false, at = nil }
        sums[id] = entry
        if value ~= nil then entry.known, entry.value = true, entry.value + value end
        if count then entry.count = entry.count + count end
        if state == "partial" or value == nil then entry.partial = true end
        if newestAt and (not entry.at or newestAt > entry.at) then entry.at = newestAt end
    end
    local flags = { duplicateRisk = false, unconfirmed = 0, noBuyout = 0, unmatched = 0, incompleteMail = false,
        expired = 0, cancelled = 0, characters = #keys, noAuctionData = 0, noMailData = 0, noBankData = 0 }
    for _, key in ipairs(keys) do
        local c = assets.character(key, method, at)
        add("money", c.money, c.moneyAt, "ok")
        add("bags", c.bags, c.bagsAt, c.bags and "ok" or "unknown")
        add("bank", c.bank, c.bankAt, c.bank and "ok" or "unknown")
        if not c.bank then flags.noBankData = flags.noBankData + 1 end
        local a = c.auctions
        if a then
            add("auctionCount", a.active, a.at, (a.unconfirmed > 0 or a.unknown > 0) and "partial" or "ok", a.active)
            add("auctionGross", a.gross, a.at, "ok")
            add("auctionFee", a.fee, a.at, "ok")
            add("auctionNet", a.net, a.at, (a.unconfirmed > 0 or a.unknown > 0) and "partial" or "ok")
            flags.unconfirmed = flags.unconfirmed + a.unconfirmed
            flags.noBuyout = flags.noBuyout + a.noBuyout
            flags.expired = flags.expired + a.expired
            flags.cancelled = flags.cancelled + a.cancelled
        else
            add("auctionCount", nil) add("auctionGross", nil) add("auctionFee", nil) add("auctionNet", nil)
            flags.noAuctionData = flags.noAuctionData + 1
        end
        local p = c.pending
        if a or c.mail then
            add("pending", p.value, math.max(a and a.at or 0, c.mail and c.mail.at or 0),
                (p.count > 0 or p.notAdded > 0) and "partial" or "ok", p.count)
        else
            add("pending", nil)
        end
        if p.duplicateRisk then flags.duplicateRisk = true end
        local m = c.mail
        if m then
            add("mailSold", m.soldMoney, m.at, m.complete and "ok" or "partial", m.soldMails)
            add("mailOther", m.otherMoney, m.at, m.complete and "ok" or "partial", m.otherMails)
            if not m.complete then flags.incompleteMail = true end
            flags.unmatched = flags.unmatched + m.unmatched
        else
            add("mailSold", nil) add("mailOther", nil)
            flags.noMailData = flags.noMailData + 1
        end
    end
    local function make(id, inTotal)
        local sum = sums[id] or { known = false, value = 0, count = 0, partial = true }
        local state = not sum.known and "unknown" or sum.partial and "partial" or "ok"
        return row(id, { value = sum.known and sum.value or nil, count = sum.count, state = state, at = sum.at,
            inTotal = inTotal })
    end
    make("money", true) make("bags", true) make("bank", true)
    make("auctionCount", false) make("auctionGross", false) make("auctionFee", false) make("auctionNet", true)
    make("pending", true) make("mailSold", true) make("mailOther", true)
    local total, unknownParts = 0, 0
    for _, entry in ipairs(rows) do
        if entry.inTotal then
            if entry.value ~= nil then total = total + entry.value else unknownParts = unknownParts + 1 end
        end
    end
    row("total", { value = total, state = unknownParts > 0 and "partial" or "ok", unknownParts = unknownParts,
        inTotal = false })
    return { rows = rows, byId = byId, total = total, unknownParts = unknownParts, flags = flags }
end

-- Events ---------------------------------------------------------------------------------------------------------
local ahOpen, mailOpen = false, false
function assets.setOpen(auctionHouse, mailbox)
    if auctionHouse ~= nil then ahOpen = auctionHouse end
    if mailbox ~= nil then mailOpen = mailbox end
end

local function queryOwnedOnce()
    local AH = C_AuctionHouse
    if not (ahOpen and AH and AH.QueryOwnedAuctions) then return end
    if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then return end
    pcall(AH.QueryOwnedAuctions, {})
end

-- A change of the own auctions (posted, cancelled) asks for ONE fresh list, later and combined: many events in a row
-- cause a single request, and only while the auction house is open and the client says it may be asked.
local refreshQueued = false
function assets.requestRefresh(delay)
    if refreshQueued or not ahOpen then return end
    refreshQueued = true
    C_Timer.After(delay or 1.5, function()
        refreshQueued = false
        queryOwnedOnce()
    end)
end

-- Price levels the client delivered for a commodity search (the player's own search or the list rescan). Only the first
-- rows are kept, with the own share of each level. Nothing is searched here.
local LEVEL_ROWS = 6
function assets.noteSearch(itemID)
    local AH = C_AuctionHouse
    local entry = store()
    if not (entry and AH and AH.GetNumCommoditySearchResults and type(itemID) == "number") then return end
    local ok, count = call(AH.GetNumCommoditySearchResults, itemID)
    if not ok or type(count) ~= "number" or count <= 0 then return end
    local rows = {}
    for index = 1, math.min(count, LEVEL_ROWS) do
        local okRow, info = call(AH.GetCommoditySearchResultInfo, itemID, index)
        if not (okRow and type(info) == "table" and type(info.unitPrice) == "number"
            and type(info.quantity) == "number") then return end
        rows[#rows + 1] = { u = info.unitPrice, q = info.quantity, own = info.numOwnerItems,
            has = info.containsOwnerItem and true or false }
    end
    local state = entry.markets[marketKey()]
    if type(state) ~= "table" then state = {} entry.markets[marketKey()] = state end
    state.levels = state.levels or {}
    state.levels[itemID] = { at = now(), rows = rows, count = count }
    -- at most 40 items are kept
    local keep, oldest, oldestAt = 0, nil, math.huge
    for id, level in pairs(state.levels) do
        keep = keep + 1
        if level.at < oldestAt then oldest, oldestAt = id, level.at end
    end
    if keep > 40 and oldest then state.levels[oldest] = nil end
    if addon.finance.onChange then addon.finance.onChange() end
end

-- One shared timer for everything that shows a time left (not one per row): the views register here and decide
-- themselves whether anything is visible at all.
local tickListeners = {}
function assets.onTick(callback) tickListeners[#tickListeners + 1] = callback end
function assets.tick() for _, callback in ipairs(tickListeners) do pcall(callback) end end

function assets.onEvent(event, arg)
    if event == "AUCTION_HOUSE_SHOW" then
        ahOpen = true
        C_Timer.After(1, queryOwnedOnce)
    elseif event == "AUCTION_HOUSE_CLOSED" then
        ahOpen = false
    elseif event == "AUCTION_CANCELED" then
        if arg then assets.markCancelled(arg) end
        assets.requestRefresh()
    elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
        assets.requestRefresh()
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
        assets.noteSearch(arg)
    elseif event == "OWNED_AUCTIONS_UPDATED" then
        if ahOpen then assets.captureOwned() end
    elseif event == "MAIL_SHOW" then
        mailOpen = true
    elseif event == "MAIL_CLOSED" then
        mailOpen = false
    elseif event == "MAIL_INBOX_UPDATE" then
        if mailOpen then assets.captureMail() end
    end
end

if CreateFrame and addon.modules then
    local frame = CreateFrame("Frame")
    addon.modules.listen("finance", frame, { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "OWNED_AUCTIONS_UPDATED",
        "AUCTION_CANCELED", "AUCTION_HOUSE_AUCTION_CREATED", "COMMODITY_SEARCH_RESULTS_UPDATED",
        "MAIL_SHOW", "MAIL_CLOSED", "MAIL_INBOX_UPDATE" })
    frame:SetScript("OnEvent", function(_, event, arg) assets.onEvent(event, arg) end)
    addon.modules.ticker("finance", 30, assets.tick)
    addon.modules.hooks("finance", nil, function() ahOpen, mailOpen = false, false end)

    local installed
    local function installHooks()
        if installed then return end
        installed = true
        local function taken(index) if addon.modules.enabled("finance") then assets.markTaken(index) end end
        if TakeInboxMoney then hooksecurefunc("TakeInboxMoney", taken) end
        if AutoLootMailItem then hooksecurefunc("AutoLootMailItem", taken) end
        if C_AuctionHouse and C_AuctionHouse.CancelAuction then
            hooksecurefunc(C_AuctionHouse, "CancelAuction", function(auctionID)
                if addon.modules.enabled("finance") then assets.markCancelled(auctionID) assets.requestRefresh() end
            end)
        end
        -- item, quantity and price of a posting (the deposit follows through Finance.lua); read-only hooks
        local function itemOf(location)
            local get = C_Item and C_Item.GetItemID
            local ok, itemID = call(get, location)
            return ok and itemID or nil
        end
        if C_AuctionHouse and C_AuctionHouse.PostCommodity then
            hooksecurefunc(C_AuctionHouse, "PostCommodity", function(location, _, quantity, unitPrice)
                if addon.modules.enabled("finance") then assets.notePost(itemOf(location), quantity, unitPrice) end
            end)
        end
        if C_AuctionHouse and C_AuctionHouse.PostItem then
            hooksecurefunc(C_AuctionHouse, "PostItem", function(location, _, quantity, _, buyout)
                if addon.modules.enabled("finance") then assets.notePost(itemOf(location), quantity or 1, buyout) end
            end)
        end
    end
    local loader = CreateFrame("Frame")
    loader:RegisterEvent("PLAYER_ENTERING_WORLD")
    loader:SetScript("OnEvent", installHooks)
end
