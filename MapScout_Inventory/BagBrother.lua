-- MapScout Inventory: BagBrother's saved bags (#676). Bagnon's BagBrother
-- keeps every character's bags, bank, mail and what they wear in its saved
-- variables, BrotherBags, read here in the game (nothing copied):
--   BrotherBags[realm][character] = { [bag] = { items = { slot = item } },
--                                     equip = { item }, mail = { item }, ... }
-- realm: on WoW Forever its ruleset ("PvE"), "account" for the account's
-- bank; character: its full name ("Iggy Fuegoeterno"), a guild bank's ending
-- in "*" (left out: the issue is about your characters). An item is "itemID",
-- "itemID;count" or a link string starting with the ID. Bags are the backpack
-- (0) up to the last bag slot; any other numbered container is the bank.
-- BagBrother keeps the current character's bags up to date as they change,
-- its bank when it is closed.

local _, ns = ...
local L = ns.L

local Bags = {}
ns.BagBrother = Bags

-- An item as BagBrother keeps it: its ID and how many, or nil
function Bags.Item(value)
	if type(value) == "number" then
		return value, 1
	elseif type(value) ~= "string" then
		return nil
	end
	local id = tonumber(value:match("^(%d+)"))
	if not id then
		return nil
	end
	return id, tonumber(value:match(";(%d+)$")) or 1
end

-- How many of itemID a container holds ({ items = { ... } } or the list itself)
function Bags.InContainer(container, itemID)
	local items = type(container) == "table" and (type(container.items) == "table" and container.items or container) or nil
	local count = 0
	for slot, value in pairs(items or {}) do
		if type(slot) == "number" then
			local id, n = Bags.Item(value)
			if id == itemID then
				count = count + n
			end
		end
	end
	return count
end

-- Whether a saved character is the one playing: its full name, or its first
-- name followed by a surname (Forever's)
function Bags.IsMe(name, me)
	return type(me) == "string" and me ~= "" and (name == me or name:sub(1, #me + 1) == me .. " ")
end

-- Every character who has itemID: { { name, current, bags, bank, equipped,
-- mail }, ... }, the answer to MapScout's "itemCount". saved: BrotherBags;
-- me: the player's name; lastBag: the last bag slot's container number.
function Bags.Owners(saved, itemID, me, lastBag)
	local owners = {}
	if type(saved) ~= "table" or type(itemID) ~= "number" then
		return owners
	end
	local realms = {}
	for realm in pairs(saved) do
		if realm ~= "account" and type(saved[realm]) == "table" then
			realms[#realms + 1] = realm
		end
	end
	table.sort(realms, function(a, b) return tostring(a) < tostring(b) end)
	for _, realm in ipairs(realms) do
		local names = {}
		for name, data in pairs(saved[realm]) do
			if type(name) == "string" and not name:find("%*$") and type(data) == "table" then
				names[#names + 1] = name
			end
		end
		table.sort(names)
		for _, name in ipairs(names) do
			local data = saved[realm][name]
			local owner = { name = name, current = Bags.IsMe(name, me) or nil, bags = 0, bank = 0,
				equipped = Bags.InContainer(data.equip, itemID), mail = Bags.InContainer(data.mail, itemID) }
			for bag, container in pairs(data) do
				if type(bag) == "number" then
					local n = Bags.InContainer(container, itemID)
					if bag >= 0 and bag <= lastBag then
						owner.bags = owner.bags + n
					else
						owner.bank = owner.bank + n
					end
				end
			end
			if owner.bags + owner.bank + owner.equipped + owner.mail > 0 then
				owners[#owners + 1] = owner
			end
		end
	end
	return owners
end

-- Starting --------------------------------------------------------------------

local function saved()
	local data = rawget(_G, "BrotherBags")
	return type(data) == "table" and data or nil
end

local function lastBag()
	return tonumber(rawget(_G, "NUM_TOTAL_EQUIPPED_BAG_SLOTS")) or tonumber(rawget(_G, "NUM_BAG_SLOTS")) or 4
end

function Bags.Answer(itemID)
	local data = saved()
	return data and Bags.Owners(data, itemID, UnitName("player"), lastBag()) or nil
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function()
	frame:UnregisterAllEvents()
	if saved() then
		ns.Answer("itemCount", Bags.Answer)
	end
end)

ns.RegisterDebug("inventory", function()
	local data = saved()
	if not data then
		ns.Print(L.DEBUG_INVENTORY .. ": " .. L.DEBUG_INVENTORY_OFF)
		return
	end
	local names = {}
	for realm, characters in pairs(data) do
		for name in pairs(realm ~= "account" and type(characters) == "table" and characters or {}) do
			if type(name) == "string" and not name:find("%*$") then
				names[#names + 1] = name
			end
		end
	end
	table.sort(names)
	ns.Print(L.DEBUG_INVENTORY .. ": " .. L.DEBUG_INVENTORY_RESULT:format(#names, table.concat(names, ", ")))
end, L.DEBUG_INVENTORY)
