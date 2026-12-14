-- Providers/Creatures.lua: where creatures are found, from the static data pack
describe("Providers/Creatures.lua", function()
	local ns, frame, loads, locale, log
	local MAPS = dofile("spec/fixtures/maps.lua")

	local PACK = {
		creatures = {
			[40] = {
				names = { esES = "Minero kóbold", enUS = "Kobold Miner" },
				also = { "Minero klbold" },
				areas = { { 1426, 4000, 4000, 6000, 4000, 6000, 6000, 4000, 6000 } },
				points = { { 1455, 1000, 2000 } },
			},
			[476] = {
				names = { esES = "Geomántico kóbold" },
				reaction = "hostile",
				quests = { 91723 },
				areas = { { 1426, 1000, 1000, 2000, 1000, 2000, 2000 } },
			},
			[79] = {
				names = { esES = "Narg el Capataz" },
				rank = "rare",
				points = { { 1426, 4100, 7900 } },
			},
			[6109] = {
				names = { esES = "Azuregos" },
				rank = "worldboss",
				points = { { 1426, 5000, 5000 } },
			},
			[1922] = {
				names = { esMX = "Lobo gris del bosque" },
				points = { { 1426, 6408, 6534 }, { 1426, 6708, 6818 } },
			},
		},
	}

	before_each(function()
		ResetWoW()
		rawset(_G, "MapScoutDataForever", nil)
		loads, locale, log = 0, "esES", {}
		StubGlobals({
			WOW_PROJECT_ID = 18,
			GetLocale = function() return locale end,
			C_Map = {
				GetMapInfo = function(id)
					return MAPS[id] or { mapID = id, name = "?", mapType = 3, parentMapID = 1415 }
				end,
				GetMapChildrenInfo = function() return {} end,
			},
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
			C_QuestLog = {
				GetNumQuestLogEntries = function() return #log end,
				GetInfo = function(i) return { questID = log[i].id } end,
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
					rawset(_G, "MapScoutDataForever", { categories = { creatures = function() return PACK end } })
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
			"Core/Packs.lua", "Core/Recorder.lua", "Core/RecorderQuests.lua", "Core/RecorderKills.lua",
			"API/MapScoutAPI.lua", "API/Registry.lua", "Search/Query.lua", "Search/Index.lua", "Search/Engine.lua",
			"Providers/Creatures.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
	end

	after_each(function()
		rawset(_G, "MapScoutDataForever", nil)
	end)

	local function entries()
		return ns.Registry.Get("creatures").entries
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

	it("gives one result per creature, with every area and point and the zone of each", function()
		start()
		assert.are.equal(1, loads)
		assert.are.equal(5, #entries())
		local miner = entry(40)
		assert.are.equal("Minero kóbold", miner.name)
		assert.are.equal("Dun Morogh, Forjaz", ns.Subtitle(miner))
		assert.are.same({
			{ mapID = 1426, points = { 0.4, 0.4, 0.6, 0.4, 0.6, 0.6, 0.4, 0.6 } },
			{ mapID = 1455, points = { 0.1, 0.2 } },
		}, AsPlaces(miner.areas))
		-- its own point: the middle of its first area
		assert.are.equal(1426, miner.mapID)
		assert.is_true(math.abs(miner.x - 0.5) < 1e-4 and math.abs(miner.y - 0.5) < 1e-4)
		assert.are.same({}, ReportedErrors)
	end)

	it("keeps 16 fields at most per entry, its subtitle worked out when shown (#419)", function()
		start()
		local wolf = entry(476) or entries()[1]
		local fields = 0
		for _ in pairs(wolf) do
			fields = fields + 1
		end
		assert.is_true(fields <= 16)
		assert.is_nil(rawget(wolf, "subtitle"))
		assert.is_string(ns.Subtitle(wolf))
	end)

	it("puts rares and world bosses in their own categories, saying so in the subtitle", function()
		start()
		local narg, boss = entry(79), entry(6109)
		assert.are.equal("rares", narg.category)
		assert.are.equal("Raro · Dun Morogh", ns.Subtitle(narg))
		assert.are.equal("worldbosses", boss.category)
		assert.are.equal("Jefe del mundo · Dun Morogh", ns.Subtitle(boss))
		assert.is_nil(entry(40).category)
		local function names(text)
			local list = {}
			for _, found in ipairs(search(text)) do
				list[#list + 1] = found.name
			end
			table.sort(list)
			return list
		end
		assert.are.same({ "Narg el Capataz" }, names("@raro"))
		assert.are.same({ "Narg el Capataz" }, names("@rare"))
		assert.are.same({ "Azuregos" }, names("@jefe"))
		assert.are.same({ "Azuregos" }, names("@boss"))
	end)

	it("says an elite is one, and its level in the subtitle when known (#383, #406)", function()
		start()
		local elite = ns.Creatures.Entry(471, { names = { esES = "Madre Colmillo" }, rank = "elite", levels = { 7, 10 },
			points = { { 1426, 5000, 5000 } } }, "esES")
		assert.are.equal("Élite · Nivel 7–10 · Dun Morogh", ns.Subtitle(elite))
		assert.are.equal("Élite · Nivel 7–10", ns.SubtitlePrefix(elite)) -- kept when the list splits it by zone
		assert.is_nil(elite.category) -- not a rare
		assert.are.equal(ns.Creatures.AddTooltip, elite.moreTooltip) -- reaction and kills (#372): the subtitle isn't told twice
		local wolf = ns.Creatures.Entry(69, { names = { esES = "Lobo" }, levels = { 5, 5 },
			points = { { 1426, 5000, 5000 } } }, "esES")
		assert.are.equal("Nivel 5 · Dun Morogh", ns.Subtitle(wolf))
		assert.are.equal("Nivel 12", ns.Creatures.LevelText({ 12, 12 }))
	end)

	it("takes from another source the rank and level ours doesn't know, never over ours", function()
		local joined = ns.Creatures.Joined({ creatures = {
			[79] = { names = { esES = "Narg" }, points = { { 1426, 1000, 1000 } } },
			[80] = { names = { esES = "Otro" }, rank = "rare", points = { { 1426, 1000, 1000 } } },
		} }, { questiedb = {
			[79] = { names = { esES = "Narg" }, rank = "rare", levels = { 10, 10 },
				shaped = { { mapID = 1426, points = { 0.2, 0.2 } } } }, -- the same map: its areas are left out
			[80] = { names = { esES = "Otro" }, rank = "elite", shaped = {} },
		} })
		assert.are.equal("rare", joined.creatures[79].rank)
		assert.are.same({ 10, 10 }, joined.creatures[79].levels)
		assert.are.equal("rare", joined.creatures[80].rank) -- ours wins
		-- where each comes from (#412): 79 learns its level from QuestieDB; 80 nothing
		assert.are.same({ "mapscout", "questiedb" }, ns.Creatures.Entry(79, joined.creatures[79], "esES").origin)
		assert.are.equal("mapscout", ns.Creatures.Entry(80, joined.creatures[80], "esES").origin)
	end)

	it("keeps the rank and reaction of a creature joined with another source's", function()
		local joined = ns.Creatures.Joined({ creatures = { [79] = { names = { esES = "Narg" }, rank = "rare",
			reaction = "hostile", points = { { 1426, 1000, 1000 } } } } },
			{ other = { [79] = { names = { enUS = "Narg" }, shaped = { { mapID = 1429, points = { 0.1, 0.1 } } } } } })
		assert.are.equal("rare", joined.creatures[79].rank)
		assert.are.equal("hostile", joined.creatures[79].reaction)
	end)

	it("names at most 3 zones in the subtitle, but every zone finds it", function()
		local many = { names = { esES = "Lobo viajero" }, points = {} }
		for _, mapID in ipairs({ 1426, 1455, 1453, 1454 }) do
			many.points[#many.points + 1] = { mapID, 5000, 5000 }
		end
		local wolf = ns.Creatures.Entry(9, many, "esES")
		assert.are.equal("Dun Morogh, Forjaz, Ciudad de Ventormenta … y 1 más", ns.Subtitle(wolf))
		assert.truthy(table.concat(wolf.keywords, " "):find("orgrimmar", 1, true))
	end)

	it("colours a creature's areas by its level and says in its tooltip whether it attacks on sight (#407)", function()
		start()
		local hostile, unknown = entry(476), entry(40)
		assert.is_true(hostile.levelColors)
		assert.is_true(unknown.levelColors)
		local tooltip = { lines = {} }
		function tooltip:AddLine(text, r, g, b) self.lines[#self.lines + 1] = { text, r, g, b } end
		ns.Creatures.AddTooltip(tooltip, hostile)
		assert.are.same({ "Ataca nada más verte", 1, 0.2, 0.15 }, tooltip.lines[1])
		tooltip.lines = {}
		ns.Creatures.AddTooltip(tooltip, unknown)
		assert.is_nil(tooltip.lines[1]) -- not known: nothing
	end)

	it("names a creature in the player's language, a close one, English or any", function()
		start()
		assert.are.equal("Lobo gris del bosque", entry(1922).name) -- esMX for an esES player
		locale = "enUS"
		ns.Registry.SetEnabled("creatures", false)
		ns.Registry.SetEnabled("creatures", true)
		assert.are.equal("Kobold Miner", entry(40).name)
		assert.are.equal("Geomántico kóbold", entry(476).name) -- the only one there is
	end)

	it("is found by its name in any language, and with @ words", function()
		start()
		assert.are.equal(40, search("kobold miner")[1].id)
		assert.are.equal(40, search("minero")[1].id)
		assert.are.equal(40, search("klbold")[1].id) -- the game's typo still finds it
		assert.are.equal(1922, search("@enemigo lobo")[1].id)
		assert.are.equal(1922, search("@enemy lobo")[1].id)
		assert.are.equal(5, #search("@criatura")) -- rares and world bosses too
		assert.are.equal(5, #search("@creature"))
	end)

	-- how a creature scores: QUEST_WEIGHT when a quest wants it (#416)
	local function weight(id)
		return ns.Index.Weight({ provider = "creatures", entry = entry(id) })
	end

	it("puts first the creatures a quest of the log asks to kill, building nothing again (#416)", function()
		start()
		assert.are.equal(weight(40), weight(476))
		local built = entries()
		-- a quest the pack knows asks for it
		log = { { id = 91723, objectives = {} } }
		frame:Fire("QUEST_LOG_UPDATE")
		RunTimers()
		assert.are.equal(built, entries()) -- the same entries: nothing built again
		assert.are.equal(ns.Creatures.QUEST_WEIGHT, weight(476))
		assert.are.equal(ns.Creatures.WEIGHT, weight(40))
		local all = search("kobold")
		assert.are.equal(476, all[1].id)
		-- a kill objective that names it, in any of its languages
		log = { { id = 7, objectives = { { type = "monster", text = "Kobold Miner slain: 0/10" } } } }
		frame:Fire("QUEST_LOG_UPDATE")
		RunTimers()
		assert.are.equal(ns.Creatures.QUEST_WEIGHT, weight(40))
		assert.are.equal(ns.Creatures.WEIGHT, weight(476))
		assert.are.equal(40, search("kobold")[1].id)
		assert.are.equal(built, entries())
	end)

	it("builds the entries of many creatures in steps, in the same order (#420)", function()
		start()
		local sync = {}
		for i, e in ipairs(entries()) do
			sync[i] = e.id
		end
		local others = {}
		for npc = 9001, 9040 do
			others[npc] = { names = { esES = "Otra " .. npc }, shaped = { { mapID = 1426, points = { 0.3, 0.3 } } } }
		end
		ns.Creatures.SYNC_LIMIT = 10
		ns.Creatures.SetExtra("questiedb", others)
		assert.are.same(sync, (function() -- the old entries until the new ones are built
			local ids = {}
			for i, e in ipairs(entries()) do
				ids[i] = e.id
			end
			return ids
		end)())
		while PendingTimers() > 0 do
			RunTimers()
		end
		local ids = {}
		for i, e in ipairs(entries()) do
			ids[i] = e.id
		end
		assert.are.equal(#sync + 40, #ids)
		for i = 2, #ids do
			assert.is_true(ids[i - 1] < ids[i])
		end
		assert.are.equal("Otra 9001", entry(9001).name)
	end)

	it("loads nothing and listens to nothing while off", function()
		start()
		ns.Registry.SetEnabled("creatures", false)
		assert.is_false(ns.Packs.IsBuilt("creatures"))
		log = { { id = 91723, objectives = {} } }
		frame:Fire("QUEST_LOG_UPDATE")
		RunTimers()
		assert.are.same({}, entries())
		ns.Registry.SetEnabled("creatures", true)
		assert.are.equal(ns.Creatures.QUEST_WEIGHT, weight(476))
	end)
end)
