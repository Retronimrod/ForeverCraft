-- Loads every file of the real TOC in its order, initialises the addon through ADDON_LOADED and types /fcscan the way
-- the client hands it over. Mock only: frames and client calls are stand-ins.
-- Usage: lua tools/test_slash.lua
local fails = 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

time = function() return 100000 end
GetTime = function() return 1000 end
date = os.date
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end }

-- frames: every method exists, the few the test looks at remember their value
local frames, newFrame = {}, nil
function newFrame()
    local frame = { scripts = {}, events = {}, shown = false }
    setmetatable(frame, { __index = function(_, key)
        if type(key) ~= "string" then return end
        if key == "RegisterEvent" then return function(self, event) self.events[event] = true end end
        if key == "UnregisterEvent" then return function(self, event) self.events[event] = nil end end
        if key == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
        if key == "Show" then return function(self) self.shown = true end end
        if key == "Hide" then return function(self) self.shown = false end end
        if key == "IsShown" or key == "IsVisible" then return function(self) return self.shown end end
        if key == "SetText" then return function(self, value) self.text = value end end
        if key == "GetText" then return function(self) return self.text end end
        if key == "GetWidth" or key == "GetHeight" then return function() return 800 end end
        if key == "GetScale" or key == "GetEffectiveScale" then return function() return 1 end end
        if key == "GetFrameLevel" or key == "GetNumPoints" then return function() return 1 end end
        if key:match("^Create") then return function() return newFrame() end end
        if key:match("^[A-Z]") then return function() end end
    end })
    frames[#frames + 1] = frame
    return frame
end
CreateFrame = newFrame
UIParent, AuctionHouseFrame = newFrame(), newFrame()
SlashCmdList, UISpecialFrames, StaticPopupDialogs = {}, {}, {}
hooksecurefunc = function() end
C_Item = { GetItemInfo = function() end, GetItemInfoInstant = function() end }
InCombatLockdown = function() return false end
GetLocale = function() return "enUS" end
UnitName = function() return "Me" end
UnitExists = function() return false end
GetRealmName = function() return "Testrealm" end
GetNormalizedRealmName = function() return "Testrealm" end
GetBuildInfo = function() return "1.60.1", "71309", "", 16001 end
C_AddOns = { GetAddOnMetadata = function() return "0.0.test" end, IsAddOnLoaded = function() return false end }
local said = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, line) said[#said + 1] = line end }

-- the TOC ---------------------------------------------------------------------------------------------------------
local files, position = {}, {}
for line in io.lines("ForeverCraft/ForeverCraft_Forever.toc") do
    local name = line:match("^%s*([^#%s][^\r\n]-%.lua)%s*$")
    if name then files[#files + 1] = name position[name] = #files end
end
local addon, broken = {}, {}
for _, name in ipairs(files) do
    local chunk, err = loadfile("ForeverCraft/" .. name)
    local ok = chunk ~= nil
    if ok then ok, err = pcall(chunk, "ForeverCraft", addon) end
    if not ok then broken[#broken + 1] = name .. ": " .. tostring(err) end
end
check("every file of the TOC loads", table.concat(broken, "\n"), "")
check("diagnosis after the scanner", position["AuctionScan.lua"] < position["AuctionDiag.lua"], true)
check("report window before the layout report", position["ReportWindow.lua"] < position["LayoutDiag.lua"], true)
check("diagnosis registered", type(addon.auctionDiag), "table")
check("report window registered", type(addon.CreateReportWindow), "function")

-- one registration of the command, in one file
local owners = {}
for _, name in ipairs(files) do
    local handle = io.open("ForeverCraft/" .. name, "rb")
    local source = handle:read("*a")
    handle:close()
    for _ in source:gmatch('"/fcscan"%s*\n') do owners[#owners + 1] = name end
    for _ in source:gmatch("SlashCmdList%.FCSCAN%s*=") do owners[#owners + 1] = name .. "=" end
end
check("one /fcscan registration", table.concat(owners, ","), "AuctionScan.lua,AuctionScan.lua=")
check("slash name", SLASH_FCSCAN1, "/fcscan")

local function fire(event, ...)
    for _, frame in ipairs(frames) do
        if frame.events[event] and frame.scripts.OnEvent then frame.scripts.OnEvent(frame, event, ...) end
    end
end
local ok, err = pcall(fire, "ADDON_LOADED", "ForeverCraft")
check("initialisation", ok and "" or tostring(err), "")

local function registered(event)
    for _, frame in ipairs(frames) do if frame.events[event] then return true end end
    return false
end
for _, event in ipairs({ "OWNED_AUCTIONS_UPDATED", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED",
    "MAIL_SHOW", "MAIL_INBOX_UPDATE" }) do
    check("listening before the window exists: " .. event, registered(event), true)
end

local function type_(message)
    said = {}
    SlashCmdList.FCSCAN(message)
end
local function chat() return table.concat(said, "\n") end

check("no window before the command", addon.auctionDiag.window, nil)
for _, message in ipairs({ "diag", "DIAG", "diag chat" }) do
    if addon.auctionDiag.window then addon.auctionDiag.window:Hide() end
    type_(message)
    check("/fcscan " .. message .. " shows the window",
        addon.auctionDiag.window and addon.auctionDiag.window:IsShown(), true)
    check("/fcscan " .. message .. " writes nothing to the chat", chat(), "")
end
check("report filled", addon.auctionDiag.window.edit.text:find("auction house diagnosis", 1, true) ~= nil, true)

addon.auctionDiag.window:Hide()
type_("api")
check("/fcscan api lists the calls", chat():find("C_AuctionHouse:", 1, true) ~= nil, true)
check("/fcscan api names the version", chat():find("0.0.test", 1, true) ~= nil, true)
check("/fcscan api opens no window", addon.auctionDiag.window:IsShown(), false)

-- without the diagnosis the command says so instead of showing the old list
local diag = addon.auctionDiag
addon.auctionDiag = nil
type_("diag")
check("missing diagnosis: reason", chat():find("AuctionDiag.lua is not loaded", 1, true) ~= nil, true)
check("missing diagnosis: version", chat():find("0.0.test", 1, true) ~= nil, true)
check("missing diagnosis: no API list", chat():find("C_AuctionHouse", 1, true), nil)
addon.auctionDiag = { show = function() error("boom") end }
type_("diag")
check("failing window: reason shown", chat():find("boom", 1, true) ~= nil, true)
addon.auctionDiag = diag

-- the reported sales: whole amounts of 2 to 50 pieces at 2712c each; what the API field means stays open
local sold = { { 2, 5424 }, { 3, 8136 }, { 5, 13560 }, { 9, 24408 }, { 24, 65088 }, { 50, 135600 } }
for _, sale in ipairs(sold) do check("reported amount " .. sale[1], sale[1] * 2712, sale[2]) end
Enum = { AuctionStatus = { Active = 0, Sold = 1 } }
local rows = {}
for index, sale in ipairs(sold) do
    rows[index] = { auctionID = index, status = 1, quantity = sale[1], buyoutAmount = sale[2], itemKey = { itemID = 14047 } }
end
rows[#rows + 1] = { auctionID = 7, status = 0, quantity = 5, buyoutAmount = 13560, itemKey = { itemID = 14047 } }
C_AuctionHouse = { GetNumOwnedAuctions = function() return #rows end,
    GetOwnedAuctionInfo = function(index) return rows[index] end }
fire("OWNED_AUCTIONS_UPDATED")
local report = diag.text()
for _, sale in ipairs(sold) do
    check("raw amount of " .. sale[1] .. " kept as delivered",
        report:find(("quantity %d, buyout %dc"):format(sale[1], sale[2]), 1, true) ~= nil, true)
end
check("sold counted apart", report:find("status Sold: 6", 1, true) ~= nil, true)
check("only the active one in the value, both readings",
    report:find("13560c if buyoutAmount is per auction, 67800c if it is per piece", 1, true) ~= nil, true)
check("non-commodity meaning marked unconfirmed", report:find("NOT confirmed for non-commodities", 1, true) ~= nil, true)
check("commodity meaning marked confirmed", report:find("CONFIRMED for commodities", 1, true) ~= nil, true)

print(fails == 0 and "ALL OK" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
