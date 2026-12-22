-- MapScout: suggestions for the @ word being typed.
--   Suggest.WordAt("bank @ser", 9)  -> 6, 9, "ser" (where the @ word is, what is typed)
--   Suggest.For("ser")              -> { { word = "service", name = "Services", ... } }
--   Suggest.Complete("@ser", 4, "service") -> "@service ", 9
-- Only providers and categories that are turned on are suggested; another
-- addon's provider brings its own @ words. Each provider or category is
-- suggested once, with the word that matches what is typed: its main one in
-- the player's language when it matches (Registry.Words), else the first of
-- its other words that does (English ones too). With a bare "@", only the
-- providers (their categories would make the list too long).
-- Pure logic, for the tests; the list under the box is UI/Suggestions.lua.

local _, ns = ...

local Suggest = {}
ns.Suggest = Suggest

Suggest.MAX = 12 -- suggestions shown

-- The @ word the cursor is in (or right after): the position of its "@", of
-- its last letter, and what is typed after the "@". nil when not in one.
-- cursor: letters before the cursor, as EditBox:GetCursorPosition (default: the end)
function Suggest.WordAt(text, cursor)
	text = text or ""
	cursor = math.min(cursor or #text, #text)
	local at, typed = text:sub(1, cursor):match("()@([^%s@]*)$")
	if not at then
		return nil
	end
	local rest = text:sub(cursor + 1):match("^[^%s@]*")
	return at, cursor + #rest, typed .. rest
end

-- The word of spec (provider or category) to suggest for start (normalized),
-- and whether it is exactly what is typed; nil when none of its words fits
local function matching(spec, start, words)
	local main, others = ns.Registry.Words(spec, words)
	if not main then
		return nil
	end
	for _, word in ipairs({ main, unpack(others) }) do
		local normalized = ns.Normalize(word)
		if normalized:sub(1, #start) == start then
			return word, normalized == start
		end
	end
	return nil
end

-- What to suggest for the typed part of an @ word: a list of
-- { word, name, provider, category, exact }, at most Suggest.MAX, the word
-- typed in full first, then providers before categories, in registration order.
-- (words: the player's language lists, ns.W by default)
function Suggest.For(typed, words)
	local start = ns.Normalize(typed or "")
	local list, seen = {}, {}
	local function add(spec, providerID, categoryID, order)
		local word, exact = matching(spec, start, words)
		if word and not seen[word] then
			seen[word] = true
			list[#list + 1] = {
				word = word, name = spec.name, provider = providerID, category = categoryID,
				exact = exact, rank = (exact and 0 or 2) + (categoryID and 1 or 0), order = order,
			}
		end
	end
	local order = 0
	for _, record in ipairs(ns.Registry.List()) do
		if record.enabled then
			order = order + 1
			add(record.spec, record.id, nil, order)
			if start ~= "" then
				for _, category in ipairs(record.spec.categories or {}) do
					if ns.Registry.IsCategoryEnabled(record.id, category.id) then
						order = order + 1
						add(category, record.id, category.id, order)
					end
				end
			end
		end
	end
	table.sort(list, function(a, b)
		if a.rank ~= b.rank then
			return a.rank < b.rank
		end
		return a.order < b.order
	end)
	for i = #list, Suggest.MAX + 1, -1 do
		list[i] = nil
	end
	-- the level range (#671): not an @ word, offered last ("level:")
	local level = Suggest.Level(start, words)
	if level then
		list[math.min(#list + 1, Suggest.MAX)] = level
	end
	return list
end

-- The level range's suggestion for the typed part of an @ word, or nil: its
-- word in the player's language ("level:"), plain (no "@"), when nothing or
-- the start of one of its words is typed, and a provider with levels
-- (creatures, quests) is turned on
function Suggest.Level(start, words)
	local main = ((words or ns.W).LEVEL or (ns.W_EN or {}).LEVEL or {})[1]
	if not main then
		return nil
	end
	local any = false
	for id in pairs(ns.LEVELED or {}) do
		local record = ns.Registry.Get(id)
		any = any or (record and record.enabled) or false
	end
	if not any then
		return nil
	end
	for _, word in ipairs({ main, unpack(ns.Words and ns.Words("LEVEL") or {}) }) do
		if ns.Normalize(word):sub(1, #start) == start then
			return { word = main .. ":", name = ns.L.SUGGEST_LEVEL, plain = true, exact = false }
		end
	end
	return nil
end

-- Is the whole text a single @ word still being typed ("@mi", no space
-- after)? Then nothing is searched until a word is chosen or more is typed.
function Suggest.OnlyWord(text)
	return (text or ""):match("^%s*@[^%s@]*$") ~= nil
end

-- The text with the @ word at the cursor replaced by "@word " and where the
-- cursor goes (after the space). Text without an @ word at the cursor stays.
-- plain: the word as it is, without "@" or the space ("level:", #671)
function Suggest.Complete(text, cursor, word, plain)
	local at, last = Suggest.WordAt(text, cursor)
	if not at then
		return text, cursor
	end
	local before, after = text:sub(1, at - 1), text:sub(last + 1)
	if plain then
		return before .. word .. after, #before + #word
	end
	local completed = "@" .. word
	if after:sub(1, 1) ~= " " then
		completed = completed .. " "
	end
	return before .. completed .. after, #before + #completed + (after:sub(1, 1) == " " and 1 or 0)
end
