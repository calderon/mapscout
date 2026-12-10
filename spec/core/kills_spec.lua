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
			C_EventUtils = { IsEventValid = function(event) return event == "PARTY_KILL" end },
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
end)
