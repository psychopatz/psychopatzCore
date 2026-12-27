-- Reusable Core Multi-Pin Map Tracking Primitive.
--
-- Shared across DynamicTrading, ProjectHoomans, and future Quest/Fetch/Courier
-- addons. Owns bounded multi-target pin storage (actors, objectives, waypoints),
-- focused-target selection, pluggable domain metadata providers, and strict
-- knowledge-gated actor label resolution so no mod duplicates map tracking state.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local SpatialRelation = PsychopatzCore and PsychopatzCore.SpatialRelation
    or require "PsychopatzCore/Spatial/PsychopatzSpatialRelation"

PsychopatzCore = PsychopatzCore or {}
local Tracking = PsychopatzCore.MapTracking or {}
PsychopatzCore.MapTracking = Tracking

Tracking.SCHEMA_VERSION = 1
Tracking.MAX_PINS = 16
Tracking._pins = Tracking._pins or {}
Tracking._order = Tracking._order or {}
Tracking._focusID = Tracking._focusID or nil
Tracking._revision = tonumber(Tracking._revision) or 0
Tracking._providers = Tracking._providers or {}
Tracking._providerOrder = Tracking._providerOrder or {}
Tracking._listeners = Tracking._listeners or {}

local DEFAULT_PIN_COLORS = {
    trader = { r = 0.95, g = 0.78, b = 0.22, a = 1.0 },
    colonist = { r = 0.30, g = 0.96, b = 0.58, a = 1.0 },
    companion = { r = 0.35, g = 0.88, b = 1.00, a = 1.0 },
    survivor = { r = 0.45, g = 1.00, b = 0.55, a = 1.0 },
    base = { r = 0.32, g = 0.78, b = 1.00, a = 1.0 },
    quest = { r = 0.98, g = 0.62, b = 0.20, a = 1.0 },
    objective = { r = 0.98, g = 0.62, b = 0.20, a = 1.0 },
    waypoint = { r = 0.65, g = 0.85, b = 1.00, a = 1.0 },
}

Tracking.DEFAULT_RADIO_DURATION_HOURS = 2.0
Tracking.HAM_DURATION_MULT = 1.75
Tracking.DEFAULT_VISUAL_PROXIMITY_RADIUS = 55

function Tracking.GetRadioTrackingDurationHours(isHam)
    local vars = SandboxVars and SandboxVars.PsychopatzCore or nil
    local raw = vars and tonumber(vars.RadioTrackingDurationHours) or nil
    local hours = (raw ~= nil) and math.max(0, raw) or Tracking.DEFAULT_RADIO_DURATION_HOURS
    if hours <= 0 then
        return nil -- 0 = Permanent tracking
    end
    if isHam == true then
        return hours * Tracking.HAM_DURATION_MULT
    end
    return hours
end

function Tracking.GetVisualProximityRadius()
    local vars = SandboxVars and SandboxVars.PsychopatzCore or nil
    local raw = vars and tonumber(vars.MapVisualProximityRadius) or nil
    if raw ~= nil then
        return math.max(0, math.floor(raw))
    end
    return Tracking.DEFAULT_VISUAL_PROXIMITY_RADIUS
end

function Tracking.RequiresRadio(pin)
    if type(pin) ~= "table" then return false end
    if pin.meta and pin.meta.requiresRadio == false then return false end
    local cat = string.lower(tostring(pin.category or ""))
    if cat == "base" or cat == "waypoint" or cat == "quest" or cat == "objective" then
        return false
    end
    return pin.kind == "actor" or cat == "trader" or cat == "survivor" or cat == "colonist" or cat == "companion"
end

function Tracking.IsAutoManaged(pin)
    if type(pin) ~= "table" then return false end
    local pb = tostring(pin.pinnedBy or "")
    return pb == "auto_colonist" or pb == "auto_base"
end

local DIRECTION_ABBR = {
    SAME_AREA = "HERE",
    NORTH = "N",
    NORTHEAST = "NE",
    EAST = "E",
    SOUTHEAST = "SE",
    SOUTH = "S",
    SOUTHWEST = "SW",
    WEST = "W",
    NORTHWEST = "NW",
    north = "N",
    northeast = "NE",
    east = "E",
    southeast = "SE",
    south = "S",
    southwest = "SW",
    west = "W",
    northwest = "NW",
    here = "HERE",
}

local function trim(v)
    local s = tostring(v or "")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

