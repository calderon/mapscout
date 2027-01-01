-- luacheck settings (all warnings are checked: see scripts/check-lua.sh)
-- Add here every WoW API global the addon uses. A name missing from both lists
-- makes the check fail: either it is a typo, or it has to be added here.
std = "lua51"
max_line_length = false
exclude_files = { "node_modules/", ".release/", "dev/" }

ignore = {
	"212/self",  -- unused self in methods (common in WoW frame handlers)
	"212/event", -- unused event argument of event handlers
	"211/_.*",   -- unused variables named _ or _something (on purpose)
	"212/_.*",   -- unused arguments named _ or _something (on purpose)
	"212/%.%.%.", -- unused vararg (the addon name and namespace in every file)
}

-- Unit tests (busted): its globals, and the helpers defined in spec/helpers/wow.lua
local testHelpers = { "LoadAddonFile", "NewNamespace", "ResetWoW", "StubGlobals", "RunTimers", "PendingTimers", "AsPlace", "AsPlaces", "FakeFrames", "ChatLog", "ReportedErrors", "LoadConnector" }
files["spec/"] = {
	std = "+busted",
	read_globals = testHelpers,
}
files["spec/helpers/"] = {
	globals = {
		"LoadAddonFile", "NewNamespace", "ResetWoW", "StubGlobals", "RunTimers", "PendingTimers", "AsPlace", "AsPlaces", "FakeFrames", "ChatLog", "ReportedErrors", "LoadConnector", "GameTooltip",
		-- WoW API stubs
		"GetLocale", "GetBuildInfo", "IsMacClient", "debugprofilestop", "bit", "time", "hooksecurefunc", "InCombatLockdown", "C_Timer", "CreateFrame", "DEFAULT_CHAT_FRAME", "geterrorhandler", "strtrim", "UnitExists",
		"xpcall", "jit", "unpack",
	},
}

