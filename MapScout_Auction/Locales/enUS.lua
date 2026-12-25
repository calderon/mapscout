-- MapScout Auction: texts in English (the base: every key is defined here).
-- Other locales only override what they translate.

local _, ns = ...

ns.L = setmetatable({
	DEBUG_AUCTION = "auction addon connector",
	DEBUG_AUCTION_RESULT = "Auctionator, item %d: price %s, seen %s days ago",
	DEBUG_AUCTION_USAGE = "Auctionator is on. Give an item ID: /ms debug auction 2589",
	DEBUG_AUCTION_OFF = "off (Auctionator's prices can't be read)",
}, { __index = function(_, key) return key end })
