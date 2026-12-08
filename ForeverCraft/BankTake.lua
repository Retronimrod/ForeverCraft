-- Takes what the shopping and farming list still lacks out of the opened bank. Only a click
-- of the player starts it; nothing happens when the bank is merely opened. The pieces are
-- moved with the client's container functions (as bag addons do it), one stack part after
-- the other, and the next one only after the bags show the previous one.
local _, addon = ...
local take = {}
addon.bankTake = take

local TICK, PATIENCE = 0.2, 25 -- five seconds for the client to confirm a move

local listeners = {}
local job

local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end

local function say(message)
    print("ForeverCraft: " .. message)
end

function take.onChange(callback) listeners[#listeners + 1] = callback end

local queued
local function changed()
    if queued then return end
    queued = true
    C_Timer.After(0.2, function()
        queued = false
        for _, callback in ipairs(listeners) do callback() end
    end)
end

function take.isOpen()
    return addon.inventory ~= nil and addon.inventory.isBankOpen()
end

function take.running()
    return job ~= nil
end

-- Stacks of an item in the character's bank, read live. -> list, total pieces
local function bankStacks(itemID)
    local stacks, total = {}, 0
    for _, bag in ipairs(addon.inventory.bankTabIDs()) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == itemID then
                local count = info.stackCount or 1
                stacks[#stacks + 1] = { bag = bag, slot = slot, count = count, locked = info.isLocked }
                total = total + count
            end
        end
    end
    return stacks, total
end

function take.available(itemID)
    if not take.isOpen() then return 0 end
    local _, total = bankStacks(itemID)
    return total
end

-- {[itemID] = pieces} of the whole bank in one pass; empty while it is closed.
function take.counts()
    local counts = {}
    if not take.isOpen() then return counts end
    for _, bag in ipairs(addon.inventory.bankTabIDs()) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then counts[info.itemID] = (counts[info.itemID] or 0) + (info.stackCount or 1) end
        end
    end
    return counts
end

local function deepCopy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, entry in pairs(value) do result[key] = deepCopy(entry) end
    return result
end

-- {[itemID] = pieces} not covered by the bags: the shopping list together with the open rest
-- of every active guide route. Worked out on a copy, so a route that is already in the list
-- is not counted twice and the list itself is not touched.
function take.needs()
    local plan = deepCopy(ForeverCraftShopping or {})
    local tracker = addon.tracker
    if tracker and addon.PlanRoute then
        local locked = addon.craft and addon.craft.IsLocked
        for _, route in pairs(tracker.db()) do
            local info = route.state == "active" and tracker.evaluate(route)
            if info then addon.PlanRoute(plan, (tracker.remaining(route, info)), nil, locked, "both") end
        end
    end
    local needs = {}
    if not next(plan) then return needs end
    local _, sections = addon.GetShoppingLines(plan)
    for _, section in ipairs(sections) do
        for index, itemID in ipairs(section.itemIDs) do
            needs[itemID] = (needs[itemID] or 0) + section.quantities[index]
        end
    end
    return needs
end

-- What one click on "take all" would do.
-- -> { amounts = {[itemID] = pieces}, kinds, total, covered, positions, rest }
function take.summary()
    local result = { amounts = {}, kinds = 0, total = 0, covered = 0, positions = 0, rest = 0 }
    if not take.isOpen() then return result end
    local counts = take.counts()
    for itemID, needed in pairs(take.needs()) do
        local amount = math.min(needed, counts[itemID] or 0)
        result.positions = result.positions + 1
        result.rest = result.rest + needed - amount
        if amount > 0 then
            result.amounts[itemID] = amount
            result.kinds, result.total = result.kinds + 1, result.total + amount
            if amount == needed then result.covered = result.covered + 1 end
        end
    end
    return result
end

-- Bags that may hold the item: general ones, and special ones of its family.
local function fits(bag, itemID)
    local free, family = 0, 0
    if C_Container.GetContainerNumFreeSlots then free, family = C_Container.GetContainerNumFreeSlots(bag) end
    if not family or family == 0 then return true, free end
    local own = C_Item.GetItemFamily and C_Item.GetItemFamily(itemID)
    return own ~= nil and bit.band(own, family) ~= 0, free
end

-- A started stack of the item first, else an empty slot. -> bag, slot, room
local function destination(itemID)
    local size = C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(itemID)
    local bags = {}
    for bag = 0, NUM_BAG_SLOTS do bags[#bags + 1] = bag end
    if Enum.BagIndex and Enum.BagIndex.ReagentBag then bags[#bags + 1] = Enum.BagIndex.ReagentBag end
    local emptyBag, emptySlot
    for _, bag in ipairs(bags) do
        if fits(bag, itemID) then
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if not info then
                    if not emptyBag then emptyBag, emptySlot = bag, slot end
                elseif size and info.itemID == itemID and not info.isLocked and (info.stackCount or 1) < size then
                    return bag, slot, size - (info.stackCount or 1)
                end
            end
        end
    end
    if emptyBag then return emptyBag, emptySlot, size or math.huge end
end

local function cursorBusy()
    return GetCursorInfo ~= nil and GetCursorInfo() ~= nil
end

-- One transfer. -> true once both halves were accepted
local function move(source, amount, bag, slot)
    local ok = pcall(function()
        if amount < source.count then C_Container.SplitContainerItem(source.bag, source.slot, amount)
        else C_Container.PickupContainerItem(source.bag, source.slot) end
    end)
    if not ok or not cursorBusy() then return false end
    ok = pcall(C_Container.PickupContainerItem, bag, slot)
    -- whatever is still on the cursor is ours: put it back where it came from
    if not ok or cursorBusy() then ClearCursor(); return false end
    return true
end

local function refresh()
    local inventory = addon.inventory
    if inventory.scanBags then inventory.safe(inventory.scanBags) end
    if inventory.scanBank then inventory.safe(inventory.scanBank) end
    if addon.tracker and addon.tracker.queue then addon.tracker.queue(0) end
    if addon.RefreshPlanViews then addon.RefreshPlanViews() end
end

local function finish(reason)
    local done = job
    job = nil
    if not done then return end
    if done.total > 0 then say(text("bankTakeDone"):format(done.total)) end
    if done.noSpace then say(text("bankTakeNoSpace")) end
    if reason then say(text(reason)) end
    refresh()
    changed()
end

local step

local function await(running, tick)
    C_Timer.After(TICK, function()
        if job ~= running then return end
        local pending = running.pending
        if (C_Item.GetItemCount(pending.itemID, false) or 0) >= pending.before + pending.amount then
            if addon.ArrivedFromBank then addon.ArrivedFromBank(pending.itemID) end
            running.left[pending.itemID] = running.left[pending.itemID] - pending.amount
            running.total = running.total + pending.amount
            running.pending = nil
            refresh()
            step()
        elseif tick >= PATIENCE then
            if addon.ArrivedFromBank then addon.ArrivedFromBank(pending.itemID) end
            finish("bankTakeStopped")
        else
            await(running, tick + 1)
        end
    end)
end

-- The next transfer of the running job, checked anew against need, bank and bags.
step = function()
    local running = job
    if not running then return end
    if InCombatLockdown() then return finish("bankTakeCombat") end
    if not take.isOpen() then return finish("bankTakeInterrupted") end
    local needs = take.needs()
    for _, itemID in ipairs(running.order) do
        local wanted = math.min(running.left[itemID] or 0, needs[itemID] or 0)
        if wanted > 0 then
            local stacks = bankStacks(itemID)
            -- the smallest stack first: started stacks are used up
            table.sort(stacks, function(a, b) return a.count < b.count end)
            local source, waiting
            for _, stack in ipairs(stacks) do
                if not stack.locked then source = stack; break end
                waiting = true
            end
            if source then
                local bag, slot, room = destination(itemID)
                if bag then
                    if cursorBusy() then return finish("bankTakeCursor") end
                    local amount = math.min(wanted, source.count, room)
                    local before = C_Item.GetItemCount(itemID, false) or 0
                    -- these pieces are not a purchase that arrived
                    if addon.ExpectFromBank then addon.ExpectFromBank(itemID, amount) end
                    if not move(source, amount, bag, slot) then
                        if addon.ArrivedFromBank then addon.ArrivedFromBank(itemID) end
                        return finish("bankTakeStopped")
                    end
                    running.pending = { itemID = itemID, amount = amount, before = before }
                    running.waited = 0
                    return await(running, 1)
                end
                running.noSpace = true
                running.left[itemID] = 0
            elseif waiting and running.waited < PATIENCE then
                running.waited = running.waited + 1
                C_Timer.After(TICK, function() if job == running then step() end end)
                return
            else
                running.left[itemID] = 0
            end
        end
    end
    finish()
end

-- amounts = {[itemID] = pieces}. Only to be called from a click of the player.
function take.start(amounts)
    if job then return false end
    if InCombatLockdown() then say(text("bankTakeCombat")); return false end
    if not take.isOpen() then say(text("bankTakeClosed")); return false end
    if cursorBusy() then say(text("bankTakeCursor")); return false end
    local order, left = {}, {}
    for itemID, amount in pairs(amounts or {}) do
        if amount > 0 then order[#order + 1], left[itemID] = itemID, amount end
    end
    if #order == 0 then say(text("bankTakeNone")); return false end
    table.sort(order)
    job = { order = order, left = left, total = 0, waited = 0 }
    changed()
    step()
    return true
end

function take.tooltip(owner)
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:AddLine(text("bankTakeAll"))
    if take.running() then
        GameTooltip:AddLine(text("bankTakeRunning"), 1, 1, 1, true)
    elseif not take.isOpen() then
        GameTooltip:AddLine(text("bankTakeClosed"), 1, 0.6, 0.3, true)
    else
        local summary = take.summary()
        if summary.total == 0 then
            GameTooltip:AddLine(text("bankTakeNone"), 1, 0.82, 0.5, true)
        else
            GameTooltip:AddLine(text("bankTakeKinds"):format(summary.kinds), 1, 1, 1)
            GameTooltip:AddLine(text("bankTakeTotal"):format(summary.total), 1, 1, 1)
            GameTooltip:AddLine(text("bankTakeCovered"):format(summary.covered, summary.positions), 1, 1, 1)
        end
        GameTooltip:AddLine(text("bankTakeRest"):format(summary.rest), 0.9, 0.86, 0.78)
    end
    GameTooltip:Show()
end

if CreateFrame then
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "BANK_TABS_CHANGED",
        "BAG_UPDATE_DELAYED" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event)
        if event == "BANKFRAME_CLOSED" then
            if job then C_Timer.After(0, function() if job then finish("bankTakeInterrupted") end end) end
            changed()
        elseif event == "BANKFRAME_OPENED" or take.isOpen() then
            changed()
        end
    end)
    -- the bank's slots are read shortly after it opened
    if addon.inventory and addon.inventory.onChange then
        addon.inventory.onChange(function() if take.isOpen() then changed() end end)
    end
end
