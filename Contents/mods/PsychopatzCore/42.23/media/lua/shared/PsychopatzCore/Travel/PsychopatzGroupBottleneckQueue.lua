-- Reusable windowed bottleneck reservation queue for collective traversal.
-- Keyed by integer-packed (x, y, z) coordinates with bounded lease expiry.

local PCUtil = require "PsychopatzCore/Collections/PC_Util"

local Queue = {}

Queue.BOTTLENECK_LEASE_MS = 2500
Queue.BOTTLENECK_MAX_WINDOW = 8

local COORD_OFFSET = 32768
local COORD_STRIDE = 65536
local Z_STRIDE = 16
local Z_OFFSET = 4

local tokensByTile = {}

function Queue.PackTileKey(x, y, z)
    local ix = math.floor(tonumber(x) or 0) + COORD_OFFSET
    local iy = math.floor(tonumber(y) or 0) + COORD_OFFSET
    local iz = math.max(0, math.min(15, math.floor(tonumber(z) or 0) + Z_OFFSET))
    return ((ix * COORD_STRIDE) + iy) * Z_STRIDE + iz
end

local function pruneExpired(list, nowMs)
    local write = 0
    for i = 1, #list do
        local entry = list[i]
        if entry and nowMs < entry.expiresAt then
            write = write + 1
            list[write] = entry
        end
    end
    PCUtil.clearArray(list, write + 1)
end

function Queue.AcquireBottleneckToken(tileKey, memberId, nowMs, groupSize)
    if tileKey == nil or memberId == nil then
        return true, 1, memberId
    end
    local id = tostring(memberId)
    local now = tonumber(nowMs) or 0
    local maxWindow = math.max(
        1,
        math.min(Queue.BOTTLENECK_MAX_WINDOW, math.floor(tonumber(groupSize) or 1))
    )
    local list = tokensByTile[tileKey]
    if not list then
        list = {}
        tokensByTile[tileKey] = list
    end
    pruneExpired(list, now)

    for i = 1, #list do
        local entry = list[i]
        if entry.id == id then
            entry.expiresAt = now + Queue.BOTTLENECK_LEASE_MS
            local head = list[1]
            return head ~= nil and head.id == id, i, head and head.id or id
        end
    end

    if #list >= maxWindow then
        local head = list[1]
        return false, #list + 1, head and head.id or nil
    end

    list[#list + 1] = {
        id = id,
        expiresAt = now + Queue.BOTTLENECK_LEASE_MS,
    }
    local head = list[1]
    return head ~= nil and head.id == id, #list, head and head.id or id
end

function Queue.ReleaseBottleneckToken(tileKey, memberId)
    if tileKey == nil or memberId == nil then return false end
    local list = tokensByTile[tileKey]
    if not list then return false end
    local id = tostring(memberId)
    local removed = false
    for i = #list, 1, -1 do
        if list[i].id == id then
            table.remove(list, i)
            removed = true
        end
    end
    if #list == 0 then
        tokensByTile[tileKey] = nil
    end
    return removed
end

function Queue.ResetBottleneckTokens()
    tokensByTile = {}
end

return Queue
