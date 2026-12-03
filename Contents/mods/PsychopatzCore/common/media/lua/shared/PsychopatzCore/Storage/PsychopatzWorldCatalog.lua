-- Shared world-level append-only integer dictionary across Core, DynamicTrading,
-- and ProjectHoomans (items, recipes, archetypes, traits/skills, tags, keys).

local function _sortAsc(a, b) return a < b end
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Storage = PsychopatzCore.Storage or {}

local WorldCatalog = {
    SCHEMA_VERSION = 1,
    DOMAINS = {
        ITEMS = 1,
        RECIPES = 2,
        ARCHETYPES = 3,
        TRAITS_SKILLS = 4,
        TAGS = 5,
        KEYS = 6,
    },
    _domains = {},
    _dirty = false,
    _revision = 0,
}

local floor = math.floor

local VALID_DOMAIN = {}
for _, id in pairs(WorldCatalog.DOMAINS) do
    VALID_DOMAIN[id] = true
end

local function newDomainState()
    return {
        nextId = 1,
        revision = 0,
        byId = {},
        byValue = {},
    }
end

function WorldCatalog.reset()
    WorldCatalog._domains = {}
    for _, id in pairs(WorldCatalog.DOMAINS) do
        WorldCatalog._domains[id] = newDomainState()
    end
    WorldCatalog._dirty = false
    WorldCatalog._revision = 0
end

local function ensureDomain(domain)
    if not VALID_DOMAIN[domain] then
        return nil, "invalid_catalog_domain"
    end
    local state = WorldCatalog._domains[domain]
    if not state then
        state = newDomainState()
        WorldCatalog._domains[domain] = state
    end
    return state
end

function WorldCatalog.getId(domain, value, create)
    if type(value) ~= "string" or value == "" then return nil end
    local state = ensureDomain(domain)
    if not state then return nil end
    local existing = state.byValue[value]
    if existing then return existing end
    if create == false then return nil end
    local id = state.nextId
    state.nextId = id + 1
    state.revision = state.revision + 1
    state.byId[id] = value
    state.byValue[value] = id
    WorldCatalog._revision = WorldCatalog._revision + 1
    WorldCatalog._dirty = true
    return id
end

function WorldCatalog.getValue(domain, id)
    local state = ensureDomain(domain)
    if not state then return nil end
    local num = floor(tonumber(id) or 0)
    if num <= 0 then return nil end
    return state.byId[num]
end

function WorldCatalog.getDomainCount(domain)
    local state = ensureDomain(domain)
    if not state then return 0 end
    return state.nextId - 1
end

function WorldCatalog.getRevision()
    return WorldCatalog._revision
end

function WorldCatalog.isDirty()
    return WorldCatalog._dirty == true
end

function WorldCatalog.clearDirty()
    WorldCatalog._dirty = false
end

