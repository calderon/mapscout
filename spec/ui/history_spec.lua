-- The recent searches: what the empty search box shows (UI/Suggestions.lua),
-- going back to one (UI/Waypoint.lua) and clearing them
describe("recent searches", function()
	local ns, map, box
	local MAPS = dofile("spec/fixtures/maps.lua")

	before_each(function()
		ResetWoW()
		StubGlobals({
			C_Map = {
				GetMapInfo = function(id) return MAPS[id] end,
				CanSetUserWaypointOnMap = function() return true end,
				SetUserWaypoint = function() end,
			},
			UiMapPoint = { CreateFromCoordinates = function(id, x, y) return { mapID = id, x = x, y = y } end },
			C_XMLUtil = { GetTemplateInfo = function() return { type = "EditBox" } end },
		})
		map = CreateFrame("Frame", "WorldMapFrame")
		map.ScrollContainer = CreateFrame("Frame", nil, map)
		local canvas = CreateFrame("Frame", nil, map.ScrollContainer)
		map.mapID = 1453
		function map:GetMapID() return self.mapID end
		function map:SetMapID(id) self.mapID = id end
		function map:GetCanvas() return canvas end
		function map:OnMapChanged() end
		StubGlobals({ WorldMapFrame = map })
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua",
			"Search/Query.lua", "Search/Suggest.lua", "Search/Index.lua", "Search/Engine.lua", "UI/Map.lua", "UI/SearchBar.lua",
			"UI/Preview.lua", "UI/Results.lua", "UI/Suggestions.lua", "UI/Waypoint.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		MapScoutAPI:RegisterProvider("p", { name = "P" }):SetEntries({
			{ id = 1, name = "Buzón de Forjaz", mapID = 1455, x = 0.3, y = 0.6 },
			{ id = 2, name = "Museo", mapID = 1455, x = 0.5, y = 0.5 },
		})
		box = ns.SearchBar.box
	end)

	local function choose(text)
		ns.Waypoint.Go(ns.Engine.Search(ns.Query.Parse(text))[1], text)
	end

	local function focus()
		box:SetFocus()
		box:Run("OnEditFocusGained")
	end

	local function shown()
		local list = {}
		if ns.Suggestions.IsShown() then
			for i, item in ipairs(ns.Suggestions.list) do
				list[i] = item.label
			end
		end
		return list
	end

	it("Index.Find finds an item by its key, only while its provider is on", function()
		assert.are.equal("Museo", ns.Index.Find("p:2").entry.name)
		assert.is_nil(ns.Index.Find("p:9"))
		assert.is_nil(ns.Index.Find("nokey"))
		ns.Registry.SetEnabled("p", false)
		assert.is_nil(ns.Index.Find("p:2"))
	end)

	it("an empty box with the focus shows the last choices, newest first, and a row to clear them", function()
		focus()
		assert.are.same({}, shown()) -- nothing chosen yet: no list
		box:ClearFocus()
		choose("buzon")
		choose("museo")
		box:SetText("")
		focus()
		assert.are.same({ "Museo", "Buzón de Forjaz", ns.L.HISTORY_CLEAR }, shown())
		assert.are.equal("buzon", ns.Suggestions.list[2].name) -- what was typed, greyed
		assert.is_nil(ns.Suggestions.list[1].name) -- the same as the name: not repeated
	end)

	it("hides once something is typed", function()
		choose("museo")
		box:SetText("")
		focus()
		assert.are.equal(2, #shown())
		box:SetText("b")
		box:Run("OnTextChanged", true)
		assert.are.same({}, shown())
		box:SetText("")
		box:Run("OnTextChanged", true) -- deleted again: back
		assert.are.equal(2, #shown())
	end)

	it("Enter goes to the chosen place again, with its text back in the box", function()
		choose("buzon")
		choose("museo")
		box:SetText("")
		focus()
		box:Run("OnArrowPressed", "DOWN")
		box:Run("OnEnterPressed")
		assert.are.equal("buzon", box:GetText())
		assert.are.equal(1455, map:GetMapID())
		assert.are.equal("Buzón de Forjaz", ns.Preview.pinned.name)
		assert.are.equal("p:1", MapScoutCharDB.history[1].key) -- first again
		assert.are.equal(2, #MapScoutCharDB.history)
	end)

	it("Tab only puts what was typed back in the box and searches", function()
		choose("buzon")
		ns.Preview.Unpin()
		box:SetText("")
		focus()
		box:Run("OnTabPressed")
		assert.are.equal("buzon", box:GetText())
		assert.are.equal("buzon", ns.SearchBar.last.text)
		assert.is_nil(ns.Preview.pinned) -- not gone there
		assert.is_true(box:HasFocus())
	end)

	it("a choice that can't be found any more searches its text again", function()
		choose("museo")
		ns.Registry.SetEnabled("p", false)
		box:SetText("")
		focus()
		box:Run("OnEnterPressed")
		assert.are.equal("museo", box:GetText())
		assert.are.equal("museo", ns.SearchBar.last.text)
		assert.is_true(box:HasFocus())
	end)

	it("the last row clears the history", function()
		choose("buzon")
		choose("museo")
		box:SetText("")
		focus()
		ns.Suggestions.rows[3]:Run("OnMouseDown", "LeftButton")
		assert.are.same({}, MapScoutCharDB.history)
		assert.are.same({}, shown())
		focus()
		assert.are.same({}, shown())
	end)

	it("coordinates are never remembered", function()
		ns.Waypoint.Remember({ noRemember = true, item = { key = "coords", entry = { name = "45, 50" } } }, "45 50")
		assert.are.same({}, MapScoutCharDB.history)
	end)
end)
