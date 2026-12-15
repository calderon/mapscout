-- MapScout HandyNotes: textos en español (esES y esMX).
-- Solo los textos traducidos: lo que falte sale en inglés (Locales/enUS.lua).

local _, ns = ...

local locale = GetLocale()
if locale ~= "esES" and locale ~= "esMX" then
	return
end

local L = ns.L

L.HANDYNOTES_NAME = "Notas del mapa"
L.HANDYNOTES_DESCRIPTION = "Los puntos de HandyNotes y sus plugins, por su nombre"
L.HANDYNOTES_MINE = "Mis notas"
L.DEBUG_HANDYNOTES = "conector de HandyNotes"
L.DEBUG_HANDYNOTES_RESULT = "%d plugins, %d mapas leídos, %d puntos, %d descartados (ya estaban), %d resultados, %.0f ms"

ns.WORDS_LOCAL = { "nota", "notas", "punto", "puntos" }
