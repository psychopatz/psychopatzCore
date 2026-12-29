-- TopicRegistry_Shortcuts: self-registering cross-owner shortcut providers,
-- nested hubs, semanticKey dedup, unified click-commit, and surface projection.
-- Kahlua2-safe Lua 5.1 (PC_Registry + PC_Util.sort with static comparators).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local ConvoEngine = PsychopatzCore.ConvoEngine
local TopicRegistry = ConvoEngine.TopicRegistry
local Internal = TopicRegistry.Internal

local cleanString = Internal.CleanString
local normalizeSet = Internal.NormalizeSet
local evaluateTopicAccess = Internal.EvaluateTopicAccess

TopicRegistry.VALID_VARIANTS = {
    success = true, primary = true, warning = true, danger = true, quiet = true,
}
TopicRegistry.VALID_SURFACES = {
    root = true, inline = true, radio = true,
}

local META_LABEL_PATTERNS = {
    "^ask about ",
    "^ask if ",
    "^view ",
    "^open ",
    "^manage ",
    "^select ",
}

local providerRegistry = PC_Registry.GetOrCreate("convo.shortcut_providers", {
    order = "priority_desc",
    owner = "PsychopatzCore",
})
TopicRegistry.ShortcutProviders = providerRegistry

local function getRepeatHistory()
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    if conv and type(conv.RepeatHistory) == "table" then return conv.RepeatHistory end
    local ok, mod = pcall(require, "PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory")
    return (ok and type(mod) == "table") and mod or nil
end

local function getFoundation()
    if ConvoEngine.Foundation and type(ConvoEngine.Foundation.IsFacetKnown) == "function" then
        return ConvoEngine.Foundation
    end
    local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/Foundation")
    return (ok and type(mod) == "table") and mod or nil
end

local function getWorkingMemory()
    local nlu = ConvoEngine.NLU
    if nlu and type(nlu.WorkingMemory) == "table" then return nlu.WorkingMemory end
    local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
    return (ok and type(mod) == "table") and mod or nil
end

local function isFarewellRow(row)
    return row.isFarewell == true or row.band == "farewell" or row.close == true
end

local function bandRank(row)
    if isFarewellRow(row) then return 999 end
    local bands = TopicRegistry.BAND_ORDER or {}
    return bands[row.band] or 25
end

local function compareProjectedShortcuts(a, b)
    local fa = isFarewellRow(a) and 1 or 0
    local fb = isFarewellRow(b) and 1 or 0
    if fa ~= fb then return fa < fb end
    local ba = bandRank(a)
    local bb = bandRank(b)
    if ba ~= bb then return ba < bb end
    local sa = tonumber(a.salience) or 50
    local sb = tonumber(b.salience) or 50
    if sa ~= sb then return sa > sb end
    local oa = tonumber(a.order) or 50
    local ob = tonumber(b.order) or 50
    if oa ~= ob then return oa < ob end
    return tostring(a.id or "") < tostring(b.id or "")
end

local function repeatSubjectID(record)
    if type(record.choiceRepeat) == "table" and record.choiceRepeat.subjectID then
        return tostring(record.choiceRepeat.subjectID)
    end
    return "topic:" .. tostring(record.id or record.topic or "unknown")
end

local function normalizeVariant(v)
    if type(v) == "string" and TopicRegistry.VALID_VARIANTS[v] then return v end
    if v == "chip" or v == "neutral" or v == "secondary" then return "quiet" end
    return "primary"
end

function TopicRegistry.RegisterShortcutProvider(id, spec)
    id = cleanString(id)
    if not id or type(spec) ~= "table" or type(spec.collect) ~= "function" then
        return false, "invalid_shortcut_provider"
    end
    local entry = {
        id = id,
        owner = cleanString(spec.owner) or "core",
        priority = tonumber(spec.priority) or 50,
        surfaces = normalizeSet(spec.surfaces),
        modes = normalizeSet(spec.modes),
        parentHub = cleanString(spec.parentHub),
        matches = type(spec.matches) == "function" and spec.matches or nil,
        collect = spec.collect,
    }
    providerRegistry:Register(id, entry)
    TopicRegistry.Revision = (tonumber(TopicRegistry.Revision) or 0) + 1
    return true, entry
