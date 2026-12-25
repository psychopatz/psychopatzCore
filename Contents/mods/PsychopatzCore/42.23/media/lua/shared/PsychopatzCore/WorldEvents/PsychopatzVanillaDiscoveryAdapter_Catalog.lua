-- Story catalog tables and spec resolvers for VanillaDiscoveryAdapter.
local Role = {}

local VEHICLE_STORY_SPECS = {
    RVSAmbulanceCrash = { semanticType = "discovery.vehicle_story.ambulance_crash", label = "ambulance crash", severity = 0.70, salience = 0.90, effects = { medicalDemand = 0.20, travelRisk = 0.15 } },
    RVSBanditRoad = { semanticType = "discovery.vehicle_story.bandit_road", label = "bandit road ambush", severity = 0.80, salience = 0.90, effects = { caravanRisk = 0.35, travelRisk = 0.35, hostileActivityMultiplier = 1.35 } },
    RVSPoliceBlockade = { semanticType = "discovery.vehicle_story.police_blockade", label = "police roadblock", severity = 0.65, salience = 0.85, effects = { travelRisk = 0.25, caravanRisk = 0.20 } },
    RVSPoliceBlockadeShooting = { semanticType = "discovery.vehicle_story.police_blockade", label = "police shootout blockade", severity = 0.80, salience = 0.90, effects = { travelRisk = 0.35, caravanRisk = 0.30, hostileActivityMultiplier = 1.25 } },
    RVSCrashHorde = { semanticType = "discovery.vehicle_story.crash_horde", label = "wrecked car surrounded by horde", severity = 0.75, salience = 0.85, effects = { travelRisk = 0.30, caravanRisk = 0.25 } },
    RVSBurntCar = { semanticType = "discovery.vehicle_story.burnt_vehicles", label = "burnt roadside wrecks", severity = 0.35, salience = 0.50 },
    RVSCarCrash = { semanticType = "discovery.vehicle_story.road_crash", label = "roadside car crash", severity = 0.45, salience = 0.60, effects = { travelRisk = 0.10 } },
    RVSCarCrashCorpse = { semanticType = "discovery.vehicle_story.road_crash", label = "fatal car crash", severity = 0.55, salience = 0.65, effects = { travelRisk = 0.10 } },
    RVSCarCrashDeer = { semanticType = "discovery.vehicle_story.road_crash", label = "animal-collision crash", severity = 0.45, salience = 0.60 },
    RVSFlippedCrash = { semanticType = "discovery.vehicle_story.road_crash", label = "overturned wreck", severity = 0.55, salience = 0.65, effects = { travelRisk = 0.15 } },
    RVSTrailerCrash = { semanticType = "discovery.vehicle_story.road_crash", label = "jackknifed trailer crash", severity = 0.55, salience = 0.70, effects = { travelRisk = 0.15 } },
    RVSChangingTire = { semanticType = "discovery.vehicle_story.road_breakdown", label = "abandoned roadside breakdown", severity = 0.35, salience = 0.55 },
    RVSConstructionSite = { semanticType = "discovery.vehicle_story.utility_worksite", label = "abandoned roadworks site", severity = 0.35, salience = 0.60 },
    RVSUtilityVehicle = { semanticType = "discovery.vehicle_story.utility_worksite", label = "utility truck on the road", severity = 0.35, salience = 0.60 },
    RVSRegionalProfessionVehicle = { semanticType = "discovery.vehicle_story.utility_worksite", label = "regional work vehicle", severity = 0.35, salience = 0.60 },
    RVSDeadEnd = { semanticType = "discovery.vehicle_story.road_blockage", label = "blocked dead-end pileup", severity = 0.60, salience = 0.75, effects = { travelRisk = 0.25, caravanRisk = 0.20 } },
    RVSPlonkies = { semanticType = "discovery.vehicle_story.supply_vehicle", label = "stranded supply van", severity = 0.35, salience = 0.65 },
    RVSAnimalOnRoad = { semanticType = "discovery.vehicle_story.road_livestock", label = "stray livestock on the road", severity = 0.30, salience = 0.55 },
    RVSAnimalTrailerOnRoad = { semanticType = "discovery.vehicle_story.road_livestock", label = "abandoned livestock trailer", severity = 0.35, salience = 0.65 },
    RVSHerdOnRoad = { semanticType = "discovery.vehicle_story.road_livestock", label = "wandering roadside herd", severity = 0.35, salience = 0.65 },
    RVSRichJerk = { semanticType = "discovery.vehicle_story.stranded_vehicle", label = "abandoned luxury car", severity = 0.25, salience = 0.45 },
    RVSRoadKill = { semanticType = "discovery.vehicle_story.roadkill", label = "roadkill carcass", severity = 0.20, salience = 0.40 },
    RVSRoadKillSmall = { semanticType = "discovery.vehicle_story.roadkill", label = "small roadkill carcass", severity = 0.15, salience = 0.35 },
}

