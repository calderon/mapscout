-- MapScout: drawing a place on the map, while hovering a result and after
-- clicking it.
-- A pulsing marker on the point, if it falls inside the open map (also from a
-- sub-map: a Forjaz mailbox shows on the Eastern Kingdoms map), and nothing
-- else: the map never changes on hover, only on click.
-- An NPC who walks a route has no exact point: its route is drawn instead
-- (the part on the open map), or, when the route isn't known, a big soft
-- circle without the pin.
-- Something that may be at any of several spots (a mining vein, an herb) has
-- all of them drawn as small pulsing dots (its own icon when it has one,
-- spotIcon), without the pin.
-- Something found over areas (a creature) has each area's outline drawn as a
-- closed golden line, and its single points as dots, without the pin (a
-- point with an icon of its own, an item's vendor, drawn with that icon).
-- A result with areaColor (a creature: red if it attacks on sight, yellow if
-- it only fights back, #302) has its outlines in that colour and its single
-- points as round dots of it.
-- Two layers, each with its own frames: the clicked result (pinned) stays on
-- the map until another one is clicked or the search is cleared, redrawn on
-- each map it falls in; it pulses for a few seconds, then stays still. The
-- hovered result is drawn instead of it, pulsing (the pinned one hides while
-- another result is hovered, even one off the open map, to cut the noise),
-- and goes away with the mouse.
-- The marker is MapScout's own frame hung on the map's canvas (as Bridge's
-- pins), so it follows zoom and panning, and keeps its size on screen.
-- ns.Preview.Show(place) / Hide() (hover) and Pin(place) / Unpin() (click)
-- are the only way in: the results list uses them, and so will the API that
-- lets other addons highlight places.

local _, ns = ...
local L = ns.L

local Preview = {}
ns.Preview = Preview

Preview.SIZE = 24 -- marker size on screen
Preview.GLOW_SIZE = 64
Preview.PIN_ATLAS = "Waypoint-MapPin-Untracked"
Preview.PIN_TEXTURE = "Interface\\Minimap\\MiniMap-TrackingBorder"
Preview.GLOW_TEXTURE = "Interface\\Cooldown\\ping4"
Preview.ROAM_SIZE = 140 -- the soft circle of an NPC that roams with no known route
Preview.ROUTE_THICKNESS = 3 -- route lines, on screen
Preview.SPOT_SIZE = 16 -- the dots of a result with spots, on screen
Preview.SPOT_TEXTURE = "Interface\\Cooldown\\star4"
Preview.SPOT_ICON_SIZE = 14 -- a spot drawn with the result's own icon (spotIcon)
-- The glow around a spot with an icon of its own (a vendor's coin): the
-- game's highlighted action button border, golden, behind the icon (over it,
-- it washed the coin white): only its luminous rim shows around the icon
Preview.SPOT_MARK_TEXTURE = "Interface\\Buttons\\UI-ActionButton-Border"
Preview.SPOT_MARK_SIZE = 28
Preview.SPOT_MARK_COLOR = { 1, 0.75, 0.1 }
Preview.PIN_PULSE = 3 -- seconds a clicked result pulses before it stays still
Preview.LINE_COLOR = { 1, 0.82, 0 } -- the game's gold
-- The round dot of a result with areaColor: a white disc tinted, over a
-- darker one a bit bigger, so it shows on any ground
Preview.DOT_TEXTURE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
Preview.DOT_SIZE = 10
Preview.DOT_BORDER = 3

-- The two layers: frames made when first needed (marker, route, spots,
-- areas), the frame names, whether they pulse, and the place drawn.
-- The hover layer keeps the frame names it always had.
local layers = {
	pin = { names = { marker = "MapScoutPinnedMarker", route = "MapScoutPinnedRoute",
		spots = "MapScoutPinnedSpots", areas = "MapScoutPinnedAreas" }, above = 0 },
	hover = { names = { marker = "MapScoutPreviewMarker", route = "MapScoutPreviewRoute",
		spots = "MapScoutPreviewSpots", areas = "MapScoutPreviewAreas" }, above = 10, pulsing = true },
}
local FRAMES = { "marker", "route", "spots", "areas" }

-- Where a point of some map is on the open map (kept here for existing callers)
Preview.PositionOnMap = function(...)
	return ns.PositionOnMap(...)
end

local function canvas()
	return WorldMapFrame and WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas()
end

-- Over the map's pins; the hover layer over the pinned one
local function frameLevel(layer, target)
	return math.min(math.max(target:GetFrameLevel() + 1500, 9000), 9980) + layer.above
end

local function createMarker(parent, name)
	local frame = CreateFrame("Frame", name, parent)
	frame:SetSize(Preview.SIZE, Preview.SIZE)
	frame:EnableMouse(false) -- the map under it keeps working

	local glow = frame:CreateTexture(nil, "BACKGROUND")
	glow:SetTexture(Preview.GLOW_TEXTURE)
	glow:SetBlendMode("ADD")
	glow:SetSize(Preview.GLOW_SIZE, Preview.GLOW_SIZE)
	glow:SetPoint("CENTER")
	glow:SetVertexColor(1, 0.82, 0)

	-- The game's waypoint diamond, centred on the point like the halo
	local pin = frame:CreateTexture(nil, "ARTWORK")
	pin:SetSize(Preview.SIZE, Preview.SIZE)
	pin:SetPoint("CENTER")
	if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(Preview.PIN_ATLAS) then
		pin:SetAtlas(Preview.PIN_ATLAS)
	else
		pin:SetTexture(Preview.PIN_TEXTURE)
	end

	local pulse = glow:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local alpha = pulse:CreateAnimation("Alpha")
	alpha:SetFromAlpha(0.25)
	alpha:SetToAlpha(1)
	alpha:SetDuration(0.6)
	local scale = pulse:CreateAnimation("Scale")
	scale:SetScaleFrom(0.7, 0.7)
	scale:SetScaleTo(1.1, 1.1)
	scale:SetDuration(0.6)

	frame.Glow, frame.Pin, frame.Pulse = glow, pin, pulse
	frame:Hide()
	return frame
end

-- Lines of a route on the open map: { x1, y1, x2, y2 } per segment whose two
-- ends are on it (0-1 of the open map). A path that leaves the map is cut.
function Preview.RouteSegments(route, openMapID)
	local segments = {}
	for _, path in ipairs(route or {}) do
		local points = path.points or {}
		local lastX, lastY
		for i = 1, #points - 1, 2 do
			local x, y = ns.PositionOnMap(path.mapID, points[i], points[i + 1], openMapID)
			if x and lastX then
				segments[#segments + 1] = { lastX, lastY, x, y }
			end
			lastX, lastY = x, y
		end
	end
	return segments
end

-- A frame of lines on the canvas (route, outlines; also the spots): its
-- lines are drawn in a frame scaled like the marker, so they keep their
-- thickness on screen
local function createRouteFrame(parent, name)
	local frame = CreateFrame("Frame", name, parent)
	frame:EnableMouse(false)
	frame.lines = {}
	local pulse = frame:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local alpha = pulse:CreateAnimation("Alpha")
	alpha:SetFromAlpha(0.55)
	alpha:SetToAlpha(1)
	alpha:SetDuration(0.8)
	frame.Pulse = pulse
	frame:Hide()
	return frame
end

-- The frame `kind` of a layer, made once
local function layerFrame(layer, kind, target)
	local frame = layer[kind]
	if not frame then
		if kind == "marker" then
			frame = createMarker(target, layer.names.marker)
		else
			frame = createRouteFrame(target, layer.names[kind])
			if kind == "spots" then
				frame.dots = {}
			end
		end
		layer[kind] = frame
	end
	return frame
end

-- Shows a layer's frame, pulsing or still as the layer is. A pulse already
-- playing goes on: drawing again (the map zooms many times in a row after
-- opening another map) must not start it over.
local function showFrame(layer, frame)
	frame:Show()
	if layer.drawing then
		layer.drawing[frame] = true
	end
	if not layer.pulsing then
		frame.Pulse:Stop() -- back to full light and size
	elseif not frame.Pulse:IsPlaying() then
		frame.Pulse:Play()
	end
end

-- Line i of a frame of lines (a dark border under a golden line), made once
local function frameLine(frame, i)
	local line = frame.lines[i]
	if not line then
		local border = frame:CreateLine(nil, "BORDER")
		border:SetColorTexture(0, 0, 0, 0.6)
		border:SetThickness(Preview.ROUTE_THICKNESS + 2)
		local gold = frame:CreateLine(nil, "ARTWORK")
		gold:SetColorTexture(1, 0.82, 0, 1)
		gold:SetThickness(Preview.ROUTE_THICKNESS)
		line = { border, gold }
		frame.lines[i] = line
	end
	return line
end

local function canvasScaleOf()
	local scale = WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale() or 1
	if not scale or scale <= 0 then
		scale = 1
	end
	return scale
end

-- Puts a layer's frame over the whole canvas, scaled so that what it draws
-- keeps its size on screen. Returns its width and height.
local function coverCanvas(layer, frame, target)
	frame:SetParent(target)
	local scale = canvasScaleOf()
	local width, height = target:GetWidth() * scale, target:GetHeight() * scale
	frame:SetScale(1 / scale) -- same size on screen at any zoom
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", target, "TOPLEFT", 0, 0)
	frame:SetSize(width, height)
	frame:SetFrameLevel(frameLevel(layer, target))
	return width, height
end

-- Draws segments (Preview.RouteSegments) in a frame of lines on the canvas,
-- golden or in color ({ r, g, b })
local function drawLines(layer, frame, target, segments, color)
	local width, height = coverCanvas(layer, frame, target)
	local r, g, b = unpack(color or Preview.LINE_COLOR)
	for i, segment in ipairs(segments) do
		local line = frameLine(frame, i)
		line[2]:SetColorTexture(r, g, b, 1)
		for _, each in ipairs(line) do
			each:SetStartPoint("TOPLEFT", frame, segment[1] * width, -segment[2] * height)
			each:SetEndPoint("TOPLEFT", frame, segment[3] * width, -segment[4] * height)
			each:Show()
		end
	end
	for i = #segments + 1, #frame.lines do
		for _, line in ipairs(frame.lines[i]) do
			line:Hide()
		end
	end
	showFrame(layer, frame)
end

-- Draws a route (or outlines, kind "areas") on the canvas, golden or in
-- color. Returns true if some of it is on the open map.
local function showRoute(layer, target, route, openMapID, kind, color)
	local segments = Preview.RouteSegments(route, openMapID)
	if #segments == 0 then
		return false
	end
	drawLines(layer, layerFrame(layer, kind or "route", target), target, segments, color)
	return true
end

-- An area list ({ { mapID, points = { x1, y1, ... } } }) split in two: its
-- outlines (at least 3 points) as closed paths, for RouteSegments, and its
-- single points (fewer than 3), as spots
function Preview.SplitAreas(areas)
	local outlines, points = {}, {}
	for _, area in ipairs(areas or {}) do
		local list = area.points or {}
		if #list >= 6 then
			local closed = {}
			for i, value in ipairs(list) do
				closed[i] = value
			end
			closed[#closed + 1], closed[#closed + 2] = list[1], list[2]
			outlines[#outlines + 1] = { mapID = area.mapID, points = closed }
		else
			points[#points + 1] = area
		end
	end
	return outlines, points
end

-- Where the spots of a result are on the open map: { x, y, icon } (0-1) per
-- spot that falls inside it; icon: the spot's own (a vendor's coin), if any
function Preview.SpotPositions(spots, openMapID)
	local list = {}
	for _, spot in ipairs(spots or {}) do
		local points = spot.points or {}
		for i = 1, #points - 1, 2 do
			local x, y = ns.PositionOnMap(spot.mapID, points[i], points[i + 1], openMapID)
			if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
				list[#list + 1] = { x, y, spot.icon }
			end
		end
	end
	return list
end

-- Dot i of a spots frame, made once, drawn as the result's own icon or,
-- without one, a round dot of color or a golden star. marked: a spot with an
-- icon of its own (an item's vendor), with a golden glow around it so it
-- stands out among the map's other icons. Returns the textures to show.
local function spotDot(frame, i, icon, marked, color)
	local dot = frame.dots[i]
	if not dot then
		dot = { frame:CreateTexture(nil, "ARTWORK") }
		frame.dots[i] = dot
	end
	local texture = dot[1]
	if color and not icon then
		texture:SetTexture(Preview.DOT_TEXTURE)
		texture:SetBlendMode("BLEND")
		texture:SetVertexColor(unpack(color))
		texture:SetSize(Preview.DOT_SIZE, Preview.DOT_SIZE)
		if not dot[3] then
			dot[3] = frame:CreateTexture(nil, "BORDER")
			dot[3]:SetTexture(Preview.DOT_TEXTURE)
			dot[3]:SetVertexColor(0, 0, 0, 0.7)
			dot[3]:SetSize(Preview.DOT_SIZE + Preview.DOT_BORDER, Preview.DOT_SIZE + Preview.DOT_BORDER)
		end
		if dot[2] then
			dot[2]:Hide()
		end
		return { dot[3], texture }
	end
	if dot[3] then
		dot[3]:Hide()
	end
	if icon then
		texture:SetTexture(icon)
		texture:SetBlendMode("BLEND")
		texture:SetVertexColor(1, 1, 1)
		texture:SetSize(Preview.SPOT_ICON_SIZE, Preview.SPOT_ICON_SIZE)
	else
		texture:SetTexture(Preview.SPOT_TEXTURE)
		texture:SetBlendMode("ADD")
		texture:SetVertexColor(1, 0.82, 0)
		texture:SetSize(Preview.SPOT_SIZE, Preview.SPOT_SIZE)
	end
	if not marked then
		if dot[2] then
			dot[2]:Hide()
		end
		return { texture }
	end
	if not dot[2] then
		dot[2] = frame:CreateTexture(nil, "BACKGROUND")
		dot[2]:SetTexture(Preview.SPOT_MARK_TEXTURE)
		dot[2]:SetBlendMode("ADD")
		dot[2]:SetVertexColor(unpack(Preview.SPOT_MARK_COLOR))
		dot[2]:SetSize(Preview.SPOT_MARK_SIZE, Preview.SPOT_MARK_SIZE)
	end
	return { dot[2], texture }
end

-- Draws every spot on the canvas (color: round dots of it, for the spots
-- without an icon). Returns true if some are on the open map.
local function showSpots(layer, target, spots, openMapID, icon, color)
	local positions = Preview.SpotPositions(spots, openMapID)
	if #positions == 0 then
		return false
	end
	local frame = layerFrame(layer, "spots", target)
	local width, height = coverCanvas(layer, frame, target)
	for i, position in ipairs(positions) do
		for _, texture in ipairs(spotDot(frame, i, position[3] or icon, position[3] ~= nil, color)) do
			texture:ClearAllPoints()
			texture:SetPoint("CENTER", frame, "TOPLEFT", position[1] * width, -position[2] * height)
			texture:Show()
		end
	end
	for i = #positions + 1, #frame.dots do
		for _, texture in pairs(frame.dots[i]) do -- [2] may be missing while [3] is there
			texture:Hide()
		end
	end
	showFrame(layer, frame)
	return true
end

-- Draws the marker on a point of the open map
local function showMarker(layer, target, place, x, y)
	local marker = layerFrame(layer, "marker", target)
	marker:SetParent(target)
	local canvasScale = canvasScaleOf()
	marker:SetScale(1 / canvasScale) -- same size on screen at any zoom
	marker:ClearAllPoints()
	marker:SetPoint("CENTER", target, "TOPLEFT", x * target:GetWidth() * canvasScale,
		-y * target:GetHeight() * canvasScale)
	marker:SetFrameLevel(frameLevel(layer, target))
	-- Roaming with no known route: somewhere around here, not on this spot
	local roams = (place.roams or place.route) and true or false
	local glowSize = roams and Preview.ROAM_SIZE or Preview.GLOW_SIZE
	marker.Glow:SetSize(glowSize, glowSize)
	marker.Pin:SetShown(not roams)
	showFrame(layer, marker)
	return roams
end

-- Hides what a layer draws (it keeps its place), but for the frames in keep
local function clear(layer, keep)
	for _, kind in ipairs(FRAMES) do
		local frame = layer[kind]
		if frame and not (keep and keep[frame]) then
			frame.Pulse:Stop()
			frame:Hide()
		end
	end
	if not keep then
		layer.shown = nil
	end
end

-- Draws a place { mapID, x, y } in a layer, if it is on the open map: its
-- route when it has one, a big soft circle when it roams with no known
-- route, else the marker on the point. Returns what was drawn (a table), or
-- nil when it isn't on this map.
local function draw(layer, place)
	local target = canvas()
	if not (target and place) then
		clear(layer)
		return nil
	end
	layer.drawing = {} -- the frames shown this time; the others are hidden after
	local openMapID = ns.Map.GetMapID()
	local shown
	local areas = place.areas
	if ns.SourcesOf(place) then
		areas = ns.PlacesOf(place) -- an item: the places of all its sources, worked out now (#384)
	end
	if areas then
		local outlines, points = Preview.SplitAreas(areas)
		local drawn = showRoute(layer, target, outlines, openMapID, "areas", place.areaColor)
		drawn = (#points > 0 and showSpots(layer, target, points, openMapID, place.spotIcon, place.areaColor)) or drawn
		-- none on this map: no pin, as if it were only there
		shown = drawn and { mapID = place.mapID, x = place.x, y = place.y, areas = true } or nil
	elseif place.spots then
		-- none on this map: no pin on one of them, as if it were there
		shown = showSpots(layer, target, place.spots, openMapID, place.spotIcon)
			and { mapID = place.mapID, x = place.x, y = place.y, spots = true } or nil
	elseif place.points then
		-- a route's stops (#327): each one as a spot, none on this map: no pin
		shown = showSpots(layer, target, ns.PointsAsSpots(place.points), openMapID, place.spotIcon)
			and { mapID = place.mapID, x = place.x, y = place.y, spots = true } or nil
	elseif place.route and showRoute(layer, target, place.route, openMapID) then
		shown = { mapID = place.mapID, x = place.x, y = place.y, route = true }
	else
		local x, y = Preview.PositionOnMap(place.mapID, place.x, place.y, openMapID)
		if x then
			local roams = showMarker(layer, target, place, x, y)
			shown = { mapID = place.mapID, x = place.x, y = place.y, onMap = { x, y }, roams = roams or nil }
		end
	end
	clear(layer, layer.drawing)
	layer.drawing = nil
	layer.shown = shown
	return shown
end

-- What is drawn: the hovered place, else the pinned one
local function update()
	Preview.shown = layers.hover.shown or layers.pin.shown
	Preview.pinned = layers.pin.place
end

-- The pinned place hides while another one is hovered, and comes back after
local function syncPin()
	local pin = layers.pin
	if layers.hover.place then
		clear(pin) -- keeps its place
	elseif pin.place then
		draw(pin, pin.place)
	end
end

-- The same place? (the same entry, or one built again with the same data,
-- as coordinates are on each search). A result with areas or spots is not
-- the same place as one of its points unfolded, though they share the name
-- and the first point (#301: hovering the result drew nothing while that
-- point was pinned).
local function shapeOf(place)
	return (place.areas and "areas") or (place.spots and "spots") or (place.points and "points") or "point"
end

function Preview.SamePlace(a, b)
	return a ~= nil and b ~= nil and (a == b or (a.name == b.name and a.mapID == b.mapID
		and a.x == b.x and a.y == b.y and shapeOf(a) == shapeOf(b)))
end

-- Shows a hovered place instead of the pinned one, pulsing; the pinned place
-- itself isn't drawn twice. Returns true when something is shown.
function Preview.Show(place)
	if Preview.SamePlace(place, layers.pin.place) then
		Preview.Hide()
		return layers.pin.shown ~= nil
	end
	layers.hover.place = place
	draw(layers.hover, place)
	syncPin()
	update()
	return layers.hover.shown ~= nil
end

-- The hovered place shown now, or nil
function Preview.HoverPlace()
	return layers.hover.place
end

-- Hides the hovered place; the pinned one comes back
function Preview.Hide()
	local hovering = layers.hover.place
	layers.hover.place = nil
	clear(layers.hover)
	if hovering then
		syncPin()
	end
	update()
end

-- Keeps a clicked place on the map (instead of the one before): it pulses
-- for PIN_PULSE seconds, then stays still. Returns true when it is on the
-- open map.
function Preview.Pin(place)
	local layer = layers.pin
	layer.place, layer.pulsing = place, true
	local token = {}
	layer.token = token
	C_Timer.After(Preview.PIN_PULSE, function()
		if layer.token == token then
			layer.pulsing = nil
			for _, kind in ipairs(FRAMES) do
				if layer[kind] then
					layer[kind].Pulse:Stop() -- back to full light and size
				end
			end
		end
	end)
	draw(layer, place)
	local shown = layer.shown ~= nil
	syncPin()
	update()
	return shown
end

-- Forgets the clicked place
function Preview.Unpin()
	local layer = layers.pin
	layer.place, layer.pulsing, layer.token = nil, nil, nil
	clear(layer)
	update()
end

-- Draws both layers again for the open map (another map, another zoom)
function Preview.Redraw()
	local hover = layers.hover
	if hover.place then
		draw(hover, hover.place)
	else
		clear(hover)
	end
	if layers.pin.place then
		syncPin()
	else
		clear(layers.pin)
	end
	update()
end

-- Whether a list of spots or areas is on more than one map
function Preview.OnSeveralMaps(spots)
	local first
	for _, spot in ipairs(spots or {}) do
		first = first or spot.mapID
		if spot.mapID ~= first then
			return true
		end
	end
	return false
end

-- The tooltip of a result: name, subtitle, place and coordinates, distance.
function Preview.FillTooltip(tooltip, result, subtitle, distance)
	local entry = result.item.entry
	tooltip:SetText(entry.name, 1, 1, 1)
	if subtitle and subtitle ~= "" then
		tooltip:AddLine(subtitle, 0.8, 0.8, 0.8, true) -- wraps: a long one must not run off the screen
	end
	-- the zone of its point; not for one at places on several maps (an item
	-- sold all over: its subtitle names them, its first one means nothing)
	local place = not ns.Preview.OnSeveralMaps(entry.spots or entry.areas or ns.PointsAsSpots(entry.points))
		and ns.MapPlace(entry.mapID) or nil
	if place then
		local where = place.continentName and (place.zoneName .. " › " .. place.continentName) or place.zoneName
		if place.name ~= place.zoneName then
			where = place.name .. ", " .. where
		end
		tooltip:AddLine(where, 1, 0.82, 0)
	end
	if entry.spots then
		tooltip:AddLine(L.PREVIEW_SPOTS, 0.7, 0.7, 0.7, true) -- any of them, not that it is there now
	elseif entry.areas then
		tooltip:AddLine(L.PREVIEW_AREAS, 0.7, 0.7, 0.7, true) -- found around there, not at a point
	elseif entry.x and entry.y and not entry.points then -- a route's stops: its subtitle says it
		tooltip:AddLine(L.PREVIEW_COORDS:format(entry.x * 100, entry.y * 100), 0.7, 0.7, 0.7)
	end
	if distance then
		tooltip:AddLine(L.PREVIEW_DISTANCE:format(distance), 0.7, 0.7, 0.7)
	end
	-- Extra lines from the provider (#137 adds more sources)
	for _, line in ipairs(type(entry.details) == "table" and entry.details or {}) do
		tooltip:AddLine(line, 0.6, 0.8, 1, true)
	end
	-- Lines the provider works out when the tooltip shows (a book: whether the
	-- player has it, #390)
	if type(entry.moreTooltip) == "function" then
		ns.API.SafeCall(entry.moreTooltip, tooltip, entry)
	end
end

-- The map closes: nothing is drawn, the pinned place is kept for next time.
-- Another map or zoom: the pinned place is drawn again where it falls.
ns.Map.Listen(function(what)
	if what == "hidden" then
		Preview.Hide()
		clear(layers.pin)
		update()
	elseif what == "mapChanged" then
		Preview.Hide()
		Preview.Redraw()
	elseif what == "zoomed" then
		Preview.Redraw()
	end
end)
