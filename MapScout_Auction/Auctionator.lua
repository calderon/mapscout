-- MapScout Auction: Auctionator's prices (#675). The game gives addons no
-- auction prices while the auction house is closed, but Auctionator keeps the
-- last ones it saw for the player's realm and faction. Its public API gives
-- them by item ID, read here in the game (nothing copied):
--   Auctionator.API.v1.GetAuctionPriceByItemID(caller, itemID) -> copper or nil
--   Auctionator.API.v1.GetAuctionAgeByItemID(caller, itemID)   -> days since it
--     was seen, or nil when that was more than 21 days ago (or never)

local _, ns = ...
local L = ns.L

local Auction = {}
ns.Auctionator = Auction

Auction.CALLER = "MapScout" -- who asks, as Auctionator wants it

-- Auctionator's API, or nil when it isn't there
local function api()
	local addon = rawget(_G, "Auctionator")
	local v1 = type(addon) == "table" and type(addon.API) == "table" and addon.API.v1
	return type(v1) == "table" and type(v1.GetAuctionPriceByItemID) == "function" and v1 or nil
end

local function ask(fn, itemID)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, value = pcall(fn, Auction.CALLER, itemID)
	return ok and type(value) == "number" and value >= 0 and value or nil
end

-- An item's price: { price = copper, days = N } (days nil: over 21 days ago),
-- or nil when Auctionator never saw it
function Auction.Answer(itemID)
	local v1 = api()
	if not v1 or type(itemID) ~= "number" then
		return nil
	end
	local price = ask(v1.GetAuctionPriceByItemID, itemID)
	if not price or price <= 0 then
		return nil
	end
	return { price = price, days = ask(v1.GetAuctionAgeByItemID, itemID) }
end

-- Starting --------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function()
	frame:UnregisterAllEvents()
	if api() then
		ns.Answer("auctionPrice", Auction.Answer)
	end
end)

ns.RegisterDebug("auction", function(rest)
	if not api() then
		ns.Print(L.DEBUG_AUCTION .. ": " .. L.DEBUG_AUCTION_OFF)
		return
	end
	local itemID = tonumber(type(rest) == "string" and rest:match("%d+") or nil)
	if not itemID then
		ns.Print(L.DEBUG_AUCTION .. ": " .. L.DEBUG_AUCTION_USAGE)
		return
	end
	local answer = Auction.Answer(itemID) or {}
	ns.Print(L.DEBUG_AUCTION .. ": " .. L.DEBUG_AUCTION_RESULT:format(itemID, tostring(answer.price),
		tostring(answer.days)))
end, L.DEBUG_AUCTION)
