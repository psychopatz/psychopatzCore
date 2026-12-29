-- ConvoEngine: hand-written
-- Bounded multi-clause turn parser delegating splitting to the single
-- PsychopatzSemanticClauseSplitter spine (zero parallel splitter logic).
-- Kahlua2-safe Lua 5.1; <= 160 LOC.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local ConvoEngine = PsychopatzCore.ConvoEngine
local ClauseSplitter = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticClauseSplitter"

local Turn = ConvoEngine.DialogueTurn or {}
ConvoEngine.DialogueTurn = Turn

Turn.VERSION = 2
Turn.DEFAULT_MAX_PARTS = 4
Turn.MAX_PARTS = 8
Turn.MAX_CLAUSE_LENGTH = 512

local function boundedText(value, maximum)
    value = tostring(value or "")
    maximum = tonumber(maximum) or Turn.MAX_CLAUSE_LENGTH
    if #value > maximum then return string.sub(value, 1, maximum) end
    return value
end

local function trim(value)
    return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function candidateSetIsUsable(candidateSet)
    if type(candidateSet) ~= "table" then return false end
    if type(candidateSet.selected) == "table" and type(candidateSet.selected.ir) == "table" then
        return true
    end
    return type(candidateSet.candidates) == "table" and #candidateSet.candidates > 0
end

local function isStrongWholeMatch(candidateSet)
    if not candidateSetIsUsable(candidateSet) then return false end
    local sel = candidateSet.selected
    if type(sel) ~= "table" then return true end
    local pass = tostring(sel.pass or "")
    if pass == "intent_classifier" or pass == "followup" then return false end
    local conf = tonumber(sel.confidence) or 0
    if conf < 0.80 then return false end
    local match = type(sel.match) == "table" and sel.match or nil
    if match and ((tonumber(match.unmatchedCount) or 0) > 0
        or (tonumber(match.unresolvedCount) or 0) > 0)
    then
        return false
    end
    return true
end

local function parseParts(clauses, parseCandidates, options)
    local output = {}
    for index = 1, #clauses do
        local c = clauses[index]
        local text = type(c) == "table" and (c.text or c.rawText) or tostring(c)
        local candidateSet = parseCandidates(text, options)
        if not candidateSetIsUsable(candidateSet) then return nil end
        output[#output + 1] = {
            index = index,
            text = boundedText(text),
            candidates = candidateSet,
            clause = type(c) == "table" and c or nil,
        }
    end
    return output
end

local function tryExactAndPairFallback(text, maxParts, parseCandidates, options)
    local lower = string.lower(text)
    local pos, endPos = string.find(lower, "%s+and%s+")
    if not pos or maxParts < 2 then return nil end
    local left = trim(string.sub(text, 1, pos - 1))
    local right = trim(string.sub(text, endPos + 1))
    if left == "" or right == "" then return nil end
    local leftSet = parseCandidates(left, options)
    local rightSet = parseCandidates(right, options)
    if not (candidateSetIsUsable(leftSet) and candidateSetIsUsable(rightSet)) then return nil end
    if tostring(leftSet.selected and leftSet.selected.pass or "") ~= "exact"
        or tostring(rightSet.selected and rightSet.selected.pass or "") ~= "exact"
    then
        return nil
    end
    return {
        { index = 1, text = boundedText(left), candidates = leftSet },
        { index = 2, text = boundedText(right), candidates = rightSet },
    }
end

function Turn.Parse(text, parseCandidates, options)
    options = type(options) == "table" and options or {}
    if type(parseCandidates) ~= "function" then
        return nil, "candidate_parser_unavailable"
    end
    text = boundedText(text, 4096)
    local whole = parseCandidates(text, options)
    if isStrongWholeMatch(whole) then
        return whole, "single_clause"
    end
    local maxParts = math.min(
        Turn.MAX_PARTS,
        math.max(1, math.floor(tonumber(options.maxParts) or Turn.DEFAULT_MAX_PARTS))
    )
    local split = ClauseSplitter.Split(text, options.groupParticipants, { maxParts = maxParts })
    local parsed = (#split.clauses >= 2) and parseParts(split.clauses, parseCandidates, options) or nil
    if not parsed or #parsed < 2 then
        parsed = tryExactAndPairFallback(text, maxParts, parseCandidates, options)
    end
    if not parsed or #parsed < 2 then
        if split.selfCorrected == true and #split.clauses == 1 then
            local single = parseCandidates(split.clauses[1].text, options)
            if candidateSetIsUsable(single) then return single, "single_clause" end
        end
        return whole, "single_clause"
    end
    return {
        schemaVersion = Turn.VERSION,
        kind = "semantic_dialogue_turn",
        compound = true,
        rawText = text,
        audienceScope = split.audienceScope,
        selfCorrected = split.selfCorrected == true,
        parts = parsed,
        diagnostics = {
            parser = "core_clause_splitter_turn",
            partCount = #parsed,
            maxParts = Turn.MAX_PARTS,
        },
    }, "compound"
end

return Turn
