-- Core/Versions.lua: telling the player a newer version is out (#791)
describe("Core/Versions.lua", function()
	local ns, sent, printed, combat, frame

	before_each(function()
		ResetWoW()
		sent, printed, combat = {}, {}, false
		StubGlobals({
			InCombatLockdown = function() return combat end,
			C_ChatInfo = {
				RegisterAddonMessagePrefix = function() end,
				SendAddonMessage = function(prefix, message, channel, target)
					table.insert(sent, { prefix, message, channel, target })
				end,
			},
		})
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[before + 1]
		LoadAddonFile("Core/Versions.lua", ns)
		ns.VERSION = "2.13.0"
		ns.Print = function(text) table.insert(printed, text) end
	end)

	it("reads versions as numbers, and only released ones", function()
		local V = ns.Versions
		assert.is_true(V.Newer("3.10.0", "3.9.2"))
		assert.is_true(V.Newer("2.13.1", "2.13.0"))
		assert.is_false(V.Newer("2.13.0", "2.13.0"))
		assert.is_false(V.Newer("2.9.0", "2.13.0"))
		assert.is_false(V.Newer("3.0.0-beta", "2.13.0")) -- a pre-release
		assert.is_false(V.Newer("@project-version@", "2.13.0"))
		assert.are.equal("2.14.0", V.Read("V\t2.14.0"))
		assert.is_nil(V.Read("R\t1\t2"))
		assert.is_nil(V.Read("V\tabc"))
	end)

	it("tells of a newer version once per session", function()
		ns.Versions.Heard("V\t2.14.0", "Senani-Forever")
		ns.Versions.Heard("V\t2.15.0", "Otro-Forever")
		assert.are.equal(1, #printed)
		assert.truthy(printed[1]:find("2.14.0", 1, true))
		assert.are.same({}, sent) -- nothing to answer: theirs is newer
	end)

	it("says nothing when the player turned the notice off", function()
		ns.db = { options = { newVersionNotice = false } }
		ns.Versions.Heard("V\t2.14.0", "Senani-Forever")
		assert.are.same({}, printed)
	end)

	it("answers an older copy with ours, once each, and not in combat", function()
		ns.Versions.Heard("V\t2.12.0", "Senani-Forever")
		ns.Versions.Heard("V\t2.12.0", "Senani-Forever")
		assert.are.same({ { "MapScoutV", "V\t2.13.0", "WHISPER", "Senani-Forever" } }, sent)
		combat = true
		ns.Versions.Heard("V\t2.11.0", "Otro-Forever")
		assert.are.equal(1, #sent) -- waits for the end of combat
		combat = false
		frame:Fire("PLAYER_REGEN_ENABLED")
		assert.are.same({ "MapScoutV", "V\t2.13.0", "WHISPER", "Otro-Forever" }, sent[2])
		ns.Versions.Heard("V\t2.13.0", "Igual-Forever") -- the same: nothing
		assert.are.equal(2, #sent)
		assert.are.same({}, printed)
	end)
end)
