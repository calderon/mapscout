-- MapScout: a result's menu, opened and used from the keyboard (Shift+Enter).
--   * Same entries and order as the right-click menu (Menu.For), also other
--     addons' actions and their submenus; choosing one runs it the same way.
--   * The game's menu can't be driven from the keyboard, so this one is
--     MapScout's own, drawn like the results list and opened under the
--     selected row. The right-click menu stays the game's.
--   * The search box keeps the focus: it hands the keys over while this menu
--     is open (UI/SearchBar.lua). Up/Down choose, Enter (or Right on an entry
--     with a submenu) runs or opens it, Left goes back from a submenu, Esc
--     closes it. Typing closes it too. The mouse works on it as well.

local _, ns = ...

local Keys = {}
ns.MenuKeys = Keys

Keys.ROW_HEIGHT = 22 -- as the game's menu
Keys.MIN_WIDTH = 140
Keys.PADDING = 12 -- inside the border, each side
Keys.ARROW = "Interface\\ChatFrame\\ChatFrameExpandArrow" -- an entry with a submenu

-- What is open: the result, its entries, the chosen one, and the submenu
-- (the entry whose submenu is open, and the chosen child)
Keys.state = nil

local frames = {} -- [1] the menu, [2] the submenu

function Keys.IsOpen()
	return Keys.state ~= nil
end

-- Drawing -------------------------------------------------------------------------

local function textWidth(text)
	local measure = text.GetUnboundedStringWidth or text.GetStringWidth
	return measure and measure(text) or 0
end

local function createFrame(level)
	local frame = CreateFrame("Frame", "MapScoutKeyMenu" .. level, ns.Map.layer, "BackdropTemplate")
	ns.SearchBar.Raise(frame, 9 + level) -- over the results list
	if frame.SetBackdrop then
		frame:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			edgeSize = 16,
			insets = { left = 4, right = 4, top = 4, bottom = 4 },
		})
		frame:SetBackdropColor(0.05, 0.05, 0.05, 0.96)
		frame:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
	end
	if frame.SetClampedToScreen then
		frame:SetClampedToScreen(true)
	end
	frame:EnableMouse(true)
	frame.level = level
	frame.rows = {}
	frame:Hide()
	return frame
end

local function createRow(frame, i)
	local row = CreateFrame("Button", nil, frame)
	row:SetHeight(Keys.ROW_HEIGHT)
	row.Selected = row:CreateTexture(nil, "BACKGROUND")
	row.Selected:SetAllPoints()
	row.Selected:SetColorTexture(1, 0.82, 0, 0.18) -- as the selected result
	row.Text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight") -- the game menu's size
	row.Text:SetPoint("LEFT", 4, 0)
	row.Text:SetJustifyH("LEFT")
	row.Text:SetWordWrap(false)
	row.Arrow = row:CreateTexture(nil, "ARTWORK")
	row.Arrow:SetSize(14, 14)
	row.Arrow:SetPoint("RIGHT", -2, 0)
	row.Arrow:SetTexture(Keys.ARROW)
	row.index = i
	row:SetScript("OnEnter", function(self)
		if self.choosable then
			Keys.Choose(frame.level, self.index)
		end
	end)
	row:SetScript("OnClick", function(self)
		if self.choosable then
			Keys.Choose(frame.level, self.index)
			Keys.Enter()
		end
	end)
	frame.rows[i] = row
	return row
end

