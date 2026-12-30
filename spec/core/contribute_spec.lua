-- Core/Contribute.lua: the player turns contributing on or off
describe("Core/Contribute.lua", function()
	local ns, frame, npc, pack, combat, here

	-- A group of the saved view (UI/ContributeView.lua) by name
	local function viewGroup(name)
		for _, g in ipairs(ns.Contribute.View.Groups()) do
			if g.group == name then
				return g
			end
		end
		return nil
	end

	-- Every map is a rectangle of the world: 1455 (Ironforge) 1000 x 700 yards,
	-- 1426 (Dun Morogh) 5000 x 3500 yards around it, both on continent 0
	local WORLD = { [1455] = { 0, 2000, 1500, 1000, 700 }, [1426] = { 0, 0, 0, 5000, 3500 } }
	local function vector(x, y)
		return { x = x, y = y, GetXY = function() return x, y end }
	end
	local function worldPos(mapID, v)
		local map = WORLD[mapID]
		if not map then
			return nil
		end
		return map[1], vector(map[2] + v.x * map[4], map[3] + v.y * map[5])
	end

	-- A data pack with what each test puts in it
	local function fakePack(categories)
		local built = {}
		for name, data in pairs(categories) do
			built[name] = function() return data end
		end
		rawset(_G, "MapScoutDataForever", { categories = built })
	end

	local function strsplitStub(sep, text)
		local parts = {}
		for part in (text .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do
			parts[#parts + 1] = part
		end
		return unpack(parts)
	end

	-- A new session (after /reload or logging in), with what was saved
	local function session(saved)
		ResetWoW()
		_G.MapScoutDB = saved
		StubGlobals({
			strsplit = strsplitStub,
			GetTime = function() return 100 end,
			UnitIsGhost = function() return false end,
			UnitGUID = function() return npc.guid end,
			UnitName = function() return npc.name end,
			UnitFactionGroup = function() return "Alliance" end,
			IsInInstance = function() return false end,
			InCombatLockdown = function() return combat end,
			WOW_PROJECT_ID = 18,
			CreateVector2D = vector,
			C_AddOns = {
				LoadAddOn = function() return pack ~= nil end,
				IsAddOnLoadOnDemand = function() return true end,
				GetAddOnMetadata = function(_, field) return field == "Version" and pack and pack.version or nil end,
			},
			C_Map = {
				GetBestMapForUnit = function() return 1455 end,
				GetMapInfo = function() return nil end,
				GetWorldPosFromMapPos = worldPos,
				GetPlayerMapPosition = function()
					return { GetXY = function() return here[1], here[2] end }
				end,
			},
		})
		rawset(_G, "MapScoutDataForever", nil)
		if pack then
			fakePack(pack.categories)
		end
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "Core/Packs.lua", "Core/Recorder.lua",
			"Core/RecorderQuests.lua", "Core/RecorderLoot.lua", "Core/RecorderKills.lua", "Core/RecorderSightings.lua", "Core/RecorderOpened.lua", "Core/RecorderStock.lua", "Core/RecorderTraining.lua", "Core/RecorderQuestTime.lua", "Core/RecorderDeaths.lua", "Core/RecorderSearches.lua", "Core/PackCheck.lua", "Core/Contribute.lua", "Core/ContributeExport.lua", "UI/ContributeWindow.lua",
			"UI/ContributeView.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
	end

	before_each(function()
		npc = { guid = "Creature-0-1-2-3-4092-000", name = "Banquero Tilda" }
		pack, combat, here = nil, false, { 0.35612, 0.60433 }
		session(nil)
	end)

	after_each(function()
		rawset(_G, "MapScoutDataForever", nil)
	end)

	it("is off by default, listening to nothing and keeping nothing", function()
		assert.is_false(ns.Contribute.IsOn())
		assert.is_false(ns.Recorder.IsRunning())
		frame:Fire("BANKFRAME_OPENED")
		assert.are.equal(0, ns.Contribute.Count())
		assert.is_nil(_G.MapScoutDB.contribution and _G.MapScoutDB.contribution.id)
	end)

	it("once on, keeps what the recorder notices, with an anonymous ID and no times", function()
		SlashCmdList.MAPSCOUT("contribute on")
		assert.is_true(ns.Recorder.IsRunning())
		frame:Fire("BANKFRAME_OPENED")
		local data = _G.MapScoutDB.contribution
		assert.matches("^%x+$", data.id)
		assert.are.equal(16, #data.id)
		assert.is_true(data.npcs[4092].services.bank)
		assert.is_nil(data.npcs[4092].at)
		assert.are.equal(1, ns.Contribute.Count())
	end)

	it("starts by itself every session until turned off", function()
		ns.Contribute.SetOn(true)
		session(_G.MapScoutDB)
		assert.is_true(ns.Recorder.IsRunning())
		SlashCmdList.MAPSCOUT("contribute off")
		session(_G.MapScoutDB)
		assert.is_false(ns.Recorder.IsRunning())
	end)

	it("stops listening at once when turned off, keeping what was saved", function()
		ns.Contribute.SetOn(true)
		frame:Fire("BANKFRAME_OPENED")
		SlashCmdList.MAPSCOUT("contribute off")
		assert.is_false(ns.Recorder.IsRunning())
		assert.is_nil(frame.events.BANKFRAME_OPENED)
		npc.guid = "Creature-0-1-2-3-5000-000"
		frame:Fire("BANKFRAME_OPENED")
		assert.are.equal(1, ns.Contribute.Count())
	end)

	it("clear forgets everything saved and the anonymous ID, and stays on", function()
		ns.Contribute.SetOn(true)
		frame:Fire("BANKFRAME_OPENED")
		local id = _G.MapScoutDB.contribution.id
		SlashCmdList.MAPSCOUT("contribute clear")
		assert.are.equal(0, ns.Contribute.Count())
		assert.is_nil(_G.MapScoutDB.contribution.id)
		assert.is_true(ns.Contribute.IsOn())
		assert.matches("We keep saving", ChatLog[#ChatLog], 1, true)
		frame:Fire("BANKFRAME_OPENED")
		assert.are_not.equal(id, _G.MapScoutDB.contribution.id) -- a new ID from then on
	end)

	it("status says whether it is on and how much is saved", function()
		SlashCmdList.MAPSCOUT("contribute status")
		assert.matches("nothing is saved yet.$", ChatLog[#ChatLog])
		ns.Contribute.SetOn(true)
		frame:Fire("BANKFRAME_OPENED")
		SlashCmdList.MAPSCOUT("contribute status")
		assert.matches("thank you for helping improve MapScout. Right now one entry is saved.", ChatLog[#ChatLog - 2], 1, true)
		-- the anonymous ID, to look up on the website (#681)
		assert.are.equal("  Your anonymous ID: " .. _G.MapScoutDB.contribution.id
			.. ". See what your data added at calderon.github.io/mapscout/impact", ChatLog[#ChatLog])
		npc.guid = "Creature-0-1-2-3-5000-000"
		frame:Fire("BANKFRAME_OPENED")
		SlashCmdList.MAPSCOUT("contribute status")
		assert.matches("2 entries are saved", ChatLog[#ChatLog - 2], 1, true)
	end)

	describe("shows what was saved", function()
		local opened

		local function keepSome()
			pack = { version = "0.2.0", categories = {} }
			session(nil)
			ns.Contribute.SetOn(true)
			StubGlobals({ CanMerchantRepair = function() return true end })
			frame:Fire("BANKFRAME_OPENED")
			frame:Fire("MERCHANT_SHOW")
			ns.Contribute.Keep("npc", { service = "trainer", id = 5144, name = "Bink", title = "Mage Trainer",
				skill = "Fire", locale = "enUS", faction = "Alliance", map = 1455, x = 0.25, y = 0.1 })
			ns.Contribute.Keep("entrance", { instance = 90, name = "Gnomeregan", kind = "party", map = 1426, x = 0.3, y = 0.3 })
			ns.Contribute.Keep("direction", { map = 1455, x = 0.2, y = 0.2, name = "The Vault", locale = "enUS",
				asked = "Bank", poi = 0, texture = 7, guard = 5595 })
			ns.Contribute.Keep("healer", { npc = 6491, map = 1426, x = 0.7, y = 0.7 })
			npc.guid = nil
			frame:Fire("MAIL_SHOW")
			_G.MapScoutDB.contribution.entrances[next(_G.MapScoutDB.contribution.entrances)].sent = true
			opened = nil
			ns.CopyWindow = { Open = function(spec) opened = spec end }
		end

		it("in the status, with a link and how many of each group, sent or not", function()
			keepSome()
			local from = #ChatLog
			SlashCmdList.MAPSCOUT("contribute status")
			assert.are.same({
				"|cff33ff99MapScout|r: thank you for helping improve MapScout. Right now 6 entries are saved. "
					.. "|cff71d5ff|Haddon:MapScout:saved|hSee what was saved|h|r · "
					.. "|cff71d5ff|Haddon:MapScout:contribute|hShare them now!|h|r",
				"  · Services: 1 in all, 1 not sent",
				"  · Trainers: 1 in all, 1 not sent",
				"  · Mailboxes, anvils, forges and meeting stones: 1 in all, 1 not sent",
				"  · Guards' directions: 1 in all, 1 not sent",
				"  · Dungeon entrances: 1 in all, 0 not sent",
				"  · Graveyards: 1 in all, 1 not sent",
				"  Your anonymous ID: " .. _G.MapScoutDB.contribution.id
					.. ". See what your data added at calderon.github.io/mapscout/impact",
			}, { unpack(ChatLog, from + 1) })
			assert.is_true(ns.Contribute.View.OnLink("addon:MapScout:saved"))
			assert.is_not_nil(opened)
			assert.is_false(ns.Contribute.View.OnLink("addon:MapScout:contribute"))
		end)

		it("in the status, without the link to share once everything is sent", function()
			keepSome()
			for _, kind in ipairs(ns.Contribute.KINDS) do
				for _, entry in pairs(_G.MapScoutDB.contribution[kind]) do
					entry.sent = true
				end
			end
			local from = #ChatLog
			SlashCmdList.MAPSCOUT("contribute status")
			assert.matches("|hSee what was saved|h|r$", ChatLog[from + 1])
		end)

		it("in a window, one readable line per record, the sent ones said", function()
			keepSome()
			ns.Contribute.ShowSaved()
			assert.are.equal("What you saved", opened.title)
			assert.is_nil(opened.address)
			assert.is_nil(opened.confirm)
			assert.matches("as it will be sent", opened.intro, 1, true)
			assert.matches("· Dungeon entrances: 1 in all, 0 not sent", opened.intro, 1, true)
			assert.are.same({
				"Services",
				"· Banquero Tilda: Bank, Repairs, Vendor · 35.6, 60.4",
				"",
				"Trainers",
				"· Bink (Mage Trainer): Trainer: Fire · 25.0, 10.0",
				"",
				"Mailboxes, anvils, forges and meeting stones",
				"· Mailbox · 35.6, 60.4",
				"",
				"Guards' directions",
				"· The Vault · 20.0, 20.0 · asked: Bank",
				"",
				"Dungeon entrances",
				"· Gnomeregan (Dungeon) · 30.0, 30.0 (already sent)",
				"",
				"Graveyards",
				"· Graveyard (spirit healer) · 70.0, 70.0",
			}, { strsplit("\n", opened.text) })
		end)

		it("names a meeting stone as such, not by its service's code", function()
			pack = { version = "0.2.0", categories = {} }
			session(nil)
			ns.Contribute.SetOn(true)
			frame:Fire("LFG_LIST_SHOW_SEARCH", { 799 }, true)
			opened = nil
			ns.CopyWindow = { Open = function(spec) opened = spec end }
			ns.Contribute.ShowSaved()
			assert.matches("· Meeting stone · 35.6, 60.4", opened.text, 1, true)
		end)

		it("names the zone when the game knows it, and a quest's givers", function()
			keepSome()
			StubGlobals({ C_Map = setmetatable({ GetMapInfo = function(id)
				return id == 1426 and { name = "Dun Morogh" } or nil
			end }, { __index = C_Map }) })
			_G.MapScoutDB.contribution.quests[7] = { id = 7, title = "Kobold Camp Cleanup", level = 4,
				givers = { a = { name = "Marshal McBride" } }, enders = { a = { name = "Marshal McBride" } } }
			ns.Contribute.ShowSaved()
			assert.matches("· Gnomeregan (Dungeon) · Dun Morogh 30.0, 30.0 (already sent)", opened.text, 1, true)
			assert.matches("Quests\n· Kobold Camp Cleanup · level 4 · given by Marshal McBride · handed in to "
				.. "Marshal McBride", opened.text, 1, true)
		end)

		it("with nothing saved, says so instead of opening", function()
			pack = { version = "0.2.0", categories = {} }
			session(nil)
			opened = nil
			ns.CopyWindow = { Open = function(spec) opened = spec end }
			ns.Contribute.ShowSaved()
			assert.is_nil(opened)
			assert.matches("there is nothing to send yet", ChatLog[#ChatLog], 1, true)
		end)
	end)

	it("tells whoever listens when it is turned on or off", function()
		local heard = {}
		ns.Contribute.Listen(function(on) heard[#heard + 1] = on end)
		ns.Contribute.SetOn(true)
		ns.Contribute.SetOn(false)
		assert.are.same({ true, false }, heard)
	end)

	it("is listed in /ms help", function()
		SlashCmdList.MAPSCOUT("help")
		assert.matches("/ms contribute", table.concat(ChatLog, "\n"), 1, true)
	end)
	describe("tells the player in the chat", function()
		local function said(text)
			for _, line in ipairs(ChatLog) do
				if line:find(text, 1, true) then
					return true
				end
			end
			return false
		end

		it("at login while on, with how many locations are new (not sent)", function()
			ns.Contribute.SetOn(true)
			frame:Fire("BANKFRAME_OPENED")
			npc.guid = "Creature-0-1-2-3-5000-000"
			frame:Fire("BANKFRAME_OPENED")
			_G.MapScoutDB.contribution.npcs[4092].sent = true
			session(_G.MapScoutDB)
			assert.are.same({ "|cff33ff99MapScout|r: v" .. ns.VERSION .. " loaded. "
				.. "You have 1 new entry. |cff71d5ff|Haddon:MapScout:contribute|hShare it now!|h|r" }, ChatLog)
		end)

		it("at login says when nothing is new yet, and while off how to turn it on", function()
			ns.Contribute.SetOn(true)
			session(_G.MapScoutDB)
			assert.are.same({ "|cff33ff99MapScout|r: v" .. ns.VERSION .. " loaded. Thank you for helping improve MapScout." }, ChatLog)
			ns.Contribute.SetOn(false)
			session(_G.MapScoutDB)
			assert.are.same({ "|cff33ff99MapScout|r: v" .. ns.VERSION .. " loaded. Help us improve MapScout with /ms contribute on. "
				.. "For more help type /ms help" }, ChatLog)
		end)

		it("each new location once, with what it is", function()
			ns.Contribute.SetOn(true)
			frame:Fire("BANKFRAME_OPENED")
			assert.are.equal("|cff33ff99MapScout|r: saved: Banquero Tilda (Bank).", ChatLog[#ChatLog])
			local lines = #ChatLog
			frame:Fire("BANKFRAME_OPENED") -- kept already
			frame:Fire("MERCHANT_SHOW") -- one more service of the same NPC
			assert.are.equal(lines, #ChatLog)
			npc.guid = nil
			frame:Fire("MAIL_SHOW")
			assert.matches("saved: Mailbox.", ChatLog[#ChatLog], 1, true)
		end)

		it("a dungeon once, even entered again by another spot", function()
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("entrance", { instance = 90, name = "Gnomeregan", kind = "party", map = 1426, x = 0.3, y = 0.3 })
			assert.matches("saved: Gnomeregan (Dungeon).", ChatLog[#ChatLog], 1, true)
			local lines = #ChatLog
			ns.Contribute.Keep("entrance", { instance = 90, name = "Gnomeregan", kind = "party", map = 1426, x = 0.4, y = 0.3 })
			assert.are.equal(lines, #ChatLog)
			assert.are.equal(2, ns.Contribute.Count())
		end)

		it("a guard's answer with the question asked, and a graveyard", function()
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("direction", { map = 1455, x = 0.2, y = 0.2, name = "Las Arcas", locale = "esES", asked = "Banco" })
			assert.matches("saved: Las Arcas (Banco).", ChatLog[#ChatLog], 1, true)
			ns.Contribute.Keep("healer", { npc = 6491, map = 1426, x = 0.7, y = 0.7 })
			assert.matches("saved: Graveyard.", ChatLog[#ChatLog], 1, true)
		end)

		it("each location can be silenced without turning contributing off, also after clear", function()
			ns.Contribute.SetOn(true)
			SlashCmdList.MAPSCOUT("contribute messages off")
			assert.matches("we keep saving.", ChatLog[#ChatLog], 1, true)
			SlashCmdList.MAPSCOUT("contribute clear")
			local lines = #ChatLog
			frame:Fire("BANKFRAME_OPENED")
			assert.are.equal(lines, #ChatLog)
			assert.are.equal(1, ns.Contribute.Count())
			session(_G.MapScoutDB)
			assert.is_true(ns.Contribute.IsOn())
			assert.is_true(said("v" .. ns.VERSION .. " loaded. You have 1 new entry")) -- the login line always
			SlashCmdList.MAPSCOUT("contribute messages on")
			npc.guid = "Creature-0-1-2-3-5000-000"
			frame:Fire("BANKFRAME_OPENED")
			assert.matches("saved:", ChatLog[#ChatLog], 1, true)
		end)

		it("says nothing while off", function()
			ns.Contribute.Keep("entrance", { instance = 90, name = "Gnomeregan", kind = "party", map = 1426, x = 0.3, y = 0.3 })
			assert.is_false(said("saved:"))
		end)
	end)

	describe("reminds to send what is new", function()
		-- n new graveyards, each one a new location
		local from = 0
		local function keep(n)
			for _ = 1, n do
				from = from + 1
				ns.Contribute.Keep("healer", { npc = 6491, map = 1426, x = from / 100, y = 0.7 })
			end
		end

		-- Plays that many minutes (the clock ticks each minute)
		local function play(minutes)
			for _ = 1, minutes do
				RunTimers()
			end
		end

		local function reminders()
			local n = 0
			for _, line in ipairs(ChatLog) do
				if line:find("not sent. Sending", 1, true) then
					n = n + 1
				end
			end
			return n
		end

		before_each(function()
			from = 0
			ns.Contribute.SetOn(true)
		end)

		it("after an hour of play, with the link, and again each hour", function()
			keep(7)
			play(59)
			assert.are.equal(0, reminders())
			play(1)
			assert.are.equal("|cff33ff99MapScout|r: you already have 7 entries not sent. Sending them helps us a lot. "
				.. "|cff71d5ff|Haddon:MapScout:contribute|hShare them now!|h|r", ChatLog[#ChatLog])
			play(59)
			assert.are.equal(1, reminders())
			play(1)
			assert.are.equal(2, reminders())
		end)

		it("with one location, in the singular", function()
			keep(1)
			play(60)
			assert.are.equal("|cff33ff99MapScout|r: you already have 1 entry not sent. Sending it helps us a lot. "
				.. "|cff71d5ff|Haddon:MapScout:contribute|hShare it now!|h|r", ChatLog[#ChatLog])
		end)

		it("adds up the time across sessions, and says nothing at login", function()
			keep(3)
			play(40)
			session(_G.MapScoutDB)
			assert.are.equal(0, reminders())
			play(19)
			assert.are.equal(0, reminders())
			play(1)
			assert.are.equal(1, reminders())
		end)

		it("with nothing new, says nothing and starts the hour again", function()
			play(60)
			assert.are.equal(0, reminders())
			keep(2)
			play(59)
			assert.are.equal(0, reminders())
			play(1)
			assert.are.equal(1, reminders())
		end)

		it("starts the hour again after sending", function()
			keep(2)
			play(50)
			local picked = {}
			for key, entry in pairs(_G.MapScoutDB.contribution.graveyards) do
				picked[#picked + 1] = { "graveyards", key, entry }
			end
			ns.Contribute.Export.MarkSent(picked)
			keep(1)
			play(59)
			assert.are.equal(0, reminders())
			play(1)
			assert.are.equal(1, reminders())
			assert.matches("1 entry not sent", ChatLog[#ChatLog], 1, true)
		end)

		it("waits for the fight to end", function()
			keep(2)
			combat = true
			play(65)
			assert.are.equal(0, reminders())
			combat = false
			frame:Fire("PLAYER_REGEN_ENABLED")
			assert.are.equal(1, reminders())
			play(59)
			assert.are.equal(1, reminders())
		end)

		it("does not count while contributing is off", function()
			keep(2)
			play(30)
			ns.Contribute.SetOn(false)
			play(60)
			assert.are.equal(0, reminders())
			ns.Contribute.SetOn(true)
			play(30)
			assert.are.equal(1, reminders())
		end)

		it("can be turned off, also kept by clear, and the location lines' switch does not silence it", function()
			SlashCmdList.MAPSCOUT("contribute reminder off")
			assert.matches("we won't remind you", ChatLog[#ChatLog], 1, true)
			SlashCmdList.MAPSCOUT("contribute clear")
			assert.is_false(ns.Contribute.Reminds())
			keep(3)
			play(60)
			assert.are.equal(0, reminders())
			SlashCmdList.MAPSCOUT("contribute reminder on")
			SlashCmdList.MAPSCOUT("contribute messages off")
			play(60)
			assert.are.equal(1, reminders())
		end)
	end)

	describe("keeps only what the data pack lacks", function()
		local services, trainers, dungeons, healers, creatures, items

		-- Logs in with that pack and turns contributing on
		local function withPack(version)
			pack = { version = version or "0.2.0", categories = {
				services = services, trainers = trainers, dungeons = dungeons, spirithealers = healers,
				creatures = creatures, items = items,
			} }
			session(_G.MapScoutDB)
			ns.Contribute.SetOn(true)
		end

		local function kept(kind)
			local n = 0
			for _ in pairs(_G.MapScoutDB.contribution[kind] or {}) do
				n = n + 1
			end
			return n
		end

		before_each(function()
			services = {
				maps = { [1455] = { { "bank", 3561, 6043, "Alliance", "esES", 1 }, { "mailbox", 5000, 5000, "", "", 0 } } },
				names = { esES = { "Las Arcas" } },
			}
			trainers = { maps = { [1455] = { { "class", "MAGE", 2000, 2000, "Alliance", "esES", 1 } } },
				names = { esES = { "Sala de los Misterios" } } }
			dungeons = {
				entrances = { [90] = { "dungeon", 1426, 5000, 5000, 26 }, [91] = { "dungeon", 0, 0, 0, 0 } },
				doors = { [189] = { { "library", 1426, 1000, 1000 } } },
			}
			healers = { maps = { [1426] = { { 4000, 4286 } } } }
			creatures = { creatures = {
				[116] = { names = { enUS = "Defias Thug" }, areas = { { 1455, 4000, 4000, 6000, 4000, 6000, 6000, 4000, 6000 } } },
				[46] = { names = { enUS = "Murloc Scout" }, points = { { 1455, 2000, 2000 } } },
			} }
			items = { items = {
				[2589] = { names = { enUS = "Linen Cloth" }, sources = {
					{ "npc", 116, areas = { { 1455, 4000, 4000, 6000, 4000, 6000, 6000, 4000, 6000 } } },
					{ "object", 55, points = { { 1455, 2000, 2000 } } },
					{ "npc", 263389, instances = { 3065 } }, -- dropped inside a dungeon (#432)
				} },
				[1019] = { names = { enUS = "Red Linen Bandana" }, quests = { 83 }, sources = { { "npc", 116,
					points = { { 1455, 8000, 8000 } } } } },
				[247884] = { names = { enUS = "Glowing Residue" }, sources = { { "item", 247883 } } },
			} }
		end)

		it("not an item looted from a source the pack has there, but elsewhere or from another source", function()
			withPack()
			local function drop(item, source, sourceID, x, y)
				local record = { item = item, name = "?", source = source, sourceID = sourceID, locale = "enUS", at = 7 }
				if x then
					record.map, record.x, record.y = 1455, x, y
				end
				ns.Contribute.Keep("drop", record)
			end
			drop(2589, "npc", 116, 0.5, 0.5) -- inside its area
			drop(2589, "object", 55, 0.205, 0.2) -- 5 yards from its point
			drop(247884, "item", 247883) -- a container the pack has
			assert.are.equal(0, kept("drops"))
			drop(2589, "npc", 116, 0.8, 0.2) -- far from that source's area
			drop(2589, "npc", 46, 0.5, 0.5) -- a source the pack does not have for it
			drop(247884, "item", 9) -- another container
			drop(7, "npc", 116, 0.5, 0.5) -- an item the pack does not have
			assert.are.equal(4, kept("drops"))
			assert.are.same({}, ReportedErrors)
		end)

		it("not an item dropped inside an instance the pack has for that source, but in another one (#432)", function()
			withPack()
			local function drop(instance)
				ns.Contribute.Keep("drop", { item = 2589, name = "?", source = "npc", sourceID = 263389, locale = "enUS",
					instance = instance, difficulty = 1, at = 7 })
			end
			drop(3065)
			assert.are.equal(0, kept("drops"))
			drop(2000)
			assert.are.equal(1, kept("drops"))
		end)

		it("not a quest item the pack has there for that quest, but one for a quest it does not know", function()
			withPack()
			local function questitem(quest)
				ns.Contribute.Keep("questitem", { item = 1019, name = "?", quests = { quest }, source = "npc", sourceID = 116,
					locale = "enUS", map = 1455, x = 0.8, y = 0.8, at = 7 })
			end
			questitem(83)
			assert.are.equal(0, kept("questitems"))
			questitem(84)
			assert.are.equal(1, kept("questitems"))
		end)

		it("not a creature killed inside its area or near its point, but elsewhere", function()
			withPack()
			local function kill(npcID, x, y)
				ns.Contribute.Keep("kill", { npc = npcID, name = "?", locale = "enUS", map = 1455, x = x, y = y, at = 7 })
			end
			kill(116, 0.5, 0.5) -- inside its area
			kill(116, 0.605, 0.4) -- 5 yards from a corner
			kill(46, 0.205, 0.2) -- 5 yards from its point
			assert.are.equal(0, kept("kills"))
			kill(116, 0.8, 0.8) -- far from its area
			kill(46, 0.5, 0.5) -- far from its point
			kill(118, 0.5, 0.5) -- a creature the pack does not have
			assert.are.equal(3, kept("kills"))
			assert.are.same({}, ReportedErrors)
		end)

		it("not a service the pack has near that place, but one farther away", function()
			withPack()
			frame:Fire("BANKFRAME_OPENED")
			assert.are.equal(0, ns.Contribute.Count())
			here = { 0.38612, 0.60433 } -- 30 yards away
			frame:Fire("BANKFRAME_OPENED")
			assert.are.equal(1, ns.Contribute.Count())
			assert.are.same({}, ReportedErrors)
		end)

		it("everything useful when there is no pack", function()
			ns.Contribute.SetOn(true)
			frame:Fire("BANKFRAME_OPENED")
			assert.are.equal(1, ns.Contribute.Count())
		end)

		it("not what the pack never needs: flight masters, gossip", function()
			ns.Contribute.SetOn(true)
			frame:Fire("TAXIMAP_OPENED")
			frame:Fire("GOSSIP_SHOW")
			assert.are.equal(0, ns.Contribute.Count())
		end)

		it("every vendor, with its title (quartermasters), even where the pack has repairs", function()
			services.maps[1455][1] = { "repair", 3561, 6043, "Alliance", "esES", 1 }
			withPack()
			StubGlobals({ C_TooltipInfo = { GetUnit = function()
				return { lines = { {}, { leftText = "Intendente de Forjaz" } } }
			end } })
			frame:Fire("MERCHANT_SHOW")
			local vendor = _G.MapScoutDB.contribution.npcs[4092]
			assert.is_true(vendor.services.vendor)
			assert.are.equal("Intendente de Forjaz", vendor.title)
		end)

		it("holds vendors apart from the other NPCs", function()
			ns.Contribute.SetOn(true)
			ns.Contribute.MAX.vendors = 1
			frame:Fire("MERCHANT_SHOW")
			npc.guid = "Creature-0-1-2-3-5000-000"
			frame:Fire("MERCHANT_SHOW") -- no room for another vendor
			frame:Fire("BANKFRAME_OPENED") -- but for a banker
			assert.are.equal(2, kept("npcs"))
			assert.is_nil(_G.MapScoutDB.contribution.npcs[5000].services.vendor)
			ns.Contribute.MAX.vendors = 150
		end)

		it("not a trainer or a mailbox the pack has there", function()
			withPack()
			here = { 0.2, 0.2 }
			frame:Fire("TRAINER_SHOW")
			npc.guid = nil
			here = { 0.5003, 0.5 }
			frame:Fire("MAIL_SHOW")
			assert.are.equal(0, ns.Contribute.Count())
			here = { 0.6, 0.5 }
			frame:Fire("MAIL_SHOW")
			assert.are.equal(1, kept("objects"))
		end)

		it("a meeting stone, unless the pack has one there", function()
			withPack()
			here = { 0.5, 0.5 }
			frame:Fire("LFG_LIST_SHOW_SEARCH", { 1981 }, true)
			assert.are.equal(1, kept("objects")) -- no meeting stones in the pack yet
			pack.categories.meetingstones = { maps = { [1455] = { { "meetingstone", 5000, 5000, { 1981 } } } } }
			session(_G.MapScoutDB)
			ns.Contribute.SetOn(true)
			_G.MapScoutDB.contribution.objects = {}
			frame:Fire("LFG_LIST_SHOW_SEARCH", { 1981 }, true)
			assert.are.equal(0, kept("objects"))
		end)

		it("not a guard's answer the pack has, by its name in that language", function()
			withPack()
			local answer = { map = 1455, x = 0.3561, y = 0.6043, name = "Las Arcas", locale = "esES", asked = "Banco" }
			ns.Contribute.Keep("direction", answer)
			assert.are.equal(0, ns.Contribute.Count())
			answer.locale = "enUS" -- the pack has no English name for it yet
			ns.Contribute.Keep("direction", answer)
			assert.are.equal(1, kept("directions"))
			ns.Contribute.Keep("direction", { map = 1455, x = 0.2, y = 0.2, name = "Sala de los Misterios",
				locale = "esES", asked = "Instructor de clases > Mago" })
			assert.are.equal(1, kept("directions"))
		end)

		it("not an entrance or door the pack has, but one not confirmed yet", function()
			withPack()
			ns.Contribute.Keep("entrance", { instance = 90, name = "Gnomeregan", kind = "party", map = 1426, x = 0.501, y = 0.5 })
			ns.Contribute.Keep("entrance", { instance = 189, name = "Monasterio", kind = "party", map = 1426, x = 0.1, y = 0.1 })
			assert.are.equal(0, ns.Contribute.Count())
			ns.Contribute.Keep("entrance", { instance = 91, name = "Nueva", kind = "party", map = 1426, x = 0.3, y = 0.3 })
			ns.Contribute.Keep("entrance", { instance = 90, name = "Gnomeregan", kind = "party", map = 1426, x = 0.6, y = 0.5 })
			assert.are.equal(2, kept("entrances"))
		end)

		it("not a graveyard the pack has, measured on another map of the continent", function()
			withPack()
			-- (0.4, 0.4286) of Dun Morogh is (0, 0) of Ironforge's map: 2000, 1500 yards
			ns.Contribute.Keep("death", { map = 1455, x = 0, y = 0, continent = 1415 })
			assert.are.equal(0, ns.Contribute.Count())
			ns.Contribute.Keep("healer", { npc = 6491, map = 1426, x = 0.7, y = 0.7 })
			assert.are.equal(1, kept("graveyards"))
		end)

		it("builds the pack only for the check, and gives the memory back", function()
			withPack()
			frame:Fire("BANKFRAME_OPENED")
			assert.are.same({}, ns.Packs.Built())
			ns.Packs.Get("services") -- its provider is on: it stays
			frame:Fire("BANKFRAME_OPENED")
			assert.are.same({ "services" }, ns.Packs.Built())
		end)

		it("checks nothing in combat, and keeps it when the fight is over", function()
			ns.Contribute.SetOn(true)
			combat = true
			frame:Fire("BANKFRAME_OPENED")
			assert.are.equal(0, ns.Contribute.Count())
			combat = false
			frame:Fire("PLAYER_REGEN_ENABLED")
			assert.are.equal(1, ns.Contribute.Count())
			assert.is_nil(frame.events.PLAYER_REGEN_ENABLED)
		end)

		it("holds at most MAX of each kind; a sent one makes room", function()
			ns.Contribute.SetOn(true)
			ns.Contribute.MAX.objects = 2
			npc.guid = nil
			for i = 1, 3 do
				here = { 0.1 * i, 0.5 }
				frame:Fire("MAIL_SHOW")
			end
			assert.are.equal(2, kept("objects"))
			local _, first = next(_G.MapScoutDB.contribution.objects)
			first.sent = true
			frame:Fire("MAIL_SHOW")
			assert.are.equal(2, kept("objects"))
			assert.is_nil(_G.MapScoutDB.contribution.objects[next(_G.MapScoutDB.contribution.objects)].sent)
			ns.Contribute.MAX.objects = 100
		end)

		it("drops what a new pack version has gained, sent or not, once per version", function()
			ns.Contribute.SetOn(true)
			frame:Fire("BANKFRAME_OPENED") -- no pack yet: kept
			_G.MapScoutDB.contribution.npcs[4092].sent = true
			npc.guid = "Creature-0-1-2-3-5000-000"
			here = { 0.9, 0.9 }
			frame:Fire("BANKFRAME_OPENED")
			assert.are.equal(2, ns.Contribute.Count())
			withPack("0.3.0")
			RunTimers()
			assert.are.equal(1, ns.Contribute.Count())
			assert.is_nil(_G.MapScoutDB.contribution.npcs[4092])
			assert.are.equal("0.3.0", _G.MapScoutDB.contribution.pack)
			assert.are.same({}, ns.Packs.Built())
			services.maps[1455][3] = { "bank", 9000, 9000, "Alliance", "esES", 1 }
			withPack("0.3.0") -- same version: not checked again
			RunTimers()
			assert.are.equal(1, ns.Contribute.Count())
		end)
	end)

	describe("sending", function()
		local opened

		local function said(text)
			for _, line in ipairs(ChatLog) do
				if line:find(text, 1, true) then
					return true
				end
			end
			return false
		end

		local function keepTwo()
			pack = { version = "0.2.0", categories = {} }
			session(nil)
			ns.Contribute.SetOn(true)
			frame:Fire("BANKFRAME_OPENED")
			ns.Contribute.Keep("entrance", { instance = 90, name = "Gnomeregan", kind = "party", map = 1426, x = 0.3, y = 0.3 })
			opened = nil
			ns.CopyWindow = { Open = function(spec) opened = spec end }
		end

		it("the login line links to the window, with the plural", function()
			keepTwo()
			session(_G.MapScoutDB)
			assert.is_true(said("You have 2 new entries. |cff71d5ff|Haddon:MapScout:contribute|hShare them now!|h|r"))
		end)

		it("/ms contribute and the chat link open the window with what is new", function()
			keepTwo()
			SlashCmdList.MAPSCOUT("contribute")
			assert.are.equal("Share what you saved", opened.title)
			assert.are.equal("New since you last sent: 2 entries.", opened.intro)
			-- by group, as «See data» and the page (#645): a row each, its count and lines
			assert.are.same({ "Services", "Dungeon entrances" }, { opened.groups[1].label, opened.groups[2].label })
			assert.are.same({ 1, 1 }, { opened.groups[1].count, opened.groups[2].count })
			assert.matches("Gnomeregan", opened.groups[2].lines[1], 1, true)
			assert.matches("Ctrl+C", opened.after, 1, true)
			assert.are.equal("https://calderon.github.io/mapscout/contribute/", opened.address)
			assert.matches("^%-%-%-%-%-BEGIN MAPSCOUT 1 PLAIN%-%-%-%-%-\ncontribution\t1\t", opened.text)
			assert.matches("\n%-%-%-%-%-END MAPSCOUT%-%-%-%-%-$", opened.text)
			opened = nil
			assert.is_true(ns.Contribute.OnLink("addon:MapScout:contribute"))
			assert.is_not_nil(opened)
			assert.is_false(ns.Contribute.OnLink("addon:Other:thing"))
		end)

		it("«I sent it» marks what was in the text as sent; closing does not", function()
			keepTwo()
			ns.Contribute.Share() -- opened and closed without sending
			assert.are.equal(2, ns.Contribute.CountNew())
			ns.Contribute.Share()
			ns.Contribute.Keep("graveyard", nil) -- nothing
			ns.Contribute.Keep("healer", { npc = 6491, map = 1426, x = 0.7, y = 0.7 }) -- after the text was made
			opened.confirm.onClick()
			assert.are.equal("|cff33ff99MapScout|r: Thank you for contributing! We have marked the entries as sent.",
				ChatLog[#ChatLog])
			assert.are.equal(1, ns.Contribute.CountNew()) -- the graveyard was not in the text
			assert.are.equal(3, ns.Contribute.Count())
		end)

		it("with nothing new, says so instead of opening", function()
			pack = { version = "0.2.0", categories = {} }
			session(nil)
			opened = nil
			ns.CopyWindow = { Open = function(spec) opened = spec end }
			SlashCmdList.MAPSCOUT("contribute")
			assert.is_nil(opened)
			assert.matches("there is nothing to send yet", ChatLog[#ChatLog], 1, true)
			keepTwo()
			ns.Contribute.Share()
			opened.confirm.onClick()
			opened = nil
			SlashCmdList.MAPSCOUT("contribute")
			assert.is_nil(opened)
			assert.matches("you have already sent everything saved", ChatLog[#ChatLog], 1, true)
		end)

		it("a record forgotten while the window was open is not marked", function()
			keepTwo()
			ns.Contribute.Share()
			SlashCmdList.MAPSCOUT("contribute clear")
			assert.are.equal(0, ns.Contribute.Export.MarkSent({ { "npcs", 4092, {} } }))
			opened.confirm.onClick()
			assert.are.equal(0, ns.Contribute.Count())
		end)
	end)

	describe("the copied text", function()
		local Export

		before_each(function()
			session(nil)
			Export = ns.Contribute.Export
		end)

		it("is plain between its marks when the client can't compress", function()
			assert.are.equal("-----BEGIN MAPSCOUT 1 PLAIN-----\na\tb\n-----END MAPSCOUT-----", Export.Wrap("a\tb"))
		end)

		it("is compressed in Base64 lines of 76 letters when it can be and it is shorter", function()
			local long = ("x"):rep(200)
			StubGlobals({ C_EncodingUtil = {
				CompressString = function(text, method)
					assert.are.equal(0, method)
					return "z" .. #text
				end,
				EncodeBase64 = function(data) return ("Q"):rep(100) .. data end,
			} })
			assert.are.equal("-----BEGIN MAPSCOUT 1 DEFLATE-----\n" .. ("Q"):rep(76) .. "\n" .. ("Q"):rep(24) .. "z200"
				.. "\n-----END MAPSCOUT-----", Export.Wrap(long))
			assert.matches("PLAIN", Export.Wrap("short")) -- compressed it would be longer
		end)

		it("is plain when compressing fails", function()
			StubGlobals({ C_EncodingUtil = {
				CompressString = function() error("no") end,
				EncodeBase64 = function(data) return data end,
			} })
			assert.matches("PLAIN", Export.Wrap(("x"):rep(200)))
		end)
	end)

	describe("quests", function()
		local harlan = { kind = "npc", id = 1427, spawn = "AA", name = "Harlan Bagley", map = 1453, x = 0.5, y = 0.7 }

		local function said(text)
			local n = 0
			for _, line in ipairs(ChatLog) do
				if line:find(text, 1, true) then
					n = n + 1
				end
			end
			return n
		end

		it("keeps one record per quest and names a new giver or ender as a location, once", function()
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("quest", { id = 333, step = "offer", title = "Harlan", text = "A", who = harlan, at = 5 })
			ns.Contribute.Keep("quest", { id = 333, step = "offer", title = "Harlan", text = "A", who = harlan, at = 6 })
			ns.Contribute.Keep("quest", { id = 333, step = "accept", title = "Harlan", level = 2, at = 7 })
			local quest = _G.MapScoutDB.contribution.quests[333]
			assert.are.same({ "A", 2 }, { quest.text, quest.level })
			assert.is_nil(quest.at)
			assert.are.equal(1, said("saved: Harlan Bagley (quest: Harlan)."))
			assert.are.equal(1, ns.Contribute.CountNew())
		end)

		it("names an object that offers a quest as a location", function()
			ns.Contribute.SetOn(true)
			local poster = { kind = "object", id = 1561, name = "Wanted Poster", map = 1453, x = 0.5, y = 0.7 }
			ns.Contribute.Keep("quest", { id = 334, step = "offer", title = "Wanted: Hogger", who = poster })
			assert.are.equal(1, said("saved: Wanted Poster (quest: Wanted: Hogger)."))
			assert.are.equal("Wanted Poster", _G.MapScoutDB.contribution.quests[334].givers["object:1561"].name)
		end)

		it("names a bag item that starts a quest, from the bags, and one without a name not at all", function()
			ns.Contribute.SetOn(true)
			local scroll = { kind = "item", id = 6766, name = "Old Scroll" }
			ns.Contribute.Keep("quest", { id = 335, step = "offer", title = "The Scroll", who = scroll })
			assert.are.equal(1, said("saved: Old Scroll (quest: The Scroll, from your bags)."))
			ns.Contribute.Keep("quest", { id = 336, step = "offer", title = "Unnamed", who = { kind = "item", id = 7000 } })
			assert.are.equal(0, said("Unnamed"))
			assert.is_truthy(_G.MapScoutDB.contribution.quests[336].givers["item:7000"])
		end)

		it("sends a quest again when something new about it is added", function()
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("quest", { id = 333, step = "offer", title = "Harlan", who = harlan })
			_G.MapScoutDB.contribution.quests[333].sent = true
			ns.Contribute.Keep("quest", { id = 333, step = "offer", title = "Harlan", who = harlan })
			assert.is_true(_G.MapScoutDB.contribution.quests[333].sent)
			ns.Contribute.Keep("quest", { id = 333, step = "complete", title = "Harlan", completion = "Gracias." })
			assert.is_nil(_G.MapScoutDB.contribution.quests[333].sent)
		end)

		it("keeps a quest of the log without a line in the chat, and a later giver as a location", function()
			ns.Contribute.SetOn(true)
			local before = #ChatLog
			ns.Contribute.Keep("quest", { id = 333, step = "accept", title = "Harlan", level = 2, scan = true })
			assert.are.equal(before, #ChatLog)
			assert.are.equal(2, _G.MapScoutDB.contribution.quests[333].level)
			assert.is_nil(_G.MapScoutDB.contribution.quests[333].givers)
			_G.MapScoutDB.contribution.quests[333].sent = true
			ns.Contribute.Keep("quest", { id = 333, step = "accept", title = "Harlan", text = "A", scan = true })
			assert.is_true(_G.MapScoutDB.contribution.quests[333].sent) -- already kept: nothing added
			ns.Contribute.Keep("quest", { id = 333, step = "complete", title = "Harlan", who = harlan })
			assert.are.equal(1, said("saved: Harlan Bagley (quest: Harlan)."))
			assert.is_truthy(_G.MapScoutDB.contribution.quests[333].enders["npc:1427"])
		end)

		it("keeps nothing in combat until the fight is over", function()
			ns.Contribute.SetOn(true)
			combat = true
			ns.Contribute.Keep("quest", { id = 333, step = "offer", title = "Harlan", who = harlan })
			assert.is_nil(_G.MapScoutDB.contribution.quests and _G.MapScoutDB.contribution.quests[333])
			combat = false
			frame:Fire("PLAYER_REGEN_ENABLED")
			assert.is_truthy(_G.MapScoutDB.contribution.quests[333])
		end)

		it("holds at most MAX quests", function()
			ns.Contribute.SetOn(true)
			ns.Contribute.MAX.quests = 1
			ns.Contribute.Keep("quest", { id = 1, step = "offer", title = "A", who = harlan })
			ns.Contribute.Keep("quest", { id = 2, step = "offer", title = "B", who = harlan })
			assert.is_nil(_G.MapScoutDB.contribution.quests[2])
			ns.Contribute.MAX.quests = 150
		end)

		it("are never dropped by a new pack version (the pack has no quests yet)", function()
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("quest", { id = 333, step = "offer", title = "Harlan", who = harlan })
			pack = { version = "0.3.0", categories = {} }
			fakePack(pack.categories)
			assert.are.equal(0, ns.Contribute.Prune())
			assert.is_truthy(_G.MapScoutDB.contribution.quests[333])
		end)

		it("are sent as a quest line and its own lines", function()
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("quest", { id = 333, step = "offer", title = "Harlan", locale = "enUS", sex = 2, who = harlan,
				text = "Hola, chico.\n\nVe a C:\\Rema.", objective = "Lleva el paño.", money = 17, xp = 40,
				choices = { { id = 279897, count = 1 }, { id = 280095, count = 1 } }, spells = { 1459 } })
			ns.Contribute.Keep("quest", { id = 333, step = "offer", title = "Harlan", sex = 3, text = "Hola, chica.\n\nVe a C:\\Rema." })
			ns.Contribute.Keep("quest", { id = 333, step = "accept", title = "Harlan", level = 2, elite = true, repeatable = true,
				header = "Elwynn Forest", faction = "Alliance",
				objectives = { { type = "item", amount = 8, text = "Paño" }, { type = "monster", amount = 2 } } })
			ns.Contribute.Keep("quest", { id = 333, step = "complete", title = "Harlan", required = { { id = 2592, count = 60 } },
				who = { kind = "npc", id = 1428, spawn = "BB", name = "Rema", map = 1453, x = 0.6, y = 0.3 } })
			ns.Contribute.Keep("quest", { id = 334, step = "offer", title = "Next", locale = "enUS", who = { kind = "item", id = 6766 },
				follows = 333 })
			ns.Contribute.Keep("quest", { id = 333, step = "provided", title = "Harlan",
				provided = { { id = 2832, count = 1 }, { id = 5057, count = 5 } } })
			local text, n, counts = ns.Contribute.Export.Collect()
			assert.are.equal(2, n)
			assert.are.equal(2, counts.quests)
			local lines = { strsplitStub("\n", text) }
			table.remove(lines, 1)
			assert.are.same({
				"quest\t333\tenUS\tHarlan\t2\t\t\t1\t\t1\t\t\t\t17\t40\t\t\t279897:1 280095:1\t1459\t2592:60\t334\t2832:1 5057:5\tElwynn Forest\tAlliance",
				"questtext\t333\ttext\t2\tHola, chico.\\n\\nVe a C:\\\\Rema.",
				"questtext\t333\ttext\t3\tHola, chica.\\n\\nVe a C:\\\\Rema.",
				"questtext\t333\tobjective\t2\tLleva el paño.",
				"questobjective\t333\t1\titem\t8\tPaño",
				"questobjective\t333\t2\tmonster\t2\t",
				"questwho\t333\tgiver\tnpc\t1427\tHarlan Bagley\t1453:0.5:0.7:AA",
				"questwho\t333\tender\tnpc\t1428\tRema\t1453:0.6:0.3:BB",
				"quest\t334\tenUS\tNext\t\t\t\t\t\t\t\t\t\t\t\t\t\t\t\t\t\t\t\t",
				"questwho\t334\tgiver\titem\t6766\t\t",
			}, lines)
		end)
	end)

	describe("export", function()
		it("has nothing to send before anything is kept", function()
			assert.are.same({ nil, 0 }, { ns.Contribute.Export.Text() })
		end)

		it("is a header and one line per record not sent, in a fixed format", function()
			pack = { version = "0.2.0", categories = {} }
			session(nil)
			ns.Contribute.SetOn(true)
			StubGlobals({ CanMerchantRepair = function() return true end })
			npc.name = "Banquero\tTilda"
			frame:Fire("BANKFRAME_OPENED")
			frame:Fire("MERCHANT_SHOW")
			ns.Contribute.Keep("entrance", { instance = 90, name = "Gnomeregan", kind = "party", map = 1426, x = 0.3, y = 0.3 })
			ns.Contribute.Keep("direction", { map = 1455, x = 0.2, y = 0.2, name = "Las Arcas", locale = "esES",
				asked = "Banco", poi = 0, texture = 7, guard = 5595 })
			ns.Contribute.Keep("death", { map = 1426, x = 0.4, y = 0.4, continent = 1415, cx = 0.5, cy = 0.6, died = 1455 })
			npc.guid = nil
			frame:Fire("MAIL_SHOW")
			local text, n = ns.Contribute.Export.Text()
			assert.are.equal(5, n)
			local id = _G.MapScoutDB.contribution.id
			assert.are.same({
				"contribution\t1\t" .. id .. "\tenUS\t0.2.0\t1.60.1.71139",
				"npc\t4092\tenUS\tBanquero Tilda\tAlliance\t\tbank repair vendor\t\t1455\t0.3561\t0.6043\t1455:0.3561:0.6043:000",
				"object\tmailbox\t\t1455\t0.3561\t0.6043",
				"entrance\t90\tGnomeregan\tparty\t1426\t0.3\t0.3",
				"direction\tesES\tBanco\tLas Arcas\t0\t7\t5595\t1455\t0.2\t0.2",
				"graveyard\tdeath\t\t1426\t0.4\t0.4\t1415\t0.5\t0.6\t1455",
			}, { strsplitStub("\n", text) })
			_G.MapScoutDB.contribution.npcs[4092].sent = true
			text, n = ns.Contribute.Export.Text()
			assert.are.equal(4, n)
			assert.is_nil(text:find("npc\t", 1, true))
		end)

		it("follows a meeting stone's line with its group finder activities", function()
			pack = { version = "0.2.0", categories = {} }
			session(nil)
			ns.Contribute.SetOn(true)
			frame:Fire("LFG_LIST_SHOW_SEARCH", { 1982, 1981 }, true)
			local text, n = ns.Contribute.Export.Text()
			assert.are.equal(1, n)
			local id = _G.MapScoutDB.contribution.id
			assert.are.same({
				"contribution\t1\t" .. id .. "\tenUS\t0.2.0\t1.60.1.71139",
				"object\tmeetingstone\t\t1455\t0.3561\t0.6043",
				"objectactivities\t1981 1982",
			}, { strsplitStub("\n", text) })
		end)

		it("goes in parts when the copy would not fit in the limit", function()
			pack = { version = "0.2.0", categories = {} }
			session(nil)
			ns.Contribute.SetOn(true)
			for i = 1, 5 do
				ns.Contribute.Keep("entrance", { instance = 90 + i, name = "Dungeon " .. i, kind = "party", map = 1426,
					x = 0.1 * i, y = 0.3 })
			end
			local Export = ns.Contribute.Export
			local all = Export.Collect()
			local limit = #Export.Wrap(all) - 1
			local text, n, counts, picked, left = Export.Collect(limit)
			assert.are.equal(4, n)
			assert.are.equal(1, left)
			assert.are.equal(4, counts.entrances)
			assert.is_true(#Export.Wrap(text) <= limit)
			assert.are.equal(all:sub(1, #text), text)
			assert.are.equal(4, Export.MarkSent(picked))
			text, n, counts, picked, left = Export.Collect(limit)
			assert.are.equal(1, counts.entrances)
			assert.are.equal(1, #picked)
			assert.are.same({ 1, 0 }, { n, left })
			assert.matches("Dungeon 5", text, 1, true)
			-- at least one record, even when none fits
			assert.are.equal(1, select(2, Export.Collect(1)))
		end)

		it("shows the next part after «I sent it»", function()
			pack = { version = "0.2.0", categories = {} }
			session(nil)
			ns.Contribute.SetOn(true)
			for i = 1, 3 do
				ns.Contribute.Keep("entrance", { instance = 90 + i, name = "Dungeon " .. i, kind = "party", map = 1426,
					x = 0.1 * i, y = 0.3 })
			end
			local Export = ns.Contribute.Export
			local saved = Export.LIMIT
			Export.LIMIT = #Export.Wrap((Export.Collect())) - 1
			local shown = {}
			ns.CopyWindow = { Open = function(spec) shown[#shown + 1] = spec end }
			ns.Contribute.Share()
			assert.matches("in parts", shown[1].intro, 1, true)
			assert.matches("New since you last sent: 3 entries", shown[1].intro, 1, true)
			assert.are.equal(2, shown[1].groups[1].count) -- what is in this part
			assert.are.equal(2, #shown[1].groups[1].lines)
			shown[1].confirm.onClick()
			assert.are.equal(2, #shown)
			assert.is_nil(shown[2].intro:find("in parts", 1, true))
			Export.LIMIT = saved
		end)
	end)
	describe("quest items", function()
		-- 1455 is 1000 x 700 yards: 0.01 of its width is 10 yards
		local function bundle(x, quests)
			return { item = 13872, name = "Fardo de madera", quests = quests or { 5545 }, source = "object",
				sourceID = 176793, locale = "enUS", map = 1455, x = x, y = 0.5, at = 7 }
		end

		local function said(text)
			local n = 0
			for _, line in ipairs(ChatLog) do
				if line:find(text, 1, true) then
					n = n + 1
				end
			end
			return n
		end

		local function count(t)
			local n = 0
			for _ in pairs(t) do
				n = n + 1
			end
			return n
		end

		it("keeps one record per item, source and place, and names each new one", function()
			session(nil)
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("questitem", bundle(0.5))
			ns.Contribute.Keep("questitem", bundle(0.505)) -- 5 yards: the same place
			ns.Contribute.Keep("questitem", bundle(0.53)) -- 30 yards: another point
			local drops = _G.MapScoutDB.contribution.questitems
			assert.are.equal(2, count(drops))
			assert.are.equal(2, said("saved: Fardo de madera (from an object in ?)."))
			for _, entry in pairs(drops) do
				assert.is_nil(entry.at)
			end
		end)

		it("names the creature it came from", function()
			session(nil)
			ns.Contribute.SetOn(true)
			local wolf = bundle(0.5)
			wolf.source, wolf.sourceID, wolf.sourceName = "npc", 118, "Merodeador"
			ns.Contribute.Keep("questitem", wolf)
			assert.are.equal(1, said("saved: Fardo de madera (from Merodeador)."))
		end)

		it("sends a record again when another quest asks for it", function()
			session(nil)
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("questitem", bundle(0.5))
			local _, entry = next(_G.MapScoutDB.contribution.questitems)
			entry.sent = true
			ns.Contribute.Keep("questitem", bundle(0.5))
			assert.is_true(entry.sent)
			ns.Contribute.Keep("questitem", bundle(0.5, { 9000 }))
			assert.is_nil(entry.sent)
			assert.are.same({ 5545, 9000 }, entry.quests)
		end)

		it("waits for the fight to end", function()
			session(nil)
			ns.Contribute.SetOn(true)
			combat = true
			ns.Contribute.Keep("questitem", bundle(0.5))
			assert.are.equal(0, count(_G.MapScoutDB.contribution.questitems or {}))
			combat = false
			frame:Fire("PLAYER_REGEN_ENABLED")
			assert.are.equal(1, count(_G.MapScoutDB.contribution.questitems))
		end)

		it("holds at most MAX.questitems, a sent one making room", function()
			session(nil)
			ns.Contribute.SetOn(true)
			local saved = ns.Contribute.MAX.questitems
			ns.Contribute.MAX.questitems = 2
			ns.Contribute.Keep("questitem", bundle(0.1))
			ns.Contribute.Keep("questitem", bundle(0.3))
			ns.Contribute.Keep("questitem", bundle(0.5))
			assert.are.equal(2, count(_G.MapScoutDB.contribution.questitems))
			local _, first = next(_G.MapScoutDB.contribution.questitems)
			first.sent = true
			ns.Contribute.Keep("questitem", bundle(0.5))
			assert.are.equal(2, count(_G.MapScoutDB.contribution.questitems))
			ns.Contribute.MAX.questitems = saved
		end)

		it("sends a line of its own, counts it and shows it under quests", function()
			session(nil)
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("questitem", bundle(0.5, { 9000, 5545 }))
			local text, n, counts = ns.Contribute.Export.Collect()
			assert.are.equal(1, n)
			assert.are.equal(1, counts.questitems)
			assert.matches("\nquestitem\t13872\tenUS\tFardo de madera\t5545 9000\tobject\t176793\t\t1455\t0.5\t0.5\t$", text)
			local shown
			for _, group in ipairs(ns.Contribute.View.Groups()) do
				shown = group.group == "questitems" and group or shown
			end
			assert.are.same({ "Fardo de madera · from an object in ? · 50.0, 50.0" }, shown.lines)
		end)
	end)

	describe("kills", function()
		-- 1455 is 1000 x 700 yards: 0.01 of its width is 10 yards
		local function thug(x, quests, level)
			return { npc = 116, name = "Defias Thug", level = level == nil and 8 or level or nil, quests = quests,
				locale = "enUS", map = 1455, x = x, y = 0.5, at = 7 }
		end

		local function said(text)
			local n = 0
			for _, line in ipairs(ChatLog) do
				if line:find(text, 1, true) then
					n = n + 1
				end
			end
			return n
		end

		local function count(t)
			local n = 0
			for _ in pairs(t) do
				n = n + 1
			end
			return n
		end

		it("keeps one record per creature and place, without a chat line", function()
			session(nil)
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("kill", thug(0.5))
			ns.Contribute.Keep("kill", thug(0.505)) -- 5 yards: the same place
			ns.Contribute.Keep("kill", thug(0.53)) -- 30 yards: another point
			ns.Contribute.Keep("kill", thug(0.6, nil, false)) -- no level known
			local kills = _G.MapScoutDB.contribution.kills
			assert.are.equal(3, count(kills))
			assert.are.equal(0, said("Defias Thug"))
			for _, entry in pairs(kills) do
				assert.is_nil(entry.at)
			end
		end)

		it("sends a record again when a quest asks for that creature", function()
			session(nil)
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("kill", thug(0.5))
			local _, entry = next(_G.MapScoutDB.contribution.kills)
			entry.sent = true
			ns.Contribute.Keep("kill", thug(0.5))
			assert.is_true(entry.sent)
			ns.Contribute.Keep("kill", thug(0.5, { "83:1" }))
			assert.is_nil(entry.sent)
			assert.are.same({ "83:1" }, entry.quests)
		end)

		it("sends a record again when it learns whether the creature attacks on sight", function()
			session(nil)
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("kill", thug(0.5))
			local _, entry = next(_G.MapScoutDB.contribution.kills)
			entry.sent = true
			local hostile = thug(0.5)
			hostile.reaction = "hostile"
			ns.Contribute.Keep("kill", hostile)
			assert.is_nil(entry.sent)
			assert.are.equal("hostile", entry.reaction)
		end)

		it("waits for the fight to end", function()
			session(nil)
			ns.Contribute.SetOn(true)
			combat = true
			ns.Contribute.Keep("kill", thug(0.5))
			assert.are.equal(0, count(_G.MapScoutDB.contribution.kills or {}))
			combat = false
			frame:Fire("PLAYER_REGEN_ENABLED")
			assert.are.equal(1, count(_G.MapScoutDB.contribution.kills))
		end)

		it("holds at most MAX.kills, a sent one making room", function()
			session(nil)
			ns.Contribute.SetOn(true)
			local saved = ns.Contribute.MAX.kills
			ns.Contribute.MAX.kills = 2
			ns.Contribute.Keep("kill", thug(0.1))
			ns.Contribute.Keep("kill", thug(0.3))
			ns.Contribute.Keep("kill", thug(0.5))
			assert.are.equal(2, count(_G.MapScoutDB.contribution.kills))
			local _, first = next(_G.MapScoutDB.contribution.kills)
			first.sent = true
			ns.Contribute.Keep("kill", thug(0.5))
			assert.are.equal(2, count(_G.MapScoutDB.contribution.kills))
			ns.Contribute.MAX.kills = saved
		end)

		it("sends a line of its own, counts it and shows it", function()
			session(nil)
			ns.Contribute.SetOn(true)
			local record = thug(0.5, { "83:1", "1921:2" })
			record.reaction = "hostile"
			ns.Contribute.Keep("kill", record)
			local text, n, counts = ns.Contribute.Export.Collect()
			assert.are.equal(1, n)
			assert.are.equal(1, counts.kills)
			assert.matches("\nkill\t116\tenUS\tDefias Thug\t8\t1921:2 83:1\t1455\t0.5\t0.5\thostile$", text)
			local shown
			for _, group in ipairs(ns.Contribute.View.Groups()) do
				shown = group.group == "kills" and group or shown
			end
			assert.are.same({ "Defias Thug · enemy, level 8 · 50.0, 50.0" }, shown.lines)
		end)

		it("keeps a chest opened, says it in the chat, sends a line of its own and shows it", function()
			session(nil)
			ns.Contribute.SetOn(true)
			local chest = { object = 106319, name = "Battered Chest", locale = "enUS", map = 1455, x = 0.5, y = 0.5, at = 7 }
			ns.Contribute.Keep("opened", chest)
			ns.Contribute.Keep("opened", chest) -- the same place: nothing new
			assert.are.equal(1, said("Battered Chest"))
			local text, _, counts = ns.Contribute.Export.Collect()
			assert.are.equal(1, counts.opened)
			assert.matches("\nopened\t106319\tenUS\tBattered Chest\t1455\t0.5\t0.5", text)
			local shown
			for _, group in ipairs(ns.Contribute.View.Groups()) do
				shown = group.group == "opened" and group or shown
			end
			assert.are.same({ "Battered Chest · 50.0, 50.0" }, shown.lines)
		end)

		it("keeps a rare seen, says it in the chat, sends a line of its own and shows it", function()
			session(nil)
			ns.Contribute.SetOn(true)
			local narg = { npc = 79, name = "Narg the Taskmaster", level = 10, rank = "rare", reaction = "hostile",
				locale = "enUS", map = 1455, x = 0.5, y = 0.5, at = 7 }
			ns.Contribute.Keep("sighting", narg)
			ns.Contribute.Keep("sighting", narg) -- the same place: nothing new
			assert.are.equal(1, said("Narg the Taskmaster"))
			assert.are.equal(1, count(_G.MapScoutDB.contribution.sightings))
			local text, _, counts = ns.Contribute.Export.Collect()
			assert.are.equal(1, counts.sightings)
			assert.matches("\nsighting\t79\tenUS\tNarg the Taskmaster\t10\trare\thostile\t1455\t0.5\t0.5", text)
			local shown
			for _, group in ipairs(ns.Contribute.View.Groups()) do
				shown = group.group == "sightings" and group or shown
			end
			assert.are.same({ "Narg the Taskmaster · rare, level 10 · 50.0, 50.0" }, shown.lines)
		end)
	end)

	describe("quest times and deaths (#677)", function()
		local function count(t)
			local n = 0
			for _ in pairs(t) do
				n = n + 1
			end
			return n
		end

		it("keeps every quest time and death, silently, sends their lines and shows them", function()
			session(nil)
			ns.Contribute.SetOn(true)
			local lines = #ChatLog
			ns.Contribute.Keep("questtime", { quest = 12, minutes = 14, level = 5, at = 7 })
			ns.Contribute.Keep("questtime", { quest = 12, minutes = 1, at = 8 }) -- another sample of it
			ns.Contribute.Keep("slain", { npc = 40, level = 5, quests = { 12, 60 }, map = 1455, x = 0.5, y = 0.5, at = 9 })
			assert.are.equal(lines, #ChatLog) -- nothing in the chat
			assert.are.equal(2, count(_G.MapScoutDB.contribution.questtimes))
			for _, entry in pairs(_G.MapScoutDB.contribution.questtimes) do
				assert.is_nil(entry.at) -- never a time
			end
			local text, _, counts = ns.Contribute.Export.Collect()
			assert.are.same({ 2, 1 }, { counts.questtimes, counts.deaths })
			assert.matches("\nquesttime\t12\t14\t5", text)
			assert.matches("\nquesttime\t12\t1\t", text)
			assert.matches("\ndeath\t40\t5\t1455\t0.5\t0.5\t12 60", text)
			local shown = {}
			for _, group in ipairs(ns.Contribute.View.Groups()) do
				shown[group.group] = group.lines
			end
			assert.are.same({ "quest 12 · 1 minute", "quest 12 · 14 minutes" }, shown.questtimes)
			assert.are.same({ "creature 40 · you were level 5 · 50.0, 50.0" }, shown.deaths)
		end)
	end)

	describe("searches that found nothing (#679)", function()
		it("keeps each search once, silently, sends its line and shows it", function()
			session(nil)
			ns.Contribute.SetOn(true)
			local lines = #ChatLog
			ns.Contribute.Keep("nothing", { words = "pano rojo", locale = "esES", map = 1455, at = 7 })
			ns.Contribute.Keep("nothing", { words = "pano rojo", locale = "esES", map = 1455, at = 8 }) -- again: once
			ns.Contribute.Keep("nothing", { words = "pano rojo", locale = "esES", map = 1429, at = 9 }) -- elsewhere
			assert.are.equal(lines, #ChatLog) -- nothing in the chat
			local kept = _G.MapScoutDB.contribution.nothing
			local entry = kept["esES:1455:pano rojo"]
			assert.are.same({ "pano rojo", "esES", 1455 }, { entry.words, entry.locale, entry.map })
			assert.is_nil(entry.at) -- never a time
			local text, _, counts = ns.Contribute.Export.Collect()
			assert.are.equal(2, counts.nothing)
			assert.matches("\nnothing\tpano rojo\tesES\t1455", text)
			ns.Contribute.Export.MarkSent(select(4, ns.Contribute.Export.Collect()))
			ns.Contribute.Keep("nothing", { words = "pano rojo", locale = "esES", map = 1455, at = 10 })
			assert.is_nil(ns.Contribute.Export.Collect()) -- sent: not kept again
			local shown = {}
			for _, group in ipairs(ns.Contribute.View.Groups()) do
				shown[group.group] = group.lines
			end
			assert.are.equal(2, #shown.nothing)
			assert.matches("pano rojo", shown.nothing[1])
		end)
	end)

	describe("drops", function()
		-- 1455 is 1000 x 700 yards: 0.01 of its width is 10 yards
		local function cloth(x, source)
			return { item = 2589, name = "Linen Cloth", source = source or "npc", sourceID = 40, locale = "enUS",
				map = 1455, x = x, y = 0.5, at = 7 }
		end

		local function count(t)
			local n = 0
			for _ in pairs(t) do
				n = n + 1
			end
			return n
		end

		it("keeps one record per item, source and place, without a chat line", function()
			session(nil)
			ns.Contribute.SetOn(true)
			local before = #ChatLog
			ns.Contribute.Keep("drop", cloth(0.5))
			ns.Contribute.Keep("drop", cloth(0.505)) -- 5 yards: the same place
			ns.Contribute.Keep("drop", cloth(0.53)) -- 30 yards: another point
			ns.Contribute.Keep("drop", cloth(0.5, "object")) -- another source
			local drops = _G.MapScoutDB.contribution.drops
			assert.are.equal(3, count(drops))
			assert.are.equal(before, #ChatLog)
			for _, entry in pairs(drops) do
				assert.is_nil(entry.at)
			end
		end)

		it("holds at most MAX.drops, a sent one making room", function()
			session(nil)
			ns.Contribute.SetOn(true)
			local saved = ns.Contribute.MAX.drops
			ns.Contribute.MAX.drops = 2
			ns.Contribute.Keep("drop", cloth(0.1))
			ns.Contribute.Keep("drop", cloth(0.3))
			ns.Contribute.Keep("drop", cloth(0.5))
			assert.are.equal(2, count(_G.MapScoutDB.contribution.drops))
			local _, first = next(_G.MapScoutDB.contribution.drops)
			first.sent = true
			ns.Contribute.Keep("drop", cloth(0.5))
			assert.are.equal(2, count(_G.MapScoutDB.contribution.drops))
			ns.Contribute.MAX.drops = saved
		end)

		it("sends a line of its own, counts it and shows it", function()
			session(nil)
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("drop", cloth(0.5))
			local text, n, counts = ns.Contribute.Export.Collect()
			assert.are.equal(1, n)
			assert.are.equal(1, counts.drops)
			assert.matches("\ndrop\t2589\tenUS\tLinen Cloth\tnpc\t40\t1455\t0.5\t0.5\t$", text)
			assert.are.same({ "Linen Cloth · from a creature · 50.0, 50.0" }, viewGroup("drops").lines)
			-- named after a kept kill of the same creature
			ns.Contribute.Keep("kill", { npc = 40, name = "Kobold Miner", locale = "enUS", map = 1455, x = 0.1, y = 0.1 })
			assert.are.same({ "Linen Cloth · from Kobold Miner · 50.0, 50.0" }, viewGroup("drops").lines)
		end)

		it("sends a drop inside an instance with its instance and difficulty, and no place (#432)", function()
			session(nil)
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("drop", { item = 2589, name = "Linen Cloth", source = "npc", sourceID = 263389,
				locale = "enUS", instance = 3065, difficulty = 1, instanceName = "The Deadmines", at = 7 })
			local text = ns.Contribute.Export.Collect()
			assert.matches("\ndrop\t2589\tenUS\tLinen Cloth\tnpc\t263389\t\t\t\t3065:1$", text)
			assert.are.same({ "Linen Cloth · from a creature · The Deadmines" }, viewGroup("drops").lines)
		end)
	end)

	describe("fishing pools (#462)", function()
		it("keeps one record per pool and place, without a chat line, and sends a line of its own", function()
			session(nil)
			ns.Contribute.SetOn(true)
			local before = #ChatLog
			local function pool(x)
				return { name = "Sagefish School", locale = "enUS", map = 1455, x = x, y = 0.5, at = 7 }
			end
			ns.Contribute.Keep("pool", pool(0.5))
			ns.Contribute.Keep("pool", pool(0.51)) -- 10 yards: the same pool
			local text, n, counts = ns.Contribute.Export.Collect()
			assert.are.equal(1, n)
			assert.are.equal(1, counts.pools)
			assert.are.equal(before, #ChatLog)
			assert.matches("\npool\tenUS\tSagefish School\t1455\t0.5\t0.5", text)
			assert.are.same({ "Sagefish School · 50.0, 50.0" }, viewGroup("pools").lines)
		end)
	end)

	describe("vendors' stock", function()
		local function stock(items, name)
			return { npc = 1247, name = name or "Innkeeper Farley", locale = "enUS", items = items, at = 7 }
		end
		local BREAD = { price = 25, quantity = 1 }
		local WATER = { price = 20, quantity = 1, limited = true }

		it("adds up what each look showed, per vendor, without a chat line", function()
			session(nil)
			ns.Contribute.SetOn(true)
			local before = #ChatLog
			ns.Contribute.Keep("stock", stock({ [4540] = BREAD }))
			ns.Contribute.Keep("stock", stock({ [159] = WATER }))
			local entry = _G.MapScoutDB.contribution.stock[1247]
			assert.are.same({ [4540] = BREAD, [159] = WATER }, entry.items)
			assert.is_nil(entry.at)
			assert.are.equal(before, #ChatLog)
		end)

		it("is new again when an item was added, and holds at most MAX.stock vendors", function()
			session(nil)
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("stock", stock({ [4540] = BREAD }))
			local entry = _G.MapScoutDB.contribution.stock[1247]
			entry.sent = true
			ns.Contribute.Keep("stock", stock({ [4540] = BREAD })) -- nothing new
			assert.is_true(entry.sent)
			ns.Contribute.Keep("stock", stock({ [159] = WATER }))
			assert.is_nil(entry.sent)
			local saved = ns.Contribute.MAX.stock
			ns.Contribute.MAX.stock = 1
			ns.Contribute.Keep("stock", { npc = 5, name = "Other", locale = "enUS", items = { [1] = BREAD } })
			assert.is_nil(_G.MapScoutDB.contribution.stock[5])
			ns.Contribute.MAX.stock = saved
		end)

		it("sends a line of its own, counts it and shows it", function()
			session(nil)
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("stock", stock({ [4540] = BREAD, [159] = WATER,
				[29434] = { price = 0, quantity = 1, extended = true } }))
			local text, n, counts = ns.Contribute.Export.Collect()
			assert.are.equal(1, n)
			assert.are.equal(1, counts.stock)
			assert.matches("\nstock\t1247\tenUS\tInnkeeper Farley\t159:20:1:1: 4540:25:1:: 29434:0:1::1$", text)
			assert.are.same({ "Innkeeper Farley · 3 items on sale" }, viewGroup("stock").lines)
		end)
	end)

	describe("trainers' spells (#541)", function()
		local function training(services, name)
			return { npc = 3175, name = name or "Krunn", locale = "enUS", skill = "Mining", services = services, at = 7 }
		end
		local APPRENTICE = { level = 0, rank = 0, cost = 10, state = "used" }
		local TIN = { level = 0, rank = 65, cost = 50, item = 3576, state = "unavailable" }

		it("adds up what each look showed, is new again when a spell is added, and holds at most MAX.training", function()
			session(nil)
			ns.Contribute.SetOn(true)
			local before = #ChatLog
			ns.Contribute.Keep("training", training({ [2575] = APPRENTICE }))
			local entry = _G.MapScoutDB.contribution.training[3175]
			assert.is_nil(entry.at)
			assert.are.equal(before, #ChatLog)
			entry.sent = true
			ns.Contribute.Keep("training", training({ [2575] = APPRENTICE })) -- nothing new
			assert.is_true(entry.sent)
			ns.Contribute.Keep("training", training({ [3304] = TIN }))
			assert.is_nil(entry.sent)
			assert.is_not_nil(entry.services[2575])
			assert.is_not_nil(entry.services[3304])
			local saved = ns.Contribute.MAX.training
			ns.Contribute.MAX.training = 1
			ns.Contribute.Keep("training", { npc = 5, name = "Other", locale = "enUS", services = { [1] = TIN } })
			assert.is_nil(_G.MapScoutDB.contribution.training[5])
			ns.Contribute.MAX.training = saved
		end)

		it("sends a line of its own, counts it and shows it", function()
			session(nil)
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("training", training({ [2575] = APPRENTICE, [3304] = TIN }))
			local text, n, counts = ns.Contribute.Export.Collect()
			assert.are.equal(1, n)
			assert.are.equal(1, counts.training)
			assert.matches("\ntraining\t3175\tenUS\tKrunn\tMining\t2575:0:0:10::used 3304:0:65:50:3576:unavailable$",
				text)
			assert.are.same({ "Krunn · 2 spells taught" }, viewGroup("training").lines)
		end)
	end)

	describe("skinning counts (#719)", function()
		it("adds up each corpse skinned apart from its loot, sends a line of its own and shows it", function()
			session(nil)
			ns.Contribute.SetOn(true)
			local before = #ChatLog
			ns.Contribute.Keep("skin", { npc = 118, items = { { item = 2318, units = 2 } } })
			ns.Contribute.Keep("skin", { npc = 118, items = { { item = 2318, units = 1 }, { item = 783, units = 1 } } })
			local entry = _G.MapScoutDB.contribution.skinning[118]
			assert.are.same({ 2, { item = 2318, times = 2, units = 3 } }, { entry.loots, entry.items["2318"] })
			assert.is_nil(_G.MapScoutDB.contribution.loot[118])
			assert.are.equal(before, #ChatLog) -- no chat line
			local text, n, counts = ns.Contribute.Export.Collect()
			assert.are.same({ 1, 1 }, { n, counts.skinning })
			assert.matches("\nskin\t118\t2\t783:1:1 2318:2:3$", text)
			assert.are.same({ "creature 118 · 2 corpses skinned · 2 items" }, viewGroup("skinning").lines)
			entry.sent = true
			ns.Contribute.Keep("skin", { npc = 118, items = {} })
			assert.are.equal(1, _G.MapScoutDB.contribution.skinning[118].loots) -- only what came after
		end)
	end)

	describe("loot counts (#624)", function()
		local function corpse(items, quests)
			return { npc = 118, quests = quests or {}, items = items or {} }
		end

		it("adds up each corpse, and starts again from zero once sent", function()
			session(nil)
			ns.Contribute.SetOn(true)
			local before = #ChatLog
			ns.Contribute.Keep("loot", corpse({ { item = 2672, units = 1 } }, { 5545 }))
			ns.Contribute.Keep("loot", corpse({ { item = 2672, units = 2 }, { item = 750, quest = 5545, units = 1 } }, { 5545 }))
			local entry = _G.MapScoutDB.contribution.loot[118]
			assert.are.same({ 2, { [5545] = 2 } }, { entry.loots, entry.quests })
			assert.are.same({ item = 2672, times = 2, units = 3 }, entry.items["2672"])
			assert.are.same({ item = 750, quest = 5545, times = 1, units = 1 }, entry.items["750:5545"])
			assert.are.equal(before, #ChatLog) -- no chat line
			entry.sent = true
			ns.Contribute.Keep("loot", corpse())
			local again = _G.MapScoutDB.contribution.loot[118]
			assert.are.same({ 1, {}, nil }, { again.loots, again.items, again.sent }) -- only what came after
		end)

		it("holds at most MAX.loot creatures", function()
			session(nil)
			ns.Contribute.SetOn(true)
			local saved = ns.Contribute.MAX.loot
			ns.Contribute.MAX.loot = 1
			ns.Contribute.Keep("loot", corpse())
			ns.Contribute.Keep("loot", { npc = 5, items = {} })
			assert.is_nil(_G.MapScoutDB.contribution.loot[5])
			ns.Contribute.Keep("loot", corpse()) -- one already kept still counts
			assert.are.equal(2, _G.MapScoutDB.contribution.loot[118].loots)
			ns.Contribute.MAX.loot = saved
		end)

		it("sends a line of its own, counts it and shows it", function()
			session(nil)
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("loot", corpse({ { item = 2672, units = 1 }, { item = 750, quest = 5545, units = 1 } }, { 5545 }))
			ns.Contribute.Keep("loot", corpse({ { item = 2672, units = 2 } }, { 5545 }))
			local text, n, counts = ns.Contribute.Export.Collect()
			assert.are.equal(1, n)
			assert.are.equal(1, counts.loot)
			assert.matches("\nloot\t118\t2\t5545:2\t750:5545:1:1 2672::2:3$", text)
			assert.are.same({ "creature 118 · 2 corpses looted · 2 items" }, viewGroup("loot").lines)
		end)

		it("names the creature in its line when a kill, a sighting or the pack knows it; says 1 item (#647)", function()
			session(nil)
			ns.Contribute.SetOn(true)
			ns.Contribute.Keep("loot", { npc = 118, quests = {}, items = { { item = 2672, units = 1 } } })
			assert.are.same({ "creature 118 · 1 corpse looted · 1 item" }, viewGroup("loot").lines)
			_G.MapScoutDB.contribution.sightings = { s = { npc = 118, name = "Merodeador" } }
			assert.are.same({ "Merodeador · 1 corpse looted · 1 item" }, viewGroup("loot").lines)
			_G.MapScoutDB.contribution.kills = { k = { npc = 118, name = "Merodeador del bosque" } }
			assert.equals("Merodeador del bosque", ns.Contribute.View.CreatureName(118)) -- a kill first
			_G.MapScoutDB.contribution.kills, _G.MapScoutDB.contribution.sightings = nil, nil
			local packs = ns.Packs
			ns.Packs = { IsBuilt = function(name) return name == "creatures" end, Get = function()
				return { creatures = { [118] = { names = { enUS = "Prowler" } } } }
			end }
			assert.equals("Prowler", ns.Contribute.View.CreatureName(118))
			assert.is_nil(ns.Contribute.View.CreatureName(119))
			ns.Packs = packs
		end)
	end)
end)
