-- Pin resolution, radio/portrait projection, and map-event pinning for MapTracking.
-- Loaded by PsychopatzMapTracking.lua; attaches resolution and event APIs to PsychopatzCore.MapTracking.

local SpatialRelation = PsychopatzCore and PsychopatzCore.SpatialRelation
    or require "PsychopatzCore/Spatial/PsychopatzSpatialRelation"
local MapEventTypes = PsychopatzCore and PsychopatzCore.MapEventTypes
    or require "PsychopatzCore/World/MapEvents/PsychopatzMapEventTypes"

PsychopatzCore = PsychopatzCore or {}
local Tracking = PsychopatzCore.MapTracking or {}
PsychopatzCore.MapTracking = Tracking
local I = Tracking.Internal

local trim = I.trim
local copyColor = I.copyColor
local DEFAULT_PIN_COLORS = I.DEFAULT_PIN_COLORS
local DIRECTION_ABBR = I.DIRECTION_ABBR

local function knowledgeGatedActorLabel(actorID)
    local key = trim(actorID)
    if key == "" then return "Stranger" end
    local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    if akClient and type(akClient.Get) == "function" then
        local ok, snap = pcall(akClient.Get, key)
        if ok and type(snap) == "table" then
            local base
            if snap.nameKnown == true and snap.knownName and trim(snap.knownName) ~= "" then
                base = trim(snap.knownName)
            elseif snap.nicknameKnown == true and snap.knownNickname and trim(snap.knownNickname) ~= "" then
                base = trim(snap.knownNickname)
            end
            local role = (snap.roleKnown == true and snap.knownRoleLabel and trim(snap.knownRoleLabel) ~= "")
                and trim(snap.knownRoleLabel) or nil
            if base and role then return base .. " | " .. role end
            if base then return base end
            if role then return "Stranger | " .. role end
        end
    end
    return "Stranger"
end

local function formatBearingAndDistance(origin, targetX, targetY)
    if type(origin) ~= "table" or tonumber(origin.x) == nil or tonumber(origin.y) == nil
        or tonumber(targetX) == nil or tonumber(targetY) == nil
    then
        return nil, nil, nil
    end
    local rel = SpatialRelation and type(SpatialRelation.Between) == "function"
        and SpatialRelation.Between(
            { x = tonumber(origin.x), y = tonumber(origin.y), z = tonumber(origin.z) or 0 },
            { x = tonumber(targetX), y = tonumber(targetY), z = 0 },
            { sameAreaThreshold = 1.0 }
        ) or nil
    if not rel then return nil, nil, nil end
    local dist = tonumber(rel.horizontalDistance) or 0
    local bearing = DIRECTION_ABBR[rel.direction8] or "HERE"
    if rel.sameArea or dist < 1 then
        return "HERE", "0m", 0
    end
    local band
    if dist < 100 then
        band = string.format("~%dm", math.max(10, math.floor(dist / 10 + 0.5) * 10))
    elseif dist < 1000 then
        band = string.format("~%dm", math.floor(dist / 50 + 0.5) * 50)
    else
        band = string.format("~%.1fkm", dist / 1000)
    end
    return bearing, band, dist
end

local function currentPlayerOrigin(context)
    if type(context) == "table" and type(context.playerPos) == "table" then
        return context.playerPos
    end
    local p = (type(context) == "table" and context.player)
        or (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer())
        or nil
    if p and type(p.getX) == "function" and type(p.getY) == "function" then
        local okX, px = pcall(p.getX, p)
        local okY, py = pcall(p.getY, p)
        if okX and okY and tonumber(px) and tonumber(py) then
            return { x = tonumber(px), y = tonumber(py), z = 0 }
        end
    end
    return nil
end

