-- Ambient sound, alarm, thunder, broadcast, and fire adapters for PZWorldEventAdapter.
local Role = {}

function Role.attach(Adapter)
    local I = Adapter.Internal
    local Observer = I.Observer
    local Location = I.Location

    Adapter.AMBIENT_SOUND_RULES = {
        MetaAssaultRifle1 = {
            semanticType = "ambient.gunfire", weaponClass = "rifle", retention = "historical",
            durationHours = 6, factTTLHours = 24, cooldownHours = 0.25, severity = 0.65, salience = 0.80,
            effects = { travelRisk = 0.25, caravanRisk = 0.25 },
        },
        MetaPistol1 = {
            semanticType = "ambient.gunfire", weaponClass = "pistol", retention = "historical",
            durationHours = 6, factTTLHours = 24, cooldownHours = 0.25, severity = 0.55, salience = 0.75,
            effects = { travelRisk = 0.20, caravanRisk = 0.20 },
        },
        MetaPistol2 = {
            semanticType = "ambient.gunfire", weaponClass = "pistol", retention = "historical",
            durationHours = 6, factTTLHours = 24, cooldownHours = 0.25, severity = 0.55, salience = 0.75,
            effects = { travelRisk = 0.20, caravanRisk = 0.20 },
        },
        MetaPistol3 = {
            semanticType = "ambient.gunfire", weaponClass = "pistol", retention = "historical",
            durationHours = 6, factTTLHours = 24, cooldownHours = 0.25, severity = 0.55, salience = 0.75,
            effects = { travelRisk = 0.20, caravanRisk = 0.20 },
        },
        MetaShotgun1 = {
            semanticType = "ambient.gunfire", weaponClass = "shotgun", retention = "historical",
            durationHours = 6, factTTLHours = 24, cooldownHours = 0.25, severity = 0.65, salience = 0.80,
            effects = { travelRisk = 0.25, caravanRisk = 0.25 },
        },
        MetaScream = {
            semanticType = "ambient.scream", retention = "historical",
            durationHours = 4, factTTLHours = 18, cooldownHours = 0.25, severity = 0.50, salience = 0.70,
            effects = { travelRisk = 0.15, moralePressure = 0.10 },
        },
        burglar2 = {
            semanticType = "world.house_alarm", retention = "historical",
            durationHours = 3, factTTLHours = 18, cooldownHours = 0.25, severity = 0.55, salience = 0.75,
            effects = { travelRisk = 0.20, hostileActivityMultiplier = 1.25 },
        },
        MetaDogBark = {
            semanticType = "ambient.dog_bark", subkind = "dog_bark",
            retention = "ephemeral", severity = 0.20, salience = 0.25,
        },
        MetaOwl = {
            semanticType = "ambient.wildlife", subkind = "owl",
            retention = "ephemeral", severity = 0.10, salience = 0.15,
        },
        MetaWolfHowl = {
            semanticType = "ambient.wildlife", subkind = "wolf_howl",
            retention = "ephemeral", severity = 0.25, salience = 0.30,
        },
    }

    local function emitHouseAlarm(x, y, z, vanillaSourceID, nowHours, opts)
        local nx, ny = I.finite(x, nil), I.finite(y, nil)
        if nx == nil or ny == nil then return nil, "alarm_coordinates_required" end
        local locRef, locErr = Location.Resolve(nx, ny, I.finite(z, 0) or 0, opts)
        if not locRef then return nil, locErr end
        local areaID = locRef.localAreaID or locRef.regionID or "area"
        local hourBucket = math.floor(nowHours * 4)
        return Observer.Observe({
            eventID = "core:world:house_alarm:" .. areaID,
            factID = "fact:core:world.house_alarm:" .. areaID .. ":" .. tostring(hourBucket),
            semanticType = "world.house_alarm",
            factKind = "world.house_alarm",
            sourceKind = "world_alarm",
            vanillaSourceID = vanillaSourceID or "Alarm",
            phase = "instant",
            retention = "historical",
            provenance = "environmental",
            preferredScope = "local_area",
            locationRef = locRef,
            occurredAt = nowHours, observedAt = nowHours,
            durationHours = 3, factTTLHours = 18, cooldownHours = 0.25,
            cooldownKey = "world.house_alarm:" .. areaID,
            severity = 0.55, salience = 0.75,
            subject = { id = "world:alarm:" .. areaID, kind = "local_area" },
            effects = { travelRisk = 0.20, hostileActivityMultiplier = 1.25 },
            metadata = { x = math.floor(nx), y = math.floor(ny), hearingRadius = 600 },
            payload = { x = math.floor(nx), y = math.floor(ny), hearingRadius = 600 },
        }, opts)
    end

    function Adapter.OnAmbientSound(name, x, y, opts)
        if not I.isAuthorityAllowed(opts) then return nil, "server_authority_required" end
        opts = type(opts) == "table" and opts or {}
        local nx, ny = I.finite(x, nil), I.finite(y, nil)
        if nx == nil or ny == nil then return nil, "ambient_coordinates_required" end
        local nowHours = I.finite(opts.nowHours, nil) or Adapter.CurrentWorldHours(opts)
        local rawName = tostring(name or "")

        if rawName == "" then
            return Observer.Observe({
                semanticType = "weather.thunder", sourceKind = "ambient_meta",
                vanillaSourceID = "thunder_ambient", phase = "instant", retention = "ephemeral",
                provenance = "environmental", x = nx, y = ny,
                occurredAt = nowHours, observedAt = nowHours, severity = 0.25, salience = 0.25,
            }, opts)
        end

        local rule = Adapter.AMBIENT_SOUND_RULES[rawName]
        if not rule then
            return Observer.Observe({
                semanticType = "ambient.unknown", sourceKind = "ambient_meta",
                vanillaSourceID = rawName, phase = "instant", retention = "ephemeral",
                provenance = "environmental", x = nx, y = ny,
                occurredAt = nowHours, observedAt = nowHours, severity = 0.15, salience = 0.15,
            }, opts)
        end
        if rule.semanticType == "world.house_alarm" then
            return emitHouseAlarm(nx, ny, 0, rawName, nowHours, opts)
        end
        if rule.retention == "ephemeral" then
            return Observer.Observe({
                semanticType = rule.semanticType, sourceKind = "ambient_meta",
                vanillaSourceID = rawName, phase = "instant", retention = "ephemeral",
                provenance = "environmental", x = nx, y = ny,
                occurredAt = nowHours, observedAt = nowHours,
                severity = rule.severity, salience = rule.salience,
                metadata = rule.subkind and { subkind = rule.subkind } or nil,
            }, opts)
        end

        local locRef, locErr = Location.Resolve(nx, ny, 0, opts)
        if not locRef then return nil, locErr end
        local areaID = locRef.localAreaID or locRef.regionID or "area"
        local bucket = math.floor(nowHours * 4)
        return Observer.Observe({
            eventID = "core:" .. rule.semanticType .. ":" .. areaID .. ":" .. tostring(bucket),
            factID = "fact:core:" .. rule.semanticType .. ":" .. areaID .. ":" .. tostring(bucket),
            semanticType = rule.semanticType, factKind = rule.semanticType,
            sourceKind = "ambient_meta", vanillaSourceID = rawName,
            phase = "instant", retention = rule.retention, provenance = "environmental",
            preferredScope = "local_area", locationRef = locRef,
            occurredAt = nowHours, observedAt = nowHours,
            durationHours = rule.durationHours, factTTLHours = rule.factTTLHours,
            cooldownHours = rule.cooldownHours, cooldownKey = rule.semanticType .. ":" .. areaID,
            severity = rule.severity, salience = rule.salience,
            subject = { id = rule.semanticType .. ":" .. areaID, kind = "local_area" },
            effects = rule.effects,
            metadata = { weaponClass = rule.weaponClass, x = math.floor(nx), y = math.floor(ny) },
            payload = { weaponClass = rule.weaponClass, x = math.floor(nx), y = math.floor(ny), hearingRadius = 700 },
        }, opts)
    end

    function Adapter.OnWorldSound(x, y, z, _radius, _volume, source, opts)
        if source == nil then return nil, "ignored_non_alarm" end
        local isAlarm = false
        if type(instanceof) == "function" and instanceof(source, "Alarm") == true then
            isAlarm = true
        elseif type(typeof) == "function" and typeof(source) == "Alarm" then
            isAlarm = true
        elseif type(getClassSimpleName) == "function" and getClassSimpleName(source) == "Alarm" then
            isAlarm = true
        elseif type(source) == "table" and (source._class == "Alarm" or source.isAlarm == true) then
            isAlarm = true
        end
        if not isAlarm then return nil, "ignored_non_alarm" end
        if not I.isAuthorityAllowed(opts) then return nil, "server_authority_required" end
        opts = type(opts) == "table" and opts or {}
        local nowHours = I.finite(opts.nowHours, nil) or Adapter.CurrentWorldHours(opts)
        return emitHouseAlarm(x, y, z, "Alarm", nowHours, opts)
    end

    function Adapter.OnThunderEvent(x, y, _doStrike, _doLightning, _doRumble, opts)
        if not I.isAuthorityAllowed(opts) then return nil, "server_authority_required" end
        opts = type(opts) == "table" and opts or {}
        local nx, ny = I.finite(x, nil), I.finite(y, nil)
        if nx == nil or ny == nil then return nil, "thunder_coordinates_required" end
        local nowHours = I.finite(opts.nowHours, nil) or Adapter.CurrentWorldHours(opts)
        return Observer.Observe({
            semanticType = "weather.thunder", sourceKind = "weather",
            vanillaSourceID = "OnThunderEvent", phase = "instant", retention = "ephemeral",
            provenance = "environmental", x = nx, y = ny,
            occurredAt = nowHours, observedAt = nowHours, severity = 0.25, salience = 0.20,
        }, opts)
    end

    local _broadcastDigest = nil
    local function getBroadcastDigest()
        if _broadcastDigest ~= nil then return _broadcastDigest or nil end
        local mod = PsychopatzCore and PsychopatzCore.BroadcastDigest or nil
        if not mod then
            local ok, loaded = pcall(require, "PsychopatzCore/WorldKnowledge/PsychopatzBroadcastDigest")
            mod = (ok and type(loaded) == "table") and loaded or false
        end
        _broadcastDigest = mod
        return mod or nil
    end

    function Adapter.OnDeviceText(guid, codes, x, y, z, line, device, opts)
        if not I.isAuthorityAllowed(opts) then return nil, "server_authority_required" end
        opts = type(opts) == "table" and opts or {}
        local nowHours = I.finite(opts.nowHours, nil) or Adapter.CurrentWorldHours(opts)
        local textLine = type(line) == "string" and line or nil
        if textLine ~= nil and textLine ~= "" then
            local digest = getBroadcastDigest()
            if digest and type(digest.Ingest) == "function" then
                local ingestOpts = {
                    nowHours = nowHours,
                    worldAgeHours = nowHours,
                    channelName = opts.channelName or opts.channelID,
                    frequency = opts.frequency,
                    isTV = opts.isTV,
                    isEmergency = opts.isEmergency,
                    immediate = opts.immediate,
                    listeners = opts.listeners,
                }
                return digest.Ingest(guid, codes, x, y, z, textLine, device, ingestOpts)
            end
        end
        local cleanGuid = I.safeString(guid, 64)
        local cleanCodes = I.safeString(codes, 96)
        if not cleanGuid and not opts.channelID then return nil, "broadcast_metadata_absent" end
        local channelKey = I.safeString(opts.channelID or cleanGuid, 64) or "broadcast"
        local locRef = (I.finite(x, nil) ~= nil and I.finite(y, nil) ~= nil)
            and Location.Resolve(x, y, I.finite(z, 0) or 0, opts)
            or Location.Resolve(nil, nil, 0, {
                regionID = opts.regionID or "region:knox_radio",
                label = opts.regionLabel or "Emergency Broadcast", kind = "region",
            })
        return Observer.Observe({
            eventID = "core:media:broadcast:" .. channelKey,
            factID = "fact:core:media.broadcast:" .. channelKey .. ":" .. tostring(math.floor(nowHours / 2)),
            semanticType = "media.broadcast", factKind = "media.broadcast",
            sourceKind = "radio_broadcast", vanillaSourceID = cleanGuid or channelKey,
            phase = "instant", retention = "historical", provenance = "radio",
            registerScoped = false, preferredScope = "region", locationRef = locRef,
            occurredAt = nowHours, observedAt = nowHours, factTTLHours = 24,
            cooldownHours = 2.0, cooldownKey = "media.broadcast:" .. channelKey,
            severity = 0.35, salience = 0.55,
            subject = { id = "radio:" .. channelKey, kind = "broadcast" },
            payload = { channelID = channelKey, codes = cleanCodes },
        }, opts)
    end

    function Adapter.OnNewFire(fire, opts)
        if not I.isAuthorityAllowed(opts) then return nil, "server_authority_required" end
        opts = type(opts) == "table" and opts or {}
        local obj = I.objectOrNil(fire)
        local fx, fy, fz = I.finite(opts.x, nil), I.finite(opts.y, nil), I.finite(opts.z, 0) or 0
        if (fx == nil or fy == nil) and obj then
            if type(obj.getSquare) == "function" then
                local sq = I.objectOrNil(obj:getSquare())
                if sq and type(sq.getX) == "function" and type(sq.getY) == "function" then
                    fx, fy = I.finite(sq:getX(), nil), I.finite(sq:getY(), nil)
                    fz = type(sq.getZ) == "function" and (I.finite(sq:getZ(), 0) or 0) or 0
                end
            elseif I.finite(obj.x, nil) ~= nil and I.finite(obj.y, nil) ~= nil then
                fx, fy = I.finite(obj.x, nil), I.finite(obj.y, nil)
            end
        end
        if fx == nil or fy == nil then return nil, "fire_coordinates_required" end
        local nowHours = I.finite(opts.nowHours, nil) or Adapter.CurrentWorldHours(opts)
        local locRef, locErr = Location.Resolve(fx, fy, fz, opts)
        if not locRef then return nil, locErr end
        local areaID = locRef.localAreaID or locRef.regionID or "area"
        return Observer.Observe({
            eventID = "core:world:fire:" .. areaID,
            factID = "fact:core:world.fire_hazard:" .. areaID .. ":" .. tostring(math.floor(nowHours)),
            semanticType = "world.fire_hazard", factKind = "world.fire_hazard",
            sourceKind = "world_hazard", vanillaSourceID = "OnNewFire",
            phase = "instant", retention = "historical", provenance = "environmental",
            preferredScope = "local_area", locationRef = locRef,
            occurredAt = nowHours, observedAt = nowHours,
            durationHours = 4, factTTLHours = 12, cooldownHours = 1.0,
            cooldownKey = "world.fire_hazard:" .. areaID,
            severity = 0.55, salience = 0.65,
            subject = { id = "fire:" .. areaID, kind = "local_area" },
            effects = { travelRisk = 0.15 },
            payload = { x = math.floor(fx), y = math.floor(fy) },
        }, opts)
    end
end

return Role
