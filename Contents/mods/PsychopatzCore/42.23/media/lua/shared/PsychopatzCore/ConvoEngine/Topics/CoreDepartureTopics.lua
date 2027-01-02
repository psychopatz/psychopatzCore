-- Core ConvoEngine integration for PsychopatzCore.ActorDeparture:
--   * ConvoFactsRegistry provider: "core.departure_schedule"
--   * TurnPipeline fact responder: answers departure schedule Q&A & actions
--   * TopicRegistry topics: core.ask_departure, core.extend_stay,
--     core.dismiss_polite, core.force_leave
--   * TopicRegistry dynamic shortcut provider: "core.departure_shortcuts"
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), <= 290 LOC).

local Departure = require "PsychopatzCore/Actors/PsychopatzActorDeparture"
local Format = require "PsychopatzCore/Actors/PsychopatzActorDeparture_Format"
local Facts = require "PsychopatzCore/ConvoEngine/Facts/ConvoFactsRegistry"
local TurnPipeline = require "PsychopatzCore/ConvoEngine/TurnPipeline"
local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
local Patterns = require "PsychopatzCore/ConvoEngine/Topics/CoreDepartureTopics_Patterns"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Mod = PsychopatzCore.ConvoEngine.CoreDepartureTopics or {}
PsychopatzCore.ConvoEngine.CoreDepartureTopics = Mod

local OWNER = "PsychopatzCore"

local function resolveActorID(ctx)
    if type(ctx) ~= "table" then return nil end
    local id = ctx.actorID or ctx.npcID or ctx.traderID
        or (type(ctx.actor) == "table" and (ctx.actor.actorID or ctx.actor.id))
    return (id ~= nil and tostring(id) ~= "") and tostring(id) or nil
end

local function resolveScheduleForContext(ctx)
    local aid = resolveActorID(ctx)
    if not aid then return nil end
    local client = PsychopatzCore and rawget(PsychopatzCore, "ActorDepartureClient") or nil
    if type(client) == "table" and type(client.GetSchedule) == "function" then
        local snap = client.GetSchedule(aid, ctx, ctx and ctx.worldAgeHours)
        if snap then return snap end
    end
    return Departure.ResolveSchedule(aid, ctx, ctx and ctx.worldAgeHours)
end

local function executeAction(action, ctx, extra)
    local aid = resolveActorID(ctx)
    if not aid then return nil end
    extra = type(extra) == "table" and extra or {}
    local client = PsychopatzCore and rawget(PsychopatzCore, "ActorDepartureClient") or nil
    local opts = {
        mode = ctx and (ctx.conversationMode or ctx.mode) or "in_person",
        channel = ctx and (ctx.channel or ctx.conversationMode or ctx.mode) or "in_person",
        confirmed = extra.confirmed == true or (ctx and ctx.confirmed == true),
        addHours = extra.addHours,
        approval = ctx and (ctx.approval or (type(ctx.relationship) == "table" and ctx.relationship.approval)),
        familiarity = ctx and (ctx.familiarity or (type(ctx.relationship) == "table" and ctx.relationship.familiarity)),
        bondClass = ctx and ctx.bondClass,
        voiceRegister = ctx and ctx.voiceRegister,
        feeling = ctx and ctx.feeling,
        feelingFamily = ctx and ctx.feelingFamily,
    }
    if type(client) == "table" and type(client.RequestAction) == "function" then
        local ok, payload = client.RequestAction(aid, action, opts)
        if type(payload) == "table" then return payload end
        if ok then return { ok = true, dispatched = true } end
    end
    if action == "EXTEND_STAY" then
        return Departure.ExtendStay(aid, opts.addHours, ctx, ctx and ctx.worldAgeHours)
    elseif action == "DISMISS_POLITE" then
        return Departure.DismissPolite(aid, ctx, ctx and ctx.worldAgeHours)
    elseif action == "FORCE_LEAVE" then
        return Departure.ForceDepart(aid, "forced_out", ctx, ctx and ctx.worldAgeHours)
    end
    return nil
end

function Mod.AnswerAskDeparture(ctx)
    local snap = resolveScheduleForContext(ctx)
    if not snap then
        local fallbackSnap = { actorID = resolveActorID(ctx) or "actor", status = "unknown", stage = "settled", kind = "settlement_stop", dialogueDomain = (ctx and ctx.isTrader == true) and "trader" or "actor" }
        return Format.SelectLine("ask_reply", fallbackSnap, ctx, ctx and ctx.worldAgeHours, nil, (fallbackSnap.actorID or "actor") .. ":ask_none")
            or "Not locked to a clock right now - playing it by ear."
    end
    if type(ctx) == "table" then ctx._lastAskedDepartureSchedule = snap.scheduleID end
    return Format.SelectLine("ask_reply", snap, ctx, ctx and ctx.worldAgeHours, nil, snap.actorID .. ":ask")
        or "Still got a little time before we pack up and move on."
