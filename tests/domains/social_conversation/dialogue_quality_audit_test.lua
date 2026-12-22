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
end)

T.finish("social_conversation.dialogue_quality_audit")
