-- Domain test suite: unified loadout pools, resolver, MarketSense safety bridge,
-- faction/role/archetype decoupling, wild-only world-age buckets, Core weather
-- dressing + thermal protection, and 200-spawn balance distribution audit.

local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function hasFullType(items, target)
    for i = 1, #(items or {}) do
        local it = items[i]
        if type(it) == "table" and (it.fullType == target or it.type == target) then
            return it
        end
    end
    return nil
end

local function makeMockScriptItem(spec)
    return {
        getTypeString = function() return spec.typeString or "Normal" end,
        isRanged = function() return spec.isRanged == true end,
        getMaxDamage = function() return spec.maxDamage or 0 end,
        getAmmoType = function() return spec.ammoType end,
        getMagazineType = function() return spec.magazineType end,
        getMaxAmmo = function() return spec.maxAmmo or 12 end,
        getProjectileCount = function() return spec.projectileCount or 1 end,
        isTwoHandWeapon = function() return spec.twoHanded == true end,
        isRequiresEquippedBothHands = function() return spec.twoHanded == true end,
        getSwingAnim = function() return spec.swingAnim or "Handgun" end,
        getConditionMax = function() return spec.conditionMax or 10 end,
        getCapacity = function() return spec.capacity or 0 end,
        getInsulation = function() return spec.insulation or 0 end,
        getWaterResistance = function() return spec.waterRes or 0 end,
        getBiteDefense = function() return spec.biteDefense or 0 end,
        getScratchDefense = function() return spec.scratchDefense or 0 end,
        getBodyLocation = function() return spec.bodyLocation end,
        isUseSelf = function() return spec.useSelf == true end,
    }
end

