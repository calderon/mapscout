-- UI/QuestWindow.lua: what the quest card's buttons act on (#456)
describe("UI/QuestWindow.lua", function()
	local ns

	before_each(function()
		ResetWoW()
		ns = LoadAddonFile("Core/Init.lua")
		LoadAddonFile("UI/QuestWindow.lua", ns)
		ns.Lookups = { Ask = function(name, id) -- a connector knows where Rane Yorick stands
			return name == "npcSpot" and id == 1950 and { 1421, 0.5346, 0.1343 } or nil
		end }
	end)

	local function result(fields)
		local entry = { id = 425, name = "Ivar el Hediondo", questID = 425 }
		for k, v in pairs(fields or {}) do
			entry[k] = v
		end
		return { item = { entry = entry, provider = "quests", key = "quests:425" } }
	end
	local INFO = { fromLog = true, enders = { { name = "Rane Yorick", kind = "npc", id = 1950 } } }

	it("acts where the result is, as its menu does: the objective of a quest still to do", function()
		local onMap = result({ mapID = 1421, x = 0.515, y = 0.139 })
		assert.are.equal(onMap, ns.QuestWindow.Target(INFO, onMap))
		local available = result({ mapID = 1421, x = 0.53, y = 0.13 })
		assert.are.equal(available, ns.QuestWindow.Target({ enders = INFO.enders }, available)) -- not in the log
	end)

	it("leads a quest of the log with no place to its turn-in", function()
		local target = ns.QuestWindow.Target(INFO, result())
		local entry = target.item.entry
		assert.are.same({ 1421, 0.5346, 0.1343 }, { entry.mapID, entry.x, entry.y })
		assert.are.equal("Ivar el Hediondo", entry.name)
	end)
	it("says a quest's state under its title, and what it requires (#771)", function()
		local QW = ns.QuestWindow
		assert.are.same({ "take", ns.L.QUEST_STATE_TAKE .. " · " .. ns.L.QUEST_WINDOW_REQUIRED:format(18) },
			{ QW.State({ objectives = {}, requiredLevel = 18 }, false, "difficult") })
		assert.are.equal("hard", (QW.State({ objectives = {} }, false, "impossible")))
		assert.are.same({ "progress", ns.L.QUEST_STATE_PROGRESS },
			{ QW.State({ fromLog = true, objectives = { { done = true }, { done = false } } }, false) })
		assert.are.same({ "ready", ns.L.QUEST_STATE_READY },
			{ QW.State({ fromLog = true, objectives = { { done = true } } }, false) })
		assert.are.equal("done", (QW.State({ objectives = {} }, true)))
		assert.are.equal(ns.L.QUEST_STATE_TAKE .. " · " .. ns.L.QUEST_WINDOW_ELITE,
			select(2, QW.State({ objectives = {}, elite = true }, false)))
	end)

	it("puts an objective's name on the left and its count on the right (#771)", function()
		local QW = ns.QuestWindow
		assert.are.same({ "Piel de crocolisco joven", "3/6", false },
			{ QW.ObjectiveParts({ text = "Piel de crocolisco joven: 3/6" }) }) -- the log's
		assert.are.same({ "Piel de crocolisco joven", "6/6", true },
			{ QW.ObjectiveParts({ text = "Piel de crocolisco joven: 6/6", done = true }) })
		assert.are.same({ "Piel de crocolisco joven", "6", false },
			{ QW.ObjectiveParts({ text = "Piel de crocolisco joven", amount = 6 }) }) -- ours: how many
		assert.are.same({ "Habla con Brann", nil, false }, { QW.ObjectiveParts({ text = "Habla con Brann" }) })
	end)

	it("opens the card of who gives or takes a quest: its result, else one of its own where it stands (#771)", function()
		ns.Index = { Find = function(key) return key == "services:vendor:7" and { key = key } or nil end }
		assert.are.equal("services:vendor:7", ns.QuestWindow.PersonResult(7, "Vendedor").item.key)
		local own = ns.QuestWindow.PersonResult(1950, "Rane Yorick").item
		assert.are.same({ "creatures", 1950, "Rane Yorick", 1421 }, { own.provider, own.entry.id, own.entry.name,
			own.entry.mapID })
		ns.Index = nil
	end)

	it("counts a chain's steps done, a step done when one of its quests is (#771)", function()
		assert.are.same({ 1, 3 }, { ns.QuestWindow.ChainDone({ { { state = "done" } }, { { state = "log" }, { state = "todo" } },
			{ {} } }) })
	end)

	it("scrolls the text first and then the page going down, the page first going up", function()
		local function frame(range)
			return { y = 0, range = range,
				GetVerticalScroll = function(self) return self.y end,
				GetVerticalScrollRange = function(self) return self.range end,
				SetVerticalScroll = function(self, y) self.y = y end }
		end
		local text, page = frame(40), frame(100)
		local wheel = ns.QuestWindow.Wheel
		wheel(text, page, -1)
		assert.are.same({ 30, 0 }, { text.y, page.y })
		wheel(text, page, -1)
		assert.are.same({ 40, 0 }, { text.y, page.y }) -- the text's end
		wheel(text, page, -1)
		assert.are.same({ 40, 30 }, { text.y, page.y }) -- then the page
		wheel(text, page, 1)
		assert.are.same({ 40, 0 }, { text.y, page.y }) -- up: the page first
		wheel(text, page, 1)
		assert.are.same({ 10, 0 }, { text.y, page.y }) -- then the text
	end)
end)
