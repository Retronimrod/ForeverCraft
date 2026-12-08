-- Tooltips and guide windows name no data source (credits live in ForeverData's settings page).
local function read(path)
    local file = assert(io.open(path, "rb"))
    local text = file:read("*a")
    file:close()
    return (text:gsub("\r", ""))
end

local guide = read("ForeverCraft/GuideModel.lua")
local observed = assert(guide:match("local function observedLines.-\nend\n"))
assert(not observed:find("fdData", 1, true) and not observed:find("fdFrom", 1, true))
local collection = read("ForeverCraft/CollectionView.lua")
assert(not collection:find("fdData", 1, true) and not collection:find("fdFrom", 1, true))
local warnings = 0
for line in read("ForeverCraft/ForeverDataLocales.lua"):gmatch("gdWarn_vendorDatabase = \"([^\"]*)\"") do
    warnings = warnings + 1
    assert(not line:find("ForeverData", 1, true), line)
end
assert(warnings == 10, warnings)
print("no source hints: ok")
