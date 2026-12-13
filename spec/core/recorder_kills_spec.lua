-- Core/RecorderKills.lua: where creatures are killed
describe("Core/RecorderKills.lua", function()
	local ns, frame, Recorder, heard, position, log, units, combat, inside, secret

	local function strsplitStub(sep, text)
		local parts = {}
		for part in (text .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do
			parts[#parts + 1] = part
		end
		return unpack(parts)
	end

	-- Map 1429 (Elwynn) is a rectangle of the world 1000 x 1000 yards
	local function vector(x, y)
		return { x = x, y = y, GetXY = function() return x, y end }
	end

	local function told()
		local list = {}
		for _, moment in ipairs(heard) do
			if moment.kind == "kill" then
				list[#list + 1] = moment.record
			end
		end
		return list
	end

	local ME = "Player-6937-051E09AD"
	local MATE = "Player-6855-094B88E4"
	local THUG = "Creature-0-4211-0-4160150-116-B2633F338F"
	local RABBIT = "Creature-0-64269-0-6845607-721-27C7F48127"

	-- What a unit shows: guid, name, level, typeID, and flags
	local function creature(guid, name, level, typeID, extra)
		local unit = { guid = guid, name = name, level = level, typeID = typeID, canAttack = true }
		for k, v in pairs(extra or {}) do
			unit[k] = v
		end
		return unit
	end

	local function shown(unit)
		for token, u in pairs(units) do
			if token == unit then
				return u
			end
		end
		return nil
	end

	before_each(function()
		ResetWoW()
		heard = {}
		combat, inside, secret = false, false, {}
		position = { map = 1429, x = 0.69712, y = 0.77527 }
		units = { nameplate2 = creature(THUG, "Bandido Defias", 8, 7) }
		log = { entries = { { questID = 83, title = "Ropa rojas" }, { questID = 7, title = "Limpieza kobold" },
			{ questID = 1921, title = "Recolección" } },
			objectives = {
				[83] = { { type = "item", text = "Pañuelo de lino rojo: 3/6" } },
				[7] = { { type = "monster", text = "Bandido Defias asesinado: 3/15" },
					{ type = "monster", text = "Lobo gris del bosque asesinado: 0/8" } },
				[1921] = { { type = "monster", text = "Gromug: 0/1" } },
			} }
		StubGlobals({
			strsplit = strsplitStub,
			GetTime = function() return 100 end,
			issecretvalue = function(v) return secret[v] == true end,
			UnitGUID = function(unit) local u = shown(unit) return u and u.guid end,
			UnitName = function(unit) local u = shown(unit) return u and u.name end,
			UnitLevel = function(unit) local u = shown(unit) return u and u.level end,
			UnitCreatureType = function(unit)
				local u = shown(unit)
				return u and "Tipo", u and u.typeID
			end,
			UnitIsPlayer = function(unit) local u = shown(unit) return u and u.player or false end,
			UnitPlayerControlled = function(unit) local u = shown(unit) return u and u.controlled or false end,
			UnitCanAttack = function(_, unit) local u = shown(unit) return u and u.canAttack or false end,
			UnitReaction = function(unit) local u = shown(unit) return u and u.reaction end,
			UnitIsGhost = function() return false end,
			InCombatLockdown = function() return combat end,
			IsInInstance = function() return inside end,
			CreateVector2D = vector,
			C_Map = {
				GetBestMapForUnit = function() return position.map end,
				GetMapInfo = function() return nil end,
				GetPlayerMapPosition = function()
					return { GetXY = function() return position.x, position.y end }
				end,
				GetWorldPosFromMapPos = function(mapID, v)
					if mapID ~= 1429 then
						return nil
					end
					return 0, vector(v.x * 1000, v.y * 1000)
				end,
			},
			C_QuestLog = {
				GetNumQuestLogEntries = function() return #log.entries end,
				GetInfo = function(index) return log.entries[index] end,
				GetQuestObjectives = function(questID) return log.objectives[questID] end,
			},
		})
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[1]
		for _, file in ipairs({ "Core/Util.lua", "Core/Recorder.lua", "Core/RecorderQuests.lua", "Core/RecorderLoot.lua",
			"Core/RecorderKills.lua" }) do
			LoadAddonFile(file, ns)
		end
		Recorder = ns.Recorder
		Recorder.Start("test", function(kind, record, why)
			heard[#heard + 1] = { kind = kind, record = record, why = why }
		end)
	end)

	describe("a kill", function()
		it("tells the creature a nameplate shows, with where the player stands, and nothing of who killed it", function()
			frame:Fire("PARTY_KILL", ME, THUG)
			local list = told()
			assert.are.equal(1, #list)
			local r = list[1]
			assert.are.same({ 116, "Bandido Defias", 8, 1429, 0.6971, 0.7753 }, { r.npc, r.name, r.level, r.map, r.x, r.y })
			for _, value in pairs(r) do
				assert.are_not.equal(ME, value)
			end
			assert.is_nil(r.attacker)
		end)

		it("tells whether the creature attacks on sight, when the game says so", function()
			units.nameplate2.reaction = 2
			frame:Fire("PARTY_KILL", ME, THUG)
			assert.are.equal("hostile", told()[1].reaction)
			units.nameplate2.reaction = 4
			frame:Fire("PARTY_KILL", ME, THUG)
			assert.are.equal("neutral", told()[2].reaction)
			units.nameplate2.reaction = nil
			frame:Fire("PARTY_KILL", ME, THUG)
			assert.is_nil(told()[3].reaction)
		end)

		it("tells a group mate's kill the same way", function()
			frame:Fire("PARTY_KILL", MATE, THUG)
			assert.are.equal(1, #told())
		end)

		it("waits for the fight to end before telling", function()
			combat = true
			frame:Fire("PARTY_KILL", ME, THUG)
			assert.are.equal(0, #told())
			combat = false
			frame:Fire("PLAYER_REGEN_ENABLED")
			assert.are.equal(1, #told())
			frame:Fire("PLAYER_REGEN_ENABLED") -- told once
			assert.are.equal(1, #told())
		end)

		it("keeps what the nameplate showed at the kill, even if it is gone when the fight ends", function()
			combat = true
			frame:Fire("PARTY_KILL", ME, THUG)
			units = {}
			combat = false
			frame:Fire("PLAYER_REGEN_ENABLED")
			assert.are.equal("Bandido Defias", told()[1].name)
		end)

		it("links the kill objectives that name the creature", function()
			frame:Fire("PARTY_KILL", ME, THUG)
			assert.are.same({ "7:1" }, told()[1].quests)
			units = { target = creature("Creature-0-1-0-1-1234-AA", "Gromug", 10, 7) }
			frame:Fire("PARTY_KILL", ME, "Creature-0-1-0-1-1234-AA")
			assert.are.same({ "1921:1" }, told()[2].quests)
			units = { target = creature("Creature-0-1-0-1-299-AA", "Lobo", 5, 1) }
			frame:Fire("PARTY_KILL", ME, "Creature-0-1-0-1-299-AA")
			assert.is_nil(told()[3].quests) -- "Lobo gris del bosque asesinado" is another creature
		end)

		it("leaves out what no unit shows, critters, totems, players, pets and what can't be attacked", function()
			units = {}
			frame:Fire("PARTY_KILL", ME, THUG) -- not shown
			units = { target = creature(RABBIT, "Conejo", 1, 8) }
			frame:Fire("PARTY_KILL", ME, RABBIT)
			units = { target = creature("Creature-0-1-0-1-5913-AA", "Tótem", 1, 11) }
			frame:Fire("PARTY_KILL", ME, "Creature-0-1-0-1-5913-AA")
			units = { target = creature(MATE, "Iggy", 10, 7, { player = true }) }
			frame:Fire("PARTY_KILL", ME, MATE)
			units = { target = creature("Creature-0-1-0-1-416-AA", "Diablillo", 5, 3, { controlled = true }) }
			frame:Fire("PARTY_KILL", ME, "Creature-0-1-0-1-416-AA")
			units = { target = creature("Creature-0-1-0-1-68-AA", "Guardia", 55, 7, { canAttack = false }) }
			frame:Fire("PARTY_KILL", ME, "Creature-0-1-0-1-68-AA")
			assert.are.same({}, told())
		end)

		it("leaves out a creature whose GUID or name the game hides", function()
			secret[THUG] = true
			frame:Fire("PARTY_KILL", ME, THUG)
			secret = { ["Bandido Defias"] = true }
			frame:Fire("PARTY_KILL", ME, THUG)
			assert.are.same({}, told())
		end)

		it("tells no level for a creature whose level is hidden (??)", function()
			units.nameplate2.level = -1
			frame:Fire("PARTY_KILL", ME, THUG)
			assert.is_nil(told()[1].level)
		end)

		it("tells nothing inside an instance, nor without a position", function()
			inside = true
			frame:Fire("PARTY_KILL", ME, THUG)
			inside = false
			position = { map = nil }
			frame:Fire("PARTY_KILL", ME, THUG)
			assert.are.same({}, told())
		end)

		it("does not listen once the recorder stops", function()
			Recorder.Stop("test")
			frame:Fire("PARTY_KILL", ME, THUG)
			assert.are.same({}, heard)
		end)
	end)

	describe("Reaction", function()
		it("is hostile for 1-3, neutral for 4, nothing for friendly or unknown", function()
			assert.are.equal("hostile", Recorder.Reaction(1))
			assert.are.equal("hostile", Recorder.Reaction(3))
			assert.are.equal("neutral", Recorder.Reaction(4))
			assert.is_nil(Recorder.Reaction(5))
			assert.is_nil(Recorder.Reaction(nil))
			secret[2] = true
			assert.is_nil(Recorder.Reaction(2))
		end)
	end)

	describe("ObjectiveNames", function()
		it("matches the name alone or followed by one word", function()
			assert.is_true(Recorder.ObjectiveNames("Gromug", "Gromug"))
			assert.is_true(Recorder.ObjectiveNames("Bandido Defias asesinado", "Bandido Defias"))
			assert.is_true(Recorder.ObjectiveNames("Defias Thug slain", "Defias Thug"))
			assert.is_false(Recorder.ObjectiveNames("Lobo gris del bosque asesinado", "Lobo"))
			assert.is_false(Recorder.ObjectiveNames("Bandido Defiasx", "Bandido Defias"))
			assert.is_false(Recorder.ObjectiveNames(nil, "Lobo"))
		end)

		it("KilledNames has a name exactly when QuestsKilling finds it (#492)", function()
			local objectives = { { "Gromug", "1:1" }, { "Bandido Defias asesinado", "2:1" }, { "Defias Thug slain", "3:1" },
				{ "Lobo gris del bosque asesinado", "4:1" }, { "A  B", "5:1" }, { "Solo", "6:1" } }
			local names = { "Gromug", "Bandido Defias", "Defias Thug", "Lobo", "Lobo gris del bosque", "Lobo gris",
				"A ", "A", "A  B", "Solo", "Bandido", "Defias Thug slain", "", "Nadie" }
			local killed = Recorder.KilledNames(objectives)
			for _, name in ipairs(names) do
				assert.are.equal(Recorder.QuestsKilling(objectives, name) ~= nil, killed[name] == true, name)
			end
		end)
	end)

	describe("keeping", function()
		local function kill(x, quests)
			return { npc = 116, name = "Bandido Defias", level = 8, locale = "esES", quests = quests, map = 1429, x = x,
				y = 0.5 }
		end

		it("keeps one record per creature and place, and adds the quests a kept one lacks", function()
			local kills = {}
			local _, key, new = Recorder.AddKill(kills, kill(0.5), 10)
			assert.is_true(new)
			assert.are.equal("116:1429:500:500", key)
			local entry, again, newAgain = Recorder.AddKill(kills, kill(0.505, { "7:1" }), 10) -- 5 yards
			assert.are.equal(key, again)
			assert.is_false(newAgain)
			assert.are.same({ "7:1" }, entry.quests)
			local _, _, far = Recorder.AddKill(kills, kill(0.53), 10) -- 30 yards
			assert.is_true(far)
			local other = kill(0.5)
			other.npc = 118
			local _, _, newCreature = Recorder.AddKill(kills, other, 10)
			assert.is_true(newCreature)
		end)

		it("gives a kept record the reaction it lacked, and says it learnt something", function()
			local kills = {}
			local entry = Recorder.AddKill(kills, kill(0.5), 10)
			local hostile = kill(0.5)
			hostile.reaction = "hostile"
			local _, _, _, learnt = Recorder.AddKill(kills, hostile, 10)
			assert.is_true(learnt)
			assert.are.equal("hostile", entry.reaction)
			hostile.reaction = "neutral" -- the first one told stays
			_, _, _, learnt = Recorder.AddKill(kills, hostile, 10)
			assert.is_false(learnt)
			assert.are.equal("hostile", entry.reaction)
		end)
	end)
end)
