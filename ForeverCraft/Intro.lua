local _, addon = ...

-- Short, skippable introduction with a real first-time setup: what ForeverCraft does, where the prices come from and
-- what happens when one is missing. It is offered once per account at the first deliberate opening of a ForeverCraft
-- window (settings, shopping list, profession guide) and can be started again under Settings > Introduction & help.
-- Choices are kept in a draft and written only by "Apply" (through the same functions as the price settings);
-- skipping or closing leaves every existing value as it was.

local intro = {}
addon.intro = intro

local STEPS = 4
local SOURCES = { "ForeverCraft", "TSM", "Auctionator", "Auctioneer" }
local INFO = { ForeverCraft = "in2OwnInfo", TSM = "in2TSMInfo", Auctionator = "in2AuctionatorInfo",
    Auctioneer = "in2AuctioneerInfo" }

local frame, step, draft
local offeredThisSession = false

local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end

local function sourceName(source)
    if source == "ForeverCraft" then return text("in2Own") end
    return addon.PriceSourceLabel(source)
end

-- Saved once per account: nil = never shown, "done" or "skipped" afterwards
function intro.state()
    local saved = ForeverCraftDB and ForeverCraftDB.intro
    return type(saved) == "table" and saved.state or nil
end

local function remember(state)
    ForeverCraftDB = ForeverCraftDB or {}
    ForeverCraftDB.intro = { state = state, at = time() }
end

-- the order as the price settings hold it, the draft starts from it
local function currentOrder()
    local order = addon.prices.order()
    local copy = {}
    for index, source in ipairs(order) do copy[index] = source end
    return copy
end

local function available(source)
    return addon.prices.available(source)
end

local function availabilityText(source)
    if source == "ForeverCraft" then return text("inAvailable") end
    return available(source) and text("inAvailable") or text("inMissing")
end

-- Window -------------------------------------------------------------------------------------------------------------
local function build()
    frame = CreateFrame("Frame", "ForeverCraftIntroWindow", UIParent, "PortraitFrameTemplate")
    frame:SetSize(600, 470)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:SetFrameLevel(600)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    addon.ui.brandPortrait(frame)
    if addon.nav and addon.nav.brand then addon.nav.brand(frame) end
    frame:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "ForeverCraftIntroWindow") end

    frame.heading = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    frame.heading:SetPoint("TOPLEFT", 28, -62)
    frame.heading:SetPoint("RIGHT", -28, 0)
    frame.heading:SetJustifyH("LEFT")
    frame.stepText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.stepText:SetPoint("BOTTOMLEFT", 24, 22)

    frame.body = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.body:SetPoint("TOPLEFT", frame.heading, "BOTTOMLEFT", 0, -12)
    frame.body:SetPoint("RIGHT", -28, 0)
    frame.body:SetJustifyH("LEFT")
    frame.body:SetJustifyV("TOP")
    frame.body:SetSpacing(3)

    -- one row per price source: name, availability, one sentence about the price it gives, and an arrow in step 3
    frame.rows = {}
    for index = 1, #SOURCES do
        local row = CreateFrame("Button", nil, frame, "BackdropTemplate")
        row:SetHeight(58)
        row:SetPoint("TOPLEFT", frame.body, "BOTTOMLEFT", 0, -10 - (index - 1) * 62)
        row:SetPoint("RIGHT", frame, "RIGHT", -28, 0)
        row:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1 })
        row:SetBackdropColor(0.16, 0.115, 0.075, 0.96)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        row.name:SetPoint("TOPLEFT", 12, -8)
        row.state = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.state:SetPoint("LEFT", row.name, "RIGHT", 10, 0)
        row.info = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.info:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4)
        row.info:SetPoint("RIGHT", -44, 0)
        row.info:SetJustifyH("LEFT")
        row.info:SetTextColor(0.85, 0.78, 0.66)
        row.up = addon.ui.button(row, {})
        row.up:SetSize(28, 22)
        row.up:SetPoint("RIGHT", -8, 0)
        row.up:SetText("^")
        row:SetScript("OnClick", function(self) intro.choose(self.index) end)
        row.up:SetScript("OnClick", function() intro.moveUp(row.index) end)
        frame.rows[index] = row
    end

    local function button(width)
        local control = addon.ui.button(frame, {})
        control:SetSize(width, 24)
        return control
    end
    frame.skip = button(110)
    frame.skip:SetPoint("BOTTOMLEFT", 20, 46)
    frame.skip:SetScript("OnClick", function() intro.finish("skipped") end)
    frame.next = button(150)
    frame.next:SetPoint("BOTTOMRIGHT", -20, 46)
    frame.back = button(110)
    frame.back:SetPoint("RIGHT", frame.next, "LEFT", -8, 0)
    frame.back:SetScript("OnClick", function() intro.go(step - 1) end)
    frame:SetScript("OnHide", function()
        -- closing with the X counts as skipping; nothing was applied unless "Apply" ran
        if intro.running then intro.running = false remember(intro.state() or "skipped") end
    end)
