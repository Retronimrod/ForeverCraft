-- Stacking of the side shopping list and other addon windows (ui.windowStack). Mock only: the fake frames model
-- strata, raising and "toplevel" the way the client documents them; real draw order has to be looked at ingame.
-- Usage: lua tools/test_window_stack.lua
local fails = 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1; print(("FAIL %s: got %s, want %s"):format(label, tostring(got), tostring(want)))
    else print("ok   " .. label) end
end

local z = 0
local timers = {}
C_Timer = { NewTicker = function(_, fn) local t = { fn = fn, cancel = false }
    function t:Cancel() self.cancel = true end
    timers[#timers + 1] = t
    return t end }
local function tick() for _, t in ipairs(timers) do if not t.cancel then t.fn() end end end

local RANK = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7 }
local function fake(strata)
    z = z + 1
    local frame = { strata = strata, z = z, shown = false, hooks = {}, toplevel = false }
    function frame:SetToplevel(on) self.toplevel = on end
    function frame:SetFrameStrata(value) self.strata = value end
    function frame:GetFrameStrata() return self.strata end
    function frame:Raise() z = z + 1; self.z = z end
    function frame:IsShown() return self.shown end
    function frame:HookScript(name, fn) self.hooks[name] = self.hooks[name] or {}; table.insert(self.hooks[name], fn) end
    function frame:Show() self.shown = true; z = z + 0; for _, fn in ipairs(self.hooks.OnShow or {}) do fn(self) end
        if self.toplevel then self:Raise() end end
    function frame:Hide() self.shown = false; for _, fn in ipairs(self.hooks.OnHide or {}) do fn(self) end end
    function frame:Click() if self.toplevel then self:Raise() end end
    return frame
end
local function front(a, b)
    if RANK[a.strata] ~= RANK[b.strata] then return RANK[a.strata] > RANK[b.strata] and "first" or "second" end
    return a.z > b.z and "first" or "second"
end

CreateFrame = function() return setmetatable({}, { __index = function() return function() end end }) end
local addon = { strings = { enUS = {} } }
assert(loadfile("ForeverCraft/UIKit.lua"))("ForeverCraft", addon)
local ui = addon.ui

-- order A: shopping list first, then the guild window is created and opened
local panel = fake("DIALOG")
ui.windowStack(panel)
panel:Show()
check("the list is a toplevel window", panel.toplevel, true)
guildWindow = nil
ForeverGuildWindow = nil
local guild = fake("MEDIUM")           -- the guild window: a normal window, not toplevel on its own
check("guild window alone is behind a DIALOG list (the old strata problem)", front(panel, guild), "first")
ForeverGuildWindow = guild
guild:Show()
tick()
check("the guild window is picked up by the list", guild.toplevel, true)
check("both share one strata now", panel.strata == guild.strata, true)
check("the newly opened guild window is complete in front", front(guild, panel), "first")
panel:Click()
check("clicking the list brings the whole list to the front", front(panel, guild), "first")
guild:Click()
check("clicking the guild window brings it back to the front", front(guild, panel), "first")

-- closing the guild window while the list is working
guild:Hide()
check("the list stays shown", panel:IsShown(), true)
check("the list stays in front of nothing else, still toplevel", panel.toplevel, true)

-- order B: guild window first, list opened afterwards
local panel2 = fake("DIALOG")
ui.windowStack(panel2)
guild:Show()
panel2:Show()
check("B: the list opens in the strata of the guild window", panel2.strata, guild.strata)
check("B: the newly opened list is in front", front(panel2, guild), "first")
guild:Click()
check("B: clicking the guild window raises it as a whole", front(guild, panel2), "first")
panel2:Click()
check("B: and the list again", front(panel2, guild), "first")

-- the ticker only runs while the list is shown
panel2:Hide()
local running = 0
for _, t in ipairs(timers) do if not t.cancel then running = running + 1 end end
check("hiding the list stops its check for other windows", running, 1)   -- the first list is still shown

if fails > 0 then print(fails .. " FAILED"); os.exit(1) end
print("ALL OK")
