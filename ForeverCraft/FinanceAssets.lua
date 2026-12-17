local _, addon = ...

-- The wealth statement of the finance window (0.1.225, laid out new in 0.1.229). Layout only: every number comes from
-- addon.assets.overview (Assets.lua), the one wealth calculation. Built by the wealth page; it works outside the
-- auction
-- house, from stored data. Rows that are shown but not part of the sum are marked as such, so the sum can be followed
-- line by line.

local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end

-- id, kind: "money" (copper, may be unknown), "count" (a number), "total"; group: a heading line before the row;
-- info: shown but not part of the total
local ROWS = {
    { heading = "assetsHeadingCash" },
    { id = "money", source = "assetsSrc_money" },
    { id = "bags", source = "assetsSrc_inventory" },
    { id = "bank", source = "assetsSrc_inventory" },
    { heading = "assetsHeadingAuctions" },
    { id = "auctionCount", kind = "count", source = "assetsSrc_auctions", info = true },
    { id = "auctionGross", source = "assetsSrc_auctions", info = true },
    { id = "auctionFee", source = "assetsSrc_auctions", info = true },
    { id = "auctionNet", source = "assetsSrc_auctions" },
    { id = "deposit", source = "assetsSrc_auctions", info = true, extra = true },
    { id = "noBuyout", kind = "flag", source = "assetsSrc_auctions" },
    { id = "unconfirmed", kind = "flag", source = "assetsSrc_auctions" },
    { heading = "assetsHeadingProceeds" },
    { id = "pending", source = "assetsSrc_pending" },
    { id = "mailSold", source = "assetsSrc_mail" },
    { id = "mailOther", source = "assetsSrc_mail" },
    { heading = "assetsHeadingTotal" },
    { id = "total", kind = "total" },
}

