-- MapScout Inventory: texts in English (the base: every key is defined here).
-- Other locales only override what they translate.

local _, ns = ...

ns.L = setmetatable({
	DEBUG_INVENTORY = "bag addon connector",
	DEBUG_INVENTORY_RESULT = "BagBrother: %d characters (%s)",
	DEBUG_INVENTORY_OFF = "off (BagBrother's data can't be read)",
}, { __index = function(_, key) return key end })
