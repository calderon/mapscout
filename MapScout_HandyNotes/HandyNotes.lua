-- MapScout HandyNotes: every pin of HandyNotes' plugins turned on there, by
-- its name, in MapScout's search (#84). HandyNotes (by Xinhuan) and its
-- plugins are read in the game through HandyNotes' own plugin interface
-- (HandyNotes.plugins[name]:GetNodes2), as HandyNotes itself draws them;
-- nothing is copied into MapScout.
-- A plugin gives each pin's place and icon, not its text: that is in the
-- tooltip it shows (its OnEnter). So each pin's tooltip is asked for once,
-- on an owner of ours out of sight, read and closed in the same frame (never
-- seen): its first line is the result's name, its second the subtitle.
-- One provider, "Map notes" (@note, @nota), with a category per plugin (its
-- toggle in MapScout's options), only the plugins turned on in HandyNotes
-- (and HandyNotes itself on). Only zones and dungeon maps are read (a
-- continent's pins are its zones'). A pin MapScout already finds (a result
-- of the same name within NEAR_YARDS, or any result within SAME_PLACE, from
-- any other kind of search turned on: ours first) is left out, and so are
-- ways out to another zone ("=> The Barrens"). A faction a plugin adds to a
-- name (" - Horde") is cut. A town's summary pin (its tooltip an indented
-- list of services) is left out too.
-- Built in steps when turned on and again a moment after HandyNotes tells
-- its maps to refresh (its UpdatePluginMap, hooked).

local _, ns = ...
local L = ns.L
local API = MapScoutAPI

local HN = {}
ns.HN = HN

HN.ID = "handynotes"
HN.NEAR_YARDS = 30 -- a result of the same name this close: the same place, already found
HN.SAME_PLACE = 15 -- any place of ours this close, whatever its name: the same place too ("Innkeeper" by our innkeeper)
HN.SAME_DOCK = 60 -- a dock, tower or pier of ours this close: the same one (a zeppelin tower is that big)
HN.DOCKS = "transport" -- MapScout's provider of docks and towers
HN.THROTTLE = 3 -- seconds after HandyNotes refreshes before building again
HN.START_DELAY = 8 -- seconds after login: MapScout's own results first (a pin they have is left out)
HN.ICON = "Interface\\Icons\\INV_Misc_Note_06"
HN.MAP_TYPES = { [3] = true, [4] = true } -- Zone, Dungeon (Enum.UIMapType)
HN.WORLD = 947 -- Azeroth: every map under it is read

local function handyNotes()
	local addon = rawget(_G, "HandyNotes")
	return type(addon) == "table" and type(addon.plugins) == "table" and addon or nil
end

