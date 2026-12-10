-- MapScout: a quest's details in MapScout's own panel, docked where the
-- world map shows the game's quest details (over its quest panel) and drawn
-- with the same art: parchment, frame, the bar with "Back", the title and
-- headers in the quest fonts, and the "Rewards" banner with the items in
-- their frames. What it shows comes from Core/QuestInfo.lua; item names,
-- icons and qualities from the game by ID (an item the client hasn't loaded
-- yet is asked for, and the panel fills it in when it arrives).
--   ns.QuestWindow.Open(info)   info from ns.QuestInfo.Get
-- Only our own frames: the game's panel is only read for where it is (its
-- position), never changed. "Back", Escape or closing the map close it.
-- Nothing is built until the first time it opens, and nothing listens to
-- events while it is closed.

local _, ns = ...
local L = ns.L

local QuestWindow = {}
ns.QuestWindow = QuestWindow

-- Sizes and art of the game's quest details (Forever, read with a probe)
local WIDTH, HEIGHT = 308, 456
local TEXT_WIDTH = 285
local ITEM_WIDTH, ITEM_SIZE, ITEM_GAP = 134, 30, 8
local INK = { 0.18, 0.12, 0.06 } -- text on the parchment
local HEADER_INK = { 0, 0, 0 }
local REWARD_INK = { 0.90, 0.79, 0.67 } -- text on the rewards banner
local NOTE_INK = { 0.35, 0.3, 0.25 }
local DONE_INK = { 0.45, 0.42, 0.38 } -- an objective already done
local ART = {
	background = "QuestDetailsBackgrounds",
	border = "QuestLog-frame",
	filigree = "QuestLog-frame-filigree",
	topBar = "QuestLog-reward-top-frame",
	rewardsTop = "QuestLog-reward-header-top",
	rewardsTile = "QuestLog-reward-tile-vertical",
	itemFrame = "QuestItemBorder",
}
local ICON_BORDER = 651080 -- the item's quality border
local XP_ICON = 894556
local MONEY_ICON = 133784
local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

local panel, current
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

-- The rewards banner at the bottom; its height, or 0 without rewards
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
	layout.y = -45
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
	layout = { y = 0, nLines = 0, nItems = 0 }
	waiting = false

	local below = rewards(info)
	local content = panel.Content
	layout.y = -5
	line(content, info.title, "QuestTitleFont", HEADER_INK, 5, 270)
	if info.level then
		line(content, L.QUEST_WINDOW_LEVEL:format(info.level), "QuestFontNormalSmall", INK, 3)
	end
	if not info.known then
		line(content, L.QUEST_WINDOW_NO_DATA, "QuestFont", INK, 10)
	end
	if info.objective then
		line(content, fill(info.objective), "QuestFont", INK, 5)
	end
	local first = true
	for _, objective in ipairs(info.objectives) do
		if objective.text then
			local amount = objective.amount and objective.amount > 1 and (": " .. objective.amount) or ""
			line(content, fill(objective.text) .. amount, "QuestFontNormalSmall", objective.done and DONE_INK or INK,
				first and 10 or 2)
			first = false
		end
	end
	if info.text then
		line(content, L.QUEST_WINDOW_DESCRIPTION, "QuestTitleFont", HEADER_INK, 20)
		line(content, fill(info.text), "QuestFont", INK, 5)
	end
	local origin = ns.OriginText({ origin = info.origins })
	if origin then
		line(content, L.PREVIEW_ORIGIN:format(origin), "GameFontDisableSmall", NOTE_INK, 15)
	end
	for i = layout.nLines + 1, #lines do
		lines[i]:Hide()
	end
	for i = layout.nItems + 1, #items do
		items[i]:Hide()
	end

	local scroll = panel.Scroll
	scroll:ClearAllPoints()
	scroll:SetPoint("TOPLEFT", 5, -43)
	scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -15, below > 0 and below + 4 or 8)
	local height = -layout.y + 10
	content:SetHeight(math.max(1, height))
	if scroll.ScrollBar then
		scroll.ScrollBar:SetShown(height > scroll:GetHeight())
	end
	panel:UnregisterAllEvents()
	if waiting then
		panel:RegisterEvent("ITEM_DATA_LOAD_RESULT")
		panel:RegisterEvent("GET_ITEM_INFO_RECEIVED")
	end
	if info.fromLog then
		panel:RegisterEvent("QUEST_LOG_UPDATE") -- the player's progress, live
		panel:RegisterEvent("QUEST_DATA_LOAD_RESULT") -- its rewards, when the client hadn't them
	end
