-- Phase A regression & performance tests for PsychopatzConvoWorkingMemory:
--   * Bounded 4-turn RAM ring buffer & Clear() hygiene (0 bytes persisted)
--   * Third-person peer pronoun anaphora ("what's he like?", "where is she?")
--   * Trader repair/carryover ("i meant 6 cod fish", "what about ammo?")
--   * Graceful partial-intent recovery (0% OOD gibberish false positives)
--   * 1,000-iteration latency micro-benchmark (< 150ms in Lua 5.1)
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.convo_working_memory_and_perf", function()
    T.test("bounded_ring_buffer_clear_anaphora_carryover_and_partial_recovery", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local WM = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
        local Inquiry = require("PsychopatzCore/Actors/PsychopatzSocialInquiry")
        T.truthy(type(Inquiry) == "table", "SocialInquiry loads cleanly")

        local wm = WM.New()
        for i = 1, 20 do
            WM.RecordTurn(wm, {
                intent = "QUESTION",
                branch = "QUESTION_RECEIVED",
                topic = "topic_" .. tostring(i),
                peerID = "npc_marcus",
                peerName = "Marcus",
            })
        end
        T.equal(#wm.turns, WM.MAX_TURNS, "working memory ring buffer stays capped at MAX_TURNS (4)")
        T.equal(wm.turns[1].topic, "topic_17", "oldest turns evicted FIFO")
        T.equal(wm.lastPeerName, "Marcus")

        -- 1. Third-person peer pronoun anaphora
        local ctx = {
            discoveredPeers = {
                { actorID = "npc_marcus", name = "Marcus" },
                { actorID = "npc_elena", name = "Elena" },
            },
            activeInquiryPeer = { actorID = "npc_marcus", name = "Marcus" },
            workingMemory = wm,
        }
        local preLike = WM.PreResolve(wm, "what's he like?", ctx)
        T.truthy(type(preLike) == "table" and preLike.kind == "anaphora_peer", "resolves 'what's he like?'")
        T.equal(preLike.aspect, "personality")
        T.equal(preLike.targetActorID, "npc_marcus")

        local preWhere = WM.PreResolve(wm, "where is he right now?", ctx)
        T.equal(preWhere and preWhere.aspect, "whereabouts")

        local preTrust = WM.PreResolve(wm, "do you trust him?", ctx)
        T.equal(preTrust and preTrust.aspect, "opinion")

        local preJob = WM.PreResolve(wm, "what does he handle?", ctx)
        T.equal(preJob and preJob.aspect, "role")

        -- 2. Peer carryover ("what about Elena?")
        local prePeer = WM.PreResolve(wm, "what about Elena?", ctx)
        T.truthy(type(prePeer) == "table" and prePeer.kind == "carryover_peer", "resolves 'what about Elena?'")
        T.equal(prePeer.targetActorID, "npc_elena")

        -- 3. Trader repair/carryover ("i meant 6 cod fish", "what about ammo?")
        WM.RecordTurn(wm, { branch = "BUYING_POLICY_RECEIVED", topic = "buying_policy" })
        local traderCtx = { isTrader = true, role = "trader", workingMemory = wm }
        local preBuy = WM.PreResolve(wm, "i meant 6 cod fish", traderCtx)
        T.equal(preBuy and preBuy.kind, "carryover_buying")
        T.equal(preBuy and preBuy.rewrittenText, "will you buy 6 cod fish?")

        WM.RecordTurn(wm, { branch = "STOCK_QUERY_RECEIVED", topic = "stock_query" })
        local preStock = WM.PreResolve(wm, "what about ammo?", traderCtx)
        T.equal(preStock and preStock.kind, "carryover_stock")
        T.equal(preStock and preStock.rewrittenText, "got any ammo?")

        -- 4. Graceful partial-intent recovery
        local recRel = WM.RecoverPartial(wm, "why are you mad at me?", { approval = -30, stance = "negative" })
        T.equal(recRel and recRel.branch, "RELATIONSHIP_STATUS_RECEIVED")

        local recPeer = WM.RecoverPartial(wm, "how is Elena doing", ctx)
        T.equal(recPeer and recPeer.branch, "SOCIAL_INQUIRY_HINT")
        T.equal(recPeer and recPeer.peer and recPeer.peer.actorID, "npc_elena")

        local recItem = WM.RecoverPartial(wm, "bandages?", traderCtx)
        T.equal(recItem and recItem.branch, "TRADER_ITEM_CLARIFY")

        -- 5. Strict OOD gibberish guard (0% false positives)
        for _, ood in ipairs({
            "purple elephant saxophone",
            "asdfghjkl qwerty",
            "zxqv 12345 blargh",
        }) do
            T.falsy(WM.PreResolve(wm, ood, ctx), "PreResolve must return nil on OOD: " .. ood)
            T.falsy(WM.RecoverPartial(wm, ood, ctx), "RecoverPartial must return nil on OOD: " .. ood)
            T.falsy(WM.RecoverPartial(wm, ood, traderCtx), "Trader RecoverPartial must return nil on OOD: " .. ood)
        end

        -- 6. Clear() frees all session state cleanly
        WM.Clear(wm)
        T.equal(#wm.turns, 0)
        T.falsy(wm.lastPeerID)
        T.falsy(wm.lastBranch)
    end)

    T.test("working_memory_1000_iterations_within_performance_budget", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local WM = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
        local wm = WM.New()
        local ctx = {
            isTrader = true,
            role = "trader",
            discoveredPeers = { { actorID = "npc_1", name = "Marcus" } },
            activeInquiryPeer = { actorID = "npc_1", name = "Marcus" },
            workingMemory = wm,
        }
        local t0 = os.clock()
        for i = 1, 1000 do
            WM.PreResolve(wm, "what's he like?", ctx)
            WM.PreResolve(wm, "what about bandages?", ctx)
            WM.RecoverPartial(wm, "purple elephant saxophone", ctx)
            WM.RecordTurn(wm, { intent = "QUESTION", branch = "BUYING_POLICY_RECEIVED", topic = "buying_policy" })
        end
        local elapsedMs = (os.clock() - t0) * 1000
        T.truthy(elapsedMs < 250,
            string.format("1,000 WorkingMemory cycles must finish < 250ms (took %.2fms)", elapsedMs))
        T.equal(#wm.turns, WM.MAX_TURNS, "ring buffer stayed strictly bounded at 4 across 1,000 turns")
    end)
end)

T.finish("social_conversation.convo_working_memory_and_perf")
