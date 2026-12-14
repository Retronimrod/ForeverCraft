local _, addon = ...

-- The three settings pages built on the window manager, the module manager and the tooltip registry:
-- "Windows & layout", "Modules" and "Tooltips". Core.lua lists them as pages with a `custom` group; this file builds
-- the rows (same form parts as every other page: addon.form rows, ui.button) and keeps them in step with the state.

local S = {}
addon.layoutSettings = S

local W, M, T = addon.windows, addon.modules, addon.tooltipConfig

local function text(key, ...) return W.text(key, ...) end

-- Confirmation dialog for switching a module off while others need it ------------------------------------------------
local pendingModule
local function defineDialogs()
    if StaticPopupDialogs["FOREVERCRAFT_MODULE_OFF"] then return end
    StaticPopupDialogs["FOREVERCRAFT_MODULE_OFF"] = {
        text = "%s", button1 = ACCEPT, button2 = CANCEL, timeout = 0, whileDead = true, hideOnEscape = true,
        OnShow = function(self)
            local font = self.text or self.Text
            if font and pendingModule then font:SetText(pendingModule.message) end
        end,
        OnAccept = function()
            if pendingModule then
                M.set(pendingModule.id, false)
                if pendingModule.done then pendingModule.done() end
            end
            pendingModule = nil
        end,
        OnCancel = function()
            if pendingModule and pendingModule.done then pendingModule.done() end
            pendingModule = nil
        end,
    }
    StaticPopupDialogs["FOREVERCRAFT_LAYOUT_RESET"] = {
        text = "%s", button1 = ACCEPT, button2 = CANCEL, timeout = 0, whileDead = true, hideOnEscape = true,
        OnShow = function(self)
            local font = self.text or self.Text
            if font then font:SetText(text("layoutResetQuestion")) end
        end,
        OnAccept = function(_, data) if data then data() end end,
    }
end

local function moduleName(id) return text("mod_" .. id) end

