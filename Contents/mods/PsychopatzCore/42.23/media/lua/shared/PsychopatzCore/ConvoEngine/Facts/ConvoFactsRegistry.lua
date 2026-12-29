-- Extensible read-only World-Truth Fact Provider Registry (PC_Registry-backed).
-- Zero extra world/zombie scans; providers strictly read existing caches/state.
-- Built-in Core providers:
--   * core.perception_threat  (PsychopatzPerceptionCache.GetThreatSnapshot)
--   * core.world_events_intel (ScopedWorldEvents + WorldKnowledge/Gossip with
--                              strict witnessed | rumor | unknown provenance)
-- Kahlua2-safe Lua 5.1; PC_Util.safeBoundary fault containment.

local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Facts = PsychopatzCore.ConvoEngine.Facts or {}
PsychopatzCore.ConvoEngine.Facts = Facts

Facts.VERSION = 1

local REGISTRY = PC_Registry.New("ConvoEngine.FactProviders", {
    keyField = "id",
    ownerField = "owner",
    priorityField = "priority",
    defaultPriority = 50,
})
Facts._registry = REGISTRY

function Facts.RegisterProvider(id, spec)
    if type(id) ~= "string" or id == "" or type(spec) ~= "table" then return false end
    if type(spec.query) ~= "function" then return false end
    return REGISTRY:Register(id, {
        id = id,
        owner = spec.owner or "PsychopatzCore",
        priority = tonumber(spec.priority) or 50,
        query = spec.query,
    }, {
        owner = spec.owner or "PsychopatzCore",
        priority = tonumber(spec.priority) or 50,
    })
end

function Facts.UnregisterProvider(id)
    if type(id) ~= "string" or id == "" then return false end
    return REGISTRY:Unregister(id)
end

