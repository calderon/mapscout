-- UI/Preview.lua: previewing a place on the map
describe("UI/Preview.lua", function()
	local ns, frame, map, canvas
	local MAPS = dofile("spec/fixtures/maps.lua")

	before_each(function()
		ResetWoW()
		StubGlobals({
			C_Map = {
				GetMapInfo = function(id) return MAPS[id] end,
				-- the sub-map 9001 is the top-left quarter of Forjaz (1455)
				GetWorldPosFromMapPos = function(mapID, pos)
					local x, y = pos.x, pos.y
					if mapID == 9001 then
						x, y = x / 2, y / 2
					end
					return 0, { GetXY = function() return x, y end }
				end,
				GetMapPosFromWorldPos = function(_, world, mapID)
					local x, y = world:GetXY()
					if mapID ~= 1455 then
						return 0, { GetXY = function() return 5, 5 end } -- off that map
					end
					return 0, { GetXY = function() return x, y end }
				end,
			},
			CreateVector2D = function(x, y) return { x = x, y = y } end,
		})
		map = CreateFrame("Frame", "WorldMapFrame")
		map.ScrollContainer = CreateFrame("Frame", nil, map)
		canvas = CreateFrame("Frame", nil, map.ScrollContainer)
		canvas:SetSize(1000, 600)
		map.mapID, map.canvasScale = 1455, 2
		function map:GetMapID() return self.mapID end
		function map:OnMapChanged() end
		function map:OnCanvasScaleChanged() end
		function map:GetCanvas() return canvas end
		function map:GetCanvasScale() return self.canvasScale end
		StubGlobals({ WorldMapFrame = map })
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Util.lua", "API/MapScoutAPI.lua", "UI/Map.lua", "UI/Preview.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("PLAYER_LOGIN")
	end)

	local function marker()
		for _, f in ipairs(FakeFrames) do
			if f.name == "MapScoutPreviewMarker" then
				return f
			end
		end
	end

	it("doesn't take a result with areas for one of its points unfolded", function()
		local same = ns.Preview.SamePlace
		local result = { name = "Lobo", mapID = 1422, x = 0.5, y = 0.7,
			areas = { { mapID = 1422, points = { 0.5, 0.7 } }, { mapID = 1422, points = { 0.4, 0.4 } } } }
		local point = { name = "Lobo", mapID = 1422, x = 0.5, y = 0.7 }
		assert.is_false(same(result, point))
		assert.is_true(same(point, { name = "Lobo", mapID = 1422, x = 0.5, y = 0.7 })) -- built again
		assert.is_true(same(result, { name = "Lobo", mapID = 1422, x = 0.5, y = 0.7, areas = {} }))
	end)

	it("finds where a point is on the open map, also from a sub-map", function()
		assert.are.same({ 0.3, 0.6 }, { ns.Preview.PositionOnMap(1455, 0.3, 0.6, 1455) })
		assert.are.same({ 0.25, 0.25 }, { ns.Preview.PositionOnMap(9001, 0.5, 0.5, 1455) })
		assert.is_nil(ns.Preview.PositionOnMap(9001, 0.5, 0.5, 1453)) -- not on that map
		assert.is_nil(ns.Preview.PositionOnMap(nil, 0.5, 0.5, 1455))
	end)

	it("shows a marker on the canvas, at the point, the same size at any zoom", function()
		assert.is_true(ns.Preview.Show({ mapID = 1455, x = 0.3, y = 0.6 }))
		local m = marker()
		assert.are.equal(canvas, m.parent)
		assert.is_true(m:IsShown())
		assert.are.equal(0.5, m.scale) -- canvas zoomed x2
		assert.are.same({ "CENTER", canvas, "TOPLEFT", 600, -720 }, m.points[1]) -- 0.3*1000*2, 0.6*600*2
		ns.Preview.Hide()
		assert.is_false(m:IsShown())
		assert.is_nil(ns.Preview.shown)
	end)

	it("shows nothing for a place that isn't on the open map", function()
		map.mapID = 1453
		assert.is_false(ns.Preview.Show({ mapID = 9001, x = 0.5, y = 0.5 }))
		assert.is_nil(marker())
	end)

	local function routeFrame()
		for _, f in ipairs(FakeFrames) do
			if f.name == "MapScoutPreviewRoute" then
				return f
			end
		end
	end

	local function shownLines()
		local list = {}
		for _, f in ipairs(FakeFrames) do
			if f.type == "Line" and f.layer == "ARTWORK" and f:IsShown() then
				list[#list + 1] = { f.startPoint[3], f.startPoint[4], f.endPoint[3], f.endPoint[4] }
			end
		end
		return list
	end

	it("cuts a route to the part on the open map", function()
		local route = {
			{ mapID = 1455, points = { 0.1, 0.1, 0.2, 0.1, 0.2, 0.3 } },
			{ mapID = 9001, points = { 0.2, 0.2, 0.4, 0.2 } }, -- the sub-map: half the size
			{ mapID = 1453, points = { 0.5, 0.5, 0.6, 0.6 } },
		}
		assert.are.same({ { 0.1, 0.1, 0.2, 0.1 }, { 0.2, 0.1, 0.2, 0.3 }, { 0.1, 0.1, 0.2, 0.1 }, { 0.5, 0.5, 0.6, 0.6 } },
			ns.Preview.RouteSegments(route, 1455))
		-- on another map (in this fake world, only Forjaz's points are off it): only its own path
		assert.are.same({ { 0.5, 0.5, 0.6, 0.6 } }, ns.Preview.RouteSegments(route, 1453))
	end)

	it("draws the route of a place that has one, instead of the marker", function()
		local place = { mapID = 1455, x = 0.1, y = 0.1, route = { { mapID = 1455, points = { 0.1, 0.1, 0.2, 0.1, 0.2, 0.3 } } } }
		assert.is_true(ns.Preview.Show(place))
		local r = routeFrame()
		assert.are.equal(canvas, r.parent)
		assert.is_true(r:IsShown())
		assert.are.equal(0.5, r.scale) -- the same thickness at any zoom
		assert.are.same({ 2000, 1200 }, { r:GetSize() })
		assert.is_nil(marker()) -- no exact point
		-- 0.1*2000, -0.1*1200...
		assert.are.same({ { 200, -120, 400, -120 }, { 400, -120, 400, -360 } }, shownLines())
		assert.is_true(ns.Preview.shown.route)
		-- a shorter route later hides the lines it doesn't use
		place.route[1].points = { 0.5, 0.5, 0.6, 0.5 }
		ns.Preview.Show(place)
		assert.are.same({ { 1000, -600, 1200, -600 } }, shownLines())
		ns.Preview.Hide()
		assert.is_false(r:IsShown())
	end)

	local function spotsFrame()
		for _, f in ipairs(FakeFrames) do
			if f.name == "MapScoutPreviewSpots" then
				return f
			end
		end
	end

	it("finds where the spots of a result are on the open map", function()
		local spots = { { mapID = 1455, points = { 0.1, 0.2, 0.3, 0.4 } }, { mapID = 9001, points = { 0.5, 0.5 } },
			{ mapID = 1453, points = { 0.7, 0.7 } } }
		-- (in this fake world every map lies on Forjaz's, and Forjaz's points are off every other map)
		assert.are.same({ { 0.1, 0.2 }, { 0.3, 0.4 }, { 0.25, 0.25 }, { 0.7, 0.7 } }, ns.Preview.SpotPositions(spots, 1455))
		assert.are.same({ { 0.7, 0.7 } }, ns.Preview.SpotPositions(spots, 1453))
		-- a spot with an icon of its own (an item's vendor) keeps it
		assert.are.same({ { 0.5, 0.25, "coin" } },
			ns.Preview.SpotPositions({ { mapID = 1455, points = { 0.5, 0.25 }, icon = "coin" } }, 1455))
	end)

	it("draws every spot of a result that has them, without the pin", function()
		local place = { mapID = 1455, x = 0.1, y = 0.2, spots = { { mapID = 1455, points = { 0.1, 0.2, 0.3, 0.4 } } } }
		assert.is_true(ns.Preview.Show(place))
		local s = spotsFrame()
		assert.is_true(s:IsShown())
		assert.is_false(s.Pulse:IsPlaying()) -- still: only the pin pulses
		assert.are.equal(0.5, s.scale)
		assert.is_nil(marker())
		assert.is_true(ns.Preview.shown.spots)
		assert.are.same({ "CENTER", s, "TOPLEFT", 200, -240 }, s.dots[1][1].points[1]) -- 0.1*2000, 0.2*1200
		assert.are.same({ "CENTER", s, "TOPLEFT", 600, -480 }, s.dots[2][1].points[1])
		-- fewer spots later hide the dots they don't use
		place.spots[1].points = { 0.5, 0.5 }
		ns.Preview.Show(place)
		assert.is_true(s.dots[1][1]:IsShown())
		assert.is_false(s.dots[2][1]:IsShown())
		ns.Preview.Hide()
		assert.is_false(s:IsShown())
		-- with an icon of its own, the spots are drawn with it
		place.spotIcon = "Mine\\copper.tga"
		ns.Preview.Show(place)
		assert.are.equal("Mine\\copper.tga", s.dots[1][1].texture)
		-- none on the open map: nothing, not a pin on one of them
		map.mapID = 1453
		assert.is_false(ns.Preview.Show(place))
		assert.is_nil(marker())
	end)

	it("splits areas into closed outlines and single points", function()
		local outlines, points = ns.Preview.SplitAreas({
			{ mapID = 1455, points = { 0.1, 0.1, 0.2, 0.1, 0.2, 0.3 } },
			{ mapID = 1455, points = { 0.5, 0.5 } },
		})
		assert.are.same({ { mapID = 1455, points = { 0.1, 0.1, 0.2, 0.1, 0.2, 0.3, 0.1, 0.1 },
			area = { mapID = 1455, points = { 0.1, 0.1, 0.2, 0.1, 0.2, 0.3 } } } }, outlines)
		assert.are.same({ { mapID = 1455, points = { 0.5, 0.5 } } }, points)
	end)

	it("draws the outline of each area and the single points of a result with areas, without the pin", function()
		local place = { mapID = 1455, x = 0.1, y = 0.1, areas = {
			{ mapID = 1455, points = { 0.1, 0.1, 0.2, 0.1, 0.2, 0.3 } },
			{ mapID = 1455, points = { 0.5, 0.5 } },
		} }
		assert.is_true(ns.Preview.Show(place))
		assert.is_nil(marker())
		assert.is_true(ns.Preview.shown.areas)
		-- a closed line: back to the first point
		assert.are.same({ { 200, -120, 400, -120 }, { 400, -120, 400, -360 }, { 400, -360, 200, -120 } }, shownLines())
		local s = spotsFrame()
		assert.is_true(s:IsShown())
		assert.are.same({ "CENTER", s, "TOPLEFT", 1000, -600 }, s.dots[1][1].points[1])
		local a
		for _, f in ipairs(FakeFrames) do
			a = f.name == "MapScoutPreviewAreas" and f or a
		end
		assert.is_true(a:IsShown())
		assert.are.equal(0.5, a.scale)
		ns.Preview.Hide()
		assert.is_false(a:IsShown())
		assert.is_false(s:IsShown())
		-- none on the open map: nothing, not a pin
		map.mapID = 1453
		assert.is_false(ns.Preview.Show(place))
		assert.is_nil(marker())
	end)

	it("names an item's vendor or chest on the map when the mouse is over it; never a creature's (#404)", function()
		local chest = { name = "Cofre maltrecho", subtitle = "Objeto", kind = "object",
			areas = { { mapID = 1455, points = { 0.5, 0.5 } } } }
		local wolf = { name = "Lobo", subtitle = "Nivel 5", kind = "npc",
			areas = { { mapID = 1455, points = { 0.2, 0.2 } } } }
		local item = { name = "Paño de lino", mapID = 1455, x = 0.5, y = 0.5, sources = { chest, wolf } }
		ns.ClearPlaces()
		assert.is_true(ns.Preview.Show(item))
		local s = spotsFrame()
		local hits = {}
		for i, hit in pairs(s.hits) do
			if hit:IsShown() then
				hits[#hits + 1] = { i, hit.label.name }
			end
		end
		assert.are.same({ { 1, "Cofre maltrecho" } }, hits) -- the wolf's dot has none
		s.hits[1]:Run("OnEnter")
		assert.are.equal("Cofre maltrecho", GameTooltip:GetText())
		-- as its row's in the list, for that point: what it is, where, its coordinates
		assert.are.same({ "Objeto", "Reinos del Este › Forjaz", "50.0, 50.0" }, GameTooltip.lines)
		-- a vein's spots: the result's own name
		ns.Preview.Show({ name = "Filón de cobre", mapID = 1455, x = 0.1, y = 0.1,
			spots = { { mapID = 1455, points = { 0.1, 0.1 } } } })
		assert.are.equal("Filón de cobre", s.hits[1].label.name)
		assert.is_false(s.hits[2]:IsShown())
		-- a creature's own dots: nothing
		ns.Preview.Show({ name = "Lobo", mapID = 1455, x = 0.2, y = 0.2, levelColors = true,
			areas = { { mapID = 1455, points = { 0.2, 0.2 } } } })
		assert.is_false(s.hits[1]:IsShown())
		-- the marker of a single place says what it is
		ns.Preview.Show({ name = "Buzón", subtitle = "Forjaz", mapID = 1455, x = 0.3, y = 0.3 })
		assert.are.equal("Buzón", marker().label.name)
	end)

	it("cuts an outline into triangles that fill it, also one that isn't convex (#407)", function()
		local function area(triangles)
			local sum = 0
			for _, t in ipairs(triangles) do
				sum = sum + math.abs((t[3] - t[1]) * (t[6] - t[2]) - (t[4] - t[2]) * (t[5] - t[1])) / 2
			end
			return sum
		end
		local square = ns.Preview.Triangulate({ 0, 0, 10, 0, 10, 10, 0, 10 })
		assert.are.equal(2, #square)
		assert.are.equal(100, area(square))
		-- an L: 3 x 3 less its top-right 2 x 2
		local l = ns.Preview.Triangulate({ 0, 0, 1, 0, 1, 2, 3, 2, 3, 3, 0, 3 })
		assert.are.equal(4, #l)
		assert.are.equal(5, area(l))
		assert.are.same({}, ns.Preview.Triangulate({ 0, 0, 1, 1 }))
	end)

	it("colours a creature's areas by its level for the player, anything else's electric blue (#407)", function()
		StubGlobals({ UnitLevel = function() return 10 end })
		local C = ns.QUEST_DIFFICULTY_COLORS
		local function rgb(c) return { c.r, c.g, c.b } end
		assert.are.same(rgb(C.impossible), ns.Preview.LevelColor({ 14, 15 })) -- its highest
		assert.are.same(rgb(C.verydifficult), ns.Preview.LevelColor({ 13 }))
		assert.are.same(rgb(C.difficult), ns.Preview.LevelColor({ 9, 11 }))
		assert.are.same(rgb(C.standard), ns.Preview.LevelColor({ 5, 6 }))
		assert.are.same(rgb(C.trivial), ns.Preview.LevelColor({ 1 }))
		assert.is_nil(ns.Preview.LevelColor(nil))
		local area = { mapID = 1455, points = { 0.1, 0.1 } }
		assert.are.same(rgb(C.standard), ns.Preview.AreaColor({ levelColors = true, levels = { 6 } }, area))
		assert.are.same(ns.Preview.UNKNOWN_LEVEL_COLOR, ns.Preview.AreaColor({ levelColors = true }, area))
		assert.are.same(ns.Preview.OTHER_AREA_COLOR, ns.Preview.AreaColor({ areas = { area } }, area))
		-- an item: each area its source's
		local wolf = { name = "Lobo", kind = "npc", levels = { 12, 12 }, areas = { { mapID = 1455, points = { 0.2, 0.2 } } } }
		local chest = { name = "Cofre", kind = "object", areas = { { mapID = 1455, points = { 0.5, 0.5 } } } }
		local item = { name = "Hojaplata", sources = { wolf, chest } }
		ns.ClearPlaces()
		assert.are.same(rgb(C.difficult), ns.Preview.AreaColor(item, wolf.areas[1]))
		assert.are.same(ns.Preview.OTHER_AREA_COLOR, ns.Preview.AreaColor(item, chest.areas[1]))
		-- one of its sources alone (its row in the list)
		assert.are.same(rgb(C.difficult), ns.Preview.AreaColor(wolf, wolf.areas[1]))
		assert.are.same(ns.Preview.OTHER_AREA_COLOR, ns.Preview.AreaColor(chest, chest.areas[1]))
	end)

	it("fills each area, see-through, in its colour (#407)", function()
		StubGlobals({ UnitLevel = function() return 10 end })
		ns.Preview.Show({ name = "Lobo", mapID = 1455, x = 0.1, y = 0.1, levelColors = true, levels = { 10 },
			areas = { { mapID = 1455, points = { 0.1, 0.1, 0.2, 0.1, 0.2, 0.3, 0.1, 0.3 } } } })
		local a
		for _, f in ipairs(FakeFrames) do
			a = f.name == "MapScoutPreviewAreas" and f or a
		end
		local shown = {}
		for _, fill in ipairs(a.fills) do
			if fill:IsShown() then
				shown[#shown + 1] = fill
			end
		end
		assert.are.equal(2, #shown) -- a square: two triangles
		assert.are.same({ "TOPLEFT", a, "TOPLEFT", 200, -120 }, shown[1].points[1])
		-- a smaller one later hides what it doesn't use
		ns.Preview.Show({ name = "Lobo", mapID = 1455, x = 0.1, y = 0.1, levelColors = true, levels = { 10 },
			areas = { { mapID = 1455, points = { 0.1, 0.1, 0.2, 0.1, 0.2, 0.3 } } } })
		local count = 0
		for _, fill in ipairs(a.fills) do
			count = count + (fill:IsShown() and 1 or 0)
		end
		assert.are.equal(1, count)
	end)

	it("shows a big soft circle without the pin for a place that roams with no route here", function()
		assert.is_true(ns.Preview.Show({ mapID = 1455, x = 0.3, y = 0.6, roams = true }))
		local m = marker()
		assert.is_false(m.Pin:IsShown())
		assert.are.same({ ns.Preview.ROAM_SIZE, ns.Preview.ROAM_SIZE }, { m.Glow:GetSize() })
		assert.is_true(ns.Preview.shown.roams)
		-- a route with nothing on the open map: the circle on the point
		map.mapID = 1453
		ns.Preview.Show({ mapID = 1453, x = 0.3, y = 0.6, route = { { mapID = 1455, points = { 0.1, 0.1, 0.2, 0.2 } } } })
		assert.is_false(m.Pin:IsShown())
		map.mapID = 1455
		-- an NPC who stands still: the pin again, normal size
		ns.Preview.Show({ mapID = 1455, x = 0.3, y = 0.6 })
		assert.is_true(m.Pin:IsShown())
		assert.are.same({ ns.Preview.GLOW_SIZE, ns.Preview.GLOW_SIZE }, { m.Glow:GetSize() })
	end)

	it("hides when the map changes or closes, never changing the map itself", function()
		ns.Preview.Show({ mapID = 1455, x = 0.3, y = 0.6 })
		assert.are.equal(1455, map.mapID)
		map:Hide()
		assert.is_false(marker():IsShown())
	end)

	local function named(name)
		for _, f in ipairs(FakeFrames) do
			if f.name == name then
				return f
			end
		end
	end

	it("keeps a clicked place, pulsing a few seconds and then still", function()
		assert.is_true(ns.Preview.Pin({ mapID = 1455, x = 0.3, y = 0.6 }))
		local pinned = named("MapScoutPinnedMarker")
		assert.is_true(pinned:IsShown())
		assert.is_true(pinned.Pulse:IsPlaying())
		assert.are.same({ "CENTER", canvas, "TOPLEFT", 600, -720 }, pinned.points[1])
		RunTimers()
		assert.is_true(pinned:IsShown())
		assert.is_false(pinned.Pulse:IsPlaying())
		assert.are.equal(1455, ns.Preview.pinned.mapID)
	end)

	it("hides the pinned place while another one is hovered; leaving it shows the pinned one", function()
		ns.Preview.Pin({ mapID = 1455, x = 0.3, y = 0.6 })
		ns.Preview.Show({ mapID = 1455, x = 0.5, y = 0.5 })
		local pinned, hovered = named("MapScoutPinnedMarker"), marker()
		assert.are_not.equal(pinned, hovered)
		assert.is_false(pinned:IsShown()) -- less noise: only the hovered one
		assert.is_true(hovered:IsShown())
		assert.are.equal(0.5, ns.Preview.shown.x)
		assert.are.equal(0.3, ns.Preview.pinned.x) -- still pinned
		map:OnCanvasScaleChanged() -- a redraw doesn't bring it back while hovering
		assert.is_false(pinned:IsShown())
		ns.Preview.Hide()
		assert.is_false(hovered:IsShown())
		assert.is_true(pinned:IsShown())
		assert.are.equal(0.3, ns.Preview.shown.x)
	end)

	it("hides the pinned place also when the hovered one isn't on the open map", function()
		map.mapID = 1453
		ns.Preview.Pin({ mapID = 1453, x = 0.3, y = 0.6 })
		assert.is_false(ns.Preview.Show({ mapID = 9001, x = 0.5, y = 0.5 }))
		assert.is_false(named("MapScoutPinnedMarker"):IsShown())
		ns.Preview.Hide()
		assert.is_true(named("MapScoutPinnedMarker"):IsShown())
	end)

	it("doesn't start the pulse over when the map zooms many times in a row", function()
		ns.Preview.Pin({ mapID = 1455, x = 0.3, y = 0.6 })
		local pinned = named("MapScoutPinnedMarker")
		for _ = 1, 5 do
			map:OnCanvasScaleChanged()
		end
		assert.is_true(pinned:IsShown())
		assert.is_true(pinned.Pulse:IsPlaying())
		assert.are.equal(1, pinned.Pulse.plays)
		-- another kind of place: the marker goes, the spots come
		ns.Preview.Pin({ mapID = 1455, x = 0.1, y = 0.1, spots = { { mapID = 1455, points = { 0.1, 0.1 } } } })
		assert.is_false(pinned:IsShown())
		assert.is_true(named("MapScoutPinnedSpots"):IsShown())
	end)

	it("doesn't draw the pinned place twice when it is hovered", function()
		local place = { name = "Buzón", mapID = 1455, x = 0.3, y = 0.6 }
		ns.Preview.Pin(place)
		RunTimers()
		ns.Preview.Show({ mapID = 1455, x = 0.5, y = 0.5 }) -- another one
		assert.is_true(marker():IsShown())
		assert.is_true(ns.Preview.Show({ name = "Buzón", mapID = 1455, x = 0.3, y = 0.6 })) -- back: the same, built again
		assert.is_false(marker():IsShown())
		assert.is_true(named("MapScoutPinnedMarker"):IsShown())
		assert.are.equal(0.3, ns.Preview.shown.x)
	end)

	it("replaces the pinned place with the next one, and forgets it on Unpin", function()
		ns.Preview.Pin({ mapID = 1455, x = 0.3, y = 0.6 })
		ns.Preview.Pin({ mapID = 1455, x = 0.1, y = 0.1, spots = { { mapID = 1455, points = { 0.1, 0.1, 0.2, 0.2 } } } })
		assert.is_false(named("MapScoutPinnedMarker"):IsShown())
		assert.is_true(named("MapScoutPinnedSpots"):IsShown())
		assert.is_true(ns.Preview.shown.spots)
		ns.Preview.Unpin()
		assert.is_false(named("MapScoutPinnedSpots"):IsShown())
		assert.is_nil(ns.Preview.shown)
		assert.is_nil(ns.Preview.pinned)
	end)

	it("draws the pinned place again on another map or zoom, and keeps it while the map is closed", function()
		ns.Preview.Pin({ mapID = 9001, x = 0.5, y = 0.5 }) -- a sub-map of Forjaz
		local pinned = named("MapScoutPinnedMarker")
		map.mapID = 1453
		map:OnMapChanged()
		assert.is_false(pinned:IsShown()) -- not on this map
		assert.is_table(ns.Preview.pinned)
		map.mapID = 1455
		map:OnMapChanged()
		assert.is_true(pinned:IsShown())
		map.canvasScale = 4
		map:OnCanvasScaleChanged()
		assert.are.equal(0.25, pinned.scale) -- still its size on screen
		assert.are.same({ "CENTER", canvas, "TOPLEFT", 1000, -600 }, pinned.points[1]) -- 0.25*1000*4, 0.25*600*4
		map:Hide()
		assert.is_false(pinned:IsShown())
		map:Show()
		assert.is_true(pinned:IsShown())
	end)

	it("fills the tooltip with name, subtitle, place, coordinates and distance", function()
		local tooltip = CreateFrame("GameTooltip")
		local result = { item = { entry = { name = "Buzón del museo", mapID = 9001, x = 0.452, y = 0.678 } } }
		ns.Preview.FillTooltip(tooltip, result, "Buzones", "120 m")
		assert.are.equal("Buzón del museo", tooltip:GetText())
		assert.are.same({ "Buzones", "Reinos del Este › Forjaz › Sala de los Expedicionarios", "45.2, 67.8",
			"120 m away" }, tooltip.lines)
	end)

	it("adds no note for one found around areas: its zones say it (#587)", function()
		local tooltip = CreateFrame("GameTooltip")
		local wolf = { name = "Lobo", mapID = 1455, x = 0.5, y = 0.5,
			areas = { { mapID = 1455, points = { 0.4, 0.4, 0.6, 0.4, 0.6, 0.6 } } } }
		ns.Preview.FillTooltip(tooltip, { item = { entry = wolf } }, "Nivel 5")
		assert.are.same({ "Nivel 5", "Reinos del Este › Forjaz" }, tooltip.lines) -- no coordinates, no note
	end)

	it("adds where the data comes from as a line of its own (#412)", function()
		local tooltip = CreateFrame("GameTooltip")
		local entry = { name = "Linen Cloth", origin = { "questiedb", "mapscout" } }
		ns.Preview.FillTooltip(tooltip, { item = { entry = entry } })
		assert.is_nil(rawget(tooltip, "lines")) -- not part of the rest: the caller adds it last
		ns.Preview.AddOrigin(tooltip, entry)
		assert.are.same({ "Source: MapScout, QuestieDB" }, tooltip.lines)
		tooltip = CreateFrame("GameTooltip")
		ns.Preview.AddOrigin(tooltip, { name = "Node", origin = { "learned", "Other addon" } })
		assert.are.same({ "Source: MapScout (discovered by you), Other addon" }, tooltip.lines)
	end)

	it("says nothing of the source when it isn't known", function()
		local tooltip = CreateFrame("GameTooltip")
		ns.Preview.AddOrigin(tooltip, { name = "Elwynn Forest" })
		assert.is_nil(rawget(tooltip, "lines")) -- no line at all
	end)
end)
