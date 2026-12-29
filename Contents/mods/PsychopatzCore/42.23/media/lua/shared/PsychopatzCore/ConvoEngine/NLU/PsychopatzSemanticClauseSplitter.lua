-- Unified Verb-Aware Multi-Clause Script Splitter for PsychopatzCore Semantics.
-- Single clause splitter serving DialogueTurn, client/server pipelines, and convo_sandbox:
--   * Verb-gated " and " splitting via LexiconRegistry (verb_lexemes) / VerbForms
--     (splits "go near the trash bin and stay there" while preserving "Meghan and Rory" and "food and water")
--   * Cross-clause object ("it"/"them") & spatial ("there") anaphora + container carryover
--   * Self-correction ("actually...", "wait, no...") replacement
--   * Exclusions ("except...", "not the...") -> excludeFilter
--   * Quantity extraction via PsychopatzSemanticQuantity
-- Kahlua2-safe Lua 5.1; <= 330 LOC.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local ClausePreParser = Semantics.ClausePreParser
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticClausePreParser"
local Quantity = Semantics.Quantity
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticQuantity"
local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

local Splitter = Semantics.ClauseSplitter or {}
Semantics.ClauseSplitter = Splitter

Splitter.VERSION = 2
Splitter.MAX_CLAUSES = 5

local ANAPHORA_OBJECTS = {
    it = true, them = true, those = true, that = true, em = true,
}

local ROOM_WORDS = {
    room = true, kitchen = true, bedroom = true, bathroom = true,
    garage = true, pantry = true, basement = true, attic = true,
    hallway = true, office = true, living = true, storage = true,
    warehouse = true, shop = true, store = true, clinic = true,
    house = true, building = true, area = true, place = true,
}

local AREA_PREPS = { ["in"] = true, on = true, inside = true, around = true }
local TARGET_PREPS = { from = true, at = true, to = true, into = true, onto = true, by = true, near = true, out = true }
local AREA_DETS = { this = true, the = true, that = true }
local AREA_TAILS = { "on the ground", "in the area", "in this area", "around here", "right here", "nearby", "around", "here" }

local SELF_CORRECTION_MARKERS = {
    "wait,%s*no[,%s]+", "wait%s+no[,%s]+", "no,%s*wait[,%s]+",
    "scratch%s+that[,%s]+", "actually,%s+", "actually%s+", "i%s+mean[,%s]+",
}

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

local function isRegisteredPredicateVerb(word, nextWord)
    local lw = string.lower(trim(word))
    if lw == "" then return false end
    local two = (nextWord and nextWord ~= "") and (lw .. " " .. string.lower(trim(nextWord))) or nil
    if LexiconRegistry then
        if two and LexiconRegistry.LookupToken("verb_lexemes", two, "EN") then return true end
        if LexiconRegistry.LookupToken("verb_lexemes", lw, "EN") then return true end
    end
    local reg = Semantics.Registry
    if reg and type(reg.VerbForms) == "table" then
        if two and reg.VerbForms[two] ~= nil then return true end
        if reg.VerbForms[lw] ~= nil then return true end
    end
    local vf = Semantics.VerbFrameParser
    if vf and type(vf.VerbAliases) == "table" then
        if two and vf.VerbAliases["word:" .. two] ~= nil then return true end
        if vf.VerbAliases["word:" .. lw] ~= nil then return true end
    end
    return false
end

local function applySelfCorrection(text)
    local lower = string.lower(text)
    local bestEnd = nil
    for i = 1, #SELF_CORRECTION_MARKERS do
        local pat = SELF_CORRECTION_MARKERS[i]
        local searchPos = 1
        while true do
            local s, e = string.find(lower, pat, searchPos)
            if not s then break end
            local validBoundary = (s == 1)
                or string.match(string.sub(lower, s - 1, s - 1), "[%s,;%.!?]") ~= nil
            if validBoundary and (bestEnd == nil or e > bestEnd) then
                bestEnd = e
            end
            searchPos = e + 1
        end
    end
    if bestEnd and bestEnd < #text then
        local tail = trim(string.sub(text, bestEnd + 1))
        if tail ~= "" then return tail, true end
    end
    return text, false
