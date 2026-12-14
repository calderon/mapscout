-- Core/Util.lua: text normalization for searching
describe("Core/Util.lua", function()
	local ns, normalize

	before_each(function()
		ResetWoW()
		ns = LoadAddonFile("Core/Init.lua")
		LoadAddonFile("Core/Util.lua", ns)
		normalize = ns.Normalize
	end)

	-- What the search does with these forms: prefix of the entry
	local function startsWith(entry, query)
		local e, q = normalize(entry), normalize(query)
		return e:sub(1, #q) == q
	end

	describe("Normalize", function()
		it("matches the examples of the issue", function()
			assert.are.equal(normalize("forjaz"), normalize("Forjaz"))
			assert.is_true(startsWith("Ventormenta", "ventor"))
			assert.are.equal("gromgol", normalize("Grom'gol"))
		end)

		it("lowercases and removes accents in Spanish texts", function()
			assert.are.equal("canon de los ancestros", normalize("Cañón de los Ancestros"))
			assert.are.equal("arbol de ceniza", normalize("ÁRBOL DE CENIZA"))
			assert.are.equal("pinguino", normalize("Pingüino"))
			assert.are.equal("instructor de herreria", normalize("Instructor de herrería"))
			assert.are.equal("buzon", normalize("buzón"))
		end)

		it("covers other Latin letters", function()
			assert.are.equal("strasse", normalize("Straße"))
			assert.are.equal("francais", normalize("Français"))
			assert.are.equal("aeoe", normalize("Æœ"))
			assert.are.equal("oyo", normalize("ØÝö"))
		end)

		it("joins words split by any apostrophe", function()
			assert.are.equal("gromgol", normalize("Grom’gol"))
			assert.are.equal("kaelthas", normalize("Kael‘thas"))
			assert.are.equal("zulfarrak", normalize("Zul`Farrak"))
			assert.are.equal("uldaman", normalize("Uld´aman"))
		end)

		it("turns other signs into single spaces", function()
			assert.are.equal("cima del trueno", normalize("Cima-del  Trueno!"))
			assert.are.equal("puerto de menethil los humedales", normalize("Puerto de Menethil, Los Humedales"))
			assert.are.equal("la ruta de las tres", normalize("«La ruta» de las… tres"))
			assert.are.equal("hola que tal", normalize("¡Hola! ¿Qué tal?"))
			assert.are.equal("a b", normalize("a · b"))
			assert.are.equal("2 3", normalize("2 × 3")) -- × is a sign, not a letter
		end)

		it("removes the game's colour, texture, atlas and link codes", function()
			assert.are.equal("banco", normalize("|cffffd100Banco|r"))
			assert.are.equal("buzon", normalize("|TInterface\\Icons\\mail:14|t Buzón"))
			assert.are.equal("ubicacion en el mapa", normalize("|Hworldmap:1455:5000:5000|h[|A:Waypoint-MapPin-ChatIcon:13:13:0:0|a Ubicación en el mapa]|h"))
		end)

		it("keeps numbers and trims spaces", function()
			assert.are.equal("zona 51", normalize("  Zona   51  "))
			assert.are.equal("45 2 67 8", normalize("45.2, 67.8"))
		end)

		it("returns an empty text for nothing", function()
			assert.are.equal("", normalize(nil))
			assert.are.equal("", normalize(""))
			assert.are.equal("", normalize("  ¡!  "))
		end)

		it("gives the same result when normalizing twice", function()
			for _, text in ipairs({ "Cañón", "Grom'gol", "|cff00ff00Ventormenta|r", "Straße 12" }) do
				local once = normalize(text)
				assert.are.equal(once, normalize(once))
			end
		end)
	end)

	it("splits a normalized text into words", function()
		assert.are.same({ "instructor", "de", "herreria" }, ns.SplitWords(normalize("Instructor de herrería")))
		assert.are.same({}, ns.SplitWords(""))
	end)

	it("/ms debug normalize shows how a text is searched", function()
		SlashCmdList.MAPSCOUT("debug normalize Grom'gol, Tierras Inhóspitas")
		assert.matches('"Grom\'gol, Tierras Inhóspitas" is searched as "gromgol tierras inhospitas"', ChatLog[#ChatLog], 1, true)
	end)

	describe("PlacesOf", function()
		it("is every place of an item's sources, worked out when asked and kept until the next search", function()
			local wolf = { mapID = 2, points = { 0.2, 0.2, 0.3, 0.2, 0.3, 0.3 } }
			local coin = { mapID = 3, points = { 0.5, 0.5 } }
			local loads = 0
			local item = { loadSources = function()
				loads = loads + 1
				return {
					{ name = "Lobo", areas = { wolf } },
					{ name = "Vendedor", spot = coin },
					{ name = "Aldren", mapID = 4, x = 0.1, y = 0.2, icon = "coin" }, -- ours: its point
					{ name = "Bolsa" }, -- from the bags: no place
				}
			end }
			local places = ns.PlacesOf(item)
			assert.are.same({ wolf, coin, { mapID = 4, points = { 0.1, 0.2 }, icon = "coin" } }, places)
			assert.are.equal(places, ns.PlacesOf(item)) -- the same list until cleared
			assert.are.equal(1, loads)
			ns.ClearPlaces()
			assert.are_not.equal(places, ns.PlacesOf(item))
			assert.are.equal(2, loads)
			assert.is_nil(ns.PlacesOf({ sources = { { name = "Bolsa" } } }))
			local areas = { wolf }
			assert.are.equal(areas, ns.PlacesOf({ areas = areas })) -- not an item: as it is
		end)

		it("keeps what was worked out between searches while the index is the same, and not too much (#496)", function()
			local loads = 0
			local item = { id = 1, loadSources = function()
				loads = loads + 1
				return { { name = "Lobo", mapID = 1, x = 0.5, y = 0.5 } }
			end }
			ns.KeepPlaces(7)
			ns.SourcesOf(item)
			ns.KeepPlaces(7) -- the next search, nothing changed
			ns.SourcesOf(item)
			assert.are.equal(1, loads)
			ns.KeepPlaces(8) -- the index changed
			ns.SourcesOf(item)
			assert.are.equal(2, loads)
			ns.PLACES_KEPT = 0 -- too many kept: let go at the next search
			ns.KeepPlaces(8)
			ns.SourcesOf(item)
			assert.are.equal(3, loads)
		end)
	end)

	describe("origins (#412)", function()
		it("lists an entry's origins once each: ours, the player's, then the rest by name", function()
			assert.are.same({}, ns.Origins({}))
			assert.are.same({ "questiedb" }, ns.Origins({ origin = "questiedb" }))
			assert.are.same({ "mapscout", "learned", "gathermate2", "questiedb" },
				ns.Origins({ origin = { "questiedb", "learned", "gathermate2", "mapscout", "learned" } }))
		end)

		it("joins two origins: one string when they are the same, else a list", function()
			assert.is_nil(ns.JoinOrigins(nil, nil))
			assert.are.equal("mapscout", ns.JoinOrigins("mapscout", nil))
			assert.are.equal("mapscout", ns.JoinOrigins("mapscout", "mapscout"))
			assert.are.same({ "mapscout", "questiedb" }, ns.JoinOrigins("questiedb", "mapscout"))
			assert.are.same({ "mapscout", "learned", "questiedb" }, ns.JoinOrigins({ "mapscout", "questiedb" }, "learned"))
		end)

		it("gives an origin only to the entries without one", function()
			local mine, theirs = {}, { origin = "Other addon" }
			ns.WithOrigin({ mine, theirs }, "questiedb")
			assert.are.equal("questiedb", mine.origin)
			assert.are.equal("Other addon", theirs.origin)
		end)

		it("says the player's own records as part of MapScout's name", function()
			LoadAddonFile("Locales/enUS.lua", ns)
			assert.is_nil(ns.OriginText({}))
			assert.are.equal("MapScout, QuestieDB", ns.OriginText({ origin = { "questiedb", "mapscout" } }))
			assert.are.equal("MapScout (pending contribution)", ns.OriginText({ origin = "pending" }))
			assert.are.equal("MapScout (discovered by you)", ns.OriginText({ origin = "learned" }))
			assert.are.equal("MapScout (also discovered by you), GatherMate2",
				ns.OriginText({ origin = { "gathermate2", "learned", "mapscout" } }))
			assert.are.equal("MapScout (pending contribution, discovered by you)",
				ns.OriginText({ origin = { "learned", "pending" } }))
			assert.are.equal("Other addon", ns.OriginText({ origin = "Other addon" }))
		end)

		it("marks each entry of JoinSources with where it comes from", function()
			local bank = { id = "pack", category = "bank", mapID = 1, x = 0.5, y = 0.5 }
			local inn = { id = "q-inn", category = "inn", mapID = 1, x = 0.2, y = 0.2 }
			local stable = { id = "l-stable", category = "stable", mapID = 1, x = 0.4, y = 0.4 }
			ns.JoinSources({ bank }, { questiedb = { inn }, learned = { stable } }, 0.01)
			assert.are.equal("mapscout", bank.origin)
			assert.are.equal("questiedb", inn.origin)
			assert.are.equal("learned", stable.origin)
		end)
	end)

	describe("JoinSources", function()
		it("keeps its own, then the player's records, then the rest, without the same thing twice", function()
			local bank = { id = "pack", category = "bank", mapID = 1, x = 0.5, y = 0.5 }
			local list = ns.JoinSources({ bank }, {
				questiedb = {
					{ id = "q-bank", category = "bank", mapID = 1, x = 0.505, y = 0.5 }, -- the pack's bank
					{ id = "q-inn", category = "inn", mapID = 1, x = 0.2, y = 0.2 }, -- the player's inn
					{ id = "q-inn-far", category = "inn", mapID = 1, x = 0.8, y = 0.8 },
				},
				learned = {
					{ id = "l-inn", category = "inn", mapID = 1, x = 0.2, y = 0.201 },
					{ id = "l-inn2", category = "inn", mapID = 1, x = 0.2, y = 0.205 }, -- the same inn again
					{ id = "l-inn3", category = "inn", mapID = 1, x = 0.4, y = 0.4 }, -- another inn
				},
			}, 0.01)
			local ids = {}
			for i, entry in ipairs(list) do
				ids[i] = entry.id
			end
			assert.are.same({ "pack", "l-inn", "l-inn3", "q-inn-far" }, ids)
		end)
	end)

	describe("ExpandByNPC (#510)", function()
		-- 1.x's way: every NPC of every list against every entry
		local function reference(entries, lists, near, same)
			local limit, out = near * near, {}
			for _, entry in ipairs(entries) do
				local named, seen = {}, {}
				if entry.byService then
					for _, list in ipairs(lists) do
						for _, npc in ipairs(list) do
							if npc.mapID == entry.mapID and npc.name and not seen[npc.name] and same(entry, npc) then
								local dx, dy = npc.x - entry.x, npc.y - entry.y
								if dx * dx + dy * dy <= limit then
									seen[npc.name] = true
									named[#named + 1] = npc.name
								end
							end
						end
					end
				end
				if #named == 0 then
					out[#out + 1] = entry
				else
					table.sort(named)
					for _, name in ipairs(named) do
						local copy = {}
						for key, value in pairs(entry) do
							copy[key] = value
						end
						copy.id = tostring(entry.id) .. ":" .. name
						copy.name = name
						copy.subtitle = entry.subtitle and (entry.name .. " · " .. entry.subtitle) or entry.name
						copy.byService = nil
						local keywords = {}
						for i, word in ipairs(entry.keywords or {}) do
							keywords[i] = word
						end
						keywords[#keywords + 1] = entry.name:lower()
						copy.keywords = keywords
						out[#out + 1] = copy
					end
				end
			end
			return out
		end

		it("names the same entries after the same NPCs as comparing every NPC", function()
			local state = 13
			local function random(n) -- the same numbers on every run
				state = (state * 1103515245 + 12345) % 2147483648
				return state % n + 1
			end
			local kinds = { "bank", "inn", "mail" }
			local entries = {}
			for i = 1, 120 do
				entries[i] = { id = i, name = "Servicio " .. i, category = kinds[random(3)], byService = random(4) > 1,
					mapID = 1450 + random(4), x = random(100) / 100, y = random(100) / 100,
					subtitle = random(2) == 1 and "Forjaz" or nil, keywords = { "k" .. i } }
			end
			local lists = {}
			for l = 1, 3 do
				local list = {}
				for i = 1, 200 do
					list[i] = { name = "PNJ " .. random(150), category = kinds[random(3)], mapID = random(10) == 1 and nil
						or 1450 + random(4), x = random(100) / 100, y = random(100) / 100 }
				end
				lists[l] = list
			end
			local function same(entry, npc)
				return npc.category == entry.category
			end
			assert.are.same(reference(entries, lists, 0.05, same), ns.ExpandByNPC(entries, lists, 0.05, same))
		end)
	end)

	describe("DropNear (#492)", function()
		-- 1.x's way: every entry against every one kept
		local function reference(list, near, keep)
			local limit, out = (near or 0) * (near or 0), {}
			for i, entry in ipairs(list) do
				local taken = false
				if i > (keep or 0) then
					for _, other in ipairs(out) do
						if other.mapID == entry.mapID and other.category == entry.category and other.name == entry.name
							and other.x and entry.x then
							local dx, dy = other.x - entry.x, other.y - entry.y
							if dx * dx + dy * dy <= limit then
								taken = true
								break
							end
						end
					end
				end
				if not taken then
					out[#out + 1] = entry
				end
			end
			return out
		end

		it("drops the same entries as comparing with every one kept", function()
			local state = 11
			local function random(n) -- the same numbers on every run
				state = (state * 1103515245 + 12345) % 2147483648
				return state % n
			end
			for _, near in ipairs({ 0, 0.01, 0.05 }) do
				local list = {}
				for i = 1, 400 do
					list[i] = { id = i, mapID = 1453 + random(3), category = ({ "bank", "inn", nil })[random(3) + 1],
						name = "Name " .. random(6), x = random(1000) / 1000, y = random(1000) / 1000 }
					if random(10) == 0 then
						list[i].x, list[i].y = nil, nil -- no place: never dropped nor dropping
					end
				end
				assert.are.same(reference(list, near, 30), ns.DropNear(list, near, 30))
				assert.are.same(reference(list, near), ns.DropNear(list, near))
			end
		end)
	end)

	describe("frame budget", function()
		local now
		before_each(function()
			now = 10
			_G.GetTime = function() return now end
		end)
		after_each(function()
			_G.GetTime = nil
		end)

		it("is shared by every step of the same frame and starts again next frame", function()
			assert.are.equal(ns.FRAME_BUDGET_MS, ns.FrameBudget())
			ns.SpendFrameBudget(3)
			assert.are.equal(ns.FRAME_BUDGET_MS - 3, ns.FrameBudget())
			ns.SpendFrameBudget(ns.FRAME_BUDGET_MS)
			assert.is_true(ns.FrameBudget() <= 0)
			now = 10.016
			assert.are.equal(ns.FRAME_BUDGET_MS, ns.FrameBudget())
		end)
	end)

	describe("areas as strings (#418)", function()
		it("keeps the map and every point within 1/65535, read back as from a table", function()
			local points = { 0, 1, 0.123456, 0.987654, 0.5, 0.25 }
			local area = ns.Area(1453, points)
			assert.are.equal("string", type(area))
			assert.are.equal(2 + 4 * 3, #area)
			assert.are.equal(1453, ns.AreaMap(area))
			assert.are.equal(3, ns.AreaSize(area))
			local back = ns.AreaPoints(area)
			for i, value in ipairs(points) do
				assert.is_true(math.abs(back[i] - value) <= 0.5 / 65535)
			end
			local x, y = ns.AreaPoint(area, 2)
			assert.are.equal(back[3], x)
			assert.are.equal(back[4], y)
			assert.is_nil(ns.AreaPoint(area, 4))
			assert.is_nil(ns.AreaIcon(area))
		end)

		it("reads a table place the same way", function()
			local area = { mapID = 1429, points = { 0.1, 0.2, 0.3, 0.4 }, icon = "coin" }
			assert.are.equal(1429, ns.AreaMap(area))
			assert.are.equal(2, ns.AreaSize(area))
			assert.are.equal(area.points, ns.AreaPoints(area))
			assert.are.same({ 0.3, 0.4 }, { ns.AreaPoint(area, 2) })
			assert.are.equal("coin", ns.AreaIcon(area))
		end)

		it("makes long areas, and clamps points off the map", function()
			local points = {}
			for i = 1, 5000 do
				points[i] = (i % 100) / 100
			end
			points[1], points[2] = -0.5, 1.5
			local area = ns.Area(9999, points)
			assert.are.equal(2500, ns.AreaSize(area))
			assert.are.equal(9999, ns.AreaMap(area))
			assert.are.same({ 0, 1 }, { ns.AreaPoint(area, 1) })
		end)
	end)

	describe("NearestSpot (#496)", function()
		it("finds the same spot and yards as measuring every point with Yards", function()
			-- maps on two continents, each with its own corner and size in the world
			local WORLD = { [1] = { 0, 1000, 2000, 0, 0, 1500 }, [2] = { 0, 3000, 2500, 800, 0, 900 },
				[3] = { 1, 0, 0, 1000, 0, 1000 } }
			StubGlobals({
				CreateVector2D = function(x, y) return { x = x, y = y } end,
				C_Map = { GetWorldPosFromMapPos = function(mapID, pos)
					local w = WORLD[mapID]
					if not w then return nil end
					local wx, wy = w[2] + pos.x * w[4] + pos.y * w[6], w[3] + pos.x * w[5] + pos.y * w[6] * 0
					return w[1], { GetXY = function() return wx, wy + pos.y * w[6] end }
				end },
			})
			local function reference(spots, mapID, x, y)
				local bestMap, bestX, bestY, best
				for _, list in ipairs(spots) do
					local points = list.points
					for i = 1, #points - 1, 2 do
						local yards = ns.Yards(mapID, x, y, list.mapID, points[i], points[i + 1])
						if yards and (not best or yards < best) then
							bestMap, bestX, bestY, best = list.mapID, points[i], points[i + 1], yards
						end
					end
				end
				return bestMap, bestX, bestY, best
			end
			local state = 3
			local function random() -- the same numbers on every run
				state = (state * 1103515245 + 12345) % 2147483648
				return state / 2147483648
			end
			for _ = 1, 20 do
				local spots = {}
				for s = 1, 4 do
					local points = {}
					for i = 1, 10 do
						points[i] = random()
					end
					spots[s] = { mapID = ({ 1, 2, 3, 9 })[s], points = points }
				end
				local x, y = random(), random()
				local m1, x1, y1, d1 = ns.NearestSpot(spots, 1, x, y)
				local m2, x2, y2, d2 = reference(spots, 1, x, y)
				assert.are.equal(m2, m1)
				assert.are.equal(x2, x1)
				assert.are.equal(y2, y1)
				assert.is_true(math.abs(d1 - d2) < 1e-6)
			end
			assert.is_nil(ns.NearestSpot({ { mapID = 3, points = { 0.5, 0.5 } } }, 1, 0.5, 0.5)) -- another continent
		end)

		it("keeps a result's yards while the point is the same (#502)", function()
			StubGlobals({
				CreateVector2D = function(x, y) return { x = x, y = y } end,
				C_Map = { GetWorldPosFromMapPos = function(_, pos)
					return 1, { GetXY = function() return pos.x * 1000, pos.y * 1000 end }
				end },
			})
			local entry = { name = "Lobo", areas = { { mapID = 1, points = { 0.5, 0.5 } } } }
			local first = ns.EntryDistance(entry, 1, 0.1, 0.1)
			entry.areas[1].points = { 0.9, 0.9 } -- (a frozen entry never changes: this shows the yards are kept)
			assert.are.equal(first, ns.EntryDistance(entry, 1, 0.1, 0.1))
			assert.are_not.equal(first, ns.EntryDistance(entry, 1, 0.2, 0.2)) -- moved: measured again
		end)

		it("measures an item through its sources, shared by many items, as through all its places", function()
			StubGlobals({
				CreateVector2D = function(x, y) return { x = x, y = y } end,
				C_Map = { GetWorldPosFromMapPos = function(_, pos)
					return 1, { GetXY = function() return pos.x * 1000, pos.y * 1000 end }
				end },
			})
			local wolf = { name = "Lobo", areas = { { mapID = 1, points = { 0.2, 0.2, 0.25, 0.2, 0.2, 0.25 } } } }
			local boar = { name = "Jabalí", areas = { { mapID = 1, points = { 0.8, 0.8 } } } }
			local vendor = { name = "Vendedor", mapID = 1, x = 0.5, y = 0.1 }
			local meat = { id = 1, sources = { wolf, boar } }
			local hide = { id = 2, sources = { boar, vendor }, areas = { { mapID = 1, points = { 0.6, 0.6 } } } }
			for _, at in ipairs({ { 0.21, 0.22 }, { 0.7, 0.75 }, { 0.5, 0.12 } }) do
				for _, item in ipairs({ meat, hide }) do
					ns.ClearPlaces()
					local _, _, _, expected = ns.NearestSpot(ns.PlacesOf(item), 1, at[1], at[2])
					assert.is_true(math.abs(ns.EntryDistance(item, 1, at[1], at[2]) - expected) < 1e-6)
				end
			end
		end)
	end)

	describe("work in steps (#488)", function()
		local function count(n, out)
			return function()
				for i = 1, n do
					out[#out + 1] = i
					ns.StepPause()
				end
			end
		end

		it("runs at once when it fits in the frame, and StepPause does nothing outside it", function()
			ns.StepPause() -- outside a job: nothing
			local out = {}
			local job = ns.RunInSteps(count(10, out))
			assert.is_true(job.done)
			assert.are.equal(10, #out)
			assert.are.equal(0, PendingTimers())
		end)

		it("lets the frame go when the budget is spent, and goes on in the next ones", function()
			local clock = 0
			StubGlobals({ debugprofilestop = function()
				clock = clock + 1 -- every look at the clock: 1 ms
				return clock
			end })
			local out = {}
			local job = ns.RunInSteps(count(20, out))
			assert.is_nil(job.done)
			assert.is_true(#out < 20)
			local frames = 0
			while PendingTimers() > 0 do
				RunTimers()
				frames = frames + 1
			end
			assert.is_true(job.done)
			assert.is_true(frames > 1)
			assert.are.equal(20, #out)
		end)

		it("stops when told, and reports an error once", function()
			ns.FRAME_BUDGET_MS = 1e-9
			local out = {}
			local job = ns.RunInSteps(count(20, out))
			ns.StopSteps(job)
			while PendingTimers() > 0 do
				RunTimers()
			end
			assert.is_true(#out < 20)
			ns.FRAME_BUDGET_MS = 4
			ns.RunInSteps(function() error("boom") end)
			assert.are.equal(1, #ReportedErrors)
			assert.matches("boom", ReportedErrors[1])
		end)
	end)

	describe("quest difficulty", function()
		it("says how hard a quest is for the player, as the quest log", function()
			local function at(questLevel, required) return ns.QuestDifficulty(questLevel, required, 10, 6) end
			assert.are.equal("impossible", at(15))
			assert.are.equal("verydifficult", at(13))
			assert.are.equal("difficult", at(12))
			assert.are.equal("difficult", at(8))
			assert.are.equal("standard", at(7))
			assert.are.equal("standard", at(4))
			assert.are.equal("trivial", at(3))
			assert.are.equal("impossible", at(10, 11)) -- not takeable yet
		end)

		it("uses the game's colors when it has them", function()
			assert.are.equal(ns.QUEST_DIFFICULTY_COLORS.trivial, ns.QuestDifficultyColor("trivial"))
			StubGlobals({ QuestDifficultyColors = { standard = { r = 0, g = 1, b = 0 } } })
			assert.are.same({ r = 0, g = 1, b = 0 }, ns.QuestDifficultyColor("standard"))
			assert.are.equal(ns.QUEST_DIFFICULTY_COLORS.trivial, ns.QuestDifficultyColor("trivial"))
		end)
	end)
end)
