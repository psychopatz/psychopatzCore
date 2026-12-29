-- Context-conditioned intent reranker for top-3 NLU candidates.
-- Applies bounded +-0.10..0.15 priors from live dialogueState and prevents
-- cross-domain hijacks (e.g. "can we take them" -> buying_policy/TAKE,
-- "got anything for sale" -> GIFT, "don't shoot" -> ATTACK,
-- "get in the car" -> FETCH).
-- Kahlua2-safe Lua 5.1; PC_Util.sort with static comparator, zero closures.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local Reranker = Semantics.DialogueStateReranker or {}
Semantics.DialogueStateReranker = Reranker

require "PsychopatzCore/ConvoEngine/NLU/DialogueStateReranker_Rules"

Reranker.VERSION = 1
Reranker.MAX_PRIOR = 0.15
Reranker.DISAMBIGUATE_MARGIN = 0.12

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function upperStr(v)
    if v == nil then return "" end
    return string.upper(tostring(v))
end

local function lowerStr(v)
    if v == nil then return "" end
    return string.lower(tostring(v))
end

local function makePromotedCandidate(rawText, patternID, intent, speechAct, action, subject, topic, conf)
    local IR = Semantics.IR or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR"
    local ir = IR.New({
        rawText = tostring(rawText or ""),
        normalizedText = lowerStr(rawText),
        intent = intent,
        speechAct = speechAct or intent,
        action = action,
        subject = subject,
        topic = topic,
        confidence = conf,
        provenance = { provider = "lua", parser = "reranker_safety", pattern = patternID },
        diagnostics = { parser = "reranker_safety", promoted = true, noMatch = false },
    })
    return {
        patternID = patternID,
        pass = "reranker_safety",
        score = conf,
        confidence = conf,
        selected = true,
        recovered = false,
        ir = ir,
    }
end

local function promoteCandidate(result, cand)
    result.candidates = type(result.candidates) == "table" and result.candidates or {}
    for i = 1, #result.candidates do
        if type(result.candidates[i]) == "table" then result.candidates[i].selected = false end
    end
    table.insert(result.candidates, 1, cand)
    result.selected = cand
    result.selectedIndex = 1
    result.diagnostics = type(result.diagnostics) == "table" and result.diagnostics or {}
    result.diagnostics.noMatch = false
    result.diagnostics.reranked = true
    result.diagnostics.selectedPattern = cand.patternID
    result.diagnostics.selectedConfidence = cand.confidence
    return result
end

local function scoreComparator(a, b)
    local sa = tonumber(a.score) or 0
    local sb = tonumber(b.score) or 0
    if sa ~= sb then return sa > sb end
    return tostring(a.patternID or "") < tostring(b.patternID or "")
end