function addon.CreateAssetsPane(pane, env)
    local ui, C, money = env.ui, env.colors, env.money
    local box = (env.surface or ui.panel)(pane)
    local title = (not env.noTitle) and ui.sectionHeading(box) or nil
    local view = { rows = {}, notes = {} }
    for index, spec in ipairs(ROWS) do
        local row = CreateFrame("Button", nil, box)
        row.spec = spec
        if spec.heading then
            row.label = ui.text(row, "GameFontNormal", "LEFT", C.gold)
            row.line = row:CreateTexture(nil, "ARTWORK")
            row.line:SetColorTexture(0.57, 0.41, 0.24, 0.5)
            row.line:SetHeight(1)
        else
            row.label = ui.text(
                row,
                spec.kind == "total" and "GameFontNormalLarge" or "GameFontHighlightSmall",
                "LEFT",
                spec.info and C.grey or nil
            )
            row.label:SetWordWrap(true)
            row.value = ui.text(row, spec.kind == "total" and "GameFontNormalLarge" or "GameFontHighlight", "RIGHT")
            row.share = ui.text(row, "GameFontDisableSmall", "RIGHT", C.grey)
            row.detail = ui.text(row, "GameFontDisableSmall", "LEFT", C.grey)
            row.detail:SetWordWrap(true)
            row:SetScript("OnEnter", function(self)
                if not self.tip then
                    return
                end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(self.tipTitle or "", 1, 0.82, 0)
                for _, line in ipairs(self.tip) do
                    GameTooltip:AddLine(line, 1, 1, 1, true)
                end
                GameTooltip:Show()
            end)
            row:SetScript("OnLeave", function()
                GameTooltip:Hide()
            end)
        end
        view.rows[index] = row
    end
    for i = 1, 4 do
        local note = ui.text(box, "GameFontHighlightSmall", "LEFT", C.grey)
        note:SetWordWrap(true)
        view.notes[i] = note
    end

    local function ageText(at)
        if not at or at <= 0 then
            return nil
        end
        return text("assetsUpdated"):format(date("%d.%m. %H:%M", at))
    end

    local function qualityText(state)
        return text("assetsQuality"):format(text("assetsQuality_" .. (state or "unknown")))
    end

    -- value text, value colour, detail line and tooltip lines of one row
    local function describe(spec, data, entry)
        local flags = data.flags
        local tip = { text("assetsTip_" .. spec.id) }
        local valueText, color, count
        color = C.white
        local state, at = entry and entry.state or "unknown", entry and entry.at
        if spec.kind == "flag" then
            count = spec.id == "noBuyout" and flags.noBuyout or flags.unconfirmed
            valueText = tostring(count)
            color = count > 0 and C.gold or C.grey
            state = flags.noAuctionData > 0 and "partial" or "ok"
            if flags.noAuctionData == flags.characters then
                valueText, color, state = text("assetsUnknown"), C.grey, "unknown"
            end
        elseif entry and entry.value ~= nil then
            if spec.kind == "count" then
                valueText = tostring(entry.count)
            else
                valueText = money(entry.value)
            end
            if spec.kind == "total" then
                color = C.gold
            end
            if spec.info then
                color = C.grey
            end
        else
            valueText, color = text("assetsUnknown"), C.grey
            tip[#tip + 1] = text("assetsTipUnknown")
        end
        if spec.id == "total" then
            if data.unknownParts > 0 then
                tip[#tip + 1] = text("assetsTipTotalUnknown"):format(data.unknownParts)
            end
            at = nil
        end
        if entry and spec.id == "pending" and entry.value ~= nil then
            tip[#tip + 1] = text("assetsTipPendingUnconfirmed")
        end
        if spec.id == "auctionNet" and entry and entry.value ~= nil then
            local gross, fee = data.byId.auctionGross, data.byId.auctionFee
            if gross and fee and gross.value and fee.value then
                tip[#tip + 1] =
                    text("assetsTipNetCalc"):format(money(gross.value), money(fee.value), money(entry.value))
            end
        end
        local detail = {}
        local when = ageText(at)
        if when then
            detail[#detail + 1] = when
        end
        if spec.source then
            detail[#detail + 1] = text("assetsSource"):format(text(spec.source))
        end
        if spec.id ~= "total" then
            detail[#detail + 1] = qualityText(state)
        end
        if spec.info and spec.kind ~= "flag" then
            detail[#detail + 1] = text("assetsNotInTotal")
        end
        return valueText, color, table.concat(detail, " · "), tip, state
    end

    local function note(index, key, ...)
        local fontString = view.notes[index]
        fontString:SetText(text(key):format(...))
        fontString:Show()
    end

    local SHARE = 46

    -- Everything is stacked from the top with explicit heights. Returns the height used.
    -- extra: { deposit = { value, known, count } } - figures of the own auctions that are not part of the overview
    function view.update(keys, method, width, extra)
        local data = addon.assets.overview(keys, method)
        local inner = width - 24
        if title and title.SetHeaderText then
            title:SetHeaderText(text("financeSection_wealth"))
        end
        view.data = data
        local y = title and 36 or 6
        for _, row in ipairs(view.rows) do
            local spec = row.spec
            row:ClearAllPoints()
            local hidden = spec.extra and not (extra and extra[spec.id])
            if hidden then
                row:Hide()
            elseif spec.heading then
                row:SetPoint("TOPLEFT", 12, -(y + 6))
                row:SetSize(inner, 20)
                row.label:ClearAllPoints()
                row.label:SetPoint("TOPLEFT")
                row.label:SetWidth(inner)
                row.label:SetText(text(spec.heading))
                row.line:ClearAllPoints()
                row.line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
                row.line:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
                row.tip = nil
                y = y + 30
                row:Show()
            else
                local entry = data.byId[spec.id]
                if spec.extra then
                    local item = extra[spec.id]
                    entry = {
                        value = item.value,
                        state = item.known and item.known < (item.count or 0) and "partial" or "ok",
                        at = item.at,
                        count = item.count,
                    }
                end
                local valueText, color, detail, tip = describe(spec, data, entry)
                row.value:SetText(valueText)
                row.value:SetTextColor(color[1], color[2], color[3])
                local valueWidth = math.ceil(row.value:GetStringWidth() or 0) + 4
                row.value:ClearAllPoints()
                row.value:SetPoint("TOPRIGHT", row, "TOPRIGHT", -SHARE - 6, 0)
                row.value:SetWidth(valueWidth)
                row.share:ClearAllPoints()
                row.share:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -3)
                row.share:SetWidth(SHARE)
                local share = entry
                        and entry.value
                        and data.total > 0
                        and not spec.info
                        and spec.kind ~= "total"
                        and entry.value / data.total
                    or nil
                row.share:SetText(share and ("%.1f %%"):format(share * 100) or "")
                row.label:ClearAllPoints()
                row.label:SetPoint("TOPLEFT")
                row.label:SetWidth(math.max(40, inner - valueWidth - SHARE - 18))
                row.label:SetText(text("assetsRow_" .. spec.id))
                row.detail:ClearAllPoints()
                row.detail:SetPoint("TOPLEFT", row.label, "BOTTOMLEFT", 0, -1)
                row.detail:SetWidth(inner - SHARE - 8)
                row.detail:SetText(detail)
                row.tipTitle, row.tip = text("assetsRow_" .. spec.id), tip
                local height = math.max(18, math.ceil(row.label:GetStringHeight() or 0))
                    + 1
                    + math.ceil(row.detail:GetStringHeight() or 0)
                row:SetPoint("TOPLEFT", 12, -y)
                row:SetSize(inner, height)
                y = y + height + 6
                row:Show()
            end
        end
        -- Notes about what could be counted twice or is not complete
        local index = 0
        for _, fontString in ipairs(view.notes) do
            fontString:Hide()
        end
        local flags = data.flags
        local function push(key, ...)
            index = index + 1
            if index <= #view.notes then
                note(index, key, ...)
            end
        end
        push("assetsNoteFormula")
        if flags.duplicateRisk then
            push("assetsNoteDuplicate")
        end
        if flags.incompleteMail then
            push("assetsNoteMailPartial")
        end
        if flags.noAuctionData > 0 or flags.noMailData > 0 then
            push("assetsNoteNeverRead")
        end
        for position = 1, index do
            local fontString = view.notes[position]
            fontString:ClearAllPoints()
            fontString:SetPoint("TOPLEFT", 12, -(y + 4))
            fontString:SetWidth(inner)
            y = y + math.ceil(fontString:GetStringHeight() or 0) + 6
        end
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", 0, 0)
        box:SetSize(width, y + 8)
        view.box = box
        return y + 8, data
    end
    return view
end
