-- UI/Suggestions.lua: the @ word suggestions under the search box
describe("UI/Suggestions.lua", function()
	local ns, box, searches

	before_each(function()
		ResetWoW()
		StubGlobals({ C_XMLUtil = { GetTemplateInfo = function() return { type = "EditBox" } end } })
		local map = CreateFrame("Frame", "WorldMapFrame")
		map.ScrollContainer = CreateFrame("Frame", nil, map)
		map.BorderFrame = CreateFrame("Frame", nil, map)
		map.BorderFrame.GetFrameStrata = function() return "HIGH" end
		function map:GetMapID()
			return 1455
		end
		function map:OnMapChanged() end
		StubGlobals({ WorldMapFrame = map })
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua",
			"Search/Query.lua", "Search/Suggest.lua", "Search/Index.lua", "Search/Engine.lua", "UI/Map.lua",
			"UI/SearchBar.lua", "UI/Suggestions.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		MapScoutAPI:RegisterProvider("services", {
			name = "Services",
			filter = "service",
			categories = {
				{ id = "bank", name = "Banks", filter = "bank" },
				{ id = "barber", name = "Barbers", filter = "barber" },
			},
		}):SetEntries({
			{ id = 1, name = "Ironforge Bank", category = "bank", mapID = 1455, x = 0.3, y = 0.6 },
		})
		box = ns.SearchBar.box
		box:SetFocus()
		ns.Preview = { Unpin = function() end }
		searches = {}
		ns.SearchBar.Listen(function(_, query)
			searches[#searches + 1] = query.raw
		end)
	end)

	local function type(text)
		box:SetText(text)
		box:Run("OnTextChanged", true)
	end

	local function shown()
		local list = {}
		if ns.Suggestions.IsShown() then
			for i, item in ipairs(ns.Suggestions.list) do
				list[i] = item.word
			end
		end
		return list
	end

	it("shows the @ words that fit what is typed", function()
		type("@")
		assert.are.same({ "service" }, shown())
		type("@ba")
		assert.are.same({ "bank", "barber" }, shown())
		type("bank")
		assert.are.same({}, shown())
	end)

	it("hides when the word is typed in full and nothing else starts with it", function()
		type("@bank")
		assert.are.same({}, shown())
	end)

	it("Tab completes the selected word and searches", function()
		type("@ba")
		box:Run("OnArrowPressed", "DOWN")
		box:Run("OnTabPressed")
		assert.are.equal("@barber ", box:GetText())
		assert.are.same({}, shown())
		assert.are.same({ "@barber " }, searches)
	end)

	it("a press on a suggestion completes it, even if the box loses the focus", function()
		type("@ba")
		ns.Suggestions.frame.IsMouseOver = function() return true end
		box:ClearFocus()
		box:Run("OnEditFocusLost") -- the press took the focus: the list stays
		ns.Suggestions.rows[2]:Run("OnMouseDown", "LeftButton")
		assert.are.equal("@barber ", box:GetText())
		assert.is_true(box:HasFocus())
		assert.are.same({ "@barber " }, searches)
	end)

	it("doesn't search while only an @ word is typed", function()
		local waiting
		ns.SearchBar.Listen(function(results, _, stats)
			waiting = stats.waiting and #results
		end)
		type("@ba")
		RunTimers()
		assert.are.equal(0, waiting) -- no results while the word is being chosen
		type("@ba ironforge")
		RunTimers()
		assert.is_nil(waiting)
	end)

	it("Enter completes the first word", function()
		type("@ba")
		box:Run("OnEnterPressed")
		assert.are.equal("@bank ", box:GetText())
	end)

	it("Esc closes the suggestions first and keeps the text", function()
		type("@ba")
		box:Run("OnEscapePressed")
		assert.are.same({}, shown())
		assert.are.equal("@ba", box:GetText())
		box:Run("OnEscapePressed")
		assert.are.equal("", box:GetText())
	end)

	it("doesn't suggest what is turned off", function()
		ns.Registry.SetCategoryEnabled("services", "barber", false)
		type("@ba")
		assert.are.same({ "bank" }, shown())
	end)

	it("closes when the box loses the focus", function()
		type("@")
		box:ClearFocus()
		box:Run("OnEditFocusLost")
		assert.are.same({}, shown())
	end)
end)
