-- MapScout options: help improve MapScout's data. One checkbox that turns the
-- contribution mode (Core/Contribute.lua) on or off, with a line on what it
-- does, in a box of its own so it stands out, and one under it for the chat
-- messages and one for the reminder to send (both greyed while contributing is
-- off), and a button that opens the window to send what was saved
-- (UI/ContributeWindow.lua; with nothing new, the chat says so) and one beside
-- it that shows what was saved (UI/ContributeView.lua). They follow
-- /ms contribute on|off, messages on|off and reminder on|off too.

local _, ns = ...
local L = ns.L

local PADDING = 14
local SPACING = 3 -- between the lines of the explanation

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
		box.Label:SetFontObject(on and "GameFontHighlightSmall" or "GameFontDisableSmall")
		if on then
			box:Enable()
		else
			box:Disable()
		end
	end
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
	check:SetSize(24, 24)
	check:SetPoint("TOPLEFT", box, "TOPLEFT", PADDING - 2, -PADDING + 2)
	local label = check:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	label:SetPoint("LEFT", check, "RIGHT", 4, 0)
	label:SetText(L.OPTIONS_CONTRIBUTE)
	check:SetScript("OnClick", function(self)
		ns.Contribute.Choose(self:GetChecked())
	end)

	local help = box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	help:SetPoint("TOPLEFT", check, "BOTTOMLEFT", 2, -4)
	-- its width from the page, which has a size from the start (the box gets its
	-- own only after the first layout, and the text was cut to one line)
	help:SetPoint("RIGHT", parent, "RIGHT", -16 - PADDING, 0)
	help:SetJustifyH("LEFT")
	help:SetWordWrap(true)
	help:SetSpacing(SPACING)
	help:SetText(L.OPTIONS_CONTRIBUTE_HELP)

	messages = CreateFrame("CheckButton", "MapScoutOptionsContributeMessages", box, "UICheckButtonTemplate")
	messages:SetSize(20, 20)
	messages:SetPoint("TOPLEFT", help, "BOTTOMLEFT", -2, -6)
	messages.Label = messages:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	messages.Label:SetPoint("LEFT", messages, "RIGHT", 4, 0)
	messages.Label:SetText(L.OPTIONS_CONTRIBUTE_MESSAGES)
	messages:SetScript("OnClick", function(self)
		ns.Contribute.SetTells(self:GetChecked())
	end)

	reminder = CreateFrame("CheckButton", "MapScoutOptionsContributeReminder", box, "UICheckButtonTemplate")
	reminder:SetSize(20, 20)
	reminder:SetPoint("TOPLEFT", messages, "BOTTOMLEFT", 0, -2)
	reminder.Label = reminder:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	reminder.Label:SetPoint("LEFT", reminder, "RIGHT", 4, 0)
	reminder.Label:SetText(L.OPTIONS_CONTRIBUTE_REMINDER)
	reminder:SetScript("OnClick", function(self)
		ns.Contribute.SetReminds(self:GetChecked())
	end)

	local share = CreateFrame("Button", "MapScoutOptionsContributeShare", box, "UIPanelButtonTemplate")
	share:SetText(L.OPTIONS_CONTRIBUTE_SHARE)
	share:SetSize(math.max(160, share:GetFontString():GetStringWidth() + 32), 22)
	share:SetPoint("TOPLEFT", reminder, "BOTTOMLEFT", 2, -8)
	share:SetScript("OnClick", function()
		ns.Contribute.Share()
	end)

	local view = CreateFrame("Button", "MapScoutOptionsContributeView", box, "UIPanelButtonTemplate")
	view:SetText(L.OPTIONS_CONTRIBUTE_VIEW)
	view:SetSize(math.max(160, view:GetFontString():GetStringWidth() + 32), 22)
	view:SetPoint("LEFT", share, "RIGHT", 8, 0)
	view:SetScript("OnClick", function()
		ns.Contribute.ShowSaved()
	end)

	-- The box grows with the explanation (its lines depend on the page's width)
	local function fit()
		box:SetHeight(PADDING + 24 + 4 + help:GetStringHeight() + 6 + 20 + 2 + 20 + 8 + 22 + PADDING)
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
