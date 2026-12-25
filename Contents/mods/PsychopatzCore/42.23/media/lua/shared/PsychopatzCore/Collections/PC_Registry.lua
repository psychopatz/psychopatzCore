-- Standard self-registering registry factory for PsychopatzCore and downstream mods.
-- Design goals:
--   1. Zero per-tick overhead: Register/Define/Extend mark dirty; first read compiles
--      sorted arrays and secondary indexes once using PC_Util.sort (zero closures).
--   2. Mod-load-order safe: Extend(id, patch) queues when called before Register(id)
--      and applies deterministically as soon as the base entry registers.
--   3. Boundary-safe: invalid addon entries are rejected with clear diagnostics
--      instead of crashing boot; CallSafe wraps addon callbacks via PC_Util.safeBoundary.
--   4. Save-removal safe: GetOrFallback(id, fallbackId) degrades cleanly if an
--      expansion mod is removed from an existing save.
-- Kahlua2-safe Lua 5.1 (no bare table.sort, no next(), no inline sort closures).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}

local RegistryAPI = PsychopatzCore.Registry or {}
PsychopatzCore.Registry = RegistryAPI

RegistryAPI._catalog = RegistryAPI._catalog or {}

local EMPTY_LIST = {}

local function logWarn(msg)
    if PsychopatzCore and type(PsychopatzCore.LogWarn) == "function" then
        PsychopatzCore.LogWarn(msg)
    elseif type(print) == "function" then
        print(msg)
    end
end

local function compareByIdAsc(a, b)
    return tostring(a._id or a.id or "") < tostring(b._id or b.id or "")
end

local function compareByOrderAsc(a, b)
    local oa = tonumber(a.order) or 100
    local ob = tonumber(b.order) or 100
    if oa ~= ob then return oa < ob end
    return tostring(a._id or a.id or "") < tostring(b._id or b.id or "")
end

local function compareByPriorityDesc(a, b)
    local pa = tonumber(a.priority) or 0
    local pb = tonumber(b.priority) or 0
    if pa ~= pb then return pa > pb end
    return tostring(a._id or a.id or "") < tostring(b._id or b.id or "")
end

local function comparePendingExt(a, b)
    local pa = tonumber(a.priority) or 0
    local pb = tonumber(b.priority) or 0
    if pa ~= pb then return pa > pb end
    local oa = tostring(a.owner or "")
    local ob = tostring(b.owner or "")
    if oa ~= ob then return oa < ob end
    return (a.seq or 0) < (b.seq or 0)
end

local ORDER_COMPARATORS = {
    id_asc = compareByIdAsc,
    order_asc = compareByOrderAsc,
    priority_desc = compareByPriorityDesc,
}

local function resolvePath(tbl, path)
    if type(tbl) ~= "table" or type(path) ~= "string" then return nil end
    if not string.find(path, ".", 1, true) then
        return tbl[path]
    end
    local cur = tbl
    for seg in string.gmatch(path, "[^%.]+") do
        if type(cur) ~= "table" then return nil end
        cur = cur[seg]
    end
    return cur
end

local function isArrayTable(tbl)
    if type(tbl) ~= "table" then return false end
    local n = #tbl
    if n == 0 then return false end
    local count = 0
    for k in pairs(tbl) do
        if type(k) ~= "number" or k < 1 or k > n or math.floor(k) ~= k then
            return false
        end
        count = count + 1
    end
    return count == n
end

local function deepMergePatch(target, patch, depth)
    if type(target) ~= "table" or type(patch) ~= "table" then return target end
    depth = (depth or 0) + 1
    if depth > 8 then return target end
    for k, v in pairs(patch) do
        if type(v) == "table" and type(target[k]) == "table"
            and not isArrayTable(v) and not isArrayTable(target[k])
        then
            deepMergePatch(target[k], v, depth)
        else
            target[k] = v
        end
    end
    return target
end

local RegistryMT = {}
RegistryMT.__index = RegistryMT

