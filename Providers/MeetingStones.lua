-- MapScout: meeting stones, the stones by dungeons that open the group finder
-- for them (built-in provider, through MapScoutAPI, #316).
--   @meetingstone (@roca)
-- Each result is named "Meeting Stone" in the player's language, with the
-- dungeons it serves as subtitle ("Deadmines") and as search words, with its
-- zone ("roca minas de la muerte", "roca paramos de poniente").
-- From the static data pack (Core/Packs.lua, category "meetingstones"),
-- recorded in the game (#315): where each stone stands and the group finder
-- activities it opens, named in every language from the client's table.
-- Every stone is for both factions. The pack is only loaded while this
-- provider is on, and let go when it is turned off.
-- Until our data covers the world, other sources (a connector) fill the gaps
-- through MeetingStones.SetExtra: a stone of ours replaces theirs there.

local _, ns = ...
local L = ns.L

local MeetingStones = {}
ns.MeetingStones = MeetingStones

MeetingStones.ICON = "Interface\\Icons\\INV_Misc_Rune_01"
MeetingStones.NEAR = 0.03 -- map units: another source's point this close to ours is the same stone

-- The names of these activities in the player's language (or in locale),
-- once each ({ "Deadmines" }); activities: { id, ... }; names: the pack's
-- activities
function MeetingStones.Dungeons(activities, names, locale)
	local list, seen = {}, {}
	locale = locale or GetLocale()
	for _, activity in ipairs(activities or {}) do
		local name = ns.LocalName(names and names[activity], locale)
		if name and not seen[name] then
			seen[name] = true
			list[#list + 1] = name
		end
	end
	return list
end

-- One result. dungeons: the names of the dungeons it serves (may be empty);
-- also: other names of them, only searched (English); keywords: the words of
-- every meeting stone (ns.Words, read once)
function MeetingStones.Entry(id, mapID, x, y, dungeons, keywords, also)
	local map = ns.MapPlace(mapID)
	local words = {}
	for _, word in ipairs(keywords or ns.Words("MEETING_STONE")) do
		words[#words + 1] = word
	end
	for _, list in ipairs({ dungeons or {}, also or {} }) do
		for _, dungeon in ipairs(list) do
			words[#words + 1] = dungeon:lower() -- "roca minas de la muerte"
		end
	end
	if map and map.name then
		words[#words + 1] = map.name:lower() -- "roca paramos de poniente"
	end
	local subtitle = dungeons and #dungeons > 0 and table.concat(dungeons, ", ") or (map and map.name) or nil
	return {
		id = id,
		name = L.MEETING_STONE,
		subtitle = subtitle,
		keywords = words,
		icon = MeetingStones.ICON,
		mapID = mapID,
		x = x,
		y = y,
	}
end

function MeetingStones.Entries(data)
	local entries = {}
	if not (data and data.maps) then
		return entries
	end
	local keywords = ns.Words("MEETING_STONE")
	for mapID, rows in pairs(data.maps) do
		for i, row in ipairs(rows) do
			entries[#entries + 1] = MeetingStones.Entry(("%d:%d"):format(mapID, i), mapID, row[2] / 10000,
				row[3] / 10000, MeetingStones.Dungeons(row[4], data.activities), keywords,
				MeetingStones.Dungeons(row[4], data.activities, "enUS"))
		end
	end
	table.sort(entries, function(a, b) return a.id < b.id end)
	return entries
end

-- Whether the pack has a stone at this point (on the same map, within NEAR):
-- there, our own data replaces other sources
function MeetingStones.Covers(data, mapID, x, y)
	for _, row in ipairs(data and data.maps and data.maps[mapID] or {}) do
		local dx, dy = row[2] / 10000 - x, row[3] / 10000 - y
		if dx * dx + dy * dy < MeetingStones.NEAR * MeetingStones.NEAR then
			return true
		end
	end
	return false
end

local provider
local own -- our pack's entries, while on
local extra = {} -- source -> its entries (MeetingStones.SetExtra)

local function push()
	if not (provider and provider:IsEnabled()) then
		return
	end
	-- the player's own records (#212) win over other sources at the same place
	provider:SetEntries(ns.JoinSources(own, extra, MeetingStones.NEAR), { frozen = true })
end

-- Entries from another source of ours (nil drops them), shown with the pack's
function MeetingStones.SetExtra(source, entries)
	extra[source] = entries
	push()
end

local aliases = ns.Words("MEETING_STONES")
ns.Registry.Trust("meetingstones") -- our own: only the quick checks in the game
provider = MapScoutAPI:RegisterProvider("meetingstones", {
	name = L.MEETING_STONES_NAME,
	description = L.MEETING_STONES_DESCRIPTION,
	icon = MeetingStones.ICON,
	filter = table.remove(aliases, 1), -- the main @ word (English, singular)
	filterAliases = aliases,
	OnEnable = function()
		own = MeetingStones.Entries((ns.Packs.Get("meetingstones")))
		push()
	end,
	OnDisable = function()
		own = nil
		ns.Packs.Release("meetingstones")
	end,
})