end

local EXCLUSION_PATTERNS = {
    "^(.-)%s+except%s+for%s+(%S.*)$", "^(.-)%s+except%s+(%S.*)$",
    "^(.-)%s+but%s+not%s+the%s+(%S.*)$", "^(.-)%s+but%s+not%s+(%S.*)$", "^(.-),?%s+not%s+the%s+(%S.*)$",
}

local function extractExclusion(text)
    local lower = string.lower(text)
    for i = 1, #EXCLUSION_PATTERNS do
        local head, excl = string.match(lower, EXCLUSION_PATTERNS[i])
        if head and excl then
            local cleanHead = trim(string.sub(text, 1, #head))
            local cleanExcl = trim(excl):gsub("^the%s+", ""):gsub("^any%s+", "")
            if cleanHead ~= "" and cleanExcl ~= "" then return cleanHead, cleanExcl end
        end
    end
    return text, nil
end

local function extractAreaScope(text)
    local lower = string.lower(text)
    local prep, det, place = string.match(lower, "%s+(%a+)%s+(%a+)%s+(%a+)%s*$")
    if prep and AREA_PREPS[prep] and det and AREA_DETS[det] and place and ROOM_WORDS[place] then
        local scopeKind = (place == "area" or place == "place") and "area"
            or (place == "house" or place == "building") and "building" or "room"
        local suffix = prep .. " " .. det .. " " .. place
        return trim(string.sub(text, 1, #text - #suffix)), { kind = scopeKind, room = place, currentOnly = (det == "this") }
    end
    if not (prep and TARGET_PREPS[prep]) then
        local dDet, dPlace = string.match(lower, "%s+(%a+)%s+(%a+)%s*$")
        if dDet and AREA_DETS[dDet] and dPlace and ROOM_WORDS[dPlace] then
            local scopeKind = (dPlace == "area" or dPlace == "place") and "area"
                or (dPlace == "house" or dPlace == "building") and "building" or "room"
            local suffix = dDet .. " " .. dPlace
            return trim(string.sub(text, 1, #text - #suffix)), { kind = scopeKind, room = dPlace, currentOnly = (dDet == "this") }
        end
    end
    for i = 1, #AREA_TAILS do
        local tail = AREA_TAILS[i]
        if #lower > #tail and string.sub(lower, -#tail) == tail
            and string.sub(lower, -(#tail + 1), -(#tail + 1)) == " "
        then
            return trim(string.sub(text, 1, #text - #tail)), { kind = "area", label = tail }
        end
    end
    return text, nil
end

local function detectQuantity(text)
    local lower = string.lower(text)
    if string.find(lower, "%f[%a]all%f[%A]") or string.find(lower, "%f[%a]everything%f[%A]")
        or string.find(lower, "%f[%a]every%f[%A]")
    then
        return "all"
    end
    local parsed = Quantity.Parse(lower)
    if parsed.numeric ~= nil then return parsed.numeric end
    local numTok = string.match(lower, "%f[%w](%d+)%f[%W]")
    if numTok then
        local n = tonumber(numTok)
        if n and n >= 1 then return math.floor(n) end
    end
    if string.find(lower, "%f[%a]some%f[%A]") then return "some" end
    return "all"
end

-- Split a segment on bare " and " ONLY when the token immediately after "and"
-- resolves to a registered predicate verb in LexiconRegistry / VerbForms.
local function splitVerbGatedAnd(segment, out, maxParts)
    local lower = string.lower(segment)
    local segStart = 1
    local searchPos = 1
    while #out < maxParts - 1 do
        local pos, endPos = string.find(lower, "%s+and%s+", searchPos)
        if not pos then break end
        local afterStr = trim(string.sub(segment, endPos + 1))
        local w1, w2 = string.match(afterStr, "^(%S+)%s*(%S*)")
        if w1 and isRegisteredPredicateVerb(w1, w2) then
            local head = trim(string.sub(segment, segStart, pos - 1))
            if head ~= "" then out[#out + 1] = head end
            segStart = endPos + 1
            searchPos = segStart
        else
            searchPos = endPos + 1
        end
    end
    if #out < maxParts and segStart <= #segment then
        local tail = trim(string.sub(segment, segStart))
        if tail ~= "" then out[#out + 1] = tail end
    end
end

local function rawSplitClauses(coreBody, maxParts)
    local s = trim(coreBody)
    if s == "" then return {} end
    maxParts = tonumber(maxParts) or Splitter.MAX_CLAUSES
    local work = s
    work = string.gsub(work, "%s*;%s*", "\1")
    work = string.gsub(work, "%.%s+", "\1")
    work = string.gsub(work, "%?%s+", "\1")
    work = string.gsub(work, "!%s+", "\1")
    work = string.gsub(work, "%s*,%s*[Aa][Nn][Dd]%s+[Tt][Hh][Ee][Nn]%s+", "\1")
    work = string.gsub(work, "%s+[Aa][Nn][Dd]%s+[Tt][Hh][Ee][Nn]%s+", "\1")
    work = string.gsub(work, "%s*,%s*[Tt][Hh][Ee][Nn]%s+", "\1")
    work = string.gsub(work, "%s+[Tt][Hh][Ee][Nn]%s+", "\1")
    work = string.gsub(work, "%s*,%s*[Aa][Nn][Dd]%s+", "\1")
    work = string.gsub(work, "%s*,%s*", "\1")

    local parts = {}
    for seg in string.gmatch(work, "[^\1]+") do
        local c = trim(seg):gsub("[%?%!%.]+$", "")
        c = trim(c)
        if c ~= "" and #parts < maxParts then
            splitVerbGatedAnd(c, parts, maxParts)
        end
    end
    return parts
end

function Splitter.Split(rawText, participants, options)
    options = type(options) == "table" and options or {}
    local raw = trim(rawText)
    if raw == "" then
        return { rawText = raw, audienceScope = { scope = "DEFAULT" }, clauses = {}, isChained = false, selfCorrected = false }
    end

    local correctedBody, selfCorrected = applySelfCorrection(raw)
    local leadFrame = ClausePreParser.Analyze(correctedBody, participants)
    local sharedScope = leadFrame.audienceScope or { scope = "DEFAULT" }
    local body = correctedBody
    if sharedScope.scope ~= "DEFAULT" then
        local afterScope = correctedBody
        if sharedScope.matchedPhrase then
            local p = string.lower(sharedScope.matchedPhrase)
            local pos = string.find(string.lower(correctedBody), p, 1, true)
            if pos and pos <= 6 then
                afterScope = trim(string.sub(correctedBody, pos + #p)):gsub("^[,:%-]+%s*", "")
                afterScope = trim(afterScope)
            end
        elseif sharedScope.scope == "INDIVIDUAL" then
            local afterComma = string.match(correctedBody, "^[^,]+,%s*(.+)$")
            if afterComma and trim(afterComma) ~= "" then afterScope = trim(afterComma) end
        end
        if afterScope ~= "" then body = afterScope end
    end

    local maxParts = tonumber(options.maxParts) or Splitter.MAX_CLAUSES
    local segments = rawSplitClauses(body, maxParts)
    if #segments == 0 then segments = { body } end

    local clauses = {}
    for i = 1, #segments do
        local seg = segments[i]
        local noExclSeg, excludeFilter = extractExclusion(seg)
        local cleanSeg, areaScope = extractAreaScope(noExclSeg)
        local qty = detectQuantity(cleanSeg)
        clauses[#clauses + 1] = {
            index = i,
            rawText = seg,
            text = cleanSeg,
            quantity = qty,
            areaScope = areaScope,
            excludeFilter = excludeFilter,
        }
    end

    return {
        rawText = raw,
        audienceScope = sharedScope,
        clauses = clauses,
        isChained = #clauses > 1,
        selfCorrected = selfCorrected == true,
    }
end

local function isSpatialAnaphoraTarget(target)
    if type(target) == "table" and target.reference == "THAT" then return true end
    if type(target) == "string" then
        local lt = string.lower(trim(target))
        return lt == "there" or lt == "over there"
    end
    return false
end

function Splitter.ParseScript(rawText, parser, options)
    options = type(options) == "table" and options or {}
    local split = Splitter.Split(rawText, options.groupParticipants, options)
    local parsedSteps = {}
    local lastObject, lastTarget, lastAction = nil, nil, nil

    for i = 1, #split.clauses do
        local clause = split.clauses[i]
        local ir = parser.Parse(clause.text, options)
        if type(ir) == "table" and (tonumber(ir.confidence) or 0) > 0 then
            ir.extensions = type(ir.extensions) == "table" and ir.extensions or {}
            -- Resolve object anaphora ("put it in the crate", "drop them here")
            if type(ir.object) == "string" and ANAPHORA_OBJECTS[string.lower(ir.object)] and lastObject then
                ir.object = lastObject
            elseif ir.object == nil and (ir.action == "STORE" or ir.action == "DROP") and lastObject then
                ir.object = lastObject
            end
            -- Resolve spatial "there" anaphora ("go near the trash bin and stay there")
            if isSpatialAnaphoraTarget(ir.target) and lastTarget then
                ir.target = lastTarget
                ir.extensions.spatialAnaphora = lastTarget
                ir.extensions.anchor = lastTarget
            end
            -- Carry container target from preceding MOVE_TO into bare FETCH ("go to the fridge, grab the food")
            if ir.action == "FETCH" and not ir.source and not ir.target and not clause.areaScope
                and lastAction == "MOVE_TO" and lastTarget and lastTarget ~= "home"
            then
                ir.source = lastTarget
                ir.extensions.inheritedContainer = lastTarget
            end

            if type(ir.object) == "string" and ir.object ~= "" and not ANAPHORA_OBJECTS[string.lower(ir.object)] then
                local lo = string.lower(ir.object)
                lastObject = (lo == "everything" or lo == "all" or lo == "all items") and "all" or ir.object
            end
            if type(ir.target) == "string" and ir.target ~= "" and not isSpatialAnaphoraTarget(ir.target) then
                lastTarget = ir.target
            elseif type(ir.source) == "string" and ir.source ~= "" then
                lastTarget = ir.source
            elseif type(ir.destination) == "string" and ir.destination ~= "" then
                lastTarget = ir.destination
            end
            lastAction = ir.action

            if ir.extensions.quantity == nil then
                ir.extensions.quantity = clause.quantity
            end
            if clause.areaScope then ir.extensions.areaScope = clause.areaScope end
            if clause.excludeFilter then ir.extensions.excludeFilter = clause.excludeFilter end
            if split.selfCorrected then ir.extensions.selfCorrected = true end
            if split.audienceScope and split.audienceScope.scope ~= "DEFAULT" and not ir.extensions.audienceScope then
                ir.extensions.audienceScope = split.audienceScope
            end
            parsedSteps[#parsedSteps + 1] = ir
        end
    end

    return {
        rawText = split.rawText,
        audienceScope = split.audienceScope,
        selfCorrected = split.selfCorrected == true,
        isChained = #parsedSteps > 1,
        steps = parsedSteps,
        lastObject = lastObject,
        lastTarget = lastTarget,
    }
end

return Splitter
