-- The route card of a started level route. It shows the tracker's own rows (the same as the
-- level guide), and one click does what the current step asks for through the actions the
-- rest of the addon uses (craft.Start, bank withdrawal, auction search, navigation). It
-- stores no progress of its own; looking at another step changes nothing. Crafting, learning
-- and buying always need the player's click.
local _, addon = ...
local mini = {}
addon.mini = mini

local WIDTH, MIN_CARD, TEXT_LEFT, MIN_SCALE, MAX_SCALE = 420, 68, 120, 0.7, 1.6
local COLUMN_LEFT, COLUMN = 10, 56 -- skill and section goal, clear of the frame
local HEAD, FOOT, PROGRESS = 30, 36, 50 -- header, navigation row, progress area of a series
local ICON_END, ICON_GAP = 53, 9 -- lower edge of the recipe icon, space down to the bar
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end

local function say(message) print("ForeverCraft: " .. message) end

local function itemName(itemID) return addon.guide.itemName(itemID) end

local function count(itemID) return C_Item.GetItemCount(itemID, false) or 0 end

local function inBank(itemID)
    if addon.bankTake and addon.bankTake.isOpen() then return addon.bankTake.available(itemID) end
    return math.max(0, (C_Item.GetItemCount(itemID, true) or 0) - count(itemID))
end

-- Saved: the window account wide, which route it shows per character.
function mini.settings()
    ForeverCraftDB = ForeverCraftDB or {}
    ForeverCraftDB.miniGuide = ForeverCraftDB.miniGuide or {}
    return ForeverCraftDB.miniGuide
end

local function character()
    addon.tracker.db()
    ForeverCraftRoutes.mini = ForeverCraftRoutes.mini or {}
    return ForeverCraftRoutes.mini
end

