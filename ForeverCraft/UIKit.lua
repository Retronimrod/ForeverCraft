local _, addon = ...

-- Shared ForeverCraft UI components (Blizzard look: dark recessed panels, bronze edges,
-- gold headings). Only templates/textures confirmed on the WoW Forever client are used.
-- Sizes are always computed from explicit widths passed in (never read back from frames
-- that were just re-anchored, whose size the client only updates on the next layout).

local ui = {}
addon.ui = ui
ui.colors = {
    gold = { 1, 0.82, 0 }, lightGold = { 1, 0.93, 0.6 }, green = { 0.35, 0.85, 0.35 },
    red = { 0.92, 0.32, 0.27 }, white = { 1, 1, 1 }, grey = { 0.68, 0.68, 0.68 },
    bronze = { 0.57, 0.41, 0.24 }, muted = { 0.84, 0.78, 0.68 }, blue = { 0.38, 0.62, 1 },
    violet = { 0.72, 0.47, 1 }, orange = { 1, 0.6, 0.2 },
}
-- Chart series colours (muted, like Blizzard's status bars).
ui.barColors = {
    income = { 0.16, 0.6, 0.34 }, expense = { 0.62, 0.13, 0.15 }, total = { 0.86, 0.64, 0.2 },
    bags = { 0.2, 0.36, 0.72 }, bank = { 0.5, 0.33, 0.68 }, money = { 0.92, 0.76, 0.26 },
}
ui.SIDEBAR_WIDTH = 196
local STATUSBAR = "Interface\\TargetingFrame\\UI-StatusBar"
local TRACK = "Interface\\AddOns\\ForeverCraft\\Art\\CraftBarTrack"
-- Nine-slice border as used by ForeverCraft's craft progress frame (corners keep their size).
local PANEL_BACKDROP = { edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border", edgeSize = 12,
    insets = { left = 4, right = 4, top = 4, bottom = 4 } }
local WHITE = "Interface\\Buttons\\WHITE8X8"
local EDGE = "Interface\\Tooltips\\UI-Tooltip-Border"
local BACKDROP = { bgFile = WHITE, edgeFile = EDGE, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 } }

-- Content panel: professions background texture inside a nine-slice backdrop border
-- (bronze; gold when highlighted). The background sits inside the border insets, so
-- there are no gaps and no stretched corners at any size.
function ui.panel(parent, highlighted)
    local frame = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    frame:SetBackdrop(PANEL_BACKDROP)
    frame.background = frame:CreateTexture(nil, "BACKGROUND")
    frame.background:SetPoint("TOPLEFT", 3, -3)
    frame.background:SetPoint("BOTTOMRIGHT", -3, 3)
    frame.background:SetAtlas("Professions-Recipe-Background", false)
    ui.highlight(frame, highlighted)
    return frame
end

function ui.highlight(frame, highlighted)
    if highlighted then frame:SetBackdropBorderColor(1, 0.82, 0.3, 1)
    else frame:SetBackdropBorderColor(0.78, 0.63, 0.41, 1) end
end

-- Section header of the professions window (ProfessionsRecipeListCategoryTemplate), as
-- part of a panel. Fallback: plain gold label.
function ui.sectionHeading(parent)
    local heading
    if _G.ProfessionsRecipeListCategoryMixin then
        heading = CreateFrame("Button", nil, parent, "ProfessionsRecipeListCategoryTemplate")
        heading:EnableMouse(false)
        heading.RankBar:Hide()
        heading:GetCollapseButton():Hide()
    else
        heading = CreateFrame("Frame", nil, parent)
        local label = heading:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetPoint("LEFT", 5, 0)
        function heading.SetHeaderText(_, value) label:SetText(value) end
    end
    heading:SetPoint("TOPLEFT", 6, -6)
    heading:SetPoint("TOPRIGHT", -6, -6)
    heading:SetHeight(25)
    return heading
end

-- Status-bar style fill: Blizzard UI-StatusBar texture tinted with the series colour,
-- lighter top edge, darker bottom edge and a fine dark outline. vertical rotates the
-- texture so the shading runs across the bar.
function ui.barFill(parent, vertical)
    local bar = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    bar:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    bar:SetBackdropBorderColor(0, 0, 0, 0.55)
    bar.fill = bar:CreateTexture(nil, "ARTWORK")
    bar.fill:SetPoint("TOPLEFT", 1, -1)
    bar.fill:SetPoint("BOTTOMRIGHT", -1, 1)
    bar.fill:SetTexture(STATUSBAR)
    if vertical then bar.fill:SetTexCoord(0, 1, 1, 1, 0, 0, 1, 0) end
    bar.top = bar:CreateTexture(nil, "OVERLAY")
    bar.top:SetColorTexture(1, 1, 1, 0.28)
    bar.bottom = bar:CreateTexture(nil, "OVERLAY")
    bar.bottom:SetColorTexture(0, 0, 0, 0.35)
    if vertical then
        bar.top:SetPoint("TOPLEFT", 1, -1)
        bar.top:SetPoint("BOTTOMLEFT", 1, 1)
        bar.top:SetWidth(1)
        bar.bottom:SetPoint("TOPRIGHT", -1, -1)
        bar.bottom:SetPoint("BOTTOMRIGHT", -1, 1)
        bar.bottom:SetWidth(1)
    else
        bar.top:SetPoint("TOPLEFT", 1, -1)
        bar.top:SetPoint("TOPRIGHT", -1, -1)
        bar.top:SetHeight(1)
        bar.bottom:SetPoint("BOTTOMLEFT", 1, 1)
        bar.bottom:SetPoint("BOTTOMRIGHT", -1, 1)
        bar.bottom:SetHeight(1)
    end
    function bar.Color(color, alpha)
        bar.fill:SetVertexColor(color[1], color[2], color[3], alpha or 1)
    end
    return bar
end

-- Recessed track behind horizontal bars: ForeverCraft's CraftBarTrack in three slices
-- (caps keep their width, only the middle stretches).
function ui.barTrack(parent, height)
    local track = CreateFrame("Frame", nil, parent)
    track:SetHeight(height)
    local function slice(left, right)
        local texture = track:CreateTexture(nil, "BACKGROUND")
        texture:SetTexture(TRACK)
        texture:SetTexCoord(left / 32, right / 32, 0, 24 / 32)
        texture:SetPoint("TOP")
        texture:SetPoint("BOTTOM")
        return texture
    end
    local leftCap, middle, rightCap = slice(0, 6), slice(6, 26), slice(26, 32)
    leftCap:SetWidth(4)
    leftCap:SetPoint("LEFT")
    rightCap:SetWidth(4)
    rightCap:SetPoint("RIGHT")
    middle:SetPoint("LEFT", leftCap, "RIGHT")
    middle:SetPoint("RIGHT", rightCap, "LEFT")
    track.bar = ui.barFill(track)
    track.bar:SetPoint("TOPLEFT", 2, -2)
    track.bar:SetPoint("BOTTOMLEFT", 2, 2)
    -- fraction 0..1 of the inner width; 100 % fills the whole track.
    function track.Set(fraction, color, width)
        local inner = width - 4
        track.bar:SetWidth(math.max(2, inner * math.min(1, fraction)))
        track.bar.Color(color)
        track.bar:SetShown(fraction > 0)
    end
    return track
end

-- Media root: every ForeverCraft texture lives in Art/ (only TGA files are shipped).
ui.ART = "Interface\\AddOns\\ForeverCraft\\Art\\"

-- Main logo ---------------------------------------------------------------------------------------------------------
-- The ForeverCraft logo in the round portrait of every ForeverCraft window is the round blue mark the professions
-- window shows on its overview page. The client sets that picture itself; its file id is read there once
-- (ui.captureLogo, only while the overview is shown and only if it is not a profession icon), remembered in
-- ForeverCraftDB.logoPortrait (a display cache, no setting) and from then on put into every registered portrait.
-- Module icons never go into the portrait; they belong to the context band and the navigation.
local brandedFrames = {}
local applyingLogo = false

function ui.logo()
    return ForeverCraftDB and ForeverCraftDB.logoPortrait or nil
end

-- Shows the logo in `frame`'s portrait (a PortraitFrameTemplate window or Blizzard's professions window). Without a
-- known logo the portrait is left as it is.
function ui.applyLogo(frame)
    local logo = ui.logo()
    if not logo or not frame or not frame.SetPortraitToAsset then return false end
    local portrait = frame.PortraitContainer and frame.PortraitContainer.portrait
    if portrait and portrait.GetTexture and portrait:GetTexture() == logo then return true end
    applyingLogo = true
    frame:SetPortraitToAsset(logo)
    applyingLogo = false
    return true
end

