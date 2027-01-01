-- MapScout options: updates. Whether a line in the chat says another player
-- has a newer version of MapScout (#791, Core/Versions.lua).

local _, ns = ...
local L = ns.L

local function build(parent, anchor)
	local title = parent:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -20)
	title:SetText(L.OPTIONS_UPDATES_TITLE)
	local check = CreateFrame("CheckButton", "MapScoutOptionsNewVersion", parent, "UICheckButtonTemplate")
	check:SetSize(24, 24)
	check:SetPoint("TOPLEFT", title, "BOTTOMLEFT", -2, -8)
	local label = check:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:SetPoint("LEFT", check, "RIGHT", 4, 0)
	label:SetPoint("RIGHT", parent, "RIGHT", -16, 0)
	label:SetJustifyH("LEFT")
	label:SetText(L.OPTIONS_NEW_VERSION)
	local function value()
		return ns.db.options.newVersionNotice ~= false
	end
	check:SetScript("OnShow", function(self)
		self:SetChecked(value())
	end)
	check:SetScript("OnClick", function(self)
		ns.db.options.newVersionNotice = self:GetChecked() and true or false
	end)
	check:SetChecked(value())
	local below = CreateFrame("Frame", nil, parent)
	below:SetSize(1, 1)
	below:SetPoint("TOPLEFT", check, "BOTTOMLEFT", 2, 0)
	return below
end

ns.Options.AddSection(build)
