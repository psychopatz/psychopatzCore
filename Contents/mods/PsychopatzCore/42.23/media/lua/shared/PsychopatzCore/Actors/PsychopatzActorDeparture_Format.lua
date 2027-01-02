-- Grounded 1993 Knox Country time phrasing, destination secrecy, hazard detection,
-- and Dialogue pool formatting for PsychopatzCore.ActorDeparture.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), <= 220 LOC).

PsychopatzCore = PsychopatzCore or {}

local Format = PsychopatzCore.ActorDepartureFormat or {}
PsychopatzCore.ActorDepartureFormat = Format

pcall(require, "PsychopatzCore/Dialogue/Social/actor_departure")

local function finite(v, fallback)
    local n = tonumber(v)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then
        return fallback or 0
    end
    return n
end

local function getDialogue()
    local ce = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    if ce and type(ce.Dialogue) == "table" then return ce.Dialogue end
    local ok, loaded = pcall(require, "PsychopatzCore/ConvoEngine/Dialogue")
    return (ok and type(loaded) == "table") and loaded or nil
end

function Format.ResolveTimeOfDayHint(nowHours, departAtHours)
    local nowH = finite(nowHours, -1)
    local depH = finite(departAtHours, -1)
    if nowH < 0 or depH <= nowH then return nil end
    local rem = depH - nowH
    if rem < 0.75 or rem > 16.0 then return nil end
    local gt = type(getGameTime) == "function" and getGameTime() or nil
    local todNow = (gt and type(gt.getTimeOfDay) == "function") and finite(gt:getTimeOfDay(), -1) or -1
    if todNow < 0 then
        todNow = (nowH % 24)
    end
    local todDep = (todNow + rem) % 24
    if todNow < 18.5 and todDep >= 18.0 and todDep <= 21.5 and rem <= 6.0 then
        return "before dark"
    end
    if (todNow >= 19.0 or todNow < 5.0) and todDep >= 5.0 and todDep <= 8.5 and rem <= 12.0 then
        return "till first light"
    end
    if todNow >= 21.0 and todDep >= 6.0 and todDep <= 10.0 and rem <= 13.0 then
        return "till morning"
    end
    return nil
end

function Format.FormatRemainingTime(remainingHours, nowHours, opts)
    opts = type(opts) == "table" and opts or {}
    local rem = math.max(0, finite(remainingHours, 0))
    local hint = opts.allowHint ~= false
        and Format.ResolveTimeOfDayHint(nowHours, (nowHours and (finite(nowHours, 0) + rem)) or opts.departAtHours)
        or nil

    if rem <= 0.15 then
        return "any minute now", hint
    elseif rem <= 0.35 then
        return "about fifteen minutes", hint
    elseif rem <= 0.65 then
        return "about half an hour", hint
    elseif rem <= 1.15 then
        return "about an hour", hint
    elseif rem <= 1.75 then
        return "an hour and a half", hint
    elseif rem <= 2.65 then
        return "a couple hours", hint
    elseif rem <= 5.5 then
        if hint then return hint, hint end
        return "a few hours", nil
    elseif rem <= 10.5 then
        if hint then return hint, hint end
        return "most of the day", nil
    end
    if hint then return hint, hint end
    return "until tomorrow", nil
end

function Format.ShouldDiscloseDestination(schedule, ctx)
    if type(schedule) ~= "table" then return false end
    local dest = schedule.nextDestination
    if type(dest) ~= "string" or dest == "" then return false end
    ctx = type(ctx) == "table" and ctx or {}
    if schedule.isPublicRoute == true or schedule.kind == "rendezvous" then
        return true
    end
    local rel = type(ctx.relationship) == "table" and ctx.relationship or {}
    local approval = finite(ctx.approval ~= nil and ctx.approval or rel.approval, 0)
    local familiarity = finite(ctx.familiarity ~= nil and ctx.familiarity or rel.familiarity, 0)
    local state = string.lower(tostring(ctx.relationshipState or rel.state or ""))
    if state == "enemy" or state == "hostile" or approval <= -5 or ctx.fedUp == true then
        return false
    end
    local bondClass = string.lower(tostring(ctx.bondClass or (type(rel.bond) == "table" and rel.bond.class) or "none"))
    if bondClass == "family" or bondClass == "lover" or bondClass == "friend" then
        return true
    end
    if approval >= 10 or familiarity >= 5 then
        return true
    end
    return false
end

