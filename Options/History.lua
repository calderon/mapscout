-- MapScout options: the recent searches. What the empty search box shows
-- (UI/Suggestions.lua), and a button that clears them. They are kept per
-- character (MapScoutCharDB.history), so the button clears this one's.

local _, ns = ...
local L = ns.L

local function build(parent, anchor)
	local title = parent:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -20)
	title:SetText(L.OPTIONS_HISTORY_TITLE)
	local help = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	help:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
	help:SetPoint("RIGHT", parent, "RIGHT", -16, 0)
	help:SetJustifyH("LEFT")
	help:SetText(L.OPTIONS_HISTORY_HELP:format(ns.Waypoint.HISTORY_SIZE))

	-- beside the title, as "Restore defaults" in "What to search"
	local clear = CreateFrame("Button", "MapScoutOptionsHistoryClear", parent, "UIPanelButtonTemplate")
	clear:SetText(L.HISTORY_CLEAR)
	clear:SetSize(math.max(160, (clear:GetTextWidth() or 0) + 32), 22) -- as wide as its text needs
	clear:SetPoint("LEFT", title, "RIGHT", 16, 0)
	clear:SetScript("OnClick", function()
		ns.Waypoint.ClearHistory()
		ns.Print(L.HISTORY_CLEARED)
	end)
	return help
end

ns.Options.AddSection(build)
