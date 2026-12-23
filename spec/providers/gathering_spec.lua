-- Providers/Gathering.lua: the skill each vein and herb needs (#670)
describe("Providers/Gathering.lua skills", function()
	local ns, frame, pack, professions
	local MAPS = dofile("spec/fixtures/maps.lua")

	before_each(function()
		ResetWoW()
		rawset(_G, "MapScoutDataForever", nil)
		professions = {}
		pack = {
			names = { [1618] = { enUS = "Peacebloom", esES = "Flor de paz" },
				[1731] = { enUS = "Copper Vein", esES = "Filón de cobre" } },
			maps = { [1426] = { herb = { [1618] = { 4500, 7000 } }, ore = { [1731] = { 1000, 1000 } } } },
			skills = { herb = { Peacebloom = 1, Briarthorn = 70 }, ore = { ["Copper Vein"] = 1 } },
		}
		StubGlobals({
			WOW_PROJECT_ID = 18,
			GetLocale = function() return "esES" end,
			-- prof1, prof2, archaeology, fishing, cooking: indexes into professions
			GetProfessions = function() return professions[1] and 1, professions[2] and 2 end,
			GetProfessionInfo = function(i)
				local p = professions[i]
				return p.name, nil, p.rank, 300, 0, 0, p.line
			end,
			C_Map = {
				GetMapInfo = function(id) return MAPS[id] end,
				GetMapChildrenInfo = function() return {} end,
			},
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
			C_AddOns = {
				LoadAddOn = function()
					rawset(_G, "MapScoutDataForever", { categories = { gathering = function() return pack end } })
					return true
				end,
				IsAddOnLoadOnDemand = function() return true end,
				GetAddOnMetadata = function() end,
			},
		})
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Locales/enUS.lua", "Locales/esES.lua", "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua",
			"Core/Packs.lua", "API/MapScoutAPI.lua", "API/Registry.lua", "Search/Query.lua", "Search/Index.lua",
			"Search/Engine.lua", "Providers/Gathering.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
	end)

	after_each(function()
		rawset(_G, "MapScoutDataForever", nil)
	end)

	local function entries()
		local byName = {}
		for _, entry in ipairs(ns.Registry.Get("gathering").entries) do
			byName[entry.name] = entry
		end
		return byName
	end

	it("gives each vein and herb the skill it needs, by its English name, ours and another source's", function()
		local list = entries()
		assert.are.equal(1, list["Flor de paz"].skill)
		assert.are.equal(1, list["Filón de cobre"].skill)
		ns.Gathering.SetExtra("gathermate2", { ns.Gathering.Entry("gm:herb:1426:405", "herb", 1426, "Brezospina",
			{ 0.2, 0.2 }, "Briarthorn") })
		assert.are.equal(70, entries()["Brezospina"].skill)
	end)

	it("says the skill, green when enough, grey when not yet, red without the profession", function()
		local herb = { category = "herb", skill = 70 }
		assert.are.equal("|cffff4040Herboristería 70|r", ns.Gathering.SkillText(herb))
		professions[1] = { name = "Herboristería", rank = 40, line = 182 }
		assert.are.equal("low", ns.Gathering.SkillState(herb))
		assert.are.equal("|cff9d9d9dHerboristería 70|r", ns.Gathering.SkillText(herb))
		professions[1].rank = 70
		assert.are.equal("|cff40d040Herboristería 70|r", ns.Gathering.SkillText(herb))
		assert.are.equal("|cff1e6e0eHerboristería 70|r", ns.Gathering.SkillText(herb, true)) -- the card's parchment
		assert.are.equal("none", ns.Gathering.SkillState({ category = "ore", skill = 1 }))
		assert.is_nil(ns.Gathering.SkillText({ category = "herb" })) -- no known skill
		assert.is_nil(ns.Gathering.SkillText({ category = "treasure", skill = 5 }))
	end)

	it("puts the nodes they can gather first, then not yet, then not their profession", function()
		professions[1] = { name = "Minería", rank = 100, line = 186 }
		local list = { { name = "herb", category = "herb", skill = 1 }, { name = "high", category = "ore", skill = 175 },
			{ name = "npc" }, { name = "copper", category = "ore", skill = 1 }, { name = "tin", category = "ore", skill = 65 } }
		local names = {}
		for i, entry in ipairs(ns.Gathering.GatherableFirst(list)) do
			names[i] = entry.name
		end
		assert.are.same({ "npc", "copper", "tin", "high", "herb" }, names)
		local plain = { { name = "a" }, { name = "b" } }
		assert.are.equal(plain, ns.Gathering.GatherableFirst(plain)) -- no nodes: the same list
	end)
end)
