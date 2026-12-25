-- PsychopatzPlayerIdentity: Canonical Cross-Adopter Player Social Target Identity
--
-- Owns the single persistent player-character identity contract for PsychopatzCore,
-- DynamicTrading, and ProjectHoomans.
--
-- Ensures:
-- 1. SP and MP player characters resolve to one durable target key:
--    - MP: player:<accountIdentity>:<characterUUID>
--    - SP: player:sp_slot_<slot>:<characterUUID>
-- 2. Character UUID is persisted in player modData (Core_CharacterUUID & PNC_CharacterUUID).
-- 3. Transient online reconnects/onlineID changes do NOT create new relationships.
-- 4. Earlier DT (player:user:*, player:online:*) and Hoomans keys converge.

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"

local PlayerIdentity = {}
local Internal = {}

PlayerIdentity.UUID_PREFIX = "char_"
PlayerIdentity.MODDATA_CORE_UUID = "Core_CharacterUUID"
PlayerIdentity.MODDATA_PNC_UUID = "PNC_CharacterUUID"
PlayerIdentity.MODDATA_CORE_ACCOUNT = "Core_CharacterAccountKey"
PlayerIdentity.MODDATA_CORE_SIGNATURE = "Core_CharacterSignature"

local function safeCall(obj, method, ...)
    if not obj then return nil end
    local fn = obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, res = pcall(fn, obj, ...)
    if ok then return res end
    return nil
end

local function isSinglePlayerAuthority()
    return RuntimeRole.IsSinglePlayer()
end

local function nowTimestamp()
    if type(getTimeInMillis) == "function" then
        local ms = tonumber(getTimeInMillis())
        if ms and ms == ms then return math.floor(ms / 1000) end
    end
    if type(getTimestampMs) == "function" then
        local ms = tonumber(getTimestampMs())
        if ms and ms == ms then return math.floor(ms / 1000) end
    end
    if type(getTimestamp) == "function" then
        local ts = tonumber(getTimestamp())
        if ts and ts == ts then return math.floor(ts) end
    end
    local gameTime = type(getGameTime) == "function" and getGameTime() or nil
    local hours = safeCall(gameTime, "getWorldAgeHours")
    if hours ~= nil then
        local numericHours = tonumber(hours)
        if numericHours and numericHours == numericHours then
            return math.floor(numericHours * 3600)
        end
    end
    return 0
end

local function randomInt(count)
    count = math.max(1, math.floor(tonumber(count) or 1))
    if type(ZombRand) == "function" then
        local value = tonumber(ZombRand(count))
        if value and value == value then
            return (math.abs(math.floor(value)) % count) + 1
        end
    end
    return math.random(1, count)
end

local function randomHex(len)
    local chars = "0123456789abcdef"
    local result = {}
    for i = 1, len do
        local r = randomInt(16)
        result[i] = string.sub(chars, r, r)
    end
    return table.concat(result)
end

local function nextIssuanceSequence(storage)
    storage.sequence = math.max(0, math.floor(tonumber(storage.sequence) or 0)) + 1
    return storage.sequence
end

local function serverAuthorityAllowed(options)
    if RuntimeRole and type(RuntimeRole.AllowsServerCode) == "function"
        and not RuntimeRole.AllowsServerCode()
    then
        return false, "server_authority_required"
    end
    if type(options) == "table" and options.authority ~= nil
        and options.authority ~= "server"
    then
        return false, "server_authority_required"
    end
    return true
end

Internal.safeCall = safeCall
Internal.nowTimestamp = nowTimestamp
Internal.nextIssuanceSequence = nextIssuanceSequence
Internal.serverAuthorityAllowed = serverAuthorityAllowed

