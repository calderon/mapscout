-- MapScout: report a problem. Addons can't reach the internet, so /ms bug
-- and the options' button open the copy window (UI/CopyWindow.lua) with a
-- report to paste in a "Bug report" issue on GitHub, and that page's address.
-- The report is in English (it is read by MapScout's developers) and has:
-- MapScout's and the data pack's versions, the game's build, flavor and
-- language, the map where the player is, what the client can't do, the other addons MapScout works with,
-- the providers that are off, the options changed from their defaults, and
-- the last MapScout errors of the session (Core/Errors.lua).
-- It has no names: not of the character, guild or realm (any that slipped
-- into an error message is replaced), nor the searches, aliases or favorites
-- (only how many).

local _, ns = ...
local L = ns.L

local Report = {}
ns.Report = Report

Report.URL = "https://github.com/calderon/mapscout/issues/new?template=bug.yml"

-- Other addons MapScout works with (or that change the map), by folder
Report.ADDONS = { "Bridge", "TomTom", "QuestieDB", "MapScout_QuestieDB", "Questie", "GatherMate2", "GatherMate2_Data", "MapScout_GatherMate2", "BagBrother", "MapScout_Inventory", "Auctionator", "MapScout_Auction", "BugGrabber" }

-- Pure part: from the facts to the text ----------------------------------------

local function sortedKeys(t)
	local keys = {}
	for key in pairs(t) do
		keys[#keys + 1] = key
	end
	table.sort(keys, function(a, b)
		return tostring(a) < tostring(b)
	end)
	return keys
end

-- The values of saved that differ from defaults, as "path = value", sorted.
-- Reads only what is really saved (rawget), not the defaults read through.
function Report.Changed(saved, defaults, prefix, out)
	out = out or {}
	if type(saved) ~= "table" then
		return out
	end
	defaults = type(defaults) == "table" and defaults or {}
	for _, key in ipairs(sortedKeys(saved)) do
		local value, default = rawget(saved, key), defaults[key]
		local path = prefix and (prefix .. "." .. tostring(key)) or tostring(key)
		if type(value) == "table" then
			Report.Changed(value, default, path, out)
		elseif value ~= default then
			out[#out + 1] = path .. " = " .. tostring(value)
		end
	end
	return out
end

local function isWordByte(byte)
	return byte and (byte >= 128 or string.char(byte):match("[%w_]") ~= nil)
end

-- Replaces each name in text (whole words only, as written) with "<what>"
-- names: { { "Iggy", "<player>" }, { "Forever Realm", "<realm>" }, ... }
function Report.Scrub(text, names)
	for _, pair in ipairs(names) do
		local name, replacement = pair[1], pair[2]
		if type(name) == "string" and #name >= 2 then
			local parts, init = {}, 1
			while true do
				local first, last = text:find(name, init, true)
				if not first then
					break
				end
				if isWordByte(text:byte(first - 1)) or isWordByte(text:byte(last + 1)) then
					parts[#parts + 1] = text:sub(init, last) -- part of a longer word
				else
					parts[#parts + 1] = text:sub(init, first - 1) .. replacement
				end
				init = last + 1
			end
			parts[#parts + 1] = text:sub(init)
			text = table.concat(parts)
		end
	end
	-- a player's GUID also says who they are
	return (text:gsub("Player%-%d+%-%x+", "Player-<guid>"))
end

local function listOr(items, none)
	return #items > 0 and table.concat(items, ", ") or none
end

-- facts (see Report.Facts) -> the report's text
function Report.Format(facts)
	local lines = { "MapScout problem report" }
	local function add(label, value)
		lines[#lines + 1] = label .. ": " .. tostring(value)
	end
	add("MapScout", facts.version or "?")
	add("Data pack", facts.pack and (facts.pack.name .. " " .. (facts.pack.version or "not found")) or "not installed")
	add("Game", ("%s (%s), %s, interface %s, %s"):format(tostring(facts.gameVersion), tostring(facts.build),
		tostring(facts.flavor), tostring(facts.interface), tostring(facts.locale)))
	add("Map", facts.map or "?")
	add("Client can't", listOr(facts.missing or {}, "-"))
	add("Other addons", listOr(facts.addons or {}, "none"))
	add("Providers", ("%d on"):format(facts.providersOn or 0)
		.. (#(facts.providersOff or {}) > 0 and ("; off: " .. table.concat(facts.providersOff, ", ")) or ""))
	add("Changed options", listOr(facts.changed or {}, "none"))
	add("Saved", ("%d aliases, %d hidden, %d favorites"):format(facts.aliases or 0, facts.hidden or 0, facts.favorites or 0))
	add("Contributing", facts.contributing and "on" or "off")
	local errors = facts.errors or {}
	if #errors == 0 then
		add("Errors this session", "none")
	else
		add("Errors this session", ("%d, newest last"):format(#errors))
		for i, err in ipairs(errors) do
			lines[#lines + 1] = ("%d.%s %s"):format(i, err.count > 1 and (" (x" .. err.count .. ")") or "", err.message)
			for _, line in ipairs(err.stack or {}) do
				lines[#lines + 1] = "    " .. line
			end
		end
	end
	return Report.Scrub(table.concat(lines, "\n"), facts.names or {})
end

-- What the game says: the facts for Report.Format -------------------------------

local function pass(ok, ...)
	if ok then
		return ...
	end
end

-- Calls a game function that may not exist or may fail: its results, or nil
local function call(fn, ...)
	if type(fn) == "function" then
		return pass(pcall(fn, ...))
	end
end

local function count(t)
	local n = 0
	for _ in pairs(t or {}) do
		n = n + 1
	end
	return n
end

local function otherAddons()
	local addons = C_AddOns or {}
	local found = {}
	for _, name in ipairs(Report.ADDONS) do
		if call(addons.IsAddOnLoaded, name) then
			local version = call(addons.GetAddOnMetadata, name, "Version")
			found[#found + 1] = version and (name .. " " .. version) or name
		end
	end
	return found
end

local function providers()
	local on, off = 0, {}
	local options = ns.db and ns.db.options
	for _, record in ipairs(ns.Registry and ns.Registry.List() or {}) do
		if record.enabled then
			on = on + 1
		else
			local why = "default"
			if record.failed then
				why = "after errors"
			elseif options and rawget(options.providers, record.id) == false then
				why = "by the player"
			end
			off[#off + 1] = ("%s (%s)"):format(record.id, why)
		end
	end
	return on, off
end

local function missingCaps()
	local missing = {}
	local caps = ns.Caps or {}
	if caps.searchBox == false then
		missing[#missing + 1] = "searchBox"
	end
	for _, check in ipairs(ns.CAPS_CHECKS or {}) do
		if not caps[check[1]] then
			missing[#missing + 1] = check[1]
		end
	end
	return missing
end

local function errors()
	local list = ns.Errors and ns.Errors.List() or {}
	for _, err in ipairs(ns.Errors and ns.Errors.FromBugGrabber() or {}) do
		list[#list + 1] = err
	end
	while #list > (ns.Errors and ns.Errors.MAX or 10) do
		table.remove(list, 1)
	end
	return list
end

-- Where the player is: "1453 Stormwind City" (the name in the game's language)
local function playerMap()
	local maps = C_Map or {}
	local mapID = call(maps.GetBestMapForUnit, "player")
	if not mapID then
		return nil
	end
	local info = call(maps.GetMapInfo, mapID)
	return info and info.name and (mapID .. " " .. info.name) or tostring(mapID)
end

-- Names that must not be in the report
local function names()
	local list = {}
	local player = call(rawget(_G, "UnitName"), "player")
	list[#list + 1] = { player, "<player>" }
	list[#list + 1] = { call(rawget(_G, "GetGuildInfo"), "player"), "<guild>" }
	local realm = call(rawget(_G, "GetRealmName"))
	list[#list + 1] = { realm, "<realm>" }
	if type(realm) == "string" then
		list[#list + 1] = { (realm:gsub("[%s%-]", "")), "<realm>" } -- as in "Name-Realm"
	end
	list[#list + 1] = { call(rawget(_G, "GetNormalizedRealmName")), "<realm>" }
	return list
end

function Report.Facts()
	local version, build, _, interface = call(GetBuildInfo)
	local db = ns.db or {}
	local pack = ns.Packs and ns.Packs.Info()
	local on, off = providers()
	return {
		version = ns.VERSION,
		pack = pack and { name = pack.addon, version = ns.Packs.Version() } or nil,
		gameVersion = version, build = build, interface = interface,
		flavor = ns.Caps and ns.Caps.flavor,
		locale = call(GetLocale),
		map = playerMap(),
		missing = missingCaps(),
		addons = otherAddons(),
		providersOn = on, providersOff = off,
		changed = ns.DB and Report.Changed(rawget(db, "options"), ns.DB.ACCOUNT_DEFAULTS.options) or {},
		aliases = count(rawget(db, "aliases")),
		hidden = count(rawget(db, "blacklist")),
		favorites = count(rawget(db, "favorites")),
		contributing = ns.Contribute and ns.Contribute.IsOn() or false,
		errors = errors(),
		names = names(),
	}
end

function Report.Text()
	return Report.Format(Report.Facts())
end

-- The window ---------------------------------------------------------------------

function Report.Open()
	ns.CopyWindow.Open({
		title = L.REPORT_TITLE,
		intro = L.REPORT_STEPS:format(ns.KeyName("CTRL")),
		text = Report.Text(),
		addressLabel = L.REPORT_ADDRESS,
		address = Report.URL,
	})
end

ns.RegisterCommand("bug", Report.Open, L.HELP_BUG)
