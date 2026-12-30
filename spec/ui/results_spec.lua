-- UI/Results.lua: the list of results under the bar
describe("UI/Results.lua", function()
	local ns, frame, map
	local MAPS = dofile("spec/fixtures/maps.lua")

	before_each(function()
		ResetWoW()
		StubGlobals({
			C_Map = { GetMapInfo = function(id) return MAPS[id] end },
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
			C_EventUtils = { IsEventValid = function(event) return event == "GLOBAL_MOUSE_DOWN" end },
		})
		map = CreateFrame("Frame", "WorldMapFrame")
		function map:OnMapChanged() end
		map.ScrollContainer = CreateFrame("Frame", nil, map)
		map.mapID = 1455
		function map:GetMapID()
			return self.mapID
		end
		StubGlobals({ WorldMapFrame = map })
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua",
			"Search/Query.lua", "Search/Suggest.lua", "Search/Index.lua", "Search/Engine.lua", "UI/Map.lua", "UI/SearchBar.lua", "UI/Preview.lua", "UI/Results.lua" }) do
			LoadAddonFile(file, ns)
		end
		-- Forjaz and Dun Morogh as two zones apart here (#691 counts them as
		-- one place: tested on its own)
		ns.NEAR_MAPS = {}
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		MapScoutAPI:RegisterProvider("services", {
			name = "Services",
			categories = { { id = "mail", name = "Buzones" } },
		}):SetEntries({
			{ id = 1, name = "Buzón de la Gran Fundición", category = "mail", mapID = 1455, x = 0.5, y = 0.5 },
			{ id = 2, name = "Buzón del museo", category = "mail", mapID = 9001, x = 0.5, y = 0.5 },
			{ id = 3, name = "Buzón de Ventormenta", category = "mail", mapID = 1453, x = 0.5, y = 0.5 },
			{ id = 4, name = "Buzón de Kharanos", category = "mail", mapID = 1426, x = 0.5, y = 0.5 },
			{ id = 5, name = "Buzón de Orgrimmar", category = "mail", mapID = 1454, x = 0.5, y = 0.5 },
		})
	end)

	-- The lines of the list as text, with every continent unfolded (they start
	-- folded, #445) unless folded is true; all: past "Show N more" too (#448)
	local function search(text, folded, all)
		ns.SearchBar.box:SetText(text)
		ns.SearchBar.Search()
		for _, line in ipairs(all and ns.Results.lines or {}) do -- every row of the open map (#448)
			if line.kind == "showmore" then
				ns.Results.ShowMore(line)
				break
			end
		end
		if not folded then
			for _, line in ipairs(ns.Results.lines) do
				if line.kind == "continent" and line.hidden then
					ns.Results.ToggleContinent(line)
				end
			end
		end
		local lines = {}
		for i, line in ipairs(ns.Results.lines) do
			lines[i] = line.kind .. ": " .. line.text .. (line.subtitle and (" | " .. line.subtitle) or "")
		end
		return lines
	end

	it("leaves out a plant that is already a source of an item found too, unless nodes were asked for (#467)", function()
		ns.Gathering = { SOURCE_KINDS = { herb = "ITEMS_KIND_HERB", ore = "ITEMS_KIND_ORE" } }
		ns.ClearPlaces()
		local item = { item = { provider = "items", entry = { name = "Hojaplata",
			sources = { { kind = "node", id = "node:hojaplata", name = "Hojaplata" } } } } }
		local herb = { item = { provider = "gathering", entry = { name = "Hojaplata", category = "herb" } } }
		local other = { item = { provider = "gathering", entry = { name = "Flor de paz", category = "herb" } } }
		local chest = { item = { provider = "gathering", entry = { name = "Hojaplata", category = "treasure" } } }
		local kept = ns.Results.WithoutJoinedNodes({ item, herb, other, chest }, { filters = {} })
		assert.are.same({ item, other, chest }, kept)
		local asked = ns.Results.WithoutJoinedNodes({ item, herb }, { filters = { { provider = "gathering", category = "herb" } } })
		assert.are.same({ item, herb }, asked) -- @herb: the plants stay
		assert.are.same({ herb, other }, ns.Results.WithoutJoinedNodes({ herb, other }, { filters = {} })) -- no item: all stay
	end)

	it("keeps what was unfolded per text as typed, also with only @ words (#476)", function()
		local function build(raw)
			ns.Results.Build({}, { raw = raw, text = "", filters = {} }, {})
		end
		build("@enemigo ")
		ns.Results.unfolded["zone:more"] = true
		build("@enemigo") -- the same search (spaces aside): still unfolded
		assert.is_true(ns.Results.unfolded["zone:more"])
		build("@hierba ") -- another @ search, with no other text either: folded again
		assert.is_nil(ns.Results.unfolded["zone:more"])
		assert.are.equal("@enemigo lobo", ns.Results.FoldText({ raw = "  @Enemigo   Lobo " }))
	end)

	it("says what quest wants a result in its subtitle and puts it first, from what the log wants now (#416)", function()
		local wants = {}
		ns.Index.SetWanted("services", function(entry) return wants[entry.id] end, 5)
		local before = search("buzon kharanos")
		assert.is_nil(before[2]:find(ns.L.ITEMS_FOR_QUEST:format("Cartas"), 1, true))
		wants[4] = "Cartas"
		ns.Index.WantedChanged("services")
		local lines = search("buzon")
		local found
		for _, line in ipairs(lines) do
			if line:find("Kharanos", 1, true) then
				found = found or line
			end
		end
		assert.matches(ns.L.ITEMS_FOR_QUEST:format("Cartas"), found, 1, true)
		ns.Index.SetWanted("services", nil)
	end)

	it("leaves what was shown when one letter is typed (#503)", function()
		local before = search("buzon")
		assert.are.same(before, search("b")) -- deleting down to one letter: the list stays
		ns.SearchBar.box:SetText("")
		ns.SearchBar.Search()
		local cleared = #ns.Results.lines
		search("b") -- from an empty box: still nothing listed
		assert.are.equal(cleared, #ns.Results.lines)
	end)

	describe("while part of the index is still being built (#565)", function()
		it("a quiet search that went without it keeps the list on show", function()
			search("buzon")
			assert.is_true(ns.Results.HasResults())
			local shown = ns.Results.lines
			local real = ns.Engine.Search
			ns.Engine.Search = function() return {}, { partial = true } end -- a connector's part left out
			ns.SearchBar.Search(true)
			assert.are.equal(ns.L.RESULTS_LOADING_MORE, ns.Results.lines[1].text) -- on top, once
			assert.are.equal(#shown + 1, #ns.Results.lines)
			assert.are.equal(shown[1], ns.Results.lines[2])
			ns.SearchBar.Search(true)
			assert.are.equal(#shown + 1, #ns.Results.lines)
			ns.Engine.Search = function() return {}, {} end -- all built: nothing matches now
			ns.SearchBar.Search(true)
			assert.are.equal(ns.L.RESULTS_NONE, ns.Results.lines[1].text)
			ns.Engine.Search = real
		end)

		it("keeps a list of folded results (continents) too, and a typed search of the same text", function()
			search("buzon", true) -- folded by continent: no result row on show
			assert.is_true(ns.Results.HasResults())
			local shown = ns.Results.lines
			local real = ns.Engine.Search
			ns.Engine.Search = function() return {}, { partial = true } end
			ns.SearchBar.Search() -- typed again, the same text
			assert.are.equal(shown[1], ns.Results.lines[2])
			ns.SearchBar.box:SetText("lobo") -- another text: nothing to keep
			ns.SearchBar.Search()
			assert.are.equal(ns.L.RESULTS_LOADING, ns.Results.lines[1].text)
			ns.Engine.Search = real
		end)

		it("a list with some results so far says more are loading, on top", function()
			local results = ns.Engine.Search(ns.Query.Parse("buzon"), { zoneMapID = 1455 })
			local lines = ns.Results.Build(results, ns.Query.Parse("buzon"), { partial = true })
			assert.are.same({ "hint", ns.L.RESULTS_LOADING_MORE }, { lines[1].kind, lines[1].text })
			assert.is_nil(ns.Results.Build(results, ns.Query.Parse("buzon"), {})[1].loading)
		end)

		it("says other addons are still loading on top, and follows them (#569)", function()
			local loading = { "QuestieDB" }
			ns.Loading = function() return loading end
			search("buzon")
			assert.are.equal(ns.L.RESULTS_LOADING_ADDONS, ns.Results.lines[1].text)
			assert.is_true(ns.Results.lines[1].loading)
			assert.are.equal(ns.L.RESULTS_LOADING_ADDONS,
				ns.Results.Build({}, ns.Query.Parse("lobo"), {})[1].text) -- nothing yet: not "No results"
			loading = {}
			ns.Results.ShowLoading(ns.Results.LoadingText(false)) -- it finished: the notice goes
			assert.is_nil(ns.Results.lines[1].loading)
		end)

		it("doesn't say other addons are loading while only MapScout's own data is (#628)", function()
			ns.Loading = function() return { ns.LOADING_SELF } end
			assert.is_nil(ns.Results.LoadingText(false))
			assert.are.equal(ns.L.RESULTS_LOADING_MORE, ns.Results.LoadingText(true))
		end)

		it("a search with nothing found yet says it is still loading, not 'No results'", function()
			local query = { text = "lobo", filters = {} }
			assert.are.equal(ns.L.RESULTS_LOADING, ns.Results.Build({}, query, { partial = true })[1].text)
			assert.are.equal(ns.L.RESULTS_NONE, ns.Results.Build({}, query, {})[1].text)
		end)
	end)

	it("says why an @ category has nothing yet, instead of the usual hint (#402)", function()
		local query = { text = "@buzones", filters = { { provider = "services", category = "mail" } } }
		local lines = ns.Results.Build({}, query, {})
		assert.are.same({ ns.L.RESULTS_NONE, ns.L.RESULTS_HINT }, { lines[1].text, lines[2].text })
		ns.Registry.Get("services").spec.categories[1].empty = "No mailboxes known yet."
		lines = ns.Results.Build({}, query, {})
		assert.are.same({ "empty", "hint" }, { lines[1].kind, lines[2].kind })
		assert.are.equal("No mailboxes known yet.", lines[2].text)
		assert.are.equal(2, #lines)
	end)

	it("puts first a place the text names, above things found there and the open map's results", function()
		MapScoutAPI:RegisterProvider("geography", { name = "Lugares" }):SetEntries({
			{ id = 1426, name = "Dun Morogh", mapID = 1426, x = 0.5, y = 0.5, isMap = true },
			{ id = 9, name = "Morogh Viejo", mapID = 1453, x = 0.5, y = 0.5 }, -- "dun" isn't in its name
		})
		local items = {}
		for i = 1, 60 do -- more than fit in the list, found by their zone (a search word)
			items[i] = { id = i, name = "Trozo " .. i, mapID = i % 2 == 0 and 1455 or 1453, x = 0.4, y = 0.4,
				keywords = { "dun morogh" } }
		end
		items[61] = { id = 61, name = "Furtivo de Dun Morogh", mapID = 1455, x = 0.5, y = 0.5 }
		MapScoutAPI:RegisterProvider("items", { name = "Objetos" }):SetEntries(items)
		local found = search("dun morog")
		assert.are.equal("zone: " .. ns.L.RESULTS_PLACES, found[1])
		assert.matches("^result: Dun Morogh", found[2])
		-- the items found only by their zone are left out; one with it in its name stays
		assert.are.same({ "zone: In Forjaz", "result: Furtivo de Dun Morogh | Objetos" }, { found[3], found[4] })
		assert.are.equal(4, #found)
		assert.are.same(false, ns.Results.NamesPlace({ item = { provider = "geography", name = "morogh viejo",
			words = { "morogh", "viejo", "elwynn" }, nameCount = 2 } }, { "dun", "morog" }))
	end)

	it("leaves out what a creature searched by its whole name drops: its card lists it (#762)", function()
		local croc = { item = { provider = "creatures", key = "creatures:1", name = "crocolisco gigante",
			entry = { id = 1, name = "Crocolisco gigante", mapID = 1455, x = 0.5, y = 0.5 } } }
		local function item(id, name, from)
			return { item = { provider = "items", key = "items:" .. id, name = ns.Normalize(name),
				entry = { id = id, name = name, mapID = 1455, x = 0.4, y = 0.4,
					sources = { { name = from, mapID = 1455, x = 0.4, y = 0.4 } } } } }
		end
		local skin = item(2, "Piel de crocolisco", "Crocolisco gigante")
		local other = item(4, "Diente de crocolisco", "Crocolisco gigante viejo")
		local named = item(5, "Crocolisco gigante", "Un vendedor") -- an item named so: kept
		local plain = item(6, "Carne de crocolisco", "Crocolisco gigante") -- found by its own name: kept
		local words = { [skin.item] = { "gigante" }, [other.item] = { "gigante" } }
		local all = { skin, croc, other, named, plain }
		assert.are.same({ croc, other, named, plain },
			ns.Results.WithoutDropsOfNamed(all, "crocolisco gigante", words))
		assert.are.same(all, ns.Results.WithoutDropsOfNamed(all, "crocolisco", words)) -- not its whole name
		assert.are.same({ skin, other }, ns.Results.WithoutDropsOfNamed({ skin, other }, "crocolisco gigante", words))
		local lines = ns.Results.Build({ skin, croc }, ns.Query.Parse("crocolisco gigante"), { sourceWords = words })
		local texts = {}
		for i, line in ipairs(lines) do
			texts[i] = line.kind .. ": " .. line.text
		end
		assert.is_nil(table.concat(texts, "\n"):find("Piel de crocolisco", 1, true))
		assert.is_true(table.concat(texts, "\n"):find("Crocolisco gigante", 1, true) ~= nil)
	end)

	it("groups a result at many places under the one nearest to the player", function()
		ns.NearestSpot = function(places, mapID)
			assert.are.equal(1453, mapID) -- asked from where the player is
			return places[2].mapID, 0.5, 0.5, 100
		end
		local item = { mapID = 1437, areas = { { mapID = 1437, points = { 0.1, 0.1 } }, { mapID = 1453, points = { 0.5, 0.5 } } } }
		assert.are.equal(1453, ns.Results.GroupMap(item, 1453, 0.4, 0.4))
		assert.are.equal(1437, ns.Results.GroupMap(item, nil)) -- the player's place unknown: its own
		assert.are.equal(1455, ns.Results.GroupMap({ mapID = 1455, x = 0.5, y = 0.5 }, 1453, 0.4, 0.4)) -- one place
		ns.NearestSpot = function() return nil end
		assert.are.equal(1437, ns.Results.GroupMap(item, 1453, 0.4, 0.4)) -- none measured (another continent)
	end)

	it("cuts a long name before the distance, hiding the subtitle first", function()
		local fit = ns.Results.FitName
		assert.are.same({ nil, true }, { fit(300, 100) }) -- room for the subtitle too
		assert.are.same({ nil, false }, { fit(300, 280) }) -- the name fits, the subtitle doesn't
		assert.are.same({ 300, false }, { fit(300, 340) }) -- cut with "..."
		assert.are.same({ 1, false }, { fit(-5, 40) }) -- never a negative width
	end)

	it("groups results: this map first, then the rest by continent and zone", function()
		-- same score for all: shorter names first; continents by name, and their
		-- zones by name inside them (#445)
		assert.are.same({
			"zone: In Forjaz",
			"result: Buzón del museo | Buzones · Sala de los Expedicionarios",
			"result: Buzón de la Gran Fundición | Buzones",
			"elsewhere: Elsewhere",
			"continent: Kalimdor",
			"group: Orgrimmar",
			"result: Buzón de Orgrimmar | Buzones",
			"continent: Reinos del Este",
			"group: Ciudad de Ventormenta",
			"result: Buzón de Ventormenta | Buzones",
			"group: Dun Morogh",
			"result: Buzón de Kharanos | Buzones",
		}, search("buzon"))
	end)

	it("lists the zone around a capital with the capital's, saying where (#691)", function()
		ns.NEAR_MAPS = { [1455] = { 1426 }, [1426] = { 1455 } } -- as Core/Util.lua's: Ironforge and Dun Morogh
		assert.are.same({
			"zone: In Forjaz",
			"result: Buzón del museo | Buzones · Sala de los Expedicionarios",
			"result: Buzón de Kharanos | Buzones · Dun Morogh",
			"result: Buzón de la Gran Fundición | Buzones",
			"elsewhere: Elsewhere",
			"continent: Kalimdor",
			"group: Orgrimmar",
			"result: Buzón de Orgrimmar | Buzones",
			"continent: Reinos del Este",
			"group: Ciudad de Ventormenta",
			"result: Buzón de Ventormenta | Buzones",
		}, search("buzon"))
	end)

	it("lists what is just over a border near the player with the open map's, with its zone and distance (#695)", function()
		MapScoutAPI:RegisterProvider("more", { name = "More" }):SetEntries({
			{ id = 6, name = "Buzón del paso", mapID = 1426, x = 0.9, y = 0.9 },
		})
		local yards = { [1] = 300, [2] = 200, [4] = 400, [6] = 120 } -- 4: the same neighbouring zone, far
		ns.PlayerMapPosition = function() return 1455, 0.5, 0.5 end
		ns.EntryDistance = function(entry) return yards[entry.id] end
		local found = search("buzon")
		assert.are.equal("zone: In Forjaz", found[1])
		assert.are.equal("result: Buzón del paso | More · Dun Morogh", found[2]) -- 120 yards: the nearest
		assert.matches("^result: Buzón del museo", found[3])
		assert.matches("^result: Buzón de la Gran Fundición", found[4])
		assert.are.equal("elsewhere: Elsewhere", found[5])
		local kharanos
		for i, line in ipairs(found) do
			if line:find("Kharanos", 1, true) then
				kharanos = i
			end
		end
		assert.is_true(kharanos > 5) -- 400 yards: still elsewhere
		assert.are.equal(ns.FormatDistance(120), ns.Results.lines[2].distance)
		-- looking at another zone's map: nothing is moved
		ns.PlayerMapPosition = function() return 1453, 0.5, 0.5 end
		found = search("buzon")
		for i, line in ipairs(found) do
			if line:find("Buzón del paso", 1, true) then
				assert.is_true(i > 4)
			end
		end
	end)

	it("shows the nearest 10 in the open map, then \"Show N more\" (#448)", function()
		local many = {}
		for i = 1, 13 do
			many[i] = { id = i, name = "Posada " .. i, mapID = 1455, x = 0.5, y = 0.5 }
		end
		MapScoutAPI:RegisterProvider("inns", { name = "Inns" }):SetEntries(many)
		local found = search("posada")
		assert.are.equal(12, #found) -- the header, 10 rows and the link
		assert.are.equal("showmore: Show 3 more", found[12])
		ns.Results.ShowMore(ns.Results.lines[12])
		assert.are.equal(14, #ns.Results.lines)
		assert.are.equal("result", ns.Results.lines[12].kind)
		assert.are.equal("result", ns.Results.lines[13].kind)
		assert.are.equal(14, #search("posada")) -- the same search again: still all shown
		assert.are.equal(12, #search("posad")) -- a new text: the nearest 10 again
		-- a result behind it, chosen again (a recent search) in the side panel, shows them all
		ns.SearchBar.placement = "panel"
		ns.SidePanel = { IsShowingDetails = function() return false end, Body = function() return ns.Results.frame:GetParent() end,
			ResultsChanged = function() end }
		-- the keyboard reaches "Show N more" and Enter shows them, the first one selected (#465)
		search("posad")
		ns.Results.Select(12)
		assert.is_true(ns.Results.Activate())
		assert.are.equal(14, #ns.Results.lines)
		assert.are.equal("result", ns.Results.lines[ns.Results.selected].kind)
		assert.are.equal(12, ns.Results.selected)
		search("posada")
		local hidden = ns.Results.lines[12].hidden[1].result
		ns.Results.Used(hidden)
		assert.are.equal(14, #ns.Results.lines)
		assert.are.equal(hidden, ns.Results.lines[ns.Results.selected].result)
	end)

	it("puts a map on no continent under its own name, not \"?\" (#474)", function()
		MAPS[9500] = { mapID = 9500, name = "Isla de Zephras", mapType = 3, parentMapID = 947 }
		MapScoutAPI:RegisterProvider("isle", { name = "Isla" }):SetEntries({
			{ id = 1, name = "Buzón de Zephras", mapID = 9500, x = 0.5, y = 0.5 },
		})
		local found = search("zephras")
		MAPS[9500] = nil
		assert.are.same({ "elsewhere: Elsewhere", "continent: Isla de Zephras", "result: Buzón de Zephras | Isla" }, found)
	end)

	it("starts with the continents folded, each unfolding by itself (#445)", function()
		assert.are.same({
			"zone: In Forjaz",
			"result: Buzón del museo | Buzones · Sala de los Expedicionarios",
			"result: Buzón de la Gran Fundición | Buzones",
			"elsewhere: Elsewhere",
			"continent: Kalimdor",
			"continent: Reinos del Este",
		}, search("buzon", true))
		ns.Results.ToggleContinent(ns.Results.lines[6])
		assert.are.same({ "continent: Reinos del Este", "group: Ciudad de Ventormenta" }, { search("buzon", true)[6],
			search("buzon", true)[7] }) -- the same search again keeps it unfolded
		assert.are.equal("Buzón de Ventormenta", ns.Results.lines[8].text)
		ns.Results.ToggleContinent(ns.Results.lines[6])
		assert.are.equal(6, #ns.Results.lines)
		search("buzo", true) -- a new text: folded again
		assert.are.equal("continent: Reinos del Este", search("buzon", true)[6])
		assert.are.equal(6, #ns.Results.lines)
		-- the only continent, nothing in the open map: unfolded, Enter has a first one
		assert.are.same({ "elsewhere: Elsewhere", "continent: Kalimdor", "group: Orgrimmar",
			"result: Buzón de Orgrimmar | Buzones" }, search("buzon de orgrimmar", true))
		assert.are.equal("Buzón de Orgrimmar", ns.Results.Chosen().item.entry.name)
	end)

	it("doesn't repeat in a row's subtitle the zone its header names (#445)", function()
		MapScoutAPI:RegisterProvider("healers", { name = "Ángeles" }):SetEntries({
			{ id = 1, name = "Ángel de Forjaz", subtitle = "Forjaz", mapID = 1455, x = 0.5, y = 0.5 },
			{ id = 2, name = "Ángel de Kharanos", subtitle = "Dun Morogh", mapID = 1426, x = 0.5, y = 0.5 },
			{ id = 3, name = "Ángel raro", subtitle = "Raro · Dun Morogh", mapID = 1426, x = 0.4, y = 0.5 },
		})
		assert.are.same({
			"zone: In Forjaz",
			"result: Ángel de Forjaz | ",
			"elsewhere: Elsewhere",
			"continent: Reinos del Este",
			"group: Dun Morogh",
			"result: Ángel raro | Raro",
			"result: Ángel de Kharanos | ",
		}, search("angel"))
	end)

	describe("keyboard", function()
		-- "buzon" (unfolded): 1 In Forjaz, 2 museo, 3 Gran Fundición, 4 Elsewhere,
		-- 5 Kalimdor, 6 Orgrimmar, 7 Orgrimmar's, 8 Reinos del Este, 9 Ventormenta,
		-- 10 Ventormenta's, 11 Dun Morogh, 12 Kharanos
		local function selected()
			return ns.Results.lines[ns.Results.selected].text
		end

		it("moves the selection over results and continents, over the other headers, going round (#465)", function()
			search("buzon")
			assert.is_nil(ns.Results.selected)
			ns.Results.Move(1)
			assert.are.equal("Buzón del museo", selected())
			ns.Results.Move(1)
			ns.Results.Move(1) -- over "Elsewhere"
			assert.are.equal("Kalimdor", selected())
			ns.Results.Move(1) -- over the zone's header
			assert.are.equal("Buzón de Orgrimmar", selected())
			ns.Results.Move(-1)
			ns.Results.Move(-1)
			ns.Results.Move(-1)
			ns.Results.Move(-1) -- round to the last
			assert.are.equal("Buzón de Kharanos", selected())
			ns.Results.Move(1)
			assert.are.equal("Buzón del museo", selected())
		end)

		it("reaches a folded continent and unfolds it with Enter or Right, folds it with Left (#465)", function()
			search("buzon", true) -- continents folded
			ns.Results.Move(1)
			ns.Results.Move(1)
			ns.Results.Move(1)
			assert.are.equal("Kalimdor", selected())
			ns.Results.Move(1)
			assert.are.equal("Reinos del Este", selected())
			assert.is_true(ns.Results.Activate()) -- Enter: as a click
			assert.are.equal("Reinos del Este", selected()) -- still on it
			assert.are.equal("group", ns.Results.lines[ns.Results.selected + 1].kind)
			assert.is_true(ns.Results.Fold(false)) -- Left: folded again
			assert.is_not_nil(ns.Results.lines[ns.Results.selected].hidden)
			assert.is_true(ns.Results.Fold(true)) -- Right: unfolded
			assert.is_nil(ns.Results.lines[ns.Results.selected].hidden)
			ns.Results.Select(2) -- a result: Left/Right are the cursor's
			assert.is_false(ns.Results.Fold(true))
			assert.is_false(ns.Results.Activate()) -- Enter goes there instead
		end)

		it("lands on a folded continent with Tab (#465)", function()
			search("buzon", true)
			ns.Results.MoveGroup()
			assert.are.equal("Buzón del museo", selected())
			ns.Results.MoveGroup()
			assert.are.equal("Kalimdor", selected())
			ns.Results.MoveGroup()
			assert.are.equal("Reinos del Este", selected())
			ns.Results.MoveGroup(true)
			assert.are.equal("Kalimdor", selected())
		end)

		it("starts from the last one going up", function()
			search("buzon")
			ns.Results.Move(-1)
			assert.are.equal("Buzón de Kharanos", selected())
		end)

		it("jumps to the first result of the next group, and back", function()
			search("buzon")
			ns.Results.MoveGroup()
			assert.are.equal("Buzón del museo", selected())
			ns.Results.Move(1) -- Gran Fundición, still in Forjaz
			ns.Results.MoveGroup()
			assert.are.equal("Buzón de Orgrimmar", selected())
			ns.Results.MoveGroup() -- zone by zone, over the continents' headers (#445)
			assert.are.equal("Buzón de Ventormenta", selected())
			ns.Results.MoveGroup()
			assert.are.equal("Buzón de Kharanos", selected())
			ns.Results.MoveGroup() -- round to the first group
			assert.are.equal("Buzón del museo", selected())
			ns.Results.MoveGroup(true) -- back, from a group's start: the last group
			assert.are.equal("Buzón de Kharanos", selected())
			ns.Results.MoveGroup(true)
			assert.are.equal("Buzón de Ventormenta", selected())
			ns.Results.Select(3) -- Gran Fundición: back goes to its group's start
			ns.Results.MoveGroup(true)
			assert.are.equal("Buzón del museo", selected())
		end)

		it("goes with Enter to the selected result, or the first one", function()
			search("buzon")
			assert.are.equal("Buzón del museo", ns.Results.Chosen().item.entry.name)
			ns.Results.Move(1)
			ns.Results.Move(1)
			assert.are.equal("Buzón de la Gran Fundición", ns.Results.Chosen().item.entry.name)
			search("buzon") -- a new list: nothing selected
			assert.is_nil(ns.Results.selected)
		end)

		it("does nothing while the list is closed", function()
			search("buzon")
			ns.Results.Hide()
			assert.is_false(ns.Results.Move(1))
			assert.is_false(ns.Results.MoveGroup())
			assert.is_nil(ns.Results.selected)
		end)

		it("lights the selected row and keeps it in view", function()
			local many = {}
			for i = 1, 60 do
				many[i] = { id = i, name = "Posada " .. i, mapID = 1455, x = 0.5, y = 0.5 }
			end
			MapScoutAPI:RegisterProvider("inns", { name = "Inns" }):SetEntries(many)
			search("posada", false, true)
			ns.Results.Move(-1) -- the last one, at the bottom
			assert.is_true(ns.Results.offset > 0)
			local lit = {}
			for _, f in ipairs(FakeFrames) do
				if f.type == "Button" and f.index and f:IsShown() and rawget(f, "Selected") and f.Selected:IsShown() then
					lit[#lit + 1] = f.line
				end
			end
			assert.are.same({ ns.Results.lines[ns.Results.selected] }, lit)
			ns.Results.Move(1) -- round to the top
			assert.are.equal(0, ns.Results.offset)
		end)
	end)

	it("says when a result walks a route, so its place is approximate", function()
		MapScoutAPI:RegisterProvider("npcs", { name = "NPCs" }):SetEntries({
			{ id = 1, name = "Guardia que patrulla", subtitle = "Guardia", mapID = 1455, x = 0.5, y = 0.5, roams = true },
			{ id = 2, name = "Guardia con ruta", subtitle = "Guardia", mapID = 1455, x = 0.5, y = 0.5,
				route = { { mapID = 1455, points = { 0.4, 0.4, 0.6, 0.6 } } } },
		})
		assert.are.same({
			"zone: In Forjaz",
			"result: Guardia con ruta | Guardia · Walks a route · approximate position",
			"result: Guardia que patrulla | Guardia · Walks a route · approximate position",
		}, search("guardia"))
	end)

	it("follows the open map", function()
		map.mapID = 1453
		local lines = search("buzon")
		assert.are.equal("zone: In Ciudad de Ventormenta", lines[1])
		assert.are.equal("result: Buzón de Ventormenta | Buzones", lines[2])
	end)

	it("shows the distance in this zone when it is known", function()
		StubGlobals({
			UnitPosition = function() return 0, 0, 0, 0 end,
			CreateVector2D = function(x, y) return { x = x, y = y } end,
		})
		_G.C_Map.GetWorldPosFromMapPos = function(_, pos)
			return 0, { GetXY = function() return pos.x * 100, 0 end }
		end
		search("gran fundicion")
		assert.are.equal("50 yd", ns.Results.lines[2].distance)
	end)

	it("says the origins of every source of a zone's row, those with no place too (#707)", function()
		local sources = {
			{ id = "m", name = "Jabalí", subtitle = "Criatura", mapID = 1455, x = 0.4, y = 0.5, origin = "mapscout" },
			-- no place: shown in the first zone's row, and said in its origins
			{ id = "b", name = "Arcón misterioso", subtitle = "Se abre desde las bolsas", origin = "questiedb" },
		}
		MapScoutAPI:RegisterProvider("items", { name = "Objetos" }):SetEntries({
			{ id = 1, name = "Paño de lino", mapID = 1455, x = 0.5, y = 0.5, sources = sources,
				origin = { "mapscout", "questiedb" } },
		})
		search("paño")
		assert.are.same({ "mapscout", "questiedb" }, ns.Results.lines[2].result.item.entry.origin)
	end)

	it("lists an item once per zone, each with every source it has there, the nearest first (#384)", function()
		StubGlobals({
			UnitPosition = function() return 0, 0, 0, 0 end,
			CreateVector2D = function(x, y) return { x = x, y = y } end,
		})
		_G.C_Map.GetWorldPosFromMapPos = function(_, pos)
			return 0, { GetXY = function() return pos.x * 100, 0 end }
		end
		local sources = {
			{ id = "a", name = "Lejos", subtitle = "Criatura", mapID = 1455, x = 0.9, y = 0.5, origin = "mapscout" },
			{ id = "b", name = "Bolsas", subtitle = "Se abre desde las bolsas" },
			{ id = "c", name = "Cerca", subtitle = "Criatura", mapID = 1455, x = 0.2, y = 0.5 },
			{ id = "d", name = "Diente partido", subtitle = "Criatura", mapID = 1454, x = 0.5, y = 0.5, origin = "questiedb",
				areas = { { mapID = 1454, points = { 0.5, 0.5 } } } },
			-- in two zones: in each, with only its places there
			-- on the continent, on no zone: not here, though Forjaz is in it
			{ id = "f", name = "Cavador", subtitle = "Criatura", mapID = 1415, x = 0.4, y = 0.8,
				areas = { { mapID = 1415, points = { 0.4, 0.8 } } } },
			{ id = "e", name = "Cofre", subtitle = "Objeto", mapID = 1426, x = 0.1, y = 0.1,
				areas = { { mapID = 1426, points = { 0.1, 0.1 } }, { mapID = 1455, points = { 0.3, 0.5 } } } },
		}
		for i = 1, 4 do
			sources[#sources + 1] = { id = "x" .. i, name = "Otro " .. i }
		end
		MapScoutAPI:RegisterProvider("items", { name = "Objetos" }):SetEntries({
			{ id = 1, name = "Paño de lino", mapID = 1455, x = 0.5, y = 0.5, sources = sources,
				origin = { "mapscout", "questiedb" } },
		})
		assert.are.same({
			"zone: In Forjaz",
			"result: Paño de lino | 8 sources",
			"result: Cerca | Criatura",
			"result: Lejos | Criatura",
			"result: Cofre | Objeto", -- its distance needs the player's map: unknown here, after them
			"result: Bolsas | Se abre desde las bolsas",
			"result: Otro 1",
			"result: Otro 2",
			"result: Otro 3",
			"result: Otro 4",
			"elsewhere: Elsewhere",
			"continent: Kalimdor",
			"group: Orgrimmar",
			"result: Paño de lino | 1 source",
			"result: Diente partido | Criatura",
			"continent: Reinos del Este",
			"result: Paño de lino | 1 source", -- on no zone: right under its continent (#445)
			"result: Cavador | Criatura",
			"group: Dun Morogh",
			"result: Paño de lino | 1 source",
			"result: Cofre | Objeto",
		}, search("paño"))
		local chest = ns.Results.lines[21].result.item.entry
		-- each zone's row says where only its own sources come from (#412)
		assert.are.equal("mapscout", ns.Results.lines[2].result.item.entry.origin)
		assert.are.equal("questiedb", ns.Results.lines[14].result.item.entry.origin)
		assert.are.same({ { mapID = 1426, points = { 0.1, 0.1 } } }, chest.areas) -- only Dun Morogh's
		local near = ns.Results.lines[3]
		assert.is_true(near.source)
		assert.are.equal("20 yd", near.distance)
		assert.are.equal("Cerca", near.result.item.entry.name)
		assert.are.equal(ns.Results.lines[2].result, near.result.parent) -- what the history remembers
		assert.are.equal(ns.Results.lines[2].result, ns.Results.FirstResult())
		-- other words name its sources: only those are left, each in its zone
		assert.are.same({
			"elsewhere: Elsewhere",
			"continent: Kalimdor",
			"group: Orgrimmar",
			"result: Paño de lino | 1 source",
			"result: Diente partido | Criatura",
		}, search("paño die"))
	end)

	it("lists an item's nearest 10 sources, then \"Show N more\" that lists the rest", function()
		StubGlobals({
			UnitPosition = function() return 0, 0, 0, 0 end,
			CreateVector2D = function(x, y) return { x = x, y = y } end,
		})
		_G.C_Map.GetWorldPosFromMapPos = function(_, pos)
			return 0, { GetXY = function() return pos.x * 100, 0 end }
		end
		local sources = {}
		for i = 1, 13 do
			sources[i] = { id = i, name = "Lobo " .. i, mapID = 1455, x = i / 100, y = 0.5 }
		end
		MapScoutAPI:RegisterProvider("items", { name = "Objetos" }):SetEntries({
			{ id = 1, name = "Hojaplata", mapID = 1455, x = 0.5, y = 0.5, sources = sources },
		})
		local found = search("hojaplata")
		assert.are.equal("result: Lobo 10", found[12])
		assert.are.equal("showmore: Show 3 more", found[13])
		assert.are.equal(13, #found)
		local more = ns.Results.lines[13]
		assert.is_true(more.source) -- indented as the sources
		ns.Results.ShowMore(more)
		assert.are.equal("Lobo 11", ns.Results.lines[13].text)
		assert.are.equal("Lobo 13", ns.Results.lines[15].text)
		assert.are.equal(15, #ns.Results.lines)
		-- the same search again (the map moved): still all of them
		ns.SearchBar.Search()
		assert.are.equal(15, #ns.Results.lines)
	end)

	it("folds a result with many points into a group row that lists them, the nearest first", function()
		StubGlobals({
			UnitPosition = function() return 0, 0, 0, 0 end,
			CreateVector2D = function(x, y) return { x = x, y = y } end,
		})
		_G.C_Map.GetWorldPosFromMapPos = function(_, pos)
			return 0, { GetXY = function() return pos.x * 100, 0 end }
		end
		MapScoutAPI:RegisterProvider("gathering", { name = "Recolección" }):SetEntries({
			{ id = "copper", name = "Filón de cobre", mapID = 1455, x = 0.9, y = 0.5,
				spots = { { mapID = 1455, points = { 0.9, 0.5, 0.1, 0.5, 0.4, 0.5 } } } },
		})
		assert.are.same({ "zone: In Forjaz", "result: Filón de cobre | Recolección · 3 spots" }, search("cobre"))
		local group = ns.Results.lines[2]
		assert.is_true(group.group)
		assert.is_nil(group.distance)
		assert.is_nil(ns.Results.FirstResult()) -- nor Enter

		ns.Results.ToggleGroup(group)
		assert.are.equal(5, #ns.Results.lines)
		local near = ns.Results.lines[3]
		assert.are.equal("10 yd", near.distance)
		assert.are.equal("40 yd", ns.Results.lines[4].distance)
		assert.are.equal("90 yd", ns.Results.lines[5].distance)
		assert.is_true(near.source)
		assert.are.equal(0.1, near.result.item.entry.x)
		assert.is_nil(near.result.item.entry.spots) -- each point is a single place
		assert.are.equal(group.result, near.result.parent)
		assert.are.equal(near.result, ns.Results.FirstResult())

		search("cobre") -- the same search again (the map moved): still unfolded
		assert.are.equal(5, #ns.Results.lines)
		ns.Results.ToggleGroup(ns.Results.lines[2])
		assert.are.equal(2, #ns.Results.lines)
		ns.Results.ToggleGroup(ns.Results.lines[2])
		search("filon de cobre") -- a new search: folded again
		assert.are.equal(2, #ns.Results.lines)
		-- the keyboard reaches the group row (#465): Enter or Right unfolds it,
		-- Left on one of its points folds it and goes back to it
		ns.Results.Move(1)
		assert.are.equal(2, ns.Results.selected)
		assert.is_nil(ns.Results.Chosen()) -- not a place to go
		assert.is_true(ns.Results.Activate())
		assert.are.equal(5, #ns.Results.lines)
		assert.are.equal(2, ns.Results.selected)
		ns.Results.Move(1)
		assert.are.equal(near.text, ns.Results.lines[ns.Results.selected].text)
		assert.is_true(ns.Results.Fold(false))
		assert.are.equal(2, #ns.Results.lines)
		assert.are.equal(2, ns.Results.selected)
		assert.is_true(ns.Results.Fold(true))
		assert.are.equal(5, #ns.Results.lines)
	end)

	it("lists an unfolded group's nearest 10 points, then \"Show N more\" (#465)", function()
		StubGlobals({
			UnitPosition = function() return 0, 0, 0, 0 end,
			CreateVector2D = function(x, y) return { x = x, y = y } end,
		})
		_G.C_Map.GetWorldPosFromMapPos = function(_, pos)
			return 0, { GetXY = function() return pos.x * 100, 0 end }
		end
		local points = {}
		for i = 1, 13 do
			points[#points + 1], points[#points + 2] = i / 100, 0.5
		end
		MapScoutAPI:RegisterProvider("gathering", { name = "Recolección" }):SetEntries({
			{ id = "silver", name = "Hojaplata", mapID = 1455, x = 0.01, y = 0.5, spots = { { mapID = 1455, points = points } } },
		})
		search("hojaplata")
		local group = ns.Results.lines[2]
		ns.Results.ToggleGroup(group)
		assert.are.equal(13, #ns.Results.lines) -- header, group, 10 points, the link
		local more = ns.Results.lines[13]
		assert.are.same({ "showmore", "Show 3 more" }, { more.kind, more.text })
		ns.Results.ShowMore(more)
		assert.are.equal(15, #ns.Results.lines)
		ns.Results.ToggleGroup(group) -- folding takes them all away
		assert.are.equal(2, #ns.Results.lines)
		ns.Results.ToggleGroup(group) -- the same text: still all shown
		assert.are.equal(15, #ns.Results.lines)
	end)

	it("splits a result at places here and in other zones into two, each unfolding by itself", function()
		StubGlobals({
			UnitPosition = function() return 0, 0, 0, 0 end,
			CreateVector2D = function(x, y) return { x = x, y = y } end,
		})
		_G.C_Map.GetWorldPosFromMapPos = function(_, pos)
			return 0, { GetXY = function() return pos.x * 100, 0 end }
		end
		MapScoutAPI:RegisterProvider("items", { name = "Objetos" }):SetEntries({
			{ id = "boots", name = "Botas de malla", mapID = 1453, x = 0.1, y = 0.5,
				spots = { { mapID = 1453, points = { 0.1, 0.5, 0.2, 0.5 } }, { mapID = 1455, points = { 0.5, 0.5, 0.9, 0.5 } },
					{ mapID = 9001, points = { 0.3, 0.3 } } } },
		})
		local found = search("botas")
		assert.are.equal("zone: In Forjaz", found[1])
		assert.are.equal("elsewhere: " .. ns.L.RESULTS_ELSEWHERE, found[3])
		local here, others = ns.Results.lines[2], ns.Results.lines[6] -- under Elsewhere, its continent and zone
		assert.are.equal(2, #here.result.item.entry.spots) -- Forjaz and a map inside it
		assert.are.equal(1, #others.result.item.entry.spots) -- Stormwind
		assert.are.equal(1455, here.result.item.entry.mapID)
		assert.are.equal(here.result.item.key, others.result.item.key) -- the same result: favorites, history
		ns.Results.ToggleGroup(here)
		local subtitles = {}
		for i = 3, 5 do
			subtitles[#subtitles + 1] = ns.Results.lines[i].subtitle
		end
		-- inside the open map: its coordinates, not its name again
		table.sort(subtitles)
		assert.are.same({ "30.0, 30.0", "50.0, 50.0", "90.0, 50.0" }, subtitles)
		assert.is_false(ns.Results.IsUnfolded(others.result)) -- the other part stays folded
		ns.Results.ToggleGroup(others)
		-- under its own zone's header (Stormwind) too: coordinates
		assert.matches("^%d+%.%d, %d+%.%d$", ns.Results.lines[#ns.Results.lines].subtitle)
	end)

	it("splits an item's sources too: its vendors here under this map, the others elsewhere", function()
		local sold = {
			{ name = "Posadero", mapID = 1455, x = 0.5, y = 0.5 },
			{ name = "Tabernero", mapID = 1453, x = 0.2, y = 0.5 },
			{ name = "Bandido", areas = { { mapID = 9001, points = { 0.3, 0.3, 0.4, 0.3, 0.4, 0.4 } } } },
			{ name = "Caja de las bolsas" },
		}
		local here, others = ns.Results.SplitByMap({ name = "Queso", sources = sold,
			areas = { { mapID = 1455, points = { 0.5, 0.5 } }, { mapID = 1453, points = { 0.2, 0.5 } } } }, 1455)
		local function names(entry)
			local list = {}
			for _, source in ipairs(entry.sources) do
				list[#list + 1] = source.name
			end
			return list
		end
		assert.are.same({ "Posadero", "Bandido" }, names(here))
		assert.are.same({ "Tabernero", "Caja de las bolsas" }, names(others))
		assert.is_nil(here.subtitle) -- not marked as zones: left as it was
		local marked = { name = "Lobo", subtitle = "Raro · Forjaz, Ciudad de Ventormenta", subtitleZones = true,
			subtitlePrefix = "Raro", areas = { { mapID = 1455, points = { 0.5, 0.5 } },
				{ mapID = 1453, points = { 0.2, 0.5 } } } }
		local wolfHere, wolfOthers = ns.Results.SplitByMap(marked, 1455)
		assert.are.equal("Raro · Forjaz", wolfHere.subtitle)
		assert.are.equal("Raro · Ciudad de Ventormenta", wolfOthers.subtitle)
	end)

	it("folds a result with named points and unfolds them by name, in their order", function()
		StubGlobals({
			UnitPosition = function() return 0, 0, 0, 0 end,
			CreateVector2D = function(x, y) return { x = x, y = y } end,
		})
		_G.C_Map.GetWorldPosFromMapPos = function(_, pos)
			return 0, { GetXY = function() return pos.x * 100, 0 end }
		end
		MapScoutAPI:RegisterProvider("bridge", { name = "Bridge" }):SetEntries({
			{ id = "r1", name = "Ruta de Forjaz", subtitle = "3 paradas", mapID = 1455, x = 0.9, y = 0.5,
				points = {
					{ name = "Banco", subtitle = "Ruta de Forjaz · 1/3", mapID = 1455, x = 0.9, y = 0.5 },
					{ name = "Buzón", subtitle = "Ruta de Forjaz · 2/3", mapID = 1455, x = 0.1, y = 0.5 },
					{ name = "Herrero", subtitle = "Ruta de Forjaz · 3/3", mapID = 1455, x = 0.4, y = 0.5 },
				} },
		})
		search("ruta de forjaz")
		local group = ns.Results.lines[2]
		assert.are.equal("Ruta de Forjaz", group.text)
		assert.are.equal("3 paradas", group.subtitle) -- no "3 spots": not places it may be at
		assert.is_true(group.group)

		ns.Results.ToggleGroup(group)
		assert.are.equal(5, #ns.Results.lines)
		local names, subtitles = {}, {}
		for i = 3, 5 do
			names[#names + 1] = ns.Results.lines[i].text
			subtitles[#subtitles + 1] = ns.Results.lines[i].subtitle
		end
		assert.are.same({ "Banco", "Buzón", "Herrero" }, names) -- the route's order, not the nearest first
		assert.are.same({ "Ruta de Forjaz · 1/3", "Ruta de Forjaz · 2/3", "Ruta de Forjaz · 3/3" }, subtitles)
		local stop = ns.Results.lines[4]
		assert.are.equal("10 yd", stop.distance)
		assert.are.equal("Buzón", stop.result.item.entry.name)
		assert.is_nil(stop.result.item.entry.points) -- each one is a single place
		assert.are.equal(group.result, stop.result.parent)
	end)

	it("starts a group unfolded when its entry asks, and folds it when the player does", function()
		MapScoutAPI:RegisterProvider("bridge", { name = "Bridge" }):SetEntries({
			{ id = "r1", name = "Ruta de Forjaz", mapID = 1455, x = 0.9, y = 0.5, unfolded = true,
				points = {
					{ id = "s1:7", name = "Banco", mapID = 1455, x = 0.9, y = 0.5 },
					{ name = "Buzón", mapID = 1455, x = 0.1, y = 0.5 },
				} },
		})
		search("ruta de forjaz")
		assert.are.equal(4, #ns.Results.lines) -- the group and its two stops
		assert.are.equal("Banco", ns.Results.lines[3].text)
		assert.are.equal("s1:7", ns.Results.lines[3].result.item.entry.id) -- the provider's own id
		ns.Results.ToggleGroup(ns.Results.lines[2])
		assert.are.equal(2, #ns.Results.lines)
		search("ruta de forjaz") -- the same search again (the map moved): still folded
		assert.are.equal(2, #ns.Results.lines)
		search("ruta de forja") -- a new search: unfolded again
		assert.are.equal(4, #ns.Results.lines)
	end)

	it("lists the middle of each area of a creature", function()
		local points = ns.Results.PointsOf({ areas = {
			{ mapID = 1, points = { 0.1, 0.1, 0.3, 0.1, 0.2, 0.4 } },
			{ mapID = 2, points = { 0.5, 0.5 } },
		} })
		assert.are.equal(2, #points)
		assert.is_true(math.abs(points[1].x - 0.2) < 1e-9)
		assert.is_true(math.abs(points[1].y - 0.2) < 1e-9)
		assert.are.same({ mapID = 2, x = 0.5, y = 0.5 }, points[2])
		assert.are.same({}, ns.Results.PointsOf({ mapID = 1, x = 0.5, y = 0.5 }))
	end)

	describe("a click outside", function()
		local box

		before_each(function()
			box = ns.SearchBar.box
			box:SetFocus()
			search("buzon")
			assert.is_true(ns.Results.frame:IsShown())
		end)

		it("closes the list and leaves the box, keeping the text", function()
			frame:Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
			assert.is_false(ns.Results.frame:IsShown())
			assert.is_false(box:HasFocus())
			assert.are.equal("buzon", box:GetText())
			assert.is_nil(frame.events.GLOBAL_MOUSE_DOWN) -- not watched while closed
		end)

		it("does nothing on the list or on the box", function()
			ns.Results.frame.IsMouseOver = function() return true end
			frame:Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
			assert.is_true(ns.Results.frame:IsShown())
			ns.Results.frame.IsMouseOver = function() return false end
			box.IsMouseOver = function() return true end
			frame:Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
			assert.is_true(ns.Results.frame:IsShown())
		end)

		it("keeps it closed when the map changes, until the box is used again", function()
			frame:Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
			map.mapID = 1453
			map:OnMapChanged() -- e.g. a pin of the map was clicked
			assert.is_false(ns.Results.frame:IsShown())
			box:Run("OnEditFocusGained")
			assert.is_true(ns.Results.frame:IsShown())
			assert.are.equal("zone: In Ciudad de Ventormenta", ns.Results.lines[1].kind .. ": " .. ns.Results.lines[1].text)
		end)

		it("keeps it closed when a provider finishes building, until the box is used again", function()
			frame:Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
			MapScoutAPI:RegisterProvider("late", { name = "Late" }):SetEntries({
				{ id = 1, name = "Buzón tardío", mapID = 1455, x = 0.5, y = 0.5 },
			})
			RunTimers() -- the search runs again by itself...
			assert.is_false(ns.Results.frame:IsShown()) -- ...but doesn't open the list
			box:Run("OnEditFocusGained")
			assert.is_true(ns.Results.frame:IsShown())
		end)

		it("refreshes the list in use when a provider finishes building", function()
			MapScoutAPI:RegisterProvider("late", { name = "Late" }):SetEntries({
				{ id = 1, name = "Buzón tardío", mapID = 1455, x = 0.5, y = 0.5 },
			})
			RunTimers()
			assert.is_true(ns.Results.frame:IsShown())
			local found = false
			for _, line in ipairs(ns.Results.lines) do
				found = found or line.text == "Buzón tardío"
			end
			assert.is_true(found)
		end)

		it("a typed search pending stays one that opens the list", function()
			frame:Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
			box:SetText("buzon de")
			box:Run("OnTextChanged", true) -- typed (the box may have lost the focus before the pause ends)
			MapScoutAPI:RegisterProvider("late", { name = "Late" }):SetEntries({})
			RunTimers()
			assert.is_true(ns.Results.frame:IsShown())
		end)

		it("searches again when the map changes with the list open", function()
			map.mapID = 1453
			map:OnMapChanged()
			assert.is_true(ns.Results.frame:IsShown())
			assert.are.equal("In Ciudad de Ventormenta", ns.Results.lines[1].text)
		end)
	end)

	describe("in the side panel (#410)", function()
		local body, details

		before_each(function()
			body = CreateFrame("Frame")
			body:SetSize(330, 400)
			details = false
			ns.SidePanel = {
				Body = function() return body end,
				Top = function() return CreateFrame("Frame") end,
				SearchPlace = function() return "panel" end,
				IsShowingDetails = function() return details end,
				ResultsChanged = function() end,
			}
			ns.SearchBar.Layout()
		end)

		it("fills the panel under the box, with no row cap", function()
			search("buzon")
			local list = ns.Results.frame
			assert.is_true(list:IsShown())
			assert.are.same({ "TOPLEFT", body, "TOPLEFT" }, list.points[1])
			assert.are.equal(330, list.width)
			assert.are.equal(400, list.height)
		end)

		it("stays open on a click elsewhere, only leaving the box", function()
			local box = ns.SearchBar.box
			box:SetFocus()
			search("buzon")
			frame:Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
			assert.is_true(ns.Results.frame:IsShown())
			assert.is_false(box:HasFocus())
		end)

		it("steps aside for a result's details and comes back as it was", function()
			search("buzon")
			ns.Results.Move(1)
			ns.Results.Move(1)
			local selected = ns.Results.selected
			details = true
			ns.Results.Suspend()
			assert.is_false(ns.Results.frame:IsShown())
			ns.SearchBar.Search(true) -- a quiet search meanwhile: the details stay
			assert.is_false(ns.Results.frame:IsShown())
			details = false
			ns.Results.Resume()
			assert.is_true(ns.Results.frame:IsShown())
			assert.are.equal(selected, ns.Results.selected)
		end)
	end)

	it("shows a hint when nothing matches, and nothing for an empty search", function()
		assert.are.same({ "empty: No results", "hint: Try @ or coordinates (45 67)" },
			search("zzzz"))
		assert.are.same({}, search(""))
		assert.is_false(ns.Results.frame:IsShown())
	end)

	it("suggests a close word when nothing matches; clicking it or Enter searches it", function()
		assert.are.same({ "empty: No results", "didyoumean: Did you mean «museo»?", "hint: Try @ or coordinates (45 67)" },
			search("muzeo"))
		local row
		for _, f in ipairs(FakeFrames) do
			if f.type == "Button" and f.index and f:IsShown() and type(rawget(f, "line")) == "table" and f.line.kind == "didyoumean" then
				row = f
			end
		end
		assert.is_not_nil(row)
		row:GetScript("OnClick")(row)
		assert.are.equal("museo", ns.SearchBar.box:GetText())
		assert.are.equal("result", ns.Results.lines[#ns.Results.lines].kind)
		search("muzeo")
		ns.SearchBar.box:GetScript("OnEnterPressed")(ns.SearchBar.box)
		assert.are.equal("museo", ns.SearchBar.box:GetText())
	end)

	it("reuses its rows between searches", function()
		search("buzon")
		local created = ns.Results.RowCount()
		search("kharanos")
		search("buzon")
		assert.are.equal(created, ns.Results.RowCount())
		assert.is_true(ns.Results.frame:IsShown())
	end)

	it("only gives rows to the lines in view, and reuses them while scrolling", function()
		local many = {}
		for i = 1, 200 do
			many[i] = { id = i, name = "Posada " .. i, mapID = 1455, x = 0.5, y = 0.5 }
		end
		MapScoutAPI:RegisterProvider("inns", { name = "Inns" }):SetEntries(many)
		search("posada", false, true)
		local lines = #ns.Results.lines
		assert.is_true(lines > 40)
		local created = ns.Results.RowCount()
		assert.is_true(created <= ns.Results.MAX_VISIBLE_ROWS + 2, "rows: " .. created)
		local function shown()
			local list = {}
			for _, f in ipairs(FakeFrames) do
				if f.type == "Button" and f.index and f:IsShown() and rawget(f, "line") then
					list[#list + 1] = f.line
				end
			end
			return list
		end
		assert.are.equal(ns.Results.lines[1], shown()[1]) -- the top: "In Forjaz"
		-- scrolled to the bottom: the last line has a row, no new frames
		ns.Results.scroll:Run("OnVerticalScroll", 10000)
		local last, found = ns.Results.lines[lines], false
		for _, line in ipairs(shown()) do
			found = found or line == last
		end
		assert.is_true(found)
		for i = 1, 100 do
			search(i % 2 == 0 and "posada" or "posada 1")
			ns.Results.scroll:Run("OnVerticalScroll", i * 37)
		end
		assert.are.equal(created, ns.Results.RowCount())
	end)

	it("shows the scroll bar only when the list doesn't fit", function()
		local bar = CreateFrame("Slider")
		ns.Results.scroll.ScrollBar = bar
		search("buzon", true) -- 6 lines (its continents folded): fits
		assert.is_false(ns.Results.overflows)
		assert.is_false(bar:IsShown())
		local many = {}
		for i = 1, 30 do
			many[i] = { id = i, name = "Posada " .. i, mapID = 1455, x = 0.5, y = 0.5 }
		end
		MapScoutAPI:RegisterProvider("inns", { name = "Inns" }):SetEntries(many)
		search("posada", false, true)
		assert.is_true(ns.Results.overflows)
		assert.is_true(bar:IsShown())
		ns.Results.scroll:Run("OnScrollRangeChanged") -- the template showing it again
		search("kharanos")
		ns.Results.scroll:Run("OnScrollRangeChanged")
		assert.is_false(bar:IsShown())
	end)

	it("hides with the map", function()
		search("buzon")
		map:Hide()
		assert.is_false(ns.Results.frame:IsShown())
	end)
end)

describe("UI/Results.lua hover", function()
	it("previews the place and shows a tooltip on result rows only", function()
		ResetWoW()
		local MAPS = dofile("spec/fixtures/maps.lua")
		StubGlobals({
			C_Map = { GetMapInfo = function(id) return MAPS[id] end },
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
		})
		local map = CreateFrame("Frame", "WorldMapFrame")
		map.ScrollContainer = CreateFrame("Frame", nil, map)
		function map:GetMapID() return 1455 end
		StubGlobals({ WorldMapFrame = map })
		local before = #FakeFrames
		local ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua",
			"Search/Query.lua", "Search/Suggest.lua", "Search/Index.lua", "Search/Engine.lua", "UI/Map.lua", "UI/SearchBar.lua", "UI/Preview.lua",
			"UI/Results.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		MapScoutAPI:RegisterProvider("p", { name = "P" }):SetEntries({
			{ id = 1, name = "Buzón de Forjaz", mapID = 1455, x = 0.3, y = 0.6, origin = "mapscout" },
		})
		local shown, hidden = {}, 0
		ns.Preview.Show = function(place) shown[#shown + 1] = place.name end
		ns.Preview.Hide = function() hidden = hidden + 1 end
		ns.SearchBar.box:SetText("buzon")
		ns.SearchBar.Search()
		-- the header row ("In Forjaz") is first, the result second
		local rows = {}
		for _, f in ipairs(FakeFrames) do
			if f.type == "Button" and f.index then
				rows[f.index] = f
			end
		end
		rows[1]:Run("OnEnter")
		assert.are.same({}, shown) -- a header: nothing
		rows[2]:Run("OnEnter")
		assert.are.same({ "Buzón de Forjaz" }, shown)
		assert.are.equal("Buzón de Forjaz", GameTooltip:GetText())
		local lines = rawget(GameTooltip, "lines")
		assert.are.equal("Source: MapScout", lines[#lines]) -- below the hints too (#412)
		rows[2]:Run("OnLeave")
		assert.is_true(hidden >= 1)
	end)
end)

describe("UI/Results.lua live distances", function()
	local ns, map, px

	before_each(function()
		ResetWoW()
		local MAPS = dofile("spec/fixtures/maps.lua")
		px = 0
		StubGlobals({
			C_Map = {
				GetMapInfo = function(id) return MAPS[id] end,
				GetWorldPosFromMapPos = function(_, pos) return 0, { GetXY = function() return pos.x * 100, 0 end } end,
			},
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
			UnitPosition = function() return px, 0, 0, 0 end,
			CreateVector2D = function(x, y) return { x = x, y = y } end,
		})
		map = CreateFrame("Frame", "WorldMapFrame")
		map.ScrollContainer = CreateFrame("Frame", nil, map)
		function map:GetMapID() return 1455 end
		StubGlobals({ WorldMapFrame = map })
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua",
			"Search/Query.lua", "Search/Suggest.lua", "Search/Index.lua", "Search/Engine.lua", "UI/Map.lua", "UI/SearchBar.lua", "UI/Preview.lua",
			"UI/Results.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		MapScoutAPI:RegisterProvider("p", { name = "P" }):SetEntries({
			{ id = 1, name = "Buzón de Forjaz", mapID = 1455, x = 0.5, y = 0.5 }, -- 50 yards east of x = 0
			{ id = 2, name = "Buzón lejano", mapID = 1453, x = 0.5, y = 0.5 },
		})
		ns.SearchBar.box:SetText("buzon")
		ns.SearchBar.Search()
	end)

	local function distance()
		return ns.Results.lines[2].distance -- the first result, after "In Forjaz"
	end

	it("follows the player while the list is open", function()
		assert.are.equal("50 yd", distance())
		assert.is_true(ns.Results.IsFollowingDistances())
		px = 20
		RunTimers()
		assert.are.equal("30 yd", distance())
	end)

	it("does nothing while the player stands still", function()
		assert.is_false(ns.Results.UpdateDistances())
		px = 0.5 -- less than a yard
		assert.is_false(ns.Results.UpdateDistances())
	end)

	it("stops when the list closes", function()
		ns.Results.Hide()
		assert.is_false(ns.Results.IsFollowingDistances())
		px = 20
		RunTimers()
		assert.are.equal("50 yd", distance()) -- not worked out again
	end)

	it("doesn't start without distances to follow", function()
		ns.SearchBar.box:SetText("lejano")
		ns.SearchBar.Search()
		assert.is_false(ns.Results.IsFollowingDistances())
	end)
end)