end

function TopicRegistry.UnregisterShortcutProvider(id)
    id = cleanString(id)
    if not id then return false end
    if type(providerRegistry.Unregister) == "function" then
        providerRegistry:Unregister(id)
    elseif type(providerRegistry._entries) == "table" then
        providerRegistry._entries[id] = nil
        providerRegistry._dirty = true
    end
    TopicRegistry.Revision = (tonumber(TopicRegistry.Revision) or 0) + 1
    return true
end

function TopicRegistry.CommitShortcutChoice(row, ctx, result)
    if type(row) ~= "table" or type(ctx) ~= "table" then return false end
    if row.commitThroughPipeline == false then return false end
    local WM = getWorkingMemory()
    if WM and ctx.workingMemory and type(WM.RecordTurn) == "function" then
        WM.RecordTurn(ctx.workingMemory, {
            topic = row.topic or row.topicID or row.id,
            intent = row.intent,
            speechAct = row.speechAct,
            subject = row.subject,
            rawText = tostring(row.utterance or row.text or row.label or ""),
            fromShortcut = true,
        })
    end
    local floor = ConvoEngine.ConversationFloor
    if floor and type(floor.RecordPlayerTurn) == "function" then
        PC_Util.safeBoundary("TopicRegistry.FloorCommit", floor.RecordPlayerTurn, ctx, {
            topic = row.topic or row.topicID or row.id,
            fromShortcut = true,
        })
    end
    local atm = ConvoEngine.ConvoAtmosphere
    if atm and type(atm.OnPlayerTurn) == "function" then
        PC_Util.safeBoundary("TopicRegistry.AtmosphereCommit", atm.OnPlayerTurn, ctx, {
            topic = row.topic or row.topicID or row.id,
            fromShortcut = true,
        })
    end
    if row.repeatPolicy then
        local rh = getRepeatHistory()
        if rh and type(rh.Commit) == "function" then
            local subj = row.repeatPolicy.subjectID or ("topic:" .. tostring(row.topicID or row.id))
            rh.Commit(subj, row.repeatPolicy, ctx, type(result) == "table" and result.branch or nil)
        end
    end
    return true
end

local function matchesSurface(set, surface)
    if not set then return true end
    return set[surface] == true
end

local function rowMatchesHub(row, activeHub, flattenHubs)
    local p = cleanString(row.parentHub)
    if flattenHubs then
        if row.opensHub and row.autoHideWhenEmpty ~= false and not row.isBack then
            return false
        end
        return true
    end
    if activeHub then
        return p == activeHub
    end
    return p == nil
end

