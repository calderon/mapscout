-- Core/RecorderTraining.lua: what trainers teach (#541)
describe("Core/RecorderTraining.lua", function()
	local ns, frame, Recorder, heard, services, filter, selected

	local function strsplitStub(sep, text)
		local parts = {}
		for part in (text .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do
			parts[#parts + 1] = part
		end
		return unpack(parts)
	end

	local KRUNN = "Creature-0-64058-1-12261857-3175-CD6E4833CC"

	local function told()
		local list = {}
		for _, moment in ipairs(heard) do
			if moment.kind == "training" then
				list[#list + 1] = moment.record
			end
		end
		return list
	end

	-- A service: spell ID (nil: its tooltip has none yet), state, cost, level,
	-- rank, item; the window shows it only when the filter shows its state
	local function service(spell, state, cost, level, rank, item)
		return { spell = spell, state = state, cost = cost, level = level or 0, rank = rank or 0, item = item }
	end

	-- What the window lists now, as the client does: only the states the
	-- filter shows, headers always
	local function shown()
		local list = {}
		for _, s in ipairs(services) do
			if s.state == "header" or filter[s.state] then
				list[#list + 1] = s
			end
		end
		return list
	end

	before_each(function()
		ResetWoW()
		heard, services, selected = {}, {}, nil
		filter = { available = true, unavailable = true, used = false } -- the game's default hides what is known
		StubGlobals({
			strsplit = strsplitStub,
			GetTime = function() return 100 end,
			UnitGUID = function(unit) return unit == "npc" and KRUNN or nil end,
			UnitName = function(unit) return unit == "npc" and "Krunn" or nil end,
			UnitFactionGroup = function() return "Horde" end,
			UnitIsGhost = function() return false end,
			IsInInstance = function() return false end,
			GetLocale = function() return "esES" end,
			C_Map = {
				GetBestMapForUnit = function() return nil end,
				GetMapInfo = function() return nil end,
				GetPlayerMapPosition = function() return nil end,
			},
			GetNumTrainerServices = function() return #shown() end,
			GetTrainerServiceInfo = function(i)
				local s = shown()[i]
				return "Servicio", s.state, 136248, 0, "", ""
			end,
			GetTrainerServiceCost = function(i) return shown()[i].cost, false end,
			GetTrainerServiceLevelReq = function(i) return shown()[i].level end,
			GetTrainerServiceSkillReq = function(i)
				local s = shown()[i]
				return s.rank > 0 and "Minería" or nil, s.rank, true
			end,
			GetTrainerServiceSkillLine = function() return "Minería" end,
			GetTrainerServiceItemLink = function(i)
				local item = shown()[i].item
				return item and ("|cff9d9d9d|Hitem:%d::::::::17:1487|h[Barra]|h|r"):format(item) or nil
			end,
			GetTrainerServiceTypeFilter = function(state) return filter[state] end,
			SetTrainerServiceTypeFilter = function(state, on)
				assert(type(on) == "boolean", "Missing on/off parameter in SetTrainerServiceTypeFilter") -- as Forever's
				filter[state] = on
			end,
			GetTrainerSelectionIndex = function() return 2 end,
			SelectTrainerService = function(i) selected = i end,
		})
		local newFrame = _G.CreateFrame
		StubGlobals({ CreateFrame = function(kind, ...)
			local f = newFrame(kind, ...)
			if kind == "GameTooltip" then
				function f.SetTrainerService(tip, i)
					tip.service = shown()[i]
				end
				function f.GetSpell(tip)
					local spell = tip.service and tip.service.spell
					return spell and "Minería", spell
				end
			end
			return f
		end })
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[1]
		for _, file in ipairs({ "Core/Util.lua", "Core/Recorder.lua", "Core/RecorderTraining.lua" }) do
			LoadAddonFile(file, ns)
		end
		Recorder = ns.Recorder
		Recorder.Start("test", function(kind, record, why)
			heard[#heard + 1] = { kind = kind, record = record, why = why }
		end)
	end)

	it("tells every service when the window opens, known ones too, and puts the filter back", function()
		services = {
			service(nil, "header", 0),
			service(2575, "used", 10),
			service(2576, "unavailable", 500, 0, 50),
			service(2659, "unavailable", 200, 0, 65, 2841),
			service(1460, "available", 100, 10),
		}
		frame:Fire("TRAINER_SHOW")
		local list = told()
		assert.are.equal(1, #list)
		assert.are.same({ 3175, "Krunn", "esES", "Minería" }, { list[1].npc, list[1].name, list[1].locale, list[1].skill })
		assert.are.same({
			[2575] = { level = 0, rank = 0, cost = 10, state = "used" }, -- hidden by the player's filter: still read
			[2576] = { level = 0, rank = 50, cost = 500, state = "unavailable" },
			[2659] = { level = 0, rank = 65, cost = 200, item = 2841, state = "unavailable" },
			[1460] = { level = 10, rank = 0, cost = 100, state = "available" },
		}, list[1].services)
		assert.are.same({ available = true, unavailable = true, used = false }, filter)
		assert.are.equal(2, selected) -- the service the player had chosen, chosen again
	end)

	it("reads once more, a moment later, when a service has no spell yet, and then stops listening", function()
		services = { service(2575, "available", 10), service(nil, "unavailable", 500) }
		frame:Fire("TRAINER_SHOW")
		assert.are.equal(0, #told())
		services[2].spell = 2576
		RunTimers()
		local list = told()
		assert.are.equal(1, #list)
		assert.is_not_nil(list[1].services[2576])
		assert.is_not_nil(list[1].services[2575])
		frame:Fire("TRAINER_CLOSED")
		RunTimers()
		assert.are.equal(1, #told())
	end)

	it("waits for the list when the window opens empty, as Forever sends it after", function()
		frame:Fire("TRAINER_SHOW")
		assert.are.equal(0, #told())
		services = { service(2575, "available", 10), service(2576, "unavailable", 500, 0, 50) }
		frame:Fire("TRAINER_UPDATE")
		frame:Fire("TRAINER_UPDATE") -- our own filter changes fire it too: one wait
		RunTimers()
		local list = told()
		assert.are.equal(1, #list)
		assert.is_not_nil(list[1].services[2576])
		frame:Fire("TRAINER_UPDATE")
		RunTimers()
		assert.are.equal(1, #told()) -- not listening any more
	end)

	it("tells what it had when the window closes before the spells come", function()
		services = { service(2575, "available", 10), service(nil, "unavailable", 500) }
		frame:Fire("TRAINER_SHOW")
		frame:Fire("TRAINER_CLOSED")
		RunTimers()
		local list = told()
		assert.are.equal(1, #list)
		assert.are.same({ 2575 }, { (next(list[1].services)) })
	end)

	it("tells nothing with no spell known, not for an object, nor while stopped", function()
		services = { service(nil, "available", 10) }
		frame:Fire("TRAINER_SHOW")
		frame:Fire("TRAINER_CLOSED")
		assert.are.equal(0, #told())
		services = { service(2575, "available", 10) }
		StubGlobals({ UnitGUID = function() return "GameObject-0-1-0-2-1234-00" end })
		frame:Fire("TRAINER_SHOW")
		assert.are.equal(0, #told())
		StubGlobals({ UnitGUID = function() return KRUNN end })
		Recorder.Stop("test")
		frame:Fire("TRAINER_SHOW")
		assert.are.equal(0, #told())
	end)

	describe("AddTraining", function()
		it("adds up what each look showed; a new state alone is no change", function()
			local training = {}
			local _, changed, new = Recorder.AddTraining(training, { npc = 3175, name = "Krunn", locale = "esES",
				skill = "Minería", services = { [2575] = { level = 0, rank = 0, cost = 10, state = "available" } } })
			assert.are.same({ 1, true }, { changed, new })
			local entry
			entry, changed, new = Recorder.AddTraining(training, { npc = 3175, services = {
				[2575] = { level = 0, rank = 0, cost = 10, state = "used" }, -- learned since
				[2576] = { level = 0, rank = 50, cost = 500, state = "unavailable" },
			} })
			assert.are.same({ 1, false }, { changed, new })
			assert.are.equal("used", entry.services[2575].state)
			assert.are.equal("Minería", entry.skill)
			assert.are.equal("Krunn", entry.name)
			local _, dearer = Recorder.AddTraining(training, { npc = 3175, services = {
				[2576] = { level = 0, rank = 50, cost = 600, state = "unavailable" } } })
			assert.are.equal(1, dearer)
			assert.are.equal(600, training[3175].services[2576].cost)
			-- a player who already meets it sees 0 (Forever): the highest seen stays
			local _, met = Recorder.AddTraining(training, { npc = 3175, services = {
				[2576] = { level = 0, rank = 0, cost = 600, state = "available" } } })
			assert.are.equal(0, met)
			assert.are.equal(50, training[3175].services[2576].rank)
		end)
	end)
end)
