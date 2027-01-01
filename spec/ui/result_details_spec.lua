-- UI/ResultDetails.lua and API/Details.lua: the details card of any result (#137)
describe("UI/ResultDetails.lua", function()
	local ns, objectives, titles

	before_each(function()
		ResetWoW()
		objectives, titles = {}, { [12] = "Las Milicias del Pueblo" }
		StubGlobals({
			C_QuestLog = { GetTitleForQuestID = function(id) return titles[id] end },
			geterrorhandler = function() return function() end end, -- an addon's error is reported, quietly here
		})
		ns = LoadAddonFile("Core/Init.lua")
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "API/MapScoutAPI.lua", "API/Callbacks.lua",
			"API/Details.lua", "UI/Menu.lua", "UI/ResultDetails.lua" }) do
			LoadAddonFile(file, ns)
		end
		ns.MapPlace = function(mapID)
			local places = { [1429] = { name = "Bosque de Elwynn", zoneName = "Bosque de Elwynn", zoneID = 1429,
				continentName = "Reinos del Este", continentID = 1415 },
				[1420] = { name = "Claros de Tirisfal", zoneName = "Claros de Tirisfal", zoneID = 1420,
				continentName = "Reinos del Este", continentID = 1415 } }
			return places[mapID]
		end
		ns.Kills = { Of = function(npc) return npc == 116 and { count = 9 } or nil end,
			Text = function(entry) return entry and ("Killed: " .. entry.count) or nil end,
			KilledYouText = function(entry) return entry and "Killed you: 1" or nil end }
		ns.OriginText = function(entry) return entry.origin == "questiedb" and "QuestieDB" or nil end
		ns.Recorder = {
			KillObjectives = function() return objectives end,
			QuestsKilling = function(list, name)
				local found = {}
				for _, each in ipairs(list) do
					if each[1] == name then
						found[#found + 1] = each[2]
					end
				end
				return #found > 0 and found or nil
			end,
		}
	end)

	local function result(fields, provider)
		local entry = { id = 116, name = "Trampero Defias", subtitle = "Nivel 9 · Bosque de Elwynn", subtitlePrefix = "Nivel 9",
			mapID = 1429, x = 0.5, y = 0.5, areas = { { mapID = 1429, points = {} }, { mapID = 1420, points = {} },
			{ mapID = 1429, points = {} } } }
		for k, v in pairs(fields or {}) do
			entry[k] = v
		end
		return { item = { entry = entry, provider = provider or "creatures", key = "creatures:116" } }
	end

	it("starts with what it is (no zone), its kills and every zone it is in, without the distance", function()
		local card = ns.ResultDetails.Build(result())
		assert.are.equal("Trampero Defias", card.title)
		assert.are.equal("Nivel 9", card.what)
		assert.are.equal("Killed: 9", card.kills)
		assert.are.equal("Killed you: 1", card.killedYou) -- #458
		assert.are.same({ -- each a map a click opens
			{ zone = "Bosque de Elwynn", zoneID = 1429, continent = "Reinos del Este", continentID = 1415 },
			{ zone = "Claros de Tirisfal", zoneID = 1420, continent = "Reinos del Este", continentID = 1415 },
		}, card.zones)
		assert.is_nil(card.zoneNote) -- its zones say it
		assert.are.same({}, card.sections)
		assert.is_nil(card.origin)
	end)

	it("gives a point its zone and coordinates, and the provider's lines", function()
		local bank = result({ name = "Banco", subtitlePrefix = false, subtitle = "Servicio", areas = false,
			details = { "Abre de día" }, moreTooltip = function(tooltip) tooltip:AddLine("Lo tienes") end }, "services")
		local card = ns.ResultDetails.Build(bank)
		assert.are.equal("Servicio", card.what)
		assert.is_nil(card.kills) -- only creatures
		assert.are.same({ { zone = "Bosque de Elwynn", zoneID = 1429, continent = "Reinos del Este", continentID = 1415 } },
			card.zones)
		assert.are.equal(ns.L.PREVIEW_COORDS:format(50, 50), card.zoneNote)
		assert.are.same({ "Abre de día", "Lo tienes" }, card.notes)
	end)

	it("lists an item's sources, each searched for by a click, then 'Show N more'", function()
		ns.ResultDetails.MAX_SOURCES = 2
		local item = result({ name = "Lino", icon = 134400, sources = {
			{ name = "Trampero Defias", subtitle = "Bosque de Elwynn" }, { name = "Kobold" }, { name = "Murloc" },
		} }, "items")
		local card = ns.ResultDetails.Build(item)
		assert.are.equal(134400, card.icon)
		assert.are.same({}, card.zones) -- its sources say where it is
		assert.are.equal("Where to get it", card.sections[1].title)
		assert.are.same({
			{ text = "Trampero Defias", sub = "Bosque de Elwynn", search = "Trampero Defias" },
			{ text = "Kobold", search = "Kobold" },
			{ text = "Show 1 more", more = true },
		}, card.sections[1].lines)
		assert.are.equal(3, #ns.ResultDetails.Build(item, { allSources = true }).sections[1].lines)
	end)

	it("says how often each source drops it, those that drop it most first (#625)", function()
		local item = result({ name = "Lino", sources = {
			{ name = "Kobold" },
			{ name = "Trampero Defias", subtitle = "Nivel 9",
				rate = { text = "20 %", value = 0.2, note = "2 de 10", few = true } },
			{ name = "Murloc" },
			{ name = "Bandido", rate = { text = "40 %", value = 0.4, note = "4 de 10" } },
		} }, "items")
		assert.are.same({
			{ text = "Bandido", search = "Bandido", rate = "40 %", rateNote = "4 de 10" },
			{ text = "Trampero Defias", sub = "Nivel 9", search = "Trampero Defias", rate = "20 %",
				rateNote = "2 de 10", rateFew = true },
			{ text = "Kobold", search = "Kobold" },
			{ text = "Murloc", search = "Murloc" }, -- the rest in their order
		}, ns.ResultDetails.Build(item).sections[1].lines)
	end)

	it("says where to get an item: its auction price, then farming spots and sources in groups (#721, #768)", function()
		ns.Items = { AuctionSeen = function(days) return "visto hace " .. days .. " días" end }
		ns.ResultDetails.folded = {}
		local spot = { name = "Finca de Saldean", levels = { 9, 11 }, rate = { text = "36 %" }, mapID = 1429, x = 0.5, y = 0.5 }
		local sources = { { name = "Arpía Alabruja", levels = { 14, 15 }, rate = { text = "56 %", value = 0.56 } },
			{ name = "Un cofre", subtitle = "Objeto" } }
		local function difficulty(level) return level >= 15 and "verydifficult" or "difficult" end
		local lines = ns.ResultDetails.ItemWhereLines(sources, { spot }, { price = 20, days = 2 }, difficulty)
		assert.are.equal(ns.L.DETAILS_AUCTION .. "  |cff8a6a4avisto hace 2 días|r", lines[1].text)
		assert.are.equal(ns.ResultDetails.Coins(20), lines[1].rate)
		assert.are.same({ "farm", ns.L.DETAILS_FARM_GROUP:format(1) }, { lines[2].group, lines[2].text })
		assert.are.same({ "Finca de Saldean", spot, "36 %", { text = "9-11", color = ns.ResultDetails.LEVEL_INK.difficult } },
			{ lines[3].text, lines[3].place, lines[3].rate, lines[3].level })
		assert.are.same({ "sources", ns.L.DETAILS_ALL_SOURCES:format(2) }, { lines[4].group, lines[4].text })
		assert.are.same({ "Arpía Alabruja", "14-15", ns.ResultDetails.LEVEL_INK.verydifficult },
			{ lines[5].text, lines[5].level.text, lines[5].level.color })
		assert.are.same({ "Un cofre", "Objeto" }, { lines[6].text, lines[6].sub }) -- no level: what it is
		local sold = ns.ResultDetails.ItemWhereLines({ { name = "Tunkk", kind = "vendor", price = 90, title = "Peletería",
			subtitle = "Peletería · 90c" } }, {}, nil, difficulty)
		assert.are.same({ "Peletería", ns.ResultDetails.Coins(90) }, { sold[2].sub, sold[2].rate }) -- its price in coins
		assert.are.equal(6, #lines)
		assert.are.same({}, ns.ResultDetails.ItemWhereLines({}, {}, nil, difficulty))
		local opened, pinned
		StubGlobals({ WorldMapFrame = { GetMapID = function() return 947 end,
			SetMapID = function(_, id) opened = id end } })
		ns.Preview = { Pin = function(place) pinned = place end }
		ns.ResultDetails.GoToPlace(spot)
		assert.are.same({ 1429, spot }, { opened, pinned })
		ns.Items = nil
	end)

	it("lists each character's bags and bank, the current one first, and what they have in all (#768)", function()
		ns.Index = { Find = function(key) return key == "services:vendor:3366" and { key = key } or nil end }
		local opened
		local open = ns.ResultDetails.Open
		ns.ResultDetails.Open = function(r) opened = r.item.key end
		assert.is_true(ns.ResultDetails.OpenSource("2589:vendor:3366")) -- a source's own card (#768)
		assert.are.equal("services:vendor:3366", opened)
		assert.is_false(ns.ResultDetails.OpenSource("2589:npc:40")) -- not in the index: a search instead
		ns.ResultDetails.Open, ns.Index = open, nil
		local lines, total = ns.ResultDetails.ItemOwnerLines({
			{ name = "Iggy Fuegoeterno", bags = 17 },
			{ name = "Baron Sameddi", current = true, bank = 40 },
			{ name = "Nadie" },
		})
		assert.are.equal(57, total)
		assert.are.same({ ns.L.ITEMS_COUNT_ME:format("Baron Sameddi"), "Iggy Fuegoeterno" }, { lines[1].text, lines[2].text })
		assert.are.same({ bags = 0, bank = 40 }, lines[1].owner)
		assert.is_nil(lines[1].rate) -- its bags and bank drawn by the card, faded where it has none
	end)

	it("names an item in its quality's colour on the parchment, its icon with its border (#767)", function()
		local name, border = ns.ResultDetails.QualityName("Espada rara", 3)
		assert.are.equal("|cff0a3c8cEspada rara|r", name)
		assert.are.same({ 0, 0x70 / 255, 0xdd / 255 }, border)
		assert.are.equal("|cff241204Pan|r", (ns.ResultDetails.QualityName("Pan", nil))) -- unknown: as common
		assert.are.equal("|cff7a3200Legendaria|r", (ns.ResultDetails.QualityName("Legendaria", 5)))
	end)

	it("says how often a creature drops each item, when counted (#625)", function()
		StubGlobals({
			C_Item = {
				GetItemNameByID = function() return nil end,
				GetItemQualityByID = function() return 1 end,
				GetItemIconByID = function() return 133000 end,
				GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, 7 end,
			},
			ITEM_QUALITY_COLORS = { [1] = { hex = "|cffffffff" } },
		})
		ns.Packs = { IsBuilt = function() return true end, Get = function() return { items = {
			[2589] = { names = { esES = "Paño de lino" }, sources = { { "npc", 116, loots = 34, times = 15 } } },
			[884] = { names = { esES = "Pañuelo rojo" }, quests = { 12 },
				sources = { { "npc", 116, loots = 6, times = 2, onQuest = true } } },
			[50] = { names = { esES = "Otra" }, sources = { { "npc", 116 } } }, -- no count: nothing
		} } end }
		ns.Index = { Items = function() return {} end }
		ns.Items = { Rate = function(row)
			return row and row.loots and { text = row.times .. "/" .. row.loots .. (row.onQuest and " q" or "") } or nil
		end }
		local drops
		for _, section in ipairs(ns.ResultDetails.Build(result()).sections) do
			if section.title == ns.L.DETAILS_DROPS then
				drops = section.lines
			end
		end
		local texts = {}
		for i, line in ipairs(drops) do
			texts[i] = line.text .. " | " .. tostring(line.rate)
		end
		assert.are.same({ "|cff241204Pañuelo rojo|r | 2/6 q",
			"|cff241204Otra|r | nil", "|cff241204Paño de lino|r | 15/34" },
			texts)
	end)

	it("lists what drops inside a dungeon, those that drop most first (#733)", function()
		StubGlobals({
			C_Item = {
				GetItemNameByID = function() return nil end,
				GetItemQualityByID = function() return 1 end,
				GetItemIconByID = function() return 133000 end,
				GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, 7 end,
			},
			ITEM_QUALITY_COLORS = { [1] = { hex = "|cffffffff" } },
		})
		local DATA = { items = {
			[5504] = { names = { esES = "Carne de almeja ácida" }, sources = { { "instance", 48, loots = 75, times = 3 } } },
			[730] = { names = { esES = "Ojo de murloc" }, sources = { { "instance", 48, loots = 75, times = 15 } } },
			[2589] = { names = { esES = "Paño de lino" }, sources = { { "npc", 116 }, { "instance", 48 } } }, -- no count
			[7] = { names = { esES = "De otra" }, sources = { { "instance", 33, loots = 9, times = 9 } } },
		} }
		ns.Packs = { IsBuilt = function() return true end, Get = function() return DATA end }
		ns.Index = { Items = function() return {} end }
		ns.Items = {
			Rate = function(row) return row and row.loots and { text = row.times .. "/" .. row.loots, value = row.times / row.loots } or nil end,
			Inside = function(data, id)
				local found = {}
				for itemID, item in pairs(data.items) do
					for _, row in ipairs(item.sources) do
						if row[1] == "instance" and row[2] == id then
							found[itemID] = row
						end
					end
				end
				return found
			end,
		}
		local dungeon = result({ id = 48, instance = 48, name = "Cavernas de Brazanegra", areas = false }, "dungeons")
		local inside
		for _, section in ipairs(ns.ResultDetails.Build(dungeon).sections) do
			if section.title == ns.L.DETAILS_INSIDE then
				inside = section.lines
			end
		end
		local texts = {}
		for i, line in ipairs(inside) do
			texts[i] = line.text .. " | " .. tostring(line.rate)
		end
		assert.are.same({ "|cff241204Ojo de murloc|r | 15/75",
			"|cff241204Carne de almeja ácida|r | 3/75",
			"|cff241204Paño de lino|r | nil" }, texts)
	end)

	it("lists the quests of the log that ask to kill a creature", function()
		objectives = { { "Trampero Defias", "12:1" }, { "Trampero Defias", "12:2" }, { "Kobold", "60:1" } }
		local card = ns.ResultDetails.Build(result())
		assert.are.equal("Quests in your log that ask for it", card.sections[1].title)
		assert.are.same({ "Las Milicias del Pueblo" }, card.sections[1].lines)
		-- not for what isn't a creature
		assert.are.same({}, ns.ResultDetails.Build(result({}, "services")).sections)
	end)

	it("lists what a creature drops: ours and a connector's once, quest items first, then by name (#560)", function()
		local NAMES = { [2589] = "Paño de lino", [1] = "Gema", [3] = "Espada rara" }
		StubGlobals({
			C_Item = {
				GetItemNameByID = function(id) return NAMES[id] end,
				GetItemQualityByID = function(id) return ({ [2589] = 1, [1] = 2, [3] = 3, [884] = 1, [7] = 1 })[id] end,
				GetItemIconByID = function(id) return id == 8 and 134400 or 133000 end, -- 8: unknown to the client
				GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, id == 884 and 12 or 7 end,
				RequestLoadItemDataByID = function() end,
			},
			ITEM_QUALITY_COLORS = { [1] = { hex = "|cffffffff" }, [2] = { hex = "|cff1eff00" }, [3] = { hex = "|cff0070dd" } },
		})
		ns.Packs = { IsBuilt = function() return true end, Get = function() return { items = {
			[2589] = { names = { esES = "Paño de lino" }, sources = { { "npc", 116 }, { "npc", 40 } } },
			[884] = { names = { esES = "Pañuelo rojo" }, quests = { 12 }, sources = { { "npc", 116 } } },
			[50] = { names = { esES = "Otra" }, sources = { { "npc", 40 } } }, -- another creature's
		} } end }
		ns.Lookups = { Ask = function(name, npc)
			return name == "creatureDrops" and npc == 116 and { 2589, 1, 3, 7, 9, 8 } or nil -- 2589 already ours; 7, 9, 8: no name yet
		end }
		ns.Index = { Items = function(id) -- the search finds all but the sword; 7 and 8 by QuestieDB's name
			local list = {}
			for _, itemID in ipairs({ 2589, 884, 1, 7, 8, 50 }) do
				local name = ({ [1] = "Gem", [7] = "Ring" })[itemID] or NAMES[itemID] or ("Item " .. itemID)
				list[#list + 1] = { key = id .. ":" .. itemID, entry = { id = itemID, name = name } }
			end
			return list
		end }
		local learned = {}
		ns.Items = { Learn = function(id, name) -- the gem: QuestieDB's English name, the game's Spanish one
			learned[#learned + 1] = id .. "=" .. name
			return true
		end }
		local card = ns.ResultDetails.Build(result())
		local drops
		for _, section in ipairs(card.sections) do
			if section.title == ns.L.DETAILS_DROPS then
				drops = section.lines
			end
		end
		local texts = {}
		for i, line in ipairs(drops) do
			texts[i] = type(line) == "table" and line.text or line
		end
		assert.are.same({ "|cff241204Pañuelo rojo|r", "|cff0a3c8cEspada rara|r",
			"|cff14520fGema|r", "|cff241204Paño de lino|r",
			"|cff241204Ring|r" }, texts) -- 7 by the search's name meanwhile; 9: nobody names it; 8: the game knows no such item
		assert.are.equal("Item 884", drops[1].search) -- a click searches for it, by the search's name
		assert.is_nil(drops[2].search) -- the sword: the search doesn't find it, no click...
		assert.are.equal(3, drops[2].itemID) -- ...but its tooltip, as every drop's
		assert.are.equal("Gema", drops[3].search) -- the game's name, now the search's too
		assert.are.same({ "1=Gema" }, learned) -- not the pack's own names
		assert.is_true(ns.ResultDetails.waiting) -- drawn again when it comes
		assert.is_true(ns.ResultDetails.asked[7]) -- asked once
		assert.are.equal("Ring", drops[5].search)
		ns.ResultDetails.missing[7], ns.ResultDetails.missing[9] = true, true -- the game hasn't them
		ns.ResultDetails.waiting = nil -- as Render does
		card = ns.ResultDetails.Build(result())
		assert.is_nil(ns.ResultDetails.waiting) -- nothing left to wait for
		local last = card.sections[#card.sections].lines
		assert.are.equal(4, #last) -- the ring is gone: the game hasn't it, it can't drop here
	end)

	it("opens a creature's card from one of its points in the list (#561)", function()
		local boar = result()
		local point = { item = { provider = "creatures", key = boar.item.key,
			entry = { name = "Trampero Defias", mapID = 1429, x = 0.4, y = 0.3, subtitle = "40.0, 30.0" } }, parent = boar }
		assert.are.equal(boar, ns.ResultDetails.Resolve(point))
		local bank = { item = { provider = "services", entry = { name = "Banco" } }, parent = result(nil, "services") }
		assert.are.equal(bank, ns.ResultDetails.Resolve(bank)) -- another kind's point: its own
	end)

	describe("a service's or trainer's NPC (#594)", function()
		local SILVER = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"

		before_each(function()
			StubGlobals({
				C_Item = { GetItemNameByID = function(id) return ({ [159] = "Agua refrescante", [20557] = "Calabaza",
					[4540] = "Pan" })[id] end, GetItemQualityByID = function() return 1 end,
					GetItemIconByID = function() return 133000 end, GetItemInfoInstant = function(id) return id end,
					RequestLoadItemDataByID = function() end },
				C_Spell = { GetSpellName = function(id) return ({ [133] = "Bola de Fuego", [143] = "Bola de Fuego",
					[116] = "Descarga de Escarcha" })[id] end,
					GetSpellSubtext = function(id) return ({ [133] = "Rango 1", [143] = "Rango 2" })[id] end,
					GetSpellTexture = function() return 135812 end },
			})
			ns.Items = { VendorText = function(row) return row.price and (row.price .. "c") or nil end,
				HolidayText = function(_, holiday) return holiday and "Solo en Halloween" or nil end,
				Money = function(c) return math.floor(c / 100) .. SILVER end }
			ns.Index = { Items = function() return {} end }
			ns.Packs = { IsBuilt = function() return true end, Get = function(name)
				if name == "spells" then
					return { spells = {
						[133] = { trainers = { { 198, 1, 0, 100 } } },
						[143] = { trainers = { { 198, 6, 0, 900 }, { 5, 6, 0, 900 } } },
						[116] = { trainers = { { 5, 4, 0, 500 } } }, -- another trainer's
					} }
				end
				return { items = {
					[159] = { names = { esES = "Agua refrescante" }, sources = { { "vendor", 1247, price = 25 } } },
					[20557] = { names = { esES = "Calabaza" }, sources = { { "vendor", 1247, price = 10, holiday = 324 } } },
					[4540] = { names = { esES = "Pan" }, sources = { { "vendor", 9, price = 25 } } }, -- another vendor's
				} }
			end }
			ns.Lookups = { Ask = function(name, npc) return name == "npcSells" and npc == 77 and { 4540 } or nil end }
		end)

		local function texts(lines)
			local out = {}
			for i, line in ipairs(lines) do
				out[i] = line.text
			end
			return out
		end

		it("is the NPC a service or trainer is named after, or a creature's own", function()
			assert.are.equal(1247, ns.ResultDetails.NpcOf({ item = { provider = "services", entry = { npcID = 1247 } } }))
			assert.are.equal(116, ns.ResultDetails.NpcOf(result()))
			assert.is_nil(ns.ResultDetails.NpcOf({ item = { provider = "services", entry = { id = 1 } } }))
		end)

		it("lists what it sells in groups, each with its price in coins and its season below (#769)", function()
			ns.ResultDetails.folded = {}
			local lines = ns.ResultDetails.SellLines(1247)
			assert.are.same({ "Always available (2)", "|cff241204Agua refrescante|r", "|cff241204Calabaza|r" }, texts(lines))
			assert.are.equal("sell_always", lines[1].group)
			assert.are.equal(ns.ResultDetails.Coins(25), lines[2].rate)
			assert.are.equal("Solo en Halloween", lines[3].sub)
			assert.are.equal(159, lines[2].itemID) -- the game's tooltip
			assert.are.same({ "Always available (1)", "|cff241204Pan|r" }, texts(ns.ResultDetails.SellLines(77))) -- QuestieDB's
			assert.is_nil(ns.ResultDetails.SellLines(77)[2].rate) -- no price known
		end)

		it("writes a price in Daniel's coins (#769)", function()
			local text = ns.ResultDetails.Coins(25050)
			assert.matches("^2 |T.-moneda%-oro:14:14:0:0|t 50 |T.-moneda%-cobre:14:14:0:0|t$", text)
			assert.are.equal("", ns.ResultDetails.Coins(0))
		end)

		it("says what it doesn't know yet of a vendor, with a button while contributing is off (#769)", function()
			ns.Contribute = { IsOn = function() return false end }
			local line = ns.ResultDetails.UnknownLine("SELLS")
			assert.are.same({ unknown = true, text = ns.L.DETAILS_UNKNOWN_SELLS, sub = ns.L.DETAILS_UNKNOWN_SELLS_HOW,
				button = ns.L.DETAILS_CONTRIBUTE_ON }, line)
			ns.Contribute = { IsOn = function() return true end }
			assert.is_nil(ns.ResultDetails.UnknownLine("SELLS").button)
			ns.Contribute = nil
		end)

		it("says it is still loading while that data is being built (#620)", function()
			local built = false
			ns.Packs.IsBuilt = function() return built end
			ns.Registry = { IsWanted = function() return true end }
			local card = ns.ResultDetails.Build({ item = { provider = "services", entry = { name = "Trak'gen", npcID = 1247 } } })
			assert.is_true(card.loading)
			-- a vendor: only what it sells is awaited, not what it may teach
			assert.are.same({ { title = ns.L.DETAILS_SELLS, lines = { ns.L.RESULTS_LOADING } } }, card.sections)
			card = ns.ResultDetails.Build({ item = { provider = "trainers", entry = { name = "Zamja", npcID = 1247 } } })
			assert.are.same({ { title = ns.L.DETAILS_TEACHES, lines = { ns.L.RESULTS_LOADING } } }, card.sections)
			ns.Registry = { IsWanted = function(id) return id == "spells" end } -- items turned off: never coming
			card = ns.ResultDetails.Build({ item = { provider = "services", entry = { name = "Trak'gen", npcID = 1247 } } })
			assert.is_nil(card.loading)
			built = true
			card = ns.ResultDetails.Build({ item = { provider = "services", entry = { name = "Trak'gen", npcID = 1247 } } })
			assert.is_nil(card.loading)
			assert.are.equal(3, #card.sections[1].lines) -- its group and its two items
			-- a trainer we haven't recorded says so
			card = ns.ResultDetails.Build({ item = { provider = "trainers", entry = { name = "Zamja", npcID = 3399 } } })
			assert.are.same({ ns.L.DETAILS_TEACHES, ns.L.DETAILS_UNKNOWN_TEACHES }, { card.sections[1].title,
				card.sections[1].lines[1].text }) -- #770
		end)

		it("groups what it teaches: now (with all of it's cost), by level, known folded; rank beside, cost in coins (#770)", function()
			StubGlobals({ UnitLevel = function() return 3 end, IsPlayerSpell = function(id) return id == 133 end })
			ns.ResultDetails.folded = {}
			local lines = ns.ResultDetails.TeachLines(198)
			assert.are.equal(2, lines.count) -- its section's "2 spells"
			assert.are.same({ ns.L.DETAILS_TEACHES_AT:format(6):format(1), "Bola de Fuego  |cff8a6a4aRango 2|r",
				ns.L.DETAILS_TEACHES_KNOWN_ALL:format(1) }, texts(lines))
			assert.are.same({ 143, 135812, ns.ResultDetails.Coins(900) }, { lines[2].spellID, lines[2].icon, lines[2].rate })
			assert.are.same({ "teach_known", true }, { lines[3].group, lines[3].folded }) -- known: folded
			StubGlobals({ UnitLevel = function() return 10 end, IsPlayerSpell = function() return false end })
			lines = ns.ResultDetails.TeachLines(198)
			assert.are.same({ "teach_now", ns.ResultDetails.Coins(1000) },
				{ lines[1].group, lines[1].note }) -- both now: what all of it costs
			assert.are.same({ 133, "Bola de Fuego" }, { lines[2].spellID, lines[2].search })
		end)

		it("says a trainer of another class is, without prices", function()
			ns.Packs.Get = function()
				return { spells = { [139] = { classes = 16, trainers = { { 198, 8, 0, 200 } } } } }
			end
			StubGlobals({ C_Spell = { GetSpellName = function() return "Renovar" end },
				UnitClass = function() return "Guerrero", "WARRIOR", 1 end,
				GetClassInfo = function(id) return id == 5 and "Sacerdote" or "?" end })
			ns.ResultDetails.folded = {}
			local lines = ns.ResultDetails.TeachLines(198)
			assert.are.equal(ns.L.DETAILS_TEACHES_CLASS:format("Sacerdote"), lines[1])
			assert.is_nil(lines[3].rate)
			StubGlobals({ UnitClass = function() return "Sacerdote", "PRIEST", 5 end, UnitLevel = function() return 10 end })
			lines = ns.ResultDetails.TeachLines(198)
			assert.are.equal("teach_now", lines[1].group) -- theirs: no note
			assert.are.equal(ns.ResultDetails.Coins(200), lines[2].rate)
		end)

		it("knows a profession's ranks up to the highest the character has", function()
			local Knows = ns.ResultDetails.Knows
			local tailoring = { [197] = { name = "Costura", rank = 88, maxRank = 150 } }
			assert.is_true(Knows({ id = 1, tier = true, skill = 197, skillRank = 0 }, tailoring)) -- Apprentice
			assert.is_true(Knows({ id = 2, tier = true, skill = 197, skillRank = 50 }, tailoring)) -- Journeyman
			assert.is_false(Knows({ id = 3, tier = true, skill = 197, skillRank = 125 }, tailoring)) -- Expert
			assert.is_false(Knows({ id = 1, tier = true, skill = 197, skillRank = 0 }, {}))
			assert.is_false(Knows({ id = 4, skill = 197, skillRank = 0 }, tailoring)) -- a recipe, not a rank
			assert.is_true(Knows({ id = 5 }, {}, function(id) return id == 5 end))
		end)

		it("tells a class's spells by their class mask", function()
			assert.is_true(ns.ResultDetails.ForClass(16, 5))
			assert.is_false(ns.ResultDetails.ForClass(16, 1))
			assert.is_true(ns.ResultDetails.ForClass(1493, 1))
			assert.is_true(ns.ResultDetails.ForClass(nil, 1))
		end)

		it("says a recipe needs more of its profession", function()
			local NotYet = ns.ResultDetails.NotYet
			local recipe = { level = 0, skillRank = 125, skill = 197 }
			assert.are.equal(ns.L.DETAILS_TEACHES_SKILL:format("Costura", 125),
				NotYet(recipe, 30, { [197] = { name = "Costura", rank = 88 } }))
			assert.is_nil(NotYet(recipe, 30, { [197] = { name = "Costura", rank = 125 } }))
			assert.are.equal(ns.L.DETAILS_TEACHES_RANK:format(125), NotYet(recipe, 30, {}))
			assert.is_nil(NotYet({ level = 0, skillRank = 125 }, 30, {})) -- no profession known for it
			assert.is_nil(NotYet({ level = 10, skillRank = 0 }, 10, {}))
		end)

		it("reads the character's professions from the game", function()
			StubGlobals({ GetProfessions = function() return 1, nil, 3 end,
				GetProfessionInfo = function(i)
					if i == 1 then return "Costura", 0, 88, 150, 0, 0, 197 end
					return "Pesca", 0, 22, 75, 0, 0, 356
				end })
			assert.are.same({ [197] = { name = "Costura", rank = 88, maxRank = 150 },
				[356] = { name = "Pesca", rank = 22, maxRank = 75 } },
				ns.ResultDetails.Professions())
		end)

		it("gives a service's card its NPC's sections", function()
			local vendor = { item = { provider = "services", key = "services:1",
				entry = { id = 1, name = "Tabernero", npcID = 1247, mapID = 1429, x = 0.5, y = 0.5 } } }
			local headings = {}
			for i, section in ipairs(ns.ResultDetails.Build(vendor).sections) do
				headings[i] = section.title
			end
			assert.are.same({ ns.L.DETAILS_SELLS }, headings) -- no spells: no "Teaches"
		end)
	end)

	it("puts its camera at one scale for all, each time the model loads or shows (#599)", function()
		local scales, file = {}, 999
		local model = { SetCamDistanceScale = function(_, scale) scales[#scales + 1] = scale end,
			GetModelFileID = function() return file end }
		ns.ResultDetails.FitCamera(model)
		ns.ResultDetails.FitCamera(model)
		file = 123170 -- a centaur: farther, its own
		ns.ResultDetails.FitCamera(model)
		assert.are.same({ 1.5, 1.5, 2.4 }, scales)
	end)

	it("says where its data comes from", function()
		assert.are.equal("Source: QuestieDB", ns.ResultDetails.Build(result({ origin = "questiedb" })).origin)
	end)

	it("adds other addons' sections in their order, leaving out one that errors", function()
		MapScoutAPI:RegisterResultDetails("route", { title = "Bridge", order = 50, Lines = function(r)
			return { "En la ruta «" .. r.name .. "»", 7, "" } -- only text lines count
		end })
		MapScoutAPI:RegisterResultDetails("broken", { title = "Roto", Lines = function() error("boom") end })
		MapScoutAPI:RegisterResultDetails("other", { title = "Otro", order = 10, IsAvailable = function(r)
			return r.provider == "items"
		end, Lines = function() return { "no" } end })
		local card = ns.ResultDetails.Build(result())
		assert.are.equal(1, #card.sections)
		assert.are.equal("Bridge", card.sections[1].title)
		assert.are.same({ "En la ruta «Trampero Defias»" }, card.sections[1].lines)
		MapScoutAPI:UnregisterResultDetails("route")
		assert.are.same({}, ns.ResultDetails.Build(result()).sections)
	end)

	it("refuses a bad spec", function()
		assert.has_error(function() MapScoutAPI:RegisterResultDetails("x", { title = "X" }) end)
		assert.has_error(function() MapScoutAPI:RegisterResultDetails("", { title = "X", Lines = print }) end)
	end)

	it("opens a creature's or vendor's source's own card, else the source as it is", function()
		local ivar = { key = "creatures:3896", provider = "creatures", entry = { id = 3896, name = "Ivar el Hediondo" } }
		ns.Index = { Find = function(key) return key == "creatures:3896" and ivar or nil end }
		local function source(id, kind)
			return { item = { entry = { id = id, kind = kind, name = "Ivar el Hediondo" }, provider = "items" },
				parent = result({}, "items") }
		end
		assert.are.equal(ivar, ns.ResultDetails.Resolve(source("3076:npc:3896", "npc")).item)
		local unknown = source("3076:npc:1", "npc")
		assert.are.equal(unknown, ns.ResultDetails.Resolve(unknown)) -- not found: as it is
		assert.are.equal(ivar, ns.ResultDetails.Resolve(source("vendor:3896", "vendor")).item) -- its creature
		local borya = { key = "services:vendor:3364", provider = "services", entry = { npcID = 3364, name = "Borya" } }
		ns.Index = { Find = function(key) return key == "services:vendor:3364" and borya or nil end }
		assert.are.equal(borya, ns.ResultDetails.Resolve(source("10:vendor:3364", "vendor")).item) -- its service
		local object = source("10:object:5", "object")
		assert.are.equal(object, ns.ResultDetails.Resolve(object)) -- only creatures and vendors
	end)

	it("offers 'Show details' on every result but quests, which have their own", function()
		local function menu(r)
			local list = {}
			for i, each in ipairs(ns.Menu.For(r)) do
				list[i] = each.text
			end
			return list
		end
		assert.are.same({ "Show details" }, menu(result()))
		assert.are.same({}, menu(result({ questID = 8 })))
	end)

	-- what the game says now, for DungeonQuestGroups (#753)
	local function context(fields)
		local ctx = {
			inLog = function() return false end, complete = function() return false end,
			done = function() return false end, faction = "Horde",
			difficulty = function(level) return level >= 40 and "impossible" or "difficult" end,
		}
		for k, v in pairs(fields or {}) do
			ctx[k] = v
		end
		return ctx
	end

	local function setOf(ids)
		local set = {}
		for _, id in ipairs(ids) do
			set[id] = true
		end
		return function(id) return set[id] == true end
	end

	it("groups a dungeon's quests by state, each row with its line, the door's wing left out (#750, #753)", function()
		local list = {
			{ questID = 1, title = "Rescate de datos", level = 30 },
			{ questID = 2, title = "La gran traición", level = 35 },
			{ questID = 3, title = "Gnogaína", level = 27 },
			{ questID = 4, title = "The Mad King", level = 40 },
			{ questID = 5, title = "Engranajes esenciales", level = 30 },
			{ questID = 6, title = "¡Gnomer-yaaaaa!", level = 35, faction = "Alliance" },
			{ questID = 7, title = "La devolución del anillo", level = 34 },
			{ questID = 8, title = "Repetida", level = 30, repeatable = true },
		}
		local asked = {}
		ns.KnownQuests = { InZone = function(name)
			table.insert(asked, name)
			return name == "Gnomeregan" and list or nil
		end }
		local found = ns.ResultDetails.DungeonQuestGroups("Gnomeregan (Puerta)", context({
			inLog = setOf({ 1, 2 }), complete = setOf({ 1 }), done = setOf({ 5, 8 }),
			objective = function() return "Termochufe: 0/1" end,
			enderZone = function() return "Forjaz" end,
			giverZone = function(id) return id == 3 and "Forjaz" or nil end,
			blocked = function(id) return id == 7 and { reason = "prerequisite" } or nil end,
			before = function() return "Un anillo sucio" end,
		}))
		assert.are.same({ "Gnomeregan (Puerta)", "Gnomeregan" }, asked)
		local rows = {}
		for _, group in ipairs(found.groups) do
			for _, row in ipairs(group.rows) do
				rows[#rows + 1] = group.key .. " " .. row.state .. " " .. row.title .. (row.sub and (" | " .. row.sub) or "")
			end
		end
		assert.are.same({
			"ready ready Rescate de datos | Ready: back to Forjaz",
			"progress progress La gran traición | Termochufe: 0/1",
			"take take Gnogaína | Taken in Forjaz",
			"take repeat Repetida | Repeatable",
			"take locked La devolución del anillo | Before: Un anillo sucio",
			"take hard The Mad King | Demanding for your level",
			"done done Engranajes esenciales",
			"other other ¡Gnomer-yaaaaa! | Alliance only",
		}, rows)
		assert.are.same({ 1, 7 }, { found.done, found.total }) -- not counting the other side's
		ns.KnownQuests = nil
		assert.is_nil(ns.ResultDetails.DungeonQuestGroups("Gnomeregan", context()))
	end)

	it("shows the groups with their counts, folding done and not for you, each row opening its quest (#753)", function()
		ns.KnownQuests = { InZone = function() return {
			{ questID = 1, title = "En curso", level = 30 },
			{ questID = 2, title = "Hecha", level = 26 },
		} end }
		ns.ResultDetails.folded = {}
		local section = ns.ResultDetails.DungeonQuestSection("Gnomeregan", context({ inLog = setOf({ 1 }), done = setOf({ 2 }) }))
		assert.are.equal("1 of 2 done", section.note)
		assert.are.equal(0.5, section.progress)
		assert.are.same({ text = "In progress (1)", group = "progress", folded = false }, section.lines[1])
		assert.are.same({ "En curso", "In your log", "q1", ns.ResultDetails.QUEST_STATUS.progress, "30",
			ns.ResultDetails.LEVEL_INK.difficult }, { section.lines[2].text, section.lines[2].sub, section.lines[2].unfold,
			section.lines[2].status, section.lines[2].level.text, section.lines[2].level.color })
		assert.matches("mision%-en%-curso$", section.lines[2].status.image) -- Daniel's icon
		assert.are.same({ text = "Done (1)", group = "done", folded = true }, section.lines[3])
		assert.are.equal(3, #section.lines) -- the done one folded
		ns.ResultDetails.folded.done = false -- unfolded by the player
		assert.are.equal(4, #ns.ResultDetails.DungeonQuestSection("Gnomeregan", context({ inLog = setOf({ 1 }), done = setOf({ 2 }) })).lines)
		ns.KnownQuests = nil
	end)

	it("joins a chain of quests with the same title in one row, the part to do now saying it (#754)", function()
		ns.KnownQuests = { InZone = function() return {
			{ questID = 2951, title = "¡El Destellamatic 5200!", level = 30, hint = "Inserta un objeto sucio", next = 2952 },
			{ questID = 2952, title = "¡El Destellamatic 5200!", level = 30, hint = "Recoge el anillo" },
			{ questID = 2953, title = "El Destellamatic en acción", level = 30 },
			{ questID = 4603, title = "El Destellamatic en acción", level = 30 },
			{ questID = 4604, title = "El Destellamatic en acción", level = 30 },
			{ questID = 5, title = "Uno de la Alianza", level = 30, faction = "Alliance" },
			{ questID = 6, title = "Uno de la Alianza", level = 30 },
		} end }
		local ctx = context({ inLog = setOf({ 2951 }), objective = function() return "Objeto sucio: 0/1" end,
			prev = function(id) return id == 4604 and { 4603 } or {} end })
		local rows = {}
		for _, group in ipairs(ns.ResultDetails.DungeonQuestGroups("Gnomeregan", ctx).groups) do
			for _, row in ipairs(group.rows) do
				rows[#rows + 1] = row
			end
		end
		local chain, versions
		for _, row in ipairs(rows) do
			if row.title == "¡El Destellamatic 5200!" then
				chain = row
			elseif row.title == "El Destellamatic en acción" and row.versions then
				versions = row
			end
		end
		assert.are.same({ "progress", "Part 1 of 2 · Objeto sucio: 0/1", 2, 1 }, { chain.group, chain.sub, #chain.parts,
			chain.current })
		assert.are.equal("Part 1: in progress", ns.ResultDetails.PartLabel(chain, 1))
		assert.are.equal("Part 2: after part 1", ns.ResultDetails.PartLabel(chain, 2))
		-- 4603 then 4604 (by prev) is a chain; 2953 alone, nothing tells it apart from it: two rows
		local titled = 0
		for _, row in ipairs(rows) do
			titled = titled + (row.title == "El Destellamatic en acción" and 1 or 0)
		end
		assert.are.equal(2, titled)
		assert.is_nil(versions) -- one chain and one alone: no versions row
		-- the other side's version goes to "not for your character", the player's stays on its own
		local sides = {}
		for _, row in ipairs(rows) do
			if row.title == "Uno de la Alianza" then
				sides[#sides + 1] = row.group
			end
		end
		table.sort(sides)
		assert.are.same({ "other", "take" }, sides)
		ns.KnownQuests = nil
	end)

	it("joins quests that follow one another in one row, whatever their titles, versions in a step (#754)", function()
		ns.KnownQuests = { InZone = function() return {
			{ questID = 10, title = "Un anillo sucio", level = 34, hint = "Limpia el anillo" },
			{ questID = 11, title = "La devolución del anillo", level = 34, hint = "Devuélvelo" },
			{ questID = 20, title = "¡El Destellamatic 5200!", level = 30 },
			{ questID = 21, title = "¡El Destellamatic 5200!", level = 30 },
			{ questID = 22, title = "El Destellamatic en acción", level = 30 },
		} end }
		local ctx = context({
			prev = function(id) return ({ [11] = { 10 }, [22] = { 20, 21 } })[id] or {} end,
			blocked = function(id) return (id == 11 or id == 22) and { reason = "prerequisite" } or nil end,
			before = function(id) return id == 11 and "Un anillo sucio" or "¡El Destellamatic 5200!" end,
		})
		local rows = {}
		for _, group in ipairs(ns.ResultDetails.DungeonQuestGroups("Gnomeregan", ctx).groups) do
			for _, row in ipairs(group.rows) do
				rows[row.title] = row
			end
		end
		local ring = rows["Un anillo sucio"]
		assert.are.same({ "take", "Part 1 of 2", 2 }, { ring.group, ring.sub, #ring.parts }) -- no "Before:" in it
		assert.is_nil(rows["La devolución del anillo"]) -- its part 2
		assert.are.equal("Part 2: after part 1", ns.ResultDetails.PartLabel(ring, 2))
		-- two ways to part 2 (one per dirty item, in the game): one of them shown, the first
		local flash = rows["¡El Destellamatic 5200!"]
		assert.are.same({ 2, "Part 1 of 2", 20, 22 }, { #flash.parts, flash.sub, flash.parts[1].questID,
			flash.parts[2].questID })
		assert.are.equal("Part 1: to take", ns.ResultDetails.PartLabel(flash, 1))
		assert.are.equal("Part 2: after part 1", ns.ResultDetails.PartLabel(flash, 2))
		assert.is_nil(rows["El Destellamatic en acción"])
		ns.KnownQuests = nil
	end)

	it("puts in one row what nothing tells apart, unfolded what the one now asks, with no numbers (#754)", function()
		ns.KnownQuests = { InZone = function() return {
			{ questID = 7, title = "Igual", level = 30, hint = "Una" },
			{ questID = 8, title = "Igual", level = 30, hint = "Otra" },
			{ questID = 9, title = "Igual", level = 30 },
		} end }
		ns.ResultDetails.folded, ns.ResultDetails.unfolded = {}, { q7 = true }
		local section = ns.ResultDetails.DungeonQuestSection("Gnomeregan", context())
		assert.are.same({ "Igual", "3 versions", "q7", true }, { section.lines[2].text, section.lines[2].sub,
			section.lines[2].unfold, section.lines[2].open })
		assert.are.same({ part = true, plain = true, questID = 7, text = "Una" }, section.lines[3])
		assert.are.same({ { kind = "card", questID = 7 }, { kind = "share", questID = 7 } }, section.lines[4].buttons)
		assert.are.equal(4, #section.lines)
		ns.ResultDetails.unfolded = {}
		assert.are.equal(2, #ns.ResultDetails.DungeonQuestSection("Gnomeregan", context()).lines) -- folded: the row alone
		ns.KnownQuests = nil
	end)
end)
