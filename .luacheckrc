-- Luacheck-Konfiguration fuer ForeverCraft (WoW Forever, Interface 16001, Lua 5.1).
-- Globals wurden aus den tatsaechlich im Code referenzierten Namen abgeleitet
-- (luacheck-Lauf vom 2026-11-25), nicht geraten.
std = "lua51"

exclude_files = {
    ".git/**",
    ".claude-context/**",
    -- Standalone Lua test harnesses (run via plain `lua`, not shipped with the addon);
    -- they intentionally stub WoW API globals, which trips "read-only global" checks.
    "tools/test_*.lua",
}

-- Blizzard-WoW-API, Lua-Erweiterungen und optionale Fremd-Addons (AucAdvanced/Auctionator),
-- die dieses Addon lesend verwendet.
read_globals = {
    "UIErrorsFrame",
    "IsModifiedClick", "HandleModifiedItemClick",
    "ACCEPT", "AuctionHouseFrame", "AuctionHouseFrameMixin", "ITEM_DISENCHANT_ANY_SKILL", "ITEM_DISENCHANT_MIN_SKILL", "ITEM_DISENCHANT_NOT_DISENCHANTABLE", "AucAdvanced", "GetChannelList", "IsInGuild", "SendChatMessage", "C_ChatInfo", "UnitGUID", "AuctionHouseFrameDisplayMode", "Auctionator", "BuyMerchantItem",
    "CANCEL", "C_AddOns", "C_Bank", "GetNormalizedRealmName", "MenuResponse", "UNKNOWNOBJECT", "UnitFullName", "AutoLootMailItem", "C_AuctionHouse", "C_QuestLog", "GetInboxHeaderInfo", "GetInboxInvoiceInfo", "GetInboxNumItems", "GetSendMailMoney", "GetSendMailPrice", "IsTradeskillTrainer", "RepairAllItems", "SendMail", "TakeInboxMoney", "CLASS_ICON_TCOORDS", "GetRealmName", "ITEM_QUALITY_COLORS", "PanelTemplates_DeselectTab", "PanelTemplates_SelectTab", "PanelTemplates_SetNumTabs", "PanelTemplates_TabResize", "PanelTemplates_SetTab", "RAID_CLASS_COLORS", "UISpecialFrames", "UnitClass", "UnitLevel", "UnitName", "tinsert", "unpack", "C_Browser", "C_CVar", "C_Container", "C_Item", "C_MerchantFrame", "C_Spell",
    "C_Map", "GetBuildInfo", "C_SpellBook", "C_Timer", "C_TradeSkillUI", "ClearOverrideBindings", "CreateColor",
    "CreateFrame", "EnumerateFrames", "CreateMacro", "Enum", "GREEN_FONT_COLOR", "GameFontHighlight",
    "GameFontNormal", "GameTooltip", "GetBindingAction", "GetBindingKey", "GetBindingText",
    "GetCurrentBindingSet", "GetCursorInfo", "GetDetailedItemLevelInfo", "GetInventoryItemLink", "GetInventoryItemQuality", "GetLocale", "GetLootSlotInfo", "GetLootSlotLink",
    "GetMacroBody", "GetMacroIndexByName", "GetMerchantItemLink", "GetMerchantItemMaxStack",
    "GetMerchantNumItems", "GetMoney", "GetMoneyString", "GetNumLootItems", "GetProfessionInfo",
    "GetPhysicalScreenSize", "CreateFont", "GetProfessions", "GetTime", "INTERRUPTED", "ItemRefTooltip", "InCombatLockdown", "IsAltKeyDown",
    "IsControlKeyDown", "IsFishingLoot", "IsPlayerSpell", "IsShiftKeyDown", "ItemLocation",
    "LibStub", "LootFrame", "LootSlot", "MerchantFrame", "NUM_BAG_SLOTS", "PickupMacro",
    "Professions", "RED_FONT_COLOR", "GetCursorPosition", "IsMouseButtonDown", "HideUIPanel", "CreateVector2D", "UiMapPoint", "C_SuperTrack", "StopTradeSkillRepeat", "EventRegistry", "GetPlayerFacing", "bit", "ClearCursor", "HIGHLIGHT_FONT_COLOR", "RegisterStateDriver", "SPELL_FAILED_INTERRUPTED",
    "SaveBindings", "SecondsToTime", "SetBinding", "SetOverrideBinding",
    "SetOverrideBindingClick", "SpellIsTargeting", "StaticPopup_Hide", "StaticPopup_Show",
    "TooltipDataProcessor", "UIParent", "UnitCastingInfo", "UnitChannelInfo", "UnitFactionGroup", "UnitExists", "DEFAULT_CHAT_FRAME",
    "UpdateUIPanelPositions", "date", "hooksecurefunc", "issecretvalue", "time", "wipe",
    -- Ausruestungsvergleich (GearScore.lua/GearUI.lua, 0.1.138): Talentbaeume wie in ForeverGuild,
    -- ScrollUtil nur abgesichert (nur wenn vorhanden).
    "ChatEdit_InsertLink", "ChatFrameUtil", "debugprofilestop", "C_Texture", "C_TooltipInfo", "GetNumTrainerServices", "GetTrainerServiceCost",
    "GetTrainerServiceInfo", "GetTrainerServiceLevelReq", "GetTrainerServiceSkillReq", "IsTradeskillTrainer",
    "GetNumTalentTabs", "GetNumTalents", "GetTalentInfo", "GetTalentTabInfo", "ScrollUtil",
}

-- Vom Addon selbst gesetzte globale Namen (SavedVariables, Slash-Befehle, Bindings).
globals = {
    "ForeverCraftDB", "ForeverCraftDisenchantLog", "ForeverCraftDisenchant", "ForeverCraftInventory", "ForeverCraftFinance", "ForeverCraftPrices", "SLASH_FCSCAN1", "SLASH_FCDETIME1", "SLASH_FOREVERCRAFTBANK1", "SLASH_FOREVERCRAFTFINANCE1", "ForeverCraftIntermediateRecipes",
    "ForeverCraftShopping", "ForeverCraftRoutes", "ForeverCraftPurchases", "ForeverCraftWorkshopLog", "ForeverCraftOffers", "ForeverCraftGear", "BINDING_HEADER_FOREVERCRAFT",
    "SLASH_FOREVERCRAFTRECIPES1", "SLASH_FOREVERCRAFTROUTE1", "SLASH_FOREVERCRAFT1", "SLASH_FOREVERCRAFTLIST1", "StaticPopupDialogs",
}

-- Lokalisierungskataloge: lange Zeilen durch uebersetzte Strings sind hier unvermeidbar.
files["ForeverCraft/Locale.lua"] = { max_line_length = false }
files["ForeverCraft/ClientLocales.lua"] = { max_line_length = false }
files["ForeverCraft/OfferLocales.lua"] = { max_line_length = false }
files["ForeverCraft/CraftLocales.lua"] = { max_line_length = false }
files["ForeverCraft/GearLocales.lua"] = { max_line_length = false }
files["ForeverCraft/CollectionLocales.lua"] = { max_line_length = false }
files["ForeverCraft/GuideLocales.lua"] = { max_line_length = false }
files["ForeverCraft/ForeverDataLocales.lua"] = { max_line_length = false }
files["ForeverCraft/PlanLocales.lua"] = { max_line_length = false }
files["ForeverCraft/DisenchantLocales.lua"] = { max_line_length = false }
files["ForeverCraft/Rail.lua"] = { max_line_length = false }
files["ForeverCraft/GuideHome.lua"] = { max_line_length = false }
