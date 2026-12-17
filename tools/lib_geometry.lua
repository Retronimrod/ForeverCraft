-- Geometry audit on top of lib_uimock.lua (MOCK ONLY: estimated text widths, no client, no real fonts).
-- local G = assert(loadfile("tools/lib_geometry.lua"))(mock)
-- G.audit(root, { area = frame }) -> list of { kind, text, detail }
--   unanchored   a visible frame / text without a resolvable position
--   outside      a visible object leaves its area horizontally, or vertically where no scroll frame carries it
--   clipped      a visible text wider than its box (it would be cut off)
--   overlap      two visible sibling texts / buttons that share space (only objects flagged by the caller)
-- G.overlaps(list) -> pairs of boxes in the list that intersect (each entry: object)
local mock = ...
local G = {}
local EPS = 0.75

local function label(object)
    local text = object._text
    if text and text ~= "" then return tostring(text):gsub("|T.-|t", "[icon]"):sub(1, 50) end
    return object._name or object._kind or "?"
end
G.label = label

local function scrolled(object, stop)
    local node = object._parent
    while node and node ~= stop do
        if node._kind == "ScrollFrame" then return node end
        node = node._parent
    end
end

function G.audit(root, options)
    options = options or {}
    local issues = {}
    local area = options.area or root
    local areaBox = mock.box(area)
    local function add(kind, object, detail) issues[#issues + 1] = { kind = kind, text = label(object), detail = detail, object = object } end
    mock.walk(root, function(object)
        if object == root then return end
        local kind = object._kind
        if not object:IsVisible() then return end
        if kind == "Texture" or kind == "Line" then
            return
        end
        local text = object._text
        local isText = kind == "FontString"
        if isText and (text == nil or text == "") then return end
        if not isText and (object._w == nil and #object._points == 0) then return end
        local box = mock.box(object)
        if not box then add("unanchored", object, "no position") return end
        -- text wider than its box
        if isText and object._wrap == false and box.w > 0 and not object.truncates then
            local needed = object:GetStringWidth()
            if needed > box.w + 2 then add("clipped", object, ("needs %d, has %d"):format(needed, box.w)) end
        end
        if isText and object._wrap and object._h and box.w > 0 then
            local needed = object:GetStringHeight()
            if object._maxLines then needed = math.min(needed, object._maxLines * ((object._size or 13) + 2)) end
            if needed > box.h + 2 then add("clipped", object, ("height: needs %d, has %d"):format(needed, box.h)) end
        end
        if object._ignoreBounds then return end
        -- inside the area: always horizontally; vertically unless a scroll frame carries it
        local carrier = scrolled(object, area)
        local clip = carrier and mock.box(carrier)
        local limit = clip or areaBox
        if limit then
            if box.l < limit.l - EPS or box.r > limit.r + EPS then
                if box.w > 0 then add("outside", object, ("x %.0f..%.0f outside %.0f..%.0f"):format(box.l, box.r, limit.l, limit.r)) end
            end
            if not carrier and (box.t > limit.t + EPS or box.b < limit.b - EPS) and box.h > 0 then
                add("outside", object, ("y %.0f..%.0f outside %.0f..%.0f"):format(box.b, box.t, limit.b, limit.t))
            end
        end
    end)
    return issues
end

local function intersects(a, b)
    return a.l < b.r - EPS and b.l < a.r - EPS and a.b < b.t - EPS and b.b < a.t - EPS
end
G.intersects = intersects

-- pairs of objects from the list whose boxes intersect (hidden ones are skipped)
function G.overlaps(list)
    local found = {}
    for i = 1, #list do
        local a = list[i]
        if a:IsVisible() then
            local boxA = mock.box(a)
            for j = i + 1, #list do
                local b = list[j]
                if b:IsVisible() then
                    local boxB = mock.box(b)
                    if boxA and boxB and boxA.w > 0 and boxB.w > 0 and intersects(boxA, boxB) then found[#found + 1] = { a, b } end
                end
            end
        end
    end
    return found
end

-- the visible direct children of a frame that are frames (buttons, cards, controls)
function G.children(frame)
    local list = {}
    for _, child in ipairs(frame._children) do if child:IsVisible() and mock.box(child) then list[#list + 1] = child end end
    return list
end

-- all visible texts below the root (for searching a text on screen)
function G.texts(root)
    local list = {}
    mock.walk(root, function(object)
        if object._kind == "FontString" and object._text and object._text ~= "" and object:IsVisible() then list[#list + 1] = object end
    end)
    return list
end

function G.find(root, pattern)
    for _, object in ipairs(G.texts(root)) do
        if tostring(object._text):find(pattern, 1, true) then return object end
    end
end


-- the part of a box that a scroll frame leaves visible (nil = fully clipped away)
local function visibleBox(object)
    local box = mock.box(object)
    if not box then return nil end
    local clip = mock.clip(object)
    if not clip then return box end
    local l, r, t, b = math.max(box.l, clip.l), math.min(box.r, clip.r), math.min(box.t, clip.t), math.max(box.b, clip.b)
    if l >= r or b >= t then return nil end
    return { l = l, r = r, t = t, b = b, w = r - l, h = t - b }
end
G.visibleBox = visibleBox

-- the space a text really takes (its estimated width inside the box, by justification)
local function textBox(object)
    local box = visibleBox(object)
    if not box then return nil end
    local width = math.min(box.w, object:GetStringWidth())
    local justify = object._justifyH or "LEFT"
    local l = box.l
    if justify == "RIGHT" then l = box.r - width elseif justify == "CENTER" then l = (box.l + box.r) / 2 - width / 2 end
    local size = object._size or 13
    local top = box.t
    local height = math.min(box.h, size)
    return { l = l, r = l + width, t = top, b = top - height, w = width, h = height }
end

-- two visible texts that overlap each other (always a defect)
function G.textOverlaps(root)
    local list, found = {}, {}
    for _, object in ipairs(G.texts(root)) do
        local box = textBox(object)
        if box and box.w > 0 then list[#list + 1] = { object = object, box = box } end
    end
    for i = 1, #list do
        for j = i + 1, #list do
            if intersects(list[i].box, list[j].box) then found[#found + 1] = { list[i].object, list[j].object } end
        end
    end
    return found
end

local function isAncestor(a, b)
    local node = b._parent
    while node do
        if node == a then return true end
        node = node._parent
    end
    return false
end

-- clickable frames that overlap although neither contains the other
function G.clickOverlaps(root)
    local list, found = {}, {}
    mock.walk(root, function(object)
        if object._kind ~= "FontString" and object._kind ~= "Texture" and object._kind ~= "Line" and (object._mouse or object._kind == "Button" or object._kind == "EditBox" or object._kind == "Dropdown" or object._kind == "CheckButton") and object:IsVisible() then
            local box = visibleBox(object)
            if box and box.w > 1 and box.h > 1 then list[#list + 1] = { object = object, box = box } end
        end
    end)
    for i = 1, #list do
        for j = i + 1, #list do
            local a, b = list[i].object, list[j].object
            if not isAncestor(a, b) and not isAncestor(b, a) and intersects(list[i].box, list[j].box) then found[#found + 1] = { a, b } end
        end
    end
    return found
end

return G
