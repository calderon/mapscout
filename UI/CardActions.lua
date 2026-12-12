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
CardActions.TOP_WIDTH = 130
-- Shorter names on a card's buttons
CardActions.LABELS = { share = "CARD_SHARE" }
CardActions.PER_ROW = 2
CardActions.HEIGHT = 22
CardActions.GAP = 4
CardActions.EDGE = 8 -- from the card's sides and bottom

-- The actions a card shows for a result, in order (Menu.For, without "Show details")
function CardActions.Items(result)
	local list = {}
	for _, item in ipairs(ns.Menu.For(result)) do
		if not CardActions.SKIP[item.action.id] then
			list[#list + 1] = item
		end
	end
	return list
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
		each:SetScript("OnClick", function(self)
			local item, result = self.item, self.result
			if not item then
				return
			end
			if item.children then
				openChildren(self, item.children)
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
-- in its top bar at the right; the height the bottom ones take
function CardActions.Layout(card, result)
	local items = result and CardActions.Items(result) or {}
	local top = items[1] and (tonumber(items[1].action.order) or 100) <= CardActions.PRIMARY_ORDER and items[1]
	if top then
		table.remove(items, 1)
	end
	local main = CardActions.Buttons(card).main
	if top then
		if not main then
			main = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
			main:SetSize(CardActions.TOP_WIDTH, CardActions.HEIGHT)
			main:SetPoint("TOPRIGHT", card, "TOPRIGHT", -11, -11)
			main:SetScript("OnClick", function(self)
				ns.Menu.Run(self.item, self.result)
			end)
			CardActions.Buttons(card).main = main
		end
		main.item, main.result = top, result
		main:SetText(top.text)
		main:Show()
	elseif main then
		main:Hide()
	end
	local per, gap, edge = CardActions.PER_ROW, CardActions.GAP, CardActions.EDGE
	local rows = math.ceil(#items / per)
	local width = ((card:GetWidth() or 300) - 2 * edge - (per - 1) * gap) / per
	for i, item in ipairs(items) do
		local each = button(card, i)
		local row, column = math.floor((i - 1) / per), (i - 1) % per
		each.item, each.result = item, result
		local label = CardActions.LABELS[item.action.id]
		each:SetText(label and ns.L[label] or item.text)
		each:SetWidth(width)
		each:ClearAllPoints()
		each:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", edge + column * (width + gap),
			edge + (rows - 1 - row) * (CardActions.HEIGHT + gap))
		each:Show()
	end
	local pool = CardActions.Buttons(card)
	for i = #items + 1, #pool do
		pool[i]:Hide()
	end
	if rows == 0 then
		return 0
	end
	return edge + rows * CardActions.HEIGHT + (rows - 1) * gap + 4
end
