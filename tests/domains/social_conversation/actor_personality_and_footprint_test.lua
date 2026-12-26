-- Phase B regression, zero-bloat, and performance tests for PsychopatzActorPersonality.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.actor_personality_and_footprint", function()
    T.test("zero_bloat_derivation_sparse_overrides_role_nudges_and_lru_cap", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Personality = require("PsychopatzCore/Actors/PsychopatzActorPersonality")
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")

        Personality.ClearCache()

        -- 1. Zero-bloat contract: resolving a default actor NEVER mutates or adds keys to it.
        local rawActor = {
            actorId = "npc_zero_bloat_1",
            role = "medic",
            identity = { identitySeed = "seed_medic_42" },
        }
        local keysBefore = 0
        for _ in pairs(rawActor) do keysBefore = keysBefore + 1 end
        local prof1 = Personality.Resolve(rawActor)
        local prof2 = Personality.Resolve(rawActor)
        local keysAfter = 0
        for _ in pairs(rawActor) do keysAfter = keysAfter + 1 end

        T.equal(keysAfter, keysBefore, "Personality.Resolve must add 0 keys/bytes to default actor record")
        T.equal(prof1.source, "derived")
        T.equal(prof1.axes.compassion, prof2.axes.compassion, "derived personality is 100% deterministic")
        T.equal(prof1.voiceRegister, prof2.voiceRegister)

        -- 2. Role nudges produce distinct voice registers for bandit vs trader
        local bandit = Personality.Resolve({ actorId = "b1", role = "bandit", identity = { identitySeed = "s1" } })
        local trader = Personality.Resolve({ actorId = "t1", role = "trader", identity = { identitySeed = "s1" } })
        T.equal(bandit.voiceRegister, "rough", "bandit resolves to rough voiceRegister")
        T.truthy(trader.voiceRegister == "mercantile" or trader.voiceRegister == "rough",
            "trader resolves to mercantile/rough voiceRegister")
        T.truthy(bandit.axes.aggression > trader.axes.aggression, "bandit gets aggression nudge over trader on same seed")

        -- 3. Explicit live personality overrides win over derived defaults
        local customActor = {
            actorId = "npc_custom_1",
            role = "settler",
            personality = { compassion = 90, sociability = 85, aggression = 10 },
        }
        local customProf = Personality.Resolve(customActor)
        T.equal(customProf.source, "explicit")
        T.equal(customProf.axes.compassion, 90)
        T.equal(customProf.bands.compassion, "high")
        T.equal(customProf.voiceRegister, "warm")
        T.equal(customProf.verbosity, "chatty")

        -- 4. ApplyToDialogueContext populates all Dialogue KnownWhenKeys cleanly
        local ctx = {}
        Personality.ApplyToDialogueContext(ctx, customActor)
        T.equal(ctx.personalityCompassion, "high")
        T.equal(ctx.personalityAggression, "low")
        T.equal(ctx.voiceRegister, "warm")
        T.equal(ctx.verbosity, "chatty")
        T.truthy(Dialogue.KnownWhenKeys.verbosity == true, "Dialogue.KnownWhenKeys includes verbosity")

        -- 5. Bounded 64-entry LRU cache stays <= MAX_CACHE across 200 distinct actors
        Personality.ClearCache()
        for i = 1, 200 do
            Personality.Resolve({ actorId = "lru_actor_" .. tostring(i), role = "survivor" })
        end
        local cachedCount = 0
        for _ in pairs(Personality._cache) do cachedCount = cachedCount + 1 end
        T.truthy(cachedCount <= Personality.MAX_CACHE,
            "LRU cache must stay <= " .. tostring(Personality.MAX_CACHE) .. " (got " .. tostring(cachedCount) .. ")")
    end)

    T.test("personality_1000_lookups_within_performance_budget", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Personality = require("PsychopatzCore/Actors/PsychopatzActorPersonality")
        Personality.ClearCache()
        local sample = { actorId = "perf_npc_1", role = "guard", identity = { identitySeed = "perf_seed" } }
        local t0 = os.clock()
        for i = 1, 1000 do
            local ctx = {}
            Personality.ApplyToDialogueContext(ctx, sample)
        end
        local elapsedMs = (os.clock() - t0) * 1000
        T.truthy(elapsedMs < 200,
            string.format("1,000 Personality lookups + context injections must finish < 200ms (took %.2fms)", elapsedMs))
    end)
end)

T.finish("social_conversation.actor_personality_and_footprint")
