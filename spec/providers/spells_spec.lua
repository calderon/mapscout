-- Providers/Spells.lua: where to learn a spell or a recipe (#542)
describe("Providers/Spells.lua", function()
	local ns, frame, loads, locale, faction, known
	local MAPS = dofile("spec/fixtures/maps.lua")

	local SPELLS = {
		[3276] = "Venda de lino gruesa",
		[7929] = "Venda de seda pesada",
		[139] = "Renovar",
		[6074] = "Renovar",
		[1] = "Hechizo de la Alianza",
	}
	local ITEMS = { [2581] = "Venda de lino gruesa", [6451] = "Venda de seda gruesa", [16112] = "Manual: venda de seda pesada" }

	local PACK = {
		spells = {
			[3276] = { item = 2581, trainers = { { 5943, 0, 40, 100 } } },
			[7929] = { item = 6451, trainers = { { 5943, 0, 180, 5000 } }, vendors = { { 2805, 16112, 2000 } } },
			[139] = { trainers = { { 3706, 8, 0, 200 } } },
			[6074] = { trainers = { { 3706, 14, 0, 1000 } } },
			[1] = { trainers = { { 9001, 10, 0, 100 } } }, -- only the other faction teaches it
			[99999] = { trainers = { { 3706, 1, 0, 1 } } }, -- the client has no name for it
		},
		npcs = {
			[5943] = { 1411, 5414, 4198, "Horde", names = { esES = "Rawrk" },
				titles = { esES = "Instructor de primeros auxilios" } },
			[3706] = { 1411, 5424, 4287, "Horde", names = { esES = "Tai'jin" } },
			[2805] = { 1417, 4590, 4760, "", names = { esES = "Deneb" } },
			[9001] = { 1453, 5000, 5000, "Alliance", names = { esES = "Lejano" } },
		},
	}

	before_each(function()
		ResetWoW()
		rawset(_G, "MapScoutDataForever", nil)
		loads, locale, faction, known = 0, "esES", "Horde", {}
		StubGlobals({
			WOW_PROJECT_ID = 18,
			GetLocale = function() return locale end,
			UnitFactionGroup = function() return faction end,
			C_Spell = {
				GetSpellName = function(id) return SPELLS[id] end,
				GetSpellTexture = function() return 135966 end,
				GetSpellSubtext = function(id) return ({ [139] = "Rango 1", [6074] = "Rango 2" })[id] end,
			},
			C_Item = { GetItemNameByID = function(id) return ITEMS[id] end },
			IsPlayerSpell = function(id) return known[id] == true end,
			C_Map = {
				GetMapInfo = function(id)
					return MAPS[id] or { mapID = id, name = "?", mapType = 3, parentMapID = 1414 }
				end,
				GetMapChildrenInfo = function() return {} end,
			},
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
			C_AddOns = {
				LoadAddOn = function()
					loads = loads + 1
					rawset(_G, "MapScoutDataForever", { categories = { spells = function() return PACK end } })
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
			"Core/Packs.lua", "API/MapScoutAPI.lua", "API/Registry.lua", "Search/Query.lua", "Search/Index.lua",
			"Search/Engine.lua", "Providers/Items.lua", "Providers/Spells.lua" }) do
			LoadAddonFile(file, ns)
		end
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

	local function entries()
		settle()
		return ns.Registry.Get("spells").entries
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
			found[i] = r.item.entry.id
		end
		return found
	end

	it("gives one result per spell, named by the client, with its trainers and what they ask", function()
		start()
		assert.are.equal(1, loads)
		local bandage = entry(3276)
		assert.are.equal("Venda de lino gruesa", bandage.name)
		assert.are.equal("recipe", bandage.category)
		assert.are.equal(1, #bandage.sources)
		local rawrk = bandage.sources[1]
		assert.are.same({ "Rawrk", 1411, 0.5414, 0.4198, "trainer" }, { rawrk.name, rawrk.mapID, rawrk.x, rawrk.y, rawrk.kind })
		assert.matches("^Instructor de primeros auxilios · 1.* · habilidad 40$", rawrk.subtitle)
		assert.are.same({ 1411, 0.5414, 0.4198 }, { bandage.mapID, bandage.x, bandage.y })
		-- the ranks of a spell: one result, by the level they ask
		local renew = entry(139)
		assert.is_nil(entry(6074))
		assert.are.equal("ability", renew.category)
		assert.are.same({ 139, 6074 }, renew.spells)
		assert.are.equal(2, #renew.sources)
		assert.matches("^Rango 1 · .* · nivel 8$", renew.sources[1].subtitle)
		assert.matches("^Rango 2 · .* · nivel 14$", renew.sources[2].subtitle)
	end)

	it("shows a recipe's vendors with its trainers, and finds it by what it makes", function()
		start()
		local silk = entry(7929)
		assert.are.same({ "trainer", "vendor" }, { silk.sources[1].kind, silk.sources[2].kind })
		assert.are.equal("Deneb", silk.sources[2].name)
		assert.matches("^Manual: venda de seda pesada · ", silk.sources[2].subtitle)
		assert.are.same({ 7929 }, search("venda de seda gruesa")) -- the item it makes
	end)

	it("leaves out the other faction's trainers, and spells the client can't name", function()
		start()
		assert.is_nil(entry(1))
		assert.is_nil(entry(99999))
		assert.are.equal(3, #entries())
		local ids = {}
		for _, e in ipairs(ns.Spells.Entries(PACK, "esES", "Alliance")) do
			ids[#ids + 1] = e.id
		end
		table.sort(ids)
		assert.are.same({ 1, 7929 }, ids) -- Deneb is neutral: his recipe stays, alone
	end)

	it("says which ranks the player knows, and when they know them all", function()
		known[139] = true
		start()
		local renew = entry(139)
		assert.is_nil(ns.Subtitle(renew))
		assert.matches("^Ya lo sabes · Rango 1", renew.sources[1].subtitle)
		known[6074] = true
		assert.are.equal("Ya lo sabes", ns.Subtitle(renew))
	end)

	it("puts the ranks a player already meets (level 0, as Forever gives) first, by cost", function()
		local data = { npcs = PACK.npcs, spells = {
			[139] = { trainers = { { 3706, 0, 0, 900 } } },
			[6074] = { trainers = { { 3706, 20, 0, 2000 } } },
			[6075] = { trainers = { { 3706, 0, 0, 100 } } },
		} }
		SPELLS[6075] = "Renovar"
		start()
		local renew = ns.Spells.Entries(data, "esES", "Horde")[1]
		local order = {}
		for i, source in ipairs(renew.sources) do
			order[i] = source.spell
		end
		SPELLS[6075] = nil
		assert.are.same({ 6075, 139, 6074 }, order)
	end)

	it("is found by @hechizo, @receta and @habilidad", function()
		start()
		local recipes = search("@receta")
		table.sort(recipes)
		assert.are.same({ 3276, 7929 }, recipes)
		assert.are.same({ 139 }, search("@habilidad renovar"))
		assert.are.equal(3, #search("@hechizo"))
		assert.are.same({ 3276 }, search("@recipe lino"))
	end)

	it("lets the pack go when turned off", function()
		start()
		entries()
		ns.Registry.SetEnabled("spells", false)
		assert.is_false(ns.Packs.IsBuilt("spells"))
	end)
end)
