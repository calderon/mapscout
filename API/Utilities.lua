-- MapScout: what other addons can ask MapScout to do (#69).
--   MapScoutAPI:Search(text [, opts]) -> results
--     The same search as the bar (the player's kinds turned on or off, the
--     @ words, typos, typed coordinates), as copies: each result's entry
--     plus provider and key, as the events give them. opts.mapID: results
--     in that map (or inside it) come first and say inZone = true, as the
--     bar does with the open map; opts.max: how many (default: the player's
--     option). Before MapScout is ready: an empty list.
--   MapScoutAPI:ShowResult(result) -> true/false
--     Goes to a result as a click does (opens the world map on its map,
--     shows the place, the pins the player wants), but it isn't the
--     player's choice: not remembered and RESULT_CHOSEN isn't told. result:
--     one from Search or an event (found again by its key), or any table
--     with mapID, x, y (and name). false without a place, or in combat
--     with the map closed (the game doesn't let an addon open it then).
--   MapScoutAPI:Open([text]) -> true/false
--     Opens the world map with the search box focused; with text, it is
--     put in the box and searched. false in combat with the map closed.
--   MapScoutAPI:ShowQuestDetails(questID) -> true/false (2.11, #738)
--     Opens the world map on MapScout's card for a quest, as "Show details"
--     does (the live one for a quest of the log, else what is known), and
--     goes to the quest's place, highlighted as a click on its result does,
--     when MapScout knows it. When the map was closed, this comes a moment
--     later, once the map has laid out its side panel. false for a bad ID,
--     before READY, or in combat with the map closed.
--   MapScoutAPI:DungeonQuests(instanceID, name) -> { { questID, title, level, faction, hint, repeatable } } or nil (2.11, #744; hint and repeatable: #750)
--     A dungeon's quests, all of them, by the name the quest log puts them
--     under (GetInstanceInfo's name: the same): from our pack and the player's
--     own records (each quest's log heading, #743). faction: "Alliance" or
--     "Horde" when only one had it, nil for both or not known. nil when
--     MapScout knows none (or before READY). instanceID is kept for later.
--   MapScoutAPI:QuestHowToGet(questID) -> table or nil (2.11, #756)
--     How a quest is got: { after = { { questID, title }, ... } } (the
--     quests before it, as its card's chain: our pack, then another
--     source's) or { item = { itemID, name, from = { { name, id }, ... } } }
--     (started from an item, and who drops it); nil when nothing is known.
--     An answer is kept once found (the data doesn't change while playing);
--     none is asked again (a connector may answer later, after login).
--   MapScoutAPI:QuestPlace(questID) -> { mapID, x, y, name } or nil (2.11, #742)
--     Where to go now for a quest: the place its result stands at, the one
--     "Set route" on its card uses (for a quest of the log, where the game
--     puts its objectives, or its turn-in once complete; for one with many
--     places, the nearest to the player). nil for a bad ID, before READY or
--     when MapScout knows no place.

local _, ns = ...
local API = ns.API

local Utilities = {}
ns.Utilities = Utilities

-- Opens the world map, if it isn't open. false when it can't be (in combat)
function Utilities.OpenMap(mapID)
	if ns.Map.IsShown() then
		return true
	end
	if InCombatLockdown() then
		return false
	end
	if OpenWorldMap then
		OpenWorldMap(mapID)
	elseif ToggleWorldMap then
		ToggleWorldMap()
	end
	return ns.Map.IsShown()
end

function Utilities.Search(text, opts)
	if not API.IsReady() or type(text) ~= "string" then
		return {}
	end
	opts = type(opts) == "table" and opts or {}
	local results = ns.Engine.Search(ns.Query.Parse(text), {
		zoneMapID = tonumber(opts.mapID),
		max = tonumber(opts.max),
	})
	local list = {}
	for i, result in ipairs(results) do
		local copy = ns.PublicResult(result)
		copy.inZone = result.inZone or nil
		list[i] = copy
	end
	return list
end

-- The result to go to for what another addon handed: its item, found again
-- by key (a source or point row, and anything else with a place: as it is)
function Utilities.ResultFor(given)
	if type(given) ~= "table" then
		return nil
	end
	if not given.source and type(given.key) == "string" then
		local item = ns.Index.Find(given.key)
		if item then
			return { item = item }
		end
	end
	if tonumber(given.mapID) and tonumber(given.x) and tonumber(given.y) then
		local entry = ns.CopyTable(given)
		entry.mapID, entry.x, entry.y = tonumber(given.mapID), tonumber(given.x), tonumber(given.y)
		entry.name = type(given.name) == "string" and given.name or "?"
		entry.parent, entry.source = nil, nil
		return { item = { entry = entry, provider = given.provider, key = given.key }, noRemember = true }
	end
	return nil
end

function Utilities.ShowResult(given)
	if not API.IsReady() then
		return false
	end
	local result = Utilities.ResultFor(given)
	if not result then
		return false
	end
	local entry = result.item.entry
	if not (entry.mapID and entry.x and entry.y) then
		return false
	end
	if not Utilities.OpenMap(entry.mapID) then
		return false
	end
	return ns.Waypoint.Go(result, "", { quiet = true }) == true
end

function Utilities.Open(text)
	if not API.IsReady() or not Utilities.OpenMap() then
		return false
	end
	local box = ns.SearchBar.box
	if not box then
		return false
	end
	if type(text) == "string" then
		box:SetText(text)
		box:SetCursorPosition(#text)
	end
	box:SetFocus()
	if box:GetText() ~= "" then
		ns.SearchBar.Search()
	end
	return true
end

Utilities.QUEST_DETAILS_DELAY = 0.1 -- seconds after opening the map, for its side panel

function Utilities.ShowQuestDetails(questID)
	if not API.IsReady() or type(questID) ~= "number" or questID <= 0 or questID % 1 ~= 0 then
		return false
	end
	local open = ns.QuestOpen and ns.QuestOpen.ShowInMapScout
	if not open then
		return false
	end
	-- The quest's place first, as a click on its result (map, pin, halo), then its card
	local function show()
		local result = ns.ChatLinks and ns.ChatLinks.QuestResult(questID)
		if result and ns.Waypoint then
			ns.Waypoint.Go(result, "", { quiet = true })
		end
		open(questID)
	end
	local wasShown = ns.Map.IsShown()
	if not Utilities.OpenMap() then
		return false
	end
	if wasShown then
		show()
	else
		C_Timer.After(Utilities.QUEST_DETAILS_DELAY, function()
			if ns.Map.IsShown() then
				show()
			end
		end)
	end
	return true
end

-- The quests of the log are rebuilt only while the map is open: brought up
-- to date first, so the place is the current one
function Utilities.QuestPlace(questID)
	if not API.IsReady() or type(questID) ~= "number" or questID <= 0 or questID % 1 ~= 0 then
		return nil
	end
	if ns.Quests and ns.Quests.Refresh then
		ns.Quests.Refresh()
	end
	local result = ns.ChatLinks and ns.ChatLinks.QuestResult(questID)
	local entry = result and result.item and result.item.entry
	if not entry then
		return nil
	end
	local lists = entry.spots or entry.areas
	if lists then
		local mapID, x, y = ns.PlayerMapPosition()
		local bestMap, bestX, bestY = ns.NearestSpot(lists, mapID, x, y)
		if bestMap then
			return { mapID = bestMap, x = bestX, y = bestY, name = entry.name }
		end
	end
	if entry.mapID and entry.x and entry.y then
		return { mapID = entry.mapID, x = entry.x, y = entry.y, name = entry.name }
	end
	return nil
end

local howToGet = {} -- questID -> the answer found (none is not kept)

function Utilities.QuestHowToGet(questID)
	if not API.IsReady() or type(questID) ~= "number" or questID <= 0 or questID % 1 ~= 0 then
		return nil
	end
	if howToGet[questID] then
		return howToGet[questID]
	end
	local info, lookups = ns.QuestInfo, ns.Lookups
	local answer
	if info and info.Links then
		local data = ns.Packs and ns.Packs.Get("quests")
		local before = info.Links(questID, data, function(id)
			return lookups and lookups.Ask("questChain", id)
		end)
		if #before > 0 then
			answer = { after = {} }
			for _, id in ipairs(before) do
				local known = info.Get and info.Get(id)
				answer.after[#answer.after + 1] = { questID = id, title = known and known.title or ("#" .. id) }
			end
		end
	end
	if not answer and lookups then
		local who = lookups.Ask("questWho", questID)
		for _, giver in ipairs(type(who) == "table" and who.givers or {}) do
			if giver.kind == "item" and giver.id then
				answer = { item = { itemID = giver.id, name = giver.name, from = lookups.Ask("itemDroppedBy", giver.id) or {} } }
				break
			end
		end
	end
	howToGet[questID] = answer
	return answer
end

function Utilities.DungeonQuests(_, name)
	if not API.IsReady() or type(name) ~= "string" or name == "" or not ns.KnownQuests then
		return nil
	end
	return ns.KnownQuests.InZone(name)
end

-- A place of a result's areas or spots, compact (#418): mapID and its points
-- { x1, y1, x2, y2, ... } (0-1) as one string, a seventh of the memory of
-- { mapID = ..., points = { ... } }, which is still accepted. nil for a bad call.
function Utilities.Area(mapID, points)
	if type(mapID) ~= "number" or mapID < 1 or mapID > 65535 or type(points) ~= "table" or #points < 2
		or #points % 2 ~= 0 then
		return nil
	end
	for _, value in ipairs(points) do
		if type(value) ~= "number" then
			return nil
		end
	end
	return ns.Area(mapID, points)
end

API.Define("Area", Utilities.Area)
API.Define("Search", Utilities.Search)
API.Define("ShowResult", Utilities.ShowResult)
API.Define("Open", Utilities.Open)
API.Define("ShowQuestDetails", Utilities.ShowQuestDetails)
API.Define("QuestPlace", Utilities.QuestPlace)
API.Define("DungeonQuests", Utilities.DungeonQuests)
API.Define("QuestHowToGet", Utilities.QuestHowToGet)
