local _, addon = ...

-- 0.1.179: the start page of the profession guides. It only reads what exists: the character's professions,
-- the stored routes and their saved cost figures. It calculates no route; the page is painted when it is shown
-- and again (debounced) when a route, a skill or the bags change while it is open.

local LOCALES = { "enUS", "deDE", "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW", "itIT", "zhCN" }
local texts = {
ghDesc = { "Your professions, started routes and level guides at a glance.", "Deine Berufe, gestartete Routen und Levelrouten auf einen Blick.", "Vos métiers, parcours commencés et guides de niveau en un coup d'œil.", "Tus profesiones, rutas iniciadas y guías de nivel de un vistazo.", "Suas profissões, rotas iniciadas e guias de nível num só lugar.", "Ваши профессии, начатые маршруты и руководства по прокачке.", "내 전문 기술, 진행 중인 경로와 레벨 가이드를 한눈에.", "你的專業、已開始的路線與升級指南一覽。", "Le tue professioni, i percorsi avviati e le guide di livello in breve.", "你的专业、已开始的路线与升级指南一览。" },
ghRoutes = { "Started routes", "Gestartete Routen", "Parcours commencés", "Rutas iniciadas", "Rotas iniciadas", "Начатые маршруты", "진행 중인 경로", "已開始的路線", "Percorsi avviati", "已开始的路线" },
ghColName = { "Profession", "Beruf", "Métier", "Profesión", "Profissão", "Профессия", "전문 기술", "專業", "Professione", "专业" },
ghColSkill = { "Skill", "Fertigkeit", "Niveau", "Habilidad", "Habilidade", "Навык", "숙련도", "技能", "Abilità", "技能" },
ghColProgress = { "Progress", "Fortschritt", "Progression", "Progreso", "Progresso", "Прогресс", "진행", "進度", "Progresso", "进度" },
ghColStatus = { "Status", "Status", "Statut", "Estado", "Status", "Статус", "상태", "狀態", "Stato", "状态" },
ghLearned = { "Learned professions", "Erlernte Berufe", "Métiers appris", "Profesiones aprendidas", "Profissões aprendidas", "Изученные профессии", "배운 전문 기술", "已學專業", "Professioni apprese", "已学专业" },
ghMore = { "More professions", "Weitere Berufe", "Autres métiers", "Más profesiones", "Mais profissões", "Другие профессии", "다른 전문 기술", "其他專業", "Altre professioni", "其他专业" },
ghNoneLearned = { "No supported profession learned yet.", "Noch kein unterstützter Beruf erlernt.", "Aucun métier pris en charge appris.", "Aún no has aprendido ninguna profesión compatible.", "Nenhuma profissão compatível aprendida.", "Поддерживаемых профессий пока нет.", "지원되는 전문 기술을 아직 배우지 않았습니다.", "尚未學會任何支援的專業。", "Nessuna professione supportata appresa.", "尚未学会任何受支持的专业。" },
ghActive = { "Route running", "Route läuft", "Parcours en cours", "Ruta en curso", "Rota em andamento", "Маршрут идёт", "경로 진행 중", "路線進行中", "Percorso in corso", "路线进行中" },
ghPaused = { "Route paused", "Route pausiert", "Parcours en pause", "Ruta en pausa", "Rota pausada", "Маршрут приостановлен", "경로 일시 정지", "路線已暫停", "Percorso in pausa", "路线已暂停" },
ghDone = { "Route finished", "Route abgeschlossen", "Parcours terminé", "Ruta terminada", "Rota concluída", "Маршрут завершён", "경로 완료", "路線已完成", "Percorso concluso", "路线已完成" },
ghNoRoute = { "No route", "Keine Route", "Pas de parcours", "Sin ruta", "Sem rota", "Нет маршрута", "경로 없음", "沒有路線", "Nessun percorso", "没有路线" },
ghMax = { "Maximum reached", "Maximum erreicht", "Maximum atteint", "Máximo alcanzado", "Máximo atingido", "Максимум достигнут", "최대 도달", "已達上限", "Massimo raggiunto", "已达上限" },
ghNextRank = { "Next rank required", "Nächster Rang erforderlich", "Rang suivant requis", "Se necesita el siguiente rango", "Próximo grau necessário", "Нужен следующий ранг", "다음 등급 필요", "需要下一階級", "Serve il grado successivo", "需要下一级别" },
ghNotLearned = { "Not learned", "Nicht erlernt", "Non appris", "No aprendida", "Não aprendida", "Не изучена", "배우지 않음", "未學會", "Non appresa", "未学会" },
ghSkill = { "Skill %d / %d", "Fertigkeit %d/%d", "Niveau %d / %d", "Habilidad %d / %d", "Habilidade %d / %d", "Навык %d / %d", "숙련도 %d / %d", "技能 %d / %d", "Abilità %d / %d", "技能 %d / %d" },
ghTarget = { "Target %d", "Ziel %d", "Objectif %d", "Objetivo %d", "Meta %d", "Цель %d", "목표 %d", "目標 %d", "Obiettivo %d", "目标 %d" },
ghMaxCap = { "Maximum possible: %d", "Höchstens erreichbar: %d", "Maximum possible : %d", "Máximo posible: %d", "Máximo possível: %d", "Предел: %d", "도달 가능 최대: %d", "最高可達：%d", "Massimo raggiungibile: %d", "最高可达：%d" },
ghStep = { "Step %d/%d: %s", "Schritt %d/%d: %s", "Étape %d/%d : %s", "Paso %d/%d: %s", "Passo %d/%d: %s", "Шаг %d/%d: %s", "단계 %d/%d: %s", "步驟 %d/%d：%s", "Passo %d/%d: %s", "步骤 %d/%d：%s" },
ghMaterials = { "Open materials: %d", "Offene Materialien: %d", "Composants manquants : %d", "Materiales pendientes: %d", "Materiais pendentes: %d", "Нужно материалов: %d", "필요한 재료: %d", "待備材料：%d", "Materiali mancanti: %d", "待备材料：%d" },
ghSkillTarget = { "Skill %d/%d · target %d", "Fertigkeit %d/%d · Ziel %d", "Niveau %d/%d · objectif %d", "Habilidad %d/%d · objetivo %d", "Habilidade %d/%d · meta %d", "Навык %d/%d · цель %d", "숙련도 %d/%d · 목표 %d", "技能 %d/%d · 目標 %d", "Abilità %d/%d · obiettivo %d", "技能 %d/%d · 目标 %d" },
ghActiveTo = { "Active route to %d", "Aktive Route bis %d", "Parcours actif jusqu'à %d", "Ruta activa hasta %d", "Rota ativa até %d", "Маршрут до %d", "%d까지 진행 중인 경로", "進行中路線至 %d", "Percorso attivo fino a %d", "进行中路线至 %d" },
ghPausedTo = { "Route paused at target %d", "Route pausiert, Ziel %d", "Parcours en pause, objectif %d", "Ruta en pausa, objetivo %d", "Rota pausada, meta %d", "Маршрут на паузе, цель %d", "경로 일시 정지, 목표 %d", "路線暫停，目標 %d", "Percorso in pausa, obiettivo %d", "路线暂停，目标 %d" },
ghBarRoute = { "Level route %d%%", "Levelroute %d %%", "Parcours %d %%", "Ruta %d %%", "Rota %d%%", "Маршрут %d%%", "경로 %d%%", "路線 %d%%", "Percorso %d%%", "路线 %d%%" },
ghBarRank = { "Current rank", "Aktueller Rang", "Rang actuel", "Rango actual", "Grau atual", "Текущий ранг", "현재 등급", "目前階級", "Grado attuale", "当前级别" },
ghBarMax = { "Maximum", "Maximum", "Maximum", "Máximo", "Máximo", "Максимум", "최대", "上限", "Massimo", "上限" },
ghBarTipRoute = { "The bar shows the progress of the level route (from its start skill to its target).", "Der Balken zeigt den Fortschritt der Levelroute (vom Start-Skill bis zum Ziel).", "La barre montre la progression du parcours (du niveau de départ à l'objectif).", "La barra muestra el avance de la ruta (de la habilidad inicial al objetivo).", "A barra mostra o progresso da rota (da habilidade inicial até a meta).", "Полоса показывает ход маршрута (от начального навыка до цели).", "막대는 경로 진행도(시작 숙련도에서 목표까지)를 보여줍니다.", "進度條顯示路線進度（從起始技能到目標）。", "La barra mostra l'avanzamento del percorso (dall'abilità iniziale all'obiettivo).", "进度条显示路线进度（从起始技能到目标）。" },
ghBarTipRank = { "The bar shows the skill within the current rank (skill / maximum of the rank).", "Der Balken zeigt den Skill im aktuellen Rang (Skill / Maximum des Rangs).", "La barre montre le niveau dans le rang actuel (niveau / maximum du rang).", "La barra muestra la habilidad en el rango actual (habilidad / máximo del rango).", "A barra mostra a habilidade no grau atual (habilidade / máximo do grau).", "Полоса показывает навык в текущем ранге (навык / максимум ранга).", "막대는 현재 등급 내 숙련도(숙련도 / 등급 최대치)를 보여줍니다.", "進度條顯示目前階級內的技能（技能／階級上限）。", "La barra mostra l'abilità nel grado attuale (abilità / massimo del grado).", "进度条显示当前级别内的技能（技能/级别上限）。" },
ghNext = { "Next step: %s", "Nächster Schritt: %s", "Étape suivante : %s", "Siguiente paso: %s", "Próximo passo: %s", "Следующий шаг: %s", "다음 단계: %s", "下一步：%s", "Prossimo passo: %s", "下一步：%s" },
ghPriceWarn = { "Old or missing prices", "Alte oder fehlende Preise", "Prix anciens ou manquants", "Precios antiguos o ausentes", "Preços antigos ou ausentes", "Устаревшие или отсутствующие цены", "오래되었거나 없는 가격", "價格過舊或缺漏", "Prezzi vecchi o mancanti", "价格过旧或缺失" },
ghOpen = { "Open", "Öffnen", "Ouvrir", "Abrir", "Abrir", "Открыть", "열기", "開啟", "Apri", "打开" },
ghMini = { "Mini guide", "Mini-Guide", "Mini-guide", "Miniguía", "Miniguia", "Мини-гид", "미니 가이드", "迷你指南", "Mini-guida", "迷你指南" },
ghHint = { "Click to open the profession guide.", "Klicken, um den Berufs-Guide zu öffnen.", "Cliquez pour ouvrir le guide du métier.", "Haz clic para abrir la guía de la profesión.", "Clique para abrir o guia da profissão.", "Нажмите, чтобы открыть руководство.", "클릭하여 전문 기술 가이드를 엽니다.", "點擊以開啟專業指南。", "Clicca per aprire la guida della professione.", "点击打开专业指南。" },
ghCostNote = { "Saved calculation. Estimated sales are not counted as income.", "Gespeicherte Berechnung. Geschätzte Erlöse zählen nicht als Einnahme.", "Calcul enregistré. Les ventes estimées ne comptent pas comme revenu.", "Cálculo guardado. Las ventas estimadas no cuentan como ingresos.", "Cálculo salvo. Vendas estimadas não contam como receita.", "Сохранённый расчёт. Оценочная выручка не считается доходом.", "저장된 계산입니다. 예상 판매액은 수입으로 계산되지 않습니다.", "已儲存的計算。預估收益不計為收入。", "Calcolo salvato. I ricavi stimati non contano come entrata.", "已保存的计算。预估收益不计为收入。" },
ghPricesOld = { "Prices are old or missing: the figures are uncertain.", "Preise sind alt oder fehlen: die Zahlen sind unsicher.", "Prix anciens ou manquants : chiffres incertains.", "Precios antiguos o ausentes: cifras inseguras.", "Preços antigos ou ausentes: valores incertos.", "Цены устарели или отсутствуют: данные неточны.", "가격이 오래되었거나 없습니다. 수치가 불확실합니다.", "價格過舊或缺漏：數字不確定。", "Prezzi vecchi o mancanti: cifre incerte.", "价格过旧或缺失：数字不确定。" },
ghYourProfessions = { "Your professions", "Deine Berufe", "Vos métiers", "Tus profesiones", "Suas profissões", "Ваши профессии", "내 전문 기술", "你的專業", "Le tue professioni", "你的专业" },
ghActiveRoutes = { "Active routes", "Aktive Routen", "Parcours actifs", "Rutas activas", "Rotas ativas", "Активные маршруты", "진행 중인 경로", "進行中的路線", "Percorsi attivi", "进行中的路线" },
ghMaxed = { "Maxed professions", "Maximierte Berufe", "Métiers au maximum", "Profesiones al máximo", "Profissões no máximo", "Профессии на максимуме", "최대 도달 전문 기술", "已達上限的專業", "Professioni al massimo", "已达上限的专业" },
ghResume = { "Resume", "Fortsetzen", "Reprendre", "Reanudar", "Retomar", "Продолжить", "계속", "繼續", "Riprendi", "继续" },
ghPlan = { "Plan", "Planen", "Planifier", "Planificar", "Planejar", "Планировать", "계획", "規劃", "Pianifica", "规划" },
ghGoal = { "Target %d · %d%%", "Ziel %d · %d %%", "Objectif %d · %d %%", "Objetivo %d · %d %%", "Meta %d · %d%%", "Цель %d · %d%%", "목표 %d · %d%%", "目標 %d · %d%%", "Obiettivo %d · %d%%", "目标 %d · %d%%" },
ghShowMore = { "Show more professions", "Weitere Berufe anzeigen", "Afficher d'autres métiers", "Mostrar más profesiones", "Mostrar mais profissões", "Показать другие профессии", "다른 전문 기술 보기", "顯示其他專業", "Mostra altre professioni", "显示其他专业" },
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

local PLAY, PAUSE = "Interface\\TimeManager\\PlayButton", "Interface\\TimeManager\\PauseButton"
local DONE, ATTENTION = "Interface\\RaidFrame\\ReadyCheck-Ready", "Interface\\GossipFrame\\AvailableQuestIcon"
local WARNING = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew"
local GOLD = { 0.95, 0.75, 0.2 }
local GREEN, AMBER, GREY = { 0.55, 0.85, 0.45 }, { 1, 0.82, 0.2 }, { 0.6, 0.6, 0.6 }
-- 0.1.181: compact dashboard. One table row is ROW high, one started route ENTRY high.
local ROW, ENTRY, ICON, PAD, GAP, ACTION, SKILLW = 36, 76, 30, 8, 6, 100, 58
local MODES = { { bar = 150, status = 120 }, { bar = 0, status = 110 }, { bar = 0, status = 0 } }
local KPI_ICONS = { "Interface/Icons/INV_Misc_Book_09", "Interface/Icons/INV_Misc_Map_01", "Interface/Icons/Achievement_General" }

local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end

local supported = {}
-- A guide exists only for professions the planner has recipes for.
local function isSupported(id)
    if supported[id] == nil then
        supported[id] = addon.professionGuides and addon.professionGuides[id] ~= nil and addon.recipeBook ~= nil
            and #addon.recipeBook.byProfession(id) > 0 or false
    end
    return supported[id]
end

local function iconOf(id, live)
    if live and live.icon then return live.icon end
    local collection = addon.collection
    local file = collection and collection.professionIcons and collection.professionIcons[id]
    return file and ("Interface\\Icons\\" .. file) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- Everything the page shows of one profession: no calculation, only stored data.
local function profile(id, live)
    local guide, tracker = addon.guide, addon.tracker
    local data = addon.professionGuides and addon.professionGuides[id]
    local ranks = data and data.ranks
    local p = { id = id, learned = live ~= nil, icon = iconOf(id, live),
        name = live and live.name or addon.nav.professionName(id), skill = live and live.skill, cap = live and live.cap,
        maxCap = ranks and ranks[#ranks] and ranks[#ranks].cap or guide.MAX_TARGET }
    local route = tracker and tracker.get(id)
    if type(route) == "table" and route.result then
        p.route = route
        p.state = route.state == "paused" and "paused" or "active"
        local info = tracker.evaluate(route)
        if info and info.finished then p.state = "done" end
        p.target = route.result.targetSkill or route.result.reachableSkill
        p.startSkill = route.result.startSkill
    elseif guide.settings().lastProfession == id then
        p.target = guide.settings().target
    end
    -- maxed only at the highest reachable skill, never at the end of one rank
    if p.learned and p.skill and p.cap then
        if p.skill >= p.maxCap then p.rank = "max"
        elseif p.skill >= p.cap and p.cap < p.maxCap then p.rank = "next" end
    end
    return p
end

-- Status word, its small symbol and colour: a running or paused route first, then the maximum, a finished route,
-- the rank, else nothing started. long adds the target to a route's status (tooltip).
local function status(p, long)
    if p.state == "active" then
        return long and text("ghActiveTo"):format(p.target or p.maxCap) or text("ghActive"), PLAY, GREEN
    end
    if p.state == "paused" then
        return long and text("ghPausedTo"):format(p.target or p.maxCap) or text("ghPaused"), PAUSE, AMBER
    end
    if p.rank == "max" then return text("ghMax"), DONE, AMBER end
    if p.state == "done" then return text("ghDone"), DONE, GREEN end
    if p.rank == "next" then return text("ghNextRank"), ATTENTION, AMBER end
    if p.learned then return text("ghNoRoute"), nil, GREY end
    return text("ghNotLearned"), nil, GREY
end

-- What the bar shows, so that it is never mixed up: the level route (start skill to target), else the skill within
-- the current rank. -> fraction, caption, tooltip key
local function bar(p)
    if p.state and p.route and p.skill and p.target then
        local from = p.startSkill or 0
        local value = math.max(0, math.min(1, (p.skill - from) / math.max(1, p.target - from)))
        return value, text("ghBarRoute"):format(math.floor(value * 100 + 0.5)), "ghBarTipRoute"
    end
    local value = p.skill and p.cap and p.cap > 0 and math.min(1, p.skill / p.cap) or 0
    return value, text(p.rank == "max" and "ghBarMax" or "ghBarRank"), "ghBarTipRank"
end

local function skillLine(p, withTarget)
    if not p.skill then return "" end
    if withTarget and p.target then return text("ghSkillTarget"):format(p.skill, p.cap or p.skill, p.target) end
    return text("ghSkill"):format(p.skill, p.cap or p.skill)
end

-- Distinct materials still missing for the open crafts of a stored route.
local function openMaterials(route)
    local tracker = addon.tracker
    local info = tracker.evaluate(route)
    if not info then return end
    local need = {}
    for recipeID, entry in pairs(tracker.open(route, info)) do
        local record = addon.recipeBook.get(recipeID)
        for itemID, per in pairs(record and record.reagents or {}) do
            need[itemID] = (need[itemID] or 0) + per * entry.crafts
        end
    end
    local count = 0
    for itemID, quantity in pairs(need) do
        if tracker.env.count(itemID) < quantity then count = count + 1 end
    end
    return count
end

local function addLines(lines)
    for _, line in ipairs(lines or {}) do
        if type(line) == "table" then GameTooltip:AddDoubleLine(line[1], line[2], 1, 1, 1, 1, 1, 1)
        else GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true) end
    end
end

function addon.BuildGuideHome(parent, openProfession)
    local ui, guide = addon.ui, addon.guide
    local home = CreateFrame("Frame", nil, parent)
    home:SetAllPoints()
    home:Hide()
    -- The open crafting book (Art/FC_BG_ProfessionGuides.tga), bottom right, only in the room below the table.
    -- The module's icon, title and description are shown once, in the shared context band of the window
    -- (ProfessionGuide.lua), never a second time here.
    local motif = ui.background(home, "professionGuides", { manual = true })
    home.subtitle = function() return text("ghDesc") end

    local scroll = CreateFrame("ScrollFrame", nil, home, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 8, -8)
    scroll:SetPoint("BOTTOMRIGHT", -28, 8)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)

    -- Three key figures in one strip. Its background is a frame of its own below the strip: the texts are regions of
    -- the strip itself, which a child frame at a higher level would cover.
    local kpi = CreateFrame("Frame", nil, content)
    kpi.box = ui.panel(kpi)
    kpi.box:SetAllPoints()
    kpi.box:EnableMouse(false)
    kpi.box:SetFrameLevel(math.max(0, kpi:GetFrameLevel() - 1))
    kpi.cells = {}
    for index = 1, 3 do
        local cell = {}
        cell.icon = kpi:CreateTexture(nil, "ARTWORK")
        cell.icon:SetSize(28, 28)
        cell.icon:SetTexture(KPI_ICONS[index])
        cell.label = ui.text(kpi, "GameFontNormalSmall", "LEFT", ui.colors.grey)
        cell.value = ui.text(kpi, "GameFontHighlightLarge", "LEFT")
        kpi.cells[index] = cell
        if index > 1 then
            cell.divider = ui.divider(kpi)
            cell.divider:SetWidth(1)
            cell.divider:SetHeight(30)
        end
    end

    local function section(key)
        local heading = ui.heading(content, "GameFontNormal")
        heading.key = key
        heading.line = ui.divider(content)
        return heading
    end
    local professionsHeading, routesHeading = section("ghYourProfessions"), section("ghActiveRoutes")
    local empty = ui.text(content, "GameFontDisableSmall")
    local moreButton = CreateFrame("Button", nil, content)
    moreButton:SetHeight(24)
    moreButton.arrow = moreButton:CreateTexture(nil, "ARTWORK")
    moreButton.arrow:SetSize(16, 16)
    moreButton.arrow:SetPoint("LEFT", 4, 0)
    moreButton.label = ui.heading(moreButton, "GameFontNormal")
    moreButton.label:SetPoint("LEFT", 24, 0)
    ui.rowGlass(moreButton)
    addon.ui.rowHighlight(moreButton)
    -- column heads over the profession table; they share the geometry of paintRow (right to left: action, status, bar, skill)
    home.columns = { name = ui.text(content, "GameFontNormalSmall", "LEFT", ui.colors.grey),
        skill = ui.text(content, "GameFontNormalSmall", "RIGHT", ui.colors.grey),
        progress = ui.text(content, "GameFontNormalSmall", "CENTER", ui.colors.grey),
        status = ui.text(content, "GameFontNormalSmall", "LEFT", ui.colors.grey) }
    home.expanded = false
    home.rows, home.routeRows, home.moreRows = {}, {}, {}
    home.scroll, home.moreButton, home.kpi = scroll, moreButton, kpi

    local function tooltipFor(owner, p)
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
        GameTooltip:SetText(p.name)
        if p.skill then GameTooltip:AddLine(skillLine(p, true), 1, 1, 1) end
        if p.learned and p.maxCap and p.cap and p.cap < p.maxCap then
            GameTooltip:AddLine(text("ghMaxCap"):format(p.maxCap), 0.7, 0.7, 0.7)
        end
        local word = status(p, true)
        GameTooltip:AddLine(word, 0.55, 0.85, 0.45, true)
        if p.rank == "next" and p.state then GameTooltip:AddLine(text("ghNextRank"), 1, 0.82, 0.2, true) end
        if p.learned then GameTooltip:AddLine(text(select(3, bar(p))), 0.7, 0.7, 0.7, true) end
        GameTooltip:AddLine(text("ghHint"), 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end

    -- The costs of a route live in its tooltip: the guide's own figures, marks and explanations, nothing recalculated.
    local function routeTooltip(owner, p)
        local result = p.route and p.route.result
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
        GameTooltip:SetText(p.name)
        GameTooltip:AddLine(status(p, true), 0.55, 0.85, 0.45, true)
        local figures = guide.costs(result)
        if figures then
            local tips, marks = guide.costTooltips(result), guide.costCaptions(result)
            local titles = { "gdGold", "gdRevenue", "gdNet" }
            for index, figure in ipairs(figures) do
                GameTooltip:AddDoubleLine(text(titles[index]) .. (marks[index] and " |cffff9933*|r" or ""),
                    figure[2], 1, 0.82, 0, 1, 1, 1)
            end
            -- the net figure's own scenarios: vendor, auction house, disenchanting
            local net = tips and tips[3] or {}
            for index = 1, math.min(3, #net) do addLines({ net[index] }) end
            for _, line in ipairs(guide.footer(result)) do GameTooltip:AddLine(line, 0.7, 0.7, 0.7, true) end
        end
        local open = p.route and openMaterials(p.route)
        if open then GameTooltip:AddLine(text("ghMaterials"):format(open), 1, 1, 1, true) end
        GameTooltip:AddLine(text("ghCostNote"), 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end

    -- A table row: the whole row is the button; the action button inside it does the same or resumes ----------------
    local function newRow(pool)
        local row = CreateFrame("Button", nil, content)
        row:SetHeight(ROW)
        ui.rowGlass(row)
        addon.ui.rowHighlight(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(ICON, ICON)
        row.icon:SetPoint("LEFT", PAD, 0)
        row.name = ui.heading(row, "GameFontNormal")
        row.skill = ui.text(row, "GameFontHighlight", "RIGHT")
        row.skill:SetWidth(SKILLW)
        row.track = ui.barTrack(row, 10)
        row.state = row:CreateTexture(nil, "ARTWORK")
        row.state:SetSize(14, 14)
        row.status = ui.text(row, "GameFontNormalSmall")
        row.status:SetWordWrap(true)
        row.status:SetMaxLines(2)
        row.status:SetHeight(28)
        row.status:SetJustifyV("MIDDLE")
        row.action = addon.ui.button(row, {})
        row.action:SetHeight(addon.ui.theme.button.height)
        row.action:SetPoint("RIGHT", -PAD, 0)
        row.line = ui.divider(row)
        row.line:SetPoint("BOTTOMLEFT", 0, 0)
        row.line:SetPoint("BOTTOMRIGHT", 0, 0)
        row:SetScript("OnClick", function(self) if self.profile then openProfession(self.profile.id) end end)
        row.action:SetScript("OnClick", function(self)
            local p = self:GetParent().profile
            if not p then return end
            if p.state == "paused" and addon.tracker then addon.tracker.pause(p.id, false) else openProfession(p.id) end
        end)
        row:SetScript("OnEnter", function(self) if self.profile then tooltipFor(self, self.profile) end end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        pool[#pool + 1] = row
        return row
    end

    -- The columns that fit: the bar and the status word give way before the name does.
    local function paintRow(row, p, width)
        row.profile = p
        row.action:SetText(p.state == "paused" and text("ghResume")
            or (p.learned and not p.route and p.rank ~= "max") and text("ghPlan")
            or (not p.learned) and text("ghPlan") or text("ghOpen"))
        -- fixed column geometry: the action column has one width in every row, so all rows line up
        row.action:SetWidth(ACTION)
        local fixed = PAD * 2 + ICON + 8 + SKILLW + ACTION + GAP * 3 + 18
        local mode = MODES[#MODES]
        for _, candidate in ipairs(MODES) do
            if width - fixed - candidate.bar - candidate.status >= 110 then mode = candidate break end
        end
        row:SetWidth(width)
        row.icon:SetTexture(p.icon)
        row.icon:SetDesaturated(not p.learned)
        row.name:SetText(p.name)
        row.skill:SetText(p.learned and p.skill and (p.skill .. "/" .. (p.cap or p.skill)) or "")
        local word, symbol, color = status(p)
        row.status:SetText(word)
        row.status:SetTextColor(color[1], color[2], color[3])
        row.status:SetShown(mode.status > 0)
        row.status:SetWidth(math.max(1, mode.status))
        row.state:SetShown(symbol ~= nil)
        row.state:SetTexture(symbol)
        row.status:ClearAllPoints()
        row.status:SetPoint("RIGHT", row.action, "LEFT", -GAP, 0)
        row.state:ClearAllPoints()
        if mode.status > 0 then row.state:SetPoint("RIGHT", row.status, "LEFT", -4, 0)
        else row.state:SetPoint("RIGHT", row.action, "LEFT", -GAP, 0) end
        local anchor = row.state
        row.track:ClearAllPoints()
        row.track:SetShown(p.learned and mode.bar > 0)
        if p.learned and mode.bar > 0 then
            row.track:SetWidth(mode.bar)
            row.track:SetPoint("RIGHT", row.state, "LEFT", -GAP, 0)
            row.track.Set((bar(p)), GOLD, mode.bar)
            anchor = row.track
        end
        row.skill:ClearAllPoints()
        row.skill:SetPoint("RIGHT", anchor, "LEFT", -GAP, 0)
        row.name:ClearAllPoints()
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
        row.name:SetPoint("RIGHT", row.skill, "LEFT", -GAP, 0)
        row:Show()
    end

    -- A started or paused route: name, status and target on top, next step, open materials and the two buttons -----
    local function newEntry()
        local entry = CreateFrame("Button", nil, content)
        entry:SetHeight(ENTRY)
        ui.rowGlass(entry)
        addon.ui.rowHighlight(entry)
        entry.icon = entry:CreateTexture(nil, "ARTWORK")
        entry.icon:SetSize(ICON, ICON)
        entry.icon:SetPoint("TOPLEFT", PAD, -8)
        entry.name = ui.heading(entry, "GameFontNormal")
        entry.name:SetPoint("TOPLEFT", entry.icon, "TOPRIGHT", 8, -1)
        entry.state = entry:CreateTexture(nil, "ARTWORK")
        entry.state:SetSize(14, 14)
        entry.state:SetPoint("LEFT", entry.name, "RIGHT", 6, 0)
        entry.goal = ui.text(entry, "GameFontHighlightSmall", "RIGHT")
        entry.goal:SetPoint("TOPRIGHT", -PAD, -10)
        entry.step = ui.text(entry, "GameFontHighlightSmall")
        entry.step:SetWordWrap(true)
        entry.step:SetMaxLines(2)
        entry.step:SetJustifyV("TOP")
        entry.step:SetHeight(26)
        entry.step:SetPoint("TOPLEFT", entry.icon, "TOPRIGHT", 8, -20)
        entry.step:SetPoint("RIGHT", entry, "RIGHT", -PAD, 0)
        entry.materials = ui.text(entry, "GameFontNormalSmall")
        entry.materials:SetPoint("BOTTOMLEFT", PAD + ICON + 8, 11)
        entry.warning = CreateFrame("Button", nil, entry)
        entry.warning:SetSize(16, 16)
        entry.warning:SetPoint("LEFT", entry.materials, "RIGHT", 8, 0)
        entry.warning.icon = entry.warning:CreateTexture(nil, "ARTWORK")
        entry.warning.icon:SetAllPoints()
        entry.warning.icon:SetTexture(WARNING)
        entry.warning:SetScript("OnLeave", function() GameTooltip:Hide() end)
        entry.warning:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(text("ghPriceWarn"))
            addLines(self.lines)
            GameTooltip:AddLine(text("ghCostNote"), 0.7, 0.7, 0.7, true)
            GameTooltip:Show()
        end)
        entry.open = addon.ui.button(entry, {})
        entry.open:SetSize(92, 22)
        entry.open:SetPoint("BOTTOMRIGHT", -PAD, 7)
        entry.mini = addon.ui.button(entry, { icon = addon.ui.ICONS.miniGuide })
        entry.mini:SetSize(92, 22)
        entry.mini:SetPoint("RIGHT", entry.open, "LEFT", -GAP, 0)
        entry.line = ui.divider(entry)
        entry.line:SetPoint("BOTTOMLEFT", 0, 0)
        entry.line:SetPoint("BOTTOMRIGHT", 0, 0)
        entry:SetScript("OnClick", function(self) if self.profile then openProfession(self.profile.id) end end)
        entry:SetScript("OnEnter", function(self) if self.profile then routeTooltip(self, self.profile) end end)
        entry:SetScript("OnLeave", function() GameTooltip:Hide() end)
        entry.open:SetScript("OnClick", function()
            local p = entry.profile
            if not p then return end
            if p.state == "paused" and addon.tracker then addon.tracker.pause(p.id, false) else openProfession(p.id) end
        end)
        entry.mini:SetScript("OnClick", function()
            if entry.profile and addon.mini then addon.mini.open(entry.profile.id) end
        end)
        home.routeRows[#home.routeRows + 1] = entry
        return entry
    end

    local function paintEntry(entry, p, width)
        entry.profile = p
        entry:SetWidth(width)
        entry.icon:SetTexture(p.icon)
        entry.name:SetText(p.name)
        local _, symbol, color = status(p)
        entry.state:SetShown(symbol ~= nil)
        entry.state:SetTexture(symbol)
        local value = bar(p)
        local word = text(p.state == "paused" and "ghPaused" or "ghActive")
        entry.goal:SetText(word .. " · " .. text("ghGoal"):format(p.target or p.maxCap, math.floor(value * 100 + 0.5)))
        entry.goal:SetTextColor(color[1], color[2], color[3])
        local model = addon.mini and addon.mini.model(p.id)
        local step = model and (model.name or model.next)
        entry.step:SetText(step and text("ghNext"):format(step) or "")
        local open = openMaterials(p.route)
        entry.materials:SetText(open and text("ghMaterials"):format(open) or "")
        local short, lines = guide.priceWarning(p.route.result)
        entry.warning:SetShown(short ~= nil or guide.pricesDoubtful(p.route.result))
        entry.warning.lines = lines
        entry.open:SetText(p.state == "paused" and text("ghResume") or text("ghOpen"))
        entry.mini:SetText(text("ghMini"))
        entry:Show()
    end

    local function place(pool, list, y, width, build, paint, height)
        for index, p in ipairs(list) do
            local item = pool[index] or build(pool)
            paint(item, p, width)
            item:ClearAllPoints()
            item:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(y + (index - 1) * height))
        end
        for index = #list + 1, #pool do pool[index]:Hide() end
        return #list * height
    end

    local function heading(item, y, width)
        item:SetText(text(item.key))
        item:ClearAllPoints()
        item:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -y)
        item.line:ClearAllPoints()
        item.line:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(y + 19))
        item.line:SetWidth(width)
        item:Show()
        item.line:Show()
    end

    -- The whole page from what exists; nothing is calculated.
    local function paint()
        if not home:IsVisible() then return end
        local width = math.max(220, (scroll:GetWidth() or 600))
        content:SetWidth(width)
        local learned, routes, more, seen, maxed = {}, {}, {}, {}, 0
        for _, live in ipairs(guide.professions()) do
            seen[live.id] = true
            learned[#learned + 1] = profile(live.id, live)
        end
        table.sort(learned, function(a, b) return a.name < b.name end)
        for _, p in ipairs(learned) do
            if p.state == "active" or p.state == "paused" then routes[#routes + 1] = p end
            if p.rank == "max" then maxed = maxed + 1 end
        end
        local order = addon.collection and addon.collection.professionOrder or {}
        for _, id in ipairs(order) do
            if not seen[id] and isSupported(id) then more[#more + 1] = profile(id) end
        end
        table.sort(more, function(a, b) return a.name < b.name end)
        home.lastLearned, home.lastRoutes, home.lastMore, home.lastMaxed = learned, routes, more, maxed

        -- key figures
        kpi:ClearAllPoints()
        kpi:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
        kpi:SetSize(width, 46)
        local figures = { { "ghLearned", #learned }, { "ghActiveRoutes", #routes }, { "ghMaxed", maxed } }
        local third = width / 3
        -- icon, figure and caption of each cell side by side; the caption wraps rather than being cut
        for index, cell in ipairs(kpi.cells) do
            local left = third * (index - 1)
            cell.icon:ClearAllPoints()
            cell.icon:SetPoint("LEFT", kpi, "LEFT", left + 14, 0)
            local textWidth = math.max(20, third - 14 - 28 - 10 - 8)
            cell.label:SetText(text(figures[index][1]))
            cell.value:SetText(tostring(figures[index][2]))
            cell.label:SetWidth(textWidth)
            cell.value:SetWidth(textWidth)
            cell.label:SetWordWrap(true)
            cell.label:SetMaxLines(2)
            cell.label:ClearAllPoints()
            cell.label:SetPoint("TOPLEFT", kpi, "TOPLEFT", left + 14 + 28 + 10, -7)
            cell.value:ClearAllPoints()
            cell.value:SetPoint("BOTTOMLEFT", kpi, "BOTTOMLEFT", left + 14 + 28 + 10, 6)
            if cell.divider then
                cell.divider:ClearAllPoints()
                cell.divider:SetPoint("CENTER", kpi, "LEFT", left, 0)
            end
        end

        local y = 46 + 12
        heading(professionsHeading, y, width)
        y = y + 24
        do
            local c = home.columns
            local mode = MODES[#MODES]
            for _, candidate in ipairs(MODES) do
                if width - (PAD * 2 + ICON + 8 + SKILLW + ACTION + GAP * 3 + 18) - candidate.bar - candidate.status >= 110 then
                    mode = candidate break
                end
            end
            local right = -(PAD + ACTION + GAP)
            c.status:SetText(text("ghColStatus"))
            c.status:SetShown(mode.status > 0)
            c.status:SetWidth(math.max(1, mode.status))
            c.status:ClearAllPoints()
            c.status:SetPoint("TOPRIGHT", content, "TOPLEFT", width + right, -y)
            local edge = width + right - mode.status - (mode.status > 0 and 22 or 18)
            c.progress:SetText(text("ghColProgress"))
            c.progress:SetShown(mode.bar > 0)
            c.progress:SetWidth(math.max(1, mode.bar))
            c.progress:ClearAllPoints()
            c.progress:SetPoint("TOPRIGHT", content, "TOPLEFT", edge, -y)
            if mode.bar > 0 then edge = edge - mode.bar - GAP end
            c.skill:SetText(text("ghColSkill"))
            c.skill:SetWidth(SKILLW)
            c.skill:ClearAllPoints()
            c.skill:SetPoint("TOPRIGHT", content, "TOPLEFT", edge, -y)
            c.name:SetText(text("ghColName"))
            c.name:ClearAllPoints()
            c.name:SetPoint("TOPLEFT", content, "TOPLEFT", PAD + ICON + 8, -y)
            c.name:SetShown(#learned > 0)
            for _, key in ipairs({ "skill", "status", "progress" }) do
                if key == "skill" or c[key]:IsShown() then c[key]:SetShown(#learned > 0) end
            end
        end
        y = y + 16
        empty:SetShown(#learned == 0)
        if #learned == 0 then
            empty:SetText(text("ghNoneLearned"))
            empty:ClearAllPoints()
            empty:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -y)
            y = y + 22
        end
        y = y + place(home.rows, learned, y, width, newRow, paintRow, ROW) + 12

        routesHeading:SetShown(#routes > 0)
        routesHeading.line:SetShown(#routes > 0)
        if #routes > 0 then
            heading(routesHeading, y, width)
            y = y + 24
        end
        y = y + place(home.routeRows, routes, y, width, newEntry, paintEntry, ENTRY)
        if #routes > 0 then y = y + 12 end

        moreButton:SetShown(#more > 0)
        if #more > 0 then
            moreButton:ClearAllPoints()
            moreButton:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
            moreButton:SetWidth(width)
            moreButton.label:SetText(text(home.expanded and "ghMore" or "ghShowMore") .. " (" .. #more .. ")")
            moreButton.arrow:SetTexture(home.expanded and "Interface\\Buttons\\UI-MinusButton-Up"
                or "Interface\\Buttons\\UI-PlusButton-Up")
            y = y + 28
        end
        y = y + place(home.moreRows, home.expanded and more or {}, y, width, newRow, paintRow, ROW)

        content:SetHeight(math.max(1, y))
        if motif then
            local height = home:GetHeight() or 0
            motif.Layout(home:GetWidth(), height, { free = height - 8 - y - 12 })
        end
        local scrollBar = scroll.ScrollBar
        if scrollBar then scrollBar:SetShown(y > scroll:GetHeight()) end
    end
    moreButton:SetScript("OnClick", function() home.expanded = not home.expanded; paint() end)

    local pending
    local function queue(delay)
        if pending or not home:IsVisible() then return end
        pending = true
        C_Timer.After(delay, function() pending = false; paint() end)
    end
    home.Refresh = paint
    home.Queue = queue
    home:SetScript("OnShow", function()
        home:RegisterEvent("SKILL_LINES_CHANGED")
        home:RegisterEvent("BAG_UPDATE_DELAYED")
        home:RegisterEvent("PLAYER_ENTERING_WORLD")
        scroll:SetVerticalScroll(0)
        paint()
    end)
    home:SetScript("OnHide", function()
        home:UnregisterEvent("SKILL_LINES_CHANGED")
        home:UnregisterEvent("BAG_UPDATE_DELAYED")
        home:UnregisterEvent("PLAYER_ENTERING_WORLD")
    end)
    home:SetScript("OnEvent", function() queue(0.4) end)
    home:SetScript("OnSizeChanged", function() queue(0.05) end)
    if addon.tracker then addon.tracker.onChange(function() queue(0.2) end) end
    return home
end
