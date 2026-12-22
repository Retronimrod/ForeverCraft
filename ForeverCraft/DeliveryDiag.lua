local _, addon = ...

-- /forevercraft inventorydiag [itemID]: stock and expected deliveries per material (0.1.229 bugfix). Built only when
-- asked for; nothing is logged and no player or mail text is kept. English on purpose: it is meant to be pasted into a
-- bug report. The numbers are the ones the shopping list uses (Materials.lua, Deliveries.lua).

local D = {}
addon.deliveryDiag = D

-- luacheck: globals SlashCmdList
local function ago(seconds)
    if not seconds then return "never" end
    seconds = math.max(0, seconds)
    if seconds < 90 then return ("%d s ago"):format(seconds) end
    if seconds < 5400 then return ("%d min ago"):format(math.floor(seconds / 60)) end
    if seconds < 172800 then return ("%.1f h ago"):format(seconds / 3600) end
    return ("%.1f days ago"):format(seconds / 86400)
end

function D.lines(filter)
    local lines = {}
    local function add(...) lines[#lines + 1] = select("#", ...) > 1 and (...):format(select(2, ...)) or (...) end
    local deliveries = addon.deliveries
    local t = time()
    add("ForeverCraft stock and delivery report")
    if not deliveries then add("the delivery module is not loaded") return lines end
    local s = ForeverCraftPurchases or {}
    local mail = s.mail
    local readState = ""
    if mail then
        readState = mail.complete and ", complete"
            or (", PARTIAL (%d of %d mails)"):format(mail.shown or 0, mail.total or 0)
    end
    add("last mailbox read: %s%s", mail and ago(t - mail.at) or "never", readState)
    add("rules: an unconfirmed expectation counts %d h after the purchase; a complete mailbox read removes what it "
        .. "does not show once the purchase is older than %d min; mail is kept 30 days",
        math.floor(deliveries.EXPECT / 3600), math.floor(deliveries.GRACE / 60))
    local cross = not ForeverCraftDB or ForeverCraftDB.shoppingCrossCharacter ~= false
    add("setting: bank and other characters shown beside the need: %s (never counted as at hand)",
        cross and "on" or "off")

    local rows, byId = {}, {}
    local plan = ForeverCraftShopping
    if plan and addon.GetMaterialRows then
        local ok, list = pcall(addon.GetMaterialRows, plan)
        if ok and type(list) == "table" then
            for _, row in ipairs(list) do byId[row.itemID] = row end
        end
    end
    local ids = {}
    for itemID in pairs(byId) do ids[itemID] = true end
    for key in pairs(s) do if type(key) == "number" then ids[key] = true end end
    for key in pairs(s.stale or {}) do if type(key) == "number" then ids[key] = true end end
    for itemID in pairs(ids) do rows[#rows + 1] = itemID end
    table.sort(rows)

    local shown = 0
    for _, itemID in ipairs(rows) do
        if not filter or filter == itemID then
            shown = shown + 1
            local info = deliveries.info(itemID)
            local plan_ = byId[itemID]
            local name = addon.GetLoadedItemName and addon.GetLoadedItemName(itemID)
                or C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID) or "?"
            local bags = C_Item.GetItemCount(itemID, false) or 0
            local ownBank = 0
            if addon.inventory and addon.inventory.stock then
                local _, bank = addon.inventory.stock(itemID)
                ownBank = bank or 0
            end
            add("item %d (%s)", itemID, name)
            add("  needed by the plan: %s; in bags: %d; in bank: %d (not counted); confirmed in the mailbox: %d; "
                .. "expected: %d; unconfirmed/stale: %d; already arrived since the purchase: %s",
                plan_ and tostring(plan_.total) or "not in the plan", bags, ownBank, info.mail, info.expected,
                info.stale,
                info.arrived and tostring(info.arrived) or "n/a")
            add("  still to buy (calculated): %s", plan_ and tostring(plan_.missing) or "n/a")
            if info.at then
                add("  delivery record: from %s, last mailbox confirmation %s, origin %s", ago(t - info.at),
                    info.seen and ago(t - info.seen) or "none", tostring(info.source or "?"))
            end
            if info.stale > 0 then
                add("  stale: %d recorded %s and not confirmable; NOT subtracted from the need", info.stale,
                    info.staleAt and ago(t - info.staleAt) or "long ago")
            end
            local reason
            if info.mail + info.expected > 0 then
                reason = ("counted: %d confirmed in the mailbox, %d expected (young purchase)"):format(info.mail,
                    info.expected)
            elseif info.stale > 0 then
                reason = "excluded: too old and not seen in the mailbox"
            else
                reason = "nothing recorded"
            end
            add("  %s", reason)
            if info.expected > 0 and mail and mail.complete and info.at and mail.at > info.at + deliveries.GRACE then
                add("  CONTRADICTION: expected pieces although a complete mailbox read after the purchase "
                    .. "does not show them")
            end
            if info.mail + info.expected > 0 and plan_ and bags >= plan_.total then
                add("  note: the bags alone cover the plan; the delivery changes nothing")
            end
        end
    end
    if shown == 0 then
        add(filter and "no record for item %d" or "no materials in the plan and no delivery records", filter)
    end
    return lines
end

function D.text(filter) return table.concat(D.lines(filter), "\n") end

local window
function D.show(filter)
    local text = D.text(filter)
    if not addon.CreateReportWindow then print(text) return end
    if not window then
        window = addon.CreateReportWindow({ width = 640, height = 460 })
        window:SetMovable(true)
        window:RegisterForDrag("LeftButton")
        window:SetScript("OnDragStart", window.StartMoving)
        window:SetScript("OnDragStop", window.StopMovingOrSizing)
    end
    window.setReport("ForeverCraft stock and deliveries", "Select all (Ctrl+A) and copy (Ctrl+C).", text)
    window:Show()
    window.edit:SetFocus()
    window.edit:HighlightText()
end

-- /forevercraft inventorydiag [itemID]: the handler of Core is wrapped, Core itself stays as it is.
if SlashCmdList and SlashCmdList.FOREVERCRAFT then
    local original = SlashCmdList.FOREVERCRAFT
    SlashCmdList.FOREVERCRAFT = function(message, ...)
        local word, rest = (message or ""):lower():match("^%s*(%S*)%s*(%S*)")
        if word == "inventorydiag" then return D.show(tonumber(rest)) end
        return original(message, ...)
    end
end
