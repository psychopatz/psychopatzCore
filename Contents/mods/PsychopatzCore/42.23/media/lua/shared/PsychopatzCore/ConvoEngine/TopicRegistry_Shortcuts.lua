-- TopicRegistry_Shortcuts: self-registering cross-owner shortcut providers,
-- unified click-commit, and built-in Core providers.
-- Projection, dedup, sorting, and AuditShortcuts live in TopicRegistry_Shortcuts_Project.lua.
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
        if rh and type(rh.Check) == "function" and not rh.Check(repeatSubjectID(record), record.choiceRepeat, ctx) then
            return nil
        end
    end
    local row = {
        id = c.id, text = c.text, label = c.label or c.text, utterance = c.utterance,
        order = c.order, salience = tonumber(c.salience) or record.salience or 50,
        semanticKey = c.semanticKey or record.semanticKey,
        opensHub = c.opensHub or record.opensHub, parentHub = c.parentHub or record.parentHub,
        autoHideWhenEmpty = record.autoHideWhenEmpty, autoExitWhenEmpty = record.autoExitWhenEmpty,
        commitThroughPipeline = c.commitThroughPipeline ~= false,
        next = c.next, suppressNextPrompt = c.suppressNextPrompt,
        close = c.close, closeReason = c.closeReason, log = c.log, tooltip = c.tooltip,
        enabled = c.enabled, variant = normalizeVariant(c.variant),
        semantic = c.semantic, semanticRole = c.semanticRole,
        isFarewell = c.isFarewell == true, kind = c.kind, storyID = record.storyID,
        topicID = record.id, topic = record.topic, intent = record.intent,
        speechAct = record.speechAct, subject = record.subject, owner = record.owner,
        band = c.band or record.band, surfaces = record.surfaces,
        repeatPolicy = record.choiceRepeat, knowledgeFacet = record.knowledgeFacet,
        aliases = c.aliases or record.rawUtterances,
        semanticFrame = c.semanticFrame or ((record.intent or record.speechAct or record.topic) and {
            intent = record.intent, speechAct = record.speechAct, topic = record.topic or record.id, subject = record.subject,
        } or nil),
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
            if not res and ConvoEngine.SocialDefaultRouter and type(ConvoEngine.SocialDefaultRouter.Resolve) == "function" then
                res = ConvoEngine.SocialDefaultRouter.Resolve(fakeIR, ctx)
            end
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
                            if type(row.semanticFrame) ~= "table" and (row.intent or row.speechAct or row.topic or row.topicID) then
                                row.semanticFrame = {
                                    intent = row.intent, speechAct = row.speechAct,
                                    action = type(row.action) == "string" and row.action or nil,
                                    topic = row.topic or row.topicID, subject = row.subject,
                                }
                            end
                            all[#all + 1] = row
                        end
                    end
                end
            end
        end
    end
    return all
end
Internal.CollectAllVisibleShortcuts = collectAllVisible

-- Load projection, dedup, sorting, and audit helpers.
require "PsychopatzCore/ConvoEngine/TopicRegistry_Shortcuts_Project"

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
