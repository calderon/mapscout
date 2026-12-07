-- Providers/Books.lua: books out in the world, from the static data pack
describe("Providers/Books.lua", function()
	local ns, frame, pack
	local MAPS = dofile("spec/fixtures/maps.lua")

	before_each(function()
		ResetWoW()
		rawset(_G, "MapScoutDataForever", nil)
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
			"Search/Engine.lua", "Providers/Books.lua" }) do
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

	it("makes a book found once a single point, with no list of places", function()
		pack.maps[1453] = nil
		ns.Registry.SetEnabled("books", false)
		ns.Registry.SetEnabled("books", true)
		local book = ns.Registry.Get("books").entries[1]
		assert.is_nil(book.points)
		assert.are.same({ 1426, 0.45, 0.7 }, { book.mapID, book.x, book.y })
	end)

	it("is found by @libro, @book, its name in every language and its zones", function()
		for _, text in ipairs({ "@libro", "@libros", "@book", "hechizos", "spell book", "libro dun morogh" }) do
			local found = search(text)
			assert.are.equal(1, #found, text)
			assert.are.equal(409562, found[1].id, text)
		end
	end)
end)