local function buildStaticShortcutRow(record, ctx, options)
    local c = record.choice
    if type(c) ~= "table" then return nil end
    if not evaluateTopicAccess(record, ctx, options) then return nil end
    if type(c.when) == "function" then
        local okW, passed = pcall(c.when, ctx, options)
        if not okW or passed ~= true then return nil end
    end
    if record.knowledgeFacet then
        local fnd = getFoundation()
        if fnd and type(fnd.IsFacetKnown) == "function" and fnd.IsFacetKnown(ctx, record.knowledgeFacet) then
            return nil
        end
    end
    if record.choiceRepeat then
        local rh = getRepeatHistory()
        if rh and type(rh.Check) == "function" then
            local repOK = rh.Check(repeatSubjectID(record), record.choiceRepeat, ctx)
            if not repOK then return nil end
        end
    end
    local row = {
        id = c.id,
        text = c.text,
        label = c.label or c.text,
        utterance = c.utterance,
        order = c.order,
        salience = tonumber(c.salience) or record.salience or 50,
        semanticKey = c.semanticKey or record.semanticKey,
        opensHub = c.opensHub or record.opensHub,
        parentHub = c.parentHub or record.parentHub,
        autoHideWhenEmpty = record.autoHideWhenEmpty,
        autoExitWhenEmpty = record.autoExitWhenEmpty,
        commitThroughPipeline = c.commitThroughPipeline ~= false,
        next = c.next,
        suppressNextPrompt = c.suppressNextPrompt,
        close = c.close,
        closeReason = c.closeReason,
        log = c.log,
        tooltip = c.tooltip,
        enabled = c.enabled,
        variant = normalizeVariant(c.variant),
        semantic = c.semantic,
        semanticRole = c.semanticRole,
        isFarewell = c.isFarewell == true,
        kind = c.kind,
        storyID = record.storyID,
        topicID = record.id,
        topic = record.topic,
        intent = record.intent,
        speechAct = record.speechAct,
        subject = record.subject,
        owner = record.owner,
        band = c.band or record.band,
        surfaces = record.surfaces,
        repeatPolicy = record.choiceRepeat,
        knowledgeFacet = record.knowledgeFacet,
        aliases = c.aliases or record.rawUtterances,
    }
    if type(c.action) == "function" then row.action = c.action end
    if type(c.onHighlightChanged) == "function" then row.onHighlightChanged = c.onHighlightChanged end
    if type(c.resolve) == "function" then
        local okR, dyn = pcall(c.resolve, ctx, options, record)
        if not okR or dyn == false then return nil end
        if type(dyn) == "table" then
            for dk, dv in pairs(dyn) do row[dk] = dv end
        end
    end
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
            local res = TopicRegistry.Dispatch(fakeIR, ctx, { owner = record.owner })
            TopicRegistry.CommitShortcutChoice(row, ctx, res)
            if type(res) == "table" and res.text ~= nil then return res end
            return type(res) == "table" and res.text or res
        end
    end
    return row
end

