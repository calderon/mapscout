-- Core/RecorderQuestTime.lua and Core/RecorderDeaths.lua (#677): how long
-- quests take and where players die
describe("Core/RecorderQuestTime.lua and Core/RecorderDeaths.lua", function()
	local ns, frame, Recorder, heard, now, level, log, recap

	local function told(kind)
		local list = {}
		for _, moment in ipairs(heard) do
			if moment.kind == kind then
				list[#list + 1] = moment.record
			end
		end
		return list
	end

	local function load()
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[1]
		for _, file in ipairs({ "Core/Util.lua", "Core/Recorder.lua", "Core/RecorderQuests.lua",
			"Core/RecorderQuestTime.lua", "Core/RecorderDeaths.lua" }) do
			LoadAddonFile(file, ns)
		end
		ns.Kills = { RECAP_DELAY = 1, LastDeath = function() return recap end }
		Recorder = ns.Recorder
	end

	local function start(char)
		ns.charDB = char or {}
		Recorder.Start("test", function(kind, record, why)
			heard[#heard + 1] = { kind = kind, record = record, why = why }
		end)
	end

	before_each(function()
		ResetWoW()
		heard, now, level, log, recap = {}, 1000, 12, {}, nil
		StubGlobals({
			GetTime = function() return now end,
			UnitLevel = function() return level end,
			UnitIsGhost = function() return false end,
			InCombatLockdown = function() return false end,
			IsInInstance = function() return false end,
			C_QuestLog = {
				GetNumQuestLogEntries = function() return #log end,
				GetInfo = function(i) return { questID = log[i] } end,
			},
			C_Map = {
				GetBestMapForUnit = function() return 1429 end,
				GetMapInfo = function() return nil end,
				GetPlayerMapPosition = function()
					return { GetXY = function() return 0.41312, 0.79425 end }
				end,
				GetWorldPosFromMapPos = function(_, v)
					local x, y = v.x * 1000, v.y * 1000
					return 0, { x = x, y = y, GetXY = function() return x, y end }
				end,
			},
			CreateVector2D = function(x, y) return { x = x, y = y, GetXY = function() return x, y end } end,
		})
		load()
	end)

	describe("the clock (pure)", function()
		it("adds up a quest's time across sessions and rounds it to minutes", function()
			local Clock = Recorder.QuestClock
			local clock, running = {}, {}
			Clock.Start(clock, running, 12, 100)
			Clock.Flush(clock, running, 400) -- logging out: 300 s
			running = {} -- logged out for a day: nothing runs
			Clock.Resume(clock, running, 90000)
			assert.are.equal(390, Clock.Finish(clock, running, 12, 90090))
			assert.are.same({}, clock)
			assert.is_nil(Clock.Finish(clock, running, 12, 90100)) -- no clock: nothing
			assert.are.equal(7, Clock.Minutes(390)) -- 6.5 minutes
			assert.are.equal(0, Clock.Minutes(20))
		end)

		it("drops the clocks running when the recorder stops, and a quest accepted again starts from zero", function()
			local Clock = Recorder.QuestClock
			local clock, running = { [13] = 50 }, {}
			Clock.Start(clock, running, 12, 100)
			Clock.DropRunning(clock, running)
			assert.are.same({ [13] = 50 }, clock) -- 13 wasn't running this session
			Clock.Start(clock, running, 13, 200)
			assert.are.equal(0, clock[13])
		end)
	end)

	describe("in the game", function()
		it("tells the minutes played on a quest when it is handed in, with the player's level", function()
			start()
			frame:Fire("QUEST_ACCEPTED", 12)
			now = now + 14 * 60
			frame:Fire("QUEST_TURNED_IN", 12, 250, 50)
			local list = told("questtime")
			assert.are.equal(1, #list)
			assert.are.same({ 12, 14, 12 }, { list[1].quest, list[1].minutes, list[1].level })
			assert.are.same({}, ns.charDB.questClock)
		end)

		it("counts only time played: a reload keeps the clock, the time away doesn't count", function()
			local char = {}
			start(char)
			frame:Fire("QUEST_ACCEPTED", 12)
			now = now + 5 * 60
			frame:Fire("PLAYER_LOGOUT")
			assert.are.equal(300, char.questClock[12])
			-- the next session: a fresh recorder, hours later
			ResetWoW()
			StubGlobals({
				GetTime = function() return now end,
				UnitLevel = function() return level end,
				UnitIsGhost = function() return false end,
				InCombatLockdown = function() return false end,
				IsInInstance = function() return false end,
				C_QuestLog = {
					GetNumQuestLogEntries = function() return #log end,
					GetInfo = function(i) return { questID = log[i] } end,
				},
				C_Map = { GetBestMapForUnit = function() return nil end },
			})
			load()
			now = 50000
			start(char)
			now = now + 3 * 60
			frame:Fire("QUEST_TURNED_IN", 12)
			assert.are.equal(8, told("questtime")[1].minutes)
		end)

		it("times nothing for a quest accepted before the recorder ran, and drops an abandoned one", function()
			start()
			frame:Fire("QUEST_TURNED_IN", 40) -- taken before: no start
			frame:Fire("QUEST_ACCEPTED", 12)
			frame:Fire("QUEST_REMOVED", 12)
			RunTimers()
			frame:Fire("QUEST_TURNED_IN", 12)
			assert.are.same({}, told("questtime"))
		end)

		it("keeps a quest handed in just after it left the log", function()
			start()
			frame:Fire("QUEST_ACCEPTED", 12)
			frame:Fire("QUEST_REMOVED", 12)
			frame:Fire("QUEST_TURNED_IN", 12)
			RunTimers()
			assert.are.equal(1, #told("questtime"))
		end)

		it("drops the clocks of quests no longer in the log once it has loaded", function()
			local char = { questClock = { [12] = 60, [13] = 60 } }
			start(char)
			frame:Fire("QUEST_LOG_UPDATE") -- not loaded yet: nothing dropped
			assert.are.same({ [12] = 60, [13] = 60 }, char.questClock)
			log = { 12 }
			frame:Fire("QUEST_LOG_UPDATE")
			assert.are.same({ [12] = 60 }, char.questClock)
		end)

		it("drops the clocks on the go when the recorder stops", function()
			local char = {}
			start(char)
			frame:Fire("QUEST_ACCEPTED", 12)
			Recorder.Stop("test")
			assert.are.same({}, char.questClock)
		end)
	end)

	describe("deaths", function()
		it("tells where the player died, killed by which creature, at what level and with which quests", function()
			start()
			log = { 60, 12 }
			frame:Fire("PLAYER_DEAD")
			recap = { key = "7:123", npc = 40 }
			RunTimers()
			local list = told("slain")
			assert.are.equal(1, #list)
			local r = list[1]
			assert.are.same({ 40, 12, { 12, 60 }, 1429, 0.4131, 0.7943 }, { r.npc, r.level, r.quests, r.map, r.x, r.y })
		end)

		it("tells each death once, and nothing when the killer isn't a creature", function()
			start()
			frame:Fire("PLAYER_DEAD")
			recap = { key = "7:123", npc = 40 }
			RunTimers()
			frame:Fire("PLAYER_DEAD") -- the recap still says the same death
			RunTimers()
			recap = { key = "8:456" } -- a fall
			frame:Fire("PLAYER_DEAD")
			RunTimers()
			assert.are.equal(1, #told("slain"))
		end)

		it("doesn't tell a death that was there before the recorder started (its place is lost)", function()
			recap = { key = "7:123", npc = 40 }
			start()
			frame:Fire("PLAYER_DEAD")
			RunTimers()
			assert.are.equal(0, #told("slain"))
		end)
	end)
end)
