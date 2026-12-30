local _, addon = ...

-- Layout edit mode (addon.layoutEdit): every ForeverCraft window as a preview stub that can be moved and scaled.
-- The stubs are plain frames: they never call the real windows' code, so no craft, merchant action, auction query or
-- guide action can start from here. Windows that are open are put away for the time of editing and come back after.
-- Cancel restores the layout of the moment editing began.

local E = {}
addon.layoutEdit = E

local W = addon.windows
local bar, stubs, hidden, snapshot = nil, {}, {}, nil

local function text(key, ...) return W.text(key, ...) end

local function clampStub(stub)
    local scale = stub:GetScale() or 1
    local left, top = stub:GetLeft(), stub:GetTop()
    if not left or not top then return end
    local screenWidth, screenHeight = UIParent:GetWidth(), UIParent:GetHeight()
    left, top = W.clampPoint(left * scale, top * scale, (stub:GetWidth() or 0) * scale,
        (stub:GetHeight() or 0) * scale, screenWidth, screenHeight)
    stub:ClearAllPoints()
    stub:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / scale, top / scale)
    return left, top
end

local function refreshStub(stub)
    local id = stub.windowId
    local def = W.def(id)
    stub:SetScale(W.userScale(id))
    stub.title:SetText(text(def.title))
    local docked = W.isDocked(id)
    local mode = def.dockable and (docked and text("winDocked") or text("winFree")) or ""
    local percent = math.floor(W.userScale(id) * 100 + 0.5)
    stub.info:SetText(("%d %%%s"):format(percent, mode ~= "" and ("  ·  " .. mode) or ""))
    if stub.dock then stub.dock:SetText(docked and text("winFreeIt") or text("winDockIt")) end
end

local function stubSize(id)
    local def = W.def(id)
    local entry = W.entry(id)
    local frame = entry and entry.frame
    local width = frame and frame:GetWidth() or def.width or 300
    local height = frame and frame:GetHeight() or def.height or 200
    -- big windows are shown smaller in the editor (the stub is a mark, not a copy)
    return math.min(width, 420), math.min(height, 260)
end

local function startPoint(id, index)
    local left, top = W.position(id)
    if left then return left, top end
    local entry = W.entry(id)
    local frame = entry and entry.frame
    if frame and frame:GetLeft() then
        local scale = frame:GetScale() or 1
        return frame:GetLeft() * scale, frame:GetTop() * scale
    end
    return 60 + (index % 6) * 40, UIParent:GetHeight() - 80 - (index % 6) * 40
end

local function makeStub(id, index)
    local stub = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    -- registered at once: a stub that fails half way is still hidden by E.stop (no mouse-taking leftover)
    stubs[#stubs + 1] = stub
    stub.windowId = id
    local width, height = stubSize(id)
    stub:SetSize(width, height)
    stub:SetFrameStrata("FULLSCREEN_DIALOG")
    stub:SetFrameLevel(100 + index)
    stub:SetClampedToScreen(true)
    stub:SetMovable(true)
    stub:EnableMouse(true)
    stub:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8X8",
        edgeFile = "Interface/DialogFrame/UI-DialogBox-Gold-Border",
        edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    stub:SetBackdropColor(0.16, 0.11, 0.07, 0.88)
    stub:SetBackdropBorderColor(0.78, 0.63, 0.41)
    stub.title = stub:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    stub.title:SetPoint("TOP", 0, -10)
    stub.title:SetPoint("LEFT", 10, 0)
    stub.title:SetPoint("RIGHT", -10, 0)
    stub.title:SetWordWrap(true)
    stub.info = stub:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    stub.info:SetPoint("TOP", stub.title, "BOTTOM", 0, -6)
    stub.hint = stub:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    stub.hint:SetPoint("BOTTOM", 0, 36)
    stub.hint:SetText(text("editDragHint"))

    local function step(delta)
        W.setScale(id, W.userScale(id) + delta)
        refreshStub(stub)
        local left, top = clampStub(stub)
        if left then W.setPosition(id, left, top) end
    end
    local minus = addon.ui.button(stub, { kind = "secondary" })
    minus:SetText("-")
    minus:SetWidth(28)
    minus:SetPoint("BOTTOMLEFT", 8, 8)
    minus:SetScript("OnClick", function() step(-W.SCALE_STEP) end)
    local plus = addon.ui.button(stub, { kind = "secondary" })
    plus:SetText("+")
    plus:SetWidth(28)
    plus:SetPoint("LEFT", minus, "RIGHT", 4, 0)
    plus:SetScript("OnClick", function() step(W.SCALE_STEP) end)
    local reset = addon.ui.button(stub, { kind = "secondary" })
    reset:SetText(text("editReset"))
    reset:SetPoint("BOTTOMRIGHT", -8, 8)
    reset:SetScript("OnClick", function()
        W.resetScale(id)
        W.resetPosition(id)
        stub:ClearAllPoints()
        local left, top = startPoint(id, index)
        stub:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / stub:GetScale(), top / stub:GetScale())
        refreshStub(stub)
    end)
    if W.isDockable(id) then
        local dock = addon.ui.button(stub, { kind = "secondary" })
        stub.dock = dock
        dock:SetPoint("BOTTOMLEFT", 8, 40)
        dock:SetScript("OnClick", function()
            W.setDocked(id, not W.isDocked(id))
            refreshStub(stub)
        end)
    end

    stub:RegisterForDrag("LeftButton")
    stub:SetScript("OnDragStart", function(self)
        if W.isLocked() then return end
        self:StartMoving()
    end)
    stub:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local left, top = clampStub(self)
        if left then W.setPosition(id, left, top) end
        refreshStub(self)
    end)
    refreshStub(stub)
    local left, top = startPoint(id, index)
    stub:ClearAllPoints()
    stub:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / stub:GetScale(), top / stub:GetScale())
    return stub
