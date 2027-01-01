-- MapScout: tells the player when a newer version is out (#791).
-- An addon can't reach the internet, so players tell each other: each copy
-- says its version over addon messages (prefix Versions.PREFIX, "V\t2.13.0")
-- to the guild on login and to the group on joining one; one that hears an
-- older version answers that player with its own (a whisper, once each), so
-- whoever talks to a newer copy learns of it. Hearing a newer version: one
-- chat line per session. Never sent in combat (it waits for the end of it);
-- off with options.newVersionNotice (the notice; answers and the version
-- still go out, so others keep learning).

local _, ns = ...
local L = ns.L

local Versions = {}
ns.Versions = Versions

Versions.PREFIX = "MapScoutV"
Versions.LOGIN_DELAY = 15 -- seconds after login: the guild roster and chat are there
Versions.GROUP_PAUSE = 60 -- seconds between two messages to the group

-- { major, minor, patch } of "2.13.0", or nil (a pre-release, a dev
-- build, anything else) (pure)
function Versions.Parse(text)
	if type(text) ~= "string" then
		return nil
	end
	local a, b, c = text:match("^(%d+)%.(%d+)%.(%d+)$")
	if not a then
		return nil
	end
	return { tonumber(a), tonumber(b), tonumber(c) }
end

-- Is version a newer than b? As numbers: 3.10.0 is newer than 3.9.2;
-- false when either can't be read (pure)
function Versions.Newer(a, b)
	local x, y = Versions.Parse(a), Versions.Parse(b)
	if not (x and y) then
		return false
	end
	for i = 1, 3 do
		if x[i] ~= y[i] then
			return x[i] > y[i]
		end
	end
	return false
end

-- The message's version, or nil (pure)
function Versions.Read(message)
	local version = type(message) == "string" and message:match("^V\t(.+)$")
	return version and Versions.Parse(version) and version or nil
end

local told = false -- the notice, once per session
local answered = {} -- sender -> true: told our version already
local lastGroup = 0
local pending = {} -- channel -> target (or true) waiting for the end of combat

local function send(channel, target)
	if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then
		return
	end
	if InCombatLockdown() then
		pending[channel] = target or true
		return
	end
	pcall(C_ChatInfo.SendAddonMessage, Versions.PREFIX, "V\t" .. ns.VERSION, channel, target)
end

local function toGroup()
	if GetTime() - lastGroup < Versions.GROUP_PAUSE then
		return
	end
	local channel = IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and "INSTANCE_CHAT" or IsInRaid() and "RAID"
		or IsInGroup() and "PARTY" or nil
	if channel then
		lastGroup = GetTime()
		send(channel)
	end
end

local function noticeOn()
	local options = ns.db and ns.db.options
	return not (options and options.newVersionNotice == false)
end

-- What another copy said: a newer version, the notice; an older one, ours
-- back to that player
function Versions.Heard(message, sender)
	local version = Versions.Read(message)
	if not version then
		return
	end
	if Versions.Newer(version, ns.VERSION) then
		if not told and noticeOn() then
			told = true
			ns.Print(L.VERSION_NEW:format(version))
		end
	elseif Versions.Newer(ns.VERSION, version) and sender and not answered[sender] then
		answered[sender] = true
		send("WHISPER", sender)
	end
end

ns.RegisterEvent("PLAYER_LOGIN", "Versions", function()
	if not (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) then
		return
	end
	C_ChatInfo.RegisterAddonMessagePrefix(Versions.PREFIX)
	ns.RegisterEvent("CHAT_MSG_ADDON", "Versions", function(_, prefix, message, _, sender)
		if prefix == Versions.PREFIX then
			Versions.Heard(message, sender)
		end
	end)
	ns.RegisterEvent("GROUP_JOINED", "Versions", toGroup)
	C_Timer.After(Versions.LOGIN_DELAY, function()
		if IsInGuild() then
			send("GUILD")
		end
		toGroup()
	end)
end)

ns.RegisterEvent("PLAYER_REGEN_ENABLED", "Versions", function()
	for channel, target in pairs(pending) do
		pending[channel] = nil
		send(channel, target ~= true and target or nil)
	end
end)

-- /ms debug version <x.y.z>: as if another copy said that version (to see the notice)
ns.RegisterDebug("version", function(version)
	told = false
	Versions.Heard("V\t" .. ((version and version ~= "") and version or "99.0.0"), nil)
end, L.DEBUG_VERSION)
