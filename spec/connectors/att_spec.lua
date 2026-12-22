-- MapScout_ATT/ATT.lua: what AllTheThings knows that MapScout and QuestieDB don't (#603)
describe("MapScout_ATT/ATT.lua", function()
	local cns, Att, cached

	-- ATT's records: a Forever quest (no title of its own), its giver, and a quest of the other side
	local QUESTS = {
		[96607] = { { lvl = 4, r = 1, qgs = { 265812 }, sourceQuests = { 96656 }, minReputation = { 92, 3000 } } },
		[96656] = { { lvl = 3, r = 1 } },
		[500] = { { lvl = 10, r = 2 } }, -- Alliance only
		[12] = { { lvl = 9, r = 2 } }, -- in our pack
		[13] = { { lvl = 9 } }, -- QuestieDB names it
	}
	local NPCS = { [265812] = { { name = "Exploradora Vela", title = "Cartógrafa", coords = { [1420] = { { 61.5, 52.3 } },
		[1419] = { { 200, 5 } } } } } }

	local function fakeATT()
		return {
			SearchForField = function(field, id)
				if field == "questID" then return QUESTS[id] end
				if field == "npcID" then return NPCS[id] end
			end,
			SearchForFieldContainer = function(field)
				return field == "questID" and QUESTS or {}
			end,
		}
	end

	before_each(function()
		ResetWoW()
		cached = { [96656] = "Llegada a Tirisfal" }
		StubGlobals({
			MapScoutAPI = { AddDebugTopic = function() end, SetLookup = function() end, SetExtra = function() end,
				AskLookup = function() end },
			C_QuestLog = { GetTitleForQuestID = function(id) return cached[id] end },
			UnitFactionGroup = function() return "Horde" end,
		})
		cns = LoadConnector("MapScout_ATT", { "ATT.lua" })
		Att = cns.Att
	end)

	it("reads AllTheThings only when its functions are there", function()
		assert.is_nil(Att.Read(nil))
		assert.is_nil(Att.Read({ SearchForField = function() end })) -- one of them missing
		assert.is_table(Att.Read(fakeATT()))
	end)

	it("takes one place of a record, a real one, the same every time", function()
		local mapID, x, y = Att.Spot(NPCS[265812][1].coords)
		assert.are.same({ 1420, 0.615, 0.523 }, { mapID, x, y }) -- 1419's point is off the map
		assert.is_nil(Att.Spot(nil))
		assert.is_nil(Att.Spot({ [1420] = { { "x", 1 } } }))
	end)

	it("finds the quests only it knows, for the player's side", function()
		local only = Att.OnlyHere(QUESTS, { [12] = {} }, function(questID) return questID == 13 end, Att.HORDE)
		assert.are.same({ 96607, 96656 }, only)
		-- with no side known, the other side's too
		assert.are.same({ 500, 96607, 96656 }, Att.OnlyHere(QUESTS, { [12] = {} }, function(id) return id == 13 end, nil))
	end)

	it("gives MapScout the ones with a title, asks for the rest, never again for a missing one", function()
		local only = { 96607, 96656 }
		assert.are.same({ { 96656, "Llegada a Tirisfal" } }, Att.Known(only))
		assert.are.same({ 96607 }, Att.ToAsk(only))
		local saved = {}
		local titles = Att.Titles(saved, "esES")
		Att.UseTitles(titles)
		titles[96607] = false -- the server didn't know it
		assert.are.same({}, Att.ToAsk(only))
		-- the titles the game gave are kept too: asked once
		assert.are.same({ esES = { [96607] = false, [96656] = "Llegada a Tirisfal" } }, saved.titles)
	end)

	it("answers MapScout's questions only when it knows", function()
		rawset(_G, "AllTheThings", fakeATT())
		-- what PLAYER_LOGIN does: read ATT
		local frame = FakeFrames[#FakeFrames]
		frame:Fire("PLAYER_LOGIN")
		local L = Att.LOOKUPS
		assert.are.same({ level = 4 }, L.questInfo(96607)) -- no title yet: its level
		assert.are.same({ title = "Llegada a Tirisfal", level = 3 }, L.questInfo(96656))
		assert.is_nil(L.questInfo(999))
		assert.are.same({ givers = { { name = "Exploradora Vela", kind = "npc", id = 265812 } }, enders = {} },
			L.questWho(96607))
		assert.is_nil(L.questWho(96656)) -- no giver known
		assert.are.same({ before = { 96656 } }, L.questChain(96607))
		assert.are.same({ faction = 92, points = 3000 }, L.questReputation(96607))
		assert.is_nil(L.questReputation(96656)) -- needs none
		assert.are.equal("Cartógrafa", L.npcTitle(265812))
		assert.are.same({ 1420, 0.615, 0.523 }, L.npcSpot(265812))
		assert.is_nil(L.npcSpot(1))
	end)
end)
