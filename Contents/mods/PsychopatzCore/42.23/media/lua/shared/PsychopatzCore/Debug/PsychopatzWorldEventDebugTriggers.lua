-- Native Base-Game World Event Debug Triggers & Dynamic Pipeline Discovery.
--
-- Every built-in trigger drives the REAL Project Zomboid Build 42 engine API
-- (AmbientStreamManager:doAlarm, testHelicopter/endHelicopter, doGunEvent,
-- ClimateManager:triggerCustomWeatherStage / stopWeatherAndThunder,
-- ThunderStorm:triggerThunderEvent, SandboxOptions ElecShut/WaterShut) with
-- ZERO synthetic EngineSignals fakes — so testing validates 100% of the real
-- PZ Engine -> Events.On* -> PC_EngineSignals -> mod-subscriber pipeline.
--
-- Dynamically discovers:
--   * Native & modded WeatherPeriod.STAGE_* constants
--   * Active PC_EngineSignals signal types & all mod subscribers
--   * Registered Events.On* world/weather/sound/event hooks (vanilla & modded)
--   * Active PsychopatzCore.ScopedWorldEvents & PsychopatzCore.Gossip topics
--   * Any custom triggers registered by third-party mods via Triggers.Register()
--
-- Observer-gated live signal capture imposes ZERO cost when Debug GUI is closed.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.WorldEventDebugTriggers = PsychopatzCore.WorldEventDebugTriggers or {}

local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local EngineSignals = require "PsychopatzCore/Events/PC_EngineSignals"
local Gossip = require "PsychopatzCore/WorldKnowledge/PsychopatzGossip"

local Triggers = PsychopatzCore.WorldEventDebugTriggers

Triggers.COMMAND = "DebugTriggerWorldEvent"
Triggers.SNAPSHOT_COMMAND = "DebugWorldEventSnapshotRequest"
Triggers.CAPTURE_COMMAND = "DebugWorldEventCaptureToggle"
Triggers.SNAPSHOT_EVENT = "DebugWorldEventSnapshot"
Triggers.RESULT_EVENT = "DebugWorldEventTriggerResult"
Triggers.MAX_TRIGGERS = 64
Triggers.MAX_LIVE_FEED = 40
Triggers.MONITOR_SUB_ID = "psychopatz.debug.world_event_live_monitor"

Triggers.CATEGORIES = {
    { id = "alarms_meta", label = "Alarms & Meta (Native PZ)", order = 10 },
    { id = "weather", label = "Weather & Sky (Native PZ)", order = 20 },
    { id = "utilities", label = "Grid Utilities (Native PZ)", order = 30 },
    { id = "modded", label = "Modded Triggers", order = 40 },
}

Triggers.entries = Triggers.entries or {}
Triggers.revision = tonumber(Triggers.revision) or 0
Triggers.liveFeed = Triggers.liveFeed or {}
Triggers.liveCaptureEnabled = Triggers.liveCaptureEnabled == true
Triggers._savedElecShut = Triggers._savedElecShut or nil
Triggers._savedWaterShut = Triggers._savedWaterShut or nil
Triggers._feedSeq = tonumber(Triggers._feedSeq) or 0

local function sortTriggerAsc(a, b)
    local oa = tonumber(a.order) or 100
    local ob = tonumber(b.order) or 100
    if oa ~= ob then return oa < ob end
    return tostring(a.id) < tostring(b.id)
end

local function sortTextAsc(a, b)
    return tostring(a) < tostring(b)
end

local function sortStageAsc(a, b)
    local sa = tonumber(a.stageID) or 999
    local sb = tonumber(b.stageID) or 999
    if sa ~= sb then return sa < sb end
    return tostring(a.constName) < tostring(b.constName)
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

local function isPureMPClient()
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if role and type(role.IsClientOnly) == "function" then
        return role.IsClientOnly() == true
    end
    return type(isClient) == "function" and isClient() == true
        and not (type(isServer) == "function" and isServer() == true)
end

