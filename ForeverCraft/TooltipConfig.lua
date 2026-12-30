local _, addon = ...

-- Which extra information ForeverCraft adds to item tooltips (addon.tooltipConfig). One registry for every line the
-- addon writes into a tooltip; the three tooltip hooks (EconomyTooltip.lua, Inventory.lua, GearUI.lua) ask it before
-- they compute or draw anything.
--   * each information has its own switch; the key is the one it always had in ForeverCraftDB (nothing to migrate)
--   * master switch, one switch per category and a few comfort options live in the profile section "tooltips"; they
--     do not touch the single switches, so "category off, later on" restores exactly what the player had
--   * an information whose module is off, whose category is off or that is off itself is neither computed nor shown

local T = {}
addon.tooltipConfig = T

-- id, category, legacy key, module that provides it, defaultOff
T.INFOS = {
    { id = "vendor", cat = "prices", key = "economyShowVendor", module = "economy" },
    { id = "auction", cat = "prices", key = "economyShowAuction", module = "economy" },
    { id = "net", cat = "prices", key = "economyShowNet", module = "economy" },
    { id = "age", cat = "prices", key = "economyShowAge", module = "economy" },
    { id = "source", cat = "prices", key = "economyShowSource", module = "economy" },
    { id = "recommendation", cat = "prices", key = "economyShowRecommendation", module = "economy" },
    { id = "upside", cat = "prices", key = "economyShowUpside", module = "economy" },
    { id = "disenchant", cat = "disenchant", key = "economyShowDisenchant", module = "economy" },
    { id = "breakdown", cat = "disenchant", key = "economyShowBreakdown", module = "economy" },
    { id = "icons", cat = "disenchant", key = "economyShowIcons", module = "economy" },
    { id = "gear", cat = "professions", key = "gearTooltip", module = "gear" },
    { id = "stock", cat = "inventory", key = "inventoryTooltip", module = "bank" },
}
T.CATEGORIES = { "prices", "disenchant", "professions", "inventory" }

local byId = {}
for _, info in ipairs(T.INFOS) do byId[info.id] = info end
function T.info(id) return byId[id] end

-- Every ForeverCraft tooltip hook runs inside the client's own item tooltip code (bag, quest, vendor items). An
-- error of ours must never travel up into that code: the hook is guarded, the first error of each hook is printed once
-- and every one is kept for /fcdebug report.
local reported = {}
function T.guard(name, hook)
    return function(...)
        local ok, err = pcall(hook, ...)
        if not ok then
            if addon.clickDiag then addon.clickDiag.note("tooltip error", name .. ": " .. tostring(err):sub(1, 90)) end
            if not reported[name] then
                reported[name] = true
                print("ForeverCraft: tooltip hook '" .. name .. "' failed: " .. tostring(err))
            end
        end
    end
end

local function section() return addon.profile.section("tooltips") end
local function flat(key, defaultOff)
    local value = ForeverCraftDB and ForeverCraftDB[key]
    if value == nil then return not defaultOff end
    return value ~= false
end

-- Master / categories / comfort -----------------------------------------------------------------------------

function T.master() return section().masterOff ~= true end
function T.setMaster(on) section().masterOff = (not on) or nil end

function T.categoryOn(category)
    local off = section().categoryOff
    return not (off and off[category])
end
function T.setCategory(category, on)
    local data = section()
    data.categoryOff = data.categoryOff or {}
    data.categoryOff[category] = (not on) or nil
end

-- Show only while the modifier key is held (the key of the existing "detail key" setting).
function T.modifierOnly() return section().modifierOnly == true end
function T.setModifierOnly(on) section().modifierOnly = on and true or nil end

-- The "ForeverCraft ..." heading line above a block.
function T.heading() return section().hideHeading ~= true end
function T.setHeading(on) section().hideHeading = (not on) or nil end

function T.modifierHeld()
    local key = ForeverCraftDB and ForeverCraftDB.economyModifierKey or "shift"
    if key == "ctrl" then return IsControlKeyDown() end
    if key == "alt" then return IsAltKeyDown() end
    return IsShiftKeyDown()
end

function T.modifierName()
    local L, fallback = addon.GetText(), addon.strings.enUS
    local names = { shift = L.keyShift or fallback.keyShift, ctrl = L.keyCtrl or fallback.keyCtrl,
        alt = L.keyAlt or fallback.keyAlt }
    return names[ForeverCraftDB and ForeverCraftDB.economyModifierKey or "shift"] or names.shift
end

-- The breakdown of a disenchant value is shown in full (always) or while the modifier is held.
function T.detailShown()
    return flat("economyDetailAlways", true) or T.modifierHeld()
end

-- Questions -------------------------------------------------------------------------------------------------

-- May ForeverCraft write into item tooltips at all right now?
function T.blockOn()
    if not T.master() then return false end
    if addon.modules and not addon.modules.enabled("tooltips") then return false end
    if T.modifierOnly() and not T.modifierHeld() then return false end
    return true
end

-- The single switch alone (what the checkbox shows).
function T.single(id)
    local info = byId[id]
    return info ~= nil and flat(info.key, info.defaultOff)
end

function T.setSingle(id, on)
    local info = byId[id]
    if not info then return end
    ForeverCraftDB = ForeverCraftDB or {}
    ForeverCraftDB[info.key] = on and true or false
end

-- Effective: module on, category on, economy lines not switched off as a whole, and the single switch.
function T.on(id)
    local info = byId[id]
    if not info then return false end
    if addon.modules and not addon.modules.enabled(info.module) then return false end
    if not T.categoryOn(info.cat) then return false end
    if (info.cat == "prices" or info.cat == "disenchant") and not flat("economyTooltip") then return false end
    return flat(info.key, info.defaultOff)
end

function T.anyOn(ids)
    for _, id in ipairs(ids) do
        if T.on(id) then return true end
    end
    return false
end

-- Why an information is not shown although its own switch is on (for the settings window): "module", "category",
-- "master" or nil.
function T.blockedBy(id)
    local info = byId[id]
    if not info then return nil end
    if not T.master() then return "master" end
    if addon.modules and (not addon.modules.enabled("tooltips") or not addon.modules.enabled(info.module)) then
        return "module"
    end
    if not T.categoryOn(info.cat) then return "category" end
    return nil
end

function T.resetDefaults()
    local data = section()
    data.masterOff, data.categoryOff, data.modifierOnly, data.hideHeading = nil, nil, nil, nil
    ForeverCraftDB = ForeverCraftDB or {}
    for _, info in ipairs(T.INFOS) do ForeverCraftDB[info.key] = nil end
    ForeverCraftDB.economyTooltip = nil
    ForeverCraftDB.economyDetailAlways = nil
end

-- Sample item for the preview in the settings (values are invented examples, the preview says so).
T.SAMPLE = {
    vendorGross = 12 * 10000 + 50 * 100, auctionGross = 85 * 10000, auctionNet = 80 * 10000 + 75 * 100,
    auctionAge = 2, tradeable = true, knowsEnchanting = true,
    disenchantNet = 31 * 10000,
    disenchant = { gross = 33 * 10000, source = "model", confident = true, canDisenchant = true,
        breakdownLines = { "  1.2 x Sample dust", "  0.4 x Sample essence" } },
    recommendation = { bestKey = "auction", bestNet = 80 * 10000, upside = 49 * 10000 },
}