-- Registers a ForeverCraft window: its portrait always shows the logo, also after the logo becomes known.
function ui.brandPortrait(frame)
    if not frame then return end
    brandedFrames[#brandedFrames + 1] = frame
    ui.applyLogo(frame)
end

-- `texture` is what the client put into the professions window's portrait while its overview is shown; `excluded`
-- lists the profession icons (never accepted as the logo).
function ui.captureLogo(texture, excluded)
    if applyingLogo or not texture or texture == "" or not ForeverCraftDB then return false end
    if excluded and excluded[texture] then return false end
    if ForeverCraftDB.logoPortrait == texture then return false end
    ForeverCraftDB.logoPortrait = texture
    for _, frame in ipairs(brandedFrames) do ui.applyLogo(frame) end
    return true
end

function ui.applyingLogo() return applyingLogo end

-- Module icons (64x64), one place: the ForeverCraft marks of a module, shown in its context band, its navigation
-- tab and
-- the buttons that open it. Spell, item and profession icons are not module icons and stay as the game provides them.
-- Replace a file in Art/ (same name, same size) to change an icon; nothing else needs to change.
ui.ICONS = {
    overview = ui.ART .. "FC_Icon_Overview", guides = ui.ART .. "FC_Icon_Guides",
    shopping = ui.ART .. "FC_Icon_Shopping", bank = ui.ART .. "FC_Icon_Bank", finance = ui.ART .. "FC_Icon_Finance",
    disenchant = ui.ART .. "FC_Icon_Disenchant", miniGuide = ui.ART .. "FC_Icon_MiniGuide",
    offers = ui.ART .. "FC_Icon_CraftOffers",
    offerConfigure = ui.ART .. "FC_Icon_OfferConfigure", offerPublish = ui.ART .. "FC_Icon_OfferPublish",
    auctionHouse = ui.ART .. "FC_Icon_AuctionHouse",
    settings = ui.ART .. "FC_Icon_Settings",
}

-- Background art (0.1.195, painted patch). The pictures are painted detail motifs with a transparent padding up to a
-- power-of-two texture: `tex` is the texture size, `content` the real picture in native pixels and `uv` its
-- coordinates (left, right, top, bottom). A motif is shown through its UV rectangle only, as a bounded picture: aspect
-- ratio of the content kept, never larger than `content` in physical screen pixels, at most `wf` / `hf` of its
-- container, anchored in a corner or at the bottom edge, hidden when the free room is too small. No cover zoom, no
-- tint (white vertex colour), `alpha` is the manifest's starting opacity. Keys are stable module ids.
-- Delivered scenes (0.1.206): every entry is a complete picture (`scene = true`), `tex` its file size in pixels,
-- `alpha` the picture opacity. Focus, crop, frame inset and veil come from the scene profile (ui.SCENE_PROFILES) the
-- container names, never from the file. Integration of a new or replaced picture = the file in Art/ + its entry here.
ui.ART_FILES = {
    FC_BG_Auction = { scene = true, tex = { 1024, 1024 }, alpha = 0.9 },
    FC_BG_Bank = { scene = true, tex = { 1024, 512 }, alpha = 0.9 },
    FC_BG_CraftLog = { scene = true, tex = { 512, 1024 }, alpha = 0.9 },
    FC_BG_Disenchant = { scene = true, tex = { 1024, 512 }, alpha = 0.9 },
    FC_BG_Finance = { scene = true, tex = { 1024, 512 }, alpha = 0.9 },
    FC_BG_Fishing = { scene = true, tex = { 1024, 1024 }, alpha = 0.9 },
    FC_BG_Guides = { scene = true, tex = { 1024, 512 }, alpha = 0.9 },
    FC_BG_Offers = { scene = true, tex = { 1024, 512 }, alpha = 0.9 },
    FC_BG_Prof_Alchemy = { scene = true, tex = { 1024, 1024 }, alpha = 0.9 },
    FC_BG_Prof_Alchemy_Wide = { scene = true, tex = { 2048, 512 }, alpha = 0.9 },
    FC_BG_Prof_Blacksmithing = { scene = true, tex = { 1024, 1024 }, alpha = 0.9 },
    FC_BG_Prof_Blacksmithing_Wide = { scene = true, tex = { 2048, 512 }, alpha = 0.9 },
    FC_BG_Prof_Cooking = { scene = true, tex = { 1024, 1024 }, alpha = 0.9 },
    FC_BG_Prof_Enchanting = { scene = true, tex = { 1024, 1024 }, alpha = 0.9 },
    FC_BG_Prof_Enchanting_Wide = { scene = true, tex = { 2048, 512 }, alpha = 0.9 },
    FC_BG_Prof_Engineering = { scene = true, tex = { 1024, 1024 }, alpha = 0.9 },
    FC_BG_Prof_Engineering_Wide = { scene = true, tex = { 2048, 512 }, alpha = 0.9 },
    FC_BG_Prof_FirstAid = { scene = true, tex = { 1024, 1024 }, alpha = 0.9 },
    FC_BG_Prof_Fishing = { scene = true, tex = { 1024, 1024 }, alpha = 0.9 },
    FC_BG_Prof_Herbalism = { scene = true, tex = { 1024, 1024 }, alpha = 0.9 },
    FC_BG_Prof_Herbalism_Wide = { scene = true, tex = { 2048, 512 }, alpha = 0.9 },
    FC_BG_Prof_Leatherworking = { scene = true, tex = { 1024, 1024 }, alpha = 0.9 },
    FC_BG_Prof_Leatherworking_Wide = { scene = true, tex = { 2048, 512 }, alpha = 0.9 },
    FC_BG_Prof_Mining = { scene = true, tex = { 1024, 1024 }, alpha = 0.9 },
    FC_BG_Prof_Mining_Wide = { scene = true, tex = { 2048, 512 }, alpha = 0.9 },
    FC_BG_Prof_Skinning = { scene = true, tex = { 1024, 1024 }, alpha = 0.9 },
    FC_BG_Prof_Skinning_Wide = { scene = true, tex = { 2048, 512 }, alpha = 0.9 },
    FC_BG_Prof_Tailoring = { scene = true, tex = { 1024, 1024 }, alpha = 0.9 },
    FC_BG_Prof_Tailoring_Wide = { scene = true, tex = { 2048, 512 }, alpha = 0.9 },
    FC_BG_Route = { scene = true, tex = { 1024, 512 }, alpha = 0.9 },
    FC_BG_Settings = { scene = true, tex = { 1024, 512 }, alpha = 0.9 },
    FC_BG_Shopping = { scene = true, tex = { 1024, 512 }, alpha = 0.9 },
    FC_BG_SidePanel = { scene = true, tex = { 1024, 1024 }, alpha = 0.9 },
}
local function motif(art, anchor, wf, hf)
    return { art = art, anchor = anchor, wf = wf, hf = hf }
end
ui.BACKGROUNDS = {
    professionGuides = motif("FC_BG_Guides", "BOTTOMRIGHT", 0.50, 0.48),
    levelRoute = motif("FC_BG_Route", "BOTTOMRIGHT", 0.50, 0.48),
    shopping = motif("FC_BG_Shopping", "BOTTOMRIGHT", 0.50, 0.48),
    sidePanel = motif("FC_BG_SidePanel", "BOTTOMRIGHT", 0.50, 0.48),
    auctionHouse = motif("FC_BG_Auction", "BOTTOMRIGHT", 0.50, 0.48),
    bank = motif("FC_BG_Bank", "BOTTOMRIGHT", 0.50, 0.48),
    finance = motif("FC_BG_Finance", "BOTTOMRIGHT", 0.34, 0.32),
    disenchant = motif("FC_BG_Disenchant", "BOTTOMRIGHT", 0.50, 0.48),
    offers = motif("FC_BG_Offers", "BOTTOMRIGHT", 0.50, 0.48),
    craftLog = motif("FC_BG_CraftLog", "BOTTOM", 0.88, 0.46),
    fishing = motif("FC_BG_Fishing", "BOTTOMRIGHT", 0.50, 0.48),
    settings = motif("FC_BG_Settings", "BOTTOMRIGHT", 0.33, 0.35),
}

-- Scene profile of every module (see ui.SCENE_PROFILES); used when the scene file is delivered.
for key, profile in pairs({ professionGuides = "page", levelRoute = "info", shopping = "info", sidePanel = "panelInfo",
    auctionHouse = "panelInfo", bank = "info", finance = "info", disenchant = "info", offers = "page",
    craftLog = "craftLog", fishing = "panelContent", settings = "page" }) do
    ui.BACKGROUNDS[key].profile = profile
end
-- the guides overview: a flat black layer (50 %) over the picture, below all UI (0.1.208)
ui.BACKGROUNDS.professionGuides.dim = 0.5
ui.BACKGROUNDS.professionGuides.veil = "decor"

-- Profession art by the stable profession (skill line) id, never by the localised name. One painted picture per
-- profession (file FC_BG_Prof_<Name>); the variants only differ in placement: `wide` over a wide primary-profession
-- card (right side, as high as the card allows), `card` bottom centred in a tall tile, `detail` bottom right of a
-- detail pane.
ui.PROFESSION_ART = {
    [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering",
    [165] = "Leatherworking", [182] = "Herbalism", [186] = "Mining", [393] = "Skinning",
    [185] = "Cooking", [356] = "Fishing", [129] = "FirstAid", [197] = "Tailoring",
}
ui.PROFESSION_PLACEMENT = {
    card = { anchor = "BOTTOM", wf = 0.88, hf = 0.74, profile = "tileTall" },
    detail = { anchor = "BOTTOMRIGHT", wf = 0.70, hf = 0.70, profile = "recipeDetail" },
    wide = { anchor = "BOTTOMRIGHT", wf = 0.50, hf = 0.92, profile = "tileWide" },
}

-- Dark content veil over a scene, by information density (alpha at the top / at the bottom of the container; a
-- vertical gradient avoids hard steps, and the calmer lower part keeps the picture visible). Starting values for the
-- visual acceptance; the picture files themselves are never darkened or desaturated.
--   decor   empty areas, sparsely filled tiles            25-40 %
--   content recipe details, overviews, offers             50-70 %
--   dense   tables, material lists, figures, charts       75-85 %
ui.SURFACE_PROFILES = {
    decor = { top = 0.38, bottom = 0.26 },
    content = { top = 0.68, bottom = 0.50 },
    dense = { top = 0.85, bottom = 0.76 },
    log = { top = 0.62, bottom = 0.18 },      -- tall statistics column: texts on top, the scene stays visible below
    tileText = { top = 0.58, bottom = 0.36 }, -- tall tiles with running text (secondary professions)
}

-- Scene profiles: how a picture is shown in a kind of container. Pictures never carry these values; the registry only
-- names a profile. `veil` = SURFACE_PROFILES entry, `focus` = part kept when cropping (0 left/top .. 1 right/bottom),
-- `maxCrop` = largest share that may be cut off, `inset` = distance to the container's frame, `brightness` = factor on
-- the PICTURE only (vertex colour; text, bars and controls are other regions and keep their brightness),
-- `ratio` = the picture
-- aspect the profile is made for (documented for the artwork, see ASSET-REGISTER.md).
ui.SCENE_PROFILES = {
    -- primary professions
    tileWide = { veil = "decor", focus = { 1, 0.5 }, maxCrop = 0.25, inset = 6, ratio = "4:1",
        dim = 0.5 },
    -- secondary professions
    tileTall = { veil = "tileText", focus = { 0.5, 1 }, maxCrop = 0.40, inset = 6, ratio = "1:1",
        dim = 0.6 },
    -- profession details
    recipeDetail = { veil = "content", focus = { 0.5, 1 }, maxCrop = 0.40, inset = 4, ratio = "1:1" },
    -- large module windows
    page = { veil = "content", focus = { 0.5, 1 }, maxCrop = 0.40, inset = 0, ratio = "2:1" },
    -- tables, dense content
    info = { veil = "dense", focus = { 0.5, 1 }, maxCrop = 0.40, inset = 0, ratio = "2:1" },
    -- free decorative areas
    decor = { veil = "decor", focus = { 0.5, 1 }, maxCrop = 0.40, inset = 0, ratio = "2:1" },
    -- crafting log column
    craftLog = { veil = "log", focus = { 0.5, 1 }, maxCrop = 0.20, inset = 6, ratio = "1:2" },
    -- side panel, auction
    panelInfo = { veil = "dense", focus = { 0.5, 1 }, maxCrop = 0.30, inset = 0, ratio = "1:1" },
    panelContent = { veil = "content", focus = { 0.5, 1 }, maxCrop = 0.30, inset = 0, ratio = "1:1" }, -- fishing log
}

-- veil of a muted (unlearned) picture: colour #202020 and opacity, starting values
ui.MUTED_VEIL = { 0.1255, 0.1255, 0.1255, 0.5 }

local function specOf(file, art, place)
    local scene = ui.SCENE_PROFILES[place.profile] or ui.SCENE_PROFILES.page
    return { file = file, size = art.content or art.tex, tex = art.tex, uv = art.uv or { 0, 1, 0, 1 },
        alpha = art.alpha, scene = art.scene, profile = place.profile, veil = place.veil or scene.veil,
        dim = place.dim or scene.dim or 0,
        focus = art.focus or scene.focus, maxCrop = art.maxCrop or scene.maxCrop, inset = place.inset or scene.inset,
        brightness = place.brightness or scene.brightness or 1,
        anchor = place.anchor, wf = place.wf, hf = place.hf }
end

function ui.motifSpec(key, variant)
    if type(key) == "number" then
        local name = ui.PROFESSION_ART[key]
        if not name then return nil end
        local place = ui.PROFESSION_PLACEMENT[variant or "card"] or ui.PROFESSION_PLACEMENT.card
        local wide = variant == "wide" and ui.ART_FILES["FC_BG_Prof_" .. name .. "_Wide"]
        if wide then return specOf("FC_BG_Prof_" .. name .. "_Wide", wide, place) end
        local art = ui.ART_FILES["FC_BG_Prof_" .. name]
        if not art then return nil end
        return specOf("FC_BG_Prof_" .. name, art, place)
    end
    local entry = key and ui.BACKGROUNDS[key]
    local art = entry and ui.ART_FILES[entry.art]
    if not art then return nil end
    return specOf(entry.art, art, entry)
end

-- Pure calculation of a scene (also used by the tests): for a container of width x height it returns the size of the
-- area the picture covers and the texture coordinates (left, right, top, bottom) that show the right part of it,
-- cropping with the picture's real aspect ratio and never beyond spec.maxCrop.
function ui.sceneLayout(spec, width, height)
    local source = spec.tex[1] / spec.tex[2]
    local fx, fy = spec.focus and spec.focus[1] or 0.5, spec.focus and spec.focus[2] or 0.5
    local keep = 1 - (spec.maxCrop or 0.3)
    local ratio = width / height
    local shownW, shownH, u0, u1, v0, v1 = width, height, 0, 1, 0, 1
    if ratio >= source then                      -- container wider: crop top/bottom
        local visible = source / ratio
        if visible < keep then                   -- more than allowed: shrink the area instead of stretching
            shownW, visible = height * source / keep, keep
        end
        v0 = (1 - visible) * fy
        v1 = v0 + visible
    else                                         -- container narrower: crop the sides
        local visible = ratio / source
        if visible < keep then
            shownH, visible = width / source * 1 / keep, keep
        end
        u0 = (1 - visible) * fx
        u1 = u0 + visible
    end
    return math.min(shownW, width), math.min(shownH, height), u0, u1, v0, v1
end

-- UI units per physical pixel of `frame`: textures are never shown larger than their native pixel size.
local function unitsPerPixel(frame)
    local physicalHeight = GetPhysicalScreenSize and select(2, GetPhysicalScreenSize())
    local scale = frame.GetEffectiveScale and frame:GetEffectiveScale() or 1
    if not physicalHeight or physicalHeight <= 0 or not scale or scale <= 0 then return 1 end
    return 768 / (physicalHeight * scale)
end

-- Pure size calculation (also used by the tests): the motif's size for a container of width x height, or nil when it
-- does not fit. opts: free (height that is free above the anchor edge), inset, min, unitsPerPixel.
function ui.motifSize(spec, width, height, opts)
    opts = opts or {}
    local tw, th = spec.size[1], spec.size[2]
    local inset = opts.inset or 6
    local maxW = math.max(0, width * spec.wf - inset)
    local maxH = math.max(0, height * spec.hf - inset)
    if opts.free then maxH = math.min(maxH, opts.free - inset) end
    local native = (opts.unitsPerPixel or 1)
    local scale = math.min(maxW / tw, maxH / th, native)
    if scale <= 0 then return nil end
    local w, h = tw * scale, th * scale
    local minimum = opts.min or 48
    if w < minimum or h < minimum * 0.4 then return nil end
    return w, h
end

-- The native frame of a tile, redrawn on top of a scene. A Blizzard tile (profession card) draws its frame inside
-- its own background picture; a full-bleed scene lies over that picture and would hide the frame. This copies only
-- the OUTER RING of that very picture (eight pieces: four corners and four edges of `thickness` units, cut from
-- the picture's
-- atlas with the picture's own proportions) onto the layer above the scene (BORDER). The frame therefore looks exactly
-- like the native one on every tile, whatever the scene shows, and the same ring can frame any other box (crafting
-- log): `anchor` = the region/frame the ring is drawn around, `source` = the texture region that holds the native
-- picture. Returns an object with Layout() -> false when the picture is not an atlas the client can describe (the
-- caller then uses its fallback frame).
-- Measured from an in-game screenshot of 0.1.202 (card 640 units wide, scale 1): the native trim ends about 7 units
-- from the picture edge; 12 left a ~6-unit dark band (the ring pieces' own interior) between frame and scene.
ui.FRAME_THICKNESS = 7
-- The four corner pieces are cut larger than the edges: the rounded inner corner of the native trim reaches further in
-- than the straight edge is thick, and the scene's square corner would cut it off. A larger piece of the same native
-- picture redraws the whole curve (nothing else changes: scene size, position and coordinates stay as they are).
ui.FRAME_CORNER = 14
local FRAME_PIECES = { "tl", "t", "tr", "l", "r", "bl", "b", "br" }
function ui.nativeFrame(dest, source, anchor, thickness, corner)
    local frame = { pieces = {}, thickness = thickness or ui.FRAME_THICKNESS }
    frame.corner = math.max(frame.thickness, corner or ui.FRAME_CORNER)
    for _, name in ipairs(FRAME_PIECES) do
        local piece = dest:CreateTexture(nil, "BORDER", nil, 7)
        piece:Hide()
        frame.pieces[name] = piece
    end
    function frame.Hide() for _, piece in pairs(frame.pieces) do piece:Hide() end end
    function frame.Layout()
        local t, c, pieces = frame.thickness, frame.corner, frame.pieces
        local atlas = source and source.GetAtlas and source:GetAtlas()
        local info = atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
        local file = info and (info.file or info.filename)
        local sw, sh = source and source:GetWidth() or 0, source and source:GetHeight() or 0
        if not (file and info.leftTexCoord and sw > 2 * c + 4 and sh > 2 * c + 4) then frame.Hide() return false end
        local l, r, top, bottom = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
        local fu, fv = (r - l) * t / sw, (bottom - top) * t / sh       -- edge thickness
        local cu, cv = (r - l) * c / sw, (bottom - top) * c / sh       -- corner size
        local coords = {
            tl = { l, l + cu, top, top + cv }, tr = { r - cu, r, top, top + cv },
            bl = { l, l + cu, bottom - cv, bottom }, br = { r - cu, r, bottom - cv, bottom },
            t = { l + cu, r - cu, top, top + fv }, b = { l + cu, r - cu, bottom - fv, bottom },
            l = { l, l + fu, top + cv, bottom - cv }, r = { r - fu, r, top + cv, bottom - cv },
        }
        local function place(name, p1, x1, y1, p2, x2, y2, width, height)
            local piece = pieces[name]
            piece:ClearAllPoints()
            piece:SetPoint(p1, anchor, p1, x1, y1)
            if p2 then piece:SetPoint(p2, anchor, p2, x2, y2) end
            if width then piece:SetWidth(width) end
            if height then piece:SetHeight(height) end
            piece:SetTexture(file)
            piece:SetTexCoord(unpack(coords[name]))
            piece:Show()
        end
        place("tl", "TOPLEFT", 0, 0, nil, nil, nil, c, c)
        place("tr", "TOPRIGHT", 0, 0, nil, nil, nil, c, c)
        place("bl", "BOTTOMLEFT", 0, 0, nil, nil, nil, c, c)
        place("br", "BOTTOMRIGHT", 0, 0, nil, nil, nil, c, c)
        place("t", "TOPLEFT", c, 0, "TOPRIGHT", -c, 0, nil, t)
        place("b", "BOTTOMLEFT", c, 0, "BOTTOMRIGHT", -c, 0, nil, t)
        place("l", "TOPLEFT", 0, -c, "BOTTOMLEFT", 0, c, t, nil)
        place("r", "TOPRIGHT", 0, -c, "BOTTOMRIGHT", 0, c, t, nil)
        return true
    end
    return frame
end

-- Puts a motif (module key, or profession id + variant) into `parent`, behind all of its content (BACKGROUND, sublevel
-- 2: above the parent's own base/panel texture, below every text, icon and child frame), without mouse handling.
-- Static: the size is recalculated on OnSizeChanged of the parent or when the caller calls texture.Layout with new free
-- room - never per frame. texture.Set(key, variant) changes the picture; texture.Layout(width, height, opts).
function ui.motif(parent, key, overrides)
    overrides = overrides or {}
    local texture = parent:CreateTexture(nil, "BACKGROUND", nil, overrides.sublevel or 2)
    texture:Hide()
    local spec, lastOpts, base, veil, dim, frame, native, mask, muted
    local masked = {}
    -- with a frameSource (a tile's own background picture) everything is placed relative to that picture and its
    -- native ring is redrawn on top; otherwise relative to the container
    local source = overrides.frameSource
    local ref = source or parent
    -- a scene lies on its own opaque dark base (#181411), so the scene's alpha never lets the container's native
    -- background shine through
    local function sceneBase()
        if not base then
            base = parent:CreateTexture(nil, "BACKGROUND", nil, (overrides.sublevel or 2) - 1)
            base:SetColorTexture(0.094, 0.078, 0.067, 1)
            if overrides.onLayer then overrides.onLayer(base) end
        end
        return base
    end
    -- veil (profile) and the native inset-frame border: both are regions of the container, the border lies above
    -- the scene and the veil (BORDER layer), so the frame is always drawn, whatever the picture looks like
    local function sceneVeil(profileName, inset)
        local profile = ui.SURFACE_PROFILES[overrides.veil or profileName] or ui.SURFACE_PROFILES.content
        if not veil then
            veil = parent:CreateTexture(nil, "BACKGROUND", nil, (overrides.sublevel or 2) + 1)
            if overrides.onLayer then overrides.onLayer(veil) end
        end
        veil:ClearAllPoints()
        veil:SetPoint("TOPLEFT", ref, "TOPLEFT", inset, -inset)
        veil:SetPoint("BOTTOMRIGHT", ref, "BOTTOMRIGHT", -inset, inset)
        if CreateColor and veil.SetGradient then
            veil:SetColorTexture(1, 1, 1, 1)
            veil:SetGradient("VERTICAL", CreateColor(0.03, 0.025, 0.02, profile.bottom),
                CreateColor(0.03, 0.025, 0.02, profile.top))
        else
            veil:SetColorTexture(0.03, 0.025, 0.02, (profile.top + profile.bottom) / 2)
        end
        veil:Show()
        -- flat black layer over the picture and below every UI element (0.1.208): `dim` = opacity
        local amount = overrides.dim or (spec and spec.dim) or 0
        local tint = { 0, 0, 0 }
        -- muted (an unlearned profession): the picture is desaturated and a half-transparent dark grey veil lies on it
        if muted then amount, tint = ui.MUTED_VEIL[4], ui.MUTED_VEIL end
        if amount > 0 then
            if not dim then
                dim = parent:CreateTexture(nil, "BACKGROUND", nil, (overrides.sublevel or 2) + 1)
                if overrides.onLayer then overrides.onLayer(dim) end
            end
            dim:ClearAllPoints()
            dim:SetPoint("TOPLEFT", ref, "TOPLEFT", inset, -inset)
            dim:SetPoint("BOTTOMRIGHT", ref, "BOTTOMRIGHT", -inset, inset)
            dim:SetColorTexture(tint[1], tint[2], tint[3], amount)
            dim:Show()
        elseif dim then
            dim:Hide()
        end
    end
    -- Clipping: the scene, its base and its veil are textures, and a texture is clipped only by a MaskTexture (a
    -- frame's SetClipsChildren does not touch regions). The mask is the alpha shape of the tile's own picture
    -- (rounded outer corners, transparent padding): everything lies exactly inside the native card, nothing sticks
    -- out at the corners, and no inner edge has to be guessed. The ring drawn above restores the visible frame.
    local maskSource = overrides.maskSource or overrides.frameSource or overrides.frameCopy
    local function sceneMask(objects)
        if not (maskSource and parent.CreateMaskTexture and maskSource.GetAtlas) then return false end
        local atlas = maskSource:GetAtlas()
        if not atlas then return false end
        if not mask then
            mask = parent:CreateMaskTexture()
            mask:SetPoint("TOPLEFT", overrides.maskAnchor or ref, "TOPLEFT", 0, 0)
            mask:SetPoint("BOTTOMRIGHT", overrides.maskAnchor or ref, "BOTTOMRIGHT", 0, 0)
        end
        if mask.atlas ~= atlas then
            if not pcall(mask.SetAtlas, mask, atlas) then return false end
            mask.atlas = atlas
        end
        for _, object in ipairs(objects) do
            if not masked[object] then
                masked[object] = true
                object:AddMaskTexture(mask)
            end
        end
        return true
    end
    -- true while any scene layer (base, picture, veil, frame ring) of this motif is visible (used by the tests)
    function texture.SceneLayersShown()
        if (base and base:IsShown()) or (veil and veil:IsShown()) or (dim and dim:IsShown())
            or (frame and frame:IsShown()) then
            return true
        end
        if native then
            for _, piece in pairs(native.pieces) do if piece:IsShown() then return true end end
        end
        return texture:IsShown() and spec ~= nil and spec.scene == true
    end
    -- other textures of the same container (e.g. its own base colour) can join the clip
    function texture.AddMasked(object)
        masked.extra = masked.extra or {}
        masked.extra[#masked.extra + 1] = object
    end
    local function sceneFrame()
        if overrides.frameSource or overrides.frameCopy then
            native = native or ui.nativeFrame(parent, overrides.frameCopy or source, overrides.frameAnchor or ref)
            if native.Layout() then
                if frame then frame:Hide() end
                return native
            end
        end
        if overrides.border and not frame then
            frame = parent:CreateTexture(nil, "BORDER")
            frame:SetAtlas("common-insideframe", false)
            frame:SetAllPoints(overrides.frameAnchor or parent)
        end
        if frame then frame:Show() end
    end
    function texture.Layout(width, height, opts)
        lastOpts = opts or lastOpts
        if not spec then
            texture:Hide()
            if base then base:Hide() end
            if veil then veil:Hide() end
            if dim then dim:Hide() end
            if frame then frame:Hide() end
            if native then native.Hide() end
            return
        end
        if source and source.GetWidth then width, height = source:GetWidth(), source:GetHeight() end
        width, height = width or parent:GetWidth(), height or parent:GetHeight()
        local o = lastOpts or {}
        if spec.scene then
            -- the scene's geometry is its container's own size (a host's number may be a stand-in)
            local own, ownH = ref:GetWidth(), ref:GetHeight()
            if own and ownH and own > 1 and ownH > 1 then width, height = own, ownH end
            local inset = overrides.inset or spec.inset or 3
            local framed = overrides.frameSource or overrides.frameCopy
            -- with a mask the scene fills the whole picture shape (under the ring); without one it starts
            -- inside the ring
            local clipped = framed and sceneMask({})
            if framed and not clipped then inset = math.max(inset, ui.FRAME_THICKNESS) elseif clipped then inset = 0 end
            local innerW, innerH = (width or 0) - 2 * inset, (height or 0) - 2 * inset
            if innerW < 8 or innerH < 8 or o.hidden then
                texture:Hide()
                if base then base:Hide() end
                if veil then veil:Hide() end
                if dim then dim:Hide() end
                if frame then frame:Hide() end
                if native then native.Hide() end
                texture.shown = false
                return
            end
            local shownW, shownH, u0, u1, v0, v1 = ui.sceneLayout(spec, innerW, innerH)
            local back = sceneBase()
            back:ClearAllPoints()
            back:SetPoint("TOPLEFT", ref, "TOPLEFT", inset, -inset)
            back:SetPoint("BOTTOMRIGHT", ref, "BOTTOMRIGHT", -inset, inset)
            back:Show()
            sceneVeil(spec.veil, inset)
            if clipped then
                local list = { back, veil, texture }
                if dim then list[#list + 1] = dim end
                for _, extra in ipairs(masked.extra or {}) do list[#list + 1] = extra end
                sceneMask(list)
            end
            sceneFrame()
            texture:ClearAllPoints()
            -- a picture that does not fill the container sits at its focus side (right/bottom)
            local fx, fy = spec.focus and spec.focus[1] or 0.5, spec.focus and spec.focus[2] or 0.5
            texture:SetPoint("TOPLEFT", ref, "TOPLEFT", inset + (innerW - shownW) * fx,
                -(inset + (innerH - shownH) * fy))
            texture:SetSize(shownW, shownH)
            texture:SetTexCoord(u0, u1, v0, v1)
            texture:Show()
            texture.shown = true
            texture.sceneSize = { shownW, shownH }
            return
        end
        -- an island motif (older format) after a scene (e.g. after a profession change): the scene's base, veil and
        -- frame ring must not stay visible
        if base then base:Hide() end
        if veil then veil:Hide() end
        if dim then dim:Hide() end
        if frame then frame:Hide() end
        if native then native.Hide() end
        local w, h = ui.motifSize(spec, width or 0, height or 0, { free = o.free, inset = overrides.inset,
            min = overrides.min, unitsPerPixel = (spec.size[1] and unitsPerPixel(parent)) })
        if not w or (o.hidden) then texture:Hide() texture.shown = false return end
        texture:ClearAllPoints()
        local inset = overrides.inset or 6
        local anchor = overrides.anchor or spec.anchor
        local dx = anchor:find("RIGHT") and -inset or anchor:find("LEFT") and inset or 0
        texture:SetPoint(anchor, parent, anchor, dx + (overrides.offsetX or 0),
            inset + (o.offsetY or overrides.offsetY or 0))
        texture:SetSize(w, h)
        texture:Show()
        texture.shown = true
    end
    function texture.Set(newKey, variant)
        spec = ui.motifSpec(newKey, variant or overrides.variant)
        texture.key, texture.variant = newKey, variant or overrides.variant
        if not spec then
            texture:Hide()
            if base then base:Hide() end
            if veil then veil:Hide() end
            if dim then dim:Hide() end
            if frame then frame:Hide() end
            if native then native.Hide() end
            texture.file = nil
            return
        end
        texture.file, texture.spec = spec.file, spec
        texture:SetTexture(ui.ART .. spec.file)
        if not spec.scene then texture:SetTexCoord(spec.uv[1], spec.uv[2], spec.uv[3], spec.uv[4]) end
        local shade = overrides.brightness or spec.brightness or 1
        texture:SetVertexColor(shade, shade, shade, overrides.alpha or spec.alpha)
        texture:SetDesaturated(muted and true or false)
        texture.Layout()
    end
    -- unlearned profession: desaturated picture + grey veil (#202020, 50 %) above it and below all UI; false restores
    -- the coloured picture. Takes effect with the next Layout/Set (a host calls it before painting).
    function texture.SetMuted(flag)
        flag = flag and true or false
        if muted == flag then return end
        muted = flag
        texture:SetDesaturated(muted)
    end
    -- a scene follows its container's size by itself (its geometry is the container's, whatever a host passes); an
    -- island motif is laid out by its host (manual) or by the container size (not manual)
    parent:HookScript("OnSizeChanged", function(_, width, height)
        if (spec and spec.scene) or not overrides.manual then texture.Layout(width, height) end
    end)
    texture.Set(key, overrides.variant)
    return texture
end

-- Largest free horizontal band of `frame` (for motifs in frames whose content ForeverCraft does not lay out itself,
-- e.g. Blizzard's profession cards and recipe details): every visible child frame, every FontString with text and
-- every texture that is not a full-size background occupies its vertical extent; the largest gap between them is
-- returned as bottom offset and height (UI units, relative to the frame's bottom). skip: regions to ignore.
function ui.freeGap(frame, skip)
    local top, bottom = frame:GetTop(), frame:GetBottom()
    local width, height = frame:GetWidth() or 0, frame:GetHeight() or 0
    if not top or not bottom or height <= 0 then return nil end
    local spans = {}
    local function occupy(object)
        if (skip and skip[object]) or not object:IsShown() then return end
        if object.IsVisible and not object:IsVisible() then return end
        local objectTop, objectBottom = object:GetTop(), object:GetBottom()
        if not objectTop or not objectBottom then return end
        local kind = object.GetObjectType and object:GetObjectType()
        if kind == "FontString" and (object:GetText() or "") == "" then return end
        if kind == "Texture" or kind == "MaskTexture" or kind == "Frame" then
            -- full-size layers are backgrounds or holders, not content
            if (object:GetWidth() or 0) >= width * 0.9 and (object:GetHeight() or 0) >= height * 0.9 then return end
        end
        if kind == "Texture" and object.GetAlpha and object:GetAlpha() == 0 then return end
        spans[#spans + 1] = { math.max(bottom, objectBottom), math.min(top, objectTop) }
    end
    for _, child in ipairs({ frame:GetChildren() }) do occupy(child) end
    for _, region in ipairs({ frame:GetRegions() }) do occupy(region) end
    table.sort(spans, function(a, b) return a[1] < b[1] end)
    local bestBottom, bestHeight, cursor = bottom, 0, bottom
    for _, span in ipairs(spans) do
        if span[1] - cursor > bestHeight then bestBottom, bestHeight = cursor, span[1] - cursor end
        cursor = math.max(cursor, span[2])
    end
    if top - cursor > bestHeight then bestBottom, bestHeight = cursor, top - cursor end
    return bestBottom - bottom, bestHeight
end

-- Module art: ui.background(parent, key, overrides) = ui.motif with the module's registry entry. Returns nil for a key
-- without art.
function ui.background(parent, key, overrides)
    if not ui.motifSpec(key) then return nil end
    return ui.motif(parent, key, overrides)
end

function ui.heading(parent, template)
    local font = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormal")
    font:SetJustifyH("LEFT")
    font:SetWordWrap(false)
    font:SetTextColor(1, 0.82, 0)
    return font
end

function ui.text(parent, template, justify, color)
    local font = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    font:SetJustifyH(justify or "LEFT")
    font:SetWordWrap(false)
    if color then font:SetTextColor(color[1], color[2], color[3]) end
    return font
end

function ui.divider(parent)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetColorTexture(0.57, 0.41, 0.24, 0.55)
    return line
end

function ui.color(font, value)
    local c = value > 0 and ui.colors.green or value < 0 and ui.colors.red or ui.colors.white
    font:SetTextColor(c[1], c[2], c[3])
end

-- Sets text with the largest font that fits maxWidth (never truncates with "...").
local fitFonts = { "GameFontHighlightHuge", "GameFontHighlightLarge", "GameFontHighlight", "GameFontHighlightSmall" }
function ui.fit(font, value, maxWidth, fonts)
    font:SetText(value)
    for _, object in ipairs(fonts or fitFonts) do
        font:SetFontObject(object)
        if font:GetStringWidth() <= maxWidth then return true end
    end
    return false
end

-- Summary tile: icon + label on top, amount below (left aligned, fitted, never cut).
-- Optional progress bar (e.g. used bank slots).
function ui.tile(parent, icon, highlighted, small)
    local tile = ui.panel(parent, highlighted)
    tile.small = small
    tile.icon = tile:CreateTexture(nil, "ARTWORK")
    tile.icon:SetSize(small and 18 or 22, small and 18 or 22)
    tile.icon:SetPoint("TOPLEFT", 10, -9)
    tile.icon:SetTexture(icon)
    tile.label = ui.text(tile, "GameFontNormalSmall")
    tile.label:SetPoint("LEFT", tile.icon, "RIGHT", 7, 0)
    tile.label:SetPoint("RIGHT", tile, "RIGHT", -8, 0)
    tile.value = ui.text(tile, "GameFontHighlightHuge")
    tile.value:SetPoint("BOTTOMLEFT", 12, small and 8 or 11)
    tile:EnableMouse(true)
    tile:SetScript("OnEnter", function(self)
        if not self.hint then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(self.label:GetText() or "")
        GameTooltip:AddLine(self.hint, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    tile:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function tile.Set(label, value, color, hint)
        tile.label:SetText(label)
        tile.hint = hint
        local width = (tile.width or tile:GetWidth()) - 24
        ui.fit(tile.value, value, width,
            small and { "GameFontHighlightLarge", "GameFontHighlight", "GameFontHighlightSmall" } or nil)
        local c = color or ui.colors.white
        tile.value:SetTextColor(c[1], c[2], c[3])
    end
    function tile.Progress(fraction)
        if not tile.track then
            tile.track = tile:CreateTexture(nil, "ARTWORK")
            tile.track:SetHeight(4)
            tile.track:SetPoint("BOTTOMLEFT", 12, 5)
            tile.track:SetPoint("BOTTOMRIGHT", -12, 5)
            tile.track:SetColorTexture(1, 1, 1, 0.08)
            tile.bar = tile:CreateTexture(nil, "OVERLAY")
            tile.bar:SetHeight(4)
            tile.bar:SetPoint("BOTTOMLEFT", tile.track, "BOTTOMLEFT")
            tile.bar:SetColorTexture(1, 0.82, 0, 0.8)
        end
        tile.track:SetShown(fraction ~= nil)
        tile.bar:SetShown(fraction ~= nil and fraction > 0)
        if fraction then
            tile.bar:SetWidth(math.max(1, ((tile.width or tile:GetWidth()) - 24) * math.min(1, fraction)))
        end
    end
    return tile
end

-- Places tiles in one row, or a 2-column grid when tiles would get narrower than
-- minWidth. Returns the used height.
function ui.tileGrid(tiles, parent, top, width, height, minWidth)
    local gap = 8
    local perRow = #tiles
    while perRow > 1 and (width - gap * (perRow - 1)) / perRow < (minWidth or 150) do
        perRow = perRow == 4 and 2 or perRow - 1
    end
    local tileWidth = (width - gap * (perRow - 1)) / perRow
    for i, tile in ipairs(tiles) do
        local column, row = (i - 1) % perRow, math.floor((i - 1) / perRow)
        tile:ClearAllPoints()
        tile.width = tileWidth
        tile:SetSize(tileWidth, height)
        tile:SetPoint("TOPLEFT", parent, "TOPLEFT", column * (tileWidth + gap), -(top + row * (height + gap)))
    end
    local rows = math.ceil(#tiles / perRow)
    return rows * height + (rows - 1) * gap
end

function ui.empty(parent, icon)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetAllPoints()
    frame.icon = frame:CreateTexture(nil, "ARTWORK")
    frame.icon:SetSize(24, 24)
    frame.icon:SetPoint("CENTER", 0, 10)
    frame.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_Note_01")
    frame.icon:SetDesaturated(true)
    frame.icon:SetAlpha(0.45)
    -- an empty view explains itself in a readable light colour, not in the dim "disabled" grey
    frame.message = ui.text(frame, "GameFontHighlight", "CENTER", ui.colors.muted)
    frame.message:SetPoint("TOP", frame.icon, "BOTTOM", 0, -6)
    frame.message:SetPoint("LEFT", 10, 0)
    frame.message:SetPoint("RIGHT", -10, 0)
    frame.message:SetWordWrap(true)
    frame:Hide()
    function frame.Set(message)
        frame.message:SetText(message or "")
        frame:SetShown(message ~= nil)
    end
    return frame
end

-- Chart box: framed area, gold title, plot area with guide lines, value scale and an
-- empty state. box.Size(w, h) sets the box and records the plot size explicitly.
function ui.chart(parent, title, axes)
    local box = ui.panel(parent)
    box.axes = axes
    local heading = ui.sectionHeading(box)
    box.heading = heading
    box.title = { SetText = function(_, value) heading:SetHeaderText(value or "") end }
    box.title:SetText(title)
    box.plot = CreateFrame("Frame", nil, box)
    box.plotBackground = box.plot:CreateTexture(nil, "BACKGROUND", nil, -1)
    box.plotBackground:SetAllPoints()
    box.plotBackground:SetColorTexture(0.05, 0.035, 0.02, 0.35)
    box.yLabels, box.xLabels = {}, {}
    box.guides = {}
    for i = 1, 4 do
        local guide = box.plot:CreateTexture(nil, "BACKGROUND")
        guide:SetHeight(1)
        guide:SetColorTexture(0.85, 0.7, 0.45, i == 1 and 0.3 or 0.1)
        box.guides[i] = guide
    end
    box.scale = ui.text(box, "GameFontDisableSmall", "RIGHT")
    box.scale:SetPoint("TOPRIGHT", -14, -12)
    box.empty = ui.empty(box.plot)
    local TOP, BOTTOM = 40, axes and 28 or 14
    -- Plot area right of the value labels; left = measured width of the longest label.
    local function place(left)
        box.plotLeft = left
        box.plot:ClearAllPoints()
        box.plot:SetPoint("TOPLEFT", left, -TOP)
        box.plot:SetPoint("BOTTOMRIGHT", -14, BOTTOM)
        box.plotWidth = (box.width or 0) - left - 14
        box.plotHeight = (box.height or 0) - TOP - BOTTOM
    end
    function box.Size(width, height)
        box:SetSize(width, height)
        box.width, box.height = width, height
        place(14)
    end
    function box.Layout(showGuides)
        for i, guide in ipairs(box.guides) do
            guide:ClearAllPoints()
            local y = (box.plotHeight or 0) * (i - 1) / 3
            guide:SetPoint("BOTTOMLEFT", box.plot, "BOTTOMLEFT", 0, y)
            guide:SetPoint("BOTTOMRIGHT", box.plot, "BOTTOMRIGHT", 0, y)
            guide:SetShown(showGuides ~= false)
        end
    end
    -- Value labels at the guide lines (never truncated: the plot moves right instead).
    -- Call before drawing, because it changes plotWidth.
    function box.YAxis(values)
        local widest = 0
        for i = 1, 4 do
            local font = box.yLabels[i]
            if not font then
                font = ui.text(box, "GameFontDisableSmall", "RIGHT")
                box.yLabels[i] = font
            end
            font:SetText(values and values[i] or "")
            font:SetShown(values ~= nil)
            if values then widest = math.max(widest, font:GetStringWidth()) end
        end
        place(values and math.ceil(widest) + 22 or 14)
        for i = 1, 4 do
            local font = box.yLabels[i]
            font:ClearAllPoints()
            font:SetPoint("RIGHT", box, "BOTTOMLEFT", box.plotLeft - 6, BOTTOM + (box.plotHeight or 0) * (i - 1) / 3)
        end
    end
    function box.XAxis(times)
        for i, entry in ipairs(times or {}) do
            local font = box.xLabels[i]
            if not font then
                font = ui.text(box, "GameFontDisableSmall", "CENTER")
                box.xLabels[i] = font
            end
            font:ClearAllPoints()
            font:SetPoint("TOP", box.plot, "BOTTOMLEFT", entry[1], -6)
            font:SetText(entry[2])
            font:Show()
        end
        for i = #(times or {}) + 1, #box.xLabels do box.xLabels[i]:Hide() end
    end
    return box
end

-- Category rows (income sources / expense categories), shared by all finance views:
--   [icon] name ......................... amount
--          [track ===================]   96 %
-- 100 % fills the whole track. Returns the used height.
ui.CATEGORY_ROW = 42
function ui.categoryBars(box, color, icons, label, fallbackIcon)
    local rows = {}
    return function(list, total, emptyMessage)
        local width = box.plotWidth or 200
        for i, entry in ipairs(list) do
            local row = rows[i]
            if not row then
                row = CreateFrame("Frame", nil, box.plot)
                row:SetHeight(ui.CATEGORY_ROW - 6)
                row.icon = row:CreateTexture(nil, "ARTWORK")
                row.icon:SetSize(18, 18)
                row.icon:SetPoint("TOPLEFT", 0, 0)
                row.amount = ui.text(row, "GameFontHighlightSmall", "RIGHT")
                row.amount:SetPoint("TOPRIGHT", 0, -3)
                row.name = ui.text(row, "GameFontHighlightSmall")
                row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, -3)
                row.track = ui.barTrack(row, 14)
                row.track:SetPoint("TOPLEFT", 24, -21)
                row.percent = ui.text(row, "GameFontNormalSmall", "RIGHT")
                row.percent:SetPoint("TOPRIGHT", 0, -22)
                row:EnableMouse(true)
                row:SetScript("OnEnter", function(self)
                    if self.onEnter then self.onEnter(self) end
                end)
                row:SetScript("OnLeave", function() GameTooltip:Hide() end)
                rows[i] = row
            end
            local share = total > 0 and entry.amount / total or 0
            row.entry = entry
            row.onEnter = entry.tooltip
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -(i - 1) * ui.CATEGORY_ROW - 2)
            row:SetWidth(width)
            row.icon:SetTexture(icons[entry.category] or fallbackIcon)
            row.amount:SetText(entry.text)
            row.name:SetWidth(math.max(40, width - 24 - row.amount:GetStringWidth() - 10))
            row.name:SetText(label(entry.category))
            local trackWidth = math.max(40, width - 24 - 46)
            row.track:SetWidth(trackWidth)
            row.track.Set(share, color, trackWidth)
            row.percent:SetText(("%.0f %%"):format(share * 100))
            row:Show()
        end
        for i = #list + 1, #rows do rows[i]:Hide() end
        box.empty.Set(#list == 0 and emptyMessage or nil)
        return #list * ui.CATEGORY_ROW
    end
end

-- Bar fill with a subtle vertical gradient (SetGradient/CreateColor as in SkillScale.lua).
function ui.gradient(texture, color)
    texture:SetColorTexture(1, 1, 1, 1)
    if texture.SetGradient and CreateColor then
        texture:SetGradient("VERTICAL", CreateColor(color[1] * 0.55, color[2] * 0.55, color[3] * 0.55, 0.95),
            CreateColor(color[1], color[2], color[3], 0.95))
    else
        texture:SetColorTexture(color[1], color[2], color[3], 0.9)
    end
end

-- Blizzard top tabs (PanelTopTabButtonTemplate as used by other addons on this client), the one tab strip of every
-- ForeverCraft window (0.1.212): one font size for all tabs (the template's small font is replaced by the normal one),
-- the selected tab marked by a gold bar under its text, equal gaps;
-- opts.anchor = { point, relativeTo, relativePoint, x, y }
-- places the strip, opts.gap the space between tabs, opts.baseline draws one horizontal line along the lower edge.
ui.TAB_FONTS = { { "SetNormalFontObject", "GameFontNormal" }, { "SetHighlightFontObject", "GameFontHighlight" },
    { "SetDisabledFontObject", "GameFontHighlight" } }
function ui.tabs(parent, keys, label, onSelect, opts)
    opts = opts or {}
    local tabs = {}
    for i, key in ipairs(keys) do
        local tab = CreateFrame("Button", nil, parent, "PanelTopTabButtonTemplate")
        tab.key = key
        for _, call in ipairs(ui.TAB_FONTS) do
            local font = _G[call[2]]
            if font and tab[call[1]] then pcall(tab[call[1]], tab, font) end
        end
        tab.mark = tab:CreateTexture(nil, "OVERLAY")
        tab.mark:SetHeight(2)
        tab.mark:SetPoint("BOTTOMLEFT", 8, 3)
        tab.mark:SetPoint("BOTTOMRIGHT", -8, 3)
        tab.mark:SetColorTexture(1, 0.82, 0.3, 0.95)
        tab.mark:Hide()
        tab:SetScript("OnClick", function() onSelect(key) end)
        if i == 1 then
            local a = opts.anchor
            if a then tab:SetPoint(a[1], a[2], a[3], a[4], a[5])
            else tab:SetPoint("BOTTOMLEFT", parent, "TOPLEFT", 6, -2) end
        else tab:SetPoint("LEFT", tabs[i - 1], "RIGHT", opts.gap or 2, 0) end
        tabs[i] = tab
    end
    if opts.baseline and tabs[1] then
        tabs.baseline = parent:CreateTexture(nil, "ARTWORK")
        tabs.baseline:SetHeight(1)
        tabs.baseline:SetColorTexture(0.62, 0.43, 0.2, 0.9)
        tabs.baseline:SetPoint("TOPLEFT", tabs[1], "BOTTOMLEFT", -8, 0)
        tabs.baseline:SetPoint("RIGHT", parent, "RIGHT", -opts.baseline, 0)
    end
    function tabs.Update(selected)
        for _, tab in ipairs(tabs) do
            tab:SetText(label(tab.key))
            PanelTemplates_TabResize(tab, 20, nil, 80)
            if tab.key == selected then PanelTemplates_SelectTab(tab) else PanelTemplates_DeselectTab(tab) end
            tab.mark:SetShown(tab.key == selected)
        end
    end
    return tabs
end

-- Geometry report of a button or header element for the in-client check (/fcgeom): final size, visible texture size
-- (normal texture region and its atlas), every anchor, icon and label placement, parent. Read after all layout.
function ui.describe(frame, name)
    local function pt(f)
        local parts = {}
        for index = 1, (f.GetNumPoints and f:GetNumPoints() or 0) do
            local point, rel, relPoint, x, y = f:GetPoint(index)
            parts[#parts + 1] = string.format("%s>%s:%s %.1f,%.1f", tostring(point),
                rel and rel.GetName and rel:GetName() or (rel and "frame") or "nil", tostring(relPoint), x or 0, y or 0)
        end
        return table.concat(parts, " | ")
    end
    local w, h = frame:GetSize()
    local out = { string.format("%s: frame %.1fx%.1f, parent %s", name or "?", w or 0, h or 0,
        frame.GetParent and frame:GetParent() and (frame:GetParent():GetName() or "unnamed") or "nil") }
    out[#out + 1] = "  points: " .. pt(frame)
    local normal = frame.GetNormalTexture and frame:GetNormalTexture()
    if normal and normal.GetSize then
        local tw, th = normal:GetSize()
        out[#out + 1] = string.format("  normal texture %.1fx%.1f atlas=%s file=%s", tw or 0, th or 0,
            tostring(normal.GetAtlas and normal:GetAtlas() or nil),
            tostring(normal.GetTexture and normal:GetTexture() or nil))
    end
    if frame.icon and frame.icon.GetSize then
        local iw, ih = frame.icon:GetSize()
        out[#out + 1] = string.format("  icon %.1fx%.1f shown=%s %s", iw or 0, ih or 0,
            tostring(frame.icon:IsShown()), pt(frame.icon))
    end
    local text = frame.GetFontString and frame:GetFontString()
    if type(text) == "table" and text.GetStringWidth then
        out[#out + 1] = string.format("  text width %.1f %s", text:GetStringWidth() or 0, pt(text))
    end
    return table.concat(out, "\n")
end

-- Semi-transparent content surface for rows and table areas on top of a background scene: a dark wash in the BACKGROUND
-- layer of the row itself (no frame, no mouse handling), so the scene stays visible outside the information areas.
ui.GLASS = { 0.045, 0.033, 0.024, 0.62 }
function ui.rowGlass(frame, alpha)
    local texture = frame:CreateTexture(nil, "BACKGROUND", nil, 3)
    texture:SetAllPoints()
    texture:SetColorTexture(ui.GLASS[1], ui.GLASS[2], ui.GLASS[3], alpha or ui.GLASS[4])
    return texture
end

-- Category heading (profession, section): the client's own recipe-list category (dark brown bar, gold name, collapse
-- glyph at the right edge) with an icon at the left and the name starting after the icon, whatever the template anchors
-- (the template's own label is replaced by a label of ours, anchored to the icon, so nothing can overlap).
ui.CATEGORY_HEIGHT = 24
function ui.categoryHeading(parent, onClick)
    local control
    if _G.ProfessionsRecipeListCategoryMixin then
        control = CreateFrame("Button", nil, parent, "ProfessionsRecipeListCategoryTemplate")
        if control.RankBar then control.RankBar:Hide() end
        local glyph = control.GetCollapseButton and control:GetCollapseButton()
        if glyph and glyph.EnableMouse then glyph:EnableMouse(false) end     -- the whole bar is the click target
        control.native = true
    else
        control = CreateFrame("Button", nil, parent)
        control.bar = control:CreateTexture(nil, "BACKGROUND")
        control.bar:SetAllPoints()
        control.bar:SetColorTexture(0.11, 0.075, 0.045, 0.96)
    end
    control:SetHeight(ui.CATEGORY_HEIGHT)
    control:EnableMouse(true)
    control.icon = control:CreateTexture(nil, "ARTWORK")
    control.icon:SetSize(18, 18)
    control.icon:SetPoint("LEFT", 8, 0)
    control.title = control:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    control.title:SetJustifyH("LEFT")
    control.title:SetWordWrap(false)
    control.title:SetTextColor(1, 0.82, 0)
    control.title:SetPoint("LEFT", control.icon, "RIGHT", 8, 0)
    control.title:SetPoint("RIGHT", control, "RIGHT", -30, 0)
    control.sign = control:CreateTexture(nil, "OVERLAY")
    control.sign:SetSize(14, 14)
    control.sign:SetPoint("RIGHT", -8, 0)
    if onClick then control:SetScript("OnClick", onClick) end
    return control
end

-- name text, collapsed (nil = no glyph state), icon texture (nil = no icon)
function ui.setCategoryHeading(control, name, collapsed, icon)
    control.title:SetText(name or "")
    control.icon:SetShown(icon ~= nil)
    if icon then control.icon:SetTexture(icon) end
    control.title:ClearAllPoints()
    if icon then control.title:SetPoint("LEFT", control.icon, "RIGHT", 8, 0)
    else control.title:SetPoint("LEFT", control, "LEFT", 10, 0) end
    control.title:SetPoint("RIGHT", control, "RIGHT", -30, 0)
    -- the template's own label stays empty (only ours is shown)
    local native = control.Label
    if type(native) == "table" and native.SetText then native:SetText("") end
    if control.SetCollapseState and collapsed ~= nil then pcall(control.SetCollapseState, control, collapsed) end
    control.sign:SetShown(collapsed ~= nil)
    if collapsed ~= nil then
        local sign = collapsed and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up"
        control.sign:SetTexture(sign)
    end
end

-- Status bar: grey secondary text; full details in a tooltip when it does not fit.
function ui.statusBar(parent)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(18)
    local line = ui.divider(bar)
    line:SetPoint("TOPLEFT")
    line:SetPoint("TOPRIGHT")
    bar.text = ui.text(bar, "GameFontDisableSmall")
    bar.text:SetPoint("LEFT", 4, -2)
    bar.text:SetPoint("RIGHT", -4, -2)
    bar:EnableMouse(true)
    bar:SetScript("OnEnter", function(self)
        if not self.tooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        for i, entry in ipairs(self.tooltip) do
            if i == 1 then GameTooltip:SetText(entry) else GameTooltip:AddLine(entry, 1, 1, 1, true) end
        end
        GameTooltip:Show()
    end)
    bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function bar.Set(parts, title)
        bar.text:SetText(table.concat(parts, "  ·  "))
        bar.tooltip = { title or "" }
        for _, part in ipairs(parts) do bar.tooltip[#bar.tooltip + 1] = part end
    end
    return bar
end

-- Right-click context menu (MenuUtil as used by other addons on this client).
function ui.contextMenu(owner, entries)
    if not MenuUtil or not MenuUtil.CreateContextMenu then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        for _, entry in ipairs(entries) do root:CreateButton(entry[1], entry[2]) end
    end)
end

-- Character list shared by bank and finances: class icon, name (class colour, wraps to a
-- second line instead of being cut), level right aligned, module-specific line below.
-- opts: entries() -> list of keys incl. "*all"; info(key) -> name, level, detail, character;
-- selected() -> key; select(key); menu(key) -> context menu entries or nil.
function ui.characterList(parent, opts)
    local list = CreateFrame("Frame", nil, parent)
    local scroll = CreateFrame("ScrollFrame", nil, list, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", -24, 0)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    addon.HideUnusedScrollbar(scroll)
    local rows = {}
    function list.Refresh(width)
        local keys, y = opts.entries(), 0
        width = width or (ui.SIDEBAR_WIDTH - 40)
        for i, key in ipairs(keys) do
            local row = rows[i]
            if not row then
                row = CreateFrame("Button", nil, content)
                row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                row.active = row:CreateTexture(nil, "BACKGROUND")
                row.active:SetAllPoints()
                row.active:SetColorTexture(0.55, 0.4, 0.08, 0.35)
                row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
                row.icon = row:CreateTexture(nil, "ARTWORK")
                row.icon:SetSize(24, 24)
                row.icon:SetPoint("TOPLEFT", 4, -6)
                row.level = ui.text(row, "GameFontHighlightSmall", "RIGHT", ui.colors.grey)
                row.level:SetPoint("TOPRIGHT", -4, -6)
                row.name = ui.text(row, "GameFontNormal")
                row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 0)
                row.name:SetWordWrap(true)
                row.detail = ui.text(row, "GameFontHighlightSmall")
                row.detail:SetWordWrap(true)
                row.detail:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
                row:SetScript("OnClick", function(self, button)
                    if button == "RightButton" then
                        local entries = opts.menu and opts.menu(self.key)
                        if entries then ui.contextMenu(self, entries) end
                        return
                    end
                    opts.select(self.key)
                end)
                row:SetScript("OnEnter", function(self)
                    if not self.realm then return end
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText(self.name:GetText() or "")
                    GameTooltip:AddLine(self.realm, 0.68, 0.68, 0.68)
                    if opts.menuHint then GameTooltip:AddLine(opts.menuHint(), 0.68, 0.68, 0.68, true) end
                    GameTooltip:Show()
                end)
                row:SetScript("OnLeave", function() GameTooltip:Hide() end)
                rows[i] = row
            end
            local name, level, detail, character = opts.info(key)
            row.key, row.realm = key, character and character.realm
            row.active:SetShown(opts.selected() == key)
            local coords = character and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[character.class]
            if coords then
                row.icon:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
                row.icon:SetTexCoord(unpack(coords))
            else
                row.icon:SetTexture(opts.allIcon)
                row.icon:SetTexCoord(0, 1, 0, 1)
            end
            row.level:SetText(level or "")
            local nameWidth = width - 38 - (level and 26 or 4)
            row.name:SetWidth(nameWidth)
            row.name:SetText(name)
            local color = character and RAID_CLASS_COLORS and RAID_CLASS_COLORS[character.class]
            row.name:SetTextColor(color and color.r or 1, color and color.g or 0.82, color and color.b or 0)
            row.detail:SetWidth(width - 38)
            row.detail:SetText(detail or "")
            local height = math.max(44, 12 + row.name:GetStringHeight() + 2 + row.detail:GetStringHeight() + 8)
            row:SetSize(width, height)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -y)
            y = y + height + 2
            row:Show()
        end
        for i = #keys + 1, #rows do rows[i]:Hide() end
        content:SetSize(width, math.max(1, y))
    end
    return list
end

-- A window that is moved by its top left corner in screen units (the mini guide's way): the cursor keeps the
-- distance it had to the corner, a changing height never moves it, and the position is clamped to the screen.
-- store holds left, top and scale. -> { place(defaultLeft, defaultTop), start, stop, tick, dragging }
function ui.draggable(frame, store, widthOf)
    local drag
    local function cursor()
        local x, y = GetCursorPosition()
        local scale = UIParent:GetEffectiveScale()
        return x / scale, y / scale
    end
    local function inside(left, top)
        local scale = frame:GetScale()
        local width, height = UIParent:GetWidth(), UIParent:GetHeight()
        left = math.max(0, math.min(left, width - widthOf() * scale))
        top = math.min(height, math.max(top, math.min(height, frame:GetHeight() * scale)))
        return left, top
    end
    local function anchorAt(left, top)
        local scale = frame:GetScale()
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / scale, top / scale)
    end
    local mover = {}
    function mover.dragging() return drag ~= nil end
    function mover.place(defaultLeft, defaultTop)
        if drag then return end
        frame:SetScale(store.scale or 1)
        if store.left and store.top then anchorAt(inside(store.left, store.top))
        else anchorAt(inside(defaultLeft(), defaultTop())) end
    end
    function mover.start()
        if drag or InCombatLockdown() or not frame:GetLeft() then return end
        local scale = frame:GetScale()
        local x, y = cursor()
        drag = { x = frame:GetLeft() * scale - x, y = frame:GetTop() * scale - y }
        GameTooltip:Hide()
    end
    local function move()
        local x, y = cursor()
        store.left, store.top = inside(x + drag.x, y + drag.y)
        anchorAt(store.left, store.top)
    end
    function mover.stop()
        if not drag then return end
        if not (InCombatLockdown() and frame:IsProtected()) then move() end
        drag = nil
    end
    function mover.tick()
        if not drag then return end
        if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then mover.stop() else move() end
    end
    return mover
end

-- Navigation tooltip: module name, short description, key binding, unavailable reason.
-- status: a line or a list of lines about the area's current state (badges), shown below the description
function ui.navTooltip(owner, title, description, binding, unavailable, status)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title)
    if description then GameTooltip:AddLine(description, 1, 1, 1, true) end
    if type(status) == "string" then status = { status } end
    for _, line in ipairs(status or {}) do GameTooltip:AddLine(line, 0.55, 0.85, 0.45, true) end
    if binding then GameTooltip:AddLine(binding, 0.68, 0.68, 0.68) end
    if unavailable then GameTooltip:AddLine(unavailable, 1, 0.3, 0.25, true) end
    GameTooltip:Show()
end

-- The navigation rail of the whole addon. groups: lists of tabs, drawn top down with a thin bronze line between
-- the groups: { overview + guides }, { learned professions }, { tools }, { bank + finance }. Empty groups are
-- skipped. The icon stays at about 36 and shrinks (then the gaps) only when the window is too low, so every tab
-- stays reachable at any height and UI scale. -> the rail frame
local TAB_GAP, GROUP_GAP, ICON, PAD = 4, 16, 36, 6
function ui.layoutRail(root, groups)
    local list, count, first = {}, 0, nil
    for _, group in ipairs(groups) do
        local kept = {}
        -- a group may hold a nil (a hidden tool tab): look at every slot, ipairs would stop there
        for slot = 1, table.maxn(group) do
            local tab = group[slot]
            if tab then kept[#kept + 1] = tab; first = first or tab end
        end
        if #kept > 0 then list[#list + 1] = kept; count = count + #kept end
    end
    if not first then return end
    local rail = root.ForeverCraftRail
    if not rail then
        rail = CreateFrame("Frame", nil, root, "BackdropTemplate")
        rail:SetBackdrop(BACKDROP)
        rail:SetBackdropColor(0.16, 0.11, 0.07, 0.96)
        rail:SetBackdropBorderColor(0.57, 0.41, 0.24, 1)
        rail.separators = {}
        root.ForeverCraftRail = rail
    end
    local top = 30
    local tabHeight, tabWidth = first:GetHeight() or 50, first:GetWidth() or 50
    local available = (root:GetHeight() or 600) - top - 8
    local function needed(scale, tabGap, groupGap)
        return count * tabHeight * scale + (count - #list) * tabGap + (#list - 1) * groupGap + 2 * PAD
    end
    local scale = math.min(0.9, ICON / math.max(1, tabHeight))
    while scale > 0.4 and needed(scale, TAB_GAP, GROUP_GAP) > available do scale = scale - 0.01 end
    local tabGap, groupGap = TAB_GAP, GROUP_GAP
    if needed(scale, tabGap, groupGap) > available then
        local room = available - count * tabHeight * scale - 2 * PAD
        local factor = math.max(0.25, room / math.max(1, (count - #list) * tabGap + (#list - 1) * groupGap))
        tabGap, groupGap = tabGap * factor, groupGap * factor
    end
    local railWidth = tabWidth * scale + 10
    rail:ClearAllPoints()
    rail:SetPoint("TOPLEFT", root, "TOPRIGHT", -2, -top)
    rail:SetFrameLevel(math.max(0, first:GetFrameLevel() - 1))
    local y, line = PAD, 0
    for index, group in ipairs(list) do
        for position, tab in ipairs(group) do
            tab:SetScale(scale)
            tab:ClearAllPoints()
            tab:SetPoint("TOPLEFT", rail, "TOPLEFT", 5 / scale, -y / scale)
            y = y + tabHeight * scale + (position < #group and tabGap or 0)
        end
        if index < #list then
            line = line + 1
            local separator = rail.separators[line]
            if not separator then
                separator = rail:CreateTexture(nil, "ARTWORK")
                separator:SetColorTexture(0.85, 0.64, 0.33, 1)
                separator:SetHeight(2)
                rail.separators[line] = separator
            end
            separator:ClearAllPoints()
            separator:SetPoint("TOPLEFT", rail, "TOPLEFT", 5, -(y + groupGap / 2 - 1))
            separator:SetPoint("TOPRIGHT", rail, "TOPRIGHT", -5, -(y + groupGap / 2 - 1))
            separator:Show()
            y = y + groupGap
        end
    end
    for index = line + 1, #rail.separators do rail.separators[index]:Hide() end
    rail:SetSize(railWidth, y + PAD)
    -- a protected window cannot be changed in combat: the client would block the call (ADDON_ACTION_BLOCKED)
    local locked = InCombatLockdown and InCombatLockdown() and root.IsProtected and root:IsProtected()
    if root.SetClampRectInsets and not locked then root:SetClampRectInsets(0, railWidth, 0, 0) end
    return rail
end

-- A secure button makes every parent and anchor target protected, which would freeze the
-- professions window's layout in combat. Our secure buttons are disabled in combat anyway,
-- so they are detached just before the lockdown (PLAYER_REGEN_DISABLED) and restored after it.
local secureControls, parked = {}, {}
local holder = CreateFrame("Frame", nil, UIParent)
holder:Hide()

function addon.RegisterSecureControl(control)
    secureControls[#secureControls + 1] = control
end

-- For the interaction diagnosis: every registered secure control and the table of those that are parked.
function addon.SecureControlState() return secureControls, parked end

local function park(control)
    local state = { parent = control:GetParent(), points = {} }
    for index = 1, control:GetNumPoints() do state.points[index] = { control:GetPoint(index) } end
    parked[control] = state
    control:ClearAllPoints()
    control:SetParent(holder)
end

local function restore(control, state)
    control:SetParent(state.parent)
    for _, point in ipairs(state.points) do
        control:SetPoint(point[1], point[2] or state.parent, point[3], point[4], point[5])
    end
    parked[control] = nil
end

-- Short detach for layout work (0.1.211): a row that contains a secure control is protected, and the client refuses
-- to anchor such a frame to an unprotected one ("Cannot anchor protected frames to regions", seen in PlanTabs.stack).
-- The list therefore detaches the controls of a row, anchors the (now unprotected) row and attaches them again.
-- Returns true when the control was detached by this call (false: it was parked already, e.g. by combat).
function addon.DetachSecure(control)
    if parked[control] then return false end
    park(control)
    return true
end

-- Re-attaches a control detached with DetachSecure. When the client refuses (still protected), the control stays
-- parked, hidden and harmless; the next refresh tries again. -> true when attached
function addon.AttachSecure(control)
    local state = parked[control]
    if not state then return true end
    if InCombatLockdown and InCombatLockdown() then return false end
    if pcall(restore, control, state) then return true end
    pcall(control.ClearAllPoints, control)
    pcall(control.SetParent, control, holder)
    parked[control] = state
    return false
end

holder:RegisterEvent("PLAYER_REGEN_DISABLED")
holder:RegisterEvent("PLAYER_REGEN_ENABLED")
holder:SetScript("OnEvent", function(_, event)
    for _, control in ipairs(secureControls) do
        if event == "PLAYER_REGEN_DISABLED" then
            if not parked[control] then park(control) end
        elseif parked[control] then
            -- guarded: a control the client still refuses to attach stays parked (hidden, harmless) and is tried
            -- again with the next layout; an error here would stop the restore of every later control
            addon.AttachSecure(control)
        end
    end
end)

-- Context band (0.1.183) -----------------------------------------------------------------------------------
-- The grey area below the title bar of the profession window, shared by every docked ForeverCraft page: the
-- profession background art plus one standard line layout (icon, title, second line, right-aligned info).
-- Modules fill it with band.Set{ icon, title, subtitle, info } and keep their own content below it.
ui.BAND = { left = 62, top = 25, height = 44, icon = 36, text = 48 }

local CONTEXT_LOCALES = { "enUS", "deDE", "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW", "itIT", "zhCN" }
local CONTEXT = {
    ctxMaterials = { "Materials %d/%d", "Materialien %d/%d", "Matériaux %d/%d", "Materiales %d/%d",
        "Materiais %d/%d", "Материалы %d/%d", "재료 %d/%d", "材料 %d/%d", "Materiali %d/%d", "材料 %d/%d" },
    ctxMissing = { "%d missing", "%d fehlen", "%d manquants", "%d faltan", "%d faltam",
        "не хватает: %d", "부족 %d", "缺少 %d", "%d mancanti", "缺少 %d" },
    ctxSlots = { "Slots %d/%d", "Fächer %d/%d", "Emplacements %d/%d", "Huecos %d/%d", "Espaços %d/%d",
        "Ячейки %d/%d", "칸 %d/%d", "格數 %d/%d", "Slot %d/%d", "格数 %d/%d" },
}
if addon.strings then
    for key, values in pairs(CONTEXT) do
        for index, locale in ipairs(CONTEXT_LOCALES) do
            local catalog = addon.strings[locale]
            if not catalog then
                catalog = setmetatable({}, { __index = addon.strings.enUS })
                addon.strings[locale] = catalog
            end
            catalog[key] = values[index]
        end
    end
    addon.strings.enGB = addon.strings.enGB or addon.strings.enUS
    addon.strings.esMX = addon.strings.esMX or addon.strings.esES
end

function ui.ctx(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end

-- opts.bandOnly: the art covers only the band (shopping list); opts.inset: left/right margin of the art.
function ui.contextBand(root, nativeHeader, opts)
    opts = opts or {}
    local inset, B = opts.inset or 6, ui.BAND
    local band = {}
    local art = CreateFrame("Frame", nil, root)
    art:SetPoint("TOPLEFT", root, "TOPLEFT", inset, -21)
    if opts.bandOnly then art:SetPoint("BOTTOMRIGHT", root, "TOPRIGHT", -inset, -72)
    else art:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -6, 6) end
    art:SetFrameLevel(root:GetFrameLevel() + 2)
    art:SetClipsChildren(true)
    art:Hide()
    local canvas = CreateFrame("Frame", nil, art)
    canvas:SetPoint("TOPLEFT")
    canvas:SetPoint("TOPRIGHT")
    canvas:SetHeight(nativeHeader and nativeHeader:GetHeight() or root:GetHeight())
    local background = canvas:CreateTexture(nil, "BACKGROUND")
    background:SetAtlas(nativeHeader and nativeHeader:GetAtlas() or "Profession-Background-Template2")
    background:SetAllPoints()

    local head = CreateFrame("Frame", nil, art)
    head:SetPoint("TOPLEFT", root, "TOPLEFT", B.left, -B.top)
    head:SetPoint("TOPRIGHT", root, "TOPRIGHT", -10, -B.top)
    head:SetHeight(B.height)
    band.icon = head:CreateTexture(nil, "ARTWORK")
    band.icon:SetSize(B.icon, B.icon)
    band.icon:SetPoint("LEFT", 4, 0)
    band.info = ui.text(head, "GameFontHighlight", "RIGHT")
    band.info:SetPoint("TOPRIGHT", head, "TOPRIGHT", -6, -8)
    band.title = ui.heading(head, "GameFontNormalLarge")
    band.title:SetPoint("TOPLEFT", head, "TOPLEFT", B.text, -5)
    band.title:SetPoint("RIGHT", band.info, "LEFT", -8, 0)
    band.subtitle = ui.text(head, "GameFontHighlight")
    band.subtitle:SetPoint("TOPLEFT", head, "TOPLEFT", B.text, -27)
    band.subtitle:SetPoint("RIGHT", head, "RIGHT", -6, 0)
    band.art, band.head = art, head

    function band.Set(spec)
        spec = spec or {}
        band.icon:SetTexture(spec.icon)
        band.icon:SetShown(spec.icon ~= nil)
        band.title:SetText(spec.title or "")
        band.subtitle:SetText(spec.subtitle or "")
        band.info:SetText(spec.info or "")
    end
    return band
end

-- Window stacking ---------------------------------------------------------------------------------------------------
-- Two top-level windows of the same strata are drawn child by child unless one of them is raised as a whole: the rows
-- and buttons of one showed through the other. A stacked window is "toplevel" (raised with all its children when it is
-- shown or clicked) and shares the strata of the other addon windows it can overlap, so the last one used is
-- complete in front. The other ForeverGuild windows get the same treatment; they are looked up by name because
-- they may not exist yet.
ui.PARTNER_WINDOWS = { "ForeverGuildWindow", "ForeverGuildOrderWindow", "ForeverGuildBoardCatalog",
    "ForeverGuildSetupWindow", "ForeverGuildDiagnosticsWindow" }

function ui.windowStack(frame)
    local adopted, ticker = {}, nil
    frame:SetToplevel(true)

    local function adopt(partner, raise)
        if adopted[partner] then return end
        adopted[partner] = true
        local strata = partner:GetFrameStrata()
        if strata and strata ~= frame:GetFrameStrata() then frame:SetFrameStrata(strata) end
        partner:SetToplevel(true)
        if raise and partner:IsShown() then partner:Raise() end
    end

    -- true when a partner window is new to us
    local function scan(raise)
        for _, name in ipairs(ui.PARTNER_WINDOWS) do
            local partner = _G[name]
            if partner and not adopted[partner] and partner.SetToplevel then adopt(partner, raise) end
        end
    end

    frame:HookScript("OnShow", function(self)
        scan(false)
        self:Raise()
        -- a partner window created while this one is open is newer: it takes the front
        if C_Timer and C_Timer.NewTicker and not ticker then
            ticker = C_Timer.NewTicker(1, function() scan(true) end)
        end
    end)
    frame:HookScript("OnHide", function()
        if ticker then ticker:Cancel() ticker = nil end
    end)
    return scan
end

-- Design system (0.1.190) ------------------------------------------------------------------------------------------
-- One place for spacing, type, sizes and the three button kinds. Components read these values, nothing else in the
-- addon needs its own numbers for them.
ui.theme = {
    space = { xs = 2, sm = 4, md = 8, lg = 12, xl = 16 },
    font = { small = "GameFontNormalSmall", body = "GameFontHighlight", bodySmall = "GameFontHighlightSmall",
        title = "GameFontNormalLarge", muted = "GameFontDisableSmall" },
    -- central rhythm (WoW UI units): window inner margin, panel padding, gap between panels / controls, icon-text gap
    window = { inset = 12 }, panel = { pad = 12, gap = 8 }, section = 12, line = 4, bottom = 12,
    gap = { control = 6, panel = 8, icon = 8, action = 10 },
    icon = { small = 14, medium = 18, large = 24, standard = 24, action = 32, row = 32, nav = 36 },
    -- table / form rows: normal table row 28, form row 32, tall 44
    row = { compact = 24, normal = 28, form = 32, tall = 44 },
    -- form layout: outer margin of a page, inner padding, standard row, gap between controls and between groups
    layout = { outer = 16, inner = 12, row = 30, gap = 6, groupGap = 16, labelShare = 0.46, minLabel = 150 },
    -- button size classes: normal 26, compact 22, large (two-line actions) 50; a module's own SetHeight/SetSize
    -- is
    -- snapped to the nearest class (<= 24 compact, >= 36 large, else normal; a square request stays a square icon
    -- up to 28), so a local override can never undo the central sizes. The template (UIPanelButtonTemplate) is the
    -- client's art: its proportions are respected, deviations are documented in UI-DESIGN.md.
    button = { height = 28, compact = 22, large = 50, minHeight = 22, padding = 12, iconGap = 5, minWidth = 80,
        iconOnly = 24, squareMax = 28, icon = 16, actionMinWidth = 100 },
    -- the one standard of header, navigation and action bar (0.1.213): header button 24x24, navigation arrow 20x20,
    -- small icon button 22x22, action bar 46 high with 28 high buttons, 12 from the side edges
    -- 0.1.214: header buttons 20 (the 24 of 0.1.213 was too big for the title bar), arrows 24 (the page-arrow art has a
    -- transparent border, 20 looked small next to the buttons), close button 6 from the right and 5 from the top edge
    header = { button = 20, arrow = 24, iconButton = 22, height = 20, closeX = 6, axis = -12, gap = 4 },
    actionBar = { height = 46, edge = 12, gap = 10 },
    -- warm dark surfaces, bronze edges, gold accents
    surface = { 0.095, 0.07, 0.05, 0.96 }, edge = { 0.36, 0.27, 0.19, 1 }, edgeStrong = { 0.57, 0.41, 0.24, 1 },
    hover = { 0.85, 0.64, 0.33, 0.16 },       -- row highlight: bronze, never blue
    muted = { 0.68, 0.68, 0.68 },
}

-- Row highlight shared by every clickable table row: a soft bronze wash instead of Blizzard's blue/white glow.
function ui.rowHighlight(row)
    row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    local texture = row.GetHighlightTexture and row:GetHighlightTexture()
    if texture and texture.SetVertexColor then
        local c = ui.theme.hover
        texture:SetVertexColor(c[1], c[2], c[3], 1)
        texture:SetAlpha(c[4])
    end
end

-- Button kinds. Every kind has the same five states: normal, hover, pressed, selected, disabled.
-- A look is { bg = tint of the dark leather texture, edge = tint of the bronze/brass frame, text, glow = hover wash }.
-- Typography: ten roles, each one native font object (and a colour where the object's own is not wanted). Modules ask
-- for a role (ui.applyFont) instead of choosing sizes; comparable elements therefore always look the same.
ui.FONTS = {
    windowTitle = { "GameFontNormalLarge" },       -- main heading of a window
    moduleTitle = { "GameFontNormalLarge" },       -- title in the context header
    boxTitle = { "GameFontNormal" },               -- profession boxes, crafting log
    sectionTitle = { "GameFontNormalSmall" },      -- statistics, skill gain, materials
    standardText = { "GameFontHighlightSmall" },   -- descriptions, information
    -- rank, sub titles: readable warm light, not the "disabled" grey
    secondaryText = { "GameFontHighlightSmall", 0.82, 0.76, 0.66 },
    numbers = { "GameFontHighlight" },             -- amounts, costs, skill figures
    buttonText = { "GameFontNormal" },             -- normal action buttons (the template's own lettering)
    actionTitle = { "GameFontHighlight" },         -- large action buttons
    actionSub = { "GameFontNormalSmall" },         -- description of large action buttons
}

function ui.applyFont(fontString, role)
    local entry = ui.FONTS[role] or ui.FONTS.standardText
    fontString:SetFontObject(entry[1])
    if entry[2] then fontString:SetTextColor(entry[2], entry[3], entry[4]) end
    return fontString
end

-- Buttons are the client's own UIPanelButtonTemplate (frame art, hover, pressed, disabled and highlight textures are
-- the game's); ForeverCraft only chooses the lettering: primary = white, secondary = the template's gold, critical =
-- red with an icon (never colour alone). The fonts are font objects, so the client's own enabled/disabled/highlight
-- switching keeps working.
local CRITICAL_ICON = "Interface\\Buttons\\UI-GroupLoot-Pass-Up"
local function buttonFont(name, red, green, blue)
    if not CreateFont then return "GameFontNormal" end
    local font = CreateFont(name)
    font:CopyFontObject("GameFontNormal")
    font:SetTextColor(red, green, blue)
    return font
end
-- disabled lettering: light grey (0.72), readable on the template's dark disabled art; the dimming itself comes from
-- the template only, nothing is added on top
local DISABLED_FONT = buttonFont("ForeverCraftButtonDisabled", 0.72, 0.72, 0.72)
local BUTTON_FONTS = {
    primary = { normal = "GameFontHighlight", highlight = "GameFontHighlight", disabled = DISABLED_FONT },
    secondary = { normal = "GameFontNormal", highlight = "GameFontHighlight", disabled = DISABLED_FONT },
    critical = { normal = buttonFont("ForeverCraftButtonCritical", 1, 0.45, 0.4),
        highlight = buttonFont("ForeverCraftButtonCriticalHighlight", 1, 0.7, 0.65), disabled = DISABLED_FONT },
}
ui.BUTTON_KINDS = BUTTON_FONTS

-- The shared button. opts: kind ("primary" | "secondary" | "critical"), text, icon (texture path), width (default:
-- fits the text), height, tooltip ({ title, body } or a string), minWidth.
-- Behaves like a Blizzard button for callers: SetText, GetFontString, SetEnabled, Enable, Disable, OnClick. Extra:
--   button.SetKind(kind)  button.SetSelected(flag)  button.SetIcon(path)  button.Fit(minWidth, maxWidth)
--   button.SetTooltip(title, body)  button.SetDisabledReason(text): why the button cannot be used right now,
--   shown in its tooltip while it is disabled (an unusable button must always say why).
function ui.button(parent, opts)
    opts = opts or {}
    local T = ui.theme.button
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:RegisterForClicks("LeftButtonUp")
    button.kind = opts.kind or "secondary"
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetSize(T.icon, T.icon)
    button.icon:Hide()
    -- the template's own lettering (its FontString); a template-less frame gets one of its own
    local label = button.GetFontString and button:GetFontString()
    if type(label) ~= "table" then label = button:CreateFontString(nil, "OVERLAY", "GameFontNormal") end
    label:SetJustifyH("CENTER")
    label:SetWordWrap(false)
    button.label = label
    if button.SetPushedTextOffset then button:SetPushedTextOffset(0, 0) end
    local state = { hover = false, down = false, selected = false, disabled = false }
    local rawLock, rawUnlock = button.LockHighlight, button.UnlockHighlight

    local function paint()
        local fonts = BUTTON_FONTS[button.kind] or BUTTON_FONTS.secondary
        if button.SetNormalFontObject then
            button:SetNormalFontObject(fonts.normal)
            button:SetHighlightFontObject(fonts.highlight)
            button:SetDisabledFontObject(fonts.disabled)
        end
        button.pressOffset = state.down and 1 or 0
        button.icon:SetDesaturated(state.disabled)
        -- one darkening only: the template's disabled art and font already dim the button, the icon is desaturated
        button.icon:SetAlpha(state.disabled and 0.75 or 1)
    end

    -- whether the text wraps: kept here, the client has no reliable FontString getter for it (a call of
    -- label:GetWordWrap() stopped the whole list view with a Lua error in 0.1.215)
    local wrapState = { on = false }
    local arrange
    local rawSetWidth, rawSetSize, rawSetHeight = button.SetWidth, button.SetSize, button.SetHeight
    -- an explicit width or size from the caller wins over fitting to the text; a height never goes below minHeight
    button.SetWidth = function(self, width) button.fixedWidth = true; rawSetWidth(self, width); arrange() end
    local classHeight
    local function snapped(height, width)
        if not height then return T.height end
        if width and width == height and height <= T.squareMax then return height end   -- square icon button
        if height <= T.compact + 2 then return T.compact end
        if height >= T.large - 6 then return T.large end
        return T.height
    end
    button.SetSize = function(self, width, height)
        button.fixedWidth = true
        classHeight = snapped(height, width)
        rawSetSize(self, width, classHeight)
        arrange()
    end
    button.SetHeight = function(self, height)
        classHeight = snapped(height)
        rawSetHeight(self, classHeight)
    end
    -- a chosen button (tab-like use) keeps the template's own highlight texture
    button.LockHighlight = function()
        state.selected = true
        if rawLock then rawLock(button) end
        paint()
    end
    button.UnlockHighlight = function()
        state.selected = false
        if rawUnlock then rawUnlock(button) end
        paint()
    end

    -- icon (if any) and text centred together as one block
    arrange = function()
        local hasIcon = button.icon:IsShown()
        -- a width given by the caller is a minimum: a longer text (translation) widens the button, never cuts the text
        if button.fixedWidth then
            local text = label:GetText() or ""
            local needed = math.ceil(label:GetStringWidth()) + 2 * T.padding
            if hasIcon then needed = needed + button.icon:GetWidth() + (text ~= "" and T.iconGap or 0) end
            if text ~= "" and (button:GetWidth() or 0) < needed then rawSetWidth(button, needed) end
        end
        label:ClearAllPoints()
        button.icon:ClearAllPoints()
        local width = button:GetWidth() or 0
        local o = button.pressOffset or 0
        local room = math.max(10, width - 2 * T.padding)
        if hasIcon and (label:GetText() or "") == "" then
            button.icon:SetPoint("CENTER", o, -o)
        elseif hasIcon then
            -- Icon and text are ONE block (icon, iconGap, text), centred in the button. The text field is exactly as
            -- wide as the text and left aligned: a field as wide as the button with centred text (the old layout)
            -- put the text far from the icon, at the opposite end of the button.
            local iconWidth = button.icon:GetWidth()
            local free = math.max(10, room - iconWidth - T.iconGap)
            local textWidth = math.min(math.ceil(label:GetStringWidth()) + 1, free)
            if wrapState.on then textWidth = free end
            label:SetJustifyH("LEFT")
            label:SetWidth(textWidth)
            local block = iconWidth + T.iconGap + textWidth
            button.icon:SetPoint("LEFT", button, "CENTER", -block / 2 + o, -o)
            label:SetPoint("LEFT", button.icon, "RIGHT", T.iconGap, 0)
            return
        else
            label:SetPoint("CENTER", o, -o)
        end
        label:SetJustifyH("CENTER")
        label:SetWidth(room)
    end

    classHeight = opts.size and T[opts.size] or snapped(opts.height)
    local function fit(minimum, maximum)
        local text = label:GetText() or ""
        local width = math.ceil(label:GetStringWidth()) + 2 * T.padding
        if button.icon:IsShown() then width = width + button.icon:GetWidth() + (text ~= "" and T.iconGap or 0) end
        if text == "" then width = T.iconOnly end
        width = math.max(minimum or opts.minWidth or (text == "" and T.iconOnly or T.minWidth), width)
        -- a text longer than the room it may take wraps onto a second line and the button grows in height; it is
        -- never cut off
        local wrapped = maximum and width > maximum
        if wrapped then width = maximum end
        rawSetWidth(button, width)
        wrapState.on = wrapped and true or false
        label:SetWordWrap(wrapState.on)
        arrange()
        -- wrapped text grows the button (a class height is the minimum); the raw setter is used on purpose
        if wrapped then
            rawSetHeight(button, math.max(classHeight, math.ceil(label:GetStringHeight()) + 12))
        else
            rawSetHeight(button, classHeight)
        end
        return width
    end
    button.Fit = fit
    -- the template may re-anchor its lettering when it is shown: our block arrangement is applied again then
    button:HookScript("OnShow", function() arrange() end)
    local rawSetText = button.SetText
    button.SetText = function(_, text)
        rawSetText(button, text or "")
        if rawget(button, "label") ~= nil and label:GetText() ~= (text or "") then label:SetText(text or "") end
        if not button.fixedWidth then fit() else arrange() end
    end
    button.GetFontString = function() return label end
    button.SetIcon = function(_, path)
        button.icon:SetTexture(path)
        button.icon:SetShown(path ~= nil)
        if not button.fixedWidth then fit() else arrange() end
    end
    button.SetKind = function(_, kind)
        button.kind = kind
        if kind == "critical" and not button.icon:IsShown() then button.SetIcon(button, CRITICAL_ICON) end
        paint()
    end
    button.SetSelected = function(_, flag)
        if flag then button.LockHighlight(button) else button.UnlockHighlight(button) end
    end
    button.IsSelected = function() return state.selected end
    local setEnabled = button.SetEnabled
    button.SetEnabled = function(self, enabled)
        state.disabled = not enabled
        if setEnabled then setEnabled(self, enabled) end
        paint()
    end
    button.Enable = function(self) self:SetEnabled(true) end
    button.Disable = function(self) self:SetEnabled(false) end
    button.SetDisabledReason = function(_, reason) button.disabledReason = reason end
    button.SetTooltip = function(_, title, body) button.tip = { title = title, body = body } end

    button:HookScript("OnEnter", function(self)
        state.hover = true
        paint()
        local tip = self.tip
        if not (tip or (state.disabled and self.disabledReason)) then return end
        if self.suppressTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText((tip and tip.title) or label:GetText() or "")
        if tip and tip.body then GameTooltip:AddLine(tip.body, 1, 1, 1, true) end
        if state.disabled and self.disabledReason then GameTooltip:AddLine(self.disabledReason, 1, 0.55, 0.45, true) end
        GameTooltip:Show()
    end)
    button:HookScript("OnLeave", function(self)
        state.hover, state.down = false, false
        paint()
        if self.tip or self.disabledReason then GameTooltip:Hide() end
    end)
    button:HookScript("OnMouseDown", function()
        if not state.disabled then state.down = true; paint(); arrange() end
    end)
    button:HookScript("OnMouseUp", function() state.down = false; paint(); arrange() end)

    if opts.width then button:SetWidth(opts.width) end
    rawSetHeight(button, classHeight)
    button.criticalDefaultIcon = CRITICAL_ICON
    if opts.kind == "critical" and not opts.icon then opts.icon = CRITICAL_ICON end
    if opts.icon then button.icon:SetTexture(opts.icon); button.icon:Show() end
    if opts.tooltip then
        if type(opts.tooltip) == "table" then button.tip = { title = opts.tooltip[1], body = opts.tooltip[2] }
        else button.tip = { title = opts.text, body = opts.tooltip } end
    end
    if opts.text then label:SetText(opts.text) end
    if button.fixedWidth then arrange() else fit() end
    paint()
    return button
end

-- The large two-line action button (icon, title, sub line): a dark panel in the ForeverGuild panel recipe (dialog
-- background tint, tooltip border, bronze edge), with the client's auction-house navigation highlight on hover. Dark
-- and quiet on purpose: the red action template is too dominant at this size and no other native large-button
-- template is proven in the Forever client. Height theme.button.large, icon theme.icon.action, fonts from ui.FONTS.
function ui.largeButton(parent)
    local T = ui.theme
    local control = CreateFrame("Button", nil, parent, "BackdropTemplate")
    control:SetHeight(T.button.large)
    -- dark brown face, a little lighter than the surrounding surface (#1b1410-ish), under a continuous gold frame
    control.base = control:CreateTexture(nil, "BACKGROUND", nil, -8)
    control.base:SetPoint("TOPLEFT", 3, -3)
    control.base:SetPoint("BOTTOMRIGHT", -3, 3)
    control.base:SetColorTexture(0.17, 0.125, 0.085, 1)
    control:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border", edgeSize = 12,
        insets = { left = 4, right = 4, top = 4, bottom = 4 } })
    local function look(state)
        if state == "disabled" then
            control.base:SetColorTexture(0.12, 0.10, 0.08, 1)
            control:SetBackdropColor(0.20, 0.17, 0.14, 0.30)
            control:SetBackdropBorderColor(0.42, 0.36, 0.28)
        elseif state == "down" then
            control.base:SetColorTexture(0.12, 0.09, 0.06, 1)
            control:SetBackdropColor(0.20, 0.15, 0.10, 0.50)
            control:SetBackdropBorderColor(0.62, 0.50, 0.30)
        else
            control.base:SetColorTexture(0.17, 0.125, 0.085, 1)
            control:SetBackdropColor(0.34, 0.25, 0.17, 0.32)
            control:SetBackdropBorderColor(0.78, 0.63, 0.41)
        end
    end
    look("normal")
    if control.SetHighlightAtlas then control:SetHighlightAtlas("auctionhouse-nav-button-highlight", "ADD") end
    control.icon = control:CreateTexture(nil, "ARTWORK", nil, 2)
    control.icon:SetSize(T.icon.action, T.icon.action)
    control.icon:SetPoint("LEFT", T.panel.pad, 0)
    local textLeft = T.panel.pad + T.icon.action + T.gap.action
    -- title and sub line form one block (4 units apart), left aligned and centred on the button's middle line
    control.title = ui.applyFont(control:CreateFontString(nil, "OVERLAY"), "actionTitle")
    control.title:SetPoint("BOTTOMLEFT", control, "LEFT", textLeft, 2)
    control.title:SetPoint("RIGHT", -T.panel.pad, 0)
    control.title:SetJustifyH("LEFT")
    control.title:SetWordWrap(false)
    control.sub = ui.applyFont(control:CreateFontString(nil, "OVERLAY"), "actionSub")
    control.sub:SetPoint("TOPLEFT", control, "LEFT", textLeft, -2)
    control.sub:SetPoint("RIGHT", -T.panel.pad, 0)
    control.sub:SetJustifyH("LEFT")
    control.sub:SetWordWrap(false)
    local setEnabled = control.SetEnabled
    control.SetEnabled = function(self, enabled)
        if setEnabled then setEnabled(self, enabled) end
        look(enabled and "normal" or "disabled")
        control.icon:SetDesaturated(not enabled)
        control.icon:SetAlpha(enabled and 1 or 0.5)
        control.title:SetAlpha(enabled and 1 or 0.55)
        control.sub:SetAlpha(enabled and 1 or 0.55)
    end
    control:HookScript("OnMouseDown", function(self) if self:IsEnabled() then look("down") end end)
    control:HookScript("OnMouseUp", function(self) look(self:IsEnabled() and "normal" or "disabled") end)
    control:HookScript("OnLeave", function() GameTooltip:Hide() end)
    return control
end

-- A bar of actions with proportional buttons: every button is as wide as its text and icon need (never stretched),
-- left, centre and right groups. spec = { left = { b1, ... }, center = { ... }, right = { ... } } of ui.button's.
-- Returns the bar; bar.Layout() re-places the buttons (call it after changing texts).
function ui.actionBar(parent, spec)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(ui.theme.actionBar.height)
    bar.line = ui.divider(bar)
    bar.line:SetPoint("TOPLEFT")
    bar.line:SetPoint("TOPRIGHT")
    local groups = { spec.left or {}, spec.center or {}, spec.right or {} }
    function bar.Layout()
        local A, B = ui.theme.actionBar, ui.theme.button
        local gap, edge = A.gap, A.edge
        -- one height class; width from the real text (never below the minimum)
        for _, group in ipairs(groups) do
            for _, button in ipairs(group) do
                if button.Fit then button.Fit() end
                button:SetHeight(B.height)
            end
        end
        local left = groups[1]
        for index, button in ipairs(left) do
            button:ClearAllPoints()
            if index == 1 then button:SetPoint("LEFT", bar, "LEFT", edge, 0)
            else button:SetPoint("LEFT", left[index - 1], "RIGHT", gap, 0) end
        end
        -- the right group is listed left to right, so it is laid out from the right edge
        local right = groups[3]
        for index, button in ipairs(right) do
            button:ClearAllPoints()
            if index == #right then button:SetPoint("RIGHT", bar, "RIGHT", -edge, 0)
            else button:SetPoint("RIGHT", right[index + 1], "LEFT", -gap, 0) end
        end
        -- the centre is anchored to the bar's own centre (a single button directly by its CENTER, independent of its
        -- width and of when the text was set); several buttons are placed as one group around that centre
        local center = groups[2]
        if #center == 1 then
            center[1]:ClearAllPoints()
            center[1]:SetPoint("CENTER", bar, "CENTER", 0, 0)
        else
            local total = math.max(0, #center - 1) * gap
            for _, button in ipairs(center) do total = total + button:GetWidth() end
            local x = -total / 2
            for _, button in ipairs(center) do
                button:ClearAllPoints()
                button:SetPoint("LEFT", bar, "CENTER", x, 0)
                x = x + button:GetWidth() + gap
            end
        end
    end
    -- a new text or icon changes the width of a button: the bar is laid out again, whenever that happens
    for _, group in ipairs(groups) do
        for _, button in ipairs(group) do
            for _, method in ipairs({ "SetText", "SetIcon" }) do
                local original = button[method]
                if original then
                    button[method] = function(self, ...)
                        original(self, ...)
                        bar.Layout()
                    end
                end
            end
        end
    end
    bar:HookScript("OnShow", function() bar.Layout() end)
    bar.Layout()
    return bar
end
