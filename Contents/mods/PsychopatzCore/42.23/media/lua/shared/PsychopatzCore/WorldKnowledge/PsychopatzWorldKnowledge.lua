-- Unified Core WorldKnowledge facade: ledger, actor refs, O(1) lastBroadcastFactID,
-- PC_RingCache trace, pluggable event profiles (PsychopatzWorldKnowledge_Profiles.lua),
-- and single-owner ModStorage persistence. Kahlua2-safe Lua 5.1 (<= 240 LOC).

local Fact = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldFact"
local Ledger = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldFactLedger"
local ActorKnowledge = require "PsychopatzCore/WorldKnowledge/PsychopatzActorWorldKnowledge"
local Topics = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledgeTopics"
local Profiles = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge_Profiles"
local RingCache = require "PsychopatzCore/Collections/PC_RingCache"
local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"

PsychopatzCore = PsychopatzCore or {}
local WKG = PsychopatzCore.WorldKnowledge or {}
PsychopatzCore.WorldKnowledge = WKG

WKG.VERSION = 1
WKG.STORE_ID = "core.world_knowledge"
WKG.MAX_TRACE = 128
WKG.Fact = Fact
WKG.Ledger = Ledger
WKG.ActorKnowledge = ActorKnowledge
WKG.Topics = Topics
WKG.Providers = WKG.Providers or {}
WKG.LedgerState = WKG.LedgerState or Ledger.New()
WKG.KnowledgeState = WKG.KnowledgeState or ActorKnowledge.NewState()
WKG._traceRing = WKG._traceRing or RingCache.NewList(WKG.MAX_TRACE)
WKG.Trace = WKG.Trace or {}
WKG.lastBroadcastFactID = WKG.lastBroadcastFactID or nil

local function isBroadcastSpec(spec)
    if type(spec) ~= "table" then return false end
    if spec.isBroadcast == true or spec.provenance == "radio" then return true end
    local k = tostring(spec.kind or "")
    return k == "media.broadcast" or string.sub(k, 1, 6) == "radio."
end

function WKG.Reset(options)
    WKG.LedgerState = Ledger.New(nil, options)
    WKG.KnowledgeState = ActorKnowledge.NewState(nil, options)
    WKG._traceRing:Clear()
    WKG.Trace = {}
    WKG.lastBroadcastFactID = nil
    return WKG.LedgerState, WKG.KnowledgeState
end

function WKG.RegisterProvider(providerID, provider)
    providerID = tostring(providerID or "")
    if providerID == "" or type(provider) ~= "table" then
        return false, "provider_invalid"
    end
    WKG.Providers[providerID] = provider
    return true
end

function WKG.Publish(specification, options)
    local fact, reason = Ledger.Add(WKG.LedgerState, specification, options)
    if not fact then return nil, reason end
    if isBroadcastSpec(specification) or isBroadcastSpec(fact) then
        WKG.lastBroadcastFactID = fact.factID
    end
    return fact, reason
end

function WKG.Peek(factID)
    return Ledger.Peek(WKG.LedgerState, factID)
end

function WKG.PeekLastBroadcast()
    if not WKG.lastBroadcastFactID then return nil end
    return Ledger.Peek(WKG.LedgerState, WKG.lastBroadcastFactID)
end

function WKG.Acquire(actorID, factID, specification)
    return ActorKnowledge.Acquire(
        WKG.KnowledgeState, WKG.LedgerState, actorID, factID, specification
    )
end

function WKG.Share(fromActorID, toActorID, options)
    local transferred, reason = ActorKnowledge.Share(
        WKG.KnowledgeState, WKG.LedgerState, fromActorID, toActorID, options
    )
    if not transferred then return nil, reason end
    for index = 1, #transferred do
        WKG._traceRing:Push(transferred[index])
    end
    WKG._traceRing:ToArray(WKG.Trace)
    return transferred
end

function WKG.Context(actorID, options)
    return ActorKnowledge.BuildContext(
        WKG.KnowledgeState, WKG.LedgerState, actorID, options
    )
end

function WKG.Explain(actorID, factID, now)
    return ActorKnowledge.Explain(
        WKG.KnowledgeState, WKG.LedgerState, actorID, factID, now
    )
end

function WKG.PruneExpired(now)
    return Ledger.Expire(WKG.LedgerState, now)
end

function WKG.ResolveEpistemicStatus(fact, ref)
    return Fact.ResolveEpistemicStatus(fact, ref)
end

local function currentWorldAgeHours()
    local gameTime = getGameTime and getGameTime() or nil
    if gameTime and type(gameTime.getWorldAgeHours) == "function" then
        return tonumber(gameTime:getWorldAgeHours()) or 0
    end
    return nil
end

function WKG.SummarizeRecentThreats(opts)
    return Topics.SummarizeRecentThreats(WKG.LedgerState, opts)
end

