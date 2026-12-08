-- Secure buttons must leave the professions window before combat lockdown and return afterwards.
local handler
local function frame(parent)
    local f = { parent = parent, points = {} }
    function f:Hide() end
    function f:RegisterEvent() end
    function f:SetScript(_, fn) handler = fn end
    function f:GetParent() return self.parent end
    function f:SetParent(p) self.parent = p end
    function f:ClearAllPoints() self.points = {} end
    function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function f:GetNumPoints() return #self.points end
    function f:GetPoint(i) local p = self.points[i]; return p[1], p[2], p[3], p[4], p[5] end
    return f
end
_G.UIParent = frame()
_G.CreateFrame = function(_, _, parent) return frame(parent) end

local addon = {}
assert(loadfile("ForeverCraft/UIKit.lua"))("ForeverCraft", addon)

local row, anchor = frame(), frame()
local button = frame(row)
button:SetPoint("LEFT", anchor, "RIGHT", 10, 0)
addon.RegisterSecureControl(button)

local function check()
    assert(button.parent == row and #button.points == 1, "button restored")
    local p = button.points[1]
    assert(p[1] == "LEFT" and p[2] == anchor and p[3] == "RIGHT" and p[4] == 10 and p[5] == 0, "anchor restored")
end
for _ = 1, 2 do
    handler(nil, "PLAYER_REGEN_DISABLED")
    handler(nil, "PLAYER_REGEN_DISABLED")
    assert(button.parent ~= row and #button.points == 0, "button detached")
    handler(nil, "PLAYER_REGEN_ENABLED")
    check()
end
handler(nil, "PLAYER_REGEN_ENABLED")
check()
print("combat layout: OK")
