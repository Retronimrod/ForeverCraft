-- 0.1.227: cost lots (Costing.lua) and the recording of real costs (CostCapture.lua): purchases, crafting, FIFO,
-- reservation by auctions, stock reconciliation, characters, markets, reload, old saved variables, switching the module.
-- Mock only: the purchase and crafting events are the ones the Blizzard UI of build 71309 documents; whether the Forever client
-- sends them in this order is part of the open in-game check. Usage: lua tools/test_costing.lua
local env = assert(loadfile("tools/lib_cost_env.lua"))()
local check = env.check
local addon = env.addon
for _, name in ipairs({ "Locale", "ClientLocales", "CraftLocales", "GearLocales", "CollectionLocales", "GuideLocales",
    "PlanLocales", "ForeverDataLocales", "Prices", "Materials", "Economy", "Finance", "Assets", "PriceBook", "Costing",
    "CostCapture", "AuctionScan", "AuctionBook", "AuctionDiag" }) do env.load(name) end
addon.modules.init()
local prices, assets, costing, cap = addon.prices, addon.assets, addon.costing, addon.costCapture
local KEY = "Me-Forever"
local function market() return prices.marketKey() end

-- recipes
local recipes = {
    [555] = { id = 555, kind = "item", outputItemID = 14048, outputMin = 1, outputMax = 1, reagents = { [14047] = 5 } },
    [556] = { id = 556, kind = "item", outputItemID = 14049, outputMin = 1, outputMax = 1, reagents = { [14048] = 4 } },
    [557] = { id = 557, kind = "item", outputItemID = 14050, outputMin = 1, outputMax = 3, reagents = { [14047] = 2 } },
    [558] = { id = 558, kind = "item", outputItemID = 14051, outputMin = 1, outputMax = 1, reagents = { [14047] = 1 },
        hasChoice = true },
}
addon.recipeBook = { get = function(id) return recipes[id] end, materials = function(id)
    local r = recipes[id]
    return r and r.reagents, r and r.outputMin, r and r.outputMax, r and r.hasChoice
end }
C_Item.GetItemID = function(location) return location and location.itemID end
C_MerchantFrame = { GetItemInfo = function() return env.merchantInfo end }
GetMerchantItemLink = function() return env.merchantLink end
BuyMerchantItem, TakeInboxItem, AutoLootMailItem = function() end, function() end, function() end
GetInboxItem = function(_, attachment) if attachment == 1 and env.mailItem then return "x", env.mailItem, nil, 5 end end

local function reset()
    env.reset()
    env.merchantInfo, env.merchantLink, env.mailItem = nil, nil, nil
    costing.root(KEY)
    ForeverCraftFinance = ForeverCraftFinance or {}
end
env.fire("PLAYER_ENTERING_WORLD")
cap.installHooks()

local function pool(itemID, key) return costing.pool(key or KEY, itemID) end
local function ahBuy(itemID, quantity, unit, total, options)
    options = options or {}
    env.callHook(C_AuctionHouse, "StartCommoditiesPurchase", itemID, quantity)
    env.fire("COMMODITY_PRICE_UPDATED", unit, total)
    env.callHook(C_AuctionHouse, "ConfirmCommoditiesPurchase", itemID, quantity)
    if options.pay ~= false then env.money = env.money - (options.paid or total) end
    if options.result ~= "none" then
        if options.result == "failed" then env.fire("COMMODITY_PURCHASE_FAILED")
        else
            env.fire("COMMODITY_PURCHASE_SUCCEEDED")
            env.fire("COMMODITY_PURCHASED", itemID, options.eventQuantity or quantity)
        end
    end
    env.advance(2)
end

-- AH purchase of commodities -----------------------------------------------------------------------------------------------------------------
reset()
ahBuy(14047, 100, 100, 10000)
local p = pool(14047)
check("a successful purchase: 100 pieces", p.qty, 100)
check("... for the money really paid", p.total, 10000)
check("... one lot, although two events announced it", p.lots, 1)
check("... assigned with confirmed quality (quote = money change)", costing.sample(KEY, 14047).q, "confirmed")
check("... a purchase", costing.sample(KEY, 14047).kind, "purchase")
check("... from the auction house", costing.sample(KEY, 14047).src, "auction")

reset()
ahBuy(14047, 100, 100, 10000, { pay = false })
check("success event but no money change seen: the quote counts, quality quoted", costing.sample(KEY, 14047).q, "quoted")

