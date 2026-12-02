-- Public facade for PsychopatzCore's unified ModStorage persistence engine.
-- Wires verified PZ 42.23 lifecycle events (OnInitGlobalModData, OnSave,
-- OnPostSave, OnServerStartSaving, OnServerFinishSaving, OnMainMenuEnter,
-- OnCreatePlayer, OnServerCommand).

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

local function onInitGlobalModData()
    if not RuntimeRole.AllowsServerCode() then return end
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

local function onMainMenuEnter()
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
        if Events.OnServerStartSaving and Events.OnServerStartSaving.Add then
            Events.OnServerStartSaving.Add(onSavePump)
        end
        if Events.OnServerFinishSaving and Events.OnServerFinishSaving.Add then
            Events.OnServerFinishSaving.Add(onPostSaveFlush)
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