function RegistryMT:_recordReject(id, owner, reason)
    local rec = {
        id = tostring(id or ""),
        owner = tostring(owner or "unknown"),
        reason = tostring(reason or "invalid_entry"),
    }
    if #self._audit.rejected < 128 then
        self._audit.rejected[#self._audit.rejected + 1] = rec
    end
    logWarn(
        "[PsychopatzCore][Registry:" .. self.name .. "][REJECTED] id="
        .. rec.id .. " owner=" .. rec.owner .. " reason=" .. rec.reason
    )
    return false, rec.reason
end

function RegistryMT:_applyExtension(id, entry, ext)
    if type(self._mergeExtension) == "function" then
        self._mergeExtension(entry, ext.patch, ext)
    else
        deepMergePatch(entry, ext.patch, 0)
    end
    if type(ext.owner) == "string" and ext.owner ~= "" then
        self._owners[ext.owner] = (self._owners[ext.owner] or 0) + 1
    end
end

function RegistryMT:_flushPendingExtensions(id, entry)
    local queue = self._pendingExtensions[id]
    if not queue or #queue == 0 then return end
    self._pendingExtensions[id] = nil
    if #queue > 1 then
        PC_Util.sort(queue, comparePendingExt)
    end
    for i = 1, #queue do
        self:_applyExtension(id, entry, queue[i])
    end
end

function RegistryMT:_compile()
    if not self._dirty then return end
    local list = {}
    local count = 0
    for _, entry in pairs(self._entries) do
        count = count + 1
        list[count] = entry
    end
    if count > 1 then
        PC_Util.sort(list, self._comparator)
    end
    local ids = {}
    for i = 1, count do
        ids[i] = list[i]._id or list[i].id
    end
    local compiledIndexes = {}
    for idxName, spec in pairs(self._indexSpecs) do
        local buckets = {}
        for i = 1, count do
            local entry = list[i]
            local raw = type(spec) == "function" and spec(entry) or resolvePath(entry, spec)
            if type(raw) == "table" then
                if isArrayTable(raw) then
                    for j = 1, #raw do
                        local key = raw[j]
                        if key ~= nil and key ~= "" then
                            local kStr = tostring(key)
                            local b = buckets[kStr]
                            if not b then b = {}; buckets[kStr] = b end
                            b[#b + 1] = entry
                        end
                    end
                else
                    for key, flag in pairs(raw) do
                        if flag then
                            local kStr = tostring(key)
                            local b = buckets[kStr]
                            if not b then b = {}; buckets[kStr] = b end
                            b[#b + 1] = entry
                        end
                    end
                end
            elseif raw ~= nil and raw ~= "" then
                local kStr = tostring(raw)
                local b = buckets[kStr]
                if not b then b = {}; buckets[kStr] = b end
                b[#b + 1] = entry
            end
        end
        compiledIndexes[idxName] = buckets
    end
    self._sortedList = list
    self._sortedIds = ids
    self._count = count
    self._compiledIndexes = compiledIndexes
    self._dirty = false
end

function RegistryMT:Register(id, entry, opts)
    opts = type(opts) == "table" and opts or {}
    local key = tostring(id or (type(entry) == "table" and entry.id) or "")
    local owner = tostring(opts.owner or (type(entry) == "table" and entry.owner) or "core")
    if key == "" then
        return self:_recordReject(key, owner, "missing_id")
    end
    if type(entry) ~= "table" then
        return self:_recordReject(key, owner, "entry_must_be_table")
    end
    if type(self._normalize) == "function" then
        local normalized, normErr = self._normalize(entry, key, owner)
        if not normalized then
            return self:_recordReject(key, owner, normErr or "normalization_failed")
        end
        entry = normalized
    end
    if type(self._validate) == "function" then
        local valid, reason = self._validate(entry, key)
        if valid == false then
            return self:_recordReject(key, owner, reason or "validation_failed")
        end
    end

    local existing = self._entries[key]
    if existing ~= nil then
        local policy = opts.replace == true and "replace" or self._onDuplicate
        if policy == "reject" then
            return self:_recordReject(key, owner, "duplicate_id")
        elseif policy == "merge" then
            if type(self._merge) == "function" then
                self._merge(existing, entry, key, owner)
            else
                deepMergePatch(existing, entry, 0)
            end
            self._owners[owner] = (self._owners[owner] or 0) + 1
            self._dirty = true
            return true, existing
        else
            if #self._audit.replaced < 128 then
                self._audit.replaced[#self._audit.replaced + 1] = {
                    id = key,
                    previousOwner = tostring(existing._owner or "unknown"),
                    newOwner = owner,
                }
            end
        end
    end

    entry._id = key
    if entry.id == nil then entry.id = key end
    entry._owner = owner
    if entry.owner == nil then entry.owner = owner end
    self._entries[key] = entry
    self._owners[owner] = (self._owners[owner] or 0) + 1
    self:_flushPendingExtensions(key, entry)
    self._dirty = true
    return true, entry
end

function RegistryMT:Define(pack)
    if type(pack) ~= "table" then
        return false, "pack_must_be_table"
    end
    local owner = tostring(pack.owner or "core")
    local opts = { owner = owner, replace = pack.replace == true }
    local registered = 0
    local errors = 0
    if type(pack.entries) == "table" then
        local keys = PC_Util.sortedKeys(pack.entries, nil, PC_Util.compareMixedAsc)
        for i = 1, #keys do
            local k = keys[i]
            local ok = self:Register(k, pack.entries[k], opts)
            if ok then registered = registered + 1 else errors = errors + 1 end
        end
    end
    if type(pack.items) == "table" then
        for i = 1, #pack.items do
            local item = pack.items[i]
            local id = type(item) == "table" and item.id or nil
            local ok = self:Register(id, item, opts)
            if ok then registered = registered + 1 else errors = errors + 1 end
        end
    end
    return errors == 0, registered, errors
end

function RegistryMT:Extend(id, patch, opts)
    opts = type(opts) == "table" and opts or {}
    local key = tostring(id or "")
    local owner = tostring(opts.owner or "addon")
    if key == "" or type(patch) ~= "table" then
        return self:_recordReject(key, owner, "invalid_extension")
    end
    self._extSeq = self._extSeq + 1
    local ext = {
        patch = patch,
        owner = owner,
        priority = tonumber(opts.priority) or 0,
        seq = self._extSeq,
    }
    local existing = self._entries[key]
    if existing ~= nil then
        self:_applyExtension(key, existing, ext)
        self._dirty = true
        return true, "applied"
    end
    local queue = self._pendingExtensions[key]
    if not queue then
        queue = {}
        self._pendingExtensions[key] = queue
    end
    queue[#queue + 1] = ext
    return true, "queued"
end

function RegistryMT:Unregister(id)
    local key = tostring(id or "")
    if self._entries[key] == nil then return false end
    self._entries[key] = nil
    self._dirty = true
    return true
end

function RegistryMT:Get(id)
    if id == nil then return nil end
    return self._entries[tostring(id)]
end

function RegistryMT:GetOrFallback(id, fallbackId)
    local found = self:Get(id)
    if found ~= nil then return found, false end
    if fallbackId ~= nil then
        return self:Get(fallbackId), true
    end
    return nil, true
end

function RegistryMT:Has(id)
    return self:Get(id) ~= nil
end

function RegistryMT:Count()
    if self._dirty then self:_compile() end
    return self._count
end

function RegistryMT:List()
    if self._dirty then self:_compile() end
    return self._sortedList
end

function RegistryMT:Ids()
    if self._dirty then self:_compile() end
    return self._sortedIds
end

function RegistryMT:ByIndex(indexName, key)
    if self._dirty then self:_compile() end
    local buckets = self._compiledIndexes[tostring(indexName or "")]
    if not buckets or key == nil then return EMPTY_LIST end
    return buckets[tostring(key)] or EMPTY_LIST
end

function RegistryMT:IndexMap(indexName)
    if self._dirty then self:_compile() end
    return self._compiledIndexes[tostring(indexName or "")] or EMPTY_LIST
end

function RegistryMT:CallSafe(id, fnOrMethod, ...)
    local key = tostring(id or "")
    local entry = self:Get(key)
    if not entry then return false, "entry_not_found" end
    local fn = type(fnOrMethod) == "function" and fnOrMethod or entry[fnOrMethod]
    if type(fn) ~= "function" then return false, "callback_not_function" end
    return PC_Util.safeBoundary("registry:" .. self.name .. ":" .. key, fn, ...)
end

function RegistryMT:Audit()
    if self._dirty then self:_compile() end
    local pending = {}
    for k, q in pairs(self._pendingExtensions) do
        pending[k] = #q
    end
    return {
        name = self.name,
        count = self._count,
        owners = PC_Util.shallowCopy(self._owners),
        pendingExtensions = pending,
        rejected = self._audit.rejected,
        replaced = self._audit.replaced,
    }
end

function RegistryMT:ResetForTests()
    self._entries = {}
    self._pendingExtensions = {}
    self._owners = {}
    self._extSeq = 0
    self._sortedList = {}
    self._sortedIds = {}
    self._compiledIndexes = {}
    self._count = 0
    self._dirty = false
    self._audit = { rejected = {}, replaced = {} }
    return true
end

function RegistryAPI.New(name, options)
    options = type(options) == "table" and options or {}
    local key = tostring(name or "unnamed")
    local orderSpec = options.orderBy or "id_asc"
    local comparator = type(orderSpec) == "function"
        and orderSpec
        or ORDER_COMPARATORS[orderSpec]
        or compareByIdAsc
    local reg = setmetatable({
        name = key,
        _onDuplicate = options.onDuplicate or "reject",
        _validate = options.validate,
        _normalize = options.normalize,
        _merge = options.merge,
        _mergeExtension = options.mergeExtension,
        _comparator = comparator,
        _indexSpecs = type(options.indexes) == "table" and options.indexes or {},
        _entries = {},
        _pendingExtensions = {},
        _owners = {},
        _extSeq = 0,
        _sortedList = {},
        _sortedIds = {},
        _compiledIndexes = {},
        _count = 0,
        _dirty = false,
        _audit = { rejected = {}, replaced = {} },
    }, RegistryMT)
    RegistryAPI._catalog[key] = reg
    return reg
end

function RegistryAPI.GetOrCreate(name, options)
    local key = tostring(name or "unnamed")
    local existing = RegistryAPI._catalog[key]
    if existing ~= nil then return existing end
    return RegistryAPI.New(key, options)
end

function RegistryAPI.Get(name)
    return RegistryAPI._catalog[tostring(name or "")]
end

function RegistryAPI.All()
    return RegistryAPI._catalog
end

function RegistryAPI.AuditAll()
    local out = {}
    local names = PC_Util.sortedKeys(RegistryAPI._catalog, nil, PC_Util.compareMixedAsc)
    for i = 1, #names do
        out[names[i]] = RegistryAPI._catalog[names[i]]:Audit()
    end
    return out
end

return RegistryAPI
