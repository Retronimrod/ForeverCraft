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

-- 0.1.224: one scale for the age of every price (upper limits in seconds).
prices.FRESH = { current = 30 * 60, limited = 2 * 3600, stale = 6 * 3600 }

-- "current", "limited", "stale" (usable), "outdated" (too old for recommendations) or "unknown" (no time known)
function prices.status(age)
    if not age then return "unknown" end
    if age <= prices.FRESH.current then return "current" end
    if age <= prices.FRESH.limited then return "limited" end
    if age <= prices.FRESH.stale then return "stale" end
    return "outdated"
end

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
    settingsPriceOrderDetail = {
        "The first source with a valid price is used. If it is older than 6 hours and a later source has a newer one, the newer one counts. ^ moves a source up.",
        "Es zählt die erste Quelle mit gültigem Preis. Ist er älter als 6 Stunden und eine spätere Quelle hat einen neueren, zählt der neuere. ^ schiebt eine Quelle nach oben.",
        "La première source avec un prix valide est utilisée. S'il a plus de 6 heures et qu'une source suivante en a un plus récent, c'est ce dernier qui compte. ^ monte une source.",
        "Se usa la primera fuente con precio válido. Si tiene más de 6 horas y una fuente posterior tiene uno más reciente, vale el más reciente. ^ sube una fuente.",
        "Vale a primeira fonte com preço válido. Se tiver mais de 6 horas e uma fonte seguinte tiver um mais recente, vale o mais recente. ^ sobe uma fonte.",
        "Используется первый источник с ценой. Если ей больше 6 часов, а у следующего источника есть более свежая, берётся она. ^ поднимает источник.",
        "유효한 가격이 있는 첫 출처를 사용합니다. 6시간보다 오래되었고 다음 출처에 더 새 가격이 있으면 그 가격을 사용합니다. ^ 로 위로 이동.",
        "使用第一個有價格的來源。若該價格超過 6 小時，而後面的來源有較新的價格，則採用較新者。^ 可上移來源。",
        "Si usa la prima fonte con un prezzo valido. Se ha più di 6 ore e una fonte successiva ne ha uno più recente, vale quello più recente. ^ sposta in alto.",
        "使用第一个有价格的来源。若该价格超过 6 小时，而后面的来源有更新的价格，则采用更新者。^ 可上移来源。" },
    pxMarketValue = { "market value", "Marktwert", "valeur du marché", "valor de mercado", "valor de mercado",
        "рыночная стоимость", "시장 가치", "市場價值", "valore di mercato", "市场价值" },
    pxOutdated = { "outdated", "veraltet", "périmé", "desactualizado", "desatualizado", "устарела", "오래됨", "已過時",
        "non aggiornato", "已过时" },
    pxFeeEstimated = { "(estimated fee)", "(Gebühr geschätzt)", "(frais estimés)", "(comisión estimada)",
        "(taxa estimada)", "(комиссия оценочная)", "(수수료 추정)", "（手續費為估計值）", "(commissione stimata)",
        "（手续费为估算值）" },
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

-- DBMinBuyout is the cheapest offer of TSM's last scan; every other expression is a computed market value.
-- TSM tells no time of either.
local function tsmKind(expression) return expression == "DBMinBuyout" and "offer" or "market" end

-- Auctionator / Auctioneer (unchanged ways of asking) -------------------------------------------------------------
local function auctionatorPrice(itemID)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not api or not api.GetAuctionPriceByItemID then return end
    local ok, price = pcall(api.GetAuctionPriceByItemID, "ForeverCraft", itemID)
    if not (ok and type(price) == "number" and price > 0 and price < math.huge) then return end
    -- Auctionator knows the age in whole days only. The time of day is known when ForeverCraft saw the price being
    -- written; "today" without that is an unknown age, not a fresh one.
    local age
    local seen = ForeverCraftDB and ForeverCraftDB.priceSeen and ForeverCraftDB.priceSeen[itemID]
    local days
    if api.GetAuctionAgeByItemID then
        local okAge, value = pcall(api.GetAuctionAgeByItemID, "ForeverCraft", itemID)
        if okAge and type(value) == "number" then days = value end
    end
    if seen and (not days or days < 1) then
        age = math.max(0, time() - seen)
    elseif days and days >= 1 then
        age = days * 86400
    end
    return price, nil, age
end

