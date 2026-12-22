-- Shared MP-safe player iteration, owner resolution, player-bubble gating,
-- and world-item removal sync helper for all PsychopatzCore adopters.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.PlayerProximity = PsychopatzCore.PlayerProximity or {}

local Proximity = PsychopatzCore.PlayerProximity
local ContainerSync = require "PsychopatzCore/Inventory/PsychopatzContainerSync"

Proximity.DEFAULT_BUBBLE_RADIUS = 22
Proximity.DEFAULT_HYSTERESIS_RADIUS = 28

local function safeCall(obj, method, ...)
    if type(obj) ~= "table" and type(obj) ~= "userdata" then return nil end
    local fn = obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, val = pcall(fn, obj, ...)
    if not ok then return nil end
    return val
end

-- Iterates all live/online players cleanly across dedicated MP, listen-server, and SP.
function Proximity.ForEachPlayer(callback)
    if type(callback) ~= "function" then return end
    local visited = false
    if type(isServer) == "function" and isServer() == true and type(getOnlinePlayers) == "function" then
        local players = getOnlinePlayers()
        if players then
            local size = tonumber(safeCall(players, "size")) or (type(players) == "table" and #players or 0)
            for i = 0, size - 1 do
                local player = safeCall(players, "get", i) or (type(players) == "table" and players[i + 1] or nil)
                if player then
                    visited = true
                    if callback(player) == true then return end
                end
            end
            if visited then return end
        end
    end
    if type(getNumActivePlayers) == "function" and type(getSpecificPlayer) == "function" then
        local count = tonumber(getNumActivePlayers()) or 0
        for i = 0, count - 1 do
            local player = getSpecificPlayer(i)
            if player then
                visited = true
                if callback(player) == true then return end
            end
        end
        if visited then return end
    end
    if not (type(isServer) == "function" and isServer() == true) and type(getSpecificPlayer) == "function" then
        local player = getSpecificPlayer(0)
        if player then
            callback(player)
        end
    end
end

-- Finds the nearest active/online player to (x, y). Returns { player, x, y, z, distSq } or nil.
function Proximity.FindNearestPlayer(x, y)
    local tx = tonumber(x)
    local ty = tonumber(y)
    if not tx or not ty then return nil end
    local bestDistSq = math.huge
    local best = nil
    Proximity.ForEachPlayer(function(player)
        local px = tonumber(safeCall(player, "getX"))
        local py = tonumber(safeCall(player, "getY"))
        if px and py then
            local dx = tx - px
            local dy = ty - py
            local dSq = dx * dx + dy * dy
            if dSq < bestDistSq then
                bestDistSq = dSq
                best = {
                    player = player,
                    x = px,
                    y = py,
                    z = tonumber(safeCall(player, "getZ")) or 0,
                    distSq = dSq,
                }
            end
        end
    end)
    return best
end

-- MP-safe owner player resolution for an actor/companion record.
-- Matches ownerOnlineID or ownerUsername across all online players; falls back
-- to getSpecificPlayer(0) only in SP / non-dedicated sessions.
function Proximity.ResolveOwnerPlayer(record, opts)
    if type(record) ~= "table" then return nil end
    local order = type(record.orderSpec) == "table" and record.orderSpec or nil
    local wantOnlineID = tonumber(record.ownerOnlineID or (order and order.ownerOnlineID))
    local wantUsername = tostring(record.ownerUsername or (order and order.ownerUsername) or "")
    local matched = nil
    local fallbackSingle = nil

    if wantOnlineID ~= nil or wantUsername ~= "" then
        Proximity.ForEachPlayer(function(player)
            if not fallbackSingle then fallbackSingle = player end
            if wantOnlineID ~= nil then
                local pid = tonumber(safeCall(player, "getOnlineID"))
                if pid ~= nil and pid == wantOnlineID then
                    matched = player
                    return true
                end
            end
            if wantUsername ~= "" then
                local uname = tostring(safeCall(player, "getUsername") or "")
                if uname ~= "" and uname == wantUsername then
                    matched = player
                    return true
                end
            end
        end)
        if matched then return matched end
    end

    -- In singleplayer / listen-server, fall back to local player 0 for owned records
    local dedicated = (type(isServer) == "function" and isServer() == true)
    if not dedicated then
        if fallbackSingle then return fallbackSingle end
        if type(getSpecificPlayer) == "function" then
            local okP, p = pcall(getSpecificPlayer, 0)
            if okP and p then return p end
        end
    end
    return nil
end

-- O(1) player-bubble gate using cached `record.runtime.nearestPlayerDistSq`.
-- When `opts.computeIfMissing == true` and cached distSq is nil, computes it
-- from online players via FindNearestPlayer.
function Proximity.IsWithinPlayerBubble(record, radiusTiles, opts)
    if type(record) ~= "table" then return false, nil end
    local r = tonumber(radiusTiles) or Proximity.DEFAULT_BUBBLE_RADIUS
    local limitSq = r * r
    local rt = type(record.runtime) == "table" and record.runtime or nil
    local distSq = rt and tonumber(rt.nearestPlayerDistSq) or nil
    if distSq == nil and type(opts) == "table" and opts.computeIfMissing == true then
        local nearest = Proximity.FindNearestPlayer(record.x, record.y)
        distSq = nearest and nearest.distSq or nil
        if rt and distSq ~= nil then
            rt.nearestPlayerDistSq = distSq
        end
    end
    if distSq == nil then
        -- If presence has not populated nearestPlayerDistSq yet (e.g. headless test),
        -- honor opts.allowUnknown == true; otherwise default to outside bubble.
        if type(opts) == "table" and opts.allowUnknown == true then
            return true, nil
        end
        return false, nil
    end
    return distSq <= limitSq, distSq
end

-- MP-safe network sync helper after removing an item from a container or floor square.
function Proximity.SyncWorldItemRemoval(container, item, worldObject)
    if not ContainerSync.IsMultiplayerServer() then
        return false
    end
    if container and item and ContainerSync.SyncRemovedItem(container, item) then
        return true
    end
    if worldObject and type(worldObject.transmitRemoveItemFromSquare) == "function" then
        pcall(worldObject.transmitRemoveItemFromSquare, worldObject)
        return true
    end
    return false
end

return Proximity
