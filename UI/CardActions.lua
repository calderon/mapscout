-- MapScout: a details card's buttons (#454): the result's own menu actions
-- (UI/Menu.lua: favorites, share, and other addons' such as Bridge's "Set
-- route" and "Add to route"), in the menu's order, at the bottom of the card,
-- as the game's quest details have theirs. "Show details" itself is left out.
-- An action with a submenu opens it under its button. After a click the
-- buttons are laid out again (favorites says "Remove" now).
--   ns.CardActions.Layout(card, result) -> the height they take (0: none)

local _, ns = ...

local CardActions = {}
ns.CardActions = CardActions

CardActions.SKIP = { questdetails = true, details = true } -- the card is already open
CardActions.PRIMARY_ORDER = 10 -- an action this early (Bridge's "Set route") goes in the top bar, at the right
-- Shorter names on a card's buttons
CardActions.LABELS = { share = "CARD_SHARE" }
-- Actions shown as an icon in the card's top bar, at the right, beside the
-- main one, not as a button: favorites, a star lit when it is one
CardActions.ICONS = {
	favorite = { texture = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1",
		IsOn = function(result) return ns.Favorites and ns.Favorites.Is(result) end },
}
CardActions.ICON_SIZE = 22
-- The main action (Bridge's "Set route") is an icon too, at the right of
-- the top bar: its own (action.icon, a texture or an atlas), else the
-- game's waypoint pin
CardActions.MAIN_ATLAS = "Waypoint-MapPin-Untracked"
CardActions.MAIN_TEXTURE = "Interface\\Minimap\\Tracking\\Target"
-- Left out of a card that has the game's row (a quest of the log): its
-- Share is the quest's; the place's stays in the menu
CardActions.WITH_ROW_SKIP = { share = true }
-- The grey strip behind a card's buttons, with a fine light line on top, as
-- the game's quest panel has under its buttons (#553: none of its pieces
-- gives that grey alone; it comes from the map's frame)
CardActions.BAND_COLOR = { 0.2, 0.19, 0.18 }
CardActions.BAND_EDGE = { 0.45, 0.42, 0.37 }
CardActions.LEVEL = 10 -- the buttons over the card's own frames (a quest's page runs under them)
CardActions.DIVIDER = "UI-Frame-BtnDivMiddle" -- between the game's row's buttons, as its quest panel
CardActions.PER_ROW = 2
CardActions.HEIGHT = 22
CardActions.GAP = 4
CardActions.EDGE = 8 -- from the card's sides
CardActions.FOOT = 5 -- from the card's bottom to the lowest row
CardActions.HEAD = 3 -- over the highest row (where the grey strip behind them ends)

-- The actions a card shows for a result, in order (Menu.For, without "Show
-- details"), and apart those of the game's own row (action.cardRow: its
-- place in it, as the game's quest panel has Abandon, Share, Track: #553),
-- shown even when they can't be used now (greyed)
function CardActions.Items(result)
	local list, row, icons = {}, {}, {}
	for _, item in ipairs(ns.Menu.For(result, true)) do
		local id = item.action.id
		if CardActions.ICONS[id] then
			icons[id] = not item.disabled and item or nil
		elseif item.action.cardRow and not CardActions.SKIP[id] then
			row[#row + 1] = item
		elseif not (item.disabled or CardActions.SKIP[id]) then
			list[#list + 1] = item
		end
	end
	table.sort(row, function(a, b) return a.action.cardRow < b.action.cardRow end)
	-- with the game's row, its Share stands for ours (the place's, still in the menu)
	for i = #list, 1, -1 do
		if #row > 0 and CardActions.WITH_ROW_SKIP[list[i].action.id] then
			table.remove(list, i)
		end
	end
	return list, row, icons
end

-- A button's text: the action's own for a card (cardText), a shorter name
-- (LABELS), or the menu's
local function labelOf(item, result)
	if type(item.action.cardText) == "function" then
		local ok, text = pcall(item.action.cardText, result)
		if ok and type(text) == "string" and text ~= "" then
			return text
		end
	end
	local label = CardActions.LABELS[item.action.id]
	return label and ns.L[label] or item.text
end

-- An action with a submenu: its entries under the button
local function openChildren(button, children)
	local menus = rawget(_G, "MenuUtil")
	if not (menus and menus.CreateContextMenu) then
		return
	end
	menus.CreateContextMenu(button, function(_, root)
		for _, child in ipairs(children) do
			root:CreateButton(child.text, function()
				ns.Menu.RunChild(child)
			end)
		end
	end)
end

local pools = setmetatable({}, { __mode = "k" }) -- card -> its buttons

function CardActions.Buttons(card)
	pools[card] = pools[card] or {}
	return pools[card]
end

local function button(card, i)
	local pool = CardActions.Buttons(card)
	local each = pool[i]
	if not each then
		each = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
		each:SetHeight(CardActions.HEIGHT)
		each:SetFrameLevel(card:GetFrameLevel() + CardActions.LEVEL) -- over the card's page (its rewards' foot)
		each:SetScript("OnClick", function(self)
			local item, result = self.item, self.result
			if not item then
				return
			end
			if item.children then
				-- worked out again: the card may have been open a while
				openChildren(self, ns.Menu.Children(item.action, result) or item.children)
				return
			end
			ns.Menu.Run(item, result)
			if card:IsShown() then
				CardActions.Layout(card, result) -- what changed (favorites: "Remove" now)
			end
		end)
		pool[i] = each
	end
	return each
end

-- Lays the buttons out at the bottom of card, the main one (PRIMARY_ORDER)
-- as an icon in its top bar at the right, the other icons beside it; the
-- height the bottom ones take
local function hasAtlas(name)
	return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

-- An icon button of the top bar, its tooltip the action's text
local function iconButton(card)
	local each = CreateFrame("Button", nil, card)
	each:SetSize(CardActions.ICON_SIZE, CardActions.ICON_SIZE)
	each.Icon = each:CreateTexture(nil, "ARTWORK")
	each.Icon:SetAllPoints()
	each:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	each:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText(self.item and self.item.text or "")
		GameTooltip:Show()
	end)
	each:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	return each
end

local function setIcon(texture, icon)
	if type(icon) == "string" and hasAtlas(icon) then
		texture:SetAtlas(icon)
	elseif icon ~= nil then
		texture:SetTexture(icon)
	elseif hasAtlas(CardActions.MAIN_ATLAS) then
		texture:SetAtlas(CardActions.MAIN_ATLAS)
	else
		texture:SetTexture(CardActions.MAIN_TEXTURE)
	end
end

-- The top bar's icons (CardActions.ICONS), from right (x: the first one's
-- offset from the card's right edge) to left
local function layoutIcons(card, result, icons, x)
	local pool = CardActions.Buttons(card)
	pool.icons = pool.icons or {}
	for id, spec in pairs(CardActions.ICONS) do
		local each = pool.icons[id]
		local item = icons[id]
		if item and not each then
			each = iconButton(card)
			each.Icon:SetTexture(spec.texture)
			each:SetScript("OnClick", function(self)
				ns.Menu.Run(self.item, self.result)
				if card:IsShown() then
					CardActions.Layout(card, self.result) -- lit or not now
				end
			end)
			pool.icons[id] = each
		end
		if each then
			if item then
				local on = spec.IsOn(result) and true or false
				each.item, each.result = item, result
				each.Icon:SetDesaturated(not on)
				each.Icon:SetAlpha(on and 1 or 0.6)
				each:ClearAllPoints()
				each:SetPoint("TOPRIGHT", card, "TOPRIGHT", x, -11)
				each:Show()
				x = x - CardActions.ICON_SIZE - 6
			else
				each:Hide()
			end
		end
	end
end

-- The strip behind the buttons, as tall as they take (0: none)
local function band(card, height)
	local pool = CardActions.Buttons(card)
	local strip = pool.band
	if not strip and height > 0 then
		strip = card:CreateTexture(nil, "BORDER")
		strip:SetPoint("BOTTOMLEFT", 0, 0)
		strip:SetPoint("BOTTOMRIGHT", -1, 0)
		strip:SetColorTexture(CardActions.BAND_COLOR[1], CardActions.BAND_COLOR[2], CardActions.BAND_COLOR[3], 1)
		local edge = card:CreateTexture(nil, "BORDER", nil, 1)
		edge:SetPoint("BOTTOMLEFT", strip, "TOPLEFT", 0, -1)
		edge:SetPoint("BOTTOMRIGHT", strip, "TOPRIGHT", 0, -1)
		edge:SetHeight(1)
		edge:SetColorTexture(CardActions.BAND_EDGE[1], CardActions.BAND_EDGE[2], CardActions.BAND_EDGE[3], 0.8)
		strip.Edge = edge
		pool.band = strip
	end
	if strip then
		strip:SetShown(height > 0)
		strip.Edge:SetShown(height > 0)
		if height > 0 then
			strip:SetHeight(height)
		end
	end
end

function CardActions.Layout(card, result)
	local items, row, icons = {}, {}, {}
	if result then
		items, row, icons = CardActions.Items(result)
	end
	local top = items[1] and (tonumber(items[1].action.order) or 100) <= CardActions.PRIMARY_ORDER and items[1]
	if top then
		table.remove(items, 1)
	end
	local main = CardActions.Buttons(card).main
	if top then
		if not main then
			main = iconButton(card)
			main:SetPoint("TOPRIGHT", card, "TOPRIGHT", -11, -11)
			main:SetScript("OnClick", function(self)
				ns.Menu.Run(self.item, self.result)
			end)
			CardActions.Buttons(card).main = main
		end
		main.item, main.result = top, result
		main.text = top.text -- its tooltip's (and what tests read)
		setIcon(main.Icon, top.action.icon)
		main:Show()
	elseif main then
		main:Hide()
	end
	-- the other icons (favorites) beside it, to its left
	layoutIcons(card, result, icons, top and -11 - CardActions.ICON_SIZE - 6 or -11)
	local per, gap, edge = CardActions.PER_ROW, CardActions.GAP, CardActions.EDGE
	local full = (card:GetWidth() or 300) - 2 * edge
	-- the game's row at the very bottom, its buttons sharing the width
	local bottom = #row > 0 and 1 or 0
	local used = 0
	if #row > 0 then
		local width = (full - (#row - 1) * gap) / #row
		for i, item in ipairs(row) do
			used = used + 1
			local each = button(card, used)
			each.item, each.result = item, result
			each:SetText(labelOf(item, result))
			if item.disabled then
				each:Disable() -- can't be used now: greyed, as the game's
			else
				each:Enable()
			end
			each:SetWidth(width)
			each:ClearAllPoints()
			each:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", edge + (i - 1) * (width + gap), CardActions.FOOT)
			each:Show()
		end
	end
	-- the game's dividers between its row's buttons
	local pool0 = CardActions.Buttons(card)
	pool0.dividers = pool0.dividers or {}
	for i = 1, math.max(#row - 1, #pool0.dividers) do
		local divider = pool0.dividers[i]
		if i < #row then
			if not divider then
				pool0.over = pool0.over or CreateFrame("Frame", nil, card)
				pool0.over:SetAllPoints(card)
				pool0.over:SetFrameLevel(card:GetFrameLevel() + CardActions.LEVEL + 1)
				divider = pool0.over:CreateTexture(nil, "OVERLAY")
				divider:SetSize(13, 25)
				if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(CardActions.DIVIDER) then
					divider:SetAtlas(CardActions.DIVIDER)
				end
				pool0.dividers[i] = divider
			end
			local rowWidth = (full - (#row - 1) * gap) / #row
			divider:ClearAllPoints()
			divider:SetPoint("CENTER", card, "BOTTOMLEFT", edge + i * (rowWidth + gap) - gap / 2,
				CardActions.FOOT + CardActions.HEIGHT / 2)
			divider:Show()
		elseif divider then
			divider:Hide()
		end
	end
	local rows = math.ceil(#items / per)
	local width = (full - (per - 1) * gap) / per
	for i, item in ipairs(items) do
		used = used + 1
		local each = button(card, used)
		local line, column = math.floor((i - 1) / per), (i - 1) % per
		each.item, each.result = item, result
		each:SetText(labelOf(item, result))
		each:Enable()
		each:SetWidth(width)
		each:ClearAllPoints()
		each:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", edge + column * (width + gap),
			CardActions.FOOT + (rows - 1 - line + bottom) * (CardActions.HEIGHT + gap))
		each:Show()
	end
	local pool = CardActions.Buttons(card)
	for i = used + 1, #pool do
		pool[i]:Hide()
	end
	rows = rows + bottom
	local height = rows == 0 and 0 or CardActions.FOOT + rows * CardActions.HEIGHT + (rows - 1) * gap + CardActions.HEAD
	band(card, height)
	return height
end
