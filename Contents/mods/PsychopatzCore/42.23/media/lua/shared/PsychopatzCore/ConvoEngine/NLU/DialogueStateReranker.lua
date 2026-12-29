-- Context-conditioned intent reranker for top-3 NLU candidates.
-- Applies bounded +-0.10..0.15 priors from live dialogueState and prevents
-- cross-domain hijacks (e.g. "can we take them" -> buying_policy,
-- "got anything for sale" -> GIFT, "don't shoot" -> ATTACK).
-- Kahlua2-safe Lua 5.1; PC_Util.sort with static comparator, zero closures.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local Reranker = Semantics.DialogueStateReranker or {}
Semantics.DialogueStateReranker = Reranker

Reranker.VERSION = 1
Reranker.MAX_PRIOR = 0.15
Reranker.DISAMBIGUATE_MARGIN = 0.12

local TACTICAL_INTENTS = {
    HOLD_FIRE = true,
    CEASEFIRE = true,
    RETREAT = true,
    RETREAT_FLEE = true,
    TACTICAL_ASSESS = true,
    WARN_DANGER = true,
    FOLLOW = true,
    DEFEND = true,
}

local TRADE_INTENTS = {
    TRADE = true,
    TRADE_OPEN = true,
    HAGGLE = true,
    STOCK_QUERY = true,
    BUYING_POLICY = true,
}

local MEDICAL_SUBJECTS = {
    MEDICAL = true,
    WELLBEING = true,
    HEALTH = true,
    INJURY = true,
    WOUND = true,
}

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

local function hasAnyNeedle(text, needles)
    for i = 1, #needles do
        if string.find(text, needles[i], 1, true) ~= nil then
            return true
        end
    end
    return false
end

local SALE_NEEDLES = { "for sale", "selling", "to sell", "sell me", "want to trade", "wanna trade", "let's trade", "lets trade", "got to buy", "to buy" }
local COMBAT_TAKE_NEEDLES = { "take them", "take him", "take her", "take us", "take it on", "take those" }
local NEGATE_SHOOT_NEEDLES = { "don't shoot", "dont shoot", "do not shoot", "don't fire", "dont fire", "do not fire", "hold your fire", "hold fire", "stop shooting", "stop firing", "no shooting" }
local WATCH_ROAD_FAREWELL_NEEDLES = { "watch the road", "watch the roads", "watch yourself", "watch your back", "watch your six" }

function Reranker.IsStockQueryBlockedFromGift(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return hasAnyNeedle(rawLower, SALE_NEEDLES)
end

function Reranker.IsBuyingPolicyBlocked(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    if hasAnyNeedle(rawLower, COMBAT_TAKE_NEEDLES) then
        return true
    end
    return false
end

function Reranker.IsNegatedFirePhrase(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return hasAnyNeedle(rawLower, NEGATE_SHOOT_NEEDLES)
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

    if action == "GUARD" and hasAnyNeedle(rawLower, WATCH_ROAD_FAREWELL_NEEDLES) then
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

    if type(state) ~= "table" then
        return clamp(prior, -0.50, Reranker.MAX_PRIOR)
    end

    local inCombat = (state.inCombat == true) or (state.recentBeatType == "spatial_contact")
        or (state.recentBeatType == "door_breach") or (state.recentBeatType == "horde")
    local role = lowerStr(state.actorRole or state.role)
    local npcInjured = (state.npcInjured == true)

    local contextDelta = 0
    if inCombat then
        if TACTICAL_INTENTS[intent] or TACTICAL_INTENTS[action] or subject == "THREAT" or subject == "TACTICS" then
            contextDelta = contextDelta + 0.12
        elseif TRADE_INTENTS[intent] or TRADE_INTENTS[action] or topic == "stock_query" or topic == "buying_policy" or topic == "haggle" then
            contextDelta = contextDelta - 0.12
        end
    end

    if role == "trader" or role == "merchant" or role == "merchant_trader" then
        if TRADE_INTENTS[intent] or TRADE_INTENTS[action] or topic == "stock_query" or topic == "buying_policy" or topic == "haggle" then
            contextDelta = contextDelta + 0.10
        end
    end

    if npcInjured then
        if MEDICAL_SUBJECTS[subject] or action == "HEAL" or action == "OFFER_MEDICAL_AID" or intent == "OFFER_MEDICAL_AID" then
            contextDelta = contextDelta + 0.12
        end
    end

    contextDelta = clamp(contextDelta, -Reranker.MAX_PRIOR, Reranker.MAX_PRIOR)
    return prior + contextDelta
end

-- Rerank top-3 candidates in place. Returns updated bundle.
function Reranker.Rerank(result, options)
    if type(result) ~= "table" or type(result.candidates) ~= "table" or #result.candidates == 0 then
        return result
    end
    options = type(options) == "table" and options or {}
    local state = options.dialogueState
    local rawLower = lowerStr(result.rawText or (result.selected and result.selected.ir and result.selected.ir.rawText) or "")

    local cands = result.candidates
    local count = #cands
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

    -- Top-1 / Top-2 margin disambiguation flag (used by K3 UI QUD chips)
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
