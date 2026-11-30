-- MapScout contributions: the window that asks the player, the first time,
-- whether they want to help (when and what to do with the answer:
-- Core/ContributeAsk.lua). It says what is kept, what is never kept and that
-- nothing leaves the computer unless the player sends it, with two buttons:
-- «Yes, help» and «Not now». Closing it (its X or Escape) is «Not now».
-- An own frame: nothing of the game is changed (no taint).

local _, ns = ...
local L = ns.L

local Ask = ns.Contribute.Ask

local WIDTH = 500
local PADDING = 18
local TOP = 36 -- below the title bar
local BUTTON_HEIGHT = 24

local frame, text
local answered = true -- the window is not waiting for an answer

local function answer(choice)
	answered = true
	frame:Hide()
	Ask.Answer(choice)
end

-- The window grows with its text (its lines depend on the font)
local function fit()
	frame:SetHeight(TOP + text:GetStringHeight() + 20 + BUTTON_HEIGHT + PADDING)
end

local function button(label, choice)
	local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	b:SetText(label)
	b:SetSize(math.max(120, b:GetFontString():GetStringWidth() + 32), BUTTON_HEIGHT)
	b:SetScript("OnClick", function()
		answer(choice)
	end)
	return b
end

local function build()
	frame = CreateFrame("Frame", "MapScoutContributeAsk", UIParent, "BasicFrameTemplateWithInset")
	frame:SetWidth(WIDTH)
	frame:SetPoint("CENTER", 0, 80)
	frame:SetFrameStrata("DIALOG")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:Hide()
	tinsert(UISpecialFrames, "MapScoutContributeAsk") -- Escape closes it

	local title = frame.TitleText
	if not title then
		title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		title:SetPoint("TOP", 0, -5)
	end
	title:SetText(L.CONTRIBUTE_ASK_TITLE)

	text = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	text:SetPoint("TOPLEFT", PADDING, -TOP)
	text:SetWidth(WIDTH - 2 * PADDING)
	text:SetJustifyH("LEFT")
	text:SetWordWrap(true)
	text:SetSpacing(3)
	text:SetText(L.CONTRIBUTE_ASK_TEXT)

	-- «Yes, help» and «Not now», side by side in the middle
	local yes = button(L.CONTRIBUTE_ASK_BUTTON_YES, "yes")
	yes:SetPoint("BOTTOMRIGHT", frame, "BOTTOM", -5, PADDING - 4)
	local later = button(L.CONTRIBUTE_ASK_BUTTON_LATER, "later")
	later:SetPoint("LEFT", yes, "RIGHT", 10, 0)

	frame:SetScript("OnHide", function()
		if not answered then -- closed without an answer: «Not now»
			answered = true
			Ask.Answer("later")
		end
	end)
end

function Ask.Show()
	if not frame then
		build()
	end
	answered = false
	fit()
	frame:Show()
	frame:Raise()
	C_Timer.After(0, fit) -- once it is drawn, the text's real lines are known
end