reset()
ahBuy(14047, 100, 100, 10000, { result = "failed" })
check("a failed purchase creates no cost", pool(14047).qty, 0)
check("... and is counted", costing.root(KEY).stats.purchasesFailed, 1)

reset()
env.callHook(C_AuctionHouse, "StartCommoditiesPurchase", 14047, 100)
env.fire("COMMODITY_PRICE_UPDATED", 100, 10000)
env.callHook(C_AuctionHouse, "CancelCommoditiesPurchase")
env.advance(2)
check("a price query is no purchase", pool(14047).qty, 0)
check("a cancelled attempt creates no cost", costing.root(KEY).stats.purchasesCancelled, 1)
env.fire("COMMODITY_PURCHASE_SUCCEEDED")
env.advance(2)
check("a success event without an attempt of ours assigns nothing", pool(14047).qty, 0)
check("... it is counted as not assignable", costing.root(KEY).stats.purchasesUnassigned, 1)

reset()
env.callHook(C_AuctionHouse, "StartCommoditiesPurchase", 14047, 100)
env.fire("COMMODITY_PRICE_UPDATED", 100, 10000)
env.fire("COMMODITY_PURCHASE_SUCCEEDED")
env.advance(2)
check("a success event before any confirmation records nothing", pool(14047).qty, 0)

reset()
ahBuy(14047, 100, 100, 10000, { eventQuantity = 90 })
check("the event names another quantity than the confirmed one: not assignable, nothing recorded", pool(14047).qty, 0)

reset()
ahBuy(14047, 50, 100, 5000)
env.advance(3)
ahBuy(14047, 50, 100, 5000)
check("two identical real purchases are two lots", pool(14047).lots, 2)
check("... 100 pieces", pool(14047).qty, 100)

reset()
ahBuy(14047, 100, 100, 10000, { paid = 9990 })
check("quote and money change differ: the confirmed quote is used and the difference is counted",
    pool(14047).total .. "/" .. costing.root(KEY).stats.purchasesMismatch, "10000/1")

-- goods that arrive by mail never record anything
reset()
ahBuy(14047, 100, 100, 10000)
env.bags[14047] = 100
env.mailItem = 14047
env.callHook(_G, "TakeInboxItem", 1, 1)
env.fire("BAG_UPDATE_DELAYED")
env.advance(2)
check("receiving the goods by mail creates no second cost", pool(14047).lots .. "/" .. pool(14047).total, "1/10000")
check("... the lot is no longer in transit", costing.root(KEY).pools[14047][1].transit, nil)

-- single items
reset()
env.stack[7001] = 1
env.commodity[7001] = false
env.itemSearch[7001] = { rows = {
    { itemKey = { itemID = 7001 }, quantity = 1, buyoutAmount = 5200, auctionID = 42, containsOwnerItem = false } } }
env.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 7001, itemLevel = 0, itemSuffix = 0 })
env.callHook(C_AuctionHouse, "PlaceBid", 42, 5200)
env.money = env.money - 5200
env.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 42)
env.fire("ITEM_PURCHASED", 7001)
env.advance(2)
check("a bought single item: 1 piece for the buyout", pool(7001).qty .. "/" .. pool(7001).total, "1/5200")
reset()
env.itemSearch[7001] = { rows = {
    { itemKey = { itemID = 7001 }, quantity = 1, buyoutAmount = 5200, auctionID = 42, containsOwnerItem = false } } }
env.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 7001, itemLevel = 0, itemSuffix = 0 })
env.callHook(C_AuctionHouse, "PlaceBid", 42, 4000)
env.advance(2)
check("a bid below the buyout is no purchase", pool(7001).qty, 0)
reset()
env.stack[7002] = 200
env.callHook(C_AuctionHouse, "PlaceBid", 77, 900)
env.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 77)
env.fire("ITEM_PURCHASED", 7002)
env.advance(2)
check("a stackable item with an unknown quantity is not guessed", pool(7002).qty, 0)
check("... it is counted for the diagnosis", costing.root(KEY).stats.purchasesUnassigned, 1)

