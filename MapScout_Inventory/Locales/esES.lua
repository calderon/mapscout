-- MapScout Inventory: textos en español (esES y esMX).

local _, ns = ...

if GetLocale() ~= "esES" and GetLocale() ~= "esMX" then
	return
end

local L = ns.L
L.DEBUG_INVENTORY = "conector de addons de bolsas"
L.DEBUG_INVENTORY_RESULT = "BagBrother: %d personajes (%s)"
L.DEBUG_INVENTORY_OFF = "apagado (no se pueden leer los datos de BagBrother)"
