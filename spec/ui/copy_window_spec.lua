-- UI/CopyWindow.lua: the groups a window shows (#645)
describe("UI/CopyWindow.lua", function()
	local ns

	before_each(function()
		ResetWoW()
		ns = LoadAddonFile("Core/Init.lua")
		LoadAddonFile("UI/CopyWindow.lua", ns)
	end)

	it("unfolds a group's first lines, then says how many more", function()
		ns.CopyWindow.SHOWN = 2
		assert.are.same({ "a", "b", "… and 2 more" }, ns.CopyWindow.GroupLines({ lines = { "a", "b", "c", "d" } }))
		assert.are.same({ "a" }, ns.CopyWindow.GroupLines({ lines = { "a" } }))
		assert.are.same({}, ns.CopyWindow.GroupLines({}))
	end)
end)