end

-- The panel ------------------------------------------------------------------

-- Over the game's quest details when the map has its quest panel; else at
-- the right of the map
-- Is the map's quest panel unfolded, beside the map? Folded, the game keeps
-- it "shown" but under the map, so where it is tells.
function QuestWindow.QuestPanelBeside()
	local questMap = rawget(_G, "QuestMapFrame")
	local details = type(questMap) == "table" and questMap.DetailsFrame
	local canvas = WorldMapFrame.ScrollContainer or WorldMapFrame
	if type(details) ~= "table" or not questMap:IsVisible() then
		return false
	end
	local left, right = details:GetLeft(), canvas:GetRight()
	return left ~= nil and right ~= nil and left >= right - 2
end

-- Where the panel is now: "beside" (over the unfolded quest panel), or the
-- window it follows outside the map; dock() moves it when this changes
local docked

-- The map's title bar above its map area (the map frame most players see:
-- a 22-high bar and its 1-pixel frame)
QuestWindow.TITLE_HEIGHT = 23
QuestWindow.BOTTOM_EDGE = 6

local function dock()
	panel:ClearAllPoints()
	local canvas = WorldMapFrame.ScrollContainer or WorldMapFrame
	if QuestWindow.QuestPanelBeside() then
		docked = "beside"
		local details = rawget(_G, "QuestMapFrame").DetailsFrame
		panel:SetPoint("TOPLEFT", details, "TOPLEFT")
		panel:SetPoint("BOTTOMRIGHT", details, "BOTTOMRIGHT")
		return
	end
	-- The quest panel is folded: outside the map, where it would unfold (its
	-- right), so no map is covered, and past any window another addon hangs
	-- there; on the map's left when the screen has no room
	local after = QuestWindow.BesideMap()
	docked = after
	-- from the top of the map's title bar to the bottom of its map area
	local top = (canvas:GetTop() or 0) + QuestWindow.TITLE_HEIGHT - (WorldMapFrame:GetTop() or 0)
	local height = (canvas:GetHeight() or 0) + QuestWindow.TITLE_HEIGHT - QuestWindow.BOTTOM_EDGE
	local right, screen = after:GetRight(), UIParent:GetRight()
	local gap = after == WorldMapFrame and 0 or 2
	panel:SetWidth(WIDTH)
	if right and screen and right + gap + WIDTH > screen then
		panel:SetHeight(height)
		panel:SetPoint("TOPRIGHT", WorldMapFrame, "TOPLEFT", 0, top)
	elseif after ~= WorldMapFrame then
		-- as tall as that window and against it: one row of windows
		panel:SetPoint("TOPLEFT", after, "TOPRIGHT", gap, 0)
		panel:SetPoint("BOTTOMLEFT", after, "BOTTOMRIGHT", gap, 0)
	else
		panel:SetHeight(height)
		panel:SetPoint("TOPLEFT", WorldMapFrame, "TOPRIGHT", 0, top)
	end
end

