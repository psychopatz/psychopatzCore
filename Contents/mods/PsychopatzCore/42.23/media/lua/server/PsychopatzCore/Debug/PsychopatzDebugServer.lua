if PsychopatzCore and PsychopatzCore.RuntimeRole and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

require "PsychopatzCore/00_PsychopatzCore_Init"
require "PsychopatzCore/Inventory/PsychopatzItemTransfer"
local SurvivorWorldPresence = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPresence"
local Storage = require "PsychopatzCore/Storage/PsychopatzStorage"
local Transport = require "PsychopatzCore/Runtime/PC_Transport"
local WorldEventTriggers = require "PsychopatzCore/Debug/PsychopatzWorldEventDebugTriggers"

if PsychopatzCore._specialCommandHandlerInstalled then
    return PsychopatzCore
end
PsychopatzCore._specialCommandHandlerInstalled = true

local function sendToPlayer(player, command, payload)
    local transport = (PsychopatzCore and PsychopatzCore.Transport) or Transport
    return transport.SendToClient(player, PsychopatzCore.COMMAND_MODULE, command, payload, {
        immediate = not transport.HasTickLoop(),
    }) == true
end

local function addItems(player, itemType, quantity)
    local count = math.max(1, math.floor(tonumber(quantity) or 1))
    if not player or not getScriptManager():getItem(itemType) then
        return false
    end
    return PsychopatzCore.ItemTransfer.GiveToPlayer(
        player,
        itemType,
        count
    ) ~= nil
end

local function heal(player)
    local bodyDamage = player:getBodyDamage()
    if bodyDamage and bodyDamage.RestoreToFullHealth then
        bodyDamage:RestoreToFullHealth()
    end
end

local function resetStats(player)
    if player.setStatsHunger then
        player:setStatsHunger(0.0)
    else
        local stats = player:getStats()
        if stats and stats.setHunger then
            stats:setHunger(0.0)
        end
    end
    if player.setStatsThirst then player:setStatsThirst(0.0) end
    if player.setStatsFatigue then player:setStatsFatigue(0.0) end

    local bodyDamage = player:getBodyDamage()
    if bodyDamage and bodyDamage.setHealthFromFoodTimer then
        bodyDamage:setHealthFromFoodTimer(0.0)
    end
end

