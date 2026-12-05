-- MapScout: the player's favorite results (account-wide, MapScoutDB.favorites).
--   * "Add to favorites" / "Remove from favorites" in the result's menu
--     (UI/Menu.lua). A source or point row (an item's vendor, a stop of a
--     route) stands for its result: the favorite is the result.
--   * A favorite goes first among the results that match the text (the
--     engine adds Engine.FAVORITE_SCORE; typo matches don't get it) and has
--     a star before its name in the list.
--   * The empty box lists them (UI/Suggestions.lua), before the recent
--     searches, alphabetically.
-- Each one is kept as key -> { name, time }: the name shows them without
-- building any provider's index; the key finds the result when chosen.
-- Coordinates typed (noRemember: every point is different) can't be one.

local _, ns = ...
local L = ns.L

local Favorites = {}
ns.Favorites = Favorites

Favorites.STAR = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:0|t"

local function saved()
	return ns.db and ns.db.favorites
end

-- The result a row stands for: its own, or its parent's for a source row
local function target(result)
	result = result and (result.parent or result)
	if not (result and result.item and type(result.item.key) == "string") or result.noRemember then
		return nil
	end
	return result
end

-- Can this result be a favorite?
function Favorites.CanBe(result)
	return target(result) ~= nil and saved() ~= nil
end

function Favorites.IsKey(key)
	local favorites = saved()
	return key ~= nil and favorites ~= nil and favorites[key] ~= nil
end

function Favorites.Is(result)
	local own = target(result)
	return own ~= nil and Favorites.IsKey(own.item.key)
end

function Favorites.Add(result)
	result = target(result)
	local favorites = saved()
	if result and favorites then
		favorites[result.item.key] = { name = result.item.entry.name, time = time() }
	end
end

function Favorites.Remove(result)
	result = target(result)
	local favorites = saved()
	if result and favorites then
		favorites[result.item.key] = nil
	end
end

-- Adds it, or removes it when it already is one. Returns true when it is one now.
function Favorites.Toggle(result)
	if Favorites.Is(result) then
		Favorites.Remove(result)
		return false
	end
	Favorites.Add(result)
	return Favorites.Is(result)
end

-- The favorites, alphabetically: { { key, name }, ... }
function Favorites.List()
	local list = {}
	for key, value in pairs(saved() or {}) do
		local name = type(value) == "table" and value.name or nil
		list[#list + 1] = { key = key, name = name or key }
	end
	table.sort(list, function(a, b)
		local nameA, nameB = ns.Normalize(a.name), ns.Normalize(b.name)
		if nameA ~= nameB then
			return nameA < nameB
		end
		return a.key < b.key
	end)
	return list
end

-- The menu's action: it keeps the list open (searched again, so the star
-- shows and the favorite moves up)
ns.Menu.Add({
	id = "favorite",
	order = 20,
	keepOpen = true,
	text = function(result)
		return Favorites.Is(result) and L.MENU_FAVORITE_REMOVE or L.MENU_FAVORITE_ADD
	end,
	IsAvailable = Favorites.CanBe,
	OnClick = Favorites.Toggle,
})
