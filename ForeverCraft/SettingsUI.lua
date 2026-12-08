local _, addon = ...

-- The frame of the settings window, laid out like ForeverGuild's: a wide search field under the title, grouped
-- categories on the left with the chosen page highlighted, a separately scrolling content area on the right, and
-- the version, "Defaults" and "Close" along the bottom. It only builds the skeleton and the search; the pages and
-- their controls stay with Core.lua, which passes what to show in `spec`:
--   spec.categories  { { id, title = key } }          spec.pages  { { cat = id, title = key } }
--   spec.text(key)   translated text                  spec.version  "0.1.x"
--   spec.select(index)  show page `index`
--   spec.entries()   search entries { label, desc, page, pageTitle, target, keywords }
--   spec.hidePages() / spec.restore()                 spec.defaults()  the "Defaults" button was pressed
-- Nothing here depends on ForeverGuild; the look is the same on purpose.

local S = {}
addon.settingsUI = S

local function fontString(parent, template, wrap)
    local text = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    text:SetJustifyH("LEFT")
    text:SetWordWrap(wrap and true or false)
    return text
end
S.fontString = fontString

local function panel(parent, r, g, b)
    local frame = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1 })
    frame:SetBackdropColor(r, g, b, 1)
    frame:SetBackdropBorderColor(0.36, 0.27, 0.19, 1)
    return frame
end

local function matches(entry, words)
    local haystack = ((entry.label or "") .. "\n" .. (entry.desc or "") .. "\n" .. (entry.pageTitle or "") .. "\n"
        .. (entry.keywords or "")):lower()
    for _, word in ipairs(words) do
        if not haystack:find(word, 1, true) then return false end
    end
    return true
end

