local _, addon = ...

-- 0.1.217: the companion window "Planned crafts" at the right edge of the professions window.
--
-- It is only another view of the one shopping and farming plan (ForeverCraftShopping, read through
-- addon.GetPlanRows like the list does): no plan of its own, no second material calculation, no queue. It shows
-- the entries of the profession that is open, follows the plan and the bags, and takes the player to a recipe with
-- the same navigation as the list ("go to recipe", addon.ShowRecipe). Crafting is never started here: the craft
-- buttons of the professions window stay the only way, and an entry only counts as made after the game confirmed
-- the cast (CraftingController.lua).

local companion = {}
addon.planCompanion = companion

-- luacheck: push max_line_length 1100
local LOCALES = { "enUS", "deDE", "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW", "itIT", "zhCN" }
local texts = {
pcTitle = { "Planned crafts", "Geplante Herstellungen", "Fabrications prévues", "Fabricaciones planificadas", "Criações planejadas", "Запланированное изготовление", "계획된 제작", "計畫製作", "Creazioni pianificate", "计划制作" },
pcGoto = { "Go to recipe", "Zum Rezept", "Voir la recette", "Ir a la receta", "Ir à receita", "К рецепту", "제법으로 이동", "前往配方", "Vai alla ricetta", "前往配方" },
pcGotoTip = { "Opens the profession, selects the recipe and takes over the open quantity. You start crafting with the craft buttons.", "Öffnet den Beruf, wählt das Rezept und übernimmt die offene Menge. Die Herstellung startest du mit den Herstellen-Schaltflächen.", "Ouvre le métier, sélectionne la recette et reprend la quantité restante. Vous lancez la fabrication avec les boutons de fabrication.", "Abre la profesión, selecciona la receta y toma la cantidad pendiente. Tú inicias la fabricación con los botones de fabricar.", "Abre a profissão, seleciona a receita e assume a quantidade em aberto. Você inicia a criação com os botões de criar.", "Открывает профессию, выбирает рецепт и берёт оставшееся количество. Изготовление вы запускаете кнопками создания.", "전문 기술을 열고 제법을 선택하며 남은 수량을 가져옵니다. 제작은 제작 버튼으로 직접 시작합니다.", "開啟專業、選取配方並採用尚未完成的數量。請用製作按鈕自行開始製作。", "Apre la professione, seleziona la ricetta e prende la quantità rimasta. La creazione si avvia con i pulsanti di creazione.", "打开专业技能，选中配方并采用剩余数量。请使用制作按钮自行开始制作。" },
pcMade = { "%d/%d crafted", "%d/%d hergestellt", "%d/%d fabriqué", "%d/%d fabricado", "%d/%d criado", "создано: %d/%d", "%d/%d 제작함", "已製作 %d/%d", "%d/%d creato", "已制作 %d/%d" },
pcMatOk = { "Materials available", "Material vorhanden", "Composants disponibles", "Materiales disponibles", "Materiais disponíveis", "Материалы есть", "재료 충분", "材料足夠", "Materiali disponibili", "材料充足" },
pcMatSome = { "Materials for %d", "Material für %d", "Composants pour %d", "Materiales para %d", "Materiais para %d", "Материалов на %d", "%d개분 재료", "材料足夠製作 %d 個", "Materiali per %d", "材料可制作 %d 个" },
pcMatNone = { "Materials missing", "Material fehlt", "Composants manquants", "Faltan materiales", "Materiais faltando", "Не хватает материалов", "재료 부족", "缺少材料", "Materiali mancanti", "缺少材料" },
pcCooldown = { "Cooldown: %s", "Abklingzeit: %s", "Récupération : %s", "Reutilización: %s", "Recarga: %s", "Перезарядка: %s", "재사용 대기시간: %s", "冷卻時間：%s", "Ricarica: %s", "冷却时间：%s" },
pcNotLearned = { "Recipe not learned yet", "Rezept noch nicht erlernt", "Recette pas encore apprise", "Receta aún no aprendida", "Receita ainda não aprendida", "Рецепт ещё не изучен", "아직 배우지 않은 제법", "尚未學會配方", "Ricetta non ancora appresa", "尚未学会配方" },
pcNoProfession = { "This character does not know the profession of this recipe.", "Dieser Charakter beherrscht den Beruf dieses Rezepts nicht.", "Ce personnage ne connaît pas le métier de cette recette.", "Este personaje no conoce la profesión de esta receta.", "Este personagem não tem a profissão desta receita.", "Этот персонаж не владеет профессией этого рецепта.", "이 캐릭터는 이 제법의 전문 기술을 익히지 않았습니다.", "此角色不具備此配方的專業。", "Questo personaggio non conosce la professione di questa ricetta.", "该角色没有此配方所需的专业技能。" },
pcPlanned = { "Planned", "Eingeplant", "Planifié", "Planificado", "Planejado", "В плане", "계획됨", "已計畫", "Pianificato", "已计划" },
pcCollapse = { "Collapse", "Einklappen", "Réduire", "Contraer", "Recolher", "Свернуть", "접기", "收合", "Comprimi", "收起" },
pcClose = { "Close", "Schließen", "Fermer", "Cerrar", "Fechar", "Закрыть", "닫기", "關閉", "Chiudi", "关闭" },
pcCloseTip = { "Stays closed until you reopen it with the small button at the edge of the professions window.", "Bleibt geschlossen, bis du es mit der kleinen Schaltfläche am Rand des Berufsfensters wieder öffnest.", "Reste fermée jusqu'à ce que vous la rouvriez avec le petit bouton au bord de la fenêtre des métiers.", "Permanece cerrada hasta que la vuelvas a abrir con el pequeño botón en el borde de la ventana de profesiones.", "Permanece fechada até você reabri-la com o pequeno botão na borda da janela de profissões.", "Остаётся закрытым, пока вы не откроете его снова маленькой кнопкой у края окна профессий.", "전문 기술 창 가장자리의 작은 버튼으로 다시 열 때까지 닫혀 있습니다.", "會保持關閉，直到你用專業視窗邊緣的小按鈕再次開啟。", "Resta chiusa finché non la riapri con il piccolo pulsante sul bordo della finestra delle professioni.", "会保持关闭，直到你用专业窗口边缘的小按钮再次打开。" },
pcOpen = { "Show planned crafts", "Geplante Herstellungen anzeigen", "Afficher les fabrications prévues", "Mostrar fabricaciones planificadas", "Mostrar criações planejadas", "Показать запланированное изготовление", "계획된 제작 보기", "顯示計畫製作", "Mostra fabbricazioni pianificate", "显示计划制作" },
pcExpand = { "Expand", "Ausklappen", "Développer", "Expandir", "Expandir", "Развернуть", "펼치기", "展開", "Espandi", "展开" },
}
for key, values in pairs(texts) do
    for index, locale in ipairs(LOCALES) do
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
-- luacheck: pop

