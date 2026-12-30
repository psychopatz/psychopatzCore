-- Project Zomboid engine adapter for PsychopatzCore vanilla world events.
-- Translates authoritative PZ runtime callbacks and coarse state checks into
-- normalized PsychopatzCore.VanillaEventObserver observations.
-- Kahlua2-safe Lua 5.1: zero pcall, zero next(), zero OnTick loops.

local Observer = require "PsychopatzCore/WorldEvents/PsychopatzVanillaEventObserver"
local ScopedWorldEvents = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
local Location = require "PsychopatzCore/WorldEvents/PsychopatzWorldEventLocation"
local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local WorldReadiness = require "PsychopatzCore/Runtime/PC_WorldReadiness"
local EngineSignals = require "PsychopatzCore/Events/PC_EngineSignals"

PsychopatzCore = PsychopatzCore or {}
local Adapter = rawget(PsychopatzCore, "WorldEventAdapter") or {}
PsychopatzCore.WorldEventAdapter = Adapter

Adapter.SCHEMA = "PsychopatzCore.PZWorldEventAdapter"
Adapter.SCHEMA_VERSION = 1
Adapter.Internal = Adapter.Internal or {}
local I = Adapter.Internal

I.Observer = Observer
I.Location = Location

function I.finite(value, fallback)
    local num = tonumber(value)
    if num == nil or num ~= num or num == math.huge or num == -math.huge then
        return fallback
    end
    return num
end

function I.isAuthorityAllowed(opts)
    if type(opts) == "table" and opts.force == true then return true end
    if RuntimeRole and type(RuntimeRole.HasServerAuthority) == "function" then
        return RuntimeRole.HasServerAuthority()
    end
    if RuntimeRole and type(RuntimeRole.AllowsServerCode) == "function" then
        return RuntimeRole.AllowsServerCode()
    end
    return true
end

function I.objectOrNil(value)
    local kind = type(value)
    if kind == "table" or kind == "userdata" then return value end
    return nil
end

function I.currentGameTime(opts)
    if type(opts) == "table" and opts.gameTime ~= nil then return I.objectOrNil(opts.gameTime) end
    if type(getGameTime) == "function" then return I.objectOrNil(getGameTime()) end
    return nil
end

function I.currentSandbox(opts)
    if type(opts) == "table" and opts.sandbox ~= nil then return I.objectOrNil(opts.sandbox) end
    if type(getSandboxOptions) == "function" then return I.objectOrNil(getSandboxOptions()) end
    if type(SandboxOptions) == "table" and type(SandboxOptions.getInstance) == "function" then
        return I.objectOrNil(SandboxOptions:getInstance())
    end
    return nil
end

function I.currentWorld(opts)
    if type(opts) == "table" and opts.world ~= nil then return I.objectOrNil(opts.world) end
    if type(getWorld) == "function" then return I.objectOrNil(getWorld()) end
    if type(IsoWorld) == "table" then return I.objectOrNil(IsoWorld.instance) end
    return nil
end

function I.safeString(value, limit)
    if type(value) ~= "string" and type(value) ~= "number" then return nil end
    local text = tostring(value)
    if text == "" then return nil end
    if #text > (limit or 96) then text = string.sub(text, 1, limit or 96) end
    return text
end

function I.resolveWeatherLocation(opts)
    if I.finite(opts.x, nil) ~= nil and I.finite(opts.y, nil) ~= nil then
        return Location.Resolve(opts.x, opts.y, 0, opts)
    end
    local px, py = nil, nil
    if type(getPlayer) == "function" then
        local p = I.objectOrNil(getPlayer())
        if p and type(p.getX) == "function" and type(p.getY) == "function" then
            px, py = I.finite(p:getX(), nil), I.finite(p:getY(), nil)
        end
    end
    if px ~= nil and py ~= nil then return Location.Resolve(px, py, 0, opts) end
    return Location.Resolve(nil, nil, 0, {
        regionID = opts.regionID or "region:knox_county",
        label = opts.regionLabel or "Knox County",
        kind = "region",
    })
end

