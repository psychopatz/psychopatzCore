-- Built-in declarative social-act stimulus rules for PsychopatzCore.Feeling.
-- Internal cohesive slice owned by PsychopatzCore.Feeling (0 save bytes).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero goto).

local Stimuli = {}

local function normLower(v)
    if type(v) ~= "string" then return "" end
    local s = string.lower(v)
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

-- Declarative stimulus -> feeling transition rules modulated by 7-axis
-- personality and directed relationship standing.
function Stimuli.Evaluate(actID, axes, rel, opts)
    axes = type(axes) == "table" and axes or {}
    rel = type(rel) == "table" and rel or {}
    opts = type(opts) == "table" and opts or {}

    local agg = tonumber(axes.aggression) or 50
    local bra = tonumber(axes.bravery) or 50
    local cmp = tonumber(axes.compassion) or 50
    local frg = tonumber(axes.forgiveness) or 50
    local soc = tonumber(axes.sociability) or 50
    local mat = tonumber(axes.materialism) or 50

    local app = tonumber(rel.approval) or 0
    local resp = tonumber(rel.respect) or 0
    local hostility = tonumber(opts.hostilityCount) or 0
    local fedUp = opts.fedUp == true
    local patience = normLower(opts.patienceLevel or "")
    local kind = normLower(opts.insultKind or opts.offenseKind or "")

    if actID == "HATE_SPEECH" or kind == "hate_speech" then
        return "disgust", "strong", "angry", "stimulus:hate_speech"
    end

    if actID == "VILE_HARASSMENT" or kind == "vile_harassment" then
        if bra <= 35 and agg < 50 then
            return "disgust", "strong", "afraid", "stimulus:vile_harassment_timid"
        end
        if agg >= 72 and hostility >= 2 then
            return "angry", "strong", "disgust", "stimulus:vile_harassment_rage"
        end
        return "disgust", "strong", "angry", "stimulus:vile_harassment"
    end

    if actID == "SWEAR_VENT" then
        if cmp >= 60 then
            return "calm", "mild", "sad", "stimulus:swear_vent_empathy"
        end
        return "calm", "mild", nil, "stimulus:swear_vent"
    end

    if actID == "INSULT" or actID == "HOSTILE_REMARK" or actID == "MOCK" then
        local sev = normLower(opts.insultSeverity or opts.severity or "")
        local bClass = normLower(opts.bondClass or (type(rel.bond) == "table" and rel.bond.class) or "")
        local bKind = normLower(opts.bondKind or (type(rel.bond) == "table" and rel.bond.kind) or "")
        local estranged = opts.isEstranged == true or (type(rel.bond) == "table" and rel.bond.estranged == true)
        if not estranged and (bKind == "son" or bKind == "daughter" or bKind == "grandson" or bKind == "granddaughter") and hostility <= 1 then
            return (cmp >= 55 and "sad" or "angry"), "moderate", (cmp >= 55 and "angry" or "sad"), "stimulus:parent_hurt_authority"
        end
        if not estranged and bClass == "lover" and bKind ~= "ex_lover" and hostility <= 1 then
            return "sad", "moderate", "angry", "stimulus:lover_hurt"
        end
        if fedUp or hostility >= 2 or agg >= 60 or sev == "severe" then
            local inten = (fedUp or agg >= 70 or hostility >= 3 or sev == "severe") and "strong" or "moderate"
            return "angry", inten, "suspicious", "stimulus:" .. string.lower(actID)
        end
        if bra <= 35 and agg < 50 then
            if cmp >= 60 then
                return "sad", "moderate", "afraid", "stimulus:" .. string.lower(actID) .. "_hurt"
            end
            return "afraid", "moderate", "sad", "stimulus:" .. string.lower(actID) .. "_timid"
        end
        if frg >= 70 and hostility <= 1 and sev ~= "moderate" then
            return "annoyed", "mild", nil, "stimulus:" .. string.lower(actID) .. "_forgiving"
        end
        local baseInten = (sev == "mild" and "mild") or "moderate"
        return "annoyed", baseInten, "angry", "stimulus:" .. string.lower(actID)
    end

    if actID == "THREATEN" then
        if bra >= 62 or agg >= 65 then
            return "angry", "strong", "suspicious", "stimulus:threaten_defiant"
        end
        return "afraid", "strong", "suspicious", "stimulus:threaten_feared"
    end

    if actID == "APOLOGIZE" then
        local out = normLower(opts.apologyOutcome or "")
        if out == "unforgivable" then
            return "disgust", "strong", "angry", "stimulus:apologize_unforgivable"
        end
        if out == "apology_spam" then
            return "annoyed", "moderate", "suspicious", "stimulus:apology_spam"
        end
        if out == "generic_mismatch" or out == "needs_gift_or_deed" or opts.apologyAccepted == false then
            return "suspicious", "moderate", "annoyed", "stimulus:apologize_insufficient"
        end
        if frg < 42 and (app <= -20 or hostility >= 2) then
            return "suspicious", "moderate", "annoyed", "stimulus:apologize_guarded"
        end
        if app >= 20 or frg >= 65 then
            return "calm", "mild", "happy", "stimulus:apologize_accepted"
        end
        return "calm", "mild", nil, "stimulus:apologize_settled"
    end

    if actID == "MEDICAL_AID" or actID == "SAVED" then
        local inten = (actID == "SAVED" or cmp >= 55) and "strong" or "moderate"
        return "grateful", inten, "happy", "stimulus:" .. string.lower(actID)
    end

    if actID == "COMPLIMENT" then
        if app <= -20 then
            return "suspicious", "moderate", "annoyed", "stimulus:compliment_distrust"
        end
        if app >= 35 and soc >= 58 then
            local inten = (app >= 65) and "moderate" or "mild"
            return "flirty", inten, "happy", "stimulus:compliment_warm"
        end
        if mat >= 68 or resp >= 45 then
            return "proud", "moderate", "happy", "stimulus:compliment_proud"
        end
        return "happy", "moderate", nil, "stimulus:compliment"
    end

    if actID == "THANK" then
        if cmp >= 55 then
            return "happy", "moderate", "proud", "stimulus:thank_warm"
        end
        return "proud", "mild", "happy", "stimulus:thank"
    end

    if actID == "GIFT" then
        if opts.spoiled == true or opts.giftDisposition == "rejected" or opts.repulsive == true then
            return "disgust", "moderate", "annoyed", "stimulus:gift_repulsive"
        end
        if app <= -40 and opts.isPeaceOffering ~= true then
            return "suspicious", "moderate", "grateful", "stimulus:gift_wary"
        end
        local inten = (opts.highValue == true or cmp >= 60 or app >= 30) and "strong" or "moderate"
        return "grateful", inten, "happy", "stimulus:gift"
    end

    if actID == "FLIRT" then
        if app >= 30 and soc >= 45 then
            local inten = (app >= 65) and "strong" or "moderate"
            return "flirty", inten, "happy", "stimulus:flirt_reciprocated"
        end
        if app >= 0 and soc >= 60 then
            return "flirty", "mild", "happy", "stimulus:flirt_playful"
        end
        if app <= -15 or agg >= 68 then
            return "annoyed", "moderate", "disgust", "stimulus:flirt_rebuffed"
        end
        return "suspicious", "mild", "annoyed", "stimulus:flirt_guarded"
    end

    if actID == "EXPRESS_LOVE" then
        local bond = type(rel.bond) == "table" and rel.bond or nil
        local bClass = normLower(opts.bondClass or (bond and bond.class) or "")
        local bKind = normLower(opts.bondKind or (bond and bond.kind) or "")
        local estranged = opts.isEstranged == true or (bond and bond.estranged == true)
        if estranged or app <= -20 or normLower(rel.state or "") == "enemy" or bClass == "enmity" then
            local inten = (app <= -50 or agg >= 65) and "strong" or "moderate"
            return (agg >= 60 and "angry" or "annoyed"), inten, "suspicious", "stimulus:express_love_rejected"
        end
        if bClass == "lover" or bKind == "spouse" then
            local inten = (app >= 65) and "strong" or "moderate"
            return "flirty", inten, "happy", "stimulus:express_love_lover"
        end
        if bClass == "family" then
            local inten = (app >= 60) and "strong" or "moderate"
            return "happy", inten, "grateful", "stimulus:express_love_family"
        end
        if bClass == "friend" or app >= 35 then
            return "grateful", "moderate", "happy", "stimulus:express_love_friend"
        end
        return "suspicious", "mild", "calm", "stimulus:express_love_stranger"
    end

    if actID == "MISS_YOU" then
        local bond = type(rel.bond) == "table" and rel.bond or nil
        local bClass = normLower(opts.bondClass or (bond and bond.class) or "")
        local estranged = opts.isEstranged == true or (bond and bond.estranged == true)
        if estranged or app <= -20 or normLower(rel.state or "") == "enemy" or bClass == "enmity" then
            return "annoyed", "mild", "suspicious", "stimulus:miss_you_rejected"
        end
        if bClass == "lover" or bClass == "family" then
            return "grateful", "strong", "happy", "stimulus:miss_you_close"
        end
        if bClass == "friend" or app >= 25 then
            return "happy", "moderate", "grateful", "stimulus:miss_you_friend"
        end
        return "suspicious", "mild", "calm", "stimulus:miss_you_stranger"
    end

    if actID == "COMFORT" then
        if app <= -30 then
            return "annoyed", "mild", "suspicious", "stimulus:comfort_rejected"
        end
        return "grateful", "moderate", "calm", "stimulus:comfort_received"
    end

    if actID == "JOKE" then
        if app <= -25 or patience == "exhausted" or fedUp then
            return "annoyed", "moderate", nil, "stimulus:joke_bad_timing"
        end
        local inten = (soc >= 55 or app >= 25) and "moderate" or "mild"
        return "happy", inten, nil, "stimulus:joke"
    end

    if actID == "BRAG" then
        if resp >= 30 or app >= 30 then
            return "proud", "mild", "happy", "stimulus:brag_impressed"
        end
        if agg >= 60 or app < 0 then
            return "annoyed", "moderate", "disgust", "stimulus:brag_annoyed"
        end
        return "suspicious", "mild", nil, "stimulus:brag_skeptical"
    end

    if actID == "CONFESS" then
        if cmp >= 55 or frg >= 55 then
            return "sad", "mild", "grateful", "stimulus:confess_empathy"
        end
        if agg >= 65 and frg < 45 then
            return "angry", "moderate", "disgust", "stimulus:confess_outrage"
        end
        return "suspicious", "moderate", "sad", "stimulus:confess_wary"
    end

    if actID == "COMPLAIN" then
        if cmp >= 60 then return "sad", "mild", nil, "stimulus:complain_empathy" end
        if patience == "exhausted" or agg >= 70 then return "annoyed", "mild", nil, "stimulus:complain_impatient" end
        return "calm", "mild", nil, "stimulus:complain"
    end

    if actID == "SELF_REFLECTION" then
        if cmp >= 55 then return "sad", "mild", "calm", "stimulus:self_reflection_empathy" end
        return "calm", "mild", nil, "stimulus:self_reflection"
    end

    if actID == "TRADE_SUCCESS" then
        if opts.generous == true or opts.giftedShortfall == true then
            return "grateful", "moderate", "happy", "stimulus:trade_generous"
        end
        if mat >= 60 then return "proud", "mild", "happy", "stimulus:trade_profit" end
        return "happy", "mild", nil, "stimulus:trade_success"
    end

    if actID == "TRADE_SPOILED" or actID == "DISGUST" then
        return "disgust", "moderate", "annoyed", "stimulus:" .. string.lower(actID)
    end

    if actID == "TRADE_REFUSED" then
        if fedUp then return "angry", "strong", "suspicious", "stimulus:trade_cutoff" end
        return "annoyed", "mild", nil, "stimulus:trade_refused"
    end

    if actID == "GUILT" or actID == "CAUGHT_LYING" then
        return "guilty", "moderate", "afraid", "stimulus:" .. string.lower(actID)
    end

    if actID == "GRIEF" or actID == "LOSS" then
        return "sad", "strong", nil, "stimulus:" .. string.lower(actID)
    end

    if actID == "WORLD_DANGER" or actID == "AMBUSH" then
        if bra >= 70 then return "angry", "moderate", "afraid", "stimulus:danger_brace" end
        return "afraid", "strong", "suspicious", "stimulus:danger"
    end

    return nil
