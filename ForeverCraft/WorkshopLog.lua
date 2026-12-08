local _, addon = ...
local events = CreateFrame("Frame")
local lastRanks = {}
local refresh

local function week()
    ForeverCraftWorkshopLog = type(ForeverCraftWorkshopLog) == "table" and ForeverCraftWorkshopLog or {}
    local today = date("*t")
    local first = date("%Y%m%d", time({
        year = today.year, month = today.month, day = today.day - 6, hour = 12,
    }))
    for day in pairs(ForeverCraftWorkshopLog) do
        if day < first then ForeverCraftWorkshopLog[day] = nil end
    end
    return ForeverCraftWorkshopLog
end

local function todayLog()
    local days, key = week(), date("%Y%m%d")
    days[key] = days[key] or { recipes = {}, skills = {} }
    return days[key]
end

local function recordRanks()
    local changed = false
    for _, index in pairs({ GetProfessions() }) do
        local name, _, rank, _, _, _, id = GetProfessionInfo(index)
        if name and id and rank then
            local before = lastRanks[id]
            lastRanks[id] = rank
            if before and rank > before then
                local skills = todayLog().skills
                local skill = skills[id] or { gain = 0 }
                skill.name, skill.rank, skill.gain = name, rank, skill.gain + rank - before
                skills[id] = skill
                changed = true
            end
        end
    end
    return changed
end

local function recordCraft(spell)
    if not spell or (issecretvalue and issecretvalue(spell)) then return end
    local info = C_TradeSkillUI.GetRecipeInfo(spell)
    if not info or not info.learned or not info.name or not C_TradeSkillUI.GetProfessionInfoByRecipeID(spell) then return false end
    local recipes = todayLog().recipes
    local entry = recipes[spell] or { count = 0 }
    entry.name, entry.count, entry.last = info.name, entry.count + 1, time()
    recipes[spell] = entry
    return true
end

events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("SKILL_LINES_CHANGED")
events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
events:SetScript("OnEvent", function(_, event, _, _, spell)
    local changed
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        changed = recordCraft(spell)
    else
        changed = recordRanks()
    end
    if changed and refresh then refresh() end
end)

function addon.BuildWorkshopLog(column)
    -- One flow layout from the central rhythm (ui.theme) and the central font roles (ui.FONTS): heading and period
    -- centred as one head group, the statistics left aligned with equal section gaps; the two offer buttons keep their
    -- own fixed place at the bottom edge, so the log's length never moves them. What is left between the last line and
    -- the buttons stays free for the scene.
    local T = addon.ui.theme
    local pad, top, section, lineGap = T.panel.pad, T.window.inset, T.section, T.line
    local function line(role, justify)
        local text = addon.ui.applyFont(column:CreateFontString(nil, "OVERLAY"), role)
        text:SetJustifyH(justify or "LEFT")
        text:SetJustifyV("TOP")
        text:SetWordWrap(true)
        return text
    end
    local heading, period = line("boxTitle", "CENTER"), line("secondaryText", "CENTER")
    local crafted, recipes = line("sectionTitle"), line("standardText")
    local progress, skills = line("sectionTitle"), line("standardText")
    recipes:SetSpacing(lineGap)
    skills:SetSpacing(lineGap)
    local blocks = { heading, period, crafted, recipes, progress, skills }
    local bottom = 0
    local function reflow()
        local width = math.max(60, (column:GetWidth() or 0) - 2 * pad)
        local y = top
        for index, block in ipairs(blocks) do
            block:ClearAllPoints()
            block:SetWidth(width)
            if index > 1 then y = y + ((index == 3 or index == 5) and section or lineGap) end
            block:SetPoint("TOPLEFT", column, "TOPLEFT", pad, -y)
            y = y + math.ceil(block:GetStringHeight() or 0)
        end
        bottom = y
    end

    refresh = function(force)
        if not force and not column:IsVisible() then return end
        local L = addon.GetText()
        local words = L.workshopLog or addon.strings.enUS.workshopLog
        local totals, gains, count = {}, {}, 0
        for day, data in pairs(week()) do
            for id, entry in pairs(data.recipes) do
                local sum = totals[id] or { count = 0, last = 0 }
                sum.count = sum.count + entry.count
                if entry.last >= sum.last then sum.name, sum.last = entry.name, entry.last end
                totals[id] = sum
                count = count + entry.count
            end
            for id, entry in pairs(data.skills) do
                local sum = gains[id] or { gain = 0, day = "" }
                sum.gain = sum.gain + entry.gain
                if day > sum.day then sum.name, sum.rank, sum.day = entry.name, entry.rank, day end
                gains[id] = sum
            end
        end
        local sorted = {}
        for _, entry in pairs(totals) do sorted[#sorted + 1] = entry end
        table.sort(sorted, function(a, b)
            if a.last ~= b.last then return a.last > b.last end
            return a.name < b.name
        end)
        local recent = {}
        for i = 1, math.min(3, #sorted) do
            local entry = sorted[i]
            recent[i] = ("%d × %s"):format(entry.count, entry.name)
        end
        local skillLines = {}
        for _, entry in pairs(gains) do
            skillLines[#skillLines + 1] = ("%s  |cff84d76f+%d|r  (%d)"):format(entry.name, entry.gain, entry.rank)
        end
        table.sort(skillLines)
        heading:SetText(words.title)
        period:SetText(words.period)
        crafted:SetText(words.crafts:format(count))
        recipes:SetText(#recent > 0 and table.concat(recent, "\n") or words.noCrafts)
        progress:SetText(words.progress)
        skills:SetText(#skillLines > 0 and table.concat(skillLines, "\n") or words.noProgress)
        reflow()
    end
    column:HookScript("OnSizeChanged", reflow)
    -- where the text of the card ends (top offset), for the motif below it
    column.textBottom = function() return bottom end
    column.refreshText = function()
        refresh(true)
        if column.layoutMotif then column.layoutMotif() end
    end
end
