-- Providers/KnownQuests.lua: any other quest we know of, by its title (#519)
describe("Providers/KnownQuests.lua", function()
	local ns, frame, completed, logged, level, spots, who
	local MAPS = dofile("spec/fixtures/maps.lua")

	local PACK = {
		quests = {
			[6] = { level = 5, givers = { { "npc", 823 } },
				texts = { esES = { title = "La recompensa por Garrick Piesuaves" }, enUS = { title = "Bounty on Garrick Padfoot" } } },
			[7] = { level = 2, givers = { { "npc", 197 } }, texts = { esES = { title = "Kobolds excavadores" } } },
			[8] = { level = 30, givers = { { "object", 55 } }, texts = { esES = { title = "Un pergamino rúnico" } } },
			[9] = { level = 1, texts = {} }, -- no title in any language
		},
	}

	before_each(function()
		ResetWoW()
		rawset(_G, "MapScoutDataForever", nil)
		completed, logged, level, spots, who = {}, {}, 10, { [823] = { 1429, 0.4, 0.5 } }, {}
		StubGlobals({
			WOW_PROJECT_ID = 18,
			GetLocale = function() return "esES" end,
			UnitLevel = function() return level end,
			C_QuestLog = { IsQuestFlaggedCompleted = function(id) return completed[id] == true end },
			C_Map = {
				GetMapInfo = function(id)
					return MAPS[id] or { mapID = id, name = "?", mapType = 3, parentMapID = 1415 }
				end,
				GetMapChildrenInfo = function() return {} end,
			},
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
			C_AddOns = {
				LoadAddOn = function()
					rawset(_G, "MapScoutDataForever", { categories = { quests = function() return PACK end } })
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
			"Core/Packs.lua", "API/MapScoutAPI.lua", "API/Registry.lua", "API/Lookups.lua", "Search/Query.lua",
			"Search/Index.lua", "Search/Engine.lua", "Providers/KnownQuests.lua" }) do
			LoadAddonFile(file, ns)
		end
		ns.QuestDetails = { InLog = function(id) return logged[id] == true end }
		ns.Lookups.Set("questiedb", "npcSpot", function(id) return spots[id] end)
		ns.Lookups.Set("questiedb", "questWho", function(id) return who[id] end)
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
	end

	after_each(function()
		rawset(_G, "MapScoutDataForever", nil)
	end)

	local function settle()
		while PendingTimers() > 0 do
			RunTimers()
		end
	end

	local function entry(id)
		settle()
		for _, e in ipairs(ns.Registry.Get("knownquests").entries) do
			if e.id == id then
				return e
			end
		end
	end

	it("finds each quest of the pack by its title in the player's language, and by its others", function()
		start()
		local bounty = entry(6)
		assert.are.equal("La recompensa por Garrick Piesuaves", bounty.name)
		assert.are.same({ "bounty on garrick padfoot" }, bounty.keywords)
		assert.are.equal(6, bounty.questID)
		assert.is_true(bounty.weight < 0.5) -- below the log's
		assert.is_nil(entry(9)) -- no title
		assert.is_false(ns.Packs.IsBuilt("quests")) -- let go once built
	end)

	it("stands where its giver does when a connector knows, else leads nowhere", function()
		start()
		assert.are.same({ 1429, 0.4, 0.5 }, { entry(6).mapID, entry(6).x, entry(6).y })
		assert.is_nil(entry(7).mapID)
		assert.is_nil(entry(8).mapID) -- an object
	end)

	it("says why it can't be taken: done, the level it needs, else its level", function()
		completed[6] = true
		who[8] = { requiredLevel = 25 }
		start()
		assert.are.equal("Hecha", ns.Subtitle(entry(6)))
		assert.are.equal("Requiere nivel 25", ns.Subtitle(entry(8)))
		assert.are.equal("Nivel 2", ns.Subtitle(entry(7)))
		level = 30
		assert.are.equal("Nivel 30", ns.Subtitle(entry(8)))
	end)

	it("leaves out a quest in the log or that another provider of quests finds", function()
		logged[7] = true
		start()
		assert.is_nil(entry(7))
		local elsewhere = ns.KnownQuests.Entries(PACK, "esES", { [6] = true })
		local ids = {}
		for i, e in ipairs(elsewhere) do
			ids[i] = e.id
		end
		assert.are.same({ 8 }, ids)
	end)

	it("adds the quests the player saw that the pack lacks, where their giver was", function()
		start()
		ns.KnownQuests.SetOwn("learned", {
			{ questID = 831, title = "Informa a Orgnil", level = 7, mapID = 1411, x = 0.523, y = 0.431, origin = "pending" },
			{ questID = 6, title = "Otro título", origin = "pending" }, -- the pack has it: the pack's
		})
		local orgnil = entry(831)
		assert.are.equal("Informa a Orgnil", orgnil.name)
		assert.are.same({ 1411, 0.523, 0.431, "pending" }, { orgnil.mapID, orgnil.x, orgnil.y, orgnil.origin })
		assert.are.equal("La recompensa por Garrick Piesuaves", entry(6).name)
		completed[831] = true
		assert.are.equal("Hecha", ns.Subtitle(entry(831)))
		ns.KnownQuests.SetOwn("learned", nil)
		assert.is_nil(entry(831))
	end)

	it("knows where each quest of the pack is given, an NPC first (#784)", function()
		start()
		local given = ns.KnownQuests.GivenAt({
			quests = { [1] = { givers = { { "object", 7 }, { "npc", 12858 } } }, [2] = { givers = { { "npc", 5 } } },
				[3] = { givers = { { "object", 7 } } } },
			npcSpots = { [12858] = { 1440, 0.6832, 0.7533 } },
			objectSpots = { [7] = { 1411, 0.5, 0.5 } },
		})
		assert.are.same({ 1440, 0.6832, 0.7533 }, given[1]) -- its NPC, though the object comes first
		assert.is_nil(given[2]) -- never talked to
		assert.are.same({ 1411, 0.5, 0.5 }, given[3])
		assert.are.same({}, ns.KnownQuests.GivenAt(nil))
	end)

	it("stands a quest where the pack says it is given, before a connector (#784)", function()
		PACK.npcSpots = { [823] = { 1436, 0.2, 0.3 } }
		start()
		local garrick = entry(6)
		PACK.npcSpots = nil
		assert.are.same({ 1436, 0.2, 0.3 }, { garrick.mapID, garrick.x, garrick.y }) -- not the connector's 1429
		logged[6] = true -- in the log, and the game doesn't place it: still ours
		assert.are.same({ 1436, 0.2, 0.3 }, { ns.KnownQuests.GiverSpot(6) })
	end)

	it("knows where a quest is given: the player's records first, else a connector's", function()
		start()
		ns.KnownQuests.SetOwn("learned", { { questID = 6544, title = "El asalto de Torek", mapID = 1440, x = 0.68, y = 0.75 } })
		assert.are.same({ 1440, 0.68, 0.75 }, { ns.KnownQuests.GiverSpot(6544) })
		ns.KnownQuests.SetOwn("learned", nil)
		assert.is_nil(ns.KnownQuests.GiverSpot(6544)) -- nobody knows
	end)

	describe("another source's quests (#556)", function()
		local blocked, info

		local function withExtra(list)
			start()
			blocked, info = {}, {}
			ns.Lookups.Set("questiedb", "questBlocked", function(id) return blocked[id] end)
			ns.Lookups.Set("questiedb", "questInfo", function(id) return info[id] end)
			ns.KnownQuests.SetExtra("questiedb", list)
		end

		it("finds them by their titles, ours left out of them, each holding only its ID and title", function()
			withExtra({
				{ 900, "La caza del jabalí" },
				{ 6, "Bounty on Garrick Padfoot" }, -- the pack has it: ours
			})
			local hunt = entry(900)
			assert.are.same({ "La caza del jabalí", "questiedb", 900 }, { hunt.name, hunt.origin, hunt.questID })
			local own = {}
			for key in pairs(hunt) do
				own[#own + 1] = key
			end
			table.sort(own)
			assert.are.same({ "id", "name", "questID" }, own) -- the rest shared (memory, #556)
			assert.is_nil(hunt.mapID) -- where: only when shown
			assert.are.equal("La recompensa por Garrick Piesuaves", entry(6).name)
			local found = {}
			for i, r in ipairs((ns.Engine.Search(ns.Query.Parse("caza jabali")))) do
				found[i] = r.item.entry.id
			end
			assert.are.same({ 900 }, found)
			ns.KnownQuests.SetExtra("questiedb", nil)
			assert.is_nil(entry(900))
		end)

		it("works out why it can't be taken and where its giver is when shown", function()
			withExtra({ { 900, "La caza" }, { 901, "Otra" }, { 902, "De orco" }, { 903, "Libre" } })
			blocked[900] = { reason = "level", level = 20 }
			blocked[901] = { reason = "prerequisite" }
			blocked[902] = { reason = "race" }
			info[903] = { level = 12 }
			who[900] = { givers = { { kind = "object", id = 5 }, { kind = "npc", id = 823 } } }
			local hunt = entry(900)
			assert.are.equal("Requiere nivel 20", ns.Subtitle(hunt))
			assert.are.same({ 1429, 0.4, 0.5 }, { hunt.mapID, hunt.x, hunt.y }) -- its NPC giver's spot
			assert.are.equal("Requiere una misión previa", ns.Subtitle(entry(901)))
			assert.are.equal("De otra raza o facción", ns.Subtitle(entry(902)))
			assert.are.equal("Nivel 12", ns.Subtitle(entry(903)))
			completed[903] = true
			assert.are.equal("Hecha", ns.Subtitle(entry(903)))
		end)
	end)

	describe("a quest started by an item, or a chain with one title (#577)", function()
		it("stands where the item it starts from is found, once a search finds it", function()
			start()
			who[7] = { givers = { { kind = "item", id = 4926 } } } -- the pack's 7 has no giver it can place
			ns.Index.Find = function(key)
				return key == "items:4926" and { entry = { id = 4926, mapID = 1413, x = 0.5475, y = 0.3718 } } or nil
			end
			settle()
			assert.is_nil(entry(7).mapID) -- not yet: only once found
			ns.Engine.Search(ns.Query.Parse("kobolds excavadores"))
			assert.are.same({ 1413, 0.5475, 0.3718 }, { entry(7).mapID, entry(7).x, entry(7).y })
		end)

		it("says its level before why it can't be taken, and a connector's level when ours is missing", function()
			start()
			local blocked = {}
			ns.Lookups.Set("questiedb", "questBlocked", function(id) return blocked[id] end)
			ns.Lookups.Set("questiedb", "questInfo", function(id) return id == 900 and { level = 24 } or nil end)
			ns.KnownQuests.SetExtra("questiedb", { { 900, "El barril vacío de Chen" } })
			blocked[900] = { reason = "prerequisite" }
			assert.are.equal("Nivel 24 · Requiere una misión previa", ns.Subtitle(entry(900)))
			blocked[900] = { reason = "level", level = 20 }
			assert.are.equal("Requiere nivel 20", ns.Subtitle(entry(900))) -- the level it needs says enough
		end)
	end)

	it("is found by @mision and by its own @ word", function()
		start()
		settle()
		local found = {}
		for i, r in ipairs((ns.Engine.Search(ns.Query.Parse("@mision garrick")))) do
			found[i] = r.item.entry.id
		end
		assert.are.same({ 6 }, found)
		found = {}
		for i, r in ipairs((ns.Engine.Search(ns.Query.Parse("@conocida kobolds")))) do
			found[i] = r.item.entry.id
		end
		assert.are.same({ 7 }, found)
	end)

	it("knows each dungeon's quests by their log heading: the pack's, then the player's own (#744)", function()
		start()
		local data = { quests = {
			[1] = { level = 35, factions = { "Alliance" }, texts = { esES = { title = "Las guerras", zone = "Gnomeregan" },
				enUS = { title = "The Platform Wars", zone = "Gnomeregan" } } },
			[2] = { level = 30, factions = { "Alliance", "Horde" }, texts = { esES = { title = "Un buen lío", zone = "Gnomeregan" } } },
			[3] = { level = 20, texts = { esES = { title = "Otra", zone = "Los Baldíos" } } },
		} }
		local own = { { { questID = 2, title = "Repetida", header = "Gnomeregan" },
			{ questID = 4, title = "Rescate de datos", level = 30, header = "gnomeregan", faction = "Horde" } } }
		local zones = ns.KnownQuests.Zones(data, "esES", { own[1] })
		assert.are.same({
			{ questID = 1, title = "Las guerras", level = 35, faction = "Alliance" },
			{ questID = 2, title = "Un buen lío", level = 30 }, -- both factions: nil
			{ questID = 4, title = "Rescate de datos", level = 30, faction = "Horde" },
		}, zones[ns.Normalize("Gnomeregan")])
		assert.are.equal(1, #zones[ns.Normalize("Los Baldíos")])
	end)

	it("tells a dungeon's quests to other addons, by its name (#744)", function()
		PACK.quests[10] = { level = 30, texts = { esES = { title = "Artificiales esenciales", zone = "Gnomeregan" } } }
		start()
		settle()
		frame:Fire("PLAYER_ENTERING_WORLD") -- READY
		settle()
		LoadAddonFile("API/Utilities.lua", ns)
		local list = ns.KnownQuests.InZone("Gnomeregan")
		assert.are.same({ { questID = 10, title = "Artificiales esenciales", level = 30 } }, list)
		assert.is_nil(ns.KnownQuests.InZone("Ninguna"))
		PACK.quests[10] = nil
	end)

	it("knows a dungeon's quests from the player's own records at once (#744)", function()
		start()
		settle()
		ns.KnownQuests.SetOwn("learned", { { questID = 2841, title = "Las guerras de la plataforma", level = 35,
			header = "Gnomeregan", faction = "Horde" } })
		settle()
		assert.are.same({ { questID = 2841, title = "Las guerras de la plataforma", level = 35, faction = "Horde" } },
			ns.KnownQuests.InZone("Gnomeregan"))
	end)

	it("fills in a dungeon's quests from another source, after ours and the player's (#749)", function()
		start()
		local data = { quests = { [1] = { level = 35, texts = { esES = { title = "Las guerras", zone = "Gnomeregan" } } } } }
		local zoned = { questiedb = {
			{ 1, "Otra versión", 35, "Gnomeregan", "Alliance" }, -- ours wins
			{ 5, "Artificiales esenciales", 30, "Gnomeregan", nil },
			{ 6, "Sin zona" }, -- no zone: left out
		} }
		local list = ns.KnownQuests.Zones(data, "esES", {}, zoned)[ns.Normalize("Gnomeregan")]
		assert.are.same({ { questID = 1, title = "Las guerras", level = 35 },
			{ questID = 5, title = "Artificiales esenciales", level = 30 } }, list)
	end)
end)
