-- MapScout: a provider's own settings and what changes in providers, for
-- addons outside MapScout (#424). Settings show in MapScout's options under
-- the provider's categories and are saved by provider id ("questiedb.lowLevel"),
-- so a connector that keeps its provider id keeps what players chose.
-- See API.md, "Settings and changes".

local _, ns = ...
local API = ns.API

local Settings = {}
ns.PublicSettings = Settings

-- A list of settings or categories as the registry takes them, or nil and
-- what is wrong
local function settingsProblem(list)
	if type(list) ~= "table" then
		return "settings must be a list"
	end
	for i, setting in ipairs(list) do
		if type(setting) ~= "table" or type(setting.id) ~= "string" or setting.id == ""
			or type(setting.name) ~= "string" or setting.name == "" then
			return ("settings[%d] needs an id and a name"):format(i)
		end
		if setting.default ~= nil and type(setting.default) ~= "boolean" then
			return ("settings[%d]: default must be true or false"):format(i)
		end
		if setting.tooltip ~= nil and type(setting.tooltip) ~= "string" then
			return ("settings[%d]: tooltip must be text"):format(i)
		end
	end
	return nil
end

local function categoriesProblem(list)
	if type(list) ~= "table" then
		return "categories must be a list"
	end
	for i, category in ipairs(list) do
		if type(category) ~= "table" or type(category.id) ~= "string" or category.id == ""
			or type(category.name) ~= "string" or category.name == "" then
			return ("categories[%d] needs an id and a name"):format(i)
		end
	end
	return nil
end

-- A provider's on/off settings ({ id, name, tooltip, default }): replaces
-- the ones it had. Returns true, or false and what is wrong.
function Settings.Add(id, list)
	if type(id) ~= "string" or id == "" then
		return false, "the provider id is missing"
	end
	local problem = settingsProblem(list)
	if problem then
		return false, problem
	end
	ns.Registry.AddSettings(id, list)
	return true
end

function Settings.AddCategories(id, list)
	if not ns.Registry.Get(id) then
		return false, "no provider with this id"
	end
	local problem = categoriesProblem(list)
	if problem then
		return false, problem
	end
	ns.Registry.AddCategories(id, list)
	return true
end

-- What changes in providers, for whoever listens: fn(what, providerID, ...)
-- with what = "registered", "toggled" (enabled), "entries", "categories",
-- "setting" (settingID), "invalidate" (mapID) or "removed". Unlike the
-- PROVIDER_TOGGLED event, providers turned on at login are told too.
local owners = {} -- owner -> fn

function Settings.Listen(owner, fn)
	if owner == nil or type(fn) ~= "function" then
		return false
	end
	owners[owner] = fn
	return true
end

function Settings.Unlisten(owner)
	owners[owner] = nil
end

ns.Registry.Listen(function(what, id, ...)
	for _, fn in pairs(owners) do
		API.SafeCall(fn, what, id, ...)
	end
end)

API.Define("AddSettings", Settings.Add)
API.Define("GetSetting", function(id, settingID)
	return ns.Registry.GetSetting(id, settingID) == true
end)
API.Define("AddCategories", Settings.AddCategories)
API.Define("ListenProviders", Settings.Listen)
API.Define("UnlistenProviders", Settings.Unlisten)
