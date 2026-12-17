-- 0.1.227: price levels and quantity-dependent buying prices (PriceBook.lua): prices.quote, own pieces, lots, data quality,
-- full scan integration, cache. Mock only; the figures are the ones the Forever client reported (build 71427).
-- Usage: lua tools/test_pricebook.lua
local env = assert(loadfile("tools/lib_cost_env.lua"))()
local check = env.check
local addon = env.addon
for _, name in ipairs({ "Locale", "ClientLocales", "CraftLocales", "GearLocales", "CollectionLocales", "GuideLocales",
    "PlanLocales", "ForeverDataLocales", "Prices", "Materials", "Economy", "Finance", "Assets", "PriceBook", "Costing",
    "CostCapture", "AuctionScan", "AuctionBook" }) do env.load(name) end
addon.modules.init()
local prices, assets = addon.prices, addon.assets
local pb = prices.levels

local function reset() env.reset() end
local function search(itemID, rows, full)
    env.setCommodity(itemID, rows, full)
    return pb.noteSearch("commodity", itemID)
end
local function more(rows, from, count, quantity)
    for index = 1, count do rows[#rows + 1] = { from + index, quantity } end
end

-- the example of the task: 20 pieces over three levels -----------------------------------------------------------------------
reset()
search(5001, { { 1000, 5 }, { 1200, 10 }, { 1500, 5 } })
local q = prices.quote(5001, 20)
check("20 pieces: 5 x 1000 + 10 x 1200 + 5 x 1500 = 24500", q.total, 24500)
check("... the cheapest piece price x 20 would be wrong", q.total ~= 1000 * 20, true)
check("evaluated 20", q.evaluated, 20)
check("nothing missing", q.missing, 0)
check("cheapest 1000", q.cheapest, 1000)
check("highest 1500", q.highest, 1500)
check("average 1225", q.average, 1225)
check("capital = total for divisible goods", q.capital, 24500)
check("three levels used", #q.levels, 3)
check("complete", q.complete, true)
check("source search", q.source, "search")
check("age 0", q.age, 0)
check("quality high", q.quality, "high")
check("exact", q.exact, true)
check("divisible", q.divisible, true)

-- the cheapest level is not enough ------------------------------------------------------------------------------------------------------
q = prices.quote(5001, 3)
check("3 pieces: all from the first level", q.total, 3000)
check("only one level used", #q.levels, 1)
q = prices.quote(5001, 6)
check("6 pieces: 5 + 1 from the next level", q.total, 5 * 1000 + 1200)

-- reference data of the client: rune cloth (43 levels) --------------------------------------------------------------------------------------
reset()
local rows = { { 504, 1083 }, { 505, 1358 }, { 506, 378 } }
more(rows, 506, 40, 90)
search(14047, rows)
q = prices.quote(14047, 1100)
check("1100 rune cloth: 1083 x 504 + 17 x 505 = 554417", q.total, 554417)
check("... two levels", #q.levels, 2)
check("stored levels are limited, the real depth stays known", q.known.levels, 43)
check("... only the first levels are kept", q.known.stored <= pb.LIMITS.levels, true)
check("the cut-off list is marked", q.truncated, true)
-- a quantity beyond the stored depth is not priced at the last known price
q = prices.quote(14047, 5000)
check("beyond the stored depth: incomplete", q.complete, false)
check("... missing quantity is reported", q.missing > 0, true)
check("... the reason names the storage limit", (function()
    for _, reason in ipairs(q.reasons) do if reason == "depthLimit" then return true end end
    return false
end)(), true)
check("... evaluated + missing = requested", q.evaluated + q.missing, 5000)
check("... only evaluated pieces are priced", q.total <= q.evaluated * 506 + 1, true)
check("... not exact", q.exact, false)
check("... quality is low", q.quality, "low")

-- rune cloth bolts ---------------------------------------------------------------------------------------------------------------------------
reset()
rows = { { 2775, 91 }, { 2800, 73 }, { 2811, 64 } }
more(rows, 2811, 22, 10)
search(14048, rows)
q = prices.quote(14048, 100)
check("100 bolts: 91 x 2775 + 9 x 2800 = 277725", q.total, 277725)
check("... average", q.average, math.floor(277725 / 100 + 0.5))

-- Water: 4 of the 274 pieces at 402 are the player's own ----------------------------------------------------------------------------------------
reset()
search(7079, { { 402, 274, 4 }, { 413, 29 }, { 414, 176 } })
q = prices.quote(7079, 275)
check("275 globes: 270 x 402 + 5 x 413 = 110605", q.total, 110605)
check("the 4 own pieces are not for sale", q.ownRemoved, 4)
check("foreign quantity available 475", q.available, 270 + 29 + 176)
check("first level counts 270", q.levels[1].quantity, 270)
check("... with the own share noted", q.levels[1].own, 4)
q = prices.quote(7079, 270)
check("exactly the foreign pieces of the first level", q.total, 270 * 402)
check("one level", #q.levels, 1)
q = prices.quote(7079, 271)
check("one more piece comes from the next level", q.total, 270 * 402 + 413)

-- fire flower: 1 of 9 is own ----------------------------------------------------------------------------------------------------------------------
reset()
search(4625, { { 2615, 9, 1 }, { 2619, 31 }, { 2620, 11 } })
q = prices.quote(4625, 9)
check("9 fire blossoms: 8 own-free pieces + 1 from the next level", q.total, 8 * 2615 + 2619)

-- a level that is completely own is skipped ----------------------------------------------------------------------------------------------------------
reset()
search(5002, { { 400, 4, 4 }, { 402, 10 }, { 450, 10 } })
q = prices.quote(5002, 5)
check("a level made of own pieces only is skipped", q.total, 5 * 402)
check("... the own pieces are reported", q.ownRemoved, 4)
check("... the cheapest price is the first foreign one", q.cheapest, 402)

-- missing quantity: never priced at the last known price ---------------------------------------------------------------------------------------------
reset()
search(5003, { { 100, 6 }, { 120, 4 } })
q = prices.quote(5003, 15)
check("only 10 pieces exist", q.evaluated, 10)
check("5 missing", q.missing, 5)
check("total of the 10 pieces only", q.total, 6 * 100 + 4 * 120)
check("not complete", q.complete, false)
check("not exact", q.exact, false)
check("reason: insufficient", q.reasons[1], "insufficient")
check("quality low because of the missing quantity", q.quality, "low")
check("no theoretical figure without another price source", q.theoretical, nil)
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 130 end, GetAuctionAgeByItemID = function() return 0 end } } }
ForeverCraftDB.priceSeen = { [5003] = time() }
prices.invalidate()
q = prices.quote(5003, 15)
check("a theoretical figure is separate and marked", q.theoretical ~= nil and q.theoretical.quantity == 5 and q.theoretical.total == 650, true)
check("... and never part of the total", q.total, 6 * 100 + 4 * 120)
Auctionator, ForeverCraftDB.priceSeen = nil, nil
prices.invalidate()

-- no levels at all ----------------------------------------------------------------------------------------------------------------------------------------
reset()
q = prices.quote(9999, 5)
check("nothing known: nothing evaluated", q.evaluated, 0)
check("... everything missing", q.missing, 5)
check("... reason noLevels", q.reasons[1], "noLevels")
check("... a search is suggested", q.needsSearch, true)
check("... quality unknown", q.quality, "unknown")
check("a bad request is refused", prices.quote(5003, 0).reasons[1], "badRequest")
check("a fractional request is refused", prices.quote(5003, 1.5).reasons[1], "badRequest")

-- age and quality -----------------------------------------------------------------------------------------------------------------------------------------------
reset()
search(5004, { { 100, 50 } })
check("fresh data: high", prices.quote(5004, 10).quality, "high")
env.advance(40 * 60)
q = prices.quote(5004, 10)
check("40 min: limited, quality medium", q.quality, "medium")
check("... status limited", q.status, "limited")
env.advance(3 * 3600)
q = prices.quote(5004, 10)
check("3 h: stale, quality low", q.quality, "low")
check("... still exact? no: stale data is low quality but complete", q.complete, true)
env.advance(4 * 3600)
q = prices.quote(5004, 10)
check("7 h: outdated, unreliable", q.quality, "unreliable")
check("... never exact", q.exact, false)
check("... the age is reported", q.age >= 7 * 3600, true)

-- incomplete search results are no market ------------------------------------------------------------------------------------------------------------
reset()
search(5005, { { 100, 20 }, { 110, 20 } }, false)
q = prices.quote(5005, 10)
check("a partial search result is incomplete", q.complete, false)
check("... quality low", q.quality, "low")
check("... not exact", q.exact, false)
search(5005, { { 100, 20 }, { 110, 20 } }, true)
check("the complete result replaces it", prices.quote(5005, 10).complete, true)
search(5005, { { 100, 20 } }, false)
check("a partial result does not replace a young complete one", prices.quote(5005, 10).complete, true)

-- price spread -----------------------------------------------------------------------------------------------------------------------------------------------------
reset()
search(5006, { { 100, 5 }, { 500, 5 } })
q = prices.quote(5006, 10)
check("a big gap between the levels used lowers the quality", q.quality, "medium")
check("... and is named", (function()
    for _, reason in ipairs(q.reasons) do if reason == "priceSpread" then return true end end
    return false
end)(), true)

-- indivisible offers ---------------------------------------------------------------------------------------------------------------------------------------------------
reset()
env.commodity[7000] = false
env.itemSearch[7000] = { rows = {
    { itemKey = { itemID = 7000 }, quantity = 20, buyoutAmount = 20000, auctionID = 1, containsOwnerItem = false } } }
pb.noteSearch("item", { itemID = 7000, itemLevel = 0, itemSuffix = 0 })
q = prices.quote(7000, 12)
check("12 needed, one stack of 20 for 20000: capital 20000", q.capital, 20000)
check("consumed value 12 x 1000", q.consumedValue, 12000)
check("rest 8 pieces", q.restQuantity, 8)
check("value of the rest 8000", q.restValue, 8000)
check("indivisible", q.divisible, false)
check("the price meaning of a stack of a single item is unconfirmed", q.confirmed, false)
check("... so the figures are not exact", q.exact, false)
check("... quality low", q.quality, "low")
-- single pieces are unambiguous
reset()
env.commodity[7001] = false
env.itemSearch[7001] = { rows = {
    { itemKey = { itemID = 7001 }, quantity = 1, buyoutAmount = 5000, auctionID = 1, containsOwnerItem = false },
    { itemKey = { itemID = 7001 }, quantity = 1, buyoutAmount = 5200, auctionID = 2, containsOwnerItem = true },
    { itemKey = { itemID = 7001 }, quantity = 1, buyoutAmount = 5400, auctionID = 3, containsOwnerItem = false } } }
pb.noteSearch("item", { itemID = 7001, itemLevel = 0, itemSuffix = 0 })
q = prices.quote(7001, 2)
check("single pieces: the own one is skipped", q.total, 5000 + 5400)
check("... confirmed", q.confirmed, true)
check("... exact", q.exact, true)
check("... capital equals the price of the pieces bought", q.capital, 10400)
q = prices.quote(7001, 3)
check("only 2 foreign pieces exist", q.missing, 1)
-- gear variants are never exact
pb.noteSearch("item", { itemID = 7001, itemLevel = 61, itemSuffix = 0 })
check("a search of one item level is no complete picture of the item", prices.quote(7001, 1).exact, false)

-- rounding -----------------------------------------------------------------------------------------------------------------------------------------------------------------------
reset()
search(5007, { { 101, 3 }, { 102, 3 } })
q = prices.quote(5007, 4)
check("total is exact copper: 3 x 101 + 102", q.total, 405)
check("average rounds half up: 405 / 4 = 101.25 -> 101", q.average, 101)
q = prices.quote(5007, 5)
check("507 / 5 = 101.4 -> 101", q.average, 101)
q = prices.quote(5007, 6)
check("609 / 6 = 101.5 -> 102", q.average, 102)

-- source switched off ------------------------------------------------------------------------------------------------------------------------------------------------------------
reset()
search(5008, { { 100, 10 } })
prices.setEnabled("ForeverCraft", false)
check("the player's choice is respected", prices.quote(5008, 5).reasons[1], "sourceOff")
prices.setEnabled("ForeverCraft", true)
check("... and back on", prices.quote(5008, 5).total, 500)

-- cache and invalidation ---------------------------------------------------------------------------------------------------------------------------------------------------------
reset()
search(5009, { { 100, 10 } })
check("first answer", prices.quote(5009, 5).total, 500)
local again = prices.quote(5009, 5)
check("same second: same table from the cache", rawequal(again, prices.quote(5009, 5)), true)
search(5009, { { 150, 10 } })
check("a new search of the item invalidates exactly its answers", prices.quote(5009, 5).total, 750)
search(5010, { { 10, 10 } })
local other = prices.quote(5010, 5)
search(5009, { { 160, 10 } })
check("other items keep their cached answer", rawequal(other, prices.quote(5010, 5)), true)

-- lookup stays as it was ---------------------------------------------------------------------------------------------------------------------------------------------------------------
reset()
check("lookup without any source: nil as before", prices.lookup(5001), nil)
ForeverCraftPrices = { markets = { [prices.marketKey()] = { items = { [123] = 777 }, seen = { [123] = time() } } } }
check("lookup of the own scan unchanged", prices.lookup(123).unit, 777)
check("... lookup has no quantity", prices.lookup(123).available, nil)

-- search event path: the scanner module feeds the book --------------------------------------------------------------------------------------------------------------------------------
reset()
env.setCommodity(5011, { { 200, 7 }, { 210, 9 } })
env.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 5011)
check("the search event fills the price levels", prices.quote(5011, 10).total, 7 * 200 + 3 * 210)

-- full scan: levels for wanted items, own pieces from the own auctions ----------------------------------------------------------------------------------------------------------
reset()
env.commodity[7079], env.commodity[14046] = true, false
env.owned = { env.auction(1, 7079, 4, 402) }
assets.setOpen(true, false)
check("own auctions read", assets.captureOwned(time() - 600), true)
ForeverCraftShopping = {}
local entries = {}
local function entry(itemID, count, buyout, owner) entries[#entries + 1] = { itemID = itemID, count = count, buyout = buyout, owner = owner } end
entry(7079, 4, 1608)           -- the player's own auction: count 4, buyoutPrice = whole stack (confirmed semantics)
entry(7079, 100, 40200) entry(7079, 170, 68340)
entry(7079, 29, 29 * 413)
for index = 1, 176 do if index <= 4 then entry(7079, 44, 44 * 414) end end   -- 4 x 44 = 176 pieces at 414
entry(14046, 1, 9000) entry(14046, 1, 8000)      -- single items, not wanted: no levels
entry(1414, 5, 500)                              -- another item, not wanted
C_AuctionHouse.ReplicateItems = function() end
C_AuctionHouse.GetNumReplicateItems = function() return #entries end
C_AuctionHouse.GetReplicateItemInfo = function(index)
    local e = entries[index]
    return "x", nil, e.count, nil, nil, nil, nil, 0, nil, e.buyout, nil, nil, nil, e.owner, nil, nil, e.itemID, true
end
-- 14046 is on the shopping list, 1414 is not
ForeverCraftShopping = { [999] = { items = { [14046] = 1 } } }
addon.auctionScan.open = true
env.fire("AUCTION_HOUSE_SHOW")
addon.auctionScan.cooldownLeft = function() return 0 end
addon.auctionScan.start()
env.advance(1)
env.fire("REPLICATE_ITEM_LIST_UPDATE")
env.advance(30)
local market = prices.market(prices.marketKey())
check("the full scan finished", market.full ~= nil and market.full.total == #entries, true)
check("price levels were written for the wanted items", market.full.levels, 2)
check("the cheapest unit price list is as before", market.items[7079], 402)
check("an unwanted item has no levels", prices.quote(1414, 1).reasons[1], "noLevels")
q = prices.quote(7079, 275)
check("full scan: 275 globes 270 x 402 + 5 x 413 = 110605 (own 4 taken out by the own auction list)", q.total, 110605)
check("... source full", q.source, "full")
check("... own pieces from the list lower the quality to medium", q.quality, "medium")
check("... not measured by the client", q.ownMode, "none")
check("... the own share is reported", q.ownRemoved, 4)
check("... the raw count of the full scan has the confirmed semantics: 4 pieces, 1608 = whole stack", q.levels[1].unit, 402)
-- a targeted search for the same item is preferred when it is as young
env.setCommodity(7079, { { 402, 274, 4 }, { 413, 29 }, { 414, 176 } })
pb.noteSearch("commodity", 7079)
q = prices.quote(7079, 275)
check("an equally young complete search wins over the full scan", q.source, "search")
check("... with the own share measured by the client", q.ownMode, "measured")
check("... and the same cost", q.total, 110605)
check("... high quality", q.quality, "high")
-- the own share is never subtracted twice
check("own pieces are removed once", q.ownRemoved, 4)
-- an old search loses against a young full scan
env.advance(3 * 3600)
pb.noteSearch("commodity", 7079)       -- fresh search again
env.advance(10)
local stats = pb.stats()
check("statistics: records of two sources", stats.searchRecords >= 1 and stats.fullRecords >= 1, true)

-- own auction posted after the scan is not subtracted (and not guessed) -----------------------------------------------------------------------------------------------------------------
reset()
env.commodity[7079] = true
ForeverCraftShopping = { [999] = { items = { [7079] = 1 } } }
entries = {}
entry(7079, 4, 1608) entry(7079, 100, 40200)
env.owned = {}
assets.setOpen(true, false)
assets.captureOwned(time())
addon.auctionScan.start()
env.advance(1)
env.fire("REPLICATE_ITEM_LIST_UPDATE")
env.advance(30)
env.advance(120)
env.owned = { env.auction(1, 7079, 4, 402) }
assets.captureOwned(time())
q = prices.quote(7079, 10)
check("an own auction first seen after the scan, no posting time: uncertain, not subtracted", q.ownRemoved, 0)
check("... quality low", q.quality, "low")
check("... not exact", q.exact, false)
local record = assets.store().markets[prices.marketKey()].list[1]
record.postedAt = time() + 5
q = prices.quote(7079, 10)
env.advance(1)
q = prices.quote(7079, 10)
check("posted after the scan (posting time known): clearly not in the data", q.ownRemoved, 0)
check("... and certain", q.quality ~= "low", true)
record.postedAt = time() - 3600
env.advance(1)
q = prices.quote(7079, 10)
check("posted before the scan: subtracted", q.ownRemoved, 4)

-- storage stays small and old records go ------------------------------------------------------------------------------------------------------------------------------------------------
reset()
for itemID = 1, pb.LIMITS.searchItems + 20 do
    env.setCommodity(itemID, { { 100, 10 } })
    pb.noteSearch("commodity", itemID)
    env.advance(1)
end
pb.prune()
local count = 0
for _ in pairs(pb.root(nil, false)) do count = count + 1 end
check("search records are capped", count <= pb.LIMITS.searchItems, true)
env.advance(8 * 86400)
pb.prune()
count = 0
for _ in pairs(pb.root(nil, false)) do count = count + 1 end
check("records older than a week are dropped", count, 0)

-- old saved variables without a book ---------------------------------------------------------------------------------------------------------------------------------------------------------------
reset()
ForeverCraftPrices = { version = 1, markets = { [prices.marketKey()] = { items = { [5] = 10 }, seen = {} } }, lastKind = {} }
check("old data: no book, no error", prices.quote(5, 1).reasons[1], "noLevels")
check("... lookup still works", prices.lookup(5) ~= nil, true)

-- an old search loses against a young full scan --------------------------------------------------------------------------------------------------------------------------------------------
reset()
env.setCommodity(5012, { { 100, 10 } })
pb.noteSearch("commodity", 5012)
env.advance(3 * 3600)
local entry5012 = pb.root(nil, true)[5012]
entry5012.full = { at = time() - 60, commodity = true, complete = true, lots = false, ownMode = "none", lv = { 90, 10, 0, 1, 0 },
    nLevels = 1, depth = 10 }
q = prices.quote(5012, 5)
check("a 3 hour old search loses against a 1 minute old full scan", q.source, "full")
check("... and its price counts", q.total, 450)

-- the own name on full scan entries: counted once, together with the own auction list ------------------------------------------------------------------------------------------------
reset()
env.commodity[7079] = true
ForeverCraftShopping = { [999] = { items = { [7079] = 1 } } }
entries = {}
entry(7079, 4, 1608, "Me") entry(7079, 100, 40200)
env.owned = { env.auction(1, 7079, 4, 402) }
assets.setOpen(true, false)
assets.captureOwned(time() - 300)
addon.auctionScan.start()
env.advance(1)
env.fire("REPLICATE_ITEM_LIST_UPDATE")
env.advance(30)
q = prices.quote(7079, 100)
check("own pieces recognised by name AND by the auction list are removed once", q.ownRemoved, 4)
check("... 100 pieces: 100 foreign pieces at 402", q.total, 100 * 402)
check("full scan statistics count the named own pieces", prices.market(prices.marketKey()).full.levelsOwnNames, 4)

env.done()