-- merchants --------------------------------------------------------------------------------------------------------------------------------------------
reset()
env.merchantInfo = { price = 250, stackCount = 5, hasExtendedCost = false }
env.merchantLink = "|cffffffff|Hitem:2589::::::::1:|h[Linen Cloth]|h|r"
env.callHook(_G, "BuyMerchantItem", 1, 10)
env.bags[2589] = 10
env.money = env.money - 500
env.advance(3)
check("a merchant purchase verified by money and bags: 10 pieces for 500", pool(2589).qty .. "/" .. pool(2589).total, "10/500")
check("... source merchant, verified", costing.sample(KEY, 2589).src .. "/" .. costing.sample(KEY, 2589).q, "merchant/verified")
reset()
env.merchantInfo = { price = 250, stackCount = 5, hasExtendedCost = false }
env.merchantLink = "|Hitem:2589::::::::1:|h[Linen Cloth]|h"
env.callHook(_G, "BuyMerchantItem", 1, 10)
env.advance(3)
check("nothing changed: a failed purchase records nothing", pool(2589).qty, 0)
check("... counted as failed", costing.root(KEY).stats.merchantFailed, 1)
reset()
env.merchantInfo = { price = 250, stackCount = 5, hasExtendedCost = false }
env.merchantLink = "|Hitem:2589::::::::1:|h[Linen Cloth]|h"
env.callHook(_G, "BuyMerchantItem", 1, 10)
env.bags[2589] = 10
env.money = env.money - 499
env.advance(3)
check("money and bags do not fit the price: not assigned", pool(2589).qty, 0)
check("... counted", costing.root(KEY).stats.merchantUnassigned, 1)
reset()
env.merchantInfo = { price = 250, stackCount = 1, hasExtendedCost = true }
env.callHook(_G, "BuyMerchantItem", 1, 1)
env.bags[2589] = 1
env.advance(3)
check("a purchase with other currency is no money cost", pool(2589).qty, 0)

-- FIFO ------------------------------------------------------------------------------------------------------------------------------------------------------------
reset()
check("10 pieces for 1 gold each", costing.addLot(KEY, 3000, 10, 100000, { kind = "purchase" }), true)
check("10 pieces for 2 gold each", costing.addLot(KEY, 3000, 10, 200000, { kind = "purchase" }), true)
check("20 pieces, 30 gold", pool(3000).qty .. "/" .. pool(3000).total, "20/300000")
local parts, taken = costing.take(KEY, 3000, 15)
local sum = costing.sum(parts)
check("15 pieces taken", taken, 15)
check("cost basis of the 15: 10 x 1 gold + 5 x 2 gold = 20 gold", sum.total, 200000)
check("remaining: 5 pieces for 10 gold", pool(3000).qty .. "/" .. pool(3000).total, "5/100000")
costing.restore(KEY, 3000, parts)
check("giving them back restores the pool exactly", pool(3000).qty .. "/" .. pool(3000).total .. "/" .. pool(3000).lots, "20/300000/2")

