-- Public facade for PsychopatzCore's unified ModStorage persistence engine.
-- Wires verified PZ 42.23 lifecycle events:
--   SP/Host: OnInitGlobalModData, OnSave, OnPostSave, OnMainMenuEnter
--   Dedicated Server: OnInitGlobalModData, EveryOneMinute, EveryTenMinutes
--   MP Client: OnCreatePlayer, OnServerCommand, OnMainMenuEnter

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Storage = PsychopatzCore.Storage or {}

local Storage = PsychopatzCore.Storage

Storage.Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
Storage.MemoryBackend = require "PsychopatzCore/Storage/PsychopatzStorageMemoryBackend"
Storage.Hash = require "PsychopatzCore/Storage/PsychopatzBinaryHash"
Storage.Primitives = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"
Storage.BinaryCodec = require "PsychopatzCore/Storage/PsychopatzBinaryCodec"
Storage.WorldCatalog = require "PsychopatzCore/Storage/PsychopatzWorldCatalog"
Storage.InventoryBinaryCodec = require "PsychopatzCore/Storage/PsychopatzInventoryBinaryCodec"
Storage.SchemaCodec = require "PsychopatzCore/Storage/PsychopatzSchemaCodec"
Storage.WorldAnchor = require "PsychopatzCore/Storage/PsychopatzWorldAnchor"
Storage.StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"

Storage._hooksInstalled = Storage._hooksInstalled or false
Storage.DEDICATED_CHECKPOINT_INTERVAL_MS = 60000
Storage._lastServerCheckpointMs = 0

local function nowMs()
    if type(Storage.StoreManager._clock) == "function" then
        return Storage.StoreManager._clock()
    end
    if type(getTimeInMillis) == "function" then
        local ok, v = pcall(getTimeInMillis)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return 0
end

local function isDedicatedServer()
    return type(isServer) == "function" and isServer() == true and RuntimeRole.AllowsServerCode()
end

local function onInitGlobalModData()
    if not RuntimeRole.AllowsServerCode() then return end
    -- Pre-warm ModStorage handle from PsychopatzCore's own call-stack frame (PZ 42.23-RC4).
    Storage.Backend.warmHandle()
    local uuid = Storage.WorldAnchor.resolveOrCreate()
    if uuid then
        Storage.StoreManager.mountWorld(uuid, {
            saveName = Storage.WorldAnchor.getSaveName(),
        })
    end
end

local function onSavePump()
    if Storage.StoreManager.getMountedWorldUuid() then
        Storage.StoreManager.pump(0)
    end
end

local function onPostSaveFlush()
    if Storage.StoreManager.getMountedWorldUuid() then
        Storage.StoreManager.flushAll()
    end
end

local function onDedicatedTenMinutes()
    if not isDedicatedServer() then return end
    Storage._lastServerCheckpointMs = nowMs()
    Storage.StoreManager.checkpoint("server_every_ten_minutes")
end

local function onDedicatedOneMinute()
    if not isDedicatedServer() then return end
    if Storage.StoreManager.getMountedWorldUuid() and Storage.StoreManager.getDirtyCount() > 0 then
        Storage.StoreManager.pump()
    end
    local now = nowMs()
    if now > 0 and (now - Storage._lastServerCheckpointMs) >= Storage.DEDICATED_CHECKPOINT_INTERVAL_MS then
        Storage._lastServerCheckpointMs = now
        Storage.StoreManager.checkpoint("server_every_one_minute")
    end
end

local function onMainMenuEnter()
    Storage._lastServerCheckpointMs = 0
    Storage.StoreManager.unmountWorld()
end

local function onCreatePlayer()
    if RuntimeRole.IsPureClient()
        and not Storage.WorldAnchor.getActiveUuid()
        and type(sendClientCommand) == "function"
    then
        sendClientCommand(Storage.WorldAnchor.COMMAND_MODULE, Storage.WorldAnchor.COMMAND_REQUEST, {})
    end
end

local function onServerCommand(module, command, args)
    if module ~= Storage.WorldAnchor.COMMAND_MODULE
        or command ~= Storage.WorldAnchor.COMMAND_SYNC
        or type(args) ~= "table"
    then
        return
    end
    if RuntimeRole.IsPureClient() and Storage.WorldAnchor.setClientWorldUuid(args.worldUuid) then
        Storage.StoreManager.mountWorld(args.worldUuid, { saveName = "mp-client" })
    end
end

function Storage.installLifecycleHooks()
    if Storage._hooksInstalled then return end
    Storage._hooksInstalled = true
    if Events then
        if Events.OnInitGlobalModData and Events.OnInitGlobalModData.Add then
            Events.OnInitGlobalModData.Add(onInitGlobalModData)
        end
        if Events.OnSave and Events.OnSave.Add then
            Events.OnSave.Add(onSavePump)
        end
        if Events.OnPostSave and Events.OnPostSave.Add then
            Events.OnPostSave.Add(onPostSaveFlush)
        end
        if Events.EveryOneMinute and Events.EveryOneMinute.Add then
            Events.EveryOneMinute.Add(onDedicatedOneMinute)
        end
        if Events.EveryTenMinutes and Events.EveryTenMinutes.Add then
            Events.EveryTenMinutes.Add(onDedicatedTenMinutes)
        end
        if Events.OnMainMenuEnter and Events.OnMainMenuEnter.Add then
            Events.OnMainMenuEnter.Add(onMainMenuEnter)
        end
        if Events.OnCreatePlayer and Events.OnCreatePlayer.Add then
            Events.OnCreatePlayer.Add(onCreatePlayer)
        end
        if Events.OnServerCommand and Events.OnServerCommand.Add then
            Events.OnServerCommand.Add(onServerCommand)
        end
    end
end

Storage.installLifecycleHooks()
return Storage
