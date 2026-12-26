-- MapScout: a quest's details in MapScout's side panel (UI/SidePanel.lua,
-- under the search box; it takes the results' place, and "Back" brings them
-- back), drawn with the art of the game's quest details: parchment, frame, the bar with "Back", the title and
-- headers in the quest fonts, and the "Rewards" banner with the items in
-- their frames. What it shows comes from Core/QuestInfo.lua; item names,
-- icons and qualities from the game by ID (an item the client hasn't loaded
-- yet is asked for, and the panel fills it in when it arrives).
--   ns.QuestWindow.Open(info)   info from ns.QuestInfo.Get
-- Only our own frames. "Back", Escape or closing the map close it.
-- Nothing is built until the first time it opens, and nothing listens to
-- events while it is closed.

local _, ns = ...
local L = ns.L

local QuestWindow = {}
ns.QuestWindow = QuestWindow

QuestWindow.LEVEL = 2 -- over the side panel (0), under the results list (5) and the @ suggestions (8)

-- Sizes and art of the game's quest details (Forever, read with a probe)
local WIDTH, HEIGHT = 308, 456
local TEXT_WIDTH = 285
local ITEM_WIDTH, ITEM_SIZE, ITEM_GAP = 134, 30, 8
local INK = { 0.18, 0.12, 0.06 } -- text on the parchment
local HEADER_INK = { 0, 0, 0 }
local REWARD_INK = { 0.90, 0.79, 0.67 } -- text on the rewards banner
local NOTE_INK = { 0.35, 0.3, 0.25 }
local DONE_INK = { 0.45, 0.42, 0.38 } -- an objective already done
local GOOD_INK = { 0.08, 0.38, 0.05 } -- a reputation the character has (#668)
local BAD_INK = { 0.62, 0.08, 0.04 } -- one they don't have yet
local ART = {
	background = "QuestDetailsBackgrounds",
	border = "QuestLog-frame",
	filigree = "QuestLog-frame-filigree",
	topBar = "QuestLog-reward-top-frame",
	rewardsTop = "QuestLog-reward-header-top",
	rewardsTile = "QuestLog-reward-tile-vertical",
	itemFrame = "QuestItemBorder",
	questIcon = "QuestNormal", -- the "!" of a quest you can take
	readyIcon = "QuestTurnin", -- the "?" of one ready to hand in
}
local QUEST_ICON = 40 -- the header's quest icon, as an item's on its card
local AVAILABLE_ICON = "Interface\\GossipFrame\\AvailableQuestIcon"
local ACTIVE_ICON = "Interface\\GossipFrame\\ActiveQuestIcon"
local ICON_BORDER = 651080 -- the item's quality border
local XP_ICON = 894556
local MONEY_ICON = 133784
local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

QuestWindow.PAGE_RIGHT = 1 -- the page's gap to the card's right edge (its bar lies over it)
QuestWindow.TEXT_SHARE = 0.66 -- of the page the text's box takes when there are rewards under it
QuestWindow.WHEEL_STEP = 30 -- pixels per notch of the wheel

-- The wheel over the page: down, the text's box first and then the page
-- (the rewards come up); up, the page first and then the text (as the
-- game's quest details). Pure but for the two frames' scroll.
function QuestWindow.Wheel(text, page, delta)
	local step = QuestWindow.WHEEL_STEP
	local inner, innerMax = text:GetVerticalScroll() or 0, text:GetVerticalScrollRange() or 0
	local outer, outerMax = page:GetVerticalScroll() or 0, page:GetVerticalScrollRange() or 0
	if delta < 0 then
		if inner < innerMax then
			text:SetVerticalScroll(math.min(innerMax, inner + step))
		elseif outer < outerMax then
			page:SetVerticalScroll(math.min(outerMax, outer + step))
		end
	elseif outer > 0 then
		page:SetVerticalScroll(math.max(0, outer - step))
	elseif inner > 0 then
		text:SetVerticalScroll(math.max(0, inner - step))
	end
end

QuestWindow.WATCH_EVENTS = { "QUEST_WATCH_LIST_CHANGED" } -- the quests tracked changed
local panel, current, currentResult
local clickable -- defined below
-- How a quest of a chain is marked (#605): the game's icon, and its name on
-- hover
QuestWindow.CHAIN_STATES = {
	done = { icon = "Interface\\RaidFrame\\ReadyCheck-Ready", text = "QUEST_WINDOW_CHAIN_DONE" },
	log = { icon = "Interface\\GossipFrame\\ActiveQuestIcon", text = "QUEST_WINDOW_CHAIN_LOG" },
	todo = { icon = "Interface\\RaidFrame\\ReadyCheck-NotReady", text = "QUEST_WINDOW_CHAIN_TODO" }, -- #667
}
local lines, items = {}, {} -- reused widgets: font strings and item buttons
local waiting = false -- some item's name had not loaded

local function hasAtlas(name)
	return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

local function texture(parent, layer, atlas, sublevel)
	local tex = parent:CreateTexture(nil, layer, nil, sublevel or 0)
	if hasAtlas(atlas) then
		tex:SetAtlas(atlas)
	else
		tex:Hide() -- an older client: the plain panel is still readable
	end
	return tex
end

local function setFont(text, font, fallback)
	text:SetFontObject(rawget(_G, font) or fallback) -- fallback: a font's name
end

-- The game's data of an item: name, icon, quality (name nil when not loaded)
local function itemData(itemID)
	local item = C_Item
	local function ask(field)
		local fn = item and item[field]
		if not fn then
			return nil
		end
		local ok, value = pcall(fn, itemID)
		return ok and value or nil
	end
	local name = ask("GetItemNameByID")
	if not name and item and item.RequestLoadItemDataByID then
		pcall(item.RequestLoadItemDataByID, itemID)
	end
	return name, ask("GetItemIconByID") or UNKNOWN_ICON, ask("GetItemQualityByID")
end

local function qualityColor(quality)
	local colors = rawget(_G, "ITEM_QUALITY_COLORS")
	local color = quality and colors and colors[quality]
	if not color then
		return 1, 1, 1
	end
	return color.r, color.g, color.b
end

-- Layout ---------------------------------------------------------------------

local layout -- { parent, y, nLines, nItems }

local function line(parent, text, font, color, gap, width, x)
	layout.nLines = layout.nLines + 1
	local fs = lines[layout.nLines]
	if not fs then
		fs = panel:CreateFontString(nil, "ARTWORK")
		fs:SetJustifyH("LEFT")
		fs:SetWordWrap(true)
		lines[layout.nLines] = fs
	end
	fs:SetParent(parent)
	fs:SetDrawLayer("ARTWORK")
	setFont(fs, font, "GameFontHighlight")
	fs:SetTextColor(color[1], color[2], color[3])
	fs:SetWidth(width or TEXT_WIDTH)
	fs:ClearAllPoints()
	layout.y = layout.y - (gap or 5)
	fs:SetPoint("TOPLEFT", x or 5, layout.y)
	fs:SetText(text)
	fs:Show()
	layout.y = layout.y - fs:GetStringHeight()
	return fs
end

-- A line a click acts on (who gives the quest): it searches for that name,
-- and the card closes, as on the other cards (UI/ResultDetails.lua); with a
-- questID (a quest of its chain), it opens that quest's card instead
local clicks = {}
clickable = function(fs, name, questID, here, tip)
	layout.nClicks = layout.nClicks + 1
	local button = clicks[layout.nClicks]
	if not button then
		button = CreateFrame("Button", nil, panel.Content)
		local glow = button:CreateTexture(nil, "HIGHLIGHT")
		glow:SetAllPoints()
		glow:SetColorTexture(0.55, 0.35, 0.1, 0.18)
		button.Glow = glow
		local band = button:CreateTexture(nil, "BACKGROUND")
		band:SetAllPoints()
		band:SetColorTexture(0.55, 0.35, 0.1, 0.14)
		band:Hide()
		button.Band = band
		button:SetScript("OnClick", function(self)
			if self.quest then -- a quest of its chain: its card, "Back" returns here (#605)
				if not self.here then
					QuestWindow.OpenQuest(self.quest)
				end
				return
			end
			QuestWindow.Close()
			if ns.Results and ns.Results.UseSuggestion then
				ns.Results.UseSuggestion({ text = self.search })
			end
		end)
		button:SetScript("OnEnter", function(self)
			if self.quest then -- its glow says it opens; the tip, what its icon means
				if self.tip then
					GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
					GameTooltip:SetText(self.tip, 1, 1, 1)
					GameTooltip:Show()
				end
				return
			end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(L.DETAILS_SEARCH_HINT, 1, 1, 1)
			GameTooltip:Show()
		end)
		button:SetScript("OnLeave", function()
			GameTooltip:Hide()
		end)
		clicks[layout.nClicks] = button
	end
	button.search, button.quest, button.here, button.tip = name, questID, here, tip
	button.Glow:SetShown(not here) -- the quest shown: nothing to open
	button.Band:SetShown(here == true) -- it stands out instead
	button:ClearAllPoints()
	button:SetPoint("TOPLEFT", fs, "TOPLEFT", -4, 2)
	button:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", 4, -2)
	button:Show()
end

local function itemButton(index)
	local button = items[index]
	if button then
		return button
	end
	button = CreateFrame("Button", nil, panel)
	button:SetSize(ITEM_WIDTH, ITEM_SIZE)
	button.Icon = button:CreateTexture(nil, "BACKGROUND")
	button.Icon:SetSize(ITEM_SIZE, ITEM_SIZE)
	button.Icon:SetPoint("TOPLEFT")
	button.IconBorder = button:CreateTexture(nil, "OVERLAY", nil, 1)
	button.IconBorder:SetAllPoints(button.Icon)
	button.IconBorder:SetTexture(ICON_BORDER)
	button.NameFrame = texture(button, "BACKGROUND", ART.itemFrame)
	button.NameFrame:SetSize(ITEM_WIDTH - ITEM_SIZE - 2, ITEM_SIZE)
	button.NameFrame:SetPoint("LEFT", button.Icon, "RIGHT", 2, 0)
	button.Name = button:CreateFontString(nil, "ARTWORK")
	button.Name:SetSize(ITEM_WIDTH - ITEM_SIZE - 12, ITEM_SIZE + 6)
	button.Name:SetPoint("LEFT", button.NameFrame, "LEFT", 4, 0)
	button.Name:SetJustifyH("LEFT")
	button.Name:SetWordWrap(true)
	button.Count = button:CreateFontString(nil, "OVERLAY")
	setFont(button.Count, "NumberFontNormalSmall", "NumberFontNormal")
	button.Count:SetPoint("BOTTOMRIGHT", button.Icon, "BOTTOMRIGHT", 0, 1)
	button:SetScript("OnEnter", function(self)
		if not self.itemID then
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if GameTooltip.SetItemByID then
			GameTooltip:SetItemByID(self.itemID)
		end
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	items[index] = button
	return button
end

-- One reward in the grid: an item ({ id, count }), or XP or money ({ icon, text, font })
local function reward(parent, each, column)
	layout.nItems = layout.nItems + 1
	local button = itemButton(layout.nItems)
	button:SetParent(parent)
	button.itemID = each.id
	if each.id then
		local name, icon, quality = itemData(each.id)
		if not name then
			waiting = true
		end
		button.Icon:SetTexture(icon)
		setFont(button.Name, "GameFontHighlightSmall", "GameFontHighlightSmall")
		button.Name:SetText(name or L.QUEST_WINDOW_LOADING)
		button.Name:SetTextColor(qualityColor(quality))
		if quality and quality >= 2 then
			button.IconBorder:SetVertexColor(qualityColor(quality))
		else
			button.IconBorder:SetVertexColor(0.66, 0.66, 0.66) -- as the game: grey for common items
		end
		button.IconBorder:Show()
		button.Count:SetText(each.count and each.count > 1 and each.count or "")
	else
		button.Icon:SetTexture(each.icon)
		setFont(button.Name, each.font, "GameFontHighlight")
		button.Name:SetText(each.text)
		button.Name:SetTextColor(1, 1, 1)
		button.IconBorder:Hide()
		button.Count:SetText("")
	end
	button:ClearAllPoints()
	button:SetPoint("TOPLEFT", 10 + column * (ITEM_WIDTH + ITEM_GAP), layout.y)
	button:Show()
end

local function grid(parent, list)
	layout.y = layout.y - 5
	for i, each in ipairs(list) do
		local column = (i - 1) % 2
		reward(parent, each, column)
		if column == 1 or i == #list then
			layout.y = layout.y - ITEM_SIZE - (i == #list and 0 or 5)
		end
	end
end

-- The rewards banner (in the scroll, under the text); its height, or 0 without rewards
local function rewards(info)
	local frame = panel.Rewards
	local also, big = {}, rawget(_G, "BreakUpLargeNumbers")
	for _, each in ipairs(info.rewards) do
		also[#also + 1] = each
	end
	if info.xp and info.xp > 0 then
		also[#also + 1] = { icon = XP_ICON, text = big and big(info.xp) or tostring(info.xp),
			font = "NumberFontNormal" }
	end
	if info.money and info.money > 0 and ns.Items and ns.Items.Money then
		also[#also + 1] = { icon = MONEY_ICON, text = ns.Items.Money(info.money), font = "GameFontHighlight" }
	end
	if #info.choices == 0 and #also == 0 then
		frame:Hide()
		return 0
	end
	layout.y = -54 -- under the banner's heading piece (55 high), not on it
	if #info.choices > 0 then
		line(frame, L.QUEST_WINDOW_CHOOSE, "QuestMapRewardsFont", REWARD_INK, 0, 265, 10)
		grid(frame, info.choices)
	end
	if #also > 0 then
		line(frame, #info.choices > 0 and L.QUEST_WINDOW_ALSO or L.QUEST_WINDOW_RECEIVE, "QuestMapRewardsFont",
			REWARD_INK, #info.choices > 0 and 5 or 0, 265, 10)
		grid(frame, also)
	end
	local height = math.max(124, -layout.y + 18)
	frame:SetHeight(height)
	frame:Show()
	return height
end

local function render(info)
	local who = ns.QuestInfo.Player()
	local function fill(text)
		return ns.QuestInfo.Fill(text, who)
	end
	layout = { y = 0, nLines = 0, nItems = 0, nClicks = 0 }
	waiting = false

	-- the result's actions at the bottom (UI/CardActions.lua); the rewards
	-- scroll with the text, under it (#553: the text gets the room, as in the
	-- game's panel)
	local buttons = ns.CardActions and ns.CardActions.Layout(panel, QuestWindow.Target(info, currentResult)) or 0
	local below = buttons > 0 and buttons - 4 or 0
	local content = panel.Content
	layout.y = -5
	-- the header, as the other cards (UI/ResultDetails.lua): its icon, the
	-- title and its level beside it
	local icon = panel.Icon
	icon:ClearAllPoints()
	icon:SetPoint("TOPLEFT", content, "TOPLEFT", 5, -5)
	-- the "!" of a quest to do; the "?" of one of your log ready to hand in
	local ready = info.fromLog and #info.objectives > 0
	for _, objective in ipairs(info.objectives) do
		ready = ready and objective.done == true
	end
	-- as the results list draws it: the game's "!" in its difficulty color
	-- for the character's level (green: easy)
	-- the game's sharp atlas when there is one (its small texture blurs this big),
	-- greyed so the color shows as in the list
	local atlas = ready and ART.readyIcon or ART.questIcon
	if hasAtlas(atlas) then
		icon:SetAtlas(atlas)
	else
		icon:SetTexture(ready and ACTIVE_ICON or AVAILABLE_ICON)
	end
	local tint = not ready and info.level and UnitLevel and ns.QuestDifficultyColor(ns.QuestDifficulty(info.level,
		info.requiredLevel, UnitLevel("player") or 1, ns.QuestTrivialGap()))
	icon:SetDesaturated(tint ~= nil)
	icon:SetVertexColor(tint and tint.r or 1, tint and tint.g or 1, tint and tint.b or 1)
	icon:Show()
	local x, width = 5 + QUEST_ICON + 8, TEXT_WIDTH - QUEST_ICON - 8
	line(content, info.title, "QuestTitleFont", HEADER_INK, 5, width, x)
	if info.level then
		local level = L.QUEST_WINDOW_LEVEL:format(info.level)
		if info.elite then
			level = level .. " · " .. L.QUEST_WINDOW_ELITE
		end
		if info.requiredLevel and info.requiredLevel ~= info.level then
			level = level .. " · " .. L.QUEST_WINDOW_REQUIRED:format(info.requiredLevel)
		end
		line(content, level, "QuestFontNormalSmall", INK, 3, width, x)
	end
	-- the reputation it needs (#668): green when the character has it, else red with theirs
	local reputation = info.reputation
	if reputation then
		local text = (reputation.has or not reputation.mine)
			and L.QUEST_WINDOW_REPUTATION:format(reputation.need, reputation.faction)
			or L.QUEST_WINDOW_REPUTATION_MINE:format(reputation.need, reputation.mine, reputation.faction)
		line(content, text, "QuestFontNormalSmall", reputation.has and GOOD_INK or BAD_INK, 3, width, x)
	end
	-- how long it usually takes and whether players die on it (#678): from
	-- what players recorded, only with enough of them
	local timeText, dangerText = ns.QuestInfo.PlayLines(info.play)
	if timeText then
		line(content, timeText, "QuestFontNormalSmall", INK, 3, width, x)
	end
	if dangerText then
		line(content, dangerText, "QuestFontNormalSmall", BAD_INK, 3, width, x)
	end
	layout.y = math.min(layout.y, -5 - QUEST_ICON)
	-- who gives it and who takes it back: a click searches for them
	local first = true
	for _, list in ipairs({ { info.givers, L.QUEST_WINDOW_GIVER }, { info.enders, L.QUEST_WINDOW_ENDER } }) do
		for _, person in ipairs(list[1] or {}) do
			local fs = line(content, list[2]:format(person.name), "QuestFont", INK, first and 12 or 3)
			clickable(fs, person.name)
			first = false
		end
	end
	if not info.known then
		line(content, L.QUEST_WINDOW_NO_DATA, "QuestFont", INK, 14)
	end
	local objectives = {}
	for _, objective in ipairs(info.objectives) do
		if objective.text then
			objectives[#objectives + 1] = objective
		end
	end
	if info.objective or #objectives > 0 then
		line(content, L.QUEST_WINDOW_OBJECTIVES, "QuestTitleFont", HEADER_INK, 14)
	end
	if info.objective then
		line(content, fill(info.objective), "QuestFont", INK, 5)
	end
	for i, objective in ipairs(objectives) do
		local amount = objective.amount and objective.amount > 1 and (": " .. objective.amount) or ""
		line(content, fill(objective.text) .. amount, "QuestFontNormalSmall", objective.done and DONE_INK or INK,
			i == 1 and (info.objective and 10 or 5) or 2)
	end
	if info.text then
		line(content, L.QUEST_WINDOW_DESCRIPTION, "QuestTitleFont", HEADER_INK, 18)
		line(content, fill(info.text), "QuestFont", INK, 5)
	end
	-- its chain (#605): the quests in order in the text's ink (colored text
	-- hardly showed on the parchment), this one in black on a soft band; done
	-- and in the log with the game's icon, said in words on hover; a click on
	-- another opens its card
	if info.chain then
		line(content, L.QUEST_WINDOW_CHAIN, "QuestTitleFont", HEADER_INK, 18)
		for i, step in ipairs(info.chain) do
			for j, quest in ipairs(step) do
				local state = QuestWindow.CHAIN_STATES[quest.state]
				local text = ("%d. %s"):format(i, quest.title)
				if state then
					text = ("%s |T%s:16:16|t"):format(text, state.icon)
				end
				local fs = line(content, text, "QuestFont", quest.current and HEADER_INK or INK, i == 1 and j == 1 and 5 or 3)
				clickable(fs, nil, quest.id, quest.current, state and L[state.text])
			end
		end
	end
	-- where its data comes from: the last line of the parchment, small and
	-- soft, in the text's own color
	local origin = ns.OriginText({ origin = info.origins })
	if origin then
		line(content, L.PREVIEW_ORIGIN:format(origin), "QuestFontNormalSmall", NOTE_INK, 14)
	end
	panel.Origin:Hide()
	local textHeight = -layout.y + 10
	for i = layout.nLines + 1, #lines do
		lines[i]:Hide()
	end
	for i = layout.nItems + 1, #items do
		items[i]:Hide()
	end
	for i = layout.nClicks + 1, #clicks do
		clicks[i]:Hide()
	end

	-- the page: the text's box, then the rewards; as the game's quest
	-- details, the text keeps most of the room and the rewards start under
	-- it (#553); the wheel scrolls the text first, then the page. The page
	-- stops over the buttons, which stand on a grey strip (UI/CardActions.lua).
	local page, scroll, pageContent = panel.Page, panel.Scroll, panel.PageContent
	content:SetHeight(math.max(1, textHeight))
	local banner = panel.Rewards
	banner:SetParent(pageContent)
	local rewardsHeight = rewards(info)
	local reserve = 0
	local bottom = below > 0 and below + 4 or 8
	page:ClearAllPoints()
	page:SetPoint("TOPLEFT", 5, -43)
	-- to the card's right edge, so the rewards' banner reaches it; its bar
	-- lies over the page's right side (the text's box leaves it room)
	page:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -QuestWindow.PAGE_RIGHT, bottom)
	if page.ScrollBar then -- over the page, never over the buttons
		local barX, barY = (panel.thinBar and 6 or -4) - (15 - QuestWindow.PAGE_RIGHT), panel.thinBar and 0 or 16
		page.ScrollBar:ClearAllPoints()
		page.ScrollBar:SetPoint("TOPLEFT", page, "TOPRIGHT", barX, -barY)
		page.ScrollBar:SetPoint("BOTTOMLEFT", page, "BOTTOMRIGHT", barX, barY)
	end
	local visible = page:GetHeight() or 0
	if visible <= 0 then -- not laid out yet (the first time): from the panel's own height
		visible = (panel:GetHeight() or 0) - 43 - bottom
	end
	local room = visible - reserve -- what the buttons leave of the page
	local box = textHeight
	if room > 0 then
		if rewardsHeight > 0 and textHeight + 8 + rewardsHeight > room then
			-- not all fits: the text keeps its share, or all the room the rewards leave if more
			box = math.min(textHeight, math.max(math.floor(room * QuestWindow.TEXT_SHARE), room - 8 - rewardsHeight))
		else
			box = math.min(textHeight, room) -- all fits (or no rewards): no scrolling inside
		end
	end
	box = math.max(1, box)
	scroll:ClearAllPoints()
	scroll:SetPoint("TOPLEFT", pageContent, "TOPLEFT", 0, 0)
	scroll:SetSize(TEXT_WIDTH + 10, box)
	-- the page's content as wide as the page, so the rewards' banner reaches its edge
	local pageWidth = page:GetWidth() or 0
	if pageWidth <= 0 then
		pageWidth = (panel:GetWidth() or 0) - 5 - QuestWindow.PAGE_RIGHT
	end
	pageContent:SetWidth(math.max(TEXT_WIDTH + 10, pageWidth))
	banner:ClearAllPoints()
	banner:SetPoint("TOPLEFT", pageContent, "TOPLEFT", 0, -box - 8)
	banner:SetPoint("TOPRIGHT", pageContent, "TOPRIGHT", 0, -box - 8)
	if rewardsHeight > 0 then
		-- the buttons' room at its foot, and down to the bottom when there is room left
		rewardsHeight = math.max(rewardsHeight + reserve, visible - box - 8)
		banner:SetHeight(rewardsHeight)
	end
	local height = box + (rewardsHeight > 0 and rewardsHeight + 8 or 0)
	pageContent:SetHeight(height)
	if page.ScrollBar then
		page.ScrollBar:SetShown(height > visible + 1 or textHeight > box + 1)
	end
	panel:UnregisterAllEvents()
	if waiting then
		panel:RegisterEvent("ITEM_DATA_LOAD_RESULT")
		panel:RegisterEvent("GET_ITEM_INFO_RECEIVED")
	end
	if info.waiting then
		panel:RegisterEvent("QUEST_DATA_LOAD_RESULT") -- what the server gives, when it comes (#627)
	end
	if info.fromLog then
		panel:RegisterEvent("QUEST_LOG_UPDATE") -- the player's progress, live
		panel:RegisterEvent("QUEST_DATA_LOAD_RESULT") -- its rewards, when the client hadn't them
		for _, event in ipairs(QuestWindow.WATCH_EVENTS) do -- tracked or not: its buttons (#553)
			if not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(event) then
				panel:RegisterEvent(event)
			end
		end
	end
end

-- The panel ------------------------------------------------------------------

-- Closed: nothing kept, nothing heard, and the results come back; opened
-- from the game's quest log (#601: backTo "log"), "Back" and Escape lead
-- back there instead, MapScout's tab no longer chosen
local open = false
local backTo -- "log", or nil: MapScout's results
local history = {} -- the cards a chain's click left: { { info, result } }, last on top (#605)
local function closed()
	if not open then
		return
	end
	open = false
	history = {}
	panel:UnregisterAllEvents()
	if ns.Packs then
		ns.Packs.Release("quests") -- only kept while a quest's details are shown
	end
	ns.SidePanel.DetailsClosed()
	local to = backTo
	backTo = nil
	if to == "log" and ns.Map.IsShown() then
		ns.SidePanel.Select(false) -- the game's quest log, where it was opened from
		QuestWindow.LogList()
	end
end

-- The game's quest log as a list: the click that opened ours opened the
-- game's details of that quest too, which would stay in front (#601). Out
-- of combat only: the game's quest panel is driven from an addon here, and
-- in combat that could block it (being tried: #601)
function QuestWindow.LogList()
	if InCombatLockdown() then
		return false
	end
	C_Timer.After(0, function() -- once the side panel has given the quest log back
		if InCombatLockdown() then
			return
		end
		local back = rawget(_G, "QuestMapFrame_ReturnFromQuestDetails")
		if type(back) == "function" then
			pcall(back)
		else
			local map = rawget(_G, "QuestMapFrame")
			local button = map and map.DetailsFrame and map.DetailsFrame.BackButton
			if button and button:IsShown() and button.Click then
				pcall(button.Click, button)
			end
		end
		if ns.QuestOpen and ns.QuestOpen.Reset then
			ns.QuestOpen.Reset() -- a click on the same quest opens ours again
		end
	end)
	return true
end

local function build()
	panel = CreateFrame("Frame", "MapScoutQuestWindow", ns.SidePanel.Frame())
	ns.SearchBar.Raise(panel, QuestWindow.LEVEL)
	panel:SetSize(WIDTH, HEIGHT)
	panel:EnableMouse(true) -- clicks on it don't reach the map
	panel:Hide()
	tinsert(UISpecialFrames, "MapScoutQuestWindow") -- Escape closes it (in combat, with the map)
	-- Escape is "Back" (#601): the game would close the map with it. The
	-- window takes that key and lets every other one through; in combat the
	-- game doesn't let an addon take keys, so Escape is the game's there
	if panel.EnableKeyboard and panel.SetPropagateKeyboardInput then
		panel:EnableKeyboard(true)
		if not InCombatLockdown() then
			panel:SetPropagateKeyboardInput(true) -- the rest goes on to the game, from the first key
		end
		panel:SetScript("OnKeyDown", function(self, key)
			if InCombatLockdown() then
				return
			end
			if key == "ESCAPE" then
				self:SetPropagateKeyboardInput(false)
				QuestWindow.Back()
			else
				self:SetPropagateKeyboardInput(true)
			end
		end)
	end

	local bg = texture(panel, "BACKGROUND", ART.background)
	bg:SetAllPoints()
	bg:SetTexCoord(0, 1, 0, 0.884)
	if not hasAtlas(ART.background) then
		bg:SetColorTexture(0.87, 0.80, 0.64)
		bg:Show()
	end
	local border = CreateFrame("Frame", nil, panel)
	border:SetPoint("TOPLEFT", -3, 4)
	border:SetPoint("BOTTOMRIGHT", 3, -3)
	border:SetFrameLevel(panel:GetFrameLevel() + 5)
	texture(border, "BORDER", ART.border):SetAllPoints()
	local filigree = texture(border, "ARTWORK", ART.filigree)
	filigree:SetSize(48, 19)
	filigree:SetPoint("TOP", 0, 1)

	local top = texture(panel, "BORDER", ART.topBar)
	top:SetPoint("TOPLEFT")
	top:SetPoint("TOPRIGHT", -1, 0)
	top:SetHeight(51)
	local back = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	back:SetSize(90, 22)
	back:SetPoint("TOPLEFT", 11, -11)
	back:SetText(L.QUEST_WINDOW_BACK)
	back:SetScript("OnClick", QuestWindow.Back)

	-- The page (the text's box, then the rewards), with the game's thin
	-- scroll bar (as its quest details), else the old one
	local ok, page = pcall(CreateFrame, "ScrollFrame", nil, panel, "ScrollFrameTemplate")
	local thin = ok and page ~= nil
	if not thin then
		page = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
	end
	local pageContent = CreateFrame("Frame", nil, page)
	pageContent:SetSize(TEXT_WIDTH + 10, 1)
	page:SetScrollChild(pageContent)
	-- the text's own box, scrolled first by the wheel
	local scroll = CreateFrame("ScrollFrame", nil, pageContent)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(TEXT_WIDTH + 10, 1)
	scroll:SetScrollChild(content)
	panel.Page, panel.PageContent, panel.Scroll, panel.Content = page, pageContent, scroll, content
	local function wheel(_, delta)
		QuestWindow.Wheel(scroll, page, delta)
	end
	for _, frame in ipairs({ scroll, page }) do
		frame:EnableMouseWheel(true)
		frame:SetScript("OnMouseWheel", wheel) -- our own frames
	end
	local icon = content:CreateTexture(nil, "ARTWORK")
	icon:SetSize(QUEST_ICON, QUEST_ICON)
	icon:Hide()
	panel.Icon = icon
	local origin = panel:CreateFontString(nil, "ARTWORK")
	origin:SetFontObject("GameFontDisableSmall")
	origin:SetTextColor(NOTE_INK[1], NOTE_INK[2], NOTE_INK[3])
	origin:SetJustifyH("RIGHT")
	panel.Origin = origin
	panel.thinBar = thin -- the bar's place is set with the page's (render)


	local banner = CreateFrame("Frame", nil, panel)
	banner:SetPoint("BOTTOMLEFT", 0, 0)
	banner:SetPoint("BOTTOMRIGHT", -1, 0)
	banner:SetFrameLevel(panel:GetFrameLevel() + 2)
	local bannerTop = texture(banner, "BORDER", ART.rewardsTop, 1)
	bannerTop:SetPoint("TOPLEFT")
	bannerTop:SetPoint("TOPRIGHT")
	bannerTop:SetHeight(55)
	-- the game's banner ends in a light piece (under its buttons): ours stays dark down to the bottom
	local tile = texture(banner, "BACKGROUND", ART.rewardsTile)
	tile:SetPoint("TOPLEFT", bannerTop, "BOTTOMLEFT")
	tile:SetPoint("BOTTOMRIGHT")
	local label = banner:CreateFontString(nil, "ARTWORK")
	setFont(label, "QuestFont_Huge", "GameFontNormalLarge")
	label:SetTextColor(REWARD_INK[1], REWARD_INK[2], REWARD_INK[3])
	label:SetPoint("TOP", 0, -22)
	label:SetText(L.QUEST_WINDOW_REWARDS)
	panel.Rewards = banner

	local pending = false
	-- An item's name arrived, or the log changed: show it (once per burst)
	local logChanged = false
	panel:SetScript("OnEvent", function(_, event)
		logChanged = logChanged or event == "QUEST_LOG_UPDATE" or event == "QUEST_DATA_LOAD_RESULT"
		if pending then
			return
		end
		pending = true
		C_Timer.After(0.1, function()
			pending = false
			if not (panel:IsShown() and current) then
				return
			end
			if logChanged and current.waiting then
				current = ns.QuestInfo.AddServer(current) -- the server's answer came (#627)
			end
			if logChanged and current.fromLog then
				-- read again; gone from the log (handed in, abandoned): what else is known
				current = ns.QuestInfo.AddPlay(ns.QuestInfo.AddReputation(ns.QuestInfo.AddChain(ns.QuestInfo.AddWho(
					ns.QuestInfo.FromLog(current.questID) or ns.QuestInfo.Get(current.questID, current.title)))))
			end
			logChanged = false
			render(current)
		end)
	end)
	panel:SetScript("OnHide", function(self)
		if not self:IsShown() then
			closed() -- Escape, "Back" (not its side panel hiding: then it is still open)
		end
	end)
	ns.Map.Listen(function(what)
		if what == "hidden" then
			QuestWindow.Close()
		end
	end)
end

-- What the card's buttons act on (Bridge's "Set route": a place): the result
-- it was opened from, as its menu does (#456). A quest of the log already
-- sits where the game puts it: its objective area while it is still to do,
-- its turn-in once complete (Providers/Quests.lua). Only one with no place
-- leads to its turn-in NPC's spot (another source's, API/Lookups.lua).
function QuestWindow.Target(info, result)
	if not (result and info and info.fromLog) or result.item.entry.mapID then
		return result
	end
	for _, ender in ipairs(info.enders or {}) do
		local spot = ender.kind == "npc" and ns.Lookups and ns.Lookups.Ask("npcSpot", ender.id)
		local mapID, x, y = spot and spot[1], spot and spot[2], spot and spot[3]
		if type(mapID) == "number" and type(x) == "number" and type(y) == "number" then
			local entry = {}
			for k, v in pairs(result.item.entry) do
				entry[k] = v
			end
			entry.mapID, entry.x, entry.y = mapID, x, y
			entry.spots, entry.areas, entry.points, entry.route = nil, nil, nil, nil
			return { item = { entry = entry, provider = result.item.provider, key = result.item.key } }
		end
	end
	return result
end

-- info from ns.QuestInfo; result: the result it was opened from (its
-- actions are the card's buttons); opts.fromLog: opened from the game's
-- quest log (UI/QuestOpen.lua), where "Back" and Escape lead (#601)
function QuestWindow.Open(info, result, opts)
	if ns.ResultDetails and ns.ResultDetails.IsShown() then
		ns.ResultDetails.Close() -- one card at a time
	end
	local body = ns.SidePanel.ShowDetails()
	if not panel then
		build()
	end
	current = ns.QuestInfo.AddServer(ns.QuestInfo.AddPlay(ns.QuestInfo.AddReputation(ns.QuestInfo.AddChain(ns.QuestInfo.AddWho(info)))))
	currentResult = result
	backTo = opts and opts.fromLog and "log" or nil
	history = {}
	open = true
	panel:ClearAllPoints()
	panel:SetPoint("TOPLEFT", body, "TOPLEFT")
	panel:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT")
	panel:Show()
	render(current)
	panel.Scroll:SetVerticalScroll(0)
	panel.Page:SetVerticalScroll(0)
end

-- Another quest's card in this one's place (a quest of its chain, #605): the
-- live one when it is in the log, else what is known; "Back" returns to this
function QuestWindow.OpenQuest(questID)
	if not (open and current) then
		return
	end
	history[#history + 1] = { info = current, result = currentResult }
	local info = ns.QuestInfo.FromLog(questID) or ns.QuestInfo.Get(questID)
	current = ns.QuestInfo.AddServer(ns.QuestInfo.AddPlay(ns.QuestInfo.AddReputation(ns.QuestInfo.AddChain(ns.QuestInfo.AddWho(info)))))
	currentResult = nil -- its buttons act on a result: this quest has none
	render(current)
	panel.Scroll:SetVerticalScroll(0)
	panel.Page:SetVerticalScroll(0)
end

-- Closed by MapScout itself (another card, typing, the map closing): its
-- results stay, wherever it was opened from
function QuestWindow.Close()
	backTo = nil
	if panel then
		panel:Hide()
		closed()
	end
end

-- "Back": the card a chain's click came from (#605), else where it was
-- opened from (the quest log, #601), else the results
function QuestWindow.Back()
	local last = table.remove(history)
	if last and panel and open then -- the card a chain's click came from (#605)
		current, currentResult = last.info, last.result
		render(current)
		panel.Scroll:SetVerticalScroll(0)
		panel.Page:SetVerticalScroll(0)
		return
	end
	if panel then
		panel:Hide() -- OnHide: closed(), which goes back
		closed()
	end
end

function QuestWindow.IsShown()
	return open
end
