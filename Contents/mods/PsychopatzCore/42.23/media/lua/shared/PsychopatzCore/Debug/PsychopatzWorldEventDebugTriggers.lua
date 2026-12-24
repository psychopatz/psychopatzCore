-- Self-registering World Event & Engine Signal Debug Trigger Registry.
--
-- Gives developers 1-click map and Debug Hub triggers for every detected Build 42
-- world signal (House Alarm, Helicopter, Gunfire, Scream, Dog/Wolf, Thunder,
-- Rain/Storm/Blizzard/Fog/Clear, Power Shutoff, and Core Gossip rumors) routed
-- through the REAL PsychopatzCore.EngineSignals & native PZ APIs (SP + MP safe).
-- Any mod can register additional debug triggers via Triggers.Register(id, spec)
-- and they automatically appear in both the World Map right-click menu and the
-- Core Debug Hub launcher.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.WorldEventDebugTriggers = PsychopatzCore.WorldEventDebugTriggers or {}

local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local EngineSignals = require "PsychopatzCore/Events/PC_EngineSignals"
local Gossip = require "PsychopatzCore/WorldKnowledge/PsychopatzGossip"
pcall(require, "PsychopatzCore/Definitions/Gossip/WorldEvents")
pcall(require, "PsychopatzCore/Definitions/Gossip/SurvivalRumors")

local Triggers = PsychopatzCore.WorldEventDebugTriggers

Triggers.COMMAND = "DebugTriggerWorldEvent"
Triggers.MAX_TRIGGERS = 64
Triggers.CATEGORIES = {
    { id = "alarms_meta", label = "Alarms & Meta Sounds", order = 10 },
    { id = "weather", label = "Weather & Sky", order = 20 },
    { id = "utilities_rumors", label = "Utilities & Gossip Rumors", order = 30 },
}

Triggers.entries = Triggers.entries or {}
Triggers.revision = tonumber(Triggers.revision) or 0

local function sortTriggerAsc(a, b)
    local oa = tonumber(a.order) or 100
    local ob = tonumber(b.order) or 100
    if oa ~= ob then return oa < ob end
    return tostring(a.id) < tostring(b.id)
end

local function countMap(tbl)
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

local function safeCall(obj, method, ...)
    if obj == nil then return false, nil end
    local fn = obj[method]
    if type(fn) ~= "function" then return false, nil end
    return pcall(fn, obj, ...)
end

local function playNativeAmbient(name, x, y, radius, volume)
    local asm = type(getAmbientStreamManager) == "function" and getAmbientStreamManager() or nil
    if asm then
        safeCall(asm, "addAmbient", tostring(name), math.floor(x), math.floor(y),
            tonumber(radius) or 120, tonumber(volume) or 1.0)
    end
end

local function addNativeWorldSound(x, y, z, radius, volume)
    local wsm = type(getWorldSoundManager) == "function" and getWorldSoundManager() or nil
    if wsm then
        safeCall(wsm, "addSound", nil, math.floor(x), math.floor(y), math.floor(z or 0),
            tonumber(radius) or 120, tonumber(volume) or 120)
    end
end

function Triggers.Register(id, spec)
    id = tostring(id or "")
    if id == "" or #id > 96 or type(spec) ~= "table" or type(spec.execute) ~= "function" then
        return false, "invalid_debug_trigger"
    end
    if not Triggers.entries[id] and countMap(Triggers.entries) >= Triggers.MAX_TRIGGERS then
        return false, "debug_trigger_capacity"
    end
    Triggers.entries[id] = {
        id = id,
        label = tostring(spec.label or id),
        category = tostring(spec.category or "alarms_meta"),
        description = tostring(spec.description or ""),
        order = tonumber(spec.order) or 100,
        variant = tostring(spec.variant or "quiet"),
        usesCoords = spec.usesCoords ~= false,
        execute = spec.execute,
    }
    Triggers.revision = Triggers.revision + 1
    return true
end

function Triggers.Unregister(id)
    id = tostring(id or "")
    if not Triggers.entries[id] then return false end
    Triggers.entries[id] = nil
    Triggers.revision = Triggers.revision + 1
    return true
