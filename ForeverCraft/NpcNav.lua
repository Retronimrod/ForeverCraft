-- Finds the NPC a step needs and hands the way over to whatever can guide the player there:
-- Shortest Path Forever, TomTom or the game's own map waypoint, in that order. No way
-- finding of its own. Distances here are straight lines and are named so; a travel time is
-- only shown when Shortest Path Forever calculated one. Nothing moves the character.
local _, addon = ...
local nav = {}
addon.npcNav = nav

local OWNER = "ForeverCraft"
local ARROW = "Interface\\Minimap\\MinimapArrow"

local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end

local function data() return addon.foreverData end

local function faction() return UnitFactionGroup and UnitFactionGroup("player") end

-- Offers of one kind as places: usable by the faction, the ones with a position first.
-- -> { { npcID, npcName, faction, position, access } }
function nav.candidates(offers)
    local list, seen, own = {}, {}, faction()
    local bridge = data()
    for index, offer in ipairs(offers or {}) do
        local access = bridge and bridge.access(offer.faction, own) or "unknown"
        if access ~= "other" and offer.npcID and not seen[offer.npcID] then
            seen[offer.npcID] = true
            list[#list + 1] = { npcID = offer.npcID, npcName = offer.npcName, faction = offer.faction,
                position = offer.position, access = access, order = index, limited = offer.limited }
        end
    end
    table.sort(list, function(a, b)
        if (a.position ~= nil) ~= (b.position ~= nil) then return a.position ~= nil end
        if a.access ~= b.access then return a.access == "own" end
        return a.order < b.order
    end)
    return list
end

-- what the places are visited for travels with the list
local function visitFor(list, kind, id)
    list.kind, list.id = kind, id
    return list
end

function nav.rankTrainers(professionID, cap)
    local bridge = data()
    return visitFor(nav.candidates(bridge and bridge.rankTrainers and bridge.rankTrainers(professionID, cap)),
        "rank", cap)
end

function nav.recipeTrainers(recipeID)
    local bridge = data()
    return visitFor(nav.candidates(bridge and bridge.trainers and bridge.trainers(recipeID)), "recipe", recipeID)
end

function nav.vendors(itemID)
    local bridge = data()
    return visitFor(nav.candidates(itemID and bridge and bridge.vendors and bridge.vendors(itemID)),
        "vendor", itemID)
end

function nav.questGivers(itemID)
    local bridge = data()
    local givers = {}
    for _, quest in ipairs(itemID and bridge and bridge.questSources and bridge.questSources(itemID) or {}) do
        for _, giver in ipairs(quest.givers or {}) do givers[#givers + 1] = giver end
    end
    return visitFor(nav.candidates(givers), "quest", itemID)
end

function nav.name(candidate)
    local seen = ForeverCraftDB and ForeverCraftDB.npcNames and ForeverCraftDB.npcNames[candidate.npcID]
    if seen and GetLocale and seen.locale == GetLocale() and seen.name then return seen.name end
    return candidate.npcName or text("fdNpc"):format(candidate.npcID)
end

-- World coordinates of a map position: continent, north, west.
local function world(uiMap, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D and uiMap and x and y) then return end
    local ok, continent, point = pcall(C_Map.GetWorldPosFromMapPos, uiMap, CreateVector2D(x, y))
    if not ok or not point then return end
    local north, west = point:GetXY()
    return continent, north, west
end

local function player()
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local point = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    if not point then return end
    local x, y = point:GetXY()
    return map, x, y
end

-- Straight line to the NPC: yards and the angle counterclockwise from north.
-- nil without a position or on another continent.
function nav.measure(candidate)
    local position = candidate and candidate.position
    if not position then return end
    local continent, north, west = world(position.uiMap, position.x, position.y)
    local map, x, y = player()
    if not continent or not map then return end
    local here, ownNorth, ownWest = world(map, x, y)
    if here ~= continent then return end
    local dn, dw = north - ownNorth, west - ownWest
    return math.sqrt(dn * dn + dw * dw), math.atan2(dw, dn)
end

local function currentMap()
    return C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
end

-- Best choice first: usable by the player's faction, in the current area, then the shortest
-- straight line; places without a distance keep the order of the data. -> new list
function nav.rank(candidates)
    local here, sorted = currentMap(), {}
    local keys = {}
    for i, candidate in ipairs(candidates or {}) do
        sorted[i] = candidate
        local position = candidate.position
        keys[candidate] = { candidate.access == "own" and 0 or 1,
            position and here and position.uiMap == here and 0 or 1,
            nav.measure(candidate) or math.huge, i }
    end
    table.sort(sorted, function(a, b)
        local x, y = keys[a], keys[b]
        for i = 1, 4 do
            if x[i] ~= y[i] then return x[i] < y[i] end
        end
        return false
    end)
    sorted.kind, sorted.id = candidates and candidates.kind, candidates and candidates.id
    return sorted
end

-- Why these places are visited, e.g. "Sells: Heavy Silken Thread"; nil if not known.
function nav.reason(places)
    local kind, id, guide = places and places.kind, places and places.id, addon.guide
    if not kind or not id then return end
    if kind == "rank" then return text("npcForRank"):format(id) end
    if not guide then return end
    if kind == "recipe" then return text("npcForRecipe"):format(guide.recipeName(id)) end
    return text(kind == "quest" and "npcForQuest" or "npcForVendor"):format(guide.itemName(id))
end

local function spf()
    local library = _G.ShortestPathForever
    local api = type(library) == "table" and library.API
    return type(api) == "table" and api or nil
end

-- Seconds Shortest Path Forever calculates for the whole way, or nil.
function nav.travelTime(candidate)
    local api, position = spf(), candidate and candidate.position
    if not (api and api.Estimate and position and position.x and position.y) then return end
    local map, x, y = player()
    if not map then return end
    local ok, seconds = pcall(api.Estimate, map, x, y, position.uiMap, position.x, position.y)
    if ok and type(seconds) == "number" and seconds >= 0 then return seconds end
end

-- "spf", "tomtom", "blizzard" or nil
function nav.provider(candidate)
    local position = candidate and candidate.position
    if not (position and position.uiMap and position.x and position.y) then return end
    local api = spf()
    if api and api.Navigate then return "spf" end
    if type(_G.TomTom) == "table" and _G.TomTom.AddWaypoint then return "tomtom" end
    if C_Map and C_Map.SetUserWaypoint and C_Map.CanSetUserWaypointOnMap and UiMapPoint
        and C_Map.CanSetUserWaypointOnMap(position.uiMap) then return "blizzard" end
end

local tomtomPoint

local function blizzardPoint(position)
    if not (C_Map.SetUserWaypoint and C_Map.CanSetUserWaypointOnMap and UiMapPoint
        and C_Map.CanSetUserWaypointOnMap(position.uiMap)) then return false end
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(position.uiMap, position.x, position.y))
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
    return true
