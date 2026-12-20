-- UI/Share.lua: "Share with" in a result's menu
describe("UI/Share.lua", function()
	local ns, pin, sent, group
	local MAPS = dofile("spec/fixtures/maps.lua")

	before_each(function()
		ResetWoW()
		pin, sent = nil, {}
		group = { party = false, raid = false, guild = false, pvp = false, target = nil }
		StubGlobals({
			C_Map = {
				GetMapInfo = function(id) return MAPS[id] end,
				-- the museum (9001) doesn't allow pins; its zone (Forjaz) does
				CanSetUserWaypointOnMap = function(id) return id ~= 9001 end,
				SetUserWaypoint = function(point) pin = point end,
				HasUserWaypoint = function() return pin ~= nil end,
				GetUserWaypoint = function() return pin end,
				ClearUserWaypoint = function() pin = nil end,
				GetUserWaypointHyperlink = function()
					return pin and ("|Hworldmap:%d:%d:%d|h[Pin]|h"):format(pin.mapID, pin.x * 10000, pin.y * 10000)
				end,
				GetWorldPosFromMapPos = function(_, pos) return 0, { GetXY = function() return pos.x / 2, pos.y / 2 end } end,
				GetMapPosFromWorldPos = function(_, world) local x, y = world:GetXY(); return 0, { GetXY = function() return x, y end } end,
			},
			CreateVector2D = function(x, y) return { x = x, y = y } end,
			UiMapPoint = { CreateFromCoordinates = function(id, x, y) return { mapID = id, x = x, y = y } end },
			SendChatMessage = function(text, channel, _, target)
				sent[#sent + 1] = { text = text, channel = channel, target = target }
			end,
			IsInGroup = function() return group.party or group.raid end,
			IsInRaid = function() return group.raid end,
			IsInGuild = function() return group.guild end,
			IsInInstance = function() return group.pvp, group.pvp and "pvp" or "none" end,
			UnitIsPlayer = function(unit) return unit == "target" and group.target ~= nil end,
			GetUnitName = function() return group.target end,
			Ambiguate = function(name) return (name:gsub("%-.*", "")) end,
		})
		ns = LoadAddonFile("Core/Init.lua")
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "API/MapScoutAPI.lua", "API/Callbacks.lua", "UI/Waypoint.lua",
			"UI/Menu.lua", "UI/Share.lua" }) do
			LoadAddonFile(file, ns)
		end
	end)

	local function result(fields)
		local entry = { name = "Banco de Forjaz", mapID = 1455, x = 0.3, y = 0.6 }
		for k, v in pairs(fields or {}) do
			entry[k] = v ~= false and v or nil
		end
		return { item = { entry = entry, provider = "p", key = "p:1" } }
	end

	local function menuTexts(r)
		local list = {}
		for i, each in ipairs(ns.Menu.For(r)) do
			list[i] = each.text
		end
		return list
	end

	local function channels(r)
		local list = {}
		for _, each in ipairs(ns.Menu.For(r)) do
			for i, child in ipairs(each.children or {}) do
				list[i] = child.text
			end
		end
		return list
	end

	it("is in the menu of a result with a place, with the channels the player can use", function()
		group.guild, group.party = true, true
		assert.same({ "Share with" }, menuTexts(result()))
		assert.same({ "Party", "Guild" }, channels(result()))
		assert.same({}, menuTexts(result({ mapID = false })))
	end)

	it("offers raid instead of party in a raid, the battleground in one, and a whisper to the target", function()
		group.raid, group.pvp, group.target = true, true, "Thrall-Forever"
		assert.same({ "Raid", "Battleground", "Whisper to Thrall" }, channels(result()))
	end)

	it("isn't shown when there's no channel to use", function()
		assert.same({}, menuTexts(result()))
	end)

	it("the text has the map pin link, the name and where it is", function()
		assert.are.equal("|Hworldmap:1455:3000:6000|h[Pin]|h [MapScout: Banco de Forjaz]", ns.Share.Text(result()))
	end)

	it("puts the player's own pin back, or none if there was none", function()
		ns.Share.Text(result())
		assert.is_nil(pin)
		local mine = { mapID = 1453, x = 0.1, y = 0.2 }
		pin = mine
		ns.Share.Text(result())
		assert.are.equal(mine, pin)
	end)

	it("a place on a map without pins uses the map above it for the link", function()
		local text = ns.Share.Text(result({ mapID = 9001, x = 0.5, y = 0.5, name = "Museo" }))
		assert.truthy(text:find("^|Hworldmap:1455:"))
		assert.truthy(text:find("[MapScout: Museo]", 1, true))
	end)

	it("without a link from the game, the text goes without it", function()
		local map = _G.C_Map
		map.GetUserWaypointHyperlink = nil
		assert.are.equal("[MapScout: Banco de Forjaz] (Forjaz 30.0, 60.0)", ns.Share.Text(result()))
	end)

	it("a result at many spots shares the one nearest to the player", function()
		ns.PlayerMapPosition = function() return 1455, 0.9, 0.9 end
		local r = result({ spots = { { mapID = 1455, points = { 0.1, 0.1, 0.8, 0.8 } } } })
		assert.truthy(ns.Share.Text(r):find("|Hworldmap:1455:8000:8000|h", 1, true)) -- its pin
	end)

	it("sends the text to the chosen channel and says so", function()
		group.guild, group.target = true, "Thrall-Forever"
		local items = ns.Menu.For(result())[1].children
		items[1].OnClick()
		items[2].OnClick()
		assert.are.equal(2, #sent)
		assert.same({ "GUILD", "WHISPER" }, { sent[1].channel, sent[2].channel })
		assert.are.equal("Thrall-Forever", sent[2].target)
		assert.are.equal("|Hworldmap:1455:3000:6000|h[Pin]|h [MapScout: Banco de Forjaz]", sent[1].text)
		assert.truthy(ChatLog[#ChatLog]:find("shared: Banco de Forjaz", 1, true))
	end)

	it("a creature that roams areas sends its name and zones, no pin, and other addons are told its place", function()
		group.guild = true
		local got = 0
		MapScoutAPI:RegisterCallback("Bridge", "RESULT_SHARED", function() got = got + 1 end)
		ns.ResultDetails = { Zones = function()
			return { { zone = "Durotar" }, { zone = "Los Baldíos" }, { zone = "Vallefresno" }, { zone = "Desolace" },
				{ zone = "Feralas" } }
		end }
		local infernal = result({ name = "Infernal", areas = { { mapID = 1411, points = {} } } })
		assert.are.equal("[MapScout: Infernal]: Durotar, Los Baldíos, Vallefresno and 2 more", ns.Share.Text(infernal))
		ns.Menu.For(infernal)[1].children[1].OnClick()
		assert.are.equal("[MapScout: Infernal]: Durotar, Los Baldíos, Vallefresno and 2 more", sent[1].text)
		assert.is_nil(pin) -- no map pin set for it
		assert.are.equal(1, got) -- other addons still told its place (#103: Bridge's stop)
	end)

	it("sends the game's own link of an item or a quest, for everyone (#561)", function()
		StubGlobals({ C_Item = { GetItemInfo = function(id)
			return "Paño de lino", id == 2589 and "|cnIQ1:|Hitem:2589::::::::|h[Paño de lino]|h|r" or nil
		end, RequestLoadItemDataByID = function() end } })
		local cloth = { item = { entry = { id = 2589, name = "Paño de lino" }, provider = "items", key = "items:2589" } }
		assert.are.equal("|cnIQ1:|Hitem:2589::::::::|h[Paño de lino]|h|r", ns.Share.Text(cloth))
		local later = { item = { entry = { id = 7, name = "Gema" }, provider = "items", key = "items:7" } }
		assert.are.equal("[MapScout: Gema]", ns.Share.Text(later)) -- its link not loaded yet
		local quest = result({ questID = 1046, name = "Asalto a la isla de Fenris" })
		assert.are.equal("|cffffff00|Hquest:1046:0|h[Asalto a la isla de Fenris]|h|r", ns.Share.Text(quest))
		assert.is_true(ns.Share.CanShare(cloth))
	end)

	it("tells MapScout users on the channel which result a [MapScout: name] is, before the line", function()
		group.guild = true
		local order, told = {}, {}
		StubGlobals({ C_ChatInfo = { SendAddonMessage = function(prefix, text, channel)
			order[#order + 1] = "addon"
			told = { prefix, text, channel }
		end }, UnitName = function() return "Thrall" end })
		local send = SendChatMessage
		StubGlobals({ SendChatMessage = function(...) order[#order + 1] = "chat" send(...) end })
		ns.ChatLinks = { Tell = function(player, name, key) told.own = player .. "/" .. name .. "/" .. key end }
		ns.Share.Send(result(), "GUILD")
		assert.are.same({ "addon", "chat" }, order)
		assert.are.same({ "MapScout", "share\tp:1\tBanco de Forjaz", "GUILD" }, { told[1], told[2], told[3] })
		assert.are.equal("Thrall/Banco de Forjaz/p:1", told.own) -- our own line is a link too
	end)

	it("tells other addons a quest's place too, though its line is the quest's link (#103)", function()
		local got = {}
		MapScoutAPI:RegisterCallback("Bridge", "RESULT_SHARED", function(_, _, place) got[#got + 1] = place end)
		local quest = result({ questID = 1046, name = "Asalto a la isla de Fenris", mapID = 1455, x = 0.4, y = 0.5 })
		ns.Share.Send(quest, "GUILD")
		assert.are.equal("|cffffff00|Hquest:1046:0|h[Asalto a la isla de Fenris]|h|r", sent[1].text)
		assert.same({ name = "Asalto a la isla de Fenris", mapID = 1455, x = 0.4, y = 0.5 }, got[1])
	end)

	it("tells other addons what was shared, where and to whom", function()
		local got = {}
		assert.is_true(MapScoutAPI:RegisterCallback("Bridge", "RESULT_SHARED", function(...)
			got[#got + 1] = { ... }
		end))
		ns.PlayerMapPosition = function() return 1455, 0.9, 0.9 end
		local r = result({ spots = { { mapID = 1455, points = { 0.1, 0.1, 0.8, 0.8 } } } })
		ns.Share.Send(r, "WHISPER", "Thrall-Forever")
		assert.are.equal(1, #got)
		local event, shared, place, channel, target = unpack(got[1])
		assert.are.equal("RESULT_SHARED", event)
		assert.are.equal("p:1", shared.key)
		assert.same({ name = "Banco de Forjaz", mapID = 1455, x = 0.8, y = 0.8 }, place)
		assert.are.equal("WHISPER", channel)
		assert.are.equal("Thrall-Forever", target)
	end)
end)
