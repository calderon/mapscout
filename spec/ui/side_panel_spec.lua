-- UI/SidePanel.lua: the side panel beside the world map, with the search (#410)
describe("UI/SidePanel.lua", function()
	local ns, map, SidePanel, calls

	local function fakeWorldMap()
		local m = CreateFrame("Frame", "WorldMapFrame")
		m.shown = false
		m.ScrollContainer = CreateFrame("Frame", nil, m)
		m.BorderFrame = CreateFrame("Frame", nil, m)
		m.BorderFrame.GetFrameStrata = function() return "HIGH" end
		function m:GetMapID()
			return 1455
		end
		function m:OnMapChanged() end
		return m
	end

	-- The quest panel beside the map (unfolded) or under it (folded)
	local function questPanel(unfolded)
		local quests = CreateFrame("Frame", "QuestMapFrame")
		quests.DetailsFrame = CreateFrame("Frame", nil, quests)
		quests.ContentsAnchor = CreateFrame("Frame", nil, quests)
		function quests:IsVisible() return true end
		function quests:GetRight() return 1282 end
		function quests.DetailsFrame:GetLeft() return unfolded and 952 or 600 end
		function map.ScrollContainer:GetRight() return 950 end
		StubGlobals({ QuestMapFrame = quests })
		return quests
	end

	local function openMap()
		map.shown = true
		map:Run("OnShow")
		RunTimers()
	end

	before_each(function()
		ResetWoW()
		StubGlobals({ C_XMLUtil = { GetTemplateInfo = function() return { type = "EditBox" } end } })
		map = fakeWorldMap()
		StubGlobals({ WorldMapFrame = map, UIParent = CreateFrame("Frame", "UIParent") })
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua",
			"Search/Query.lua", "Search/Suggest.lua", "Search/Index.lua", "Search/Engine.lua", "UI/Map.lua",
			"UI/SearchBar.lua", "UI/StartPage.lua", "UI/SidePanel.lua" }) do
			LoadAddonFile(file, ns)
		end
		calls = {}
		ns.Results = {
			lines = {},
			CanWatchClicks = function() return false end,
			Suspend = function() calls[#calls + 1] = "suspend" end,
			Resume = function() calls[#calls + 1] = "resume" end,
			Relayout = function() end,
		}
		ns.Preview = { Unpin = function() end }
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		SidePanel = ns.SidePanel
	end)

	describe("decisions", function()
		it("puts the search in the title strip when maximized, else in the panel", function()
			assert.are.equal("maximized", SidePanel.ModeFor(true, true))
			assert.are.equal("maximized", SidePanel.ModeFor(true, false))
			assert.are.equal("tab", SidePanel.ModeFor(false, true))
			assert.are.equal("beside", SidePanel.ModeFor(false, false))
		end)

		it("shows the panel always beside the map, with the tab while chosen, maximized only for details", function()
			assert.is_true(SidePanel.ShownFor("beside", false, false))
			assert.is_false(SidePanel.ShownFor("tab", false, false))
			assert.is_true(SidePanel.ShownFor("tab", true, false))
			assert.is_false(SidePanel.ShownFor("maximized", false, false))
			assert.is_true(SidePanel.ShownFor("maximized", false, true))
		end)

		it("puts the tab first, above the highest side tab beside the quest panel", function()
			local function tab(name, top, extra)
				local each = { frame = name, left = 1287, right = 1330, top = top, bottom = top - 55 }
				for k, v in pairs(extra or {}) do
					each[k] = v
				end
				return each
			end
			local frames = {
				tab("quests", 878), tab("search", 820), tab("places", 762),
				tab("far", 600, { left = 1500, right = 1543 }), -- not beside the quest panel
				tab("window", 500, { right = 1600 }), -- a window, not a tab
				tab("follower", 900, { follows = true }), -- hangs from ours
			}
			assert.are.equal("quests", SidePanel.HighestTab(frames, 1282).frame)
			assert.is_nil(SidePanel.HighestTab({ frames[4], frames[5], frames[6] }, 1282))
			-- a little into the quest panel, as EasyFind 5.15's (#614); not a button well inside it
			assert.are.equal("inset", SidePanel.HighestTab({ tab("inset", 878, { left = 1273, right = 1328 }) }, 1282).frame)
			assert.is_nil(SidePanel.HighestTab({ tab("inside", 878, { left = 1256, right = 1286 }) }, 1282))
		end)
	end)

	describe("quest panel folded or not there", function()
		it("is always shown beside the map, with the search box on top and a note below", function()
			openMap()
			assert.is_true(SidePanel.Frame():IsShown())
			assert.are.equal("panel", ns.SearchBar.placement)
			assert.are.equal(SidePanel.Top(), ns.SearchBar.box.points[1][2])
			assert.is_true(SidePanel.Frame().Note:IsShown())
		end)

		it("gives the body to a result's details and back to the list as it was", function()
			openMap()
			local body = SidePanel.ShowDetails()
			assert.are.equal(SidePanel.Body(), body)
			assert.is_true(SidePanel.IsShowingDetails())
			assert.is_false(SidePanel.Frame().Note:IsShown())
			SidePanel.DetailsClosed()
			assert.is_false(SidePanel.IsShowingDetails())
			assert.are.same({ "suspend", "resume" }, calls)
			assert.is_true(SidePanel.Frame().Note:IsShown())
		end)

		it("forgets the details when the map closes", function()
			openMap()
			SidePanel.ShowDetails()
			map.shown = false
			map:Run("OnHide")
			assert.is_false(SidePanel.IsShowingDetails())
			assert.is_false(SidePanel.Frame():IsShown())
		end)
	end)

	describe("quest panel unfolded", function()
		it("opens on its tab, without the cursor in the box, unless the player wants the quest log first (#484)", function()
			questPanel(true)
			openMap()
			assert.is_true(SidePanel.IsSelected())
			assert.is_true(SidePanel.Frame():IsShown())
			assert.is_false(ns.SearchBar.box:HasFocus() == true) -- M still closes the map
		end)

		it("shows a tab; the panel and the box only while it is chosen", function()
			ns.db.options.openOnSearch = false -- the quest log first
			questPanel(true)
			openMap()
			assert.is_true(SidePanel.Tab():IsShown())
			assert.is_false(SidePanel.Frame():IsShown())
			assert.are.equal("hidden", ns.SearchBar.placement)
			assert.is_false(ns.SearchBar.box:IsShown())
			SidePanel.Select(true)
			assert.is_true(SidePanel.Frame():IsShown())
			assert.are.equal("panel", ns.SearchBar.placement)
			assert.is_true(ns.SearchBar.box:IsShown())
			assert.are.equal(map, SidePanel.Frame().points[1][2]) -- over the quest panel, as tall as the map
		end)

		it("stays chosen when its tab is clicked again, as the game's tabs (#564)", function()
			ns.db.options.openOnSearch = false -- the quest log first
			questPanel(true)
			openMap()
			SidePanel.Tab():Run("OnClick")
			assert.is_true(SidePanel.IsSelected())
			SidePanel.Tab():Run("OnClick") -- again
			assert.is_true(SidePanel.IsSelected())
			assert.is_true(SidePanel.Frame():IsShown())
		end)

		it("Esc in an empty box only leaves the box: the tab stays chosen (#572)", function()
			questPanel(true)
			openMap()
			SidePanel.Select(true)
			assert.is_true(ns.SearchBar.box:HasFocus())
			ns.SearchBar.box:Run("OnEscapePressed")
			assert.is_false(ns.SearchBar.box:HasFocus() == true) -- the next Esc is the game's: it closes the map
			assert.is_true(SidePanel.IsSelected())
			assert.is_true(SidePanel.Frame():IsShown())
		end)

		it("opens a result's details over the quest panel, choosing the tab", function()
			questPanel(true)
			openMap()
			SidePanel.ShowDetails()
			assert.is_true(SidePanel.IsSelected())
			assert.is_true(SidePanel.Frame():IsShown())
		end)

		it("hangs the tab where the first side tab goes when there is none", function()
			local quests = questPanel(true)
			openMap()
			assert.are.same({ "TOPLEFT", quests, "TOPRIGHT", 5, -28 }, SidePanel.Tab().points[1])
		end)
	end)

	describe("maximized map", function()
		it("keeps the search in the title strip and shows the panel only for details", function()
			function map:IsMaximized() return true end
			openMap()
			assert.is_false(SidePanel.Frame():IsShown())
			assert.are_not.equal("panel", ns.SearchBar.placement)
			SidePanel.ShowDetails()
			assert.is_true(SidePanel.Frame():IsShown())
			assert.is_false(SidePanel.Top():IsShown())
		end)
	end)
end)
