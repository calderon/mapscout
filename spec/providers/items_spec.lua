-- Providers/Items.lua: where to get an item, from the static data pack
describe("Providers/Items.lua", function()
	local ns, frame, loads, locale, log
	local MAPS = dofile("spec/fixtures/maps.lua")

	local PACK = {
		items = {
			[2589] = {
				names = { esES = "Paño de lino", enUS = "Linen Cloth" },
				quests = { 1921 },
				sources = {
					{ "npc", 40, areas = { { 1426, 4000, 4000, 6000, 4000, 6000, 6000, 4000, 6000 } } },
					{ "npc", 116, points = { { 1455, 1000, 2000 } } },
					{ "object", 55, points = { { 1426, 1000, 1000 } } },
				},
			},
			[247883] = {
				names = { esES = "Efigie de cera rudimentaria" },
				sources = { { "npc", 476, points = { { 1426, 6441, 5658 } } } },
			},
			[247884] = {
				names = { esES = "Residuo luminoso" },
				sources = { { "item", 247883 } },
			},
		},
		npcs = {
			[40] = { esES = "Minero kóbold", enUS = "Kobold Miner" },
			[476] = { esES = "Geomántico kóbold" },
		},
		objects = {},
	}

	before_each(function()
		ResetWoW()
		rawset(_G, "MapScoutDataForever", nil)
		loads, locale, log = 0, "esES", {}
		StubGlobals({
			WOW_PROJECT_ID = 18,
			GetLocale = function() return locale end,
			UnitFactionGroup = function() return "Alliance" end,
			C_Map = {
				GetMapInfo = function(id)
					return MAPS[id] or { mapID = id, name = "?", mapType = 3, parentMapID = 1415 }
				end,
				GetMapChildrenInfo = function() return {} end,
			},
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
			C_QuestLog = {
				GetNumQuestLogEntries = function() return #log end,
				GetInfo = function(i) return { questID = log[i].id, title = log[i].title } end,
				GetQuestObjectives = function(id)
					for _, quest in ipairs(log) do
						if quest.id == id then
							return quest.objectives
						end
					end
				end,
			},
			C_AddOns = {
				LoadAddOn = function()
					loads = loads + 1
					rawset(_G, "MapScoutDataForever", { categories = { items = function() return PACK end } })
					return true
				end,
				IsAddOnLoadOnDemand = function() return true end,
				GetAddOnMetadata = function() end,
			},
		})
	end)

	local function start()
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Locales/enUS.lua", "Locales/esES.lua", "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua",
			"Core/Packs.lua", "Core/Recorder.lua", "Core/RecorderQuests.lua", "Core/RecorderLoot.lua",
			"API/MapScoutAPI.lua", "API/Registry.lua", "Search/Query.lua", "Search/Index.lua", "Search/Engine.lua",
			"Providers/Items.lua", "API/Extras.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
	end

	after_each(function()
		rawset(_G, "MapScoutDataForever", nil)
	end)

	-- The results are built in steps (#488): what is pending is run first
	local function settle()
		while PendingTimers() > 0 do
			RunTimers()
		end
	end

	local function entries()
		settle()
		return ns.Registry.Get("items").entries
	end

	local function entry(id)
		for _, e in ipairs(entries()) do
			if e.id == id then
				return e
			end
		end
	end

	local function search(text)
		settle()
		local found = {}
		for i, r in ipairs((ns.Engine.Search(ns.Query.Parse(text)))) do
			found[i] = r.item.entry
		end
		return found
	end

	it("gives one result per item, with every place it drops and its sources", function()
		start()
		assert.are.equal(1, loads)
		assert.are.equal(3, #entries())
		local cloth = entry(2589)
		assert.are.equal("Paño de lino", cloth.name)
		assert.are.equal("Dun Morogh, Forjaz", ns.Subtitle(cloth))
		assert.is_nil(cloth.areas) -- its places are its sources' (#384)
		assert.are.same({
			{ mapID = 1426, points = { 0.4, 0.4, 0.6, 0.4, 0.6, 0.6, 0.4, 0.6 } },
			{ mapID = 1455, points = { 0.1, 0.2 } },
			{ mapID = 1426, points = { 0.1, 0.1 } },
		}, AsPlaces(ns.PlacesOf(cloth)))
		assert.are.same({ 1426, 1455 }, cloth.zones)
		assert.are.same({ 1426, 0.5, 0.5 }, { cloth.mapID, cloth.x, cloth.y })
		assert.are.equal(3, #cloth.sources)
		local miner = cloth.sources[1]
		assert.are.same({ "2589:npc:40", "Minero kóbold", "Criatura", 1426, 0.5, 0.5 },
			{ miner.id, miner.name, miner.subtitle, miner.mapID, miner.x, miner.y })
		assert.are.same({ { mapID = 1426, points = { 0.4, 0.4, 0.6, 0.4, 0.6, 0.6, 0.4, 0.6 } } }, AsPlaces(miner.areas))
		assert.are.equal(ns.L.ITEMS_SOURCE_NPC, cloth.sources[2].name) -- a creature the pack can't name
		assert.are.equal(ns.L.ITEMS_SOURCE_OBJECT, cloth.sources[3].name)
		assert.are.same({}, ReportedErrors)
	end)

	it("says a creature source's level when known: ours, else QuestieDB's (#406)", function()
		start()
		LoadAddonFile("Providers/Creatures.lua", ns)
		ns.Lookups = { Ask = function(name, id) -- a connector knows its levels
			return name == "npcLevels" and id == 40 and { 5, 7 } or nil
		end }
		local data = PACK
		local miner = ns.Items.Source(data, 2589, data.items[2589].sources[1], "esES")
		assert.are.equal("Nivel 5–7", miner.subtitle)
		local other = ns.Items.Source(data, 2589, data.items[2589].sources[2], "esES")
		assert.are.equal("Criatura", other.subtitle) -- not known
		ns.Lookups = nil
	end)

	it("gives what drops inside a dungeon that dungeon as its source, at its entrance, with its rate (#733)", function()
		start()
		local data = {
			items = { [5504] = { names = { esES = "Carne de almeja ácida" }, sources = {
				{ "instance", 48, points = { { 1414, 4434, 3485 } }, npcs = { 4819, 4820, 4821, 99 }, loots = 75, times = 3 },
			} } },
			npcs = { [4819] = { esES = "Oráculo Brazanegra" }, [4820] = { esES = "Pescador Aku'mai" },
				[4821] = { esES = "Tercera" } }, -- 99: no name
			instances = { [48] = { esES = "Cavernas de Brazanegra", enUS = "Blackfathom Deeps" } },
		}
		local cave = ns.Items.Source(data, 5504, data.items[5504].sources[1], "esES")
		assert.are.equal("Cavernas de Brazanegra", cave.name)
		assert.are.equal("Dentro de la mazmorra · Oráculo Brazanegra, Pescador Aku'mai y 1 más", cave.subtitle)
		assert.are.equal("4 %", cave.rate.text)
		assert.are.equal(1414, cave.mapID) -- its entrance
		assert.are.equal(ns.Items.SOURCE_ICONS.instance, cave.icon)
		assert.are.same({ [5504] = data.items[5504].sources[1] }, ns.Items.Inside(data, 48))
		assert.are.same({}, ns.Items.Inside(data, 33))
		data.instances = {}
		assert.are.equal("Una mazmorra", ns.Items.Source(data, 5504, { "instance", 48 }, "esES").name)
		assert.are.equal("Dentro de la mazmorra", ns.Items.Source(data, 5504, { "instance", 48 }, "esES").subtitle)
	end)

	it("adds another source's chests and containers only to an item the pack has no source of (#734)", function()
		start()
		local chest = ns.Items.DropSource("object", 900, "Cofre maltrecho")
		local box = ns.Items.DropSource("item", 5, "Cofre cerrado pequeño")
		local wolf = ns.Items.DropSource("npc", 41, "Lobo")
		local extra = { test = {
			[2589] = { names = { esES = "Paño de lino" }, zones = { 1426 } },
			[7] = { names = { esES = "Solo de fuera" }, zones = { 1426 } },
		} }
		local built = ns.Items.Entries(PACK, "esES", nil, "Alliance", extra, { test = function() return { chest, box, wolf } end })
		local function kinds(id)
			local list = {}
			for _, e in ipairs(built) do
				if e.id == id then
					for _, source in ipairs(ns.SourcesOf(e)) do
						list[#list + 1] = source.id
					end
				end
			end
			return list
		end
		assert.are.same({ "2589:npc:40", "2589:npc:116", "2589:object:55", "npc:41" }, kinds(2589)) -- ours, and a creature
		assert.are.same({ "object:900", "item:5", "npc:41" }, kinds(7)) -- nothing of ours: all of theirs
	end)

	describe("where to farm it, by subzone (#680, #721)", function()
		local NAMES = {
			[820] = { enUS = "Saldean's Farm", esES = "Finca de Saldean" },
			[819] = { esES = "Mina de Jango" },
			[1] = { esES = "Poca cosa" },
			[2] = { esES = "Cuarta" },
		}

		local function names(spots)
			local list = {}
			for _, spot in ipairs(spots) do
				list[#list + 1] = spot.name .. " " .. spot.rate.text
			end
			return list
		end

		it("gives the best 3 subzones with enough corpses, in the player's language (#680, #721)", function()
			start()
			local rows = { { 1, 10, 9 }, { 820, 100, 12 }, { 819, 50, 4 }, { 2, 400, 1 }, { 3, 60, 6 } }
			assert.are.same({ "Finca de Saldean 12 %", "Mina de Jango 8 %", "Cuarta <1 %" },
				names(ns.Items.Spots(rows, NAMES, "esES"))) -- 1: too few corpses; 3: no name
			assert.are.same({ "Finca de Saldean 12 %" }, names(ns.Items.Spots({ { 820, 100, 12 } }, NAMES, "esMX")))
		end)

		it("puts those fitting the player's level first: neither gray nor far above (#721)", function()
			start()
			LoadAddonFile("Providers/Creatures.lua", ns)
			local rows = { { 820, 100, 50, 1, 3 }, { 819, 100, 40, 30, 32 }, { 2, 100, 30, 9, 11 }, { 1, 100, 20 } }
			local spots = ns.Items.Spots(rows, NAMES, "esES", 10, 6)
			assert.are.same({ "Cuarta 30 %", "Finca de Saldean 50 %", "Mina de Jango 40 %" }, names(spots))
			assert.are.same({ true, false, false }, { spots[1].fits, spots[2].fits, spots[3].fits })
			assert.are.equal("Nivel 9-11", (spots[1].subtitle:gsub("–", "-")))
		end)

		it("gives each spot its places, coloured by level, and says what skinning gives (#721)", function()
			start()
			LoadAddonFile("Providers/Creatures.lua", ns)
			local rows = { { 820, 100, 60, 9, 11, areas = { { 1429, 1000, 1000, 3000, 1000, 2000, 3000 } }, skinned = true } }
			local spot = ns.Items.Spots(rows, NAMES, "esES", 10, 6)[1]
			assert.are.same({ 1429, true, true }, { spot.mapID, spot.levelColors, spot.skinned })
			assert.are.same({ { mapID = 1429, points = { 0.1, 0.1, 0.3, 0.1, 0.2, 0.3 } } }, AsPlaces(spot.areas))
			assert.are.equal("Desuello · Nivel 9-11", (spot.subtitle:gsub("–", "-")))
			assert.are.equal("Lo dieron 60 de 100 cuerpos desollados", spot.rate.note)
		end)

		it("gives nothing without enough corpses or data", function()
			start()
			local Items = ns.Items
			assert.are.same({}, Items.Spots({ { 820, 29, 20 } }, NAMES, "esES"))
			assert.are.same({}, Items.Spots(nil, NAMES, "esES"))
			assert.are.same({}, Items.Spots({ { 820, 100, 12 } }, nil, "esES"))
		end)
	end)

	describe("how often a creature drops it (#625)", function()
		it("is a percent with its counts for the tooltip, rough below the minimum, nothing without a count", function()
			start()
			local Items = ns.Items
			assert.are.same({ text = "44 %", value = 15 / 34, note = "Cayó en 15 de 34 cuerpos despojados" },
				Items.Rate({ "npc", 40, loots = 34, times = 15 }))
			assert.are.same({ text = "20 %", value = 0.2, few = true,
				note = "Cayó en 2 de 10 cuerpos despojados\nAún pocos cuerpos: es una cifra aproximada" },
				Items.Rate({ "npc", 40, loots = 10, times = 2 }))
			assert.are.equal("0 %", Items.Rate({ "npc", 40, loots = 30, times = 0 }).text)
			assert.are.equal("<1 %", Items.Rate({ "npc", 40, loots = 400, times = 1 }).text)
			assert.are.equal("Cayó en 20 de 40 cuerpos despojados\nContado solo con la misión en curso",
				Items.Rate({ "npc", 40, loots = 40, times = 20, onQuest = true }).note)
			assert.is_nil(Items.Rate({ "npc", 40 })) -- never 0 %
			assert.is_nil(Items.Rate({ "npc", 40, loots = 0, times = 0 }))
			assert.is_nil(Items.Rate(nil))
		end)

		it("is a creature source's rate, for its card", function()
			start()
			local row = { "npc", 116, points = { { 1455, 1000, 2000 } }, loots = 34, times = 15 }
			assert.are.equal("44 %", ns.Items.Source(PACK, 2589, row, "esES").rate.text)
			assert.is_nil(ns.Items.Source(PACK, 2589, PACK.items[2589].sources[2], "esES").rate)
		end)
	end)

	it("shows a creature skinned for it as a creature's source, skinned, with its rate (#719)", function()
		start()
		local row = { "skin", 40, areas = { { 1426, 4000, 4000, 6000, 4000, 6000, 6000 } }, loots = 40, times = 24 }
		local source = ns.Items.Source(PACK, 2318, row, "esES")
		assert.are.same({ "2318:skin:40", "Minero kóbold", "npc", true, ns.Items.SOURCE_ICONS.skin, "Desuello" },
			{ source.id, source.name, source.kind, source.skinned, source.icon, source.subtitle })
		assert.are.same({ "60 %", "Lo dieron 24 de 40 cuerpos desollados" }, { source.rate.text, source.rate.note })
		assert.are.equal(1426, source.mapID)
		local dropped = ns.Items.Source(PACK, 2589, PACK.items[2589].sources[1], "esES")
		assert.is_nil(dropped.skinned)
	end)

	it("calls what was fished Fishing, where players fished, with the rod's icon (#462)", function()
		start()
		local fished = ns.Items.Source(PACK, 21071, { "object", 35591, points = { { 1432, 4092, 4041 } } }, "esES")
		assert.are.same({ ns.L.ITEMS_SOURCE_FISHING, ns.L.ITEMS_KIND_FISHING, ns.Items.FISHING_ICON },
			{ fished.name, fished.subtitle, fished.icon })
		assert.are.same({ { mapID = 1432, points = { 0.4092, 0.4041 } } }, AsPlaces(fished.areas))
	end)

	it("names a container by its item, and places it where that container drops", function()
		start()
		local residue = entry(247884)
		local source = residue.sources[1]
		assert.are.same({ "Efigie de cera rudimentaria", ns.L.ITEMS_FROM_BAGS }, { source.name, source.subtitle })
		assert.are.same({ { mapID = 1426, points = { 0.6441, 0.5658 } } }, AsPlaces(source.areas))
		assert.are.same({ 1426, 0.6441, 0.5658 }, AsPlace({ mapID = source.mapID, points = { source.x, source.y } }).points
			and { source.mapID, AsPlace({ points = { source.x } }).points[1], AsPlace({ points = { source.y } }).points[1] })
		assert.are.same(source.areas, ns.PlacesOf(residue))
		assert.are.equal("Dun Morogh", ns.Subtitle(residue))
	end)

	it("takes the game's name in the player's language when a source has only English (#560)", function()
		start()
		local data = { items = {} }
		local english = { names = { esES = "Quick Strike Ring", enUS = "Quick Strike Ring" }, zones = { 1426 },
			load = function() end }
		assert.are.equal("Quick Strike Ring", ns.Items.Entry(data, 6000, nil, "esES", nil, nil, english).name)
		StubGlobals({ C_Item = { GetItemNameByID = function(id) return id == 6000 and "Anillo de golpe rápido" or nil end } })
		local ring = ns.Items.Entry(data, 6000, nil, "esES", nil, nil, english)
		assert.are.equal("Anillo de golpe rápido", ring.name)
		assert.is_truthy(table.concat(ring.keywords, "|"):find("quick strike ring", 1, true)) -- still found in English
		local own = { names = { esES = "Paño de lino", enUS = "Linen Cloth" }, zones = { 1426 }, load = function() end }
		assert.are.equal("Paño de lino", ns.Items.Entry(data, 6000, nil, "esES", nil, nil, own).name) -- its own Spanish
		StubGlobals({ C_Item = {} })
		ns.Items.gameNames[6000] = "Anillo de golpe rápido" -- learned on a card
		assert.are.equal("Anillo de golpe rápido", ns.Items.Entry(data, 6000, nil, "esES", nil, nil, english).name)
		assert.are.equal("Quick Strike Ring", ns.Items.Entry(data, 6000, nil, "enUS", nil, nil, english).name)
	end)

	it("gives no place to a container the pack doesn't know, and stops at a loop", function()
		start()
		local data = { items = {
			[1] = { names = { esES = "A" }, sources = { { "item", 2 } } },
			[2] = { names = { esES = "B" }, sources = { { "item", 1 }, { "npc", 9, points = { { 1426, 1000, 1000 } } } } },
			[3] = { names = { esES = "C" }, sources = { { "item", 99 } } },
		} }
		local a = ns.Items.Entry(data, 1, data.items[1], "esES")
		assert.are.same({ { mapID = 1426, points = { 0.1, 0.1 } } }, AsPlaces(ns.PlacesOf(a)))
		local c = ns.Items.Entry(data, 3, data.items[3], "esES")
		assert.is_nil(c.mapID)
		assert.are.equal(ns.L.ITEMS_FROM_BAGS, c.sources[1].subtitle)
		assert.are.equal(ns.L.ITEMS_ONLY_FROM_BAGS, (ns.Items.Describe(c))) -- why it has no place (#579)
		assert.are.equal("Dun Morogh", (ns.Items.Describe(a))) -- placed: its zones say where
	end)

	describe("vendors", function()
		local GOLD, SILVER, COPPER = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t",
			"|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t", "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
		local DATA = {
			items = {
				[2321] = { names = { esES = "Hilo refinado", enUS = "Fine Thread" }, sources = {
					{ "vendor", 1214, points = { { 1455, 3000, 4000 } }, price = 1012, faction = "Alliance" },
					{ "vendor", 3364, points = { { 1426, 1000, 1000 } }, price = 2000, quantity = 5, limited = true },
					{ "vendor", 3500, points = { { 1454, 5000, 5000 } }, price = 1012, faction = "Horde" },
				} },
				[29434] = { names = { esES = "Insignia de justicia" }, sources = {
					{ "vendor", 1214, points = { { 1455, 3000, 4000 } }, extended = true, faction = "Alliance" },
				} },
			},
			npcs = { [1214] = { esES = "Aldren Córdono" } },
		}

		it("says a vendor sells it only during a holiday, first (#595)", function()
			start()
			local data = { items = { [20557] = { names = { esES = "Calabaza" }, sources = {
				{ "vendor", 1214, points = { { 1455, 3000, 4000 } }, price = 25, holiday = 324 },
				{ "vendor", 3364, points = { { 1455, 3100, 4000 } }, price = 25, holiday = 999 },
			} } }, npcs = {}, holidays = { [324] = { esES = "Halloween" } } }
			local pumpkin = ns.Items.Entry(data, 20557, data.items[20557], "esES")
			assert.are.equal("Solo en Halloween · 25" .. COPPER, pumpkin.sources[1].subtitle)
			assert.are.equal(324, pumpkin.sources[1].holiday)
			assert.are.equal("Solo en una festividad · 25" .. COPPER, pumpkin.sources[2].subtitle) -- no name known
		end)

		it("writes a price with the coins' icons", function()
			start()
			assert.are.equal("10" .. SILVER .. " 12" .. COPPER, ns.Items.Money(1012))
			assert.are.equal("1" .. GOLD .. " 5" .. COPPER, ns.Items.Money(10005))
			assert.are.equal("", ns.Items.Money(0))
		end)

		it("are sources with their point, zone and price; limited, several per purchase or tokens", function()
			start()
			local thread = ns.Items.Entry(DATA, 2321, DATA.items[2321], "esES", nil, "Alliance")
			assert.are.equal(2, #thread.sources) -- the Horde's vendor is left out
			local aldren = thread.sources[1]
			assert.are.same({ "2321:vendor:1214", "Aldren Córdono", "10" .. SILVER .. " 12" .. COPPER, 1455, 0.3, 0.4,
				ns.Items.SOURCE_ICONS.vendor }, { aldren.id, aldren.name, aldren.subtitle, aldren.mapID,
				AsPlace({ points = { aldren.x } }).points[1], AsPlace({ points = { aldren.y } }).points[1], aldren.icon })
			assert.is_nil(aldren.areas) -- a point, drawn with the pin
			-- the item shows it with the others, with the vendor's coin (not a small star)
			local coin = ns.PlacesOf(thread)[1] -- a table: it carries its icon
			assert.are.same({ mapID = 1455, points = { 0.3, 0.4 } }, AsPlace(coin))
			assert.are.equal(ns.Items.SOURCE_ICONS.vendor, coin.icon)
			assert.are.same({ ns.L.ITEMS_SOURCE_VENDOR, "5 por 20" .. SILVER .. " · existencias limitadas" },
				{ thread.sources[2].name, thread.sources[2].subtitle })
			assert.are.equal("Forjaz, Dun Morogh", ns.Subtitle(thread))
			local badge = ns.Items.Entry(DATA, 29434, DATA.items[29434], "esES", nil, "Alliance")
			assert.are.equal("se paga con fichas o marcas", badge.sources[1].subtitle)
			-- sold by one vendor only: still its coin, never the pin (the vendor's own line has it)
			assert.are.same({ { mapID = 1455, points = { 0.3, 0.4 }, icon = ns.Items.SOURCE_ICONS.vendor } },
				ns.PlacesOf(badge))
			assert.are.same({ 1455, 0.3, 0.4 }, { badge.mapID, badge.x, badge.y })
		end)

		it("say what the vendor sells, as its title, before the price (#404)", function()
			start()
			ns.Lookups = { Ask = function(name, id)
				return name == "npcTitle" and id == 1214 and "Suministros de sastrería" or nil
			end }
			local thread = ns.Items.Entry(DATA, 2321, DATA.items[2321], "esES", nil, "Alliance")
			assert.are.equal("Suministros de sastrería · 10" .. SILVER .. " 12" .. COPPER, thread.sources[1].subtitle)
			assert.are.equal("Tharynn", ns.Items.VendorSource(66, "Tharynn", 1455, 0.5, 0.5, "Suministros").name)
			assert.are.equal("Suministros", ns.Items.VendorSource(66, "Tharynn", 1455, 0.5, 0.5, "Suministros").subtitle)
			ns.Lookups = nil
		end)

		it("leave an item out when only the other faction sells it; neutral ones stay", function()
			start()
			assert.is_nil(ns.Items.Entry(DATA, 29434, DATA.items[29434], "esES", nil, "Horde"))
			local thread = ns.Items.Entry(DATA, 2321, DATA.items[2321], "esES", nil, "Horde")
			assert.are.same({ 3364, 3500 }, { thread.sources[1].id:match(":(%d+)$") + 0, thread.sources[2].id:match(":(%d+)$") + 0 })
		end)
	end)

	describe("vendors from another source", function()
		local function vendor(_itemID, npcID, name, mapID)
			return ns.Items.VendorSource(npcID, name, mapID, 0.5, 0.25)
		end

		it("are sources with their point, without a price", function()
			start()
			local source = vendor(2321, 1214, "Aldren Córdono", 1455)
			assert.are.same({ "vendor:1214", "Aldren Córdono", "Vendedor", 1455, 0.5, 0.25, ns.Items.SOURCE_ICONS.vendor },
				{ source.id, source.name, source.subtitle, source.mapID, source.x, source.y, source.icon })
			assert.is_nil(source.areas) -- a point, drawn with the pin
		end)

		it("join the pack's sources; the pack wins for a vendor whose stock it knows", function()
			start()
			local PACKED = {
				items = {
					[2589] = PACK.items[2589],
					[2321] = { names = { esES = "Hilo refinado" }, sources = {
						{ "vendor", 1214, points = { { 1455, 3000, 4000 } }, price = 1012 },
					} },
				},
				npcs = PACK.npcs,
			}
			-- 1214's stock is in the pack (it doesn't sell linen there): left out
			local list = ns.Items.Entries(PACKED, "esES", {}, "Alliance", { test = {
				[2589] = { names = { esES = "Paño de lino" }, sources = { vendor(2589, 1214, "Aldren", 1455),
					vendor(2589, 66, "Tharynn", 1426) } },
				[2321] = { names = { esES = "Hilo refinado" }, sources = { vendor(2321, 1214, "Aldren", 1455) } },
			} })
			local byID = {}
			for _, each in ipairs(list) do
				byID[each.id] = each
			end
			local linen = byID[2589].sources
			assert.are.equal(4, #linen) -- the pack's three, and Tharynn
			assert.are.equal("vendor:66", linen[4].id)
			-- where they come from (#412): the pack's and the other source's
			assert.are.same({ "mapscout", "test" }, byID[2589].origin)
			assert.are.equal("mapscout", linen[1].origin)
			assert.are.equal("mapscout", byID[2321].origin) -- the other source's vendor left out
			local thread = byID[2321].sources
			assert.are.equal(1, #thread) -- only the pack's, with its price
			assert.is_truthy(thread[1].subtitle:find("10", 1, true))
		end)

		it("name at most three zones in the item's subtitle; every zone still finds it", function()
			start()
			assert.are.equal("A, B, C", ns.Items.ZonesText({ "A", "B", "C" }))
			assert.are.equal("A, B, C … y 2 más", ns.Items.ZonesText({ "A", "B", "C", "D", "E" }))
			assert.is_nil(ns.Items.ZonesText({}))
		end)

		it("don't make their zones search words of the item (a city's name finds the city)", function()
			start()
			ns.Items.SetExtra("test", {
				[8343] = { names = { esES = "Hilo grueso" }, sources = { vendor(8343, 66, "Tharynn", 1426) } },
			})
			assert.are.equal("Dun Morogh", ns.Subtitle(entry(8343))) -- named, but not a search word
			for _, found in ipairs(search("@objeto dun morogh")) do
				assert.are_not.equal(8343, found.id)
			end
			-- named, the other words name where its sources are (#384)
			assert.are.equal(8343, search("@objeto hilo dun morogh")[1].id)
			assert.are.equal(2589, search("@objeto lino dun morogh")[1].id) -- where it drops still is
		end)

		it("are built in steps when the frame budget runs out, all of them (#488)", function()
			start()
			local before = #entries()
			ns.FRAME_BUDGET_MS = 1e-9 -- every pause lets the frame go
			local many = {}
			for itemID = 9001, 9030 do
				many[itemID] = { names = { esES = "Cosa " .. itemID }, sources = { vendor(itemID, 66, "Tharynn", 1426) } }
			end
			ns.Items.SetExtra("test", many)
			assert.are.equal(before, #ns.Registry.Get("items").entries) -- nothing yet in this frame
			assert.is_true(PendingTimers() > 0)
			while PendingTimers() > 0 do
				RunTimers()
			end
			assert.are.equal(before + 30, #entries())
			assert.are.equal("Cosa 9001", entry(9001).name)
		end)

		it("make a result of an item only they know, found by its names", function()
			start()
			ns.Items.SetExtra("test", {
				[8343] = { names = { esES = "Hilo grueso", enUS = "Heavy Thread" },
					sources = { vendor(8343, 66, "Tharynn", 1426) } },
			})
			local thread = entry(8343)
			assert.are.equal("Hilo grueso", thread.name)
			assert.are.equal("Dun Morogh", ns.Subtitle(thread))
			assert.are.same({ 1426, 0.5, 0.25 }, { thread.mapID, thread.x, thread.y }) -- one vendor: its point
			assert.are.equal(1, #ns.PlacesOf(thread)) -- drawn with its coin
			assert.are.equal(8343, search("heavy thread")[1].id)
			assert.are.equal(8343, search("@objeto hilo grueso")[1].id)
			ns.Items.SetExtra("test", nil)
			assert.is_nil(entry(8343))
		end)

		it("work out the sources of the items they know later, when a search needs them (#384)", function()
			start()
			local asked = 0
			local wolf = ns.Items.DropSource("npc", 40, "Minero kóbold", { { mapID = 1426, points = { 0.1, 0.1 } } })
			local boar = ns.Items.DropSource("npc", 99, "Jabalí", { { mapID = 1429, points = { 0.2, 0.2 } } })
			ns.Items.SetExtra("test", {
				[2589] = { names = { esES = "Paño de lino" }, zones = { 1426, 1429 } },
				[8343] = { names = { esES = "Hilo grueso" }, zones = { 1429 } },
			}, function(itemID)
				asked = asked + 1
				return itemID == 2589 and { wolf, boar } or { boar }
			end)
			local thread = entry(8343)
			assert.is_nil(thread.sources) -- nothing kept in the item
			assert.are.equal("test", thread.origin) -- only the other source knows it (#412)
			assert.are.same({ 1429 }, thread.zones)
			assert.are.same({ 1429, 0.5, 0.5 }, { thread.mapID, thread.x, thread.y })
			assert.are.equal(0, asked)
			assert.are.same({ boar }, ns.SourcesOf(thread))
			assert.are.equal(1, asked)
			-- the pack's own creature wins: its kobold miner is not added again
			local linen = ns.SourcesOf(entry(2589))
			assert.are.same({ "2589:npc:40", "2589:npc:116", "2589:object:55", "npc:99" },
				{ linen[1].id, linen[2].id, linen[3].id, linen[4].id })
			assert.are.same({ 1426, 1455, 1429 }, entry(2589).zones)
			assert.are.equal("Criatura", boar.subtitle)
		end)

		it("come first when a quest of the log asks for the item", function()
			start()
			ns.Items.SetExtra("test", {
				[8343] = { names = { esES = "Hilo grueso" }, sources = { vendor(8343, 66, "Tharynn", 1426) } },
			})
			log = { { id = 9, title = "Hilos", objectives = { { type = "item", text = "Hilo grueso: 0/2" } } } }
			frame:Fire("QUEST_LOG_UPDATE")
			RunTimers()
			assert.are.equal(ns.Items.QUEST_WEIGHT, ns.Index.Weight({ provider = "items", entry = entry(8343) }))
			assert.are.equal("Hilos", ns.Items.QuestFor(entry(8343)))
		end)
	end)

	it("gives no zones subtitle to a part of an item by zone, which has no zones (#419)", function()
		start()
		local part = {}
		for key, value in pairs(entry(2589)) do
			part[key] = value
		end
		part.zones = nil -- as Results.ItemByZone makes it
		assert.is_nil(ns.Subtitle(part))
		assert.are.equal("Dun Morogh, Forjaz", ns.Subtitle(entry(2589)))
	end)

	it("takes another addon's items through MapScoutAPI, and lets them go (#423)", function()
		start()
		local before = #entries()
		local vendor = MapScoutAPI:ItemVendorSource(66, "Tharynn", 1426, 0.5, 0.5, "Suministros")
		assert.is_true(MapScoutAPI:SetExtra("items", "connector", {
			[8343] = { names = { esES = "Hilo grueso" }, sources = { vendor } },
		}))
		assert.are.equal(before + 1, #entries())
		assert.are.equal("Tharynn", entry(8343).sources[1].name)
		assert.is_true(MapScoutAPI:SetExtra("items", "connector", nil))
		assert.are.equal(before, #entries())
		assert.is_nil(entry(8343))
	end)

	describe("how many you and your characters have (#676)", function()
		local OWNERS = {
			{ name = "Mara Sol", mail = 2 },
			{ name = "Iggy Fuegoeterno", bags = 5, bank = 1 },
			{ name = "Baron Sameddi", current = true, bags = 2, bank = 1 },
		}

		it("sums it up in the tooltip: you, then all your other characters together", function()
			start()
			local C = ns.Items
			assert.are.same({ "Tienes 3 (bolsas 2, banco 1)", "Tus otros personajes: 8" }, C.CountText(OWNERS))
			assert.are.same({ "Tienes 1 (equipado 1)" },
				C.CountText({ { name = "Baron Sameddi", current = true, equipped = 1 } }))
			-- the current character has none: it says so first
			assert.are.same({ "No tienes", "Tus otros personajes: 4" },
				C.CountText({ { name = "Baron", current = true }, { name = "Iggy", mail = 4 } }))
		end)

		it("lists every character on the card, you first, then from the most", function()
			start()
			assert.are.same({ "Baron Sameddi (tú): 3 (bolsas 2, banco 1)", "Iggy Fuegoeterno: 6 (bolsas 5, banco 1)",
				"Mara Sol: 2 (correo 2)" }, ns.Items.CountLines(OWNERS))
		end)

		it("says nothing when no character has it, or for a bad answer", function()
			start()
			local C = ns.Items
			assert.are.same({}, C.CountText({}))
			assert.are.same({}, C.CountText({ { name = "Iggy", bags = 0 }, { name = "Baron", current = true } }))
			assert.are.same({}, C.CountText({ "Iggy", { bags = "many" }, { name = "Mara", bags = "many" } }))
			assert.are.same({}, C.CountText(nil))
			assert.are.same({}, C.CountLines(nil))
		end)

		it("adds it to an item's tooltip, asking whoever knows, but not to its card's notes", function()
			start()
			LoadAddonFile("API/Lookups.lua", ns)
			local lines = {}
			local tooltip = { AddLine = function(_, text) lines[#lines + 1] = text end }
			local linen = entry(2589)
			assert.are.equal(ns.Items.AddMore, linen.moreTooltip)
			linen.moreTooltip(tooltip, linen)
			assert.are.same({}, lines) -- nobody answers: no line
			assert.is_true(MapScoutAPI:SetLookup("bags", "itemCount", function(itemID)
				return itemID == 2589 and { { name = "Iggy", current = true, bags = 7 } } or nil
			end))
			linen.moreTooltip(tooltip, linen)
			assert.are.same({ "Tienes 7 (bolsas 7)" }, lines)
			tooltip.card = true -- the card has a section of its own
			linen.moreTooltip(tooltip, linen)
			assert.are.equal(1, #lines)
		end)
	end)

	describe("its last auction price (#675)", function()
		it("writes the price and how long ago it was seen", function()
			start()
			local C = ns.Items
			local money = C.Money(12000)
			assert.are.equal("Subasta: " .. money .. " · visto hoy", C.AuctionText({ price = 12000, days = 0 }))
			assert.are.equal("Subasta: " .. money .. " · visto hace 1 día", C.AuctionText({ price = 12000, days = 1 }))
			assert.are.equal("Subasta: " .. money .. " · visto hace 5 días", C.AuctionText({ price = 12000, days = 5 }))
			-- no age: over 3 weeks ago
			assert.are.equal("Subasta: " .. money .. " · visto hace más de 3 semanas", C.AuctionText({ price = 12000 }))
		end)

		it("says nothing without a price, or for a bad answer", function()
			start()
			local C = ns.Items
			assert.is_nil(C.AuctionText(nil))
			assert.is_nil(C.AuctionText({}))
			assert.is_nil(C.AuctionText({ price = 0, days = 1 }))
			assert.is_nil(C.AuctionText({ price = "cheap" }))
			assert.is_nil(C.AuctionText(500))
		end)

		it("adds it to an item's tooltip and to its card, asking whoever knows", function()
			start()
			LoadAddonFile("API/Lookups.lua", ns)
			local lines = {}
			local tooltip = { AddLine = function(_, text) lines[#lines + 1] = text end }
			local linen = entry(2589)
			linen.moreTooltip(tooltip, linen)
			assert.are.same({}, lines) -- nobody answers: no line
			assert.is_true(MapScoutAPI:SetLookup("auction", "auctionPrice", function(itemID)
				return itemID == 2589 and { price = 25, days = 2 } or nil
			end))
			linen.moreTooltip(tooltip, linen)
			assert.are.same({ "Subasta: " .. ns.Items.Money(25) .. " · visto hace 2 días" }, lines)
			tooltip.card = true -- on the card too
			linen.moreTooltip(tooltip, linen)
			assert.are.equal(2, #lines)
		end)
	end)

	it("is found by its name in any language and its zones, and with @ words", function()
		start()
		assert.are.equal(2589, search("linen cloth")[1].id)
		assert.are.equal(2589, search("paño")[1].id)
		assert.are.equal(2589, search("@objeto lino")[1].id)
		assert.are.equal(2589, search("@item lino")[1].id)
		assert.are.equal(3, #search("@objeto"))
		assert.are.equal(3, #search("@item"))
		assert.are.equal(0, #search("@item minero")) -- not by its sources' names
	end)

	-- how an item scores: QUEST_WEIGHT when a quest wants it (#416)
	local function weight(id)
		return ns.Index.Weight({ provider = "items", entry = entry(id) })
	end

	it("puts first the items a quest of the log asks for, with the quest's name, building nothing again (#416)",
		function()
			start()
			assert.are.equal(weight(2589), weight(247883))
			local built = entries()
			-- a quest the pack knows asks for it
			log = { { id = 1921, title = "Ropa de lino", objectives = {} } }
			frame:Fire("QUEST_LOG_UPDATE")
			RunTimers()
			assert.are.equal(built, entries()) -- the same entries: nothing built again
			assert.are.equal(ns.Items.QUEST_WEIGHT, weight(2589))
			assert.are.equal("Ropa de lino", ns.Items.QuestFor(entry(2589)))
			assert.are.equal(ns.Items.WEIGHT, weight(247883))
			-- an item objective that names it, in any of its languages
			log = { { id = 7, title = "La efigie", objectives = { { type = "item", text = "Efigie de cera rudimentaria: 0/1" } } } }
			frame:Fire("QUEST_LOG_UPDATE")
			RunTimers()
			assert.are.equal(ns.Items.QUEST_WEIGHT, weight(247883))
			assert.are.equal("La efigie", ns.Items.QuestFor(entry(247883)))
			assert.are.equal(ns.Items.WEIGHT, weight(2589))
			assert.are.equal("Dun Morogh, Forjaz", ns.Subtitle(entry(2589))) -- its own, kept
			assert.are.equal(built, entries())
		end)

	it("loads nothing and listens to nothing while off", function()
		start()
		ns.Registry.SetEnabled("items", false)
		assert.is_false(ns.Packs.IsBuilt("items"))
		log = { { id = 1921, title = "Ropa de lino", objectives = {} } }
		frame:Fire("QUEST_LOG_UPDATE")
		RunTimers()
		assert.are.same({}, entries())
		ns.Registry.SetEnabled("items", true)
		assert.are.equal(ns.Items.QUEST_WEIGHT, weight(2589))
	end)
end)
