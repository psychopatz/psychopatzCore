-- Non-mocked unit tests for PC_RingCache, capabilitiesSig caching, apology_spam mood guard,
-- stranger name guard, directional kin/role tokens, bond-modulated PAD curves & repair chips,
-- 1-hop bystander kin defense / opposite-trait disagreement chimes, and 5 emergent utility acts.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("convo_engine_semantics.ring_cache_kin_bystander_utility", function()
    T.test("pc_ring_cache_o1_eviction_and_capabilities_sig_cache", function()
        T.addPackagePaths()
        local RingCache = require("PsychopatzCore/Collections/PC_RingCache")
        local m = RingCache.NewMap(3)
        m:Put("a", 1)
        m:Put("b", 2)
        m:Put("c", 3)
        T.equal(m:Count(), 3)
        T.equal(m:Get("a"), 1)
        -- Updating existing key does not evict or inflate size
        m:Put("b", 20)
        T.equal(m:Count(), 3)
        T.equal(m:Get("b"), 20)
        -- Inserting 4th key evicts oldest ("a") in O(1)
        m:Put("d", 4)
        T.equal(m:Count(), 3)
        T.equal(m:Get("a"), nil, "oldest key evicted")
        T.equal(m:Get("d"), 4)
        m:Clear()
        T.equal(m:Count(), 0)

        local l = RingCache.NewList(3)
        l:Push("x")
        l:Push("y")
        l:Push("z")
        l:Push("w")
        T.equal(l:Len(), 3)
        T.equal(l:At(1), "y", "oldest list entry evicted")
        T.equal(l:Last(), "w")

        local Parser = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser")
        local caps = { ["hoomans.social"] = true, ["dt.trade"] = true, _capRevision = 1 }
        local key1 = Parser.Internal.ParseCacheKey("hello there friend", { capabilities = caps }, 3)
        local key2 = Parser.Internal.ParseCacheKey("hello there friend", { capabilities = caps }, 3)
        T.equal(key1, key2, "ParseCacheKey caches capabilitiesSig deterministically")
        T.truthy(string.find(key1, "dt.trade", 1, true) ~= nil, "capabilitiesSig includes dt.trade")
        caps["companion.orders"] = true
        caps._capRevision = 2
        local key3 = Parser.Internal.ParseCacheKey("hello there friend", { capabilities = caps }, 3)
        T.truthy(key3 ~= key1 and string.find(key3, "companion.orders", 1, true) ~= nil,
            "capabilitiesSig invalidates on _capRevision bump")
    end)

    T.test("apology_spam_mood_guard_and_stranger_name_guard", function()
        T.addPackagePaths()
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local EpistemicRef = require("PsychopatzCore/ConvoEngine/EpistemicReference")
        local actorID = "e6_apology_spam_npc"
        Feeling.ClearActor(actorID)

        local rel = { approval = -10, respect = -5, familiarity = 15, hostilityCount = 1 }
        local actor = { id = actorID, name = "Vera", role = "guard" }
        Feeling.RecordStimulus(actor, "player:patz", {
            actor = actor, actorID = actorID, actID = "APOLOGIZE",
            apologyOutcome = "apology_spam", approval = -10, relationship = rel, worldAgeHours = 50,
        })
        local resolved = Feeling.Resolve(actor, { actorID = actorID, targetKey = "player:patz", relationship = rel, worldAgeHours = 50 })
        T.equal(resolved.feeling, "annoyed", "apology_spam maps to annoyed, never flips to calm")

        -- Stranger name guard: knowsName=false at familiarity=0 must NEVER leak username "Psycho"
        for turn = 1, 25 do
            local ctx = {
                actorID = "e6_stranger_guard",
                role = "guard",
                familiarity = 0,
                knowsName = false,
                identityKnown = false,
                turnCount = turn,
                listenerActor = { displayName = "Psycho", firstName = "Psycho" },
                playerName = "Psycho",
                relationship = { familiarity = 0, knowsName = false },
            }
            local toks, voc, usedName = EpistemicRef.HydrateTurnTokens(ctx, {})
            T.equal(usedName, false, "stranger turn " .. tostring(turn) .. " must not use player name")
            T.truthy(voc ~= "Psycho" and toks["listener.vocative"] ~= "Psycho" and toks["listener.name"] ~= "Psycho",
                "stranger username 'Psycho' must never leak into vocative or listener.name")
        end
    end)

    T.test("directional_kin_roles_bond_curves_and_bond_repair_chips", function()
        T.addPackagePaths()
        require("PsychopatzCore/Actors/PsychopatzSocialBonds")
        require("PsychopatzCore/Dialogue/Social/social_kin_and_roles")
        local EpistemicRef = require("PsychopatzCore/ConvoEngine/EpistemicReference")
        local BondCurves = require("PsychopatzCore/Actors/PsychopatzFeeling_BondCurves")
        local TurnPipeline = require("PsychopatzCore/ConvoEngine/TurnPipeline")
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local SessionMemory = require("PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        local Parser = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser")
        local TopicRegistry = require("PsychopatzCore/ConvoEngine/TopicRegistry")
        require("PsychopatzCore/Definitions/Lexicons/LoadBuiltins")
        require("PsychopatzCore/ConvoEngine/NLU/Social/ProfanityPragmatics")

        -- Mother talking to son: directed edge NPC -> Player has bond.kind = "son"
        local momID = "e6_mom_martha"
        Feeling.ClearActor(momID)
        SessionMemory.ClearActorGist(momID, "player:patz")
        local momRel = {
            approval = 55, respect = 45, familiarity = 85, hostilityCount = 0, knowsName = true,
            bond = { kind = "son", class = "family", estranged = false },
        }
        local momActor = {
            id = momID, name = "Martha Reyes", gender = "female", isFemale = true, role = "survivor",
            personality = { compassion = 85, sociability = 70, forgiveness = 75, bravery = 65, materialism = 30, aggression = 35, loyalty = 95 },
            social = { relationships = { ["player:patz"] = momRel }, memoryBank = {} },
        }
        local ctx = {
            actorID = momID, speakerActor = momActor,
            listenerActor = { displayName = "Patz Reyes", firstName = "Patz", isFemale = false },
            relationship = momRel, bond = momRel.bond, bondKind = "son", bondClass = "family", isEstranged = false,
            familiarity = 85, approval = 55, knowsName = true, turnCount = 2,
        }
        local toks, voc = EpistemicRef.HydrateTurnTokens(ctx, { ["listener.vocative"] = "Mom" })
        T.equal(toks["speaker.kin_role"], "mother", "mother->son resolves speaker.kin_role='mother'")
        T.equal(ctx.bondProfile, "parent_to_child")
        T.truthy(voc == "Patz" or voc == "son", "mother addresses son as Patz/son, NEVER 'Mom' (got " .. tostring(voc) .. ")")
        T.truthy(type(toks["bond.shared_history"]) == "string" and toks["bond.shared_history"] ~= "", "shared history hydrated")

        -- Medic role leverage hydrated even when marked companion
        local medCtx = {
            actorID = "e6_med", role = "companion",
            speakerActor = { id = "e6_med", name = "Elena", role = "medic", gender = "female" },
            listenerActor = { firstName = "Patz" }, knowsName = true, familiarity = 40,
        }
        local medToks = EpistemicRef.HydrateTurnTokens(medCtx, {})
        T.truthy(string.find(string.lower(tostring(medToks["speaker.role_leverage"] or "")), "stitching you up", 1, true) ~= nil,
            "medic role_leverage resolved over generic companion")

        -- BondCurves: Parent->Child Strike 1 never weapon_warning or premature cutoff; hate_speech stays hard cutoff
        local hc1, esc1 = BondCurves.FilterEscalation("parent_to_child", "INSULT", 1, true, "weapon_warning", "hostile_cutoff")
        T.equal(hc1, false, "parent_to_child suppresses Strike-1 cutoff")
        T.equal(esc1, nil, "parent_to_child suppresses Strike-1 weapon_warning")
        local hcHate = BondCurves.FilterEscalation("parent_to_child", "HATE_SPEECH", 1, true, "walk_away", "hostile_cutoff")
        T.equal(hcHate, true, "hate_speech remains hard cutoff even for family")
        T.truthy(BondCurves.DecayMultiplier({ bondProfile = "sibling_friend" }) < 0.8, "sibling_friend cools faster")
        T.truthy(BondCurves.DecayMultiplier({ bondProfile = "estranged_ex" }) > 1.3, "estranged_ex cools slower")

        -- Live Strike 1 on mother via TurnPipeline + personalized 1st-person repair chips
        local irIns = Parser.ParseCandidates("fuck you", { maxCandidates = 3 }).selected.ir
        local sRes = TurnPipeline.ApplyInteractiveSocialTurn({
            actor = momActor, actorID = momID, targetKey = "player:patz",
            socialState = momActor.social, relationship = momRel, bond = momRel.bond,
            bondClass = "family", bondKind = "son", isEstranged = false,
            ir = irIns, channelMedium = "in_person", worldAgeHours = 50, applyStatMutation = true,
        })
        T.equal(sRes.bondProfile, "parent_to_child")
        T.equal(sRes.hostileCutoff, false, "mother does not cut off on Strike 1")
        T.truthy(sRes.escalationAction ~= "weapon_warning", "mother never pulls weapon_warning on Strike 1")
        T.truthy(sRes.pad and sRes.pad.d > 0, "mother keeps parental authority PAD.d > 0")

        ctx.gist = sRes.gist
        ctx.padV = sRes.pad.v
        ctx.feeling = sRes.feeling.feeling
        ctx.feelingFamily = sRes.feeling.feelingFamily
        local chips = TopicRegistry.ProjectShortcuts(ctx, {})
        local foundMomApology, foundMomCoolOff = false, false
        for i = 1, #chips do
            local lbl = tostring(chips[i].label or "")
            if string.find(lbl, "I'm sorry, Mom", 1, true) then foundMomApology = true end
            if string.find(lbl, "cool off, Mom", 1, true) then foundMomCoolOff = true end
        end
        T.equal(foundMomApology, true, "bond-personalized 1st-person Mom apology chip surfaced")
        T.equal(foundMomCoolOff, true, "bond-personalized 1st-person Mom de-escalate chip surfaced")
    end)

    T.test("bystander_kin_defense_and_opposite_trait_disagreement", function()
        T.addPackagePaths()
        require("PsychopatzCore/Dialogue/Social/interjections")
        local Floor = require("PsychopatzCore/ConvoEngine/ConversationFloor")
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")

        local participants = {
            { id = "mom_1", name = "Martha Reyes", gender = "female" },
            {
                id = "sis_1", name = "Sarah Reyes", gender = "female",
                personality = { loyalty = 90, bravery = 70 },
                relationships = { mom_1 = { approval = 80, bond = { kind = "mother", class = "family" } } },
            },
        }
        local pick = Floor.PickInterjection("e6_kin_grp", participants, {
            speakerID = "mom_1", speakerName = "Martha", listenerName = "Patz", intent = "INSULT", heat = 45,
        })
        T.truthy(pick ~= nil and pick.kind == "back_up" and pick.defenseKind == "kin_parent", "kin parent defense picked")
        local line = Dialogue.Select("actor.interject.back_up", pick.context, pick.tokens, "e6:kin_def")
        T.truthy(type(line) == "string" and string.find(line, "Mom", 1, true) ~= nil, "kin defense calls out Mom")

        local chained = Floor.PickInterjection("e6_kin_grp", participants, {
            speakerID = "sis_1", isInterjection = true, intent = "INSULT", heat = 45,
        })
        T.equal(chained, nil, "strict 1-hop cap blocks chained interjections")

        local tactGroup = {
            { id = "timid_1", name = "Tim", personality = { bravery = 15, aggression = 20 } },
            { id = "bold_1", name = "Rex", personality = { bravery = 90, aggression = 85 } },
        }
        local disPick = Floor.PickInterjection("e6_tact_grp", tactGroup, {
            speakerID = "timid_1", speakerName = "Tim", intent = "TACTICAL_ASSESS", subject = "TACTICS", heat = 0,
        })
        T.truthy(disPick ~= nil and disPick.kind == "disagree" and disPick.disagreeDomain == "tactical",
            "opposite-trait tactical disagreement picked")
        local disLine = Dialogue.Select("actor.interject.disagree", disPick.context, disPick.tokens, "e6:tact_dis")
        T.truthy(type(disLine) == "string" and disLine ~= "", "tactical disagreement line selected")
    end)

    T.test("emergent_utility_outcomes_across_all_five_acts", function()
        T.addPackagePaths()
        local Flow = require("PsychopatzCore/ConvoEngine/DialogueFlow")
        local Disclosure = require("PsychopatzCore/Actors/PsychopatzDisclosureTraits")
        local TurnFacts = require("PsychopatzCore/ConvoEngine/TurnPipeline_Facts")

        -- 1. RECRUIT: greedy asks for supplies/favor; warm friend joins; hostile hard-locks FLAT_REFUSE
        local greedyAsk, warmJoin = 0, 0
        for i = 1, 50 do
            local g = Flow.ResolveRecruitOutcome({ axes = { materialism = 90, compassion = 30, sociability = 55 }, approval = 15 }, "r_g:" .. i)
            if g and g.id == "ASK_FOR_SUPPLIES_OR_FAVOR" then greedyAsk = greedyAsk + 1 end
            local w = Flow.ResolveRecruitOutcome({ axes = { materialism = 15, compassion = 85, sociability = 85 }, approval = 55, bondClass = "friend" }, "r_w:" .. i)
            if w and w.id == "JOIN_NOW" then warmJoin = warmJoin + 1 end
        end
        T.truthy(greedyAsk >= 20, "greedy recruit frequently asks for supplies/favor")
        T.truthy(warmJoin >= 35, "warm friend predominantly joins now")
        local hostRec = Flow.ResolveRecruitOutcome({ isHostile = true, approval = -50 }, "r_lock")
        T.equal(hostRec.id, "FLAT_REFUSE", "hostile recruit hard-locks FLAT_REFUSE")

        -- 2. HAGGLE: IsTradeLockedOut hard-locks GET_ANNOYED
        local lockedHag = Flow.ResolveHaggleOutcome({ isTradeLockedOut = true, approval = 90, axes = { materialism = 10 } }, "h_lock")
        T.equal(lockedHag.id, "GET_ANNOYED", "IsTradeLockedOut strictly hard-locks GET_ANNOYED")

        -- 3. TACTICAL_ASSESS: identical threat diverges brave vs cowardly
        local bravePush, timidFlee = 0, 0
        for i = 1, 50 do
            local b = Flow.ResolveTacticalAssessOutcome({ axes = { bravery = 92, aggression = 88 }, padD = 40 }, { threatCount = 4 }, "t_b:" .. i)
            if b and (b.id == "PUSH_ATTACK" or b.id == "HOLD_CHOKE") then bravePush = bravePush + 1 end
            local c = Flow.ResolveTacticalAssessOutcome({ axes = { bravery = 12, aggression = 15 }, padD = -45, injured = true }, { threatCount = 4 }, "t_c:" .. i)
            if c and (c.id == "PANIC_BOLT" or c.id == "FALL_BACK") then timidFlee = timidFlee + 1 end
        end
        T.truthy(bravePush >= 35 and timidFlee >= 38, "tactical assess diverges by bravery/aggression/injury")

        -- 4. SHARE/FAVOR via TurnFacts: greedy barter counter-offer vs compassionate share
        local greedySwap = 0
        for i = 1, 40 do
            local ctxG = { axes = { materialism = 92, compassion = 25, sociability = 60 }, approval = 15, seed = "sh_g:" .. i }
            TurnFacts.ResolveGroundedFactReply({ action = "SHARE" }, ctxG, nil)
            if ctxG.lastUtilityOutcome == "ASK_FOR_SWAP" then greedySwap = greedySwap + 1 end
        end
        T.truthy(greedySwap >= 18, "high materialism turns SHARE/FAVOR into ASK_FOR_SWAP barter counter-offer")

        -- 5. DISCLOSURE via DisclosureTraits.ResolveOutcome
        local truthCnt, evadeCnt = 0, 0
        for i = 1, 40 do
            local d1 = Disclosure.ResolveOutcome("peer", "whereabouts", { familiarity = 70, approval = 40 }, {}, { axes = { sociability = 85, compassion = 70 } }, "d1:" .. i)
            if d1.outcome == "TELL_TRUTH" then truthCnt = truthCnt + 1 end
            local d2 = Disclosure.ResolveOutcome("peer", "whereabouts", { familiarity = 0, approval = 0 }, { "Guarded" }, { axes = { sociability = 15, loyalty = 85 } }, "d2:" .. i)
            if d2.outcome == "EVADE_DEFLECT" or d2.outcome == "PARTIAL_HINT" then evadeCnt = evadeCnt + 1 end
        end
        T.truthy(truthCnt >= 24 and evadeCnt >= 30, "disclosure diverges by effective familiarity and sociability")
    end)
end)

T.finish("convo_engine_semantics.ring_cache_kin_bystander_utility")
