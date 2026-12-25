-- Room and vehicle scene observation classifiers for VanillaDiscoveryAdapter.
local Role = {}

function Role.attach(Discovery)
    local I = Discovery.Internal

    function Discovery.ClassifyRoomObservation(obs)
        if type(obs) ~= "table" then return nil end
        local room = string.lower(tostring(obs.roomName or ""))
        local barricades = tonumber(obs.barricadeCount) or 0
        local burnt = tonumber(obs.burntTileCount) or 0
        local bodies = tonumber(obs.deadBodyCount) or 0
        local weaponBags = tonumber(obs.weaponBagCount) or 0
        local medBags = tonumber(obs.medBagCount) or 0
        local survivorBags = tonumber(obs.survivorBagCount) or 0
        local rats = tonumber(obs.ratCount) or 0
        local bandits = tonumber(obs.banditCount) or 0
        local police = tonumber(obs.policeCount) or 0
        local smashed = tonumber(obs.smashedWindowCount) or 0
        local suicideClues = obs.hasSuicideClues == true
        local zombiesEating = obs.hasZombiesEating == true

        if string.find(room, "gunstore", 1, true) and (barricades > 0 or weaponBags > 0 or bodies >= 2) then
            return "discovery.building_scene.gunstore_siege", "sieged gunstore", 0.70, { travelRisk = 0.20 }
        elseif (string.find(room, "police", 1, true) or string.find(room, "armory", 1, true))
            and (barricades > 0 or bodies >= 2 or police >= 2)
        then
            return "discovery.building_scene.police_siege", "sieged police station", 0.70, { travelRisk = 0.20 }
        elseif string.find(room, "clinic", 1, true) or string.find(room, "doctor", 1, true) then
            if medBags > 0 or bodies >= 1 or barricades > 0 then
                return "discovery.building_scene.clinic_medical", "abandoned medical clinic scene", 0.50, { medicalDemand = -0.10 }
            end
        end

        if burnt >= 4 then return "discovery.building_scene.burnt_structure", "fire-gutted building", 0.50, nil end
        if barricades >= 2 and (survivorBags > 0 or weaponBags > 0) then
            return "discovery.building_scene.safehouse", "barricaded survivor safehouse", 0.45, nil
        end
        if bandits >= 2 and bodies >= 1 then
            return "discovery.dead_survivor.bandit_raid", "bandit-raided house", 0.75, { caravanRisk = 0.25, travelRisk = 0.25 }
        end
        if police >= 2 and bodies >= 1 then
            return "discovery.dead_survivor.police_incident", "police response scene at house", 0.55, nil
        end
        if suicideClues and bodies >= 1 then
            return "discovery.dead_survivor.suicide_pact", "grim survivor death scene", 0.50, nil
        end
        if zombiesEating and bodies >= 1 then
            return "discovery.dead_survivor.zombies_eating", "zombies feeding on survivors indoors", 0.65, { travelRisk = 0.15 }
        end
        if rats >= 3 then return "discovery.dead_survivor.rat_infestation", "rat-infested interior", 0.40, nil end
        if smashed >= 2 and bodies == 0 then
            return "discovery.building_scene.looted_structure", "ransacked building", 0.35, nil
        end
        if bodies >= 2 then return "discovery.dead_survivor.corpse_scene", "scene with fallen survivors", 0.55, nil end
        return nil
    end

    function Discovery.InspectRoomObservation(obs, opts)
        if not I.allowed(opts) then return nil, "server_authority_required" end
        if type(obs) ~= "table" then return nil, "room_observation_required" end
        local nx, ny = I.finite(obs.x, nil), I.finite(obs.y, nil)
        if nx == nil or ny == nil then return nil, "room_coordinates_required" end
        local semType, label, sev, effects = Discovery.ClassifyRoomObservation(obs)
        if not semType then return nil, "no_distinct_story_evidence" end
        return I.publishDiscovery({
            semanticType = semType, sourceKind = "observable_building_scene",
            vanillaSourceID = "observable_room_scene", label = label,
            severity = sev, salience = 0.75, effects = effects,
        }, nx, ny, I.finite(obs.z, 0) or 0, opts)
    end

    local function extractRoomSummary(room)
        local r = I.objOrNil(room)
        if not r then return nil end
        local def = type(r.getRoomDef) == "function" and I.objOrNil(r:getRoomDef()) or nil
        local roomName = (type(r.getName) == "function" and r:getName())
            or (def and type(def.getName) == "function" and def:getName())
            or r.name or ""
        local squares = type(r.getSquares) == "function" and I.objOrNil(r:getSquares()) or nil
        local sx, sy, sz = I.finite(r.x, nil), I.finite(r.y, nil), 0
        if def and (sx == nil or sy == nil) then
            sx, sy = I.finite(def.x, nil), I.finite(def.y, nil)
        end
        local count = squares and type(squares.size) == "function"
            and math.min(squares:size(), Discovery.MAX_ROOM_SQUARES) or 0
        local stats = {
            roomName = roomName, x = sx, y = sy, z = sz,
            barricadeCount = 0, burntTileCount = 0, deadBodyCount = 0,
            weaponBagCount = 0, medBagCount = 0, survivorBagCount = 0,
            ratCount = 0, smashedWindowCount = 0,
        }
        for idx = 0, count - 1 do
            local sq = squares:get(idx)
            if sq then
                if stats.x == nil and type(sq.getX) == "function" then
                    stats.x, stats.y, stats.z = sq:getX(), sq:getY(), sq:getZ()
                end
                if IsoFlagType and IsoFlagType.burntOut and type(sq.has) == "function"
                    and sq:has(IsoFlagType.burntOut)
                then
                    stats.burntTileCount = stats.burntTileCount + 1
                end
                if type(sq.getDeadBodys) == "function" then
                    local bodies = sq:getDeadBodys()
                    if bodies and type(bodies.size) == "function" then
                        stats.deadBodyCount = stats.deadBodyCount + bodies:size()
                    end
                end
                if type(sq.getObjects) == "function" then
                    local objs = sq:getObjects()
                    local oSize = objs and type(objs.size) == "function" and math.min(objs:size(), 16) or 0
                    for o = 0, oSize - 1 do
                        local obj = objs:get(o)
                        if type(instanceof) == "function" then
                            if instanceof(obj, "IsoWindow") and type(obj.isSmashed) == "function" and obj:isSmashed() then
                                stats.smashedWindowCount = stats.smashedWindowCount + 1
                            end
                            if (instanceof(obj, "IsoWindow") or instanceof(obj, "IsoDoor"))
                                and type(obj.isBarricaded) == "function" and obj:isBarricaded()
                            then
                                stats.barricadeCount = stats.barricadeCount + 1
                            end
                        end
                    end
                end
            end
        end
        return stats
    end

    function Discovery.OnSeeNewRoom(room, opts)
        local stats = extractRoomSummary(room)
        if not stats then return nil, "room_unavailable" end
        return Discovery.InspectRoomObservation(stats, opts)
    end

    function Discovery.OnSpawnVehicleEnd(vehicle, opts)
        if not I.allowed(opts) then return nil, "server_authority_required" end
        local v = I.objOrNil(vehicle)
        if not v then return nil, "vehicle_unavailable" end
        local scriptName = (type(v.getScriptName) == "function" and v:getScriptName()) or v.scriptName or ""
        local vx = I.finite(type(v.getX) == "function" and v:getX() or v.x, nil)
        local vy = I.finite(type(v.getY) == "function" and v:getY() or v.y, nil)
        if vx == nil or vy == nil then return nil, "vehicle_coordinates_required" end
        local lower = string.lower(tostring(scriptName))
        local pendingKind = nil
        if string.find(lower, "ambulance", 1, true) then pendingKind = "RVSAmbulanceCrash"
        elseif string.find(lower, "police", 1, true) then pendingKind = "RVSPoliceBlockade"
        elseif string.find(lower, "burnt", 1, true) then pendingKind = "RVSBurntCar" end
        if not pendingKind then return nil, "non_story_vehicle" end

        opts = type(opts) == "table" and opts or {}
        if opts.observerPresent == true then
            return Discovery.DiscoverVehicleStory(pendingKind, vx, vy, opts)
        end
        local canonicalID, spec = Discovery.ResolveVehicleStorySpec(pendingKind)
        return Discovery.RecordPendingSite({
            kind = "randomized_vehicle_story", storyID = canonicalID,
            semanticType = spec.semanticType, label = spec.label,
            x = vx, y = vy, severity = spec.severity,
            salience = spec.salience, effects = spec.effects,
        }), "pending_recorded"
    end
end

return Role
