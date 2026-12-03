-- Core/Errors.lua: the last MapScout errors of the session
describe("Core/Errors.lua", function()
	local ns, frame, installed, shown

	local OURS = '[string "@Interface/AddOns/MapScout/UI/Results.lua"]:12: attempt to index a nil value'
	local STACK = table.concat({
		"[string \"@Interface/AddOns/MapScout/UI/Results.lua\"]:12: in function <...>",
		"[string \"@Interface/AddOns/OtherAddon/Other.lua\"]:5: in function <...>",
		"[C]: in function 'xpcall'",
	}, "\n")

	before_each(function()
		ResetWoW()
		installed, shown = nil, {}
		StubGlobals({
			geterrorhandler = function()
				return function(err) shown[#shown + 1] = err end -- the game's: shows it, or not
			end,
			seterrorhandler = function(fn) installed = fn end,
			debugstack = function() return STACK end,
		})
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[1]
		LoadAddonFile("Core/Errors.lua", ns)
	end)

	it("shortens the paths of the files", function()
		assert.are.equal("MapScout/UI/Results.lua:12: attempt to index a nil value", ns.Errors.Clean(OURS))
		assert.are.equal("MapScout/Core/DB.lua:3: x", ns.Errors.Clean("Interface\\AddOns\\MapScout\\Core\\DB.lua:3: x"))
	end)

	it("puts its handler in front of the game's, which still gets every error", function()
		assert.is_function(installed)
		installed(OURS)
		StubGlobals({ debugstack = function() return "[C]: in function 'xpcall'" end })
		installed("Interface/AddOns/OtherAddon/Other.lua:1: not ours")
		assert.are.same({ OURS, "Interface/AddOns/OtherAddon/Other.lua:1: not ours" }, shown)
		local list = ns.Errors.List()
		assert.are.equal(1, #list)
		assert.are.equal("MapScout/UI/Results.lua:12: attempt to index a nil value", list[1].message)
		assert.are.same({ "MapScout/UI/Results.lua:12: in function <...>", "OtherAddon/Other.lua:5: in function <...>" },
			list[1].stack)
	end)

	it("keeps another addon's error when MapScout is in its stack", function()
		assert.is_true(ns.Errors.Add("Interface/AddOns/QuestieDB/DB.lua:9: boom", STACK))
		assert.is_false(ns.Errors.Add("Interface/AddOns/QuestieDB/DB.lua:9: boom", "[C]: ?"))
	end)

	it("counts the same error again and keeps at most MAX, the newest", function()
		ns.Errors.Add(OURS)
		for i = 1, ns.Errors.MAX do
			ns.Errors.Add("Interface/AddOns/MapScout/Core/X.lua:" .. i .. ": e")
		end
		ns.Errors.Add(OURS) -- dropped as the oldest: it comes back as new
		ns.Errors.Add("Interface/AddOns/MapScout/Core/X.lua:10: e")
		local list = ns.Errors.List()
		assert.are.equal(ns.Errors.MAX, #list)
		assert.are.equal(1, list[ns.Errors.MAX - 1].count)
		assert.are.equal("MapScout/Core/X.lua:10: e", list[ns.Errors.MAX].message)
		assert.are.equal(2, list[ns.Errors.MAX].count)
	end)

	it("cuts very long messages", function()
		ns.Errors.Add("Interface/AddOns/MapScout/A.lua:1: " .. string.rep("x", 1000))
		assert.are.equal(ns.Errors.MAX_LENGTH + 3, #ns.Errors.List()[1].message)
	end)

	it("keeps the actions the game blocked to MapScout, not to others", function()
		frame:Fire("ADDON_ACTION_BLOCKED", "MapScout", "SetPassThroughButtons()")
		frame:Fire("ADDON_ACTION_FORBIDDEN", "Other", "CastSpellByName()")
		local list = ns.Errors.List()
		assert.are.equal(1, #list)
		assert.are.equal("ADDON_ACTION_BLOCKED: SetPassThroughButtons()", list[1].message)
	end)

	it("reads this session's MapScout errors from BugGrabber, without repeating its own", function()
		ns.Errors.Add(OURS)
		StubGlobals({
			BugGrabber = {
				GetSessionId = function() return 7 end,
				GetDB = function()
					return {
						{ message = "Interface/AddOns/MapScout/Old.lua:1: old", session = 6, counter = 1 },
						{ message = OURS, session = 7, counter = 4 },
						{ message = "Interface/AddOns/MapScout/Search/Engine.lua:2: new", stack = "", session = 7, counter = 3 },
						{ message = "Interface/AddOns/Other/O.lua:1: not ours", stack = "", session = 7, counter = 1 },
					}
				end,
			},
		})
		local found = ns.Errors.FromBugGrabber()
		assert.are.equal(1, #found)
		assert.are.equal("MapScout/Search/Engine.lua:2: new", found[1].message)
		assert.are.equal(3, found[1].count)
	end)

	it("reads nothing without BugGrabber", function()
		assert.are.same({}, ns.Errors.FromBugGrabber())
	end)
end)