end

function Mod.HandleExtendStay(ctx)
    local res = executeAction("EXTEND_STAY", ctx)
    if type(res) == "table" and type(res.text) == "string" and res.text ~= "" then
        return { text = res.text, branch = res.accepted and "DEPARTURE_EXTENDED" or "DEPARTURE_EXTEND_REFUSED" }
    end
    local snap = resolveScheduleForContext(ctx)
    local txt = snap and Format.SelectLine("extend_refuse", snap, ctx, ctx and ctx.worldAgeHours)
        or "Can't hold up the schedule right now."
    return { text = txt, branch = "DEPARTURE_EXTEND_UNAVAILABLE" }
end

function Mod.HandleDismissPolite(ctx)
    local res = executeAction("DISMISS_POLITE", ctx)
    if type(res) == "table" then
        if res.needsConfirmation == true then
            return {
                text = "We haven't squared our deal yet - sure you want to call it off?",
                branch = "DEPARTURE_DISMISS_CONFIRM",
            }
        end
        if type(res.text) == "string" and res.text ~= "" then
            return { text = res.text, branch = "DEPARTURE_RELEASED_POLITE", close = res.close == true }
        end
    end
    return { text = "Alright - safe travels out there.", branch = "DEPARTURE_RELEASED_POLITE", close = true }
end

function Mod.HandleForceLeave(ctx)
    local res = executeAction("FORCE_LEAVE", ctx)
    if type(res) == "table" then
        if type(res.text) == "string" and res.text ~= "" then
            return {
                text = res.text,
                branch = res.ok and "DEPARTURE_FORCED_OUT" or "DEPARTURE_FORCE_REFUSED",
                close = res.close == true,
            }
        end
        if res.reason == "cannot_force_leave_resident" then
            return { text = "I live here - I'm not going anywhere.", branch = "DEPARTURE_FORCE_RESIDENT" }
        elseif res.reason == "in_active_trade" then
            return { text = "Wait your turn - I'm in the middle of a trade.", branch = "DEPARTURE_FORCE_BUSY" }
        elseif res.reason == "not_summoner" then
            return { text = "You didn't call me out here - talk to the one who did.", branch = "DEPARTURE_FORCE_NOT_SUMMONER" }
        end
    end
    return { text = "Public road, pal - I'm not moving just because you said so.", branch = "DEPARTURE_FORCE_REFUSED" }
end

Facts.RegisterProvider("core.departure_schedule", {
    owner = OWNER,
    priority = 70,
    query = function(ctx)
        local snap = resolveScheduleForContext(ctx)
        if not snap then return { available = false, status = "unknown", provenance = "unknown" } end
        local timePhrase, timeHint = Format.FormatRemainingTime(snap.remainingHours, ctx and ctx.worldAgeHours, { departAtHours = snap.departAtHours })
        local disclose = Format.ShouldDiscloseDestination(snap, ctx)
        return {
            available = true,
            scheduleID = snap.scheduleID,
            status = snap.status,
            stage = snap.stage,
            kind = snap.kind,
            remainingHours = snap.remainingHours,
            timePhrase = timePhrase,
            timeHint = timeHint,
            nextDestination = disclose and snap.nextDestination or nil,
            canExtend = snap.canExtend == true,
            canForceLeave = snap.canForceLeave == true,
            turf = snap.turf,
            provenance = "witnessed",
        }
    end,
})

if TurnPipeline and type(TurnPipeline.RegisterFactResponder) == "function" then
    TurnPipeline.RegisterFactResponder("core.departure_schedule", {
        owner = OWNER,
        priority = 82,
        matches = function(ir)
            if type(ir) ~= "table" then return false end
            local a = string.upper(tostring(ir.action or ""))
            local t = string.lower(tostring(ir.topic or ""))
            return t == "departure_schedule" or a == "WHEN_LEAVING"
                or a == "EXTEND_STAY" or a == "DISMISS_POLITE" or a == "FORCE_LEAVE"
        end,
        respond = function(ir, ctx)
            local a = string.upper(tostring(ir.action or ""))
            if a == "EXTEND_STAY" then
                local r = Mod.HandleExtendStay(ctx); return type(r) == "table" and r.text or r
            elseif a == "DISMISS_POLITE" then
                local r = Mod.HandleDismissPolite(ctx); return type(r) == "table" and r.text or r
            elseif a == "FORCE_LEAVE" then
                local r = Mod.HandleForceLeave(ctx); return type(r) == "table" and r.text or r
            end
            return Mod.AnswerAskDeparture(ctx)
        end,
    })
end

