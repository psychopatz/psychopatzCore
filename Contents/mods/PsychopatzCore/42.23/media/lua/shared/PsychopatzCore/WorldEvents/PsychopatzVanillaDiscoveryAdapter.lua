-- Zero-scan randomized-world discovery adapter for PsychopatzCore.
-- Captures authoritative metadata on chunk/vehicle/room load into a bounded
-- pending buffer and promotes stories to WorldKnowledge ONLY when discovered.
-- Kahlua2-safe Lua 5.1: zero pcall, zero next(), zero world scans.

local Observer = require "PsychopatzCore/WorldEvents/PsychopatzVanillaEventObserver"
local Location = require "PsychopatzCore/WorldEvents/PsychopatzWorldEventLocation"
local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"

PsychopatzCore = PsychopatzCore or {}
local Discovery = rawget(PsychopatzCore, "VanillaDiscoveryAdapter") or {}
PsychopatzCore.VanillaDiscoveryAdapter = Discovery

Discovery.SCHEMA = "PsychopatzCore.VanillaDiscoveryAdapter"
Discovery.SCHEMA_VERSION = 1
Discovery.MAX_PENDING_SITES = 64
Discovery.MAX_ROOM_SQUARES = 64
Discovery.DEFAULT_DISCOVERY_RADIUS = 75
Discovery._pendingSites = Discovery._pendingSites or {}
Discovery._pendingOrder = Discovery._pendingOrder or {}

Discovery.Internal = Discovery.Internal or {}
local I = Discovery.Internal

function I.finite(value, fallback)
    local num = tonumber(value)
    if num == nil or num ~= num or num == math.huge or num == -math.huge then
        return fallback
    end
    return num
end

function I.objOrNil(value)
    local kind = type(value)
    if kind == "table" or kind == "userdata" then return value end
    return nil
end

function I.allowed(opts)
    if type(opts) == "table" and opts.force == true then return true end
    if RuntimeRole and type(RuntimeRole.AllowsServerCode) == "function" then
        return RuntimeRole.AllowsServerCode()
    end
    return true
end

local function worldHours(opts)
    if type(opts) == "table" and I.finite(opts.nowHours, nil) ~= nil then
        return math.max(0, I.finite(opts.nowHours, 0))
    end
    if type(getGameTime) == "function" then
        local gt = I.objOrNil(getGameTime())
        if gt and type(gt.getWorldAgeHours) == "function" then
            return math.max(0, I.finite(gt:getWorldAgeHours(), 0))
        end
    end
    return 0
end

local function cleanKey(value)
    local s = string.gsub(tostring(value or ""), "[^%w_%-]", "_")
    if s == "" then s = "site" end
    return string.sub(s, 1, 48)
end

local function areaCellKey(x, y)
    local bx, by = Location.QuantizeArea(x, y)
    if bx == nil or by == nil then return nil end
    return "area:" .. tostring(bx) .. "_" .. tostring(by)
end

function I.publishDiscovery(input, x, y, z, opts)
    opts = type(opts) == "table" and opts or {}
    local now = worldHours(opts)
    local locRef, locErr = Location.Resolve(x, y, z or 0, opts)
    if not locRef then return nil, locErr end
    local ak = locRef.localAreaID or ("area:" .. tostring(math.floor(x)) .. "_" .. tostring(math.floor(y)))
    local fp = "disc:" .. cleanKey(input.semanticType) .. ":" .. cleanKey(ak)
    local factID = "fact:core:" .. input.semanticType .. ":" .. ak

    return Observer.Observe({
        eventID = "core:disc:" .. cleanKey(input.semanticType) .. ":" .. ak,
        factID = factID,
        semanticType = input.semanticType,
        factKind = input.semanticType,
        sourceKind = input.sourceKind or "randomized_story",
        vanillaSourceID = input.vanillaSourceID or "observable_scene",
        phase = "discovery",
        retention = "historical",
        provenance = opts.provenance or "witnessed",
        preferredScope = "local_area",
        locationRef = locRef,
        occurredAt = now, observedAt = now,
        durationHours = input.durationHours or 72,
        factTTLHours = input.factTTLHours or 168,
        fingerprint = fp,
        severity = input.severity or 0.50,
        salience = input.salience or 0.75,
        subject = { id = "site:" .. ak, kind = "local_area", name = input.label },
        effects = input.effects,
        metadata = { storyLabel = input.label, x = math.floor(x), y = math.floor(y) },
        payload = {
            storyLabel = input.label, animalType = input.animalType,
            x = math.floor(x), y = math.floor(y),
        },
    }, opts)
end

do local _m = require "PsychopatzCore/WorldEvents/PsychopatzVanillaDiscoveryAdapter_Catalog"; _m.attach(Discovery) end
do local _m = require "PsychopatzCore/WorldEvents/PsychopatzVanillaDiscoveryAdapter_Rooms"; _m.attach(Discovery) end