-- Resolves the nearest real Build 42 RoomDef around (x, y) for native doAlarm(roomDef, true).
local function findNearestRoomDef(x, y, searchRadius)
    local ix, iy = math.floor(tonumber(x) or 0), math.floor(tonumber(y) or 0)
    local radius = math.max(8, math.min(80, math.floor(tonumber(searchRadius) or 48)))

    -- 1. Direct loaded grid square at (x, y, 0)
    local cell = type(getCell) == "function" and getCell() or nil
    if cell and type(cell.getGridSquare) == "function" then
        local okSq, sq = pcall(cell.getGridSquare, cell, ix, iy, 0)
        if okSq and sq then
            local okR, room = safeCall(sq, "getRoom")
            if okR and room then
                local okDef, rDef = safeCall(room, "getRoomDef")
                if okDef and rDef then return rDef end
            end
        end
    end

    -- 2. MetaGrid building lookup at (x, y) or within searchRadius
    local world = type(getWorld) == "function" and getWorld() or nil
    local okMG, mg = safeCall(world, "getMetaGrid")
    if okMG and mg then
        local okB, bDef = safeCall(mg, "getBuildingAtRelax", ix, iy)
        if okB and bDef then
            local okFR, rDef = safeCall(bDef, "getFirstRoom")
            if okFR and rDef then return rDef end
        end
        if type(ArrayList) == "table" and type(ArrayList.new) == "function"
            and type(mg.getBuildingsIntersecting) == "function"
        then
            local okList, list = pcall(ArrayList.new)
            if okList and list then
                local okQ = pcall(mg.getBuildingsIntersecting, mg,
                    ix - radius, iy - radius, radius * 2, radius * 2, list)
                if okQ then
                    local okSz, sz = safeCall(list, "size")
                    local bestRoom, bestDistSq = nil, math.huge
                    for idx = 0, (tonumber(sz) or 0) - 1 do
                        local okGet, bd = safeCall(list, "get", idx)
                        if okGet and bd then
                            local okFR, rDef = safeCall(bd, "getFirstRoom")
                            if okFR and rDef then
                                local okX, bx = safeCall(bd, "getX")
                                local okY, by = safeCall(bd, "getY")
                                local dx = (tonumber(bx) or ix) - ix
                                local dy = (tonumber(by) or iy) - iy
                                local dSq = dx * dx + dy * dy
                                if dSq < bestDistSq then
                                    bestDistSq = dSq
                                    bestRoom = rDef
                                end
                            end
                        end
                    end
                    if bestRoom then return bestRoom end
                end
            end
        end
    end

    -- 3. Bounded spiral probe on loaded cell squares (fallback when MetaGrid list is unavailable)
    if cell and type(cell.getGridSquare) == "function" then
        for step = 4, math.min(radius, 32), 4 do
            for ox = -step, step, 4 do
                for oy = -step, step, 4 do
                    if math.abs(ox) == step or math.abs(oy) == step then
                        local okSq, sq = pcall(cell.getGridSquare, cell, ix + ox, iy + oy, 0)
                        if okSq and sq then
                            local okR, room = safeCall(sq, "getRoom")
                            if okR and room then
                                local okDef, rDef = safeCall(room, "getRoomDef")
                                if okDef and rDef then return rDef end
                            end
                        end
                    end
                end
            end
        end
    end
    return nil
end

local function formatStageLabel(constName)
    local clean = string.gsub(tostring(constName or ""), "^STAGE_", "")
    clean = string.gsub(string.lower(clean), "_", " ")
    clean = string.gsub(clean, "(%a)([%w']*)", function(first, rest)
        return string.upper(first) .. rest
    end)
    return clean
end

local SKIP_WEATHER_STAGES = {
    STAGE_START = true,
    STAGE_CLEARING = true,
    STAGE_INTERMEZZO = true,
    STAGE_MAX = true,
}