local function names(list)
    local result = {}
    for _, id in ipairs(list) do result[#result + 1] = moduleName(id) end
    return table.concat(result, ", ")
end

-- Windows & layout ------------------------------------------------------------------------------------------

local function buildWindows(ctx)
    local F, ui, panel, add = ctx.F, ctx.ui, ctx.panel, ctx.add
    defineDialogs()

    -- one profile for the whole account, or one of its own for this character
    local profileRow = F.dropdownRow(panel, { width = 220, options = function()
        return { { "account", text("profileAccount") }, { "character", text("profileCharacter") } }
    end, isSelected = function(value) return addon.profile.mode() == value end,
    select = function(value) addon.profile.setMode(value); ctx.refresh() end })
    profileRow:SetTip(function() return text("row_profileMode"), text("tip_profileMode") end)
    add(profileRow, 0, function()
        profileRow:SetLabel(text("row_profileMode"))
        profileRow.menu.Sync()
    end)
    local copyButton = ui.button(panel, { kind = "secondary" })
    copyButton:SetScript("OnClick", function() addon.profile.copyFromAccount(); ctx.refresh() end)
    local copyRow = F.buttonRow(panel, { copyButton })
    copyRow:SetTip(function() return text("row_profileCopy"), text("tip_profileCopy") end)
    add(copyRow, 0, function()
        copyRow:SetLabel(text("row_profileCopy"))
        copyButton:SetText(text("profileCopy"))
        local isCharacter = addon.profile.mode() == "character"
        copyButton:SetEnabled(isCharacter)
        copyButton:SetDisabledReason(not isCharacter and text("profileCopyReason") or nil)
    end)

    local scaleRow = F.sliderRow(panel, { min = 0.7, max = 1.5, step = 0.05, width = 260,
        format = function(value) return ("%d %%"):format(math.floor(value * 100 + 0.5)) end,
        get = W.globalScale, set = function(value) W.setGlobalScale(value); ctx.refreshWindows() end })
    scaleRow:SetTip(function() return text("row_globalScale"), text("tip_globalScale") end)
    add(scaleRow, 0, function()
        scaleRow:SetLabel(text("row_globalScale"))
        scaleRow.slider.Sync()
    end)

    local fitRow = F.checkRow(panel)
    fitRow.check:SetScript("OnClick", function(self)
        W.setAutoFit(self:GetChecked() and true or false)
        ctx.refresh()
    end)
    fitRow:SetTip(function() return text("row_autoFit"), text("tip_autoFit") end)
    add(fitRow, 0, function()
        fitRow:SetLabel(text("row_autoFit"))
        fitRow.check:SetChecked(W.autoFit())
    end)

    local lockRow = F.checkRow(panel)
    lockRow.check:SetScript("OnClick", function(self) W.setLocked(self:GetChecked()) end)
    lockRow:SetTip(function() return text("row_lockWindows"), text("tip_lockWindows") end)
    add(lockRow, 0, function()
        lockRow:SetLabel(text("row_lockWindows"))
        lockRow.check:SetChecked(W.isLocked())
    end)

    -- the actions: layout mode, resets, docking
    local edit = ui.button(panel, { kind = "primary" })
    edit:SetScript("OnClick", function() addon.layoutEdit.start() end)
    local resetPositions = ui.button(panel, { kind = "secondary" })
    resetPositions:SetScript("OnClick", function() W.resetAllPositions(); ctx.refreshWindows() end)
    local redock = ui.button(panel, { kind = "secondary" })
    redock:SetScript("OnClick", function() W.redockAll(); ctx.refreshWindows() end)
    local resetAll = ui.button(panel, { kind = "critical" })
    resetAll:SetScript("OnClick", function()
        StaticPopup_Show("FOREVERCRAFT_LAYOUT_RESET", nil, nil, function() W.resetLayout(); ctx.refresh() end)
    end)
    local actions = F.buttonRow(panel, { edit, resetPositions, redock, resetAll })
    actions:SetTip(function() return text("row_layoutActions"), text("tip_layoutActions") end)
    add(actions, 0, function()
        actions:SetLabel(text("row_layoutActions"))
        edit:SetText(text("layoutEdit"))
        resetPositions:SetText(text("layoutResetPositions"))
        redock:SetText(text("layoutRedock"))
        resetAll:SetText(text("layoutResetAll"))
    end)

    local resetSizes = ui.button(panel, { kind = "secondary" })
    resetSizes:SetScript("OnClick", function() W.resetAllSizes(); ctx.refreshWindows() end)
    local diag = ui.button(panel, { kind = "secondary" })
    diag:SetScript("OnClick", function() addon.layoutDiag.show() end)
    local extras = F.buttonRow(panel, { resetSizes, diag })
    extras:SetTip(function() return text("row_layoutExtras"), text("tip_layoutExtras") end)
    add(extras, 0, function()
        extras:SetLabel(text("row_layoutExtras"))
        resetSizes:SetText(text("layoutResetSizes"))
        diag:SetText(text("layoutDiag"))
    end)

    -- the window table: one row per window
    local rows = {}
    ctx.refreshWindows = function()
        for _, row in ipairs(rows) do row.Update() end
    end
    for _, id in ipairs(W.ids()) do
        local def = W.def(id)
        local holder = CreateFrame("Frame", nil, panel)
        holder:SetSize(318, 26)
        local auto
        if def.autoOwn then
            auto = CreateFrame("CheckButton", nil, holder, "UICheckButtonTemplate")
            auto:SetSize(24, 24)
            auto:SetPoint("LEFT", 0, 0)
            auto:SetScript("OnClick", function(self)
                ForeverCraftDB[def.autoKey] = self:GetChecked() and true or false
                if addon.planCompanion and addon.planCompanion.Refresh then addon.planCompanion.Refresh() end
            end)
            auto:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(text("colAuto"), 1, 0.82, 0)
                GameTooltip:AddLine(text("tip_autoOpen"), 1, 1, 1, true)
                GameTooltip:Show()
            end)
            auto:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
        local scale = F.slider(holder, { min = 0.7, max = 1.5, step = 0.05, width = 150,
            format = function(value) return ("%d %%"):format(math.floor(value * 100 + 0.5)) end,
            get = function() return W.userScale(id) end,
            set = function(value) W.setScale(id, value) ctx.rows[id].Update(true) end })
        scale:SetPoint("LEFT", 30, 0)
        local open = ui.button(holder, { kind = "secondary" })
        open:SetWidth(52)
        open:SetPoint("LEFT", scale, "RIGHT", 4, 0)
        open:SetScript("OnClick", function() W.open(id) ctx.rows[id].Update() end)
        local reset = ui.button(holder, { kind = "secondary" })
        reset:SetWidth(52)
        reset:SetPoint("LEFT", open, "RIGHT", 4, 0)
        reset:SetScript("OnClick", function()
            W.resetPosition(id)
            W.resetScale(id)
            if W.isResizable(id) then W.resetSize(id) end
            ctx.rows[id].Update()
        end)
        local row = F.row(panel, { control = holder })
        row.controlWidth, row.controlHeight = 318, 26
        row:SetTip(function()
            return text(def.title), text("tip_window"), { { text("tip_windowStates") } }
        end)
        ctx.rows = ctx.rows or {}
        ctx.rows[id] = row
        function row.Update(skipSlider)
            row:SetLabel(text(def.title))
            local state = W.state(id)
            local docked = W.isDockable(id) and W.isDocked(id)
            local mode = docked and text("winDocked") or text("winFree")
            local position = W.hasPosition(id) and text("posSaved") or text("posDefault")
            local hint = ("%s  ·  %s  ·  %s"):format(text("state_" .. state), mode, position)
            local width, height = W.savedSize(id)
            if width then hint = hint .. "  ·  " .. width .. " x " .. height end
            if def.autoKey and not def.autoOwn then
                hint = hint .. "  ·  " .. (ForeverCraftDB[def.autoKey] ~= false and text("autoOn") or text("autoOff"))
            end
            row:SetHint(hint)
            if not skipSlider then scale.Sync() end
            open:SetText(text("btnOpen"))
            reset:SetText(text("btnReset"))
            local available = W.moduleAvailable(id)
            local openable = available and W.entry(id).open ~= nil
            open:SetEnabled(openable and true or false)
            local why = not available and text("winModuleOff") or (not openable and text("winOpenContext")) or nil
            open:SetDisabledReason(why)
            if auto then auto:SetChecked(ForeverCraftDB[def.autoKey] ~= false) end
            row:SetUnavailable(not available and text("winModuleOff") or nil)
        end
        rows[#rows + 1] = row
        add(row, 0, function() row.Update() end)
    end
end

-- Modules ---------------------------------------------------------------------------------------------------

local function buildModules(ctx)
    local F, ui, panel, add = ctx.F, ctx.ui, ctx.panel, ctx.add
    defineDialogs()
    for _, id in ipairs(M.ids()) do
        local definition = M.def(id)
        if definition.kind == "feature" then
            local row = F.checkRow(panel)
            row.check:SetScript("OnClick", function(self)
                local want = self:GetChecked() and true or false
                if want then
                    local needed = M.requirements(id)
                    M.set(id, true)
                    if #needed > 0 then
                        print("ForeverCraft: " .. text("modulesAlsoOn", moduleName(id), names(needed)))
                    end
                    ctx.refresh()
                    return
                end
                local dependents = M.dependents(id)
                pendingModule = { id = id, done = ctx.refresh,
                    message = #dependents > 0 and text("moduleOffWithDependents", moduleName(id), names(dependents))
                        or text("moduleOffQuestion", moduleName(id), text("modEffect_" .. id)) }
                StaticPopup_Show("FOREVERCRAFT_MODULE_OFF", pendingModule.message)
            end)
            row:SetTip(function()
                local extra = { { text("modEffectLabel") .. " " .. text("modEffect_" .. id) } }
                if #definition.requires > 0 then
                    extra[#extra + 1] = { text("modNeeds") .. " " .. names(definition.requires) }
                end
                local dependents = M.dependents(id)
                if #dependents > 0 then extra[#extra + 1] = { text("modUsedBy") .. " " .. names(dependents) } end
                return moduleName(id), text("modDesc_" .. id), extra
            end)
            add(row, 0, function()
                row:SetLabel(moduleName(id))
                local hint = text("modDesc_" .. id)
                if #definition.requires > 0 then
                    hint = hint .. "  ·  " .. text("modNeeds") .. " " .. names(definition.requires)
                end
                row:SetHint(hint)
                row.check:SetChecked(M.switchedOn(id))
                local blocker
                for _, required in ipairs(definition.requires) do
                    if M.def(required).kind == "feature" and not M.switchedOn(required) then blocker = required end
                end
                row.reason = blocker and text("modBlockedBy", moduleName(blocker)) or nil
            end)
        end
    end
    local all = ui.button(panel, { kind = "secondary" })
    all:SetScript("OnClick", function() M.setAll(true) ctx.refresh() end)
    local defaults = ui.button(panel, { kind = "secondary" })
    defaults:SetScript("OnClick", function() M.resetDefaults() ctx.refresh() end)
    local actions = F.buttonRow(panel, { all, defaults })
    actions:SetTip(function() return text("row_moduleActions"), text("tip_moduleActions") end)
    add(actions, 8, function()
        actions:SetLabel(text("row_moduleActions"))
        all:SetText(text("modulesAllOn"))
        defaults:SetText(text("modulesDefaults"))
    end)
    -- the shared services, shown for information
    local service = F.readOnly(panel, 300)
    service:SetTip(function() return text("modServices"), text("tip_modServices") end)
    add(service, 0, function()
        service:SetLabel(text("modServices"))
        local list = {}
        for _, id in ipairs(M.ids()) do
            local definition = M.def(id)
            if definition.kind == "service" then
                local state = M.enabled(id) and text("modServiceOn") or text("modServiceOff")
                list[#list + 1] = ("%s: %s"):format(moduleName(id), state)
            end
        end
        service:SetValue(table.concat(list, "  ·  "))
    end)
end

-- Tooltips --------------------------------------------------------------------------------------------------

local function buildTooltips(ctx)
    local F, ui, panel, add = ctx.F, ctx.ui, ctx.panel, ctx.add

    local masterRow = F.checkRow(panel)
    masterRow.check:SetScript("OnClick", function(self) T.setMaster(self:GetChecked()); ctx.refresh() end)
    masterRow:SetTip(function() return text("row_tipMaster"), text("tip_tipMaster") end)
    add(masterRow, 0, function()
        masterRow:SetLabel(text("row_tipMaster"))
        masterRow.check:SetChecked(T.master())
    end)
    local function comfort(key, getter, setter)
        local row = F.checkRow(panel)
        row.check:SetScript("OnClick", function(self) setter(self:GetChecked() and true or false); ctx.refresh() end)
        row:SetTip(function() return text("row_" .. key), text("tip_" .. key) end)
        add(row, 0, function()
            row:SetLabel(text("row_" .. key))
            row.check:SetChecked(getter())
        end)
    end
    comfort("tipHeading", T.heading, T.setHeading)
    comfort("tipModifierOnly", T.modifierOnly, T.setModifierOnly)

    local lastCategory
    for _, info in ipairs(T.INFOS) do
        if info.cat ~= lastCategory then
            lastCategory = info.cat
            local category = info.cat
            local row = F.checkRow(panel)
            row.check:SetScript("OnClick", function(self) T.setCategory(category, self:GetChecked()); ctx.refresh() end)
            row:SetTip(function() return text("tipCat_" .. category), text("tipCatDesc_" .. category) end)
            add(row, 8, function()
                row:SetLabel(text("tipCat_" .. category))
                row:SetHint(text("tipCatDesc_" .. category))
                row.check:SetChecked(T.categoryOn(category))
            end)
        end
        local row = F.checkRow(panel)
        row.check:SetScript("OnClick", function(self) T.setSingle(info.id, self:GetChecked()); ctx.refresh() end)
        row:SetTip(function()
            local extra = {}
            local blocked = T.blockedBy(info.id)
            if blocked then extra[#extra + 1] = { text("tipBlocked_" .. blocked), 1, 0.55, 0.45 } end
            return text("tipInfo_" .. info.id), text("tipInfoDesc_" .. info.id), extra
        end)
        add(row, 0, function()
            row:SetLabel("    " .. text("tipInfo_" .. info.id))
            row.check:SetChecked(T.single(info.id))
            local blocked = T.blockedBy(info.id)
            row.reason = blocked and text("tipBlocked_" .. blocked) or nil
            row:SetHint(blocked and text("tipBlocked_" .. blocked) or "")
        end)
    end

    -- preview: the economy lines with the current switches, on a sample item (the numbers are invented)
    local preview = ui.button(panel, { kind = "secondary" })
    local defaults = ui.button(panel, { kind = "secondary" })
    defaults:SetScript("OnClick", function() T.resetDefaults(); ctx.refresh() end)
    preview:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(text("tipPreviewItem"), 1, 1, 1)
        local lines = addon.BuildEconomyLines(T.SAMPLE, function(id)
            -- the switches as the player set them, whatever blocks them right now
            return T.single(id)
        end, { show = T.detailShown(), keyName = T.modifierName() })
        if #lines > 0 then
            GameTooltip:AddLine(" ")
            if T.heading() then GameTooltip:AddLine(text("economyHeading") or "ForeverCraft", 1, 0.82, 0) end
            for _, entry in ipairs(lines) do
                if entry.right then
                    GameTooltip:AddDoubleLine(entry.left, entry.right, entry.r, entry.g, entry.b,
                        entry.r2, entry.g2, entry.b2)
                else
                    GameTooltip:AddLine(entry.left, entry.r, entry.g, entry.b, entry.wrap)
                end
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(text("tipPreviewNote"), 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    preview:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local actions = F.buttonRow(panel, { preview, defaults })
    actions:SetTip(function() return text("row_tipActions"), text("tip_tipActions") end)
    add(actions, 8, function()
        actions:SetLabel(text("row_tipActions"))
        preview:SetText(text("tipPreview"))
        defaults:SetText(text("tipDefaults"))
    end)
end

local BUILDERS = { windows = buildWindows, modules = buildModules, tooltips = buildTooltips }

-- ctx: F, ui, panel, add(row, gap, update), refresh() (the whole settings window)
function S.build(kind, ctx)
    ctx.rows = {}
    BUILDERS[kind](ctx)
end
