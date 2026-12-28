-- ConvoSession_Support: pure text, stance, frame, participant, and context helpers.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local ConvoEngine = PsychopatzCore.ConvoEngine
local Dialogue = ConvoEngine.Dialogue
local ConvoSession = ConvoEngine.ConvoSession
local Internal = ConvoSession.Internal or {}
ConvoSession.Internal = Internal

function Internal.CopyShallow(tbl)
    if type(tbl) ~= "table" then return {} end
    local out = {}
    for k, v in pairs(tbl) do out[k] = v end
    return out
end

local copyShallow = Internal.CopyShallow

function Internal.ExpandText(rawText, session, actorID, extraTokens)
    local text = tostring(rawText or "")
    if text == "" or not string.find(text, "{", 1, true) then
        return text
    end
    local tokens = copyShallow(session.tokens)
    if type(extraTokens) == "table" then
        for k, v in pairs(extraTokens) do tokens[k] = v end
    end
    if tokens["scene.location"] == nil then
        tokens["scene.location"] = session.working.lastLocation or "nearby"
    end
    if tokens["slot.gossip_time"] == nil then
        tokens["slot.gossip_time"] = "earlier"
    end
    if tokens["term.address"] == nil then
        tokens["term.address"] = "friend"
    end
    local lex = session.lexicon or nil
    if type(lex) == "table" and type(lex.Expand) == "function" then
        text = lex.Expand(text, session.context, tokens, {
            salt = tostring(session.id) .. ":" .. tostring(actorID or "") .. ":" .. tostring(session.turnCount),
        })
    end
    local dlg = ConvoEngine.Dialogue or Dialogue
    if type(session.tokenFormatter) == "table" and type(session.tokenFormatter.Format) == "function" then
        text = session.tokenFormatter.Format(text, tokens)
    elseif dlg and type(dlg.RenderTokens) == "function" then
        text = dlg.RenderTokens(text, tokens)
    else
        text = string.gsub(text, "{([%w_%.]+)}", function(key)
            local val = tokens[key]
            if val ~= nil and tostring(val) ~= "" then return tostring(val) end
            return ""
        end)
        text = string.gsub(text, "%s%s+", " ")
        text = string.gsub(text, "^%s+", "")
        text = string.gsub(text, "%s+$", "")
    end
    return text
end

function Internal.OfferStance(offer)
    if type(offer) ~= "table" then return "neutral" end
    if offer.tone == "warm" or offer.utility == "compassion" or offer.utility == "forgiveness" then
        return "warm"
    end
    if offer.tone == "guarded" or offer.utility == "assertive" then
        return "guarded"
    end
    local bias = type(offer.aiBias) == "table" and offer.aiBias or nil
    if bias then
        if (tonumber(bias.compassion) or 0) >= 2 or (tonumber(bias.forgiveness) or 0) >= 2
            or (tonumber(bias.warm) or 0) >= 2 or (tonumber(bias.family) or 0) >= 2
        then
            return "warm"
        end
        if (tonumber(bias.aggression) or 0) >= 2 or (tonumber(bias.hostile) or 0) >= 2
            or (tonumber(bias.rival) or 0) >= 2
        then
            return "guarded"
        end
    end
    return tostring(offer.tone or "neutral")
end

function Internal.DeriveChoiceFrame(choice, subject)
    if type(choice.frame) == "table" then return choice.frame end
    local cid = string.lower(tostring(choice.id or ""))
    local intent = "AGREE"
    if string.find(cid, "refus", 1, true) or string.find(cid, "push", 1, true)
        or string.find(cid, "dismiss", 1, true) or string.find(cid, "negative", 1, true)
        or string.find(cid, "double_down", 1, true) or string.find(cid, "escalate", 1, true)
        or string.find(cid, "accuse", 1, true) or string.find(cid, "block", 1, true)
        or string.find(cid, "strain", 1, true) or string.find(cid, "no_mercy", 1, true)
    then
        intent = "DISAGREE"
    elseif string.find(cid, "ask", 1, true) or string.find(cid, "press", 1, true)
        or string.find(cid, "check", 1, true)
    then
        intent = "QUESTION"
    elseif string.find(cid, "apolog", 1, true) or string.find(cid, "deescal", 1, true)
        or string.find(cid, "mend", 1, true)
    then
        intent = "APOLOGIZE"
    end
    return {
        intent = choice.intent or intent,
        subject = choice.subject or subject or "SOCIAL",
    }