local function text(key) return addon.GetText()[key] or addon.strings.enUS[key] or key end

local WIDTH, GAP, ROW_MIN = 380, 14, 58
local BUTTON_WIDTH, BUTTON_HEIGHT = 96, 22
local COLLAPSED_HEIGHT = 58
local GREEN, ORANGE, RED, BLUE = "7aed75", "ffbf61", "ff6a5a", "73bfff"

local panel, env
local rows = {}
local pending

local function colored(code, value) return "|cff" .. code .. value .. "|r" end

------------------------------------------------------------------------------
-- Data: read from the plan, nothing is stored or calculated a second time
------------------------------------------------------------------------------
-- Open crafts of the entries of one profession, in the order of the list (addon.GetPlanRows).
function companion.Jobs(professionID)
    local list = {}
    if not professionID or not ForeverCraftShopping or next(ForeverCraftShopping) == nil then return list end
    for _, job in ipairs(addon.GetPlanRows(ForeverCraftShopping)) do
        local entry = job.entry
        if not job.finished and not entry.buyOnly and entry.professionID == professionID then
            job.quantity = entry.target and entry.target - (entry.done or 0)
                or addon.GetLegacyPlanQuantity(job.id, entry)
            if (job.quantity or 0) > 0 then list[#list + 1] = job end
        end
    end
    return list
end

-- The lines of one entry as plain data: made/target, open, material state, remarks.
-- -> { made, target, open, material = "ok" | "some" | "none" | nil, craftable, notes = { { text, color } } }
function companion.Status(job)
    local entry = job.entry
    local status = { open = job.quantity or 0, notes = {} }
    if entry.target then status.made, status.target = entry.done or 0, entry.target end
    local craftable = job.craftable
    if craftable then
        status.craftable = craftable
        status.material = craftable >= status.open and "ok" or craftable > 0 and "some" or "none"
    end
    -- what keeps an entry from being crafted: cooldown, a recipe that is not learned
    local cooldown = addon.craft and addon.craft.env.cooldown(job.id)
    if cooldown then
        local remaining = addon.FormatRemaining and addon.FormatRemaining(cooldown) or tostring(math.ceil(cooldown))
        status.notes[#status.notes + 1] = { text("pcCooldown"):format(remaining), RED }
    end
    local info = C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(job.id)
    if job.note then
        status.notes[#status.notes + 1] = { job.note, RED }
    elseif info and info.learned == false then
        status.notes[#status.notes + 1] = { text("pcNotLearned"), RED }
    end
    local active = addon.craft and addon.craft.GetJob()
    if active and active.id == job.id and addon.craft.IsCrafting() then
        status.notes[#status.notes + 1] = { text("craftState_CRAFTING"), BLUE }
    end
    status.cooldown = cooldown
    return status
end

------------------------------------------------------------------------------
-- Window
------------------------------------------------------------------------------
local function saved()
    ForeverCraftDB = type(ForeverCraftDB) == "table" and ForeverCraftDB or {}
    return ForeverCraftDB
end

function companion.IsCollapsed() return saved().planCompanionCollapsed == true end

local function itemTooltip(self)
    local row = self:GetParent()
    if not (row.itemID or row.recipeID) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if row.itemID then GameTooltip:SetHyperlink("item:" .. row.itemID)
    elseif GameTooltip.SetSpellByID then GameTooltip:SetSpellByID(row.recipeID) end
    GameTooltip:Show()
end

local function makeRow()
    local row = CreateFrame("Button", nil, panel.content)
    row:RegisterForClicks("LeftButtonUp")
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.selected = row:CreateTexture(nil, "BACKGROUND")
    row.selected:SetAllPoints()
    row.selected:SetColorTexture(0.8, 0.6, 0.2, 0.12)
    row.line = row:CreateTexture(nil, "ARTWORK")
    row.line:SetHeight(1)
    row.line:SetPoint("BOTTOMLEFT", 4, 0)
    row.line:SetPoint("BOTTOMRIGHT", -4, 0)
    row.line:SetColorTexture(0.57, 0.41, 0.24, 0.4)
    -- the icon has its own hit area for the item tooltip; the quality border is the client's own icon frame
    row.iconButton = CreateFrame("Button", nil, row)
    row.iconButton:SetSize(30, 30)
    row.iconButton:SetPoint("TOPLEFT", 6, -8)
    row.icon = row.iconButton:CreateTexture(nil, "ARTWORK")
    row.icon:SetAllPoints()
    row.border = row.iconButton:CreateTexture(nil, "OVERLAY")
    row.border:SetTexture("Interface\\Common\\WhiteIconFrame")
    row.border:SetAllPoints()
    row.iconButton:SetScript("OnEnter", itemTooltip)
    row.iconButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(true)
    row.info = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.info:SetJustifyH("LEFT")
    row.info:SetWordWrap(true)
    row.button = addon.ui.button(row, {})
    row.button:SetSize(BUTTON_WIDTH, BUTTON_HEIGHT)
    row.button:SetPoint("RIGHT", -6, 0)
    local function go() if row.recipeID then addon.ShowRecipe(row.recipeID) end end
    row.button:SetScript("OnClick", go)
    row:SetScript("OnClick", go)
    row.button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(text("pcGoto"), 1, 1, 1, true)
        GameTooltip:AddLine(text("pcGotoTip"), 1, 0.85, 0.64, true)
        if row.missing and #row.missing > 0 then
            GameTooltip:AddLine(" ")
            for _, missing in ipairs(row.missing) do GameTooltip:AddLine(missing, 1, 0.5, 0.4, true) end
        end
        GameTooltip:Show()
    end)
    row.button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

local function fillRow(row, job, width, y)
    local facts = addon.planRows.Facts(job)
    local status = companion.Status(job)
    row.recipeID, row.itemID, row.missing = job.id, facts.itemID, job.missing
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -y)
    row:SetPoint("TOPRIGHT", panel.content, "TOPRIGHT", 0, -y)
    row.icon:SetTexture(facts.icon)
    local color = facts.color
    row.border:SetShown(color ~= nil)
    if color then
        row.border:SetVertexColor(color.r, color.g, color.b)
        row.name:SetTextColor(color.r, color.g, color.b)
    elseif facts.itemID then row.name:SetTextColor(1, 1, 1)
    else row.name:SetTextColor(1, 0.82, 0) end
    row.name:SetText(facts.name)

    local first = {}
    if status.made then first[1] = text("pcMade"):format(status.made, status.target) end
    first[#first + 1] = text("craftOpenCount"):format(status.open)
    local lines = { table.concat(first, "  ·  ") }
    if status.material then
        local value = status.material == "ok" and colored(GREEN, text("pcMatOk"))
            or status.material == "some" and colored(ORANGE, text("pcMatSome"):format(status.craftable))
            or colored(ORANGE, text("pcMatNone"))
        lines[#lines + 1] = value
    end
    for _, note in ipairs(status.notes) do lines[#lines + 1] = colored(note[2], note[1]) end
    row.info:SetText(table.concat(lines, "\n"))
    row.info:SetTextColor(0.9, 0.86, 0.78)

    local textWidth = math.max(60, width - 44 - BUTTON_WIDTH - 14)
    row.name:SetWidth(textWidth)
    row.info:SetWidth(textWidth)
    row.name:ClearAllPoints()
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 42, -7)
    local nameHeight = math.max(12, row.name:GetStringHeight() or 12)
    row.info:ClearAllPoints()
    row.info:SetPoint("TOPLEFT", row, "TOPLEFT", 42, -(7 + nameHeight + 3))
    local infoHeight = math.max(12, row.info:GetStringHeight() or 12)
    local height = math.max(ROW_MIN, 7 + nameHeight + 3 + infoHeight + 7)
    row:SetHeight(height)

    row.selected:SetShown(env and env.selected and env.selected() == job.id or false)
    row.button:SetText(text("pcGoto"))
    row.button:SetEnabled(not (addon.craft and addon.craft.IsCrafting()))
    row.cooldown = status.cooldown ~= nil
    row:Show()
    return height
end

local function createPanel()
    panel = CreateFrame("Frame", "ForeverCraftPlanCompanion", UIParent, "PortraitFrameTemplate")
    panel:Hide()
    panel:SetSize(WIDTH, 220)
    addon.ui.brandPortrait(panel)
    panel:SetFrameStrata("DIALOG")
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)

    local inset = CreateFrame("Frame", nil, panel)
    inset:SetPoint("TOPLEFT", 8, -51)
    inset:SetPoint("BOTTOMRIGHT", -8, 8)
    local base = inset:CreateTexture(nil, "BACKGROUND")
    base:SetAllPoints()
    base:SetColorTexture(33 / 255, 25 / 255, 19 / 255, 1)
    panel.inset = inset
    panel.art = addon.ui.motif(inset, "sidePanel", { manual = true })

    local scroll = CreateFrame("ScrollFrame", nil, inset, "UIPanelScrollFrameTemplate")
    panel.scroll = scroll
    scroll:SetPoint("TOPLEFT", 4, -6)
    scroll:SetPoint("BOTTOMRIGHT", -21, 5)
    local content = CreateFrame("Frame", nil, scroll)
    panel.content = content
    content:SetSize(WIDTH - 45, 1)
    scroll:SetScrollChild(content)
    addon.HideUnusedScrollbar(scroll)
    scroll:HookScript("OnSizeChanged", function(self) content:SetWidth(self:GetWidth()) end)

    -- the client's close button closes the window for this session (companion.Dismiss): it does not come back with
    -- the next plan change, the small handle at the edge of the professions window opens it again
    local close = panel.CloseButton
    if not close then
        close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 2, 2)
    end
    panel.closeButton = close
    do
        close:SetScript("OnClick", function() GameTooltip:Hide(); companion.Dismiss() end)
        close:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(text("pcClose"))
            GameTooltip:AddLine(text("pcCloseTip"), 1, 0.85, 0.64, true)
            GameTooltip:Show()
        end)
        close:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    local fold = CreateFrame("Button", nil, panel)
    panel.fold = fold
    fold:SetSize(20, 20)
    fold:SetPoint("RIGHT", close, "LEFT", -2, 0)
    fold:SetFrameLevel(panel:GetFrameLevel() + 5)
    fold:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
    fold:SetScript("OnClick", function()
        saved().planCompanionCollapsed = not companion.IsCollapsed() or nil
        GameTooltip:Hide()
        companion.Update()
    end)
    fold:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(text(companion.IsCollapsed() and "pcExpand" or "pcCollapse"))
        GameTooltip:Show()
    end)
    fold:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- docked (follows the professions window) or free (stays where the player put it): one click switches
    local dock = CreateFrame("Button", nil, panel)
    panel.dock = dock
    dock:SetSize(18, 18)
    dock:SetPoint("RIGHT", fold, "LEFT", -2, 0)
    dock:SetFrameLevel(panel:GetFrameLevel() + 5)
    dock.icon = dock:CreateTexture(nil, "ARTWORK")
    dock.icon:SetAllPoints()
    dock:SetHighlightTexture("Interface/Buttons/ButtonHilight-Square", "ADD")
    function dock.Refresh()
        dock.icon:SetTexture(addon.windows.isDocked("planCompanion") and "Interface/Buttons/LockButton-Locked-Up"
            or "Interface/Buttons/LockButton-Unlocked-Up")
    end
    dock:SetScript("OnClick", function()
        addon.windows.setDocked("planCompanion", not addon.windows.isDocked("planCompanion"))
        dock.Refresh()
        GameTooltip:Hide()
    end)
    dock:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local docked = addon.windows.isDocked("planCompanion")
        GameTooltip:SetText(addon.windows.text(docked and "dockTipDocked" or "dockTipFree"))
        GameTooltip:AddLine(addon.windows.text(docked and "dockTipDockedHint" or "dockTipFreeHint"),
            1, 0.85, 0.64, true)
        GameTooltip:Show()
    end)
    dock:SetScript("OnLeave", function() GameTooltip:Hide() end)
    dock.Refresh()
    -- the window manager moves, scales and clamps it; docked it follows the professions window (companion.Place)
    addon.windows.attach("planCompanion", panel, {
        onScale = function() companion.Place() end,
        onPlace = function(left, top)
            if left and top then
                local scale = panel:GetScale() or 1
                panel:ClearAllPoints()
                panel:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / scale, top / scale)
            else
                companion.Place()
            end
        end,
        onDock = function() dock.Refresh(); companion.Place() end,
    })

    -- follows the professions window when it is moved, and a second time a second later while a cooldown runs
    local elapsed, signature = 0, nil
    panel:SetScript("OnUpdate", function(self, delta)
        elapsed = elapsed + (delta or 0)
        if elapsed < 0.25 then return end
        elapsed = 0
        local root = env and env.root
        local now = root and ((root:GetLeft() or 0) + (root:GetRight() or 0) * 7 + (root:GetTop() or 0) * 13
            + companion.railExtra() * 17) or 0
        if now ~= signature then
            signature = now
            companion.Place()
        end
        if self.tick then
            self.tick = self.tick + 0.25
            if self.tick >= 1 then
                self.tick = 0
                if self.hasCooldown then companion.Refresh() end
            end
        end
    end)
    panel.tick = 0
    if addon.ui.windowStack then addon.ui.windowStack(panel) end
