-- Unified Core World-Space Arrow Navigator for PsychopatzCore.MapTracking.
-- Drives PsychopatzCore.EventMarkers for ANY tracked target (Base Zone,
-- Colonists, Traders, Contacts, Waypoints, Quests) via a single lazy TickBus
-- subscription (zero work when no target is being navigated).
--
-- Auto-clears on:
--   * Arrival within ARRIVAL_DISTANCE (12 tiles)
--   * Pin expiry or unpinning
--   * Player radio power loss, battery death, or RF range loss (emitting one
--     grounded signal-lost cue so players immediately feel battery discipline).
-- Kahlua2-safe Lua 5.1.

pcall(require, "PsychopatzCore/EventMarkers/PsychopatzEventMarkerHandler")
local MapTracking = require "PsychopatzCore/World/PsychopatzMapTracking"

PsychopatzCore = PsychopatzCore or {}
local Nav = PsychopatzCore.MapTrackingNavigator or {}
PsychopatzCore.MapTrackingNavigator = Nav

Nav.MARKER_ID = "pc_map_tracking_nav"
Nav.REFRESH_MS = 300
Nav.RADIO_LINK_CHECK_MS = 1500
Nav.ARRIVAL_DISTANCE = 12
Nav.MARKER_DURATION = 86400

Nav._activePinID = Nav._activePinID or nil
Nav._lastUpdateMs = tonumber(Nav._lastUpdateMs) or 0
Nav._lastRadioCheckMs = tonumber(Nav._lastRadioCheckMs) or 0
Nav._tickRegistered = Nav._tickRegistered == true

local CATEGORY_ICONS = {
    settlement = "tent.png",
    base = "tent.png",
    place = "roadblock.png",
    waypoint = "roadblock.png",
    colonist = "crew.png",
    companion = "crew.png",
    trader = "loot.png",
    survivor = "friend.png",
    quest = "defend.png",
    objective = "defend.png",
    event = "raid.png",
    ambush = "raid.png",
    trap = "thief.png",
    sos = "defend.png",
    distress = "defend.png",
    signal = "raid.png",
}

local function nowMs()
    if type(getTimestampMs) == "function" then
        local v = tonumber(getTimestampMs())
        if v then return v end
    end
    if type(getTimeInMillis) == "function" then
        local v = tonumber(getTimeInMillis())
        if v then return v end
    end
    return 0
end

local function currentPlayer()
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then return getPlayer() end
    return nil
end

local function emitSignalLostCue(reason)
    local p = currentPlayer()
    if not p then return end
    local msg
    if reason == "no_power" then
        msg = "[Radio] *kssht* Battery dead - signal lost."
    elseif reason == "out_of_range" then
        msg = "[Radio] *kssht* Out of radio range - signal lost."
    elseif reason == "turned_off" or reason == "no_radio" or reason == "muted_volume" or reason == "muted_microphone" then
        msg = "[Radio] *click* Radio off - tracking paused."
    elseif reason == "expired" then
        msg = "[Radio] Tracked signal expired."
    elseif reason == "arrived" then
        msg = nil
    else
        msg = nil
    end
    if msg and type(p.Say) == "function" then
        pcall(p.Say, p, msg)
    end
end

local function removeMarker()
    local markers = PsychopatzCore and PsychopatzCore.EventMarkers or nil
    if markers and type(markers.Remove) == "function" then
        pcall(markers.Remove, Nav.MARKER_ID)
    elseif markers and type(markers.remove) == "function" then
        pcall(markers.remove, Nav.MARKER_ID)
    end
end

function Nav.GetActivePinID()
    return Nav._activePinID
end

function Nav.IsNavigating(pinID)
    if pinID == nil then return Nav._activePinID ~= nil end
    return Nav._activePinID ~= nil and tostring(Nav._activePinID) == tostring(pinID)
end