local VEHICLE_NAME_ALIASES = {
    ["ambulance crash"] = "RVSAmbulanceCrash",
    ["bandits on road"] = "RVSBanditRoad",
    ["police blockade"] = "RVSPoliceBlockade",
    ["police blockade shooting"] = "RVSPoliceBlockadeShooting",
    ["crash horde"] = "RVSCrashHorde",
    ["burnt car"] = "RVSBurntCar",
    ["basic car crash"] = "RVSCarCrash",
    ["basic car crash corpse"] = "RVSCarCrashCorpse",
    ["car crash deer"] = "RVSCarCrashDeer",
    ["flipped crash"] = "RVSFlippedCrash",
    ["trailer crash"] = "RVSTrailerCrash",
    ["changing tire"] = "RVSChangingTire",
    ["construction site"] = "RVSConstructionSite",
    ["utility vehicle"] = "RVSUtilityVehicle",
    ["dead end"] = "RVSDeadEnd",
    ["plonkies"] = "RVSPlonkies",
    ["animal on road"] = "RVSAnimalOnRoad",
    ["livestock trailer on road"] = "RVSAnimalTrailerOnRoad",
    ["herd on road"] = "RVSHerdOnRoad",
    ["rich jerk"] = "RVSRichJerk",
    ["roadkill - large farm animal struck by vehicle"] = "RVSRoadKill",
    ["roadkill - small animal run over by vehicle"] = "RVSRoadKillSmall",
}

