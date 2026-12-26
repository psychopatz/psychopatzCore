local Fact = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldFact"
local Ledger = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldFactLedger"
local ActorKnowledge = require "PsychopatzCore/WorldKnowledge/PsychopatzActorWorldKnowledge"
local Topics = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledgeTopics"
local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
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
    local ledger = WKG.LedgerState
    local facts = type(ledger) == "table" and type(ledger.facts) == "table" and ledger.facts or nil
    local order = type(ledger) == "table" and type(ledger.order) == "table" and ledger.order or nil
    if not facts or not order or #order == 0 then return {} end

    local now = tonumber(opts.now) or currentWorldAgeHours()
    local out = {}
    for i = #order, 1, -1 do
        local fid = order[i]
        local fact = facts[fid]
        if type(fact) == "table" then
            local exp = tonumber(fact.expiresAt)
            local expired = (now ~= nil and exp ~= nil and now >= exp)
            if not expired then
                local p = type(fact.payload) == "table" and fact.payload or {}
                local locName = (type(fact.location) == "table" and fact.location.name)
                    or p.locationLabel
                    or (type(fact.location) == "string" and fact.location)
                    or "nearby"
                local subj = p.subjectLabel
                    or (type(fact.subject) == "table" and fact.subject.name)
                    or tostring(fact.kind or "trouble")
                out[#out + 1] = {
                    id = tostring(fact.factID or fid),
                    topic = tostring(fact.kind or "world_fact"),
                    subjectLabel = tostring(subj),
                    locationLabel = tostring(locName),
                    timeLabel = tostring(p.timeLabel or "recently"),
                    detail = p.detail,
                    salience = math.floor(math.max(0, math.min(100, (tonumber(fact.severity) or 0.6) * 100))),
                    expired = false,
                }
                if #out >= cap then break end
            end
        end
    end
    return out
end

-- Deduplicated publisher for massive-horde sightings at named POIs/buildings.
-- Uses a stable location slug so repeated sightings update one bounded ledger entry
-- (12 in-game hour ephemeral TTL) readable by both ProjectHoomans and DynamicTrading.
function WKG.RecordSpatialHordeIntel(spec)
    if type(spec) ~= "table" then return nil, "invalid_spec" end
    local locLabel = tostring(spec.locationLabel or spec.location or "")
    locLabel = string.gsub(locLabel, "^%s+", "")
    locLabel = string.gsub(locLabel, "%s+$", "")
    if locLabel == "" then return nil, "location_required" end
    local count = math.max(1, math.floor(tonumber(spec.count) or 12))
    local nowH = tonumber(spec.worldAgeHours) or currentWorldAgeHours() or 0
    local ttlH = math.max(1, tonumber(spec.ttlHours) or 12)
    local cleanLoc = locLabel
    local lowerLoc = string.lower(cleanLoc)
    local prefixes = { "inside ", "in ", "outside ", "near ", "by ", "at ", "on " }
    for i = 1, #prefixes do
        local p = prefixes[i]
        if string.sub(lowerLoc, 1, #p) == p then
            cleanLoc = string.sub(cleanLoc, #p + 1)
            break
        end
    end
    local slug = string.lower(string.gsub(cleanLoc, "[^%w]+", "_"))
    slug = string.gsub(slug, "^_+", "")
    slug = string.gsub(slug, "_+$", "")
    if slug == "" then slug = "area" end
    if #slug > 40 then slug = string.sub(slug, 1, 40) end
    local factID = "fact:spatial_horde:" .. slug
    local detail = "Word is there are at least " .. tostring(count)
        .. " deadheads packed around " .. cleanLoc .. ". Steer clear unless you're loaded for bear."
    return WKG.Publish({
        factID = factID,
        kind = "spatial_horde_spotted",
        producer = tostring(spec.producer or "spatial_callout"),
        provenance = tostring(spec.provenance or "witnessed"),
        retention = "ephemeral",
        occurredAt = nowH,
        observedAt = nowH,
        expiresAt = nowH + ttlH,
        severity = count >= 18 and 0.92 or 0.82,
        subject = { id = "horde_" .. slug, kind = "horde", name = "a massive horde" },
        location = { id = "loc_" .. slug, kind = "poi", name = cleanLoc },
        payload = {
            subjectLabel = "a massive horde",
            locationLabel = cleanLoc,
            timeLabel = "earlier today",
            detail = detail,
            count = count,
        },
    }, { now = nowH })
end

-- Deduplicated publisher when a named POI/building is cleared of threats.
-- Automatically expires any stale horde fact at that same POI slug so traders
-- and companions stop warning about a horde you already wiped out.
function WKG.RecordSpatialPoiCleared(spec)
    if type(spec) ~= "table" then return nil, "invalid_spec" end
    local locLabel = tostring(spec.locationLabel or spec.location or "")
    locLabel = string.gsub(locLabel, "^%s+", "")
    locLabel = string.gsub(locLabel, "%s+$", "")
    if locLabel == "" then return nil, "location_required" end
    local nowH = tonumber(spec.worldAgeHours) or currentWorldAgeHours() or 0
    local ttlH = math.max(1, tonumber(spec.ttlHours) or 24)
    local cleanLoc = locLabel
    local lowerLoc = string.lower(cleanLoc)
    local prefixes = { "inside ", "in ", "outside ", "near ", "by ", "at ", "on " }
    for i = 1, #prefixes do
        local p = prefixes[i]
        if string.sub(lowerLoc, 1, #p) == p then
            cleanLoc = string.sub(cleanLoc, #p + 1)
            break
        end
    end
    local slug = string.lower(string.gsub(cleanLoc, "[^%w]+", "_"))
    slug = string.gsub(slug, "^_+", "")
    slug = string.gsub(slug, "_+$", "")
    if slug == "" then slug = "area" end
    if #slug > 40 then slug = string.sub(slug, 1, 40) end

    -- Expire any stale horde warning at the exact same POI slug.
    local staleHordeID = "fact:spatial_horde:" .. slug
    if type(WKG.LedgerState) == "table" and type(WKG.LedgerState.facts) == "table" then
        local stale = WKG.LedgerState.facts[staleHordeID]
        if type(stale) == "table" then
            stale.expiresAt = nowH
        end
    end

    local factID = "fact:spatial_poi_cleared:" .. slug
    local detail = "Folks already swept through " .. cleanLoc .. " and cleared the dead out - probably picked pretty clean by now."
    return WKG.Publish({
        factID = factID,
        kind = "spatial_poi_cleared",
        producer = tostring(spec.producer or "spatial_callout"),
        provenance = tostring(spec.provenance or "witnessed"),
        retention = "ephemeral",
        occurredAt = nowH,
        observedAt = nowH,
        expiresAt = nowH + ttlH,
        severity = 0.72,
        subject = { id = "cleared_" .. slug, kind = "area_status", name = "someone clearing out " .. cleanLoc },
        location = { id = "loc_" .. slug, kind = "poi", name = cleanLoc },
        payload = {
            subjectLabel = "someone clearing out " .. cleanLoc,
            locationLabel = cleanLoc,
            timeLabel = "earlier today",
            detail = detail,
        },
    }, { now = nowH })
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

local function allowsServerPersistence()
    return RuntimeRole.AllowsServerCode() == true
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

if not WKG._coreSaveHooked then
    WKG._coreSaveHooked = true
    StoreManager.registerSaveCallback(WKG.STORE_ID, function()
        if allowsServerPersistence() then
            WKG.Save()
        end
    end)
end

return WKG
