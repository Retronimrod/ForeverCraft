local _, addon = ...

-- Adds a compact "vendor vs. auction house vs. disenchant" value summary to the
-- standard item tooltip, using addon.EvaluateItem (Economy.lua). Hooked once via
-- TooltipDataProcessor, which fires for every GameTooltip-driven item display
-- (bags, bank, auction house, character, merchant, loot, chat links, quest rewards,
-- and ForeverCraft's own GameTooltip:SetHyperlink calls), so no per-context wiring
-- is needed. Falls back to doing nothing if the client has no TooltipDataProcessor.

local function iconMarkup(itemID)
    local icon = itemID and C_Item.GetItemIconByID(itemID)
    return icon and ("|T%s:14:14|t "):format(icon) or ""
end

-- A tooltip addon convention: a custom tooltip frame opts out of price-style
-- add-ons (this one included) by naming itself starting with "NotGameTooltip".
local function validTooltip(tooltip)
    if tooltip == GameTooltip or tooltip == ItemRefTooltip then return true end
    if tooltip.IsForbidden and tooltip:IsForbidden() then return false end
    local name = tooltip.GetName and tooltip:GetName()
    return not (name and name:match("^NotGameTooltip"))
end

-- Looks a key up in the active locale, falling back to enUS (same convention as
-- Core.lua's settings panel) so a catalog that has not picked up these new keys yet
-- shows English for them instead of erroring on a nil string.
local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key]
end

-- The lines of one item, as a list { left, right (or nil), r, g, b, wrap, r2, g2, b2 }. Every information is its own
-- switch (TooltipConfig.lua) and is not even computed when it is off. Pure: the preview in the settings uses the same
-- function with sample data.
local function line(list, left, r, g, b, wrap)
    list[#list + 1] = { left = left, r = r, g = g, b = b, wrap = wrap }
end
local function pair(list, left, right, r, g, b)
    list[#list + 1] = { left = left, right = right, r = r, g = g, b = b, r2 = 1, g2 = 1, b2 = 1 }
end

-- an auction net figure says when its fee is only a guess
local function netLabel()
    local label = text("economyNet")
    local status = addon.AuctionCut and select(2, addon.AuctionCut())
    return status == "estimated" and label .. " " .. text("pxFeeEstimated") or label
end

function addon.BuildEconomyLines(evaluation, on, detail)
    local list = {}
    local haveAny = false
    if on("vendor") and evaluation.vendorGross then
        pair(list, text("economyVendor"), GetMoneyString(evaluation.vendorGross), 1, 1, 1)
        haveAny = true
    end

    if on("auction") then
        if evaluation.auctionGross then
            pair(list, text("economyAuction"), GetMoneyString(evaluation.auctionGross), 1, 1, 1)
            if on("net") and evaluation.auctionNet then
                pair(list, "  " .. netLabel(), GetMoneyString(evaluation.auctionNet), 0.75, 0.75, 0.75)
            end
            if on("age") and evaluation.auctionAge then
                line(list, text("economyAge"):format(evaluation.auctionAge), 0.55, 0.55, 0.55)
            end
            haveAny = true
        elseif evaluation.tradeable == false then
            line(list, text("economyNotTradeable"), 0.6, 0.6, 0.6)
        else
            line(list, text("economyAuctionUnknown"), 0.6, 0.6, 0.6)
        end
    end

    if on("disenchant") then
        local disenchant = evaluation.disenchant
        if disenchant and disenchant.canDisenchant == false then
            line(list, text("economyNotDisenchantable"), 0.6, 0.6, 0.6)
        elseif disenchant and disenchant.gross then
            local label = disenchant.source == "empirical"
                and text("economyDisenchantEmpirical"):format(disenchant.sampleSize) or text("economyDisenchant")
            pair(list, label, GetMoneyString(disenchant.gross), 1, 1, 1)
            if on("net") and evaluation.disenchantNet then
                pair(list, "  " .. netLabel(), GetMoneyString(evaluation.disenchantNet), 0.75, 0.75, 0.75)
            end
            if disenchant.source == "empirical" and not disenchant.confident then
                local minimum = addon.GetDisenchantMinimumSample()
                line(list, text("economySmallSample"):format(disenchant.sampleSize, minimum), 0.95, 0.65, 0.35, true)
            end
            if not evaluation.knowsEnchanting then
                line(list, text("economyNoEnchanting"), 0.6, 0.6, 0.6, true)
            end
            haveAny = true
            local hasBreakdown = disenchant.breakdownLines or disenchant.breakdown
            if hasBreakdown and on("breakdown") then
                if detail.show then
                    if disenchant.breakdownLines then
                        for _, entry in ipairs(disenchant.breakdownLines) do line(list, entry, 0.85, 0.85, 0.85) end
                    else
                        for _, material in ipairs(disenchant.breakdown) do
                            local icon = on("icons") and iconMarkup(material.itemID) or ""
                            local name = addon.GetLoadedItemName(material.itemID) or ("#" .. material.itemID)
                            local price = material.unitPrice and GetMoneyString(material.unitPrice)
                                or text("economyUnknown")
                            line(list, ("  %s%.1f x %s (%s)"):format(icon, material.avgQuantity, name, price),
                                0.85, 0.85, 0.85)
                        end
                    end
                else
                    line(list, text("economyHoldForDetail"):format(detail.keyName), 0.55, 0.55, 0.55)
                end
            end
        else
            line(list, text("economyDisenchantUnknown"), 0.6, 0.6, 0.6)
        end
    end

    if on("recommendation") then
        local rec = evaluation.recommendation
        if rec and rec.tie then
            line(list, text("economyTie"), 0.9, 0.9, 0.6)
        elseif rec then
            local names = {
                vendor = text("economyVendor"), auction = text("economyAuction"),
                disenchant = text("economyDisenchant"),
            }
            line(list, text("economyRecommend"):format(names[rec.bestKey] or rec.bestKey), 0.3, 1, 0.3)
            if on("upside") and rec.upside and rec.upside > 0 then
                line(list, text("economyUpside"):format(GetMoneyString(rec.upside)), 0.3, 1, 0.3)
            end
        elseif not haveAny then
            line(list, text("economyNoData"), 0.6, 0.6, 0.6)
        end
    end

    if on("source") and evaluation.auctionSource then
        local label = addon.prices and addon.prices.describe(evaluation.auctionInfo)
            or addon.PriceSourceLabel(evaluation.auctionSource)
        line(list, text("economySource"):format(label), 0.55, 0.55, 0.55)
    end
    return list
end

-- The lines go into a tooltip; heading and spacer only when at least one line is there.
function addon.EmitTooltipLines(tooltip, headingKey, list)
    if #list == 0 then return end
    local config = addon.tooltipConfig
    tooltip:AddLine(" ")
    if not config or config.heading() then tooltip:AddLine(text(headingKey), 1, 0.82, 0) end
    for _, entry in ipairs(list) do
        if entry.right then
            tooltip:AddDoubleLine(entry.left, entry.right, entry.r, entry.g, entry.b, entry.r2, entry.g2, entry.b2)
        elseif entry.wrap then
            tooltip:AddLine(entry.left, entry.r, entry.g, entry.b, true)
        else
            tooltip:AddLine(entry.left, entry.r, entry.g, entry.b)
        end
    end
end

-- A tooltip is rebuilt on every refresh (modifier key, mouse jitter, bag updates). The prices behind it are memoised
-- per
-- second (addon.prices), so the evaluation of one item link is kept for the same second too: same result, no new work.
local evaluated, evaluatedAt = {}, nil
local function evaluate(itemLink)
    local stamp = time() .. ":" .. (addon.prices and addon.prices.revision and addon.prices.revision() or 0)
    if stamp ~= evaluatedAt then evaluated, evaluatedAt = {}, stamp end
    local entry = evaluated[itemLink]
    if entry == nil then
        -- item data that is not loaded yet is not kept for longer than the second
        entry = addon.EvaluateItem(itemLink) or false
        evaluated[itemLink] = entry
    end
    return entry or nil
end

local function addEconomyLines(tooltip, itemLink)
    local config = addon.tooltipConfig
    -- nothing to show: nothing is evaluated (the price lookup is the expensive part)
    if not config.anyOn({ "vendor", "auction", "disenchant", "recommendation" }) then return end
    local perf = addon.perf
    local measuring = perf and perf.begin("tooltip.economy")
    local evaluation = evaluate(itemLink)
    if measuring then perf.finish("tooltip.economy") end
    if not evaluation then return end
    local detail = { show = config.detailShown(), keyName = config.modifierName() }
    addon.EmitTooltipLines(tooltip, "economyHeading", addon.BuildEconomyLines(evaluation, config.on, detail))
end

-- Compact "~<value>" suffix for a list row (Disenchant.lua's bag list), reusing the
-- same wording as the shopping list's market-estimate suffix (Core.lua). Returns ""
-- when there is nothing worth comparing (Materials.lua only exists if available).
function addon.FormatDisenchantRowValue(evaluation)
    local rec = evaluation and evaluation.recommendation
    if not rec or not rec.bestNet then return "" end
    return "   ·   " .. text("marketEstimate"):format(GetMoneyString(rec.bestNet))
end

if TooltipDataProcessor and Enum.TooltipDataType then
    local post = addon.tooltipConfig.guard("economy", function(tooltip)
        -- Some item tooltips (embedded/comparison frames) have no GetItem; skip them.
        if not validTooltip(tooltip) or type(tooltip.GetItem) ~= "function" then return end
        if not addon.tooltipConfig.blockOn() then return end
        local _, link = tooltip:GetItem()
        if link then addEconomyLines(tooltip, link) end
    end)
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, post)
end
