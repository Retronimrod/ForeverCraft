local _, addon = ...

-- Texts of the optional ForeverData integration (0.1.146, 0.1.147).
local texts = {}
texts.enUS = {
    fdUnknown = "unknown", fdNpc = "NPC %d", fdLevel = "Requires level %d", fdFactionUnknown = "Faction unknown",
    fdState_current = "Observed in the current build", fdState_confirmed = "Observation of an older build, accepted",
    fdState_unverified = "Compatibility with this build unconfirmed", fdState_stale = "Historical observation, not confirmed",
    fdPriceEstimate = "%s (estimated base price)", fdPriceHistorical = "Last observed %s, not confirmed",
    fdPriceStanding = "%s at reputation %s – your price may differ",
    fdPriceDiscount = "Only seen with the discount talent: %s", fdPriceCurrency = "Costs: %s",
    fdPriceUnknown = "No price observed", fdStack = "%d per purchase", fdLimited = "Limited stock, availability not guaranteed",
    fdData = "ForeverData: %s", fdConflict = "Contradicting data – not used for levelling routes",
    fdMissing = "not installed or disabled", fdUnsupported = "unsupported API version",
    fdAvailable = "data %s, API %d, profile %s", fdFields = "Sources: requirement %s, materials %s, output %s",
    fdFrom_client = "game", fdFrom_library = "LibProfessionDB", fdFrom_snapshot = "ForeverCraft",
    fdFrom_foreverdata = "ForeverData", fdFrom_historical = "ForeverData (historical)",
    gdReason_dataConflict = "contradicting data: %d", gdReason_otherFaction = "trainer of the other faction only: %d",
    gdWarn_trainerPriceEstimated = "Estimated base prices included (recipes or ranks: %d).",
    gdWarn_vendorDatabase = "Observed vendor prices (items: %d).",
    gdWarn_vendorHistorical = "Historical vendor prices, availability unconfirmed (items: %d).",
    gdTrainerCost = "Rank training: %s",
    gdCondEstimate = "estimated learning cost %s, not confirmed",
    gdCondSameCrafts = "same number of crafts, worth it if learning costs less than %s",
    gdRankEstimated = "Rank training (estimated): %s", fdFrom_clientSaved = "game (saved)",
}
texts.deDE = {
    fdUnknown = "unbekannt", fdNpc = "NPC %d", fdLevel = "Benötigt Stufe %d", fdFactionUnknown = "Fraktion unbekannt",
    fdState_current = "Im aktuellen Build beobachtet", fdState_confirmed = "Beobachtung eines älteren Builds, anerkannt",
    fdState_unverified = "Verträglichkeit mit diesem Build unbestätigt", fdState_stale = "Historische Beobachtung, unbestätigt",
    fdPriceEstimate = "%s (geschätzter Grundpreis)", fdPriceHistorical = "Zuletzt beobachtet %s, unbestätigt",
    fdPriceStanding = "%s bei Ruf %s – dein Preis kann abweichen",
    fdPriceDiscount = "Nur mit Rabatt-Talent beobachtet: %s", fdPriceCurrency = "Kosten: %s",
    fdPriceUnknown = "Kein Preis beobachtet", fdStack = "%d je Kauf", fdLimited = "Begrenzter Vorrat, Verfügbarkeit nicht garantiert",
    fdData = "ForeverData: %s", fdConflict = "Widersprüchliche Daten – nicht in Levelrouten verwendet",
    fdMissing = "nicht installiert oder deaktiviert", fdUnsupported = "nicht unterstützte API-Version",
    fdAvailable = "Daten %s, API %d, Profil %s", fdFields = "Quellen: Voraussetzung %s, Materialien %s, Ausgabe %s",
    fdFrom_client = "Spiel", fdFrom_library = "LibProfessionDB", fdFrom_snapshot = "ForeverCraft",
    fdFrom_foreverdata = "ForeverData", fdFrom_historical = "ForeverData (historisch)",
    gdReason_dataConflict = "widersprüchliche Daten: %d", gdReason_otherFaction = "nur Lehrer der anderen Fraktion: %d",
    gdWarn_trainerPriceEstimated = "Geschätzte Grundpreise enthalten (Rezepte oder Ränge: %d).",
    gdWarn_vendorDatabase = "Beobachtete Händlerpreise (Gegenstände: %d).",
    gdWarn_vendorHistorical = "Historische Händlerpreise, Verfügbarkeit unbestätigt (Gegenstände: %d).",
    gdTrainerCost = "Rangausbildung: %s",
    gdCondEstimate = "geschätzte Lernkosten %s, unbestätigt",
    gdCondSameCrafts = "gleich viele Herstellungen, lohnt bei Lernkosten unter %s",
    gdRankEstimated = "Rangausbildung (geschätzt): %s", fdFrom_clientSaved = "Spiel (gemerkt)",
}
texts.frFR = {
    fdUnknown = "inconnu", fdNpc = "PNJ %d", fdLevel = "Niveau %d requis", fdFactionUnknown = "Faction inconnue",
    fdState_current = "Observé dans la version actuelle", fdState_confirmed = "Observation d’une version antérieure, acceptée",
    fdState_unverified = "Compatibilité avec cette version non confirmée", fdState_stale = "Observation ancienne, non confirmée",
    fdPriceEstimate = "%s (prix de base estimé)", fdPriceHistorical = "Dernier prix observé %s, non confirmé",
    fdPriceStanding = "%s avec la réputation %s – votre prix peut différer",
    fdPriceDiscount = "Vu seulement avec le talent de remise : %s", fdPriceCurrency = "Coût : %s",
    fdPriceUnknown = "Aucun prix observé", fdStack = "%d par achat", fdLimited = "Stock limité, disponibilité non garantie",
    fdData = "ForeverData : %s", fdConflict = "Données contradictoires – non utilisées pour les parcours",
    fdMissing = "non installé ou désactivé", fdUnsupported = "version d’API non prise en charge",
    fdAvailable = "données %s, API %d, profil %s", fdFields = "Sources : prérequis %s, composants %s, production %s",
    fdFrom_client = "jeu", fdFrom_library = "LibProfessionDB", fdFrom_snapshot = "ForeverCraft",
    fdFrom_foreverdata = "ForeverData", fdFrom_historical = "ForeverData (ancien)",
    gdReason_dataConflict = "données contradictoires : %d", gdReason_otherFaction = "maître de l’autre faction uniquement : %d",
    gdWarn_trainerPriceEstimated = "Prix de base estimés inclus (recettes ou rangs : %d).",
    gdWarn_vendorDatabase = "Prix marchands observés (objets : %d).",
    gdWarn_vendorHistorical = "Anciens prix marchands, disponibilité non confirmée (objets : %d).",
    gdTrainerCost = "Formation de rang : %s",
    gdCondEstimate = "coût d’apprentissage estimé %s, non confirmé",
    gdCondSameCrafts = "autant de fabrications, rentable si l’apprentissage coûte moins de %s",
    gdRankEstimated = "Formation de rang (estimée) : %s", fdFrom_clientSaved = "jeu (mémorisé)",
}
texts.esES = {
    fdUnknown = "desconocido", fdNpc = "PNJ %d", fdLevel = "Requiere nivel %d", fdFactionUnknown = "Facción desconocida",
    fdState_current = "Observado en la versión actual", fdState_confirmed = "Observación de una versión anterior, aceptada",
    fdState_unverified = "Compatibilidad con esta versión sin confirmar", fdState_stale = "Observación antigua, sin confirmar",
    fdPriceEstimate = "%s (precio base estimado)", fdPriceHistorical = "Último precio observado %s, sin confirmar",
    fdPriceStanding = "%s con reputación %s: tu precio puede variar",
    fdPriceDiscount = "Visto solo con el talento de descuento: %s", fdPriceCurrency = "Coste: %s",
    fdPriceUnknown = "Sin precio observado", fdStack = "%d por compra", fdLimited = "Existencias limitadas, disponibilidad no garantizada",
    fdData = "ForeverData: %s", fdConflict = "Datos contradictorios: no se usan en las rutas",
    fdMissing = "no instalado o desactivado", fdUnsupported = "versión de API no compatible",
    fdAvailable = "datos %s, API %d, perfil %s", fdFields = "Fuentes: requisito %s, materiales %s, producción %s",
    fdFrom_client = "juego", fdFrom_library = "LibProfessionDB", fdFrom_snapshot = "ForeverCraft",
    fdFrom_foreverdata = "ForeverData", fdFrom_historical = "ForeverData (antiguo)",
    gdReason_dataConflict = "datos contradictorios: %d", gdReason_otherFaction = "solo instructor de la otra facción: %d",
    gdWarn_trainerPriceEstimated = "Incluye precios base estimados (recetas o rangos: %d).",
    gdWarn_vendorDatabase = "Precios de vendedor observados (objetos: %d).",
    gdWarn_vendorHistorical = "Precios de vendedor antiguos, disponibilidad sin confirmar (objetos: %d).",
    gdTrainerCost = "Formación de rango: %s",
    gdCondEstimate = "coste de aprendizaje estimado %s, sin confirmar",
    gdCondSameCrafts = "mismas fabricaciones, merece la pena si aprender cuesta menos de %s",
    gdRankEstimated = "Formación de rango (estimada): %s", fdFrom_clientSaved = "juego (guardado)",
}
texts.ptBR = {
    fdUnknown = "desconhecido", fdNpc = "PNJ %d", fdLevel = "Requer nível %d", fdFactionUnknown = "Facção desconhecida",
    fdState_current = "Observado na versão atual", fdState_confirmed = "Observação de versão anterior, aceita",
    fdState_unverified = "Compatibilidade com esta versão não confirmada", fdState_stale = "Observação antiga, não confirmada",
    fdPriceEstimate = "%s (preço base estimado)", fdPriceHistorical = "Último preço observado %s, não confirmado",
    fdPriceStanding = "%s com reputação %s – seu preço pode variar",
    fdPriceDiscount = "Visto apenas com o talento de desconto: %s", fdPriceCurrency = "Custo: %s",
    fdPriceUnknown = "Nenhum preço observado", fdStack = "%d por compra", fdLimited = "Estoque limitado, disponibilidade não garantida",
    fdData = "ForeverData: %s", fdConflict = "Dados contraditórios – não usados nas rotas",
    fdMissing = "não instalado ou desativado", fdUnsupported = "versão de API não suportada",
    fdAvailable = "dados %s, API %d, perfil %s", fdFields = "Fontes: requisito %s, materiais %s, produção %s",
    fdFrom_client = "jogo", fdFrom_library = "LibProfessionDB", fdFrom_snapshot = "ForeverCraft",
    fdFrom_foreverdata = "ForeverData", fdFrom_historical = "ForeverData (antigo)",
    gdReason_dataConflict = "dados contraditórios: %d", gdReason_otherFaction = "apenas instrutor da outra facção: %d",
    gdWarn_trainerPriceEstimated = "Inclui preços base estimados (receitas ou graduações: %d).",
    gdWarn_vendorDatabase = "Preços de vendedor observados (itens: %d).",
    gdWarn_vendorHistorical = "Preços de vendedor antigos, disponibilidade não confirmada (itens: %d).",
    gdTrainerCost = "Treino de graduação: %s",
    gdCondEstimate = "custo de aprendizado estimado %s, não confirmado",
    gdCondSameCrafts = "mesmo número de criações, vale se aprender custar menos de %s",
    gdRankEstimated = "Treino de graduação (estimado): %s", fdFrom_clientSaved = "jogo (salvo)",
}
texts.ruRU = {
    fdUnknown = "неизвестно", fdNpc = "НИП %d", fdLevel = "Требуется уровень %d", fdFactionUnknown = "Фракция неизвестна",
    fdState_current = "Замечено в текущей версии", fdState_confirmed = "Наблюдение прежней версии, принято",
    fdState_unverified = "Совместимость с этой версией не подтверждена", fdState_stale = "Старое наблюдение, не подтверждено",
    fdPriceEstimate = "%s (оценка базовой цены)", fdPriceHistorical = "Последняя замеченная цена %s, не подтверждена",
    fdPriceStanding = "%s при репутации %s – ваша цена может отличаться",
    fdPriceDiscount = "Замечено только с талантом скидки: %s", fdPriceCurrency = "Стоимость: %s",
    fdPriceUnknown = "Цена не замечена", fdStack = "%d за покупку", fdLimited = "Запас ограничен, наличие не гарантировано",
    fdData = "ForeverData: %s", fdConflict = "Противоречивые данные – не используются в маршрутах",
    fdMissing = "не установлен или отключён", fdUnsupported = "неподдерживаемая версия API",
    fdAvailable = "данные %s, API %d, профиль %s", fdFields = "Источники: требование %s, материалы %s, выход %s",
    fdFrom_client = "игра", fdFrom_library = "LibProfessionDB", fdFrom_snapshot = "ForeverCraft",
    fdFrom_foreverdata = "ForeverData", fdFrom_historical = "ForeverData (старые)",
    gdReason_dataConflict = "противоречивые данные: %d", gdReason_otherFaction = "только учитель другой фракции: %d",
    gdWarn_trainerPriceEstimated = "Учтены оценки базовых цен (рецепты или ранги: %d).",
    gdWarn_vendorDatabase = "Наблюдаемые цены торговцев (предметов: %d).",
    gdWarn_vendorHistorical = "Старые цены торговцев, наличие не подтверждено (предметов: %d).",
    gdTrainerCost = "Обучение рангу: %s",
    gdCondEstimate = "оценка стоимости обучения %s, не подтверждена",
    gdCondSameCrafts = "столько же изготовлений, выгодно при стоимости обучения меньше %s",
    gdRankEstimated = "Обучение рангу (оценка): %s", fdFrom_clientSaved = "игра (сохранено)",
}
texts.koKR = {
    fdUnknown = "알 수 없음", fdNpc = "NPC %d", fdLevel = "필요 레벨 %d", fdFactionUnknown = "진영 알 수 없음",
    fdState_current = "현재 빌드에서 확인됨", fdState_confirmed = "이전 빌드의 관찰, 인정됨",
    fdState_unverified = "이 빌드와의 호환성 미확인", fdState_stale = "과거 관찰, 미확인",
    fdPriceEstimate = "%s (추정 기본가)", fdPriceHistorical = "마지막 관찰 가격 %s, 미확인",
    fdPriceStanding = "%s (평판 %s) – 실제 가격은 다를 수 있음",
    fdPriceDiscount = "할인 특성으로만 관찰됨: %s", fdPriceCurrency = "비용: %s",
    fdPriceUnknown = "관찰된 가격 없음", fdStack = "구매당 %d개", fdLimited = "한정 재고, 구매 가능 여부 보장 안 됨",
    fdData = "ForeverData: %s", fdConflict = "모순된 데이터 – 숙련 경로에 사용하지 않음",
    fdMissing = "설치되지 않았거나 비활성화됨", fdUnsupported = "지원하지 않는 API 버전",
    fdAvailable = "데이터 %s, API %d, 프로필 %s", fdFields = "출처: 요구 조건 %s, 재료 %s, 결과물 %s",
    fdFrom_client = "게임", fdFrom_library = "LibProfessionDB", fdFrom_snapshot = "ForeverCraft",
    fdFrom_foreverdata = "ForeverData", fdFrom_historical = "ForeverData (과거)",
    gdReason_dataConflict = "모순된 데이터: %d", gdReason_otherFaction = "상대 진영 교사만 있음: %d",
    gdWarn_trainerPriceEstimated = "추정 기본가가 포함됨 (제조법 또는 등급: %d).",
    gdWarn_vendorDatabase = "관찰된 상인 가격 (아이템: %d).",
    gdWarn_vendorHistorical = "과거 상인 가격, 구매 가능 여부 미확인 (아이템: %d).",
    gdTrainerCost = "등급 수련 비용: %s",
    gdCondEstimate = "추정 습득 비용 %s, 미확인",
    gdCondSameCrafts = "제작 횟수 동일, 습득 비용이 %s 미만이면 유리",
    gdRankEstimated = "등급 수련 (추정): %s", fdFrom_clientSaved = "게임 (저장됨)",
}
texts.zhTW = {
    fdUnknown = "未知", fdNpc = "NPC %d", fdLevel = "需要等級 %d", fdFactionUnknown = "陣營未知",
    fdState_current = "目前版本中觀察到", fdState_confirmed = "舊版本的觀察，已接受",
    fdState_unverified = "與此版本的相容性未確認", fdState_stale = "歷史觀察，未確認",
    fdPriceEstimate = "%s（估計基本價格）", fdPriceHistorical = "最後觀察到 %s，未確認",
    fdPriceStanding = "%s（聲望 %s）– 你的價格可能不同",
    fdPriceDiscount = "僅在折扣天賦下觀察到：%s", fdPriceCurrency = "費用：%s",
    fdPriceUnknown = "未觀察到價格", fdStack = "每次購買 %d 個", fdLimited = "限量庫存，不保證可購買",
    fdData = "ForeverData：%s", fdConflict = "資料互相矛盾 – 不用於升級路線",
    fdMissing = "未安裝或已停用", fdUnsupported = "不支援的 API 版本",
    fdAvailable = "資料 %s，API %d，設定檔 %s", fdFields = "來源：需求 %s，材料 %s，產量 %s",
    fdFrom_client = "遊戲", fdFrom_library = "LibProfessionDB", fdFrom_snapshot = "ForeverCraft",
    fdFrom_foreverdata = "ForeverData", fdFrom_historical = "ForeverData（歷史）",
    gdReason_dataConflict = "資料矛盾：%d", gdReason_otherFaction = "僅有敵對陣營訓練師：%d",
    gdWarn_trainerPriceEstimated = "包含估計的基本價格（配方或階級：%d）。",
    gdWarn_vendorDatabase = "觀察到的商人價格（物品：%d）。",
    gdWarn_vendorHistorical = "歷史商人價格，可購買性未確認（物品：%d）。",
    gdTrainerCost = "階級訓練費用：%s",
    gdCondEstimate = "估計學習費用 %s，未確認",
    gdCondSameCrafts = "製作次數相同，學習費用低於 %s 時划算",
    gdRankEstimated = "階級訓練（估計）：%s", fdFrom_clientSaved = "遊戲（已儲存）",
}
texts.itIT = {
    fdUnknown = "sconosciuto", fdNpc = "PNG %d", fdLevel = "Richiede livello %d", fdFactionUnknown = "Fazione sconosciuta",
    fdState_current = "Osservato nella versione attuale", fdState_confirmed = "Osservazione di una versione precedente, accettata",
    fdState_unverified = "Compatibilità con questa versione non confermata", fdState_stale = "Osservazione storica, non confermata",
    fdPriceEstimate = "%s (prezzo base stimato)", fdPriceHistorical = "Ultimo prezzo osservato %s, non confermato",
    fdPriceStanding = "%s con reputazione %s – il tuo prezzo può variare",
    fdPriceDiscount = "Visto solo con il talento sconto: %s", fdPriceCurrency = "Costo: %s",
    fdPriceUnknown = "Nessun prezzo osservato", fdStack = "%d per acquisto", fdLimited = "Scorte limitate, disponibilità non garantita",
    fdData = "ForeverData: %s", fdConflict = "Dati contraddittori – non usati nei percorsi",
    fdMissing = "non installato o disattivato", fdUnsupported = "versione API non supportata",
    fdAvailable = "dati %s, API %d, profilo %s", fdFields = "Fonti: requisito %s, materiali %s, produzione %s",
    fdFrom_client = "gioco", fdFrom_library = "LibProfessionDB", fdFrom_snapshot = "ForeverCraft",
    fdFrom_foreverdata = "ForeverData", fdFrom_historical = "ForeverData (storico)",
    gdReason_dataConflict = "dati contraddittori: %d", gdReason_otherFaction = "solo istruttore dell’altra fazione: %d",
    gdWarn_trainerPriceEstimated = "Prezzi base stimati inclusi (ricette o gradi: %d).",
    gdWarn_vendorDatabase = "Prezzi dei mercanti osservati (oggetti: %d).",
    gdWarn_vendorHistorical = "Prezzi storici dei mercanti, disponibilità non confermata (oggetti: %d).",
    gdTrainerCost = "Addestramento di grado: %s",
    gdCondEstimate = "costo di apprendimento stimato %s, non confermato",
    gdCondSameCrafts = "stesse creazioni, conviene se l’apprendimento costa meno di %s",
    gdRankEstimated = "Addestramento di grado (stimato): %s", fdFrom_clientSaved = "gioco (salvato)",
}
texts.zhCN = {
    fdUnknown = "未知", fdNpc = "NPC %d", fdLevel = "需要等级 %d", fdFactionUnknown = "阵营未知",
    fdState_current = "当前版本中观察到", fdState_confirmed = "旧版本的观察，已认可",
    fdState_unverified = "与此版本的兼容性未确认", fdState_stale = "历史观察，未确认",
    fdPriceEstimate = "%s（估计基础价格）", fdPriceHistorical = "最后观察到 %s，未确认",
    fdPriceStanding = "%s（声望 %s）– 你的价格可能不同",
    fdPriceDiscount = "仅在折扣天赋下观察到：%s", fdPriceCurrency = "费用：%s",
    fdPriceUnknown = "未观察到价格", fdStack = "每次购买 %d 个", fdLimited = "限量库存，不保证可购买",
    fdData = "ForeverData：%s", fdConflict = "数据互相矛盾 – 不用于升级路线",
    fdMissing = "未安装或已禁用", fdUnsupported = "不支持的 API 版本",
    fdAvailable = "数据 %s，API %d，配置 %s", fdFields = "来源：需求 %s，材料 %s，产量 %s",
    fdFrom_client = "游戏", fdFrom_library = "LibProfessionDB", fdFrom_snapshot = "ForeverCraft",
    fdFrom_foreverdata = "ForeverData", fdFrom_historical = "ForeverData（历史）",
    gdReason_dataConflict = "数据矛盾：%d", gdReason_otherFaction = "仅有敌对阵营训练师：%d",
    gdWarn_trainerPriceEstimated = "包含估计的基础价格（配方或等级：%d）。",
    gdWarn_vendorDatabase = "观察到的商人价格（物品：%d）。",
    gdWarn_vendorHistorical = "历史商人价格，可购买性未确认（物品：%d）。",
    gdTrainerCost = "等级训练费用：%s",
    gdCondEstimate = "估计学习费用 %s，未确认",
    gdCondSameCrafts = "制作次数相同，学习费用低于 %s 时划算",
    gdRankEstimated = "等级训练（估计）：%s", fdFrom_clientSaved = "游戏（已保存）",
}
-- Quests, loot and data notes (0.1.149, ForeverData 0.9).
for key, value in pairs({
    fdQuest = "Quest %d", fdQuestLevel = "quest level %d", fdQuestChoice = "One of several rewards",
    fdMobLevel = "level %s", fdObject = "Object %d", fdFishing = "Fishing: %s", fdFromItem = "Inside: %s",
    fdDropChance = "observed chance %.1f%% (%d of %d)",
    fdDropCounts = "seen %d times in %d lootings – chance unknown",
    fdDropNote = "Observed drop chances, no guarantee",
    fdMaterialsDiffer = "Sources name different materials for this recipe"
}) do texts.enUS[key] = value end
for key, value in pairs({
    fdQuest = "Quest %d", fdQuestLevel = "Queststufe %d", fdQuestChoice = "Eine von mehreren Belohnungen",
    fdMobLevel = "Stufe %s", fdObject = "Objekt %d", fdFishing = "Angeln: %s", fdFromItem = "Enthalten in: %s",
    fdDropChance = "beobachtete Chance %.1f%% (%d von %d)",
    fdDropCounts = "%d-mal bei %d Plünderungen gesehen – Chance unbekannt",
    fdDropNote = "Beobachtete Dropchancen, keine Garantie",
    fdMaterialsDiffer = "Quellen nennen für dieses Rezept unterschiedliche Materialien"
}) do texts.deDE[key] = value end
for key, value in pairs({
    fdQuest = "Quête %d", fdQuestLevel = "niveau de quête %d", fdQuestChoice = "Une des récompenses au choix",
    fdMobLevel = "niveau %s", fdObject = "Objet %d", fdFishing = "Pêche : %s", fdFromItem = "Contenu dans : %s",
    fdDropChance = "chance observée %.1f%% (%d sur %d)",
    fdDropCounts = "vu %d fois en %d fouilles – chance inconnue",
    fdDropNote = "Chances de butin observées, sans garantie",
    fdMaterialsDiffer = "Les sources indiquent des composants différents pour cette recette"
}) do texts.frFR[key] = value end
for key, value in pairs({
    fdQuest = "Misión %d", fdQuestLevel = "nivel de misión %d", fdQuestChoice = "Una de varias recompensas",
    fdMobLevel = "nivel %s", fdObject = "Objeto %d", fdFishing = "Pesca: %s", fdFromItem = "Dentro de: %s",
    fdDropChance = "probabilidad observada %.1f%% (%d de %d)",
    fdDropCounts = "visto %d veces en %d saqueos – probabilidad desconocida",
    fdDropNote = "Probabilidades observadas, sin garantía",
    fdMaterialsDiffer = "Las fuentes indican materiales distintos para esta receta"
}) do texts.esES[key] = value end
for key, value in pairs({
    fdQuest = "Missão %d", fdQuestLevel = "nível da missão %d", fdQuestChoice = "Uma de várias recompensas",
    fdMobLevel = "nível %s", fdObject = "Objeto %d", fdFishing = "Pesca: %s", fdFromItem = "Dentro de: %s",
    fdDropChance = "chance observada %.1f%% (%d de %d)",
    fdDropCounts = "visto %d vezes em %d saques – chance desconhecida",
    fdDropNote = "Chances observadas, sem garantia",
    fdMaterialsDiffer = "As fontes indicam materiais diferentes para esta receita"
}) do texts.ptBR[key] = value end
for key, value in pairs({
    fdQuest = "Задание %d", fdQuestLevel = "уровень задания %d", fdQuestChoice = "Одна из наград на выбор",
    fdMobLevel = "уровень %s", fdObject = "Объект %d", fdFishing = "Рыбная ловля: %s", fdFromItem = "Внутри: %s",
    fdDropChance = "наблюдаемый шанс %.1f%% (%d из %d)",
    fdDropCounts = "замечено %d раз за %d обысков – шанс неизвестен",
    fdDropNote = "Шансы по наблюдениям, без гарантии",
    fdMaterialsDiffer = "Источники называют разные материалы для этого рецепта"
}) do texts.ruRU[key] = value end
for key, value in pairs({
    fdQuest = "퀘스트 %d", fdQuestLevel = "퀘스트 레벨 %d", fdQuestChoice = "여러 보상 중 하나", fdMobLevel = "레벨 %s",
    fdObject = "오브젝트 %d", fdFishing = "낚시: %s", fdFromItem = "포함된 곳: %s", fdDropChance = "관찰된 확률 %.1f%% (%d/%d)",
    fdDropCounts = "%d회 관찰 (%d회 획득 중) – 확률 알 수 없음", fdDropNote = "관찰된 획득 확률이며 보장되지 않음",
    fdMaterialsDiffer = "출처마다 이 도안의 재료가 다릅니다"
}) do texts.koKR[key] = value end
for key, value in pairs({
    fdQuest = "任務 %d", fdQuestLevel = "任務等級 %d", fdQuestChoice = "多個獎勵之一", fdMobLevel = "等級 %s", fdObject = "物件 %d",
    fdFishing = "釣魚：%s", fdFromItem = "內含於：%s", fdDropChance = "觀察機率 %.1f%% (%d/%d)",
    fdDropCounts = "%d 次（共 %d 次拾取）– 機率未知", fdDropNote = "觀察到的掉落機率，並非保證", fdMaterialsDiffer = "各來源列出的此配方材料不同"
}) do texts.zhTW[key] = value end
for key, value in pairs({
    fdQuest = "Missione %d", fdQuestLevel = "livello missione %d", fdQuestChoice = "Una tra più ricompense",
    fdMobLevel = "livello %s", fdObject = "Oggetto %d", fdFishing = "Pesca: %s", fdFromItem = "Contenuto in: %s",
    fdDropChance = "probabilità osservata %.1f%% (%d su %d)",
    fdDropCounts = "visto %d volte in %d saccheggi – probabilità ignota",
    fdDropNote = "Probabilità osservate, senza garanzia",
    fdMaterialsDiffer = "Le fonti indicano materiali diversi per questa ricetta"
}) do texts.itIT[key] = value end
for key, value in pairs({
    fdQuest = "任务 %d", fdQuestLevel = "任务等级 %d", fdQuestChoice = "多个奖励之一", fdMobLevel = "等级 %s", fdObject = "物体 %d",
    fdFishing = "钓鱼：%s", fdFromItem = "位于：%s", fdDropChance = "观察概率 %.1f%% (%d/%d)",
    fdDropCounts = "%d 次（共 %d 次拾取）– 概率未知", fdDropNote = "观察到的掉落概率，并非保证", fdMaterialsDiffer = "各来源列出的此配方材料不同"
}) do texts.zhCN[key] = value end
-- Route to planning list and requirement notes (0.1.150).
for key, value in pairs({
    gdPlanStep = "Add this section to the planning list",
    gdPlanRoute = "Add the whole route to the planning list",
    gdPlanned = "Planning list: %d recipes, %d crafts.",
    gdPlannedUnlearned = "%d of them are not learned yet.",
    gdPlannedFailed = "%d could not be added.",
    planNeedsLearning = "Recipe not learned yet",
    gdNeedLevel = "quest from level %d",
    gdNeedUnconfirmed = "requirements unconfirmed"
}) do texts.enUS[key] = value end
for key, value in pairs({
    gdPlanStep = "Abschnitt in die Planungsliste übernehmen",
    gdPlanRoute = "Ganze Route in die Planungsliste übernehmen",
    gdPlanned = "Planungsliste: %d Rezepte, %d Herstellungen.",
    gdPlannedUnlearned = "%d davon sind noch nicht erlernt.",
    gdPlannedFailed = "%d nicht übernommen.",
    planNeedsLearning = "Rezept noch nicht erlernt",
    gdNeedLevel = "Quest ab Stufe %d",
    gdNeedUnconfirmed = "Voraussetzungen unbestätigt"
}) do texts.deDE[key] = value end
for key, value in pairs({
    gdPlanStep = "Ajouter cette étape à la liste de planification",
    gdPlanRoute = "Ajouter tout le parcours à la liste de planification",
    gdPlanned = "Liste de planification : %d recettes, %d fabrications.",
    gdPlannedUnlearned = "%d ne sont pas encore apprises.",
    gdPlannedFailed = "%d non ajoutées.",
    planNeedsLearning = "Recette pas encore apprise",
    gdNeedLevel = "quête à partir du niveau %d",
    gdNeedUnconfirmed = "prérequis non confirmés"
}) do texts.frFR[key] = value end
for key, value in pairs({
    gdPlanStep = "Añadir este tramo a la lista de planificación",
    gdPlanRoute = "Añadir toda la ruta a la lista de planificación",
    gdPlanned = "Lista de planificación: %d recetas, %d fabricaciones.",
    gdPlannedUnlearned = "%d aún no aprendidas.",
    gdPlannedFailed = "%d no añadidas.",
    planNeedsLearning = "Receta aún no aprendida",
    gdNeedLevel = "misión desde el nivel %d",
    gdNeedUnconfirmed = "requisitos sin confirmar"
}) do texts.esES[key] = value end
for key, value in pairs({
    gdPlanStep = "Adicionar este trecho à lista de planejamento",
    gdPlanRoute = "Adicionar a rota inteira à lista de planejamento",
    gdPlanned = "Lista de planejamento: %d receitas, %d criações.",
    gdPlannedUnlearned = "%d ainda não aprendidas.",
    gdPlannedFailed = "%d não adicionadas.",
    planNeedsLearning = "Receita ainda não aprendida",
    gdNeedLevel = "missão a partir do nível %d",
    gdNeedUnconfirmed = "requisitos não confirmados"
}) do texts.ptBR[key] = value end
for key, value in pairs({
    gdPlanStep = "Добавить этот участок в список планов",
    gdPlanRoute = "Добавить весь маршрут в список планов",
    gdPlanned = "Список планов: рецептов %d, изготовлений %d.",
    gdPlannedUnlearned = "Ещё не изучено: %d.",
    gdPlannedFailed = "Не добавлено: %d.",
    planNeedsLearning = "Рецепт ещё не изучен",
    gdNeedLevel = "задание с %d-го уровня",
    gdNeedUnconfirmed = "требования не подтверждены"
}) do texts.ruRU[key] = value end
for key, value in pairs({
    gdPlanStep = "이 구간을 계획 목록에 추가",
    gdPlanRoute = "전체 경로를 계획 목록에 추가",
    gdPlanned = "계획 목록: 도안 %d개, 제작 %d회.",
    gdPlannedUnlearned = "그중 %d개는 아직 배우지 않았습니다.",
    gdPlannedFailed = "%d개는 추가하지 못했습니다.",
    planNeedsLearning = "아직 배우지 않은 도안",
    gdNeedLevel = "%d레벨부터 퀘스트",
    gdNeedUnconfirmed = "요구 조건 미확인"
}) do texts.koKR[key] = value end
for key, value in pairs({
    gdPlanStep = "將此段加入計畫清單",
    gdPlanRoute = "將整條路線加入計畫清單",
    gdPlanned = "計畫清單：%d 個配方，%d 次製作。",
    gdPlannedUnlearned = "其中 %d 個尚未學會。",
    gdPlannedFailed = "%d 個未能加入。",
    planNeedsLearning = "配方尚未學會",
    gdNeedLevel = "任務需要等級 %d",
    gdNeedUnconfirmed = "條件未確認"
}) do texts.zhTW[key] = value end
for key, value in pairs({
    gdPlanStep = "Aggiungi questo tratto alla lista di pianificazione",
    gdPlanRoute = "Aggiungi l'intero percorso alla lista",
    gdPlanned = "Lista di pianificazione: %d ricette, %d creazioni.",
    gdPlannedUnlearned = "%d non ancora apprese.",
    gdPlannedFailed = "%d non aggiunte.",
    planNeedsLearning = "Ricetta non ancora appresa",
    gdNeedLevel = "missione dal livello %d",
    gdNeedUnconfirmed = "requisiti non confermati"
}) do texts.itIT[key] = value end
for key, value in pairs({
    gdPlanStep = "将此段加入计划列表",
    gdPlanRoute = "将整条路线加入计划列表",
    gdPlanned = "计划列表：%d 个配方，%d 次制作。",
    gdPlannedUnlearned = "其中 %d 个尚未学会。",
    gdPlannedFailed = "%d 个未能加入。",
    planNeedsLearning = "配方尚未学会",
    gdNeedLevel = "任务需要等级 %d",
    gdNeedUnconfirmed = "条件未确认"
}) do texts.zhCN[key] = value end
-- 0.1.159: there is one visible list, the shopping and farming list.
texts.enUS.colPlan = "Add to shopping and farming list"
texts.deDE.colPlan = "Zur Einkaufs- und Farmliste hinzufügen"
texts.frFR.colPlan = "Ajouter à la liste d'achats"
texts.esES.colPlan = "Añadir a la lista de compra"
texts.ptBR.colPlan = "Adicionar à lista de compras"
texts.ruRU.colPlan = "Добавить в список покупок"
texts.koKR.colPlan = "구매 목록에 추가"
texts.zhTW.colPlan = "加入採購清單"
texts.itIT.colPlan = "Aggiungi alla lista acquisti"
texts.zhCN.colPlan = "加入采购清单"
texts.enUS.gdPlanStep = "Add section to shopping list"
texts.deDE.gdPlanStep = "Abschnitt zur Einkaufsliste"
texts.frFR.gdPlanStep = "Section vers la liste"
texts.esES.gdPlanStep = "Sección a la lista"
texts.ptBR.gdPlanStep = "Seção para a lista"
texts.ruRU.gdPlanStep = "Раздел в список"
texts.koKR.gdPlanStep = "구간을 목록에"
texts.zhTW.gdPlanStep = "區段加入清單"
texts.itIT.gdPlanStep = "Sezione nella lista"
texts.zhCN.gdPlanStep = "区段加入清单"
texts.enUS.gdPlanRoute = "Add route to shopping list"
texts.deDE.gdPlanRoute = "Route zur Einkaufsliste"
texts.frFR.gdPlanRoute = "Parcours vers la liste"
texts.esES.gdPlanRoute = "Ruta a la lista"
texts.ptBR.gdPlanRoute = "Rota para a lista"
texts.ruRU.gdPlanRoute = "Маршрут в список"
texts.koKR.gdPlanRoute = "경로를 목록에"
texts.zhTW.gdPlanRoute = "路線加入清單"
texts.itIT.gdPlanRoute = "Percorso nella lista"
texts.zhCN.gdPlanRoute = "路线加入清单"
texts.enUS.craftCancelTip = "Ends the order. The shopping list stays unchanged."
texts.deDE.craftCancelTip = "Auftrag beenden. Die Einkaufs- und Farmliste bleibt unverändert."
texts.frFR.craftCancelTip = "Met fin à l'ordre. La liste d'achats reste inchangée."
texts.esES.craftCancelTip = "Termina el encargo. La lista de compra no cambia."
texts.ptBR.craftCancelTip = "Encerra o pedido. A lista de compras não muda."
texts.ruRU.craftCancelTip = "Завершает заказ. Список покупок не меняется."
texts.koKR.craftCancelTip = "주문을 끝냅니다. 구매 목록은 유지됩니다."
texts.zhTW.craftCancelTip = "結束訂單，採購清單不變。"
texts.itIT.craftCancelTip = "Termina l'ordine. La lista acquisti resta invariata."
texts.zhCN.craftCancelTip = "结束订单，采购清单不变。"
texts.enUS.craftReason_order_removed = "The order was removed from the list."
texts.deDE.craftReason_order_removed = "Der Auftrag wurde aus der Liste entfernt."
texts.frFR.craftReason_order_removed = "L'ordre a été retiré de la liste."
texts.esES.craftReason_order_removed = "El encargo se quitó de la lista."
texts.ptBR.craftReason_order_removed = "O pedido foi removido da lista."
texts.ruRU.craftReason_order_removed = "Заказ удалён из списка."
texts.koKR.craftReason_order_removed = "목록에서 주문이 제거되었습니다."
texts.zhTW.craftReason_order_removed = "訂單已從清單移除。"
texts.itIT.craftReason_order_removed = "L'ordine è stato rimosso dalla lista."
texts.zhCN.craftReason_order_removed = "订单已从清单移除。"
texts.enGB, texts.esMX = texts.enUS, texts.esES

for locale, entries in pairs(texts) do
    local catalog = addon.strings[locale]
    if not catalog then
        catalog = setmetatable({}, { __index = addon.strings.enUS })
        addon.strings[locale] = catalog
    end
    for key, value in pairs(entries) do catalog[key] = value end
end