end

-- Canonical demeanor-axis -> Feeling stimulus translation (single Core owner).
function Stimuli.FromDemeanorAxes(axes)
    if type(axes) ~= "table" then return nil end
    local grief = tonumber(axes.griefStress) or 0
    local fear = tonumber(axes.vigilanceFear) or 0
    local host = tonumber(axes.hostilityIrritability) or 0
    local hope = tonumber(axes.moraleHope) or 0
    if grief >= 15 and grief >= fear and grief >= host then
        return "sad", grief >= 28 and "strong" or "moderate", "world_event:grief"
    elseif fear >= 16 and fear >= host then
        return "afraid", fear >= 28 and "strong" or "moderate", "world_event:vigilance"
    elseif host >= 16 then
        return host >= 28 and "angry" or "annoyed", host >= 28 and "strong" or "moderate", "world_event:hostility"
    elseif hope >= 18 then
        return "happy", hope >= 30 and "strong" or "moderate", "world_event:morale_hope"
    end
    return nil
end

-- Canonical demeanor-axis + condition -> Feeling.Resolve context builder.
function Stimuli.ContextFromDemeanor(actorRef, demeanor, cond, opts)
    demeanor = type(demeanor) == "table" and demeanor or {}
    cond = type(cond) == "table" and cond or {}
    opts = type(opts) == "table" and opts or {}
    local grief = tonumber(demeanor.griefStress) or 0
    local fear = tonumber(demeanor.vigilanceFear) or 0
    local host = tonumber(demeanor.hostilityIrritability) or 0
    local scarcity = tonumber(demeanor.scarcityAnxiety) or 0
    local hope = tonumber(demeanor.moraleHope) or 0
    local ctx = {
        actorID = type(actorRef) == "table"
            and (actorRef.coreActorID or actorRef.actorID or actorRef.actorId or actorRef.id) or nil,
        relationshipState = opts.relationshipState,
        approval = opts.approval,
        respect = opts.respect,
        familiarity = opts.familiarity,
        panicked = ((tonumber(cond.panic) or 0) >= 0.45) or (fear >= 18),
        grieving = (grief >= 15),
        injured = ((tonumber(cond.injury) or 0) >= 0.25) or cond.bleeding == true or ((tonumber(cond.pain) or 0) >= 0.45),
        tired = ((tonumber(cond.fatigue) or 0) >= 0.60),
        hungry = (scarcity >= 18),
        annoyed = (host >= 16),
        hostilityCount = (host >= 28) and 2 or nil,
    }
    if hope >= 18 and (tonumber(ctx.approval) or 0) >= 0 then
        ctx.approval = math.max(tonumber(ctx.approval) or 0, 30)
    end
    return ctx
end

return Stimuli