-- Bounded read-only projection of recent active world facts for PsychopatzConvoHooks.
-- Shared across ProjectHoomans and DynamicTrading (DT_STANDALONE + DT_EXPANDED).
function WKG.GetRecentTopics(limit, opts)
    opts = type(opts) == "table" and opts or {}
    local cap = math.max(1, math.min(16, tonumber(limit) or 8))
    local now = tonumber(opts.now) or currentWorldAgeHours()
    local recent = Ledger.PeekRecent(WKG.LedgerState, cap, { now = now })
    local out = {}
    for i = 1, #recent do
        local fact = recent[i]
        local p = type(fact.payload) == "table" and fact.payload or {}
        local locName = (type(fact.location) == "table" and fact.location.name)
            or p.place or p.locationLabel
            or (type(fact.location) == "string" and fact.location)
            or "nearby"
        local subj = p.claim or p.subjectLabel
            or (type(fact.subject) == "table" and fact.subject.name)
            or tostring(fact.kind or "trouble")
        out[#out + 1] = {
            id = tostring(fact.factID),
            topic = tostring(p.theme or fact.kind or "world_fact"),
            subjectLabel = tostring(subj),
            locationLabel = tostring(locName),
            timeLabel = tostring(p.timeLabel or "recently"),
            detail = p.detail or p.excerpt,
            channel = p.channel,
            provenance = fact.provenance,
            salience = math.floor(math.max(0, math.min(100, (tonumber(fact.severity) or 0.6) * 100))),
            expired = false,
        }
    end
    return out
end

Profiles.attach(WKG, currentWorldAgeHours)

function WKG.QueryConversationTopics(actorID, observer, opts)
    return Topics.Query(WKG, actorID, observer, opts)
end

function WKG.AdvanceTopicFollowUp(topic, kind, depth)
    return Topics.AdvanceFollowUp(topic, kind, depth)
end

function WKG.ToPayload(options)
    return {
        schema = "PsychopatzCore.WorldKnowledge",
        schemaVersion = WKG.VERSION,
        ledger = Ledger.ToPayload(WKG.LedgerState, options),
        actors = ActorKnowledge.ToPayload(
            WKG.KnowledgeState, options, WKG.LedgerState
        ),
    }
end

function WKG.FromPayload(payload, options)
    if type(payload) ~= "table"
        or payload.schema ~= "PsychopatzCore.WorldKnowledge"
        or tonumber(payload.schemaVersion) ~= WKG.VERSION
    then return false, "world_knowledge_schema_mismatch" end
    local ledger, ledgerReason = Ledger.FromPayload(payload.ledger, options)
    local knowledge, knowledgeReason = ActorKnowledge.FromPayload(payload.actors, options)
    if not ledger then return false, ledgerReason end
    if not knowledge then return false, knowledgeReason end
    WKG.LedgerState = ledger
    WKG.KnowledgeState = knowledge
    WKG.lastBroadcastFactID = nil
    local recent = Ledger.PeekRecent(ledger, 1, { provenance = "radio" })
    if recent[1] then WKG.lastBroadcastFactID = recent[1].factID end
    return true
end

local function allowsServerPersistence()
    return RuntimeRole.AllowsServerCode() == true
end

local function ensureRegistered()
    if not StoreManager.getStore(WKG.STORE_ID) then
        StoreManager.registerStore({
            storeId = WKG.STORE_ID, namespace = "core", scope = "world",
            baseName = "world_knowledge", priority = 30, schemaVersion = WKG.VERSION,
        })
    end
end

function WKG.Save(options)
    if not allowsServerPersistence() then return nil, "server_authority_required" end
    if not Backend.isAvailable() then return nil, "storage_unavailable" end
    ensureRegistered()
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return nil, mErr end
    local now = (type(options) == "table" and tonumber(options.now)) or currentWorldAgeHours()
    if now ~= nil then WKG.PruneExpired(now) end
    local payload = WKG.ToPayload(options)
    local ok, err = StoreManager.commitShard(WKG.STORE_ID, nil, nil, function(w)
        local sec = w:beginSection(1, 0)
        sec:writeValue(payload.ledger)
        sec:writeValue(payload.actors)
    end, { skipIfUnchanged = true })
    if not ok then return nil, err end
    return payload
end

function WKG.Load(options)
    if not Backend.isAvailable() then return false, "storage_unavailable" end
    ensureRegistered()
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return false, mErr end
    local data, status = StoreManager.loadShard(WKG.STORE_ID, nil, nil, function(r)
        return { ledger = r:readValue(), actors = r:readValue() }
    end)
    if type(data) ~= "table" or data.ledger == nil then
        return false, status == "missing" and "world_knowledge_empty" or status
    end
    return WKG.FromPayload({
        schema = "PsychopatzCore.WorldKnowledge",
        schemaVersion = WKG.VERSION,
        ledger = data.ledger,
        actors = data.actors,
    }, options)
end

if not WKG._coreSaveHooked then
    WKG._coreSaveHooked = true
    StoreManager.registerSaveCallback(WKG.STORE_ID, function()
        if allowsServerPersistence() then WKG.Save() end
    end)
end

return WKG