end

function Triggers.Get(id)
    return Triggers.entries[tostring(id or "")]
end

function Triggers.List(category)
    local want = category and tostring(category) or nil
    local out = {}
    for _, entry in pairs(Triggers.entries) do
        if not want or entry.category == want then
            out[#out + 1] = entry
        end
    end
    PCUtil.sort(out, sortTriggerAsc)
    return out
end

function Triggers.Execute(id, ctx)
    local entry = Triggers.Get(id)
    if not entry then return false, "trigger_not_found" end
    ctx = type(ctx) == "table" and ctx or {}
    local px, py, pz = tonumber(ctx.x), tonumber(ctx.y), tonumber(ctx.z) or 0
    if (px == nil or py == nil) and ctx.player then
        local okX, vx = safeCall(ctx.player, "getX")
        local okY, vy = safeCall(ctx.player, "getY")
        local okZ, vz = safeCall(ctx.player, "getZ")
        px = okX and tonumber(vx) or 0
        py = okY and tonumber(vy) or 0
        pz = okZ and tonumber(vz) or 0
    end
    ctx.x = math.floor(tonumber(px) or 0)
    ctx.y = math.floor(tonumber(py) or 0)
    ctx.z = math.floor(tonumber(pz) or 0)
    ctx.worldAgeHours = EngineSignals.GetWorldAgeHours()

    local ok, res, detail = pcall(entry.execute, ctx)
    if not ok then
        return false, tostring(res)
    end
    return res ~= false, detail or "triggered"
end

function Triggers.RequestFromClient(eventID, x, y, z)
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    if not transport then
        local okT, loaded = pcall(require, "PsychopatzCore/Runtime/PC_Transport")
        if okT and type(loaded) == "table" then transport = loaded end
    end
    local modID = (PsychopatzCore and PsychopatzCore.COMMAND_MODULE) or "PsychopatzCore"
    local payload = {
        eventID = tostring(eventID or ""),
        x = tonumber(x),
        y = tonumber(y),
        z = tonumber(z) or 0,
    }
    if transport and type(transport.SendToAuthority) == "function" then
        return transport.SendToAuthority(modID, Triggers.COMMAND, payload)
    end
    if type(sendClientCommand) == "function" then
        sendClientCommand(modID, Triggers.COMMAND, payload)
        return true
    end
    return false, "transport_unavailable"
end

-- Built-in detected Build 42 world-event triggers (idempotent registration).
if not Triggers._builtinsRegistered then
    Triggers._builtinsRegistered = true

    -- 1. Alarms & Meta Sounds
    Triggers.Register("house_alarm", {
        label = "House Alarm (Siren)",
        category = "alarms_meta",
        order = 10,
        variant = "danger",
        description = "Fires a burglar alarm world sound & HOUSE_ALARM signal at the target coordinates.",
        execute = function(ctx)
            addNativeWorldSound(ctx.x, ctx.y, ctx.z, 120, 120)
            playNativeAmbient("burglar2", ctx.x, ctx.y, 120, 1.0)
            -- Reset recent alarm dedupe so rapid repeated debug clicks always fire cleanly.
            EngineSignals.Reset()
            EngineSignals.HandleWorldSound(ctx.x, ctx.y, ctx.z, 120, 120, { _class = "Alarm" })
            return true, "house_alarm_fired"
        end,
    })

    Triggers.Register("helicopter", {
        label = "Helicopter Overhead",
        category = "alarms_meta",
        order = 20,
        variant = "warning",
        description = "Triggers Build 42 testHelicopter() (if available) and emits helicopter meta signal + rumor.",
        execute = function(ctx)
            if type(testHelicopter) == "function" then
                pcall(testHelicopter)
            end
            playNativeAmbient("chopper", ctx.x, ctx.y, 200, 1.0)
            EngineSignals.HandleAmbientSound("chopper", ctx.x, ctx.y)
            Gossip.Emit({
                event = "world.helicopter",
                topic = "world.helicopter",
                timestamp = ctx.worldAgeHours,
                ttlHours = 24,
                args = { place = "overhead" },
            })
            return true, "helicopter_fired"
        end,
    })

    Triggers.Register("gunfire", {
        label = "Distant Gunfire",
        category = "alarms_meta",
        order = 30,
        variant = "danger",
        description = "Fires MetaAssaultRifle1 ambient sound, AMBIENT_META signal, and gunfire rumor.",
        execute = function(ctx)
            addNativeWorldSound(ctx.x, ctx.y, ctx.z, 140, 140)
            playNativeAmbient("MetaAssaultRifle1", ctx.x, ctx.y, 160, 1.0)
            EngineSignals.HandleAmbientSound("MetaAssaultRifle1", ctx.x, ctx.y)
            Gossip.Emit({
                event = "world.gunfire",
                topic = "world.gunfire",
                timestamp = ctx.worldAgeHours,
                ttlHours = 24,
                args = { place = "the next street over" },
            })
            return true, "gunfire_fired"
        end,
    })

    Triggers.Register("scream", {
        label = "Distant Scream",
        category = "alarms_meta",
        order = 40,
        variant = "warning",
        description = "Fires MetaScream ambient sound & AMBIENT_META signal.",
        execute = function(ctx)
            playNativeAmbient("MetaScream", ctx.x, ctx.y, 120, 1.0)
            EngineSignals.HandleAmbientSound("MetaScream", ctx.x, ctx.y)
            return true, "scream_fired"
        end,
    })

    Triggers.Register("dog_bark", {
        label = "Distant Dog Bark",
        category = "alarms_meta",
        order = 50,
        variant = "quiet",
        description = "Fires MetaDogBark ambient sound & AMBIENT_META signal.",
        execute = function(ctx)
            playNativeAmbient("MetaDogBark", ctx.x, ctx.y, 100, 1.0)
            EngineSignals.HandleAmbientSound("MetaDogBark", ctx.x, ctx.y)
            return true, "dog_bark_fired"
        end,
    })

    Triggers.Register("wolf_howl", {
        label = "Wolf Howl",
        category = "alarms_meta",
        order = 60,
        variant = "quiet",
        description = "Fires MetaWolfHowl ambient sound & AMBIENT_META signal.",
        execute = function(ctx)
            playNativeAmbient("MetaWolfHowl", ctx.x, ctx.y, 120, 1.0)
            EngineSignals.HandleAmbientSound("MetaWolfHowl", ctx.x, ctx.y)
            return true, "wolf_howl_fired"
        end,
    })

    -- 2. Weather & Sky
    Triggers.Register("thunder_strike", {
        label = "Thunder & Lightning Strike",
        category = "weather",
        order = 10,
        variant = "warning",
        description = "Fires WEATHER_THUNDER strike/lightning/rumble signal at the target point.",
        execute = function(ctx)
            EngineSignals.HandleThunderEvent(ctx.x, ctx.y, true, true, true)
            return true, "thunder_fired"
        end,
    })

    Triggers.Register("weather_rain", {
        label = "Weather: Rain",
        category = "weather",
        order = 20,
        variant = "primary",
        usesCoords = false,
        description = "Triggers rain weather period transition across ClimateManager & EngineSignals.",
        execute = function()
            local cm = type(getClimateManager) == "function" and getClimateManager() or nil
            if cm then
                safeCall(cm, "triggerCustomWeatherStage", 1, 2.0)
            end
            EngineSignals.HandleWeatherPeriod("start", {
                stageID = 1,
                weather = "rain",
                isRaining = true,
                intensity = 0.65,
            })
            return true, "weather_rain_fired"
        end,
    })

    Triggers.Register("weather_storm", {
        label = "Weather: Thunderstorm",
        category = "weather",
        order = 30,
        variant = "warning",
        usesCoords = false,
        description = "Triggers thunderstorm weather period across ClimateManager & EngineSignals.",
        execute = function()
            local cm = type(getClimateManager) == "function" and getClimateManager() or nil
            if cm then
                safeCall(cm, "transmitTriggerStorm", 2.0)
            end
            EngineSignals.HandleWeatherPeriod("start", {
                stageID = 3,
                weather = "storm",
                isStorm = true,
                isRaining = true,
                intensity = 0.90,
            })
            return true, "weather_storm_fired"
        end,
    })

    Triggers.Register("weather_blizzard", {
        label = "Weather: Blizzard (Cold)",
        category = "weather",
        order = 40,
        variant = "primary",
        usesCoords = false,
        description = "Triggers blizzard weather period (tests cold weather dressing & blizzard beats).",
        execute = function()
            local cm = type(getClimateManager) == "function" and getClimateManager() or nil
            if cm then
                safeCall(cm, "transmitTriggerBlizzard", 2.0)
            end
            EngineSignals.HandleWeatherPeriod("start", {
                stageID = 7,
                weather = "blizzard",
                isBlizzard = true,
                isStorm = true,
                isSnowing = true,
                intensity = 1.0,
            })
            return true, "weather_blizzard_fired"
        end,
    })

    Triggers.Register("weather_fog", {
        label = "Weather: Dense Fog",
        category = "weather",
        order = 50,
        variant = "quiet",
        usesCoords = false,
        description = "Triggers fog weather period signal.",
        execute = function()
            EngineSignals.HandleWeatherPeriod("start", {
                weather = "fog",
                isFog = true,
                intensity = 0.85,
            })
            return true, "weather_fog_fired"
        end,
    })

    Triggers.Register("weather_clear", {
        label = "Weather: Clear Skies",
        category = "weather",
        order = 60,
        variant = "success",
        usesCoords = false,
        description = "Stops active weather period and emits clear weather signal.",
        execute = function()
            local cm = type(getClimateManager) == "function" and getClimateManager() or nil
            if cm then
                safeCall(cm, "transmitStopWeather")
            end
            EngineSignals.HandleWeatherPeriod("stop", {
                weather = "clear",
                intensity = 0,
            })
            return true, "weather_clear_fired"
        end,
    })

    -- 3. Utilities & Grounded Gossip Rumors
    Triggers.Register("power_shutoff", {
        label = "Power Grid Shutoff Signal",
        category = "utilities_rumors",
        order = 10,
        variant = "danger",
        usesCoords = false,
        description = "Emits ELECTRICITY_CHANGED (hydroPowerOn=false) + power shutoff Core Gossip rumor.",
        execute = function(ctx)
            EngineSignals.HandleElectricityChanged({
                hydroPowerOn = false,
                x = ctx.x,
                y = ctx.y,
                z = ctx.z,
            })
            Gossip.Emit({
                event = "world.power_shutoff",
                topic = "world.power_shutoff",
                timestamp = ctx.worldAgeHours,
                ttlHours = 48,
                args = {},
            })
            return true, "power_shutoff_fired"
        end,
    })

    Triggers.Register("gossip_alarm_rumor", {
        label = "Inject Alarm Gossip Rumor",
        category = "utilities_rumors",
        order = 20,
        variant = "quiet",
        description = "Emits a fresh grounded world.house_alarm rumor into PsychopatzCore.Gossip.",
        execute = function(ctx)
            Gossip.Emit({
                event = "world.house_alarm",
                topic = "world.house_alarm",
                timestamp = ctx.worldAgeHours,
                ttlHours = 24,
                args = { place = "nearby (" .. tostring(ctx.x) .. ", " .. tostring(ctx.y) .. ")" },
            })
            return true, "gossip_alarm_injected"
        end,
    })

    Triggers.Register("gossip_horde_rumor", {
        label = "Inject Horde Movement Rumor",
        category = "utilities_rumors",
        order = 30,
        variant = "quiet",
        description = "Emits a fresh grounded world.horde_shift rumor into PsychopatzCore.Gossip.",
        execute = function(ctx)
            Gossip.Emit({
                event = "world.horde_shift",
                topic = "world.horde_shift",
                timestamp = ctx.worldAgeHours,
                ttlHours = 24,
                args = { place = "the highway (" .. tostring(ctx.x) .. ", " .. tostring(ctx.y) .. ")" },
            })
            return true, "gossip_horde_injected"
        end,
    })
end

return Triggers
