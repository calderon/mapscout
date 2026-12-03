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
			"Providers/Items.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
	end

	after_each(function()
		rawset(_G, "MapScoutDataForever", nil)
	end)

	local function entries()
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
		assert.are.equal("Dun Morogh, Forjaz", cloth.subtitle)
		assert.are.same({
			{ mapID = 1426, points = { 0.4, 0.4, 0.6, 0.4, 0.6, 0.6, 0.4, 0.6 } },
			{ mapID = 1455, points = { 0.1, 0.2 } },
			{ mapID = 1426, points = { 0.1, 0.1 } },
		}, cloth.areas)
		assert.are.same({ 1426, 0.5, 0.5 }, { cloth.mapID, cloth.x, cloth.y })
		assert.are.equal(3, #cloth.sources)
		local miner = cloth.sources[1]
		assert.are.same({ "2589:npc:40", "Minero kóbold", "Dun Morogh", 1426, 0.5, 0.5 },
			{ miner.id, miner.name, miner.subtitle, miner.mapID, miner.x, miner.y })
		assert.are.same({ { mapID = 1426, points = { 0.4, 0.4, 0.6, 0.4, 0.6, 0.6, 0.4, 0.6 } } }, miner.areas)
		assert.are.equal(ns.L.ITEMS_SOURCE_NPC, cloth.sources[2].name) -- a creature the pack can't name
		assert.are.equal(ns.L.ITEMS_SOURCE_OBJECT, cloth.sources[3].name)
		assert.are.same({}, ReportedErrors)
	end)

	it("names a container by its item, and places it where that container drops", function()
		start()
		local residue = entry(247884)
		local source = residue.sources[1]
		assert.are.same({ "Efigie de cera rudimentaria", ns.L.ITEMS_FROM_BAGS .. " · Dun Morogh" },
			{ source.name, source.subtitle })
		assert.are.same({ { mapID = 1426, points = { 0.6441, 0.5658 } } }, source.areas)
		assert.are.same({ 1426, 0.6441, 0.5658 }, { source.mapID, source.x, source.y })
		assert.are.same(source.areas, residue.areas)
		assert.are.equal("Dun Morogh", residue.subtitle)
	end)

	it("gives no place to a container the pack doesn't know, and stops at a loop", function()
		start()
		local data = { items = {
			[1] = { names = { esES = "A" }, sources = { { "item", 2 } } },
			[2] = { names = { esES = "B" }, sources = { { "item", 1 }, { "npc", 9, points = { { 1426, 1000, 1000 } } } } },
			[3] = { names = { esES = "C" }, sources = { { "item", 99 } } },
		} }
		local a = ns.Items.Entry(data, 1, data.items[1], "esES")
		assert.are.same({ { mapID = 1426, points = { 0.1, 0.1 } } }, a.areas)
		local c = ns.Items.Entry(data, 3, data.items[3], "esES")
		assert.is_nil(c.mapID)
		assert.are.equal(ns.L.ITEMS_FROM_BAGS, c.sources[1].subtitle)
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
			assert.are.same({ "2321:vendor:1214", "Aldren Córdono", "Forjaz · 10" .. SILVER .. " 12" .. COPPER, 1455, 0.3, 0.4,
				ns.Items.SOURCE_ICONS.vendor }, { aldren.id, aldren.name, aldren.subtitle, aldren.mapID, aldren.x, aldren.y,
				aldren.icon })
			assert.is_nil(aldren.areas) -- a point, drawn with the pin
			assert.are.same({ mapID = 1455, points = { 0.3, 0.4 } }, thread.areas[1]) -- the item shows it with the others
			assert.are.same({ ns.L.ITEMS_SOURCE_VENDOR, "Dun Morogh · 5 por 20" .. SILVER .. " · existencias limitadas" },
				{ thread.sources[2].name, thread.sources[2].subtitle })
			assert.are.equal("Forjaz, Dun Morogh", thread.subtitle)
			local badge = ns.Items.Entry(DATA, 29434, DATA.items[29434], "esES", nil, "Alliance")
			assert.are.equal("Forjaz · se paga con fichas o marcas", badge.sources[1].subtitle)
			-- sold by one vendor only: the item is that vendor's point, drawn with the pin
			assert.are.same({ 1455, 0.3, 0.4 }, { badge.mapID, badge.x, badge.y })
			assert.is_nil(badge.areas)
		end)

		it("leave an item out when only the other faction sells it; neutral ones stay", function()
			start()
			assert.is_nil(ns.Items.Entry(DATA, 29434, DATA.items[29434], "esES", nil, "Horde"))
			local thread = ns.Items.Entry(DATA, 2321, DATA.items[2321], "esES", nil, "Horde")
			assert.are.same({ 3364, 3500 }, { thread.sources[1].id:match(":(%d+)$") + 0, thread.sources[2].id:match(":(%d+)$") + 0 })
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

	it("puts first the items a quest of the log asks for, with the quest's name", function()
		start()
		assert.are.equal(entry(2589).weight, entry(247883).weight)
		-- a quest the pack knows asks for it
		log = { { id = 1921, title = "Ropa de lino", objectives = {} } }
		frame:Fire("QUEST_LOG_UPDATE")
		RunTimers()
		assert.are.equal(ns.Items.QUEST_WEIGHT, entry(2589).weight)
		assert.are.equal("Para: Ropa de lino", entry(2589).subtitle)
		assert.are.equal(ns.Items.WEIGHT, entry(247883).weight)
		-- an item objective that names it, in any of its languages
		log = { { id = 7, title = "La efigie", objectives = { { type = "item", text = "Efigie de cera rudimentaria: 0/1" } } } }
		frame:Fire("QUEST_LOG_UPDATE")
		RunTimers()
		assert.are.equal(ns.Items.QUEST_WEIGHT, entry(247883).weight)
		assert.are.equal("Para: La efigie", entry(247883).subtitle)
		assert.are.equal(ns.Items.WEIGHT, entry(2589).weight)
		assert.are.equal("Dun Morogh, Forjaz", entry(2589).subtitle)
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
		assert.are.equal(ns.Items.QUEST_WEIGHT, entry(2589).weight)
	end)
end)
