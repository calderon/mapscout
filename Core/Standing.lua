-- MapScout: the reputation discount on vendors' and trainers' prices (#618).
-- Measured in Forever (20/12/2026, a probe at vendors and trainers):
-- friendly (5) pays the base price; honored (6) pays the base minus a tenth
-- of it, rounded down (25 -> 23, 125 -> 113, 500 -> 450). The standing is
-- with each NPC's own faction: in Orgrimmar its troll vendors were friendly
-- while the city's were honored, so it is read per NPC (UnitReaction), not
-- per city. Revered and exalted were not seen yet: they take honored's
-- discount until someone records them.
-- What the data pack keeps is the base price (the client's for items, the
-- recorder's undone for trainers); each character sees its own, from its
-- standing with that NPC, learned when it meets it (its window, its gossip,
-- targeting it), kept per character. With none known: the base price.

local _, ns = ...

local Standing = {}
ns.Standing = Standing

-- standing (UnitReaction: 5 friendly, 6 honored, 7 revered, 8 exalted) ->
-- the share of the base price taken off
Standing.DISCOUNT = { [6] = 0.1, [7] = 0.1, [8] = 0.1 }

local function discountOf(standing)
	return Standing.DISCOUNT[standing] or 0
end

-- What a standing pays for a base price: the base minus its discount,
-- rounded down as the game does. Pure.
function Standing.Pay(base, standing)
	base = tonumber(base) or 0
	return base - math.floor(base * discountOf(standing))
end

-- The base price behind one paid at a standing (the largest that pays it:
-- 180 is paid for 199 and 200, and prices are round; what was paid when
-- there is none). Pure.
function Standing.Base(paid, standing)
	paid = tonumber(paid) or 0
	local share = discountOf(standing)
	if share <= 0 or paid <= 0 then
		return paid
	end
	for base = math.ceil(paid / (1 - share)) + 2, paid, -1 do
		if Standing.Pay(base, standing) == paid then
			return base
		end
	end
	return paid
end

-- This character's standing with an NPC, as last seen, or nil
function Standing.Of(npcID)
	local saved = ns.charDB and ns.charDB.standings
	return saved and npcID and saved[npcID] or nil
end

-- What this character pays an NPC for a base price
function Standing.Price(base, npcID)
	return Standing.Pay(base, Standing.Of(npcID))
end

-- The NPC ID of a unit's GUID ("Creature-0-...-<id>-..."), or nil
function Standing.NpcOf(guid)
	if type(guid) ~= "string" then
		return nil
	end
	return tonumber(guid:match("^Creature%-[^-]*%-[^-]*%-[^-]*%-[^-]*%-(%d+)"))
end

-- The standing the game gives with a unit now (friendly and up), with its
-- NPC ID; nil for anything else (players, the hostile, secret values)
function Standing.Read(unit)
	local guid = UnitGUID and UnitGUID(unit)
	if guid == nil or (issecretvalue and issecretvalue(guid)) then
		return nil
	end
	local npcID = Standing.NpcOf(guid)
	local standing = npcID and UnitReaction and UnitReaction(unit, "player")
	if type(standing) ~= "number" or (issecretvalue and issecretvalue(standing)) or standing < 5 then
		return nil
	end
	return standing, npcID
end

-- Learns this character's standing with a unit it meets
function Standing.Learn(unit)
	local standing, npcID = Standing.Read(unit)
	local saved = ns.charDB and ns.charDB.standings
	if standing and saved and saved[npcID] ~= standing then
		saved[npcID] = standing
	end
end

ns.RegisterEvent("PLAYER_LOGIN", "Standing", function()
	for _, event in ipairs({ "MERCHANT_SHOW", "TRAINER_SHOW", "GOSSIP_SHOW" }) do
		ns.RegisterEvent(event, "Standing", function()
			Standing.Learn("npc")
		end)
	end
	ns.RegisterEvent("PLAYER_TARGET_CHANGED", "Standing", function()
		Standing.Learn("target")
	end)
end)
