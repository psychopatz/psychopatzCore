require "PsychopatzCore/00_PsychopatzCore_Init"
require "PsychopatzCore/Inventory/PsychopatzItemTransfer"
local SurvivorWorldPresence = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPresence"
local Storage = require "PsychopatzCore/Storage/PsychopatzStorage"

if PsychopatzCore._specialCommandHandlerInstalled then
    return PsychopatzCore
end
PsychopatzCore._specialCommandHandlerInstalled = true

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
        if isServer and isServer() and type(sendServerCommand) == "function" then
            sendServerCommand(player, PsychopatzCore.COMMAND_MODULE, "StorageWorldsList", payload)
        elseif type(triggerEvent) == "function" then
            triggerEvent("OnServerCommand", PsychopatzCore.COMMAND_MODULE, "StorageWorldsList", payload)
        end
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
        if isServer and isServer() and type(sendServerCommand) == "function" then
            sendServerCommand(player, PsychopatzCore.COMMAND_MODULE, "StorageWorldsList", payload)
        elseif type(triggerEvent) == "function" then
            triggerEvent("OnServerCommand", PsychopatzCore.COMMAND_MODULE, "StorageWorldsList", payload)
        end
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

Events.OnClientCommand.Add(onPsychopatzCommand)

return PsychopatzCore
