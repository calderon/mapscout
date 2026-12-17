-- UI/QuestOpen.lua: a map opened on a quest's details (#550)
describe("UI/QuestOpen.lua", function()
	local ns, QO, hooked, now, selectedTab, opened, box, mapOpen

	before_each(function()
		ResetWoW()
		now, selectedTab, opened, mapOpen = 100, nil, nil, false
		box = { SetText = function(self, t) self.text = t end, SetCursorPosition = function() end }
		StubGlobals({
			GetTime = function() return now end,
			C_QuestLog = { SetSelectedQuest = function() end },
			hooksecurefunc = function(target, method, fn)
				if target == _G.C_QuestLog and method == "SetSelectedQuest" then
					hooked = fn
				end
			end,
		})
		ns = NewNamespace()
		ns.db = { options = {} }
		ns.SidePanel = { Select = function(on) selectedTab = on end }
		ns.Map = { IsShown = function() return mapOpen end }
		ns.QuestDetails = { InLog = function() return true end }
		ns.QuestInfo = { FromLog = function(id) return { questID = id, title = "Chol'aruk el Devorador" } end }
		ns.QuestWindow = { Open = function(info, result, opts) opened = { info = info, result = result, opts = opts } end }
		ns.SearchBar = { box = box, Search = function() end }
		LoadAddonFile("UI/QuestOpen.lua", ns)
		QO = ns.QuestOpen
	end)

	it("hooks the game's selection, and leaves MapScout's own out", function()
		assert.are.equal(QO.Selected, hooked)
		hooked(850)
		assert.are.equal(850, QO.Recent())
		QO.Forget()
		ns.ownSelection = true
		hooked(851)
		ns.ownSelection = nil
		assert.is_nil(QO.Recent())
		hooked(0) -- nothing selected
		assert.is_nil(QO.Recent())
	end)

	it("counts a selection only just before the map opens", function()
		hooked(850)
		now = now + QO.RECENT + 0.1
		assert.is_nil(QO.Recent())
	end)

	it("leaves the game's quest log in front by default", function()
		hooked(850)
		assert.are.equal("log", QO.MapShown())
		assert.is_false(selectedTab)
		assert.is_nil(opened)
		assert.is_nil(QO.Recent()) -- once
	end)

	it("shows MapScout's window for the quest with the option on, its title in the box", function()
		ns.db.options.questDetailsInMapScout = true
		hooked(850)
		assert.are.equal("mapscout", QO.MapShown())
		assert.are.equal(850, opened.info.questID)
		assert.are.equal(850, opened.result.item.entry.questID)
		assert.is_true(opened.opts.fromLog) -- its "Back" leads to the quest log (#601)
		assert.are.equal("Chol'aruk el Devorador", box.text)
		assert.is_nil(selectedTab)
	end)

	it("with the map open, shows another quest chosen in a tracker at once, not the same one again", function()
		ns.db.options.questDetailsInMapScout = true
		mapOpen = true
		hooked(850)
		RunTimers()
		assert.are.equal(850, opened.info.questID)
		opened = nil
		hooked(850) -- the game selecting it again
		RunTimers()
		assert.is_nil(opened)
		hooked(851)
		RunTimers()
		assert.are.equal(851, opened.info.questID)
		opened = nil
		QO.Reset() -- back in the quest log's list (#601)
		hooked(851) -- the same quest clicked again: ours again
		RunTimers()
		assert.are.equal(851, opened.info.questID)
	end)

	it("does nothing when the map opened without a quest (M, a chat link)", function()
		assert.is_nil(QO.MapShown())
		assert.is_nil(selectedTab)
		assert.is_nil(opened)
	end)
end)