local function copyColor(c, fallback)
    local src = type(c) == "table" and c or fallback
    return {
        r = tonumber(src and src.r) or 0.45,
        g = tonumber(src and src.g) or 1.0,
        b = tonumber(src and src.b) or 0.55,
        a = tonumber(src and src.a) or 1.0,
    }
end

local function compareProviderPriorityDesc(a, b)
    local pa = Tracking._providers[a] and tonumber(Tracking._providers[a].priority) or 0
    local pb = Tracking._providers[b] and tonumber(Tracking._providers[b].priority) or 0
    if pa ~= pb then return pa > pb end
    return tostring(a) < tostring(b)
end

local function notifyChange(eventKind, pinID)
    Tracking._revision = (tonumber(Tracking._revision) or 0) + 1
    for _, fn in pairs(Tracking._listeners) do
        if type(fn) == "function" then
            pcall(fn, eventKind, pinID, Tracking._revision)
        end
    end
end

function Tracking.GetRevision()
    return tonumber(Tracking._revision) or 0
end

function Tracking.Subscribe(listenerID, fn)
    local key = trim(listenerID)
    if key == "" or type(fn) ~= "function" then return false end
    Tracking._listeners[key] = fn
    return true
end

function Tracking.Unsubscribe(listenerID)
    local key = trim(listenerID)
    if key == "" then return false end
    Tracking._listeners[key] = nil
    return true
end

