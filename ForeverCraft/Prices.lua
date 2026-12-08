local _, addon = ...

-- 0.1.185: where a market price comes from. ForeverCraft's own auction house scan, TradeSkillMaster, Auctionator and
-- Auctioneer are sources in a chain the player orders; the first source with a valid price wins, a source without a
-- price passes the item on to the next one. Scanned prices are stored per realm and auction house market in
-- ForeverCraftPrices; nothing walks that table at login (items are looked up one by one when a price is asked for).

local prices = {}
addon.prices = prices

local SOURCES = { "ForeverCraft", "TSM", "Auctionator", "Auctioneer" }
prices.SOURCES = SOURCES
prices.TSM_PRESETS = { "DBMarket", "DBMinBuyout", "DBRegionMarketAvg" }

-- Texts ---------------------------------------------------------------------------------------------------------
local LOCALES = { "enUS", "deDE", "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW", "itIT", "zhCN" }
-- luacheck: push max_line_length 200
local texts = {
    priceOwnScan = { "Own AH scan", "Eigener AH-Scan", "Scan HV personnel", "Escaneo propio de la SH",
        "Varredura própria da CL", "Собственное сканирование АХ", "자체 경매장 스캔", "自行掃描拍賣場",
        "Scansione propria della CA", "自行扫描拍卖行" },
    settingsPriceOrder = { "Price source order", "Reihenfolge der Preisquellen", "Ordre des sources de prix",
        "Orden de las fuentes de precio", "Ordem das fontes de preço", "Порядок источников цен",
        "가격 출처 순서", "價格來源順序", "Ordine delle fonti di prezzo", "价格来源顺序" },
    settingsPriceOrderDetail = { "The first source with a valid price is used; a source without a price passes the item on to the next one. ^ moves a source up.",
        "Es zählt die erste Quelle mit gültigem Preis; fehlt dort ein Preis, wird die nächste gefragt. ^ schiebt eine Quelle nach oben.",
        "La première source avec un prix valide est utilisée ; sans prix, la suivante est consultée. ^ monte une source.",
        "Se usa la primera fuente con precio válido; sin precio se consulta la siguiente. ^ sube una fuente.",
        "Vale a primeira fonte com preço válido; sem preço, passa-se à próxima. ^ sobe uma fonte.",
        "Используется первый источник с действительной ценой, иначе следующий. ^ поднимает источник.",
        "유효한 가격이 있는 첫 출처를 사용하며, 없으면 다음 출처를 확인합니다. ^ 로 위로 이동.",
        "使用第一個有有效價格的來源；沒有價格則改問下一個。^ 可上移來源。",
        "Si usa la prima fonte con prezzo valido; senza prezzo passa alla successiva. ^ sposta in alto.",
        "使用第一个有有效价格的来源；没有价格则改问下一个。^ 可上移来源。" },
    settingsPriceOn = { "on", "an", "activée", "activa", "ativa", "вкл.", "켜짐", "開", "attiva", "开" },
    settingsPriceOff = { "off", "aus", "désactivée", "desactivada", "desativada", "выкл.", "꺼짐", "關", "disattivata", "关" },
    settingsPriceMissing = { "not available", "nicht vorhanden", "indisponible", "no disponible", "indisponível",
        "недоступно", "사용 불가", "不可用", "non disponibile", "不可用" },
    settingsTsmValue = { "TSM price: %s", "TSM-Preis: %s", "Prix TSM : %s", "Precio TSM: %s", "Preço TSM: %s",
        "Цена TSM: %s", "TSM 가격: %s", "TSM 價格：%s", "Prezzo TSM: %s", "TSM 价格：%s" },
    pxMin = { "%d min", "%d Min.", "%d min", "%d min", "%d min", "%d мин", "%d분", "%d 分鐘", "%d min", "%d 分钟" },
    pxHour = { "%d h", "%d Std.", "%d h", "%d h", "%d h", "%d ч", "%d시간", "%d 小時", "%d h", "%d 小时" },
    pxDay = { "%d d", "%d T.", "%d j", "%d d", "%d d", "%d дн.", "%d일", "%d 天", "%d g", "%d 天" },
    pxAgeLine = { "%s, %s old", "%s, Stand vor %s", "%s, il y a %s", "%s, de hace %s", "%s, de %s atrás",
        "%s, возраст %s", "%s, %s 전", "%s，%s前", "%s, %s fa", "%s，%s前" },
}
-- luacheck: pop
for key, values in pairs(texts) do
    for index, locale in ipairs(LOCALES) do
        local catalog = addon.strings[locale]
        if not catalog then
            catalog = setmetatable({}, { __index = addon.strings.enUS })
            addon.strings[locale] = catalog
        end
        catalog[key] = values[index]
    end
