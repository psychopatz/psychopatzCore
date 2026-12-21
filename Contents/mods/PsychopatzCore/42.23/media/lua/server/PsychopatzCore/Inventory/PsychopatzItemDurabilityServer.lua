-- Server-authoritative handler for PsychopatzCore.ItemDurability mutations in MP.
-- Validates bounds, target resolution (inventory, shelf/container, ground item,
-- placed IsoObject), and proximity before calling ItemDurability.ApplyDirect.
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/00_PsychopatzCore_Init"

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
if not RuntimeRole.HasServerAuthority() then return end

local Durability = require "PsychopatzCore/Inventory/PsychopatzItemDurability"

PsychopatzCore.ItemDurabilityServer = PsychopatzCore.ItemDurabilityServer or {}
local Server = PsychopatzCore.ItemDurabilityServer

local MAX_MUTATE_DIST_SQ = 100 -- 10 tiles for world/container/ground targets
local MAX_DELTA_MAG = 50

local function safeCall(target, method, ...)
    if not target or type(target[method]) ~= "function" then return nil end
    local ok, value = pcall(target[method], target, ...)
    if ok then return value end
    return nil
end

local function inProximity(player, x, y, z)
    if not player then return false end
    local px = tonumber(safeCall(player, "getX"))
    local py = tonumber(safeCall(player, "getY"))
    local pz = tonumber(safeCall(player, "getZ"))
    if not px or not py or not pz then return false end
    if math.abs(pz - z) > 1 then return false end
    local dx = px - x
    local dy = py - y
    return (dx * dx + dy * dy) <= MAX_MUTATE_DIST_SQ
end

local function squareAt(x, y, z)
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then return nil end
    return safeCall(cell, "getGridSquare", math.floor(x), math.floor(y), math.floor(z))
end

local function resolveInventoryItem(player, itemID)
    local inv = player and safeCall(player, "getInventory") or nil
    if not inv then return nil end
    local found = safeCall(inv, "getItemById", itemID)
    if found then return found end
    if type(inv.getItems) == "function" then
        local items = safeCall(inv, "getItems")
        local size = tonumber(safeCall(items, "size")) or 0
        for i = 0, size - 1 do
            local it = safeCall(items, "get", i)
            local bag = it and safeCall(it, "getInventory") or nil
            if bag then
                local nested = safeCall(bag, "getItemById", itemID)
                if nested then return nested end
            end
        end
    end
    return nil
end

local function resolveTarget(player, args)
    local kind = tostring(args.kind or "")
    local itemID = tonumber(args.itemID)
    if kind == "inventory_item" then
        if not itemID then return nil, "item_id_required" end
        local item = resolveInventoryItem(player, itemID)
        return item, item and nil or "item_not_found"
    end

    local x, y, z = tonumber(args.x), tonumber(args.y), tonumber(args.z)
    if not x or not y or not z then return nil, "coords_required" end
    if not inProximity(player, x, y, z) then return nil, "out_of_range" end
    local sq = squareAt(x, y, z)
    if not sq then return nil, "square_unavailable" end

    if kind == "world_object" then
        local objs = safeCall(sq, "getObjects")
        local idx = tonumber(args.objectIndex)
        if objs and idx and idx >= 0 then
            local obj = safeCall(objs, "get", idx)
            if obj then return obj end
        end
        return nil, "world_object_not_found"
    end

    if kind == "world_item" then
        if not itemID then return nil, "item_id_required" end
        local wObjs = safeCall(sq, "getWorldObjects")
        local count = tonumber(safeCall(wObjs, "size")) or 0
        for i = 0, count - 1 do
            local wo = safeCall(wObjs, "get", i)
            local it = wo and safeCall(wo, "getItem") or nil
            if it and tonumber(safeCall(it, "getID")) == itemID then
                return it
            end
        end
        return nil, "world_item_not_found"
    end

    if kind == "container_item" then
        if not itemID then return nil, "item_id_required" end
        local objs = safeCall(sq, "getObjects")
        local idx = tonumber(args.objectIndex)
        if objs and idx and idx >= 0 then
            local obj = safeCall(objs, "get", idx)
            local container = obj and safeCall(obj, "getContainer") or nil
            local it = container and safeCall(container, "getItemById", itemID) or nil
            if it then return it end
            local count = tonumber(safeCall(obj, "getContainerCount")) or 0
            for c = 0, count - 1 do
                local sub = safeCall(obj, "getContainerByIndex", c)
                local subIt = sub and safeCall(sub, "getItemById", itemID) or nil
                if subIt then return subIt end
            end
        end
        return nil, "container_item_not_found"
    end

    return nil, "unknown_target_kind"
end

function Server.HandleMutate(player, args)
    if type(args) ~= "table" then return false, "invalid_args" end
    local delta = math.floor(tonumber(args.delta) or 0)
    if delta == 0 then return true, "unchanged" end
    if math.abs(delta) > MAX_DELTA_MAG then return false, "delta_out_of_bounds" end
    local target, reason = resolveTarget(player, args)
    if not target then return false, reason end
    return Durability.ApplyDirect(target, delta, {
        player = player,
        minCondition = math.max(0, math.floor(tonumber(args.minCondition) or 0)),
        allowBreak = args.allowBreak ~= false,
        silent = args.silent ~= false,
        defaultMax = tonumber(args.defaultMax) or Durability.DEFAULT_OBJECT_MAX,
        reason = tostring(args.reason or "client_request"),
    })
end

local function onClientCommand(moduleName, command, player, args)
    local expected = PsychopatzCore.COMMAND_MODULE or "PsychopatzCore"
    if moduleName ~= expected or command ~= Durability.COMMAND_MUTATE then return end
    Server.HandleMutate(player, args)
end

if Events and Events.OnClientCommand and Events.OnClientCommand.Add
    and not Server._clientCommandHook
then
    Server._clientCommandHook = true
    Events.OnClientCommand.Add(onClientCommand)
end

return Server
