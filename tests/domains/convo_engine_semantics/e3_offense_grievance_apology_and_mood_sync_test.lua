-- E3 Verification: Offense Tiers, Personality-Gated 1993 Profanity,
-- Grievance Interruption Gate, Positive Gist Callback, Fallback Tail-Stripper,
-- Earned Apology Recovery, Repair Chips, In-Person Escalation, and PAD -> PerformancePipeline Sync.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function slotVal(slots, k)
    local v = type(slots) == "table" and slots[k] or nil
    if type(v) == "table" then return v.value end
    return v
end

local function makeActor(id, name, role, axes)
    local rel = { approval = 0, respect = 0, familiarity = 25, hostilityCount = 0, targetKey = "player:patz" }
    return {
        id = id,
        actorID = id,
        name = name,
        role = role,
        personality = axes,
        social = { relationships = { ["player:patz"] = rel }, memoryBank = {} },
    }, rel
end

T.suite("convo_engine_semantics.e3_offense_grievance_apology_and_mood_sync", function()
    T.test("vile_harassment_classification_and_safety_invariant", function()
        T.addPackagePaths()
        local Parser = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser")
        require("PsychopatzCore/Definitions/Lexicons/LoadBuiltins")
        require("PsychopatzCore/ConvoEngine/NLU/Social/ProfanityPragmatics")
        local SocialApology = require("PsychopatzCore/Actors/PsychopatzSocialApology")

        local r1 = Parser.ParseCandidates("are you a pedophile?", { maxCandidates = 3 })
        local ir1 = r1.selected and r1.selected.ir
        T.truthy(ir1 ~= nil, "vile harassment parses to IR")
        T.equal(slotVal(ir1.slots, "insultKind"), "vile_harassment", "pedophile classified as vile_harassment")
        T.equal(slotVal(ir1.slots, "insultSeverity"), "severe", "vile_harassment severity is severe")
        T.equal(slotVal(ir1.slots, "insultMirrorable"), false, "vile_harassment is never mirrorable")
        T.equal(slotVal(ir1.slots, "insultTerm"), nil, "vile_harassment never echoes raw term")

        local r2 = Parser.ParseCandidates("you have sex with the dead", { maxCandidates = 3 })
        local ir2 = r2.selected and r2.selected.ir
        T.equal(slotVal(ir2.slots, "insultKind"), "vile_harassment", "sex with the dead classified as vile_harassment")
        T.equal(slotVal(ir2.slots, "insultSeverity"), "severe", "sex with the dead severity is severe")
        T.truthy(SocialApology.GetOffense("vile_harassment") ~= nil, "vile_harassment registered in SocialApology")
    end)

    T.test("angelita_progression_grievance_gate_repair_chips_and_earned_apology", function()
        T.addPackagePaths()
        local Parser = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser")
        require("PsychopatzCore/Definitions/Lexicons/LoadBuiltins")
        require("PsychopatzCore/ConvoEngine/NLU/Social/ProfanityPragmatics")
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        require("PsychopatzCore/Dialogue/Social/social_acts")
        require("PsychopatzCore/Dialogue/Social/social_profanity")
        require("PsychopatzCore/Dialogue/Social/social_grievance")
        local TurnPipeline = require("PsychopatzCore/ConvoEngine/TurnPipeline")
        local SessionMemory = require("PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local Personality = require("PsychopatzCore/Actors/PsychopatzActorPersonality")
        local TopicRegistry = require("PsychopatzCore/ConvoEngine/TopicRegistry")

        Feeling.ClearActor("npc_angelita_e3")
        SessionMemory.ClearActorGist("npc_angelita_e3", "player:patz")

        local angelita, rel = makeActor("npc_angelita_e3", "Angelita", "guard", {
            compassion = 82, sociability = 65, forgiveness = 55,
            bravery = 70, materialism = 40, aggression = 30, loyalty = 80,
        })

        local ir1 = Parser.ParseCandidates("are you a pedophile?", { maxCandidates = 3 }).selected.ir
        local ctx1 = {
            actor = angelita, actorID = angelita.id, targetKey = "player:patz",
            speakerActor = angelita, listenerActor = { name = "Patz", firstName = "Patz", isFemale = false },
            channel = "in_person", hostilityCount = 0, identityKnown = true,
        }
        Personality.ApplyToDialogueContext(ctx1, angelita)
        TurnPipeline.HydrateTokens(ctx1, nil)
        local line1 = Dialogue.Select("social.act.vile_harassment", ctx1, ctx1.tokens, "ang:s1")
        T.truthy(type(line1) == "string" and line1 ~= "", "Strike 1 line selected")
        T.equal(string.find(string.lower(line1), "fuck", 1, true), nil, "Warm guard stays restrained on Strike 1")

        local res1 = TurnPipeline.ApplyInteractiveSocialTurn({
            actor = angelita, actorID = angelita.id, targetKey = "player:patz",
            socialState = angelita.social, relationship = rel, ir = ir1,
            channelMedium = "in_person", worldAgeHours = 48,
        })
        T.truthy(rel.approval < 0, "Strike 1 lowers approval")
        T.truthy(res1.pad.v <= -35, "Strike 1 drops valence sharply")
        T.equal(res1.gist.unresolvedOffense, "vile_harassment", "Strike 1 sets vile_harassment gist")

        local ir2 = Parser.ParseCandidates("you have sex with the dead", { maxCandidates = 3 }).selected.ir
        local res2 = TurnPipeline.ApplyInteractiveSocialTurn({
            actor = angelita, actorID = angelita.id, targetKey = "player:patz",
            socialState = angelita.social, relationship = rel, ir = ir2,
            channelMedium = "in_person", worldAgeHours = 48.05,
        })
        T.equal(res2.hostileCutoff, true, "Strike 2 triggers hostileCutoff")
        T.equal(res2.escalationAction, "walk_away", "Low-aggression high-bravery guard escalates with walk_away")
        local ctx2 = {
            actor = angelita, actorID = angelita.id, targetKey = "player:patz",
            speakerActor = angelita, listenerActor = { name = "Patz", firstName = "Patz" },
            channel = "in_person", hostilityCount = rel.hostilityCount,
            feeling = res2.feeling.feeling, feelingFamily = res2.feeling.feelingFamily,
            feelingIntensity = res2.feeling.feelingIntensity, padV = res2.pad.v,
            fed_up = true, gist = res2.gist, identityKnown = true,
        }
        Personality.ApplyToDialogueContext(ctx2, angelita)
        TurnPipeline.HydrateTokens(ctx2, nil)
        local line2 = Dialogue.Select("social.act.vile_harassment", ctx2, ctx2.tokens, "ang:s2")
        T.truthy(string.find(string.lower(line2), "fuck", 1, true) ~= nil
            or string.find(string.lower(line2), "shit", 1, true) ~= nil
            or string.find(string.lower(line2), "damn", 1, true) ~= nil,
            "Warm guard snaps with realistic 1993 profanity when pushed to Strike 2")

        local postCheck = TurnPipeline.PostDecision(
            "are you ok?",
            { intent = "QUESTION", subject = "WELLBEING", rawText = "are you ok?" },
            { branch = "WELLBEING_CHECK" }, nil, ctx2, "I'm okay. How about you?"
        )
        T.truthy(postCheck.grievanceGate ~= nil and postCheck.grievanceGate.intercepted == true,
            "Grievance Interruption Gate intercepts casual 'are you ok?'")
        T.equal(string.find(string.lower(postCheck.reply), "how about you", 1, true), nil,
            "Intercepted reply never contains cheerful 'How about you?'")
        T.truthy(string.find(string.lower(postCheck.reply), "sick", 1, true) ~= nil
            or string.find(string.lower(postCheck.reply), "garbage", 1, true) ~= nil,
            "Intercepted reply references gist.offense_ref")

        local repairChips = TopicRegistry.BuildGrievanceRepairChoices(ctx2)
        T.truthy(#repairChips >= 2, "Repair chips generated for active grievance")
        T.equal(TopicRegistry.IsCheerfulChitchatRow({ id = "question.whats_up", label = "What's up?" }), true,
            "Cheerful What's up? chip flagged for suppression")
        T.equal(TopicRegistry.IsCheerfulChitchatRow({ id = "i_hear_you", label = "I hear you." }), true,
            "Cheerful I hear you. chip flagged for suppression")

        local apBare = TurnPipeline.ApplyInteractiveSocialTurn({
            actor = angelita, actorID = angelita.id, targetKey = "player:patz",
            socialState = angelita.social, relationship = rel,
            ir = { intent = "APOLOGIZE", speechAct = "APOLOGIZE" },
            rawText = "sorry", worldAgeHours = 48.1,
        })
        T.equal(apBare.apologyEvaluation.outcome, "generic_mismatch", "Bare sorry rejected on severe grievance")
        T.equal(apBare.gist.unresolvedOffense, "vile_harassment", "Bare sorry does NOT clear severe grievance")
        ctx2.socialTurnResult = apBare
        local postBare = TurnPipeline.PostDecision("sorry", { intent = "APOLOGIZE", speechAct = "APOLOGIZE" },
            { branch = "SOCIAL_APOLOGIZE" }, nil, ctx2, "Alright, forget about it.")
        T.truthy(string.find(string.lower(postBare.reply), "cut it", 1, true) ~= nil
            or string.find(string.lower(postBare.reply), "think again", 1, true) ~= nil,
            "Bare sorry reply uses apology_mismatch rejection line")

        local vBefore = apBare.pad.v
        local tensionBefore = apBare.gist.tension
        local apSpec = TurnPipeline.ApplyInteractiveSocialTurn({
            actor = angelita, actorID = angelita.id, targetKey = "player:patz",
            socialState = angelita.social, relationship = rel,
            ir = { intent = "APOLOGIZE", speechAct = "APOLOGIZE" },
            rawText = "Look, what I said was sick and crossed the line - I'm sorry.",
            worldAgeHours = 48.2,
        })
        T.truthy(apSpec.pad.v > vBefore, "Specific apology recovers PAD valence gradually")
        T.truthy(apSpec.gist.tension < tensionBefore, "Specific apology lowers grievance tension")

        local giftRes = TurnPipeline.ApplyInteractiveSocialTurn({
            actor = angelita, actorID = angelita.id, targetKey = "player:patz",
            socialState = angelita.social, relationship = rel,
            ir = { intent = "OFFER", action = "GIFT" }, isPeaceOffering = true,
            worldAgeHours = 48.3,
        })
        T.truthy(giftRes.pad.v > apSpec.pad.v, "Peace-offering gift continues gradual PAD recovery")
    end)

    T.test("escalation_channel_gating_tail_stripper_positive_gist_and_mood_sync", function()
        T.addPackagePaths()
        local Parser = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser")
        require("PsychopatzCore/Definitions/Lexicons/LoadBuiltins")
        require("PsychopatzCore/ConvoEngine/NLU/Social/ProfanityPragmatics")
        local TurnPipeline = require("PsychopatzCore/ConvoEngine/TurnPipeline")
        local MicroPlanner = require("PsychopatzCore/ConvoEngine/MicroPlanner")
        local SessionMemory = require("PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local MoodSync = require("PsychopatzCore/Performance/PsychopatzPerformancePipeline_MoodSync")

        Feeling.ClearActor("npc_bandit_e3")
        Feeling.ClearActor("npc_timid_e3")
        Feeling.ClearActor("npc_pos_e3")
        SessionMemory.ClearActorGist("npc_bandit_e3", "player:patz")
        SessionMemory.ClearActorGist("npc_timid_e3", "player:patz")
        SessionMemory.ClearActorGist("npc_pos_e3", "player:patz")

        local bandit, relB = makeActor("npc_bandit_e3", "Vince", "bandit", {
            compassion = 15, sociability = 30, forgiveness = 15,
            bravery = 75, materialism = 80, aggression = 88, loyalty = 30,
        })
        local timid, relT = makeActor("npc_timid_e3", "Clara", "civilian", {
            compassion = 75, sociability = 40, forgiveness = 60,
            bravery = 20, materialism = 35, aggression = 20, loyalty = 65,
        })
        local irVile = Parser.ParseCandidates("are you a pedophile?", { maxCandidates = 3 }).selected.ir

        TurnPipeline.ApplyInteractiveSocialTurn({ actor = bandit, actorID = bandit.id, targetKey = "player:patz", relationship = relB, ir = irVile, channelMedium = "in_person", worldAgeHours = 10 })
        local b2 = TurnPipeline.ApplyInteractiveSocialTurn({ actor = bandit, actorID = bandit.id, targetKey = "player:patz", relationship = relB, ir = irVile, channelMedium = "in_person", worldAgeHours = 10.1 })
        T.equal(b2.escalationAction, "weapon_warning", "Aggressive brave bandit gets weapon_warning in person")

        local bRadio = TurnPipeline.ApplyInteractiveSocialTurn({ actor = bandit, actorID = bandit.id, targetKey = "player:patz", relationship = relB, ir = irVile, channelMedium = "radio", worldAgeHours = 10.2 })
        T.equal(bRadio.escalationAction, nil, "Radio cutoff NEVER emits physical weapon_warning")
        T.equal(bRadio.escalationExit, "radio_cutoff", "Radio cutoff uses radio_cutoff exit")

        TurnPipeline.ApplyInteractiveSocialTurn({ actor = timid, actorID = timid.id, targetKey = "player:patz", relationship = relT, ir = irVile, channelMedium = "in_person", worldAgeHours = 10 })
        local t2 = TurnPipeline.ApplyInteractiveSocialTurn({ actor = timid, actorID = timid.id, targetKey = "player:patz", relationship = relT, ir = irVile, channelMedium = "in_person", worldAgeHours = 10.1 })
        T.equal(t2.escalationAction, "step_back", "Low-bravery civilian gets step_back in person")

        local stripped, didStrip = MicroPlanner.StripWarmTails("I'm okay. How about you?", { padV = -30, feelingFamily = "aversive" })
        T.equal(didStrip, true, "Tail stripper removes warm reciprocation when V <= -15")
        T.equal(stripped, "I'm okay.", "Tail stripper preserves clean core punctuation")

        local kept, didKeepStrip = MicroPlanner.StripWarmTails("I'm okay. How about you?", { padV = 20, feelingFamily = "positive" })
        T.equal(didKeepStrip, false, "Tail stripper leaves warm lines untouched when positive")
        T.equal(kept, "I'm okay. How about you?", "Positive line preserved verbatim")

        local ally, relA = makeActor("npc_pos_e3", "Elena", "medic", {
            compassion = 80, sociability = 70, forgiveness = 70,
            bravery = 60, materialism = 30, aggression = 20, loyalty = 85,
        })
        local medRes = TurnPipeline.ApplyInteractiveSocialTurn({
            actor = ally, actorID = ally.id, targetKey = "player:patz",
            socialState = ally.social, relationship = relA, actID = "MEDICAL_AID", worldAgeHours = 20,
        })
        local posCtx = {
            actor = ally, actorID = ally.id, targetKey = "player:patz",
            speakerActor = ally, listenerActor = { name = "Patz", firstName = "Patz" },
            padV = medRes.pad.v, feelingFamily = "positive", gist = medRes.gist, identityKnown = true,
        }
        TurnPipeline.HydrateTokens(posCtx, nil)
        local posOut = MicroPlanner.ApplyPositiveGistCallback("I'm okay.", { intent = "QUESTION", subject = "WELLBEING" }, posCtx, posCtx.tokens, "are you ok?")
        T.truthy(posOut ~= nil and posOut.applied == true, "Positive gist callback triggers on wellbeing check")
        T.truthy(string.find(string.lower(posOut.reply), "patching me up", 1, true) ~= nil,
            "Positive gist callback references gist.good_deed_ref")

        local calls = {}
        local mockView = { portraitPart = { portrait = { setRestingMood = function(_s, fam) calls[#calls + 1] = fam end } } }
        local s1 = MoodSync.SyncRestingMood(mockView, "npc_angelita_e3", { feeling = "disgust", feelingFamily = "aversive" })
        local s2 = MoodSync.SyncRestingMood(mockView, "npc_timid_e3", { feeling = "afraid" })
        local s3 = MoodSync.SyncRestingMood(mockView, "npc_pos_e3", { feeling = "grateful" })
        T.equal(s1.restingState, "idle_aversive", "Aversive maps to idle_aversive")
        T.equal(s2.restingState, "idle_vulnerable", "Afraid resolves to idle_vulnerable")
        T.equal(s3.restingState, "idle_positive", "Grateful resolves to idle_positive")
        T.equal(#calls, 3, "Portrait setRestingMood invoked live on every emotional shift")
    end)
end)

T.finish("convo_engine_semantics.e3_offense_grievance_apology_and_mood_sync")