end
addon.strings.enGB = addon.strings.enGB or addon.strings.enUS
addon.strings.esMX = addon.strings.esMX or addon.strings.esES

local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end

-- "5 min", "3 h", "2 d" for an age in seconds
function prices.ageText(seconds)
    if not seconds then return nil end
    if seconds < 3600 then return text("pxMin"):format(math.max(1, math.floor(seconds / 60))) end
    if seconds < 86400 then return text("pxHour"):format(math.floor(seconds / 3600)) end
    return text("pxDay"):format(math.floor(seconds / 86400))
end

-- Storage -------------------------------------------------------------------------------------------------------
-- ForeverCraftPrices = { version = 1, lastKind = { [realm] = "Alliance"|"Horde"|"Neutral"|... },
--   markets = { ["Realm|Kind"] = { full = { at, auctions, items }, items = { [itemID] = unit copper | false },
--                                  seen = { [itemID] = time } } } }
-- items holds the cheapest instant-buy price per piece; false = scanned and nothing offered. A full scan sets
-- full.at for everything it contains; a targeted scan of single items writes seen[itemID].
local DB_VERSION = 1

function prices.db()
    if type(ForeverCraftPrices) ~= "table" then ForeverCraftPrices = {} end
    local db = ForeverCraftPrices
    db.version = db.version or DB_VERSION
    db.markets = db.markets or {}
    db.lastKind = db.lastKind or {}
    return db
end

local function realmName()
    local realm = GetNormalizedRealmName and GetNormalizedRealmName()
    if not realm or realm == "" then realm = GetRealmName and GetRealmName() end
    if not realm or realm == "" then realm = "Forever" end
    return realm
end
prices.realmName = realmName

-- The market a lookup uses: the last auction house kind used on this realm, else the character's faction.
function prices.marketKey(kind)
    local db = prices.db()
    local realm = realmName()
    kind = kind or db.lastKind[realm] or (UnitFactionGroup and UnitFactionGroup("player")) or "default"
    return realm .. "|" .. kind
end

function prices.market(key, create)
    local db = prices.db()
    local market = db.markets[key]
    if not market and create then
        market = { items = {}, seen = {} }
        db.markets[key] = market
    end
    return market
end

function prices.setKind(kind)
    if kind then prices.db().lastKind[realmName()] = kind end
end

-- Own scan: unit price and its age in seconds, or nil
local function scanned(itemID)
    local db = rawget(_G, "ForeverCraftPrices")
    if type(db) ~= "table" or not db.markets then return end
    local market = db.markets[prices.marketKey()]
    local unit = market and market.items and market.items[itemID]
    if not unit or unit <= 0 then return end
    local at = market.seen and market.seen[itemID] or market.full and market.full.at
    return unit, at and math.max(0, time() - at) or nil
end
prices.scanned = scanned

-- TSM -----------------------------------------------------------------------------------------------------------
function prices.tsmAvailable()
    local api = rawget(_G, "TSM_API")
    return type(api) == "table" and type(api.GetCustomPriceValue) == "function"
end

function prices.tsmExpression()
    local db = ForeverCraftDB
    local expression = db and db.tsmPrice
    return type(expression) == "string" and expression ~= "" and expression or prices.TSM_PRESETS[1]
end

local function tsmPrice(itemID)
    if not prices.tsmAvailable() then return end
    local api = _G.TSM_API
    local expression = prices.tsmExpression()
    if api.IsCustomPriceValid then
        local ok, valid = pcall(api.IsCustomPriceValid, expression)
        if ok and valid == false then return end
    end
    local itemString = "i:" .. itemID
    if api.ToItemString then
        local ok, converted = pcall(api.ToItemString, "item:" .. itemID)
        if ok and type(converted) == "string" then itemString = converted end
    end
    local ok, value = pcall(api.GetCustomPriceValue, expression, itemString)
    if ok and type(value) == "number" and value > 0 and value < math.huge then return value, expression end
