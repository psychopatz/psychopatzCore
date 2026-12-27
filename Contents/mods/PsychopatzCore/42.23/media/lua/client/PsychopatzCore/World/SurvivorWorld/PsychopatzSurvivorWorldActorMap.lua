-- Provider-neutral SurvivorWorld per-actor world-map renderer.
-- Owns canonical actor dots, hover, selection, tracking, and route drawing.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Client = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
local MapTracking = require "PsychopatzCore/World/PsychopatzMapTracking"
local Hover = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldMapHover"
local Host = require "PsychopatzCore/UI/Map/PsychopatzMapHost"
local HOVER_OWNER = "PsychopatzCore:SurvivorWorldActors"

local function compareByPriorityDesc(left, right)
    if left.priority == right.priority then return tostring(left.id) < tostring(right.id) end
    return (left.priority or 0) > (right.priority or 0)
end

local function compareByActorID(left, right)
    return tostring(left.actorID) < tostring(right.actorID)
end

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.SurvivorWorldActorMap = PsychopatzCore.SurvivorWorldActorMap or {}
local ActorMap = PsychopatzCore.SurvivorWorldActorMap

ActorMap.Enabled = ActorMap.Enabled ~= false
ActorMap.MarkerSize = tonumber(ActorMap.MarkerSize) or 9
ActorMap.RefreshMs = tonumber(ActorMap.RefreshMs) or 500
ActorMap.NetworkRefreshMs = tonumber(ActorMap.NetworkRefreshMs) or 1000
ActorMap.Decorators = ActorMap.Decorators or {}
ActorMap.Sources = ActorMap.Sources or {}
ActorMap.LastMarkers = ActorMap.LastMarkers or {}
ActorMap.EntryCache = ActorMap.EntryCache or nil
ActorMap.EntryCacheAt = ActorMap.EntryCacheAt or nil
ActorMap.MarkerCache = ActorMap.MarkerCache or nil
ActorMap.DisplayPos = ActorMap.DisplayPos or {}
ActorMap.INTERP_SNAP_DISTANCE_SQ = 600 * 600
ActorMap.INTERP_RATE = 7.5
ActorMap.DotTexture = ActorMap.DotTexture or (getTexture and getTexture("media/ui/circle.png") or nil)

local DEFAULT_COLOR = { r = 0.45, g = 0.82, b = 0.95, a = 1.0 }
local SELECTED_COLOR = { r = 1.0, g = 0.92, b = 0.35, a = 1.0 }
local TRACKED_COLOR = { r = 0.45, g = 1.0, b = 0.55, a = 1.0 }

ActorMap.Internal = ActorMap.Internal or {}
local I = ActorMap.Internal
I.Client = Client
I.Hover = Hover
I.HOVER_OWNER = HOVER_OWNER

function I.nowMs()
    if type(getTimestampMs) == "function" then
        local value = getTimestampMs()
        if tonumber(value) then return tonumber(value) end
    end
    if type(getTimeInMillis) == "function" then
        local value = getTimeInMillis()
        if tonumber(value) then return tonumber(value) end
    end
    return nil
end

