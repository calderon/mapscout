-- MapScout Auction: textos en español (esES y esMX).

local _, ns = ...

if GetLocale() ~= "esES" and GetLocale() ~= "esMX" then
	return
end

local L = ns.L
L.DEBUG_AUCTION = "conector de addons de subastas"
L.DEBUG_AUCTION_RESULT = "Auctionator, objeto %d: precio %s, visto hace %s días"
L.DEBUG_AUCTION_USAGE = "Auctionator está encendido. Escribe el ID de un objeto: /ms debug auction 2589"
L.DEBUG_AUCTION_OFF = "apagado (no se pueden leer los precios de Auctionator)"