end

-- The waypoint set last: { who, candidate, provider, point? }. Only that one is ever removed.
local placed

local function remember(who, candidate, provider, point)
    placed = { who = who, candidate = candidate, provider = provider, point = point }
    return provider
end

local function samePlace(a, b)
    local p, q = a and a.position, b and b.position
    return p and q and p.uiMap == q.uiMap and math.abs(p.x - q.x) < 0.001 and math.abs(p.y - q.y) < 0.001
        or false
end

-- Takes back the waypoint set for `who`. Waypoints of the player or of other addons stay:
-- Shortest Path Forever cancels only our own journey, TomTom gets our own point back, and
-- the game's waypoint is cleared only while it still is where we put it.
function nav.release(who)
    local entry = placed
    if not entry or who and entry.who ~= who or InCombatLockdown() then return false end
    placed = nil
    if entry.provider == "spf" then
        local api = spf()
        if api and api.Cancel then pcall(api.Cancel, OWNER) end
    elseif entry.provider == "tomtom" then
        local tomtom = _G.TomTom
        if tomtom and tomtom.RemoveWaypoint and entry.point then pcall(tomtom.RemoveWaypoint, tomtom, entry.point) end
        if tomtomPoint == entry.point then tomtomPoint = nil end
    elseif C_Map and C_Map.GetUserWaypoint and C_Map.ClearUserWaypoint then
        local ok, point = pcall(C_Map.GetUserWaypoint)
        local position = ok and point and point.position
        if position and samePlace(entry.candidate, { position = { uiMap = point.uiMapID, x = position.x,
            y = position.y } }) then
            pcall(C_Map.ClearUserWaypoint)
        end
    end
    return true
end

-- Releases the waypoint of `who` once its place is not among the wanted ones anymore.
function nav.keep(who, places)
    if not placed or placed.who ~= who then return end
    for _, candidate in ipairs(places or {}) do
        if candidate == placed.candidate or samePlace(candidate, placed.candidate) then return end
    end
    nav.release(who)
end