function S.create(window, spec)
    local ui = { nav = {}, headings = {}, rows = {} }
    S.last = ui -- for tests
    local text = spec.text

    -- search -----------------------------------------------------------------------------------------------------
    local left = ((window.ForeverCraftNav and window.ForeverCraftNav.left) or 62) > 30 and 74 or 14
    local search = CreateFrame("EditBox", nil, window, "InputBoxTemplate")
    ui.search = search
    search:SetPoint("TOPLEFT", left, -34)
    search:SetPoint("TOPRIGHT", -20, -34)
    search:SetHeight(22)
    search:SetAutoFocus(false)
    search:SetTextInsets(20, 22, 0, 0)
    search:SetScript("OnEscapePressed", search.ClearFocus)
    ui.placeholder = fontString(search, "GameFontDisableSmall")
    ui.placeholder:SetPoint("LEFT", 22, 0)
    ui.magnifier = search:CreateTexture(nil, "OVERLAY")
    ui.magnifier:SetSize(14, 14)
    ui.magnifier:SetPoint("LEFT", 4, 0)
    ui.magnifier:SetTexture("Interface/Common/UI-Searchbox-Icon")
    ui.clearSearch = CreateFrame("Button", nil, search)
    ui.clearSearch:SetSize(16, 16)
    ui.clearSearch:SetPoint("RIGHT", -3, 0)
    ui.clearSearch:SetNormalTexture("Interface/FriendsFrame/ClearBroadcastIcon")
    ui.clearSearch:SetHighlightTexture("Interface/FriendsFrame/ClearBroadcastIcon", "ADD")
    ui.clearSearch:Hide()
    ui.clearSearch:SetScript("OnClick", function()
        search:SetText("")
        search:ClearFocus()
    end)
    ui.clearSearch:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(text("searchClearTip"))
        GameTooltip:Show()
    end)
    ui.clearSearch:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- categories -------------------------------------------------------------------------------------------------
    local nav = panel(window, 0.11, 0.08, 0.05)
    ui.panel = nav
    nav:SetPoint("TOPLEFT", 12, -64)
    nav:SetPoint("BOTTOMLEFT", 12, 44)
    nav:SetWidth(204)
    local navScroll = CreateFrame("ScrollFrame", nil, nav, "UIPanelScrollFrameTemplate")
    navScroll:SetPoint("TOPLEFT", 6, -6)
    navScroll:SetPoint("BOTTOMRIGHT", -26, 6)
    local navChild = CreateFrame("Frame", nil, navScroll)
    navChild:SetSize(172, 10)
    navScroll:SetScrollChild(navChild)
    if addon.HideUnusedScrollbar then addon.HideUnusedScrollbar(navScroll) end
    local y = -4
    local rowHeight, icon = 28, 18
    for categoryIndex, category in ipairs(spec.categories) do
        if categoryIndex > 1 then
            -- a rule between the groups
            local rule = addon.ui.divider(navChild)
            rule:SetPoint("TOPLEFT", 6, y - 4)
            rule:SetPoint("TOPRIGHT", -6, y - 4)
            y = y - 10
        end
        local heading = fontString(navChild, "GameFontNormalSmall")
        heading:SetPoint("TOPLEFT", 8, y - 4)
        heading:SetTextColor(0.75, 0.62, 0.40)
        heading.key = category.title
        ui.headings[#ui.headings + 1] = heading
        y = y - 22
        for index, page in ipairs(spec.pages) do
            if page.cat == category.id then
                local control = CreateFrame("Button", nil, navChild)
                control:SetSize(164, rowHeight)
                control:SetPoint("TOPLEFT", 4, y)
                control:SetHighlightTexture("Interface/Buttons/WHITE8X8", "ADD")
                local wash = control:GetHighlightTexture()
                if wash and wash.SetVertexColor then wash:SetVertexColor(0.85, 0.64, 0.33); wash:SetAlpha(0.14) end
                control.active = control:CreateTexture(nil, "BACKGROUND")
                control.active:SetAllPoints()
                control.active:SetColorTexture(0.36, 0.24, 0.10, 0.75)
                control.active:Hide()
                -- the chosen category: a gold bar on the left edge as well as the warmer background
                control.bar = control:CreateTexture(nil, "ARTWORK")
                control.bar:SetPoint("TOPLEFT", 0, 0)
                control.bar:SetPoint("BOTTOMLEFT", 0, 0)
                control.bar:SetWidth(3)
                control.bar:SetColorTexture(1, 0.82, 0.25, 1)
                control.bar:Hide()
                control.icon = control:CreateTexture(nil, "ARTWORK")
                control.icon:SetSize(icon, icon)
                control.icon:SetPoint("LEFT", 10, 0)
                local path = spec.icons and spec.icons[page.title]
                if path then control.icon:SetTexture(path) else control.icon:Hide() end
                control.label = fontString(control, "GameFontHighlight")
                control.label:SetWordWrap(false)
                control.label:SetPoint("LEFT", control.icon, "RIGHT", 8, 0)
                control.label:SetPoint("RIGHT", control, "RIGHT", -4, 0)
                control:SetScript("OnClick", function() ui.go(index) end)
                control:SetScript("OnEnter", function(self)
                    if self.fullName and self.label:GetStringWidth() >= self.label:GetWidth() - 1 then
                        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                        GameTooltip:SetText(self.fullName)
                        GameTooltip:Show()
                    end
                end)
                control:SetScript("OnLeave", function() GameTooltip:Hide() end)
                ui.nav[index] = control
                y = y - rowHeight - 1
            end
        end
        y = y - 4
    end
    navChild:SetHeight(-y + 4)

    -- content ----------------------------------------------------------------------------------------------------
    local content = panel(window, 0.075, 0.06, 0.045)
    ui.content = content
    content:SetPoint("TOPLEFT", nav, "TOPRIGHT", 8, 0)
    content:SetPoint("BOTTOMRIGHT", -12, 44)
    local scroll = CreateFrame("ScrollFrame", nil, content, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 8, -8)
    scroll:SetPoint("BOTTOMRIGHT", -28, 8)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(400, 10)
    scroll:SetScrollChild(child)
    if addon.HideUnusedScrollbar then addon.HideUnusedScrollbar(scroll) end
    scroll:HookScript("OnSizeChanged", function(self)
        child:SetWidth(math.max(200, self:GetWidth() - 4))
        if spec.resized then spec.resized() end
    end)
    ui.scroll, ui.child = scroll, child

    ui.results = CreateFrame("Frame", nil, child)
    ui.results:SetPoint("TOPLEFT")
    ui.results:SetPoint("RIGHT")
    ui.results:Hide()
    ui.noResults = fontString(ui.results, "GameFontHighlight")
    ui.noResults:SetPoint("TOPLEFT", 10, -10)

    -- bottom row: version left, defaults centred, close right (as in ForeverGuild) ---------------------------------
    ui.version = fontString(window, "GameFontDisableSmall")
    ui.version:SetPoint("BOTTOMLEFT", 20, 18)
    ui.close = addon.ui.button(window, {})
    ui.close:SetSize(110, 22)
    ui.close:SetPoint("BOTTOMRIGHT", -16, 12)
    ui.close:SetScript("OnClick", function() window:Hide() end)
    ui.defaults = addon.ui.button(window, {})
    ui.defaults:SetSize(130, 22)
    ui.defaults:SetPoint("BOTTOM", 0, 12)
    ui.defaults:SetScript("OnClick", function() spec.defaults() end)

    -- behaviour --------------------------------------------------------------------------------------------------
    function ui.go(index, target)
        if search:GetText() ~= "" then
            ui.switching = true
            search:SetText("")
            ui.switching = nil
        end
        ui.results:Hide()
        spec.select(index)
        ui.current = index
        for i, control in pairs(ui.nav) do
            control.active:SetShown(i == index)
            control.bar:SetShown(i == index)
            control.icon:SetDesaturated(i ~= index)
            control.label:SetTextColor(i == index and 1 or 0.9, i == index and 0.82 or 0.9, i == index and 0.25 or 0.9)
        end
        scroll:SetVerticalScroll(0)
        if target then ui.reveal(target) end
    end

    -- scrolls a control into view and lights its row up for a moment
    function ui.reveal(target)
        C_Timer.After(0, function()
            local top, base = target:GetTop(), child:GetTop()
            if top and base then
                local range = scroll:GetVerticalScrollRange() or 0
                scroll:SetVerticalScroll(math.max(0, math.min(range, base - top - 40)))
            end
            if not target.glow then
                target.glow = target:CreateTexture(nil, "BACKGROUND")
                target.glow:SetAllPoints()
                target.glow:SetColorTexture(1, 0.82, 0.25, 0.16)
            end
            target.glow:Show()
            C_Timer.After(2.5, function() target.glow:Hide() end)
        end)
    end

    local function runSearch(query)
        query = (query or ""):lower():match("^%s*(.-)%s*$")
        if query == "" then
            ui.results:Hide()
            spec.restore()
            return
        end
        local words = {}
        for word in query:gmatch("%S+") do words[#words + 1] = word end
        spec.hidePages()
        local hits = {}
        for _, entry in ipairs(spec.entries()) do
            if matches(entry, words) then hits[#hits + 1] = entry end
        end
        ui.results:Show()
        for _, row in ipairs(ui.rows) do row:Hide() end
        for index, hit in ipairs(hits) do
            local row = ui.rows[index]
            if not row then
                row = CreateFrame("Button", nil, ui.results)
                row:SetHeight(36)
                row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
                row.title = fontString(row, "GameFontNormal")
                row.title:SetPoint("TOPLEFT", 8, -4)
                row.title:SetPoint("RIGHT", -8, 0)
                row.sub = fontString(row, "GameFontHighlightSmall")
                row.sub:SetPoint("TOPLEFT", 8, -20)
                row.sub:SetPoint("RIGHT", -8, 0)
                row:SetScript("OnClick", function(self) ui.go(self.hit.page, self.hit.target) end)
                ui.rows[index] = row
            end
            row.hit = hit
            row.title:SetText(hit.label or "")
            row.sub:SetText((hit.pageTitle or "") .. (hit.desc and hit.desc ~= "" and ("  ·  " .. hit.desc) or ""))
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -6 - (index - 1) * 38)
            row:SetPoint("RIGHT")
            row:Show()
        end
        ui.noResults:SetShown(#hits == 0)
        local height = math.max(40, #hits * 38 + 12)
        ui.results:SetHeight(height)
        child:SetHeight(height)
        scroll:SetVerticalScroll(0)
    end
    ui.runSearch = runSearch
    search:SetScript("OnTextChanged", function(self)
        ui.placeholder:SetShown(self:GetText() == "")
        ui.clearSearch:SetShown(self:GetText() ~= "")
        if not ui.switching then runSearch(self:GetText()) end
    end)

    -- all visible texts; called whenever the window is (re)shown, so a changed language takes effect
    function ui.setTexts()
        ui.placeholder:SetText(text("setSearch"))
        ui.noResults:SetText(text("setNoResults"))
        for _, heading in ipairs(ui.headings) do heading:SetText(text(heading.key):upper()) end
        for index, page in ipairs(spec.pages) do
            local entry = ui.nav[index]
            if entry then
                -- a long category name takes the smaller font; if it still does not fit, it wraps onto two lines
                -- (the row grows to 36) and the tooltip names it in full
                entry.label:SetFontObject("GameFontHighlight")
                entry.label:SetWordWrap(false)
                entry.label:SetText(text(page.title))
                local room = (entry:GetWidth() or 164) - 10 - 18 - 8 - 4
                if entry.label:GetStringWidth() > room then
                    entry.label:SetFontObject("GameFontHighlightSmall")
                    if entry.label:GetStringWidth() > room then
                        entry.label:SetWordWrap(true)
                        entry.label:SetHeight(entry:GetHeight() - 2)
                    end
                end
                entry.fullName = text(page.title)
            end
        end
        ui.version:SetText("ForeverCraft v" .. spec.version)
        ui.close:SetText(text("setClose"))
        ui.defaults:SetText(text("setDefaults"))
        ui.defaults:SetWidth(math.max(110, ui.defaults:GetFontString():GetStringWidth() + 34))
    end
    return ui
end