-- splitting never loses a copper
reset()
costing.addLot(KEY, 3001, 7, 100, { kind = "purchase" })
local total = 0
local pieces = {}
for _, n in ipairs({ 1, 2, 1, 3 }) do
    local part, count = costing.take(KEY, 3001, n)
    total = total + costing.sum(part).total
    pieces[#pieces + 1] = part
    check("part of " .. n, count, n)
end
check("the parts add up to the lot", total, 100)
check("nothing left", pool(3001).qty, 0)
costing.addLot(KEY, 3002, 3, 1000, { kind = "purchase" })
local rest = 0
for _ = 1, 3 do rest = rest + costing.sum((costing.take(KEY, 3002, 1))).total end
check("1000 copper over 3 pieces: 333 + 333 + 334, no loss", rest, 1000)

-- bad lots
check("a quantity of 0 is refused", costing.addLot(KEY, 3003, 0, 10, {}), false)
check("a negative total is refused", costing.addLot(KEY, 3003, 1, -1, {}), false)
check("a fractional quantity is refused", costing.addLot(KEY, 3003, 1.5, 10, {}), false)
check("a fractional total is refused", costing.addLot(KEY, 3003, 1, 10.5, {}), false)
check("the interface of 0.1.226 stores the total", assets.recordCostLot(3004, 4, 25, "purchase") and pool(3004).total, 100)
check("... and refuses a kind it does not know", assets.recordCostLot(3004, 4, 25, "guess"), false)

-- crafting -------------------------------------------------------------------------------------------------------------------------------------------------------------
local function craft(recipeID, runs, results)
    results = results or {}
    local r = recipes[recipeID]
    env.fire("UNIT_SPELLCAST_START", "player", "guid", recipeID)
    for itemID, need in pairs(r.reagents) do env.bags[itemID] = (env.bags[itemID] or 0) - runs * need end
    env.bags[r.outputItemID] = (env.bags[r.outputItemID] or 0) + (results.gain or runs * r.outputMin)
    for _ = 1, results.casts or runs do env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", recipeID) end
    env.advance(3)
end
reset()
env.bags[14047] = 100
ahBuy(14047, 100, 1000, 100000)
env.bags[14047] = 100
craft(555, 20)
check("100 cloth bought for 10 gold -> 20 bolts with the whole cost", pool(14048).qty .. "/" .. pool(14048).total, "20/100000")
check("... 50 silver per bolt", pool(14048).total / pool(14048).qty, 5000)
check("... the cloth lots are used up", pool(14047).qty, 0)
check("... a crafted lot", costing.sample(KEY, 14048).kind .. "/" .. costing.sample(KEY, 14048).q, "crafted/verified")
check("... nothing was estimated or unknown", pool(14048).est .. "/" .. tostring(pool(14048).gap), "0/false")
craft(556, 1)
check("4 bolts into a new product: 2 gold go into it", pool(14049).total, 20000)
check("the 16 remaining bolts keep 8 gold", pool(14048).qty .. "/" .. pool(14048).total, "16/80000")
check("the chain keeps the total: 10 gold", pool(14049).total + pool(14048).total, 100000)

-- partly completed queue (5 requested, 3 made)
reset()
costing.addLot(KEY, 14047, 100, 50000, { kind = "purchase" })
env.bags[14047] = 100
craft(555, 3, { casts = 5 })
check("a queue stopped after 3 of 5: only 3 runs are booked", pool(14048).qty, 3)
check("... for 15 cloth", pool(14047).qty, 85)
check("... cost of 15 cloth: 7500", pool(14048).total, 7500)
check("... counted as a partial queue", costing.root(KEY).stats.craftsPartial, 1)

-- cancelled
reset()
costing.addLot(KEY, 14047, 20, 10000, { kind = "purchase" })
env.bags[14047] = 20
env.fire("UNIT_SPELLCAST_START", "player", "guid", 555)
env.fire("UNIT_SPELLCAST_INTERRUPTED", "player", "guid", 555)
env.advance(3)
check("an interrupted craft with nothing used books nothing", pool(14048).qty .. "/" .. pool(14047).qty, "0/20")
check("... counted as cancelled", costing.root(KEY).stats.craftsCancelled, 1)

-- not clear: the bags do not fit the recipe
reset()
costing.addLot(KEY, 14047, 20, 10000, { kind = "purchase" })
env.bags[14047] = 20
env.fire("UNIT_SPELLCAST_START", "player", "guid", 555)
env.bags[14047] = 13
env.bags[14048] = 1
env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 555)
env.advance(3)
check("7 cloth for a recipe of 5: unclear, no cost is passed on", pool(14048).qty, 0)
check("... the cloth lots stay as they are", pool(14047).qty, 20)
check("... counted as unclear", costing.root(KEY).stats.craftsUnclear, 1)
reset()
costing.addLot(KEY, 14047, 20, 10000, { kind = "purchase" })
env.bags[14047] = 20
craft(555, 2, { gain = 3 })
check("an output that does not fit the recipe is unclear, but the used cloth is gone from the lots", pool(14047).qty, 10)
check("... and no cost is invented for the product", pool(14048).qty, 0)

-- reagents without a record: estimated apart, never mixed into the money
reset()
costing.addLot(KEY, 14047, 50, 50000, { kind = "purchase" })
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 600 end, GetAuctionAgeByItemID = function() return 0 end } } }
ForeverCraftDB.priceSeen = { [14047] = time() }
prices.invalidate()
env.bags[14047] = 100
craft(555, 20)
check("50 of 100 cloth had a cost: 500 gold... the known part is exactly the recorded money", pool(14048).total, 50000)
check("... the other 50 pieces are estimated at today's price", pool(14048).est, 50 * 600)
check("... nothing is unknown", tostring(pool(14048).gap), "false")
check("... counted as partly based", costing.root(KEY).stats.craftsPartialBasis, 1)
Auctionator, ForeverCraftDB.priceSeen = nil, nil
prices.invalidate()
reset()
costing.addLot(KEY, 14047, 50, 50000, { kind = "purchase" })
env.bags[14047] = 100
craft(555, 20)
check("without any price for the rest, the lot says part of it is unknown", tostring(pool(14048).gap), "true")
check("... and the known money is still exactly what was paid", pool(14048).total, 50000)
reset()
env.bags[14047] = 100
craft(555, 20)
check("no recorded cost and no price: no lot at all", pool(14048).qty, 0)
check("... counted", costing.root(KEY).stats.craftsNoBasis, 1)

