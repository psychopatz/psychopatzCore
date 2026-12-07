-- Canonical Kahlua2-safe player enumeration and anchor extraction across
-- Singleplayer, Listen-Host, and Dedicated Multiplayer.

PsychopatzCore = PsychopatzCore or {}

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local Util = require "PsychopatzCore/Collections/PC_Util"

local Players = PsychopatzCore.Players or {}
PsychopatzCore.Players = Players

local function isFinite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

function Players.GetPlayerAnchor(player)
    if player == nil then return nil end
    if not Util.hasMethod(player, "getX") or not Util.hasMethod(player, "getY") then
        return nil
    end
    local x = tonumber(player:getX())
    local y = tonumber(player:getY())
    if not isFinite(x) or not isFinite(y) then
        return nil
    end
    local z = 0
    if Util.hasMethod(player, "getZ") then
        local rawZ = tonumber(player:getZ())
        if isFinite(rawZ) then
            z = rawZ
        end
    end
    return { x = x, y = y, z = z }
end

function Players.GetLocalClientPlayer(index)
    if not RuntimeRole.HasLocalClient() then
        return nil
    end
    if type(getSpecificPlayer) ~= "function" then
        return nil
    end
    return getSpecificPlayer(tonumber(index) or 0)
end

local _seenScratch = {}
local _inForEach = false

function Players.ForEachAuthorityPlayer(fn)
    if type(fn) ~= "function" then
        return 0
    end
    local seen
    local usingScratch = false
    if not _inForEach then
        _inForEach = true
        usingScratch = true
        Util.clearTable(_seenScratch)
        seen = _seenScratch
    else
        seen = {}
    end

    local visited = 0

    if RuntimeRole.HasRemoteClients() and type(getOnlinePlayers) == "function" then
        local online = getOnlinePlayers()
        if online ~= nil then
            if Util.hasMethod(online, "size") and Util.hasMethod(online, "get") then
                local size = tonumber(online:size()) or 0
                for idx = 0, size - 1 do
                    local player = online:get(idx)
                    if player ~= nil and not seen[player] then
                        seen[player] = true
                        visited = visited + 1
                        fn(player)
                    end
                end
            elseif type(online) == "table" then
                for idx = 1, #online do
                    local player = online[idx]
                    if player ~= nil and not seen[player] then
                        seen[player] = true
                        visited = visited + 1
                        fn(player)
                    end
                end
            end
        end
    end

    if RuntimeRole.HasLocalClient() and type(getSpecificPlayer) == "function" then
        local num = 1
        if type(getNumActivePlayers) == "function" then
            local active = tonumber(getNumActivePlayers())
            if active and active >= 1 then
                num = math.floor(active)
            end
        end
        for idx = 0, num - 1 do
            local player = getSpecificPlayer(idx)
            if player ~= nil and not seen[player] then
                seen[player] = true
                visited = visited + 1
                fn(player)
            end
        end
    end

    if usingScratch then
        Util.clearTable(_seenScratch)
        _inForEach = false
    end
    return visited
end

function Players.GetFirstAuthorityPlayer()
    local firstPlayer = nil
    local anchoredPlayer = nil
    local anchorPoint = nil
    Players.ForEachAuthorityPlayer(function(player)
        if firstPlayer == nil then
            firstPlayer = player
        end
        if anchoredPlayer == nil then
            local point = Players.GetPlayerAnchor(player)
            if point ~= nil then
                anchoredPlayer = player
                anchorPoint = point
            end
        end
    end)
    if anchoredPlayer ~= nil then
        return anchoredPlayer, anchorPoint
    end
    return firstPlayer, nil
end

function Players.List()
    local out = {}
    Players.ForEachAuthorityPlayer(function(player)
        out[#out + 1] = player
    end)
    return out
end

function Players.GetOnlineCount()
    local count = 0
    Players.ForEachAuthorityPlayer(function()
        count = count + 1
    end)
    return count
end

return Players
