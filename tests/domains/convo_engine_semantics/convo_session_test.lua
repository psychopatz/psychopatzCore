-- Unit tests for PsychopatzCore.ConvoEngine.ConvoSession, ConvoSessionMemory, and ConvoSessionNLP.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function registerSampleStory(DialogueStories)
    local pools = {}
    local Catalog = {
        Register = function(id, def) pools[id] = def; return true end,
        Select = function(id, ctx)
            local p = pools[id]
            if not p or type(p.variants) ~= "table" then return nil end
            for _, v in ipairs(p.variants) do
                if type(v.when) ~= "table" or (ctx and v.when.topic == ctx.topic) then
                    return v
                end
            end
            return p.variants[#p.variants]
        end,
    }
    PsychopatzCore.ConvoEngine.ResponseCatalog = Catalog
    Catalog.Register("test.chopper.group.open", {
        variants = {
            { id = "chopper", when = { topic = "chopper" }, fallback = "Hear that chopper over {scene.location}? It's going to drag every walker right to us." },
            { id = "default", fallback = "Keep your head down at {scene.location} - trouble's coming." },
        },
    })
    Catalog.Register("test.chopper.group.take_cover.reply", {
        variants = { { id = "default", fallback = "Smart call, {listener.name}. Everyone off the street." } },
    })
    Catalog.Register("test.chopper.group.watch_doors.reply", {
        variants = { { id = "default", fallback = "Got your six, {listener.name}. We'll hold here." } },
    })
    Catalog.Register("test.chopper.group.dismiss.reply", {
        variants = { { id = "default", fallback = "Your funeral, {listener.name} - stay sharp then." } },
    })
    local ok, err = DialogueStories.Define({
        id = "test.chopper.group",
        version = 1,
        initial = "start",
        triggers = { { intent = "INFORM", subject = "HELICOPTER" } },
        nodes = {
            start = {
                id = "start",
                responsePool = "test.chopper.group.open",
                branchOffers = {
                    {
                        id = "test.chopper.group.take_cover",
                        labelKey = "test.chopper.group.take_cover.label",
                        labelFallback = "Take cover and stay quiet",
                        utteranceKey = "test.chopper.group.take_cover.say",
                        utteranceFallback = "Get inside and stay low until those rotors pass.",
                        frame = { intent = "AGREE", subject = "HELICOPTER" },
                        utility = "caution",
                        aiBias = { caution = 1, compassion = 1 },
                        tone = "warm",
                    },
                    {
                        id = "test.chopper.group.dismiss",
                        labelKey = "test.chopper.group.dismiss.label",
                        labelFallback = "Brush it off - keep moving",
                        utteranceKey = "test.chopper.group.dismiss.say",
                        utteranceFallback = "Forget hiding. Let's keep moving before they box us in.",
                        frame = { intent = "DISAGREE", subject = "HELICOPTER" },
                        utility = "assertive",
                        aiBias = { aggression = 1, bravery = 1 },
                        tone = "guarded",
                    },
                },
                accepts = {
                    { intent = "AGREE", subject = "HELICOPTER" },
                    { intent = "DISAGREE", subject = "HELICOPTER" },
                },
                choiceTargets = {
                    ["test.chopper.group.take_cover"] = "after_cover",
                    ["test.chopper.group.dismiss"] = "done_dismiss",
                },
                onMatch = "after_cover",
            },
            after_cover = {
                id = "after_cover",
                responsePool = "test.chopper.group.take_cover.reply",
                branchOffers = {
                    {
                        id = "test.chopper.group.watch_doors",
                        labelKey = "test.chopper.group.watch_doors.label",
                        labelFallback = "Watch the doors",
                        utteranceKey = "test.chopper.group.watch_doors.say",
                        utteranceFallback = "I'll hold the front entrance in case stragglers push in.",
                        frame = { intent = "SUGGEST", subject = "GUARD" },
                        utility = "loyalty",
                        aiBias = { bravery = 1, loyalty = 1 },
                        tone = "neutral",
                    },
                },
                accepts = {
                    { intent = "SUGGEST", subject = "GUARD" },
                },
                choiceTargets = {
                    ["test.chopper.group.watch_doors"] = "done_cover",
                },
                onMatch = "done_cover",
            },
            done_cover = { id = "done_cover", terminal = true, responsePool = "test.chopper.group.watch_doors.reply" },
            done_dismiss = { id = "done_dismiss", terminal = true, responsePool = "test.chopper.group.dismiss.reply" },
        },
    })
    T.truthy(ok, "sample story registers in DialogueStories: " .. tostring(err))
end

T.suite("convo_session", function()
    T.test("multi_actor_circle_recency_and_episodic_memory", function()
        T.addPackagePaths()
        local DialogueStories = require("PsychopatzCore/ConvoEngine/DialogueStories")
        local ConvoSession = require("PsychopatzCore/ConvoEngine/ConvoSession")
        local SessionMemory = require("PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        SessionMemory.ResetAll()
        registerSampleStory(DialogueStories)

        local session, err = ConvoSession.Open({
            storyID = "test.chopper.group",
            mode = "ambient_circle",
            topic = "chopper",
            subject = "HELICOPTER",
            location = "ZipperStore",
            nowHours = 42.5,
            participants = {
                { id = "npc_a", name = "Alice", disposition = { caution = 0.7, sociability = 0.7 } },
                { id = "npc_b", name = "Bob", disposition = { compassion = 0.95, caution = 0.9, aggression = 0.1 } },
                { id = "npc_c", name = "Carl", disposition = { bravery = 0.95, loyalty = 0.95, aggression = 0.2 } },
            },
        })
        T.truthy(session, "session opens: " .. tostring(err))

        local openTurn = session:OpenTurn()
        T.truthy(openTurn and string.find(openTurn.text, "ZipperStore", 1, true), "opening expands scene.location")
        T.equal(openTurn.speakerID, "npc_a", "initiator speaks first")

        local step1 = session:SelectNextAutonomousTurn("s1")
        T.truthy(step1 and step1.mode == "emit", "second actor replies autonomously")
        T.truthy(step1.actorID ~= "npc_a", "previous speaker does not talk to self")
        T.truthy(step1.replyText ~= nil and step1.replyText ~= "", "asymmetric reply resolves")

        if session.status == "active" then
            local step2 = session:SelectNextAutonomousTurn("s2")
            T.truthy(step2 and step2.mode == "emit", "third actor chimes in on follow-up branch")
            T.truthy(step2.actorID ~= step1.responderID, "non-last-speaker chimes in")
        end

        session:Close("test_done")
        local discussed, ep = SessionMemory.HasRecentlyDiscussed("npc_b", "chopper", 43.0, 6)
        T.equal(discussed, true, "Tier 2 episodic memory records discussed topic")
        T.equal(ep.location, "ZipperStore", "Tier 2 episodic memory preserves location")
    end)

    T.test("player_chime_in_anaphora_casual_polarity_pivot_and_resume", function()
        T.addPackagePaths()
        local DialogueStories = require("PsychopatzCore/ConvoEngine/DialogueStories")
        local ConvoSession = require("PsychopatzCore/ConvoEngine/ConvoSession")
        registerSampleStory(DialogueStories)

        local pivotedKind = nil
        local session = ConvoSession.Open({
            storyID = "test.chopper.group",
            mode = "encounter",
            topic = "chopper",
            subject = "HELICOPTER",
            location = "Church",
            waitForActorID = "player_1",
            participants = {
                { id = "npc_a", name = "Alice" },
                { id = "player_1", name = "Psycho", isPlayer = true },
            },
            hooks = {
                onPivot = function(_, _, _, kind) pivotedKind = kind end,
            },
        })
        session:OpenTurn()

        -- 1. Unintelligible free text -> in-character contextual clarification (NOT "What do you mean?")
        local clarify = session:SubmitChoice("player_1", { intent = "UNKNOWN" }, { rawText = "blargh xyz" })
        T.equal(clarify.mode, "clarify", "unintelligible text triggers contextual clarification")
        T.truthy(not string.find(clarify.text, "What do you mean", 1, true), "never generic 'What do you mean?'")

        -- 2. Benign off-topic pivot ("Are you hurt?") -> 1-deep suspend + resume
        local pivot = session:SubmitChoice("player_1", {
            intent = "QUESTION",
            subject = "INJURY",
            references = { reference = "THERE" },
        }, { rawText = "Are you hurt over there?" })
        T.equal(pivot.mode, "pivot", "benign off-topic IR triggers pivot")
        T.equal(pivot.pivotKind, "suspend", "benign pivot suspends story on 1-deep stack")
        T.equal(pivot.ir.resolvedLocation, "Church", "anaphora 'there' resolves from working memory")

        local resumed = session:ResumeSuspended()
        T.equal(resumed.mode, "resumed", "suspended story resumes cleanly")
        T.truthy(string.find(resumed.bridgeText, "chopper", 1, true), "bridge line references suspended topic")

        -- 3. Casual polarity ("yeah, good idea") matches positive branch
        local agreed = session:SubmitChoice("player_1", {}, { rawText = "yeah, good idea" })
        T.equal(agreed.mode, "emit", "casual 'yeah' matches AGREE branch")
        T.equal(agreed.matchKind, "polarity_positive", "matched via polarity")

        -- 4. Severe hostility pivot ("INSULT") abandons cleanly and closes session
        if session.status == "active" then
            local hostile = session:SubmitChoice("player_1", { intent = "INSULT" }, { rawText = "shut up idiot" })
            T.equal(hostile.mode, "pivot", "insult triggers pivot")
            T.equal(hostile.pivotKind, "abandon", "hostile pivot abandons suspended story")
            T.equal(session.status, "closed", "session closes on hostile abandon")
            T.equal(pivotedKind, "abandon", "onPivot hook fired with abandon")
        end
    end)

    T.test("encounter_mode_offer_filter_and_domain_hook", function()
        T.addPackagePaths()
        local DialogueStories = require("PsychopatzCore/ConvoEngine/DialogueStories")
        local ConvoSession = require("PsychopatzCore/ConvoEngine/ConvoSession")
        registerSampleStory(DialogueStories)

        local chosenOfferID = nil
        local session = ConvoSession.Open({
            storyID = "test.chopper.group",
            mode = "encounter",
            waitForActorID = "player_1",
            participants = {
                { id = "npc_looter", name = "Vance" },
                { id = "player_1", name = "Psycho", isPlayer = true },
            },
            hooks = {
                filterOffer = function(offer)
                    return not string.find(offer.id, "dismiss", 1, true)
                end,
                onChoice = function(_, _, offer)
                    chosenOfferID = offer.id
                end,
            },
        })
        local openTurn = session:OpenTurn()
        T.equal(#openTurn.offers, 1, "filterOffer hides filtered encounter choices")

        local waitRes, waitReason = session:SelectNextAutonomousTurn("w1")
        T.equal(waitRes, nil, "encounter mode does not auto-advance while waiting for player")
        T.equal(waitReason, "waiting_for_actor", "returns waiting_for_actor")

        local step = session:SubmitChoice("player_1", "take_cover")
        T.equal(step.mode, "emit", "suffix choiceID 'take_cover' matches cleanly")
        T.equal(chosenOfferID, "test.chopper.group.take_cover", "onChoice domain hook fired")
    end)
end)

T.finish()