local function sourceList()
    local output = {}
    for id, definition in pairs(ActorMap.Sources) do
        output[#output + 1] = { id = id, priority = tonumber(definition.priority) or 0, list = definition.list }
    end
    PC_Util.sort(output, compareByPriorityDesc)
    return output
end

local function projectedEntries()
    local now = I.nowMs()
    local cached, cachedAt = ActorMap.EntryCache, tonumber(ActorMap.EntryCacheAt)
    local refreshMs = math.max(0, tonumber(ActorMap.RefreshMs) or 500)
    if cached and type(cached.entries) == "table" and now ~= nil and cachedAt ~= nil
        and now >= cachedAt and now - cachedAt < refreshMs
    then return cached.entries end

    local entries, seen = {}, {}
    local function append(entry)
        if type(entry) ~= "table" then return end
        local actorID = tostring(entry.actorID or entry.id or entry.npcId or "")
        if actorID == "" or seen[actorID] then return end
        seen[actorID] = true
        entries[#entries + 1] = entry
    end

    for _, entry in ipairs(Client.ListActors(false) or {}) do append(entry) end
    for _, source in ipairs(sourceList()) do
        local ok, rows = pcall(source.list)
        if ok and type(rows) == "table" then
            for _, entry in ipairs(rows) do append(entry) end
        elseif not ok and PsychopatzCore and PsychopatzCore.LogWarn then
            PsychopatzCore.LogWarn("Actor map source failed id=" .. tostring(source.id) .. " error=" .. tostring(rows))
        end
    end

    ActorMap.EntryCache = { entries = entries, at = now }
    ActorMap.EntryCacheAt = now
    return entries
end

local function copyColor(value, fallback)
    value = type(value) == "table" and value or fallback
    return {
        r = tonumber(value.r) or fallback.r, g = tonumber(value.g) or fallback.g,
        b = tonumber(value.b) or fallback.b, a = tonumber(value.a) or fallback.a,
    }
end

local function decoratorList()
    local output = {}
    for id, definition in pairs(ActorMap.Decorators) do
        output[#output + 1] = { id = id, priority = tonumber(definition.priority) or 0, decorate = definition.decorate }
    end
    PC_Util.sort(output, compareByPriorityDesc)
    return output
end

function ActorMap.InvalidateCache()
    ActorMap.EntryCache, ActorMap.EntryCacheAt, ActorMap.MarkerCache = nil, nil, nil
    return true
end

function ActorMap.RegisterSource(id, definition)
    id = tostring(id or "")
    if id == "" or type(definition) ~= "table" or type(definition.list) ~= "function" then
        return false, "invalid_actor_map_source"
    end
    ActorMap.Sources[id] = { priority = tonumber(definition.priority) or 0, list = definition.list }
    ActorMap.InvalidateCache()
    return true, id
end

function ActorMap.UnregisterSource(id)
    id = tostring(id or "")
    if id == "" or ActorMap.Sources[id] == nil then return false end
    ActorMap.Sources[id] = nil
    ActorMap.InvalidateCache()
    return true
end

function ActorMap.RegisterDecorator(id, definition)
    id = tostring(id or "")
    if id == "" or type(definition) ~= "table" or type(definition.decorate) ~= "function" then
        return false, "invalid_actor_map_decorator"
    end
    ActorMap.MarkerCache = nil
    ActorMap.Decorators[id] = { priority = tonumber(definition.priority) or 0, decorate = definition.decorate }
    return true
end

function ActorMap.UnregisterDecorator(id)
    id = tostring(id or "")
    if id == "" or ActorMap.Decorators[id] == nil then return false end
    ActorMap.Decorators[id], ActorMap.MarkerCache = nil, nil
    return true
end

local function knowledgeGatedLabel(entry, actorID)
    if type(entry) == "table" and entry.label and tostring(entry.label) ~= "" then
        return tostring(entry.label)
    end
    local key = tostring(actorID or "")
    local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    if key ~= "" and akClient and type(akClient.Get) == "function" then
        local ok, snap = pcall(akClient.Get, key)
        if ok and type(snap) == "table" then
            local base
            if snap.nameKnown == true and snap.knownName and tostring(snap.knownName) ~= "" then
                base = tostring(snap.knownName)
            elseif snap.nicknameKnown == true and snap.knownNickname and tostring(snap.knownNickname) ~= "" then
                base = tostring(snap.knownNickname)
            end
            local role = (snap.roleKnown == true and snap.knownRoleLabel and tostring(snap.knownRoleLabel) ~= "")
                and tostring(snap.knownRoleLabel) or nil
            if base and role then return base .. " | " .. role end
            if base then return base end
            if role then return "Stranger | " .. role end
        end
    end
    return "Stranger"
end

local function decorate(entry, decorators)
    local actorID = entry and (entry.actorID or entry.id or entry.npcId) or nil
    local defaultLabel = knowledgeGatedLabel(entry, actorID)
    local style = {
        label = defaultLabel, color = copyColor(DEFAULT_COLOR, DEFAULT_COLOR),
        size = ActorMap.MarkerSize, visible = true, showLabel = entry.showLabel == true,
        icon = entry.icon, banner = entry.banner, badge = entry.badge,
        subtitle = entry.subtitle, hoverMetadata = entry.hoverMetadata,
    }
    for _, definition in ipairs(decorators or {}) do
        local ok, result = pcall(definition.decorate, entry, style)
        if ok and type(result) == "table" then style = result end
    end
    style.color = copyColor(style.color, DEFAULT_COLOR)
    style.size = math.max(5, tonumber(style.size) or ActorMap.MarkerSize)
    style.label = tostring(style.label or defaultLabel)
    return style
end

function ActorMap.BuildMarkers()
    if Client.RequestActorsIfDue then Client.RequestActorsIfDue(ActorMap.NetworkRefreshMs) end
    local selection = Client.Selection or {}
    local selected = selection.selectedActorID and tostring(selection.selectedActorID) or nil
    local trackingRev = MapTracking and type(MapTracking.GetRevision) == "function"
        and MapTracking.GetRevision() or 0
    local focusedID = MapTracking and type(MapTracking.GetFocus) == "function"
        and MapTracking.GetFocus() or nil
    local trackedObj = Client.GetTracked and Client.GetTracked() or nil
    local tracked = trackedObj and tostring(trackedObj.actorID or "") or nil
    local debugAll = Client.IsDebugPresentationEnabled and Client.IsDebugPresentationEnabled() == true
    local displayMod = PsychopatzCore and PsychopatzCore.MapDisplaySettings or nil
    local displayRev = displayMod and type(displayMod.GetRevision) == "function"
        and displayMod.GetRevision() or 0
    local namesGlobal = displayMod and type(displayMod.AreNamesVisible) == "function"
        and displayMod.AreNamesVisible() == true or false
    local entries, now, cache = projectedEntries(), I.nowMs(), ActorMap.MarkerCache
    if cache and cache.entries == entries and cache.selected == selected
        and cache.tracked == tracked and cache.trackingRev == trackingRev
        and cache.focusedID == focusedID and cache.debugAll == debugAll
        and cache.displayRev == displayRev
        and now ~= nil and cache.at ~= nil and now >= cache.at
        and now - cache.at < math.max(0, tonumber(ActorMap.RefreshMs) or 500)
    then return cache.markers end

    local markers, decorators = {}, decoratorList()
    local proxRadius = MapTracking and type(MapTracking.GetVisualProximityRadius) == "function"
        and MapTracking.GetVisualProximityRadius() or 55
    local proxRadiusSq = proxRadius * proxRadius
    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer()) or nil
    local px = player and type(player.getX) == "function" and tonumber(player:getX()) or nil
    local py = player and type(player.getY) == "function" and tonumber(player:getY()) or nil

    for _, entry in ipairs(entries) do
        local position = entry and entry.position or nil
        if not position and entry and tonumber(entry.x) and tonumber(entry.y) then
            position = { x = tonumber(entry.x), y = tonumber(entry.y), z = tonumber(entry.z) or 0 }
        end
        if position and tonumber(position.x) and tonumber(position.y) then
            local actorID = tostring(entry.actorID or entry.id or entry.npcId or "")
            local pin = (MapTracking and MapTracking.GetPin and MapTracking.GetPin(actorID)) or nil
            local isTrackedRaw = (pin ~= nil)
                or (Client.IsTracked and Client.IsTracked(actorID) == true)
                or (tracked == actorID)
            local isTrackedVisible = false
            if isTrackedRaw then
                if pin and MapTracking and type(MapTracking.IsPinVisibleByRadio) == "function" then
                    isTrackedVisible = MapTracking.IsPinVisibleByRadio(pin, { x = tonumber(position.x), y = tonumber(position.y) }, { player = player }) == true
                else
                    isTrackedVisible = true
                end
            end
            local inLocalProximity = false
            if proxRadius > 0 and px and py then
                local dx = tonumber(position.x) - px
                local dy = tonumber(position.y) - py
                inLocalProximity = (dx * dx + dy * dy) <= proxRadiusSq
            end

            -- Strict Map Fog-of-War: in normal gameplay, hide distant untracked
            -- actors (and hide radio-tracked pins when radio is OFF / OOR!).
            if debugAll or isTrackedVisible or inLocalProximity then
                local style = decorate(entry, decorators)
                if style.visible ~= false then
                    local isSelected = selected == actorID
                    local isTracked = isTrackedVisible
                    local isFocused = isTracked and focusedID == actorID
                    -- Preserve the actor's true role color (Gold Trader, Emerald Colonist,
                    -- Sky Contact, Crimson Hostile) instead of turning every tracked actor
                    -- green; radio tracking is signified by the distinct Radio Cyan ring.
                    markers[#markers + 1] = {
                        actorID = actorID, entry = entry, position = position,
                        label = style.label,
                        color = isSelected and SELECTED_COLOR or style.color,
                        icon = style.icon, banner = style.banner, badge = style.badge,
                        subtitle = style.subtitle, hoverMetadata = style.hoverMetadata,
                        showLabel = style.showLabel == true or namesGlobal == true,
                        size = isTracked and math.max(style.size, 12)
                            or isSelected and math.max(style.size, 12) or style.size,
                        selected = isSelected, tracked = isTracked, focused = isFocused,
                    }
                end
            end
        end
    end
    PC_Util.sort(markers, compareByActorID)
    ActorMap.MarkerCache = {
        entries = entries, selected = selected, tracked = tracked,
        trackingRev = trackingRev, focusedID = focusedID, debugAll = debugAll,
        displayRev = displayRev, at = now, markers = markers,
    }
    return markers
end

local function markerPresence(entry, metadata)
    local state = entry and (entry.presenceState or entry.providerState)
    if state == nil or tostring(state) == "" then state = metadata and (metadata.presence or metadata.providerState) end
    state = string.lower(tostring(state or ""))
    if state == "materialized" or state == "physical" or state == "live" then return "materialized" end
    if state == "abstract" or state == "remote" or state == "virtual" then return "abstract" end
    if entry and entry.bodyID then return "materialized" end
    return "unknown"
end

function ActorMap.DescribeMarker(marker)
    if type(marker) ~= "table" then return nil end
    local entry = marker.entry or marker
    local metadata = type(marker.hoverMetadata) == "table" and marker.hoverMetadata or {}
    local actorID = tostring(marker.actorID or entry.actorID or entry.id or entry.npcId or "")
    if actorID == "" then return nil end
    local presence = markerPresence(entry, metadata)
    local journey = entry.journey or {}
    local route = journey.route or entry.route
    local routePoints = route and route.points or route
    return {
        kind = "actor", source = "PsychopatzCore:SurvivorWorldActors",
        actorID = actorID, id = actorID,
        label = marker.label or entry.label or entry.displayName or entry.name or actorID,
        position = entry.position or marker.position,
        provider = entry.provider or metadata.provider,
        providerState = entry.providerState or metadata.providerState,
        presence = presence, materialized = presence == "materialized",
        bodyID = entry.bodyID or metadata.bodyID, traderID = metadata.traderID,
        groupID = entry.groupID or metadata.groupID, communityID = entry.communityID or metadata.communityID,
        actorSource = entry.sourceID or metadata.sourceID,
        journeyID = journey.id or journey.journeyID or entry.journeyID,
        journeyState = journey.state or entry.journeyState,
        routeAvailable = type(routePoints) == "table" and #routePoints > 0,
        rendered = marker.visible ~= false,
    }
end

function ActorMap.ListDiagnostics()
    local output = {}
    for _, marker in ipairs(ActorMap.BuildMarkers() or {}) do
        local row = ActorMap.DescribeMarker(marker)
        if row then output[#output + 1] = row end
    end
    return output
end

do local _m = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldActorMap_Render"; _m.attach(ActorMap) end

Host.Overlays.Register("PsychopatzCore:SurvivorWorldActors", {
    order = 85, render = ActorMap.Render, enabled = function() return ActorMap.Enabled end,
})

Host.Events.Register("PsychopatzCore:SurvivorWorldActors", {
    order = 60,
    onMouseDown = function(_, x, y)
        local hit = ActorMap.FindMarkerAt(x, y, 2)
        if not hit then return false end
        if Client.SetSelected then Client.SetSelected(hit.actorID) end
        return true
    end,
    onClose = function(map)
        if Client.SetSelected then Client.SetSelected(nil) end
        if Client.SetHighlighted then Client.SetHighlighted(nil) end
        if Hover and Hover.Hide then Hover.Hide(map) end
        ActorMap.LastMarkers = {}
        return false
    end,
})

Host.Contexts.Register("PsychopatzCore:SurvivorWorldActors", {
    order = 60,
    available = function(_, x, y)
        return Client.IsDebugPresentationEnabled
            and Client.IsDebugPresentationEnabled() == true
            and ActorMap.FindMarkerAt(x, y, 3) ~= nil
    end,
    augment = function(_, context, x, y)
        if not (Client.IsDebugPresentationEnabled and Client.IsDebugPresentationEnabled() == true) then
            return false
        end
        local hit = ActorMap.FindMarkerAt(x, y, 3)
        if not hit or not context or not context.addOption then return false end
        local alreadyTracked = (Client.IsTracked and Client.IsTracked(hit.actorID) == true)
            or ((Client.GetTracked and Client.GetTracked() and tostring(Client.GetTracked().actorID or "") or "") == hit.actorID)
        local label = tostring(hit.marker.label or "Stranger")
        context:addOption(
            alreadyTracked and ("Stop tracking " .. label) or ("Track " .. label),
            nil,
            function()
                if Client.ToggleTracked then
                    Client.ToggleTracked(hit.actorID, { pinnedBy = "manual" })
                elseif Client.SetTracked then
                    local nextTarget = nil
                    if not alreadyTracked then nextTarget = hit.actorID end
                    Client.SetTracked(nextTarget)
                end
            end
        )
        return true
    end,
})

return ActorMap
