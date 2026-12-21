-- MapScout recorder, vendors: notices what a vendor sells when its window
-- opens, and tells it as a moment (see Core/Recorder.lua). It stores nothing,
-- like the rest of the recorder.
--   "stock"  the items a vendor shows, told once per window (MERCHANT_SHOW),
--            next to that vendor's "npc" moment (which has its place)
-- What fn gets:
--   { npc, name, locale, items, at, holidays }
--   npc     the vendor's NPC ID
--   name    its name, as the game wrote it (the client's language)
--   items   item ID -> { price, quantity, limited, extended }
--     price     in copper, without the character's reputation discount
--               (#618; whoever keeps it keeps the highest price seen)
--     quantity  how many one purchase gives (a stack of 5 arrows: 5)
--     limited   true when the vendor has only some in stock (numAvailable >= 0)
--     extended  true when it is paid with something else than money (tokens,
--               marks: extendedCost), without what that cost is
--   holidays  the game's holidays on when the window opened (#595): { {
--             id = the calendar's event ID, name = its title in the client's
--             language }, ... }, nil when none (or no calendar)
-- What a vendor shows depends on the player's faction, reputation and the
-- window's filter: a record is what was seen, never the full list. Whoever
-- keeps it adds up what every look showed (Recorder.AddStock).
-- No stock counts, no item names (the client's item cache gives them) and
-- nothing about the player.
-- The client sends an item's data after the window opens: until it comes, a
-- slot may have a price but no ID. When one is missing, the window is read
-- again once, a moment after the first MERCHANT_UPDATE or item data that
-- arrives, and nothing is listened to after the window closes; what never
-- came is left out.
-- Forever's client (#261): C_MerchantFrame.GetItemInfo (a table) or the older
-- GetMerchantItemInfo (name, texture, price, quantity, numAvailable,
-- isPurchasable, isUsable, extendedCost), whichever exists; the item ID from
-- GetMerchantItemID or the link.

local _, ns = ...

local Recorder = ns.Recorder

Recorder.STOCK_AGAIN = 0.3 -- seconds after the first item data arrives: the window is read again

-- The game's holidays on now, from its calendar (#595): { { id, name }, ... }
-- or nil. The calendar loads in the background once the recorder starts
-- (C_Calendar.OpenCalendar); until then, none. Its shown month isn't changed
-- (the player may have it open): today is found by its distance to it. An
-- event on its first day counts from its start time, on its last until its end.
-- The seasonal holidays, by the calendar's event ID (Forever's Holidays
-- table; it has no Brewfest, Pilgrim's Bounty nor Day of the Dead). The
-- calendar also lists battleground weekends ("Call to Arms: Arathi Basin")
-- as holidays: those don't make stock seasonal.
Recorder.SEASONAL_HOLIDAYS = {
	[141] = true, -- Feast of Winter Veil
	[181] = true, -- Noblegarden
	[201] = true, -- Children's Week
	[263] = true, [264] = true, -- Darkmoon Faire
	[321] = true, -- Harvest Festival
	[324] = true, -- Hallow's End
	[327] = true, -- Lunar Festival
	[335] = true, -- Love is in the Air
	[341] = true, -- Midsummer Fire Festival
}

local function minutes(t)
	return (t.hour or 0) * 60 + (t.minute or 0)
end

function Recorder.HolidayIsOn(event, now)
	if event.sequenceType == "START" and event.startTime then
		return minutes(now) >= minutes(event.startTime)
	elseif event.sequenceType == "END" and event.endTime then
		return minutes(now) < minutes(event.endTime)
	end
	return true -- "ONGOING", or a one-day event
end

function Recorder.ActiveHolidays()
	local calendar, clock = rawget(_G, "C_Calendar"), rawget(_G, "C_DateAndTime")
	local now = clock and clock.GetCurrentCalendarTime and clock.GetCurrentCalendarTime()
	if not (now and calendar and calendar.GetMonthInfo and calendar.GetNumDayEvents and calendar.GetDayEvent) then
		return nil
	end
	local shown = calendar.GetMonthInfo(0)
	if not shown then
		return nil
	end
	local offset = (now.year - shown.year) * 12 + now.month - shown.month
	local list
	for i = 1, calendar.GetNumDayEvents(offset, now.monthDay) or 0 do
		local event = calendar.GetDayEvent(offset, now.monthDay, i)
		if event and event.calendarType == "HOLIDAY" and Recorder.SEASONAL_HOLIDAYS[event.eventID]
			and Recorder.HolidayIsOn(event, now) then
			list = list or {}
			list[#list + 1] = { id = event.eventID, name = Recorder.Readable(event.title) }
		end
	end
	return list
end

-- The calendar's holidays load in the background: asked for once the recorder runs
local calendarAsked = false
Recorder.OnStart(function()
	local calendar = rawget(_G, "C_Calendar")
	if not calendarAsked and calendar and calendar.OpenCalendar then
		calendarAsked = true
		pcall(calendar.OpenCalendar)
	end
end)

local function call(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	return fn(...)
end

local function positive(value)
	return type(value) == "number" and value > 0 and value or nil
end

-- One slot of the window: price, quantity, numAvailable, extendedCost
local function slotInfo(index)
	local merchant = C_MerchantFrame
	if merchant and type(merchant.GetItemInfo) == "function" then
		local info = merchant.GetItemInfo(index)
		if type(info) == "table" then
			return info.price, info.stackCount, info.numAvailable, info.hasExtendedCost
		end
	end
	local _, _, price, quantity, available, _, _, extended = call(GetMerchantItemInfo, index)
	return price, quantity, available, extended
end

local function slotItem(index)
	local id = positive(call(GetMerchantItemID, index))
	if id then
		return id
	end
	local link = call(GetMerchantItemLink, index)
	return link and tonumber(link:match("|Hitem:(%d+)")) or nil
end

-- What the open window shows: item ID -> { price, quantity, limited,
-- extended }, and how many slots have no ID yet
function Recorder.ReadStock()
	local items, missing = {}, 0
	-- the price without this character's reputation discount (#618): the
	-- same for everyone
	local Standing = ns.Standing
	local standing = Standing and Standing.Read("npc")
	for index = 1, call(GetMerchantNumItems) or 0 do
		local id = slotItem(index)
		local price, quantity, available, extended = slotInfo(index)
		if id then
			price = type(price) == "number" and price or 0
			items[id] = {
				price = Standing and Standing.Base(price, standing) or price,
				quantity = positive(quantity) or 1,
				limited = type(available) == "number" and available >= 0 or nil,
				extended = extended and true or nil,
			}
		else
			missing = missing + 1
		end
	end
	return items, missing
end

local vendor -- the open window's vendor: { npc, name }, while waiting for its items
local againTimer

local function stopWaiting()
	vendor = nil
	if againTimer then
		againTimer:Cancel()
		againTimer = nil
	end
	ns.UnregisterEvent("MERCHANT_UPDATE", "RecorderStock")
	ns.UnregisterEvent("GET_ITEM_INFO_RECEIVED", "RecorderStock")
	ns.UnregisterEvent("MERCHANT_CLOSED", "RecorderStock")
end

-- Tells what the window shows now for that vendor (nothing when it shows
-- nothing with an ID)
local function tellStock(who, items)
	if not next(items) then
		return nil
	end
	return Recorder.Tell("stock", { npc = who.npc, name = who.name, locale = GetLocale(), items = items, at = time(),
		holidays = Recorder.ActiveHolidays() })
end

-- The second and last read, a moment after the first item data arrived
local function readAgain()
	if againTimer or not vendor then
		return
	end
	againTimer = C_Timer.NewTimer(Recorder.STOCK_AGAIN, function()
		againTimer = nil
		local who = vendor
		stopWaiting()
		if who and Recorder.IsRunning() then
			tellStock(who, (Recorder.ReadStock()))
		end
	end)
end

-- The window opened: told at once when every slot has its ID; otherwise it
-- waits for the item data (or for the window to close: then what it had)
function Recorder.RecordStock()
	stopWaiting()
	local kind, npc = Recorder.ParseGUID(UnitGUID("npc"))
	if kind ~= "Creature" or not npc then
		return nil
	end
	local who = { npc = npc, name = UnitName("npc") }
	local items, missing = Recorder.ReadStock()
	if missing == 0 then
		return tellStock(who, items)
	end
	vendor = who
	ns.RegisterEvent("MERCHANT_UPDATE", "RecorderStock", readAgain)
	if Recorder.HasEvent("GET_ITEM_INFO_RECEIVED") then
		ns.RegisterEvent("GET_ITEM_INFO_RECEIVED", "RecorderStock", readAgain)
	end
	ns.RegisterEvent("MERCHANT_CLOSED", "RecorderStock", function()
		local waiting = vendor
		stopWaiting()
		if waiting and Recorder.IsRunning() then
			tellStock(waiting, items)
		end
	end)
	return nil
end

Recorder.Listen("MERCHANT_SHOW", function() Recorder.RecordStock() end)

-- Keeping stock (pure, for whoever stores it) ------------------------------

-- Adds a "stock" record to stock (NPC ID -> what is known it sells): the
-- items it did not have, and a higher price for one it had (a discount was
-- seen before). With seasons (the harvest's, #595; not the contribution's:
-- its sending format stays as it is), each item also keeps when it was seen:
-- holidays = { [calendar event ID] = its name } it was seen during, anytime
-- = true once seen with no holiday on; the generator marks one seen only
-- during holidays.
-- Returns the entry, how many items were new or changed, and whether the
-- vendor is new.
function Recorder.AddStock(stock, record, seasons)
	local entry = stock[record.npc]
	local new = entry == nil
	if new then
		entry = { npc = record.npc, items = {} }
		stock[record.npc] = entry
	end
	entry.name, entry.locale = record.name or entry.name, record.locale or entry.locale
	local changed = 0
	local holidays = seasons and type(record.holidays) == "table" and #record.holidays > 0 and record.holidays or nil
	for id, item in pairs(record.items or {}) do
		local old = entry.items[id]
		if not old then
			old = { price = item.price, quantity = item.quantity, limited = item.limited, extended = item.extended }
			entry.items[id] = old
			changed = changed + 1
		elseif (item.price or 0) > (old.price or 0) then
			old.price = item.price
			changed = changed + 1
		end
		if holidays then
			old.holidays = old.holidays or {}
			for _, holiday in ipairs(holidays) do
				old.holidays[holiday.id] = holiday.name or old.holidays[holiday.id] or ""
			end
		elseif seasons then
			old.anytime = true
		end
	end
	return entry, changed, new
end
