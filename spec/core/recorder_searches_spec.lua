-- Core/RecorderSearches.lua (#679): searches that found nothing
describe("Core/RecorderSearches.lua", function()
	local ns, Recorder, Searches, heard, pack, bar

	local function load()
		ns = LoadAddonFile("Core/Init.lua")
		for _, file in ipairs({ "Core/Util.lua", "Core/Recorder.lua", "Core/RecorderSearches.lua" }) do
			LoadAddonFile(file, ns)
		end
		Recorder = ns.Recorder
		Searches = Recorder.Searches
		local listeners = {}
		bar = { last = nil, listeners = listeners }
		function bar.Listen(fn)
			listeners[#listeners + 1] = fn
		end
		ns.SearchBar = bar
		ns.Packs = { Get = function(name) return name == "words" and pack or nil end }
	end

	-- The pack's list of these words
	local function known(list)
		local hashes = {}
		for i, word in ipairs(list) do
			hashes[i] = Searches.Hash(word)
		end
		table.sort(hashes)
		return { hashes = table.concat(hashes) }
	end

	local function start()
		Recorder.Start("test", function(kind, record)
			heard[#heard + 1] = { kind = kind, record = record }
		end)
	end

	-- What the bar does on a search: keeps it as the last and tells its listeners
	local function search(text, results, stats)
		local words = {}
		for word in ns.Normalize(text):gmatch("%S+") do
			words[#words + 1] = word
		end
		local query = { raw = text, words = words, filters = {} }
		results, stats = results or {}, stats or {}
		bar.last = { text = text, query = query, results = results, stats = stats }
		for _, fn in ipairs(bar.listeners) do
			fn(results, query, stats)
		end
		return query
	end

	before_each(function()
		ResetWoW()
		heard = {}
		StubGlobals({
			GetLocale = function() return "esES" end,
			GetTime = function() return 1000 end,
			UnitIsGhost = function() return false end,
			InCombatLockdown = function() return false end,
			IsInInstance = function() return false end,
			C_Map = {
				GetBestMapForUnit = function() return 1429 end,
				GetPlayerMapPosition = function()
					return { GetXY = function() return 0.5, 0.5 end }
				end,
			},
		})
		load()
		pack = known({ "pano", "de", "lino", "rojo", "gromgol" })
	end)

	describe("the word list (pure)", function()
		it("hashes a word as the generator does (dev/tools/datagen/words.py)", function()
			assert.are.equal("0e9474ce", Searches.Hash("lino"))
			assert.are.equal("0f1b92f2", Searches.Hash("pano"))
			assert.are.equal("5ff7ead3", Searches.Hash("gromgol"))
			assert.are.equal("10792d10", Searches.Hash("zzzz"))
		end)

		it("normalizes the game's names as the generator does", function()
			assert.are.equal("gromgol", ns.Normalize("Grom'gol"))
			assert.are.equal("pano de lino", ns.Normalize("Paño de lino"))
			assert.are.equal("hola que", ns.Normalize("«Hola» ¿qué?"))
			assert.are.equal("oeuvre x", ns.Normalize("Œuvre–x"))
			assert.are.equal("tioverde", ns.Normalize("Tío|cff00ff00Verde|r"))
		end)

		it("knows the words of the game's names in the pack's list, not a player's name", function()
			local data = { categories = {} }
			LoadAddonFile("MapScout_Data_Forever/Words.lua", data)
			local words = data.categories.words()
			assert.are.equal(words.count * Searches.HASH_SIZE, #words.hashes)
			for _, name in ipairs({ "Paño de lino", "Linen Cloth", "Ventormenta", "Bosque de Elwynn" }) do
				for word in ns.Normalize(name):gmatch("%S+") do
					assert.is_true(Searches.Known(words.hashes, word), word)
				end
			end
			assert.is_false(Searches.Known(words.hashes, "iggy"))
			assert.is_false(Searches.Known(words.hashes, "asdfgh"))
		end)

		it("finds a word in the sorted hashes, and nothing else", function()
			for _, word in ipairs({ "pano", "de", "lino", "rojo", "gromgol" }) do
				assert.is_true(Searches.Known(pack.hashes, word), word)
			end
			assert.is_false(Searches.Known(pack.hashes, "iggy"))
			assert.is_false(Searches.Known(pack.hashes, ""))
			assert.is_false(Searches.Known("", "lino"))
			assert.is_false(Searches.Known(nil, "lino"))
		end)
	end)

	describe("what is told (pure)", function()
		local function yes()
			return true
		end

		it("tells the words of a search that found nothing", function()
			local query = { words = { "pano", "rojo" } }
			assert.are.equal("pano rojo", Searches.Describe(query, {}, {}, yes))
		end)

		it("not a search with results, still waiting, half built, a refresh, of a kind off, with coordinates or without words", function()
			local query = { words = { "lino" } }
			assert.is_nil(Searches.Describe(query, { {} }, {}, yes))
			assert.is_nil(Searches.Describe(query, {}, { waiting = true }, yes))
			assert.is_nil(Searches.Describe(query, {}, { partial = true }, yes))
			assert.is_nil(Searches.Describe(query, {}, { quiet = true }, yes))
			assert.is_nil(Searches.Describe(query, {}, { disabledByText = { "items" } }, yes))
			assert.is_nil(Searches.Describe({ words = { "lino" }, coords = { x = 0.4, y = 0.5 } }, {}, {}, yes))
			assert.is_nil(Searches.Describe({ words = {}, filters = { {} } }, {}, {}, yes)) -- "@creature" alone
		end)

		it("not when a word is not one of the game's names (a name, a typo)", function()
			local inList = function(word) return Searches.Known(pack.hashes, word) end
			assert.are.equal("lino rojo", Searches.Describe({ words = { "lino", "rojo" } }, {}, {}, inList))
			assert.is_nil(Searches.Describe({ words = { "lino", "iggy" } }, {}, {}, inList))
			assert.is_nil(Searches.Describe({ words = { "lnio" } }, {}, {}, inList))
		end)
	end)

	describe("in the game", function()
		it("tells a search that stayed in the box, with the language and the player's map, once", function()
			start()
			search("Paño rojo")
			assert.are.same({}, heard) -- not before it settles
			RunTimers()
			assert.are.equal(1, #heard)
			assert.are.equal("nothing", heard[1].kind)
			local r = heard[1].record
			assert.are.same({ "pano rojo", "esES", 1429 }, { r.words, r.locale, r.map })
			search("paño  rojo") -- the same words again
			RunTimers()
			assert.are.equal(1, #heard)
		end)

		it("only the last of what is typed, and nothing once it gave results", function()
			start()
			search("pano")
			search("pano ro")
			search("pano rojo")
			RunTimers()
			assert.are.equal(1, #heard)
			assert.are.equal("pano rojo", heard[1].record.words)
			search("lino")
			search("lino de", { { name = "Paño de lino" } })
			RunTimers()
			assert.are.equal(1, #heard)
		end)

		it("a refresh nobody typed doesn't cancel the search waiting", function()
			start()
			search("lino rojo")
			for _, fn in ipairs(bar.listeners) do
				fn({}, bar.last.query, { quiet = true })
			end
			RunTimers()
			assert.are.equal(1, #heard)
		end)

		it("never a word outside the game's names, nor while the recorder is off", function()
			start()
			search("lino iggy")
			RunTimers()
			assert.are.same({}, heard)
			Recorder.Stop("test")
			search("lino rojo")
			RunTimers()
			assert.are.same({}, heard)
		end)

		it("nothing without the pack's list", function()
			pack = nil
			start()
			search("lino rojo")
			RunTimers()
			assert.are.same({}, heard)
		end)
	end)
end)
