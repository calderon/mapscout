-- Core/RecorderSightings.lua: where rares and world bosses are seen
describe("Core/RecorderSightings.lua", function()
	local ns, frame, Recorder, heard, units, inside, secret, close, combat

	local function strsplitStub(sep, text)
		local parts = {}
		for part in (text .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do
			parts[#parts + 1] = part
		end
		return unpack(parts)
	end

	local function told()
		local list = {}
		for _, moment in ipairs(heard) do
			if moment.kind == "sighting" then
				list[#list + 1] = moment.record
			end
		end
		return list
	end

	local NARG = "Creature-0-57237-0-4658670-79-F91A175C4F"
	local WOLF = "Creature-0-57237-0-4658670-299-AAAAAAAAAA"

	local function creature(guid, name, level, rank, extra)
		local unit = { guid = guid, name = name, level = level, rank = rank, reaction = 2 }
		for k, v in pairs(extra or {}) do
			unit[k] = v
		end
		return unit
	end

	local function shown(unit)
		return units[unit]
	end

	before_each(function()
		ResetWoW()
		heard = {}
		inside, secret, close, combat = false, {}, false, false
		units = { nameplate3 = creature(NARG, "Narg el Capataz", 10, "rare") }
		StubGlobals({
			strsplit = strsplitStub,
			GetTime = function() return 100 end,
			issecretvalue = function(v) return secret[v] == true end,
			UnitExists = function(unit) return shown(unit) ~= nil end,
			UnitGUID = function(unit) local u = shown(unit) return u and u.guid end,
			UnitName = function(unit) local u = shown(unit) return u and u.name end,
			UnitLevel = function(unit) local u = shown(unit) return u and u.level end,
			UnitClassification = function(unit) local u = shown(unit) return u and u.rank end,
			UnitReaction = function(unit) local u = shown(unit) return u and u.reaction end,
			UnitIsPlayer = function(unit) local u = shown(unit) return u and u.player or false end,
			UnitPlayerControlled = function(unit) local u = shown(unit) return u and u.controlled or false end,
			UnitCanAttack = function(_, unit) local u = shown(unit) return u ~= nil and not u.friendly end,
			UnitCreatureType = function(unit) local u = shown(unit) return u and "Bestia", u and (u.typeID or 1) end,
			CheckInteractDistance = function(unit, index) return shown(unit) ~= nil and index == 3 and close end,
			InCombatLockdown = function() return combat end,
			UnitIsGhost = function() return false end,
			IsInInstance = function() return inside end,
			C_Map = {
				GetBestMapForUnit = function() return 1429 end,
				GetMapInfo = function() return nil end,
				GetPlayerMapPosition = function()
					return { GetXY = function() return 0.41312, 0.79425 end }
				end,
				-- Elwynn (1429) as 1000 x 1000 yards of the world
				GetWorldPosFromMapPos = function(_, v)
					local x, y = v.x * 1000, v.y * 1000
					return 0, { x = x, y = y, GetXY = function() return x, y end }
				end,
			},
			CreateVector2D = function(x, y) return { x = x, y = y, GetXY = function() return x, y end } end,
		})
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[1]
		for _, file in ipairs({ "Core/Util.lua", "Core/Recorder.lua", "Core/RecorderQuests.lua", "Core/RecorderLoot.lua",
			"Core/RecorderKills.lua", "Core/RecorderSightings.lua" }) do
			LoadAddonFile(file, ns)
		end
		Recorder = ns.Recorder
		Recorder.Start("test", function(kind, record, why)
			heard[#heard + 1] = { kind = kind, record = record, why = why }
		end)
	end)

	it("tells a rare its nameplate shows, with where the player stands", function()
		frame:Fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
		local list = told()
		assert.are.equal(1, #list)
		local r = list[1]
		assert.are.same({ 79, "Narg el Capataz", 10, "rare", "hostile", 1429, 0.4131, 0.7943 },
			{ r.npc, r.name, r.level, r.rank, r.reaction, r.map, r.x, r.y })
	end)

	it("tells each spawn once, whether by nameplate, target or mouseover", function()
		frame:Fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
		units.target = units.nameplate3
		frame:Fire("PLAYER_TARGET_CHANGED")
		units.mouseover = units.nameplate3
		frame:Fire("UPDATE_MOUSEOVER_UNIT")
		frame:Fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
		assert.are.equal(1, #told())
	end)

	it("tells rare elites and world bosses, but not normal nor elite creatures", function()
		units = {
			target = creature("Creature-0-1-0-1-6109-AA", "Azuregos", 63, "worldboss"),
			nameplate1 = creature("Creature-0-1-0-1-1000-AA", "Raro élite", 30, "rareelite"),
			nameplate2 = creature(WOLF, "Lobo joven", 1, "normal"),
			nameplate4 = creature("Creature-0-1-0-1-1972-AA", "Madre Colmillo", 10, "elite"),
		}
		frame:Fire("PLAYER_TARGET_CHANGED")
		for i = 1, 4 do
			frame:Fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i)
		end
		local ranks = {}
		for _, r in ipairs(told()) do
			ranks[#ranks + 1] = r.rank
		end
		assert.are.same({ "worldboss", "rareelite" }, ranks)
	end)

	it("leaves out players, pets, hidden values, instances and units that are gone", function()
		units = {
			nameplate1 = creature("Player-1-ABC", "Iggy", 17, "rare"),
			nameplate2 = creature("Creature-0-1-0-1-500-AA", "Mascota", 10, "rare", { controlled = true }),
		}
		frame:Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
		frame:Fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
		frame:Fire("NAME_PLATE_UNIT_ADDED", "nameplate9")
		units = { nameplate3 = creature(NARG, "Narg el Capataz", 10, "rare") }
		secret.rare = true
		frame:Fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
		secret.rare = nil
		inside = true
		frame:Fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
		assert.are.equal(0, #told())
	end)

	it("starts over when the recorder starts again", function()
		frame:Fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
		Recorder.Stop("test")
		Recorder.Start("test", function(kind, record) heard[#heard + 1] = { kind = kind, record = record } end)
		frame:Fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
		assert.are.equal(2, #told())
	end)

	describe("the focus", function()
		local WHELP = "Creature-0-27440-0-11403054-441-FE81BC58FF"

		local function focus(extra)
			units = { focus = creature(WHELP, "Cría de dragón negro", 18, "normal", extra) }
			frame:Fire("PLAYER_FOCUS_CHANGED")
		end

		it("tells any creature reached as the focus once, with a 10-yard radius", function()
			focus()
			RunTimers()
			assert.are.equal(0, #told()) -- still far
			close = true
			RunTimers()
			RunTimers()
			local list = told()
			assert.are.equal(1, #list)
			assert.are.same({ 441, "Cría de dragón negro", 18, 10, 1429 },
				{ list[1].npc, list[1].name, list[1].level, list[1].radius, list[1].map })
			assert.is_nil(list[1].rank) -- not a rare
			assert.is_false(Recorder.WatchFocus()) -- reached: no more checks
			RunTimers()
			assert.are.equal(1, #told())
		end)

		it("checks nothing without a focus creature, nor once the recorder stops", function()
			local base = PendingTimers() -- the recorder's own ticker
			units = { focus = creature("Player-1-ABC", "Iggy", 17, "normal") }
			frame:Fire("PLAYER_FOCUS_CHANGED")
			assert.are.equal(base, PendingTimers())
			focus({ friendly = true })
			assert.are.equal(base, PendingTimers())
			focus({ typeID = 8 }) -- a critter
			assert.are.equal(base, PendingTimers())
			focus()
			assert.are.equal(base + 1, PendingTimers())
			Recorder.Stop("test")
			RunTimers()
			assert.are.equal(0, PendingTimers()) -- the recorder's ticker stopped too
		end)

		it("in combat, waits for the fight to end before telling", function()
			focus()
			close, combat = true, true
			RunTimers()
			assert.are.equal(0, #told())
			combat = false
			frame:Fire("PLAYER_REGEN_ENABLED")
			assert.are.equal(1, #told())
		end)

		it("keeps a rare's rank when it is the focus", function()
			units = { focus = creature(NARG, "Narg el Capataz", 10, "rare") }
			frame:Fire("PLAYER_FOCUS_CHANGED")
			close = true
			RunTimers()
			local reached = told()
			assert.are.equal("rare", reached[#reached].rank)
			assert.are.equal(10, reached[#reached].radius)
		end)
	end)

	it("keeps one record per creature and place, filling what a kept one lacks", function()
		local list = {}
		local record = { npc = 79, name = "Narg", rank = "rare", map = 1429, x = 0.5, y = 0.5 }
		local entry, key, new = Recorder.AddSeen(list, record, 10)
		assert.is_true(new)
		assert.are.equal("79:1429:500:500", key)
		local _, again, newAgain, learnt = Recorder.AddSeen(list,
			{ npc = 79, rank = "rare", level = 10, map = 1429, x = 0.505, y = 0.5 }, 10)
		assert.are.equal(key, again)
		assert.is_false(newAgain)
		assert.is_true(learnt)
		assert.are.equal(10, entry.level)
		local _, _, _, closer = Recorder.AddSeen(list,
			{ npc = 79, rank = "rare", radius = 10, map = 1429, x = 0.5, y = 0.5 }, 10)
		assert.is_true(closer)
		assert.are.equal(10, entry.radius)
		local _, _, far = Recorder.AddSeen(list, { npc = 79, rank = "rare", map = 1429, x = 0.6, y = 0.5 }, 10)
		assert.is_true(far)
	end)
end)
