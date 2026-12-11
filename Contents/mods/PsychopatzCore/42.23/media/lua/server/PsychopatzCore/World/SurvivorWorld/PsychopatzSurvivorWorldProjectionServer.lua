if PsychopatzCore and PsychopatzCore.RuntimeRole and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

require "PsychopatzCore/00_PsychopatzCore_Init"

local SurvivorWorld = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
local Sync = require
    "PsychopatzCore/Actors/PsychopatzActorProjectionServer"

PsychopatzCore.SurvivorWorldProjectionServer =
    PsychopatzCore.SurvivorWorldProjectionServer or {}

local Server = PsychopatzCore.SurvivorWorldProjectionServer
Server.SOURCE_ID = "SurvivorWorld"

local function worldHour()
    local time = getGameTime and getGameTime() or nil
    return time and type(time.getWorldAgeHours) == "function"
        and math.max(
            0,
            tonumber(time:getWorldAgeHours()) or 0
        )
        or 0
end

function Server.BuildEntries(player)
    local registry =
        SurvivorWorld.GetRuntimeRegistry()
    if not registry then return {} end
    local actorRegistry = Actors.DefaultRegistry
    if not actorRegistry then return {} end
    return SurvivorWorld.Presentation.BuildActorEntries(
        registry,
        actorRegistry,
        worldHour(),
        {
            sourceID = Server.SOURCE_ID,
            includeUnscoped = true,
            player = player,
        }
    )
end

function Server.PrepareBroadcast()
    local registry = SurvivorWorld.GetRuntimeRegistry()
    local actorRegistry = Actors.DefaultRegistry
    if not registry or not actorRegistry then
        return {
            playerScoped = false,
            entries = {},
            filterForPlayer = function() return {} end,
        }
    end
    local prepared = SurvivorWorld.Presentation.BuildBaseActorEntries(
        registry,
        actorRegistry,
        worldHour(),
        {
            sourceID = Server.SOURCE_ID,
            includeUnscoped = true,
        }
    )
    return {
        playerScoped = prepared.playerScoped == true,
        entries = prepared.entries or {},
        filterForPlayer = function(player)
            return SurvivorWorld.Presentation.FilterBaseActorEntries(
                prepared,
                player
            )
        end,
    }
end

function Server.Publish(options)
    if not SurvivorWorld.GetRuntimeRegistry() then
        return 0
    end
    return Sync.Broadcast(Server.SOURCE_ID, options)
end

function Server.Send(player, options)
    if not SurvivorWorld.GetRuntimeRegistry() then
        return false, "survivor_world_inactive"
    end
    return Sync.Send(
        player,
        Server.SOURCE_ID,
        false,
        options
    )
end

Sync.RegisterProvider(Server.SOURCE_ID, {
    BuildEntries = Server.BuildEntries,
    PrepareBroadcast = Server.PrepareBroadcast,
})

return Server
