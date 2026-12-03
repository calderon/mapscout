-- MapScout options: what to search. A checkbox per provider (Places, Flight
-- masters...), with its categories under it (Bank, Inn...). Providers of one
-- group (spec.group: "Quests" = in your log + available) hang from one more
-- checkbox that turns them all on or off. A provider inside another one
-- (spec.parent: Trainers in Services) comes after that one's categories, and
-- the outer checkbox turns both on or off, as a group's does.
--   * A provider turned off is really off: not loaded, indexed nor listening
--     to events (the registry drops it). Its categories show greyed.
--   * A category turned off is left out of the results.
--   * A provider with some categories off shows its check dimmed (partial);
--     clicking it turned off turns it on with all its categories.
--   * A provider's settings (which available quests to show...) come after
--     its categories, greyed while it is off.
--   * "Restore defaults" (beside the title) forgets every choice.
--   * Each provider and category shows its main @ word, greyed, beside its
--     name (in the player's language); its tooltip lists the others.
-- Changes apply at once (the search bar runs its search again by itself,
-- when the registry tells it). Only choices that differ
-- from the defaults are saved. Providers registered later appear by themselves.
-- The list has no scroll of its own: the whole options page scrolls.

local _, ns = ...
local L = ns.L

local Categories = {}
ns.OptionsCategories = Categories

Categories.ROW_HEIGHT = 24
Categories.INDENT = 24
Categories.WORD_SHADE = 0.78 -- grey of the @ words
Categories.WORD_SHADE_OFF = 0.5 -- and on greyed rows, as the game's disabled text

local content, rows = nil, {}

-- The @ words of a provider or category: the main one to show and the others.
-- The main one is the first that heads a list of the player's language
-- (ns.W: singular, no accents); in English, or for another addon's
-- provider, its filter. The others: the player's language first, then English.
-- (words: the player's language lists, ns.W by default)
local localMain, localWord, madeFrom -- sets of those words, made once
function Categories.Words(spec, words)
	words = words or ns.W
	if madeFrom ~= words then
		localMain, localWord, madeFrom = {}, {}, words
		for _, list in pairs(words) do
			for i, word in ipairs(list) do
				localWord[word:lower()] = true
				if i == 1 then
					localMain[word:lower()] = true
				end
			end
		end
	end
	local all, seen = {}, {}
	for _, word in ipairs({ spec.filter or false, unpack(spec.filterAliases or {}) }) do
		word = type(word) == "string" and word:lower() or ""
		if word ~= "" and not seen[word] then
			seen[word] = true
			all[#all + 1] = word
		end
	end
	local main = all[1]
	for _, word in ipairs(all) do
		if localMain[word] then
			main = word
			break
		end
	end
	local others = {}
	for pass = 1, 2 do -- the player's language first
		for _, word in ipairs(all) do
			if word ~= main and (localWord[word] == true) == (pass == 1) then
				others[#others + 1] = word
			end
		end
	end
	return main, others
end

-- "@banco" and "@bancos, @banquero, @bank..." (nil without @ words)
local function atWords(spec)
	local main, others = Categories.Words(spec)
	if not main then
		return nil, nil
	end
	local also
	if #others > 0 then
		local list = {}
		for i, word in ipairs(others) do
			list[i] = "@" .. word
		end
		also = L.OPTIONS_WORDS_ALSO:format(table.concat(list, ", "))
	end
	return "@" .. main, also
end

-- The state of a provider's checkbox: checked, and whether it is partial
local function providerState(record)
	if not record.enabled then
		return false, false
	end
	for _, category in ipairs(record.spec.categories or {}) do
		if not ns.Registry.IsCategoryEnabled(record.id, category.id) then
			return true, true
		end
	end
	return true, false
end

local function newRow(index)
	local row = CreateFrame("CheckButton", nil, content, "UICheckButtonTemplate")
	row:SetSize(Categories.ROW_HEIGHT, Categories.ROW_HEIGHT)
	row.Label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	row.Label:SetPoint("LEFT", row, "RIGHT", 4, 0)
	row.Word = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall") -- its main @ word
	row.Word:SetPoint("LEFT", row.Label, "RIGHT", 6, 0)
	row.index = index
	row:SetScript("OnEnter", function(self)
		if self.tooltip or self.also then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.Label:GetText(), 1, 1, 1)
			if self.tooltip then
				GameTooltip:AddLine(self.tooltip, nil, nil, nil, true)
			end
			if self.also then
				if self.tooltip then
					GameTooltip:AddLine(" ")
				end
				GameTooltip:AddLine(self.also, 0.6, 0.6, 0.6, true)
			end
			GameTooltip:Show()
		end
	end)
	row:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	row:SetScript("OnClick", function(self)
		Categories.Toggle(self.line)
	end)
	return row
end

-- The state of a group's checkbox: checked if any provider is on, partial
-- if some provider is off or partial
local function groupState(records)
	local anyOn, allFull = false, true
	for _, record in ipairs(records) do
		local on, partial = providerState(record)
		anyOn = anyOn or on
		if not on or partial then
			allFull = false
		end
	end
	return anyOn, anyOn and not allFull
end

-- The state of a provider's checkbox with the providers inside it: as a group's
local function outerState(line)
	if line.records then
		return groupState(line.records)
	end
	return providerState(line.record)
end

-- What the list shows, in order:
-- { kind = "group"|"provider"|"category"|"setting", level = 0..3, record, category, setting, records }
-- A provider with others inside it has records = { itself, those inside }.
local function addProvider(into, record, level, outer)
	local line = { kind = "provider", record = record, level = level, outer = outer }
	into[#into + 1] = line
	for _, category in ipairs(record.spec.categories or {}) do
		into[#into + 1] = { kind = "category", record = record, category = category, level = level + 1 }
	end
	for _, setting in ipairs(ns.Registry.Settings(record.id)) do
		into[#into + 1] = { kind = "setting", record = record, setting = setting, level = level + 1 }
	end
	local children = ns.Registry.Children(record.id)
	if #children > 0 then
		line.records = { record }
		for _, child in ipairs(children) do
			table.insert(line.records, child)
			addProvider(into, child, level + 1, record)
		end
	end
end

-- Whether a provider is drawn inside another one (only if that one is registered)
local function isInside(record)
	local parent = record.spec.parent
	return parent ~= nil and parent ~= record.id and ns.Registry.Get(parent) ~= nil
end

function Categories.Lines()
	local lines, groups = {}, {}
	for _, record in ipairs(ns.Registry.List()) do
		local group = record.spec.group
		if isInside(record) then -- drawn with the provider it is in
			group = false
		end
		if group then
			if not groups[group] then
				groups[group] = { kind = "group", group = group, name = record.spec.groupName or group, level = 0, records = {} }
				lines[#lines + 1] = groups[group]
				lines[#lines + 1] = { kind = "groupEnd", group = group } -- where its providers go
			end
			table.insert(groups[group].records, record)
		elseif group == nil then
			addProvider(lines, record, 0)
		end
	end
	-- put each group's providers right after the group line
	local ordered = {}
	for _, line in ipairs(lines) do
		if line.kind == "groupEnd" then
			for _, record in ipairs(groups[line.group].records) do
				addProvider(ordered, record, 1)
			end
		else
			ordered[#ordered + 1] = line
		end
	end
	return ordered
end

local function turnOn(record)
	for _, category in ipairs(record.spec.categories or {}) do
		ns.Registry.SetCategoryEnabled(record.id, category.id, true)
	end
	ns.Registry.SetEnabled(record.id, true)
end

function Categories.Toggle(line)
	local record = line.record
	if line.kind == "group" then
		local anyOn = groupState(line.records)
		for _, member in ipairs(line.records) do
			if anyOn then
				ns.Registry.SetEnabled(member.id, false)
			else
				turnOn(member) -- with all its categories
			end
		end
	elseif line.kind == "provider" and line.records then -- with the providers inside it
		local anyOn = groupState(line.records)
		for _, member in ipairs(line.records) do
			if anyOn then
				ns.Registry.SetEnabled(member.id, false)
			else
				turnOn(member)
			end
		end
	elseif line.kind == "provider" then
		if record.enabled then
			ns.Registry.SetEnabled(record.id, false)
		else
			turnOn(record) -- turned on again: with all its categories
		end
	elseif line.kind == "setting" then
		local id = line.setting.id
		ns.Registry.SetSetting(record.id, id, not ns.Registry.GetSetting(record.id, id))
	else
		local on = ns.Registry.IsCategoryEnabled(record.id, line.category.id)
		ns.Registry.SetCategoryEnabled(record.id, line.category.id, not on)
	end
	Categories.Refresh()
end

-- Draws the list again from the registry
function Categories.Refresh()
	if not content then
		return
	end
	local lines = Categories.Lines()
	for i, line in ipairs(lines) do
		local row = rows[i] or newRow(i)
		rows[i] = row
		row.line = line
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", content, "TOPLEFT", (line.level or 0) * Categories.INDENT, -(i - 1) * Categories.ROW_HEIGHT)
		local record = line.record
		local checked, label -- set by every kind below
		local partial, enabled, tooltip, font = false, true, nil, "GameFontHighlight"
		local word, also -- only providers and categories have @ words
		if line.kind == "group" then
			checked, partial = groupState(line.records)
			label, font = line.name, "GameFontNormal"
		elseif line.kind == "provider" then
			checked, partial = outerState(line)
			label, tooltip = record.spec.name, record.spec.description
			word, also = atWords(record.spec)
			font = (line.level or 0) == 0 and "GameFontNormal" or "GameFontHighlight"
			if record.failed then
				label = label .. " (" .. L.PROVIDER_STATE_FAILED .. ")"
				enabled = false
			elseif line.outer and not line.outer.enabled then
				-- greyed while the provider it is in is off, checked as its
				-- categories are: turning that one on turns this one on too
				checked, partial, enabled = true, false, false
			end
		elseif line.kind == "setting" then
			checked = ns.Registry.GetSetting(record.id, line.setting.id)
			label, tooltip = line.setting.name, line.setting.tooltip
			enabled = record.enabled -- greyed while its provider is off
		else
			checked = ns.Registry.IsCategoryEnabled(record.id, line.category.id)
			label = line.category.name
			word, also = atWords(line.category)
			enabled = record.enabled -- greyed while its provider is off
		end
		row:SetChecked(checked)
		local texture = row:GetCheckedTexture()
		if texture then
			texture:SetDesaturated(partial)
			texture:SetAlpha(partial and 0.5 or 1)
		end
		row.Label:SetFontObject(enabled and font or "GameFontDisable") -- greyed text too: the check alone barely shows it
		row.Label:SetText(label)
		row.Word:SetText(word or "")
		-- light grey: clear on the dark page, behind the name; darker when greyed
		local shade = enabled and Categories.WORD_SHADE or Categories.WORD_SHADE_OFF
		row.Word:SetTextColor(shade, shade, shade)
		row.tooltip, row.also = tooltip, also
		if enabled then
			row:Enable()
		else
			row:Disable()
		end
		row:Show()
	end
	for i = #lines + 1, #rows do
		rows[i]:Hide()
		rows[i].line = nil
	end
	content:SetHeight(#lines * Categories.ROW_HEIGHT)
	ns.Options.Relayout() -- the page grows or shrinks with the list
end

function Categories.Reset()
	ns.Registry.ResetChoices()
	Categories.Refresh()
end

-- The section of the options page (built when the page is first shown)
local function build(parent, anchor)
	local title = parent:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -20)
	title:SetText(L.OPTIONS_CATEGORIES_TITLE)
	local help = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	help:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
	help:SetPoint("RIGHT", parent, "RIGHT", -16, 0)
	help:SetJustifyH("LEFT")
	help:SetText(L.OPTIONS_CATEGORIES_HELP)

	-- beside the title: it only restores this section
	local reset = CreateFrame("Button", "MapScoutOptionsCategoriesReset", parent, "UIPanelButtonTemplate")
	reset:SetText(L.OPTIONS_RESET)
	reset:SetSize(math.max(160, (reset:GetTextWidth() or 0) + 32), 22) -- as wide as its text needs
	reset:SetPoint("LEFT", title, "RIGHT", 16, 0)
	reset:SetScript("OnClick", Categories.Reset)

	-- no scroll of its own: as tall as its rows, the page scrolls
	content = CreateFrame("Frame", "MapScoutOptionsCategories", parent)
	content:SetPoint("TOPLEFT", help, "BOTTOMLEFT", 0, -10)
	content:SetPoint("RIGHT", parent, "RIGHT", -16, 0)
	content:SetHeight(1)
	Categories.content = content
	Categories.Refresh()
	return content
end

ns.Options.AddSection(build)

-- Providers registered, removed or turned on/off elsewhere: draw again
ns.Registry.Listen(function(what)
	if what == "registered" or what == "removed" or what == "toggled" then
		Categories.Refresh()
	end
end)
