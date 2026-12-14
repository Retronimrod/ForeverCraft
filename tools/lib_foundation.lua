-- Loads the shared foundation (profile layer, module manager, window manager, tooltip registry) into a test's addon
-- table, the way the TOC loads it before every feature file. Usage: assert(loadfile("tools/lib_foundation.lua"))(addon)
local addon = ...
addon.strings = addon.strings or { enUS = {} }
for _, name in ipairs({ "Profile", "Modules", "Layout", "TooltipConfig" }) do
    assert(loadfile("ForeverCraft/" .. name .. ".lua"))("ForeverCraft", addon)
end
