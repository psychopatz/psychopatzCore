-- ConvoEngine: hand-written
-- Unified, low-overhead Topic, Branching, and Handler Registry for PsychopatzCore.
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local ConvoEngine = PsychopatzCore.ConvoEngine
local SemanticRegistry = (ConvoEngine.NLU and ConvoEngine.NLU.Registry)
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry"
local DialogueFlow = ConvoEngine.DialogueFlow
    or require "PsychopatzCore/ConvoEngine/DialogueFlow"

local TopicRegistry = ConvoEngine.TopicRegistry or {}
ConvoEngine.TopicRegistry = TopicRegistry
local Internal = TopicRegistry.Internal or {}
TopicRegistry.Internal = Internal

TopicRegistry.VERSION = 1
TopicRegistry.SCHEMA_VERSION = 1
TopicRegistry.MAX_SUGGESTION_CHARS = 48
TopicRegistry.Revision = tonumber(TopicRegistry.Revision) or 0
TopicRegistry.PRIORITY = {
    AMBIENT = 50,
    TOPIC = 90,
    DOMAIN = 100,
    OVERRIDE = 115,
    SCENE = 130,
}

Internal.AllowedSpecKeys = {
    schemaVersion = true, id = true, owner = true, intent = true, speechAct = true,
    topic = true, subject = true, factClass = true, priority = true, branch = true,
    lane = true, sceneLock = true, concept = true, conceptKind = true, patternID = true,
    utterances = true, prefixUtterances = true, keywords = true, suggest = true, choice = true,
    roles = true, excludeRoles = true, modes = true, capabilities = true, patternCapabilities = true,
    gates = true, when = true,
    onBlocked = true, handler = true, pool = true, storyID = true, fallback = true,
    nodes = true, entryNode = true, choiceRepeat = true, knowledgeFacet = true, band = true,
    archetypes = true, factionTypes = true, tags = true, surfaces = true,
    semanticKey = true, salience = true, opensHub = true, parentHub = true,
    autoHideWhenEmpty = true, autoExitWhenEmpty = true,
}

TopicRegistry.BAND_ORDER = {
    urgent = 10,
    identity = 15,
    social = 20,
    action = 30,
    utility = 40,
    farewell = 50,
}

TopicRegistry.Topics = TopicRegistry.Topics or {}
TopicRegistry.ByOwner = TopicRegistry.ByOwner or {}
TopicRegistry.Index = TopicRegistry.Index or {
    topic = {},
    subject = {},
    pattern = {},
    intent = {},
}
TopicRegistry.Bindings = TopicRegistry.Bindings or {}
TopicRegistry.Conflicts = TopicRegistry.Conflicts or {}

function Internal.CleanString(value)
    if type(value) ~= "string" then return nil end
    local s = (value:gsub("^%s+", ""):gsub("%s+$", ""))
    if s == "" then return nil end
    return s
end

local cleanString = Internal.CleanString

function Internal.NormalizeSet(list)
    if type(list) ~= "table" then return nil end
    local set = {}
    local count = 0
    if #list > 0 then
        for i = 1, #list do
            local key = string.lower(tostring(list[i] or ""))
            if key ~= "" and not set[key] then
                set[key] = true
                count = count + 1
            end
        end
    else
        for k, v in pairs(list) do
            if v == true then
                local key = string.lower(tostring(k or ""))
                if key ~= "" then
                    set[key] = true
                    count = count + 1
                end
            end
        end
    end
    return count > 0 and set or nil
end

local normalizeSet = Internal.NormalizeSet

function Internal.NormalizeAlias(raw)
    local semReg = (ConvoEngine.NLU and ConvoEngine.NLU.Registry) or SemanticRegistry
    if semReg and type(semReg.NormalizeAlias) == "function" then
        return semReg.NormalizeAlias(raw)
    end
    return string.lower(cleanString(raw) or "")
end