function Tracking.ResolvePin(pin, context)
    if type(pin) ~= "table" then return nil end
    context = type(context) == "table" and context or {}
    local swClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
    local actorEntry = nil
    local nowH = I.currentWorldAgeHours()
    if pin.kind == "actor" and pin.actorID and swClient and type(swClient.GetActor) == "function" then
        local okA, a = pcall(swClient.GetActor, pin.actorID)
        if okA and type(a) == "table" then actorEntry = a end
    end

    local pos = nil
    if actorEntry and swClient and type(swClient.GetProjectedActorPosition) == "function" then
        local okP, projPos = pcall(swClient.GetProjectedActorPosition, actorEntry, nowH)
        if okP and type(projPos) == "table" then pos = projPos end
    end
    pos = pos or (actorEntry and actorEntry.position or nil)
    local x = tonumber(pos and pos.x) or tonumber(pin.x)
    local y = tonumber(pos and pos.y) or tonumber(pin.y)
    local z = tonumber(pos and pos.z) or tonumber(pin.z) or 0

    local baseLabel
    if pin.kind == "actor" then
        baseLabel = knowledgeGatedActorLabel(pin.actorID or pin.id)
    else
        baseLabel = tostring(pin.label or pin.id)
    end

    local resolved = {
        id = pin.id,
        kind = pin.kind,
        actorID = pin.actorID,
        category = pin.category,
        pinnedBy = pin.pinnedBy,
        label = baseLabel,
        subtitle = pin.subtitle,
        status = pin.status,
        frequencyKhz = pin.frequencyKhz,
        x = x,
        y = y,
        z = z,
        color = copyColor(pin.color, DEFAULT_PIN_COLORS[pin.category] or DEFAULT_PIN_COLORS.survivor),
        focused = Tracking.GetFocus() == pin.id,
        actorEntry = actorEntry,
        meta = pin.meta,
    }

    for i = 1, #Tracking._providerOrder do
        local prov = Tracking._providers[Tracking._providerOrder[i]]
        if prov and type(prov.resolve) == "function" then
            local okP, patch = pcall(prov.resolve, pin, resolved, context)
            if okP and type(patch) == "table" then
                if patch.label ~= nil and tostring(patch.label) ~= "" then resolved.label = tostring(patch.label) end
                if patch.category ~= nil and tostring(patch.category) ~= "" then resolved.category = string.lower(tostring(patch.category)) end
                if patch.subtitle ~= nil then resolved.subtitle = patch.subtitle end
                if patch.status ~= nil then resolved.status = patch.status end
                if patch.frequencyKhz ~= nil then resolved.frequencyKhz = tonumber(patch.frequencyKhz) end
                if tonumber(patch.x) ~= nil and tonumber(patch.y) ~= nil then
                    resolved.x = tonumber(patch.x)
                    resolved.y = tonumber(patch.y)
                    if tonumber(patch.z) ~= nil then resolved.z = tonumber(patch.z) end
                end
                if type(patch.color) == "table" then
                    resolved.color = copyColor(patch.color, resolved.color)
                end
                if type(patch.portraitSpec) == "table" then
                    resolved.portraitSpec = patch.portraitSpec
                end
                if patch.presence ~= nil then
                    resolved.presence = tostring(patch.presence)
                end
            end
        end
    end

    local origin = currentPlayerOrigin(context)
    local bearing, distBand, dist = formatBearingAndDistance(origin, resolved.x, resolved.y)
    resolved.bearing = bearing
    resolved.distBand = distBand
    resolved.distance = dist
    resolved.expiresAtHours = pin.expiresAtHours
    resolved.isAutoManaged = Tracking.IsAutoManaged(pin)
    resolved.requiresRadio = Tracking.RequiresRadio(pin)
    if pin.expiresAtHours ~= nil and nowH ~= nil then
        resolved.remainingHours = math.max(0, pin.expiresAtHours - nowH)
    else
        resolved.remainingHours = nil
    end
    return resolved
end