end

-- How far the navigation rail (the tabs at the right edge of the professions window) reaches beyond the window,
-- measured, not assumed: the companion window and its handle start behind it.
function companion.railExtra()
    local root = env and env.root
    local rail = root and root.ForeverCraftRail
    if not (rail and rail:IsShown()) then return 0 end
    local right, edge = rail:GetRight(), root:GetRight()
    if not right or not edge then return 0 end
    return math.max(0, right - edge)
end

local function windowScale()
    local root = env.root
    local scale = root:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return scale > 0 and scale or 1
end

-- Right of the professions window and its navigation rail, with a gap; on the left if the screen has no room on the
-- right, and inside the screen as the last resort (the client's clamp). frame: the window or its handle.
local function placeAt(frame, width, free)
    local root = env and env.root
    if not frame or not root or not root:IsShown() then return end
    -- docked: the scale of the professions window times the player's own scale; free: the player's scale alone
    local host = windowScale()
    local scale = (free and 1 or host) * addon.windows.effectiveScale("planCompanion", frame)
    if math.abs((frame:GetScale() or 1) - scale) > 0.001 then frame:SetScale(scale) end
    if free then return end
    local extra = companion.railExtra()
    -- the window's edges and the rail are in the units of the professions window; offsets of the anchored frame are
    -- in its own units. Both are brought to screen units (UIParent) before they are compared.
    local right, left = (root:GetRight() or 0) * host, (root:GetLeft() or 0) * host
    local need = extra * host + (GAP + width) * scale
    frame:ClearAllPoints()
    if UIParent:GetWidth() - right >= need or left < need then
        frame:SetPoint("TOPLEFT", root, "TOPRIGHT", extra * host / scale + GAP, 0)
    else
        frame:SetPoint("TOPRIGHT", root, "TOPLEFT", -GAP, 0)
    end
end

function companion.Place()
    local free = not addon.windows.isDocked("planCompanion")
    placeAt(panel, WIDTH, free)
    placeAt(companion.handle, 34)
    if free and panel and addon.windows.hasPosition("planCompanion") and not panel.freePlaced then
        panel.freePlaced = true
        addon.windows.apply("planCompanion")
    elseif not free and panel then
        panel.freePlaced = nil
    end
end

-- The small button that opens the closed window again: only while the plan holds something for the open profession.
local function showHandle(count)
    local handle = companion.handle
    if not handle then
        handle = CreateFrame("Button", "ForeverCraftPlanCompanionHandle", UIParent, "BackdropTemplate")
        companion.handle = handle
        handle:SetSize(34, 40)
        handle:SetFrameStrata("DIALOG")
        handle:SetClampedToScreen(true)
        handle:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
            edgeSize = 10, insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        handle:SetBackdropColor(0.16, 0.11, 0.07, 0.96)
        handle:SetBackdropBorderColor(0.78, 0.63, 0.41)
        handle.icon = handle:CreateTexture(nil, "ARTWORK")
        handle.icon:SetSize(22, 22)
        handle.icon:SetPoint("TOP", 0, -5)
        handle.icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
        handle.count = handle:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        handle.count:SetPoint("BOTTOM", 0, 4)
        handle:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        handle:SetScript("OnClick", function() GameTooltip:Hide(); companion.Open() end)
        handle:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(text("pcOpen"))
            GameTooltip:Show()
        end)
        handle:SetScript("OnLeave", function() GameTooltip:Hide() end)
        -- follows the professions window (and its rail) like the window itself
        local elapsed, signature = 0, nil
        handle:SetScript("OnUpdate", function(self, delta)
            elapsed = elapsed + (delta or 0)
            if elapsed < 0.25 then return end
            elapsed = 0
            local root = env and env.root
            local now = root and ((root:GetLeft() or 0) + (root:GetRight() or 0) * 7 + (root:GetTop() or 0) * 13
                + companion.railExtra() * 17) or 0
            if now ~= signature then signature = now; placeAt(self, 34) end
        end)
    end
    handle.count:SetText(tostring(count))
    placeAt(handle, 34)
    handle:Show()
