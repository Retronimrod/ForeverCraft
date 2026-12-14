local _, addon = ...

-- Profile layer for the settings that belong to a layout/behaviour choice: window layout, module switches, tooltip
-- information. One account-wide profile is the default; a character can switch to its own profile (a copy of the
-- account profile made at that moment). The older flat keys in ForeverCraftDB keep their own account/character
-- scope (settings window badges) and are not moved.
--   ForeverCraftDB.profileMode      "account" (default) | "character"   (per character: see characterMode)
--   ForeverCraftDB.profiles.account            { layout = {...}, modules = {...}, tooltips = {...} }
--   ForeverCraftDB.profiles.characters[key]    the same, for one character
-- The mode is kept per character in ForeverCraftDB.profiles.mode[key]; absent = account.

local P = {}
addon.profile = P

local function db()
    ForeverCraftDB = type(ForeverCraftDB) == "table" and ForeverCraftDB or {}
    local data = ForeverCraftDB
    if type(data.profiles) ~= "table" then data.profiles = {} end
    local profiles = data.profiles
    profiles.account = type(profiles.account) == "table" and profiles.account or {}
    profiles.characters = type(profiles.characters) == "table" and profiles.characters or {}
    profiles.mode = type(profiles.mode) == "table" and profiles.mode or {}
    return profiles
end

function P.characterKey()
    local name = UnitName and UnitName("player")
    if not name then return nil end
    return name .. "-" .. ((GetRealmName and GetRealmName()) or "")
end

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end
P.copy = copy

function P.mode()
    local key = P.characterKey()
    return key and db().mode[key] == "character" and "character" or "account"
end

-- The table of the active profile (created when missing).
function P.data()
    local profiles = db()
    if P.mode() == "character" then
        local key = P.characterKey()
        if type(profiles.characters[key]) ~= "table" then profiles.characters[key] = copy(profiles.account) end
        return profiles.characters[key]
    end
    return profiles.account
end

-- One named section of the active profile.
function P.section(name)
    local data = P.data()
    if type(data[name]) ~= "table" then data[name] = {} end
    return data[name]
end

-- Called after the active profile changed; windows, modules and tooltips re-read their section.
P.listeners = {}
function P.onChange(fn) P.listeners[#P.listeners + 1] = fn end

function P.setMode(mode)
    local key = P.characterKey()
    if not key then return end
    local profiles = db()
    mode = mode == "character" and "character" or "account"
    if mode == (profiles.mode[key] == "character" and "character" or "account") then return end
    profiles.mode[key] = mode ~= "account" and mode or nil
    for _, fn in ipairs(P.listeners) do fn(mode) end
end

-- The character profile goes back to what the account profile holds now.
function P.copyFromAccount()
    if P.mode() ~= "character" then return end
    local profiles = db()
    profiles.characters[P.characterKey()] = copy(profiles.account)
    for _, fn in ipairs(P.listeners) do fn("character") end
end
