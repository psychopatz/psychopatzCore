-- Stay extension, polite early release, and force-leave / 3-strike storm-out
-- action executors for PsychopatzCore.ActorDeparture.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), <= 210 LOC).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Format = require "PsychopatzCore/Actors/PsychopatzActorDeparture_Format"
local DialogueFlow = require "PsychopatzCore/ConvoEngine/DialogueFlow"
local SocialConsequences = require "PsychopatzCore/Actors/PsychopatzSocialConsequences"

local M = {}

local EXTEND_OUTCOMES = {
    {
        id = "ACCEPT",
        baseWeight = 32,
        axes = { forgiveness = 0.25, sociability = 0.20, compassion = 0.15 },
        standing = { approval = 0.8, familiarity = 0.3 },
        pad = { v = 0.35 },
    },
    {
        id = "REFUSE",
        baseWeight = 28,
        axes = { aggression = 0.25, materialism = 0.15 },
        standing = { approval = -0.9 },
        pad = { v = -0.40 },
        urgency = { busy = 25, exhausted = 20, injured = 20 },
    },
}

local FORCE_OUTCOMES = {
    {
        id = "COMPLY",
        baseWeight = 60,
        axes = { aggression = -0.20, bravery = -0.10 },
        standing = { approval = 0.6 },
    },
    {
        id = "ESCALATE",
        baseWeight = 0,
        axes = { aggression = 0.45, bravery = 0.35 },
        standing = { approval = -1.2 },
        gates = {
            { field = "approval", op = "<=", value = -35 },
        },
    },
}

