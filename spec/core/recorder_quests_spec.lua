-- Core/RecorderQuests.lua: quests offered, accepted and handed in
describe("Core/RecorderQuests.lua", function()
	local ns, frame, Recorder, heard, npc, position, window, log, now, gossip

	local function strsplitStub(sep, text)
		local parts = {}
		for part in (text .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do
			parts[#parts + 1] = part
		end
		return unpack(parts)
	end

	local function quests()
		local list = {}
		for _, moment in ipairs(heard) do
			if moment.kind == "quest" then
				list[#list + 1] = moment.record
			end
		end
		return list
	end

	-- name, texture, count, quality, isUsable, itemID, as Forever gives them
	local function item(id, count)
		return { "", 134400, count, 1, true, id }
	end

	before_each(function()
		ResetWoW()
		heard = {}
		now = 100
		gossip = { available = {}, active = {} }
		npc = { guid = "Creature-0-54043-0-5575955-1427-865148AA36", name = "Harlan Bagley" }
		position = { map = 1453, x = 0.51234, y = 0.71234 }
		window = {
			id = 333, title = "Harlan necesita un nuevo suministro",
			text = "Hola, Iggy. Un gnomo mago como tú, Gnomo, sabrá hacerlo. Iggyson no.",
			objective = "Lleva el paño a Rema.", progress = "", reward = "", money = 17, xp = 40,
			rewards = {}, choices = {}, required = {}, requiredMoney = 0,
		}
		log = { selected = 12, index = 7, info = { title = "Harlan necesita un nuevo suministro", level = 2,
			suggestedGroup = 0, frequency = 0 }, objectives = {
			{ type = "item", numRequired = 8, numFulfilled = 3, finished = false, text = "Paño de lana: 3/8" },
		}, text = "Texto del registro, Iggy.", logObjective = "Objetivo del registro." }
		StubGlobals({
			strsplit = strsplitStub,
			GetTime = function() return now end,
			UnitGUID = function(unit) return (unit == "questnpc" or unit == "npc") and npc.guid or nil end,
			UnitName = function(unit)
				if unit == "player" then
					return "Iggy"
				end
				return npc.name
			end,
			UnitRace = function() return "Gnomo", "Gnome" end,
			C_Item = { GetItemNameByID = function(id) return id == 6766 and "Pergamino viejo" or nil end },
			UnitSex = function() return 2 end,
			UnitClass = function() return "Mago", "MAGE" end,
			LOCALIZED_CLASS_NAMES_FEMALE = { MAGE = "Maga" },
			UnitIsGhost = function() return false end,
			C_GossipInfo = {
				GetOptions = function() return {} end,
				GetAvailableQuests = function() return gossip.available end,
				GetActiveQuests = function() return gossip.active end,
			},
			UnitFactionGroup = function() return "Alliance" end,
			IsInInstance = function() return false end,
			C_Map = {
				GetBestMapForUnit = function() return position.map end,
				GetMapInfo = function() return nil end,
				GetPlayerMapPosition = function()
					return { GetXY = function() return position.x, position.y end }
				end,
			},
			GetQuestID = function() return window.id end,
			GetTitleText = function() return window.title end,
			GetQuestText = function() return window.text end,
			GetObjectiveText = function() return window.objective end,
			GetProgressText = function() return window.progress end,
			GetRewardText = function() return window.reward end,
			GetRewardMoney = function() return window.money end,
			GetRewardXP = function() return window.xp end,
			GetQuestMoneyToGet = function() return window.requiredMoney end,
			GetNumQuestRewards = function() return #window.rewards end,
			GetNumQuestChoices = function() return #window.choices end,
			GetNumQuestItems = function() return #window.required end,
			GetQuestItemInfo = function(what, i)
				local list = ({ reward = window.rewards, choice = window.choices, required = window.required })[what]
				return unpack(list[i] or item(0, 0))
			end,
			C_QuestInfoSystem = { GetQuestRewardSpells = function() return window.spells or {} end },
			C_QuestLog = {
				GetNumQuestLogEntries = function() return log.entries and #log.entries or 0 end,
				GetLogIndexForQuestID = function(questID)
					if not log.entries then
						return log.index
					end
					for index, entry in ipairs(log.entries) do
						if entry.questID == questID then
							return index
						end
					end
					return nil
				end,
				GetInfo = function(index)
					if log.entries then
						return log.entries[index]
					end
					return log.info
				end,
				GetQuestTagInfo = function() return log.tag end,
				GetTimeAllowed = function() return log.time end,
				IsRepeatableQuest = function() return log.repeatable end,
				GetQuestObjectives = function() return log.objectives end,
				GetSelectedQuest = function() return log.selected end,
				SetSelectedQuest = function(id) log.selected = id end,
			},
			GetQuestLogQuestText = function()
				log.readWith = log.selected
				return log.text, log.logObjective
			end,
		})
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[1]
		LoadAddonFile("Core/Util.lua", ns)
		LoadAddonFile("Core/Recorder.lua", ns)
		LoadAddonFile("Core/RecorderQuests.lua", ns)
		Recorder = ns.Recorder
		Recorder.Start("test", function(kind, record, why)
			heard[#heard + 1] = { kind = kind, record = record, why = why }
		end)
	end)

	describe("the player's name, race and class in the texts", function()
		local words = { N = { "Iggy" }, R = { "Gnomo" }, C = { "Mago", "Maga" } }

		it("become $N, $R and $C, as whole words, also starting in lower case", function()
			assert.are.equal("Hola, $N. Un $R $C como tú, $R. ¡$C!",
				Recorder.Anonymize("Hola, Iggy. Un gnomo mago como tú, Gnomo. ¡Maga!", words))
		end)

		it("leave longer words alone", function()
			assert.are.equal("Iggyson, gnomos y Magos", Recorder.Anonymize("Iggyson, gnomos y Magos", words))
			assert.are.equal("Gnomoñ ñIggy", Recorder.Anonymize("Gnomoñ ñIggy", words))
			assert.are.equal("«$N» —$R— “$C”", Recorder.Anonymize("«Iggy» —Gnomo— “Mago”", words))
		end)

		it("is nothing for an empty text", function()
			assert.is_nil(Recorder.Anonymize("", words))
			assert.is_nil(Recorder.Anonymize(nil, words))
		end)
	end)

	it("listens to the quest windows only while it runs", function()
		assert.is_true(frame.events.QUEST_DETAIL)
		assert.is_true(frame.events.QUEST_COMPLETE)
		Recorder.Stop("test")
		assert.is_nil(frame.events.QUEST_DETAIL)
	end)

	it("tells a quest offered, with its texts, rewards and who gives it", function()
		window.rewards = { item(2592, 2) }
		window.choices = { item(279897, 1), item(280095, 1) }
		window.spells = { 1459 }
		frame:Fire("QUEST_DETAIL", 0)
		local record = quests()[1]
		assert.are.equal("offer", record.step)
		assert.are.equal(333, record.id)
		assert.are.equal("Harlan necesita un nuevo suministro", record.title)
		assert.are.equal("Hola, $N. Un $R $C como tú, $R, sabrá hacerlo. Iggyson no.", record.text)
		assert.are.equal("Lleva el paño a Rema.", record.objective)
		assert.are.same({ 17, 40 }, { record.money, record.xp })
		assert.are.same({ { id = 2592, count = 2 } }, record.rewards)
		assert.are.same({ { id = 279897, count = 1 }, { id = 280095, count = 1 } }, record.choices)
		assert.are.same({ 1459 }, record.spells)
		assert.are.same({ kind = "npc", id = 1427, spawn = "865148AA36", name = "Harlan Bagley", map = 1453,
			x = 0.5123, y = 0.7123 }, record.who)
		assert.are.equal("enUS", record.locale) -- GetLocale() of the tests
		assert.are.equal(2, record.sex)
	end)

	it("tells a quest started from a bag item, without a place", function()
		npc.guid = nil
		frame:Fire("QUEST_DETAIL", 6766)
		assert.are.same({ kind = "item", id = 6766, name = "Pergamino viejo" }, quests()[1].who)
	end)

	it("tells a bag item whose name the client does not know yet, without a name", function()
		npc.guid = nil
		frame:Fire("QUEST_DETAIL", 7000)
		assert.are.same({ kind = "item", id = 7000 }, quests()[1].who)
	end)

	describe("a quest shared by a player (#591)", function()
		it("has no giver: the player who shared it isn't one", function()
			npc.guid = "Player-1234-0ABCDEF0"
			npc.name = "Thrall"
			frame:Fire("QUEST_DETAIL", 0)
			local record = quests()[1]
			assert.are.equal(333, record.id)
			assert.is_nil(record.who)
		end)

		it("inside an instance, skips what the game keeps secret, never an error", function()
			local secret = {}
			npc.guid, npc.name = "Player-1234-SECRET", "Secreto"
			secret[npc.guid], secret[npc.name] = true, true
			window.text = "Un texto secreto"
			secret[window.text] = true
			StubGlobals({ issecretvalue = function(value) return secret[value] == true end })
			frame:Fire("QUEST_DETAIL", 0)
			local offer = quests()[1]
			assert.are.same({ 333, "Harlan necesita un nuevo suministro" }, { offer.id, offer.title })
			assert.is_nil(offer.who)
			assert.is_nil(offer.text) -- secret: left out
			assert.are.equal("Lleva el paño a Rema.", offer.objective) -- readable: kept
			window.reward = "Gracias"
			secret[window.reward] = true
			frame:Fire("QUEST_COMPLETE")
			assert.are.equal("complete", quests()[2].step)
			assert.is_nil(quests()[2].completion)
		end)
	end)

	it("tells a quest offered by an object, with its name", function()
		npc.guid = "GameObject-0-1-2-3-1561-000"
		npc.name = "Cartel de se busca"
		frame:Fire("QUEST_DETAIL", 0)
		assert.are.same({ kind = "object", id = 1561, name = "Cartel de se busca", map = 1453, x = 0.5123, y = 0.7123 },
			quests()[1].who)
	end)

	it("tells what the quest log says once accepted, without the player's progress", function()
		log.tag = { tagID = 81, isElite = true }
		log.time = 900
		frame:Fire("QUEST_ACCEPTED", 333)
		local record = quests()[1]
		assert.are.equal("accept", record.step)
		assert.are.same({ 2, true, 81, true, true }, { record.level, record.elite, record.tag, record.dungeon, record.timed })
		assert.is_nil(record.group)
		assert.is_nil(record.raid)
		assert.are.same({ { type = "item", amount = 8, text = "Paño de lana" } }, record.objectives)
		assert.are.equal("Texto del registro, $N.", record.text)
		assert.are.equal(333, log.readWith)
		assert.are.equal(12, log.selected) -- the quest the player had selected stays selected
		assert.is_nil(record.who)
	end)

	it("reads what an objective asks for, without the player's progress", function()
		assert.are.equal("Trozo de carne de jabalí", Recorder.ObjectiveText("Trozo de carne de jabalí: 3/4"))
		assert.are.equal("Boar Meat", Recorder.ObjectiveText("3/4 Boar Meat"))
		assert.are.equal("Explora la mina", Recorder.ObjectiveText("Explora la mina: 50%"))
		assert.are.equal("Habla con Rema.", Recorder.ObjectiveText("Habla con Rema."))
		assert.is_nil(Recorder.ObjectiveText(" : 0/8"))
	end)

	it("reads the objectives again a moment later when an item's name had not loaded", function()
		log.objectives = { { type = "item", numRequired = 8, numFulfilled = 0, text = " : 0/8" } }
		log.repeatable = true
		frame:Fire("QUEST_ACCEPTED", 333)
		assert.are.same({ { type = "item", amount = 8 } }, quests()[1].objectives)
		assert.is_true(quests()[1].repeatable)
		log.objectives = { { type = "item", numRequired = 8, numFulfilled = 0, text = "Escama cristalizada: 0/8" } }
		RunTimers()
		assert.are.equal(2, #quests())
		assert.are.equal("Escama cristalizada", quests()[2].objectives[1].text)
		RunTimers() -- only once
		assert.are.equal(2, #quests())
		local kept = {}
		Recorder.AddQuest(kept, quests()[1])
		local _, new = Recorder.AddQuest(kept, quests()[2])
		assert.is_true(new.fields)
		assert.are.equal("Escama cristalizada", kept[333].objectives[1].text)
	end)

	describe("the quests already in the log", function()
		local function loadLog()
			log.entries = {
				{ title = "Elwynn", isHeader = true },
				{ questID = 333, title = "Harlan necesita un nuevo suministro", level = 2, frequency = 0 },
				{ questID = 96394, title = "Una de Forever", level = 5, suggestedGroup = 3 },
				{ questID = 5, title = "Oculta", isHidden = true },
			}
		end

		local function scanned()
			local list = {}
			for _, record in ipairs(quests()) do
				if record.scan then
					list[#list + 1] = record
				end
			end
			return list
		end

		it("are told as accepted at the first QUEST_LOG_UPDATE, once, without giver nor place", function()
			loadLog()
			assert.are.equal(0, #quests())
			frame:Fire("QUEST_LOG_UPDATE")
			local list = scanned()
			assert.are.equal(2, #list)
			assert.are.same({ "accept", 333, "Harlan necesita un nuevo suministro", 2 },
				{ list[1].step, list[1].id, list[1].title, list[1].level })
			assert.are.same({ 96394, 3 }, { list[2].id, list[2].group })
			assert.are.same({ { type = "item", amount = 8, text = "Paño de lana" } }, list[1].objectives)
			assert.are.equal("Texto del registro, $N.", list[1].text)
			assert.is_nil(list[1].who)
			assert.are.equal(12, log.selected)
			frame:Fire("QUEST_LOG_UPDATE")
			RunTimers()
			assert.are.equal(2, #scanned())
		end)

		it("say the log's heading each is under and the character's faction (#743)", function()
			loadLog()
			StubGlobals({ UnitFactionGroup = function() return "Horde", "Horda" end })
			frame:Fire("QUEST_LOG_UPDATE")
			local list = scanned()
			assert.are.same({ "Elwynn", "Horde" }, { list[1].header, list[1].faction })
			assert.are.equal("Elwynn", list[2].header)
		end)

		it("are read a moment later when no QUEST_LOG_UPDATE comes, and an empty log waits for one", function()
			RunTimers()
			assert.are.equal(0, #quests()) -- not loaded yet
			loadLog()
			frame:Fire("QUEST_LOG_UPDATE")
			assert.are.equal(2, #scanned())
		end)

		it("are read again each time someone starts the recorder", function()
			loadLog()
			RunTimers()
			Recorder.Start("other", function() end)
			RunTimers()
			assert.are.equal(4, #scanned())
		end)

		it("wait for the end of a fight", function()
			loadLog()
			StubGlobals({ InCombatLockdown = function() return true end })
			frame:Fire("QUEST_LOG_UPDATE")
			assert.are.equal(0, #quests())
			StubGlobals({ InCombatLockdown = function() return false end })
			frame:Fire("PLAYER_REGEN_ENABLED")
			assert.are.equal(2, #scanned())
		end)

		it("are not read once the recorder stopped", function()
			loadLog()
			Recorder.Stop("test")
			RunTimers()
			assert.are.equal(0, #quests())
			assert.is_nil(frame.events.QUEST_LOG_UPDATE)
		end)

		it("say the rewards the log gives, where the client tells them", function()
			loadLog()
			local asked = {}
			StubGlobals({
				GetQuestLogRewardMoney = function() return 250 end,
				GetQuestLogRewardXP = function() return 0 end,
				GetNumQuestLogRewards = function() return 1 end,
				GetQuestLogRewardInfo = function(i, questID)
					asked[#asked + 1] = { i, questID, log.selected }
					return "", 134400, 2, 1, true, 2592
				end,
				GetNumQuestLogChoices = function() return 2 end,
				GetQuestLogChoiceInfo = function(i) return "", 134400, 1, 1, true, i == 1 and 279897 or 0 end,
			})
			window.spells = { 1459 }
			frame:Fire("QUEST_LOG_UPDATE")
			local record = scanned()[1]
			assert.are.same({ 250, nil, 1459 }, { record.money, record.xp, record.spells[1] })
			assert.are.same({ { id = 2592, count = 2 } }, record.rewards)
			assert.are.same({ { id = 279897, count = 1 } }, record.choices)
			assert.are.same({ 1, 333, 333 }, asked[1]) -- with the quest selected
		end)

		it("leave the rewards out when the client cannot tell them", function()
			loadLog()
			frame:Fire("QUEST_LOG_UPDATE")
			local record = scanned()[1]
			assert.are.same({}, { record.money, record.xp, record.rewards, record.choices, record.spells })
		end)

		it("add nothing to a quest already kept", function()
			local kept = {}
			Recorder.AddQuest(kept, { id = 333, step = "offer", title = "T", text = "A" })
			local _, new = Recorder.AddQuest(kept, { id = 333, step = "accept", title = "T", level = 2, scan = true })
			assert.is_nil(new)
			assert.is_nil(kept[333].level)
			_, new = Recorder.AddQuest(kept, { id = 334, step = "accept", title = "U", level = 4, scan = true })
			assert.is_true(new.quest)
			assert.is_nil(kept[334].givers)
			assert.is_nil(kept[334].scan)
		end)
	end)

	it("tells the quests an NPC's gossip window offers and takes", function()
		gossip.available = { { questID = 7802, title = "Un donativo de lana", questLevel = 60, frequency = 0,
			repeatable = true } }
		gossip.active = { { questID = 88, title = "¡Princesa debe morir!" } }
		frame:Fire("GOSSIP_SHOW")
		local listed, active = quests()[1], quests()[2]
		assert.are.same({ "listed", 7802, 60, true, 1427 }, { listed.step, listed.id, listed.level, listed.repeatable,
			listed.who.id })
		assert.is_nil(listed.frequency)
		assert.are.same({ "active", 88, 1427 }, { active.step, active.id, active.who.id })
		local kept = {}
		Recorder.AddQuest(kept, listed)
		Recorder.AddQuest(kept, active)
		assert.is_truthy(kept[7802].givers["npc:1427"])
		assert.is_truthy(kept[88].enders["npc:1427"])
	end)

	it("tells the quests of an NPC's quest greeting", function()
		StubGlobals({
			GetNumAvailableQuests = function() return 1 end,
			GetAvailableQuestInfo = function() return false, 0, true, false, 16 end,
			GetAvailableTitle = function() return "Dale de beber a Gerard" end,
			GetAvailableLevel = function() return 5 end,
			GetNumActiveQuests = function() return 1 end,
			GetActiveQuestID = function() return 88 end,
			GetActiveTitle = function() return "¡Princesa debe morir!" end,
		})
		frame:Fire("QUEST_GREETING")
		local listed, active = quests()[1], quests()[2]
		assert.are.same({ "listed", 16, "Dale de beber a Gerard", 5, true, 1427 },
			{ listed.step, listed.id, listed.title, listed.level, listed.repeatable, listed.who.id })
		assert.are.same({ "active", 88, 1427 }, { active.step, active.id, active.who.id })
	end)

	it("tells what a quest asks for at the turn-in, but not the rewards the window still has", function()
		window.progress = "¿Tienes el paño, Iggy?"
		window.required = { item(2592, 60) }
		window.choices = { item(279897, 1) } -- the last quest's, still in the window
		window.requiredMoney = 500
		frame:Fire("QUEST_PROGRESS")
		local record = quests()[1]
		assert.are.equal("progress", record.step)
		assert.are.equal("¿Tienes el paño, $N?", record.progress)
		assert.are.same({ { id = 2592, count = 60 } }, record.required)
		assert.are.equal(500, record.requiredMoney)
		assert.is_nil(record.choices)
		assert.are.equal(1427, record.who.id)
	end)

	it("knows an NPC who asks for an exchange straight away gives it, and that it repeats", function()
		log.index = nil -- not in the player's log
		window.required = { item(159, 1) }
		frame:Fire("QUEST_PROGRESS")
		assert.is_nil(quests()[1].repeatable)
		frame:Fire("QUEST_COMPLETE")
		frame:Fire("QUEST_TURNED_IN", 333, 0, 0)
		frame:Fire("QUEST_PROGRESS") -- asked for again
		local record = quests()[3]
		assert.is_true(record.direct)
		assert.is_true(record.repeatable)
		local kept = {}
		local _, new = Recorder.AddQuest(kept, record)
		assert.are.same({ 1427, 1427 }, { new.giver.id, new.ender.id })
		assert.is_truthy(kept[333].givers["npc:1427"])
		assert.is_truthy(kept[333].enders["npc:1427"])
		assert.is_true(kept[333].repeatable)
	end)

	it("does not take a quest of the player's log for one the NPC gives", function()
		frame:Fire("QUEST_PROGRESS")
		assert.is_nil(quests()[1].direct)
		assert.is_nil(quests()[1].repeatable)
	end)

	it("tells the rewards and who takes the quest when it is handed in", function()
		window.reward = "Gracias, Iggy."
		window.choices = { item(279897, 1) }
		frame:Fire("QUEST_COMPLETE")
		local record = quests()[1]
		assert.are.equal("complete", record.step)
		assert.are.equal("Gracias, $N.", record.completion)
		assert.are.same({ { id = 279897, count = 1 } }, record.choices)
		assert.are.equal(1427, record.who.id)
	end)

	it("names the next quest when the same NPC offers one right after the hand-in", function()
		frame:Fire("QUEST_COMPLETE")
		frame:Fire("QUEST_TURNED_IN", 333, 40, 17)
		window.id = 334
		now = now + 5
		frame:Fire("QUEST_DETAIL", 0)
		assert.are.equal(333, quests()[2].follows)
		window.id = 333
		frame:Fire("QUEST_DETAIL", 0) -- offered again after handing it in: it repeats
		assert.is_true(quests()[3].repeatable)
		assert.is_nil(quests()[2].repeatable)
	end)

	it("does not when the quest was not handed in, too long after, or by another NPC", function()
		frame:Fire("QUEST_COMPLETE") -- closed without taking the reward
		window.id = 334
		frame:Fire("QUEST_DETAIL", 0)
		assert.is_nil(quests()[2].follows)
		window.id = 333
		frame:Fire("QUEST_COMPLETE")
		frame:Fire("QUEST_TURNED_IN", 333, 40, 17)
		now = now + Recorder.NEXT_WINDOW + 1
		window.id = 334
		frame:Fire("QUEST_DETAIL", 0)
		assert.is_nil(quests()[4].follows)
		window.id = 333
		frame:Fire("QUEST_COMPLETE")
		frame:Fire("QUEST_TURNED_IN", 333, 40, 17)
		npc.guid = "Creature-0-1-0-1-999-AA"
		window.id = 334
		frame:Fire("QUEST_DETAIL", 0)
		assert.is_nil(quests()[6].follows)
	end)

	describe("items received on accepting a quest", function()
		local QUEST, FOOD = 12, 0
		local classes

		local function line(id, name, count)
			local link = ("|cnIQ1:|Hitem:%d::::::::18:1482:::::::::|h[%s]|h|r"):format(id, name)
			return count and ("Recibes: %s x%d"):format(link, count) or ("Recibes: %s"):format(link)
		end

		local function provided()
			local list = {}
			for _, record in ipairs(quests()) do
				if record.step == "provided" then
					list[#list + 1] = record
				end
			end
			return list
		end

		before_each(function()
			classes = { [2832] = QUEST, [5057] = FOOD, [1274] = QUEST }
			StubGlobals({
				LOOT_ITEM_PUSHED_SELF = "Recibes: %s",
				LOOT_ITEM_PUSHED_SELF_MULTIPLE = "Recibes: %s x%d",
				C_Item = { GetItemInfoInstant = function(id) return id, "", "", "", 0, classes[id], 0 end },
			})
		end)

		it("reads the item, count and name of a line, and nothing else", function()
			local single, multiple = "Recibes: %s", "Recibes: %s x%d"
			assert.are.same({ 2832, 1, "Receta de Verna" },
				{ Recorder.ReceivedItem(line(2832, "Receta de Verna"), single, multiple) })
			assert.are.same({ 5057, 5, "Sandía madura" },
				{ Recorder.ReceivedItem(line(5057, "Sandía madura", 5), single, multiple) })
			assert.is_nil(Recorder.ReceivedItem(line(1274, "Lúpulos"):gsub("Recibes:", "Recibes botín:"), single, multiple))
			assert.is_nil(Recorder.ReceivedItem("Recibes moneda: 5", single, multiple))
			assert.are.same({ 2832, 1, "Recipe" }, { Recorder.ReceivedItem(
				"You receive item: |cnIQ1:|Hitem:2832::|h[Recipe]|h|r.", "You receive item: %s.", "You receive item: %sx%d.") })
		end)

		it("tells the quest items received just before or after QUEST_ACCEPTED, a moment later", function()
			frame:Fire("CHAT_MSG_LOOT", line(2832, "Receta de Verna"))
			now = now + 0.3
			frame:Fire("QUEST_ACCEPTED", 333)
			now = now + 1
			frame:Fire("CHAT_MSG_LOOT", line(1274, "Lúpulos", 2))
			assert.are.equal(0, #provided())
			RunTimers()
			local record = provided()[1]
			assert.are.same({ 333, "Harlan necesita un nuevo suministro" }, { record.id, record.title })
			assert.are.same({ { id = 2832, count = 1 }, { id = 1274, count = 2 } }, record.provided)
		end)

		it("leaves out what is not a quest item, and tells nothing then", function()
			frame:Fire("CHAT_MSG_LOOT", line(5057, "Sandía madura", 5))
			frame:Fire("QUEST_ACCEPTED", 333)
			RunTimers()
			assert.are.equal(0, #provided())
		end)

		it("leaves out what came too long before, a reward, and what a merchant gives", function()
			frame:Fire("CHAT_MSG_LOOT", line(2832, "Receta de Verna"))
			now = now + Recorder.PROVIDED_WINDOW + 1
			window.rewards = { item(1274, 1) }
			frame:Fire("QUEST_COMPLETE")
			frame:Fire("CHAT_MSG_LOOT", line(1274, "Lúpulos"))
			frame:Fire("QUEST_FINISHED")
			frame:Fire("CHAT_MSG_LOOT", line(1274, "Lúpulos")) -- the reward, told a moment late
			frame:Fire("MERCHANT_SHOW")
			frame:Fire("CHAT_MSG_LOOT", line(2832, "Receta de Verna"))
			frame:Fire("MERCHANT_CLOSED")
			frame:Fire("QUEST_ACCEPTED", 333)
			RunTimers()
			assert.are.equal(0, #provided())
		end)

		it("gives an item to the next quest accepted, not to the one before", function()
			frame:Fire("QUEST_ACCEPTED", 333)
			now = now + 2
			frame:Fire("CHAT_MSG_LOOT", line(2832, "Receta de Verna"))
			now = now + 0.3
			frame:Fire("QUEST_ACCEPTED", 334)
			RunTimers()
			local list = provided()
			assert.are.equal(1, #list)
			assert.are.equal(334, list[1].id)
		end)

		it("is kept with the quest", function()
			local kept = {}
			Recorder.AddQuest(kept, { id = 333, step = "accept", title = "T", level = 2 })
			local _, new = Recorder.AddQuest(kept, { id = 333, step = "provided", title = "T",
				provided = { { id = 2832, count = 1 } } })
			assert.is_true(new.fields)
			assert.are.same({ { id = 2832, count = 1 } }, kept[333].provided)
		end)
	end)

	describe("keeping quests (AddQuest)", function()
		local giver = { kind = "npc", id = 1427, spawn = "AA", name = "Harlan", map = 1453, x = 0.5, y = 0.7 }

		it("keeps one record per quest, with what each step told", function()
			local kept = {}
			local _, new = Recorder.AddQuest(kept, { id = 333, step = "offer", title = "T", text = "A", who = giver })
			assert.is_true(new.quest)
			assert.are.equal(giver, new.giver)
			Recorder.AddQuest(kept, { id = 333, step = "accept", title = "T", level = 2, text = "B" })
			local entry = kept[333]
			assert.are.same({ "T", "A", 2 }, { entry.title, entry.text, entry.level }) -- the text first seen stays
			assert.are.same({ kind = "npc", id = 1427, name = "Harlan", seen = { { 1453, 0.5, 0.7, "AA" } } },
				entry.givers["npc:1427"])
		end)

		it("adds to a quest already known, from the log, only its heading and a new faction", function()
			local kept = {}
			Recorder.AddQuest(kept, { id = 333, step = "offer", title = "T", text = "A", who = giver })
			local _, new = Recorder.AddQuest(kept, { id = 333, step = "accept", scan = true, title = "T", text = "Z",
				header = "Gnomeregan", faction = "Alliance" })
			assert.is_true(new.fields)
			assert.are.same({ "A", "Gnomeregan" }, { kept[333].text, kept[333].header })
			assert.are.same({ Alliance = true }, kept[333].factions)
			_, new = Recorder.AddQuest(kept, { id = 333, step = "accept", scan = true, header = "Otra", faction = "Alliance" })
			assert.is_nil(new) -- nothing new
			Recorder.AddQuest(kept, { id = 333, step = "accept", title = "T", faction = "Horde" })
			assert.are.same({ Alliance = true, Horde = true }, kept[333].factions)
			assert.are.equal("Gnomeregan", kept[333].header) -- the first heading stays
		end)

		it("adds nothing when the same NPC offers the same quest again", function()
			local kept = {}
			Recorder.AddQuest(kept, { id = 333, step = "offer", title = "T", who = giver })
			local _, new = Recorder.AddQuest(kept, { id = 333, step = "offer", title = "T", who = giver })
			assert.is_nil(new)
		end)

		it("adds a new ender, a new place and the next quest", function()
			local kept = {}
			Recorder.AddQuest(kept, { id = 333, step = "offer", title = "T", who = giver })
			local _, new = Recorder.AddQuest(kept, { id = 333, step = "complete", title = "T",
				who = { kind = "npc", id = 1428, spawn = "BB", name = "Rema", map = 1453, x = 0.6, y = 0.3 } })
			assert.are.equal("Rema", new.ender.name)
			local moved = { kind = "npc", id = 1427, spawn = "AA", name = "Harlan", map = 1453, x = 0.55, y = 0.7 }
			_, new = Recorder.AddQuest(kept, { id = 333, step = "offer", title = "T", who = moved })
			assert.is_true(new.place)
			assert.is_nil(new.giver)
			Recorder.AddQuest(kept, { id = 334, step = "offer", title = "U", who = giver, follows = 333 })
			assert.are.equal(334, kept[333].next)
		end)

		it("keeps the text a character of the other sex saw, with the sex of each", function()
			local kept = {}
			Recorder.AddQuest(kept, { id = 60, step = "offer", title = "T", sex = 2, text = "Hola, chico." })
			Recorder.AddQuest(kept, { id = 60, step = "offer", title = "T", sex = 2, text = "Hola, chico." })
			assert.is_nil(kept[60].other)
			Recorder.AddQuest(kept, { id = 60, step = "complete", title = "T", sex = 3, completion = "Gracias." })
			local _, new = Recorder.AddQuest(kept, { id = 60, step = "offer", title = "T", sex = 3, text = "Hola, chica." })
			assert.is_true(new.fields)
			assert.are.same({ text = 2, completion = 3 }, kept[60].sexes)
			assert.are.same({ text = "Hola, chica." }, kept[60].other)
			assert.are.equal("Hola, chico.", kept[60].text)
			Recorder.AddQuest(kept, { id = 60, step = "complete", title = "T", sex = 3, completion = "Gracias." })
			assert.is_nil(kept[60].other.completion)
		end)

		it("keeps a bag item that starts a quest, without a place", function()
			local kept = {}
			Recorder.AddQuest(kept, { id = 9, step = "offer", title = "T", who = { kind = "item", id = 6766 } })
			assert.are.same({ kind = "item", id = 6766 }, kept[9].givers["item:6766"])
		end)
	end)
end)
