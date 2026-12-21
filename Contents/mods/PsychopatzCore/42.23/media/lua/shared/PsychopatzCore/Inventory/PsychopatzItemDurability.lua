-- Mod-agnostic, multiplayer-safe, object-safe durability mutation primitive.
-- Supports InventoryItem targets (player inventory, equipped/attached, nested
-- bags, shelf/furniture/vehicle containers, ground IsoWorldInventoryObject)
-- and placed IsoObject / IsoWaveSignal world devices (via modData.pcCondition
-- because PZ Build 42 IsoObject has no item condition field).
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ItemDurability = PsychopatzCore.ItemDurability or {}

local Durability = PsychopatzCore.ItemDurability
Durability.COMMAND_MUTATE = "ItemDurabilityMutate"
Durability.DEFAULT_OBJECT_MAX = 10

local function safeCall(target, method, ...)
    if not target or type(target[method]) ~= "function" then return nil end
    local ok, value = pcall(target[method], target, ...)
    if ok then return value end
    return nil
end

local function clamp(value, lo, hi)
    value = tonumber(value) or lo
    if value < lo then return lo end
    if value > hi then return hi end
    return value
end

local function isWorldItemObject(target)
    return target ~= nil
        and type(target.getItem) == "function"
        and type(target.getDeviceData) ~= "function"
end

local function isInventoryItem(target)
    return target ~= nil
        and type(target.getCondition) == "function"
        and type(target.setCondition) == "function"
end

local function isWorldObject(target)
    return target ~= nil
        and type(target.getModData) == "function"
        and not isInventoryItem(target)
end

local function unwrapTarget(target)
    if isWorldItemObject(target) then
        local inner = safeCall(target, "getItem")
        if isInventoryItem(inner) then
            return inner, "world_item", target
        end
    end
    if isInventoryItem(target) then
        local worldItem = safeCall(target, "getWorldItem")
        if worldItem then
            return target, "world_item", worldItem
        end
        local container = safeCall(target, "getContainer")
        local parent = container and safeCall(container, "getParent") or nil
        if parent and type(parent.getSquare) == "function" then
            if type(parent.getInventory) == "function" and parent:getInventory() == container then
                return target, "inventory_item", parent
            end
            return target, "container_item", parent
        end
        return target, "inventory_item", nil
    end
    if isWorldObject(target) then
        return target, "world_object", target
    end
    return nil, nil, nil
end

function Durability.Get(target, opts)
    opts = type(opts) == "table" and opts or {}
    local resolved, kind = unwrapTarget(target)
    if not resolved then return nil end

    if kind == "world_object" then
        local md = safeCall(resolved, "getModData")
        if type(md) ~= "table" then return nil end
        local maxCond = math.max(1, math.floor(tonumber(md.pcConditionMax)
            or tonumber(opts.defaultMax) or Durability.DEFAULT_OBJECT_MAX))
        local cur = tonumber(md.pcCondition)
        if cur == nil then cur = maxCond end
        cur = math.floor(clamp(cur, 0, maxCond))
        return {
            kind = kind,
            current = cur,
            max = maxCond,
            ratio = cur / maxCond,
            broken = cur <= 0,
        }
    end

    local maxCond = math.max(1, math.floor(tonumber(safeCall(resolved, "getConditionMax")) or 1))
    local cur = math.floor(clamp(tonumber(safeCall(resolved, "getCondition")) or maxCond, 0, maxCond))
    local broken = safeCall(resolved, "isBroken") == true or cur <= 0
    return {
        kind = kind,
        current = cur,
        max = maxCond,
        ratio = cur / maxCond,
        broken = broken,
    }
end

local function buildDescriptor(resolved, kind, owner, player)
    local desc = { kind = kind }
    if kind == "world_object" then
        local sq = safeCall(resolved, "getSquare")
        local idx = safeCall(resolved, "getObjectIndex")
        if not sq then return nil end
        desc.x = tonumber(safeCall(sq, "getX"))
        desc.y = tonumber(safeCall(sq, "getY"))
        desc.z = tonumber(safeCall(sq, "getZ"))
        desc.objectIndex = tonumber(idx)
        return (desc.x and desc.y and desc.z) and desc or nil
    end

    local itemID = safeCall(resolved, "getID")
    if itemID == nil then return nil end
    desc.itemID = tonumber(itemID)
    if kind == "world_item" then
        local sq = owner and safeCall(owner, "getSquare") or safeCall(resolved, "getSquare")
        if not sq then return nil end
        desc.x = tonumber(safeCall(sq, "getX"))
        desc.y = tonumber(safeCall(sq, "getY"))
        desc.z = tonumber(safeCall(sq, "getZ"))
        return (desc.x and desc.y and desc.z) and desc or nil
    end
    if kind == "container_item" and owner then
        local sq = safeCall(owner, "getSquare")
        local idx = safeCall(owner, "getObjectIndex")
        local container = safeCall(resolved, "getContainer")
        if not sq then return nil end
        desc.x = tonumber(safeCall(sq, "getX"))
        desc.y = tonumber(safeCall(sq, "getY"))
        desc.z = tonumber(safeCall(sq, "getZ"))
        desc.objectIndex = tonumber(idx)
        desc.containerType = container and tostring(safeCall(container, "getType") or "") or nil
        return (desc.x and desc.y and desc.z) and desc or nil
    end
    if player and safeCall(player, "getOnlineID") ~= nil then
        desc.playerOnlineID = tonumber(safeCall(player, "getOnlineID"))
    end
    return desc
