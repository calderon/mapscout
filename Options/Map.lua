-- MapScout options: the map. Whether the map opens with MapScout's tab
-- chosen, over the quest log (#484; UI/SidePanel.lua), or on the quest log.

local _, ns = ...
local L = ns.L

local function build(parent, anchor)
	local title = parent:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -20)
	title:SetText(L.OPTIONS_MAP_TITLE)
	local check = CreateFrame("CheckButton", "MapScoutOptionsOpenOnSearch", parent, "UICheckButtonTemplate")
	check:SetSize(24, 24)
	check:SetPoint("TOPLEFT", title, "BOTTOMLEFT", -2, -8)
	local label = check:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:SetPoint("LEFT", check, "RIGHT", 4, 0)
	label:SetPoint("RIGHT", parent, "RIGHT", -16, 0)
	label:SetJustifyH("LEFT")
	label:SetText(L.OPTIONS_OPEN_ON_SEARCH)
	check:SetScript("OnShow", function(self)
		self:SetChecked(ns.db.options.openOnSearch ~= false)
	end)
	check:SetScript("OnClick", function(self)
		ns.db.options.openOnSearch = self:GetChecked() and true or false
	end)
	check:SetChecked(ns.db.options.openOnSearch ~= false)
	local below = CreateFrame("Frame", nil, parent)
	below:SetSize(1, 1)
	below:SetPoint("TOPLEFT", check, "BOTTOMLEFT", 2, 0)
	return below
end

ns.Options.AddSection(build)
