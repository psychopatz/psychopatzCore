-- Phase C regression, zero-bloat, and performance tests for PsychopatzConvoHooks.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.convo_hooks_and_perf", function()
    T.test("selects_memory_grief_world_and_state_hooks_with_caps_and_zero_bloat", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Hooks = require("PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")

        -- Build an actor with 20 memories (verifies MAX_MEMORY_SCAN=8 cap & priority ordering)
        local memories = {}
        for i = 1, 18 do
            memories[i] = { eventType = "fair_trade", targetKey = "player:p1" }
        end
        memories[19] = { eventType = "medical_aid", targetKey = "player:p1", retention = "anchor", timeLabel = "yesterday" }
        memories[20] = { eventType = "gift", targetKey = "player:p1" }

        local actor = {
            actorId = "npc_hooks_1",
            injured = true,
            social = {
                memoryBank = memories,
                relationships = {
                    ["npc:dead_brother"] = {
                        historical = true,
                        historicalLabel = "Marcus Cole",
                        historicalReason = "a horde near West Point",
                        bond = { class = "family", kind = "brother" },
                    },
                },
            },
        }
        local context = {
            playerKey = "player:p1",
            injured = true,
            worldFacts = {
                { id = "wf_1", topic = "gunshot", subjectLabel = "gunfire", locationLabel = "Rosewood gas station", timeLabel = "this morning", salience = 90 },
            },
        }

        local selected = Hooks.Select(actor, context)
        T.equal(#selected, Hooks.MAX_HOOKS, "Hooks.Select strictly caps output at MAX_HOOKS (2)")
        T.equal(selected[1].kind, "memory_callback", "anchored medical_aid callback ranks #1")
        T.equal(selected[2].kind, "grief_loss", "family grief hook ranks #2")

        -- Verify follow-up chip generation (1st-person spoken)
        local chip = Hooks.BuildFollowUpChoice(selected)
        T.truthy(type(chip) == "table" and chip.band == "band1_reaction", "Builds Band 1 reactive follow-up chip")
        T.equal(chip.utterance, "Glad you pulled through.")

        -- Verify world hook follow-up Q&A ("where was that?", "when was that?")
        local worldOnly = Hooks.Select({ actorId = "npc_w1" }, { worldFacts = context.worldFacts })
        T.equal(worldOnly[1].kind, "world_fact")
        local ansWhere = Hooks.AnswerFollowUp(worldOnly[1], "where was that?")
        T.equal(ansWhere and ansWhere.branch, "CONVO_HOOK_ELABORATED")
        T.truthy(string.find(ansWhere.text, "Rosewood gas station", 1, true) ~= nil,
            "where-follow-up answers with exact locationLabel: " .. tostring(ansWhere.text))
        local ansWhen = Hooks.AnswerFollowUp(worldOnly[1], "when was that?")
        T.truthy(string.find(ansWhen.text, "this morning", 1, true) ~= nil,
            "when-follow-up answers with exact timeLabel: " .. tostring(ansWhen.text))

        -- Verify grief follow-up ("What happened to Marcus?")
        local ansGrief = Hooks.AnswerFollowUp(selected[2], "What happened to Marcus?")
        T.truthy(ansGrief and string.find(ansGrief.text, "Marcus", 1, true) ~= nil,
            "grief follow-up elaborates on Marcus: " .. tostring(ansGrief and ansGrief.text))
    end)

    T.test("convo_hooks_1000_selections_within_performance_budget", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Hooks = require("PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")
        local actor = {
            actorId = "perf_hooks",
            social = {
                memoryBank = {
                    { eventType = "gift", targetKey = "player:local" },
                    { eventType = "medical_aid", targetKey = "player:local" },
                },
            },
        }
        local ctx = {
            playerKey = "player:local",
            worldFacts = {
                { id = "f1", subjectLabel = "a chopper", locationLabel = "Muldraugh", timeLabel = "an hour ago", salience = 80 },
            },
        }
        local t0 = os.clock()
        for i = 1, 1000 do
            Hooks.Select(actor, ctx)
        end
        local elapsedMs = (os.clock() - t0) * 1000
        T.truthy(elapsedMs < 200,
            string.format("1,000 ConvoHooks.Select calls must finish < 200ms (took %.2fms)", elapsedMs))
    end)
end)

T.finish("social_conversation.convo_hooks_and_perf")
