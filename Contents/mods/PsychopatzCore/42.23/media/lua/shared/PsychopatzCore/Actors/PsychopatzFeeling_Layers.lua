-- Static fallback layers (relationship, world, personality baseline) for PsychopatzCore.Feeling.
-- Internal cohesive slice owned by PsychopatzCore.Feeling (0 save bytes).
-- Kahlua2-safe Lua 5.1.

local Layers = {}

local function normLower(v)
    if type(v) ~= "string" then return "" end
    local s = string.lower(v)
    s = string.gsub(s, "^%s+", "")
    return (string.gsub(s, "%s+$", ""))
end

function Layers.ResolveFallback(axes, context, reasons)
    local agg = tonumber(axes.aggression) or 50
    local bra = tonumber(axes.bravery) or 50
    local cmp = tonumber(axes.compassion) or 50
    local soc = tonumber(axes.sociability) or 50
    local loy = tonumber(axes.loyalty) or 50

    local rel = type(context.relationship) == "table" and context.relationship or {}
    local app = tonumber(context.approval ~= nil and context.approval or rel.approval) or 0
    local resp = tonumber(context.respect ~= nil and context.respect or rel.respect) or 0
    local fam = tonumber(context.effectiveFamiliarity or context.familiarity or rel.familiarity) or 0
    local relState = normLower(context.relationshipState or rel.state or "")
    local bondClass = normLower(context.bondClass or (type(rel.bond) == "table" and rel.bond.class) or "")
    local patience = normLower(context.patienceLevel or "")
    local hostility = tonumber(context.hostilityCount) or 0
    local fedUp = context.fedUp == true or context.fed_up == true

    -- Layer 2: Directed relationship & session patience
    if fedUp or hostility >= 2 then
        reasons[#reasons + 1] = fedUp and "rel:fed_up" or ("rel:hostility_" .. tostring(hostility))
        return "angry", (fedUp or hostility >= 3) and "strong" or "moderate", "suspicious", "relationship"
    elseif context.guilty == true then
        reasons[#reasons + 1] = "ctx:guilty"
        return "guilty", "moderate", nil, "relationship"
    elseif context.disgusted == true then
        reasons[#reasons + 1] = "ctx:disgusted"
        return "disgust", "moderate", nil, "relationship"
    elseif app <= -50 or relState == "enemy" then
        reasons[#reasons + 1] = "rel:hostile(app=" .. tostring(math.floor(app)) .. ")"
        local f = (resp <= -35) and "disgust" or "angry"
        local sec = (resp <= -35) and "angry" or "suspicious"
        return f, (app <= -70) and "strong" or "moderate", sec, "relationship"
    elseif app <= -20 then
        reasons[#reasons + 1] = "rel:wary(app=" .. tostring(math.floor(app)) .. ")"
        local f = (agg >= 60 or patience == "low" or patience == "exhausted") and "annoyed" or "suspicious"
        return f, (app <= -35) and "moderate" or "mild", (f == "annoyed") and "suspicious" or "annoyed", "relationship"
    elseif patience == "exhausted" or context.annoyed == true then
        reasons[#reasons + 1] = "session:patience_low"
        return "annoyed", (patience == "exhausted") and "moderate" or "mild", nil, "relationship"
    elseif bondClass == "lover" and app >= 40 then
        reasons[#reasons + 1] = "rel:lover_bond"
        return "flirty", (app >= 75) and "strong" or "moderate", "happy", "relationship"
    elseif app >= 55 and fam >= 35 then
        reasons[#reasons + 1] = "rel:favorite(app=" .. tostring(math.floor(app)) .. ")"
        local f = (resp >= 55 and loy >= 60) and "grateful" or "happy"
        local sec = (f == "grateful") and "happy" or ((soc >= 68) and "flirty" or "grateful")
        return f, (app >= 75) and "strong" or "moderate", sec, "relationship"
    elseif app >= 25 then
        reasons[#reasons + 1] = "rel:friendly(app=" .. tostring(math.floor(app)) .. ")"
        return (resp >= 45) and "proud" or "happy", "mild", nil, "relationship"
    end

    -- Layer 3: Physical & world survival context
    local mood = normLower(context.mood or "")
    if context.panicked == true or context.threatened == true or mood == "panicked" then
        reasons[#reasons + 1] = "world:threat"
        local f = (bra >= 72) and "angry" or "afraid"
        return f, "strong", (f == "angry") and "afraid" or "suspicious", "world"
    elseif context.grieving == true or mood == "sad" or mood == "unhappy" then
        reasons[#reasons + 1] = "world:sad"
        return "sad", context.grieving == true and "strong" or "moderate", nil, "world"
    elseif context.injured == true or context.speakerInjured == true then
        reasons[#reasons + 1] = "world:injured"
        return (bra <= 45) and "afraid" or "annoyed", "moderate", "sad", "world"
    elseif context.hungry == true or context.thirsty == true or context.tired == true then
        reasons[#reasons + 1] = "world:survival_strain"
        return (cmp >= 60) and "sad" or "annoyed", "mild", nil, "world"
    end

    -- Layer 4: 7-axis personality baseline
    if fam < 15 and (soc <= 38 or agg >= 65) then
        reasons[#reasons + 1] = "axis:guarded_stranger"
        return "suspicious", "mild", nil, "baseline"
    elseif soc >= 68 and agg <= 45 then
        reasons[#reasons + 1] = "axis:warm_baseline"
        return "happy", "mild", nil, "baseline"
    elseif bra >= 70 and loy >= 65 and resp >= 20 then
        reasons[#reasons + 1] = "axis:proud_baseline"
        return "proud", "mild", nil, "baseline"
    end
    reasons[#reasons + 1] = "baseline:calm"
    return "calm", "mild", nil, "baseline"
end

function Layers.ComposeWithOpener(Dialogue, poolID, ctx, tokens, seed, opts)
    opts = type(opts) == "table" and opts or {}
    local body, vid = Dialogue.Select(poolID, ctx, tokens, seed)
    if type(body) ~= "string" or body == "" or opts.allowOpener == false or not Dialogue.HasPool("feeling.opener") then
        return body, vid, nil
    end
    local pool = Dialogue._pools and Dialogue._pools[poolID] or nil
    if pool and vid and opts.forceOpener ~= true then
        for i = 1, #(pool.variants or {}) do
            local v = pool.variants[i]
            if v and v.id == vid and type(v.when) == "table" and v.when.feeling ~= nil then return body, vid, nil end
        end
    end
    if normLower(ctx and ctx.feeling or "calm") == "calm" and opts.forceOpener ~= true then return body, vid, nil end
    local opener, openerVid = Dialogue.Select("feeling.opener", ctx, tokens, tostring(seed or poolID) .. ":opener")
    if type(opener) == "string" and opener ~= "" then return Dialogue.JoinClauses({ opener, body }), vid, openerVid end
    return body, vid, nil
end

function Layers.FormatTrace(resolved)
    if type(resolved) ~= "table" then return "[FEELING] feeling=calm(mild) src=baseline" end
    local sec = resolved.secondaryFeeling and (" secondary=" .. tostring(resolved.secondaryFeeling)) or ""
    local padTxt = type(resolved.pad) == "table"
        and string.format(" pad=(V=%.0f,A=%.0f,D=%.0f)", tonumber(resolved.pad.v) or 0, tonumber(resolved.pad.a) or 0, tonumber(resolved.pad.d) or 0) or ""
    local r = (type(resolved.reasons) == "table" and #resolved.reasons > 0) and (" reasons=[" .. table.concat(resolved.reasons, ",") .. "]") or ""
    return string.format("[FEELING] feeling=%s(%s) fam=%s%s%s src=%s%s",
        tostring(resolved.feeling or "calm"), tostring(resolved.feelingIntensity or "mild"),
        tostring(resolved.feelingFamily or "baseline"), sec, padTxt, tostring(resolved.source or "baseline"), r)
end

function Layers.TouchOrder(store, order, key, maxEntries)
    for i = 1, #order do
        if order[i] == key then table.remove(order, i); break end
    end
    order[#order + 1] = key
    while #order > maxEntries do
        local evict = table.remove(order, 1)
        if evict then store[evict] = nil end
    end
end

function Layers.PurgeByPrefix(store, order, prefix)
    for i = #order, 1, -1 do
        local k = order[i]
        if string.sub(k, 1, #prefix) == prefix then store[k] = nil; table.remove(order, i) end
    end
end

function Layers.ReadActiveStimulus(Feeling, actorKey, targetKey, nowHours)
    if actorKey == "" or #Feeling._stimulusOrder == 0 then return nil end
    local key = tostring(actorKey) .. "::" .. tostring(targetKey or "*")
    local entry = Feeling._stimuli[key]
    if not entry and targetKey and targetKey ~= "*" then
        key = tostring(actorKey) .. "::*"
        entry = Feeling._stimuli[key]
    end
    if not entry then return nil end
    local age = math.max(0, (tonumber(nowHours) or 0) - (tonumber(entry.recordedAt) or 0))
    local ttl = tonumber(entry.ttlHours) or Feeling.DEFAULT_TTL_HOURS
    if age >= ttl then Feeling._stimuli[key] = nil; return nil end
    local rank = Feeling.INTENSITY_RANK[entry.intensity] or 2
    if age >= ttl * 0.65 and rank > 1 then rank = rank - 1 end
    return {
        feeling = entry.feeling, intensity = Feeling.RANK_TO_INTENSITY[rank] or "mild",
        secondary = entry.secondary, reason = entry.reason, actID = entry.actID, ageHours = age,
    }
end

return Layers