local function onPsychopatzCommand(module, command, player, args)
    if module ~= PsychopatzCore.COMMAND_MODULE then
        return
    end

    args = args or {}
    if command == PsychopatzCore.Debug.COMMAND then
        PsychopatzCore.Debug.SetServerOverride(player, args.enabled == true)
        return
    end

    if command == PsychopatzCore.DebugSettings.COMMAND then
        if not PsychopatzCore.Debug.CanUse(player) then return end
        PsychopatzCore.DebugSettings.Set(
            tostring(args.id or ""), args.enabled == true, true)
        return
    end

    if command == PsychopatzCore.DebugSettings.APPLY_COMMAND then
        if not PsychopatzCore.Debug.CanUse(player) then return end
        PsychopatzCore.DebugSettings.ApplyConfigured()
        return
    end

    if command == WorldEventTriggers.COMMAND then
        if not PsychopatzCore.Debug.CanUse(player) then return end
        local ok, reason = WorldEventTriggers.Execute(args.eventID, {
            player = player,
            x = args.x,
            y = args.y,
            z = args.z,
        })
        if PsychopatzCore.LogInfo then
            PsychopatzCore.LogInfo(
                "[WorldEventDebug] id=" .. tostring(args.eventID or "")
                    .. " ok=" .. tostring(ok == true)
                    .. " reason=" .. tostring(reason or "")
                    .. " x=" .. tostring(args.x or "player")
                    .. " y=" .. tostring(args.y or "player")
            )
        end
        sendToPlayer(player, WorldEventTriggers.RESULT_EVENT, {
            eventID = tostring(args.eventID or ""),
            ok = ok == true,
            reason = tostring(reason or ""),
            x = tonumber(args.x),
            y = tonumber(args.y),
            snapshot = WorldEventTriggers.liveCaptureEnabled
                and WorldEventTriggers.BuildDiscoverySnapshot() or nil,
        })
        return
    end

    if command == WorldEventTriggers.SNAPSHOT_COMMAND then
        if not PsychopatzCore.Debug.CanUse(player) then return end
        sendToPlayer(player, WorldEventTriggers.SNAPSHOT_EVENT,
            WorldEventTriggers.BuildDiscoverySnapshot())
        return
    end

    if command == WorldEventTriggers.CAPTURE_COMMAND then
        if not PsychopatzCore.Debug.CanUse(player) then return end
        if args.clear == true then
            WorldEventTriggers.ClearLiveFeed()
        end
        WorldEventTriggers.SetLiveCapture(args.enabled == true)
        if args.enabled == true or args.clear == true then
            sendToPlayer(player, WorldEventTriggers.SNAPSHOT_EVENT,
                WorldEventTriggers.BuildDiscoverySnapshot())
        end
        return
    end

    if command == SurvivorWorldPresence.COMMAND then
        local result, reason = SurvivorWorldPresence.HandleDebugCommand(
            player,
            args
        )
        if (result == nil or result == false)
            and reason and PsychopatzCore.LogWarn
        then
            PsychopatzCore.LogWarn(
                "SurvivorWorld presence debug rejected actor="
                    .. tostring(args.actorID or "")
                    .. " reason=" .. tostring(reason)
            )
        end
        return
    end

    if command == Storage.WorldAnchor.COMMAND_REQUEST then
        Storage.StoreManager.ensureWorldMounted()
        Storage.WorldAnchor.sendToPlayer(player)
        return
    end

    if command == "StorageListWorlds" then
        if not PsychopatzCore.Debug.CanUse(player) then return end
        local payload = {
            activeWorldUuid = Storage.StoreManager.getMountedWorldUuid(),
            index = Storage.StoreManager.listWorlds(),
            diagnostics = Storage.StoreManager.getDiagnostics(),
        }
        sendToPlayer(player, "StorageWorldsList", payload)
        return
    end

    if command == "StoragePruneWorld" then
        if not PsychopatzCore.Debug.CanUse(player) then return end
        local targetUuid = tostring(args.worldUuid or "")
        local ok, resultOrErr = Storage.StoreManager.pruneWorld(targetUuid)
        local payload = {
            accepted = ok == true,
            worldUuid = targetUuid,
            deletedCount = ok and resultOrErr or 0,
            reason = not ok and tostring(resultOrErr) or nil,
            activeWorldUuid = Storage.StoreManager.getMountedWorldUuid(),
            index = Storage.StoreManager.listWorlds(),
            diagnostics = Storage.StoreManager.getDiagnostics(),
        }
        sendToPlayer(player, "StorageWorldsList", payload)
        return
    end

    if command ~= "GrantPowers" then return end
    if not PsychopatzCore.IsOwner(player) then
        return
    end

    if args.doHeal then heal(player) end
    if args.doStats then resetStats(player) end
    if args.doSpawn then
        addItems(player, tostring(args.itemID or "Base.Katana"), args.quantity)
    end
    if args.doMoney then
        addItems(player, "Base.MoneyBundle", args.qtyMoney or 100)
    end
    if args.doWalkie then
        addItems(player, "Base.WalkieTalkie5", args.qtyWalkie or 1)
    end
end

local function allowsServerCode()
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if role and type(role.AllowsServerCode) == "function" then
        return role.AllowsServerCode() == true
    end
    if type(isClient) == "function" and type(isServer) == "function" then
        return not (isClient() == true and isServer() ~= true)
    end
    return true
end

if allowsServerCode() then
    if Events and Events.OnClientCommand and Events.OnClientCommand.Add then
        Events.OnClientCommand.Add(onPsychopatzCommand)
    end
    local transport = (PsychopatzCore and PsychopatzCore.Transport) or Transport
    if transport and type(transport.RegisterServerHandler) == "function" then
        local modID = PsychopatzCore.COMMAND_MODULE
        transport.RegisterServerHandler(modID, WorldEventTriggers.COMMAND, function(player, args)
            onPsychopatzCommand(modID, WorldEventTriggers.COMMAND, player, args)
        end)
        transport.RegisterServerHandler(modID, WorldEventTriggers.SNAPSHOT_COMMAND, function(player, args)
            onPsychopatzCommand(modID, WorldEventTriggers.SNAPSHOT_COMMAND, player, args)
        end)
        transport.RegisterServerHandler(modID, WorldEventTriggers.CAPTURE_COMMAND, function(player, args)
            onPsychopatzCommand(modID, WorldEventTriggers.CAPTURE_COMMAND, player, args)
        end)
    end
end

return PsychopatzCore
