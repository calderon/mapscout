-- MapScout recorder, vendors: notices what a vendor sells when its window
-- opens, and tells it as a moment (see Core/Recorder.lua). It stores nothing,
-- like the rest of the recorder.
--   "stock"  the items a vendor shows, told once per window (MERCHANT_SHOW),
--            next to that vendor's "npc" moment (which has its place)
-- What fn gets:
--   { npc, name, locale, items, at }
--   npc     the vendor's NPC ID
--   name    its name, as the game wrote it (the client's language)
--   items   item ID -> { price, quantity, limited, extended }
--     price     in copper, as the window shows it (a reputation discount may
--               lower it: whoever keeps it keeps the highest price seen)
--     quantity  how many one purchase gives (a stack of 5 arrows: 5)
--     limited   true when the vendor has only some in stock (numAvailable >= 0)
--     extended  true when it is paid with something else than money (tokens,
--               marks: extendedCost), without what that cost is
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
	for index = 1, call(GetMerchantNumItems) or 0 do
		local id = slotItem(index)
		local price, quantity, available, extended = slotInfo(index)
		if id then
			items[id] = {
				price = type(price) == "number" and price or 0,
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
	return Recorder.Tell("stock", { npc = who.npc, name = who.name, locale = GetLocale(), items = items, at = time() })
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
-- seen before). Returns the entry, how many items were new or changed, and
-- whether the vendor is new.
function Recorder.AddStock(stock, record)
	local entry = stock[record.npc]
	local new = entry == nil
	if new then
		entry = { npc = record.npc, items = {} }
		stock[record.npc] = entry
	end
	entry.name, entry.locale = record.name or entry.name, record.locale or entry.locale
	local changed = 0
	for id, item in pairs(record.items or {}) do
		local old = entry.items[id]
		if not old then
			entry.items[id] = { price = item.price, quantity = item.quantity, limited = item.limited,
				extended = item.extended }
			changed = changed + 1
		elseif (item.price or 0) > (old.price or 0) then
			old.price = item.price
			changed = changed + 1
		end
	end
	return entry, changed, new
end
