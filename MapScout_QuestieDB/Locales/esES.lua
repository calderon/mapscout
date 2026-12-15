-- MapScout QuestieDB: textos en español (esES y esMX).
-- Solo los textos traducidos: lo que falte sale en inglés (Locales/enUS.lua).

local _, ns = ...

local locale = GetLocale()
if locale ~= "esES" and locale ~= "esMX" then
	return
end

local L = ns.L

L.AVAILABLE_NAME = "Disponibles"
L.AVAILABLE_DESCRIPTION = "Misiones que puedes coger ahora"
L.AVAILABLE_SUBTITLE = "Disponible · Nivel %d · %s"
L.AVAILABLE_GIVER = "La da: %s"
L.AVAILABLE_STARTS_AT = "Empieza en: %s"
L.AVAILABLE_HAND_IN = "Se entrega a: %s"
L.AVAILABLE_REQUIRES = "Requiere nivel %d"
L.AVAILABLE_SHOW_HIGHLEVEL = "Mostrar misiones de nivel alto"
L.AVAILABLE_SHOW_HIGHLEVEL_TIP = "También las de más de 10 niveles por encima del tuyo, y las que aún no puedes coger."
L.AVAILABLE_SHOW_LOWLEVEL = "Mostrar misiones de nivel bajo (grises)"
L.AVAILABLE_SHOW_LOWLEVEL_TIP = "Misiones tan por debajo de tu nivel que apenas dan experiencia."
L.AVAILABLE_SHOW_SEASONAL = "Mostrar misiones de temporada"
L.AVAILABLE_SHOW_SEASONAL_TIP = "Misiones de festividades, solo mientras dura la fiesta (cuando el calendario del juego lo dice)."
L.AVAILABLE_SHOW_REPEATABLE = "Mostrar misiones repetibles"
L.AVAILABLE_SHOW_REPEATABLE_TIP = "Misiones que se pueden hacer una y otra vez: esfuerzo de guerra, entregas de reputación..."
L.GROUP_QUESTS = "Misiones"
L.MEETING_STONE = "Roca de encuentro"
L.DEBUG_QUESTIE = "misiones disponibles de QuestieDB"
L.DEBUG_QUESTIE_RESULT = "QuestieDB contrato %d: %d misiones, %d disponibles ahora (%d sin sitio conocido), creado en %.0f ms"
L.DEBUG_QUESTIE_SERVICES = "servicios de QuestieDB"
L.DEBUG_QUESTIE_SERVICES_RESULT = "QuestieDB: %d PNJ, %d servicios, creado en %.0f ms"
L.DEBUG_QUESTIE_VENDORS = "dónde comprar objetos, de QuestieDB"
L.DEBUG_QUESTIE_VENDORS_RESULT = "QuestieDB: %d objetos revisados, %d se venden o caen donde puedes conseguirlos, %d vendedores, creado en %.0f ms"
L.DEBUG_QUESTIE_CREATURES = "dónde están las criaturas, de QuestieDB"
L.DEBUG_QUESTIE_CREATURES_RESULT = "QuestieDB: %d PNJ revisados, %d criaturas contra las que puedes luchar con sitio (%d zonas con %d esquinas, %d puntos), creado en %.0f ms"
L.DEBUG_QUESTIE_HEALERS = "ángeles de la resurrección de QuestieDB"
L.DEBUG_QUESTIE_HEALERS_RESULT = "QuestieDB: %d PNJ, %d ángeles, creado en %.0f ms"
