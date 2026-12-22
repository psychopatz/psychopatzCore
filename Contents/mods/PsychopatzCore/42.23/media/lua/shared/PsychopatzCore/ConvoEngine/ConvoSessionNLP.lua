-- ConvoEngine: hand-written
-- 4-stage context-first conversational NLP resolver for ConvoSession:
--   1. Anaphora resolution ('it'/'that'/'there'/'him'/'her'/'them') from working memory.
--   2. Active node branch matching (choiceID -> DialogueStories.FrameMatches -> casual polarity).
--   3. Smart pivot classification ('suspend' for benign side-exchanges vs 'abandon' for hostility).
--   4. In-character topic-anchored clarification (never generic 'What do you mean?').
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local DialogueStories = PsychopatzCore.ConvoEngine.DialogueStories
    or require "PsychopatzCore/ConvoEngine/DialogueStories"

local NLP = PsychopatzCore.ConvoEngine.ConvoSessionNLP or {}
PsychopatzCore.ConvoEngine.ConvoSessionNLP = NLP

NLP.VERSION = 1

local POSITIVE_INTENTS = {
    AGREE = true, ACCEPT = true, CONFIRM = true, THANK = true,
    COMFORT = true, PRAISE = true, APOLOGIZE = true, OFFER = true,
}
local NEGATIVE_INTENTS = {
    DISAGREE = true, REFUSE = true, REJECT = true, DISMISS = true,
    WITHDRAW = true, INSULT = true, THREATEN = true,
}
local HOSTILE_PIVOT_INTENTS = {
    INSULT = true, THREATEN = true, ANTAGONIZE = true, ATTACK = true,
}

local POSITIVE_WORDS = {
    "yes", "yeah", "yep", "yup", "sure", "okay", "ok", "alright", "fine",
    "agreed", "agree", "deal", "got it", "sounds good", "right", "fair enough",
}
local NEGATIVE_WORDS = {
    "no", "nah", "nope", "never", "forget it", "no way", "hell no",
    "screw that", "stop", "drop it", "quit", "shut up", "refuse",
}

local function trimLower(raw)
    if type(raw) ~= "string" then return "" end
    local s = string.lower(raw)
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    s = string.gsub(s, "[%!%?%.%,]+$", "")
    return s
end

local function detectCasualPolarity(rawText, ir)
    if type(ir) == "table" and ir.intent then
        local intent = string.upper(tostring(ir.intent))
        if POSITIVE_INTENTS[intent] then return "positive" end
        if NEGATIVE_INTENTS[intent] then return "negative" end
    end
    local s = trimLower(rawText)
    if s == "" then return nil end
    for i = 1, #POSITIVE_WORDS do
        local w = POSITIVE_WORDS[i]
        if s == w or string.find(s, "^" .. w .. "[%s,%!%?%.]") then
            return "positive"
        end
    end
    for i = 1, #NEGATIVE_WORDS do
        local w = NEGATIVE_WORDS[i]
        if s == w or string.find(s, "^" .. w .. "[%s,%!%?%.]") then
            return "negative"
        end
    end
    return nil
end

-- Stage 1: Resolve pronouns/references from Tier 1 working memory before matching.
function NLP.ResolveAnaphora(ir, working)
    if type(ir) ~= "table" then return ir end
    if type(working) ~= "table" then return ir end

    local resolved = {}
    for k, v in pairs(ir) do resolved[k] = v end

    local refToken = nil
    if type(ir.references) == "table" and ir.references.reference then
        refToken = string.upper(tostring(ir.references.reference))
    elseif type(ir.object) == "table" and ir.object.reference then
        refToken = string.upper(tostring(ir.object.reference))
    elseif type(ir.target) == "table" and ir.target.reference then
        refToken = string.upper(tostring(ir.target.reference))
    end

    if refToken == "THERE" then
        if working.lastLocation then
            resolved.resolvedLocation = working.lastLocation
        end
    elseif refToken and working.state and type(working.state.ResolveReference) == "function" then
        local entity, kind = working.state:ResolveReference(refToken)
        if entity ~= nil then
            resolved.resolvedReference = entity
            resolved.resolvedReferenceKind = kind
        end
    end

    -- Inherit active topic/subject when player speaks an elliptic follow-up ("yeah", "is it safe?")
    if not resolved.subject and working.lastObject then
        resolved.inheritedSubject = working.lastObject
    end
    if not resolved.topic and working.state and working.state.currentTopic then
        resolved.topic = working.state.currentTopic
    end
    return resolved
