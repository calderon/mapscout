-- MapScout recorder, searches that found nothing (#679): when a search of
-- the bar gives no results, someone was looking for something we lack, the
-- best guide to what to record next. Tells a "nothing" moment (see
-- Core/Recorder.lua):
--   { words, locale, map, at }
--   words   the search's words, normalized (ns.Normalize), space-separated
--   locale  the game's language (GetLocale)
--   map     the player's map (nil when the game gives none)
-- Only when every word is a known word: one in the game's own names (items,
-- zones, places, objects, creatures, NPCs, quests), from the list the data
-- pack ships as short hashes (category "words", dev/tools/datagen/words.py).
-- So a player's name or anything typed by mistake is never told. Not a
-- search with coordinates, nor one of @ words alone (no words left), nor one
-- still being typed: it is told once the text has stayed SETTLE seconds, and
-- each search (words, language and map) once a session.

local _, ns = ...

local Recorder = ns.Recorder

local Searches = {}
Recorder.Searches = Searches

Searches.SETTLE = 2 -- seconds a search must stay in the box to count
Searches.HASH_SIZE = 8 -- hex letters per hash in the pack's list
Searches.PRIME = 4294967291 -- the largest prime below 2^32

-- Pure ------------------------------------------------------------------------

-- A word's hash as the pack lists it: a polynomial hash of its bytes modulo
-- PRIME (exact with Lua's numbers: h * 131 + 255 < 2^40), 8 hex letters.
-- dev/tools/datagen/words.py makes the same.
function Searches.Hash(word)
	local h = 0
	for i = 1, #word do
		h = (h * 131 + word:byte(i)) % Searches.PRIME
	end
	return ("%08x"):format(h)
end

-- Whether a word's hash is in the list: the hashes, sorted, one after the
-- other in a single string (a binary search, no table built)
function Searches.Known(hashes, word)
	if type(hashes) ~= "string" or word == "" then
		return false
	end
	local size = Searches.HASH_SIZE
	local wanted = Searches.Hash(word)
	local low, high = 1, math.floor(#hashes / size)
	while low <= high do
		local middle = math.floor((low + high) / 2)
		local at = (middle - 1) * size
		local hash = hashes:sub(at + 1, at + size)
		if hash == wanted then
			return true
		elseif hash < wanted then
			low = middle + 1
		else
			high = middle - 1
		end
	end
	return false
end

-- The words of a search to tell, or nil when it is not one: it found
-- nothing, it was typed (not a refresh) and finished (the index built),
-- no kind of result was off for it, no coordinates, and some words are left
-- once the @ words are out. known(word), when given, must say yes to each.
function Searches.Describe(query, results, stats, known)
	stats = stats or {}
	if not query or (results and #results > 0) or stats.waiting or stats.partial or stats.quiet
		or stats.disabledByText or query.coords then
		return nil
	end
	local words = query.words or {}
	if #words == 0 then
		return nil
	end
	if known then
		for _, word in ipairs(words) do
			if not known(word) then
				return nil
			end
		end
	end
	return table.concat(words, " ")
end

-- In the game -----------------------------------------------------------------

local told = {} -- "locale:map:words" already told this session
local pending -- the last search that found nothing, waiting to settle

local function knownWord(word)
	local data = ns.Packs and ns.Packs.Get("words")
	return data ~= nil and Searches.Known(data.hashes, word)
end

-- Tells the search when it is still the one in the box and every word is known
function Searches.Settled(search)
	if pending ~= search then
		return nil
	end
	pending = nil
	local last = ns.SearchBar and ns.SearchBar.last
	if not (Recorder.IsRunning() and last and last.text == search.text) then
		return nil
	end
	if not Searches.Describe(search.query, {}, {}, knownWord) then
		return nil
	end
	local locale = GetLocale()
	local map = Recorder.Where()
	local key = ("%s:%s:%s"):format(locale, tostring(map or ""), search.words)
	if told[key] then
		return nil
	end
	told[key] = true
	return Recorder.Tell("nothing", { words = search.words, locale = locale, map = map, at = time() })
end

-- Each search of the bar (UI/SearchBar.lua): one that found nothing waits
-- SETTLE seconds; any other search replaces it
function Searches.Note(results, query, stats)
	if not Recorder.IsRunning() then
		pending = nil
		return
	end
	if stats and stats.quiet then
		return -- a refresh nobody typed: the search waiting stays
	end
	local words = Searches.Describe(query, results, stats)
	if not words then
		pending = nil
		return
	end
	local last = ns.SearchBar and ns.SearchBar.last
	local search = { text = last and last.text or query.raw, query = query, words = words }
	pending = search
	C_Timer.After(Searches.SETTLE, function()
		Searches.Settled(search)
	end)
end

local listening = false
Recorder.OnStart(function()
	if not listening and ns.SearchBar and ns.SearchBar.Listen then
		listening = true
		ns.SearchBar.Listen(Searches.Note)
	end
end)
Recorder.OnStop(function()
	pending = nil
end)
