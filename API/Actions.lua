-- MapScout: other addons add actions to any result's right-click menu.
--   MapScoutAPI:RegisterResultAction(id, spec) -> true
--   MapScoutAPI:UnregisterResultAction(id)
-- spec:
--   text         string, or function(result) -> string (nil or "": hidden)
--   Run          function(result): what choosing it does
--   Submenu      function(result) -> { { text, Run = function(result) }, ... }:
--                a submenu instead of Run (hidden when it gives no entry)
--   IsAvailable  function(result) -> true to show it (shown when missing)
--   order        lower first (MapScout's "Go there" is 10; 100 by default)
--   provider     a provider's id: hidden while that provider is off
--   icon         a texture path, file ID or atlas name: on a result's card,
--                an early action (order 10 or less) is this icon in the top
--                bar, its text in the tooltip (MapScout's waypoint pin
--                without it)
-- result is a copy of the row's result (ns.PublicResult): its fields, provider
-- and key, and for a source row (an item's vendor) source and parent. Each of
-- your functions gets its own copy and runs safely (an error is reported,
-- never the menu). Registering an id again replaces it. A bad spec raises an
-- error to the addon that registered it.

local _, ns = ...
local API = ns.API

local Actions = {}
ns.Actions = Actions

local PREFIX = "addon:" -- other addons' ids never clash with MapScout's own

local function copy(result)
	return ns.CopyTable(ns.PublicResult(result))
end

local function check(id, spec)
	if type(id) ~= "string" or id == "" then
		error("RegisterResultAction: id must be a non-empty string", 3)
	end
	if type(spec) ~= "table" then
		error("RegisterResultAction: spec must be a table", 3)
	end
	if type(spec.text) ~= "string" and type(spec.text) ~= "function" then
		error("RegisterResultAction: spec.text must be a string or a function", 3)
	end
	if type(spec.Run) ~= "function" and type(spec.Submenu) ~= "function" then
		error("RegisterResultAction: spec needs Run or Submenu", 3)
	end
	if spec.IsAvailable ~= nil and type(spec.IsAvailable) ~= "function" then
		error("RegisterResultAction: spec.IsAvailable must be a function", 3)
	end
	if spec.provider ~= nil and type(spec.provider) ~= "string" then
		error("RegisterResultAction: spec.provider must be a provider's id", 3)
	end
	if spec.icon ~= nil and type(spec.icon) ~= "string" and type(spec.icon) ~= "number" then
		error("RegisterResultAction: spec.icon must be a texture path, file ID or atlas name", 3)
	end
end

function Actions.Register(id, spec)
	check(id, spec)
	local action = { id = PREFIX .. id, order = tonumber(spec.order), provider = spec.provider, icon = spec.icon }
	local text = spec.text
	if type(text) == "function" then
		action.text = function(result)
			return text(copy(result))
		end
	else
		action.text = text
	end
	if spec.IsAvailable then
		action.IsAvailable = function(result)
			return spec.IsAvailable(copy(result))
		end
	end
	if spec.Submenu then
		action.Submenu = function(result)
			local given = spec.Submenu(copy(result))
			if type(given) ~= "table" then
				return nil
			end
			local list = {}
			for _, each in ipairs(given) do
				if type(each) == "table" and type(each.Run) == "function" then
					local run = each.Run
					list[#list + 1] = { text = each.text, OnClick = function()
						run(copy(result))
					end }
				end
			end
			return list
		end
	else
		local run = spec.Run
		action.OnClick = function(result)
			run(copy(result))
		end
	end
	ns.Menu.Add(action)
	return true
end

function Actions.Unregister(id)
	if type(id) == "string" then
		ns.Menu.Remove(PREFIX .. id)
	end
end

API.Define("RegisterResultAction", function(id, spec)
	return Actions.Register(id, spec)
end)
API.Define("UnregisterResultAction", Actions.Unregister)
