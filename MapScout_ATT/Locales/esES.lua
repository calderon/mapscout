-- MapScout ATT: textos en español (esES y esMX).

local _, ns = ...

if GetLocale() ~= "esES" and GetLocale() ~= "esMX" then
	return
end

local L = ns.L
L.DEBUG_ATT = "Conector de AllTheThings"
L.DEBUG_ATT_RESULT = "%s; %d misiones que solo conoce él, %d con título, %d por preguntar"
L.DEBUG_ATT_ON = "leyendo AllTheThings"
L.DEBUG_ATT_OFF = "apagado (no se puede leer AllTheThings)"
