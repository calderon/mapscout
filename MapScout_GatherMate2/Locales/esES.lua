-- MapScout GatherMate2: textos en español (esES y esMX).
-- Solo los textos traducidos: lo que falte sale en inglés (Locales/enUS.lua).

local _, ns = ...

local locale = GetLocale()
if locale ~= "esES" and locale ~= "esMX" then
	return
end

local L = ns.L

L.DEBUG_GATHERMATE = "adaptador de GatherMate2"
L.DEBUG_GATHERMATE_RESULT = "%d mapas leídos, %d resultados, %.0f ms"
