-- Deterministic 4-stage World Readiness FSM shared across SP, Listen-Host,
-- and Dedicated Multiplayer:
--   BOOTING -> PERSISTENCE_LOADED -> WORLD_ANCHORED -> SIMULATION_ACTIVE
-- Eliminates OnServerStarted / OnGameStart / OnCreatePlayer startup races.
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local Players = require "PsychopatzCore/Runtime/PC_Players"
local Util = require "PsychopatzCore/Collections/PC_Util"
local TickBusMod = require "PsychopatzCore/Events/PC_TickBus"

local WorldReadiness = PsychopatzCore.WorldReadiness or {}
PsychopatzCore.WorldReadiness = WorldReadiness

WorldReadiness.STAGES = {
    BOOTING = "BOOTING",
    PERSISTENCE_LOADED = "PERSISTENCE_LOADED",
    WORLD_ANCHORED = "WORLD_ANCHORED",
    SIMULATION_ACTIVE = "SIMULATION_ACTIVE",
}

local STAGE_RANK = {
    BOOTING = 0,
    PERSISTENCE_LOADED = 1,
    WORLD_ANCHORED = 2,
    SIMULATION_ACTIVE = 3,
}

WorldReadiness._stage = WorldReadiness._stage or "BOOTING"
WorldReadiness._anchor = WorldReadiness._anchor or nil
WorldReadiness._anchorPlayer = WorldReadiness._anchorPlayer or nil
WorldReadiness._context = WorldReadiness._context or nil
WorldReadiness._hooksInstalled = WorldReadiness._hooksInstalled == true
WorldReadiness._probeSubscribed = WorldReadiness._probeSubscribed == true
WorldReadiness._probeTickCounter = WorldReadiness._probeTickCounter or 0
WorldReadiness._probeInterval = WorldReadiness._probeInterval or 15
WorldReadiness._subscribers = WorldReadiness._subscribers or {
    PERSISTENCE_LOADED = {},
    WORLD_ANCHORED = {},
    SIMULATION_ACTIVE = {},
}
WorldReadiness._firedForStage = WorldReadiness._firedForStage or {
    PERSISTENCE_LOADED = {},
    WORLD_ANCHORED = {},
    SIMULATION_ACTIVE = {},
}
WorldReadiness._autoIdSeq = WorldReadiness._autoIdSeq or 0

local function compareSubscriber(left, right)
    if left.priority ~= right.priority then
        return left.priority < right.priority
    end
    return left.id < right.id
end

local function buildContext(extra)
    local ctx = WorldReadiness._context or {}
    ctx.stage = WorldReadiness._stage
    ctx.mode = RuntimeRole.GetMode()
    ctx.hasServerAuthority = RuntimeRole.HasServerAuthority()
    ctx.hasLocalClient = RuntimeRole.HasLocalClient()
    ctx.hasRemoteClients = RuntimeRole.HasRemoteClients()
    if WorldReadiness._anchor then
        ctx.anchor = WorldReadiness._anchor
    end
    if WorldReadiness._anchorPlayer then
        ctx.player = WorldReadiness._anchorPlayer
    end
    if type(extra) == "table" then
        for k, v in pairs(extra) do
            ctx[k] = v
        end
    end
    WorldReadiness._context = ctx
    return ctx
end

local function stopAnchorProbe()
    if WorldReadiness._probeSubscribed and TickBusMod and TickBusMod.TickBus then
        TickBusMod.TickBus.Unsubscribe("core.world_readiness.anchor_probe")
    end
    WorldReadiness._probeSubscribed = false
    WorldReadiness._probeTickCounter = 0
end

local _dispatchScratch = {}

local function dispatchStage(stageName, ctx)
    local bucket = WorldReadiness._subscribers[stageName]
    local fired = WorldReadiness._firedForStage[stageName]
    if not bucket or not fired then return 0 end

    local count = 0
    for _, entry in pairs(bucket) do
        if entry and not fired[entry.id] then
            count = count + 1
            _dispatchScratch[count] = entry
        end
    end
    Util.clearArray(_dispatchScratch, count + 1)
    if count == 0 then return 0 end
    if count > 1 then
        Util.sort(_dispatchScratch, compareSubscriber)
    end

    local ran = 0
    for i = 1, count do
        local entry = _dispatchScratch[i]
        _dispatchScratch[i] = nil
        if entry and not fired[entry.id] then
            fired[entry.id] = true
            Util.safeBoundary("WorldReadiness." .. stageName .. ":" .. entry.id, entry.fn, ctx)
            ran = ran + 1
        end
    end
    return ran
end

function WorldReadiness.GetStage()
    return WorldReadiness._stage
end

