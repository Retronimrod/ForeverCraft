-- Texts of the auction house window (CraftBoardLocales.lua, 0.1.231): every key exists in all eight catalogs, is
-- translated, keeps its placeholders, and every key the code asks for exists. MOCK ONLY.
-- Usage: lua tools/test_craftboard_locale.lua   (from the repository root)
local fails, passes = 0, 0
local function check(label, ok)
    if ok then passes = passes + 1 else fails = fails + 1 print("FAIL " .. label) end
end
GetLocale = function() return "enUS" end
local addon = { strings = { enUS = {}, deDE = {}, esES = {}, esMX = {} } }
assert(loadfile("ForeverCraft/CraftBoardLocales.lua"))("ForeverCraft", addon)
local LOCALES = { "enUS", "deDE", "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW" }
local function specs(text)
    local list = {}
    for spec in text:gmatch("%%[%-%d%.]*[sdfx%%]") do if spec ~= "%%" then list[#list + 1] = spec end end
    return table.concat(list, ",")
end
-- words and signs that are the same in several languages
local SAME = { ROI = true, ["[+]"] = true, ["[-]"] = true, ["[!]"] = true, ["%d min"] = true, ["%d h"] = true,
    Total = true, Source = true, Item = true, Profession = true, Categoria = true, Qtd = true }
local count = 0
for key, values in pairs(addon.craftBoardTexts) do
    count = count + 1
    check(key .. ": eight texts", #values == #LOCALES)
    local en = values[1]
    for index, locale in ipairs(LOCALES) do
        local text = rawget(addon.strings[locale], key)
        check(key .. " " .. locale .. ": present", type(text) == "string" and text ~= "")
        if type(text) == "string" then
            check(key .. " " .. locale .. ": placeholders", specs(text) == specs(en))
            check(key .. " " .. locale .. ": no line break", not text:find("[\r\n]"))
            if locale == "ruRU" or locale == "koKR" or locale == "zhTW" then
                check(key .. " " .. locale .. ": translated", text ~= en or SAME[en] == true)
            end
        end
    end
    check(key .. " esMX follows esES", rawget(addon.strings.esMX, key) == rawget(addon.strings.esES, key))
end
-- every key the code asks for
local function read(path)
    local file = assert(io.open(path, "rb"))
    local data = file:read("*a")
    file:close()
    return data
end
local used = {}
for _, path in ipairs({ "ForeverCraft/CraftBoard.lua", "ForeverCraft/CraftDetail.lua" }) do
    for key in read(path):gmatch('"(cb_[%w_]+)"') do used[key] = true end
    for key in read(path):gmatch('"(win[A-Z][%w]+)"') do used[key] = true end
end
local function expect(prefix, list) for _, name in ipairs(list) do used[prefix .. name] = true end end
expect("cb_q_", { "high", "medium", "low", "unreliable", "unknown" })
expect("cb_r_", { "outputUnknown", "outputVariable", "outputUnconfirmed", "bound", "tradeUnknown", "reagentChoice", "noReagents",
    "reagentQuantity", "materialMissing", "materialOld", "materialStale", "materialSpread", "noSellPrice", "ownOnly",
    "ownListings", "sellOld", "sellStale", "thinMarket", "singleSeller", "singleOffer", "priceOutlier", "noHistory",
    "feeEstimated", "implausible", "ok" })
for _, key in ipairs({ "mod_auctionhouse", "modDesc_auctionhouse", "modEffect_auctionhouse" }) do used[key] = true end
local keys = 0
for key in pairs(used) do
    if key:match("^cb_[%w_]+$") and key ~= "cb_" and not key:match("^cb_[qrx]_$") then
        keys = keys + 1
        check(key .. " exists", addon.craftBoardTexts[key] ~= nil)
    elseif key:match("^win") or key:match("^mod") then
        check(key .. " exists", addon.craftBoardTexts[key] ~= nil or key == "winSettings")
    end
end
-- every reason CraftProfit can give has a text
for reason in read("ForeverCraft/CraftProfit.lua"):gmatch('why%("([%w]+)"') do
    check("reason " .. reason .. " has a text", addon.craftBoardTexts["cb_r_" .. reason] ~= nil)
end
print(fails == 0 and ("ALL OK (%d checks, %d keys, %d used)  [mock, not an in-client test]"):format(passes, count, keys)
    or ("%d FAILED, %d ok"):format(fails, passes))
if fails > 0 then os.exit(1) end
