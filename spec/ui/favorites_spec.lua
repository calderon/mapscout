-- UI/Favorites.lua: favorite results (the menu's action, first in the
-- results, a star in the list, listed in the empty box)
describe("favorites", function()
	local ns, map, box
	local MAPS = dofile("spec/fixtures/maps.lua")
	local STAR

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
			"Search/Query.lua", "Search/Suggest.lua", "Search/Index.lua", "Search/Engine.lua", "Search/Coordinates.lua",
			"UI/Map.lua", "UI/SearchBar.lua", "UI/Preview.lua", "UI/Results.lua", "UI/Suggestions.lua", "UI/Waypoint.lua",
			"UI/Menu.lua", "UI/Favorites.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		MapScoutAPI:RegisterProvider("p", { name = "P" }):SetEntries({
			{ id = 1, name = "Banco", mapID = 1455, x = 0.3, y = 0.6 },
			{ id = 2, name = "Banco de Forjaz", mapID = 1455, x = 0.5, y = 0.5 },
			{ id = 3, name = "Museo", mapID = 1455, x = 0.4, y = 0.4 },
		})
		box = ns.SearchBar.box
		STAR = ns.Favorites.STAR
	end)

	local function search(text)
		return ns.Engine.Search(ns.Query.Parse(text))
	end

	local function names(results)
		local list = {}
		for i, result in ipairs(results) do
			list[i] = result.item.entry.name
		end
		return list
	end

	local function find(name)
		for _, result in ipairs(search(name)) do
			if result.item.entry.name == name then
				return result
			end
		end
	end

	local function menuTexts(result)
		local list = {}
		for i, each in ipairs(ns.Menu.For(result)) do
			list[i] = each.text
		end
		return list
	end

	it("the menu adds a result to the favorites and then removes it", function()
		local result = find("Banco de Forjaz")
		assert.same({ "Add to favorites" }, menuTexts(result))
		ns.Menu.For(result)[1].action.OnClick(result)
		assert.is_true(ns.Favorites.Is(result))
		assert.are.equal("Banco de Forjaz", MapScoutDB.favorites["p:2"].name)
		assert.same({ "Remove from favorites" }, menuTexts(result))
		ns.Menu.For(result)[1].action.OnClick(result)
		assert.is_false(ns.Favorites.Is(result))
		assert.is_nil(MapScoutDB.favorites["p:2"])
	end)

	it("a source row stands for its result", function()
		local result = find("Museo")
		local source = { item = { entry = { name = "A vendor" }, key = result.item.key }, parent = result }
		ns.Favorites.Toggle(source)
		assert.is_true(ns.Favorites.Is(result))
		assert.are.equal("Museo", MapScoutDB.favorites["p:3"].name)
	end)

	it("typed coordinates can't be a favorite", function()
		local point = ns.Coordinates.Result(ns.Query.Parse("45 67"), 1455)
		assert.is_table(point)
		assert.same({}, menuTexts(point))
		assert.is_false(ns.Favorites.CanBe(point))
	end)

	it("a favorite goes first among the results that match", function()
		assert.same({ "Banco", "Banco de Forjaz" }, names(search("banco")))
		ns.Favorites.Add(find("Banco de Forjaz"))
		assert.same({ "Banco de Forjaz", "Banco" }, names(search("banco")))
		-- and only when it matches: other texts are not changed
		assert.same({ "Museo" }, names(search("museo")))
	end)

	it("a typo match doesn't go first, even for a favorite", function()
		ns.Favorites.Add(find("Museo"))
		local results = search("mueso")
		assert.same({ "Museo" }, names(results))
		assert.is_true(results[1].fuzzy)
		assert.is_true(results[1].score < ns.Engine.FAVORITE_SCORE)
	end)

	it("its row has a star before the name; its source rows don't", function()
		local result = find("Banco")
		ns.Favorites.Add(result)
		assert.are.equal(STAR .. " Banco", ns.Results.RowText({ kind = "result", result = result, text = "Banco" }))
		assert.are.equal("A vendor", ns.Results.RowText({ kind = "result", source = true, result = result, text = "A vendor" }))
		assert.are.equal("Museo", ns.Results.RowText({ kind = "result", result = find("Museo"), text = "Museo" }))
	end)

	it("the empty box lists the favorites alphabetically, then the recent searches without them", function()
		ns.Waypoint.Go(find("Museo"), "museo")
		ns.Waypoint.Go(find("Banco"), "banco")
		ns.Favorites.Add(find("Banco de Forjaz"))
		ns.Favorites.Add(find("Banco"))
		box:SetFocus()
		box:Run("OnEditFocusGained")
		local labels = {}
		for i, item in ipairs(ns.Suggestions.list) do
			labels[i] = item.label
		end
		assert.same({ STAR .. " Banco", STAR .. " Banco de Forjaz", "Museo", "Clear recent searches" }, labels)
	end)

	it("with only favorites, there is no row to clear the recent searches", function()
		ns.Favorites.Add(find("Museo"))
		box:SetFocus()
		box:Run("OnEditFocusGained")
		assert.are.equal(1, #ns.Suggestions.list)
		assert.are.equal(STAR .. " Museo", ns.Suggestions.list[1].label)
	end)

	it("Enter on a favorite of the empty box goes there", function()
		ns.Favorites.Add(find("Museo"))
		box:SetFocus()
		box:Run("OnEditFocusGained")
		assert.is_true(ns.Suggestions.Accept())
		assert.are.equal("Museo", box:GetText())
		assert.are.equal("p:3", ns.Waypoint.History()[1].key)
	end)

	it("choosing it in the menu searches again instead of closing the list", function()
		local root
		StubGlobals({ MenuUtil = { CreateContextMenu = function(owner, build)
			root = { items = {} }
			function root:CreateTitle(text) table.insert(self.items, { title = text }) end
			function root:CreateButton(text, fn) table.insert(self.items, { text = text, fn = fn }) end
			build(owner, root)
			return CreateFrame("Frame")
		end } })
		local searched = 0
		ns.SearchBar.Listen(function()
			searched = searched + 1
		end)
		local hidden = false
		ns.Results.Hide = function() hidden = true end
		local result = find("Museo")
		assert.is_true(ns.Menu.Open(CreateFrame("Button"), result))
		assert.are.equal("Add to favorites", root.items[2].text)
		root.items[2].fn()
		assert.is_true(ns.Favorites.Is(result))
		assert.are.equal(1, searched)
		assert.is_false(hidden)
	end)
end)