function Adapter.CurrentWorldHours(opts)
    if type(opts) == "table" and I.finite(opts.nowHours or opts.now, nil) ~= nil then
        return math.max(0, I.finite(opts.nowHours or opts.now, 0))
    end
    if type(opts) == "table" and opts.gameTime ~= nil then
        local gt = I.currentGameTime(opts)
        if gt and type(gt.getWorldAgeHours) == "function" then
            return math.max(0, I.finite(gt:getWorldAgeHours(), 0))
        end
        return 0
    end
    return EngineSignals.GetWorldAgeHours()
end

do local _m = require "PsychopatzCore/WorldEvents/PsychopatzPZWorldEventAdapter_Utilities"; _m.attach(Adapter) end
do local _m = require "PsychopatzCore/WorldEvents/PsychopatzPZWorldEventAdapter_Helicopter"; _m.attach(Adapter) end
do local _m = require "PsychopatzCore/WorldEvents/PsychopatzPZWorldEventAdapter_Ambient"; _m.attach(Adapter) end

local function inspectWeatherPeriod(wp)
    local obj = I.objectOrNil(wp)
    if not obj then return false, 0, "unknown" end
    local isBliz = (type(obj.isBlizzard) == "function" and obj:isBlizzard() == true)
        or (obj.isBlizzard == true)
    local isTrop = (type(obj.isTropicalStorm) == "function" and obj:isTropicalStorm() == true)
        or (obj.isTropicalStorm == true)
    local isThunder = (type(obj.isThunderStorm) == "function" and obj:isThunderStorm() == true)
        or (obj.isThunderStorm == true)
    local strength = I.finite(type(obj.getCurrentStrength) == "function" and obj:getCurrentStrength()
        or obj.strength, 0) or 0
    local severe = isBliz or isTrop or (isThunder and strength >= 0.70)
    local stormKind = isBliz and "blizzard" or isTrop and "tropical_storm"
        or isThunder and "thunderstorm" or "rain"
    return severe, strength, stormKind
end

function Adapter.OnWeatherPeriodEvent(phaseName, weatherPeriod, opts)
    if not I.isAuthorityAllowed(opts) then return nil, "server_authority_required" end
    opts = type(opts) == "table" and opts or {}
    local nowHours = I.finite(opts.nowHours, nil) or Adapter.CurrentWorldHours(opts)
    local severe, strength, stormKind = inspectWeatherPeriod(weatherPeriod)
    local locRef = I.resolveWeatherLocation(opts)

    if not severe and phaseName ~= "end" then
        return Observer.Observe({
            semanticType = "weather.precipitation", sourceKind = "weather",
            vanillaSourceID = "WeatherPeriod",
            phase = phaseName == "start" and "start" or "update",
            retention = "ephemeral", provenance = "environmental",
            preferredScope = "region", locationRef = locRef,
            occurredAt = nowHours, observedAt = nowHours,
            severity = math.max(0.1, math.min(1, strength)), salience = 0.2,
            metadata = { stormKind = stormKind },
        }, opts)
    end

    if phaseName == "end" and not ScopedWorldEvents.Get("core:weather:severe_storm:" .. tostring(locRef.regionID)) then
        return nil, "no_active_severe_storm"
    end

    local regionID = locRef.regionID or "region:knox_county"
    return Observer.Observe({
        eventID = "core:weather:severe_storm:" .. regionID,
        factID = "fact:core:weather.severe_storm:" .. regionID .. ":" .. tostring(math.floor(nowHours / 24)),
        semanticType = "weather.severe_storm", factKind = "weather.severe_storm",
        sourceKind = "weather", vanillaSourceID = "WeatherPeriod." .. stormKind,
        phase = phaseName,
        endReason = phaseName == "end" and "weather_period_ended" or nil,
        retention = "historical", provenance = "environmental",
        preferredScope = "region", locationRef = locRef,
        occurredAt = nowHours, observedAt = nowHours,
        durationHours = 24, factTTLHours = 36,
        severity = math.max(0.55, math.min(1, strength)), salience = 0.75,
        subject = { id = "weather:" .. stormKind, kind = "region" },
        effects = {
            travelRisk = 0.35, caravanRisk = 0.30,
            scavengingYieldMultiplier = 0.85, moralePressure = 0.20,
        },
        payload = { stormKind = stormKind, strength = math.floor(strength * 100) / 100 },
    }, opts)
end