-- Only from a click of the player. -> provider used, or nil and "combat" / "none"
function nav.go(candidate, who)
    if InCombatLockdown() then return nil, "combat" end
    local provider = nav.provider(candidate)
    if not provider then return nil, "none" end
    local position, title = candidate.position, nav.name(candidate)
    if provider == "spf" then
        local ok, accepted = pcall(spf().Navigate, OWNER, position.uiMap, position.x, position.y, title)
        if ok and accepted then return remember(who, candidate, "spf") end
        -- it could not take the destination (loading, off its maps): the game's waypoint remains
    end
    if provider == "tomtom" then
        local tomtom = _G.TomTom
        if tomtomPoint and tomtom.RemoveWaypoint then pcall(tomtom.RemoveWaypoint, tomtom, tomtomPoint) end
        local ok, point = pcall(tomtom.AddWaypoint, tomtom, position.uiMap, position.x, position.y,
            { title = title, from = OWNER })
        if ok and point then tomtomPoint = point; return remember(who, candidate, "tomtom", point) end
    end
    local ok, set = pcall(blizzardPoint, position)
    if ok and set then return remember(who, candidate, "blizzard") end
    return nil, "none"
end

-- Texts of the navigation area. -> name, place, distance, time (the last two may be nil)
function nav.describe(candidate)
    local bridge = data()
    local place = bridge and bridge.zone(candidate.position) or text("gdRankNoPlace")
    if candidate.access == "unknown" then place = place .. " · " .. text("fdFactionUnknown") end
    local distance, time
    local yards = nav.measure(candidate)
    if yards then distance = text("mgDistance"):format(math.floor(yards + 0.5)) end
    local seconds = nav.travelTime(candidate)
    if seconds then time = text("mgTravel"):format(math.max(1, math.floor(seconds / 60 + 0.5))) end
    return nav.name(candidate), place, distance, time
end

-- The navigation area ------------------------------------------------------------------------

-- offered: the places as handed in; list: ranked; chosen: the player picked, so no re-ranking
local panel, list, index, anchor, owner, clicked, offered, chosen

local function rerank()
    list, index = nav.rank(offered), 1
end

