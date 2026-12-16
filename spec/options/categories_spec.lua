-- Options/Categories.lua: turning providers and categories on and off
describe("Options/Categories.lua", function()
	local ns, frame

	before_each(function()
		ResetWoW()
		StubGlobals({
			Settings = {
				RegisterCanvasLayoutCategory = function() return { ID = 1 } end,
				RegisterAddOnCategory = function() end,
				OpenToCategory = function() end,
			},
		})
		local map = CreateFrame("Frame", "WorldMapFrame")
		map.ScrollContainer = CreateFrame("Frame", nil, map)
		function map:GetMapID() return 1455 end
		StubGlobals({ WorldMapFrame = map })
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua",
			"Search/Query.lua", "Search/Suggest.lua", "Search/Index.lua", "Search/Engine.lua", "UI/Map.lua", "Options/Panel.lua",
			"Options/Categories.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		MapScoutAPI:RegisterProvider("services", {
			name = "Servicios",
			description = "Bancos y posadas",
			categories = { { id = "bank", name = "Banco" }, { id = "inn", name = "Posada" } },
		}):SetEntries({
			{ id = 1, name = "Banco de Forjaz", category = "bank", mapID = 1455, x = 0.5, y = 0.5 },
			{ id = 2, name = "Posada de Forjaz", category = "inn", mapID = 1455, x = 0.5, y = 0.5 },
		})
		MapScoutAPI:RegisterProvider("flights", { name = "Vuelos" })
		ns.Options.frame:Show() -- builds the page
	end)

	local function rowsShown()
		local list = {}
		for _, f in ipairs(FakeFrames) do
			local line = rawget(f, "line")
			if f.type == "CheckButton" and line then
				local name = line.category and line.category.name or line.setting and line.setting.name or line.record.spec.name
				list[#list + 1] = { name, f:GetChecked(), f:IsEnabled(), f }
			end
		end
		table.sort(list, function(a, b) return a[4].index < b[4].index end)
		return list
	end

	local function row(name)
		for _, r in ipairs(rowsShown()) do
			if r[1] == name then
				return r[4]
			end
		end
	end

	local function L_ALSO(words)
		return ns.L.OPTIONS_WORDS_ALSO:format(words)
	end

	local function found(text)
		return #(ns.Engine.Search(ns.Query.Parse(text)))
	end

	it("lists each provider with its categories under it", function()
		local names = {}
		for i, r in ipairs(rowsShown()) do
			names[i] = r[1]
		end
		assert.are.same({ "Servicios", "Banco", "Posada", "Vuelos" }, names)
		assert.are.equal("Bancos y posadas", row("Servicios").tooltip)
	end)

	it("says why a provider was turned off for errors, in its row's tooltip (#51)", function()
		MapScoutAPI:RegisterProvider("bad", { name = "Malo", description = "De otro addon", OnDisable = function() error("boom") end })
		local record = ns.Registry.Get("bad")
		for _ = 1, 3 do
			ns.Registry.Call(record, "OnDisable")
		end
		ns.Options.frame:Hide()
		ns.Options.frame:Show()
		local bad = row("Malo")
		assert.is_false(bad:IsEnabled())
		assert.matches("De otro addon", bad.tooltip, 1, true)
		assert.matches(ns.L.PROVIDER_FAILED_WHY:format(3, record.lastError), bad.tooltip, 1, true)
		assert.matches("boom", bad.tooltip, 1, true)
		assert.matches(ns.L.PROVIDER_FAILED_RELOAD, bad.tooltip, 1, true)
	end)

	it("turns a category off: left out of the results, saved", function()
		assert.are.equal(2, found("forjaz"))
		row("Banco"):Run("OnClick")
		assert.is_false(row("Banco"):GetChecked())
		assert.are.equal(1, found("forjaz"))
		assert.is_false(MapScoutDB.options.categories["services.bank"])
		row("Banco"):Run("OnClick")
		assert.is_nil(rawget(MapScoutDB.options.categories, "services.bank")) -- back on: nothing saved
	end)

	it("shows a provider as partial when some of its categories are off", function()
		row("Posada"):Run("OnClick")
		assert.is_true(row("Servicios"):GetChecked()) -- still on...
		assert.are.same({ true, false }, { row("Banco"):GetChecked(), row("Posada"):GetChecked() })
		-- (the dimmed check is drawn with the game's texture, not checked here)
	end)

	it("turns a whole provider off for real, greying its categories", function()
		row("Servicios"):Run("OnClick")
		assert.is_false(ns.Registry.Get("services").enabled)
		assert.are.equal(0, #ns.Registry.Get("services").entries) -- nothing kept
		assert.is_false(row("Banco"):IsEnabled())
		assert.are.equal(0, found("forjaz"))
		assert.is_false(MapScoutDB.options.providers.services)
	end)

	it("turns a provider back on with all its categories", function()
		row("Posada"):Run("OnClick")
		row("Servicios"):Run("OnClick")
		row("Servicios"):Run("OnClick")
		assert.is_true(ns.Registry.Get("services").enabled)
		assert.is_true(row("Posada"):GetChecked())
		assert.is_true(ns.Registry.IsCategoryEnabled("services", "inn"))
	end)

	it("restores the defaults", function()
		row("Banco"):Run("OnClick")
		row("Vuelos"):Run("OnClick")
		ns.OptionsCategories.Reset()
		assert.is_true(ns.Registry.Get("flights").enabled)
		assert.is_true(ns.Registry.IsCategoryEnabled("services", "bank"))
		assert.is_true(row("Vuelos"):GetChecked())
	end)

	it("shows a provider's settings after its categories, off by default, saved only when changed", function()
		local changed = {}
		ns.Registry.Listen(function(what, id, settingID)
			if what == "setting" then changed[#changed + 1] = id .. "." .. tostring(settingID) end
		end)
		ns.Registry.AddSettings("flights", { { id = "far", name = "Lejanos", tooltip = "Los de lejos", default = false } })
		ns.OptionsCategories.Refresh()
		local names = {}
		for i, r in ipairs(rowsShown()) do
			names[i] = r[1]
		end
		assert.are.same({ "Servicios", "Banco", "Posada", "Vuelos", "Lejanos" }, names)
		assert.is_false(row("Lejanos"):GetChecked())
		assert.are.equal("Los de lejos", row("Lejanos").tooltip)
		row("Lejanos"):Run("OnClick")
		assert.is_true(ns.Registry.GetSetting("flights", "far"))
		assert.is_true(MapScoutDB.options.settings["flights.far"])
		assert.are.same({ "flights.far" }, changed)
		row("Vuelos"):Run("OnClick") -- provider off: its setting greyed
		assert.is_false(row("Lejanos"):IsEnabled())
		ns.OptionsCategories.Reset()
		assert.is_false(ns.Registry.GetSetting("flights", "far"))
		assert.is_nil(rawget(MapScoutDB.options.settings, "flights.far"))
		assert.are.equal("flights.nil", changed[2]) -- told on reset
	end)

	describe("a provider inside another one", function()
		before_each(function()
			MapScoutAPI:RegisterProvider("trainers", {
				name = "Instructores", parent = "services", filter = "trainer",
				categories = { { id = "class", name = "Tu clase", filter = "class" }, { id = "riding", name = "Equitación" } },
			}):SetEntries({ { id = 1, name = "Instructor de magos", category = "class", mapID = 1455, x = 0.5, y = 0.5 } })
			ns.OptionsCategories.Refresh()
		end)

		local function levels()
			local list = {}
			for i, line in ipairs(ns.OptionsCategories.Lines()) do
				list[i] = line.level .. " " .. (line.category and line.category.name or line.record.spec.name)
			end
			return list
		end

		it("comes after that one's categories, with its own under it", function()
			assert.are.same({ "0 Servicios", "1 Banco", "1 Posada", "1 Instructores", "2 Tu clase", "2 Equitación",
				"0 Vuelos" }, levels())
		end)

		it("turns on and off with the outer checkbox, which shows it as partial", function()
			row("Equitación"):Run("OnClick")
			assert.is_true(row("Servicios"):GetChecked())
			assert.is_true(row("Instructores"):GetChecked())
			row("Servicios"):Run("OnClick") -- on: off, both
			assert.is_false(ns.Registry.Get("services").enabled)
			assert.is_false(ns.Registry.Get("trainers").enabled)
			assert.is_false(row("Servicios"):GetChecked())
			assert.is_false(row("Instructores"):IsEnabled()) -- greyed: can't be turned on alone
			assert.is_true(row("Instructores"):GetChecked()) -- but checked: it comes back with Services
			row("Servicios"):Run("OnClick") -- off: on, both, with all their categories
			assert.is_true(ns.Registry.Get("services").enabled)
			assert.is_true(ns.Registry.Get("trainers").enabled)
			assert.is_true(ns.Registry.IsCategoryEnabled("trainers", "riding"))
		end)

		it("has a checkbox of its own for all its kinds, and one per kind", function()
			row("Instructores"):Run("OnClick")
			assert.is_false(ns.Registry.Get("trainers").enabled)
			assert.is_true(ns.Registry.Get("services").enabled) -- the outer one stays on
			assert.is_true(row("Servicios"):GetChecked()) -- partial
			assert.is_false(row("Tu clase"):IsEnabled()) -- greyed
			row("Instructores"):Run("OnClick")
			assert.is_true(ns.Registry.Get("trainers").enabled)
			row("Tu clase"):Run("OnClick")
			assert.is_false(ns.Registry.IsCategoryEnabled("trainers", "class"))
		end)
	end)

	it("shows each provider's and category's main @ word in the player's language, the others in its tooltip", function()
		local spanish = { BANK = { "banco", "banquero", "bancos" }, SERVICES = { "servicio", "servicios" } }
		local main, others = ns.OptionsCategories.Words(
			{ filter = "bank", filterAliases = { "banks", "banker", "banco", "banquero", "bancos" } }, spanish)
		assert.are.equal("banco", main)
		assert.are.same({ "banquero", "bancos", "bank", "banks", "banker" }, others) -- the player's language first
		-- in English (or another addon's provider): its filter
		main, others = ns.OptionsCategories.Words({ filter = "bank", filterAliases = { "banks", "Banker" } }, {})
		assert.are.equal("bank", main)
		assert.are.same({ "banks", "banker" }, others)
		-- without @ words: nothing
		assert.is_nil((ns.OptionsCategories.Words({}, spanish)))
	end)

	it("draws the @ word beside the name, and nothing for rows without one", function()
		MapScoutAPI:RegisterProvider("shops", {
			name = "Tiendas",
			filter = "shop",
			filterAliases = { "shops" },
			categories = { { id = "armor", name = "Armaduras" } },
		})
		assert.are.equal("@shop", row("Tiendas").Word:GetText())
		assert.are.equal(L_ALSO("@shops"), row("Tiendas").also)
		assert.are.equal("", row("Armaduras").Word:GetText())
		assert.is_nil(rawget(row("Armaduras"), "also"))
		assert.are.equal("", row("Vuelos").Word:GetText())
	end)

	it("adds providers registered later by themselves", function()
		MapScoutAPI:RegisterProvider("late", { name = "Llega tarde" })
		assert.is_table(row("Llega tarde"))
	end)
end)

describe("Options/Categories.lua groups", function()
	local ns

	before_each(function()
		ResetWoW()
		StubGlobals({
			Settings = {
				RegisterCanvasLayoutCategory = function() return { ID = 1 } end,
				RegisterAddOnCategory = function() end,
				OpenToCategory = function() end,
			},
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
		})
		local map = CreateFrame("Frame", "WorldMapFrame")
		map.ScrollContainer = CreateFrame("Frame", nil, map)
		function map:GetMapID() return 1455 end
		StubGlobals({ WorldMapFrame = map })
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua",
			"Search/Query.lua", "Search/Suggest.lua", "Search/Index.lua", "Search/Engine.lua", "UI/Map.lua", "UI/SearchBar.lua", "UI/Preview.lua",
			"UI/Results.lua", "Options/Panel.lua", "Options/Categories.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		MapScoutAPI:RegisterProvider("log", { name = "En tu registro", group = "quests", groupName = "Misiones",
			filter = "quest", filterAliases = { "registro" } }):SetEntries({ { id = 1, name = "Reliquias", mapID = 1455, x = 0.5, y = 0.5 } })
		MapScoutAPI:RegisterProvider("places", { name = "Lugares" })
		MapScoutAPI:RegisterProvider("available", { name = "Disponibles", group = "quests", groupName = "Misiones",
			filter = "available", filterAliases = { "quest", "disponible" } }):SetEntries({ { id = 2, name = "Niebla", mapID = 1455, x = 0.5, y = 0.5 } })
		ns.Options.frame:Show()
	end)

	local function lines()
		local list = {}
		for i, line in ipairs(ns.OptionsCategories.Lines()) do
			list[i] = (line.level or 0) .. " " .. (line.name or (line.category and line.category.name) or line.record.spec.name)
		end
		return list
	end

	local function groupLine()
		return ns.OptionsCategories.Lines()[1]
	end

	local function count(text)
		return #(ns.Engine.Search(ns.Query.Parse(text)))
	end

	it("shows a group with its providers under it, where the first one was", function()
		assert.are.same({ "0 Misiones", "1 En tu registro", "1 Disponibles", "0 Lugares" }, lines())
	end)

	it("turns the whole group off and on", function()
		ns.OptionsCategories.Toggle(groupLine())
		assert.is_false(ns.Registry.Get("log").enabled)
		assert.is_false(ns.Registry.Get("available").enabled)
		assert.are.equal(0, count("@disponible"))
		ns.OptionsCategories.Toggle(groupLine())
		assert.is_true(ns.Registry.Get("log").enabled)
		assert.is_true(ns.Registry.Get("available").enabled)
	end)

	it("finds all quests with @mision, the log with @registro, the available ones with @disponible", function()
		assert.are.equal(2, count("@quest"))
		assert.are.equal(1, count("@registro"))
		assert.are.equal(1, count("@disponible"))
	end)

	it("treats typing exactly a turned-off kind as searching it", function()
		ns.Registry.SetEnabled("available", false)
		ns.Registry.SetEnabled("log", false)
		ns.SearchBar.box:SetText("quest")
		ns.SearchBar.Search()
		assert.are.same({ kind = "empty", text = "En tu registro, Disponibles: turned off in the options (/ms)" },
			ns.Results.lines[1])
		-- a long note wraps: its row (and the list) grows instead of cutting it
		for _, f in ipairs(FakeFrames) do
			local line = rawget(f, "line")
			if line and line.kind == "empty" then
				assert.is_true(f.height > ns.Results.HEADER_HEIGHT)
			end
		end
		-- something more precise is a normal search by name
		local results = ns.Engine.Search(ns.Query.Parse("questing beast"))
		assert.are.equal(0, #results) -- nothing named so, but no "turned off" note
	end)

	it("says when the @ words searched are turned off", function()
		ns.Registry.SetEnabled("available", false)
		ns.SearchBar.box:SetText("@disponible ")
		ns.SearchBar.Search()
		assert.are.same({ kind = "empty", text = "Disponibles: turned off in the options (/ms)" }, ns.Results.lines[1])
	end)
end)
