-- Conversational coherency & context-grounding helpers:
--   1. Multi-clause splitting (preserves order for command/repair precedence)
--   2. Coreference & target-flip resolution ("not him, you" -> LISTENER; "he" -> lastMentionedPeer)
--   3. World/role reality grounding ("fuck this rain" when sunny, "crook" vs non-trader)
--   4. Escalation strategy anti-repeat & apology/repair momentum
-- Kahlua2 / Lua 5.1 safe (no bare table.sort, no next(), no hot-path closures, 0 ModData bytes).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Coherency = PsychopatzCore.ConvoEngine.NLU.PragmaticCoherency or {}
PsychopatzCore.ConvoEngine.NLU.PragmaticCoherency = Coherency

local function trim(s)
    if type(s) ~= "string" then return "" end
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    s = string.gsub(s, "%s+", " ")
    return s
end

-- Split compound utterances into ordered non-empty clauses.
function Coherency.SplitClauses(rawText)
    local out = {}
    if type(rawText) ~= "string" or rawText == "" then return out end
    local normalized = string.gsub(rawText, "%s+[%-]+%s+", ",")
    normalized = string.gsub(normalized, "[;]+", ",")
    normalized = string.gsub(normalized, "%.%s+", ",")
    for seg in string.gmatch(normalized, "[^,]+") do
        local c = trim(seg)
        if c ~= "" then
            out[#out + 1] = c
        end
    end
    return out
end

-- Detect explicit target flip ("not him, you", "not her, you", "no, you").
function Coherency.DetectTargetFlip(rawLower)
    if type(rawLower) ~= "string" then return nil end
    if string.find(rawLower, "not him,?%s+you") ~= nil
        or string.find(rawLower, "not her,?%s+you") ~= nil
        or string.find(rawLower, "not them,?%s+you") ~= nil
        or string.find(rawLower, "^no,?%s+you%f[%A]") ~= nil
    then
        return "LISTENER"
    end
    if string.find(rawLower, "not you,?%s+him") ~= nil
        or string.find(rawLower, "not you,?%s+her") ~= nil
        or string.find(rawLower, "not you,?%s+them") ~= nil
    then
        return "THIRD_PARTY"
    end
    return nil
end

-- Resolve 3rd-person pronouns against ConvoWorkingMemory (RAM-only).
function Coherency.ResolveCoreference(roles, workingMemory)
    if type(roles) ~= "table" then return nil end
    local flipped = Coherency.DetectTargetFlip(string.lower(tostring(roles.raw or roles.clean or "")))
    if flipped then
        roles.target = flipped
        roles.targetFlipped = true
        return { target = flipped, flipped = true }
    end
    if roles.target == "THIRD_PARTY" and roles.thirdPartyPronoun and type(workingMemory) == "table" then
        local name = workingMemory.lastActorName
            or workingMemory.lastPeerName
            or (type(workingMemory.lastMentionedPeer) == "table" and workingMemory.lastMentionedPeer.name)
            or (type(workingMemory.lastPeer) == "table" and workingMemory.lastPeer.name)
            or nil
        if type(name) == "string" and name ~= "" then
            roles.resolvedTargetName = name
            return { target = "THIRD_PARTY", resolvedName = name }
        end
    end
    return nil
end

-- Ground a social IR against live world/role state to prevent hallucinated replies.
function Coherency.GroundContext(ir, worldCtx)
    if type(ir) ~= "table" or type(worldCtx) ~= "table" then return nil end
    local act = string.upper(tostring(ir.speechAct or ir.intent or ""))
    ir.socialContext = type(ir.socialContext) == "table" and ir.socialContext or {}
    local slots = type(ir.slots) == "table" and ir.slots or {}

    if act == "COMPLAIN" then
        local rawT = slots.complaintTarget
        local tgt = string.lower(tostring(type(rawT) == "table" and rawT.value or rawT or ""))
        if (tgt == "rain" or string.find(tgt, "rain", 1, true)) and worldCtx.raining == false then
            ir.socialContext.realityMismatch = "no_rain"
            return "no_rain"
        end
        if (tgt == "snow" or string.find(tgt, "snow", 1, true)) and worldCtx.snowing == false then
            ir.socialContext.realityMismatch = "no_snow"
            return "no_snow"
        end
        if (tgt == "zombies" or string.find(tgt, "zombie", 1, true))
            and tonumber(worldCtx.nearbyZombies) == 0
        then
            ir.socialContext.realityMismatch = "no_zombies"
            return "no_zombies"
        end
    end

    if act == "INSULT" then
        local rawK = slots.insultKind
        local kind = string.lower(tostring(type(rawK) == "table" and rawK.value or rawK or ""))
        local role = string.lower(tostring(worldCtx.role or worldCtx.actorRole or ""))
        if kind == "trade" and role ~= "" and role ~= "trader" then
            ir.socialContext.realityMismatch = "not_trader"
            return "not_trader"
        end
    end

    return nil
end

-- Bounded strategy anti-repeat ring (size 4) for natural multi-turn escalation.
function Coherency.NextStrategy(sessionState, speechAct, hostilityCount)
    local h = tonumber(hostilityCount) or 0
    local act = string.upper(tostring(speechAct or ""))
    local strategy = "neutral_reply"
    if act == "HATE_SPEECH" then
        strategy = "cutoff"
    elseif act == "INSULT" or act == "HOSTILE_REMARK" or act == "THREATEN" then
        if h <= 0 then
            strategy = "mirror_or_pushback"
        elseif h == 1 then
            strategy = "boundary_warning"
        else
            strategy = "cutoff"
        end
    elseif act == "MOCK" then
        strategy = (h >= 1) and "boundary_warning" or "dry_deflect"
    elseif act == "SWEAR_VENT" or act == "COMPLAIN" or act == "SELF_REFLECTION" then
        strategy = "empathy_or_grounding"
    end

    if type(sessionState) == "table" then
        sessionState.lastStrategies = type(sessionState.lastStrategies) == "table"
            and sessionState.lastStrategies or {}
        local ring = sessionState.lastStrategies
        local prev = ring[#ring]
        if prev == strategy and strategy == "mirror_or_pushback" then
            strategy = "boundary_warning"
        end
        if #ring >= 4 then
            table.remove(ring, 1)
        end
        ring[#ring + 1] = strategy
    end
    return strategy
end

-- Emotion momentum: prevent instant whiplash forgiveness after severe hostility/threats.
function Coherency.EvaluateRepairMomentum(ir, sessionState)
    if type(ir) ~= "table" or type(sessionState) ~= "table" then return false end
    local act = string.upper(tostring(ir.speechAct or ir.intent or ""))
    if act ~= "APOLOGIZE" then return false end
    local h = tonumber(sessionState.hostilityCount) or 0
    local lastAct = string.upper(tostring(sessionState.lastSpeechAct or ""))
    if h >= 2 or lastAct == "THREATEN" or lastAct == "HATE_SPEECH" then
        ir.socialContext = type(ir.socialContext) == "table" and ir.socialContext or {}
        ir.socialContext.repairGuarded = true
        return true
    end
    return false
end

return Coherency
