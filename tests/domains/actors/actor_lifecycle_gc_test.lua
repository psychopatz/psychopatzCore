-- Consolidated PsychopatzCore domain test suite: actors/actor_lifecycle_gc (4 cases)
-- @allow-fault-injection: internal Core unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("actors.actor_lifecycle_gc", function()
    T.test("actor_gc_mark_sweep", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.installMemoryStorage()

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

        local function falsy(value, label)
            if value then error(label or "expected falsy") end
        end

        local modDataStore = {}
        ModData = {
            getOrCreate = function(key)
                modDataStore[key] = modDataStore[key] or {}
                return modDataStore[key]
            end,
            get = function(key)
                return modDataStore[key]
            end,
            transmit = function() end,
        }

        local dailyCallbacks = {}
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
            EveryDays = {
                Add = function(fn)
                    dailyCallbacks[#dailyCallbacks + 1] = fn
                end,
            },
        }

        local serverFlag = true
        local clientFlag = false
        isServer = function() return serverFlag end
        isClient = function() return clientFlag end

        local currentWorldHours = 100
        getGameTime = function()
            return {
                getWorldAgeHours = function() return currentWorldHours end,
            }
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local GC = Actors.GC
        local Social = Actors.Social
        local RuntimeStore = Actors.RuntimeStore
        local PlayerIdentity = Actors.PlayerIdentity
        local SurvivorWorldRegistry =
            require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldRegistry"
        local WorldKnowledge =
            require "PsychopatzCore/WorldKnowledge/PsychopatzActorWorldKnowledge"
        local WorldFactLedger =
            require "PsychopatzCore/WorldKnowledge/PsychopatzWorldFactLedger"

        PlayerIdentity.Reset()

        -- 0. Provider registration contract & fail-closed validation
        local badProv, badProvErr = GC.RegisterReferenceProvider("", { owner = "Test", CollectStrongRefs = function() end })
        falsy(badProv, "empty provider id rejected")
        equal(badProvErr, "provider_id_invalid", "empty provider id error")

        local badMax, badMaxErr = GC.RegisterReferenceProvider("test:overmax", {
            owner = "Test",
            maxRefs = GC.MAX_REFS_PER_PROVIDER + 1,
            CollectStrongRefs = function() end,
        })
        falsy(badMax, "overflow provider maxRefs rejected")
        equal(badMaxErr, "provider_max_refs_invalid", "overflow maxRefs error")

        -- 1. Strong root vs weak-only root, grace period, ExplainRetention / ExplainPurge
        local reg = Actors.NewRegistry()
        local strongTarget = assert(reg:Create({
            actorId = "actor:gc:pinned",
            identitySeed = "gc-pinned",
            identity = { displayName = "Pinned Victim" },
            extensions = {
                [Actors.Identity.EXTENSION] = { aliases = { "alias:pinned" } },
            },
        }))
        local weakTarget = assert(reg:Create({
            actorId = "actor:gc:weak",
            identitySeed = "gc-weak",
            identity = { displayName = "Weak Acquaintance" },
            extensions = {
                [Actors.Identity.EXTENSION] = { aliases = { "alias:weak" } },
            },
        }))
        local graceTarget = assert(reg:Create({
            actorId = "actor:gc:grace",
            identitySeed = "gc-grace",
            identity = { displayName = "Recent Deceased" },
        }))

        assert(reg:Retire(strongTarget.actorId, {
            authority = "server",
            retiredAt = 100,
            graceHours = 24,
            reason = "death",
        }))
        assert(reg:Retire(weakTarget.actorId, {
            authority = "server",
            retiredAt = 100,
            graceHours = 24,
            reason = "death",
        }))
        assert(reg:Retire(graceTarget.actorId, {
            authority = "server",
            retiredAt = 200,
            graceHours = 100,
            reason = "death",
        }))
        equal(reg:TombstoneCount(), 3, "three retired tombstones present")

        local pinActive = true
        local weakDegraded = false
        assert(GC.RegisterReferenceProvider("test:custom_roots", {
            owner = "TestSuite",
            maxRefs = 16,
            CollectStrongRefs = function(_, emit)
                if pinActive then
                    emit("alias:pinned", "active_quest_pin", { quest = "q_1" })
                end
            end,
            CollectWeakRefs = function(_, emit)
                if not weakDegraded then
                    emit(weakTarget.actorId, "rumor_mention")
                end
            end,
            OnBeforePurge = function(ref)
                if ref == weakTarget.actorId then
                    weakDegraded = true
                end
                return true, 1
            end,
        }))

        -- Client runtime cannot execute GC
        serverFlag = false
        clientFlag = true
        local clientStep, clientStepErr = GC.Step(reg, { authority = "server", now = 150 })
        equal(clientStep, nil, "client GC.Step rejected")
        equal(clientStepErr, "server_authority_required", "client GC.Step error")
        local clientRun, clientRunErr = GC.RunFull(reg, { authority = "server", now = 150 })
        equal(clientRun, nil, "client GC.RunFull rejected")
        equal(clientRunErr, "server_authority_required", "client GC.RunFull error")
        serverFlag = true
        clientFlag = false

        -- ExplainRetention before sweep at now=150 (past 124 grace for pinned/weak; inside 300 grace for graceTarget)
        local retPinned = assert(GC.ExplainRetention(reg, strongTarget.actorId, { now = 150 }))
        equal(retPinned.retained, true, "pinned actor retained")
        equal(#retPinned.strongRoots, 1, "ExplainRetention lists exact strong root")
        equal(retPinned.strongRoots[1].providerID, "test:custom_roots", "strong root provider ID")
        equal(retPinned.wouldPurgeNow, false, "pinned actor would not purge")

        local retGrace = assert(GC.ExplainRetention(reg, graceTarget.actorId, { now = 150 }))
        equal(retGrace.retained, true, "grace actor retained")
        equal(retGrace.graceRemainingHours, 150, "grace remaining hours calculated")
        local purGraceBefore = assert(GC.ExplainPurge(reg, graceTarget.actorId, { now = 150 }))
        equal(purGraceBefore.purged, false, "grace actor not purged")
        equal(purGraceBefore.blockingReasons[1], "grace_period_active", "ExplainPurge explains grace block")

        -- Run full GC at now=150: weakTarget purges (weakDegraded flips), strongTarget stays, graceTarget stays
        local gen1 = assert(GC.RunFull(reg, { authority = "server", now = 150 }))
        equal(gen1.ok, true, "gen1 completed")
        equal(gen1.purgedCount, 1, "gen1 purged only weakTarget")
        equal(gen1.purgedRefs[1], weakTarget.actorId, "weakTarget purged")
        equal(weakDegraded, true, "OnBeforePurge compacted weak ref before purge")
        equal(reg:TombstoneCount(), 2, "two tombstones remain after gen1")
        equal(reg:ProjectIdentity("alias:weak").status, "FORGOTTEN", "purged weak alias resolves FORGOTTEN")

        local expPurge = assert(GC.ExplainPurge(reg, weakTarget.actorId, { now = 150 }))
        equal(expPurge.purged, true, "ExplainPurge reports completed purge")
        equal(expPurge.generation, gen1.generation, "ExplainPurge reports exact generation")

        -- Unpin strong root -> next GC generation purges strongTarget cleanly (no persistent refcount!)
        pinActive = false
        local gen2 = assert(GC.RunFull(reg, { authority = "server", now = 160 }))
        equal(gen2.ok, true, "gen2 completed")
        equal(gen2.purgedCount, 1, "gen2 purged unpinned target")
        equal(gen2.purgedRefs[1], strongTarget.actorId, "strongTarget purged after root release")
        equal(reg:ProjectIdentity("alias:pinned").status, "FORGOTTEN", "purged alias removed cleanly")
        equal(reg:TombstoneCount(), 1, "only graceTarget remains")

        -- Active ownership blocks purge even past grace
        local ownedActive = true
        assert(GC.RegisterReferenceProvider("test:active_owner", {
            owner = "TestSuite",
            CollectStrongRefs = function() end,
            IsOwnedActive = function(ref)
                if ref == graceTarget.actorId and ownedActive then
                    return true, "corpse_reanimating"
                end
                return false
            end,
        }))
        local gen3 = assert(GC.RunFull(reg, { authority = "server", now = 400 }))
        equal(gen3.purgedCount, 0, "active ownership blocks purge past grace")
        equal(gen3.activeOwnershipBlocked, 1, "activeOwnershipBlocked counted")
        equal(reg:TombstoneCount(), 1, "graceTarget still exists while owned active")

        ownedActive = false
        assert(GC.UnregisterReferenceProvider("test:custom_roots"))
        assert(GC.UnregisterReferenceProvider("test:active_owner"))

        -- 2. Fail-closed provider error modes (exception, false, malformed ref, overflow) delete ZERO tombstones
        local failModes = { "exception", "false_return", "malformed_ref", "overflow" }
        for _, mode in ipairs(failModes) do
            assert(GC.RegisterReferenceProvider("test:fail_" .. mode, {
                owner = "BrokenMod",
                maxRefs = 2,
                CollectStrongRefs = function(_, emit)
                    if mode == "exception" then
                        error("boom")
                    elseif mode == "false_return" then
                        return false, "provider_down"
                    elseif mode == "malformed_ref" then
                        emit("bad\nref", "broken")
                    elseif mode == "overflow" then
                        emit("a", "r1")
                        emit("b", "r2")
                        emit("c", "r3")
                    end
                end,
            }))
            local aborted = assert(GC.RunFull(reg, { authority = "server", now = 400 }))
            equal(aborted.ok, false, "fail mode " .. mode .. " returns ok=false")
            equal(aborted.aborted, true, "fail mode " .. mode .. " aborts sweep")
            equal(aborted.purgedCount, 0, "fail mode " .. mode .. " purges ZERO tombstones")
            equal(reg:TombstoneCount(), 1, "fail mode " .. mode .. " leaves canonical tombstone intact")
            assert(GC.UnregisterReferenceProvider("test:fail_" .. mode))
        end

        -- Partial OnBeforePurge failure skips ONLY the failing ref and leaves state retryable
        local extraTarget = assert(reg:Create({ actorId = "actor:gc:extra", identitySeed = "gc-extra" }))
        assert(reg:Retire(extraTarget.actorId, { authority = "server", retiredAt = 100, graceHours = 10 }))
        local blockPrePurge = true
        assert(GC.RegisterReferenceProvider("test:pre_purge_fail", {
            owner = "TestSuite",
            CollectStrongRefs = function() end,
            OnBeforePurge = function(ref)
                if ref == graceTarget.actorId and blockPrePurge then
                    return false, "io_busy"
                end
                return true, 0
            end,
        }))
        local partialRes = assert(GC.RunFull(reg, { authority = "server", now = 400 }))
        equal(partialRes.ok, true, "partial OnBeforePurge finishes pass cleanly")
        equal(partialRes.purgedCount, 1, "healthy ref purged")
        equal(partialRes.purgedRefs[1], extraTarget.actorId, "extraTarget purged")
        equal(#partialRes.purgeFailedRefs, 1, "failing ref reported")
        equal(reg:Has(graceTarget.actorId), false, "still no live record")
        truthy(reg:GetTombstone(graceTarget.actorId), "failing ref tombstone preserved for retry")

        blockPrePurge = false
        local retryRes = assert(GC.RunFull(reg, { authority = "server", now = 401 }))
        equal(retryRes.purgedCount, 1, "retry purges previously blocked tombstone")
        equal(reg:TombstoneCount(), 0, "zero tombstones after retry")
        assert(GC.UnregisterReferenceProvider("test:pre_purge_fail"))

        -- 3. Budgeted cursor stepping (budget = 5 across 40 tombstones) matches RunFull
        local batchRegFull = Actors.NewRegistry()
        local batchRegSliced = Actors.NewRegistry()
        for i = 1, 40 do
            local id = string.format("actor:gc:batch:%02d", i)
            assert(batchRegFull:Create({ actorId = id, identitySeed = "b-" .. i }))
            assert(batchRegSliced:Create({ actorId = id, identitySeed = "b-" .. i }))
            assert(batchRegFull:Retire(id, { authority = "server", retiredAt = 10, graceHours = 20 }))
            assert(batchRegSliced:Retire(id, { authority = "server", retiredAt = 10, graceHours = 20 }))
        end
        -- Pin #17 strongly in both registries via a temporary provider
        assert(GC.RegisterReferenceProvider("test:batch_pin", {
            owner = "TestSuite",
            CollectStrongRefs = function(_, emit)
                emit("actor:gc:batch:17", "kept_for_test")
            end,
        }))
        local fullBatchRes = assert(GC.RunFull(batchRegFull, { authority = "server", now = 100 }))
        equal(fullBatchRes.purgedCount, 39, "RunFull purges 39/40 batch tombstones")

        local slices = 0
        local finalSlice = nil
        repeat
            slices = slices + 1
            finalSlice = assert(GC.Step(batchRegSliced, { authority = "server", budget = 5, now = 100 }))
        until finalSlice.completed or slices > 50
        truthy(slices >= 8, "budget=5 across 40 tombstones spans >= 8 incremental slices (got " .. slices .. ")")
        equal(finalSlice.purgedCount, 39, "sliced GC purges same 39/40 batch tombstones")
        equal(batchRegSliced:TombstoneCount(), batchRegFull:TombstoneCount(), "sliced and full tombstone counts match")
        truthy(batchRegSliced:GetTombstone("actor:gc:batch:17"), "pinned #17 retained in sliced pass")
        assert(GC.UnregisterReferenceProvider("test:batch_pin"))

        -- 4. Built-in PsychopatzCore.Social, SurvivorWorld, WorldKnowledge providers
        local socReg = Actors.NewRegistry()
        local deadAnchor = assert(socReg:Create({ actorId = "actor:soc:dead_anchor", identitySeed = "da" }))
        local deadWeak = assert(socReg:Create({ actorId = "actor:soc:dead_weak", identitySeed = "dw" }))
        local deadWitness = assert(socReg:Create({ actorId = "actor:soc:dead_witness", identitySeed = "dwit" }))
        local deadLeader = assert(socReg:Create({ actorId = "actor:soc:dead_leader", identitySeed = "dl" }))

        local survivorSocial = Social.NewState({
            relationships = {
                ["npc:actor:soc:dead_anchor"] = {
                    approval = -60,
                    respect = -30,
                    familiarity = 50,
                    memories = {
                        {
                            id = "mem:anchor:betray",
                            type = "betrayal",
                            retentionClass = "ANCHOR",
                            salience = 230,
                            createdAt = 50,
                            sourceKey = "actor:soc:dead_witness",
                        },
                    },
                },
                ["actor:soc:dead_weak"] = {
                    approval = 5,
                    respect = 0,
                    familiarity = 5,
                    memories = {
                        {
                            id = "mem:weak:hello",
                            type = "greeting",
                            retentionClass = "SHORT",
                            createdAt = 50,
                        },
                    },
                },
            },
            aliases = {
                ["legacy:dead_weak"] = "actor:soc:dead_weak",
            },
        })
        local survivor = assert(socReg:Create({
            actorId = "actor:soc:survivor",
            identitySeed = "surv",
            social = survivorSocial,
        }))

        assert(socReg:Retire(deadAnchor.actorId, { authority = "server", retiredAt = 50, graceHours = 24 }))
        assert(socReg:Retire(deadWeak.actorId, { authority = "server", retiredAt = 50, graceHours = 24 }))
        assert(socReg:Retire(deadWitness.actorId, { authority = "server", retiredAt = 50, graceHours = 24 }))
        assert(socReg:Retire(deadLeader.actorId, { authority = "server", retiredAt = 50, graceHours = 24 }))

        local sw = assert(SurvivorWorldRegistry.new({ worldSeed = 777 }))
        assert(sw:UpsertFaction({
            id = "faction:gc",
            name = "GC Faction",
            leaderActorID = deadLeader.actorId,
            memberActorIDs = { deadLeader.actorId, deadWeak.actorId, survivor.actorId },
        }))

        local ledger = WorldFactLedger.New()
        local wkState = WorldKnowledge.NewState()
        assert(WorldFactLedger.Add(ledger, { factID = "fact:1", kind = "rumor", producer = "test", occurredAt = 50 }))
        WorldKnowledge.Acquire(wkState, ledger, deadWeak.actorId, "fact:1", {
            authorized = true,
            provenance = "told",
            sourceActorID = deadWitness.actorId,
            learnedAt = 50,
        })
        WorldKnowledge.Acquire(wkState, ledger, survivor.actorId, "fact:1", {
            authorized = true,
            provenance = "told",
            sourceActorID = deadWitness.actorId,
            learnedAt = 50,
        })

        local socGen = assert(GC.RunFull(socReg, {
            authority = "server",
            now = 200,
            survivorWorld = sw,
            worldKnowledge = wkState,
        }))
        equal(socGen.purgedCount, 2, "deadWeak and deadWitness purged; deadAnchor and deadLeader retained")
        truthy(socReg:GetTombstone(deadAnchor.actorId), "social ANCHOR memory pins deadAnchor via npc: prefix")
        truthy(socReg:GetTombstone(deadLeader.actorId), "SurvivorWorld active faction leader pins deadLeader")
        equal(socReg:GetTombstone(deadWeak.actorId), nil, "weak social edge did NOT retain deadWeak")
        equal(socReg:GetTombstone(deadWitness.actorId), nil, "weak memory sourceKey did NOT retain deadWitness")

        local updatedSurvivor = assert(socReg:Get(survivor.actorId))
        equal(updatedSurvivor.social.relationships["actor:soc:dead_weak"], nil,
            "OnBeforePurge compacted weak dead relationship")
        equal(updatedSurvivor.social.aliases["legacy:dead_weak"], nil,
            "OnBeforePurge removed orphaned social alias")
        local anchorRel = assert(updatedSurvivor.social.relationships["npc:actor:soc:dead_anchor"])
        equal(anchorRel.memories, nil, "canonical relationship table omits embedded memories array")
        local anchorMems = Social.GetMemoriesForTarget(updatedSurvivor.social, "npc:actor:soc:dead_anchor")
        equal(anchorMems[1].sourceKey, nil, "weak sourceKey degraded on purge")
        equal(anchorMems[1].sourceDegraded, true, "sourceDegraded marker recorded")

        local swFaction = assert(sw:GetFaction("faction:gc"))
        equal(#swFaction.memberActorIDs, 2, "SurvivorWorld memberActorIDs scrubbed purged weak member")
        equal(wkState.byActor[deadWeak.actorId], nil, "WorldKnowledge dead actor bucket removed on purge")
        equal(wkState.byActor[survivor.actorId].refs["fact:1"].sourceDegraded, true,
            "WorldKnowledge weak sourceActorID degraded cleanly")

        local diag = assert(GC.GetDiagnostics(socReg, {
            now = 250,
            survivorWorld = sw,
            worldKnowledge = wkState,
        }))
        equal(diag.liveActors, 1, "diagnostics reports liveActors")
        equal(diag.tombstones, 2, "diagnostics reports remaining tombstones")
        equal(diag.oldestTombstoneAgeHours, 200, "diagnostics reports tombstone age")
        truthy(diag.tombstoneBytesEstimate > 0, "diagnostics reports tombstone byte estimate")

        -- 5. RuntimeStore startup reconciliation, EveryDays hook, and Kahlua _G.next = nil safety
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.SurvivorWorld = PsychopatzCore.SurvivorWorld or {}
        local prevSW = PsychopatzCore.SurvivorWorld.DefaultRegistry
        PsychopatzCore.SurvivorWorld.DefaultRegistry = sw
        currentWorldHours = 200
        RuntimeStore.Attach(socReg)
        local originalNext = _G.next
        _G.next = nil
        local okSave = pcall(function()
            assert(RuntimeStore.Save())
        end)
        _G.next = originalNext
        truthy(okSave, "RuntimeStore.Save succeeds under _G.next = nil")

        local reloadReg = Actors.NewRegistry()
        RuntimeStore.Attach(reloadReg)
        equal(reloadReg:TombstoneCount(), 2, "RuntimeStore reload reconciles and keeps pinned tombstones")
        equal(reloadReg.gcMeta.generation >= 1, true, "gcMeta generation persisted across save/load")

        -- Daily maintenance hook triggers budgeted GC when world age passes grace
        local dailyDead = assert(reloadReg:Create({ actorId = "actor:gc:daily", identitySeed = "daily" }))
        assert(reloadReg:Retire(dailyDead.actorId, { authority = "server", retiredAt = 200, graceHours = 24 }))
        equal(reloadReg:TombstoneCount(), 3, "daily tombstone added")
        currentWorldHours = 300
        for _, fn in ipairs(dailyCallbacks) do fn() end
        equal(reloadReg:TombstoneCount(), 2, "EveryDays hook swept expired unreferenced tombstone")
        PsychopatzCore.SurvivorWorld.DefaultRegistry = prevSW

        print("PASS psychopatz_actor_gc_mark_sweep_smoke")
    end)

    T.test("actor_identity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local COMMON = T.layerRoot("common_shared")
        local CLIENT = T.layerRoot("runtime_client")
        package.path = table.concat({
            COMMON .. "?.lua",
            CLIENT .. "?.lua",
            package.path,
        }, ";")

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Identity = require "PsychopatzCore/Actors/PsychopatzActorIdentity"
        local Projection = require "PsychopatzCore/Actors/PsychopatzActorProjection"
        local Presentation = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPresentation"

        local registry = Actors.NewRegistry()
        local actor = assert(registry:Create({
            actorId = "dt:caravan:member:1",
            identitySeed = "identity-smoke",
            source = { traderID = "trader:identity:1" },
            extensions = {
                [Identity.EXTENSION] = {
                    canonicalActorID = "actor:identity:1",
                    aliases = { "npcLegacyIdentity", "dtMemberIdentity" },
                    providerID = "DTAbstract",
                    presenceState = "abstract",
                    capabilities = {
                        ["conversation"] = true,
                        ["DT.trade"] = true,
                    },
                },
            },
            providerLease = {
                provider = "DTLive",
                owner = "DynamicTrading",
                state = "abstract",
            },
            world = { position = { x = 100, y = 200, z = 0 } },
        }))

        local resolved, resolution = assert(registry:Resolve("npcLegacyIdentity"))
        assert(resolved.actorId == actor.actorId, "alias resolved wrong actor")
        assert(resolution.canonicalActorID == "actor:identity:1",
            "resolver lost canonical actor ID")
        assert(resolution.aliasKind == "alias", "resolver did not report alias")
        assert(registry:HasReference("trader:identity:1"),
            "source trader reference was not indexed")

        local projected = assert(Projection.ProjectActor(actor, 0, {
            sourceID = "fixture",
            portrait = assert(Actors.Presentation.BuildPortrait(actor)),
            capabilities = {
                conversation = true,
                ["DT.trade"] = true,
            },
        }))
        assert(projected.actorID == "actor:identity:1",
            "projection did not expose canonical actor ID")
        assert(projected.providerState == "abstract"
            and projected.presenceState == "abstract",
            "projection lost abstract presence")
        assert(projected.provider == "DTAbstract",
            "projection lost provider identity while actor was unreleased")
        assert(projected.bodyID == nil, "abstract actor received a body ID")
        assert(projected.aliases and #projected.aliases >= 3,
            "projection aliases were not preserved")

        local store = Projection.NewStore()
        assert(store:ApplySnapshot({
            schema = Projection.SCHEMA,
            schemaVersion = Projection.SCHEMA_VERSION,
            sourceID = "fixture",
            snapshotRevision = 1,
            entries = { projected },
        }))
        local byAlias, aliasInfo = assert(store:Resolve("dtMemberIdentity"))
        assert(byAlias.actorID == "actor:identity:1",
            "client store did not resolve DT member alias")
        assert(aliasInfo.aliasKind == "alias",
            "client store did not report alias resolution")
        assert(store:Get("trader:identity:1").actorID == "actor:identity:1",
            "client store did not resolve trader reference")

        local serialized = assert(registry:Save())
        local restored = Actors.NewRegistry()
        assert(restored:Load(serialized))
        local restoredActor, restoredResolution = assert(
            restored:Resolve("npcLegacyIdentity")
        )
        assert(restoredActor.actorId == actor.actorId
            and restoredResolution.canonicalActorID == "actor:identity:1",
            "save/reload lost actor identity aliases")

        local attached = assert(registry:AttachIdentity(actor.actorId, {
            aliases = { "attached:legacy" },
            providerID = "DTLive",
            project = true,
            capabilities = { ["DT.trade"] = true },
        }))
        assert(attached.extensions[Identity.EXTENSION].project == true,
            "identity attachment did not persist projection hint")
        local attachedActor, attachedResolution = assert(
            registry:Resolve("attached:legacy")
        )
        assert(attachedActor.actorId == actor.actorId
            and attachedResolution.canonicalActorID == "actor:identity:1",
            "identity attachment did not update the live resolver")
        local extended = assert(registry:AttachExtension(
            actor.actorId,
            "PsychopatzCore.SurvivorWorld",
            { factionID = "faction:identity" }
        ))
        assert(extended.extensions["PsychopatzCore.SurvivorWorld"].factionID
            == "faction:identity",
            "generic extension attachment did not persist")

        local world = { ListGroups = function() return {} end }
        local entries = Presentation.BuildActorEntries(world, registry, 0, {
            sourceID = "fixture",
        })
        assert(#entries == 1 and entries[1].actorID == "actor:identity:1",
            "ungrouped active actor was not projected")
        assert(entries[1].capabilities
            and entries[1].capabilities["DT.trade"] == true,
            "projection dropped actor trading capability")

        print("psychopatz_actor_identity_smoke: PASS")
    end)

    T.test("actor_knowledge_sync", function()
        -- End-to-end smoke test for PsychopatzCore unified actor identity exchange
        -- and server-authoritative per-player knowledge sync.
        package.path = "./Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "./Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. "./Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/shared/?.lua;"
            .. "./Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/server/?.lua;"
            .. "./Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/client/?.lua;"
            .. package.path

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual), 2)
            end
        end

        local function assertTruthy(value, label)
            if not value then error((label or "truthy") .. ": expected truthy", 2) end
        end

        local function assertFalsy(value, label)
            if value then error((label or "falsy") .. ": expected falsy", 2) end
        end

        -- Strict Kahlua2-like IsoPlayer userdata mock (rejects field writes).
        local playerProxy = setmetatable({}, {
            __index = {
                getUsername = function() return "alec_user" end,
                getOnlineID = function() return 4 end,
                getDescriptor = function()
                    return setmetatable({}, {
                        __index = {
                            getForename = function() return "Alec" end,
                            getSurname = function() return "Engle" end,
                        },
                        __newindex = function() error("attempted index of non-table (SurvivorDesc)") end,
                    })
                end,
            },
            __newindex = function() error("attempted index of non-table (IsoPlayer)") end,
        })

        local serverListeners = {}
        Events = {
            OnServerCommand = {
                Add = function(fn) serverListeners[#serverListeners + 1] = fn end,
            },
            OnClientCommand = { Add = function() end },
        }
        function triggerEvent(eventName, module, command, args)
            if eventName == "OnServerCommand" then
                for i = 1, #serverListeners do
                    serverListeners[i](module, command, args)
                end
            end
        end
        function getSpecificPlayer() return playerProxy end
        function getPlayer() return playerProxy end
        function getGameTime() return { getWorldAgeHours = function() return 42.5 end } end
        function isClient() return false end
        function isServer() return false end

        PsychopatzCore = {
            COMMAND_MODULE = "PsychopatzCore",
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local Exchange = require "PsychopatzCore/Actors/PsychopatzActorIdentityExchange"
        local Server = require "PsychopatzCore/Actors/PsychopatzActorKnowledgeServer"
        local Client = require "PsychopatzCore/Actors/PsychopatzActorKnowledgeClient"

        -- 1) Identity exchange primitives: exact matching & nickname-else-firstname policy
        assertTruthy(Exchange.ClaimMatchesName("Alec", "Alec Engle"), "first name matches canonical")
        assertTruthy(Exchange.ClaimMatchesName("Alec Engle", "Alec Engle"), "full name matches canonical")
        assertFalsy(Exchange.ClaimMatchesName("Psycho", "Alec Engle"), "false name rejected as lie")

        local dNick, lNick = Exchange.ResolveInitialDisclosedName({ fullName = "Elena Parker", forename = "Elena", nickname = "Ellie" }, 0)
        assertEqual(dNick, "Ellie", "low familiarity prefers nickname when present")
        assertEqual(lNick, "nickname", "level is nickname")

        local dFirst, lFirst = Exchange.ResolveInitialDisclosedName({ fullName = "Elena Parker", forename = "Elena" }, 0)
        assertEqual(dFirst, "Elena", "low familiarity falls back to first name when no nickname")
        assertEqual(lFirst, "first_name", "level is first_name")

        local dFull, lFull = Exchange.ResolveInitialDisclosedName({ fullName = "Elena Parker", forename = "Elena", nickname = "Ellie" }, 30)
        assertEqual(dFull, "Elena Parker (Ellie)", "familiarity >= 25 discloses full name with nickname")
        assertEqual(lFull, "full_name", "level is full_name")

        -- 2) Server <-> Client knowledge sync with mock actor in registry
        local actor = {
            actorId = "actor:trader:1",
            provider = "DTAbstract",
            displayName = "Milagros Masters",
            identity = { forename = "Milagros", surname = "Masters", displayName = "Milagros Masters" },
            factionID = "faction_caravan",
            factionName = "Caravan Guild",
            social = { relationships = {} },
        }
        Server.FallbackActors[actor.actorId] = actor

        local queuedReplies = {}
        local fakeView = {
            spec = { npcID = actor.actorId, context = { npcName = "Stranger", knowledge = {} } },
            session = {
                queueMessage = function(_, speaker, payload)
                    queuedReplies[#queuedReplies + 1] = { speaker = speaker, text = payload.text }
                end,
            },
        }
        PsychopatzCore.Conversation = {
            instance = fakeView,
            GetActiveHost = function(id, srcID)
                local target = tostring(fakeView.spec.npcID or "")
                if target ~= "" and (tostring(id or "") == target or tostring(srcID or "") == target) then
                    return fakeView
                end
                return nil
            end,
        }

        local subscriberHits = 0
        Client.Subscribe(function(id, snap)
            if id == actor.actorId and snap and snap.nameKnown == true then
                subscriberHits = subscriberHits + 1
            end
        end)

        -- 2a) Typed false name triggers lie guard, does NOT disclose name, does NOT persist fake alias
        local lieOk = Client.SubmitIdentityClaim(actor.actorId, {
            kind = "identity_claim",
            claimedName = "Psycho",
        })
        assertTruthy(lieOk, "lie claim handled by Core server")
        assertEqual(Client.Get(actor.actorId), nil, "lie does not disclose actor knowledge")
        assertEqual(actor.knowledge, nil, "lie does not persist fake alias on actor.knowledge")
        assertTruthy(string.find(queuedReplies[#queuedReplies].text, "Don't lie", 1, true),
            "lie guard delivers false-name response")

        -- 2b) Truthful canonical claim persists knowledge, updates view, notifies subscribers
        local trueOk = Client.SubmitIdentityClaim(actor.actorId, {
            kind = "identity_claim",
            claimMode = "canonical",
            claimedName = "Alec Engle",
        })
        assertTruthy(trueOk, "canonical claim accepted by Core server")
        local learned = Client.Get(actor.actorId)
        assertTruthy(learned and learned.nameKnown == true, "client cache learns actor name")
        assertTruthy(type(learned.knownName) == "string" and learned.knownName ~= "", "knownName populated")
        assertEqual(subscriberHits, 1, "knowledge subscriber notified")
        assertEqual(PsychopatzCore.Conversation.instance.spec.context.npcName, learned.knownName,
            "active conversation view context updated with learned name")
        assertTruthy(string.find(queuedReplies[#queuedReplies].text, "Okay Alec, nice to meet you. I'm ", 1, true),
            "truthful claim delivers mutual introduction reply")

        -- 2c) Faction & nickname are exposed from the start (fam=0), while surname stays relationship-gated (fam>=20)
        local okFaction = Client.RequestDisclosure(actor.actorId, "faction")
        assertTruthy(okFaction, "faction disclosed from the start (familiarity 0)")
        assertEqual(Client.Get(actor.actorId).factionName, "Caravan Guild", "faction persisted in Core knowledge")

        local deniedSurname = Client.RequestDisclosure(actor.actorId, "identity_surname")
        assertFalsy(deniedSurname, "surname denied at familiarity 0")
        actor.social.relationships["player:online_4"] = { familiarity = 20 }
        local okSurname = Client.RequestDisclosure(actor.actorId, "identity_surname")
        assertTruthy(okSurname, "surname disclosed at familiarity 20")
        assertEqual(Client.Get(actor.actorId).knownSurname, "Masters", "surname persisted in Core knowledge")

        -- 2d) Bidirectional provider sync (e.g. ProjectHoomans -> Core -> Client)
        local synced, syncedSnap = Server.SyncDisclosedFacts(playerProxy, "npc:hooman:99", {
            identity = {
                displayName = "Jordan Bennett",
                factionID = "faction_ashwood",
                factionName = "Ashwood",
            },
        }, { provider = "ProjectHoomans", requestID = "sync:99" })
        assertTruthy(synced, "provider sync persists into Core")
        assertEqual(syncedSnap.knownName, "Jordan Bennett", "synced name projected by Core")
        assertEqual(syncedSnap.factionName, "Ashwood", "synced faction projected by Core")
        assertEqual(Client.Get("npc:hooman:99").factionName, "Ashwood", "Core client receives synced faction snapshot")

        print("psychopatz_actor_knowledge_sync_smoke: PASS")
    end)

    T.test("actor_lifecycle_tombstone", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.installMemoryStorage()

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

        local function falsy(value, label)
            if value then error(label or "expected falsy") end
        end

        local modDataStore = {}
        ModData = {
            getOrCreate = function(key)
                modDataStore[key] = modDataStore[key] or {}
                return modDataStore[key]
            end,
            get = function(key)
                return modDataStore[key]
            end,
            transmit = function() end,
        }
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }

        local serverFlag = true
        local clientFlag = false
        isServer = function() return serverFlag end
        isClient = function() return clientFlag end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Lifecycle = Actors.Lifecycle
        local Identity = Actors.Identity
        local PlayerIdentity = Actors.PlayerIdentity
        local Persistence = Actors.Persistence
        equal(Actors.Migration, nil, "retired Actors.Migration absent")
        local RuntimeStore = Actors.RuntimeStore
        local Social = Actors.Social
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

        PlayerIdentity.Reset()

        local reg = Actors.NewRegistry()

        -- 1. Create live NPC actor with rich state + aliases + social graph
        local social = Social.NewState({
            relationships = {
                ["actor:friend:1"] = {
                    approval = 45,
                    respect = 30,
                    familiarity = 60,
                    memories = {
                        { id = "mem:1", type = "saved_life", retentionClass = "ANCHOR", salience = 220 },
                    },
                },
            },
        })
        local alice = assert(reg:Create({
            actorId = "actor:l1:alice",
            ownerMod = "ProjectHoomans",
            identitySeed = "l1-alice",
            identity = { displayName = "Alice Mercer" },
            source = { npcID = "hoomans_alice_01" },
            extensions = {
                [Identity.EXTENSION] = {
                    aliases = { "legacy:alice" },
                    providerID = "ProjectHoomans",
                    presenceState = "materialized",
                },
            },
            providerLease = {
                provider = "ProjectHoomans",
                owner = "pnc:runtime",
                state = "materialized",
                bodyID = "zombie:alice:1",
            },
            social = social,
            world = { position = { x = 1200, y = 2400, z = 0 } },
        }))

        equal(alice.lifecycleRevision, 1, "new actor starts with lifecycleRevision == 1")
        local liveProj = assert(reg:ProjectIdentity(alice.actorId))
        equal(liveProj.status, "LIVE", "live actor identity projection status")
        equal(liveProj.lifecycleRevision, 1, "live projection lifecycleRevision")
        equal(liveProj.displayName, "Alice Mercer", "live projection displayName")
        equal(liveProj.hasTombstone, false, "live projection hasTombstone")

        -- 2. Stale revision & materialized lease & client rejection
        local staleLife, staleLifeErr = reg:Retire(alice.actorId, {
            authority = "server",
            expectedLifecycleRevision = 99,
        })
        equal(staleLife, nil, "stale expectedLifecycleRevision rejected")
        equal(staleLifeErr, "lifecycle_revision_conflict", "stale lifecycle revision reason")

        local staleActor, staleActorErr = reg:Retire(alice.actorId, {
            authority = "server",
            expectedActorRevision = 999,
        })
        equal(staleActor, nil, "stale expectedActorRevision rejected")
        equal(staleActorErr, "revision_conflict", "stale actor revision reason")

        local activeBodyRes, activeBodyErr = reg:Retire(alice.actorId, {
            authority = "server",
            requireReleasedLease = true,
        })
        equal(activeBodyRes, nil, "requireReleasedLease blocks active materialized body")
        equal(activeBodyErr, "body_lease_active", "active body reason")

        local clientOptRes, clientOptErr = reg:Retire(alice.actorId, { authority = "client" })
        equal(clientOptRes, nil, "explicit client authority option rejected")
        equal(clientOptErr, "server_authority_required", "explicit client authority error")

        serverFlag = false
        clientFlag = true
        local pureClientRes, pureClientErr = reg:Retire(alice.actorId, { authority = "server" })
        equal(pureClientRes, nil, "pure client runtime rejected even with server flag")
        equal(pureClientErr, "server_authority_required", "pure client rejection reason")
        serverFlag = true
        clientFlag = false

        -- 3. Retire live NPC -> full live state released, compact tombstone created
        local ts, retireErr = reg:Retire(alice.actorId, {
            authority = "server",
            retiredAt = 480.5,
            graceHours = 168,
            reason = "death",
            role = "medic",
        })
        truthy(ts, retireErr)
        equal(reg:Has(alice.actorId), false, "live record deleted after Retire")
        equal(reg:HasReference("legacy:alice"), false, "live identity index cleared after Retire")
        equal(reg:Count(), 0, "live actor count drops to 0")
        equal(reg:TombstoneCount(), 1, "tombstone count becomes 1")

        local tsJson = assert(Json.Encode(ts))
        truthy(#tsJson <= 300, "tombstone JSON stays compact (" .. #tsJson .. " B <= 300)")
        equal(ts.ref, alice.actorId, "tombstone canonical ref")
        equal(ts.kind, "npc", "tombstone kind")
        equal(ts.label, "Alice Mercer", "tombstone label")
        equal(ts.owner, "ProjectHoomans", "tombstone owner")
        equal(ts.rev, 2, "tombstone lifecycleRevision increments to 2")
        equal(ts.graceUntil, 480.5 + 168, "tombstone graceUntil computed")
        equal(ts.personalInventory, nil, "tombstone retains no inventory")
        equal(ts.social, nil, "tombstone retains no outgoing social")
        equal(ts.knowledge, nil, "tombstone retains no knowledge")
        equal(ts.appearance, nil, "tombstone retains no appearance")

        -- Tombstone alias and npc:/actor: prefix resolution
        local retiredProj = assert(reg:ProjectIdentity("npc:" .. alice.actorId))
        equal(retiredProj.status, "RETIRED", "npc: prefixed lookup resolves retired projection")
        equal(retiredProj.displayName, "Alice Mercer", "retired projection preserves label")
        equal(retiredProj.lifecycleRevision, 2, "retired projection carries tombstone rev")
        equal(retiredProj.hasTombstone, true, "retired projection reports tombstone")
        local aliasProj = assert(reg:ProjectIdentity("legacy:alice"))
        equal(aliasProj.ref, alice.actorId, "legacy alias resolves to retired tombstone")

        -- Cannot double-retire unless allowAlreadyRetired, and cannot re-register over tombstone
        local dupRetire, dupRetireErr = reg:Retire(alice.actorId, { authority = "server" })
        equal(dupRetire, nil, "double retire rejected by default")
        equal(dupRetireErr, "already_retired", "double retire reason")
        local idemRetire, idemStatus = reg:Retire(alice.actorId, {
            authority = "server",
            allowAlreadyRetired = true,
        })
        truthy(idemRetire and idemStatus == "already_retired", "allowAlreadyRetired returns tombstone idempotently")

        local reregRes, reregErr = reg:Create({
            actorId = alice.actorId,
            identitySeed = "l1-alice-clone",
        })
        equal(reregRes, nil, "cannot Create/Register over retired tombstone")
        equal(reregErr, "actor_retired", "re-register over tombstone rejected reason")
        local ensureRes, ensureErr = reg:Ensure({
            actorId = alice.actorId,
            identitySeed = "l1-alice-ensure",
        })
        equal(ensureRes, nil, "cannot Ensure over retired tombstone")
        equal(ensureErr, "actor_retired", "ensure over tombstone rejected reason")

        -- Forbidden/unknown tombstone fields fail validation
        for _, badField in ipairs({
            "personalInventory", "social", "memories", "relationships",
            "knowledge", "appearance", "world", "providerLease", "stock", "budget",
        }) do
            local badTs = {
                ref = "actor:bad",
                kind = "npc",
                retiredAt = 10,
                reason = "death",
                rev = 2,
                graceUntil = 178,
            }
            badTs[badField] = {}
            local validBad, badReason = Lifecycle.ValidateTombstone(badTs)
            falsy(validBad, "forbidden tombstone field rejected: " .. badField)
            equal(badReason, "tombstone_field_forbidden", "forbidden field error: " .. badField)
        end

        -- 4. Rollback HardDelete leaves NO tombstone
        local rollbackActor = assert(reg:Create({
            actorId = "actor:l1:rollback_npc",
            identitySeed = "l1-rb",
        }))
        local badHd, badHdErr = reg:HardDelete(rollbackActor.actorId, { authority = "server" })
        equal(badHd, nil, "HardDelete requires explicit valid reason")
        equal(badHdErr, "hard_delete_reason_required", "HardDelete missing reason rejected")

        serverFlag = false
        clientFlag = true
        local clientHd, clientHdErr = reg:HardDelete(rollbackActor.actorId, {
            authority = "server",
            reason = "rollback",
        })
        equal(clientHd, nil, "pure client HardDelete rejected")
        equal(clientHdErr, "server_authority_required", "pure client HardDelete error")
        serverFlag = true
        clientFlag = false

        assert(reg:HardDelete(rollbackActor.actorId, {
            authority = "server",
            reason = "rollback",
        }))
        equal(reg:Has(rollbackActor.actorId), false, "HardDelete removed live actor")
        equal(reg:TombstoneCount(), 1, "HardDelete did NOT create a tombstone")
        equal(reg:ProjectIdentity(rollbackActor.actorId).status, "FORGOTTEN",
            "hard-deleted rollback actor resolves as FORGOTTEN")

        -- 5. Persistent player-character lifecycle without full NPC actor record
        local playerModData = {}
        local mockPlayer = {
            modData = playerModData,
            getModData = function() return playerModData end,
            getUsername = function() return "SurvivorL1" end,
            getOnlineID = function() return 7 end,
            isLocalPlayer = function() return false end,
        }
        local playerKey1 = assert(PlayerIdentity.GetTargetKey(mockPlayer))
        local playerUUID1 = assert(PlayerIdentity.GetCharacterUUID(mockPlayer))
        local pProjLive = assert(reg:ProjectIdentity(playerKey1))
        equal(pProjLive.status, "LIVE", "player character starts LIVE")
        equal(pProjLive.kind, "player", "player character kind")
        equal(pProjLive.lifecycleRevision, 1, "player character starts at lifecycleRevision 1")

        -- Cannot purge a LIVE player identity
        local purgeLiveRes, purgeLiveErr = PlayerIdentity.PurgeRetiredIdentity(
            playerUUID1, "SurvivorL1", { authority = "server" }
        )
        falsy(purgeLiveRes, "cannot purge a LIVE player identity")
        equal(purgeLiveErr, "identity_not_retired", "purge live identity error")

        -- Retire player character (no entry in reg.records required!)
        local pTombstone = assert(reg:Retire(playerKey1, {
            authority = "server",
            label = "SurvivorL1",
            retiredAt = 600,
            graceHours = 48,
            reason = "player_death",
        }))
        equal(pTombstone.kind, "player", "player tombstone kind")
        equal(pTombstone.flags, Lifecycle.FLAG_PLAYER_CHARACTER, "player tombstone flag")
        equal(pTombstone.rev, 2, "player tombstone rev")
        equal(reg:TombstoneCount(), 2, "player retirement adds tombstone cleanly")

        -- Dead player UUID cannot be re-claimed as live character
        local stillIssued, issuedReason = PlayerIdentity.IsIssuedIdentity(playerUUID1, "SurvivorL1")
        falsy(stillIssued, "retired player UUID cannot pass live IsIssuedIdentity check")
        equal(issuedReason, "identity_retired", "retired player UUID check reason")
        local stolenAttemptUUID = assert(PlayerIdentity.GetCharacterUUID(mockPlayer))
        truthy(stolenAttemptUUID ~= playerUUID1, "player carrying retired UUID receives fresh character UUID")

        local pProjRetired = assert(reg:ProjectIdentity(playerKey1))
        equal(pProjRetired.status, "RETIRED", "retired player projection status")
        equal(pProjRetired.displayName, "SurvivorL1", "retired player projection label")
        equal(pProjRetired.lifecycleRevision, 2, "retired player projection lifecycleRevision")

        -- 6. Persistence v3 save/reload + v2 migration + Kahlua _G.next=nil check
        local originalNext = _G.next
        _G.next = nil
        local okSave, savedJson, saveErr = pcall(function()
            return reg:Save()
        end)
        _G.next = originalNext
        truthy(okSave and savedJson, saveErr)
        local decodedWrapper = assert(Json.Decode(savedJson))
        equal(decodedWrapper.schemaVersion, 3, "registry saves as schemaVersion 3")
        equal(#decodedWrapper.tombstones, 2, "both tombstones persisted")

        local freshReg = Actors.NewRegistry()
        local loadOk, loadErr = freshReg:Load(savedJson)
        truthy(loadOk, loadErr)
        equal(freshReg:Count(), 0, "fresh registry has 0 live actors")
        equal(freshReg:TombstoneCount(), 2, "fresh registry restored both tombstones")
        equal(freshReg:ProjectIdentity("legacy:alice").status, "RETIRED", "restored tombstone alias works")
        equal(freshReg:ProjectIdentity(playerKey1).status, "RETIRED", "restored player tombstone works")

        -- v2 legacy registry payload loads cleanly
        local v2Reg = Actors.NewRegistry()
        local v2Actor = assert(v2Reg:Create({
            actorId = "actor:l1:v2_legacy",
            identitySeed = "l1-v2",
        }))
        local v2Payload = assert(Json.Decode(assert(v2Reg:Save())))
        v2Payload.schemaVersion = 2
        v2Payload.tombstones = nil
        v2Payload.lifecycleRevision = nil
        local v2Json = assert(Json.Encode(v2Payload))
        local migratedReg = Actors.NewRegistry()
        assert(migratedReg:Load(v2Json))
        equal(migratedReg:Get("actor:l1:v2_legacy").lifecycleRevision, 1,
            "v2 legacy actor defaults lifecycleRevision to 1")
        local v2Resaved = assert(Json.Decode(assert(migratedReg:Save())))
        equal(v2Resaved.schemaVersion, 3, "v2 payload upgrades to schemaVersion 3 on save")

        -- Malformed/bloated persisted tombstone fails closed on DecodeRegistry
        local corruptPayload = assert(Json.Decode(savedJson))
        corruptPayload.tombstones[1].personalInventory = { stolen = true }
        local badDecode, badDecodeErr = Persistence.DecodeRegistry(assert(Json.Encode(corruptPayload)))
        equal(badDecode, nil, "bloated tombstone in persisted payload fails closed")
        equal(badDecodeErr, "tombstone_field_forbidden", "bloated tombstone rejection reason")

        -- RuntimeStore round-trip with tombstones
        RuntimeStore.Attach(freshReg)
        assert(RuntimeStore.Save())
        local reloadedStoreReg = Actors.NewRegistry()
        RuntimeStore.Attach(reloadedStoreReg)
        equal(reloadedStoreReg:TombstoneCount(), 2, "RuntimeStore reload restores tombstones")

        -- 7. PurgeTombstone transitions RETIRED -> FORGOTTEN and cleans PlayerIdentity
        serverFlag = false
        clientFlag = true
        local clientPurge, clientPurgeErr = Lifecycle.PurgeTombstone(freshReg, alice.actorId, {
            authority = "server",
        })
        equal(clientPurge, nil, "client PurgeTombstone rejected")
        equal(clientPurgeErr, "server_authority_required", "client purge error")
        serverFlag = true
        clientFlag = false

        assert(Lifecycle.PurgeTombstone(freshReg, alice.actorId, { authority = "server" }))
        equal(freshReg:ProjectIdentity(alice.actorId).status, "FORGOTTEN",
            "purged NPC resolves as FORGOTTEN")
        equal(freshReg:ProjectIdentity("legacy:alice").status, "FORGOTTEN",
            "purged NPC alias resolves as FORGOTTEN")

        assert(Lifecycle.PurgeTombstone(freshReg, playerKey1, { authority = "server" }))
        equal(freshReg:ProjectIdentity(playerKey1).status, "FORGOTTEN",
            "purged player resolves as FORGOTTEN")
        local afterPurgeIssued, afterPurgeReason = PlayerIdentity.IsIssuedIdentity(
            playerUUID1, "SurvivorL1", { includeRetired = true }
        )
        falsy(afterPurgeIssued, "purged player identity removed from PlayerIdentity storage")
        equal(afterPurgeReason, "not_issued", "purged player identity not_issued")
        equal(freshReg:TombstoneCount(), 0, "all tombstones purged cleanly")

        print("PASS psychopatz_actor_lifecycle_tombstone_smoke")
    end)
end)

return T.finish("actors.actor_lifecycle_gc")
