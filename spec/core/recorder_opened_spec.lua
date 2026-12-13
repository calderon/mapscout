-- Core/RecorderOpened.lua: world objects the player opens (chests, books)
describe("Core/RecorderOpened.lua", function()
	local ns, frame, Recorder, heard, loot, fishing, now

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
			if moment.kind == "opened" then
				list[#list + 1] = moment.record
			end
		end
		return list
	end

	local CHEST = "GameObject-0-6709-0-5197003-106319-9C11D3EF64"
	local BOBBER = "GameObject-0-42750-0-7152836-35591-E2F935EFF4"
	local WOLF = "Creature-0-1-0-1-299-AA"

	before_each(function()
		ResetWoW()
		heard, fishing, now = {}, false, 100
		loot = { { CHEST }, { CHEST } } -- two items, the same chest
		StubGlobals({
			strsplit = strsplitStub,
			GetTime = function() return now end,
			GetNumLootItems = function() return #loot end,
			GetLootSourceInfo = function(slot) return loot[slot][1], 1 end,
			GetLootSlotInfo = function() return nil, "Paño de lino", 1, nil, 1 end,
			GetLootSlotLink = function() return nil end,
			IsFishingLoot = function() return fishing end,
			UnitIsGhost = function() return false end,
			IsInInstance = function() return false end,
			C_Map = {
				GetBestMapForUnit = function() return 1436 end,
				GetMapInfo = function() return nil end,
				GetPlayerMapPosition = function()
					return { GetXY = function() return 0.48401, 0.60843 end }
				end,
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
			"Core/RecorderKills.lua", "Core/RecorderOpened.lua" }) do
			LoadAddonFile(file, ns)
		end
		Recorder = ns.Recorder
		Recorder.Start("test", function(kind, record)
			heard[#heard + 1] = { kind = kind, record = record }
		end)
	end)

	it("tells a chest once per loot window, with the name its tooltip showed and where the player stands", function()
		Recorder.NoteObjectName("Cofre maltrecho", 92)
		frame:Fire("LOOT_OPENED")
		local list = told()
		assert.are.equal(1, #list)
		assert.are.same({ 106319, "Cofre maltrecho", 1436, 0.484, 0.6084 },
			{ list[1].object, list[1].name, list[1].map, list[1].x, list[1].y })
		frame:Fire("LOOT_OPENED") -- the same chest again: already told
		assert.are.equal(1, #told())
	end)

	it("names nothing when the tooltip is too old", function()
		Recorder.NoteObjectName("Cofre maltrecho", now - Recorder.OPENED_NAME_AGE - 1)
		frame:Fire("LOOT_OPENED")
		assert.is_nil(told()[1].name)
	end)

	it("leaves out creatures, the fishing bobber and fishing loot", function()
		loot = { { WOLF }, { BOBBER } }
		frame:Fire("LOOT_OPENED")
		loot = { { CHEST } }
		fishing = true
		frame:Fire("LOOT_OPENED")
		assert.are.equal(0, #told())
	end)

	describe("fishing pools (#462)", function()
		local function pools()
			local list = {}
			for _, moment in ipairs(heard) do
				if moment.kind == "pool" then
					list[#list + 1] = moment.record
				end
			end
			return list
		end

		it("tells the pool a tooltip named before fishing, where the player stands, even after the bobber's", function()
			loot, fishing = { { BOBBER } }, true
			Recorder.NoteObjectName("Sagefish School", 90)
			Recorder.NoteObjectName("Fishing Bobber", 98) -- hovered to catch
			frame:Fire("LOOT_OPENED")
			local list = pools()
			assert.are.equal(1, #list)
			assert.are.same({ "Sagefish School", 1436, 0.484, 0.6084 }, { list[1].name, list[1].map, list[1].x, list[1].y })
			assert.are.equal(0, #told()) -- not an object opened
		end)

		it("tells nothing without a pool named recently, nor for other loot", function()
			loot, fishing = { { BOBBER } }, true
			Recorder.NoteObjectName("Mailbox", 95)
			frame:Fire("LOOT_OPENED")
			assert.are.equal(0, #pools())
			Recorder.NoteObjectName("Floating Wreckage", 50) -- too old
			frame:Fire("LOOT_OPENED")
			assert.are.equal(0, #pools())
			fishing = false
			Recorder.NoteObjectName("Oily Blackmouth School", 99)
			loot = { { CHEST } }
			frame:Fire("LOOT_OPENED")
			assert.are.equal(0, #pools())
		end)

		it("knows pools by the words in their names, in English and the client's language", function()
			assert.is_true(Recorder.IsPoolName("Firefin Snapper School"))
			assert.is_true(Recorder.IsPoolName("Floating Debris"))
			assert.is_false(Recorder.IsPoolName("Battered Chest"))
			assert.is_false(Recorder.IsPoolName(nil))
			ns.W.POOL_NAMES = { "banco" }
			assert.is_true(Recorder.IsPoolName("Banco de sabiolas"))
		end)

		it("keeps one record per pool and place (pure)", function()
			local list = {}
			local function pool(x, name)
				return { name = name or "Sagefish School", locale = "enUS", map = 1436, x = x, y = 0.5 }
			end
			assert.is_true(select(3, Recorder.AddPool(list, pool(0.5), 20)))
			assert.is_false(select(3, Recorder.AddPool(list, pool(0.51), 20))) -- 10 yards
			assert.is_true(select(3, Recorder.AddPool(list, pool(0.55), 20))) -- 50 yards
			assert.is_true(select(3, Recorder.AddPool(list, pool(0.5, "Floating Wreckage"), 20)))
		end)
	end)

	it("takes a plain name out of the game's colour codes", function()
		assert.are.equal("Cofre maltrecho", Recorder.PlainName("|cffff00ffCofre maltrecho|r"))
		assert.is_nil(Recorder.PlainName("  "))
	end)

	it("leaves out a name the game keeps secret", function()
		local hidden = "Cofre maltrecho"
		_G.issecretvalue = function(v) return v == hidden end
		local ok, name = pcall(Recorder.PlainName, hidden)
		_G.issecretvalue = nil
		assert.is_true(ok)
		assert.is_nil(name)
	end)

	it("keeps one record per object and place, adding the name a kept one lacked", function()
		local list = {}
		local entry, key, new = Recorder.AddOpened(list, { object = 106319, map = 1436, x = 0.484, y = 0.608 }, 10)
		assert.is_true(new)
		assert.are.equal("106319:1436:484:608", key)
		local _, again, newAgain, learnt = Recorder.AddOpened(list,
			{ object = 106319, name = "Cofre maltrecho", locale = "esES", map = 1436, x = 0.485, y = 0.608 }, 10)
		assert.are.equal(key, again)
		assert.is_false(newAgain)
		assert.is_true(learnt)
		assert.are.equal("Cofre maltrecho", entry.name)
		local _, _, other = Recorder.AddOpened(list, { object = 106318, map = 1436, x = 0.484, y = 0.608 }, 10)
		assert.is_true(other) -- another object at the same spot
	end)
end)
