-- Consolidated PsychopatzCore domain test suite: storage_persistence/storage_codecs_authority (9 cases)
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("storage_persistence.storage_codecs_authority", function()
    T.test("actor_compact_persistence", function()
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
        local ActorInventory =
            require "PsychopatzCore/Actors/PsychopatzActorInventory"
        local Persistence =
            require "PsychopatzCore/Actors/PsychopatzActorPersistence"
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

        local registry = Actors.NewRegistry()
        local actor, reason = registry:Create({
            actorId = "compact:test:actor",
            identitySeed = "compact-test-seed",
            world = {
                location = { kind = "world", x = 10, y = 20, z = 0 },
            },
        })
        truthy(actor, reason)
        equal(actor.personalInventory.mode, "SEED_ONLY",
            "new actor defaults to seed-only inventory")
        equal(actor.personalInventory.baseline.kind, "default",
            "default starter baseline is symbolic")
        equal(actor.personalInventory.baseline.definitions, nil,
            "default seed payload does not persist starter definitions")

        local saved = assert(registry:Save())
        local wrapper = assert(Json.Decode(saved))
        equal(wrapper.schemaVersion, Persistence.SCHEMA_VERSION, "registry compact schema version")
        equal(wrapper.actors[1].schema, Persistence.ACTOR_SCHEMA,
            "compact actor schema")
        equal(wrapper.actors[1].social, nil, "default social omitted")
        equal(wrapper.actors[1].persona, nil, "default persona omitted")
        equal(wrapper.actors[1].knowledge, nil, "default knowledge omitted")
        equal(wrapper.actors[1].providerLease, nil,
            "default released provider lease omitted")
        equal(wrapper.actors[1].extensions, nil, "empty extensions omitted")
        equal(wrapper.actors[1].ownerMod, nil, "default owner omitted")

        local fresh = Actors.NewRegistry()
        truthy(fresh:Load(saved), "compact registry reload")
        local restored = fresh:Get(actor.actorId)
        truthy(restored, "restored compact actor")
        equal(restored.identity.displayName, actor.identity.displayName,
            "identity parity")
        equal(restored.appearance.resolved.outfit,
            actor.appearance.resolved.outfit, "appearance parity")
        equal(restored.world.location.position.x, 10, "world parity")
        equal(restored.personalInventory.mode, "SEED_ONLY",
            "seed-only survives compact reload")

        -- Simulate a supported v1 registry containing the old FULL actor payload.
        local legacyActor = registry:Get(actor.actorId)
        local legacyLedger = assert(ActorInventory.Decode(
            legacyActor.personalInventory))
        legacyActor.personalInventory = assert(legacyLedger:ToPayload("FULL"))
        equal(legacyActor.personalInventory.mode, "FULL",
            "legacy fixture is full")
        local legacySerialized = assert(Json.Encode({
            schema = Persistence.SCHEMA,
            schemaVersion = 1,
            revision = 17,
            actors = { legacyActor },
        }))

        local migrated = Actors.NewRegistry()
        truthy(migrated:Load(legacySerialized), "v1 registry loads")
        equal(migrated:Get(actor.actorId).personalInventory.mode, "FULL",
            "v1 load preserves full payload in memory")
        local migratedSaved = assert(migrated:Save())
        local migratedWrapper = assert(Json.Decode(migratedSaved))
        equal(migratedWrapper.schemaVersion, Persistence.SCHEMA_VERSION, "v1 rewrites as current schema")
        equal(migratedWrapper.actors[1].personalInventory.mode, "SEED_ONLY",
            "unchanged legacy full inventory safely compacts")
        equal(migratedWrapper.actors[1].personalInventory.baseline.kind,
            "default", "legacy full compacts to default baseline")

        -- A genuine durable item delta must never be guessed away.
        local changed = registry:Get(actor.actorId)
        local changedLedger = assert(ActorInventory.Decode(
            changed.personalInventory))
        truthy(changedLedger:Add({
            itemId = changed.actorId .. ":found:bandage",
            fullType = "Base.Bandage",
            metadata = { source = "compact-regression" },
        }), "add durable item")
        changed.personalInventory = assert(changedLedger:ToPayload("FULL"))
        local changedLegacy = assert(Json.Encode({
            schema = Persistence.SCHEMA,
            schemaVersion = 1,
            revision = 18,
            actors = { changed },
        }))
        local changedRegistry = Actors.NewRegistry()
        truthy(changedRegistry:Load(changedLegacy), "changed legacy loads")
        local changedSaved = assert(changedRegistry:Save())
        local changedWrapper = assert(Json.Decode(changedSaved))
        equal(changedWrapper.actors[1].personalInventory.mode, "FULL",
            "changed legacy full retained rather than losing state")
        local changedRoundTrip = Actors.NewRegistry()
        truthy(changedRoundTrip:Load(changedSaved), "changed v2 reload")
        local changedLedgerReloaded = assert(ActorInventory.Decode(
            changedRoundTrip:Get(actor.actorId).personalInventory))
        truthy(changedLedgerReloaded:Get(
            changed.actorId .. ":found:bandage"), "durable item survives migration")

        print("psychopatz_actor_compact_persistence_smoke: PASS")
    end)

    T.test("actor_persistence_appearance_contract", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local ActorInventory = require "PsychopatzCore/Actors/PsychopatzActorInventory"
        local Persistence = require "PsychopatzCore/Actors/PsychopatzActorPersistence"
        local Presentation = require "PsychopatzCore/Actors/PsychopatzActorPresentation"

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
            return value
        end

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function forbiddenStarter(fullType)
            return fullType == "Base.Tshirt"
                or fullType == "Base.Trousers"
                or fullType == "Base.Shoes"
        end

        local registry = Actors.NewRegistry()
        local actor, reason = registry:Create({
            actorId = "appearance-contract:test:actor",
            identitySeed = "appearance-contract-seed",
            world = {
                location = { kind = "world", x = 10, y = 20, z = 0 },
            },
        })
        truthy(actor, reason)

        for _, starter in ipairs(ActorInventory.DefaultStarters()) do
            if forbiddenStarter(starter.fullType) then
                error("default starter still uses an invalid runtime item: "
                    .. tostring(starter.fullType))
            end
        end

        local portrait = truthy(Presentation.BuildPortrait(actor))
        for _, fullType in pairs(portrait.equipment.worn or {}) do
            if forbiddenStarter(fullType) then
                error("portrait equipment still uses an invalid runtime item: "
                    .. tostring(fullType))
            end
        end
        if forbiddenStarter(portrait.appearance.outfit) then
            error("generated appearance still uses an abstract outfit label: "
                .. tostring(portrait.appearance.outfit))
        end
        truthy(portrait.appearance.outfitItemSpecs,
            "generated appearance must carry concrete outfit item specs")
        truthy(portrait.appearance.skinTexture,
            "generated appearance must carry a valid body texture")
        truthy(portrait.appearance.hairModel,
            "generated appearance must carry a valid human hair model")
        truthy(portrait.appearance.skinColor.r,
            "generated appearance must carry a numeric skin color")
        truthy(portrait.appearance.hairColor.r,
            "generated appearance must carry a numeric hair color")

        local originalNext = next
        _G.next = nil
        local ok, saved, saveReason = pcall(function()
            return registry:Save()
        end)
        _G.next = originalNext
        if not ok then error("registry save raised with Kahlua-safe table iteration: "
            .. tostring(saved)) end
        truthy(saved, saveReason)

        local legacyLedger = truthy(ActorInventory.CreateForActor(
            actor.actorId,
            actor.identity.identitySeed,
            {
                starterItems = {
                    {
                        fullType = "Base.Tshirt",
                        quantity = 1,
                        wornSlot = "Torso_Upper",
                    },
                },
            }
        ))
        local legacy = {
            schema = actor.schema,
            schemaVersion = actor.schemaVersion,
            actorId = actor.actorId .. ":legacy",
            ownerMod = actor.ownerMod,
            revision = actor.revision,
            identity = actor.identity,
            appearance = actor.appearance,
            personalInventory = legacyLedger:ToPayload("FULL"),
        }
        local migrated = truthy(Persistence.DecodeActor(legacy))
        local migratedItems = truthy(ActorInventory.Decode(
            migrated.personalInventory)):List()
        for _, item in ipairs(migratedItems) do
            if forbiddenStarter(item.fullType) then
                error("legacy inventory was not migrated to a valid runtime item")
            end
        end

        print("psychopatz_actor_persistence_appearance_contract_smoke: PASS")
    end)

    T.test("hotplug_save_matrix", function()
        -- uses shared kernel T
        T.addPackagePaths()

        -- Hot-Plug / Save Migration and Removal Matrix Smoke Test (P6)
        --
        -- Exercises the complete cross-adopter lifecycle matrix:
        -- 1. Core + DT create/save/reload.
        -- 2. Add Hoomans to that save -> verify same actor IDs, identity, base relationship, memories, no duplicate actors.
        -- 3. Exercise Hoomans extensions/capabilities -> coexistence of DT and Hoomans extensions.
        -- 4. Remove Hoomans and reload -> DT remains healthy, shared state unchanged, inactive Hoomans extension preserved.
        -- 5. Re-add Hoomans -> verify Hoomans extension data recovered intact.
        -- 6. Reverse matrix: Core + Hoomans create/save/reload -> add DT -> remove DT -> re-add DT.
        -- 7. Repeated migration and reload is strictly idempotent.
        -- 8. Migration conflicts fail visibly without destructive reset.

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

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = Actors.Social
        equal(Actors.Migration, nil, "retired Actors.Migration absent")
        local Semantics = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local PackRegistry = Semantics.PackRegistry

        local function deepCopy(orig)
            if type(orig) ~= "table" then return orig end
            local copy = {}
            for k, v in pairs(orig) do
                copy[k] = deepCopy(v)
            end
            return copy
        end

        print("--- Step 1: Core + DT create/save/reload ---")
        PackRegistry.Reset()

        -- Create DT trader actor
        local reg = Actors.NewRegistry()
        local traderActor, createErr = reg:Create({
            actorId = "trader_marcus",
            identitySeed = "seed_marcus_caravan",
            provider = "DTAbstract",
            providerLease = {
                leaseId = "lease_marcus_01",
                provider = "DTAbstract",
                ownerMod = "DynamicTrading",
                status = "active",
            },
            x = 100, y = 200, z = 0,
        })
        truthy(traderActor, "Trader actor created: " .. tostring(createErr))

        -- Set up initial social relationship in Core
        local socialState, stateErr = Social.NewState({
            relationships = {
                ["player:user:Bob"] = {
                    approval = 20,
                    respect = 15,
                    familiarity = 10,
                    memories = { { id = "met_at_crossroads" } },
                },
            },
        })
        truthy(socialState, "Initial socialState created: " .. tostring(stateErr))

        -- DT attaches DT commercial extension
        Social.SetExtension(socialState, "player:user:Bob", "dynamictrading", {
            totalTrades = 5,
            totalSpent = 1200,
            traderType = "caravan",
        }, "server")

        -- Record a commercial trade event raising approval
        Social.RecordAuthorizedEvent(socialState, {
            authorized = true,
            authority = "server",
            eventID = "trade_completed_01",
            targetKey = "player:user:Bob",
            kind = "trade",
            approvalDelta = 5,
            familiarityDelta = 5,
            memory = "successful_bulk_trade",
        })

        local relBob = Social.Get(socialState, "player:user:Bob")
        truthy(relBob, "Bob relationship retrieved")
        equal(relBob.approval, 25, "Bob approval after trade")
        equal(relBob.familiarity, 15, "Bob familiarity after trade")
        local dtExt = Social.GetExtension(socialState, "player:user:Bob", "dynamictrading")
        truthy(dtExt and dtExt.totalTrades == 5, "DT extension present before save")

        -- Simulate save to persistent payload
        local savedActorPayload = reg:Save()
        local savedSocialPayload = Social.ToPayload(socialState)

        -- Simulate reload (clean state, reload from saved payload)
        reg = Actors.NewRegistry()
        local restoreOk, restoreErr = reg:Load(savedActorPayload)
        truthy(restoreOk, "Registry restored from payload: " .. tostring(restoreErr))

        local reloadedTrader = reg:Get("trader_marcus")
        truthy(reloadedTrader, "Trader actor reloaded")
        equal(reloadedTrader.identity.identitySeed, "seed_marcus_caravan", "Identity seed preserved")

        local reloadedSocialState, socialErr = Social.FromPayload(deepCopy(savedSocialPayload))
        truthy(reloadedSocialState, "Social state restored: " .. tostring(socialErr))
        local reloadedBob = Social.Get(reloadedSocialState, "player:user:Bob")
        equal(reloadedBob.approval, 25, "Approval preserved after reload")
        equal(reloadedBob.familiarity, 15, "Familiarity preserved after reload")
        local reloadedDtExt = Social.GetExtension(reloadedSocialState, "player:user:Bob", "dynamictrading")
        truthy(reloadedDtExt and reloadedDtExt.totalTrades == 5, "DT extension preserved after reload")

        print("--- Step 2: Add Project Hoomans to existing save ---")
        -- Hoomans initializes. It checks the existing actor in Core Registry.
        local hoomansSeenActor = reg:Get("trader_marcus")
        truthy(hoomansSeenActor, "Hoomans recognizes existing trader by canonical actor ID")
        equal(hoomansSeenActor.actorId, "trader_marcus", "Canonical actor ID matches")
        equal(#reg:List(), 1, "Exactly one actor in registry, no duplicate created")

        -- Hoomans inspects relationship from Core Social
        local hoomansSeenRel = Social.Get(reloadedSocialState, "player:user:Bob")
        equal(hoomansSeenRel.approval, 25, "Hoomans observes identical approval")
        equal(hoomansSeenRel.familiarity, 15, "Hoomans observes identical familiarity")
        truthy(#hoomansSeenRel.memories > 0, "Memories observed")

        print("--- Step 3: Exercise Hoomans extensions and capabilities ---")
        -- Hoomans attaches its own extension side-by-side with DT's extension
        Social.SetExtension(reloadedSocialState, "player:user:Bob", "projecthoomans", {
            bond = "friend",
            morale = 85,
            conduct = { honoredAgreements = 2 },
        }, "server")

        -- Hoomans records a social interaction raising approval and familiarity
        Social.RecordAuthorizedEvent(reloadedSocialState, {
            authorized = true,
            authority = "server",
            eventID = "social_conversation_01",
            targetKey = "player:user:Bob",
            kind = "conversation",
            approvalDelta = 5,
            familiarityDelta = 10,
            memory = "shared_camp_story",
        })

        -- Both extensions coexist
        local coexRel = Social.Get(reloadedSocialState, "player:user:Bob")
        equal(coexRel.approval, 30, "Approval raised by Hoomans interaction")
        equal(coexRel.familiarity, 25, "Familiarity raised by Hoomans interaction")
        local coexDtExt = Social.GetExtension(reloadedSocialState, "player:user:Bob", "dynamictrading")
        local coexHoomansExt = Social.GetExtension(reloadedSocialState, "player:user:Bob", "projecthoomans")
        truthy(coexDtExt and coexDtExt.totalTrades == 5, "DT extension intact alongside Hoomans")
        truthy(coexHoomansExt and coexHoomansExt.bond == "friend", "Hoomans extension intact alongside DT")

        -- Save state with both extensions
        local savedBothPayload = Social.ToPayload(reloadedSocialState)
        local savedBothActorPayload = reg:Save()

        print("--- Step 4: Remove Project Hoomans and reload ---")
        -- Simulate Hoomans removed from mod list: PNC = nil, only Core + DT active.
        reg = Actors.NewRegistry()
        reg:Load(savedBothActorPayload)

        local dtOnlySocialState = Social.FromPayload(deepCopy(savedBothPayload))
        local dtBobRel = Social.Get(dtOnlySocialState, "player:user:Bob")
        equal(dtBobRel.approval, 30, "DT observes unchanged base approval (30)")
        equal(dtBobRel.familiarity, 25, "DT observes unchanged base familiarity (25)")

        -- Inactive Hoomans extension is PRESERVED, not deleted
        local preservedHoomansExt = Social.GetExtension(dtOnlySocialState, "player:user:Bob", "projecthoomans")
        truthy(preservedHoomansExt and preservedHoomansExt.bond == "friend", "Inactive Hoomans extension preserved in Core Social")

        -- DT executes another trade while Hoomans is inactive
        Social.SetExtension(dtOnlySocialState, "player:user:Bob", "dynamictrading", {
            totalTrades = 6,
            totalSpent = 1500,
            traderType = "caravan",
        }, "server")
        Social.RecordAuthorizedEvent(dtOnlySocialState, {
            authorized = true,
            authority = "server",
            eventID = "trade_completed_02",
            targetKey = "player:user:Bob",
            kind = "trade",
            approvalDelta = 2,
        })

        -- Save updated state
        local savedDtOnlyPayload = Social.ToPayload(dtOnlySocialState)

        print("--- Step 5: Re-add Project Hoomans and verify extension recovery ---")
        -- Hoomans re-added to game.
        local restoredBothState = Social.FromPayload(deepCopy(savedDtOnlyPayload))
        local restoredRelBob = Social.Get(restoredBothState, "player:user:Bob")
        equal(restoredRelBob.approval, 32, "Approval reflects trades executed while Hoomans was absent")

        local recoveredHoomansExt = Social.GetExtension(restoredBothState, "player:user:Bob", "projecthoomans")
        truthy(recoveredHoomansExt, "Hoomans extension recovered")
        equal(recoveredHoomansExt.bond, "friend", "Hoomans bond recovered intact")
        equal(recoveredHoomansExt.morale, 85, "Hoomans morale recovered intact")

        local updatedDtExt = Social.GetExtension(restoredBothState, "player:user:Bob", "dynamictrading")
        equal(updatedDtExt.totalTrades, 6, "DT extension has latest trades")

        print("--- Step 6: Reverse Matrix: Core + Hoomans -> Add DT -> Remove DT -> Re-add DT ---")
        reg = Actors.NewRegistry()

        -- Create Hoomans NPC
        local hoomansActor = reg:Create({
            actorId = "hoomans_clara",
            identitySeed = "seed_clara_doctor",
            provider = "PsychopatzCore",
            x = 50, y = 60, z = 0,
        })
        truthy(hoomansActor, "Clara created in Hoomans")

        local claraSocial = Social.NewState({
            relationships = {
                ["player:user:Bob"] = {
                    approval = 40,
                    respect = 50,
                    familiarity = 30,
                },
            },
        })
        Social.SetExtension(claraSocial, "player:user:Bob", "projecthoomans", {
            bond = "companion",
            morale = 90,
        }, "server")

        local claraSaved = Social.ToPayload(claraSocial)
        local claraActorSaved = reg:Save()

        -- Add DT to save
        reg = Actors.NewRegistry()
        reg:Load(claraActorSaved)
        local claraWithDT = Social.FromPayload(deepCopy(claraSaved))

        -- DT reads price context / relationship without modifying or forking
        local claraRelForDT = Social.Get(claraWithDT, "player:user:Bob")
        equal(claraRelForDT.approval, 40, "DT observes Clara approval 40")
        equal(#reg:List(), 1, "No duplicate actor when DT added")

        -- Remove DT, re-add DT: Clara remains intact
        local claraDTPost = Social.FromPayload(deepCopy(Social.ToPayload(claraWithDT)))
        local claraExtPost = Social.GetExtension(claraDTPost, "player:user:Bob", "projecthoomans")
        equal(claraExtPost.bond, "companion", "Clara companion bond preserved throughout DT lifecycle")

        print("--- Step 7: Repeated Load/Migration Idempotence ---")
        local currentPayload = deepCopy(savedDtOnlyPayload)
        for iteration = 1, 5 do
            local state = Social.FromPayload(currentPayload)
            equal(Social.Get(state, "player:user:Bob").approval, 32, "Idempotent approval at iteration " .. iteration)
            truthy(Social.GetExtension(state, "player:user:Bob", "projecthoomans") ~= nil, "Idempotent hoomans ext at iteration " .. iteration)
            truthy(Social.GetExtension(state, "player:user:Bob", "dynamictrading") ~= nil, "Idempotent dt ext at iteration " .. iteration)
            currentPayload = Social.ToPayload(state)
        end

        print("psychopatz_hotplug_save_matrix_smoke: PASS")
    end)

    T.test("storage_authority_and_recovery", function()
        -- Offline smoke test: A/B slot corruption recovery, strict schema version reset,
        -- WorldAnchor UUID isolation for identical save names, orphan world prune,
        -- dirty-shard time-budgeted pump + OnSave full flush, and SP/MP authority rules.
        -- uses shared kernel T
        T.addPackagePaths()

        local roleClient, roleServer = false, false
        isClient = function() return roleClient end
        isServer = function() return roleServer end

        local eventHandlers = {}
        Events = setmetatable({}, {
            __index = function(t, k)
                local h = {
                    Add = function(fn)
                        eventHandlers[k] = eventHandlers[k] or {}
                        eventHandlers[k][#eventHandlers[k] + 1] = fn
                    end,
                }
                rawset(t, k, h)
                return h
            end,
        })

        local function fireEvent(name, ...)
            local list = eventHandlers[name] or {}
            for i = 1, #list do list[i](...) end
        end

        local fakeModData = {}
        ModData = {
            getOrCreate = function(key)
                fakeModData[key] = fakeModData[key] or {}
                return fakeModData[key]
            end,
        }

        local fakeSaveName = "MyDuplicateSave"
        getWorld = function()
            return { getWorld = function() return fakeSaveName end }
        end

        local Storage = require "PsychopatzCore/Storage/PsychopatzStorage"
        local Backend = Storage.Backend
        local MemoryBackend = Storage.MemoryBackend
        local WorldAnchor = Storage.WorldAnchor
        local WorldCatalog = Storage.WorldCatalog
        local StoreManager = Storage.StoreManager

        local mem = MemoryBackend.new()
        Backend.setOverride(mem)

        -- 1. WorldAnchor UUID isolation: two identical save names never collide
        do
            StoreManager.reset()
            local save1Anchor, save2Anchor = {}, {}
            local uuid1, created1 = WorldAnchor.resolveOrCreate({ anchorTable = save1Anchor, seedHint = "MyDuplicateSave" })
            local uuid2, created2 = WorldAnchor.resolveOrCreate({ anchorTable = save2Anchor, seedHint = "MyDuplicateSave" })
            T.truthy(created1 and created2, "both fresh saves mint UUIDs")
            T.truthy(uuid1 ~= uuid2, "identical save names produce distinct worldUuids")

            -- Re-resolving existing anchor returns identical UUID
            local uuid1Again, created1Again = WorldAnchor.resolveOrCreate({ anchorTable = save1Anchor })
            T.equal(uuid1Again, uuid1, "stable UUID on reload")
            T.falsy(created1Again, "existing anchor is not recreated")

            -- Mount world 1, write data, flush
            StoreManager.mountWorld(uuid1, { saveName = "MyDuplicateSave" })
            local val1 = "world-one-secret"
            StoreManager.registerStore({
                storeId = "core.iso_test",
                namespace = "core",
                scope = "world",
                baseName = "iso",
                schemaVersion = 1,
                onEncode = function(w) w:beginSection(1, 0):writeString(val1) end,
                onDecode = function(r) return r:readString() end,
            })
            StoreManager.markDirty("core.iso_test")
            StoreManager.flushAll()

            -- Mount world 2, confirm world 1 data is invisible
            StoreManager.mountWorld(uuid2, { saveName = "MyDuplicateSave" })
            local loadedIn2, statusIn2 = StoreManager.loadShard("core.iso_test")
            T.equal(loadedIn2, nil, "world 2 isolated from world 1")
            T.equal(statusIn2, "missing")

            val1 = "world-two-secret"
            StoreManager.markDirty("core.iso_test")
            StoreManager.flushAll()

            -- Refuse pruning active world 2; allow pruning inactive orphan world 1
            local pruneActiveOk, pruneActiveErr = StoreManager.pruneWorld(uuid2)
            T.falsy(pruneActiveOk, "refuse pruning active world")
            T.equal(pruneActiveErr, "cannot_prune_active_world")

            local worldsBefore = StoreManager.listWorlds().worlds
            T.truthy(worldsBefore[uuid1] and worldsBefore[uuid2], "both worlds indexed in worlds/index.json")

            local pruneOk, deletedCount = StoreManager.pruneWorld(uuid1)
            T.truthy(pruneOk, "orphan world pruned safely")
            T.truthy(deletedCount >= 2, "deleted shard/manifest files")
            T.falsy(StoreManager.listWorlds().worlds[uuid1], "pruned world removed from index")
            T.truthy(StoreManager.listWorlds().worlds[uuid2], "active world preserved")
        end

        -- 2. A/B double-buffered corruption recovery & strict version mismatch reset
        do
            StoreManager.reset()
            local uuid = WorldAnchor.resolveOrCreate({ anchorTable = {} })
            StoreManager.mountWorld(uuid, { saveName = "RecoveryTest" })

            local payload = "gen-1-good"
            local resetReasons = {}
            StoreManager.registerStore({
                storeId = "core.ab_test",
                namespace = "core",
                scope = "world",
                baseName = "ab",
                schemaVersion = 1,
                onEncode = function(w) w:beginSection(1, 0):writeString(payload) end,
                onDecode = function(r) return r:readString() end,
                onReset = function(reason) resetReasons[#resetReasons + 1] = reason end,
            })

            -- Commit gen 1 -> .b.bin, then commit gen 2 -> .a.bin
            local ok1, _, gen1 = StoreManager.commitShard("core.ab_test")
            T.truthy(ok1 and gen1 == 1)
            payload = "gen-2-newer"
            local ok2, _, gen2 = StoreManager.commitShard("core.ab_test")
            T.truthy(ok2 and gen2 == 2)

            local base = "worlds/" .. uuid .. "/core/ab"
            T.truthy(Backend.exists(base .. ".b.bin") and Backend.exists(base .. ".a.bin"), "both A and B slots exist")

            -- Normal load picks gen 2 (.a.bin)
            local loaded, st = StoreManager.loadShard("core.ab_test")
            T.equal(loaded, "gen-2-newer")
            T.equal(st, "ok")

            -- Simulate interrupted/corrupt write in slot A (.a.bin) -> falls back to gen 1 (.b.bin)
            mem:truncateFile(base .. ".a.bin", 32)
            local recVal, recStatus = StoreManager.loadShard("core.ab_test")
            T.equal(recVal, "gen-1-good", "recovers previous valid slot B")
            T.equal(recStatus, "recovered")
            T.equal(StoreManager.getDiagnostics().recoveries, 1)

            -- Flip a byte inside slot B (.b.bin) -> CRC32 fails on both -> clean reset
            mem:flipByte(base .. ".b.bin", 35)
            local badVal, badStatus = StoreManager.loadShard("core.ab_test")
            T.equal(badVal, nil)
            T.equal(badStatus, "corrupt_reset")
            T.equal(resetReasons[#resetReasons], "corrupt_reset")

            -- Commit fresh valid slot under v1, then re-register store as v2 -> strict mismatch reset
            payload = "v1-fresh"
            StoreManager.commitShard("core.ab_test")
            StoreManager.registerStore({
                storeId = "core.ab_test",
                namespace = "core",
                scope = "world",
                baseName = "ab",
                schemaVersion = 2,
                onEncode = function(w) w:beginSection(1, 0):writeString(payload) end,
                onDecode = function(r) return r:readString() end,
                onReset = function(reason) resetReasons[#resetReasons + 1] = reason end,
            })
            local v2Val, v2Status = StoreManager.loadShard("core.ab_test")
            T.equal(v2Val, nil)
            T.equal(v2Status, "schema_version_mismatch")
            T.equal(resetReasons[#resetReasons], "schema_version_mismatch")
        end

        -- 3. Bucketed dirty-shard time-budgeted pump + OnSave full flush
        do
            StoreManager.reset()
            local clock = 0
            StoreManager.setClock(function() return clock end)

            local uuid = WorldAnchor.resolveOrCreate({ anchorTable = {} })
            StoreManager.mountWorld(uuid, { saveName = "BudgetTest" })

            local writtenBuckets = {}
            StoreManager.registerStore({
                storeId = "core.actors",
                namespace = "core",
                scope = "world",
                baseName = "actors",
                bucketCount = 8,
                hotCold = true,
                priority = 20,
                schemaVersion = 1,
                onEncode = function(w, tier, bucketIdx)
                    clock = clock + 2 -- simulate 2ms per shard write
                    writtenBuckets[#writtenBuckets + 1] = tostring(tier) .. ":" .. tostring(bucketIdx)
                    w:beginSection(1, 0):writeU16(bucketIdx)
                end,
                onDecode = function(r) return r:readU16() end,
            })

            WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Crowbar", true)
            for b = 0, 5 do
                StoreManager.markDirty("core.actors", "hot", b)
            end
            T.equal(StoreManager.getDirtyCount(), 7, "1 catalog + 6 dirty buckets")

            -- Budget 3ms: flushes catalog + at most 2 shards (2ms each -> stops after 2nd shard at 4ms >= 3ms)
            local flushed1 = StoreManager.pump(3)
            T.truthy(flushed1 >= 1 and flushed1 < 7, "budgeted pump stops early: " .. tostring(flushed1))
            T.falsy(WorldCatalog.isDirty(), "WorldCatalog always flushes first")
            T.truthy(StoreManager.getDirtyCount() > 0, "remaining buckets stay queued")

            -- Trigger Events.OnSave -> drains 100% of remaining dirty shards
            fireEvent("OnSave")
            T.equal(StoreManager.getDirtyCount(), 0, "OnSave drains all dirty shards")
            T.equal(#writtenBuckets, 6, "all 6 dirty buckets committed")
            StoreManager.setClock(nil)
        end

        -- 4. Dedicated server authority vs pure MP client read-only enforcement
        do
            StoreManager.reset()
            -- Dedicated server: isServer=true, isClient=false
            roleServer, roleClient = true, false
            local srvUuid = WorldAnchor.resolveOrCreate({ anchorTable = {} })
            T.truthy(WorldAnchor.isValidUuid(srvUuid), "dedicated server mints WorldAnchor")
            StoreManager.mountWorld(srvUuid, { saveName = "DedicatedMP" })

            StoreManager.registerStore({
                storeId = "trading.traders",
                namespace = "trading",
                scope = "world",
                baseName = "traders",
                schemaVersion = 1,
                onEncode = function(w) w:beginSection(1, 0):writeString("server-ok") end,
                onDecode = function(r) return r:readString() end,
            })
            StoreManager.registerStore({
                storeId = "core.convo_ui",
                namespace = "core",
                scope = "world",
                baseName = "convo_ui",
                clientLocal = true,
                schemaVersion = 1,
                onEncode = function(w) w:beginSection(1, 0):writeString("client-chat") end,
                onDecode = function(r) return r:readString() end,
            })
            T.truthy(StoreManager.commitShard("trading.traders"), "dedicated server writes world store")

            -- Switch to pure MP client: isClient=true, isServer=false
            roleServer, roleClient = false, true
            local cliAnchor, cliAnchorErr = WorldAnchor.resolveOrCreate({ anchorTable = {} })
            T.falsy(cliAnchor, "pure client cannot create WorldAnchor")
            T.equal(cliAnchorErr, "client_anchor_forbidden")

            -- Client receives server's worldUuid via OnServerCommand
            fireEvent("OnServerCommand", WorldAnchor.COMMAND_MODULE, WorldAnchor.COMMAND_SYNC, {
                schemaVersion = 1,
                worldUuid = srvUuid,
            })
            T.equal(StoreManager.getMountedWorldUuid(), srvUuid, "client mounted worldUuid from server sync")

            -- Client writes to authoritative world store are rejected
            local cMarkOk, cMarkErr = StoreManager.markDirty("trading.traders")
            T.falsy(cMarkOk, "client markDirty rejected")
            T.equal(cMarkErr, "client_write_forbidden")

            local cCommitOk, cCommitErr = StoreManager.commitShard("trading.traders")
            T.falsy(cCommitOk, "client commitShard rejected")
            T.equal(cCommitErr, "client_write_forbidden")

            local cPruneOk, cPruneErr = StoreManager.pruneWorld("w-00000000-00000000-00000000")
            T.falsy(cPruneOk, "client pruneWorld rejected")
            T.equal(cPruneErr, "client_prune_forbidden")
            T.equal(StoreManager.getDiagnostics().authorityRejects, 3)

            -- Client CAN write local JSON stores and explicitly marked clientLocal per-world caches
            local locOk = StoreManager.saveLocalJson("core", "settings/audio.json", { playerSpeechTTS = true })
            T.truthy(locOk, "client writes local JSON")
            local locRead = StoreManager.loadLocalJson("core", "settings/audio.json")
            T.equal(locRead.playerSpeechTTS, true)

            local cliLocalOk = StoreManager.commitShard("core.convo_ui")
            T.truthy(cliLocalOk, "client writes clientLocal per-world UI cache")
            T.equal(StoreManager.loadShard("core.convo_ui"), "client-chat")
        end

        -- 5. Bug 1 regression: A/B even-generation WorldCatalog & manifest must never roll back to stale slot B
        do
            roleServer, roleClient = false, false
            StoreManager.reset()
            local uuid = WorldAnchor.resolveOrCreate({ anchorTable = {} })
            StoreManager.mountWorld(uuid, { saveName = "ABPureDecode" })

            -- Gen 1 -> catalog.b.bin + manifest.b.bin
            local id1 = WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Gen1Item", true)
            T.truthy(id1)
            StoreManager.flushAll()

            -- Gen 2 -> catalog.a.bin + manifest.a.bin (higher generation in slot A)
            local id2 = WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Gen2Item", true)
            T.truthy(id2)
            StoreManager.registerStore({
                storeId = "core.ab_gen2", namespace = "core", scope = "world",
                baseName = "ab_gen2", schemaVersion = 1,
                onEncode = function(w) w:beginSection(1, 0):writeU16(42) end,
                onDecode = function(r) return r:readU16() end,
            })
            StoreManager.commitShard("core.ab_gen2")
            StoreManager.commitShard("core.ab_gen2")
            StoreManager.flushAll()

            -- Unmount & remount: slot A (gen 2) is probed first, slot B (gen 1) second.
            -- Pure decoding must keep gen 2 live state intact.
            StoreManager.unmountWorld()
            T.equal(StoreManager.getMountedWorldUuid(), nil, "unmountWorld clears mountedUuid")
            T.equal(WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Gen2Item", false), nil, "unmountWorld resets WorldCatalog")

            StoreManager.mountWorld(uuid, { saveName = "ABPureDecode" })
            T.equal(WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Gen2Item", false), id2,
                "remount keeps gen 2 WorldCatalog entry instead of rolling back to slot B gen 1")
            T.equal(WorldCatalog.getValue(WorldCatalog.DOMAINS.ITEMS, id2), "Base.Gen2Item")

            -- Corrupt slot B payload so CRC fails after decode: gen 2 must remain unpolluted
            mem:flipByte("worlds/" .. uuid .. "/catalog.b.bin", 36)
            StoreManager.mountWorld(uuid, { saveName = "ABPureDecode" })
            T.equal(WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Gen2Item", false), id2,
                "corrupt slot B does not pollute live WorldCatalog")
        end

        -- 6. Bug 3 regression: OnPostSave manifest ordering, OnMainMenuEnter unmount, MP client WorldAnchorRequest
        do
            roleServer, roleClient = false, false
            StoreManager.reset()
            local uuid = WorldAnchor.resolveOrCreate({ anchorTable = {} })
            StoreManager.mountWorld(uuid, { saveName = "LifecycleOrder" })

            StoreManager.registerStore({
                storeId = "core.late_save", namespace = "core", scope = "world",
                baseName = "late_save", schemaVersion = 1,
                onEncode = function(w) w:beginSection(1, 0):writeString("saved-in-OnSave") end,
                onDecode = function(r) return r:readString() end,
            })

            -- Simulate a feature mod committing during OnSave, followed by PZ's duplicate OnPostSave (GameWindow.java:784,792)
            fireEvent("OnSave")
            StoreManager.commitShard("core.late_save")
            fireEvent("OnPostSave")
            local writesAfterFirstPostSave = mem.writeCount
            fireEvent("OnPostSave")
            T.equal(mem.writeCount, writesAfterFirstPostSave,
                "second duplicate OnPostSave skips redundant manifest/index disk writes")
            local entry = StoreManager.listWorlds().worlds[uuid]
            T.truthy(entry, "world entry written on OnPostSave")
            local hasLate = false
            for i = 1, #(entry.shards or {}) do
                if string.find(entry.shards[i], "late_save", 1, true) then hasLate = true end
            end
            T.truthy(hasLate, "OnPostSave captures shards committed during OnSave with zero lag")

            -- OnMainMenuEnter flushes & unmounts cleanly so SP state never leaks into MP
            fireEvent("OnMainMenuEnter")
            T.equal(StoreManager.getMountedWorldUuid(), nil, "OnMainMenuEnter unmounts world")
            T.equal(WorldAnchor.getActiveUuid(), nil, "OnMainMenuEnter clears WorldAnchor")

            -- Pure MP client requests WorldAnchor on OnCreatePlayer until synced
            roleServer, roleClient = false, true
            local sentClientCmds = {}
            sendClientCommand = function(mod, cmd, args)
                sentClientCmds[#sentClientCmds + 1] = { mod = mod, cmd = cmd, args = args }
            end
            fireEvent("OnCreatePlayer", 0, {})
            T.equal(#sentClientCmds, 1, "pure client requests WorldAnchor on OnCreatePlayer")
            T.equal(sentClientCmds[1].mod, WorldAnchor.COMMAND_MODULE)
            T.equal(sentClientCmds[1].cmd, WorldAnchor.COMMAND_REQUEST)

            -- After sync arrives, subsequent OnCreatePlayer does not spam requests
            fireEvent("OnServerCommand", WorldAnchor.COMMAND_MODULE, WorldAnchor.COMMAND_SYNC, {
                schemaVersion = 1, worldUuid = uuid,
            })
            fireEvent("OnCreatePlayer", 0, {})
            T.equal(#sentClientCmds, 1, "synced client does not re-request WorldAnchor")
            sendClientCommand = nil
        end

        -- 7. Dedicated Server: atomic WorldCatalog-before-shard flush & EveryTenMinutes/EveryOneMinute checkpointing
        do
            roleServer, roleClient = true, false
            StoreManager.reset()
            local clock = 1000
            StoreManager.setClock(function() return clock end)
            Storage._lastServerCheckpointMs = 0

            local uuid = WorldAnchor.resolveOrCreate({ anchorTable = {} })
            StoreManager.mountWorld(uuid, { saveName = "DedicatedMPCheckpoint" })

            -- 7a. Atomic catalog flush BEFORE dependent shard commit (even if catalog ID minted inside encodeFn)
            local mintedId
            StoreManager.registerStore({
                storeId = "core.ds_dep", namespace = "core", scope = "world",
                baseName = "ds_dep", schemaVersion = 1, usesCatalog = true,
                onEncode = function(w)
                    mintedId = WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.ServerOnlyAxe", true)
                    w:beginSection(1, 0):writeU32(mintedId)
                end,
                onDecode = function(r) return r:readU32() end,
            })
            local okDep = StoreManager.commitShard("core.ds_dep")
            T.truthy(okDep, "dependent shard commit succeeded on dedicated server")
            T.falsy(WorldCatalog.isDirty(), "WorldCatalog flushed atomically before dependent shard commit")
            T.truthy(Backend.exists("worlds/" .. uuid .. "/catalog.b.bin"), "catalog persisted on disk without OnSave")

            -- Simulate abrupt server crash/restart right after commitShard (never ran OnSave/flushAll)
            WorldCatalog.reset()
            StoreManager.mountWorld(uuid, { saveName = "DedicatedMPCheckpoint" })
            T.equal(WorldCatalog.getValue(WorldCatalog.DOMAINS.ITEMS, mintedId), "Base.ServerOnlyAxe",
                "catalog ID survives abrupt dedicated server restart with zero dangling refs")

            -- 7b. Dedicated Server periodic checkpoint via EveryTenMinutes & EveryOneMinute (no OnSave/OnPostSave)
            local dsValue = "v1"
            StoreManager.registerStore({
                storeId = "core.ds_periodic", namespace = "core", scope = "world",
                baseName = "ds_periodic", schemaVersion = 1,
                onEncode = function(w) w:beginSection(1, 0):writeString(dsValue) end,
                onDecode = function(r) return r:readString() end,
            })
            StoreManager.registerSaveCallback("test.ds_periodic", function()
                StoreManager.commitShard("core.ds_periodic", nil, nil, nil, { skipIfUnchanged = true })
            end)
            StoreManager.registerSaveCallback("test.ds_faulty", function()
                error("simulated_mod_callback_fault")
            end)

            -- First EveryTenMinutes checkpoints dirty shard + writes manifest/worlds/index.json despite faulty peer
            fireEvent("EveryTenMinutes")
            T.equal(StoreManager.loadShard("core.ds_periodic"), "v1", "EveryTenMinutes persisted dedicated server store")
            T.truthy(StoreManager.listWorlds().worlds[uuid], "EveryTenMinutes updated worlds/index.json on dedicated server")
            T.truthy(StoreManager.getDiagnostics().errors >= 1, "faulty callback recorded without blocking checkpoint")

            -- Second EveryTenMinutes with zero mutations performs ZERO disk writes (both shard & manifest skipped)
            local commitsAfterFirst = StoreManager.getDiagnostics().commits
            fireEvent("EveryTenMinutes")
            T.equal(StoreManager.getDiagnostics().commits, commitsAfterFirst,
                "idle dedicated server checkpoint writes zero shards and skips redundant manifest")

            -- Real-time day fallback: mutating state + advancing wall clock >= 60s triggers EveryOneMinute checkpoint
            dsValue = "v2-realtime"
            clock = clock + Storage.DEDICATED_CHECKPOINT_INTERVAL_MS
            fireEvent("EveryOneMinute")
            T.equal(StoreManager.loadShard("core.ds_periodic"), "v2-realtime",
                "EveryOneMinute wall-clock gate checkpoints mutated store on dedicated server")

            -- SP (isServer=false) does NOT run dedicated server periodic checkpoints
            roleServer, roleClient = false, false
            dsValue = "v3-sp-only"
            fireEvent("EveryTenMinutes")
            T.equal(StoreManager.loadShard("core.ds_periodic"), "v2-realtime",
                "SP does not trigger dedicated-server EveryTenMinutes checkpoint")

            -- Confirm misleading client-only events are NOT registered by PsychopatzStorage
            T.equal(eventHandlers["OnServerStartSaving"], nil, "OnServerStartSaving must not be hooked")
            T.equal(eventHandlers["OnServerFinishSaving"], nil, "OnServerFinishSaving must not be hooked")
            StoreManager.setClock(nil)
        end

        T.ok("psychopatz_storage_authority_and_recovery_smoke: ok")
    end)

    T.test("storage_foundation", function()
        -- Offline smoke test: binary codec round-trip fidelity (primitives, >16KB UTF-8
        -- chunked strings, bitmasks, enums, interned strings, WorldCatalog IDs,
        -- SchemaCodec default elision & pipeline, and nested virtual inventories).
        -- uses shared kernel T
        T.addPackagePaths()

        isClient = function() return false end
        isServer = function() return false end

        local Storage = require "PsychopatzCore/Storage/PsychopatzStorage"
        local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"

        local Backend = Storage.Backend
        local MemoryBackend = Storage.MemoryBackend
        local BinaryCodec = Storage.BinaryCodec
        local WorldCatalog = Storage.WorldCatalog
        local SchemaCodec = Storage.SchemaCodec
        local InvC = Inventory.Constants

        local mem = MemoryBackend.new()
        Backend.setOverride(mem)

        -- 1. Path safety validation
        do
            local okPath, err = Backend.normalizePath("../escape.bin")
            T.falsy(okPath, "reject parent traversal")
            T.equal(err, "parent_traversal_forbidden")

            okPath, err = Backend.normalizePath("/etc/passwd")
            T.falsy(okPath, "reject absolute path")
            T.equal(err, "absolute_path_forbidden")

            okPath, err = Backend.normalizePath("local/core/bad.exe")
            T.falsy(okPath, "reject forbidden ext")
            T.equal(err, "forbidden_extension")

            okPath, err = Backend.normalizePath("local/core/CON.json")
            T.falsy(okPath, "reject reserved OS name")
            T.equal(err, "reserved_name_forbidden")

            okPath = Backend.normalizePath("local/hoomans/opera_exports/scene1.lua")
            T.equal(okPath, "local/hoomans/opera_exports/scene1.lua", "allow .lua export")
        end

        -- 2. Raw BinaryCodec primitives + >16KB UTF-8 chunked string + interning
        do
            local multiByte = string.rep("A\226\156\147B\240\159\148\165", 10000) -- ~90KB (> 65,535 writeUTF limit!)
            T.truthy(#multiByte > 70000, "test string must exceed Java 65,535 writeUTF cap")

            local ROLE_ENUM = { TRADER = 1, GUARD = 2, MEDIC = 3 }
            local ROLE_REV = { [1] = "TRADER", [2] = "GUARD", [3] = "MEDIC" }

            local writer = BinaryCodec.newShardWriter({
                schemaVersion = 7,
                generation = 42,
                usesCatalog = true,
            })
            local sec = writer:beginSection(1, 0)
            sec:writeBool(true)
            sec:writeBool(false)
            sec:writeU8(251)
            sec:writeI8(-120)
            sec:writeU16(60123)
            sec:writeI16(-29876)
            sec:writeI32(-123456789)
            sec:writeU32(3123456789)
            sec:writeI64(1735689600123)
            sec:writeF32(123.5)
            sec:writeF64(987654.3210987)
            sec:writeScaledI16(-0.425, 1000)
            sec:writeScaledU16(0.875, 1000)
            sec:writeBitmask(2047)
            sec:writeEnum("MEDIC", ROLE_ENUM)
            sec:writeInterned("Base.Bandage")
            sec:writeInterned("Base.Axe")
            sec:writeInterned("Base.Bandage")
            sec:writeString(nil)
            sec:writeString("")
            sec:writeString(multiByte)
            sec:writeValue({ nested = { 1, 2.5, true, "ok" }, flag = false })

            local out = Backend.openDataOutput("local/core/prim_test.bin")
            T.truthy(out, "openDataOutput")
            local writtenBytes, crc = writer:writeToStream(out)
            out:close()
            T.truthy(writtenBytes > #multiByte, "written bytes include envelope")
            T.truthy(crc >= 0, "valid crc32")

            local inp = Backend.openDataInput("local/core/prim_test.bin")
            local reader, rErr = BinaryCodec.newShardReader(inp)
            T.truthy(reader, "newShardReader: " .. tostring(rErr))
            T.equal(reader.header.schemaVersion, 7)
            T.equal(reader.header.generation, 42)

            T.equal(reader:readBool(), true)
            T.equal(reader:readBool(), false)
            T.equal(reader:readU8(), 251)
            T.equal(reader:readI8(), -120)
            T.equal(reader:readU16(), 60123)
            T.equal(reader:readI16(), -29876)
            T.equal(reader:readI32(), -123456789)
            T.equal(reader:readU32(), 3123456789)
            T.equal(reader:readI64(), 1735689600123)
            T.near(reader:readF32(), 123.5, 1e-4)
            T.near(reader:readF64(), 987654.3210987, 1e-7)
            T.near(reader:readScaledI16(1000), -0.425, 1e-3)
            T.near(reader:readScaledU16(1000), 0.875, 1e-3)
            T.equal(reader:readBitmask(), 2047)
            T.equal(reader:readEnum(ROLE_REV), "MEDIC")
            T.equal(reader:readInterned(), "Base.Bandage")
            T.equal(reader:readInterned(), "Base.Axe")
            T.equal(reader:readInterned(), "Base.Bandage")
            T.equal(reader:readString(), nil)
            T.equal(reader:readString(), "")
            T.equal(reader:readString(), multiByte, "70KB+ UTF-8 chunked round-trip")
            local val = reader:readValue()
            T.equal(val.flag, false)
            T.equal(val.nested[1], 1)
            T.near(val.nested[2], 2.5, 1e-6)
            T.equal(val.nested[4], "ok")

            local okInt, intErr = reader:verifyIntegrity()
            inp:close()
            T.truthy(okInt, "CRC32 integrity check: " .. tostring(intErr))
        end

        -- 3. WorldCatalog + ItemTypeRegistry lockstep + SchemaCodec + Inventory binary round-trip
        do
            WorldCatalog.reset()
            Inventory.ItemTypeRegistry.load(nil)

            local axeId = Inventory.getItemTypeId("Base.Axe", true)
            local bandId = Inventory.getItemTypeId("Base.Bandage", true)
            T.equal(WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Axe", false), axeId, "catalog mirrors ItemTypeRegistry")
            T.equal(WorldCatalog.getValue(WorldCatalog.DOMAINS.ITEMS, bandId), "Base.Bandage")

            local archId = WorldCatalog.getId(WorldCatalog.DOMAINS.ARCHETYPES, "archetype.scavenger", true)
            T.truthy(archId > 0, "archetype catalog ID")

            local vstore = Inventory.createVirtualInventory({ maxWeight = 45, revision = 9 })
            vstore:add(Inventory.ItemRecord.new(axeId, 1, InvC.FLAG_CONDITION, InvC.CODEC_WEAPON, { condition = 8, conditionMax = 10 }, 3.0))
            vstore:add(Inventory.ItemRecord.new(bandId, 5, 0, InvC.CODEC_GENERIC, {}, 0.1))

            local actorSchema = SchemaCodec.defineSchema({
                id = "test.actor",
                schemaVersion = 2,
                fields = {
                    { name = "actorId", type = "string", required = true },
                    { name = "archetype", type = "catalog", domain = WorldCatalog.DOMAINS.ARCHETYPES },
                    { name = "state", type = "enum", enum = { IDLE = 1, ACTIVE = 2 }, default = "IDLE" },
                    { name = "morale", type = "scaled_i16", scale = 1000, default = 0 },
                    { name = "inv", type = "inventory" },
                    { name = "tags", type = "array", itemField = { type = "catalog", domain = WorldCatalog.DOMAINS.TAGS }, maxItems = 8 },
                },
                prepare = function(rec)
                    rec.prepared = true
                    return rec
                end,
            })

            -- Pipeline aborts before apply when required field is missing
            local applied = false
            local pOk, pErr = SchemaCodec.runPipeline(actorSchema, { morale = 0.2 }, function() applied = true end)
            T.falsy(pOk, "pipeline rejects invalid record")
            T.falsy(applied, "apply never ran on validation failure")
            T.contains(pErr, "missing_required_field")

            -- Default-value elision: record with defaults encodes smaller than populated record
            local defaultRec = { actorId = "a-1", state = "IDLE", morale = 0 }
            local fullRec = {
                actorId = "a-2",
                archetype = "archetype.scavenger",
                state = "ACTIVE",
                morale = 0.625,
                inv = vstore,
                tags = { "survivor", "caravan" },
            }

            local wDef = BinaryCodec.newShardWriter({ schemaVersion = 2, generation = 1 })
            SchemaCodec.encodeRecord(actorSchema, defaultRec, wDef:beginSection(1, 0), WorldCatalog)
            local outDef = Backend.openDataOutput("local/core/schema_def.bin")
            local defBytes = wDef:writeToStream(outDef)
            outDef:close()

            local wFull = BinaryCodec.newShardWriter({ schemaVersion = 2, generation = 1, usesCatalog = true })
            SchemaCodec.encodeRecord(actorSchema, fullRec, wFull:beginSection(1, 0), WorldCatalog)
            local outFull = Backend.openDataOutput("local/core/schema_full.bin")
            local fullBytes = wFull:writeToStream(outFull)
            outFull:close()
            T.truthy(defBytes < fullBytes, "default-value elision reduces payload size")

            local inpFull = Backend.openDataInput("local/core/schema_full.bin")
            local rFull = BinaryCodec.newShardReader(inpFull)
            local decoded, dErr = SchemaCodec.decodeRecord(actorSchema, rFull, WorldCatalog)
            T.truthy(decoded, "decode full schema: " .. tostring(dErr))
            T.truthy(rFull:verifyIntegrity(), "schema shard integrity")
            inpFull:close()

            T.equal(decoded.actorId, "a-2")
            T.equal(decoded.archetype, "archetype.scavenger")
            T.equal(decoded.state, "ACTIVE")
            T.near(decoded.morale, 0.625, 1e-3)
            T.equal(decoded.tags[1], "survivor")
            T.equal(decoded.tags[2], "caravan")

            local restoredInv, invErr = Inventory.Serializer.deserialize(decoded.inv)
            T.truthy(restoredInv, "Inventory.Serializer.deserialize restored binary envelope: " .. tostring(invErr))
            T.equal(restoredInv.revision, vstore.revision)
            T.equal(restoredInv.maxWeight, 45)
            T.equal(#restoredInv.records, 2)
            T.equal(restoredInv.records[1][InvC.TYPE_ID], axeId)
            T.equal(restoredInv.records[1][InvC.STATE].condition, 8)
            T.equal(restoredInv.records[2][InvC.QUANTITY], 5)

            -- Strict schema version mismatch returns error
            local wrongSchema = SchemaCodec.defineSchema({ id = "test.actor.v3", schemaVersion = 3, fields = {} })
            local inpWrong = Backend.openDataInput("local/core/schema_def.bin")
            local rWrong = BinaryCodec.newShardReader(inpWrong)
            local badRec, badErr = SchemaCodec.decodeRecord(wrongSchema, rWrong, WorldCatalog)
            inpWrong:close()
            T.falsy(badRec, "reject schema version mismatch")
            T.contains(badErr, "schema_version_mismatch")
        end

        -- 4. Kahlua2-safe IEEE-754 float/double packing (timestamps >= 2^31, < 1, subnormals)
        -- and UTF-16 code unit (>255) safety in CRC32 / FNV-1a.
        do
            local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"
            local doubles = {
                0, 1, -1, 0.5, -0.125, 42.23, 2147483648, 1764672239000,
                -1764672239000, 1e-308, 1e-315, 5e-324, 1e308, math.huge, -math.huge,
            }
            for _, x in ipairs(doubles) do
                local packed = P.packF64(x)
                T.equal(#packed, 8, "packF64 8 bytes for " .. tostring(x))
                for i = 1, 8 do
                    local b = string.byte(packed, i)
                    T.truthy(b >= 0 and b <= 255, "packF64 byte range for " .. tostring(x))
                end
                T.equal(P.unpackF64(packed, 1), x, "unpackF64 exact round-trip for " .. tostring(x))
            end
            local floats = { 0, 1, -1, 0.5, -0.125, 1e-40, 1e30, math.huge, -math.huge }
            for _, x in ipairs(floats) do
                local packed = P.packF32(x)
                T.equal(#packed, 4, "packF32 4 bytes for " .. tostring(x))
                for i = 1, 4 do
                    local b = string.byte(packed, i)
                    T.truthy(b >= 0 and b <= 255, "packF32 byte range for " .. tostring(x))
                end
                T.near(P.unpackF32(packed, 1), x == math.huge and math.huge or x, math.abs(x) * 1e-6 + 1e-38)
            end
        end

        -- 5. Bug 2 regression: exact Java Modified UTF-8 encoding + U16 overflow guards
        do
            local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"
            -- ASCII 'A', NUL (0x0000 -> C0 80), 'é' (0x00E9 -> C3 A9), em-dash (0x2014 -> E2 80 94), '中' (0x4E2D -> E4 B8 AD)
            local enc = P.encodeModifiedUtf8FromCodeUnits({ 65, 0, 0x00E9, 0x2014, 0x4E2D })
            local expected = string.char(65, 192, 128, 195, 169, 226, 128, 148, 228, 184, 173)
            T.equal(enc, expected, "encodeModifiedUtf8FromCodeUnits matches Java DataOutputStream.writeUTF")

            -- Non-ASCII string round-trip & CRC32 integrity
            local utfText = "José — 中 — Kumusta"
            local wU = BinaryCodec.newShardWriter({ schemaVersion = 1, generation = 1 })
            wU:beginSection(1, 0):writeString(utfText)
            local outU = Backend.openDataOutput("local/core/utf8_smoke.bin")
            wU:writeToStream(outU)
            outU:close()
            local inU = Backend.openDataInput("local/core/utf8_smoke.bin")
            local rU = BinaryCodec.newShardReader(inU)
            T.equal(rU:readString(), utfText, "non-ASCII string round-trip")
            T.truthy(rU:verifyIntegrity(), "non-ASCII shard integrity")
            inU:close()

            -- U16 overflow guards throw loudly instead of silently wrapping mod 65536
            local bigArr = {}
            for i = 1, 65536 do bigArr[i] = 1 end
            local wArr = BinaryCodec.newShardWriter({ schemaVersion = 1, generation = 1 })
            local secArr = wArr:beginSection(1, 0)
            local okArr, errArr = pcall(secArr.writeValue, secArr, bigArr)
            T.falsy(okArr, "array > 65535 must error instead of wrapping U16")
            T.contains(tostring(errArr), "binary_values_array_overflow")
        end

        T.ok("psychopatz_storage_foundation_smoke: ok")
    end)

    T.test("storage_maintenance_and_consumers", function()
        -- uses shared kernel T
        T.addPackagePaths()

        isClient = function() return false end
        isServer = function() return false end
        getTimeInMillis = function() return 100000 end
        getGameTime = function()
            return { getWorldAgeHours = function() return 48 end }
        end
        local modDataRoots = {}
        ModData = {
            getOrCreate = function(key)
                modDataRoots[key] = modDataRoots[key] or {}
                return modDataRoots[key]
            end,
            get = function(key) return modDataRoots[key] end,
        }
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
            OnServerStartSaving = { Add = function() end },
            OnMainMenuEnter = { Add = function() end },
            OnServerCommand = { Add = function() end },
            OnClientCommand = { Add = function() end },
            OnPlayerDeath = { Add = function() end },
        }

        local mem = T.installMemoryStorage()
        local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
        local WorldAnchor = require "PsychopatzCore/Storage/PsychopatzWorldAnchor"
        local WorldCatalog = require "PsychopatzCore/Storage/PsychopatzWorldCatalog"
        local ItemRegistry = require "PsychopatzCore/Inventory/PsychopatzItemTypeRegistry"
        local PlayerIdentity = require "PsychopatzCore/Actors/PsychopatzPlayerIdentity"
        local WorldKnowledge = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"
        local Maintenance = require "PsychopatzCore/UI/PsychopatzStorageMaintenanceWindow"

        -- 1. Mount an orphan world, write a shard, then switch to an active world.
        local orphanUuid = WorldAnchor.generateUuid("orphan")
        local activeUuid = WorldAnchor.generateUuid("active")
        assert(StoreManager.mountWorld(orphanUuid, { saveName = "OldSave" }))
        StoreManager.registerStore({
            storeId = "core.test_orphan",
            namespace = "core",
            scope = "world",
            baseName = "test_orphan",
            schemaVersion = 1,
        })
        assert(StoreManager.commitShard("core.test_orphan", nil, nil, function(w)
            w:beginSection(1, 0):writeU32(99)
        end))
        StoreManager.flushAll()

        assert(StoreManager.mountWorld(activeUuid, { saveName = "ActiveSave" }))
        WorldAnchor._activeUuid = activeUuid
        StoreManager.flushAll()

        local snap = assert(Maintenance.RequestList())
        T.equal(snap.activeWorldUuid, activeUuid, "active world uuid reported")
        T.equal(#Maintenance.rows, 2, "both worlds listed")

        -- Refuses pruning active world
        local okActive, errActive = Maintenance.RequestPrune(activeUuid)
        T.falsy(okActive, "refuses pruning active world")
        T.equal(errActive, "cannot_prune_active_world", "active prune rejection reason")

        -- Prunes orphan world cleanly
        local okOrphan, deletedCount = Maintenance.RequestPrune(orphanUuid)
        T.truthy(okOrphan, "prunes inactive orphan world")
        T.truthy(tonumber(deletedCount) and deletedCount >= 1, "deleted orphan files")
        T.equal(#Maintenance.rows, 1, "only active world remains in index")

        -- 2. ItemTypeRegistry delegates directly to WorldCatalog ITEMS domain
        ItemRegistry.load(nil)
        local id1 = assert(ItemRegistry.getId("Base.Axe", true))
        local id2 = assert(WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Axe", false))
        T.equal(id1, id2, "ItemTypeRegistry shares IDs with WorldCatalog.ITEMS")
        T.equal(ItemRegistry.getFullType(id1), "Base.Axe", "ItemTypeRegistry resolves catalog ID")

        -- 3. PlayerIdentity binary save/load round-trip
        PlayerIdentity.Reset()
        local issued = assert(PlayerIdentity.RegisterIssuedIdentity("char_smoke_001", "sp_slot_0"))
        T.truthy(PlayerIdentity.SaveToStorage(), "PlayerIdentity saves to ModStorage")
        PlayerIdentity.Reset()
        T.falsy(PlayerIdentity.IsIssuedIdentity("char_smoke_001", "sp_slot_0"), "cleared before reload")
        T.truthy(PlayerIdentity.LoadFromStorage(), "PlayerIdentity loads from ModStorage")
        local validAfter, recAfter = PlayerIdentity.IsIssuedIdentity("char_smoke_001", "sp_slot_0")
        T.truthy(validAfter and recAfter.uuid == issued.uuid, "PlayerIdentity survived binary reload")

        -- 4. WorldKnowledge binary save/load round-trip
        WorldKnowledge.Reset()
        local fact = assert(WorldKnowledge.Publish({
            factID = "fact:smoke:storage",
            kind = "event",
            category = "danger",
            subject = "Muldraugh",
            provenance = "witnessed",
            createdAt = 40,
            expiresAt = 200,
        }))
        T.truthy(WorldKnowledge.Save({ now = 48 }), "WorldKnowledge saves to ModStorage")
        WorldKnowledge.Reset()
        T.falsy(WorldKnowledge.Ledger.Get(WorldKnowledge.LedgerState, fact.factID), "cleared before reload")
        T.truthy(WorldKnowledge.Load({ now = 48 }), "WorldKnowledge loads from ModStorage")
        T.truthy(WorldKnowledge.Ledger.Get(WorldKnowledge.LedgerState, fact.factID) ~= nil,
            "WorldKnowledge fact survived binary reload")

        -- 5. Confirm zero legacy GlobalModData roots other than PsychopatzCore.WorldAnchor
        for key in pairs(modDataRoots) do
            T.equal(key, WorldAnchor.MODDATA_KEY, "unexpected GlobalModData key: " .. tostring(key))
        end

        print("psychopatz_storage_maintenance_and_consumers_smoke: PASS")
    end)

    T.test("storage_perf_and_framing", function()
        -- Offline smoke test & benchmark for v2 bulk-chunk binary framing, header-peek A/B
        -- recovery, auto key/string interning, zero-clone dirty-bucket checkpoints,
        -- Kahlua2/UTF-8 edge cases, and SP+MP lifecycle/authority contracts.
        -- uses shared kernel T
        T.addPackagePaths()

        local clientFlag, serverFlag = false, false
        isClient = function() return clientFlag end
        isServer = function() return serverFlag end

        local Storage = require "PsychopatzCore/Storage/PsychopatzStorage"
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local RuntimeStore = require "PsychopatzCore/Actors/PsychopatzActorRuntimeStore"
        local Persistence = require "PsychopatzCore/Actors/PsychopatzActorPersistence"

        local Backend = Storage.Backend
        local MemoryBackend = Storage.MemoryBackend
        local BinaryCodec = Storage.BinaryCodec
        local StoreManager = Storage.StoreManager
        local WorldCatalog = Storage.WorldCatalog
        local WorldAnchor = Storage.WorldAnchor
        local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"

        local mem = MemoryBackend.new()
        Backend.setOverride(mem)

        local function mountFreshWorld(uuid)
            StoreManager.reset()
            local ok, err = StoreManager.mountWorld(uuid, { saveName = "perf_" .. uuid })
            T.truthy(ok, "mountWorld " .. tostring(err))
        end

        -- Build 500 realistic repeated-key records (~200 KB logical uninterned data)
        local function buildRepeatedDataset(count)
            local out = {}
            for i = 1, count do
                out[i] = {
                    actorId = string.format("actor:perf:%04d", i),
                    factionId = (i % 2 == 0) and "faction:settlers_north" or "faction:traders_east",
                    archetypeId = (i % 3 == 0) and "archetype:farmer" or "archetype:mechanic",
                    presenceState = (i % 4 == 0) and "materialized" or "abstract",
                    homeSettlementId = "settlement:muldraugh_central",
                    standingOrder = "colony_home",
                    currentActivity = "tending_crops",
                    healthStatus = "healthy",
                    moraleBand = "steady",
                    lastKnownRegion = "knox_muldraugh",
                    notes = string.format("record_payload_%04d_status_nominal_verified", i),
                    worldHour = 1000 + i * 0.25,
                    revision = i,
                    flags = { recruited = true, injured = false, bleeding = false, hungry = false },
                }
            end
            return out
        end

        local function estimateUninternedKeyBytes(dataset)
            local total = 0
            local function walk(v)
                local tv = type(v)
                if tv == "string" then
                    total = total + 3 + #v
                elseif tv == "table" then
                    for k, val in pairs(v) do
                        walk(k)
                        walk(val)
                    end
                elseif tv == "number" then
                    total = total + 5
                else
                    total = total + 1
                end
            end
            walk(dataset)
            return total
        end

        -- ============================================================================
        -- 1. Syscall Bound (< 100 calls) & Key-Interning Compression (>= 50%)
        -- ============================================================================
        do
            local dataset = buildRepeatedDataset(500)
            local rawEstBytes = estimateUninternedKeyBytes(dataset)
            T.truthy(rawEstBytes >= 180000, "500-record dataset represents ~200 KB uninterned payload")

            mem:resetStats()
            local t0 = os.clock()
            local w = BinaryCodec.newShardWriter({ schemaVersion = 1, generation = 1, usesCatalog = false })
            w:beginSection(1, 0):writeValue(dataset)
            local streamOut = Backend.openDataOutput("local/core/perf_500.a.bin")
            local bytesWritten = w:writeToStream(streamOut)
            streamOut:close()
            local writeMs = (os.clock() - t0) * 1000
            local writeCalls = mem.stats.writeCalls
            local writeUtfCalls = mem.stats.writeUtfCalls

            mem:resetStats()
            local t1 = os.clock()
            local streamIn = Backend.openDataInput("local/core/perf_500.a.bin")
            local reader, rErr = BinaryCodec.newShardReader(streamIn)
            streamIn:close()
            T.truthy(reader, "reader opened: " .. tostring(rErr))
            local decoded = reader:readValue()
            local okInt, iErr = reader:verifyIntegrity()
            local readMs = (os.clock() - t1) * 1000
            local readCalls = mem.stats.readCalls
            local readUtfCalls = mem.stats.readUtfCalls

            T.truthy(okInt, "CRC32 integrity ok: " .. tostring(iErr))
            T.equal(#decoded, 500, "all 500 records decoded")
            T.equal(decoded[1].actorId, "actor:perf:0001")
            T.equal(decoded[250].standingOrder, "colony_home")
            T.equal(decoded[500].actorId, "actor:perf:0500")
            T.equal(decoded[500].flags.recruited, true)

            T.truthy(writeCalls < 100, "writeCalls < 100 (got " .. tostring(writeCalls) .. ")")
            T.truthy(readCalls < 100, "readCalls < 100 (got " .. tostring(readCalls) .. ")")

            local savingsPct = (1 - (bytesWritten / rawEstBytes)) * 100
            T.truthy(savingsPct >= 50, string.format("key interning reduced size by >= 50%% (got %.1f%%)", savingsPct))

            print(string.format(
                "[BENCH] 500-record shard: uninterned_est=%dB v2_disk=%dB savings=%.1f%% writeCalls=%d(utf=%d) readCalls=%d(utf=%d) write=%.2fms read=%.2fms",
                rawEstBytes, bytesWritten, savingsPct, writeCalls, writeUtfCalls, readCalls, readUtfCalls, writeMs, readMs
            ))
        end

        -- ============================================================================
        -- 2. Intern Table 65,535 Cap Graceful Fallback (Real 65,535-Entry Stress Test)
        -- ============================================================================
        do
            local w = BinaryCodec.newShardWriter({ schemaVersion = 1, generation = 1, usesCatalog = false })
            local sec = w:beginSection(1, 0)
            for i = 1, 65535 do
                local idx = sec:tryIntern("k" .. tostring(i))
                if i == 1 then T.equal(idx, 1, "first interned ID is 1") end
                if i == 65535 then T.equal(idx, 65535, "65535th interned ID succeeds") end
            end
            T.equal(sec:tryIntern("k65536_overflow"), nil, "65536th tryIntern returns nil instead of wrapping/throwing")

            -- BinaryValues must gracefully fall back to inline VAL_STR when intern table is full
            sec:writeValue({ k65536_overflow_key = "k65536_overflow_val", k1 = "k1" })
            local sOut = Backend.openDataOutput("local/core/intern_overflow.a.bin")
            local bytesWritten = w:writeToStream(sOut)
            sOut:close()
            T.truthy(bytesWritten > 0, "65535-entry intern shard wrote cleanly")

            local sIn = Backend.openDataInput("local/core/intern_overflow.a.bin")
            local r, rErr = BinaryCodec.newShardReader(sIn)
            sIn:close()
            T.truthy(r, "65535-entry intern shard opened cleanly: " .. tostring(rErr))
            local val = r:readValue()
            T.truthy(r:verifyIntegrity(), "65535-entry intern shard CRC ok")
            T.equal(val.k65536_overflow_key, "k65536_overflow_val", "overflow key/value fell back to VAL_STR and round-tripped")
            T.equal(val.k1, "k1", "already-interned key/value round-tripped")
        end

        -- ============================================================================
        -- 3. Header-Peek A/B Selection (1 Body Read on Healthy Load + Fallback)
        -- ============================================================================
        do
            mountFreshWorld("w-a1b2c3d4-00000001-00000001")
            StoreManager.registerStore({
                storeId = "test.ab_peek", namespace = "core", scope = "world",
                baseName = "ab_peek", schemaVersion = 1, usesCatalog = false,
            })
            T.truthy(StoreManager.commitShard("test.ab_peek", nil, nil, function(w)
                w:beginSection(1, 0):writeValue({ gen = 1, tag = "slot_b_gen1" })
            end))
            T.truthy(StoreManager.commitShard("test.ab_peek", nil, nil, function(w)
                w:beginSection(1, 0):writeValue({ gen = 2, tag = "slot_a_gen2" })
            end))

            mem:resetStats()
            local loaded, status = StoreManager.loadShard("test.ab_peek", nil, nil, function(r) return r:readValue() end)
            T.equal(status, "ok", "healthy load returns ok")
            T.equal(loaded.gen, 2, "highest generation (gen 2) selected")
            T.equal(mem.stats.readUtfCalls, 1, "only winning slot body read (1 readUTF, not 2)")

            -- Corrupt gen 2 (.a.bin) body and verify fallback to gen 1 (.b.bin)
            local base = "worlds/w-a1b2c3d4-00000001-00000001/core/ab_peek"
            mem:flipByte(base .. ".a.bin", 34)
            local rec, recStatus = StoreManager.loadShard("test.ab_peek", nil, nil, function(r) return r:readValue() end)
            T.equal(recStatus, "recovered", "corrupt gen 2 recovers gen 1")
            T.equal(rec.gen, 1, "recovered payload matches gen 1")
            T.equal(rec.tag, "slot_b_gen1")
        end

        -- ============================================================================
        -- 4. Idle Checkpoint Zero-Work & 1-Actor Hot-Only Commit (500 Actors)
        -- ============================================================================
        do
            mountFreshWorld("w-a1b2c3d4-00000002-00000002")
            local reg = Actors.NewRegistry()
            -- Build 500 valid actors via Factory.Generate + bulk Registry:Load (O(N))
            local bulkActors = {}
            for i = 1, 500 do
                local id = string.format("actor:bulk:%04d", i)
                local a = assert(Actors.Factory.Generate({
                    actorId = id, ownerMod = "ProjectHoomans", identitySeed = 1000 + i,
                }))
                a.world = { actorId = id, location = { position = { x = 10000 + i, y = 9000 + i, z = 0 } } }
                bulkActors[i] = a
            end
            local okLoad, lErr = reg:Load({
                schema = Persistence.SCHEMA, schemaVersion = Persistence.SCHEMA_VERSION,
                revision = 500, lifecycleRevision = 1, actors = bulkActors,
            })
            T.truthy(okLoad, "bulk load 500 actors: " .. tostring(lErr))

            T.truthy(RuntimeStore.Attach(reg), "attach 500-actor registry")
            RuntimeStore.ResetDirtyStats()
            local tSave0 = os.clock()
            local initCommits = StoreManager.checkpoint("initial_save")
            local initialSaveMs = (os.clock() - tSave0) * 1000
            T.truthy(initCommits >= 33, "initial 500-actor checkpoint committed 16 cold + 16 hot + meta + manifest")

            local initStats = RuntimeStore.GetDirtyStats()
            T.equal(initStats.actorsEncoded, 500, "initial full save encoded all 500 actors")
            T.equal(initStats.coldCommits, 16, "initial full save wrote 16 cold buckets")
            T.equal(initStats.hotCommits, 16, "initial full save wrote 16 hot buckets")

            -- Idle checkpoint: MUST do 0 encodes, 0 commits, 0 manifest rewrites
            RuntimeStore.ResetDirtyStats()
            mem:resetStats()
            local tIdle0 = os.clock()
            local idleCommits = StoreManager.checkpoint("server_every_one_minute")
            local idleMs = (os.clock() - tIdle0) * 1000
            local idleStats = RuntimeStore.GetDirtyStats()

            T.equal(idleCommits, 0, "idle checkpoint performs 0 shard commits")
            T.equal(idleStats.idleSkips, 1, "idle checkpoint hit O(1) idle skip")
            T.equal(idleStats.actorsEncoded, 0, "idle checkpoint encoded 0 actors")
            T.equal(idleStats.coldCommits, 0, "idle checkpoint committed 0 cold buckets")
            T.equal(idleStats.hotCommits, 0, "idle checkpoint committed 0 hot buckets")
            T.equal(idleStats.metaCommits, 0, "idle checkpoint committed 0 meta shards")
            T.equal(mem.stats.writeCalls, 0, "idle checkpoint performed 0 stream writes (0 manifest rewrites)")

            -- Mutate 1 actor's hot field (world) -> 1 hot bucket, 0 cold buckets
            RuntimeStore.ResetDirtyStats()
            mem:resetStats()
            local targetId = "actor:bulk:0250"
            local before = reg:Peek(targetId)
            local updated, cErr = reg:Commit(targetId, {
                world = {
                    actorId = targetId,
                    location = { position = { x = 12345, y = 6789, z = 1 } },
                },
            }, before.revision, { returnClone = false })
            T.truthy(updated, "hot commit succeeded: " .. tostring(cErr))

            local tHot0 = os.clock()
            local hotCommits = StoreManager.checkpoint("server_every_one_minute")
            local hotMs = (os.clock() - tHot0) * 1000
            local hotStats = RuntimeStore.GetDirtyStats()

            T.equal(hotStats.coldCommits, 0, "1-actor hot mutation committed 0 cold buckets")
            T.equal(hotStats.hotCommits, 1, "1-actor hot mutation committed exactly 1 hot bucket")
            T.equal(hotStats.metaCommits, 1, "1-actor hot mutation updated meta revision once")
            T.truthy(hotStats.actorsEncoded > 0 and hotStats.actorsEncoded < 80,
                "only single dirty bucket actors encoded (got " .. tostring(hotStats.actorsEncoded) .. ")")
            T.truthy(hotCommits >= 1, "checkpoint reported dirty commits")

            -- Reload into a fresh registry and confirm mutated hot position survived
            local reg2 = Actors.NewRegistry()
            RuntimeStore.Attach(reg2)
            T.equal(reg2:Count(), 500, "all 500 actors restored")
            local restored = reg2:Peek(targetId)
            T.equal(restored.world.location.position.x, 12345, "mutated hot x persisted")
            T.equal(restored.world.location.position.y, 6789, "mutated hot y persisted")
            T.equal(restored.world.location.position.z, 1, "mutated hot z persisted")

            print(string.format(
                "[BENCH] 500-actor runtime store: initialSave=%.2fms idleCheckpoint=%.3fms(writes=0) 1actorHotCheckpoint=%.2fms(encoded=%d,hot=1,cold=0)",
                initialSaveMs, idleMs, hotMs, hotStats.actorsEncoded
            ))
        end

        -- ============================================================================
        -- 5. UTF-8 / Embedded-Null / >48KB Multi-Chunk / IEEE-754 Edge Cases
        -- ============================================================================
        do
            local bigStr = string.rep("A\0José—中\255", 5500) -- > 55 KB, spans 3+ 24 KB chunks
            local negZero = -1 / math.huge
            local payload = {
                ascii = "hello_world_123",
                empty = "",
                embeddedNull = "head\0middle\0\0tail",
                nonAscii = "José — 中 — Kumusta",
                multiChunk = bigStr,
                negOne = -1,
                minI32 = -2147483648,
                maxI32 = 2147483647,
                zero = 0,
                negZero = negZero,
                subnormal = 5e-324,
                smallFloat = 1e-38,
                epochMs = 1796210569949,
                frac = -123456.789012345,
            }
            local w = BinaryCodec.newShardWriter({ schemaVersion = 1, generation = 1, usesCatalog = false })
            local sec = w:beginSection(1, 0)
            sec:writeValue(payload)
            sec:writeF32(0.0)
            sec:writeF32(negZero)
            sec:writeF32(1.5e-38)
            sec:writeF64(1796210569949)
            sec:writeI64(-9007199254740991)
            local sOut = Backend.openDataOutput("local/core/edge_cases.a.bin")
            w:writeToStream(sOut)
            sOut:close()

            local sIn = Backend.openDataInput("local/core/edge_cases.a.bin")
            local r = assert(BinaryCodec.newShardReader(sIn))
            sIn:close()
            local out = r:readValue()
            local f0, fNeg0, fSub = r:readF32(), r:readF32(), r:readF32()
            local dEpoch = r:readF64()
            local i64Min = r:readI64()
            T.truthy(r:verifyIntegrity(), "edge cases CRC ok")

            T.equal(out.ascii, payload.ascii)
            T.equal(out.empty, "")
            T.equal(out.embeddedNull, payload.embeddedNull, "embedded NUL bytes preserved")
            T.equal(out.nonAscii, payload.nonAscii, "UTF-8 non-ASCII preserved")
            T.equal(out.multiChunk, bigStr, ">48 KB multi-chunk string preserved byte-for-byte")
            T.equal(out.negOne, -1)
            T.equal(out.minI32, -2147483648)
            T.equal(out.maxI32, 2147483647)
            T.equal(out.zero, 0)
            T.equal(1 / out.negZero, -math.huge, "-0.0 sign bit preserved in F64")
            T.equal(out.subnormal, 5e-324, "IEEE-754 F64 subnormal preserved")
            T.equal(out.epochMs, 1796210569949, "millisecond epoch integer preserved exactly")
            T.equal(f0, 0)
            T.equal(1 / fNeg0, -math.huge, "-0.0 sign bit preserved in F32")
            T.truthy(math.abs(fSub - 1.5e-38) < 1e-44, "small F32 preserved")
            T.equal(dEpoch, 1796210569949)
            T.equal(i64Min, -9007199254740991)
        end

        -- ============================================================================
        -- 6. SP + MP Authority, WorldAnchorSync, Unmount Isolation, DS Catalog & v1 Reject
        -- ============================================================================
        do
            -- 6a. Pure MP client write rejection + WorldAnchorSync mount
            mountFreshWorld("w-a1b2c3d4-00000003-00000003")
            StoreManager.registerStore({
                storeId = "test.mp_world", namespace = "core", scope = "world",
                baseName = "mp_world", schemaVersion = 1, usesCatalog = true,
            })
            clientFlag, serverFlag = true, false
            local okCli, cliErr = StoreManager.commitShard("test.mp_world", nil, nil, function(w)
                w:beginSection(1, 0):writeValue({ bad = true })
            end)
            T.falsy(okCli, "pure MP client cannot write world shard")
            T.equal(cliErr, "client_write_forbidden")

            local okAnchor = WorldAnchor.setClientWorldUuid("w-a1b2c3d4-00000004-00000004")
            T.truthy(okAnchor, "WorldAnchorSync applies server UUID on client")
            T.equal(WorldAnchor.getActiveUuid(), "w-a1b2c3d4-00000004-00000004")

            -- 6b. Dedicated Server atomic WorldCatalog-before-shard flush
            clientFlag, serverFlag = false, true
            mountFreshWorld("w-a1b2c3d4-00000005-00000005")
            StoreManager.registerStore({
                storeId = "test.ds_shard", namespace = "core", scope = "world",
                baseName = "ds_shard", schemaVersion = 1, usesCatalog = true,
            })
            local catId = WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Katana", true)
            T.truthy(catId and catId >= 1, "catalog allocated ID")
            T.truthy(WorldCatalog.isDirty(), "catalog dirty before shard commit")
            T.truthy(StoreManager.commitShard("test.ds_shard", nil, nil, function(w)
                w:beginSection(1, 0):writeU16(catId)
            end))
            T.falsy(WorldCatalog.isDirty(), "Dedicated Server commitShard flushed WorldCatalog atomically")

            -- 6c. OnMainMenuEnter / unmountWorld clears WorldCatalog & dirty state (no cross-world leak)
            StoreManager.unmountWorld()
            T.equal(StoreManager.getMountedWorldUuid(), nil, "unmountWorld clears mounted UUID")
            T.equal(WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Katana", false), nil,
                "unmountWorld clears WorldCatalog entries so world B cannot inherit world A IDs")

            -- 6d. v1 format rejection (format_version_mismatch) + onReset invoked
            clientFlag, serverFlag = false, false
            mountFreshWorld("w-a1b2c3d4-00000006-00000006")
            local resetStatus = nil
            StoreManager.registerStore({
                storeId = "test.v1_legacy", namespace = "core", scope = "world",
                baseName = "v1_legacy", schemaVersion = 1, usesCatalog = false,
                onReset = function(st) resetStatus = st end,
            })
            -- Write raw v1 28-byte header (magic=PZS1, formatVersion=1)
            local v1Raw = P.packU32(BinaryCodec.MAGIC)
                .. P.packU16(1) -- FORMAT_VERSION = 1 (legacy)
                .. P.packU16(1) -- schemaVersion = 1
                .. P.packU16(0) -- flags
                .. P.packU16(0) -- sectionCount
                .. P.packI64(1) -- generation = 1
                .. P.packU32(0) -- payloadBytes = 0
                .. P.packU32(0) -- crc32 = 0
            mem:corruptBytes("worlds/w-a1b2c3d4-00000006-00000006/core/v1_legacy.b.bin", v1Raw)
            -- PZ -debug mode trips a red stack-trace popup on ANY Lua error() even inside pcall.
            -- Verify v1 rejection, bad_magic, and truncated_header return cleanly with 0 error() calls.
            local origError, luaErrorsThrown = error, 0
            error = function(...) luaErrorsThrown = luaErrorsThrown + 1; return origError(...) end
            local v1Data, v1Status = StoreManager.loadShard("test.v1_legacy", nil, nil, function(r) return r:readValue() end)
            mem:corruptBytes("worlds/w-a1b2c3d4-00000006-00000006/core/v1_legacy.b.bin", "NOPE" .. string.rep("\0", 30))
            local badData, badStatus = StoreManager.loadShard("test.v1_legacy", nil, nil, function(r) return r:readValue() end)
            mem:corruptBytes("worlds/w-a1b2c3d4-00000006-00000006/core/v1_legacy.b.bin", "short")
            local truncData, truncStatus = StoreManager.loadShard("test.v1_legacy", nil, nil, function(r) return r:readValue() end)
            error = origError
            T.equal(luaErrorsThrown, 0, "v1 / bad_magic / truncated_header must not throw Lua error() inside pcall")
            T.equal(v1Data, nil, "v1 shard rejected cleanly")
            T.equal(v1Status, "format_version_mismatch", "v1 shard returns format_version_mismatch")
            T.equal(resetStatus, "corrupt_reset", "onReset callback invoked on final corrupt_reset")
            T.equal(badData, nil, "bad_magic shard rejected cleanly")
            T.equal(badStatus, "corrupt_reset")
            T.equal(truncData, nil, "truncated header shard rejected cleanly")
            T.equal(truncStatus, "corrupt_reset")
        end

        print("psychopatz_storage_perf_and_framing_smoke: PASS")
    end)

    T.test("trait_recovery", function()
        -- uses shared kernel T
        T.addPackagePaths()

        -- Verifies orphaned character-trait recovery.
        --
        -- Reproduces the save-breaking scenario: a character carries traits whose
        -- CharacterTraitDefinition no longer exists (the owning mod was disabled).
        -- Such traits must be removed from the character's known-trait list, because the
        -- engine stores an unresolvable trait as a nil entry and then dereferences it
        -- while saving.

        local ROOT =
            T.path("runtime_shared", "PsychopatzCore/Traits/")

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected="
                    .. tostring(expected) .. " actual=" .. tostring(actual))
            end
        end

        -- Engine doubles ------------------------------------------------------------

        local definitions = {}
        local registered = {
            vanilla = { name = "vanilla", registered = true },
            pnc = { name = "pnc", registered = true },
        }

        CharacterTraitDefinition = {
            getCharacterTraitDefinition = function(trait)
                return definitions[trait]
            end,
        }

        -- Exercise the real engine path, including the nil entry the engine produces
        -- when a saved trait name no longer resolves.
        --
        -- The engine backs this list with a java.util.ArrayList, so `size` is the
        -- authoritative length and a nil element is a real element (indexable, and
        -- removable by value). A plain Lua array cannot represent that -- it grows a
        -- hole and `#` truncates -- so the double keeps its own count.
        local function newCharacterTraits(entries, explicitCount)
            local known = {}
            -- `#entries` cannot see a trailing nil, so callers that need to model one
            -- pass the intended length explicitly.
            local count = explicitCount or #entries
            local index
            for index = 1, count do
                known[index] = entries[index]
            end
            local list = {
                size = function(self) return count end,
                get = function(self, i) return known[i + 1] end,
            }
            return {
                known = known,
                count = function() return count end,
                at = function(i) return known[i] end,
                getKnownTraits = function() return list end,
                remove = function(self, trait)
                    local i
                    for i = 1, count do
                        if known[i] == trait then
                            -- ArrayList.remove(index) shifts the tail down, leaving no
                            -- trailing hole, which is why a trailing nil is really gone.
                            local j
                            for j = i, count - 1 do
                                known[j] = known[j + 1]
                            end
                            known[count] = nil
                            count = count - 1
                            return true
                        end
                    end
                    return false
                end,
            }
        end

        local function newCharacter(characterTraits)
            return {
                getCharacterTraits = function() return characterTraits end,
            }
        end

        Events = {
            OnCreatePlayer = { Add = function() end },
            OnPlayerUpdate = { Add = function() end },
        }

        PsychopatzCore = {}
        dofile(ROOT .. "PsychopatzTraitRecovery.lua")
        local Recovery = PsychopatzCore.Traits.Recovery

        -- 1. Registered traits are never touched ------------------------------------

        definitions[registered.vanilla] = { cost = 2 }
        definitions[registered.pnc] = { cost = 0 }
        local healthy = newCharacterTraits({ registered.vanilla, registered.pnc })
        local removed, reason = Recovery.SanitizeCharacter(newCharacter(healthy))
        assertEqual(removed, 0, "healthy character: nothing removed")
        assertEqual(reason, "clean", "healthy character: clean reason")
        assertEqual(healthy.count(), 2, "healthy character: traits preserved")

        -- 2. Orphaned traits are removed, registered ones preserved ----------------

        local orphan = { name = "pnc_orphan" }
        -- `orphan` is deliberately absent from `definitions`.
        local mixed = newCharacterTraits({
            registered.vanilla, orphan, registered.pnc,
        })
        removed, reason = Recovery.SanitizeCharacter(newCharacter(mixed))
        assertEqual(removed, 1, "mixed character: one orphan removed")
        assertEqual(reason, "sanitized", "mixed character: sanitized reason")
        assertEqual(mixed.count(), 2, "mixed character: size shrunk")
        assertEqual(mixed.at(1), registered.vanilla, "mixed character: vanilla kept")
        assertEqual(mixed.at(2), registered.pnc, "mixed character: registered kept")

        -- 3. A literal nil entry (what the engine stores for an unresolvable name) --
        --    is removed too, since a nil is what crashes serialization.

        local withNil = newCharacterTraits({ registered.vanilla, nil }, 2)
        assertEqual(withNil.count(), 2, "nil entry present before sanitize")
        assertEqual(withNil.at(2), nil, "nil entry is the second element")
        removed, reason = Recovery.SanitizeCharacter(newCharacter(withNil))
        assertEqual(removed, 1, "nil entry removed")
        assertEqual(withNil.count(), 1, "nil entry: list shrunk")
        -- Prove no hole remains, i.e. the nil is gone rather than skipped over.
        local index
        local holes = 0
        for index = 1, withNil.count() do
            if withNil.at(index) == nil then holes = holes + 1 end
        end
        assertEqual(holes, 0, "no nil holes remain after sanitize")

        -- 4. Idempotent: a second pass is a no-op --------------------------------

        removed, reason = Recovery.SanitizeCharacter(newCharacter(withNil))
        assertEqual(removed, 0, "second pass removes nothing")
        assertEqual(reason, "clean", "second pass is clean")

        -- 5. Missing/undeclared inputs degrade instead of throwing ----------------

        removed, reason = Recovery.SanitizeCharacter(nil)
        assertEqual(removed, 0, "nil character")
        assertEqual(reason, "no_character", "nil character reason")

        removed, reason = Recovery.SanitizeCharacter({})
        assertEqual(removed, 0, "character without trait container")
        assertEqual(reason, "no_trait_container", "missing container reason")

        -- 6. Without the definition lookup API we must not strip anything ----------

        local savedLookup = CharacterTraitDefinition.getCharacterTraitDefinition
        CharacterTraitDefinition.getCharacterTraitDefinition = nil
        local guarded = newCharacterTraits({ registered.vanilla, orphan })
        removed, reason = Recovery.SanitizeCharacter(newCharacter(guarded))
        assertEqual(removed, 0, "no lookup API: nothing removed")
        assertEqual(guarded.count(), 2, "no lookup API: traits preserved")
        CharacterTraitDefinition.getCharacterTraitDefinition = savedLookup

        -- 7. Install is guarded against double registration -----------------------

        local ok = Recovery.Install()
        assertEqual(ok, false, "second install rejected")

        -- 8. Event wiring tolerates either argument order -------------------------
        -- OnCreatePlayer has been observed with the player in either position, so both
        -- shapes must reach the sanitizer.

        local caught = {}
        Events = {
            OnCreatePlayer = { Add = function(fn) caught.handler = fn end },
            OnPlayerUpdate = { Add = function() end },
        }
        Recovery.Installed = false
        Recovery.Pending = nil
        Recovery.Install()
        assertEqual(type(caught.handler), "function", "OnCreatePlayer handler captured")

        local orderTrait = { name = "order_orphan" }
        -- Trait container first, index second.
        local orderFirst = newCharacterTraits({ registered.vanilla, orderTrait })
        caught.handler(newCharacter(orderFirst), 0)
        assertEqual(orderFirst.count(), 1, "player passed as first argument sanitized")

        -- Index first, player second, with a container that is not ready yet so we also
        -- cover the retry bookkeeping.
        local notReady = {
            getCharacterTraits = function()
                return { getKnownTraits = function() return nil end }
            end,
        }
        caught.handler(0, notReady)
        assertEqual(Recovery.Pending ~= nil, true, "unready character queued for retry")

        -- Once the container becomes ready, the retry pass clears the queue entirely so
        -- the per-tick hook stops costing anything.
        local lateOrphan = { name = "late_orphan" }
        local lateTraits = newCharacterTraits({ registered.vanilla, lateOrphan })
        local lateReady = { getCharacterTraits = function() return lateTraits end }
        assertEqual(Recovery.Pending[0].player, notReady, "queued player recorded")
        Recovery.Pending[0].player = lateReady
        Recovery.RetryPending()
        assertEqual(lateTraits.count(), 1, "queued character sanitized on retry")
        assertEqual(Recovery.Pending, nil, "pending table dropped when empty")

        print("psychopatz_trait_recovery_smoke: ok")
    end)

    T.test("world_events_persistence", function()
        -- uses shared kernel T
        T.addPackagePaths()
        local mem = T.installMemoryStorage()

        local SHARED_ROOT = T.layerRoot("common_shared")
        local VERSIONED_ROOT = T.layerRoot("runtime_shared")
        package.path = VERSIONED_ROOT .. "?.lua;" .. SHARED_ROOT .. "?.lua;" .. package.path

        local function eq(actual, expected, label)
            if actual ~= expected then
                error((label or "eq") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(val, label)
            if not val then error(label or "expected truthy") end
        end

        local function falsy(val, label)
            if val then error((label or "expected falsy") .. " got=" .. tostring(val)) end
        end

        -- Mock PZ Events + ModData + GameTime before initializing PsychopatzCore
        local mockClockHours = 40
        local mockModDataStore = {}
        local hookHandlers = { OnInitGlobalModData = {}, OnSave = {} }

        ModData = {
            getOrCreate = function(key)
                mockModDataStore[key] = mockModDataStore[key] or {}
                return mockModDataStore[key]
            end,
            get = function(key)
                return mockModDataStore[key]
            end,
        }

        Events = {
            OnInitGlobalModData = {
                Add = function(fn) hookHandlers.OnInitGlobalModData[#hookHandlers.OnInitGlobalModData + 1] = fn end,
            },
            OnSave = {
                Add = function(fn) hookHandlers.OnSave[#hookHandlers.OnSave + 1] = fn end,
            },
        }

        function getGameTime()
            return {
                getWorldAgeHours = function() return mockClockHours end,
            }
        end

        PsychopatzCore = {}
        local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
        local ScopedEvents = Core.ScopedWorldEvents
        local Observer = Core.VanillaEventObserver
        local WorldKnowledge = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

        ScopedEvents.Reset()
        Observer.Reset()
        WorldKnowledge.Reset()

        -- Persistence hooks should have installed automatically on module load
        truthy(#hookHandlers.OnSave >= 1, "OnSave persistence hook installed")
        truthy(#hookHandlers.OnInitGlobalModData >= 1, "OnInitGlobalModData persistence hook installed")

        -- 1. Seed utility watermark, active episode, expiring short event, and discovery fingerprint
        Observer.SetUtilityState("electricity", { powerOn = false, cutoffEmitted = true, changedAt = 20 })
        Observer.SetHelicopterState({ active = true, episodeSeq = 7, lastAreaID = "area:80_115" })

        assert(Observer.Observe({
            eventID = "core:utility:electricity_cutoff",
            factID = "fact:core:utility.electricity_cutoff:global",
            semanticType = "utility.electricity_cutoff",
            sourceKind = "utility",
            phase = "transition",
            retention = "historical",
            provenance = "public",
            scope = "global",
            occurredAt = 20,
            observedAt = 20,
        }))

        assert(Observer.Observe({
            eventID = "core:storm:episode:1",
            factID = "fact:core:weather.severe_storm:1",
            semanticType = "weather.severe_storm",
            sourceKind = "weather",
            phase = "start",
            retention = "historical",
            provenance = "environmental",
            x = 8100,
            y = 11500,
            occurredAt = 35,
            observedAt = 35,
            durationHours = 48, -- ends at 83 (stays active at 60)
        }))

        assert(Observer.Observe({
            eventID = "core:ambient:gunfire:old",
            factID = "fact:core:ambient.gunfire:old",
            semanticType = "ambient.gunfire",
            sourceKind = "ambient_meta",
            phase = "instant",
            retention = "historical",
            provenance = "environmental",
            x = 8100,
            y = 11500,
            occurredAt = 38,
            observedAt = 38,
            durationHours = 6,   -- ends at 44 (expired by 60)
            factTTLHours = 12,   -- fact expires at 50
        }))

        assert(Observer.Observe({
            eventID = "core:discovery:ambulance:area:80_115",
            factID = "fact:core:discovery.vehicle_story.ambulance_crash:80_115",
            semanticType = "discovery.vehicle_story.ambulance_crash",
            sourceKind = "randomized_vehicle_story",
            vanillaSourceID = "RVSAmbulanceCrash",
            phase = "discovery",
            retention = "historical",
            provenance = "witnessed",
            fingerprint = "disc:ambulance:80_115",
            x = 8050,
            y = 11550,
            occurredAt = 39,
            observedAt = 39,
        }))

        -- 2. Trigger OnSave hook and save WorldKnowledge payload
        for i = 1, #hookHandlers.OnSave do hookHandlers.OnSave[i]() end
        local savedWkgPayload = WorldKnowledge.ToPayload()
        local shardWritten = false
        for path in pairs(mem.files) do
            if string.find(path, "/core/scoped_world_events", 1, true) then
                shardWritten = true
                break
            end
        end
        truthy(shardWritten, "ModStorage scoped_world_events shard populated")

        -- 3. Simulate full server/session restart at t = 60 hours
        mockClockHours = 60
        ScopedEvents.Reset()
        Observer.Reset()
        WorldKnowledge.Reset()

        local stateLoadedSnapshots = {}
        ScopedEvents.OnStateLoaded(function(snapshot, meta)
            stateLoadedSnapshots[#stateLoadedSnapshots + 1] = {
                snapshot = snapshot,
                meta = meta,
            }
        end, { id = "dt_reconcile_listener" })

        for i = 1, #hookHandlers.OnInitGlobalModData do
            hookHandlers.OnInitGlobalModData[i]()
        end
        local okWkg, wkgErr = WorldKnowledge.FromPayload(savedWkgPayload, { now = mockClockHours })
        truthy(okWkg, wkgErr or "WorldKnowledge FromPayload ok")

        -- Verify active vs expired event separation after reload
        truthy(ScopedEvents.Get("core:utility:electricity_cutoff") ~= nil, "global utility event survives reload")
        truthy(ScopedEvents.Get("core:storm:episode:1") ~= nil, "ongoing storm episode survives reload")
        falsy(ScopedEvents.Get("core:ambient:gunfire:old"), "expired gunfire does NOT reactivate on reload")

        -- Verify OnStateLoaded notified listeners with reconciled active events
        eq(#stateLoadedSnapshots, 1, "OnStateLoaded fired once on reload")
        eq(stateLoadedSnapshots[1].meta.nowHours, 60, "OnStateLoaded carries reload clock")

        -- Verify WorldKnowledge retention pruning on load
        truthy(WorldKnowledge.Ledger.Get(WorldKnowledge.LedgerState, "fact:core:utility.electricity_cutoff:global") ~= nil,
            "historical utility fact retained")
        truthy(WorldKnowledge.Ledger.Get(WorldKnowledge.LedgerState, "fact:core:discovery.vehicle_story.ambulance_crash:80_115") ~= nil,
            "historical ambulance discovery retained")
        falsy(WorldKnowledge.Ledger.Get(WorldKnowledge.LedgerState, "fact:core:ambient.gunfire:old"),
            "expired short-lived gunfire fact pruned on load")

        -- Verify observer watermarks, helicopter episode state, and discovery dedupe survived reload
        eq(Observer.GetUtilityState("electricity").cutoffEmitted, true, "utility watermark survives reload")
        eq(Observer.GetHelicopterState().episodeSeq, 7, "helicopter episode seq survives reload")
        truthy(Observer.HasDiscoveryFingerprint("disc:ambulance:80_115"), "discovery fingerprint survives reload")

        local dupDiscovery = assert(Observer.Observe({
            eventID = "core:discovery:ambulance:area:80_115",
            factID = "fact:core:discovery.vehicle_story.ambulance_crash:80_115",
            semanticType = "discovery.vehicle_story.ambulance_crash",
            sourceKind = "randomized_vehicle_story",
            vanillaSourceID = "RVSAmbulanceCrash",
            phase = "discovery",
            retention = "historical",
            provenance = "witnessed",
            fingerprint = "disc:ambulance:80_115",
            x = 8050,
            y = 11550,
            occurredAt = 61,
            observedAt = 61,
        }))
        eq(dupDiscovery.status, "deduped", "story discovery remains deduped after save/reload")

        -- 4. Verify caps remain strictly enforced when loading oversized payloads
        local oversizedScoped = {
            schema = ScopedEvents.SCHEMA,
            schemaVersion = ScopedEvents.SCHEMA_VERSION,
            events = {},
            history = {},
        }
        for i = 1, 50 do
            oversizedScoped.events[i] = {
                eventID = "ov_ev_" .. i,
                eventType = "storm",
                scope = "local_area",
                scopeID = "area:" .. i .. "_0",
                startsAt = i,
                endsAt = 1000,
            }
        end
        for i = 1, 90 do
            oversizedScoped.history[i] = {
                eventID = "ov_hist_" .. i,
                eventType = "storm",
                scope = "local_area",
                scopeID = "area:0_" .. i,
                startsAt = i,
            }
        end
        assert(ScopedEvents.LoadPayload(oversizedScoped, { nowHours = 100, notify = false }))
        local stats = ScopedEvents.GetStats()
        eq(stats.activeCount, ScopedEvents.MAX_ACTIVE_EVENTS, "active events bounded at 32 after oversized load")
        truthy(stats.historyCount <= ScopedEvents.MAX_HISTORY, "history bounded at <= 64 after oversized load")

        local oversizedObserver = {
            schema = Observer.SCHEMA,
            schemaVersion = Observer.SCHEMA_VERSION,
            utilityWatermarks = {},
            helicopterState = { active = false, episodeSeq = 1 },
            discoveries = {},
            cooldowns = {},
        }
        for i = 1, 320 do
            oversizedObserver.discoveries[i] = "fp:" .. i
        end
        assert(Observer.LoadPayload(oversizedObserver, 100))
        eq(Observer.GetStats().discoveryCount, Observer.MAX_DISCOVERY_FINGERPRINTS,
            "discovery fingerprints bounded at 256 after oversized load")
        falsy(Observer.HasDiscoveryFingerprint("fp:1"), "oldest overflow discovery evicted")
        truthy(Observer.HasDiscoveryFingerprint("fp:320"), "newest discovery preserved")

        print("psychopatz_world_events_persistence_smoke: OK")
    end)

    T.test("rc4_modstorage_parity_diagnostics_orphan_prune_and_single_slot_fast_path", function()
        T.addPackagePaths()
        local Fakes = require("tools.test_kernel.lua.pz_boundary_fakes")
        Fakes.Install({ isServer = false, isClient = false, world = "RC4ParitySave" })

        local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
        local MemoryBackend = require "PsychopatzCore/Storage/PsychopatzStorageMemoryBackend"
        local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
        local WorldAnchor = require "PsychopatzCore/Storage/PsychopatzWorldAnchor"

        -- 1. RC4 validName() parity: list("") rejected, null byte rejected, reserved trailing dot/space rejected
        local mem = MemoryBackend.new()
        Backend.setOverride(mem)

        local okListEmpty = pcall(mem.list, mem, "")
        T.falsy(okListEmpty, "MemoryBackend.list('') throws like PZ 42.23-RC4 ModStorage.validName")

        local normNull, errNull = Backend.normalizePath("local/core/bad\0name.bin")
        T.equal(normNull, nil, "null byte rejected by normalizePath")
        T.equal(errNull, "null_byte_forbidden")

        local normResSpace, errResSpace = Backend.normalizePath("local/core/CON .txt")
        T.equal(normResSpace, nil, "reserved name with trailing space rejected")
        T.equal(errResSpace, "reserved_name_forbidden")

        -- 2. Unconditional RC4 call-stack SecurityException diagnostic capture
        local savedGetModStorage = _G.getModStorage
        Backend.setOverride(nil)
        _G.getModStorage = function(modId)
            error("SecurityException: The game may not use the storage of mod " .. tostring(modId) .. ", which is not on the call stack")
        end
        local warmed, warmErr = Backend.warmHandle()
        T.falsy(warmed, "warmHandle returns false on SecurityException")
        T.truthy(string.find(tostring(warmErr), "SecurityException", 1, true) ~= nil, "warmHandle returns SecurityException error")
        local diagErr = StoreManager.getDiagnostics()
        T.falsy(diagErr.backendAvailable, "diagnostics report backendAvailable=false on failure")
        T.truthy(string.find(tostring(diagErr.lastBackendError), "SecurityException", 1, true) ~= nil, "diagnostics expose lastBackendError")

        _G.getModStorage = savedGetModStorage
        Backend.setOverride(mem)
        local diagOk = StoreManager.getDiagnostics()
        T.truthy(diagOk.backendAvailable, "diagnostics recover backendAvailable=true")
        T.equal(diagOk.lastBackendError, nil, "lastBackendError cleared on valid handle")

        -- 4. Single-slot ShardIO.readShard fast path (1 file open instead of 2)
        StoreManager.reset()
        local uuid1 = WorldAnchor.resolveOrCreate({ anchorTable = {}, seedHint = "rc4_fast_1" })
        StoreManager.mountWorld(uuid1, { saveName = "RC4FastPath" })
        local payload = "single-slot-v1"
        StoreManager.registerStore({
            storeId = "core.single_slot_test",
            namespace = "core",
            scope = "world",
            baseName = "single_slot",
            schemaVersion = 1,
            onEncode = function(w) w:beginSection(1, 0):writeString(payload) end,
            onDecode = function(r) return r:readString() end,
        })
        local okCommit = StoreManager.commitShard("core.single_slot_test")
        T.truthy(okCommit, "first commit writes single slot (.b.bin)")

        mem:resetStats()
        local loaded1, status1 = StoreManager.loadShard("core.single_slot_test")
        T.equal(loaded1, "single-slot-v1", "single-slot payload loaded accurately")
        T.equal(status1, "ok")
        T.equal(mem.stats.opensRead, 1, "single-slot load opens file exactly once (no redundant peekSlot double-open)")

        -- Second commit writes .a.bin so both slots exist; dual-slot path still peeks & picks highest gen
        payload = "dual-slot-v2"
        T.truthy(StoreManager.commitShard("core.single_slot_test"))
        mem:resetStats()
        local loaded2, status2 = StoreManager.loadShard("core.single_slot_test")
        T.equal(loaded2, "dual-slot-v2", "dual-slot load picks highest generation")
        T.equal(status2, "ok")
        T.equal(mem.stats.opensRead, 3, "dual-slot load peeks both headers then decodes winner")

        -- 5. pruneWorld sweeps unindexed orphan files across namespaces & world root
        StoreManager.flushAll()
        -- Inject unindexed orphan files simulating a crash before worlds/index.json updated
        T.truthy(Backend.writeText("worlds/" .. uuid1 .. "/hoomans/crashed_orphan.a.bin", "orphan", false))
        T.truthy(Backend.writeText("worlds/" .. uuid1 .. "/trading/crashed_trade.b.bin", "orphan", false))
        T.truthy(Backend.writeText("worlds/" .. uuid1 .. "/stray_temp.bin", "orphan", false))

        local uuid2 = WorldAnchor.generateUuid("rc4_fast_2")
        StoreManager.mountWorld(uuid2, { saveName = "RC4Active" })
        local okPrune, deletedCount = StoreManager.pruneWorld(uuid1)
        T.truthy(okPrune, "pruneWorld succeeds on inactive world")
        T.truthy(deletedCount >= 5, "pruneWorld deleted indexed shards + unindexed orphans")
        T.falsy(Backend.exists("worlds/" .. uuid1 .. "/hoomans/crashed_orphan.a.bin"), "hoomans orphan swept")
        T.falsy(Backend.exists("worlds/" .. uuid1 .. "/trading/crashed_trade.b.bin"), "trading orphan swept")
        T.falsy(Backend.exists("worlds/" .. uuid1 .. "/stray_temp.bin"), "world root stray file swept")

        -- Missing world with no disk files still returns world_not_found
        local okMiss, errMiss = StoreManager.pruneWorld("w-deadbeef-00000001-00000002")
        T.falsy(okMiss, "unknown empty world rejected")
        T.equal(errMiss, "world_not_found")
    end)
end)

return T.finish("storage_persistence.storage_codecs_authority")
