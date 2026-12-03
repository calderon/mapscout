-- MapScout options: share data with MapScout. One checkbox that turns the
-- contribution mode (Core/Contribute.lua) on or off, with a paragraph on what
-- it does, in a box of its own so it stands out. On the checkbox's line, at the
-- right: a button that opens the window to send what was saved
-- (UI/ContributeWindow.lua; with nothing new, the chat says so) and one that
-- shows what was saved (UI/ContributeView.lua). Under the paragraph, in two
-- centred columns: a checkbox for the chat messages and one for the reminder
-- to send (both greyed while contributing is off). They follow
-- /ms contribute on|off, messages on|off and reminder on|off too.

local _, ns = ...
local L = ns.L

local PADDING = 14
local SPACING = 3 -- between the lines of the explanation
local CHECK = 24 -- size of the checkboxes
local GAP = 32 -- between the two columns of checkboxes
local COLUMN = 260 -- widest a column gets (its label wraps under that)

local check, messages, reminder

local function refresh()
	if not check then
		return
	end
	local on = ns.Contribute.IsOn()
	check:SetChecked(on)
	messages:SetChecked(ns.Contribute.Tells())
	reminder:SetChecked(ns.Contribute.Reminds())
	for _, box in ipairs({ messages, reminder }) do
		box.Label:SetFontObject(on and "GameFontHighlight" or "GameFontDisable")
		if on then
			box:Enable()
		else
			box:Disable()
		end
	end
end

-- A checkbox with its label at its right, wrapping in lines under its first
-- one when it doesn't fit its column
local function column(parent, name, text, onClick)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(COLUMN, CHECK)
	local box = CreateFrame("CheckButton", name, holder, "UICheckButtonTemplate")
	box:SetSize(CHECK, CHECK)
	box:SetPoint("TOPLEFT")
	box.Label = box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	box.Label:SetPoint("TOPLEFT", box, "TOPRIGHT", 4, -5) -- its first line beside the check
	box.Label:SetJustifyH("LEFT")
	box.Label:SetWordWrap(true)
	box.Label:SetText(text)
	box:SetScript("OnClick", onClick)
	box.holder = holder
	return box
end

local function button(parent, name, text, onClick)
	local b = CreateFrame("Button", name, parent, "UIPanelButtonTemplate")
	b:SetText(text)
	b:SetSize(math.max(140, (b:GetTextWidth() or 0) + 32), 22)
	b:SetScript("OnClick", onClick)
	return b
end

local function build(parent, anchor)
	local box = CreateFrame("Frame", "MapScoutOptionsContributeBox", parent)
	box:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -PADDING, -16)
	box:SetPoint("RIGHT", parent, "RIGHT", -16, 0)
	local background = box:CreateTexture(nil, "BACKGROUND")
	background:SetAllPoints()
	background:SetColorTexture(1, 0.82, 0, 0.16) -- a faint gold, as the game's titles
	local edge = box:CreateTexture(nil, "BORDER")
	edge:SetPoint("TOPLEFT")
	edge:SetPoint("BOTTOMLEFT")
	edge:SetWidth(3)
	edge:SetColorTexture(1, 0.82, 0, 0.8)

	check = CreateFrame("CheckButton", "MapScoutOptionsContribute", box, "UICheckButtonTemplate")
	check:SetSize(CHECK, CHECK)
	check:SetPoint("TOPLEFT", box, "TOPLEFT", PADDING - 2, -PADDING + 2)
	local label = check:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	label:SetPoint("LEFT", check, "RIGHT", 4, 0)
	local font, size, flags = label:GetFont()
	if font and size then
		label:SetFont(font, size + 2, flags) -- a little above the texts under it, below the titles
	end
	label:SetText(L.OPTIONS_CONTRIBUTE)
	check:SetScript("OnClick", function(self)
		ns.Contribute.Choose(self:GetChecked())
	end)

	-- the buttons at the top right, on the checkbox's line
	local view = button(box, "MapScoutOptionsContributeView", L.OPTIONS_CONTRIBUTE_VIEW, function()
		ns.Contribute.ShowSaved()
	end)
	view:SetPoint("RIGHT", box, "TOPRIGHT", -PADDING, -PADDING + 2 - CHECK / 2)
	local share = button(box, "MapScoutOptionsContributeShare", L.OPTIONS_CONTRIBUTE_SHARE, function()
		ns.Contribute.Share()
	end)
	share:SetPoint("RIGHT", view, "LEFT", -8, 0)

	local help = box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	help:SetPoint("TOPLEFT", check, "BOTTOMLEFT", 2, -8)
	-- its width from the page, which has a size from the start (the box gets its
	-- own only after the first layout, and the text was cut to one line)
	help:SetPoint("RIGHT", parent, "RIGHT", -16 - PADDING, 0)
	help:SetJustifyH("LEFT")
	help:SetWordWrap(true)
	help:SetSpacing(SPACING)
	help:SetText(L.OPTIONS_CONTRIBUTE_HELP)

	-- two columns under the explanation, centred on it
	local columns = CreateFrame("Frame", nil, box)
	columns:SetPoint("TOPLEFT", help, "BOTTOMLEFT", 0, -12)
	columns:SetPoint("TOPRIGHT", help, "BOTTOMRIGHT", 0, -12)
	columns:SetHeight(CHECK)
	messages = column(columns, "MapScoutOptionsContributeMessages", L.OPTIONS_CONTRIBUTE_MESSAGES, function(self)
		ns.Contribute.SetTells(self:GetChecked())
	end)
	messages.holder:SetPoint("TOPRIGHT", columns, "TOP", -GAP / 2, 0)
	reminder = column(columns, "MapScoutOptionsContributeReminder", L.OPTIONS_CONTRIBUTE_REMINDER, function(self)
		ns.Contribute.SetReminds(self:GetChecked())
	end)
	reminder.holder:SetPoint("TOPLEFT", columns, "TOP", GAP / 2, 0)

	-- The box grows with its texts (their lines depend on the page's width)
	local function fit()
		local width = (parent:GetWidth() or 0) - 16 - PADDING * 2
		local columnWidth = math.max(120, math.min(COLUMN, (width - GAP) / 2))
		local tallest = CHECK
		for _, b in ipairs({ messages, reminder }) do
			b.holder:SetWidth(columnWidth)
			b.Label:SetWidth(columnWidth - CHECK - 4)
			tallest = math.max(tallest, 5 + b.Label:GetStringHeight())
		end
		messages.holder:SetHeight(tallest)
		reminder.holder:SetHeight(tallest)
		columns:SetHeight(tallest)
		box:SetHeight(PADDING + CHECK + 8 + help:GetStringHeight() + 12 + tallest + PADDING)
		ns.Options.Relayout() -- the page below moves: fit the page's height
	end
	box:SetScript("OnSizeChanged", fit)
	box:SetScript("OnShow", fit)
	fit()
	C_Timer.After(0, fit) -- once the page is laid out, the text's real lines are known
	refresh()
	-- The next section lines up with the page's text, not with the box's edge
	local below = CreateFrame("Frame", nil, parent)
	below:SetSize(1, 1)
	below:SetPoint("TOPLEFT", box, "BOTTOMLEFT", PADDING, 0)
	return below
end

ns.Options.AddSection(build)
ns.Contribute.Listen(refresh)