local function computePrior(cand, state, rawLower)
    local ir = type(cand) == "table" and cand.ir or nil
    if type(ir) ~= "table" then return 0 end

    local intent = upperStr(ir.intent)
    local action = upperStr(ir.action)
    local subject = upperStr(ir.subject)
    local topic = lowerStr(ir.topic)
    local prior = 0

    -- Hard safety/precedence guards (even without full dialogueState)
    if (action == "ATTACK" or intent == "ATTACK") and Reranker.IsNegatedFirePhrase(rawLower) then
        prior = prior - 0.50
    elseif (action == "HOLD_FIRE" or intent == "HOLD_FIRE" or intent == "CEASEFIRE") and Reranker.IsNegatedFirePhrase(rawLower) then
        prior = prior + 0.15
    end

    if (action == "GIFT" or intent == "GIFT" or (intent == "OFFER" and action == "GIFT"))
        and Reranker.IsStockQueryBlockedFromGift(rawLower)
    then
        prior = prior - 0.50
    end

    if (topic == "buying_policy" or subject == "BUYING_POLICY")
        and Reranker.IsBuyingPolicyBlocked(rawLower)
    then
        prior = prior - 0.50
    end

    if action == "GUARD" and Reranker.IsWatchRoadFarewell(rawLower) then
        prior = prior - 0.50
    end

    if (action == "ATTACK" or intent == "ATTACK")
        and (string.find(rawLower, "fight or run", 1, true) ~= nil
            or string.find(rawLower, "should we fight", 1, true) ~= nil)
    then
        prior = prior - 0.50
    end

    if action == "DROP" and string.find(rawLower, "leave you behind", 1, true) ~= nil then
        prior = prior - 0.50
    end

    if action == "FETCH" and string.find(rawLower, "radio frequency", 1, true) ~= nil then
        prior = prior - 0.50
    end

    if (action == "FETCH" or action == "MOVE") and Reranker.IsVehicleBoardPhrase(rawLower) then
        prior = prior - 0.50
    elseif action == "BOARD_VEHICLE" and Reranker.IsVehicleBoardPhrase(rawLower) then
        prior = prior + 0.15
    end

    if action == "FETCH" and Reranker.IsVehicleExitPhrase(rawLower) then
        prior = prior - 0.50
    elseif action == "EXIT_VEHICLE" and Reranker.IsVehicleExitPhrase(rawLower) then
        prior = prior + 0.15
    end

    if (action == "TAKE" or action == "FETCH") and Reranker.IsTacticalTakeQuestion(rawLower) then
        prior = prior - 0.50
    elseif (action == "TACTICAL_ASSESS" or subject == "TACTICS") and Reranker.IsTacticalTakeQuestion(rawLower) then
        prior = prior + 0.15
    end

    if type(state) ~= "table" then
        return clamp(prior, -0.50, Reranker.MAX_PRIOR)
    end

    local inCombat = (state.inCombat == true) or (state.recentBeatType == "spatial_contact")
        or (state.recentBeatType == "door_breach") or (state.recentBeatType == "horde")
    local role = lowerStr(state.actorRole or state.role)
    local npcInjured = (state.npcInjured == true)
    local tactical = Reranker.TACTICAL_INTENTS
    local trade = Reranker.TRADE_INTENTS
    local medical = Reranker.MEDICAL_SUBJECTS

    local contextDelta = 0
    if inCombat then
        if tactical[intent] or tactical[action] or subject == "THREAT" or subject == "TACTICS" then
            contextDelta = contextDelta + 0.12
        elseif trade[intent] or trade[action] or topic == "stock_query" or topic == "buying_policy" or topic == "haggle" then
            contextDelta = contextDelta - 0.12
        end
    end

    if role == "trader" or role == "merchant" or role == "merchant_trader" then
        if trade[intent] or trade[action] or topic == "stock_query" or topic == "buying_policy" or topic == "haggle" then
            contextDelta = contextDelta + 0.10
        end
    end

    if npcInjured then
        if medical[subject] or action == "HEAL" or action == "OFFER_MEDICAL_AID" or intent == "OFFER_MEDICAL_AID" then
            contextDelta = contextDelta + 0.12
        end
    end

    contextDelta = clamp(contextDelta, -Reranker.MAX_PRIOR, Reranker.MAX_PRIOR)
    return prior + contextDelta
end

