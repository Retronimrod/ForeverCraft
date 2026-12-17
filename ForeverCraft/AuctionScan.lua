local _, addon = ...

-- 0.1.185: ForeverCraft's own auction house scan. It only runs when the player clicks a button at an open auction
-- house; there is no background scanning and nothing is bought or posted. Two ways to get prices:
--   full scan      C_AuctionHouse.ReplicateItems() -> REPLICATE_ITEM_LIST_UPDATE -> GetReplicateItemInfo(index)
--   shopping list  C_AuctionHouse.SendSearchQuery(itemKey) per item, one at a time, waiting for the answer
-- Neither is proven on the Forever client yet: "/fcscan diag" lists what exists and "/fcscan log" records the events a
-- scan really produces, so the first auction house visit settles it (see .claude-context/PHASE_B_ANALYSE.md).
-- Prices are staged in memory and written to ForeverCraftPrices in one step when a scan completed; closing the
-- auction house or an error keeps the previous complete state.

local scan = {}
addon.auctionScan = scan

local LOCALES = { "enUS", "deDE", "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW", "itIT", "zhCN" }
-- luacheck: push max_line_length 200
local texts = {
    diagUnavailable = { "The diagnosis window could not be opened. Restart WoW completely and check the version.",
        "Das Diagnosefenster ließ sich nicht öffnen. WoW vollständig neu starten und die Version prüfen.",
        "La fenêtre de diagnostic n'a pas pu s'ouvrir. Redémarrez WoW et vérifiez la version.",
        "No se pudo abrir la ventana de diagnóstico. Reinicia WoW y comprueba la versión.",
        "Não foi possível abrir a janela de diagnóstico. Reinicie o WoW e verifique a versão.",
        "Не удалось открыть окно диагностики. Перезапустите WoW и проверьте версию.",
        "진단 창을 열 수 없습니다. WoW를 다시 시작하고 버전을 확인하세요.",
        "無法開啟診斷視窗。請完全重新啟動 WoW 並檢查版本。",
        "Impossibile aprire la finestra di diagnosi. Riavvia WoW e controlla la versione.",
        "无法打开诊断窗口。请完全重新启动 WoW 并检查版本。" },
    scanButton = { "Scan auction house", "Auktionshaus scannen", "Scanner l'HV", "Escanear la casa de subastas",
        "Varrer a casa de leilões", "Сканировать аукцион", "경매장 스캔", "掃描拍賣場", "Scansiona la casa d'aste",
        "扫描拍卖行" },
    scanListButton = { "Rescan list items", "Einkaufsliste nachscannen", "Rescanner la liste", "Reescanear la lista",
        "Reescanear a lista", "Обновить список покупок", "구매 목록 다시 스캔", "重新掃描清單物品",
        "Riscansiona la lista", "重新扫描清单物品" },
    scanWaiting = { "Waiting for data from the auction house …", "Warte auf Daten vom Auktionshaus …",
        "En attente des données de l'HV …", "Esperando datos de la casa de subastas …",
        "Aguardando dados da casa de leilões …", "Ожидание данных от аукциона …", "경매장 데이터를 기다리는 중 …",
        "等待拍賣場資料 …", "In attesa dei dati dalla casa d'aste …", "等待拍卖行数据 …" },
    scanDone = { "Scan complete: %d auctions, %d items", "Scan abgeschlossen: %d Auktionen, %d Gegenstände",
        "Scan terminé : %d enchères, %d objets", "Escaneo completo: %d subastas, %d objetos",
        "Varredura concluída: %d leilões, %d itens", "Сканирование завершено: %d лотов, %d предметов",
        "스캔 완료: 경매 %d개, 아이템 %d종", "掃描完成：%d 筆拍賣，%d 種物品",
        "Scansione completata: %d aste, %d oggetti", "扫描完成：%d 笔拍卖，%d 种物品" },
    scanListDone = { "List rescan complete: %d of %d items have a price", "Listen-Scan fertig: %d von %d Gegenständen mit Preis",
        "Liste scannée : %d objets sur %d ont un prix", "Lista escaneada: %d de %d objetos con precio",
        "Lista varrida: %d de %d itens com preço", "Список обновлён: цена есть у %d из %d предметов",
        "목록 스캔 완료: %d / %d 아이템 가격 확인", "清單掃描完成：%d / %d 件物品有價格",
        "Lista scansionata: %d oggetti su %d con prezzo", "清单扫描完成：%d / %d 件物品有价格" },
    scanLast = { "Last complete scan: %s (%d auctions, %d items)", "Letzter vollständiger Scan: %s (%d Auktionen, %d Gegenstände)",
        "Dernier scan complet : %s (%d enchères, %d objets)", "Último escaneo completo: %s (%d subastas, %d objetos)",
        "Última varredura completa: %s (%d leilões, %d itens)", "Последний полный скан: %s (%d лотов, %d предметов)",
        "마지막 전체 스캔: %s (경매 %d개, 아이템 %d종)", "上次完整掃描：%s（%d 筆拍賣，%d 種物品）",
        "Ultima scansione completa: %s (%d aste, %d oggetti)", "上次完整扫描：%s（%d 笔拍卖，%d 种物品）" },
    scanNever = { "No complete scan for this market yet.", "Für diesen Markt gibt es noch keinen vollständigen Scan.",
        "Aucun scan complet pour ce marché.", "Aún no hay un escaneo completo de este mercado.",
        "Ainda não há varredura completa deste mercado.", "Для этого рынка ещё нет полного скана.",
        "이 시장의 전체 스캔이 아직 없습니다.", "此市場尚無完整掃描。", "Nessuna scansione completa per questo mercato.",
        "此市场尚无完整扫描。" },
    scanAborted = { "Scan aborted. The previous result was kept.", "Scan abgebrochen. Der vorherige Stand bleibt erhalten.",
        "Scan interrompu. Le résultat précédent est conservé.", "Escaneo cancelado. Se conserva el resultado anterior.",
        "Varredura cancelada. O resultado anterior foi mantido.", "Сканирование прервано. Прежний результат сохранён.",
        "스캔이 중단되었습니다. 이전 결과를 유지합니다.", "掃描已中止，保留先前的結果。",
        "Scansione interrotta. Il risultato precedente è stato mantenuto.", "扫描已中止，保留先前的结果。" },
    scanNoData = { "The auction house sent no data. Wait a moment and try again.",
        "Das Auktionshaus hat keine Daten geliefert. Kurz warten und erneut versuchen.",
        "L'HV n'a envoyé aucune donnée. Patientez et réessayez.",
        "La casa de subastas no envió datos. Espera un momento e inténtalo de nuevo.",
        "A casa de leilões não enviou dados. Aguarde um momento e tente de novo.",
        "Аукцион не прислал данные. Подождите и повторите.", "경매장이 데이터를 보내지 않았습니다. 잠시 후 다시 시도하세요.",
        "拍賣場未傳回資料，請稍候再試。", "La casa d'aste non ha inviato dati. Attendi e riprova.",
        "拍卖行未返回数据，请稍候再试。" },
    scanUnsupported = { "This client offers no auction call ForeverCraft can use. Type /fcscan diag.",
        "Dieser Client bietet keinen nutzbaren Auktionsaufruf. /fcscan diag eingeben.",
        "Ce client n'offre aucun appel utilisable. Tapez /fcscan diag.",
        "Este cliente no ofrece una llamada utilizable. Escribe /fcscan diag.",
        "Este cliente não oferece uma chamada utilizável. Digite /fcscan diag.",
        "Клиент не поддерживает нужные вызовы. Введите /fcscan diag.", "사용 가능한 경매 호출이 없습니다. /fcscan diag 입력.",
        "此用戶端沒有可用的拍賣呼叫，請輸入 /fcscan diag。", "Questo client non offre chiamate utilizzabili. Digita /fcscan diag.",
        "此客户端没有可用的拍卖调用，请输入 /fcscan diag。" },
    scanStarted = { "Full scan started. Waiting for the auction house…", "Vollscan gestartet. Warte auf das Auktionshaus …",
        "Scan complet lancé. En attente de l'HV…", "Escaneo completo iniciado. Esperando la casa de subastas…",
        "Varredura completa iniciada. Aguardando a casa de leilões…", "Полный скан запущен. Ожидание аукциона…",
        "전체 스캔을 시작했습니다. 경매장을 기다리는 중…", "已開始完整掃描，等待拍賣場…",
        "Scansione completa avviata. In attesa della casa d'aste…", "已开始完整扫描，等待拍卖行…" },
    scanNotOpen = { "Open the auction house first, then start the scan.", "Zuerst das Auktionshaus öffnen, dann den Scan starten.",
        "Ouvrez d'abord l'HV, puis lancez le scan.", "Abre primero la casa de subastas y luego inicia el escaneo.",
        "Abra primeiro a casa de leilões e inicie a varredura.", "Сначала откройте аукцион, затем запустите скан.",
        "먼저 경매장을 열고 스캔을 시작하세요.", "請先開啟拍賣場，再開始掃描。",
        "Apri prima la casa d'aste, poi avvia la scansione.", "请先打开拍卖行，再开始扫描。" },
    scanFullSub = { "Capture prices for the whole auction house", "Preise für das gesamte Auktionshaus erfassen",
        "Relever les prix de tout l'HV", "Registrar los precios de toda la casa de subastas",
        "Registrar os preços de toda a casa de leilões", "Собрать цены всего аукциона", "경매장 전체의 가격 수집",
        "記錄整個拍賣場的價格", "Rileva i prezzi di tutta la casa d'aste", "记录整个拍卖行的价格" },
    scanListSub = { "Update prices for your materials", "Preise für deine Materialien aktualisieren",
        "Actualiser les prix de vos matériaux", "Actualizar los precios de tus materiales",
        "Atualizar os preços dos seus materiais", "Обновить цены ваших материалов", "내 재료 가격 갱신",
        "更新你的材料價格", "Aggiorna i prezzi dei tuoi materiali", "更新你的材料价格" },
    scanBarFull = { "%s of %s auctions · %d %%", "%s von %s Auktionen · %d %%", "%s sur %s enchères · %d %%",
        "%s de %s subastas · %d %%", "%s de %s leilões · %d %%", "%s из %s лотов · %d %%", "경매 %s / %s · %d %%",
        "%s / %s 筆拍賣 · %d %%", "%s di %s aste · %d %%", "%s / %s 笔拍卖 · %d %%" },
    scanBarList = { "%d of %d materials checked", "%d von %d Materialien geprüft", "%d matériaux vérifiés sur %d",
        "%d de %d materiales comprobados", "%d de %d materiais verificados", "Проверено материалов: %d из %d",
        "재료 %d / %d 확인", "已檢查 %d / %d 種材料", "%d di %d materiali controllati", "已检查 %d / %d 种材料" },
    scanBarDone = { "%s auctions processed", "%s Auktionen verarbeitet", "%s enchères traitées",
        "%s subastas procesadas", "%s leilões processados", "Обработано лотов: %s", "경매 %s개 처리됨",
        "已處理 %s 筆拍賣", "%s aste elaborate", "已处理 %s 笔拍卖" },
    scanBarFailed = { "Scan not completed", "Scan nicht abgeschlossen", "Scan non terminé", "Escaneo no completado",
        "Varredura não concluída", "Скан не завершён", "스캔이 완료되지 않았습니다", "掃描未完成",
        "Scansione non completata", "扫描未完成" },
    scanListEmpty = { "The shopping list has no materials to scan.", "Die Einkaufsliste enthält keine Materialien zum Scannen.",
        "La liste d'achats ne contient aucun matériau.", "La lista de compras no tiene materiales que escanear.",
        "A lista de compras não tem materiais para varrer.", "В списке покупок нет материалов для скана.",
        "스캔할 재료가 구매 목록에 없습니다.", "購物清單中沒有可掃描的材料。",
        "La lista della spesa non contiene materiali da scansionare.", "购物清单中没有可扫描的材料。" },
    scanNumSep = { ",", ".", "\194\160", ".", ".", "\194\160", ",", ",", ".", "," },
    scanSeconds = { "%d s", "%d s", "%d s", "%d s", "%d s", "%d с", "%d초", "%d 秒", "%d s", "%d 秒" },
    scanNoAnswer = { "No answer from the auction house within %d seconds.", "Innerhalb von %d Sekunden keine Antwort vom Auktionshaus erhalten.",
        "Aucune réponse de l'HV en %d secondes.", "Sin respuesta de la casa de subastas en %d segundos.",
        "Sem resposta da casa de leilões em %d segundos.", "Аукцион не ответил за %d с.", "%d초 안에 경매장 응답이 없습니다.",
        "%d 秒內未收到拍賣場的回應。", "Nessuna risposta dalla casa d'aste entro %d secondi.", "%d 秒内未收到拍卖行的响应。" },
    scanNoEntries = { "Answer received, but no entries are available.", "Antwort erhalten, aber keine Einträge verfügbar.",
        "Réponse reçue, mais aucune entrée disponible.", "Respuesta recibida, pero no hay entradas disponibles.",
        "Resposta recebida, mas não há entradas disponíveis.", "Ответ получен, но записей нет.",
        "응답을 받았지만 사용할 수 있는 항목이 없습니다.", "已收到回應，但沒有可用的項目。",
        "Risposta ricevuta, ma nessuna voce disponibile.", "已收到响应，但没有可用的条目。" },
    scanCooldownLeft = { "Available again in %s", "Wieder verfügbar in %s", "De nouveau disponible dans %s",
        "Disponible de nuevo en %s", "Disponível novamente em %s", "Снова доступно через %s", "%s 후 다시 사용 가능",
        "%s 後可再次使用", "Di nuovo disponibile tra %s", "%s 后可再次使用" },
    scanCooldownChat = { "Full scans are blocked for another %s. No request was sent.",
        "Vollscans sind noch %s gesperrt. Es wurde keine Anfrage gesendet.",
        "Les scans complets sont bloqués encore %s. Aucune requête envoyée.",
        "Los escaneos completos están bloqueados %s más. No se envió ninguna solicitud.",
        "As varreduras completas estão bloqueadas por mais %s. Nenhuma solicitação foi enviada.",
        "Полный скан заблокирован ещё на %s. Запрос не отправлен.", "전체 스캔이 %s 동안 더 제한됩니다. 요청을 보내지 않았습니다.",
        "完整掃描仍被鎖定 %s，未送出請求。", "Le scansioni complete sono bloccate ancora per %s. Nessuna richiesta inviata.",
        "完整扫描仍被锁定 %s，未发送请求。" },
    scanBusy = { "A scan is already running.", "Es läuft bereits ein Scan.", "Un scan est déjà en cours.",
        "Ya hay un escaneo en curso.", "Já há uma varredura em andamento.", "Сканирование уже идёт.",
        "이미 스캔이 진행 중입니다.", "掃描進行中。", "Una scansione è già in corso.", "扫描进行中。" },
    scanSkipped = { "%d auctions without readable data were skipped.", "%d Auktionen ohne lesbare Daten wurden übersprungen.",
        "%d enchères illisibles ignorées.", "Se omitieron %d subastas sin datos legibles.",
        "%d leilões sem dados legíveis foram ignorados.", "Пропущено лотов без данных: %d.",
        "읽을 수 없는 경매 %d개를 건너뛰었습니다.", "已略過 %d 筆無法讀取的拍賣。", "%d aste senza dati leggibili ignorate.",
        "已跳过 %d 笔无法读取的拍卖。" },
}
-- luacheck: pop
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

