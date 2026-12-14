local _, addon = ...

-- Room for ForeverCraft's row above the reagent block of the recipe pane. The block belongs to the game: it anchors
-- it under the recipe description (ProfessionsRecipeSchematicFormMixin:Init), and ForeverCraft moves it down.
--
-- An anchor read back from the client is rounded to the client's precision, which depends on resolution and UI
-- scale, so it is compared with a tolerance. An exact comparison took our own offset for the game's one and added
-- the room again on every refresh: the skill scale and everything below it slid down out of the window.
-- `owner` keeps what was applied (owner.reagentAnchor).

local S = {}
addon.reagentSpace = S

local TOLERANCE = 0.5
local DESCRIPTION_WIDTH = 460   -- the game's own width without its details panel

-- The details panel of the recipe pane can be "shown" and still have nothing in it; the game narrows the
-- description to 340 for it either way. It counts only once it has a heading or crafting choices.
function S.detailsBusy(details)
    if not (type(details) == "table" and details.IsVisible and details:IsVisible()) then return false end
    local label = details.Label
    if type(label) == "table" and label:IsShown() and (label:GetText() or "") ~= "" then return true end
    local choices = details.CraftingChoicesContainer
    return type(choices) == "table" and choices:IsShown() and true or false
end

-- Full width for the description while the details panel is empty, so a long text needs fewer lines; the game's
-- own width again as soon as the panel has content.
function S.widenDescription(form)
    local description = form and form.Description
    if not (type(description) == "table" and description.IsShown and description:IsShown()
        and description.GetStringHeight) then
        return
    end
    local width = form.GetDescriptionWidth and form:GetDescriptionWidth() or description:GetWidth()
    if not S.detailsBusy(form.Details) then
        width = math.max(width, math.min(DESCRIPTION_WIDTH, form:GetWidth() - 46))
    end
    if math.abs(description:GetWidth() - width) <= TOLERANCE then return end
    description:SetWidth(width)
    description:SetHeight(600)
    description:SetHeight(description:GetStringHeight() + 1)
end

-- ForeverCraft's row shares the line of the reagent heading when it fits beside it (`needed` wide); otherwise it
-- gets a line of its own above the block. The skill scale sits above either one. Returns the room the block has to
-- give up without and with the scale.
function S.placeRow(row, scale, form, reagents, needed)
    local label = reagents.Label
    local x
    if type(label) == "table" and label.GetStringWidth and not S.detailsBusy(form.Details) then
        x = math.floor(label:GetStringWidth() + 14.5)
        local left, edge = reagents.GetLeft and reagents:GetLeft(), form.GetLeft and form:GetLeft()
        local indent = left and edge and left - edge or 28
        if form:GetWidth() - indent - x - 18 < needed then x = nil end
    end
    local place = x or "above"
    if row.place ~= place then
        row.place = place
        row:ClearAllPoints()
        scale:ClearAllPoints()
        if x then
            row:SetPoint("LEFT", label, "LEFT", x, 0)
            scale:SetPoint("BOTTOMLEFT", reagents, "TOPLEFT", 0, 12)
        else
            row:SetPoint("BOTTOMLEFT", reagents, "TOPLEFT", 0, 5)
            scale:SetPoint("BOTTOMLEFT", row, "TOPLEFT", 0, 13)
        end
    end
    if x then return 0, 32 end
    return 26, 60
end

local function current(owner, reagents)
    local point, relative, relativePoint, x, y = reagents:GetPoint(1)
    local prior = owner.reagentAnchor
    local own = point and prior and point == prior.point and relative == prior.relative
        and relativePoint == prior.relativePoint
        and math.abs((x or 0) - prior.x) < TOLERANCE and math.abs((y or 0) - prior.y) < TOLERANCE
    return own and prior or nil, point, relative, relativePoint, x or 0, y or 0
end

-- Moves the block `clearance` units below the game's own place; 0 puts it back.
function S.reserve(owner, reagents, clearance)
    local prior, point, relative, relativePoint, x, y = current(owner, reagents)
    if not point then return end
    if prior and clearance == prior.clearance then return end
    -- always from the game's own offset, never from a value that was read back
    local nativeY = y
    if prior then nativeY = prior.nativeY end
    local targetY = nativeY - clearance
    owner.reagentAnchor = {
        point = point, relative = relative, relativePoint = relativePoint,
        x = x, y = targetY, nativeY = nativeY, clearance = clearance,
    }
    if clearance ~= 0 or prior then
        reagents:ClearAllPoints()
        reagents:SetPoint(point, relative, relativePoint, x, targetY)
    end
end

-- Would the reagent blocks still end inside the recipe pane with this much room above them? A long description, a
-- cooldown line or a longer client language leave less room; then the skill scale is left out instead of pushing
-- the game's content over the bottom edge. Unknown geometry (not laid out yet) counts as "fits".
function S.fits(owner, form, reagents, clearance)
    local edge = form.GetBottom and form:GetBottom()
    if not edge then return true end
    local prior = current(owner, reagents)
    local lowest
    local function consider(block)
        local bottom = block and block.IsShown and block:IsShown() and block.GetBottom and block:GetBottom()
        if bottom and (not lowest or bottom < lowest) then lowest = bottom end
    end
    consider(reagents)
    consider(form.OptionalReagents)
    if not lowest then return true end
    return lowest + (prior and prior.clearance or 0) - clearance >= edge + 4
end
