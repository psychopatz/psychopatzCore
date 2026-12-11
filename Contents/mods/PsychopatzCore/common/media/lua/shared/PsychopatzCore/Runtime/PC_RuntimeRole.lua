-- Unified topology capability contract across Singleplayer, Listen-Host,
-- Dedicated Server, and Remote Multiplayer Client.
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.RuntimeRole = PsychopatzCore.RuntimeRole or {}

local RuntimeRole = PsychopatzCore.RuntimeRole

function RuntimeRole.IsClient()
    return isClient and isClient() == true or false
end

function RuntimeRole.IsServer()
    return isServer and isServer() == true or false
end

function RuntimeRole.IsCoopHost()
    return isCoopHost and isCoopHost() == true or false
end

function RuntimeRole.IsPureClient()
    return RuntimeRole.IsClient() and not RuntimeRole.IsServer()
end

function RuntimeRole.IsSinglePlayer()
    return not RuntimeRole.IsClient() and not RuntimeRole.IsServer()
end

function RuntimeRole.AllowsServerCode()
    return not RuntimeRole.IsPureClient()
end

function RuntimeRole.AllowsClientCode()
    return not (RuntimeRole.IsServer() and not RuntimeRole.IsClient())
end

function RuntimeRole.HasServerAuthority()
    return RuntimeRole.AllowsServerCode()
end

function RuntimeRole.HasLocalClient()
    return RuntimeRole.AllowsClientCode()
end

function RuntimeRole.HasRemoteClients()
    return RuntimeRole.IsServer()
end

function RuntimeRole.GetMode()
    local client = RuntimeRole.IsClient()
    local server = RuntimeRole.IsServer()
    if client and server then
        return "LISTEN_HOST"
    end
    if server then
        return "DEDICATED_SERVER"
    end
    if client then
        if RuntimeRole.IsCoopHost() then
            return "COOP_HOST_CLIENT"
        end
        return "REMOTE_CLIENT"
    end
    return "SINGLEPLAYER"
end

function RuntimeRole.IsLocalPlayer(player)
    if player == nil or not RuntimeRole.HasLocalClient() then
        return false
    end
    if (type(player) == "table" or type(player) == "userdata")
        and type(player.isLocalPlayer) == "function"
    then
        return player:isLocalPlayer() == true
    end
    if type(getSpecificPlayer) == "function" then
        local num = 1
        if type(getNumActivePlayers) == "function" then
            local active = tonumber(getNumActivePlayers())
            if active and active >= 1 then
                num = math.floor(active)
            end
        end
        local foundAny = false
        for i = 0, num - 1 do
            local localP = getSpecificPlayer(i)
            if localP ~= nil then
                foundAny = true
                if localP == player then
                    return true
                end
            end
        end
        if foundAny then
            return false
        end
    end
    return RuntimeRole.IsSinglePlayer()
end

return RuntimeRole
