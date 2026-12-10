-- UI/QuestDetails.lua: "Show details" in a quest's menu
describe("UI/QuestDetails.lua", function()
	local ns, opened, inLog

	before_each(function()
		ResetWoW()
		opened, inLog = nil, { [7] = 3 }
		StubGlobals({
			C_QuestLog = { GetLogIndexForQuestID = function(id) return inLog[id] end },
		})
		ns = LoadAddonFile("Core/Init.lua")
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "API/MapScoutAPI.lua", "API/Callbacks.lua",
			"Core/QuestInfo.lua", "UI/Menu.lua", "UI/QuestDetails.lua" }) do
			LoadAddonFile(file, ns)
		end
		ns.QuestWindow = { Open = function(info) opened = info end }
		ns.QuestInfo.Get = function(questID, name) return { questID = questID, title = name } end
	end)

	local function result(fields)
		local entry = { name = "Una misión disponible", questID = 8, mapID = 1429, x = 0.5, y = 0.5 }
		for k, v in pairs(fields or {}) do
			entry[k] = v ~= false and v or nil
		end
		return { item = { entry = entry, provider = "questiedb", key = "questiedb:8" } }
	end

	local function menuTexts(r)
		local list = {}
		for i, each in ipairs(ns.Menu.For(r)) do
			list[i] = each.text
		end
		return list
	end

	it("is in the menu of a quest not in the log", function()
		assert.same({ "Show details" }, menuTexts(result()))
		assert.same({}, menuTexts(result({ questID = 7 }))) -- in the log: #369
		assert.same({}, menuTexts(result({ questID = false })))
	end)

	it("opens the quest window with what is known", function()
		assert.is_true(ns.QuestDetails.Show(result()))
		assert.are.same({ questID = 8, title = "Una misión disponible" }, opened)
	end)
end)
