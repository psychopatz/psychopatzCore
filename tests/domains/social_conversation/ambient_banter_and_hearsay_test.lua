-- Regression & performance tests for PsychopatzAmbientBanter (overheard hearsay discovery).
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.ambient_banter_and_hearsay", function()
    T.test("cooldown_gated_banter_records_overheard_quirk_into_knowledge_summary", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "server" },
        })
        local Banter = require("PsychopatzCore/ConvoEngine/PsychopatzAmbientBanter")
        local Inquiry = require("PsychopatzCore/Actors/PsychopatzSocialInquiry")
        local Actors = require("PsychopatzCore/Actors/PsychopatzActors")
        local Server = require("PsychopatzCore/Actors/PsychopatzActorKnowledgeServer")

        Banter.ResetCooldowns()

        local abdul = Actors.Ensure({
            actorId = "npc_banter_abdul",
            identity = { displayName = "Abdul Karim", forename = "Abdul", surname = "Karim" },
        })
        local marcus = Actors.Ensure({
            actorId = "npc_banter_marcus",
            identity = { displayName = "Marcus Cole", forename = "Marcus", surname = "Cole" },
        })

        -- 1. Quirk reveal banter generates 2 lines + suspected smoker fact
        local b1 = Banter.TryGenerate(abdul, marcus, { quirkA = "smoker" }, 1000)
        T.truthy(type(b1) == "table" and b1.kind == "quirk_reveal", "generates quirk_reveal banter")
        T.equal(#b1.lines, 2)
        T.equal(#b1.overheardFacts, 1)
        T.equal(b1.overheardFacts[1].facts["social.quirk"].value, "smoker")
        T.equal(b1.overheardFacts[1].facts["social.quirk"].status, "suspected")

        -- 2. Strictly cooldown-gated (same pair blocked within 150s)
        local blocked = Banter.TryGenerate(abdul, marcus, { quirkA = "smoker" }, 1050)
        T.falsy(blocked, "same pair blocked during cooldown window")
        local allowedAfter = Banter.TryGenerate(abdul, marcus, {
            worldFacts = { { subjectLabel = "gunfire", locationLabel = "Rosewood", timeLabel = "this morning" } },
        }, 1200)
        T.truthy(type(allowedAfter) == "table" and allowedAfter.kind == "world_news",
            "pair generates world_news banter after cooldown expires")

        -- 3. Overheard fact persists into ActorKnowledgeServer & renders in RelationshipPanel summary!
        local player = { characterUUID = "test-overheard-player" }
        local recCount = Banter.RecordOverheardFacts(player, b1.overheardFacts)
        T.equal(recCount, 1, "RecordOverheardFacts persists suspected quirk")
        local okSnap, snap = Server.HandleKnowledgeRequest(player, { actorID = abdul.actorId })
        T.truthy(okSnap and snap and snap.socialQuirk == "smoker", "projected snapshot exposes socialQuirk=smoker")
        local intelLine = Inquiry.FormatKnowledgeSummary(snap)
        T.equal(intelLine, "Word of mouth: Smokes", "RelationshipPanel summary shows overheard Smokes intel")

        -- 4. Bounded 64-pair cooldown table cap across 100 distinct pairs
        Banter.ResetCooldowns()
        for i = 1, 100 do
            Banter.TryGenerate({ actorId = "a_" .. tostring(i) }, { actorId = "b_" .. tostring(i) }, {}, i * 10)
        end
        local pairCount = 0
        for _ in pairs(Banter._pairCooldowns) do pairCount = pairCount + 1 end
        T.truthy(pairCount <= Banter.MAX_COOLDOWN_PAIRS,
            "pair cooldown table stays <= " .. tostring(Banter.MAX_COOLDOWN_PAIRS))
    end)
end)

T.finish("social_conversation.ambient_banter_and_hearsay")
