-- MapScout HandyNotes: texts in English (the base: every key is defined here).
-- Other locales only override what they translate.

local _, ns = ...

ns.L = setmetatable({
	HANDYNOTES_NAME = "Map notes",
	HANDYNOTES_DESCRIPTION = "The pins of HandyNotes and its plugins, by their names",
	HANDYNOTES_MINE = "My notes",
	DEBUG_HANDYNOTES = "HandyNotes connector",
	DEBUG_HANDYNOTES_RESULT = "%d plugins, %d maps read, %d pins, %d left out (already found), %d results, %.0f ms",
}, { __index = function(_, key) return key end })

ns.WORDS = { "note", "notes", "pin", "pins", "handynotes" }
