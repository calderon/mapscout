-- UI/QuestActions.lua: the quest log's actions in a result's menu (#553)
describe("UI/QuestActions.lua", function()
	local ns, actions, inLog, watched, pushable, canAbandon, group, calls, selected

	local function result(questID)
		return { item = { key = "quests:" .. questID, entry = { id = questID, questID = questID, name = "Romper huevos" } } }
	end

	before_each(function()
		ResetWoW()
		actions, calls, selected = {}, {}, 5
		inLog, watched, pushable, canAbandon, group = { [831] = true }, {}, true, true, true
		local function call(name)
			return function(...)
				calls[#calls + 1] = { name, ... }
			end
		end
		StubGlobals({
			C_QuestLog = {
				GetQuestWatchType = function(id) return watched[id] and 1 or nil end,
				AddQuestWatch = function(id) watched[id] = true end,
				RemoveQuestWatch = function(id) watched[id] = nil end,
				IsPushableQuest = function() return pushable end,
				CanAbandonQuest = function() return canAbandon end,
				GetSelectedQuest = function() return selected end,
				SetSelectedQuest = function(id)
					selected = id
					calls[#calls + 1] = { "select", id }
				end,
				SetAbandonQuest = call("setAbandon"),
				AbandonQuest = call("abandon"),
				GetTitleForQuestID = function() return "Las órdenes del almirante" end,
			},
			QuestLogPushQuest = call("push"),
			IsInGroup = function() return group end,
			UISpecialFrames = {},
		})
		ns = NewNamespace()
		ns.L = setmetatable({ QUEST_ABANDON_CONFIRM = "¿Abandonar «%s»?" }, { __index = function(_, k) return k end })
		ns.Menu = { Add = function(action) actions[action.id] = action end }
		ns.QuestDetails = { InLog = function(id) return inLog[id] == true end }
		ns.SelectQuest = function(id) return C_QuestLog.SetSelectedQuest(id) end
		LoadAddonFile("UI/QuestActions.lua", ns)

	end)

	it("offers them only for a quest in the player's log", function()
		assert.is_true(actions.questtrack.IsAvailable(result(831)))
		assert.is_true(actions.questabandon.IsAvailable(result(831)))
		assert.is_false(actions.questtrack.IsAvailable(result(999)))
		assert.is_false(actions.questabandon.IsAvailable(result(999)))
		assert.is_false(actions.questtrack.IsAvailable({ item = { entry = { id = 1, name = "Banco" } } }))
	end)

	it("tracks and untracks, its text following", function()
		assert.are.equal("QUEST_TRACK", actions.questtrack.text(result(831)))
		actions.questtrack.OnClick(result(831))
		assert.is_true(watched[831])
		assert.are.equal("QUEST_UNTRACK", actions.questtrack.text(result(831)))
		actions.questtrack.OnClick(result(831))
		assert.is_nil(watched[831])
	end)

	it("shares with the party only in a group and when it can be shared, the selection put back", function()
		assert.is_true(actions.questshare.IsAvailable(result(831)))
		assert.is_true(actions.questshare.IsEnabled(result(831)))
		actions.questshare.OnClick(result(831))
		assert.are.same({ { "select", 831 }, { "push" }, { "select", 5 } }, calls)
		group = false
		assert.is_true(actions.questshare.IsAvailable(result(831))) -- offered: greyed on the card
		assert.is_false(actions.questshare.IsEnabled(result(831)))
		group, pushable = true, false
		assert.is_false(actions.questshare.IsEnabled(result(831)))
	end)

	it("uses the game's words and order on a card", function()
		StubGlobals({ ABANDON_QUEST_ABBREV = "Abandonar", SHARE_QUEST_ABBREV = "Compartir",
			TRACK_QUEST_ABBREV = "Seguir", UNTRACK_QUEST_ABBREV = "No seguim." })
		assert.are.same({ 1, 2, 3 }, { actions.questabandon.cardRow, actions.questshare.cardRow,
			actions.questtrack.cardRow })
		assert.are.equal("Abandonar", actions.questabandon.cardText(result(831)))
		assert.are.equal("Seguir", actions.questtrack.cardText(result(831)))
		watched[831] = true
		assert.are.equal("No seguim.", actions.questtrack.cardText(result(831)))
		assert.are.equal("Compartir", actions.questshare.cardText(result(831)))
	end)

	it("abandons only after its own confirmation", function()
		actions.questabandon.OnClick(result(831))
		assert.are.same({}, calls) -- only asked
		local dialog
		for _, frame in ipairs(FakeFrames) do
			if frame.name == "MapScoutAbandonDialog" then
				dialog = frame
			end
		end
		assert.is_true(dialog.shown)
		assert.are.equal("¿Abandonar «Las órdenes del almirante»?", dialog.Text:GetText())
		dialog.No.scripts.OnClick()
		assert.are.same({}, calls)
		actions.questabandon.OnClick(result(831))
		dialog.Yes.scripts.OnClick()
		assert.are.same({ { "select", 831 }, { "setAbandon" }, { "abandon" }, { "select", 5 } }, calls)
	end)

	it("is not offered when the game says it can't be abandoned", function()
		canAbandon = false
		assert.is_false(actions.questabandon.IsAvailable(result(831)))
	end)
end)