-- Globals MapScout defines
globals = {
	"MapScoutAPI",
	"MapScoutDB",
	"MapScoutCharDB",
	"MapScoutDataForever", -- set by the data pack (MapScout_Data_Forever/Pack.lua)
	"MapScoutQuestieDB", -- the QuestieDB connector's namespace, for Debug/Perf.lua
	"MapScoutGatherMate2", -- the GatherMate2 connector's namespace, for Debug/Perf.lua
	"MapScoutATT", -- the AllTheThings connector's namespace, for Debug/Perf.lua
	"MapScoutATTDB", -- the AllTheThings connector's saved quest titles
	"SLASH_MAPSCOUT1",
	"SLASH_MAPSCOUT2",
	"SlashCmdList",
	"BINDING_HEADER_MAPSCOUT", -- the key binding (#586, Bindings.xml)
	"BINDING_NAME_MAPSCOUT_SEARCH",
	"MapScout_SearchKey",
}

-- WoW API and Blizzard UI globals MapScout reads
read_globals = {
	-- Lua extensions of the game
	"strsplit", "strjoin", "strtrim", "strlower", "strupper", "strsub", "strfind", "strmatch",
	"format", "tinsert", "tremove", "wipe", "max", "min", "floor", "ceil", "abs",
	"date", "time", "debugprofilestop", "GetBuildInfo", "geterrorhandler", "seterrorhandler", "debugstack", "hooksecurefunc", "securecallfunction",
	-- Namespaces
	"C_AddOns", "C_AreaPoiInfo", "C_Calendar", "C_DateAndTime", "C_EventUtils", "C_XMLUtil", "C_Texture", "C_EncounterJournal", "C_Map", "C_QuestLog", "C_Reputation",
	"C_TaskQuest", "HaveQuestRewardData", "C_TaxiMap", "C_Timer", "C_AddOnProfiler", "C_TooltipInfo", "C_VignetteInfo", "Enum", "C_EncodingUtil",
	-- Functions
	"CreateFrame", "CreateFramePool", "GetTaxiMapID", "bit", "UnitLevel", "UnitRace", "UnitClass", "GetNumTrainerServices", "GetTrainerServiceSkillLine", "UnitQuestTrivialLevelRange", "NumTaxiNodes", "TaxiNodeName", "TaxiNodeGetType", "CreateVector2D", "UnitPosition", "GetLocale", "GetTime", "InCombatLockdown", "IsMacClient",
	"IsInInstance", "GetInstanceInfo", "C_GossipInfo", "CanMerchantRepair",
	"IsAltKeyDown", "IsControlKeyDown", "IsShiftKeyDown", "PlaySound", "UnitFactionGroup",
	"UnitGUID", "UnitName", "UpdateAddOnMemoryUsage", "GetAddOnMemoryUsage", "UnitIsGhost", "C_DeathInfo",
	-- the quest window and log (Core/RecorderQuests.lua)
	"C_QuestInfoSystem", "GetQuestID", "GetTitleText", "GetQuestText", "GetObjectiveText", "GetProgressText",
	"GetRewardText", "GetRewardMoney", "GetRewardXP", "GetNumQuestRewards", "GetNumQuestChoices", "GetNumQuestItems",
	"GetQuestItemInfo", "GetQuestItemLink", "GetQuestMoneyToGet", "GetQuestLogQuestText", "UnitSex",
	"GetNumAvailableQuests", "GetAvailableQuestInfo", "GetAvailableTitle", "GetAvailableLevel", "GetNumActiveQuests",
	"GetActiveQuestID", "GetActiveTitle", "GetQuestLogRewardMoney", "GetQuestLogRewardXP", "GetNumQuestLogRewards",
	"GetQuestLogRewardInfo", "GetNumQuestLogChoices", "GetQuestLogChoiceInfo", "GetItemInfoInstant",
	-- loot windows (Core/RecorderLoot.lua)
	"GetNumLootItems", "GetLootSlotInfo", "GetLootSlotLink", "GetLootSourceInfo", "UnitIsDead", "C_Item", "UnitClassification", "UnitExists", "UnitReaction", "CheckInteractDistance", "IsFishingLoot",
	-- kills (Core/RecorderKills.lua)
	"UnitCreatureType", "UnitCanAttack", "UnitIsPlayer", "UnitPlayerControlled", "issecretvalue",
	-- vendor windows (Core/RecorderStock.lua)
	"C_MerchantFrame", "GetMerchantItemInfo", "GetMerchantItemID", "GetMerchantItemLink", "GetMerchantNumItems",
	-- the quest log's actions (UI/QuestActions.lua)
	"QuestLogPushQuest",
	-- spells and recipes (Providers/Spells.lua)
	"C_Spell", "GetSpellInfo", "GetSpellSubtext", "GetItemInfo", "IsPlayerSpell", "IsSpellKnown", "ITEM_QUALITY_COLORS",
	"IsModifiedClick", "ChatEdit_InsertLink", "ChatFrame_AddMessageEventFilter", "C_ChatInfo", "LinkUtil",
	"LinkProcessorResponse",
	-- trainer windows (Core/RecorderTraining.lua)
	"GetTrainerServiceInfo", "GetTrainerServiceSkillReq", "GetTrainerServiceItemLink", "GetTrainerServiceLevelReq",
	"GetTrainerServiceCost", "GetTrainerServiceTypeFilter", "SetTrainerServiceTypeFilter", "GetTrainerSelectionIndex",
	"SelectTrainerService",
	-- Frames and UI
	"UIParent", "WorldFrame", "WorldMapFrame", "GameTooltip", "MenuUtil", "Settings", "UiMapPoint",
	"ChatFrame_OpenChat", "OpenWorldMap", "ToggleWorldMap", "SendChatMessage", "IsInGroup", "IsInRaid", "IsInGuild", "IsInInstance", "LE_PARTY_CATEGORY_INSTANCE",
	"GetUnitName", "Ambiguate", "DEFAULT_CHAT_FRAME", "EventRegistry", "UISpecialFrames",
	-- the old drop-down menu, where MenuUtil is missing (UI/Menu.lua)
	"UIDropDownMenu_Initialize", "UIDropDownMenu_CreateInfo", "UIDropDownMenu_AddButton", "ToggleDropDownMenu",
	"CloseDropDownMenus", "DropDownList1", "GetCursorPosition",
}
