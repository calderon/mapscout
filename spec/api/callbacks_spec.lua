-- API/Callbacks.lua: events other addons follow, one function per owner and event
describe("API/Callbacks.lua", function()
	local ns

	local function load()
		ns = LoadAddonFile("Core/Init.lua")
		LoadAddonFile("Core/Util.lua", ns)
		LoadAddonFile("API/MapScoutAPI.lua", ns)
		LoadAddonFile("API/Callbacks.lua", ns)
		return ns.Callbacks
	end

	before_each(function()
		ResetWoW()
	end)

	it("tells a listener with the event and a copy of the table", function()
		local Callbacks = load()
		local got, gotEvent
		assert.is_true(MapScoutAPI:RegisterCallback("Bridge", "RESULT_HOVER", function(event, result)
			gotEvent, got = event, result
			result.name = "changed"
		end))
		local result = { name = "Mailbox", spots = { { mapID = 1, points = { 0.1, 0.2 } } } }
		Callbacks.Fire("RESULT_HOVER", result)
		assert.are.equal("RESULT_HOVER", gotEvent)
		assert.are.equal(1, got.spots[1].mapID)
		assert.are_not.equal(result, got)
		assert.are.equal("Mailbox", result.name) -- the listener changed its copy only
	end)

	it("gives other addons a subtitle worked out when shown as plain text (#419)", function()
		load()
		local entry = { id = 1, name = "Lobo", describe = function() return "Élite · Elwynn", "Élite" end }
		local copy = ns.PublicResult({ item = { provider = "creatures", key = "creatures:1", entry = entry } })
		assert.are.same({ "Élite · Elwynn", "Élite" }, { copy.subtitle, copy.subtitlePrefix })
		assert.is_nil(copy.describe)
	end)

	it("keeps one function per owner and event: registering again replaces it", function()
		local Callbacks = load()
		local calls = {}
		MapScoutAPI.RegisterCallback("Bridge", "RESULT_HOVER", function() calls[#calls + 1] = "old" end)
		MapScoutAPI.RegisterCallback("Bridge", "RESULT_HOVER", function() calls[#calls + 1] = "new" end)
		MapScoutAPI.RegisterCallback("Other", "RESULT_HOVER", function() calls[#calls + 1] = "other" end)
		Callbacks.Fire("RESULT_HOVER", {})
		assert.are.same({ "new", "other" }, calls)
	end)

	it("refuses unknown events, a missing owner or a missing function", function()
		load()
		assert.is_false(MapScoutAPI:RegisterCallback("Bridge", "NOPE", function() end))
		assert.is_false(MapScoutAPI:RegisterCallback(nil, "RESULT_HOVER", function() end))
		assert.is_false(MapScoutAPI:RegisterCallback("Bridge", "RESULT_HOVER", "not a function"))
	end)

	it("unregisters one event or all of an owner's", function()
		local Callbacks = load()
		local calls = 0
		local function count() calls = calls + 1 end
		MapScoutAPI:RegisterCallback("Bridge", "RESULT_HOVER", count)
		MapScoutAPI:RegisterCallback("Bridge", "RESULT_LEAVE", count)
		MapScoutAPI:UnregisterCallback("Bridge", "RESULT_HOVER")
		assert.is_false(Callbacks.Has("RESULT_HOVER"))
		assert.is_true(Callbacks.Has("RESULT_LEAVE"))
		MapScoutAPI:UnregisterCallback("Bridge")
		Callbacks.Fire("RESULT_LEAVE", {})
		assert.are.equal(0, calls)
	end)

	it("goes on with the next listener when one fails", function()
		local Callbacks = load()
		local reached = false
		_G.geterrorhandler = function() return function() end end
		MapScoutAPI:RegisterCallback("Broken", "RESULT_LEAVE", function() error("third-party bug") end)
		MapScoutAPI:RegisterCallback("Bridge", "RESULT_LEAVE", function() reached = true end)
		Callbacks.Fire("RESULT_LEAVE", {})
		assert.is_true(reached)
	end)
end)
