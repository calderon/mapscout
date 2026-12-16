-- UI/ChatLinks.lua: Alt-click a quest or item link in chat (#507)
describe("UI/ChatLinks.lua", function()
	local ns, ChatLinks, onRef, onAddon, mapShown, mapListener, opened, combat, keys, printed, window, box, searched, items

	local clock = 0
	local QUEST = "|cffffff00|Hquest:1046:24|h[Asalto a la isla de Fenris]|h|r"
	local ITEM = "|cffffffff|Hitem:2589::::::::24|h[Paño de lino]|h|r"

	before_each(function()
		ResetWoW()
		mapShown, opened, combat, printed, window, searched = false, 0, false, {}, nil, 0
		keys = { alt = true, shift = false, ctrl = false }
		items = { { entry = { id = 2589, name = "Paño de lino" } } }
		box = { text = "", SetText = function(self, t) self.text = t end, SetCursorPosition = function() end }
		StubGlobals({
			EventRegistry = { RegisterCallback = function(_, event, fn) if event == "SetItemRef" then onRef = fn end end },
			IsAltKeyDown = function() return keys.alt end,
			IsShiftKeyDown = function() return keys.shift end,
			IsControlKeyDown = function() return keys.ctrl end,
			InCombatLockdown = function() return combat end,
			GetTime = function() clock = clock + 1 return clock end,
			OpenWorldMap = function()
				opened = opened + 1
				mapShown = true
				mapListener("shown")
			end,
		})
		ns = NewNamespace()
		ns.L = setmetatable({ CHATLINK_NO_ITEM = "no data on %s", CHATLINK_OPEN_MAP = "open the map" },
			{ __index = function(_, k) return k end })
		ns.Print = function(msg) printed[#printed + 1] = msg end
		ns.RegisterDebug = function() end
		ns.RegisterEvent = function(event, _, fn) if event == "CHAT_MSG_ADDON" then onAddon = fn end end
		ns.Share = { MARKER = "MapScout", PREFIX = "MapScout", Marked = function(name) return "[MapScout: " .. name .. "]" end }
		ns.Words = function() return { "item", "objeto" } end
		ns.Map = { IsShown = function() return mapShown end, Listen = function(fn) mapListener = fn end }
		ns.Registry = { List = function() return { { id = "quests", enabled = true } } end }
		ns.Index = { Items = function(id)
			if id == "items" then
				return items
			end
			return { { key = "quests:7", entry = { id = 7, questID = 1046, name = "Asalto" } } }
		end }
		ns.QuestDetails = { InLog = function() return false end }
		ns.QuestInfo = { Get = function(id, title) return { questID = id, title = title } end }
		ns.QuestWindow = {
			Open = function(info, result) window = { info = info, result = result } end,
			IsShown = function() return window ~= nil end,
			Close = function() window = nil end,
		}
		ns.SearchBar = { box = box, Search = function() searched = searched + 1 end }
		ns.QuestDetails.Show = function(result) window = { result = result, quest = true } end
		ns.ResultDetails = { Open = function(result) window = { result = result } end,
			IsShown = function() return false end }
		-- yards, roughly: 1 map unit = 10000 yards, one map only
		local function yards(mapA, xa, ya, mapB, xb, yb)
			return mapA == mapB and math.sqrt((xa - xb) ^ 2 + (ya - yb) ^ 2) * 10000 or nil
		end
		ns.Yards = yards
		ns.PlacesOf = function(entry) return entry.spots end
		ns.PointsAsSpots = function() return nil end
		ns.NearestSpot = function(spots, mapID, x, y)
			local best
			for _, spot in ipairs(spots) do
				for i = 1, #spot.points, 2 do
					local d = yards(spot.mapID, spot.points[i], spot.points[i + 1], mapID, x, y)
					if d and (not best or d < best) then
						best = d
					end
				end
			end
			return nil, nil, nil, best
		end
		LoadAddonFile("UI/ChatLinks.lua", ns)
		ChatLinks = ns.ChatLinks
	end)

	local function click(link, text)
		onRef(nil, link, text)
		RunTimers()
	end

	it("reads quest and item links, with the title between the brackets", function()
		assert.are.same({ "quest", 1046, "Asalto a la isla de Fenris" }, { ChatLinks.Parse("quest:1046:24", QUEST) })
		assert.are.same({ "quest", 1046, "Assault on Fenris Isle" },
			{ ChatLinks.Parse("quest:1046:24", "|Hquest:1046:24|h[[24+] Assault on Fenris Isle]|h") })
		assert.are.same({ "quest", 450, "Una fórmula mortal" }, { ChatLinks.Parse("questie:450:Player-6937-0B9BBB4C",
			"|cff40c040|Hquestie:450:Player-6937-0B9BBB4C|h[[15+] Una fórmula mortal (Completo)]|h|r") }) -- Questie's
		assert.are.same({ "quest", 5, "10 Pelts" }, { ChatLinks.Parse("quest:5", "|Hquest:5|h[10 Pelts]|h") })
		assert.are.same({ "item", 2589, "Paño de lino" }, { ChatLinks.Parse("item:2589::::::::24", ITEM) })
		assert.are.same({ "item", 2589 }, { ChatLinks.Parse("item:2589") })
		assert.are.same({ "place", 1411, nil, 0.576, 0.443 }, { ChatLinks.Parse("worldmap:1411:5760:4430:0") })
		assert.is_nil(ChatLinks.Parse("player:Daniel"))
		assert.is_nil(ChatLinks.Parse("mapscout:contribute"))
		assert.is_nil(ChatLinks.Parse(nil))
	end)

	it("is ours only with Alt alone", function()
		assert.is_true(ChatLinks.IsOurs(true, false, false))
		assert.is_false(ChatLinks.IsOurs(false, false, false))
		assert.is_false(ChatLinks.IsOurs(true, true, false)) -- the game's: paste
		assert.is_false(ChatLinks.IsOurs(true, false, true)) -- the game's: dressing room
	end)

	it("opens the map and the quest window for a quest, with the result that has it", function()
		click("quest:1046:24", QUEST)
		assert.are.equal(1, opened)
		assert.are.equal("Asalto a la isla de Fenris", window.info.title)
		assert.are.equal("quests:7", window.result.item.key)
		assert.are.equal("Asalto a la isla de Fenris", box.text) -- "Back" leads to its search
		assert.are.equal(1, searched)
	end)

	it("acts once on a click told both ways (callback and hook)", function()
		local hooked
		StubGlobals({ SetItemRef = function() end, hooksecurefunc = function(_, fn) hooked = fn end })
		LoadAddonFile("UI/ChatLinks.lua", ns)
		mapShown = true
		local at = clock
		StubGlobals({ GetTime = function() return at end })
		onRef(nil, "item:2589", ITEM)
		hooked("item:2589", ITEM)
		assert.are.equal(1, searched)
	end)

	it("does nothing without Alt, or with Shift or Ctrl too", function()
		keys.alt = false
		click("quest:1046:24", QUEST)
		keys.alt, keys.shift = true, true
		click("item:2589", ITEM)
		keys.shift, keys.ctrl = false, true
		click("item:2589", ITEM)
		assert.are.same({ 0, 0 }, { opened, searched })
		assert.is_nil(window)
	end)

	it("searches an item MapScout knows, and says so when it knows none", function()
		mapShown = true -- already open: not opened again
		click("item:2589::::::::24", ITEM)
		assert.are.equal(0, opened)
		assert.are.equal("@item Paño de lino", box.text)
		assert.are.equal(1, searched)
		-- a quest's window open: closed, so the item's results show
		click("quest:1046:24", QUEST)
		assert.is_not_nil(window)
		click("item:2589", ITEM)
		assert.is_nil(window)
		assert.are.equal("@item Paño de lino", box.text)
		searched = 1
		items = {}
		click("item:2589", ITEM)
		assert.are.same({ "no data on Paño de lino" }, printed)
		assert.are.equal(1, searched)
	end)

	it("opens the card of the result at a shared map pin, or nothing when none is there", function()
		mapShown = true
		-- a quest of the log: its area's point nearest to the player was shared, not its own point
		local quest = { key = "quests:7", entry = { id = 7, questID = 1046, name = "Asalto", mapID = 1411, x = 0.3,
			y = 0.3, spots = { { mapID = 1411, points = { 0.55, 0.40, 0.576, 0.443, 0.60, 0.46 } } } } }
		local bank = { key = "services:1", entry = { id = 1, name = "Banco", mapID = 1411, x = 0.5, y = 0.5 } }
		ns.Index.Items = function(id)
			return id == "quests" and { bank, quest } or {}
		end
		click("worldmap:1411:5761:4430", "|Hworldmap:1411:5761:4430|h[Ubicación en el mapa]|h")
		assert.is_true(window.quest)
		assert.are.equal("quests:7", window.result.item.key)
		assert.are.equal("Asalto", box.text)
		window = nil
		click("worldmap:1411:5001:5000", "|Hworldmap:1411:5001:5000|h[Ubicación en el mapa]|h")
		assert.are.equal("services:1", window.result.item.key)
		assert.is_nil(window.quest)
		window = nil
		click("worldmap:1411:1000:1000", "|Hworldmap:1411:1000:1000|h[Ubicación en el mapa]|h") -- nothing there
		assert.is_nil(window)
	end)

	it("asks to open the map in combat, and shows it when the player does", function()
		combat = true
		click("quest:1046:24", QUEST)
		assert.are.equal(0, opened)
		assert.are.same({ "open the map" }, printed)
		assert.is_nil(window)
		mapListener("shown")
		RunTimers()
		assert.is_not_nil(window)
		window = nil
		mapListener("shown") -- once only
		RunTimers()
		assert.is_nil(window)
	end)

	describe("shared results, [MapScout: name] (#561)", function()
		it("makes each bracket a link of ours, with the key its sender told", function()
			onAddon("CHAT_MSG_ADDON", "MapScout", "share\tcreatures:89\tInfernal", "GUILD", "Thrall-Forever")
			local line = ChatLinks.Linkify("mira [MapScout: Infernal]: Durotar", "Thrall-Forever")
			assert.are.equal("mira |cff71d5ff|Hmapscout:creatures%3A89:Infernal|h[MapScout: Infernal]|h|r: Durotar", line)
			assert.are.same({ "creatures:89", "Infernal" }, { ChatLinks.ParseShared("mapscout:creatures%3A89:Infernal") })
			-- another player's same name: no key told, the name alone
			local other = ChatLinks.Linkify("[MapScout: Infernal]", "Jaina")
			assert.are.same({ nil, "Infernal" }, { ChatLinks.ParseShared(other:match("|H(.-)|h")) })
			assert.are.equal("hola", ChatLinks.Linkify("hola", "Thrall")) -- untouched
			onAddon("CHAT_MSG_ADDON", "OtherAddon", "share\tx:1\tFoo", "GUILD", "Thrall") -- not ours
			assert.is_nil((ChatLinks.ParseShared(ChatLinks.Linkify("[MapScout: Foo]", "Thrall"):match("|H(.-)|h"))))
		end)

		it("a click opens the card of its result, with no Alt; without a key, searches its name", function()
			keys.alt = false
			mapShown = true
			ns.Index.Find = function(key) return key == "creatures:89" and { key = key, entry = { id = 89, name = "Infernal" } } or nil end
			click("mapscout:creatures%3A89:Infernal", "[MapScout: Infernal]")
			assert.are.equal(89, window.result.item.entry.id)
			assert.are.equal("Infernal", box.text)
			window = nil
			click("mapscout::Lobo", "[MapScout: Lobo]")
			assert.is_nil(window)
			assert.are.equal("Lobo", box.text)
		end)

		it("Shift-click puts the bracket text in the chat box", function()
			local inserted
			StubGlobals({ IsModifiedClick = function(what) return what == "CHATLINK" end,
				ChatEdit_InsertLink = function(text) inserted = text return true end })
			assert.is_true(ChatLinks.OnShared("mapscout::Lobo"))
			assert.are.equal("[MapScout: Lobo]", inserted)
		end)
	end)
end)
