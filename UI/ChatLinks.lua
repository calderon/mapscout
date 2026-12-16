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
--   * "[MapScout: name]" another player with MapScout shared (UI/Share.lua,
--     #561): a link of ours (mapscout:key:name), made by a chat filter; a
--     plain click opens that result's card (the key comes in an addon
--     message on the same channel; without one, the name is searched for).
--     Shift-click puts the bracket text in the chat box.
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

-- Shared results ([MapScout: name], #561) --------------------------------------

ChatLinks.COLOR = "ff71d5ff" -- the links' blue
ChatLinks.MAX_TOLD = 50 -- keys remembered from addon messages (the newest)
ChatLinks.CHAT_EVENTS = {
	"CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID",
	"CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING", "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
	"CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM", "CHAT_MSG_CHANNEL",
}

-- Which result each player's "[MapScout: name]" is: [player .. "\n" .. name] = key
local told, toldOrder = {}, {}

local function playerOf(name)
	return (tostring(name or ""):gsub("%-.*$", "")) -- "Thrall-Forever": "Thrall"
end

-- A player shared a result: its key, for the line with its name
function ChatLinks.Tell(player, name, key)
	if type(key) ~= "string" or key == "" or not name then
		return
	end
	local id = playerOf(player) .. "\n" .. name
	if not told[id] then
		toldOrder[#toldOrder + 1] = id
		if #toldOrder > ChatLinks.MAX_TOLD then
			told[table.remove(toldOrder, 1)] = nil
		end
	end
	told[id] = key
end

-- A text in a link's data: no ":" nor "|" ("%3A")
local function encode(text)
	return (tostring(text or ""):gsub("[^%w _.%-]", function(c)
		return ("%%%02X"):format(c:byte())
	end))
end

local function decode(text)
	return (tostring(text or ""):gsub("%%(%x%x)", function(hex)
		return string.char(tonumber(hex, 16))
	end))
end

-- A chat line with each "[MapScout: name]" made a link of ours (the key a
-- player told for it, if any)
function ChatLinks.Linkify(text, player)
	if type(text) ~= "string" or not text:find("[" .. ns.Share.MARKER .. ": ", 1, true) then
		return text
	end
	return (text:gsub("%[" .. ns.Share.MARKER .. ": ([^%]|]+)%]", function(name)
		local key = told[playerOf(player) .. "\n" .. name] or ""
		return ("|c%s|Hmapscout:%s:%s|h[%s: %s]|h|r"):format(ChatLinks.COLOR, encode(key), encode(name),
			ns.Share.MARKER, name)
	end))
end

-- A link of ours: the result's key (nil when none was told) and its name
function ChatLinks.ParseShared(link)
	local key, name = tostring(link or ""):match("^mapscout:([^:]*):(.*)$")
	if not key then
		return nil
	end
	key = decode(key)
	return key ~= "" and key or nil, decode(name)
end

-- A shared result clicked: its card (a quest's window), its name in the box;
-- with no key, or one not found here, the search for its name
function ChatLinks.ShowShared(key, name)
	ChatLinks.WithMap(function()
		local item = key and ns.Index.Find(key)
		if not item then
			searchFor(name or "")
			return
		end
		local result = { item = item }
		searchFor(item.entry.name or name or "")
		if type(item.entry.questID) == "number" then
			ns.QuestDetails.Show(result)
		elseif ns.ResultDetails and ns.ResultDetails.Open then
			ns.ResultDetails.Open(result)
		end
	end)
end

-- A click on a link of ours; true when it was one. Shift-click (or the
-- player's "put in chat" key) puts its text in the chat box.
function ChatLinks.OnShared(link)
	local key, name = ChatLinks.ParseShared(link)
	if not name then
		return false
	end
	if IsModifiedClick and IsModifiedClick("CHATLINK") then
		if ChatEdit_InsertLink then
			ChatEdit_InsertLink(ns.Share.Marked(name))
		end
		return true
	end
	ChatLinks.ShowShared(key, name)
	return true
end

local function filter(_, _, text, player, ...)
	local linked = ChatLinks.Linkify(text, player)
	if linked == text then
		return false
	end
	return false, linked, player, ...
end

if ChatFrame_AddMessageEventFilter then
	for _, event in ipairs(ChatLinks.CHAT_EVENTS) do
		ChatFrame_AddMessageEventFilter(event, filter)
	end
end
if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
	C_ChatInfo.RegisterAddonMessagePrefix(ns.Share.PREFIX)
end
ns.RegisterEvent("CHAT_MSG_ADDON", "ChatLinks", function(_, prefix, message, _, sender)
	if prefix ~= ns.Share.PREFIX or type(message) ~= "string" then
		return
	end
	local kind, key, name = message:match("^(%a+)\t([^\t]*)\t(.*)$")
	if kind == "share" then
		ChatLinks.Tell(sender, name, key)
	end
end)

-- Our links' clicks: the game's link handlers where it has them (Forever:
-- Questie's way), else heard with the others in ChatLinks.OnLink
ChatLinks.handled = false
if LinkUtil and LinkUtil.RegisterLinkHandler and LinkProcessorResponse then
	LinkUtil.RegisterLinkHandler("mapscout", function(link)
		ChatLinks.OnShared(link)
		return LinkProcessorResponse.Handled
	end)
	ChatLinks.handled = true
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
	if type(link) == "string" and link:find("^mapscout:") then
		return not ChatLinks.handled and ChatLinks.OnShared(link) -- a link of ours: any click
	end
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
