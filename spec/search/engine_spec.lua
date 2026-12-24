-- Search/Index.lua and Search/Engine.lua: indexing and scoring
describe("Search engine", function()
	local ns, Registry, Engine

	local function entry(id, name, extra)
		local e = { id = id, name = name, mapID = 1455, x = 0.5, y = 0.5 }
		for k, v in pairs(extra or {}) do
			e[k] = v
		end
		return e
	end

	local function load(saved)
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[1]
		for _, file in ipairs({ "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua",
			"Search/Query.lua", "Search/Index.lua", "Search/Engine.lua" }) do
			LoadAddonFile(file, ns)
		end
		Registry, Engine = ns.Registry, ns.Engine
		_G.MapScoutDB = saved
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
	end

	local function provider(id, entries, spec)
		spec = spec or {}
		spec.name = spec.name or id
		local p = MapScoutAPI:RegisterProvider(id, spec)
		p:SetEntries(entries)
		return p
	end

	local function search(text, opts)
		local results, stats = Engine.Search(ns.Query.Parse(text), opts)
		local names = {}
		for i, r in ipairs(results) do
			names[i] = r.item.entry.name
		end
		return names, stats, results
	end

	before_each(function()
		ResetWoW()
		load()
	end)

	describe("a level range (#671)", function()
		before_each(function()
			provider("creatures", {
				entry(1, "Young Wolf", { levels = { 2, 3 } }),
				entry(2, "Gray Wolf", { levels = { 7, 8 } }),
				entry(3, "Wolf Den", {}), -- no level known
			}, { filter = "creature" })
			provider("quests", { entry(4, "Wolf hunt", { level = 8, questID = 4 }) })
			provider("items", { entry(5, "Wolf Pelt", { levels = { 7, 8 } }) }) -- its areas' level, not its own
		end)

		it("keeps creatures and quests whose level falls in it", function()
			local names = search("wolf level:6-10")
			table.sort(names)
			assert.are.same({ "Gray Wolf", "Wolf hunt" }, names)
			assert.are.same({ "Young Wolf" }, search("wolf level:3"))
		end)

		it("works with an @ word, and alone", function()
			assert.are.same({ "Gray Wolf" }, search("@creature level:5-9"))
			local names = search("level:8")
			table.sort(names)
			assert.are.same({ "Gray Wolf", "Wolf hunt" }, names)
		end)

		it("asks a connector for a quest's level when it has none", function()
			provider("knownquests", { entry(6, "Wolf trouble", { questID = 6 }) })
			ns.Lookups = { Ask = function(name, questID)
				return name == "questInfo" and questID == 6 and { level = 12 } or nil
			end }
			assert.are.same({ "Wolf trouble" }, search("wolf level:12"))
		end)
	end)

	describe("an NPC listed twice (#99)", function()
		before_each(function()
			ns.Yards = function(mapA, xa, ya, mapB, xb, yb)
				return mapA == mapB and math.sqrt((xa - xb) ^ 2 + (ya - yb) ^ 2) * 1000 or nil
			end
			ns.PlacesOf = function() return nil end
			ns.PointsAsSpots = function() return nil end
			provider("creatures", {
				entry(1, "Coira Riflelargo", { x = 0.5, y = 0.5 }),
				entry(2, "Angus Manomartillo", { x = 0.3, y = 0.3 }),
				entry(3, "Coira Riflelargo", { x = 0.9, y = 0.9 }), -- another one, far away
			})
			provider("services", { entry(1, "Coira Riflelargo", { x = 0.501, y = 0.5 }),
				entry(2, "Angus Manomartillo", { x = 0.3, y = 0.3 }) })
			provider("trainers", { entry(1, "Angus Manomartillo", { x = 0.301, y = 0.3 }) })
		end)

		it("lists it once, as the service or trainer, not as a creature there too", function()
			local _, _, results = search("coira")
			local found = {}
			for i, r in ipairs(results) do
				found[i] = r.item.provider .. ":" .. r.item.entry.id
			end
			table.sort(found)
			assert.are.same({ "creatures:3", "services:1" }, found) -- the far one is someone else
		end)

		it("keeps a service and a trainer of the same NPC, and the creature when only creatures are searched", function()
			local _, _, results = search("angus")
			local found = {}
			for i, r in ipairs(results) do
				found[i] = r.item.provider
			end
			table.sort(found)
			assert.are.same({ "services", "trainers" }, found)
			local query = ns.Query.Parse("coira")
			query.filters = { { provider = "creatures" } } -- as @creature
			assert.are.equal(2, #(ns.Engine.Search(query))) -- both creatures: no service among them
		end)
	end)

	describe("scoring", function()
		it("ranks exact name > starts with > word > contains", function()
			provider("p", {
				entry(1, "Contrabanco"), entry(2, "Gran Banco"), entry(3, "Bancos del gremio"),
				entry(4, "Banco de Forjaz"), entry(5, "Banco"), entry(6, "Taberna"),
			})
			assert.are.same({ "Banco", "Banco de Forjaz", "Bancos del gremio", "Gran Banco", "Contrabanco" }, search("banco"))
		end)

		it("needs every typed word, in any order", function()
			provider("p", { entry(1, "Banco de Forjaz"), entry(2, "Banco de Ventormenta"), entry(3, "Forjaz") })
			assert.are.same({ "Banco de Forjaz" }, search("forjaz banco"))
			assert.are.same({ "Banco de Forjaz" }, search("ban forj"))
		end)

		it("ignores accents, case and apostrophes", function()
			provider("p", { entry(1, "Cañón de Grom'gol") })
			assert.are.same({ "Cañón de Grom'gol" }, search("CANON gromgol"))
		end)

		it("matches keywords, below a match in the name", function()
			provider("p", {
				entry(1, "Buzón", { keywords = { "mailbox", "correo" } }),
				entry(2, "Mailbox Street"),
			})
			assert.are.same({ "Mailbox Street", "Buzón" }, search("mailbox"))
			assert.are.same({ "Buzón" }, search("correo"))
		end)

		it("renames an entry in place: found by both names (#560)", function()
			local p = provider("p", { entry(1, "Quick Strike Ring"), entry(2, "Anillo de plata") })
			p:SetEntries({ entry(1, "Quick Strike Ring"), entry(2, "Anillo de plata") }, { frozen = true })
			assert.are.same({ "Anillo de plata" }, search("anillo"))
			local version = ns.Index.version
			assert.is_true(ns.Index.Rename("p:1", "Anillo de golpe rápido"))
			assert.is_true(ns.Index.version > version)
			local both = search("anillo")
			table.sort(both)
			assert.are.same({ "Anillo de golpe rápido", "Anillo de plata" }, both)
			assert.are.same({ "Anillo de golpe rápido" }, search("golpe rapido"))
			assert.are.same({ "Anillo de golpe rápido" }, search("quick strike"))
			assert.is_false(ns.Index.Rename("p:1", "Anillo de golpe rápido")) -- the same name
			assert.is_false(ns.Index.Rename("p:9", "Nada")) -- not indexed
		end)

		it("uses the entry's weight to break close scores", function()
			provider("p", { entry(1, "Posada A", { weight = 0 }), entry(2, "Posada B", { weight = 1 }) })
			assert.are.same({ "Posada B", "Posada A" }, search("posada"))
		end)

		it("keeps a stable order: shorter name, then alphabetical, then key", function()
			provider("p", { entry(3, "Inn B"), entry(1, "Inn Aa"), entry(2, "Inn A") })
			provider("q", { entry(1, "Inn A") })
			local _, _, results = search("inn")
			local keys = {}
			for i, r in ipairs(results) do
				keys[i] = r.item.key
			end
			assert.are.same({ "p:2", "q:1", "p:3", "p:1" }, keys)
		end)
	end)

	describe("typos", function()
		it("finds words with one wrong, missing, extra or swapped letter", function()
			provider("p", { entry(1, "Ventormenta"), entry(2, "Orgrimmar") })
			for _, typo in ipairs({ "ventormneta", "ventormenta", "vemtormenta", "ventrmenta", "orgrimar", "orgrimmmar" }) do
				local names, stats, results = search(typo)
				assert.are.equal(1, #names, typo)
				if typo ~= "ventormenta" then
					assert.is_true(stats.fuzzy and results[1].fuzzy == true, typo)
				end
			end
		end)

		it("accepts a typo while still typing a long word", function()
			provider("p", { entry(1, "Ventormenta") })
			assert.are.same({ "Ventormenta" }, search("vetnor")) -- swapped letters
		end)

		it("in short words, accepts a missing, extra or swapped letter, not a different one", function()
			provider("p", { entry(1, "Posada"), entry(2, "Mercader de armaduras pesadas") })
			assert.are.same({ "Posada" }, search("posda")) -- missing
			assert.are.same({ "Posada" }, search("psoada")) -- swapped
			assert.are.same({ "Posada" }, search("posadda")) -- extra
			assert.are.same({}, search("posafa")) -- a different letter
			assert.are.same({ "Posada" }, search("posada")) -- not "pesadas"
		end)

		it("always needs the first letter right", function()
			provider("p", { entry(1, "Ventormenta"), entry(2, "Posada") })
			assert.are.same({}, search("bentormenta"))
			assert.are.same({}, search("opsada"))
		end)

		it("in long words, still accepts up to two of any kind", function()
			provider("p", { entry(1, "Ventormenta") })
			assert.are.same({ "Ventormenta" }, search("ventormemta")) -- a different letter, 11 letters
			assert.are.same({ "Ventormenta" }, search("vemtormemta")) -- two of them
		end)

		it("doesn't guess with fewer than 4 letters", function()
			provider("p", { entry(1, "Ventormenta") })
			assert.are.same({}, search("vnt"))
		end)

		it("only looks for typos when the normal search finds few results", function()
			local list = {}
			for i = 1, 6 do
				list[i] = entry(i, "Posada " .. i)
			end
			list[7] = entry(7, "Posadas")
			list[8] = entry(8, "Pisada")
			provider("p", list)
			local names, stats = search("posada")
			assert.is_false(stats.fuzzy)
			assert.are.equal(7, #names) -- "Pisada" (one letter away) not added
		end)

		it("measures the distance between words", function()
			assert.are.equal(0, Engine.Distance("abc", "abc", 2))
			assert.are.equal(1, Engine.Distance("abcd", "abdc", 2)) -- swap
			assert.are.equal(1, Engine.Distance("abcd", "abd", 2))
			assert.are.equal(1, Engine.Distance("abcd", "abxd", 2))
			assert.are.equal(2, Engine.Distance("kitten", "sitting", 1)) -- over max: max + 1
			assert.are.equal(2, Engine.Distance("abcd", "abxd", 2, true)) -- a changed letter counts two
			assert.are.equal(1, Engine.Distance("abcd", "abdc", 2, true)) -- a swap still one
		end)
	end)

	describe("limits and filters", function()
		it("caps results at the player's option, 50 by default, or opts.max", function()
			local list = {}
			for i = 1, 60 do
				list[i] = entry(i, "Buzón " .. i)
			end
			provider("p", list)
			assert.are.equal(50, #search("buzon"))
			MapScoutDB.options.maxResults = 10
			assert.are.equal(10, #search("buzon"))
			assert.are.equal(3, #search("buzon", { max = 3 }))
		end)

		it("searches only the providers and categories of the @ filters", function()
			provider("flights", { entry(1, "Forjaz (vuelos)") }, { filter = "flights" })
			provider("services", {
				entry(1, "Banco de Forjaz", { category = "bank" }),
				entry(2, "Buzón de Forjaz", { category = "mail" }),
				entry(3, "Forjaz sin categoría"),
			}, {
				filter = "services",
				categories = { { id = "bank", name = "Banks", filter = "bank" }, { id = "mail", name = "Mail", filter = "mailbox" } },
			})
			assert.are.equal(4, #search("forjaz"))
			assert.are.same({ "Forjaz (vuelos)" }, search("@flights forjaz"))
			assert.are.same({ "Buzón de Forjaz" }, search("@mailbox forjaz"))
			assert.are.equal(3, #search("@services forjaz"))
			assert.are.same({ "Banco de Forjaz", "Buzón de Forjaz" }, search("@bank @mailbox forjaz"))
		end)

		it("lists everything a filter selects when there is no text", function()
			provider("flights", { entry(1, "B"), entry(2, "A") }, { filter = "flights" })
			assert.are.same({ "A", "B" }, search("@flights"))
			assert.are.same({}, search(""))
		end)

		it("leaves out turned-off providers and categories", function()
			provider("p", { entry(1, "Buzón", { category = "mail" }), entry(2, "Buzón libre") },
				{ categories = { { id = "mail", name = "Mail" } } })
			provider("off", { entry(1, "Buzón apagado") })
			Registry.SetEnabled("off", false)
			MapScoutDB.options.categories["p.mail"] = false
			assert.are.same({ "Buzón libre" }, search("buzon"))
		end)
	end)

	describe("aliases", function()
		it("puts the alias' result first, even if its name doesn't match", function()
			provider("p", { entry(1, "Casa de subastas"), entry(2, "Ah'Kahet") })
			MapScoutDB.aliases.ah = "p:1"
			assert.are.same({ "Casa de subastas", "Ah'Kahet" }, search("ah"))
		end)
	end)

	describe("narrowing and the index", function()
		it("checks only the previous matches when the text grows", function()
			local list = {}
			for i = 1, 30 do
				list[i] = entry(i, (i % 2 == 0 and "Ventana " or "Puerta ") .. i)
			end
			provider("p", list)
			local _, first = search("ven")
			assert.is_false(first.narrowed)
			assert.are.equal(15, first.candidates) -- only the items with a word that has "ven"
			local names, second = search("venta")
			assert.is_true(second.narrowed)
			assert.are.equal(15, second.candidates)
			assert.are.equal(15, #names)
			local _, other = search("pue")
			assert.is_false(other.narrowed) -- not an extension
		end)

		it("checks from scratch only the items with a word that can match", function()
			local list = {}
			for i = 1, 40 do
				list[i] = entry(i, (i <= 4 and "Murloc " or "Lobo ") .. i, { keywords = { i == 5 and "Kamur" or "Elwynn" } })
			end
			provider("p", list)
			local names, stats = search("mur")
			assert.are.equal(5, stats.candidates) -- four names and one keyword ("Kamur" contains it)
			assert.are.equal(5, #names)
			Engine.Reset()
			local _, one = search("m") -- one letter: no search (#503)
			assert.is_true(one.tooShort)
			Engine.Reset()
			local _, short = search("mu") -- two letters: only words starting with them ("Kamur" isn't)
			assert.are.equal(4, short.candidates)
			Engine.Reset()
			local _, two = search("lobo elw") -- the longest word is looked up
			assert.are.equal(36, two.candidates)
			Engine.Reset()
			local _, none = search("zzz")
			assert.are.equal(0, none.candidates)
		end)

		it("finds the same, in the same order, as checking every item", function()
			provider("places", {
				entry(1, "Banco de Forjaz", { category = "bank", keywords = { "Ironforge" } }),
				entry(2, "Buzón de Forjaz", { category = "mail" }),
				entry(3, "Forjaz"), entry(4, "Bosque de Elwynn", { keywords = { "elwynn forest" } }),
				entry(5, "Contrabanco"), entry(6, "Banana"), entry(7, "Anana anana"),
				entry(8, "Ventormenta", { keywords = { "Stormwind" } }), entry(9, "Aventura"),
				entry(10, "Lobo malsano"), entry(11, "Lobo sarnoso"), entry(12, "Murloc"),
				entry(13, "Ah'Kahet"), entry(14, "A"), entry(15, "Ab"),
				entry(16, "Forjazero", { keywords = { "forjaz" } }), entry(17, "Lobezno", { keywords = { "lo", "lobo" } }),
			}, { filter = "places", categories = { { id = "bank", name = "Banks", filter = "bank" },
				{ id = "mail", name = "Mail", filter = "mailbox" } } })
			provider("other", { entry(1, "Banco de Ventormenta"), entry(2, "Lobo invernal") }, { filter = "other" })
			MapScoutDB.options.categories["places.mail"] = false
			local texts = { "b", "ba", "ban", "banco", "anco", "nan", "ana", "a", "ab", "for", "forjaz banco",
				"ban for", "elw", "forest", "storm", "ven", "vent", "ventormenta", "lobo", "lo sar", "mur",
				"ah", "kah", "@bank for", "@places ban", "@other lobo", "lobo @places", "zzz", "ventormneta",
				"o", "de", "forjaz", "forjaze", "lo", "lob", "l" }
			MapScoutDB.favorites["places:11"] = true -- a favorite is never left out
			for _, text in ipairs(texts) do
				for _, opts in ipairs({ {}, { max = 1 }, { max = 3 }, { max = 3, zoneMapID = 1455 } }) do
					Engine.Reset()
					Engine.FULL_SCAN = true
					local all = search(text, opts)
					Engine.Reset()
					Engine.FULL_SCAN = false
					local looked = search(text, opts)
					assert.are.same(all, looked, text)
				end
			end
			for _, opts in ipairs({ { zoneMapID = 1455 }, { max = 3 } }) do
				Engine.Reset()
				Engine.FULL_SCAN = true
				local all = search("o", opts)
				Engine.Reset()
				Engine.FULL_SCAN = false
				assert.are.same(all, search("o", opts))
			end
		end)

		it("counts the index's words", function()
			provider("p", { entry(1, "Lobo de Elwynn"), entry(2, "Lobo de Elwynn"), entry(3, "Oso") })
			search("lobo")
			local words, letters = ns.Index.WordStats()
			assert.are.equal(4, words) -- lobo, de, elwynn, oso
			assert.are.equal(#" lobo de elwynn oso ", letters)
		end)

		it("doesn't narrow after the index changed", function()
			local p = provider("p", { entry(1, "Ventana") })
			search("ven")
			p:SetEntries({ entry(1, "Ventana"), entry(2, "Ventisca") })
			local names, stats = search("vent")
			assert.is_false(stats.narrowed)
			assert.are.equal(2, #names)
		end)

		it("narrows also when letters are deleted, from an earlier search", function()
			provider("p", { entry(1, "Ventana"), entry(2, "Ventisca"), entry(3, "Venado"), entry(4, "Puerta") })
			search("ven")
			search("ventan")
			local names, stats = search("venta") -- back: narrowed from "ven", not from all
			assert.is_true(stats.narrowed)
			assert.are.equal(3, stats.candidates)
			assert.are.equal(1, #names)
			local _, again = search("ventan") -- searched before: only its own matches
			assert.is_true(again.narrowed)
			assert.are.equal(1, again.candidates)
		end)

		it("warms the index in steps, and starts a part again if its entries change", function()
			local list = {}
			for i = 1, 120 do
				list[i] = entry(i, "Sitio " .. i)
			end
			local p = provider("p", list)
			ns.FRAME_BUDGET_MS = 1e9 -- the test machine's clock: never short of time
			ns.Index.WARM_STEP = 50
			ns.Index.Warm()
			assert.are.equal(0, (ns.Index.Stats()))
			RunTimers()
			local built, items = ns.Index.Stats()
			assert.are.equal(1, built)
			assert.are.equal(120, items)
			p:SetEntries({ entry(1, "Otro") }) -- map closed: not warmed again by itself
			assert.are.equal(0, (ns.Index.Stats()))
			ns.Index.Warm()
			RunTimers()
			assert.are.same({ "Otro" }, search("otro"))
		end)

		it("matches 1 or 2 letters only at a word's start, 3 also inside", function()
			provider("p", { entry(1, "Ventormenta"), entry(2, "Cueva"), entry(3, "Valle de Elwynn"),
				entry(4, "Aventura", { keywords = { "Puerto Vela" } }) })
			assert.are.same({ "Cueva" }, search("cu"))
			local names, stats = search("v")
			assert.are.same({}, names) -- one letter: no search (#503)
			assert.is_true(stats.tooShort)
			names, stats = search("ve")
			table.sort(names)
			assert.are.same({ "Aventura", "Ventormenta" }, names) -- Aventura by its keyword ("Vela")
			assert.is_false(stats.narrowed)
			names, stats = search("ven")
			assert.is_false(stats.narrowed)
			table.sort(names)
			assert.are.same({ "Aventura", "Ventormenta" }, names) -- inside a word again
			names, stats = search("vm")
			assert.are.same({}, names)
			assert.is_false(stats.fuzzy) -- no typos in short words: the pass is skipped
		end)

		it("matches keywords through the quick check too, and words in any order", function()
			provider("p", { entry(1, "Banco", { keywords = { "Oro de Forjaz" } }), entry(2, "Puerta") })
			assert.are.same({ "Banco" }, search("forj"))
			assert.are.same({ "Banco" }, search("oro banc"))
			assert.are.same({}, search("banco puerta"))
		end)

		it("reuses the candidates while the index is the same, and not after a change", function()
			local p = provider("p", { entry(1, "Ventana"), entry(2, "Puerta", { category = "door" }) }, {
				categories = { { id = "door", name = "Doors" } },
			})
			assert.are.same({ "Puerta" }, search("puer"))
			assert.are.same({}, search("venx")) -- not an extension: candidates again, from the kept list
			assert.are.same({ "Puerta" }, search("puer"))
			Registry.SetCategoryEnabled("p", "door", false)
			assert.are.same({}, search("puer"))
			Registry.SetCategoryEnabled("p", "door", true)
			p:SetEntries({ entry(1, "Ventana"), entry(3, "Puertas") })
			assert.are.same({ "Puertas" }, search("puer"))
		end)

		it("normalizes each entry once, not on every search", function()
			provider("p", { entry(1, "Cañón"), entry(2, "Árbol") })
			search("can")
			local calls = 0
			local normalize = ns.Normalize
			ns.Normalize = function(...)
				calls = calls + 1
				return normalize(...)
			end
			Engine.Reset()
			search("arbol")
			search("arb")
			assert.are.equal(2, calls) -- only the two queries
		end)

		it("drops a provider's part of the index when it is turned off", function()
			provider("p", { entry(1, "Ventana") })
			search("ven")
			assert.are.same({ 1, 1 }, { ns.Index.Stats() })
			Registry.SetEnabled("p", false)
			assert.are.same({ 0, 0 }, { ns.Index.Stats() })
			assert.are.same({}, search("ventana"))
		end)
	end)

	it("/ms debug search and bench print results and times", function()
		provider("p", { entry(1, "Ventormenta"), entry(2, "Ventana") })
		SlashCmdList.MAPSCOUT("debug search vent")
		assert.matches('"vent": 2 results', ChatLog[#ChatLog - 2], 1, true)
		assert.matches("1. Ventana (p)", ChatLog[#ChatLog - 1], 1, true)
		SlashCmdList.MAPSCOUT("debug bench vent")
		assert.matches('"vent": [%d.]+ ms %(checking everything: [%d.]+ ms%), 2 candidates, 2 results, typos: yes · typed letter by letter %(4 searches%): [%d.]+ ms, slowest [%d.]+ ms · index: 1 providers, 2 entries, 2 words, built in',
			ChatLog[#ChatLog])
	end)

	it("lets go of the sources kept between searches when a provider changes (#489)", function()
		local loads = 0
		local item = entry("i", "Lino", { loadSources = function()
			loads = loads + 1
			return { { name = "Lobo", mapID = 1455, x = 0.5, y = 0.5 } }
		end })
		local p = provider("p", { item })
		ns.SourcesOf(item)
		ns.SourcesOf(item)
		assert.are.equal(1, loads) -- kept
		p:SetEntries({ item }) -- the provider changed: nothing old is held
		ns.SourcesOf(item)
		assert.are.equal(2, loads)
	end)

	it("finds the same through typos looking only at close words as looking at every item (#502)", function()
		local syllables = { "po", "sa", "da", "ban", "co", "lo", "bo", "fe", "ria", "mon", "ta", "ña", "ga", "rra" }
		local state = 5
		local function random(n) -- the same numbers on every run
			state = (state * 1103515245 + 12345) % 2147483648
			return state % n + 1
		end
		local list = {}
		for i = 1, 400 do
			local name = {}
			for w = 1, random(3) do
				local word = ""
				for _ = 1, random(3) + 1 do
					word = word .. syllables[random(#syllables)]
				end
				name[w] = word
			end
			list[i] = entry(i, table.concat(name, " "), { keywords = random(4) == 1 and { "posada vieja" } or nil,
				category = random(2) == 1 and "a" or nil })
		end
		provider("p", list, { categories = { { id = "a", name = "A", filter = "aaa" } } })
		local found = 0
		for _, text in ipairs({ "posdaa", "posda", "banoc", "lobbo", "monataña", "feria posdaa", "@aaa posdaa",
			"poasda vieja" }) do
			Engine.FULL_SCAN = true
			local expected, expectedStats = search(text, { max = 100 })
			Engine.FULL_SCAN = nil
			local got, stats = search(text, { max = 100 })
			assert.are.same(expected, got, text)
			assert.are.equal(expectedStats.fuzzy, stats.fuzzy, text)
			found = found + #got
		end
		assert.is_true(found > 20) -- the typos do find things
	end)

	it("finds the same through words of sources looking only at items named by a typed word (#509)", function()
		local things = { "Saco", "Paño", "Bolsa", "Hilo", "Cuero", "Garra" }
		local stuffs = { "lino", "seda", "lana", "grueso", "fino" }
		local beasts = { "Lobo", "Jabalí", "Araña", "Oso", "Kóbold" }
		local state = 9
		local function random(n) -- the same numbers on every run
			state = (state * 1103515245 + 12345) % 2147483648
			return state % n + 1
		end
		local list = {}
		for i = 1, 300 do
			local sources = {}
			for s = 1, random(3) do
				sources[s] = { name = beasts[random(#beasts)] .. " " .. ({ "gris", "joven", "viejo" })[random(3)] }
			end
			list[i] = entry(i, things[random(#things)] .. " de " .. stuffs[random(#stuffs)] .. " " .. i,
				{ sources = random(5) == 1 and nil or sources })
		end
		provider("p", list)
		local was = Engine.SOURCE_ITEMS
		Engine.SOURCE_ITEMS = 5 -- few: which items are looked at first matters
		local found = 0
		for _, text in ipairs({ "saco lobo", "lino jabali", "paño de oso", "bolsa arana joven", "seda kobold",
			"hilo lobo gris", "garra de lana oso" }) do
			Engine.FULL_SCAN = true
			local expected, expectedStats = search(text, { max = 100 })
			Engine.FULL_SCAN = nil
			local got, stats = search(text, { max = 100 })
			assert.are.same(expected, got, text)
			assert.are.same(expectedStats.sourceWords ~= nil, stats.sourceWords ~= nil, text)
			found = found + (stats.sourceWords and 1 or 0)
		end
		Engine.SOURCE_ITEMS = was
		assert.is_true(found >= 3) -- the source pass did find things
	end)

	it("keeps eight fields at most per item of the index, the name's words first (#417)", function()
		provider("p", { entry(1, "Banco de Forjaz", { keywords = { "bank", "money box" }, category = nil, weight = 0.7 }) })
		local item = ns.Index.Items("p")[1]
		local fields = 0
		for _ in pairs(item) do
			fields = fields + 1
		end
		assert.is_true(fields <= 8)
		assert.are.same({ "banco", "de", "forjaz", "bank", "money", "box" }, item.words)
		assert.are.equal(3, item.nameCount)
		assert.are.equal(0.7, ns.Index.Weight(item))
		assert.are.equal("Banco de Forjaz", search("box")[1]) -- found by a keyword
	end)

	describe("searching only what is built (#490)", function()
		local function big(n)
			local list = {}
			for i = 1, n do
				list[i] = entry(i, "Lobo " .. i)
			end
			return list
		end

		it("leaves out a big part not built yet, builds it in steps and finds it then", function()
			ns.Index.READY_BUILD = 10
			provider("small", { entry("s", "Lobo pequeño") })
			provider("big", big(40))
			local heard = {}
			ns.Index.Listen(function(what, id) heard[#heard + 1] = what .. " " .. id end)
			local version = ns.Index.version
			local names, stats = search("lobo", { ready = true })
			assert.are.same({ "Lobo pequeño" }, names) -- the small part is built at once
			assert.is_true(stats.partial)
			while PendingTimers() > 0 do
				RunTimers()
			end
			assert.are.same({ "built big" }, heard)
			assert.is_true(ns.Index.version > version)
			names, stats = search("lobo", { ready = true, max = 100 })
			assert.are.equal(41, #names)
			assert.is_nil(stats.partial)
		end)

		it("builds everything at once without ready, as before", function()
			ns.Index.READY_BUILD = 10
			provider("big", big(40))
			local names, stats = search("lobo", { max = 100 })
			assert.are.equal(40, #names)
			assert.is_nil(stats.partial)
		end)

		it("keeps no list made without a part, for a search that builds it all", function()
			ns.Index.READY_BUILD = 10
			provider("big", big(40))
			search("lob", { ready = true }) -- left out, nothing kept to narrow from
			assert.are.equal(40, #search("lobo", { max = 100 }))
		end)
	end)

	describe("did you mean", function()
		local function suggest(text, opts)
			local _, stats = search(text, opts)
			return stats.didYouMean and stats.didYouMean.text
		end

		it("suggests a close word when nothing is found, even with the first letter wrong", function()
			provider("p", { entry(1, "Ventormenta"), entry(2, "Posada") })
			assert.are.same({}, (search("bentormenta")))
			assert.are.equal("ventormenta", suggest("bentormenta"))
			assert.are.equal("posada", suggest("posafa")) -- a changed letter, which typos don't take
			assert.are.equal("posada", suggest("pesafa")) -- two in a word of 5+ letters
		end)

		it("writes the word as the name has it, with its accents", function()
			provider("p", { entry(1, "Buzón de Forjaz") })
			local _, stats = search("bizon")
			assert.are.equal("buzón", stats.didYouMean.text)
			assert.are.same({ "buzón" }, stats.didYouMean.words)
		end)

		it("keeps the words that are right, and the @ words", function()
			provider("p", { entry(1, "Banco de Forjaz"), entry(2, "Banco de Ventormenta") }, { filter = "things" })
			assert.are.equal("@things Banco ventormenta", suggest("@things Banco bentormenta"))
		end)

		it("only suggests what would find something", function()
			provider("a", { entry(1, "Ventormenta") }, { filter = "aaa" })
			provider("b", { entry(1, "Forjaz") }, { filter = "bbb" })
			assert.is_nil(suggest("@bbb bentormenta")) -- the word is in another provider
			-- each word exists, but not together: the next closest one is tried
			provider("c", { entry(1, "Gran posada"), entry(2, "Posadas del puerto") })
			assert.are.equal("posadas puerto", suggest("posadqs puerto"))
		end)

		it("suggests the closest word first, then the one more things have", function()
			provider("p", { entry(1, "Banco"), entry(2, "Barco"), entry(3, "Barco de pesca") })
			assert.are.equal("barco", suggest("barcp"))
			assert.are.equal("barco", suggest("bauco")) -- banco and barco both one away: barco is in two
		end)

		it("says nothing when it can't help", function()
			provider("p", { entry(1, "Ventormenta") })
			assert.is_nil(suggest("zzzzzz")) -- nothing close
			assert.is_nil(suggest("vx")) -- too short
			assert.is_nil(suggest("12345"))
			local names, stats = search("ventormenta")
			assert.are.equal(1, #names)
			assert.is_nil(stats.didYouMean) -- something found: no suggestion
		end)

		it("gathers the words again when the index changes", function()
			local p = provider("p", { entry(1, "Ventormenta") })
			assert.is_nil(suggest("korjaz"))
			p:SetEntries({ entry(1, "Forjaz") })
			assert.are.equal("forjaz", suggest("korjaz"))
		end)
	end)
end)

describe("Search engine with the open map", function()
	local ns
	local MAPS = dofile("spec/fixtures/maps.lua")

	before_each(function()
		ResetWoW()
		StubGlobals({ C_Map = { GetMapInfo = function(id) return MAPS[id] end } })
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[1]
		for _, file in ipairs({ "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua",
			"Search/Query.lua", "Search/Index.lua", "Search/Engine.lua" }) do
			LoadAddonFile(file, ns)
		end
		ns.NEAR_MAPS = {} -- Forjaz and Dun Morogh as two zones apart here (#691: tested on its own)
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
	end)

	it("counts a result at many places as in the open map when any of them is", function()
		MapScoutAPI:RegisterProvider("p", { name = "P" }):SetEntries({
			{ id = "juice", name = "Zumo de melón", mapID = 1426, x = 0.1, y = 0.1,
				areas = { { mapID = 1426, points = { 0.1, 0.1 } }, { mapID = 1455, points = { 0.5, 0.5 } } } },
			{ id = "far", name = "Zumo de baya", mapID = 1426, x = 0.1, y = 0.1,
				areas = { { mapID = 1426, points = { 0.1, 0.1 } }, { mapID = 1453, points = { 0.5, 0.5 } } } },
		})
		local results, stats = ns.Engine.Search(ns.Query.Parse("zumo"), { zoneMapID = 1455 })
		assert.are.equal(1, stats.inZone)
		assert.are.equal("p:juice", results[1].item.key)
		assert.is_true(results[1].inZone)
		assert.is_nil(results[2].inZone)
	end)

	it("always keeps the results of the open map, first, even past the limit", function()
		local list = {}
		for i = 1, 5 do -- better matches, elsewhere
			list[#list + 1] = { id = "far" .. i, name = "Buzón", mapID = 1453, x = 0.5, y = 0.5 }
		end
		list[#list + 1] = { id = "near", name = "Buzón de la plaza", mapID = 1455, x = 0.5, y = 0.5 }
		list[#list + 1] = { id = "inside", name = "Buzón del museo", mapID = 9001, x = 0.5, y = 0.5 }
		MapScoutAPI:RegisterProvider("p", { name = "P" }):SetEntries(list)
		local results, stats = ns.Engine.Search(ns.Query.Parse("buzon"), { max = 3, zoneMapID = 1455 })
		assert.are.equal(3, #results)
		assert.are.equal(2, stats.inZone)
		assert.is_true(results[1].inZone and results[2].inZone)
		-- same score: the shorter name first
		assert.are.same({ "p:inside", "p:near" }, { results[1].item.key, results[2].item.key })
		assert.is_nil(results[3].inZone)
		-- without the open map, the better matches win
		local plain = ns.Engine.Search(ns.Query.Parse("buzon"), { max = 3 })
		assert.are.equal("Buzón", plain[1].item.entry.name)
		assert.are.equal(3, #plain)
	end)

	describe("nearest first", function()
		-- the player stands at world (0, 0) of continent 0; a map's x, y are
		-- world yards x * 1000, y * 1000. 1454 is on another continent.
		before_each(function()
			StubGlobals({
				UnitPosition = function() return 0, 0, 0, 0 end,
				CreateVector2D = function(x, y) return { x = x, y = y, GetXY = function(v) return v.x, v.y end } end,
			})
			_G.C_Map.GetWorldPosFromMapPos = function(mapID, pos)
				if mapID == 9001 then
					return nil -- a map the game can't place in the world (inside 1455)
				end
				return mapID == 1454 and 1 or 0, CreateVector2D(pos.x * 1000, pos.y * 1000)
			end
			_G.C_Map.GetBestMapForUnit = function() return 1455 end
			_G.C_Map.GetPlayerMapPosition = function() return CreateVector2D(0, 0) end
		end)

		local function keys(text, list, opts)
			MapScoutAPI:RegisterProvider("p", { name = "P", filter = "things" }):SetEntries(list)
			local results, stats = ns.Engine.Search(ns.Query.Parse(text), opts or { zoneMapID = 1455 })
			local out = {}
			for i, r in ipairs(results) do
				out[i] = r.item.entry.id
			end
			return out, results, stats
		end

		it("sorts the open map's results by distance alone, whatever their score (#447)", function()
			local out, results = keys("buzon", {
				{ id = "far", name = "Buzón", mapID = 1455, x = 0.5, y = 0.5 },
				{ id = "near", name = "Buzón del banco", mapID = 1455, x = 0.1, y = 0.1 },
				{ id = "mid", name = "Buzón de la plaza", mapID = 1455, x = 0.2, y = 0.2 },
			})
			-- "Buzón" is the exact name, yet the farthest: last
			assert.are.same({ "near", "mid", "far" }, out)
			assert.are.equal(math.sqrt(2) * 100, results[1].yards)
		end)

		it("puts the nearest before a heavier one (own class trainer, #447)", function()
			local out = keys("instructor", {
				{ id = "near", name = "Instructor", mapID = 1455, x = 0.1, y = 0.1 },
				{ id = "mine", name = "Instructor", mapID = 1455, x = 0.9, y = 0.9, weight = 1 },
			})
			assert.are.same({ "near", "mine" }, out)
		end)

		it("keeps favorites first, the nearest of them first (#447)", function()
			MapScoutDB.favorites["p:fav"] = true
			MapScoutDB.favorites["p:fav2"] = true
			local out = keys("buzon", {
				{ id = "near", name = "Buzón", mapID = 1455, x = 0.1, y = 0.1 },
				{ id = "fav", name = "Buzón", mapID = 1455, x = 0.9, y = 0.9 },
				{ id = "fav2", name = "Buzón", mapID = 1455, x = 0.5, y = 0.5 },
			})
			assert.are.same({ "fav2", "fav", "near" }, out)
		end)

		it("sorts results of @ words alone by distance too", function()
			local out = keys("@things", {
				{ id = "far", name = "A", mapID = 1455, x = 0.9, y = 0.9 },
				{ id = "near", name = "Bbbbbbb", mapID = 1455, x = 0.1, y = 0.1 },
			})
			assert.are.same({ "near", "far" }, out)
		end)

		it("never puts a typo match above a real one, however close", function()
			-- with this weight the typo would score above the real match
			local out, results = keys("posada", {
				{ id = "real", name = "Posada del Lago", mapID = 1455, x = 0.9, y = 0.9 },
				{ id = "typo", name = "Posdaa", mapID = 1455, x = 0.1, y = 0.1, weight = 10 },
			})
			assert.are.same({ "real", "typo" }, out)
			assert.is_true(results[2].fuzzy)
			assert.is_true(results[2].score > results[1].score)
		end)

		it("uses the nearest spot or area point", function()
			local out = keys("filon", {
				{ id = "one", name = "Filón", mapID = 1455, x = 0.05, y = 0.05 },
				{ id = "spots", name = "Filón", mapID = 1455, x = 0.9, y = 0.9,
					spots = { { mapID = 1455, points = { 0.9, 0.9, 0.01, 0.01 } } } },
				{ id = "areas", name = "Filón", mapID = 1455, x = 0.9, y = 0.9,
					areas = { { mapID = 1455, points = { 0.9, 0.9, 0.02, 0.02, 0.8, 0.8 } } } },
			})
			assert.are.same({ "spots", "areas", "one" }, out)
		end)

		it("puts the results without a distance after the rest, in today's order", function()
			local out, results = keys("buzon", {
				{ id = "far", name = "Buzón", mapID = 1455, x = 0.9, y = 0.9 },
				{ id = "map", name = "Buzón", mapID = 1455, x = 0.05, y = 0.05, isMap = true },
				{ id = "nowhere", name = "Buzón", mapID = 9001, x = 0.05, y = 0.05 },
				{ id = "near", name = "Buzón", mapID = 1455, x = 0.1, y = 0.1 },
			})
			assert.are.same({ "near", "far", "map", "nowhere" }, out)
			assert.is_nil(results[3].yards)
		end)

		it("keeps the order when the distance can't be known at all", function()
			StubGlobals({ UnitPosition = function() return nil end })
			_G.C_Map.GetBestMapForUnit = function() return nil end
			local out = keys("buzon", {
				{ id = "b", name = "Buzón", mapID = 1455, x = 0.9, y = 0.9 },
				{ id = "a", name = "Buzón", mapID = 1455, x = 0.1, y = 0.1 },
			})
			assert.are.same({ "a", "b" }, out) -- the key, as before
		end)

		it("keeps the nearest of a tie bigger than the list", function()
			local list = {}
			for i = 1, 5 do
				-- shorter names are farther: the plain cut would keep them
				list[i] = { id = "t" .. i, name = "Buzón" .. ("x"):rep(i), mapID = 1455, x = 0.1 * (6 - i), y = 0 }
			end
			local out = keys("buzon", list, { zoneMapID = 1455, max = 2 })
			assert.are.same({ "t5", "t4" }, out)
		end)

		it("never measures more than NEAREST_TIES tied results past the cut", function()
			local was = ns.Engine.NEAREST_TIES
			ns.Engine.NEAREST_TIES = 1
			local list = {}
			for i = 1, 5 do
				list[i] = { id = "t" .. i, name = "Buzón" .. ("x"):rep(i), mapID = 1455, x = 0.1 * (6 - i), y = 0 }
			end
			local out = keys("buzon", list, { zoneMapID = 1455, max = 2 })
			ns.Engine.NEAREST_TIES = was
			assert.are.same({ "t3", "t2" }, out)
		end)

		it("with @ words alone keeps the same results, measuring only the best max + NEAREST_TIES (#496)", function()
			local was = ns.Engine.NEAREST_TIES
			ns.Engine.NEAREST_TIES = 1
			MapScoutDB.favorites["p:t5"] = true
			local list = {}
			for i = 1, 6 do
				list[i] = { id = "t" .. i, name = "Cosa" .. ("x"):rep(i), mapID = 1455, x = 0.1 * (7 - i), y = 0 }
			end
			local out = keys("@things", list, { zoneMapID = 1455, max = 2 })
			ns.Engine.NEAREST_TIES = was
			-- the favorite first; then the nearest of the rest of the best 2 + 1 by
			-- score (t1 and t2, the shortest names): t2, as when every one was kept
			assert.are.same({ "t5", "t2" }, out)
		end)

		it("with one word keeps the same nearest results, keeping only the best of each kind (#502)", function()
			local was = ns.Engine.NEAREST_TIES
			ns.Engine.NEAREST_TIES = 3
			MapScoutDB.favorites["p:f1"] = true
			MapScoutDB.favorites["p:f2"] = true
			local list = {}
			local names = { "Posada", "Posadero", "Pozo", "Poste", "Posdaa", "Pasada", "Post" }
			for i = 1, 40 do
				list[i] = { id = (i <= 2 and "f" or "t") .. i, name = names[i % #names + 1] .. " " .. i,
					mapID = 1455, x = ((i * 37) % 100) / 100, y = ((i * 11) % 100) / 100 }
			end
			for _, text in ipairs({ "p", "pos", "posada", "posdaa" }) do
				ns.Engine.FULL_SCAN = true
				local expected = keys(text, list, { zoneMapID = 1455, max = 4 })
				ns.Engine.FULL_SCAN = nil
				MapScoutAPI:UnregisterProvider("p")
				local got = keys(text, list, { zoneMapID = 1455, max = 4 })
				MapScoutAPI:UnregisterProvider("p")
				assert.are.same(expected, got, text)
			end
			-- few real matches (so typos are looked for) and more heavier typos than
			-- are kept: they score above the real ones, which must not be pushed out
			local mixed = {}
			for i = 1, 3 do
				mixed[i] = { id = "r" .. i, name = "Posada " .. i, mapID = 1455, x = (i * 7 % 100) / 100, y = 0.5 }
			end
			for i = 1, 12 do
				mixed[#mixed + 1] = { id = "y" .. i, name = "Posdaa " .. i, mapID = 1455, x = (i * 13 % 100) / 100,
					y = 0.2, weight = 10 }
			end
			ns.Engine.FULL_SCAN = true
			local expected = keys("posada", mixed, { zoneMapID = 1455, max = 2 })
			ns.Engine.FULL_SCAN = nil
			MapScoutAPI:UnregisterProvider("p")
			local got = keys("posada", mixed, { zoneMapID = 1455, max = 2 })
			assert.are.same(expected, got)
			assert.matches("^r", got[1]) -- real matches first, as always
			ns.Engine.NEAREST_TIES = was
		end)

		it("cuts a typo match first when the list is full", function()
			local out = keys("posada", {
				{ id = "real", name = "Posada del Lago", mapID = 1455, x = 0.9, y = 0.9 },
				{ id = "typo", name = "Posdaa", mapID = 1455, x = 0.1, y = 0.1, weight = 10 },
			}, { zoneMapID = 1455, max = 1 })
			assert.are.same({ "real" }, out)
		end)

		it("leaves Elsewhere as it was", function()
			local out = keys("buzon", {
				{ id = "here", name = "Buzón", mapID = 1455, x = 0.5, y = 0.5 },
				{ id = "zfar", name = "Buzón", mapID = 1453, x = 0.9, y = 0.9 },
				{ id = "anear", name = "Buzón", mapID = 1453, x = 0.1, y = 0.1 },
				{ id = "long", name = "Buzón de Ventormenta", mapID = 1453, x = 0.0, y = 0.0 },
			})
			assert.are.same({ "here", "anear", "zfar", "long" }, out)
		end)
	end)
end)
