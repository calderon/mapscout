-- API/Utilities.lua and the READY / PROVIDER_TOGGLED events
describe("API/Utilities.lua", function()
	local ns, frame, map, calls, combat, events
	local MAPS = dofile("spec/fixtures/maps.lua")

	local function load(login)
		ResetWoW()
		calls, combat, events = {}, false, {}
		StubGlobals({
			C_Map = {
				GetMapInfo = function(id) return MAPS[id] end,
				CanSetUserWaypointOnMap = function() return true end,
				SetUserWaypoint = function() end,
			},
			UiMapPoint = { CreateFromCoordinates = function(id, x, y) return { mapID = id, x = x, y = y } end },
			C_XMLUtil = { GetTemplateInfo = function() return { type = "EditBox" } end },
			InCombatLockdown = function() return combat end,
			OpenWorldMap = function(mapID)
				table.insert(calls, { "OpenWorldMap", mapID })
				map:Show()
			end,
		})
		map = CreateFrame("Frame", "WorldMapFrame")
		map.ScrollContainer = CreateFrame("Frame", nil, map)
		local canvas = CreateFrame("Frame", nil, map.ScrollContainer)
		map.mapID = 1453
		function map:GetMapID() return self.mapID end
		function map:SetMapID(id) self.mapID = id; table.insert(calls, { "SetMapID", id }) end
		function map:GetCanvas() return canvas end
		function map:OnMapChanged() end
		map:Hide()
		StubGlobals({ WorldMapFrame = map })
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua",
			"API/Callbacks.lua", "API/Utilities.lua", "Search/Query.lua", "Search/Suggest.lua", "Search/Index.lua",
			"Search/Engine.lua", "Search/Coordinates.lua", "UI/Map.lua", "UI/SearchBar.lua", "UI/Preview.lua",
			"UI/Results.lua", "UI/Suggestions.lua", "UI/Waypoint.lua" }) do
			LoadAddonFile(file, ns)
		end
		for _, event in ipairs({ "READY", "PROVIDER_TOGGLED", "RESULT_CHOSEN" }) do
			MapScoutAPI:RegisterCallback("Test", event, function(...)
				events[#events + 1] = { ... }
			end)
		end
		MapScoutAPI:RegisterProvider("p", { name = "P" }):SetEntries({
			{ id = 1, name = "Buzón de Forjaz", mapID = 1455, x = 0.3, y = 0.6 },
			{ id = 2, name = "Buzón de Ventormenta", mapID = 1453, x = 0.5, y = 0.5 },
		})
		frame:Fire("ADDON_LOADED", "MapScout")
		if login ~= false then
			frame:Fire("PLAYER_LOGIN")
		end
	end

	before_each(function()
		load()
	end)

	local function names(list)
		local out = {}
		for i, each in ipairs(list) do
			out[i] = each.name
		end
		return out
	end

	local function told(event)
		local out = {}
		for _, each in ipairs(events) do
			if each[1] == event then
				out[#out + 1] = each
			end
		end
		return out
	end

	it("READY is told once, at login, after the calls queued before it", function()
		local ready = told("READY")
		assert.are.equal(1, #ready)
		-- the provider registered before login was turned on without a PROVIDER_TOGGLED
		assert.are.equal(0, #told("PROVIDER_TOGGLED"))
	end)

	it("PROVIDER_TOGGLED tells when a provider is turned off and on", function()
		ns.Registry.SetEnabled("p", false)
		ns.Registry.SetEnabled("p", true)
		local toggled = told("PROVIDER_TOGGLED")
		assert.are.equal(2, #toggled)
		assert.same({ "PROVIDER_TOGGLED", "p", false }, toggled[1])
		assert.same({ "PROVIDER_TOGGLED", "p", true }, toggled[2])
	end)

	it("Search gives copies of the results, with provider and key", function()
		local results = MapScoutAPI:Search("buzon")
		assert.same({ "Buzón de Forjaz", "Buzón de Ventormenta" }, names(results))
		assert.are.equal("p", results[1].provider)
		assert.are.equal("p:1", results[1].key)
		results[1].name = "changed"
		assert.are.equal("Buzón de Forjaz", MapScoutAPI:Search("buzon")[1].name)
	end)

	it("Search puts the given map's results first, and keeps the player's toggles", function()
		local results = MapScoutAPI:Search("buzon", { mapID = 1453 })
		assert.same({ "Buzón de Ventormenta", "Buzón de Forjaz" }, names(results))
		assert.is_true(results[1].inZone)
		assert.is_nil(results[2].inZone)
		ns.Registry.SetEnabled("p", false)
		assert.same({}, MapScoutAPI:Search("buzon"))
	end)

	it("Search gives nothing before MapScout is ready", function()
		load(false)
		assert.same({}, MapScoutAPI:Search("buzon"))
	end)

	it("ShowResult opens the map on the result, without remembering it nor telling RESULT_CHOSEN", function()
		local result = MapScoutAPI:Search("forjaz")[1]
		assert.is_true(MapScoutAPI:ShowResult(result))
		assert.same({ "OpenWorldMap", 1455 }, calls[1])
		assert.are.equal(1455, map:GetMapID())
		assert.are.equal(0, #told("RESULT_CHOSEN"))
		assert.are.equal(0, #ns.Waypoint.History())
		assert.is_nil(rawget(MapScoutDB.frequency, "p:1"))
	end)

	it("ShowResult takes any place, and refuses what has none", function()
		assert.is_true(MapScoutAPI:ShowResult({ name = "Somewhere", mapID = 1455, x = 0.1, y = 0.2 }))
		assert.are.equal(1455, map:GetMapID())
		assert.is_false(MapScoutAPI:ShowResult({ name = "Nowhere" }))
		assert.is_false(MapScoutAPI:ShowResult("p:1"))
	end)

	it("ShowResult can't open the map in combat", function()
		combat = true
		assert.is_false(MapScoutAPI:ShowResult(MapScoutAPI:Search("forjaz")[1]))
		assert.are.equal(0, #calls)
		-- with the map already open, it goes there
		map:Show()
		assert.is_true(MapScoutAPI:ShowResult(MapScoutAPI:Search("forjaz")[1]))
	end)

	it("Open opens the map with the box focused and the text searched", function()
		assert.is_true(MapScoutAPI:Open("buzon"))
		assert.is_true(map:IsShown())
		local box = ns.SearchBar.box
		assert.are.equal("buzon", box:GetText())
		assert.is_true(box:HasFocus())
		assert.are.equal("buzon", ns.SearchBar.last.text)
	end)

	it("Open fails in combat with the map closed", function()
		combat = true
		assert.is_false(MapScoutAPI:Open("buzon"))
	end)

	it("ShowQuestDetails opens the map and then the quest's card", function()
		local shown = {}
		ns.QuestOpen = { ShowInMapScout = function(id) table.insert(shown, id) end }
		assert.is_true(MapScoutAPI:ShowQuestDetails(1131))
		assert.is_true(map:IsShown())
		assert.are.same({}, shown) -- once the map has laid out
		RunTimers()
		assert.are.same({ 1131 }, shown)
		-- with the map already open, at once
		assert.is_true(MapScoutAPI:ShowQuestDetails(2841))
		assert.are.same({ 1131, 2841 }, shown)
	end)

	it("ShowQuestDetails also goes to the quest's place, as a click on its result, when MapScout knows it", function()
		local order = {}
		ns.QuestOpen = { ShowInMapScout = function(id) table.insert(order, "card " .. id) end }
		local known = { item = { entry = { questID = 1131, mapID = 1441, x = 0.5, y = 0.6 } } }
		ns.ChatLinks = { QuestResult = function(id) return id == 1131 and known or nil end }
		local went
		ns.Waypoint.Go = function(result, _, opts)
			table.insert(order, "place")
			went = { result = result, quiet = opts and opts.quiet }
			return true
		end
		map:Show()
		assert.is_true(MapScoutAPI:ShowQuestDetails(1131))
		assert.are.same({ "place", "card 1131" }, order)
		assert.are.equal(known, went.result)
		assert.is_true(went.quiet) -- not remembered, RESULT_CHOSEN not told
		-- a quest MapScout has no place for: only its card
		order = {}
		assert.is_true(MapScoutAPI:ShowQuestDetails(2841))
		assert.are.same({ "card 2841" }, order)
	end)

	it("ShowQuestDetails refuses a bad ID, and can't open the map in combat", function()
		local shown = {}
		ns.QuestOpen = { ShowInMapScout = function(id) table.insert(shown, id) end }
		assert.is_false(MapScoutAPI:ShowQuestDetails("1131"))
		assert.is_false(MapScoutAPI:ShowQuestDetails(0))
		assert.is_false(MapScoutAPI:ShowQuestDetails(12.5))
		combat = true
		assert.is_false(MapScoutAPI:ShowQuestDetails(1131))
		RunTimers()
		assert.are.same({}, shown)
	end)

	it("QuestPlace gives where its result stands, the log brought up to date first", function()
		local refreshed = 0
		ns.Quests = { Refresh = function() refreshed = refreshed + 1 end }
		local known = { item = { entry = { questID = 1131, name = "Metaleador", mapID = 1441, x = 0.5, y = 0.6 } } }
		ns.ChatLinks = { QuestResult = function(id) return id == 1131 and known or nil end }
		assert.are.same({ mapID = 1441, x = 0.5, y = 0.6, name = "Metaleador" }, MapScoutAPI:QuestPlace(1131))
		assert.are.equal(1, refreshed)
		assert.is_nil(MapScoutAPI:QuestPlace(2841)) -- no place known
	end)

	it("QuestPlace gives the nearest place of a quest with many", function()
		local entry = { questID = 1131, name = "Lobos", spots = { { mapID = 1429, points = { 0.1, 0.1, 0.4, 0.4 } } } }
		ns.ChatLinks = { QuestResult = function() return { item = { entry = entry } } end }
		ns.PlayerMapPosition = function() return 1429, 0.45, 0.45 end
		ns.NearestSpot = function(lists, mapID, x, y)
			assert.are.equal(entry.spots, lists)
			assert.are.same({ 1429, 0.45, 0.45 }, { mapID, x, y })
			return 1429, 0.4, 0.4, 20
		end
		assert.are.same({ mapID = 1429, x = 0.4, y = 0.4, name = "Lobos" }, MapScoutAPI:QuestPlace(1131))
	end)

	it("DungeonQuests gives a dungeon's quests by its name, nil without a name or when none is known", function()
		local list = { { questID = 10, title = "Artificiales esenciales", level = 30 } }
		ns.KnownQuests = { InZone = function(name) return name == "Gnomeregan" and list or nil end }
		assert.are.equal(list, MapScoutAPI:DungeonQuests(90, "Gnomeregan"))
		assert.is_nil(MapScoutAPI:DungeonQuests(90, "Otra"))
		assert.is_nil(MapScoutAPI:DungeonQuests(90, nil))
	end)

	it("QuestHowToGet says the quests before it, else the item it starts from and who drops it (#756)", function()
		local asked = 0
		ns.Packs = { Get = function() return nil end }
		ns.QuestInfo = {
			Links = function(id) asked = asked + 1 return id == 95697 and { 95664 } or {} end,
			Get = function(id) return { title = id == 95664 and "Sabiduría ancestral" or "?" } end,
		}
		ns.Lookups = { Ask = function(question, id)
			if question == "questWho" and id == 95664 then
				return { givers = { { name = "Reliquia titánica", kind = "item", id = 700 } } }
			elseif question == "itemDroppedBy" and id == 700 then
				return { { name = "Guardián de piedra", id = 9 } }
			end
		end }
		assert.are.same({ after = { { questID = 95664, title = "Sabiduría ancestral" } } }, MapScoutAPI:QuestHowToGet(95697))
		assert.are.same({ item = { itemID = 700, name = "Reliquia titánica", from = { { name = "Guardián de piedra", id = 9 } } } },
			MapScoutAPI:QuestHowToGet(95664))
		assert.is_nil(MapScoutAPI:QuestHowToGet(12))
		local before = asked
		MapScoutAPI:QuestHowToGet(12) -- none is asked again: a connector may answer later
		assert.are.equal(before + 1, asked)
		before = asked
		MapScoutAPI:QuestHowToGet(95697) -- kept: not worked out again
		assert.are.equal(before, asked)
		assert.is_nil(MapScoutAPI:QuestHowToGet(0))
	end)

	it("QuestPlace refuses a bad ID", function()
		ns.ChatLinks = { QuestResult = function() error("not asked") end }
		assert.is_nil(MapScoutAPI:QuestPlace("1131"))
		assert.is_nil(MapScoutAPI:QuestPlace(0))
		assert.is_nil(MapScoutAPI:QuestPlace(12.5))
	end)
end)
