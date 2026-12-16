-- MapScout: events other addons can follow.
--   MapScoutAPI:RegisterCallback(owner, event, fn) -> true/false
--   MapScoutAPI:UnregisterCallback(owner [, event])
-- One function per owner and event (registering again replaces it), as in
-- Bridge's API. fn(event, ...) runs through API.SafeCall: an error in another
-- addon is reported and never breaks MapScout or the other listeners.
-- Tables handed to listeners are copies: changing them changes nothing here.
--
-- Events:
--   RESULT_HOVER (result)  the mouse (or the keyboard's selection) is on a
--                          result of the list; result is a copy of its entry
--                          plus provider and key
--   RESULT_LEAVE (result)  it left that result (another one, the list closed)
--   RESULT_CHOSEN (result) the player picked a result (click, Enter, Alt+number,
--                          a recent search) and MapScout went there
--   RESULT_SHARED (result, place, channel, target) the player shared a result
--                          with "Share with" (UI/Share.lua) and the chat
--                          message went out: place = { name, mapID, x, y },
--                          what was sent (a result at many places: the one
--                          nearest to the player); channel as SendChatMessage's
--                          ("PARTY", "GUILD", "WHISPER"...), target the player
--                          whispered (nil otherwise)
--   PROVIDER_TOGGLED (id, enabled) a provider was turned on or off (by the
--                          player, or off after failing), after READY: the
--                          ones turned on at login aren't told one by one
--   READY ()               MapScout is ready (saved data loaded, the calls
--                          queued before login done), once per session at
--                          login; registered later, MapScoutAPI:IsReady()
--                          already says true

local _, ns = ...
local API = ns.API

local Callbacks = {}
ns.Callbacks = Callbacks

Callbacks.EVENTS = {
	RESULT_HOVER = true,
	RESULT_LEAVE = true,
	RESULT_CHOSEN = true,
	RESULT_SHARED = true,
	PROVIDER_TOGGLED = true,
	READY = true,
	MAP_SHOWN = true, -- the world map opened (UI/Map.lua tells it, #426)
	MAP_HIDDEN = true,
}

local started = false -- READY told: from then on, providers turned on/off are told

local listeners = {} -- event -> list of { owner, fn }, in the order they came

-- What other addons get of a result of the list (events, actions): its
-- entry's fields plus provider and key; a source row (an item's vendor or
-- drop) also says source = true and has parent, the item's. Shallow: what is
-- handed out is copied again (Callbacks.Fire, API/Actions.lua).
function ns.PublicResult(result)
	local item = result.item
	local copy = {}
	for k, v in pairs(item.entry) do
		copy[k] = v
	end
	-- what it shares with others of its kind (a metatable's, #556) too
	local meta = getmetatable(item.entry)
	if meta and type(meta.__index) == "table" then
		for k, v in pairs(meta.__index) do
			if copy[k] == nil then
				copy[k] = v
			end
		end
	end
	copy.provider, copy.key = item.provider, item.key
	-- a subtitle worked out when shown (#419): other addons get the text
	if copy.describe then
		copy.subtitle, copy.subtitlePrefix = ns.Subtitle(item.entry), ns.SubtitlePrefix(item.entry)
		copy.describe = nil
	end
	if result.parent then
		copy.source = true
		copy.parent = ns.PublicResult(result.parent)
	end
	return copy
end

local function find(list, owner)
	for i, listener in ipairs(list) do
		if listener.owner == owner then
			return i
		end
	end
end

function Callbacks.Register(owner, event, fn)
	if owner == nil or not Callbacks.EVENTS[event] or type(fn) ~= "function" then
		return false
	end
	local list = listeners[event] or {}
	listeners[event] = list
	local i = find(list, owner)
	if i then
		list[i].fn = fn
	else
		list[#list + 1] = { owner = owner, fn = fn }
	end
	return true
end

function Callbacks.Unregister(owner, event)
	for name, list in pairs(listeners) do
		if event == nil or event == name then
			local i = find(list, owner)
			if i then
				table.remove(list, i)
			end
		end
	end
end

-- Is anyone listening? (so nothing is copied for nobody)
function Callbacks.Has(event)
	local list = listeners[event]
	return list ~= nil and #list > 0
end

-- Tells every listener of event; tables in the arguments are copied for each
function Callbacks.Fire(event, ...)
	local list = listeners[event]
	if not list or #list == 0 then
		return
	end
	local n = select("#", ...)
	local args = { ... }
	-- A listener that unregisters while being told doesn't skip the next one
	local copy = {}
	for i, listener in ipairs(list) do
		copy[i] = listener
	end
	for _, listener in ipairs(copy) do
		local given = {}
		for i = 1, n do
			given[i] = type(args[i]) == "table" and ns.CopyTable(args[i]) or args[i]
		end
		API.SafeCall(listener.fn, event, unpack(given, 1, n))
	end
end

-- MapScout is ready (API.Start): READY, and from then on PROVIDER_TOGGLED
function Callbacks.Ready()
	if started then
		return
	end
	started = true
	Callbacks.Fire("READY")
end

if ns.Registry then
	ns.Registry.Listen(function(what, id, enabled, how)
		if what == "toggled" and started and how ~= "login" then
			Callbacks.Fire("PROVIDER_TOGGLED", id, enabled == true)
		end
	end)
end

API.Define("RegisterCallback", Callbacks.Register)
API.Define("UnregisterCallback", Callbacks.Unregister)