end

local function syncMutatedItem(item, kind, player)
    local isServerEnv = type(isServer) == "function" and isServer() == true
    local isClientEnv = type(isClient) == "function" and isClient() == true
    if kind == "inventory_item" and player and type(syncItemFields) == "function" then
        pcall(syncItemFields, player, item)
    end
    if (isServerEnv or not isClientEnv) and type(sendItemStats) == "function" then
        pcall(sendItemStats, item)
    elseif type(item.syncItemFields) == "function" then
        pcall(item.syncItemFields, item)
    end
end

function Durability.ApplyDirect(target, delta, opts)
    opts = type(opts) == "table" and opts or {}
    delta = math.floor(tonumber(delta) or 0)
    local resolved, kind = unwrapTarget(target)
    if not resolved then return false, "target_invalid" end

    local state = Durability.Get(resolved, opts)
    if not state then return false, "condition_unavailable" end
    local minCond = math.max(0, math.floor(tonumber(opts.minCondition) or 0))
    local nextCond = math.floor(clamp(state.current + delta, minCond, state.max))
    if nextCond == state.current then
        return true, "unchanged", state
    end

    if kind == "world_object" then
        local md = safeCall(resolved, "getModData")
        if type(md) ~= "table" then return false, "moddata_unavailable" end
        md.pcConditionMax = state.max
        md.pcCondition = nextCond
        if type(resolved.transmitModData) == "function" then
            pcall(resolved.transmitModData, resolved)
        end
        return true, "applied", {
            kind = kind,
            previous = state.current,
            current = nextCond,
            max = state.max,
            ratio = nextCond / state.max,
            broken = nextCond <= 0,
        }
    end

    local useSilent = opts.silent ~= false and type(resolved.setConditionNoSound) == "function"
    if useSilent then
        pcall(resolved.setConditionNoSound, resolved, nextCond)
    else
        pcall(resolved.setCondition, resolved, nextCond, false)
    end
    if nextCond <= 0 and opts.allowBreak ~= false and type(resolved.setBroken) == "function" then
        pcall(resolved.setBroken, resolved, true)
    elseif nextCond > 0 and state.broken and type(resolved.setBroken) == "function" then
        pcall(resolved.setBroken, resolved, false)
    end
    syncMutatedItem(resolved, kind, opts.player)
    return true, "applied", {
        kind = kind,
        previous = state.current,
        current = nextCond,
        max = state.max,
        ratio = nextCond / state.max,
        broken = nextCond <= 0,
    }
end

function Durability.Mutate(target, delta, opts)
    opts = type(opts) == "table" and opts or {}
    delta = math.floor(tonumber(delta) or 0)
    if delta == 0 then return true, "unchanged", Durability.Get(target, opts) end

    local resolved, kind, owner = unwrapTarget(target)
    if not resolved then return false, "target_invalid" end

    local isMPClient = type(isClient) == "function" and isClient() == true
    if isMPClient then
        local player = opts.player or (type(getPlayer) == "function" and getPlayer() or nil)
        local desc = buildDescriptor(resolved, kind, owner, player)
        if not desc then return false, "descriptor_unavailable" end
        desc.delta = delta
        desc.minCondition = math.max(0, math.floor(tonumber(opts.minCondition) or 0))
        desc.allowBreak = opts.allowBreak ~= false
        desc.silent = opts.silent ~= false
        desc.defaultMax = tonumber(opts.defaultMax) or Durability.DEFAULT_OBJECT_MAX
        desc.reason = tostring(opts.reason or "unspecified")
        local modName = PsychopatzCore.COMMAND_MODULE or "PsychopatzCore"
        if type(sendClientCommand) == "function" then
            if player then
                pcall(sendClientCommand, player, modName, Durability.COMMAND_MUTATE, desc)
            else
                pcall(sendClientCommand, modName, Durability.COMMAND_MUTATE, desc)
            end
            return true, "requested", Durability.Get(resolved, opts)
        end
        return false, "transport_unavailable"
    end

    return Durability.ApplyDirect(target, delta, opts)
end

return Durability
