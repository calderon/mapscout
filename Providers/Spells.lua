-- MapScout: spells and recipes, where to learn them (built-in provider,
-- through MapScoutAPI, #542).
--   @spell (@hechizo: all)  @recipe (@receta)  @ability (@habilidad: the rest)
-- One result per spell a trainer was seen teaching, named as the client
-- names it in the player's language ("Heavy Linen Bandage"), the ranks of a
-- spell in one result. Under it, its sources (entry.sources, as an item's,
-- #262): each trainer who teaches it, with what it costs there and the level
-- or skill it needs ("Rawrk · Instructor de primeros auxilios · 1s · skill
-- 40"), a spell's ranks by the level they ask, and for
-- a recipe, each vendor that sells the item teaching it, with its price, so
-- a recipe both taught and sold shows both. The list puts the nearest first;
-- choosing one shows that NPC's point. A recipe (a service that makes an
-- item) is found by the item's name too.
-- Trainers and vendors of the other faction are left out (the NPC's faction,
-- neutral ones stay); a spell none of whose sources is left has no result.
-- A rank the player already knows says so ("You know it"), and so does a
-- spell whose every rank they know; learning one builds the results again.
-- Our own data only (QuestieDB has trainers but not what they teach): the
-- static data pack (Core/Packs.lua, category "spells"), made from what the
-- recorder noted at trainers' windows (#541). The pack is only loaded while
-- this provider is on, and let go when it is turned off. Names come from the
-- client (no spell names in the pack).

local _, ns = ...
local L = ns.L

local Spells = {}
ns.Spells = Spells

Spells.ICON = "Interface\\Icons\\INV_Misc_Book_09"
Spells.RECIPE_ICON = "Interface\\Icons\\INV_Scroll_03"
Spells.SOURCE_ICONS = {
	trainer = "Interface\\Icons\\INV_Misc_Book_11",
	vendor = "Interface\\Icons\\INV_Misc_Coin_01",
}
Spells.LEARNED = { "LEARNED_SPELL_IN_TAB", "NEW_RECIPE_LEARNED" } -- what "You know it" follows, where the client has it
Spells.CATEGORIES = {
	{ id = "recipe", words = "SPELLS_RECIPE" },
	{ id = "ability", words = "SPELLS_ABILITY" },
}

-- The client's spell and item data, whichever API this client has
local function spellName(spellID)
	if C_Spell and C_Spell.GetSpellName then
		return C_Spell.GetSpellName(spellID)
	end
	return GetSpellInfo and (GetSpellInfo(spellID)) or nil
end

local function spellIcon(spellID)
	if C_Spell and C_Spell.GetSpellTexture then
		return C_Spell.GetSpellTexture(spellID)
	end
	if GetSpellInfo then
		local _, _, icon = GetSpellInfo(spellID)
		return icon
	end
	return nil
end

local function spellRank(spellID)
	local text
	if C_Spell and C_Spell.GetSpellSubtext then
		text = C_Spell.GetSpellSubtext(spellID)
	elseif GetSpellSubtext then
		text = GetSpellSubtext(spellID)
	end
	return text ~= "" and text or nil
end

local function itemName(itemID)
	if C_Item and C_Item.GetItemNameByID then
		return C_Item.GetItemNameByID(itemID)
	end
	return GetItemInfo and (GetItemInfo(itemID)) or nil
end

-- Whether the player knows a spell (a recipe too), when the client can tell
function Spells.Knows(spellID)
	if IsPlayerSpell then
		return IsPlayerSpell(spellID) and true or false
	end
	return IsSpellKnown and IsSpellKnown(spellID) and true or false
end

local function money(copper)
	return ns.Items and ns.Items.Money and ns.Items.Money(copper) or tostring(copper)
end

-- What the player pays an NPC for a base price (their standing with it, #618)
local function paid(base, npcID)
	return ns.Standing and ns.Standing.Price(base, npcID) or base
end

-- What a trainer asks for a spell: its cost (the player's own), and the
-- skill or level it needs
function Spells.TrainerText(row)
	local parts = {}
	if (row[4] or 0) > 0 then
		parts[#parts + 1] = money(paid(row[4], row[1]))
	end
	if (row[3] or 0) > 0 then
		parts[#parts + 1] = L.SPELLS_SKILL:format(row[3])
	elseif (row[2] or 0) > 0 then
		parts[#parts + 1] = L.SPELLS_LEVEL:format(row[2])
	end
	return #parts > 0 and table.concat(parts, " · ") or nil
end

-- Whether an NPC of the pack is for the player (the other faction's: not)
local function forPlayer(npc, faction)
	return npc and (npc[4] == "" or not faction or npc[4] == faction)
end

-- One source: a trainer ({ npc, level, rank, cost }) or a vendor ({ npc,
-- item, price }) of a spell, at the NPC's point. Its subtitle starts with
-- the spell's rank, when the client tells it, and "You know it" for a
-- spell the player knows: the ranks of one spell are sources of one result.
function Spells.Source(data, spellID, kind, row, locale)
	local npc = data.npcs[row[1]]
	local name = ns.LocalName(npc.names, locale) or L["SPELLS_SOURCE_" .. kind]
	local parts = {}
	if Spells.Knows(spellID) then
		parts[#parts + 1] = L.SPELLS_KNOWN
	end
	parts[#parts + 1] = spellRank(spellID)
	parts[#parts + 1] = ns.LocalName(npc.titles, locale)
	if kind == "trainer" then
		parts[#parts + 1] = Spells.TrainerText(row)
	else
		parts[#parts + 1] = itemName(row[2])
		parts[#parts + 1] = (row[3] or 0) > 0 and money(paid(row[3], row[1])) or nil
	end
	return {
		id = ("%d:%s:%d"):format(spellID, kind, row[1]),
		spell = spellID,
		name = name,
		subtitle = #parts > 0 and table.concat(parts, " · ") or L["SPELLS_SOURCE_" .. kind],
		icon = Spells.SOURCE_ICONS[kind],
		kind = kind,
		mapID = npc[1],
		x = npc[2] / 10000,
		y = npc[3] / 10000,
		origin = "mapscout", -- our pack's (#412)
		-- the order of a spell's ranks: trainers by the level they ask (0 when
		-- the player already meets it, Forever), then the cost; vendors after
		order = kind == "trainer" and { 0, row[2] or 0, row[4] or 0, spellID } or { 1, 0, row[3] or 0, spellID },
	}
end

local function before(a, b)
	for i = 1, 4 do
		if a.order[i] ~= b.order[i] then
			return a.order[i] < b.order[i]
		end
	end
	return a.id < b.id
end

-- Its subtitle, worked out when shown: "You know it" when the player knows
-- every rank of it
function Spells.Describe(entry)
	for _, spellID in ipairs(entry.spells or {}) do
		if not Spells.Knows(spellID) then
			return nil
		end
	end
	return L.SPELLS_KNOWN
end

-- One result for the spells of the pack that share a name and a category
-- (the ranks of a class spell: ids), or nil (no source left for the
-- player's faction). Its sources are every rank's trainers and vendors, in
-- the order of the ranks (Spells.Source).
function Spells.Entry(data, name, ids, locale, faction)
	local sources, words, seen, isRecipe = {}, {}, {}, false
	for _, spellID in ipairs(ids) do
		local spell = data.spells[spellID]
		isRecipe = isRecipe or spell.item ~= nil
		for _, row in ipairs(spell.trainers or {}) do
			if forPlayer(data.npcs[row[1]], faction) then
				sources[#sources + 1] = Spells.Source(data, spellID, "trainer", row, locale)
			end
		end
		for _, row in ipairs(spell.vendors or {}) do
			if forPlayer(data.npcs[row[1]], faction) then
				sources[#sources + 1] = Spells.Source(data, spellID, "vendor", row, locale)
			end
		end
		local made = spell.item and itemName(spell.item)
		if made and made:lower() ~= name:lower() and not seen[made:lower()] then
			seen[made:lower()] = true
			words[#words + 1] = made:lower() -- a recipe is found by what it makes
		end
	end
	if #sources == 0 then
		return nil
	end
	table.sort(sources, before)
	local first = sources[1]
	return {
		id = ids[1],
		spells = ids, -- every rank
		name = name,
		describe = Spells.Describe,
		keywords = words,
		icon = spellIcon(ids[1]) or (isRecipe and Spells.RECIPE_ICON or Spells.ICON),
		category = isRecipe and "recipe" or "ability",
		sources = sources,
		mapID = first.mapID,
		x = first.x,
		y = first.y,
		origin = "mapscout",
	}
end

-- Every result of the pack: one per name and category, the ranks of a spell
-- together (the list shows a result with sources by how many it has, not
-- its subtitle: ten "Renew" told nothing apart). Built in steps by the
-- provider; whole here.
function Spells.Entries(data, locale, faction)
	local entries = {}
	if not (data and data.spells and data.npcs) then
		return entries
	end
	local ids = {}
	for spellID in pairs(data.spells) do
		ids[#ids + 1] = spellID
	end
	table.sort(ids)
	local groups, order = {}, {}
	for _, spellID in ipairs(ids) do
		local name = spellName(spellID)
		if name and name ~= "" then
			local key = (data.spells[spellID].item and "recipe" or "ability") .. "\0" .. name
			if not groups[key] then
				groups[key] = { name = name, ids = {} }
				order[#order + 1] = key
			end
			table.insert(groups[key].ids, spellID)
		end
	end
	for _, key in ipairs(order) do
		entries[#entries + 1] = Spells.Entry(data, groups[key].name, groups[key].ids, locale, faction)
		ns.StepPause()
	end
	return entries
end

local provider
local job -- the results being built in steps (ns.RunInSteps), or nil

local function push()
	if not (provider and provider:IsEnabled()) then
		return
	end
	ns.StopSteps(job)
	job = ns.RunInSteps(function()
		local entries = Spells.Entries(ns.Packs.Get("spells"), GetLocale(), (UnitFactionGroup("player")))
		if provider:IsEnabled() then
			provider:SetEntries(entries, { frozen = true })
		end
	end)
end

-- /ms debug spells: how many spells the pack has
ns.RegisterDebug("spells", function()
	local found, reason = ns.Packs.Get("spells")
	local count = 0
	for _ in pairs(found and found.spells or {}) do
		count = count + 1
	end
	local record = ns.Registry.Get("spells")
	ns.Print(L.DEBUG_SPELLS_RESULT:format(count, record and #(record.entries or {}) or 0, tostring(reason or "ok")))
end, L.DEBUG_SPELLS)

local categories = {}
for _, category in ipairs(Spells.CATEGORIES) do
	local list = ns.Words(category.words)
	categories[#categories + 1] = {
		id = category.id,
		name = L["SPELLS_" .. category.id],
		filter = table.remove(list, 1), -- the main @ word (English, singular)
		filterAliases = list,
	}
end

local aliases = ns.Words("SPELLS")
ns.Registry.Trust("spells") -- our own: only the quick checks in the game
provider = MapScoutAPI:RegisterProvider("spells", {
	name = L.SPELLS_NAME,
	description = L.SPELLS_DESCRIPTION,
	icon = Spells.ICON,
	filter = table.remove(aliases, 1), -- the main @ word (English, singular)
	filterAliases = aliases,
	categories = categories,
	OnEnable = function()
		push()
		for _, event in ipairs(Spells.LEARNED) do
			if not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(event) then
				ns.RegisterEvent(event, "Spells", push)
			end
		end
	end,
	OnDisable = function()
		for _, event in ipairs(Spells.LEARNED) do
			ns.UnregisterEvent(event, "Spells")
		end
		ns.StopSteps(job)
		job = nil
		ns.Packs.Release("spells")
	end,
})
