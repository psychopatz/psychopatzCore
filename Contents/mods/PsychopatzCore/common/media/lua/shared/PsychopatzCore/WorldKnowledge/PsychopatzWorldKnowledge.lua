local Fact = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldFact"
local Ledger = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldFactLedger"
local ActorKnowledge = require "PsychopatzCore/WorldKnowledge/PsychopatzActorWorldKnowledge"
local Topics = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledgeTopics"
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"

PsychopatzCore = PsychopatzCore or {}
local WKG = PsychopatzCore.WorldKnowledge or {}
PsychopatzCore.WorldKnowledge = WKG

WKG.VERSION = 1
WKG.STORE_ID = "core.world_knowledge"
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

local function ensureRegistered()
    if not StoreManager.getStore(WKG.STORE_ID) then
        StoreManager.registerStore({
            storeId = WKG.STORE_ID,
            namespace = "core",
            scope = "world",
            baseName = "world_knowledge",
            priority = 30,
            schemaVersion = WKG.VERSION,
        })
    end
end

-- Single-owner binary persistence in PsychopatzCore ModStorage. Prunes expired
-- facts before writing so no downstream mod duplicates WorldKnowledge state.
function WKG.Save(options)
    if not allowsServerPersistence() then
        return nil, "server_authority_required"
    end
    if not Backend.isAvailable() then
        return nil, "storage_unavailable"
    end
    ensureRegistered()
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return nil, mErr end
    local now = (type(options) == "table" and tonumber(options.now))
        or currentWorldAgeHours()
    if now ~= nil then
        WKG.PruneExpired(now)
    end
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
    if not Backend.isAvailable() then
        return false, "storage_unavailable"
    end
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

StoreManager.registerSaveCallback(WKG.STORE_ID, function()
    if allowsServerPersistence() then
        WKG.Save()
    end
end)

return WKG
