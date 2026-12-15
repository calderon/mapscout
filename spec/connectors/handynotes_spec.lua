-- MapScout_HandyNotes/HandyNotes.lua: HandyNotes' pins in the search (#84)
describe("MapScout_HandyNotes/HandyNotes.lua", function()
	local ns, cns, handy, tooltip, hooked
	local MAPS = dofile("spec/fixtures/maps.lua")

	local function coord(x, y) -- HandyNotes' XXXXYYYY
		return math.floor(x * 10000 + 0.5) * 10000 + math.floor(y * 10000 + 0.5)
	end

	-- A plugin: its pins per map, and what its tooltip says of each
	local function plugin(pins, texts)
		local handler = {}
		function handler:GetNodes2(mapID)
			local list = pins[mapID] or {}
			local i = 0
			return function()
				i = i + 1
				local pin = list[i]
				if pin then
					return pin[1], pin[2], pin[3]
				end
			end, nil, nil
		end
		function handler.OnEnter(owner, _, at)
			tooltip:SetOwner(owner)
			for _, line in ipairs(texts[at] or {}) do
				tooltip:AddLine(line)
			end
		end
		function handler.OnLeave()
			tooltip:Hide()
		end
		return handler
	end

	local BANK, ENTRANCE, NOTE = coord(0.30, 0.60), coord(0.42, 0.85), coord(0.55, 0.20)
	local INN, WAY = coord(0.302, 0.601), coord(0.10, 0.50) -- by our bank, named another way; a way out
	local TOWN = coord(0.70, 0.70) -- a town's summary: its services, listed

	local function load(profile)
		ResetWoW()
		tooltip = { lines = {} }
		function tooltip.SetOwner(self) self.lines = {} end
		function tooltip.AddLine(self, text) self.lines[#self.lines + 1] = text end
		function tooltip.NumLines(self) return #self.lines end
		function tooltip.Hide(self) self.lines = {} end
		local function left(i)
			return { GetText = function() return tooltip.lines[i] end }
		end
		for i = 3, 8 do
			StubGlobals({ ["GameTooltipTextLeft" .. i] = left(i) })
		end
		handy = {
			plugins = {
				MapNotes_ForeverSolo = plugin({ [1426] = { { BANK, nil, "Interface\\bank" }, { ENTRANCE, nil, { icon = 136 } },
					{ INN }, { WAY }, { TOWN } } },
					{ [BANK] = { "|cffffffffBanco de Kharanos|r", "Banquero" }, [ENTRANCE] = { "|T1:0|t Gnomeregan - Horda" },
						[INN] = { "Tabernero - Horda" }, [WAY] = { "Camino", "=> Los Baldíos" },
						[TOWN] = { "Tabernero", " Maestro de establos - Neutral", " Reparación", " Buzón - Neutral" } }),
				HandyNotes = plugin({ [1455] = { { NOTE } } }, { [NOTE] = { "Mi escondite" } }),
				Off = plugin({ [1426] = { { NOTE } } }, { [NOTE] = { "Nunca" } }),
			},
			db = { profile = profile or { enabled = true, enabledPlugins = { Off = false } } },
		}
		function handy.UpdatePluginMap() end
		StubGlobals({
			HandyNotes = handy,
			GameTooltip = tooltip,
			GameTooltipTextLeft1 = left(1),
			GameTooltipTextLeft2 = left(2),
			hooksecurefunc = function(target, method, fn)
				if target == handy and method == "UpdatePluginMap" then
					hooked = fn
				end
			end,
			C_Map = {
				GetMapInfo = function(id) return MAPS[id] end,
				GetMapChildrenInfo = function(id)
					return id == 947 and { { mapID = 1415, mapType = 2 }, { mapID = 1426, mapType = 3 },
						{ mapID = 1455, mapType = 3 } } or {}
				end,
			},
			GetLocale = function() return "esES" end,
			FACTION_HORDE = "Horda",
			FACTION_ALLIANCE = "Alianza",
			WOW_PROJECT_ID = 18,
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
		})
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "Core/Packs.lua", "API/MapScoutAPI.lua",
			"API/Registry.lua", "API/Lookups.lua", "API/Callbacks.lua", "API/Utilities.lua", "API/Helpers.lua",
			"API/Extras.lua", "API/Settings.lua", "Search/Query.lua", "Search/Index.lua", "Search/Engine.lua" }) do
			LoadAddonFile(file, ns)
		end
		-- one of MapScout's own: the bank of Kharanos, a few yards from the pin
		local ours
		ours = MapScoutAPI:RegisterProvider("ours", { name = "Ours", OnEnable = function()
			ours:SetEntries({ { id = 1, name = "Banco de Kharanos", mapID = 1426, x = 0.3001, y = 0.6002 } })
		end })
		cns = LoadConnector("MapScout_HandyNotes", { "HandyNotes.lua" })
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		for _ = 1, 40 do
			if PendingTimers() == 0 then break end
			RunTimers()
		end
	end

	local function entries()
		for _ = 1, 40 do
			if PendingTimers() == 0 then break end
			RunTimers()
		end
		local list = {}
		for _, e in ipairs(ns.Registry.Get("handynotes").entries or {}) do
			list[#list + 1] = e
		end
		table.sort(list, function(a, b) return a.name < b.name end)
		return list
	end

	it("finds each pin of the plugins turned on by the first line of its tooltip, the second as subtitle", function()
		load()
		ns.Yards = function(mapA, xa, ya, mapB, xb, yb) -- one map, roughly: 1 unit = 1000 yards
			return mapA == mapB and math.sqrt((xa - xb) ^ 2 + (ya - yb) ^ 2) * 1000 or nil
		end
		hooked() -- HandyNotes refreshed: built again with the yards above
		local list = entries()
		local names = {}
		for i, e in ipairs(list) do
			names[i] = e.name .. "|" .. tostring(e.subtitle) .. "|" .. e.category .. "|" .. e.mapID
		end
		assert.are.same({ "Gnomeregan|nil|mapnotes_foreversolo|1426", "Mi escondite|nil|handynotes|1455" }, names)
		assert.are.same({ 0.42, 0.85, 136, "handynotes" }, { list[1].x, list[1].y, list[1].icon, list[1].origin })
		assert.are.same({}, tooltip.lines) -- closed again
	end)

	it("keeps a pin MapScout doesn't find there yet", function()
		load()
		ns.Yards = function() return 500 end -- far from ours
		hooked()
		local names = {}
		for i, e in ipairs(entries()) do
			names[i] = e.name
		end
		assert.are.same({ "Banco de Kharanos", "Gnomeregan", "Mi escondite", "Tabernero" }, names) -- no way out
		assert.are.equal("Banquero", entries()[1].subtitle)
	end)

	it("cuts the faction a plugin adds to a name, and tells a way out", function()
		load()
		assert.are.equal("Tabernero", cns.HN.WithoutFaction("Tabernero - Horda"))
		assert.are.equal("Orgrimmar", cns.HN.WithoutFaction("Orgrimmar - Alianza"))
		assert.are.equal("Horda - Norte", cns.HN.WithoutFaction("Horda - Norte"))
		assert.are.equal("zepelín - Grom'gol, Vega de Tuercespina",
			cns.HN.WithoutFaction("zepelín - Grom'gol, Vega de Tuercespina - Horda"))
		assert.are.equal("Barco (Trinquete)", cns.HN.WithoutFaction("Barco - Horda (Trinquete)"))
		assert.are.equal("Puesto - Hordamar", cns.HN.WithoutFaction("Puesto - Hordamar"))
		assert.is_true(cns.HN.IsWayOut("=> Los Baldíos"))
		assert.is_false(cns.HN.IsWayOut("Banquero"))
	end)

	it("counts only places of ours as the same place, and a dock farther", function()
		load()
		ns.Yards = function(mapA, xa, ya, mapB, xb, yb)
			return mapA == mapB and math.sqrt((xa - xb) ^ 2 + (ya - yb) ^ 2) * 1000 or nil
		end
		-- registered after login: turned on at once, their results given after
		local wolves = MapScoutAPI:RegisterProvider("wolves", { name = "Wolves" })
		wolves:SetEntries({ { id = 1, name = "Lobo", mapID = 1426, x = 0.6, y = 0.6, areas = { "x" } } })
		local dock = MapScoutAPI:RegisterProvider("transport", { name = "Transport" })
		dock:SetEntries({ { id = 1, name = "Zepelín", mapID = 1426, x = 0.8, y = 0.8 } })
		for _ = 1, 40 do
			if PendingTimers() == 0 then break end
			RunTimers()
		end
		assert.is_false(ns.ResultNear(1426, 0.6005, 0.6, 15, "handynotes")) -- a creature's area: not a place
		assert.is_true(ns.ResultNear(1426, 0.8, 0.84, 60, "handynotes", "transport")) -- 40 yards: the same tower
		assert.is_false(ns.ResultNear(1426, 0.8, 0.84, 15, "handynotes"))
	end)

	it("reads nothing with HandyNotes turned off", function()
		load({ enabled = false })
		assert.are.same({}, entries())
	end)

	it("has a category per plugin, named for the player", function()
		load()
		local ids = {}
		for _, category in ipairs(ns.Registry.Get("handynotes").spec.categories or {}) do
			ids[#ids + 1] = category.id .. "=" .. category.name
		end
		table.sort(ids)
		assert.are.same({ "handynotes=Mis notas", "mapnotes_foreversolo=MapNotes ForeverSolo" }, ids)
		assert.are.equal("mapnotes_foreversolo", (cns.HN.Category("MapNotes_ForeverSolo")))
	end)
end)
