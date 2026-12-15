-- MapScout QuestieDB: texts in English (the base: every key is defined here).
-- Other locales only override what they translate.

local _, ns = ...

ns.L = setmetatable({
	AVAILABLE_NAME = "Available",
	AVAILABLE_DESCRIPTION = "Quests you can take now",
	AVAILABLE_SUBTITLE = "Available · Level %d · %s",
	AVAILABLE_GIVER = "Given by %s",
	AVAILABLE_STARTS_AT = "Starts at %s",
	AVAILABLE_HAND_IN = "Hand in to %s",
	AVAILABLE_REQUIRES = "Requires level %d",
	AVAILABLE_SHOW_HIGHLEVEL = "Show high-level quests",
	AVAILABLE_SHOW_HIGHLEVEL_TIP = "Also quests more than 10 levels above you, and the ones you can't take yet.",
	AVAILABLE_SHOW_LOWLEVEL = "Show low-level (gray) quests",
	AVAILABLE_SHOW_LOWLEVEL_TIP = "Quests so far below your level that they give little experience.",
	AVAILABLE_SHOW_SEASONAL = "Show seasonal quests",
	AVAILABLE_SHOW_SEASONAL_TIP = "Holiday quests, only while their holiday is on (when the game's calendar says so).",
	AVAILABLE_SHOW_REPEATABLE = "Show repeatable quests",
	AVAILABLE_SHOW_REPEATABLE_TIP = "Quests you can do again and again: war effort, reputation turn-ins...",
	GROUP_QUESTS = "Quests",
	MEETING_STONE = "Meeting Stone",
	DEBUG_QUESTIE = "available quests from QuestieDB",
	DEBUG_QUESTIE_RESULT = "QuestieDB contract %d: %d quests, %d available now (%d with no known place), built in %.0f ms",
	DEBUG_QUESTIE_SERVICES = "services from QuestieDB",
	DEBUG_QUESTIE_SERVICES_RESULT = "QuestieDB: %d NPCs, %d services, built in %.0f ms",
	DEBUG_QUESTIE_VENDORS = "where to buy items, from QuestieDB",
	DEBUG_QUESTIE_VENDORS_RESULT = "QuestieDB: %d items checked, %d sold or dropped where you can get them, %d vendors, built in %.0f ms",
	DEBUG_QUESTIE_CREATURES = "where creatures are found, from QuestieDB",
	DEBUG_QUESTIE_CREATURES_RESULT = "QuestieDB: %d NPCs checked, %d creatures you can fight with a place (%d areas with %d corners, %d points), built in %.0f ms",
	DEBUG_QUESTIE_HEALERS = "spirit healers from QuestieDB",
	DEBUG_QUESTIE_HEALERS_RESULT = "QuestieDB: %d NPCs, %d spirit healers, built in %.0f ms",
}, { __index = function(_, key) return key end })