function Tracking.IsPinVisibleByRadio(pin, resolved, context)
    if not Tracking.RequiresRadio(pin) then return true, "non_radio" end
    context = type(context) == "table" and context or {}
    if context.ignoreRadioGate == true then return true, "bypassed" end
    local rds = PsychopatzCore and PsychopatzCore.RadioDeviceState or nil
    if not rds or type(rds.ResolveRadioLink) ~= "function" then
        return true, "no_radio_state"
    end
    local p = context.player
        or (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer())
        or nil
    if not p then return true, "no_player" end
    local link = rds.ResolveRadioLink(p, resolved and resolved.x or pin.x, resolved and resolved.y or pin.y)
    if not link or link.active ~= true then
        return false, link and link.reason or "radio_off"
    end
    if link.inRange ~= true then
        return false, "out_of_range"
    end
    return true, link.viaRepeater and "via_repeater" or "direct"
end

function Tracking.ResolvePortraitSpec(pin, resolved)
    if type(pin) ~= "table" and type(resolved) ~= "table" then return nil end
    local kind = tostring((resolved and resolved.kind) or (pin and pin.kind) or "")
    if kind ~= "actor" then return nil end
    if type(resolved) == "table" and type(resolved.portraitSpec) == "table" then
        return resolved.portraitSpec
    end
    local meta = (resolved and resolved.meta) or (pin and pin.meta)
    if type(meta) == "table" and type(meta.portraitSpec) == "table" then
        return meta.portraitSpec
    end
    local entry = resolved and resolved.actorEntry or nil
    local actorID = tostring((resolved and resolved.actorID) or (pin and pin.actorID) or (pin and pin.id) or "")
    local swClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
    if not entry and actorID ~= "" and swClient and type(swClient.GetActor) == "function" then
        local okA, a = pcall(swClient.GetActor, actorID)
        if okA and type(a) == "table" then entry = a end
    end
    if type(entry) ~= "table" then return nil end
    local hover = PsychopatzCore and PsychopatzCore.SurvivorWorldMapHover or nil
    if hover and type(hover.Providers) == "table" then
        local provID = tostring(entry.knowledgeProvider or entry.hoverProvider or entry.provider or "")
        local adapter = provID ~= "" and hover.Providers[provID] or nil
        if adapter and type(adapter.getPortraitSpec) == "function" then
            local okP, spec = pcall(adapter.getPortraitSpec, entry)
            if okP and type(spec) == "table" then return spec end
        end
    end
    if swClient and type(swClient.GetPortraitSpec) == "function" then
        local okS, spec = pcall(swClient.GetPortraitSpec, entry)
        if okS and type(spec) == "table" then return spec end
    end
    return nil
end

