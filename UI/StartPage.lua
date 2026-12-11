-- MapScout: the side panel's start page (#443). With the windowed map and an
-- empty box, the panel's body shows, instead of a short note:
--   * Favorites (UI/Favorites.lua), only when there are any: a click goes
--     there, as a result does.
--   * Recent searches (the history): the place and, greyed, what was typed;
--     a click searches it again with that result chosen; a last row clears
--     them. A favorite isn't repeated here.
--   * Suggestions: the main @ word of each provider turned on; a click writes
--     it in the box and searches.
-- Empty sections are left out; with nothing at all, the panel's note stays.
-- The maximized map has no start page (its panel only shows details).
-- StartPage.Lines is pure logic, for the tests; the rest draws it.

local _, ns = ...
local L = ns.L

local StartPage = {}
ns.StartPage = StartPage

StartPage.ROW_HEIGHT = 20
StartPage.HEADER_HEIGHT = 26
StartPage.INSET = 8
StartPage.GAP = 8 -- between the place and what was typed

-- The page's lines: { header } | { choice, label, name } | { clear, label } |
-- { word, label, name }. favorites: Favorites.List(); history:
-- Waypoint.History(); words: Suggest.For("") (the providers turned on)
function StartPage.Lines(favorites, history, words)
	local lines, favorite = {}, {}
	if #favorites > 0 then
		lines[#lines + 1] = { header = L.START_FAVORITES }
		for _, each in ipairs(favorites) do
			favorite[each.key] = true
			lines[#lines + 1] = { choice = { key = each.key, text = each.name, name = each.name },
				label = ns.Favorites.STAR .. " " .. each.name }
		end
	end
	local recent = {}
	for _, choice in ipairs(history) do
		if not favorite[choice.key] then
			local typed = choice.text
			if typed and ns.Normalize(typed) == ns.Normalize(choice.name or "") then
				typed = nil
			end
			recent[#recent + 1] = { choice = choice, label = choice.name or choice.text or "?", name = typed }
		end
	end
	if #recent > 0 then
		lines[#lines + 1] = { header = L.OPTIONS_HISTORY_TITLE }
		for _, line in ipairs(recent) do
			lines[#lines + 1] = line
		end
		lines[#lines + 1] = { clear = true, label = L.HISTORY_CLEAR }
	end
	if #words > 0 then
		lines[#lines + 1] = { header = L.START_SUGGESTIONS }
		for _, each in ipairs(words) do
			lines[#lines + 1] = { word = each.word, label = "@" .. each.word, name = each.name }
		end
	end
	return lines
end

-- What a suggestion writes in the box: its @ word and a space, to search it
function StartPage.WordText(word)
	return "@" .. word .. " "
end

-- Drawing ---------------------------------------------------------------------------

local frame, scroll, child
local rows = {}
local shown = false -- the page is up (built when it comes up)

local function heightOf(line)
	return line.header and StartPage.HEADER_HEIGHT or StartPage.ROW_HEIGHT
end

local function use(line)
	if line.clear then
		ns.Waypoint.ClearHistory()
		ns.Print(L.HISTORY_CLEARED)
		StartPage.Build()
	elseif line.choice then
		ns.Waypoint.GoBack(line.choice)
	elseif line.word then
		local box = ns.SearchBar.box
		local text = StartPage.WordText(line.word)
		box:SetText(text)
		box:SetCursorPosition(#text)
		box:SetFocus()
		ns.SearchBar.Search()
	end
end

local function createRow()
	local row = CreateFrame("Button", nil, child)
	row.Word = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.Word:SetPoint("LEFT", 4, 0)
	row.Word:SetJustifyH("LEFT")
	row.Word:SetWordWrap(false)
	row.Name = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	row.Name:SetPoint("LEFT", row.Word, "RIGHT", StartPage.GAP, 0)
	row.Name:SetPoint("RIGHT", -4, 0)
	row.Name:SetJustifyH("LEFT")
	row.Name:SetWordWrap(false)
	row.Highlight = row:CreateTexture(nil, "HIGHLIGHT")
	row.Highlight:SetAllPoints()
	row.Highlight:SetColorTexture(1, 1, 1, 0.08)
	row:SetScript("OnClick", function(self)
		if self.line and not self.line.header then
			use(self.line)
		end
	end)
	return row
end

local function fill(row, line, width)
	row.line = line
	row:SetHeight(heightOf(line))
	row:SetWidth(width)
	-- headers in gold, places in white, @ words in gold, the row that clears greyed
	row.Word:SetFontObject(line.header and "GameFontNormal" or line.clear and "GameFontDisableSmall"
		or line.word and "GameFontNormalSmall" or "GameFontHighlightSmall")
	row.Word:ClearAllPoints()
	if line.header then
		row.Word:SetPoint("BOTTOMLEFT", 4, 4)
	else
		row.Word:SetPoint("LEFT", 12, 0)
	end
	row.Word:SetWidth(0)
	row.Word:SetText(line.label or line.header)
	row.Name:SetText(line.name or "")
	-- a long place keeps 2/3 of the row; what was typed gets the rest, cut
	local room = width - 24
	if line.name and (row.Word:GetStringWidth() or 0) > room * 2 / 3 then
		row.Word:SetWidth(room * 2 / 3)
	elseif (row.Word:GetStringWidth() or 0) > room then
		row.Word:SetWidth(room)
	end
	row.Highlight:SetShown(not line.header)
	row:EnableMouse(not line.header)
	row:Show()
end

-- Draws the page from what is saved now. Returns how many lines it has.
function StartPage.Build()
	if not frame then
		return 0
	end
	local lines = StartPage.Lines(ns.Favorites and ns.Favorites.List() or {},
		ns.Waypoint and ns.Waypoint.History() or {}, ns.Suggest.For(""))
	local width = (frame:GetWidth() or 0) - 2 * StartPage.INSET
	local top = 0
	for i, line in ipairs(lines) do
		local row = rows[i] or createRow()
		rows[i] = row
		fill(row, line, width)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -top)
		top = top + heightOf(line)
	end
	for i = #lines + 1, #rows do
		rows[i]:Hide()
		rows[i].line = nil
	end
	child:SetSize(width, math.max(top, 1))
	scroll:SetVerticalScroll(0)
	StartPage.count = #lines
	return #lines
end

function StartPage.Create(body)
	if frame then
		return
	end
	frame = CreateFrame("Frame", nil, body)
	frame:SetAllPoints()
	frame:Hide()
	scroll = CreateFrame("ScrollFrame", nil, frame)
	scroll:SetPoint("TOPLEFT", StartPage.INSET, -2)
	scroll:SetPoint("BOTTOMRIGHT", -StartPage.INSET, StartPage.INSET)
	child = CreateFrame("Frame", nil, scroll)
	child:SetSize(1, 1)
	scroll:SetScrollChild(child)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(self, delta)
		local most = math.max(0, (child:GetHeight() or 0) - (self:GetHeight() or 0))
		local offset = (self:GetVerticalScroll() or 0) - delta * StartPage.ROW_HEIGHT * 3
		self:SetVerticalScroll(math.max(0, math.min(most, offset)))
	end)
	StartPage.frame = frame
end

-- Shows the page (built afresh each time it comes up) or hides it. Returns
-- true when it is up with something on it.
function StartPage.Show(on)
	if not frame then
		return false
	end
	if not on then
		shown = false
		frame:Hide()
		return false
	end
	if not shown then
		shown = true
		frame:Show()
		StartPage.Build()
	end
	return (StartPage.count or 0) > 0
end

function StartPage.IsShown()
	return shown
end
