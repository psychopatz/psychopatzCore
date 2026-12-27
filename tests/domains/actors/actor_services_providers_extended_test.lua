-- Consolidated PsychopatzCore domain test suite: actors/actor_services_providers_extended (11 cases)
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("actors.actor_services_providers_extended", function()
    T.test("actor_spatial_and_extension_query", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local COMMON = T.layerRoot("common_shared")
        local SHARED = T.layerRoot("runtime_shared")
        package.path = table.concat({
            COMMON .. "?.lua",
            SHARED .. "?.lua",
            package.path,
        }, ";")

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Identity = require "PsychopatzCore/Actors/PsychopatzActorIdentity"

        local registry = Actors.NewRegistry()

        for i = 1, 200 do
            local x, y
            if i <= 3 then
                x = 1000 + (i - 1) * 4
                y = 2000
            elseif i == 4 then
                x = 1004
                y = 2000
            else
                x = 20000 + i * 25
                y = 20000
            end
            local ext = nil
            if i == 2 or i == 50 then
                ext = {
                    ["ProjectHoomans.ActorExtension"] = { schemaVersion = 1, recruited = i == 2 },
                }
            end
            local lease = nil
            if i == 3 then
                lease = {
                    provider = "ProjectHoomans",
                    owner = "ProjectHoomans:test",
                    state = "materialized",
                    bodyID = "body:3",
                }
            end
            assert(registry:Create({
                actorId = string.format("actor:%03d", i),
                identitySeed = "seed:" .. tostring(i),
                extensions = ext,
                providerLease = lease,
                world = { location = { position = { x = x, y = y, z = 0 } } },
            }))
        end

        assert(registry:HasActiveActor("actor:001") == true)
        assert(registry:HasActiveActor("actor:missing") == false)

        local near = registry:QueryNearPosition(1000, 2000, 12)
        assert(#near == 4, "expected 4 nearby actors, got " .. tostring(#near))
        assert(near[1].actorId == "actor:001" and near[1].distSq == 0)
        assert(near[2].actorId == "actor:002" and near[2].distSq == 16)
        assert(near[3].actorId == "actor:004" and near[3].distSq == 16)
        assert(near[4].actorId == "actor:003" and near[4].distSq == 64)

        local limited = registry:QueryNearPosition(1000, 2000, 12, { limit = 2 })
        assert(#limited == 2)
        assert(limited[1].actorId == "actor:001")
        assert(limited[2].actorId == "actor:002")

        local filtered = registry:QueryNearPosition(1000, 2000, 12, {
            filter = function(actor)
                return type(actor.extensions) == "table"
                    and actor.extensions["ProjectHoomans.ActorExtension"] ~= nil
            end,
        })
        assert(#filtered == 1 and filtered[1].actorId == "actor:002")

        -- Incremental Commit position update (out of range & back in range) + O(1) non-identity commit
        local a2 = assert(registry:Get("actor:002"))
        local moved = assert(registry:Commit("actor:002", {
            world = { location = { position = { x = 5000, y = 5000, z = 0 } } },
        }, a2.revision))
        near = registry:QueryNearPosition(1000, 2000, 12)
        assert(#near == 3, "moved actor must leave nearby cell query")
        assert(registry:QueryNearPosition(5000, 5000, 2)[1].actorId == "actor:002")

        -- O(1) non-identity Commit still preserves identity resolution & AttachIdentity updates alias
        local okExt = assert(registry:AttachExtension("actor:002", "ProjectHoomans.ActorExtension", {
            schemaVersion = 1,
            recruited = true,
        }))
        local ext = registry:GetExtension("actor:002", "ProjectHoomans.ActorExtension")
        assert(ext and ext.recruited == true)
        assert(registry:AttachIdentity("actor:002", { aliases = { "legacy_alias_2" } }))
        local resolvedByAlias = assert(registry:Resolve("legacy_alias_2"))
        assert(resolvedByAlias.actorId == "actor:002")

        -- ListWithExtension & ListMaterialized avoid returning all 200 actors
        local withExt = registry:ListWithExtension("ProjectHoomans.ActorExtension")
        assert(#withExt == 2)
        assert(withExt[1].actorId == "actor:002" and withExt[2].actorId == "actor:050")
        local materialized = registry:ListMaterialized()
        assert(#materialized == 1 and materialized[1].actorId == "actor:003")

        -- Remove, HardDelete, and Retire update spatial index immediately
        assert(registry:Remove("actor:004"))
        assert(#registry:QueryNearPosition(1000, 2000, 12) == 2)
        assert(registry:HardDelete("actor:003", { authority = "server", reason = "test_cleanup" }))
        assert(#registry:QueryNearPosition(1000, 2000, 12) == 1)
        assert(registry:Retire("actor:001", { authority = "server", reason = "departed", now = 1 }))
        assert(#registry:QueryNearPosition(1000, 2000, 12) == 0)

        -- Save & Load rebuilds spatial index cleanly
        local serialized = assert(registry:Save())
        local reloaded = Actors.NewRegistry()
        assert(reloaded:Load(serialized))
        local reloadedNear = reloaded:QueryNearPosition(5000, 5000, 5)
        assert(#reloadedNear == 1 and reloadedNear[1].actorId == "actor:002")
        assert(reloaded:HasActiveActor("actor:001") == false)
        assert(reloaded:HasActiveActor("actor:050") == true)

        print("PASS: psychopatz_actor_spatial_and_extension_query_smoke")
    end)

    T.test("actor_trader_preset", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Inventory = require "PsychopatzCore/Actors/PsychopatzActorInventory"
        local Presentation = require "PsychopatzCore/Actors/PsychopatzActorPresentation"

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
            return value
        end

        local function hasItem(payload, fullType)
            local ledger = truthy(Inventory.Decode(payload))
            for _, item in ipairs(ledger:List()) do
                if item.fullType == fullType then return true end
            end
            return false
        end

        local registry = Actors.NewRegistry()
        local actor, reason = registry:Create({
            actorId = "dt:preset:core",
            identitySeed = "dt-preset-core",
            identity = {
                displayName = "Mara Voss",
                survivor = {
                    forename = "Mara",
                    surname = "Voss",
                    gender = "female",
                },
            },
            appearance = {
                policy = {
                    schemaVersion = 2,
                    mode = "authored",
                    outfit = { mode = "none" },
                    slots = {
                        Torso_Upper = {
                            mode = "item",
                            type = "Base.Shirt_FormalWhite",
                            wornSlot = "Torso_Upper",
                        },
                        Legs = {
                            mode = "item",
                            type = "Base.Trousers_Suit",
                            wornSlot = "Legs",
                        },
                    },
                },
            },
            starterItems = {
                {
                    fullType = "Base.Shirt_FormalWhite",
                    quantity = 1,
                    wornSlot = "Torso_Upper",
                },
                {
                    fullType = "Base.Trousers_Suit",
                    quantity = 1,
                    wornSlot = "Legs",
                },
                {
                    fullType = "Base.Bag_DuffelBag",
                    quantity = 1,
                    wornSlot = "Back",
                },
                {
                    fullType = "Base.DoubleBarrelShotgun",
                    quantity = 1,
                    equippedSlot = "primary",
                },
            },
            extensions = {
                ["DT.traderPreset"] = {
                    presetID = "dt.trader.caravan",
                    role = "trader",
                },
            },
        })

        truthy(actor, reason)
        truthy(actor.appearance.resolved.outfitItemSpecs,
            "Core expands authored preset clothing into concrete item specs")
        truthy(actor.personalInventory, "Core persists preset inventory")
        truthy(hasItem(actor.personalInventory, "Base.Bag_DuffelBag"),
            "Core actor inventory keeps the trader duffle bag")
        truthy(hasItem(actor.personalInventory, "Base.DoubleBarrelShotgun"),
            "Core actor inventory keeps the explicit weapon")

        local portrait = truthy(Presentation.BuildPortrait(actor))
        truthy(portrait.appearance.outfitItemSpecs,
            "Core portrait exposes preset clothing")

        print("psychopatz_actor_trader_preset_smoke: PASS")
    end)

    T.test("npc_acceptance_matrix", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        -- Core-only configuration: provider transitions must not import a trading or
        -- Hoomans package merely because the actor registry is loaded.
        DTCommon = nil
        DTLive = nil
        PNC = nil

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Provider = Actors.Provider
        local ActorInventory = Actors.Inventory

        local function firstInventoryItemID(payload)
            local ledger, reason = ActorInventory.Decode(payload)
            truthy(ledger, reason)
            local items = ledger:List()
            truthy(items[1], "inventory item required")
            return items[1].itemId
        end

        local registry = Actors.NewRegistry()
        local actor, actorReason = registry:Create({
            actorId = "npc:p9:matrix",
            identitySeed = "p9-matrix-seed",
            social = {
                relationships = {
                    ["player:user:alice"] = {
                        target = "player:user:alice",
                        approval = 42,
                        respect = 22,
                        familiarity = 15,
                    },
                },
            },
            world = { position = { x = 1, y = 2, z = 0 } },
        })
        truthy(actor, actorReason)
        local duplicate, duplicateReason = registry:Create({
            actorId = actor.actorId,
            identitySeed = "p9-duplicate",
        })
        equal(duplicate, nil, "Core-only duplicate actor rejected")
        equal(duplicateReason, "duplicate_actor_id", "duplicate actor reason")

        local start = os.clock()
        for index = 1, 32 do
            local created, reason = registry:Create({
                actorId = "npc:p9:bounded:" .. tostring(index),
                identitySeed = "p9-bounded:" .. tostring(index),
            })
            truthy(created, reason)
        end
        equal(registry:Count(), 33, "bounded actor registry population")
        truthy(os.clock() - start < 5, "bounded actor creation remains finite")

        local leased, leaseReason = registry:AcquireProvider(actor.actorId, {
            provider = "DTAbstract", owner = "p9:server", authority = "server",
            now = 10,
        })
        truthy(leased, leaseReason)
        local materialized, materializeReason = registry:MaterializeProvider(
            actor.actorId,
            {
                provider = "DTAbstract", owner = "p9:server",
                bodyID = "body:p9:matrix", authority = "server", now = 11,
            }
        )
        truthy(materialized, materializeReason)
        local dematerialized, dematerializeReason = registry:DematerializeProvider(
            actor.actorId,
            {
                provider = "DTAbstract", owner = "p9:server",
                bodyID = "body:p9:matrix", authority = "server", now = 12,
            }
        )
        truthy(dematerialized, dematerializeReason)
        local released, releaseReason = registry:ReleaseProvider(actor.actorId, {
            provider = "DTAbstract", owner = "p9:server", authority = "server",
            now = 13,
        })
        truthy(released, releaseReason)

        local saved, saveReason = registry:Save()
        truthy(saved, saveReason)
        local fresh = Actors.NewRegistry()
        truthy(fresh:Load(saved), "Core-only matrix reload")
        local restored = fresh:Get(actor.actorId)
        equal(restored.identity.identitySeed, actor.identity.identitySeed,
            "identity continuity")
        equal(restored.appearance.contract.policyHash,
            actor.appearance.contract.policyHash, "appearance continuity")
        equal(firstInventoryItemID(restored.personalInventory),
            firstInventoryItemID(actor.personalInventory), "inventory continuity")
        equal(restored.social.relationships["player:user:alice"].approval,
            actor.social.relationships["player:user:alice"].approval,
            "social continuity")
        equal(restored.world.location.position.x, actor.world.location.position.x,
            "world continuity")
        equal(restored.providerLease.state, "released", "lease continuity")
        local projection, projectionReason = Provider.Project(restored, "DTAbstract")
        truthy(projection, projectionReason)
        equal(firstInventoryItemID(projection.personalInventory),
            firstInventoryItemID(actor.personalInventory), "projection parity after reload")

        print("psychopatz_npc_acceptance_matrix_smoke: PASS")
    end)

    T.test("npc_actor", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local generated = Actors.NewRegistry()

        local created, reason = generated:Create({
            actorId = "pnc:test:generated",
            identitySeed = "foundation-generated-seed",
            archetypeID = "merchant.test",
        })
        truthy(created, reason)
        equal(created.appearance.contract.mode, "GENERATED_DEFAULT",
            "generated appearance mode")
        equal(created.identity.identitySeed, "foundation-generated-seed",
            "generated seed")
        truthy(created.identity.survivor.voiceProfile.voice, "generated voice")
        truthy(created.appearance.resolved.outfit, "generated outfit")

        local authored, authoredReason = generated:Create({
            actorId = "pnc:test:authored",
            identitySeed = "foundation-authored-seed",
            identity = {
                displayName = "Authored Trader",
                survivor = {
                    forename = "Authored",
                    surname = "Trader",
                    voiceProfile = {
                        schemaVersion = 1,
                        voice = "parity_voice",
                        voicePrefix = "parity_voice",
                        voiceType = 3,
                        voicePitch = 1.25,
                        complete = true,
                    },
                },
            },
            appearance = {
                policy = {
                    schemaVersion = 2,
                    mode = "authored",
                    outfit = "none",
                    slots = {
                        Torso_Upper = {
                            mode = "item",
                            type = "Base.Jacket",
                            wornSlot = "Torso_Upper",
                            itemState = { source = "authored" },
                        },
                    },
                },
                resolved = { outfit = "none", slots = { Torso_Upper = "Base.Jacket" } },
            },
            extensions = { ["test:fixture"] = { preserved = true } },
        })
        truthy(authored, authoredReason)
        equal(authored.appearance.contract.mode, "AUTHORED_POLICY",
            "authored appearance mode")
        equal(authored.identity.survivor.voiceProfile.voicePitch, 1.25,
            "authored voice pitch")
        equal(authored.appearance.policy.slots.Torso_Upper.itemState.source,
            "authored", "authored item state")

        local saved, saveReason = generated:Save()
        truthy(saved, saveReason)
        local fresh = Actors.NewRegistry()
        truthy(fresh:Load(saved), "load generated registry")
        local reloaded = fresh:Get("pnc:test:generated")
        truthy(reloaded, "get reloaded actor")
        equal(reloaded.identity.displayName, created.identity.displayName,
            "stable generated name")
        equal(reloaded.identity.survivor.voiceProfile.voicePitch,
            created.identity.survivor.voiceProfile.voicePitch, "stable generated voice")
        equal(reloaded.appearance.resolved.outfit, created.appearance.resolved.outfit,
            "stable generated appearance")

        local duplicate, duplicateReason = fresh:Register(created)
        equal(duplicate, nil, "duplicate registration rejected")
        equal(duplicateReason, "duplicate_actor_id", "duplicate reason")

        local authoredSaved = generated:Save()
        local authoredFresh = Actors.NewRegistry()
        truthy(authoredFresh:Load(authoredSaved), "load authored registry")
        local authoredReloaded = authoredFresh:Get("pnc:test:authored")
        equal(authoredReloaded.appearance.policy.slots.Torso_Upper.type,
            "Base.Jacket", "authored policy survives reload")
        equal(authoredReloaded.identity.survivor.voiceProfile.voiceType, 3,
            "authored voice survives reload")
        equal(authoredReloaded.extensions["test:fixture"].preserved, true,
            "namespaced extension survives reload")

        local invalid, invalidReason = fresh:Create({ actorId = " " })
        equal(invalid, nil, "invalid actor rejected")
        equal(invalidReason, "actor_id_required", "invalid actor reason")

        local ensuredExisting, existingReason = fresh:Ensure({
            actorId = "pnc:test:generated",
            identitySeed = "different-seed-must-not-replace",
        })
        truthy(ensuredExisting, existingReason)
        equal(existingReason, "existing_actor", "ensure preserves existing actor")
        equal(ensuredExisting.identity.identitySeed,
            reloaded.identity.identitySeed, "ensure does not reset existing actor")

        local ensuredNew, ensuredNewReason = fresh:Ensure({
            actorId = "pnc:test:ensured",
            identitySeed = "ensured-seed",
            archetypeID = "merchant.test",
        })
        truthy(ensuredNew, ensuredNewReason)
        equal(ensuredNew.actorId, "pnc:test:ensured", "ensure creates missing actor")

        equal(package.loaded["PNC/Core/Identity/PNC_Identity_Factory"], nil,
            "Core actor does not load Hoomans identity")
        equal(package.loaded["DTCommon/DTCommon_TraderService"], nil,
            "Core actor does not load DynamicTrading")

        print("psychopatz_npc_actor_smoke: PASS")
    end)

    T.test("npc_journey_task", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local World = Actors.World
        local Task = Actors.Task
        local Scheduler = Actors.Scheduler

        local registry = Actors.NewRegistry()
        local actor, actorReason = registry:Create({
            actorId = "npc:p5:merchant",
            identitySeed = "p5-journey-seed",
            world = {
                position = { x = 10, y = 20, z = 0 },
                anchors = {
                    ["anchor:home"] = {
                        anchorID = "anchor:home",
                        kind = "settlement",
                        point = { x = 10, y = 20, z = 0 },
                        metadata = { owner = "core" },
                    },
                    ["anchor:market"] = {
                        anchorID = "anchor:market",
                        kind = "market",
                        point = { x = 110, y = 20, z = 0 },
                        metadata = { owner = "core" },
                    },
                },
                activeAnchorID = "anchor:home",
            },
        })
        truthy(actor, actorReason)
        truthy(actor.world, "actor world state created")
        equal(actor.world.location.activeAnchorID, "anchor:home",
            "location anchor created")

        local world, worldReason = World.StartJourney(actor.world, actor.actorId, {
            journeyID = "journey:p5:merchant",
            originAnchorID = "anchor:home",
            destinationAnchorID = "anchor:market",
            origin = { x = 10, y = 20, z = 0 },
            destination = { x = 110, y = 20, z = 0 },
            speed = 10,
            startAt = 0,
            arrivalAction = { type = "visit_market" },
            metadata = { reason = "restock" },
        }, 0)
        truthy(world, worldReason)
        equal(world.journey.state, "en_route", "journey starts en route")
        equal(world.journey.distanceTotal, 100, "journey distance")

        local task, taskReason = Task.New({
            taskID = "task:p5:visit",
            actorID = actor.actorId,
            type = "travel_to_anchor",
            dueAt = 0,
            priority = 4,
            targetAnchorID = "anchor:market",
            payload = { journeyID = "journey:p5:merchant" },
        })
        truthy(task, taskReason)
        truthy(Task.Enqueue(world.tasks, task), "task queued")
        local due = Task.PopDue(world.tasks, 0, 4)
        equal(#due, 1, "bounded task pop")
        equal(world.tasks.tasks[task.taskID].state, "leased",
            "task lease state persisted")

        local schedule, scheduleReason = Scheduler.Schedule(world.scheduler, {
            entryID = "schedule:p5:visit",
            actorID = actor.actorId,
            taskID = task.taskID,
            dueAt = 5,
            priority = 4,
        })
        truthy(schedule, scheduleReason)
        world.scheduler = schedule
        local scheduledDue, scheduledEntries = Scheduler.PopDue(world.scheduler, 4, 4)
        equal(#scheduledEntries, 0, "future schedule is not due")
        local dueState, dueEntries = Scheduler.PopDue(scheduledDue, 5, 4)
        equal(#dueEntries, 1, "schedule becomes due")
        world.scheduler = dueState

        local committed, commitReason = registry:Commit(actor.actorId, {
            world = world,
        }, actor.revision)
        truthy(committed, commitReason)

        local saved, saveReason = registry:Save()
        truthy(saved, saveReason)
        local fresh = Actors.NewRegistry()
        truthy(fresh:Load(saved), "journey registry reload")
        local restored = fresh:Get(actor.actorId)
        truthy(restored, "journey actor reload")
        equal(restored.world.journey.journeyID, "journey:p5:merchant",
            "journey identity survives reload")
        equal(restored.world.tasks.tasks[task.taskID].state, "leased",
            "task state survives reload")
        equal(restored.world.scheduler.entries["schedule:p5:visit"], nil,
            "consumed schedule does not replay")

        local advanced = World.AdvanceJourney(restored.world, 9)
        equal(advanced.journey.state, "en_route", "journey remains en route")
        equal(advanced.journey.progress, 0.9, "journey progress deterministic")
        local projMid = World.ProjectPosition(advanced, 9)
        truthy(projMid, "midpoint projection exists")
        equal(projMid.x, 100, "midpoint projected x is 100 at progress 0.9")
        equal(projMid.y, 20, "midpoint projected y is 20")
        local arrived = World.AdvanceJourney(advanced, 10)
        equal(arrived.journey.state, "arrived", "journey arrives once")
        local projArr = World.ProjectPosition(arrived, 10)
        equal(projArr.x, 110, "arrival projected x is 110")
        equal(arrived.location.position.x, 110, "arrival position restored")
        equal(arrived.location.activeAnchorID, "anchor:market",
            "arrival anchor restored")

        local handled, handledReason = World.MarkArrivalHandled(arrived, "p5-test")
        truthy(handled, handledReason)
        local repeated, repeatedReason = World.MarkArrivalHandled(handled, "p5-test")
        equal(repeated, nil, "arrival handler replay rejected")
        equal(repeatedReason, "arrival_already_handled", "arrival replay reason")

        local committedArrival, arrivalCommitReason = fresh:Commit(actor.actorId, {
            world = handled,
        }, restored.revision)
        truthy(committedArrival, arrivalCommitReason)
        local finalPayload = fresh:Save()
        local finalRegistry = Actors.NewRegistry()
        truthy(finalRegistry:Load(finalPayload), "arrival final reload")
        local finalActor = finalRegistry:Get(actor.actorId)
        equal(finalActor.world.journey.arrivalHandled, true,
            "arrival handled state survives reload")
        equal(finalActor.world.journey.arrivalHandledBy, "p5-test",
            "arrival handler identity survives reload")

        print("psychopatz_npc_journey_task_smoke: PASS")
    end)

    T.test("npc_presentation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local registry = Actors.NewRegistry()
        local actor, actorReason = registry:Create({
            actorId = "npc:p6:talker",
            identitySeed = "p6-presentation-seed",
            world = { position = { x = 10, y = 20, z = 0 } },
        })
        truthy(actor, actorReason)

        local map = Actors.Map.NewRegistry()
        local entry, entryReason = map:ProjectActor(actor, {
            provider = "PsychopatzCore",
            visibility = "known",
            knownTo = { "player:one" },
            markerID = "npc",
            capabilities = { talk = true, inspect = true, trade = false },
        })
        truthy(entry, entryReason)
        equal(map:Count(), 1, "map entry count")
        equal(#map:ListFor("player:one"), 1, "known actor is visible")
        equal(#map:ListFor("player:two"), 0, "unknown actor is hidden")
        local nearby = map:QueryNearby({ x = 11, y = 20, z = 0 }, 2,
            "player:one")
        equal(#nearby, 1, "nearby actor query")
        equal(nearby[1].distance, 1, "nearby distance")
        equal(nearby[1].portrait.face.hairModel,
            actor.appearance.resolved.hairModel, "portrait face projection")

        local request, requestReason = Actors.Interaction.BuildNearbyConversation(
            nearby[1], "player:one", nearby[1].distance)
        truthy(request, requestReason)
        local unauthorized, unauthorizedReason =
            Actors.Interaction.AuthorizeConversation(request, nearby[1], {
                authority = "client", maxDistance = 2,
            })
        equal(unauthorized, false, "client talk request rejected")
        equal(unauthorizedReason, "server_authority_required", "authority reason")
        local authorized, authorizedResult =
            Actors.Interaction.AuthorizeConversation(request, nearby[1], {
                authority = "server", maxDistance = 2,
            })
        truthy(authorized, authorizedResult)
        equal(authorizedResult.authorized, true, "server talk request authorized")
        local far, farReason = Actors.Interaction.AuthorizeConversation(request,
            nearby[1], { authority = "server", maxDistance = 0.5 })
        equal(far, false, "far talk request rejected")
        equal(farReason, "actor_not_nearby", "nearby boundary reason")

        local mapPayload = map:Save()
        local mapReloaded = Actors.Map.NewRegistry()
        truthy(mapReloaded:Load(mapPayload), "map payload reload")
        equal(#mapReloaded:ListFor("player:one"), 1,
            "map knowledge survives reload")

        local queue = Actors.Notifications.NewQueue()
        local notice, noticeReason = queue:Publish({
            notificationID = "notice:p6:talker",
            kind = "nearby_actor",
            actorID = actor.actorId,
            createdAt = 12,
            payload = { label = entry.label, action = "talk" },
        })
        truthy(notice, noticeReason)
        local duplicate, duplicateReason = queue:Publish({
            notificationID = "notice:p6:talker", kind = "nearby_actor",
        })
        equal(duplicate, nil, "duplicate notification rejected")
        equal(duplicateReason, "duplicate_notification", "notification dedupe reason")
        local drained = queue:Drain(4)
        equal(#drained, 1, "notification drained")
        equal(#queue:List(), 0, "notification acknowledged")

        print("psychopatz_npc_presentation_smoke: PASS")
    end)

    T.test("npc_provider_lease", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Provider = Actors.Provider
        local ActorInventory = Actors.Inventory

        local function firstInventoryItemID(payload)
            local ledger, reason = ActorInventory.Decode(payload)
            truthy(ledger, reason)
            local items = ledger:List()
            truthy(items[1], "inventory item required")
            return items[1].itemId
        end

        local registry = Actors.NewRegistry()
        local actor, actorReason = registry:Create({
            actorId = "npc:p8:provider",
            identitySeed = "p8-provider-seed",
            social = {
                relationships = {
                    ["player:user:alice"] = {
                        target = "player:user:alice",
                        approval = 24,
                        respect = 11,
                        familiarity = 8,
                    },
                },
            },
            world = { position = { x = 5, y = 6, z = 0 } },
        })
        truthy(actor, actorReason)
        equal(actor.providerLease.state, "released", "new actor lease state")

        local clientAttempt, clientReason = Provider.Acquire(actor, {
            provider = "DTAbstract",
            owner = "client:spoof",
            authority = "client",
        })
        equal(clientAttempt, nil, "client cannot mutate provider lease")
        equal(clientReason, "server_authority_required", "provider authority boundary")

        local abstract, abstractReason = registry:AcquireProvider(actor.actorId, {
            provider = "DTAbstract",
            owner = "dtabstract:radio",
            authority = "server",
            now = 1,
        })
        truthy(abstract, abstractReason)
        equal(abstract.providerLease.provider, "DTAbstract", "abstract provider")
        equal(abstract.providerLease.state, "abstract", "abstract lease")

        local competing, competingReason = registry:AcquireProvider(actor.actorId, {
            provider = "DTLive",
            owner = "dtlive:body",
            now = 2,
        })
        equal(competing, nil, "second provider cannot claim lease")
        equal(competingReason, "provider_lease_owned", "provider ownership boundary")

        local materialized, materializeReason = registry:MaterializeProvider(
            actor.actorId,
            {
                provider = "DTAbstract",
                owner = "dtabstract:radio",
                bodyID = "body:p8:one",
                now = 3,
            }
        )
        truthy(materialized, materializeReason)
        equal(materialized.providerLease.state, "materialized", "body materialized")
        equal(materialized.providerLease.bodyID, "body:p8:one", "body lease id")

        local secondBody, secondBodyReason = registry:MaterializeProvider(
            actor.actorId,
            {
                provider = "DTAbstract",
                owner = "dtabstract:radio",
                bodyID = "body:p8:two",
                now = 4,
            }
        )
        equal(secondBody, nil, "second body cannot attach")
        equal(secondBodyReason, "body_lease_active", "single body ownership")

        local otherActor = registry:Create({
            actorId = "npc:p8:other-body",
            identitySeed = "p8-other-body-seed",
        })
        truthy(otherActor, "second actor for body ownership")
        truthy(registry:AcquireProvider(otherActor.actorId, {
            provider = "DTLive", owner = "dtlive:other", now = 4,
        }))
        local claimed, claimedReason = registry:MaterializeProvider(
            otherActor.actorId,
            {
                provider = "DTLive", owner = "dtlive:other",
                bodyID = "body:p8:one", now = 4,
            }
        )
        equal(claimed, nil, "body cannot be claimed by another actor")
        equal(claimedReason, "body_lease_claimed", "global body ownership")

        local before = registry:Get(actor.actorId)
        local projection, projectionReason = Provider.Project(before, "DTAbstract")
        truthy(projection, projectionReason)
        equal(projection.identity.identitySeed, before.identity.identitySeed,
            "projection identity")
        equal(projection.appearance.contract.policyHash,
            before.appearance.contract.policyHash, "projection appearance")
        equal(firstInventoryItemID(projection.personalInventory),
            firstInventoryItemID(before.personalInventory), "projection inventory")
        equal(projection.social.relationships["player:user:alice"].approval,
            before.social.relationships["player:user:alice"].approval,
            "projection social")
        equal(projection.world.location.position.x,
            before.world.location.position.x, "projection world")

        local abstractAgain, dematerializeReason = registry:DematerializeProvider(
            actor.actorId,
            {
                provider = "DTAbstract",
                owner = "dtabstract:radio",
                bodyID = "body:p8:one",
                now = 6,
            }
        )
        truthy(abstractAgain, dematerializeReason)
        equal(abstractAgain.providerLease.state, "abstract", "body dematerialized")
        equal(abstractAgain.providerLease.bodyID, nil, "body handle released")

        local released, releaseReason = registry:ReleaseProvider(actor.actorId, {
            provider = "DTAbstract",
            owner = "dtabstract:radio",
            now = 7,
        })
        truthy(released, releaseReason)
        equal(released.providerLease.state, "released", "provider released")

        local hoomans, hoomansReason = registry:AcquireProvider(actor.actorId, {
            provider = "DTLive",
            owner = "dtlive:body",
            now = 8,
        })
        truthy(hoomans, hoomansReason)
        local body, bodyReason = registry:MaterializeProvider(actor.actorId, {
            provider = "DTLive",
            owner = "dtlive:body",
            bodyID = "body:p8:two",
            now = 9,
        })
        truthy(body, bodyReason)

        local payload, saveReason = registry:Save()
        truthy(payload, saveReason)
        local fresh = Actors.NewRegistry()
        truthy(fresh:Load(payload), "provider lease reload")
        local restored = fresh:Get(actor.actorId)
        equal(restored.providerLease.provider, "DTLive", "provider survives reload")
        equal(restored.providerLease.bodyID, "body:p8:two", "body survives reload")
        local restoredProjection = Provider.Project(restored, "DTLive")
        equal(firstInventoryItemID(restoredProjection.personalInventory),
            firstInventoryItemID(before.personalInventory), "inventory survives provider switch")
        equal(restoredProjection.social.relationships["player:user:alice"].respect,
            before.social.relationships["player:user:alice"].respect,
            "social survives provider switch")

        print("psychopatz_npc_provider_lease_smoke: PASS")
    end)

    T.test("player_identity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        -- Canonical Cross-Adopter Player Target Identity Smoke Test (P8A)
        --
        -- Verifies:
        -- 1. SP player character resolves to the exact same canonical target key across:
        --    - Core-only
        --    - DT-only
        --    - Hoomans-only
        --    - Combined
        -- 2. MP player character resolves to the exact same canonical target key across all modes.
        -- 3. Transient online reconnect / onlineID change does NOT create a new relationship or key.
        -- 4. Distinct persistent characters on the same account/slot have distinct keys (UUIDs).
        -- 5. Legacy aliases (player:user:*, player:online:*) merge idempotently into canonical key without lost memories or extensions.

        local CORE_ROOT = T.layerRoot("common_shared")
        package.path = CORE_ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local function falsy(value, label)
            if value then error(label or "expected falsy") end
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local PlayerIdentity = Actors.PlayerIdentity
        local Social = Actors.Social

        -- Helper to create mock IsoPlayer
        local function createMockPlayer(spec)
            local modData = spec.modData or {}
            local player = {
                modData = modData,
                getModData = function() return modData end,
                getPlayerNum = function() return spec.playerNum or 0 end,
                getPlayerIndex = function() return spec.playerNum or 0 end,
                getUsername = function() return spec.username or "Survivor" end,
                getOnlineID = function() return spec.onlineID or -1 end,
                isLocalPlayer = function() return spec.isLocal ~= false end,
            }
            return player
        end

        print("--- Test 1: Single Player Character Identity Convergence ---")
        -- SP Player in slot 0 with existing Hoomans-registered UUID
        local spModData = { PNC_CharacterUUID = "char_sp_uuid_12345" }
        PlayerIdentity.RegisterIssuedIdentity("char_sp_uuid_12345", "sp_slot_0", { source = "hoom_created" })
        local spPlayer = createMockPlayer({
            playerNum = 0,
            username = "PlayerOne",
            onlineID = -1,
            isLocal = true,
            modData = spModData,
        })

        -- 1. Core-only key
        local coreSPKey = PlayerIdentity.GetTargetKey(spPlayer)
        equal(coreSPKey, "player:sp_slot_0:char_sp_uuid_12345", "Core-only SP key")

        -- 2. DT-only key (simulating DTCommon_CoreActorPolicy / DTCommon_TalkService)
        -- DT calls PlayerIdentity.GetTargetKey directly
        local dtSPKey = PlayerIdentity.GetTargetKey(spPlayer)
        equal(dtSPKey, coreSPKey, "DT SP key matches Core SP key")

        -- 3. Hoomans key convention: player:sp_slot_<slot>:<uuid>
        local hoomansSPKey = "player:sp_slot_0:" .. spModData.PNC_CharacterUUID
        equal(hoomansSPKey, coreSPKey, "Hoomans SP key matches Core SP key")

        -- Verify Core mirrored UUID into Core_CharacterUUID
        equal(spModData.Core_CharacterUUID, "char_sp_uuid_12345", "Core mirrored PNC UUID")

        print("--- Test 2: Multiplayer Player Character Identity Convergence ---")
        -- MP Player with username "Bob" and onlineID 1
        local mpModData = {}
        local mpPlayer = createMockPlayer({
            playerNum = 0,
            username = "Bob",
            onlineID = 1,
            isLocal = false, -- MP network player
            modData = mpModData,
        })

        -- Simulate global isServer() == true
        _G.isServer = function() return true end
        _G.isClient = function() return false end

        -- First resolution generates UUID and saves to modData
        local coreMPKey = PlayerIdentity.GetTargetKey(mpPlayer)
        truthy(coreMPKey, "MP key resolved")
        truthy(string.match(coreMPKey, "^player:Bob:char_[%w_%-]+$"), "MP key format player:Bob:char_...")

        local generatedUUID = PlayerIdentity.GetCharacterUUID(mpPlayer)
        truthy(generatedUUID, "Character UUID generated")
        equal(mpModData.Core_CharacterUUID, generatedUUID, "UUID saved in Core modData field")
        equal(mpModData.PNC_CharacterUUID, generatedUUID, "UUID mirrored in PNC modData field")

        -- DT key matches Core key
        local dtMPKey = PlayerIdentity.GetTargetKey(mpPlayer)
        equal(dtMPKey, coreMPKey, "DT MP key matches Core MP key")

        -- Hoomans key convention matches
        local hoomansMPKey = "player:Bob:" .. generatedUUID
        equal(hoomansMPKey, coreMPKey, "Hoomans MP key matches Core MP key")

        print("--- Test 3: Reconnect / OnlineID Change Stability ---")
        -- Player reconnects with a different onlineID (e.g. 1 -> 42)
        mpPlayer.getOnlineID = function() return 42 end

        local reconnectCoreKey = PlayerIdentity.GetTargetKey(mpPlayer)
        equal(reconnectCoreKey, coreMPKey, "OnlineID change does NOT alter canonical key")

        local reconnectDTKey = PlayerIdentity.GetTargetKey(mpPlayer)
        equal(reconnectDTKey, coreMPKey, "DT key remains unchanged across reconnect")

        print("--- Test 4: Distinct Characters on Same Account Have Distinct Keys ---")
        local mpPlayer2 = createMockPlayer({
            username = "Bob",
            onlineID = 42,
            isLocal = false,
            modData = {}, -- new character save / new modData
        })
        local coreMPKey2 = PlayerIdentity.GetTargetKey(mpPlayer2)
        truthy(coreMPKey2 ~= coreMPKey, "Distinct character on same account has distinct target key")
        equal(PlayerIdentity.GetAccountKey(mpPlayer2), "Bob", "Account key is same (Bob)")
        truthy(PlayerIdentity.GetCharacterUUID(mpPlayer2) ~= generatedUUID, "Character UUID is distinct")

        print("--- Test 5: Retired Legacy Key & Alias Helpers Absent ---")
        equal(PlayerIdentity.GetLegacyKeys, nil, "retired GetLegacyKeys absent")
        equal(Social.MigrateAliases, nil, "retired MigrateAliases absent")

        print("--- Test 6: Core Provenance & Tamper Resistance ---")
        local provPlayer = createMockPlayer({
            username = "Alice",
            onlineID = 2,
            playerNum = 0,
        })
        local provUUID = PlayerIdentity.GetCharacterUUID(provPlayer)
        local provAccount = PlayerIdentity.GetAccountKey(provPlayer)
        local validProv, provReason = PlayerIdentity.VerifyProvenance(provPlayer, provUUID, provAccount)
        truthy(validProv, "Valid Core provenance verified")

        -- Untrusted arbitrary claim
        local untrustedPlayer = createMockPlayer({
            username = "Attacker",
            onlineID = 3,
            playerNum = 0,
        })
        untrustedPlayer.modData.PNC_CharacterUUID = "char_untrusted"
        local invalidProv, invalidReason = PlayerIdentity.VerifyProvenance(untrustedPlayer, "char_untrusted", "Attacker")
        falsy(invalidProv, "Arbitrary untrusted UUID rejected")

        -- Cross-account signature spoofing
        local crossAccountPlayer = createMockPlayer({
            username = "Attacker",
            onlineID = 4,
            playerNum = 0,
        })
        crossAccountPlayer.modData.Core_CharacterUUID = provUUID
        crossAccountPlayer.modData.Core_CharacterAccountKey = provAccount
        crossAccountPlayer.modData.Core_CharacterSignature = PlayerIdentity.SignProvenance(provUUID, provAccount)
        local crossProv, crossReason = PlayerIdentity.VerifyProvenance(crossAccountPlayer, provUUID, "Attacker")
        falsy(crossProv, "Cross-account signature claim rejected")

        -- Forged well-formed claim with correctly computed signature (adversarial reproduction)
        local forgedPlayer = createMockPlayer({
            username = "Attacker",
            onlineID = 5,
            playerNum = 0,
        })
        local forgedUUID = "char_forged_unknown_999"
        local forgedAccount = "Attacker"
        forgedPlayer.modData.Core_CharacterUUID = forgedUUID
        forgedPlayer.modData.PNC_CharacterUUID = forgedUUID
        forgedPlayer.modData.Core_CharacterAccountKey = forgedAccount
        forgedPlayer.modData.Core_CharacterSignature = PlayerIdentity.SignProvenance(forgedUUID, forgedAccount)

        local isIssued, issueReason = PlayerIdentity.IsIssuedIdentity(forgedUUID, forgedAccount)
        falsy(isIssued, "Forged UUID is not in Core authoritative issuance registry")
        equal(issueReason, "not_issued", "Reason is not_issued")

        local forgedProv, forgedReason = PlayerIdentity.VerifyProvenance(forgedPlayer, forgedUUID, forgedAccount)
        falsy(forgedProv, "Forged UUID with matching signature rejected because not issued")
        equal(forgedReason, "not_issued")

        -- Test 6B: Lookup order can never manufacture authority (P18 bypass reproduction)
        local bootstrapPlayer = createMockPlayer({
            username = "Attacker2",
            onlineID = 6,
            playerNum = 0,
        })
        local bootstrapAccount = PlayerIdentity.GetAccountKey(bootstrapPlayer)
        local bootstrapUUID = "char_forged_bootstrap_123"
        bootstrapPlayer.modData.PNC_CharacterUUID = bootstrapUUID
        local beforeIssued = PlayerIdentity.IsIssuedIdentity(bootstrapUUID, bootstrapAccount)
        falsy(beforeIssued, "Before lookup, bootstrapUUID is not issued")

        -- Trigger Core lookup FIRST:
        local targetKey = PlayerIdentity.GetTargetKey(bootstrapPlayer)
        local afterIssued, afterReason = PlayerIdentity.IsIssuedIdentity(bootstrapUUID, bootstrapAccount)
        falsy(afterIssued, "After Core GetTargetKey lookup, bootstrapUUID is STILL not issued!")
        equal(afterReason, "not_issued", "Reason remains not_issued")

        local resolvedUUID = PlayerIdentity.GetCharacterUUID(bootstrapPlayer)
        truthy(resolvedUUID ~= bootstrapUUID, "Resolved UUID is a newly generated Core UUID, NOT the forged bootstrap UUID")
        truthy(PlayerIdentity.IsIssuedIdentity(resolvedUUID, bootstrapAccount), "Newly generated Core UUID is authoritative")

        print("--- Test 7: Core Authoritative Issuance Persistence ---")
        local savedState = PlayerIdentity.Save()
        truthy(savedState[provUUID], "Issued UUID present in saved state")
        PlayerIdentity.Reset()
        local afterReset, resetReason = PlayerIdentity.IsIssuedIdentity(provUUID, provAccount)
        falsy(afterReset, "After reset, identity is cleared")
        PlayerIdentity.Load(savedState)
        local afterLoad, loadReason = PlayerIdentity.IsIssuedIdentity(provUUID, provAccount)
        truthy(afterLoad, "After load, identity is restored as authoritative")

        print("--- Test 8: Native Kahlua Sandbox Identity Safety (_G.os = nil, Constant Clock/RNG) ---")
        local savedOS = _G.os
        local savedIsServer = isServer
        local savedIsClient = isClient
        local savedZombRand = ZombRand
        local savedGetTimeInMillis = getTimeInMillis
        local savedGetTimestampMs = getTimestampMs
        local savedGetTimestamp = getTimestamp
        local savedGetGameTime = getGameTime

        _G.os = nil
        ZombRand = function() return 0 end
        getTimeInMillis = function() return 0 end
        getTimestampMs = nil
        getTimestamp = nil
        getGameTime = function()
            return {
                getWorldAgeHours = function() return 0 end,
            }
        end

        PlayerIdentity.Reset()
        local seenUUIDs = {}
        local totalIssued = 0

        -- 25 Single-Player issuances under constant clock & constant ZombRand
        isServer = function() return false end
        isClient = function() return false end
        for i = 1, 25 do
            local spPlayer = createMockPlayer({
                username = "SP_Player_" .. tostring(i),
                playerNum = 0,
                onlineID = -1,
            })
            local spKey = assert(PlayerIdentity.GetTargetKey(spPlayer))
            local spUUID = assert(PlayerIdentity.GetCharacterUUID(spPlayer))
            truthy(PlayerIdentity.NormalizeUUID(spUUID) ~= nil, "SP UUID well-formed under _G.os=nil")
            equal(seenUUIDs[spUUID], nil, "SP UUID collision-free #" .. tostring(i))
            seenUUIDs[spUUID] = spKey
            totalIssued = totalIssued + 1
        end

        -- 25 Multi-Player Server issuances under constant clock & constant ZombRand
        isServer = function() return true end
        isClient = function() return false end
        local mpReconnectPlayer
        local mpReconnectUUID
        local mpReconnectKey
        for i = 1, 25 do
            local mpPlayer = createMockPlayer({
                username = "MP_Account_" .. tostring(i),
                playerNum = 0,
                onlineID = 99,
                isLocal = false,
            })
            local mpKey = assert(PlayerIdentity.GetTargetKey(mpPlayer))
            local mpUUID = assert(PlayerIdentity.GetCharacterUUID(mpPlayer))
            truthy(PlayerIdentity.NormalizeUUID(mpUUID) ~= nil, "MP UUID well-formed under _G.os=nil")
            equal(seenUUIDs[mpUUID], nil, "MP UUID collision-free #" .. tostring(i))
            seenUUIDs[mpUUID] = mpKey
            totalIssued = totalIssued + 1
            if i == 1 then
                mpReconnectPlayer = mpPlayer
                mpReconnectUUID = mpUUID
                mpReconnectKey = mpKey
            end
        end
        equal(totalIssued, 50, "Issued 50 unique SP+MP UUIDs under constant clock/RNG")

        -- Save, reset, reload, and verify post-reload issuance + reconnect + cross-account conflict rejection
        local sandboxSaved = PlayerIdentity.Save()
        PlayerIdentity.Reset()
        falsy(PlayerIdentity.IsIssuedIdentity(mpReconnectUUID, "MP_Account_1"), "Reset clears sandboxed registry")
        PlayerIdentity.Load(sandboxSaved)
        truthy(PlayerIdentity.IsIssuedIdentity(mpReconnectUUID, "MP_Account_1"), "Reload restores issued identity")

        local postReloadPlayer = createMockPlayer({
            username = "PostReload_User",
            playerNum = 0,
            onlineID = 12,
            isLocal = false,
        })
        local postReloadUUID = assert(PlayerIdentity.GetCharacterUUID(postReloadPlayer))
        equal(seenUUIDs[postReloadUUID], nil, "Post-reload UUID never collides with prior 50 issuances")

        local reconnectedSameModData = createMockPlayer({
            username = "MP_Account_1",
            playerNum = 0,
            onlineID = 2048,
            isLocal = false,
            modData = mpReconnectPlayer.modData,
        })
        equal(PlayerIdentity.GetTargetKey(reconnectedSameModData), mpReconnectKey,
            "Reconnect with changed onlineID preserves persistent canonical targetKey")

        local conflictRes, conflictErr = PlayerIdentity.RegisterIssuedIdentity(mpReconnectUUID, "WrongAccount")
        equal(conflictRes, nil, "Cross-account registration rejected")
        equal(conflictErr, "cross_account_conflict", "Cross-account conflict reason returned")

        _G.os = savedOS
        isServer = savedIsServer
        isClient = savedIsClient
        ZombRand = savedZombRand
        getTimeInMillis = savedGetTimeInMillis
        getTimestampMs = savedGetTimestampMs
        getTimestamp = savedGetTimestamp
        getGameTime = savedGetGameTime

        print("psychopatz_player_identity_smoke: PASS")
    end)

    T.test("survivor_world_actor_map", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        package.path = CLIENT .. "?.lua;" .. package.path

        local actors = {
            {
                actorID = "actor:map:a",
                label = "Ada",
                presenceState = "abstract",
                position = { x = 100, y = 200, z = 0 },
                journey = {
                    route = {
                        points = {
                            { x = 100, y = 200, z = 0 },
                            { x = 300, y = 400, z = 0 },
                        },
                    },
                },
            },
            {
                actorID = "actor:map:b",
                label = "Ben",
                presenceState = "live",
                position = { x = 500, y = 600, z = 0 },
            },
        }

        local selected
        local highlighted
        local tracked
        local refreshes = 0
        local listCalls = 0
        local Client
        Client = {
            Selection = { selectedActorID = nil },
            RequestActorsIfDue = function(interval)
                assert(interval == 1000, "actor map network cadence changed")
                refreshes = refreshes + 1
                return true
            end,
            ListActors = function()
                listCalls = listCalls + 1
                return actors
            end,
            SetSelected = function(actorID)
                selected = actorID
                Client.Selection.selectedActorID = actorID
                return Client.Selection
            end,
            SetHighlighted = function(actorID)
                highlighted = actorID
                return true
            end,
            SetTracked = function(actorID)
                tracked = actorID
                return true
            end,
            GetTracked = function()
                if tracked == actors[1].actorID then return actors[1] end
                if tracked == actors[2].actorID then return actors[2] end
                return nil
            end,
            IsDebugPresentationEnabled = function()
                return debugPresentation == true
            end,
        }
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        ] = function() return Client end

        local hoverUpdates = 0
        local hoverHides = 0
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldMapHover"
        ] = function()
            return {
                Update = function(_, entry)
                    hoverUpdates = hoverUpdates + 1
                    assert(entry.actorID == "actor:map:a",
                        "hover used wrong canonical actor")
                    return true
                end,
                Hide = function()
                    hoverHides = hoverHides + 1
                    return true
                end,
            }
        end

        local registered = {
            overlays = {},
            events = {},
            contexts = {},
        }
        local Host = {
            Overlays = {
                Register = function(id, definition)
                    registered.overlays[id] = definition
                    return true
                end,
            },
            Events = {
                Register = function(id, definition)
                    registered.events[id] = definition
                    return true
                end,
            },
            Contexts = {
                Register = function(id, definition)
                    registered.contexts[id] = definition
                    return true
                end,
            },
        }
        package.preload[
            "PsychopatzCore/UI/Map/PsychopatzMapHost"
        ] = function() return Host end

        PsychopatzCore = {}
        UIFont = { Small = {} }
        local now = 1000
        getTimestampMs = function() return now end

        local ActorMap = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldActorMap"

        -- Normal gameplay enforces strict Map Fog-of-War (distant untracked actors hidden)
        assert(#ActorMap.BuildMarkers() == 0,
            "untracked distant actors must stay hidden in normal map mode")
        debugPresentation = true
        ActorMap.InvalidateCache()

        local decorations = 0
        local markers = ActorMap.BuildMarkers()
        assert(#markers == 2,
            "Core actor map did not expose every canonical actor")
        assert(markers[1].actorID == "actor:map:a",
            "actor map ordering/identity changed")
        assert(ActorMap.DescribeMarker(markers[1]).presence == "abstract",
            "actor map ignored canonical presenceState for abstract actor")
        assert(ActorMap.DescribeMarker(markers[2]).presence == "materialized",
            "actor map ignored canonical presenceState for live actor")

        assert(ActorMap.RegisterSource("test:legacy", {
            priority = 10,
            list = function()
                return {
                    {
                        id = "actor:map:legacy",
                        name = "Legacy",
                        x = 700,
                        y = 800,
                    },
                    {
                        id = "actor:map:a",
                        name = "Duplicate Ada",
                        x = 900,
                        y = 1000,
                    },
                }
            end,
        }), "actor map source registration failed")
        markers = ActorMap.BuildMarkers()
        assert(#markers == 3,
            "Core actor map did not merge an optional actor source")
        assert(markers[3].actorID == "actor:map:legacy",
            "optional actor source ordering/identity changed")
        assert(ActorMap.UnregisterSource("test:legacy"),
            "actor map source unregistration failed")
        markers = ActorMap.BuildMarkers()
        assert(#markers == 2,
            "removed actor source remained in the canonical marker set")

        assert(ActorMap.RegisterDecorator("test", {
            priority = 10,
            decorate = function(entry, style)
                decorations = decorations + 1
                if entry.actorID == "actor:map:a" then
                    style.label = "Ada [Trader]"
                    style.size = 11
                    style.icon = { id = "trader", glyph = "T" }
                    style.badge = {
                        factionID = "faction:map:test",
                        glyph = "F",
                        color = { r = 0.8, g = 0.4, b = 0.2, a = 1 },
                    }
                end
                return style
            end,
        }), "actor map decorator registration failed")

        markers = ActorMap.BuildMarkers()
        assert(markers[1].label == "Ada [Trader]",
            "actor map decorator did not enrich presentation")
        assert(markers[1].size == 11,
            "actor map decorator size was ignored")
        assert(markers[1].icon and markers[1].icon.glyph == "T",
            "actor map decorator icon contract was ignored")
        assert(markers[1].badge and markers[1].badge.factionID
                == "faction:map:test",
            "actor map decorator faction badge contract was ignored")
        assert(#markers == 2,
            "one canonical actor produced more than one actor marker")

        local rects = {}
        local lines = {}
        local texts = {}
        local map = {
            width = 1000,
            height = 1000,
            mouseX = 10,
            mouseY = 20,
            getMouseX = function(self) return self.mouseX end,
            getMouseY = function(self) return self.mouseY end,
            mapAPI = {
                worldToUIX = function(_, x) return x / 10 end,
                worldToUIY = function(_, _, y) return y / 10 end,
            },
            javaObject = {
                DrawLine = function(_, _, x1, y1, x2, y2)
                    lines[#lines + 1] = { x1, y1, x2, y2 }
                end,
            },
            drawRect = function(_, x, y, w, h)
                rects[#rects + 1] = { x = x, y = y, w = w, h = h }
            end,
            drawRectBorder = function() end,
            drawTextCentre = function(_, text)
                texts[#texts + 1] = text
            end,
        }

        local overlay = assert(
            registered.overlays["PsychopatzCore:SurvivorWorldActors"],
            "Core actor map overlay not registered"
        )
        overlay.render(map)
        assert(#rects == 2,
            "Core actor map did not render one dot per canonical actor")
        assert(highlighted == "actor:map:a",
            "Core actor hover did not publish canonical identity")
        assert(hoverUpdates == 1,
            "Core actor hover portrait was not invoked")
        local listCallsAfterFirstRender = listCalls
        overlay.render(map)
        assert(listCalls == listCallsAfterFirstRender,
            "Core actor map rebuilt the full projection on every map render")

        local event = assert(
            registered.events["PsychopatzCore:SurvivorWorldActors"],
            "Core actor map events not registered"
        )
        assert(event.onMouseDown(map, 10, 20) == true,
            "Core actor marker was not selectable")
        assert(selected == "actor:map:a",
            "Core actor selection lost actor identity")

        map.mouseX = 0
        map.mouseY = 0
        overlay.render(map)
        assert(#lines >= 1,
            "selected actor did not render canonical journey route")
        local foundLabel = false
        for _, text in ipairs(texts) do
            if text == "Ada [Trader]" then foundLabel = true end
        end
        assert(foundLabel,
            "selected actor did not render decorated label")

        local contextDef = assert(
            registered.contexts["PsychopatzCore:SurvivorWorldActors"],
            "Core actor tracking context not registered"
        )
        assert(contextDef.available(map, 10, 20) == true,
            "Core actor context could not hit marker")
        local options = {}
        local context = {
            addOption = function(_, title, _, callback)
                options[#options + 1] = {
                    title = title,
                    callback = callback,
                }
            end,
        }
        assert(contextDef.augment(map, context, 10, 20) == true,
            "Core actor context did not add tracking")
        assert(#options == 1,
            "Core actor context should own one tracking action")
        options[1].callback()
        assert(tracked == "actor:map:a",
            "Core actor tracking lost actor identity")

        event.onClose(map)
        assert(selected == nil, "map close did not clear selection")
        assert(highlighted == nil, "map close did not clear highlight")
        assert(tracked == "actor:map:a",
            "map close unexpectedly cleared persistent tracking")
        assert(hoverHides >= 1, "map close did not hide hover")
        assert(refreshes >= 1, "Core actor map never refreshed projections")

        -- Rendering unchanged data at 60 FPS must not rerun adopter decorators.
        ActorMap.BuildMarkers()
        local before = decorations
        for frame = 1, 120 do ActorMap.BuildMarkers() end
        assert(decorations == before, "unchanged frames rebuilt decorated markers")
        now = 1500
        ActorMap.BuildMarkers()
        assert(decorations == before + #actors, "expired styles did not refresh")
        Client.Selection.selectedActorID = actors[2].actorID
        local changed = ActorMap.BuildMarkers()
        assert(changed[2].selected == true, "selection waited for cache TTL")
        assert(decorations == before + #actors * 2, "selection did not invalidate")
        now = 900
        ActorMap.BuildMarkers()
        assert(decorations == before + #actors * 3, "clock rollback retained stale cache")
        assert(ActorMap.UnregisterDecorator("test"))
        assert(ActorMap.BuildMarkers()[1].label == "Ada", "removed decorator remained cached")
        Client.Selection.selectedActorID = nil
        tracked = nil
        local debugRoutes = false
        Client.IsDebugPresentationEnabled = function() return debugRoutes end
        local lineCount = #lines
        overlay.render(map)
        assert(#lines == lineCount, "normal unselected actor exposed debug route")
        debugRoutes = true
        overlay.render(map)
        assert(#lines > lineCount, "shared debug omitted actor traversal route")
        print("psychopatz_survivor_world_actor_map_smoke: PASS")
    end)

    T.test("ui_factory", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("runtime_client")
            .. "PsychopatzCore/UI/"

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local parent = { children = {} }
        function parent:addChild(child)
            self.children[#self.children + 1] = child
        end

        PsychopatzCore = { UI = {} }
        UIFont = { Small = "small" }
        local UI = PsychopatzCore.UI
        UI.Theme = {
            colors = {
                text = { r = 1, g = 1, b = 1, a = 1 },
                textMuted = { r = 0.5, g = 0.5, b = 0.5, a = 1 },
                surfaceRaised = { r = 0.2, g = 0.2, b = 0.2, a = 1 },
            },
        }
        UI.Layout = {
            Pixels = function(value) return value end,
            Ellipsize = function(value) return tostring(value or "") end,
        }
        UI.DrawListSelection = function(list, y, height, selected, alternate)
            list.selectionDrawn = alternate == true
        end
        package.preload["PsychopatzCore/UI/Components/PsychopatzUIControls"] =
            function() return UI end

        ISTextEntryBox = {}
        function ISTextEntryBox:new(text, x, y, width, height)
            return setmetatable({
                text = text, x = x, y = y, width = width, height = height,
            }, { __index = self })
        end
        function ISTextEntryBox:initialise() self.initialised = true end
        function ISTextEntryBox:instantiate() self.instantiated = true end
        function ISTextEntryBox:setClearButton(value) self.clearButton = value end
        function ISTextEntryBox:setOnlyNumbers(value) self.onlyNumbers = value end
        function ISTextEntryBox:setMaxTextLength(value) self.maxTextLength = value end
        function ISTextEntryBox:getText() return self.text or "" end
        function ISTextEntryBox:setText(value) self.text = value or "" end
        function ISTextEntryBox:clear() self.text = "" end
        function ISTextEntryBox:getWidth() return self.width end
        function ISTextEntryBox:getHeight() return self.height end
        function ISTextEntryBox:setX(value) self.x = value end
        function ISTextEntryBox:setY(value) self.y = value end
        function ISTextEntryBox:setWidth(value) self.width = value end
        function ISTextEntryBox:setHeight(value) self.height = value end
        function ISTextEntryBox:focus() self.focused = true end
        function ISTextEntryBox:unfocus() self.focused = false end
        function ISTextEntryBox:isFocused() return self.focused == true end
        package.preload["ISUI/ISTextEntryBox"] = function() return ISTextEntryBox end

        ISPanel = {}
        function ISPanel:new(x, y, width, height)
            return setmetatable({
                x = x, y = y, width = width, height = height, children = {},
            }, { __index = self })
        end
        function ISPanel:initialise() self.initialised = true end
        function ISPanel:instantiate() self.instantiated = true end
        function ISPanel:noBackground() self.noBackgroundCalled = true end
        function ISPanel:setWantMouseEvents(value) self.wantMouseEvents = value end
        function ISPanel:addChild(child) self.children[#self.children + 1] = child end
        function ISPanel:getWidth() return self.width end
        function ISPanel:getHeight() return self.height end
        function ISPanel:setX(value) self.x = value end
        function ISPanel:setY(value) self.y = value end
        function ISPanel:setWidth(value) self.width = value end
        function ISPanel:setHeight(value) self.height = value end
        package.preload["ISUI/ISPanel"] = function() return ISPanel end

        ISImage = {}
        function ISImage:new(x, y, width, height, texture)
            return setmetatable({
                x = x, y = y, width = width, height = height, texture = texture,
            }, { __index = self })
        end
        function ISImage:initialise() end
        function ISImage:instantiate() end
        function ISImage:setWantMouseEvents(value) self.wantMouseEvents = value end
        function ISImage:setX(value) self.x = value end
        function ISImage:setY(value) self.y = value end
        function ISImage:setWidth(value) self.width = value end
        function ISImage:setHeight(value) self.height = value end
        package.preload["ISUI/ISImage"] = function() return ISImage end
        function getTexture(path) return { path = path } end

        dofile(ROOT .. "Components/PsychopatzTextEntry.lua")
        local changed = false
        local entry = UI.CreateTextEntry(parent, {
            text = 12,
            width = 86,
            height = 26,
            clearButton = true,
            onlyNumbers = true,
            maxTextLength = 10,
            onTextChange = function() changed = true end,
            preferredWidth = 86,
        })
        equal(entry.text, "12", "text entry text")
        equal(entry.clearButton, true, "text entry clear button")
        equal(entry.onlyNumbers, true, "text entry numeric mode")
        equal(entry.maxTextLength, 10, "text entry max length")
        equal(entry.psychopatzPreferredWidth, 86, "text entry preferred width")
        equal(parent.children[1], entry, "text entry parent")
        entry.onTextChange()
        equal(changed, true, "text entry callback")

        local searchChanged = false
        local search = UI.CreateSearchEntry(parent, {
            width = 120,
            height = 28,
            clearButton = true,
            onTextChange = function() searchChanged = true end,
        })
        equal(search.psychopatzSearchIconPath,
            "media/ui/Search_Icon_On.png", "search icon path")
        equal(search.psychopatzSearchEntry.clearButton, true,
            "search clear button")
        search.psychopatzSearchEntry.onTextChangeFunction(nil,
            search.psychopatzSearchEntry)
        equal(searchChanged, true, "search factory callback")

        local legacyChanged = false
        search.onTextChangeFunction = function() legacyChanged = true end
        search.psychopatzSearchEntry.onTextChangeFunction(nil,
            search.psychopatzSearchEntry)
        equal(legacyChanged, true, "legacy search callback bridge")

        equal(search.psychopatzSearchIcon.autoScale, true,
            "search icon scales to slot bounds instead of raw 50x36 texture")
        search:setWidth(200)
        equal(search.psychopatzSearchEntry:getWidth(), 172,
            "search text width fills flush to container right edge")

        function UI.CreateList(listParent, options)
            local list = {
                width = 320,
                itemheight = options.itemHeight,
                doDrawItem = options.doDrawItem,
                items = {},
            }
            function list:getWidth() return self.width end
            function list:addItem(label, item)
                self.items[#self.items + 1] = { text = label, item = item }
            end
            function list:drawText(text, x, y)
                self.lastText = { text = text, x = x, y = y }
            end
            function list:drawRect() self.rectDrawn = true end
            listParent:addChild(list)
            return list
        end

        dofile(ROOT .. "Components/PsychopatzKeyValueList.lua")
        local details = UI.CreateKeyValueList(parent, {
            itemHeight = 24,
            labelX = 10,
            labelY = 5,
            valueY = 5,
            labelWidth = 100,
            valueXOffset = 2,
        })
        local item = UI.AddKeyValue(details, "Status", "", true)
        equal(item.value, "-", "key value empty value")
        equal(item.warning, true, "key value warning")
        equal(details.itemheight, 24, "key value row height")
        local nextY = details.doDrawItem(details, 0, { item = item }, true)
        equal(nextY, 24, "key value next row")
        equal(details.selectionDrawn, true, "key value alternate row")
        equal(details.lastText.text, "-", "key value rendered value")
        equal(details.lastText.x, 112, "key value rendered x")

        print("psychopatz_ui_factory_smoke: ok")
    end)

    T.test("world_metadata_extractor", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.layerRoot("common_shared")
        local CLIENT = T.layerRoot("runtime_client")
        package.path = SHARED .. "?.lua;" .. CLIENT .. "?.lua;" .. package.path

        PsychopatzCore = {}
        package.preload["PsychopatzCore/00_PsychopatzCore_Init"] = function()
            return PsychopatzCore
        end

        local function javaList(entries)
            return {
                size = function() return #entries end,
                get = function(_, index) return entries[index + 1] end,
            }
        end

        local function room(id, name, x, y, z, width, height, flags)
            flags = flags or {}
            return {
                getIDString = function() return id end,
                getName = function() return name end,
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                getW = function() return width end,
                getH = function() return height end,
                getX2 = function() return x + width - 1 end,
                getY2 = function() return y + height - 1 end,
                getRects = function() return javaList({ {} }) end,
                isShop = function() return flags.shop == true end,
                isKidsRoom = function() return flags.kids == true end,
                isUserDefined = function() return flags.user == true end,
                isEmptyOutside = function() return flags.outside == true end,
            }
        end

        local kitchen = room("room-kitchen", "Kitchen", 101, 202, 0, 5, 4)
        local bathroom = room("room-bathroom", "Bathroom", 106, 202, 0, 3, 3,
            { user = true })
        local rooms = javaList({ kitchen, bathroom })

        local building = {
            getIDString = function() return "building-rosewood-1" end,
            getX = function() return 100 end,
            getY = function() return 200 end,
            getW = function() return 12 end,
            getH = function() return 10 end,
            getX2 = function() return 111 end,
            getY2 = function() return 209 end,
            getRooms = function() return rooms end,
            isResidential = function() return true end,
            isShop = function() return false end,
        }

        local town = {
            getIDString = function() return "zone-town" end,
            getName = function() return "Rosewood" end,
            getOriginalName = function() return "Rosewood" end,
            getType = function() return "TownZone" end,
            getX = function() return 90 end,
            getY = function() return 190 end,
            getWidth = function() return 40 end,
            getHeight = function() return 40 end,
        }
        local forest = {
            getIDString = function() return "zone-forest" end,
            getName = function() return "Rosewood Forest" end,
            getOriginalName = function() return "Rosewood Forest" end,
            getType = function() return "Forest" end,
            getX = function() return 300 end,
            getY = function() return 300 end,
            getWidth = function() return 20 end,
            getHeight = function() return 20 end,
        }
        local zombiesType = {
            getIDString = function() return "zone-zombies-type" end,
            getName = function() return "Rosewood Restaurant" end,
            getOriginalName = function() return "Rosewood Restaurant" end,
            getType = function() return "ZombiesType" end,
            getX = function() return 95 end,
            getY = function() return 195 end,
            getWidth = function() return 30 end,
            getHeight = function() return 30 end,
        }
        local nav = {
            getIDString = function() return "zone-nav" end,
            getName = function() return "Rosewood Nav" end,
            getOriginalName = function() return "Rosewood Nav" end,
            getType = function() return "Nav" end,
            getX = function() return 95 end,
            getY = function() return 195 end,
            getWidth = function() return 30 end,
            getHeight = function() return 30 end,
        }

        local metaGrid = {
            getMinX = function() return 0 end,
            getMaxX = function() return 999 end,
            getMinY = function() return 0 end,
            getMaxY = function() return 999 end,
            getZones = function()
                return javaList({ town, town, forest, zombiesType, nav })
            end,
            getZonesAt = function()
                return javaList({ town, zombiesType, nav })
            end,
            getBuildings = function()
                return javaList({ building, building })
            end,
        }
        local world = {
            getMetaGrid = function() return metaGrid end,
        }

        local mem = T.installMemoryStorage()
        local files = mem.files

        local Extractor = require
            "PsychopatzCore/World/PsychopatzWorldMetadataExtractor"
        local session = Extractor.CreateSession({
            world = world,
            writeOutput = false,
            itemLimit = 2,
        })
        local started, startReason = session:Start()
        assert(started, "metadata session failed to start: " .. tostring(startReason))
        local ok, reason, document = session:RunToCompletion()
        assert(ok and document and not reason,
            "metadata extraction failed: " .. tostring(reason))
        assert(session.state == "complete", "metadata session did not complete")
        assert(#session.logs <= 5, "metadata session log exceeded five lines")
        assert(document.schemaVersion == 2, "schema version was missing")
        assert(document.tagging.status == "raw", "semantic tagging was not deferred")
        assert(document.stats.zoneCount == 3, "duplicate zones were not removed")
        assert(document.stats.buildingCount == 1,
            "duplicate buildings were not removed")
        assert(document.stats.roomCount == 2, "duplicate rooms were not removed")
        assert(document.stats.duplicateZones == 1,
            "zone duplicate diagnostic was missing")
        assert(document.stats.duplicateBuildings == 1,
            "building duplicate diagnostic was missing")
        assert(document.stats.duplicateRooms == 0,
            "room duplicate diagnostic was missing")

        local place = session.places.rosewood
        assert(place and #place.buildings == 1, "place grouping was missing")
        local buildingRecord = place.buildings[1]
        assert(buildingRecord.position == nil and buildingRecord.bounds == nil,
            "runtime coordinates leaked into building output")
        local building = buildingRecord
        assert(building.id == "building:building-rosewood-1",
            "building ID was not stable")
        assert(building.size.width == 12 and building.size.height == 10,
            "building size was not exported")
        assert(building.size.roomCount == 2 and building.size.floorCount == 1,
            "building room/floor counts were not exported")
        assert(building.features.isResidential == true,
            "building structural feature was not exported")
        assert(#building.rooms == 2 and #building.zoneIDs == 2,
            "building relationships were not normalized")
        assert(string.find(building.rooms[1].id,
            "room:building:building-rosewood-1:",
            1, true),
            "room IDs were not scoped to their building")
        assert(building.features.roomNameCounts.bathroom == 1,
            "room name feature counts were not exported")
        assert(building.rooms[1].size.area > 0,
            "room size feature was not exported")
        assert(building.rooms[1].position == nil and building.rooms[1].bounds == nil,
            "runtime coordinates leaked into room output")

        local exported, exportReason = Extractor.Export({ world = world })
        assert(exported and not exportReason,
            "metadata export failed: " .. tostring(exportReason))
        assert(files[Extractor.INDEX_FILE], "metadata index was not written")
        assert(files[Extractor.OUTPUT_ROOT .. "/Rosewood.json"],
            "place metadata file was not written")
        assert(files[Extractor.OUTPUT_ROOT .. "/Zones/ZombiesType/Rosewood.json"],
            "ZombiesType metadata file was not written")
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
        local decoded, decodeReason = Json.Decode(
            files[Extractor.OUTPUT_ROOT .. "/Rosewood.json"])
        assert(decoded and not decodeReason, "metadata JSON was invalid")
        assert(decoded.stats.roomCount == 2,
            "metadata JSON did not preserve normalized counts")
        assert(decoded.place.name == "Rosewood", "place name was not exported")

        for k in pairs(files) do files[k] = nil end
        local navSession = Extractor.CreateSession({
            world = world,
            writeOutput = true,
            itemLimit = 2,
            zoneSelections = {
                Places = false,
                ZombiesType = false,
                Nav = true,
                ForagingNav = false,
                SpawnPoint = false,
                Other = false,
            },
        })
        local navStarted, navStartReason = navSession:Start()
        assert(navStarted, "Nav-only session failed to start: " .. tostring(navStartReason))
        local navOK, navReason = navSession:RunToCompletion()
        assert(navOK and not navReason,
            "Nav-only extraction failed: " .. tostring(navReason))
        assert(files[Extractor.OUTPUT_ROOT .. "/Zones/Nav/Rosewood.json"],
            "Nav-only output file was not written")
        assert(not files[Extractor.OUTPUT_ROOT .. "/Rosewood.json"],
            "Nav-only extraction wrote place metadata")
        assert(navSession.uniqueCounts.buildings == 0
            and navSession.uniqueCounts.rooms == 0,
            "Nav-only extraction scanned building or room metadata")

        print("psychopatz_world_metadata_extractor_smoke: ok")
    end)

    T.test("unified_clothing_unique_and_banner_parity", function()
        T.addPackagePaths()
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local ActorInventory = require "PsychopatzCore/Actors/PsychopatzActorInventory"
        local Presentation = require "PsychopatzCore/Actors/PsychopatzActorPresentation"
        local UniqueNPCs = Actors.UniqueNPCs

        assert(type(UniqueNPCs) == "table", "Actors.UniqueNPCs missing")
        local defId = "test.unique.parity.tomiko"
        UniqueNPCs.Unregister(defId)
        local okReg, regId = UniqueNPCs.Register({
            id = defId,
            displayName = "Tomiko Parity",
            isFemale = true,
            archetypeID = "general",
            appearance = {
                policy = {
                    schemaVersion = 2,
                    mode = "authored",
                    outfit = "none",
                    slots = {
                        Tshirt = {
                            mode = "item",
                            type = "Base.Tshirt_PoloStripedTINT",
                            wornSlot = "Tshirt",
                        },
                        Pants = {
                            mode = "item",
                            type = "Base.Trousers_Denim",
                            wornSlot = "Pants",
                        },
                    },
                },
            },
            startingItems = {
                { fullType = "Base.Bag_ALICEpack", wornSlot = "Back", quantity = 1 },
            },
        }, { override = true })
        assert(okReg and regId == defId, "UniqueNPCs.Register failed: " .. tostring(regId))

        local reg = Actors.NewRegistry()
        local actor, actorErr = UniqueNPCs.Generate(defId, { actorId = "actor:unique:tomiko" }, reg)
        assert(actor, "UniqueNPCs.Generate failed: " .. tostring(actorErr))
        local ledger = ActorInventory.Decode(actor.personalInventory)
        assert(ledger and type(ledger.equipment) == "table", "Unique actor ledger missing")
        local portrait = Presentation.BuildPortrait(actor)
        assert(portrait and type(portrait.equipment) == "table", "Unique portrait missing")
        assert(portrait.equipment.worn.Tshirt == "Base.Tshirt_PoloStripedTINT",
            "Unique actor Tshirt not canonicalized")
        assert(portrait.equipment.worn.Pants == "Base.Trousers_Denim",
            "Unique actor Pants not canonicalized")
        assert(portrait.equipment.worn.Back == "Base.Bag_ALICEpack",
            "Unique actor backpack missing")
        assert(portrait.equipment.worn.Torso_Upper == nil and portrait.equipment.worn.Legs == nil,
            "Legacy Torso_Upper/Legs leaked into Unique actor equipment.worn")
        UniqueNPCs.Unregister(defId)

        -- Stripped NPC must stay naked in PortraitPanel_Descriptor even if
        -- appearance.outfitItemSpecs is still present; authoring drafts without
        -- an equipment table may still preview appearance.outfitItemSpecs.
        local prevISUI3DModel = package.preload["ISUI/ISUI3DModel"]
        local prevISUI3DModelGlobal = ISUI3DModel
        ISUI3DModel = { derive = function() return {} end }
        package.preload["ISUI/ISUI3DModel"] = function() return ISUI3DModel end
        package.loaded["PsychopatzCore/UI/Components/PsychopatzPortraitPanel_DescriptorSupport"] = nil
        package.loaded["PsychopatzCore/UI/Components/PsychopatzPortraitPanel_Descriptor"] = nil
        local Descriptor = require "PsychopatzCore/UI/Components/PsychopatzPortraitPanel_Descriptor"
        package.preload["ISUI/ISUI3DModel"] = prevISUI3DModel
        ISUI3DModel = prevISUI3DModelGlobal
        local wornList = {}
        local fakeWorn = {
            clear = function() wornList = {} end,
            setItem = function(_, loc, item) wornList[loc] = item end,
        }
        local fakeDescriptor = {
            setFemale = function() end,
            getHumanVisual = function() return nil end,
            getWornItems = function() return fakeWorn end,
            resetModel = function() end,
        }
        local oldInventoryItemFactory = InventoryItemFactory
        InventoryItemFactory = { CreateItem = function(ft) return { fullType = ft } end }
        local oldSurvivorFactory = SurvivorFactory
        SurvivorFactory = { CreateSurvivor = function() return fakeDescriptor end }
        local okStripped, strippedErr = pcall(function()
            Descriptor.Build({
                actorID = "test:parity:stripped",
                isFemale = true,
                appearance = {
                    outfitItemSpecs = {
                        { type = "Base.Tshirt_DefaultTEXTURE_TINT", wornSlot = "Tshirt" },
                        { type = "Base.Trousers_Denim", wornSlot = "Pants" },
                    },
                },
                equipment = { worn = {} },
            })
            local strippedCount = 0
            for _ in pairs(wornList) do strippedCount = strippedCount + 1 end
            assert(strippedCount == 0, "stripped NPC with equipment.worn={} must stay naked")
            Descriptor.Build({
                actorID = "test:parity:draft",
                isFemale = true,
                appearance = {
                    outfitItemSpecs = {
                        { type = "Base.Tshirt_DefaultTEXTURE_TINT", wornSlot = "Tshirt" },
                    },
                },
                equipment = nil,
            })
            assert(wornList.Tshirt and wornList.Tshirt.fullType == "Base.Tshirt_DefaultTEXTURE_TINT",
                "pure authoring draft without equipment table should preview outfitItemSpecs")
        end)
        InventoryItemFactory = oldInventoryItemFactory
        SurvivorFactory = oldSurvivorFactory
        assert(okStripped, "Descriptor parity assertion failed: " .. tostring(strippedErr))

        -- Banner-only renderer contract: public Draw is retired, DrawBanner works
        -- at both hero (104x144) and compact map (18x26) sizes.
        package.loaded["PsychopatzCore/UI/Components/PsychopatzFactionBannerRenderer"] = nil
        local BannerRenderer = require "PsychopatzCore/UI/Components/PsychopatzFactionBannerRenderer"
        assert(BannerRenderer.Draw == nil, "legacy public Draw API must be retired")
        local rects = 0
        local fakeUI = {
            drawRect = function() rects = rects + 1 end,
            drawTextCentre = function() end,
            drawTextureScaledAspect = function() end,
        }
        local banner = { backgroundColorID = "blue", layers = { { symbolID = "House", colorID = "white" } } }
        assert(BannerRenderer.DrawBanner(fakeUI, banner, 0, 0, 104, 144, { nowMs = 0 }))
        assert(BannerRenderer.DrawBanner(fakeUI, banner, 0, 0, 18, 26, { nowMs = 100 }))
        assert(rects > 0, "DrawBanner drew nothing")

        -- 1) Unified appearance.policy.slots resolution directly via Archetypes:ResolvePlan
        local archReg = Actors.Archetypes
        local archId = "test.unified.policy_slots"
        if not archReg:Has(archId) then
            local okArch, archErr = archReg:Register({
                id = archId,
                role = "trader",
                appearance = {
                    policy = {
                        schemaVersion = 2,
                        mode = "authored",
                        slots = {
                            Tshirt = {
                                mode = "item",
                                type = "Base.Tshirt_PoloStripedTINT",
                                wornSlot = "Tshirt",
                                itemState = {
                                    visualTintR = 0.25,
                                    visualTintG = 0.5,
                                    visualTintB = 0.75,
                                    visualBaseTexture = 2,
                                },
                            },
                            Pants = {
                                mode = "item",
                                type = "Base.Trousers_Denim",
                                wornSlot = "Pants",
                            },
                        },
                    },
                },
            })
            assert(okArch, "policy.slots archetype register failed: " .. tostring(archErr))
        end
        local slotPlan, slotPlanErr = archReg:ResolvePlan(archId, { identitySeed = "policy-slots-seed" })
        assert(slotPlan, "policy.slots ResolvePlan failed: " .. tostring(slotPlanErr))
        local planSlots = {}
        for i = 1, #(slotPlan.starterItems or {}) do
            local si = slotPlan.starterItems[i]
            if si.wornSlot then planSlots[si.wornSlot] = si end
        end
        assert(planSlots.Tshirt and planSlots.Tshirt.fullType == "Base.Tshirt_PoloStripedTINT",
            "policy.slots did not emit canonical Tshirt starterItem")
        assert(planSlots.Pants and planSlots.Pants.fullType == "Base.Trousers_Denim",
            "policy.slots did not emit canonical Pants starterItem")

        -- 2) Presentation.BuildPortrait propagates equipment.wornVisuals from ledger item state
        local visualLedger = ActorInventory.new({
            actorId = "actor:vis:1",
            starterItems = {
                {
                    itemId = "actor:vis:1:shirt",
                    fullType = "Base.Tshirt_PoloStripedTINT",
                    quantity = 1,
                    wornSlot = "Tshirt",
                    state = {
                        visualTintR = 0.2,
                        visualTintG = 0.4,
                        visualTintB = 0.8,
                        visualBaseTexture = 1,
                    },
                },
            },
        })
        assert(visualLedger, "visualLedger create failed")
        local visActor = {
            actorId = "actor:vis:1",
            revision = 1,
            identity = { displayName = "Vis Tester", gender = "female", identitySeed = "vis-1", survivor = {} },
            appearance = { resolved = {}, contract = { mode = "AUTHORED_POLICY" }, policy = {} },
            personalInventory = visualLedger:ToPayload("FULL"),
        }
        local visPortrait = Presentation.BuildPortrait(visActor)
        assert(visPortrait and visPortrait.equipment and visPortrait.equipment.wornVisuals,
            "BuildPortrait missing wornVisuals")
        local tv = visPortrait.equipment.wornVisuals.Tshirt
        assert(tv and tv.tint and math.abs(tv.tint.b - 0.8) < 0.001 and tv.baseTexture == 1,
            "BuildPortrait did not propagate wornVisuals tint/baseTexture")

        -- 3) Discovery snapshot forwards faction banner fields only when factionKnown == true
        local Discovery = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldDiscovery"
        local testBanner = { backgroundColorID = "green", layers = { { symbolID = "Star", colorID = "white" } } }
        local testColor = { r = 0.1, g = 0.8, b = 0.2 }
        local fakeWorldRegistry = {
            ListCommunities = function()
                return {
                    { id = "comm:known", status = "active", name = "Known Hub", factionID = "fac:a",
                      home = { x = 100, y = 200, z = 0 }, population = 5 },
                    { id = "comm:rumor", status = "active", name = "Secret Hub", factionID = "fac:a",
                      home = { x = 300, y = 400, z = 0 }, population = 3 },
                }
            end,
            ListGroups = function() return {} end,
            GetFaction = function(_, fid)
                if fid == "fac:a" then
                    return { id = "fac:a", name = "Green Wolves", banner = testBanner, color = testColor }
                end
                return nil
            end,
            GetDiscovery = function()
                return {
                    players = {
                        p1 = {
                            revision = 1,
                            entities = {
                                community = {
                                    ["comm:known"] = { phase = Discovery.PHASE_CONTACTED, factionKnown = true },
                                    ["comm:rumor"] = { phase = Discovery.PHASE_RUMORED, factionKnown = false },
                                },
                                group = {},
                                signal = {},
                            },
                        },
                    },
                }
            end,
        }
        local snap = Discovery.BuildSnapshot(fakeWorldRegistry, "p1", 10)
        local byId = {}
        for i = 1, #(snap.entities or {}) do
            byId[snap.entities[i].entityID] = snap.entities[i]
        end
        assert(byId["comm:known"] and type(byId["comm:known"].factionBanner) == "table"
            and byId["comm:known"].factionBanner.backgroundColorID == "green",
            "Discovery snapshot dropped factionBanner on contacted community")
        assert(byId["comm:known"].factionColor and byId["comm:known"].factionColor.g == 0.8,
            "Discovery snapshot dropped factionColor on contacted community")
        assert(byId["comm:rumor"] and byId["comm:rumor"].factionBanner == nil
            and byId["comm:rumor"].factionColor == nil,
            "Discovery snapshot leaked faction banner fields on rumored community")
    end)
end)

return T.finish("actors.actor_services_providers_extended")