local function collectAllVisible(ctx, opts, surface, ownerSet)
    local all = {}
    for _, record in pairs(TopicRegistry.Topics) do
        local ownerKey = string.lower(tostring(record.owner or ""))
        if (not ownerSet or ownerSet[ownerKey]) and matchesSurface(record.surfaces, surface) then
            local row = buildStaticShortcutRow(record, ctx, opts)
            if row then all[#all + 1] = row end
        end
    end
    local providers = providerRegistry:List()
    local mode = Internal.ResolveContextMode(ctx)
    for i = 1, #providers do
        local prov = providers[i]
        local pOwnerKey = string.lower(tostring(prov.owner or ""))
        if (not ownerSet or ownerSet[pOwnerKey])
            and matchesSurface(prov.surfaces, surface)
            and (not prov.modes or prov.modes[mode])
        then
            local matched = true
            if prov.matches then
                local okM, resM = PC_Util.safeBoundary("ShortcutProvider.matches:" .. prov.id, prov.matches, ctx, opts)
                matched = (okM and resM == true)
            end
            if matched then
                local okC, rows = PC_Util.safeBoundary("ShortcutProvider.collect:" .. prov.id, prov.collect, ctx, opts)
                if okC and type(rows) == "table" then
                    for r = 1, #rows do
                        local row = rows[r]
                        if type(row) == "table" and (row.label or row.text or row.utterance) then
                            row.owner = row.owner or prov.owner
                            row.providerID = row.providerID or prov.id
                            row.parentHub = row.parentHub or prov.parentHub
                            row.variant = normalizeVariant(row.variant)
                            row.commitThroughPipeline = row.commitThroughPipeline ~= false
                            all[#all + 1] = row
                        end
                    end
                end
            end
        end
    end
    return all
end

function TopicRegistry.ProjectShortcuts(ctx, opts)
    ctx = type(ctx) == "table" and ctx or {}
    opts = type(opts) == "table" and opts or {}
    local surface = cleanString(opts.surface) or "root"
    if not TopicRegistry.VALID_SURFACES[surface] then surface = "root" end
    local activeHub = cleanString(opts.activeHub)
    local flattenHubs = (surface == "inline" or surface == "radio")
    local maxChoices = tonumber(opts.maxChoices) or (flattenHubs and 6 or 99)
    local ownerSet = normalizeSet(opts.owners)

    local all = collectAllVisible(ctx, opts, surface, ownerSet)
    local childCountByHub = {}
    for i = 1, #all do
        local p = cleanString(all[i].parentHub)
        if p then
            childCountByHub[p] = (childCountByHub[p] or 0) + 1
        end
    end

    local autoExited, hubEmpty = false, false
    if activeHub and not flattenHubs and (childCountByHub[activeHub] or 0) == 0 then
        autoExited = true
        hubEmpty = true
        activeHub = nil
    end

    local filtered = {}
    for i = 1, #all do
        local row = all[i]
        local hideEmptyHub = (not flattenHubs) and row.opensHub and row.autoHideWhenEmpty ~= false
            and (childCountByHub[row.opensHub] or 0) == 0
        if not hideEmptyHub and rowMatchesHub(row, activeHub, flattenHubs) then
            filtered[#filtered + 1] = row
        end
    end

    PC_Util.sort(filtered, compareProjectedShortcuts)

    local deduped = {}
    local seenSem = {}
    for i = 1, #filtered do
        local row = filtered[i]
        local sk = cleanString(row.semanticKey)
        if sk then
            if not seenSem[sk] then
                seenSem[sk] = true
                deduped[#deduped + 1] = row
            end
        else
            deduped[#deduped + 1] = row
        end
    end

    local totalBeforeCap = #deduped
    if #deduped > maxChoices then
        local capped = {}
        local farewell = nil
        local limit = maxChoices
        for i = #deduped, 1, -1 do
            if isFarewellRow(deduped[i]) then
                farewell = deduped[i]
                limit = math.max(1, maxChoices - 1)
                break
            end
        end
        for i = 1, #deduped do
            if #capped >= limit then break end
            if not isFarewellRow(deduped[i]) then
                capped[#capped + 1] = deduped[i]
            end
        end
        if farewell then capped[#capped + 1] = farewell end
        deduped = capped
    end

    return deduped, {
        surface = surface,
        activeHub = activeHub,
        autoExited = autoExited,
        hubEmpty = hubEmpty,
        totalBeforeCap = totalBeforeCap,
    }
end

function TopicRegistry.AuditShortcuts(options)
    options = type(options) == "table" and options or {}
    local issues = {}
    local semBuckets = {}
    for id, rec in pairs(TopicRegistry.Topics) do
        local c = rec.choice
        if type(c) == "table" then
            if c.variant and not TopicRegistry.VALID_VARIANTS[c.variant] and c.variant ~= "chip" then
                issues[#issues + 1] = { severity = "error", kind = "invalid_variant", id = id, detail = tostring(c.variant) }
            end
            if rec.surfaces then
                for s in pairs(rec.surfaces) do
                    if not TopicRegistry.VALID_SURFACES[s] then
                        issues[#issues + 1] = { severity = "error", kind = "invalid_surface", id = id, detail = tostring(s) }
                    end
                end
            end
            local lbl = string.lower(tostring(c.label or c.text or ""))
            for pi = 1, #META_LABEL_PATTERNS do
                if string.find(lbl, META_LABEL_PATTERNS[pi]) ~= nil then
                    issues[#issues + 1] = { severity = "warning", kind = "meta_label_3p", id = id, detail = lbl }
                    break
                end
            end
            if rec.semanticKey then
                local bucket = tostring(rec.owner) .. "|" .. tostring(rec.parentHub or "root") .. "|" .. tostring(rec.semanticKey)
                if semBuckets[bucket] then
                    issues[#issues + 1] = {
                        severity = "error",
                        kind = "duplicate_semantic_key",
                        id = id,
                        detail = "collides with " .. tostring(semBuckets[bucket]) .. " key=" .. rec.semanticKey,
                    }
                else
                    semBuckets[bucket] = id
                end
            end
        end
    end
    local errs = 0
    for i = 1, #issues do
        if issues[i].severity == "error" then errs = errs + 1 end
    end
    return { ok = errs == 0, errorCount = errs, warningCount = #issues - errs, issues = issues }
end

-- Built-in Core dynamic shortcut providers
TopicRegistry.RegisterShortcutProvider("core.qud_answers", {
    owner = "PsychopatzCore",
    priority = 100,
    surfaces = { "root", "inline", "radio" },
    matches = function(ctx)
        local wm = type(ctx) == "table" and ctx.workingMemory or nil
        return type(wm) == "table" and type(wm.activeQUD) == "table"
            and (tonumber(wm.activeQUD.ttlTurns) or 0) > 0
            and type(wm.activeQUD.choices) == "table" and #wm.activeQUD.choices > 0
    end,
    collect = function(ctx)
        local q = ctx.workingMemory.activeQUD
        local out = {}
        local cap = math.min(3, #q.choices)
        for i = 1, cap do
            local ch = q.choices[i]
            if type(ch) == "table" then
                out[#out + 1] = {
                    id = ch.id or ("qud." .. tostring(i)),
                    label = tostring(ch.label or ch.utterance or ""),
                    text = tostring(ch.label or ch.utterance or ""),
                    utterance = tostring(ch.utterance or ch.label or ""),
                    band = "urgent",
                    salience = 100 - i,
                    variant = ch.variant or "primary",
                    semanticKey = "QUD:" .. tostring(q.kind or "ACTIVE") .. ":" .. tostring(ch.id or i),
                }
            end
        end
        return out
    end,
})

TopicRegistry.RegisterShortcutProvider("core.convo_hooks", {
    owner = "PsychopatzCore",
    priority = 95,
    matches = function(ctx)
        return type(ctx.activeConvoHook) == "table" or (type(ctx.convoHooks) == "table" and #ctx.convoHooks > 0)
    end,
    collect = function(ctx)
        local hooks = ConvoEngine.ConvoHooks
        if not hooks or type(hooks.BuildFollowUpChoice) ~= "function" then return nil end
        local list = type(ctx.convoHooks) == "table" and ctx.convoHooks or { ctx.activeConvoHook }
        local ch = hooks.BuildFollowUpChoice(list)
        if not ch then return nil end
        ch.band = "urgent"
        ch.salience = 92
        ch.variant = "warning"
        ch.semanticKey = "HOOK:" .. tostring(ch.id)
        return { ch }
    end,
})

TopicRegistry.RegisterShortcutProvider("core.social_inquiry", {
    owner = "PsychopatzCore",
    priority = 60,
    matches = function(ctx)
        return type(ctx.discoveredPeers) == "table" and #ctx.discoveredPeers > 0
    end,
    collect = function(ctx)
        local inq = ConvoEngine.CoreSocialInquiry
        if not inq or type(inq.BuildChoices) ~= "function" then return nil end
        return inq.BuildChoices(ctx)
    end,
})

TopicRegistry.RegisterShortcutProvider("core.trade_registry", {
    owner = "PsychopatzCore",
    priority = 55,
    matches = function(ctx)
        return ctx.isTrader == true or ctx.canTrade == true
    end,
    collect = function(ctx)
        local reg = PsychopatzCore.Actors and PsychopatzCore.Actors.TradeRegistry
        if not reg or type(reg.BuildShortcuts) ~= "function" then return nil end
        return reg.BuildShortcuts(ctx)
    end,
})
