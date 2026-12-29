-- Non-mocked tests for EpistemicReference.HydrateTurnTokens (universal pronouns,
-- ~35% natural {listener.vocative} cadence, gist tokens) and ActorPersonality
-- cadence (verbosity, profanityStyle, warmth) wired into SurfaceLexicon.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("convo_engine_semantics.epistemic_vocative_and_cadence", function()
    T.test("hydrate_turn_tokens_pronouns_vocative_cadence_and_gist_refs", function()
        T.addPackagePaths()
        local EpiRef = require("PsychopatzCore/ConvoEngine/EpistemicReference")
        local SessionMemory = require("PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        SessionMemory.ResetAll()

        SessionMemory.UpdateGist("npc_guard_1", "player:patz", {
            offense = "vile_harassment",
            severity = "severe",
            goodTurnTag = "healed_me",
            worldAgeHours = 50,
        })

        local speaker = { id = "npc_guard_1", name = "Angelita Miller", gender = "female", role = "guard" }
        local listener = { id = "player:patz", name = "Patz Reyes", gender = "male" }
        local target = { id = "npc_dennis", name = "Dennis Cole", gender = "male" }

        -- Sample 100 normal turns: known name should appear ~35% of turns (allow 20%..50%)
        local nameHitsNormal = 0
        local lastTokens = nil
        for turn = 1, 100 do
            local ctx = {
                actorID = "npc_guard_1",
                targetKey = "player:patz",
                speakerActor = speaker,
                listenerActor = listener,
                targetActor = target,
                role = "guard",
                familiarity = 25,
                identityKnown = true,
                turnCount = turn,
                feeling = "calm",
                feelingFamily = "baseline",
                feelingIntensity = "mild",
            }
            local toks, voc, usedName = EpiRef.HydrateTurnTokens(ctx, {})
            lastTokens = toks
            T.truthy(voc ~= "Survivor", "vocative never falls back to robotic Survivor")
            if usedName then
                T.equal(voc, "Patz", "name turns emit listener first name")
                nameHitsNormal = nameHitsNormal + 1
            end
        end
        T.truthy(nameHitsNormal >= 20 and nameHitsNormal <= 50,
            "normal vocative cadence stays near ~35% (got " .. tostring(nameHitsNormal) .. "/100)")

        -- Emotional emphasis turns boost name cadence toward ~70%
        local nameHitsEmph = 0
        for turn = 1, 100 do
            local ctx = {
                actorID = "npc_guard_1",
                targetKey = "player:patz",
                speakerActor = speaker,
                listenerActor = listener,
                familiarity = 25,
                identityKnown = true,
                turnCount = turn,
                feeling = "disgust",
                feelingFamily = "aversive",
                feelingIntensity = "strong",
                padV = -65,
            }
            local _, _, usedName = EpiRef.HydrateTurnTokens(ctx, {})
            if usedName then nameHitsEmph = nameHitsEmph + 1 end
        end
        T.truthy(nameHitsEmph > nameHitsNormal and nameHitsEmph >= 55,
            "high-emphasis emotional turns boost name vocative cadence (got " .. tostring(nameHitsEmph) .. "/100)")

        -- Verify universal pronouns, gist refs, and role label hydrated with 0 leftovers
        T.equal(lastTokens["speaker.he_she"], "she", "speaker female pronoun")
        T.equal(lastTokens["listener.he_she"], "he", "listener male pronoun")
        T.equal(lastTokens["target.him_her"], "him", "target male object pronoun")
        T.equal(lastTokens["target.name"], "Dennis", "target first name hydrated")
        T.equal(lastTokens["npc.role_label"], "guard", "npc role label hydrated")
        T.truthy(type(lastTokens["gist.offense_ref"]) == "string" and #lastTokens["gist.offense_ref"] > 5, "gist.offense_ref hydrated")
        T.truthy(type(lastTokens["gist.good_deed_ref"]) == "string" and #lastTokens["gist.good_deed_ref"] > 5, "gist.good_deed_ref hydrated")

        Dialogue.Define({
            owner = "TestEpiRefE2",
            pools = {
                ["test.epiref.e2"] = {
                    {
                        id = "e2_all_tokens",
                        tier = "fallback",
                        lines = { "{listener.vocative|cap}, {target.he_she} said {gist.offense_ref} after {gist.good_deed_ref}." },
                    },
                },
            },
        })
        local rendered = Dialogue.Select("test.epiref.e2", { actorID = "npc_guard_1" }, lastTokens, "e2_sel")
        T.truthy(type(rendered) == "string" and #rendered > 10, "Dialogue.Select rendered hydrated line")
        T.equal(string.find(rendered, "{", 1, true), nil, "zero unexpanded tokens after Select: " .. tostring(rendered))

        -- Epistemic guard: explicitly unknown listener never leaks name
        local unkCtx = {
            actorID = "npc_guard_1", speakerActor = speaker, listenerActor = listener,
            knowsListenerName = false, isFirstMeet = true, turnCount = 1, vocativeEmphasis = true,
        }
        local _, unkVoc, unkUsed = EpiRef.HydrateTurnTokens(unkCtx, {})
        T.equal(unkUsed, false, "unknown listener never leaks player name")
        T.truthy(unkVoc ~= "Patz" and unkVoc ~= "Survivor", "unknown listener uses register vocative")
    end)

    T.test("personality_cadence_drives_distinct_surface_lexicon_output_for_same_role", function()
        T.addPackagePaths()
        local Personality = require("PsychopatzCore/Actors/PsychopatzActorPersonality")
        local SurfaceLexicon = require("PsychopatzCore/ConvoEngine/SurfaceLexicon")
        require("PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")
        Personality.ClearCache()
        SurfaceLexicon.ResetHistory()

        local warmGuard = {
            id = "guard_warm", role = "guard",
            personality = { compassion = 82, sociability = 72, aggression = 25, bravery = 65, forgiveness = 75 },
        }
        local roughGuard = {
            id = "guard_rough", role = "guard",
            personality = { compassion = 20, sociability = 28, aggression = 82, bravery = 70, forgiveness = 20 },
        }

        local pWarm = Personality.Resolve(warmGuard)
        local pRough = Personality.Resolve(roughGuard)
        T.equal(pWarm.warmth, "warm", "compassionate guard derives warmth=warm")
        T.equal(pWarm.profanityStyle, "clean", "compassionate low-aggression guard derives profanityStyle=clean")
        T.equal(pRough.warmth, "cold", "aggressive guard derives warmth=cold")
        T.equal(pRough.profanityStyle, "rough", "aggressive guard derives profanityStyle=rough")
        T.equal(warmGuard.warmth, nil, "0 bytes mutated onto actor record")

        local ctxWarm = Personality.ApplyToDialogueContext({ npcID = "guard_warm", role = "guard", feelingFamily = "aversive" }, warmGuard)
        local ctxRough = Personality.ApplyToDialogueContext({ npcID = "guard_rough", role = "guard", feelingFamily = "aversive" }, roughGuard)

        local lineWarm = SurfaceLexicon.Expand("{lex.opening.greet}", ctxWarm, nil, { salt = "same_seed" })
        local lineRough = SurfaceLexicon.Expand("{lex.opening.greet}", ctxRough, nil, { salt = "same_seed" })
        T.truthy(lineWarm ~= lineRough, "same role with distinct cadence yields distinct SurfaceLexicon lines: "
            .. tostring(lineWarm) .. " vs " .. tostring(lineRough))
    end)
end)

T.finish("convo_engine_semantics.epistemic_vocative_and_cadence")
