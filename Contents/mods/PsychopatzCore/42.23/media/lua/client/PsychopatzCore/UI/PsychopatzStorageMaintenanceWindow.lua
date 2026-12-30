-- Manual orphan-world storage inspector & prune tool for PsychopatzDebugHub.
-- Never auto-deletes saves; requires explicit admin action on inactive worlds.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
PsychopatzCore = PsychopatzCore or {}

local Core = PsychopatzCore
local Translation = Core.Translation
local Storage = require "PsychopatzCore/Storage/PsychopatzStorage"

local Maintenance = Core.StorageMaintenanceWindow or {}
Core.StorageMaintenanceWindow = Maintenance

local function tr(key, fallback)
    return Translation and Translation.GetKey
        and Translation.GetKey(key, fallback)
        or fallback or key
end

function Maintenance.GetLocalSnapshot()
    return {
        activeWorldUuid = Storage.StoreManager.getMountedWorldUuid(),
        index = Storage.StoreManager.listWorlds(),
        diagnostics = Storage.StoreManager.getDiagnostics(),
    }
end

function Maintenance.FormatRows(snapshot)
    local rows = {}
    local worlds = snapshot and snapshot.index and snapshot.index.worlds or {}
    local active = snapshot and snapshot.activeWorldUuid or nil
    local uuids = {}
    for uuid, _ in pairs(worlds) do uuids[#uuids + 1] = tostring(uuid) end
    PC_Util.sort(uuids)
    for i = 1, #uuids do
        local uuid = uuids[i]
        local entry = worlds[uuid]
        local isActive = (uuid == active)
        rows[#rows + 1] = {
            worldUuid = uuid,
            saveName = tostring(entry and entry.saveName or "unknown"),
            shardCount = tonumber(entry and entry.shardCount) or 0,
            lastSavedMs = tonumber(entry and entry.lastSavedMs) or 0,
            active = isActive,
            label = string.format("%s [%s] (%d shards) - %s",
                tostring(entry and entry.saveName or "unknown"),
                isActive and "ACTIVE" or "ORPHAN",
                tonumber(entry and entry.shardCount) or 0,
                uuid),
        }
    end
    return rows
end

function Maintenance.RequestList()
    local player = getPlayer and getPlayer() or nil
    local transport = (PsychopatzCore and PsychopatzCore.Transport)
        or require "PsychopatzCore/Runtime/PC_Transport"
    if RuntimeRole.IsClient() and player and transport and transport.CanSendToAuthority(Core.COMMAND_MODULE, "StorageListWorlds") then
        transport.SendToAuthority(Core.COMMAND_MODULE, "StorageListWorlds", {}, player)
        return nil
    end
    local snap = Maintenance.GetLocalSnapshot()
    Maintenance.ApplySnapshot(snap)
    return snap
end

function Maintenance.RequestPrune(worldUuid)
    worldUuid = tostring(worldUuid or "")
    if worldUuid == "" then return false, "invalid_world_uuid" end
    local player = getPlayer and getPlayer() or nil
    local transport = (PsychopatzCore and PsychopatzCore.Transport)
        or require "PsychopatzCore/Runtime/PC_Transport"
    if RuntimeRole.IsClient() and player and transport and transport.CanSendToAuthority(Core.COMMAND_MODULE, "StoragePruneWorld") then
        transport.SendToAuthority(Core.COMMAND_MODULE, "StoragePruneWorld", {
            worldUuid = worldUuid,
        }, player)
        return true, "dispatched"
    end
    local ok, res = Storage.StoreManager.pruneWorld(worldUuid)
    Maintenance.ApplySnapshot(Maintenance.GetLocalSnapshot(), ok and "pruned" or tostring(res))
    return ok, res
end

function Maintenance.ApplySnapshot(snapshot, statusText)
    Maintenance.lastSnapshot = snapshot
    Maintenance.rows = Maintenance.FormatRows(snapshot)
    Maintenance.lastStatus = statusText or (snapshot and snapshot.reason) or nil
    if Maintenance._window and Maintenance._window.refreshList then
        Maintenance._window:refreshList()
    end
end

local function onServerCommand(module, command, args)
    if module == Core.COMMAND_MODULE and command == "StorageWorldsList" and type(args) == "table" then
        local status = args.accepted == true and ("pruned:" .. tostring(args.deletedCount or 0))
            or args.reason
        Maintenance.ApplySnapshot(args, status)
    end
end

if Events and Events.OnServerCommand and not Maintenance._hookInstalled then
    Events.OnServerCommand.Add(onServerCommand)
    Maintenance._hookInstalled = true
end

function Maintenance.Open()
    Maintenance.RequestList()
    if not ISCollapsableWindow or not ISScrollingListBox or not ISButton then
        return Maintenance.lastSnapshot
    end
    if Maintenance._window then
        Maintenance._window:setVisible(true)
        Maintenance._window:addToUIManager()
        Maintenance._window:refreshList()
        return Maintenance._window
    end
    local win = ISCollapsableWindow:new(120, 120, 620, 380)
    win:initialise()
    win:setTitle(tr("UI_PsychopatzStorage_Title", "Storage & Orphan Worlds"))
    win.listbox = ISScrollingListBox:new(12, 36, 596, 260)
    win.listbox:initialise()
    win.listbox:instantiate()
    win.listbox.itemheight = 24
    win:addChild(win.listbox)

    local btnRefresh = ISButton:new(12, 312, 140, 28,
        tr("UI_PsychopatzStorage_Refresh", "Refresh"), win, function()
            Maintenance.RequestList()
        end)
    btnRefresh:initialise()
    win:addChild(btnRefresh)

    local btnPrune = ISButton:new(164, 312, 220, 28,
        tr("UI_PsychopatzStorage_Prune", "Prune Selected Orphan"), win, function()
            local item = win.listbox.items and win.listbox.items[win.listbox.selected]
            local row = item and item.item or nil
            if row and not row.active then
                Maintenance.RequestPrune(row.worldUuid)
            end
        end)
    btnPrune:initialise()
    win:addChild(btnPrune)

    function win:refreshList()
        self.listbox:clear()
        for i = 1, #(Maintenance.rows or {}) do
            local row = Maintenance.rows[i]
            self.listbox:addItem(row.label, row)
        end
    end

    Maintenance._window = win
    win:addToUIManager()
    win:refreshList()
    return win
end

return Maintenance
