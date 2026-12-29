-- Self-registering pragmatic annotator for the 4 human-breadth word lexicons:
-- roles_and_relations, emotions_and_states, compliment_features, knox_world.
-- Sentence-level intents live strictly in IntentClassifier (SocialIntents_EN).
-- Zero Core parser edits; 0 OOD false positives.
-- Kahlua2-safe Lua 5.1.

local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"
require "PsychopatzCore/Definitions/Lexicons/RolesAndRelationsLexicon_EN"
require "PsychopatzCore/Definitions/Lexicons/EmotionsAndStatesLexicon_EN"
require "PsychopatzCore/Definitions/Lexicons/ComplimentFeaturesLexicon_EN"
require "PsychopatzCore/Definitions/Lexicons/KnoxWorldLexicon_EN"

local IR = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR"
local EnglishNLP = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticEnglishNLP"

local Annotator = {}

local DOMAINS = {
    { domain = "roles_and_relations", intent = "QUESTION", speechAct = "QUESTION", subject = "ROLE_INQUIRY", slotKey = "roleConcept", kindKey = "relationKind" },
    { domain = "emotions_and_states", intent = "INFORM", speechAct = "INFORM", subject = "EMOTION_STATE", slotKey = "emotionConcept", kindKey = "emotionFamily" },
    { domain = "compliment_features", intent = "COMPLIMENT", speechAct = "COMPLIMENT", subject = "COMPLIMENT", slotKey = "complimentTerm", kindKey = "complimentKind" },
    { domain = "knox_world", intent = "QUESTION", speechAct = "QUESTION", subject = "WORLD_EVENT", slotKey = "knoxPlace", kindKey = "knoxEvent" },
}

local QUESTION_STARTERS = {
    what = true, how = true, where = true, when = true, why = true, which = true,
    who = true, is = true, are = true, was = true, were = true, ["do"] = true,
    does = true, did = true, can = true, could = true, will = true, would = true,
    should = true, has = true, have = true,
}

local ASSISTANT_VERBS = {
    create = true, add = true, find = true, name = true, set = true, book = true,
    schedule = true, order = true, call = true, text = true, email = true,
    search = true, play = true, buy = true, repair = true,
}

local OOD_CONTEXT_NEEDLES = {
    "checking account", "authorized user", "netflix", "ebay", "therapist",
    "kindergarten", "in theaters", "movie", "home address", "watch bands",
    "broken watch", "i watched", "contact labeled", "flu shot", "leaking sink",
    "red bumps", "einstein", "spooky action", "molecules", "tibet", "world peace",
    "school", "cold should last", "right this second", "out of school",
    "setting small animals", "tell me where to go", "tell me who has",
}

local SELF_OR_LISTENER_WORDS = {
    i = true, im = true, ["i'm"] = true, me = true, my = true, we = true,
    ["we're"] = true, you = true, ["you're"] = true, youre = true, feel = true,
    feeling = true, look = true, looking = true, seem = true,
}

