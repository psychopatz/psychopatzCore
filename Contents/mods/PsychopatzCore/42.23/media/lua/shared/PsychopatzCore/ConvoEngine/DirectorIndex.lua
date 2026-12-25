-- Self-registering ConvoEngine Director Index backed by PC_Registry.
-- Secondary indexes (byActivity, byDomain, byEventType, byKind, byMemory,
-- byStimulus, byTopic) compile lazily on first read and stay synchronized
-- automatically across PsychopatzCore, ProjectHoomans, DynamicTrading, and
-- third-party expansion mods.

local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local DirectorIndex = PsychopatzCore.ConvoEngine.DirectorIndex or {}
PsychopatzCore.ConvoEngine.DirectorIndex = DirectorIndex

DirectorIndex.SCHEMA = "psychopatz.convo-engine.director-index.v1"
DirectorIndex.VERSION = 1

local DEFAULT_ROLE_SPEC = {
    maxParticipants = 2,
    minParticipants = 2,
    roleKinds = { addressee = { "participant" }, speaker = { "participant" } },
    roles = { "addressee", "speaker" },
    target = { multiple = false, required = false, type = "entity.any" },
}

local function normalizeEntry(entry, id, owner)
    local out = PC_Util.shallowCopy(entry)
    out.id = id
    out.owner = out.owner or owner or "PsychopatzCore"
    out.kind = out.kind or "behavior"
    out.activities = out.activities or {}
    out.domains = out.domains or (out.domain and { out.domain } or {})
    out.events = out.events or {}
    out.memories = out.memories or {}
    out.stimuli = out.stimuli or {}
    out.topics = out.topics or {}
    out.requiredFacts = out.requiredFacts or {}
    out.roleSpec = out.roleSpec or DEFAULT_ROLE_SPEC
    return out
end

local REG = PC_Registry.GetOrCreate("ConvoEngine.Director", {
    onDuplicate = "replace",
    orderBy = "id_asc",
    normalize = normalizeEntry,
    indexes = {
        byActivity = "activities",
        byDomain = "domains",
        byEventType = "events",
        byKind = "kind",
        byMemory = "memories",
        byStimulus = "stimuli",
        byTopic = "topics",
    },
})

DirectorIndex.Registry = REG

local INDEX_KEYS = {
    byActivity = true,
    byDomain = true,
    byEventType = true,
    byKind = true,
    byMemory = true,
    byStimulus = true,
    byTopic = true,
}

local _cacheRevision = -1
local _cache = nil
local _writeRev = 0

local function rebuildCache()
    if _cache and _cacheRevision == _writeRev then
        return _cache
    end
    local snapshot = {
        schema = DirectorIndex.SCHEMA,
        version = DirectorIndex.VERSION,
        entries = {},
    }
    local all = REG:List()
    for i = 1, #all do
        local e = all[i]
        snapshot.entries[e.id] = e
    end
    for idxName in pairs(INDEX_KEYS) do
        local map = {}
        local rawMap = REG:IndexMap(idxName)
        for bucketKey, list in pairs(rawMap) do
            local ids = {}
            for i = 1, #list do
                ids[i] = list[i].id
            end
            map[bucketKey] = ids
        end
        snapshot[idxName] = map
    end
    _cache = snapshot
    _cacheRevision = _writeRev
    return snapshot
end

function DirectorIndex.Register(id, entry, opts)
    local ok, res = REG:Register(id, entry, opts)
    if ok then _writeRev = _writeRev + 1 end
    return ok, res
end

function DirectorIndex.Define(pack)
    local ok, count, errs = REG:Define(pack)
    _writeRev = _writeRev + 1
    return ok, count, errs
end

function DirectorIndex.Extend(id, patch, opts)
    local ok, res = REG:Extend(id, patch, opts)
    if ok then _writeRev = _writeRev + 1 end
    return ok, res
end

function DirectorIndex.Get(id)
    return REG:Get(id)
end

function DirectorIndex.Snapshot()
    return rebuildCache()
end

-- Live read-only view table compatible with legacy Registry.DIRECTOR_INDEX readers.
DirectorIndex.View = DirectorIndex.View or setmetatable({}, {
    __index = function(_, key)
        return rebuildCache()[key]
    end,
})

return DirectorIndex
