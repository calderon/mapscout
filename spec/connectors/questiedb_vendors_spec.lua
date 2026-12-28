-- MapScout_QuestieDB/QuestieDBVendors.lua: where to buy an item, from QuestieDB's items
describe("MapScout_QuestieDB/QuestieDBVendors.lua", function()
	local ns
	local q -- the connector's own namespace
	local MAPS = dofile("spec/fixtures/maps.lua")
	local HERE = { [1537] = { { 30, 60 } } }
	local NPCS = {
		[1214] = { name = "Aldren Córdono", friendly = "A", spawns = HERE },
		[66] = { name = "Tharynn", friendly = "AH", spawns = HERE },
		[3364] = { name = "Vendedora de la Horda", friendly = "H", spawns = HERE },
		[77] = { name = "Sin sitio", friendly = "AH" },
	}
	local ITEMS = {
		[2321] = { name = "Hilo refinado", raw = "Fine Thread", vendors = { 1214, 66 } },
		[8343] = { name = "Hilo grueso", raw = "Heavy Thread", vendors = { 66, 3364, 77 } },
		[9999] = { name = "Solo Horda", raw = "Horde Only", vendors = { 3364 } },
		[2589] = { name = "Paño de lino", raw = "Linen Cloth" }, -- not sold
		[5000] = { name = "Colmillo", raw = "Fang", npcDrops = { 40, 41 }, objectDrops = { 900 }, itemDrops = { 2589 } },
	}
	local OBJECTS = { [900] = { name = "Cofre maltrecho", spawns = HERE } }
	local PACK = {
		items = {
			[2589] = { names = { esES = "Paño de lino" }, sources = { { "npc", 40, points = { { 1426, 1000, 1000 } } } } },
			[2321] = { names = { esES = "Hilo refinado" }, sources = {
				{ "vendor", 1214, points = { { 1455, 3000, 4000 } }, price = 1012 },
			} },
		},
		npcs = { [40] = { esES = "Minero kóbold" }, [1214] = { esES = "Aldren Córdono" } },
	}

	local function load(withDB)
		ResetWoW()
		rawset(_G, "MapScoutDataForever", nil)
		local db = withDB and {
			RequireContract = function(n) return n == 4 end,
			contractVersion = 4,
			Enum = { npcFlags = {}, raceMaskById = {} },
			Quest = { GetAllIds = function() return {} end },
			Npc = {
				GetAllIds = function() return {} end,
				name = function(id) return NPCS[id].name end,
				friendlyToFaction = function(id) return NPCS[id].friendly end,
				spawns = function(id) return NPCS[id].spawns end,
			},
			Item = {
				GetAllIds = function()
					local ids = {}
					for id in pairs(ITEMS) do ids[#ids + 1] = id end
					table.sort(ids)
					return ids
				end,
				name = function(id) return ITEMS[id].name end,
				GetRaw = function(id, key) return key == "name" and ITEMS[id].raw or nil end,
				vendors = function(id) return ITEMS[id].vendors end,
				npcDrops = function(id) return ITEMS[id].npcDrops end,
				objectDrops = function(id) return ITEMS[id].objectDrops end,
				itemDrops = function(id) return ITEMS[id].itemDrops end,
			},
			Object = {
				name = function(id) return OBJECTS[id] and OBJECTS[id].name end,
				spawns = function(id) return OBJECTS[id] and OBJECTS[id].spawns end,
			},
		} or nil
		StubGlobals({
			C_Map = {
				GetMapInfo = function(id) return MAPS[id] end,
				GetMapChildrenInfo = function(root)
					if root ~= 947 then return {} end
					local list = {}
					for _, info in pairs(MAPS) do list[#list + 1] = info end
					return list
				end,
				GetAreaInfo = function(areaID) return areaID == 1537 and "Forjaz" or nil end,
			},
			C_QuestLog = { GetNumQuestLogEntries = function() return 0 end },
			UnitLevel = function() return 10 end,
			UnitRace = function() return "Enano", "Dwarf", 3 end,
			UnitClass = function() return "Guerrero", "WARRIOR", 1 end,
			UnitFactionGroup = function() return "Alliance" end,
			GetLocale = function() return "esES" end,
			LibQuestieDB = db,
			WOW_PROJECT_ID = 18,
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
			C_AddOns = {
				LoadAddOn = function()
					rawset(_G, "MapScoutDataForever", { categories = { items = function() return PACK end } })
					return true
				end,
				IsAddOnLoadOnDemand = function() return true end,
				GetAddOnMetadata = function() end,
			},
		})
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Locales/enUS.lua", "Locales/esES.lua", "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua",
			"Core/Packs.lua", "Core/Recorder.lua", "Core/RecorderQuests.lua", "Core/RecorderLoot.lua",
			"API/MapScoutAPI.lua", "API/Registry.lua", "API/Lookups.lua", "API/Callbacks.lua", "API/Utilities.lua",
			"API/Helpers.lua", "API/Extras.lua", "API/Settings.lua", "Search/Query.lua", "Search/Index.lua", "Search/Engine.lua",
			"Providers/Items.lua" }) do
			LoadAddonFile(file, ns)
		end
		q = LoadConnector("MapScout_QuestieDB", { "QuestieDB.lua", "QuestieDBVendors.lua" })
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		for _ = 1, 20 do
			if PendingTimers() == 0 then break end
			RunTimers()
		end
	end

	local function settle()
		for _ = 1, 20 do
			if PendingTimers() == 0 then break end
			RunTimers()
		end
	end

	local function entry(id)
		for _, e in ipairs(ns.Registry.Get("items").entries) do
			if e.id == id then
				return e
			end
		end
	end

	local function vendorsOf(id)
		local list = {}
		for _, source in ipairs(entry(id) and ns.SourcesOf(entry(id)) or {}) do
			local npc = source.id:match("vendor:(%d+)$")
			if npc then
				list[#list + 1] = tonumber(npc)
			end
		end
		table.sort(list)
		return list
	end

	it("adds where an item drops: its creatures (areas shared), objects and containers, the pack's winning", function()
		load(true)
		local wolf = { names = { esES = "Lobo" }, shaped = { { mapID = 1426, points = { 0.2, 0.2 } } } }
		q.QuestieCreatures = { -- 40: can't be fought
			Get = function(id) return id == 41 and wolf or nil end,
			Zones = function(id) return id == 41 and { 1426 } or nil end,
		}
		local list = q.QuestieVendors.SourcesOf(5000)
		local ids = {}
		for i, source in ipairs(list) do
			ids[i] = source.id
		end
		assert.are.same({ "npc:41", "object:900", "item:2589" }, ids)
		assert.are.equal(wolf.shaped, list[1].areas) -- shared, not copied
		assert.are.equal("Lobo", list[1].name)
		assert.are.equal("Cofre maltrecho", list[2].name)
		assert.are.equal(ns.L.ITEMS_FROM_BAGS, list[3].subtitle)
		for _, source in ipairs(list) do
			assert.are.equal("questiedb", source.origin) -- for its tooltip (#412)
		end
		-- worked out again (another search): the same tables
		assert.are.equal(list[1], q.QuestieVendors.SourcesOf(5000)[1])
		-- a creature the pack has as a source of that item is the pack's
		local linen = ns.Items.Entry(PACK, 2589, PACK.items[2589], "esES", nil, "Alliance",
			{ names = { esES = "Paño de lino" }, sources = { ns.Items.DropSource("npc", 40, "Minero", wolf.shaped) } }, {})
		assert.are.equal(1, #linen.sources)
		q.QuestieCreatures = nil
	end)

	it("leaves out a chest or a container of random loot (#734)", function()
		load(true)
		assert.are.equal(1, q.QuestieVendors.lootCounts.object[900]) -- counted while the items were looked at
		assert.are.equal(1, q.QuestieVendors.lootCounts.item[2589])
		local function ids()
			local list = {}
			for _, source in ipairs(q.QuestieVendors.SourcesOf(5000)) do
				list[#list + 1] = source.id
			end
			return list
		end
		assert.are.same({ "object:900", "item:2589" }, ids())
		load(true) -- the sources are made once a session: a new one, where both drop many items
		local many = q.QuestieVendors.RANDOM_LOOT + 1
		q.QuestieVendors.lootCounts = { object = { [900] = many }, item = { [2589] = many } } -- a world chest, a lockbox
		assert.are.same({}, ids())
	end)

	it("keeps of each item only its names and the maps of its sources (#384)", function()
		load(true)
		q.QuestieCreatures = { Zones = function(id) return id == 41 and { 1426 } or nil end }
		local who = { locale = "esES", faction = "A" }
		local cache = { npcs = {}, creatures = {}, objects = {}, containers = {}, lists = {} }
		local fang = q.QuestieVendors.ItemFor(5000, who, cache)
		assert.are.same({ names = { esES = "Colmillo", enUS = "Fang" }, zones = { 1426, 1455 } }, fang)
		-- the same maps: the same list, shared
		assert.are.equal(q.QuestieVendors.ItemFor(2321, who, cache).zones, q.QuestieVendors.ItemFor(8343, who, cache).zones)
		assert.is_nil(q.QuestieVendors.ItemFor(9999, who, cache)) -- only the other faction sells it
		assert.is_nil(q.QuestieVendors.ItemFor(2589, who, cache)) -- nothing of it
		-- the result keeps no sources: they are worked out when a search needs them
		assert.is_nil(entry(8343).sources)
		assert.are.same({ 1455 }, entry(8343).zones)
		q.QuestieCreatures = nil
	end)

	it("tells what a creature drops, noted while the items are walked (#560)", function()
		load(true)
		q.QuestieVendors.drops = {}
		local who = { locale = "esES", faction = "A" }
		local cache = { npcs = {}, creatures = {}, objects = {}, containers = {}, lists = {} }
		q.QuestieVendors.ItemFor(5000, who, cache)
		assert.are.same({ 5000 }, ns.Lookups.Ask("creatureDrops", 40))
		assert.are.same({ 5000 }, ns.Lookups.Ask("creatureDrops", 41))
		assert.is_nil(ns.Lookups.Ask("creatureDrops", 99))
		assert.are.equal("string", type(q.QuestieVendors.drops[40])) -- kept as a string, not a table
	end)

	it("does nothing without QuestieDB", function()
		load(false)
		assert.is_nil(q.QuestieVendors)
		assert.is_nil(entry(8343))
	end)

	it("has no option of its own: its vendors are sources of @item's results", function()
		load(true)
		assert.is_nil(ns.Registry.Get("questiedb-vendors"))
		assert.are.same({ 66 }, vendorsOf(8343)) -- not the Horde's, nor one without a place
		local source = ns.SourcesOf(entry(8343))[1]
		assert.are.same({ "Tharynn", "Vendedor" }, { source.name, source.subtitle }) -- no price
		assert.are.equal("questiedb", source.origin)
		assert.are.equal("questiedb", entry(8343).origin) -- only QuestieDB knows it (#412)
	end)

	it("shares one source per vendor among the items it sells", function()
		load(true)
		local function tharynn(id)
			for _, source in ipairs(ns.SourcesOf(entry(id))) do
				if source.npcID == 66 then
					return source
				end
			end
		end
		assert.are.equal(tharynn(8343), tharynn(2321))
	end)

	it("makes a result of an item only sold, found in the player's language and in English", function()
		load(true)
		assert.are.equal("Hilo grueso", entry(8343).name)
		local found = ns.Engine.Search(ns.Query.Parse("heavy thread"))
		assert.are.equal(8343, found[1].item.entry.id)
		assert.is_nil(entry(9999)) -- only the other faction sells it
	end)

	it("leaves a vendor whose stock the pack knows to the pack", function()
		load(true)
		assert.are.same({ 66, 1214 }, vendorsOf(2321))
		local aldren
		for _, source in ipairs(ns.SourcesOf(entry(2321))) do
			if source.id:match("vendor:1214$") then
				assert.is_nil(aldren) -- once
				aldren = source
			end
		end
		assert.is_truthy(aldren.subtitle:find("10", 1, true)) -- the pack's, with its price
		assert.are.equal(1, #ns.SourcesOf(entry(2589))) -- not sold: as the pack has it
	end)

	it("follows @item's toggle: built while on, dropped while off", function()
		load(true)
		ns.Registry.SetEnabled("items", false)
		settle()
		assert.is_nil(entry(8343))
		ns.Registry.SetEnabled("items", true)
		settle()
		assert.are.same({ 66 }, vendorsOf(8343))
		assert.are.equal(5, q.QuestieVendors.stats.items)
		assert.are.equal(3, q.QuestieVendors.stats.sold) -- sold or dropped (the fang drops from a chest)
	end)
end)
