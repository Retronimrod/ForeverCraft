local addonName, addon = ...
-- Fallback only; the real version always comes from the TOC so the two never drift apart.
local getMetadata = C_AddOns and C_AddOns.GetAddOnMetadata
local version = (getMetadata and getMetadata(addonName, "Version")) or "0.1.226"
local curseForgeProfile = "https://www.curseforge.com/members/nimri82/projects"
local events = CreateFrame("Frame")
local root, page, list, form, planner, settings
local showSettings, refreshSettings, positionTab, railPending
local hiddenByModule = setmetatable({}, { __mode = "k" })  -- tabs a switched-off module took off the rail
local fitToWindow
local queueLayout
local originalWidth, originalListWidth, originalFormWidth, recipeBaseWidth
local welcomeColumn
local appliedWidth, appliedFormWidth, queued, layoutQueued
local lastRecipeID, nativeQuantity
local header, headerWidth, rankBar, rankWidth, rankRegions
local reagentLabels = {}
local copper = { 0.84, 0.58, 0.35 }

local function box(parent, width, height)
    local frame = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    frame:SetSize(width, height)
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    frame:SetBackdropColor(0.055, 0.066, 0.08, 0.98)
    frame:SetBackdropBorderColor(0.36, 0.27, 0.19, 1)
    frame:EnableMouse(true)
    return frame
end

local function button(parent, width, text)
    local control = addon.ui.button(parent, {})
    control:SetSize(width, addon.ui.theme.header.button)
    control:SetText(text)
    return control
end

local titlePrefix = "ForeverCraft  ·  "

function addon.HeaderTitle(title)
    if title:sub(1, #titlePrefix) == titlePrefix then return title end
    return titlePrefix .. title
end

-- Header buttons (settings, close) of every ForeverCraft window: this one function is the only place that sizes and
-- places them, so all windows agree. 0.1.214: both get the same explicit compact size (ui.theme.header.button, 20)
-- and the same anchor row - the client's close button is no longer left at its own (larger) template size, and the
-- gear is no longer derived from a texture measurement (the visible art of the close button cannot be read at
-- runtime, a transparent border made the earlier measurement meaningless). Positions: close at the top right
-- (closeX, closeY), the gear to its left, both centred on the same line.
addon.HEADER_GAP = 4
-- The one vertical middle line of a window's header, measured from the window's top edge: the middle of the title
-- bar (the TitleContainer, if it has the height of a title bar), else a fixed value. Back, forward, the path, the
-- gear and the close button all sit on it.
function addon.HeaderAxis(frame)
    local bar = frame and frame.TitleContainer
    if bar and bar.GetTop and bar.GetBottom and frame.GetTop then
        local top, bottom, windowTop = bar:GetTop(), bar:GetBottom(), frame:GetTop()
        if type(top) == "number" and type(bottom) == "number" and type(windowTop) == "number"
            and top - bottom > 8 and top - bottom <= 30 then
            return (top + bottom) / 2 - windowTop
        end
    end
    return addon.ui.theme.header.axis
end

function addon.HeaderUnit()
    return addon.ui.theme.header.button
end

function addon.SyncHeaderButtons(frame)
    local gear, close = frame.ForeverCraftSettingsGear, frame.CloseButton
    if not gear then return end
    local H = addon.ui.theme.header
    local unit = addon.HeaderUnit()
    if close then
        close:SetSize(unit, unit)
        close:ClearAllPoints()
        close:SetPoint("RIGHT", frame, "TOPRIGHT", -H.closeX, addon.HeaderAxis(frame))
    end
    gear:SetSize(unit, unit)
    gear.icon:SetSize(unit - 6, unit - 6)
    gear.divider:SetHeight(unit - 6)
    gear:ClearAllPoints()
    if close then
        gear:SetPoint("RIGHT", close, "LEFT", -H.gap, 0)
        -- same hit area as the close button
        if close.GetHitRectInsets and gear.SetHitRectInsets then gear:SetHitRectInsets(close:GetHitRectInsets()) end
    else
        gear:SetPoint("RIGHT", frame, "TOPRIGHT", -H.closeX - unit - H.gap, addon.HeaderAxis(frame))
    end
end

function addon.AddSettingsGear(frame)
    if frame.ForeverCraftSettingsGear then return end
    local gear = button(frame, 24, "")
    frame.ForeverCraftSettingsGear = gear
    if frame.TitleContainer then
        frame.TitleContainer:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -58, -1)
    end
    local close = frame.CloseButton
    if close then
        gear:SetFrameStrata(close:GetFrameStrata())
        gear:SetFrameLevel(close:GetFrameLevel() + 2)
    else
        gear:SetFrameLevel(frame:GetFrameLevel() + 20)
    end
    -- thin divider between the navigation and the window actions (settings, close)
    gear.divider = gear:CreateTexture(nil, "OVERLAY")
    gear.divider:SetSize(1, 16)
    gear.divider:SetPoint("RIGHT", gear, "LEFT", -3, 0)
    gear.divider:SetColorTexture(0.57, 0.41, 0.24, 0.8)
    local icon = gear:CreateTexture(nil, "OVERLAY")
    icon:SetSize(16, 16)
    icon:SetPoint("CENTER")
    icon:SetTexture("Interface\\AddOns\\ForeverCraft\\Art\\SettingsGear")
    gear.icon = icon
    addon.SyncHeaderButtons(frame)
    -- the client may size its close button after this call: measured again whenever the window shows
    if frame.HookScript then frame:HookScript("OnShow", function() addon.SyncHeaderButtons(frame) end) end
    gear:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(addon.GetText().settingsTitle)
        GameTooltip:Show()
    end)
    gear:SetScript("OnLeave", function() GameTooltip:Hide() end)
    gear:SetScript("OnClick", function()
        GameTooltip:Hide()
        if settings and settings:IsShown() then settings:Hide() else showSettings() end
    end)
end

local function label(parent, template, text)
    local font = parent:CreateFontString(nil, "OVERLAY", template)
    font:SetJustifyH("LEFT")
    font:SetText(text)
    return font
end

local shoppingWindow, shoppingTab, shoppingShell
local shoppingHeaderArt, shoppingLines, shoppingSections, shoppingBand
local shoppingOwned, shoppingNeeded = 0, 0
local shoppingTitleText, savedTitleAlpha, savedPortrait, shoppingPortrait
local shoppingDocked, hiddenPages, previousTab
local queue
local shoppingIcon = addon.ui.ICONS.shopping

local function setShoppingSelected(selected)
    if not shoppingTab then return end
    if shoppingTab.SetChecked then shoppingTab:SetChecked(selected) end
    if shoppingTab.SelectedTexture then shoppingTab.SelectedTexture:SetShown(selected) end
end

local function restoreProfessionPage()
    if shoppingHeaderArt then shoppingHeaderArt:Hide() end
    local portrait = root and root.PortraitContainer and root.PortraitContainer.portrait
    if portrait and savedPortrait and portrait:GetTexture() == shoppingPortrait then
        root:SetPortraitToAsset(savedPortrait)
    end
    savedPortrait, shoppingPortrait = nil, nil
    local title = root and root.TitleContainer and root.TitleContainer.TitleText
    if shoppingTitleText then shoppingTitleText:Hide() end
    if title and savedTitleAlpha ~= nil then title:SetAlpha(savedTitleAlpha) end
    savedTitleAlpha = nil
    for professionPage, alpha in pairs(hiddenPages or {}) do professionPage:SetAlpha(alpha) end
    hiddenPages = nil
    if previousTab then previousTab:SetChecked(true) end
    previousTab = nil
end

local craft = addon.craft
local CS = craft.STATES
local planDirty

local function professionForRecipe(id)
    local info = C_TradeSkillUI.GetProfessionInfoByRecipeID(id)
    return info and (info.parentProfessionID or info.professionID),
        info and (info.parentProfessionName or info.professionName)
end

-- The professions window shows this profession (any tab). Casting the profession spell
-- again would close it, so the launcher only casts while it is not shown.
local function professionWindowShows(id)
    if not id or not root or not root:IsShown() then return false end
    if not Professions or not Professions.GetProfessionInfo then return false end
    local active = Professions.GetProfessionInfo()
    return active and (active.parentProfessionID or active.professionID) == id
end

addon.ProfessionWindowShows = professionWindowShows

local function professionSpell(professionID)
    if not professionID or not C_SpellBook or not C_SpellBook.GetSpellBookItemInfo then return end
    for _, index in pairs({ GetProfessions() }) do
        local _, _, _, _, _, offset, skillLine = GetProfessionInfo(index)
        if skillLine == professionID and offset then
            local entry = C_SpellBook.GetSpellBookItemInfo(offset + 1, Enum.SpellBookSpellBank.Player)
            return entry and entry.spellID
        end
    end
end

local function craftText(key, ...)
    local text = addon.GetText()[key] or addon.strings.enUS[key] or key
    if select("#", ...) > 0 then return text:format(...) end
    return text
end

local function reasonText(why)
    if not why then return nil end
    local key = "craftReason_" .. why
    if not addon.strings.enUS[key] then key = "craftReason_state" end
    return craftText(key)
end

local stateColors = {
    READY = { 0.48, 0.93, 0.46 }, COMPLETED = { 0.48, 0.93, 0.46 }, CRAFTING = { 0.45, 0.75, 1 },
    INTERRUPTED = { 1, 0.62, 0.25 }, ERROR = { 1, 0.35, 0.3 },
}

local function stateLabel(state)
    return craftText("craftState_" .. state), stateColors[state] or { 0.8, 0.8, 0.8 }
end

-- Professions page accessors for the crafting controller. The controller decides;
-- these functions only report what Blizzard's professions window shows.
local craftEnv = craft.env
function craftEnv.activeProfession()
    if not page or not page:IsVisible() or not form or form.isInspection then return nil end
    local active = Professions and Professions.GetProfessionInfo and Professions.GetProfessionInfo()
    return active and (active.parentProfessionID or active.professionID) or nil
end
function craftEnv.selectedRecipeID()
    if not form or form.isRecraft or form.isInspection then return nil end
    local info = form:GetRecipeInfo()
    return info and info.recipeID
end
function craftEnv.craftableCount()
    if not page or not page.GetCraftableCount then return nil end
    local count = page:GetCraftableCount()
    if type(count) ~= "number" or (issecretvalue and issecretvalue(count)) then return nil end
    return count
end
function craftEnv.createEnabled()
    local create = page and page.CreateButton
    return create ~= nil and create:IsShown() and create:IsEnabled() and true or false
end
function craftEnv.setQuantity(count)
    local input = page and page.CreateMultipleInputBox
    if not input or not input.SetValue then return false end
    input:SetValue(count)
    return tonumber(input:GetValue()) == count
end
-- The game's recipe link selects through the recipe list: a filtered list or a deferred
-- answer leaves the old recipe in the form. Then Blizzard's page is told directly.
function craftEnv.showRecipe(recipeID)
    if craftEnv.selectedRecipeID() == recipeID then return true end
    if not page or not page:IsVisible() or not page.SelectRecipe then return false end
    local info = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(recipeID)
    if not info then return false end
    pcall(page.SelectRecipe, page, info)
    return craftEnv.selectedRecipeID() == recipeID
end
function craftEnv.openRecipe(recipeID)
    if not C_TradeSkillUI.OpenRecipe then return false end
    C_TradeSkillUI.OpenRecipe(recipeID)
    local active = craftEnv.activeProfession()
    local info = active and C_TradeSkillUI.GetProfessionInfoByRecipeID(recipeID)
    if info and (info.parentProfessionID or info.professionID) == active and craft.env.dataReady() then
        craftEnv.showRecipe(recipeID)
    end
    return true
end

-- Crafts and created items are different numbers: the plan counts crafts.
local function yieldText(recipeID)
    local low, high = craft.GetYield(recipeID)
    if high <= 1 then return nil end
    return low == high and craftText("craftYield", low) or craftText("craftYieldRange", low, high)
end

local secureButtonTemplates = "UIPanelButtonTemplate,SecureActionButtonTemplate,SecureHandlerStateTemplate"

local function castDuration(id) return craft.Duration(id) end
addon.CastSeconds = castDuration

-- Time left, to the second and cut off like the running cast beside it counts down.
function addon.FormatRemaining(seconds)
    seconds = math.floor(math.max(0, seconds) + 0.001)
    if seconds < 60 then return craftText("timeSec", seconds) end
    return craftText("timeMinSec", math.floor(seconds / 60), seconds % 60)
end

local function formatSeconds(seconds)
    local text = ("%.1f"):format(seconds)
    local decimal = craftText("craftDecimal")
    if decimal ~= "." then text = text:gsub("%.", decimal) end
    return craftText("craftSecondsLeft", text)
end

-- Texts of a series, the same in every view: confirmed crafts, and the one being cast.
local function seriesText(progress)
    local value = craftText("craftSeriesDone", progress.completed, progress.batch)
    if progress.running then value = value .. "  ·  " .. craftText("craftSeriesRunning", progress.running) end
    return value
end
addon.SeriesText, addon.FormatSeconds, addon.CraftReason = seriesText, formatSeconds, reasonText

------------------------------------------------------------------------------
-- Progress window: shows the controller state only (current cast, started series,
-- whole planned order). Times are estimates and never change the order state.
------------------------------------------------------------------------------
local progressFrame

local function progressTrack(parent, height)
    height = height or 24
    local track = CreateFrame("Frame", nil, parent)
    track:SetHeight(height)
    local function trackSlice(left, right)
        local texture = track:CreateTexture(nil, "BACKGROUND")
        texture:SetTexture("Interface\\AddOns\\ForeverCraft\\Art\\CraftBarTrack")
        texture:SetTexCoord(left / 32, right / 32, 0, 24 / 32)
        texture:SetHeight(height)
        return texture
    end
    local leftCap, middle, rightCap = trackSlice(0, 6), trackSlice(6, 26), trackSlice(26, 32)
    leftCap:SetWidth(6)
    leftCap:SetPoint("LEFT")
    rightCap:SetWidth(6)
    rightCap:SetPoint("RIGHT")
    middle:SetPoint("LEFT", leftCap, "RIGHT")
    middle:SetPoint("RIGHT", rightCap, "LEFT")
    local fillClip = CreateFrame("Frame", nil, track)
    fillClip:SetPoint("TOPLEFT", 4, -3)
    fillClip:SetPoint("BOTTOMRIGHT", -4, 3)
    fillClip:SetClipsChildren(true)
    local bar = CreateFrame("StatusBar", nil, fillClip)
    bar:SetAllPoints()
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(0.18, 0.56, 1)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    local foreground = CreateFrame("Frame", nil, track)
    foreground:SetAllPoints()
    foreground:SetFrameLevel(bar:GetFrameLevel() + 1)
    local text = label(foreground, "GameFontHighlight", "")
    text:SetPoint("CENTER")
    text:SetDrawLayer("OVERLAY", 2)
    return track, bar, text
end

-- The game's player cast bar, shown or not: the progress box replaces it, so it takes its place and stays there between
-- the casts of a series (MiniGuide's cast bar module keeps the game's bar transparent meanwhile).
local function craftCastBarSpot()
    local native = _G.PlayerCastingBarFrame or _G.CastingBarFrame
    if native and native.GetCenter and native:GetCenter() then return native end
end

local function updateCraftProgress(self, elapsed)
    craft.CheckIdle()
    -- the same watcher as the guide's: the game's bar stays down while this box shows the series
    if addon.mini and addon.mini.castbar then addon.mini.castbar.update(elapsed) end
    local state = craft.GetState()
    local job = craft.GetJob()
    if state ~= CS.CRAFTING or not job then
        -- Keep the final state readable for a moment; display only.
        self.linger = (self.linger or 0) + (elapsed or 0)
        if self.linger >= 3 or not job then self:Hide() end
        return
    end
    self.linger = 0
    local spot = craftCastBarSpot()
    -- a place chosen in the layout editor replaces the one at the game's cast bar
    if addon.windows.hasPosition("castbox") then spot = false end
    if spot ~= self.castBarAnchor and spot ~= false then
        self:ClearAllPoints()
        if spot then
            self:SetPoint("BOTTOM", spot, "BOTTOM", 0, -4)
        else
            self:SetPoint("CENTER", UIParent, "CENTER", 0, -165)
        end
        self.castBarAnchor = spot
    end
    local progress = craft.Progress()
    self.castBar:SetValue(progress.fraction or 0)
    local castText = progress.castLeft and formatSeconds(progress.castLeft) or ""
    if self.castText:GetText() ~= castText then self.castText:SetText(castText) end
    local series = seriesText(progress)
    if self.series:GetText() ~= series then self.series:SetText(series) end
    -- the time belongs to the whole order below, not only to this series
    local left = progress.seconds and progress.seconds > 0
        and craftText("craftEstimate", addon.FormatRemaining(progress.seconds)) or ""
    if self.orderTime:GetText() ~= left then self.orderTime:SetText(left) end
end