end

local function hideHandle()
    if companion.handle then companion.handle:Hide() end
end

-- Emergency reset (/fcresetui): the small handle goes away; the next plan change brings it back.
function companion.ResetTransient()
    if companion.handle and companion.handle:IsShown() then companion.handle:Hide() return true end
end

local function render(jobs)
    local collapsed = companion.IsCollapsed()
    local L = addon.GetText()
    panel:SetTitle(addon.HeaderTitle and addon.HeaderTitle(L.pcTitle or text("pcTitle")) or text("pcTitle"))
    panel.fold:SetNormalTexture(collapsed and "Interface\\Buttons\\UI-PlusButton-Up"
        or "Interface\\Buttons\\UI-MinusButton-Up")
    panel.inset:SetShown(not collapsed)
    local count = 0
    local width = panel.content:GetWidth() or WIDTH - 45
    local y, hasCooldown = 0, false
    if not collapsed then
        for index, job in ipairs(jobs) do
            local row = rows[index] or makeRow()
            rows[index] = row
            count = index
            local height = fillRow(row, job, width, y)
            y = y + height
            hasCooldown = hasCooldown or row.cooldown
        end
    end
    for index = count + 1, #rows do rows[index]:Hide() end
    panel.hasCooldown = hasCooldown
    panel.content:SetHeight(math.max(1, y))
    local rootHeight = env.root:GetHeight() or 480
    local wanted = collapsed and COLLAPSED_HEIGHT or math.min(math.max(150, y + 51 + 8 + 14), math.max(150, rootHeight))
    panel:SetSize(WIDTH, wanted)
    if not collapsed then
        local insetHeight = wanted - 51 - 8
        panel.art.Layout(panel.inset:GetWidth() or WIDTH - 16, insetHeight, { free = insetHeight - 6 - y - 8 })
        panel.scroll:SetVerticalScroll(math.min(panel.scroll:GetVerticalScroll() or 0,
            panel.scroll:GetVerticalScrollRange() or 0))
    end