function WorldCatalog.getDelta(domain, sinceRevision)
    local state = ensureDomain(domain)
    if not state then return nil, "invalid_catalog_domain" end
    local start = math.max(0, floor(tonumber(sinceRevision) or 0)) + 1
    local entries = {}
    for id = start, state.nextId - 1 do
        local value = state.byId[id]
        if value then
            entries[#entries + 1] = { id, value }
        end
    end
    return {
        schemaVersion = WorldCatalog.SCHEMA_VERSION,
        domain = domain,
        revision = state.revision,
        entries = entries,
    }
end

function WorldCatalog.applyDelta(delta)
    if type(delta) ~= "table"
        or tonumber(delta.schemaVersion) ~= WorldCatalog.SCHEMA_VERSION
    then
        return false, "catalog_schema_mismatch"
    end
    local state, err = ensureDomain(delta.domain)
    if not state then return false, err end
    local entries = delta.entries or {}
    for i = 1, #entries do
        local entry = entries[i]
        local id = floor(tonumber(entry and entry[1]) or 0)
        local value = entry and entry[2]
        if id <= 0 or type(value) ~= "string" or value == "" then
            return false, "invalid_catalog_entry"
        end
        if state.byId[id] and state.byId[id] ~= value then
            return false, "catalog_id_conflict"
        end
        if state.byValue[value] and state.byValue[value] ~= id then
            return false, "catalog_value_conflict"
        end
        state.byId[id] = value
        state.byValue[value] = id
        if id >= state.nextId then state.nextId = id + 1 end
    end
    local incomingRev = floor(tonumber(delta.revision) or 0)
    if incomingRev > state.revision then
        state.revision = incomingRev
    end
    WorldCatalog._dirty = true
    return true
end

function WorldCatalog.encodeToSection(writer)
    writer:writeU32(WorldCatalog._revision)
    local domainIds = {}
    for _, id in pairs(WorldCatalog.DOMAINS) do
        domainIds[#domainIds + 1] = id
    end
    table.sort(domainIds, _sortAsc)
    writer:writeU8(#domainIds)
    for i = 1, #domainIds do
        local domainId = domainIds[i]
        local state = ensureDomain(domainId)
        writer:writeU8(domainId)
        writer:writeU32(state.revision)
        writer:writeU32(state.nextId)
        local ids = {}
        for id, _ in pairs(state.byId) do
            ids[#ids + 1] = id
        end
        table.sort(ids, _sortAsc)
        writer:writeU32(#ids)
        for j = 1, #ids do
            local id = ids[j]
            writer:writeU32(id)
            writer:writeString(state.byId[id])
        end
    end
end

-- Pure section decoder (safe for A/B speculative probing; never mutates live state).
function WorldCatalog.decodeSectionData(reader)
    local totalRev = reader:readU32()
    local domainCount = reader:readU8()
    local nextDomains = {}
    for _, id in pairs(WorldCatalog.DOMAINS) do
        nextDomains[id] = newDomainState()
    end
    for _ = 1, domainCount do
        local domainId = reader:readU8()
        local rev = reader:readU32()
        local nextId = reader:readU32()
        local count = reader:readU32()
        local state = nextDomains[domainId] or newDomainState()
        state.revision = rev
        state.nextId = math.max(1, nextId)
        for _ = 1, count do
            local id = reader:readU32()
            local value = reader:readString()
            if id > 0 and type(value) == "string" and value ~= "" then
                state.byId[id] = value
                state.byValue[value] = id
                if id >= state.nextId then state.nextId = id + 1 end
            end
        end
        nextDomains[domainId] = state
    end
    return { domains = nextDomains, revision = totalRev }
end

function WorldCatalog.applyDecoded(snapshot)
    if type(snapshot) ~= "table" or type(snapshot.domains) ~= "table" then
        return false
    end
    WorldCatalog._domains = snapshot.domains
    WorldCatalog._revision = tonumber(snapshot.revision) or 0
    WorldCatalog._dirty = false
    return true
end

function WorldCatalog.decodeFromSection(reader)
    return WorldCatalog.applyDecoded(WorldCatalog.decodeSectionData(reader))
end

function WorldCatalog.exportDomainSnapshot(domain)
    local state = ensureDomain(domain)
    if not state then return nil end
    local copy = {}
    for id, val in pairs(state.byId) do
        copy[id] = val
    end
    return {
        revision = state.revision,
        nextId = state.nextId,
        types = copy,
    }
end

function WorldCatalog.loadDomainSnapshot(domain, raw)
    local state, err = ensureDomain(domain)
    if not state then return false, err end
    state.byId = {}
    state.byValue = {}
    state.nextId = 1
    state.revision = 0
    local highest = 0
    if type(raw) == "table" then
        for id, val in pairs(raw.types or {}) do
            id = floor(tonumber(id) or 0)
            if id > 0 and type(val) == "string" and val ~= "" then
                state.byId[id] = val
                state.byValue[val] = id
                if id > highest then highest = id end
            end
        end
        state.nextId = math.max(highest + 1, floor(tonumber(raw.nextId) or 1))
        state.revision = math.max(highest, floor(tonumber(raw.revision) or 0))
    end
    WorldCatalog._dirty = true
    return true
end

WorldCatalog.reset()
PsychopatzCore.Storage.WorldCatalog = WorldCatalog
return WorldCatalog