-- Professions with a started route, in a stable order.
function mini.routes()
    local list = {}
    for id in pairs(addon.tracker.db()) do list[#list + 1] = id end
    table.sort(list)
    return list
end

local function shownProfession()
    local wanted = character().profession
    if wanted and addon.tracker.get(wanted) then return wanted end
    return mini.routes()[1]
end

-- Model --------------------------------------------------------------------------------------

local function reagents(recipeID)
    local record = addon.recipeBook.get(recipeID)
    return record and record.reagents or nil
end

-- Crafts the bags allow and what is missing for the open ones.
function mini.materials(recipeID, remaining)
    local possible, lines = nil, {}
    for itemID, per in pairs(reagents(recipeID) or {}) do
        if per > 0 then
            local owned = count(itemID)
            possible = math.min(possible or math.huge, math.floor(owned / per))
            local missing = per * remaining - owned
            if missing > 0 then lines[#lines + 1] = { itemID = itemID, missing = missing, bank = inBank(itemID) } end
        end
    end
    table.sort(lines, function(a, b) return a.itemID < b.itemID end)
    return possible and math.min(possible, remaining) or nil, lines
end

local function craftModel(model, row, route, info)
    local i, p = row.index, row.partIndex
    local state = info.steps[i]
    local entry = p and state.parts[p]
    local remaining = row.done and 0 or (entry and entry.remaining or state.remaining) or 0
    model.recipeID, model.professionID = row.recipeID, row.professionID or route.result.profession
    model.itemID = row.itemID
    model.name = p and itemName(row.itemID) or addon.guide.recipeName(row.recipeID)
    model.remaining = remaining
    model.learned = addon.tracker.env.learned(row.recipeID, model.professionID) and true or false
    model.possible, model.missing = mini.materials(row.recipeID, math.max(remaining, 0))
    if row.done then model.next = text("mgDone")
    elseif not model.learned then model.next = text("trNotLearned")
    elseif model.possible and model.possible > 0 then model.next = text("mgNextCraft"):format(model.possible)
    else model.next = text("mgNextMaterials") end
end

local KIND = { market = "ah", item = "ah", vendor = "vendor", trainer = "trainer", quest = "quest",
    drop = "drop", container = "drop", profession = "auto" }

-- How the recipe of an acquire row is obtained: kind, teaching item, places.
function mini.acquisition(recipeID, way)
    way = way or {}
    local record = addon.recipeBook.get(recipeID)
    local itemID = way.itemID or record and record.teachingItemID
    local kind = KIND[way.kind] or "unknown"
    local places = {}
    if kind == "vendor" then
        places = addon.npcNav.vendors(itemID)
        if #places == 0 and way.npcID then
            local npc = addon.foreverData and addon.foreverData.npc(way.npcID)
            places = addon.npcNav.candidates({ { npcID = way.npcID, npcName = way.npcName,
                faction = npc and npc.faction, position = npc and npc.positions and npc.positions[1] } })
        end
    elseif kind == "trainer" then
        places = addon.npcNav.recipeTrainers(recipeID)
        if #places == 0 and way.observed then places = addon.npcNav.candidates({ way.observed }) end
    elseif kind == "quest" then
        places = addon.npcNav.questGivers(itemID)
    end
    if kind == "vendor" or kind == "quest" then places.kind, places.id = kind, itemID
    elseif kind == "trainer" then places.kind, places.id = "recipe", recipeID end
    return kind, itemID, places
end

local function acquireModel(model, row)
    local way = row.step and row.step.acquisition
    local kind, itemID, places = mini.acquisition(row.recipeID, way)
    model.recipeID, model.professionID = row.recipeID, row.professionID
    model.name = addon.guide.recipeName(row.recipeID)
    model.way, model.itemID, model.places = kind, itemID, places
    model.haveItem = not row.done and itemID and count(itemID) > 0 or false
    model.next = row.done and text("mgDone") or model.haveItem and text("trHaveRecipe") or text("mgNext_" .. kind)
    model.lines = { row.detail }
    if kind == "quest" or kind == "drop" then
        for _, line in ipairs(addon.guide.originLines(row.recipeID) or {}) do model.lines[#model.lines + 1] = line end
    end
end

local function learnModel(model, row, route)
    local info = row.info
    model.name = info.name
    model.professionID = route.result.profession
    model.places = addon.npcNav.rankTrainers(route.result.profession, info.cap)
    model.lines = addon.guide.rankRequirements(info)
    for _, fact in ipairs(info.facts) do model.lines[#model.lines + 1] = fact end
    if #model.places == 0 then
        model.lines[#model.lines + 1] = info.trainers[1] or text("gdRankNoTrainer")
    end
    local ready, words = addon.guide.rankStatus(info)
    model.next = row.done and text("mgDone") or ready == false and words or text("mgNext_trainer")
end

-- What the window shows for a profession's route. -> model or nil
function mini.model(professionID, wanted)
    local tracker = addon.tracker
    local route = tracker.get(professionID)
    if not route then return end
    local rows, info = tracker.rows(route)
    local steps = {}
    for _, row in ipairs(rows) do
        if row.kind ~= "stop" then steps[#steps + 1] = row end
    end
    local live = addon.guide.profession(professionID)
    local model = { professionID = professionID, route = route, total = #steps,
        professionName = live and live.name or addon.nav and addon.nav.professionName(professionID) or "",
        skill = info and info.skill, cap = info and info.cap, paused = route.state == "paused",
        finished = info and info.finished, recalculate = info and info.recalculate }
    if not info then model.next = text("mgNoProfession"); return model end
    local current
    for position, row in ipairs(steps) do
        if not row.done and not row.skipped then current = position break end
    end
    model.current = current
    local position = wanted and math.max(1, math.min(#steps, wanted)) or current or #steps
    local row = steps[position]
    if not row then model.next = text("mgFinished"); return model end
    model.position, model.row, model.kind = position, row, row.kind
    model.done, model.skipped = row.done and true or false, row.skipped and true or false
    model.viewing = position ~= current
    if row.kind == "craft" or row.kind == "intermediate" then craftModel(model, row, route, info)
    elseif row.kind == "acquire" then acquireModel(model, row)
    elseif row.kind == "learn" then learnModel(model, row, route) end
    if model.skipped then model.next = text("trSkipped") end
    if not current then
        model.next = info.skipped > 0 and text("mgSkippedLeft"):format(info.skipped) or text("mgFinished")
    end
    return model
end

-- What a click on the route card does ----------------------------------------------------------

local frame, view
local refresh

local function vendorUnit(itemID)
    local bridge = addon.foreverData
    return bridge and bridge.vendorUnitPrice
        and bridge.vendorUnitPrice(itemID, UnitFactionGroup and UnitFactionGroup("player"))
end

-- The NPC is shown above the card and handed to the navigation.
local function visit(places)
    if not places or #places == 0 then return end
    addon.npcNav.show(places, "mini", frame, true)
    local used, why = addon.npcNav.go(addon.npcNav.best(places), "mini")
    say(used and text("mgWay_" .. used) or text(why == "combat" and "bankTakeCombat" or "mgWayNone"))
end

local function searchAuction(itemID)
    if itemID and addon.CanSearchAuction and addon.CanSearchAuction() then addon.SearchAuction(itemID)
    else say(text("mgNeedAH")) end
end

local function showRecipe(model)
    if addon.ShowRecipeInCollection then addon.ShowRecipeInCollection(model.recipeID, model.professionID) end
end

-- The craft step lacks materials for even one craft: the bank first, then a vendor, then the
-- auction house.
local function supplyAction(model, action)
    local missing = model.missing[1]
    local banked
    for _, entry in ipairs(model.missing) do
        if entry.bank > 0 then
            if not banked then banked, missing = {}, entry end
            banked[entry.itemID] = math.min(entry.missing, entry.bank)
        end
    end
    local lacking = text("mgLacking"):format(missing.missing, itemName(missing.itemID))
    if banked then
        action.kind = "bank"
        local open = addon.bankTake.isOpen()
        action.info = lacking .. " · " .. text(open and "mgClickBank" or "mgOpenBank")
        action.run = function()
            if addon.bankTake.isOpen() then addon.bankTake.start(banked) else say(text("bankTakeClosed")) end
        end
    elseif vendorUnit(missing.itemID) then
        action.kind = "vendor"
        action.places = addon.npcNav.vendors(missing.itemID)
        local atVendor = MerchantFrame and MerchantFrame:IsVisible()
        action.info = lacking .. " · " .. text(atVendor and "mgClickMerchant" or "mgClickVendor")
        action.run = function()
            if MerchantFrame and MerchantFrame:IsVisible() and addon.OpenSideShopping then
                -- buying stays the confirmed button of the merchant list
                addon.OpenSideShopping("merchant")
                if addon.RefreshPlanViews then addon.RefreshPlanViews() end
            else
                visit(action.places)
            end
        end
    else
        action.kind = "ah"
        local open = addon.CanSearchAuction and addon.CanSearchAuction()
        action.info = lacking .. " · " .. text(open and "mgClickAuction" or "mgOpenAuction")
        action.run = function() searchAuction(missing.itemID) end
    end
end

local function craftAction(model, action)
    if not model.learned then
        action.kind, action.info = "recipe", text("trNotLearned") .. " · " .. text("mgClickRecipe")
        action.run = function() showRecipe(model) end
        return
    end
    local craft = addon.craft
    local job = craft.GetJob and craft.GetJob()
    local mine = job and job.id == model.recipeID
    local interrupted = mine and job.route and craft.GetState() == "INTERRUPTED" and select(2, craft.GetState())
    if mine and craft.IsCrafting() then
        action.kind, action.info = "busy", text("craftSeries"):format(job.batchDone, job.batch)
        return
    end
    if model.possible == 0 and #model.missing > 0 then return supplyAction(model, action) end
    local now = math.min(model.remaining, model.possible or model.remaining)
    local stock = now >= model.remaining and text("mgAllMaterials"):format(model.remaining)
        or text("mgSomeMaterials"):format(now, model.remaining)
    action.count, action.recipeID = now, model.recipeID
    if craft.Ready(model.recipeID) then
        action.kind = "craft"
        action.info = stock .. " · " .. text("mgClickCraft"):format(now)
    else
        action.kind = "open"
        action.info = stock .. " · " .. text(mine and job.openClicked and "mgLoading" or "mgClickOpen"):format(now)
    end
    if interrupted and addon.CraftReason then action.info = addon.CraftReason(interrupted) .. " " .. action.info end
    action.run = function() addon.CraftClick(model.recipeID, model.remaining, { goal = model.remaining }) end
end

local function acquireAction(model, action)
    if model.haveItem and model.itemID then
        action.kind, action.item = "use", model.itemID
        action.info = text("mgClickLearn")
    elseif model.way == "ah" then
        local open = addon.CanSearchAuction and addon.CanSearchAuction()
        action.kind = "ah"
        action.info = text("mgNext_ah") .. " · " .. text(open and "mgClickAuction" or "mgOpenAuction")
        action.run = function() searchAuction(model.itemID) end
    elseif model.places and #model.places > 0 then
        action.kind, action.places = "npc", model.places
        action.info = text("mgNext_" .. model.way) .. " · " .. addon.npcNav.name(addon.npcNav.best(model.places))
        action.run = function() visit(model.places) end
    else
        action.kind = "recipe"
        action.info = text("mgNext_" .. (model.way or "unknown")) .. " · " .. text("mgClickRecipe")
        action.run = function() showRecipe(model) end
    end
end

local function learnAction(model, action)
    local ready, words = addon.guide.rankStatus(model.row.info)
    action.info = ready == false and words or text("mgNext_trainer")
    if model.places and #model.places > 0 then
        action.kind, action.places = "npc", model.places
        action.info = action.info .. " · " .. addon.npcNav.name(addon.npcNav.best(model.places))
        action.run = function() visit(model.places) end
    end
end

local function headline(model)
    local kind = model.row.kind
    if kind == "craft" or kind == "intermediate" then
        return text("mgCraftTitle"):format(model.remaining or 0, model.name)
    elseif kind == "acquire" then
        return text(model.haveItem and "mgLearnTitle" or "mgGetTitle"):format(model.name)
    end
    return text("mgRankTitle"):format(model.name)
end

-- The one action of the card. -> { kind, title, info, run?, places?, item?, recipeID?, count? }
function mini.action(model)
    local row = model.row
    if not row then return { kind = "none", title = model.next or "", info = "" } end
    local action = { kind = "none", title = headline(model), info = model.next or "" }
    if not (model.done or model.skipped or model.viewing or model.paused) then
        if row.kind == "craft" or row.kind == "intermediate" then
            if model.remaining > 0 then craftAction(model, action) end
        elseif row.kind == "acquire" then acquireAction(model, action)
        elseif row.kind == "learn" then learnAction(model, action) end
    elseif model.viewing then
        action.kind = "back"
        action.info = text(model.done and "mgDone" or model.skipped and "trSkipped" or "mgViewing") .. " · "
            .. text("mgClickBack")
        action.run = function() view = nil; refresh() end
    elseif model.paused then
        action.kind, action.info = "resume", text("trPaused") .. " · " .. text("mgClickResume")
        action.run = function() addon.tracker.pause(model.professionID, false); refresh() end
    elseif model.skipped then
        action.kind, action.info = "unskip", text("trSkipped") .. " · " .. text("mgClickUnskip")
        action.run = function() addon.tracker.skip(model.professionID, row.index, row.partIndex, false); refresh() end
    end
    return action
end

-- A running series of a route recipe, however it was started: what the card shows then.
-- -> progress of the controller plus remaining, made and total of its route section; or nil
function mini.series()
    local craft = addon.craft
    local job = craft.GetJob and craft.GetJob()
    if not (job and job.route and craft.IsCrafting()) then return end
    local progress = craft.Progress()
    local route = job.route
    local made, total, estimated = addon.tracker.stepProgress(route.profession, route.index, route.part)
    progress.made, progress.total, progress.estimated = made, total, estimated
    progress.remaining = progress.open
    return progress
end

local function notice(progress)
    if progress.dropped then return text("mgDropped"):format(progress.dropped) end
    if progress.excess then return text("mgExcess"):format(progress.excess) end
end

-- Texts of the progress area. -> bar text, left of the row below, right of it
function mini.seriesTexts(progress)
    local bar = progress.castLeft and addon.FormatSeconds(progress.castLeft) or ""
    -- a surplus takes the whole row; made and time stay in the tooltip
    local warning = notice(progress)
    if warning then return bar, warning, "" end
    local format = text("mgCraftedOf")
    if progress.estimated and progress.total then
        local seen = 0   -- the total is an estimate: "~"
        format = format:gsub("%%d", function() seen = seen + 1; if seen == 2 then return "~%d" end end)
    end
    local made = progress.total and format:format(progress.made, progress.total)
        or text("mgCraftedOf"):format(progress.completed, progress.batch)
    return bar, made, progress.seconds and text("mgTimeLeft"):format(addon.FormatRemaining(progress.seconds)) or ""
end

local function active(route)
    local found = route and addon.tracker.get(route.profession)
    return found ~= nil and found.state == "active"
end

-- Whatever belongs to an active route is the guide's job; the other craft displays stay away.
-- A series carries its route, whether this window is open or not. An order that has not
-- started anything is only covered while the window is there to start it.
function mini.Covers(job)
    if not job then return false end
    if job.route then return active(job.route) end
    return mini.shown() and addon.craft.env.routeOf(job.id) ~= nil
end

-- The game's cast bar -------------------------------------------------------------------------
-- While a series of an active route runs, with this window open or closed, the game's own
-- player cast bars are made transparent. Nothing but their alpha is touched: no Hide, no events, no field or method
-- of Blizzard's frames, so other spells, other addons' bars and secure code are not involved.
-- Blizzard sets the alpha to 1 at every cast start, so it is kept down frame by frame and
-- given back as soon as the reason is gone.

local BARS = { "PlayerCastingBarFrame", "OverlayPlayerCastingBarFrame", "CastingBarFrame" }
local LINGER = 1.5 -- the end of the last cast fades out unseen
local castbar = {}
mini.castbar = castbar
local quiet, linger, recipe
local before = {} -- bar -> alpha it had

-- The running series whose progress ForeverCraft shows itself: of an active route (the guide's card) or of any other
-- order of the controller (the progress box of the craft views). A craft the controller knows nothing about
-- (professions window, no order) keeps the game's bar. -> recipe ID or nil, true if it may not linger
local function guideSeries()
    local craft = addon.craft
    local job = craft and craft.GetJob and craft.GetJob()
    if not job then return nil, true end
    -- the progress box is switched off: nothing of ForeverCraft shows this series, so the game's bar stays
    if addon.modules and not addon.modules.enabled("castbox") and not (mini.Covers and mini.Covers(job)) then
        return nil, true
    end
    if craft.IsCrafting() then return job.id end
    return nil
end

-- A cast or channel that is not the guide's: its bar belongs to the player.
local function foreignCast()
    if _G.UnitChannelInfo and _G.UnitChannelInfo("player") then return true end
    local spell = addon.craft.env.castingSpell()
    return spell ~= nil and spell ~= recipe, spell ~= nil
end

-- Runs beside the window, so it also works while that is closed.
local function watch(on)
    if not on then
        if quiet then quiet:SetScript("OnUpdate", nil) end
        return
    end
    quiet = quiet or CreateFrame("Frame")
    if quiet:GetScript("OnUpdate") then return end
    quiet:SetScript("OnUpdate", function(_, passed)
        -- with every craft display away, a silently stopped series is noticed here
        addon.craft.CheckIdle()
        castbar.update(passed)
    end)
end

function castbar.watcher() return quiet end

-- Gives the bars back as they were.
local function restore()
    if not recipe then return end
    local _, casting = foreignCast()
    for bar, alpha in pairs(before) do
        -- only what is still as we left it; a running cast must be visible
        if bar:GetAlpha() == 0 then bar:SetAlpha(casting and 1 or alpha) end
        before[bar] = nil
    end
    recipe, linger = nil, nil
end

function castbar.release()
    restore()
    watch(false)
end

function castbar.hidden() return recipe ~= nil end

function castbar.update(elapsed)
    local wanted, atOnce = guideSeries()
    if wanted then
        recipe, linger = wanted, LINGER
        watch(true)
    elseif recipe then
        linger = linger - (elapsed or 0)
        if atOnce or linger <= 0 then return castbar.release() end
    else
        return watch(false)
    end
    if foreignCast() then
        restore()
        -- a series that goes on takes the bar again afterwards
        if not wanted then watch(false) end
        return
    end
    for _, name in ipairs(BARS) do
        local bar = _G[name]
        if bar and not bar.isInEditMode then
            if before[bar] == nil then before[bar] = bar:GetAlpha() end
            if bar:GetAlpha() ~= 0 then bar:SetAlpha(0) end
        end
    end
end

-- Window -------------------------------------------------------------------------------------

local function locked() return frame and InCombatLockdown() and frame:IsProtected() end

-- Moving: the cursor keeps the distance it had to the window's corner. The window is always
-- anchored by its top left corner (in UIParent units), so a changing height never moves it,
-- and the client's own placement of moved frames is not involved.
local drag, swallow

local function cursor()
    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    return x / scale, y / scale
end

local function inside(left, top)
    local scale = frame:GetScale()
    local width, height = UIParent:GetWidth(), UIParent:GetHeight()
    left = math.max(0, math.min(left, width - WIDTH * scale))
    top = math.min(height, math.max(top, math.min(height, frame:GetHeight() * scale)))
    return left, top
end

local function anchorAt(left, top)
    local scale = frame:GetScale()
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / scale, top / scale)
end

-- Position and scale belong to the window manager (Layout.lua); what an older version saved here is taken over once
-- and kept in step, so nothing is lost.
local function place()
    if drag then return end
    local saved, windows = mini.settings(), addon.windows
    if not windows.hasPosition("miniGuide") and saved.left and saved.top then
        windows.importLegacy("miniGuide", saved.left, saved.top)
    end
    -- the corner grip scales continuously and keeps its value here; the scale of the window manager is written here too
    local scale = saved.scale or windows.ownScale("miniGuide") or windows.globalScale()
    frame:SetScale(scale)
    local left, top = windows.position("miniGuide")
    if left and top then anchorAt(inside(left, top))
    else anchorAt(inside(UIParent:GetWidth() - WIDTH * scale - 60, UIParent:GetHeight() / 2 + 130)) end
end

local function remember()
    local saved, scale = mini.settings(), frame:GetScale()
    if frame:GetLeft() then
        saved.left, saved.top = frame:GetLeft() * scale, frame:GetTop() * scale
        addon.windows.setPosition("miniGuide", saved.left, saved.top)
    end
end

local function dragMove()
    local x, y = cursor()
    local saved = mini.settings()
    saved.left, saved.top = inside(x + drag.x, y + drag.y)
    addon.windows.setPosition("miniGuide", saved.left, saved.top)
    anchorAt(saved.left, saved.top)
end

local function startMove()
    if drag or InCombatLockdown() or not frame:GetLeft() then return end
    local scale = frame:GetScale()
    local x, y = cursor()
    drag = { x = frame:GetLeft() * scale - x, y = frame:GetTop() * scale - y }
    -- the release of a drag is not a click on the card
    swallow = true
    GameTooltip:Hide()
end

local function stopMove()
    if not drag then return end
    if not locked() then dragMove() end
    drag = nil
end

local function hideTip() GameTooltip:Hide() end

local function tip(owner, title, body)
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:AddLine(title)
    if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
    GameTooltip:Show()
end

local function label(parent, font, justify)
    local value = parent:CreateFontString(nil, "OVERLAY", font)
    value:SetJustifyH(justify or "LEFT")
    value:SetWordWrap(true)
    return value
end

local function iconButton(parent, texture, key, onClick)
    local control = CreateFrame("Button", nil, parent)
    control:SetSize(20, 20)
    control:SetNormalTexture(texture)
    control:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    control:SetScript("OnClick", onClick)
    control:SetScript("OnEnter", function(self) tip(self, text(key), key == "mgOptions" and text("mgHelp") or nil) end)
    control:SetScript("OnLeave", hideTip)
    return control
end

local function textButton(parent, width, onClick)
    local control = addon.ui.button(parent, {})
    control:SetSize(width, 22)
    control:SetMotionScriptsWhileDisabled(true)
    control:SetScript("OnClick", onClick)
    control:SetScript("OnEnter", function(self) if self.tip then tip(self, self.tip) end end)
    control:SetScript("OnLeave", hideTip)
    return control
end

local function pageButton(parent, which, onClick)
    local control = addon.nav.pageArrow(parent, which)
    control:SetMotionScriptsWhileDisabled(true)
    control:SetScript("OnClick", onClick)
    control:SetScript("OnEnter", function(self) if self.tip then tip(self, self.tip) end end)
    control:SetScript("OnLeave", hideTip)
    return control
end

local function step(direction)
    local model = frame.model
    if not model or not model.position then return end
    view = math.max(1, math.min(model.total, model.position + direction))
    if view == model.current then view = nil end
    refresh()
end

-- Everything that is not needed at a glance. -> { { label, callback } }
function mini.menu()
    local professionID = shownProfession()
    local route = professionID and addon.tracker.get(professionID)
    if not route then return {} end
    local saved = mini.settings()
    local function mark(on, key)
        return (on and "|TInterface\\Buttons\\UI-CheckBox-Check:16|t " or "      ") .. text(key)
    end
    local paused = route.state == "paused"
    local entries = {
        { text(paused and "trResume" or "trPause"), function()
            addon.tracker.pause(professionID, not paused)
            refresh()
        end },
        { text("trEnd"), function() StaticPopup_Show("FOREVERCRAFT_END_ROUTE", nil, nil, professionID) end },
    }
    if #mini.routes() > 1 then
        entries[#entries + 1] = { text("mgSwitch"), function()
            local list = mini.routes()
            for i, id in ipairs(list) do
                if id == professionID then character().profession = list[i % #list + 1] break end
            end
            view = nil
            refresh()
        end }
    end
    entries[#entries + 1] = { mark(saved.hideMain ~= false, "mgHideMain"), function()
        saved.hideMain = saved.hideMain == false
    end }
    entries[#entries + 1] = { text("mgResetSize"), function()
        if locked() then return end
        saved.scale = nil
        place()
    end }
    return entries
end

local function openMenu(owner)
    if addon.ui and addon.ui.contextMenu then addon.ui.contextMenu(owner, mini.menu()) end
end

local function openGuide(professionID)
    if not addon.OpenProfessionGuide then return false end
    return addon.OpenProfessionGuide({ profession = professionID, data = { profession = professionID } })
end

local function cardTooltip(self)
    local model, action = frame.model, frame.action
    if not model or not action then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(action.title, 1, 0.82, 0, true)
    local series = mini.series()
    if series then
        GameTooltip:AddLine(addon.SeriesText(series), 1, 1, 1, true)
        GameTooltip:AddLine(text("mgRemaining"):format(series.remaining), 1, 1, 1, true)
        if series.total then
            GameTooltip:AddLine(text("mgCraftedOf"):format(series.made, series.total), 1, 1, 1, true)
        end
        local left = series.seconds and text("mgTimeLeft"):format(addon.FormatRemaining(series.seconds))
        if left then GameTooltip:AddLine(left, 1, 1, 1, true) end
        if notice(series) then GameTooltip:AddLine(notice(series), 1, 0.7, 0.3, true) end
        GameTooltip:AddLine(text("mgRightClick"), 0.6, 0.6, 0.6)
        GameTooltip:Show()
        return
    end
    local row = model.row
    if row and row.from and row.to then GameTooltip:AddLine(text("mgSection"):format(row.from, row.to), 0.8, 0.8,
        0.8) end
    GameTooltip:AddLine(action.info, 1, 1, 1, true)
    if model.kind == "craft" or model.kind == "intermediate" then
        for _, entry in ipairs(model.missing or {}) do
            local value = ("%d × %s"):format(entry.missing, itemName(entry.itemID))
            if entry.bank > 0 then value = value .. "  (" .. text("mgInBank"):format(entry.bank) .. ")" end
            GameTooltip:AddLine(value, 1, 0.6, 0.4)
        end
    else
        for _, line in ipairs(model.lines or {}) do
            GameTooltip:AddLine(type(line) == "table" and line[1] or line, 0.9, 0.86, 0.78, true)
        end
    end
    local noticeLine = model.route and addon.tracker.noticeText(model.route.notice)
    if noticeLine then GameTooltip:AddLine(noticeLine, 1, 0.6, 0.2, true) end
    if model.recalculate and not noticeLine then GameTooltip:AddLine(text("trRecalc"), 1, 0.6, 0.2, true) end
    GameTooltip:AddLine(text("mgRightClick"), 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function secureButton(parent, extra)
    local control = CreateFrame("Button", nil, parent, "SecureActionButtonTemplate,SecureHandlerStateTemplate" .. extra)
    control:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    control:SetAttribute("useOnKeyDown", false)
    control:SetAttribute("_onstate-combat", [[
        if newstate == "combat" then self:SetAttribute("type1", nil) end
    ]])
    RegisterStateDriver(control, "combat", "[combat] combat; ready")
    addon.RegisterSecureControl(control)
    return control
end

local pendingGuide
local queue

-- A subtle golden tint under the mouse, only while a click on the card does something.
local function paintHover()
    local action = frame.action
    local usable = action and (action.run ~= nil or action.kind == "use") or false
    frame.card.glow:SetShown(frame.hover == true and usable)
end

local function divider(parent, point, offset)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.62, 0.47, 0.24, 0.7)
    line:SetHeight(1)
    line:SetPoint(point .. "LEFT", 6, offset)
    line:SetPoint(point .. "RIGHT", -6, offset)
end

local function build()
    frame = CreateFrame("Frame", "ForeverCraftMiniGuide", UIParent, "BackdropTemplate")
    frame:Hide()
    frame:SetSize(WIDTH, HEAD + MIN_CARD + FOOT)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border", edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    frame:SetBackdropColor(0.11, 0.085, 0.062, 0.96)
    frame:SetBackdropBorderColor(0.72, 0.57, 0.34)
    -- no background motif: the compact window is sized to its card and has no free room (readability first)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", startMove)
    frame:SetScript("OnDragStop", stopMove)
    frame:SetScript("OnHide", function()
        stopMove()
        addon.npcNav.hide("mini")
    end)
    -- own drag code (the cursor keeps its distance to the corner); the manager adds scale, lock and the closed state
    addon.windows.attach("miniGuide", frame, { customDrag = true, onPlace = function() place() end,
        onScale = function(scale)
            if addon.windows.ownScale("miniGuide") then mini.settings().scale = scale end
            place()
        end })

    -- header: profession and skill, the icons; the window is moved here
    local bar = CreateFrame("Frame", nil, frame)
    frame.bar = bar
    bar:SetPoint("TOPLEFT", 4, -4)
    bar:SetPoint("TOPRIGHT", -4, -4)
    bar:SetHeight(HEAD - 4)
    bar.title = label(bar, "GameFontNormalMed3")
    bar.title:SetPoint("LEFT", 10, 0)
    bar.title:SetPoint("RIGHT", -108, 0)
    bar.title:SetWordWrap(false)
    -- every icon is placed against the header itself: the guide button leaves it in combat
    bar.close = CreateFrame("Button", nil, bar, "UIPanelCloseButton")
    bar.close:SetSize(24, 24)
    bar.close:SetPoint("RIGHT", 0, 0)
    bar.close:SetScript("OnClick", function() mini.close() end)
    bar.options = iconButton(bar, "Interface\\AddOns\\ForeverCraft\\Art\\SettingsGear", "mgOptions",
        function(self) openMenu(self) end)
    bar.options:SetPoint("RIGHT", -28, 0)
    bar.guide = secureButton(bar, "")
    bar.guide:SetSize(20, 20)
    bar.guide:SetNormalTexture(addon.ui.ICONS.guides)
    bar.guide:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    bar.guide:SetPoint("RIGHT", -54, 0)
    bar.guide:SetScript("OnEnter", function(self) tip(self, text("mgGuide")) end)
    bar.guide:SetScript("OnLeave", hideTip)
    bar.guide:SetScript("PostClick", function(_, mouseButton, down)
        local model = frame.model
        if down or mouseButton ~= "LeftButton" or not model or openGuide(model.professionID) then return end
        -- the click opens the profession window first; the guide follows its data
        pendingGuide = model.professionID
    end)
    bar.list = iconButton(bar, "Interface\\Icons\\INV_Misc_Note_01", "mgList",
        function() if addon.OpenShopping then addon.OpenShopping("materials") end end)
    bar.list:SetPoint("RIGHT", -80, 0)

    -- the route step; only a picture, the click is taken by the button laid over it
    local card = CreateFrame("Frame", nil, frame)
    frame.card = card
    card:SetPoint("TOPLEFT", 0, -HEAD)
    card:SetPoint("TOPRIGHT", 0, -HEAD)
    card:SetHeight(MIN_CARD)
    divider(card, "TOP", 0)
    card.glow = card:CreateTexture(nil, "BACKGROUND")
    card.glow:SetPoint("TOPLEFT", 5, -2)
    card.glow:SetPoint("BOTTOMRIGHT", -5, 2)
    card.glow:SetColorTexture(1, 0.78, 0.24, 0.09)
    card.glow:Hide()
    -- the character's skill now, below it where the section ends
    local column = CreateFrame("Frame", nil, card)
    card.column = column
    column:SetPoint("TOPLEFT", COLUMN_LEFT, -18)
    column:SetSize(COLUMN, 32)
    card.skill = label(column, "GameFontNormalLarge", "CENTER")
    card.skill:SetPoint("TOPLEFT")
    card.skill:SetPoint("TOPRIGHT")
    card.goal = label(column, "GameFontHighlight", "CENTER")
    card.goal:SetPoint("TOPLEFT", card.skill, "BOTTOMLEFT", 0, -3)
    card.goal:SetPoint("TOPRIGHT", card.skill, "BOTTOMRIGHT", 0, -3)
    card.icon = card:CreateTexture(nil, "ARTWORK")
    card.icon:SetSize(38, 38)
    card.icon:SetPoint("TOPLEFT", COLUMN_LEFT + COLUMN + 6, -15)
    card.title = label(card, "GameFontHighlightLarge")
    card.title:SetPoint("TOPLEFT", TEXT_LEFT, -12)
    card.title:SetWidth(WIDTH - TEXT_LEFT - 12)
    card.amount = label(card, "GameFontHighlight")
    card.amount:SetTextColor(0.9, 0.86, 0.78)
    card.amount:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -4)
    card.amount:SetWidth(WIDTH - TEXT_LEFT - 12)
    card.amount:SetWordWrap(false)
    card.info = label(card, "GameFontHighlight")
    card.info:SetWidth(WIDTH - TEXT_LEFT - 12)
    -- the progress area, only while a series of the route runs
    local progress = CreateFrame("Frame", nil, card)
    card.progress = progress
    progress:SetPoint("BOTTOMLEFT", 10, 7)
    progress:SetPoint("BOTTOMRIGHT", -10, 7)
    progress:SetHeight(PROGRESS - 8)
    local controls = addon.craftControls
    if controls and controls.progressTrack then
        local track
        -- the bar of the progress window: full width, blue, the seconds in its middle
        track, progress.bar, progress.barText = controls.progressTrack(progress)
        track:SetPoint("TOPLEFT")
        track:SetPoint("TOPRIGHT")
    end
    progress.made = label(progress, "GameFontHighlight")
    progress.made:SetPoint("BOTTOMLEFT", 2, 0)
    progress.made:SetWordWrap(false)
    progress.time = label(progress, "GameFontHighlight", "RIGHT")
    progress.time:SetPoint("BOTTOMRIGHT", -2, 0)
    progress.time:SetWordWrap(false)
    progress:Hide()

    local click = secureButton(frame, "")
    frame.click = click
    click:SetAllPoints(card)
    click:RegisterForDrag("LeftButton")
    click:SetScript("OnDragStart", startMove)
    click:SetScript("OnDragStop", stopMove)
    click:HookScript("OnMouseDown", function() swallow = nil end)
    click:SetScript("OnEnter", function(self)
        frame.hover = true
        paintHover()
        cardTooltip(self)
    end)
    click:SetScript("OnLeave", function()
        frame.hover = nil
        paintHover()
        hideTip()
    end)
    click:SetScript("PreClick", function(self)
        if swallow and not InCombatLockdown() then self:SetAttribute("type1", nil) end
    end)
    click:SetScript("PostClick", function(self, mouseButton, down)
        if down then return end
        if swallow then
            swallow = nil
            stopMove()
            queue(0.05)
            return
        end
        if mouseButton == "RightButton" then openMenu(self) return end
        if InCombatLockdown() then say(text("bankTakeCombat")) return end
        local action = frame.action
        if action and action.run then action.run() end
        queue(0.1)
    end)

    -- the navigation row: skip or stop, back, step, forward
    local foot = CreateFrame("Frame", nil, frame)
    frame.foot = foot
    foot:SetPoint("BOTTOMLEFT", 4, 4)
    foot:SetPoint("BOTTOMRIGHT", -4, 4)
    foot:SetHeight(FOOT - 4)
    divider(foot, "TOP", 0)
    foot.forward = pageButton(foot, "Next", function() step(1) end)
    foot.forward:SetPoint("RIGHT", -20, -1)
    foot.position = label(foot, "GameFontNormalMed3", "CENTER")
    foot.position:SetPoint("RIGHT", foot.forward, "LEFT", -4, 0)
    foot.position:SetWidth(56)
    foot.previous = pageButton(foot, "Prev", function() step(-1) end)
    foot.previous:SetPoint("RIGHT", foot.position, "LEFT", -4, 0)
    foot.skip = textButton(foot, 140, function()
        if addon.craft.IsCrafting and mini.series() then
            -- ends the series after the cast that is running
            if not addon.craft.Stop() then say(text("mgStopFailed")) end
            return
        end
        local model = frame.model
        local row = model and model.row
        if not row or not row.index or row.done or locked() then return end
        view = nil
        addon.tracker.skip(model.professionID, row.index, row.partIndex, not model.skipped)
        refresh()
    end)
    foot.skip:SetPoint("LEFT", 8, -1)

    -- dragging the corner scales the window: by the way the mouse went, not to where it is
    local grip = CreateFrame("Button", nil, foot)
    frame.grip = grip
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetScript("OnMouseDown", function()
        if InCombatLockdown() then return end
        remember()
        local saved = mini.settings()
        local from, start = cursor(), saved.scale or 1
        grip:SetScript("OnUpdate", function()
            local scale = math.max(MIN_SCALE, math.min(MAX_SCALE, start + (cursor() - from) / WIDTH))
            saved.scale = math.floor(scale * 100 + 0.5) / 100
            place()
        end)
    end)
    grip:SetScript("OnMouseUp", function() grip:SetScript("OnUpdate", nil) end)
    grip:SetScript("OnHide", function() grip:SetScript("OnUpdate", nil) end)
    grip:SetScript("OnEnter", function(self) tip(self, text("mgScale")) end)
    grip:SetScript("OnLeave", hideTip)

    local passed = 0
    frame:SetScript("OnUpdate", function(_, elapsed)
        if drag then
            -- a release the client did not report ends the movement as well
            if locked() or IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then stopMove()
            else dragMove() end
        end
        passed = passed + elapsed
        if passed < 0.05 then return end
        passed = 0
        grip:SetAlpha(frame.IsMouseOver and frame:IsMouseOver() and 1 or 0)
        if card.progress:IsShown() then
            mini.paintSeries()
            if frame.hover and GameTooltip.IsOwned and GameTooltip:IsOwned(click) then cardTooltip(click) end
        end
    end)
    place()
end

-- The running cast: only values of the controller are drawn.
function mini.paintSeries()
    -- while this card covers the progress window, a silently stopped series is noticed here
    addon.craft.CheckIdle()
    local progress = mini.series()
    if not progress then queue(0.05) return end
    local area = frame.card.progress
    local bar, made, time = mini.seriesTexts(progress)
    if area.bar then
        area.bar:SetValue(progress.fraction or 0)
        area.barText:SetText(bar)
    end
    area.made:SetText(made)
    area.time:SetText(time)
end

refresh = function()
    if not frame or not frame:IsShown() then return end
    local professionID = shownProfession()
    if not professionID then
        addon.npcNav.release("mini")
        -- in combat the window closes right after the fight
        if not locked() then mini.close() end
        return
    end
    local model = mini.model(professionID, view)
    frame.model = model
    local action = mini.action(model)
    frame.action = action
    local card, bar, foot = frame.card, frame.bar, frame.foot
    local title = model.professionName
    if model.skill then title = ("%s  %d/%d"):format(title, model.skill, model.cap or 0) end
    bar.title:SetText(title)
    local row = model.row
    card.skill:SetText(model.skill and tostring(model.skill) or "")
    local goal = row and (row.to or row.info and row.info.cap)
    card.goal:SetText(goal and text("mgGoal"):format(goal) or "")
    local series = mini.series()
    local recipeID, itemID = model.recipeID, model.itemID
    local crafting = row and (row.kind == "craft" or row.kind == "intermediate")
    local heading, amount, hint = action.title, "", action.info
    if crafting then
        heading = model.name
        if (model.remaining or 0) > 0 then amount = text("mgRemaining"):format(model.remaining) end
    end
    if series then
        -- the series stays on the card, even once its section is done
        recipeID, itemID = series.id, addon.planRows and addon.planRows.Output(series.id) or nil
        heading, amount, hint = series.name, text("mgRemaining"):format(series.remaining), ""
        action = { kind = "busy", title = series.name, info = amount }
        frame.action = action
    end
    local texture = itemID and C_Item.GetItemInfoInstant and select(5, C_Item.GetItemInfoInstant(itemID))
        or recipeID and C_Spell.GetSpellTexture(recipeID) or "Interface\\GossipFrame\\TrainerGossipIcon"
    card.icon:SetTexture(texture or QUESTION)
    card.title:SetText(heading)
    card.amount:SetText(amount)
    card.info:SetText(hint)
    if action.kind == "open" or action.kind == "craft" then card.info:SetTextColor(0.55, 0.95, 0.5)
    elseif action.kind == "bank" or action.kind == "vendor" or action.kind == "ah" then
        card.info:SetTextColor(1, 0.72, 0.4)
    else card.info:SetTextColor(0.9, 0.86, 0.78) end
    foot.position:SetText(model.position and ("%d/%d"):format(model.position, model.total) or "")
    paintHover()
    -- a waypoint this window set goes once its current step needs no such visit
    if not model.viewing and not model.paused then addon.npcNav.keep("mini", action.places) end
    if locked() then return end

    local height = 12 + math.max(14, card.title:GetStringHeight() or 14) + 4
    card.amount:SetShown(amount ~= "")
    card.info:ClearAllPoints()
    card.info:SetPoint("TOPLEFT", amount ~= "" and card.amount or card.title, "BOTTOMLEFT", 0, -4)
    card.info:SetShown(hint ~= "")
    if amount ~= "" then height = height + 16 end
    -- the bar starts below the texts and, with some air, below the icon
    if series then height = math.max(height, ICON_END + ICON_GAP) + PROGRESS - 1
    else height = height + math.max(12, card.info:GetStringHeight() or 12) + 10 end
    height = math.max(MIN_CARD, height)
    card:SetHeight(height)
    card.progress:SetShown(series ~= nil)
    if series then mini.paintSeries() end
    frame:SetHeight(HEAD + height + FOOT)

    -- secure attributes only outside combat
    if not InCombatLockdown() then
        local kind, spell, item
        if action.kind == "use" then
            kind, item = "item", "item:" .. action.item
        elseif action.kind == "open" and addon.OpeningSpell then
            spell = addon.OpeningSpell(action.recipeID)
            kind = spell and "spell" or nil
        end
        frame.click:SetAttribute("type1", kind)
        frame.click:SetAttribute("spell", spell)
        frame.click:SetAttribute("item", item)
        local controls = addon.craftControls
        local window = controls and controls.window()
        local opener = controls and not (window and window:IsVisible()) and controls.professionSpell(professionID)
            or nil
        bar.guide:SetAttribute("type1", opener and "spell" or nil)
        bar.guide:SetAttribute("spell", opener)
    end

    if series then
        foot.skip:SetShown(true)
        foot.skip:SetText(text("mgStopSeries"))
        foot.skip.tip = text("mgStopTip")
    else
        foot.skip:SetShown(row ~= nil and row.index ~= nil and not model.done and not model.paused)
        foot.skip:SetText(text(model.skipped and "mgUnskip" or "mgSkip"))
        foot.skip.tip = text("mgSkipTip")
    end
    foot.previous:SetEnabled((model.position or 1) > 1)
    foot.forward:SetEnabled(model.position ~= nil and model.position < model.total)
    foot.previous.tip, foot.forward.tip = text("mgPrevious"), text("mgFollowing")

    -- the navigation area: only for steps that need a visit
    if action.places and #action.places > 0 then addon.npcNav.show(action.places, "mini", frame)
    else addon.npcNav.hide("mini") end
end

local queued
queue = function(delay)
    if queued or not frame or not frame:IsShown() then return end
    queued = true
    C_Timer.After(delay or 0.2, function() queued = false; refresh() end)
end
mini.queue = queue

function mini.Refresh() refresh() end

function mini.shown() return frame ~= nil and frame:IsShown() end

-- started: opened by "start route"; the large windows are then put away unless switched off
function mini.open(professionID, started)
    -- opened during a series: its route is what the player wants to see
    local job = addon.craft.GetJob and addon.craft.GetJob()
    if not professionID and job and job.route and addon.craft.IsCrafting() then professionID = job.route.profession end
    if professionID and addon.tracker.get(professionID) then character().profession = professionID end
    if not shownProfession() then say(text("mgNoRoute")) return false end
    if InCombatLockdown() and (not frame or frame:IsProtected()) then say(text("bankTakeCombat")) return false end
    if not frame then build() end
    view = nil
    character().shown = true
    place()
    frame:Show()
    castbar.update(0)
    if addon.RefreshCraftViews then addon.RefreshCraftViews() end
    if started and mini.settings().hideMain ~= false then
        if addon.CloseProfessionGuide then addon.CloseProfessionGuide() end
        local root = _G.ProfessionsFrame
        if root and root:IsShown() and HideUIPanel then HideUIPanel(root) end
    end
    refresh()
    return true
end

function mini.close()
    if locked() then say(text("bankTakeCombat")) return end
    if ForeverCraftRoutes and ForeverCraftRoutes.mini then ForeverCraftRoutes.mini.shown = nil end
    if frame then frame:Hide() end
    if addon.RefreshCraftViews then addon.RefreshCraftViews() end
end

function mini.frame() return frame end

if StaticPopupDialogs then
    StaticPopupDialogs["FOREVERCRAFT_END_ROUTE"] = {
        text = "%s", button1 = ACCEPT, button2 = CANCEL, timeout = 0, whileDead = true, hideOnEscape = true,
        OnShow = function(self)
            local font = self.text or self.Text
            if font then font:SetText(text("mgEndQuestion")) end
        end,
        OnAccept = function(_, professionID)
            addon.tracker.stop(professionID)
            view = nil
            refresh()
        end,
    }
end

-- A series of a route recipe, started anywhere, is shown here: the window takes that route and
-- opens once per series (closed again by the player, the usual progress window takes over).
local function follow()
    local craft = addon.craft
    local job = craft.GetJob and craft.GetJob()
    if not (job and job.route and craft.IsCrafting()) or job.followed then return end
    job.followed = true
    -- crafting has its materials: a way set for them is outdated
    addon.npcNav.release("mini")
    addon.npcNav.hide("mini")
    character().profession = job.route.profession
    view = nil
    if mini.shown() then return end
    C_Timer.After(0, function()
        if not mini.shown() and not InCombatLockdown() and craft.IsCrafting() then mini.open() end
    end)
end

if addon.tracker then
    addon.tracker.onChange(function()
        castbar.update(0)
        if not mini.routes()[1] then addon.npcNav.release("mini") end
        queue(0.15)
    end)
end
if addon.craft then
    if addon.craft.OnChange then
        addon.craft.OnChange(function()
            follow()
            castbar.update(0)
            queue(0.1)
        end)
    end
    -- after the tracker counted the confirmed craft
    if addon.craft.OnConfirmed then addon.craft.OnConfirmed(function() queue(0.05) end) end
end
if addon.bankTake then addon.bankTake.onChange(function() queue(0.2) end) end

-- luacheck: globals SLASH_FOREVERCRAFTGUIDE1 SlashCmdList
SLASH_FOREVERCRAFTGUIDE1 = "/fcguide"
if SlashCmdList then
    SlashCmdList.FOREVERCRAFTGUIDE = function()
        if mini.shown() then mini.close() else mini.open() end
    end
end

if CreateFrame then
    local events = CreateFrame("Frame")
    addon.modules.listen("guides", events, { "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "SKILL_LINES_CHANGED",
        "NEW_RECIPE_LEARNED", "PLAYER_REGEN_ENABLED", "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE",
        "TRADE_SKILL_LIST_UPDATE",
        "TRADE_SKILL_DATA_SOURCE_CHANGED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "MERCHANT_SHOW",
        "MERCHANT_CLOSED", "ITEM_DATA_LOAD_RESULT", "ZONE_CHANGED_NEW_AREA", "PLAYER_REGEN_DISABLED" })
    events:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            -- the card's button leaves the window for the fight
            if frame then
                stopMove()
                frame.hover = nil
                frame.card.glow:Hide()
            end
            return
        end
        if event == "PLAYER_LOGIN" then
            C_Timer.After(6, function()
                if ForeverCraftRoutes and ForeverCraftRoutes.mini and ForeverCraftRoutes.mini.shown
                    and mini.routes()[1] and not InCombatLockdown() then mini.open() end
            end)
            return
        end
        if pendingGuide and event == "TRADE_SKILL_LIST_UPDATE" then
            local wanted = pendingGuide
            pendingGuide = nil
            C_Timer.After(0, function() if not openGuide(wanted) then say(text("mgOpenProfession")) end end)
        end
        queue(0.2)
    end)
end
