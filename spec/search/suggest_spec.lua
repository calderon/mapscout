-- Search/Suggest.lua: suggestions for the @ word being typed
describe("Search/Suggest.lua", function()
	local ns, Suggest

	-- the player's language lists (ns.W): the first word of each is its main one
	local SPANISH = {
		SERVICES = { "servicio", "servicios" },
		BANKS = { "banco", "bancos" },
		MAIL = { "buzon", "buzones" },
		FLIGHTS = { "vuelo", "vuelos" },
	}

	before_each(function()
		ResetWoW()
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[1]
		for _, file in ipairs({ "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua", "Search/Suggest.lua" }) do
			LoadAddonFile(file, ns)
		end
		Suggest = ns.Suggest
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		MapScoutAPI:RegisterProvider("flights", { name = "Flights", filter = "flight", filterAliases = { "vuelo", "vuelos" } })
		MapScoutAPI:RegisterProvider("services", {
			name = "Services",
			filter = "service",
			filterAliases = { "servicio", "servicios" },
			categories = {
				{ id = "mail", name = "Mailboxes", filter = "mailbox", filterAliases = { "buzon", "buzones" } },
				{ id = "bank", name = "Banks", filter = "bank", filterAliases = { "banco", "bancos" } },
			},
		})
	end)

	local function words(list)
		local result = {}
		for i, item in ipairs(list) do
			result[i] = item.word
		end
		return result
	end

	describe("WordAt", function()
		it("finds the @ word the cursor is at the end of", function()
			assert.are.same({ 1, 4, "ser" }, { Suggest.WordAt("@ser") })
			assert.are.same({ 6, 9, "ser" }, { Suggest.WordAt("bank @ser", 9) })
			assert.are.same({ 1, 1, "" }, { Suggest.WordAt("@") })
		end)

		it("takes the whole word when the cursor is inside it", function()
			assert.are.same({ 1, 8, "service" }, { Suggest.WordAt("@service bank", 3) })
		end)

		it("is nil out of an @ word", function()
			assert.is_nil(Suggest.WordAt("bank"))
			assert.is_nil(Suggest.WordAt("@service bank"))
			assert.is_nil(Suggest.WordAt("@service ", 9))
			assert.is_nil(Suggest.WordAt(""))
		end)
	end)

	describe("For", function()
		it("suggests only providers for a bare @, with the player's word", function()
			assert.are.same({ "vuelo", "servicio" }, words(Suggest.For("", SPANISH)))
		end)

		it("offers the level range last, plain, in the player's language (#671)", function()
			assert.are.same({ "vuelo", "servicio" }, words(Suggest.For("", SPANISH))) -- no creatures nor quests
			MapScoutAPI:RegisterProvider("creatures", { name = "Creatures", filter = "creature" })
			assert.are.same({ "vuelo", "servicio", "creature", "nivel:" },
				words(Suggest.For("", { SERVICES = SPANISH.SERVICES, FLIGHTS = SPANISH.FLIGHTS, LEVEL = { "nivel" } })))
			local list = Suggest.For("ni", { LEVEL = { "nivel" } })
			assert.are.equal("nivel:", list[#list].word)
			assert.is_true(list[#list].plain)
			assert.are.equal("level:", Suggest.For("lev")[1].word)
			for _, each in ipairs(Suggest.For("b", SPANISH)) do
				assert.is_nil(each.plain)
			end
			assert.are.same({ "nivel:10", 8 }, { Suggest.Complete("@ni", 3, "nivel:", true) .. "10",
				select(2, Suggest.Complete("@ni", 3, "nivel:", true)) + 2 })
		end)

		it("suggests providers and categories whose words start with what is typed", function()
			local list = Suggest.For("b", SPANISH)
			assert.are.same({ "buzon", "banco" }, words(list))
			assert.are.equal("Mailboxes", list[1].name)
			assert.are.equal("services", list[1].provider)
			assert.are.equal("mail", list[1].category)
		end)

		it("shows the English word when that is what is typed", function()
			assert.are.same({ "bank" }, words(Suggest.For("bank", SPANISH)))
			assert.is_true(Suggest.For("bank", SPANISH)[1].exact)
		end)

		it("ignores accents and case in what is typed", function()
			assert.are.same({ "buzon" }, words(Suggest.For("BUZÓ", SPANISH)))
		end)

		it("puts the word typed in full first", function()
			MapScoutAPI:RegisterProvider("vendors", { name = "Vendors", filter = "servicemen" })
			assert.are.same({ "service", "servicemen" }, words(Suggest.For("service")))
		end)

		it("leaves out providers and categories that are off", function()
			ns.Registry.SetCategoryEnabled("services", "bank", false)
			assert.are.same({ "buzon" }, words(Suggest.For("b", SPANISH)))
			ns.Registry.SetEnabled("services", false)
			assert.are.same({}, words(Suggest.For("b", SPANISH)))
			assert.are.same({ "vuelo" }, words(Suggest.For("", SPANISH)))
		end)

		it("suggests another addon's provider with its own word", function()
			MapScoutAPI:RegisterProvider("bridge", { name = "Bridge", filter = "bridge", filterAliases = { "route" } })
			assert.are.same({ "bridge" }, words(Suggest.For("bri")))
			assert.are.same({ "route" }, words(Suggest.For("rou")))
		end)

		it("shows at most Suggest.MAX", function()
			for i = 1, Suggest.MAX + 3 do
				MapScoutAPI:RegisterProvider("p" .. i, { name = "P", filter = "pp" .. i })
			end
			assert.are.equal(Suggest.MAX, #Suggest.For("pp"))
		end)

		it("is empty when nothing fits", function()
			assert.are.same({}, Suggest.For("zzz"))
		end)
	end)

	describe("OnlyWord", function()
		it("is true while the whole text is one @ word being typed", function()
			assert.is_true(Suggest.OnlyWord("@"))
			assert.is_true(Suggest.OnlyWord("@mi"))
			assert.is_true(Suggest.OnlyWord(" @mision"))
		end)

		it("is false once a word is chosen or more is typed", function()
			assert.is_false(Suggest.OnlyWord("@mision "))
			assert.is_false(Suggest.OnlyWord("@mi james"))
			assert.is_false(Suggest.OnlyWord("james @mi"))
			assert.is_false(Suggest.OnlyWord("james"))
			assert.is_false(Suggest.OnlyWord(""))
		end)
	end)

	describe("Complete", function()
		it("replaces the @ word with the chosen one and a space", function()
			assert.are.same({ "@servicio ", 10 }, { Suggest.Complete("@ser", 4, "servicio") })
			assert.are.same({ "forjaz @banco ", 14 }, { Suggest.Complete("forjaz @b", 9, "banco") })
		end)

		it("keeps the text after the word without a second space", function()
			assert.are.same({ "@banco forjaz", 7 }, { Suggest.Complete("@ba forjaz", 3, "banco") })
		end)

		it("leaves text without an @ word at the cursor as it is", function()
			assert.are.same({ "forjaz", 6 }, { Suggest.Complete("forjaz", 6, "banco") })
		end)
	end)
end)