function Facts.ListProviders()
    local out = {}
    local all = REGISTRY:List()
    for i = 1, #all do
        out[#out + 1] = { id = all[i].id, owner = all[i].owner }
    end
    return out
end

function Facts.Query(id, ctx, req)
    local entry = REGISTRY:Get(id)
    if not entry or type(entry.query) ~= "function" then return nil end
    local ok, res = PC_Util.safeBoundary("facts.query." .. tostring(id), entry.query, ctx or {}, req or {})
    if ok and type(res) == "table" then return res end
    return nil
end

-- Built-in provider 1: core.perception_threat
Facts.RegisterProvider("core.perception_threat", {
    owner = "PsychopatzCore",
    priority = 50,
    query = function(ctx, req)
        local snap = type(ctx.threatSnapshot) == "table" and ctx.threatSnapshot or nil
        if not snap then
            local cache = PsychopatzCore and PsychopatzCore.PerceptionCache or nil
            if cache and type(cache.GetThreatSnapshot) == "function" then
                snap = cache.GetThreatSnapshot(ctx.actor)
            end
        end
        if not snap then
            local wm = (type(ctx.workingMemory) == "table" and ctx.workingMemory)
                or (type(ctx.wm) == "table" and ctx.wm)
                or (type(req) == "table" and type(req.workingMemory) == "table" and req.workingMemory)
                or nil
            if wm then
                local recent = type(wm.recentBeat) == "table" and wm.recentBeat or nil
                local evType = (recent and (recent.eventType or recent.kind)) or wm.lastBeatEventType
                local bCount = tonumber((recent and (recent.threatCount or recent.count)) or wm.lastThreatCount)
                local bBearing = (recent and (recent.bearing or recent.threatBearing or recent.location))
                    or wm.lastThreatBearing or wm.lastPlace
                local beatAt = tonumber((recent and (recent.at or recent.timestamp)) or wm.lastBeatAt)
                local now = tonumber(ctx.now)
                local isStale = (now ~= nil and beatAt ~= nil and (now - beatAt) > 90000)
                if not isStale and (evType ~= nil or bCount ~= nil) then
                    snap = {
                        count = bCount or 1,
                        bearing = bBearing,
                        eventType = evType,
                        fromRecentBeat = true,
                    }
                end
            end
        end
        if type(snap) ~= "table" then
            return {
                available = false,
                threatCount = 0,
                urgency = "unknown",
                recommendation = "stay_alert",
                provenance = "unknown",
            }
        end
        local count = tonumber(snap.count or snap.threatCount) or 0
        local urgency = tostring(snap.urgency or (count >= 6 and "high" or (count >= 2 and "medium" or "low")))
        local rec = "hold"
        if count >= 6 then rec = "retreat"
        elseif count >= 3 then rec = "cautious"
        elseif count == 0 then rec = "clear" end
        return {
            available = true,
            threatCount = count,
            urgency = urgency,
            bearing = snap.bearing,
            recommendation = rec,
            fromRecentBeat = snap.fromRecentBeat == true,
            provenance = "witnessed",
        }
    end,
})

local function extractActorID(ctx)
    if type(ctx) ~= "table" then return nil end
    local id = ctx.actorID or ctx.npcID or ctx.actorId
        or (type(ctx.actor) == "table" and (ctx.actor.actorID or ctx.actor.actorId or ctx.actor.id))
    return (id ~= nil and tostring(id) ~= "") and tostring(id) or nil
end

local function isBroadcastQuery(req)
    if type(req) ~= "table" then return false end
    local raw = string.lower(tostring(req.rawText or req.text or ""))
    local topic = string.lower(tostring(req.topic or ""))
    local subj = string.upper(tostring(req.subject or ""))
    if topic == "broadcast" or topic == "tv_news" or topic == "radio_news" or subj == "WORLD_EVENT" or subj == "NEWS" then
        return true
    end
    if string.find(raw, "tv", 1, true) or string.find(raw, "television", 1, true)
        or string.find(raw, "radio", 1, true) or string.find(raw, "broadcast", 1, true)
        or string.find(raw, "news", 1, true) or string.find(raw, "triple-n", 1, true)
    then
        return true
    end
    return false
end

local function findActorKnowledgeFact(wkg, actorID, wantBroadcast, placeNeedle, nowHours)
    local ks = type(wkg.KnowledgeState) == "table" and wkg.KnowledgeState.byActor or nil
    local entry = (ks and actorID) and ks[actorID] or nil
    if type(entry) ~= "table" or type(entry.order) ~= "table" or #entry.order == 0 then
        return nil, nil
    end
    local ledger = wkg.LedgerState
    local peek = wkg.Ledger and wkg.Ledger.Peek
    if type(peek) ~= "function" then return nil, nil end
    local lowPlace = (type(placeNeedle) == "string" and placeNeedle ~= "") and string.lower(placeNeedle) or nil
    for i = #entry.order, 1, -1 do
        local fid = entry.order[i]
        local ref = entry.refs and entry.refs[fid] or nil
        local fact = ref and peek(ledger, fid) or nil
        if type(fact) == "table" then
            local exp = tonumber(fact.expiresAt)
            local expired = (nowHours ~= nil and exp ~= nil and nowHours >= exp)
            if not expired then
                local isBcast = (fact.kind == "media.broadcast" or string.sub(tostring(fact.kind or ""), 1, 6) == "radio.")
                local p = type(fact.payload) == "table" and fact.payload or {}
                local placeMatch = true
                if lowPlace then
                    local fPlace = string.lower(tostring(p.place or (type(fact.location) == "table" and fact.location.name) or ""))
                    local fClaim = string.lower(tostring(p.claim or p.excerpt or ""))
                    placeMatch = (string.find(fPlace, lowPlace, 1, true) ~= nil or string.find(fClaim, lowPlace, 1, true) ~= nil)
                end
                if (not wantBroadcast or isBcast) and placeMatch then
                    return fact, ref
                end
            end
        end
    end
    return nil, nil
end

-- Built-in provider 2: core.world_events_intel (live WorldKnowledge + ActorWorldKnowledge
-- via zero-copy Ledger.Peek with strict epistemic honesty for unexposed NPCs).
Facts.RegisterProvider("core.world_events_intel", {
    owner = "PsychopatzCore",
    priority = 50,
    query = function(ctx, req)
        ctx = type(ctx) == "table" and ctx or {}
        req = type(req) == "table" and req or {}
        local topic = tostring(req.place or req.topic or "")
        local wantBroadcast = isBroadcastQuery(req)
        local actorID = extractActorID(ctx)
        local nowHours = tonumber(ctx.worldAgeHours or req.worldAgeHours)
        local wkg = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil

        if wkg and actorID then
            local fact, ref = findActorKnowledgeFact(wkg, actorID, wantBroadcast, req.place, nowHours)
            if not fact and wantBroadcast then
                fact, ref = findActorKnowledgeFact(wkg, actorID, true, nil, nowHours)
            end
            if fact and ref then
                local p = type(fact.payload) == "table" and fact.payload or {}
                local digest = PsychopatzCore and PsychopatzCore.BroadcastDigest or nil
                local recency = (digest and type(digest.ClassifyRecency) == "function")
                    and select(1, digest.ClassifyRecency(fact, nowHours)) or "settled_news"
                local prov = tostring(ref.provenance or fact.provenance or "radio")
                local summary = tostring(p.excerpt or p.claim or p.detail or "Trouble reported nearby.")
                return {
                    available = true,
                    exposed = true,
                    factID = fact.factID,
                    channel = p.channel,
                    show = p.show,
                    theme = p.theme,
                    place = tostring(p.place or topic),
                    claim = tostring(p.claim or summary),
                    excerpt = p.excerpt,
                    valence = tonumber(p.valence) or 0,
                    emotion = p.emotion,
                    recency = recency,
                    summary = summary,
                    kind = tostring(fact.kind or "event"),
                    provenance = prov,
                }
            end
            local lastBcast = (type(wkg.PeekLastBroadcast) == "function") and wkg.PeekLastBroadcast() or nil
            if wantBroadcast or lastBcast ~= nil then
                if wantBroadcast then
                    return {
                        available = false,
                        exposed = false,
                        missedBroadcast = true,
                        lastBroadcastFactID = lastBcast and lastBcast.factID or nil,
                        summary = "Missed it - wasn't near a set.",
                        place = topic,
                        kind = "media.broadcast",
                        provenance = "unknown",
                    }
                end
            end
        end

        local events = type(ctx.worldEvents) == "table" and ctx.worldEvents or nil
        local gossip = type(ctx.gossip) == "table" and ctx.gossip or nil
        if type(events) == "table" and #events > 0 then
            local top = events[1]
            local prov = (top.witnessed == true) and "witnessed" or "rumor"
            return {
                available = true,
                exposed = true,
                summary = tostring(top.summary or top.label or "Trouble reported nearby."),
                place = tostring(top.place or topic),
                kind = tostring(top.kind or "event"),
                provenance = prov,
            }
        end
        if type(gossip) == "table" and #gossip > 0 then
            local g = gossip[1]
            return {
                available = true,
                exposed = true,
                summary = tostring(g.summary or g.text or "Word on the radio sounds grim."),
                place = tostring(g.place or topic),
                kind = "rumor",
                provenance = "rumor",
            }
        end
        return {
            available = false,
            exposed = false,
            summary = "Haven't seen or heard anything solid about that.",
            place = topic,
            kind = "none",
            provenance = "unknown",
        }
    end,
})

return Facts
