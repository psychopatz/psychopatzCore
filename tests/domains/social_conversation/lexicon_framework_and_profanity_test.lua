-- Unit tests for generic LexiconRegistry framework and safety invariants.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.lexicon_framework_and_profanity", function()
    T.addPackagePaths({
        { "PsychopatzCore", "common" },
        { "PsychopatzCore", "shared" },
    })

    local LexiconRegistry = require("PsychopatzCore/ConvoEngine/Social/LexiconRegistry")
    local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")

    T.test("registers_known_dialogue_when_keys", function()
        T.truthy(Dialogue.KnownWhenKeys.insultForm, "insultForm registered")
        T.truthy(Dialogue.KnownWhenKeys.insultKind, "insultKind registered")
        T.truthy(Dialogue.KnownWhenKeys.insultSeverity, "insultSeverity registered")
        T.truthy(Dialogue.KnownWhenKeys.insultMirrorable, "insultMirrorable registered")
    end)

    T.test("o1_lookup_longest_match_and_exception_guards", function()
        LexiconRegistry.ResetDomainForTests("profanity_unit")
        local ok, count = LexiconRegistry.RegisterPack("profanity_unit", "EN", {
            {
                canonical = "idiot",
                aliases = { "idiot", "idiots", "id10t" },
                form = "noun",
                kind = "intelligence",
                severity = "mild",
                mirrorable = true,
                exceptions = {},
            },
            {
                canonical = "piece of shit",
                aliases = { "piece of shit" },
                form = "phrase",
                kind = "vulgar",
                severity = "severe",
                mirrorable = true,
                exceptions = {},
            },
            {
                canonical = "damn",
                aliases = { "damn" },
                form = "expletive",
                kind = "vulgar",
                severity = "mild",
                mirrorable = false,
                exceptions = { "damage", "dam" },
            },
        })
        T.truthy(ok, "pack registered")
        T.equal(count, 3)

        local e1 = LexiconRegistry.LookupToken("profanity_unit", "ID10T!", "EN")
        T.truthy(e1 ~= nil, "folded/punctuated lookup")
        T.equal(e1.canonical, "idiot")

        local mPhrase = LexiconRegistry.MatchTokens(
            "profanity_unit",
            { "you", "piece", "of", "shit", "idiot" },
            "EN",
            "you piece of shit idiot"
        )
        T.truthy(mPhrase ~= nil, "phrase match found")
        T.equal(mPhrase.entry.canonical, "piece of shit")
        T.equal(mPhrase.startIdx, 2)
        T.equal(mPhrase.endIdx, 4)

        local ex = LexiconRegistry.LookupToken("profanity_unit", "damn", "EN", "structural damage")
        T.equal(ex, nil, "exception guard suppresses match")

        local aud = LexiconRegistry.Audit("profanity_unit")
        T.truthy(aud.ok, "clean domain passes audit")
        T.equal(aud.counts.entries, 3)
        LexiconRegistry.ResetDomainForTests("profanity_unit")
    end)

    T.test("audit_rejects_hate_speech_mirrorable_and_alias_collision", function()
        LexiconRegistry.ResetDomainForTests("profanity_bad")
        LexiconRegistry.RegisterPack("profanity_bad", "EN", {
            {
                canonical = "bad_slur_test",
                aliases = { "bad_slur_test", "shared_alias" },
                form = "noun",
                kind = "hate_speech",
                severity = "severe",
                mirrorable = true,
            },
            {
                canonical = "other_term",
                aliases = { "other_term", "shared_alias" },
                form = "noun",
                kind = "vulgar",
                severity = "mild",
                mirrorable = false,
            },
        })
        local slur = LexiconRegistry.LookupToken("profanity_bad", "bad_slur_test", "EN")
        T.truthy(slur ~= nil)
        T.equal(slur.mirrorable, false, "hate_speech must NEVER be mirrorable at runtime")

        local aud = LexiconRegistry.Audit("profanity_bad")
        T.equal(aud.ok, false, "Audit must fail on hate_speech mirrorable=true and alias collision")
        T.truthy(#aud.errors >= 2, "expected at least 2 audit errors")
        LexiconRegistry.ResetDomainForTests("profanity_bad")
    end)
end)

T.finish("lexicon_framework_and_profanity")
