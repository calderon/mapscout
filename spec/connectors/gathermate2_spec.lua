-- MapScout_GatherMate2/GatherMate2.lua and Providers/Gathering.lua: mining veins, herbs and
-- treasure chests
describe("MapScout_GatherMate2/GatherMate2.lua", function()
	local ns, gm, messages
	local MAPS = dofile("spec/fixtures/maps.lua")

	local function coord(x, y) -- GatherMate2's XXXXYYYY00
		return math.floor(x * 10000 + 0.5) * 1000000 + math.floor(y * 10000 + 0.5) * 100
	end

	-- GatherMate2's databases: maps in its saved table and in a storage addon's
	local MINE = {
		[1426] = { [coord(0.10, 0.20)] = 201, [coord(0.30, 0.40)] = 201, [coord(0.50, 0.50)] = 202 },
	}
	local MINE_STORAGE = { [1455] = { [coord(0.60, 0.60)] = 201 } }
	local HERB = { [1426] = { [coord(0.20, 0.20)] = 401 } }
	local CHEST = { [1426] = { [coord(0.70, 0.70)] = 502, [coord(0.75, 0.70)] = 502 } }
	local FISH = { [1426] = { [coord(0.40, 0.90)] = 106 } }
	local NAMES = {
		Mining = { [201] = "Filón de cobre", [202] = "Filón de estaño" },
		["Herb Gathering"] = { [401] = "Flor de paz" },
		Treasure = { [502] = "Cofre maltrecho" },
		Fishing = { [106] = "Banco de salvino mayor" },
	}
	local ENGLISH = { ["Copper Vein"] = "Filón de cobre", ["Tin Vein"] = "Filón de estaño", Peacebloom = "Flor de paz",
		["Battered Chest"] = "Cofre maltrecho", ["Greater Sagefish School"] = "Banco de salvino mayor" }

	local function database(base, storage)
		local db = setmetatable({ __gm2_base_storage = base, __gm2_storage_map = { Midnight = storage or {} } }, {
			__index = function(t, zone)
				return rawget(t, "__gm2_base_storage")[zone] or rawget(t, "__gm2_storage_map").Midnight[zone]
			end,
		})
		return db
	end

	local function newAddon()
		messages = {}
		local addon = { gmdbs = { Mining = database(MINE, MINE_STORAGE), ["Herb Gathering"] = database(HERB),
			Treasure = database(CHEST), Fishing = database(FISH) },
			nodeTextures = { Mining = { [201] = "Mine\\copper.tga" } } }
		function addon:GetNodesForZone(zone, nodeType)
			return pairs(self.gmdbs[nodeType][zone] or {})
		end
		function addon:GetNameForNode(nodeType, id)
			return NAMES[nodeType][id]
		end
		function addon.RegisterMessage(owner, message, fn)
			messages[message] = { owner, fn }
		end
		function addon.UnregisterMessage(_, message)
			messages[message] = nil
		end
		return addon
	end

	local function load(withAddon, own)
		ResetWoW()
		rawset(_G, "MapScoutDataForever", nil)
		gm = withAddon and newAddon() or nil
		local libs = {
			["AceAddon-3.0"] = { GetAddon = function(_, name) return name == "GatherMate2" and gm or nil end },
			["AceLocale-3.0"] = {
				GetLocale = function(_, name) return name == "GatherMate2Nodes" and ENGLISH or nil end,
			},
		}
		StubGlobals({
			C_Map = {
				GetMapInfo = function(id) return MAPS[id] end,
				GetMapChildrenInfo = function() return {} end,
			},
			GetLocale = function() return "esES" end,
			WOW_PROJECT_ID = 18,
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
			LibStub = withAddon and function(name) return libs[name] end or nil,
			C_AddOns = {
				LoadAddOn = function()
					rawset(_G, "MapScoutDataForever", { categories = {
						gathering = own and function() return own end or nil,
					} })
					return true
				end,
				IsAddOnLoadOnDemand = function() return true end,
				GetAddOnMetadata = function() end,
			},
		})
		local map = CreateFrame("Frame", "WorldMapFrame")
		map.ScrollContainer = CreateFrame("Frame", nil, map)
		function map:GetMapID() return 1426 end
		StubGlobals({ WorldMapFrame = map })
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "Core/Packs.lua", "API/MapScoutAPI.lua",
			"API/Registry.lua", "API/Lookups.lua", "API/Callbacks.lua", "API/Utilities.lua", "API/Helpers.lua",
			"API/Extras.lua", "API/Settings.lua", "Search/Query.lua", "Search/Index.lua", "Search/Engine.lua",
			"Providers/Gathering.lua", "UI/Map.lua" }) do
			LoadAddonFile(file, ns)
		end
		LoadConnector("MapScout_GatherMate2", { "GatherMate2.lua" }) -- in a namespace of its own
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		for _ = 1, 30 do
			if PendingTimers() == 0 then break end
			RunTimers()
		end
	end

	local function settle()
		for _ = 1, 30 do
			if PendingTimers() == 0 then break end
			RunTimers()
		end
	end

	local function search(text)
		local list = {}
		for i, r in ipairs((ns.Engine.Search(ns.Query.Parse(text)))) do
			local entry = r.item.entry
			list[i] = ("%s · %s"):format(entry.name, entry.subtitle)
		end
		table.sort(list)
		return list
	end

	local ALL = { "Banco de salvino mayor · Dun Morogh", "Cofre maltrecho · Dun Morogh", "Filón de cobre · Dun Morogh",
		"Filón de cobre · Forjaz", "Filón de estaño · Dun Morogh", "Flor de paz · Dun Morogh" }

	it("does nothing without GatherMate2, and the help says where nodes come from", function()
		load(false)
		assert.are.same({}, search("@mena"))
		local record = ns.Registry.Get("gathering")
		assert.is_true(record.enabled)
		assert.matches("/gathermate", record.spec.description, 1, true)
		assert.matches(ns.L.GATHERING_HELP_TREASURE, record.spec.description, 1, true)
		assert.matches(ns.L.GATHERING_HELP_FISHING, record.spec.description, 1, true)
		-- and an @ search of them says it too (#402)
		local empty = {}
		for _, category in ipairs(record.spec.categories) do
			empty[category.id] = category.empty
		end
		assert.are.same({ treasure = ns.L.GATHERING_HELP_TREASURE, fishing = ns.L.GATHERING_HELP_FISHING }, empty)
	end)

	it("gives one result per kind of node and map, with all its spots", function()
		load(true)
		assert.are.same(ALL, search("@gathering"))
		local copper
		for _, entry in ipairs(ns.Registry.Get("gathering").entries) do
			if entry.id == "gm:ore:1426:201" then
				copper = entry
			end
		end
		assert.are.equal("ore", copper.category)
		assert.are.equal("Mine\\copper.tga", copper.icon) -- the node's own icon
		for _, entry in ipairs(ns.Registry.Get("gathering").entries) do
			if entry.id == "gm:herb:1426:401" then
				assert.are.equal(ns.Gathering.KINDS.herb.icon, entry.icon) -- none known: the kind's
			end
		end
		assert.are.same({ { mapID = 1426, points = { 0.1, 0.2, 0.3, 0.4 } } }, (function()
			local spots = AsPlaces(copper.spots)
			table.sort(spots[1].points) -- pairs() order: compare the values
			return spots
		end)())
		assert.are.equal(1426, copper.mapID)
		-- with nodes, the help is gone
		assert.is_nil(ns.Registry.Get("gathering").spec.description:find("/gathermate", 1, true))
		assert.is_nil(ns.Registry.Get("gathering").spec.description:find(ns.L.GATHERING_HELP_TREASURE, 1, true))
	end)

	it("finds treasure chests by @chest and @treasure, in Spanish and English, and by their names", function()
		load(true)
		for _, text in ipairs({ "@cofre", "@cofres", "@tesoro", "@chest", "@treasure", "@treasures", "maltrecho",
			"battered chest" }) do
			assert.are.same({ "Cofre maltrecho · Dun Morogh" }, search(text), text)
		end
	end)

	it("finds fishing pools by @fishing and @pesca, and by their names; @banco stays the bank's", function()
		load(true)
		for _, text in ipairs({ "@pesca", "@peces", "@fishing", "@pool", "salvino", "sagefish" }) do
			assert.are.same({ "Banco de salvino mayor · Dun Morogh" }, search(text), text)
		end
		assert.is_nil(ns.Registry.Get("gathering").spec.description:find(ns.L.GATHERING_HELP_FISHING, 1, true))
		for _, category in ipairs(ns.Registry.Get("gathering").spec.categories) do
			assert.is_nil(category.empty) -- pools and chests found: nothing to explain
		end
	end)

	it("joins an item's plants and veins to its sources: herbs by name, any node by what was looted from it (#467)", function()
		load(true, { names = { [1731] = { esES = "Filón de cobre" } }, maps = { [1426] = { ore = { [1731] = { 1000, 2000 } } } } })
		settle()
		ns.ClearPlaces()
		local wolf = { kind = "npc", id = "2447:npc:9", name = "Lobo", mapID = 1426, x = 0.5, y = 0.5 }
		local herb = ns.SourcesOf({ id = 2447, name = "Flor de paz", sources = { wolf } })
		assert.are.equal(2, #herb)
		local node = herb[2]
		assert.are.same({ "node", "Flor de paz", ns.L.ITEMS_KIND_HERB }, { node.kind, node.name, node.subtitle })
		assert.are.same({ { mapID = 1426, points = { 0.2, 0.2 } } }, AsPlaces(node.areas)) -- each spot a point
		-- a vein looted (its "object" source is the pack's node): that source becomes the node,
		-- with every spot of that name, ours and GatherMate2's
		local vein = { kind = "object", id = "2770:object:1731", name = "?", mapID = 1426, x = 0.1, y = 0.2 }
		local ore = ns.SourcesOf({ id = 2770, name = "Mineral de cobre", sources = { vein, wolf } })
		assert.are.equal(2, #ore)
		assert.are.equal(wolf, ore[1])
		assert.are.same({ "node", "Filón de cobre", ns.L.ITEMS_KIND_ORE }, { ore[2].kind, ore[2].name, ore[2].subtitle })
		local maps = {}
		for _, area in ipairs(AsPlaces(ore[2].areas)) do
			maps[area.mapID] = (maps[area.mapID] or 0) + 1
		end
		-- the pack's spot in Dun Morogh (where the pack has veins, GatherMate2's are left out) and GatherMate2's in Forjaz
		assert.are.same({ [1426] = 1, [1455] = 1 }, maps)
		-- a vein is not joined by name, and nothing on a part the list made of the item
		assert.are.equal(1, #ns.SourcesOf({ id = 2771, name = "Filón de estaño", sources = { wolf } }))
		assert.are.equal(1, #ns.SourcesOf({ id = 2447, name = "Flor de paz", sources = { wolf }, zonePart = true }))
		-- Gathering off: no nodes
		ns.Registry.SetEnabled("gathering", false)
		ns.ClearPlaces()
		assert.are.equal(1, #ns.SourcesOf({ id = 2447, name = "Flor de paz", sources = { wolf } }))
	end)

	it("reads nothing of a category that is off, and builds again when it is turned on", function()
		load(true)
		ns.Registry.SetCategoryEnabled("gathering", "treasure", false)
		settle()
		for _, entry in ipairs(ns.Registry.Get("gathering").entries) do
			assert.are_not.equal("treasure", entry.category)
		end
		-- no chests because they are off: no help about chests
		assert.is_nil(ns.Registry.Get("gathering").spec.description:find(ns.L.GATHERING_HELP_TREASURE, 1, true))
		ns.Registry.SetCategoryEnabled("gathering", "treasure", true)
		settle()
		assert.are.same(ALL, search("@gathering"))
	end)

	it("is found by @ore and @herb, in Spanish and English, plurals too, and by the node's names", function()
		load(true)
		local ores = { "Filón de cobre · Dun Morogh", "Filón de cobre · Forjaz", "Filón de estaño · Dun Morogh" }
		for _, text in ipairs({ "@mena", "@menas", "@ore", "@ores", "@veta", "@filon" }) do
			assert.are.same(ores, search(text), text)
		end
		for _, text in ipairs({ "@hierba", "@hierbas", "@herb", "@herbs" }) do
			assert.are.same({ "Flor de paz · Dun Morogh" }, search(text), text)
		end
		assert.are.same({ "Filón de cobre · Dun Morogh", "Filón de cobre · Forjaz" }, search("cobre"))
		assert.are.same({ "Filón de cobre · Dun Morogh", "Filón de cobre · Forjaz" }, search("copper vein"))
		assert.are.same({ "Filón de cobre · Forjaz" }, search("@mena cobre forjaz"))
		assert.are.same({ "Flor de paz · Dun Morogh" }, search("peacebloom"))
	end)

	it("shows the pack's chests, and GatherMate2's are left out on that map", function()
		load(true, { names = { [106319] = { esES = "Cofre maltrecho", enUS = "Battered Chest" } },
			maps = { [1426] = { treasure = { [106319] = { 7000, 7000, 7500, 7000 } } } } })
		local found = search("@cofre")
		assert.are.same({ "Cofre maltrecho · Dun Morogh" }, found)
		local chest = ns.Registry.Get("gathering").entries
		local ours
		for _, entry in ipairs(chest) do
			if entry.id == "pack:treasure:1426:106319" then
				ours = entry
			end
		end
		assert.are.same({ { mapID = 1426, points = { 0.7, 0.7, 0.75, 0.7 } } }, AsPlaces(ours.spots))
		assert.are.same({ "Cofre maltrecho · Dun Morogh" }, search("battered chest"))
	end)

	it("leaves out a kind of node on a map where our pack has that kind", function()
		load(true, { maps = { [1426] = { ore = { { 1 } } } } })
		assert.are.same({ "Banco de salvino mayor · Dun Morogh", "Cofre maltrecho · Dun Morogh", "Filón de cobre · Forjaz",
			"Flor de paz · Dun Morogh" }, search("@gathering"))
		assert.is_true(ns.Gathering.Covers({ maps = { [1426] = { ore = { 1 } } } }, "ore", 1426))
		assert.is_false(ns.Gathering.Covers({ maps = { [1426] = { ore = {} } } }, "ore", 1426))
		assert.is_false(ns.Gathering.Covers(nil, "ore", 1426))
	end)

	it("keeps nothing and listens to nothing while it is off, and builds again when GatherMate2 changes", function()
		load(true)
		assert.is_truthy(messages.GatherMate2NodeAdded)
		ns.Registry.SetEnabled("gathering", false)
		settle()
		assert.are.same({}, search("cobre"))
		assert.are.same({}, ns.Registry.Get("gathering").entries)
		assert.is_nil(messages.GatherMate2NodeAdded)
		ns.Registry.SetEnabled("gathering", true)
		settle()
		assert.are.same(ALL, search("@gathering"))
		-- a node gathered on a new map
		HERB[1455] = { [coord(0.4, 0.4)] = 401 }
		messages.GatherMate2NodeAdded[2]("GatherMate2NodeAdded")
		settle()
		HERB[1455] = nil
		assert.are.same({ "Flor de paz · Dun Morogh", "Flor de paz · Forjaz" }, search("@hierba"))
	end)

	it("picks a real spot near the middle as the result's own point", function()
		load(false)
		assert.are.same({ 0.5, 0.5 }, { ns.Gathering.Middle({ 0.1, 0.1, 0.5, 0.5, 0.9, 0.9 }) })
		assert.are.same({ 0.2, 0.2 }, { ns.Gathering.Middle({ 0.2, 0.2 }) })
	end)
end)
