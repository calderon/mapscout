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
-- that roams) has no point worth a pin: its name and zones go instead
-- ("Infernal: Durotar, The Barrens and 14 more").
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

-- The message for a result found around areas: its name and zones, or nil
-- when it isn't one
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
	return (entry.name or "?") .. ": " .. zones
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

-- The message for a place: link (when there is one), name and where it is
function Share.TextFor(place)
	local map = ns.MapPlace(place.mapID)
	local where = L.SHARE_WHERE:format(map and (map.zoneName or map.name) or "?", place.x * 100, place.y * 100)
	local text = (place.name or "?") .. " " .. where
	local link = Share.Link(place.mapID, place.x, place.y)
	return link and (link .. " " .. text) or text
end

-- The message for a result, or nil when it has no place
function Share.Text(result)
	local areas = Share.AreasText(result)
	if areas then
		return areas
	end
	local place = Share.PlaceOf(result)
	return place and Share.TextFor(place) or nil
end

-- Sends a result's place to a channel (target: who, for a whisper)
function Share.Send(result, channel, target)
	local areas = Share.AreasText(result)
	local place = Share.PlaceOf(result)
	if not ((areas or place) and SendChatMessage) then
		return false
	end
	local text = areas or Share.TextFor(place)
	if not pcall(SendChatMessage, text, channel, nil, target) and channel == "INSTANCE_CHAT" then
		channel = "BATTLEGROUND" -- older clients
		pcall(SendChatMessage, text, channel)
	end
	ns.Print(L.SHARE_SENT:format(areas and (result.item.entry.name or "?") or place.name or "?"))
	if areas then
		return true -- no place sent: other addons (Bridge's stops) aren't told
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
	IsAvailable = function(result)
		return Share.PlaceOf(result) ~= nil
	end,
	Submenu = Share.Channels, -- empty (no channel now): the action is hidden
})
