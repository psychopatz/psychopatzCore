-- Unit tests for PsychopatzCore.ConvoEngine.ConvoSession, ConvoSessionMemory, and ConvoSessionNLP.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local SAMPLE_STORY = [[
language EN
namespace coretest

story test.chopper.group
  trigger intent=INFORM, subject=HELICOPTER

  say [topic=chopper]:
    "Hear that chopper over {scene.location}? It's going to drag every walker right to us."
  say [default]:
    "Keep your head down at {scene.location}—trouble's coming."

    choice take_cover (intent=AGREE, subject=HELICOPTER, utility=caution, ai_bias=caution+|compassion+, tone=warm):
      label: "Take cover and stay quiet"
      say: "Get inside and stay low until those rotors pass."
      reply [default]:
        "Smart call, {listener.name}. Everyone off the street."
        choice watch_doors (intent=SUGGEST, subject=GUARD, utility=loyalty, ai_bias=bravery+|loyalty+, tone=neutral):
          label: "Watch the doors"
          say: "I'll hold the front entrance in case stragglers push in."
          reply [default]:
            "Got your six, {listener.name}. We'll hold here."
            end

    choice dismiss (intent=DISAGREE, subject=HELICOPTER, utility=assertive, ai_bias=aggression+|bravery+, tone=guarded):
      label: "Brush it off — keep moving"
      say: "Forget hiding. Let's keep moving before they box us in."
      reply [default]:
        "Your funeral, {listener.name}—stay sharp then."
        end
]]

T.suite("convo_session", function()
    T.test("multi_actor_circle_recency_and_episodic_memory", function()
        T.addPackagePaths()
        local ConvoDSL = require("PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL")
        local FlowRegistry = require("PsychopatzCore/ConvoEngine/FlowRegistry")
        local ConvoSession = require("PsychopatzCore/ConvoEngine/ConvoSession")
        local SessionMemory = require("PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        SessionMemory.ResetAll()

        local script, errs = ConvoDSL.Parser.ParseText(SAMPLE_STORY, "test_chopper.convo")
        T.truthy(script and #(errs or {}) == 0, "sample story parses cleanly")
        local sCount, _, sErrs = ConvoDSL.StoryCompiler.ApplyStories(
            { script }, {}, { Catalog = PsychopatzCore.ConvoEngine.ResponseCatalog, FlowRegistry = FlowRegistry }
        )
        T.truthy(sCount >= 1 and #(sErrs or {}) == 0, "sample story compiles into FlowRegistry")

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
        local ConvoDSL = require("PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL")
        local FlowRegistry = require("PsychopatzCore/ConvoEngine/FlowRegistry")
        local ConvoSession = require("PsychopatzCore/ConvoEngine/ConvoSession")

        local script = ConvoDSL.Parser.ParseText(SAMPLE_STORY, "test_chopper.convo")
        ConvoDSL.StoryCompiler.ApplyStories(
            { script }, {}, { Catalog = PsychopatzCore.ConvoEngine.ResponseCatalog, FlowRegistry = FlowRegistry }
        )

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
        local ConvoDSL = require("PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL")
        local FlowRegistry = require("PsychopatzCore/ConvoEngine/FlowRegistry")
        local ConvoSession = require("PsychopatzCore/ConvoEngine/ConvoSession")

        local script = ConvoDSL.Parser.ParseText(SAMPLE_STORY, "test_chopper.convo")
        ConvoDSL.StoryCompiler.ApplyStories(
            { script }, {}, { Catalog = PsychopatzCore.ConvoEngine.ResponseCatalog, FlowRegistry = FlowRegistry }
        )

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