function Nav.StopNavigation(reason, silent)
    local wasActive = Nav._activePinID ~= nil
    Nav._activePinID = nil
    Nav._lastUpdateMs = 0
    Nav._lastRadioCheckMs = 0
    removeMarker()
    if reason ~= "reset" and MapTracking and type(MapTracking.SetPersistedNavPin) == "function" then
        MapTracking.SetPersistedNavPin(nil)
    end
    if wasActive and silent ~= true and reason then
        emitSignalLostCue(reason)
    end
    return wasActive
end

function Nav.Update(force)
    local pinID = Nav._activePinID
    if not pinID then return false end

    local t = nowMs()
    if force ~= true and t > 0 and Nav._lastUpdateMs > 0 and (t - Nav._lastUpdateMs) < Nav.REFRESH_MS then
        return true
    end
    Nav._lastUpdateMs = t

    MapTracking.PruneExpired()
    local pin = MapTracking.GetPin(pinID)
    if not pin then
        Nav.StopNavigation("expired")
        return false
    end

    -- Keep server-authoritative SurvivorWorld actor projections fresh while
    -- navigating in-world with the World Map closed.
    if pin.kind == "actor" then
        local swClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
        if swClient and type(swClient.RequestActorsIfDue) == "function" then
            pcall(swClient.RequestActorsIfDue, 1500)
        end
    end

    local player = currentPlayer()
    local resolved = MapTracking.ResolvePin(pin, { player = player })
    if not resolved or tonumber(resolved.x) == nil or tonumber(resolved.y) == nil then
        Nav.StopNavigation("missing_coords", true)
        return false
    end

    -- Enforce radio link discipline on radio-tracked targets (throttled so
    -- inventory/bag and nearby-HAM scans do not run every 300ms while walking).
    if MapTracking.RequiresRadio(pin) then
        local radioCheckDue = force == true
            or t <= 0
            or Nav._lastRadioCheckMs <= 0
            or (t - Nav._lastRadioCheckMs) >= Nav.RADIO_LINK_CHECK_MS
        if radioCheckDue then
            Nav._lastRadioCheckMs = t
            local rds = PsychopatzCore and PsychopatzCore.RadioDeviceState or nil
            if rds and type(rds.ResolveRadioLink) == "function" then
                local link = rds.ResolveRadioLink(player, resolved.x, resolved.y)
                if not link or link.active ~= true then
                    Nav.StopNavigation(link and link.reason or "turned_off")
                    return false
                end
                if link.inRange ~= true then
                    Nav.StopNavigation("out_of_range")
                    return false
                end
            end
        end
    end

    -- Auto-clear on arrival within ARRIVAL_DISTANCE (or pin-specific arrivalDistance)
    local dist = tonumber(resolved.distance)
    local arrivalDist = (type(pin.meta) == "table" and tonumber(pin.meta.arrivalDistance))
        or Nav.ARRIVAL_DISTANCE
    if dist ~= nil and dist <= arrivalDist then
        local evtReg = PsychopatzCore and PsychopatzCore.MapEventTypes or nil
        if evtReg and type(evtReg.Get) == "function" then
            local evDef = (type(pin.meta) == "table" and pin.meta.eventType and evtReg.Get(pin.meta.eventType))
                or evtReg.Get(resolved.category)
            if evDef and type(evDef.onArrival) == "function" then
                pcall(evDef.onArrival, pin, player)
            end
        end
        if type(pin.meta) == "table" and pin.meta.unpinOnArrival == true then
            MapTracking.Unpin(pinID)
        end
        Nav.StopNavigation("arrived", true)
        return false
    end

    local markers = PsychopatzCore and PsychopatzCore.EventMarkers or nil
    local setFn = markers and (markers.Set or markers.set) or nil
    if type(setFn) ~= "function" then return false end
    local icon = (pin.meta and pin.meta.markerIcon) or nil
    if not icon then
        local evtReg = PsychopatzCore and PsychopatzCore.MapEventTypes or nil
        if evtReg and type(evtReg.Get) == "function" then
            local def = (pin.meta and pin.meta.eventType and evtReg.Get(pin.meta.eventType))
                or evtReg.Get(resolved.category)
            if def and def.markerIcon then
                icon = def.markerIcon
            end
        end
    end
    icon = icon or CATEGORY_ICONS[tostring(resolved.category or "place")] or "roadblock.png"
    local color = resolved.color or { r = 0.45, g = 1.0, b = 0.55 }
    local label = tostring(resolved.label or pinID)
    local portraitSpec = (type(MapTracking.ResolvePortraitSpec) == "function")
        and MapTracking.ResolvePortraitSpec(pin, resolved) or nil
    local portraitSig = portraitSpec and (tostring(resolved.actorID or pinID) .. ":" .. tostring(resolved.actorEntry and resolved.actorEntry.revision or 0)) or nil
    setFn(Nav.MARKER_ID, icon, Nav.MARKER_DURATION, resolved.x, resolved.y, color, label, {
        portraitSpec = portraitSpec,
        portraitSig = portraitSig,
    })
    return true
