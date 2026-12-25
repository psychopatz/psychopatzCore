-- Envelope validation, JSON serialization, and decoding for SurvivorWorldPersistence.
local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Types = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldTypes"

local Persistence = {}

Persistence.SCHEMA = "PsychopatzCore.SurvivorWorld.Registry"
Persistence.SCHEMA_VERSION = 1
Persistence.MAX_BYTES = 32 * 1024 * 1024
Persistence.JSON_LIMITS = {
    maxString = Persistence.MAX_BYTES,
    maxDepth = 32,
    maxCollection = 8192,
}

Persistence.Internal = Persistence.Internal or {}
local I = Persistence.Internal
I.Util = Util
I.Types = Types

function I.isEmptyMap(value)
    if type(value) ~= "table" then return true end
    for _ in pairs(value) do return false end
    return true
end

function I.nonZero(value)
    return value ~= nil and value ~= 0
end

function I.sameXYZ(a, b)
    return type(a) == "table" and type(b) == "table"
        and a.x == b.x and a.y == b.y and (a.z or 0) == (b.z or 0)
end

function I.compactPoint(point)
    if type(point) ~= "table" then return nil end
    local out = { x = point.x, y = point.y }
    if I.nonZero(point.z) then out.z = point.z end
    return out
end

function I.compactLocation(loc)
    if type(loc) ~= "table" then return nil end
    local out = { x = loc.x, y = loc.y }
    if I.nonZero(loc.z) then out.z = loc.z end
    if loc.id ~= nil then out.id = loc.id end
    if loc.kind ~= nil and loc.kind ~= "world" then out.kind = loc.kind end
    return out
end

function I.compactResources(resources)
    if type(resources) ~= "table" then return nil end
    local out = nil
    for key, amount in pairs(resources) do
        if type(amount) == "number" and amount > 0 then
            out = out or {}
            out[key] = amount
        end
    end
    return out
end

do local _m = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPersistence_Compact"; _m.attach(Persistence) end

local function validateEnvelope(payload)
    if type(payload) ~= "table"
        or payload.schema ~= Persistence.SCHEMA
        or tonumber(payload.schemaVersion) ~= Persistence.SCHEMA_VERSION
        or type(payload.world) ~= "table"
    then
        return nil, "survivor_world_registry_schema_mismatch"
    end
    local bounded, reason = Types.ValidateInputBounds(payload.world)
    if not bounded then return nil, reason end
    local normalized = Types.NormalizeSnapshot(payload.world)
    local valid
    valid, reason = Types.ValidateSnapshot(normalized)
    if not valid then return nil, reason end
    return normalized
end

local function encodeValidated(normalized)
    return {
        schema = Persistence.SCHEMA,
        schemaVersion = Persistence.SCHEMA_VERSION,
        world = I.compactSnapshot(normalized),
    }
end

function Persistence.Encode(snapshot)
    local bounded, reason = Types.ValidateInputBounds(snapshot)
    if not bounded then return nil, reason end
    local normalized = Types.NormalizeSnapshot(snapshot)
    local valid
    valid, reason = Types.ValidateSnapshot(normalized)
    if not valid then return nil, reason end
    return encodeValidated(normalized)
end

function Persistence.SerializeNormalized(normalized)
    local valid, reason = Types.ValidateSnapshot(normalized)
    if not valid then return nil, reason end
    local encoded = Json.Encode(encodeValidated(normalized), Persistence.JSON_LIMITS)
    if not encoded then return nil, "survivor_world_encode_failed" end
    if #encoded > Persistence.MAX_BYTES then return nil, "survivor_world_payload_too_large" end
    return encoded
end

function Persistence.Serialize(snapshot)
    local payload, reason = Persistence.Encode(snapshot)
    if not payload then return nil, reason end
    local encoded = Json.Encode(payload, Persistence.JSON_LIMITS)
    if not encoded then return nil, "survivor_world_encode_failed" end
    if #encoded > Persistence.MAX_BYTES then return nil, "survivor_world_payload_too_large" end
    return encoded
end

function Persistence.Decode(serialized)
    local payload = serialized
    if type(serialized) == "string" then
        if #serialized > Persistence.MAX_BYTES then return nil, "survivor_world_payload_too_large" end
        local reason
        payload, reason = Json.Decode(serialized, Persistence.JSON_LIMITS)
        if payload == nil then return nil, reason or "survivor_world_decode_failed" end
    else
        payload = Util.clone(serialized)
    end
    return validateEnvelope(payload)
end

return Persistence