local function refreshCraftProgress()
    local state = craft.GetState()
    local job = craft.GetJob()
    -- switched off in the settings: the game's own cast bar stays; the route card shows a series it started itself
    if not addon.modules.enabled("castbox") or (addon.mini and addon.mini.Covers(job)) then
        if progressFrame then progressFrame:Hide() end
        return
    end
    if not progressFrame then
        if state ~= CS.CRAFTING then return end
        progressFrame = box(UIParent, 340, 164)
        progressFrame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
            edgeSize = 12, insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        progressFrame:SetBackdropColor(0.12, 0.085, 0.055, 0.98)
        progressFrame:SetBackdropBorderColor(0.78, 0.63, 0.41)
        progressFrame:SetPoint("CENTER", UIParent, "CENTER", 0, -165)
        progressFrame:SetFrameStrata("HIGH")
        -- dragged directly or in the layout editor; until then it follows the game's cast bar. Locked positions let
        -- the mouse through to the world again.
        addon.windows.attach("castbox", progressFrame, { onPlace = function(left, top)
            local scale = progressFrame:GetScale() or 1
            progressFrame:ClearAllPoints()
            if not (left and top) then
                progressFrame.castBarAnchor = nil
                progressFrame:SetPoint("CENTER", UIParent, "CENTER", 0, -165 / scale)
                return
            end
            progressFrame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / scale, top / scale)
        end })
        progressFrame.title = label(progressFrame, "GameFontNormal", "")
        progressFrame.title:SetPoint("TOP", 0, -10)
        progressFrame.castLabel = label(progressFrame, "GameFontNormalSmall", "")
        progressFrame.castLabel:SetPoint("TOPLEFT", 14, -30)
        local castTrack
        castTrack, progressFrame.castBar, progressFrame.castText = progressTrack(progressFrame)
        castTrack:SetPoint("TOPLEFT", 10, -42)
        castTrack:SetPoint("TOPRIGHT", -10, -42)
        -- the series belongs to the bar above it, the whole order to the bar below
        progressFrame.series = label(progressFrame, "GameFontHighlightSmall", "")
        progressFrame.series:SetPoint("TOPLEFT", 14, -70)
        progressFrame.series:SetPoint("TOPRIGHT", -14, -70)
        progressFrame.series:SetJustifyH("CENTER")
        progressFrame.series:SetWordWrap(false)
        progressFrame.orderLabel = label(progressFrame, "GameFontNormalSmall", "")
        progressFrame.orderLabel:SetPoint("TOPLEFT", 14, -94)
        progressFrame.orderTime = label(progressFrame, "GameFontHighlightSmall", "")
        progressFrame.orderTime:SetPoint("TOPRIGHT", -14, -94)
        progressFrame.orderLabel:SetPoint("RIGHT", progressFrame.orderTime, "LEFT", -8, 0)
        progressFrame.orderLabel:SetJustifyH("LEFT")
        progressFrame.orderLabel:SetWordWrap(false)
        local orderTrack
        orderTrack, progressFrame.orderBar, progressFrame.orderText = progressTrack(progressFrame)
        orderTrack:SetPoint("TOPLEFT", 10, -108)
        orderTrack:SetPoint("TOPRIGHT", -10, -108)
        progressFrame.orderBar:SetStatusBarColor(0.30, 0.72, 0.36)
        progressFrame.footer = label(progressFrame, "GameFontHighlightSmall", "")
        progressFrame.footer:SetPoint("BOTTOMLEFT", 14, 11)
        progressFrame.footer:SetPoint("BOTTOMRIGHT", -14, 11)
        progressFrame:SetScript("OnUpdate", updateCraftProgress)
    end
    if not job then
        if state ~= CS.CRAFTING then progressFrame:Hide() end
        return
    end
    if state ~= CS.CRAFTING and not progressFrame:IsShown() then return end
    progressFrame.title:SetText(job.name)
    progressFrame.castLabel:SetText(craftText("craftCurrentCast"))
    progressFrame.orderLabel:SetText(job.kind == "intermediate" and job.name or craftText("craftWholeOrder"))
    local done, target = craft.GetProgress(job)
    progressFrame.orderBar:SetMinMaxValues(0, math.max(1, target))
    progressFrame.orderBar:SetValue(math.min(done, target))
    progressFrame.orderText:SetText(("%d / %d"):format(done, target))
    local footer = craftText("craftOpenCount", craft.GetOpen(job))
    local yield = yieldText(job.id)
    if yield then footer = footer .. "  ·  " .. yield end
    if state ~= CS.CRAFTING then
        local text, color = stateLabel(state)
        footer = ("|cff%02x%02x%02x%s|r  ·  %s"):format(color[1] * 255, color[2] * 255, color[3] * 255, text, footer)
        progressFrame.castBar:SetValue(state == CS.COMPLETED and 1 or 0)
        progressFrame.castText:SetText("")
        progressFrame.series:SetText("")
        progressFrame.orderTime:SetText("")
    else
        progressFrame.linger = 0
        progressFrame.series:SetText(seriesText(craft.Progress()))
    end
    progressFrame.footer:SetText(footer)
    progressFrame:EnableMouse(not addon.windows.isLocked())
    progressFrame:Show()
    if state == CS.CRAFTING and addon.mini and addon.mini.castbar then addon.mini.castbar.update(0) end
end

------------------------------------------------------------------------------
-- Planning list launcher: selects the order and, when needed, opens the profession
-- (protected spell cast, hence the secure button). It never crafts.
------------------------------------------------------------------------------
local function launcherTooltip(self)
    local row = self.row
    local id = self.navigate and self.recipeID or row.launchID
    if not id then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if craft.IsCrafting() then
        GameTooltip:AddLine(craftText("craftLauncherLocked"), 1, 0.62, 0.25, true)
    end
    if self.navigate then
        -- navigation only: nothing is crafted here
        GameTooltip:AddLine(craftText("pcGoto"), 1, 1, 1, true)
        GameTooltip:AddLine(craftText("pcGotoTip"), 1, 0.85, 0.64, true)
        GameTooltip:Show()
        return
    end
    local _, name = professionForRecipe(id)
    GameTooltip:AddLine(craftText("craftLauncherTip", name or addon.GetText().unknownProfession), 1, 1, 1, true)
    GameTooltip:AddLine(craftText(craft.Ready(id) and "craftOneClick" or "craftTwoClicks"), 0.7, 0.9, 1, true)
    local duration = castDuration(id)
    if duration and row.launchCount and row.launchCount > 0 then
        local seconds = math.ceil(duration * row.launchCount)
        GameTooltip:AddLine(addon.GetText().craftDuration:format(SecondsToTime(seconds)), 1, 0.85, 0.64, true)
    end
    GameTooltip:Show()
end

-- navigate: a button that only shows the recipe ("go to recipe"); it never crafts (addon.ShowRecipe).
local function createLauncher(row, width, navigate)
    local launch = CreateFrame("Button", nil, row, secureButtonTemplates)
    launch.row, launch.navigate = row, navigate
    launch:SetSize(width, 21)
    launch:RegisterForClicks("LeftButtonUp")
    launch:SetAttribute("useOnKeyDown", false)
    launch:SetAttribute("_onstate-combat", [[
        if newstate == "combat" then self:SetAttribute("type", nil) end
    ]])
    RegisterStateDriver(launch, "combat", "[combat] combat; ready")
    launch:SetScript("PreClick", function(self, mouseButton)
        -- a running series: the profession spell must not close its window
        if not InCombatLockdown() and mouseButton == "LeftButton" and craft.IsCrafting() then
            self:SetAttribute("type", nil)
        end
    end)
    -- the shared craft action: crafts at once with the profession open, else opens it
    launch:SetScript("PostClick", function(_, mouseButton, down)
        local id = launch.navigate and launch.recipeID or row.launchID
        if down or mouseButton ~= "LeftButton" or not id then return end
        local result
        if launch.navigate then result = addon.ShowRecipe(id)
        else result = addon.CraftClick(id, row.launchCount, row.launchOptions) end
        -- Leave the planning list so the original professions window is visible.
        if (result == "opened" or result == "manual" or result == "shown")
            and shoppingWindow and shoppingWindow:IsShown() then
            shoppingWindow:Hide()
        end
        GameTooltip:Hide()
        queue()
    end)
    launch:SetScript("OnEnter", launcherTooltip)
    launch:SetScript("OnLeave", function() GameTooltip:Hide() end)
    addon.RegisterSecureControl(launch)
    return launch
end

local function bindLauncher(row, id, options, count)
    row.launchID, row.launchOptions, row.launchCount = id, options, count
    local launch = row.craft
    if not launch or InCombatLockdown() then return end
    local spell = id and addon.OpeningSpell(id)
    launch:SetAttribute("type", spell and "spell" or nil)
    launch:SetAttribute("spell", spell)
    launch:SetShown(id ~= nil)
    launch:SetEnabled(id ~= nil and not craft.IsCrafting())
end

------------------------------------------------------------------------------
-- Secure craft button used by the list rows and the level route window. The professions window's own
-- Create buttons stay the only craft controls on the recipe page (no order box of our own there).
------------------------------------------------------------------------------
local function secureCraftButton(parent, width, getCount)
    local control = CreateFrame("Button", nil, parent, secureButtonTemplates)
    control:SetSize(width, 22)
    control:RegisterForClicks("LeftButtonUp")
    control:SetAttribute("useOnKeyDown", false)
    control:SetAttribute("_onstate-combat", [[
        if newstate == "combat" then self:SetAttribute("type", nil) end
    ]])
    RegisterStateDriver(control, "combat", "[combat] combat; ready")
    control:SetScript("PreClick", function(self, mouseButton, down)
        if InCombatLockdown() or down or mouseButton ~= "LeftButton" then return end
        local create = page and page.CreateButton
        local ok, why = false, "state"
        if create and self:GetAttribute("clickbutton") == create then ok, why = craft.BeginCraft(getCount()) end
        if not ok then
            -- Refused: no click reaches Blizzard's button. The attribute is restored on refresh.
            self:SetAttribute("type", nil)
            print("ForeverCraft: " .. reasonText(why))
        end
    end)
    control:SetScript("PostClick", function() queue() end)
    addon.RegisterSecureControl(control)
    return control
end

-- The game's own recipe link opens the profession at the recipe. The profession spell is
-- only cast while the professions interface is not loaded yet, or if that did not open it.
function addon.OpeningSpell(recipeID)
    local profession = recipeID and professionForRecipe(recipeID)
    if not profession or professionWindowShows(profession) or page and not craft.OpenFailed(recipeID) then return end
    return professionSpell(profession)
end

-- Navigation only: the recipe of a plan entry in the professions window (profession opened first if needed,
-- recipe selected and scrolled into view by the client's own selection, the open quantity taken from the plan
-- by the controller). Crafting stays with the craft buttons. -> the controller's result or a refusal
function addon.ShowRecipe(recipeID)
    local function say(key)
        print("ForeverCraft: " .. (addon.GetText()[key] or addon.strings.enUS[key] or key))
    end
    if InCombatLockdown() then say("craftReason_combat"); return "combat" end
    local professionID = recipeID and professionForRecipe(recipeID)
    if not professionID then say("craftReason_recipe_unknown"); return "recipe_unknown" end
    if not professionWindowShows(professionID) and not professionSpell(professionID) then
        say("pcNoProfession")
        return "no_profession"
    end
    local entry = ForeverCraftShopping and ForeverCraftShopping[recipeID]
    local status = addon.recipeBook and addon.recipeBook.status(recipeID, addon.inventory
        and addon.inventory.currentKey(), professionID)
    local needsLearning = status == "unlearned" or type(entry) == "table" and addon.PlanNote(recipeID, entry)
    if status ~= "learned" and needsLearning then
        say("craftReason_recipe_unknown")
        return "unlearned"
    end
    -- ForeverCraft's own pages would cover the recipe: closed before the window shows
    if addon.CloseForeverCraftOverlays then addon.CloseForeverCraftOverlays() end
    local result = craft.Show(recipeID)
    if result == "unlearned" then say("craftReason_recipe_unknown")
    elseif result ~= "shown" and result ~= "opened" then say("craftReason_" .. result) end
    queue()
    return result
end

-- One click on any craft control: do it, or say what the next click will do.
function addon.CraftClick(recipeID, wanted, options)
    if InCombatLockdown() then
        print("ForeverCraft: " .. craftText("bankTakeCombat"))
        return "combat"
    end
    -- ForeverCraft's own pages would cover the recipe: closed before the window shows
    if addon.CloseForeverCraftOverlays then addon.CloseForeverCraftOverlays() end
    local result, count = craft.Start(recipeID, wanted, options)
    if result == "opened" then print("ForeverCraft: " .. craftText("craftClickAgain", wanted or 1))
    elseif result == "manual" then print("ForeverCraft: " .. craftText("craftUseWindow"))
    elseif result ~= "started" then print("ForeverCraft: " .. reasonText(result)) end
    queue()
    return result, count
end

-- The route card was opened or closed: the other displays follow.
function addon.RefreshCraftViews()
    refreshCraftProgress()
    queue()
end

-- Like bindLauncher, for a navigation button: it casts the profession spell only while the profession is not shown.
local function bindNavigator(control, recipeID)
    control.recipeID = recipeID
    if InCombatLockdown() then return end
    local spell = recipeID and addon.OpeningSpell(recipeID)
    control:SetAttribute("type", spell and "spell" or nil)
    control:SetAttribute("spell", spell)
    control:SetShown(recipeID ~= nil)
    control:SetEnabled(recipeID ~= nil and not craft.IsCrafting())
end

-- The secure craft controls, shared with the level route's small window and the list.
addon.craftControls = {
    launcher = createLauncher, bind = bindLauncher, secure = secureCraftButton, progressTrack = progressTrack,
    window = function() return page end, professionSpell = professionSpell,
}

craft.OnChange(function()
    planDirty = true
    queue()
    refreshCraftProgress()
end)

-- Craft sections of a calculated level route (nil = all, one step or a set of steps) taken
-- into the list; target "plan", "buy" or "both". Returns the report and the message.
function addon.PlanRouteResult(result, selection, target)
    if not ForeverCraftShopping then return end
    target = target or "plan"
    local report = addon.PlanRoute(ForeverCraftShopping, result, selection, craft.IsLocked, target)
    local L = addon.GetText()
    local function text(name) return L[name] or addon.strings.enUS[name] end
    local key = target == "buy" and "gdAddedShop" or target == "both" and "gdAddedBoth" or "gdAddedPlan"
    local message = text(key):format(report.sections)
    if report.unlearned > 0 then message = message .. " " .. text("gdPlannedUnlearned"):format(report.unlearned) end
    if report.failed > 0 then message = message .. " " .. text("gdPlannedFailed"):format(report.failed) end
    print("ForeverCraft: " .. message)
    craft.Log("Route planned: %d recipes, %d crafts, %d failed", report.recipes, report.crafts, report.failed)
    craft.OnPlanChanged()
    return report, message
end

-- One planned craft of a learned recipe, added from the recipe collection.
function addon.PlanRecipe(recipeID, professionID)
    local ok, added, open = addon.AddShoppingRecipe(ForeverCraftShopping, recipeID, 1,
        { professionID = professionID })
    if not ok then
        print("ForeverCraft: " .. addon.GetText().nothingToAdd)
        return false
    end
    craft.Log("Plan %s: +%d added, open %d", tostring(recipeID), added, open)
    craft.OnPlanChanged()
    return true
end

-- Controls of a planned craft from right to left: remove, "go to recipe" (secure), save, quantity. The unprotected
-- controls are anchored to the row with an offset computed from the width of the controls to their right (the
-- navigation button fits its width to the text), so nothing is anchored to the protected button and the protected
-- button is never re-anchored when its text changes.
local JOB_TOP, JOB_EDGE, JOB_GAP, JOB_REMOVE = -8, 2, 4, 22
local function placeJobControls(row)
    local x = JOB_EDGE + JOB_REMOVE + JOB_GAP + (row.toRecipe:GetWidth() or 100) + JOB_GAP
    row.save:ClearAllPoints()
    row.save:SetPoint("TOPRIGHT", row, "TOPRIGHT", -x, JOB_TOP)
    x = x + (row.save:GetWidth() or 76) + 25
    row.target:ClearAllPoints()
    row.target:SetPoint("TOPRIGHT", row, "TOPRIGHT", -x, JOB_TOP)
end

local function createPlannedJobRow(card, refresh)
    local row = CreateFrame("Frame", nil, card)
    row:SetHeight(68)
    addon.planRows.Attach(row)

    row.remove = CreateFrame("Button", nil, row, "UIPanelCloseButton")
    -- the three controls of a planned craft (quantity, save, remove) are one unit: the same height, on one middle line
    row.remove:SetSize(22, 22)
    row.remove:SetPoint("TOPRIGHT", row, "TOPRIGHT", -2, -8)
    row.remove:SetScript("OnClick", function()
        if craft.IsLocked(row.id) then return end
        craft.Log("Plan removed: %s", tostring(row.id))
        ForeverCraftShopping[row.id] = nil
        craft.OnPlanChanged()
        refresh()
    end)
    -- quantity controls, then "go to recipe", then remove: navigation only, crafting stays with row.craft below
    row.toRecipe = createLauncher(row, 100, true)
    row.toRecipe:SetHeight(22)
    -- anchored to its own row only: the client refuses to anchor a protected frame to an unprotected sibling
    -- ("Cannot anchor protected frames to regions"); the others follow its width in placeJobControls
    row.toRecipe:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(JOB_EDGE + JOB_REMOVE + JOB_GAP), JOB_TOP)
    row.save = button(row, 76, "")
    row.save:SetHeight(22)
    row.target = CreateFrame("EditBox", nil, row, "NumericInputSpinnerTemplate")
    row.target:SetSize(42, 22)
    placeJobControls(row)
    row.target:SetAutoFocus(false)
    row.target:SetMaxLetters(4)
    row.target.clampIfInputExceedsRange = true
    row.target:SetMinMaxValues(1, 9999)
    row.target:SetOnValueChangedCallback(function()
        if not row.updatingTarget then row.targetDirty = true end
    end)
    local function save()
        local entry, amount = ForeverCraftShopping[row.id], tonumber(row.target:GetText())
        -- The field holds the OPEN quantity; confirmed crafts (done) are never changed here.
        if entry and amount and amount >= 1 and not craft.IsLocked(row.id) then
            if entry.target then
                addon.SetPlanTarget(entry, entry.done + amount)
            else
                ForeverCraftShopping[row.id] = nil
                addon.AddShoppingRecipe(ForeverCraftShopping, row.id, amount)
            end
            craft.Log("Plan %s: open set to %d", tostring(row.id), amount)
            craft.OnPlanChanged()
        end
        row.targetDirty = nil
        row.target:ClearFocus()
        refresh()
    end
    row.save:SetScript("OnClick", save)
    row.target:SetScript("OnEnterPressed", save)
    row.target:SetScript("OnEscapePressed", function(self)
        row.targetDirty = nil
        self:ClearFocus()
        refresh()
    end)
    row.craft = createLauncher(row, 148)
    row.craft:SetPoint("BOTTOMRIGHT", -2, 4)
    return row
end

