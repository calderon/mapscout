-- MapScout: its page in the game's options (Options > AddOns > MapScout).
-- Opened with /ms (or /mapscout) alone and with the gear of the search bar.
-- Beside the version, a button opens the problem report (Core/Report.lua).
-- The page is registered at login but filled the first time it is shown.
-- In combat the game may block opening the options: then it opens as soon
-- as combat ends, with a note in chat.
-- Its sections (search categories, aliases, hidden results...) come with
-- their own issues and add themselves with ns.Options.AddSection.
-- The whole page scrolls as one (a single scroll bar): the sections are
-- built on Options.page, the scroll child, whose height follows its content
-- (sections that change height call Options.Relayout).

local ADDON_NAME, ns = ...
local L = ns.L

local Options = {}
ns.Options = Options

Options.SCROLL_BAR = 28 -- room for the scroll bar on the right
Options.BOTTOM = 16 -- space under the last section
Options.WHEEL_STEP = 40 -- pixels per notch of the mouse wheel (the game's template jumps half a page)
Options.WHEEL_SPEED = 14 -- how fast it glides there (share of the way per second)

local frame, category, scroll, page, last
local sections = {} -- fn(parent, previousAnchor) -> lastAnchor, in order
local built = false
local pendingOpen = false
local relayoutQueued = false

-- Modules add a block of the page: build(parent, anchor) returns the region
-- the next block goes under. Called only when the page is first shown.
function Options.AddSection(build)
	sections[#sections + 1] = build
end

-- The page's height: from its top to the bottom of the last section
local function fit()
	relayoutQueued = false
	if not (page and last) then
		return
	end
	local top, bottom = page:GetTop(), last:GetBottom()
	if top and bottom then
		page:SetHeight(math.max(1, top - bottom + Options.BOTTOM))
	end
end

-- A section changed height: fit the page to it once the game has laid it out
function Options.Relayout()
	if page and not relayoutQueued then
		relayoutQueued = true
		C_Timer.After(0, fit)
	end
end

local function build()
	built = true
	scroll = CreateFrame("ScrollFrame", "MapScoutOptionsScroll", frame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 0, 0)
	scroll:SetPoint("BOTTOMRIGHT", -Options.SCROLL_BAR, 0)
	page = CreateFrame("Frame", "MapScoutOptionsPage", scroll)
	-- the sections take their width from the page: give it one from the start
	page:SetSize(math.max(1, (frame:GetWidth() or 0) - Options.SCROLL_BAR), 1)
	scroll:SetScrollChild(page)
	scroll:SetScript("OnSizeChanged", function(_, width)
		page:SetWidth(width)
		Options.Relayout()
	end)
	-- the mouse wheel moves a little and glides, instead of jumping
	local target
	local function glide(self, elapsed)
		target = math.min(target, self:GetVerticalScrollRange() or 0) -- the page may have shrunk
		local current = self:GetVerticalScroll()
		local step = (target - current) * math.min(1, elapsed * Options.WHEEL_SPEED)
		if math.abs(target - current) < 0.5 then
			self:SetVerticalScroll(target)
			self:SetScript("OnUpdate", nil)
			target = nil
		else
			self:SetVerticalScroll(current + step)
		end
	end
	scroll:SetScript("OnMouseWheel", function(self, delta)
		local range = self:GetVerticalScrollRange() or 0
		target = math.max(0, math.min(range, (target or self:GetVerticalScroll()) - delta * Options.WHEEL_STEP))
		self:SetScript("OnUpdate", glide)
	end)
	Options.scroll, Options.page = scroll, page
	local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText(ADDON_NAME)
	Options.title = title -- sections may line up with it
	local version = page:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	version:SetPoint("LEFT", title, "RIGHT", 8, 0)
	version:SetText(L.VERSION:format(ns.VERSION))
	-- beside the version: a window with a report to paste on GitHub
	local report = CreateFrame("Button", "MapScoutOptionsReport", page, "UIPanelButtonTemplate")
	report:SetText(L.OPTIONS_REPORT)
	report:SetSize(170, 22)
	report:SetPoint("LEFT", version, "RIGHT", 16, 0)
	report:SetScript("OnClick", function()
		ns.Report.Open()
	end)
	local about = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	about:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -14)
	about:SetPoint("RIGHT", page, "RIGHT", -16, 0)
	about:SetJustifyH("LEFT")
	about:SetText(L.OPTIONS_ABOUT)
	local anchor = about
	for _, section in ipairs(sections) do
		local ok, nextAnchor = ns.API.SafeCall(section, page, anchor)
		if ok and nextAnchor then
			anchor = nextAnchor -- the next section goes under this one
		end
	end
	last = anchor
	Options.Relayout()
end

function Options.Create()
	if frame or not ns.Caps.settings then
		return
	end
	frame = CreateFrame("Frame", "MapScoutOptions")
	frame:Hide()
	frame:SetScript("OnShow", function()
		if not built then
			build()
		end
		Options.Relayout()
	end)
	category = Settings.RegisterCanvasLayoutCategory(frame, ADDON_NAME)
	Settings.RegisterAddOnCategory(category)
	Options.frame, Options.category = frame, category
end

local function categoryID()
	return category.GetID and category:GetID() or category.ID
end

-- Opens MapScout's page, or after combat if the game is in combat lockdown.
function Options.Open()
	if not category then
		ns.HandleSlash("help")
		return false
	end
	if InCombatLockdown() then
		if not pendingOpen then
			pendingOpen = true
			ns.Print(L.OPTIONS_AFTER_COMBAT)
			ns.RegisterEvent("PLAYER_REGEN_ENABLED", "Options", function()
				ns.UnregisterEvent("PLAYER_REGEN_ENABLED", "Options")
				pendingOpen = false
				Options.Open()
			end)
		end
		return false
	end
	Settings.OpenToCategory(categoryID())
	return true
end

ns.OpenOptions = Options.Open

ns.RegisterEvent("PLAYER_LOGIN", "Options", function()
	ns.UnregisterEvent("PLAYER_LOGIN", "Options")
	Options.Create()
end)
