-- SurvivorWorld discovery state transitions and proximity/bulk scanning facade.
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local Types = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldTypes"

local Discovery = {}

Discovery.PHASE_UNKNOWN = 0
Discovery.PHASE_RUMORED = 1
Discovery.PHASE_LOCATED = 2
Discovery.PHASE_CONTACTED = 3
Discovery.PHASE_NAMES = { [0] = "UNKNOWN", [1] = "RUMORED", [2] = "LOCATED", [3] = "CONTACTED" }
Discovery.ARRIVAL_UNCHECKED = "unchecked"
Discovery.ARRIVAL_SEARCHED = "searched"
Discovery.ARRIVAL_CONTACTED = "contacted"
Discovery.PRESENCE_UNKNOWN = "unknown"
Discovery.PRESENCE_PRESENT = "present"
Discovery.PRESENCE_ABSENT = "absent"
Discovery.EntityProviders = Discovery.EntityProviders or {}

local VALID_KIND = { community = true, group = true, signal = true }

Discovery.Internal = Discovery.Internal or {}
local I = Discovery.Internal
I.PCUtil = PCUtil

function I.safeID(value) return Types.SafeID(value) end

function I.emptyPlayer()
    return {
        revision = 0, lastRadioScanAt = 0, radioScanCount = 0,
        entities = { community = {}, group = {}, signal = {} },
    }
end

function Discovery.Kind(value)
    value = tostring(value or "")
    if value == "settlement" then return "community" end
    if value == "mobile_group" then return "group" end
    return VALID_KIND[value] and value or nil
end

function Discovery.ClampPhase(value)
    return math.max(Discovery.PHASE_UNKNOWN, math.min(Discovery.PHASE_CONTACTED, math.floor(tonumber(value) or 0)))
end

function Discovery.PhaseName(value)
    return Discovery.PHASE_NAMES[Discovery.ClampPhase(value)] or "UNKNOWN"
end

function Discovery.ArrivalState(value)
    value = tostring(value or "")
    if value == Discovery.ARRIVAL_CONTACTED then return Discovery.ARRIVAL_CONTACTED end
    if value == Discovery.ARRIVAL_SEARCHED then return Discovery.ARRIVAL_SEARCHED end
    return Discovery.ARRIVAL_UNCHECKED
end

function Discovery.PresenceStatus(value)
    value = tostring(value or "")
    if value == Discovery.PRESENCE_PRESENT then return Discovery.PRESENCE_PRESENT end
    if value == Discovery.PRESENCE_ABSENT then return Discovery.PRESENCE_ABSENT end
    return Discovery.PRESENCE_UNKNOWN
end

do local _m = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldDiscovery_Entities"; _m.attach(Discovery) end

local function mutateDiscovery(registry, key, mutator)
    key = I.safeID(key)
    if not key then return nil, "player_key_required" end
    local discovery = registry:GetDiscovery()
    discovery.players = discovery.players or {}
    local player = discovery.players[key] or I.emptyPlayer()
    local result, reason, changed = mutator(player, discovery)
    if changed == true then
        player.revision = math.max(0, tonumber(player.revision) or 0) + 1
        discovery.revision = math.max(0, tonumber(discovery.revision) or 0) + 1
        discovery.players[key] = player
        registry:SetDiscovery(discovery)
    end
    return result, reason, changed
end

local function ensureEntry(player, entity, now, source)
    local entries = player.entities[entity.kind]
    local current = entries[entity.entityID]
    if current then return current, false end
    current = {
        entityID = entity.entityID, kind = entity.kind, phase = Discovery.PHASE_UNKNOWN,
        source = tostring(source or "unknown"),
        discoveredAt = math.max(0, tonumber(now) or 0), updatedAt = math.max(0, tonumber(now) or 0),
        x = entity.x, y = entity.y, z = entity.z or 0,
        arrivalState = Discovery.ARRIVAL_UNCHECKED, searchedAt = 0, contactedAt = 0,
        presenceStatus = Discovery.PRESENCE_UNKNOWN, factionKnown = false,
    }
    entries[entity.entityID] = current
    return current, true
end

function Discovery.SetPhase(registry, key, kind, entityID, phase, source, now)
    local entity = Discovery.ResolveEntity(registry, kind, entityID, now)
    if not entity then return nil, "entity_not_found" end
    local nextPhase = Discovery.ClampPhase(phase)
    return mutateDiscovery(registry, key, function(player)
        local current, created = ensureEntry(player, entity, now, source)
        if Discovery.ClampPhase(current.phase) >= nextPhase then
            return Util.clone(current), "unchanged", created
        end
        current.phase = nextPhase
        current.source = tostring(source or current.source or "unknown")
        current.updatedAt = math.max(0, tonumber(now) or 0)
        current.x, current.y, current.z = entity.x, entity.y, entity.z or 0
        return Util.clone(current), "advanced", true
    end)
end

function Discovery.MarkFactionKnown(registry, key, kind, entityID, source, now)
    local entity = Discovery.ResolveEntity(registry, kind, entityID, now)
    if not entity then return nil, "entity_not_found" end
    if not entity.factionID and not entity.factionName then return nil, "faction_unavailable" end
    return mutateDiscovery(registry, key, function(player)
        local current, created = ensureEntry(player, entity, now, source)
        local changed = created
        if current.factionKnown ~= true then current.factionKnown, changed = true, true end
        if current.factionID ~= entity.factionID then current.factionID, changed = entity.factionID, true end
        if current.factionName ~= entity.factionName then current.factionName, changed = entity.factionName, true end
        if current.phase < Discovery.PHASE_RUMORED then current.phase, changed = Discovery.PHASE_RUMORED, true end
        if changed then
            current.source = tostring(source or current.source or "unknown")
            current.updatedAt = math.max(0, tonumber(now) or 0)
        end
        return Util.clone(current), changed and "advanced" or "unchanged", changed
    end)
