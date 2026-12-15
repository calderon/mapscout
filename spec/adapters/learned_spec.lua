-- Adapters/Learned.lua: what the contribution mode saves, in the player's searches
describe("Adapters/Learned.lua", function()
	local ns, given, on, listen, change
	local MAPS = dofile("spec/fixtures/maps.lua")

	local DATA = {
		npcs = {
			[198] = { id = 198, name = "Khelden Bremen", services = { trainer = true }, title = "Instructor de magos",
				faction = "Alliance", map = 1455, x = 0.2, y = 0.3 },
			[2455] = { id = 2455, services = { bank = true }, faction = "Alliance", map = 1455, x = 0.35, y = 0.6 },
			[5520] = { id = 5520, services = { vendor = true, repair = true }, faction = "Horde", map = 1455, x = 0.5,
				y = 0.5 },
			[1234] = { id = 1234, services = { trainer = true }, map = 1455, x = 0.1, y = 0.1 }, -- not a service
		},
		objects = {
			["mailbox:1455:300:400"] = { service = "mailbox", map = 1455, x = 0.3, y = 0.4 },
			["meetingstone:1436:500:500"] = { service = "meetingstone", map = 1436, x = 0.5, y = 0.5, activities = { 799 } },
		},
		graveyards = { ["death:1429:400:500"] = { map = 1429, x = 0.4, y = 0.5, how = "death" } },
		opened = { ["19019:1436:265:727"] = { object = 19019, map = 1436, x = 0.2653, y = 0.7276 } },
		quests = {
			[831] = { id = 831, title = "Informa a Orgnil", locale = "esES", level = 7,
				givers = { ["npc:3142"] = { kind = "npc", id = 3142, name = "Orgnil", seen = { { 1411, 0.523, 0.431 } } } } },
			[832] = { id = 832, title = "Oscuras tormentas", level = 9 }, -- read from the log: no giver
		},
		entrances = {
			["48:1440:140:140"] = { instance = 48, map = 1440, x = 0.14, y = 0.14, name = "Cavernas de Brazanegra" },
		},
	}

	before_each(function()
		ResetWoW()
		given, on = {}, true
		StubGlobals({
			GetLocale = function() return "esES" end,
			UnitFactionGroup = function() return "Alliance" end,
			C_Map = { GetMapInfo = function(id) return MAPS[id] end },
		})
		ns = LoadAddonFile("Core/Init.lua")
		ns.db = { contribution = DATA }
		ns.Contribute = {
			IsOn = function() return on end,
			Listen = function(fn) listen = fn end,
			OnChange = function(fn) change = fn end,
		}
		local function sink(name)
			return function(source, entries) given[name] = { source = source, entries = entries } end
		end
		ns.Registry = { Get = function() return nil end, Listen = function() end }
		ns.Packs = { Get = function() return nil end }
		LoadAddonFile("Core/Util.lua", ns)
		LoadAddonFile("Locales/enUS.lua", ns)
		ns.Services = { SetExtra = sink("services"), Entries = function(data)
			local list = {}
			for mapID, rows in pairs(data.maps) do
				for i, row in ipairs(rows) do
					list[#list + 1] = { id = ("%s:%d:%d"):format(row[1], mapID, i), side = row[4] }
				end
			end
			table.sort(list, function(a, b) return a.id < b.id end)
			return list
		end }
		ns.SpiritHealers = { SetExtra = sink("healers"), Entries = function(data)
			local list = {}
			for mapID, rows in pairs(data.maps) do
				for i in ipairs(rows) do
					list[#list + 1] = { id = ("%d:%d"):format(mapID, i) }
				end
			end
			return list
		end }
		ns.MeetingStones = { SetExtra = sink("stones"), Entries = function(data)
			local list = {}
			for mapID, rows in pairs(data.maps) do
				for i, row in ipairs(rows) do
					list[#list + 1] = { id = ("%d:%d"):format(mapID, i), activities = row[4] }
				end
			end
			return list
		end }
		ns.Trainers = {
			WhatOf = function(title) return title == "Instructor de magos" and "class" or nil, "MAGE" end,
			Entries = function(data)
				local list = {}
				for mapID, rows in pairs(data.maps) do
					for i, row in ipairs(rows) do
						list[#list + 1] = { id = ("%s:%s:%d:%d"):format(row[1], row[2], mapID, i) }
					end
				end
				return list
			end,
			SetExtra = sink("trainers"),
			SetNames = sink("trainerNames"),
		}
		ns.Gathering = { SetOpened = sink("opened") }
		ns.Dungeons = { SetExtra = sink("entrances") }
		ns.KnownQuests = { SetOwn = sink("quests") }
		LoadAddonFile("Adapters/Learned.lua", ns)
	end)

	it("turns the kept NPCs and mailboxes into city services, the others left out", function()
		local data = ns.Learned.ServicesData(DATA)
		local kinds = {}
		for _, row in ipairs(data.maps[1455]) do
			kinds[#kinds + 1] = row[1] .. "/" .. row[4]
		end
		table.sort(kinds)
		assert.are.same({ "bank/Alliance", "mailbox/", "repair/Horde" }, kinds)
		assert.are.same({ { 4000, 5000 } }, ns.Learned.GraveyardsData(DATA).maps[1429])
		assert.are.same({ 799 }, ns.Learned.MeetingStonesData(DATA).maps[1436][1][4])
	end)

	it("hands each provider its results with ids of their own while contributing, and nothing when off", function()
		listen(true)
		assert.are.equal("learned", given.services.source)
		assert.are.equal(3, #given.services.entries)
		assert.matches("^learned:", given.services.entries[1].id)
		assert.are.equal(1, #given.healers.entries)
		assert.are.equal(1, #given.stones.entries)
		on = false
		listen(false)
		assert.is_nil(given.services.entries)
		assert.is_nil(given.healers.entries)
	end)

	it("hands trainers, opened objects and entrances to their providers (#401)", function()
		listen(true)
		assert.are.same({ "learned:class:MAGE:1455:1" }, { given.trainers.entries[1].id })
		assert.are.same({ kind = "class", what = "MAGE", mapID = 1455, x = 0.2, y = 0.3, name = "Khelden Bremen" },
			given.trainerNames.entries[1])
		assert.are.same({ { object = 19019, map = 1436, x = 0.2653, y = 0.7276, origin = "pending" } }, given.opened.entries)
		assert.are.same({ [48] = { map = 1440, x = 0.14, y = 0.14, origin = "pending" } }, given.entrances.entries)
		on = false
		listen(false)
		assert.is_nil(given.trainers.entries)
		assert.is_nil(given.opened.entries)
		assert.is_nil(given.entrances.entries)
	end)

	it("hands the quests the player saw to the known quests, placed at their giver (#519)", function()
		listen(true)
		assert.are.same({
			{ questID = 831, title = "Informa a Orgnil", locale = "esES", level = 7, mapID = 1411, x = 0.523, y = 0.431,
				origin = "pending" },
			{ questID = 832, title = "Oscuras tormentas", level = 9, origin = "pending" },
		}, given.quests.entries)
		on = false
		listen(false)
		assert.is_nil(given.quests.entries)
	end)

	it("tells what is sent from what isn't, and builds again when something is sent (#412)", function()
		listen(true)
		for _, entry in ipairs(given.services.entries) do
			assert.are.equal("pending", entry.origin)
		end
		local bank = DATA.npcs[2455]
		bank.sent = true
		given = {}
		change()
		RunTimers()
		local origins = {}
		for _, entry in ipairs(given.services.entries) do
			origins[entry.id] = entry.origin
		end
		bank.sent = nil
		assert.are.equal(3, #given.services.entries)
		assert.are.equal("learned", origins["learned:sent:bank:1455:1"]) -- an id of its own
		assert.are.equal("pending", origins["learned:mailbox:1455:2"])
	end)

	it("builds again a while after the records change, only when they did", function()
		listen(true)
		given = {}
		change()
		RunTimers()
		assert.is_nil(given.services) -- the same records: nothing to do
		DATA.graveyards["healer:1429:100:100"] = { map = 1429, x = 0.1, y = 0.1 }
		change()
		RunTimers()
		assert.are.equal(2, #given.healers.entries)
		DATA.graveyards["healer:1429:100:100"] = nil
	end)
end)
