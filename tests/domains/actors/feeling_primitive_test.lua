local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("actors.feeling_primitive", function()
    T.test("all_12_canonical_feelings_reachable_and_personality_modulated", function()
        T.addPackagePaths()
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        Feeling.Reset()

        T.equal(#Feeling.CANONICAL, 12, "exactly 12 canonical feelings")
        for _, f in ipairs(Feeling.CANONICAL) do
            T.equal(Feeling.IsValid(f), true, "canonical feeling valid: " .. f)
            T.truthy(Feeling.FamilyOf(f) ~= nil, "feeling has family: " .. f)
        end

        -- Same stimulus (INSULT) produces distinct feelings across personality archetypes
        local hothead = { actorID = "npc_hot", personality = { aggression = 82, bravery = 70, forgiveness = 20 } }
        local timid = { actorID = "npc_timid", personality = { aggression = 20, bravery = 22, compassion = 35, forgiveness = 40 } }
        local forgiving = { actorID = "npc_kind", personality = { aggression = 25, bravery = 55, forgiveness = 85 } }

        Feeling.RecordStimulus(hothead, "player:1", { actID = "INSULT", worldAgeHours = 10 })
        Feeling.RecordStimulus(timid, "player:1", { actID = "INSULT", worldAgeHours = 10 })
        Feeling.RecordStimulus(forgiving, "player:1", { actID = "INSULT", worldAgeHours = 10 })

        local rHot = Feeling.Resolve(hothead, { targetKey = "player:1" }, { worldAgeHours = 10.1 })
        local rTimid = Feeling.Resolve(timid, { targetKey = "player:1" }, { worldAgeHours = 10.1 })
        local rForg = Feeling.Resolve(forgiving, { targetKey = "player:1" }, { worldAgeHours = 10.1 })

        T.equal(rHot.feeling, "angry", "high-aggression actor gets angry on INSULT")
        T.equal(rHot.feelingFamily, "aversive", "angry belongs to aversive family")
        T.equal(rTimid.feeling, "afraid", "low-bravery actor gets afraid on INSULT")
        T.equal(rTimid.feelingFamily, "vulnerable", "afraid belongs to vulnerable family")
        T.equal(rForg.feeling, "annoyed", "high-forgiveness actor gets mildly annoyed on INSULT")
        T.equal(rForg.feelingIntensity, "mild", "forgiving actor intensity is mild")

        -- Same stimulus (FLIRT) diverges by standing + sociability
        local warmFriend = { actorID = "npc_warm", personality = { sociability = 75, aggression = 25 } }
        local roughStranger = { actorID = "npc_rough", personality = { sociability = 25, aggression = 78 } }
        Feeling.RecordStimulus(warmFriend, "player:1", { actID = "FLIRT", approval = 50, worldAgeHours = 10 })
        Feeling.RecordStimulus(roughStranger, "player:1", { actID = "FLIRT", approval = -20, worldAgeHours = 10 })
        T.equal(Feeling.Resolve(warmFriend, { targetKey = "player:1" }, { worldAgeHours = 10.1 }).feeling, "flirty", "warm friend reciprocates FLIRT")
        T.equal(Feeling.Resolve(roughStranger, { targetKey = "player:1" }, { worldAgeHours = 10.1 }).feeling, "annoyed", "hostile rough stranger rebuffs FLIRT")

        -- Verify remaining feelings are deterministically reachable
        local a = { actorID = "npc_probe", personality = { compassion = 65, sociability = 60, bravery = 50, aggression = 40, forgiveness = 60, materialism = 75, loyalty = 70 } }
        Feeling.RecordStimulus(a, "p:gift", { actID = "GIFT", highValue = true, worldAgeHours = 10 })
        T.equal(Feeling.Resolve(a, { targetKey = "p:gift" }, { worldAgeHours = 10.1 }).feeling, "grateful", "GIFT -> grateful")

        Feeling.RecordStimulus(a, "p:spoiled", { actID = "TRADE_SPOILED", worldAgeHours = 10 })
        T.equal(Feeling.Resolve(a, { targetKey = "p:spoiled" }, { worldAgeHours = 10.1 }).feeling, "disgust", "TRADE_SPOILED -> disgust")

        Feeling.RecordStimulus(a, "p:guilt", { actID = "GUILT", worldAgeHours = 10 })
        T.equal(Feeling.Resolve(a, { targetKey = "p:guilt" }, { worldAgeHours = 10.1 }).feeling, "guilty", "GUILT -> guilty")

        Feeling.RecordStimulus(a, "p:grief", { actID = "GRIEF", worldAgeHours = 10 })
        T.equal(Feeling.Resolve(a, { targetKey = "p:grief" }, { worldAgeHours = 10.1 }).feeling, "sad", "GRIEF -> sad")

        Feeling.RecordStimulus(a, "p:joke", { actID = "JOKE", approval = 30, worldAgeHours = 10 })
        T.equal(Feeling.Resolve(a, { targetKey = "p:joke" }, { worldAgeHours = 10.1 }).feeling, "happy", "JOKE -> happy")

        Feeling.RecordStimulus(a, "p:proud", { actID = "TRADE_SUCCESS", worldAgeHours = 10 })
        T.equal(Feeling.Resolve(a, { targetKey = "p:proud" }, { worldAgeHours = 10.1 }).feeling, "proud", "high materialism TRADE_SUCCESS -> proud")

        local wary = { actorID = "npc_wary", personality = { sociability = 20, aggression = 55 } }
        T.equal(Feeling.Resolve(wary, { familiarity = 0 }, { worldAgeHours = 10 }).feeling, "suspicious", "guarded stranger baseline -> suspicious")

        local neutral = { actorID = "npc_calm", personality = { sociability = 50, aggression = 50, bravery = 50, loyalty = 50 } }
        T.equal(Feeling.Resolve(neutral, { familiarity = 25 }, { worldAgeHours = 10 }).feeling, "calm", "balanced actor baseline -> calm")
    end)

    T.test("lazy_world_age_decay_and_zero_persistence_footprint", function()
        T.addPackagePaths()
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        Feeling.Reset()

        local actor = { actorID = "npc_decay", personality = { aggression = 80, bravery = 60 } }
        Feeling.RecordStimulus(actor, "player:1", {
            actID = "THREATEN",
            worldAgeHours = 100.0,
            ttlHours = 2.0,
        })

        local rNow = Feeling.Resolve(actor, { targetKey = "player:1" }, { worldAgeHours = 100.1 })
        T.equal(rNow.feeling, "angry", "active stimulus immediately after threat")
        T.equal(rNow.feelingIntensity, "strong", "starts at strong intensity")

        local rLate = Feeling.Resolve(actor, { targetKey = "player:1" }, { worldAgeHours = 101.5 })
        T.equal(rLate.feeling, "angry", "still active before ttl")
        T.equal(rLate.feelingIntensity, "moderate", "lazily decays strong -> moderate past 65% TTL")

        local rExpired = Feeling.Resolve(actor, { targetKey = "player:1", familiarity = 30 }, { worldAgeHours = 102.5 })
        T.truthy(rExpired.source ~= "stimulus", "stimulus expires lazily after TTL without OnTick")

        -- Zero mutation on the actor table itself (0 bytes persisted)
        T.equal(actor.feeling, nil, "Feeling.Resolve/RecordStimulus never writes to actor table")
        T.equal(actor.stimuli, nil, "no stimulus table leaked onto persisted actor record")
    end)

    T.test("compose_with_opener_prevents_double_opener_and_formats_trace", function()
        T.addPackagePaths()
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")

        Dialogue.Define({
            owner = "TestFeelingCompose",
            pools = {
                ["feeling.opener"] = {
                    { id = "test_fo_angry", when = { feeling = "angry" }, lines = { "Watch yourself." } },
                    { id = "test_fo_fallback", tier = "fallback", lines = { "Listen." } },
                },
                ["test.compose.factual"] = {
                    { id = "tc_fact_fb", tier = "fallback", lines = { "I have three bandages left." } },
                },
                ["test.compose.emotional"] = {
                    { id = "tc_emo_angry", when = { feeling = "angry" }, lines = { "Not selling you a damn thing." } },
                    { id = "tc_emo_fb", tier = "fallback", lines = { "Sure, take a look." } },
                },
            },
        })

        local resolved = { feeling = "angry", feelingFamily = "aversive", feelingIntensity = "strong", secondaryFeeling = "suspicious", source = "stimulus", reasons = { "stimulus:insult" } }
        local ctx = Feeling.ApplyToDialogueContext({ stance = "negative" }, resolved)

        local line1, _, opener1 = Feeling.ComposeWithOpener("test.compose.factual", ctx, nil, "s1")
        T.equal(opener1, "test_fo_angry", "factual fallback body gets composed with feeling.opener")
        T.truthy(string.find(line1, "Watch yourself.", 1, true) ~= nil, "composed line includes opener")
        T.truthy(string.find(line1, "three bandages", 1, true) ~= nil, "composed line includes factual body")

        local line2, _, opener2 = Feeling.ComposeWithOpener("test.compose.emotional", ctx, nil, "s2")
        T.equal(opener2, nil, "exact feeling-authored body suppresses duplicate opener")
        T.equal(line2, "Not selling you a damn thing.", "exact body returned verbatim without double-opener")

        local trace = Feeling.FormatTrace(resolved)
        T.truthy(string.find(trace, "feeling=angry(strong)", 1, true) ~= nil, "trace formats feeling and intensity")
        T.truthy(string.find(trace, "secondary=suspicious", 1, true) ~= nil, "trace includes secondary feeling")
    end)
end)

T.finish("actors.feeling_primitive")