end

local function buildBar()
    bar = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    bar:SetSize(560, 74)
    bar:SetPoint("TOP", 0, -30)
    bar:SetFrameStrata("FULLSCREEN_DIALOG")
    bar:SetFrameLevel(400)
    bar:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8X8",
        edgeFile = "Interface/DialogFrame/UI-DialogBox-Gold-Border",
        edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    bar:SetBackdropColor(0.11, 0.085, 0.062, 0.97)
    bar:SetBackdropBorderColor(0.72, 0.57, 0.34)
    bar:EnableMouse(true)
    -- a frame is shown when it is created: hidden until E.start has filled it, so a failed start leaves nothing visible
    bar:Hide()
    bar.title = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    bar.title:SetPoint("TOP", 0, -10)
    bar.hint = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.hint:SetPoint("TOP", bar.title, "BOTTOM", 0, -3)
    local save = addon.ui.button(bar, { kind = "primary" })
    save:SetPoint("BOTTOMLEFT", 12, 8)
    save:SetScript("OnClick", function() E.stop(false) end)
    local cancel = addon.ui.button(bar, { kind = "secondary" })
    cancel:SetPoint("LEFT", save, "RIGHT", 6, 0)
    cancel:SetScript("OnClick", function() E.stop(true) end)
    local resetAll = addon.ui.button(bar, { kind = "secondary" })
    resetAll:SetPoint("BOTTOMRIGHT", -12, 8)
    resetAll:SetScript("OnClick", function()
        W.resetAllPositions()
        for index, stub in ipairs(stubs) do
            W.resetScale(stub.windowId)
            stub:ClearAllPoints()
            local left, top = startPoint(stub.windowId, index)
            stub:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / stub:GetScale(), top / stub:GetScale())
            refreshStub(stub)
        end
    end)
    bar.save, bar.cancel, bar.resetAll = save, cancel, resetAll
    local lock = CreateFrame("CheckButton", nil, bar, "UICheckButtonTemplate")
    lock:SetSize(24, 24)
    lock:SetPoint("BOTTOM", 40, 6)
    lock.text = lock:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lock.text:SetPoint("LEFT", lock, "RIGHT", 2, 0)
    lock:SetScript("OnClick", function(self) W.setLocked(self:GetChecked()) end)
    bar.lock = lock
end

function E.isActive() return W.editing == true end

function E.start()
    if W.editing then return end
    if InCombatLockdown and InCombatLockdown() then
        if UIErrorsFrame then UIErrorsFrame:AddMessage(text("editCombat"), 1, 0.3, 0.3) end
        return
    end
    W.editing = true
    snapshot = W.copy(W.profile())
    -- open windows are put away (not counted as the player's close) and come back at the end
    hidden = {}
    for _, id in ipairs(W.ids()) do
        local entry = W.entry(id)
        if entry.frame and entry.frame:IsShown() then
            hidden[#hidden + 1] = id
            W.hideQuietly(id)
        end
    end
    local ok, err = pcall(function()
        if not bar then buildBar() end
        bar.title:SetText(text("editTitle"))
        bar.hint:SetText(text("editHint"))
        bar.save:SetText(text("editSave"))
        bar.cancel:SetText(text("editCancel"))
        bar.resetAll:SetText(text("editResetAll"))
        bar.lock.text:SetText(text("lockPositions"))
        bar.lock:SetChecked(W.isLocked())
        bar.save.Fit(100)
        bar.cancel.Fit(100)
        bar.resetAll.Fit(120)
        bar:Show()
        stubs = {}
        local index = 0
        for _, id in ipairs(W.ids()) do
            if W.moduleAvailable(id) then
                index = index + 1
                makeStub(id, index)
            end
        end
    end)
    if not ok then
        -- nothing half built stays: stubs and bar are hidden, the windows come back, the mode is not left set
        E.stop(true)
        if bar and not bar.lock then bar:Hide(); bar = nil end
        print("ForeverCraft: layout mode could not start (" .. tostring(err) .. ")")
    end
end

function E.stop(cancel)
    if not W.editing then return end
    for _, stub in ipairs(stubs) do stub:Hide() end
    stubs = {}
    if bar then bar:Hide() end
    if cancel and snapshot then
        local layout = W.profile()
        layout.windows, layout.scale, layout.locked = snapshot.windows, snapshot.scale, snapshot.locked
    end
    snapshot = nil
    W.editing = nil
    W.applyAll()
    for _, id in ipairs(hidden) do
        local entry = W.entry(id)
        if entry.frame and not (InCombatLockdown and InCombatLockdown()) then entry.frame:Show() end
    end
    hidden = {}
end

-- Combat ends the editing at once (nothing is saved half way: positions are saved as they are set).
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:SetScript("OnEvent", function() if W.editing then E.stop(false) end end)
