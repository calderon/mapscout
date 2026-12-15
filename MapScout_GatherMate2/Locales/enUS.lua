-- MapScout GatherMate2: texts in English (the base: every key is defined here).
-- Other locales only override what they translate.

local _, ns = ...

ns.L = setmetatable({
	DEBUG_GATHERMATE = "GatherMate2 adapter",
	DEBUG_GATHERMATE_RESULT = "%d maps read, %d results, %.0f ms",
}, { __index = function(_, key) return key end })
