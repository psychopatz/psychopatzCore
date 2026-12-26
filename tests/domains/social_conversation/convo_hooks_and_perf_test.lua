-- Phase C regression, zero-bloat, and performance tests for PsychopatzConvoHooks.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.convo_hooks_and_perf", function()
    T.test("selects_memory_grief_world_and_state_hooks_with_caps_and_zero_bloat", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Hooks = require("PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")

        -- Build an actor with 20 memories (verifies MAX_MEMORY_SCAN=8 cap & priority ordering)
        local memories = {}
        for i = 1, 18 do
            memories[i] = { eventType = "fair_trade", targetKey = "player:p1" }
        end
        memories[19] = { eventType = "medical_aid", targetKey = "player:p1", retention = "anchor", timeLabel = "yesterday" }
        memories[20] = { eventType = "gift", targetKey = "player:p1" }

        local actor = {
            actorId = "npc_hooks_1",
            injured = true,
            social = {
                memoryBank = memories,
                relationships = {
                    ["npc:dead_brother"] = {
                        historical = true,
                        historicalLabel = "Marcus Cole",
                        historicalReason = "a horde near West Point",
                        bond = { class = "family", kind = "brother" },
                    },
                },
            },
        }
        local context = {
            playerKey = "player:p1",
            injured = true,
            worldFacts = {
                { id = "wf_1", topic = "gunshot", subjectLabel = "gunfire", locationLabel = "Rosewood gas station", timeLabel = "this morning", salience = 90 },
            },
        }

        local selected = Hooks.Select(actor, context)
        T.equal(#selected, Hooks.MAX_HOOKS, "Hooks.Select strictly caps output at MAX_HOOKS (2)")
        T.equal(selected[1].kind, "memory_callback", "anchored medical_aid callback ranks #1")
        T.equal(selected[2].kind, "grief_loss", "family grief hook ranks #2")

        -- Verify follow-up chip generation (1st-person spoken)
        local chip = Hooks.BuildFollowUpChoice(selected)
        T.truthy(type(chip) == "table" and chip.band == "band1_reaction", "Builds Band 1 reactive follow-up chip")
        T.equal(chip.utterance, "Glad you pulled through.")

        -- Verify world hook follow-up Q&A ("where was that?", "when was that?")
        local worldOnly = Hooks.Select({ actorId = "npc_w1" }, { worldFacts = context.worldFacts })
        T.equal(worldOnly[1].kind, "world_fact")
        local ansWhere = Hooks.AnswerFollowUp(worldOnly[1], "where was that?")
        T.equal(ansWhere and ansWhere.branch, "CONVO_HOOK_ELABORATED")
        T.truthy(string.find(ansWhere.text, "Rosewood gas station", 1, true) ~= nil,
            "where-follow-up answers with exact locationLabel: " .. tostring(ansWhere.text))
        local ansWhen = Hooks.AnswerFollowUp(worldOnly[1], "when was that?")
        T.truthy(string.find(ansWhen.text, "this morning", 1, true) ~= nil,
            "when-follow-up answers with exact timeLabel: " .. tostring(ansWhen.text))

        -- Verify grief follow-up ("What happened to Marcus?")
        local ansGrief = Hooks.AnswerFollowUp(selected[2], "What happened to Marcus?")
        T.truthy(ansGrief and string.find(ansGrief.text, "Marcus", 1, true) ~= nil,
            "grief follow-up elaborates on Marcus: " .. tostring(ansGrief and ansGrief.text))
    end)

    T.test("spatial_callout_spot_dynamic_rooms_pois_modded_and_hooks", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Callout = require("PsychopatzCore/Spatial/PsychopatzLocationCallout")
        local Hooks = require("PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")

        -- 1. Vanilla rooms & commercial POIs
        local lr = Callout.HumanizeRoomName("livingroom")
        T.equal(lr and lr.label, "living room")
        T.equal(lr and lr.isPOI, false)

        local gm = Callout.HumanizeRoomName("gigamart")
        T.equal(gm and gm.label, "GigaMart")
        T.equal(gm and gm.withArticle, "the GigaMart")
        T.equal(gm and gm.isPOI, true)

        local spiffo = Callout.HumanizeRoomName("spiffo_dining")
        T.equal(spiffo and spiffo.withArticle, "Spiffo's")
        T.equal(spiffo and spiffo.proper, true)

        -- Word-boundary safety: "barber" and "barn" must NOT match "bar"
        T.equal(Callout.HumanizeRoomName("barbershop").label, "barbershop")
        T.equal(Callout.HumanizeRoomName("barn").label, "barn")
        T.equal(Callout.HumanizeRoomName("bar").label, "bar")

        -- 2. Dynamic modded RoomDef names
        local modVault = Callout.HumanizeRoomName("mod_undergroundVault2")
        T.equal(modVault and modVault.label, "underground vault")
        local modBait = Callout.HumanizeRoomName("baitshop_03")
        T.equal(modBait and modBait.label, "bait shop")
        local modBunker = Callout.HumanizeRoomName("custom_bunker_01")
        T.equal(modBunker and modBunker.label, "bunker")
        T.equal(modBunker and modBunker.isPOI, true)
        T.equal(Callout.HumanizeRoomName("emptyoutside"), nil)

        -- 3. ResolveSpot phrasing (rooms, POIs, sub-room inside POI, floors, breach portals)
        local sLiving = Callout.ResolveSpot(10, 10, 0, { roomName = "livingroom", isIndoors = true })
        T.equal(sLiving.phrase, "in the living room")

        local sGiga = Callout.ResolveSpot(10, 10, 0, { roomName = "gigamart", isIndoors = true })
        T.equal(sGiga.phrase, "inside the GigaMart")

        local sSub = Callout.ResolveSpot(10, 10, 0, { roomName = "storage", buildingName = "gigamart", isIndoors = true })
        T.equal(sSub.phrase, "in the storage room at the GigaMart")

        local sUpstairs = Callout.ResolveSpot(10, 10, 1, { roomName = "bedroom2", isIndoors = true, speakerZ = 0 })
        T.equal(sUpstairs.phrase, "upstairs in the bedroom")

        local sDoorBreach = Callout.ResolveSpot(10, 10, 0, { roomName = "kitchen", portal = "door", forBreach = true })
        T.equal(sDoorBreach.phrase, "on the kitchen door")

        local sSpiffoDoor = Callout.ResolveSpot(10, 10, 0, { roomName = "spiffo", portal = "door", forBreach = true })
        T.equal(sSpiffoDoor.phrase, "on Spiffo's door")

        local sBarWin = Callout.ResolveSpot(10, 10, 0, { roomName = "livingroom", portal = "window", isBarricaded = true, forBreach = true })
        T.equal(sBarWin.phrase, "on the living room barricaded window")

        -- 4. RAM-only spatial threat hooks (90s TTL, 0 bytes persisted)
        local actorBreach = {
            actorId = "npc_sp_1",
            runtime = {
                lastSpatialThreat = {
                    location = "on the kitchen door",
                    count = 2,
                    kind = "zombie",
                    portal = "door",
                    isBreach = true,
                    at = 10000,
                },
            },
        }
        local bHooks = Hooks.Select(actorBreach, { now = 15000 })
        T.equal(bHooks[1] and bHooks[1].kind, "spatial_threat")
        T.truthy(string.find(bHooks[1].line, "on the kitchen door", 1, true) ~= nil,
            "breach hook mentions exact portal: " .. tostring(bHooks[1].line))

        -- Expired spatial threat (> 90s TTL) is ignored
        local expiredHooks = Hooks.Select(actorBreach, { now = 150000 })
        T.equal(#expiredHooks, 0, "expired spatial threat hook must not fire")

        -- Massive horde hook + "How many did you see?" follow-up
        local actorHorde = {
            actorId = "npc_sp_2",
            runtime = {
                lastSpatialThreat = {
                    location = "inside the GigaMart",
                    count = 18,
                    kind = "zombie",
                    isHorde = true,
                    at = 20000,
                },
            },
        }
        local hHooks = Hooks.Select(actorHorde, { now = 25000 })
        T.truthy(string.find(hHooks[1].line, "inside the GigaMart", 1, true) ~= nil)
        local ans = Hooks.AnswerFollowUp(hHooks[1], "How many did you see?")
        T.equal(ans and ans.branch, "CONVO_HOOK_ELABORATED")
        T.truthy(string.find(ans.text, "18", 1, true) ~= nil and string.find(ans.text, "GigaMart", 1, true) ~= nil,
            "horde follow-up reports count and location: " .. tostring(ans and ans.text))

        -- 5. Emergent WorldKnowledge horde intel shared across PH & DynamicTrading
        local WKG = require("PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge")
        WKG.Reset()
        local f1 = WKG.RecordSpatialHordeIntel({ locationLabel = "inside the GigaMart", count = 18, worldAgeHours = 10, ttlHours = 12 })
        local f2 = WKG.RecordSpatialHordeIntel({ locationLabel = "inside the GigaMart", count = 22, worldAgeHours = 11, ttlHours = 12 })
        T.truthy(f1 ~= nil and f2 ~= nil, "RecordSpatialHordeIntel publishes fact")
        local recent = WKG.GetRecentTopics(8, { now = 12 })
        T.equal(#recent, 1, "repeated sightings at the same POI deduplicate to one bounded fact")
        T.equal(recent[1].locationLabel, "the GigaMart")

        -- Any unrelated trader/guard picks it up through ConvoHooks without touching ModData
        local traderHooks = Hooks.Select({ actorId = "dt_trader_1" }, {})
        T.equal(traderHooks[1] and traderHooks[1].kind, "world_fact")
        T.truthy(string.find(traderHooks[1].line, "the GigaMart", 1, true) ~= nil,
            "WorldKnowledge horde intel surfaces in unrelated trader ConvoHooks: " .. tostring(traderHooks[1].line))

        -- Expired after 12-hour TTL
        local expiredRecent = WKG.GetRecentTopics(8, { now = 25 })
        T.equal(#expiredRecent, 0, "WorldKnowledge horde intel expires cleanly after TTL")

        -- 6. Cleared POI supersedes stale horde fact at the same slug
        WKG.RecordSpatialHordeIntel({ locationLabel = "inside the GigaMart", count = 20, worldAgeHours = 10, ttlHours = 12 })
        WKG.RecordSpatialPoiCleared({ locationLabel = "inside the GigaMart", worldAgeHours = 11, ttlHours = 24 })
        local afterClear = WKG.GetRecentTopics(8, { now = 12 })
        T.equal(#afterClear, 1, "clearing GigaMart expires stale horde and leaves 1 cleared-POI fact")
        T.equal(afterClear[1].topic, "spatial_poi_cleared")
        T.truthy(string.find(afterClear[1].subjectLabel, "GigaMart", 1, true) ~= nil)
        WKG.Reset()
    end)

    T.test("witness_reactions_milestones_strain_and_secret_bite_intertwined", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Consequences = require("PsychopatzCore/Actors/PsychopatzSocialConsequences")
        local Atmosphere = require("PsychopatzCore/ConvoEngine/PsychopatzConvoAtmosphere")
        local Hooks = require("PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")
        local Inquiry = require("PsychopatzCore/Actors/PsychopatzSocialInquiry")

        -- 1. Live in-the-moment witness reaction (brother stands nearby during threat & aid)
        local target = {
            actorId = "npc_marcus",
            displayName = "Marcus Cole",
            social = {
                relationships = {
                    ["player:p1"] = { approval = 10, respect = 5, familiarity = 8, state = "neutral" },
                },
            },
        }
        local brother = {
            actorId = "npc_eli",
            displayName = "Eli Cole",
            social = {
                relationships = {
                    ["npc_marcus"] = {
                        approval = 80,
                        bond = { class = "family", kind = "brother" },
                    },
                },
            },
        }
        local resAid = Consequences.ApplyAndRipple(target, "player:p1", "medical_aid", {
            roster = { brother },
            nearbyActorIDs = { npc_eli = true },
        })
        -- Check live witness reaction
        T.truthy(type(resAid.witnessReaction) == "table", "nearby brother chimes in on medical_aid")
        T.truthy(string.find(resAid.witnessReaction.text, "my brother", 1, true) ~= nil,
            "witness reaction uses kin noun: " .. tostring(resAid.witnessReaction.text))
        -- Check earned turning-point milestone (neutral -> friendly) in RAM-only runtime
        T.equal(resAid.milestone and resAid.milestone.kind, "became_friendly")
        T.truthy(type(target.runtime and target.runtime.pendingMilestone) == "table")
        local msHooks = Hooks.Select(target, { playerKey = "player:p1" })
        T.equal(msHooks[1] and msHooks[1].kind, "relationship_milestone")

        -- Threat triggers negative witness reaction too
        local resThreat = Consequences.ApplyAndRipple(target, "player:p1", "threat", {
            applyToTarget = false,
            roster = { brother },
            nearbyActorIDs = { npc_eli = true },
        })
        T.truthy(resThreat.witnessReaction and resThreat.witnessReaction.polarity == "negative")
        T.truthy(string.find(resThreat.witnessReaction.text, "back off my brother", 1, true) ~= nil,
            "negative witness reaction warns player: " .. tostring(resThreat.witnessReaction.text))

        -- 2. Physical strain spillover + secret-bite tension in ConvoAtmosphere & ConvoHooks
        local freezingCtx = { cold = true, indoors = false }
        Atmosphere.ApplyToDialogueContext(freezingCtx, {}, nil, { actorId = "npc_cold" })
        T.equal(freezingCtx.physicalStrain, "freezing")
        local strainHooks = Hooks.Select({ actorId = "npc_cold" }, freezingCtx)
        T.equal(strainHooks[1] and strainHooks[1].kind, "physical_strain")

        local bittenNpc = {
            actorId = "npc_bitten",
            displayName = "Clara Vance",
            health = { bitten = true },
        }
        local biteHooks = Hooks.Select(bittenNpc, {})
        T.equal(biteHooks[1] and biteHooks[1].kind, "infection_tension")
        T.truthy(string.find(biteHooks[1].line, "bite", 1, true) ~= nil)

        -- 3. Peer asked about bitten teammate whispers suspicion in SocialInquiry
        local opRes = Inquiry.Evaluate({ actorId = "npc_eli", displayName = "Eli Cole" }, {
            aspect = "opinion",
            targetActorID = "npc_bitten",
            roster = { bittenNpc },
            relationship = { familiarity = 20, approval = 15 },
        })
        T.truthy(opRes.allowed == true)
        T.truthy(string.find(opRes.responseText, "hiding a bandage", 1, true) ~= nil,
            "SocialInquiry opinion includes visible infection suspicion whisper: " .. tostring(opRes.responseText))
    end)

    T.test("convo_hooks_1000_selections_within_performance_budget", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Hooks = require("PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")
        local actor = {
            actorId = "perf_hooks",
            social = {
                memoryBank = {
                    { eventType = "gift", targetKey = "player:local" },
                    { eventType = "medical_aid", targetKey = "player:local" },
                },
            },
        }
        local ctx = {
            playerKey = "player:local",
            worldFacts = {
                { id = "f1", subjectLabel = "a chopper", locationLabel = "Muldraugh", timeLabel = "an hour ago", salience = 80 },
            },
        }
        local t0 = os.clock()
        for i = 1, 1000 do
            Hooks.Select(actor, ctx)
        end
        local elapsedMs = (os.clock() - t0) * 1000
        T.truthy(elapsedMs < 200,
            string.format("1,000 ConvoHooks.Select calls must finish < 200ms (took %.2fms)", elapsedMs))
    end)
end)

T.finish("social_conversation.convo_hooks_and_perf")
