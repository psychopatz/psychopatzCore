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

-- Built-in provider 2: core.world_events_intel
Facts.RegisterProvider("core.world_events_intel", {
    owner = "PsychopatzCore",
    priority = 50,
    query = function(ctx, req)
        local topic = tostring((req and (req.place or req.topic)) or "")
        local events = type(ctx.worldEvents) == "table" and ctx.worldEvents or nil
        local gossip = type(ctx.gossip) == "table" and ctx.gossip or nil
        if type(events) == "table" and #events > 0 then
            local top = events[1]
            local prov = (top.witnessed == true) and "witnessed" or "rumor"
            return {
                available = true,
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
                summary = tostring(g.summary or g.text or "Word on the radio sounds grim."),
                place = tostring(g.place or topic),
                kind = "rumor",
                provenance = "rumor",
            }
        end
        return {
            available = false,
            summary = "Haven't seen or heard anything solid about that.",
            place = topic,
            kind = "none",
            provenance = "unknown",
        }
    end,
})

return Facts