end

-- Shows what the plan holds for the open profession, or hides the window if nothing is open.
function companion.Update()
    if not env then return end
    local root = env.root
    local professionID = root and root:IsShown() and not env.blocked() and env.profession() or nil
    local jobs = professionID and companion.Jobs(professionID) or {}
    if #jobs == 0 then
        if panel then panel:Hide() end
        hideHandle()
        return
    end
    -- the module off: no window and no handle; the auto-open switch off: only the handle
    if not addon.modules.enabled("planner") then
        if panel then panel:Hide() end
        hideHandle()
        return
    end
    if companion.dismissed or ForeverCraftDB.planCompanion == false then
        -- closed by the player: it stays closed until the handle opens it again
        if panel then panel:Hide() end
        showHandle(#jobs)
        return
    end
    hideHandle()
    if not panel then createPanel() end
    render(jobs)
    companion.Place()
    panel:Show()
end

-- Closed by the player for this session (not saved: a new session starts with the window).
function companion.Dismiss()
    companion.dismissed = true
    companion.Update()
end

function companion.Open()
    companion.dismissed = nil
    companion.Update()
end

function companion.IsDismissed() return companion.dismissed == true end

-- Debounced: a burst of bag, plan and window events is one update.
function companion.Refresh()
    if not env or pending then return end
    if not panel and (not env.root:IsShown() or next(ForeverCraftShopping or {}) == nil) then return end
    pending = true
    C_Timer.After(0, function()
        pending = nil
        companion.Update()
    end)
end

-- Core.lua gives the professions window and three questions about it:
-- profession() the open profession of the crafting page, selected() the shown recipe, blocked() a ForeverCraft
-- page (list, guide, bank, disenchanting) covering the recipes.
function companion.Attach(root, functions)
    env = { root = root, profession = functions.profession, selected = functions.selected, blocked = functions.blocked }
    root:HookScript("OnShow", companion.Refresh)
    root:HookScript("OnHide", companion.Update)
end

function companion.Panel() return panel end

-- switching the planned-crafts module off closes the window and the handle; on again brings them back if a plan exists
addon.modules.hooks("planner", function() companion.Refresh() end, function() companion.Update() end)
