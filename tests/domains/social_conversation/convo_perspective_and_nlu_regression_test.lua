local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.convo_perspective_and_nlu_regression", function()
    T.test("known_when_keys_and_audit_reject_unknown_keys", function()
        T.addPackagePaths()
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        local Audit = require("PsychopatzCore/ConvoEngine/DialogueQualityAudit")

        T.truthy(Dialogue.KnownWhenKeys["nearbyLive"] == true, "nearbyLive registered in KnownWhenKeys")
        T.truthy(Dialogue.KnownWhenKeys["askCount"] == true, "askCount registered in KnownWhenKeys")

        local added = Dialogue.RegisterKnownWhenKeys({ "customTestWhenKey" })
        T.truthy(Dialogue.KnownWhenKeys["customTestWhenKey"] == true, "RegisterKnownWhenKeys registers array keys")
        T.truthy(added >= 0, "RegisterKnownWhenKeys returns non-negative count")

        Dialogue.Define({
            owner = "TestWhenMod",
            pools = {
                ["test.when.unknown_key_check"] = {
                    { id = "wk_bad", when = { bogusNonExistentKey = true }, lines = { "This variant has a typo in when." } },
                    { id = "wk_def", tier = "fallback", lines = { "Fallback line." } },
                },
            },
        })
        local scored = Audit.ScorePool("test.when.unknown_key_check")
        local sawUnknown = false
        for _, iss in ipairs(scored.issues or {}) do
            if iss.kind == "unknown_when_key" and iss.detail == "bogusNonExistentKey" and iss.severity == "error" then
                sawUnknown = true
            end
        end
        T.truthy(sawUnknown, "ScorePool must flag unknown_when_key as severity=error")
    end)

    T.test("audit_enforces_1st_person_labels_and_tag_whitelist", function()
        T.addPackagePaths()
        local Stories = require("PsychopatzCore/ConvoEngine/DialogueStories")
        local Audit = require("PsychopatzCore/ConvoEngine/DialogueQualityAudit")

        Stories.Define({
            id = "test.story.perspective_gate",
            owner = "TestPerspectiveMod",
            opening = {
                { id = "op1", when = { stance = "positive" }, lines = { "Good to see you." } },
                { id = "op2", tier = "fallback", lines = { "Who goes there?" } },
            },
            choices = {
                {
                    id = "c_bad_3p",
                    label = "Ask about their supplies",
                    say = { "Got anything to spare?", "What are you carrying?" },
                    aiBias = { social = 1 },
                    replies = { { id = "r1", lines = { "Not much left." }, effects = { approval = 1 }, done = true } },
                },
                {
                    id = "c_bad_tag",
                    label = "[Sarcasm] Oh sure, sounds great.",
                    say = { "Oh sure, sounds great.", "Yeah, real convincing." },
                    aiBias = { blunt = 1 },
                    replies = { { id = "r2", lines = { "Watch the tone." }, effects = { approval = -1 }, done = true } },
                },
                {
                    id = "c_good_tag",
                    label = "[Bluff] I'm with the county sheriff.",
                    say = { "I'm with the county sheriff.", "County patrol - step aside." },
                    aiBias = { bold = 1 },
                    replies = { { id = "r3", lines = { "Didn't know any were left." }, effects = { respect = 1 }, done = true } },
                },
                {
                    id = "c_util",
                    kind = "ui_utility",
                    label = "Ask about something else",
                    say = { "Never mind.", "Let's drop it." },
                    aiBias = { neutral = 1 },
                    replies = { { id = "r4", lines = { "Suit yourself." }, effects = { approval = 0 }, done = true } },
                },
            },
        })

        local row = Audit.ScoreStory("test.story.perspective_gate")
        local saw3p, sawBadTag, sawGoodFlagged, sawUtilFlagged = false, false, false, false
        for _, iss in ipairs(row.issues or {}) do
            if iss.kind == "third_person_choice_label" and string.find(iss.location, "c_bad_3p", 1, true) then
                saw3p = true
            end
            if iss.kind == "disallowed_choice_tag" and string.find(iss.location, "c_bad_tag", 1, true) then
                sawBadTag = true
            end
            if string.find(iss.location or "", "c_good_tag", 1, true) and iss.severity == "error" then
                sawGoodFlagged = true
            end
            if string.find(iss.location or "", "c_util", 1, true) and iss.kind == "third_person_choice_label" then
                sawUtilFlagged = true
            end
        end
        T.truthy(saw3p, "Audit must flag 3rd-person narrator choice label")
        T.truthy(sawBadTag, "Audit must flag non-whitelisted [Tag]")
        T.falsy(sawGoodFlagged, "Audit must allow whitelisted [Bluff] + 1st-person speech")
        T.falsy(sawUtilFlagged, "Audit must skip ui_utility controls")
    end)

    T.test("nlu_phonetic_dash_normalization_and_ir_topic_preservation", function()
        T.addPackagePaths()
        local EnglishNLP = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticEnglishNLP")
        local Normalizer = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer")
        local IR = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR")

        T.truthy(EnglishNLP.PhoneticKey("shoot") ~= EnglishNLP.PhoneticKey("stay"),
            "PhoneticKey('shoot') must not collide with PhoneticKey('stay')")

        local normDash = Normalizer.Normalize("Easy - I'm sorry, backing off.")
        for _, tok in ipairs(normDash.tokens or {}) do
            T.truthy(tok ~= "-", "Standalone ASCII pause dash must not remain a token")
        end
        local normHyphen = Normalizer.NormalizeText("fuck-you")
        T.equal(normHyphen, "fuck-you", "Hyphenated compounds must be preserved")

        local ir = IR.New({
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "dt.stock_query",
            rawText = "got any meds?",
            normalizedText = "got any meds",
        })
        T.equal(ir.topic, "dt.stock_query", "IR.New must preserve spec.topic for TopicRegistry dispatch")
    end)

    T.test("story_runner_prioritizes_1st_person_say_and_marks_backout_utility", function()
        T.addPackagePaths()
        local Stories = require("PsychopatzCore/ConvoEngine/DialogueStories")
        require("PsychopatzCore/Dialogue/Stories/social_core_stories")

        local mockSession = {
            npcID = "npc_1",
            queue = {},
            _choices = nil,
            setChoices = function(self, list) self._choices = list end,
            append = function() end,
        }
        local okOpen = Stories.OpenInSession(mockSession, "core.social.bond_checkin", {
            actorID = "npc_1",
            stance = "neutral",
        }, { allowBackout = true })
        T.truthy(okOpen, "OpenInSession succeeds")
        local choices = mockSession._choices
        T.truthy(type(choices) == "table" and #choices >= 4, "OpenInSession sets story choices + backout")
        local foundBackout = false
        for _, ch in ipairs(choices) do
            if ch.id == "story_backout" then
                foundBackout = true
                T.equal(ch.kind, "ui_utility", "story_backout must be kind=ui_utility")
                T.equal(ch.log, false, "story_backout must set log=false")
            else
                local lbl = tostring(ch.text or ch.label or "")
                T.truthy(lbl ~= "", "spoken story choice has non-empty text")
                T.falsy(string.match(string.lower(lbl), "^ask about "), "spoken choice must not be 3rd-person")
            end
        end
        T.truthy(foundBackout, "story_backout utility choice present")
    end)

    T.test("actor_factory_generates_unique_rich_gendered_names_without_6x6_duplicates", function()
        T.addPackagePaths()
        local Factory = require("PsychopatzCore/Actors/PsychopatzActorFactory")
        local used = {}
        local seen = {}
        local females, males = 0, 0
        for i = 1, 100 do
            local actor = Factory.Generate({
                actorId = "n_uniq_" .. tostring(i),
                identitySeed = "9912345:n_uniq_" .. tostring(i),
                usedNames = used,
            })
            T.truthy(type(actor) == "table" and type(actor.identity) == "table", "actor generated")
            local dn = tostring(actor.identity.displayName or "")
            T.truthy(dn ~= "", "non-empty displayName")
            T.falsy(seen[dn], "duplicate name generated: " .. dn)
            seen[dn] = true
            if actor.identity.gender == "female" then
                females = females + 1
                T.equal(actor.identity.survivor.female, true, "female flag mirrors gender")
            else
                males = males + 1
                T.equal(actor.identity.survivor.female, false, "male flag mirrors gender")
            end
        end
        T.truthy(females >= 30 and males >= 30,
            string.format("expected balanced gender distribution, got female=%d male=%d", females, males))
    end)
end)

T.finish("social_conversation.convo_perspective_and_nlu_regression")
