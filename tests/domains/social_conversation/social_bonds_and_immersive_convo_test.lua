local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.social_bonds_and_immersive_convo", function()
    T.test("bond_schema_v2_reciprocals_transitions_and_guardrails", function()
        T.addPackagePaths()
        local SocialBonds = require("PsychopatzCore/Actors/PsychopatzSocialBonds")
        local Social = require("PsychopatzCore/Actors/PsychopatzSocial")
        local Actors = require("PsychopatzCore/Actors/PsychopatzActors")

        -- Directional kinship normalization (Dad -> Son and Son -> Dad both valid)
        local fatherBond = SocialBonds.Normalize({ class = "family", kind = "father" })
        local sonBond = SocialBonds.Normalize({ class = "family", kind = "son" })
        T.equal(fatherBond.class, "family")
        T.equal(fatherBond.kind, "father")
        T.equal(sonBond.class, "family")
        T.equal(sonBond.kind, "son")

        -- omitEmpty strips inactive bonds from disk storage
        T.equal(SocialBonds.Normalize({ class = "none" }, { omitEmpty = true }), nil, "omitEmpty drops none bond")

        -- Reciprocal resolution with gender
        T.equal(SocialBonds.ResolveReciprocal("father", false), "son")
        T.equal(SocialBonds.ResolveReciprocal("father", true), "daughter")
        T.equal(SocialBonds.ResolveReciprocal("son", true), "mother")
        T.equal(SocialBonds.ResolveReciprocal("daughter", false), "father")
        T.equal(SocialBonds.ResolveReciprocal("brother", true), "sister")
        T.equal(SocialBonds.ResolveReciprocal("grandfather", false), "grandson")
        T.equal(SocialBonds.ResolveReciprocal("spouse", true), "spouse")
        T.equal(SocialBonds.ResolveReciprocal("nemesis", false), "nemesis")

        -- Transition rules: family immutable, organic friend -> lover -> spouse -> ex_lover allowed
        local okFam, reasonFam = SocialBonds.CanTransition(fatherBond, { class = "lover", kind = "lover" })
        T.equal(okFam, false)
        T.equal(reasonFam, "family_bond_immutable")

        local okFL = SocialBonds.CanTransition({ class = "friend" }, { class = "lover", kind = "lover" })
        local okLS = SocialBonds.CanTransition({ class = "lover", kind = "lover" }, { class = "lover", kind = "spouse" })
        local okSE = SocialBonds.CanTransition({ class = "lover", kind = "spouse" }, { class = "lover", kind = "ex_lover" })
        local okRN = SocialBonds.CanTransition({ class = "enmity", kind = "rival" }, { class = "enmity", kind = "nemesis" })
        T.equal(okFL, true, "friend -> lover allowed")
        T.equal(okLS, true, "lover -> spouse allowed")
        T.equal(okSE, true, "spouse -> ex_lover allowed")
        T.equal(okRN, true, "rival -> nemesis allowed")

        -- Age-gap & O(1) bloodline guardrails
        T.equal(SocialBonds.ValidateAgeGap("father", 24, 52), true)
        T.equal(SocialBonds.ValidateAgeGap("father", 24, 30), false)
        T.equal(SocialBonds.ValidateAgeGap("brother", 25, 29), true)
        T.equal(SocialBonds.ValidateAgeGap("brother", 20, 50), false)

        local relById, relReason = SocialBonds.AreBloodRelated(
            { id = "a", familyId = "fam_patz" },
            { id = "b", familyId = "fam_patz" },
            nil, nil
        )
        T.equal(relById, true)
        T.equal(relReason, "shared_family_id")

        -- Native rel.bond persistence + projection round-trip on PsychopatzSocial
        local state = Social.NewState()
        local setBond, status = Social.SetBond(state, "npc:dad_1", { class = "family", kind = "father", source = "world_group_seed" }, "server", { worldAgeHours = 10 })
        T.truthy(setBond, status)
        T.equal(setBond.kind, "father")
        local got = Social.GetBond(state, "npc:dad_1")
        T.equal(got.class, "family")
        T.equal(got.kind, "father")
        local valid, vErr = Social.Validate(state)
        T.equal(valid, true, tostring(vErr))
        local hot = Social.GetHotRelationshipSnapshot(state, "npc:dad_1")
        T.truthy(hot.bond and hot.bond.kind == "father", "hot snapshot exposes native bond")

        -- ActorPersistence round-trip with familyId + native bond
        local actor = assert(Actors.Factory.Generate({
            actorId = "npc:son_1",
            familyId = "fam_patz",
            social = state,
        }))
        T.equal(actor.identity.familyId, "fam_patz")
        local encoded = assert(Actors.Persistence.EncodeActor(actor))
        local decoded = assert(Actors.Persistence.DecodeActor(encoded))
        T.equal(decoded.identity.familyId, "fam_patz")
        T.equal(decoded.social.relationships["npc:dad_1"].bond.kind, "father")
    end)

    T.test("state_and_bond_aware_openings_and_farewells", function()
        T.addPackagePaths()
        local SocialBonds = require("PsychopatzCore/Actors/PsychopatzSocialBonds")
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        require("PsychopatzCore/Dialogue/Social/opening")
        require("PsychopatzCore/Dialogue/Social/farewell")

        -- 1) Following colonist at high Admire must NOT use generic stranger line
        local followCtx, followTok = SocialBonds.BuildDialogueContext({
            actorID = "ernie",
            isColonist = true,
            isCompanion = true,
            sameFaction = true,
            relationship = { approval = 85, respect = 80, familiarity = 70, state = "friend" },
            liveState = { orderKind = "follow", followState = { mode = "follow_hold" } },
            channel = "in_person",
            hour = 14,
        })
        T.equal(followCtx.activity, "following")
        T.equal(followCtx.relationQuadrant, "admire")
        local line, vid = Dialogue.Select("actor.opening.lead", followCtx, followTok, "ernie:1")
        T.equal(vid, "core_open_follow_member_admire", "following admire colonist picks admire follow variant")
        T.equal(string.find(line, "passing through", 1, true), nil, "never greets following colonist like a stranger")

        -- 2) Mom who is ALSO a following colonist keeps family kinship + vocative "Mom"
        local momCtx, momTok = SocialBonds.BuildDialogueContext({
            actorID = "kid_1",
            isColonist = true,
            isCompanion = true,
            listener = { name = "Elena Patz", isFemale = true },
            relationship = {
                approval = 90, respect = 75, familiarity = 100,
                bond = { class = "family", kind = "mother" },
            },
            liveState = { orderKind = "follow" },
            channel = "in_person",
            hour = 14,
        })
        T.equal(momCtx.relBond, "parent")
        T.equal(momTok["listener.vocative"], "Mom")
        local momLine, momVid = Dialogue.Select("actor.opening.lead", momCtx, momTok, "mom:1")
        T.equal(momVid, "core_open_follow_parent")
        T.truthy(string.find(momLine, "Mom", 1, true) ~= nil, "addresses mother as Mom: " .. tostring(momLine))

        -- 3) Estranged family keeps family bondClass but speaks coldly without affectionate vocative
        local estCtx, estTok = SocialBonds.BuildDialogueContext({
            actorID = "dad_2",
            listener = { name = "Marcus", isFemale = false },
            relationship = {
                approval = -50, respect = -20, familiarity = 100,
                bond = { class = "family", kind = "father" },
            },
            channel = "in_person",
        })
        T.equal(estCtx.isEstranged, true)
        T.equal(estTok["rel.kin_title"], nil)
        local _, estVid = Dialogue.Select("actor.opening.lead", estCtx, estTok, "est:1")
        T.equal(estVid, "core_open_estranged_family")

        -- 4) Injured family overrides everything
        local injCtx, injTok = SocialBonds.BuildDialogueContext({
            actorID = "kid_2",
            listener = { name = "Elena", isFemale = true },
            relationship = {
                approval = 90, respect = 75, familiarity = 100,
                bond = { class = "family", kind = "mother" },
            },
            liveState = { orderKind = "follow", healthState = "bleeding" },
            channel = "in_person",
        })
        local _, injVid = Dialogue.Select("actor.opening.lead", injCtx, injTok, "inj:1")
        T.equal(injVid, "core_open_injured_family")

        -- 5) Following farewell stays grounded in continuing together
        local _, fwVid = Dialogue.Select("actor.farewell.npc", followCtx, followTok, "ernie:fw")
        T.equal(fwVid, "core_fw_n_follow_member")
    end)

    T.test("player_chat_bubble_never_labels_player_as_stranger", function()
        T.addPackagePaths()
        UIFont = UIFont or { Small = "Small" }
        local drawn = {}
        local fakePart = {
            width = 400,
            height = 300,
            headerHeight = 24,
            maximumScroll = 0,
            scrollOffset = 0,
            owner = {
                spec = {
                    npcID = "ernie",
                    context = {
                        npcName = "Ernest Patz (Ernie)",
                        playerName = "Stranger",
                        playerFullName = "Stranger",
                        playerSelfLabel = "Psycho patz",
                    },
                },
            },
            getAccentColor = function() return { r = 0.2, g = 0.9, b = 0.4 } end,
            drawRect = function() end,
            drawRectBorder = function() end,
            drawText = function(_, text) drawn[#drawn + 1] = tostring(text) end,
        }
        PsychopatzConversationChat = {
            Internal = {
                Text = { Resolve = function(spec) return spec and spec.fallback or "YOU" end },
                Typing = { GetText = function() return "..." end },
                traceTypingRender = function() end,
                fontHeight = function() return 16 end,
                drawFormattedLine = function() end,
            },
        }
        local Renderer = require("PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationChat_Renderer")
        Renderer.renderRow(fakePart, {
            speaker = "player",
            width = 200,
            height = 40,
            y = 40,
            lines = { "Hello" },
        }, 1, 16, 24)
        T.equal(drawn[1], "PSYCHO PATZ", "player bubble renders playerSelfLabel instead of STRANGER")

        -- Even when playerSelfLabel is nil and playerName is "Stranger", fall back to YOU
        drawn = {}
        fakePart.owner.spec.context.playerSelfLabel = nil
        Renderer.renderRow(fakePart, {
            speaker = "player",
            width = 200,
            height = 40,
            y = 40,
            lines = { "Hello" },
        }, 1, 16, 24)
        T.equal(drawn[1], "YOU", "player bubble never displays STRANGER")
    end)

    T.test("group_bond_generator_auto_relatives_and_bootstrap_commit", function()
        T.addPackagePaths()
        local Actors = require("PsychopatzCore/Actors/PsychopatzActors")
        local Social = require("PsychopatzCore/Actors/PsychopatzSocial")
        local SocialBonds = require("PsychopatzCore/Actors/PsychopatzSocialBonds")
        local GroupGen = require("PsychopatzCore/Actors/PsychopatzGroupBondGenerator")
        local SurvivorWorld = require("PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld")

        local actorReg = Actors.NewRegistry()
        local worldReg = SurvivorWorld.Registry.new({ worldSeed = 4242 })

        -- 1) Commit a 4-member family_unit group through Core Bootstrap
        local plan = assert(SurvivorWorld.Generation.BuildGroupPlan({
            worldSeed = 4242,
            sectorID = "psector_0_0",
            serial = 11,
            source = "AUTO_RELATIVE_TEST",
            locationID = "loc_fam_1",
            location = { x = 1000, y = 1000, z = 0 },
            factionArchetypeID = "refugee",
            memberCount = 4,
        }))
        plan.bondTemplateID = "family_unit"
        local group, err = SurvivorWorld.Bootstrap.CommitGroupPlan(worldReg, plan, actorReg)
        T.truthy(group, err)

        local m1 = assert(actorReg:Get(plan.memberActorIDs[1]))
        local m2 = assert(actorReg:Get(plan.memberActorIDs[2]))
        local m3 = assert(actorReg:Get(plan.memberActorIDs[3]))
        T.truthy(m1.identity.familyId ~= nil, "primary family member has familyId")
        T.equal(m2.identity.familyId, m1.identity.familyId, "second family member shares familyId")
        T.equal(m2.identity.survivor.surname, m1.identity.survivor.surname, "family shares surname")
        T.equal(m3.identity.familyId, m1.identity.familyId, "third family member shares familyId")

        -- Verify reciprocal edges exist (parent <-> child or spouse <-> spouse)
        local bond3to1 = Social.GetBond(m3.social, "npc:" .. m1.actorId)
        local bond1to3 = Social.GetBond(m1.social, "npc:" .. m3.actorId)
        T.truthy(bond3to1 and bond3to1.class == "family", "child -> parent bond seeded")
        T.truthy(bond1to3 and bond1to3.class == "family", "parent -> child reciprocal bond seeded")
        T.truthy(bond3to1.kind == "mother" or bond3to1.kind == "father", "child sees mother/father: " .. tostring(bond3to1.kind))
        T.truthy(bond1to3.kind == "son" or bond1to3.kind == "daughter", "parent sees son/daughter: " .. tostring(bond1to3.kind))
        T.equal(SocialBonds.ValidateAgeGap(bond3to1.kind, m3.identity.age, m1.identity.age), true, "parent/child age gap valid")

        -- 2) Re-seeding the same group is idempotent (0 duplicate overwrites)
        local rerun = GroupGen.SeedGroup(actorReg, plan.memberActorIDs, {
            groupID = plan.groupID, seed = plan.seed, archetypeID = "refugee", templateID = "family_unit",
        })
        T.equal(rerun.seededEdges, 0, "idempotent rerun does not overwrite existing bonds")

        -- 3) Fractured looter crew produces internal rival or ex_lover edge
        local looterPlan = assert(SurvivorWorld.Generation.BuildGroupPlan({
            worldSeed = 4242,
            sectorID = "psector_1_0",
            serial = 12,
            source = "AUTO_RELATIVE_TEST",
            locationID = "loc_looter_1",
            location = { x = 1500, y = 1000, z = 0 },
            factionArchetypeID = "looter",
            memberCount = 3,
        }))
        looterPlan.bondTemplateID = "fractured_crew"
        local lGroup, lErr = SurvivorWorld.Bootstrap.CommitGroupPlan(worldReg, looterPlan, actorReg)
        T.truthy(lGroup, lErr)
        local lm1 = assert(actorReg:Get(looterPlan.memberActorIDs[1]))
        local lm2 = assert(actorReg:Get(looterPlan.memberActorIDs[2]))
        local lBond = Social.GetBond(lm1.social, "npc:" .. lm2.actorId)
        T.truthy(lBond and (lBond.kind == "rival" or lBond.kind == "ex_lover"), "fractured crew seeds rival or ex_lover")

        -- 4) Large 8-member settlement clusters into sparse households (never O(N^2))
        local commPlan = assert(SurvivorWorld.Generation.BuildCommunityPlan({
            worldSeed = 4242,
            sectorID = "psector_2_0",
            serial = 13,
            source = "AUTO_RELATIVE_TEST",
            locationID = "loc_comm_1",
            location = { x = 2000, y = 1000, z = 0 },
            factionArchetypeID = "settler",
            initialPopulation = 8,
        }))
        local comm, cErr = SurvivorWorld.Bootstrap.CommitCommunityPlan(worldReg, commPlan, actorReg)
        T.truthy(comm, cErr)
        local totalRelEdges = 0
        for _, id in ipairs(commPlan.memberActorIDs) do
            local a = assert(actorReg:Get(id))
            for _ in pairs(a.social.relationships or {}) do
                totalRelEdges = totalRelEdges + 1
            end
        end
        T.truthy(totalRelEdges >= 6 and totalRelEdges <= 28, "8-member settlement seeded sparse household edges: " .. tostring(totalRelEdges))
    end)

    T.test("extensible_schema_registry_contributors_declarative_templates_and_session_runner", function()
        T.addPackagePaths()
        local Actors = require("PsychopatzCore/Actors/PsychopatzActors")
        local Social = require("PsychopatzCore/Actors/PsychopatzSocial")
        local SocialBonds = require("PsychopatzCore/Actors/PsychopatzSocialBonds")
        local GroupGen = require("PsychopatzCore/Actors/PsychopatzGroupBondGenerator")
        local Stories = require("PsychopatzCore/ConvoEngine/DialogueStories")
        require("PsychopatzCore/Dialogue/Stories/social_core_stories")

        -- 1) Canonical non-nil kind + bounded meta on active bonds
        local plainFriend = SocialBonds.Normalize({ class = "friend", meta = { cause = "saved_life", extra = 1 } })
        T.equal(plainFriend.kind, "friend", "active friend bond always populates canonical kind")
        T.equal(plainFriend.meta.cause, "saved_life", "bounded meta preserved")

        -- 2) Custom RegisterKind (mentor <-> protege) works across normalize, reciprocal, ageGap, badge, transitions
        local okM = SocialBonds.RegisterKind("mentor", {
            class = "friend", relBond = "friend", vocative = "Boss", noun = "my mentor",
            badge = "MENTOR", reciprocal = "protege",
            ageGap = { min = 10, max = 50, reason = "mentor_age_gap_invalid" },
            rippleScale = 0.40,
            transitionsTo = { "close_friend", "rival" },
        })
        local okP = SocialBonds.RegisterKind("protege", {
            class = "friend", relBond = "friend", noun = "my protege",
            badge = "PROTEGE", reciprocal = "mentor",
            rippleScale = 0.40,
            transitionsTo = { "close_friend", "rival" },
        })
        T.equal(okM, true)
        T.equal(okP, true)
        T.equal(SocialBonds.ResolveReciprocal("mentor", false), "protege")
        T.equal(SocialBonds.ValidateAgeGap("mentor", 22, 40), true)
        T.equal(SocialBonds.ValidateAgeGap("mentor", 22, 24), false)
        local badge, desc = SocialBonds.FormatBadge({ class = "friend", kind = "mentor" }, { approval = 60 })
        T.equal(badge, "MENTOR")
        T.equal(desc.vocative, "Boss")
        local estBadge = SocialBonds.FormatBadge({ class = "family", kind = "father" }, { approval = -40 })
        T.equal(estBadge, "ESTRANGED FATHER")
        T.equal(SocialBonds.GetRippleScale({ class = "friend", kind = "mentor" }, 60), 0.40)

        -- 3) Context contributors extend BuildDialogueContext without modifying Core
        SocialBonds.RegisterContextContributor("test.commerce", function(ctx, tokens, spec)
            if spec.customTier then
                ctx.commerceTier = spec.customTier
                tokens["commerce.tier"] = spec.customTier
            end
        end)
        local cCtx, cTok = SocialBonds.BuildDialogueContext({ actorID = "t1", customTier = "vip" })
        T.equal(cCtx.commerceTier, "vip")
        T.equal(cTok["commerce.tier"], "vip")
        SocialBonds.UnregisterContextContributor("test.commerce")

        -- 4) Declarative GroupBondGenerator template (pure data, zero plan function)
        local okTpl = GroupGen.RegisterTemplate("test_mentor_pair", {
            minMembers = 2,
            weights = { test_arch = 100, default = 0 },
            roles = {
                { minAge = 40, maxAge = 50 },
                { minAge = 20, maxAge = 26 },
            },
            links = {
                { a = 2, b = 1, kindAB = "mentor" },
            },
        })
        T.equal(okTpl, true)
        local reg = Actors.NewRegistry()
        assert(reg:Create({ actorId = "m_a", identitySeed = 101 }))
        assert(reg:Create({ actorId = "m_b", identitySeed = 102 }))
        local seeded = GroupGen.SeedGroup(reg, { "m_a", "m_b" }, {
            groupID = "g_mentor", seed = 777, archetypeID = "test_arch", templateID = "test_mentor_pair",
        })
        T.equal(seeded.ok, true)
        T.equal(seeded.seededEdges, 2)
        local bActor = assert(reg:Get("m_b"))
        local aActor = assert(reg:Get("m_a"))
        T.equal(Social.GetBond(bActor.social, "npc:m_a").kind, "mentor")
        T.equal(Social.GetBond(aActor.social, "npc:m_b").kind, "protege")

        -- 5) Stories.RegisterAction + Stories.OpenInSession end-to-end UI flow
        local firedAction = nil
        local firedEffect = nil
        Stories.RegisterAction("test_custom_action", {
            owner = "TestMod",
            handler = function(a, t) firedAction = tostring(a) .. ":" .. tostring(t); return true end,
        })
        local okEff = Stories.RegisterEffect("customRep", { min = -5, max = 5 })
        T.equal(okEff, true)

        local queuedMsgs = {}
        local presentedChoices = nil
        local finishedNode = nil
        local fakeSession = {
            npcID = "npc_1",
            queue = {},
            queueMessage = function(self, speaker, payload)
                queuedMsgs[#queuedMsgs + 1] = { speaker = speaker, text = payload.text or payload.fallback }
            end,
            setChoices = function(self, choices)
                presentedChoices = choices
            end,
            finishPending = function(self)
                finishedNode = self.pendingNext
            end,
        }
        local okOpen = Stories.OpenInSession(fakeSession, "core.social.road_news_exchange", {
            actorID = "npc_1", stance = "positive",
        }, {
            actorID = "npc_1",
            targetKey = "player:1",
            returnNode = "landing",
            effectSink = function(_, _, eff) firedEffect = eff; return true end,
            onAction = function(actID) firedAction = actID; return true end,
        })
        T.equal(okOpen, true)
        T.truthy(#queuedMsgs == 1 and queuedMsgs[1].speaker == "npc", "opening line queued")
        T.truthy(presentedChoices and #presentedChoices == 3, "3 root story choices presented")
        -- Click first choice (rn_swap_intel -> intel_shared ending -> share_gossip action)
        presentedChoices[1].action()
        T.truthy(#queuedMsgs == 2, "reply line queued")
        T.equal(firedAction, "share_gossip", "closure action executed")
        T.truthy(firedEffect ~= nil, "story effects applied")
        T.equal(finishedNode, "landing", "session returns cleanly to landing node")
    end)
end)

T.finish("social_conversation.social_bonds_and_immersive_convo")