end

function Internal.PickChoiceSay(choice, session, actorID)
    local say = choice.say
    if type(say) == "table" and #say > 0 then
        local h = 5381
        local s = tostring(session.id) .. ":" .. tostring(actorID or "")
            .. ":" .. tostring(choice.id or "") .. ":" .. tostring(session.turnCount)
        for i = 1, #s do h = (h * 33 + string.byte(s, i)) % 2147483647 end
        return tostring(say[(h % #say) + 1])
    elseif type(say) == "string" and say ~= "" then
        return say
    end
    return tostring(choice.label or choice.id or "")
end

function Internal.BuildParticipantMap(list)
    local byID = {}
    local order = {}
    if type(list) ~= "table" then return byID, order end
    for i = 1, math.min(#list, ConvoSession.MAX_PARTICIPANTS) do
        local row = list[i]
        if type(row) == "table" and row.id ~= nil and tostring(row.id) ~= "" then
            local id = tostring(row.id)
            if not byID[id] then
                byID[id] = {
                    id = id,
                    kind = (row.isPlayer == true or row.kind == "player") and "player" or "npc",
                    isPlayer = (row.isPlayer == true or row.kind == "player"),
                    name = tostring(row.name or id),
                    actor = row.actor,
                    disposition = type(row.disposition) == "table" and row.disposition or {},
                    context = type(row.context) == "table" and row.context or {},
                    spokeCount = 0,
                }
                order[#order + 1] = id
            end
        end
    end
    return byID, order
end

function Internal.BuildStepContext(selfObj, actor, extraTokens)
    local ctx = copyShallow(selfObj.context)
    ctx.topic = selfObj.topic
    ctx.turnIndex = selfObj.turnCount
    if type(actor) == "table" then
        ctx.actorID = actor.id
        ctx.actor = actor.actor or ctx.actor
        if type(actor.context) == "table" then
            for k, v in pairs(actor.context) do ctx[k] = v end
        end
    end
    local tokens = copyShallow(selfObj.tokens)
    if tokens["scene.location"] == nil then
        tokens["scene.location"] = selfObj.working.lastLocation or "nearby"
    end
    if type(extraTokens) == "table" then
        for k, v in pairs(extraTokens) do tokens[k] = v end
    end
    if type(ConvoEngine.BindTurnTokens) == "function" and type(actor) == "table" then
        local speaker = actor.actor or actor
        local listener = nil
        for i = 1, #(selfObj.participantOrder or {}) do
            local pid = selfObj.participantOrder[i]
            if pid ~= actor.id then
                local other = selfObj.participants and selfObj.participants[pid]
                if other then listener = other.actor or other; break end
            end
        end
        tokens = ConvoEngine.BindTurnTokens(speaker, speaker, listener, ctx.target, tokens)
    end
    ctx.tokens = tokens
    return ctx
end

-- Dynamic per-turn epistemic token binder shared by ConvoSession & adopter group turns.
-- Ensures observer A (e.g. Mom) uses Marcus's real name while observer B (stranger)
-- uses "your friend" / "that guy" from the exact same Dialogue pool.
function ConvoEngine.BindTurnTokens(observer, speaker, listener, target, baseTokens)
    local out = copyShallow(baseTokens)
    local Epistemic = ConvoEngine.EpistemicReference
    if type(Epistemic) ~= "table" or type(Epistemic.BuildTokens) ~= "function" then
        local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/EpistemicReference")
        Epistemic = (ok and type(mod) == "table") and mod or nil
    end
    if type(Epistemic) == "table" and type(Epistemic.BuildTokens) == "function" then
        if speaker ~= nil then
            local t = Epistemic.BuildTokens(observer, speaker, "speaker")
            if type(t) == "table" then for k, v in pairs(t) do out[k] = v end end
        end
        if listener ~= nil then
            local t = Epistemic.BuildTokens(observer, listener, "listener")
            if type(t) == "table" then for k, v in pairs(t) do out[k] = v end end
        end
        if target ~= nil then
            local t = Epistemic.BuildTokens(observer, target, "target")
            if type(t) == "table" then for k, v in pairs(t) do out[k] = v end end
        end
    end
    return out
end

Internal.BindTurnTokens = ConvoEngine.BindTurnTokens
