-- PsychopatzSemanticParser_Cache: bounded parse cache & pragmatic annotator registry.
-- Pure Lua 5.1 / Kahlua2-safe; PC_Util.sort with static comparator.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local RingCache = require "PsychopatzCore/Collections/PC_RingCache"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local Parser = Semantics.Parser or {}
Semantics.Parser = Parser
local Internal = Parser.Internal or {}
Parser.Internal = Internal

local PARSE_CACHE_MAX = 64
local parseCacheRing = RingCache.NewMap(PARSE_CACHE_MAX)
local parseCacheRev = -1

-- Bounded session/table-revision cache for capabilitiesSig (avoids per-turn pairs + sort).
local CAPS_SIG_MAX = 32
local capsSigRing = RingCache.NewMap(CAPS_SIG_MAX)
local capsSortScratch = {}

local function clearParseCache(rev)
    parseCacheRing:Clear()
    capsSigRing:Clear()
    parseCacheRev = rev
end

function Internal.SyncParseCacheRev(rev)
    if parseCacheRev ~= rev then clearParseCache(rev) end
end

local function participantCacheSig(participants)
    if type(participants) ~= "table" or #participants == 0 then return "" end
    if #participants > 8 then return nil end
    local parts = {}
    for i = 1, #participants do
        local p = participants[i]
        if type(p) ~= "table" then return nil end
        parts[#parts + 1] = tostring(p.id or p.npcID or "") .. ":"
            .. tostring(p.fullName or p.name or p.firstName or "")
    end
    return "|p=" .. table.concat(parts, ",")
end

local function needsCoreferenceKey(raw)
    local low = string.lower(raw)
    if string.find(low, "%f[%a]he%f[%A]")
        or string.find(low, "%f[%a]she%f[%A]")
        or string.find(low, "%f[%a]him%f[%A]")
        or string.find(low, "%f[%a]her%f[%A]")
        or string.find(low, "%f[%a]they%f[%A]")
        or string.find(low, "%f[%a]his%f[%A]")
        or string.find(low, "%f[%a]hers%f[%A]")
        or string.find(low, "%f[%a]them%f[%A]")
        or string.find(low, "not him", 1, true)
        or string.find(low, "not her", 1, true)
        or string.find(low, "not you", 1, true)
        or string.find(low, "no, you", 1, true)
        or string.find(low, "no you", 1, true)
    then
        return true
    end
    return false
end

local function capabilitiesSig(caps)
    if type(caps) ~= "table" then return "" end
    local rev = caps._capRevision or caps._rev or caps.revision
    local cached = capsSigRing:Get(caps)
    if type(cached) == "table" and cached.rev == rev then
        -- Fast validation for small unversioned tables: check count & first-changed flag only when rev is nil.
        if rev ~= nil then return cached.sig end
        local n = 0
        local unchanged = true
        for k, v in pairs(caps) do
            if v == true then
                n = n + 1
                if cached.set[k] ~= true then unchanged = false; break end
            end
        end
        if unchanged and n == cached.count then return cached.sig end
    end
    for i = #capsSortScratch, 1, -1 do capsSortScratch[i] = nil end
    local set = {}
    local n = 0
    for k, v in pairs(caps) do
        if v == true then
            n = n + 1
            capsSortScratch[n] = tostring(k)
            set[k] = true
        end
    end
    local sig = ""
    if n > 0 then
        PC_Util.sort(capsSortScratch)
        sig = "|c=" .. table.concat(capsSortScratch, ",")
    end
    capsSigRing:Put(caps, { rev = rev, count = n, set = set, sig = sig })
    return sig
end

local function dialogueStateSig(ds)
    if type(ds) ~= "table" then return "" end
    return "|d=" .. (ds.inCombat == true and "1" or "0")
        .. ":" .. tostring(ds.recentBeatType or "")
        .. ":" .. tostring(ds.actorRole or "")
        .. ":" .. (ds.npcInjured == true and "1" or "0")
        .. ":" .. tostring(ds.channelMedium or "")
end

function Internal.ParseCacheKey(text, options, limit)
    if options.bypassCache == true
        or options._clauseCorePass == true
        or options._socialLeadPass == true
        or options._rerankerCompoundPass == true
    then
        return nil
    end
    local raw = tostring(text or "")
    if #raw > 256 then return nil end
    -- Never cache short elliptical queries or context-sensitive follow-up windows.
    if options.context ~= nil then
        local ctx = options.context
        if #raw < 10 and (string.find(raw, "?", 1, true) ~= nil or not string.find(raw, " ", 1, true)) then
            return nil
        end
        if type(ctx) == "table" and (ctx.pendingQuestion ~= nil or ctx.activeFollowUp ~= nil) then
            return nil
        end
    end
    local pSig = participantCacheSig(options.groupParticipants)
    if pSig == nil then return nil end
    local wmSig = ""
    if options.workingMemory ~= nil and needsCoreferenceKey(raw) then
        local wm = options.workingMemory
        local lastActor = type(wm) == "table" and wm.lastActorName or nil
        wmSig = "|wm=" .. tostring(lastActor or "")
    end
    return raw .. "|" .. tostring(limit)
        .. "|" .. (options.enableFuzzy == false and "0" or "1")
        .. "|" .. (options.enableSurfaceRecovery == false and "0" or "1")
        .. "|" .. (options.enableVerbFrames == false and "0" or "1")
        .. "|" .. (options.enableClausePreParser == false and "0" or "1")
        .. "|" .. (options.negated == true and "1" or "0")
        .. capabilitiesSig(options.capabilities)
        .. dialogueStateSig(options.dialogueState)
        .. pSig .. wmSig
end

function Internal.GetCachedParse(key)
    return parseCacheRing:Get(key)
end

function Internal.StoreParseCache(key, value)
    if not key or type(value) ~= "table" then return end
    if type(value.diagnostics) == "table" and value.diagnostics.ellipticalFollowUp == true then
        return
    end
    parseCacheRing:Put(key, value)
end

Parser._annotators = Parser._annotators or {}
Parser._sortedAnnotators = Parser._sortedAnnotators or {}
Parser._annotatorSeq = Parser._annotatorSeq or 0

local function annotatorComparator(a, b)
    if a.priority ~= b.priority then return a.priority > b.priority end
    if a.order ~= b.order then return a.order < b.order end
    return a.id < b.id
end

local function rebuildSortedAnnotators()
    local list = {}
    for _, entry in pairs(Parser._annotators) do
        list[#list + 1] = entry
    end
    PC_Util.sort(list, annotatorComparator)
    Parser._sortedAnnotators = list
end

function Parser.RegisterPragmaticAnnotator(id, fn, opts)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then
        return false, "invalid_annotator"
    end
    local prev = Parser._annotators[id]
    local order = prev and prev.order or (Parser._annotatorSeq + 1)
    if not prev then Parser._annotatorSeq = order end
    opts = type(opts) == "table" and opts or {}
    Parser._annotators[id] = {
        id = id,
        fn = fn,
        priority = tonumber(opts.priority) or 50,
        order = order,
        stripFn = type(opts.stripFn) == "function" and opts.stripFn or nil,
    }
    rebuildSortedAnnotators()
    return true, id
end

function Parser.UnregisterPragmaticAnnotator(id)
    if Parser._annotators[id] == nil then return false end
    Parser._annotators[id] = nil
    rebuildSortedAnnotators()
    return true
end

function Parser.ListPragmaticAnnotators()
    local out = {}
    for i = 1, #Parser._sortedAnnotators do
        local a = Parser._sortedAnnotators[i]
        out[i] = { id = a.id, priority = a.priority }
    end
    return out
end

function Internal.RunPragmaticAnnotators(text, result, options)
    if type(options) == "table" and options._annotatorsApplied == true then return result end
    local list = Parser._sortedAnnotators
    for i = 1, #list do
        local a = list[i]
        local ok, out = PC_Util.safeBoundary("parser.annotator." .. a.id, a.fn, text, result, options)
        if ok and type(out) == "table" then
            result = out
        end
    end
    return result
end

function Internal.TryPreStripWithAnnotators(text)
    local list = Parser._sortedAnnotators
    for i = 1, #list do
        local a = list[i]
        if a.stripFn then
            local ok, stripped, changed = PC_Util.safeBoundary("parser.strip." .. a.id, a.stripFn, text)
            if ok and changed and stripped and stripped ~= "" then
                return stripped, true
            end
        end
    end
    return nil, false
end

function Parser.ResetCache()
    clearParseCache(-1)
    return true
end

return Parser
