-- Core/ContributeAsk.lua: asking the player, the first time, whether to help
describe("Core/ContributeAsk.lua", function()
	local ns, frame, combat, shown

	-- A new session (after /reload or logging in), with what was saved
	local function session(saved, version)
		ResetWoW()
		_G.MapScoutDB = saved
		StubGlobals({
			GetTime = function() return 100 end,
			InCombatLockdown = function() return combat end,
			IsInInstance = function() return false end,
			C_Map = { GetBestMapForUnit = function() return nil end },
			WOW_PROJECT_ID = 18,
		})
		ns = LoadAddonFile("Core/Init.lua")
		ns.VERSION = version or "0.5.0"
		frame = FakeFrames[1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "Core/Packs.lua", "Core/Recorder.lua",
			"Core/RecorderQuests.lua", "Core/RecorderLoot.lua", "Core/PackCheck.lua", "Core/Contribute.lua", "Core/ContributeAsk.lua" }) do
			LoadAddonFile(file, ns)
		end
		shown = 0
		ns.Contribute.Ask.Show = function() shown = shown + 1 end -- the window (UI/ContributeAsk.lua)
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
	end

	-- Entering the world and the seconds after it
	local function arrive()
		frame:Fire("PLAYER_ENTERING_WORLD", true, false)
		RunTimers()
	end

	local function ask()
		return _G.MapScoutDB.contribution and _G.MapScoutDB.contribution.ask
	end

	before_each(function()
		combat = false
		session(nil)
	end)

	it("asks a few seconds after entering the world, once per session", function()
		frame:Fire("PLAYER_ENTERING_WORLD", true, false)
		assert.are.equal(0, shown)
		RunTimers()
		assert.are.equal(1, shown)
		frame:Fire("PLAYER_ENTERING_WORLD", false, false) -- a loading screen later
		RunTimers()
		assert.are.equal(1, shown)
	end)

	it("waits for a fight to end", function()
		combat = true
		arrive()
		assert.are.equal(0, shown)
		combat = false
		frame:Fire("PLAYER_REGEN_ENABLED")
		assert.are.equal(0, shown) -- a few seconds after the fight
		RunTimers()
		assert.are.equal(1, shown)
	end)

	it("does not ask across a loading screen, but after the next one", function()
		frame:Fire("PLAYER_ENTERING_WORLD", true, false)
		frame:Fire("PLAYER_LEAVING_WORLD")
		RunTimers()
		assert.are.equal(0, shown)
		arrive()
		assert.are.equal(1, shown)
	end)

	it("«Yes, help» turns contributing on and is not asked again", function()
		arrive()
		ns.Contribute.Ask.Answer("yes")
		assert.is_true(ns.Contribute.IsOn())
		assert.are.equal("yes", ask().answer)
		assert.matches("thank you", ChatLog[#ChatLog], 1, true)
		session(_G.MapScoutDB, "0.6.0")
		arrive()
		assert.are.equal(0, shown)
	end)

	it("«Not now» asks again only once, with the next version", function()
		arrive()
		ns.Contribute.Ask.Answer("later")
		assert.is_false(ns.Contribute.IsOn())
		session(_G.MapScoutDB) -- same version: not asked
		arrive()
		assert.are.equal(0, shown)
		session(_G.MapScoutDB, "0.6.0")
		arrive()
		assert.are.equal(1, shown)
		ns.Contribute.Ask.Answer("later")
		session(_G.MapScoutDB, "0.7.0") -- the second «Not now» was the last
		arrive()
		assert.are.equal(0, shown)
	end)

	it("is asked once per account, not per character", function()
		arrive()
		ns.Contribute.Ask.Answer("later")
		_G.MapScoutCharDB = nil -- another character, same account
		session(_G.MapScoutDB)
		arrive()
		assert.are.equal(0, shown)
	end)

	it("is asked again when what is kept changes, whatever the answer was", function()
		arrive()
		SlashCmdList.MAPSCOUT("contribute off")
		session(_G.MapScoutDB)
		ns.Contribute.Ask.CONSENT = ns.Contribute.Ask.CONSENT + 1
		arrive()
		assert.are.equal(1, shown)
	end)

	it("«Not now» to a new question turns contributing off", function()
		arrive()
		ns.Contribute.Ask.Answer("yes")
		session(_G.MapScoutDB)
		ns.Contribute.Ask.CONSENT = ns.Contribute.Ask.CONSENT + 1
		arrive()
		assert.are.equal(1, shown)
		ns.Contribute.Ask.Answer("later")
		assert.is_false(ns.Contribute.IsOn())
	end)

	it("turning it on or off by hand is an answer, and off is never asked again", function()
		SlashCmdList.MAPSCOUT("contribute on")
		assert.are.equal("yes", ask().answer)
		arrive()
		assert.are.equal(0, shown)
		SlashCmdList.MAPSCOUT("contribute off")
		assert.are.equal("no", ask().answer)
		session(_G.MapScoutDB, "0.6.0")
		arrive()
		assert.are.equal(0, shown)
	end)

	it("does not ask who was contributing before the question existed", function()
		session({ contribution = { on = true } })
		arrive()
		assert.are.equal(0, shown)
		assert.are.equal("yes", ask().answer)
	end)

	it("clear keeps the answer", function()
		arrive()
		ns.Contribute.Ask.Answer("later")
		SlashCmdList.MAPSCOUT("contribute clear")
		assert.are.equal("later", ask().answer)
	end)

	it("listens to nothing once there is nothing to ask", function()
		session({ contribution = { ask = { consent = ns.Contribute.Ask.CONSENT, answer = "no" } } })
		arrive()
		assert.is_nil(frame.events.PLAYER_ENTERING_WORLD)
		assert.is_nil(frame.events.PLAYER_LEAVING_WORLD)
	end)
end)
