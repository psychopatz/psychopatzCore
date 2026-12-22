-- Consolidated PsychopatzCore domain test suite: actors/actor_services_providers_core (11 cases)
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("actors.actor_services_providers_core", function()
    T.test("actor_archetype_registry", function()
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
        local Registry = Actors.Archetypes

        local registered, registerReason = Registry:Register({
            id = "projecthoomans.doctor",
            aliases = { "Doctor" },
            label = "Doctor",
            sourceMod = "ProjectHoomans",
            tags = { "civilian", "medical" },
            visualProfile = "colonist",
            skillBias = { FirstAid = { min = 5, max = 8 } },
            appearance = {
                mode = "authored",
                male = { { "Base.Hat_SurgicalCap" } },
            },
            inventory = {
                bagChoices = { "Base.Bag_DoctorBag" },
                items = {
                    {
                        key = "doctor_bandage",
                        type = "Base.Bandage",
                        stack = 4,
                        preferredContainer = "bag",
                    },
                },
            },
            extensions = {
                ["projecthoomans.archetype"] = {
                    allowedJobs = { MedicalCare = true },
                },
            },
        })
        truthy(registered, registerReason)

        local definition = Registry:Get("Doctor")
        truthy(definition, "alias resolves to authored archetype")
        equal(definition.id, "projecthoomans.doctor", "canonical archetype ID")
        equal(definition.inventory.items[1].fullType, "Base.Bandage",
            "item full type normalized")
        equal(definition.inventory.items[1].quantity, 4,
            "item quantity normalized")
        equal(definition.skillBias.FirstAid.min, 5, "skill bias preserved")
        equal(definition.extensions["projecthoomans.archetype"].allowedJobs.MedicalCare,
            true, "adopter extension preserved")

        local duplicate, duplicateReason = Registry:Register({
            id = "projecthoomans.doctor",
            aliases = { "Doctor" },
            label = "Doctor",
            sourceMod = "ProjectHoomans",
            tags = { "civilian", "medical" },
            visualProfile = "colonist",
            skillBias = { FirstAid = { min = 5, max = 8 } },
            appearance = {
                mode = "authored",
                male = { { "Base.Hat_SurgicalCap" } },
            },
            inventory = {
                bagChoices = { "Base.Bag_DoctorBag" },
                items = {
                    {
                        key = "doctor_bandage",
                        type = "Base.Bandage",
                        stack = 4,
                        preferredContainer = "bag",
                    },
                },
            },
            extensions = {
                ["projecthoomans.archetype"] = {
                    allowedJobs = { MedicalCare = true },
                },
            },
        })
        truthy(duplicate, duplicateReason)
        equal(duplicateReason, "already_registered",
            "identical registration is idempotent")

        local conflict, conflictReason = Registry:Register({
            id = "projecthoomans.doctor",
            label = "Conflicting Doctor",
            sourceMod = "OtherMod",
        })
        equal(conflict, false, "conflicting registration rejected")
        equal(conflictReason, "archetype_id_conflict",
            "conflicting registration reason")

        print("psychopatz_actor_archetype_registry_smoke: PASS")
    end)

    T.test("actor_compact_appearance", function()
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
        local Factory = require "PsychopatzCore/Actors/PsychopatzActorFactory"
        local Persistence =
            require "PsychopatzCore/Actors/PsychopatzActorPersistence"
        local Presentation =
            require "PsychopatzCore/Actors/PsychopatzActorPresentation"
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

        local registry = Actors.NewRegistry()
        local generated, reason = registry:Create({
            actorId = "appearance:test:generated",
            identitySeed = "appearance-generated-seed",
            archetypeID = "survivor.appearance",
        })
        truthy(generated, reason)

        local beforePortrait = assert(Presentation.BuildPortrait(generated))
        local beforePortraitJSON = assert(Json.Encode(beforePortrait))

        local saved = assert(registry:Save())
        local wrapper = assert(Json.Decode(saved))
        local compact = wrapper.actors[1].appearance
        equal(compact.mode, "generated", "generated appearance compact mode")
        equal(compact.generatorVersion, Factory.GENERATOR_VERSION,
            "generated appearance version")
        equal(compact.value, nil, "generated compact payload has no full appearance")
        equal(compact.resolved, nil, "generated compact payload has no resolved cache")
        local compactBytes = #assert(Json.Encode(compact))
        truthy(compactBytes <= 180,
            "generated compact appearance exceeds 180-byte budget: "
                .. tostring(compactBytes))

        local fresh = Actors.NewRegistry()
        truthy(fresh:Load(saved), "generated compact reload")
        local restored = fresh:Get(generated.actorId)
        truthy(restored, "restored generated actor")
        local afterPortrait = assert(Presentation.BuildPortrait(restored))
        equal(assert(Json.Encode(afterPortrait)), beforePortraitJSON,
            "portrait byte parity after compact reload")
        equal(assert(Json.Encode(restored.appearance)),
            assert(Json.Encode(generated.appearance)),
            "rich generated appearance reconstructed exactly")

        -- Authored/custom appearance cannot be reduced to the generated token.
        local authoredRegistry = Actors.NewRegistry()
        local authored = assert(authoredRegistry:Create({
            actorId = "appearance:test:authored",
            identitySeed = "appearance-authored-seed",
            identity = {
                displayName = "Authored Appearance",
                survivor = {
                    forename = "Authored",
                    surname = "Appearance",
                    gender = "female",
                },
            },
            appearance = {
                policy = {
                    schemaVersion = 2,
                    mode = "authored",
                    outfit = "none",
                    hairModel = "Long2",
                    slots = {
                        Torso_Upper = {
                            mode = "item",
                            type = "Base.JacketLong_Random",
                            wornSlot = "Torso_Upper",
                        },
                    },
                },
                resolved = {
                    outfit = "none",
                    hairModel = "Long2",
                    skinTone = "light",
                    slots = {
                        Torso_Upper = "Base.JacketLong_Random",
                    },
                },
            },
        }))
        local authoredSaved = assert(authoredRegistry:Save())
        local authoredWrapper = assert(Json.Decode(authoredSaved))
        equal(authoredWrapper.actors[1].appearance.mode, "full",
            "authored appearance retained full")
        truthy(authoredWrapper.actors[1].appearance.value,
            "authored full appearance payload missing")
        local authoredFresh = Actors.NewRegistry()
        truthy(authoredFresh:Load(authoredSaved), "authored compact reload")
        equal(assert(Json.Encode(authoredFresh:Get(authored.actorId).appearance)),
            assert(Json.Encode(authored.appearance)),
            "authored appearance exact parity")

        -- A durable visual change to an actor that was originally generated must not
        -- be silently thrown away simply because its contract says GENERATED_DEFAULT.
        local changed = registry:Get(generated.actorId)
        changed.appearance.resolved.hairModel = "durable_changed_hair"
        local committed, commitReason = registry:Commit(
            changed.actorId,
            { appearance = changed.appearance },
            changed.revision
        )
        truthy(committed, commitReason)
        local changedSaved = assert(registry:Save())
        local changedWrapper = assert(Json.Decode(changedSaved))
        equal(changedWrapper.actors[1].appearance.mode, "full",
            "changed generated appearance must fall back to full")
        local changedFresh = Actors.NewRegistry()
        truthy(changedFresh:Load(changedSaved), "changed appearance reload")
        equal(changedFresh:Get(generated.actorId).appearance.resolved.hairModel,
            "durable_changed_hair", "durable visual change survives")

        -- Unsupported generator versions fail explicitly rather than silently
        -- regenerating a different face.
        local unsupported, unsupportedReason = Factory.ExpandAppearance({
            schemaVersion = 1,
            mode = "generated",
            generatorVersion = 999,
        }, generated.identity)
        equal(unsupported, nil, "unsupported generator rejected")
        equal(unsupportedReason, "appearance_generator_unsupported",
            "unsupported generator reason")

        -- Unsupported compact actor schema versions are rejected strictly (zero legacy v1 shim).
        local unsupportedCompact, unsupportedCompactReason = Persistence.DecodeActor({
            schema = Persistence.ACTOR_SCHEMA,
            schemaVersion = 1,
            actorId = "appearance:test:unsupported-compact",
            revision = 1,
            identity = generated.identity,
            appearance = generated.appearance,
        })
        equal(unsupportedCompact, nil, "retired compact schema v1 rejected")
        equal(unsupportedCompactReason, "actor_compact_schema_mismatch",
            "retired compact schema v1 rejection reason")

        print("psychopatz_actor_compact_appearance_smoke: PASS bytes="
            .. tostring(compactBytes))
    end)

    T.test("actor_large_registry", function()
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
        local Persistence =
            require "PsychopatzCore/Actors/PsychopatzActorPersistence"

        local registry = Actors.NewRegistry()
        local COUNT = 900

        for index = 1, COUNT do
            local actor, reason = registry:Create({
                actorId = string.format("large:actor:%04d", index),
                identitySeed = "large-registry-seed:" .. tostring(index),
                world = {
                    location = {
                        kind = "world",
                        x = 1000 + index,
                        y = 2000 + index,
                        z = 0,
                    },
                },
            })
            truthy(actor, reason)
        end

        equal(registry:Count(), COUNT, "source actor count")
        local serialized, reason = registry:Save()
        truthy(serialized, reason)
        truthy(#serialized > 1024 * 1024,
            "fixture must exceed generic one-megabyte JSON decode limit")
        truthy(#serialized < Persistence.MAX_REGISTRY_BYTES,
            "fixture remains inside actor-registry bound")

        local fresh = Actors.NewRegistry()
        truthy(fresh:Load(serialized), "large compact registry reload")
        equal(fresh:Count(), COUNT, "reloaded actor count")

        local first = fresh:Get("large:actor:0001")
        local last = fresh:Get("large:actor:0900")
        truthy(first and last, "boundary actors restored")
        equal(first.personalInventory.mode, "SEED_ONLY",
            "first actor remains compact")
        equal(last.personalInventory.mode, "SEED_ONLY",
            "last actor remains compact")
        equal(last.world.location.position.x, 1900,
            "last actor world state restored")

        print("psychopatz_actor_large_registry_smoke: PASS bytes=" .. #serialized)
    end)

    T.test("actor_map_journey_parity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local COMMON = T.layerRoot("common_shared")
        package.path = COMMON .. "?.lua;" .. package.path
        local Journey = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupJourney"
        local Projection = require "PsychopatzCore/Actors/PsychopatzActorProjection"
        local Presentation = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPresentation"
        local journey = assert(Journey.New("group:test", {
            origin = {x=0,y=0,z=0}, destination = {x=100,y=0,z=0}, speed=10,
        }, 0))
        for _, provider in ipairs({"ProjectHoomans", "DTAbstract", "DTLive"}) do
            local entry = assert(Projection.ValidateEntry({actorID="npc:"..provider,
                provider=provider, providerState="abstract", sourceID="SurvivorWorld",
                positionSource="group", groupID="group:test", position={x=3,y=2,z=0},
                updatedAt=0, journey=journey}))
            assert(entry.positionSource == "group", "transport discarded position authority")
            local position = Presentation.ProjectActorPosition(entry, 1)
            assert(position.x == 13 and position.y == 2, "providers disagree on abstract movement/offset")
            assert(entry.position.x == 3 and entry.journey.distanceTravelled == 0, "display mutated authority")
            entry.providerState = "materialized"
            assert(Presentation.ProjectActorPosition(entry, 1).x == 3, "live actor extrapolated with group")
            entry.providerState = "abstract"
            entry.positionSource = "actor_override"
            assert(Presentation.ProjectActorPosition(entry, 1).x == 3, "provider position overridden")
            entry.positionSource = "group"
            entry.journey.state = "paused"
            assert(Presentation.ProjectActorPosition(entry, 1).x == 3, "paused journey moved")
            entry.journey.state = "waiting"
            entry.journey.waitRemainingHours = 2
            entry = assert(Projection.ValidateEntry(entry))
            assert(entry.journey.waitRemainingHours == 2, "transport dropped remaining wait")
            assert(Presentation.ProjectActorPosition(entry, 1).x == 3, "waiting journey moved early")
            assert(Presentation.ProjectActorPosition(entry, 3).x == 13, "wait did not resume correctly")
            assert(Presentation.ProjectActorPosition(entry, -1).x == 3, "clock rollback moved actor")
            entry.journey.distanceTotal = 500
            assert(Presentation.ProjectActorPosition(entry, 3).x == 3, "truncated route extrapolated")
        end
        -- Exercise the client entry point used by both Hoomans and DTAbstract.
        package.path = T.path("runtime_client", "?.lua;")
            .. T.path("runtime_shared", "?.lua;") .. package.path
        local entry = assert(Projection.ValidateEntry({actorID="npc:shared", sourceID="SurvivorWorld",
            provider="DTAbstract", providerState="abstract", positionSource="group", groupID="group:test",
            position={x=3,y=2,z=0}, updatedAt=0, journey=journey}))
        package.preload["PsychopatzCore/Actors/PsychopatzActorProjectionClient"] = function()
            return { List = function() return {entry} end, Get = function() return entry end }
        end
        getGameTime = function() return {getWorldAgeHours = function() return 1 end} end
        local Client = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        assert(Client.ListActors(false)[1].position.x == 13, "shared client did not project moving actor")
        assert(Client.ListActors(true)[1].position.x == 3, "raw authority projection was mutated")
        print("psychopatz_actor_map_journey_parity_smoke: PASS")
    end)

    T.test("actor_names", function()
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

        local Names = require "PsychopatzCore/Actors/PsychopatzActorNames"

        local first = Names.ResolveNickname("Patrick", "identity-patrick")
        equal(first, Names.ResolveNickname("Patrick", "identity-patrick"),
            "nickname resolution is deterministic")
        truthy(first == "Pat" or first == "Paddy" or first == "Rick",
            "nickname stays within the forename alias set")
        equal(Names.ResolveNickname("Patrick", "identity-patrick", {
            nickname = "Patch",
        }), "Patch", "explicit nickname overrides generated alias")
        equal(Names.ResolveNickname("Ben", "identity-ben"), "Ben",
            "short forename remains a valid nickname")

        -- Gender-aware nickname resolution for unisex forenames like Francis.
        local maleFrancis = Names.ResolveNickname("Francis", "identity-francis", { isFemale = false })
        local femaleFrancis = Names.ResolveNickname("Francis", "identity-francis", { isFemale = true })
        truthy(maleFrancis == "Frank" or maleFrancis == "Frankie",
            "male Francis resolves to a male nickname alias")
        truthy(femaleFrancis == "Fran",
            "female Francis resolves to a female nickname alias")
        local femaleFrancisParts = Names.ResolveParts({
            id = "npc-francis-f",
            firstName = "Francis",
            surname = "Mercer",
            isFemale = true,
        }, { resolveNickname = true, includeNickname = true })
        truthy(femaleFrancisParts.nickname == "Fran",
            "ResolveParts propagates source.isFemale to nickname resolution")
        local maleFrancisParts = Names.ResolveParts({
            id = "npc-francis-m",
            firstName = "Francis",
            surname = "Mercer",
            isFemale = false,
        }, { resolveNickname = true, includeNickname = true })
        truthy(maleFrancisParts.nickname == "Frank" or maleFrancisParts.nickname == "Frankie",
            "ResolveParts propagates male gender to nickname resolution")

        equal(Names.FormatDisplayName("Patrick Parker", "Pat"),
            "Patrick Parker (Pat)",
            "known nickname is appended to the full display name")
        equal(Names.FormatDisplayName("Patrick", "Patrick"),
            "Patrick",
            "full-name duplicate nickname is not appended")

        local parts = Names.ResolveParts({
            id = "npc-patrick",
            firstName = "Patrick",
            surname = "Parker",
        }, { resolveNickname = true, includeNickname = true })
        equal(parts.fullName, "Patrick Parker", "identity parts preserve full name")
        equal(parts.displayName, "Patrick Parker (" .. parts.nickname .. ")",
            "identity parts expose the formatted display name")
        local parsed = Names.ResolveParts({
            displayName = "Patrick Parker (Pat)",
        }, { resolveNickname = true })
        equal(parsed.fullName, "Patrick Parker",
            "formatted display names keep surname separate from nickname")
        equal(parsed.nickname, "Pat",
            "formatted display names recover the nickname facet")

        local generated = Names.Generate("identity-generated", false, "survivor", {
            saveSeed = "save-generated",
            namespace = "test.actor.names",
        })
        truthy(string.find(generated, "%S+ %S+"),
            "Core name generation supplies forename and surname")

        local catalog = Names.CatalogInfo()
        truthy(catalog.maleFirstCount > 0 and catalog.femaleFirstCount > 0
            and catalog.surnameCount > 0,
            "Core exposes a usable name catalog")

        print("psychopatz_actor_names_smoke: PASS")
    end)

    T.test("actor_notification_toast", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("runtime_client")
        package.path = ROOT .. "?.lua;" .. package.path

        PsychopatzCore = {}

        local Notifications = require
            "PsychopatzCore/UI/PsychopatzActorNotificationToast"

        Notifications.Clear()

        local persistent, persistentReason = Notifications.Show({
            id = "toast:actor:persistent",
            actorID = "actor:toast:persistent",
            name = "Trader Persistent",
            message = "A trader is operating nearby.",
            persistent = true,
            portraitSpec = {
                actorID = "actor:toast:persistent",
                face = {},
            },
        })
        assert(persistent == true, persistentReason)
        assert(Notifications.Queue[1].persistent == true,
            "proximity actor notifications must opt into persistent presentation")
        assert(type(Notifications.Update) == "function",
            "actor notifications need an in-place update API for proximity refresh")
        local updated, updateReason = Notifications.Update(
            "toast:actor:persistent",
            {
                id = "toast:actor:persistent",
                actorID = "actor:toast:persistent",
                name = "Trader Persistent",
                message = "The trader is still operating nearby.",
                persistent = true,
            }
        )
        assert(updated == true, updateReason)
        assert(Notifications.Queue[1].message
                == "The trader is still operating nearby.",
            "persistent actor notifications did not refresh in place")
        assert(Notifications.Dismiss("toast:actor:persistent") == true,
            "persistent actor notification did not dismiss explicitly")

        assert(Notifications.MAX_QUEUE >= 4,
            "actor notification queue must be bounded but usable")

        local shown, reason = Notifications.Show({
            id = "toast:actor:one",
            actorID = "actor:toast:one",
            name = "Trader Ada",
            message = "A trading caravan arrived.",
            portraitSpec = {
                actorID = "actor:toast:one",
                face = {},
            },
            factionBadge = {
                factionID = "faction:toast:one",
                glyph = "T",
            },
            actions = {
                {
                    id = "talk",
                    label = "Talk",
                    callback = function() end,
                },
            },
        })
        assert(shown == true, reason)
        assert(Notifications.Queue[1].actorID == "actor:toast:one",
            "toast did not retain canonical actor identity")
        assert(Notifications.Queue[1].portraitSpec.actorID == "actor:toast:one",
            "toast did not retain canonical portrait input")
        assert(Notifications.Queue[1].factionBadge.glyph == "T",
            "toast did not retain optional faction badge")
        assert(Notifications.Queue[1].actions[1].id == "talk",
            "toast did not retain optional action")

        local actionCalls = 0
        local actionAccepted, actionReason = Notifications.InvokeAction({
            id = "toast:actor:action",
            actions = {
                {
                    id = "talk",
                    label = "Talk",
                    callback = function()
                        actionCalls = actionCalls + 1
                        return false, "conversation_denied"
                    end,
                },
            },
        }, 1)
        assert(actionAccepted == false and actionReason == "conversation_denied",
            "toast action result was not returned to the caller")
        assert(actionCalls == 1, "toast action callback was not invoked exactly once")

        local callbackAccepted, callbackReason = Notifications.InvokeAction({
            id = "toast:actor:error",
            actions = {
                {
                    id = "talk",
                    label = "Talk",
                    callback = function()
                        error("callback exploded")
                    end,
                },
            },
        }, 1)
        assert(callbackAccepted == false
                and callbackReason == "notification_action_callback_error",
            "toast callback errors were not contained and surfaced")

        local duplicate, duplicateReason = Notifications.Show({
            id = "toast:actor:one",
            actorID = "actor:toast:one",
            message = "duplicate",
        })
        assert(duplicate == false and duplicateReason == "duplicate",
            "actor toast duplicate suppression changed")

        for index = 2, Notifications.MAX_QUEUE + 3 do
            Notifications.Show({
                id = "toast:bounded:" .. tostring(index),
                actorID = "actor:toast:" .. tostring(index),
                name = "Trader " .. tostring(index),
                message = "short",
            })
        end
        assert(#Notifications.Queue <= Notifications.MAX_QUEUE,
            "actor toast queue exceeded its bound")

        assert(Notifications.Dismiss(Notifications.Queue[1].id) == true,
            "actor toast dismiss did not acknowledge an item")

        print("psychopatz_actor_notification_toast_smoke: PASS")
    end)

    T.test("actor_persona_knowledge", function()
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
        local Persona = Actors.Persona
        local Knowledge = Actors.Knowledge
        local registry = Actors.NewRegistry()

        local actor, actorReason = registry:Create({
            actorId = "actor:portable:one",
            identitySeed = "portable-stable-seed",
            starterItems = {},
            persona = {
                backstory = {
                    selectionSetVersion = "hoomans:2",
                    selections = {
                        former_job = {
                            id = "former_job.mechanic",
                            version = 2,
                            sourceKey = "pnc.backstory",
                        },
                        hometown = { id = "hometown.rosewood", version = 1 },
                    },
                },
            },
        })
        truthy(actor, actorReason)
        equal(actor.identity.identitySeed, "portable-stable-seed", "stable identity seed")
        truthy(actor.persona, "persona is Core-owned")
        local backstory = Persona.GetBackstory(actor.persona, "former_job")
        equal(backstory.id, "former_job.mechanic", "versioned backstory selection")
        equal(backstory.version, 2, "backstory version")
        equal(actor.persona.biography, nil, "no biography paragraph stored")

        local unauthorized, unauthorizedReason = Knowledge.Record(actor.knowledge, {
            playerKey = "char:alice",
            factID = "history.hometown",
            value = "hometown.rosewood",
            status = "confirmed",
            evidence = { id = "client-forged", sourceType = "conversation" },
        }, "client")
        equal(unauthorized, nil, "client Knowledge mutation rejected")
        equal(unauthorizedReason, "server_authority_required", "Knowledge authority")

        local learned, learnedReason = Knowledge.Record(actor.knowledge, {
            playerKey = "char:alice",
            factID = "history.hometown",
            value = "hometown.rosewood",
            status = "confirmed",
            confidence = 0.95,
            discoveredAt = 10,
            evidence = {
                id = "alice-disclosure",
                sourceType = "radio_disclosure",
                direction = "npc_to_player",
                sourceEventID = "conversation:one",
                payload = { selection = "hometown.rosewood" },
            },
        }, "server", actor.knowledge.revision)
        truthy(learned, learnedReason)

        local second, secondReason = Knowledge.Record(learned, {
            playerKey = "char:bob",
            factID = "history.hometown",
            value = "hometown.muldraugh",
            status = "suspected",
            confidence = 0.2,
            discoveredAt = 11,
            evidence = {
                id = "bob-rumor",
                sourceType = "trusted_gossip",
                payload = { rumor = true },
            },
        }, "server", learned.revision)
        truthy(second, secondReason)

        local aliceFact = Knowledge.Get(second, "char:alice", "history.hometown")
        local bobFact = Knowledge.Get(second, "char:bob", "history.hometown")
        equal(aliceFact.status, "confirmed", "confirmed fact status")
        equal(aliceFact.value, "hometown.rosewood", "Alice fact value")
        equal(aliceFact.evidence[1].sourceType, "radio_disclosure",
            "disclosure evidence preserved")
        equal(bobFact.status, "suspected", "Bob fact status isolated")
        equal(bobFact.value, "hometown.muldraugh", "Bob fact value isolated")
        equal(Knowledge.Get(second, "char:alice", "history.education"), nil,
            "Alice has no unlearned fact")

        local committed, commitReason = registry:Commit(actor.actorId, {
            knowledge = second,
        }, actor.revision)
        truthy(committed, commitReason)
        local saved, saveReason = registry:Save()
        truthy(saved, saveReason)

        local fresh = Actors.NewRegistry()
        truthy(fresh:Load(saved), "persona and Knowledge reload")
        local restored = fresh:Get(actor.actorId)
        equal(restored.identity.identitySeed, actor.identity.identitySeed,
            "identity seed survives reload")
        equal(Persona.GetBackstory(restored.persona, "hometown").id,
            "hometown.rosewood", "backstory survives reload")
        equal(Knowledge.Get(restored.knowledge, "char:alice", "history.hometown").status,
            "confirmed", "Alice Knowledge survives reload")
        equal(Knowledge.Get(restored.knowledge, "char:bob", "history.hometown").value,
            "hometown.muldraugh", "Bob Knowledge survives reload")
        equal(restored.knowledge.byPlayer["player:char:alice"].facts
            ["history.hometown"].evidence[1].sourceEventID,
            "conversation:one", "evidence survives reload")

        local valid, validReason = Knowledge.Validate(restored.knowledge)
        truthy(valid, validReason)
        local personaValid, personaReason = Persona.Validate(restored.persona)
        truthy(personaValid, personaReason)

        print("psychopatz_actor_persona_knowledge_smoke: PASS")
    end)

    T.test("actor_projection_sync", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local COMMON = T.layerRoot("common_shared")
        local SERVER = T.layerRoot("runtime_server")
        local CLIENT = T.layerRoot("runtime_client")
        package.path = table.concat({
            COMMON .. "?.lua",
            SERVER .. "?.lua",
            CLIENT .. "?.lua",
            package.path,
        }, ";")

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Projection = require "PsychopatzCore/Actors/PsychopatzActorProjection"

        local authorityRegistry = Actors.NewRegistry()
        local actor, reason = authorityRegistry:Create({
            actorId = "actor:projection:test",
            identitySeed = "projection-test",
            world = { position = { x = 100, y = 200, z = 0 } },
        })
        assert(actor, reason)

        local world = Actors.World.StartJourney(actor.world, actor.actorId, {
            journeyID = "journey:projection:test",
            origin = { x = 100, y = 200, z = 0 },
            destination = { x = 300, y = 200, z = 0 },
            speed = 20,
            startAt = 0,
        }, 0)
        assert(world)
        local committed = authorityRegistry:Commit(
            actor.actorId, { world = world }, actor.revision)
        assert(committed)

        -- Authority projection. This is the only object the client will receive.
        local serverActor = authorityRegistry:Get(actor.actorId)
        local Presentation =
            require "PsychopatzCore/Actors/PsychopatzActorPresentation"
        local projected = assert(Projection.ProjectActor(serverActor, 5, {
            sourceID = "fixture",
            provider = "DTAbstract",
            providerState = "abstract",
            groupID = "agroup:projection",
            communityID = "community:projection",
            factionID = "faction:projection",
            role = "trader",
            markerID = "npc",
            label = "Projection Trader",
            portrait = Presentation.BuildPortrait(serverActor),
            capabilities = {
                select = true,
                track = true,
            },
        }))
        assert(projected.position.x == 200 and projected.position.y == 200,
            "authority projection did not use canonical journey position")

        local snapshot = {
            schema = Projection.SCHEMA,
            schemaVersion = Projection.SCHEMA_VERSION,
            sourceID = "fixture",
            snapshotRevision = 1,
            entries = { projected },
        }

        -- Client store is intentionally distinct from the authority actor registry.
        local clientStore = Projection.NewStore()
        assert(clientStore ~= authorityRegistry, "client reused authority registry")
        assert(clientStore:ApplySnapshot(snapshot))
        local clientActor = assert(clientStore:Get(actor.actorId))
        assert(clientActor.position.x == 200 and clientActor.position.y == 200,
            "client did not apply projected position")
        assert(clientActor.journey.state == "en_route",
            "journey summary was not projected")
        assert(clientActor.provider == "DTAbstract"
            and clientActor.providerState == "abstract",
            "provider presentation state was lost")
        assert(clientActor.groupID == "agroup:projection"
            and clientActor.communityID == "community:projection"
            and clientActor.factionID == "faction:projection",
            "survivor-world context was lost in projection transport")
        assert(clientActor.role == "trader"
            and clientActor.markerID == "npc",
            "role/marker metadata was lost")
        assert(clientActor.portrait
            and clientActor.portrait.actorID == actor.actorId,
            "portrait metadata was lost")
        assert(clientActor.capabilities
            and clientActor.capabilities.track == true,
            "capabilities were lost")

        -- Advance only the authority. Client must remain unchanged until a new
        -- projection revision is delivered.
        local authorityActor = authorityRegistry:Get(actor.actorId)
        local advanced = Actors.World.AdvanceJourney(authorityActor.world, 8)
        assert(authorityRegistry:Commit(
            actor.actorId, { world = advanced }, authorityActor.revision))
        assert(clientStore:Get(actor.actorId).position.x == 200,
            "client leaked authority registry mutation")

        local nextProjection = assert(Projection.ProjectActor(
            authorityRegistry:Get(actor.actorId), 8, {
                sourceID = "fixture",
                provider = "DTAbstract",
                providerState = "abstract",
            }))
        assert(nextProjection.position.x == 260,
            "authority second projection is wrong")
        assert(clientStore:ApplySnapshot({
            schema = Projection.SCHEMA,
            schemaVersion = Projection.SCHEMA_VERSION,
            sourceID = "fixture",
            snapshotRevision = 2,
            entries = { nextProjection },
        }))
        assert(clientStore:Get(actor.actorId).position.x == 260,
            "client did not advance after new snapshot")

        local stale, staleReason = clientStore:ApplySnapshot(snapshot)
        assert(stale == false and staleReason == "stale_snapshot",
            "stale snapshot was not rejected")
        assert(clientStore:Get(actor.actorId).position.x == 260,
            "stale snapshot rolled client state backward")

        print("psychopatz_actor_projection_sync_smoke: PASS")
    end)

    T.test("actor_projection_transport", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local COMMON = T.layerRoot("common_shared")
        local SERVER = T.layerRoot("runtime_server")
        local CLIENT = T.layerRoot("runtime_client")
        package.path = table.concat({
            COMMON .. "?.lua",
            SERVER .. "?.lua",
            CLIENT .. "?.lua",
            package.path,
        }, ";")

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Projection = Actors.Projection
        Projection.ClientStore = Projection.NewStore()

        local player = { id = "player:projection" }
        getSpecificPlayer = function() return player end
        getPlayer = function() return player end
        isServer = function() return true end

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.COMMAND_MODULE = "PsychopatzCore"
        PsychopatzCore.Actors = Actors
        package.preload["PsychopatzCore/00_PsychopatzCore_Init"] =
            function() return PsychopatzCore end

        local serverHandlers = {}
        local clientHandlers = {}
        local createPlayerHandlers = {}
        Events = {
            OnClientCommand = {
                Add = function(callback) serverHandlers[#serverHandlers + 1] = callback end,
            },
            OnServerCommand = {
                Add = function(callback) clientHandlers[#clientHandlers + 1] = callback end,
            },
            OnGameStart = { Add = function() end },
            OnCreatePlayer = {
                Add = function(callback)
                    createPlayerHandlers[#createPlayerHandlers + 1] = callback
                end,
            },
        }

        local serverPayloads = {}
        sendServerCommand = function(target, module, command, args)
            assert(target == player, "projection sent to wrong player")
            serverPayloads[#serverPayloads + 1] = args
            for _, callback in ipairs(clientHandlers) do
                callback(module, command, args)
            end
        end

        sendClientCommand = function(current, module, command, args)
            assert(current == player, "projection request omitted local player")
            for _, callback in ipairs(serverHandlers) do
                callback(module, command, current, args)
            end
        end

        local authority = Actors.NewRegistry()
        local actor = assert(authority:Create({
            actorId = "actor:projection:transport",
            identitySeed = "projection-transport",
            world = { position = { x = 20, y = 40, z = 0 } },
        }))

        local serverPositionX = 20
        local Sync =
            require "PsychopatzCore/Actors/PsychopatzActorProjectionServer"
        assert(Sync.RegisterProvider("fixture", {
            BuildEntries = function()
                local current = authority:Get(actor.actorId)
                local projected = assert(Projection.ProjectActor(current, 0, {
                    sourceID = "fixture",
                    provider = "DTAbstract",
                    providerState = "abstract",
                }))
                projected.position.x = serverPositionX
                return { projected }
            end,
        }))

        local Client =
            require "PsychopatzCore/Actors/PsychopatzActorProjectionClient"

        -- Real client request routes through the registered server command handler.
        assert(Client.Request("fixture"))
        local first = assert(Client.Get(actor.actorId))
        assert(first.position.x == 20, "initial transport projection failed")
        assert(#serverPayloads == 1, "server did not emit projection snapshot")
        assert(tonumber(serverPayloads[1].payloadBytes)
            and serverPayloads[1].payloadBytes <= Projection.MAX_SNAPSHOT_BYTES,
            "server snapshot byte bound was not recorded")
        local measured = assert(Projection.MeasureSnapshotBytes(serverPayloads[1]))
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
        assert(measured == #Json.Encode(serverPayloads[1]),
            "zero-alloc MeasureSnapshotBytes must match Json.Encode length exactly")
        assert(measured <= Projection.MAX_SNAPSHOT_BYTES,
            "transport payload exceeded byte cap")

        -- Oversized provider output is rejected before transport.
        assert(Sync.RegisterProvider("oversize", {
            BuildEntries = function()
                return {{
                    actorID = "actor:oversize",
                    position = { x = 0, y = 0, z = 0 },
                    junk = string.rep("x", Projection.MAX_SNAPSHOT_BYTES + 1024),
                }}
            end,
        }))
        local oversized, oversizedReason =
            Sync.BuildSnapshot("oversize", player, true)
        assert(oversized == nil
            and oversizedReason == "projection_payload_too_large",
            "server did not reject oversized projection snapshot")

        -- Client independently enforces the same cap.
        local clientOversized, clientOversizedReason = Client.ApplySnapshot({
            schema = Projection.SCHEMA,
            schemaVersion = Projection.SCHEMA_VERSION,
            sourceID = "oversize-client",
            snapshotRevision = 1,
            entries = {},
            junk = string.rep("x", Projection.MAX_SNAPSHOT_BYTES + 1024),
        })
        assert(clientOversized == false
            and clientOversizedReason == "projection_payload_too_large",
            "client did not reject oversized projection snapshot")

        -- Authority changes remain invisible until server publishes another revision.
        serverPositionX = 75
        assert(Client.Get(actor.actorId).position.x == 20,
            "client observed authority change without transport")
        assert(Sync.Send(player, "fixture", true))
        assert(Client.Get(actor.actorId).position.x == 75,
            "client did not receive updated transport projection")

        -- An older snapshot cannot roll the client back.
        local stale = serverPayloads[1]
        for _, callback in ipairs(clientHandlers) do
            callback("PsychopatzCore", "ActorProjectionSnapshot", stale)
        end
        assert(Client.Get(actor.actorId).position.x == 75,
            "stale transport payload rolled client backward")

        -- Reconnect/player recreation gets a fresh client store and requests a full
        -- authoritative resync through the production OnCreatePlayer hook.
        Client.Store = Projection.NewStore()
        assert(#createPlayerHandlers == 1,
            "client reconnect hook was not registered")
        createPlayerHandlers[1]()
        local reconnected = assert(Client.Get(actor.actorId),
            "reconnect did not restore actor projection")
        assert(reconnected.position.x == 75,
            "reconnect restored stale projection state")

        print("psychopatz_actor_projection_transport_smoke: PASS")
    end)

    T.test("actor_runtime_store_chunk", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local COMMON =
            T.layerRoot("common_shared")
        package.path = COMMON .. "?.lua;" .. package.path

        isClient = function() return false end
        isServer = function() return false end

        local roots = {}
        ModData = {
            getOrCreate = function(key)
                roots[key] = roots[key] or {}
                return roots[key]
            end,
            get = function(key)
                return roots[key]
            end,
        }

        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }

        local mem = T.installMemoryStorage()

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Store = Actors.RuntimeStore

        local reg = Actors.NewRegistry()
        local longNote = string.rep("Utf8-\xc3\xa9-note-", 6000) -- >70KB string payload
        for i = 1, 24 do
            local actor = assert(reg:Create({
                actorId = "actor:large:" .. tostring(i),
                identitySeed = "large-" .. tostring(i),
            }))
            if i == 1 then
                assert(reg:Commit(actor.actorId, {
                    extensions = { largePayload = longNote },
                }, actor.revision))
            end
        end

        Store.Registry = reg
        local saved, saveReason = Store.Save()
        assert(saved == true, saveReason)

        local shardCount = 0
        for path in pairs(mem.files) do
            if string.find(path, "/core/actors_", 1, true) then
                shardCount = shardCount + 1
            end
        end
        assert(shardCount >= 4, "sharded actor store must write bucketed cold/hot binary shards")

        local restored = Actors.NewRegistry()
        Store.Registry = restored
        local loaded, loadReason = Store.Load()
        assert(loaded == true, loadReason)
        assert(restored:Count() == 24, "sharded reload must restore all 24 actors")
        assert(restored:Get("actor:large:1").extensions.largePayload == longNote,
            "binary codec must round-trip >65KB UTF-8 strings transparently")

        print("psychopatz_actor_runtime_store_chunk_smoke: PASS")
    end)

    T.test("actor_runtime_store", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local COMMON = T.layerRoot("common_shared")
        package.path = COMMON .. "?.lua;" .. package.path

        isClient = function() return false end
        isServer = function() return false end

        local roots = {}
        ModData = {
            getOrCreate = function(key)
                roots[key] = roots[key] or {}
                return roots[key]
            end,
            get = function(key)
                return roots[key]
            end,
        }

        local initCallbacks = {}
        local saveCallbacks = {}
        Events = {
            OnInitGlobalModData = {
                Add = function(callback)
                    initCallbacks[#initCallbacks + 1] = callback
                end,
            },
            OnSave = {
                Add = function(callback)
                    saveCallbacks[#saveCallbacks + 1] = callback
                end,
            },
        }

        local mem = T.installMemoryStorage()

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Store = Actors.RuntimeStore
        assert(Store and Store.Registry == Actors.DefaultRegistry,
            "default actor registry was not attached to production store")
        assert(#initCallbacks >= 1 and #saveCallbacks >= 1,
            "production persistence hooks were not installed")

        -- Simulate GlobalModData initialization before actor creation. Other Core
        -- capabilities may also register initialization callbacks.
        for _, callback in ipairs(initCallbacks) do callback() end

        local actor, reason = Actors.DefaultRegistry:Create({
            actorId = "actor:runtime-store:test",
            identitySeed = "runtime-store",
            world = { position = { x = 100, y = 200, z = 0 } },
        })
        assert(actor, reason)

        local acquired = assert(Actors.Provider.Acquire(actor, {
            provider = "DTAbstract",
            owner = "abstract:lifecycle",
            authority = "server",
            now = 1,
        }))
        assert(Actors.DefaultRegistry:Commit(
            actor.actorId, { providerLease = acquired.providerLease }, actor.revision))

        local current = Actors.DefaultRegistry:Get(actor.actorId)
        local journey = assert(Actors.World.StartJourney(current.world, actor.actorId, {
            journeyID = "journey:runtime-store:test",
            origin = { x = 100, y = 200, z = 0 },
            destination = { x = 300, y = 200, z = 0 },
            speed = 20,
            startAt = 1,
        }, 1))
        assert(Actors.DefaultRegistry:Commit(
            actor.actorId, { world = journey }, current.revision))

        -- Real production OnSave callback writes the canonical registry to ModStorage.
        for _, callback in ipairs(saveCallbacks) do callback() end
        local shardFound = false
        for path in pairs(mem.files) do
            if string.find(path, "/core/actors_tombstones", 1, true) then
                shardFound = true
                break
            end
        end
        assert(shardFound, "OnSave did not persist actor registry shards")

        -- A fresh registry attaches through the production runtime store and loads the
        -- existing GlobalModData payload automatically.
        local fresh = Actors.NewRegistry()
        Store.Registry = nil
        Store.Loaded = false
        local attached, attachReason = Store.Attach(fresh)
        assert(attached, attachReason)

        local restored = assert(fresh:Get("actor:runtime-store:test"),
            "fresh registry did not restore actor")
        assert(restored.providerLease.provider == "DTAbstract"
            and restored.providerLease.state == "abstract",
            "provider lease did not survive production reload")
        assert(restored.world.journey
            and restored.world.journey.journeyID == "journey:runtime-store:test",
            "journey did not survive production reload")
        assert(Actors.World.ProjectPosition(restored.world, 6).x == 200,
            "restored journey projection is incorrect")

        -- Bug 3c regression: saving after mutating 1 actor's hot field skips all unchanged cold/hot buckets
        local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
        for i = 1, 20 do
            assert(fresh:Create({
                actorId = "actor:dirty-skip:" .. tostring(i),
                identitySeed = "seed-" .. tostring(i),
                world = { position = { x = i * 10, y = 20, z = 0 } },
            }))
        end
        assert(Store.Save())
        local beforeCommits = StoreManager.getDiagnostics().perStore[Store.STORE_ID].commits
        local target = assert(fresh:Get("actor:dirty-skip:7"))
        assert(fresh:Commit(target.actorId, { world = { position = { x = 999, y = 20, z = 0 } } }, target.revision))
        assert(Store.Save())
        local afterCommits = StoreManager.getDiagnostics().perStore[Store.STORE_ID].commits
        assert(afterCommits - beforeCommits == 1,
            "expected exactly 1 hot bucket commit on single hot mutation, got " .. tostring(afterCommits - beforeCommits))

        print("psychopatz_actor_runtime_store_smoke: PASS")
    end)

    T.test("core_distance_utility_and_cache", function()
        T.addPackagePaths()
        local D = require "PsychopatzCore/Spatial/PC_Distance"
        D.ClearCache()
        T.equal(D.DistanceSq(0, 0, 3, 4), 25, "DistanceSq computes squared distance")
        T.equal(D.Distance(0, 0, 3, 4), 5, "Distance computes Euclidean distance")
        T.truthy(D.WithinRadius(0, 0, 3, 4, 5), "WithinRadius inclusive boundary")
        T.falsy(D.WithinRadius(0, 0, 3, 4, 4.9), "WithinRadius rejects outside")

        T.equal(D.Format(0), "0m", "Format handles zero")
        T.equal(D.Format(38.7), "39m", "Format rounds meters")
        T.equal(D.Format(999.4), "999m", "Format keeps meters below 1000")
        T.equal(D.Format(1400), "1.4km", "Format uses 1 decimal km below 10km")
        T.equal(D.Format(12400), "12km", "Format rounds whole km at 10km+")

        T.equal(D.DirectionShort(0, 0, 10, 0), "E", "DirectionShort east")
        T.equal(D.DirectionShort(0, 0, 0, 10), "S", "DirectionShort south")
        T.equal(D.DirectionShort(0, 0, -10, -10), "NW", "DirectionShort northwest")
        T.equal(D.DirectionShort(0, 0, 0.2, 0.2), nil, "DirectionShort nil when same tile")

        local first, hit1 = D.GetCached("k1", 10, 10, 45, 10, { includeDirection = true })
        T.falsy(hit1, "first lookup is cache miss")
        T.equal(first.formatted, "35m E", "cached formatted includes short direction")
        local second, hit2 = D.GetCached("k1", 10.1, 10.1, 45.1, 10.0, { includeDirection = true })
        T.truthy(hit2, "sub-epsilon move hits cache")
        T.equal(second, first, "cache hit reuses entry table without allocation")
        local third, hit3 = D.GetCached("k1", 12, 10, 45, 10, { includeDirection = true })
        T.falsy(hit3, "move >= epsilon misses cache")
        T.equal(third.formatted, "33m E", "cache miss updates formatted value")
        D.ClearCache("k1")
        local _, hit4 = D.GetCached("k1", 12, 10, 45, 10, { includeDirection = true })
        T.falsy(hit4, "cleared key misses cache")
    end)
end)

return T.finish("actors.actor_services_providers_core")
