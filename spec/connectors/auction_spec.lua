-- MapScout_Auction/Auctionator.lua: an item's last auction price, from Auctionator (#675)
describe("MapScout_Auction/Auctionator.lua", function()
	local cns, Auction, answered, callers

	-- Auctionator's public API, with a few prices
	local PRICES = { [2589] = 120, [858] = 2500 }
	local AGES = { [2589] = 3 } -- 858: seen over 21 days ago
	local function fakeAuctionator()
		return {
			API = {
				v1 = {
					GetAuctionPriceByItemID = function(caller, itemID)
						callers[#callers + 1] = caller
						assert(type(itemID) == "number")
						return PRICES[itemID]
					end,
					GetAuctionAgeByItemID = function(_, itemID)
						return AGES[itemID]
					end,
				},
			},
		}
	end

	before_each(function()
		ResetWoW()
		answered, callers = {}, {}
		StubGlobals({
			MapScoutAPI = {
				AddDebugTopic = function() end,
				SetLookup = function(_, source, question, fn) answered[question] = { source, fn } return true end,
			},
		})
		cns = LoadConnector("MapScout_Auction", { "Auctionator.lua" })
		Auction = cns.Auctionator
	end)

	after_each(function()
		rawset(_G, "Auctionator", nil)
	end)

	it("gives an item's price and how many days ago it was seen", function()
		rawset(_G, "Auctionator", fakeAuctionator())
		assert.are.same({ price = 120, days = 3 }, Auction.Answer(2589))
		assert.are.same({ price = 2500 }, Auction.Answer(858)) -- too old to know when
		assert.is_nil(Auction.Answer(1)) -- never seen
		assert.is_nil(Auction.Answer("2589"))
		assert.are.equal("MapScout", callers[1])
	end)

	it("gives nothing when Auctionator fails or isn't there", function()
		assert.is_nil(Auction.Answer(2589))
		rawset(_G, "Auctionator", { API = { v1 = { GetAuctionPriceByItemID = function() error("no database") end } } })
		assert.is_nil(Auction.Answer(2589))
	end)

	it("answers MapScout's question only when Auctionator's API is there", function()
		FakeFrames[#FakeFrames]:Fire("PLAYER_LOGIN")
		assert.is_nil(answered.auctionPrice)
		rawset(_G, "Auctionator", fakeAuctionator())
		cns = LoadConnector("MapScout_Auction", { "Auctionator.lua" })
		FakeFrames[#FakeFrames]:Fire("PLAYER_LOGIN")
		assert.are.equal("auctionator", answered.auctionPrice[1])
		assert.are.same({ price = 120, days = 3 }, answered.auctionPrice[2](2589))
	end)
end)