function Adapter.PumpCoarse(nowHours, opts)
    if not I.isAuthorityAllowed(opts) then return nil, "server_authority_required" end
    nowHours = I.finite(nowHours, nil) or Adapter.CurrentWorldHours(opts)
    local utilityResults = Adapter.ObserveUtilities(nowHours, opts)
    local heliResult, heliStatus = Adapter.ObserveHelicopter(nowHours, opts)
    local seasonResult, seasonStatus = Adapter.ObserveSeason(nowHours, opts)
    return {
        nowHours = nowHours,
        utilities = utilityResults or {},
        helicopter = heliResult,
        helicopterStatus = heliStatus,
        season = seasonResult,
        seasonStatus = seasonStatus,
    }
end

local function handleEngineSoundSignal(sig)
    if type(sig) ~= "table" then return end
    if sig.origin == "OnWorldSound" then
        Adapter.OnWorldSound(sig.x, sig.y, sig.z, sig.radius, sig.volume, sig.source)
    else
        Adapter.OnAmbientSound(sig.soundName, sig.x, sig.y)
    end
end

local function handleWeatherPeriodSignal(sig)
    if type(sig) ~= "table" then return end
    local phase = sig.phase == "start" and "start"
        or ((sig.phase == "complete" or sig.phase == "stop") and "end" or "update")
    Adapter.OnWeatherPeriodEvent(phase, sig.weatherPeriod)
end

function Adapter.InstallHooks()
    if type(Events) ~= "table" then return false, "events_unavailable" end
    if not I.isAuthorityAllowed() then return false, "server_authority_required" end
    if Adapter._hooksInstalled and Adapter._hookedEventsRef == Events then
        if EngineSignals and type(EngineSignals.InstallHooks) == "function" then
            EngineSignals.InstallHooks()
        end
        return true
    end
    Adapter._hooksInstalled = true
    Adapter._hookedEventsRef = Events

    if WorldReadiness and type(WorldReadiness.OnWorldAnchored) == "function" then
        WorldReadiness.OnWorldAnchored("core.world_event_adapter.initial_pump", function()
            Adapter.PumpCoarse()
        end, 50)
    elseif type(Events.OnGameStart) == "table" and type(Events.OnGameStart.Add) == "function" then
        Events.OnGameStart.Add(function() Adapter.PumpCoarse() end)
    end

    if EngineSignals and type(EngineSignals.Subscribe) == "function" then
        EngineSignals.Subscribe("ELECTRICITY_CHANGED", "core.world_event_adapter.electricity", function()
            Adapter.OnElectricityChanged()
        end, 50)
        EngineSignals.Subscribe("HOUSE_ALARM", "core.world_event_adapter.house_alarm", handleEngineSoundSignal, 50)
        EngineSignals.Subscribe("AMBIENT_META", "core.world_event_adapter.ambient_meta", handleEngineSoundSignal, 50)
        EngineSignals.Subscribe("WORLD_SOUND", "core.world_event_adapter.world_sound", handleEngineSoundSignal, 50)
        EngineSignals.Subscribe("WEATHER_PERIOD", "core.world_event_adapter.weather_period", handleWeatherPeriodSignal, 50)
        EngineSignals.Subscribe("WEATHER_THUNDER", "core.world_event_adapter.weather_thunder", function(sig)
            if type(sig) ~= "table" then return end
            Adapter.OnThunderEvent(sig.x, sig.y, sig.doStrike, sig.doLightning, sig.doRumble)
        end, 50)
        EngineSignals.Subscribe("DEVICE_TEXT", "core.world_event_adapter.device_text", function(sig)
            if type(sig) ~= "table" then return end
            Adapter.OnDeviceText(sig.guid, sig.codes, sig.x, sig.y, sig.z, sig.line, sig.device)
        end, 50)
    end

    if type(Events.EveryHours) == "table" and type(Events.EveryHours.Add) == "function" then
        Events.EveryHours.Add(function() Adapter.PumpCoarse() end)
    end
    if type(Events.EveryTenMinutes) == "table" and type(Events.EveryTenMinutes.Add) == "function" then
        Events.EveryTenMinutes.Add(function() Adapter.ObserveHelicopter() end)
    end
    if type(Events.OnNewFire) == "table" and type(Events.OnNewFire.Add) == "function" then
        Events.OnNewFire.Add(function(fire) Adapter.OnNewFire(fire) end)
    end
    return true
end

Adapter.InstallHooks()

return Adapter
