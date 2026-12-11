if PsychopatzCore and PsychopatzCore.RuntimeRole and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

-- Single-authority SurvivorWorld bootstrap driven deterministically by
-- PsychopatzCore.WorldReadiness (OnWorldAnchored). Eliminates the SP vs.
-- Dedicated MP 0-player OnServerStarted / broken OnCreatePlayer(player) race.
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/00_PsychopatzCore_Init"

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local Players = require "PsychopatzCore/Runtime/PC_Players"
local WorldReadiness = require "PsychopatzCore/Runtime/PC_WorldReadiness"
local EngineSignals = require "PsychopatzCore/Events/PC_EngineSignals"
local SurvivorWorld = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
local Bootstrap = SurvivorWorld.Bootstrap

PsychopatzCore.SurvivorWorldBootstrapServer =
    PsychopatzCore.SurvivorWorldBootstrapServer or {}

local Server = PsychopatzCore.SurvivorWorldBootstrapServer

function Server.EnsureRuntime(spec)
    if not RuntimeRole.HasServerAuthority() then
        return nil, "server_authority_required"
    end
    if Server.Completed == true then
        return SurvivorWorld.GetRuntimeRegistry(),
            Server.LastStatus and Server.LastStatus.reason or "existing"
    end

    spec = type(spec) == "table" and spec or {}
    local anchor = type(spec.anchor) == "table" and spec.anchor or nil
    if not anchor and spec.player then
        anchor = Players.GetPlayerAnchor(spec.player)
    end
    if not anchor then
        anchor = WorldReadiness.GetAnchor()
    end
    if not anchor then
        local _, playerPoint = Players.GetFirstAuthorityPlayer()
        anchor = playerPoint
    end
    if not anchor then
        Server.LastStatus = {
            active = false,
            reason = "survivor_world_bootstrap_anchor_unavailable",
        }
        return nil, Server.LastStatus.reason
    end

    local request = {}
    for key, value in pairs(spec) do request[key] = value end
    request.anchor = anchor
    request.createdAt = tonumber(request.createdAt) or EngineSignals.GetWorldAgeHours()

    local registry, reason, result = Bootstrap.EnsureRuntime(request)
    if not registry then
        Server.LastStatus = {
            active = false,
            reason = reason,
        }
        return nil, reason
    end

    Server.Completed = true
    Server.LastStatus = {
        active = true,
        reason = reason,
        result = result,
        counts = registry:Counts(),
    }
    if PsychopatzCore.LogInfo then
        PsychopatzCore.LogInfo(
            "SurvivorWorld bootstrap status=" .. tostring(reason)
                .. " communities=" .. tostring(Server.LastStatus.counts.communities)
                .. " groups=" .. tostring(Server.LastStatus.counts.groups)
        )
    end
    return registry, reason, result
end

function Server.ResetForTests()
    Server.Completed = false
    Server.LastStatus = nil
    return true
end

local function onWorldAnchored(context)
    if not RuntimeRole.HasServerAuthority() then return end
    if Server.Completed == true then return end
    local anchor = type(context) == "table" and context.anchor or nil
    local player = type(context) == "table" and context.player or nil
    Server.EnsureRuntime({
        anchor = anchor,
        player = player,
    })
end

WorldReadiness.InstallHooks()
WorldReadiness.OnWorldAnchored("core.survivor_world_bootstrap", onWorldAnchored, 20)

local function resetBootstrapState()
    Server.Completed = false
    Server.LastStatus = nil
end

if Events and not Server._resetHookRegistered then
    Server._resetHookRegistered = true
    if Events.OnResetLua and type(Events.OnResetLua.Add) == "function" then
        Events.OnResetLua.Add(resetBootstrapState)
    end
    if Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
        Events.OnMainMenuEnter.Add(resetBootstrapState)
    end
end

return Server
