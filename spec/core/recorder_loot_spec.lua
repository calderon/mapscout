-- Core/RecorderLoot.lua: where items that quests ask for drop
describe("Core/RecorderLoot.lua", function()
	local ns, frame, Recorder, heard, position, log, loot, target, mouseover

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

	local function told(kind)
		local list = {}
		for _, moment in ipairs(heard) do
			if moment.kind == (kind or "questitem") then
				list[#list + 1] = moment.record
			end
		end
		return list
	end

	-- A loot slot as Forever gives it: icon, name, quantity, currency, quality,
	-- locked, isQuestItem...; its link; its sources (GUID, quantity, ...)
	local function slot(itemID, name, sources, isQuest, quality, startsQuest)
		return { info = { 135437, name, 1, nil, quality or 1, false, isQuest or false, startsQuest },
			link = ("|cnIQ%d:|Hitem:%d::::::::18:1482:::::::::|h[%s]|h|r"):format(quality or 1, itemID, name),
			sources = sources }
	end

	local BUNDLE = "GameObject-0-18792-0-7718906-176793-CA3AA7D315"
	local WOLF = "Creature-0-47440-0-10566583-118-B8D2F07B3E"

	before_each(function()
		ResetWoW()
		heard = {}
		position = { map = 1429, x = 0.81234, y = 0.60111 }
		target, mouseover = nil, nil
		log = { entries = { { questID = 5545, title = "Un fardo de problemas" }, { questID = 52, title = "Proteger la frontera" } },
			objectives = {
				[5545] = { { type = "item", text = "Fardo de madera: 3/8", numRequired = 8 } },
				[52] = { { type = "monster", text = "Merodeador: 8/8", numRequired = 8 } },
			} }
		loot = {}
		StubGlobals({
			strsplit = strsplitStub,
			GetTime = function() return 100 end,
			UnitGUID = function(unit)
				return (unit == "target" and target) or (unit == "mouseover" and mouseover) or nil
			end,
			UnitName = function(unit)
				local guid = (unit == "target" and target) or (unit == "mouseover" and mouseover)
				return guid == WOLF and "Merodeador" or nil
			end,
			UnitIsDead = function() return target ~= nil end,
			UnitIsGhost = function() return false end,
			IsInInstance = function() return false end,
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
			GetNumLootItems = function() return #loot end,
			GetLootSlotInfo = function(i) return unpack(loot[i].info, 1, 10) end,
			GetLootSlotLink = function(i) return loot[i].link end,
			GetLootSourceInfo = function(i) return unpack(loot[i].sources) end,
		})
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[1]
		for _, file in ipairs({ "Core/Util.lua", "Core/Recorder.lua", "Core/RecorderQuests.lua", "Core/RecorderLoot.lua" }) do
			LoadAddonFile(file, ns)
		end
		Recorder = ns.Recorder
		Recorder.Start("test", function(kind, record, why)
			heard[#heard + 1] = { kind = kind, record = record, why = why }
		end)
	end)

	describe("counting loots (#624)", function()
		local OTHER = "Creature-0-47440-0-10566583-118-0000000001"

		it("counts each creature's corpse once, every item of any quality with its units", function()
			loot = { slot(2672, "Carne fibrosa de lobo", { WOLF, 2 }, false, 1), slot(117, "Hueso", { WOLF, 1 }, false, 0),
				slot(13872, "Fardo de madera", { BUNDLE, 1 }, true) }
			frame:Fire("LOOT_OPENED", false, false)
			local list = told("loot")
			assert.are.equal(1, #list) -- the bundle is an object: not counted
			assert.are.same({ 118, { 5545 } }, { list[1].npc, list[1].quests })
			assert.are.same({ { item = 2672, units = 2 }, { item = 117, units = 1 } }, list[1].items)
			frame:Fire("LOOT_OPENED", false, false) -- the same corpse opened again
			assert.are.equal(1, #told("loot"))
		end)

		it("counts a corpse that gave only money, and each corpse of a window apart", function()
			loot = { { info = { 133784, "12 Cobre", 0, nil, 0, false, false }, sources = { WOLF, 12, OTHER, 8 } },
				slot(2672, "Carne fibrosa de lobo", { OTHER, 1 }) }
			frame:Fire("LOOT_OPENED", false, false)
			local list = told("loot")
			assert.are.equal(2, #list)
			assert.are.same({}, list[1].items)
			assert.are.same({ { item = 2672, units = 1 } }, list[2].items)
		end)

		it("marks a quest item with the quest that needs it, and counts only quests still needing items", function()
			log.objectives[5545][1].text = "Carne fibrosa de lobo: 3/4"
			loot = { slot(2672, "Carne fibrosa de lobo", { WOLF, 1 }, true) }
			frame:Fire("LOOT_OPENED", false, false)
			local record = told("loot")[1]
			assert.are.same({ 5545 }, record.quests)
			assert.are.same({ { item = 2672, quest = 5545, units = 1 } }, record.items)
			log.objectives[5545][1].finished = true -- done: no longer counted against the quest
			loot = { slot(2672, "Carne fibrosa de lobo", { OTHER, 1 }, true) }
			frame:Fire("LOOT_OPENED", false, false)
			record = told("loot")[2]
			assert.are.same({}, record.quests)
			assert.is_nil(record.items[1].quest)
		end)

		it("counts nothing just after skinning or picking a pocket", function()
			StubGlobals({ C_Spell = { GetSpellName = function(id) return ({ [8613] = "Desollar", [8617] = "Desollar",
				[921] = "Robar" })[id] end } })
			Recorder.NoteCast("player", "Cast-1", 8617) -- another rank, the same name
			loot = { slot(2318, "Cuero ligero", { WOLF, 1 }) }
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.equal(0, #told("loot"))
			Recorder.NoteCast("party1", "Cast-2", 921) -- someone else's
			StubGlobals({ GetTime = function() return 103 end })
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.equal(1, #told("loot"))
		end)

		it("tells what a corpse gave when skinned, once, and not as its loot (#719)", function()
			StubGlobals({ C_Spell = { GetSpellName = function(id) return ({ [8613] = "Desollar", [8617] = "Desollar",
				[921] = "Robar" })[id] end } })
			loot = { slot(2672, "Carne fibrosa de lobo", { WOLF, 1 }) }
			frame:Fire("LOOT_OPENED", false, false) -- looted first
			Recorder.NoteCast("player", "Cast-1", 8617) -- then skinned (another rank)
			loot = { slot(2318, "Cuero ligero", { WOLF, 2 }), slot(783, "Pellejo ligero", { WOLF, 1 }) }
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.equal(1, #told("loot")) -- the skinning is not its loot
			assert.are.same({ { npc = 118, items = { { item = 2318, units = 2 }, { item = 783, units = 1 } } } },
				told("skin"))
			frame:Fire("LOOT_OPENED", false, false) -- the same corpse again
			assert.are.equal(1, #told("skin"))
		end)

		it("tells no skinning after picking a pocket, nor long after skinning (#719)", function()
			StubGlobals({ C_Spell = { GetSpellName = function(id) return ({ [8613] = "Desollar", [921] = "Robar" })[id] end } })
			Recorder.NoteCast("player", "Cast-1", 921)
			loot = { slot(5368, "Cosas robadas", { WOLF, 1 }) }
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.same({ 0, 0 }, { #told("skin"), #told("loot") })
			Recorder.NoteCast("player", "Cast-2", 8613)
			StubGlobals({ GetTime = function() return 103 end }) -- the window is over
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.same({ 0, 1 }, { #told("skin"), #told("loot") })
		end)

		it("remembers only the last LOOT_MEMORY corpses", function()
			Recorder.LOOT_MEMORY = 1
			loot = { slot(2672, "Carne fibrosa de lobo", { WOLF, 1 }) }
			frame:Fire("LOOT_OPENED", false, false)
			loot = { slot(2672, "Carne fibrosa de lobo", { OTHER, 1 }) }
			frame:Fire("LOOT_OPENED", false, false)
			loot = { slot(2672, "Carne fibrosa de lobo", { WOLF, 1 }) }
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.equal(3, #told("loot")) -- the first was forgotten
		end)

		it("adds up corpses, quests and items, an item in two slots of one corpse once", function()
			local counts = {}
			Recorder.AddLoot(counts, { npc = 118, quests = { 5545 }, items = { { item = 2672, units = 1 },
				{ item = 2672, units = 1 }, { item = 750, quest = 5545, units = 1 } } })
			Recorder.AddLoot(counts, { npc = 118, quests = {}, items = { { item = 2672, units = 3 } } })
			local entry = counts[118]
			assert.are.same({ 2, { [5545] = 1 } }, { entry.loots, entry.quests })
			assert.are.same({ item = 2672, times = 2, units = 5 }, entry.items["2672"])
			assert.are.same({ item = 750, quest = 5545, times = 1, units = 1 }, entry.items["750:5545"])
		end)
	end)

	describe("looting", function()
		it("tells an item a quest of the log asks for, with its source and where", function()
			loot = { slot(13872, "Fardo de madera", { BUNDLE, 1 }, true) }
			frame:Fire("LOOT_OPENED", false, false)
			local list = told()
			assert.are.equal(1, #list)
			local record = list[1]
			assert.are.same({ 13872, "Fardo de madera", { 5545 }, "object", 176793 },
				{ record.item, record.name, record.quests, record.source, record.sourceID })
			assert.are.same({ 1429, 0.8123, 0.6011 }, { record.map, record.x, record.y })
			assert.is_nil(record.sourceName)
		end)

		it("tells nothing of the items no quest asks for, nor anything with no item objectives", function()
			loot = { slot(2672, "Carne fibrosa de lobo", { WOLF, 1 }), slot(3300, "Pata de conejo", { WOLF, 1 }) }
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.equal(0, #told())
			log.objectives[5545] = {}
			loot = { slot(13872, "Fardo de madera", { BUNDLE, 1 }, true) }
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.equal(0, #told())
		end)

		it("names a creature that is the target or under the mouse", function()
			log.objectives[5545][1].text = "Carne fibrosa de lobo: 0/4"
			loot = { slot(2672, "Carne fibrosa de lobo", { WOLF, 1 }) }
			mouseover = WOLF
			frame:Fire("LOOT_OPENED", false, false)
			local record = told()[1]
			assert.are.same({ "npc", 118, "Merodeador" }, { record.source, record.sourceID, record.sourceName })
		end)

		it("tells one record per source of a slot (several bodies looted at once)", function()
			log.objectives[5545][1].text = "Carne fibrosa de lobo: 0/4"
			local other = "Creature-0-1-0-2-1922-AAAA"
			loot = { slot(2672, "Carne fibrosa de lobo", { WOLF, 1, other, 1 }) }
			frame:Fire("LOOT_OPENED", false, false)
			local list = told()
			assert.are.same({ 118, 1922 }, { list[1].sourceID, list[2].sourceID })
		end)

		it("leaves out a container from the bags when the client can't tell which item it is", function()
			loot = { slot(13872, "Fardo de madera", { "Item-6937-0-40000000BC6D3026", 1 }, true) }
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.equal(0, #told())
			StubGlobals({ C_Item = { GetItemIDByGUID = function() return 6643 end } })
			frame:Fire("LOOT_OPENED", false, false)
			local record = told()[1]
			assert.are.same({ "item", 6643 }, { record.source, record.sourceID })
			assert.is_nil(record.map) -- no place
		end)

		it("takes the dead target as the source when the client can't tell it", function()
			rawset(_G, "GetLootSourceInfo", nil)
			log.objectives[5545][1].text = "Carne fibrosa de lobo: 0/4"
			loot = { slot(2672, "Carne fibrosa de lobo", {}) }
			target = WOLF
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.equal(118, told()[1].sourceID)
		end)

		it("knows an item asked for by a quest's progress window this session, by its ID", function()
			log.objectives[5545] = {}
			Recorder.NoteRequired(5545, { { id = 13872, count = 8 } })
			loot = { slot(13872, "Fardo de madera", { BUNDLE, 1 }, true) }
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.same({ 5545 }, told()[1].quests)
			-- only while the quest is in the log
			log.entries = {}
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.equal(1, #told())
		end)

		it("lists every quest that asks for the item, once each", function()
			table.insert(log.entries, { questID = 9000 })
			log.objectives[9000] = { { type = "item", text = "Fardo de madera: 0/2" } }
			Recorder.NoteRequired(5545, { { id = 13872, count = 8 } })
			loot = { slot(13872, "Fardo de madera", { BUNDLE, 1 }, true) }
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.same({ 5545, 9000 }, told()[1].quests)
		end)

		it("listens only while the recorder runs", function()
			Recorder.Stop("test")
			loot = { slot(13872, "Fardo de madera", { BUNDLE, 1 }, true) }
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.equal(0, #told())
		end)
	end)

	describe("drops", function()
		it("tells every item of common quality or better, with its source and where, but no creature name", function()
			log.entries = {}
			mouseover = WOLF
			loot = { slot(2672, "Carne fibrosa de lobo", { WOLF, 1 }), slot(4865, "Garra rota", { WOLF, 1 }, false, 0),
				slot(15013, "Cinturón tosco", { WOLF, 1 }, false, 2) }
			frame:Fire("LOOT_OPENED", false, false)
			local list = told("drop")
			assert.are.equal(2, #list)
			assert.are.same({ 2672, "Carne fibrosa de lobo", "npc", 118, 1429, 0.8123, 0.6011 },
				{ list[1].item, list[1].name, list[1].source, list[1].sourceID, list[1].map, list[1].x, list[1].y })
			assert.are.equal(15013, list[2].item)
			assert.is_nil(list[1].sourceName)
			assert.is_nil(list[1].quests)
			assert.are.equal(0, #told())
		end)

		it("tells quest items of any quality: one that starts a quest, or one for a quest not taken yet", function()
			log.entries = {}
			loot = { slot(20000, "Libro viejo", { BUNDLE, 1 }, true, 0), slot(20001, "Carta arrugada", { WOLF, 1 }, false, 0,
				9001) }
			frame:Fire("LOOT_OPENED", false, false)
			local list = told("drop")
			assert.are.same({ 20000, 20001 }, { list[1].item, list[2].item })
		end)

		it("tells an item a quest asks for both as a quest item and as a drop", function()
			loot = { slot(13872, "Fardo de madera", { BUNDLE, 1 }, true) }
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.equal(1, #told())
			assert.are.equal(1, #told("drop"))
		end)

		it("leaves out money and currencies, which have no item link", function()
			loot = { { info = { 133784, "3 Cobre", 0, nil, 0 }, sources = { WOLF, 3 } } }
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.equal(0, #told("drop"))
		end)

		it("takes the quality from the link when the slot does not say it", function()
			assert.is_true(Recorder.IsDrop(1, false))
			assert.is_false(Recorder.IsDrop(0, false))
			assert.is_false(Recorder.IsDrop(nil, nil))
			loot = { slot(15013, "Cinturón tosco", { WOLF, 1 }, false, 2) }
			loot[1].info[5] = nil
			frame:Fire("LOOT_OPENED", false, false)
			assert.are.equal(1, #told("drop"))
		end)

		it("keeps one record per item, source and place (pure)", function()
			local drops = {}
			local function belt(x, sourceID)
				return { item = 15013, name = "Cinturón tosco", source = "npc", sourceID = sourceID or 118, map = 1429,
					x = x, y = 0.5 }
			end
			local _, key, new = Recorder.AddDrop(drops, belt(0.5), 10)
			assert.is_true(new)
			assert.are.equal("15013:npc:118:1429:500:500", key)
			assert.is_false(select(3, Recorder.AddDrop(drops, belt(0.505), 10)))
			assert.is_true(select(3, Recorder.AddDrop(drops, belt(0.52), 10)))
			assert.is_true(select(3, Recorder.AddDrop(drops, belt(0.5, 1922), 10)))
		end)
	end)

	describe("keeping (pure)", function()
		local function bundle(x, y, quests)
			return { item = 13872, name = "Fardo de madera", quests = quests or { 5545 }, source = "object",
				sourceID = 176793, map = 1429, x = x, y = y }
		end

		it("keeps one record per item, source and place, and every farther place", function()
			local drops = {}
			local _, key, new = Recorder.AddQuestItem(drops, bundle(0.5, 0.5), 10)
			assert.is_true(new)
			assert.are.equal("13872:object:176793:1429:500:500", key)
			-- 5 yards away: the same place
			assert.is_false(select(3, Recorder.AddQuestItem(drops, bundle(0.505, 0.5), 10)))
			-- 20 yards away: a new point
			assert.is_true(select(3, Recorder.AddQuestItem(drops, bundle(0.52, 0.5), 10)))
			-- another source at the same place: a record of its own
			local wolf = bundle(0.5, 0.5)
			wolf.source, wolf.sourceID = "npc", 118
			assert.is_true(select(3, Recorder.AddQuestItem(drops, wolf, 10)))
			local n = 0
			for _ in pairs(drops) do
				n = n + 1
			end
			assert.are.equal(3, n)
		end)

		it("adds the quests a kept record did not have", function()
			local drops = {}
			local entry = Recorder.AddQuestItem(drops, bundle(0.5, 0.5), 10)
			assert.is_false(Recorder.AddItemQuests(entry, bundle(0.5, 0.5)))
			assert.is_true(Recorder.AddItemQuests(entry, bundle(0.5, 0.5, { 9000, 5545 })))
			assert.are.same({ 5545, 9000 }, entry.quests)
		end)

		it("tells drops and quest items inside an instance with the instance, no place, no secret value (#432)", function()
			local secret = {}
			StubGlobals({
				IsInInstance = function() return true, "party" end,
				GetInstanceInfo = function() return "El Salón de los Feudales", "party", 1, "Normal", 5, 0, false, 3065 end,
				issecretvalue = function(value) return value == secret end,
			})
			mouseover = WOLF
			loot = { slot(13872, "Fardo de madera", { WOLF, 1, secret, 1 }, true) }
			frame:Fire("LOOT_OPENED", false, false)
			local drop, quest = told("drop"), told()
			assert.are.equal(1, #drop) -- the hidden source left out
			assert.are.same({ 3065, 1, "El Salón de los Feudales" },
				{ drop[1].instance, drop[1].difficulty, drop[1].instanceName })
			assert.is_nil(drop[1].map)
			assert.are.equal(1, #quest)
			assert.are.equal(3065, quest[1].instance)
			assert.is_nil(quest[1].sourceName) -- names are not asked there
			-- nothing else is told inside
			assert.is_nil(Recorder.Tell("kill", { npc = 1 }))
		end)

		it("keeps an instance's drops once per item, source, instance and difficulty (#432)", function()
			local drops = {}
			local cloth = { item = 2589, source = "npc", sourceID = 263389, instance = 3065, difficulty = 1 }
			local _, key, new = Recorder.AddDrop(drops, cloth, 10)
			assert.are.same({ "2589:npc:263389:i3065:1", true }, { key, new })
			assert.is_false(select(3, Recorder.AddDrop(drops, cloth, 10)))
			local heroic = { item = 2589, source = "npc", sourceID = 263389, instance = 3065, difficulty = 2 }
			assert.is_true(select(3, Recorder.AddDrop(drops, heroic, 10)))
			assert.is_true(select(3, Recorder.AddDrop(drops, { item = 2589, source = "npc", sourceID = 263389 }, 10)))
		end)

		it("keeps a container's loot (no place) once", function()
			local drops = {}
			local box = { item = 1, quests = { 2 }, source = "item", sourceID = 6643 }
			local _, key, new = Recorder.AddQuestItem(drops, box, 10)
			assert.are.same({ "1:item:6643", true }, { key, new })
			assert.is_false(select(3, Recorder.AddQuestItem(drops, box, 10)))
		end)
	end)
end)
