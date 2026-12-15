-- MapScout: drawing a place on the map, while hovering a result and after
-- clicking it.
-- A pulsing marker on the point, if it falls inside the open map (also from a
-- sub-map: a Forjaz mailbox shows on the Eastern Kingdoms map), and nothing
-- else: the map never changes on hover, only on click.
-- An NPC who walks a route has no exact point: its route is drawn instead
-- (the part on the open map), or, when the route isn't known, a big soft
-- circle without the pin.
-- Something that may be at any of several spots (a mining vein, an herb) has
-- all of them drawn as small still dots (its own icon when it has one,
-- spotIcon), without the pin.
-- Something found over areas (a creature) has each area drawn filled, see-
-- through, with a thin outline (#407: outlines alone, overlapping, could not
-- be read), and its single points as round dots, without the pin (a point
-- with an icon of its own, an item's vendor, drawn with that icon and a
-- glowing blue border).
-- Their colour (#407): a creature's (a result with levelColors, or an item's
-- source that is one) the game's difficulty colour of its level against the
-- player's (grey, green, yellow, orange, red; white when not known); any other
-- area (a chest's spawns) electric blue.
-- Two layers, each with its own frames: the clicked result (pinned) stays on
-- the map until another one is clicked or the search is cleared, redrawn on
-- each map it falls in; it pulses for a few seconds, then stays still. The
-- hovered result is drawn instead of it, pulsing (the pinned one hides while
-- another result is hovered, even one off the open map, to cut the noise),
-- and goes away with the mouse.
-- Points that are something named (#404: an item's vendor or chest, a vein,
-- a route's stop, the marker of a place) show a tooltip with its name and what
-- it is when the mouse is over them; a creature's areas and dots don't (their
-- result already says it). They only feel the mouse moving: clicks go on to
-- the map under them.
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
-- A spot with an icon of its own (a vendor's coin) stands out with a still,
-- glowing electric blue border: plain squares behind the icon, each a bit
-- bigger and fainter than the one before, so only their rims show and the
-- blue fades outwards. Painted, not added: added to the map's light golds,
-- blue turned white (and the game's glow textures have no transparency to
-- be painted with: they came out as black squares).
Preview.SPOT_MARK_TEXTURE = "Interface\\Buttons\\WHITE8X8"
-- { size, alpha } of each square, the innermost (around the 14 of the icon) first
Preview.SPOT_MARK_STEPS = { { 17, 1 }, { 19, 0.5 }, { 21, 0.25 }, { 23, 0.12 } }
Preview.SPOT_MARK_COLOR = { 0.1, 0.55, 1 } -- electric blue: stands out on the map's golds and browns
Preview.PIN_PULSE = 3 -- seconds a clicked result pulses before it stays still
Preview.LINE_COLOR = { 1, 0.82, 0 } -- the game's gold
Preview.AREA_THICKNESS = 2 -- an area's outline, on screen, with no dark border: its fill does the rest
Preview.AREA_FILL_ALPHA = 0.38 -- see-through: overlapping areas still read
Preview.AREA_FILL_TEXTURE = "Interface\\Buttons\\WHITE8X8"
Preview.OTHER_AREA_COLOR = { 0.1, 0.55, 1 } -- electric blue: anything that isn't a creature (#407)
Preview.UNKNOWN_LEVEL_COLOR = { 0.9, 0.9, 0.9 } -- a creature whose level isn't known
-- The round dot of an area's single point: a white disc tinted, over a
-- darker one a bit bigger, so it shows on any ground
Preview.DOT_TEXTURE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
Preview.DOT_SIZE = 10
Preview.DOT_BORDER = 3
Preview.OTHER_DOT_SIZE = 6 -- the dots of what isn't a creature (a chest's spawns): many, and secondary
Preview.HIT_SIZE = 16 -- the part of a point that shows its tooltip, on screen

-- The tooltip of a point on the map (#404): the same as its row's in the
-- list (Preview.FillTooltip: name, subtitle, place, coordinates, distance),
-- for that point. label: what it is ({ name, subtitle }); at: { mapID, x, y }
-- of the point
function Preview.PointTooltip(owner, label, at)
	local tooltip = GameTooltip
	if not (tooltip and label and label.name) then
		return
	end
	local entry = { name = label.name, subtitle = label.subtitle, details = label.details,
		moreTooltip = label.moreTooltip, levels = label.levels, origin = label.origin,
		mapID = at and at.mapID or label.mapID, x = at and at.x or label.x, y = at and at.y or label.y }
	local yards = ns.DistanceToPlayer(entry.mapID, entry.x, entry.y)
	tooltip:SetOwner(owner, "ANCHOR_RIGHT")
	Preview.FillTooltip(tooltip, { item = { entry = entry } }, ns.Subtitle(entry), yards and ns.FormatDistance(yards))
	Preview.AddOrigin(tooltip, entry)
	tooltip:Show()
end

-- Makes a frame show a point's tooltip (frame.label) while the mouse is over
-- it, without taking the map's clicks; false where the game can't do that
local function hoverOnly(frame)
	if not (frame.SetMouseMotionEnabled and frame.SetMouseClickEnabled) then
		return false
	end
	frame:SetMouseClickEnabled(false)
	frame:SetMouseMotionEnabled(true)
	frame:SetScript("OnEnter", function(self)
		Preview.PointTooltip(self, self.label, self.at)
	end)
	frame:SetScript("OnLeave", function()
		if GameTooltip then
			GameTooltip:Hide()
		end
	end)
	return true
end

-- The two layers: frames made when first needed (marker, route, spots,
-- areas), the frame names, whether they pulse, and the place drawn.
-- The hover layer keeps the frame names it always had.
local layers = {
	pin = { names = { marker = "MapScoutPinnedMarker", route = "MapScoutPinnedRoute",
		spots = "MapScoutPinnedSpots", areas = "MapScoutPinnedAreas" }, above = 0 },
	hover = { names = { marker = "MapScoutPreviewMarker", route = "MapScoutPreviewRoute",
		spots = "MapScoutPreviewSpots", areas = "MapScoutPreviewAreas" }, above = 10 },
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
	if not hoverOnly(frame) then -- its tooltip, if the game can show it without taking clicks
		frame:EnableMouse(false) -- the map under it keeps working
	end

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
				frame.hits = {} -- the frames that show the spots' tooltips (#404)
			elseif kind == "areas" then
				frame.fills = {} -- the triangles that fill the areas (#407)
				frame.thickness = Preview.AREA_THICKNESS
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
	-- only the pin pulses: dots, outlines and routes stay still (a blinking
	-- map tires the eye)
	if not layer.pulsing or frame ~= layer.marker then
		frame.Pulse:Stop() -- back to full light and size
	elseif not frame.Pulse:IsPlaying() then
		frame.Pulse:Play()
	end
end

-- Line i of a frame of lines (a dark border under a golden line), made once
local function frameLine(frame, i)
	local line = frame.lines[i]
	if not line then
		local thickness = rawget(frame, "thickness") or Preview.ROUTE_THICKNESS
		local border = frame:CreateLine(nil, "BORDER")
		border:SetColorTexture(0, 0, 0, 0.6)
		border:SetThickness(thickness + 2)
		local gold = frame:CreateLine(nil, "ARTWORK")
		gold:SetColorTexture(1, 0.82, 0, 1)
		gold:SetThickness(thickness)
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

-- Puts segments (Preview.RouteSegments) in a frame of lines already over
-- the canvas, from line `from` on, golden or in color ({ r, g, b }). Returns
-- the next free line.
local function placeLines(frame, width, height, segments, color, from)
	local r, g, b = unpack(color or Preview.LINE_COLOR)
	for n, segment in ipairs(segments) do
		local line = frameLine(frame, from + n - 1)
		line[2]:SetColorTexture(r, g, b, 1)
		for _, each in ipairs(line) do
			each:SetStartPoint("TOPLEFT", frame, segment[1] * width, -segment[2] * height)
			each:SetEndPoint("TOPLEFT", frame, segment[3] * width, -segment[4] * height)
			each:Show()
		end
		if rawget(frame, "thickness") then -- an area's: no dark border, where many cross it muddied them
			line[1]:Hide()
		end
	end
	return from + #segments
end

-- Hides the lines of a frame from line `from` on
local function hideLines(frame, from)
	for i = from, #frame.lines do
		for _, line in ipairs(frame.lines[i]) do
			line:Hide()
		end
	end
end

-- Draws a route (Preview.RouteSegments) in a frame of lines on the canvas, golden
local function drawLines(layer, frame, target, segments)
	local width, height = coverCanvas(layer, frame, target)
	hideLines(frame, placeLines(frame, width, height, segments, nil, 1))
	showFrame(layer, frame)
end

-- Draws a route on the canvas, golden. Returns true if some of it is on the
-- open map.
local function showRoute(layer, target, route, openMapID)
	local segments = Preview.RouteSegments(route, openMapID)
	if #segments == 0 then
		return false
	end
	drawLines(layer, layerFrame(layer, "route", target), target, segments)
	return true
end

-- An area list ({ { mapID, points = { x1, y1, ... } } }) split in two: its
-- outlines (at least 3 points) as closed paths, for RouteSegments (area: the
-- one it came from), and its single points (fewer than 3), as spots
function Preview.SplitAreas(areas)
	local outlines, points = {}, {}
	for _, area in ipairs(areas or {}) do
		if ns.AreaSize(area) >= 3 then
			local list = ns.AreaPoints(area) -- a string's made now (#418)
			local closed = {}
			for i, value in ipairs(list) do
				closed[i] = value
			end
			closed[#closed + 1], closed[#closed + 2] = list[1], list[2]
			outlines[#outlines + 1] = { mapID = ns.AreaMap(area), points = closed, area = area }
		else
			points[#points + 1] = area
		end
	end
	return outlines, points
end

-- Where the spots of a result are on the open map: { x, y, icon, label, at,
-- color } (0-1) per spot that falls inside it; icon: the spot's own (a
-- vendor's coin), if any; label: what labelOf(spot) says it is ({ name,
-- subtitle }: its tooltip, #404), if anything; color: colorOf(spot), if given
function Preview.SpotPositions(spots, openMapID, labelOf, colorOf)
	local list = {}
	for _, spot in ipairs(spots or {}) do
		local mapID, icon = ns.AreaMap(spot), ns.AreaIcon(spot)
		local label = labelOf and labelOf(spot) or nil
		local color = colorOf and colorOf(spot) or nil
		for i = 1, ns.AreaSize(spot) do
			local px, py = ns.AreaPoint(spot, i)
			local x, y = ns.PositionOnMap(mapID, px, py, openMapID)
			if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
				list[#list + 1] = { x, y, icon, label, label and { mapID = mapID, x = px, y = py } or nil, color }
			end
		end
	end
	return list
end

-- The frame over spot i that shows its tooltip, made once; hidden without a label
local function spotHit(frame, i, label, at)
	local hit = frame.hits[i]
	if hit == nil then
		hit = CreateFrame("Frame", nil, frame)
		hit:SetSize(Preview.HIT_SIZE, Preview.HIT_SIZE)
		hit = hoverOnly(hit) and hit or false
		frame.hits[i] = hit
	end
	if hit then
		hit.label, hit.at = label, at
		hit:SetShown(label ~= nil)
	end
	return hit and label and hit or nil
end

-- Dot i of a spots frame, made once, drawn as the result's own icon or,
-- without one, a round dot of color or a golden star. marked: a spot with an
-- icon of its own (an item's vendor), with a blue glow around it so it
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
		local size = color == Preview.OTHER_AREA_COLOR and Preview.OTHER_DOT_SIZE or Preview.DOT_SIZE
		texture:SetSize(size, size)
		if not dot[3] then
			dot[3] = frame:CreateTexture(nil, "BORDER")
			dot[3]:SetTexture(Preview.DOT_TEXTURE)
			dot[3]:SetVertexColor(0, 0, 0, 0.7)
		end
		dot[3]:SetSize(size + Preview.DOT_BORDER, size + Preview.DOT_BORDER)
		for _, mark in ipairs(dot.marks or {}) do
			mark:Hide()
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
		for _, mark in ipairs(dot.marks or {}) do
			mark:Hide()
		end
		return { texture }
	end
	if not dot.marks then
		dot.marks = {}
		local r, g, b = unpack(Preview.SPOT_MARK_COLOR)
		for n, step in ipairs(Preview.SPOT_MARK_STEPS) do
			local mark = frame:CreateTexture(nil, "BACKGROUND", nil, -n) -- the innermost on top
			mark:SetTexture(Preview.SPOT_MARK_TEXTURE)
			mark:SetBlendMode("BLEND")
			mark:SetVertexColor(r, g, b, step[2])
			mark:SetSize(step[1], step[1])
			dot.marks[n] = mark
		end
	end
	local list = { texture }
	for _, mark in ipairs(dot.marks) do
		list[#list + 1] = mark
	end
	return list
end

-- Draws every spot on the canvas (colorOf(spot): round dots of its colour,
-- for the spots without an icon). Returns true if some are on the open map.
local function showSpots(layer, target, spots, openMapID, icon, colorOf, labelOf)
	local positions = Preview.SpotPositions(spots, openMapID, labelOf, colorOf)
	if #positions == 0 then
		return false
	end
	local frame = layerFrame(layer, "spots", target)
	local width, height = coverCanvas(layer, frame, target)
	for i, position in ipairs(positions) do
		for _, texture in ipairs(spotDot(frame, i, position[3] or icon, position[3] ~= nil, position[6])) do
			texture:ClearAllPoints()
			texture:SetPoint("CENTER", frame, "TOPLEFT", position[1] * width, -position[2] * height)
			texture:Show()
		end
		local hit = spotHit(frame, i, position[4], position[5])
		if hit then
			hit:ClearAllPoints()
			hit:SetPoint("CENTER", frame, "TOPLEFT", position[1] * width, -position[2] * height)
		end
	end
	for i = #positions + 1, #frame.dots do
		for key, texture in pairs(frame.dots[i]) do -- [2] may be missing while [3] is there
			if key ~= "marks" then
				texture:Hide()
			end
		end
		for _, mark in ipairs(frame.dots[i].marks or {}) do
			mark:Hide()
		end
		spotHit(frame, i, nil)
	end
	showFrame(layer, frame)
	return true
end

-- Twice the signed area of a triangle (x right, y down): its sign tells which
-- way it turns
local function turn(ax, ay, bx, by, cx, cy)
	return (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
end

local function inside(px, py, ax, ay, bx, by, cx, cy, sign)
	return turn(ax, ay, bx, by, px, py) * sign >= 0 and turn(bx, by, cx, cy, px, py) * sign >= 0
		and turn(cx, cy, ax, ay, px, py) * sign >= 0
end

-- An outline ({ x1, y1, x2, y2, ... }, not closed) cut into triangles that
-- fill it, each { ax, ay, bx, by, cx, cy }: by its ears, so an outline that
-- isn't convex is filled right too; what can't be cut so (a line crossing
-- itself) is filled as a fan
function Preview.Triangulate(points)
	local left, triangles = {}, {}
	for i = 1, #points - 1, 2 do
		left[#left + 1] = { points[i], points[i + 1] }
	end
	if #left < 3 then
		return triangles
	end
	local sum = 0
	for i, p in ipairs(left) do
		local q = left[i % #left + 1]
		sum = sum + (p[1] * q[2] - q[1] * p[2])
	end
	local sign = sum >= 0 and 1 or -1
	while #left > 3 do
		local cut = false
		for i = 1, #left do
			local a, b, c = left[(i - 2) % #left + 1], left[i], left[i % #left + 1]
			if turn(a[1], a[2], b[1], b[2], c[1], c[2]) * sign > 0 then
				local ear = true
				for _, p in ipairs(left) do
					if p ~= a and p ~= b and p ~= c and inside(p[1], p[2], a[1], a[2], b[1], b[2], c[1], c[2], sign) then
						ear = false
						break
					end
				end
				if ear then
					triangles[#triangles + 1] = { a[1], a[2], b[1], b[2], c[1], c[2] }
					table.remove(left, i)
					cut = true
					break
				end
			end
		end
		if not cut then
			break
		end
	end
	for i = 2, #left - 1 do -- the last three, or a fan of what couldn't be cut
		triangles[#triangles + 1] = { left[1][1], left[1][2], left[i][1], left[i][2], left[i + 1][1], left[i + 1][2] }
	end
	return triangles
end

-- Fill triangle i of an areas frame, made once: a square of plain colour
-- whose corners are moved onto the triangle's (two on the same one)
local function fillTriangle(frame, i, triangle, color)
	local texture = frame.fills[i]
	if not texture then
		texture = frame:CreateTexture(nil, "BACKGROUND")
		texture:SetTexture(Preview.AREA_FILL_TEXTURE)
		frame.fills[i] = texture
	end
	local ax, ay, bx, by, cx, cy = unpack(triangle)
	local left, top = math.min(ax, bx, cx), math.min(ay, by, cy)
	local width = math.max(math.max(ax, bx, cx) - left, 1)
	local height = math.max(math.max(ay, by, cy) - top, 1)
	texture:ClearAllPoints()
	texture:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -top)
	texture:SetSize(width, height)
	-- corners: 1 top left, 2 bottom left, 3 top right, 4 bottom right; the
	-- offsets go up, the triangle's y down
	texture:SetVertexOffset(1, ax - left, -(ay - top))
	texture:SetVertexOffset(2, bx - left, -(by - top - height))
	texture:SetVertexOffset(3, cx - left - width, -(cy - top))
	texture:SetVertexOffset(4, cx - left - width, -(cy - top - height))
	texture:SetVertexColor(color[1], color[2], color[3], Preview.AREA_FILL_ALPHA)
	texture:Show()
end

-- Where an outline's points are on the open map, in a frame width x height
-- over it ({ x1, y1, ... }, not closed), or nil when one of them can't be told
local function outlineOnFrame(outline, openMapID, width, height)
	local list, points = {}, outline.points
	for i = 1, #points - 3, 2 do -- the last point closes it: the first again
		local x, y = ns.PositionOnMap(outline.mapID, points[i], points[i + 1], openMapID)
		if not x then
			return nil
		end
		list[#list + 1], list[#list + 2] = x * width, y * height
	end
	return list
end

-- Whether the game can bend a texture's corners (fills need it), asked once
local bends
local function canBend(frame)
	if bends == nil then
		local probe = frame.fills[1] or frame:CreateTexture(nil, "BACKGROUND")
		frame.fills[1] = probe
		probe:SetTexture(Preview.AREA_FILL_TEXTURE)
		probe:Hide()
		bends = type(probe.SetVertexOffset) == "function"
	end
	return bends
end

-- Draws areas' outlines (Preview.SplitAreas), each filled, see-through, in
-- colorOf(its area) (#407). Returns true if some are on the open map.
local function showAreas(layer, target, outlines, openMapID, colorOf)
	local frame = layerFrame(layer, "areas", target)
	local width, height = coverCanvas(layer, frame, target)
	local nextLine, nextFill = 1, 1
	local fills = canBend(frame)
	for _, outline in ipairs(outlines) do
		local segments = Preview.RouteSegments({ outline }, openMapID)
		if #segments > 0 then
			local color = colorOf(outline.area)
			nextLine = placeLines(frame, width, height, segments, color, nextLine)
			local shape = fills and outlineOnFrame(outline, openMapID, width, height)
			for _, triangle in ipairs(shape and Preview.Triangulate(shape) or {}) do
				fillTriangle(frame, nextFill, triangle, color)
				nextFill = nextFill + 1
			end
		end
	end
	hideLines(frame, nextLine)
	for i = nextFill, #frame.fills do
		frame.fills[i]:Hide()
	end
	if nextLine == 1 then
		return false
	end
	showFrame(layer, frame)
	return true
end

-- The game's difficulty colour ({ r, g, b }) of a creature of these levels
-- ({ lowest, highest }) for the player, as the quest log tells it (red,
-- orange, yellow, green, grey): its highest, the one to beware of. nil when
-- its levels (or the player's) aren't known.
function Preview.LevelColor(levels)
	local level = type(levels) == "table" and (levels[2] or levels[1])
	local player = UnitLevel and UnitLevel("player")
	if type(level) ~= "number" or level <= 0 or type(player) ~= "number" or player <= 0 then
		return nil
	end
	local color = ns.QuestDifficultyColor(ns.QuestDifficulty(level, nil, player, ns.QuestTrivialGap()))
	return color and { color.r, color.g, color.b } or nil
end

-- The colour of one of a place's areas (#407): a creature's (the place
-- itself, levelColors; an item's source shown alone, kind "npc"; or the
-- item's source it belongs to) by its level, anything else electric blue
function Preview.AreaColor(place, area)
	if place.levelColors or place.kind == "npc" then
		return Preview.LevelColor(place.levels) or Preview.UNKNOWN_LEVEL_COLOR
	end
	local source = ns.SourcesOf(place) and ns.SourceOfPlace(place, area)
	if source and source.kind == "npc" then
		return Preview.LevelColor(source.levels) or Preview.UNKNOWN_LEVEL_COLOR
	end
	return Preview.OTHER_AREA_COLOR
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
	marker.label = place.name and place or nil -- its tooltip: the place's own, as in the list
	marker.at = nil
	showFrame(layer, marker)
	return roams
end

-- What each point of a place is, for its tooltip (#404), or nil: an item's
-- point is its source's (a creature's are not: its area says it); a result
-- with spots (a vein), the result's own; areas of anything else, nothing
function Preview.LabelOf(place)
	if ns.SourcesOf(place) then
		return function(spot)
			local source = ns.SourceOfPlace(place, spot)
			return source and source.kind ~= "npc" and source or nil
		end
	end
	if place.spots and not place.levelColors then
		local label = { name = place.name, subtitle = place.subtitle, origin = place.origin }
		return function()
			return label
		end
	end
	return nil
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
		local function colorOf(area)
			return Preview.AreaColor(place, area)
		end
		local drawn = #outlines > 0 and showAreas(layer, target, outlines, openMapID, colorOf)
		drawn = (#points > 0 and showSpots(layer, target, points, openMapID, place.spotIcon, colorOf,
			Preview.LabelOf(place))) or drawn
		-- none on this map: no pin, as if it were only there
		shown = drawn and { mapID = place.mapID, x = place.x, y = place.y, areas = true } or nil
	elseif place.spots then
		-- none on this map: no pin on one of them, as if it were there
		shown = showSpots(layer, target, place.spots, openMapID, place.spotIcon, nil, Preview.LabelOf(place))
			and { mapID = place.mapID, x = place.x, y = place.y, spots = true } or nil
	elseif place.points then
		-- a route's stops (#327): each one as a spot (its own name), none on this map: no pin
		local spots, labels = {}, {}
		for _, point in ipairs(place.points) do
			local spot = { mapID = point.mapID, points = { point.x, point.y } }
			spots[#spots + 1] = spot
			labels[spot] = { name = point.name or place.name, subtitle = point.subtitle }
		end
		shown = showSpots(layer, target, spots, openMapID, place.spotIcon, nil, function(spot) return labels[spot] end)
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

-- A layer pulses for PIN_PULSE seconds, then stays still
local function pulseAWhile(layer)
	layer.pulsing = true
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
end

-- Shows a hovered place instead of the pinned one, pulsing a few seconds
-- (then still: a blinking map tires the eye); the pinned place itself isn't
-- drawn twice. Returns true when something is shown.
function Preview.Show(place)
	if Preview.SamePlace(place, layers.pin.place) then
		Preview.Hide()
		return layers.pin.shown ~= nil
	end
	if not Preview.SamePlace(place, layers.hover.place) then
		pulseAWhile(layers.hover)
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
	layer.place = place
	pulseAWhile(layer)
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
		local mapID = ns.AreaMap(spot)
		first = first or mapID
		if mapID ~= first then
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
		-- from the bigger to the smaller: "Kalimdor › Durotar › Orgrimmar"
		local where = place.continentName and (place.continentName .. " › " .. place.zoneName) or place.zoneName
		if place.name ~= place.zoneName then
			where = where .. " › " .. place.name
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

-- Where a result's data comes from (#412): the tooltip's very last line,
-- after any hint its caller adds; nothing when it isn't known
function Preview.AddOrigin(tooltip, entry)
	local origin = ns.OriginText(entry)
	if origin then
		tooltip:AddLine(L.PREVIEW_ORIGIN:format(origin), 0.5, 0.5, 0.5)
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
