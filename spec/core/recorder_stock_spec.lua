-- Core/RecorderStock.lua: what vendors sell
describe("Core/RecorderStock.lua", function()
	local ns, frame, Recorder, heard, slots

	local function strsplitStub(sep, text)
		local parts = {}
		for part in (text .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do
			parts[#parts + 1] = part
		end
		return unpack(parts)
	end

	local FARLEY = "Creature-0-1-0-2-295-0000A1B2C3"

	local function told()
		local list = {}
		for _, moment in ipairs(heard) do
			if moment.kind == "stock" then
				list[#list + 1] = moment.record
			end
		end
		return list
	end

	-- A slot: item ID (nil: its data has not come yet), price, quantity,
	-- numAvailable (-1 unlimited), extendedCost
	local function slot(id, price, quantity, available, extended)
		return { id = id, price = price, quantity = quantity or 1, available = available or -1, extended = extended }
	end

	before_each(function()
		ResetWoW()
		heard = {}
		slots = {}
		StubGlobals({
			strsplit = strsplitStub,
			GetTime = function() return 100 end,
			UnitGUID = function(unit) return unit == "npc" and FARLEY or nil end,
			UnitName = function(unit) return unit == "npc" and "Tabernero Farley" or nil end,
			UnitFactionGroup = function() return "Alliance" end,
			UnitIsGhost = function() return false end,
			IsInInstance = function() return false end,
			GetLocale = function() return "esES" end,
			C_Map = {
				GetBestMapForUnit = function() return nil end,
				GetMapInfo = function() return nil end,
				GetPlayerMapPosition = function() return nil end,
			},
			GetMerchantNumItems = function() return #slots end,
			GetMerchantItemID = function(i) return slots[i].id end,
			GetMerchantItemLink = function() return nil end,
			GetMerchantItemInfo = function(i)
				local s = slots[i]
				return "Pan", 133964, s.price, s.quantity, s.available, true, true, s.extended
			end,
		})
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[1]
		for _, file in ipairs({ "Core/Util.lua", "Core/Recorder.lua", "Core/RecorderStock.lua" }) do
			LoadAddonFile(file, ns)
		end
		Recorder = ns.Recorder
		Recorder.Start("test", function(kind, record, why)
			heard[#heard + 1] = { kind = kind, record = record, why = why }
		end)
	end)

	it("tells what the window shows when it opens: price, quantity, limited and other costs", function()
		slots = { slot(4540, 25), slot(2512, 10, 200), slot(159, 20, 1, 3), slot(29434, 0, 1, -1, true) }
		frame:Fire("MERCHANT_SHOW")
		local list = told()
		assert.are.equal(1, #list)
		assert.are.same({ 295, "Tabernero Farley", "esES" }, { list[1].npc, list[1].name, list[1].locale })
		assert.are.same({
			[4540] = { price = 25, quantity = 1 },
			[2512] = { price = 10, quantity = 200 },
			[159] = { price = 20, quantity = 1, limited = true },
			[29434] = { price = 0, quantity = 1, extended = true },
		}, list[1].items)
	end)

	it("reads the newer table of the client when it has it", function()
		StubGlobals({ C_MerchantFrame = { GetItemInfo = function()
			return { price = 30, stackCount = 5, numAvailable = 0, hasExtendedCost = false }
		end } })
		slots = { slot(4540, 25) }
		frame:Fire("MERCHANT_SHOW")
		assert.are.same({ price = 30, quantity = 5, limited = true }, told()[1].items[4540])
	end)

	it("takes the item ID from the link when the client has no other way", function()
		rawset(_G, "GetMerchantItemID", nil)
		StubGlobals({ GetMerchantItemLink = function() return "|cffffffff|Hitem:4540::::::::18:::::::|h[Pan]|h|r" end })
		slots = { slot(nil, 25) }
		frame:Fire("MERCHANT_SHOW")
		assert.is_not_nil(told()[1].items[4540])
	end)

	it("reads once more, a moment after the item data comes, and then stops listening", function()
		slots = { slot(4540, 25), slot(nil, 20) }
		frame:Fire("MERCHANT_SHOW")
		assert.are.equal(0, #told())
		local timers = PendingTimers() -- the recorder's own ticker
		slots[2].id = 159
		frame:Fire("MERCHANT_UPDATE")
		frame:Fire("GET_ITEM_INFO_RECEIVED", 159, true) -- the same wait, not a second one
		assert.are.equal(timers + 1, PendingTimers())
		RunTimers()
		local list = told()
		assert.are.equal(1, #list)
		assert.is_not_nil(list[1].items[159])
		frame:Fire("MERCHANT_UPDATE")
		frame:Fire("MERCHANT_CLOSED")
		RunTimers()
		assert.are.equal(1, #told())
	end)

	it("tells what it had when the window closes before the data comes", function()
		slots = { slot(4540, 25), slot(nil, 20) }
		frame:Fire("MERCHANT_SHOW")
		frame:Fire("MERCHANT_CLOSED")
		local list = told()
		assert.are.equal(1, #list)
		assert.are.same({ 4540 }, { (next(list[1].items)) })
	end)

	it("tells nothing with no item known, not for an object, nor while stopped", function()
		slots = { slot(nil, 25) }
		frame:Fire("MERCHANT_SHOW")
		frame:Fire("MERCHANT_CLOSED")
		assert.are.equal(0, #told())
		slots = { slot(4540, 25) }
		StubGlobals({ UnitGUID = function() return "GameObject-0-1-0-2-1234-00" end })
		frame:Fire("MERCHANT_SHOW")
		assert.are.equal(0, #told())
		StubGlobals({ UnitGUID = function() return FARLEY end })
		Recorder.Stop("test")
		frame:Fire("MERCHANT_SHOW")
		assert.are.equal(0, #told())
	end)

	describe("keeping", function()
		it("adds up what each look showed, keeping the highest price seen", function()
			local stock = {}
			local _, changed, new = Recorder.AddStock(stock, { npc = 295, name = "Farley", locale = "esES",
				items = { [4540] = { price = 24, quantity = 1 } } })
			assert.are.same({ 1, true }, { changed, new })
			local entry
			entry, changed, new = Recorder.AddStock(stock, { npc = 295, name = "Farley", locale = "esES",
				items = { [4540] = { price = 25, quantity = 1 }, [159] = { price = 20, quantity = 1, limited = true } } })
			assert.are.same({ 2, false }, { changed, new })
			assert.are.equal(25, entry.items[4540].price)
			changed = select(2, Recorder.AddStock(stock, { npc = 295, items = { [4540] = { price = 23, quantity = 1 } } }))
			assert.are.equal(0, changed) -- a discount: the price seen before stays
			assert.are.same({ "Farley", 25 }, { stock[295].name, stock[295].items[4540].price })
		end)

		it("with seasons, keeps the holidays each item was seen in, and when seen with none (#595)", function()
			local stock = {}
			local hallow = { { id = 324, name = "Halloween" } }
			Recorder.AddStock(stock, { npc = 295, items = { [20557] = { price = 25 }, [4540] = { price = 25 } },
				holidays = hallow }, true)
			Recorder.AddStock(stock, { npc = 295, items = { [4540] = { price = 25 } } }, true)
			assert.are.same({ [324] = "Halloween" }, stock[295].items[20557].holidays)
			assert.is_nil(stock[295].items[20557].anytime)
			assert.is_true(stock[295].items[4540].anytime)
			local plain = {} -- without seasons (the contribution's): nothing of it
			Recorder.AddStock(plain, { npc = 295, items = { [20557] = { price = 25 } }, holidays = hallow })
			assert.are.same({ price = 25 }, plain[295].items[20557])
		end)

		it("reads the holidays on today from the game's calendar, without changing its month", function()
			local now = { year = 2026, month = 10, monthDay = 20, hour = 12, minute = 0 }
			StubGlobals({
				C_DateAndTime = { GetCurrentCalendarTime = function() return now end },
				C_Calendar = {
					GetMonthInfo = function() return { year = 2026, month = 9 } end, -- the player looks at September
					GetNumDayEvents = function(offset, day) return offset == 1 and day == 20 and 4 or 0 end,
					GetDayEvent = function(_, _, i)
						return ({
							{ calendarType = "HOLIDAY", eventID = 324, title = "Halloween", sequenceType = "ONGOING" },
							{ calendarType = "PLAYER", eventID = 9, title = "Mi evento" },
							{ calendarType = "HOLIDAY", eventID = 263, title = "Feria", sequenceType = "START",
								startTime = { hour = 13, minute = 0 } }, -- starts later today
							{ calendarType = "HOLIDAY", eventID = 1841, title = "Llamamiento a las armas" }, -- a PvP weekend
						})[i]
					end,
				},
			})
			assert.are.same({ { id = 324, name = "Halloween" } }, Recorder.ActiveHolidays())
			StubGlobals({ C_Calendar = false })
			assert.is_nil(Recorder.ActiveHolidays())
		end)
	end)
end)