-- Dynamically discovers all WeatherPeriod.STAGE_* constants (vanilla + any modded stages).
function Triggers.DiscoverWeatherStages()
    local found = {}
    local seenID = {}
    local wp = rawget(_G, "WeatherPeriod")
    if type(wp) == "table" or type(wp) == "userdata" then
        local okPairs = pcall(function()
            for k, v in pairs(wp) do
                local name = tostring(k or "")
                if string.sub(name, 1, 6) == "STAGE_" and not SKIP_WEATHER_STAGES[name] then
                    local num = tonumber(v)
                    if num ~= nil and not seenID[num] then
                        seenID[num] = true
                        found[#found + 1] = {
                            constName = name,
                            stageID = math.floor(num),
                            label = formatStageLabel(name),
                            source = (num >= 10) and "Modded/Custom" or "Base PZ",
                        }
                    end
                end
            end
        end)
        if not okPairs then found = {} end
    end
    if #found == 0 then
        -- Headless/fallback table matching verified Build 42 WeatherPeriod.java constants.
        found = {
            { constName = "STAGE_SHOWERS", stageID = 1, label = "Showers (Rain)", source = "Base PZ" },
            { constName = "STAGE_HEAVY_PRECIP", stageID = 2, label = "Heavy Precip", source = "Base PZ" },
            { constName = "STAGE_STORM", stageID = 3, label = "Thunderstorm", source = "Base PZ" },
            { constName = "STAGE_MODERATE", stageID = 5, label = "Moderate Rain", source = "Base PZ" },
            { constName = "STAGE_DRIZZLE", stageID = 6, label = "Drizzle", source = "Base PZ" },
            { constName = "STAGE_BLIZZARD", stageID = 7, label = "Blizzard (Cold)", source = "Base PZ" },
            { constName = "STAGE_TROPICAL_STORM", stageID = 8, label = "Tropical Storm", source = "Base PZ" },
        }
    end
    PCUtil.sort(found, sortStageAsc)
    return found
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
        category = tostring(spec.category or "modded"),
        sourceMod = tostring(spec.sourceMod or "Base PZ"),
        description = tostring(spec.description or ""),
        order = tonumber(spec.order) or 100,
        variant = tostring(spec.variant or "quiet"),
        usesCoords = spec.usesCoords ~= false,
        native = spec.native ~= false,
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

-- Synchronizes dynamically discovered WeatherPeriod.STAGE_* constants into
-- native weather triggers so any modded weather stage becomes 1-click testable.
function Triggers.SyncDynamicWeatherTriggers()
    local stages = Triggers.DiscoverWeatherStages()
    for i = 1, #stages do
        local st = stages[i]
        local tid = "weather_stage_" .. tostring(st.stageID)
        if not Triggers.entries[tid] then
            local stageID = st.stageID
            local stageName = st.constName
            local isSevere = stageID == 3 or stageID == 7 or stageID == 8 or stageID >= 10
            Triggers.Register(tid, {
                label = "Weather: " .. st.label,
                category = "weather",
                sourceMod = st.source,
                order = 20 + stageID,
                variant = stageID == 7 and "primary" or (isSevere and "warning" or "quiet"),
                usesCoords = false,
                native = true,
                description = "Calls native ClimateManager:triggerCustomWeatherStage("
                    .. tostring(stageName) .. " [" .. tostring(stageID) .. "], 4.0).",
                execute = function()
                    local cm = type(getClimateManager) == "function" and getClimateManager() or nil
                    if not cm then return false, "climate_manager_unavailable" end
                    if isPureMPClient() then
                        if stageID == 3 then
                            safeCall(cm, "transmitTriggerStorm", 4.0)
                        elseif stageID == 7 then
                            safeCall(cm, "transmitTriggerBlizzard", 4.0)
                        elseif stageID == 8 then
                            safeCall(cm, "transmitTriggerTropical", 4.0)
                        else
                            safeCall(cm, "transmitGenerateWeather", 0.75, 0)
                        end
                        return true, "transmitted_stage_" .. tostring(stageID)
                    end
                    local ok, triggered = safeCall(cm, "triggerCustomWeatherStage", stageID, 4.0)
                    if not ok then return false, "trigger_stage_error" end
                    return triggered ~= false, "native_stage_" .. tostring(stageID)
                end,
            })
        end
    end
    return #stages
end

