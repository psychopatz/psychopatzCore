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

    T.test("profanity_en_pack_loads_and_audits_cleanly", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local LexReg = require("PsychopatzCore/ConvoEngine/Social/LexiconRegistry")
        require("PsychopatzCore/Definitions/Lexicons/ProfanityLexicon_EN")
        local aud = LexReg.Audit("profanity")
        T.truthy(aud.ok, "compiled ProfanityLexicon_EN must pass Audit()")
        T.truthy(aud.counts.entries >= 300, "expected >= 300 entries")
        T.truthy(aud.counts.hate_speech >= 50, "expected hate_speech entries from dsojevic")
        -- Scunthorpe survival words must NOT match
        T.equal(LexReg.LookupToken("profanity", "grass", "EN", "cut the grass"), nil)
        T.equal(LexReg.LookupToken("profanity", "glass", "EN", "broken glass"), nil)
        T.equal(LexReg.LookupToken("profanity", "pass", "EN", "pass me the bandage"), nil)
        T.equal(LexReg.LookupToken("profanity", "damage", "EN", "structural damage"), nil)
        T.equal(LexReg.LookupToken("profanity", "helmet", "EN", "military helmet"), nil)
        -- Obfuscations match canonical
        local a1 = LexReg.LookupToken("profanity", "@sshole", "EN")
        T.truthy(a1 ~= nil)
        T.equal(a1.canonical, "asshole")
        local a2 = LexReg.LookupToken("profanity", "f*ck", "EN")
        T.truthy(a2 ~= nil)
        T.equal(a2.canonical, "fuck")
        local a3 = LexReg.LookupToken("profanity", "id10t", "EN")
        T.truthy(a3 ~= nil)
        T.equal(a3.canonical, "idiot")
    end)

    T.test("pragmatic_7_context_router_and_slur_invariant", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local LexReg = require("PsychopatzCore/ConvoEngine/Social/LexiconRegistry")
        local Pragmatics = require("PsychopatzCore/ConvoEngine/NLU/Social/ProfanityPragmatics")
        local function route(text, existingIntent)
            local res = { candidates = {}, diagnostics = {} }
            if existingIntent then
                res.selected = {
                    patternID = "test.existing",
                    confidence = 0.90,
                    ir = {
                        schemaVersion = 1,
                        intent = existingIntent,
                        speechAct = existingIntent,
                        socialContext = {},
                        slots = {},
                    },
                }
            end
            Pragmatics.AnnotateResult(text, res)
            return res.selected and res.selected.ir or nil
        end

        -- 1. Directed insult captures canonical slot + closed primitives
        local irIns = route("you are an idiot")
        T.truthy(irIns ~= nil)
        T.equal(irIns.speechAct, "INSULT")
        T.equal(irIns.slots.insultTerm.value, "idiot")
        T.equal(irIns.slots.insultForm.value, "noun")
        T.equal(irIns.slots.insultKind.value, "intelligence")
        T.equal(irIns.slots.insultSeverity.value, "mild")
        T.equal(irIns.slots.insultMirrorable.value, true)

        -- 2. Phrase insult
        local irPhrase = route("you piece of shit")
        T.equal(irPhrase.speechAct, "INSULT")
        T.equal(irPhrase.slots.insultTerm.value, "piece of shit")
        T.equal(irPhrase.slots.insultForm.value, "phrase")
        T.equal(irPhrase.slots.insultSeverity.value, "severe")

        -- 3. Hostile dismissal
        local irHost = route("fuck off")
        T.equal(irHost.speechAct, "HOSTILE_REMARK")

        -- 4. Bare venting (0 penalty)
        local irVent = route("what the fuck")
        T.equal(irVent.speechAct, "SWEAR_VENT")
        T.equal(irVent.socialContext.directed, false)
        local irVent2 = route("fuck")
        T.equal(irVent2.speechAct, "SWEAR_VENT")

        -- 5. World complaint (0 penalty + target slot)
        local irComp = route("fuck this rain")
        T.equal(irComp.speechAct, "COMPLAIN")
        T.equal(irComp.socialContext.worldDirected, true)
        T.equal(irComp.slots.complaintTarget.value, "rain")

        -- 6. Self-reflection (0 penalty)
        local irSelf = route("i'm an idiot")
        T.equal(irSelf.speechAct, "SELF_REFLECTION")
        T.equal(irSelf.socialContext.selfDirected, true)

        -- 7. Positive / negated profanity & profane-intensifier command
        local irNeg = route("you're not an idiot")
        T.equal(irNeg.speechAct, "COMPLIMENT")
        local irThank = route("thank fuck")
        T.equal(irThank.speechAct, "THANK")
        local irAwes = route("you're fucking awesome")
        T.equal(irAwes.speechAct, "COMPLIMENT")
        local irAgree = route("hell yeah")
        T.equal(irAgree.speechAct, "AGREE")

        -- Profane intensifier stripper
        local stripped, changed = Pragmatics.StripProfaneIntensifiers("follow me goddamn it")
        T.truthy(changed)
        T.equal(stripped, "follow me")

        -- Hard slur safety invariant: hate_speech never populates insultTerm
        LexReg.RegisterPack("profanity", "EN", {
            {
                canonical = "synthslurtest",
                aliases = { "synthslurtest" },
                form = "noun",
                kind = "hate_speech",
                severity = "severe",
                mirrorable = false,
            },
        }, { owner = "test" })
        local irHate = route("you synthslurtest")
        T.equal(irHate.speechAct, "HATE_SPEECH")
        T.equal(irHate.slots.insultMirrorable.value, false)
        T.equal(irHate.slots.insultTerm, nil, "hate_speech must NEVER populate slots.insultTerm")
    end)

    T.test("social_act_registry_and_feeling_profanity_contracts", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local SocialActRegistry = require("PsychopatzCore/ConvoEngine/Social/SocialActRegistry")
        local swear = SocialActRegistry.Get("SWEAR_VENT")
        T.truthy(swear ~= nil)
        T.equal(swear.approvalDelta, 0)
        T.equal(swear.respectDelta, 0)
        T.equal(swear.directed, false)

        local hate = SocialActRegistry.Get("HATE_SPEECH")
        T.truthy(hate ~= nil)
        T.equal(hate.approvalDelta, -14)
        T.equal(hate.escalationThreshold, 1)

        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local actor1 = { actorId = "lex_test_hate" }
        Feeling.RecordStimulus(actor1, "player", { actID = "HATE_SPEECH", worldAgeHours = 10 })
        local r1 = Feeling.Resolve(actor1, { actorID = "lex_test_hate", targetKey = "player", worldAgeHours = 10 })
        T.equal(r1.feeling, "disgust")
        T.equal(r1.feelingIntensity, "strong")

        local actor2 = { actorId = "lex_test_vent" }
        Feeling.RecordStimulus(actor2, "player", { actID = "SWEAR_VENT", worldAgeHours = 10 })
        local r2 = Feeling.Resolve(actor2, { actorID = "lex_test_vent", targetKey = "player", worldAgeHours = 10 })
        T.equal(r2.feeling, "calm")

        local actor3 = { actorId = "lex_test_sev" }
        Feeling.RecordStimulus(actor3, "player", { actID = "INSULT", insultSeverity = "severe", worldAgeHours = 10 })
        local r3 = Feeling.Resolve(actor3, { actorID = "lex_test_sev", targetKey = "player", worldAgeHours = 10 })
        T.equal(r3.feeling, "angry")
        T.equal(r3.feelingIntensity, "strong")
    end)

    T.test("dialogue_quality_audit_profanity_matrix_clean", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        require("PsychopatzCore/Dialogue/Social/social_acts")
        require("PsychopatzCore/Dialogue/Social/social_profanity")
        local Audit = require("PsychopatzCore/ConvoEngine/DialogueQualityAudit")
        local res = Audit.ProbeProfanityMatrix()
        T.truthy(res.ok, "ProbeProfanityMatrix must have 0 grammar/slot/slur-echo findings")
        T.equal(res.checked, 32)
        T.equal(#res.findings, 0)
    end)

    T.test("nlp_foundations_srl_factuality_contrast_sarcasm_fuzzy_and_lemma", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local LexReg = require("PsychopatzCore/ConvoEngine/Social/LexiconRegistry")
        require("PsychopatzCore/Definitions/Lexicons/ProfanityLexicon_EN")
        local Pragmatics = require("PsychopatzCore/ConvoEngine/NLU/Social/ProfanityPragmatics")
        local function route(text)
            local res = { candidates = {}, diagnostics = {} }
            Pragmatics.AnnotateResult(text, res)
            return res.selected and res.selected.ir or nil
        end

        -- 1. Clause-head SRL: main clause SELF survives "for trusting you" adjunct
        local rSelfAdj = route("i'm an idiot for trusting you")
        T.truthy(rSelfAdj ~= nil)
        T.equal(rSelfAdj.speechAct, "SELF_REFLECTION")
        T.equal(rSelfAdj.socialContext.target, "SELF")

        -- 2. Main clause with LISTENER_KIN object ("your mom") is HOSTILE_REMARK
        local rMom = route("im here to fuck your mom")
        T.truthy(rMom ~= nil)
        T.equal(rMom.speechAct, "HOSTILE_REMARK")
        T.equal(rMom.socialContext.target, "LISTENER_KIN")

        -- 3. 3rd-person remark is NOT directed at the listener
        local r3p = route("he's an idiot")
        T.truthy(r3p ~= nil)
        T.equal(r3p.speechAct, "INFORM")
        T.equal(r3p.socialContext.directed, false)
        T.equal(r3p.socialContext.target, "THIRD_PARTY")

        -- 4. Factuality: REPORTED, HYPOTHETICAL, and PROTEST
        local rRep = route("he called you an idiot")
        T.equal(rRep.speechAct, "INFORM")
        T.equal(rRep.socialContext.factuality, "REPORTED")
        T.equal(rRep.socialContext.directed, false)

        local rHyp = route("if i called you a coward")
        T.equal(rHyp.speechAct, "INFORM")
        T.equal(rHyp.socialContext.factuality, "HYPOTHETICAL")
        T.equal(rHyp.socialContext.directed, false)

        local rPro = route("don't call me an idiot")
        T.equal(rPro.speechAct, "COMPLAIN")
        T.equal(rPro.socialContext.factuality, "PROTEST")

        -- 5. Sarcasm cue -> MOCK
        local rSarc = route("thanks for nothing")
        T.equal(rSarc.speechAct, "MOCK")
        T.equal(rSarc.socialContext.sarcasm, true)

        -- 6. Guarded fuzzy typo recovery + survival-word protection
        local fUgly = LexReg.LookupFuzzy("profanity", "uggly", "EN")
        T.truthy(fUgly ~= nil)
        T.equal(fUgly.canonical, "ugly")
        local fIdiot = LexReg.LookupFuzzy("profanity", "idoit", "EN")
        T.truthy(fIdiot ~= nil)
        T.equal(fIdiot.canonical, "idiot")
        T.equal(LexReg.LookupFuzzy("profanity", "grass", "EN"), nil)
        T.equal(LexReg.LookupFuzzy("profanity", "glass", "EN"), nil)
        T.equal(LexReg.LookupFuzzy("profanity", "pass", "EN"), nil)
        T.equal(LexReg.LookupFuzzy("profanity", "damage", "EN"), nil)
        T.equal(LexReg.LookupFuzzy("profanity", "helmet", "EN"), nil)

        -- 7. Lightweight lemmatizer
        T.equal(LexReg.Lemmatize("idiots"), "idiot")
        T.equal(LexReg.Lemmatize("mocking"), "mock")
        T.equal(LexReg.Lemmatize("insulted"), "insult")
    end)

    T.test("self_registering_second_domain_annotator_and_coref_cache_key", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local LexReg = require("PsychopatzCore/ConvoEngine/Social/LexiconRegistry")
        local DialogueMod = require("PsychopatzCore/ConvoEngine/Dialogue")
        local Parser = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser")

        -- 1. Register a synthetic 2nd domain with custom schema & forbidMirrorKinds
        LexReg.ResetDomainForTests("synth_radio")
        local okDom = LexReg.RegisterDomain("synth_radio", {
            owner = "SynthMod",
            whenKeys = { "synthRadioCode" },
            forms = { "noun", "phrase" },
            kinds = { "callout", "restricted" },
            severities = { "mild", "severe" },
            forbidMirrorKinds = { "restricted" },
        })
        T.truthy(okDom, "synthetic 2nd domain registers cleanly")
        T.truthy(DialogueMod.KnownWhenKeys.synthRadioCode, "whenKeys auto-registered on Dialogue")

        LexReg.RegisterPack("synth_radio", "EN", {
            { canonical = "bandit", aliases = { "bandits", "raiders" }, form = "noun", kind = "callout", severity = "mild", mirrorable = true },
            { canonical = "secretcode", form = "noun", kind = "restricted", severity = "severe", mirrorable = true },
        })
        local eBandit = LexReg.LookupToken("synth_radio", "raiders", "EN")
        T.truthy(eBandit ~= nil)
        T.equal(eBandit.canonical, "bandit")
        T.equal(eBandit.exceptions, nil, "omitted exceptions defaults to nil (no empty table)")
        local eSecret = LexReg.LookupToken("synth_radio", "secretcode", "EN")
        T.truthy(eSecret ~= nil)
        T.equal(eSecret.mirrorable, false, "forbidMirrorKinds enforces mirrorable=false")
        local aud = LexReg.Audit("synth_radio")
        T.equal(aud.ok, false, "Audit flags forbidMirrorKinds violation")
        LexReg.ResetDomainForTests("synth_radio")

        -- 2. Custom pragmatic annotator self-registers & executes in priority order
        local seenOrder = {}
        Parser.RegisterPragmaticAnnotator("test.low", function(_text, res)
            seenOrder[#seenOrder + 1] = "low"
            return res
        end, { priority = 10 })
        Parser.RegisterPragmaticAnnotator("test.high", function(_text, res)
            seenOrder[#seenOrder + 1] = "high"
            return res
        end, { priority = 95 })
        Parser.ResetCache()
        Parser.ParseCandidates("hello there", { bypassCache = true })
        T.truthy(#seenOrder >= 2)
        T.equal(seenOrder[1], "high", "higher priority annotator runs first")
        T.equal(seenOrder[#seenOrder], "low", "lower priority annotator runs last")
        Parser.UnregisterPragmaticAnnotator("test.low")
        Parser.UnregisterPragmaticAnnotator("test.high")

        -- 3. Coreference-safe ParseCacheKey: normal utterances share key, 3p pronouns split by lastActorName
        local kPlain1 = Parser.Internal.ParseCacheKey("hello there", { workingMemory = { lastActorName = "Dennis" } }, 8)
        local kPlain2 = Parser.Internal.ParseCacheKey("hello there", { workingMemory = { lastActorName = "Sarah" } }, 8)
        T.equal(kPlain1, kPlain2, "plain utterance shares O(1) cache key")
        local kPron1 = Parser.Internal.ParseCacheKey("he is an idiot", { workingMemory = { lastActorName = "Dennis" } }, 8)
        local kPron2 = Parser.Internal.ParseCacheKey("he is an idiot", { workingMemory = { lastActorName = "Sarah" } }, 8)
        T.truthy(kPron1 ~= kPron2, "3rd-person pronoun includes lastActorName in cache key")
    end)
end)

T.finish("lexicon_framework_and_profanity")
