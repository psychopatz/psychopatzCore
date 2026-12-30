local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function loadEconomyModules()
    T.addPackagePaths({ "PsychopatzCore" })
    local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
    local LoadoutBuiltins = require "PsychopatzCore/Actors/PsychopatzLoadoutBuiltins"
    local LoadoutBridge = require "PsychopatzCore/Actors/PsychopatzLoadoutMarketSenseBridge"
    local SurvivorWorld = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
    local ScopedEvents = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
    LoadoutBuiltins.EnsureAll()
    return Actors, LoadoutBridge, SurvivorWorld, ScopedEvents
end

T.suite("world_survivors.world_economy_roster_pool", function()
    T.test("6-resource lifecycle scalars persist cleanly through compact encode/decode", function()
        local _, _, SurvivorWorld = loadEconomyModules()
        local Types = SurvivorWorld.Types
        local Persistence = SurvivorWorld.Persistence

        local snap = Types.NewSnapshot(12345)
        snap.factions.faction_1 = Types.NormalizeFaction({
            id = "faction_1",
            name = "River Watch",
            archetypeID = "settler",
        }, 12345)
        snap.communities.community_1 = Types.NormalizeCommunity({
            id = "community_1",
            factionID = "faction_1",
            name = "River Camp",
            home = { x = 1000, y = 2000, z = 0, radius = 12 },
            memberActorIDs = { "a1", "a2", "a3", "a4" },
            resources = { food = 42, water = 38, medical = 15, ammo = 22, materials = 19, weapons = 8 },
            lastUpkeepAt = 120.5,
            starvationHours = 4.5,
            fortificationLevel = 0.65,
            wealthPoints = 2450,
            shortageCycles = 1,
            lastRaidedAt = 96,
            lastAITradeAt = 114,
            lastRaidOutcome = "REPELLED",
        }, 12345)
        snap.groups.agroup_1 = Types.NormalizeGroup({
            id = "agroup_1",
            factionID = "faction_1",
            groupType = "CARAVAN",
            location = { x = 1100, y = 2100, z = 0 },
            memberActorIDs = { "g1", "g2" },
            resources = { food = 18, water = 16, medical = 6, ammo = 14, materials = 12, weapons = 5 },
            lastUpkeepAt = 118,
            starvationHours = 2,
            wealthPoints = 1820,
            shortageCycles = 1,
            lastAITradeAt = 115,
        }, 12345)

        local encoded, encErr = Persistence.Serialize(snap)
        T.truthy(encoded ~= nil, "serialize succeeds: " .. tostring(encErr))
        local decoded, decErr = Persistence.Decode(encoded)
        T.truthy(decoded ~= nil, "decode succeeds: " .. tostring(decErr))

        local c = decoded.communities.community_1
        T.equal(c.resources.food, 42, "community food persists")
        T.equal(c.resources.medical, 15, "community medical persists")
        T.equal(c.resources.ammo, 22, "community ammo persists")
        T.equal(c.resources.materials, 19, "community materials persists")
        T.equal(c.resources.weapons, 8, "community weapons persists")
        T.equal(c.lastUpkeepAt, 120.5, "community lastUpkeepAt persists")
        T.equal(c.starvationHours, 4.5, "community starvationHours persists")
        T.equal(c.fortificationLevel, 0.65, "community fortificationLevel persists")
        T.equal(c.wealthPoints, 2450, "community wealthPoints persists")
        T.equal(c.shortageCycles, 1, "community shortageCycles persists")
        T.equal(c.lastRaidedAt, 96, "community lastRaidedAt persists")
        T.equal(c.lastAITradeAt, 114, "community lastAITradeAt persists")
        T.equal(c.lastRaidOutcome, "REPELLED", "community lastRaidOutcome persists")

        local g = decoded.groups.agroup_1
        T.equal(g.lastUpkeepAt, 118, "group lastUpkeepAt persists")
        T.equal(g.starvationHours, 2, "group starvationHours persists")
        T.equal(g.wealthPoints, 1820, "group wealthPoints persists")
        T.equal(g.shortageCycles, 1, "group shortageCycles persists")
        T.equal(g.lastAITradeAt, 115, "group lastAITradeAt persists")
    end)

    T.test("promoted archetypes, rarity rolling, RosterPool stacking, and modder category derivation", function()
        local Actors, _, SurvivorWorld = loadEconomyModules()
        local RosterPool = SurvivorWorld.RosterPool
        RosterPool.ClearCache()

        for _, id in ipairs({
            "farmer", "butcher", "outdoorsman", "blacksmith", "bartender",
            "archivist", "pawnbroker", "homegoods", "police",
        }) do
            local def = Actors.Archetypes:Get(id)
            T.truthy(def ~= nil, "core archetype exists: " .. id)
            T.truthy(def.spawnWeight > 0, "spawnWeight positive: " .. id)
        end

        -- Stacking ranks I / II / III and signature cache
        local poolA = RosterPool.Resolve(nil, {
            memberArchetypes = { "farmer", "farmer", "medic", "police", "police", "police" },
            leaderArchetypeID = "farmer",
        })
        T.equal(poolA.signature, "farmer:2|medic:1|police:3", "canonical sorted signature")
        T.equal(poolA.byArchetype.medic.rank, 1, "1 medic -> Rank I")
        T.equal(poolA.byArchetype.medic.powerWeight, 1.00, "Rank I powerWeight 1.00")
        T.equal(poolA.byArchetype.farmer.rank, 2, "2 farmers -> Rank II")
        T.equal(poolA.byArchetype.farmer.powerWeight, 1.85, "Rank II powerWeight 1.85")
        T.equal(poolA.byArchetype.police.rank, 3, "3 police -> Rank III")
        T.equal(poolA.byArchetype.police.powerWeight, 2.50, "Rank III powerWeight 2.50")

        local poolB = RosterPool.Resolve(nil, {
            memberArchetypes = { "police", "farmer", "police", "medic", "farmer", "police" },
            leaderArchetypeID = "farmer",
        })
        T.equal(poolA, poolB, "same roster signature returns cached pool instance")

        -- Automatic dt.trade category-to-resource fallback for modder archetype without resourceWeights
        local derived = RosterPool.DeriveResourceWeights({
            id = "modder_apothecary",
            extensions = {
                ["dt.trade"] = {
                    stockPolicy = {
                        categories = { "Medical", "Beverage" },
                        subcategories = { "Weapon.Ammo" },
                    },
                },
            },
        })
        T.truthy(derived.medical > 0.35, "modder Medical -> medical bucket")
        T.truthy(derived.water > 0.35, "modder Beverage -> water bucket")
        T.truthy(derived.ammo > 0.15, "modder Weapon.Ammo -> ammo bucket")

        -- Deterministic rarity-weighted roll never picks excludeFromRandomRoll guard clones
        local counts = {}
        for i = 1, 300 do
            local rolled = RosterPool.RollArchetype("seed_roll_" .. tostring(i))
            T.truthy(rolled ~= "guard.shotgun" and rolled ~= "guard.sidearm", "never rolls excluded guard clones")
            counts[rolled] = (counts[rolled] or 0) + 1
        end
        local commonTotal = (counts.general or 0) + (counts.scavenger or 0) + (counts.farmer or 0)
        local rareTotal = (counts.arms or 0) + (counts.police or 0) + (counts.tech or 0)
        T.truthy(commonTotal > rareTotal * 2, "common archetypes appear far more often than rare archetypes")

        -- ComputeRunYield respects archetype specialization & ScopedWorldEvents modifiers
        local farmYield = RosterPool.ComputeRunYield(nil, 20, { scavengingYieldMultiplier = 1.0 }, {
            memberArchetypes = { "farmer", "farmer" },
        })
        local policeYield = RosterPool.ComputeRunYield(nil, 20, { scavengingYieldMultiplier = 1.0 }, {
            memberArchetypes = { "police", "police" },
        })
        T.truthy(farmYield.food > policeYield.food, "farmers yield more food than police")
        T.truthy(policeYield.ammo > farmYield.ammo, "police yield more ammo than farmers")
        local droughtYield = RosterPool.ComputeRunYield(nil, 20, { waterAvailabilityPressure = 1.0 }, {
            memberArchetypes = { "farmer", "farmer" },
        })
        T.truthy(droughtYield.water < farmYield.water, "waterAvailabilityPressure reduces water yield")
    end)

    T.test("EntityWealth RimWorld WP, hysteresis bands, progressive recruitment, and pressure signals", function()
        local _, _, SurvivorWorld = loadEconomyModules()
        local Wealth = SurvivorWorld.EntityWealth
        Wealth.ClearCache()

        local ent = {
            id = "comm_wealth_1",
            fortificationLevel = 0.5,
            resources = { food = 40, water = 40, medical = 15, ammo = 20, materials = 20, weapons = 10 },
        }
        local wp, bd = Wealth.ComputeWP(ent, { wornBagCapacitySum = 30, coldStorage = true, externalWP = 500 })
        -- resourceWP = 160 + 120 + 90 + 100 + 80 + 70 = 620
        -- assetWP = 60 + 80 + 150 = 290; externalWP = 500; total = 1410
        T.equal(bd.resourceWP, 620, "resource WP exact")
        T.equal(bd.assetWP, 290, "asset WP exact")
        T.equal(wp, 1410, "total WP exact")

        -- Hysteresis prevents flapping right around 1500 boundary
        T.equal(Wealth.BandForWP(1410, nil), "modest", "initial band modest")
        T.equal(Wealth.BandForWP(1550, "modest"), "modest", "hysteresis holds modest until +12% (1680)")
        T.equal(Wealth.BandForWP(1700, "modest"), "established", "crosses up past +12%")
        T.equal(Wealth.BandForWP(1400, "established"), "established", "hysteresis holds established until -12% (1320)")
        T.equal(Wealth.BandForWP(1300, "established"), "modest", "crosses down past -12%")

        -- Progressive recruitment threshold
        T.equal(Wealth.RecruitThresholdWP(2), 1610, "recruit WP(2) = 1610")
        T.equal(Wealth.RecruitThresholdWP(3), 3019, "recruit WP(3) = 3019")
        T.truthy(Wealth.RecruitThresholdWP(5) > Wealth.RecruitThresholdWP(4), "monotonically progressive")

        -- Distress requires 2 consecutive cycles before departure
        local poor = {
            id = "grp_poor",
            memberActorIDs = { "m1", "m2", "m3" },
            resources = { food = 2, water = 2, medical = 0, ammo = 0, materials = 0, weapons = 0 },
            starvationHours = 30,
        }
        local d1 = Wealth.EvaluateGrowthDecision(poor, 3, { mutateEntity = true })
        T.equal(d1.action, "warn", "first distress cycle warns")
        T.equal(poor.shortageCycles, 1, "shortageCycles incremented to 1")
        local d2 = Wealth.EvaluateGrowthDecision(poor, 3, { mutateEntity = true })
        T.equal(d2.action, "depart", "second distress cycle triggers departure")

        -- Dirty-only OnPressureChanged notifications
        local transitions = 0
        local token = Wealth.OnPressureChanged(function()
            transitions = transitions + 1
        end)
        Wealth.EvaluateSnapshot("community", ent, { isCommunity = true, livingCount = 4 })
        Wealth.EvaluateSnapshot("community", ent, { isCommunity = true, livingCount = 4 })
        T.equal(transitions, 0, "no event fired when state unchanged")
        ent.resources.food = 1
        ent.starvationHours = 12
        Wealth.EvaluateSnapshot("community", ent, { isCommunity = true, livingCount = 4 })
        T.equal(transitions, 1, "event fires exactly once on pressure transition")
        Wealth.Unsubscribe(token)
    end)

    T.test("6-resource Upkeep, fortification decay, player immunity, and Raid medical stabilization", function()
        local _, _, SurvivorWorld = loadEconomyModules()
        local Upkeep = SurvivorWorld.ResourceUpkeep
        local Ops = SurvivorWorld.SettlementOps

        local playerComm = {
            id = "comm_player",
            owner = "player",
            population = 5,
            resources = { food = 10, water = 10, medical = 5, ammo = 5, materials = 5, weapons = 5 },
            lastUpkeepAt = 0,
        }
        local pTicked, pReason = Upkeep.TickCommunity(playerComm, 48)
        T.equal(pTicked, false, "player base exempt from upkeep")
        T.equal(pReason, "player_owned_exempt", "explicit player exempt reason")
        T.equal(playerComm.resources.food, 10, "player food untouched")

        local aiComm = {
            id = "comm_ai",
            population = 4,
            fortificationLevel = 0.60,
            resources = { food = 40, water = 40, medical = 12, ammo = 20, materials = 0, weapons = 10 },
            lastUpkeepAt = 0,
        }
        local okTick = Upkeep.TickCommunity(aiComm, 24)
        T.equal(okTick, true, "AI community ticks cleanly")
        T.truthy(aiComm.resources.food < 40 and aiComm.resources.medical < 12
            and aiComm.resources.ammo < 20 and aiComm.resources.weapons < 10,
            "all active resource buckets drain")
        T.truthy(aiComm.fortificationLevel < 0.60, "0 materials decays fortificationLevel")

        -- Raid medical stabilization prevents permanent defender casualties
        local raidTarget = {
            id = "comm_med_test",
            population = 4,
            fortificationLevel = 0.2,
            resources = { food = 40, water = 40, medical = 12, ammo = 20, materials = 20, weapons = 12 },
        }
        local report = assert(Ops.ResolveRaid({
            attacker = { id = "att_1", resources = { food = 0, water = 0, medical = 0, ammo = 0, materials = 0, weapons = 0 } },
            community = raidTarget,
            attackerPower = 95,
            defenderPower = 20,
            nowHours = 20,
        }))
        T.equal(report.outcome, "DECISIVE_RAID", "strong raiders win")
        T.truthy(report.stabilizedCasualties >= 1, "medical reserves stabilized raid casualties")
        T.truthy(report.medicalSpent >= 4, "4 medical spent per stabilized casualty")
        T.truthy(report.ammoSpent >= 1, "combat ammo spent in raid")
    end)

    T.test("ScopedWorldEvents O(1) revision cache, new effect specs, and unmount reset", function()
        local _, _, _, ScopedEvents = loadEconomyModules()
        local reg = ScopedEvents.NewRegistry()
        local r0 = reg:GetRevision()
        local agg0 = reg:AggregateEffects({ settlementID = "s1" }, 10)
        T.equal(agg0.effects.waterAvailabilityPressure, 0, "new waterAvailabilityPressure neutral")
        T.equal(agg0.effects.upkeepDrainMultiplier, 1, "new upkeepDrainMultiplier neutral")
        T.equal(agg0.effects.recruitmentMultiplier, 1, "new recruitmentMultiplier neutral")
        local agg0Repeat = reg:AggregateEffects({ settlementID = "s1" }, 10)
        T.equal(agg0, agg0Repeat, "O(1) cached table returned on same revision and window")

        reg:Register({
            eventID = "ev_drought_1",
            eventType = "drought",
            scope = "settlement",
            scopeID = "s1",
            startsAt = 10,
            endsAt = 34,
            effects = {
                waterAvailabilityPressure = 0.8,
                upkeepDrainMultiplier = 1.4,
                recruitmentMultiplier = 0.6,
            },
        })
        T.truthy(reg:GetRevision() > r0, "revision bumped on Register")
        local agg1 = reg:AggregateEffects({ settlementID = "s1" }, 20)
        T.equal(agg1.effects.waterAvailabilityPressure, 0.8, "active drought water pressure")
        T.equal(agg1.effects.upkeepDrainMultiplier, 1.4, "active drought upkeep mult")
        -- After endsAt (34), time-window boundary automatically invalidates without stale cache
        local aggAfter = reg:AggregateEffects({ settlementID = "s1" }, 40)
        T.equal(aggAfter.effects.waterAvailabilityPressure, 0, "expired event no longer active past endsAt")
    end)

    T.test("roleKitModifiers equips civilian-archetype guards + LoadoutMarketSenseBridge prosperity alignment", function()
        local Actors, LoadoutBridge = loadEconomyModules()
        -- Civilian farmer acting as factionRole = "guard" gets combat-viable gear while staying a farmer
        local armed = 0
        for i = 1, 20 do
            local plan = Actors.Archetypes:ResolvePlan("farmer", {
                identitySeed = "farmer_guard_" .. tostring(i),
                factionRole = "guard",
            })
            T.equal(plan.archetypeID, "farmer", "guard keeps civilian farmer archetype identity")
            if plan.rangedWeapon and plan.meleeWeapon then
                armed = armed + 1
            end
        end
        T.truthy(armed >= 14, "farmer with factionRole=guard gets combat-viable armament (" .. tostring(armed) .. "/20)")

        -- LoadoutMarketSenseBridge passes prosperity minTier/maxTier/craft into MarketSense.SampleItems
        local seenOpts = {}
        local prevMS = rawget(_G, "MarketSense")
        _G.MarketSense = {
            IsCatalogReady = function() return true end,
            GetCatalogRevision = function() return 10 end,
            GetPricingRevision = function() return 1 end,
            SampleItems = function(opts)
                seenOpts[#seenOpts + 1] = opts
                return {}
            end,
        }
        LoadoutBridge.InvalidateCache()
        local fakePool = {
            id = "melee.test_prosperity",
            kind = "melee",
            marketSense = { category = "Weapon", moddedOnly = true },
        }
        LoadoutBridge.GetModdedCandidates(fakePool, { prosperityBand = "destitute" })
        LoadoutBridge.GetModdedCandidates(fakePool, { prosperityBand = "opulent" })
        _G.MarketSense = prevMS
        LoadoutBridge.InvalidateCache()

        T.truthy(#seenOpts >= 2, "SampleItems queried for both prosperity bands")
        T.equal(seenOpts[1].maxTier, 2, "destitute narrows to maxTier=2")
        T.equal(seenOpts[1].craft[1], "Improvised", "destitute prefers Improvised craft")
        -- Second band starts after destitute's empty fallback query
        local opulentOpt = nil
        for i = 1, #seenOpts do
            if seenOpts[i].minTier == 3 and seenOpts[i].maxTier == 5 then
                opulentOpt = seenOpts[i]
                break
            end
        end
        T.truthy(opulentOpt ~= nil, "opulent requests Tier 3..5 gear")
    end)

    T.test("PopulationRegistry supports dynamic runtime resolvers without breaking serialization", function()
        local _, _, SurvivorWorld = loadEconomyModules()
        local PopReg = SurvivorWorld.PopulationRegistry
        local dynamicMax = 4
        local ok, reason = PopReg.Register("test.dynamic_caravan", {
            kind = "group",
            factionType = "settler",
            groupType = "DYN_CARAVAN",
            weight = 10,
            maxActiveGlobal = function() return dynamicMax end,
            maxPerSector = function() return dynamicMax >= 15 and 2 or 1 end,
            memberCount = function() return { min = 2, max = 4 } end,
        })
        T.equal(ok, true, "dynamic resolver entry registers cleanly: " .. tostring(reason))
        local e1 = PopReg.Get("test.dynamic_caravan")
        T.equal(e1.maxActiveGlobal, 4, "reads initial dynamic maxActiveGlobal")
        T.equal(e1.maxPerSector, 1, "reads initial dynamic maxPerSector")
        dynamicMax = 18
        local e2 = PopReg.Get("test.dynamic_caravan")
        T.equal(e2.maxActiveGlobal, 18, "reflects updated runtime value immediately")
        T.equal(e2.maxPerSector, 2, "reflects updated sector limit immediately")
        PopReg.Unregister("test.dynamic_caravan")
    end)
end)

return T.finish("world_survivors.world_economy_roster_pool")
