-- MapScout: Alt-click a quest or item link in chat to open it in MapScout
-- (#507). Other players share links ("[24+] Assault on Fenris Isle",
-- "[Pattern: Fine Leather Gloves]"); the game only shows its tooltip.
--   * a quest link (quest:ID, or Questie's questie:ID): MapScout's quest window (UI/QuestWindow.lua,
--     #370) for that quest, in the log or not; with nothing known, it says
--     "No data yet" with the link's title
--   * an item link (item:ID): the search for that item ("@item Linen Cloth"),
--     whose result shows its sources; when MapScout knows no source of it,
--     a line in the chat says so instead of an empty map
--   * a map pin shared from MapScout ("Share with", worldmap:...): the card
--     of the result at that spot (a quest's window for a quest); with none
--     known there, only what the game does (the map at the pin)
-- Only with Alt down: a plain click, Shift-click (paste) and Ctrl-click
-- (dressing room) stay as the game does them. We listen to the game's
-- SetItemRef (its EventRegistry callback and a hook after it, whichever the
-- client fires), never replace it.
-- Both need the world map open (the quest window is beside it). When it is
-- closed: out of combat it is opened (OpenWorldMap, else ToggleWorldMap);
-- in combat a line asks the player to open it, and what was asked shows
-- when they do (while the map stays closed for at most PENDING seconds).

local _, ns = ...
local L = ns.L

local ChatLinks = {}
ns.ChatLinks = ChatLinks

ChatLinks.PENDING = 60 -- seconds a request waits for the map to open (in combat)

-- What a chat link is: "quest", ID, the title or name between its brackets
-- (nil when the text has none); "item", ID, name; "place", mapID, nil, x,
-- y (0-1) for a map pin (worldmap:mapID:x:y, 0-10000); nil for any other
-- link.
-- link: "quest:123:24", Questie's "questie:123:Player-…" (it rewrites quest
-- links in chat, checked 15/12/2026) or "item:2589::::"; text: the whole hyperlink
-- ("|cff..|Hquest:123:24|h[Assault on Fenris Isle]|h|r"), or nil
function ChatLinks.Parse(link, text)
	if type(link) ~= "string" then
		return nil
	end
	local kind, id = link:match("^(%a+):(%d+)")
	local questie = kind == "questie" -- Questie writes quest links its own way (questie:ID:player)
	if questie then
		kind = "quest"
	end
	if kind == "worldmap" then -- a map pin ("Share with", #64): its map and point (0-10000)
		local mapID, x, y = link:match("^worldmap:(%d+):(%d+):(%d+)")
		if not mapID then
			return nil
		end
		return "place", tonumber(mapID), nil, tonumber(x) / 10000, tonumber(y) / 10000
	end
	if kind ~= "quest" and kind ~= "item" then
		return nil
	end
	local name = type(text) == "string" and text:match("|h%[(.-)%]|h") or nil
	if name and kind == "quest" then
		name = name:gsub("^%[%d+%+?%]%s*", "") -- "[24+] Assault…" in some clients: the title alone
		if questie then
			name = name:gsub("%s*%([^()]*%)$", "") -- and Questie's "(Complete)" after it
		end
	end
	return kind, tonumber(id), name ~= "" and name or nil
end

-- Whether a click is ours: Alt down, and neither Shift nor Ctrl (the game's)
function ChatLinks.IsOurs(alt, shift, ctrl)
	return alt == true and not shift and not ctrl
end

-- The result of a provider that has this quest (its questID), so the window
-- gets its actions (go to its giver...); nil when none has it
function ChatLinks.QuestResult(questID)
	for _, record in ipairs(ns.Registry.List()) do
		if record.enabled then
			for _, item in ipairs(ns.Index.Items(record.id)) do
				if item.entry and item.entry.questID == questID then
					return { item = item }
				end
			end
		end
	end
	return nil
end

-- The search result of an item, or nil when MapScout knows no source of it
function ChatLinks.ItemResult(itemID)
	for _, item in ipairs(ns.Index.Items("items")) do
		if item.entry and item.entry.id == itemID then
			return item
		end
	end
	return nil
end

-- Runs fn with the world map open: now when it is; out of combat it opens
-- it first; in combat it asks the player to and waits (one request at a
-- time: the newest)
local pending, pendingAt

local function openMap()
	if type(OpenWorldMap) == "function" then
		OpenWorldMap()
	elseif type(ToggleWorldMap) == "function" then
		ToggleWorldMap()
	end
end

function ChatLinks.WithMap(fn)
	if ns.Map.IsShown() then
		fn()
		return
	end
	pending, pendingAt = fn, GetTime()
	if InCombatLockdown() then
		ns.Print(L.CHATLINK_OPEN_MAP)
		return
	end
	openMap() -- the map's OnShow runs what was asked (ns.Map.Listen below)
end

ns.Map.Listen(function(what)
	if what ~= "shown" or not pending then
		return
	end
	local fn, at = pending, pendingAt
	pending, pendingAt = nil, nil
	if GetTime() - at <= ChatLinks.PENDING then
		C_Timer.After(0, fn) -- after the map and its panels have shown
	end
end)

-- Puts a search in the box and runs it now, as if it had been typed (the
-- debounced search it starts is cancelled by running it)
local function searchFor(text)
	local box = ns.SearchBar.box
	if not box then
		return false
	end
	box:SetText(text)
	box:SetCursorPosition(#text)
	ns.SearchBar.Search()
	return true
end

-- The quest's window, with its title in the box: "Back" leads to the search
-- for that quest, not to what was there before
function ChatLinks.ShowQuest(questID, title)
	ChatLinks.WithMap(function()
		local inLog = ns.QuestDetails.InLog(questID)
		local info = inLog and ns.QuestInfo.FromLog(questID)
		info = info or ns.QuestInfo.Get(questID, title)
		-- a quest of the log no provider has as a result: one of its own, so
		-- the window gets the log's actions (track, share, abandon: #553)
		local result = ChatLinks.QuestResult(questID)
			or (inLog and { item = { entry = { id = questID, questID = questID, name = info.title } } }) or nil
		searchFor(info.title or title or "")
		ns.QuestWindow.Open(info, result)
	end)
end

function ChatLinks.ShowItem(itemID, name)
	local item = ChatLinks.ItemResult(itemID)
	if not item then
		ns.Print(L.CHATLINK_NO_ITEM:format(name or ("#" .. itemID)))
		return
	end
	ChatLinks.WithMap(function()
		-- a card open (a quest's, a result's) would hide the item's results
		if ns.QuestWindow.IsShown and ns.QuestWindow.IsShown() then
			ns.QuestWindow.Close()
		end
		if ns.ResultDetails and ns.ResultDetails.IsShown and ns.ResultDetails.IsShown() then
			ns.ResultDetails.Close()
		end
		searchFor("@" .. ns.Words("ITEMS")[1] .. " " .. item.entry.name)
	end)
end

ChatLinks.PLACE_YARDS = 20 -- a shared pin this close to a result is that result's
local logging -- /ms debug links: every link clicked, with its keys, and what a pin found

-- How far a point is from a result, in yards: from the nearest of its
-- places (spots, areas, sources' places: the same reckoning "Share with"
-- used to choose the point it sent) and from its own point. World
-- positions: a pin the game moved to the map above still matches. nil when
-- it can't be told (another continent, no place).
function ChatLinks.YardsTo(entry, mapID, x, y)
	local best
	local places = ns.PlacesOf(entry) or ns.PointsAsSpots(entry.points)
	if places then
		local _, _, _, yards = ns.NearestSpot(places, mapID, x, y)
		best = yards
	end
	if entry.mapID and entry.x and entry.y then
		local yards = ns.Yards(entry.mapID, entry.x, entry.y, mapID, x, y)
		if yards and (not best or yards < best) then
			best = yards
		end
	end
	return best
end

-- The result nearest to a point, within PLACE_YARDS, among the enabled
-- providers'. Results whose sources are only worked out when needed (#384)
-- are left out: thousands, and working them out costs.
function ChatLinks.ResultAt(mapID, x, y)
	local best, bestYards
	for _, record in ipairs(ns.Registry.List()) do
		if record.enabled then
			for _, item in ipairs(ns.Index.Items(record.id)) do
				local entry = item.entry
				if entry and not (entry.loadSources and not entry.sources) then
					local yards = ChatLinks.YardsTo(entry, mapID, x, y)
					if yards and yards <= ChatLinks.PLACE_YARDS and (not bestYards or yards < bestYards) then
						best, bestYards = item, yards
					end
				end
			end
		end
	end
	return best
end

-- A shared place: the card of the result there (a quest's window for a
-- quest), its name in the box; with none, nothing: the game's pin stays.
-- After the game's own handling of the pin (it opens the map there).
function ChatLinks.ShowPlace(mapID, x, y)
	C_Timer.After(0, function()
		local item = ChatLinks.ResultAt(mapID, x, y)
		if logging then
			ns.Print(L.DEBUG_LINKS_PLACE:format(mapID, x * 100, y * 100,
				item and (tostring(item.key) .. " " .. tostring(item.entry.name)) or "-"))
		end
		if not item then
			return
		end
		ChatLinks.WithMap(function()
			local result = { item = item }
			searchFor(item.entry.name or "")
			if type(item.entry.questID) == "number" then
				ns.QuestDetails.Show(result)
			elseif ns.ResultDetails and ns.ResultDetails.Open then
				ns.ResultDetails.Open(result)
			end
		end)
	end)
end

-- A link clicked in chat (the game's SetItemRef): ours only with Alt down.
-- Heard by both ways the client may have (its EventRegistry callback and a
-- hook after SetItemRef): one click is acted on once.
local last, lastAt

function ChatLinks.OnLink(link, text)
	local alt, shift, ctrl = IsAltKeyDown() and true or false, IsShiftKeyDown() and true or false,
		IsControlKeyDown() and true or false
	local now = GetTime()
	if link == last and lastAt == now then
		return false -- the same click, told the other way
	end
	last, lastAt = link, now
	if logging then
		ns.Print(L.DEBUG_LINKS_CLICK:format(tostring(link), tostring(alt), tostring(shift), tostring(ctrl)))
	end
	if not ChatLinks.IsOurs(alt, shift, ctrl) then
		return false
	end
	local kind, id, name, x, y = ChatLinks.Parse(link, text)
	if kind == "place" then
		ChatLinks.ShowPlace(id, x, y)
	elseif kind == "quest" then
		ChatLinks.ShowQuest(id, name)
	elseif kind == "item" then
		ChatLinks.ShowItem(id, name)
	else
		return false
	end
	return true
end

if EventRegistry and EventRegistry.RegisterCallback then
	EventRegistry:RegisterCallback("SetItemRef", function(_, link, text)
		ChatLinks.OnLink(link, text)
	end, ChatLinks)
end
if hooksecurefunc and type(_G.SetItemRef) == "function" then
	hooksecurefunc("SetItemRef", function(link, text)
		ChatLinks.OnLink(link, text)
	end)
end

ns.RegisterDebug("links", function()
	logging = not logging
	ns.Print(logging and L.DEBUG_LINKS_ON or L.DEBUG_LINKS_OFF)
end, L.DEBUG_LINKS)
