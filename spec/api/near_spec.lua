-- API/Helpers.lua: whether MapScout already finds a place, for connectors (#558)
describe("MapScoutAPI:HasNear and ResultNear", function()
	local ns

	before_each(function()
		ResetWoW()
		StubGlobals({
			GetLocale = function() return "esES" end,
			C_Map = { GetMapInfo = function() return nil end, GetMapChildrenInfo = function() return {} end },
		})
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua",
			"API/Callbacks.lua", "API/Helpers.lua", "Search/Query.lua", "Search/Index.lua", "Search/Engine.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		-- yards, roughly: one map only, 1 map unit = 1000 yards
		ns.Yards = function(mapA, xa, ya, mapB, xb, yb)
			return mapA == mapB and math.sqrt((xa - xb) ^ 2 + (ya - yb) ^ 2) * 1000 or nil
		end
		local services = MapScoutAPI:RegisterProvider("services", { name = "Services" })
		services:SetEntries({
			{ id = 1, name = "Tabernero Renee", mapID = 1411, x = 0.5, y = 0.5 },
			{ id = 2, name = "Lobo", mapID = 1411, x = 0.7, y = 0.7, areas = { "x" } }, -- not a place
			{ id = 3, name = "Misión", mapID = 1411, x = 0.8, y = 0.8, questID = 6 }, -- nor a quest
		})
		local transport = MapScoutAPI:RegisterProvider("transport", { name = "Transport" })
		transport:SetEntries({ { id = 1, name = "Zepelín a Grom'gol", mapID = 1411, x = 0.2, y = 0.2 } })
		for _ = 1, 20 do
			if PendingTimers() == 0 then break end
			RunTimers()
		end
	end)

	it("tells a result of the same name near the point, ignoring case and accents", function()
		assert.is_true(MapScoutAPI:HasNear("tabernero renée", 1411, 0.501, 0.5, 30))
		assert.is_false(MapScoutAPI:HasNear("Tabernero Renee", 1411, 0.6, 0.5, 30)) -- 100 yards away
		assert.is_false(MapScoutAPI:HasNear("Tabernero", 1411, 0.501, 0.5, 30)) -- another name
		assert.is_false(MapScoutAPI:HasNear("Tabernero Renee", 1411, 0.501, 0.5, 30, "services")) -- its own, left out
	end)

	it("tells any place near the point, whatever its name, places only", function()
		assert.is_true(MapScoutAPI:ResultNear(1411, 0.505, 0.5, 15))
		assert.is_false(MapScoutAPI:ResultNear(1411, 0.701, 0.7, 15)) -- a creature's area
		assert.is_false(MapScoutAPI:ResultNear(1411, 0.801, 0.8, 15)) -- a quest
		assert.is_false(MapScoutAPI:ResultNear(1412, 0.5, 0.5, 15)) -- another map
	end)

	it("looks only at one provider when asked, as far as it says", function()
		assert.is_true(MapScoutAPI:ResultNear(1411, 0.2, 0.24, 60, nil, "transport")) -- 40 yards: the same tower
		assert.is_false(MapScoutAPI:ResultNear(1411, 0.505, 0.5, 15, nil, "transport")) -- the inn isn't transport
	end)

	it("sees results that changed", function()
		assert.is_false(MapScoutAPI:ResultNear(1411, 0.9, 0.1, 15))
		local docks = MapScoutAPI:RegisterProvider("docks", { name = "Docks" })
		docks:SetEntries({ { id = 1, name = "Muelle", mapID = 1411, x = 0.9, y = 0.1 } })
		for _ = 1, 20 do
			if PendingTimers() == 0 then break end
			RunTimers()
		end
		assert.is_true(MapScoutAPI:ResultNear(1411, 0.9, 0.1, 15))
	end)
end)