local function update(full)
    local candidate = list and list[index]
    if not candidate then return end
    local _, angle = nav.measure(candidate)
    local facing = GetPlayerFacing and GetPlayerFacing()
    panel.arrow:SetShown(angle ~= nil and facing ~= nil)
    if angle and facing then panel.arrow:SetRotation(angle - facing) end
    if not full then return end
    local name, _, distance, time = nav.describe(candidate)
    panel.name:SetText(name)
    panel.reason:SetText(nav.reason(offered) or "")
    local parts = {}
    parts[#parts + 1] = distance or (candidate.position and text("mgDistanceUnknown")) or text("gdRankNoPlace")
    local position = candidate.position
    local area = position and data() and data().zone({ uiMap = position.uiMap })
    parts[#parts + 1] = time or area
    panel.distance:SetText(table.concat(parts, "  ·  "))
    local several = #list > 1
    panel.previous:SetShown(several)
    panel.count:SetShown(several)
    panel.following:SetShown(several)
    panel.count:SetText(("%d/%d"):format(index, #list))
    panel.previous:SetEnabled(index > 1)
    panel.following:SetEnabled(index < #list)
end

local function countTooltip()
    GameTooltip:AddLine(text("npcCount"):format(index, #list), 1, 0.82, 0, true)
    GameTooltip:AddLine(text("npcOrder"), 0.8, 0.8, 0.8, true)
end

-- area, coordinates and how a click guides there
local function panelTooltip(self)
    local candidate = list and list[index]
    if not candidate then return end
    local name, where = nav.describe(candidate)
    local provider = nav.provider(candidate)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(name)
    local why = nav.reason(offered)
    if why then GameTooltip:AddLine(why, 1, 1, 1, true) end
    GameTooltip:AddLine(where, 1, 1, 1, true)
    if candidate.limited == true then GameTooltip:AddLine(text("npcLimited"), 1, 0.7, 0.3, true) end
    GameTooltip:AddLine(provider and (text("mgGo") .. ": " .. text("mgWayWith_" .. provider)) or text("mgWayNone"),
        0.55, 0.95, 0.5, true)
    GameTooltip:AddLine(text("mgStraight"), 0.7, 0.7, 0.7, true)
    if #list > 1 then countTooltip() end
    GameTooltip:Show()
end

local function build()
    panel = CreateFrame("Button", "ForeverCraftNavPanel", UIParent, "BackdropTemplate")
    panel:SetSize(420, 56)
    panel:SetFrameStrata("HIGH")
    panel:SetClampedToScreen(true)
    panel:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border", edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    panel:SetBackdropColor(0.12, 0.085, 0.055, 0.96)
    panel:SetBackdropBorderColor(0.78, 0.63, 0.41)
    panel.arrow = panel:CreateTexture(nil, "ARTWORK")
    panel.arrow:SetSize(30, 30)
    panel.arrow:SetPoint("LEFT", 12, 0)
    panel.arrow:SetTexture(ARROW)
    local function line(font, y)
        local label = panel:CreateFontString(nil, "OVERLAY", font)
        label:SetPoint("TOPLEFT", 52, y)
        label:SetPoint("TOPRIGHT", -124, y)
        label:SetJustifyH("LEFT")
        label:SetWordWrap(false)
        return label
    end
    panel.name = line("GameFontNormal", -8)
    panel.reason = line("GameFontHighlightSmall", -24)
    panel.distance = line("GameFontHighlightSmall", -39)
    panel.close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    panel.close:SetSize(addon.ui.theme.header.iconButton, addon.ui.theme.header.iconButton)
    panel.close:SetPoint("RIGHT", -4, 0)
    panel.close:SetScript("OnClick", function() nav.hide(owner, true) end)
    -- the other places that offer the same: [back] 1/35 [forward]
    local function picker(which, direction, key)
        local control = addon.nav.pageArrow(panel, which)
        control:SetMotionScriptsWhileDisabled(true)
        control:SetScript("OnClick", function()
            index = math.max(1, math.min(#list, index + direction))
            chosen = true
            update(true)
        end)
        control:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(text(key))
            countTooltip()
            GameTooltip:Show()
        end)
        control:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return control
    end
    panel.following = picker("Next", 1, "npcNext")
    panel.following:SetPoint("RIGHT", panel.close, "LEFT", -2, 0)
    panel.count = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.count:SetPoint("RIGHT", panel.following, "LEFT", -2, 0)
    panel.count:SetWidth(44)
    panel.count:SetJustifyH("CENTER")
    panel.previous = picker("Prev", -1, "npcPrevious")
    panel.previous:SetPoint("RIGHT", panel.count, "LEFT", -2, 0)
    panel:SetScript("OnClick", function()
        chosen = true
        local used, why = nav.go(list and list[index], owner)
        local message = used and text("mgWay_" .. used) or text(why == "combat" and "bankTakeCombat" or "mgWayNone")
        print("ForeverCraft: " .. message)
    end)
    panel:SetScript("OnEnter", panelTooltip)
    panel:SetScript("OnLeave", function() GameTooltip:Hide() end)
    panel:SetScript("OnHide", function(self)
        if GameTooltip.IsOwned and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    local passed, slow = 0, 0
    panel:SetScript("OnUpdate", function(_, elapsed)
        passed, slow = passed + elapsed, slow + elapsed
        if passed < 0.1 then return end
        passed = 0
        -- the player moves: the automatic choice follows, a picked place stays
        if slow >= 3 and not chosen then rerank() end
        update(slow >= 3)
        if slow >= 3 then slow = 0 end
    end)
end

local dismissed

local function signature(candidates)
    local ids = {}
    for i, candidate in ipairs(candidates) do ids[i] = candidate.npcID end
    table.sort(ids)
    return ("%s:%s:%s"):format(tostring(candidates.kind), tostring(candidates.id), table.concat(ids, ","))
end

-- The place that stands for these: the shown one if the player picked it, else the best.
function nav.best(places)
    if not places or #places == 0 then return end
    if chosen and list and panel and panel.key == signature(places) then return list[index] end
    return nav.rank(places)[1]
end

-- Shows the places above `frame`; without one in the upper middle of the screen. `who`
-- names the requester, so one view does not close another's. `forced` follows a click.
function nav.show(candidates, who, frame, forced)
    if not candidates or #candidates == 0 then nav.hide(who) return false end
    local key = signature(candidates)
    -- an area the player opened is replaced only by its own requester with other places
    if not forced and (dismissed == key
        or panel and panel:IsShown() and clicked and (owner ~= who or panel.key == key)) then return false end
    dismissed = nil
    if not panel then build() end
    -- a picked place stays while the same places are offered again
    if panel.key ~= key or not list then chosen = nil end
    panel.key, offered = key, candidates
    if not chosen then rerank() end
    owner, clicked, anchor = who, forced or false, frame
    panel:ClearAllPoints()
    if anchor and anchor:IsShown() then
        panel:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 2)
        panel:SetScale(anchor:GetScale())
    else
        panel:SetPoint("TOP", UIParent, "TOP", 0, -140)
        panel:SetScale(1)
    end
    panel:Show()
    update(true)
    return true
end

-- byPlayer: closed with its button, the same places are not shown again on their own
function nav.hide(who, byPlayer)
    if not panel or not panel:IsShown() then return end
    if not byPlayer and who and owner ~= who then return end
    if byPlayer then dismissed = panel.key end
    owner, clicked = nil, nil
    panel:Hide()
end

-- Emergency reset (/fcresetui): the panel goes away whoever asked for it; nothing is remembered as "dismissed".
function nav.reset()
    owner, clicked = nil, nil
    if panel and panel:IsShown() then panel:Hide() return true end
end

function nav.shown()
    return panel and panel:IsShown() and list and list[index] or nil
end
