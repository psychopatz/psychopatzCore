local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.dialogue_quality_audit", function()
    T.test("core_stories_pools_hygiene_and_8_persona_distinctness", function()
        T.addPackagePaths()
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        local Stories = require("PsychopatzCore/ConvoEngine/DialogueStories")
        local Audit = require("PsychopatzCore/ConvoEngine/DialogueQualityAudit")

        -- Load all PsychopatzCore dialogue packs and shared stories
        for _, m in ipairs({
            "PsychopatzCore/Dialogue/Social/actor_intro",
            "PsychopatzCore/Dialogue/Social/env_hooks",
            "PsychopatzCore/Dialogue/Social/exchanges",
            "PsychopatzCore/Dialogue/Social/faction_intro",
            "PsychopatzCore/Dialogue/Social/farewell",
            "PsychopatzCore/Dialogue/Social/interjections",
            "PsychopatzCore/Dialogue/Social/knowledge",
            "PsychopatzCore/Dialogue/Social/memory_gossip",
            "PsychopatzCore/Dialogue/Social/opening",
            "PsychopatzCore/Dialogue/Social/social_acts",
            "PsychopatzCore/Dialogue/Social/social_events",
            "PsychopatzCore/Dialogue/Stories/social_core_stories",
        }) do
            require(m)
        end

        local report = Audit.Run({
            owner = "PsychopatzCore",
            probePools = { "actor.opening.lead", "actor.farewell.npc", "actor.farewell.player" },
        })

        -- 1) Zero hard errors (non-ASCII, raw key leaks, legacy tokens, <3 choices, missing say/aiBias)
        T.equal(report.storyErrors, 0, "Core stories have 0 hard quality errors")
        T.equal(report.poolErrors, 0, "Core pools have 0 hard hygiene/token errors")
        T.truthy(report.storyCount >= 3, "Core registers >= 3 shared stories")
        T.truthy(report.avgStoryScore >= 90, "Core stories average score >= 90 (got " .. tostring(report.avgStoryScore) .. ")")

        -- 2) 8-persona distinctness probe catches shadowed predicates
        local openProbe = report.probes["actor.opening.lead"]
        T.truthy(openProbe ~= nil, "opening probe ran")
        T.truthy(openProbe.uniqueVariants >= 7,
            "actor.opening.lead must produce >= 7 unique variants across 8 personas (got " .. tostring(openProbe.uniqueVariants) .. ")")

        local fwNpcProbe = report.probes["actor.farewell.npc"]
        T.truthy(fwNpcProbe ~= nil and fwNpcProbe.uniqueVariants >= 5,
            "actor.farewell.npc must produce >= 5 unique variants across 8 personas (got " .. tostring(fwNpcProbe and fwNpcProbe.uniqueVariants) .. ")")

        -- 3) Auditor deterministically flags synthetic low-quality story & pool regressions
        Dialogue.Define({
            owner = "TestBadMod",
            pools = {
                ["test.bad.flat_pool"] = {
                    { id = "bad_flat_1", tier = "fallback", lines = { "Tell them to leave the group for 50 caps {addressee.sub}" } },
                },
            },
        })
        local badPool = Audit.ScorePool("test.bad.flat_pool")
        T.truthy(badPool.score < 50, "low-quality flat pool scores < 50 (got " .. tostring(badPool.score) .. ")")
        local sawLegacyTok, sawMetaUI, sawSlang = false, false, false
        for _, iss in ipairs(badPool.issues) do
            if iss.kind == "legacy_token" then sawLegacyTok = true end
            if iss.kind == "meta_ui_phrasing" then sawMetaUI = true end
            if iss.kind == "forbidden_slang" then sawSlang = true end
        end
        T.equal(sawLegacyTok, true, "auditor detects legacy {addressee.sub} token")
        T.equal(sawMetaUI, true, "auditor detects meta-UI phrasing leak")
        T.equal(sawSlang, true, "auditor detects non-1993 slang ('caps')")

        Stories.Define({
            id = "test.bad.thin_story",
            owner = "TestBadMod",
            maxDepth = 1,
            opening = { { id = "bad_st_o", tier = "fallback", lines = { "Hello." } } },
            choices = {
                { id = "only_one", label = "Okay", replies = { { id = "bad_st_r", tier = "fallback", lines = { "Bye." }, done = true } } },
            },
        })
        local badStory = Audit.ScoreStory("test.bad.thin_story")
        T.truthy(badStory.score <= 30, "1-choice thin story without say/aiBias/effects scores <= 30 (got " .. tostring(badStory.score) .. ")")
    end)

    T.test("feeling_predicates_fallback_ladder_typo_rejection_and_coverage_matrix", function()
        T.addPackagePaths()
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        local Audit = require("PsychopatzCore/ConvoEngine/DialogueQualityAudit")

        Dialogue.Define({
            owner = "TestFeelingMod",
            pools = {
                ["test.feeling.ladder"] = {
                    { id = "fl_fallback", tier = "fallback", lines = { "Steady as it goes." } },
                    { id = "fl_stance", when = { stance = "negative" }, lines = { "Not in the mood." } },
                    { id = "fl_family_av", when = { feelingFamily = "aversive" }, lines = { "Back off a step." } },
                    { id = "fl_family_pos", when = { feelingFamily = "positive" }, lines = { "Good seeing you." } },
                    { id = "fl_exact_angry", when = { feeling = "angry" }, lines = { "Watch your mouth." } },
                    { id = "fl_exact_angry_rough", when = { feeling = "angry", voiceRegister = "rough" }, lines = { "Say that again and see what happens." } },
                    { id = "fl_not_angry", when = { feelingFamily = "aversive", notFeeling = "angry", feelingIntensity = "strong" }, lines = { "Keep your distance, alright?" } },
                },
                ["test.feeling.bad_typo"] = {
                    { id = "fl_typo_1", when = { feeling = "mad_typo" }, lines = { "You hit Tier 2 and gained 50 XP." } },
                },
            },
        })

        -- 1) Fallback ladder: feeling+voiceRegister > feeling > feelingFamily > stance > fallback
        local _, vid1 = Dialogue.Select("test.feeling.ladder", { feeling = "angry", feelingFamily = "aversive", voiceRegister = "rough", stance = "negative" })
        T.equal(vid1, "fl_exact_angry_rough", "feeling + voiceRegister outranks plain feeling")

        local _, vid2 = Dialogue.Select("test.feeling.ladder", { feeling = "angry", feelingFamily = "aversive", voiceRegister = "warm", stance = "negative" })
        T.equal(vid2, "fl_exact_angry", "exact feeling outranks feelingFamily")

        local _, vid3 = Dialogue.Select("test.feeling.ladder", { feeling = "disgust", feelingFamily = "aversive", voiceRegister = "warm", stance = "negative" })
        T.equal(vid3, "fl_family_av", "feelingFamily outranks legacy stance")

        local _, vid4 = Dialogue.Select("test.feeling.ladder", { feeling = "disgust", feelingFamily = "aversive", feelingIntensity = "strong", voiceRegister = "warm", stance = "negative" })
        T.equal(vid4, "fl_not_angry", "notFeeling + feelingIntensity matches non-angry aversive strong feeling")

        local _, vid5 = Dialogue.Select("test.feeling.ladder", { feeling = "sad", feelingFamily = "vulnerable", stance = "negative" })
        T.equal(vid5, "fl_stance", "falls back cleanly to stance when feeling/family unmatched")

        local _, vid6 = Dialogue.Select("test.feeling.ladder", { feeling = "calm", feelingFamily = "baseline", stance = "neutral" })
        T.equal(vid6, "fl_fallback", "falls back cleanly to tier=fallback")

        -- 2) Feeling predicates count toward stance contrast (hasPos/hasNeg) and zero unknown_when_key errors
        local goodScore = Audit.ScorePool("test.feeling.ladder")
        T.equal(goodScore.hasFeeling, true, "ScorePool marks feeling-aware pool")
        T.equal(goodScore.hasPos, true, "feelingFamily=positive counts as hasPos")
        T.equal(goodScore.hasNeg, true, "feelingFamily=aversive counts as hasNeg")
        local sawUnknown = false
        for _, iss in ipairs(goodScore.issues) do
            if iss.kind == "unknown_when_key" then sawUnknown = true end
        end
        T.equal(sawUnknown, false, "canonical feeling keys do not trigger unknown_when_key")

        -- 3) Auditor flags invalid feeling typos and Tier/XP immersion leaks
        local badScore = Audit.ScorePool("test.feeling.bad_typo")
        local sawTypo, sawMetaTier = false, false
        for _, iss in ipairs(badScore.issues) do
            if iss.kind == "invalid_feeling_value" then sawTypo = true end
            if iss.kind == "forbidden_slang" then sawMetaTier = true end
        end
        T.equal(sawTypo, true, "auditor catches invalid feeling typo ('mad_typo')")
        T.equal(sawMetaTier, true, "auditor catches 'Tier 2'/'XP' immersion leak")

        -- 4) 12-feeling probe & coverage backlog work end-to-end
        local probe = Audit.ProbePoolFeelings("test.feeling.ladder")
        T.equal(probe.exactHits, 1, "exactly 1 exact feeling hit (angry)")
        T.equal(probe.familyHits, 7, "7 family hits (4 positive + 3 non-angry aversive)")
        T.equal(probe.fallbackHits, 4, "4 fallback hits (3 vulnerable + 1 calm)")

        local cov = Audit.AuditFeelingCoverage({ owner = "TestFeelingMod" })
        T.equal(cov.poolCount, 2, "AuditFeelingCoverage counts filtered owner pools")
        T.equal(cov.feelingAwarePools, 1, "AuditFeelingCoverage counts feeling-aware pools")
    end)
end)

T.finish("social_conversation.dialogue_quality_audit")
