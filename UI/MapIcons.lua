-- MapScout: MapScout's own icons on the world map (#187).
-- A layer of icons for the map being shown, filled by sources (services,
-- trainers, quests… each its own task of epic #186). Like the hover preview,
-- the icons are MapScout's own frames hung on the map's canvas: nothing is
-- added to Blizzard's pins, data providers or tables (no taint). They follow
-- zoom and panning and keep their size on screen.
-- Hovering an icon shows its tooltip (name, category, zone); clicking it goes
-- there, like clicking a result. Icons too close on screen to read become one
-- icon, whose tooltip lists all of them.
-- Fast: only the sources' icons of the open map are asked for, once per map
-- (kept until a source changes); zooming only places them again.
--
-- ns.MapIcons.AddSource(id, fn): fn(mapID) returns the index items
-- (ns.Index.Items) to draw on that map, or nil. RemoveSource(id) and
-- Refresh() (a source's icons changed) draw the open map again.

local _, ns = ...
local L = ns.L

local MapIcons = {}
ns.MapIcons = MapIcons

MapIcons.SIZE = 16 -- icon size on screen
MapIcons.MERGE = 12 -- icons closer than this on screen become one
MapIcons.MAX_TOOLTIP = 8 -- names listed in the tooltip of a merged icon
MapIcons.DEFAULT_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

local sources, order = {}, {} -- id -> fn; ids in the order they were added
local cache = {} -- mapID -> { item, ... } (what the sources gave for it)
local frame -- the layer over the canvas, made when first needed
local buttons = {} -- the icons, made when first needed and reused

-- Pure helpers (tested) ----------------------------------------------------------

-- Groups points { x, y } (on screen) closer than `merge` to the first point
-- of a group. Points come by priority: the first of a group is the one drawn.
-- A grid of cells as big as `merge` keeps it fast: a point only looks at the
-- groups in its cell and the 8 around it. Returns { { point, ... }, ... }.
function MapIcons.Cluster(points, merge)
	local groups, cells = {}, {}
	local floor = math.floor
	local limit = merge * merge
	for _, point in ipairs(points) do
		local cx, cy = floor(point[1] / merge), floor(point[2] / merge)
		local found
		for dx = -1, 1 do
			for dy = -1, 1 do
				for _, group in ipairs(cells[(cx + dx) .. ":" .. (cy + dy)] or {}) do
					local first = group[1]
					local ex, ey = first[1] - point[1], first[2] - point[2]
					if not found and ex * ex + ey * ey < limit then
						found = group
					end
				end
			end
		end
		if found then
			found[#found + 1] = point
		else
			found = { point }
			groups[#groups + 1] = found
			local key = cx .. ":" .. cy
			cells[key] = cells[key] or {}
			table.insert(cells[key], found)
		end
	end
	return groups
end

-- The icons of a map from every source, each item once (two sources may give
-- the same one), in the sources' order
function MapIcons.Collect(mapID)
	local list, seen = {}, {}
	for _, id in ipairs(order) do
		local ok, items = ns.API.SafeCall(sources[id], mapID)
		if ok and type(items) == "table" then
			for _, item in ipairs(items) do
				if not seen[item] then
					seen[item] = true
					list[#list + 1] = item
				end
			end
		end
	end
	return list
end

-- Sources -----------------------------------------------------------------------

local redraw -- defined below

function MapIcons.AddSource(id, fn)
	assert(type(fn) == "function", "fn must be a function")
	if not sources[id] then
		order[#order + 1] = id
	end
	sources[id] = fn
	MapIcons.Refresh()
end

function MapIcons.RemoveSource(id)
	if not sources[id] then
		return
	end
	sources[id] = nil
	for i, other in ipairs(order) do
		if other == id then
			table.remove(order, i)
			break
		end
	end
	MapIcons.Refresh()
end

-- A source's icons changed: asked again for each map
function MapIcons.Refresh()
	cache = {}
	redraw()
end

-- Drawing ------------------------------------------------------------------------

local function canvas()
	return WorldMapFrame and WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas()
end

local function canvasScale()
	local scale = WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale() or 1
	if not scale or scale <= 0 then
		scale = 1
	end
	return scale
end

local function setIcon(texture, icon)
	if type(icon) == "string" and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(icon) then
		texture:SetAtlas(icon)
	else
		texture:SetTexture(icon)
	end
end

local function iconOf(item)
	local record = ns.Registry.Get(item.provider)
	return item.entry.icon or (record and record.spec.icon) or MapIcons.DEFAULT_ICON
end

-- The tooltip of an icon: its first item as a result's tooltip, then the
-- names of the others at the same spot
local function showTooltip(button)
	local group = button.group
	if not group then
		return
	end
	local first = group[1].item
	GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
	ns.Preview.FillTooltip(GameTooltip, { item = first }, ns.Results.CategoryName(first))
	if #group > 1 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(L.MAPICONS_ALSO_HERE, 1, 0.82, 0)
		for i = 2, math.min(#group, MapIcons.MAX_TOOLTIP + 1) do
			GameTooltip:AddLine(group[i].item.entry.name, 1, 1, 1)
		end
		if #group > MapIcons.MAX_TOOLTIP + 1 then
			GameTooltip:AddLine(L.RESULTS_MORE_SOURCES:format(#group - MapIcons.MAX_TOOLTIP - 1), 0.7, 0.7, 0.7)
		end
	end
	GameTooltip:Show()
end

local function createButton(i)
	local button = CreateFrame("Button", nil, frame)
	button:SetSize(MapIcons.SIZE, MapIcons.SIZE)
	button.Icon = button:CreateTexture(nil, "ARTWORK")
	button.Icon:SetAllPoints()
	button.Highlight = button:CreateTexture(nil, "HIGHLIGHT")
	button.Highlight:SetAllPoints()
	button.Highlight:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
	button.Highlight:SetBlendMode("ADD")
	button:RegisterForClicks("LeftButtonUp")
	button:SetScript("OnEnter", showTooltip)
	button:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	-- Click: go there, as clicking the result (its name is the history's text)
	button:SetScript("OnClick", function(self)
		local item = self.group and self.group[1].item
		if item then
			ns.Waypoint.Go({ item = item }, item.entry.name)
		end
	end)
	buttons[i] = button
	return button
end

local function hideFrom(first)
	for i = first, #buttons do
		buttons[i]:Hide()
		buttons[i].group = nil
	end
end

-- Draws the icons of the open map again (another map, zoom, a source changed)
redraw = function()
	local target = canvas()
	local mapID = ns.Map.GetMapID()
	if not (target and mapID and ns.Map.IsShown()) or #order == 0 then
		if frame then
			frame:Hide()
		end
		return
	end
	local items = cache[mapID]
	if not items then
		items = MapIcons.Collect(mapID)
		cache[mapID] = items
	end
	if not frame then
		frame = CreateFrame("Frame", "MapScoutMapIcons", target)
		frame:EnableMouse(false) -- only the icons take the mouse
	end
	-- Over the whole canvas, scaled so that icons keep their size on screen;
	-- under the hover preview, which is drawn over everything
	local scale = canvasScale()
	local width, height = target:GetWidth() * scale, target:GetHeight() * scale
	frame:SetParent(target)
	frame:SetScale(1 / scale)
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", target, "TOPLEFT", 0, 0)
	frame:SetSize(width, height)
	frame:SetFrameLevel(math.min(math.max(target:GetFrameLevel() + 1400, 8800), 8900))

	local points = {}
	for _, item in ipairs(items) do
		local entry = item.entry
		local x, y = ns.PositionOnMap(entry.mapID, entry.x, entry.y, mapID)
		if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
			points[#points + 1] = { x * width, y * height, item = item }
		end
	end
	local groups = MapIcons.Cluster(points, MapIcons.MERGE)
	for i, group in ipairs(groups) do
		local button = buttons[i] or createButton(i)
		button.group = group
		setIcon(button.Icon, iconOf(group[1].item))
		button:ClearAllPoints()
		button:SetPoint("CENTER", frame, "TOPLEFT", group[1][1], -group[1][2])
		button:Show()
	end
	hideFrom(#groups + 1)
	frame:Show()
	MapIcons.shown = #groups -- for /ms debug icons and the tests
end

ns.Map.Listen(function(what)
	if what == "hidden" then
		if frame then
			frame:Hide()
		end
	elseif what == "mapChanged" or what == "zoomed" or what == "resized" or what == "shown" then
		redraw()
	end
end)

-- /ms debug icons <provider>|off: draws a provider's results as icons ------------

do
	local byMap -- mapID -> items of the provider shown

	local function debugSource(mapID)
		return byMap and byMap[mapID]
	end

	ns.RegisterDebug("icons", function(args)
		local providerID = args and args:match("^(%S+)")
		if not providerID or providerID == "off" then
			byMap = nil
			MapIcons.RemoveSource("debug")
			ns.Print(L.DEBUG_ICONS_OFF)
			return
		end
		byMap = {}
		local count = 0
		for _, item in ipairs(ns.Index.Items(providerID)) do
			local entry = item.entry
			if entry.mapID and entry.x and entry.y then
				byMap[entry.mapID] = byMap[entry.mapID] or {}
				table.insert(byMap[entry.mapID], item)
				count = count + 1
			end
		end
		MapIcons.AddSource("debug", debugSource)
		ns.Print(L.DEBUG_ICONS_RESULT:format(count, providerID, MapIcons.shown or 0))
	end, L.DEBUG_ICONS)
end
