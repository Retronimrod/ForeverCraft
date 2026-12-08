local _, addon = ...
local spellID = 13262
local M = addon.disenchant
local control = { listeners = {} }
addon.disenchantControl = control
local panel, tab, closeAfterCombat
local function spellIcon()
    return C_Spell.GetSpellTexture(spellID) or "Interface\\Icons\\INV_Enchant_Disenchant"
end
control.icon = spellIcon
local eventFrame = CreateFrame("Frame")

local function hasSpell() return M.hasSpell() end

local function clearAction(button)
    if InCombatLockdown() then return end
    button:SetAttribute("type", nil)
    button:SetAttribute("target-bag", nil)
    button:SetAttribute("target-slot", nil)
end

function control.onChange(callback) control.listeners[#control.listeners + 1] = callback end

local function now() return GetTime and GetTime() or 0 end

-- What happened in the last attempts, with the time of every step: shown by /fcdetime. It answers where the time
-- between two disenchants goes (cast, bag update, loot, release, button) without guessing.
control.timings = {}
local function stamp(attempt, step)
    if attempt and not attempt.at[step] then attempt.at[step] = now() end
end
control.stamp = stamp

-- Prints one line per finished step when /fcdetime on is set (once-per-run diagnosis in the client).
local function trace(text)
    if control.tracing then print("ForeverCraft DE: " .. text) end
end
control.trace = trace

local function finish(attempt)
    local list = control.timings
    attempt.at.signal = attempt.signal
    list[#list + 1] = attempt.at
    while #list > 10 do table.remove(list, 1) end
end

-- The item of the attempt is still in its slot, or still somewhere in the bags. The slot is read first (one call);
-- only if it holds something else are the bags searched, once.
local function inBags(attempt)
    local location = ItemLocation and ItemLocation:CreateFromBagAndSlot(attempt.bag, attempt.slot)
    if location and M.guidAt(location) == attempt.guid then return true end
    for _, item in ipairs(M.bagItems()) do
        if item.guid == attempt.guid then return true end
    end
    return false
end

local function logging() return not ForeverCraftDB or ForeverCraftDB.economyLogDisenchant ~= false end

-- The entry of a successful cast, written at once from what was known before the cast; and its loot, added to that
-- very entry whenever it is known (before or after the release of the next click).
local function book(attempt)
    if attempt.entry or not logging() then return end
    attempt.entry = M.recordSuccess(attempt.before)
    trace(attempt.entry and "history entry written" or "no history entry (nothing known before the cast)")
end

local function complete(attempt)
    if not attempt.loot or attempt.completed then return end
    book(attempt)
    if attempt.entry and M.completeEntry(attempt.entry, attempt.loot) then
        attempt.completed = true
        addon.RecordDisenchantResult(attempt.itemID, attempt.loot)
        control.last = { entry = attempt.entry, at = now() }
        stamp(attempt, "booked")
        trace("loot added to the history entry")
    end
end

-- Items whose cast succeeded and that may still be lying in the bags for a moment: they are done, never selected,
-- never queued again. guid -> the attempt. Forgotten as soon as the copy has left the bags.
control.consumed = {}
control.awaiting = {}
function control.isConsumed(guid) return control.consumed[guid] ~= nil end

-- The cast of the attempt has ended successfully. Three independent signals are accepted, whichever comes first:
-- the cast event, the enchanting loot of this cast, the copy having left its slot (it is locked while it casts).
local function succeed(attempt, signal)
    if attempt.succeeded then return end
    attempt.succeeded, attempt.signal = true, signal
    stamp(attempt, "succeeded")
    trace(("cast over (%s)"):format(signal))
end

-- Settles a finished cast. The attempt counts as done and the button is free at once: the item is marked consumed
-- (it can be neither chosen nor cast again, whenever the bags catch up) and the loot, which is not waited for, is
-- attached to the finished attempt whenever it arrives.
local function settle()
    -- casts whose loot has not been seen yet, oldest first; the entry stays as it is, without materials
    for index = #control.awaiting, 1, -1 do
        if now() - control.awaiting[index].releasedAt > 10 then table.remove(control.awaiting, index) end
    end
    local pending = control.pending
    if not pending then return end
    -- the copy is locked while it casts, so it can only have left its slot by the cast (a move cannot book anything)
    if not pending.succeeded and pending.started and not UnitCastingInfo("player")
        and now() - (pending.startedAt or now()) >= (pending.duration or 3) - 0.5 and not inBags(pending) then
        succeed(pending, "bags")
    end
    if not pending.succeeded then return end
    stamp(pending, "released")
    pending.releasedAt = now()
    control.pending = nil
    control.consumed[pending.guid] = pending
    M.remove(pending.guid)
    local location = ItemLocation and ItemLocation:CreateFromBagAndSlot(pending.bag, pending.slot)
    if not (location and M.guidAt(location) == pending.guid) then stamp(pending, "gone") end
    local session = control.session
    if session then session.done = session.done + 1 end
    control.cancelled = nil
    book(pending)
    if pending.loot then complete(pending) else control.awaiting[#control.awaiting + 1] = pending end
    finish(pending)
    control.released = pending
    trace(("released: %d item(s) left in the selection"):format(#M.queue))
end

local function endSession()
    local session = control.session
    if session and not control.pending and #M.queue == 0 then
        control.finishedCount = session.done > 0 and session.done or nil
        control.session = nil
    end
end

local refreshQueued
function control.refresh()
    settle()
    endSession()
    if InCombatLockdown() then return end
    -- one pass of the listeners per frame, however many events arrive together (item locks, bag updates, spells)
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0, function()
        refreshQueued = false
        if InCombatLockdown() then return end
        for _, callback in ipairs(control.listeners) do callback() end
    end)
end

-- The player's selection becomes the queue; the item whose cast runs stays first.
-- Finished items are left out; the finished copies are forgotten once they are out of the bags.
function control.sync(chosen, bags)
    if bags then
        local present = {}
        for _, item in ipairs(bags) do present[item.guid] = true end
        for guid, attempt in pairs(control.consumed) do
            if not present[guid] then
                stamp(attempt, "gone")
                control.consumed[guid] = nil
            end
        end
    end
    local list = {}
    for _, item in ipairs(chosen) do
        if not control.consumed[item.guid] then list[#list + 1] = item end
    end
    local count = M.syncQueue(list, control.pending and control.pending.guid)
    local released = control.released
    if count > 0 and released and not control.pending then stamp(released, "next") end
    return count
end

function control.busy() return control.pending ~= nil end

-- What keeps the button from working right now, in plain words (nil: nothing). For the footer and /fcdetime.
function control.openCondition()
    local pending = control.pending
    if pending then
        if pending.succeeded then return "cast over, release pending" end
        if pending.started then return "cast running" end
        return "waiting for the cast to start"
    end
    if InCombatLockdown() then return "combat" end
    if UnitCastingInfo("player") then return "another cast running" end
    if LootFrame and LootFrame:IsShown() then return "loot window open" end
    if SpellIsTargeting() then return "spell targeting active" end
    if not hasSpell() then return "spell not known" end
end

-- Can the first queued item be disenchanted now? -> item or nil and why
function control.ready()
    local entry = M.queue[1]
    if not entry then return nil, "empty" end
    if not hasSpell() then return nil, "unfit" end
    if control.pending then return nil, "running" end
    if InCombatLockdown() then return nil, "combat" end
    return M.validate(entry)
end

-- The progress of the selection that is being worked through: how many are done, how many are open.
function control.progress()
    local session = control.session
    local open = #M.queue
    if not session or (open == 0 and not control.pending) then return nil end
    return session.done + 1, math.max(session.done + open, session.done + 1), open
end

-- The one click that disenchants. Everything is checked again at the moment of the click; the player has to press
-- for every single item. A click while a cast runs does nothing and is not remembered.
local function prepare(button, mouseButton, down, visible)
    if InCombatLockdown() then return end
    clearAction(button)
    if down or mouseButton ~= "LeftButton" or not visible() or control.pending or not hasSpell()
        or UnitCastingInfo("player") or SpellIsTargeting() or (LootFrame and LootFrame:IsShown()) then return end
    local entry = M.queue[1]
    if not entry then return end
    local current, why = M.validate(entry)
    -- the very copy that was chosen must be in the slot that is about to be targeted
    if current and M.guidAt(ItemLocation:CreateFromBagAndSlot(current.bag, current.slot)) ~= entry.guid then
        current, why = nil, "missing"
    end
    if not current then
        if why == "protected" or why == "missing" or why == "unfit" or why == "unclear" then M.remove(entry.guid) end
        control.refresh()
        return
    end
    local attempt = { guid = current.guid, itemID = current.itemID, bag = current.bag, slot = current.slot,
        before = M.snapshot(current), at = { click = now() } }
    if not control.session then control.session = { done = 0 } end
    control.cancelled, control.finishedCount = nil, nil
    control.pending = attempt
    button:SetAttribute("target-bag", current.bag)
    button:SetAttribute("target-slot", current.slot)
    button:SetAttribute("type", "spell")
    -- a cast that never started (the server refused it) frees the button quickly, a stuck one at the latest later
    C_Timer.After(1.5, function()
        if control.pending ~= attempt or attempt.started or attempt.succeeded or UnitCastingInfo("player") then
            return
        end
        control.pending = nil
        control.refresh()
    end)
    C_Timer.After(15, function()
        if control.pending ~= attempt then return end
        control.pending = nil
        control.refresh()
    end)
end

function control.secureButton(name, parent, visible)
    local button = CreateFrame("Button", name, parent,
        "UIPanelButtonTemplate,SecureActionButtonTemplate,SecureHandlerStateTemplate")
    button:SetSize(155, 24)
    button:RegisterForClicks("LeftButtonUp")
    button:SetAttribute("useOnKeyDown", false)
    button:SetAttribute("spell", spellID)
    button:SetAttribute("_onstate-combat", 'self:SetAttribute("type", nil)')
    RegisterStateDriver(button, "combat", "[combat] blocked; ready")
    button:SetScript("PreClick", function(self, mouseButton, down) prepare(self, mouseButton, down, visible) end)
    button:SetScript("PostClick", clearAction)
    addon.RegisterSecureControl(button)
    return button
end

function control.panelShown() return panel ~= nil and panel:IsVisible() end

local function makePanel(root, nativeHeader)
    panel = CreateFrame("Frame", nil, root)
    panel:SetPoint("TOPLEFT", root, "TOPLEFT", 6, -72)
    panel:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -6, 6)
    panel:SetFrameStrata("DIALOG")
    panel:SetFrameLevel(root:GetFrameLevel() + 30)
    panel:EnableMouse(true)
    panel:Hide()
    -- the shared context band: art, icon, title; the skill bar and the item counter take its second line
    local band = addon.ui.contextBand(root, nativeHeader)
    local headerArt = band.art
    local rank = CreateFrame("Frame", nil, headerArt, "ProfessionsRankBarTemplate")
    rank:SetPoint("TOPLEFT", band.head, "TOPLEFT", addon.ui.BAND.text, -27)
    rank:EnableMouse(false)
    local function updateRank()
        local info = C_TradeSkillUI.GetProfessionInfoBySkillLineID(333)
        local show = info and info.maxSkillLevel and info.maxSkillLevel > 0
        rank:SetShown(show and true or false)
        if show then rank:Update(info) end
    end
    headerArt:RegisterEvent("SKILL_LINES_CHANGED")
    headerArt:SetScript("OnEvent", function() if headerArt:IsVisible() then updateRank() end end)
    local view = addon.BuildDisenchantView(panel, headerArt, rank)
    control.view = view
    local title = root.TitleContainer and root.TitleContainer.TitleText
    local pageTitle
    if title then
        pageTitle = root.TitleContainer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        pageTitle:SetAllPoints(title)
        pageTitle:SetJustifyH("CENTER")
        pageTitle:SetWordWrap(false)
        pageTitle:Hide()
    end
    panel.refreshText = function()
        if pageTitle then pageTitle:SetText(addon.HeaderTitle(addon.GetText().disenchantTitle)) end
        band.Set({ icon = addon.ui.ICONS.disenchant, title = addon.GetText().disenchantTitle })
        view.Refresh()
    end
    local titleAlpha, nativePortrait, activePortrait, previousTab
    local pageAlphas = {}
    panel:SetScript("OnShow", function()
        if addon.nav then addon.nav.observe("disenchant") end
        headerArt:Show()
        updateRank()
        for _, page in ipairs(root.Pages or {}) do
            pageAlphas[page] = page:GetAlpha()
            page:SetAlpha(0)
        end
        addon.QueueProfessionLayout()
        if pageTitle then
            titleAlpha = title:GetAlpha()
            title:SetAlpha(0)
            pageTitle:Show()
        end
        local portrait = root.PortraitContainer and root.PortraitContainer.portrait
        if portrait then
            nativePortrait = portrait:GetTexture()
            addon.ui.applyLogo(root)
            activePortrait = portrait:GetTexture()
        end
        for _, nativeTab in ipairs({ root.ProfessionsOverviewTab, unpack(root.rightProfessionTabs) }) do
            if nativeTab:GetID() == root.selectedGamepadTabID then
                previousTab = nativeTab
                nativeTab:SetChecked(false)
                break
            end
        end
        tab.SelectedTexture:Show()
        panel.refreshText()
    end)
    panel:HookScript("OnHide", function()
        if addon.nav then addon.nav.observe("disenchant"); addon.nav.observe("native") end
        headerArt:Hide()
        for page, alpha in pairs(pageAlphas) do
            page:SetAlpha(alpha)
        end
        wipe(pageAlphas)
        addon.QueueProfessionLayout()
        tab.SelectedTexture:Hide()
        if pageTitle then
            pageTitle:Hide()
            if titleAlpha ~= nil then title:SetAlpha(titleAlpha) end
            titleAlpha = nil
        end
        local portrait = root.PortraitContainer and root.PortraitContainer.portrait
        if portrait and nativePortrait and portrait:GetTexture() == activePortrait then
            root:SetPortraitToAsset(nativePortrait)
        end
        nativePortrait, activePortrait = nil, nil
        if previousTab and previousTab:GetID() == root.selectedGamepadTabID then previousTab:SetChecked(true) end
        previousTab = nil
    end)
end

function addon.RefreshDisenchantText()
    _G["BINDING_NAME_CLICK ForeverCraftDisenchantAction:LeftButton"] = addon.GetText().disenchantTitle
    if panel and panel:IsVisible() then panel.refreshText() end
end

function addon.IsDisenchantOpen() return panel ~= nil and panel:IsShown() end

function addon.CloseDisenchant()
    if not panel or not panel:IsShown() then return end
    if InCombatLockdown() and panel:IsProtected() then closeAfterCombat = true; return end
    panel:Hide()
end

function addon.AnchorProfessionSideTab(sideTab, previous)
    local point, relative, relativePoint, x, y = sideTab:GetPoint(1)
    if point == "TOPLEFT" and relative == previous and relativePoint == "BOTTOMLEFT" and x == 0
        and y == -2 then return end
    sideTab:ClearAllPoints()
    sideTab:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -2)
end

function addon.PositionDisenchantTab(root)
    local last = root.ProfessionsOverviewTab
    -- Shown whenever enabled; without the spell it stays visible but greyed out with an
    -- explaining tooltip instead of silently disappearing.
    local showTab = tab and (not ForeverCraftDB or ForeverCraftDB.showDisenchant ~= false)
    if tab then
        tab:SetShown(showTab and true or false)
        tab.Icon:SetDesaturated(not hasSpell())
        tab.Icon:SetAlpha(hasSpell() and 1 or 0.5)
    end
    if addon.guideTab then
        addon.AnchorProfessionSideTab(addon.guideTab, last)
        last = addon.guideTab
    end
    local inserted
    for _, professionTab in ipairs(root.rightProfessionTabs) do
        if professionTab:IsShown() then
            addon.AnchorProfessionSideTab(professionTab, last)
            last = professionTab
            if showTab and professionTab.skillLine == 333 then
                addon.AnchorProfessionSideTab(tab, last)
                last = tab
                inserted = true
            end
        end
    end
    if showTab and not inserted then
        addon.AnchorProfessionSideTab(tab, last)
        last = tab
    end
    return last
end

function addon.AttachDisenchant(root, closeShopping, nativeHeader)
    if tab then return end
    tab = CreateFrame("Frame", nil, root, "LargeSideTabButtonTemplate")
    addon.disenchantTab = tab
    tab.fillToInterior = true
    tab:SetFrameStrata("DIALOG")
    tab.Icon:SetTexture(addon.ui.ICONS.disenchant)
    tab.SelectedTexture:Hide()
    local function open()
        if InCombatLockdown() or not hasSpell() then return false end
        closeShopping()
        if addon.CloseProfessionGuide then addon.CloseProfessionGuide() end
        if not panel then makePanel(root, nativeHeader) end
        panel:Show()
        return true
    end
    if addon.nav then
        addon.nav.register("disenchant", {
            capture = function()
                if panel and panel:IsShown() and root:IsShown() then return { key = "disenchant" } end
            end,
            restore = function() return root:IsShown() and open() end,
            path = function() return { { label = addon.GetText().disenchantTitle } } end,
        })
    end
    local click = CreateFrame("Button", nil, tab)
    click:SetAllPoints()
    click:SetScript("OnEnter", function(self)
        local L, fallback = addon.GetText(), addon.strings.enUS
        local key = GetBindingKey and GetBindingKey("CLICK ForeverCraftDisenchantAction:LeftButton")
        addon.ui.navTooltip(self, L.disenchantTitle, L.navDisenchantDesc or fallback.navDisenchantDesc,
            key and (L.navBinding or fallback.navBinding):format(GetBindingText and GetBindingText(key) or key) or nil,
            not hasSpell() and (L.navDisenchantUnavailable or fallback.navDisenchantUnavailable) or nil,
            addon.rail and addon.rail.status("disenchant"))
    end)
    click:SetScript("OnLeave", function() GameTooltip:Hide() end)
    click:SetScript("OnClick", function()
        if InCombatLockdown() or not hasSpell() then return end
        if panel and panel:IsShown() then panel:Hide(); return end
        open()
    end)
    root:HookScript("OnShow", function()
        addon.CloseDisenchant()
    end)
end

BINDING_HEADER_FOREVERCRAFT = "ForeverCraft"
_G["BINDING_NAME_CLICK ForeverCraftDisenchantAction:LeftButton"] = addon.GetText().disenchantTitle

local function readLoot()
    local loot = {}
    for slot = 1, GetNumLootItems() do
        local _, _, quantity = GetLootSlotInfo(slot)
        local link = GetLootSlotLink(slot)
        local itemID = link and C_Item.GetItemInfoInstant(link)
        if itemID and quantity and quantity > 0 then loot[itemID] = (loot[itemID] or 0) + quantity end
    end
    return loot
end

eventFrame:RegisterEvent("BAG_UPDATE_DELAYED")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:RegisterEvent("LOOT_READY")
eventFrame:RegisterEvent("LOOT_OPENED")
eventFrame:RegisterEvent("CHAT_MSG_LOOT")
eventFrame:RegisterEvent("LOOT_CLOSED")
eventFrame:RegisterEvent("ITEM_LOCK_CHANGED")
eventFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
eventFrame:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
eventFrame:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player")
eventFrame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
eventFrame:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
eventFrame:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
-- The loot of a cast, from whichever source delivers it first (loot window slots, or the chat line "You receive
-- loot"): it belongs to the latest finished cast that has none yet (a cast only yields loot after its own end, so
-- an older cast without loot is a lost one, not the owner), else to the running one whose cast has started.
local function assignLoot(loot, source)
    if not M.isDisenchantLoot(loot) then return false end
    local target = control.awaiting[#control.awaiting]
    if not target then
        local running = control.pending
        if running and (running.succeeded or running.started) and not running.loot then target = running end
    end
    if not target then return false end
    target.loot = loot
    stamp(target, "loot")
    control.lootAt = now()
    trace("loot seen (" .. source .. ")")
    if target == control.pending then succeed(target, "loot")
    else
        table.remove(control.awaiting)
        complete(target)
    end
    return true
end

-- "You receive loot: %s." and its relatives as patterns; formats with numbered placeholders are skipped
local lootPatterns
local function selfLootPatterns()
    if lootPatterns then return lootPatterns end
    lootPatterns = {}
    for _, name in ipairs({ "LOOT_ITEM_SELF", "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF",
        "LOOT_ITEM_PUSHED_SELF_MULTIPLE" }) do
        local format = _G[name]
        if type(format) == "string" and not format:find("$", 1, true) then
            local pattern = format:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1"):gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
            lootPatterns[#lootPatterns + 1] = "^" .. pattern .. "$"
        end
    end
    return lootPatterns
end

local chat
local function chatLoot(message)
    if type(message) ~= "string" or (issecretvalue and issecretvalue(message)) then return end
    if now() - (control.lootAt or -10) < 2 then return end                  -- the loot window already told
    if not (control.awaiting[1] or control.pending and control.pending.started) then return end
    local mine
    for _, pattern in ipairs(selfLootPatterns()) do
        if message:match(pattern) then mine = true; break end
    end
    local itemID = mine and tonumber(message:match("|Hitem:(%d+)"))
    if not itemID then return end
    chat = chat or {}
    chat[itemID] = (chat[itemID] or 0) + (tonumber(message:match("|h|rx(%d+)")) or 1)
    if chat.timer then return end
    chat.timer = true
    C_Timer.After(0.6, function()
        local loot = chat
        chat = nil
        loot.timer = nil
        if now() - (control.lootAt or -10) >= 2 then assignLoot(loot, "chat") end
        control.refresh()
    end)
end

eventFrame:SetScript("OnEvent", function(_, event, first, _, castSpell)
    if closeAfterCombat and event == "PLAYER_REGEN_ENABLED" then
        closeAfterCombat = nil
        addon.CloseDisenchant()
    end
    _G["BINDING_NAME_CLICK ForeverCraftDisenchantAction:LeftButton"] = addon.GetText().disenchantTitle
    local pending = control.pending
    if pending and castSpell and not (issecretvalue and issecretvalue(castSpell)) and castSpell == spellID then
        if event == "UNIT_SPELLCAST_START" then
            pending.started = true
            stamp(pending, "started")
            local _, _, _, from, to = UnitCastingInfo("player")
            pending.duration = from and to and (to - from) / 1000 or 3
            pending.startedAt = now()
            -- no cast event after the cast time: look at the item instead of waiting for ever
            C_Timer.After(pending.duration + 1, function()
                if control.pending ~= pending or pending.succeeded or UnitCastingInfo("player") then return end
                if pending.loot or not inBags(pending) then succeed(pending, "timer")
                else
                    control.pending = nil
                    control.cancelled = { guid = pending.guid, at = now() }
                    trace("no result: the item is still in its slot")
                end
                control.refresh()
            end)
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
            succeed(pending, "event")
        elseif event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED" then
            -- a cancelled cast is no result: nothing is booked, the item stays selected and is the next one again
            control.pending = nil
            control.cancelled = { guid = pending.guid, at = now() }
            trace("cast cancelled")
        end
    end
    if event == "LOOT_READY" or event == "LOOT_OPENED" then
        if now() - (control.lootAt or -10) >= 2 then assignLoot(readLoot(), event) end
    elseif event == "CHAT_MSG_LOOT" then
        chatLoot(first)
    end
    control.refresh()
end)

-- luacheck: globals SLASH_FCDETIME1 SlashCmdList
SLASH_FCDETIME1 = "/fcdetime"
SlashCmdList["FCDETIME"] = function(message)
    local L = addon.GetText()
    message = (message or ""):lower()
    if message == "on" or message == "off" then
        control.tracing = message == "on"
        print("ForeverCraft DE: " .. (control.tracing and "log on" or "log off"))
        return
    end
    local list = control.timings
    local open = control.openCondition()
    if open then print("ForeverCraft DE: open condition now: " .. open) end
    if #list == 0 then print("ForeverCraft: " .. (L.dmTimingNone or "no disenchant measured yet")); return end
    for index = math.max(1, #list - 4), #list do
        local at = list[index]
        local function span(from, to) return at[from] and at[to] and ("%.2f"):format(at[to] - at[from]) or "–" end
        print(("ForeverCraft DE #%d: click→start %s s · cast %s s · cast end→item used up %s s · cast end→loot %s s"
            .. " · cast end→released %s s · released→next target %s s · released→button %s s · by %s"):format(index,
            span("click", "started"), span("started", "succeeded"), span("succeeded", "gone"),
            span("succeeded", "loot"), span("succeeded", "released"), span("released", "next"),
            span("released", "enabled"), tostring(at.signal or "?")))
    end
end
