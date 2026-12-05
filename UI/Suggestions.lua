-- MapScout: the @ word suggestions under the search box.
-- Typing "@" (or "@ser") shows the filters that fit (Search/Suggest.lua):
-- the @ word and, greyed, what it searches. The first one is selected;
-- Up/Down choose another, Tab or Enter (or a click) complete the word in the
-- box ("@service ") and the search runs. Esc closes the list. It sits over
-- the top of the results list and goes away when the word is complete, the
-- cursor leaves it or the box loses the focus.
-- The same list shows the player's favorites (UI/Favorites.lua, with a star)
-- and then the recent searches (the history) when the box is empty and has
-- the focus: the place chosen and, greyed, what was typed (a favorite already
-- listed isn't repeated as a recent search). Enter (or a click) goes there
-- again, Tab puts what was typed (a favorite: its name) back in the box, and
-- a last row clears the history.

local _, ns = ...
local L = ns.L

local Suggestions = {}
ns.Suggestions = Suggestions

Suggestions.ROW_HEIGHT = 18
Suggestions.MIN_WIDTH = 180

local rows = {}
Suggestions.rows = rows -- for the tests
Suggestions.list = {}

local function choose(i)
	Suggestions.selected = i
	for index, row in ipairs(rows) do
		row.Selected:SetShown(index == i)
	end
end

local function createRow(parent, index)
	local row = CreateFrame("Button", nil, parent)
	row:SetHeight(Suggestions.ROW_HEIGHT)
	row:SetPoint("TOPLEFT", 4, -4 - (index - 1) * Suggestions.ROW_HEIGHT)
	row:SetPoint("RIGHT", -4, 0)
	row.Word = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	row.Word:SetPoint("LEFT", 4, 0)
	row.Name = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	row.Name:SetPoint("LEFT", row.Word, "RIGHT", 8, 0)
	row.Name:SetPoint("RIGHT", -4, 0)
	row.Name:SetJustifyH("LEFT")
	row.Name:SetWordWrap(false)
	row.Highlight = row:CreateTexture(nil, "HIGHLIGHT")
	row.Highlight:SetAllPoints()
	row.Highlight:SetColorTexture(1, 1, 1, 0.08)
	row.Selected = row:CreateTexture(nil, "BACKGROUND")
	row.Selected:SetAllPoints()
	row.Selected:SetColorTexture(1, 0.82, 0, 0.18) -- as the selected result
	row.Selected:Hide()
	-- On the press, not the release: the press may take the focus from the
	-- box, and the list closes with it before a click would arrive
	row:SetScript("OnMouseDown", function(self, button)
		if button == "LeftButton" then
			choose(self.index)
			Suggestions.Accept()
		end
	end)
	row.index = index
	return row
end

function Suggestions.Create()
	if Suggestions.frame then
		return
	end
	local frame = CreateFrame("Frame", "MapScoutSuggestions", ns.Map.layer, "BackdropTemplate")
	ns.SearchBar.Raise(frame, 8) -- over the results list
	if frame.SetBackdrop then
		frame:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		frame:SetBackdropColor(0.05, 0.05, 0.05, 0.96)
		frame:SetBackdropBorderColor(1, 0.82, 0, 0.8)
	end
	frame:EnableMouse(true)
	frame:Hide()
	Suggestions.frame = frame
end

function Suggestions.IsShown()
	return Suggestions.frame ~= nil and Suggestions.frame:IsShown() == true
end

function Suggestions.Hide()
	Suggestions.list = {}
	Suggestions.selected = nil
	if Suggestions.frame then
		Suggestions.frame:Hide()
	end
end

-- The favorites and the recent searches, for an empty box: { choice } each
-- (with what was typed when it differs from the name), and a last row to
-- clear the recent searches
local function historyList()
	local list, favorite = {}, {}
	for _, each in ipairs(ns.Favorites and ns.Favorites.List() or {}) do
		favorite[each.key] = true
		list[#list + 1] = { choice = { key = each.key, text = each.name, name = each.name },
			label = ns.Favorites.STAR .. " " .. each.name }
	end
	local recent = 0
	for _, choice in ipairs(ns.Waypoint and ns.Waypoint.History() or {}) do
		if not favorite[choice.key] then
			local typed = choice.text
			if typed and ns.Normalize(typed) == ns.Normalize(choice.name or "") then
				typed = nil
			end
			list[#list + 1] = { choice = choice, label = choice.name or choice.text or "?", name = typed }
			recent = recent + 1
		end
	end
	if recent > 0 then
		list[#list + 1] = { clear = true, label = L.HISTORY_CLEAR }
	end
	return list
end

-- Shows what fits the @ word at the box's cursor (or the recent searches,
-- when the box is empty), or hides the list
function Suggestions.Update()
	local box, frame = ns.SearchBar.box, Suggestions.frame
	if not (box and frame and box:HasFocus()) then
		Suggestions.Hide()
		return
	end
	local list
	if box:GetText():match("^%s*$") then
		list = historyList()
	else
		local at, _, typed = ns.Suggest.WordAt(box:GetText(), box:GetCursorPosition())
		list = at and ns.Suggest.For(typed) or {}
	end
	-- the word typed in full and nothing else that starts with it: nothing to add
	if #list == 0 or (#list == 1 and list[1].exact) then
		Suggestions.Hide()
		return
	end
	Suggestions.list = list
	for i, item in ipairs(list) do
		local row = rows[i] or createRow(frame, i)
		rows[i] = row
		-- @ words in gold; a place in white; the row that clears, greyed
		row.Word:SetFontObject(item.clear and "GameFontDisableSmall" or item.label and "GameFontHighlightSmall"
			or "GameFontNormalSmall")
		row.Word:SetText(item.label or "@" .. item.word)
		row.Name:SetText(item.name or "")
		row:Show()
	end
	for i = #list + 1, #rows do
		rows[i]:Hide()
	end
	frame:ClearAllPoints()
	if ns.SearchBar.placement == "title" then
		frame:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 0, -2)
	else
		frame:SetPoint("TOPLEFT", box, "BOTTOMLEFT", -6, -2)
	end
	frame:SetSize(math.max(box:GetWidth(), Suggestions.MIN_WIDTH), #list * Suggestions.ROW_HEIGHT + 8)
	choose(1)
	frame:Show()
end

-- Up/Down: another suggestion (stops at the ends)
function Suggestions.Move(step)
	local count = #Suggestions.list
	if count > 0 then
		choose(math.max(1, math.min(count, (Suggestions.selected or 0) + step)))
	end
end

-- Completes the @ word in the box with the selected suggestion and searches.
-- A recent search: goes there again (fill: only puts what was typed in the
-- box and searches, for Tab); the last row clears the history.
function Suggestions.Accept(fill)
	local box = ns.SearchBar.box
	local item = Suggestions.list[Suggestions.selected or 1]
	if not (box and item) then
		return false
	end
	if item.clear then
		ns.Waypoint.ClearHistory()
		Suggestions.Hide()
		ns.Print(L.HISTORY_CLEARED)
		return true
	end
	if item.choice then
		Suggestions.Hide()
		if fill then
			local text = item.choice.text ~= "" and item.choice.text or item.choice.name or ""
			box:SetText(text)
			box:SetCursorPosition(#text)
			ns.SearchBar.Search()
		else
			ns.Waypoint.GoBack(item.choice)
		end
		return true
	end
	local text, cursor = ns.Suggest.Complete(box:GetText(), box:GetCursorPosition(), item.word)
	box:SetText(text)
	box:SetCursorPosition(cursor)
	box:SetFocus()
	Suggestions.Hide()
	ns.SearchBar.Search()
	return true
end

ns.Map.Listen(function(what)
	if what == "attached" then
		Suggestions.Create()
	elseif what == "hidden" then
		Suggestions.Hide()
	end
end)