function Format.DetectSevereHazard(ctx)
    ctx = type(ctx) == "table" and ctx or {}
    if type(ctx.hazardKind) == "string" and ctx.hazardKind ~= "" then
        return true, ctx.hazardKind
    end
    if ctx.severeHazard == true then
        return true, "storm"
    end
    if ctx.severeHazard == false then
        return false, nil
    end
    local obs = PsychopatzCore and PsychopatzCore.VanillaEventObserver or nil
    if obs and type(obs.GetHelicopterState) == "function" then
        local okH, st = pcall(obs.GetHelicopterState)
        if okH and type(st) == "table" and st.active == true then
            return true, "chopper"
        end
    end
    if type(getWorld) == "function" then
        local okW, w = pcall(getWorld)
        local heli = (okW and w and type(w.getHelicopter) == "function") and w:getHelicopter() or nil
        if heli and type(heli.isActive) == "function" then
            local okA, act = pcall(heli.isActive, heli)
            if okA and act == true then return true, "chopper" end
        end
    end
    if type(getClimateManager) == "function" then
        local okC, cm = pcall(getClimateManager)
        if okC and cm then
            local snow = (type(cm.getSnowStrength) == "function" and finite(cm:getSnowStrength(), 0))
                or (type(cm.getSnowIntensity) == "function" and finite(cm:getSnowIntensity(), 0)) or 0
            local wind = (type(cm.getWindPower) == "function" and finite(cm:getWindPower(), 0))
                or (type(cm.getWindIntensity) == "function" and finite(cm:getWindIntensity(), 0)) or 0
            local rain = (type(cm.getPrecipitationIntensity) == "function" and finite(cm:getPrecipitationIntensity(), 0))
                or (type(cm.getRainIntensity) == "function" and finite(cm:getRainIntensity(), 0)) or 0
            if snow >= 0.65 and wind >= 0.55 then
                return true, "blizzard"
            end
            if rain >= 0.70 or (rain >= 0.45 and wind >= 0.55) then
                return true, "storm"
            end
        end
    end
    return false, nil
end

function Format.BuildDialogueContext(schedule, ctx, nowHours)
    schedule = type(schedule) == "table" and schedule or {}
    ctx = type(ctx) == "table" and ctx or {}
    local rel = type(ctx.relationship) == "table" and ctx.relationship or {}
    local approval = finite(ctx.approval ~= nil and ctx.approval or rel.approval, 0)
    local timePhrase, timeHint = Format.FormatRemainingTime(schedule.remainingHours, nowHours, {
        departAtHours = schedule.departAtHours,
    })
    local disclose = Format.ShouldDiscloseDestination(schedule, ctx)
    local destName = disclose and tostring(schedule.nextDestination) or nil
    local hasHazard, hazardKind = Format.DetectSevereHazard(ctx)

    local stance = ctx.stance
    if not stance then
        if approval >= 12 or ctx.feelingFamily == "positive" then stance = "positive"
        elseif approval <= -8 or ctx.feelingFamily == "aversive" then stance = "negative"
        else stance = "neutral" end
    end

    local dCtx = {
        actorID = schedule.actorID or ctx.actorID or ctx.npcID,
        role = ctx.role or ctx.traderRole or (schedule.dialogueDomain == "trader" and "trader" or "survivor"),
        channel = ctx.channel or ctx.conversationMode or ctx.mode or "in_person",
        voiceRegister = ctx.voiceRegister,
        feeling = ctx.feeling or "calm",
        feelingFamily = ctx.feelingFamily or "baseline",
        feelingIntensity = ctx.feelingIntensity or "mild",
        stance = stance,
        bondClass = ctx.bondClass or (type(rel.bond) == "table" and rel.bond.class) or "none",
        bondKind = ctx.bondKind or (type(rel.bond) == "table" and rel.bond.kind) or nil,
        isEstranged = ctx.isEstranged == true or (type(rel.bond) == "table" and rel.bond.estranged == true),
        scheduleKind = schedule.kind or "settlement_stop",
        scheduleStage = schedule.stage or "settled",
        scheduleStatus = schedule.status or "parked",
        hasDestination = destName ~= nil,
        hazardKind = hasHazard and hazardKind or nil,
        raining = (hazardKind == "storm") or ctx.raining == true,
        snowing = (hazardKind == "blizzard") or ctx.snowing == true,
    }
    local tokens = {
        ["slot.time_phrase"] = timePhrase,
        ["slot.destination"] = destName,
        ["slot.time_hint"] = timeHint,
        ["scene.location"] = destName or ctx.locationName,
    }
    return dCtx, tokens
end

function Format.SelectLine(poolSuffix, schedule, ctx, nowHours, extraTokens, salt)
    local dlg = getDialogue()
    if not dlg or type(dlg.Select) ~= "function" then return nil end
    local dCtx, tokens = Format.BuildDialogueContext(schedule, ctx, nowHours)
    if type(extraTokens) == "table" then
        for k, v in pairs(extraTokens) do tokens[k] = v end
    end
    local seed = tostring(salt or ((schedule and schedule.actorID or "actor") .. ":" .. tostring(poolSuffix)))
    if type(schedule) == "table" and schedule.dialogueDomain == "trader" then
        local dtPool = "dt.trader.departure." .. tostring(poolSuffix)
        if type(dlg.HasPool) == "function" and dlg.HasPool(dtPool) then
            local line = dlg.Select(dtPool, dCtx, tokens, seed)
            if type(line) == "string" and line ~= "" then return line end
        end
    end
    local corePool = "actor.departure." .. tostring(poolSuffix)
    if type(dlg.HasPool) == "function" and dlg.HasPool(corePool) then
        local line = dlg.Select(corePool, dCtx, tokens, seed)
        if type(line) == "string" and line ~= "" then return line end
    end
    return nil
end

return Format