local function text(key)
    local L = addon.GetText()
    return L[key] or addon.strings.enUS[key] or key
end

local prices = addon.prices
local CHUNK, SETTLE, TIMEOUT, ITEM_TIMEOUT, ZERO_GRACE = 400, 0.6, 45, 12, 5

local run = { state = "idle", token = 0 }
scan.run = run
local logging
local logLines = {}

local function say(...)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffForeverCraft|r " .. table.concat({ ... }, " "))
    end
end

local function trace(line)
    if not logging then return end
    logLines[#logLines + 1] = ("%.2f %s"):format(GetTime and GetTime() or 0, line)
    say(line)
end

-- Status shown by the footer of the shopping list (SideShopping.lua) ----------------------------------------------
-- One state for the buttons, /fcscan start and /fcscan list: phase idle | waiting | reading | list | done | failed.
local view = { phase = "idle", done = 0, total = 0 }
scan.view = view
local footers = {}
local FOOTER_HEIGHT = 160
scan.FOOTER_HEIGHT = FOOTER_HEIGHT

local function lastScanLine()
    local market = prices.market(prices.marketKey())
    local full = market and market.full
    if not full then return text("scanNever") end
    return text("scanLast"):format(date("%Y-%m-%d %H:%M", full.at), full.auctions or 0, full.items or 0)
end

local function group(number)
    local sep = text("scanNumSep")
    local digits = tostring(math.floor(number))
    local marked = digits:reverse():gsub("(%d%d%d)", "%1"):reverse()
    return (marked:gsub("^", ""):gsub("", sep))
end
scan.group = group

local COLORS = { progress = { 0.9, 0.7, 0.2 }, done = { 0.25, 0.7, 0.3 }, failed = { 0.75, 0.25, 0.2 } }

-- Full scan cooldown ----------------------------------------------------------------------------------------------
-- The client allows one full list request per 15 minutes (documented rule; the length is not measured here). The
-- period counts from the moment the request was sent and starts only once a REPLICATE_ITEM_LIST_UPDATE with entries
-- confirmed it: a click, a timeout without an answer or AUCTION_HOUSE_THROTTLED_SYSTEM_READY start nothing. It is kept
-- for the whole account (ForeverCraftPrices.fullScan) and is separate from the time of the stored prices.
local COOLDOWN = 15 * 60
scan.COOLDOWN = COOLDOWN

function scan.cooldownLeft()
    local state = prices.db().fullScan
    local left = state and state.endsAt and state.endsAt - time() or 0
    -- a clock set back must not block for longer than the period itself
    return math.max(0, math.min(left, COOLDOWN))
end

local function setCooldown(startedAt, source)
    prices.db().fullScan = { startedAt = startedAt, endsAt = startedAt + COOLDOWN, source = source }
end

local function mmss(seconds)
    seconds = math.ceil(seconds)
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

local function paint(footer)
    local busy = run.state ~= "idle"
    local phase = view.phase
    footer.full.title:SetText(text("scanButton"))
    local cooling = scan.cooldownLeft()
    footer.full.sub:SetText(cooling > 0 and not busy and text("scanCooldownLeft"):format(mmss(cooling))
        or text("scanFullSub"))
    footer.list.title:SetText(text("scanListButton"))
    footer.list.sub:SetText(text("scanListSub"))
    local fullOff = busy or cooling > 0
    footer.full:SetEnabled(not fullOff)
    footer.full:SetAlpha(fullOff and 0.55 or 1)
    footer.list:SetEnabled(not busy)
    footer.list:SetAlpha(busy and 0.55 or 1)
    -- the countdown ticks only while there is one; the button frees itself when it runs out
    footer:SetScript("OnUpdate", cooling > 0 and footer.tick or nil)
    local bar, color, label, value = footer.bar, COLORS.progress, "", 0
    local animated = false
    if phase == "waiting" then
        label, animated = text("scanWaiting") .. "  " .. text("scanSeconds"):format(footer.waited(view)), true
    elseif phase == "reading" then
        value = view.total > 0 and view.done / view.total or 0
        label = text("scanBarFull"):format(group(view.done), group(view.total), math.floor(value * 100))
    elseif phase == "list" then
        value = view.total > 0 and view.done / view.total or 0
        label = text("scanBarList"):format(view.done, view.total)
    elseif phase == "done" then
        color, value = COLORS.done, 1
        label = view.kind == "list" and text("scanBarList"):format(view.done, view.total)
            or text("scanBarDone"):format(group(view.total))
    elseif phase == "failed" then
        color, label = COLORS.failed, text("scanBarFailed")
    end
    bar:SetStatusBarColor(color[1], color[2], color[3])
    bar:SetValue(value)
    bar.label:SetText(label)
    bar:SetScript("OnUpdate", animated and footer.animate or nil)
    footer.message:SetText(view.message or (phase == "idle" and lastScanLine()) or "")
    local tint = phase == "failed" and { 1, 0.45, 0.4 } or { 0.8, 0.8, 0.8 }
    footer.message:SetTextColor(tint[1], tint[2], tint[3])
end

local function render()
    for _, footer in ipairs(footers) do paint(footer) end
end

local function setView(phase, kind, done, total, message)
    if phase == "waiting" and view.phase ~= "waiting" then view.since = GetTime() end
    view.phase, view.kind, view.done, view.total, view.message = phase, kind, done or 0, total or 0, message
    render()
end

local function finish(message, ok, kind, done, total)
    if not ok and addon.auctionDiag then addon.auctionDiag.scanFailed(kind, message) end
    run.probe = nil
    run.state, run.token = "idle", run.token + 1
    run.staging, run.queue, run.stage = nil, nil, nil
    setView(ok and "done" or "failed", kind, done, total, message)
end

function scan.buildFooter(parent)
    local footer = CreateFrame("Frame", nil, parent)
    footer:SetHeight(FOOTER_HEIGHT)
    local function action(icon, onClick)
        local button = addon.ActionButton(footer, false)
        button:SetHeight(addon.ui.theme.button.large)
        button.icon:SetTexture(icon)
        button:SetScript("OnClick", onClick)
        return button
    end
    footer.full = action(addon.ui and addon.ui.ICONS and addon.ui.ICONS.auctionHouse, function() scan.start() end)
    footer.full:SetPoint("TOPLEFT")
    footer.full:SetPoint("TOPRIGHT")
    footer.list = action("Interface\\Icons\\INV_Misc_Note_01", function() scan.startList() end)
    footer.list:SetPoint("TOPLEFT", footer.full, "BOTTOMLEFT", 0, -8)
    footer.list:SetPoint("TOPRIGHT", footer.full, "BOTTOMRIGHT", 0, -8)
    local bar = CreateFrame("StatusBar", nil, footer)
    footer.bar = bar
    bar:SetHeight(14)
    bar:SetPoint("TOPLEFT", footer.list, "BOTTOMLEFT", 2, -6)
    bar:SetPoint("TOPRIGHT", footer.list, "BOTTOMRIGHT", -2, -6)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetMinMaxValues(0, 1)
    local back = bar:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0, 0, 0, 0.55)
    bar.label = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.label:SetPoint("CENTER")
    footer.message = footer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    footer.message:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -3)
    footer.message:SetPoint("RIGHT", -2, 0)
    footer.message:SetJustifyH("LEFT")
    footer.message:SetJustifyV("TOP")
    footer.message:SetHeight(26)
    -- the wait for the client has no known size: a bar that runs back and forth
    local clock = 0
    footer.waited = function(state) return math.max(0, math.floor(GetTime() - (state.since or GetTime()))) end
    footer.animate = function(self, elapsed)
        clock = clock + (elapsed or 0)
        local waited = footer.waited(view)
        if waited ~= footer.shownSeconds then
            footer.shownSeconds = waited
            bar.label:SetText(text("scanWaiting") .. "  " .. text("scanSeconds"):format(waited))
        end
        local phase = (clock * 0.7) % 2
        self:SetValue(phase < 1 and phase or 2 - phase)
    end
    footer.tick = function(_, elapsed)
        footer.ticked = (footer.ticked or 0) + (elapsed or 0)
        if footer.ticked >= 0.5 then
            footer.ticked = 0
            paint(footer)
        end
    end
    footer:HookScript("OnShow", function() paint(footer) end)
    footers[#footers + 1] = footer
    paint(footer)
    return footer
end

-- Full scan -------------------------------------------------------------------------------------------------------
local function readInfo(index)
    local AH = C_AuctionHouse
    local first, _, count, _, _, _, _, minBid, _, buyout, _, _, _, owner, ownerFull, _, itemID, hasAll =
        AH.GetReplicateItemInfo(index)
    local name = first
    if type(first) == "table" then
        count, buyout = first.count or first.quantity, first.buyoutPrice or first.buyout
        itemID, hasAll, owner, ownerFull = first.itemID, true, first.owner, first.ownerFullName
        name = first.name
    end
    if not itemID and AH.GetReplicateItemLink then
        local link = AH.GetReplicateItemLink(index)
        if link then itemID = tonumber(tostring(link):match("item:(%d+)")) end
    end
    return itemID, count, buyout, hasAll, owner or ownerFull, name, minBid
end

-- Every entry of the list lands in exactly one of these counters (so they add up to the list size):
--   used        a price was taken (instant buy per piece); incomplete = the subset the client marked as
--               "not all info" but that had item, count and buyout, so the price is still valid
--   noBuyout    a valid auction that has no instant-buy price (bid only): not an error, no price to take
--   noItem      no item id from the list entry or its link: nothing to attach a price to (unreadable)
--   badCount    item known but no usable stack size (unreadable)
local function newStats() return { used = 0, incomplete = 0, noBuyout = 0, noItem = 0, badCount = 0 } end

local function commit(staging, total, stats, started)
    local commitStart = debugprofilestop and debugprofilestop()
    local measuring = addon.perf and addon.perf.begin("scan.commit")
    local market = prices.market(prices.marketKey(), true)
    local items = 0
    for _ in pairs(staging) do items = items + 1 end
    local skipped = stats.noItem + stats.badCount
    market.items, market.seen = staging, {}
    local full = { at = time(), auctions = stats.used, total = total, items = items }
    market.full = full
    prices.invalidate()
    -- 0.1.227: the price levels of the wanted items, written in time slices (nothing of this blocks the scan result)
    local stage = run.stage
    run.stage = nil
    if stage then
        local metrics = run.metrics
        local okLevels, errLevels = pcall(prices.levels.commitFull, stage, full.at, { gap = skipped }, function(done)
            full.levels, full.levelsOwnNames, full.levelsPartial = done.items, done.ownNames, not done.wantedComplete or nil
            if metrics then metrics.levelItems, metrics.levelSteps, metrics.levelMs = done.items, done.steps, done.ms end
            trace(("price levels: %d items, %d own pieces recognised by name%s"):format(done.items, done.ownNames,
                done.wantedComplete and "" or " (wanted list was not complete)"))
        end)
        if not okLevels then trace("price levels failed: " .. tostring(errLevels)) end
    end
    local sum = stats.used + stats.noBuyout + skipped
    trace(("processing took %.1f s"):format(GetTime() - started))
    if run.probe then
        run.probe.finish(staging, total, stats, { waited = started - (run.calledAt or started),
            processing = GetTime() - started })
        run.probe = nil
    end
    trace(("reasons: price taken %d (of these %d with incomplete item info), without instant buy %d, "
        .. "no item id %d, no stack size %d - sum %d of %d%s"):format(stats.used, stats.incomplete, stats.noBuyout,
        stats.noItem, stats.badCount, sum, total, sum == total and "" or "  MISMATCH"))
    trace(("commit: %d auctions, %d items"):format(stats.used, items))
    local message = text("scanDone"):format(stats.used, items)
    if skipped > 0 then message = message .. "  " .. text("scanSkipped"):format(skipped) end
    local metrics = run.metrics
    if metrics then
        metrics.items, metrics.processing = items, GetTime() - started
        scan.metrics, run.metrics = metrics, nil
    end
    finish(message, true, "full", total, total)
    if addon.RefreshShoppingPrices then addon.RefreshShoppingPrices() end
    if metrics and commitStart then metrics.commit = debugprofilestop() - commitStart end
    if measuring then addon.perf.finish("scan.commit") end
end

-- the work is spread over frames by time, not by count: a fixed block per frame made 378,000 entries last
-- many seconds. 0.1.229: the time per frame is no longer a fixed 8 ms but comes from the shared budget (addon.perf):
-- 60 % of the real frame time, at most 6 ms, less while moving, in combat or at a low frame rate. The clock is read
-- every 16 entries (a fixed 64 let one frame overshoot by about 2 ms: the client call per entry is the expensive part).
local CHECK_EVERY = 16
local PAINT_SECONDS = 0.2

local function readChunk(token, from, total, staging, stats, started)
    if token ~= run.token then return end
    local index = from
    local stage = run.stage
    local clock = debugprofilestop
    local perf = addon.perf
    local limit, budget
    if perf and clock then limit, budget = perf.slice("scan") end
    local chunkStart = limit and clock() or nil
    local measuring = perf and perf.begin("scan.chunk")
    while index <= total do
        local itemID, count, buyout, hasAll, owner, name, minBid = readInfo(index)
        if run.probe then run.probe.add(index, itemID, count, buyout, hasAll, owner, name, minBid) end
        if not itemID then
            stats.noItem = stats.noItem + 1
        elseif not count or count <= 0 then
            stats.badCount = stats.badCount + 1
        elseif not buyout or buyout <= 0 then
            stats.noBuyout = stats.noBuyout + 1
        else
            local unit = math.max(1, math.floor(buyout / count + 0.5))
            if stage and stage.wanted[itemID] then stage.add(itemID, count, buyout, owner) end
            local known = staging[itemID]
            if not known or unit < known then staging[itemID] = unit end
            stats.used = stats.used + 1
            if hasAll == false then stats.incomplete = stats.incomplete + 1 end
        end
        index = index + 1
        if limit then
            if index % CHECK_EVERY == 0 and clock() >= limit then break end
        elseif index - from >= CHUNK then
            break
        end
    end
    if measuring then perf.finish("scan.chunk") perf.count("scan.entries", index - from) end
    local metrics = run.metrics
    if metrics and chunkStart then
        local used = perf.spend(chunkStart)
        metrics.frames, metrics.cpu = metrics.frames + 1, metrics.cpu + used
        if used > metrics.maxFrame then metrics.maxFrame = used end
        metrics.budgetSum, metrics.lastBudget = metrics.budgetSum + (budget or 0), budget
        if perf.inCombat() then metrics.combatFrames = metrics.combatFrames + 1 end
        if perf.isMoving() then metrics.movingFrames = metrics.movingFrames + 1 end
    end
    if index > total then return commit(staging, total, stats, started) end
    -- the bar is repainted a few times per second, not every frame
    local stamp = GetTime()
    if not run.paintedAt or stamp - run.paintedAt >= PAINT_SECONDS then
        run.paintedAt = stamp
        setView("reading", "full", index - 1, total)
    end
    C_Timer.After(0, function() readChunk(token, index, total, staging, stats, started) end)
end

-- one compact line when a full scan ends without a list (only printed while /fcscan log is on)
local function traceAbort(reason)
    if not logging then return end
    local now = GetTime()
    local events = run.events or { n = 0 }
    local market = prices.market(prices.marketKey())
    local full = market and market.full
    local last = full and ("%s ago, %d entries"):format(prices.ageText(math.max(0, time() - full.at)), full.total or 0)
        or "none known"
    local answer = events.n == 0 and "no REPLICATE_ITEM_LIST_UPDATE"
        or ("%d event(s), first after %.1f s, last after %.1f s, last count %s"):format(events.n,
            events.first - (run.calledAt or events.first), events.latest - (run.calledAt or events.latest),
            tostring(events.count))
    trace(("replicate abort (%s): %.1f s since ReplicateItems(); %s; last complete scan: %s"):format(reason,
        now - (run.calledAt or now), answer, last))
end

local function beginReading()
    local token = run.token
    local total = C_AuctionHouse.GetNumReplicateItems() or 0
    local now = GetTime()
    trace(("replicate list ready: %d entries; %.1f s since ReplicateItems(), %.1f s since the first event")
        :format(total, now - (run.calledAt or now), now - (run.firstEventAt or now)))
    if total == 0 then
        -- an empty answer may be followed by the real list: give it a short grace period before giving up
        local mine = run.settle
        C_Timer.After(ZERO_GRACE, function()
            if token == run.token and run.state == "waiting" and run.settle == mine then
                run.lastTimeoutAt = GetTime()
                traceAbort("answered with no entries")
                finish(text("scanNoEntries"), false, "full")
            end
        end)
        return
    end
    run.state = "reading"
    run.stage = prices.levels and prices.levels.newStage() or nil
    run.probe = addon.auctionDiag and addon.auctionDiag.scanProbe()
    -- what /fcperf report shows about the last scan (a handful of counters per frame, always kept)
    run.metrics = { entries = total, waited = now - (run.calledAt or now), frames = 0, cpu = 0, maxFrame = 0, budgetSum = 0,
        combatFrames = 0, movingFrames = 0 }
    run.paintedAt = nil
    readChunk(token, 1, total, {}, newStats(), now)
end

function scan.startFull()
    local AH = C_AuctionHouse
    if run.state ~= "idle" then return say(text("scanBusy")) end
    if not scan.open then return say(text("scanNotOpen")) end
    if not (AH and AH.ReplicateItems and AH.GetNumReplicateItems and AH.GetReplicateItemInfo) then
        say(text("scanUnsupported"))
        return setView("failed", "full", 0, 0, text("scanUnsupported"))
    end
    local left = scan.cooldownLeft()
    if left > 0 then return say(text("scanCooldownChat"):format(mmss(left))) end
    say(text("scanStarted"))
    -- the items that get price levels (known recipes, shopping list, own auctions) are collected while the client prepares
    if prices.levels then pcall(prices.levels.prepare) end
    run.token, run.state = run.token + 1, "waiting"
    local token = run.token
    setView("waiting", "full")
    trace("ReplicateItems()")
    run.calledAt, run.firstEventAt, run.events = GetTime(), nil, { n = 0 }
    run.calledEpoch, run.confirmed, run.unanswered = time(), false, false
    view.since = run.calledAt
    local ok, err = pcall(AH.ReplicateItems)
    if not ok then
        trace("ReplicateItems failed: " .. tostring(err))
        traceAbort("call failed")
        return finish(text("scanNoData"), false, "full")
    end
    C_Timer.After(TIMEOUT, function()
        if token == run.token and run.state == "waiting" then
            run.lastTimeoutAt = GetTime()
            run.unanswered = run.events.n == 0
            local waited = math.floor(GetTime() - run.calledAt + 0.5)
            -- an answer that came but was empty is reported by its own path; here nothing usable arrived
            traceAbort(run.events.n == 0 and "no answer" or "answers without a usable list")
            finish(run.events.n == 0 and text("scanNoAnswer"):format(waited) or text("scanNoEntries"), false, "full")
        end
    end)
end

-- the one entry for the full scan: header button, scan bar and /fcscan start
function scan.start() scan.startFull() end

-- the list can arrive in several events; reading starts once it has been quiet for a moment
local function onReplicate()
    local now = GetTime()
    local count = C_AuctionHouse.GetNumReplicateItems and C_AuctionHouse.GetNumReplicateItems()
    if run.state ~= "waiting" then
        -- a list that nobody of ours is waiting for: a full scan of another addon, or the late answer of an
        -- attempt of ours that had timed out; either way the client has delivered a full list
        if run.state == "idle" and (count or 0) > 0 and scan.cooldownLeft() == 0 then
            local ours = run.unanswered and run.calledEpoch and now - (run.calledAt or 0) < COOLDOWN
            setCooldown(ours and run.calledEpoch or time(), ours and "own" or "foreign")
            if ours then run.confirmed, run.unanswered = true, false end
            trace(("cooldown started by %s full scan event, %d entries"):format(ours and "the late answer of our own"
                or "another addon's", count))
            render()
        end
        -- the scan already ended (timeout, abort) or is reading: the event changes nothing
        trace(("REPLICATE_ITEM_LIST_UPDATE while %s, count %s, %.1f s after the last ReplicateItems(): ignored")
            :format(run.state, tostring(count), now - (run.calledAt or now)))
        return
    end
    local token = run.token
    local events = run.events or { n = 0 }
    run.events = events
    events.n, events.count, events.latest = events.n + 1, count, now
    events.first = events.first or now
    -- the first list with entries confirms the request: the 15 minutes count from when it was sent
    if (count or 0) > 0 and not run.confirmed then
        run.confirmed = true
        setCooldown(run.calledEpoch or time(), "own")
        trace(("cooldown started: counts from the request, %s ago"):format(mmss(time() - (run.calledEpoch or time()))))
        render()
    end
    if events.n == 1 and run.lastTimeoutAt and now - run.lastTimeoutAt < 120 then
        trace(("note: the previous attempt ended %.0f s ago without a list, so this may be its late answer")
            :format(now - run.lastTimeoutAt))
    end
    if not run.firstEventAt then
        run.firstEventAt = GetTime()
        trace(("first REPLICATE_ITEM_LIST_UPDATE %.1f s after ReplicateItems()")
            :format(run.firstEventAt - (run.calledAt or run.firstEventAt)))
    end
    run.settle = (run.settle or 0) + 1
    local mine = run.settle
    trace("REPLICATE_ITEM_LIST_UPDATE, count " .. tostring(count))
    C_Timer.After(SETTLE, function()
        if token == run.token and run.state == "waiting" and mine == run.settle then beginReading() end
    end)
end

-- Shopping list rescan ----------------------------------------------------------------------------------------------
local function listItems()
    local list, seen = {}, {}
    for _, entry in pairs(ForeverCraftShopping or {}) do
        for itemID in pairs(type(entry) == "table" and (entry.items or entry) or {}) do
            if type(itemID) == "number" and not seen[itemID] then seen[itemID], list[#list + 1] = true, itemID end
        end
    end
    table.sort(list)
    return list
end

local function cheapestOf(itemID)
    local AH = C_AuctionHouse
    if AH.GetNumCommoditySearchResults and (AH.GetNumCommoditySearchResults(itemID) or 0) > 0 then
        local info = AH.GetCommoditySearchResultInfo(itemID, 1)
        if info and info.unitPrice and info.unitPrice > 0 then return info.unitPrice end
    end
    if AH.GetNumItemSearchResults and AH.MakeItemKey then
        local key = AH.MakeItemKey(itemID)
        local count = AH.GetNumItemSearchResults(key) or 0
        local best
        for index = 1, count do
            local info = AH.GetItemSearchResultInfo(key, index)
            local buyout = info and info.buyoutAmount
            if buyout and buyout > 0 then
                local unit = buyout / math.max(1, info.quantity or 1)
                if not best or unit < best then best = unit end
            end
        end
        if best then return math.max(1, math.floor(best + 0.5)) end
    end
end

local nextItem
local function itemDone(token, answered)
    if token ~= run.token or run.state ~= "targeted" then return end
    local q = run.queue
    local itemID = q.list[q.index]
    local unit = answered and cheapestOf(itemID)
    local market = prices.market(prices.marketKey(), true)
    -- a seen-and-empty item (nothing offered) clears an old price, a missing answer keeps it
    if answered then
        market.items[itemID] = unit or nil
        market.seen[itemID] = time()
        if unit then q.priced = q.priced + 1 end
    end
    trace(("item %d: %s"):format(itemID, answered and tostring(unit) or "no answer"))
    prices.invalidate()
    q.index = q.index + 1
    setView("list", "list", q.index - 1, #q.list)
    C_Timer.After(0.3, function() nextItem(token) end)
end

nextItem = function(token)
    if token ~= run.token or run.state ~= "targeted" then return end
    local q, AH = run.queue, C_AuctionHouse
    if q.index > #q.list then
        local message = text("scanListDone"):format(q.priced, #q.list)
        finish(message, true, "list", #q.list, #q.list)
        if addon.RefreshShoppingPrices then addon.RefreshShoppingPrices() end
        return
    end
    -- the client rations queries: wait until it says the next one is allowed
    if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
        return C_Timer.After(0.5, function() nextItem(token) end)
    end
    local itemID = q.list[q.index]
    setView("list", "list", q.index - 1, #q.list)
    q.waiting, q.stamp = itemID, (q.stamp or 0) + 1
    local stamp = q.stamp
    trace("SendSearchQuery " .. itemID)
    local ok, err = pcall(AH.SendSearchQuery, AH.MakeItemKey(itemID), {}, true)
    if not ok then trace("SendSearchQuery failed: " .. tostring(err)) return itemDone(token, false) end
    C_Timer.After(ITEM_TIMEOUT, function()
        if token == run.token and run.state == "targeted" and q.waiting == itemID and q.stamp == stamp then
            q.waiting = nil
            itemDone(token, false)
        end
    end)
end

-- items: a list of item ids to search one by one (the shopping list when nil). One request per item, only after the
-- player asked (a button or /fcscan list); 0.1.226: "My auctions" asks for the items of the own auctions this way.
function scan.startList(items)
    local AH = C_AuctionHouse
    if run.state ~= "idle" then return say(text("scanBusy")) end
    if not scan.open then return say(text("scanNotOpen")) end
    if not (AH and AH.SendSearchQuery and AH.MakeItemKey) then
        say(text("scanUnsupported"))
        return setView("failed", "list", 0, 0, text("scanUnsupported"))
    end
    local list = items or listItems()
    if #list == 0 then return setView("failed", "list", 0, 0, text("scanListEmpty")) end
    run.token, run.state = run.token + 1, "targeted"
    setView("list", "list", 0, #list)
    run.queue = { list = list, index = 1, priced = 0 }
    nextItem(run.token)
end

local function onSearchResult(itemID)
    local q = run.queue
    if run.state ~= "targeted" or not q or q.waiting ~= itemID then return end
    -- commodity answers can arrive in parts: take them once the full list is there
    local has = C_AuctionHouse.HasFullCommoditySearchResults
    if has and not has(itemID) and C_AuctionHouse.RequestMoreCommoditySearchResults then
        trace("more results requested " .. itemID)
        return C_AuctionHouse.RequestMoreCommoditySearchResults(itemID)
    end
    q.waiting = nil
    itemDone(run.token, true)
end

-- Events ----------------------------------------------------------------------------------------------------------
local function detectKind()
    local kind
    if UnitExists and UnitExists("npc") and UnitFactionGroup then kind = UnitFactionGroup("npc") or "Neutral" end
    trace("market kind: " .. tostring(kind))
    prices.setKind(kind)
end

local frame = CreateFrame("Frame")
addon.modules.listen("scanner", frame, { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "REPLICATE_ITEM_LIST_UPDATE",
    "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" })
frame:SetScript("OnEvent", function(_, event, arg)
    if event ~= "REPLICATE_ITEM_LIST_UPDATE" then trace(event .. " " .. tostring(arg)) end
    if event == "AUCTION_HOUSE_SHOW" then
        scan.open = true
        detectKind()
        if run.state == "idle" then setView("idle") end
    elseif event == "AUCTION_HOUSE_CLOSED" then
        scan.open = false
        if run.state ~= "idle" then finish(text("scanAborted"), false, run.state == "targeted" and "list" or "full") end
    elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
        onReplicate()
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
        if prices.levels then pcall(prices.levels.noteSearch, "commodity", arg) end
        onSearchResult(arg)
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
        if prices.levels and type(arg) == "table" then pcall(prices.levels.noteSearch, "item", arg) end
        local itemID = type(arg) == "table" and arg.itemID or arg
        onSearchResult(itemID)
    elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" and run.state == "targeted" then
        -- the client dropped the query: try the same item again after a pause
        local q = run.queue
        if q then q.waiting, q.stamp = nil, (q.stamp or 0) + 1 end
        C_Timer.After(2, function() nextItem(run.token) end)
    end
end)

-- Diagnostics: what this client really has ---------------------------------------------------------------------------
-- emit: where the lines go (the diagnosis window collects them); without it they are printed to the chat
function scan.diagnose(emit)
    local out = emit or say
    local AH = rawget(_G, "C_AuctionHouse")
    out("C_AuctionHouse:", AH and "present" or "MISSING")
    if AH then
        for _, name in ipairs({ "ReplicateItems", "GetNumReplicateItems", "GetReplicateItemInfo",
            "GetReplicateItemLink",
            "SendSearchQuery", "SendBrowseQuery", "MakeItemKey", "GetNumCommoditySearchResults",
            "GetCommoditySearchResultInfo", "HasFullCommoditySearchResults", "RequestMoreCommoditySearchResults",
            "GetNumItemSearchResults", "GetItemSearchResultInfo", "IsThrottledMessageSystemReady" }) do
            out(("  C_AuctionHouse.%s: %s"):format(name, type(AH[name])))
        end
    end
    for _, name in ipairs({ "QueryAuctionItems", "GetNumAuctionItems", "GetAuctionItemInfo", "CanSendAuctionQuery" }) do
        out(("  legacy %s: %s"):format(name, type(rawget(_G, name))))
    end
    out("  AuctionHouseFrame:", rawget(_G, "AuctionHouseFrame") and "present" or "missing")
    out("  TSM_API:", prices.tsmAvailable() and "GetCustomPriceValue present" or "not available")
    out("  Auctionator.API.v1:", prices.available("Auctionator") and "present" or "not available")
    out("  AucAdvanced.API:", prices.available("Auctioneer") and "present" or "not available")
    out("  market:", prices.marketKey(), "- AH open:", tostring(scan.open and true or false))
    if scan.open and AH and AH.GetNumReplicateItems then
        out("  replicate items now:", tostring(AH.GetNumReplicateItems()))
        if (AH.GetNumReplicateItems() or 0) > 0 then
            local first = AH.GetReplicateItemInfo(1)
            out("  GetReplicateItemInfo(1) first value type:", type(first))
        end
    end
end

function scan.priceReport(itemID)
    local info = prices.lookup(itemID)
    if not info then return say(itemID, "- no price from any enabled source") end
    say(("%d: %s per piece via %s%s"):format(itemID, GetMoneyString and GetMoneyString(info.unit) or info.unit,
        info.source, info.detail and (" (" .. info.detail .. ")") or ""), prices.ageText(info.age) or "age unknown")
end

-- luacheck: globals SLASH_FCSCAN1 SlashCmdList
local function versionText()
    local meta = C_AddOns and C_AddOns.GetAddOnMetadata
    return tostring(meta and meta("ForeverCraft", "Version") or "?")
end

-- /fcscan diag is the report window and nothing else: a silent fall back to the API list would hide that it is missing
local function openDiagnosis()
    local ok, err = false, "AuctionDiag.lua is not loaded"
    if addon.auctionDiag then ok, err = pcall(addon.auctionDiag.show) end
    if ok then return end
    say(text("diagUnavailable"))
    say("ForeverCraft " .. versionText() .. " - " .. tostring(err))
end

SLASH_FCSCAN1 = "/fcscan"
SlashCmdList.FCSCAN = function(message)
    local command, rest = (message or ""):match("^(%S*)%s*(.-)$")
    command = command:lower()
    if command == "diag" then
        openDiagnosis()
    elseif command == "api" then
        say("ForeverCraft " .. versionText())
        scan.diagnose()
    elseif command == "cut" then
        local percent = tonumber(rest)
        if percent and percent >= 0 and percent < 100 then ForeverCraftDB.auctionCutPercent = percent
        elseif rest == "auto" then ForeverCraftDB.auctionCutPercent = nil end
        local multiplier, status, origin = addon.AuctionCut()
        say(("auction house cut: %.1f %% (%s, %s) - /fcscan cut <percent> | auto"):format((1 - multiplier) * 100,
            status, origin))
    elseif command == "log" then
        logging = not logging
        say("event log", logging and "on - start a scan now" or "off")
    elseif command == "price" and tonumber(rest) then
        scan.priceReport(tonumber(rest))
    elseif command == "start" or command == "full" then
        scan.start()
    elseif command == "list" then
        scan.startList()
    else
        say("/fcscan start | diag | api | log | list | price <itemID> | cut <percent|auto>")
    end
end
