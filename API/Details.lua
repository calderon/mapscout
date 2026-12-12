-- MapScout: other addons add sections to any result's details card (#137,
-- UI/ResultDetails.lua).
--   MapScoutAPI:RegisterResultDetails(id, spec) -> true
--   MapScoutAPI:UnregisterResultDetails(id)
-- spec:
--   title        the section's heading (a string)
--   Lines        function(result) -> { "line", ... }: the section's lines
--                (nil or none: the section is left out for that result)
--   IsAvailable  function(result) -> true to add it (added when missing)
--   order        lower first; 100 by default
-- result is a copy, as for actions (API/Actions.lua). Your functions run
-- safely: one that errors is reported and its section left out, never the
-- card. Registering an id again replaces it. A bad spec raises an error to
-- the addon that registered it.

local _, ns = ...
local API = ns.API

local Details = {}
ns.Details = Details

local list = {} -- { id, title, Lines, IsAvailable, order }, sorted by order then id

local function check(id, spec)
	if type(id) ~= "string" or id == "" then
		error("RegisterResultDetails: id must be a non-empty string", 3)
	end
	if type(spec) ~= "table" then
		error("RegisterResultDetails: spec must be a table", 3)
	end
	if type(spec.title) ~= "string" or spec.title == "" then
		error("RegisterResultDetails: spec.title must be a non-empty string", 3)
	end
	if type(spec.Lines) ~= "function" then
		error("RegisterResultDetails: spec.Lines must be a function", 3)
	end
	if spec.IsAvailable ~= nil and type(spec.IsAvailable) ~= "function" then
		error("RegisterResultDetails: spec.IsAvailable must be a function", 3)
	end
end

local function remove(id)
	for i, each in ipairs(list) do
		if each.id == id then
			table.remove(list, i)
			return
		end
	end
end

function Details.Register(id, spec)
	check(id, spec)
	remove(id)
	list[#list + 1] = { id = id, title = spec.title, Lines = spec.Lines, IsAvailable = spec.IsAvailable,
		order = tonumber(spec.order) or 100 }
	table.sort(list, function(a, b)
		if a.order ~= b.order then
			return a.order < b.order
		end
		return a.id < b.id
	end)
	return true
end

function Details.Unregister(id)
	if type(id) == "string" then
		remove(id)
	end
end

-- The sections other addons give a result: { { title, lines = { text, ... } }, ... }
function Details.For(result)
	local sections = {}
	for _, each in ipairs(list) do
		local ok, available = true, true
		if each.IsAvailable then
			ok, available = API.SafeCall(each.IsAvailable, ns.CopyTable(ns.PublicResult(result)))
		end
		if ok and available then
			local fine, lines = API.SafeCall(each.Lines, ns.CopyTable(ns.PublicResult(result)))
			if fine and type(lines) == "table" then
				local texts = {}
				for _, line in ipairs(lines) do
					if type(line) == "string" and line ~= "" then
						texts[#texts + 1] = line
					end
				end
				if #texts > 0 then
					sections[#sections + 1] = { title = each.title, lines = texts }
				end
			end
		end
	end
	return sections
end

API.Define("RegisterResultDetails", function(id, spec)
	return Details.Register(id, spec)
end)
API.Define("UnregisterResultDetails", Details.Unregister)
