-- API/Settings.lua: a provider's settings and what changes in providers (#424)
describe("API/Settings.lua", function()
	local ns, frame

	local function load(saved)
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[1]
		for _, file in ipairs({ "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua",
			"API/Settings.lua" }) do
			LoadAddonFile(file, ns)
		end
		_G.MapScoutDB = saved
		frame:Fire("ADDON_LOADED", "MapScout")
	end

	local SETTINGS = {
		{ id = "lowLevel", name = "Low level", default = true },
		{ id = "seasonal", name = "Seasonal", tooltip = "Holidays" },
	}

	before_each(function()
		ResetWoW()
	end)

	it("keeps a provider's settings, their defaults and what players already chose", function()
		load({ options = { settings = { ["questiedb.seasonal"] = true } } })
		frame:Fire("PLAYER_LOGIN")
		assert.is_true(MapScoutAPI:AddSettings("questiedb", SETTINGS))
		assert.is_true(MapScoutAPI:GetSetting("questiedb", "lowLevel")) -- its default
		assert.is_true(MapScoutAPI:GetSetting("questiedb", "seasonal")) -- chosen before: carried over
		ns.Registry.SetSetting("questiedb", "lowLevel", false) -- the player, in the options
		assert.is_false(MapScoutAPI:GetSetting("questiedb", "lowLevel"))
		assert.are.same(2, #ns.Registry.Settings("questiedb"))
	end)

	it("refuses settings and categories that aren't well made, with what is wrong", function()
		load()
		frame:Fire("PLAYER_LOGIN")
		local ok, problem = MapScoutAPI:AddSettings("questiedb", { { id = "x" } })
		assert.is_false(ok)
		assert.matches("needs an id and a name", problem)
		assert.is_false((MapScoutAPI:AddSettings("questiedb", { { id = "x", name = "X", default = "yes" } })))
		assert.is_false((MapScoutAPI:AddSettings("", SETTINGS)))
		assert.is_false((MapScoutAPI:AddCategories("nope", { { id = "a", name = "A" } })))
		MapScoutAPI:RegisterProvider("services", { name = "Services" })
		assert.is_false((MapScoutAPI:AddCategories("services", { { name = "No id" } })))
		assert.is_true(MapScoutAPI:AddCategories("services", { { id = "vendor", name = "Vendor" } }))
		assert.is_true(ns.Registry.Get("services").categoryIDs.vendor)
	end)

	it("tells listeners what changes, providers turned on at login too, until they stop", function()
		load()
		local heard = {}
		MapScoutAPI:ListenProviders("connector", function(what, id, extra)
			heard[#heard + 1] = what .. " " .. tostring(id) .. (extra and (" " .. tostring(extra)) or "")
		end)
		MapScoutAPI:RegisterProvider("p", { name = "P" })
		frame:Fire("PLAYER_LOGIN") -- turned on as login ends
		assert.is_true(heard[#heard - 1]:find("^toggled p") ~= nil)
		assert.are.equal("started nil", heard[#heard]) -- every one on at login is on (#747)
		MapScoutAPI:AddSettings("p", SETTINGS)
		ns.Registry.SetSetting("p", "seasonal", true)
		assert.are.equal("setting p seasonal", heard[#heard])
		local before = #heard
		MapScoutAPI:UnlistenProviders("connector")
		ns.Registry.SetEnabled("p", false)
		assert.are.equal(before, #heard)
		assert.is_false(MapScoutAPI:ListenProviders("connector", "not a function"))
	end)
end)