end

function Nav.NavigateTo(pinID)
    pinID = tostring(pinID or "")
    if pinID == "" then return false, "pin_id_required" end
    local pin = MapTracking.GetPin(pinID)
    if not pin then return false, "pin_not_found" end
    Nav._activePinID = pinID
    Nav._lastUpdateMs = 0
    Nav._lastRadioCheckMs = 0
    MapTracking.SetFocus(pinID)
    if type(MapTracking.SetPersistedNavPin) == "function" then
        MapTracking.SetPersistedNavPin(pinID)
    end
    local ok = Nav.Update(true)
    return ok, ok and "navigating" or "navigation_blocked"
end

function Nav.RestorePersisted(player)
    if Nav._activePinID ~= nil then return true end
    if not MapTracking or type(MapTracking.GetPersistedNavPin) ~= "function" then return false end
    local savedID = MapTracking.GetPersistedNavPin(player)
    if not savedID or savedID == "" then return false end
    if MapTracking.GetPin(savedID) then
        Nav._activePinID = savedID
        Nav._lastUpdateMs = 0
        Nav._lastRadioCheckMs = 0
        Nav.Update(true)
        return true
    end
    return false
end

function Nav.ToggleNavigate(pinID)
    pinID = tostring(pinID or "")
    if pinID == "" then return false end
    if Nav.IsNavigating(pinID) then
        Nav.StopNavigation("manual", true)
        return false
    end
    return Nav.NavigateTo(pinID)
end

local function onTickUpdate()
    if Nav._activePinID ~= nil then
        Nav.Update(false)
    end
end

local function onResetSession()
    Nav.StopNavigation("reset", true)
end

if not Nav._tickRegistered then
    Nav._tickRegistered = true
    local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if not tickBus then
        local mod = require "PsychopatzCore/Events/PC_TickBus"
        tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (type(mod) == "table" and mod.TickBus) or nil
    end
    if tickBus and type(tickBus.Subscribe) == "function" then
        tickBus.Subscribe("core.map_tracking_navigator", onTickUpdate, { priority = 80 })
    end
    if Events and Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
        Events.OnMainMenuEnter.Add(onResetSession)
    end
    if Events and Events.OnResetLua and type(Events.OnResetLua.Add) == "function" then
        Events.OnResetLua.Add(onResetSession)
    end
    if Events and Events.OnGameStart and type(Events.OnGameStart.Add) == "function" then
        Events.OnGameStart.Add(function() Nav.RestorePersisted() end)
    end
    if Events and Events.OnCreatePlayer and type(Events.OnCreatePlayer.Add) == "function" then
        Events.OnCreatePlayer.Add(function(_, p) Nav.RestorePersisted(p) end)
    end
end

return Nav