-- While open: the quest panel folded or unfolded, or a window beside the map
-- opened or closed (another addon's: nothing tells us), so look a few times a
-- second and move along
QuestWindow.WATCH_EVERY = 0.25
local function watch(self, elapsed)
	self.watched = (self.watched or 0) + elapsed
	if self.watched < QuestWindow.WATCH_EVERY then
		return
	end
	self.watched = 0
	local now = QuestWindow.QuestPanelBeside() and "beside" or QuestWindow.BesideMap()
	if now ~= docked then
		dock()
	end
end

-- Windows that hang beside the map's right edge, as tall as half the map or
-- more (another addon's panel; not small side tabs): the last one in that
-- row, else the map. Only read, whoever made them.
QuestWindow.BESIDE_SLACK = 30 -- how far from the edge such a window may start
function QuestWindow.BesideMap()
	local canvas = WorldMapFrame.ScrollContainer or WorldMapFrame
	local tall = (canvas:GetHeight() or 0) / 2
	local after, edge = WorldMapFrame, WorldMapFrame:GetRight()
	local skip = { [ns.Map.layer] = true, [rawget(_G, "QuestMapFrame") or false] = true }
	local moved = true
	while moved and edge do
		moved = false
		for _, child in ipairs({ WorldMapFrame:GetChildren() }) do
			if not skip[child] and child ~= panel and child:IsVisible() then
				local left, right = child:GetLeft(), child:GetRight()
				if left and right and right > edge and left >= edge - 12 and left <= edge + QuestWindow.BESIDE_SLACK
					and (child:GetHeight() or 0) >= tall then
					after, edge, moved = child, right, true
				end
			end
		end
	end
	return after
end

local function build()
	panel = CreateFrame("Frame", "MapScoutQuestWindow", ns.Map.layer)
	ns.SearchBar.Raise(panel, 20)
	panel:SetSize(WIDTH, HEIGHT)
	panel:EnableMouse(true) -- clicks on it don't reach the map
	panel:Hide()
	tinsert(UISpecialFrames, "MapScoutQuestWindow") -- Escape closes it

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
	top:SetSize(WIDTH - 1, 51)
	local back = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	back:SetSize(90, 22)
	back:SetPoint("TOPLEFT", 11, -11)
	back:SetText(L.QUEST_WINDOW_BACK)
	back:SetScript("OnClick", QuestWindow.Close)

	-- The game's thin scroll bar (as its quest details), else the old one
	local ok, scroll = pcall(CreateFrame, "ScrollFrame", nil, panel, "ScrollFrameTemplate")
	local thin = ok and scroll ~= nil
	if not thin then
		scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
	end
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(TEXT_WIDTH + 10, 1)
	scroll:SetScrollChild(content)
	panel.Scroll, panel.Content = scroll, content
	if scroll.ScrollBar then
		scroll.ScrollBar:ClearAllPoints()
		local x, y = thin and 6 or -4, thin and 0 or 16
		scroll.ScrollBar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", x, -y)
		scroll.ScrollBar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", x, y)
	end

	local banner = CreateFrame("Frame", nil, panel)
	banner:SetPoint("BOTTOMLEFT", 0, 0)
	banner:SetWidth(WIDTH - 1)
	banner:SetFrameLevel(panel:GetFrameLevel() + 2)
	local bannerTop = texture(banner, "BORDER", ART.rewardsTop, 1)
	bannerTop:SetPoint("TOPLEFT")
	bannerTop:SetSize(WIDTH - 1, 55)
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
			if logChanged and current.fromLog then
				-- read again; gone from the log (handed in, abandoned): what else is known
				current = ns.QuestInfo.FromLog(current.questID) or ns.QuestInfo.Get(current.questID, current.title)
			end
			logChanged = false
			render(current)
		end)
	end)
	panel:SetScript("OnShow", function(self)
		self:SetScript("OnUpdate", watch)
	end)
	panel:SetScript("OnHide", function(self)
		self:SetScript("OnUpdate", nil)
		self:UnregisterAllEvents()
		if ns.Packs then
			ns.Packs.Release("quests") -- only kept while a quest's details are shown
		end
	end)
	ns.Map.Listen(function(what)
		if what == "hidden" then
			QuestWindow.Close()
		elseif what == "resized" and panel:IsShown() then
			dock() -- the quest panel was folded or unfolded
		end
	end)
end

function QuestWindow.Open(info)
	if not panel then
		build()
	end
	current = info
	dock()
	panel:Show()
	render(info)
	panel.Scroll:SetVerticalScroll(0)
end

function QuestWindow.Close()
	if panel then
		panel:Hide()
	end
end

function QuestWindow.IsShown()
	return panel ~= nil and panel:IsShown()
end
