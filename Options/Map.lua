-- MapScout options: the map. Whether the map opens with MapScout's tab
-- chosen, over the quest log (#484; UI/SidePanel.lua), or on the quest log;
-- and whether a map opened on a quest's details (Questie's tracker...)
-- shows MapScout's window for it instead of the game's (#550,
-- UI/QuestOpen.lua).

local _, ns = ...
local L = ns.L

local function build(parent, anchor)
	local title = parent:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -20)
	title:SetText(L.OPTIONS_MAP_TITLE)
	-- a checkbox for a boolean option (true when missing: default)
	local function checkbox(name, text, key, default, anchorTo)
		local check = CreateFrame("CheckButton", name, parent, "UICheckButtonTemplate")
		check:SetSize(24, 24)
		check:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", anchorTo == title and -2 or 0, -8)
		local label = check:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		label:SetPoint("LEFT", check, "RIGHT", 4, 0)
		label:SetPoint("RIGHT", parent, "RIGHT", -16, 0)
		label:SetJustifyH("LEFT")
		label:SetText(text)
		local function value()
			local saved = ns.db.options[key]
			if saved == nil then
				return default
			end
			return saved == true
		end
		check:SetScript("OnShow", function(self)
			self:SetChecked(value())
		end)
		check:SetScript("OnClick", function(self)
			ns.db.options[key] = self:GetChecked() and true or false
		end)
		check:SetChecked(value())
		return check
	end
	local check = checkbox("MapScoutOptionsOpenOnSearch", L.OPTIONS_OPEN_ON_SEARCH, "openOnSearch", true, title)
	check = checkbox("MapScoutOptionsQuestDetails", L.OPTIONS_QUEST_DETAILS, "questDetailsInMapScout", false, check)
	local below = CreateFrame("Frame", nil, parent)
	below:SetSize(1, 1)
	below:SetPoint("TOPLEFT", check, "BOTTOMLEFT", 2, 0)
	return below
end

ns.Options.AddSection(build)
