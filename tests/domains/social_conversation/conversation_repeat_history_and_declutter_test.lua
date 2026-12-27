-- Regression tests for unified PsychopatzConversationRepeatHistory, TopicRegistry
-- choiceRepeat/knowledgeFacet button decluttering vs manual typing parity,
-- invalidateKey early wake-up, auto-pruning, ConvoHooks deduplication, and
-- time-gap greetings.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.conversation_repeat_history_and_declutter", function()
    T.test("repeat_policies_invalidate_key_pruning_and_topic_registry_parity", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        local RepeatHistory = require("PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory")
        local TopicRegistry = require("PsychopatzCore/ConvoEngine/TopicRegistry")
        local Foundation = require("PsychopatzCore/ConvoEngine/Foundation")
        local ConvoHooks = require("PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")
        require("PsychopatzCore/Dialogue/Social/repeat_topic")

        RepeatHistory.Reset()

        -- 1. Foundation.IsFacetKnown supports occupation (roleKnown)
        T.equal(Foundation.IsFacetKnown({ knowledge = { roleKnown = false } }, "occupation"), false,
            "unknown occupation returns false")
        T.equal(Foundation.IsFacetKnown({ knowledge = { roleKnown = true, knownRoleLabel = "Merchant" } }, "occupation"), true,
            "known occupation returns true")

        -- 2. Flexible policies: one-time (maxUses=1), daily (oncePerDay), 3-day (cooldownDays=3),
        --    and early wake-up via invalidateKey
        local baseCtx = { characterUUID = "p_alpha", actorID = "npc_anna", worldAgeHours = 30 }
        local polOnce = { scope = "pair", maxUses = 1 }
        local polDaily = { scope = "pair", oncePerDay = true }
        local pol3Day = { scope = "pair", cooldownDays = 3 }
        local curRev = "rev_1"
        local polDynamic = { scope = "pair", cooldownHours = 24, invalidateKey = function() return curRev end }

        T.equal(RepeatHistory.Check("test:once", polOnce, baseCtx), true, "once topic initially allowed")
        RepeatHistory.Commit("test:once", polOnce, baseCtx)
        T.equal(RepeatHistory.Check("test:once", polOnce, { characterUUID = "p_alpha", actorID = "npc_anna", worldAgeHours = 500 }), false,
            "maxUses=1 stays hidden even weeks later")

        RepeatHistory.Commit("test:daily", polDaily, baseCtx)
        T.equal(RepeatHistory.Check("test:daily", polDaily, { characterUUID = "p_alpha", actorID = "npc_anna", worldAgeHours = 47 }), false,
            "oncePerDay stays hidden later the same day")
        T.equal(RepeatHistory.Check("test:daily", polDaily, { characterUUID = "p_alpha", actorID = "npc_anna", worldAgeHours = 48 }), true,
            "oncePerDay resets at midnight (day 2)")

        RepeatHistory.Commit("test:3day", pol3Day, baseCtx)
        T.equal(RepeatHistory.Check("test:3day", pol3Day, { characterUUID = "p_alpha", actorID = "npc_anna", worldAgeHours = 30 + 71 }), false,
            "3-day cooldown active at +71h")
        T.equal(RepeatHistory.Check("test:3day", pol3Day, { characterUUID = "p_alpha", actorID = "npc_anna", worldAgeHours = 30 + 72 }), true,
            "3-day cooldown expires cleanly at +72h")

        RepeatHistory.Commit("test:dyn", polDynamic, baseCtx)
        T.equal(RepeatHistory.Check("test:dyn", polDynamic, { characterUUID = "p_alpha", actorID = "npc_anna", worldAgeHours = 32 }), false,
            "dynamic topic hidden while invalidateKey unchanged")
        curRev = "rev_2"
        T.equal(RepeatHistory.Check("test:dyn", polDynamic, { characterUUID = "p_alpha", actorID = "npc_anna", worldAgeHours = 32 }), true,
            "dynamic topic wakes up early when invalidateKey changes")

        -- 3. Auto-pruning drops expired cooldowns while retaining maxUses entries
        local pruned = RepeatHistory.ExportPrunedEntries(30 + 100)
        local onceKey = RepeatHistory.BuildKey("pair", "p_alpha", "npc_anna", "test:once")
        local dailyKey = RepeatHistory.BuildKey("pair", "p_alpha", "npc_anna", "test:daily")
        local threeDayKey = RepeatHistory.BuildKey("pair", "p_alpha", "npc_anna", "test:3day")
        T.truthy(pruned[onceKey] ~= nil, "maxUses entry preserved across pruning")
        T.falsy(pruned[dailyKey] ~= nil, "expired daily entry pruned cleanly")
        T.falsy(pruned[threeDayKey] ~= nil, "expired 3-day entry pruned cleanly")

        -- 4. TopicRegistry.BuildChoices hides cooldown/known buttons while manual Dispatch still works
        TopicRegistry.UnregisterByOwner("TestDeclutter")
        TopicRegistry.Register({
            id = "td.weather",
            owner = "TestDeclutter",
            intent = "QUESTION",
            topic = "weather",
            choice = { id = "td_weather", label = "How's the weather?", order = 10 },
            choiceRepeat = { scope = "pair", oncePerDay = true, autoRepeatReply = true },
            handler = function() return "Clear skies today." end,
        })
        TopicRegistry.Register({
            id = "td.job",
            owner = "TestDeclutter",
            intent = "QUESTION",
            topic = "occupation",
            knowledgeFacet = "occupation",
            choice = { id = "td_job", label = "What do you do?", order = 20 },
            handler = function() return "I run the trades." end,
        })

        local c1 = { characterUUID = "p_beta", actorID = "npc_bob", worldAgeHours = 10, knowledge = { roleKnown = false } }
        local beforeChoices = TopicRegistry.BuildChoices("TestDeclutter", c1)
        T.equal(#beforeChoices, 2, "both weather and occupation buttons visible initially")

        local firstRes = TopicRegistry.Dispatch({ intent = "QUESTION", topic = "weather", rawText = "How's the weather?" }, c1, { owner = "TestDeclutter" })
        T.equal(firstRes.text, "Clear skies today.", "first weather ask returns live answer")

        c1.knowledge.roleKnown = true
        local afterChoices = TopicRegistry.BuildChoices("TestDeclutter", c1)
        T.equal(#afterChoices, 0, "both daily weather and known occupation vanish from buttons")

        local repeatRes = TopicRegistry.Dispatch({ intent = "QUESTION", topic = "weather", rawText = "How's the weather?" }, c1, { owner = "TestDeclutter" })
        T.equal(repeatRes.isRepeat, true, "manual re-typing weather still dispatches and flags isRepeat")
        T.truthy(type(repeatRes.text) == "string" and #repeatRes.text > 10 and repeatRes.text ~= "Clear skies today.",
            "manual re-typing weather returns grounded already-asked-today reply: " .. tostring(repeatRes.text))
        TopicRegistry.UnregisterByOwner("TestDeclutter")

        -- 5. ConvoHooks deduplication via RepeatHistory
        local actorWithMem = {
            actorId = "npc_doc",
            social = {
                memoryBank = {
                    { eventType = "medical_aid", targetKey = "player:p_beta", retention = "anchor" },
                },
            },
        }
        local hooks1 = ConvoHooks.Select(actorWithMem, { actorID = "npc_doc", worldAgeHours = 12 }, { playerKey = "player:p_beta", maxHooks = 1 })
        T.equal(#hooks1, 1, "medical aid hook surfaced initially")
        local hookCtx = { characterUUID = "player:p_beta", actorID = "npc_doc", worldAgeHours = 12, activeConvoHook = hooks1[1] }
        local ack = ConvoHooks.TryDispatch(hookCtx, { rawText = "tell me more" })
        T.truthy(ack and ack.branch == "CONVO_HOOK_ELABORATED", "hook elaborates cleanly")
        local hooks2 = ConvoHooks.Select(actorWithMem, { actorID = "npc_doc", worldAgeHours = 13 }, { playerKey = "player:p_beta", maxHooks = 1 })
        T.equal(#hooks2, 0, "acknowledged hook is retired via RepeatHistory")

        -- 6. Visit time-gap tracking
        RepeatHistory.RecordVisit("p_beta", "npc_bob", 100)
        T.equal(RepeatHistory.GetLastVisitGapHours("p_beta", "npc_bob", 101), 1, "1h gap detected")
        T.equal(RepeatHistory.GetLastVisitGapHours("p_beta", "npc_bob", 180), 80, "80h multi-day gap detected")

        RepeatHistory.Reset()
    end)
end)

T.finish()
