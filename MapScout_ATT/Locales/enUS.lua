-- MapScout ATT: texts in English (the base: every key is defined here).
-- Other locales only override what they translate.

local _, ns = ...

ns.L = setmetatable({
	DEBUG_ATT = "AllTheThings connector",
	DEBUG_ATT_RESULT = "%s; %d quests only it knows, %d with a title, %d still to ask",
	DEBUG_ATT_ON = "reading AllTheThings",
	DEBUG_ATT_OFF = "off (AllTheThings can't be read)",
}, { __index = function(_, key) return key end })
