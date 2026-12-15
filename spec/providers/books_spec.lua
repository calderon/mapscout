-- Providers/Books.lua: books out in the world, from the static data pack
describe("Providers/Books.lua", function()
	local ns, frame, pack, bags, done
	local MAPS = dofile("spec/fixtures/maps.lua")

	before_each(function()
		ResetWoW()
		rawset(_G, "MapScoutDataForever", nil)
		bags, done = {}, {}
		pack = {
			names = { [409562] = { esES = "Libro de hechizos", enUS = "Spell Book" },
				[106319] = { esES = "Cofre maltrecho" } },
			maps = {
				[1426] = { book = { [409562] = { 4500, 7000 } }, treasure = { [106319] = { 1000, 1000 } } },
				[1453] = { book = { [409562] = { 2000, 3000 } } },
			},
		}
		StubGlobals({
			WOW_PROJECT_ID = 18,
			GetLocale = function() return "esES" end,
			C_Item = { GetItemCount = function(itemID) return bags[itemID] or 0 end },
			C_QuestLog = { IsQuestFlaggedCompleted = function(questID) return done[questID] == true end },
			C_Map = {
				GetMapInfo = function(id) return MAPS[id] end,
				GetMapChildrenInfo = function() return {} end,
			},
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
			C_AddOns = {
				LoadAddOn = function()
					rawset(_G, "MapScoutDataForever", { categories = { gathering = function() return pack end } })
					return true
				end,
				IsAddOnLoadOnDemand = function() return true end,
				GetAddOnMetadata = function() end,
			},
		})
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Locales/enUS.lua", "Locales/esES.lua", "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua",
			"Core/Packs.lua", "API/MapScoutAPI.lua", "API/Registry.lua", "Search/Query.lua", "Search/Index.lua",
			"Search/Engine.lua", "Providers/Books.lua", "Providers/Gathering.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
	end)

	after_each(function()
		rawset(_G, "MapScoutDataForever", nil)
	end)

	local function search(text)
		local found = {}
		for i, r in ipairs((ns.Engine.Search(ns.Query.Parse(text)))) do
			found[i] = r.item.entry
		end
		return found
	end

	it("gives one result per book, with its places on every map, and leaves chests out", function()
		local entries = ns.Registry.Get("books").entries
		assert.are.equal(1, #entries)
		local book = entries[1]
		assert.are.equal("Libro de hechizos", book.name)
		assert.are.equal("Dun Morogh, Ciudad de Ventormenta", book.subtitle)
		assert.is_nil(book.spots) -- a book never moves: not "may be at any of them"
		assert.are.equal(2, #book.points)
		assert.are.same({ 1426, 0.45, 0.7, "Dun Morogh" },
			{ book.points[1].mapID, book.points[1].x, book.points[1].y, book.points[1].subtitle })
	end)

	it("adds a place the player opened a book at to that book, when the pack knows it is one (#401)", function()
		ns.Gathering.SetOpened("learned", {
			{ object = 409562, map = 1455, x = 0.3, y = 0.4 }, -- the same book, somewhere new
			{ object = 106319, map = 1455, x = 0.5, y = 0.5 }, -- a chest: not a book
			{ object = 999, map = 1455, x = 0.5, y = 0.5 }, -- unknown to the pack: nothing
		})
		local entries = ns.Registry.Get("books").entries
		assert.are.equal(1, #entries) -- the same result, not one more
		local book = entries[1]
		assert.are.equal(3, #book.points)
		local maps = {}
		for i, point in ipairs(book.points) do
			maps[i] = point.mapID
		end
		table.sort(maps)
		assert.are.same({ 1426, 1453, 1455 }, maps)
		assert.are.same({ "mapscout", "learned" }, book.origin) -- the pack's and the player's (#412)
		assert.are.same({ 7000 }, { pack.maps[1426].book[409562][2] }) -- the pack itself unchanged
		assert.is_nil(pack.maps[1455])
		ns.Gathering.SetOpened("learned", nil)
		assert.are.equal(2, #ns.Registry.Get("books").entries[1].points)
		assert.are.equal("mapscout", ns.Registry.Get("books").entries[1].origin)
	end)

	it("adds an opened chest to its result on that map, or makes one on a map the pack hasn't it on", function()
		ns.Registry.SetEnabled("gathering", true)
		local function chests()
			local list = {}
			for _, entry in ipairs(ns.Registry.Get("gathering").entries) do
				if entry.category == "treasure" then
					local count = 0
					for _, spot in ipairs(entry.spots) do
						count = count + #AsPlace(spot).points / 2
					end
					list[#list + 1] = entry.mapID .. ":" .. count
				end
			end
			table.sort(list)
			return list
		end
		assert.are.same({ "1426:1" }, chests())
		ns.Gathering.SetOpened("learned", {
			{ object = 106319, map = 1426, x = 0.2, y = 0.2 },
			{ object = 106319, map = 1455, x = 0.5, y = 0.5 },
		})
		assert.are.same({ "1426:2", "1455:1" }, chests())
		local origins = {}
		for _, entry in ipairs(ns.Registry.Get("gathering").entries) do
			if entry.category == "treasure" then
				origins[entry.mapID] = entry.origin
			end
		end
		-- the pack's chest with one more the player opened; one only the player saw (#412)
		assert.are.same({ [1426] = { "mapscout", "learned" }, [1455] = "learned" }, origins)
		-- as each record says: sent or not
		ns.Gathering.SetOpened("learned", {
			{ object = 106319, map = 1426, x = 0.2, y = 0.2, origin = "pending" },
			{ object = 106319, map = 1455, x = 0.5, y = 0.5, origin = "pending" },
			{ object = 106319, map = 1455, x = 0.6, y = 0.5, origin = "learned" },
		})
		for _, entry in ipairs(ns.Registry.Get("gathering").entries) do
			if entry.category == "treasure" then
				origins[entry.mapID] = entry.origin
			end
		end
		assert.are.same({ [1426] = { "mapscout", "pending" }, [1455] = { "pending", "learned" } }, origins)
		-- a spot the pack already has, once a pack takes the player's record in: not twice (#545)
		ns.Gathering.SetOpened("learned", { { object = 106319, map = 1426, x = 0.1002, y = 0.0999 } })
		assert.are.same({ "1426:1" }, chests())
	end)

	it("makes a book found once a single point, with no list of places", function()
		pack.maps[1453] = nil
		ns.Registry.SetEnabled("books", false)
		ns.Registry.SetEnabled("books", true)
		local book = ns.Registry.Get("books").entries[1]
		assert.is_nil(book.points)
		assert.are.same({ 1426, 0.45, 0.7 }, { book.mapID, book.x, book.y })
	end)

	local function reload()
		ns.Registry.SetEnabled("books", false)
		ns.Registry.SetEnabled("books", true)
		return ns.Registry.Get("books").entries[1]
	end

	it("is named after what it gives, with the object's name in its subtitle and as a search word", function()
		pack.books = { [409562] = { items = { 209845 }, quests = { 79001 } } }
		pack.items = { [209845] = { esES = "Encantamientos y embelesamientos", enUS = "Bewitchments and Glamours" } }
		local book = reload()
		assert.are.equal("Encantamientos y embelesamientos", book.name)
		assert.are.equal("Libro de hechizos · Dun Morogh, Ciudad de Ventormenta", book.subtitle)
		for _, text in ipairs({ "libro de hechizos", "bewitchments", "encantamientos" }) do
			assert.are.equal(409562, search(text)[1].id, text)
		end
	end)

	it("says in its tooltip whether the player has its item or handed it in", function()
		pack.books = { [409562] = { items = { 209845 }, quests = { 79001 } } }
		local book = reload()
		local lines = {}
		local tooltip = { AddLine = function(_, text) lines[#lines + 1] = text end }
		ns.Books.AddStatus(tooltip, book)
		assert.are.same({}, lines) -- nothing known
		bags[209845] = 1
		ns.Books.AddStatus(tooltip, book)
		done[79001] = true
		ns.Books.AddStatus(tooltip, book)
		assert.are.same({ ns.L.BOOKS_HAVE, ns.L.BOOKS_DONE }, lines)
	end)

	it("says who to hand it in to, from QuestieDB, until it is handed in", function()
		pack.books = { [409562] = { items = { 209845 }, quests = { 79001 } } }
		ns.Lookups = { -- a connector knows who takes it back
			Has = function(name) return name == "questWho" end,
			Ask = function(name)
				return name == "questWho" and { givers = {}, enders = { { name = "Garion Wendell", kind = "npc", id = 7 } } }
					or nil
			end,
		}
		local book = reload()
		local lines = {}
		local tooltip = { AddLine = function(_, text) lines[#lines + 1] = text end }
		ns.Books.AddStatus(tooltip, book)
		assert.are.same({ ns.L.AVAILABLE_HAND_IN:format("Garion Wendell") }, lines)
		done[79001] = true
		lines = {}
		ns.Books.AddStatus(tooltip, book)
		assert.are.same({ ns.L.BOOKS_DONE }, lines) -- handed in: no need to say where
		ns.Lookups = nil
	end)

	it("adds another source's books where the pack has none, named after their quest", function()
		ns.Books.SetExtra("questiedb", {
			[409562] = { name = "Otro nombre", title = "No cuenta", quests = { 1 },
				places = { { mapID = 1426, points = { 0.1, 0.1 } } } }, -- the pack's: ours wins
			[300] = { name = "Libro viejo", title = "Las lecciones", quests = { 20 },
				places = { { mapID = 1453, points = { 0.3, 0.4 } } } },
		})
		local byID = {}
		for _, entry in ipairs(ns.Registry.Get("books").entries) do
			byID[entry.id] = entry
		end
		assert.are.equal("Libro de hechizos", byID[409562].name)
		assert.are.equal("Las lecciones", byID[300].name)
		assert.are.equal("Libro viejo · Ciudad de Ventormenta", byID[300].subtitle)
		assert.are.same({ 20 }, byID[300].bookQuests)
		assert.are.same({ "mapscout", "questiedb" }, { byID[409562].origin, byID[300].origin })
		ns.Books.SetExtra("questiedb", nil)
		assert.are.equal(1, #ns.Registry.Get("books").entries)
	end)

	it("is found by @libro, @book, its name in every language and its zones", function()
		for _, text in ipairs({ "@libro", "@libros", "@book", "hechizos", "spell book", "libro dun morogh" }) do
			local found = search(text)
			assert.are.equal(1, #found, text)
			assert.are.equal(409562, found[1].id, text)
		end
	end)
end)
