-- Sole GlobalModData owner across PsychopatzCore, DynamicTrading, and
-- ProjectHoomans. Stores only { schemaVersion, worldUuid, createdAtMs } (<200B)
-- to bind each PZ save folder to worlds/<worldUuid>/ without name collisions.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Storage = PsychopatzCore.Storage or {}

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"

local WorldAnchor = {
    MODDATA_KEY = "PsychopatzCore.WorldAnchor",
    SCHEMA_VERSION = 1,
    COMMAND_MODULE = "PsychopatzCore",
    COMMAND_SYNC = "WorldAnchorSync",
    COMMAND_REQUEST = "WorldAnchorRequest",
    _activeUuid = nil,
    _clientUuid = nil,
    _serial = 0,
}

local function nowMs()
    if type(getTimeInMillis) == "function" then
        local ok, v = pcall(getTimeInMillis)
        if ok and tonumber(v) then return math.floor(tonumber(v)) end
    end
    return 0
end

local function randomU32()
    if type(ZombRand) == "function" then
        local hi = ZombRand(65536)
        local lo = ZombRand(65536)
        return hi * 65536 + lo
    end
    local hi = math.random(0, 65535)
    local lo = math.random(0, 65535)
    return hi * 65536 + lo
end

local function getSaveNameHint()
    if type(getWorld) == "function" then
        local ok, world = pcall(getWorld)
        if ok and world and type(world.getWorld) == "function" then
            local wok, name = pcall(world.getWorld, world)
            if wok and type(name) == "string" and name ~= "" then
                return name
            end
        end
    end
    return "unknown"
end

function WorldAnchor.generateUuid(seedHint)
    WorldAnchor._serial = WorldAnchor._serial + 1
    local t = nowMs()
    local r1 = randomU32()
    local r2 = randomU32()
    local h1 = P.fnv1a32(tostring(seedHint or getSaveNameHint()) .. ":" .. tostring(t) .. ":" .. tostring(WorldAnchor._serial))
    local h2 = P.fnv1a32(tostring(r1) .. ":" .. tostring(r2) .. ":" .. tostring(h1))
    return string.format("w-%08x-%08x-%08x", h1, r1, h2)
end

function WorldAnchor.isValidUuid(uuid)
    if type(uuid) ~= "string" then return false end
    return string.match(uuid, "^w%-[0-9a-f]+%-[0-9a-f]+%-[0-9a-f]+$") ~= nil
end

function WorldAnchor.resetState()
    WorldAnchor._activeUuid = nil
    WorldAnchor._clientUuid = nil
end

function WorldAnchor.getSaveName()
    return getSaveNameHint()
end

-- Server / SP authority resolves or mints the anchor inside GlobalModData.
function WorldAnchor.resolveOrCreate(options)
    options = options or {}
    if not RuntimeRole.AllowsServerCode() then
        return nil, "client_anchor_forbidden"
    end
    local anchorTable
    if type(options.anchorTable) == "table" then
        anchorTable = options.anchorTable
    elseif ModData and type(ModData.getOrCreate) == "function" then
        anchorTable = ModData.getOrCreate(WorldAnchor.MODDATA_KEY)
    else
        anchorTable = {}
    end

    local version = tonumber(anchorTable.schemaVersion)
    local existingUuid = anchorTable.worldUuid
    if version == WorldAnchor.SCHEMA_VERSION and WorldAnchor.isValidUuid(existingUuid) then
        WorldAnchor._activeUuid = existingUuid
        return existingUuid, false
    end

    if version ~= nil and version ~= WorldAnchor.SCHEMA_VERSION then
        print("[PsychopatzCore.WorldAnchor] WARN schema_mismatch=" .. tostring(version) .. "; issuing fresh worldUuid")
    end

    local freshUuid = WorldAnchor.generateUuid(options.seedHint)
    anchorTable.schemaVersion = WorldAnchor.SCHEMA_VERSION
    anchorTable.worldUuid = freshUuid
    anchorTable.createdAtMs = nowMs()
    WorldAnchor._activeUuid = freshUuid
    return freshUuid, true
end

function WorldAnchor.getActiveUuid()
    if RuntimeRole.IsPureClient() then
        return WorldAnchor._clientUuid
    end
    return WorldAnchor._activeUuid
end

function WorldAnchor.setClientWorldUuid(uuid)
    if not WorldAnchor.isValidUuid(uuid) then
        return false, "invalid_world_uuid"
    end
    WorldAnchor._clientUuid = uuid
    return true
end

function WorldAnchor.sendToPlayer(player)
    if not RuntimeRole.HasServerAuthority() or not WorldAnchor._activeUuid or not player then
        return false
    end
    local payload = {
        schemaVersion = WorldAnchor.SCHEMA_VERSION,
        worldUuid = WorldAnchor._activeUuid,
    }
    local transport = (PsychopatzCore and PsychopatzCore.Transport)
        or require "PsychopatzCore/Runtime/PC_Transport"
    return transport.SendToClient(player, WorldAnchor.COMMAND_MODULE, WorldAnchor.COMMAND_SYNC, payload, {
        immediate = not transport.HasTickLoop(),
    }) == true
end

PsychopatzCore.Storage.WorldAnchor = WorldAnchor
return WorldAnchor
