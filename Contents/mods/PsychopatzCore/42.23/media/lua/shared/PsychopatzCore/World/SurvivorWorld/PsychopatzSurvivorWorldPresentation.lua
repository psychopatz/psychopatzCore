local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local ActorPresentation = require
    "PsychopatzCore/Actors/PsychopatzActorPresentation"
local ActorProjection = require
    "PsychopatzCore/Actors/PsychopatzActorProjection"

local Presentation = {}

local function comparePositionProviderDesc(left, right)
    if left.priority == right.priority then
        return left.id < right.id
    end
    return left.priority > right.priority
end

local function compareByActorId(left, right)
    return tostring(left.actorID) < tostring(right.actorID)
end

Presentation.SOURCE_ID = "SurvivorWorld"
Presentation.AFFILIATION_EXTENSION =
    "PsychopatzCore.SurvivorWorld"
Presentation.DEFAULT_OVERLAP_RADIUS = 3.0
Presentation.PositionProviders =
    Presentation.PositionProviders or {}
Presentation.EntryFilters = Presentation.EntryFilters or {}

local function finite(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value
        or value == math.huge or value == -math.huge
    then
        return tonumber(fallback)
    end
    return value
end

local function point(value)
    if type(value) ~= "table" then return nil end
    local x = finite(value.x)
    local y = finite(value.y)
    if x == nil or y == nil then return nil end
    return {
        x = x,
        y = y,
        z = finite(value.z, 0) or 0,
    }
end

local function affiliation(actor)
    local extensions = actor
        and type(actor.extensions) == "table"
        and actor.extensions or {}
    local value = extensions[Presentation.AFFILIATION_EXTENSION]
    return type(value) == "table" and value or {}
end

local function contextIndex(worldRegistry)
    local groupsByActor = {}
    for _, group in ipairs(
        worldRegistry and worldRegistry:ListGroups() or {}
    ) do
        for _, actorID in ipairs(group.memberActorIDs or {}) do
            groupsByActor[tostring(actorID)] = group
        end
    end
    return groupsByActor
end

local function providerList()
    local output = {}
    for id, definition in pairs(Presentation.PositionProviders) do
        output[#output + 1] = {
            id = id,
            priority = tonumber(definition.priority) or 100,
            resolve = definition.resolve,
        }
    end
    PCUtil.sort(output, comparePositionProviderDesc)
    return output
end

function Presentation.RegisterPositionProvider(id, definition)
    id = tostring(id or "")
    if id == ""
        or type(definition) ~= "table"
        or type(definition.resolve) ~= "function"
    then
        return false, "invalid_position_provider"
    end
    Presentation.PositionProviders[id] = {
        priority = tonumber(definition.priority) or 100,
        resolve = definition.resolve,
    }
    return true
end

function Presentation.UnregisterPositionProvider(id)
    id = tostring(id or "")
    if id == "" or not Presentation.PositionProviders[id] then
        return false
    end
    Presentation.PositionProviders[id] = nil
    return true
end

function Presentation.RegisterEntryFilter(id, definition)
    id = tostring(id or "")
    if id == "" or type(definition) ~= "table"
        or type(definition.filter) ~= "function"
    then
        return false, "invalid_entry_filter"
    end
    Presentation.EntryFilters[id] = definition.filter
    return true, "registered"
end

function Presentation.UnregisterEntryFilter(id)
    id = tostring(id or "")
    if id == "" or not Presentation.EntryFilters[id] then
        return false
    end
    Presentation.EntryFilters[id] = nil
    return true
end

local function passesEntryFilters(entry, actor, group, player, worldRegistry)
    for _, filter in pairs(Presentation.EntryFilters) do
        -- Entry filters are addon-owned callbacks. Keep one faulty optional
        -- provider from breaking Core's presentation pipeline.
        local ok, accepted = pcall(
            filter,
            entry,
            actor,
            group,
            player,
            worldRegistry
        )
        if not ok or accepted == false then return false end
    end
    return true
end

function Presentation.HasEntryFilters()
    for _ in pairs(Presentation.EntryFilters) do
        return true
    end
    return false
end

function Presentation.ResolvePosition(
    worldRegistry,
    actor,
    group,
    now,
    cachedProviders
)
    local context = {
        worldRegistry = worldRegistry,
        actor = actor,
        group = group,
        now = now,
    }
    local providers = cachedProviders or providerList()
    for _, definition in ipairs(providers) do
        local ok, resolved = pcall(
            definition.resolve,
            actor,
            context
        )
        local value = ok and point(resolved) or nil
        if value then return value, definition.id end
    end

    local actorID = actor and actor.actorId
    if group and actorID and worldRegistry
        and type(worldRegistry.ProjectGroupMemberPosition) == "function"
    then
        local projected = worldRegistry:ProjectGroupMemberPosition(
            group.id,
            actorID,
            actor.world,
            now
        )
        projected = point(projected)
        if projected then return projected, "group" end
    end

    local world = actor and actor.world
    local location = world and world.location
    return point(location and location.position), "actor"
end

local function roleFor(actor, group)
    local ext = affiliation(actor)
    if ext.role ~= nil then return tostring(ext.role) end
    if group and group.leaderActorID == actor.actorId then
        return "leader"
    end
    return "member"
end

local function metadata(actor, group)
    local ext = affiliation(actor)
    return {
        groupID = group and group.id or ext.groupID,
        communityID = group and group.homeCommunityID
            or ext.communityID,
        factionID = group and group.factionID or ext.factionID,
        factionName = group and group.factionName or ext.factionName,
        factionArchetypeID = group
            and group.factionArchetypeID
            or ext.factionArchetypeID,
        factionPresentation = group
            and group.factionPresentation
            or ext.factionPresentation,
        role = roleFor(actor, group),
    }
end

local function isExplicitlyProjectable(actor)
    local lease = actor and actor.providerLease or nil
    return lease and (lease.state == "abstract"
        or lease.state == "materialized"
        or lease.state == "live"
    ) and true or false
end

function Presentation.BuildActorEntry(
    worldRegistry,
    actor,
    group,
    now,
    spec
)
    if type(actor) ~= "table" then
        return nil, "actor_required"
    end
    spec = type(spec) == "table" and spec or {}

    local lease = actor.providerLease or {}
    if lease.state ~= "abstract"
        and lease.state ~= "materialized"
        and lease.state ~= "live"
    then
        return nil, "actor_presence_unavailable"
    end

    local position, positionSource =
        Presentation.ResolvePosition(
            worldRegistry,
            actor,
            group,
            now,
            spec._providers
        )
    if not position then
        return nil, "actor_position_required"
    end

    local meta = metadata(actor, group)
    -- The canonical provider lease is mutable during a handoff. Identity
    -- metadata is an adoption hint only and must not hide the current Core
    -- provider from map/hover consumers.
    local provider = lease.provider
    local providerState = lease.state
    if worldRegistry
        and type(worldRegistry.GetFaction) == "function"
        and meta.factionID
    then
        local factionCache = spec._factionCache
        local faction
        if factionCache then
            faction = factionCache[meta.factionID]
            if faction == nil then
                faction = worldRegistry:GetFaction(meta.factionID) or false
                factionCache[meta.factionID] = faction
            end
            if faction == false then faction = nil end
        else
            faction = worldRegistry:GetFaction(meta.factionID)
        end
        if type(faction) == "table" then
            meta.factionName = meta.factionName or faction.name
            meta.factionArchetypeID = meta.factionArchetypeID
                or faction.archetypeID
            meta.factionPresentation = meta.factionPresentation
                or faction
        end
    end
    local portrait = ActorPresentation.BuildPortrait(actor)
    local entry, reason = ActorProjection.ProjectActor(
        actor,
        now,
        {
            sourceID = spec.sourceID
                or Presentation.SOURCE_ID,
            provider = provider or lease.provider or actor.ownerMod,
            providerState = providerState,
            bodyID = lease.bodyID,
            position = position,
            journey = group and group.journey or nil,
            groupID = meta.groupID,
            communityID = meta.communityID,
            factionID = meta.factionID,
            factionName = meta.factionName,
            factionArchetypeID = meta.factionArchetypeID,
            factionPresentation = meta.factionPresentation,
            role = meta.role,
            markerID = spec.markerID or "npc",
            label = actor.identity
                and actor.identity.displayName
                or actor.actorId,
            capabilities = spec.capabilities or {
                inspect = true,
                select = true,
                track = true,
            },
            portrait = portrait,
        }
    )
    if not entry then return nil, reason end
    entry.positionSource = positionSource
    return entry
end

local function compareItemByActorId(left, right)
    return tostring(left.entry.actorID) < tostring(right.entry.actorID)
end

function Presentation.BuildBaseActorEntries(
    worldRegistry,
    actorRegistry,
    now,
    spec
)
    local playerScoped = Presentation.HasEntryFilters()
    if type(worldRegistry) ~= "table"
        or type(actorRegistry) ~= "table"
        or type(actorRegistry.List) ~= "function"
    then
        return {
            items = {},
            entries = {},
            playerScoped = playerScoped,
            worldRegistry = worldRegistry,
        }
    end

    spec = type(spec) == "table" and spec or {}
    local buildSpec = {}
    for key, value in pairs(spec) do buildSpec[key] = value end
    buildSpec._providers = providerList()
    buildSpec._factionCache = {}

    local groupsByActor = contextIndex(worldRegistry)
    local includeUnscoped = spec.includeUnscoped ~= false
    local items = {}
    for _, actor in ipairs(actorRegistry:List()) do
        local ext = affiliation(actor)
        local group = groupsByActor[tostring(actor.actorId)]
        local isSurvivorWorldActor = group ~= nil
            or ext.groupID ~= nil
            or ext.communityID ~= nil
            or ext.factionID ~= nil
        if isSurvivorWorldActor
            or (includeUnscoped and isExplicitlyProjectable(actor))
        then
            local entry = Presentation.BuildActorEntry(
                worldRegistry,
                actor,
                group,
                now,
                buildSpec
            )
            if entry then
                items[#items + 1] = {
                    entry = entry,
                    actor = actor,
                    group = group,
                }
            end
        end
    end
    PCUtil.sort(items, compareItemByActorId)
    local entries = {}
    for index = 1, #items do
        entries[index] = items[index].entry
    end
    return {
        items = items,
        entries = entries,
        playerScoped = playerScoped,
        worldRegistry = worldRegistry,
    }
end

function Presentation.FilterBaseActorEntries(prepared, player)
    if type(prepared) ~= "table" or type(prepared.items) ~= "table" then
        return {}
    end
    if not prepared.playerScoped then
        return prepared.entries or {}
    end
    local output = {}
    local items = prepared.items
    local worldRegistry = prepared.worldRegistry
    for index = 1, #items do
        local item = items[index]
        if passesEntryFilters(
            item.entry,
            item.actor,
            item.group,
            player,
            worldRegistry
        ) then
            output[#output + 1] = item.entry
        end
    end
    return output
end

function Presentation.BuildActorEntries(
    worldRegistry,
    actorRegistry,
    now,
    spec
)
    local prepared = Presentation.BuildBaseActorEntries(
        worldRegistry,
        actorRegistry,
        now,
        spec
    )
    return Presentation.FilterBaseActorEntries(prepared, spec and spec.player)
end

-- Reuse authoritative journey math for display only. Provider-owned physical
-- bodies never extrapolate from a group journey. Anchor the delta at the
-- snapshot time to preserve the server's per-member position/offset.
function Presentation.ProjectActorPosition(entry, now)
    local base = point(entry and entry.position)
    local raw = entry and entry.journey
    local at = finite(entry and entry.updatedAt)
    now = finite(now)
    if not base or entry.positionSource ~= "group"
        or entry.providerState == "materialized" or entry.providerState == "live"
        or type(raw) ~= "table" or at == nil or now == nil or now < at
        or type(raw.route) ~= "table" or finite(raw.distanceTotal) == nil
        or finite(raw.speed) == nil or raw.speed <= 0
    then return base end
    local Journey = require
        "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupJourney"
    local journey = Journey.Normalize(raw, raw.groupID or entry.groupID, at)
    if not journey or (finite(raw.distanceTotal) ~= nil
        and math.abs(journey.distanceTotal - raw.distanceTotal) > 0.01)
    then return base end -- A bounded/truncated route cannot be extrapolated safely.
    local previous = Journey.ProjectPosition(journey, at)
    local current = Journey.ProjectPosition(journey, now)
    if not previous or not current then return base end
    return { x = base.x + current.x - previous.x,
        y = base.y + current.y - previous.y,
        z = base.z + current.z - previous.z }
end

local function positionKey(position, precision)
    precision = math.max(1, math.floor(tonumber(precision) or 100))
    return tostring(math.floor(position.x * precision + 0.5))
        .. ":"
        .. tostring(math.floor(position.y * precision + 0.5))
        .. ":"
        .. tostring(math.floor((position.z or 0) * precision + 0.5))
end

function Presentation.SpreadOverlaps(entries, spec)
    spec = type(spec) == "table" and spec or {}
    local radius = math.max(
        0,
        finite(spec.radius, Presentation.DEFAULT_OVERLAP_RADIUS) or 0
    )
    local groups = {}
    local output = {}

    for _, entry in ipairs(type(entries) == "table" and entries or {}) do
        if type(entry) == "table"
            and type(entry.position) == "table"
        then
            local copy = Util.clone(entry)
            copy.canonicalPosition = Util.clone(entry.position)
            local key = positionKey(entry.position, spec.precision)
            groups[key] = groups[key] or {}
            groups[key][#groups[key] + 1] = copy
        end
    end

    for _, bucket in pairs(groups) do
        PCUtil.sort(bucket, compareByActorId)
        local count = #bucket
        for index, entry in ipairs(bucket) do
            entry.overlapIndex = index
            entry.overlapCount = count
            if count > 1 and radius > 0 then
                local angle = (index - 1)
                    * (math.pi * 2 / count)
                entry.position.x =
                    entry.canonicalPosition.x
                        + math.cos(angle) * radius
                entry.position.y =
                    entry.canonicalPosition.y
                        + math.sin(angle) * radius
            end
            output[#output + 1] = entry
        end
    end

    PCUtil.sort(output, compareByActorId)
    return output
end

function Presentation.JourneyPoints(entry)
    local journey = entry and entry.journey
    if type(journey) ~= "table" then return {} end
    local route = type(journey.route) == "table"
        and journey.route.points or nil
    if type(route) == "table" and #route >= 2 then
        return Util.clone(route)
    end
    local output = {}
    local origin = point(journey.origin)
    local destination = point(journey.destination)
    if origin then output[#output + 1] = origin end
    if destination then output[#output + 1] = destination end
    return output
end

function Presentation.NewSelection()
    return {
        selectedActorID = nil,
        highlightedActorID = nil,
        trackedActorID = nil,
        trackedActorIDs = {},
        revision = 0,
    }
end

local function updateSelection(state, field, actorID)
    state = type(state) == "table"
        and state or Presentation.NewSelection()
    actorID = actorID ~= nil and tostring(actorID) or nil
    if state[field] == actorID then return state, "unchanged" end
    state[field] = actorID
    state.revision =
        math.max(0, tonumber(state.revision) or 0) + 1
    return state, "changed"
end

function Presentation.SelectActor(state, actorID)
    return updateSelection(state, "selectedActorID", actorID)
end

function Presentation.HighlightActor(state, actorID)
    return updateSelection(state, "highlightedActorID", actorID)
end

function Presentation.TrackActor(state, actorID)
    state = type(state) == "table" and state or Presentation.NewSelection()
    state.trackedActorIDs = type(state.trackedActorIDs) == "table" and state.trackedActorIDs or {}
    local key = (actorID ~= nil and tostring(actorID) ~= "") and tostring(actorID) or nil
    if not key then
        if state.trackedActorID == nil and #state.trackedActorIDs == 0 then
            return state, "unchanged"
        end
        state.trackedActorID = nil
        state.trackedActorIDs = {}
        state.revision = math.max(0, tonumber(state.revision) or 0) + 1
        return state, "changed"
    end
    local exists = false
    for i = 1, #state.trackedActorIDs do
        if state.trackedActorIDs[i] == key then exists = true; break end
    end
    if not exists then
        state.trackedActorIDs[#state.trackedActorIDs + 1] = key
    end
    state.trackedActorID = key
    state.revision = math.max(0, tonumber(state.revision) or 0) + 1
    return state, "changed"
end

function Presentation.AddTrackedActor(state, actorID)
    return Presentation.TrackActor(state, actorID)
end

function Presentation.RemoveTrackedActor(state, actorID)
    state = type(state) == "table" and state or Presentation.NewSelection()
    state.trackedActorIDs = type(state.trackedActorIDs) == "table" and state.trackedActorIDs or {}
    local key = tostring(actorID or "")
    if key == "" then return state, "unchanged" end
    local removed = false
    for i = #state.trackedActorIDs, 1, -1 do
        if state.trackedActorIDs[i] == key then
            table.remove(state.trackedActorIDs, i)
            removed = true
        end
    end
    if state.trackedActorID == key then
        state.trackedActorID = state.trackedActorIDs[#state.trackedActorIDs] or nil
        removed = true
    end
    if removed then
        state.revision = math.max(0, tonumber(state.revision) or 0) + 1
        return state, "changed"
    end
    return state, "unchanged"
end

function Presentation.ResolveActor(entries, actorID)
    actorID = tostring(actorID or "")
    for _, entry in ipairs(type(entries) == "table" and entries or {}) do
        if tostring(entry.actorID or "") == actorID then
            return entry
        end
    end
    return nil
end

function Presentation.ResolveTracked(entries, state)
    return Presentation.ResolveActor(
        entries,
        state and state.trackedActorID
    )
end

return Presentation
