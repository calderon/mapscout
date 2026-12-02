-- MapScout: the list of results under the search bar.
--   In <open map>          results in the open map (or inside it), with distance
--   Elsewhere
--     Continent › Zone     the rest, grouped, groups in the order of their best result
-- Each row: icon, name, subtitle (category · place) and, in this zone, distance.
-- A result with sources (an item: what it drops from) has a row for each one
-- under it, indented, the nearest first (up to MAX_SOURCES, then "... and N
-- more"); hovering or clicking one shows that source alone.
-- With text but no results, a short hint. The list has a limited height and
-- scrolls; rows are reused (#35 will only lay out the visible ones).
-- Hovering a row previews the place on the map (UI/Preview.lua); clicking
-- it goes there (UI/Waypoint.lua). A click anywhere else (the map, one of its
-- pins...) closes the list and leaves the box; clicking the box shows it again.
-- The list opens only when the box is used (typing, focus, Enter): searches
-- run by themselves (a provider finishing its build) never open it.

local _, ns = ...
local L = ns.L

local Results = {}
ns.Results = Results

Results.ROW_HEIGHT = 20
Results.HEADER_HEIGHT = 18
Results.MAX_VISIBLE_ROWS = 12
Results.WIDTH_EXTRA = 28 -- the gear and some air to the right of the box
Results.MIN_WIDTH = 300 -- never narrower, even when the box is
Results.DEFAULT_ICON = "Interface\\Icons\\INV_Misc_Map_01"
Results.MAX_SOURCES = 5 -- source rows under a result
Results.SOURCE_INDENT = 16

local rows = {} -- reused row frames
Results.lines = {} -- what is shown: { kind = "zone"|"elsewhere"|"group"|"result"|"empty"|"hint", ... }

-- Building the lines ------------------------------------------------------------

local function categoryName(item)
	local record = ns.Registry.Get(item.provider)
	if record and item.category then
		for _, category in ipairs(record.spec.categories or {}) do
			if category.id == item.category then
				return category.name
			end
		end
	end
	return record and record.spec.name
end

local function subtitle(result)
	local entry, parts = result.item.entry, {}
	parts[#parts + 1] = entry.subtitle or categoryName(result.item)
	if entry.roams or entry.route then
		parts[#parts + 1] = L.RESULTS_ROAMS -- one spot of its route, not where it is now
	end
	if entry.spots then
		local count = 0
		for _, list in ipairs(entry.spots) do
			count = count + #list.points / 2
		end
		parts[#parts + 1] = count == 1 and L.RESULTS_SPOT or L.RESULTS_SPOTS:format(count) -- may be at any of them
	end
	local place = ns.MapPlace(entry.mapID)
	if place and result.inZone and place.mapID ~= ns.Map.GetMapID() then
		parts[#parts + 1] = place.name -- a city or place inside the open map
	end
	return table.concat(parts, " · ")
end

local function categoryLabel(providerID, categoryID)
	local record = ns.Registry.Get(providerID)
	if record then
		for _, category in ipairs(record.spec.categories or {}) do
			if category.id == categoryID then
				return category.name
			end
		end
		return record.spec.name
	end
	return categoryID
end

-- "Nothing in Zones; showing all of Places"
local function widenedNote(widened)
	local narrowed, wide, seen = {}, {}, {}
	for _, filter in ipairs(widened) do
		narrowed[#narrowed + 1] = categoryLabel(filter.provider, filter.category)
		if not seen[filter.provider] then
			seen[filter.provider] = true
			local record = ns.Registry.Get(filter.provider)
			wide[#wide + 1] = record and record.spec.name or filter.provider
		end
	end
	return L.RESULTS_WIDENED:format(table.concat(narrowed, ", "), table.concat(wide, ", "))
end

-- The names of the @ filters of a query that are turned off in the options
local function disabledFilters(filters)
	local names = {}
	for _, filter in ipairs(filters or {}) do
		local record = ns.Registry.Get(filter.provider)
		if record and not record.enabled then
			names[#names + 1] = record.spec.name
		elseif record and filter.category and not ns.Registry.IsCategoryEnabled(filter.provider, filter.category) then
			names[#names + 1] = categoryLabel(filter.provider, filter.category)
		end
	end
	return names
end

-- The rows of a result's sources (an item's: what it drops from), the
-- nearest first (those whose distance can't be known last, in their order).
-- Each is a result of its own for the preview and the click, its parent the
-- result (what the history remembers).
function Results.AddSources(lines, result)
	local list = {}
	for i, source in ipairs(result.item.entry.sources) do
		list[i] = { source = source, order = i, yards = source.mapID and ns.EntryDistance(source) }
	end
	table.sort(list, function(a, b)
		if (a.yards ~= nil) ~= (b.yards ~= nil) then
			return a.yards ~= nil
		end
		if a.yards and a.yards ~= b.yards then
			return a.yards < b.yards
		end
		return a.order < b.order
	end)
	for i, each in ipairs(list) do
		if i > Results.MAX_SOURCES then
			lines[#lines + 1] = { kind = "more", text = L.RESULTS_MORE_SOURCES:format(#list - Results.MAX_SOURCES) }
			break
		end
		local item = { provider = result.item.provider, category = result.item.category, key = result.item.key,
			entry = each.source }
		lines[#lines + 1] = {
			kind = "result", source = true, text = each.source.name, subtitle = each.source.subtitle,
			distance = result.inZone and each.yards and ns.FormatDistance(each.yards) or nil,
			result = { item = item, inZone = result.inZone, parent = result },
		}
	end
end

-- Turns the engine's results into the lines of the list.
function Results.Build(results, query, stats)
	local lines = {}
	if #results == 0 then
		local off = disabledFilters(stats and stats.disabledByText or (query and query.filters))
		if #off > 0 then
			lines[1] = { kind = "empty", text = L.RESULTS_DISABLED:format(table.concat(off, ", ")) }
		elseif query and (query.text ~= "" or #query.filters > 0) then
			lines[1] = { kind = "empty", text = L.RESULTS_NONE }
			lines[2] = { kind = "hint", text = L.RESULTS_HINT }
		end
		return lines
	end

	if stats and stats.widened then
		lines[#lines + 1] = { kind = "hint", text = widenedNote(stats.widened) }
	end

	local openPlace = ns.MapPlace(ns.Map.GetMapID())
	local zone, groups, order = {}, {}, {}
	for _, result in ipairs(results) do
		if result.inZone then
			zone[#zone + 1] = result
		else
			local place = ns.MapPlace(result.item.entry.mapID)
			local key
			if not place then
				key = L.RESULTS_NO_PLACE
			elseif result.item.entry.isMap then
				-- a whole map: under the map above it (continents under the world)
				local parent = ns.MapPlace(place.parent)
				key = parent and parent.name or place.name
			else
				key = (place.continentName or "?") .. " › " .. place.zoneName
			end
			if not groups[key] then
				groups[key] = {}
				order[#order + 1] = key
			end
			table.insert(groups[key], result)
		end
	end

	local function addResult(result)
		local entry = result.item.entry
		local line = { kind = "result", result = result, text = entry.name, subtitle = subtitle(result) }
		if result.inZone and not entry.isMap then
			local yards = ns.EntryDistance(entry)
			line.distance = yards and ns.FormatDistance(yards)
		end
		lines[#lines + 1] = line
		if type(entry.sources) == "table" then
			Results.AddSources(lines, result)
		end
	end

	if #zone > 0 then
		lines[#lines + 1] = { kind = "zone", text = L.RESULTS_IN_ZONE:format(openPlace and openPlace.name or "?") }
		for _, result in ipairs(zone) do
			addResult(result)
		end
	end
	if #order > 0 then
		lines[#lines + 1] = { kind = "elsewhere", text = L.RESULTS_ELSEWHERE }
		for _, key in ipairs(order) do
			lines[#lines + 1] = { kind = "group", text = key }
			for _, result in ipairs(groups[key]) do
				addResult(result)
			end
		end
	end
	return lines
end

-- Frames -----------------------------------------------------------------------

local HEADER_COLOR = { 1, 0.82, 0 } -- the game's gold
local GROUP_COLOR = { 0.6, 0.6, 0.6 }

local function iconOf(item)
	local record = ns.Registry.Get(item.provider)
	return item.entry.icon or (record and record.spec.icon) or Results.DEFAULT_ICON
end

local function setIcon(texture, icon)
	if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(icon) then
		texture:SetAtlas(icon)
	else
		texture:SetTexture(icon)
	end
end

local function createRow(parent, index)
	local row = CreateFrame("Button", nil, parent)
	row:SetHeight(Results.ROW_HEIGHT)
	row.index = index
	row.Icon = row:CreateTexture(nil, "ARTWORK")
	row.Icon:SetSize(16, 16)
	row.Icon:SetPoint("LEFT", 4, 0)
	row.Name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.Name:SetPoint("LEFT", row.Icon, "RIGHT", 4, 0)
	row.Name:SetJustifyH("LEFT")
	row.Name:SetWordWrap(false)
	row.Sub = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	row.Sub:SetPoint("LEFT", row.Name, "RIGHT", 6, 0)
	row.Sub:SetJustifyH("LEFT")
	row.Sub:SetWordWrap(false)
	row.Distance = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	row.Distance:SetPoint("RIGHT", -4, 0)
	row.Sub:SetPoint("RIGHT", row.Distance, "LEFT", -4, 0)
	row.Highlight = row:CreateTexture(nil, "HIGHLIGHT")
	row.Highlight:SetAllPoints()
	row.Highlight:SetColorTexture(1, 1, 1, 0.08)
	-- Hover: preview on the map and tooltip (MapScout's own rows)
	row:SetScript("OnEnter", function(self)
		local line = self.line
		if not (line and line.kind == "result") then
			return
		end
		ns.Preview.Show(line.result.item.entry)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		ns.Preview.FillTooltip(GameTooltip, line.result, line.subtitle, line.distance)
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", function()
		ns.Preview.Hide()
		GameTooltip:Hide()
	end)
	-- Click: go there (the right button is for the menu, #61)
	row:RegisterForClicks("LeftButtonUp")
	row:SetScript("OnClick", function(self)
		local line = self.line
		if line and line.kind == "result" then
			ns.Waypoint.Go(line.result, ns.SearchBar.box:GetText())
		end
	end)
	return row
end

local function fillRow(row, line)
	row.line = line
	local isResult = line.kind == "result"
	row:SetHeight(isResult and Results.ROW_HEIGHT or Results.HEADER_HEIGHT)
	row:EnableMouse(isResult)
	row.Icon:SetShown(isResult)
	row.Sub:SetShown(isResult)
	row.Distance:SetShown(isResult and line.distance ~= nil)
	row.Name:ClearAllPoints()
	row.Icon:ClearAllPoints()
	row.Icon:SetPoint("LEFT", line.source and 4 + Results.SOURCE_INDENT or 4, 0)
	if isResult then
		setIcon(row.Icon, iconOf(line.result.item))
		row.Name:SetPoint("LEFT", row.Icon, "RIGHT", 4, 0)
		if line.result.item.entry.dimmed then -- e.g. a flight master not known yet
			row.Name:SetTextColor(0.6, 0.6, 0.6)
		else
			row.Name:SetTextColor(1, 1, 1)
		end
		row.Sub:SetText(line.subtitle or "")
		row.Distance:SetText(line.distance or "")
	elseif line.kind == "empty" or line.kind == "hint" then
		-- notes wrap onto more lines when they don't fit (the row grows)
		row.Name:SetPoint("TOPLEFT", 4, -3)
		row.Name:SetPoint("RIGHT", row, "RIGHT", -4, 0)
		row.Name:SetTextColor(HEADER_COLOR[1], HEADER_COLOR[2], HEADER_COLOR[3])
	else
		row.Name:SetPoint("LEFT", (line.kind == "group" and 12) or (line.kind == "more" and 24 + Results.SOURCE_INDENT) or 4, 0)
		local color = (line.kind == "group" or line.kind == "more") and GROUP_COLOR or HEADER_COLOR
		row.Name:SetTextColor(color[1], color[2], color[3])
	end
	local wraps = line.kind == "empty" or line.kind == "hint"
	row.Name:SetWordWrap(wraps)
	row.Name:SetText(line.text)
	if wraps then
		row.height = math.max(Results.HEADER_HEIGHT, (row.Name:GetStringHeight() or 0) + 6)
	else
		row.height = isResult and Results.ROW_HEIGHT or Results.HEADER_HEIGHT
	end
	row:SetHeight(row.height)
	row:Show()
end

function Results.Create()
	if Results.frame then
		return
	end
	local frame = CreateFrame("Frame", "MapScoutResults", ns.Map.layer, "BackdropTemplate")
	ns.SearchBar.Raise(frame, 5)
	if frame.SetBackdrop then
		frame:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		frame:SetBackdropColor(0.05, 0.05, 0.05, 0.92)
		frame:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
	end
	frame:EnableMouse(true) -- clicks on the list don't go through to the map
	frame:Hide()
	-- Clicks are only watched while the list is open (MapScout's own frame)
	frame:SetScript("OnShow", function()
		if Results.CanWatchClicks() then
			ns.RegisterEvent("GLOBAL_MOUSE_DOWN", "Results", Results.ClickedSomewhere)
		end
	end)
	frame:SetScript("OnHide", function()
		ns.UnregisterEvent("GLOBAL_MOUSE_DOWN", "Results")
	end)

	local scroll = CreateFrame("ScrollFrame", "MapScoutResultsScroll", frame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 4, -4)
	scroll:SetPoint("BOTTOMRIGHT", -26, 4)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(1, 1)
	scroll:SetScrollChild(content)
	-- The template shows its scroll bar on its own when the range changes:
	-- put back what the list decided (shown only when it doesn't fit).
	scroll:HookScript("OnScrollRangeChanged", function()
		Results.UpdateScrollBar()
	end)

	Results.frame, Results.scroll, Results.content = frame, scroll, content
end

local SCROLL_BAR_SPACE = 22 -- room the scroll bar takes on the right

-- The template's scroll bar, if this client's template has one
local function scrollBar()
	local bar = Results.scroll and Results.scroll.ScrollBar
	return type(bar) == "table" and bar or nil
end

-- Shows the scroll bar only when the list doesn't fit, and gives its room
-- back to the rows when it is hidden.
function Results.UpdateScrollBar()
	local bar = scrollBar()
	if bar then
		bar:SetShown(Results.overflows == true)
	end
end

-- Live distances --------------------------------------------------------------
-- While the list is open, the distances of the rows in this zone follow the
-- player: checked every half second, worked out again only after moving.

Results.DISTANCE_EVERY = 0.5 -- seconds
Results.MOVED_YARDS = 1 -- less than this: not worth updating

local ticker, lastX, lastY

function Results.UpdateDistances()
	local px, py
	if UnitPosition then
		px, py = UnitPosition("player") -- not "UnitPosition and UnitPosition()": that keeps only px
	end
	if not px then
		return false
	end
	if lastX and math.abs(px - lastX) < Results.MOVED_YARDS and math.abs(py - lastY) < Results.MOVED_YARDS then
		return false -- hasn't moved
	end
	lastX, lastY = px, py
	for _, row in ipairs(rows) do
		local line = row.line
		if line and line.kind == "result" and line.distance then
			local entry = line.result.item.entry
			local yards = ns.EntryDistance(entry)
			line.distance = yards and ns.FormatDistance(yards) or line.distance
			row.Distance:SetText(line.distance)
		end
	end
	return true
end

local function stopDistances()
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
end

local function startDistances(lines)
	stopDistances()
	lastX, lastY = nil, nil
	for _, line in ipairs(lines) do
		if line.distance then
			ticker = C_Timer.NewTicker(Results.DISTANCE_EVERY, Results.UpdateDistances)
			if UnitPosition then
				lastX, lastY = UnitPosition("player") -- the distances were just worked out from here
			end
			return
		end
	end
end

function Results.IsFollowingDistances()
	return ticker ~= nil
end

-- Shows these lines (or hides the list when there are none).
function Results.Show(lines)
	Results.lines = lines
	local frame = Results.frame
	if not frame then
		return
	end
	if #lines == 0 then
		stopDistances()
		frame:Hide()
		return
	end
	local box = ns.SearchBar.box
	local width = math.max(box:GetWidth() + Results.WIDTH_EXTRA, Results.MIN_WIDTH)
	-- In the title strip the bar is at the map's right edge: the list lines up
	-- with the right edge of the box and grows to the left, so it stays over
	-- the map. Inside, it hangs from the box.
	frame:ClearAllPoints()
	if ns.SearchBar.placement == "title" then
		frame:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 0, -2)
	else
		frame:SetPoint("TOPLEFT", box, "BOTTOMLEFT", -6, -2)
	end
	local maxHeight = Results.MAX_VISIBLE_ROWS * Results.ROW_HEIGHT
	local scroll, content = Results.scroll, Results.content

	-- Lays the rows out for a width; notes that wrap make their rows taller,
	-- so the height is known only after filling them
	local function layout(inner)
		local y = 0
		for i, line in ipairs(lines) do
			local row = rows[i] or createRow(content, i)
			rows[i] = row
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
			row:SetWidth(inner) -- before filling: wrapping depends on it
			fillRow(row, line)
			y = y + row.height
		end
		return y
	end
	local y = layout(width - 8)
	Results.overflows = y > maxHeight
	if Results.overflows then
		y = layout(width - 8 - SCROLL_BAR_SPACE) -- narrower, room for the scroll bar
	end
	local inner = width - 8 - (Results.overflows and SCROLL_BAR_SPACE or 0)
	scroll:ClearAllPoints()
	scroll:SetPoint("TOPLEFT", 4, -4)
	scroll:SetPoint("BOTTOMRIGHT", -4 - (Results.overflows and SCROLL_BAR_SPACE or 0), 4)
	for i = #lines + 1, #rows do
		rows[i]:Hide()
		rows[i].line = nil
	end
	content:SetSize(inner, y)
	frame:SetSize(width, math.min(y, maxHeight) + 8)
	scroll:SetVerticalScroll(0)
	Results.UpdateScrollBar()
	frame:Show()
	startDistances(lines)
end

function Results.Hide()
	stopDistances()
	if Results.frame then
		Results.frame:Hide()
	end
	ns.Preview.Hide()
end

function Results.IsShown()
	return Results.frame ~= nil and Results.frame:IsShown() == true
end

-- Does this client tell about every mouse click? (GLOBAL_MOUSE_DOWN)
function Results.CanWatchClicks()
	return C_EventUtils ~= nil and C_EventUtils.IsEventValid ~= nil
		and C_EventUtils.IsEventValid("GLOBAL_MOUSE_DOWN") == true
end

-- A click while the list is open: outside the list and the bar, close the list
-- and leave the box (the text stays; clicking the box shows the list again)
function Results.ClickedSomewhere()
	local box = ns.SearchBar.box
	if Results.frame:IsMouseOver() or (box and box:IsMouseOver()) then
		return
	end
	Results.Hide()
	if box then
		box:ClearFocus()
	end
end

-- The first result shown (what Enter goes to), or nil
function Results.FirstResult()
	for _, line in ipairs(Results.lines) do
		if line.kind == "result" then
			return line.result
		end
	end
end

-- Rows created so far (reused between searches)
function Results.RowCount()
	return #rows
end

-- Wiring ------------------------------------------------------------------------

ns.Map.Listen(function(what)
	if what == "attached" then
		Results.Create() -- the bar, registered first, already exists
	elseif what == "hidden" then
		Results.Hide()
	end
end)

-- A quiet search (nobody used the box: something changed in what can be
-- found) only refreshes a list already open or a box in use; it never opens it.
ns.SearchBar.Listen(function(results, query, stats)
	if stats and stats.quiet and not Results.IsShown() then
		local box = ns.SearchBar.box
		if not (box and box:HasFocus()) then
			return
		end
	end
	Results.Show(Results.Build(results, query, stats))
end)