end

-- Auctionator / Auctioneer (unchanged ways of asking) -------------------------------------------------------------
local function auctionatorPrice(itemID)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not api or not api.GetAuctionPriceByItemID then return end
    local ok, price = pcall(api.GetAuctionPriceByItemID, "ForeverCraft", itemID)
    if not (ok and type(price) == "number" and price > 0 and price < math.huge) then return end
    local age
    if api.GetAuctionAgeByItemID then
        local okAge, days = pcall(api.GetAuctionAgeByItemID, "ForeverCraft", itemID)
        if okAge and type(days) == "number" then age = days * 86400 end
    end
    return price, nil, age
end

local function auctioneerPrice(itemID)
    local api = AucAdvanced and AucAdvanced.API
    if not api or not api.GetMarketValue then return end
    local ok, price = pcall(api.GetMarketValue, itemID)
    if ok and type(price) == "number" and price > 0 and price < math.huge then return price end
end

local READERS = {
    ForeverCraft = scanned,
    TSM = tsmPrice,
    Auctionator = auctionatorPrice,
    Auctioneer = auctioneerPrice,
}

-- Which sources exist right now (an installed addon, or the own scan) and whether the player left them on
function prices.available(source)
    if source == "ForeverCraft" then return true end
    if source == "TSM" then return prices.tsmAvailable() end
    if source == "Auctionator" then return Auctionator and Auctionator.API and Auctionator.API.v1 and true or false end
    if source == "Auctioneer" then return AucAdvanced and AucAdvanced.API and true or false end
    return false
end

function prices.enabled(source)
    local off = ForeverCraftDB and ForeverCraftDB.priceOff
    return not (type(off) == "table" and off[source])
end

-- The order the player chose; without a choice the earlier preference stays: Auctioneer first unless "prefer
-- Auctionator" was set, then the new sources. Always lists every source exactly once.
function prices.order()
    local db = ForeverCraftDB
    local chosen = db and db.priceOrder
    local list, seen = {}, {}
    local function add(source)
        if READERS[source] and not seen[source] then seen[source], list[#list + 1] = true, source end
    end
    if type(chosen) == "table" then
        for _, source in ipairs(chosen) do add(source) end
    elseif db and db.preferAuctionator then
        add("Auctionator"); add("Auctioneer")
    else
        add("Auctioneer"); add("Auctionator")
    end
    for _, source in ipairs(SOURCES) do add(source) end
    return list
end

function prices.setOrder(list)
    ForeverCraftDB = ForeverCraftDB or {}
    ForeverCraftDB.priceOrder = list
    prices.invalidate()
end

function prices.setEnabled(source, on)
    ForeverCraftDB = ForeverCraftDB or {}
    ForeverCraftDB.priceOff = ForeverCraftDB.priceOff or {}
    ForeverCraftDB.priceOff[source] = (not on) or nil
    prices.invalidate()
end

-- The price of one piece from the first source in the chain that has a valid one.
-- -> { unit, source, detail, age (seconds or nil) } or nil
local memo, memoAt, memoKey = {}, 0, nil
function prices.invalidate() memo = {} end

function prices.lookup(itemID)
    local db = ForeverCraftDB
    if db and db.showMarketPrices == false then return end
    local now = time()
    local marketKey = prices.marketKey()
    if now ~= memoAt or marketKey ~= memoKey then memo, memoAt, memoKey = {}, now, marketKey end
    local cached = memo[itemID]
    if cached ~= nil then return cached or nil end
    local found
    for _, source in ipairs(prices.order()) do
        if prices.enabled(source) then
            local unit, detail, age = READERS[source](itemID)
            if unit then
                if source == "ForeverCraft" then age = detail detail = nil end
                found = { unit = unit, source = source, detail = detail, age = age }
                break
            end
        end
    end
    memo[itemID] = found or false
    return found
end

-- Source name and age for a display line, e.g. "TSM (DBMarket), 12 min"
function prices.describe(info)
    if not info then return nil end
    local label = addon.PriceSourceLabel(info.source)
    local age = prices.ageText(info.age)
    if age then return text("pxAgeLine"):format(label, age) end
    return label
end

-- Age in seconds of the price a lookup would use; nil when the source tells no age
function prices.age(itemID)
    local info = prices.lookup(itemID)
    return info and info.age or nil
end
