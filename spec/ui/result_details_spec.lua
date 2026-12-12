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
			local places = { [1429] = { name = "Bosque de Elwynn", zoneName = "Bosque de Elwynn", continentName = "Reinos del Este" },
				[1420] = { name = "Claros de Tirisfal", zoneName = "Claros de Tirisfal", continentName = "Reinos del Este" } }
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
		assert.are.same({ "Bosque de Elwynn › Reinos del Este", "Claros de Tirisfal › Reinos del Este" }, card.zones)
		assert.are.equal(ns.L.PREVIEW_AREAS, card.zoneNote)
		assert.are.same({}, card.sections)
		assert.is_nil(card.origin)
	end)

	it("gives a point its zone and coordinates, and the provider's lines", function()
		local bank = result({ name = "Banco", subtitlePrefix = false, subtitle = "Servicio", areas = false,
			details = { "Abre de día" }, moreTooltip = function(tooltip) tooltip:AddLine("Lo tienes") end }, "services")
		local card = ns.ResultDetails.Build(bank)
		assert.are.equal("Servicio", card.what)
		assert.is_nil(card.kills) -- only creatures
		assert.are.same({ "Bosque de Elwynn › Reinos del Este" }, card.zones)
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
			{ text = "Trampero Defias · Bosque de Elwynn", search = "Trampero Defias" },
			{ text = "Kobold", search = "Kobold" },
			{ text = "Show 1 more", more = true },
		}, card.sections[1].lines)
		assert.are.equal(3, #ns.ResultDetails.Build(item, { allSources = true }).sections[1].lines)
	end)

	it("lists the quests of the log that ask to kill a creature", function()
		objectives = { { "Trampero Defias", "12:1" }, { "Trampero Defias", "12:2" }, { "Kobold", "60:1" } }
		local card = ns.ResultDetails.Build(result())
		assert.are.equal("Quests in your log that ask for it", card.sections[1].title)
		assert.are.same({ "Las Milicias del Pueblo" }, card.sections[1].lines)
		-- not for what isn't a creature
		assert.are.same({}, ns.ResultDetails.Build(result({}, "services")).sections)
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

	it("opens a creature source's own card, else the source as it is", function()
		local ivar = { key = "creatures:3896", provider = "creatures", entry = { id = 3896, name = "Ivar el Hediondo" } }
		ns.Index = { Find = function(key) return key == "creatures:3896" and ivar or nil end }
		local function source(id, kind)
			return { item = { entry = { id = id, kind = kind, name = "Ivar el Hediondo" }, provider = "items" },
				parent = result({}, "items") }
		end
		assert.are.equal(ivar, ns.ResultDetails.Resolve(source("3076:npc:3896", "npc")).item)
		local unknown = source("3076:npc:1", "npc")
		assert.are.equal(unknown, ns.ResultDetails.Resolve(unknown)) -- not found: as it is
		local vendor = source("vendor:3896", "vendor")
		assert.are.equal(vendor, ns.ResultDetails.Resolve(vendor)) -- only creatures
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
end)
