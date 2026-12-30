-- MapScout: the side panel beside the world map (#410), where the search and
-- the details of a result live, so they never cover the map.
--   * Quest panel unfolded (windowed map): a side tab with MapScout's icon
--     among the side tabs shown beside the quest panel (the game's or
--     other addons': EasyFind and Spoken_Places put theirs there), in the
--     first place of their column. Clicking it lays our panel over the quest panel's content;
--     clicking it again, another tab, or Esc in an empty box takes it away.
--   * Quest panel folded, or not there (windowed map): our panel outside the
--     map, where the quest panel unfolds (after any window another addon hangs
--     there, such as Spoken_Places' "Historia del lugar"; on the map's left
--     when the screen has no room), as tall as the map, always while the map
--     is open.
--   * Maximized map: the search stays in the title strip (UI/SearchBar.lua)
--     with its list dropping down; the panel only shows a result's details.
-- On top, the search box (moved here by UI/SearchBar.lua); below it, the
-- results while searching (UI/Results.lua), a result's details (UI/QuestWindow.lua:
-- "Back" returns to the list as it was), or a short note.
-- Only our own frames: the game's and other addons' frames are only read for
-- where they are, never changed (no taint), with one exception: while ours is
-- chosen, the glow of the tab that was chosen before fades (only its alpha,
-- given back as it was), so only one tab looks chosen. Where things are is looked at a few
-- times a second while the map is open: nothing tells us when another addon
-- moves its windows or tabs.

local _, ns = ...
local L = ns.L

local SidePanel = {}
ns.SidePanel = SidePanel

SidePanel.WIDTH = 340 -- outside the map (wider than the game's quest details, 308: the cards' rows, #754)
SidePanel.TOP_HEIGHT = 36 -- the strip with the box
SidePanel.TITLE_HEIGHT = 23 -- the map's title bar above its map area (a 22-high bar and its 1-pixel frame)
SidePanel.BOTTOM_EDGE = 6
SidePanel.BESIDE_SLACK = 30 -- how far from the map's edge a window beside it may start
SidePanel.WATCH_EVERY = 0.25 -- seconds between looks at where things are
SidePanel.TAB_SIZE = { 43, 55 } -- a side tab, when there is no other to copy
SidePanel.TAB_GAP = 3 -- between side tabs
SidePanel.TAB_FIRST = { 5, -28 } -- the first side tab, from the quest panel's top right
SidePanel.TAB_MAX = 90 -- larger than this, a frame beside the quest panel isn't a side tab
SidePanel.TAB_MIN = 20
SidePanel.TAB_INSET = 10 -- how far into the quest panel a side tab may start (EasyFind 5.15's: 9)

local TAB_ART = {
	tab = "QuestLog-tab-side",
	selected = "QuestLog-Tab-side-Glow-Select",
	hover = "QuestLog-Tab-side-Glow-hover",
}
local ICON = "Interface\\AddOns\\MapScout\\Media\\icon"

local panel, tab, driver
local selected = false -- the tab is chosen (quest panel unfolded)
local details = false -- a result's details are shown
local mode -- "tab" | "beside" | "maximized", as last laid out
local where -- what the panel was docked to, to move it only when that changes
local tabOver -- the side tab ours sits above (false: alone)
local others = {} -- the side tabs of others, last seen
local faded = {} -- the glows of others' tabs faded while ours is chosen

-- Pure decisions (tested) ---------------------------------------------------------

-- Where the search lives: "maximized" (the title strip), "tab" (the quest
-- panel is unfolded beside the map) or "beside" (outside the map)
function SidePanel.ModeFor(maximized, questPanelBeside)
	if maximized then
		return "maximized"
	end
	return questPanelBeside and "tab" or "beside"
end

-- Is the panel shown? Maximized, only for details; with the tab, while it is
-- chosen; beside the map, always.
function SidePanel.ShownFor(how, isSelected, showingDetails)
	if how == "maximized" then
		return showingDetails == true
	elseif how == "tab" then
		return isSelected == true
	end
	return true
end

-- Is this frame beside the quest panel's right edge ({ left, right, top,
-- bottom, follows }) one of the side tabs? follows: it hangs from ours, so
-- ours never goes by it, or the two would chase each other.
function SidePanel.IsSideTab(each, edge)
	local width, height = each.right - each.left, each.top - each.bottom
	return not each.follows and each.left >= edge - SidePanel.TAB_INSET and each.left <= edge + SidePanel.TAB_MAX
		and width >= SidePanel.TAB_MIN and width <= SidePanel.TAB_MAX
		and height >= SidePanel.TAB_MIN and height <= SidePanel.TAB_MAX
end

-- The highest side tab (ours copies its size). nil: none.
function SidePanel.HighestTab(frames, edge)
	local highest
	for _, each in ipairs(frames) do
		if SidePanel.IsSideTab(each, edge) and (not highest or each.top > highest.top) then
			highest = each
		end
	end
	return highest
end

-- Reading the map ---------------------------------------------------------------

local function questMap()
	local frame = rawget(_G, "QuestMapFrame")
	return type(frame) == "table" and frame or nil
end

local function canvas()
	return WorldMapFrame.ScrollContainer or WorldMapFrame
end

-- Is the map's quest panel unfolded, beside the map? Folded, the game keeps it
-- "shown" but under the map, so where it is tells.
function SidePanel.QuestPanelBeside()
	local quests = questMap()
	local detailsFrame = quests and quests.DetailsFrame
	if type(detailsFrame) ~= "table" or not quests:IsVisible() then
		return false
	end
	local left, right = detailsFrame:GetLeft(), canvas():GetRight()
	return left ~= nil and right ~= nil and left >= right - 2
end

function SidePanel.IsMaximized()
	local map = WorldMapFrame
	if map and type(map.IsMaximized) == "function" then
		local ok, maximized = pcall(map.IsMaximized, map)
		return ok and maximized == true
	end
	return false
end

function SidePanel.Mode()
	return SidePanel.ModeFor(SidePanel.IsMaximized(), SidePanel.QuestPanelBeside())
end

-- Windows that hang beside the map's right edge, as tall as half the map or
-- more (another addon's panel; not small side tabs): the last one in that
-- row, else the map. Only read, whoever made them.
function SidePanel.BesideMap()
	local tall = (canvas():GetHeight() or 0) / 2
	local after, edge = WorldMapFrame, WorldMapFrame:GetRight()
	local skip = { [ns.Map.layer] = true, [questMap() or false] = true }
	local moved = true
	while moved and edge do
		moved = false
		for _, child in ipairs({ WorldMapFrame:GetChildren() }) do
			if not skip[child] and child ~= panel and child:IsVisible() then
				local left, right = child:GetLeft(), child:GetRight()
				if left and right and right > edge and left >= edge - 12 and left <= edge + SidePanel.BESIDE_SLACK
					and (child:GetHeight() or 0) >= tall then
					after, edge, moved = child, right, true
				end
			end
		end
	end
	return after
end

-- Does this frame hang from ours (directly)?
local function follows(frame)
	for i = 1, frame.GetNumPoints and frame:GetNumPoints() or 0 do
		local _, relative = frame:GetPoint(i)
		if relative == tab then
			return true
		end
	end
	return false
end

-- The side tabs others show beside the quest panel (the quest panel's
-- children and the map's), only read
local function sideTabs()
	local list = {}
	others = {}
	for _, parent in ipairs({ questMap() or false, WorldMapFrame }) do
		if parent then
			for _, child in ipairs({ parent:GetChildren() }) do
				if child ~= tab and child ~= panel and child ~= ns.Map.layer and child:IsVisible() then
					local left, right, top, bottom = child:GetLeft(), child:GetRight(), child:GetTop(), child:GetBottom()
					if left and right and top and bottom then
						list[#list + 1] = { frame = child, left = left, right = right, top = top, bottom = bottom,
							follows = follows(child) }
					end
				end
			end
		end
	end
	return list
end

-- Laying out ----------------------------------------------------------------------

-- The "chosen" glow of another side tab: the game's (SelectedTexture) or any
-- texture with the game's glow art (other addons draw theirs with it)
local function glowOf(other)
	local glow = rawget(other, "SelectedTexture")
	if type(glow) == "table" and glow.SetAlpha then
		return glow
	end
	for _, region in ipairs({ other:GetRegions() }) do
		if region.GetAtlas and region:GetAtlas() == TAB_ART.selected then
			return region
		end
	end
end

-- While ours is chosen, the other tabs don't look chosen (only one glows);
-- otherwise their glows are as they were
local function fadeOthers(on)
	if on then
		for _, other in ipairs(others) do
			local glow = glowOf(other)
			if glow and not faded[glow] then
				faded[glow] = true
				glow:SetAlpha(0)
			end
		end
		return
	end
	for glow in pairs(faded) do
		glow:SetAlpha(1)
	end
	faded = {}
end

local function placeTab()
	local quests = questMap()
	local edge = quests and quests:GetRight()
	if not edge then
		tab:Hide()
		return
	end
	local tabs = sideTabs()
	local first = SidePanel.HighestTab(tabs, edge)
	others = {}
	for _, each in ipairs(tabs) do
		if SidePanel.IsSideTab(each, edge) then
			others[#others + 1] = each.frame
		end
	end
	-- Always the first place of the column (where the game puts its first
	-- tab), as big as the others; their column starts under ours (EasyFind
	-- skips what hangs on the map's edge: that is why ours hangs from the map)
	local target = first and first.frame or false
	-- in line with their column (not just near the quest panel's edge)
	local x = first and first.left - edge or SidePanel.TAB_FIRST[1]
	if target ~= tabOver or math.abs(x - (tab.x or x + 1)) > 0.5 or not tab:IsShown() then
		tabOver, tab.x = target, x
		local width, height = SidePanel.TAB_SIZE[1], SidePanel.TAB_SIZE[2]
		if target then
			width, height = target:GetWidth(), target:GetHeight()
		end
		tab:SetSize(width, height)
		tab:ClearAllPoints()
		tab:SetPoint("TOPLEFT", quests, "TOPRIGHT", x, SidePanel.TAB_FIRST[2])
	end
	tab:Show()
end

local function dock(force)
	local quests = questMap()
	local over = quests and (quests.ContentsAnchor or quests)
	local key = over and SidePanel.QuestPanelBeside() and over or SidePanel.BesideMap()
	if key == where and not force then
		return
	end
	where = key
	panel:ClearAllPoints()
	-- from the top of the map's title bar to the bottom of its map area
	local area = canvas()
	local top = (area:GetTop() or 0) + SidePanel.TITLE_HEIGHT - (WorldMapFrame:GetTop() or 0)
	local height = (area:GetHeight() or 0) + SidePanel.TITLE_HEIGHT - SidePanel.BOTTOM_EDGE
	if key == over then
		-- over the quest panel, as wide as it and as tall as the map (its
		-- content reaches higher than the map's frame), from its top when it
		-- starts higher still (its search box and quest count, #614)
		local above = quests:GetTop() and (quests:GetTop() - (WorldMapFrame:GetTop() or 0)) - top
		if above and above > 0 then
			top, height = top + above, height + above
		end
		local left = (over:GetLeft() or 0) - (WorldMapFrame:GetLeft() or 0)
		panel:SetPoint("TOPLEFT", WorldMapFrame, "TOPLEFT", left, top)
		panel:SetWidth(over:GetWidth() or SidePanel.WIDTH)
		panel:SetHeight(height)
		return
	end
	-- outside the map, past any window another addon hangs there; on the
	-- map's left when the screen has no room
	local right, screen = key:GetRight(), UIParent:GetRight()
	local gap = key == WorldMapFrame and 0 or 2
	panel:SetWidth(SidePanel.WIDTH)
	if right and screen and right + gap + SidePanel.WIDTH > screen then
		panel:SetHeight(height)
		panel:SetPoint("TOPRIGHT", WorldMapFrame, "TOPLEFT", 0, top)
	elseif key ~= WorldMapFrame then
		-- as tall as that window and against it: one row of windows
		panel:SetPoint("TOPLEFT", key, "TOPRIGHT", gap, 0)
		panel:SetPoint("BOTTOMLEFT", key, "BOTTOMRIGHT", gap, 0)
	else
		panel:SetHeight(height)
		panel:SetPoint("TOPLEFT", WorldMapFrame, "TOPRIGHT", 0, top)
	end
end

-- What the body shows: the details, the results, the start page (an empty
-- box, #443) or the note (nothing for the start page)
local function fillBody()
	local results = ns.Results
	local listed = results and results.lines and #results.lines > 0
	-- the text of the last search run: one letter doesn't search (#503), so
	-- the start page or the list there was stays
	local last = ns.SearchBar.last
	local hasText = ns.SearchBar.box and ns.SearchBar.box:GetText() ~= ""
		and (last == nil or last.text ~= "" or not ns.Query.TooShort(ns.Query.Parse(ns.SearchBar.box:GetText())))
	local suggesting = ns.Suggestions and ns.Suggestions.IsShown() -- its list drops over the note
	local idle = not details and not (listed and hasText) and not suggesting
	local page = ns.StartPage.Show(idle and not hasText and mode ~= "maximized")
	panel.Note:SetShown(idle and not page)
end

-- Lays everything out for the map as it is now (force: the map changed size,
-- place the panel again even if it follows the same window). Returns true
-- when the panel changed mode, showed or hid.
function SidePanel.Update(force)
	if not panel then
		return false
	end
	local how = SidePanel.Mode()
	local changed = how ~= mode
	if how == "tab" and details then
		selected = true -- the quest panel unfolded under some details: they stay in view
	end
	if how == "tab" then
		placeTab()
		tab.Selected:SetShown(selected)
		fadeOthers(selected)
	else
		tab:Hide()
		tabOver = nil
		fadeOthers(false)
	end
	local show = ns.Map.IsShown() and SidePanel.ShownFor(how, selected, details)
	if show then
		-- laid out again also when it comes back into view: a resize while it
		-- was hidden (another side tab chosen) left it at its old size
		dock(force or changed or not panel:IsShown())
	end
	mode = how
	-- maximized, the box stays in the title strip: the body takes the whole panel
	panel.Top:SetShown(how ~= "maximized")
	panel.Body:ClearAllPoints()
	if how == "maximized" then
		panel.Body:SetPoint("TOPLEFT")
	else
		panel.Body:SetPoint("TOPLEFT", panel.Top, "BOTTOMLEFT", 0, -2)
	end
	panel.Body:SetPoint("BOTTOMRIGHT")
	if show ~= panel:IsShown() then
		panel:SetShown(show)
		changed = true
	end
	if changed then
		ns.SearchBar.Layout() -- the box moves between the title strip and the panel
		if ns.Results and ns.Results.Relayout then
			ns.Results.Relayout()
		end
	end
	fillBody()
	return changed
end

local function watch(self, elapsed)
	self.watched = (self.watched or 0) + elapsed
	if self.watched < SidePanel.WATCH_EVERY then
		return
	end
	self.watched = 0
	SidePanel.Update()
end

-- Public ----------------------------------------------------------------------------

-- Where the search box goes (UI/SearchBar.lua): "panel" (on top of it),
-- "hidden" (the tab isn't chosen) or nil (the title strip, as ever: maximized
-- map, or nothing laid out yet)
function SidePanel.SearchPlace()
	if not panel or mode == nil or mode == "maximized" then
		return nil
	end
	return panel:IsShown() and "panel" or "hidden"
end

-- The panel's area under the box (results and details go in it)
function SidePanel.Body()
	return panel and panel.Body
end

function SidePanel.Top()
	return panel and panel.Top
end

function SidePanel.Frame()
	return panel
end

function SidePanel.Tab()
	return tab
end

function SidePanel.IsSelected()
	return selected
end

-- The tab, chosen or not (only means something with the quest panel unfolded)
function SidePanel.Select(on)
	selected = on == true
	if not selected then
		details = false
		if ns.QuestWindow and ns.QuestWindow.IsShown() then
			ns.QuestWindow.Close()
		end
	end
	SidePanel.Update()
	if selected and mode == "tab" and ns.SearchBar.box then
		ns.SearchBar.box:SetFocus()
	end
end

-- A result's details take the body (the results list stays as it was, hidden)
function SidePanel.ShowDetails()
	if not panel then
		SidePanel.Create()
	end
	details = true
	if SidePanel.Mode() == "tab" then
		selected = true
	end
	if ns.Results and ns.Results.Suspend then
		ns.Results.Suspend()
	end
	SidePanel.Update()
	return panel.Body
end

function SidePanel.IsShowingDetails()
	return details
end

-- The details are gone ("Back", Esc): the list comes back as it was
function SidePanel.DetailsClosed()
	if not details then
		return
	end
	details = false
	SidePanel.Update()
	if ns.Results and ns.Results.Resume then
		ns.Results.Resume()
	end
	fillBody()
end

-- The results list was shown or hidden (UI/Results.lua): the note follows
function SidePanel.ResultsChanged()
	if panel then
		fillBody()
	end
end

-- A click while the tab is chosen: on another side tab, ours steps back
local function clicked()
	if not (selected and mode == "tab") then
		return
	end
	for _, other in ipairs(others) do
		if other:IsVisible() and other:IsMouseOver() then
			SidePanel.Select(false)
			return
		end
	end
end

-- Building --------------------------------------------------------------------------

local function hasAtlas(name)
	return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

local function art(parent, layer, atlas)
	local texture = parent:CreateTexture(nil, layer)
	if hasAtlas(atlas) then
		texture:SetAtlas(atlas)
	else
		texture:Hide()
	end
	return texture
end

-- The tab's art at its own size, centered, as the game draws its side tabs
-- (stretched to the frame, ours looked bigger than theirs)
local function tabArt(layer, atlas)
	local texture = tab:CreateTexture(nil, layer)
	if hasAtlas(atlas) then
		texture:SetAtlas(atlas, true)
		texture:SetPoint("CENTER")
	else
		texture:Hide()
	end
	return texture
end

local function buildTab()
	-- straight on the map (not on our layer): other addons that lay out side
	-- tabs look at what hangs from the map's edge and leave its place free
	tab = CreateFrame("Button", "MapScoutSideTab", WorldMapFrame)
	ns.SearchBar.Raise(tab)
	tab:SetSize(SidePanel.TAB_SIZE[1], SidePanel.TAB_SIZE[2])
	local background = tabArt("BACKGROUND", TAB_ART.tab)
	if not hasAtlas(TAB_ART.tab) then
		background:SetAllPoints()
		background:SetColorTexture(0.1, 0.08, 0.05, 0.9)
		background:Show()
	end
	local icon = tab:CreateTexture(nil, "ARTWORK")
	icon:SetTexture(ICON)
	icon:SetSize(22, 22)
	icon:SetPoint("CENTER")
	tab.Selected = tabArt("OVERLAY", TAB_ART.selected)
	tab.Selected:SetShown(false)
	tabArt("HIGHLIGHT", TAB_ART.hover)
	tab:SetScript("OnClick", function()
		SidePanel.Select(true) -- chosen again stays chosen, as the game's tabs (#564)
	end)
	tab:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(L.SIDE_PANEL_TAB)
		GameTooltip:Show()
	end)
	tab:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	tab:Hide()
end

function SidePanel.Create()
	if panel then
		return
	end
	panel = CreateFrame("Frame", "MapScoutSidePanel", ns.Map.layer)
	ns.SearchBar.Raise(panel)
	panel:SetSize(SidePanel.WIDTH, 456)
	panel:EnableMouse(true) -- clicks on it don't reach the map
	panel:Hide()

	local background = panel:CreateTexture(nil, "BACKGROUND")
	background:SetAllPoints()
	background:SetColorTexture(0.06, 0.045, 0.03, 1) -- opaque: the quest panel is under it
	local border = CreateFrame("Frame", nil, panel)
	border:SetPoint("TOPLEFT", -3, 4)
	border:SetPoint("BOTTOMRIGHT", 3, -3)
	border:SetFrameLevel(panel:GetFrameLevel() + 1)
	art(border, "BORDER", "QuestLog-frame"):SetAllPoints()

	local top = CreateFrame("Frame", nil, panel)
	top:SetPoint("TOPLEFT")
	top:SetPoint("TOPRIGHT")
	top:SetHeight(SidePanel.TOP_HEIGHT)
	local line = top:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(0.55, 0.45, 0.25, 0.6)
	line:SetHeight(1)
	line:SetPoint("BOTTOMLEFT", 8, 0)
	line:SetPoint("BOTTOMRIGHT", -8, 0)
	panel.Top = top

	local body = CreateFrame("Frame", nil, panel)
	body:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -2)
	body:SetPoint("BOTTOMRIGHT")
	body:SetFrameLevel(panel:GetFrameLevel() + 2)
	panel.Body = body

	local note = body:CreateFontString(nil, "ARTWORK", "GameFontDisable")
	note:SetPoint("TOPLEFT", 20, -24)
	note:SetPoint("TOPRIGHT", -20, -24)
	note:SetJustifyH("CENTER")
	note:SetWordWrap(true)
	note:SetText(L.SIDE_PANEL_EMPTY)
	panel.Note = note
	ns.StartPage.Create(body)

	buildTab()

	-- Looks at where things are while the map is open (a frame of ours on the
	-- layer: it runs only while the map is shown)
	driver = CreateFrame("Frame", nil, ns.Map.layer)
	driver:SetScript("OnUpdate", watch)
	if driver.Show then
		driver:Show()
	end
end

ns.Map.Listen(function(what)
	if what == "attached" then
		SidePanel.Create()
	elseif what == "shown" then
		-- the map opens on our tab (#484), unless the player wants the quest
		-- log first; without the cursor in the box, so M still closes the map
		local options = ns.db and ns.db.options
		if options and options.openOnSearch ~= false then
			selected = true
		end
		if ns.Results and ns.Results.CanWatchClicks() then
			ns.RegisterEvent("GLOBAL_MOUSE_DOWN", "SidePanel", clicked)
		end
		SidePanel.Update(true)
		C_Timer.After(0, function() -- once the map has laid out its quest panel
			SidePanel.Update()
			-- opened on a quest's details (Questie's tracker...): the game's
			-- log in front, or our window for it (#550, UI/QuestOpen.lua)
			if ns.QuestOpen then
				ns.QuestOpen.MapShown()
			end
		end)
	elseif what == "hidden" then
		ns.UnregisterEvent("GLOBAL_MOUSE_DOWN", "SidePanel")
		details = false
		SidePanel.Update()
	elseif what == "resized" then
		SidePanel.Update(true)
	end
end)
