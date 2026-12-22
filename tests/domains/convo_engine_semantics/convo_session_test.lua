-- Unit tests for PsychopatzCore.ConvoEngine.ConvoSession, ConvoSessionMemory, and ConvoSessionNLP.
-- Exercises native DialogueStories blueprints (depth-2 branching, effects, actions,
-- multi-actor recency, player chime-in, anaphora, polarity, pivot & resume).
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function registerSampleStory(DialogueStories)
    local ok, err = DialogueStories.Define({
        id = "test.chopper.group",
        owner = "PsychopatzCore",
        maxDepth = 2,
        trigger = { intent = "INFORM", subject = "HELICOPTER" },
        opening = {
            {
                id = "tcg_open_chopper",
                when = { topic = "chopper" },
                lines = { "Hear that chopper over {scene.location}? It's going to drag every walker right to us." },
            },
            {
                id = "tcg_open_default",
                tier = "fallback",
                lines = { "Keep your head down at {scene.location} - trouble's coming." },
            },
        },
        choices = {
            {
                id = "take_cover",
                label = "Take cover and stay quiet",
                say = {
                    "Get inside and stay low until those rotors pass.",
                    "Off the street right now - wait it out indoors.",
                },
                frame = { intent = "AGREE", subject = "HELICOPTER" },
                utility = "caution",
                tone = "warm",
                aiBias = { caution = 2, compassion = 2 },
                replies = {
                    {
                        id = "tcg_rep_cover",
                        tier = "fallback",
                        lines = { "Smart call, {listener.name}. Everyone off the street." },
                        effects = { approval = 2, respect = 2 },
                        choices = {
                            {
                                id = "watch_doors",
                                label = "Watch the doors",
                                say = { "I'll hold the front entrance in case stragglers push in." },
                                frame = { intent = "SUGGEST", subject = "GUARD" },
                                utility = "loyalty",
                                tone = "neutral",
                                aiBias = { bravery = 2, loyalty = 2 },
                                replies = {
                                    {
                                        id = "tcg_rep_watch",
                                        tier = "fallback",
                                        lines = { "Got your six, {listener.name}. We'll hold here." },
                                        effects = { respect = 2 },
                                        action = "guard_perimeter",
                                        done = true,
                                    },
                                },
                            },
                            {
                                id = "check_windows",
                                label = "Check the blinds and back exit",
                                say = { "Draw the curtains and keep the back door clear." },
                                frame = { intent = "SUGGEST", subject = "CAMP" },
                                utility = "caution",
                                tone = "warm",
                                aiBias = { caution = 2 },
                                replies = {
                                    {
                                        id = "tcg_rep_blinds",
                                        tier = "fallback",
                                        lines = { "Curtains shut, back exit clear, {listener.name}." },
                                        action = "camp",
                                        done = true,
                                    },
                                },
                            },
                            {
                                id = "slip_out_back",
                                label = "Slip out the back lane",
                                say = { "Let's slip out the back while the rotors pull them east." },
                                frame = { intent = "SUGGEST", subject = "FOLLOW" },
                                utility = "tactical",
                                tone = "neutral",
                                aiBias = { tactical = 2 },
                                replies = {
                                    {
                                        id = "tcg_rep_slip",
                                        tier = "fallback",
                                        lines = { "Right behind you, {listener.name}." },
                                        action = "follow",
                                        done = true,
                                    },
                                },
                            },
                        },
                    },
                },
            },
            {
                id = "hold_line",
                label = "Hold the corner and clear stragglers",
                say = {
                    "Weapons up - drop the first wave before they bunch up.",
                    "Stay tight on the corner and clear what pushes through.",
                },
                frame = { intent = "SUGGEST", subject = "COMBAT" },
                utility = "tactical",
                tone = "neutral",
                aiBias = { tactical = 2, bravery = 1 },
                replies = {
                    {
                        id = "tcg_rep_hold",
                        tier = "fallback",
                        lines = { "Copy that, {listener.name}. Watching the alley." },
                        effects = { respect = 2 },
                        action = "guard_perimeter",
                        done = true,
                    },
                },
            },
            {
                id = "dismiss",
                label = "Brush it off - keep moving",
                say = {
                    "Forget hiding. Let's keep moving before they box us in.",
                    "No sense cowering inside - move out now.",
                },
                frame = { intent = "DISAGREE", subject = "HELICOPTER" },
                utility = "assertive",
                tone = "guarded",
                aiBias = { aggression = 2, bravery = 1 },
                replies = {
                    {
                        id = "tcg_rep_dismiss",
                        tier = "fallback",
                        lines = { "Your funeral, {listener.name} - stay sharp then." },
                        effects = { approval = -2 },
                        action = "follow",
                        done = true,
                    },
                },
            },
        },
    })
    T.truthy(ok, "sample story registers in DialogueStories: " .. tostring(err))
end

T.suite("convo_session", function()
    T.test("multi_actor_circle_depth2_effects_actions_and_episodic_memory", function()
        T.addPackagePaths()
        local DialogueStories = require("PsychopatzCore/ConvoEngine/DialogueStories")
        local ConvoSession = require("PsychopatzCore/ConvoEngine/ConvoSession")
        local SessionMemory = require("PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        SessionMemory.ResetAll()
        registerSampleStory(DialogueStories)

        local seenEffects = {}
        local seenActions = {}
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
            hooks = {
                onEffects = function(_, resp, act, eff)
                    seenEffects[#seenEffects + 1] = { responder = resp, actor = act, effects = eff }
                end,
                onAction = function(_, actionID, resp, act)
                    seenActions[#seenActions + 1] = { action = actionID, responder = resp, actor = act }
                    return true
                end,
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
        T.equal(step1.terminal, false, "depth-2 branch stays active after take_cover")
        T.equal(#step1.offers, 3, "depth-2 branch exposes all 3 follow-up choices")

        local step2 = session:SelectNextAutonomousTurn("s2")
        T.truthy(step2 and step2.mode == "emit", "third actor chimes in on depth-2 follow-up branch")
        T.truthy(step2.actorID ~= step1.responderID, "non-last-speaker chimes in")
        T.equal(step2.terminal, true, "depth-2 leaf closes cleanly")
        T.truthy(#seenEffects >= 1, "onEffects fired for autonomous story steps")
        T.truthy(#seenActions >= 1, "onAction fired for terminal story action")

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

        local clarify = session:SubmitChoice("player_1", { intent = "UNKNOWN" }, { rawText = "blargh xyz" })
        T.equal(clarify.mode, "clarify", "unintelligible text triggers contextual clarification")
        T.truthy(not string.find(clarify.text, "What do you mean", 1, true), "never generic 'What do you mean?'")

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

        local agreed = session:SubmitChoice("player_1", {}, { rawText = "yeah, good idea" })
        T.equal(agreed.mode, "emit", "casual 'yeah' matches AGREE branch")
        T.equal(agreed.matchKind, "polarity_positive", "matched via polarity")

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
                        and not string.find(offer.id, "hold_line", 1, true)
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
