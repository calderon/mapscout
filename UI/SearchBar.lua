-- MapScout: the search bar in the world map.
-- A search box with the game's own look (SearchBoxTemplate: magnifier,
-- placeholder, clear button) and a gear button, in the map's title strip:
-- right after the zone path (breadcrumbs), just left of the map's ▲ button,
-- where Blizzard puts its own quest log search box. Nothing of the map covers
-- it there (the zone label Blizzard shows on hover is at the top of the map).
-- The box takes the room left by the zone path, which changes with the map
-- (longer names, more steps); with too little room it goes inside the map,
-- top left, next to Blizzard's round buttons.
-- Typing searches after a short pause (debounce), so fast typing runs one
-- search, not one per letter. Esc clears the text, then leaves the box: it
-- never closes the map by accident (the box has the keyboard while focused).
-- On the windowed map the bar lives on top of MapScout's side panel instead
-- (UI/SidePanel.lua, #410).
-- The keyboard also walks the results (#56): Up/Down select a row (also a
-- group, a continent, "Show N more", #465), Tab the first of the next group
-- (Shift+Tab back), Enter goes to the selected one (or the first), or does
-- what a click on that row does; Right/Left unfold and fold it. No Alt+number (#464: on a Mac, Option+number types a
-- letter, "@" on a Spanish keyboard, and Cmd+number fires the action bar). While the @ suggestions are
-- open (UI/Suggestions.lua), Up/Down, Tab, Enter and Esc are theirs. The
-- same list shows the recent searches in an empty box (#58). While the box
-- has the focus no key reaches the game.
-- Other modules (the results list) hear every search with ns.SearchBar.Listen.

local _, ns = ...
local L = ns.L

local SearchBar = {}
ns.SearchBar = SearchBar

SearchBar.DEBOUNCE = 0.15 -- seconds of pause before searching
SearchBar.WIDTH = 260 -- widest box
SearchBar.MIN_WIDTH = 140 -- narrower than this, the bar goes inside the map
SearchBar.TITLE_X, SearchBar.TITLE_Y = -30, 11 -- gear: left of the ▲ button, above the map's top edge
SearchBar.INSIDE_X, SearchBar.INSIDE_Y = 42, -8 -- inside the map, after Blizzard's round buttons
SearchBar.CRUMB_GAP = 12 -- space kept after the last step of the zone path

local listeners = {} -- fn(results, query, stats)
local timer
local timerQuiet = false -- the pending search is a quiet one (see Search)
local live = false -- /ms debug bar live: print every search

function SearchBar.Listen(fn)
	listeners[#listeners + 1] = fn
end

-- Runs the search for the bar's current text now and tells the listeners.
-- quiet: a search nobody asked for (something changed in what can be found);
-- it refreshes the results but doesn't open the list (stats.quiet).
function SearchBar.Search(quiet)
	if timer then
		timer:Cancel()
		timer = nil
	end
	local box = SearchBar.box
	local text = box and box:GetText() or ""
	local query = ns.Query.Parse(text)
	if ns.Query.TooShort(query) then
		return -- one letter (#503): nothing changes, what was shown stays
	end
	local start = debugprofilestop()
	local results, stats
	if ns.Suggest.OnlyWord(text) then
		-- "@mi": wait for the word to be chosen or for more text (stats.waiting)
		results, stats = {}, { waiting = true }
	else
		-- only what the index has built: the rest is built in steps and found
		-- when it is (#490)
		results, stats = ns.Engine.Search(query, { zoneMapID = ns.Map.GetMapID(), ready = true })
	end
	stats.ms = debugprofilestop() - start
	stats.quiet = quiet == true or nil
	SearchBar.last = { text = text, query = query, results = results, stats = stats }
	for _, fn in ipairs(listeners) do
		ns.API.SafeCall(fn, results, query, stats)
	end
	if live then
		ns.Print(L.DEBUG_BAR_LIVE:format(text, #results, stats.ms))
	end
end

-- quiet: see Search. A typed search pending stays a typed one.
local function schedule(quiet)
	timerQuiet = quiet == true and (timer == nil or timerQuiet)
	if timer then
		timer:Cancel()
	end
	timer = C_Timer.NewTimer(SearchBar.DEBOUNCE, function()
		SearchBar.Search(timerQuiet)
	end)
end

-- A search still waiting for its pause runs now: the keys act on the list
-- of what is typed, not on the one before
local function flush()
	if timer then
		SearchBar.Search(timerQuiet)
	end
end

-- The @ suggestions (UI/Suggestions.lua): open, and follow the cursor
local function suggesting()
	return ns.Suggestions ~= nil and ns.Suggestions.IsShown()
end

-- A result's menu opened from the keyboard (UI/MenuKeys.lua): it has the keys
local function menuKeys()
	return ns.MenuKeys ~= nil and ns.MenuKeys.IsOpen()
end

local function suggest()
	if ns.Suggestions then
		ns.Suggestions.Update()
	end
end

-- The gear: the options panel once it exists (#49); for now, the help.
local function openOptions()
	if ns.OpenOptions then
		ns.OpenOptions()
	else
		ns.HandleSlash("help")
	end
end

-- Right edge of the last visible step of the map's zone path, or nil
local function lastCrumbRight()
	local nav = WorldMapFrame and WorldMapFrame.NavBar
	local list = type(nav) == "table" and nav.navList
	if type(list) ~= "table" then
		return nil
	end
	if nav.IsVisible and not nav:IsVisible() then
		return nil -- hidden (another addon draws its own, shorter path): its steps keep a stale size
	end
	local right
	for _, button in ipairs(list) do
		if type(button) == "table" and button:IsShown() then
			local r = button:GetRight()
			if r and (not right or r > right) then
				right = r
			end
		end
	end
	return right
end

-- Where the gear's right edge goes: at 'right', or further left until it
-- overlaps none of the buttons in the title strip (each { left, right }),
-- with 'gap' between them. Pure, for the tests.
function SearchBar.GearRight(right, width, buttons, gap)
	for _ = 1, #buttons + 1 do
		local moved = false
		for _, button in ipairs(buttons) do
			if button[1] < right + gap and button[2] > right - width - gap then
				right = button[1] - gap
				moved = true
			end
		end
		if not moved then
			break
		end
	end
	return right
end

SearchBar.BUTTON_MAX = 48 -- larger than this, a frame in the title strip isn't a button
SearchBar.BUTTON_GAP = 4

-- The small buttons other than MapScout's in the title strip, at the gear's
-- height ({ left, right } in the layer's units): the map's own (maximize,
-- close) and those other addons put there. Only looked at, never changed.
local function titleButtons(layer, gear)
	local buttons = {}
	local layerScale = layer:GetEffectiveScale()
	local top = layer:GetTop()
	if not (top and layerScale and layerScale > 0) then
		return buttons
	end
	local rowTop, rowBottom = top + SearchBar.TITLE_Y + gear:GetHeight() / 2, top + SearchBar.TITLE_Y - gear:GetHeight() / 2
	local parents = { WorldMapFrame, WorldMapFrame.BorderFrame, WorldMapFrame.ScrollContainer }
	for _, parent in ipairs(parents) do
		if type(parent) == "table" and parent.GetChildren then
			for _, child in ipairs({ parent:GetChildren() }) do
				if child ~= layer and child.IsVisible and child:IsVisible() and child.GetLeft then
					local k = child:GetEffectiveScale() / layerScale
					local left, right = child:GetLeft(), child:GetRight()
					local bottom, childTop = child:GetBottom(), child:GetTop()
					if left and right and bottom and childTop then
						left, right, bottom, childTop = left * k, right * k, bottom * k, childTop * k
						if right - left <= SearchBar.BUTTON_MAX and childTop - bottom <= SearchBar.BUTTON_MAX
							and bottom < rowTop and childTop > rowBottom then
							buttons[#buttons + 1] = { left, right }
						end
					end
				end
			end
		end
	end
	return buttons
end

-- On top of MapScout's side panel (UI/SidePanel.lua, windowed map): the box
-- fills the strip, the gear at its right; hidden while the panel is (its tab
-- not chosen)
local function layoutInPanel(place)
	local box, gear = SearchBar.box, SearchBar.gear
	SearchBar.placement = place
	box:ClearAllPoints()
	gear:ClearAllPoints()
	if place == "hidden" then
		box:ClearFocus()
		box:Hide()
		gear:Hide()
		return
	end
	local top = ns.SidePanel.Top()
	SearchBar.Raise(box, SearchBar.IN_PANEL)
	SearchBar.Raise(gear, SearchBar.IN_PANEL)
	gear:SetPoint("RIGHT", top, "RIGHT", -12, 0)
	box:SetPoint("LEFT", top, "LEFT", 18, 0)
	box:SetPoint("RIGHT", gear, "LEFT", -8, 0)
	box:Show()
	gear:Show()
end

-- Places the bar: in the side panel when it holds the search; else in the
-- title strip when the zone path leaves room for it, otherwise inside the
-- map. Only MapScout's frames move.
local function layout()
	local box, gear, layer = SearchBar.box, SearchBar.gear, ns.Map.layer
	local place = ns.SidePanel and ns.SidePanel.SearchPlace()
	if place then
		layoutInPanel(place)
		return
	end
	box:Show()
	gear:Show()
	SearchBar.Raise(box)
	SearchBar.Raise(gear)
	gear:ClearAllPoints()
	local x = SearchBar.TITLE_X
	local layerRight = layer.GetRight and layer:GetRight()
	if layerRight then
		-- Left of the map's buttons (maximize moves when the map is maximized)
		-- and of any other addon's button there, never on top of them
		local ok, buttons = pcall(titleButtons, layer, gear)
		if ok then
			x = SearchBar.GearRight(layerRight + x, gear:GetWidth(), buttons, SearchBar.BUTTON_GAP) - layerRight
		end
	end
	gear:SetPoint("RIGHT", layer, "TOPRIGHT", x, SearchBar.TITLE_Y)
	local width = SearchBar.WIDTH
	local gearLeft, crumbRight = gear:GetLeft(), lastCrumbRight()
	if gearLeft and crumbRight then
		width = math.min(width, gearLeft - 4 - crumbRight - SearchBar.CRUMB_GAP)
	end
	box:ClearAllPoints()
	if width >= SearchBar.MIN_WIDTH then
		SearchBar.placement = "title"
		box:SetPoint("RIGHT", gear, "LEFT", -4, 0)
		box:SetWidth(width)
	else
		SearchBar.placement = "inside"
		box:SetPoint("TOPLEFT", layer, "TOPLEFT", SearchBar.INSIDE_X, SearchBar.INSIDE_Y)
		box:SetWidth(SearchBar.WIDTH)
		gear:ClearAllPoints()
		gear:SetPoint("LEFT", box, "RIGHT", 4, 0)
	end
end
SearchBar.Layout = layout

-- The map's border (with its title strip) is drawn in a higher layer (strata)
-- than the map itself, and its parts (title background, buttons) sit at high
-- levels in it: the bar goes in the same strata, above the highest of them,
-- or the title strip hides it. Only MapScout's frames change.
SearchBar.LEVEL_ABOVE_BORDER = 10
SearchBar.IN_PANEL = 4 -- over the side panel (UI/SidePanel.lua), which is at 0

local function highestLevel(frame)
	local highest = frame:GetFrameLevel() or 0
	if frame.GetChildren then
		for _, child in ipairs({ frame:GetChildren() }) do
			if type(child) == "table" and child.GetFrameLevel then
				highest = math.max(highest, highestLevel(child))
			end
		end
	end
	return highest
end

function SearchBar.Raise(frame, extra)
	local border = WorldMapFrame and WorldMapFrame.BorderFrame
	if type(border) == "table" and border.GetFrameStrata then
		frame:SetFrameStrata(border:GetFrameStrata())
		frame:SetFrameLevel(highestLevel(border) + SearchBar.LEVEL_ABOVE_BORDER + (extra or 0))
	else
		frame:SetFrameLevel(ns.Map.layer:GetFrameLevel() + 10 + (extra or 0))
	end
end

-- Builds the bar on MapScout's map layer.
function SearchBar.Create()
	if SearchBar.box then
		return
	end
	local layer = ns.Map.layer
	local box = CreateFrame("EditBox", "MapScoutSearchBox", layer, ns.Caps.searchBox and "SearchBoxTemplate" or "InputBoxTemplate")
	box:SetSize(SearchBar.WIDTH, 20)
	SearchBar.Raise(box)
	box:SetAutoFocus(false)
	box:SetMaxLetters(80)
	-- Parts of the template (not in InputBoxTemplate, or in some clients)
	if type(box.Instructions) == "table" then
		box.Instructions:SetText(L.SEARCH_PLACEHOLDER)
	end

	-- MapScout's own box: the template's OnTextChanged (clear button, placeholder)
	-- is kept with HookScript; OnEscapePressed is ours.
	box:HookScript("OnTextChanged", function(self, userInput)
		if userInput and menuKeys() then
			ns.MenuKeys.Close() -- typing: back to searching
		end
		if userInput then
			-- typing: a card in the side panel (a quest's, a result's) steps
			-- aside so its results show (text MapScout puts in keeps it)
			if ns.QuestWindow and ns.QuestWindow.IsShown() then
				ns.QuestWindow.Close()
			end
			if ns.ResultDetails and ns.ResultDetails.IsShown() then
				ns.ResultDetails.Close()
			end
			schedule()
			suggest()
		end
	end)
	-- Up/Down: select a result; Tab: the next group (Shift+Tab: back).
	-- While @ suggestions are open, Up/Down choose one and Tab completes it.
	box:HookScript("OnArrowPressed", function(_, key)
		if menuKeys() then -- a result's menu from the keyboard (UI/MenuKeys.lua)
			local Keys = ns.MenuKeys
			if key == "UP" or key == "DOWN" then
				Keys.Move(key == "UP" and -1 or 1)
			elseif key == "RIGHT" then
				Keys.Right()
			elseif key == "LEFT" then
				Keys.Left()
			end
			return
		end
		if (key == "UP" or key == "DOWN") and suggesting() then
			ns.Suggestions.Move(key == "UP" and -1 or 1)
		elseif key == "LEFT" or key == "RIGHT" then
			-- a selected group row or continent: unfold (Right) or fold (Left) it (#465)
			if ns.Results and ns.Results.Fold(key == "RIGHT") then
				return
			end
			C_Timer.After(0, suggest) -- once the cursor has moved
		elseif key == "UP" or key == "DOWN" then
			flush()
			if ns.Results then
				ns.Results.Move(key == "UP" and -1 or 1)
			end
		end
	end)
	box:HookScript("OnTabPressed", function()
		if menuKeys() then
			ns.MenuKeys.Close()
			return
		end
		if suggesting() then
			ns.Suggestions.Accept(true) -- a recent search: back in the box, not there yet
			return
		end
		flush()
		if ns.Results then
			ns.Results.MoveGroup(IsShiftKeyDown())
		end
	end)
	-- Back to a box that still has text: show its results again. Empty: the
	-- recent searches (UI/Suggestions.lua)
	box:HookScript("OnEditFocusGained", function(self)
		if self:GetText() ~= "" then
			SearchBar.Search()
		end
		suggest()
	end)
	box:HookScript("OnEditFocusLost", function()
		-- a press on the list itself picks a word (UI/Suggestions.lua): keep it
		local list = ns.Suggestions and ns.Suggestions.frame
		if list and not (list:IsShown() and list:IsMouseOver()) then
			ns.Suggestions.Hide()
		end
	end)
	box:SetScript("OnEscapePressed", function(self)
		if menuKeys() then
			ns.MenuKeys.Close() -- back to the box, as it was
		elseif suggesting() then
			ns.Suggestions.Hide() -- the first Esc closes the suggestions
		elseif self:GetText() ~= "" then
			self:SetText("")
			ns.Preview.Unpin() -- the clicked result goes with the search
			SearchBar.Search()
		else
			-- empty: only out of the box, as the game's boxes; the next Esc is
			-- the game's (it closes the map). The side tab stays chosen (#572)
			self:ClearFocus()
		end
	end)
	box:SetScript("OnEnterPressed", function(self)
		if menuKeys() then
			ns.MenuKeys.Enter()
			return
		end
		if IsShiftKeyDown and IsShiftKeyDown() and not suggesting() then
			-- Shift+Enter: the selected result's menu (nothing when none is selected)
			flush()
			local row, result
			if ns.Results then
				row, result = ns.Results.SelectedRow()
			end
			if row and ns.MenuKeys then
				ns.MenuKeys.Open(row, result)
			end
			return
		end
		if suggesting() then
			ns.Suggestions.Accept()
			return
		end
		if timer or not (ns.Results and ns.Results.IsShown()) then
			SearchBar.Search() -- what is typed now
		elseif ns.Results.Activate() then
			return -- a selected header or link: what a click on it does (#465)
		end
		local chosen = ns.Results and ns.Results.Chosen()
		if chosen then
			ns.Waypoint.Go(chosen, self:GetText()) -- Enter: the selected result, or the first
		elseif ns.Results and ns.Results.Suggestion() then
			ns.Results.UseSuggestion(ns.Results.Suggestion()) -- nothing found: "Did you mean…?"
		end
	end)
	if type(box.clearButton) == "table" then
		box.clearButton:HookScript("OnClick", function()
			ns.Preview.Unpin()
			SearchBar.Search()
		end)
	end

	local gear = CreateFrame("Button", "MapScoutSettingsButton", layer)
	gear:SetSize(20, 20)
	SearchBar.Raise(gear)
	local atlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("questlog-icon-setting")
	if atlas then
		gear:SetNormalAtlas("questlog-icon-setting")
		gear:SetHighlightAtlas("questlog-icon-setting", "ADD")
	else
		gear:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
	end
	gear:SetScript("OnClick", openOptions)
	gear:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText(L.SETTINGS)
		GameTooltip:Show()
	end)
	gear:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)

	SearchBar.box, SearchBar.gear = box, gear
	layout()
end

-- The "Search the map" key binding (#586, Bindings.xml): the world map on
-- MapScout's tab with the cursor in the box; with the map open, only the
-- cursor. M keeps opening and closing the map without it (#484). In combat
-- the map isn't opened for the player: a chat line says so.
BINDING_HEADER_MAPSCOUT = "MapScout"
BINDING_NAME_MAPSCOUT_SEARCH = L.BINDING_SEARCH

function SearchBar.Key()
	if not ns.Map.IsShown() then
		if InCombatLockdown() or not (ns.Utilities and ns.Utilities.OpenMap()) then
			ns.Print(L.BINDING_SEARCH_COMBAT)
			return false
		end
	end
	-- once the map and its side panel are laid out (they choose their tab then)
	C_Timer.After(0, function()
		if ns.SidePanel and ns.SidePanel.Mode() == "tab" and not ns.SidePanel.IsSelected() then
			ns.SidePanel.Select(true)
		end
		if SearchBar.box then
			SearchBar.box:SetFocus()
		end
	end)
	return true
end

function MapScout_SearchKey() -- the game calls it by name (Bindings.xml)
	SearchBar.Key()
end

-- Something changed in what can be found (a provider turned on or off, new
-- entries, also when a provider finishes building, a category turned on or
-- off): the search typed in the bar runs again, after the same short pause,
-- quietly: it never opens the list by itself (providers finish building
-- while the map opens, and the list would cover the map).
ns.Registry.Listen(function(what)
	if what == "toggled" or what == "entries" or what == "categories" or what == "removed" then
		if SearchBar.box and SearchBar.box:GetText() ~= "" then
			schedule(true)
		end
	end
end)

-- A part of the index a search went without is built: search again, quietly
ns.Index.Listen(function(what)
	local last = SearchBar.last
	if not (SearchBar.box and SearchBar.box:GetText() ~= "") then
		return
	end
	if what == "built" and last and last.stats.partial then
		schedule(true) -- only when the list on show went without a part
	elseif what == "wanted" then
		schedule(true) -- what a quest wants goes first (#416)
	end
end)

ns.Map.Listen(function(what)
	if what == "attached" then
		SearchBar.Create()
	elseif what == "shown" then
		ns.Index.Warm() -- in steps, so the first letter typed doesn't pay for it
		C_Timer.After(0, layout) -- after the map has placed its zone path
	elseif what == "mapChanged" then
		if SearchBar.box then
			C_Timer.After(0, layout) -- the zone path changes with the map
		end
		-- another zone: search again so "In this zone" follows the map, only
		-- while the list is open (closed, it stays closed until the box is used)
		if SearchBar.box and SearchBar.box:GetText() ~= "" and ns.Results and ns.Results.IsShown() then
			SearchBar.Search()
		end
	elseif what == "hidden" then
		ns.Index.StopWarming() -- the rest when the map opens again, or at the first search
		if SearchBar.box then
			SearchBar.box:ClearFocus()
		end
	elseif what == "resized" and SearchBar.box then
		layout()
		C_Timer.After(0, layout) -- again once the map's buttons have moved too
	end
end)

-- /ms debug bar [live] ------------------------------------------------------------

local function describe(frame)
	if not frame then
		return "-"
	end
	local left, top = frame:GetLeft(), frame:GetTop()
	return ("%s %s at %s,%s size %sx%s %s/%s"):format(frame:IsShown() and "shown" or "hidden",
		frame:IsVisible() and "visible" or "not visible", tostring(left and math.floor(left)),
		tostring(top and math.floor(top)), tostring(math.floor(frame:GetWidth() or 0)),
		tostring(math.floor(frame:GetHeight() or 0)), tostring(frame:GetFrameStrata()), tostring(frame:GetFrameLevel()))
end

ns.RegisterDebug("bar", function(args)
	if args == "where" then
		ns.Print(("placement %s · box: %s · gear: %s"):format(tostring(SearchBar.placement), describe(SearchBar.box),
			describe(SearchBar.gear)))
		return
	end
	if args == "live" then
		live = not live
		ns.Print(live and L.DEBUG_BAR_LIVE_ON or L.DEBUG_BAR_LIVE_OFF)
		return
	end
	local last = SearchBar.last
	if not last then
		ns.Print(L.DEBUG_BAR_NOTHING)
		return
	end
	ns.Print(L.DEBUG_BAR_LIVE:format(last.text, #last.results, last.stats.ms))
end, L.DEBUG_BAR)
