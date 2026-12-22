-- MapScout contributions: the window to send what was saved (the copy window,
-- UI/CopyWindow.lua, with the export text, Core/ContributeExport.lua).
-- It shows what is new by group (as «See data» and our page: a row each with
-- its count, a click unfolds what it holds), the text to copy and
-- the address of the page where to paste it. «I sent it» marks those records
-- as sent; closing the window does not. When the text is longer than
-- Export.LIMIT, it goes in parts: «I sent it» opens the next one. The page
-- is our contribution page (#642; the Google Forms before it, #220).
-- Opened with /ms contribute, the options' button and a link in the chat
-- (Contribute.ShareLink, in the login line): a chat link of type "addon"
-- that the game hands to EventRegistry's "SetItemRef" (or SetItemRef's hook,
-- where there is no EventRegistry). Nothing of the game is changed: no taint.

local _, ns = ...
local L = ns.L

local Contribute = ns.Contribute
local Export = Contribute.Export

local LINK = "addon:MapScout:contribute"
local LINK_COLOR = "ff71d5ff" -- as the game's links

-- What the copy window is given (nil when nothing is new)
function Contribute.ShareSpec()
	local text, n, _, picked, left = Export.Collect(Export.LIMIT)
	if not text then
		return nil
	end
	local total = n + left
	local intro = total == 1 and L.CONTRIBUTE_WINDOW_NEW_ONE or L.CONTRIBUTE_WINDOW_NEW:format(total)
	if left > 0 then
		intro = intro .. "\n" .. L.CONTRIBUTE_WINDOW_PART
	end
	return {
		title = L.CONTRIBUTE_WINDOW_TITLE,
		intro = intro,
		-- what this part holds by group, as «See data» and our page show it (#645)
		groups = Contribute.View and Contribute.View.PickedGroups(picked) or nil,
		after = L.CONTRIBUTE_WINDOW_STEPS:format(ns.KeyName("CTRL")),
		text = Export.Wrap(text),
		addressLabel = L.CONTRIBUTE_WINDOW_ADDRESS,
		address = L.CONTRIBUTE_PAGE_URL,
		confirm = {
			label = L.CONTRIBUTE_WINDOW_SENT,
			onClick = function()
				local marked = Export.MarkSent(picked)
				ns.Print(marked == 1 and L.CONTRIBUTE_SENT_ONE or L.CONTRIBUTE_SENT)
				if left > 0 then
					Contribute.Share() -- the next part
				end
			end,
		},
	}
end

-- Opens the window; with nothing new, says so in the chat instead
function Contribute.Share()
	local spec = Contribute.ShareSpec()
	if spec then
		ns.CopyWindow.Open(spec)
	elseif Contribute.Count() > 0 then
		ns.Print(L.CONTRIBUTE_NOTHING_NEW)
	else
		ns.Print(L.CONTRIBUTE_NOTHING_SAVED)
	end
end

-- The chat link that opens the window: "Share them now!"
function Contribute.ShareLink(n)
	local text = n == 1 and L.CONTRIBUTE_SHARE_ONE or L.CONTRIBUTE_SHARE
	return ("|c%s|H%s|h%s|h|r"):format(LINK_COLOR, LINK, text)
end

local function onLink(link)
	if link == LINK then
		Contribute.Share()
		return true
	end
	return false
end
Contribute.OnLink = onLink

if EventRegistry and EventRegistry.RegisterCallback then
	EventRegistry:RegisterCallback("SetItemRef", function(_, link)
		onLink(link)
	end, Contribute)
elseif hooksecurefunc then
	hooksecurefunc("SetItemRef", onLink)
end
