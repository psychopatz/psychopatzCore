-- Regression tests for PsychopatzDisclosureTraits (`gossipOpenness` + `topicModifiers`
-- + `EvaluateGate`), PsychopatzSocialInquiry (2-axis personality impressions, bond-colored
-- opinions, whereabouts family protection), ActorKnowledgeServer.HandleSocialInquiry
-- (hearsay `suspected` vs `known` + bounded one-time vouching), and CoreSocialInquiry.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.social_inquiry_and_disclosure", function()
    T.test("disclosure_traits_gossip_openness_topic_modifiers_and_bond_modulation", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "server" },
            { "PsychopatzCore", "client" },
        })
        local Disclosure = require("PsychopatzCore/Actors/PsychopatzDisclosureTraits")
        local ActorTraits = require("PsychopatzCore/Actors/PsychopatzActorTraits")

        -- Neutral stranger can reveal roster at fam=0, approval=0
        local gRoster = Disclosure.EvaluateGate("peer", "roster", { familiarity = 0, approval = 0 }, {})
        T.truthy(gRoster.allowed, "neutral speaker allows peer roster at fam=0")

        -- Guarded/suspicious trait blocks roster at fam=0 via gossipOpenness (-15)
        local gGuarded = Disclosure.EvaluateGate("peer", "roster", { familiarity = 0, approval = 0 }, { "guarded" })
        T.falsy(gGuarded.allowed, "guarded speaker blocks peer roster at fam=0")

        -- Hostile / distrusted speaker always blocks
        local gHostile = Disclosure.EvaluateGate("peer", "roster", { familiarity = 80, approval = -20 }, { "forthcoming" })
        T.falsy(gHostile.allowed, "distrusted speaker blocks peer roster")
        T.equal(gHostile.reason, "hostile_or_distrusted")

        -- Custom trait registered in ActorTraits using `gossipOpenness` + `topicModifiers`
        ActorTraits.Register({
            id = "test_town_gossip",
            label = "Town Gossip",
            effects = {
                disclosure = {
                    gossipOpenness = 12,
                    topicModifiers = { opinion = 10 },
                },
            },
        })
        local gCustom = Disclosure.EvaluateGate("peer", "opinion", { familiarity = 0, approval = 0 }, { "test_town_gossip" })
        T.truthy(gCustom.allowed, "custom gossipOpenness + topicModifiers.opinion unlocks opinion at fam=0")

        -- Bond modulation: resentful/despise peer vents opinion at fam=5 instead of 20
        local gVent = Disclosure.EvaluateGate("peer", "opinion", { familiarity = 6, approval = 0 }, {}, {
            relationQuadrant = "despise",
            approval = -35,
        })
        T.truthy(gVent.allowed, "resentful speaker vents opinion about despised peer early")
        T.equal(gVent.threshold, 5)

        -- Bond modulation: family/lover raises whereabouts threshold by +15 (25 -> 40)
        local gFamWhereBlocked = Disclosure.EvaluateGate("peer", "whereabouts", { familiarity = 30, approval = 20 }, {}, {
            bondClass = "family",
        })
        T.falsy(gFamWhereBlocked.allowed, "family whereabouts stays blocked at fam=30 (threshold 40)")
        T.equal(gFamWhereBlocked.threshold, 40)
        local gFamWhereAllowed = Disclosure.EvaluateGate("peer", "whereabouts", { familiarity = 42, approval = 20 }, {}, {
            bondClass = "family",
        })
        T.truthy(gFamWhereAllowed.allowed, "family whereabouts unlocks at fam=42")
    end)

    T.test("social_inquiry_personality_composer_and_server_hearsay_vouching", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "server" },
            { "PsychopatzCore", "client" },
        })
        local Actors = require("PsychopatzCore/Actors/PsychopatzActors")
        local Inquiry = require("PsychopatzCore/Actors/PsychopatzSocialInquiry")
        local CoreTopics = require("PsychopatzCore/ConvoEngine/Topics/CoreSocialInquiry")
        local TopicRegistry = require("PsychopatzCore/ConvoEngine/TopicRegistry")
        local Server = require("PsychopatzCore/Actors/PsychopatzActorKnowledgeServer")

        -- Contrasting 2-axis personality impression ("skeptical at first, but genuinely kind")
        local bob = {
            actorId = "npc_bob_1",
            displayName = "Bob Mercer",
            isFemale = false,
            personality = {
                sociability = 18,
                compassion = 86,
                forgiveness = 50,
                bravery = 52,
                materialism = 48,
                aggression = 45,
                loyalty = 55,
            },
        }
        local comp = Inquiry.ComposePersonalityImpression(bob, nil, {}, "test_bob")
        T.truthy(string.find(comp.text, "skeptical at first, but", 1, true) ~= nil,
            "contrasting axes produce skeptical-but-kind phrasing: " .. tostring(comp.text))
        T.truthy(string.find(comp.text, "genuinely kind", 1, true) ~= nil,
            "contrasting axes mention high compassion: " .. tostring(comp.text))
        T.truthy(type(comp.hint) == "string" and comp.hint ~= "", "produces actionable social hint")

        -- Adopter quirk hint override (smoker)
        local compQuirk = Inquiry.ComposePersonalityImpression(bob, nil, { quirk = "smoker" }, "test_bob_q")
        T.truthy(string.find(string.lower(compQuirk.text), "cigarettes", 1, true) ~= nil,
            "smoker quirk appends cigarette hint: " .. tostring(compQuirk.text))

        -- Server-authoritative HandleSocialInquiry: reveals real guard name, records hearsay,
        -- and applies bounded one-time vouching (+6 familiarity, idempotent on repeat)
        local speaker = Actors.Ensure({
            actorId = "npc_speaker_socinq",
            identity = { displayName = "Abdul Karim", forename = "Abdul", surname = "Karim" },
        })
        Actors.AttachExtension(speaker.actorId, "PsychopatzCore.SurvivorWorld", {
            communityID = "caravan_test_1",
            role = "merchant",
        })
        local guard = Actors.Ensure({
            actorId = "npc_guard_socinq",
            identity = { displayName = "Marcus Cole", forename = "Marcus", surname = "Cole" },
        })
        Actors.AttachExtension(guard.actorId, "PsychopatzCore.SurvivorWorld", {
            communityID = "caravan_test_1",
            role = "guard",
        })
        local liveGuardRecord = Actors.DefaultRegistry:GetRecordsMap()[guard.actorId]
        liveGuardRecord.personality = { sociability = 20, compassion = 85 }

        local player = { characterUUID = "test-socinq-player-1" }
        local ok1, res1 = Server.HandleSocialInquiry(player, {
            actorID = speaker.actorId,
            aspect = "roster",
            familiarity = 20,
            approval = 25,
            suppressReply = true,
        })
        T.truthy(ok1 and type(res1) == "table" and res1.allowed == true, "roster inquiry succeeds")
        T.truthy(string.find(res1.responseText, "Marcus", 1, true) ~= nil,
            "roster reply names Marcus: " .. tostring(res1.responseText))
        T.truthy(type(res1.snapshots) == "table" and res1.snapshots[guard.actorId] ~= nil,
            "roster emits knowledge snapshot for Marcus")
        T.equal(res1.snapshots[guard.actorId].knownName, "Marcus")
        T.equal(res1.snapshots[guard.actorId].referredBy, speaker.actorId)

        -- Verify bounded one-time vouching (+6 familiarity)
        local liveGuard = Actors.Get(guard.actorId)
        local relAfter1 = liveGuard.social and liveGuard.social.relationships and liveGuard.social.relationships["player:test-socinq-player-1"]
        T.truthy(type(relAfter1) == "table" and relAfter1.familiarity == 6,
            "first warm vouch grants +6 familiarity (got " .. tostring(relAfter1 and relAfter1.familiarity) .. ")")

        -- Repeat roster inquiry must NOT double-stack vouching familiarity
        local ok2, _ = Server.HandleSocialInquiry(player, {
            actorID = speaker.actorId,
            aspect = "roster",
            familiarity = 20,
            approval = 25,
            suppressReply = true,
        })
        T.truthy(ok2, "repeat roster inquiry succeeds")
        local relAfter2 = Actors.Get(guard.actorId).social.relationships["player:test-socinq-player-1"]
        T.equal(relAfter2.familiarity, 6, "repeat vouch must not stack familiarity past +6")

        -- Personality inquiry records suspected personality hints on projected snapshot
        local okP, resP = Server.HandleSocialInquiry(player, {
            actorID = speaker.actorId,
            aspect = "personality",
            targetActorID = guard.actorId,
            familiarity = 20,
            approval = 25,
            suppressReply = true,
        })
        T.truthy(okP and resP.allowed == true, "personality inquiry succeeds")
        local pSnap = resP.snapshots and resP.snapshots[guard.actorId]
        T.truthy(type(pSnap) == "table" and type(pSnap.personalityHints) == "table",
            "personality inquiry projects personalityHints onto snapshot")

        -- Follow-up chips use 1st-person speech and separate ui_utility Back button
        local followups = CoreTopics.BuildFollowUpChoices({
            activeInquiryPeer = { actorID = guard.actorId, name = "Marcus" },
        })
        T.truthy(#followups == 5, "active peer builds 4 spoken follow-ups + 1 ui_utility back button")
        T.equal(followups[5].kind, "ui_utility")
        T.equal(followups[5].log, false)

        -- TopicRegistry conflict audit reports 0 errors
        local issues = TopicRegistry.AuditConflicts({})
        local errCount = 0
        for _, it in ipairs(issues or {}) do
            if it.severity == "error" then errCount = errCount + 1 end
        end
        T.equal(errCount, 0, "CoreSocialInquiry registers with 0 TopicRegistry conflict errors")

        -- Word-of-mouth knowledge summary formatting for RelationshipPanel / Dossier
        local intelLine = Inquiry.FormatKnowledgeSummary({
            personalityHints = {
                sociability = { value = "low", status = "suspected" },
                compassion = { value = "high", status = "suspected" },
            },
            socialQuirk = "smoker",
        })
        T.equal(intelLine, "Word of mouth: Kind | Skeptical | Smokes",
            "FormatKnowledgeSummary renders compact hearsay + quirk line")

        -- Event-driven nearby-peer interjection when discussed peer is right next to speaker
        local interj = Inquiry.TryNearbyInterjection(speaker, { actorID = guard.actorId, name = "Marcus" },
            "personality", { [guard.actorId] = true }, "near_test")
        T.truthy(type(interj) == "table" and interj.speakerName == "Marcus" and type(interj.text) == "string",
            "nearby discussed peer produces 1-line interjection")
        local noInterj = Inquiry.TryNearbyInterjection(speaker, { actorID = guard.actorId, name = "Marcus" },
            "personality", {}, "far_test")
        T.falsy(noInterj, "distant peer produces nil interjection")
    end)
end)

T.finish("social_conversation.social_inquiry_and_disclosure")