do local _m = require "PsychopatzCore/Actors/PsychopatzPlayerIdentity_Storage"; _m(PlayerIdentity, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzPlayerIdentity_Lifecycle"; _m(PlayerIdentity, Internal) end

function PlayerIdentity.GenerateUUID(accountKey)
    local storage = PlayerIdentity.GetStorage()
    local ts = nowTimestamp()
    local acct = tostring(accountKey or "anonymous")
    for attempt = 1, 16 do
        local seq = nextIssuanceSequence(storage)
        local entropy = tostring(randomInt(1000000))
        local seed = Util.hash(
            table.concat({ tostring(ts), tostring(seq), acct, entropy, tostring(attempt) }, ":")
        )
        local hex = string.format("%08x", seed)
            .. string.format("%04x", seq % 65536)
            .. randomHex(12)
        local candidate = PlayerIdentity.UUID_PREFIX .. hex
        if not storage.identities[candidate] then
            return candidate
        end
    end
    return PlayerIdentity.UUID_PREFIX .. string.format("%08x%08x", nextIssuanceSequence(storage), math.abs(ts) % 0xffffffff)
end

function PlayerIdentity.NormalizeUUID(value)
    if type(value) ~= "string" then return nil end
    local trimmed = string.match(value, "^%s*(.-)%s*$")
    if not trimmed or string.find(trimmed, ":", 1, true) then return nil end
    if string.match(trimmed, "^char_[%w_%-]+$") then
        return trimmed
    end
    return nil
end

function PlayerIdentity.SignProvenance(uuid, accountKey)
    if not uuid or not accountKey then return nil end
    local seed = "PsychopatzCore:PlayerIdentity:v1:" .. tostring(accountKey) .. ":" .. tostring(uuid)
    return "sig_" .. string.format("%08x", Util.hash(seed))
end

function PlayerIdentity.VerifyProvenance(player, claimedUUID, expectedAccountKey)
    if not player or not claimedUUID then return false, "missing_parameters" end
    local normUUID = PlayerIdentity.NormalizeUUID(claimedUUID)
    if not normUUID then return false, "malformed_uuid" end
    local accountKey = expectedAccountKey or PlayerIdentity.GetAccountKey(player)

    -- Authoritative Issuance Check: Core must have actually issued or adopted this identity!
    local issued, issueReason = PlayerIdentity.IsIssuedIdentity(normUUID, accountKey)
    if not issued then
        return false, issueReason or "not_issued"
    end

    local data = safeCall(player, "getModData") or (type(player) == "table" and player.modData)
    if type(data) ~= "table" then return false, "no_moddata" end
    local coreUUID = PlayerIdentity.NormalizeUUID(data[PlayerIdentity.MODDATA_CORE_UUID])
    if not coreUUID or coreUUID ~= normUUID then
        return false, "untrusted_uuid_mismatch"
    end
    local coreAccount = data[PlayerIdentity.MODDATA_CORE_ACCOUNT]
    if coreAccount and tostring(coreAccount) ~= tostring(accountKey) then
        return false, "account_mismatch"
    end
    local sig = data[PlayerIdentity.MODDATA_CORE_SIGNATURE]
    local expectedSig = PlayerIdentity.SignProvenance(normUUID, accountKey)
    if not sig or sig ~= expectedSig then
        return false, "invalid_signature"
    end
    return true, "valid_provenance"
end

function PlayerIdentity.GetCharacterUUID(player)
    if not player then return nil end

    -- Direct string candidate
    if type(player) == "string" then
        return PlayerIdentity.NormalizeUUID(player)
    end

    -- Object/table player candidate
    local data = safeCall(player, "getModData") or (type(player) == "table" and player.modData)
    if type(data) == "table" then
        -- 1. Check Core UUID
        local coreUUID = PlayerIdentity.NormalizeUUID(data[PlayerIdentity.MODDATA_CORE_UUID])
        if coreUUID then
            local accountKey = PlayerIdentity.GetAccountKey(player)
            if PlayerIdentity.IsIssuedIdentity(coreUUID, accountKey) then
                if not data[PlayerIdentity.MODDATA_PNC_UUID] then
                    data[PlayerIdentity.MODDATA_PNC_UUID] = coreUUID
                end
                if not data[PlayerIdentity.MODDATA_CORE_ACCOUNT] then
                    data[PlayerIdentity.MODDATA_CORE_ACCOUNT] = accountKey
                end
                if not data[PlayerIdentity.MODDATA_CORE_SIGNATURE] then
                    data[PlayerIdentity.MODDATA_CORE_SIGNATURE] = PlayerIdentity.SignProvenance(coreUUID, accountKey)
                end
                if not data["PNC_CharacterAccountKey"] then
                    data["PNC_CharacterAccountKey"] = accountKey
                end
                return coreUUID
            end
        end

        -- 2. Check existing Hoomans PNC UUID ONLY if already Core-issued
        local pncUUID = PlayerIdentity.NormalizeUUID(data[PlayerIdentity.MODDATA_PNC_UUID])
        if pncUUID then
            local accountKey = PlayerIdentity.GetAccountKey(player)
            if PlayerIdentity.IsIssuedIdentity(pncUUID, accountKey) then
                data[PlayerIdentity.MODDATA_CORE_UUID] = pncUUID
                data[PlayerIdentity.MODDATA_CORE_ACCOUNT] = accountKey
                data[PlayerIdentity.MODDATA_CORE_SIGNATURE] = PlayerIdentity.SignProvenance(pncUUID, accountKey)
                if not data["PNC_CharacterAccountKey"] then
                    data["PNC_CharacterAccountKey"] = accountKey
                end
                return pncUUID
            end
            -- An unknown/unissued PNC mirror must NEVER be auto-registered into Core authority.
        end

        -- 3. If neither exists, generate and store in both fields
        local accountKey = PlayerIdentity.GetAccountKey(player)
        local newUUID = PlayerIdentity.GenerateUUID(accountKey)
        PlayerIdentity.RegisterIssuedIdentity(newUUID, accountKey, { source = "core_generated" })
        data[PlayerIdentity.MODDATA_CORE_UUID] = newUUID
        data[PlayerIdentity.MODDATA_PNC_UUID] = newUUID
        data[PlayerIdentity.MODDATA_CORE_ACCOUNT] = accountKey
        data[PlayerIdentity.MODDATA_CORE_SIGNATURE] = PlayerIdentity.SignProvenance(newUUID, accountKey)
        data["PNC_CharacterAccountKey"] = accountKey
        data["PNC_CharacterIdentityVersion"] = 2
        return newUUID
    end

    -- Direct field fallback on mock/fixture objects
    if type(player) == "table" then
        local direct = PlayerIdentity.NormalizeUUID(player.characterUUID or player.uuid)
        if direct then return direct end
    end

    return nil
end

function PlayerIdentity.GetAccountKey(player)
    if not player then return "player" end

    if type(player) == "string" then
        local account = string.match(player, "^player:([^:]+):")
        if account then return account end
        return player
    end

    -- Explicit override on mock/fixture
    if type(player) == "table" and player.accountKey then
        return tostring(player.accountKey)
    end

    if isSinglePlayerAuthority() or (player.isLocalPlayer and player:isLocalPlayer() and not RuntimeRole.IsClient()) then
        local slot = safeCall(player, "getPlayerNum")
        if slot == nil then slot = safeCall(player, "getPlayerIndex") end
        if slot ~= nil then
            return "sp_slot_" .. tostring(math.max(0, math.floor(tonumber(slot) or 0)))
        end
        -- Fall through to username for test doubles and players without slot
    end

    local username = safeCall(player, "getUsername") or (type(player) == "table" and player.username)
    if username and username ~= "" then
        return tostring(username)
    end

    return "player"
end

function PlayerIdentity.GetTargetKey(player)
    if not player then return nil end

    if type(player) == "string" then
        local trimmed = string.match(player, "^%s*(.-)%s*$")
        if not trimmed or trimmed == "" then return nil end
        -- Already canonical: player:<acc>:<uuid>
        if string.match(trimmed, "^player:[^:]+:char_[%w_%-]+$") then
            return trimmed
        end
        return trimmed
    end

    local uuid = PlayerIdentity.GetCharacterUUID(player)
    local accountKey = PlayerIdentity.GetAccountKey(player)
    if uuid and accountKey then
        return "player:" .. accountKey .. ":" .. uuid
    end

    -- Fallback for uninitialized transient players
    local username = safeCall(player, "getUsername") or (type(player) == "table" and player.username)
    if username and username ~= "" then
        return "player:user:" .. tostring(username)
    end

    return nil
end

function PlayerIdentity.Parse(targetKey)
    if type(targetKey) ~= "string" then return nil end
    local account, uuid = string.match(targetKey, "^player:([^:]+):(char_[%w_%-]+)$")
    if account and uuid then
        return {
            targetKey = targetKey,
            kind = "player",
            accountKey = account,
            characterUUID = uuid,
            isCanonical = true,
        }
    end

    local user = string.match(targetKey, "^player:user:(.+)$")
    if user then
        return {
            targetKey = targetKey,
            kind = "player",
            username = user,
            isLegacy = true,
        }
    end

    local online = string.match(targetKey, "^player:online:(.+)$")
    if online then
        return {
            targetKey = targetKey,
            kind = "player",
            onlineID = online,
            isLegacy = true,
        }
    end

    return {
        targetKey = targetKey,
        kind = "unknown",
    }
end

PsychopatzCore = PsychopatzCore or {}
-- Reading Actors through the lazy capability accessor here would re-enter
-- Actors while its dependencies are still loading.
local actors = rawget(PsychopatzCore, "Actors") or {}
PsychopatzCore.Actors = actors
actors.PlayerIdentity = PlayerIdentity
PsychopatzCore.PlayerIdentity = PlayerIdentity

return PlayerIdentity