function Tracking.RegisterMetadataProvider(providerID, spec)
    local id = trim(providerID)
    if id == "" or type(spec) ~= "table" or type(spec.resolve) ~= "function" then
        return false, "invalid_tracking_provider"
    end
    Tracking._providers[id] = {
        id = id,
        priority = tonumber(spec.priority) or 50,
        resolve = spec.resolve,
    }
    local exists = false
    for i = 1, #Tracking._providerOrder do
        if Tracking._providerOrder[i] == id then exists = true; break end
    end
    if not exists then
        Tracking._providerOrder[#Tracking._providerOrder + 1] = id
    end
    PCUtil.sort(Tracking._providerOrder, compareProviderPriorityDesc)
    return true, id
end

function Tracking.UnregisterMetadataProvider(providerID)
    local id = trim(providerID)
    if id == "" or not Tracking._providers[id] then return false end
    Tracking._providers[id] = nil
    for i = #Tracking._providerOrder, 1, -1 do
        if Tracking._providerOrder[i] == id then
            table.remove(Tracking._providerOrder, i)
        end
    end
    return true
end

local function removeOrderID(id)
    for i = #Tracking._order, 1, -1 do
        if Tracking._order[i] == id then
            table.remove(Tracking._order, i)
        end
    end
end

local function normalizePinSpec(specOrID, options)
    options = type(options) == "table" and options or {}
    local raw
    if type(specOrID) == "table" then
        raw = specOrID
    else
        local key = trim(specOrID)
        if key == "" then return nil end
        raw = {
            id = key,
            kind = options.kind or "actor",
            actorID = (options.kind == nil or options.kind == "actor") and key or options.actorID,
        }
    end
    local id = trim(raw.id or raw.actorID)
    if id == "" then return nil end
    local kind = string.lower(trim(raw.kind or options.kind or (raw.actorID and "actor" or "objective")))
    if kind ~= "actor" and kind ~= "objective" and kind ~= "waypoint" then
        kind = "objective"
    end
    local actorID = kind == "actor" and trim(raw.actorID or id) or (raw.actorID and trim(raw.actorID) or nil)
    local category = string.lower(trim(raw.category or options.category or (kind == "actor" and "survivor" or kind)))
    if category == "" then category = (kind == "actor" and "survivor" or kind) end
    local pinnedBy = string.lower(trim(raw.pinnedBy or options.pinnedBy or "manual"))
    if pinnedBy == "" then pinnedBy = "manual" end
    return {
        id = id,
        kind = kind,
        actorID = actorID,
        category = category,
        label = raw.label or options.label or nil,
        subtitle = raw.subtitle or options.subtitle or nil,
        status = raw.status or options.status or nil,
        x = tonumber(raw.x ~= nil and raw.x or options.x),
        y = tonumber(raw.y ~= nil and raw.y or options.y),
        z = tonumber(raw.z ~= nil and raw.z or options.z) or 0,
        color = raw.color or options.color or nil,
        frequencyKhz = tonumber(raw.frequencyKhz ~= nil and raw.frequencyKhz or options.frequencyKhz),
        pinnedBy = pinnedBy,
        expiresAtHours = tonumber(raw.expiresAtHours ~= nil and raw.expiresAtHours or options.expiresAtHours),
        meta = type(raw.meta) == "table" and raw.meta or (type(options.meta) == "table" and options.meta or nil),
    }
end

local function currentWorldAgeHours()
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        local ok, h = pcall(sig.GetWorldAgeHours)
        if ok and tonumber(h) ~= nil then return tonumber(h) end
    end
    if type(getGameTime) == "function" then
        local okG, gt = pcall(getGameTime)
        if okG and gt and type(gt.getWorldAgeHours) == "function" then
            local okH, h = pcall(gt.getWorldAgeHours, gt)
            if okH and tonumber(h) ~= nil then return tonumber(h) end
        end
    end
    return nil
end

function Tracking.PruneExpired(nowHours)
    local nowH = tonumber(nowHours) or currentWorldAgeHours()
    if nowH == nil or nowH <= 0 then return 0 end
    local removed = 0
    for i = #Tracking._order, 1, -1 do
        local id = Tracking._order[i]
        local pin = Tracking._pins[id]
        if pin and pin.expiresAtHours ~= nil and nowH >= pin.expiresAtHours
            and pin.pinnedBy ~= "manual"
        then
            Tracking._pins[id] = nil
            table.remove(Tracking._order, i)
            if Tracking._focusID == id then Tracking._focusID = nil end
            removed = removed + 1
        end
    end
    if removed > 0 then
        if Tracking._focusID == nil then
            Tracking._focusID = Tracking._order[#Tracking._order] or nil
        end
        notifyChange("expired", nil)
    end
    return removed
end

function Tracking.Pin(specOrID, options)
    local pin = normalizePinSpec(specOrID, options)
    if not pin then return nil, "pin_id_required" end

    local existing = Tracking._pins[pin.id]
    if existing then
        -- Preserve manual pin ownership if an auto-source re-pins the same target
        local nextPinnedBy = existing.pinnedBy == "manual" and "manual" or pin.pinnedBy
        for k, v in pairs(pin) do
            if v ~= nil then existing[k] = v end
        end
        existing.pinnedBy = nextPinnedBy
        Tracking._focusID = pin.id
        notifyChange("updated", pin.id)
        return existing, "updated"
    end

    while #Tracking._order >= Tracking.MAX_PINS do
        local evictedID = table.remove(Tracking._order, 1)
        if evictedID then
            Tracking._pins[evictedID] = nil
            if Tracking._focusID == evictedID then
                Tracking._focusID = nil
            end
        end
    end

    Tracking._pins[pin.id] = pin
    Tracking._order[#Tracking._order + 1] = pin.id
    Tracking._focusID = pin.id
    notifyChange("pinned", pin.id)
    return pin, "pinned"
end

function Tracking.Unpin(pinID, options)
    local id = trim(pinID)
    if id == "" then return false, "pin_id_required" end
    local existing = Tracking._pins[id]
    if not existing then return false, "not_pinned" end
    options = type(options) == "table" and options or {}
    if options.onlyPinnedBy and tostring(existing.pinnedBy or "") ~= tostring(options.onlyPinnedBy) then
        return false, "preserved_by_owner"
    end
    Tracking._pins[id] = nil
    removeOrderID(id)
    if Tracking._focusID == id then
        Tracking._focusID = Tracking._order[#Tracking._order] or nil
    end
    notifyChange("unpinned", id)
    return true, "unpinned"
end

function Tracking.Toggle(specOrID, options)
    local id = type(specOrID) == "table" and trim(specOrID.id or specOrID.actorID) or trim(specOrID)
    if id == "" then return false, "pin_id_required" end
    if Tracking._pins[id] then
        local ok = Tracking.Unpin(id)
        return false, ok and "unpinned" or "not_pinned"
    end
    local pin, status = Tracking.Pin(specOrID, options)
    return pin ~= nil, status
end

function Tracking.IsPinned(pinID)
    Tracking.PruneExpired()
    local id = trim(pinID)
    return id ~= "" and Tracking._pins[id] ~= nil
end

function Tracking.GetPin(pinID)
    Tracking.PruneExpired()
    local id = trim(pinID)
    if id == "" then return nil end
    return Tracking._pins[id]
end

function Tracking.SetFocus(pinID)
    if pinID == nil or trim(pinID) == "" then
        if Tracking._focusID == nil then return false end
        Tracking._focusID = nil
        notifyChange("focus", nil)
        return true
    end
    local id = trim(pinID)
    if not Tracking._pins[id] then return false, "not_pinned" end
    if Tracking._focusID == id then return true, "unchanged" end
    Tracking._focusID = id
    notifyChange("focus", id)
    return true, "focused"
end

function Tracking.GetFocus()
    if Tracking._focusID and Tracking._pins[Tracking._focusID] then
        return Tracking._focusID
    end
    return Tracking._order[#Tracking._order] or nil
end

function Tracking.GetFocusedPin()
    local id = Tracking.GetFocus()
    return id and Tracking._pins[id] or nil
end

local function matchesFilter(pin, filter)
    if type(filter) ~= "table" then return true end
    if filter.kind and tostring(pin.kind or "") ~= tostring(filter.kind) then
        return false
    end
    if filter.category and filter.category ~= "all"
        and tostring(pin.category or "") ~= tostring(filter.category)
    then
        return false
    end
    if filter.pinnedBy and tostring(pin.pinnedBy or "") ~= tostring(filter.pinnedBy) then
        return false
    end
    return true
end

function Tracking.ListPins(filter)
    Tracking.PruneExpired()
    local out = {}
    for i = 1, #Tracking._order do
        local pin = Tracking._pins[Tracking._order[i]]
        if pin and matchesFilter(pin, filter) then
            out[#out + 1] = pin
        end
    end
    return out
end

function Tracking.ListIDs(filter)
    local out = {}
    for i = 1, #Tracking._order do
        local pin = Tracking._pins[Tracking._order[i]]
        if pin and matchesFilter(pin, filter) then
            out[#out + 1] = pin.id
        end
    end
    return out
end

function Tracking.Count(filter)
    local n = 0
    for i = 1, #Tracking._order do
        local pin = Tracking._pins[Tracking._order[i]]
        if pin and matchesFilter(pin, filter) then
            n = n + 1
        end
    end
    return n
end

function Tracking.Clear(filter)
    if type(filter) ~= "table" then
        if #Tracking._order == 0 and Tracking._focusID == nil then return 0 end
        local removed = #Tracking._order
        Tracking._pins = {}
        Tracking._order = {}
        Tracking._focusID = nil
        notifyChange("cleared", nil)
        return removed
    end
    local removed = 0
    for i = #Tracking._order, 1, -1 do
        local id = Tracking._order[i]
        local pin = Tracking._pins[id]
        local skipAuto = filter.preserveAuto == true and Tracking.IsAutoManaged(pin)
        if pin and not skipAuto and matchesFilter(pin, filter) then
            Tracking._pins[id] = nil
            table.remove(Tracking._order, i)
            if Tracking._focusID == id then Tracking._focusID = nil end
            removed = removed + 1
        end
    end
    if removed > 0 then
        if Tracking._focusID == nil then
            Tracking._focusID = Tracking._order[#Tracking._order] or nil
        end
        notifyChange("cleared", nil)
    end
    return removed
end

function Tracking.RefreshExpiry(pinID, durationHours, nowHours)
    local pin = Tracking.GetPin(pinID)
    if not pin or Tracking.IsAutoManaged(pin) then return false end
    local dur = tonumber(durationHours)
    if dur == nil or dur <= 0 then
        pin.expiresAtHours = nil
        notifyChange("updated", pin.id)
        return true
    end
    local nowH = tonumber(nowHours) or currentWorldAgeHours() or 0
    pin.expiresAtHours = nowH + dur
    notifyChange("updated", pin.id)
    return true
end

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
    if pin.kind == "actor" and pin.actorID and swClient and type(swClient.GetActor) == "function" then
        local okA, a = pcall(swClient.GetActor, pin.actorID)
        if okA and type(a) == "table" then actorEntry = a end
    end

    local pos = actorEntry and actorEntry.position or nil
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
    local nowH = currentWorldAgeHours()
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

function Tracking.ResetForTests()
    Tracking._pins = {}
    Tracking._order = {}
    Tracking._focusID = nil
    Tracking._revision = 0
    return true
end

local function resetSession()
    Tracking.Clear()
end

if Events and not Tracking._resetHooksInstalled then
    Tracking._resetHooksInstalled = true
    if Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
        Events.OnMainMenuEnter.Add(resetSession)
    end
    if Events.OnResetLua and type(Events.OnResetLua.Add) == "function" then
        Events.OnResetLua.Add(resetSession)
    end
end

return Tracking
