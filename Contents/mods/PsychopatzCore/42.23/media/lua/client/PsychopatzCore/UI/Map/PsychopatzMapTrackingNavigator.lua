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

require "PsychopatzCore/EventMarkers/PsychopatzEventMarkerHandler"
local MapTracking = require "PsychopatzCore/World/PsychopatzMapTracking"

PsychopatzCore = PsychopatzCore or {}
local Nav = PsychopatzCore.MapTrackingNavigator or {}
PsychopatzCore.MapTrackingNavigator = Nav

Nav.MARKER_ID = "pc_map_tracking_nav"
Nav.REFRESH_MS = 300
Nav.ARRIVAL_DISTANCE = 12
Nav.MARKER_DURATION = 86400

Nav._activePinID = Nav._activePinID or nil
Nav._lastUpdateMs = tonumber(Nav._lastUpdateMs) or 0
Nav._tickRegistered = Nav._tickRegistered == true

local CATEGORY_ICONS = {
    base = "tent.png",
    colonist = "survivor.png",
    companion = "survivor.png",
    trader = "trader.png",
    survivor = "survivor.png",
    quest = "objective.png",
    objective = "objective.png",
    waypoint = "pin.png",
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
    removeMarker()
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

    local player = currentPlayer()
    local resolved = MapTracking.ResolvePin(pin, { player = player })
    if not resolved or tonumber(resolved.x) == nil or tonumber(resolved.y) == nil then
        Nav.StopNavigation("missing_coords", true)
        return false
    end

    -- Enforce radio link discipline on radio-tracked targets
    if MapTracking.RequiresRadio(pin) then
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

    -- Auto-clear on arrival within ARRIVAL_DISTANCE
    local dist = tonumber(resolved.distance)
    if dist ~= nil and dist <= Nav.ARRIVAL_DISTANCE then
        Nav.StopNavigation("arrived", true)
        return false
    end

    local markers = PsychopatzCore and PsychopatzCore.EventMarkers or nil
    local setFn = markers and (markers.Set or markers.set) or nil
    if type(setFn) ~= "function" then return false end
    local icon = (pin.meta and pin.meta.markerIcon)
        or CATEGORY_ICONS[tostring(resolved.category or "waypoint")]
        or "pin.png"
    local color = resolved.color or { r = 0.45, g = 1.0, b = 0.55 }
    local label = tostring(resolved.label or pinID)
    setFn(Nav.MARKER_ID, icon, Nav.MARKER_DURATION, resolved.x, resolved.y, color, label)
    return true
end

function Nav.NavigateTo(pinID)
    pinID = tostring(pinID or "")
    if pinID == "" then return false, "pin_id_required" end
    local pin = MapTracking.GetPin(pinID)
    if not pin then return false, "pin_not_found" end
    Nav._activePinID = pinID
    Nav._lastUpdateMs = 0
    MapTracking.SetFocus(pinID)
    local ok = Nav.Update(true)
    return ok, ok and "navigating" or "navigation_blocked"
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
    if tickBus and type(tickBus.Subscribe) == "function" then
        tickBus.Subscribe("core.map_tracking_navigator", onTickUpdate, { priority = 80 })
    elseif Events and Events.OnTick and type(Events.OnTick.Add) == "function" then
        Events.OnTick.Add(onTickUpdate)
    end
    if Events and Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
        Events.OnMainMenuEnter.Add(onResetSession)
    end
    if Events and Events.OnResetLua and type(Events.OnResetLua.Add) == "function" then
        Events.OnResetLua.Add(onResetSession)
    end
end

return Nav
