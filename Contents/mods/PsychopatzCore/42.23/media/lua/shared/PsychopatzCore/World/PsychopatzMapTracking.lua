-- Reusable Core Multi-Pin Map Tracking Primitive.
--
-- Shared across DynamicTrading, ProjectHoomans, and future Quest/Fetch/Courier
-- addons. Owns bounded multi-target pin storage (actors, objectives, waypoints),
-- focused-target selection, pluggable domain metadata providers, and strict
-- knowledge-gated actor label resolution so no mod duplicates map tracking state.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local MapEventTypes = PsychopatzCore and PsychopatzCore.MapEventTypes
    or require "PsychopatzCore/World/MapEvents/PsychopatzMapEventTypes"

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
Tracking._hydratedPlayer = Tracking._hydratedPlayer or nil
Tracking._hydrating = false
Tracking._persistedNavPinID = Tracking._persistedNavPinID or nil
Tracking.MODDATA_KEY = "pcMapTracking"

local DEFAULT_PIN_COLORS = {
    trader = { r = 0.95, g = 0.78, b = 0.22, a = 1.0 },
    colonist = { r = 0.30, g = 0.96, b = 0.58, a = 1.0 },
    companion = { r = 0.35, g = 0.88, b = 1.00, a = 1.0 },
    survivor = { r = 0.45, g = 1.00, b = 0.55, a = 1.0 },
    settlement = { r = 0.36, g = 0.80, b = 1.00, a = 1.0 },
    base = { r = 0.32, g = 0.78, b = 1.00, a = 1.0 },
    place = { r = 0.82, g = 0.68, b = 0.98, a = 1.0 },
    quest = { r = 0.98, g = 0.62, b = 0.20, a = 1.0 },
    objective = { r = 0.98, g = 0.62, b = 0.20, a = 1.0 },
    waypoint = { r = 0.82, g = 0.68, b = 0.98, a = 1.0 },
    event = { r = 0.96, g = 0.38, b = 0.34, a = 1.0 },
}

Tracking.DEFAULT_RADIO_DURATION_HOURS = 2.0
Tracking.HAM_DURATION_MULT = 1.75
Tracking.DEFAULT_VISUAL_PROXIMITY_RADIUS = 55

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

local function removeOrderID(id)
    for i = #Tracking._order, 1, -1 do
        if Tracking._order[i] == id then
            table.remove(Tracking._order, i)
        end
    end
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

function Tracking.GetRadioTrackingDurationHours(isHam)
    local vars = SandboxVars and SandboxVars.PsychopatzCore or nil
    local raw = vars and tonumber(vars.RadioTrackingDurationHours) or nil
    local hours = (raw ~= nil) and math.max(0, raw) or Tracking.DEFAULT_RADIO_DURATION_HOURS
    if hours <= 0 then
        return nil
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
    if pin.meta and pin.meta.requiresRadio == true then return true end
    if pin.kind == "event" then return false end
    local cat = string.lower(tostring(pin.category or ""))
    if cat == "base" or cat == "settlement" or cat == "place"
        or cat == "waypoint" or cat == "quest" or cat == "objective"
        or cat == "event"
    then
        return false
    end
    if MapEventTypes and type(MapEventTypes.Has) == "function" and MapEventTypes.Has(cat) then
        local def = MapEventTypes.Get(cat)
        return def and def.requiresRadio == true or false
    end
    return pin.kind == "actor" or cat == "trader" or cat == "survivor" or cat == "colonist" or cat == "companion"
end

function Tracking.IsAutoManaged(pin)
    if type(pin) ~= "table" then return false end
    local pb = tostring(pin.pinnedBy or "")
    return pb == "auto_colonist" or pb == "auto_base"
        or pb == "auto_settlement" or pb == "auto_place"
end

local I = Tracking.Internal or {}
Tracking.Internal = I
I.DEFAULT_PIN_COLORS = DEFAULT_PIN_COLORS
I.DIRECTION_ABBR = DIRECTION_ABBR
I.trim = trim
I.copyColor = copyColor
I.notifyChange = notifyChange

require "PsychopatzCore/World/PsychopatzMapTracking_Persistence"
require "PsychopatzCore/World/PsychopatzMapTracking_Resolve"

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

function Tracking.Pin(specOrID, options)
    I.ensureHydrated()
    local pin = I.normalizePinSpec(specOrID, options)
    if not pin then return nil, "pin_id_required" end

    local existing = Tracking._pins[pin.id]
    if existing then
        local nextPinnedBy = existing.pinnedBy == "manual" and "manual" or pin.pinnedBy
        for k, v in pairs(pin) do
            if v ~= nil then existing[k] = v end
        end
        existing.pinnedBy = nextPinnedBy
        Tracking._focusID = pin.id
        Tracking.SaveToPlayer()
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
    Tracking.SaveToPlayer()
    notifyChange("pinned", pin.id)
    return pin, "pinned"
end

function Tracking.Unpin(pinID, options)
    I.ensureHydrated()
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
    Tracking.SaveToPlayer()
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
    Tracking.PruneExpired()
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
    Tracking.PruneExpired()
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
        Tracking.SaveToPlayer()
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
        Tracking.SaveToPlayer()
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
        Tracking.SaveToPlayer()
        notifyChange("updated", pin.id)
        return true
    end
    local nowH = tonumber(nowHours) or I.currentWorldAgeHours() or 0
    pin.expiresAtHours = nowH + dur
    Tracking.SaveToPlayer()
    notifyChange("updated", pin.id)
    return true
end

function Tracking.ResetForTests()
    Tracking._pins = {}
    Tracking._order = {}
    Tracking._focusID = nil
    Tracking._revision = 0
    Tracking._hydratedPlayer = nil
    Tracking._hydrating = false
    Tracking._persistedNavPinID = nil
    return true
end

local function resetSession()
    Tracking._pins = {}
    Tracking._order = {}
    Tracking._focusID = nil
    Tracking._hydratedPlayer = nil
    Tracking._hydrating = false
    Tracking._persistedNavPinID = nil
    notifyChange("cleared", nil)
end

local function hydrateSession(playerIndex, playerObj)
    local p = playerObj or I.localPlayer()
    if p then
        Tracking.HydrateFromPlayer(p, false)
    end
end

if Events and not Tracking._resetHooksInstalled then
    Tracking._resetHooksInstalled = true
    if Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
        Events.OnMainMenuEnter.Add(resetSession)
    end
    if Events.OnResetLua and type(Events.OnResetLua.Add) == "function" then
        Events.OnResetLua.Add(resetSession)
    end
    if Events.OnGameStart and type(Events.OnGameStart.Add) == "function" then
        Events.OnGameStart.Add(function() hydrateSession() end)
    end
    if Events.OnCreatePlayer and type(Events.OnCreatePlayer.Add) == "function" then
        Events.OnCreatePlayer.Add(hydrateSession)
    end
end

return Tracking
