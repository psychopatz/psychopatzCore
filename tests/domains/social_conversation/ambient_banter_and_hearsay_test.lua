-- Regression & performance tests for AmbientCircleRunner (replaces retired PsychopatzAmbientBanter).
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.ambient_banter_and_hearsay", function()
    T.test("cooldown_gated_circle_records_overheard_quirk_and_supports_dual_sinks", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "server" },
        })
        local Runner = require("PsychopatzCore/ConvoEngine/AmbientCircleRunner")
        local Inquiry = require("PsychopatzCore/Actors/PsychopatzSocialInquiry")
        local Actors = require("PsychopatzCore/Actors/PsychopatzActors")
        local Server = require("PsychopatzCore/Actors/PsychopatzActorKnowledgeServer")

        Runner.Reset()

        local abdul = Actors.Ensure({
            actorId = "npc_banter_abdul",
            identity = { displayName = "Abdul Karim", forename = "Abdul", surname = "Karim" },
        })
        local marcus = Actors.Ensure({
            actorId = "npc_banter_marcus",
            identity = { displayName = "Marcus Cole", forename = "Marcus", surname = "Cole" },
        })

        -- 1. Quirk reveal banter runs through ConvoSession + emits suspected smoker fact
        local sinkLines = {}
        local c1 = Runner.OpenCircle({
            participants = { abdul, marcus },
            context = { quirkA = "smoker" },
            nowSec = 1000,
            deliverySink = function(turn) sinkLines[#sinkLines + 1] = turn end,
        })
        T.truthy(type(c1) == "table" and c1.kind == "quirk_reveal", "opens quirk_reveal circle")
        Runner.StepTurn(c1, 1000)
        Runner.StepTurn(c1, 2000)
        T.truthy(#sinkLines >= 2, "deliverySink receives >= 2 banter lines")
        T.equal(#c1.overheardFacts, 1)
        T.equal(c1.overheardFacts[1].facts["social.quirk"].value, "smoker")
        T.equal(c1.overheardFacts[1].facts["social.quirk"].status, "suspected")

        -- 2. Strictly cooldown-gated (same pair blocked within 150s)
        local blocked, blockErr = Runner.OpenCircle({
            participants = { abdul, marcus },
            context = { quirkA = "smoker" },
            nowSec = 1050,
        })
        T.falsy(blocked, "same pair blocked during cooldown window")
        T.equal(blockErr, "pair_on_cooldown")

        local allowedAfter = Runner.OpenCircle({
            participants = { abdul, marcus },
            context = {
                worldFacts = { { subjectLabel = "gunfire", locationLabel = "Rosewood", timeLabel = "this morning" } },
            },
            nowSec = 1200,
        })
        T.truthy(type(allowedAfter) == "table" and allowedAfter.kind == "world_news",
            "pair opens world_news circle after cooldown expires")

        -- 3. Overheard fact persists into ActorKnowledgeServer & renders in RelationshipPanel summary
        local player = { characterUUID = "test-overheard-player" }
        local recCount = Runner.RecordOverheardFacts(player, c1.overheardFacts)
        T.equal(recCount, 1, "RecordOverheardFacts persists suspected quirk")
        local okSnap, snap = Server.HandleKnowledgeRequest(player, { actorID = abdul.actorId })
        T.truthy(okSnap and snap and snap.socialQuirk == "smoker", "projected snapshot exposes socialQuirk=smoker")
        local intelLine = Inquiry.FormatKnowledgeSummary(snap)
        T.equal(intelLine, "Word of mouth: Smokes", "RelationshipPanel summary shows overheard Smokes intel")

        -- 4. Extensible domain story provider parity (same story runs identically into two distinct sinks)
        Runner.Reset()
        Runner.RegisterStoryProvider("test.domain_provider", {
            owner = "TestMod",
            priority = 90,
            select = function(_, ctx)
                if ctx.domainTag == "caravan" then
                    return { storyID = "core.ambient.downtime_weather", kind = "domain_caravan", topic = "caravan_stop", maxTurns = 2 }
                end
                return nil
            end,
        })
        local liveSink, stageSink = {}, {}
        local liveCircle = Runner.OpenCircle({
            participants = { abdul, marcus },
            context = { domainTag = "caravan" },
            skipCooldown = true,
            deliverySink = function(t) liveSink[#liveSink + 1] = t.text end,
        })
        local stageCircle = Runner.OpenCircle({
            participants = { abdul, marcus },
            context = { domainTag = "caravan" },
            skipCooldown = true,
            deliverySink = function(t) stageSink[#stageSink + 1] = t.text end,
        })
        T.equal(liveCircle.providerID, "test.domain_provider")
        T.equal(stageCircle.providerID, "test.domain_provider")
        Runner.StepTurn(liveCircle, 100); Runner.StepTurn(liveCircle, 200)
        Runner.StepTurn(stageCircle, 100); Runner.StepTurn(stageCircle, 200)
        T.truthy(#liveSink >= 2 and #stageSink >= 2, "both live and squad sinks receive multi-turn lines")
        Runner.UnregisterStoryProvider("test.domain_provider")

        -- 5. Bounded 64-pair cooldown table cap across 100 distinct pairs
        Runner.Reset()
        for i = 1, 100 do
            Runner.OpenCircle({
                participants = { { actorId = "a_" .. tostring(i) }, { actorId = "b_" .. tostring(i) } },
                nowSec = i * 10,
            })
        end
        T.truthy(Runner._pairCooldowns:Count() <= Runner.MAX_COOLDOWN_PAIRS,
            "pair cooldown cache stays <= " .. tostring(Runner.MAX_COOLDOWN_PAIRS))

        -- 6. PsychopatzAmbientBanter is fully retired (zero shims)
        T.equal(PsychopatzCore.ConvoEngine.AmbientBanter, nil, "retired AmbientBanter global removed")
    end)
end)

T.finish("social_conversation.ambient_banter_and_hearsay")
