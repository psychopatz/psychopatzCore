local Fact = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldFact"
local Ledger = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldFactLedger"
local ActorKnowledge = require "PsychopatzCore/WorldKnowledge/PsychopatzActorWorldKnowledge"
local Topics = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledgeTopics"

PsychopatzCore = PsychopatzCore or {}
local WKG = PsychopatzCore.WorldKnowledge or {}
PsychopatzCore.WorldKnowledge = WKG

WKG.VERSION = 1
WKG.MODDATA_KEY = "PsychopatzCore.WorldKnowledge"
WKG.Fact = Fact
WKG.Ledger = Ledger
WKG.ActorKnowledge = ActorKnowledge
WKG.Topics = Topics
WKG.Providers = WKG.Providers or {}
WKG.LedgerState = WKG.LedgerState or Ledger.New()
WKG.KnowledgeState = WKG.KnowledgeState or ActorKnowledge.NewState()
WKG.Trace = WKG.Trace or {}

function WKG.Reset(options)
    WKG.LedgerState = Ledger.New(nil, options)
    WKG.KnowledgeState = ActorKnowledge.NewState(nil, options)
    WKG.Trace = {}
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
    return fact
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
        WKG.Trace[#WKG.Trace + 1] = transferred[index]
        while #WKG.Trace > 128 do table.remove(WKG.Trace, 1) end
    end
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

function WKG.SummarizeRecentThreats(opts)
    return Topics.SummarizeRecentThreats(WKG.LedgerState, opts)
end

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
    return true
end

local function currentWorldAgeHours()
    local gameTime = getGameTime and getGameTime() or nil
    if gameTime and type(gameTime.getWorldAgeHours) == "function" then
        return tonumber(gameTime:getWorldAgeHours()) or 0
    end
    return nil
end

local function allowsServerPersistence()
    if PsychopatzCore and PsychopatzCore.RuntimeRole
        and type(PsychopatzCore.RuntimeRole.AllowsServerCode) == "function"
    then
        return PsychopatzCore.RuntimeRole.AllowsServerCode() == true
    end
    return not (type(isClient) == "function" and isClient() == true)
end

-- Single-owner persistence in PsychopatzCore ModData. Prunes expired facts
-- before serializing so neither ProjectHoomans nor DynamicTrading duplicates
-- WorldKnowledge payloads in their own ModData containers.
function WKG.Save(options)
    if not allowsServerPersistence() then
        return nil, "server_authority_required"
    end
    if not ModData or type(ModData.getOrCreate) ~= "function" then
        return nil, "moddata_unavailable"
    end
    local now = (type(options) == "table" and tonumber(options.now))
        or currentWorldAgeHours()
    if now ~= nil then
        WKG.PruneExpired(now)
    end
    local payload = WKG.ToPayload(options)
    local store = ModData.getOrCreate(WKG.MODDATA_KEY)
    store.schema = payload.schema
    store.schemaVersion = payload.schemaVersion
    store.ledger = payload.ledger
    store.actors = payload.actors
    return payload
end

function WKG.Load(options)
    if not ModData or type(ModData.get) ~= "function" then
        return false, "moddata_unavailable"
    end
    local store = ModData.get(WKG.MODDATA_KEY)
    if type(store) ~= "table" or store.ledger == nil then
        -- One-time read fallback for saves written before Core owned persistence.
        local legacy = ModData.get("PNC.WorldKnowledge")
        if type(legacy) == "table" and legacy.ledger ~= nil then
            store = legacy
        else
            return false, "world_knowledge_empty"
        end
    end
    return WKG.FromPayload({
        schema = "PsychopatzCore.WorldKnowledge",
        schemaVersion = store.schemaVersion,
        ledger = store.ledger,
        actors = store.actors,
    }, options)
end

if Events and Events.OnSave and type(Events.OnSave.Add) == "function"
    and not WKG._coreSaveHooked
then
    WKG._coreSaveHooked = true
    Events.OnSave.Add(function()
        if allowsServerPersistence() then
            WKG.Save()
        end
    end)
end

return WKG
