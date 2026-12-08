local _, addon = ...

local labels = {
    enUS = {
        open = "Profession guide", back = "Back to recipes", navigation = "Guide topics", other = "Other", training = "Training",
        overview = "Profession guides", backOverview = "Back to overview",
        professions = "Professions", allProfessions = "All professions", neutral = "Both factions", guideTitle = "%s · Training",
        skillOnly = "Requires skill %d.", book = "Buy and read %s.",
        quest = "Complete the quest %s.",
        trainers = "Trainers", requirements = "Requires skill %d and character level %d.",
        firstRank = "Learn the profession from a trainer.",
        trainerOnly = "You learn this rank from a trainer. No book or item required.",
        Horde = "Horde", Alliance = "Alliance",
        names = { "Apprentice", "Journeyman", "Expert", "Artisan" },
    },
    deDE = {
        open = "Berufs-Guide", back = "Zu den Rezepten", navigation = "Guide-Themen", other = "Sonstiges", training = "Ausbildung",
        overview = "Berufs-Guides", backOverview = "Zur Übersicht",
        professions = "Berufe", allProfessions = "Alle Berufe", neutral = "Beide Fraktionen", guideTitle = "%s · Ausbildung",
        skillOnly = "Benötigt Berufsskill %d.", book = "Kaufe und lies „%s“.",
        quest = "Schließe die Quest „%s“ ab.",
        trainers = "Berufslehrer", requirements = "Benötigt Berufsskill %d und Charakterstufe %d.",
        firstRank = "Lerne den Beruf bei einem Berufslehrer.",
        trainerOnly = "Diesen Rang lernst du beim Lehrer. Du brauchst kein Buch oder Item.",
        Horde = "Horde", Alliance = "Allianz",
        names = { "Lehrling", "Geselle", "Experte", "Fachmann" },
    },
}

local function strings()
    local locale = ForeverCraftDB and ForeverCraftDB.language
    return labels[(not locale or locale == "auto") and GetLocale() or locale] or labels.enUS
end

local function box(parent)
    local frame = CreateFrame("Frame", nil, parent)
    local background = frame:CreateTexture(nil, "BACKGROUND")
    background:SetAtlas("Professions-Recipe-Background")
    background:SetAllPoints()
    local border = frame:CreateTexture(nil, "BORDER")
    border:SetAtlas("common-insideframe")
    border:SetAllPoints()
    return frame
end

local function text(parent, font)
    local label = parent:CreateFontString(nil, "OVERLAY", font)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(true)
    return label
end