-- Rerank top-3 candidates in place. Returns updated bundle.
function Reranker.Rerank(result, options)
    if type(result) ~= "table" then return result end
    options = type(options) == "table" and options or {}
    local state = options.dialogueState
    local rawText = result.rawText or (result.selected and result.selected.ir and result.selected.ir.rawText) or ""
    local rawLower = lowerStr(rawText)

    local cands = type(result.candidates) == "table" and result.candidates or {}
    local count = #cands

    -- Hard safety promotion: negated fire phrases NEVER leave ATTACK or OOD as winner.
    if Reranker.IsNegatedFirePhrase(rawLower) then
        local existingHF = nil
        for i = 1, count do
            local c = cands[i]
            local ir = type(c) == "table" and c.ir or nil
            if type(ir) == "table" then
                local act = upperStr(ir.action)
                local int = upperStr(ir.intent)
                if act == "HOLD_FIRE" or int == "HOLD_FIRE" or int == "CEASEFIRE" then
                    existingHF = c
                elseif act == "ATTACK" or int == "ATTACK" then
                    c.score = clamp((tonumber(c.score) or 0) - 0.50, 0, 1)
                    c.confidence = clamp((tonumber(c.confidence) or 0) - 0.50, 0, 1)
                    ir.confidence = c.confidence
                end
            end
        end
        if existingHF then
            local boosted = math.max(0.90, tonumber(existingHF.score) or 0.90)
            existingHF.score = boosted
            existingHF.confidence = boosted
            if type(existingHF.ir) == "table" then existingHF.ir.confidence = boosted end
            PC_Util.sort(cands, scoreComparator)
            for i = 1, count do if type(cands[i]) == "table" then cands[i].selected = false end end
            cands[1].selected = true
            result.selected = cands[1]
            result.selectedIndex = 1
            return result
        end
        return promoteCandidate(result, makePromotedCandidate(
            rawText, "core.reranker.negated_fire_hold_fire",
            "REQUEST", "REQUEST", "HOLD_FIRE", "CEASEFIRE", "safety", 0.90
        ))
    end

    if count == 0 then return result end
    local limit = count < 3 and count or 3
    local anyChanged = false

    for i = 1, limit do
        local c = cands[i]
        if type(c) == "table" then
            local delta = computePrior(c, state, rawLower)
            if delta ~= 0 then
                local baseScore = tonumber(c.score) or tonumber(c.confidence) or 0
                c.score = clamp(baseScore + delta, 0, 1)
                c.confidence = clamp((tonumber(c.confidence) or baseScore) + delta, 0, 1)
                if type(c.ir) == "table" then
                    c.ir.confidence = c.confidence
                end
                c.rerankDelta = delta
                anyChanged = true
            end
        end
    end

    if anyChanged and count > 1 then
        for i = 1, count do
            if type(cands[i]) == "table" then cands[i].selected = false end
        end
        PC_Util.sort(cands, scoreComparator)
        local best = cands[1]
        best.selected = true
        result.selected = best
        result.selectedIndex = 1
        result.diagnostics = type(result.diagnostics) == "table" and result.diagnostics or {}
        result.diagnostics.reranked = true
        result.diagnostics.selectedPattern = best.patternID
        result.diagnostics.selectedConfidence = best.confidence
    end

    local top = result.selected
    local topScore = type(top) == "table" and (tonumber(top.score) or tonumber(top.confidence) or 0) or 0
    if topScore < 0.50 then
        if Reranker.IsVehicleBoardPhrase(rawLower) then
            return promoteCandidate(result, makePromotedCandidate(
                rawText, "core.reranker.board_vehicle",
                "REQUEST", "REQUEST", "BOARD_VEHICLE", "VEHICLE", "vehicle", 0.90
            ))
        elseif Reranker.IsVehicleExitPhrase(rawLower) then
            return promoteCandidate(result, makePromotedCandidate(
                rawText, "core.reranker.exit_vehicle",
                "REQUEST", "REQUEST", "EXIT_VEHICLE", "VEHICLE", "vehicle", 0.90
            ))
        elseif Reranker.IsTacticalTakeQuestion(rawLower) then
            return promoteCandidate(result, makePromotedCandidate(
                rawText, "core.reranker.tactical_assess",
                "QUESTION", "QUESTION", "TACTICAL_ASSESS", "TACTICS", "tactics", 0.88
            ))
        end
    end

    if count >= 2 and type(cands[1]) == "table" and type(cands[2]) == "table" then
        local s1 = tonumber(cands[1].score) or 0
        local s2 = tonumber(cands[2].score) or 0
        local margin = s1 - s2
        if margin < Reranker.DISAMBIGUATE_MARGIN and s1 >= 0.45 and s2 >= 0.45 then
            result.diagnostics = type(result.diagnostics) == "table" and result.diagnostics or {}
            result.diagnostics.closeAmbiguity = {
                top1 = cands[1].patternID,
                top2 = cands[2].patternID,
                margin = margin,
            }
        end
    end

    return result
end

return Reranker
