-- MapScout: other addons light up a result of the list, as a hover does.
--   MapScoutAPI:HighlightPlace(mapID, x, y [, opts]) -> true when a result
--     of the open list matches: its row is lit and its place shown on the map
--   MapScoutAPI:ClearHighlight()
-- opts.provider and opts.id: that provider's result (e.g. Bridge's own stop);
-- otherwise, or when it isn't in the list, the result nearest to the point
-- within opts.yards (Highlight.YARDS by default, Highlight.MAX_YARDS at most),
-- measured to its point or to the nearest of its spots (a vein, an herb).
-- Nothing is told to RESULT_HOVER listeners: only the player's own hover is.

local _, ns = ...
local API = ns.API

local Highlight = {}
ns.Highlight = Highlight

Highlight.YARDS = 10
Highlight.MAX_YARDS = 50

-- Yards from a point to an entry: to its own point or its nearest spot
local function yardsTo(entry, mapID, x, y)
	local best
	if entry.mapID and entry.x and entry.y then
		best = ns.Yards(mapID, x, y, entry.mapID, entry.x, entry.y)
	end
	local spots = entry.spots or ns.PointsAsSpots(entry.points)
	if spots then
		local _, _, _, yards = ns.NearestSpot(spots, mapID, x, y)
		if yards and (not best or yards < best) then
			best = yards
		end
	end
	return best
end

-- The index of the line (of the results list) that matches, or nil
function Highlight.Find(lines, mapID, x, y, opts)
	opts = type(opts) == "table" and opts or {}
	if opts.provider ~= nil and opts.id ~= nil then
		for i, line in ipairs(lines or {}) do
			local item = line.kind == "result" and not line.source and line.result.item
			if item and item.provider == opts.provider and tostring(item.entry.id) == tostring(opts.id) then
				return i
			end
		end
	end
	if type(mapID) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then
		return nil
	end
	local limit = math.min(tonumber(opts.yards) or Highlight.YARDS, Highlight.MAX_YARDS)
	local found, best
	for i, line in ipairs(lines or {}) do
		if line.kind == "result" then
			local yards = yardsTo(line.result.item.entry, mapID, x, y)
			if yards and yards <= limit and (not best or yards < best) then
				found, best = i, yards
			end
		end
	end
	return found
end

local function highlightPlace(mapID, x, y, opts)
	local Results = ns.Results
	if not (Results and Results.IsShown()) then
		return false
	end
	local i = Highlight.Find(Results.lines, mapID, x, y, opts)
	if not i then
		Results.ClearHighlight()
		return false
	end
	Results.Highlight(i)
	return true
end

local function clearHighlight()
	if ns.Results then
		ns.Results.ClearHighlight()
	end
end

API.Define("HighlightPlace", highlightPlace)
API.Define("ClearHighlight", clearHighlight)