local function auctioneerPrice(itemID)
    local api = AucAdvanced and AucAdvanced.API
    if not api or not api.GetMarketValue then return end
    local ok, price = pcall(api.GetMarketValue, itemID)
    if ok and type(price) == "number" and price > 0 and price < math.huge then return price end
end

-- every reader answers unit, detail, age, kind ("offer": a listing that was seen, "market": a computed value)
local READERS = {
    ForeverCraft = function(itemID)
        local unit, age = scanned(itemID)
        return unit, nil, age, "offer"
    end,
    TSM = function(itemID)
        local unit, expression = tsmPrice(itemID)
        return unit, expression, nil, expression and tsmKind(expression)
    end,
    Auctionator = function(itemID)
        local unit, detail, age = auctionatorPrice(itemID)
        return unit, detail, age, "offer"
    end,
    Auctioneer = function(itemID) return auctioneerPrice(itemID), nil, nil, "market" end,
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

-- Everything known about one source's price, or nil. `available` stays nil: no source tells how many pieces can be
-- bought at this price. `reliable` marks a seen listing that is young enough to base a recommendation on.
function prices.probe(source, itemID)
    local reader = READERS[source]
    if not reader then return end
    local unit, detail, age, kind = reader(itemID)
    if not unit then return end
    local status = prices.status(age)
    local reliable = kind == "offer" and age ~= nil and age <= prices.FRESH.stale
    local reason
    if kind == "market" then reason = "marketValue"
    elseif status == "unknown" then reason = "unknownAge"
    elseif status == "outdated" then reason = "outdated" end
    return { unit = unit, source = source, detail = detail, age = age, at = age and time() - age or nil, kind = kind,
        status = status, reliable = reliable, estimate = not (reliable and status ~= "stale"), reason = reason,
        available = nil }
end

-- The first valid price of the chain stands as long as it is current or limited (up to 2 hours) or of unknown age.
-- When it is stale (2 to 6 hours) a later source whose price is current wins; when it is outdated (older than 6
-- hours) any later usable price wins (0.1.224: a 5 hour old price no longer beats one of 5 minutes). A price of
-- unknown age never pushes another one aside.
local function choose(itemID)
    local first
    for _, source in ipairs(prices.order()) do
        if prices.enabled(source) then
            local info = prices.probe(source, itemID)
            if info then
                if not first then
                    first = info
                    if info.status ~= "outdated" and info.status ~= "stale" then return info end
                elseif info.status == "current"
                    or (first.status == "outdated" and info.status ~= "outdated" and info.status ~= "unknown") then
                    info.skipped = first.source
                    return info
                end
            end
        end
    end
    return first
end

-- Only a seen listing of usable age proves that something could be bought; a market value never does.
local function chooseOffer(itemID)
    for _, source in ipairs(prices.order()) do
        if prices.enabled(source) then
            local info = prices.probe(source, itemID)
            if info and info.reliable then return info end
        end
    end
end

-- The price of one piece. purpose nil: the best estimate; "offer": only a listing that can still be expected.
-- -> { unit, source, detail, age, at, kind, status, reliable, estimate, reason, available } or nil
local memo, memoAt, memoKey = {}, 0, nil
local revision = 0
function prices.revision() return revision end
function prices.invalidate() memo = {} revision = revision + 1 end

function prices.lookup(itemID, purpose)
    local db = ForeverCraftDB
    if db and db.showMarketPrices == false then return end
    if purpose == "offer" then return chooseOffer(itemID) end
    local now = time()
    local marketKey = prices.marketKey()
    if now ~= memoAt or marketKey ~= memoKey then memo, memoAt, memoKey = {}, now, marketKey end
    local cached = memo[itemID]
    if cached ~= nil then return cached or nil end
    local found = choose(itemID)
    memo[itemID] = found or false
    return found
end

-- Source name and age for a display line, e.g. "TSM (DBMarket), 12 min"
function prices.describe(info)
    if not info then return nil end
    local label = addon.PriceSourceLabel(info.source)
    local age = prices.ageText(info.age)
    if age then label = text("pxAgeLine"):format(label, age) end
    if info.kind == "market" then label = label .. ", " .. text("pxMarketValue") end
    if info.status == "outdated" then label = label .. ", " .. text("pxOutdated") end
    return label
end

-- Age in seconds of the price a lookup would use; nil when the source tells no age
function prices.age(itemID)
    local info = prices.lookup(itemID)
    return info and info.age or nil
end
