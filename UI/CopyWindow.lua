-- MapScout copy window: a text to copy and the address of a page where to
-- paste it (addons can't reach the internet, nor open a web page). Generic:
-- the contributions export (UI/ContributeWindow.lua) and the problem report
-- use it.
--   ns.CopyWindow.Open({
--     title = "...",        the window's title
--     intro = "...",        what it is and what to do (may have line breaks)
--     groups = { { label, count, lines = { "..." } } }, optional (#645): a row
--                           each, its count on the right; a click unfolds its
--                           lines (the first SHOWN, then "... and N more")
--     after = "...",        optional: a text under the groups
--     text = "...",         the text to copy
--     addressLabel = "...", what the address is
--     address = "https://...", optional: without it, the text fills its place
--     confirm = { label = "...", onClick = fn }, optional: a button that
--                           closes the window after fn (closing does not call it)
--   })
-- Both the text and the address are selected when clicked, ready for Ctrl+C
-- (Cmd+C on Mac); typing in them does not change them. Escape closes it.

local _, ns = ...
local L = ns.L

local CopyWindow = {}
ns.CopyWindow = CopyWindow

local WIDTH, HEIGHT = 560, 480
local GROUPS_HEIGHT = 140 -- more room for a window with groups
local PADDING = 16
local ROW = 20 -- a group's row
local LINE_INDENT = 22
CopyWindow.SHOWN = 10 -- a group's lines, then "... and N more"
CopyWindow.MAX_GROUPS_HEIGHT = 220 -- the groups scroll past this

local frame, current

-- An edit box that can't be changed, and selects everything when clicked
local function readOnly(box, getText)
	box:SetAutoFocus(false)
	box:SetScript("OnTextChanged", function(self, userInput)
		if userInput then
			self:SetText(getText())
			self:HighlightText()
		end
	end)
	box:SetScript("OnEditFocusGained", function(self)
		self:HighlightText()
	end)
	box:SetScript("OnMouseUp", function(self)
		self:HighlightText()
	end)
	box:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
		frame:Hide()
	end)
end

local function build()
	frame = CreateFrame("Frame", "MapScoutCopyWindow", UIParent, "BasicFrameTemplateWithInset")
	frame:SetSize(WIDTH, HEIGHT)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("DIALOG")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:Hide()
	tinsert(UISpecialFrames, "MapScoutCopyWindow") -- Escape closes it

	local title = frame.TitleText
	if not title then
		title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		title:SetPoint("TOP", 0, -5)
	end
	frame.Title = title

	local intro = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	intro:SetPoint("TOPLEFT", PADDING, -34)
	intro:SetPoint("RIGHT", -PADDING, 0)
	intro:SetJustifyH("LEFT")
	intro:SetWordWrap(true)
	intro:SetSpacing(3)
	frame.Intro = intro

	-- The groups (#645): rows in a scroll area under the intro, then "after"
	local groupScroll = CreateFrame("ScrollFrame", "MapScoutCopyWindowGroups", frame, "UIPanelScrollFrameTemplate")
	groupScroll:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, -8)
	groupScroll:SetPoint("RIGHT", frame, "RIGHT", -PADDING - 22, 0)
	groupScroll:SetHeight(1)
	local groupList = CreateFrame("Frame", nil, groupScroll)
	groupList:SetSize(WIDTH - 2 * PADDING - 26, 1)
	groupScroll:SetScrollChild(groupList)
	frame.GroupScroll, frame.GroupList = groupScroll, groupList
	frame.rows, frame.lines = {}, {}

	local after = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	after:SetPoint("TOPLEFT", groupScroll, "BOTTOMLEFT", 0, -8)
	after:SetPoint("RIGHT", -PADDING, 0)
	after:SetJustifyH("LEFT")
	after:SetWordWrap(true)
	after:SetSpacing(3)
	frame.After = after

	-- Bottom up: the buttons, the address, and the text fills what is left
	local close = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	close:SetSize(120, 24)
	close:SetPoint("BOTTOMRIGHT", -PADDING, PADDING - 4)
	close:SetText(L.COPY_CLOSE)
	close:SetScript("OnClick", function()
		frame:Hide()
	end)

	local confirm = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	confirm:SetSize(180, 24)
	confirm:SetPoint("RIGHT", close, "LEFT", -8, 0)
	confirm:SetScript("OnClick", function()
		local spec = current
		frame:Hide()
		if spec and spec.confirm and spec.confirm.onClick then
			spec.confirm.onClick()
		end
	end)
	frame.Confirm = confirm

	local address = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
	address:SetHeight(22)
	address:SetPoint("BOTTOMLEFT", PADDING + 6, PADDING + 30)
	address:SetPoint("RIGHT", -PADDING, 0)
	address:SetFontObject("ChatFontNormal")
	readOnly(address, function()
		return current and current.address or ""
	end)
	frame.Address = address

	local addressLabel = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	addressLabel:SetPoint("BOTTOMLEFT", address, "TOPLEFT", -6, 4)
	addressLabel:SetPoint("RIGHT", -PADDING, 0)
	addressLabel:SetJustifyH("LEFT")
	frame.AddressLabel = addressLabel

	local back = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
	back:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", -4, -10)
	back:SetColorTexture(0, 0, 0, 0.5)
	frame.Back = back

	local scroll = CreateFrame("ScrollFrame", "MapScoutCopyWindowScroll", frame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", back, "TOPLEFT", 6, -6)
	scroll:SetPoint("BOTTOMRIGHT", back, "BOTTOMRIGHT", -26, 6)

	local text = CreateFrame("EditBox", nil, scroll)
	text:SetMultiLine(true)
	text:SetMaxLetters(0)
	text:SetFontObject("ChatFontNormal")
	text:SetWidth(WIDTH - 2 * PADDING - 40)
	readOnly(text, function()
		return current and current.text or ""
	end)
	scroll:SetScrollChild(text)
	-- a click anywhere on the dark area selects the text
	scroll:EnableMouse(true)
	scroll:SetScript("OnMouseUp", function()
		text:SetFocus()
		text:HighlightText()
	end)
	frame.Text = text
	frame.Scroll = scroll

	frame:SetScript("OnHide", function()
		text:ClearFocus()
		address:ClearFocus()
		current = nil
	end)
end

-- A group's row: a button with a +/- sign, its label and its count
local function row(i)
	local button = frame.rows[i]
	if not button then
		button = CreateFrame("Button", nil, frame.GroupList)
		button:SetHeight(ROW)
		button:SetPoint("RIGHT", frame.GroupList, "RIGHT", 0, 0)
		local glow = button:CreateTexture(nil, "HIGHLIGHT")
		glow:SetAllPoints()
		glow:SetColorTexture(1, 0.82, 0, 0.12)
		button.Sign = button:CreateTexture(nil, "ARTWORK")
		button.Sign:SetSize(14, 14)
		button.Sign:SetPoint("LEFT", 2, 0)
		button.Label = button:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		button.Label:SetPoint("LEFT", button.Sign, "RIGHT", 6, 0)
		button.Label:SetJustifyH("LEFT")
		button.Count = button:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		button.Count:SetPoint("RIGHT", -4, 0)
		button.Count:SetJustifyH("RIGHT")
		button.Label:SetPoint("RIGHT", button.Count, "LEFT", -8, 0)
		local rule = button:CreateTexture(nil, "BACKGROUND")
		rule:SetPoint("BOTTOMLEFT", 0, 0)
		rule:SetPoint("BOTTOMRIGHT", 0, 0)
		rule:SetHeight(1)
		rule:SetColorTexture(1, 0.82, 0, 0.15)
		button:SetScript("OnClick", function(self)
			frame.open[self.index] = not frame.open[self.index] or nil
			CopyWindow.LayoutGroups()
		end)
		frame.rows[i] = button
	end
	return button
end

-- A line under an unfolded row
local function line(i)
	local text = frame.lines[i]
	if not text then
		text = frame.GroupList:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		text:SetJustifyH("LEFT")
		text:SetWordWrap(false)
		text:SetTextColor(0.8, 0.8, 0.8)
		frame.lines[i] = text
	end
	return text
end

-- What a group shows unfolded: its first SHOWN lines, then "... and N more"
function CopyWindow.GroupLines(group)
	local lines = {}
	for i, text in ipairs(group.lines or {}) do
		if i > CopyWindow.SHOWN then
			lines[#lines + 1] = L.RESULTS_MORE_SOURCES:format(#group.lines - CopyWindow.SHOWN)
			break
		end
		lines[#lines + 1] = text
	end
	return lines
end

-- Lays the groups out, the unfolded ones with their lines; the area grows up
-- to MAX_GROUPS_HEIGHT, then scrolls
function CopyWindow.LayoutGroups()
	local groups = current and current.groups or {}
	local y, r, l = 0, 0, 0
	for i, group in ipairs(groups) do
		r = r + 1
		local button = row(r)
		button.index = i
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", frame.GroupList, "TOPLEFT", 0, -y)
		button:SetPoint("RIGHT", frame.GroupList, "RIGHT", 0, 0)
		button.Label:SetText(group.label or "")
		button.Count:SetText(group.count or #(group.lines or {}))
		button.Sign:SetTexture(frame.open[i] and "Interface\\Buttons\\UI-MinusButton-Up"
			or "Interface\\Buttons\\UI-PlusButton-Up")
		button:Show()
		y = y + ROW
		if frame.open[i] then
			for _, text in ipairs(CopyWindow.GroupLines(group)) do
				l = l + 1
				local fs = line(l)
				fs:ClearAllPoints()
				fs:SetPoint("TOPLEFT", frame.GroupList, "TOPLEFT", LINE_INDENT, -y - 2)
				fs:SetPoint("RIGHT", frame.GroupList, "RIGHT", -4, 0)
				fs:SetText(text)
				fs:Show()
				y = y + 16
			end
			y = y + 4
		end
	end
	for i = r + 1, #frame.rows do
		frame.rows[i]:Hide()
	end
	for i = l + 1, #frame.lines do
		frame.lines[i]:Hide()
	end
	frame.GroupList:SetHeight(math.max(y, 1))
	frame.GroupScroll:SetHeight(math.max(math.min(y, CopyWindow.MAX_GROUPS_HEIGHT), 1))
	frame.GroupScroll:SetShown(#groups > 0)
	-- its scroll bar only when the groups don't fit; else the rows reach the edge
	local fits = y <= CopyWindow.MAX_GROUPS_HEIGHT
	local bar = frame.GroupScroll.ScrollBar or _G["MapScoutCopyWindowGroupsScrollBar"]
	if bar then
		bar:SetShown(not fits)
	end
	if fits then
		frame.GroupScroll:SetVerticalScroll(0)
	end
	frame.GroupScroll:SetPoint("RIGHT", frame, "RIGHT", fits and -PADDING or -PADDING - 22, 0)
	frame.GroupList:SetWidth(WIDTH - 2 * PADDING - (fits and 0 or 26))
end

function CopyWindow.Open(spec)
	if not frame then
		build()
	end
	current = spec
	frame.open = {}
	frame:SetHeight(spec.groups and HEIGHT + GROUPS_HEIGHT or HEIGHT)
	frame.Title:SetText(spec.title or "MapScout")
	frame.Intro:SetText(spec.intro or "")
	CopyWindow.LayoutGroups()
	frame.GroupScroll:SetVerticalScroll(0)
	frame.After:SetText(spec.after or "")
	frame.After:SetShown(spec.after ~= nil)
	-- the text starts under the last of intro, groups and "after"
	local above = spec.after and frame.After or (spec.groups and frame.GroupScroll) or frame.Intro
	frame.AddressLabel:SetText(spec.addressLabel or "")
	frame.Address:SetText(spec.address or "")
	frame.Address:SetCursorPosition(0)
	-- without an address, the text reaches down to the buttons
	frame.Back:ClearAllPoints()
	frame.Back:SetPoint("TOPLEFT", above, "BOTTOMLEFT", -4, -10)
	if spec.address then
		frame.Address:Show()
		frame.AddressLabel:Show()
		frame.Back:SetPoint("BOTTOMRIGHT", frame.AddressLabel, "TOPRIGHT", 4, 12)
	else
		frame.Address:Hide()
		frame.AddressLabel:Hide()
		frame.Back:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PADDING + 4, PADDING + 30)
	end
	frame.Text:SetText(spec.text or "")
	frame.Text:SetCursorPosition(0)
	frame.Scroll:SetVerticalScroll(0)
	if spec.confirm then
		frame.Confirm:SetText(spec.confirm.label)
		frame.Confirm:Show()
	else
		frame.Confirm:Hide()
	end
	frame:Show()
	frame:Raise()
	frame.Text:SetFocus()
	frame.Text:HighlightText()
end

function CopyWindow.Close()
	if frame then
		frame:Hide()
	end
end

function CopyWindow.IsShown()
	return frame and frame:IsShown() or false
end
