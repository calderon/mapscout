-- Core/Kills.lua: how many of each creature this character has killed (#372)
describe("Core/Kills.lua", function()
	local ns, frame, Kills, units, now

	local function strsplitStub(sep, text)
		local parts = {}
		for part in (text .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do
			parts[#parts + 1] = part
		end
		return unpack(parts)
	end

	local ME = "Player-6937-051E09AD"
	local PET = "Pet-0-4211-0-4160150-165189-0100000001"
	local MATE = "Player-6855-094B88E4"
	local THUG = "Creature-0-4211-0-4160150-116-B2633F338F"
	local NARG = "Creature-0-4211-0-4160150-79-0000000001"

	before_each(function()
		ResetWoW()
		units, now = {}, 1000000
		StubGlobals({
			strsplit = strsplitStub,
			time = function() return now end,
			UnitGUID = function(unit)
				if unit == "player" then
					return ME
				end
				return units[unit] and units[unit].guid
			end,
			UnitClassification = function(unit) return units[unit] and units[unit].class end,
			C_EventUtils = { IsEventValid = function(event) return event == "PARTY_KILL" or event == "PLAYER_DEAD" end },
		})
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Util.lua", "Core/DB.lua", "Core/Kills.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		Kills = ns.Kills
	end)

	it("counts the player's and their pet's killing blows, by creature", function()
		units.pet = { guid = PET }
		frame:Fire("PARTY_KILL", ME, THUG)
		frame:Fire("PARTY_KILL", PET, THUG)
		frame:Fire("PARTY_KILL", MATE, THUG) -- a group member's: not ours
		local entry = _G.MapScoutCharDB.kills[116]
		assert.are.equal(2, entry.count)
		assert.are.equal(now, entry.last)
	end)

	it("keeps the classification of the creature shown when it died", function()
		units.target = { guid = NARG, class = "rare" }
		frame:Fire("PARTY_KILL", ME, NARG)
		assert.are.equal("rare", _G.MapScoutCharDB.kills[79].class)
		units.target = nil
		frame:Fire("PARTY_KILL", ME, NARG) -- not shown this time: the class stays
		assert.are.same({ count = 2, last = now, class = "rare" }, _G.MapScoutCharDB.kills[79])
	end)

	it("counts nothing when the game keeps the GUIDs secret, or for a player", function()
		StubGlobals({ issecretvalue = function(value) return value == THUG end })
		frame:Fire("PARTY_KILL", ME, THUG)
		frame:Fire("PARTY_KILL", ME, MATE)
		assert.is_nil(next(_G.MapScoutCharDB.kills))
	end)

	it("reads the NPC ID of a creature's GUID", function()
		assert.are.equal(116, Kills.NpcOf(THUG))
		assert.is_nil(Kills.NpcOf(ME))
		assert.is_nil(Kills.NpcOf(nil))
	end)

	it("says how long ago", function()
		assert.are.equal("just now", Kills.Ago(30))
		assert.are.equal("1 minute ago", Kills.Ago(90))
		assert.are.equal("5 minutes ago", Kills.Ago(5 * 60 + 10))
		assert.are.equal("1 hour ago", Kills.Ago(3600))
		assert.are.equal("3 hours ago", Kills.Ago(3 * 3600 + 100))
		assert.are.equal("1 day ago", Kills.Ago(86400 + 5))
		assert.are.equal("2 days ago", Kills.Ago(2 * 86400))
	end)

	it("tells the count, and for a rare when it was last killed", function()
		assert.is_nil(Kills.Text(nil, now))
		assert.are.equal("Killed: 5", Kills.Text({ count = 5, last = now - 10 }, now))
		assert.are.equal("Killed once, 3 days ago", Kills.Text({ count = 1, last = now - 3 * 86400, class = "rare" }, now))
		assert.are.equal("Killed 2 times, last 1 hour ago", Kills.Text({ count = 2, last = now - 3600 }, now, true))
	end)

	it("adds the count to a creature result's tooltip", function()
		frame:Fire("PARTY_KILL", ME, THUG)
		local lines = {}
		local tooltip = { AddLine = function(_, text) lines[#lines + 1] = text end }
		Kills.AddTooltip(tooltip, { id = 116 })
		Kills.AddTooltip(tooltip, { id = 79 }) -- never killed: nothing
		assert.are.same({ "Killed: 1" }, lines)
	end)

	describe("what killed the player (#458)", function()
		-- the death recap's hits, as Forever gave them in the probe (Ivar el Hediondo, 1971)
		local IVAR = "Creature-0-32013-0-15231588-1971-B330060ADC"
		local function hit(source, overkill, at)
			return { sourceGUID = source, sourceName = "Ivar el Hediondo", overkill = overkill, timestamp = at,
				event = "SPELL_DAMAGE" }
		end
		local recap

		before_each(function()
			recap = { events = { hit(IVAR, -1, 100.5), hit(THUG, -1, 99), hit(IVAR, 12, 101) }, id = 13 }
			StubGlobals({ C_DeathRecap = {
				HasRecapEvents = function() return recap.events ~= nil end,
				GetRecapEvents = function() return recap.events end,
				GetRecapLink = function() return "|cff71d5ff|Hdeath:" .. recap.id .. "|h[Has muerto.]|h" end,
			} })
		end)

		it("takes the killing blow's creature, else the latest hit's", function()
			assert.are.equal(1971, Kills.KillerOf(recap.events))
			assert.are.equal(1971, Kills.KillerOf({ hit(THUG, -1, 99), hit(IVAR, -1, 100) })) -- no killing blow: the latest
			assert.is_nil(Kills.KillerOf({ hit(ME, 3, 1) })) -- a player
			assert.is_nil(Kills.KillerOf({}))
		end)

		it("counts each death once, also over a reload", function()
			frame:Fire("PLAYER_DEAD")
			RunTimers()
			local entry = _G.MapScoutCharDB.kills[1971]
			assert.are.same({ killedYou = 1, killedYouLast = now }, entry)
			Kills.OnDeath() -- the same death again (a reload): not counted twice
			assert.are.equal(1, entry.killedYou)
			recap.events, recap.id = { hit(IVAR, 0, 500) }, 14
			Kills.OnDeath()
			assert.are.equal(2, entry.killedYou)
			assert.are.equal("Killed you: 2", Kills.KilledYouText(entry))
		end)

		it("counts nothing when a player or a fall killed you, or there is no recap", function()
			recap.events = { hit(nil, 5, 1) }
			Kills.OnDeath()
			recap.events = nil
			recap.id = 99
			Kills.OnDeath()
			assert.is_nil(next(_G.MapScoutCharDB.kills))
			assert.is_nil(Kills.KilledYouText(nil))
		end)

		it("adds it to a creature's tooltip, under the kill count", function()
			frame:Fire("PARTY_KILL", ME, IVAR)
			Kills.OnDeath()
			local lines = {}
			Kills.AddTooltip({ AddLine = function(_, text) lines[#lines + 1] = text end }, { id = 1971 })
			assert.are.same({ "Killed: 1", "Killed you: 1" }, lines)
		end)
	end)
end)