end

local function markArrival(registry, key, kind, entityID, contacted, presence, source, now)
    local entity = Discovery.ResolveEntity(registry, kind, entityID, now)
    if not entity then return nil, "entity_not_found" end
    return mutateDiscovery(registry, key, function(player)
        local current, created = ensureEntry(player, entity, now, source)
        local changed = created
        local targetPhase = contacted and Discovery.PHASE_CONTACTED or Discovery.PHASE_LOCATED
        if current.phase < targetPhase then current.phase, changed = targetPhase, true end
        local arrival = contacted and Discovery.ARRIVAL_CONTACTED or Discovery.ARRIVAL_SEARCHED
        if Discovery.ArrivalState(current.arrivalState) ~= arrival
            and current.arrivalState ~= Discovery.ARRIVAL_CONTACTED
        then current.arrivalState, changed = arrival, true end
        if contacted and (tonumber(current.contactedAt) or 0) <= 0 then
            current.contactedAt, changed = math.max(0, tonumber(now) or 0), true
        end
        if (tonumber(current.searchedAt) or 0) <= 0 then
            current.searchedAt, changed = math.max(0, tonumber(now) or 0), true
        end
        local nextPresence = contacted and Discovery.PRESENCE_PRESENT or Discovery.PresenceStatus(presence)
        if nextPresence ~= Discovery.PRESENCE_UNKNOWN
            and (current.presenceStatus ~= Discovery.PRESENCE_PRESENT or nextPresence == Discovery.PRESENCE_PRESENT)
            and current.presenceStatus ~= nextPresence
        then current.presenceStatus, changed = nextPresence, true end
        if contacted then
            current.factionKnown = entity.factionID ~= nil or entity.factionName ~= nil
            current.factionID, current.factionName = entity.factionID, entity.factionName
        end
        if changed then
            current.source = tostring(source or current.source or "unknown")
            current.updatedAt = math.max(0, tonumber(now) or 0)
            current.x, current.y, current.z = entity.x, entity.y, entity.z or 0
        end
        return Util.clone(current), changed and "advanced" or "unchanged", changed
    end)
end

function Discovery.MarkArrived(registry, key, kind, entityID, presence, source, now)
    return markArrival(registry, key, kind, entityID, false, presence, source or "traversal", now)
end

function Discovery.MarkContacted(registry, key, kind, entityID, source, now)
    return markArrival(registry, key, kind, entityID, true, Discovery.PRESENCE_PRESENT, source or "contact", now)
end

function Discovery.ResetPlayer(registry, key)
    return mutateDiscovery(registry, key, function(player)
        player.lastRadioScanAt, player.radioScanCount = 0, 0
        player.entities = { community = {}, group = {}, signal = {} }
        return Util.clone(player), "reset", true
    end)
end

function Discovery.ResetEntity(registry, key, kind, entityID)
    kind, entityID = Discovery.Kind(kind), I.safeID(entityID)
    if not kind then return nil, "entity_kind_invalid" end
    if not entityID then return nil, "entity_id_required" end
    return mutateDiscovery(registry, key, function(player)
        player.entities = player.entities or {}
        player.entities[kind] = player.entities[kind] or {}
        if player.entities[kind][entityID] == nil then return nil, "unchanged", false end
        player.entities[kind][entityID] = nil
        return { kind = kind, entityID = entityID }, "reset", true
    end)
end

local function scopeMatches(scope, kind)
    scope = tostring(scope or "all")
    if scope == "all" or scope == "signals" then return scope == "all" or kind == "signal" end
    if scope == "settlements" or scope == "communities" then return kind == "community" end
    if scope == "mobile_groups" or scope == "groups" then return kind == "group" end
    return false
end

function Discovery.DiscoverAll(registry, key, scope, phase, source, now)
    key = I.safeID(key)
    if not key then return nil, "player_key_required" end
    local changed = 0
    for _, entity in ipairs(Discovery.ListWorldEntities(registry, now)) do
        if scopeMatches(scope, entity.kind) then
            local _, _, didChange = Discovery.SetPhase(
                registry, key, entity.kind, entity.entityID, phase or Discovery.PHASE_LOCATED, source or "debug", now)
            if didChange then changed = changed + 1 end
        end
    end
    return changed, "discovered"
end

function Discovery.DiscoverNearby(registry, key, position, ranges, source, now)
    position = I.entityPoint(position)
    if not position then return nil, "position_required" end
    ranges = type(ranges) == "table" and ranges or {}
    local changed = 0
    for _, entity in ipairs(Discovery.ListWorldEntities(registry, now)) do
        local radius = math.max(0, tonumber(ranges[entity.kind] or ranges.default or 0) or 0)
        if radius > 0 then
            local dx, dy = position.x - entity.x, position.y - entity.y
            if dx * dx + dy * dy <= radius * radius then
                local _, _, didChange = Discovery.SetPhase(
                    registry, key, entity.kind, entity.entityID, Discovery.PHASE_LOCATED, source or "proximity", now)
                if didChange then changed = changed + 1 end
            end
        end
    end
    return changed, "scanned"
end

return Discovery