end

local function paintRows()
    local order = draft.order
    for index, row in ipairs(frame.rows) do
        local source = order[index]
        row.index = index
        row.source = source
        local chosen = step == 2 and index == 1
        row.name:SetText(sourceName(source))
        row.state:SetText("(" .. availabilityText(source) .. ")")
        local on = (source == "ForeverCraft" or available(source))
        row.state:SetTextColor(on and 0.45 or 1, on and 0.85 or 0.5, on and 0.45 or 0.4)
        row.info:SetText(text(INFO[source]))
        row.up:SetShown(step == 3 and index > 1)
        row:SetBackdropBorderColor(chosen and 1 or 0.36, chosen and 0.82 or 0.27, chosen and 0.25 or 0.19, 1)
    end
end

local function render()
    frame.next:SetWidth(150)
    frame.heading:SetText(text("in" .. step .. "Title"))
    frame.stepText:SetText(text("inStep"):format(step, STEPS))
    frame.skip:SetText(text("inSkip"))
    frame.back:SetText(text("inBack"))
    frame.back:SetShown(step > 1 and step < STEPS)
    frame.skip:SetShown(step < STEPS)
    local showRows = step == 2 or step == 3
    for _, row in ipairs(frame.rows) do row:SetShown(showRows) end
    if step == 1 then
        frame.body:SetText(table.concat({ text("in1Flow"), "", text("in1Step1"), text("in1Step2"), text("in1Step3"), "",
            text("in1More") }, "\n"))
        frame.next:SetText(text("inNext"))
    elseif step == 2 then
        frame.body:SetText(text("in2Hint"))
        frame.next:SetText(text("inNext"))
        paintRows()
    elseif step == 3 then
        frame.body:SetText(text("in3Hint"))
        frame.next:SetText(text("inApply"))
        paintRows()
    else
        frame.body:SetText(text("in4Text"))
        frame.next:SetText(text("in4Open"))
        frame.next:SetWidth(220)
        frame.back:SetShown(false)
    end
end

function intro.go(target)
    step = math.max(1, math.min(STEPS, target))
    render()
end

-- step 2: the clicked source becomes the first one; the rest keep their order
function intro.choose(index)
    if step ~= 2 then return end
    local order = draft.order
    local chosen = table.remove(order, index)
    table.insert(order, 1, chosen)
    render()
end

-- step 3: one place up
function intro.moveUp(index)
    if step ~= 3 or index < 2 then return end
    local order = draft.order
    order[index], order[index - 1] = order[index - 1], order[index]
    render()
end

-- the single place that writes: the same setting as Settings > Prices & auction house
function intro.apply()
    addon.prices.setOrder(draft.order)
    if addon.RefreshShoppingPrices then addon.RefreshShoppingPrices() end
end

function intro.finish(state)
    intro.running = false
    remember(state)
    if frame and frame:IsShown() then frame:Hide() end
end

local function advance()
    if step == 1 then
        intro.go(2)
    elseif step == 2 then
        intro.go(3)
    elseif step == 3 then
        intro.apply()
        intro.go(4)
    else
        intro.finish("done")
        if addon.OpenProfessionOverview and addon.OpenProfessionOverview() then return end
        if addon.OpenShopping then addon.OpenShopping() end
    end
end

-- manual = started from the settings: shown again even if it was completed before
function intro.open(manual)
    if InCombatLockdown() then return end
    if not manual and intro.state() then return end
    if not frame then
        build()
        frame.next:SetScript("OnClick", advance)
    end
    draft = { order = currentOrder() }
    intro.running = true
    intro.go(1)
    frame:Show()
end

-- offered at the first deliberate opening of a ForeverCraft window: once per account and session
function intro.maybeOffer()
    if offeredThisSession or intro.state() then return end
    if InCombatLockdown() then return end
    offeredThisSession = true
    C_Timer.After(0.3, function() intro.open(false) end)
end

-- test access
intro.testState = function() return { step = step, draft = draft, frame = frame } end
