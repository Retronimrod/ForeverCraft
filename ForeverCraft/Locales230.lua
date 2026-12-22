local _, addon = ...

-- 0.1.230: translations of the texts that were added after the published 0.1.229 (AssetLocales.lua,
-- AuctionBookLocales.lua, FinanceLocales.lua, DeliveryLocales.lua) for the catalogs that exist besides English and
-- German: French, Spanish, Portuguese, Russian, Korean and Traditional Chinese. Order per key: frFR, esES, ptBR,
-- ruRU, koKR, zhTW. Placeholders (%s, %d) keep their order; tools/test_locale_230.lua checks that. The catalogs of
-- esMX/enGB are aliases and need nothing. Loaded after the files above, so these texts replace their English
-- fallback.
local ORDER = { "frFR", "esES", "ptBR", "ruRU", "koKR", "zhTW" }
-- luacheck: push max_line_length 500
local texts = {
    -- AssetLocales.lua
    assetsTipPendingUnconfirmed = {
        "Les enchères vendues indiquent leur total ; les frais sont calculés. Considérez ce montant comme une estimation jusqu'à la facture.",
        "Las subastas vendidas informan su total; la comisión se calcula. Considera el importe una estimación hasta que llegue la factura.",
        "Leilões vendidos informam o total; a taxa é calculada. Considere o valor uma estimativa até a fatura chegar.",
        "Проданные лоты сообщают общую сумму; комиссия рассчитывается. До получения счёта считайте сумму оценкой.",
        "판매된 경매는 총액을 알려 주며 수수료는 계산한 값입니다. 정산서가 도착하기 전까지는 추정치로 보세요.",
        "已售拍賣會回報總額，手續費為計算值。在收到結算單之前，請將此金額視為估計值。" },
    -- AuctionBookLocales.lua: columns, status, filters
    abc_status = { "Statut", "Estado", "Status", "Статус", "상태", "狀態" },
    abc_time = { "Temps restant", "Tiempo restante", "Tempo restante", "Осталось", "남은 시간", "剩餘時間" },
    abc_timeFull = { "Temps restant / jusqu'au paiement", "Tiempo restante / hasta el pago", "Tempo restante / até o pagamento", "Осталось / до выплаты", "남은 시간 / 지급까지", "剩餘時間／距入帳" },
    abc_payout = { "Paiement", "Pago", "Pagamento", "Выплата", "지급", "入帳" },
    abc_gross = { "Total brut", "Total bruto", "Total bruto", "Всего брутто", "총액(세전)", "總額（未扣除）" },
    abc_net = { "Total net", "Total neto", "Total líquido", "Всего нетто", "순 합계", "淨額合計" },
    asv_active = { "Active", "Activa", "Ativo", "Активен", "진행 중", "進行中" },
    asv_sold = { "Vendue", "Vendida", "Vendido", "Продан", "판매됨", "已售出" },
    asv_soldUnconfirmed = { "Vendue ?", "¿Vendida?", "Vendido?", "Продан?", "판매됨?", "已售出？" },
    asv_expired = { "Expirée", "Caducada", "Expirado", "Истёк", "만료됨", "已過期" },
    asv_cancelled = { "Annulée", "Cancelada", "Cancelado", "Отменён", "취소됨", "已取消" },
    asv_noBuyout = { "Enchère seule", "Solo puja", "Somente lance", "Только ставка", "입찰만", "僅競標" },
    asv_unconfirmed = { "Incertain", "Incierto", "Incerto", "Неясно", "불명확", "不明確" },
    asv_unknown = { "Inconnu", "Desconocido", "Desconhecido", "Неизвестно", "알 수 없음", "未知" },
    asf_all = { "Toutes", "Todas", "Todos", "Все", "전체", "全部" },
    asf_active = { "Actives", "Activas", "Ativos", "Активные", "진행 중", "進行中" },
    asf_sold = { "Vendues", "Vendidas", "Vendidos", "Проданные", "판매됨", "已售出" },
    abt_payout = { "%s avant paiement", "%s hasta el pago", "%s até o pagamento", "%s до выплаты", "지급까지 %s", "距入帳 %s" },
    abt_payoutDue = { "paiement dû", "pago pendiente", "pagamento devido", "выплата ожидается", "지급 예정", "待入帳" },
    -- key figures
    akp_active = { "Enchères actives", "Subastas activas", "Leilões ativos", "Активные лоты", "진행 중인 경매", "進行中的拍賣" },
    akp_capital = { "Capital immobilisé", "Capital inmovilizado", "Capital imobilizado", "Замороженный капитал", "묶인 자본", "凍結資本" },
    akp_net = { "Valeur nette de vente", "Valor neto de venta", "Valor líquido de venda", "Чистая стоимость продажи", "순 판매 가치", "淨銷售價值" },
    akp_pending = { "Produits en attente", "Ingresos pendientes", "Receitas pendentes", "Ожидаемая выручка", "대기 중 수익", "待收款項" },
    akp_profit = { "Bénéfice potentiel", "Beneficio posible", "Lucro possível", "Возможная прибыль", "예상 이익", "可能利潤" },
    akp_soon = { "Expire bientôt", "Caduca pronto", "Expira em breve", "Скоро истекают", "곧 만료", "即將到期" },
    akh_items = { "%d pièces", "%d uds.", "%d un.", "%d шт.", "%d개", "%d 件" },
    akh_valued = { "%d/%d évaluées", "%d/%d valoradas", "%d/%d avaliados", "%d/%d оценено", "%d/%d 평가됨", "已估價 %d/%d" },
    akh_sales = { "%d ventes", "%d ventas", "%d vendas", "продаж: %d", "판매 %d건", "%d 筆銷售" },
    akh_unconfirmed = { "%d incertaines", "%d inciertas", "%d incertos", "неясно: %d", "불명확 %d건", "%d 筆不明" },
    akh_soon = { "sous 2 h", "en 2 h", "em 2 h", "в течение 2 ч", "2시간 이내", "2 小時內" },
    akt_basis = {
        "Base : achats et fabrications enregistrés ; sinon, estimation d'après les prix actuels.",
        "Base: compras y fabricaciones registradas; si no, una estimación según los precios actuales.",
        "Base: compras e produções registradas; caso contrário, estimativa pelos preços atuais.",
        "Основа: записанные покупки и изготовление; иначе оценка по текущим ценам.",
        "기준: 기록된 구매와 제작, 없으면 현재 가격으로 추정합니다.",
        "依據：已記錄的購買與製作；否則以目前價格估算。" },
    akt_quality = { "Qualité des données : %s", "Calidad de los datos: %s", "Qualidade dos dados: %s", "Качество данных: %s", "데이터 품질: %s", "資料品質：%s" },
    akt_pending = {
        "Enchères vendues dont l'argent n'est pas encore dans votre or : valeur de vente moins les frais estimés, dépôt non compris.",
        "Subastas vendidas cuyo dinero aún no está en tu oro: valor de venta menos la comisión estimada, sin el depósito.",
        "Leilões vendidos cujo dinheiro ainda não está no seu ouro: valor de venda menos a taxa estimada, sem o depósito.",
        "Проданные лоты, деньги за которые ещё не поступили: стоимость продажи за вычетом расчётной комиссии, без залога.",
        "아직 골드에 들어오지 않은 판매 경매: 판매 가치에서 예상 수수료를 뺀 값이며 보증금은 포함하지 않습니다.",
        "金錢尚未入帳的已售拍賣：售價減去估計手續費，不含保證金。" },
    akt_unclear = {
        "Pour %d enchères vendues, le sens du prix est incertain. Elles ne sont pas incluses dans le montant.",
        "En %d subastas vendidas el significado del precio no está claro. No forman parte del importe.",
        "Em %d leilões vendidos o significado do preço não está claro. Eles não fazem parte do valor.",
        "У %d проданных лотов значение цены неясно. Они не входят в сумму.",
        "판매된 경매 %d건은 가격의 의미가 불명확합니다. 이 금액에는 포함되지 않습니다.",
        "有 %d 筆已售拍賣的價格意義不明確，未計入此金額。" },
    -- filters
    aff_status = { "Statut", "Estado", "Status", "Статус", "상태", "狀態" },
    aff_category = { "Catégorie", "Categoría", "Categoria", "Категория", "분류", "類別" },
    aff_button = { "Filtre", "Filtro", "Filtro", "Фильтр", "필터", "篩選" },
    aff_count = { "Filtre (%d)", "Filtro (%d)", "Filtro (%d)", "Фильтр (%d)", "필터 (%d)", "篩選 (%d)" },
    aff_result = { "Résultat", "Resultado", "Resultado", "Результат", "결과", "結果" },
    aff_position = { "Position sur le marché", "Posición en el mercado", "Posição no mercado", "Позиция на рынке", "시장 위치", "市場位置" },
    aff_reset = { "Réinitialiser", "Restablecer", "Redefinir", "Сбросить", "초기화", "重設" },
    aff_kpiShow = { "Chiffres +", "Cifras +", "Números +", "Показатели +", "수치 +", "數值 +" },
    aff_kpiHide = { "Chiffres −", "Cifras −", "Números −", "Показатели −", "수치 −", "數值 −" },
    aff_shown = { "%d sur %d enchères", "%d de %d subastas", "%d de %d leilões", "%d из %d лотов", "경매 %d/%d건", "%d／%d 筆拍賣" },
    aff_active = { "Filtré : %s", "Filtrado: %s", "Filtrado: %s", "Фильтр: %s", "필터: %s", "已篩選：%s" },
    -- detail window
    abd_payoutIn = { "Paiement", "Pago", "Pagamento", "Выплата", "지급", "入帳" },
    abd_rawNote = {
        "Sens du prix non confirmé. Valeur brute du client : %s",
        "Significado del precio sin confirmar. Valor bruto del cliente: %s",
        "Significado do preço não confirmado. Valor bruto do cliente: %s",
        "Значение цены не подтверждено. Исходное значение клиента: %s",
        "가격의 의미가 확인되지 않았습니다. 클라이언트 원본 값: %s",
        "價格意義未確認。用戶端原始值：%s" },
    abd_rawPrice = { "Valeur brute (sens incertain)", "Valor bruto (significado incierto)", "Valor bruto (significado incerto)", "Исходное значение (смысл неясен)", "원본 값 (의미 불명확)", "原始值（意義不明）" },
    abd_traceMarket = { "Prix du jour par pièce", "Precio de hoy por unidad", "Preço de hoje por unidade", "Сегодняшняя цена за штуку", "오늘의 개당 가격", "今日單價" },
    abd_traceAge = { "Âge des prix", "Antigüedad de los precios", "Idade dos preços", "Возраст цен", "가격 갱신 시점", "價格時效" },
    abd_traceLimits = { "Recharge et compétence", "Reutilización y habilidad", "Recarga e habilidade", "Перезарядка и навык", "재사용 대기시간과 숙련도", "冷卻與技能" },
    abd_traceIgnored = { "non pris en compte", "no considerado", "não considerado", "не учтено", "고려하지 않음", "未納入" },
    abd_traceBought = { "Achat enregistré", "Compra registrada", "Compra registrada", "Записанная покупка", "기록된 구매", "已記錄的購買" },
    abd_traceNone = { "aucun", "ninguno", "nenhum", "нет", "없음", "無" },
    -- FinanceLocales.lua: status bar
    finStatusAhAge = { "Enchères personnelles : il y a %s", "Subastas propias: hace %s", "Leilões próprios: há %s", "Свои лоты: %s назад", "내 경매: %s 전", "自己的拍賣：%s前" },
    finStatusOlder = { " (%d plus anciennes)", " (%d más antiguas)", " (%d mais antigas)", " (старше: %d)", " (오래된 %d건)", "（%d 筆較舊）" },
    finStatusOwnChar = { "%s : il y a %s", "%s: hace %s", "%s: há %s", "%s: %s назад", "%s: %s 전", "%s：%s前" },
    finStatusMarket = { "Prix du marché : il y a %s", "Precios de mercado: hace %s", "Preços de mercado: há %s", "Рыночные цены: %s назад", "시장 가격: %s 전", "市場價格：%s前" },
    finStatusNoMarket = { "Pas encore de scan complet", "Aún no hay un escaneo completo", "Ainda sem varredura completa", "Полного сканирования ещё не было", "전체 스캔 기록 없음", "尚無完整掃描" },
    finMarketData = { "Prix du marché", "Precios de mercado", "Preços de mercado", "Рыночные цены", "시장 가격", "市場價格" },
    finStatusMarketHint = {
        "Heure de votre dernier scan complet. Des prix de marché anciens limitent la position sur le marché et les coûts estimés, pas votre liste d'enchères.",
        "Hora de tu último escaneo completo. Los precios de mercado antiguos limitan la posición en el mercado y los costes estimados, no tu lista de subastas.",
        "Momento da sua última varredura completa. Preços de mercado antigos limitam a posição no mercado e os custos estimados, não a sua lista de leilões.",
        "Время вашего последнего полного сканирования. Устаревшие рыночные цены ограничивают позицию на рынке и расчётные расходы, но не ваш список лотов.",
        "마지막 전체 스캔 시각입니다. 오래된 시장 가격은 시장 위치와 예상 비용에 영향을 주며, 내 경매 목록에는 영향이 없습니다.",
        "你上次完整掃描的時間。過舊的市場價格會限制市場位置與估計成本，不影響你自己的拍賣清單。" },
    finStatusLevels = {
        "Niveaux de prix les plus récents d'un objet : il y a %s", "Niveles de precio más recientes de un objeto: hace %s",
        "Níveis de preço mais recentes de um item: há %s", "Самые свежие уровни цен предмета: %s назад",
        "한 아이템의 가장 최근 가격 단계: %s 전", "某物品最新的價格階層：%s前" },
    finStatusMail = { "Courrier : il y a %s", "Correo: hace %s", "Correio: há %s", "Почта: %s назад", "우편함: %s 전", "信箱：%s前" },
    finStatusNoMail = { "Courrier jamais lu", "Correo nunca leído", "Correio nunca lido", "Почта ни разу не читалась", "우편함을 읽은 적 없음", "從未讀取信箱" },
    finMailData = { "Courrier", "Correo", "Correio", "Почта", "우편함", "信箱" },
    -- DeliveryLocales.lua
    dlMail = { "Dans la boîte aux lettres (confirmé) : %d", "En el buzón (confirmado): %d", "Na caixa de correio (confirmado): %d", "В почтовом ящике (подтверждено): %d", "우편함에 있음 (확인됨): %d", "信箱中（已確認）：%d" },
    dlStale = {
        "%d ont été notés plus tôt comme en route. La livraison n'a pas pu être confirmée ; elle n'est donc pas déduite de ce que vous devez acheter.",
        "%d se anotaron antes como en camino. La entrega no pudo confirmarse, por lo que no se resta de lo que debes comprar.",
        "%d foram anotados antes como a caminho. A entrega não pôde ser confirmada, por isso não é subtraída do que você precisa comprar.",
        "%d шт. ранее были записаны как «в пути». Доставку подтвердить не удалось, поэтому она не вычитается из того, что нужно купить.",
        "%d개가 이전에 배송 중으로 기록되었습니다. 배송을 확인할 수 없어 구매 필요량에서 빼지 않습니다.",
        "先前有 %d 件被記為運送中。無法確認送達，因此不會從採購需求中扣除。" },
    dlStaleShort = { "%d non confirmés (non déduits)", "%d sin confirmar (no se restan)", "%d não confirmados (não subtraídos)", "%d не подтверждено (не вычитается)", "%d개 미확인 (차감 안 함)", "%d 件未確認（不扣除）" },
    dlMenuTitle = { "Livraison attendue", "Entrega esperada", "Entrega esperada", "Ожидаемая поставка", "예상 배송", "預期運送" },
    dlMenuShow = { "Afficher l'état de livraison", "Mostrar el estado de la entrega", "Mostrar o status da entrega", "Показать статус поставки", "배송 상태 보기", "顯示運送狀態" },
    dlMenuReset = { "Réinitialiser la livraison attendue", "Restablecer la entrega esperada", "Redefinir a entrega esperada", "Сбросить ожидаемую поставку", "예상 배송 초기화", "重設預期運送" },
    dlStatus = {
        "%s : %d dans la boîte aux lettres (confirmé), %d attendus, %d non confirmés (non déduits)",
        "%s: %d en el buzón (confirmado), %d esperados, %d sin confirmar (no se restan)",
        "%s: %d na caixa de correio (confirmado), %d esperados, %d não confirmados (não subtraídos)",
        "%s: %d в почтовом ящике (подтверждено), %d ожидается, %d не подтверждено (не вычитается)",
        "%s: 우편함 %d (확인됨), 예상 %d, 미확인 %d (차감 안 함)",
        "%s：信箱 %d（已確認），預期 %d，未確認 %d（不扣除）" },
    dlNone = { "%s : aucune livraison enregistrée.", "%s: no hay ninguna entrega registrada.", "%s: nenhuma entrega registrada.", "%s: поставок не записано.", "%s: 기록된 배송이 없습니다.", "%s：沒有記錄任何運送。" },
    dlResetDone = {
        "%d matériaux (%d pièces) de livraison attendue ont été oubliés. Sacs, banque, écritures et coûts sont inchangés.",
        "Se olvidaron %d materiales (%d unidades) de entrega esperada. Bolsas, banco, asientos y costes no cambian.",
        "%d materiais (%d unidades) de entrega esperada foram esquecidos. Bolsas, banco, lançamentos e custos não mudam.",
        "Забыто ожидаемых поставок: %d материалов (%d шт.). Сумки, банк, проводки и расходы не изменены.",
        "예상 배송 재료 %d종(%d개)을 지웠습니다. 가방, 은행, 장부, 비용은 그대로입니다.",
        "已清除 %d 種材料（%d 件）的預期運送。背包、銀行、帳目與成本不變。" },
    dlResetNothing = { "Aucune livraison attendue n'était enregistrée.", "No había entregas esperadas registradas.", "Não havia entregas esperadas registradas.", "Ожидаемых поставок не было записано.", "기록된 예상 배송이 없었습니다.", "沒有記錄任何預期運送。" },
    dlCleanDone = {
        "%d livraisons périmées (%d pièces) nettoyées. Elles n'étaient déjà plus déduites de votre besoin.",
        "Se limpiaron %d entregas obsoletas (%d unidades). Ya no se restaban de tu necesidad.",
        "%d entregas desatualizadas (%d unidades) foram limpas. Elas já não eram subtraídas da sua necessidade.",
        "Очищено устаревших поставок: %d (%d шт.). Они уже не вычитались из вашей потребности.",
        "오래된 배송 %d건(%d개)을 정리했습니다. 이미 필요량에서 차감되지 않던 항목입니다.",
        "已清理 %d 筆過期運送（%d 件）。它們早已不再從需求中扣除。" },
    dlButtonClean = { "Nettoyer les périmées", "Limpiar obsoletas", "Limpar desatualizadas", "Очистить устаревшие", "오래된 항목 정리", "清理過期項目" },
    dlButtonReset = { "Tout réinitialiser", "Restablecer todo", "Redefinir tudo", "Сбросить все", "모두 초기화", "全部重設" },
    dlTipClean = {
        "Supprime uniquement les notes sur les livraisons qui n'ont plus pu être confirmées. Objets, écritures et coûts ne sont pas touchés.",
        "Elimina solo las notas de entregas que ya no se pudieron confirmar. Objetos, asientos y costes no se tocan.",
        "Remove apenas as anotações de entregas que não puderam mais ser confirmadas. Itens, lançamentos e custos não são alterados.",
        "Удаляет только записи о поставках, которые больше нельзя подтвердить. Предметы, проводки и расходы не затрагиваются.",
        "더 이상 확인할 수 없는 배송 메모만 지웁니다. 아이템, 장부, 비용은 건드리지 않습니다.",
        "只會移除已無法確認之運送的記錄。物品、帳目與成本不受影響。" },
    dlTipReset = {
        "Oublie toutes les livraisons de matériaux attendues de ce personnage ; la liste d'achats ne compte alors que ce qui est dans vos sacs. Objets, écritures et coûts d'achat ne sont pas touchés.",
        "Olvida todas las entregas de materiales esperadas de este personaje; la lista de compras solo cuenta lo que hay en tus bolsas. Objetos, asientos y costes de compra no se tocan.",
        "Esquece todas as entregas de materiais esperadas deste personagem; a lista de compras passa a contar só o que está nas suas bolsas. Itens, lançamentos e custos de compra não são alterados.",
        "Забывает все ожидаемые поставки материалов этого персонажа; список покупок учитывает только то, что лежит в сумках. Предметы, проводки и расходы на покупки не затрагиваются.",
        "이 캐릭터의 예상 재료 배송을 모두 지워, 구매 목록이 가방에 있는 것만 계산하게 합니다. 아이템, 장부, 구매 비용은 건드리지 않습니다.",
        "清除此角色所有預期的材料運送，採購清單之後只計算背包內現有的數量。物品、帳目與購買成本不受影響。" },
}
-- luacheck: pop

addon.locales230 = texts
local strings = addon.strings or {}
for key, values in pairs(texts) do
    for index, locale in ipairs(ORDER) do
        local catalog = strings[locale]
        if catalog and values[index] then catalog[key] = values[index] end
    end
end
