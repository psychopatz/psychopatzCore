-- Consolidated PsychopatzCore domain test suite: world_survivors/world_knowledge_travel_extended (14 cases)
-- @allow-fault-injection: internal Core unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("world_survivors.world_knowledge_travel_extended", function()
    T.test("survivor_world_map_hover_card", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("runtime_client")
        package.path = ROOT .. "?.lua;" .. package.path

        local Panel = {}
        Panel.__index = Panel
        function Panel:createChildren() end
        function Panel:addChild(child)
            self.children = self.children or {}
            self.children[#self.children + 1] = child
        end

        function Panel:derive()
            local child = {}
            setmetatable(child, { __index = self })
            child.__index = child
            return child
        end

        function Panel:new(x, y, width, height)
            local object = {
                x = x, y = y, width = width, height = height,
            }
            setmetatable(object, self)
            return object
        end

        package.preload["ISUI/ISPanel"] = function()
            ISPanel = Panel
            return Panel
        end

        local Portrait = {
            new = function(_, x, y, width, height)
                return {
                    x = x, y = y, width = width, height = height,
                    initialise = function() end,
                    instantiate = function() end,
                    setTarget = function() return true end,
                }
            end,
        }

        PsychopatzCore = { UI = { PortraitPanel = Portrait } }
        package.preload[
            "PsychopatzCore/UI/Components/PsychopatzPortraitPanel"
        ] = function()
            return Portrait
        end

        local Card = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldMapHoverCard"
        local card = Card:new(0, 0, 128, { nameHeight = 24 })
        card:createChildren()
        card:setContext(
            { actorID = "actor:hover:one", presenceState = "abstract" },
            {
                hoverMetadata = {
                    name = "Trader Ada",
                    factionName = "Northstar Caravan",
                    role = "trader",
                    presence = "abstract",
                    factionBadge = { glyph = "N" },
                    actorIcon = { glyph = "T" },
                },
            }
        )
        assert(card.contextName == "Trader Ada", "hover card lost actor name")
        assert(card.contextPresence == "ABSTRACT",
            "hover card did not normalize abstract presence")
        assert(card.contextBanner and card.contextBanner.glyph == "N",
            "hover card lost faction badge glyph")
        assert(card.contextRole == "trader",
            "hover card lost actor role")
        assert(card:setTarget(nil, { actorID = "actor:hover:one" }) == true,
            "hover card did not delegate the canonical portrait target")

        card:setContext(
            { actorID = "actor:hover:two", presenceState = "live" },
            { hoverMetadata = { name = "Live Ada" } }
        )
        assert(card.contextPresence == "LIVE",
            "hover card ignored canonical presenceState for live actor")

        print("psychopatz_survivor_world_map_hover_card_smoke: PASS")
    end)

    T.test("survivor_world_map_hover_knowledge", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        package.path = CLIENT .. "?.lua;" .. package.path

        local requestCount = 0
        local targetCount = 0
        local visibleCount = 0
        local hiddenCount = 0

        local debugEnabled = false
        local Client = {
            IsDebugPresentationEnabled = function() return debugEnabled end,
            GetActorKnowledge = function(actorID)
                if tostring(actorID) == "actor:hover:unknown" then
                    return {
                        actorID = actorID,
                        state = "unknown",
                        nameKnown = false,
                    }
                end
                return {
                    actorID = actorID,
                    state = "known",
                    nameKnown = true,
                }
            end,
            RequestActorKnowledge = function(actorID)
                requestCount = requestCount + 1
                assert(actorID == "actor:hover:unknown",
                    "knowledge request used the wrong actor")
                return true, "queued"
            end,
            GetPortraitSpec = function(entry)
                return { actorID = entry.actorID, faceOnly = true }
            end,
        }

        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        ] = function()
            return Client
        end

        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldMapHoverCard"
        ] = function()
            return {
                new = function()
                    return {
                        height = 152,
                        initialise = function() end,
                        instantiate = function() end,
                        setContext = function() end,
                        setTarget = function()
                            targetCount = targetCount + 1
                            return true
                        end,
                        setCardPosition = function() end,
                        setVisible = function(panel, value)
                            panel.visible = value == true
                            if value == true then
                                visibleCount = visibleCount + 1
                            else
                                hiddenCount = hiddenCount + 1
                            end
                        end,
                    }
                end,
            }
        end

        PsychopatzCore = {}

        local Hover = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldMapHover"

        local map = {
            width = 800,
            addChild = function(self, panel)
                self.child = panel
            end,
        }

        local unknown = {
            actorID = "actor:hover:unknown",
            label = "Unknown survivor",
        }
        assert(Hover.Update(map, unknown, 100, 100, {}) == false,
            "unknown actor map hover exposed a portrait card")
        assert(requestCount == 1,
            "unknown actor map hover did not request bounded knowledge")
        assert(targetCount == 0 and visibleCount == 0,
            "unknown actor map hover instantiated or displayed actor details")

        local known = {
            actorID = "actor:hover:known",
            label = "Known survivor",
        }
        assert(Hover.Update(
            map,
            known,
            100,
            100,
            {},
            "PsychopatzCore:SurvivorWorldActors"
        ) == true,
            "known actor map hover did not display the shared portrait card")
        assert(targetCount == 1 and visibleCount == 1,
            "known actor map hover did not bind the shared portrait card")
        assert(
            map._psychopatzSurvivorWorldHoverOwner
                == "PsychopatzCore:SurvivorWorldActors",
            "known actor map hover did not claim its shared hover owner"
        )
        assert(
            Hover.Hide(map, true, "ProjectHoomans:pnc_travel") == false,
            "a different map overlay was allowed to hide the Core hover card"
        )
        assert(map.child.visible ~= false,
            "a different map overlay hid the Core hover card")
        assert(Hover.Hide(map, true, "PsychopatzCore:SurvivorWorldActors"),
            "the owning map overlay could not hide its shared hover card")
        assert(map.child.visible == false,
            "the owning map overlay did not hide its shared hover card")
        assert(hiddenCount > 0, "shared hover card visibility was never cleared")

        debugEnabled = true
        Hover.DELAY_MS = 0
        assert(not Hover.Update(map, unknown, 100, 100, {}, "shared"),
            "debug exposed an unknown non-colonist portrait")
        known.nameKnown = false
        known.identityKnown = false
        assert(Hover.Update(map, known, 100, 100, {}, "shared"),
            "stale projection flags hid a learned non-colonist")
        local binds = targetCount
        local refreshed = { actorID = known.actorID, label = "Updated" }
        assert(Hover.Update(map, refreshed, 100, 100, {}, "shared"))
        assert(targetCount == binds + 1, "new projection retained stale hovered portrait")
        debugEnabled = false
        assert(Hover.Update(map, known, 100, 100, {}, "shared"), "known hover required debug")
        Client.GetActorKnowledge = function() return nil end
        assert(not Hover.Update(map, unknown, 100, 100, {}, "shared"),
            "missing knowledge exposed an unknown actor")
        print("psychopatz_survivor_world_map_hover_knowledge_smoke: PASS")
    end)

    T.test("survivor_world_presence", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local World = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Settings = require "PsychopatzCore/Debug/PsychopatzDebugSettings"
        local Presence = World.Presence

        PsychopatzCore.Debug = {
            CanUse = function() return true end,
        }

        local registry = Actors.NewRegistry()
        Actors.DefaultRegistry = registry
        local actor = assert(registry:Create({
            actorId = "npc:presence:smoke",
            identitySeed = "presence-smoke",
            world = { position = { x = 10, y = 20, z = 0 } },
        }))

        local adoptionActor = assert(registry:Create({
            actorId = "npc:presence:adoption-smoke",
            identitySeed = "presence-adoption-smoke",
            world = { position = { x = 11, y = 21, z = 0 } },
        }))
        local adopted = assert(Presence.EnsureAbstract(adoptionActor.actorId, {
            provider = "ProjectHoomans",
            owner = "ProjectHoomans:abstract",
            now = 1,
        }))
        assert(adopted.providerLease.provider == "ProjectHoomans")
        assert(adopted.providerLease.state == "abstract")
        local switched = assert(Presence.EnsureAbstract(adoptionActor.actorId, {
            provider = "DTAbstract",
            owner = "dtcommon:trader_world",
            now = 2,
        }))
        assert(switched.providerLease.provider == "DTAbstract")
        assert(switched.providerLease.state == "abstract")

        local providerID = "ProjectHoomans"
        assert(Presence.RegisterProvider(providerID, {
            priority = 1000,
            canForceLive = function() return true end,
            forceLive = function(current, core, spec)
                local acquired, acquireReason = registry:AcquireProvider(current.actorId, {
                    provider = providerID,
                    owner = spec.owner,
                    authority = "server",
                    now = spec.now,
                })
                assert(acquired, acquireReason)
                local live = assert(registry:MaterializeProvider(
                    acquired.actorId,
                    {
                        provider = providerID,
                        owner = spec.owner,
                        bodyID = "body:presence:smoke",
                        authority = "server",
                        now = spec.now,
                    }
                ))
                return { actor = live, bodyID = "body:presence:smoke" }
            end,
            release = function(current, core, spec)
                local released = assert(registry:DematerializeProvider(
                    current.actorId,
                    {
                        provider = providerID,
                        owner = spec.owner,
                        bodyID = current.providerLease.bodyID,
                        authority = "server",
                        now = spec.now,
                    }
                ))
                return { actor = released }
            end,
        }))

        local id = Presence.SETTING_ID
        assert(Settings.Set(id, true, false))
        assert(Settings.ApplyConfigured())
        local live = assert(Presence.DebugForceLive({}, actor.actorId))
        assert(live.providerLease.provider == providerID)
        assert(live.providerLease.state == "materialized")
        assert(Presence.Session[actor.actorId])

        local bodyBlocked, bodyBlockedReason = Presence.EnsureAbstract(
            actor.actorId,
            {
                provider = "ProjectHoomans",
                owner = "ProjectHoomans:abstract",
                now = 3,
            }
        )
        assert(bodyBlocked == nil and bodyBlockedReason == "body_lease_active")

        local abstract = assert(Presence.DebugRelease({}, actor.actorId))
        assert(abstract.providerLease.provider == "PsychopatzCore")
        assert(abstract.providerLease.state == "released")
        assert(Presence.Session[actor.actorId] == nil)

        assert(Settings.Set(id, false, false))
        assert(Settings.ApplyConfigured())
        local blocked, reason = Presence.DebugForceLive({}, actor.actorId)
        assert(blocked == nil and reason == "debug_not_authorized")

        print("psychopatz_survivor_world_presence_smoke: PASS")
    end)

    T.test("survivor_world_presentation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local COMMON = T.layerRoot("common_shared")
        package.path = COMMON .. "?.lua;" .. package.path

        local World = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

        local plan = assert(World.Bootstrap.BuildPlan({
            seedString = "presentation-fixture",
            anchor = { x = 1000, y = 2000, z = 0 },
            communityCount = 3,
            groupCount = 3,
            traderGroupCount = 2,
        }))
        local registry = assert(World.NewRegistry({
            worldSeed = plan.worldSeed,
        }))
        local actors = Actors.NewRegistry()
        assert(World.Bootstrap.Commit(registry, plan, actors))

        local groupID = plan.groups[1].groupID
        local group = assert(registry:GetGroup(groupID))
        local origin = group.location
        local updated = assert(registry:StartGroupJourney(
            groupID,
            {
                origin = origin,
                destination = {
                    x = origin.x + 100,
                    y = origin.y + 100,
                    z = origin.z,
                },
                route = {
                    { x = origin.x, y = origin.y, z = origin.z },
                    { x = origin.x, y = origin.y + 100, z = origin.z },
                    { x = origin.x + 100, y = origin.y + 100, z = origin.z },
                },
                speed = 20,
                startAt = 10,
            },
            10
        ))
        assert(updated.journey, "group journey missing")

        local entries = World.Presentation.BuildActorEntries(
            registry,
            actors,
            12.5
        )
        assert(#entries == actors:Count(),
            "every canonical SurvivorWorld actor must project")

        local byID = {}
        for _, entry in ipairs(entries) do
            byID[entry.actorID] = entry
        end

        for _, actorID in ipairs(group.memberActorIDs) do
            local entry = assert(byID[actorID],
                "group member projection missing " .. actorID)
            assert(entry.groupID == groupID, "group context")
            assert(entry.factionID == group.factionID, "faction context")
            assert(entry.communityID == group.homeCommunityID,
                "community context")
            assert(entry.role ~= nil, "role context")
            assert(entry.positionSource == "group",
                "abstract group member must use shared group projection")
            assert(entry.journey
                and entry.journey.groupID == groupID,
                "group journey missing from actor projection")
            assert(entry.journey.route
                and #entry.journey.route.points == 3,
                "route points missing from actor projection")
            assert(entry.portrait
                and entry.portrait.actorID == actorID,
                "portrait contract missing")
            assert(entry.portrait.appearance,
                "portrait appearance contract missing")
            assert(entry.portrait.equipment
                and type(entry.portrait.equipment.worn) == "table",
                "portrait must project canonical Core worn clothing")
            local wornCount = 0
            for _ in pairs(entry.portrait.equipment.worn) do
                wornCount = wornCount + 1
            end
            assert(wornCount >= 3 and entry.portrait.equipment.worn.Shoes ~= nil,
                "portrait must project full canonical archetype worn clothing")
        end

        local first = byID[group.memberActorIDs[1]]
        assert(first.providerState == "abstract"
            or first.providerState == "materialized",
            "canonical map actors must have a Core presence state")

        local released = assert(actors:Create({
            actorId = "npc:presentation:released",
            identitySeed = "presentation-released",
            world = { position = { x = origin.x, y = origin.y, z = 0 } },
        }))
        assert(actors:AttachExtension(
            released.actorId,
            "PsychopatzCore.SurvivorWorld",
            { factionID = group.factionID }
        ))
        local afterReleased = World.Presentation.BuildActorEntries(
            registry,
            actors,
            12.5
        )
        local releasedEntry
        for _, entry in ipairs(afterReleased) do
            if entry.actorID == released.actorId then
                releasedEntry = entry
                break
            end
        end
        assert(releasedEntry == nil,
            "released Core actors must not become map ghosts")
        assert(math.abs(first.position.x - origin.x) < 0.001,
            "route first leg X")
        assert(math.abs(first.position.y - (origin.y + 50)) < 0.001,
            "route first leg Y")

        local spread = World.Presentation.SpreadOverlaps(entries, {
            radius = 4,
        })
        local spreadByID = {}
        for _, entry in ipairs(spread) do
            spreadByID[entry.actorID] = entry
        end
        for _, actorID in ipairs(group.memberActorIDs) do
            local entry = assert(spreadByID[actorID])
            assert(entry.canonicalPosition,
                "canonical position must survive overlap spreading")
            assert(entry.overlapCount >= #group.memberActorIDs,
                "group co-location should be detected")
        end
        local spreadAgain = World.Presentation.SpreadOverlaps(entries, {
            radius = 4,
        })
        for index = 1, #spread do
            assert(spread[index].actorID == spreadAgain[index].actorID,
                "spread ordering must be deterministic")
            assert(math.abs(
                spread[index].position.x
                    - spreadAgain[index].position.x
            ) < 0.0001, "spread X deterministic")
            assert(math.abs(
                spread[index].position.y
                    - spreadAgain[index].position.y
            ) < 0.0001, "spread Y deterministic")
        end

        local route = World.Presentation.JourneyPoints(first)
        assert(#route == 3, "presentation route helper")

        local state = World.Presentation.NewSelection()
        state = World.Presentation.SelectActor(
            state,
            group.memberActorIDs[1]
        )
        state = World.Presentation.HighlightActor(
            state,
            group.memberActorIDs[2]
        )
        state = World.Presentation.TrackActor(
            state,
            group.memberActorIDs[1]
        )
        assert(state.selectedActorID == group.memberActorIDs[1],
            "selection state")
        assert(state.highlightedActorID == group.memberActorIDs[2],
            "highlight state")
        assert(World.Presentation.ResolveTracked(entries, state).actorID
            == group.memberActorIDs[1], "tracking resolution")

        print("psychopatz_survivor_world_presentation_smoke: PASS")
    end)

    T.test("survivor_world_registry", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal")
                    .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
        local World = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"

        local registry = assert(World.NewRegistry({ worldSeed = 424242 }))
        equal(registry:WorldSeed(), 424242, "world seed")

        local faction = assert(registry:UpsertFaction({
            id = "faction_alpha",
            name = "Alpha Cooperative",
            archetypeID = "community",
            leaderActorID = "actor_alex",
            memberActorIDs = {
                "actor_alex", "actor_ben", "actor_alex",
            },
        }))
        equal(#faction.memberActorIDs, 2, "faction member dedupe")
        truthy(faction.seed > 0, "deterministic faction seed")

        local sameSeedRegistry = assert(World.NewRegistry({ worldSeed = 424242 }))
        local sameFaction = assert(sameSeedRegistry:UpsertFaction({
            id = "faction_alpha",
            name = "Alpha Cooperative",
            archetypeID = "community",
        }))
        equal(sameFaction.seed, faction.seed, "same world deterministic seed")

        local statusRegistry = assert(World.NewRegistry({ worldSeed = 424242 }))
        local inactiveFaction = assert(statusRegistry:UpsertFaction({
            id = "faction_inactive",
            name = "Inactive Faction",
            archetypeID = "community",
            status = "inactive",
        }))
        equal(inactiveFaction.status, "inactive",
            "inactive faction status must survive Core normalization")

        local community = assert(registry:UpsertCommunity({
            id = "community_alpha",
            factionID = "faction_alpha",
            name = "Cedar Haven",
            mode = "settled",
            status = "active",
            home = { x = 1200, y = 2400, z = 0, radius = 42 },
            leaderActorID = "actor_alex",
            memberActorIDs = { "actor_alex", "actor_ben" },
        }))
        equal(community.home.radius, 42, "community home radius")
        equal(community.population, 2, "community population default")

        local group = assert(registry:UpsertGroup({
            id = "agroup_alpha",
            factionID = "faction_alpha",
            homeCommunityID = "community_alpha",
            groupType = "CARAVAN",
            memberActorIDs = { "actor_alex", "actor_ben" },
            leaderActorID = "actor_alex",
            mission = "TRADE",
            state = "TRAVELING",
            location = {
                id = "aloc_origin", type = "SETTLEMENT",
                x = 1200, y = 2400, z = 0,
            },
            targetLocation = {
                id = "aloc_target", type = "SETTLEMENT",
                x = 3600, y = 4100, z = 0,
            },
        }))
        equal(group.targetLocation.id, "aloc_target", "group target")
        equal(#group.memberActorIDs, 2, "group member count")

        local tooManyMembers = {}
        for index = 1, World.Types.MAX_GROUP_MEMBERS + 1 do
            tooManyMembers[index] = "actor_overflow_" .. tostring(index)
        end
        local oversizedGroup, oversizedReason = registry:UpsertGroup({
            id = "agroup_oversized",
            factionID = "faction_alpha",
            groupType = "CARAVAN",
            memberActorIDs = tooManyMembers,
            location = { x = 1, y = 1, z = 0 },
        })
        equal(oversizedGroup, nil, "oversized group rejected")
        equal(oversizedReason, "survivor_world_group_member_capacity",
            "oversized group reason")

        local missingCommunity, missingReason = registry:UpsertCommunity({
            id = "community_orphan",
            factionID = "faction_missing",
            name = "Orphan",
            home = { x = 1, y = 2, z = 0 },
        })
        equal(missingCommunity, nil, "missing-faction community rejected")
        equal(missingReason, "survivor_world_community_faction_missing",
            "missing-faction community reason")

        local population = registry:SetPopulation({
            worldSeed = 999999,
            worldSeedString = "fixture-world",
            nextGenerationSerial = 8,
            bootstrapCompleted = true,
            starterSettlementId = "community_alpha",
            sectors = {
                psector_0_0 = {
                    discovered = true,
                    hadGroups = true,
                    hadSettlements = true,
                    groupGenerationCooldownUntil = 12,
                    settlementGenerationCooldownUntil = 24,
                    lastReconciledAt = 6,
                },
            },
        })
        equal(population.worldSeed, 424242, "registry world seed authority")
        truthy(population.sectors.psector_0_0.hadCommunities,
            "settlement sector maps to community")

        registry:SetDiscovery({
            revision = 3,
            players = {
                player_fixture = {
                    revision = 2,
                    entities = {
                        community = {
                            community_alpha = {
                                phase = 3,
                                source = "visit",
                                x = 1200, y = 2400, z = 0,
                            },
                        },
                        group = {
                            agroup_alpha = {
                                phase = 2,
                                source = "radio",
                                x = 1800, y = 2800, z = 0,
                            },
                        },
                        signal = {
                            signal_event_1 = {
                                phase = 1,
                                source = "radio",
                                x = 2000, y = 3000, z = 0,
                            },
                        },
                    },
                },
            },
        })
        local discovery = registry:GetDiscovery()
        equal(discovery.players.player_fixture.entities.signal
            .signal_event_1.kind, "signal", "signal discovery kind")

        local counts = registry:Counts()
        equal(counts.factions, 1, "faction count")
        equal(counts.communities, 1, "community count")
        equal(counts.groups, 1, "group count")
        equal(counts.sectors, 1, "sector count")
        equal(counts.discoveryPlayers, 1, "discovery player count")

        -- O(1) actor-to-group reverse index
        equal(registry:GetGroupIDForActor("actor_alex"), "agroup_alpha",
            "actor_alex group ID lookup")
        equal(registry:GetGroupIDForActor("actor_ben"), "agroup_alpha",
            "actor_ben group ID lookup")
        equal(registry:GetGroupIDForActor("actor_missing"), nil,
            "missing actor group ID lookup")
        local alexGroup = assert(registry:GetGroupForActor("actor_alex"))
        equal(alexGroup.id, "agroup_alpha", "GetGroupForActor returns group")

        -- Active group journey round-trip + compact persistence verification
        assert(registry:StartGroupJourney("agroup_alpha", {
            origin = { x = 1200, y = 2400, z = 0 },
            destination = { x = 3600, y = 4100, z = 0 },
            route = {
                { x = 1200, y = 2400, z = 0 },
                { x = 2400, y = 3200, z = 0, waitHours = 1.5, tag = "rest" },
                { x = 3600, y = 4100, z = 0 },
            },
            speed = 12,
            startAt = 10,
        }, 10))
        assert(registry:AdvanceGroupJourney("agroup_alpha", 15))

        local expandedBytes = #Json.Encode(registry:Snapshot())
        local saved = assert(registry:Save())
        truthy(#saved > 100, "serialized survivor world")
        truthy(#saved < expandedBytes,
            "compact persistence must be smaller than expanded snapshot ("
                .. tostring(#saved) .. " vs " .. tostring(expandedBytes) .. ")")
        local reloaded = assert(World.NewRegistry({ worldSeed = 1 }))
        truthy(reloaded:Load(saved), "survivor world reload")
        equal(Json.Encode(reloaded:Snapshot()),
            Json.Encode(World.Types.NormalizeSnapshot(registry:Snapshot())),
            "save/load parity")
        equal(reloaded:Save(), saved, "compact save idempotence")
        equal(reloaded:GetGroupIDForActor("actor_ben"), "agroup_alpha",
            "reloaded actor-group index")

        -- Removing a group updates O(1) counts and actor-group index
        assert(registry:RemoveGroup("agroup_alpha"))
        equal(registry:Counts().groups, 0, "group count after removal")
        equal(registry:GetGroupIDForActor("actor_alex"), nil,
            "actor-group index cleared after group removal")

        truthy(registry:Validate(), "registry validation")
        equal(package.loaded["PNC/Core/Director/PNC_AbstractWorldTypes"], nil,
            "Core world does not import Hoomans abstract world")
        equal(package.loaded["DTCommon/DTCommon_TraderWorld"], nil,
            "Core world does not import DynamicTrading")

        print("psychopatz_survivor_world_registry_smoke: PASS compact="
            .. tostring(#saved) .. " expanded=" .. tostring(expandedBytes))
    end)

    T.test("survivor_world_schema", function()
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

        PNC = nil

        local World = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local Types = World.Types

        equal(World.Import, nil, "retired SurvivorWorld.Import must be absent")

        local seedA = Types.StableSeed(77, "faction", "faction_fixture")
        local seedB = Types.StableSeed(77, "faction", "faction_fixture")
        local seedC = Types.StableSeed(78, "faction", "faction_fixture")
        equal(seedA, seedB, "deterministic seed parity")
        truthy(seedA ~= seedC, "world seed changes derived entity seed")

        local registry = assert(World.NewRegistry({ worldSeed = 12345 }))

        local faction = assert(registry:UpsertFaction({
            id = "faction_fixture",
            name = "Fixture Survivors",
            archetypeID = "survivor",
            status = "active",
            leaderActorID = "npc_leader",
            memberActorIDs = { "npc_leader", "npc_guard", "npc_trader" },
            tags = { trader = true, region = "south" },
            relations = {
                faction_rival = {
                    targetFactionID = "faction_rival",
                    standing = -45,
                    trust = -20,
                    fear = 15,
                    grievance = 32,
                    state = "hostile",
                    atWar = false,
                    allied = false,
                },
            },
        }))
        truthy(faction, "canonical faction created")
        equal(faction.leaderActorID, "npc_leader", "faction leader")
        equal(#faction.memberActorIDs, 3, "faction members")
        equal(faction.relations.faction_rival.standing, -45, "relation standing retained")
        equal(faction.relations.faction_rival.trust, -20, "relation trust retained")

        assert(registry:UpsertFaction({
            id = "faction_rival",
            name = "Fixture Rivals",
            archetypeID = "looter",
        }))

        local community = assert(registry:UpsertCommunity({
            id = "community_fixture",
            factionID = "faction_fixture",
            name = "Fixture Haven",
            mode = "settled",
            status = "active",
            home = { x = 100, y = 200, z = 0, radius = 22 },
            siteID = "community_site_fixture",
            leaderActorID = "npc_leader",
            memberActorIDs = { "npc_leader", "npc_guard", "npc_trader" },
            security = 42,
            morale = 0.7,
            resources = {
                food = 30,
                water = 40,
                ammo = 12,
                medical = 8,
                materials = 20,
                weapons = 4,
            },
        }))
        truthy(community, "canonical community created")
        equal(community.home.x, 100, "community X")
        equal(community.population, 3, "community member population summary")
        equal(community.security, 42, "generic community security retained")
        equal(community.resources.food, 30, "generic community resources retained")
        equal(community.resources.ammo, 12, "generic ammo retained")
        equal(community.resources.medical, 8, "generic medical retained")

        local location = assert(registry:UpsertLocation({
            id = "aloc_fixture",
            kind = "SETTLEMENT",
            x = 100,
            y = 200,
            z = 0,
            tags = { settlement = true },
            resources = {
                food = 10,
                water = 10,
                ammo = 3,
                medical = 2,
                materials = 5,
                weapons = 1,
            },
            scavengedLevel = 4,
            danger = 8,
        }))
        truthy(location, "canonical abstract location created")
        equal(location.resources.food, 10, "location resource potential retained")
        equal(location.danger, 8, "location danger retained")

        local group = assert(registry:UpsertGroup({
            id = "agroup_fixture",
            factionID = "faction_fixture",
            homeCommunityID = "community_fixture",
            groupType = "TRADER",
            memberActorIDs = { "npc_trader", "npc_guard" },
            leaderActorID = "npc_trader",
            mission = "TRADE",
            state = "TRAVELING",
            location = {
                id = "aloc_fixture",
                kind = "SETTLEMENT",
                x = 100,
                y = 200,
                z = 0,
            },
            targetLocation = {
                id = "aloc_target",
                kind = "SETTLEMENT",
                x = 500,
                y = 700,
                z = 0,
            },
            resources = {
                food = 2,
                water = 3,
                ammo = 4,
                medical = 1,
                materials = 0,
                weapons = 2,
            },
            morale = 0.8,
            generation = {
                source = "WORLD_POPULATION_DIRECTOR",
                generationID = "generation_fixture",
                sectorID = "psector_fixture",
                createdAt = 9,
                seed = 12345,
            },
        }))
        truthy(group, "canonical group created")
        equal(#group.memberActorIDs, 2, "group members")
        equal(group.resources.ammo, 4, "generic group resources retained")
        equal(group.morale, 0.8, "generic group morale retained")
        equal(group.generation.generationID, "generation_fixture",
            "generation provenance retained")

        assert(registry:SetDiscovery({
            revision = 3,
            players = {
                ["player:fixture"] = {
                    revision = 2,
                    entities = {
                        community = {
                            community_fixture = {
                                entityID = "community_fixture",
                                kind = "community",
                                phase = 3,
                                source = "radio",
                                discoveredAt = 20,
                                updatedAt = 30,
                                x = 100,
                                y = 200,
                                z = 0,
                                arrivalState = "contacted",
                                presenceStatus = "present",
                                factionKnown = true,
                                factionID = "faction_fixture",
                                factionName = "Fixture Survivors",
                            },
                        },
                        group = {
                            agroup_fixture = {
                                entityID = "agroup_fixture",
                                kind = "group",
                                phase = 2,
                                source = "visual",
                                discoveredAt = 22,
                                updatedAt = 24,
                                x = 120,
                                y = 220,
                                z = 0,
                                arrivalState = "unchecked",
                                presenceStatus = "present",
                                factionKnown = false,
                            },
                        },
                        signal = {
                            signal_fixture = {
                                entityID = "signal_fixture",
                                kind = "signal",
                                phase = 1,
                                source = "radio",
                                x = 150,
                                y = 250,
                                z = 0,
                            },
                        },
                    },
                },
            },
        }))

        local saved, saveReason = registry:Save()
        truthy(saved, saveReason)
        local fresh = assert(World.NewRegistry({ worldSeed = 1 }))
        truthy(fresh:Load(saved), "survivor world reload")
        equal(fresh:WorldSeed(), 12345, "world seed reload")
        equal(fresh:GetFaction("faction_fixture").name,
            "Fixture Survivors", "faction reload")
        equal(fresh:GetFaction("faction_fixture").leaderActorID,
            "npc_leader", "faction leader reload")
        equal(fresh:GetCommunity("community_fixture").resources.food,
            30, "community resources reload")
        equal(fresh:GetLocation("aloc_fixture").danger,
            8, "location danger reload")
        local reloadedGroup = assert(fresh:GetGroup("agroup_fixture"))
        equal(reloadedGroup.targetLocation.x, 500, "group target reload")
        equal(reloadedGroup.resources.ammo, 4, "group resources reload")
        equal(reloadedGroup.generation.generationID, "generation_fixture",
            "group generation provenance reload")

        local reloadedDiscovery = fresh:GetDiscovery().players["player:fixture"]
        truthy(reloadedDiscovery, "discovery reload")
        equal(reloadedDiscovery.entities.community.community_fixture.phase, 3,
            "community discovery reload")
        equal(reloadedDiscovery.entities.group.agroup_fixture.phase, 2,
            "group discovery reload")
        equal(reloadedDiscovery.entities.signal.signal_fixture.phase, 1,
            "signal discovery reload")

        print("psychopatz_survivor_world_schema_smoke: PASS bytes=" .. #saved)
    end)

    T.test("survivor_world_transport", function()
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

        isClient = function() return false end
        isServer = function() return true end

        local player = {
            getUsername = function() return "transport-user" end,
        }
        local currentMs = 1000
        getTimestampMs = function() return currentMs end
        getSpecificPlayer = function() return player end
        getPlayer = function() return player end
        getGameTime = function()
            return {
                getWorldAgeHours = function() return 20 end,
            }
        end

        local roots = {}
        ModData = {
            get = function(key) return roots[key] end,
            getOrCreate = function(key)
                roots[key] = roots[key] or {}
                return roots[key]
            end,
        }

        local serverHandlers = {}
        local clientHandlers = {}
        local gameStartHandlers = {}
        local createPlayerHandlers = {}
        Events = {
            OnClientCommand = {
                Add = function(fn)
                    serverHandlers[#serverHandlers + 1] = fn
                end,
            },
            OnServerCommand = {
                Add = function(fn)
                    clientHandlers[#clientHandlers + 1] = fn
                end,
            },
            OnGameStart = {
                Add = function(fn)
                    gameStartHandlers[#gameStartHandlers + 1] = fn
                end,
            },
            OnCreatePlayer = {
                Add = function(fn)
                    createPlayerHandlers[#createPlayerHandlers + 1] = fn
                end,
            },
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.COMMAND_MODULE = "PsychopatzCore"
        PsychopatzCore.Debug = {
            CanUse = function() return true end,
        }
        package.preload["PsychopatzCore/00_PsychopatzCore_Init"] =
            function() return PsychopatzCore end

        sendServerCommand = function(target, module, command, args)
            assert(target == player, "wrong discovery/projection target")
            for _, fn in ipairs(clientHandlers) do
                fn(module, command, args)
            end
        end
        local clientCommandCounts = {}
        sendClientCommand = function(current, module, command, args)
            assert(current == player, "wrong local player")
            clientCommandCounts[command] =
                (clientCommandCounts[command] or 0) + 1
            for _, fn in ipairs(serverHandlers) do
                fn(module, command, current, args)
            end
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        Actors.DefaultRegistry = Actors.NewRegistry()
        PsychopatzCore.Actors = Actors

        local World = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        World.RuntimeStore.ResetForTests()
        local registry = assert(World.ActivateRuntime({
            worldSeed = 2026,
        }))
        local plan = assert(World.Bootstrap.BuildPlan({
            seedString = "transport-fixture",
            anchor = { x = 7000, y = 8000, z = 0 },
            communityCount = 3,
            groupCount = 3,
        }))
        assert(World.Bootstrap.Commit(
            registry,
            plan,
            Actors.DefaultRegistry
        ))
        assert(World.RuntimeStore.MarkDirty("transport_fixture"))

        require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldProjectionServer"
        local DiscoveryServer = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldDiscoveryServer"
        local Client = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"

        for _, handler in ipairs(gameStartHandlers) do handler() end
        assert((clientCommandCounts["ActorProjectionRequest"] or 0) == 1,
            "startup registered duplicate actor projection requests")
        assert((clientCommandCounts["SurvivorWorldDiscoveryRequest"] or 0) == 1,
            "startup discovery request count mismatch")
        clientCommandCounts = {}

        assert(Client.RequestActors())
        local actors = Client.ListActors(true)
        assert(#actors == Actors.DefaultRegistry:Count(),
            "SurvivorWorld actor projection transport incomplete")
        assert(actors[1].groupID or actors[1].communityID,
            "world context missing from transported actor")
        if actors[1].portrait then
            local portraitSpec = Client.GetPortraitSpec(actors[1])
            assert(portraitSpec
                and portraitSpec.actorID == actors[1].actorID,
                "Core portrait did not convert to client descriptor contract")
            assert(portraitSpec.preferDescriptor == true
                and portraitSpec.faceOnly == true,
                "Core portrait descriptor policy changed")
        end

        assert(Client.RequestDiscovery())
        assert(Client.GetDiscoverySnapshot().state == "known",
            "initial discovery snapshot missing")

        local actorRequests =
            clientCommandCounts["ActorProjectionRequest"] or 0
        local discoveryRequests =
            clientCommandCounts["SurvivorWorldDiscoveryRequest"] or 0
        local due, dueReason = Client.RequestActorsIfDue(1000)
        assert(due == false and dueReason == "not_due",
            "actor refresh ignored demand throttle")
        due, dueReason = Client.RequestDiscoveryIfDue(10000)
        assert(due == false and dueReason == "not_due",
            "discovery refresh ignored demand throttle")
        assert((clientCommandCounts["ActorProjectionRequest"] or 0)
                == actorRequests,
            "throttled actor refresh sent transport")
        assert((clientCommandCounts["SurvivorWorldDiscoveryRequest"] or 0)
                == discoveryRequests,
            "throttled discovery refresh sent transport")

        currentMs = 12050
        local refresh = Client.RefreshIfDue()
        assert(refresh.actors == true,
            "due actor projection did not refresh")
        assert(refresh.discovery == true,
            "due discovery projection did not refresh")
        assert((clientCommandCounts["ActorProjectionRequest"] or 0)
                == actorRequests + 1,
            "due actor refresh transport count mismatch")
        assert((clientCommandCounts["SurvivorWorldDiscoveryRequest"] or 0)
                == discoveryRequests + 1,
            "due discovery refresh transport count mismatch")
        assert(#Client.GetDiscoverySnapshot().entities == 0,
            "new player should not know world entities")

        assert(Client.DiscoveryAction(
            "debug_discover_all",
            {
                scope = "communities",
                phase = World.Discovery.PHASE_LOCATED,
            }
        ))
        local snapshot = Client.GetDiscoverySnapshot()
        assert(#snapshot.entities == 3,
            "discover-all did not return all Core communities")
        for _, entity in ipairs(snapshot.entities) do
            assert(entity.kind == "community",
                "discover-all scope leaked non-community entity")
            assert(entity.phase == World.Discovery.PHASE_LOCATED,
                "discover-all phase mismatch")
        end

        local stored = registry:GetDiscovery()
        assert(stored.players["player:transport-user"],
            "server discovery action did not persist in Core world")
        assert(World.RuntimeStore.Dirty == true,
            "discovery action did not dirty Core RuntimeStore")

        assert(DiscoveryServer.ResolvePlayerKey(player)
            == "player:transport-user",
            "fallback player discovery key changed")

        print("psychopatz_survivor_world_transport_smoke: PASS")
    end)

    T.test("travel_contract", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local COMMON = T.layerRoot("common_shared")
        package.path = COMMON .. "?.lua;" .. package.path

        local Travel = require "PsychopatzCore/Travel/PsychopatzTravel"
        local Traversal = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldTraversal"

        local group = {
            id = "group:travel:contract",
            memberActorIDs = { "actor:travel:contract" },
            location = { id = "origin", x = 0, y = 0, z = 0 },
            state = "IDLE",
        }

        local registry = {
            groups = { [group.id] = group },
        }

        function registry:GetGroup(groupID)
            return self.groups[groupID]
        end

        function registry:StartGroupJourney(groupID, spec, now)
            local updated, reason = Traversal.Start(
                self.groups[groupID],
                spec,
                now
            )
            if not updated then return nil, reason end
            self.groups[groupID] = updated
            return updated
        end

        function registry:AdvanceGroupJourney(groupID, now)
            local updated, reason = Traversal.Advance(
                self.groups[groupID],
                now
            )
            if not updated then return nil, reason end
            self.groups[groupID] = updated
            return updated
        end

        function registry:RebaseGroupJourney(groupID, origin, now)
            local updated, reason = Traversal.Rebase(
                self.groups[groupID],
                origin,
                now
            )
            if not updated then return nil, reason end
            self.groups[groupID] = updated
            return updated
        end

        function registry:CancelGroupJourney(groupID, reason)
            local updated, failure = Traversal.Cancel(
                self.groups[groupID],
                reason
            )
            if not updated then return nil, failure end
            self.groups[groupID] = updated
            return updated
        end

        function registry:ProjectGroupPosition(groupID, now)
            return Traversal.ProjectGroupPosition(self.groups[groupID], now)
        end

        function registry:ProjectGroupMemberPosition(
            groupID,
            actorID,
            actorWorld,
            now
        )
            return Traversal.ProjectMemberPosition(
                self.groups[groupID],
                actorID,
                actorWorld,
                now
            )
        end

        local received = {}
        local owner = "travel-contract-smoke"
        local function onEvent(event)
            received[#received + 1] = event
        end
        for _, eventType in pairs(Travel.EventTypes) do
            Travel.Subscribe(eventType, onEvent, owner)
        end

        local started = assert(Travel.Registry.Start(registry, group.id, {
            ownerMod = "TestProvider",
            ownerRef = "contract",
            mode = "abstract",
            origin = { x = 0, y = 0, z = 0 },
            destination = { id = "destination", x = 100, y = 0, z = 0 },
            speed = 10,
            startAt = 1,
        }, 0))
        assert(started.journey.ownerMod == "TestProvider",
            "Core travel lost journey ownership metadata")
        assert(received[1].type == Travel.EventTypes.GROUP_STARTED,
            "Core travel did not emit group started")
        assert(received[1].contractVersion == 1,
            "Core travel event contract version missing")

        local advanced = assert(Travel.Registry.Advance(registry, group.id, 5))
        assert(advanced.journey.state == "en_route",
            "Core travel did not advance group journey")
        assert(received[2].type == Travel.EventTypes.GROUP_STATE_CHANGED,
            "Core travel did not emit state transition")

        local projected = assert(Travel.Registry.ProjectPosition(
            registry,
            group.id,
            5
        ))
        assert(math.abs(projected.x - 40) < 0.001,
            "Core travel projection changed")

        local rebased = assert(Travel.Registry.Rebase(
            registry,
            group.id,
            { x = 50, y = 10, z = 0 },
            5
        ))
        assert(rebased.journey.origin.y == 10,
            "Core travel rebase did not update origin")

        local cancelled = assert(Travel.Registry.Cancel(
            registry,
            group.id,
            "contract_test"
        ))
        assert(cancelled.journey.state == "cancelled",
            "Core travel cancel did not update state")
        assert(received[#received].type == Travel.EventTypes.GROUP_CANCELLED,
            "Core travel did not emit cancellation")

        for _, eventType in pairs(Travel.EventTypes) do
            Travel.Unsubscribe(eventType, onEvent)
        end
        print("psychopatz_travel_contract_smoke: PASS")
    end)

    T.test("vanilla_event_observer", function()
        -- uses shared kernel T
        T.addPackagePaths()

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

        PsychopatzCore = {}
        local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
        local ScopedEvents = Core.ScopedWorldEvents
        local Observer = Core.VanillaEventObserver
        local Location = Core.WorldEventLocation
        local WorldKnowledge = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

        truthy(ScopedEvents ~= nil, "Core.ScopedWorldEvents available")
        truthy(Observer ~= nil, "Core.VanillaEventObserver available")
        truthy(Location ~= nil, "Core.WorldEventLocation available")

        ScopedEvents.Reset()
        WorldKnowledge.Reset()
        Observer.Reset()
        Location.ClearProviders()
        Core.Zones._byID = {}
        Core.Zones._buckets = {}
        Core.Zones._memberships = {}

        -- 1. Location resolution fallback (quantized grid cell + local area)
        local coarseLoc = Location.Resolve(8150, 11520, 0)
        eq(coarseLoc.cellX, 27, "quantized cellX")
        eq(coarseLoc.cellY, 38, "quantized cellY")
        eq(coarseLoc.regionID, "region:cell_27_38", "coarse regionID")
        eq(coarseLoc.localAreaID, "area:81_115", "coarse localAreaID")

        -- 2. Zone resolution reuse
        assert(Core.Zones.register({
            id = "zone_muldraugh_clinic",
            ownerType = "settlement",
            ownerId = "settlement:muldraugh",
            type = "clinic",
            geometry = {
                levels = {
                    [0] = {
                        rows = {
                            [10020] = { 10600, 10640 },
                        },
                    },
                },
            },
        }))
        local zoneLoc = Location.Resolve(10620.4, 10020.9, 0)
        eq(zoneLoc.zoneID, "zone_muldraugh_clinic", "Core.Zones reused for point query")
        eq(zoneLoc.settlementID, "settlement:muldraugh", "Zone settlement owner resolved")

        -- 3. Adopter location provider takes precedence by priority
        Location.RegisterProvider("hoomans_settlements", function(x, y, _z)
            if x >= 8000 and x <= 8200 and y >= 11400 and y <= 11600 then
                return {
                    settlementID = "settlement:rosewood",
                    factionID = "faction:rosewood",
                    regionID = "region_south",
                    label = "Rosewood Haven",
                    kind = "settlement",
                }
            end
            return nil
        end, 10)

        local rosewoodLoc = Location.Resolve(8150, 11520, 0)
        eq(rosewoodLoc.settlementID, "settlement:rosewood", "provider resolved settlement")
        eq(rosewoodLoc.regionID, "region_south", "provider resolved region")
        eq(rosewoodLoc.label, "Rosewood Haven", "provider resolved label")
        local factLoc = Location.ToFactReference(rosewoodLoc)
        eq(factLoc.id, "settlement:rosewood", "fact ref id")
        eq(factLoc.region, "region_south", "fact ref region")
        eq(factLoc.name, "Rosewood Haven", "fact ref name")

        -- 4. Missing coordinates/scope fails closed
        local noLoc, noLocErr = Location.Resolve(nil, nil, nil, {})
        falsy(noLoc, "location resolve without coordinates or scope fails closed")
        eq(noLocErr, "location_coordinates_or_scope_required", "location fail reason")

        -- 5. Global scope restriction: allowed for utility, forbidden for non-utility
        local badGlobal, badGlobalErr = Observer.Observe({
            semanticType = "ambient.gunfire",
            sourceKind = "ambient_meta",
            phase = "instant",
            retention = "historical",
            provenance = "environmental",
            scope = "global",
            occurredAt = 12,
        })
        falsy(badGlobal, "non-utility automatic global event rejected")
        eq(badGlobalErr, "global_scope_forbidden_for_semantic_type", "global scope rejection reason")

        local missingScope, missingScopeErr = Observer.Observe({
            semanticType = "ambient.gunfire",
            sourceKind = "ambient_meta",
            phase = "instant",
            retention = "historical",
            provenance = "environmental",
            occurredAt = 12,
        })
        falsy(missingScope, "non-utility without location or scope fails closed")
        eq(missingScopeErr, "non_global_scope_required", "missing scope fail closed reason")

        local utilityObs = assert(Observer.Observe({
            eventID = "core:utility:electricity_cutoff",
            factID = "fact:core:utility.electricity_cutoff:global",
            semanticType = "utility.electricity_cutoff",
            sourceKind = "utility",
            vanillaSourceID = "OnElectricityChanged",
            phase = "transition",
            retention = "historical",
            provenance = "public",
            scope = "global",
            occurredAt = 24,
            observedAt = 24,
            severity = 0.8,
        }))
        eq(utilityObs.scopedEvent.scope, "global", "utility allowed as global scoped event")
        truthy(ScopedEvents.Get("core:utility:electricity_cutoff") ~= nil, "stored in ScopedWorldEvents")
        truthy(WorldKnowledge.Ledger.Get(WorldKnowledge.LedgerState, "fact:core:utility.electricity_cutoff:global") ~= nil,
            "stored in WorldKnowledge")

        -- 6. Single-location resolution + routing into existing ScopedWorldEvents & WorldKnowledge
        local gunfire = assert(Observer.Observe({
            semanticType = "ambient.gunfire",
            sourceKind = "ambient_meta",
            vanillaSourceID = "MetaShotgun1",
            phase = "instant",
            retention = "historical",
            provenance = "environmental",
            x = 8150,
            y = 11520,
            occurredAt = 30,
            observedAt = 30,
            durationHours = 6,
            factTTLHours = 24,
            cooldownHours = 0.5,
            severity = 0.7,
            effects = { travelRisk = 0.25 },
        }))
        eq(gunfire.observation.scope, "settlement", "gunfire scoped to settlement via single resolution")
        eq(gunfire.observation.scopeID, "settlement:rosewood", "gunfire resolved scopeID")
        eq(gunfire.fact.location.id, "settlement:rosewood", "fact carries resolved settlement reference")
        eq(gunfire.fact.payload.vanillaSourceID, "MetaShotgun1", "exact vanilla source preserved")

        -- Cooldown deduplication suppresses rapid duplicate in same bucket
        local dupGunfire = assert(Observer.Observe({
            semanticType = "ambient.gunfire",
            sourceKind = "ambient_meta",
            vanillaSourceID = "MetaPistol1",
            phase = "instant",
            retention = "historical",
            provenance = "environmental",
            x = 8150,
            y = 11520,
            occurredAt = 30.1,
            observedAt = 30.1,
            cooldownHours = 0.5,
        }))
        eq(dupGunfire.status, "deduped", "cooldown deduped second gunfire in same bucket")
        eq(dupGunfire.reason, "cooldown_active", "cooldown reason")

        -- 7. Ephemeral events fire transient callback ONLY and write 0 ledger/scoped rows
        local ephemeralSeen = 0
        local ephToken = Observer.OnEphemeral(function(obs)
            ephemeralSeen = ephemeralSeen + 1
            eq(obs.semanticType, "ambient.dog_bark", "ephemeral observation type")
        end, { id = "test_ephemeral" })
        truthy(ephToken ~= nil, "ephemeral listener registered")

        local beforeStats = ScopedEvents.GetStats()
        local beforeFacts = #WorldKnowledge.Ledger.Query(WorldKnowledge.LedgerState, { max = 100 })
        local bark = assert(Observer.Observe({
            semanticType = "ambient.dog_bark",
            sourceKind = "ambient_meta",
            vanillaSourceID = "MetaDogBark",
            phase = "instant",
            retention = "ephemeral",
            provenance = "environmental",
            x = 8150,
            y = 11520,
            occurredAt = 31,
        }))
        eq(bark.status, "ephemeral", "ephemeral status returned")
        eq(ephemeralSeen, 1, "ephemeral listener notified")
        eq(ScopedEvents.GetStats().activeCount, beforeStats.activeCount, "ephemeral adds 0 ScopedWorldEvents")
        eq(#WorldKnowledge.Ledger.Query(WorldKnowledge.LedgerState, { max = 100 }), beforeFacts,
            "ephemeral adds 0 WorldKnowledge facts")

        -- 8. Discovery fingerprint dedupe
        local ambulance1 = assert(Observer.Observe({
            eventID = "core:discovery:ambulance:area:10_10",
            factID = "fact:core:discovery.vehicle_story.ambulance_crash:10_10",
            semanticType = "discovery.vehicle_story.ambulance_crash",
            sourceKind = "randomized_vehicle_story",
            vanillaSourceID = "RVSAmbulanceCrash",
            phase = "discovery",
            retention = "historical",
            provenance = "witnessed",
            fingerprint = "disc:ambulance:10_10",
            x = 3100,
            y = 3100,
            occurredAt = 35,
        }))
        eq(ambulance1.status, "registered", "first ambulance crash discovery registered")

        local ambulance2 = assert(Observer.Observe({
            eventID = "core:discovery:ambulance:area:10_10",
            factID = "fact:core:discovery.vehicle_story.ambulance_crash:10_10",
            semanticType = "discovery.vehicle_story.ambulance_crash",
            sourceKind = "randomized_vehicle_story",
            vanillaSourceID = "RVSAmbulanceCrash",
            phase = "discovery",
            retention = "historical",
            provenance = "witnessed",
            fingerprint = "disc:ambulance:10_10",
            x = 3100,
            y = 3100,
            occurredAt = 36,
        }))
        eq(ambulance2.status, "deduped", "repeat ambulance discovery deduped")
        eq(ambulance2.reason, "discovery_fingerprint_exists", "discovery fingerprint reason")

        print("psychopatz_vanilla_event_observer_smoke: OK")
    end)

    T.test("vanilla_live_meta_events", function()
        -- uses shared kernel T
        T.addPackagePaths()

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

        local mockClockHours = 50
        local mockSeason = "Summer"
        local hooks = {}

        Events = {}
        for _, name in ipairs({
            "OnAmbientSound",
            "OnWorldSound",
            "OnWeatherPeriodStart",
            "OnWeatherPeriodStage",
            "OnWeatherPeriodComplete",
            "OnWeatherPeriodStop",
            "OnThunderEvent",
            "OnDeviceText",
            "OnNewFire",
        }) do
            hooks[name] = {}
            Events[name] = {
                Add = function(fn)
                    hooks[name][#hooks[name] + 1] = fn
                end,
            }
        end

        function getGameTime()
            return { getWorldAgeHours = function() return mockClockHours end }
        end

        function getClimateManager()
            return { getSeasonName = function() return mockSeason end }
        end

        function instanceof(obj, cls)
            return type(obj) == "table" and obj._class == cls
        end

        PsychopatzCore = {}
        local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
        local ScopedEvents = Core.ScopedWorldEvents
        local Observer = Core.VanillaEventObserver
        local Adapter = Core.WorldEventAdapter
        local Location = Core.WorldEventLocation
        local WorldKnowledge = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

        ScopedEvents.Reset()
        Observer.Reset()
        WorldKnowledge.Reset()
        Location.ClearProviders()

        for name, list in pairs(hooks) do
            truthy(#list >= 1, "Core hook registered for " .. name)
        end

        -- 1. All 5 gunfire variants normalize to ambient.gunfire with exact vanillaSourceID
        local gunVariants = {
            { "MetaAssaultRifle1", "rifle", 8150, 11520 },
            { "MetaPistol1", "pistol", 8450, 11520 },
            { "MetaPistol2", "pistol", 8750, 11520 },
            { "MetaPistol3", "pistol", 9050, 11520 },
            { "MetaShotgun1", "shotgun", 9350, 11520 },
        }
        for _, item in ipairs(gunVariants) do
            local res = assert(Adapter.OnAmbientSound(item[1], item[3], item[4], { nowHours = mockClockHours }))
            eq(res.observation.semanticType, "ambient.gunfire", item[1] .. " normalized to ambient.gunfire")
            eq(res.fact.payload.weaponClass, item[2], item[1] .. " preserves weaponClass")
            eq(res.fact.payload.vanillaSourceID, item[1], item[1] .. " preserves vanillaSourceID")
            eq(res.scopedEvent.scope, "local_area", item[1] .. " scoped to local_area")
        end

        -- 2. Scream normalizes to ambient.scream
        local screamRes = assert(Adapter.OnAmbientSound("MetaScream", 10100, 10200, { nowHours = mockClockHours }))
        eq(screamRes.observation.semanticType, "ambient.scream", "MetaScream normalized")
        eq(screamRes.fact.payload.vanillaSourceID, "MetaScream", "MetaScream source preserved")

        -- 3. House alarms: SP Alarm world sound + MP burglar2 share same deduped semantic category
        local nonAlarm, nonAlarmReason = Adapter.OnWorldSound(8150, 11520, 0, 50, 50, { _class = "IsoZombie" })
        falsy(nonAlarm, "non-Alarm world sound rejected in O(1) fast guard")
        eq(nonAlarmReason, "ignored_non_alarm", "non-Alarm reject reason")

        local alarmSP = assert(Adapter.OnWorldSound(8150, 11520, 0, 600, 600, { _class = "Alarm" }, { nowHours = mockClockHours }))
        eq(alarmSP.observation.semanticType, "world.house_alarm", "SP Alarm mapped to world.house_alarm")
        -- Repeated tick of SP Alarm in same area is cooldown-deduped
        local alarmSPDup = assert(Adapter.OnWorldSound(8150, 11520, 0, 600, 600, { _class = "Alarm" }, { nowHours = mockClockHours + 0.01 }))
        eq(alarmSPDup.status, "deduped", "per-tick Alarm world sound deduped")
        -- Second alarm in another area via burglar2
        local alarmMP = assert(Adapter.OnAmbientSound("burglar2", 10550, 10650, { nowHours = mockClockHours }))
        eq(alarmMP.observation.semanticType, "world.house_alarm", "burglar2 mapped to world.house_alarm")

        -- 4. Low-value wildlife & thunder: 1000 calls produce 0 ScopedWorldEvents & 0 WorldKnowledge facts
        local beforeActive = ScopedEvents.GetStats().activeCount
        local beforeFacts = #WorldKnowledge.Ledger.Query(WorldKnowledge.LedgerState, { max = 200 })
        local ephemeralCount = 0
        Observer.OnEphemeral(function() ephemeralCount = ephemeralCount + 1 end, { id = "v5_ephem_count" })

        for i = 1, 250 do
            Adapter.OnAmbientSound("MetaDogBark", 8150 + i, 11520, { nowHours = mockClockHours + i * 0.001 })
            Adapter.OnAmbientSound("MetaOwl", 8150 + i, 11520, { nowHours = mockClockHours + i * 0.001 })
            Adapter.OnAmbientSound("MetaWolfHowl", 8150 + i, 11520, { nowHours = mockClockHours + i * 0.001 })
            Adapter.OnThunderEvent(8150 + i, 11520, true, false, true, { nowHours = mockClockHours + i * 0.001 })
        end
        eq(ephemeralCount, 1000, "all 1000 ephemeral sounds triggered transient listener")
        eq(ScopedEvents.GetStats().activeCount, beforeActive, "0 ScopedWorldEvents added by wildlife/thunder")
        eq(#WorldKnowledge.Ledger.Query(WorldKnowledge.LedgerState, { max = 200 }), beforeFacts,
            "0 WorldKnowledge facts added by wildlife/thunder")

        -- 5. WeatherPeriod: mild rain is ephemeral, blizzard is regional severe_storm episode & closes cleanly
        local mildRain = assert(Adapter.OnWeatherPeriodEvent("start", {
            isBlizzard = function() return false end,
            isTropicalStorm = function() return false end,
            isThunderStorm = function() return false end,
            getCurrentStrength = function() return 0.35 end,
        }, { nowHours = mockClockHours, regionID = "region_south" }))
        eq(mildRain.status, "ephemeral", "mild rain stays ephemeral")

        local blizzardStart = assert(Adapter.OnWeatherPeriodEvent("start", {
            isBlizzard = function() return true end,
            isTropicalStorm = function() return false end,
            isThunderStorm = function() return false end,
            getCurrentStrength = function() return 0.90 end,
        }, { nowHours = mockClockHours, regionID = "region_south" }))
        eq(blizzardStart.observation.semanticType, "weather.severe_storm", "blizzard creates severe_storm")
        eq(blizzardStart.observation.scope, "region", "severe_storm is regional, never global")
        truthy(ScopedEvents.Get(blizzardStart.eventID) ~= nil, "severe_storm active in ScopedWorldEvents")

        local blizzardEnd = assert(Adapter.OnWeatherPeriodEvent("end", {
            isBlizzard = function() return true end,
            getCurrentStrength = function() return 0.10 end,
        }, { nowHours = mockClockHours + 6, regionID = "region_south" }))
        eq(blizzardEnd.status, "ended", "blizzard ended cleanly")
        falsy(ScopedEvents.Get(blizzardStart.eventID), "ended severe_storm removed from active events")

        -- 6. Radio broadcast (structured guid only) + Fire hazard + Season transition
        local ignoredChatter, chatterErr = Adapter.OnDeviceText("", "", -1, -1, 0, "random line", nil)
        falsy(ignoredChatter, "empty guid broadcast ignored without parsing text")
        eq(chatterErr, "broadcast_metadata_absent", "broadcast missing metadata reason")

        local radioRes = assert(Adapter.OnDeviceText("AEBS-001", "WTHR,CHOPPER", -1, -1, 0, "text", nil, {
            nowHours = mockClockHours,
            channelID = "AEBS",
        }))
        eq(radioRes.observation.semanticType, "media.broadcast", "structured radio broadcast recorded")
        eq(radioRes.observation.provenance, "radio", "radio provenance preserved")

        local fireRes = assert(Adapter.OnNewFire({
            getSquare = function() return { getX = function() return 10200 end, getY = function() return 10300 end, getZ = function() return 0 end } end,
        }, { nowHours = mockClockHours }))
        eq(fireRes.observation.semanticType, "world.fire_hazard", "fire hazard recorded")

        -- Season: first observation records baseline, second transition emits event
        local initSeason, initSeasonMsg = Adapter.ObserveSeason(mockClockHours)
        falsy(initSeason, "initial season baseline recorded cleanly")
        eq(initSeasonMsg, "initial_season_recorded", "initial season message")
        mockSeason = "Autumn"
        local transSeason = assert(Adapter.ObserveSeason(mockClockHours + 24))
        eq(transSeason.observation.semanticType, "weather.season_transition", "season transition recorded")
        eq(transSeason.fact.payload.previousSeason, "Summer", "previous season recorded")

        print("psychopatz_vanilla_live_meta_events_smoke: OK")
    end)

    T.test("world_event_scale_soak", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.installMemoryStorage()

        local SHARED_ROOT = T.layerRoot("common_shared")
        local VERSIONED_ROOT = T.layerRoot("runtime_shared")
        package.path = VERSIONED_ROOT .. "?.lua;" .. SHARED_ROOT .. "?.lua;" .. package.path

        local T = {}
        function T.equal(actual, expected, label)
            if actual ~= expected then
                error((label or "eq") .. ": expected=" .. tostring(expected) .. " actual=" .. tostring(actual))
            end
        end
        function T.truthy(val, label)
            if not val then error(label or "expected truthy") end
        end
        function T.finish(name)
            print(tostring(name or "test") .. ": OK")
        end

        local mockHours = 200.0
        local modData = {}
        local hooks = {
            OnGameStart = {},
            OnInitGlobalModData = {},
            OnSave = {},
            OnElectricityChanged = {},
            EveryHours = {},
            EveryTenMinutes = {},
            OnAmbientSound = {},
            OnWorldSound = {},
            OnThunderEvent = {},
            OnNewFire = {},
            LoadChunk = {},
            OnSpawnVehicleEnd = {},
            OnSeeNewRoom = {},
        }

        isClient = function() return false end
        isServer = function() return true end
        getGameTime = function()
            return {
                getWorldAgeDaysSinceBegin = function() return mockHours / 24 end,
                getWorldAgeHours = function() return mockHours end,
            }
        end
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            get = function(key) return modData[key] end,
            transmit = function() return true end,
        }
        Events = {}
        for k, v in pairs(hooks) do
            Events[k] = {
                Add = function(fn) v[#v + 1] = fn end,
            }
        end

        PsychopatzCore = {}
        local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
        local ScopedEvents = Core.ScopedWorldEvents
        local Observer = Core.VanillaEventObserver
        local PZAdapter = Core.WorldEventAdapter
        local Discovery = Core.VanillaDiscoveryAdapter
        local Location = Core.WorldEventLocation
        local WKG = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

        ScopedEvents.Reset({ nowHours = mockHours })
        Observer.Reset()
        Discovery.Reset()
        WKG.Reset({ now = mockHours })
        Location.ClearProviders()
        Location.RegisterProvider("soak_regions", function(x, y)
            local cellX = math.floor(x / 300)
            local cellY = math.floor(y / 300)
            return {
                regionID = "region_" .. tostring(cellX) .. "_" .. tostring(cellY),
                settlementID = "settlement_" .. tostring(cellX) .. "_" .. tostring(cellY),
                localAreaID = "area_" .. tostring(math.floor(x / 100)) .. "_" .. tostring(math.floor(y / 100)),
                label = "Sector " .. tostring(cellX) .. ":" .. tostring(cellY),
                kind = "region",
            }
        end, 10)

        -- 1. 2,000+ ephemeral wildlife/thunder invocations produce 0 persistent ledger/scoped writes.
        for i = 1, 800 do
            PZAdapter.OnAmbientSound("MetaDogBark", 3000 + (i % 50), 3000 + (i % 50), { hours = mockHours + i * 0.001 })
            PZAdapter.OnAmbientSound("MetaOwl", 4000 + (i % 40), 4000 + (i % 40), { hours = mockHours + i * 0.001 })
            PZAdapter.OnThunderEvent(3500 + i, 3500, false, false, false, { hours = mockHours + i * 0.001 })
        end
        T.equal(ScopedEvents.GetStats().activeCount, 0, "2400 ephemeral ambience/thunder calls produce 0 active ScopedEvents")
        T.equal(#WKG.Ledger.Query(WKG.LedgerState, {}), 0, "2400 ephemeral ambience/thunder calls produce 0 WorldKnowledge ledger facts")

        -- 2. Helicopter 120 updates across 4 coarse regions keep <= 5 locationHistory samples & single episode.
        for step = 0, 119 do
            local x = 3100 + math.floor(step / 30) * 650
            local y = 3100 + math.floor(step / 30) * 650
            PZAdapter.ObserveHelicopter(mockHours + step * 0.02, {
                helicopter = {
                    isActive = function() return true end,
                    x = x,
                    y = y,
                },
            })
        end
        local heliActive = ScopedEvents.QueryActive({ eventType = "world_helicopter_overflight" }, mockHours + 2.4)
        T.equal(#heliActive, 1, "120 helicopter ticks maintain 1 canonical episode")
        local sampleCount = Observer.GetHelicopterState().sampleCount or 1
        T.truthy(sampleCount >= 1 and sampleCount <= 5, "helicopter sample cap enforced (" .. tostring(sampleCount) .. " <= 5)")
        PZAdapter.ObserveHelicopter(mockHours + 2.5, {
            helicopter = {
                isActive = function() return false end,
                x = 3100,
                y = 3100,
            },
        })

        -- 3. 250 gunfire/scream/alarm events across coarse buckets + 160 world-story discoveries obey strict caps.
        for i = 1, 250 do
            local x = 1000 + (i % 45) * 400
            local y = 1000 + math.floor(i / 45) * 400
            local name = (i % 3 == 0) and "MetaShotgun1" or ((i % 3 == 1) and "MetaScream" or "burglar2")
            PZAdapter.OnAmbientSound(name, x, y, { hours = mockHours + 3 + i * 0.05 })
        end

        for i = 1, 160 do
            local x = 2000 + i * 250
            local y = 2000 + i * 250
            for _, fn in ipairs(hooks.LoadChunk) do
                fn({
                    vehicleStorySpawnData = {
                        story = { getName = function() return (i % 2 == 0) and "Ambulance Crash" or "Bandits on Road" end },
                        spawnX = x,
                        spawnY = y,
                    },
                })
            end
        end
        T.truthy(#(Discovery._pendingOrder or {}) <= 64, "pending discovery buffer capped at <= 64 (" .. tostring(#(Discovery._pendingOrder or {})) .. ")")

        for i = 1, 80 do
            local x = 2000 + i * 250
            local y = 2000 + i * 250
            Discovery.DiscoverNearPoint(x, y, 50, { nowHours = mockHours + 16 })
        end

        local scStats = ScopedEvents.GetStats()
        local obStats = Observer.GetStats()
        local factCount = #WKG.Ledger.Query(WKG.LedgerState, {})

        T.truthy(scStats.activeCount <= 32, "ScopedEvents activeCount bounded <= 32 (" .. tostring(scStats.activeCount) .. ")")
        T.truthy(scStats.historyCount <= 64, "ScopedEvents historyCount bounded <= 64 (" .. tostring(scStats.historyCount) .. ")")
        T.truthy(factCount <= 256, "WorldKnowledge ledger count bounded <= 256 (" .. tostring(factCount) .. ")")
        T.truthy(obStats.cooldownCount <= 128, "Observer cooldown cache bounded <= 128 (" .. tostring(obStats.cooldownCount) .. ")")
        T.truthy(obStats.discoveryCount <= 256, "Observer discovery cache bounded <= 256 (" .. tostring(obStats.discoveryCount) .. ")")

        -- 4. Save / Reload persistence preserves caps, deduplicates utility cutoffs, and prunes expired entries.
        PZAdapter.ObserveUtilities(mockHours + 17, { powerOn = true, waterOn = true })
        PZAdapter.ObserveUtilities(mockHours + 18, { powerOn = false, waterOn = false })
        local okSave, persistedPayload = ScopedEvents.SaveToModData({ nowHours = mockHours + 18 })
        local scopedEvents = type(persistedPayload) == "table" and type(persistedPayload.scopedPayload) == "table"
            and persistedPayload.scopedPayload.events or nil
        T.truthy(okSave and type(scopedEvents) == "table" and #scopedEvents <= 32,
            "serialized scoped events payload bounded <= 32")

        local reloadAt = mockHours + 200
        mockHours = reloadAt
        ScopedEvents.Reset({ nowHours = 0 })
        ScopedEvents.LoadFromModData({ nowHours = reloadAt })
        local postExpiryStats = ScopedEvents.GetStats()
        T.truthy(postExpiryStats.activeCount <= 2, "expired non-utility local events pruned on reload leaving only durable utilities")

        -- Utility state remains exactly-once across repeated reload checks.
        PZAdapter.ObserveUtilities(reloadAt + 1, { powerOn = false, waterOn = false })
        T.equal(#ScopedEvents.QueryActive({ eventType = "utility_electricity_cutoff" }, reloadAt + 1), 1,
            "electricity cutoff remains exactly-once across reload")
        T.equal(#ScopedEvents.QueryActive({ eventType = "utility_water_cutoff" }, reloadAt + 1), 1,
            "water cutoff remains exactly-once across reload")

        T.finish("psychopatz_v8_world_event_scale_soak_smoke")
    end)

    T.test("world_knowledge", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        PsychopatzCore = {}
        local WKG = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"
        local Fact = WKG.Fact
        local Ledger = WKG.Ledger
        local Knowledge = WKG.ActorKnowledge

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local ledger, actors = WKG.Reset({ maxFacts = 3, maxRefs = 4 })
        local first, reason = WKG.Publish({
            producer = "hoomans:faction",
            kind = "faction.member_death",
            subject = { id = "npc:alice", kind = "npc" },
            location = { id = "rosewood", kind = "region" },
            cause = { id = "zombie", kind = "cause" },
            eventID = "death:one",
            occurredAt = 10,
            observedAt = 10,
            severity = 0.9,
            retention = "historical",
            payload = { factionID = "faction:one", causeKnown = true },
        })
        truthy(first, reason)
        local duplicate = WKG.Publish({
            factID = first.factID, kind = first.kind, producer = first.producer,
            occurredAt = first.occurredAt, observedAt = first.observedAt,
            retention = "historical", payload = first.payload,
        })
        truthy(duplicate, "dedupe publish")
        truthy(ledger.metrics.deduped >= 1, "dedupe metric")

        truthy(WKG.Acquire("actor:alice", first.factID, {
            authorized = true, provenance = "witnessed", confidence = 0.95,
            source = "nearby_death", acquisitionPath = "perception", learnedAt = 11,
        }), "alice acquisition")
        local bobFact = WKG.Context("actor:bob", {
            max = 4,
            renderFact = function() return "unreachable" end,
        })
        if #bobFact.npcGossip.statements ~= 0 then error("Bob learned without authorization") end

        local aliceContext = WKG.Context("actor:alice", {
            max = 4,
            now = 12,
            renderFact = function(fact, reference)
                return reference.provenance == "witnessed"
                    and "I saw that someone died near Rosewood."
                    or "I heard something happened."
            end,
        })
        truthy(#aliceContext.npcGossip.statements == 1, "Alice grounded statement")
        truthy(aliceContext.worldKnowledge.candidates[1].factID == first.factID,
            "Alice candidate fact ID")

        local transfer, transferReason = WKG.Share("actor:alice", "actor:bob", {
            authorized = true, now = 20, source = "conversation:alice:bob",
            acquisitionPath = "conversation", max = 2,
        })
        truthy(transfer, transferReason)
        truthy(#transfer == 1, "one bounded transfer")
        truthy(transfer[1].provenance == "told", "told provenance")
        local bobAfter = WKG.Context("actor:bob", {
            max = 4,
            renderFact = function(_, reference)
                return reference.provenance == "told" and "I heard about a death near Rosewood." or nil
            end,
        })
        truthy(#bobAfter.npcGossip.statements == 1, "Bob after propagation")

        local explanation, explanationReason = WKG.Explain("actor:bob", first.factID, 20)
        truthy(explanation, explanationReason)
        truthy(explanation.provenance == "told", "explain provenance")
        truthy(explanation.acquisitionPath == "conversation", "explain acquisition path")
        truthy(explanation.producer == "hoomans:faction", "explain producer")

        local payload = WKG.ToPayload()
        truthy(#payload.ledger.facts == 1, "historical fact persisted")
        local ephemeral = Ledger.Add(ledger, {
            producer = "hoomans:zombie", kind = "zombie.pressure",
            subject = "region:rosewood", eventID = "sample", retention = "ephemeral",
            occurredAt = 30, observedAt = 30, expiresAt = 31,
        })
        truthy(ephemeral, "ephemeral fact")
        truthy(WKG.Acquire("actor:alice", ephemeral.factID, {
            authorized = true, provenance = "environmental", confidence = 0.4,
            source = "runtime_probe", acquisitionPath = "runtime_probe",
            learnedAt = 30,
        }), "ephemeral actor reference")
        local derived = Ledger.Add(ledger, {
            producer = "hoomans:world", kind = "power.state",
            subject = "world:power", eventID = "derived-current", retention = "derived_current",
            occurredAt = 30, observedAt = 30,
        })
        truthy(derived, "derived current fact")
        truthy(WKG.Acquire("actor:alice", derived.factID, {
            authorized = true, provenance = "public", confidence = 0.8,
            source = "public_state", acquisitionPath = "public_state",
            learnedAt = 30,
        }), "derived actor reference")
        payload = WKG.ToPayload()
        truthy(#payload.ledger.facts == 1, "ephemeral observation excluded from save")
        truthy(Fact.ShouldPersist(ephemeral) == false, "ephemeral persistence policy")
        for _, row in pairs(payload.actors.byActor or {}) do
            for _, ref in ipairs(row.refs or {}) do
                truthy(ref.factID ~= ephemeral.factID, "ephemeral actor ref excluded")
                truthy(ref.factID ~= derived.factID, "derived actor ref excluded")
            end
        end

        local restored, restoredReason = WKG.FromPayload(payload, { maxFacts = 3 })
        truthy(restored, restoredReason)
        truthy(WKG.Ledger.Get(WKG.LedgerState, first.factID), "fact reload")
        truthy(WKG.ActorKnowledge.Get(WKG.KnowledgeState, "actor:bob", first.factID),
            "actor reference reload")
        truthy(not WKG.ActorKnowledge.Get(
            WKG.KnowledgeState, "actor:alice", ephemeral.factID
        ), "ephemeral actor reference does not reload")
        truthy(not WKG.ActorKnowledge.Get(
            WKG.KnowledgeState, "actor:alice", derived.factID
        ), "derived actor reference does not reload")

        print("psychopatz_world_knowledge_smoke: PASS")
    end)

    T.test("world_knowledge_topics", function()
        -- Smoke test for unified PsychopatzCore.WorldKnowledge conversation topics
        -- and PsychopatzCore.WorldEventLocation relative spatial/time phrasing.
        local runtimeRoot = "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua"
        local commonRoot = "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua"
        package.path = runtimeRoot .. ";" .. commonRoot .. ";" .. package.path

        local Location = require "PsychopatzCore/WorldEvents/PsychopatzWorldEventLocation"
        local WKG = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

        local function assertEqual(actual, expected, msg)
            if actual ~= expected then
                error(string.format("%s: expected=%s actual=%s", msg, tostring(expected), tostring(actual)), 2)
            end
        end

        local function assertTruthy(val, msg)
            if not val then error(msg .. ": expected truthy", 2) end
        end

        WKG.Reset()

        -- 1. Relative time & compass direction on existing WorldEventLocation contract
        assertEqual(Location.RelativeTime(22, 34), "last night", "previous night resolves to last night")
        assertEqual(Location.RelativeTime(33, 34), "just a little while ago", "1h ago resolves to just a little while ago")
        assertEqual(Location.RelativeDirection(100, 100, 50, 150), "southwest of here", "delta (-50,+50) is southwest in PZ coords")
        assertEqual(
            Location.DescribeSpatial({ x = 50, y = 150, label = "Spiffo's" }, { x = 100, y = 100 }),
            "southwest of here, near Spiffo's",
            "spatial description combines compass direction and landmark"
        )

        -- 2. Single WorldKnowledge ledger feeds conversation topics (road story + 7d threat pattern + banter)
        local f1 = WKG.Publish({
            id = "story:amb_1",
            kind = "discovery.vehicle_story.ambulance_crash",
            salience = 0.9,
            occurredAt = 22,
            location = { id = "loc:spiffo", kind = "local_area", name = "Spiffo's" },
            payload = { semanticType = "discovery.vehicle_story.ambulance_crash", storyLabel = "ambulance crash", x = 50, y = 150 },
        })
        assertTruthy(f1, "ambulance crash fact published to unified WorldKnowledge ledger")

        local topics = WKG.QueryConversationTopics(nil, { x = 100, y = 100, worldHour = 34, worldDay = 1, identitySeed = 42 }, { limit = 2 })
        assertEqual(#topics, 2, "returns world fact plus deterministic banter")
        assertEqual(topics[1].topic, "medical_wreck", "maps discovery.vehicle_story.ambulance_crash to Dialogue medical_wreck")
        assertEqual(topics[1].timeLabel, "last night", "computes relative time label")
        assertEqual(topics[1].locationLabel, "southwest of here, near Spiffo's", "computes relative spatial label")
        assertEqual(topics[2].source, "banter", "fills remaining slot with deterministic mundane banter")

        -- 3. 7-day rolling threat pattern watcher over existing WorldKnowledge ledger (no extra ModData!)
        for i = 1, 3 do
            WKG.Publish({
                id = "raid:" .. tostring(i),
                kind = "bandit_raid",
                salience = 0.85,
                occurredAt = 100 + i * 10,
                payload = { semanticType = "bandit_raid" },
            })
        end
        WKG.Publish({
            id = "chopper:1",
            kind = "world.helicopter_overflight",
            salience = 0.9,
            occurredAt = 125,
            payload = { semanticType = "world.helicopter_overflight" },
        })
        local threat = WKG.SummarizeRecentThreats({ worldHour = 140 })
        assertTruthy(threat, "3 raids within 7d triggers rolling threat pattern")
        assertEqual(threat.topic, "threat_pattern_7d", "threat pattern maps to Dialogue threat_pattern_7d")
        assertEqual(threat.raidCount, 3, "counts 3 recent raids")
        assertEqual(threat.chopperLinked, true, "detects chopper-linked raid surge")

        -- 4. Bounded follow-up progression reaches clean closure
        local step1 = WKG.AdvanceTopicFollowUp(topics[1], "where", 0)
        assertEqual(step1.exhausted, false, "first follow-up is not exhausted")
        local step2 = WKG.AdvanceTopicFollowUp(topics[1], "when", step1.nextDepth)
        assertEqual(step2.exhausted, true, "second follow-up reaches bounded closure")

        -- Regression: facts without headline/storyLabel must never leak raw dotted keys like "faction.incident".
        local Topics = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledgeTopics"
        local rawIncidentTopic = Topics.BuildFromFact({
            id = "fact:faction_incident_1",
            kind = "faction.incident",
            occurredAt = 119.5,
            payload = {},
        }, { worldHour = 120 })
        assertEqual(rawIncidentTopic.subjectLabel, "trouble between factions",
            "faction.incident humanizes subjectLabel instead of leaking raw fact kind")
        assert(not string.find(rawIncidentTopic.subjectLabel, ".", 1, true),
            "subjectLabel must not contain raw dotted identifier")

        print("psychopatz_world_knowledge_topics_smoke: ok")
    end)

    T.test("world_loot", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT = T.layerRoot("runtime_shared")
        local COMMON_ROOT = T.layerRoot("common_shared")
        package.path = SHARED_ROOT .. "?.lua;" .. COMMON_ROOT .. "?.lua;"
            .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local function list(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        PsychopatzCore = {}
        package.preload["PsychopatzCore/00_PsychopatzCore_Init"] = function()
            return PsychopatzCore
        end
        isClient = function() return false end
        isServer = function() return true end
        instanceof = function(object, className)
            return className == "IsoDeadBody" and object.isDeadBody == true
        end

        local nextItemId = 10
        local function newItem(fullType, name)
            nextItemId = nextItemId + 1
            local item = {
                id = nextItemId, fullType = fullType, name = name or fullType,
                weight = 1, modData = {},
            }
            function item:getID() return self.id end
            function item:getFullType() return self.fullType end
            function item:getDisplayName() return self.name end
            function item:getName() return self.name end
            function item:getCategory() return "Item" end
            function item:getContainer() return self.container end
            function item:getActualWeight() return self.weight end
            function item:getWeight() return self.weight end
            function item:setActualWeight(value) self.weight = value end
            function item:getModData() return self.modData end
            function item:isFavorite() return false end
            function item:isCustomName() return false end
            function item:IsDrainable() return false end
            return item
        end

        InventoryItemFactory = {
            CreateItem = function(fullType) return newItem(fullType) end,
        }
        instanceItem = function(fullType) return newItem(fullType) end

        local addPackets = 0
        local removePackets = 0
        sendAddItemToContainer = function() addPackets = addPackets + 1 end
        sendRemoveItemFromContainer = function() removePackets = removePackets + 1 end

        local function newContainer(containerType, items)
            local container = { values = items or {}, containerType = containerType }
            for index = 1, #container.values do
                container.values[index].container = container
            end
            function container:getType() return self.containerType end
            function container:getItems() return list(self.values) end
            function container:AddItem(item)
                self.values[#self.values + 1] = item
                item.container = self
                return item
            end
            function container:DoRemoveItem(item)
                for index = 1, #self.values do
                    if self.values[index] == item then
                        table.remove(self.values, index)
                        item.container = nil
                        return
                    end
                end
            end
            return container
        end

        local function newSquare(x, y, z)
            local square = {
                x = x, y = y, z = z, objects = {}, static = {}, world = {},
            }
            function square:getX() return self.x end
            function square:getY() return self.y end
            function square:getZ() return self.z end
            function square:getObjects() return list(self.objects) end
            function square:getStaticMovingObjects() return list(self.static) end
            function square:getWorldObjects() return list(self.world) end
            function square:transmitRemoveItemFromSquare(worldObject)
                for index = 1, #self.world do
                    if self.world[index] == worldObject then
                        table.remove(self.world, index)
                        return
                    end
                end
            end
            function square:AddWorldInventoryItem(item)
                local worldObject = { item = item }
                function worldObject:getItem() return self.item end
                self.world[#self.world + 1] = worldObject
                return worldObject
            end
            return square
        end

        local fridgeItem = newItem("Base.CannedBeans", "Canned Beans")
        local moddedItem = newItem("SomeMod.SpecialFood", "Special Food")
        local corpseItem = newItem("Base.Bandage", "Bandage")
        local floorItem = newItem("Base.Hammer", "Hammer")
        local fridge = newContainer("fridge", { fridgeItem, moddedItem })
        local corpseInventory = newContainer("inventorymale", { corpseItem })
        local destination = newContainer("npc", {})

        local origin = newSquare(100, 100, 0)
        origin.objects[1] = {
            getContainer = function() return fridge end,
            getObjectName = function() return "Fridge" end,
        }
        local corpseSquare = newSquare(101, 100, 0)
        corpseSquare.static[1] = {
            isDeadBody = true,
            getContainer = function() return corpseInventory end,
            getObjectName = function() return "Corpse" end,
        }
        local floorSquare = newSquare(100, 101, 0)
        floorSquare:AddWorldInventoryItem(floorItem)

        local squares = {
            ["100:100:0"] = origin,
            ["101:100:0"] = corpseSquare,
            ["100:101:0"] = floorSquare,
        }
        local cell = {
            getGridSquare = function(_, x, y, z)
                return squares[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
            end,
        }

        local WorldLoot = require "PsychopatzCore/WorldLoot/PsychopatzWorldLoot"

        local containerOnly = WorldLoot.FindSources({
            x = 100, y = 100, z = 0, radius = 2, cell = cell,
            sourceTypes = { containers = true },
        })
        equal(#containerOnly.sources, 1, "container-only source count")
        equal(containerOnly.sources[1].sourceType, "container", "container source type")
        equal(containerOnly.sources[1].container, nil, "descriptor has no raw container")
        equal(containerOnly.sources[1].object, nil, "descriptor has no raw object")

        local mixed = WorldLoot.FindSources({
            x = 100, y = 100, z = 0, radius = 2, cell = cell,
            sourceTypes = { containers = true, floorItems = true, corpses = true },
        })
        equal(#mixed.sources, 3, "mixed source count")
        equal(mixed.counts.container, 1, "container count")
        equal(mixed.counts.floor, 1, "floor count")
        equal(mixed.counts.corpse, 1, "corpse count")

        local byType = {}
        for index = 1, #mixed.sources do
            byType[mixed.sources[index].sourceType] = mixed.sources[index]
        end
        local containerItems = WorldLoot.ListItems(byType.container.sourceToken)
        equal(#containerItems, 2, "container item enumeration")
        equal(containerItems[2].fullType, "SomeMod.SpecialFood", "modded FullType")
        equal(containerItems[1].item, nil, "item descriptor has no raw item")
        local corpseItems = WorldLoot.ListItems(byType.corpse.sourceToken)
        equal(corpseItems[1].fullType, "Base.Bandage", "corpse enumeration")
        local floorItems = WorldLoot.ListItems(byType.floor.sourceToken)
        equal(floorItems[1].fullType, "Base.Hammer", "floor enumeration")

        local wrongQuantity, wrongQuantityReason = WorldLoot.Transfer({
            sourceToken = byType.container.sourceToken,
            itemToken = containerItems[1].itemToken,
            quantity = 2,
            destination = destination,
        })
        equal(wrongQuantity, false, "multi-unit exact item transfer rejected")
        equal(wrongQuantityReason, "item_quantity_invalid", "quantity rejection reason")
        equal(#fridge.values, 2, "quantity rejection preserves source")

        local moved = WorldLoot.Transfer({
            sourceToken = byType.container.sourceToken,
            itemToken = containerItems[1].itemToken,
            destination = destination,
        })
        equal(moved, true, "container transfer")
        equal(#fridge.values, 1, "container source decremented")
        equal(#destination.values, 1, "destination incremented")
        truthy(addPackets > 0, "destination add replicated")
        truthy(removePackets > 0, "source remove replicated")

        local reservedItems = WorldLoot.ListItems(byType.container.sourceToken)
        local reservation = WorldLoot.ReserveItem(byType.container.sourceToken,
            reservedItems[1].itemToken, "npc:1")
        truthy(reservation and reservation.reservationToken,
            "exact item reservation created")
        local blocked, blockedReason = WorldLoot.Transfer({
            sourceToken = byType.container.sourceToken,
            itemToken = reservedItems[1].itemToken,
            destination = destination,
        })
        equal(blocked, false, "reserved item rejects unrelated transfer")
        equal(blockedReason, "item_reserved", "reservation rejection reason")
        truthy(WorldLoot.ReleaseReservation(reservation.reservationToken, "test"),
            "reservation released")

        local corpseMoved = WorldLoot.Transfer({
            sourceToken = byType.corpse.sourceToken,
            itemToken = corpseItems[1].itemToken,
            destination = destination,
        })
        equal(corpseMoved, true, "corpse transfer")
        equal(#corpseInventory.values, 0, "corpse source decremented")

        local staleCorpseItem = newItem("Base.AlcoholWipes", "Alcohol Wipes")
        corpseInventory:AddItem(staleCorpseItem)
        local staleSearch = WorldLoot.FindSources({
            x = 100, y = 100, z = 0, radius = 2, cell = cell,
            sourceTypes = { corpses = true },
        })
        local staleItems = WorldLoot.ListItems(staleSearch.sources[1].sourceToken)
        corpseInventory:DoRemoveItem(staleCorpseItem)
        local stale, staleReason = WorldLoot.Transfer({
            sourceToken = staleSearch.sources[1].sourceToken,
            itemToken = staleItems[1].itemToken,
            destination = destination,
        })
        equal(stale, false, "stale transfer rejected")
        equal(staleReason, "item_unavailable", "stale transfer reason")

        local floorMoved = WorldLoot.Transfer({
            sourceToken = byType.floor.sourceToken,
            itemToken = floorItems[1].itemToken,
            destination = destination,
        })
        equal(floorMoved, true, "floor transfer")
        equal(#floorSquare.world, 0, "floor object removed")

        local rollbackItem = newItem("Base.Nails", "Nails")
        fridge:AddItem(rollbackItem)
        local rollbackSearch = WorldLoot.FindSources({
            x = 100, y = 100, z = 0, radius = 0, cell = cell,
            sourceTypes = { containers = true },
        })
        local rollbackItems = WorldLoot.ListItems(rollbackSearch.sources[1].sourceToken)
        local rejectingDestination = {
            add = function() return false, "capacity" end,
        }
        local failed, failedReason = WorldLoot.Transfer({
            sourceToken = rollbackSearch.sources[1].sourceToken,
            itemToken = rollbackItems[#rollbackItems].itemToken,
            destination = rejectingDestination,
        })
        equal(failed, false, "destination failure reported")
        equal(failedReason, "capacity", "destination failure reason")
        equal(fridge.values[#fridge.values], rollbackItem, "failed transfer restored source")

        local removeContainerItem = newItem("Base.Saw", "Saw")
        local removeCorpseItem = newItem("Base.RippedSheets", "Ripped Sheets")
        local removeFloorItem = newItem("Base.Axe", "Axe")
        fridge:AddItem(removeContainerItem)
        corpseInventory:AddItem(removeCorpseItem)
        floorSquare:AddWorldInventoryItem(removeFloorItem)
        local removalSearch = WorldLoot.FindSources({
            x = 100, y = 100, z = 0, radius = 2, cell = cell,
            sourceTypes = { containers = true, floorItems = true, corpses = true },
        })
        local removalByType = {}
        for index = 1, #removalSearch.sources do
            removalByType[removalSearch.sources[index].sourceType] =
                removalSearch.sources[index]
        end
        local function tokenFor(source, fullType)
            local values = WorldLoot.ListItems(source.sourceToken)
            for index = 1, #values do
                if values[index].fullType == fullType then return values[index].itemToken end
            end
        end
        local beforeContainer = #fridge.values
        local removedContainer = WorldLoot.RemoveItem(
            removalByType.container.sourceToken,
            tokenFor(removalByType.container, "Base.Saw"), 1)
        equal(removedContainer, true, "direct container removal")
        equal(#fridge.values, beforeContainer - 1, "container removal mutates source")
        local removedCorpse = WorldLoot.RemoveItem(removalByType.corpse.sourceToken,
            tokenFor(removalByType.corpse, "Base.RippedSheets"), 1)
        equal(removedCorpse, true, "direct corpse removal")
        equal(#corpseInventory.values, 0, "corpse removal mutates source")
        local beforeFloor = #floorSquare.world
        local removedFloor = WorldLoot.RemoveItem(removalByType.floor.sourceToken,
            tokenFor(removalByType.floor, "Base.Axe"), 1)
        equal(removedFloor, true, "direct floor removal")
        equal(#floorSquare.world, beforeFloor - 1, "floor removal mutates world square")

        local capped = WorldLoot.FindSources({
            x = 100, y = 100, z = 0, radius = 2, cell = cell,
            sourceTypes = { containers = true, floorItems = true, corpses = true },
            maxCandidates = 1,
        })
        equal(#capped.sources, 1, "candidate cap")
        equal(capped.truncated, true, "candidate truncation flag")

        truthy(WorldLoot.ReleaseSession(mixed.sessionId), "session released")
        print("psychopatz_world_loot_smoke: ok")
    end)
end)

return T.finish("world_survivors.world_knowledge_travel_extended")
