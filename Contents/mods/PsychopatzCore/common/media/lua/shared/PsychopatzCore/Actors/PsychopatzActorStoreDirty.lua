-- Dirty-bucket tracker and cold/hot record splitter for PsychopatzActorRuntimeStore.
-- Eliminates full-registry cloning and unchanged-bucket encoding on checkpoints.

local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"
local Persistence = require "PsychopatzCore/Actors/PsychopatzActorPersistence"

local Dirty = {}

local function setBit(mask, b)
    local bit = 2 ^ b
    if P.band32(mask, bit) == 0 then return mask + bit end
    return mask
end

local function hasBit(mask, b)
    return P.band32(mask, 2 ^ b) ~= 0
end

local function hasColdPatch(patch)
    if type(patch) ~= "table" then return true end
    return patch.identity ~= nil
        or patch.appearance ~= nil
        or patch.persona ~= nil
        or patch.source ~= nil
        or patch.ownerMod ~= nil
end

local function tombCountOf(registry)
    if not registry then return 0 end
    if type(registry.TombstoneCount) == "function" then
        return registry:TombstoneCount()
    end
    local n = 0
    for _ in pairs(registry.tombstones or {}) do n = n + 1 end
    return n
end

local function gcGenOf(registry)
    local m = registry and registry.gcMeta or nil
    return type(m) == "table" and (tonumber(m.generation) or 0) or 0
end

function Dirty.splitColdHot(compact)
    return {
        actorId = compact.actorId, ownerMod = compact.ownerMod,
        identity = compact.identity, appearance = compact.appearance,
        persona = compact.persona, source = compact.source,
    }, {
        actorId = compact.actorId, revision = compact.revision,
        lifecycleRevision = compact.lifecycleRevision,
        personalInventory = compact.personalInventory,
        social = compact.social, world = compact.world,
        providerLease = compact.providerLease,
        knowledge = compact.knowledge, extensions = compact.extensions,
    }
end

function Dirty.mergeColdHot(cold, hot)
    return {
        schema = Persistence.ACTOR_SCHEMA,
        schemaVersion = Persistence.ACTOR_SCHEMA_VERSION,
        actorId = cold.actorId, ownerMod = cold.ownerMod,
        identity = cold.identity, appearance = cold.appearance,
        persona = cold.persona, source = cold.source,
        revision = hot and hot.revision or 1,
        lifecycleRevision = hot and hot.lifecycleRevision or nil,
        personalInventory = hot and hot.personalInventory or nil,
        social = hot and hot.social or nil,
        world = hot and hot.world or nil,
        providerLease = hot and hot.providerLease or nil,
        knowledge = hot and hot.knowledge or nil,
        extensions = hot and hot.extensions or nil,
    }
end

function Dirty.new(bucketCount)
    local t = {
        bucketCount = bucketCount or 16,
        full = true, coldMask = 0, hotMask = 0, meta = true,
        activeMask = 0,
        savedRev = nil, savedLifeRev = nil, savedGcGen = nil, savedTombCount = nil,
        stats = { idleSkips = 0, coldCommits = 0, hotCommits = 0, metaCommits = 0, actorsEncoded = 0 },
    }

    function t:reset()
        self.full, self.coldMask, self.hotMask, self.meta = true, 0, 0, true
        self.activeMask = 0
        self.savedRev, self.savedLifeRev = nil, nil
        self.savedGcGen, self.savedTombCount = nil, nil
    end

    function t:resetStats()
        self.stats = { idleSkips = 0, coldCommits = 0, hotCommits = 0, metaCommits = 0, actorsEncoded = 0 }
    end

    function t:markFull()
        self.full = true
        self.meta = true
    end

    function t:markClean(registry, activeMask)
        self.full, self.coldMask, self.hotMask, self.meta = false, 0, 0, false
        if activeMask ~= nil then self.activeMask = activeMask end
        self.savedRev = registry and registry.revision or 0
        self.savedLifeRev = registry and registry.lifecycleRevision or 0
        self.savedGcGen = gcGenOf(registry)
        self.savedTombCount = tombCountOf(registry)
    end

    function t:onMutation(kind, actorId, patch)
        if kind == "load" or not actorId then
            self.full = true
            self.meta = true
            return
        end
        local b = P.bucketIndex(tostring(actorId), self.bucketCount)
        if kind == "commit" then
            self.hotMask = setBit(self.hotMask, b)
            if hasColdPatch(patch) then
                self.coldMask = setBit(self.coldMask, b)
            end
            self.meta = true
        else
            self.coldMask = setBit(self.coldMask, b)
            self.hotMask = setBit(self.hotMask, b)
            self.meta = true
        end
    end

    function t:reconcileExternalChanges(registry)
        if self.full then return end
        if self.savedRev ~= (registry and registry.revision or 0)
            or self.savedLifeRev ~= (registry and registry.lifecycleRevision or 0)
            or self.savedGcGen ~= gcGenOf(registry)
            or self.savedTombCount ~= tombCountOf(registry)
        then
            if self.coldMask == 0 and self.hotMask == 0 and not self.meta then
                self.full = true
                self.meta = true
            end
        end
    end

    function t:isIdle(registry)
        self:reconcileExternalChanges(registry)
        return not self.full and self.coldMask == 0 and self.hotMask == 0 and not self.meta
    end

    function t:needsCold(b) return self.full or hasBit(self.coldMask, b) end
    function t:needsHot(b) return self.full or hasBit(self.hotMask, b) end
    function t:needsBucket(b) return self.full or hasBit(self.coldMask, b) or hasBit(self.hotMask, b) end

    return t
end

return Dirty
