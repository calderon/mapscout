-- Providers/Trainers.lua: trainers from the static data pack
describe("Providers/Trainers.lua", function()
	local ns, frame, loads, locale, faction, class
	local MAPS = dofile("spec/fixtures/maps.lua")

	local PACK = {
		maps = {
			[1455] = {
				{ "class", "MAGE", 2692, 1095, "Alliance", "esES", 1 },
				{ "class", "WARRIOR", 6831, 8602, "Alliance", "esES", 2 },
				{ "profession", "blacksmithing", 5016, 4316, "Alliance", "esES", 3 },
				{ "weapon", "", 6176, 8923, "Alliance", "", 0, true }, -- walks a route
			},
			[1454] = {
				{ "class", "MAGE", 4000, 4000, "Horde", "esES", 4 },
				{ "riding", "", 5000, 5000, "Horde", "", 0 },
			},
		},
		names = { esES = { "Sala de los Misterios", "Sala de Armas", "La Gran Fundición", "Sala de los Magos" } },
	}

	before_each(function()
		ResetWoW()
		rawset(_G, "MapScoutDataForever", nil)
		loads, locale, faction, class = 0, "esES", "Alliance", "MAGE"
		StubGlobals({
			WOW_PROJECT_ID = 18,
			GetLocale = function() return locale end,
			UnitFactionGroup = function() return faction end,
			UnitClass = function() return "Mago", class end,
			C_Map = {
				GetMapInfo = function(id)
					return MAPS[id] or { mapID = id, name = "Orgrimmar", mapType = 3, parentMapID = 1414 }
				end,
				GetMapChildrenInfo = function() return {} end,
			},
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
			C_AddOns = {
				LoadAddOn = function()
					loads = loads + 1
					rawset(_G, "MapScoutDataForever", { categories = { trainers = function() return PACK end } })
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
			"Search/Engine.lua", "Providers/Trainers.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
	end

	after_each(function()
		rawset(_G, "MapScoutDataForever", nil)
		PACK.npcs = nil
	end)

	local function entries()
		return ns.Registry.Get("trainers").entries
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

	it("names a place of ours after the trainers who teach the same there (#392)", function()
		start()
		local mage = { id = "class:MAGE:1453:1", name = "Instructor de magos", subtitle = "Ventormenta", category = "class",
			mapID = 1453, x = 0.5, y = 0.5, keywords = {}, byService = true, trainerKind = "class", trainerWhat = "MAGE" }
		local out = ns.Trainers.Expand({ mage }, { {
			{ kind = "class", what = "MAGE", mapID = 1453, x = 0.505, y = 0.5, name = "Jennea" },
			{ kind = "class", what = "PRIEST", mapID = 1453, x = 0.5, y = 0.5, name = "Sacerdote" }, -- teaches another class
			{ kind = "profession", what = "alchemy", mapID = 1453, x = 0.5, y = 0.5, name = "Alquimista" },
		} }, 0.015)
		assert.are.equal(1, #out)
		assert.are.same({ "Jennea", "Instructor de magos · Ventormenta" }, { out[1].name, out[1].subtitle })
	end)

	it("names our places after the trainers our pack has, by what their title says they teach (#400)", function()
		PACK.npcs = {
			{ 1455, 2700, 1100, "esES", "Jennea Cannon", "Instructora de magos" }, -- by Sala de los Misterios
			{ 1455, 2690, 1090, "esES", "Maginor Dumas", "Mago maestro" }, -- by it too
			{ 1455, 2695, 1095, "esES", "Pescador", "Pescador" }, -- the title doesn't say what
			{ 1455, 5020, 4320, "enUS", "Grumnus", "Blacksmithing Trainer" }, -- recorded in another language
		}
		start()
		local names = {}
		for _, e in ipairs(entries()) do
			if e.mapID == 1455 and e.trainerWhat ~= "WARRIOR" and e.trainerKind ~= "weapon" then
				names[#names + 1] = e.name .. " | " .. tostring(e.subtitle)
			end
		end
		table.sort(names)
		assert.are.same({ "Instructor de herrería | La Gran Fundición",
			"Jennea Cannon | Instructor de magos · Sala de los Misterios",
			"Maginor Dumas | Instructor de magos · Sala de los Misterios" }, names)
		assert.are.same({ { kind = "class", what = "MAGE", mapID = 1455, x = 0.27, y = 0.11, name = "Jennea Cannon" } },
			ns.Trainers.Who({ npcs = { PACK.npcs[1], PACK.npcs[3] } }))
	end)

	it("adds the trainers our pack has with no place of ours near them, named after them (#400)", function()
		PACK.npcs = {
			{ 1453, 4960, 8590, "esES", "Jennea Cannon", "Instructor de magos", "Alliance" },
			{ 1453, 4914, 8759, "esES", "Maginor Dumas", "Mago maestro", "Alliance" },
			{ 1458, 4919, 1826, "esES", "Aelthalyste", "Instructor de sacerdotes", "Horde" }, -- the other faction's
			{ 1453, 5000, 5000, "esES", "Warg", "Pescador", "" }, -- the title doesn't say what
		}
		start()
		local names = {}
		for _, e in ipairs(entries()) do
			if e.mapID ~= 1455 and e.mapID ~= 1454 then
				names[#names + 1] = e.name .. " | " .. tostring(e.subtitle) .. " | " .. e.category
			end
		end
		table.sort(names)
		assert.are.same({ "Jennea Cannon | Instructor de magos · Ciudad de Ventormenta | class",
			"Maginor Dumas | Instructor de magos · Ciudad de Ventormenta | class" }, names)
	end)

	it("names each result after what it teaches, with the place the game gave it", function()
		start()
		assert.are.equal(1, loads)
		local mage = entry("class:MAGE:1455:1")
		assert.are.equal("Instructor de magos", mage.name)
		assert.are.equal("Sala de los Misterios", mage.subtitle)
		assert.are.equal(1455, mage.mapID)
		assert.are.equal(0.2692, mage.x)
		assert.are.equal("Instructor de herrería", entry("profession:blacksmithing:1455:3").name)
		local weapon = entry("weapon::1455:4")
		assert.are.equal("Instructor de armas", weapon.name)
		assert.are.equal("Forjaz", weapon.subtitle) -- no place name: its city
		assert.is_true(weapon.roams) -- an NPC who walks a route
		assert.is_nil(mage.roams)
	end)

	it("puts the player's class in its own toggle, and other classes in another", function()
		start()
		assert.are.equal("class", entry("class:MAGE:1455:1").category)
		assert.are.equal("otherclass", entry("class:WARRIOR:1455:2").category)
		local found = search("instructor")
		assert.are.equal("class:MAGE:1455:1", found[1].id) -- own class first
		ns.Registry.SetCategoryEnabled("trainers", "otherclass", false)
		for _, e in ipairs(search("instructor")) do
			assert.are_not.equal("otherclass", e.category)
		end
	end)

	it("leaves out what only the other faction can use", function()
		start()
		assert.are.equal(4, #entries())
		assert.is_nil(entry("class:MAGE:1454:1"))
		assert.is_nil(entry("riding::1454:2"))
	end)

	it("is found by trainer and class or profession words, in English and Spanish", function()
		start()
		for text, id in pairs({
			["instructor de magos"] = "class:MAGE:1455:1",
			["instructor mago"] = "class:MAGE:1455:1",
			["instructor maga"] = "class:MAGE:1455:1",
			["mage trainer"] = "class:MAGE:1455:1",
			["instructor de herreria"] = "profession:blacksmithing:1455:3",
			["blacksmithing trainer"] = "profession:blacksmithing:1455:3",
			["instructor de guerreros"] = "class:WARRIOR:1455:2",
			["la gran fundicion"] = "profession:blacksmithing:1455:3",
		}) do
			local found = search(text)
			assert.are.equal(id, found[1] and found[1].id, text)
		end
	end)

	it("is found in English by a player of another language, with English names", function()
		locale = "enUS"
		start()
		local mage = entry("class:MAGE:1455:1")
		assert.are.equal("Mage trainer", mage.name)
		assert.are.equal("Forjaz", mage.subtitle) -- the place was harvested in Spanish
		assert.are.equal("class:MAGE:1455:1", search("mage trainer")[1].id)
	end)

	it("has @ words for all trainers and for each toggle", function()
		start()
		assert.are.equal(4, #search("@instructor"))
		assert.are.equal(4, #search("@trainer"))
		local professions = search("@profesion")
		assert.are.equal(1, #professions)
		assert.are.equal("profession", professions[1].category)
		assert.are.equal(1, #search("@clase"))
		assert.are.equal(1, #search("@weapon"))
	end)

	it("finds tailoring trainers by the game's word, costura, too (#690)", function()
		table.insert(PACK.maps[1455], { "profession", "tailoring", 3000, 3000, "Alliance", "esES", 1 })
		local ok, err = pcall(function()
			start()
			for _, text in ipairs({ "@costura", "@sastreria", "instructor de costura" }) do
				local found = search(text)
				assert.are.equal("profession:tailoring:1455:5", found[1] and found[1].id, text)
			end
			assert.are.equal("profession", ns.Trainers.CategoryOf("Instructora de costura"))
		end)
		table.remove(PACK.maps[1455])
		assert(ok, err)
	end)

	it("knows on which maps the pack has trainers", function()
		start()
		local Trainers = ns.Trainers
		assert.is_true(Trainers.Covers(PACK, 1455))
		assert.is_true(Trainers.Covers(PACK, 1454)) -- either faction
		assert.is_false(Trainers.Covers(PACK, 1))
		assert.is_false(Trainers.Covers(nil, 1455))
	end)

	it("lets the pack go when turned off", function()
		start()
		ns.Registry.SetEnabled("trainers", false)
		assert.are.same({}, ns.Packs.Built())
		assert.are.equal(0, #entries())
	end)
end)
