local _, addon = ...

-- 0.1.177: status badges on the navigation rail. They only show what other modules already know: the state of
-- a started guide route, the number of distinct open materials of the shopping list and the number of items in
-- the disenchant queue. Nothing here navigates, so no history entries arise; nothing blinks; zero shows nothing.

local rail = {}
addon.rail = rail

local LOCALES = { "enUS", "deDE", "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW", "itIT", "zhCN" }
local texts = {
railGuideActive = { "Route running", "Route läuft", "Parcours en cours", "Ruta en curso", "Rota em andamento", "Маршрут идёт", "경로 진행 중", "路線進行中", "Percorso in corso", "路线进行中" },
railGuidePaused = { "Route paused", "Route pausiert", "Parcours en pause", "Ruta en pausa", "Rota pausada", "Маршрут приостановлен", "경로 일시 정지", "路線已暫停", "Percorso in pausa", "路线已暂停" },
railGuideLine = { "%s: skill %d, target %d", "%s: Skill %d, Ziel %d", "%s : niveau %d, objectif %d", "%s: habilidad %d, objetivo %d", "%s: habilidade %d, meta %d", "%s: навык %d, цель %d", "%s: 숙련도 %d, 목표 %d", "%s：技能 %d，目標 %d", "%s: abilità %d, obiettivo %d", "%s：技能 %d，目标 %d" },
railShopping = { "Open materials: %d", "Offene Materialien: %d", "Composants à acheter : %d", "Materiales pendientes: %d", "Materiais pendentes: %d", "Нужно материалов: %d", "필요한 재료: %d", "待購材料：%d", "Materiali da procurare: %d", "待购材料：%d" },
railQueue = { "Queued for disenchanting: %d", "In der Entzauberungs-Warteschlange: %d", "En file de désenchantement : %d", "En la cola de desencantar: %d", "Na fila de desencanto: %d", "В очереди на распыление: %d", "마력 추출 대기: %d", "分解佇列：%d", "In coda per il disincanto: %d", "分解队列：%d" },
}
for key, values in pairs(texts) do
    for index, locale in ipairs(LOCALES) do
        local catalog = addon.strings[locale]
        if not catalog then
            catalog = setmetatable({}, { __index = addon.strings.enUS })
            addon.strings[locale] = catalog
        end
        catalog[key] = values[index]
    end
end
addon.strings.enGB = addon.strings.enGB or addon.strings.enUS
addon.strings.esMX = addon.strings.esMX or addon.strings.esES

local PLAY, PAUSE = "Interface\\TimeManager\\PlayButton", "Interface\\TimeManager\\PauseButton"

local function text(key) return addon.GetText()[key] or addon.strings.enUS[key] end

-- The route the badge speaks of: a running one first, else a paused one; a finished route is not shown.
-- -> state ("active"/"paused"), professionID, skill, target
function rail.guide()
    local tracker = addon.tracker
    if not (tracker and tracker.db) then return end
    local ids = {}
    for id in pairs(tracker.db()) do ids[#ids + 1] = id end
    table.sort(ids)
    local paused
    for _, id in ipairs(ids) do
        local route = tracker.db()[id]
        if type(route) == "table" and (route.state == "active" or route.state == "paused") then
            local info = tracker.evaluate and tracker.evaluate(route)
            if not (info and info.finished) then
                local steps = route.result and route.result.steps
                local last = steps and steps[#steps]
                local target = route.result and route.result.reachableSkill or last and last.newCap
                local found = { route.state, id, info and info.skill, target }
                if route.state == "active" then return found[1], found[2], found[3], found[4] end
                paused = paused or found
            end
        end
    end
    if paused then return paused[1], paused[2], paused[3], paused[4] end
end

-- Distinct open materials of the shopping list (the same lines the list itself shows).
function rail.shopping()
    if not (addon.GetShoppingLines and ForeverCraftShopping) then return 0 end
    local _, sections = addon.GetShoppingLines(ForeverCraftShopping)
    local seen, count = {}, 0
    for _, section in ipairs(sections or {}) do
        for _, itemID in ipairs(section.itemIDs or {}) do
            if not seen[itemID] then seen[itemID] = true; count = count + 1 end
        end
    end
    return count
end

function rail.queue()
    return addon.disenchant and #addon.disenchant.queue or 0
end

-- Tooltip lines for an area, empty when there is nothing to say.
function rail.status(kind)
    local lines = {}
    if kind == "guide" then
        local state, id, skill, target = rail.guide()
        if state then
            lines[1] = text(state == "active" and "railGuideActive" or "railGuidePaused")
            local name = addon.nav and addon.nav.professionName and addon.nav.professionName(id)
            if name and skill and target then lines[2] = text("railGuideLine"):format(name, skill, target)
            elseif name then lines[2] = name end
        end
    elseif kind == "shopping" then
        local count = rail.shopping()
        if count > 0 then lines[1] = text("railShopping"):format(count) end
    elseif kind == "disenchant" then
        local count = rail.queue()
        if count > 0 then lines[1] = text("railQueue"):format(count) end
    end
    return lines
end

-- One badge per tab, created on demand: a small icon or a counter in the lower right corner of the tab.
local function badge(tab)
    if tab.railBadge then return tab.railBadge end
    local frame = CreateFrame("Frame", nil, tab)
    frame:SetFrameLevel(tab:GetFrameLevel() + 6)
    frame:SetSize(24, 24)
    frame:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 2, -2)
    frame.back = frame:CreateTexture(nil, "BACKGROUND")
    frame.back:SetAllPoints()
    frame.back:SetColorTexture(0.05, 0.03, 0.02, 0.85)
    frame.icon = frame:CreateTexture(nil, "ARTWORK")
    frame.icon:SetPoint("TOPLEFT", 2, -2)
    frame.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    frame.count = frame:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    frame.count:SetPoint("CENTER", 0, 0)
    frame:Hide()
    tab.railBadge = frame
    return frame
end

-- shown: nil hides the badge; "play"/"pause" an icon; a number its counter
local function show(tab, value)
    if not tab then return end
    local frame = badge(tab)
    if value == nil or value == 0 then frame:Hide(); return end
    if type(value) == "number" then
        frame.icon:Hide()
        frame.count:SetText(value > 99 and "99+" or tostring(value))
        frame.count:Show()
        frame:SetWidth(value > 9 and 30 or 24)
    else
        frame.count:Hide()
        frame.icon:SetTexture(value == "play" and PLAY or PAUSE)
        frame.icon:Show()
        frame:SetWidth(24)
    end
    frame:Show()
end

function rail.apply()
    local state = rail.guide()
    show(addon.guideTab, state == "active" and "play" or state == "paused" and "pause" or nil)
    show(addon.shoppingTab, addon.shoppingTab and rail.shopping() or nil)
    show(addon.disenchantTab, rail.queue())
end

-- Debounced: a burst of bag or plan events is one recount. Nothing runs while the rail is not on screen.
local pending
function rail.refresh()
    if pending or not C_Timer then return end
    pending = true
    C_Timer.After(0.4, function()
        pending = nil
        local anchor = addon.guideTab or addon.shoppingTab or addon.disenchantTab
        if anchor and anchor:IsVisible() then rail.apply() end
    end)
end

if CreateFrame then
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("BAG_UPDATE_DELAYED")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("SKILL_LINES_CHANGED")
    frame:SetScript("OnEvent", rail.refresh)
end
if addon.tracker then addon.tracker.onChange(rail.refresh) end
if addon.disenchantControl then addon.disenchantControl.onChange(rail.refresh) end