-- One row of the crafts view. notes: kind of the order. -> height of the row
local function updatePlannedJobRow(row, job, notes)
    local L = addon.GetText()
    if row.id ~= job.id then
        row.targetDirty = nil
        row.target:ClearFocus()
    end
    row.id = job.id
    -- Open quantity and an estimate of what the bags allow right now. Whether a
    -- craft can really start is decided in the professions window (controller).
    local active = craft.GetJob()
    local activeState = craft.GetState()
    if active and active.id == job.id and activeState ~= CS.IDLE then
        notes[#notes + 1] = (stateLabel(activeState))
    end
    if job.note then notes[#notes + 1] = job.note end
    row.save:SetText(L.planSave)
    row.toRecipe:SetText(craftText("pcGoto"))
    placeJobControls(row)
    bindNavigator(row.toRecipe, job.id)
    local locked = craft.IsLocked(job.id)
    row.save:SetEnabled(not locked)
    row.remove:SetEnabled(not locked)
    if not row.targetDirty and not row.target:HasFocus() then
        row.updatingTarget = true
        row.target:SetValue(job.quantity or 1)
        row.updatingTarget = nil
    end
    local now = job.quantity and math.min(job.quantity, job.craftable or 0) or 0
    if now > 0 and craft.Ready(job.id) then row.craft:SetText(craftText("craftButtonCount", now))
    else row.craft:SetText(craftText(now > 0 and "craftPrepare" or "craftShowRecipe")) end
    bindLauncher(row, job.quantity and job.id or nil, nil, job.quantity)
    -- measured after the row has its width
    return addon.planRows.Update(row, job, notes)
end

-- Context band of the docked shopping list: how much of the material need is covered and how much is still missing.
local function shoppingContext()
    local missing = 0
    for _, section in ipairs(shoppingSections or {}) do missing = missing + #(section.itemIDs or {}) end
    return { icon = shoppingIcon, title = addon.GetText().shopping,
        subtitle = shoppingNeeded > 0 and addon.ui.ctx("ctxMaterials"):format(shoppingOwned, shoppingNeeded) or nil,
        info = missing > 0 and addon.ui.ctx("ctxMissing"):format(missing) or nil }
end

local function refreshShopping()
    if not ForeverCraftShopping then return end
    if next(ForeverCraftShopping) then
        shoppingLines, shoppingSections, shoppingOwned, shoppingNeeded = addon.GetShoppingLines(ForeverCraftShopping)
    else
        shoppingLines, shoppingSections, shoppingOwned, shoppingNeeded = {}, {}, 0, 0
    end
    if shoppingBand and shoppingDocked then shoppingBand.Set(shoppingContext()) end
    addon.RefreshSideShopping(shoppingSections)
    if addon.planCompanion then addon.planCompanion.Refresh() end
    if not shoppingWindow or not shoppingWindow:IsShown() or InCombatLockdown() then return end
    local L = addon.GetText()
    -- Title, hint and buttons first: they must stay readable whatever a row does.
    local headerTitle = addon.HeaderTitle(L.shopping)
    if shoppingDocked then
        if shoppingTitleText and shoppingTitleText:GetText() ~= headerTitle then
            shoppingTitleText:SetText(headerTitle)
        end
    else
        local shellTitle = shoppingShell.TitleContainer and shoppingShell.TitleContainer.TitleText
        if not shellTitle or shellTitle:GetText() ~= headerTitle then shoppingShell:SetTitle(headerTitle) end
    end
    local emptyPlan = next(ForeverCraftShopping) == nil
    shoppingWindow.clear:SetText(L.clearShopping)
    shoppingWindow.clear:SetEnabled(not emptyPlan)
    shoppingWindow.clear:SetDisabledReason(emptyPlan and L.clearShoppingEmpty or nil)
    shoppingWindow.clear:SetTooltip(L.clearShopping, L.clearShoppingTip)
    shoppingWindow.close:SetTooltip(L.done, L.doneShoppingTip)
    shoppingWindow.close:SetText(L.done)
    local offered = addon.bankTake.isOpen() and not addon.bankTake.running() and addon.bankTake.summary().total or 0
    shoppingWindow.take:SetText(craftText("bankTakeAll"))
    shoppingWindow.take:SetEnabled(offered > 0)
    addon.planTabs.Render(shoppingWindow, { sections = shoppingSections, banked = addon.bankTake.counts(),
        refresh = refreshShopping, updateJobRow = updatePlannedJobRow,
        createJobRow = function(parent) return createPlannedJobRow(parent, refreshShopping) end })
    if addon.nav then addon.nav.observe("shopping") end
end

addon.bankTake.onChange(refreshShopping)

-- a finished auction house scan changed the prices behind the lists
function addon.RefreshShoppingPrices()
    if addon.prices then addon.prices.invalidate() end
    refreshShopping()
end

-- item or spell data of a planned entry arrived
addon.planRows.onData = refreshShopping

-- Plan changed from outside the lists (an active route).
function addon.RefreshPlanViews()
    craft.OnPlanChanged()
    planDirty = true
    refreshShopping()
    queue()
end

local function showShopping(dock)
    if addon.CloseProfessionGuide then addon.CloseProfessionGuide() end
    if InCombatLockdown() then return end
    if addon.intro then addon.intro.maybeOffer() end
    addon.CloseDisenchant()
    addon.CloseBank()
    if not shoppingWindow then
        local shell = CreateFrame("Frame", nil, UIParent, "PortraitFrameTemplate")
        shoppingShell = shell
        addon.AddSettingsGear(shell)
        if addon.nav then
            addon.nav.attach(shell, nil, function(area, state) return area == "shopping" and not state.docked end)
        end
        shell:Hide()
        addon.ui.brandPortrait(shell)
        shell:SetPoint("CENTER")
        shell:SetFrameStrata("DIALOG")
        shell:SetMovable(true)
        shell:SetClampedToScreen(true)
        shell:EnableMouse(true)
        shell:RegisterForDrag("LeftButton")
        addon.windows.attach("shopping", shell)
        local sizing
        shell:HookScript("OnSizeChanged", function()
            if sizing or not shell:IsShown() then return end
            sizing = true
            C_Timer.After(0.05, function() sizing = false; refreshShopping() end)
        end)
        shell:HookScript("OnHide", function()
            if shoppingWindow:GetParent() == shell then shoppingWindow:Hide() end
        end)

        local frame = CreateFrame("Frame", nil, shell)
        shoppingWindow = frame
        frame:Hide()
        frame:EnableMouse(true)
        local backdrop = frame:CreateTexture(nil, "BACKGROUND")
        backdrop:SetAllPoints()
        backdrop:SetColorTexture(33 / 255, 25 / 255, 19 / 255, 1)
        local inset = CreateFrame("Frame", nil, frame)
        inset:SetPoint("TOPLEFT", 4, -4)
        inset:SetPoint("BOTTOMRIGHT", -4, addon.ui.theme.actionBar.height + 4)
        local bottomLine = inset:CreateTexture(nil, "ARTWORK")
        bottomLine:SetPoint("BOTTOMLEFT", 4, 0)
        bottomLine:SetPoint("BOTTOMRIGHT", -4, 0)
        bottomLine:SetHeight(1)
        bottomLine:SetColorTexture(0.37, 0.27, 0.15, 0.55)
        -- crates, cloth and bag (Art/FC_BG_ShoppingList.tga): once, on the list's own area (it moves with the window
        -- when docked), bottom right below the last row; PlanTabs.Render lays it out
        frame.motif = addon.ui.background(inset, "shopping", { manual = true, offsetY = 4 })
        frame:HookScript("OnShow", function()
            if addon.nav then addon.nav.observe("shopping") end
        end)
        frame:HookScript("OnHide", function()
            if addon.nav then addon.nav.observe("shopping"); addon.nav.observe("native") end
            shoppingDocked = false
            restoreProfessionPage()
            queueLayout()
            setShoppingSelected(false)
            if shell:IsShown() then shell:Hide() end
        end)

        frame.empty = label(frame, "GameFontHighlightSmall", "")
        frame.empty:SetPoint("TOPLEFT", inset, "TOPLEFT", 14, -14)
        frame.empty:SetPoint("RIGHT", frame, "RIGHT", -16, 0)
        frame.empty:SetWordWrap(true)

        local scroll = CreateFrame("ScrollFrame", nil, inset, "UIPanelScrollFrameTemplate")
        frame.inset, frame.scroll = inset, scroll
        scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 14, -14)
        scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -25, 8)
        local content = CreateFrame("Frame", nil, scroll)
        frame.content, frame.collapsed = content, {}
        content:SetSize(330, 1)
        scroll:SetScrollChild(content)
        addon.HideUnusedScrollbar(scroll)
        scroll:HookScript("OnSizeChanged", function(self) content:SetWidth(self:GetWidth()) end)

        -- one action bar: destructive action left, bank action centred, closing action right; every button is only
        -- as wide as its icon and text need
        frame.clear = addon.ui.button(frame, { kind = "critical", icon = "Interface/RaidFrame/ReadyCheck-NotReady" })
        frame.clear:SetScript("OnClick", function()
            if craft.IsCrafting() then return end
            craft.Log("Plan cleared")
            wipe(ForeverCraftShopping)
            craft.OnPlanChanged()
            refreshShopping()
        end)
        frame.close = addon.ui.button(frame, { kind = "primary", icon = "Interface/RaidFrame/ReadyCheck-Ready" })
        frame.close:SetScript("OnClick", function() frame:Hide() end)
        frame.take = addon.ui.button(frame, { kind = "secondary", icon = "Interface/Icons/INV_Box_02" })
        frame.take:SetMotionScriptsWhileDisabled(true)
        frame.take:SetScript("OnClick", function() addon.bankTake.start(addon.bankTake.summary().amounts) end)
        frame.take:SetScript("OnEnter", addon.bankTake.tooltip)
        frame.take:SetScript("OnLeave", function() GameTooltip:Hide() end)
        frame.actions = addon.ui.actionBar(frame,
            { left = { frame.clear }, center = { frame.take }, right = { frame.close } })
        frame.actions:SetPoint("BOTTOMLEFT", 4, 4)
        frame.actions:SetPoint("BOTTOMRIGHT", -4, 4)
    end
    if page and page:IsVisible() and form:GetRecipeInfo() then addon.RememberIntermediateRecipes() end
    local docked = dock == true and shoppingTab and root:IsShown()
    restoreProfessionPage()
    shoppingDocked = docked and true or false
    shoppingWindow:SetParent(shoppingDocked and root or shoppingShell)
    shoppingWindow:ClearAllPoints()
    shoppingWindow:SetFrameStrata(shoppingDocked and "FULLSCREEN_DIALOG" or "DIALOG")
    shoppingWindow:SetFrameLevel((shoppingDocked and root or shoppingShell):GetFrameLevel() + 1)
    if shoppingDocked then
        shoppingShell:Hide()
        shoppingWindow:SetPoint("TOPLEFT", root, "TOPLEFT", 6, -72)
        shoppingWindow:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -6, 6)
        if not shoppingBand then
            shoppingBand = addon.ui.contextBand(root, header, { bandOnly = true, inset = 3 })
            shoppingHeaderArt = shoppingBand.art
        end
        shoppingHeaderArt:Show()
        shoppingBand.Set(shoppingContext())
        local title = root.TitleContainer and root.TitleContainer.TitleText
        if title then
            if not shoppingTitleText then
                shoppingTitleText = root.TitleContainer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
                shoppingTitleText:SetAllPoints(title)
                shoppingTitleText:SetJustifyH("CENTER")
                shoppingTitleText:SetWordWrap(false)
            end
            savedTitleAlpha = title:GetAlpha()
            title:SetAlpha(0)
            local L = addon.GetText()
            shoppingTitleText:SetText(addon.HeaderTitle(L.shopping))
            shoppingTitleText:Show()
        end
        local portrait = root.PortraitContainer and root.PortraitContainer.portrait
        if portrait then
            savedPortrait = portrait:GetTexture()
            addon.ui.applyLogo(root)
            shoppingPortrait = portrait:GetTexture()
        end
        hiddenPages = {}
        for _, professionPage in ipairs(root.Pages or { page, root.BookPage }) do
            hiddenPages[professionPage] = professionPage:GetAlpha()
            professionPage:SetAlpha(0)
        end
        for _, tab in ipairs({ root.ProfessionsOverviewTab, unpack(root.rightProfessionTabs) }) do
            if tab:GetID() == root.selectedGamepadTabID then previousTab = tab end
            tab:SetChecked(false)
        end
    else
        local width = root and math.min(root:GetWidth(), UIParent:GetWidth() - 40) or 390
        local height = root and math.min(root:GetHeight(), UIParent:GetHeight() - 40) or 440
        -- wide enough for the columns of the materials table
        shoppingShell:SetSize(math.max(600, width), math.max(380, height))
        shoppingWindow:SetPoint("TOPLEFT", shoppingShell, "TOPLEFT", 6, -30)
        shoppingWindow:SetPoint("BOTTOMRIGHT", shoppingShell, "BOTTOMRIGHT", -6, 6)
        shoppingShell:Show()
    end
    GameTooltip:Hide()
    shoppingWindow:Show()
    setShoppingSelected(shoppingDocked)
    refreshShopping()
    queueLayout()
end

-- The list with one of its views, from the level route's small window.
function addon.OpenShopping(tab)
    addon.planTabs.select(tab)
    if shoppingWindow and shoppingWindow:IsVisible() then refreshShopping() else showShopping(false) end
end

if addon.nav then
    addon.nav.register("shopping", {
        capture = function()
            if not shoppingWindow or not shoppingWindow:IsShown() then return end
            local collapsed = {}
            for id, value in pairs(shoppingWindow.collapsed) do collapsed[id] = value end
            return { key = "shopping", docked = shoppingDocked, collapsed = collapsed, tab = addon.planTabs.selected(),
                scroll = shoppingWindow.scroll:GetVerticalScroll() }
        end,
        restore = function(state)
            if InCombatLockdown() then return false end
            addon.planTabs.select(state.tab)
            showShopping(state.docked)
            if not shoppingWindow or not shoppingWindow:IsShown() then return false end
            wipe(shoppingWindow.collapsed)
            for id, value in pairs(state.collapsed or {}) do shoppingWindow.collapsed[id] = value end
            refreshShopping()
            shoppingWindow.scroll:SetVerticalScroll(state.scroll or 0)
            return true
        end,
        -- docked, the page heading is the context band's title in the content: the path stays empty there, so the name
        -- is not written a second time next to the arrows; the loose window has no band and keeps the path
        path = function(entry)
            if entry and entry.docked then return {} end
            return { { label = addon.GetText().shopping } }
        end,
        title = function() return addon.GetText().shopping end,
    })
    -- The professions window without a ForeverCraft view on it.
    local function overlayOpen()
        return (shoppingWindow and shoppingWindow:IsShown() and shoppingDocked)
            or (addon.IsGuideOpen and addon.IsGuideOpen()) or (addon.IsLedgerDocked and addon.IsLedgerDocked())
            or (addon.IsDisenchantOpen and addon.IsDisenchantOpen())
    end
    local function closeOverlays()
        if addon.CloseProfessionGuide then addon.CloseProfessionGuide() end
        if addon.CloseBank then addon.CloseBank() end
        if addon.CloseDisenchant then addon.CloseDisenchant() end
        if shoppingWindow and shoppingWindow:IsShown() and shoppingDocked then shoppingWindow:Hide() end
    end
    addon.nav.register("native", {
        capture = function()
            if root and root:IsShown() and not overlayOpen() then return { key = "native" } end
        end,
        restore = function()
            if InCombatLockdown() or not root or not root:IsShown() then return false end
            closeOverlays()
            queue()
            return true
        end,
        path = function()
            local nav = addon.nav
            if not root or root.BookPage and root.BookPage:IsVisible() then
                return { { label = nav.text("navOverview") } }
            end
            local info = Professions and Professions.GetProfessionInfo()
            local id = info and (info.parentProfessionID or info.professionID)
            return { { label = nav.text("navProfessions"), go = addon.OpenProfessionOverview },
                { label = info and (info.parentProfessionName or info.professionName) or nav.professionName(id) } }
        end,
    })
    addon.CloseForeverCraftOverlays = closeOverlays
end

-- Combat only blocks the layout if the client actually treats the window as protected;
-- in that case PLAYER_REGEN_ENABLED applies it right after the fight.
local function layoutLocked()
    return InCombatLockdown() and (root:IsProtected() or list:IsProtected() or form:IsProtected())
end