-- variable output, optional reagents
reset()
costing.addLot(KEY, 14047, 10, 1000, { kind = "purchase" })
env.bags[14047] = 10
craft(557, 2, { gain = 4 })
check("a recipe with a range of results: the measured quantity in range is booked as a range", costing.sample(KEY, 14050).q, "range")
check("... with the whole cost of the 4 used cloth", pool(14050).total, 400)
reset()
env.bags[14047] = 10
costing.addLot(KEY, 14047, 10, 1000, { kind = "purchase" })
craft(558, 2)
check("a recipe with optional reagents is never booked", pool(14051).qty .. "/" .. pool(14047).qty, "0/10")

-- recipe of another cast, unknown spell
reset()
costing.addLot(KEY, 14047, 10, 1000, { kind = "purchase" })
env.fire("UNIT_SPELLCAST_START", "player", "guid", 99999)
env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 99999)
env.advance(3)
check("a spell that is no known recipe changes nothing", pool(14047).qty, 10)

-- auctions: hold, reservation, sale, cancel, expiry ----------------------------------------------------------------------------------------------------------
local function post(itemID, quantity, unit)
    env.callHook(C_AuctionHouse, "PostCommodity", { itemID = itemID }, 2, quantity, unit)
end
local function setOwned(list, at)
    env.owned = list
    assets.captureOwned(at or time())
end
local function rowsOf() return assets.rows(KEY, market(), time()) end

reset()
assets.setOpen(true, false)
env.commodity[8000] = true
costing.addLot(KEY, 8000, 10, 10000, { kind = "purchase" })
costing.addLot(KEY, 8000, 10, 20000, { kind = "purchase" })
post(8000, 15, 3000)
check("posting holds the cost lots of its pieces", pool(8000).qty .. "/" .. pool(8000).total, "5/10000")
check("... a hold is not yet a sale", costing.root(KEY).stats.settled, nil)
setOwned({ env.auction(1, 8000, 15, 3000) })
local res = costing.reservation(KEY, market(), 1)
check("the auction found in the list takes over the hold", res.covered .. "/" .. res.total, "15/20000")
check("... no second reservation was made", pool(8000).qty, 5)
local rows = rowsOf()
check("the row shows the recorded cost 20 gold... (copper)", rows[1].cost.total, 20000)
check("... as a real purchase cost, not an estimate", rows[1].cost.kind .. "/" .. tostring(rows[1].cost.estimate), "purchase/false")
check("... known money 20000", rows[1].cost.known, 20000)
check("a new market price cannot change it", (function()
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 99999 end, GetAuctionAgeByItemID = function() return 0 end } } }
    ForeverCraftDB.priceSeen = { [8000] = time() }
    prices.invalidate()
    local cost = rowsOf()[1].cost.total
    Auctionator, ForeverCraftDB.priceSeen = nil, nil
    prices.invalidate()
    return cost
end)(), 20000)

