-- ConvoEngine: hand-written
-- Unified, low-overhead Topic, Branching, and Handler Registry for PsychopatzCore.
--
-- Modders register a topic ONCE as a compact Lua table (zero DSL parsing overhead):
--   • Wires normalized concepts & patterns into SemanticRegistry (additive, no clobber)
--   • Shares Core concepts via BindHandler() (zero duplicated weather/identity/greeting aliases)
--   • Builds UI choices with spoken `utterance` populated (auto-feeds autocomplete/autocorrect)
--   • Dispatches typed input in O(1) with role/mode/capability/DialogueFlow gate checks
--   • Supports declarative multi-turn `nodes` branching and `onBlocked` fallbacks
--   • Exposes AuditConflicts() to dynamically detect collisions, dead topics, and dangling refs
--
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local function compareByOrderThenId(a, b)
    if (a.order or 50) ~= (b.order or 50) then
        return (a.order or 50) < (b.order or 50)
    end
    return tostring(a.id) < tostring(b.id)
end
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local ConvoEngine = PsychopatzCore.ConvoEngine
local SemanticRegistry = (ConvoEngine.NLU and ConvoEngine.NLU.Registry)
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry"
local DialogueFlow = ConvoEngine.DialogueFlow
    or require "PsychopatzCore/ConvoEngine/DialogueFlow"

local TopicRegistry = ConvoEngine.TopicRegistry or {}
ConvoEngine.TopicRegistry = TopicRegistry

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

local ALLOWED_SPEC_KEYS = {
    schemaVersion = true, id = true, owner = true, intent = true, speechAct = true,
    topic = true, subject = true, factClass = true, priority = true, branch = true,
    lane = true, sceneLock = true, concept = true, conceptKind = true, patternID = true,
    utterances = true, keywords = true, suggest = true, choice = true, roles = true,
    modes = true, capabilities = true, patternCapabilities = true, gates = true, when = true,
    onBlocked = true, handler = true, pool = true, storyID = true, fallback = true,
    nodes = true, entryNode = true,
}

local function cleanString(value)
    if type(value) ~= "string" then return nil end
    local s = (value:gsub("^%s+", ""):gsub("%s+$", ""))
    if s == "" then return nil end
    return s
end

local function validateSpec(spec)
    local id = type(spec) == "table" and tostring(spec.id or "<missing>") or "<non-table>"
    local owner = type(spec) == "table" and tostring(spec.owner or "core") or "unknown"
    local function fail(reason)
        if print then
            print("[PsychopatzCore][TopicRegistry][ERROR] register_failed owner=" .. owner
                .. " id=" .. id .. " reason=" .. tostring(reason))
        end
        return false, reason
    end
    if type(spec) ~= "table" then return fail("topic_spec_required") end
    if not cleanString(spec.id) then return fail("topic_id_required") end
    if spec.utterances ~= nil and type(spec.utterances) ~= "table" then
        return fail("topic_utterances_must_be_table")
    end
    if spec.keywords ~= nil and type(spec.keywords) ~= "table" then
        return fail("topic_keywords_must_be_table")
    end
    if spec.handler ~= nil and type(spec.handler) ~= "function" then
        return fail("topic_handler_must_be_function")
    end
    if spec.when ~= nil and type(spec.when) ~= "function" then
        return fail("topic_when_must_be_function")
    end
    if spec.choice ~= nil and type(spec.choice) ~= "table" then
        return fail("topic_choice_must_be_table")
    end
    if spec.nodes ~= nil and type(spec.nodes) ~= "table" then
        return fail("topic_nodes_must_be_table")
    end
    for key in pairs(spec) do
        if not ALLOWED_SPEC_KEYS[key] then
            if print then
                print("[PsychopatzCore][TopicRegistry][WARN] unknown_spec_key owner=" .. owner
                    .. " id=" .. id .. " key=" .. tostring(key))
            end
        end
    end
    return true
end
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

local function normalizeSet(list)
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

local function normalizeAlias(raw)
    if type(SemanticRegistry.NormalizeAlias) == "function" then
        return SemanticRegistry.NormalizeAlias(raw)
    end
    return string.lower(cleanString(raw) or "")
