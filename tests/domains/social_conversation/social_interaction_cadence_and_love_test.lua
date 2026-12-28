local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.social_interaction_cadence_and_love", function()
    T.test("social_interaction_registry_bond_despise_and_channel_gates", function()
        T.addPackagePaths()
        local Interactions = require("PsychopatzCore/ConvoEngine/Social/SocialInteractionRegistry")
        Interactions.ResetForTests()

        -- Order-independent Extend queued before Register
        local okExt, statusExt = Interactions.Extend("social.hug", {
            tags = { extendedBeforeRegister = true },
        }, { owner = "TestAddon" })
        T.equal(okExt, true, "Extend before Register succeeds")
        T.equal(statusExt, "queued", "Extend before Register queues deterministically")

        local okReg = Interactions.Register("social.hug", {
            id = "social.hug",
            action = "SOCIAL_HUG",
            category = "hug",
            choreographyEvent = "social_hug",
            requiresPhysicalContact = true,
            despiseCutoff = -20,
            allowedBonds = {
                lover = { minApproval = -19 },
                family = { minApproval = -19 },
                friend = { minApproval = -19 },
                none = { minApproval = 35, distressedMinApproval = 15 },
            },
            forbidBonds = { enmity = true },
        }, { owner = "TestCore" })
        T.equal(okReg, true, "Register social.hug succeeds")
        T.equal(Interactions.Get("social.hug").tags.extendedBeforeRegister, true, "Queued Extend flushed on Register")
        T.equal(Interactions.GetByAction("SOCIAL_HUG").id, "social.hug", "Index lookup by action works")
        T.equal(Interactions.GetByChoreographyEvent("social_hug").id, "social.hug", "Index lookup by choreographyEvent works")

        Interactions.Register("social.kiss", {
            id = "social.kiss",
            action = "SOCIAL_KISS",
            category = "kiss",
            choreographyEvent = "social_kiss",
            requiresPhysicalContact = true,
            despiseCutoff = -20,
            allowedBonds = {
                lover = { minApproval = -19 },
            },
            forbidBonds = { family = true, enmity = true },
            redirectOnForbidBond = { family = "social.kiss_forehead" },
            pickVariant = function(ctx)
                if ctx.inDanger or ctx.outdoors then return "social.kiss_short" end
                return "social.kiss_long"
            end,
        }, { owner = "TestCore" })

        -- Lover / Family / Friend allowed for hug
        T.equal(Interactions.Evaluate("social.hug", { approval = 10, bond = { class = "lover", kind = "spouse" } }).allowed, true, "Spouse can hug")
        T.equal(Interactions.Evaluate("social.hug", { approval = 10, bond = { class = "family", kind = "mother" } }).allowed, true, "Family can hug")
        T.equal(Interactions.Evaluate("social.hug", { approval = 10, bond = { class = "friend" } }).allowed, true, "Friend can hug")

        -- Stranger needs 35 normally, or 15 if distressed
        T.equal(Interactions.Evaluate("social.hug", { approval = 20 }).allowed, false, "Stranger at 20 blocked from hug")
        T.equal(Interactions.Evaluate("social.hug", { approval = 20 }, { distressed = true }).allowed, true, "Distressed stranger at 20 allowed hug")
        T.equal(Interactions.Evaluate("social.hug", { approval = 40 }).allowed, true, "Friendly stranger at 40 allowed hug")

        -- Despise / enmity / estranged hard-blocked even for spouse/family
        local despEval = Interactions.Evaluate("social.hug", { approval = -20, bond = { class = "lover", kind = "spouse" } })
        T.equal(despEval.allowed, false, "Spouse at -20 despised cutoff blocked")
        T.equal(despEval.reason, "despised", "Reason is despised")

        local estEval = Interactions.Evaluate("social.hug", { approval = 50, bond = { class = "family", estranged = true } })
        T.equal(estEval.allowed, false, "Estranged family blocked")
        T.equal(estEval.reason, "estranged", "Reason is estranged")

        -- Radio channel blocks physical contact
        local radioEval = Interactions.Evaluate("social.hug", { approval = 90, bond = { class = "lover" } }, { medium = "radio" })
        T.equal(radioEval.allowed, false, "Radio blocks physical hug")
        T.equal(radioEval.reason, "channel_no_physical_contact", "Radio block reason is explicit")

        -- Family strictly forbidden from romantic kiss with redirect to forehead kiss
        local famKiss = Interactions.Evaluate("social.kiss", { approval = 95, bond = { class = "family", kind = "mother" } })
        T.equal(famKiss.allowed, false, "Family strictly blocked from romantic kiss")
        T.equal(famKiss.reason, "bond_forbidden", "Family kiss reason is bond_forbidden")
        T.equal(famKiss.redirectTo, "social.kiss_forehead", "Family kiss suggests redirect to forehead kiss")

        -- Context-smart variant picker
        T.equal(Interactions.PickVariant("social.kiss", { inDanger = true }), "social.kiss_short", "Danger picks short kiss")
        T.equal(Interactions.PickVariant("social.kiss", { inDanger = false, outdoors = false }), "social.kiss_long", "Safe indoors picks long kiss")

        Interactions.ResetForTests()
    end)

    T.test("social_cadence_4_stage_escalation_and_natural_resets", function()
        T.addPackagePaths()
        local Cadence = require("PsychopatzCore/ConvoEngine/Social/SocialCadence")
        Cadence.Reset()

        local ctx = {
            worldAgeHours = 10.0,
            windowHours = 2.0,
            baseTolerance = 2,
            bondClass = "friend",
            sociability = 50,
            compassion = 50,
        }

        -- Stage 1: genuine (count == 0)
        local s1 = Cadence.Evaluate("player:1", "npc_a", "love", ctx)
        T.equal(s1.stage, "genuine", "First act is genuine")
        T.equal(s1.allowStatGain, true, "Genuine allows stat gain")
        T.equal(s1.allowMemoryWrite, true, "Genuine allows memory write")
        T.equal(s1.allowPhysical, true, "Genuine allows physical contact")
        Cadence.Record("player:1", "npc_a", "love", 10.0, 2.0)

        -- Stage 2: amused (count == 1 <= tol=2)
        ctx.worldAgeHours = 10.05
        local s2 = Cadence.Evaluate("player:1", "npc_a", "love", ctx)
        T.equal(s2.stage, "amused", "Second rapid act is amused")
        T.equal(s2.allowStatGain, false, "Amused blocks stat farming")
        T.equal(s2.allowLongVariant, false, "Amused blocks long variant")
        T.equal(s2.poolID, "social.affection.spam_amused", "Amused maps to spam_amused pool")
        Cadence.Record("player:1", "npc_a", "love", 10.05, 2.0)

        -- Stage 3: weirded_out (count == 2, tol=2 -> <= tol)
        ctx.worldAgeHours = 10.10
        local s3 = Cadence.Evaluate("player:1", "npc_a", "love", ctx)
        T.equal(s3.stage, "weirded_out", "Third rapid act is weirded_out")
        T.equal(s3.allowPhysical, false, "Weirded out declines physical contact")
        T.equal(s3.feeling, "suspicious", "Weirded out shifts feeling to suspicious")
        Cadence.Record("player:1", "npc_a", "love", 10.10, 2.0)

        -- Stage 4: annoyed (count == 3 > tol=2)
        ctx.worldAgeHours = 10.15
        local s4 = Cadence.Evaluate("player:1", "npc_a", "love", ctx)
        T.equal(s4.stage, "annoyed", "Fourth rapid act reaches annoyed for tol=2")
        T.equal(s4.approvalDelta, -2, "Annoyed applies -2 approval penalty")
        T.equal(s4.moraleDelta, -1, "Annoyed applies -1 morale penalty")
        T.equal(s4.allowPhysical, false, "Annoyed blocks physical contact")

        -- High-tolerance spouse curve (tol=3): 0=genuine, 1-2=amused, 3=weirded_out, 4+=annoyed
        local spouseCtx = { worldAgeHours = 20.0, windowHours = 2.0, baseTolerance = 2, bondClass = "lover" }
        T.equal(Cadence.Evaluate("player:1", "npc_spouse", "love", spouseCtx).stage, "genuine", "Spouse 0=genuine")
        Cadence.Record("player:1", "npc_spouse", "love", 20.0, 2.0)
        spouseCtx.worldAgeHours = 20.05
        T.equal(Cadence.Evaluate("player:1", "npc_spouse", "love", spouseCtx).stage, "amused", "Spouse 1=amused")
        Cadence.Record("player:1", "npc_spouse", "love", 20.05, 2.0)
        spouseCtx.worldAgeHours = 20.10
        T.equal(Cadence.Evaluate("player:1", "npc_spouse", "love", spouseCtx).stage, "amused", "Spouse 2=amused")
        Cadence.Record("player:1", "npc_spouse", "love", 20.10, 2.0)
        spouseCtx.worldAgeHours = 20.15
        T.equal(Cadence.Evaluate("player:1", "npc_spouse", "love", spouseCtx).stage, "weirded_out", "Spouse 3=weirded_out")
        Cadence.Record("player:1", "npc_spouse", "love", 20.15, 2.0)
        spouseCtx.worldAgeHours = 20.20
        T.equal(Cadence.Evaluate("player:1", "npc_spouse", "love", spouseCtx).stage, "annoyed", "Spouse 4=annoyed")

        -- Low-tolerance reserved/strained curve (tol=1): 0=genuine, 1=weirded_out, 2+=annoyed
        local resCtx = { worldAgeHours = 20.0, windowHours = 2.0, baseTolerance = 2, sociability = 30 }
        T.equal(Cadence.Evaluate("player:1", "npc_res", "love", resCtx).stage, "genuine", "Reserved 0=genuine")
        Cadence.Record("player:1", "npc_res", "love", 20.0, 2.0)
        resCtx.worldAgeHours = 20.05
        T.equal(Cadence.Evaluate("player:1", "npc_res", "love", resCtx).stage, "weirded_out", "Reserved 1=weirded_out")
        Cadence.Record("player:1", "npc_res", "love", 20.05, 2.0)
        resCtx.worldAgeHours = 20.10
        T.equal(Cadence.Evaluate("player:1", "npc_res", "love", resCtx).stage, "annoyed", "Reserved 2=annoyed")

        -- 3-arg RepeatHistory reunion reset (>= 12h since last visit)
        local RepeatHistory = require("PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory")
        RepeatHistory.Reset()
        RepeatHistory.RecordVisit("player:1", "npc_spouse", 20.0)
        local reunEval = Cadence.Evaluate("player:1", "npc_spouse", "love", {
            worldAgeHours = 33.0, -- 13h gap since visit at 20.0
            windowHours = 24.0,
            checkRepeatHistory = true,
            characterUUID = "player:1",
            npcID = "npc_spouse",
        })
        T.equal(reunEval.stage, "genuine", "RepeatHistory 3-arg 12h+ visit gap resets cadence to genuine")
        T.equal(reunEval.resetReason, "reunion", "Reset reason reports reunion")
        RepeatHistory.Reset()

        -- Natural reset on post-combat survival
        ctx.postCombat = true
        local sReset = Cadence.Evaluate("player:1", "npc_a", "love", ctx)
        T.equal(sReset.stage, "genuine", "Post-combat resets spam cadence to genuine")
        T.equal(sReset.resetReason, "post_combat", "Reset reason reports post_combat")

        -- Strain lowers tolerance; spouse raises tolerance
        local lowTol = Cadence.ComputeTolerance({ baseTolerance = 2, raining = true, sociability = 30 })
        local highTol = Cadence.ComputeTolerance({ baseTolerance = 2, bondClass = "lover", sociability = 75 })
        T.truthy(lowTol < highTol, "Strain + low sociability lowers tolerance relative to spouse (" .. tostring(lowTol) .. " < " .. tostring(highTol) .. ")")

        -- Rolling window decay resets naturally after windowHours
        Cadence.Record("player:1", "npc_a", "love", 10.2, 2.0)
        local afterDecay = Cadence.Evaluate("player:1", "npc_a", "love", { worldAgeHours = 12.5, windowHours = 2.0 })
        T.equal(afterDecay.stage, "genuine", "Rolling window expiry restores genuine stage")

        Cadence.Reset()
    end)

    T.test("express_love_and_miss_you_nlu_feeling_dialogue_tl_and_convo_hooks", function()
        T.addPackagePaths()
        local Semantic = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic")
        local SocialNLU = require("PsychopatzCore/ConvoEngine/NLU/Social/PsychopatzSocialNLU")
        local SocialActRegistry = require("PsychopatzCore/ConvoEngine/Social/SocialActRegistry")
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        local Audit = require("PsychopatzCore/ConvoEngine/DialogueQualityAudit")
        local ConvoHooks = require("PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")

        require("PsychopatzCore/Dialogue/Social/social_acts_love")
        require("PsychopatzCore/Dialogue/Social/social_affection")
        require("PsychopatzCore/Dialogue/Text/TL/social_affection_tl")
        require("PsychopatzCore/Dialogue/Stories/social_core_stories")

        SocialNLU.Register(true)
        T.truthy(SocialActRegistry.IsRegistered("EXPRESS_LOVE"), "EXPRESS_LOVE registered in SocialActRegistry")
        T.truthy(SocialActRegistry.IsRegistered("MISS_YOU"), "MISS_YOU registered in SocialActRegistry")

        local parseLove = Semantic.Parse("I love you")
        T.equal(parseLove and parseLove.speechAct, "EXPRESS_LOVE", "'I love you' parses as EXPRESS_LOVE")

        local parseLoveMom = Semantic.Parse("love you mom")
        T.equal(parseLoveMom and parseLoveMom.speechAct, "EXPRESS_LOVE", "'love you mom' parses as EXPRESS_LOVE")

        local parseMiss = Semantic.Parse("I missed you so much")
        T.equal(parseMiss and parseMiss.speechAct, "MISS_YOU", "'I missed you so much' parses as MISS_YOU")

        -- Negation guard: negated love/miss phrases must NEVER emit EXPRESS_LOVE or MISS_YOU
        for _, negPhrase in ipairs({
            "i don't love you",
            "i dont love you",
            "i never loved you",
            "stop saying i love you",
            "i don't miss you",
        }) do
            local pNeg = Semantic.Parse(negPhrase)
            local act = pNeg and (pNeg.speechAct or pNeg.intent) or ""
            T.truthy(act ~= "EXPRESS_LOVE" and act ~= "MISS_YOU",
                "Negated phrase '" .. negPhrase .. "' must NOT emit EXPRESS_LOVE/MISS_YOU (got " .. tostring(act) .. ")")
        end

        -- Feeling stimulus rules across bonds
        Feeling.Reset()
        local spouseStim = Feeling.RecordStimulus("npc_spouse", "player:1", {
            actID = "EXPRESS_LOVE",
            approval = 85,
            bondClass = "lover",
            bondKind = "spouse",
            worldAgeHours = 5,
        })
        T.equal(spouseStim and spouseStim.feeling, "flirty", "Spouse EXPRESS_LOVE triggers flirty feeling")

        local momStim = Feeling.RecordStimulus("npc_mom", "player:1", {
            actID = "EXPRESS_LOVE",
            approval = 85,
            bondClass = "family",
            bondKind = "mother",
            worldAgeHours = 5,
        })
        T.equal(momStim and momStim.feeling, "happy", "Family EXPRESS_LOVE triggers happy feeling")

        local enemyStim = Feeling.RecordStimulus("npc_enemy", "player:1", {
            actID = "EXPRESS_LOVE",
            approval = -45,
            worldAgeHours = 5,
        })
        T.truthy(enemyStim and (enemyStim.feeling == "annoyed" or enemyStim.feeling == "angry"), "Despised EXPRESS_LOVE triggers aversive feeling")

        -- Pure-data Dialogue pools & cancel buckets & TL overlay parity
        local enLine, enVid = Dialogue.Select("social.act.express_love", { bondClass = "lover", feeling = "flirty", actorID = "npc_spouse" })
        T.truthy(type(enLine) == "string" and enLine ~= "", "EN express_love line resolves")
        T.equal(enVid, "love_spouse_strong", "Spouse flirty selects love_spouse_strong")

        local tlLine = Dialogue.Select("social.act.express_love", { bondClass = "lover", feeling = "flirty", actorID = "npc_spouse", lang = "TL" })
        T.truthy(type(tlLine) == "string" and tlLine ~= "" and tlLine ~= enLine, "TL overlay resolves distinct Tagalog reply")

        for _, reason in ipairs({ "voluntary_cancel", "weapon_drawn", "danger_combat", "cramped_blocked", "distracted_busy" }) do
            local cLine, cVid = Dialogue.Select("social.affection.cancelled", { cancelReason = reason, actorID = "npc_cancel_" .. reason })
            T.truthy(type(cLine) == "string" and cLine ~= "", "Cancel bucket " .. reason .. " resolves line")
            T.truthy(cVid ~= "aff_cancel_default", "Cancel bucket " .. reason .. " uses specific variant (" .. tostring(cVid) .. ")")
        end

        -- DialogueQualityAudit passes with 0 hard errors on all new pools + core.social.affection_moment
        local function countHardErrors(issues)
            local n = 0
            for _, iss in ipairs(issues or {}) do
                if iss.severity == "error" then n = n + 1 end
            end
            return n
        end

        local storyScore = Audit.ScoreStory("core.social.affection_moment")
        T.equal(countHardErrors(storyScore.issues), 0, "core.social.affection_moment has 0 hard errors")
        T.truthy(storyScore.score >= 85, "core.social.affection_moment scores >= 85 (got " .. tostring(storyScore.score) .. ")")

        for _, pid in ipairs({
            "social.act.express_love",
            "social.act.miss_you",
            "social.affection.hug.accept",
            "social.affection.kiss.accept",
            "social.affection.kiss_forehead.accept",
            "social.affection.refuse",
            "social.affection.afterglow",
            "social.affection.cancelled",
            "social.affection.hug.offer",
            "social.affection.kiss.offer",
            "social.affection.witness",
            "social.affection.spam_amused",
            "social.affection.spam_weirded",
            "social.affection.spam_annoyed",
        }) do
            local ps = Audit.ScorePool(pid)
            T.equal(countHardErrors(ps.issues), 0, "Pool " .. pid .. " has 0 hard audit errors")
        end

        -- PsychopatzConvoHooks affection memory callbacks
        local actorWithMem = {
            actorId = "npc_spouse",
            social = {
                memoryBank = {
                    { eventType = "affection_comfort", targetKey = "player:1", timeLabel = "earlier" },
                },
            },
        }
        local hooks = ConvoHooks.Select(actorWithMem, { playerKey = "player:1" }, { playerKey = "player:1" })
        T.truthy(#hooks >= 1 and hooks[1].memoryKind == "affection_comfort", "ConvoHooks surfaces affection_comfort memory callback")
    end)
end)

T.finish()