local ZONE_STORY_SPECS = {
    RZSMurderScene = { semanticType = "discovery.zone_story.murder_scene", label = "murder scene", severity = 0.60, salience = 0.80, effects = { travelRisk = 0.15 } },
    RZSSurvivalistCamp = { semanticType = "discovery.zone_story.survivalist_camp", label = "survivalist campsite", severity = 0.40, salience = 0.75 },
    RZSHunterCamp = { semanticType = "discovery.zone_story.hunter_camp", label = "hunter camp", severity = 0.40, salience = 0.70 },
    RZSTrapperCamp = { semanticType = "discovery.zone_story.hunter_camp", label = "trapper forest camp", severity = 0.35, salience = 0.65 },
    RZSCampsite = { semanticType = "discovery.zone_story.campsite", label = "abandoned campsite", severity = 0.30, salience = 0.55 },
    RZSForestCamp = { semanticType = "discovery.zone_story.campsite", label = "forest camp", severity = 0.30, salience = 0.55 },
    RZSVanCamp = { semanticType = "discovery.zone_story.campsite", label = "camped van site", severity = 0.35, salience = 0.60 },
    RZSOldFirepit = { semanticType = "discovery.zone_story.campsite", label = "old firepit camp", severity = 0.25, salience = 0.50 },
    RZSForestCampEaten = { semanticType = "discovery.zone_story.overrun_camp", label = "overrun forest camp", severity = 0.55, salience = 0.75, effects = { travelRisk = 0.15 } },
    RZSSadCamp = { semanticType = "discovery.zone_story.overrun_camp", label = "abandoned camp with corpses", severity = 0.50, salience = 0.70 },
    RZSBuryingCamp = { semanticType = "discovery.zone_story.grave_site", label = "shallow grave site", severity = 0.45, salience = 0.65 },
    RZSTragicPicnic = { semanticType = "discovery.zone_story.tragic_scene", label = "overrun picnic site", severity = 0.45, salience = 0.65 },
    RZSWaterPump = { semanticType = "discovery.zone_story.water_pump_site", label = "field water pump site", severity = 0.30, salience = 0.65 },
    RZSAttachedAnimal = { semanticType = "discovery.zone_story.animal_site", label = "tethered livestock", severity = 0.25, salience = 0.65 },
    RZSEscapedAnimal = { semanticType = "discovery.zone_story.animal_site", label = "stray livestock", severity = 0.25, salience = 0.60 },
    RZSEscapedHerd = { semanticType = "discovery.zone_story.animal_site", label = "escaped herd", severity = 0.30, salience = 0.70 },
    RZSOrphanedFawn = { semanticType = "discovery.zone_story.animal_site", label = "orphaned fawn", severity = 0.20, salience = 0.50 },
    RZSHogWild = { semanticType = "discovery.zone_story.animal_site", label = "wild hog site", severity = 0.30, salience = 0.55 },
    RZSBurntWreck = { semanticType = "discovery.zone_story.burnt_wreck", label = "burnt wreck", severity = 0.30, salience = 0.50 },
    RZSWasteDump = { semanticType = "discovery.zone_story.waste_dump", label = "dumped waste site", severity = 0.25, salience = 0.45 },
    RZSOccultActivity = { semanticType = "discovery.zone_story.occult_scene", label = "ritual site", severity = 0.45, salience = 0.70 },
    RZSCharcoalBurner = { semanticType = "discovery.zone_story.work_site", label = "charcoal burner camp", severity = 0.25, salience = 0.55 },
    RZSOldShelter = { semanticType = "discovery.zone_story.old_shelter", label = "old woodland shelter", severity = 0.30, salience = 0.60 },
    RZSHermitCamp = { semanticType = "discovery.zone_story.hermit_camp", label = "hermit shelter", severity = 0.30, salience = 0.60 },
    RZSBBQParty = { semanticType = "discovery.zone_story.party_scene", label = "abandoned backyard BBQ", severity = 0.25, salience = 0.50 },
    RZSBaseball = { semanticType = "discovery.zone_story.party_scene", label = "overrun baseball game", severity = 0.30, salience = 0.55 },
    RZSBeachParty = { semanticType = "discovery.zone_story.party_scene", label = "abandoned beach party", severity = 0.25, salience = 0.50 },
    RZSFishingTrip = { semanticType = "discovery.zone_story.campsite", label = "abandoned fishing trip", severity = 0.25, salience = 0.50 },
    RZSHillbillyHoedown = { semanticType = "discovery.zone_story.party_scene", label = "abandoned hoedown", severity = 0.25, salience = 0.50 },
    RZSMusicFest = { semanticType = "discovery.zone_story.party_scene", label = "abandoned music festival", severity = 0.35, salience = 0.65 },
    RZSMusicFestStage = { semanticType = "discovery.zone_story.party_scene", label = "abandoned festival stage", severity = 0.35, salience = 0.65 },
    RZSRockerParty = { semanticType = "discovery.zone_story.party_scene", label = "abandoned rock party", severity = 0.25, salience = 0.50 },
    RZSNastyMattress = { semanticType = "discovery.zone_story.waste_dump", label = "abandoned mattress camp", severity = 0.20, salience = 0.40 },
    RZSSexyTime = { semanticType = "discovery.zone_story.party_scene", label = "abandoned roadside tryst", severity = 0.20, salience = 0.45 },
    RZSDean = { semanticType = "discovery.zone_story.unique_landmark", label = "lone survivor site", severity = 0.35, salience = 0.60 },
    RZSDuke = { semanticType = "discovery.zone_story.unique_landmark", label = "lone survivor site", severity = 0.35, salience = 0.60 },
    RZSFrankHemingway = { semanticType = "discovery.zone_story.unique_landmark", label = "abandoned writer camp", severity = 0.35, salience = 0.60 },
    RZSKirstyKormick = { semanticType = "discovery.zone_story.unique_landmark", label = "abandoned traveler site", severity = 0.35, salience = 0.60 },
    RZSRangerSmith = { semanticType = "discovery.zone_story.unique_landmark", label = "fallen park ranger site", severity = 0.45, salience = 0.70 },
    RZSSirTwiggy = { semanticType = "discovery.zone_story.unique_landmark", label = "abandoned roadside scene", severity = 0.30, salience = 0.55 },
}

