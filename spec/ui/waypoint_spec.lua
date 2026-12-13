-- UI/Waypoint.lua: going to a result
describe("UI/Waypoint.lua", function()
	local ns, frame, map, calls
	local MAPS = dofile("spec/fixtures/maps.lua")

	before_each(function()
		ResetWoW()
		calls = {}
		local function record(name)
			return function(...) table.insert(calls, { name, ... }) end
		end
		StubGlobals({
			C_Map = {
				GetMapInfo = function(id) return MAPS[id] end,
				-- the museum (9001) doesn't allow pins; its zone (Forjaz) does
				CanSetUserWaypointOnMap = function(id) return id ~= 9001 end,
				SetUserWaypoint = record("SetUserWaypoint"),
				GetWorldPosFromMapPos = function(_, pos) return 0, { GetXY = function() return pos.x / 2, pos.y / 2 end } end,
				GetMapPosFromWorldPos = function(_, world) local x, y = world:GetXY(); return 0, { GetXY = function() return x, y end } end,
			},
			C_SuperTrack = { SetSuperTrackedUserWaypoint = record("SuperTrack") },
			UiMapPoint = { CreateFromCoordinates = function(id, x, y) return { mapID = id, x = x, y = y } end },
			CreateVector2D = function(x, y) return { x = x, y = y } end,
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
		})
		map = CreateFrame("Frame", "WorldMapFrame")
		map.ScrollContainer = CreateFrame("Frame", nil, map)
		local canvas = CreateFrame("Frame", nil, map.ScrollContainer)
		map.mapID = 1453
		function map:GetMapID() return self.mapID end
		function map:SetMapID(id) self.mapID = id; table.insert(calls, { "SetMapID", id }) end
		function map:GetCanvas() return canvas end
		function map:OnMapChanged() end
		StubGlobals({ WorldMapFrame = map })
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua", "API/Callbacks.lua",
			"Search/Query.lua", "Search/Suggest.lua", "Search/Index.lua", "Search/Engine.lua", "UI/Map.lua", "UI/SearchBar.lua", "UI/Preview.lua",
			"UI/Results.lua", "UI/Waypoint.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		MapScoutAPI:RegisterProvider("p", { name = "P" }):SetEntries({
			{ id = 1, name = "Buzón de Forjaz", mapID = 1455, x = 0.3, y = 0.6 },
			{ id = 2, name = "Buzón del museo", mapID = 9001, x = 0.5, y = 0.5 },
			{ id = 3, name = "Sin sitio" },
		})
	end)

	local function result(text)
		local results = ns.Engine.Search(ns.Query.Parse(text))
		return results[1]
	end

	local function find(name)
		for _, call in ipairs(calls) do
			if call[1] == name then
				return call
			end
		end
	end

	it("opens the place's map and shows the halo, never a pin of its own", function()
		assert.is_true(ns.Waypoint.Go(result("buzon de forjaz"), "buzon de forjaz"))
		assert.are.same({ "SetMapID", 1455 }, find("SetMapID"))
		assert.is_nil(find("SetUserWaypoint"))
		assert.is_nil(find("SuperTrack"))
		assert.is_table(ns.Preview.shown)
		assert.are.equal(0, #ChatLog)
	end)

	it("doesn't change the map when it is already open", function()
		map.mapID = 1455
		ns.Waypoint.Go(result("buzon de forjaz"))
		assert.is_nil(find("SetMapID"))
	end)

	it("for a result at many places, stays on the open map if one is on it, else goes to the nearest", function()
		local many = { id = 9, name = "Hilo", mapID = 1453, x = 0.5, y = 0.5, areas = {
			{ mapID = 1453, points = { 0.5, 0.5 } }, { mapID = 1455, points = { 0.3, 0.6 } } } }
		assert.are.equal(1455, ns.Waypoint.MapFor(many, 1455)) -- not its first place (1453)
		assert.are.equal(1453, ns.Waypoint.MapFor(many, 1453))
		-- no open map known, nor the player's place: its first place
		assert.are.equal(1453, ns.Waypoint.MapFor(many, nil))
		assert.are.equal(1455, ns.Waypoint.MapFor({ mapID = 1455, x = 0.1, y = 0.1 }, 1453))
		-- a place of a neighbouring zone whose coordinates land on the open map (rectangles overlap
		-- at the edges): its own map, not the open one (#479)
		local edge = { id = 10, name = "Lupo", mapID = 1426, x = 0.99, y = 0.5,
			areas = { { mapID = 1426, points = { 0.99, 0.5 } } } }
		local project = ns.PositionOnMap
		ns.PositionOnMap = function() return 0.01, 0.5 end -- as if it fell inside Forjaz
		assert.are.equal(1426, ns.Waypoint.MapFor(edge, 1455))
		ns.PositionOnMap = project
		assert.are.equal(1415, ns.Waypoint.MapFor(edge, 1415)) -- the continent it is in: stays
		assert.is_true(ns.Preview.OnSeveralMaps(many.areas))
		assert.is_false(ns.Preview.OnSeveralMaps({ { mapID = 1453, points = { 0.1, 0.1 } } }))
	end)

	it("opens the zone of an item listed under it, even when its places show on the open map (#404)", function()
		local part = { id = 9, name = "Hilo burdo", mapID = 1455, x = 0.3, y = 0.4, zonePart = true, zoneID = 1455,
			sources = { { name = "Fillius", mapID = 1455, x = 0.3, y = 0.4 } } }
		assert.are.equal(1455, ns.Waypoint.MapFor(part, 1426)) -- from Dun Morogh, where Forjaz shows too
		assert.are.equal(1455, ns.Waypoint.MapFor(part, 1455))
		assert.are.equal(9001, ns.Waypoint.MapFor(part, 9001)) -- a map inside that zone: stays
	end)

	it("keeps the list in the side panel, to pick the next result", function()
		ns.SearchBar.box:SetText("buzon")
		ns.SearchBar.Search()
		ns.SearchBar.placement = "panel"
		local first = ns.Results.FirstResult()
		ns.Waypoint.Go(first, "buzon")
		assert.is_true(ns.Results.frame:IsShown())
		assert.are.equal(first, ns.Results.lines[ns.Results.selected].result) -- its row stays chosen
		assert.is_table(ns.Preview.shown)
	end)

	it("shows a recent search's results in the side panel, with it chosen", function()
		ns.SearchBar.box:SetText("buzon")
		ns.SearchBar.Search()
		local first = ns.Results.FirstResult()
		ns.Results.Hide()
		ns.SearchBar.box:SetText("")
		ns.SearchBar.placement = "panel"
		ns.SidePanel = { IsShowingDetails = function() return false end, Body = function() return ns.Results.frame:GetParent() end }
		assert.is_true(ns.Waypoint.GoBack({ key = first.item.key, text = "buzon" }))
		assert.is_true(ns.Results.frame:IsShown())
		assert.are.equal(first.item, ns.Results.lines[ns.Results.selected].result.item)
	end)

	it("closes the list, leaves the box and keeps the place drawn until another click", function()
		ns.SearchBar.box:SetFocus()
		ns.SearchBar.box:SetText("buzon")
		ns.SearchBar.Search()
		assert.is_true(ns.Results.frame:IsShown())
		ns.Waypoint.Go(ns.Results.FirstResult(), "buzon")
		assert.is_false(ns.Results.frame:IsShown())
		assert.is_false(ns.SearchBar.box:HasFocus())
		assert.is_table(ns.Preview.shown)
		RunTimers()
		assert.is_table(ns.Preview.shown) -- the pulse stops, the place stays
		map:OnMapChanged()
		assert.is_table(ns.Preview.shown) -- drawn again on the map
		ns.Preview.Show({ mapID = 1453, x = 0.9, y = 0.9 }) -- hovering another row
		ns.Preview.Hide() -- and leaving it
		assert.is_table(ns.Preview.shown)
		assert.is_table(ns.Preview.pinned)
	end)

	it("a whole map (a zone) forgets the pinned place", function()
		ns.Waypoint.Go(result("buzon de forjaz"))
		assert.is_table(ns.Preview.pinned)
		ns.Waypoint.Go({ item = { key = "zone", entry = { name = "Dun Morogh", mapID = 1426, x = 0.5, y = 0.5, isMap = true } } })
		assert.is_nil(ns.Preview.pinned)
	end)

	it("remembers how often and what was chosen, newest first, without repeats", function()
		ns.Waypoint.Go(result("buzon de forjaz"), "forjaz")
		ns.Waypoint.Go(result("museo"), "museo")
		ns.Waypoint.Go(result("buzon de forjaz"), "buzon")
		assert.are.equal(2, MapScoutDB.frequency["p:1"].count)
		assert.are.equal(1, MapScoutDB.frequency["p:2"].count)
		local history = MapScoutCharDB.history
		assert.are.same({ "p:1", "p:2" }, { history[1].key, history[2].key })
		assert.are.equal("buzon", history[1].text)
		for i = 1, 15 do
			ns.Waypoint.Remember({ item = { key = "k" .. i, entry = { name = "x" } } }, "x")
		end
		assert.are.equal(10, #MapScoutCharDB.history)
	end)

	it("tells other addons the result that was picked, once, as a copy", function()
		local got = {}
		MapScoutAPI:RegisterCallback("Bridge", "RESULT_CHOSEN", function(event, picked)
			got[#got + 1] = { event, picked }
		end)
		local chosen = result("buzon de forjaz")
		ns.Waypoint.Go(chosen, "forjaz")
		assert.are.equal(1, #got)
		assert.are.equal("RESULT_CHOSEN", got[1][1])
		assert.are.equal("Buzón de Forjaz", got[1][2].name)
		assert.are.equal("p", got[1][2].provider)
		assert.are.equal(chosen.item.key, got[1][2].key)
		got[1][2].name = "changed"
		assert.are.equal("Buzón de Forjaz", chosen.item.entry.name)
		ns.Waypoint.Go(result("sin sitio")) -- nowhere to go: not told
		assert.are.equal(1, #got)
	end)

	it("does nothing for a result without a place", function()
		assert.is_false(ns.Waypoint.Go(result("sin sitio")))
		assert.is_nil(find("SetUserWaypoint"))
	end)

	it("leaves Option/Alt+number to type its letter: there is no number shortcut (#464)", function()
		local box = ns.SearchBar.box
		box:SetText("museo")
		ns.SearchBar.Search()
		local before = map.mapID
		StubGlobals({ IsAltKeyDown = function() return true end })
		box:Run("OnKeyDown", "1")
		assert.are.equal(before, map.mapID)
		box:SetText("museo@") -- what Option+2 writes on a Spanish Mac keyboard
		box:Run("OnTextChanged", true)
		assert.are.equal("museo@", box:GetText())
	end)

	it("goes with Enter to the result selected with the arrows", function()
		local box = ns.SearchBar.box
		box:SetText("buzon")
		ns.SearchBar.Search()
		box:Run("OnArrowPressed", "UP") -- the last one
		local last = ns.Results.lines[ns.Results.selected].result.item.entry
		box:Run("OnEnterPressed")
		assert.are.equal(last.mapID, map.mapID)
	end)

	it("goes on click, and Enter goes to the first result", function()
		ns.SearchBar.box:SetText("museo")
		ns.SearchBar.box:Run("OnEnterPressed")
		assert.are.equal(9001, map.mapID)
		calls = {}
		ns.SearchBar.box:SetText("buzon de forjaz")
		ns.SearchBar.Search()
		local clicked = false
		for _, f in ipairs(FakeFrames) do
			local line = rawget(f, "line")
			if not clicked and f.type == "Button" and line and line.kind == "result" then
				f:Run("OnClick", "LeftButton") -- the first result row (headers come before it)
				clicked = true
			end
		end
		assert.are.same({ "SetMapID", 1455 }, find("SetMapID"))
	end)
end)