function Mod.RegisterTopics()
    if Mod._registered then return true end
    Mod._registered = true
    local P = TopicRegistry.PRIORITY or { TOPIC = 90, DOMAIN = 100 }
    Patterns.Register(OWNER)

    TopicRegistry.Register({
        id = "core.ask_departure",
        owner = OWNER,
        intent = "QUESTION",
        speechAct = "QUESTION",
        topic = "departure_schedule",
        factClass = "departure_schedule",
        branch = "DEPARTURE_SCHEDULE_RECEIVED",
        priority = P.TOPIC + 6,
        handler = function(ctx) return { text = Mod.AnswerAskDeparture(ctx), branch = "DEPARTURE_SCHEDULE_RECEIVED" } end,
    })

    TopicRegistry.Register({
        id = "core.extend_stay",
        owner = OWNER,
        intent = "REQUEST",
        speechAct = "REQUEST",
        topic = "extend_stay",
        factClass = "extend_stay",
        branch = "DEPARTURE_EXTENDED",
        priority = P.TOPIC + 8,
        handler = function(ctx) return Mod.HandleExtendStay(ctx) end,
    })

    TopicRegistry.Register({
        id = "core.dismiss_polite",
        owner = OWNER,
        intent = "REQUEST",
        speechAct = "REQUEST",
        topic = "dismiss_polite",
        factClass = "dismiss_polite",
        branch = "DEPARTURE_RELEASED_POLITE",
        priority = P.TOPIC + 8,
        handler = function(ctx) return Mod.HandleDismissPolite(ctx) end,
    })

    TopicRegistry.Register({
        id = "core.force_leave",
        owner = OWNER,
        intent = "REQUEST",
        speechAct = "REQUEST",
        topic = "force_leave",
        factClass = "force_leave",
        branch = "DEPARTURE_FORCED_OUT",
        priority = P.TOPIC + 9,
        handler = function(ctx) return Mod.HandleForceLeave(ctx) end,
    })

    TopicRegistry.RegisterShortcutProvider("core.departure_shortcuts", {
        owner = OWNER,
        priority = 84,
        surfaces = { "root", "inline", "radio" },
        matches = function(ctx) return resolveScheduleForContext(ctx) ~= nil end,
        collect = function(ctx)
            local snap = resolveScheduleForContext(ctx)
            if not snap or snap.status == "resident" then return nil end
            local out = {}
            local packing = (snap.stage == "packing_up")
            local parentHub = (ctx and ctx.isTrader == true) and "dt.hub.trade_intel" or "semantic_hub.whats_up"
            local askParentHub = nil
            if not packing then askParentHub = parentHub end
            out[#out + 1] = {
                id = "core.shortcut.ask_departure",
                label = packing and "Heading out soon?" or "When are you heading out?",
                text = packing and "Heading out soon?" or "When are you heading out?",
                utterance = "When are you leaving?",
                parentHub = askParentHub,
                band = packing and "urgent" or "topic",
                salience = packing and 90 or 55,
                variant = packing and "warning" or "primary",
                semanticKey = "DEPARTURE:ASK",
                intent = "QUESTION", speechAct = "QUESTION", topic = "departure_schedule",
            }
            local askedRecently = type(ctx) == "table" and ctx._lastAskedDepartureSchedule == snap.scheduleID
            if snap.canExtend == true and (packing or askedRecently) then
                out[#out + 1] = {
                    id = "core.shortcut.extend_stay",
                    label = "Could you hold off leaving a little longer?",
                    text = "Could you hold off leaving a little longer?",
                    utterance = "Can you wait a little longer?",
                    band = packing and "urgent" or "topic",
                    salience = packing and 88 or 60,
                    variant = "primary",
                    semanticKey = "DEPARTURE:EXTEND",
                    intent = "REQUEST", speechAct = "REQUEST", action = "EXTEND_STAY", topic = "extend_stay",
                }
            end
            local hostile = type(ctx) == "table" and (ctx.fedUp == true or ctx.feelingFamily == "aversive")
            if not hostile and (snap.kind == "rendezvous" or snap.kind == "ambient_visit") then
                out[#out + 1] = {
                    id = "core.shortcut.dismiss_polite",
                    label = "We're all set - safe travels.",
                    text = "We're all set - safe travels.",
                    utterance = "We're all set, you can head out.",
                    parentHub = parentHub,
                    salience = 48,
                    variant = "quiet",
                    semanticKey = "DEPARTURE:DISMISS_POLITE",
                    intent = "REQUEST", speechAct = "REQUEST", action = "DISMISS_POLITE", topic = "dismiss_polite",
                }
            end
            if snap.canForceLeave == true and (snap.turf == "player_turf" or snap.turf == "rendezvous") and hostile then
                out[#out + 1] = {
                    id = "core.shortcut.force_leave",
                    label = "You need to leave right now.",
                    text = "You need to leave right now.",
                    utterance = "Leave now.",
                    band = "urgent",
                    salience = 82,
                    variant = "danger",
                    semanticKey = "DEPARTURE:FORCE_LEAVE",
                    intent = "REQUEST", speechAct = "REQUEST", action = "FORCE_LEAVE", topic = "force_leave",
                }
            end
            return out
        end,
    })
    return true
end

Mod.RegisterTopics()

return Mod