function addon.AttachProfessionGuide(root, page, closeOtherViews, nativeHeader)
    local toggle = addon.ui.button(page, {})
    local headerSpace = 76
    toggle:SetSize(70 + headerSpace, 28)
    toggle:SetPoint("RIGHT", root, "TOPRIGHT", -16, -49)
    local icon = toggle:CreateTexture(nil, "OVERLAY")
    icon:SetSize(19, 19)
    icon:SetPoint("LEFT", 8, 0)
    icon:SetTexture(addon.ui.ICONS.guides)
    local toggleLabel = toggle:GetFontString()
    toggleLabel:ClearAllPoints()
    toggleLabel:SetPoint("LEFT", icon, "RIGHT", 4, 0)
    toggleLabel:SetPoint("RIGHT", toggle, "RIGHT", -5, 0)
    toggleLabel:SetJustifyH("CENTER")
    toggle:SetFrameLevel(page:GetFrameLevel() + 20)
    toggle:Hide()

    local bookPage = root.BookPage
    if not bookPage then return end
    local overviewToggle = addon.ui.button(root, {})
    overviewToggle:SetSize(134, 21)
    overviewToggle:SetPoint("TOPRIGHT", root, "TOPRIGHT", -66, -3)
    local close = root.CloseButton
    if close then
        overviewToggle:SetFrameStrata(close:GetFrameStrata())
        overviewToggle:SetFrameLevel(close:GetFrameLevel() + 2)
    else
        overviewToggle:SetFrameLevel(root:GetFrameLevel() + 20)
    end
    overviewToggle:Hide()

    local panel = CreateFrame("Frame", nil, root)
    panel:SetPoint("TOPLEFT", root, "TOPLEFT", 10, -73)
    panel:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -10, 8)
    panel:SetFrameStrata("DIALOG")
    panel:SetFrameLevel(page:GetFrameLevel() + 30)
    panel:EnableMouse(true)
    panel:EnableMouseWheel(true)
    panel:Hide()
    local base = panel:CreateTexture(nil, "BACKGROUND")
    base:SetAllPoints()
    base:SetColorTexture(0.09, 0.065, 0.046, 1)

    local left, right = box(panel), box(panel)
    left:SetPoint("TOPLEFT", 3, -3)
    left:SetPoint("BOTTOMLEFT", 3, 3)
    left:SetWidth(213)
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", 7, 0)
    right:SetPoint("BOTTOMRIGHT", -3, 3)
    -- the opened profession's own motif (512x512 tile art, by skill line id), bottom right of the text pane, only in
    -- the room below the text; the navigation list on the left stays plain
    local guideArt = addon.ui.motif(right, nil, { manual = true, variant = "detail" })

    local leftHeading = text(left, "GameFontNormalLarge")
    leftHeading:SetPoint("TOPLEFT", 17, -15)
    local rightHeading = text(right, "GameFontNormalLarge")
    rightHeading:SetPoint("TOPLEFT", 17, -15)

    local scroll = CreateFrame("ScrollFrame", nil, right, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 17, -45)
    scroll:SetPoint("BOTTOMRIGHT", -30, 16)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    local function navigationItem(y)
        local item = CreateFrame("Button", nil, left)
        item:SetPoint("TOPLEFT", 13, y)
        item:SetPoint("TOPRIGHT", -13, y)
        item:SetHeight(28)
        item.trim = item:CreateTexture(nil, "BACKGROUND")
        item.trim:SetAllPoints()
        item.trim:SetColorTexture(0.77, 0.52, 0.22, 1)
        local fill = item:CreateTexture(nil, "ARTWORK")
        fill:SetPoint("TOPLEFT", 1, -1)
        fill:SetPoint("BOTTOMRIGHT", -1, 1)
        fill:SetColorTexture(0.28, 0.17, 0.045, 1)
        item.label = text(item, "GameFontNormal")
        item.label:SetPoint("LEFT", 10, 0)
        return item
    end
    local function navigationHeader(y)
        local heading
        if _G.ProfessionsRecipeListCategoryMixin then
            heading = CreateFrame("Button", nil, left, "ProfessionsRecipeListCategoryTemplate")
            heading:EnableMouse(false)
            heading.RankBar:Hide()
            heading:GetCollapseButton():Hide()
        else
            heading = CreateFrame("Frame", nil, left)
            local label = text(heading, "GameFontNormal")
            label:SetPoint("LEFT", 6, 0)
            function heading:SetHeaderText(value) label:SetText(value) end
        end
        heading:SetHeight(23)
        heading:SetPoint("TOPLEFT", 13, y)
        heading:SetPoint("TOPRIGHT", -13, y)
        return heading
    end
    local professionHeader = navigationHeader(-45)
    local training = navigationItem(-71)
    local otherHeader = navigationHeader(-106)
    local allProfessions = navigationItem(-132)
    local disclosure = text(allProfessions, "GameFontNormal")
    disclosure:SetPoint("RIGHT", -10, 0)
    local guide, recipeGuide, overviewMode, overviewCard, showAll, filter
    local expanded = {}
    local routeView, home, fromHome, openFromHome
    -- The level route is the guide's main view; the training ranks stay one click away.
    local routeButton = addon.ui.button(left, {})
    routeButton:SetPoint("BOTTOMLEFT", 13, 12)
    routeButton:SetPoint("BOTTOMRIGHT", -13, 12)
    routeButton:SetHeight(22)
    local function observe()
        if addon.nav then
            addon.nav.observe("guide")
            addon.nav.observe("native")
        end
    end
    -- The window's own skill bar is hidden as long as the guide is open (the head states the
    -- skill); everywhere else it stays as it is.
    local nativeBarAlpha
    local function hideNativeBar(hide)
        local bar = page.RankBar
        if not bar then return end
        if hide and nativeBarAlpha == nil then
            nativeBarAlpha = bar:GetAlpha()
            bar:SetAlpha(0)
        elseif not hide and nativeBarAlpha ~= nil then
            bar:SetAlpha(nativeBarAlpha)
            nativeBarAlpha = nil
        end
    end
    -- The route uses the same header as the other ForeverCraft pages (disenchanting): the
    -- professions background below the title bar, the window's portrait on top of it.
    -- (the shared context band's art; the guide's own header controls lie above it)
    local guideBand = addon.ui.contextBand(root, nativeHeader)
    local headerArt = guideBand.art
    -- the window's own page lies behind the header and is faded out meanwhile
    local pageAlphas
    local function ownHeader(show)
        headerArt:SetShown(show)
        -- the guide's mark and name in the band, like every other ForeverCraft module
        -- (Set replaces icon, title, subtitle and info together: nothing of the previous view stays behind)
        if show then
            local L = addon.GetText()
            guideBand.Set({ icon = addon.ui.ICONS.guides,
                title = L.navGuides or addon.strings.enUS.navGuides,
                subtitle = home and home:IsShown() and home.subtitle and home.subtitle() or nil })
        end
        if show and not pageAlphas then
            pageAlphas = {}
            for _, nativePage in ipairs(root.Pages or { page }) do
                if nativePage ~= bookPage then
                    pageAlphas[nativePage] = nativePage:GetAlpha()
                    nativePage:SetAlpha(0)
                end
            end
        elseif not show and pageAlphas then
            for nativePage, alpha in pairs(pageAlphas) do nativePage:SetAlpha(alpha) end
            pageAlphas = nil
        end
    end
    local function placePanel(route)
        panel:SetPoint("TOPLEFT", root, "TOPLEFT", 10, route and -72 or overviewMode and -48 or -73)
    end
    local function showRoute(show)
        placePanel(show)
        if home then home:SetShown(false) end
        ownHeader(show)
        -- the route view names its profession, skill and target itself in the band area: the band keeps only its
        -- background there, so no second icon or title lies under the route's own
        if show then guideBand.Set({}) end
        left:SetShown(not show)
        right:SetShown(not show)
        if routeView then routeView:SetShown(show) end
        observe()
    end
    -- The start page of the guides: professions, started routes, progress.
    local function showHome()
        placePanel(true)
        left:SetShown(false)
        right:SetShown(false)
        if routeView then routeView:SetShown(false) end
        home = home or addon.BuildGuideHome(panel, function(id) openFromHome(id) end)
        addon.guideHome = home
        home:Show()
        ownHeader(true)
        home.Refresh()
        observe()
    end
    -- The trainer overview, optionally for one profession rank only.
    local function showTrainers(professionID, cap)
        showRoute(false)
        local wanted = professionID and addon.professionGuides[professionID]
        filter = nil
        if wanted then
            guide, expanded = wanted, { [1] = true }
            for index, rank in ipairs(wanted.ranks) do
                if rank.cap == cap then
                    expanded, filter = { [index] = true }, { guide = wanted, index = index, cap = cap }
                end
            end
        end
        if addon.RefreshTrainerView then addon.RefreshTrainerView() end
    end
    local function buildRoute()
        if not routeView then
            routeView = addon.BuildRouteView(panel, showTrainers)
        end
        return routeView
    end
    local function openRoute()
        if not addon.BuildRouteView then return end
        buildRoute()
        showRoute(true)
        routeView.Open(not overviewMode and recipeGuide and recipeGuide.id or nil)
    end
    routeButton:SetScript("OnClick", openRoute)
    local sections, professions = {}, {}
    local trainingGuideIDs = {171, 186, 185, 129, 356, 202, 182, 393, 165, 164, 197, 333}

    local function trainerDetails(L, rank)
        local source = rank.source or guide.trainers[rank.trainers]
        local language = L == labels.deDE and 2 or 1
        local lines = {}
        if rank.requiresSkill then
            lines[1] = rank.requiresLevel and L.requirements:format(rank.requiresSkill, rank.requiresLevel)
                or L.skillOnly:format(rank.requiresSkill)
        end
        if source.item then
            lines[#lines + 1] = L.book:format(source.item[language])
        elseif source.quest then
            lines[#lines + 1] = L.quest:format(source.quest[language])
        else
            lines[#lines + 1] = rank.requiresSkill and L.trainerOnly or L.firstRank
        end
        local faction = UnitFactionGroup("player") == "Horde" and "Horde" or "Alliance"
        local other = faction == "Horde" and "Alliance" or "Horde"
        for _, side in ipairs({ faction, other, "Neutral" }) do
            if source[side] then
                lines[#lines + 1] = ""
                lines[#lines + 1] = "|cffffd100" .. (side == "Neutral" and L.neutral or L[side]) .. "|r"
                for _, trainer in ipairs(source[side]) do
                    local place = trainer[language + 1]
                    local coordinates = trainer[4] and (" · " .. trainer[4]) or ""
                    lines[#lines + 1] = trainer[1] .. " — " .. place .. coordinates
                end
            end
        end
        if source.note then
            lines[#lines + 1] = ""
            lines[#lines + 1] = source.note[language]
        end
        return table.concat(lines, "\n")
    end

    local function refreshDetails(resetScroll)
        if not guide then return end
        local L = strings()
        local language = L == labels.deDE and 2 or 1
        leftHeading:SetText(overviewMode and L.professions or L.navigation)
        professionHeader:SetShown(not overviewMode)
        otherHeader:SetShown(not overviewMode)
        if recipeGuide then professionHeader:SetHeaderText(recipeGuide.names[language]) end
        otherHeader:SetHeaderText(L.other)
        training:SetShown(not overviewMode)
        training.label:SetText(L.training)
        allProfessions:SetShown(not overviewMode)
        allProfessions.label:SetText(L.allProfessions)
        disclosure:SetText(showAll and "-" or "+")
        routeButton:SetShown(addon.BuildRouteView ~= nil)
        routeButton:SetText(addon.GetText().gdTitle or addon.strings.enUS.gdTitle)
        rightHeading:SetText((overviewMode or guide ~= recipeGuide)
            and L.guideTitle:format(guide.names[language]) or L.trainers)
        toggle:SetText(overviewMode and L.open or L.back)
        overviewToggle:SetText(overviewMode and L.backOverview or L.overview)
        for index, control in ipairs(professions) do
            control:SetShown(showAll == true)
            local y = (overviewMode and -46 or -164) - (index - 1) * (overviewMode and 26 or 23)
            control:SetPoint("TOPLEFT", overviewMode and 13 or 24, y)
            control:SetPoint("TOPRIGHT", -13, y)
            local active = guide == control.guide
            control.label:SetText(control.guide.names[language])
            control.label:SetTextColor(1, active and 0.83 or 0.77, active and 0.33 or 0.53)
            control.selection:SetShown(active)
        end

        if filter and filter.guide ~= guide then filter = nil end
        content:SetWidth(math.max(1, scroll:GetWidth()))
        local y = 0
        for index, section in ipairs(sections) do
            local rank = guide.ranks[index]
            if filter and index ~= filter.index then rank = nil end
            local heading, details = section.heading, section.details
            local open = rank ~= nil and expanded[index] == true
            heading:SetShown(rank ~= nil)
            details:SetShown(open)
            if rank then
                local title = ("%d–%d  %s"):format(rank.minimum, rank.cap, L.names[index])
                if heading.SetHeaderText then
                    heading:SetHeaderText(title)
                    heading:UpdateCollapsedState(not open)
                else
                    heading:SetText(title .. (open and "  -" or "  +"))
                end
                heading:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
                heading:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -y)
                y = y + heading:GetHeight() + 5
                if open then
                    details:SetPoint("TOPLEFT", content, "TOPLEFT", 8, -y)
                    details:SetPoint("TOPRIGHT", content, "TOPRIGHT", -8, -y)
                    if filter and addon.guide then
                        local own = addon.recipeBook.professionRanks(guide.id, UnitFactionGroup("player"))
                        local info = addon.guide.rankInfo(guide.id, { cap = rank.cap, rank = own[index] })
                        details:SetText(table.concat(addon.guide.rankLines(info), "\n"))
                    else
                        details:SetText(trainerDetails(L, rank))
                    end
                    y = y + details:GetStringHeight() + 13
                end
            end
        end
        if addon.nav then addon.nav.observe("guide") end
        content:SetHeight(math.max(1, y))
        local scrollBar = scroll.ScrollBar
        if scrollBar then scrollBar:SetShown(y > scroll:GetHeight()) end
        if resetScroll then scroll:SetVerticalScroll(0) end
        guideArt.Set(not overviewMode and guide.id or nil, "detail")
        local paneHeight = right:GetHeight() or 0
        guideArt.Layout(right:GetWidth(), paneHeight, { free = paneHeight - 45 - y - 8 })
    end

    function addon.RefreshTrainerView() refreshDetails(true) end

    for index = 1, #labels.enUS.names do
        local template = _G.ProfessionsRecipeListCategoryMixin
            and "ProfessionsRecipeListCategoryTemplate" or "UIPanelButtonTemplate"
        local heading = CreateFrame("Button", nil, content, template)
        heading:SetHeight(25)
        if heading.RankBar then heading.RankBar:Hide() end
        local details = text(content, "GameFontHighlight")
        local function toggleRank()
            expanded[index] = not expanded[index]
            refreshDetails()
        end
        heading:SetScript("OnClick", toggleRank)
        if heading.GetCollapseButton then
            -- The native glyph can consume clicks without forwarding them to the header.
            local hitArea = CreateFrame("Button", nil, heading)
            hitArea:SetPoint("TOPRIGHT")
            hitArea:SetPoint("BOTTOMRIGHT")
            hitArea:SetWidth(28)
            hitArea:SetFrameLevel(heading:GetFrameLevel() + 5)
            hitArea:SetScript("OnClick", toggleRank)
        end
        sections[index] = { heading = heading, details = details }
    end

    for index, id in ipairs(trainingGuideIDs) do
        local control = CreateFrame("Button", nil, left)
        control.guide = addon.professionGuides[id]
        control:SetHeight(22)
        control:SetPoint("TOPLEFT", 13, -46 - (index - 1) * 26)
        control:SetPoint("TOPRIGHT", -13, -46 - (index - 1) * 26)
        control.selection = control:CreateTexture(nil, "BACKGROUND")
        control.selection:SetAllPoints()
        control.selection:SetColorTexture(0.28, 0.17, 0.045, 0.92)
        local highlight = control:CreateTexture(nil, "HIGHLIGHT")
        highlight:SetAllPoints()
        highlight:SetColorTexture(0.78, 0.51, 0.20, 0.18)
        control.label = text(control, "GameFontNormal")
        control.label:SetPoint("LEFT", 10, 0)
        control:SetScript("OnClick", function()
            guide = control.guide
            expanded = { [1] = true }
            refreshDetails(true)
        end)
        professions[index] = control
    end

    allProfessions:SetScript("OnClick", function()
        showAll = not showAll
        refreshDetails()
    end)
    training:SetScript("OnClick", function()
        filter = nil
        guide = recipeGuide
        expanded = { [1] = true }
        refreshDetails(true)
    end)
    scroll:HookScript("OnSizeChanged", function()
        if panel:IsShown() then refreshDetails() end
    end)

    local recipeAlpha, overviewAlpha
    local updateButtons
    panel:SetScript("OnShow", function()
        hideNativeBar(true)
        updateButtons()
        observe()
        panel:SetPoint("TOPLEFT", root, "TOPLEFT", 10, overviewMode and -48 or -73)
        ownHeader((routeView ~= nil and routeView:IsShown()) or (home ~= nil and home:IsShown()))
        if overviewMode then
            overviewAlpha = bookPage:GetAlpha()
            bookPage:SetAlpha(0)
            addon.QueueProfessionLayout()
        else
            recipeAlpha = page.SchematicForm:GetAlpha()
            page.SchematicForm:SetAlpha(0)
        end
    end)
    panel:SetScript("OnHide", function()
        ownHeader(false)
        hideNativeBar(false)
        filter = nil
        C_Timer.After(0, function() updateButtons() end)
        observe()
        if overviewAlpha ~= nil then
            bookPage:SetAlpha(overviewAlpha)
            overviewAlpha = nil
            addon.QueueProfessionLayout()
        end
        if recipeAlpha ~= nil then
            page.SchematicForm:SetAlpha(recipeAlpha)
            recipeAlpha = nil
        end
    end)

    local activeRecipeGuide

    local function positionOverviewToggle()
        overviewToggle:ClearAllPoints()
        if overviewCard and not overviewMode then
            overviewToggle:SetPoint("BOTTOM", overviewCard, "BOTTOM", 0, 13)
        else
            overviewToggle:SetPoint("TOPRIGHT", root, "TOPRIGHT", -66, -3)
        end
    end

    -- While a guide is open the title bar's arrows and path replace these buttons.
    updateButtons = function()
        local open = panel:IsShown()
        toggle:SetShown(activeRecipeGuide ~= nil and not open)
        -- 0.1.182: no button in the title bar any more; the rail's guide tab opens the start page. Only the
        -- button on the profession window's overview card remains.
        overviewToggle:SetShown(bookPage:IsVisible() and not open and overviewCard ~= nil and not overviewMode)
        if addon.nav then addon.nav.refresh() end
    end

    function addon.IsGuideOpen() return panel:IsShown() end

    -- Room the title bar path has to leave at the right.
    function addon.GetTitleBarInset()
        return 58
    end

    function addon.SetProfessionGuideOverviewCard(card)
        overviewCard = card
        positionOverviewToggle()
    end

    function addon.GetProfessionGuideHeaderSpace()
        return activeRecipeGuide and headerSpace or 0
    end

    function addon.CloseProfessionGuide()
        panel:Hide()
        if home then home:Hide() end
        fromHome = nil
        overviewMode = nil
        positionOverviewToggle()
        local L = strings()
        toggle:SetText(L.open)
        overviewToggle:SetText(L.overview)
        updateButtons()
    end

    function addon.RefreshProfessionGuide()
        local info = page:IsVisible() and Professions.GetProfessionInfo()
        local id = info and (info.parentProfessionID or info.professionID)
        local active = id and addon.professionGuides[id]
        if activeRecipeGuide ~= active then
            if not overviewMode then addon.CloseProfessionGuide() end
            activeRecipeGuide = active
            addon.QueueProfessionLayout()
        end
        updateButtons()
        if overviewMode and not bookPage:IsVisible() then addon.CloseProfessionGuide() end
        if panel:IsShown() then
            refreshDetails()
        else
            local L = strings()
            toggle:SetText(L.open)
            overviewToggle:SetText(L.overview)
        end
    end

    toggle:SetScript("OnClick", function()
        if panel:IsShown() then addon.CloseProfessionGuide(); return end
        if not activeRecipeGuide or InCombatLockdown() then return end
        closeOtherViews()
        recipeGuide = activeRecipeGuide
        guide = recipeGuide
        showAll = false
        expanded = { [1] = true }
        panel:Show()
        refreshDetails(true)
        openRoute()
    end)
    overviewToggle:SetScript("OnClick", function()
        if panel:IsShown() then addon.CloseProfessionGuide(); return end
        if InCombatLockdown() then return end
        closeOtherViews()
        overviewMode = true
        showAll = true
        positionOverviewToggle()
        guide = addon.professionGuides[197]
        expanded = { [1] = true }
        panel:Show()
        refreshDetails(true)
        openRoute()
    end)
    -- Opens the guide in a given state: from the history or from a part of the path.
    local function openGuide(state)
        if InCombatLockdown() or not root:IsShown() then return false end
        if addon.intro then addon.intro.maybeOffer() end
        local wanted = state.profession and addon.professionGuides[state.profession]
        local own = wanted and activeRecipeGuide == wanted and page:IsVisible()
        local overview = state.overview or not own or false
        if panel:IsShown() and (overviewMode or false) ~= overview then addon.CloseProfessionGuide() end
        fromHome = state.fromHome or state.view == "home" or nil
        if not panel:IsShown() then
            closeOtherViews()
            overviewMode = overview or nil
            recipeGuide = activeRecipeGuide or wanted or addon.professionGuides[197]
            showAll = overview
            guide, expanded = wanted or recipeGuide, { [1] = true }
            positionOverviewToggle()
            panel:Show()
            refreshDetails(true)
        end
        if state.view == "home" then
            showHome()
        elseif state.view == "training" then
            showTrainers(state.profession, state.cap)
        else
            buildRoute()
            showRoute(true)
            routeView.NavLoad(state.profession, state.data)
        end
        return true
    end
    addon.OpenProfessionGuide = openGuide
    openFromHome = function(id)
        openGuide({ profession = id, fromHome = true, data = { profession = id } })
    end
    function addon.OpenProfessionOverview() return openGuide({ overview = true }) end

    -- Own tab in the navigation rail: the same guide, opened for the profession that matters.
    local function wantedProfession()
        local last = addon.guide and addon.guide.settings().lastProfession
        local routes = addon.tracker and addon.tracker.db() or {}
        if last and routes[last] then return last end
        local active = {}
        for id in pairs(routes) do active[#active + 1] = id end
        table.sort(active)
        if active[1] then return active[1] end
        return last or activeRecipeGuide and activeRecipeGuide.id
    end
    function addon.OpenGuideTab()
        return openGuide({ profession = wantedProfession(), view = "home" })
    end
    if root.ProfessionsOverviewTab and not addon.guideTab then
        local tab = CreateFrame("Frame", nil, root, "LargeSideTabButtonTemplate")
        addon.guideTab = tab
        tab.fillToInterior = true
        tab:SetFrameStrata("DIALOG")
        tab.Icon:SetTexture(addon.ui.ICONS.guides)
        tab.SelectedTexture:Hide()
        local click = CreateFrame("Button", nil, tab)
        click:SetAllPoints()
        click:SetScript("OnClick", function()
            if InCombatLockdown() then return end
            if panel:IsShown() and (routeView and routeView:IsShown() or home and home:IsShown()) then
                addon.CloseProfessionGuide()
                return
            end
            addon.OpenGuideTab()
        end)
        click:SetScript("OnEnter", function(self)
            local L, fallback = addon.GetText(), addon.strings.enUS
            addon.ui.navTooltip(self, L.navGuides or fallback.navGuides, L.navGuidesDesc or fallback.navGuidesDesc,
                nil, nil, addon.rail and addon.rail.status("guide"))
        end)
        click:SetScript("OnLeave", function() GameTooltip:Hide() end)
        local unchecked
        panel:HookScript("OnShow", function()
            tab.SelectedTexture:Show()
            for _, nativeTab in ipairs({ root.ProfessionsOverviewTab, unpack(root.rightProfessionTabs or {}) }) do
                if nativeTab:GetID() == root.selectedGamepadTabID then
                    unchecked = nativeTab
                    nativeTab:SetChecked(false)
                    break
                end
            end
        end)
        panel:HookScript("OnHide", function()
            tab.SelectedTexture:Hide()
            if unchecked and unchecked:GetID() == root.selectedGamepadTabID then unchecked:SetChecked(true) end
            unchecked = nil
        end)
    end

    if addon.nav then
        addon.nav.register("guide", {
            capture = function()
                if not panel:IsShown() then return end
                if home and home:IsShown() then
                    return { key = "guide:home", view = "home", overview = overviewMode or false, fromHome = true }
                end
                if routeView and routeView:IsShown() then
                    local data = routeView.NavState()
                    if not data then return end
                    return { key = "guide:" .. data.profession .. ":" .. data.tab,
                        view = "route", profession = data.profession, overview = overviewMode or false, data = data,
                        fromHome = fromHome }
                end
                if not guide then return end
                return { key = "guide:training:" .. guide.id .. ":" .. tostring(filter and filter.cap or ""),
                    view = "training", profession = guide.id, overview = overviewMode or false,
                    cap = filter and filter.cap, fromHome = fromHome }
            end,
            restore = openGuide,
            path = function(state)
                local nav = addon.nav
                local function route(tab)
                    openGuide({ profession = state.profession, overview = state.overview,
                        data = { profession = state.profession, tab = tab or "route" } })
                end
                local function home_()
                    openGuide({ view = "home", profession = state.profession, overview = state.overview })
                end
                if state.view == "home" then
                    return { { label = nav.text("navGuides"), go = home_ }, { label = nav.text("navOverview") } }
                end
                if state.fromHome then
                    local entered = { { label = nav.text("navGuides"), go = home_ },
                        { label = nav.professionName(state.profession), go = function() route() end } }
                    local at = state.data and state.data.tab
                    if state.view == "training" then entered[3] = { label = nav.text("gdRankTrainers") }
                    elseif at == "materials" then entered[3] = { label = nav.text("gdTabMaterials") } end
                    return entered
                end
                local path = { { label = nav.text("navProfessions"), go = addon.OpenProfessionOverview },
                    { label = nav.professionName(state.profession), go = function()
                        addon.CloseProfessionGuide()
                    end },
                    { label = nav.text("navGuide"), go = route } }
                local tab = state.data and state.data.tab
                if state.view == "training" then path[4] = { label = nav.text("gdRankTrainers") }
                elseif tab == "materials" then path[4] = { label = nav.text("gdTabMaterials") } end
                return path
            end,
        })
    end

    bookPage:HookScript("OnShow", addon.RefreshProfessionGuide)
    bookPage:HookScript("OnHide", function()
        if overviewMode then addon.CloseProfessionGuide() end
        overviewToggle:Hide()
    end)
    page:HookScript("OnShow", addon.RefreshProfessionGuide)
    page:HookScript("OnHide", addon.RefreshProfessionGuide)
    if page.Refresh then hooksecurefunc(page, "Refresh", addon.RefreshProfessionGuide) end
    root:HookScript("OnShow", function()
        C_Timer.After(0, addon.RefreshProfessionGuide)
    end)
    root:HookScript("OnHide", addon.CloseProfessionGuide)
    addon.RefreshProfessionGuide()
end
