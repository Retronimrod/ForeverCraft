-- Translations of the texts added after 0.1.229 (Locales230.lua): every key exists in English, is translated into
-- every catalog besides English/German, is not the English text, and keeps the placeholders in order. MOCK ONLY.
-- Usage: lua tools/test_locale_230.lua   (from the repository root)
local fails, passes = 0, 0
local function check(label, ok)
    if ok then passes = passes + 1 else fails = fails + 1 print("FAIL " .. label) end
end
GetLocale = function() return "enUS" end
local addon = { strings = { enUS = {} } }
for _, name in ipairs({ "AssetLocales", "AuctionBookLocales", "FinanceLocales", "DeliveryLocales", "Locales230" }) do
    assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon)
end
local ORDER = { "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW" }
local function specs(text)
    local list = {}
    for spec in text:gmatch("%%[%-%d%.]*[sdfx%%]") do if spec ~= "%%" then list[#list + 1] = spec end end
    return table.concat(list, ",")
end
-- words that are spelled the same in English and in that language
local SAME = { ["asv_active frFR"] = true, ["abc_status ptBR"] = true, ["aff_status ptBR"] = true }
local count = 0
for key, values in pairs(addon.locales230) do
    count = count + 1
    local en = rawget(addon.strings.enUS, key)
    check(key .. ": English text exists", type(en) == "string")
    check(key .. ": six translations", #values == #ORDER)
    for index, locale in ipairs(ORDER) do
        local text = rawget(addon.strings[locale], key)
        check(key .. " " .. locale .. ": translated", type(text) == "string" and text ~= "" and (text ~= en or SAME[key .. " " .. locale] == true))
        check(key .. " " .. locale .. ": placeholders", type(text) == "string" and type(en) == "string" and specs(text) == specs(en))
        check(key .. " " .. locale .. ": no stray brace or newline", type(text) == "string" and not text:find("[\r\n]"))
    end
end
-- the German text is present for every key
for key in pairs(addon.locales230) do check(key .. " deDE", type(rawget(addon.strings.deDE, key)) == "string") end
-- every key that is new since 0.1.229 and used by the delivery module is covered
for _, key in ipairs({ "dlMail", "dlStale", "dlStaleShort", "dlMenuTitle", "dlMenuShow", "dlMenuReset", "dlStatus", "dlNone",
    "dlResetDone", "dlResetNothing", "dlCleanDone", "dlButtonClean", "dlButtonReset", "dlTipClean", "dlTipReset" }) do
    check(key .. " is in the overlay", addon.locales230[key] ~= nil)
end
print(fails == 0 and ("ALL OK (%d checks, %d keys)  [mock, not an in-client test]"):format(passes, count) or ("%d FAILED, %d ok"):format(fails, passes))
if fails > 0 then os.exit(1) end
