-- Persistent storage shard and issued-identity registry for PsychopatzPlayerIdentity.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"

return function(PlayerIdentity, Internal)
    local nowTimestamp = Internal.nowTimestamp
    local nextIssuanceSequence = Internal.nextIssuanceSequence
    local serverAuthorityAllowed = Internal.serverAuthorityAllowed

    local function compareRetiredByAt(a, b)
        return (a.at or 0) < (b.at or 0)
    end

    PlayerIdentity.STORE_ID = "core.player_identity"
    PlayerIdentity.STORAGE_SCHEMA_VERSION = 1
    PlayerIdentity.MAX_RETIRED = 512

    local function ensureIdentityStoreRegistered()
        if not StoreManager.getStore(PlayerIdentity.STORE_ID) then
            StoreManager.registerStore({
                storeId = PlayerIdentity.STORE_ID,
                namespace = "core",
                scope = "world",
                baseName = "player_identity",
                priority = 15,
                schemaVersion = PlayerIdentity.STORAGE_SCHEMA_VERSION,
                onEncode = function(w)
                    local root = PlayerIdentity.GetStorage()
                    local sec = w:beginSection(1, 0)
                    sec:writeU32(root.sequence)
                    sec:writeValue(root.identities)
                end,
                onDecode = function(r)
                    return {
                        sequence = r:readU32(),
                        identities = r:readValue() or {},
                    }
                end,
            })
        end
    end

    local function pruneRetiredIdentities(root)
        local retired = {}
        for uuid, rec in pairs(root.identities or {}) do
            if type(rec) == "table" and rec.lifecycleStatus == "RETIRED" then
                retired[#retired + 1] = { uuid = uuid, at = tonumber(rec.retiredAt) or tonumber(rec.issuedAt) or 0 }
            end
        end
        if #retired <= PlayerIdentity.MAX_RETIRED then return end
        PC_Util.sort(retired, compareRetiredByAt)
        local removeCount = #retired - PlayerIdentity.MAX_RETIRED
        for i = 1, removeCount do
            root.identities[retired[i].uuid] = nil
        end
    end

    function PlayerIdentity.SaveToStorage()
        if not RuntimeRole.AllowsServerCode() or not Backend.isAvailable() then return false end
        ensureIdentityStoreRegistered()
        local uuid = StoreManager.ensureWorldMounted()
        if not uuid then return false end
        local root = PlayerIdentity.GetStorage()
        pruneRetiredIdentities(root)
        return StoreManager.commitShard(PlayerIdentity.STORE_ID, nil, nil, nil, { skipIfUnchanged = true }) == true
    end

    function PlayerIdentity.LoadFromStorage()
        if not RuntimeRole.AllowsServerCode() or not Backend.isAvailable() then return false end
        ensureIdentityStoreRegistered()
        local uuid = StoreManager.ensureWorldMounted()
        if not uuid then return false end
        local loaded = StoreManager.loadShard(PlayerIdentity.STORE_ID)
        if type(loaded) == "table" then
            PlayerIdentity._inMemoryStorage = {
                sequence = math.max(0, math.floor(tonumber(loaded.sequence) or 0)),
                identities = type(loaded.identities) == "table" and loaded.identities or {},
            }
            return true
        end
        return false
    end

    function PlayerIdentity.GetStorage()
        PlayerIdentity._inMemoryStorage = PlayerIdentity._inMemoryStorage
            or { identities = {}, sequence = 0 }
        PlayerIdentity._inMemoryStorage.identities =
            PlayerIdentity._inMemoryStorage.identities or {}
        PlayerIdentity._inMemoryStorage.sequence = math.max(
            0,
            math.floor(tonumber(PlayerIdentity._inMemoryStorage.sequence) or 0)
        )
        return PlayerIdentity._inMemoryStorage
    end

    if Events and not PlayerIdentity._storageHooksInstalled then
        PlayerIdentity._storageHooksInstalled = true
        if Events.OnInitGlobalModData and type(Events.OnInitGlobalModData.Add) == "function" then
            Events.OnInitGlobalModData.Add(function()
                if RuntimeRole.AllowsServerCode() then PlayerIdentity.LoadFromStorage() end
            end)
        end
        StoreManager.registerSaveCallback(PlayerIdentity.STORE_ID, function()
            if RuntimeRole.AllowsServerCode() then PlayerIdentity.SaveToStorage() end
        end)
    end

    function PlayerIdentity.RegisterIssuedIdentity(uuid, accountKey, options)
        local normUUID = PlayerIdentity.NormalizeUUID(uuid)
        if not normUUID then return nil, "malformed_uuid" end
        local account = tostring(accountKey or "player")
        local storage = PlayerIdentity.GetStorage()
        local existing = storage.identities[normUUID]
        if existing then
            if tostring(existing.accountKey) ~= account then
                return nil, "cross_account_conflict"
            end
            if existing.lifecycleStatus == "RETIRED" then
                return nil, "identity_retired"
            end
            return existing
        end
        local seq = nextIssuanceSequence(storage)
        local record = {
            uuid = normUUID,
            accountKey = account,
            source = options and options.source or "core_generated",
            issuedAt = nowTimestamp(),
            issuedSeq = seq,
            lifecycleStatus = "LIVE",
            lifecycleRevision = 1,
        }
        if type(options) == "table" and type(options.displayName) == "string"
            and options.displayName ~= ""
        then
            record.displayName = string.sub(options.displayName, 1, 64)
        end
        storage.identities[normUUID] = record
        return record
    end

    function PlayerIdentity.IsIssuedIdentity(uuid, accountKey, options)
        local normUUID = PlayerIdentity.NormalizeUUID(uuid)
        if not normUUID then return false, "malformed_uuid" end
        local storage = PlayerIdentity.GetStorage()
        local record = storage.identities[normUUID]
        if not record then return false, "not_issued" end
        if accountKey ~= nil and tostring(record.accountKey) ~= tostring(accountKey) then
            return false, "account_mismatch"
        end
        local includeRetired = type(options) == "table" and options.includeRetired == true
        if not includeRetired and record.lifecycleStatus == "RETIRED" then
            return false, "identity_retired"
        end
        return true, record
    end

    function PlayerIdentity.ResolveIssuedIdentity(uuid, accountKey, options)
        local valid, res = PlayerIdentity.IsIssuedIdentity(uuid, accountKey, options)
        if valid then return res end
        return nil, res
    end

    function PlayerIdentity.RetireIssuedIdentity(uuid, accountKey, options)
        local allowed, authErr = serverAuthorityAllowed(options)
        if not allowed then return nil, authErr end
        local normUUID = PlayerIdentity.NormalizeUUID(uuid)
        if not normUUID then return nil, "malformed_uuid" end
        local storage = PlayerIdentity.GetStorage()
        local record = storage.identities[normUUID]
        if not record then return nil, "not_issued" end
        if accountKey ~= nil and tostring(record.accountKey) ~= tostring(accountKey) then
            return nil, "account_mismatch"
        end
        options = type(options) == "table" and options or {}
        if record.lifecycleStatus == "RETIRED" then
            if options.allowAlreadyRetired == true then
                return Util.clone(record), "already_retired"
            end
            return nil, "already_retired"
        end
        local currentRev = math.max(1, math.floor(tonumber(record.lifecycleRevision) or 1))
        if options.expectedLifecycleRevision ~= nil
            and tonumber(options.expectedLifecycleRevision) ~= currentRev
        then
            return nil, "lifecycle_revision_conflict"
        end
        local nextRev = math.max(currentRev + 1,
            math.floor(tonumber(options.lifecycleRevision) or (currentRev + 1)))
        record.lifecycleStatus = "RETIRED"
        record.lifecycleRevision = nextRev
        record.retiredAt = tonumber(options.retiredAt) or nowTimestamp()
        record.reason = tostring(options.reason or "player_death")
        if type(options.displayName) == "string" and options.displayName ~= "" then
            record.displayName = string.sub(options.displayName, 1, 64)
        end
        return Util.clone(record)
    end

    function PlayerIdentity.PurgeRetiredIdentity(uuid, accountKey, options)
        local allowed, authErr = serverAuthorityAllowed(options)
        if not allowed then return false, authErr end
        local normUUID = PlayerIdentity.NormalizeUUID(uuid)
        if not normUUID then return false, "malformed_uuid" end
        local storage = PlayerIdentity.GetStorage()
        local record = storage.identities[normUUID]
        if not record then return false, "not_issued" end
        if accountKey ~= nil and tostring(record.accountKey) ~= tostring(accountKey) then
            return false, "account_mismatch"
        end
        if record.lifecycleStatus ~= "RETIRED" then
            return false, "identity_not_retired"
        end
        storage.identities[normUUID] = nil
        return true
    end

    function PlayerIdentity.GetLifecycleState(uuid, accountKey)
        local record, reason = PlayerIdentity.ResolveIssuedIdentity(
            uuid, accountKey, { includeRetired = true }
        )
        if not record then return "FORGOTTEN", 0, reason end
        if record.lifecycleStatus == "RETIRED" then
            return "RETIRED", math.max(1, math.floor(tonumber(record.lifecycleRevision) or 2)), Util.clone(record)
        end
        return "LIVE", math.max(1, math.floor(tonumber(record.lifecycleRevision) or 1)), Util.clone(record)
    end

    function PlayerIdentity.Save()
        return Util.clone(PlayerIdentity.GetStorage().identities)
    end

    function PlayerIdentity.Load(data)
        local storage = PlayerIdentity.GetStorage()
        storage.identities = {}
        local maxSeq = 0
        local loadedCount = 0
        if type(data) == "table" then
            local items = data.identities or data
            for k, v in pairs(items) do
                if type(v) == "table" and v.uuid then
                    storage.identities[v.uuid] = Util.clone(v)
                    loadedCount = loadedCount + 1
                    local seq = tonumber(v.issuedSeq) or 0
                    if seq > maxSeq then maxSeq = seq end
                elseif type(v) == "string" then
                    storage.identities[k] = { uuid = k, accountKey = v }
                    loadedCount = loadedCount + 1
                end
            end
        end
        storage.sequence = math.max(maxSeq, loadedCount, tonumber(type(data) == "table" and data.sequence) or 0)
        return true
    end

    function PlayerIdentity.Reset()
        local storage = PlayerIdentity.GetStorage()
        storage.identities = {}
        storage.sequence = 0
        if PlayerIdentity._inMemoryStorage then
            PlayerIdentity._inMemoryStorage.identities = {}
            PlayerIdentity._inMemoryStorage.sequence = 0
        end
        return true
    end
end