function M.Attach(Departure, I)
    local clamp = PC_Util.clamp
    local finite = I.finite
    local worldAge = I.worldAge
    local cacheKey = I.cacheKey
    local emitEvent = I.emitEvent

    function Departure.ExtendStay(actorID, addHours, ctx, nowHours)
        ctx = type(ctx) == "table" and ctx or {}
        local nowH = worldAge(nowHours)
        local snap, prov = Departure.ResolveSchedule(actorID, ctx, nowH)
        if not snap or not prov or not prov.extend then
            return { ok = false, accepted = false, reason = "no_active_schedule" }
        end
        if snap.canExtend ~= true or snap.extendedCount >= 1 then
            local txt = Format.SelectLine("extend_refuse", snap, ctx, nowH, nil, actorID .. ":ext_cap")
            return { ok = true, accepted = false, reason = "already_extended", text = txt, schedule = snap }
        end
        local delta = clamp(finite(addHours, Departure.DEFAULT_EXTEND_HOURS), 0.25, 4.0)
        local accepted = ctx.forceAccept == true
        if not accepted then
            local picked = DialogueFlow and type(DialogueFlow.ResolveUtilityOutcome) == "function"
                and DialogueFlow.ResolveUtilityOutcome(EXTEND_OUTCOMES, ctx,
                    ctx.seed or (actorID .. ":ext:" .. tostring(math.floor(nowH))))
                or nil
            accepted = (type(picked) == "table" and picked.id == "ACCEPT") or (picked == nil)
        end
        if not accepted then
            local txt = Format.SelectLine("extend_refuse", snap, ctx, nowH, nil, actorID .. ":ext_ref")
            return { ok = true, accepted = false, reason = "refused", text = txt, schedule = snap }
        end
        local okE, newDep, err = PC_Util.safeBoundary(
            "ActorDeparture.Extend:" .. prov.id, prov.extend, actorID, delta, ctx, nowH
        )
        if not okE or newDep == false then
            local txt = Format.SelectLine("extend_refuse", snap, ctx, nowH, nil, actorID .. ":ext_err")
            return { ok = false, accepted = false, reason = tostring(err or "extend_failed"), text = txt, schedule = snap }
        end
        local ck = cacheKey(snap)
        Departure._extensionCache:Put(ck, snap.extendedCount + 1)
        snap.departAtHours = tonumber(newDep) or ((snap.departAtHours or nowH) + delta)
        snap.remainingHours = snap.departAtHours - nowH
        snap.totalHours = (snap.totalHours or Departure.DEFAULT_ACTOR_STOP_HOURS) + delta
        snap.extendedCount = snap.extendedCount + 1
        snap.canExtend = false
        snap.stage = Departure.ComputeStage(snap.remainingHours, snap.totalHours)
        local prev = Departure._stageCache:Get(ck)
        Departure._stageCache:Put(ck, {
            stage = snap.stage,
            lastAt = nowH,
            radioWarned = prev and prev.radioWarned == true or false,
        })
        local txt = Format.SelectLine("extend_accept", snap, ctx, nowH, nil, actorID .. ":ext_ok")
        emitEvent("extended", snap, { addHours = delta, newDepartAtHours = snap.departAtHours })
        return {
            ok = true, accepted = true, status = "extended",
            newDepartAtHours = snap.departAtHours, text = txt, schedule = snap,
        }
    end

    function Departure.DismissPolite(actorID, ctx, nowHours)
        ctx = type(ctx) == "table" and ctx or {}
        local nowH = worldAge(nowHours)
        local snap, prov = Departure.ResolveSchedule(actorID, ctx, nowH)
        if not snap or not prov or not prov.depart then
            return { ok = false, reason = "no_active_schedule" }
        end
        if snap.status == "resident" or snap.canForceLeave == false then
            return { ok = false, reason = "cannot_dismiss_resident" }
        end
        if snap.kind == "rendezvous" and snap.obligationsUnmet == true
            and snap.status ~= "en_route" and ctx.confirmed ~= true
        then
            return { ok = false, needsConfirmation = true, reason = "obligations_unmet", schedule = snap }
        end
        local okD, detail = PC_Util.safeBoundary(
            "ActorDeparture.DismissPolite:" .. prov.id, prov.depart, actorID, "released_polite", ctx, nowH
        )
        if not okD or detail == false then
            return { ok = false, reason = "dismiss_failed", schedule = snap }
        end
        Departure._stageCache:Put(cacheKey(snap), { stage = "rolling_out", lastAt = nowH, radioWarned = true })
        local _, txt = Departure.EmitBark("released_polite", snap, ctx, nowH)
        emitEvent("departed", snap, { reason = "released_polite", detail = detail })
        return {
            ok = true, status = "released_polite", text = txt, close = true,
            clearAutoRendezvousPin = (snap.kind == "rendezvous"), schedule = snap,
        }
    end

    function Departure.ForceDepart(actorID, reason, ctx, nowHours)
        ctx = type(ctx) == "table" and ctx or {}
        reason = (reason == "social_walkaway") and "social_walkaway" or "forced_out"
        local nowH = worldAge(nowHours)
        local snap, prov = Departure.ResolveSchedule(actorID, ctx, nowH)
        if not snap or not prov or not prov.depart then
            return { ok = false, reason = "no_active_schedule" }
        end
        if snap.status == "resident" or snap.canForceLeave == false then
            return { ok = false, refused = true, reason = "cannot_force_leave_resident", schedule = snap }
        end
        if reason == "forced_out" then
            if snap.inActiveTrade == true then
                return { ok = false, refused = true, reason = "in_active_trade", schedule = snap }
            end
            if snap.kind == "rendezvous" and snap.summonerPlayerKey and ctx.playerKey
                and tostring(snap.summonerPlayerKey) ~= tostring(ctx.playerKey)
                and tostring(snap.summonerPlayerKey) ~= "player:local"
                and tostring(ctx.playerKey) ~= "player:local"
            then
                return { ok = false, refused = true, reason = "not_summoner", schedule = snap }
            end
            if snap.turf == "public_settlement" then
                local txt = Format.SelectLine("public_ground_refuse", snap, ctx, nowH, nil, actorID .. ":pub_ref")
                return {
                    ok = false, refused = true, status = "public_ground_refuse",
                    reason = "public_ground_refuse", text = txt, recordHostileStrike = true, schedule = snap,
                }
            end
            if ctx.allowHostileEscalation == true and DialogueFlow
                and type(DialogueFlow.ResolveUtilityOutcome) == "function"
            then
                local picked = DialogueFlow.ResolveUtilityOutcome(FORCE_OUTCOMES, ctx, actorID .. ":force")
                if type(picked) == "table" and picked.id == "ESCALATE" then
                    local txt = Format.SelectLine("public_ground_refuse", snap, ctx, nowH, nil, actorID .. ":esc")
                    return {
                        ok = false, refused = true, escalated = true, status = "aggro",
                        reason = "hostile_escalation", text = txt, schedule = snap,
                    }
                end
            end
        end
        local hasHazard, hazardKind = Format.DetectSevereHazard(ctx)
        local conseqKey = (reason == "forced_out") and (hasHazard and "forced_out_weather" or "forced_out") or nil
        local delta = conseqKey and SocialConsequences.ComputeDelta(ctx.actor or { id = actorID }, conseqKey) or nil
        local blockHours = tonumber(ctx.reentryBlockHours) or Departure.DEFAULT_REENTRY_BLOCK_HOURS
        Departure.SetReentryBlock(snap.groupKey, ctx.scopeKey or snap.turf, nowH + blockHours)
        Departure.SetReentryBlock(snap.actorID, ctx.scopeKey or snap.turf, nowH + blockHours)
        Departure._stageCache:Put(cacheKey(snap), { stage = "rolling_out", lastAt = nowH, radioWarned = true })

        local poolSuffix = (reason == "social_walkaway") and "bad_mood"
            or (hasHazard and "forced_out_weather" or "forced_out")
        local _, txt = Departure.EmitBark(poolSuffix, snap, ctx, nowH)
        local okD, detail = PC_Util.safeBoundary(
            "ActorDeparture.ForceDepart:" .. prov.id, prov.depart, actorID, reason, ctx, nowH
        )
        if not okD or detail == false then
            return { ok = false, reason = "force_depart_failed", schedule = snap }
        end
        emitEvent("departed", snap, {
            reason = reason, consequence = conseqKey, delta = delta,
            hazardKind = hazardKind, detail = detail,
        })
        return {
            ok = true, status = reason, consequenceEvent = conseqKey, socialDelta = delta,
            hazardKind = hazardKind, text = txt, close = true,
            clearAutoRendezvousPin = (snap.kind == "rendezvous"),
            reentryBlockedUntil = nowH + blockHours, schedule = snap,
        }
    end
end

return M