-- the sold entry has its own reservation key ("1:sold"), apart from a rest that may still be listed
-- sale: confirmed by the list, settled once by a later read that no longer lists it
env.advance(10)
setOwned({ env.auction(1, 8000, 15, 3000, { status = 1 }) })
check("a sold auction keeps its reserved cost until it is gone", costing.reservation(KEY, market(), "1:sold").covered, 15)
env.advance(120)
setOwned({})
check("one read without it: still reserved (a later read confirms)", costing.reservation(KEY, market(), "1:sold") ~= nil, true)
env.advance(120)
setOwned({})
check("a later read without it: the reserved cost is used up, exactly once", costing.reservation(KEY, market(), "1:sold"), nil)
check("... settled once", costing.root(KEY).stats.settled, 1)
check("... not presumed (the sold status was seen)", costing.root(KEY).stats.settledPresumed, nil)
check("... the pool does not get it back", pool(8000).qty, 5)
env.advance(120)
setOwned({})
check("more reads change nothing", costing.root(KEY).stats.settled, 1)
check("the sale is kept for the trade statistics, bounded", #costing.root(KEY).real, 1)
check("... with its cost basis", costing.root(KEY).real[1].total, 20000)

-- cancellation gives the lots back; posting again reserves them again
reset()
assets.setOpen(true, false)
env.commodity[8001] = true
costing.addLot(KEY, 8001, 10, 10000, { kind = "purchase" })
costing.addLot(KEY, 8001, 10, 20000, { kind = "purchase" })
post(8001, 10, 2000)
setOwned({ env.auction(1, 8001, 10, 2000) })
check("10 pieces reserved: the oldest lot", costing.reservation(KEY, market(), 1).total, 10000)
assets.markCancelled(1)
check("a cancelled auction gives its lots back", pool(8001).qty .. "/" .. pool(8001).total, "20/30000")
check("... they come back as the oldest again (FIFO order kept)", costing.sample(KEY, 8001).total, 10000)
check("... nothing was used up", costing.root(KEY).stats.settled, nil)
setOwned({})
post(8001, 10, 2500)
setOwned({ env.auction(2, 8001, 10, 2500) })
check("posting again reserves the same oldest lot", costing.reservation(KEY, market(), 2).total, 10000)
check("the cancelled auction's cost did not move to anything else", pool(8001).total, 20000)

-- expiry
reset()
assets.setOpen(true, false)
env.commodity[8002] = true
costing.addLot(KEY, 8002, 5, 5000, { kind = "purchase" })
post(8002, 5, 2000)
setOwned({ env.auction(1, 8002, 5, 2000, { timeLeftSeconds = 100 }) })
check("reserved", pool(8002).qty, 0)
env.advance(200)
rowsOf()
check("an expired auction gives its lots back (the goods are in the mail)", pool(8002).qty .. "/" .. pool(8002).total, "5/5000")
check("... they are in transit, so the stock check does not remove them", costing.root(KEY).pools[8002][1].transit ~= nil, true)

-- a failed posting returns the hold
reset()
assets.setOpen(true, false)
costing.addLot(KEY, 8003, 5, 5000, { kind = "purchase" })
post(8003, 5, 2000)
check("held", pool(8003).qty, 0)
env.fire("AUCTION_HOUSE_POST_ERROR")
check("a post error returns the hold", pool(8003).qty, 5)

-- a hold that never found its auction returns after a day
reset()
assets.setOpen(true, false)
costing.addLot(KEY, 8004, 5, 5000, { kind = "purchase" })
post(8004, 5, 2000)
env.advance(25 * 3600)
setOwned({})
check("a hold without an auction returns after a day", pool(8004).qty, 5)

-- two auctions of one item never share a lot
reset()
assets.setOpen(true, false)
env.commodity[8005] = true
costing.addLot(KEY, 8005, 10, 10000, { kind = "purchase" })
setOwned({ env.auction(1, 8005, 6, 2000), env.auction(2, 8005, 6, 2000) })
rows = rowsOf()
check("first auction: 6 covered", costing.reservation(KEY, market(), 1).covered, 6)
check("second: only the 4 remaining pieces are covered", costing.reservation(KEY, market(), 2).covered, 4)
check("the first auction's cost: 6000", rows[1].cost.total, 6000)
check("the lot is used by no more than its quantity", costing.reservation(KEY, market(), 1).total + costing.reservation(KEY, market(), 2).total, 10000)

-- stock reconciliation ------------------------------------------------------------------------------------------------------------------------------------------------
reset()
costing.addLot(KEY, 9000, 10, 10000, { kind = "purchase" })
costing.addLot(KEY, 9000, 10, 20000, { kind = "purchase" })
env.bags[9000] = 20
costing.reconcileAll(KEY)
env.advance(70)
costing.reconcileAll(KEY)
check("stock matches the lots: nothing changes", pool(9000).total, 30000)
env.bags[9000], env.bank[9000] = 10, 10
env.advance(70)
costing.reconcileAll(KEY)
env.advance(70)
costing.reconcileAll(KEY)
check("10 pieces moved to the bank: the total cost is unchanged", pool(9000).qty .. "/" .. pool(9000).total, "20/30000")
env.bags[9000], env.bank[9000] = 5, 10
costing.reconcileAll(KEY)
check("5 pieces missing: the first look only notes it", pool(9000).qty, 20)
env.advance(70)
costing.reconcileAll(KEY)
check("still missing a minute later: 5 pieces leave, the oldest first", pool(9000).qty .. "/" .. pool(9000).total, "15/25000")
check("... counted as unexplained", costing.root(KEY).stats.unexplainedQty, 5)
-- a brief dip is no deviation
env.bags[9000] = 0
costing.reconcileAll(KEY)
env.bags[9000] = 5
env.advance(70)
costing.reconcileAll(KEY)
check("a short dip that is back later changes nothing", pool(9000).qty, 15)
-- bag swap: stack split and merge do not touch the cost
env.bags[9000], env.bank[9000] = 15, nil
for _ = 1, 3 do env.advance(70) costing.reconcileAll(KEY) end
check("splitting and merging stacks changes nothing", pool(9000).total, 25000)

-- goods in transit are not removed
reset()
ahBuy(9001, 10, 100, 1000)
env.bags[9001] = 0
env.advance(70)
costing.reconcileAll(KEY)
env.advance(70)
costing.reconcileAll(KEY)
check("goods still in the mail are not taken out of the lots", pool(9001).qty, 10)
env.advance(32 * 86400)
costing.reconcileAll(KEY)
env.advance(70)
costing.reconcileAll(KEY)
check("after the mail period they are", pool(9001).qty, 0)

-- characters and markets ------------------------------------------------------------------------------------------------------------------------------------------------
reset()
costing.addLot(KEY, 9100, 10, 1000, { kind = "purchase" })
env.character = "Twink-Forever"
check("another character has its own lots", pool(9100, "Twink-Forever").qty, 0)
costing.addLot("Twink-Forever", 9100, 3, 900, { kind = "purchase" })
check("... and they stay apart", pool(9100, "Twink-Forever").total .. "/" .. pool(9100, KEY).total, "900/1000")
env.character = KEY
assets.setOpen(true, false)
env.commodity[9101] = true
costing.addLot(KEY, 9101, 4, 400, { kind = "purchase" })
setOwned({ env.auction(1, 9101, 4, 200) })
local horde = market()
prices.setKind("Alliance")
check("another market has another auction list", assets.rows(KEY, market(), time()), nil)
check("... the reservation of the first market is separate", costing.reservation(KEY, market(), 1), nil)
check("... and stays valid there", costing.reservation(KEY, horde, 1).covered, 4)
prices.setKind("Horde")

-- reload and old saved variables ---------------------------------------------------------------------------------------------------------------------------------------------
reset()
ahBuy(9200, 10, 100, 1000)
cap.state.commodity, cap.state.items = nil, {}
check("after a reload the lots are still there", pool(9200).qty .. "/" .. pool(9200).total, "10/1000")
ForeverCraftFinance = { assets = { [KEY] = { markets = {}, costLots = { [9201] = { { at = 5, qty = 5, unit = 100, kind = "purchase" } } } } } }
check("lots of the earlier interface are carried over", pool(9201).qty .. "/" .. pool(9201).total, "5/500")
check("... the old table is gone", ForeverCraftFinance.assets[KEY].costLots, nil)
ForeverCraftFinance = nil
check("no saved data at all: no error", pool(9202).qty, 0)

-- switching the module off and on ----------------------------------------------------------------------------------------------------------------------------------------------
reset()
addon.modules.set("finance", false)
ahBuy(9300, 10, 100, 1000)
check("module off: nothing is recorded", pool(9300).qty, 0)
addon.modules.set("finance", true)
ahBuy(9300, 10, 100, 1000)
check("module on again: recorded", pool(9300).qty, 10)

-- coverage and the diagnosis ------------------------------------------------------------------------------------------------------------------------------------------------------------
reset()
env.bags[9400] = 20
costing.addLot(KEY, 9400, 10, 1000, { kind = "purchase" })
local s = costing.coverage(KEY)
check("coverage: 20 pieces in stock, 10 with a cost basis", s.stock .. "/" .. s.covered, "20/10")
check("... money spent 1000", s.cash, 1000)
local diag = addon.auctionDiag
diag.collect()
local report = diag.text()
for _, heading in ipairs({ "Price levels", "Purchase tracking", "Crafting costs", "Cost lots", "Cost coverage" }) do
    check("diagnosis has the section " .. heading, report:find("== " .. heading, 1, true) ~= nil, true)
end
check("the diagnosis names no player", report:find("Twink", 1, true), nil)
check("... and no character key", report:find("Me-Forever", 1, true), nil)

env.done()
