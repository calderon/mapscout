-- Core/Report.lua: the problem report
describe("Core/Report.lua", function()
	local ns, opened

	before_each(function()
		ResetWoW()
		opened = nil
		StubGlobals({
			WOW_PROJECT_ID = 18,
			seterrorhandler = function() end,
			debugstack = function() return "" end,
			UnitName = function() return "Iggy" end,
			GetGuildInfo = function() return "Los Exploradores" end,
			GetRealmName = function() return "Forever Realm" end,
			GetNormalizedRealmName = function() return "ForeverRealm" end,
			C_Map = {
				GetBestMapForUnit = function() return 1453 end,
				GetMapInfo = function() return { name = "Stormwind City" } end,
			},
			C_AddOns = {
				IsAddOnLoaded = function(name) return name == "QuestieDB" or name == "TomTom" end,
				GetAddOnMetadata = function(name)
					if name == "QuestieDB" then return "2.1.0" end
					if name == "MapScout_Data_Forever" then return "0.20.0" end
				end,
			},
		})
		ns = LoadAddonFile("Core/Init.lua")
		for _, file in ipairs({ "Core/Errors.lua", "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "Core/Packs.lua",
			"Core/Report.lua" }) do
			LoadAddonFile(file, ns)
		end
		ns.VERSION = "0.20.0"
		ns.CopyWindow = { Open = function(spec) opened = spec end }
	end)

	describe("Changed", function()
		it("lists only what differs from the defaults, sorted", function()
			local defaults = { maxResults = 50, bar = { scale = 1, x = 0 }, providers = {} }
			local saved = { maxResults = 50, bar = { scale = 1.5, x = 0 }, providers = { quests = false } }
			assert.are.same({ "bar.scale = 1.5", "providers.quests = false" }, ns.Report.Changed(saved, defaults))
		end)

		it("does not read the defaults through", function()
			local defaults = { maxResults = 50 }
			local saved = setmetatable({}, { __index = defaults })
			assert.are.same({}, ns.Report.Changed(saved, defaults))
		end)
	end)

	describe("Scrub", function()
		local names = { { "Iggy", "<player>" }, { "Forever Realm", "<realm>" } }

		it("replaces the names, whole words only", function()
			assert.are.equal("<player> of <realm> met Iggyson",
				ns.Report.Scrub("Iggy of Forever Realm met Iggyson", names))
		end)

		it("replaces a player's GUID", function()
			assert.are.equal("guid Player-<guid> here", ns.Report.Scrub("guid Player-1234-0ABCDEF9 here", {}))
		end)

		it("leaves names that start with an accent whole", function()
			assert.are.equal("<player>: hola", ns.Report.Scrub("Íggy: hola", { { "Íggy", "<player>" } }))
		end)
	end)

	it("opens the copy window with the report and the bug form's address", function()
		ns.HandleSlash("bug")
		assert.is_table(opened)
		assert.are.equal(ns.Report.URL, opened.address)
		assert.matches("bug.yml", opened.address, 1, true)
		local text = opened.text
		assert.matches("MapScout: 0.20.0", text, 1, true)
		assert.matches("Data pack: MapScout_Data_Forever 0.20.0", text, 1, true)
		assert.matches("Game: 1.60.1 (71139), forever, interface 16001, enUS", text, 1, true)
		assert.matches("Map: 1453 Stormwind City", text, 1, true)
		assert.matches("Other addons: TomTom, QuestieDB 2.1.0", text, 1, true)
		assert.matches("Errors this session: none", text, 1, true)
	end)

	it("has the options changed, the errors of the session and no names", function()
		ns.Errors.Add("Interface/AddOns/MapScout/UI/Results.lua:12: no result for Iggy of Forever Realm (Los Exploradores)")
		ns.Errors.Add("Interface/AddOns/MapScout/UI/Results.lua:12: no result for Iggy of Forever Realm (Los Exploradores)")
		StubGlobals({
			MapScoutDB = { schema = ns.DB.SCHEMA, options = { maxResults = 20 }, aliases = { banco = "x", casa = "y" } },
		})
		ns.DB.Load()
		local text = ns.Report.Text()
		assert.matches("Changed options: maxResults = 20", text, 1, true)
		assert.matches("Saved: 2 aliases, 0 hidden, 0 favorites", text, 1, true)
		assert.matches("Errors this session: 1, newest last", text, 1, true)
		assert.matches("1. (x2) MapScout/UI/Results.lua:12: no result for <player> of <realm> (<guild>)", text, 1, true)
		assert.is_nil(text:find("Iggy", 1, true))
		assert.is_nil(text:find("Forever Realm", 1, true))
		assert.is_nil(text:find("Exploradores", 1, true))
		assert.is_nil(text:find("banco", 1, true))
	end)

	it("says when the data pack is not there", function()
		StubGlobals({ C_AddOns = { IsAddOnLoaded = function() return false end, GetAddOnMetadata = function() end } })
		assert.matches("Data pack: MapScout_Data_Forever not found", ns.Report.Text(), 1, true)
	end)
end)