function Internal.RecordConflict(kind, id, existingOwner, newOwner, detail)
    local entry = {
        kind = tostring(kind or "topic"),
        id = tostring(id or ""),
        existingOwner = tostring(existingOwner or "unknown"),
        newOwner = tostring(newOwner or "unknown"),
        detail = detail,
    }
    if #TopicRegistry.Conflicts < 128 then
        TopicRegistry.Conflicts[#TopicRegistry.Conflicts + 1] = entry
    end
    if print then
        print("[PsychopatzCore][TopicRegistry][WARN] conflict kind=" .. entry.kind
            .. " id=" .. entry.id
            .. " existing=" .. entry.existingOwner
            .. " new=" .. entry.newOwner)
    end
end

function Internal.IndexAdd(bucketName, key, owner, topicID)
    local k = cleanString(key)
    if not k then return end
    local bucket = TopicRegistry.Index[bucketName]
    if not bucket then return end
    local ownerKey = tostring(owner or "__global__")
    bucket[ownerKey] = bucket[ownerKey] or {}
    bucket[ownerKey][k] = topicID
    bucket["__global__"] = bucket["__global__"] or {}
    if not bucket["__global__"][k] then
        bucket["__global__"][k] = topicID
    end
end

local function isEmptyTable(t)
    for _ in pairs(t) do return false end
    return true
end

function Internal.IndexRemoveTopic(record)
    if type(record) ~= "table" then return end
    local id = record.id
    for _, bucket in pairs(TopicRegistry.Index) do
        for ownerKey, map in pairs(bucket) do
            for key, tid in pairs(map) do
                if tid == id then map[key] = nil end
            end
            if isEmptyTable(map) then bucket[ownerKey] = nil end
        end
    end
end

local indexRemoveTopic = Internal.IndexRemoveTopic

function Internal.LookupIndex(bucketName, key, owner)
    if not key or key == "" then return nil end
    local bucket = TopicRegistry.Index[bucketName]
    if not bucket then return nil end
    if owner and bucket[owner] and bucket[owner][key] then
        return TopicRegistry.Topics[bucket[owner][key]]
    end
    if bucket["__global__"] and bucket["__global__"][key] then
        return TopicRegistry.Topics[bucket["__global__"][key]]
    end
    return nil
end

local lookupIndex = Internal.LookupIndex

function Internal.LookupBinding(key, owner)
    if not key or key == "" then return nil end
    if owner and TopicRegistry.Bindings[owner] and TopicRegistry.Bindings[owner][key] then
        return TopicRegistry.Bindings[owner][key]
    end
    if TopicRegistry.Bindings["__global__"] and TopicRegistry.Bindings["__global__"][key] then
        return TopicRegistry.Bindings["__global__"][key]
    end
    return nil
end

local lookupBinding = Internal.LookupBinding

function Internal.ResolveConvoPool(poolID, ctx)
    local dlg = ConvoEngine.Dialogue
    if dlg and type(dlg.HasPool) == "function" and dlg.HasPool(poolID) then
        local text = dlg.Select(poolID, ctx or {})
        if type(text) == "string" and text ~= "" then
            return text
        end
    end
    local catalog = ConvoEngine.ResponseCatalog
    if catalog and type(catalog.Select) == "function" then
        local ok, variant = pcall(catalog.Select, poolID, ctx or {})
        if ok and type(variant) == "table" and type(variant.fallback) == "string" and variant.fallback ~= "" then
            return variant.fallback
        end
    end
    return nil
end

local resolveConvoPool = Internal.ResolveConvoPool

local function resolveContextRoles(ctx)
    local active = {}
    if type(ctx) ~= "table" then return active end
    local function addRole(v)
        local s = string.lower(tostring(v or ""))
        if s ~= "" then active[s] = true end
    end
    addRole(ctx.traderRole)
    addRole(ctx.role)
    addRole(ctx.roleID)
    addRole(ctx.npcType)
    if ctx.hostile == true or (type(ctx.audiences) == "table" and ctx.audiences.hostile == true) then
        active.hostile = true
    end
    if ctx.isTrader == true or active.trader == true then
        active.trader = true
    end
    local rec = type(ctx.npcRecord) == "table" and ctx.npcRecord or nil
    if ctx.isCompanion == true or ctx.isColonist == true or ctx.recruited == true
        or (rec and (rec.recruited == true or rec.colonist == true or rec.isCompanion == true))
    then
        active.colonist = true
        active.companion = true
    end
    if type(ctx.audiences) == "table" then
        for k, v in pairs(ctx.audiences) do
            if v == true then addRole(k) end
        end
    end
    return active
end

local function resolveContextMode(ctx)
    if type(ctx) ~= "table" then return "in_person" end
    local raw = string.lower(tostring(ctx.conversationMode or ctx.mode or ctx.channel or ""))
    if raw ~= "" then return raw end
    if ctx.isRadio == true or ctx.radio == true then return "radio" end
    return "in_person"
end

Internal.ResolveContextRoles = resolveContextRoles
Internal.ResolveContextMode = resolveContextMode

local function matchesTagSet(wantSet, ctx, rec)
    if not wantSet then return true end
    local function checkTable(tbl)
        if type(tbl) ~= "table" then return false end
        if #tbl > 0 then
            for i = 1, #tbl do
                if wantSet[string.lower(tostring(tbl[i] or ""))] then return true end
            end
        else
            for k, v in pairs(tbl) do
                if v == true and wantSet[string.lower(tostring(k or ""))] then return true end
            end
        end
        return false
    end
    if type(ctx) == "table" and checkTable(ctx.tags) then return true end
    if type(rec) == "table" and checkTable(rec.tags) then return true end
    return false
end

local function matchesSingleSet(wantSet, v1, v2, v3, v4)
    if not wantSet then return true end
    if v1 and wantSet[string.lower(tostring(v1))] then return true end
    if v2 and wantSet[string.lower(tostring(v2))] then return true end
    if v3 and wantSet[string.lower(tostring(v3))] then return true end
    if v4 and wantSet[string.lower(tostring(v4))] then return true end
    return false
end

function Internal.EvaluateTopicAccess(record, ctx, options)
    ctx = type(ctx) == "table" and ctx or {}
    local rec = type(ctx.npcRecord) == "table" and ctx.npcRecord or nil
    if record.roles or record.excludeRoles then
        local activeRoles = resolveContextRoles(ctx)
        if record.roles then
            local matched = false
            for wantRole, _ in pairs(record.roles) do
                if activeRoles[wantRole] == true then
                    matched = true
                    break
                end
            end
            if not matched then
                return false, "role_blocked"
            end
        end
        if record.excludeRoles then
            for blockedRole, _ in pairs(record.excludeRoles) do
                if activeRoles[blockedRole] == true then
                    return false, "role_excluded"
                end
            end
        end
    end
    if record.archetypes then
        if not matchesSingleSet(record.archetypes, ctx.archetype, ctx.archetypeID, ctx.npcArchetype, rec and rec.archetype) then
            return false, "archetype_blocked"
        end
    end
    if record.factionTypes then
        if not matchesSingleSet(record.factionTypes, ctx.factionType, ctx.factionKind, ctx.factionID, rec and rec.factionType) then
            return false, "faction_type_blocked"
        end
    end
    if record.tags then
        if not matchesTagSet(record.tags, ctx, rec) then
            return false, "tag_blocked"
        end
    end
    if record.modes then
        local mode = resolveContextMode(ctx)
        if not record.modes[mode] then
            return false, "mode_blocked"
        end
    end
    if record.capabilities then
        local caps = type(ctx.capabilities) == "table" and ctx.capabilities or {}
        for capID, _ in pairs(record.capabilities) do
            if caps[capID] ~= true then
                return false, "capability_missing:" .. tostring(capID)
            end
        end
    end
    local flow = ConvoEngine.DialogueFlow or DialogueFlow
    if record.gates and flow and type(flow.EvaluateGates) == "function" then
        local ok, reason = flow.EvaluateGates(record.gates, ctx)
        if not ok then
            return false, reason or "gate_blocked"
        end
    end
    if type(record.when) == "function" then
        local ok, passed, reason = pcall(record.when, ctx, options)
        if not ok or not passed then
            return false, (ok and reason) or "when_blocked"
        end
    end
    return true
end

function Internal.RunHandler(record, ctx, ir, isFallback)
    if type(record.handler) == "function" then
        local ok, result = pcall(record.handler, ctx, ir)
        if not ok then
            if print then
                print("[PsychopatzCore][TopicRegistry][ERROR] handler_failed owner="
                    .. tostring(record.owner or "core") .. " id="
                    .. tostring(record.id) .. " err=" .. tostring(result))
            end
            return { text = "Give me a second - let's talk about something else.", branch = "TOPIC_HANDLER_ERROR" }
        end
        if type(result) == "string" then
            return {
                text = result,
                branch = record.branch or (isFallback and ("BLOCKED_" .. tostring(record.id)) or string.upper(tostring(record.topic or record.id))),
            }
        elseif type(result) == "table" then
            result.branch = result.branch or record.branch or string.upper(tostring(record.topic or record.id))
            return result
        end
        return nil
    end
    if type(record.storyID) == "string" and record.storyID ~= "" then
        local Stories = ConvoEngine.DialogueStories
        if not Stories then
            local okS, modS = pcall(require, "PsychopatzCore/ConvoEngine/DialogueStories")
            if okS and type(modS) == "table" then Stories = modS end
        end
        if Stories and type(Stories.Open) == "function" then
            local opened = Stories.Open(record.storyID, ctx)
            if opened then
                if type(ctx) == "table" then
                    ctx.activeStoryID = record.storyID
                    ctx.activeStoryChoices = opened.choices
                end
                return {
                    text = opened.opening,
                    storyID = record.storyID,
                    storySession = opened,
                    choices = opened.choices,
                    branch = record.branch or string.upper(tostring(record.topic or record.id)),
                }
            end
        end
    end
    if type(record.pool) == "string" and record.pool ~= "" then
        local line = resolveConvoPool(record.pool, ctx)
        if line then
            return {
                text = line,
                branch = record.branch or string.upper(tostring(record.topic or record.id)),
            }
        end
    end
    if type(record.fallback) == "string" and record.fallback ~= "" then
        return {
            text = record.fallback,
            branch = record.branch or string.upper(tostring(record.topic or record.id)),
        }
    end
    return nil
end

function TopicRegistry.BindHandler(key, binding)
    key = cleanString(key)
    if not key or type(binding) ~= "table" then return false, "invalid_binding" end
    local owner = tostring(binding.owner or "__global__")
    TopicRegistry.Bindings[owner] = TopicRegistry.Bindings[owner] or {}
    TopicRegistry.Bindings[owner][key] = {
        key = key,
        owner = owner,
        branch = cleanString(binding.branch),
        roles = normalizeSet(binding.roles),
        modes = normalizeSet(binding.modes),
        capabilities = normalizeSet(binding.capabilities),
        gates = type(binding.gates) == "table" and binding.gates or nil,
        onBlocked = binding.onBlocked,
        handler = type(binding.handler) == "function" and binding.handler or nil,
        pool = cleanString(binding.pool),
        storyID = cleanString(binding.storyID),
        fallback = type(binding.fallback) == "string" and binding.fallback or nil,
    }
    return true, TopicRegistry.Bindings[owner][key]
end

function TopicRegistry.Get(id)
    return TopicRegistry.Topics[tostring(id or "")]
end

function TopicRegistry.Resolve(ir, options)
    if type(ir) ~= "table" then return nil end
    options = type(options) == "table" and options or {}
    local owner = cleanString(options.owner)
    local pat = ir.provenance and cleanString(ir.provenance.pattern) or nil
    local topic = cleanString(ir.topic)
    local factClass = cleanString(ir.factClass)
    local subject = cleanString(ir.subject)
    local intent = cleanString(ir.intent)

    local hit = (pat and lookupIndex("pattern", pat, owner))
        or (topic and lookupIndex("topic", topic, owner))
        or (factClass and lookupIndex("topic", factClass, owner))
        or (subject and lookupIndex("subject", subject, owner))
    if hit then return hit, false end

    local bound = (pat and lookupBinding(pat, owner))
        or (factClass and lookupBinding(factClass, owner))
        or (topic and lookupBinding(topic, owner))
        or (subject and lookupBinding(subject, owner))
        or (intent and lookupBinding(intent, owner))
    if bound then return bound, true end

    return nil
end

function TopicRegistry.UnregisterByOwner(owner)
    owner = tostring(owner or "")
    if owner == "" then return false, "owner_required" end
    local removed = 0
    local owned = TopicRegistry.ByOwner[owner]
    if type(owned) == "table" then
        for id, record in pairs(owned) do
            indexRemoveTopic(record)
            TopicRegistry.Topics[id] = nil
            removed = removed + 1
        end
        TopicRegistry.ByOwner[owner] = nil
    end
    TopicRegistry.Bindings[owner] = nil
    local semReg = (ConvoEngine.NLU and ConvoEngine.NLU.Registry) or SemanticRegistry
    if semReg and type(semReg.UnregisterByOwner) == "function" then
        semReg.UnregisterByOwner(owner)
    end
    return true, removed
end

local _u = PC_Util
require "PsychopatzCore/ConvoEngine/TopicRegistry_Register"
require "PsychopatzCore/ConvoEngine/TopicRegistry_Dispatch"
require "PsychopatzCore/ConvoEngine/TopicRegistry_Shortcuts"
require "PsychopatzCore/ConvoEngine/TopicRegistry_Audit"

return TopicRegistry