-- Fills a frame with lines: { text, title, arrow }; chosen is lit
local function fill(frame, lines, chosen)
	local width = Keys.MIN_WIDTH
	for i, line in ipairs(lines) do
		local row = frame.rows[i] or createRow(frame, i)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", frame, "TOPLEFT", Keys.PADDING, -(Keys.PADDING / 2 + (i - 1) * Keys.ROW_HEIGHT))
		row:SetPoint("RIGHT", frame, "RIGHT", -Keys.PADDING, 0)
		row.Text:SetText(line.text)
		if line.title then
			row.Text:SetTextColor(1, 0.82, 0) -- the game's gold, as the menu's title
		else
			row.Text:SetTextColor(1, 1, 1)
		end
		row.choosable = not line.title
		row.Arrow:SetShown(line.arrow == true)
		row.Selected:SetShown(line.index ~= nil and line.index == chosen)
		row.index = line.index
		row:Show()
		width = math.max(width, textWidth(row.Text) + 8 + (line.arrow and 20 or 0))
	end
	for i = #lines + 1, #frame.rows do
		frame.rows[i]:Hide()
	end
	frame:SetSize(width + Keys.PADDING * 2, #lines * Keys.ROW_HEIGHT + Keys.PADDING)
	frame:Show()
end

-- Draws the menu and, if open, its submenu
local function draw()
	local state = Keys.state
	if not state then
		for _, frame in pairs(frames) do
			frame:Hide()
		end
		return
	end
	frames[1] = frames[1] or createFrame(1)
	local menu = frames[1]
	menu:ClearAllPoints()
	menu:SetPoint("TOPLEFT", state.row, "BOTTOMLEFT", 24, 0) -- under the row, past its icon
	local lines = { { text = state.result.item.entry.name, title = true } }
	for i, item in ipairs(state.items) do
		lines[#lines + 1] = { text = item.text, arrow = item.children ~= nil, index = i }
	end
	fill(menu, lines, state.index)
	if state.sub then
		frames[2] = frames[2] or createFrame(2)
		local sub = frames[2]
		local children = {}
		for i, child in ipairs(state.items[state.sub].children) do
			children[i] = { text = child.text, index = i }
		end
		sub:ClearAllPoints()
		sub:SetPoint("TOPLEFT", menu.rows[state.sub + 1], "TOPRIGHT", Keys.PADDING, Keys.PADDING / 2)
		fill(sub, children, state.subIndex)
	elseif frames[2] then
		frames[2]:Hide()
	end
end

-- Using it ------------------------------------------------------------------------

-- Opens the menu of a result under its row. Returns false when its menu
-- has nothing.
function Keys.Open(row, result)
	ns.Menu.Close() -- the right-click one, or this one
	local items = ns.Menu.For(result)
	if #items == 0 then
		return false
	end
	GameTooltip:Hide()
	Keys.state = { row = row, result = result, items = items, index = 1 }
	draw()
	return true
end

function Keys.Close()
	if Keys.state then
		Keys.state = nil
		draw()
	end
end

-- The mouse over an entry: it becomes the chosen one (level 1: the menu,
-- 2: the submenu)
function Keys.Choose(level, i)
	local state = Keys.state
	if not (state and i) then
		return
	end
	if level == 2 then
		state.subIndex = i
	else
		state.index = i
		if state.sub ~= i then
			state.sub, state.subIndex = nil, nil
		end
	end
	draw()
end

-- Up (-1) or Down (1), going round, in the submenu when it is open
function Keys.Move(step)
	local state = Keys.state
	if not state then
		return
	end
	if state.sub then
		local count = #state.items[state.sub].children
		state.subIndex = ((state.subIndex or 1) - 1 + step) % count + 1
	else
		state.index = (state.index - 1 + step) % #state.items + 1
	end
	draw()
end

-- Right: opens the chosen entry's submenu, if it has one
function Keys.Right()
	local state = Keys.state
	if state and not state.sub and state.items[state.index].children then
		state.sub, state.subIndex = state.index, 1
		draw()
		return true
	end
	return false
end

-- Left: back from a submenu
function Keys.Left()
	local state = Keys.state
	if state and state.sub then
		state.sub, state.subIndex = nil, nil
		draw()
	end
end

-- Enter: runs the chosen entry (or opens its submenu)
function Keys.Enter()
	local state = Keys.state
	if not state then
		return
	end
	if state.sub then
		local child = state.items[state.sub].children[state.subIndex or 1]
		Keys.Close()
		ns.Menu.RunChild(child)
	elseif not Keys.Right() then
		local item = state.items[state.index]
		Keys.Close()
		ns.Menu.Run(item, state.result)
	end
end