T.suite("actors.unified_loadout_factions_weather", function()
    T.test("builtin_validation_and_decoupling_guard", function()
        T.addPackagePaths()
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local World = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"

        local poolsOk, poolIssues = Actors.LoadoutPools.ValidateAll()
        T.truthy(poolsOk, "built-in LoadoutPools must validate cleanly: " .. table.concat(poolIssues or {}, ", "))

        local archOk, archIssues = Actors.Archetypes:ValidateAll()
        T.truthy(archOk, "built-in Archetypes must validate cleanly: " .. table.concat(archIssues or {}, ", "))

        local rosterOk, rosterIssues = World.FactionProfiles.ValidateRosters(Actors.Archetypes)
        T.truthy(rosterOk, "built-in FactionProfiles rosters must resolve to real Actor Archetypes: "
            .. table.concat(rosterIssues or {}, ", "))

        -- Verify hard decoupling: faction IDs are never registered as Actor Archetypes.
        for _, fID in ipairs({ "settler", "looter", "refugee" }) do
            T.truthy(World.FactionProfiles.Exists(fID), "faction profile registered: " .. fID)
            T.falsy(Actors.Archetypes:Has(fID), "faction ID must not exist as an actor archetype: " .. fID)
        end
    end)

    T.test("settlement_and_group_spawns_are_armed_diverse_and_nested_in_bag", function()
        T.addPackagePaths()
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local World = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"

        Actors.LoadoutConfig.SetTestOverrides({
            NPCMeleeWeaponSpawnChance = 70,
            NPCRangedWeaponSpawnChance = 20,
            UseModdedNPCLoadouts = false,
        })

        local worldReg = World.NewRegistry({ worldSeed = 777123 })
        local actorReg = Actors.NewRegistry()

        local commPlan, commErr = World.Generation.BuildCommunityPlan({
            worldSeed = 777123,
            sectorID = "psector_0_0",
            serial = 1,
            locationID = "loc_settler_1",
            location = { x = 10000, y = 10000, z = 0 },
            factionArchetypeID = "settler",
            initialPopulation = 7,
            createdAt = 24,
        })
        T.truthy(commPlan, commErr)
        T.equal(#commPlan.memberArchetypeIDs, 7, "settlement plan resolves 7 actor archetype IDs")
        T.equal(commPlan.memberRoles[1], "leader", "seat 1 is leader")
        T.equal(commPlan.memberRoles[2], "trader", "seat 2 is trader")
        T.equal(commPlan.memberRoles[3], "guard", "seat 3 is guard")
        T.equal(commPlan.memberRoles[4], "medic", "seat 4 is medic")

        local community, commitErr = World.Bootstrap.CommitCommunityPlan(worldReg, commPlan, actorReg)
        T.truthy(community, commitErr)

        local armedCount = 0
        local nestedInBagCount = 0
        local distinctArchetypes = {}
        local distinctCount = 0

        for _, actorID in ipairs(commPlan.memberActorIDs) do
            local actor = actorReg:Get(actorID)
            T.truthy(actor, "actor created: " .. actorID)
            T.truthy(actor.identity.archetypeID ~= "settler",
                "settlement actor must never carry faction ID 'settler' as archetypeID")
            if not distinctArchetypes[actor.identity.archetypeID] then
                distinctArchetypes[actor.identity.archetypeID] = true
                distinctCount = distinctCount + 1
            end
            local ledger = Actors.Inventory.Decode(actor.personalInventory)
            T.truthy(ledger, "actor personalInventory decodes cleanly")
            T.equal(actor.personalInventory.mode, "SEED_ONLY",
                "fresh settlement actor persists compactly in SEED_ONLY")
            if ledger.equipment.equipped.primary ~= nil then
                armedCount = armedCount + 1
            end
            for _, entry in ipairs(ledger:List()) do
                if entry.containerId ~= nil then
                    nestedInBagCount = nestedInBagCount + 1
                end
            end
        end

        T.truthy(distinctCount >= 4, "settlement spawns diverse actor archetypes (got " .. tostring(distinctCount) .. ")")
        T.truthy(armedCount >= 5, "settlement residents spawn armed (got " .. tostring(armedCount) .. "/7)")
        T.truthy(nestedInBagCount >= 7, "supplies and ammo nest inside bags via containerId")

        Actors.LoadoutConfig.ResetTestOverrides()
    end)

    T.test("preset_extends_slot_overrides_false_removal_and_trait_grants", function()
        T.addPackagePaths()
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Pools = Actors.LoadoutPools
        local Traits = require "PsychopatzCore/Actors/PsychopatzActorTraits"

        Actors.LoadoutConfig.SetTestOverrides({
            NPCMeleeWeaponSpawnChance = 70,
            NPCRangedWeaponSpawnChance = 20,
            UseModdedNPCLoadouts = false,
        })

        local okReg, regReason = Actors.Archetypes:Register({
            id = "test.park_ranger",
            extends = "general",
            label = "Park Ranger",
            sourceMod = "TestAddon",
            tags = { "ranger", "combat" },
            skills = { Aiming = { min = 4, max = 6 } },
            loadout = {
                kit = {
                    bag = { pool = "bag.tactical" },
                    rangedWeapon = { pool = "ranged.rifle", chance = { base = "sandbox", mult = 2.0, add = 40, min = 100 } },
                    radio = false, -- cleanly remove inherited radio
                },
            },
        })
        T.truthy(okReg, regReason)

        -- Custom mod trait with `effects.loadout`
        Traits.Register({
            id = "test_journaler",
            label = "Journaler",
            source = "test",
            effects = {
                loadout = {
                    grants = {
                        { slot = "journal_book", item = "Base.Notebook", preferredContainer = "bag", chance = 100 },
                    },
                },
            },
        }, { override = true })

        -- Scoped override replacing bandage & food for ranger tag
        Pools.RegisterOverride("test.ranger_rations", {
            priority = 60,
            scope = { tag = "ranger" },
            kit = {
                medical = { item = "Base.AlcoholBandage", stack = 3, preferredContainer = "bag", chance = 100 },
                food = { item = "Base.TinnedBeans", stack = 2, preferredContainer = "bag", chance = 100 },
            },
        })

        local plan, err = Actors.Archetypes:ResolvePlan("test.park_ranger", {
            identitySeed = "ranger-seed-1",
            traits = { "smoker", "test_journaler" },
            trace = true,
        })
        T.truthy(plan, err)
        T.falsy(hasFullType(plan.starterItems, "Base.WalkieTalkie2"), "radio = false suppresses inherited radio")
        local med = hasFullType(plan.starterItems, "Base.AlcoholBandage")
        T.truthy(med and med.stack == 3 and med.containerId == plan.bagItemID,
            "scoped override replaces bandage slot and nests inside bag")
        local food = hasFullType(plan.starterItems, "Base.TinnedBeans")
        T.truthy(food and food.stack == 2, "scoped override replaces food slot")
        T.truthy(hasFullType(plan.starterItems, "Base.CigarettesSingle"), "vanilla smoker trait kit applied")
        T.truthy(hasFullType(plan.starterItems, "Base.Notebook"), "custom trait effects.loadout grant applied")
        T.truthy(plan.trace and #plan.trace.overridesApplied >= 1, "opt-in trace records applied overrides")

        -- Zero sandbox ranged chance is respected by relative curves (respectZero = true).
        Actors.LoadoutConfig.SetTestOverrides({
            NPCMeleeWeaponSpawnChance = 100,
            NPCRangedWeaponSpawnChance = 0,
            UseModdedNPCLoadouts = false,
        })
        local noGunPlan = Actors.Archetypes:ResolvePlan("test.park_ranger", {
            identitySeed = "ranger-no-guns",
        })
        T.falsy(noGunPlan.rangedWeapon, "0% sandbox ranged chance respected even with mult/add/min curve")
        T.truthy(noGunPlan.meleeWeapon, "100% sandbox melee chance still equips melee weapon")

        Pools.UnregisterOverride("test.ranger_rations")
        Actors.LoadoutConfig.ResetTestOverrides()
    end)

    T.test("wild_only_world_age_buckets_and_player_owned_immunity", function()
        T.addPackagePaths()
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

        Actors.LoadoutConfig.SetTestOverrides({
            NPCMeleeWeaponSpawnChance = 100,
            NPCRangedWeaponSpawnChance = 0,
            UseModdedNPCLoadouts = false,
        })

        -- Wild actor on Day 1 (early) vs Day 90 (late)
        local wildEarly = Actors.Archetypes:ResolvePlan("general", {
            identitySeed = "age-test-seed",
            worldAgeHours = 12,
        })
        local wildLate = Actors.Archetypes:ResolvePlan("general", {
            identitySeed = "age-test-seed",
            worldAgeHours = 90 * 24,
        })
        T.equal(wildEarly.worldAgeBucket, "early", "day 0.5 is early bucket")
        T.equal(wildLate.worldAgeBucket, "late", "day 90 is late bucket")
        T.truthy(wildLate.primaryWeapon and wildLate.primaryWeapon.cond ~= nil
            and wildLate.primaryWeapon.cond <= 8,
            "late wild weapon receives weathered integer condition")

        -- Player-owned companion / starting companion / unique NPC bypasses world-age decay completely
        local playerOwned = Actors.Archetypes:ResolvePlan("general", {
            identitySeed = "age-test-seed",
            worldAgeHours = 90 * 24,
            isPlayerOwned = true,
            trace = true,
        })
        local startingComp = Actors.Archetypes:ResolvePlan("general", {
            identitySeed = "age-test-seed",
            worldAgeHours = 90 * 24,
            generation = { source = "starting_companion_trait" },
        })
        T.equal(playerOwned.worldAgeBucket, nil, "player-owned actor bypasses world-age bucket")
        T.equal(playerOwned.trace.worldAgeBucket, "bypassed_player_owned", "trace records player-owned bypass")
        T.equal(playerOwned.primaryWeapon.cond, nil, "player-owned weapon keeps clean full condition")
        T.equal(startingComp.worldAgeBucket, nil, "starting companion bypasses world-age bucket")

        Actors.LoadoutConfig.ResetTestOverrides()
    end)

    T.test("marketsense_modded_safety_gates_opt_out_and_blacklist", function()
        T.addPackagePaths()
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Bridge = Actors.LoadoutMarketSenseBridge
        local Pools = Actors.LoadoutPools

        local prevSM = _G.getScriptManager
        local prevMS = _G.MarketSense

        local mockItems = {
            ["ModGun.GoodPistol"] = makeMockScriptItem({
                typeString = "Weapon", isRanged = true, maxDamage = 1.2,
                ammoType = "ModGun.Good9mm", magazineType = "ModGun.GoodMag",
                maxAmmo = 15, twoHanded = false,
            }),
            ["ModGun.Good9mm"] = makeMockScriptItem({ typeString = "Normal" }),
            ["ModGun.GoodMag"] = makeMockScriptItem({ typeString = "Normal" }),
            ["ModGun.BrokenNoAmmoGun"] = makeMockScriptItem({
                typeString = "Weapon", isRanged = true, maxDamage = 1.5,
                ammoType = "ModGun.MissingAmmo", twoHanded = false,
            }),
            ["ModGun.RPGExplosive"] = makeMockScriptItem({
                typeString = "Weapon", isRanged = true, maxDamage = 9.0,
                ammoType = "ModGun.Good9mm", twoHanded = false,
            }),
        }

        _G.getScriptManager = function()
            return {
                FindItem = function(_, ft) return mockItems[ft] end,
                getItem = function(_, ft) return mockItems[ft] end,
            }
        end

        local catalogReady = true
        _G.MarketSense = {
            IsCatalogReady = function() return catalogReady end,
            GetCatalogRevision = function() return 7 end,
            GetPolicyRevision = function() return 2 end,
            SampleItems = function()
                return {
                    { fullType = "ModGun.GoodPistol", sourceModId = "GoodGunPack", category = "Weapon", subcategory = "Weapon.Firearm", tags = { "Firearm" }, expandedTags = { "Firearm", "Rarity.Uncommon" } },
                    { fullType = "ModGun.BrokenNoAmmoGun", sourceModId = "GoodGunPack", category = "Weapon", subcategory = "Weapon.Firearm", tags = { "Firearm" }, expandedTags = { "Firearm" } },
                    { fullType = "ModGun.RPGExplosive", sourceModId = "GoodGunPack", category = "Weapon", subcategory = "Weapon.Firearm", tags = { "Firearm", "WeaponExplosive" }, expandedTags = { "Firearm", "WeaponExplosive" } },
                }
            end,
        }

        -- 1. Enabled at 100% mix: only ModGun.GoodPistol survives gates, and ammo + magazine are auto-granted.
        Actors.LoadoutConfig.SetTestOverrides({
            NPCMeleeWeaponSpawnChance = 0,
            NPCRangedWeaponSpawnChance = 100,
            UseModdedNPCLoadouts = true,
            ModdedNPCLoadoutMixPercent = 100,
        })
        Bridge.InvalidateCache()
        local pool = Pools.PeekPool("ranged.sidearm")
        local cands = Bridge.GetModdedCandidates(pool)
        T.equal(#cands, 1, "only valid non-explosive gun with existing ammo passes MarketSense bridge")
        T.equal(cands[1].fullType, "ModGun.GoodPistol", "valid modded pistol admitted")
        T.equal(#cands[1].grants, 2, "valid modded pistol auto-synthesizes ammo + magazine grants")

        local moddedPlan = Actors.Archetypes:ResolvePlan("general", { identitySeed = "ms-modded-1" })
        T.equal(moddedPlan.equipment.primaryFullType, "ModGun.GoodPistol", "modded pistol equipped")
        T.truthy(hasFullType(moddedPlan.starterItems, "ModGun.Good9mm"), "auto-derived modded ammo placed in loadout")
        T.truthy(hasFullType(moddedPlan.starterItems, "ModGun.GoodMag"), "auto-derived modded magazine placed in loadout")

        -- 2. Sandbox opt-out (`UseModdedNPCLoadouts = false`) cleanly reverts to curated vanilla pools.
        Actors.LoadoutConfig.SetTestOverrides({
            NPCMeleeWeaponSpawnChance = 0,
            NPCRangedWeaponSpawnChance = 100,
            UseModdedNPCLoadouts = false,
            ModdedNPCLoadoutMixPercent = 100,
        })
        local optOutPlan = Actors.Archetypes:ResolvePlan("general", { identitySeed = "ms-modded-1" })
        T.truthy(optOutPlan.equipment.primaryFullType ~= "ModGun.GoodPistol",
            "UseModdedNPCLoadouts = false disables modded weapon sampling")

        -- 3. Cold-start non-blocking fallback (`IsCatalogReady() == false`).
        Actors.LoadoutConfig.SetTestOverrides({
            NPCMeleeWeaponSpawnChance = 0,
            NPCRangedWeaponSpawnChance = 100,
            UseModdedNPCLoadouts = true,
            ModdedNPCLoadoutMixPercent = 100,
        })
        catalogReady = false
        local coldCands, coldReason = Bridge.GetModdedCandidates(pool)
        T.equal(#coldCands, 0, "cold MarketSense catalog falls back cleanly without blocking")
        T.equal(coldReason, "marketsense_unavailable_or_cold", "cold fallback reason reported")

        -- 4. Mod blacklist rejects items from blacklisted mod without Economy Studio edits.
        catalogReady = true
        Pools.BlacklistMod("GoodGunPack")
        local blCands = Bridge.GetModdedCandidates(pool)
        T.equal(#blCands, 0, "BlacklistMod blocks modded weapons from NPC pools")
        Pools.UnblacklistMod("GoodGunPack")

        Bridge.InvalidateCache()
        _G.getScriptManager = prevSM
        _G.MarketSense = prevMS
        Actors.LoadoutConfig.ResetTestOverrides()
    end)

    T.test("core_weather_dressing_thermal_protection_and_portrait_overlays", function()
        T.addPackagePaths()
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Weather = Actors.WeatherDressing
        local Presentation = Actors.Presentation

        local prevSM = _G.getScriptManager
        local clothingScripts = {
            ["Base.Tshirt_DefaultTEXTURE_TINT"] = makeMockScriptItem({ bodyLocation = "Tshirt", insulation = 0.15, waterRes = 0.05 }),
            ["Base.Trousers_Denim"] = makeMockScriptItem({ bodyLocation = "Pants", insulation = 0.35, waterRes = 0.15 }),
            ["Base.Shoes_Random"] = makeMockScriptItem({ bodyLocation = "Shoes", insulation = 0.25, waterRes = 0.20 }),
            ["Base.Jacket_Padded"] = makeMockScriptItem({ bodyLocation = "Jacket", insulation = 0.95, waterRes = 0.55 }),
            ["Base.Jacket_PaddedDOWN"] = makeMockScriptItem({ bodyLocation = "Jacket", insulation = 0.95, waterRes = 0.55 }),
            ["Base.Hat_Beany"] = makeMockScriptItem({ bodyLocation = "Hat", insulation = 0.75, waterRes = 0.20 }),
            ["Base.Hat_WinterHat"] = makeMockScriptItem({ bodyLocation = "Hat", insulation = 0.85, waterRes = 0.25 }),
            ["Base.Gloves_LeatherGloves"] = makeMockScriptItem({ bodyLocation = "Hands", insulation = 0.70, waterRes = 0.35 }),
            ["Base.Scarf_White"] = makeMockScriptItem({ bodyLocation = "Scarf", insulation = 0.80, waterRes = 0.15 }),
            ["Base.PonchoGreen"] = makeMockScriptItem({ bodyLocation = "Jacket", insulation = 0.25, waterRes = 0.95 }),
            ["Base.PonchoYellow"] = makeMockScriptItem({ bodyLocation = "Jacket", insulation = 0.25, waterRes = 0.95 }),
            ["Base.Jacket_CoatArmy"] = makeMockScriptItem({ bodyLocation = "Jacket", insulation = 0.65, waterRes = 0.70 }),
        }
        _G.getScriptManager = function()
            return {
                FindItem = function(_, ft) return clothingScripts[ft] end,
                getItem = function(_, ft) return clothingScripts[ft] end,
            }
        end

        Weather.Reset()
        local band = Weather.SampleWeather(1000, { tempC = 14, rain = 0, isBlizzard = true })
        T.equal(band, "COLD", "blizzard forces COLD weather band directly")

        local lightWear = {
            Tshirt = "Base.Tshirt_DefaultTEXTURE_TINT",
            Pants = "Base.Trousers_Denim",
            Shoes = "Base.Shoes_Random",
        }
        local lightProt = Weather.ComputeProtection(lightWear, nil)
        local coldOverlay = Weather.ResolveOverlay({ actorId = "w1", identitySeed = 11, archetypeID = "general" }, "COLD")
        T.truthy(coldOverlay and #(coldOverlay.addItems or {}) >= 2, "cold overlay resolves winter kit")
        local warmProt = Weather.ComputeProtection(lightWear, coldOverlay)
        T.truthy(warmProt.insulation > lightProt.insulation + 0.30,
            "winter weather overlay significantly boosts real insulation ("
                .. tostring(lightProt.insulation) .. " -> " .. tostring(warmProt.insulation) .. ")")

        local rainOverlay = Weather.ResolveOverlay({ actorId = "w2", identitySeed = 12, archetypeID = "general" }, "RAIN")
        local rainProt = Weather.ComputeProtection(lightWear, rainOverlay)
        T.truthy(rainProt.waterRes > lightProt.waterRes + 0.20,
            "rain weather overlay significantly boosts real water resistance")

        -- Non-owned portrait automatically reflects active weather band; player-owned does not.
        local reg = Actors.NewRegistry()
        local wildActor = reg:Create({ actorId = "npc:weather:wild", identitySeed = "w-wild", archetypeID = "general" })
        local wildPortrait = Presentation.BuildPortrait(wildActor, { weatherBand = "COLD", exposure = "outdoors" })
        T.truthy(wildPortrait.equipment.worn.Jacket ~= nil,
            "outdoor non-owned portrait wears ephemeral winter jacket in COLD band")
        local ownedPortrait = Presentation.BuildPortrait(wildActor, {
            weatherBand = "COLD", exposure = "outdoors", isPlayerOwned = true,
        })
        T.equal(ownedPortrait.equipment.worn.Jacket, nil,
            "player-owned portrait never injects ephemeral weather gear")

        Weather.Reset()
        _G.getScriptManager = prevSM
    end)

    T.test("balance_distribution_audit_200_spawns", function()
        T.addPackagePaths()
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local World = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"

        Actors.LoadoutConfig.SetTestOverrides({
            NPCMeleeWeaponSpawnChance = 70,
            NPCRangedWeaponSpawnChance = 20,
            UseModdedNPCLoadouts = false,
        })

        local stats = {}
        for _, fType in ipairs({ "settler", "looter", "refugee" }) do
            local s = { total = 0, armed = 0, melee = 0, ranged = 0, mixed = 0, bagNested = 0 }
            for i = 1, 60 do
                local seat = ((i - 1) % 7) + 1
                local role, archID = World.FactionProfiles.ResolveMemberRoleAndArchetype(fType, seat, 1000 + i)
                local prof = World.FactionProfiles.Get(fType)
                local plan = Actors.Archetypes:ResolvePlan(archID, {
                    identitySeed = fType .. ":" .. tostring(i),
                    factionType = fType,
                    factionRole = role,
                    factionKitModifiers = prof and prof.kitModifiers or nil,
                    worldAgeHours = (i % 3) * 35 * 24,
                })
                T.truthy(plan, "audit resolve succeeded")
                s.total = s.total + 1
                if plan.primaryWeapon then
                    s.armed = s.armed + 1
                    if plan.weaponMode == "mixed" then s.mixed = s.mixed + 1
                    elseif plan.weaponMode == "ranged" then s.ranged = s.ranged + 1
                    else s.melee = s.melee + 1 end
                end
                for _, item in ipairs(plan.starterItems or {}) do
                    if item.containerId ~= nil then
                        s.bagNested = s.bagNested + 1
                        break
                    end
                end
            end
            stats[fType] = s
        end

        T.truthy(stats.settler.armed >= 40, "settlers are reliably armed (" .. tostring(stats.settler.armed) .. "/60)")
        T.truthy(stats.looter.armed >= 52, "looters are heavily armed (" .. tostring(stats.looter.armed) .. "/60)")
        T.truthy((stats.looter.ranged + stats.looter.mixed) > (stats.refugee.ranged + stats.refugee.mixed),
            "looters carry firearms more often than refugees")
        T.equal(stats.settler.bagNested, 60, "every settler nests supplies inside their bag")

        -- Dedicated guards spawn with both higher ranged & melee rates than general civilians.
        local guardBoth = 0
        for i = 1, 20 do
            local gPlan = Actors.Archetypes:ResolvePlan("guard.shotgun", { identitySeed = "guard-audit:" .. tostring(i) })
            if gPlan.rangedWeapon and gPlan.meleeWeapon then guardBoth = guardBoth + 1 end
        end
        T.truthy(guardBoth >= 14, "guards frequently carry both firearm and backup melee (" .. tostring(guardBoth) .. "/20)")

        Actors.LoadoutConfig.ResetTestOverrides()
    end)
end)

return T.finish("actors.unified_loadout_factions_weather")
