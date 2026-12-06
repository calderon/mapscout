-- Providers/MeetingStones.lua: meeting stones from the static data pack
describe("Providers/MeetingStones.lua", function()
	local ns, frame, loads, locale, stones
	local MAPS = dofile("spec/fixtures/maps.lua")

	before_each(function()
		ResetWoW()
		rawset(_G, "MapScoutDataForever", nil)
		loads, locale = 0, "esES"
		stones = {
			maps = {
				[1426] = { { "meetingstone", 4000, 5000, { 799, 800 } } },
				[1453] = { { "meetingstone", 1000, 2000, {} } },
			},
			activities = {
				[799] = { enUS = "Deadmines", esES = "Minas de la Muerte", esMX = "Minas de la Muerte" },
				[800] = { enUS = "Deadmines", esES = "Minas de la Muerte" }, -- another difficulty: same name
			},
		}
		StubGlobals({
			WOW_PROJECT_ID = 18,
			GetLocale = function() return locale end,
			C_Map = {
				GetMapInfo = function(id) return MAPS[id] end,
				GetMapChildrenInfo = function() return {} end,
			},
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
			C_AddOns = {
				LoadAddOn = function()
					loads = loads + 1
					rawset(_G, "MapScoutDataForever", { categories = { meetingstones = function() return stones end } })
					return true
				end,
				IsAddOnLoadOnDemand = function() return true end,
				GetAddOnMetadata = function() end,
			},
		})
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "Core/Packs.lua", "API/MapScoutAPI.lua",
			"API/Registry.lua", "Search/Query.lua", "Search/Index.lua", "Search/Engine.lua",
			"Providers/MeetingStones.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
	end)

	after_each(function()
		rawset(_G, "MapScoutDataForever", nil)
	end)

	local function search(text)
		local found = {}
		for i, r in ipairs((ns.Engine.Search(ns.Query.Parse(text)))) do
			found[i] = r.item.entry
		end
		return found
	end

	it("is on by default, and finds each stone with the dungeons it serves", function()
		assert.is_true(ns.Registry.Get("meetingstones").enabled)
		local stone = search("roca minas")[1]
		assert.are.equal("Roca de encuentro", stone.name)
		assert.are.equal("Minas de la Muerte", stone.subtitle) -- two activities, one name
		assert.are.same({ 1426, 0.4, 0.5 }, { stone.mapID, stone.x, stone.y })
		assert.are.equal(1, loads)
	end)

	it("finds them by @ word, in English and Spanish, and by zone", function()
		assert.are.equal(2, #search("@roca"))
		assert.are.equal(2, #search("@meetingstone"))
		assert.are.equal(1, #search("roca dun morogh"))
		assert.are.equal("Ciudad de Ventormenta", search("roca ventormenta")[1].subtitle) -- no activities: its zone
		assert.are.equal(1, #search("deadmines")) -- the dungeon's English name too
	end)

	it("lets the pack go when turned off", function()
		ns.Registry.SetEnabled("meetingstones", false)
		assert.are.same({}, search("@roca"))
		assert.is_false(ns.Packs.IsBuilt("meetingstones"))
	end)

	it("names the dungeons in the player's language", function()
		assert.are.same({ "Deadmines" }, (function()
			locale = "enUS"
			return ns.MeetingStones.Dungeons({ 799, 800 }, stones.activities)
		end)())
		locale = "esMX"
		assert.are.same({ "Minas de la Muerte" }, ns.MeetingStones.Dungeons({ 800 }, stones.activities)) -- from esES
	end)

	it("adds other sources' stones, and knows where the pack has one", function()
		ns.MeetingStones.SetExtra("other", { ns.MeetingStones.Entry("q:1", 1455, 0.5, 0.5, {}) })
		assert.are.equal(3, #search("@roca"))
		assert.is_true(ns.MeetingStones.Covers(stones, 1426, 0.41, 0.5))
		assert.is_false(ns.MeetingStones.Covers(stones, 1426, 0.6, 0.5))
	end)
end)
