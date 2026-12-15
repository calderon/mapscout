-- MapScout: "Show details" for any result that isn't a quest (#137; quests
-- have their own card, UI/QuestDetails.lua). A card in the side panel
-- (UI/SidePanel.lua), in the results' place; "Back", Esc or closing the map
-- close it and the list comes back as it was.
-- What it shows (only what it has), as Daniel laid it out:
--   * on top: its name, what it is ("Elite · Level 30–31", no zone) and, for
--     a creature, its 3D model
--   * where it is found: every zone it is in
--   * a creature: how many this character has killed (#372) and how many
--     times it killed this character (#458), as badges side by side
--   * the provider's details and live lines (a book: whether you have it)
--   * an item's sources: who drops it, who sells it
--   * a creature: the quests of the log that ask to kill it
--   * other addons' sections (MapScoutAPI:RegisterResultDetails, API/Details.lua)
--   * where its data comes from, at the bottom right
-- No distance: the card is about what it is. ResultDetails.Build is pure apart
-- from what the game tells (tested).

local _, ns = ...
local L = ns.L

local ResultDetails = {}
ns.ResultDetails = ResultDetails

ResultDetails.MAX_SOURCES = 10 -- source lines, then "Show N more"
ResultDetails.MODEL_DISTANCE = 1.3 -- the model's camera, farther than the game's default
ResultDetails.LEVEL = 2 -- as the quest card: over the side panel, under the @ suggestions

-- Building the card ------------------------------------------------------------

-- A stand-in for a tooltip: keeps the lines a provider's live function writes
local function collector()
	local into = { lines = {} }
	function into:AddLine(text)
		if type(text) == "string" and text ~= "" then
			self.lines[#self.lines + 1] = text
		end
	end
	function into:AddDoubleLine(left, right)
		self:AddLine(tostring(left or "") .. "  " .. tostring(right or ""))
	end
	into.SetText = into.AddLine
	return into
end

-- Every zone it is in, "Zone › Continent", in order, each once
local function zoneLines(entry)
	local maps, seen = {}, {}
	local function add(mapID)
		if mapID and not seen[mapID] then
			seen[mapID] = true
			maps[#maps + 1] = mapID
		end
	end
	for _, list in ipairs({ entry.areas or false, entry.spots or false }) do
		for _, each in ipairs(list or {}) do
			add(ns.AreaMap(each))
		end
	end
	if #maps == 0 then
		add(entry.mapID)
	end
	local lines, named = {}, {}
	for _, mapID in ipairs(maps) do
		local place = ns.MapPlace(mapID)
		if place then
			local zone = place.zoneName or place.name
			local text = place.continentName and (zone .. " › " .. place.continentName) or zone
			if text and not named[text] then
				named[text] = true
				lines[#lines + 1] = text
			end
		end
	end
	return lines
end

-- How to read its place: any of its spots, around its areas, or a point
local function zoneNote(entry)
	if entry.spots then
		return L.PREVIEW_SPOTS
	elseif entry.areas then
		return L.PREVIEW_AREAS
	elseif entry.x and entry.y and not entry.points then
		return L.PREVIEW_COORDS:format(entry.x * 100, entry.y * 100)
	end
end

-- An item's sources, each one searched for by a click; the first
-- MAX_SOURCES, then "Show N more" (all: every one)
local function sourceLines(entry, all)
	local lines, sources = {}, ns.SourcesOf and ns.SourcesOf(entry) or entry.sources
	if type(sources) ~= "table" then
		return lines
	end
	for i, source in ipairs(sources) do
		if i > ResultDetails.MAX_SOURCES and not all then
			lines[#lines + 1] = { text = L.DETAILS_MORE:format(#sources - ResultDetails.MAX_SOURCES), more = true }
			break
		end
		local text = source.name or "?"
		if source.subtitle and source.subtitle ~= "" then
			text = text .. " · " .. source.subtitle
		end
		lines[#lines + 1] = { text = text, search = source.name }
	end
	return lines
end

-- The quests of the log that ask to kill this creature (by its name, as the
-- recorder links them)
local function questLines(result)
	local Recorder, entry = ns.Recorder, result.item.entry
	if result.item.provider ~= "creatures" or not (Recorder and Recorder.KillObjectives) then
		return {}
	end
	local lines, seen = {}, {}
	for _, pair in ipairs(Recorder.QuestsKilling(Recorder.KillObjectives(), entry.name) or {}) do
		local questID = tonumber(pair:match("^(%d+):"))
		if questID and not seen[questID] then
			seen[questID] = true
			local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questID)
			lines[#lines + 1] = title or ("#" .. questID)
		end
	end
	return lines
end

-- The card of a result: { title, icon, what, kills, zones, zoneNote, notes,
-- sections = { { title, lines } }, origin }; a line is a text, or { text,
-- search = what a click searches for } or { text, more = true } ("Show N
-- more"). opts.allSources: every source, not the first MAX_SOURCES
function ResultDetails.Build(result, opts)
	local entry, creature = result.item.entry, result.item.provider == "creatures"
	local card = { title = entry.name, what = ns.SubtitlePrefix(entry) or ns.Subtitle(entry), sections = {}, notes = {} }
	local sources = sourceLines(entry, opts and opts.allSources)
	if result.item.provider == "items" or result.item.provider == "spells" then
		card.icon = entry.icon -- no model for an item or a spell: its icon
	end
	if creature and ns.Kills then
		local mine = ns.Kills.Of(entry.id)
		card.kills = ns.Kills.Text(mine, time(), entry.category == "rares" or entry.category == "worldbosses")
		card.killedYou = ns.Kills.KilledYouText and ns.Kills.KilledYouText(mine) -- #458
	end
	if #sources == 0 then -- an item's sources say where it is: its first point would mislead
		card.zones, card.zoneNote = zoneLines(entry), zoneNote(entry)
	else
		card.zones = {}
	end
	for _, line in ipairs(type(entry.details) == "table" and entry.details or {}) do
		card.notes[#card.notes + 1] = line
	end
	-- a provider's live lines (a book: whether you have it); a creature's are
	-- its kills, shown above
	if not creature and type(entry.moreTooltip) == "function" then
		local into = collector()
		ns.API.SafeCall(entry.moreTooltip, into, entry)
		for _, line in ipairs(into.lines) do
			card.notes[#card.notes + 1] = line
		end
	end
	local function add(title, lines)
		if #lines > 0 then
			card.sections[#card.sections + 1] = { title = title, lines = lines }
		end
	end
	add(L.DETAILS_SOURCES, sources)
	add(L.DETAILS_QUESTS, questLines(result))
	for _, section in ipairs(ns.Details and ns.Details.For(result) or {}) do
		add(section.title, section.lines)
	end
	local origin = ns.OriginText(entry)
	if origin then
		card.origin = L.PREVIEW_ORIGIN:format(origin)
	end
	return card
end

-- The card on screen ---------------------------------------------------------------
-- Drawn as the quest card (UI/QuestWindow.lua): parchment, frame, the bar
-- with "Back", the title and headings in the quest fonts. A creature shows
-- its 3D model (PlayerModel:SetCreature: only one the client knows, such as
-- one seen or killed; else no model), turned by dragging it.

local INK = { 0.18, 0.12, 0.06 } -- text on the parchment
local HEADER_INK = { 0, 0, 0 }
local PLACE_INK = { 0.42, 0.2, 0.04 }
local NOTE_INK = { 0.35, 0.3, 0.25 }
local KILLS_INK = { 0.5, 0.08, 0.04 } -- the kill count's badge
local SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local KILLED_YOU_INK = { 0.22, 0.2, 0.3 } -- how many times it killed you
local KILLED_YOU_ICON = "Interface\\Icons\\Ability_Rogue_FeignDeath"
local TEXT_WIDTH = 270
local MODEL_HEIGHT = 170
local ART = {
	background = "QuestDetailsBackgrounds",
	border = "QuestLog-frame",
	filigree = "QuestLog-frame-filigree",
	topBar = "QuestLog-reward-top-frame",
}

local frame, open = nil, false
local strings = {} -- reused font strings
local buttons = {} -- reused click areas over lines
local ICON_SIZE = 40

local function clickButton(i)
	local button = buttons[i]
	if not button then
		button = CreateFrame("Button", nil, frame.Content)
		local glow = button:CreateTexture(nil, "HIGHLIGHT")
		glow:SetAllPoints()
		glow:SetColorTexture(0.55, 0.35, 0.1, 0.18)
		button:SetScript("OnClick", function(self)
			if self.onClick then
				self.onClick()
			end
		end)
		button:SetScript("OnEnter", function(self)
			if self.hint then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(self.hint, 1, 1, 1)
				GameTooltip:Show()
			end
		end)
		button:SetScript("OnLeave", function()
			GameTooltip:Hide()
		end)
		buttons[i] = button
	end
	return button
end

local function hasAtlas(name)
	return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

local function art(parent, layer, atlas, sublevel)
	local texture = parent:CreateTexture(nil, layer, nil, sublevel or 0)
	if hasAtlas(atlas) then
		texture:SetAtlas(atlas)
	else
		texture:Hide()
	end
	return texture
end

local function text(i)
	local fs = strings[i]
	if not fs then
		fs = frame.Content:CreateFontString(nil, "ARTWORK")
		fs:SetJustifyH("LEFT")
		fs:SetWordWrap(true)
		strings[i] = fs
	end
	return fs
end

-- A creature's model in the card's header (the game draws no model inside a
-- scrolling frame): the header's new bottom, or y when there is none
local function showModel(result, y)
	local model = frame.Model
	local entry = result.item.entry
	model:Hide()
	frame.wantsModel = false
	if frame.noModel or not (model.SetCreature and result.item.provider == "creatures" and type(entry.id) == "number") then
		return y
	end
	if model.ClearModel then
		model:ClearModel()
	end
	local ok = pcall(model.SetCreature, model, entry.id)
	if not ok then
		return y
	end
	model:SetFacing(0.4)
	if model.SetCamDistanceScale then
		model:SetCamDistanceScale(ResultDetails.MODEL_DISTANCE) -- a bit farther: the head isn't cut
	end
	model:ClearAllPoints()
	model:SetPoint("TOPLEFT", frame, "TOPLEFT", 15, y - 6)
	model:SetSize(TEXT_WIDTH, MODEL_HEIGHT)
	model:SetFrameStrata(frame:GetFrameStrata() or "HIGH")
	model:SetFrameLevel((frame:GetFrameLevel() or 0) + 20)
	frame.wantsModel = true
	model:Show()
	-- a creature the client doesn't know loads nothing: its place goes back
	C_Timer.After(0.3, function()
		local file = model.GetModelFileID and model:GetModelFileID()
		if model:IsShown() and not file and frame.card then
			model:Hide()
			frame.wantsModel = false
			frame.noModel = true
			ResultDetails.Render(frame.result)
		end
	end)
	return y - MODEL_HEIGHT - 10
end

-- One line of the card: a font string in parent at y; the y under it
local function place(fs, parent, x, y, value, font, fallback, color, gap)
	fs:SetFontObject(rawget(_G, font) or fallback)
	fs:SetTextColor(color[1], color[2], color[3])
	fs:SetWidth(TEXT_WIDTH)
	fs:ClearAllPoints()
	y = y - (gap or 3)
	fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	fs:SetText(value)
	fs:Show()
	return y - (fs:GetStringHeight() or 12)
end

function ResultDetails.Render(result)
	local card = ResultDetails.Build(result, { allSources = frame.allSources })
	frame.card, frame.result = card, result
	-- the header, fixed: (an item's icon) title, what it is, the model
	local x = 15
	frame.Icon:SetShown(card.icon ~= nil)
	if card.icon then
		frame.Icon:SetTexture(card.icon)
		x = 15 + ICON_SIZE + 8
	end
	local top = place(frame.Title, frame, x, -48, card.title, "QuestTitleFont", "GameFontNormalLarge", HEADER_INK, 0)
	if card.what then
		top = place(frame.What, frame, x, top, card.what, "QuestFontNormalSmall", "GameFontNormalSmall", INK, 3)
	else
		frame.What:Hide()
	end
	if card.icon then
		top = math.min(top, -48 - ICON_SIZE)
	end
	top = showModel(result, top)
	-- the result's actions at the bottom (UI/CardActions.lua); where its data
	-- comes from over them, at the right
	local actions = ns.CardActions and ns.CardActions.Layout(frame, result) or 0
	local origin = frame.Origin
	origin:SetShown(card.origin ~= nil)
	origin:SetText(card.origin or "")
	origin:ClearAllPoints()
	origin:SetPoint("BOTTOMRIGHT", -18, actions > 0 and actions + 2 or 12)
	frame.Scroll:ClearAllPoints()
	frame.Scroll:SetPoint("TOPLEFT", 5, top - 4)
	frame.Scroll:SetPoint("BOTTOMRIGHT", -15, (actions > 0 and actions or 8) + (card.origin and 18 or 0))
	-- the rest, scrolling
	local n, y, clicks = 0, 0, 0
	local function put(value, font, fallback, color, gap)
		n = n + 1
		y = place(text(n), frame.Content, 10, y, value, font, fallback, color, gap)
		return strings[n]
	end
	-- a line a click acts on: a source searched for, or "Show N more"
	local function clickable(fs, onClick, hint)
		clicks = clicks + 1
		local button = clickButton(clicks)
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", fs, "TOPLEFT", -4, 2)
		button:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", 4, -2)
		button.onClick, button.hint = onClick, hint
		button:Show()
	end
	if #card.zones > 0 then
		put(L.DETAILS_WHERE, "QuestTitleFont", "GameFontNormalLarge", HEADER_INK, 4)
		for _, zone in ipairs(card.zones) do
			put(zone, "QuestFont", "GameFontHighlight", PLACE_INK, 4)
		end
		if card.zoneNote then
			put(card.zoneNote, "QuestFontNormalSmall", "GameFontNormalSmall", NOTE_INK, 4)
		end
	end
	-- the kill badges, side by side: how many you killed, how many times it killed you
	local left, row = 10, 0
	for _, pair in ipairs({ { frame.Kills, card.kills }, { frame.KilledYou, card.killedYou } }) do
		local badge, value = pair[1], pair[2]
		if value then
			badge:ClearAllPoints()
			badge:SetPoint("TOPLEFT", frame.Content, "TOPLEFT", left, y - 12)
			badge.Text:SetText(value)
			local width = math.min(TEXT_WIDTH, (badge.Text:GetStringWidth() or 100) + 44)
			badge:SetWidth(width)
			badge:Show()
			left, row = left + width + 6, badge:GetHeight()
		else
			badge:Hide()
		end
	end
	if row > 0 then
		y = y - 12 - row
	end
	for i, note in ipairs(card.notes) do
		put(note, "QuestFont", "GameFontHighlight", INK, i == 1 and 12 or 3)
	end
	for _, section in ipairs(card.sections) do
		put(section.title, "QuestTitleFont", "GameFontNormalLarge", HEADER_INK, 18)
		for _, line in ipairs(section.lines) do
			if type(line) == "table" then
				local fs = put(line.text, "QuestFont", "GameFontHighlight", line.more and PLACE_INK or INK, 4)
				if line.more then
					clickable(fs, function()
						frame.allSources = true
						ResultDetails.Render(frame.result)
					end)
				elseif line.search then
					local name = line.search
					clickable(fs, function()
						ResultDetails.Search(name)
					end, L.DETAILS_SEARCH_HINT)
				end
			else
				put(line, "QuestFont", "GameFontHighlight", INK, 4)
			end
		end
	end
	for i = n + 1, #strings do
		strings[i]:Hide()
	end
	for i = clicks + 1, #buttons do
		buttons[i]:Hide()
	end
	frame.Content:SetSize(TEXT_WIDTH + 20, math.max(1, -y + 10))
end

local function closed()
	if not open then
		return
	end
	open = false
	ns.SidePanel.DetailsClosed()
end

local function build()
	frame = CreateFrame("Frame", "MapScoutResultDetails", ns.SidePanel.Frame())
	ns.SearchBar.Raise(frame, ResultDetails.LEVEL)
	frame:EnableMouse(true)
	frame:Hide()
	tinsert(UISpecialFrames, "MapScoutResultDetails") -- Escape closes it

	local background = art(frame, "BACKGROUND", ART.background)
	background:SetAllPoints()
	background:SetTexCoord(0, 1, 0, 0.884)
	if not hasAtlas(ART.background) then
		background:SetColorTexture(0.87, 0.80, 0.64)
		background:Show()
	end
	local border = CreateFrame("Frame", nil, frame)
	border:SetPoint("TOPLEFT", -3, 4)
	border:SetPoint("BOTTOMRIGHT", 3, -3)
	border:SetFrameLevel(frame:GetFrameLevel() + 5)
	art(border, "BORDER", ART.border):SetAllPoints()
	local filigree = art(border, "ARTWORK", ART.filigree)
	filigree:SetSize(48, 19)
	filigree:SetPoint("TOP", 0, 1)
	local top = art(frame, "BORDER", ART.topBar)
	top:SetPoint("TOPLEFT")
	top:SetPoint("TOPRIGHT", -1, 0)
	top:SetHeight(51)

	local back = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	back:SetSize(90, 22)
	back:SetPoint("TOPLEFT", 11, -11)
	back:SetText(L.QUEST_WINDOW_BACK)
	back:SetScript("OnClick", ResultDetails.Close)

	local ok, scroll = pcall(CreateFrame, "ScrollFrame", nil, frame, "ScrollFrameTemplate")
	local thin = ok and scroll ~= nil
	if not thin then
		scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
	end
	scroll:SetPoint("TOPLEFT", 5, -43)
	scroll:SetPoint("BOTTOMRIGHT", -15, 8)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(TEXT_WIDTH + 20, 1)
	scroll:SetScrollChild(content)
	frame.Scroll, frame.Content = scroll, content
	if scroll.ScrollBar then
		scroll.ScrollBar:ClearAllPoints()
		local x, y = thin and 6 or -4, thin and 0 or 16
		scroll.ScrollBar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", x, -y)
		scroll.ScrollBar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", x, y)
	end

	-- where its data comes from, at the bottom right
	local origin = frame:CreateFontString(nil, "ARTWORK")
	origin:SetFontObject("GameFontDisableSmall")
	origin:SetTextColor(NOTE_INK[1], NOTE_INK[2], NOTE_INK[3])
	origin:SetJustifyH("RIGHT")
	origin:SetPoint("BOTTOMRIGHT", -18, 12)
	frame.Origin = origin
	-- the kill counts: badges with their icon
	local function badgeOf(ink, texture)
		local badge = CreateFrame("Frame", nil, content)
		badge:SetSize(TEXT_WIDTH, 28)
		local fill = badge:CreateTexture(nil, "BACKGROUND")
		fill:SetAllPoints()
		fill:SetColorTexture(ink[1], ink[2], ink[3], 0.12)
		local edge = badge:CreateTexture(nil, "BORDER")
		edge:SetColorTexture(ink[1], ink[2], ink[3], 0.8)
		edge:SetPoint("TOPLEFT")
		edge:SetPoint("BOTTOMLEFT")
		edge:SetWidth(3)
		local mark = badge:CreateTexture(nil, "ARTWORK")
		mark:SetTexture(texture)
		mark:SetSize(18, 18)
		mark:SetPoint("LEFT", 10, 0)
		badge.Text = badge:CreateFontString(nil, "ARTWORK")
		badge.Text:SetFontObject(rawget(_G, "QuestFont") or "GameFontHighlight")
		badge.Text:SetTextColor(ink[1], ink[2], ink[3])
		badge.Text:SetPoint("LEFT", mark, "RIGHT", 8, 0)
		badge:Hide()
		return badge
	end
	frame.Kills = badgeOf(KILLS_INK, SKULL)
	frame.KilledYou = badgeOf(KILLED_YOU_INK, KILLED_YOU_ICON)
	local icon = frame:CreateTexture(nil, "ARTWORK")
	icon:SetSize(ICON_SIZE, ICON_SIZE)
	icon:SetPoint("TOPLEFT", 15, -48)
	icon:Hide()
	frame.Icon = icon
	frame.Title = frame:CreateFontString(nil, "ARTWORK")
	frame.What = frame:CreateFontString(nil, "ARTWORK")
	for _, fs in ipairs({ frame.Title, frame.What }) do
		fs:SetJustifyH("LEFT")
		fs:SetWordWrap(true)
	end
	-- the creature's model, turned by dragging it. On the screen, not in the
	-- map: the game draws no 3D model inside the world map's frames. It is
	-- placed over the card and shown and hidden with it.
	local made, model = pcall(CreateFrame, "PlayerModel", nil, UIParent)
	if not (made and model) then
		model = CreateFrame("Frame", nil, UIParent) -- no models in this client: never shown
	end
	model:SetFrameStrata(frame:GetFrameStrata() or "HIGH")
	model:SetFrameLevel((frame:GetFrameLevel() or 0) + 20)
	model:Hide()
	model:EnableMouse(true)
	model:SetScript("OnMouseDown", function(self)
		self.dragX = GetCursorPosition()
	end)
	if model.SetCamDistanceScale then
		model:SetScript("OnModelLoaded", function(self)
			self:SetCamDistanceScale(ResultDetails.MODEL_DISTANCE) -- loading puts the camera back
		end)
	end
	model:SetScript("OnMouseUp", function(self)
		self.dragX = nil
	end)
	model:SetScript("OnUpdate", function(self)
		if self.dragX and self.GetFacing then
			local x = GetCursorPosition()
			self:SetFacing(self:GetFacing() + (x - self.dragX) / 80)
			self.dragX = x
		end
	end)
	frame.Model = model

	frame:SetScript("OnShow", function()
		if frame.wantsModel then
			model:Show() -- its side panel came back
		end
	end)
	frame:SetScript("OnHide", function(self)
		model:Hide() -- with the card, also when only its side panel hides
		if not self:IsShown() then
			closed() -- Escape, "Back" (not its side panel hiding: then it is still open)
		end
	end)
	ns.Map.Listen(function(what)
		if what == "hidden" then
			ResultDetails.Close()
		end
	end)
end

-- A source row of an item that is a creature (Cabeza de Ivar: Ivar el
-- Hediondo) opens the creature's own card: its model, kills and zones
function ResultDetails.Resolve(result)
	local entry = result and result.item and result.item.entry
	if not (entry and result.parent and entry.kind == "npc") then
		return result
	end
	local npc = tonumber(tostring(entry.id or ""):match("(%d+)$"))
	local item = npc and ns.Index and ns.Index.Find and ns.Index.Find("creatures:" .. npc)
	return item and { item = item } or result
end

function ResultDetails.Open(result)
	result = ResultDetails.Resolve(result)
	if ns.QuestWindow and ns.QuestWindow.IsShown() then
		ns.QuestWindow.Close() -- one card at a time
	end
	local body = ns.SidePanel.ShowDetails()
	if not frame then
		build()
	end
	open = true
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", body, "TOPLEFT")
	frame:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT")
	frame:Show()
	frame.noModel, frame.allSources = nil, nil
	ResultDetails.Render(result)
	frame.Scroll:SetVerticalScroll(0)
	return true
end

-- A click on a source: the card closes and the search box looks for it
function ResultDetails.Search(name)
	ResultDetails.Close()
	if ns.Results and ns.Results.UseSuggestion then
		ns.Results.UseSuggestion({ text = name })
	end
end

function ResultDetails.Close()
	if frame then
		frame:Hide()
		closed()
	end
end

function ResultDetails.IsShown()
	return open
end

-- "Show details" in the menu of every result that isn't a quest
local function isQuest(result)
	local entry = result and result.item and result.item.entry
	return entry ~= nil and type(entry.questID) == "number"
end

ns.Menu.Add({
	id = "details",
	order = 15,
	text = L.MENU_QUEST_DETAILS,
	IsAvailable = function(result)
		return result ~= nil and result.item ~= nil and not isQuest(result)
	end,
	OnClick = ResultDetails.Open,
})