local function refresh()
    if not page or not page:IsVisible() then return end
    if layoutLocked() then fitToWindow(); return end
    local favorite, title = form.FavoriteButton, form.OutputText
    if favorite and favorite:IsShown() and title and title:IsShown() and list:IsShown() then
        local _, titleY = title:GetCenter()
        local top = form:GetTop()
        if top and titleY then
            local y = titleY - top + 1
            local point, relative, target, x, oldY = favorite:GetPoint()
            if point ~= "RIGHT" or relative ~= form or target ~= "TOPRIGHT" or x ~= -18
                or not oldY or math.abs(oldY - y) > 0.5 then
                favorite:ClearAllPoints()
                favorite:SetPoint("RIGHT", form, "TOPRIGHT", -18, y)
            end
        end
    end
    local recipe = form:GetRecipeInfo()
    local id = recipe and recipe.recipeID
    if id then addon.RememberIntermediateRecipes() end
    local spinner = page.CreateMultipleInputBox
    local count = spinner and spinner:GetValue()
    count = tonumber(count)
    if id ~= lastRecipeID then
        lastRecipeID = id
        planner.amount:SetValue(math.max(1, count or 0))
    elseif count and count >= 1 and count ~= nativeQuantity then
        planner.amount:SetValue(count)
    end
    nativeQuantity = count
    local reagents = form.Reagents
    addon.reagentSpace.widenDescription(form)
    local visible = id and reagents:IsShown() and not form.isInspection
    planner:SetShown(visible and true or false)
    if not visible then planner.skillScale:Hide() end
    for slot, labels in pairs(reagentLabels) do
        labels.active = false
        if not visible and labels.name:IsShown() then
            slot.Name:SetAlpha(labels.originalAlpha)
            labels.name:Hide()
            labels.count:Hide()
        end
    end
    if not visible then
        addon.reagentSpace.reserve(planner, reagents, 0)
        return
    end
    local showScale = ForeverCraftDB.showSkillScale ~= false and not form.isRecraft
        and addon.UpdateSkillScale(planner.skillScale, recipe, Professions.GetProfessionInfo())
    -- label, spinner with its two buttons, info icon and Plan button
    local rowNeed = planner.quantity:GetStringWidth() + 34 + 40 + addon.ui.theme.button.compact + 31
        + planner.shopping:GetWidth()
    local plain, scaled = addon.reagentSpace.placeRow(planner, planner.skillScale, form, reagents, rowNeed)
    if showScale and not addon.reagentSpace.fits(planner, form, reagents, scaled) then showScale = false end
    planner.skillScale:SetShown(showScale and true or false)

    addon.reagentSpace.reserve(planner, reagents, showScale and scaled or plain)

    local right, left = form:GetRight(), planner:GetLeft()
    if right and left then
        local width = math.max(230, right - left - 18)
        if math.abs(planner:GetWidth() - width) > 0.5 then planner:SetWidth(width) end
    end

    local amount = planner.amount:GetValue()
    local basic = Enum.CraftingReagentType.Basic
    local slots = form:GetSlotsByReagentType(basic)
    for _, slot in ipairs(slots or {}) do
        local data = slot:GetReagentSlotSchematic()
        local reagents = data and data.reagents
        local item = reagents and #reagents == 1 and reagents[1]
        if slot:IsShown() and slot.Name and item and item.itemID and item.itemID > 0 then
            local name = addon.GetLoadedItemName(item.itemID)
            if name and name ~= "" then
                local owned = C_Item.GetItemCount(item.itemID, false)
                local perCraft = data.GetQuantityRequired and data:GetQuantityRequired(item) or data.quantityRequired
                local needed = perCraft * amount
                local color = owned < needed and RED_FONT_COLOR or GREEN_FONT_COLOR
                local labels = reagentLabels[slot]
                if not labels then
                    local font = slot.Name:GetFontObject()
                    labels = {
                        name = label(slot, "GameFontHighlightSmall", ""),
                        count = label(slot, "GameFontHighlightSmall", ""),
                        originalAlpha = slot.Name:GetAlpha(),
                    }
                    if font then
                        labels.name:SetFontObject(font)
                        labels.count:SetFontObject(font)
                    end
                    labels.name:SetPoint("LEFT", slot.Name, "LEFT")
                    labels.count:SetPoint("LEFT", labels.name, "RIGHT", 7, 0)
                    labels.count:SetWordWrap(false)
                    reagentLabels[slot] = labels
                end
                labels.name:SetText(slot:GetNameColor():WrapTextInColorCode(name))
                labels.count:SetText(color:WrapTextInColorCode(("%d/%d"):format(owned, needed)))
                local singleColumn = #slots <= 3 or (#slots == 4 and not form.isRecraft)
                local rowWidth = singleColumn and math.min(form:GetWidth() - 80, 300) or slot:GetWidth() - 45
                local nameWidth = math.max(28, rowWidth - labels.count:GetUnboundedStringWidth() - 7)
                labels.name:SetWidth(math.min(nameWidth, labels.name:GetUnboundedStringWidth()))
                labels.active = true
                labels.name:Show()
                labels.count:Show()
                slot.Name:SetAlpha(0)
            end
        end
    end
    for slot, labels in pairs(reagentLabels) do
        if not labels.active and labels.name:IsShown() then
            slot.Name:SetAlpha(labels.originalAlpha)
            labels.name:Hide()
            labels.count:Hide()
        end
    end
    planner.hint:SetShown(amount > 1 or slots and #slots > 0)
end

local function createWelcomeColumn(book, frameSource)
    local column = CreateFrame("Frame", nil, book)
    local base = column:CreateTexture(nil, "BACKGROUND")
    base:SetAllPoints()
    base:SetColorTexture(24 / 255, 20 / 255, 17 / 255, 1)
    addon.BuildWorkshopLog(column)
    -- The crafting log scene (Art/FC_BG_CraftLog.tga) fills the whole column behind its texts and the two offer
    -- buttons (full-bleed like the ForeverGuild pages; the calm middle of the picture carries the statistics).
    -- its frame is the native ring of a secondary-profession tile (ui.nativeFrame), so the log looks like the tiles
    -- beside it; without a describable tile picture the inset frame texture is the fallback
    local motif = addon.ui.background(column, "craftLog", { manual = true, border = true, frameCopy = frameSource })
    if motif then motif.AddMasked(base) end
    function column.layoutMotif()
        if motif then motif.Layout(column:GetWidth(), column:GetHeight()) end
    end
    -- Offer buttons at the bottom of the crafting log (they replace the profession guide button there).
    if addon.AttachOfferButtons then addon.AttachOfferButtons(column) end
    column:Hide()
    return column
end

local applyingLayout, panelPositionPending
local function guideHeaderSpace()
    local overview = root.BookPage and root.BookPage:IsVisible()
    local recipes = not overview and page:IsVisible() and list:IsShown()
    return recipes and addon.GetProfessionGuideHeaderSpace and addon.GetProfessionGuideHeaderSpace() or 0
end

-- The header art and the window's skill bar, widened by `extra`.
local function widenHeader(extra)
    if header and not (InCombatLockdown() and header.IsProtected and header:IsProtected())
        and math.abs(header:GetWidth() - headerWidth - extra) > 0.5 then
        header:SetWidth(headerWidth + extra)
    end
    local rankExtra = extra - guideHeaderSpace()
    if rankBar and not (InCombatLockdown() and rankBar:IsProtected())
        and math.abs(rankBar:GetWidth() - rankWidth - rankExtra) > 0.5 then
        local oldRankWidth = rankBar:GetWidth()
        local maskOffset = rankBar.overrideMaskRightOffset or 0
        local progress = (rankBar.Mask:GetWidth() - maskOffset) / oldRankWidth
        rankBar:SetWidth(rankWidth + rankExtra)
        for region, baseWidth in pairs(rankRegions) do region:SetWidth(baseWidth + rankExtra) end
        rankBar.Mask:SetWidth(math.max(0.01, rankBar:GetMaskWidth(progress)))
    end
end

-- In a fight the window's own frames may not be changed, but the game can still give the
-- window its narrow width back. Everything ForeverCraft widened itself (header art, skill
-- bar, the line with "Plan") then follows the widths that are really there, so nothing
-- reaches past the frame. The full layout is applied again after the fight.
function fitToWindow()
    if not root or not originalWidth or not originalFormWidth then return end
    local rootExtra = math.max(0, root:GetWidth() - originalWidth)
    local paneExtra = math.max(0, list:GetWidth() - originalListWidth)
        + math.max(0, form:GetWidth() - originalFormWidth)
    widenHeader(math.floor(math.min(rootExtra, paneExtra) + 0.5))
    if not planner or (InCombatLockdown() and planner:IsProtected()) then return end
    local right, left, edge = form:GetRight(), planner:GetLeft(), root:GetRight()
    if right and left then
        if edge then right = math.min(right, edge - 8) end
        local width = right - left - 18
        if width < 170 then planner:Hide()
        elseif math.abs(planner:GetWidth() - math.max(170, width)) > 0.5 and width < planner:GetWidth() then
            planner:SetWidth(width)
        end
    end
end
addon.FitProfessionWindow = fitToWindow

local function updatePanelPositions()
    -- The panel manager must not be driven by addon code in combat.
    if InCombatLockdown() then panelPositionPending = true; return end
    panelPositionPending = nil
    if UpdateUIPanelPositions and root:IsShown() then UpdateUIPanelPositions(root) end
end

local function updateLayout(fromSizeChange)
    if applyingLayout or not root then return end
    if layoutLocked() then
        applyingLayout = true
        fitToWindow()
        applyingLayout = false
        return
    end
    local width = root:GetWidth()
    local nativeWidthChanged = width > 0 and (not appliedWidth or math.abs(width - appliedWidth) > 0.5)
    if nativeWidthChanged then originalWidth = width end
    local formWidth = form:GetWidth()
    if formWidth > 0 and (not appliedFormWidth or math.abs(formWidth - appliedFormWidth) > 0.5) then
        originalFormWidth = formWidth
    end
    if not originalWidth or not originalFormWidth then return end
    applyingLayout = true
    local book = root.BookPage
    local overview = book and book:IsVisible()
    local showWelcome = overview and book:GetAlpha() > 0
    local recipes = not overview and page:IsVisible() and list:IsShown()
    -- The native desired width can be wider than the recipe panes on Forever.
    if recipes then
        local left, right = root:GetLeft(), form:GetRight()
        if left and right and right > left then
            local contentWidth = right - left + 8
            local listExtra = list:GetWidth() - originalListWidth
            local formExtra = formWidth - originalFormWidth
            recipeBaseWidth = contentWidth - listExtra - formExtra
        end
    end
    local baseWidth = recipes and (recipeBaseWidth
        or (page.GetDesiredPageWidth and page:GetDesiredPageWidth())
        or originalWidth) or originalWidth
    local sharedWidth, logVisible
    if book then
        local cards = book.ProfessionsContentFrame
        local primary = cards and cards.PrimaryProfession1
        local third = cards and cards.SecondaryProfession3
        local second = cards and cards.SecondaryProfession2
        local topCard = primary and (primary.Background or primary)
        local bottomCard = third and (third.Background or third)
        local adjacentCard = second and (second.Background or second)
        local rootLeft, rootTop = root:GetLeft(), root:GetTop()
        local left, top, right
        if topCard then
            left, top, right = topCard:GetLeft(), topCard:GetTop(), topCard:GetRight()
        end
        local bottom = bottomCard and bottomCard:GetBottom()
        local neighborLeft = bottomCard and bottomCard:GetLeft()
        local neighborRight = adjacentCard and adjacentCard:GetRight()
        if rootLeft and rootTop and left and top and right and bottom and neighborLeft and neighborRight then
            local gap = math.max(0, neighborLeft - neighborRight)
            -- Blizzard's atlas has transparent padding around the visible card trim.
            local minimumCardWidth = bottomCard:GetWidth() - 8
            local cardHeight = top - bottom
            local start = right - rootLeft + gap
            local rightInset = left - rootLeft + 6
            local minimumWidth = start + minimumCardWidth + rightInset
            local scale = root:GetEffectiveScale() / UIParent:GetEffectiveScale()
            local room = UIParent:GetWidth() / scale - rootLeft - 66
            local preferredCardWidth = math.floor(bottomCard:GetWidth() * 1.3 + 0.5)
            local desiredWidth = math.min(room, start + preferredCardWidth + rightInset)
            local cardWidth = desiredWidth - start - rightInset
            if cardWidth > 0 and cardHeight > 0 and room >= minimumWidth then
                sharedWidth = desiredWidth
            end
            if showWelcome and cardWidth >= minimumCardWidth and cardHeight > 0 then
                logVisible = true
                welcomeColumn = welcomeColumn or createWelcomeColumn(book, bottomCard)
                welcomeColumn:SetPoint("TOPLEFT", root, "TOPLEFT", start, top - rootTop)
                welcomeColumn:SetSize(cardWidth, cardHeight)
                welcomeColumn.refreshText()
            end
        end
    end
    if welcomeColumn then welcomeColumn:SetShown(logVisible == true) end
    if addon.SetProfessionGuideOverviewCard then
        -- The profession guides stay in the title bar; the log card holds the offer buttons.
        addon.SetProfessionGuideOverviewCard(nil)
    end
    local forList, forForm = 0, 0
    if recipes and (not ForeverCraftDB or ForeverCraftDB.wide ~= false) then
        local scale = root:GetEffectiveScale() / UIParent:GetEffectiveScale()
        local room = UIParent:GetWidth() / scale - (root:GetLeft() or 20) - 66
        local previousListExtra = math.floor(baseWidth * 0.57)
        local previousFormExtra = baseWidth - previousListExtra
        local listExtra = math.max(0, (originalListWidth + previousListExtra) * 2 / 3 - originalListWidth)
        local formExtra = math.max(0, (originalFormWidth + previousFormExtra) * 0.75 - originalFormWidth)
        local desiredExtra = listExtra + formExtra
        local target = sharedWidth or math.min(room, baseWidth + desiredExtra)
        local extraWidth = math.max(0, target - baseWidth)
        local listShare = desiredExtra > 0 and listExtra / desiredExtra or 0.5
        forList = math.floor(extraWidth * listShare)
        forForm = extraWidth - forList
    end
    local extra = forList + forForm
    appliedWidth = overview and (sharedWidth or originalWidth) or (baseWidth + extra)
    appliedFormWidth = originalFormWidth + forForm
    if math.abs(list:GetWidth() - originalListWidth - forList) > 0.5 then
        list:SetWidth(originalListWidth + forList)
    end
    if math.abs(formWidth - appliedFormWidth) > 0.5 then
        form:SetWidth(appliedFormWidth)
    end
    if math.abs(width - appliedWidth) > 0.5 then
        root:SetWidth(appliedWidth)
        if not fromSizeChange then updatePanelPositions() end
    end
    if panelPositionPending then updatePanelPositions() end
    widenHeader(extra)
    applyingLayout = false
end

queue = function()
    if queued then return end
    queued = true
    C_Timer.After(0, function()
        queued = false
        if layoutQueued then
            layoutQueued = false
            updateLayout()
        end
        craft.Evaluate()
        refresh()
        if planDirty or (shoppingWindow and shoppingWindow:IsShown()) then
            planDirty = false
            refreshShopping()
        elseif addon.planCompanion then
            -- a profession or window change: the companion window follows the open profession
            addon.planCompanion.Refresh()
        end
    end)
end

queueLayout = function()
    layoutQueued = true
    queue()
end

addon.QueueProfessionLayout = queueLayout

local shownProfession
local function followProfession()
    local info = Professions and Professions.GetProfessionInfo and Professions.GetProfessionInfo()
    local id = info and (info.parentProfessionID or info.professionID)
    if not id or id == 0 then return end
    if shownProfession and shownProfession ~= id then
        if addon.CloseBank then addon.CloseBank() end
        if addon.CloseDisenchant then addon.CloseDisenchant() end
        if shoppingWindow and shoppingWindow:IsShown() and shoppingDocked then
            previousTab = nil
            shoppingWindow:Hide()
        end
    end
    shownProfession = id
    if addon.nav then addon.nav.observe("native") end
end
addon.FollowProfession = followProfession

local function nativeLayoutChanged()
    updateLayout()
    queue()
end

local function recipeLayoutChanged()
    if appliedFormWidth and math.abs(form:GetWidth() - appliedFormWidth) > 0.5 then
        updateLayout()
    end
    queue()
end

local function localize()
    addon.RefreshFishingLog()
    addon.RefreshDisenchantText()
    if addon.RefreshProfessionGuide then addon.RefreshProfessionGuide() end
    if welcomeColumn and welcomeColumn:IsVisible() then welcomeColumn.refreshText() end
    if addon.gearUI then addon.gearUI.Localize() end
    if not planner then return end
    local L = addon.GetText()
    planner.quantity:SetText(L.quantity)
    planner.shopping:SetText(L.addShopping)
    refreshShopping()
    refresh()
    if addon.nav then addon.nav.refresh() end
end

-- Profession art in Blizzard's professions window ---------------------------------------------------------------------
-- Only textures are added (and the client's own profession motif is faded where ours replaces it); no protected frame,
-- script or action is changed. Professions are told apart by skill line id (icon of the card or the slot), never by
-- their localised names. The secondary slots of the overview are cooking, fishing and first aid, in this order
-- (shown for a profession that is not learned yet, desaturated).
local SECONDARY_SLOTS = { 185, 356, 129 }

local function professionKey(id)
    local name = id and addon.ui.PROFESSION_ART[id]
    return name and name:lower() or nil
end

-- the client's own picture for profession `id` among `frame`'s regions: faded while ours is shown; if it is the
-- frame's whole background (card trim included) it stays and ours is not added (no second motif)
local function fadeNativeMotif(frame, id, ours)
    local key = professionKey(id)
    if not key then return true end
    for _, region in ipairs({ frame:GetRegions() }) do
        local atlas = region ~= ours and region.GetAtlas and region:GetAtlas()
        if atlas and atlas:lower():gsub("[^a-z]", ""):find(key, 1, true) then
            if region == rawget(frame, "Background") then return false end
            region:SetAlpha(0)
        end
    end
    return true
end

local function iconsToSkillLines()
    local map = {}
    if GetProfessions and GetProfessionInfo then
        for _, index in pairs({ GetProfessions() }) do
            local _, icon, _, _, _, _, skillLine = GetProfessionInfo(index)
            if icon and skillLine then map[icon] = skillLine end
        end
    end
    return map
end

local function cardSkillLine(card, map)
    local function search(frame)
        for _, region in ipairs({ frame:GetRegions() }) do
            local texture = region.GetTexture and region:GetObjectType() == "Texture" and region:GetTexture()
            if texture and map[texture] then return map[texture] end
        end
    end
    local found = search(card)
    if found then return found end
    for _, child in ipairs({ card:GetChildren() }) do
        found = search(child)
        if found then return found end
    end
end

local function paintCard(card, id, variant, muted)
    if not card then return end
    local native = rawget(card, "Background")
    card.ForeverCraftArt = card.ForeverCraftArt or addon.ui.motif(card, nil, { manual = true, sublevel = 6,
        frameSource = type(native) == "table" and native or nil })
    local art = card.ForeverCraftArt
    art.SetMuted(muted)
    -- a delivered scene has precedence over the native card motif: it fills the whole card (covering the native
    -- picture, which stays untouched underneath); only motifs of the older island format step aside for the native one
    local spec = id and addon.ui.motifSpec(id, variant)
    if spec and spec.scene then
        art.Set(id, variant)
        art.Layout(card:GetWidth(), card:GetHeight())
        return
    end
    if not id or not fadeNativeMotif(card, id, art) then art.Set(nil) return end
    art.Set(id, variant)
    if variant == "wide" then
        -- the wide picture lies over the whole card; its left part is transparent, the motif sits on the right
        art.Layout(card:GetWidth(), card:GetHeight(), { free = card:GetHeight() })
    else
        -- the tall picture only in the card's largest free band (never behind its texts, icon or bar)
        local gapBottom, gapHeight = addon.ui.freeGap(card, { [art] = true, [card.Background or art] = true })
        art.Layout(card:GetWidth(), card:GetHeight(), { free = gapHeight and gapHeight + 6 or 0,
            offsetY = gapBottom and math.max(0, gapBottom - 6) or 0 })
    end
end

local function paintOverviewCards(book)
    local cards = book and book.ProfessionsContentFrame
    if not cards then return end
    local map = iconsToSkillLines()
    for index = 1, 2 do
        local card = cards["PrimaryProfession" .. index]
        if card then paintCard(card, cardSkillLine(card, map), "wide") end
    end
    for index = 1, 3 do
        local card = cards["SecondaryProfession" .. index]
        if card then
            -- the learned state is the one that decides the teacher hint (skill line known to GetProfessions); an
            -- unlearned profession keeps its picture, desaturated under a grey veil, a learned one is coloured again
            local learned = cardSkillLine(card, map)
            paintCard(card, learned or SECONDARY_SLOTS[index], "card", not learned)
        end
    end
end

-- recipe details: the open profession's picture bottom right in the free band of the detail pane, in place of the
-- client's own profession background picture (whose plain variant stays as the pane's base)
local function paintRecipeArt(professionID)
    if not form then return end
    form.ForeverCraftArt = form.ForeverCraftArt or addon.ui.motif(form, nil, { manual = true, sublevel = 6,
        variant = "detail" })
    local art = form.ForeverCraftArt
    local native = type(form.Background) == "table" and form.Background or nil
    local atlas = native and native.GetAtlas and native:GetAtlas()
    local specific = atlas and atlas:lower():find("^professions%-recipe%-background%-")
    local spec = professionID and addon.ui.motifSpec(professionID, "detail")
    if spec and spec.scene then
        -- a delivered scene fills the detail pane; the native per-profession picture is replaced by the plain one
        if specific then
            form.ForeverCraftPlain = true
            native:SetAtlas("Professions-Recipe-Background", false)
        end
        art.Set(professionID, "detail")
        art.Layout(form:GetWidth(), form:GetHeight())
        return
    end
    if not professionID or not addon.ui.PROFESSION_ART[professionID] or not (specific or form.ForeverCraftPlain) then
        art.Set(nil)
        return
    end
    if specific then
        form.ForeverCraftPlain = true
        native:SetAtlas("Professions-Recipe-Background", false)
    end
    art.Set(professionID, "detail")
    local gapBottom, gapHeight = addon.ui.freeGap(form, { [art] = true, [native or art] = true })
    art.Layout(form:GetWidth(), form:GetHeight(), { free = gapHeight and gapHeight + 6 or 0,
        offsetY = gapBottom and math.max(0, gapBottom - 6) or 0 })
end
addon.PaintRecipeArt = function()
    if not form or not form:IsVisible() then return end
    local info = Professions and Professions.GetProfessionInfo and Professions.GetProfessionInfo()
    paintRecipeArt(info and (info.parentProfessionID or info.professionID))
end
addon.PaintOverviewCards = function()
    if root and root.BookPage and root.BookPage:IsVisible() then paintOverviewCards(root.BookPage) end
end

local function attach()
    if root then return end
    local frame = _G.ProfessionsFrame
    local crafting = frame and frame.CraftingPage
    if not crafting or not crafting.RecipeList or not crafting.SchematicForm or not crafting.SchematicForm.Reagents
        or not crafting.SchematicForm.GetSlotsByReagentType then return end
    root, page, list, form = frame, crafting, crafting.RecipeList, crafting.SchematicForm
    originalListWidth = list:GetWidth()
    for _, region in ipairs({ page:GetRegions() }) do
        local atlas = region.GetAtlas and region:GetAtlas()
        if atlas and atlas:lower() == "profession-background-template2" then
            header, headerWidth = region, region:GetWidth()
            break
        end
    end
    local bar = page.RankBar
    if bar and bar.Background and bar.Border and bar.Fill and bar.Mask and bar.GetMaskWidth then
        rankBar, rankWidth = bar, bar:GetWidth()
        rankRegions = {
            [bar.Background] = bar.Background:GetWidth(),
            [bar.Border] = bar.Border:GetWidth(),
            [bar.Fill] = bar.Fill:GetWidth(),
        }
    end

    planner = CreateFrame("Frame", nil, form)
    -- one horizontal row of control height: label, minus/plus, amount, info icon and Plan button share the middle
    -- line (the centre stays where the 18-high row had it)
    planner:SetSize(230, addon.ui.theme.button.height)
    planner:SetFrameLevel(form:GetFrameLevel() + 12)
    planner.skillScale = addon.CreateSkillScale(form, planner)
    planner:Hide()
    planner.quantity = label(planner, "GameFontNormalSmall", "")
    planner.quantity:SetPoint("LEFT")
    local amount = CreateFrame("EditBox", nil, planner, "NumericInputSpinnerTemplate")
    planner.amount = amount
    amount:SetSize(40, addon.ui.theme.button.compact)
    -- generous hit areas for the spinner's own plus/minus buttons
    for _, name in ipairs({ "DecrementButton", "IncrementButton" }) do
        local spin = amount[name]
        if type(spin) == "table" and spin.SetSize then
            spin:SetSize(addon.ui.theme.button.compact, addon.ui.theme.button.compact)
        end
    end
    amount:SetPoint("LEFT", planner.quantity, "RIGHT", 34, 0)
    amount:SetMaxLetters(4)
    amount.clampIfInputExceedsRange = true
    amount.highlightIfInputExceedsRange = true
    amount:SetMinMaxValues(1, 9999)
    amount:SetScript("OnEnterPressed", amount.ClearFocus)
    amount:SetOnValueChangedCallback(queue)

    planner.hint = CreateFrame("Button", nil, planner)
    planner.hint:SetSize(16, 16)
    planner.hint:SetPoint("LEFT", amount.IncrementButton, "RIGHT", 5, 0)
    planner.hint:SetNormalTexture("Interface\\FriendsFrame\\InformationIcon")
    planner.hint:SetScript("OnEnter", function(self)
        local recipe = form:GetRecipeInfo()
        local count = amount:GetValue()
        local _, details = addon.GetMaterialLines(recipe and recipe.recipeID, count)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(addon.GetText().scopes, 1, 0.85, 0.64, true)
        for _, line in ipairs(details or {}) do
            GameTooltip:AddLine(line, 1, 0.85, 0.64, true)
        end
        GameTooltip:Show()
    end)
    planner.hint:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- short confirmation on the button itself: no extra frame, nothing moves
    local confirmToken = 0
    local function confirmPlanned()
        confirmToken = confirmToken + 1
        local token = confirmToken
        planner.shopping:SetText(craftText("pcPlanned"))
        C_Timer.After(2, function()
            if token == confirmToken then planner.shopping:SetText(addon.GetText().addShopping) end
        end)
    end
    planner.shopping = button(planner, 100, "")
    planner.shopping:SetSize(100, addon.ui.theme.button.height)
    planner.shopping:SetPoint("RIGHT", planner, "RIGHT", 0, 0)
    planner.shopping:SetScript("OnClick", function()
        local recipe = form:GetRecipeInfo()
        local ok, added, open = addon.AddShoppingRecipe(ForeverCraftShopping, recipe and recipe.recipeID,
            amount:GetValue(), page.professionInfo)
        if not ok then
            print("ForeverCraft: " .. addon.GetText().nothingToAdd)
            return
        end
        craft.Log("Plan %s: +%d added, open %d", tostring(recipe.recipeID), added, open)
        -- No change of view: profession, recipe, list position, search and categories stay as they are. The
        -- list, the companion window and the rail follow the plan; the button confirms it for a moment.
        addon.RefreshPlanViews()
        confirmPlanned()
    end)
    planner.shopping:SetScript("OnEnter", function(self)
        local L = addon.GetText()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L.shoppingTip, 1, 0.85, 0.64, true)
        GameTooltip:AddLine(L.shoppingChoice, 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    planner.shopping:SetScript("OnLeave", function() GameTooltip:Hide() end)

    if root.ProfessionsOverviewTab and root.rightProfessionTabs then
        shoppingTab = CreateFrame("Frame", nil, root, "LargeSideTabButtonTemplate")
        addon.shoppingTab = shoppingTab
        shoppingTab.fillToInterior = true
        shoppingTab:SetFrameStrata("DIALOG")
        shoppingTab.Icon:SetTexture(shoppingIcon)
        setShoppingSelected(false)
        local click = CreateFrame("Button", nil, shoppingTab)
        click:SetAllPoints()
        click:SetScript("OnClick", function()
            addon.CloseDisenchant()
            addon.CloseBank()
            if shoppingWindow and shoppingWindow:IsShown() and shoppingDocked then
                shoppingWindow:Hide()
                queue()
            else
                showShopping(true)
                queue()
            end
        end)
        click:SetScript("OnEnter", function(self)
            local L = addon.GetText()
            addon.ui.navTooltip(self, L.shopping, L.navShoppingDesc or addon.strings.enUS.navShoppingDesc,
                nil, nil, addon.rail and addon.rail.status("shopping"))
        end)
        click:SetScript("OnLeave", function() GameTooltip:Hide() end)
        local function leaveShopping()
            if shoppingWindow and shoppingWindow:GetParent() == root then shoppingWindow:Hide() end
        end
        local bankTab = addon.AttachBank(root, function()
            leaveShopping()
            addon.CloseDisenchant()
            if addon.CloseProfessionGuide then addon.CloseProfessionGuide() end
        end, header)
        local auctionHouseTab = addon.AttachAuctionHouse and addon.AttachAuctionHouse(root)
        local financeTab = addon.AttachFinance(root, function()
            leaveShopping()
            addon.CloseDisenchant()
            if addon.CloseProfessionGuide then addon.CloseProfessionGuide() end
        end, header)
        -- the overview tab of the professions window gets its own mark (hammer and quill), distinct from the logo and
        -- from the guide book; only when the client's tab has an icon region to put it on
        local overviewIcon = root.ProfessionsOverviewTab and root.ProfessionsOverviewTab.Icon
        if overviewIcon and overviewIcon.SetTexture then
            overviewIcon:SetTexture(addon.ui.ICONS.overview)
            if overviewIcon.SetTexCoord then overviewIcon:SetTexCoord(0, 1, 0, 1) end
        end
        positionTab = function()
            -- Blizzard refreshes its tabs in combat too; moving them or changing the clamp
            -- area is protected then, so it is repeated after the fight.
            if InCombatLockdown() and root:IsProtected() then railPending = true; return end
            railPending = nil
            local last = addon.PositionDisenchantTab(root)
            addon.AnchorProfessionSideTab(shoppingTab, last)
            addon.AnchorProfessionSideTab(bankTab, shoppingTab)
            addon.AnchorProfessionSideTab(financeTab, bankTab)
            if auctionHouseTab then addon.AnchorProfessionSideTab(auctionHouseTab, financeTab) end
            -- One compact, coherent navigation rail for Blizzard's and ForeverCraft's tabs.
            -- Groups: overview and guides | the learned professions (as Blizzard shows them) | tools | bank, finance
            local professions = {}
            for _, professionTab in ipairs(root.rightProfessionTabs) do
                if professionTab:IsShown() then professions[#professions + 1] = professionTab end
            end
            -- the tab of a module that is switched off leaves the rail (and its window closes, Layout.lua)
            local function gated(tab, module)
                if not tab then return nil end
                if not addon.modules.enabled(module) then
                    if tab:IsShown() then hiddenByModule[tab] = true tab:Hide() end
                    return nil
                end
                if hiddenByModule[tab] then hiddenByModule[tab] = nil tab:Show() end
                return tab
            end
            local disenchantTab = gated(addon.disenchantTab, "disenchant")
            if disenchantTab and not disenchantTab:IsShown() then disenchantTab = nil end
            addon.ui.layoutRail(root, { { root.ProfessionsOverviewTab, gated(addon.guideTab, "guides") }, professions,
                { disenchantTab, gated(shoppingTab, "shopping") },
                { gated(bankTab, "bank"), gated(financeTab, "finance"), gated(auctionHouseTab, "auctionhouse") } })
        end
        addon.ModulesChanged = function() if positionTab then positionTab() end end
        if root.RefreshRightTabs then hooksecurefunc(root, "RefreshRightTabs", positionTab) end
        local function onNativeTabMouseUp(nativeTab, mouseButton)
            if mouseButton ~= "LeftButton" then return end
            if addon.CloseProfessionGuide then addon.CloseProfessionGuide() end
            addon.CloseDisenchant()
            addon.CloseBank()
            -- The active profession can be reused without a native tab change.
            if shoppingDocked and nativeTab:GetID() == root.selectedGamepadTabID then
                leaveShopping()
            end
        end
        root.ProfessionsOverviewTab:HookScript("OnMouseUp", onNativeTabMouseUp)
        for _, professionTab in ipairs(root.rightProfessionTabs) do
            professionTab:HookScript("OnMouseUp", onNativeTabMouseUp)
        end
        if root.RightTabSelected then
            local previousNativeTab = root.selectedGamepadTabID
            hooksecurefunc(root, "RightTabSelected", function(_, selectedTab)
                local selectedID = selectedTab:GetID()
                local changed = selectedID ~= previousNativeTab
                previousNativeTab = selectedID
                if changed then addon.CloseDisenchant(); addon.CloseBank() end
                if shoppingDocked and changed then
                    previousTab = nil
                    leaveShopping()
                end
            end)
        end
        root:HookScript("OnHide", leaveShopping)
        root:HookScript("OnHide", queue)
        addon.AttachDisenchant(root, function() leaveShopping(); addon.CloseBank() end, header)
        addon.AttachProfessionGuide(root, page, function()
            leaveShopping()
            addon.CloseDisenchant()
            addon.CloseBank()
        end, header)
        addon.AttachFishing(root, page)
        root:HookScript("OnShow", positionTab)
        positionTab()
        if addon.rail then
            addon.rail.refresh()
            root:HookScript("OnShow", addon.rail.refresh)
        end
        root:HookScript("OnHide", addon.CloseDisenchant)
    end

    -- "Planned crafts" at the right edge of the window: another view of the plan, only while the crafting page
    -- itself is what the window shows
    if addon.planCompanion then
        addon.planCompanion.Attach(root, {
            profession = craftEnv.activeProfession,
            selected = craftEnv.selectedRecipeID,
            blocked = function()
                return (shoppingWindow and shoppingWindow:IsShown() and shoppingDocked)
                    or (addon.IsGuideOpen and addon.IsGuideOpen()) or (addon.IsLedgerDocked and addon.IsLedgerDocked())
                    or (addon.IsDisenchantOpen and addon.IsDisenchantOpen()) or false
            end,
        })
    end

    -- The main logo (see ui.captureLogo in UIKit.lua): the client puts its overview mark or the open profession's icon
    -- into this window's portrait. The overview mark is remembered once; from then on every view of the window shows
    -- it, whichever module or profession was open before. Only the portrait texture is replaced (a secure post-hook,
    -- no protected frame or action is touched).
    local function professionIcons()
        local icons = {}
        if GetProfessions and GetProfessionInfo then
            for _, index in pairs({ GetProfessions() }) do
                local _, icon = GetProfessionInfo(index)
                if icon then icons[icon] = true end
            end
        end
        if C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillTexture then
            for id in pairs(addon.ui.PROFESSION_ART) do
                local icon = C_TradeSkillUI.GetTradeSkillTexture(id)
                if icon then icons[icon] = true end
            end
        end
        return icons
    end
    local function portraitChanged()
        if addon.ui.applyingLogo() then return end
        local portrait = root.PortraitContainer and root.PortraitContainer.portrait
        local book = root.BookPage
        if book and book:IsVisible() and book:GetAlpha() > 0 and portrait and portrait.GetTexture then
            addon.ui.captureLogo(portrait:GetTexture(), professionIcons())
        end
        addon.ui.applyLogo(root)
    end
    for _, method in ipairs({ "SetPortraitToAsset", "SetPortraitTextureRaw", "SetPortraitAtlasRaw" }) do
        if type(root[method]) == "function" then hooksecurefunc(root, method, portraitChanged) end
    end
    local function portraitSoon() C_Timer.After(0, portraitChanged) end
    root:HookScript("OnShow", portraitSoon)
    if root.BookPage then root.BookPage:HookScript("OnShow", portraitSoon) end
    page:HookScript("OnShow", portraitSoon)

    root:HookScript("OnShow", queueLayout)
    if root.BookPage then
        root.BookPage:HookScript("OnShow", queueLayout)
        root.BookPage:HookScript("OnHide", queueLayout)
    end
    addon.AddSettingsGear(root)
    if addon.nav then
        addon.nav.attach(root, function() return addon.GetTitleBarInset and addon.GetTitleBarInset() or 58 end,
            function(area, state)
                if area == "guide" or area == "disenchant" or area == "native" then return true end
                return area ~= "settings" and state.docked == true
            end, true)
        local function native() addon.nav.observe("native") end
        root:HookScript("OnShow", native)
        if root.BookPage then
            root.BookPage:HookScript("OnShow", native)
            root.BookPage:HookScript("OnHide", native)
        end
        page:HookScript("OnShow", native)
        native()
    end
    local function updateProfessionTitle()
        local text = root.TitleContainer and root.TitleContainer.TitleText
        if text and text:GetText() then text:SetText(addon.HeaderTitle(text:GetText())) end
    end
    if root.SetTitleFormatted then hooksecurefunc(root, "SetTitleFormatted", updateProfessionTitle) end
    if root.SetTitle then hooksecurefunc(root, "SetTitle", updateProfessionTitle) end
    root:HookScript("OnShow", updateProfessionTitle)
    updateProfessionTitle()
    root:HookScript("OnHide", function() if settings then settings:Hide() end end)
    page:HookScript("OnShow", queueLayout)
    page:HookScript("OnHide", function()
        lastRecipeID = nil
        addon.InvalidateRecipes()
        queueLayout()
    end)
    list:HookScript("OnShow", queueLayout)
    list:HookScript("OnHide", queueLayout)
    root:HookScript("OnSizeChanged", function(self, width)
        if not applyingLayout and width > 0 and (not appliedWidth or math.abs(width - appliedWidth) > 0.5) then
            updateLayout(true)
            queue()
        end
    end)
    -- Init restores the native reagent anchor. Reserve our space in the same
    -- call so the recipe pane never renders a frame at the native position.
    if form.Init then hooksecurefunc(form, "Init", refresh) end
    -- profession pictures: after the client has filled the recipe pane or the overview cards (next frame)
    if form.Init then hooksecurefunc(form, "Init", function() C_Timer.After(0, addon.PaintRecipeArt) end) end
    if type(form.Background) == "table" and form.Background.SetAtlas then
        hooksecurefunc(form.Background, "SetAtlas", function(_, atlas)
            if atlas and atlas:lower():find("^professions%-recipe%-background%-") then
                C_Timer.After(0, addon.PaintRecipeArt)
            end
        end)
    end
    if root.BookPage then
        root.BookPage:HookScript("OnShow", function() C_Timer.After(0, addon.PaintOverviewCards) end)
    end
    if form.UpdateAllSlots then hooksecurefunc(form, "UpdateAllSlots", queue) end
    -- the game sets its own description width again on every rewrite of the text
    if form.UpdateRecipeDescription then hooksecurefunc(form, "UpdateRecipeDescription", queue) end
    -- Native layout can briefly restore its original widths during a profession switch.
    -- Reapply ours before the next render rather than waiting for the queued refresh.
    if root.ApplyDesiredWidth then hooksecurefunc(root, "ApplyDesiredWidth", nativeLayoutChanged) end
    if root.SetTab then hooksecurefunc(root, "SetTab", nativeLayoutChanged) end
    if page.Refresh then hooksecurefunc(page, "Refresh", recipeLayoutChanged) end
    if page.SelectRecipe then hooksecurefunc(page, "SelectRecipe", recipeLayoutChanged) end
    if page.SelectRecipe and addon.planCompanion then
        -- the recipe marked in the companion window follows the shown recipe
        hooksecurefunc(page, "SelectRecipe", addon.planCompanion.Refresh)
    end
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("ProfessionsDebug.CraftingRecipeListRecipeClicked",
            function(_, _, _, _, info) if info then craft.PlayerChose(info.recipeID) end end, addon)
    end
    if page.CreateMultipleInputBox then page.CreateMultipleInputBox:HookScript("OnTextChanged", queue) end
    if addon.AttachGearUpgrades then addon.AttachGearUpgrades(root, page, list, form) end
    localize()
    queueLayout()
end

-- The parts of the professions window the layout report measures (LayoutDiag.lua).
function addon.ProfessionLayoutFrames()
    if not root then return end
    return { root = root, list = list, form = form, description = form.Description, planner = planner,
        skillScale = planner and planner.skillScale, reagents = form.Reagents, optional = form.OptionalReagents,
        create = page.CreateButton, rail = root.ForeverCraftRail }
end

local function pickupShoppingMacro()
    local L = addon.GetText()
    if InCombatLockdown() or GetCursorInfo() then
        print("ForeverCraft: " .. L.settingsMacroBusy)
        return
    end

    local body = "/fclist"
    local freeName
    local index, macroName
    for suffix = 1, 99 do
        local name = suffix == 1 and "ForeverCraft" or ("ForeverCraft %d"):format(suffix)
        local slot = GetMacroIndexByName(name)
        if slot == 0 then
            freeName = freeName or name
        elseif GetMacroBody(slot) == body then
            index, macroName = slot, name
            break
        end
    end
    if not index and freeName then
        local ok, slot = pcall(CreateMacro, freeName, shoppingIcon, body)
        if ok and type(slot) == "number" and slot > 0 then index, macroName = slot, freeName end
    end
    if not index then
        print("ForeverCraft: " .. L.settingsMacroFailed)
        return
    end
    if PickupMacro then pcall(PickupMacro, index) end
    if GetCursorInfo() == "macro" then
        settings:Hide()
    else
        print("ForeverCraft: " .. L.settingsMacroManual:format(macroName))
    end
end

-- Crafting log window: the whole log as selectable text, for bug reports.
local craftLogWindow
local function showCraftLog()
    if not craftLogWindow then
        local frame = CreateFrame("Frame", nil, UIParent, "PortraitFrameTemplate")
        craftLogWindow = frame
        frame:SetSize(600, 440)
        if addon.nav then addon.nav.brand(frame) end
        frame:SetPoint("CENTER")
        frame:SetFrameStrata("FULLSCREEN_DIALOG")
        addon.ui.brandPortrait(frame)
        frame:SetClampedToScreen(true)
        frame:SetMovable(true)
        frame:EnableMouse(true)
        frame:RegisterForDrag("LeftButton")
        addon.windows.attach("craftLog", frame)
        frame.hint = label(frame, "GameFontHighlightSmall", "")
        frame.hint:SetPoint("TOPLEFT", 64, -36)
        local inset = box(frame, 10, 10)
        inset:SetPoint("TOPLEFT", 12, -60)
        inset:SetPoint("BOTTOMRIGHT", -12, 44)
        local scroll = CreateFrame("ScrollFrame", nil, inset, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 8, -8)
        scroll:SetPoint("BOTTOMRIGHT", -28, 8)
        local text = CreateFrame("EditBox", nil, scroll)
        text:SetMultiLine(true)
        text:SetAutoFocus(false)
        text:SetFontObject("GameFontHighlightSmall")
        text:SetWidth(530)
        text:SetScript("OnEscapePressed", text.ClearFocus)
        -- Read-only: typing restores the log text.
        text:SetScript("OnTextChanged", function(self, user)
            if user and frame.content then self:SetText(frame.content) end
        end)
        scroll:SetScrollChild(text)
        scroll:HookScript("OnSizeChanged", function(_, width)
            if width and width > 0 then text:SetWidth(width) end
        end)
        frame.text = text
        frame.selectAll = button(frame, 150, "")
        frame.selectAll:SetPoint("BOTTOMLEFT", 12, 12)
        frame.selectAll:SetScript("OnClick", function()
            text:SetFocus()
            text:HighlightText()
        end)
        frame.close = button(frame, 106, "")
        frame.close:SetPoint("BOTTOMRIGHT", -12, 12)
        frame.close:SetScript("OnClick", function() frame:Hide() end)
    end
    local frame = craftLogWindow
    local L = addon.GetText()
    local state, why = craft.GetState()
    local lines = {
        ("ForeverCraft %s · %s · %s"):format(version, GetLocale(), date("%Y-%m-%d %H:%M:%S")),
        ("State %s%s"):format(state, why and (" (" .. why .. ")") or ""),
        "",
    }
    local log = craft.GetLog()
    if #log == 0 then lines[#lines + 1] = craftText("craftLogEmpty") end
    for _, line in ipairs(log) do lines[#lines + 1] = line end
    frame.content = table.concat(lines, "\n")
    frame:SetTitle(addon.HeaderTitle(craftText("craftLogTitle")))
    frame.hint:SetText(craftText("craftLogCopyHint"))
    frame.selectAll:SetText(craftText("craftLogSelectAll"))
    frame.close:SetText(L.done)
    frame.text:SetText(frame.content)
    frame:Show()
end

-- Pages are grouped into categories (left column of the settings window); the order inside a category is the order
-- here. Every option keeps the key it always had in ForeverCraftDB, so saved settings carry over unchanged.
local settingCategories = {
    { id = "ui", title = "catUI" }, { id = "windows", title = "catWindows" }, { id = "modules", title = "catModules" },
    { id = "tooltips", title = "catTooltips" }, { id = "craft", title = "catCraft" },
    { id = "prices", title = "catPrices" },
    { id = "bank", title = "catBank" }, { id = "data", title = "catData" }, { id = "help", title = "catHelp" },
}

local settingPages = {
    { title = "general", cat = "ui", groups = {
        { title = "window", options = {
            { key = "wide", label = "widescreen" },
            { key = "showSkillScale", label = "settingsSkillScale" },
            { key = "showDisenchant", label = "settingsDisenchant" },
        }},
        { title = "language", language = true, scope = "account" },
    }},
    { title = "settingsWindows", cat = "windows", groups = {
        { title = "settingsWindowsGroup", detail = "settingsWindowsDetail", custom = "windows" },
    }},
    { title = "settingsModules", cat = "modules", groups = {
        { title = "settingsModulesGroup", detail = "settingsModulesDetail", custom = "modules" },
    }},
    { title = "settingsTooltips", cat = "tooltips", groups = {
        { title = "settingsTooltipsGroup", detail = "settingsTooltipsDetail", custom = "tooltips" },
        { title = "settingsEconomyDetail", detail = "settingsEconomyDetailHint", economyModifier = true, options = {
            { key = "economyDetailAlways", label = "settingsEconomyAlways", defaultOff = true },
        }},
    }},
    { title = "gearSettings", cat = "ui", groups = {
        { title = "gearSettingsGroup", detail = "gearSettingsDetail", gearProfile = true, scope = "character",
        options = {
            { key = "gearArrows", label = "gearOptArrows" },
        }},
    }},
    { title = "sideShopping", cat = "ui", groups = {
        { title = "settingsAutoOpen", detail = "scopes", options = {
            { key = "merchantList", label = "settingsMerchant" },
            { key = "auctionList", label = "settingsAuction" },
        }},
        { title = "settingsActionBar", macro = true },
    }},
    { title = "settingsFishing", cat = "craft", groups = {
        { title = "settingsFishingBinding", fishingBinding = true },
        { title = "settingsFishingLog", options = {
            { key = "fishingAutoOpen", label = "settingsFishingAutoOpen" },
            { key = "fishingShowValue", label = "settingsFishingShowValue" },
        }},
        { title = "settingsFishingAudio", detail = "settingsFishingAudioDetail", audioLevel = true, options = {
            { key = "fishingSoundBackground", label = "settingsFishingSoundBackground", defaultOff = true },
        }},
    }},
    { title = "settingsMarket", cat = "prices", groups = {
        { title = "settingsPriceSources", options = {
            { key = "showMarketPrices", label = "settingsPrices" },
        }},
        { title = "settingsPriceOrder", priceChain = true, scope = "account", detail = "settingsPriceOrderDetail" },
    }},
    { title = "settingsEconomy", cat = "prices", groups = {
        -- the lines of the item tooltip are chosen on the Tooltips page (TooltipConfig.lua)
        { title = "settingsEconomyGeneral", options = {
            { key = "economyLogDisenchant", label = "settingsEconomyLogToggle" },
        }},
    }},
    { title = "settingsBank", cat = "bank", groups = {
        { title = "settingsBankTracking", detail = "settingsBankDetail", bankActions = true, options = {
            { key = "bankTracking", label = "settingsBankCapture" },
            { key = "inventoryTracking", label = "settingsInventoryCapture" },
            { key = "shoppingCrossCharacter", label = "settingsShoppingStock" },
        }},
    }},
    { title = "settingsFinance", cat = "bank", groups = {
        { title = "settingsFinanceTracking", detail = "settingsFinanceDetail", financeActions = true, options = {
            { key = "financeTracking", label = "settingsFinanceEnable" },
            { key = "financeSeparateTransfers", label = "settingsFinanceTransfers" },
            { key = "financeSnapshots", label = "settingsFinanceSnapshots" },
            { key = "financeIncludeEquipment", label = "settingsFinanceEquipment", defaultOff = true },
        }},
    }},
    { title = "settingsOffers", cat = "craft", groups = {
        { title = "settingsOffersMessage", offerMessage = true, options = {
            { key = "offerShowSkill", label = "opt_showSkill" },
            { key = "offerShowMax", label = "opt_showMax" },
            { key = "offerProfessionLinks", label = "opt_professionLinks", defaultOff = true },
            { key = "offerRecipeLinks", label = "opt_recipeLinks" },
            { key = "offerHighlightRecipes", label = "opt_highlightRecipes" },
            { key = "offerShowConditions", label = "opt_showConditions" },
            { key = "offerAskWhisper", label = "opt_askWhisper" },
        }},
        { title = "settingsOffersPosting", detail = "settingsOffersDetail", offerPosting = true, options = {
            { key = "offerQuickPost", label = "settingsOfferQuick", defaultOff = true },
            { key = "offerPreviewShow", label = "settingsOfferPreview" },
            { key = "offerConfirmSend", label = "settingsOfferConfirm" },
        }},
    }},
    { title = "settingsDiagnostics", cat = "data", groups = {
        { title = "craftDiagnostics", detail = "craftDiagnosticsDetail", craftDiagnostics = true, options = {
            { key = "craftDebug", label = "craftDebugOption", defaultOff = true },
        }},
    }},
    { title = "settingsHelp", cat = "help", groups = {
        { title = "introTitle", detail = "introDetail", introStart = true },
        { title = "about", about = true },
        { title = "changelogTitle", changelog = true },
    }},
}

-- one icon per page for the category list (stock icons of the game)
-- categories that belong to a ForeverCraft module carry that module's icon (ui.ICONS); the others a game icon
local MODULE_ICONS = addon.ui.ICONS
local settingIcons = {
    general = MODULE_ICONS.settings, gearSettings = "Interface/Icons/INV_Chest_Plate16",
    sideShopping = MODULE_ICONS.shopping, settingsFishing = "Interface/Icons/Trade_Fishing",
    settingsWindows = MODULE_ICONS.miniGuide, settingsModules = MODULE_ICONS.settings,
    settingsTooltips = "Interface/Icons/INV_Misc_Note_01",
    settingsMarket = MODULE_ICONS.auctionHouse, settingsEconomy = "Interface/Icons/INV_Misc_Note_01",
    settingsBank = MODULE_ICONS.bank, settingsFinance = MODULE_ICONS.finance,
    settingsOffers = MODULE_ICONS.offers, settingsDiagnostics = "Interface/Icons/INV_Misc_Wrench_01",
    settingsHelp = "Interface/Icons/INV_Misc_Book_09",
}

local function applySetting(key)
    if key == "fishingAutoOpen" or key == "fishingShowValue" then
        addon.RefreshFishingLog()
    elseif key == "fishingSoundBackground" then
        addon.RefreshFishingAudio()
    elseif key == "wide" then
        queueLayout()
    elseif key == "showSkillScale" then
        queue()
    elseif key == "gearArrows" or key == "gearTooltip" then
        addon.gearUI.Refresh()
    elseif key == "craftDebug" then
        if ForeverCraftDB.craftDebug then craft.Log("Crafting log enabled · ForeverCraft %s", version) end
    elseif key == "showDisenchant" then
        if ForeverCraftDB.showDisenchant == false then addon.CloseDisenchant() end
        if positionTab then positionTab() end
    elseif key:sub(1, 5) == "offer" then
        if addon.offerUI.window and addon.offerUI.window:IsShown() then addon.offerUI.refreshAll() end
    elseif key == "merchantList" or key == "auctionList" then
        local kind = key == "merchantList" and "merchant" or "auction"
        if ForeverCraftDB[key] == false then
            addon.CloseSideShopping(kind)
        elseif addon.OpenSideShopping(kind) then
            refreshShopping()
        end
    else
        refreshShopping()
    end
end

-- every page is a flow of sections and rows whose heights come from their real text; this lays the page out for the
-- current width of the scrolling area and returns its height
local function relayoutPage(view)
    local ui = addon.ui
    local side = ui.theme.layout.outer - 8
    local width = math.max(240, (settings.ui.child:GetWidth() or 400) - 2 * side)
    view.panel:SetWidth(width)
    view.height = view.flow:Layout(width) + ui.theme.layout.outer
    view.panel:SetHeight(view.height)
    return view.height
end

addon.ApplySetting = applySetting

-- the pages live in one scrolling area: only the chosen one is shown and the scroll child takes its height
local function selectSettingsPage(index)
    if addon.nav then addon.nav.observe("settings") end
    settings.selected = index
    for pageIndex, view in ipairs(settings.pages) do view.panel:SetShown(pageIndex == index) end
    local view = settings.pages[index]
    settings.ui.child:SetHeight(relayoutPage(view) + 8)
    if settings.placeMotif then settings.placeMotif(view) end
end

local function goSettingsPage(index, target)
    if settings.ui then settings.ui.go(index, target) else selectSettingsPage(index) end
end

local function settingsText(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end

-- search entries: every option and every group, in the player's language
local function settingsEntries()
    local hits = {}
    for _, entry in ipairs(settings.options) do
        local option = entry.option
        local pageTitle = settingsText(settingPages[entry.page].title)
        hits[#hits + 1] = { label = settingsText(option.label), desc = settingsText(entry.group.title),
            page = entry.page, pageTitle = pageTitle, target = entry.control }
    end
    for _, entry in ipairs(settings.rowEntries or {}) do
        local rowText = entry.row.label:GetText()
        if rowText and rowText ~= "" then
            hits[#hits + 1] = { label = rowText, desc = settingsText(entry.group.title), page = entry.page,
                pageTitle = settingsText(settingPages[entry.page].title), target = entry.row }
        end
    end
    for pageIndex, view in ipairs(settings.pages) do
        for groupIndex, group in ipairs(settingPages[pageIndex].groups) do
            local card = view.groups[groupIndex].card
            if card then
                hits[#hits + 1] = { label = settingsText(group.title),
                    desc = group.detail and settingsText(group.detail) or "", page = pageIndex,
                    pageTitle = settingsText(settingPages[pageIndex].title), target = card, keywords = group.keywords }
            end
        end
    end
    return hits
end

-- "Defaults" works on the page that is open and says first which settings it would change
local function currentDefault(option)
    return not option.defaultOff
end

StaticPopupDialogs["FOREVERCRAFT_SETTINGS_DEFAULTS"] = {
    text = "%s", button1 = ACCEPT, button2 = CANCEL, timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function(_, data) if data and data.apply then data.apply() end end,
}

local function settingsDefaults()
    local openPage = settings.selected or 1
    local changes, names = {}, {}
    for _, entry in ipairs(settings.options) do
        if entry.page == openPage then
            local value = ForeverCraftDB[entry.option.key]
            if value == nil then value = currentDefault(entry.option) end
            if value ~= currentDefault(entry.option) then
                changes[#changes + 1] = entry.option
                names[#names + 1] = "· " .. settingsText(entry.option.label)
            end
        end
    end
    local prices = addon.prices
    local resetPrices = false
    for _, group in ipairs(settingPages[openPage].groups) do
        if group.priceChain and (ForeverCraftDB.priceOrder or ForeverCraftDB.priceOff or ForeverCraftDB.tsmPrice) then
            resetPrices = true
            names[#names + 1] = "· " .. settingsText("settingsPriceOrder")
        end
    end
    if #names == 0 then
        print("ForeverCraft: " .. settingsText("setDefaultsNothing"))
        return
    end
    StaticPopup_Show("FOREVERCRAFT_SETTINGS_DEFAULTS", settingsText("setDefaultsTitle") .. "\n\n"
        .. table.concat(names, "\n"), nil, { apply = function()
        for _, option in ipairs(changes) do
            ForeverCraftDB[option.key] = nil
            applySetting(option.key)
        end
        if resetPrices and prices then
            ForeverCraftDB.priceOrder, ForeverCraftDB.priceOff, ForeverCraftDB.tsmPrice = nil, nil, nil
            prices.invalidate()
            refreshShopping()
        end
        showSettings(settings.first)
    end })
end

local function buildSettings()
    settings = CreateFrame("Frame", nil, UIParent, "PortraitFrameTemplate")
    settings:Hide()
    addon.AddSettingsGear(settings)
    -- the design size; a screen too small for it shows the window smaller (Layout.lua), a larger one gives it back
    settings:SetSize(900, 620)
    settings:SetPoint("CENTER")
    -- Above every other ForeverCraft window, as one piece: windows of the same strata and level are drawn
    -- child by child, so the rows and buttons of the side shopping list (DIALOG) showed through the settings.
    settings:SetFrameStrata("FULLSCREEN_DIALOG")
    settings:SetFrameLevel(500)
    local backing = settings:CreateTexture(nil, "BACKGROUND", nil, -8)
    backing:SetPoint("TOPLEFT", 4, -22)
    backing:SetPoint("BOTTOMRIGHT", -4, 4)
    backing:SetColorTexture(24 / 255, 20 / 255, 17 / 255, 1)
    addon.ui.brandPortrait(settings)
    settings:SetClampedToScreen(true)
    settings:SetMovable(true)
    settings:EnableMouse(true)
    settings:RegisterForDrag("LeftButton")
    addon.windows.attach("settings", settings)
    settings:HookScript("OnShow", function()
        GameTooltip:Hide()
        addon.SetFishingSettingsOpen(true)
    end)
    if addon.nav then addon.nav.attach(settings, nil, function(area) return area == "settings" end) end
    settings:HookScript("OnShow", function()
        if addon.nav then addon.nav.observe("settings") end
    end)
    settings:HookScript("OnHide", function()
        if addon.nav then addon.nav.observe("settings") end
        ForeverCraftDB.setup = true
        addon.SetFishingSettingsOpen(false)
    end)

    settings.pages = {}
    settings.options = {}
    settings.rowEntries = {}
    settings.ui = addon.settingsUI.create(settings, {
        categories = settingCategories, pages = settingPages, version = version, text = settingsText,
        select = selectSettingsPage, entries = settingsEntries, defaults = settingsDefaults,
        hidePages = function()
            for _, view in ipairs(settings.pages) do view.panel:Hide() end
            if settings.motif then settings.motif:Hide() end
        end,
        restore = function() settings.ui.go(settings.selected or 1) end,
        icons = settingIcons,
        resized = function()
            local open = settings.selected and settings.pages[settings.selected]
            if open and settings:IsShown() then
                settings.ui.child:SetHeight(relayoutPage(open) + 8)
                if settings.placeMotif then settings.placeMotif(open) end
            end
        end,
    })
    -- a small gear motif (Art/FC_BG_Settings.tga), bottom right of the content area, only below the end of a short
    -- page: a form that needs the room is never drawn over
    settings.motif = addon.ui.background(settings.ui.content, "settings", { manual = true })
    function settings.placeMotif(view)
        if not settings.motif then return end
        local area = settings.ui.content
        local height = area:GetHeight() or 0
        settings.motif.Layout(area:GetWidth(), height, { free = height - 8 - (view.height or height) - 8 })
    end
    local F, ui = addon.form, addon.ui
    local layout = ui.theme.layout
    local function rt(key)
        local L = addon.GetText()
        return L[key] or addon.strings.enUS[key] or key
    end
    -- "Period: last 30 days" -> "last 30 days": a dropdown shows the value, the label stands on the left
    local function valueOf(text)
        text = text or ""
        local at, width = text:find(":", 1, true), 1
        local wide = text:find("\239\188\154", 1, true)
        if wide and (not at or wide < at) then at, width = wide, 3 end
        if not at then return text end
        return (text:sub(at + width):gsub("^%s+", ""))
    end
    settings.valueOf = valueOf
    local langOrder = { "auto", "deDE", "enUS", "frFR", "esES", "esMX", "ptBR", "ruRU", "koKR", "zhTW" }

    for index, pageData in ipairs(settingPages) do
        local view = { groups = {}, refresh = {} }
        settings.pages[index] = view
        local panel = CreateFrame("Frame", nil, settings.ui.child)
        view.panel = panel
        panel:SetPoint("TOPLEFT", settings.ui.child, "TOPLEFT", layout.outer - 8, -4)
        panel:Hide()
        local flow = F.flow(panel)
        view.flow = flow
        local head = F.note(panel, "GameFontNormalLarge", 1, 0.82, 0)
        head.text:SetWordWrap(false)
        view.title = head.text
        flow:Add(head, 0)
        -- what the page is for
        local intro = F.note(panel, "GameFontHighlightSmall", 0.80, 0.72, 0.59)
        view.desc = intro.text
        flow:Add(intro, 4)

        local function tipOf(id, scope, labelKey)
            return function()
                local scopeName = settingsText("setScope_" .. (scope or "account"))
                return rt(labelKey or ("row_" .. id)), rt("tip_" .. id), {
                    { rt("tipScope"):format(scopeName) }, { rt("tipImmediate"), 0.55, 0.85, 0.45 } }
            end
        end
        local currentGroup
        local function add(row, gap, update)
            flow:Add(row, gap or 0)
            -- every labelled row can be found by the search
            if currentGroup and row.label then
                settings.rowEntries[#settings.rowEntries + 1] = { row = row, page = index, group = currentGroup }
            end
            if update then view.refresh[#view.refresh + 1] = update end
            return row
        end
        local function dropdown(id, opts)
            local row = F.dropdownRow(panel, { width = opts.width or 240, options = opts.options,
                isSelected = opts.isSelected, select = function(value) opts.select(value); refreshSettings() end })
            row:SetTip(tipOf(id, opts.scope, opts.labelKey))
            return add(row, 0, function()
                row:SetLabel(rt(opts.labelKey or ("row_" .. id)))
                row.menu.Sync()
                if opts.available then
                    local ok, reason = opts.available()
                    row:SetUnavailable(not ok and reason or nil)
                end
            end)
        end
        local function actions(id, buttons, opts)
            local row = F.buttonRow(panel, buttons, opts)
            row:SetTip(tipOf(id, opts and opts.scope, opts and opts.labelKey))
            return row
        end

        for groupIndex, group in ipairs(pageData.groups) do
            currentGroup = group
            local section = F.section(panel)
            add(section, groupIndex == 1 and layout.groupGap or layout.groupGap)
            local widgets = { title = section.title, card = section, section = section }
            view.groups[groupIndex] = widgets
            if group.scope then
                section.scopeKey = group.scope
                settings.badges = settings.badges or {}
                settings.badges[#settings.badges + 1] = section
            end
            if group.detail and not group.audioLevel then
                widgets.detail = F.note(panel, "GameFontHighlightSmall", 0.80, 0.72, 0.59)
                flow:Add(widgets.detail, 8)
            end

            for _, option in ipairs(group.options or {}) do
                local row = F.checkRow(panel)
                row.check:SetScript("OnClick", function(self)
                    ForeverCraftDB[option.key] = self:GetChecked() and true or false
                    applySetting(option.key)
                end)
                -- every setting explains itself: what it changes, who it applies to, when it takes effect
                row:SetTip(function()
                    local L, fallback = addon.GetText(), addon.strings.enUS
                    local extra = { { (L.tipScope or fallback.tipScope):format(
                        settingsText("setScope_" .. (option.scope or "account"))) } }
                    if option.defaultOff then extra[#extra + 1] = { L.tipDefaultOff or fallback.tipDefaultOff } end
                    extra[#extra + 1] = { L.tipImmediate or fallback.tipImmediate, 0.55, 0.85, 0.45 }
                    return row.label:GetText() or "", L["tip_" .. option.key] or fallback["tip_" .. option.key], extra
                end)
                flow:Add(row, 0)
                settings.options[#settings.options + 1] = { control = row, option = option, page = index,
                    group = group }
            end

            if group.custom then
                addon.layoutSettings.build(group.custom, { F = F, ui = ui, panel = panel, add = add,
                    refresh = function() refreshSettings() end })
            end
            if group.language then
                dropdown("language", { labelKey = "language", options = function()
                    local entries = {}
                    for _, code in ipairs(langOrder) do
                        entries[#entries + 1] = { code,
                            code == "auto" and rt("automatic") or addon.languageNames[code] }
                    end
                    return entries
                end, isSelected = function(value) return (ForeverCraftDB.language or "auto") == value end,
                select = function(value)
                    ForeverCraftDB.language = value
                    localize()
                end })
            end
            if group.macro then
                local macro = ui.button(panel, { kind = "secondary" })
                macro:SetScript("OnClick", pickupShoppingMacro)
                settings.macro = macro
                local row = actions("macro", { macro })
                add(row, 0, function() row:SetLabel(rt("row_macro")); macro:SetText(rt("settingsMacroCreate")) end)
            end
            if group.audioLevel then
                local row = F.sliderRow(panel, { min = 1, max = 5, step = 1, width = 260,
                    format = function(value) return ("%d %%"):format(addon.GetFishingAudioReductionFor(value) or 0) end,
                    get = addon.GetFishingAudioLevel,
                    set = function(value)
                        ForeverCraftDB.fishingAudioLevel = value
                        addon.RefreshFishingAudio()
                    end })
                row:SetTip(tipOf("audioLevel"))
                settings.fishingAudioLevel = row
                add(row, 0, function()
                    row:SetLabel(rt("row_audioLevel"))
                    row:SetHint(group.detail and rt(group.detail) or "")
                    row.slider.Sync()
                end)
            end
            if group.fishingBinding then
                local row = addon.BuildFishingBindingSettings(panel)
                add(row, 0, function() row.Refresh() end)
            end
            if group.priceChain then
                local prices = addon.prices
                settings.priceRows = {}
                for slot = 1, #prices.SOURCES do
                    local holder = CreateFrame("Frame", nil, panel)
                    holder:SetSize(26 + layout.gap + 26, 26)
                    local check = CreateFrame("CheckButton", nil, holder, "UICheckButtonTemplate")
                    check:SetSize(26, 26)
                    check:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
                    local up = ui.button(holder, { kind = "secondary", icon = "Interface/Buttons/Arrow-Up-Up",
                        width = 26 })
                    up:SetPoint("RIGHT", check, "LEFT", -layout.gap, 0)
                    local row = F.row(panel, { control = holder })
                    row.controlWidth, row.controlHeight = 26 + layout.gap + 26, 26
                    row.check, row.up = check, up
                    check:SetScript("OnClick", function()
                        local source = prices.order()[slot]
                        prices.setEnabled(source, not prices.enabled(source))
                        refreshSettings()
                    end)
                    up:SetScript("OnClick", function()
                        local order = prices.order()
                        if slot > 1 then
                            order[slot], order[slot - 1] = order[slot - 1], order[slot]
                            prices.setOrder(order)
                            refreshSettings()
                        end
                    end)
                    row:SetTip(function()
                        local source = prices.order()[slot]
                        return addon.PriceSourceLabel(source), rt("tip_priceSource"), {
                            { rt("tipScope"):format(settingsText("setScope_account")) } }
                    end)
                    up:SetTooltip(rt("tip_priceMoveUp"))
                    settings.priceRows[slot] = row
                    add(row, 0, function()
                        local source = prices.order()[slot]
                        local state = not prices.available(source) and rt("settingsPriceMissing")
                            or prices.enabled(source) and rt("settingsPriceOn") or rt("settingsPriceOff")
                        row:SetLabel(("%d. %s"):format(slot, addon.PriceSourceLabel(source)))
                        row:SetHint(state)
                        check:SetChecked(prices.enabled(source) and prices.available(source))
                        check:SetEnabled(prices.available(source) and true or false)
                        row.reason = not prices.available(source) and rt("reasonSourceMissing") or nil
                        up:SetEnabled(slot > 1)
                        up:SetDisabledReason(slot == 1 and rt("reasonTopSource") or nil)
                        up:SetTooltip(rt("tip_priceMoveUp"))
                    end)
                end
                settings.tsmValue = dropdown("tsm", { width = 280, options = function()
                    local entries = {}
                    for _, value in ipairs(prices.TSM_PRESETS) do entries[#entries + 1] = { value, value } end
                    return entries
                end, isSelected = function(value) return prices.tsmExpression() == value end,
                select = function(value)
                    ForeverCraftDB.tsmPrice = value
                    prices.invalidate()
                end, available = function()
                    return prices.tsmAvailable(), rt("reasonNoTsm")
                end })
            end
            if group.economyModifier then
                dropdown("economyModifier", { options = function()
                    return { { "shift", rt("keyShift") }, { "ctrl", rt("keyCtrl") }, { "alt", rt("keyAlt") } }
                end, isSelected = function(value) return (ForeverCraftDB.economyModifierKey or "shift") == value end,
                select = function(value) ForeverCraftDB.economyModifierKey = value end })
            end
            if group.financeActions then
                local ledger = addon.ledger
                dropdown("financePeriod", { options = function()
                    local entries = {}
                    for _, id in ipairs(ledger.financePeriods) do
                        entries[#entries + 1] = { id, valueOf(rt("financePeriod_" .. id)) }
                    end
                    return entries
                end, isSelected = function(value) return (ForeverCraftDB.financeDefaultPeriod or "30d") == value end,
                select = function(value) ForeverCraftDB.financeDefaultPeriod = value end })
                dropdown("financeMethod", { options = function()
                    local entries = {}
                    for _, id in ipairs(addon.finance.methods) do
                        entries[#entries + 1] = { id, valueOf(rt("financeMethod_" .. id)) }
                    end
                    return entries
                end, isSelected = function(value) return (ForeverCraftDB.financeDefaultMethod or "best") == value end,
                select = function(value) ForeverCraftDB.financeDefaultMethod = value end })
                dropdown("financeRetention", { options = function()
                    local entries = {}
                    for _, days in ipairs(ledger.financeRetentions) do
                        entries[#entries + 1] = { days, days == 0 and valueOf(rt("settingsFinanceKeepAll"))
                            or valueOf(rt("settingsFinanceKeepDays"):format(days)) }
                    end
                    return entries
                end, isSelected = function(value) return (ForeverCraftDB.financeRetention or 90) == value end,
                select = function(value) ForeverCraftDB.financeRetention = value end })
                local reset = ui.button(panel, { kind = "critical" })
                reset:SetScript("OnClick", function() ledger.confirmFinanceReset(ledger.ALL) end)
                settings.financeReset = reset
                local row = actions("financeReset", { reset })
                add(row, 0, function()
                    row:SetLabel(rt("row_financeReset"))
                    row:SetHint(rt("criticalMark"))
                    reset:SetText(rt("settingsFinanceReset"))
                end)
            end
            if group.bankActions then
                local open = ui.button(panel, { kind = "secondary" })
                open:SetScript("OnClick", function() addon.ledger.show("bank") end)
                settings.bankOpen = open
                local openRow = actions("bankOpen", { open })
                add(openRow, 0, function()
                    openRow:SetLabel(rt("row_bankOpen"))
                    open:SetText(rt("settingsBankOpen"))
                end)
                local reset = ui.button(panel, { kind = "critical" })
                reset:SetScript("OnClick", function() addon.ledger.confirmReset() end)
                settings.bankReset = reset
                local resetRow = actions("bankReset", { reset })
                add(resetRow, 0, function()
                    resetRow:SetLabel(rt("row_bankReset"))
                    resetRow:SetHint(rt("criticalMark"))
                    reset:SetText(rt("settingsBankReset"))
                end)
            end
            if group.bankActions and addon.deliveries then
                local clean = ui.button(panel, { kind = "secondary" })
                local forget = ui.button(panel, { kind = "secondary" })
                clean:SetScript("OnClick", function()
                    local materials, pieces = addon.deliveries.cleanStale()
                    print("ForeverCraft: " .. rt("dlCleanDone"):format(materials, pieces))
                end)
                forget:SetScript("OnClick", function()
                    local materials, pieces = addon.deliveries.reset()
                    print("ForeverCraft: " .. (materials > 0 and rt("dlResetDone"):format(materials, pieces)
                        or rt("dlResetNothing")))
                end)
                local row = actions("deliveries", { clean, forget })
                add(row, 0, function()
                    row:SetLabel(rt("row_deliveries"))
                    clean:SetText(rt("dlButtonClean"))
                    forget:SetText(rt("dlButtonReset"))
                    if clean.SetTooltip then
                        clean:SetTooltip(rt("dlButtonClean"), rt("dlTipClean"))
                        forget:SetTooltip(rt("dlButtonReset"), rt("dlTipReset"))
                    end
                end)
            end
            if group.craftDiagnostics then
                local export = ui.button(panel, { kind = "secondary" })
                export:SetScript("OnClick", showCraftLog)
                local clear = ui.button(panel, { kind = "secondary" })
                clear:SetScript("OnClick", function()
                    craft.ClearLog()
                    if craftLogWindow and craftLogWindow:IsShown() then showCraftLog() end
                end)
                settings.craftLogExport, settings.craftLogClear = export, clear
                local row = actions("craftLog", { export, clear })
                add(row, 0, function()
                    row:SetLabel(rt("row_craftLog"))
                    export:SetText(craftText("craftLogExport"))
                    clear:SetText(craftText("craftLogClear"))
                end)
            end
            if group.gearProfile then
                for _, row in ipairs(addon.gearUI.BuildSettings(panel)) do flow:Add(row, 0) end
                view.refresh[#view.refresh + 1] = function() addon.gearUI.UpdateSettings() end
            end
            if group.offerMessage or group.offerPosting then
                local offers, offerUI = addon.offers, addon.offerUI
                if group.offerMessage then
                    dropdown("offerCondition", { options = function()
                        local entries = {}
                        for _, id in ipairs(offers.conditions) do entries[#entries + 1] = { id, rt("cond_" .. id) } end
                        return entries
                    end, isSelected = function(value) return (ForeverCraftDB.offerCondition or "matsTip") == value end,
                    select = function(value) ForeverCraftDB.offerCondition = value end })
                    dropdown("offerTemplate", { options = function()
                        local entries = {}
                        for _, id in ipairs(offers.templates) do
                            entries[#entries + 1] = { id, rt("template_" .. id) }
                        end
                        return entries
                    end, isSelected = function(value) return (ForeverCraftDB.offerTemplate or "casual") == value end,
                    select = function(value) ForeverCraftDB.offerTemplate = value end })
                    dropdown("offerLanguage", { options = function()
                        local entries = {}
                        for _, code in ipairs(offers.languages) do
                            entries[#entries + 1] = { code,
                                code == "auto" and rt("offerLanguageAuto") or addon.languageNames[code] or code }
                        end
                        return entries
                    end, isSelected = function(value) return (ForeverCraftDB.offerLanguage or "auto") == value end,
                    select = function(value) ForeverCraftDB.offerLanguage = value end })
                else
                    dropdown("offerCooldown", { width = 160, options = function()
                        local entries = {}
                        for _, seconds in ipairs(offers.cooldowns) do
                            entries[#entries + 1] = { seconds, valueOf(rt("settingsOfferCooldown"):format(seconds)) }
                        end
                        return entries
                    end, isSelected = function(value) return (ForeverCraftDB.offerCooldown or 120) == value end,
                    select = function(value) ForeverCraftDB.offerCooldown = value end })
                    dropdown("offerChannel", { width = 200, options = function()
                        local entries = {}
                        for _, id in ipairs({ "trade", "guild", "general" }) do
                            entries[#entries + 1] = { id, rt("channel_" .. id) }
                        end
                        return entries
                    end, isSelected = function(value) return (ForeverCraftDB.offerChannel or "trade") == value end,
                    select = function(value) ForeverCraftDB.offerChannel = value end })
                    local open = ui.button(panel, { kind = "secondary" })
                    open:SetScript("OnClick", function() settings:Hide(); offerUI.open() end)
                    local templates = ui.button(panel, { kind = "secondary" })
                    templates:SetScript("OnClick", function()
                        settings:Hide(); offerUI.open(); offerUI.showTemplates()
                    end)
                    local row = actions("offerWindow", { open, templates })
                    add(row, 0, function()
                        row:SetLabel(rt("row_offerWindow"))
                        open:SetText(rt("settingsOfferOpen"))
                        templates:SetText(rt("settingsOfferTemplates"))
                    end)
                end
            end
            if group.introStart then
                local start = ui.button(panel, { kind = "primary", icon = "Interface/Icons/INV_Misc_Book_09",
                    minWidth = 160 })
                start:SetScript("OnClick", function()
                    settings:Hide()
                    if addon.intro then addon.intro.open(true) end
                end)
                settings.introStart = start
                local row = actions("introStart", { start }, { stack = true, labelKey = "introRestart" })
                add(row, 4, function()
                    start:SetText(rt("introRestart"))
                    start:SetTooltip(rt("introRestart"), rt("tip_introStart"))
                end)
            end
            if group.about then
                local block = CreateFrame("Frame", nil, panel)
                block.logo = block:CreateTexture(nil, "ARTWORK")
                block.logo:SetSize(64, 64)
                block.logo:SetTexture(ui.logo())
                block.logo:SetShown(ui.logo() ~= nil)
                block.logo:SetPoint("TOPLEFT", 4, -8)
                block.name = F.fontString(block, "GameFontNormalLarge")
                block.name:SetText("ForeverCraft")
                block.developer = F.fontString(block, "GameFontHighlight")
                block.version = F.fontString(block, "GameFontHighlight")
                block.description = F.fontString(block, "GameFontHighlightSmall", 0.80, 0.72, 0.59)
                block.linkLabel = F.fontString(block, "GameFontNormalSmall")
                block.link = ui.button(block, { kind = "secondary", icon = "Interface/Icons/INV_Misc_Note_01" })
                block.link:SetText("CurseForge")
                block.url = CreateFrame("EditBox", nil, block, "InputBoxTemplate")
                block.url:SetHeight(22)
                block.url:SetAutoFocus(false)
                block.url:SetText(curseForgeProfile)
                block.url:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
                block.url:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
                block.url:SetScript("OnEditFocusLost", function(self) self:SetText(curseForgeProfile) end)
                block.url:EnableMouse(true)
                block.link:SetScript("OnClick", function()
                    if C_Browser and C_Browser.OpenURL then
                        local ok, result = pcall(C_Browser.OpenURL, curseForgeProfile)
                        if ok and result ~= false then return end
                    end
                    block.url:SetFocus()
                    block.url:HighlightText()
                end)
                function block.Measure(width)
                    local textLeft = 4 + 64 + layout.inner
                    local headerHeight = 8 + 64
                    block.name:ClearAllPoints()
                    block.name:SetPoint("TOPLEFT", textLeft, -10)
                    block.name:SetWidth(width - textLeft)
                    block.developer:ClearAllPoints()
                    block.developer:SetPoint("TOPLEFT", textLeft, -36)
                    block.developer:SetWidth(width - textLeft)
                    block.version:ClearAllPoints()
                    block.version:SetPoint("TOPLEFT", textLeft, -54)
                    block.version:SetWidth(width - textLeft)
                    local y = headerHeight + layout.inner
                    block.description:ClearAllPoints()
                    block.description:SetPoint("TOPLEFT", 4, -y)
                    y = y + F.measured(block.description, width - 8) + layout.inner
                    block.linkLabel:ClearAllPoints()
                    block.linkLabel:SetPoint("TOPLEFT", 4, -y)
                    block.linkLabel:SetWidth(width - 8)
                    y = y + 18
                    block.link:ClearAllPoints()
                    block.link:SetPoint("TOPLEFT", 4, -y)
                    block.link.Fit(120)
                    block.url:ClearAllPoints()
                    block.url:SetPoint("LEFT", block.link, "RIGHT", layout.gap + 6, 0)
                    block.url:SetWidth(math.max(120, width - block.link:GetWidth() - layout.gap - 16))
                    block:SetHeight(y + ui.theme.button.height + 4)
                end
                block:SetHeight(180)
                widgets.about = block
                add(block, 8, function()
                    block.developer:SetText(rt("aboutDeveloper") .. ":  Fabian (Nimri)")
                    block.version:SetText(rt("aboutVersion") .. ":  " .. version)
                    block.description:SetText(rt("aboutDescription"))
                    block.linkLabel:SetText(rt("aboutLinks"))
                    block.link:SetTooltip("CurseForge", rt("aboutLinkTip"))
                end)
            end
            if group.changelog then
                local block = CreateFrame("Frame", nil, panel)
                block.strings = {}
                local function fontAt(slot, template)
                    local entry = block.strings[slot]
                    if not entry then
                        entry = F.fontString(block, template)
                        block.strings[slot] = entry
                    end
                    entry:SetFontObject(template)
                    entry:Show()
                    return entry
                end
                function block.Measure(width)
                    local choice = ForeverCraftDB.language or "auto"
                    local code = choice == "auto" and GetLocale() or choice
                    local slot, y = 0, 0
                    for _, entry in ipairs(addon.changelog or {}) do
                        slot = slot + 1
                        local heading = fontAt(slot, "GameFontNormal")
                        heading:ClearAllPoints()
                        heading:SetPoint("TOPLEFT", 4, -y)
                        heading:SetWidth(width - 8)
                        heading:SetWordWrap(false)
                        heading:SetText((rt("changelogVersion")):format(entry.version)
                            .. (entry.date and ("   |cff9d9d9d" .. rt("changelogDate"):format(entry.date) .. "|r")
                                or ""))
                        y = y + 22
                        local catalog = addon.strings and addon.strings[code]
                        local source = (code == "deDE" and entry.de) or entry.en or {}
                        for lineNo, english in ipairs(source) do
                            local line = english
                            if code ~= "deDE" and code ~= "enUS" and code ~= "enGB" and catalog then
                                local key = "cl_" .. (tostring(entry.version):gsub("%.", "_")) .. "_" .. lineNo
                                line = rawget(catalog, key) or english
                            end
                            slot = slot + 1
                            local text = fontAt(slot, "GameFontHighlightSmall")
                            text:ClearAllPoints()
                            text:SetPoint("TOPLEFT", 16, -y)
                            text:SetText("•  " .. line)
                            y = y + math.ceil(F.measured(text, width - 24)) + 4
                        end
                        y = y + layout.inner
                    end
                    for extra = slot + 1, #block.strings do block.strings[extra]:Hide() end
                    block:SetHeight(math.max(1, y))
                end
                block:SetHeight(60)
                widgets.changelog = block
                add(block, 8, function() end)
            end
        end
        view.height = 100
        panel:SetHeight(view.height)
    end
end

-- texts of every page, its groups and rows in the player's language, then the heights of the open page
refreshSettings = function()
    local L = addon.GetText()
    local fallback = addon.strings.enUS
    for index, pageData in ipairs(settingPages) do
        local view = settings.pages[index]
        view.title:SetText(L[pageData.title] or fallback[pageData.title])
        view.desc:SetText(L["pageDesc_" .. pageData.title] or fallback["pageDesc_" .. pageData.title] or "")
        for groupIndex, group in ipairs(pageData.groups) do
            local widgets = view.groups[groupIndex]
            widgets.title:SetText(L[group.title] or fallback[group.title])
            if widgets.detail then widgets.detail:SetText(L[group.detail] or fallback[group.detail]) end
        end
        for _, update in ipairs(view.refresh) do update() end
    end
    for _, entry in ipairs(settings.options) do
        local option = entry.option
        local value = ForeverCraftDB[option.key]
        if value == nil then value = not option.defaultOff end
        entry.control.check:SetChecked(value)
        entry.control:SetLabel(L[option.label] or fallback[option.label])
    end
    for _, section in ipairs(settings.badges or {}) do
        section:SetScope("(" .. settingsText("setScope_" .. section.scopeKey) .. ")")
    end
    settings.ui.setTexts()
    local open = settings.selected and settings.pages[settings.selected]
    if open then settings.ui.child:SetHeight(relayoutPage(open) + 8) end
end

-- test hook: tools/test_shopping_ui.lua checks the real page layout through it
function addon.debugSettings() return settings end

showSettings = function(first)
    local L = addon.GetText()
    local fallback = addon.strings.enUS
    if not settings then buildSettings() end
    settings.first = first
    settings:SetTitle(addon.HeaderTitle(first and L.setup or L.settingsTitle or fallback.settingsTitle))
    refreshSettings()
    settings:Show()
    settings.ui.go(settings.selected or 1)
    if not first and addon.intro then addon.intro.maybeOffer() end
end

-- how the windows are opened on purpose (settings table, slash commands); each one only opens what it shows
do
    local windows = addon.windows
    windows.setOpener("ledger", function() addon.ledger.show("bank") end)
    windows.setOpener("shopping", function() addon.OpenShopping() end)
    windows.setOpener("craftLog", showCraftLog)
    windows.setOpener("settings", function() showSettings(false) end)
    windows.setOpener("intro", function() addon.intro.open(true) end)
    windows.setOpener("offers", function() addon.offerUI.open() end)
    windows.setOpener("gearEditor", function() addon.gearUI.ShowEditor() end)
    windows.setOpener("fishingLog", function() addon.OpenFishingLog() end)
    windows.setOpener("planCompanion", function() addon.planCompanion.Open() end)
end

events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("TRADE_SKILL_SHOW")
events:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
events:RegisterEvent("SKILL_LINES_CHANGED")
events:RegisterEvent("TRADE_SKILL_DATA_SOURCE_CHANGED")
events:RegisterEvent("NEW_RECIPE_LEARNED")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("ITEM_DATA_LOAD_RESULT")
events:RegisterEvent("DISPLAY_SIZE_CHANGED")
events:RegisterEvent("UI_SCALE_CHANGED")
events:RegisterEvent("MERCHANT_SHOW")
events:RegisterEvent("MERCHANT_UPDATE")
events:RegisterEvent("PLAYER_MONEY")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
local openSideEvents = { MERCHANT_SHOW = "merchant", AUCTION_HOUSE_SHOW = "auction" }

local visitEvents = {
    MERCHANT_CLOSED = true,
    MAIL_CLOSED = true,
    BANKFRAME_CLOSED = true,
    GUILDBANKFRAME_CLOSED = true,
}
for event in pairs(visitEvents) do events:RegisterEvent(event) end

local visitRefreshPending
local inventoryRefreshPending
local function queueInventoryRefresh()
    if inventoryRefreshPending then return end
    inventoryRefreshPending = true
    C_Timer.After(0, function()
        inventoryRefreshPending = false
        refreshShopping()
    end)
end

events:SetScript("OnEvent", function(_, event, name)
    if event == "MERCHANT_UPDATE" or event == "PLAYER_MONEY" then
        if MerchantFrame and MerchantFrame:IsVisible() then refreshShopping() end
        return
    end
    local side = openSideEvents[event]
    if side then
        local key = side == "merchant" and "merchantList" or "auctionList"
        -- a new visit forgets that the player closed the list at the last one
        addon.windows.newContext("sideShopping")
        C_Timer.After(0, function()
            if ForeverCraftDB[key] ~= false and addon.modules.enabled(side)
                and addon.windows.mayAutoOpen("sideShopping") and addon.OpenSideShopping(side) then
                refreshShopping()
            end
        end)
        return
    end
    if event == "AUCTION_HOUSE_CLOSED" then addon.CloseSideShopping("auction"); return end
    if event == "MERCHANT_CLOSED" then addon.CloseSideShopping("merchant") end
    if visitEvents[event] then
        if not visitRefreshPending then
            visitRefreshPending = true
            C_Timer.After(0.5, function()
                visitRefreshPending = false
                refreshShopping()
            end)
        end
        return
    end
    if event == "BAG_UPDATE_DELAYED" then queueInventoryRefresh() end
    if event == "ITEM_DATA_LOAD_RESULT" then refreshShopping() end
    if event == "ADDON_LOADED" and name == "ForeverCraft" then
        ForeverCraftIntermediateRecipes = type(ForeverCraftIntermediateRecipes) == "table"
            and ForeverCraftIntermediateRecipes or {}
        ForeverCraftShopping = type(ForeverCraftShopping) == "table" and ForeverCraftShopping or {}
        addon.CleanupFinishedPlans(ForeverCraftShopping)
        ForeverCraftDisenchantLog = type(ForeverCraftDisenchantLog) == "table" and ForeverCraftDisenchantLog or {}
        ForeverCraftDB = type(ForeverCraftDB) == "table" and ForeverCraftDB or {}
        if ForeverCraftDB.wide == nil then ForeverCraftDB.wide = true end
        ForeverCraftDB.language = ForeverCraftDB.language or "auto"
        ForeverCraftGear = type(ForeverCraftGear) == "table" and ForeverCraftGear or {}
        -- the module switches of the saved profile take effect now: a module that is off never starts
        addon.modules.init()
    elseif event == "PLAYER_LOGIN" then
        -- No shopping-list rebuild at login: every way to see the list (window, side panel, rail) builds it when it
        -- opens. The 30 s ticker only keeps a list that is on screen current (transit entries run out by time).
        addon.modules.ticker("shopping", 30, function()
            local sideShown = addon.SideShoppingShown and addon.SideShoppingShown()
            if (shoppingWindow and shoppingWindow:IsShown()) or sideShown then refreshShopping() end
        end)
        attach()
        localize()
        if not ForeverCraftDB.setup then showSettings(true) end
    elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED"
        or event == "NEW_RECIPE_LEARNED" then
        attach()
        addon.InvalidateRecipes()
        if root and addon.FollowProfession then C_Timer.After(0, addon.FollowProfession) end
        queue()
    elseif event == "ADDON_LOADED" then
        if name == "Blizzard_Professions" then attach() end
    elseif event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" or event == "PLAYER_REGEN_ENABLED"
        or event == "PLAYER_REGEN_DISABLED" then
        if event == "PLAYER_REGEN_ENABLED" and railPending then positionTab() end
        queueLayout()
    elseif page and page:IsVisible() then
        if event == "TRADE_SKILL_LIST_UPDATE" then addon.InvalidateRecipes() end
        queue()
    end
end)

if addon.nav then
    addon.nav.register("settings", {
        capture = function()
            if settings and settings:IsShown() then
                local shown = settings.selected or 1
                return { key = "settings:" .. shown, page = shown }
            end
        end,
        restore = function(state)
            showSettings(false)
            goSettingsPage(state.page)
            return true
        end,
        path = function(state)
            local L, fallback = addon.GetText(), addon.strings.enUS
            local view = settings and settings.pages[state.page]
            return { { label = L.settingsTitle or fallback.settingsTitle, go = state.page ~= 1 and function()
                goSettingsPage(1)
            end or nil }, { label = view and view.title:GetText() or tostring(state.page) } }
        end,
    })
end

SLASH_FOREVERCRAFT1 = "/forevercraft"
-- /forevercraft: the settings; layout: the layout mode; reset: windows back to default; diag: layout report
SlashCmdList.FOREVERCRAFT = function(message)
    local word = (message or ""):lower():match("^%s*(%S*)")
    if word == "diag" then
        addon.layoutDiag.show()
    elseif word == "layout" then
        addon.layoutEdit.start()
    elseif word == "reset" then
        addon.windows.resetLayout()
        print("ForeverCraft: " .. addon.windows.text("layoutResetDone"))
    elseif settings and settings:IsShown() then
        settings:Hide()
    else
        showSettings(false)
    end
end


-- /fcgeom: writes the final geometry of the header buttons, navigation arrows and action bar buttons of every
-- visible ForeverCraft window to the chat, for the in-client check (sizes, visible texture, anchors, icon and text).
SLASH_FOREVERCRAFTGEOM1 = "/fcgeom"
SlashCmdList.FOREVERCRAFTGEOM = function()
    local frame = EnumerateFrames()
    while frame do
        if frame.ForeverCraftSettingsGear and frame:IsVisible() then
            print("|cffffd100ForeverCraft geometry|r " .. tostring(frame:GetName() or "window"))
            print(addon.ui.describe(frame, "window"))
            if frame.CloseButton then print(addon.ui.describe(frame.CloseButton, "close")) end
            print(addon.ui.describe(frame.ForeverCraftSettingsGear, "gear"))
            local nav = frame.ForeverCraftNav
            if nav then
                print(addon.ui.describe(nav.back, "back"))
                print(addon.ui.describe(nav.forward, "forward"))
            end
            for _, key in ipairs({ "clear", "take", "close" }) do
                if frame[key] and frame[key].IsVisible and frame[key]:IsVisible() then
                    print(addon.ui.describe(frame[key], key))
                end
            end
        end
        frame = EnumerateFrames(frame)
    end
end

SLASH_FOREVERCRAFTLIST1 = "/fclist"
SlashCmdList.FOREVERCRAFTLIST = showShopping