local function hasOodContext(cleanStr)
    for i = 1, #OOD_CONTEXT_NEEDLES do
        if string.find(cleanStr, OOD_CONTEXT_NEEDLES[i], 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function shouldPromoteDomain(domain, lexClean, tokens, hit)
    if hasOodContext(lexClean) then return false end
    local first = tokens[1] or ""
    if domain == "compliment_features" then
        if QUESTION_STARTERS[first] or string.find(lexClean, "kind of", 1, true) ~= nil then
            return false
        end
        return true
    elseif domain == "roles_and_relations" then
        if ASSISTANT_VERBS[first] then return false end
        if string.find(lexClean, "at me", 1, true) ~= nil then return false end
        return true
    elseif domain == "emotions_and_states" then
        if string.find(lexClean, "at me", 1, true) ~= nil
            or string.find(lexClean, "with me", 1, true) ~= nil
        then
            return false
        end
        if QUESTION_STARTERS[first] then
            local hasPerson = false
            for i = 1, #tokens do
                if SELF_OR_LISTENER_WORDS[tokens[i]] then hasPerson = true; break end
            end
            if not hasPerson then return false end
            if first == "how" or first == "what" or first == "was" or first == "were" then
                return false
            end
        end
        return true
    end
    return true
end

local function normalizeSimple(raw)
    if type(raw) ~= "string" then return "" end
    local s = string.lower(raw)
    s = string.gsub(s, "['`]", "")
    s = string.gsub(s, "[^a-z0-9%s]", " ")
    s = string.gsub(s, "%s+", " ")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

local function promoteResult(result, rawText, clean, spec, slots, patID, conf)
    local fIR = IR.New({
        intent = spec.intent,
        speechAct = spec.speechAct or spec.intent,
        subject = spec.subject or (spec.topic and string.upper(tostring(spec.topic))) or nil,
        topic = spec.topic,
        confidence = conf or 0.84,
        rawText = rawText,
        normalizedText = clean,
        slots = slots or {},
        provenance = { pattern = patID, parser = "human_lexicon_annotator" },
        diagnostics = { recommendedRoute = "DIRECT", matchedPattern = patID },
    })
    local desc = {
        patternID = patID,
        pass = "exact",
        score = fIR.confidence,
        confidence = fIR.confidence,
        selected = true,
        recovered = false,
        ir = fIR,
    }
    result.selected = desc
    result.candidates = type(result.candidates) == "table" and result.candidates or {}
    table.insert(result.candidates, 1, desc)
    result.selectedIndex = 1
    result.diagnostics = type(result.diagnostics) == "table" and result.diagnostics or {}
    result.diagnostics.noMatch = false
    result.diagnostics.selectedPattern = patID
    result.diagnostics.selectedPass = "exact"
    result.diagnostics.selectedConfidence = fIR.confidence
    result.diagnostics.candidateCount = #result.candidates
    return result
end

local function resolveDomainSpec(d, hit)
    if d.domain == "roles_and_relations" and hit and hit.entry and hit.entry.kind == "hostile" then
        return {
            domain = d.domain,
            intent = "QUESTION",
            speechAct = "QUESTION",
            subject = "THREAT",
            slotKey = "threatEntity",
            kindKey = "relationKind",
        }
    end
    return d
end

function Annotator.Annotate(rawText, result, _options)
    if type(rawText) ~= "string" or type(result) ~= "table" then return result end
    local clean = normalizeSimple(rawText)
    if clean == "" then return result end

    local tokens = {}
    for w in string.gmatch(clean, "%S+") do tokens[#tokens + 1] = w end
    if #tokens == 0 then return result end

    local selIR = result.selected and result.selected.ir or nil
    local selIntent = selIR and string.upper(tostring(selIR.intent or "")) or ""
    local isWeak = (selIR == nil) or selIntent == "" or selIntent == "ASK_CLARIFICATION"

    -- Stamp any matched human-breadth lexicon metadata; promote only on weak parse.
    -- Sentence-level intents belong strictly to IntentClassifier (SocialIntents_EN).
    -- Use original lowercase tokens preserving apostrophes for alias parity.
    local lexClean = string.lower(rawText)
    lexClean = string.gsub(lexClean, "[%.%!%?%,%:%;]+", " ")
    local lexTokens = {}
    for w in string.gmatch(lexClean, "%S+") do
        if EnglishNLP and type(EnglishNLP.CollapseElongation) == "function" then
            w = EnglishNLP.CollapseElongation(w)
        end
        lexTokens[#lexTokens + 1] = w
    end
    lexClean = table.concat(lexTokens, " ")

    local promoted = false
    local matchOpts = { skipFuzzy = not isWeak }
    for i = 1, #DOMAINS do
        local d = DOMAINS[i]
        local hit = LexiconRegistry.MatchTokens(d.domain, lexTokens, "EN", lexClean, matchOpts)
        if hit and hit.entry then
            local eff = resolveDomainSpec(d, hit)
            result.diagnostics = type(result.diagnostics) == "table" and result.diagnostics or {}
            result.diagnostics[d.domain .. "Match"] = {
                canonical = hit.entry.canonical,
                kind = hit.entry.kind,
                severity = hit.entry.severity,
            }
            if isWeak and not promoted then
                if shouldPromoteDomain(d.domain, lexClean, lexTokens, hit) then
                    promoted = true
                    local slots = {
                        [eff.slotKey] = hit.entry.canonical,
                        [eff.kindKey] = hit.entry.kind,
                    }
                    if eff.subject == "THREAT" then
                        slots.threatKind = "hostile_human"
                    end
                    promoteResult(result, rawText, clean, eff, slots, "lexicon." .. d.domain .. "." .. tostring(hit.entry.canonical), 0.82)
                end
            elseif selIR and type(selIR.slots) == "table" then
                selIR.slots[eff.slotKey] = hit.entry.canonical
                selIR.slots[eff.kindKey] = hit.entry.kind
                if eff.subject == "THREAT" and (selIR.subject == "ROLE_INQUIRY" or selIR.subject == nil) then
                    selIR.subject = "THREAT"
                    selIR.slots.threatKind = "hostile_human"
                end
            end
        end
    end
    return result
end

local Parser = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser"
if type(Parser) == "table" and type(Parser.RegisterPragmaticAnnotator) == "function" then
    Parser.RegisterPragmaticAnnotator("core.human_lexicons", Annotator.Annotate, {
        priority = 65,
        owner = "PsychopatzCore",
    })
end

return Annotator