end

local function recordConflict(kind, id, existingOwner, newOwner, detail)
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

local function indexAdd(bucketName, key, owner, topicID)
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

local function indexRemoveTopic(record)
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

local function resolveConvoPool(poolID, ctx)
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

local function evaluateTopicAccess(record, ctx, options)
    ctx = type(ctx) == "table" and ctx or {}
    if record.roles then
        local role = string.lower(tostring(ctx.traderRole or ctx.role or ""))
        if not record.roles[role] then
            return false, "role_blocked"
        end
    end
    if record.modes then
        local mode = string.lower(tostring(ctx.conversationMode or ctx.mode or ""))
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
    if record.gates and DialogueFlow and type(DialogueFlow.EvaluateGates) == "function" then
        local ok, reason = DialogueFlow.EvaluateGates(record.gates, ctx)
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

local function runHandler(record, ctx, ir, isFallback)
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

function TopicRegistry.Register(spec)
    local valid, validErr = validateSpec(spec)
    if not valid then return false, validErr end
    local id = cleanString(spec.id)
    local owner = tostring(spec.owner or "core")

    local existing = TopicRegistry.Topics[id]
    if existing then
        if tostring(existing.owner or "") ~= owner then
            recordConflict("topic", id, existing.owner, owner)
        end
        indexRemoveTopic(existing)
    end

    local intent = cleanString(spec.intent) or "QUESTION"
    local speechAct = cleanString(spec.speechAct) or intent
    local topic = cleanString(spec.topic) or id
    local subject = cleanString(spec.subject)
    local factClass = cleanString(spec.factClass)
    local priority = tonumber(spec.priority) or 95
    local conceptID = cleanString(spec.concept)
    local patternID = cleanString(spec.patternID)
    local lane = (spec.lane == "scene" or spec.lane == "beat") and spec.lane or "interactive"

    local normalizedUtterances = {}
    local rawUtterances = type(spec.utterances) == "table" and spec.utterances or {}
    local seenUtt = {}
    for i = 1, #rawUtterances do
        local norm = normalizeAlias(rawUtterances[i])
        if norm ~= "" and not seenUtt[norm] then
            seenUtt[norm] = true
            normalizedUtterances[#normalizedUtterances + 1] = norm
        end
    end

    local registeredConceptID = conceptID
    local registeredPatternID = patternID
    if #normalizedUtterances > 0 and SemanticRegistry then
        if conceptID then
            SemanticRegistry.ExtendConcept(conceptID, normalizedUtterances, owner, {
                priority = priority,
                kind = spec.conceptKind or "intent",
            })
        else
            registeredConceptID = "concept.topic." .. id
            SemanticRegistry.RegisterConcept({
                id = registeredConceptID,
                aliases = normalizedUtterances,
                priority = priority,
                kind = spec.conceptKind or "intent",
                owner = owner,
            })
        end
        if not registeredPatternID then
            registeredPatternID = "pattern.topic." .. id
        end
        SemanticRegistry.RegisterPattern({
            id = registeredPatternID,
            owner = owner,
            priority = priority,
            capabilitiesRequired = type(spec.patternCapabilities) == "table" and spec.patternCapabilities or nil,
            match = { { concept = registeredConceptID } },
            emit = {
                intent = intent,
                speechAct = speechAct,
                topic = topic,
                subject = subject,
                factClass = factClass,
            },
        })
    end

    local choiceSpec = nil
    if type(spec.choice) == "table" then
        choiceSpec = {}
        for k, v in pairs(spec.choice) do choiceSpec[k] = v end
        choiceSpec.id = cleanString(choiceSpec.id) or id
        choiceSpec.utterance = cleanString(choiceSpec.utterance)
            or cleanString(rawUtterances[1])
            or cleanString(choiceSpec.label)
            or cleanString(choiceSpec.text)
        choiceSpec.text = cleanString(choiceSpec.text) or cleanString(choiceSpec.label) or choiceSpec.utterance
        choiceSpec.label = cleanString(choiceSpec.label) or choiceSpec.text
        choiceSpec.order = tonumber(choiceSpec.order) or 50
    end

    local keywords = {}
    if type(spec.keywords) == "table" then
        local seenKw = {}
        for i = 1, #spec.keywords do
            local kw = string.lower(cleanString(spec.keywords[i]) or "")
            if kw ~= "" and not seenKw[kw] then
                seenKw[kw] = true
                keywords[#keywords + 1] = kw
            end
        end
    end

    local suggestPhrase = (choiceSpec and choiceSpec.utterance) or cleanString(rawUtterances[1])

    local record = {
        schemaVersion = tonumber(spec.schemaVersion) or TopicRegistry.SCHEMA_VERSION,
        id = id,
        owner = owner,
        intent = intent,
        speechAct = speechAct,
        topic = topic,
        subject = subject,
        factClass = factClass,
        priority = priority,
        branch = cleanString(spec.branch),
        lane = lane,
        sceneLock = spec.sceneLock,
        conceptID = registeredConceptID,
        patternID = registeredPatternID,
        utterances = normalizedUtterances,
        rawUtterances = rawUtterances,
        keywords = keywords,
        suggest = spec.suggest ~= false,
        suggestPhrase = suggestPhrase,
        choice = choiceSpec,
        roles = normalizeSet(spec.roles),
        modes = normalizeSet(spec.modes),
        capabilities = normalizeSet(spec.capabilities),
        gates = type(spec.gates) == "table" and spec.gates or nil,
        when = type(spec.when) == "function" and spec.when or nil,
        onBlocked = spec.onBlocked,
        handler = type(spec.handler) == "function" and spec.handler or nil,
        pool = cleanString(spec.pool),
        storyID = cleanString(spec.storyID),
        fallback = type(spec.fallback) == "string" and spec.fallback or nil,
        nodes = type(spec.nodes) == "table" and spec.nodes or nil,
        entryNode = cleanString(spec.entryNode),
    }

    TopicRegistry.Topics[id] = record
    TopicRegistry.ByOwner[owner] = TopicRegistry.ByOwner[owner] or {}
    TopicRegistry.ByOwner[owner][id] = record

    indexAdd("topic", topic, owner, id)
    if subject then indexAdd("subject", subject, owner, id) end
    if registeredPatternID then indexAdd("pattern", registeredPatternID, owner, id) end
    if factClass then indexAdd("topic", factClass, owner, id) end
    TopicRegistry.Revision = (tonumber(TopicRegistry.Revision) or 0) + 1

    return true, record
end

-- Binds a domain-specific handler onto an existing Core or shared topic/subject/intent
-- key WITHOUT duplicating any concept or alias list.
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

local function lookupIndex(bucketName, key, owner)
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

local function lookupBinding(key, owner)
    if not key or key == "" then return nil end
    if owner and TopicRegistry.Bindings[owner] and TopicRegistry.Bindings[owner][key] then
        return TopicRegistry.Bindings[owner][key]
    end
    if TopicRegistry.Bindings["__global__"] and TopicRegistry.Bindings["__global__"][key] then
        return TopicRegistry.Bindings["__global__"][key]
    end
    return nil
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

    -- 1. Most specific: exact registered pattern/topic/factClass owned by caller
    local hit = (pat and lookupIndex("pattern", pat, owner))
        or (topic and lookupIndex("topic", topic, owner))
        or (factClass and lookupIndex("topic", factClass, owner))
        or (subject and lookupIndex("subject", subject, owner))
    if hit then return hit, false end

    -- 2. Domain handler bindings on shared Core topics (zero concept duplication!)
    local bound = (pat and lookupBinding(pat, owner))
        or (factClass and lookupBinding(factClass, owner))
        or (topic and lookupBinding(topic, owner))
        or (subject and lookupBinding(subject, owner))
        or (intent and lookupBinding(intent, owner))
    if bound then return bound, true end

    return nil
end

local function dispatchBlocked(record, ctx, ir, reason, owner)
    local fallbackRef = record.onBlocked
    if type(fallbackRef) == "function" then
        local ok, result = pcall(fallbackRef, ctx, ir, reason)
        if ok and result ~= nil then
            return type(result) == "string" and { text = result, branch = "BLOCKED_" .. tostring(record.id or record.key) } or result
        end
        return nil
    end
    if type(fallbackRef) == "string" and fallbackRef ~= "" then
        local target = TopicRegistry.Topics[fallbackRef] or lookupBinding(fallbackRef, owner)
        if target then
            return runHandler(target, ctx, ir, true)
        end
    end
    return nil
end

local function getSceneLock()
    if ConvoEngine.SceneLock and type(ConvoEngine.SceneLock.Acquire) == "function" then
        return ConvoEngine.SceneLock
    end
    local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/SceneLock")
    return (ok and type(mod) == "table") and mod or nil
end

local function manageSceneLock(record, ctx, result)
    if not record or (record.lane ~= "scene" and not record.sceneLock) then return end
    local lock = getSceneLock()
    if not lock then return end
    local lockOpts = type(record.sceneLock) == "table" and record.sceneLock or {}
    local actorID = ctx and (ctx.actorID or ctx.npcID)
    local sceneKey = tostring(lockOpts.sceneKey or (tostring(record.id) .. ":" .. tostring(actorID or "scene")))
    if type(result) == "table" and result.close == true then
        lock.Release(sceneKey)
    elseif actorID and tostring(actorID) ~= "" then
        local actors = type(ctx.sceneActorIDs) == "table" and ctx.sceneActorIDs or { tostring(actorID) }
        lock.Acquire(sceneKey, actors, {
            ownerFamily = tostring(lockOpts.ownerFamily or record.owner or "topic"),
            ownerTopic = tostring(record.topic or record.id),
            minPriority = tonumber(lockOpts.minPriority) or 90,
            ttlMs = tonumber(lockOpts.ttlMs) or 20000,
            now = tonumber(ctx.now) or 0,
        })
    end
end

local function matchNodeChoice(choice, normInput)
    if type(choice) ~= "table" or normInput == "" then return false end
    local candidates = {}
    if type(choice.utterance) == "string" then candidates[#candidates + 1] = choice.utterance end
    if type(choice.text) == "string" then candidates[#candidates + 1] = choice.text end
    if type(choice.aliases) == "table" then
        for i = 1, #choice.aliases do candidates[#candidates + 1] = choice.aliases[i] end
    end
    for i = 1, #candidates do
        local cand = normalizeAlias(candidates[i])
        if cand ~= "" and (normInput == cand or string.find(normInput, cand, 1, true) ~= nil) then
            return true
        end
    end
    return false
end

local function dispatchActiveNode(ctx, ir)
    if type(ctx) ~= "table" or not ctx.activeTopic or not ctx.activeNode then return nil end
    local record = TopicRegistry.Topics[tostring(ctx.activeTopic)]
    if not record or type(record.nodes) ~= "table" then return nil end
    local node = record.nodes[tostring(ctx.activeNode)]
    if not node or type(node.choices) ~= "table" then return nil end

    local normInput = normalizeAlias(tostring(ir and (ir.rawText or ir.normalizedText) or ""))
    if normInput == "" then return nil end

    for i = 1, #node.choices do
        local ch = node.choices[i]
        if matchNodeChoice(ch, normInput) then
            if ch.gates and DialogueFlow and type(DialogueFlow.EvaluateGates) == "function" then
                local ok = DialogueFlow.EvaluateGates(ch.gates, ctx)
                if not ok then
                    return dispatchBlocked({
                        id = tostring(record.id) .. ":" .. tostring(ch.id or i),
                        onBlocked = ch.onBlocked or record.onBlocked,
                    }, ctx, ir, "choice_gate_blocked", record.owner)
                end
            end
            local res = nil
            if type(ch.handler) == "function" then
                local ok, out = pcall(ch.handler, ctx, ir)
                if ok then
                    res = type(out) == "string" and { text = out } or out
                end
            elseif type(ch.pool) == "string" and ch.pool ~= "" then
                local line = resolveConvoPool(ch.pool, ctx)
                if line then res = { text = line } end
            elseif type(ch.fallback) == "string" and ch.fallback ~= "" then
                res = { text = ch.fallback }
            end
            res = type(res) == "table" and res or {}
            res.topicID = record.id
            res.branch = res.branch or (tostring(record.id) .. ":" .. tostring(ch.id or i))
            if ch.next then
                res.nextNode = ch.next
                ctx.activeNode = ch.next
            else
                res.close = (ch.close == true) or (res.close == true)
                if res.close then
                    ctx.activeTopic = nil
                    ctx.activeNode = nil
                end
            end
            manageSceneLock(record, ctx, res)
            return res
        end
    end
    return nil
end

-- Dispatches a parsed Semantic IR against registered topics and bindings in O(1).
-- Checks active multi-turn node choices FIRST, then global topics/bindings.
-- Handles role/mode/capability/DialogueFlow gates, `onBlocked` fallbacks, and SceneLock.
local function dispatchActiveStory(ctx, ir)
    if type(ctx) ~= "table" or not ctx.activeStoryID or type(ctx.activeStoryChoices) ~= "table" then
        return nil
    end
    local Stories = ConvoEngine.DialogueStories
    if not Stories or type(Stories.ResolveChoice) ~= "function" then return nil end
    local normInput = normalizeAlias(tostring(ir and (ir.rawText or ir.normalizedText) or ""))
    if normInput == "" then return nil end
    for i = 1, #ctx.activeStoryChoices do
        local ch = ctx.activeStoryChoices[i]
        local candList = { ch.label, ch.id }
        if type(ch.say) == "string" then candList[#candList + 1] = ch.say
        elseif type(ch.say) == "table" then
            for si = 1, #ch.say do candList[#candList + 1] = ch.say[si] end
        end
        local matched = false
        for ci = 1, #candList do
            local cand = normalizeAlias(candList[ci])
            if cand ~= "" and (normInput == cand
                or string.find(normInput, cand, 1, true) ~= nil
                or (#normInput >= 4 and string.find(cand, normInput, 1, true) ~= nil))
            then
                matched = true; break
            end
        end
        if matched then
            local step = Stories.ResolveChoice(ctx.activeStoryID, ch, ctx)
            if not step then return nil end
            local actionExecuted, actionDetail = nil, nil
            if step.action and ctx.executeStoryActions ~= false
                and type(Stories.ExecuteAction) == "function"
            then
                local actorID = ctx.actorID or ctx.npcID
                local targetKey = ctx.targetKey or ctx.playerEntityKey or "player:local"
                actionExecuted, actionDetail = Stories.ExecuteAction(step.action, actorID, targetKey, ctx, {
                    storyID = step.storyID,
                    choiceID = step.choiceID,
                    now = ctx.now or ctx.worldAgeHours,
                })
            end
            if step.done or type(step.choices) ~= "table" or #step.choices == 0 then
                ctx.activeStoryID = nil
                ctx.activeStoryChoices = nil
            else
                ctx.activeStoryChoices = step.choices
            end
            return {
                text = step.reply,
                storyID = step.storyID,
                choiceID = step.choiceID,
                playerSay = step.playerSay,
                effects = step.effects,
                action = step.action,
                actionExecuted = actionExecuted,
                actionDetail = actionDetail,
                choices = step.choices,
                done = step.done == true,
                branch = tostring(step.storyID) .. ":" .. tostring(step.choiceID),
            }
        end
    end
    return nil
end

function TopicRegistry.Dispatch(ir, ctx, options)
    options = type(options) == "table" and options or {}
    local owner = cleanString(options.owner)

    local storyRes = dispatchActiveStory(ctx, ir)
    if storyRes ~= nil then return storyRes end

    local nodeRes = dispatchActiveNode(ctx, ir)
    if nodeRes ~= nil then return nodeRes end

    local record = TopicRegistry.Resolve(ir, options)
    if not record then return nil end

    local allowed, reason = evaluateTopicAccess(record, ctx)
    if not allowed then
        return dispatchBlocked(record, ctx, ir, reason, owner)
    end
    local res = runHandler(record, ctx, ir, false)
    if type(res) == "table" then
        if record.entryNode and record.nodes and record.nodes[record.entryNode] then
            res.topicID = record.id
            res.nextNode = res.nextNode or record.entryNode
            if type(ctx) == "table" then
                ctx.activeTopic = record.id
                ctx.activeNode = res.nextNode
            end
        end
        manageSceneLock(record, ctx, res)
    end
    return res
end

-- Builds live UI choices for an owner directly from registered topics,
-- ensuring every button carries a spoken `utterance` for autocomplete parity.
function TopicRegistry.BuildChoices(owner, ctx, options)
    owner = tostring(owner or "")
    options = type(options) == "table" and options or {}
    local map = TopicRegistry.ByOwner[owner]
    if type(map) ~= "table" then return {} end

    local out = {}
    for _, record in pairs(map) do
        local c = record.choice
        if type(c) == "table" then
            local allowed = evaluateTopicAccess(record, ctx, options)
            if allowed and type(c.when) == "function" then
                local okW, passed = pcall(c.when, ctx, options)
                allowed = (okW and passed == true)
            end
            if allowed or options.includeBlocked == true then
                local row = {
                    id = c.id,
                    text = c.text,
                    label = c.label or c.text,
                    utterance = c.utterance,
                    order = c.order,
                    next = c.next,
                    suppressNextPrompt = c.suppressNextPrompt,
                    close = c.close,
                    closeReason = c.closeReason,
                    log = c.log,
                    tooltip = c.tooltip,
                    enabled = c.enabled,
                    variant = c.variant,
                    semantic = c.semantic,
                    semanticRole = c.semanticRole,
                    isFarewell = c.isFarewell,
                    kind = c.kind,
                    storyID = record.storyID,
                    topicID = record.id,
                    owner = owner,
                }
                if type(c.action) == "function" then row.action = c.action end
                if type(c.onHighlightChanged) == "function" then row.onHighlightChanged = c.onHighlightChanged end
                if c.noDefaultResponse ~= true then
                    row.response = function(input)
                        local fakeIR = {
                            rawText = tostring(input or row.utterance or row.text or ""),
                            intent = record.intent,
                            speechAct = record.speechAct,
                            topic = record.topic,
                            subject = record.subject,
                            factClass = record.factClass,
                            provenance = { pattern = record.patternID },
                        }
                        local res = TopicRegistry.Dispatch(fakeIR, ctx, { owner = owner })
                        if type(res) == "table" then return res.text end
                        return res
                    end
                end
                local includeRow = true
                if type(c.resolve) == "function" then
                    local okR, dyn = pcall(c.resolve, ctx, options, record)
                    if not okR or dyn == false then
                        includeRow = false
                    elseif type(dyn) == "table" then
                        for dk, dv in pairs(dyn) do
                            row[dk] = dv
                        end
                    end
                end
                if includeRow then
                    out[#out + 1] = row
                end
            end
        end
    end

    PC_Util.sort(out, compareByOrderThenId)
    return out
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
    if SemanticRegistry and type(SemanticRegistry.UnregisterByOwner) == "function" then
        SemanticRegistry.UnregisterByOwner(owner)
    end
    return true, removed
end

-- Dynamic conflict & integrity audit across SemanticRegistry and TopicRegistry.
-- Checks: equal-priority alias collisions, owner clobbers, dangling onBlocked/next
-- refs, missing onBlocked on gated topics, and optional live parse->dispatch parity.
function TopicRegistry.AuditConflicts(options)
    options = type(options) == "table" and options or {}
    local issues = {}
    local function addIssue(severity, kind, id, detail)
        issues[#issues + 1] = {
            severity = severity,
            kind = kind,
            id = tostring(id or ""),
            detail = tostring(detail or ""),
        }
    end

    -- 1. Cross-mod owner conflicts logged by SemanticRegistry / TopicRegistry
    for _, c in ipairs(SemanticRegistry.Conflicts or {}) do
        addIssue("error", "semantic_owner_conflict", c.id,
            "existing=" .. tostring(c.existingOwner) .. " new=" .. tostring(c.newOwner))
    end
    for _, c in ipairs(TopicRegistry.Conflicts or {}) do
        addIssue("error", "topic_owner_conflict", c.id,
            "existing=" .. tostring(c.existingOwner) .. " new=" .. tostring(c.newOwner))
    end

    -- 2. Equal-priority alias collisions across distinct concepts
    if SemanticRegistry and type(SemanticRegistry.Aliases) == "table" then
        for alias, entries in pairs(SemanticRegistry.Aliases) do
            if type(entries) == "table" and #entries > 1 then
                local bestPri = nil
                local topIDs = {}
                local seen = {}
                for i = 1, #entries do
                    local e = entries[i]
                    local pri = tonumber(e.priority) or 0
                    if bestPri == nil or pri > bestPri then
                        bestPri = pri
                        topIDs = { e.id }
                        seen = { [e.id] = true }
                    elseif pri == bestPri and not seen[e.id] then
                        topIDs[#topIDs + 1] = e.id
                        seen[e.id] = true
                    end
                end
                if #topIDs > 1 then
                    PC_Util.sort(topIDs)
                    addIssue("error", "alias_priority_collision", alias,
                        "pri=" .. tostring(bestPri) .. " concepts=" .. table.concat(topIDs, ","))
                end
            end
        end
    end

    -- 3. Dangling onBlocked / node.next refs + missing onBlocked on gated topics
    for id, rec in pairs(TopicRegistry.Topics) do
        if type(rec.onBlocked) == "string" and rec.onBlocked ~= "" then
            local target = TopicRegistry.Topics[rec.onBlocked] or lookupBinding(rec.onBlocked, rec.owner)
            if not target then
                addIssue("error", "dangling_on_blocked", id, "missing target=" .. rec.onBlocked)
            end
        elseif (rec.roles or rec.capabilities or rec.modes) and options.requireOnBlocked ~= false then
            addIssue("warning", "gated_without_on_blocked", id,
                "owner=" .. tostring(rec.owner) .. " has access gate but no onBlocked fallback")
        end
        if type(rec.nodes) == "table" then
            for nodeID, node in pairs(rec.nodes) do
                if type(node) == "table" and type(node.choices) == "table" then
                    for _, ch in ipairs(node.choices) do
                        if type(ch) == "table" and ch.next and not rec.nodes[ch.next] then
                            addIssue("error", "dangling_node_next", id .. ":" .. tostring(nodeID),
                                "choice=" .. tostring(ch.id) .. " next=" .. tostring(ch.next))
                        end
                    end
                end
            end
        end
    end

    -- 4. Optional live parse -> resolve parity check for every choice-bearing topic
    local parser = options.parser
    if parser and type(parser.Parse) == "function" then
        for id, rec in pairs(TopicRegistry.Topics) do
            if type(rec.choice) == "table" and rec.choice.utterance then
                local utt = rec.choice.utterance
                local ir = parser.Parse(utt, options.parseOptions or { capabilities = {} })
                local resolved = TopicRegistry.Resolve(ir, { owner = rec.owner })
                if not resolved or resolved.id ~= id then
                    addIssue("error", "unreachable_choice_topic", id,
                        "utterance='" .. utt .. "' resolved=" .. tostring(resolved and (resolved.id or resolved.key) or "nil"))
                end
            end
        end
    end

    -- 5. Suggestion hygiene warnings (chip length + duplicate display utterances)
    local seenDisplay = {}
    for id, rec in pairs(TopicRegistry.Topics) do
        if rec.suggest ~= false and rec.suggestPhrase then
            local phrase = rec.suggestPhrase
            if #phrase > TopicRegistry.MAX_SUGGESTION_CHARS then
                addIssue("warning", "suggestion_too_long", id,
                    "len=" .. tostring(#phrase) .. " max=" .. tostring(TopicRegistry.MAX_SUGGESTION_CHARS))
            end
            local normKey = tostring(rec.owner) .. "|" .. normalizeAlias(phrase)
            if seenDisplay[normKey] then
                addIssue("warning", "duplicate_suggestion_utterance", id,
                    "shares '" .. phrase .. "' with " .. tostring(seenDisplay[normKey]))
            else
                seenDisplay[normKey] = id
            end
        end
    end

    local errorCount = 0
    for i = 1, #issues do
        local iss = issues[i]
        if iss.severity == "error" then errorCount = errorCount + 1 end
        if options.log == true and print then
            local tag = iss.severity == "error" and "ERROR" or "WARN"
            print("[PsychopatzCore][TopicRegistry][" .. tag .. "] audit "
                .. iss.kind .. " id=" .. iss.id .. " " .. iss.detail)
        end
    end
    return {
        ok = errorCount == 0,
        errorCount = errorCount,
        warningCount = #issues - errorCount,
        issues = issues,
    }
end

-- Emits a compact diagnostic summary for one owner (or all owners) to console.txt.
function TopicRegistry.LogReport(owner)
    local ownerKey = cleanString(owner)
    local topicCount = 0
    local pool = ownerKey and TopicRegistry.ByOwner[ownerKey] or TopicRegistry.Topics
    if type(pool) == "table" then
        for _ in pairs(pool) do topicCount = topicCount + 1 end
    end
    local audit = TopicRegistry.AuditConflicts({ log = false })
    if print then
        local tag = audit.errorCount > 0 and "ERROR" or "INFO"
        print("[PsychopatzCore][TopicRegistry][" .. tag .. "] report owner="
            .. tostring(ownerKey or "all") .. " topics=" .. tostring(topicCount)
            .. " errors=" .. tostring(audit.errorCount)
            .. " warnings=" .. tostring(audit.warningCount))
        if audit.errorCount > 0 then
            for _, iss in ipairs(audit.issues) do
                if iss.severity == "error" then
                    print("[PsychopatzCore][TopicRegistry][ERROR] " .. iss.kind
                        .. " id=" .. iss.id .. " " .. iss.detail)
                end
            end
        end
    end
    return audit
end

-- Returns clean, role/mode-filtered suggestion rows for autocomplete:
--   1. Active multi-turn node choices (highest priority, kind="node")
--   2. Allowed topic canonical display phrases + keywords (kind="topic")
function TopicRegistry.BuildSuggestions(ctx, options)
    ctx = type(ctx) == "table" and ctx or {}
    options = type(options) == "table" and options or {}
    local ownerFilter = cleanString(options.owner)
    local out = {}
    local seen = {}

    local function push(utterance, kind, keywords, topicID, boost)
        utterance = cleanString(utterance)
        if not utterance then return end
        local key = string.lower(utterance)
        if seen[key] then return end
        seen[key] = true
        out[#out + 1] = {
            utterance = utterance,
            kind = kind,
            keywords = keywords,
            topicID = topicID,
            boost = boost,
        }
    end

    -- 1. Active node choices always win while inside a branching conversation
    if ctx.activeTopic and ctx.activeNode then
        local activeRec = TopicRegistry.Topics[tostring(ctx.activeTopic)]
        local node = activeRec and type(activeRec.nodes) == "table" and activeRec.nodes[tostring(ctx.activeNode)] or nil
        if node and type(node.choices) == "table" then
            for i = 1, #node.choices do
                local ch = node.choices[i]
                if type(ch) == "table" then
                    local ok = true
                    if ch.gates and DialogueFlow and type(DialogueFlow.EvaluateGates) == "function" then
                        ok = DialogueFlow.EvaluateGates(ch.gates, ctx) == true
                    end
                    if ok then
                        push(ch.utterance or ch.text, "node", ch.keywords, activeRec.id, 0.45)
                    end
                end
            end
        end
    end

    -- 2. Allowed registered topics (never leaks locked/internal topics to wrong speaker!)
    local pool = ownerFilter and TopicRegistry.ByOwner[ownerFilter] or TopicRegistry.Topics
    if type(pool) == "table" then
        for _, rec in pairs(pool) do
            if rec.suggest ~= false and rec.suggestPhrase then
                if evaluateTopicAccess(rec, ctx) then
                    push(rec.suggestPhrase, "topic", rec.keywords, rec.id, 0.30)
                end
            end
        end
    end

    return out
end

return TopicRegistry
