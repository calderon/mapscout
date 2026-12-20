-- MapScout: "Share with", in a result's menu (UI/Menu.lua), as Bridge shares
-- its stops. A submenu with the channels the player can use now (party, raid,
-- battleground, guild, a whisper to the targeted player) sends at once the
-- game's map pin link for the place, its name and where it is:
-- "[Map pin] Ironforge Bank (Ironforge 30.0, 60.0)". With none of them, the
-- action isn't shown. Say and yell aren't offered: the game doesn't let an
-- addon send them outside instances.
-- The link: the game only gives it for its own pin, so the pin is set on the
-- place for a moment, its link read, and the pin left as it was (Bridge does
-- the same). Where the game can't give one, the text goes without it. A
-- result at many places (spots, areas) shares the one nearest to the player;
-- a source or point row, its own place. One found around areas (a creature
-- that roams) has no point worth a pin: its name and zones go instead.
-- What is sent (#561): the game's own link where there is one, which
-- everyone can use: an item's ("[Linen Cloth]", its tooltip) or a quest's
-- (level 0: the only one Forever keeps in every channel, as Questie found).
-- Anything else goes as "[MapScout: name]", with the pin for a place
-- ("[Map pin] [MapScout: Ironforge Bank]"; where it is in words only without
-- a pin) or the
-- zones for a roaming creature ("[MapScout: Infernal]: Durotar, The Barrens
-- and 14 more"); an addon message on the same channel tells which result it
-- is, and the receiver's MapScout makes it a link to its card
-- (UI/ChatLinks.lua). Without MapScout, it is text.
-- Other addons are told (RESULT_SHARED, API/Callbacks.lua) with the result,
-- the place sent, the channel and the target: so they can send their own
-- data along (Bridge: the place as a stop for whoever has Bridge).

local _, ns = ...
local L = ns.L

local Share = {}
ns.Share = Share

-- The place to share for a result: { name, mapID, x, y }, or nil when it has none
function Share.PlaceOf(result)
	local entry = result and result.item and result.item.entry
	if not (entry and entry.mapID and entry.x and entry.y) then
		return nil
	end
	if entry.spots or entry.areas then
		return ns.Waypoint.SpotFor(entry)
	end
	return { name = entry.name, mapID = entry.mapID, x = entry.x, y = entry.y }
end

Share.MAX_ZONES = 3 -- zones named in an areas' message, then "and N more"

Share.MARKER = "MapScout" -- "[MapScout: name]", as ChatLinks reads it
Share.PREFIX = "MapScout" -- the addon messages' prefix

-- A name as it goes between brackets: no "]" nor "|" (they would end the
-- brackets or start an escape)
function Share.Marked(name)
	return "[" .. Share.MARKER .. ": " .. (tostring(name or "?"):gsub("[%]|]", "")) .. "]"
end

-- The game's link of an item, or nil while the client hasn't it (asked for:
-- the next share has it)
function Share.ItemLink(itemID)
	local get = (C_Item and C_Item.GetItemInfo) or rawget(_G, "GetItemInfo")
	if get then
		local ok, _, link = pcall(get, itemID)
		if ok and type(link) == "string" and link:find("|Hitem:", 1, true) then
			return link
		end
	end
	if C_Item and C_Item.RequestLoadItemDataByID then
		pcall(C_Item.RequestLoadItemDataByID, itemID)
	end
	return nil
end

-- A quest's link: level 0, the one Forever keeps in every channel and colors
-- itself (Questie checked it in game; the client needs a color to send it)
function Share.QuestLink(questID, title)
	return ("|cffffff00|Hquest:%d:0|h[%s]|h|r"):format(questID, (tostring(title or "?"):gsub("[%]|]", "")))
end

-- A roaming creature's zones, "Durotar, The Barrens and 14 more", or nil
-- when it isn't one (found around areas)
function Share.AreasText(result)
	local entry = result and result.item and result.item.entry
	if not (entry and entry.areas and not entry.spots and ns.ResultDetails) then
		return nil
	end
	local names = {}
	for _, zone in ipairs(ns.ResultDetails.Zones(entry)) do
		names[#names + 1] = zone.zone
	end
	if #names == 0 then
		return nil
	end
	local shown = {}
	for i = 1, math.min(#names, Share.MAX_ZONES) do
		shown[i] = names[i]
	end
	local zones = table.concat(shown, ", ")
	if #names > Share.MAX_ZONES then
		zones = L.SHARE_MORE_ZONES:format(zones, #names - Share.MAX_ZONES)
	end
	return zones
end

-- The game's map pin link for a point, or nil. The player's own pin, if any,
-- is put back as it was.
function Share.Link(mapID, x, y)
	if not (C_Map and C_Map.SetUserWaypoint and C_Map.GetUserWaypointHyperlink and UiMapPoint) then
		return nil
	end
	local pinMap, px, py = ns.Waypoint.PinMap(mapID, x, y)
	if not pinMap then
		return nil
	end
	local previous = C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() and C_Map.GetUserWaypoint
		and C_Map.GetUserWaypoint()
	local link
	if pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(pinMap, px, py)) then
		local ok, got = pcall(C_Map.GetUserWaypointHyperlink)
		link = ok and type(got) == "string" and got ~= "" and got or nil
	end
	if previous then
		pcall(C_Map.SetUserWaypoint, previous)
	elseif C_Map.ClearUserWaypoint then
		pcall(C_Map.ClearUserWaypoint)
	end
	return link
end

-- The message for a place: the game's pin link and its name marked (the pin
-- says where, to everyone); without a pin, where it is in words
function Share.TextFor(place)
	local link = Share.Link(place.mapID, place.x, place.y)
	if link then
		return link .. " " .. Share.Marked(place.name)
	end
	local map = ns.MapPlace(place.mapID)
	local where = L.SHARE_WHERE:format(map and (map.zoneName or map.name) or "?", place.x * 100, place.y * 100)
	return Share.Marked(place.name) .. " " .. where
end

-- What to send for a result: the text, the name it shows, the result's key
-- when the text has "[MapScout: name]" (else nil), and the place when it has
-- a pin; nil when there is nothing to send
function Share.Message(result)
	local item = result and result.item
	local entry = item and item.entry
	if not entry then
		return nil
	end
	if type(entry.questID) == "number" and entry.name then
		return Share.QuestLink(entry.questID, entry.name), entry.name
	end
	if item.provider == "items" and type(entry.id) == "number" then
		local link = Share.ItemLink(entry.id)
		if link then
			return link, entry.name
		end
	end
	local areas = Share.AreasText(result)
	if areas then
		return Share.Marked(entry.name) .. ": " .. areas, entry.name, item.key
	end
	local place = Share.PlaceOf(result)
	if place then
		return Share.TextFor(place), place.name, item.key, place
	end
	if item.provider == "items" and entry.name then -- an item whose link isn't loaded yet
		return Share.Marked(entry.name), entry.name, item.key
	end
	return nil
end

-- The message for a result, or nil when there is none
function Share.Text(result)
	return (Share.Message(result))
end

-- Whether a result can be shared
function Share.CanShare(result)
	local item = result and result.item
	local entry = item and item.entry
	if not entry then
		return false
	end
	return type(entry.questID) == "number" or (item.provider == "items" and type(entry.id) == "number")
		or Share.AreasText(result) ~= nil or Share.PlaceOf(result) ~= nil
end

-- Which result a "[MapScout: name]" is, to whoever has MapScout on that
-- channel: "share", key and name, tab-separated
local function tell(key, name, channel, target)
	local chat = C_ChatInfo
	if not (key and chat and chat.SendAddonMessage) then
		return
	end
	pcall(chat.SendAddonMessage, Share.PREFIX, ("share\t%s\t%s"):format(key, name or ""), channel, target)
	if ns.ChatLinks and ns.ChatLinks.Tell and UnitName then
		ns.ChatLinks.Tell(UnitName("player"), name, key) -- our own line too
	end
end

-- Sends a result to a channel (target: who, for a whisper)
function Share.Send(result, channel, target)
	local text, name, key, place = Share.Message(result)
	if not (text and SendChatMessage) then
		return false
	end
	tell(key, name, channel, target) -- before the line: it comes first
	if not pcall(SendChatMessage, text, channel, nil, target) and channel == "INSTANCE_CHAT" then
		channel = "BATTLEGROUND" -- older clients
		pcall(SendChatMessage, text, channel)
	end
	ns.Print(L.SHARE_SENT:format(name or "?"))
	-- other addons are told the result's place even when the line carries no
	-- pin (#103: a quest's giver, a roaming creature's nearest spot), as in
	-- 2.2: Bridge sends that place along as a stop
	place = place or Share.PlaceOf(result)
	if not place then
		return true -- no place at all: nothing to tell
	end
	if ns.Callbacks and ns.Callbacks.Has("RESULT_SHARED") then
		ns.Callbacks.Fire("RESULT_SHARED", ns.PublicResult(result),
			{ name = place.name, mapID = place.mapID, x = place.x, y = place.y }, channel, target)
	end
	return true
end

-- The channels the player can use now: { { text, OnClick }, ... }
function Share.Channels(result)
	local list = {}
	local function add(text, ok, channel, target)
		if ok then
			list[#list + 1] = { text = text, OnClick = function()
				Share.Send(result, channel, target)
			end }
		end
	end
	local inRaid = IsInRaid and IsInRaid() or false
	add(L.SHARE_PARTY, IsInGroup and IsInGroup() and not inRaid, "PARTY")
	add(L.SHARE_RAID, inRaid, "RAID")
	local instanceType
	if IsInInstance then
		instanceType = select(2, IsInInstance())
	end
	add(L.SHARE_BATTLEGROUND, instanceType == "pvp", "INSTANCE_CHAT")
	add(L.SHARE_GUILD, IsInGuild and IsInGuild(), "GUILD")
	-- a whisper to the targeted player (also the player themselves)
	local target = UnitIsPlayer and UnitIsPlayer("target") and GetUnitName and GetUnitName("target", true)
	if target then
		add(L.SHARE_WHISPER:format(Ambiguate and Ambiguate(target, "short") or target), true, "WHISPER", target)
	end
	return list
end

ns.Menu.Add({
	id = "share",
	order = 30,
	text = L.MENU_SHARE,
	IsAvailable = Share.CanShare,
	Submenu = Share.Channels, -- empty (no channel now): the action is hidden
})
