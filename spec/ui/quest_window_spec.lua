-- UI/QuestWindow.lua: what the quest card's buttons act on (#456)
describe("UI/QuestWindow.lua", function()
	local ns

	before_each(function()
		ResetWoW()
		ns = LoadAddonFile("Core/Init.lua")
		LoadAddonFile("UI/QuestWindow.lua", ns)
		ns.QuestieAdapter = {
			db = { Npc = { spawns = function(id) return id == 1950 and { [130] = { { 53.46, 13.43 } } } or nil end } },
			FirstSpawn = function(spawns)
				local point = spawns and spawns[130] and spawns[130][1]
				if point then
					return 1421, point[1] / 100, point[2] / 100
				end
			end,
		}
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
end)
