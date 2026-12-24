-- Domain test suite: Core PopulationRegistry, DestinationDirector,
-- TradeRegistry, BarterEval (hygiene, essentials protection, upgrade/need
-- scoring, squad upgrade recipient), and future-mod 1-file plug-in contract.

local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("world_survivors.population_director_and_trade_registry", function()
    T.test("builtin_population_entries_validate_and_future_mod_plugs_in_cleanly", function()
        T.addPackagePaths()
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local World = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local PopReg = World.PopulationRegistry
        local DestDir = World.DestinationDirector
        local TradeReg = Actors.TradeRegistry

        local okVal, issues = PopReg.ValidateAll(World.FactionProfiles)
        T.truthy(okVal, "built-in PopulationEntries validate against FactionProfiles: "
            .. table.concat(issues or {}, ", "))

        local diag = PopReg.GetDiagnostics(0)
        T.truthy(diag.totalEntries >= 4, "4 built-in Core population entries registered")
        T.truthy(diag.groupWeights.LOOTER and diag.groupWeights.SCAVENGER and diag.groupWeights.REFUGEE,
            "built-in group weights computed")

        -- Simulate a brand-new third-party mod plugging in 1 faction + 1 population
        -- entry + 1 destination scorer + 1 trade provider with zero Core/Hoomans edits.
        local okFP, fpReason = World.FactionProfiles.Register("testmod.patrol", {
            label = "Test Patrol",
            sourceMod = "TestMod",
            allowedRoles = { leader = true, scout = true },
            defaultRole = "scout",
            defaultArchetypeID = "general",
            roster = { "leader", "scout", "scout" },
            roleArchetypes = { leader = "guard.sidearm", scout = "scavenger" },
        })
        T.truthy(okFP, fpReason)

        local committedSeen = 0
        local okPop, popReason = PopReg.Register("testmod.patrol_squad", {
            label = "Test Patrol Squad",
            kind = "group",
            factionType = "testmod.patrol",
            groupType = "TEST_PATROL",
            sourceMod = "TestMod",
            weight = 25,
            memberCount = { min = 3, max = 3 },
            minWorldAgeDays = 2,
            minPlayerDistance = 250,
            startPresence = "abstract",
            allowPassiveScavenge = false,
            mobilityProfile = { settlementPreference = 30, speedTilesPerHour = 52 },
            onCommitted = function() committedSeen = committedSeen + 1 end,
        })
        T.truthy(okPop, popReason)

        -- Respects minWorldAgeDays = 2
        local earlyWeights = PopReg.ComputeWeights("group", { worldAgeHours = 12 })
        T.equal(earlyWeights.TEST_PATROL, nil, "world-age gate hides entry before minWorldAgeDays")
        local laterWeights = PopReg.ComputeWeights("group", { worldAgeHours = 72 })
        T.truthy((laterWeights.TEST_PATROL or 0) > 0, "entry activates after minWorldAgeDays")
        T.equal(PopReg.AllowsPassiveScavenge("TEST_PATROL"), false, "non-scavenge flag honored")
        T.equal(PopReg.AllowsPassiveScavenge("testmod.patrol"), false, "non-scavenge lookup by factionType honored")

        local okNotify = PopReg.NotifyCommitted("testmod.patrol_squad", { id = "g1" }, {}, {})
        T.truthy(okNotify and committedSeen == 1, "onCommitted callback invoked cleanly")

        -- Custom destination scorer scoped to TEST_PATROL
        DestDir.RegisterScorer("testmod.checkpoint_goal", {
            priority = 60,
            scope = { groupType = "TEST_PATROL" },
            score = function(ctx)
                return (ctx.location.tags and ctx.location.tags.MILITARY) and 150 or 0
            end,
        })
        local chosen, chooseReason, evals = DestDir.ChooseDestination({
            id = "grp_patrol_1",
            groupType = "TEST_PATROL",
            location = { id = "origin", x = 1000, y = 1000, z = 0 },
            visited = {},
        }, {
            worldAgeHours = 72,
            recordDiagnostics = true,
            candidates = {
                { id = "loc_house", type = "HOUSE", x = 1050, y = 1000, z = 0, danger = 5, tags = { SAFE = true }, resourcePotential = { food = 20 } },
                { id = "loc_mil", type = "CHECKPOINT", x = 1300, y = 1000, z = 0, danger = 10, tags = { MILITARY = true }, resourcePotential = { food = 5 } },
            },
        })
        T.equal(chooseReason, "selected", "DestinationDirector selected target")
        T.equal(chosen.id, "loc_mil", "scoped addon destination scorer steered patrol to MILITARY checkpoint")
        T.truthy(#evals == 2 and DestDir.GetLastEvaluation("grp_patrol_1").chosenID == "loc_mil",
            "zero-cost diagnostics snapshot captures evaluation")

        -- Custom priority TradeRegistry resolution
        TradeReg.Register("test.low_barter", {
            kind = "barter",
            priority = 50,
            matches = function() return true end,
            open = function() return true, "opened_barter" end,
        })
        TradeReg.Register("test.addon_fixer", {
            kind = "fixer",
            priority = 75,
            matches = function(ctx) return ctx and ctx.factionType == "testmod.patrol" end,
            open = function() return true, "opened_fixer" end,
        })
        TradeReg.Register("test.high_merchant", {
            kind = "merchant",
            priority = 100,
            matches = function(ctx) return ctx and ctx.role == "merchant" end,
            open = function() return true, "opened_merchant" end,
        })

        T.equal(TradeReg.DescribeActor({ role = "merchant", factionType = "testmod.patrol" }).providerID,
            "test.high_merchant", "priority 100 merchant wins")
        T.equal(TradeReg.DescribeActor({ role = "scout", factionType = "testmod.patrol" }).providerID,
            "test.addon_fixer", "priority 75 addon wins for its faction")
        T.equal(TradeReg.DescribeActor({ role = "civilian", factionType = "settler" }).providerID,
            "test.low_barter", "priority 50 generic barter handles everyone else")

        -- Clean up test registrations
        DestDir.UnregisterScorer("testmod.checkpoint_goal")
        PopReg.Unregister("testmod.patrol_squad")
        World.FactionProfiles.Unregister("testmod.patrol")
        TradeReg.Unregister("test.low_barter")
        TradeReg.Unregister("test.addon_fixer")
        TradeReg.Unregister("test.high_merchant")
    end)

    T.test("barter_eval_protects_essentials_scores_upgrades_and_selects_squad_recipient", function()
        T.addPackagePaths()
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Eval = Actors.BarterEval

        -- 1. Hygiene & condition rejections
        local okRotten, rReason = Eval.CheckHygieneAndCondition("Base.Cabbage", { rotten = true })
        T.falsy(okRotten, "rotten food refused")
        T.equal(rReason, "spoiled", "rotten reason")
        local okTainted = Eval.CheckHygieneAndCondition("Base.WaterBottle", { tainted = true })
        T.falsy(okTainted, "tainted water refused")
        local okBroken = Eval.CheckHygieneAndCondition("Base.Crowbar", { cond = 1, conditionMax = 15 })
        T.falsy(okBroken, "severely broken weapon refused")
        local okID = Eval.CheckHygieneAndCondition("Base.IDcard", {})
        T.falsy(okID, "corpse identity card never tradeable")

        -- 2. Surplus partitioning protects essentials (worn, weapon, matching ammo, radio, safety floor)
        local invItems = {
            { id = "shirt", fullType = "Base.Tshirt_DefaultTEXTURE_TINT", wornSlot = "Tshirt", stack = 1 },
            { id = "gun", fullType = "Base.Pistol", equippedSlot = "primary", stack = 1 },
            { id = "ammo", fullType = "Base.Bullets9mm", stack = 24 },
            { id = "radio", fullType = "Base.WalkieTalkie2", attachedSlot = "Walkie Belt Right", stack = 1 },
            { id = "bandages", fullType = "Base.Bandage", stack = 5 }, -- keep 2, 3 surplus
            { id = "water", fullType = "Base.WaterBottle", stack = 1 }, -- keep 1, 0 surplus
            { id = "loot_nails", fullType = "Base.NailsBox", stack = 2 }, -- 2 surplus
        }
        local surplus, protected = Eval.PartitionSurplus(invItems, { primaryAmmoType = "Base.Bullets9mm" })
        T.truthy(protected.shirt and protected.gun and protected.ammo and protected.radio and protected.water,
            "worn clothes, weapon, matching ammo, radio, and last water bottle protected")
        local bandageSurplus, nailsSurplus = 0, 0
        for _, s in ipairs(surplus) do
            if s.fullType == "Base.Bandage" then bandageSurplus = s.quantity end
            if s.fullType == "Base.NailsBox" then nailsSurplus = s.quantity end
        end
        T.equal(bandageSurplus, 3, "excess bandages above 2-bandage reserve are tradable surplus")
        T.equal(nailsSurplus, 2, "scavenged nails are tradable surplus")

        -- 3. Live need & upgrade scoring + no-arbitrage guarantee
        local actorState = {
            currentBagScore = 15,
            currentWeaponScore = 8,
            currentArmorScore = 0,
            freeCarryWeight = 5,
            needs = { bleeding = true, bandageCount = 0, hunger = 0.1, thirst = 0.1 },
        }
        local medOffer = Eval.EvaluateSurvivorOffer(actorState, "Base.Bandage", {}, { fallbackPrice = 20 })
        T.equal(medOffer.tier, "URGENT_NEED", "bleeding survivor marks bandage as URGENT_NEED")
        T.truthy(medOffer.unitPrice <= math.floor(medOffer.buyReferencePrice * Eval.NO_ARBITRAGE_RATIO),
            "no-arbitrage ceiling enforced even on urgent need")

        local bigBagOffer = Eval.EvaluateSurvivorOffer(actorState, "Base.Bag_ALICEpack", {
            maxWeight = 28, weightReduction = 85,
        }, { fallbackPrice = 100, itemWeight = 2.0 })
        T.equal(bigBagOffer.tier, "UPGRADE", "larger backpack marks as UPGRADE")
        T.truthy(bigBagOffer.isBagUpgrade, "flagged as bag upgrade")

        -- Overweight refusal when pack is full (unless it's a better bag!)
        local fullState = { currentBagScore = 15, freeCarryWeight = 0.2, needs = {} }
        local heavyRefused = Eval.EvaluateSurvivorOffer(fullState, "Base.Plank", {}, { fallbackPrice = 10, itemWeight = 3.0 })
        T.falsy(heavyRefused.accepted, "heavy item refused when pack is full")
        local bagAcceptedWhenFull = Eval.EvaluateSurvivorOffer(fullState, "Base.Bag_ALICEpack", {
            maxWeight = 28, weightReduction = 85,
        }, { fallbackPrice = 100, itemWeight = 2.0 })
        T.truthy(bagAcceptedWhenFull.accepted, "better bag still accepted even when current pack is full")

        -- 4. Shared squad/caravan gear-pooling recipient selection
        local members = {
            { id = "merchant", alive = true, currentBagScore = 40 },
            { id = "guard_1", alive = true, currentBagScore = 12 }, -- smallest pack -> biggest delta
            { id = "guard_2", alive = true, currentBagScore = 25 },
        }
        local winner, delta, kind = Eval.SelectBestSquadUpgradeRecipient(members, "Base.Bag_ALICEpack", {
            maxWeight = 28, weightReduction = 85,
        })
        T.truthy(winner and winner.id == "guard_1", "squad gear pooling routes bag upgrade to member with smallest pack")
        T.equal(kind, "bag", "upgrade kind identified as bag")
        T.truthy(delta > 20, "positive upgrade delta computed")
    end)

    T.test("self_registering_core_gossip_fresh_rumor_and_social_flavor_passthrough", function()
        T.addPackagePaths()
        local World = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local Gossip = require "PsychopatzCore/WorldKnowledge/PsychopatzGossip"
        local Flavor = require "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient"

        Gossip.ClearRecent()
        -- Built-in WorldEvents & SurvivalRumors auto-registered via SurvivorWorld / LoadoutBuiltins
        T.truthy(Gossip.GetTopic("world.house_alarm"), "built-in world.house_alarm gossip topic registered")
        T.truthy(Gossip.GetTopic("world.horde_shift"), "built-in world.horde_shift gossip topic registered")

        -- Third-party mod self-registers its own gossip topic + template in 1 call
        Gossip.RegisterTopic("testmod.convoy", { label = "Convoy", domain = "world", defaultSentiment = "neutral" })
        Gossip.RegisterTemplate({
            id = "testmod_convoy_1",
            event = "testmod.convoy",
            mod = "TestMod",
            arguments = { "place" },
            fallbackText = "Saw armored trucks passing {place}.",
            weight = 40,
        }, { override = true })

        -- Empty ring -> PickFreshRumor returns nil (no fake vague gossip!)
        T.equal(Gossip.PickFreshRumor({ groupKey = "grp_1", nowHours = 10 }), nil,
            "empty rumor ring returns nil instead of vague fallback")

        -- Emit grounded alarm + third-party rumor
        local rec1 = Gossip.Emit({
            event = "world.house_alarm",
            factID = "alarm_1",
            timestamp = 10,
            ttlHours = 12,
            args = { place = "3rd St" },
        })
        T.truthy(rec1 and string.find(rec1.text, "3rd St", 1, true), "alarm rumor rendered with place arg")

        local rec2 = Gossip.Emit({
            event = "testmod.convoy",
            factID = "convoy_1",
            timestamp = 11,
            ttlHours = 24,
            args = { place = "West Point" },
        })
        T.truthy(rec2 and string.find(rec2.text, "West Point", 1, true), "addon rumor rendered cleanly")

        -- PickFreshRumor returns newest unspoken rumor and suppresses repeats after MarkSpoken
        local pick1 = Gossip.PickFreshRumor({ groupKey = "grp_1", nowHours = 12, markSpoken = true })
        T.equal(pick1 and pick1.factID, "convoy_1", "newest unspoken rumor picked first")
        local pick2 = Gossip.PickFreshRumor({ groupKey = "grp_1", nowHours = 12, markSpoken = true })
        T.equal(pick2 and pick2.factID, "alarm_1", "second unspoken rumor picked next")
        local pick3 = Gossip.PickFreshRumor({ groupKey = "grp_1", nowHours = 12, markSpoken = true })
        T.equal(pick3, nil, "no rumor repeated for same group once spoken")

        -- TTL expiration suppresses stale rumors for another group too
        local pickExpired = Gossip.PickFreshRumor({ groupKey = "grp_2", nowHours = 100 })
        T.equal(pickExpired, nil, "expired rumors are never picked")

        -- SocialFlavorClient passes server-admitted semantic_speech beats without client family/speaker cooldown drops
        Flavor.Reset()
        local nowT = 10000
        getTimeInMillis = function() return nowT end
        local okA = Flavor.Enqueue({
            eventID = "sem_beat_1",
            speakerID = "npc_alpha",
            family = "world_house_alarm",
            lane = "beat",
            priority = 42,
            text = "Burglar alarm tripped!",
            source = { kind = "semantic_speech" },
        })
        Flavor.Pump(nowT)
        nowT = nowT + 4000
        local okB, reasonB = Flavor.Enqueue({
            eventID = "sem_beat_2",
            speakerID = "npc_alpha",
            family = "world_house_alarm",
            lane = "beat",
            priority = 42,
            text = "Siren finally cut out.",
            source = { kind = "semantic_speech" },
        })
        local deliveredB = Flavor.Pump(nowT)
        T.truthy(okA and okB and deliveredB, "server-admitted semantic_speech beats bypass duplicate client family/speaker cooldowns (got: " .. tostring(reasonB) .. ")")
        Gossip.ClearRecent()
    end)
end)

return T.finish("world_survivors.population_director_and_trade_registry")