function Discovery.Reset()
    Discovery._pendingSites = {}
    Discovery._pendingOrder = {}
end

function Discovery.RecordPendingSite(spec)
    if type(spec) ~= "table" then return nil end
    local x, y = I.finite(spec.x, nil), I.finite(spec.y, nil)
    if x == nil or y == nil then return nil end
    local ak = areaCellKey(x, y)
    if not ak then return nil end
    local id = tostring(spec.kind or "story") .. ":" .. cleanKey(spec.storyID or spec.semanticType) .. ":" .. ak
    if not Discovery._pendingSites[id] then
        Discovery._pendingOrder[#Discovery._pendingOrder + 1] = id
        while #Discovery._pendingOrder > Discovery.MAX_PENDING_SITES do
            local evicted = table.remove(Discovery._pendingOrder, 1)
            if evicted then Discovery._pendingSites[evicted] = nil end
        end
    end
    Discovery._pendingSites[id] = {
        id = id, kind = spec.kind, storyID = spec.storyID,
        semanticType = spec.semanticType, label = spec.label,
        x = math.floor(x), y = math.floor(y), z = math.floor(I.finite(spec.z, 0) or 0),
        severity = spec.severity, salience = spec.salience,
        effects = spec.effects, animalType = spec.animalType,
    }
    return id
end

function Discovery.DiscoverVehicleStory(rawStoryName, x, y, opts)
    if not I.allowed(opts) then return nil, "server_authority_required" end
    local nx, ny = I.finite(x, nil), I.finite(y, nil)
    if nx == nil or ny == nil then return nil, "discovery_coordinates_required" end
    local canonicalID, spec = Discovery.ResolveVehicleStorySpec(rawStoryName)
    return I.publishDiscovery({
        semanticType = spec.semanticType, sourceKind = "randomized_vehicle_story",
        vanillaSourceID = canonicalID or tostring(rawStoryName or "observable_vehicle_scene"),
        label = spec.label, severity = spec.severity,
        salience = spec.salience, effects = spec.effects,
    }, nx, ny, 0, opts)
end

function Discovery.DiscoverZoneStory(rawStoryName, x, y, opts)
    if not I.allowed(opts) then return nil, "server_authority_required" end
    local nx, ny = I.finite(x, nil), I.finite(y, nil)
    if nx == nil or ny == nil then return nil, "discovery_coordinates_required" end
    local canonicalID, spec = Discovery.ResolveZoneStorySpec(rawStoryName)
    if not spec then return nil, "unsupported_zone_story" end
    return I.publishDiscovery({
        semanticType = spec.semanticType, sourceKind = "randomized_zone_story",
        vanillaSourceID = canonicalID or tostring(rawStoryName or "observable_zone_scene"),
        label = spec.label, severity = spec.severity,
        salience = spec.salience, effects = spec.effects,
    }, nx, ny, 0, opts)
end

function Discovery.DiscoverBuildingStory(rawStoryName, x, y, opts)
    if not I.allowed(opts) then return nil, "server_authority_required" end
    local nx, ny = I.finite(x, nil), I.finite(y, nil)
    if nx == nil or ny == nil then return nil, "discovery_coordinates_required" end
    local canonicalID, spec = Discovery.ResolveBuildingStorySpec(rawStoryName)
    return I.publishDiscovery({
        semanticType = spec.semanticType, sourceKind = "randomized_building_story",
        vanillaSourceID = canonicalID or tostring(rawStoryName or "observable_building_scene"),
        label = spec.label, severity = spec.severity,
        salience = spec.salience, effects = spec.effects,
    }, nx, ny, 0, opts)
end

function Discovery.DiscoverRanch(animalTypeOrName, x, y, opts)
    if not I.allowed(opts) then return nil, "server_authority_required" end
    local nx, ny = I.finite(x, nil), I.finite(y, nil)
    if nx == nil or ny == nil then return nil, "discovery_coordinates_required" end
    local animal = tostring(animalTypeOrName or "livestock")
    return I.publishDiscovery({
        semanticType = "discovery.ranch_livestock", sourceKind = "randomized_ranch",
        vanillaSourceID = "RandomizedRanchBase",
        label = "livestock ranch (" .. animal .. ")", animalType = animal,
        severity = 0.30, salience = 0.70, effects = { foodAvailabilityPressure = -0.10 },
    }, nx, ny, 0, opts)
end

function Discovery.InspectChunk(chunk, opts)
    if not I.allowed(opts) then return 0 end
    local c = I.objOrNil(chunk)
    if not c then return 0 end
    local recorded = 0

    local spawnData = I.objOrNil(c.vehicleStorySpawnData)
        or (type(c.getRandomVehicleStoryToSpawnLater) == "function" and I.objOrNil(c:getRandomVehicleStoryToSpawnLater()) or nil)
    if spawnData then
        local story = I.objOrNil(spawnData.story)
        local storyName = (story and type(story.getName) == "function" and story:getName())
            or spawnData.storyName or nil
        local sx = I.finite(spawnData.spawnX or spawnData.x, nil)
        local sy = I.finite(spawnData.spawnY or spawnData.y, nil)
        if storyName and sx and sy then
            local canonicalID, spec = Discovery.ResolveVehicleStorySpec(storyName)
            if Discovery.RecordPendingSite({
                kind = "randomized_vehicle_story", storyID = canonicalID or storyName,
                semanticType = spec.semanticType, label = spec.label,
                x = sx, y = sy, severity = spec.severity,
                salience = spec.salience, effects = spec.effects,
            }) then recorded = recorded + 1 end
        end
    end

    local zones = I.objOrNil(c.zones)
    local count = zones and type(zones.size) == "function" and math.min(zones:size(), 16)
        or (type(zones) == "table" and math.min(#zones, 16) or 0)
    for idx = 1, count do
        local z = type(zones.get) == "function" and I.objOrNil(zones:get(idx - 1)) or I.objOrNil(zones[idx])
        if z then
            local rzStory = I.objOrNil(z.pickedRzStory)
            if rzStory then
                local sName = (type(rzStory.getName) == "function" and rzStory:getName()) or rzStory.name
                local zx = I.finite(z.pickedXForZoneStory or z.x, nil)
                local zy = I.finite(z.pickedYForZoneStory or z.y, nil)
                local canonicalID, spec = Discovery.ResolveZoneStorySpec(sName)
                if spec and zx and zy then
                    Discovery.RecordPendingSite({
                        kind = "randomized_zone_story", storyID = canonicalID or sName,
                        semanticType = spec.semanticType, label = spec.label,
                        x = zx, y = zy, severity = spec.severity,
                        salience = spec.salience, effects = spec.effects,
                    })
                    recorded = recorded + 1
                end
            elseif tostring(z.type or "") == "Ranch" and I.finite(z.x, nil) and I.finite(z.y, nil) then
                Discovery.RecordPendingSite({
                    kind = "randomized_ranch", storyID = "RandomizedRanchBase",
                    semanticType = "discovery.ranch_livestock",
                    label = "livestock ranch (" .. tostring(z.name or "livestock") .. ")",
                    animalType = tostring(z.name or "livestock"),
                    x = I.finite(z.x, 0), y = I.finite(z.y, 0), severity = 0.30, salience = 0.70,
                })
                recorded = recorded + 1
            end
        end
    end
    return recorded
end

function Discovery.DiscoverNearPoint(x, y, radius, opts)
    if not I.allowed(opts) then return {} end
    local nx, ny = I.finite(x, nil), I.finite(y, nil)
    if nx == nil or ny == nil then return {} end
    local rad = math.max(8, I.finite(radius, Discovery.DEFAULT_DISCOVERY_RADIUS) or Discovery.DEFAULT_DISCOVERY_RADIUS)
    local radSq = rad * rad
    local promoted = {}
    for i = #Discovery._pendingOrder, 1, -1 do
        local id = Discovery._pendingOrder[i]
        local site = Discovery._pendingSites[id]
        if site then
            local dx, dy = site.x - nx, site.y - ny
            if (dx * dx + dy * dy) <= radSq then
                local res = I.publishDiscovery({
                    semanticType = site.semanticType, sourceKind = site.kind,
                    vanillaSourceID = site.storyID, label = site.label,
                    animalType = site.animalType, severity = site.severity,
                    salience = site.salience, effects = site.effects,
                }, site.x, site.y, site.z, opts)
                if res then promoted[#promoted + 1] = res end
                Discovery._pendingSites[id] = nil
                table.remove(Discovery._pendingOrder, i)
            end
        end
    end
    return promoted
end

function Discovery.InstallHooks()
    if Discovery._hooksInstalled then return true end
    if type(Events) ~= "table" then return false, "events_unavailable" end
    if not I.allowed() then return false, "server_authority_required" end
    Discovery._hooksInstalled = true
    if type(Events.LoadChunk) == "table" and type(Events.LoadChunk.Add) == "function" then
        Events.LoadChunk.Add(function(chunk) Discovery.InspectChunk(chunk) end)
    end
    if type(Events.OnSpawnVehicleEnd) == "table" and type(Events.OnSpawnVehicleEnd.Add) == "function" then
        Events.OnSpawnVehicleEnd.Add(function(vehicle) Discovery.OnSpawnVehicleEnd(vehicle) end)
    end
    if type(Events.OnSeeNewRoom) == "table" and type(Events.OnSeeNewRoom.Add) == "function" then
        Events.OnSeeNewRoom.Add(function(room) Discovery.OnSeeNewRoom(room) end)
    end
    return true
end

Discovery.InstallHooks()

return Discovery