-- Observer-gated live signal capture (0 cost when Debug GUI is closed).
function Triggers.SetLiveCapture(enabled)
    local want = enabled == true
    if want == Triggers.liveCaptureEnabled then
        return Triggers.liveCaptureEnabled
    end
    Triggers.liveCaptureEnabled = want
    if want then
        EngineSignals.Subscribe("*", Triggers.MONITOR_SUB_ID, function(sig)
            if type(sig) ~= "table" then return end
            Triggers._feedSeq = (tonumber(Triggers._feedSeq) or 0) + 1
            local subs = EngineSignals._subscribers and EngineSignals._subscribers[sig.type] or nil
            local subCount = 0
            if type(subs) == "table" then
                for k in pairs(subs) do
                    if k ~= Triggers.MONITOR_SUB_ID then subCount = subCount + 1 end
                end
            end
            local detailParts = {}
            if sig.origin then detailParts[#detailParts + 1] = "origin=" .. tostring(sig.origin) end
            if sig.category then detailParts[#detailParts + 1] = "cat=" .. tostring(sig.category) end
            if sig.soundName and sig.soundName ~= "" then detailParts[#detailParts + 1] = "sound=" .. tostring(sig.soundName) end
            if sig.weather then detailParts[#detailParts + 1] = "weather=" .. tostring(sig.weather) end
            if sig.phase then detailParts[#detailParts + 1] = "phase=" .. tostring(sig.phase) end
            if sig.hydroPowerOn ~= nil then detailParts[#detailParts + 1] = "powerOn=" .. tostring(sig.hydroPowerOn) end
            if sig.x ~= nil and sig.y ~= nil then
                detailParts[#detailParts + 1] = "(" .. tostring(math.floor(tonumber(sig.x) or 0))
                    .. "," .. tostring(math.floor(tonumber(sig.y) or 0)) .. ")"
            end
            detailParts[#detailParts + 1] = "subs=" .. tostring(subCount)
            Triggers.liveFeed[#Triggers.liveFeed + 1] = {
                seq = Triggers._feedSeq,
                signalType = tostring(sig.type or "?"),
                worldAgeHours = tonumber(sig.worldAgeHours) or EngineSignals.GetWorldAgeHours(),
                detail = table.concat(detailParts, " | "),
            }
            while #Triggers.liveFeed > Triggers.MAX_LIVE_FEED do
                table.remove(Triggers.liveFeed, 1)
            end
        end, 999)
    else
        EngineSignals.Unsubscribe("*", Triggers.MONITOR_SUB_ID)
    end
    return Triggers.liveCaptureEnabled
end

function Triggers.ClearLiveFeed()
    Triggers.liveFeed = {}
    return true
end

local EVENT_NAME_PATTERNS = {
    "alarm", "sound", "weather", "thunder", "chopper", "heli",
    "electric", "event", "storm", "blizzard", "gossip", "world",
}

local function isWorldEventHookName(name)
    local low = string.lower(tostring(name or ""))
    if string.sub(low, 1, 2) ~= "on" then return false end
    for i = 1, #EVENT_NAME_PATTERNS do
        if string.find(low, EVENT_NAME_PATTERNS[i], 1, true) ~= nil then
            return true
        end
    end
    return false
end

-- Builds a compact, read-only dynamic discovery snapshot of every base-game and
-- modded event pipeline currently wired in the running world.
function Triggers.BuildDiscoverySnapshot()
    Triggers.SyncDynamicWeatherTriggers()

    -- 1. All PC_EngineSignals types (built-in + any custom modded signal types) & subscribers
    local signalTypesSet = {}
    for _, sigType in pairs(EngineSignals.TYPES or {}) do
        signalTypesSet[tostring(sigType)] = true
    end
    for sigType in pairs(EngineSignals._subscribers or {}) do
        if sigType ~= "*" then signalTypesSet[tostring(sigType)] = true end
    end
    local signalKeys = {}
    for k in pairs(signalTypesSet) do signalKeys[#signalKeys + 1] = k end
    PCUtil.sort(signalKeys, sortTextAsc)

    local signals = {}
    for i = 1, #signalKeys do
        local sigType = signalKeys[i]
        local bucket = EngineSignals._subscribers and EngineSignals._subscribers[sigType] or {}
        local subIDs = {}
        for id in pairs(bucket) do
            if id ~= Triggers.MONITOR_SUB_ID then
                subIDs[#subIDs + 1] = tostring(id)
            end
        end
        PCUtil.sort(subIDs, sortTextAsc)
        signals[#signals + 1] = {
            signalType = sigType,
            subscriberCount = #subIDs,
            subscribers = subIDs,
            isCustomModded = (EngineSignals.TYPES and EngineSignals.TYPES[sigType] == nil) == true,
        }
    end

    -- 2. Dynamically detected PZ/Mod Events.On* world-event hooks
    local engineHooks = {}
    if type(Events) == "table" then
        local hookNames = {}
        for evName in pairs(Events) do
            if isWorldEventHookName(evName) then
                hookNames[#hookNames + 1] = tostring(evName)
            end
        end
        PCUtil.sort(hookNames, sortTextAsc)
        for i = 1, #hookNames do
            local name = hookNames[i]
            engineHooks[#engineHooks + 1] = {
                name = name,
                observedByCore = (EngineSignals._hookedEvents and EngineSignals._hookedEvents[name] == true) == true,
            }
        end
    end

    -- 3. Active ScopedWorldEvents (vanilla adapter + Hoomans + DynamicTrading + any addon)
    local scopedActive = {}
    local swe = PsychopatzCore and PsychopatzCore.ScopedWorldEvents or nil
    if swe and type(swe.ListActive) == "function" then
        local okList, active = pcall(swe.ListActive, EngineSignals.GetWorldAgeHours())
        if okList and type(active) == "table" then
            for i = 1, #active do
                local ev = active[i]
                if type(ev) == "table" then
                    scopedActive[#scopedActive + 1] = {
                        id = tostring(ev.eventID or ev.id or i),
                        kind = tostring(ev.kind or ev.eventType or "?"),
                        source = tostring(ev.source or ev.ownerMod or "unknown"),
                        scope = tostring(ev.scope or "global"),
                    }
                end
            end
        end
    end

    -- 4. All self-registered Gossip topics (Core + Hoomans + DynamicTrading + any addon)
    local gossipTopics = {}
    if Gossip and type(Gossip.ListTopics) == "function" then
        local topics = Gossip.ListTopics() or {}
        for i = 1, #topics do
            local t = topics[i]
            gossipTopics[#gossipTopics + 1] = {
                id = tostring(t.id or "?"),
                label = tostring(t.label or t.id or "?"),
                domain = tostring(t.domain or "world"),
            }
        end
    end

    -- 5. All registered triggers (serializable metadata for client GUI)
    local triggerRows = {}
    local allTrigs = Triggers.List()
    for i = 1, #allTrigs do
        local tr = allTrigs[i]
        triggerRows[#triggerRows + 1] = {
            id = tr.id,
            label = tr.label,
            category = tr.category,
            sourceMod = tr.sourceMod,
            description = tr.description,
            order = tr.order,
            variant = tr.variant,
            usesCoords = tr.usesCoords,
            native = tr.native,
        }
    end

    -- 6. Recent live feed (newest first)
    local feed = {}
    for i = #Triggers.liveFeed, 1, -1 do
        feed[#feed + 1] = Triggers.liveFeed[i]
    end

    return {
        worldAgeHours = EngineSignals.GetWorldAgeHours(),
        liveCaptureEnabled = Triggers.liveCaptureEnabled == true,
        triggers = triggerRows,
        weatherStages = Triggers.DiscoverWeatherStages(),
        signals = signals,
        engineHooks = engineHooks,
        scopedWorldEvents = scopedActive,
        gossipTopics = gossipTopics,
        liveFeed = feed,
    }
end

function Triggers.Execute(id, ctx)
    Triggers.SyncDynamicWeatherTriggers()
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

local function sendCommandToAuthority(command, payload)
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    if not transport then
        local okT, loaded = pcall(require, "PsychopatzCore/Runtime/PC_Transport")
        if okT and type(loaded) == "table" then transport = loaded end
    end
    local modID = (PsychopatzCore and PsychopatzCore.COMMAND_MODULE) or "PsychopatzCore"
    if transport and type(transport.SendToAuthority) == "function" then
        return transport.SendToAuthority(modID, command, payload or {})
    end
    if type(sendClientCommand) == "function" then
        sendClientCommand(modID, command, payload or {})
        return true
    end
    return false, "transport_unavailable"
end

function Triggers.RequestFromClient(eventID, x, y, z)
    return sendCommandToAuthority(Triggers.COMMAND, {
        eventID = tostring(eventID or ""),
        x = tonumber(x),
        y = tonumber(y),
        z = tonumber(z) or 0,
    })
end

function Triggers.RequestSnapshot()
    return sendCommandToAuthority(Triggers.SNAPSHOT_COMMAND, {})
end

function Triggers.RequestLiveCapture(enabled, clearFeed)
    return sendCommandToAuthority(Triggers.CAPTURE_COMMAND, {
        enabled = enabled == true,
        clear = clearFeed == true,
    })
end

-- Built-in 100% NATIVE Project Zomboid Build 42 pipeline triggers (zero fake signals).
if not Triggers._builtinsRegistered then
    Triggers._builtinsRegistered = true

    -- 1. Alarms & Meta Sounds (Native PZ APIs)
    Triggers.Register("house_alarm", {
        label = "House Alarm (Nearest Building)",
        category = "alarms_meta",
        sourceMod = "Base PZ",
        order = 10,
        variant = "danger",
        native = true,
        description = "Calls native AmbientStreamManager:doAlarm(roomDef, true) on the nearest building (plays real 49s siren, pulls zombies, fires real OnWorldSound/OnAmbientSound).",
        execute = function(ctx)
            local asm = type(getAmbientStreamManager) == "function" and getAmbientStreamManager() or nil
            if not asm then return false, "ambient_stream_manager_unavailable" end
            local roomDef = findNearestRoomDef(ctx.x, ctx.y, 48)
            if not roomDef then
                return false, "no_building_within_48_tiles"
            end
            local ok, err = safeCall(asm, "doAlarm", roomDef, true)
            if not ok then return false, tostring(err) end
            return true, "native_doAlarm_fired"
        end,
    })

    Triggers.Register("helicopter_start", {
        label = "Helicopter: Start",
        category = "alarms_meta",
        sourceMod = "Base PZ",
        order = 20,
        variant = "warning",
        usesCoords = false,
        native = true,
        description = "Calls native Build 42 testHelicopter() (flies real helicopter, pulls zombies, detected organically by ObserveHelicopterEpisode).",
        execute = function()
            if type(testHelicopter) ~= "function" then
                return false, "testHelicopter_unavailable"
            end
            local ok, err = pcall(testHelicopter)
            if not ok then return false, tostring(err) end
            return true, "native_helicopter_started"
        end,
    })

    Triggers.Register("helicopter_stop", {
        label = "Helicopter: Stop",
        category = "alarms_meta",
        sourceMod = "Base PZ",
        order = 25,
        variant = "quiet",
        usesCoords = false,
        native = true,
        description = "Calls native Build 42 endHelicopter() to deactivate the active helicopter.",
        execute = function()
            if type(endHelicopter) ~= "function" then
                return false, "endHelicopter_unavailable"
            end
            local ok, err = pcall(endHelicopter)
            if not ok then return false, tostring(err) end
            return true, "native_helicopter_stopped"
        end,
    })

    Triggers.Register("gunfire", {
        label = "Distant Gunfire Event",
        category = "alarms_meta",
        sourceMod = "Base PZ",
        order = 30,
        variant = "danger",
        usesCoords = false,
        native = true,
        description = "Calls native AmbientStreamManager:doGunEvent() (real 600-tile gunshot sound + MP sync + native OnAmbientSound).",
        execute = function()
            local asm = type(getAmbientStreamManager) == "function" and getAmbientStreamManager() or nil
            if not asm then return false, "ambient_stream_manager_unavailable" end
            local ok, err = safeCall(asm, "doGunEvent")
            if not ok then return false, tostring(err) end
            return true, "native_doGunEvent_fired"
        end,
    })

    -- 2. Weather & Sky (Native PZ ClimateManager & ThunderStorm)
    Triggers.Register("thunder_strike", {
        label = "Thunder & Lightning Strike",
        category = "weather",
        sourceMod = "Base PZ",
        order = 10,
        variant = "warning",
        native = true,
        description = "Calls native ThunderStorm:triggerThunderEvent(x, y, true, true, true) (real flash, thunderclap, 5000-tile sound, native OnThunderEvent).",
        execute = function(ctx)
            local cm = type(getClimateManager) == "function" and getClimateManager() or nil
            local okTS, ts = safeCall(cm, "getThunderStorm")
            if not okTS or not ts then return false, "thunderstorm_unavailable" end
            local ok, err = safeCall(ts, "triggerThunderEvent", ctx.x, ctx.y, true, true, true)
            if not ok then return false, tostring(err) end
            return true, "native_thunder_fired"
        end,
    })

    Triggers.Register("weather_clear", {
        label = "Weather: Stop & Clear Skies",
        category = "weather",
        sourceMod = "Base PZ",
        order = 90,
        variant = "success",
        usesCoords = false,
        native = true,
        description = "Calls native ClimateManager:stopWeatherAndThunder() (or transmitStopWeather on MP client).",
        execute = function()
            local cm = type(getClimateManager) == "function" and getClimateManager() or nil
            if not cm then return false, "climate_manager_unavailable" end
            if isPureMPClient() then
                safeCall(cm, "transmitStopWeather")
                return true, "transmitted_stop_weather"
            end
            local ok, err = safeCall(cm, "stopWeatherAndThunder")
            if not ok then return false, tostring(err) end
            return true, "native_weather_stopped"
        end,
    })

    -- Dynamically register all discovered WeatherPeriod.STAGE_* stages (vanilla + modded)
    Triggers.SyncDynamicWeatherTriggers()

    -- 3. Grid Utilities (Native PZ SandboxOptions + checkHaveElectricity)
    Triggers.Register("power_shutoff", {
        label = "Power Grid: Cut Power",
        category = "utilities",
        sourceMod = "Base PZ",
        order = 10,
        variant = "danger",
        usesCoords = false,
        native = true,
        description = "Cuts real world electricity via SandboxOptions ElecShutModifier = -1 + checkHaveElectricity() (plays real shutdown sound & fires native OnElectricityChanged).",
        execute = function()
            local sb = type(getSandboxOptions) == "function" and getSandboxOptions() or nil
            if not sb then return false, "sandbox_options_unavailable" end
            if Triggers._savedElecShut == nil then
                local okCur, cur = safeCall(sb, "getElecShutModifier")
                Triggers._savedElecShut = (okCur and tonumber(cur)) or 14
            end
            safeCall(sb, "set", "ElecShutModifier", -1)
            if type(SandboxVars) == "table" then SandboxVars.ElecShutModifier = -1 end
            local asm = type(getAmbientStreamManager) == "function" and getAmbientStreamManager() or nil
            if asm then safeCall(asm, "checkHaveElectricity") end
            return true, "native_power_cut"
        end,
    })

    Triggers.Register("power_restore", {
        label = "Power Grid: Restore Power",
        category = "utilities",
        sourceMod = "Base PZ",
        order = 20,
        variant = "success",
        usesCoords = false,
        native = true,
        description = "Restores real world electricity via SandboxOptions ElecShutModifier + checkHaveElectricity().",
        execute = function()
            local sb = type(getSandboxOptions) == "function" and getSandboxOptions() or nil
            if not sb then return false, "sandbox_options_unavailable" end
            local daysNow = math.floor(EngineSignals.GetWorldAgeHours() / 24)
            local restoreVal = math.max(daysNow + 30, tonumber(Triggers._savedElecShut) or 30)
            safeCall(sb, "set", "ElecShutModifier", restoreVal)
            if type(SandboxVars) == "table" then SandboxVars.ElecShutModifier = restoreVal end
            local asm = type(getAmbientStreamManager) == "function" and getAmbientStreamManager() or nil
            if asm then safeCall(asm, "checkHaveElectricity") end
            return true, "native_power_restored:" .. tostring(restoreVal) .. "d"
        end,
    })

    Triggers.Register("water_shutoff", {
        label = "Water Grid: Cut Water",
        category = "utilities",
        sourceMod = "Base PZ",
        order = 30,
        variant = "danger",
        usesCoords = false,
        native = true,
        description = "Cuts real world water via SandboxOptions WaterShutModifier = -1.",
        execute = function()
            local sb = type(getSandboxOptions) == "function" and getSandboxOptions() or nil
            if not sb then return false, "sandbox_options_unavailable" end
            if Triggers._savedWaterShut == nil then
                local okCur, cur = safeCall(sb, "getWaterShutModifier")
                Triggers._savedWaterShut = (okCur and tonumber(cur)) or 14
            end
            safeCall(sb, "set", "WaterShutModifier", -1)
            if type(SandboxVars) == "table" then SandboxVars.WaterShutModifier = -1 end
            return true, "native_water_cut"
        end,
    })

    Triggers.Register("water_restore", {
        label = "Water Grid: Restore Water",
        category = "utilities",
        sourceMod = "Base PZ",
        order = 40,
        variant = "success",
        usesCoords = false,
        native = true,
        description = "Restores real world water via SandboxOptions WaterShutModifier.",
        execute = function()
            local sb = type(getSandboxOptions) == "function" and getSandboxOptions() or nil
            if not sb then return false, "sandbox_options_unavailable" end
            local daysNow = math.floor(EngineSignals.GetWorldAgeHours() / 24)
            local restoreVal = math.max(daysNow + 30, tonumber(Triggers._savedWaterShut) or 30)
            safeCall(sb, "set", "WaterShutModifier", restoreVal)
            if type(SandboxVars) == "table" then SandboxVars.WaterShutModifier = restoreVal end
            return true, "native_water_restored:" .. tostring(restoreVal) .. "d"
        end,
    })
end

return Triggers