-- The plugins turned on in HandyNotes: { { name, handler } }, by name
function HN.Plugins()
	local addon, list = handyNotes(), {}
	if not addon then
		return list
	end
	local profile = addon.db and addon.db.profile
	if profile and profile.enabled == false then
		return list
	end
	for name, handler in pairs(addon.plugins) do
		local on = not (profile and profile.enabledPlugins) or profile.enabledPlugins[name] ~= false
		if on and type(handler) == "table" and type(handler.GetNodes2) == "function" then
			list[#list + 1] = { name = name, handler = handler }
		end
	end
	table.sort(list, function(a, b) return a.name < b.name end)
	return list
end

-- A plugin's category id ("mapnotes_foreversolo") and its name in the options
function HN.Category(pluginName)
	local id = pluginName:lower():gsub("[^%w]+", "_")
	local name = pluginName == "HandyNotes" and L.HANDYNOTES_MINE or pluginName:gsub("_", " ")
	return id, name
end

-- The maps read: zones and dungeons under the world map
function HN.Maps()
	local maps = {}
	local children = C_Map and C_Map.GetMapChildrenInfo and C_Map.GetMapChildrenInfo(HN.WORLD, nil, true)
	for _, info in ipairs(children or {}) do
		if info.mapID and HN.MAP_TYPES[info.mapType] then
			maps[#maps + 1] = info.mapID
		end
	end
	table.sort(maps)
	return maps
end

-- A tooltip line without colours nor icons
function HN.Plain(text)
	if type(text) ~= "string" then
		return nil
	end
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
	text = text:gsub("^%s+", ""):gsub("%s+$", "")
	return text ~= "" and text or nil
end

-- A name without the faction a plugin adds to it ("Tabernero - Horda" ->
-- "Tabernero", "Zeppelin - Grom'gol - Horde (...)" too), in the player's
-- language (the game's own words)
function HN.WithoutFaction(name)
	for _, word in ipairs({ rawget(_G, "FACTION_HORDE") or "Horde", rawget(_G, "FACTION_ALLIANCE") or "Alliance" }) do
		local at = name:find(" - " .. word, 1, true)
		while at do
			local after = name:sub(at + 3 + #word, at + 3 + #word)
			if after == "" or after:find("[%s%p]") then -- the whole word, not "Hordamar"
				name = name:sub(1, at - 1) .. name:sub(at + 3 + #word)
				at = name:find(" - " .. word, 1, true)
			else
				at = name:find(" - " .. word, at + 1, true)
			end
		end
	end
	return (name:gsub("%s+$", ""))
end

-- A way out to another zone, as plugins mark them ("Path", subtitle
-- "=> The Barrens"): not something one searches for
function HN.IsWayOut(subtitle)
	return type(subtitle) == "string" and subtitle:find("^=>") ~= nil
end

-- A summary rather than a place: a tooltip whose next lines are an
-- indented list (a town's pin listing its services: "Innkeeper",
-- "  Stable Master", "  Repair"...). Each of those MapScout finds on its own.
function HN.IsSummary(lines)
	local indented = 0
	for i = 2, #lines do
		if type(lines[i]) == "string" and lines[i]:find("^%s+%S") then
			indented = indented + 1
		end
	end
	return indented >= 2
end

-- What a pin's tooltip says: its first line and its second, or nil. Asked
-- of the plugin on an owner of ours, out of sight, and closed at once.
local owner
function HN.Read(pluginName, handler, mapID, coord)
	if type(handler.OnEnter) ~= "function" or not GameTooltip then
		return nil
	end
	if not owner then
		owner = CreateFrame("Frame", nil, UIParent)
		owner:SetSize(1, 1)
		owner:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 200, -200) -- off the screen
	end
	owner.pluginName, owner.uiMapID, owner.coord = pluginName, mapID, coord
	GameTooltip:Hide()
	local ok = pcall(handler.OnEnter, owner, mapID, coord)
	local title, subtitle
	local count = ok and GameTooltip:NumLines() or 0
	if count > 0 then
		local lines = {}
		for i = 1, math.min(count, 8) do
			local line = _G["GameTooltipTextLeft" .. i]
			lines[i] = line and line:GetText() or ""
		end
		if not HN.IsSummary(lines) then
			title = HN.Plain(lines[1])
			subtitle = count > 1 and HN.Plain(lines[2]) or nil
		end
	end
	if type(handler.OnLeave) == "function" then
		pcall(handler.OnLeave, owner, mapID, coord)
	end
	GameTooltip:Hide()
	return title, subtitle
end

local function iconOf(iconpath)
	if type(iconpath) == "table" then
		iconpath = iconpath.icon
	end
	if type(iconpath) == "string" or type(iconpath) == "number" then
		return iconpath
	end
	return HN.ICON
end

local stats = {}

-- Every pin of one plugin on one map, as results (into list)
function HN.Pins(plugin, mapID, list, categoryID)
	local ok, iter, state, value = pcall(plugin.handler.GetNodes2, plugin.handler, mapID, false)
	if not ok or type(iter) ~= "function" then
		return
	end
	local count = 0
	while true do
		local okNext, coord, mapID2, iconpath = pcall(iter, state, value)
		if not okNext or coord == nil then
			break
		end
		value = coord
		count = count + 1
		if count > 2000 then -- a plugin that never ends: enough
			break
		end
		if type(coord) == "number" then
			local x, y = math.floor(coord / 10000) / 10000, (coord % 10000) / 10000
			local on = mapID2 or mapID
			stats.pins = (stats.pins or 0) + 1
			local title, subtitle = HN.Read(plugin.name, plugin.handler, on, coord)
			title = title and HN.WithoutFaction(title)
			if title and x > 0 and y > 0 and x < 1 and y < 1 and not HN.IsWayOut(subtitle) then
				if ns.HasNear(title, on, x, y, HN.NEAR_YARDS, HN.ID) or ns.ResultNear(on, x, y, HN.SAME_PLACE, HN.ID)
					or ns.ResultNear(on, x, y, HN.SAME_DOCK, HN.ID, HN.DOCKS) then
					stats.left = (stats.left or 0) + 1
				else
					list[#list + 1] = {
						id = ("%s:%d:%d"):format(categoryID, on, coord),
						name = title,
						subtitle = subtitle,
						category = categoryID,
						mapID = on,
						x = x,
						y = y,
						icon = iconOf(iconpath),
					}
				end
			end
		end
	end
end

local provider, job, timer
local known = {} -- category ids already added to the provider

function HN.Build()
	if timer then
		timer:Cancel()
		timer = nil
	end
	if not (provider and provider:IsEnabled()) then
		return
	end
	ns.StopSteps(job)
	job = ns.RunInSteps(function()
		local started = debugprofilestop()
		stats = { plugins = 0, maps = 0 }
		local plugins, maps, list, new = HN.Plugins(), HN.Maps(), {}, {}
		stats.plugins = #plugins
		for _, plugin in ipairs(plugins) do
			local categoryID, name = HN.Category(plugin.name)
			if not known[categoryID] then
				known[categoryID] = true
				new[#new + 1] = { id = categoryID, name = name }
			end
		end
		if #new > 0 then
			API:AddCategories(HN.ID, new)
		end
		for _, mapID in ipairs(maps) do
			stats.maps = stats.maps + 1
			for _, plugin in ipairs(plugins) do
				HN.Pins(plugin, mapID, list, (HN.Category(plugin.name)))
				ns.StepPause()
			end
		end
		API:WithOrigin(list, HN.ID)
		stats.results, stats.ms = #list, debugprofilestop() - started
		if provider:IsEnabled() then
			provider:SetEntries(list, { frozen = true })
		end
	end)
end

-- HandyNotes refreshed its maps (a plugin's pins changed): build again soon
local function refreshed()
	if provider and provider:IsEnabled() and not timer then
		timer = C_Timer.NewTimer(HN.THROTTLE, HN.Build)
	end
end

local addon = handyNotes()
if addon and type(addon.UpdatePluginMap) == "function" then
	hooksecurefunc(addon, "UpdatePluginMap", refreshed)
end

ns.RegisterDebug("handynotes", function()
	ns.Print(L.DEBUG_HANDYNOTES_RESULT:format(stats.plugins or 0, stats.maps or 0, stats.pins or 0, stats.left or 0,
		stats.results or 0, stats.ms or 0))
end, L.DEBUG_HANDYNOTES)

local aliases = {}
for _, list in ipairs({ ns.WORDS or {}, ns.WORDS_LOCAL or {} }) do
	for _, word in ipairs(list) do
		aliases[#aliases + 1] = word
	end
end

provider = API:RegisterProvider(HN.ID, {
	name = L.HANDYNOTES_NAME,
	description = L.HANDYNOTES_DESCRIPTION,
	icon = HN.ICON,
	filter = table.remove(aliases, 1), -- @note
	filterAliases = aliases,
	OnEnable = function()
		if HN.started then
			HN.Build()
		else
			HN.started = true
			C_Timer.After(HN.START_DELAY, HN.Build)
		end
	end,
	OnDisable = function()
		ns.StopSteps(job)
		job = nil
		if timer then
			timer:Cancel()
			timer = nil
		end
	end,
})