function WorldReadiness.IsAtLeast(stageName)
    local current = STAGE_RANK[WorldReadiness._stage] or 0
    local required = STAGE_RANK[stageName] or 0
    return current >= required
end

function WorldReadiness.IsPersistenceLoaded()
    return WorldReadiness.IsAtLeast("PERSISTENCE_LOADED")
end

function WorldReadiness.IsWorldAnchored()
    return WorldReadiness.IsAtLeast("WORLD_ANCHORED")
end

function WorldReadiness.IsSimulationActive()
    return WorldReadiness.IsAtLeast("SIMULATION_ACTIVE")
end

function WorldReadiness.GetAnchor()
    return WorldReadiness._anchor
end

function WorldReadiness.GetContext()
    return buildContext()
end

local function onAnchorProbeTick()
    if WorldReadiness.IsWorldAnchored() then
        stopAnchorProbe()
        return
    end
    WorldReadiness._probeTickCounter = WorldReadiness._probeTickCounter + 1
    if WorldReadiness._probeTickCounter < (WorldReadiness._probeInterval or 15) then
        return
    end
    WorldReadiness._probeTickCounter = 0
    WorldReadiness.TryAnchor()
end

local function ensureAnchorProbe()
    if WorldReadiness.IsWorldAnchored() or WorldReadiness._probeSubscribed then
        return
    end
    if not RuntimeRole.HasServerAuthority() then
        return
    end
    if TickBusMod and TickBusMod.TickBus then
        TickBusMod.TickBus.Subscribe("core.world_readiness.anchor_probe", onAnchorProbeTick, {
            priority = 10,
        })
        WorldReadiness._probeSubscribed = true
    end
end

function WorldReadiness.AnchorWorld(anchor, player, extra)
    if type(anchor) ~= "table" or tonumber(anchor.x) == nil or tonumber(anchor.y) == nil then
        return false, "invalid_world_anchor"
    end
    if not WorldReadiness.IsPersistenceLoaded() then
        WorldReadiness.MarkPersistenceLoaded(extra)
    end
    if WorldReadiness.IsWorldAnchored() then
        return true, "already_anchored"
    end

    WorldReadiness._anchor = {
        x = tonumber(anchor.x),
        y = tonumber(anchor.y),
        z = tonumber(anchor.z) or 0,
    }
    WorldReadiness._anchorPlayer = player or WorldReadiness._anchorPlayer
    stopAnchorProbe()

    WorldReadiness._stage = "WORLD_ANCHORED"
    local anchoredCtx = buildContext(extra)
    dispatchStage("WORLD_ANCHORED", anchoredCtx)

    WorldReadiness._stage = "SIMULATION_ACTIVE"
    local activeCtx = buildContext(extra)
    dispatchStage("SIMULATION_ACTIVE", activeCtx)

    return true, "simulation_active"
end

function WorldReadiness.NotifyPlayerJoined(player, extra)
    if WorldReadiness.IsWorldAnchored() then
        return true, "already_anchored"
    end
    local anchor = Players.GetPlayerAnchor(player)
    if not anchor then
        local foundPlayer, foundAnchor = Players.GetFirstAuthorityPlayer()
        if foundAnchor then
            player = foundPlayer
            anchor = foundAnchor
        end
    end
    if not anchor then
        return false, "player_anchor_unavailable"
    end
    return WorldReadiness.AnchorWorld(anchor, player, extra)
end

function WorldReadiness.TryAnchor(extra)
    if WorldReadiness.IsWorldAnchored() then
        return true, "already_anchored"
    end
    local player, anchor = Players.GetFirstAuthorityPlayer()
    if anchor then
        return WorldReadiness.AnchorWorld(anchor, player, extra)
    end
    return false, "anchor_pending"
end

function WorldReadiness.MarkPersistenceLoaded(extra)
    if not WorldReadiness.IsPersistenceLoaded() then
        WorldReadiness._stage = "PERSISTENCE_LOADED"
        local ctx = buildContext(extra)
        dispatchStage("PERSISTENCE_LOADED", ctx)
    end
    local anchored = WorldReadiness.TryAnchor(extra)
    if not anchored then
        ensureAnchorProbe()
    end
    return true, WorldReadiness._stage
end

local function subscribe(stageName, id, fn, priority)
    if type(id) == "function" then
        priority = fn
        fn = id
        WorldReadiness._autoIdSeq = WorldReadiness._autoIdSeq + 1
        id = "anon_" .. tostring(WorldReadiness._autoIdSeq)
    end
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then
        return false, "invalid_subscriber"
    end
    local bucket = WorldReadiness._subscribers[stageName]
    if not bucket then
        return false, "unknown_stage"
    end
    bucket[id] = {
        id = id,
        fn = fn,
        priority = tonumber(priority) or 100,
    }
    if WorldReadiness.IsAtLeast(stageName) then
        local fired = WorldReadiness._firedForStage[stageName]
        if not fired[id] then
            fired[id] = true
            local ctx = buildContext()
            Util.safeBoundary("WorldReadiness." .. stageName .. ":" .. id, fn, ctx)
        end
    end
    return true
