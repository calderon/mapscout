-- Core/QuestInfo.lua: what is known of a quest, for its details window
describe("Core/QuestInfo.lua", function()
	local ns

	before_each(function()
		ResetWoW()
		ns = LoadAddonFile("Core/Init.lua")
		ns.SelectQuest = function(id) return C_QuestLog.SetSelectedQuest(id) end -- Core/Util.lua's, without the rest
		LoadAddonFile("Core/QuestInfo.lua", ns)
	end)

	local PACK = {
		[13] = {
			level = 14, money = 600, xp = 975,
			rewards = { { 2589, 2 } }, choices = { { 6076, 1 }, { 60, 1 } },
			objectives = { { "monster", 15 }, { "monster", 15 } },
			texts = {
				esES = {
					title = "Las Milicias del Pueblo",
					text = "Hola, $N. ¿Listo, $gamigo:amiga;?",
					objective = "Mata 15 saqueadores Defias.",
					objectives = { "Saqueador Defias", "" },
				},
			},
		},
	}

	it("takes the pack's quest in the player's language", function()
		local info = ns.QuestInfo.Get(13, "?", "esES", PACK, false)
		assert.are.equal("Las Milicias del Pueblo", info.title)
		assert.are.same({ 14, 600, 975 }, { info.level, info.money, info.xp })
		assert.are.same({ { id = 2589, count = 2 } }, info.rewards)
		assert.are.same({ { id = 6076, count = 1 }, { id = 60, count = 1 } }, info.choices)
		assert.are.same({ { text = "Saqueador Defias", amount = 15 }, { amount = 15 } }, info.objectives)
		assert.are.same({ "mapscout" }, info.origins)
		assert.is_true(info.known)
	end)

	it("uses the same language's other texts (esMX and esES)", function()
		assert.are.equal("Las Milicias del Pueblo", ns.QuestInfo.Get(13, "?", "esMX", PACK, false).title)
	end)

	it("keeps rewards but no texts in another language, and asks QuestieDB for those", function()
		local info = ns.QuestInfo.Get(13, "From the result", "enUS", PACK,
			{ title = "Riverpaw Gnoll Bounty", level = 10, lines = { "Kill gnolls.", "Bring paws." }, origin = "questiedb" })
		assert.are.equal("Riverpaw Gnoll Bounty", info.title)
		assert.are.equal(14, info.level) -- the pack's wins
		assert.are.equal("Kill gnolls.\nBring paws.", info.objective)
		assert.are.same({ { amount = 15 }, { amount = 15 } }, info.objectives)
		assert.are.same({ "mapscout", "questiedb" }, info.origins)
	end)

	it("reads the player's own record when the pack lacks the quest (#519)", function()
		ns.db = { contribution = { quests = { [831] = { id = 831, title = "Informa a Orgnil", locale = "esES", level = 7,
			text = "Ve a ver a Orgnil.", objective = "Habla con Orgnil.", xp = 160, rewards = { { id = 2589, count = 2 } },
			objectives = { { type = "log", amount = 1, text = "Orgnil" } },
			givers = { ["npc:3188"] = { kind = "npc", id = 3188, name = "Master Gadrin" } },
			enders = { ["npc:3142"] = { kind = "npc", id = 3142, name = "Orgnil Escaralma" } } } } } }
		local info = ns.QuestInfo.Get(831, "?", "esES", {}, false)
		assert.are.same({ "Informa a Orgnil", 7, "Ve a ver a Orgnil.", 160, true },
			{ info.title, info.level, info.text, info.xp, info.known })
		assert.are.same({ { id = 2589, count = 2 } }, info.rewards)
		assert.are.same({ "pending" }, info.origins)
		local who = ns.QuestInfo.Who(831, "esES", {}, nil, ns.QuestInfo.OwnRecord(831))
		assert.are.same({ { name = "Master Gadrin", kind = "npc", id = 3188 } }, who.givers)
		assert.are.equal("Orgnil Escaralma", who.enders[1].name)
		-- another language: its title, no texts
		local en = ns.QuestInfo.Get(831, "?", "enUS", {}, false)
		assert.are.same({ "Informa a Orgnil", nil }, { en.title, en.text })
	end)

	it("says when nothing is known, with the result's name", function()
		local info = ns.QuestInfo.Get(99, "Una misión", "esES", {}, false)
		assert.are.equal("Una misión", info.title)
		assert.is_false(info.known)
		assert.are.same({}, info.origins)
	end)

	it("puts the character in the texts", function()
		local who = { name = "Iggy", race = "Humano", class = "Mago", female = false }
		assert.are.equal("Hola, Iggy. ¿Listo, amigo? Eres Humano, Mago.",
			ns.QuestInfo.Fill("Hola, $N. ¿Listo, $gamigo:amiga;? Eres $r, $C.", who))
		who.female = true
		assert.are.equal("¿lista, amiga?", ns.QuestInfo.Fill("¿$Glisto:lista;, $gamigo:amiga;?", who))
		assert.are.equal("Hola, $N.", ns.QuestInfo.Fill("Hola, $N.", {}))
	end)

	it("reads a quest of the log from the game, with the player's progress", function()
		local selected = 50
		StubGlobals({
			C_QuestLog = {
				GetLogIndexForQuestID = function(id) return id == 376 and 4 or nil end,
				GetInfo = function() return { title = "Los Malditos", level = 2 } end,
				GetSelectedQuest = function() return selected end,
				SetSelectedQuest = function(id) selected = id end,
				GetQuestObjectives = function()
					return { { text = "Garra de carroñero: 6/6", finished = true },
						{ text = "Ala de Murciumbrío: 2/6", finished = false } }
				end,
			},
			GetQuestLogQuestText = function()
				assert.are.equal(376, selected) -- read with the quest selected
				return "Mis deberes son...", "El novicio Elreth necesita..."
			end,
			GetQuestLogRewardMoney = function() return 0 end,
			GetQuestLogRewardXP = function() return 170 end,
			GetNumQuestLogRewards = function() return 0 end,
			GetNumQuestLogChoices = function() return 2 end,
			GetQuestLogChoiceInfo = function(i) return "?", nil, 1, nil, nil, i == 1 and 2575 or 2576 end,
		})
		local info = ns.QuestInfo.FromLog(376)
		assert.are.equal(50, selected) -- the old selection is back
		assert.are.equal("Los Malditos", info.title)
		assert.are.same({ 2, 170 }, { info.level, info.xp })
		assert.is_nil(info.money)
		assert.are.equal("Mis deberes son...", info.text)
		assert.are.same({ { id = 2575, count = 1 }, { id = 2576, count = 1 } }, info.choices)
		assert.are.same({ { text = "Garra de carroñero: 6/6", done = true },
			{ text = "Ala de Murciumbrío: 2/6", done = false } }, info.objectives)
		assert.is_true(info.fromLog)
		assert.is_nil(ns.QuestInfo.FromLog(99)) -- not in the log
	end)

	describe("who gives it and takes it back (#454)", function()
		local DATA = {
			quests = { [13] = { givers = { { "npc", 233 } }, enders = { { "object", 47 }, { "npc", 999 } } } },
			npcs = { [233] = { esMX = "Granjero Saldean" } }, -- esES and esMX share their names
			objects = { [47] = { esES = "Se busca: Teniente Fangore" } },
		}
		local OTHER = { -- another source's answer for quest 14 (API/Lookups.lua "questWho")
			givers = { { name = "Rane Yorick", kind = "npc", id = 7 }, { name = "Una carta manchada", kind = "item", id = 300 },
				{ name = "", kind = "npc", id = 9 }, { name = "Bad kind", kind = "spell", id = 1 } },
			enders = { { name = "Dalar Tejalba", kind = "npc", id = 8 } },
			requiredLevel = 10,
		}

		it("takes our pack's givers and enders, named in the player's language", function()
			local who = ns.QuestInfo.Who(13, "esES", DATA, nil)
			assert.are.same({ { name = "Granjero Saldean", kind = "npc", id = 233 } }, who.givers)
			assert.are.same({ { name = "Se busca: Teniente Fangore", kind = "object", id = 47 } }, who.enders) -- 999 has no name
			assert.is_nil(who.requiredLevel)
		end)

		it("takes another source's for what our pack doesn't know, and the level it needs", function()
			local who = ns.QuestInfo.Who(14, "esES", DATA, OTHER)
			assert.are.same({ { name = "Rane Yorick", kind = "npc", id = 7 },
				{ name = "Una carta manchada", kind = "item", id = 300 } }, who.givers)
			assert.are.same({ { name = "Dalar Tejalba", kind = "npc", id = 8 } }, who.enders)
			assert.are.equal(10, who.requiredLevel)
		end)

		it("knows nobody without a pack or another source", function()
			assert.are.same({ givers = {}, enders = {} }, ns.QuestInfo.Who(13, "esES", nil, nil))
		end)
	end)

	describe("its chain (#605)", function()
		-- 1 -> 2 -> 3, and 10 also leads to 3 (several earlier quests)
		local DATA = { quests = { [1] = { next = 2 }, [2] = { next = 3 }, [3] = {}, [10] = { next = 3 } } }

		local function links(other)
			return function(questID)
				return ns.QuestInfo.Links(questID, DATA, other)
			end
		end

		it("follows our next links both ways, with every quest that leads to a step", function()
			local steps, current = ns.QuestInfo.Chain(2, links())
			assert.are.same({ { 1 }, { 2 }, { 3 } }, steps)
			assert.are.equal(2, current)
			steps, current = ns.QuestInfo.Chain(3, links())
			assert.are.same({ { 1 }, { 2, 10 }, { 3 } }, steps)
			assert.are.equal(3, current)
		end)

		it("has none for a quest with no known earlier or next quest", function()
			assert.is_nil(ns.QuestInfo.Chain(99, links()))
		end)

		it("takes another source's links only where ours say nothing", function()
			local other = function(questID)
				if questID == 3 then return { before = { 7 }, after = 4 } end -- ours know 3's earlier ones
				if questID == 1 then return { before = { 0, 5 } } end -- before ours start
				if questID == 4 then return { after = 1 } end -- a loop: stops
			end
			local steps, current = ns.QuestInfo.Chain(2, links(other))
			assert.are.same({ { 5 }, { 1 }, { 2 }, { 3 }, { 4 } }, steps)
			assert.are.equal(3, current)
		end)

		it("stops after so many steps", function()
			local long = { quests = {} }
			for i = 1, 100 do
				long.quests[i] = { next = i + 1 }
			end
			local steps = ns.QuestInfo.Chain(50, function(id) return ns.QuestInfo.Links(id, long) end)
			assert.are.equal(ns.QuestInfo.CHAIN_MAX * 2 + 1, #steps)
		end)

		it("says which quests are done or in the log", function()
			StubGlobals({ C_QuestLog = {
				IsQuestFlaggedCompleted = function(id) return id == 1 end,
				GetLogIndexForQuestID = function(id) return id == 2 and 4 or nil end,
			} })
			assert.are.equal("done", ns.QuestInfo.State(1))
			assert.are.equal("log", ns.QuestInfo.State(2))
			assert.is_nil(ns.QuestInfo.State(3))
		end)

		describe("what is still to do in the chain (#667)", function()
			local function q(id, state, current)
				return { id = id, title = "Q" .. id, state = state, current = current }
			end

			it("shows one quest per title in a step, the one that says most", function()
				local a, b = q(2, nil), q(10, "log")
				b.title = a.title
				local step = ns.QuestInfo.TidyStep({ a, b }, true)
				assert.are.equal(1, #step)
				assert.are.equal(10, step[1].id)
			end)

			it("no cross in an earlier step another way of which was taken", function()
				local step = ns.QuestInfo.TidyStep({ q(2, nil), q(10, "log") }, true)
				assert.is_nil(step[1].state)
				step = ns.QuestInfo.TidyStep({ q(2, nil), q(10, nil) }, true)
				assert.are.same({ "todo", "todo" }, { step[1].state, step[2].state })
				step = ns.QuestInfo.TidyStep({ q(4, nil) }, false)
				assert.is_nil(step[1].state)
			end)

			it("leaves out the quests of the other faction or another class", function()
				StubGlobals({ C_QuestLog = {
					IsQuestFlaggedCompleted = function() return false end,
					GetLogIndexForQuestID = function() return nil end,
				} })
				ns.Packs = { Get = function() return DATA end }
				ns.Lookups = { Ask = function(name, questID)
					if name == "questBlocked" and questID == 10 then return { reason = "race" } end
					if name == "questBlocked" and questID == 1 then return { reason = "level", level = 9 } end
				end }
				local info = ns.QuestInfo.AddChain({ questID = 3, title = "Three" })
				assert.are.same({ 1, 2, 3 }, { info.chain[1][1].id, info.chain[2][1].id, info.chain[3][1].id })
				assert.are.equal(1, #info.chain[2])
			end)

			it("marks the earlier quests not done, never the later ones", function()
				StubGlobals({ C_QuestLog = {
					IsQuestFlaggedCompleted = function(id) return id == 10 end,
					GetLogIndexForQuestID = function() return nil end,
				} })
				ns.Packs = { Get = function() return DATA end }
				local info = ns.QuestInfo.AddChain({ questID = 2, title = "Two" })
				assert.are.equal("todo", info.chain[1][1].state)
				assert.is_nil(info.chain[2][1].state)
				assert.is_nil(info.chain[3][1].state)
				info = ns.QuestInfo.AddChain({ questID = 3, title = "Three" })
				assert.are.equal("done", info.chain[2][2].state)
			end)
		end)
	end)

	describe("the reputation it needs (#668)", function()
		local function setup(standing)
			StubGlobals({
				FACTION_STANDING_LABEL4 = "Neutral", FACTION_STANDING_LABEL5 = "Friendly",
				C_Reputation = { GetFactionDataByID = function(id)
					if id == 92 then return { name = "Gelkis Clan Centaur", reaction = ns.QuestInfo.Standing(standing),
						currentStanding = standing } end
				end },
			})
			ns.Lookups = { Ask = function(name, questID)
				if name == "questReputation" and questID == 1 then return { faction = 92, points = 3000 } end
				if name == "questReputation" and questID == 2 then return { faction = 999, points = 3000 } end
			end }
		end

		it("knows each standing's lowest points", function()
			assert.are.equal(1, ns.QuestInfo.Standing(-42000))
			assert.are.equal(1, ns.QuestInfo.Standing(-6500))
			assert.are.equal(4, ns.QuestInfo.Standing(2999))
			assert.are.equal(5, ns.QuestInfo.Standing(3000))
			assert.are.equal(8, ns.QuestInfo.Standing(42998))
		end)

		it("says the standing it needs and whether the character has it", function()
			setup(2000)
			assert.are.same({ faction = "Gelkis Clan Centaur", need = "Friendly", has = false, mine = "Neutral" },
				ns.QuestInfo.AddReputation({ questID = 1 }).reputation)
			setup(3000)
			assert.is_true(ns.QuestInfo.AddReputation({ questID = 1 }).reputation.has)
		end)

		it("says nothing without an answer or a faction the game knows", function()
			setup(0)
			assert.is_nil(ns.QuestInfo.AddReputation({ questID = 2 }).reputation)
			assert.is_nil(ns.QuestInfo.AddReputation({ questID = 3 }).reputation)
			ns.Lookups = nil
			assert.is_nil(ns.QuestInfo.AddReputation({ questID = 1 }).reputation)
		end)
	end)

	describe("how long it takes and how dangerous it is (#678)", function()
		local DATA = {
			quests = {
				[12] = { play = { minutes = 14, handins = 10, deaths = 3, players = 12, killer = 40, killerDeaths = 2 } },
				[13] = { play = { minutes = 75, handins = 10, deaths = 1, players = 4 } },
				[14] = { play = { minutes = 9, handins = 5, deaths = 4, players = 2, killer = 40 } },
				[15] = { level = 3 },
			},
			npcs = { [40] = { enUS = "Kobold Miner", esES = "Minero kobold" } },
		}

		it("needs enough different players, and says when they are few", function()
			local play = ns.QuestInfo.AddPlay({ questID = 12 }, "esES", DATA).play
			assert.are.same({ minutes = 14, few = false, dangerous = true, killer = "Minero kobold" }, play)
			play = ns.QuestInfo.AddPlay({ questID = 13 }, "enUS", DATA).play
			assert.are.same({ minutes = 75, few = true, dangerous = false }, play)
			assert.is_nil(ns.QuestInfo.AddPlay({ questID = 14 }, "enUS", DATA).play) -- 2 players: not enough
			assert.is_nil(ns.QuestInfo.AddPlay({ questID = 15 }, "enUS", DATA).play) -- no data
			assert.is_nil(ns.QuestInfo.AddPlay({ questID = 99 }, "enUS", DATA).play)
			assert.is_nil(ns.QuestInfo.AddPlay({ questID = 12 }, "enUS", false).play) -- no pack
		end)

		it("is dangerous from DANGER_PER_TEN deaths per 10 hand-ins", function()
			local base = { minutes = 5, handins = 10, players = 10 }
			base.deaths = 1
			assert.is_false(ns.QuestInfo.Play(base).dangerous)
			base.deaths = 2
			assert.is_true(ns.QuestInfo.Play(base).dangerous)
			assert.are.equal(1, ns.QuestInfo.Play({ minutes = 0, handins = 3, players = 3 }).minutes) -- never "0 min"
		end)

		it("writes the card's lines", function()
			assert.are.equal("15 min", ns.QuestInfo.Duration(15))
			assert.are.equal("1 h", ns.QuestInfo.Duration(60))
			assert.are.equal("1 h 20 min", ns.QuestInfo.Duration(80))
			local time, danger = ns.QuestInfo.PlayLines({ minutes = 14, few = false, dangerous = true, killer = "Kobold Miner" })
			assert.are.equal("Usually takes about 14 min", time)
			assert.are.equal("Dangerous: players often die here, mostly to Kobold Miner", danger)
			time, danger = ns.QuestInfo.PlayLines({ minutes = 75, few = true, dangerous = false })
			assert.are.equal("Usually takes about 1 h 15 min (few data yet)", time)
			assert.is_nil(danger)
			assert.are.equal("Dangerous: players often die here (few data yet)",
				select(2, ns.QuestInfo.PlayLines({ minutes = 5, few = true, dangerous = true })))
			assert.is_nil(ns.QuestInfo.PlayLines(nil))
		end)
	end)

	describe("from the game's server (#627)", function()
		local loaded, asked

		before_each(function()
			loaded, asked = false, {}
			StubGlobals({
				C_QuestLog = {
					GetTitleForQuestID = function() return loaded and "Barón Aquanis" or nil end,
					RequestLoadQuestByID = function(id) asked[#asked + 1] = id end,
					GetQuestDifficultyLevel = function() return 30 end,
					GetQuestTagInfo = function() return { tagID = 1, tagName = "Élite" } end,
				},
				C_TooltipInfo = { GetHyperlink = function()
					return { lines = { { leftText = "Barón Aquanis" }, { leftText = " " },
						{ leftText = "Llévale el extraño globo de agua a Je'neu." } } }
				end },
				HaveQuestRewardData = function() return true end,
				GetQuestLogRewardMoney = function() return 0 end,
				GetQuestLogRewardXP = function() return 3050 end,
			})
		end)

		it("takes the objective line of a quest link's tooltip", function()
			assert.are.equal("Mata 15 tramperos.", ns.QuestInfo.TooltipObjective({ "Las Milicias", " ", "Mata 15 tramperos.",
				" ", "Requisitos:" }))
			assert.is_nil(ns.QuestInfo.TooltipObjective({ "Solo el título" }))
		end)

		it("asks for a quest it knows little of, then fills in what the game gives", function()
			local info = ns.QuestInfo.Get(909, "Barón Aquanis", "esES", {}, false)
			assert.is_false(info.known)
			ns.QuestInfo.AddServer(info)
			assert.is_true(info.waiting)
			assert.are.same({ 909 }, asked)
			loaded = true
			ns.QuestInfo.AddServer(info)
			assert.is_nil(info.waiting)
			assert.are.equal("Llévale el extraño globo de agua a Je'neu.", info.objective)
			assert.are.same({ 3050, 30, true, true }, { info.xp, info.level, info.elite, info.known })
			assert.is_nil(info.money) -- 0: none
		end)

		it("leaves alone what we know already and quests of the log", function()
			local info = { questID = 909, objective = "Ours", objectives = {}, rewards = {}, choices = {} }
			ns.QuestInfo.AddServer(info)
			assert.are.same({}, asked)
			ns.QuestInfo.AddServer({ questID = 909, fromLog = true })
			assert.are.same({}, asked)
		end)
	end)
end)
