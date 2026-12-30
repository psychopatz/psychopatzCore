-- TopicRegistry_Audit: conflict detection, diagnostic logging, suggestion projection.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local ConvoEngine = PsychopatzCore.ConvoEngine
local TopicRegistry = ConvoEngine.TopicRegistry
local Internal = TopicRegistry.Internal
local cleanString = Internal.CleanString
local normalizeAlias = Internal.NormalizeAlias
local lookupBinding = Internal.LookupBinding
local evaluateTopicAccess = Internal.EvaluateTopicAccess

function TopicRegistry.AuditConflicts(options)
    options = type(options) == "table" and options or {}
    local semReg = ConvoEngine.NLU and ConvoEngine.NLU.Registry
    local issues = {}
    local function addIssue(severity, kind, id, detail)
        issues[#issues + 1] = {
            severity = severity,
            kind = kind,
            id = tostring(id or ""),
            detail = tostring(detail or ""),
        }
    end

    for _, c in ipairs((semReg and semReg.Conflicts) or {}) do
        addIssue("error", "semantic_owner_conflict", c.id,
            "existing=" .. tostring(c.existingOwner) .. " new=" .. tostring(c.newOwner))
    end
    for _, c in ipairs(TopicRegistry.Conflicts or {}) do
        addIssue("error", "topic_owner_conflict", c.id,
            "existing=" .. tostring(c.existingOwner) .. " new=" .. tostring(c.newOwner))
    end

    if semReg and type(semReg.Aliases) == "table" then
        for alias, entries in pairs(semReg.Aliases) do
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

    for id, rec in pairs(TopicRegistry.Topics) do
        if type(rec.onBlocked) == "string" and rec.onBlocked ~= "" then
            local target = TopicRegistry.Topics[rec.onBlocked] or lookupBinding(rec.onBlocked, rec.owner)
            if not target then
                addIssue("error", "dangling_on_blocked", id, "missing target=" .. rec.onBlocked)
            end
        elseif not rec.opensHub and (rec.roles or rec.capabilities or rec.modes) and options.requireOnBlocked ~= false then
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

    local parser = options.parser
    if parser and type(parser.Parse) == "function" then
        for id, rec in pairs(TopicRegistry.Topics) do
            if type(rec.choice) == "table" and rec.choice.utterance and not rec.opensHub then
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

function TopicRegistry.BuildSuggestions(ctx, options)
    ctx = type(ctx) == "table" and ctx or {}
    options = type(options) == "table" and options or {}
    local ownerFilter = cleanString(options.owner)
    local flow = ConvoEngine.DialogueFlow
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

    if ctx.activeTopic and ctx.activeNode then
        local activeRec = TopicRegistry.Topics[tostring(ctx.activeTopic)]
        local node = activeRec and type(activeRec.nodes) == "table" and activeRec.nodes[tostring(ctx.activeNode)] or nil
        if node and type(node.choices) == "table" then
            for i = 1, #node.choices do
                local ch = node.choices[i]
                if type(ch) == "table" then
                    local ok = true
                    if ch.gates and flow and type(flow.EvaluateGates) == "function" then
                        ok = flow.EvaluateGates(ch.gates, ctx) == true
                    end
                    if ok then
                        push(ch.utterance or ch.text, "node", ch.keywords, activeRec.id, 0.45)
                    end
                end
            end
        end
    end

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
