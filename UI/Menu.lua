-- MapScout: the right-click menu of a result.
--   * Actions come from a list: MapScout's own (Menu.Add) and, later, other
--     addons' (RegisterResultAction, 2.0) go through the same one.
--   * Each action: id, text (a string or function(result)), order (lower
--     first, 100 by default), IsAvailable(result) (hidden when false),
--     OnClick(result). An action that fails is left out, never the menu.
--   * The menu is the game's modern one (MenuUtil), or the old drop-down
--     where it is missing, and opens right under the row, not at the cursor.
--   * result is the row's: { item = { entry, provider, ... } }; a source row
--     (an item's vendor or drop) also has result.parent, the item's.

local _, ns = ...
local L = ns.L

local Menu = {}
ns.Menu = Menu

Menu.DEFAULT_ORDER = 100

local actions = {} -- id -> action

-- Adds an action (or replaces the one with the same id)
function Menu.Add(action)
	assert(type(action) == "table" and type(action.id) == "string", "an action needs an id")
	assert(type(action.OnClick) == "function", "an action needs OnClick")
	assert(type(action.text) == "string" or type(action.text) == "function", "an action needs a text")
	actions[action.id] = action
end

function Menu.Remove(id)
	actions[id] = nil
end

-- Runs fn(result) for an action; nil when it fails (the error is reported)
local function ask(fn, result)
	local ok, value = ns.API.SafeCall(fn, result)
	if ok then
		return value
	end
end

-- The actions that apply to a result, in order: { { action, text }, ... }
function Menu.For(result)
	local list = {}
	for _, action in pairs(actions) do
		local available = true
		if action.IsAvailable then
			available = ask(action.IsAvailable, result) == true
		end
		local text = action.text
		if available and type(text) == "function" then
			text = ask(text, result)
		end
		if available and type(text) == "string" and text ~= "" then
			list[#list + 1] = { action = action, text = text, order = tonumber(action.order) or Menu.DEFAULT_ORDER }
		end
	end
	table.sort(list, function(a, b)
		if a.order ~= b.order then
			return a.order < b.order
		end
		return a.action.id < b.action.id
	end)
	return list
end

-- Opening it ------------------------------------------------------------------

local open -- the menu frame on screen, if any
local dropdown -- the old drop-down's frame, made the first time

-- Is the menu on screen? (a click on it must not close the results list)
function Menu.IsOpen()
	return open ~= nil and open:IsShown() == true
end

function Menu.Close()
	if Menu.IsOpen() then
		if open.Close then
			pcall(open.Close, open)
		else
			open:Hide()
		end
	end
	if CloseDropDownMenus then
		CloseDropDownMenus()
	end
	open = nil
end

local function run(item, result)
	ns.API.SafeCall(item.action.OnClick, result)
end

-- Where the cursor is along the row, in the row's units (the menu opens there)
local function cursorX(row)
	local x = GetCursorPosition and GetCursorPosition()
	local left = row:GetLeft()
	if not (x and left) then
		return 0
	end
	return math.max(0, x / row:GetEffectiveScale() - left)
end

local function openModern(row, result, items)
	local menu = MenuUtil.CreateContextMenu(row, function(_, root)
		root:CreateTitle(result.item.entry.name)
		for _, item in ipairs(items) do
			root:CreateButton(item.text, function()
				run(item, result)
			end)
		end
	end)
	-- it opens at the cursor: under the row instead, where the click was
	if menu and menu.ClearAllPoints then
		menu:ClearAllPoints()
		menu:SetPoint("TOPLEFT", row, "BOTTOMLEFT", cursorX(row), 0)
		if menu.SetClampedToScreen then
			menu:SetClampedToScreen(true)
		end
	end
	return menu
end

local function openOld(row, result, items)
	dropdown = dropdown or CreateFrame("Frame", "MapScoutResultMenu", UIParent, "UIDropDownMenuTemplate")
	UIDropDownMenu_Initialize(dropdown, function(_, level)
		local title = UIDropDownMenu_CreateInfo()
		title.text, title.isTitle, title.notCheckable = result.item.entry.name, true, true
		UIDropDownMenu_AddButton(title, level)
		for _, item in ipairs(items) do
			local info = UIDropDownMenu_CreateInfo()
			info.text, info.notCheckable = item.text, true
			info.func = function()
				run(item, result)
			end
			UIDropDownMenu_AddButton(info, level)
		end
	end, "MENU")
	ToggleDropDownMenu(1, nil, dropdown, row, cursorX(row), 0)
	return DropDownList1
end

-- Opens the menu of a result under its row. Returns false when there is
-- nothing to show (or no menu in this client).
function Menu.Open(row, result)
	Menu.Close()
	local items = Menu.For(result)
	if #items == 0 then
		return false
	end
	GameTooltip:Hide()
	if MenuUtil and MenuUtil.CreateContextMenu then
		open = openModern(row, result, items)
	elseif UIDropDownMenu_Initialize and ToggleDropDownMenu then
		open = openOld(row, result, items)
	else
		return false
	end
	return true
end

-- MapScout's own actions ---------------------------------------------------------

-- Go there: what a left click does (for a result with a place)
Menu.Add({
	id = "go",
	order = 10,
	text = L.MENU_GO,
	IsAvailable = function(result)
		local entry = result.item.entry
		return entry.mapID ~= nil and entry.x ~= nil and entry.y ~= nil
	end,
	OnClick = function(result)
		ns.Waypoint.Go(result, ns.SearchBar.box and ns.SearchBar.box:GetText() or "")
	end,
})