end

function WorldReadiness.OnPersistenceLoaded(id, fn, priority)
    return subscribe("PERSISTENCE_LOADED", id, fn, priority)
end

function WorldReadiness.OnWorldAnchored(id, fn, priority)
    return subscribe("WORLD_ANCHORED", id, fn, priority)
end

function WorldReadiness.OnSimulationReady(id, fn, priority)
    return subscribe("SIMULATION_ACTIVE", id, fn, priority)
end

function WorldReadiness.Unsubscribe(stageName, id)
    local bucket = WorldReadiness._subscribers[tostring(stageName or "")]
    if not bucket then return false end
    id = tostring(id or "")
    if not bucket[id] then return false end
    bucket[id] = nil
    local fired = WorldReadiness._firedForStage[stageName]
    if fired then fired[id] = nil end
    return true
end

function WorldReadiness.Reset(opts)
    opts = type(opts) == "table" and opts or nil
    stopAnchorProbe()
    WorldReadiness._stage = "BOOTING"
    WorldReadiness._anchor = nil
    WorldReadiness._anchorPlayer = nil
    WorldReadiness._context = nil
    Util.clearTable(WorldReadiness._firedForStage.PERSISTENCE_LOADED)
    Util.clearTable(WorldReadiness._firedForStage.WORLD_ANCHORED)
    Util.clearTable(WorldReadiness._firedForStage.SIMULATION_ACTIVE)
    if opts and opts.clearSubscribers == true then
        Util.clearTable(WorldReadiness._subscribers.PERSISTENCE_LOADED)
        Util.clearTable(WorldReadiness._subscribers.WORLD_ANCHORED)
        Util.clearTable(WorldReadiness._subscribers.SIMULATION_ACTIVE)
    end
    if opts and opts.resetHooks == true then
        WorldReadiness._hooksInstalled = false
    end
    return true
end

local function onInitGlobalModData()
    WorldReadiness.MarkPersistenceLoaded({ trigger = "OnInitGlobalModData" })
end

local function onServerStarted()
    WorldReadiness.MarkPersistenceLoaded({ trigger = "OnServerStarted" })
end

local function onGameStart()
    WorldReadiness.MarkPersistenceLoaded({ trigger = "OnGameStart" })
end

-- PZ Build 42 signature: OnCreatePlayer(playerIndex, player)
local function onCreatePlayer(playerIndex, player)
    local resolved = player
    if resolved == nil and (type(playerIndex) == "table" or type(playerIndex) == "userdata") then
        resolved = playerIndex
    end
    -- In Singleplayer, GameLoadingState.exit() triggers OnCreatePlayer BEFORE
    -- IngameState.enter() runs IsoPlayer:updateUsername(), loads initial chunks,
    -- and triggers OnGameStart. Wait for OnGameStart in SP so player usernames,
    -- chunks, and world state are finalized before server bootstrap runs.
    if RuntimeRole.IsSinglePlayer() and not WorldReadiness.IsPersistenceLoaded() then
        return
    end
    if not WorldReadiness.IsPersistenceLoaded() then
        WorldReadiness.MarkPersistenceLoaded({ trigger = "OnCreatePlayer" })
    end
    WorldReadiness.NotifyPlayerJoined(resolved, { trigger = "OnCreatePlayer" })
end

local function onClientCommand(_, _, player)
    if WorldReadiness.IsWorldAnchored() then return end
    if player ~= nil then
        WorldReadiness.NotifyPlayerJoined(player, { trigger = "OnClientCommand" })
    end
end

local function onResetLua()
    WorldReadiness.Reset()
end

local function addEventHook(eventName, fn)
    local ev = Events and Events[eventName] or nil
    if ev and type(ev.Add) == "function" then
        ev.Add(fn)
        return true
    end
    return false
end

function WorldReadiness.InstallHooks()
    if WorldReadiness._hooksInstalled then
        return true
    end
    if type(Events) ~= "table" then
        return false
    end
    WorldReadiness._hooksInstalled = true
    addEventHook("OnServerStarted", onServerStarted)
    addEventHook("OnGameStart", onGameStart)
    addEventHook("OnCreatePlayer", onCreatePlayer)
    addEventHook("OnClientCommand", onClientCommand)
    addEventHook("OnResetLua", onResetLua)
    return true
end

WorldReadiness.InstallHooks()

return WorldReadiness