end

-- Stage 2: Match active node branchOffers by choiceID, FrameMatches, or casual polarity.
function NLP.MatchOffer(offers, choiceIDOrIR, rawText)
    if type(offers) ~= "table" or #offers == 0 then return nil, nil end

    -- 2a. Direct button/choice ID match (exact or suffix match like "pay" -> "convo.faction.looter_toll.pay")
    if type(choiceIDOrIR) == "string" and choiceIDOrIR ~= "" then
        for i = 1, #offers do
            local o = offers[i]
            if o.id == choiceIDOrIR then
                return o, "choice_id_exact"
            end
        end
        local suffix = "." .. choiceIDOrIR
        for i = 1, #offers do
            local o = offers[i]
            if type(o.id) == "string" and string.sub(o.id, -#suffix) == suffix then
                return o, "choice_id_suffix"
            end
        end
    end

    local ir = type(choiceIDOrIR) == "table" and choiceIDOrIR or nil

    -- 2b. Semantic IR frame match via DialogueStories.FrameMatches
    if ir and type(DialogueStories.FrameMatches) == "function" then
        for i = 1, #offers do
            local o = offers[i]
            if type(o.frame) == "table" and DialogueStories.FrameMatches(o.frame, ir) then
                return o, "frame_exact"
            end
        end
        -- Intent-only match if subject was elliptic (e.g. player said "I agree" during gossip)
        if ir.intent then
            local wantedIntent = string.upper(tostring(ir.intent))
            for i = 1, #offers do
                local o = offers[i]
                if type(o.frame) == "table" and string.upper(tostring(o.frame.intent or "")) == wantedIntent then
                    return o, "frame_intent"
                end
            end
        end
    end

    -- 2c. Casual polarity match ("yeah"/"sure" -> positive branch, "nah"/"no way" -> negative branch)
    local polarity = detectCasualPolarity(rawText, ir)
    if polarity == "positive" then
        for i = 1, #offers do
            local o = offers[i]
            local intent = type(o.frame) == "table" and string.upper(tostring(o.frame.intent or "")) or ""
            if POSITIVE_INTENTS[intent] or o.tone == "warm" then
                return o, "polarity_positive"
            end
        end
    elseif polarity == "negative" then
        for i = 1, #offers do
            local o = offers[i]
            local intent = type(o.frame) == "table" and string.upper(tostring(o.frame.intent or "")) or ""
            if NEGATIVE_INTENTS[intent] or o.tone == "guarded" then
                return o, "polarity_negative"
            end
        end
    end

    return nil, nil
end

-- Stage 3: Classify an unmatched but valid semantic IR as 'abandon' (hostility) or 'suspend' (side-pivot).
function NLP.ClassifyPivot(ir)
    if type(ir) ~= "table" or not ir.intent or tostring(ir.intent) == "" then
        return nil
    end
    local intent = string.upper(tostring(ir.intent))
    if intent == "UNKNOWN" or intent == "UNHANDLED" then
        return nil
    end
    if HOSTILE_PIVOT_INTENTS[intent] then
        return "abandon"
    end
    return "suspend"
end

-- Stage 4: In-character topic-anchored clarification (never generic 'What do you mean?').
function NLP.BuildContextualClarification(topic, offers)
    local labels = {}
    if type(offers) == "table" then
        for i = 1, math.min(#offers, 2) do
            local o = offers[i]
            local lbl = type(o) == "table" and (o.label or o.labelFallback) or nil
            if type(lbl) == "string" and lbl ~= "" then
                labels[#labels + 1] = lbl
            end
        end
    end
    if #labels >= 2 then
        return "Stay with me here - are you thinking '" .. labels[1] .. "' or '" .. labels[2] .. "'?"
    elseif #labels == 1 then
        return "Not following - do you want to '" .. labels[1] .. "'?"
    end
    local topicLabel = type(topic) == "string" and topic ~= "" and string.gsub(topic, "_", " ") or nil
    if topicLabel then
        return "Didn't catch that - we're still talking about " .. topicLabel .. "."
    end
    return "Didn't quite catch that - say that again?"
end

return NLP
