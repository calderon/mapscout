-- MapScout: questions another addon answers (#425). Items, books and the
-- quest cards ask what our data pack doesn't know (an NPC's title, who takes
-- a quest back...) without knowing who answers: a connector (QuestieDB's)
-- gives a function for each question it knows, under its own source name.
-- The first source to answer wins, in the order they were given. See
-- API.md, "Answering MapScout's questions".

local _, ns = ...
local API = ns.API

local Lookups = {}
ns.Lookups = Lookups

-- The questions MapScout asks, and what each answer is:
--   questInfo(questID)    { title, level, lines = { objective lines } }
--   questWho(questID)     { givers = { { name, kind, id } }, enders = { ... },
--                           requiredLevel }; kind "npc", "object" or "item"
--   objectQuests(objectID) { questIDs that start at that object }
--   npcTitle(npcID)       its title ("Tailoring Supplies")
--   npcLevels(npcID)      { lowest, highest }
--   npcSpot(npcID)        { mapID, x, y } (0-1): one place where it stands
Lookups.NAMES = {
	questInfo = "table",
	questWho = "table",
	objectQuests = "table",
	npcTitle = "string",
	npcLevels = "table",
	npcSpot = "table",
	creatureDrops = "table", -- { itemID, ... } that drop from a creature (#560)
	questBlocked = "table", -- why the character can't take a quest: { reason, level } (#556)
	npcSells = "table", -- { itemID, ... } an NPC sells (an NPC's card, #594)
	questChain = "table", -- { before = { questIDs that lead to it }, after = questID } (#605)
	questReputation = "table", -- { faction = factionID, points = N }: the reputation it needs (#668)
	itemCount = "table", -- { { name, current, bags, bank, equipped, mail }, ... }: who has an item (#676)
	auctionPrice = "table", -- { price = copper, days = N }: its last auction price, days nil if over 3 weeks (#675)
	itemDroppedBy = "table", -- { { name, id }, ... }: a few creatures that drop an item (#756)
}

local sources = {} -- in order: { source, answers = { name -> fn } }

local function find(source)
	for i, record in ipairs(sources) do
		if record.source == source then
			return record, i
		end
	end
	return nil
end

-- A source's answer to a question (fn nil: it stops answering it). Returns
-- true, or false for an unknown question or source.
function Lookups.Set(source, name, fn)
	if type(source) ~= "string" or source == "" or source == "mapscout" or not Lookups.NAMES[name]
		or (fn ~= nil and type(fn) ~= "function") then
		return false
	end
	local record, i = find(source)
	if not record then
		if fn == nil then
			return true
		end
		record = { source = source, answers = {} }
		sources[#sources + 1] = record
	end
	record.answers[name] = fn
	if not next(record.answers) then
		table.remove(sources, i or #sources)
	end
	return true
end

-- The first answer to a question, and the source that gave it; nil when
-- nobody knows. A source that fails or answers with the wrong type counts
-- as not knowing (the error goes to the game's handler).
function Lookups.Ask(name, ...)
	local want = Lookups.NAMES[name]
	for _, record in ipairs(sources) do
		local fn = record.answers[name]
		if fn then
			local ok, answer = API.SafeCall(fn, ...)
			if ok and type(answer) == want then
				return answer, record.source
			end
		end
	end
	return nil
end

-- Whether anyone answers a question
function Lookups.Has(name)
	for _, record in ipairs(sources) do
		if record.answers[name] then
			return true
		end
	end
	return false
end

API.Define("SetLookup", Lookups.Set)
-- The first answer to a question (#603: a connector tells what the others
-- already know, so it only fills in)
API.Define("AskLookup", Lookups.Ask)