local ZONE_NAME_ALIASES = {
    ["murder scene"] = "RZSMurderScene",
    ["survivalist campsite"] = "RZSSurvivalistCamp",
    ["hunter forest camp"] = "RZSHunterCamp",
    ["trappers forest camp"] = "RZSTrapperCamp",
    ["campsite"] = "RZSCampsite",
    ["basic forest camp"] = "RZSForestCamp",
    ["van camp"] = "RZSVanCamp",
    ["old firepit"] = "RZSOldFirepit",
    ["forest camp eaten"] = "RZSForestCampEaten",
    ["sad campsite"] = "RZSSadCamp",
    ["burying camp"] = "RZSBuryingCamp",
    ["tragic picnic"] = "RZSTragicPicnic",
    ["water pump"] = "RZSWaterPump",
    ["attached animal"] = "RZSAttachedAnimal",
    ["escaped animal"] = "RZSEscapedAnimal",
    ["escaped herd"] = "RZSEscapedHerd",
    ["orphaned fawn"] = "RZSOrphanedFawn",
    ["hog wild"] = "RZSHogWild",
    ["burnt wreck"] = "RZSBurntWreck",
    ["waste dump"] = "RZSWasteDump",
    ["occult activity"] = "RZSOccultActivity",
    ["charcoal burner"] = "RZSCharcoalBurner",
    ["oldshelter"] = "RZSOldShelter",
    ["hermit campsite"] = "RZSHermitCamp",
    ["bbq party"] = "RZSBBQParty",
    ["baseball"] = "RZSBaseball",
    ["beach party"] = "RZSBeachParty",
    ["fishing trip"] = "RZSFishingTrip",
    ["hillbilly hoedown"] = "RZSHillbillyHoedown",
    ["music fest"] = "RZSMusicFest",
    ["music fest stage"] = "RZSMusicFestStage",
    ["rocker party"] = "RZSRockerParty",
    ["nasty mattress"] = "RZSNastyMattress",
    ["sexy time"] = "RZSSexyTime",
    ["ranger smith"] = "RZSRangerSmith",
}

local BUILDING_STORY_SPECS = {
    RBSafehouse = { semanticType = "discovery.building_scene.safehouse", label = "barricaded survivor safehouse", severity = 0.45, salience = 0.80 },
    RBGunstoreSiege = { semanticType = "discovery.building_scene.gunstore_siege", label = "sieged gunstore", severity = 0.70, salience = 0.85, effects = { travelRisk = 0.20 } },
    RBPoliceSiege = { semanticType = "discovery.building_scene.police_siege", label = "sieged police station", severity = 0.70, salience = 0.85, effects = { travelRisk = 0.20 } },
    RBSWATStation = { semanticType = "discovery.building_scene.police_siege", label = "overrun SWAT station", severity = 0.75, salience = 0.85, effects = { travelRisk = 0.25 } },
    RBClinic = { semanticType = "discovery.building_scene.clinic_medical", label = "abandoned medical clinic", severity = 0.50, salience = 0.75, effects = { medicalDemand = -0.10 } },
    RBBurnt = { semanticType = "discovery.building_scene.burnt_structure", label = "fire-gutted building", severity = 0.50, salience = 0.70 },
    RBBurntCorpse = { semanticType = "discovery.building_scene.burnt_structure", label = "burnt building with bodies", severity = 0.60, salience = 0.75 },
    RBBurntFireman = { semanticType = "discovery.building_scene.burnt_structure", label = "burnt building with fallen firefighters", severity = 0.60, salience = 0.75 },
    RBLooted = { semanticType = "discovery.building_scene.looted_structure", label = "ransacked building", severity = 0.35, salience = 0.60 },
    RBShopLooted = { semanticType = "discovery.building_scene.looted_structure", label = "looted storefront", severity = 0.35, salience = 0.60 },
    RBTrashed = { semanticType = "discovery.building_scene.looted_structure", label = "trashed interior", severity = 0.35, salience = 0.55 },
}

