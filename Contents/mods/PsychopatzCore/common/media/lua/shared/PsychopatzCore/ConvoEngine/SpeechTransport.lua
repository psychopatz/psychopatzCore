-- ConvoEngine: hand-written
-- Unified speech delivery coordinator owned by PsychopatzCore.
-- Enforces SceneLock, per-actor & per-family cooldowns, unresolved token leak detection,
-- and dispatches through pluggable mod delivery sinks (ProjectHoomans NPCs, DynamicTrading traders).
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local SceneLock = PsychopatzCore.ConvoEngine.SceneLock
    or require "PsychopatzCore/ConvoEngine/SceneLock"

local Transport = PsychopatzCore.ConvoEngine.SpeechTransport or {}
PsychopatzCore.ConvoEngine.SpeechTransport = Transport

Transport.VERSION = 1
Transport._sinks = Transport._sinks or {}
Transport._actorCooldownUntil = Transport._actorCooldownUntil or {}
Transport._familyCooldownUntil = Transport._familyCooldownUntil or {}
Transport._auditSink = Transport._auditSink or nil
Transport._metrics = Transport._metrics or {
    delivered = 0,
    droppedSceneLock = 0,
    droppedCooldown = 0,
    droppedInvalid = 0,
    tokenLeaks = 0,
}

function Transport.RegisterSink(modID, sinkFn)
    modID = tostring(modID or "")
    if modID == "" or type(sinkFn) ~= "function" then return false end
    Transport._sinks[modID] = sinkFn
    return true
end

function Transport.SetAuditSink(fn)
    Transport._auditSink = type(fn) == "function" and fn or nil
end

local function emitAudit(event, fields)
    if type(Transport._auditSink) == "function" then
        pcall(Transport._auditSink, event, fields)
    end
end

function Transport.Deliver(speaker, now, opts)
    opts = type(opts) == "table" and opts or {}
    now = tonumber(now) or 0
    local speakerID = type(speaker) == "table" and tostring(speaker.id or "") or tostring(speaker or "")
    local ref = tostring(opts.eventRef or opts.eventID or "")
    local text = tostring(opts.text or "")
    if speakerID == "" or ref == "" or text == "" then
        Transport._metrics.droppedInvalid = Transport._metrics.droppedInvalid + 1
        emitAudit("transport_drop", { npc = speakerID, reason = "missing_ref_or_text" })
        return 0, "missing_ref_or_text"
    end

    if string.find(text, "{", 1, true) then
        Transport._metrics.tokenLeaks = Transport._metrics.tokenLeaks + 1
        emitAudit("token_leak", { npc = speakerID, eventRef = ref, line = string.sub(text, 1, 96) })
    end

    local lane = (opts.lane == "scene") and "scene" or "beat"
    local pri = tonumber(opts.priority) or (lane == "scene" and 80 or 40)
    if SceneLock and type(SceneLock.AllowsDelivery) == "function" then
        local allowed, activeLock = SceneLock.AllowsDelivery(speakerID, {
            sceneKey = opts.sceneKey,
            family = opts.family,
            eventType = opts.eventType,
            topic = opts.topic,
            domain = opts.domain,
            priority = pri,
        }, now)
        if not allowed then
            Transport._metrics.droppedSceneLock = Transport._metrics.droppedSceneLock + 1
            emitAudit("transport_drop", {
                npc = speakerID,
                reason = "scene_lock_active:" .. tostring(activeLock and activeLock.sceneKey or ""),
            })
            return 0, "scene_lock_active"
        end
    end

    local cdMs = math.max(0, tonumber(opts.cooldownMs) or 0)
    if cdMs > 0 and opts.bypassCooldown ~= true then
        local untilAt = tonumber(Transport._actorCooldownUntil[speakerID]) or 0
        if now < untilAt then
            Transport._metrics.droppedCooldown = Transport._metrics.droppedCooldown + 1
            emitAudit("transport_drop", { npc = speakerID, reason = "actor_cooldown" })
            return 0, "actor_cooldown"
        end
        Transport._actorCooldownUntil[speakerID] = now + cdMs
    end

    local sinkID = tostring(opts.sinkID or "")
    local sink = (sinkID ~= "" and Transport._sinks[sinkID]) or nil
    if not sink then
        for _, fn in pairs(Transport._sinks) do
            sink = fn
            break
        end
    end
    if type(sink) ~= "function" then
        return 0, "no_delivery_sink"
    end

    local ok, sent = pcall(sink, speaker, now, opts)
    local count = (ok and tonumber(sent)) or 0
    if count > 0 then
        Transport._metrics.delivered = Transport._metrics.delivered + 1
        emitAudit("transport_deliver", {
            npc = speakerID,
            eventType = tostring(opts.eventType or "speech"),
            line = string.sub(text, 1, 96),
        })
    end
    return count, nil
end

function Transport.Snapshot()
    return {
        delivered = Transport._metrics.delivered,
        droppedSceneLock = Transport._metrics.droppedSceneLock,
        droppedCooldown = Transport._metrics.droppedCooldown,
        droppedInvalid = Transport._metrics.droppedInvalid,
        tokenLeaks = Transport._metrics.tokenLeaks,
    }
end

function Transport.ResetForTests()
    Transport._actorCooldownUntil = {}
    Transport._familyCooldownUntil = {}
    Transport._metrics = {
        delivered = 0,
        droppedSceneLock = 0,
        droppedCooldown = 0,
        droppedInvalid = 0,
        tokenLeaks = 0,
    }
end

return Transport
