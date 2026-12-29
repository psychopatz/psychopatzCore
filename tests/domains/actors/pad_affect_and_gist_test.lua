-- Non-mocked tests for sparse RAM-only PAD affect inside PsychopatzFeeling,
-- 8-field ConversationGist inside ConvoSessionMemory, consolidated memoryBank
-- write-through, and unified TurnPipeline.ApplyInteractiveSocialTurn.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("actors.pad_affect_and_gist", function()
    T.test("pad_continuous_escalation_forgiveness_decay_and_zero_save_bytes", function()
        T.addPackagePaths()
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        Feeling.Reset()

        local forgiving = { actorID = "npc_forg", personality = { forgiveness = 88, aggression = 30, bravery = 60 } }
        local grudging = { actorID = "npc_grud", personality = { forgiveness = 15, aggression = 65, bravery = 60 } }

        -- Cumulative strikes drive Valence progressively lower
        Feeling.PushImpulse(forgiving, "player:1", { actID = "INSULT", insultSeverity = "moderate", worldAgeHours = 50.0 })
        local pF1 = Feeling.GetPAD(forgiving, "player:1", {}, 50.0)
        Feeling.PushImpulse(forgiving, "player:1", { actID = "INSULT", insultSeverity = "moderate", offenseCount = 2, worldAgeHours = 50.0 })
        local pF2 = Feeling.GetPAD(forgiving, "player:1", {}, 50.0)
        T.truthy(pF2.v < pF1.v, "second insult escalates PAD valence further negative")

        Feeling.PushImpulse(grudging, "player:1", { actID = "INSULT", insultSeverity = "moderate", worldAgeHours = 50.0 })
        Feeling.PushImpulse(grudging, "player:1", { actID = "INSULT", insultSeverity = "moderate", offenseCount = 2, worldAgeHours = 50.0 })
        local pG2 = Feeling.GetPAD(grudging, "player:1", {}, 50.0)
        T.truthy(pG2.v < pF2.v, "low-forgiveness actor takes sharper negative valence hit")

        -- After 8 WorldAgeHours (zero OnTick), forgiving cools much faster than grudging
        local pF8 = Feeling.GetPAD(forgiving, "player:1", {}, 58.0)
        local pG8 = Feeling.GetPAD(grudging, "player:1", {}, 58.0)
        T.truthy(pF8.v > pF2.v + 15, "forgiving actor cools meaningfully after 8h")
        T.truthy(pG8.v < pF8.v - 15, "low-forgiveness actor holds grudge much longer after 8h")

        -- Zero persisted fields written onto actor records
        T.equal(forgiving.pad, nil, "no PAD leaked onto persisted actor table")
        T.equal(grudging.feeling, nil, "no feeling leaked onto persisted actor table")
    end)

    T.test("gist_survives_clear_chat_and_consolidates_into_one_memory_bank_row", function()
        T.addPackagePaths()
        local SessionMemory = require("PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        SessionMemory.ResetAll()

        -- Small talk must NEVER write to memoryBank
        local social = { relationships = {}, memoryBank = {} }
        local working = SessionMemory.NewWorking({ topic = "weather" })
        SessionMemory.UpdateGist("npc_1", "player:patz", { lastTone = "neutral", worldAgeHours = 10 })
        local wroteSmall, reasonSmall = SessionMemory.CompactGistToSocial("npc_1", "player:patz", social, 10)
        T.equal(wroteSmall, false, "small talk never writes to memoryBank")
        T.equal(reasonSmall, "not_significant", "small talk reports not_significant")
        T.equal(#social.memoryBank, 0, "memoryBank remains empty after small talk")

        -- Repeated severe insults consolidate into ONE memoryBank row via consolidationKey
        for i = 1, 5 do
            SessionMemory.UpdateGist("npc_1", "player:patz", {
                offense = "vile_harassment",
                severity = "severe",
                worldAgeHours = 10 + (i * 0.05),
            })
            local wrote = SessionMemory.CompactGistToSocial("npc_1", "player:patz", social, 10 + (i * 0.05))
            T.equal(wrote, true, "severe grievance compacts into memoryBank")
        end
        T.equal(#social.memoryBank, 1, "5 repeated insults consolidate into 1 memoryBank row")
        T.equal(social.memoryBank[1].consolidationKey, "grievance:vile_harassment:player:patz", "uses canonical consolidationKey")
        T.equal(social.memoryBank[1].count, 5, "tracks consolidated strike count")
        T.equal(social.memoryBank[1].retentionClass, "SHORT", "uses bounded SHORT retention")

        -- ClearChatKeepGist clears ephemeral chat history while retaining ConversationGist
        SessionMemory.RecordTurn(working, { speakerID = "player:patz", intent = "INSULT" })
        T.equal(#working.turnHistory, 1, "turn history recorded before clear")
        local kept = SessionMemory.ClearChatKeepGist(working, "npc_1", "player:patz")
        T.equal(#working.turnHistory, 0, "ephemeral chat history cleared")
        T.truthy(kept ~= nil and kept.unresolvedOffense == "vile_harassment", "ConversationGist survives ClearChatKeepGist")
        T.equal(kept.offenseCount, 5, "offenseCount survives ClearChatKeepGist")
    end)

    T.test("turn_pipeline_accumulates_approval_and_deduplicates_sp_commits", function()
        T.addPackagePaths()
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local SessionMemory = require("PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        local TurnPipeline = require("PsychopatzCore/ConvoEngine/TurnPipeline")
        Feeling.Reset()
        SessionMemory.ResetAll()

        local npc = {
            id = "npc_angelita",
            name = "Angelita",
            personality = { compassion = 78, aggression = 35, bravery = 65, forgiveness = 45 },
            social = { relationships = {}, memoryBank = {} },
        }
        local rel = { approval = 0, respect = 0, familiarity = 0, hostilityCount = 0, targetKey = "player:patz" }
        npc.social.relationships["player:patz"] = rel

        local r1 = TurnPipeline.ApplyInteractiveSocialTurn({
            actor = npc, actorID = npc.id, targetKey = "player:patz",
            socialState = npc.social, relationship = rel,
            ir = { intent = "INSULT", speechAct = "INSULT", slots = { insultSeverity = "moderate" } },
            branch = "HOSTILE_REMARK_RECEIVED", worldAgeHours = 48.0, turnKey = "t1",
        })
        local app1 = rel.approval
        T.truthy(app1 < 0, "first insult drops approval below 0")

        -- Duplicate turnKey in SP must NOT double-mutate
        local r1Dup = TurnPipeline.ApplyInteractiveSocialTurn({
            actor = npc, actorID = npc.id, targetKey = "player:patz",
            socialState = npc.social, relationship = rel,
            ir = { intent = "INSULT", speechAct = "INSULT", slots = { insultSeverity = "moderate" } },
            branch = "HOSTILE_REMARK_RECEIVED", worldAgeHours = 48.0, turnKey = "t1",
        })
        T.equal(r1Dup.deduplicated, true, "duplicate turnKey deduplicated")
        T.equal(rel.approval, app1, "approval unchanged on deduplicated commit")

        -- Second distinct insult accumulates further negative (never resets to 0)
        local r2 = TurnPipeline.ApplyInteractiveSocialTurn({
            actor = npc, actorID = npc.id, targetKey = "player:patz",
            socialState = npc.social, relationship = rel,
            ir = { intent = "INSULT", speechAct = "INSULT", slots = { insultSeverity = "severe" } },
            branch = "HOSTILE_REMARK_RECEIVED", worldAgeHours = 48.1, turnKey = "t2",
        })
        T.truthy(rel.approval < app1, "second insult accumulates approval further negative")
        T.truthy(r2.pad.v < r1.pad.v, "second insult deepens PAD valence")
        T.equal(#npc.social.memoryBank, 1, "repeated insults consolidated into 1 memoryBank row")
        T.equal(npc.mood, nil, "never writes legacy ad-hoc npc.mood onto persisted actor")
        T.truthy(r2.legacyMood == "annoyed" or r2.legacyMood == "fed_up", "read-only legacyMood reflects aversive affect")
    end)
end)

T.finish("actors.pad_affect_and_gist")
