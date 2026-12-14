local _, addon = ...

-- Layout report for display problems (/forevercraft diag, or the button under "Windows & layout"): screen, scales,
-- window and content rectangles and what overlaps or leaves its area. Built only when asked for; nothing is logged.
-- All rectangles are given in UIParent units, so values of differently scaled frames can be compared. The report is
-- in English on purpose: it is meant to be pasted into a bug report.

local D = {}
addon.layoutDiag = D
local W = addon.windows

local function number(value) return value and ("%.1f"):format(value) or "?" end

-- left, bottom, width, height in UIParent units (nil while the frame is not laid out)
function D.rect(frame)
    if not frame or not frame.GetLeft then return nil end
    local left, bottom = frame:GetLeft(), frame:GetBottom()
    local width, height = frame:GetWidth(), frame:GetHeight()
    if not left or not bottom or not width or not height then return nil end
    local base = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
    local factor = (frame.GetEffectiveScale and frame:GetEffectiveScale() or base) / base
    return { left = left * factor, bottom = bottom * factor, width = width * factor, height = height * factor }
end

-- The sides on which inner reaches past outer (tolerance: rounding of the client).
function D.outside(inner, outer)
    local sides = {}
    if inner.left < outer.left - 1 then sides[#sides + 1] = "left" end
    if inner.bottom < outer.bottom - 1 then sides[#sides + 1] = "bottom" end
    if inner.left + inner.width > outer.left + outer.width + 1 then sides[#sides + 1] = "right" end
    if inner.bottom + inner.height > outer.bottom + outer.height + 1 then sides[#sides + 1] = "top" end
    return sides
end

local function rectText(rect)
    if not rect then return "not laid out" end
    return ("x=%s y=%s w=%s h=%s"):format(number(rect.left), number(rect.bottom), number(rect.width),
        number(rect.height))
end

local function shown(frame)
    return type(frame) == "table" and (not frame.IsVisible or frame:IsVisible())
end

function D.lines()
    local lines, problems = {}, {}
    local function add(text, ...) lines[#lines + 1] = select("#", ...) > 0 and text:format(...) or text end

    local getMetadata = C_AddOns and C_AddOns.GetAddOnMetadata
    add("ForeverCraft %s", (getMetadata and getMetadata("ForeverCraft", "Version")) or "?")
    if GetBuildInfo then
        local version, build, _, interface = GetBuildInfo()
        add("Client %s build %s interface %s, locale %s", tostring(version), tostring(build), tostring(interface),
            GetLocale and GetLocale() or "?")
    end
    if GetPhysicalScreenSize then
        local width, height = GetPhysicalScreenSize()
        add("Screen (physical pixels) %s x %s", tostring(width), tostring(height))
    end
    local screen = { left = 0, bottom = 0, width = UIParent:GetWidth(), height = UIParent:GetHeight() }
    add("UIParent (UI units) %s x %s, scale %s", number(screen.width), number(screen.height),
        ("%.4f"):format(UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1))
    add("ForeverCraft scale %s, automatic fit %s, locked %s", number(W.globalScale()), tostring(W.autoFit()),
        tostring(W.isLocked()))

    add("-- windows (chosen scale / applied scale / effective scale)")
    for _, id in ipairs(W.ids()) do
        local frame = W.entry(id).frame
        if frame then
            local width, height = W.savedSize(id)
            local rect = D.rect(frame)
            add("%s [%s] %.2f/%.2f/%.3f saved size %s: %s", id, W.state(id), W.userScale(id),
                frame.GetScale and frame:GetScale() or 1,
                frame.GetEffectiveScale and frame:GetEffectiveScale() or 1,
                width and (width .. "x" .. height) or "-", rectText(rect))
            if rect and shown(frame) then
                local sides = D.outside(rect, screen)
                if #sides > 0 then
                    problems[#problems + 1] = id .. " leaves the screen: " .. table.concat(sides, ", ")
                end
            end
        end
    end

    local parts = addon.ProfessionLayoutFrames and addon.ProfessionLayoutFrames()
    if parts and shown(parts.root) then
        add("-- professions window (scale %.3f)", parts.root.GetScale and parts.root:GetScale() or 1)
        local areas = {}
        for _, entry in ipairs({ { "window", "root", screen }, { "recipe list", "list", "window" },
            { "recipe pane", "form", "window" }, { "description", "description", "recipe pane" },
            { "planner row", "planner", "recipe pane" }, { "skill scale", "skillScale", "recipe pane" },
            { "reagents", "reagents", "recipe pane" }, { "optional reagents", "optional", "recipe pane" },
            { "create button", "create", "window" }, { "navigation rail", "rail", screen } }) do
            local name, key, container = entry[1], entry[2], entry[3]
            local frame = parts[key]
            if shown(frame) then
                local rect = D.rect(frame)
                areas[name] = rect
                add("%s: %s", name, rectText(rect))
                local outer = type(container) == "table" and container or areas[container]
                if rect and outer then
                    local sides = D.outside(rect, outer)
                    if #sides > 0 then
                        problems[#problems + 1] = name .. " reaches past its area: " .. table.concat(sides, ", ")
                    end
                end
            end
        end
        local form = parts.form
        local details, description = form and form.Details, parts.description
        add("details panel: %s, description width %d", not (details and shown(details)) and "hidden"
            or addon.reagentSpace.detailsBusy(details) and "with content" or "empty",
            type(description) == "table" and description.GetWidth and description:GetWidth() or 0)
    else
        add("-- professions window: not open (open a recipe before creating the report)")
    end

    add("-- problems: %d", #problems)
    for _, problem in ipairs(problems) do add(problem) end
    return lines, problems
end

function D.text() return table.concat((D.lines()), "\n") end

local window
function D.show()
    local text = D.text()
    if not window then
        window = CreateFrame("Frame", nil, UIParent, "PortraitFrameTemplate")
        window:SetSize(560, 420)
        window:SetPoint("CENTER")
        window:SetFrameStrata("FULLSCREEN_DIALOG")
        window:SetFrameLevel(600)
        window:SetClampedToScreen(true)
        window:SetMovable(true)
        window:EnableMouse(true)
        window:RegisterForDrag("LeftButton")
        window:SetScript("OnDragStart", window.StartMoving)
        window:SetScript("OnDragStop", window.StopMovingOrSizing)
        addon.ui.brandPortrait(window)
        window.hint = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        window.hint:SetPoint("TOPLEFT", 64, -34)
        window.hint:SetPoint("TOPRIGHT", -16, -34)
        local scroll = CreateFrame("ScrollFrame", nil, window, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 14, -64)
        scroll:SetPoint("BOTTOMRIGHT", -34, 14)
        local edit = CreateFrame("EditBox", nil, scroll)
        edit:SetMultiLine(true)
        edit:SetAutoFocus(false)
        edit:SetFontObject("GameFontHighlightSmall")
        edit:SetWidth(505)
        edit:SetScript("OnEscapePressed", function() window:Hide() end)
        -- read only: typing restores the report
        edit:SetScript("OnTextChanged", function(self, user)
            if user then self:SetText(window.report) end
        end)
        scroll:SetScrollChild(edit)
        window.edit = edit
    end
    window.report = text
    window:SetTitle(addon.HeaderTitle and addon.HeaderTitle(W.text("diagTitle")) or W.text("diagTitle"))
    window.hint:SetText(W.text("diagHint"))
    window.edit:SetText(text)
    local scale = W.fitScale(560, 420, UIParent:GetWidth(), UIParent:GetHeight()) or 1
    window:SetScale(math.min(1, scale))
    window:Show()
    window.edit:SetFocus()
    window.edit:HighlightText()
end
