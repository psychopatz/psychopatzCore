-- Native Base-Game World Event Debug Triggers & Dynamic Pipeline Discovery.
-- Drives real Build 42 engine APIs and exposes observer-gated signal capture.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.WorldEventDebugTriggers = PsychopatzCore.WorldEventDebugTriggers or {}

local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local EngineSignals = require "PsychopatzCore/Events/PC_EngineSignals"
local Gossip = require "PsychopatzCore/WorldKnowledge/PsychopatzGossip"
local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"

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

Triggers.Internal = Triggers.Internal or {}
local I = Triggers.Internal
I.PCUtil = PCUtil
I.EngineSignals = EngineSignals
I.Gossip = Gossip

function I.sortTriggerAsc(a, b)
    local oa, ob = tonumber(a.order) or 100, tonumber(b.order) or 100
    if oa ~= ob then return oa < ob end
    return tostring(a.id) < tostring(b.id)
end

function I.sortTextAsc(a, b) return tostring(a) < tostring(b) end

function I.sortStageAsc(a, b)
    local sa, sb = tonumber(a.stageID) or 999, tonumber(b.stageID) or 999
    if sa ~= sb then return sa < sb end
    return tostring(a.constName) < tostring(b.constName)
end

local function countMap(tbl)
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

function I.safeCall(obj, method, ...)
    if obj == nil then return false, nil end
    local fn = obj[method]
    if type(fn) ~= "function" then return false, nil end
    return pcall(fn, obj, ...)
end

function I.isPureMPClient()
    return RuntimeRole.IsPureClient()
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
        id = id, label = tostring(spec.label or id),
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
        if not want or entry.category == want then out[#out + 1] = entry end
    end
    PCUtil.sort(out, I.sortTriggerAsc)
    return out
end

function Triggers.Execute(id, ctx)
    Triggers.SyncDynamicWeatherTriggers()
    local entry = Triggers.Get(id)
    if not entry then return false, "trigger_not_found" end
    ctx = type(ctx) == "table" and ctx or {}
    local px, py, pz = tonumber(ctx.x), tonumber(ctx.y), tonumber(ctx.z) or 0
    if (px == nil or py == nil) and ctx.player then
        local okX, vx = I.safeCall(ctx.player, "getX")
        local okY, vy = I.safeCall(ctx.player, "getY")
        local okZ, vz = I.safeCall(ctx.player, "getZ")
        px, py, pz = okX and tonumber(vx) or 0, okY and tonumber(vy) or 0, okZ and tonumber(vz) or 0
    end
    ctx.x, ctx.y, ctx.z = math.floor(tonumber(px) or 0), math.floor(tonumber(py) or 0), math.floor(tonumber(pz) or 0)
    ctx.worldAgeHours = EngineSignals.GetWorldAgeHours()

    local ok, res, detail = pcall(entry.execute, ctx)
    if not ok then return false, tostring(res) end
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
        eventID = tostring(eventID or ""), x = tonumber(x), y = tonumber(y), z = tonumber(z) or 0,
    })
end

function Triggers.RequestSnapshot()
    return sendCommandToAuthority(Triggers.SNAPSHOT_COMMAND, {})
end

function Triggers.RequestLiveCapture(enabled, clearFeed)
    return sendCommandToAuthority(Triggers.CAPTURE_COMMAND, {
        enabled = enabled == true, clear = clearFeed == true,
    })
end

do local _m = require "PsychopatzCore/Debug/PsychopatzWorldEventDebugTriggers_Discovery"; _m.attach(Triggers) end
do local _m = require "PsychopatzCore/Debug/PsychopatzWorldEventDebugTriggers_Builtins"; _m.attach(Triggers) end

return Triggers