function Tracking.ResolveAll(filter, context)
    local pins = Tracking.ListPins(filter)
    context = type(context) == "table" and context or {}
    local enforceRadio = context.enforceRadio == true
    local out = {}
    for i = 1, #pins do
        local row = Tracking.ResolvePin(pins[i], context)
        if row then
            if enforceRadio then
                local vis, reason = Tracking.IsPinVisibleByRadio(pins[i], row, context)
                row.radioVisible = vis
                row.radioReason = reason
                if vis then out[#out + 1] = row end
            else
                out[#out + 1] = row
            end
        end
    end
    return out
end

function Tracking.RegisterEventType(eventType, def)
    return MapEventTypes.Register(eventType, def)
end

function Tracking.RegisterEventTypes(defsMap)
    return MapEventTypes.RegisterMany(defsMap)
end

function Tracking.UnregisterEventType(eventType)
    return MapEventTypes.Unregister(eventType)
end

function Tracking.ListEventTypes()
    return MapEventTypes.List()
end

function Tracking.GetEventTypeDefaults(eventType)
    return MapEventTypes.GetOrDefault(eventType)
end

function Tracking.PinEvent(spec)
    if type(spec) ~= "table" then return nil, "invalid_spec" end
    local x = tonumber(spec.x)
    local y = tonumber(spec.y)
    if x == nil or y == nil then return nil, "missing_coords" end
    local z = tonumber(spec.z) or 0

    local rawEventType = string.lower(tostring(spec.eventType or spec.subtype or "event"))
    local resolvedType = MapEventTypes.ResolveID(rawEventType) or rawEventType
    local defaults = MapEventTypes.GetOrDefault(resolvedType)

    local rawId = spec.id or spec.eventID or spec.signalID
    if rawId == nil or tostring(rawId) == "" then
        rawId = string.format("%s_%d_%d", resolvedType, math.floor(x + 0.5), math.floor(y + 0.5))
    end
    local pinID = tostring(rawId)
    if not string.find(pinID, "^event:") then
        pinID = "event:" .. pinID
    end

    local expiresAtHours = tonumber(spec.expiresAtHours)
    local ttl = tonumber(spec.ttlHours)
    if ttl == nil and tonumber(defaults.ttlHours) ~= nil then
        ttl = tonumber(defaults.ttlHours)
    end
    if expiresAtHours == nil and ttl ~= nil and ttl > 0 then
        local nowH = I.currentWorldAgeHours()
        if nowH ~= nil then
            expiresAtHours = nowH + ttl
        end
    end

    local meta = {}
    if type(spec.meta) == "table" then
        for k, v in pairs(spec.meta) do
            if type(v) == "string" or type(v) == "number" or type(v) == "boolean" then
                meta[k] = v
            end
        end
    end
    meta.eventType = resolvedType
    meta.markerIcon = tostring(spec.markerIcon or meta.markerIcon or defaults.markerIcon or "raid.png")
    if spec.requiresRadio ~= nil then
        meta.requiresRadio = spec.requiresRadio == true
    elseif meta.requiresRadio == nil then
        meta.requiresRadio = defaults.requiresRadio == true
    end
    local radius = tonumber(spec.radius)
    if radius == nil and tonumber(defaults.radius) ~= nil then
        radius = tonumber(defaults.radius)
    end
    if radius ~= nil and radius > 0 then
        meta.radius = radius
    end
    if spec.arrivalDistance ~= nil and tonumber(spec.arrivalDistance) ~= nil then
        meta.arrivalDistance = math.max(1, tonumber(spec.arrivalDistance))
    elseif meta.arrivalDistance == nil then
        meta.arrivalDistance = defaults.arrivalDistance or 18
    end
    if spec.unpinOnArrival ~= nil then
        meta.unpinOnArrival = spec.unpinOnArrival == true
    elseif meta.unpinOnArrival == nil then
        meta.unpinOnArrival = defaults.unpinOnArrival ~= false
    end
    if spec.source ~= nil then
        meta.source = tostring(spec.source)
    elseif meta.source == nil and defaults.source ~= nil then
        meta.source = tostring(defaults.source)
    end

    local color = type(spec.color) == "table" and spec.color or defaults.color or DEFAULT_PIN_COLORS.event
    local resolvedLabel = (spec.label ~= nil and spec.label ~= "")
        and MapEventTypes.ResolveText(spec.label)
        or MapEventTypes.ResolveText(defaults.label)
    local subtitle = spec.subtitle ~= nil
        and MapEventTypes.ResolveText(spec.subtitle)
        or MapEventTypes.ResolveText(defaults.subtitle)
    local pin, err = Tracking.Pin({
        id = pinID,
        kind = "event",
        category = "event",
        label = resolvedLabel,
        subtitle = subtitle,
        status = spec.status and tostring(spec.status) or nil,
        x = x,
        y = y,
        z = z,
        color = color,
        frequencyKhz = tonumber(spec.frequencyKhz),
        pinnedBy = tostring(spec.pinnedBy or "event"),
        expiresAtHours = expiresAtHours,
        meta = meta,
    })
    if not pin then
        return nil, err
    end

    if spec.focus == true then
        Tracking.SetFocus(pin.id)
    end

    if spec.navigate == true then
        local nav = PsychopatzCore and PsychopatzCore.MapTrackingNavigator or nil
        if nav and type(nav.StartNavigation) == "function" then
            pcall(nav.StartNavigation, pin.id)
        end
    end

    return pin
end

return Tracking
