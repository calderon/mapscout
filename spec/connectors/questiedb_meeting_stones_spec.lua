-- MapScout_QuestieDB/QuestieDBMeetingStones.lua: meeting stones from QuestieDB's objects
describe("MapScout_QuestieDB/QuestieDBMeetingStones.lua", function()
	local ns
	local q -- the connector's own namespace
	local MAPS = dofile("spec/fixtures/maps.lua")
	local AREAS = { [1537] = "Forjaz", [1] = "Dun Morogh" }
	local OBJECTS = {
		-- one stone at two places; an area without a map and a spawn without a place are skipped
		[178824] = { name = "Meeting Stone", spawns = { [1] = { { 46, 52 }, { 30, 70 } }, [1537] = { { -1, -1 } },
			[999] = { { 10, 10 } } } },
		[178825] = { name = "Roca de encuentro", spawns = { [1537] = { { 60, 40 } } } }, -- named in Spanish
		[2] = { name = "Mailbox", spawns = { [1537] = { { 30, 60 } } } },
		[3] = { name = "Meeting Stone" }, -- nowhere
	}

	-- our pack: the stone at 46, 52 (QuestieDB's is the same one), and a dungeon by the stone at 30, 70
	local OWN = { maps = { [1426] = { { "meetingstone", 4650, 5230, { 799 } } } },
		activities = { [799] = { enUS = "Deadmines", esES = "Minas de la Muerte" } } }
	local DUNGEONS = {
		entrances = { [90] = { "dungeon", 1426, 3100, 7100, 26 }, [91] = { "dungeon", 0, 0, 0, 0 } },
		names = { enUS = { [90] = "Gnomeregan", [91] = "Nowhere" }, esES = { [90] = "Gnomeregan (es)" } },
	}

	local function load(withDB, withOwn)
		ResetWoW()
		rawset(_G, "MapScoutDataForever", nil)
		local db = withDB and {
			RequireContract = function(n) return n == 4 end,
			contractVersion = 4,
			Enum = { npcFlags = {}, raceMaskById = {} },
			Quest = { GetAllIds = function() return {} end },
			Npc = { GetAllIds = function() return {} end },
			Object = {
				GetAllIds = function()
					local ids = {}
					for id in pairs(OBJECTS) do ids[#ids + 1] = id end
					table.sort(ids)
					return ids
				end,
				name = function(id) return OBJECTS[id].name end,
				spawns = function(id) return OBJECTS[id].spawns end,
			},
		} or nil
		StubGlobals({
			C_Map = {
				GetMapInfo = function(id) return MAPS[id] end,
				GetMapChildrenInfo = function(root)
					if root ~= 947 then return {} end
					local list = {}
					for _, info in pairs(MAPS) do list[#list + 1] = info end
					return list
				end,
				GetAreaInfo = function(areaID) return AREAS[areaID] end,
			},
			C_QuestLog = { GetNumQuestLogEntries = function() return 0 end },
			UnitLevel = function() return 10 end,
			UnitRace = function() return "Enano", "Dwarf", 3 end,
			UnitClass = function() return "Guerrero", "WARRIOR", 1 end,
			UnitFactionGroup = function() return "Alliance" end,
			GetLocale = function() return "esES" end,
			LibQuestieDB = db,
			WOW_PROJECT_ID = 18,
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
			C_AddOns = {
				LoadAddOn = function()
					rawset(_G, "MapScoutDataForever", { categories = {
						meetingstones = function() return withOwn and OWN or { maps = {} } end,
						dungeons = function() return DUNGEONS end,
					} })
					return true
				end,
				IsAddOnLoadOnDemand = function() return true end,
				GetAddOnMetadata = function() end,
			},
		})
		local map = CreateFrame("Frame", "WorldMapFrame")
		map.ScrollContainer = CreateFrame("Frame", nil, map)
		function map:GetMapID() return 1455 end
		StubGlobals({ WorldMapFrame = map })
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "Core/Packs.lua", "API/MapScoutAPI.lua",
			"API/Registry.lua", "API/Lookups.lua", "API/Callbacks.lua", "API/Utilities.lua",
			"API/Helpers.lua", "API/Extras.lua", "API/Settings.lua", "Search/Query.lua", "Search/Index.lua", "Search/Engine.lua",
			"Providers/MeetingStones.lua",
			"UI/Map.lua" }) do
			LoadAddonFile(file, ns)
		end
		q = LoadConnector("MapScout_QuestieDB", { "QuestieDB.lua", "QuestieDBMeetingStones.lua" })
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		for _ = 1, 20 do
			if PendingTimers() == 0 then break end
			RunTimers()
		end
	end

	local function settle()
		for _ = 1, 20 do
			if PendingTimers() == 0 then break end
			RunTimers()
		end
	end

	local function search(text)
		local list = {}
		for i, r in ipairs((ns.Engine.Search(ns.Query.Parse(text)))) do
			local entry = r.item.entry
			list[i] = ("%s %d %.2f %.2f"):format(entry.subtitle, entry.mapID, entry.x, entry.y)
		end
		table.sort(list)
		return list
	end

	local ALL = { "Dun Morogh 1426 0.46 0.52", "Forjaz 1455 0.60 0.40", "Gnomeregan (es) 1426 0.30 0.70" }

	after_each(function()
		rawset(_G, "MapScoutDataForever", nil)
	end)

	it("does nothing without QuestieDB: the option is ours, with our data only", function()
		load(false, true)
		assert.is_nil(q.QuestieMeetingStones)
		assert.are.same({ "Minas de la Muerte 1426 0.47 0.52" }, search("@roca"))
	end)

	it("gives one result per spawn of each object named as a meeting stone, in English or Spanish", function()
		load(true)
		assert.are.same(ALL, search("@roca"))
		for _, entry in ipairs(ns.Registry.Get("meetingstones").entries) do
			assert.are.equal("Roca de encuentro", entry.name)
		end
	end)

	it("names a stone after the nearest dungeon entrance of our pack, in both languages", function()
		load(true)
		assert.are.same({ "Gnomeregan (es) 1426 0.30 0.70" }, search("roca gnomeregan"))
		assert.are.same({ "Gnomeregan (es) 1426 0.30 0.70" }, search("roca gnomeregan (es)"))
		assert.is_false(ns.Packs.IsBuilt("dungeons")) -- only built for the names
	end)

	it("leaves out a stone where our pack has one, and adds the others", function()
		load(true, true)
		assert.are.same({ "Forjaz 1455 0.60 0.40", "Gnomeregan (es) 1426 0.30 0.70",
			"Minas de la Muerte 1426 0.47 0.52" }, search("@roca"))
	end)

	it("follows the Meeting stones toggle", function()
		load(true)
		ns.Registry.SetEnabled("meetingstones", false)
		settle()
		assert.are.same({}, search("roca"))
		ns.Registry.SetEnabled("meetingstones", true)
		settle()
		assert.are.same(ALL, search("@roca"))
	end)
end)
