-- MapScout: the right-click menu of a result.
--   * Actions come from a list: MapScout's own (Menu.Add) and other addons'
--     (MapScoutAPI:RegisterResultAction, API/Actions.lua) go through the same one.
--   * Each action: id, text (a string or function(result)), order (lower
--     first, 100 by default), IsAvailable(result) (hidden when false),
--     provider (hidden while that provider is off), and OnClick(result) or
--     Submenu(result), which returns its entries: { { text, OnClick() }, ... }
--     (an action with an empty submenu is hidden). An action that fails is
--     left out, never the menu. Choosing one closes the results list, unless
--     the action has keepOpen: then the list is searched again, to show
--     what it changed (a favorite's star).
--   * The menu is the game's modern one (MenuUtil), or the old drop-down
--     where it is missing, and opens right under the row, not at the cursor.
--     From the keyboard (Shift+Enter) it is MapScout's own: UI/MenuKeys.lua.
--   * result is the row's: { item = { entry, provider, ... } }; a source row
--     (an item's vendor or drop) also has result.parent, the item's.

local _, ns = ...

local Menu = {}
ns.Menu = Menu

Menu.DEFAULT_ORDER = 100

local actions = {} -- id -> action

-- Adds an action (or replaces the one with the same id)
function Menu.Add(action)
	assert(type(action) == "table" and type(action.id) == "string", "an action needs an id")
	assert(type(action.OnClick) == "function" or type(action.Submenu) == "function",
		"an action needs OnClick or Submenu")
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

-- A submenu's entries that can be shown: { { text, OnClick }, ... }, or nil
local function submenu(action, result)
	local given = ask(action.Submenu, result)
	if type(given) ~= "table" then
		return nil
	end
	local list = {}
	for _, each in ipairs(given) do
		if type(each) == "table" and type(each.text) == "string" and each.text ~= ""
			and type(each.OnClick) == "function" then
			list[#list + 1] = { text = each.text, OnClick = each.OnClick }
		end
	end
	return #list > 0 and list or nil
end

-- A submenu's entries now (what is usable may have changed since the menu
-- or card was made: a player targeted for a whisper), or nil
function Menu.Children(action, result)
	return action and action.Submenu and submenu(action, result) or nil
end

-- Is the action's provider (if it names one) on?
local function providerOn(action)
	if action.provider == nil then
		return true
	end
	local record = ns.Registry and ns.Registry.Get(action.provider)
	return record ~= nil and record.enabled == true
end

-- The actions that apply to a result, in order: { { action, text, children,
-- disabled }, ... }. An action may say it applies but can't be used now
-- (IsEnabled: a quest's share out of a group): left out, unless withDisabled
-- (a card shows it greyed, as the game's quest panel does)
function Menu.For(result, withDisabled)
	local list = {}
	for _, action in pairs(actions) do
		local available = providerOn(action)
		if available and action.IsAvailable then
			available = ask(action.IsAvailable, result) == true
		end
		local text = action.text
		if available and type(text) == "function" then
			text = ask(text, result)
		end
		local children
		if available and action.Submenu then
			children = submenu(action, result)
			available = children ~= nil
		end
		local disabled = available and action.IsEnabled ~= nil and ask(action.IsEnabled, result) ~= true or nil
		if available and type(text) == "string" and text ~= "" and (withDisabled or not disabled) then
			list[#list + 1] = { action = action, text = text, children = children, disabled = disabled,
				order = tonumber(action.order) or Menu.DEFAULT_ORDER }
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

-- Is the menu on screen (the right-click one or the keyboard's)? A click
-- on it must not close the results list
function Menu.IsOpen()
	return (open ~= nil and open:IsShown() == true) or (ns.MenuKeys ~= nil and ns.MenuKeys.IsOpen())
end

function Menu.Close()
	if ns.MenuKeys then
		ns.MenuKeys.Close()
	end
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

-- After an action the results list closes, as after choosing a result: the
-- player did what they came for (a route set, a stop added). The side panel
-- keeps its list.
local function closeList(result)
	if ns.Results and ns.Results.IsShown() then
		ns.Results.Used(result)
		local box = ns.SearchBar and ns.SearchBar.box
		if box then
			box:ClearFocus()
		end
	end
end

function Menu.Run(item, result)
	ns.API.SafeCall(item.action.OnClick, result)
	if item.action.keepOpen and ns.SearchBar and ns.SearchBar.Search then
		ns.SearchBar.Search(true) -- the list is open: refreshed, not closed
	else
		closeList(result)
	end
end

function Menu.RunChild(child)
	ns.API.SafeCall(child.OnClick)
	closeList()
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
			if item.children then
				local sub = root:CreateButton(item.text)
				for _, child in ipairs(item.children) do
					sub:CreateButton(child.text, function()
						Menu.RunChild(child)
					end)
				end
			else
				root:CreateButton(item.text, function()
					Menu.Run(item, result)
				end)
			end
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
	UIDropDownMenu_Initialize(dropdown, function(_, level, menuList)
		if level == 2 and menuList then -- a submenu's entries
			for _, child in ipairs(menuList) do
				local info = UIDropDownMenu_CreateInfo()
				info.text, info.notCheckable = child.text, true
				info.func = function()
					Menu.RunChild(child)
					CloseDropDownMenus()
				end
				UIDropDownMenu_AddButton(info, level)
			end
			return
		end
		local title = UIDropDownMenu_CreateInfo()
		title.text, title.isTitle, title.notCheckable = result.item.entry.name, true, true
		UIDropDownMenu_AddButton(title, level)
		for _, item in ipairs(items) do
			local info = UIDropDownMenu_CreateInfo()
			info.text, info.notCheckable = item.text, true
			if item.children then
				info.hasArrow, info.menuList, info.keepShownOnClick = true, item.children, true
			else
				info.func = function()
					Menu.Run(item, result)
				end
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