function Role.attach(Discovery)
    function Discovery.ResolveVehicleStorySpec(rawName)
        local text = tostring(rawName or "")
        if VEHICLE_STORY_SPECS[text] then return text, VEHICLE_STORY_SPECS[text] end
        local lower = string.lower(text)
        local canonical = VEHICLE_NAME_ALIASES[lower]
        if canonical and VEHICLE_STORY_SPECS[canonical] then return canonical, VEHICLE_STORY_SPECS[canonical] end
        if string.find(lower, "ambulance", 1, true) then return "RVSAmbulanceCrash", VEHICLE_STORY_SPECS.RVSAmbulanceCrash end
        if string.find(lower, "bandit", 1, true) then return "RVSBanditRoad", VEHICLE_STORY_SPECS.RVSBanditRoad end
        if string.find(lower, "police", 1, true) then return "RVSPoliceBlockade", VEHICLE_STORY_SPECS.RVSPoliceBlockade end
        return nil, {
            semanticType = "discovery.vehicle_story.road_scene",
            label = "road vehicle scene", severity = 0.40, salience = 0.55,
        }
    end

    function Discovery.ResolveZoneStorySpec(rawName)
        local text = tostring(rawName or "")
        if ZONE_STORY_SPECS[text] then return text, ZONE_STORY_SPECS[text] end
        local canonical = ZONE_NAME_ALIASES[string.lower(text)]
        if canonical and ZONE_STORY_SPECS[canonical] then return canonical, ZONE_STORY_SPECS[canonical] end
        if string.find(text, "Regional Profession Vehicle", 1, true) then return nil, nil end
        return nil, {
            semanticType = "discovery.zone_story.zone_scene",
            label = "outdoor story site", severity = 0.35, salience = 0.55,
        }
    end

    function Discovery.ResolveBuildingStorySpec(rawName)
        local text = tostring(rawName or "")
        if BUILDING_STORY_SPECS[text] then return text, BUILDING_STORY_SPECS[text] end
        local lower = string.lower(text)
        if string.find(lower, "safehouse", 1, true) then return "RBSafehouse", BUILDING_STORY_SPECS.RBSafehouse end
        if string.find(lower, "gunstore", 1, true) then return "RBGunstoreSiege", BUILDING_STORY_SPECS.RBGunstoreSiege end
        if string.find(lower, "police", 1, true) or string.find(lower, "swat", 1, true) then
            return "RBPoliceSiege", BUILDING_STORY_SPECS.RBPoliceSiege
        end
        if string.find(lower, "burnt", 1, true) then return "RBBurnt", BUILDING_STORY_SPECS.RBBurnt end
        if string.find(lower, "looted", 1, true) or string.find(lower, "trashed", 1, true) then
            return "RBLooted", BUILDING_STORY_SPECS.RBLooted
        end
        return nil, {
            semanticType = "discovery.building_scene.survivor_traces",
            label = "abandoned building scene", severity = 0.30, salience = 0.50,
        }
    end
end

return Role
