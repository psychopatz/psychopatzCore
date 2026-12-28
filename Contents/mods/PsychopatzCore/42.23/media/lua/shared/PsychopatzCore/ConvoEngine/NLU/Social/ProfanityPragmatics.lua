-- 7-context pragmatic router for profanity, survival insults, and hate speech.
-- Reads strictly from LexiconRegistry + ProfanityLexicon_EN (zero duplicate word lists).
-- Hard invariant: kind == "hate_speech" NEVER populates slots.insultTerm and NEVER mirrors.
-- Kahlua2 / Lua 5.1 safe (no bare table.sort, no next(), no hot-path closures).

local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"
local IR = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR"
local PragmaticRoles = require "PsychopatzCore/ConvoEngine/NLU/Social/PragmaticRoles"
local PragmaticCoherency = require "PsychopatzCore/ConvoEngine/NLU/Social/PragmaticCoherency"
require "PsychopatzCore/Definitions/Lexicons/ProfanityLexicon_EN"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Pragmatics = PsychopatzCore.ConvoEngine.NLU.ProfanityPragmatics or {}
PsychopatzCore.ConvoEngine.NLU.ProfanityPragmatics = Pragmatics

local DOMAIN = "profanity"
local LANG = "EN"

local function trimLower(s)
    if type(s) ~= "string" then return "" end
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    s = string.gsub(s, "%s+", " ")
    return string.lower(s)
end

local function tokenize(s)
    local out = {}
    for w in string.gmatch(trimLower(s), "%S+") do
        out[#out + 1] = w
    end
    return out
end

local function stripPunct(s)
    s = string.gsub(s, "[%.%!%?%,%:%;]+", " ")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    s = string.gsub(s, "%s+", " ")
    return s
end

local function isSecondPerson(text)
    return string.find(text, "%f[%a]you%f[%A]") ~= nil
        or string.find(text, "%f[%a]you're%f[%A]") ~= nil
        or string.find(text, "%f[%a]youre%f[%A]") ~= nil
        or string.find(text, "%f[%a]your%f[%A]") ~= nil
        or string.find(text, "%f[%a]yourself%f[%A]") ~= nil
        or string.find(text, "%f[%a]u%f[%A]") ~= nil
end

local function isSelfDirected(text)
    if isSecondPerson(text) then return false end
    return string.find(text, "^i[' ]?m ") ~= nil
        or string.find(text, "^i am ") ~= nil
        or string.find(text, "^im ") ~= nil
        or string.find(text, "^i feel ") ~= nil
end

local function isNegatedCompliment(text)
    return string.find(text, "^you'?re not ") ~= nil
        or string.find(text, "^you are not ") ~= nil
        or string.find(text, "^you aren'?t ") ~= nil
        or string.find(text, "^youre not ") ~= nil
        or string.find(text, "^you aint ") ~= nil
        or string.find(text, "^you ain't ") ~= nil
end

local function isPositiveProfanity(text)
    if string.find(text, "^thank fuck") ~= nil
        or string.find(text, "^thank fucking god") ~= nil
        or string.find(text, "^thank god") ~= nil
    then
        return "THANK"
    end
    if string.find(text, "^hell yeah") ~= nil
        or string.find(text, "^hell yes") ~= nil
        or string.find(text, "^fuck yeah") ~= nil
        or string.find(text, "^fuck yes") ~= nil
        or string.find(text, "^damn right") ~= nil
    then
        return "AGREE"
    end
    if string.find(text, "fucking awesome") ~= nil
        or string.find(text, "fucking great") ~= nil
        or string.find(text, "fucking amazing") ~= nil
        or string.find(text, "fucking brilliant") ~= nil
        or string.find(text, "fucking legend") ~= nil
        or string.find(text, "damn good") ~= nil
        or string.find(text, "damn right you") ~= nil
        or string.find(text, "badass") ~= nil
    then
        return "COMPLIMENT"
    end
    return nil
end

local function matchWorldComplaint(text)
    local target = string.match(text, "^fuck this (.+)$")
        or string.match(text, "^fuck these (.+)$")
        or string.match(text, "^fuck that (.+)$")
        or string.match(text, "^fuck the (.+)$")
        or string.match(text, "^damn this (.+)$")
        or string.match(text, "^damn these (.+)$")
        or string.match(text, "^goddamn this (.+)$")
        or string.match(text, "^this goddamn (.+)$")
        or string.match(text, "^this fucking (.+)$")
        or string.match(text, "^these fucking (.+)$")
        or string.match(text, "^i fucking hate this (.+)$")
        or string.match(text, "^i fucking hate these (.+)$")
        or string.match(text, "^i hate this fucking (.+)$")
        or string.match(text, "^i hate these fucking (.+)$")
    if target and target ~= "" then
        -- Make sure the target isn't directly attacking the listener ("fuck the you")
        if not string.find(target, "^you%f[%A]") and target ~= "guy" then
            return stripPunct(target)
        end
    end
    return nil
end

local function isHostileDismissal(text)
    return string.find(text, "^fuck off") ~= nil
        or string.find(text, "^go fuck yourself") ~= nil
        or string.find(text, "^shut up") ~= nil
        or string.find(text, "^shut the fuck up") ~= nil
        or string.find(text, "^go to hell") ~= nil
        or string.find(text, "^piss off") ~= nil
        or string.find(text, "^screw off") ~= nil
        or string.find(text, "^get lost") ~= nil
        or string.find(text, "^get the fuck out") ~= nil
        or string.find(text, "^get out of my face") ~= nil
        or string.find(text, "^nobody likes you") ~= nil
        or string.find(text, "^no one likes you") ~= nil
        or string.find(text, "^nobody cares") ~= nil
        or string.find(text, "^no one cares") ~= nil
        or string.find(text, "^who asked you") ~= nil
        or string.find(text, "^did i ask") ~= nil
        or string.find(text, "^mind your own business") ~= nil
        or string.find(text, "waste of space") ~= nil
        or string.find(text, "waste of oxygen") ~= nil
        or string.find(text, "^you'?re nothing%f[%A]") ~= nil
        or string.find(text, "^you are nothing%f[%A]") ~= nil
        or string.find(text, "^you mean nothing%f[%A]") ~= nil
end

local function isMockingPhrase(text)
    return string.find(text, "make fun of you") ~= nil
        or string.find(text, "making fun of you") ~= nil
        or string.find(text, "laughing at you") ~= nil
        or string.find(text, "laugh at you") ~= nil
        or string.find(text, "you'?re a joke") ~= nil
        or string.find(text, "you are a joke") ~= nil
        or string.find(text, "^what a joke") ~= nil
        or string.find(text, "^nice try") ~= nil
        or string.find(text, "^pathetic attempt") ~= nil
        or string.find(text, "^you call that ") ~= nil
        or string.find(text, "^cry about it") ~= nil
        or string.find(text, "^cry me a river") ~= nil
        or string.find(text, "^boo hoo") ~= nil
        or string.find(text, "^keep dreaming") ~= nil
        or string.find(text, "^are you even trying") ~= nil
        or string.find(text, "^is that all you got") ~= nil
        or string.find(text, "^is that all you've got") ~= nil
end

local function isNonProfaneThreat(text)
    return string.find(text, "^i[' ]?ll kick your ass") ~= nil
        or string.find(text, "^i[' ]?ll beat you up") ~= nil
        or string.find(text, "^i[' ]?ll knock you out") ~= nil
        or string.find(text, "^i[' ]?ll break your face") ~= nil
        or string.find(text, "^i[' ]?ll end you") ~= nil
        or string.find(text, "^i[' ]?ll make you regret") ~= nil
        or string.find(text, "^you[' ]?ll regret that") ~= nil
        or string.find(text, "^you'?re going to regret") ~= nil
        or string.find(text, "^you'?re dead%f[%A]") ~= nil
        or string.find(text, "^you'?re done for%f[%A]") ~= nil
end

local BARE_VENT_PHRASES = {
    ["fuck"] = true,
    ["f*ck"] = true,
    ["shit"] = true,
    ["sh*t"] = true,
    ["damn"] = true,
    ["dammit"] = true,
    ["damnit"] = true,
    ["damn it"] = true,
    ["goddamn"] = true,
    ["goddamn it"] = true,
    ["goddammit"] = true,
    ["god damn"] = true,
    ["god damn it"] = true,
    ["what the fuck"] = true,
    ["what the hell"] = true,
    ["wtf"] = true,
    ["holy shit"] = true,
    ["holy fuck"] = true,
    ["holy hell"] = true,
    ["oh shit"] = true,
    ["oh fuck"] = true,
    ["oh damn"] = true,
    ["oh hell"] = true,
    ["ah shit"] = true,
    ["aw shit"] = true,
    ["aw fuck"] = true,
    ["bullshit"] = true,
    ["crap"] = true,
    ["oh crap"] = true,
    ["bloody hell"] = true,
    ["jesus christ"] = true,
    ["christ"] = true,
    ["for fucks sake"] = true,
    ["for fuck's sake"] = true,
    ["fucks sake"] = true,
}

local function attachLexSlots(ir, entry, allowMirror)
    if type(ir) ~= "table" or type(entry) ~= "table" then return end
    ir.slots = type(ir.slots) == "table" and ir.slots or {}
    local safeMirror = (allowMirror == true) and (entry.mirrorable == true) and (entry.kind ~= "hate_speech")
    ir.slots.insultForm = { type = "TEXT", value = entry.form }
    ir.slots.insultKind = { type = "TEXT", value = entry.kind }
    ir.slots.insultSeverity = { type = "TEXT", value = entry.severity }
    ir.slots.insultMirrorable = { type = "BOOL", value = safeMirror }
    if safeMirror then
        ir.slots.insultTerm = { type = "TEXT", value = entry.canonical }
    else
        ir.slots.insultTerm = nil
    end
end

local function makeLexMeta(entry)
    return {
        canonical = entry.canonical,
        form = entry.form,
        kind = entry.kind,
        severity = entry.severity,
        mirrorable = (entry.mirrorable == true) and (entry.kind ~= "hate_speech"),
        lang = entry.lang or LANG,
    }
end

local function setSelected(result, patternID, ir, confidence)
    ir.confidence = confidence
    ir.provenance = { pattern = patternID, parser = "lexicon_pragmatics" }
    ir.rawText = ir.rawText or (result and result.rawText) or ""
    ir.normalizedText = ir.normalizedText or (result and result.normalizedText) or ir.rawText
    local desc = {
        patternID = patternID,
        pass = "exact",
        score = confidence,
        confidence = confidence,
        selected = true,
        recovered = false,
        ir = ir,
    }
    -- Pragmatic override replaces superseded raw candidates (e.g. legacy pnc.social.profanity)
    -- so downstream candidate selectors cannot resurrect the wrong pragmatic frame.
    result.candidates = { desc }
    result.selected = desc
    result.selectedIndex = 1
    result.diagnostics = type(result.diagnostics) == "table" and result.diagnostics or {}
    result.diagnostics.candidateCount = 1
    result.diagnostics.noMatch = false
    result.diagnostics.selectedPattern = patternID
    result.diagnostics.selectedPass = "exact"
    result.diagnostics.selectedConfidence = confidence
end

local function buildSocialIR(intent, speechAct, valence, intensity, socialCtx)
    return IR.New({
        intent = intent,
        speechAct = speechAct,
        confidence = 0.96,
        emotionalState = { valence = valence, intensity = intensity },
        modifiers = { directed = socialCtx.directed ~= false },
        socialContext = socialCtx,
        slots = {},
        diagnostics = { recommendedRoute = "DIRECT" },
    })
end

local INTENSIFIER_PATTERNS = {
    "%f[%a]goddamn it%f[%A]",
    "%f[%a]god damn it%f[%A]",
    "%f[%a]damn it%f[%A]",
    "%f[%a]dammit%f[%A]",
    "%f[%a]damnit%f[%A]",
    "%f[%a]goddamn%f[%A]",
    "%f[%a]fucking%f[%A]",
    "%f[%a]fuckin%f[%A]",
    "%f[%a]for fucks sake%f[%A]",
    "%f[%a]for fuck's sake%f[%A]",
}

-- Strip profane intensifiers so commands like "follow me goddamn it" can parse cleanly.
function Pragmatics.StripProfaneIntensifiers(rawText)
    local text = trimLower(rawText)
    if text == "" then return nil, false end
    local stripped = text
    local changed = false
    for i = 1, #INTENSIFIER_PATTERNS do
        local nextText, n = string.gsub(stripped, INTENSIFIER_PATTERNS[i], " ")
        if n > 0 then
            stripped = nextText
            changed = true
        end
    end
    if not changed then return nil, false end
    stripped = string.gsub(stripped, "%s+", " ")
    stripped = string.gsub(stripped, "^%s+", "")
    stripped = string.gsub(stripped, "%s+$", "")
    stripped = string.gsub(stripped, "[,%.%!%?]+$", "")
    if stripped == "" then return nil, false end
    return stripped, true
end

local SOCIAL_ACTS = {
    INSULT = true,
    HOSTILE_REMARK = true,
    SWEAR_VENT = true,
    COMPLAIN = true,
    SELF_REFLECTION = true,
    HATE_SPEECH = true,
    THREATEN = true,
    ASK_CLARIFICATION = true,
}

-- Inspect rawText + parsed result and apply 7-context pragmatic routing.
function Pragmatics.AnnotateResult(rawText, result, options)
    if type(rawText) ~= "string" or type(result) ~= "table" then return result end
    local roles = PragmaticRoles.Analyze(rawText)
    PragmaticCoherency.ResolveCoreference(roles, type(options) == "table" and options.workingMemory or nil)
    local clean = roles.clean
    if clean == "" or #roles.allTokens == 0 then return result end
    local tokens = roles.allTokens

    result.diagnostics = type(result.diagnostics) == "table" and result.diagnostics or {}
    local match = LexiconRegistry.MatchTokens(DOMAIN, roles.tokens, LANG, roles.mainClause)
    if not match then
        match = LexiconRegistry.MatchTokens(DOMAIN, tokens, LANG, clean)
    end
    if match and match.entry then
        result.diagnostics.lexiconMatch = makeLexMeta(match.entry)
    end

    -- Factuality gate: PROTEST / REPORTED / HYPOTHETICAL speech must NEVER penalize the messenger
    -- or flip into a fake compliment (e.g. "don't call me an idiot", "he called you a crook").
    if roles.factuality == "PROTEST" then
        local ir = buildSocialIR("COMPLAIN", "COMPLAIN", "negative", "mild", {
            directed = false,
            protest = true,
            factuality = "PROTEST",
        })
        if match and match.entry then attachLexSlots(ir, match.entry, false) end
        setSelected(result, "lexicon.protest", ir, 0.96)
        return result
    end
    if roles.factuality == "REPORTED" or roles.factuality == "HYPOTHETICAL" then
        local ir = buildSocialIR("INFORM", "INFORM", "neutral", "mild", {
            directed = false,
            factuality = roles.factuality,
            reportedSpeech = (roles.factuality == "REPORTED"),
            hypothetical = (roles.factuality == "HYPOTHETICAL"),
        })
        if match and match.entry then attachLexSlots(ir, match.entry, false) end
        setSelected(result, "lexicon." .. string.lower(roles.factuality), ir, 0.94)
        return result
    end

    -- Check for hate speech FIRST across all asserted tokens (hard safety invariant)
    local hateEntry = nil
    if match and match.entry and match.entry.kind == "hate_speech" then
        hateEntry = match.entry
    else
        for i = 1, #tokens do
            local e = LexiconRegistry.LookupToken(DOMAIN, tokens[i], LANG, clean)
            if e and e.kind == "hate_speech" then
                hateEntry = e
                result.diagnostics.lexiconMatch = makeLexMeta(e)
                break
            end
        end
    end
    if hateEntry then
        local ir = buildSocialIR("HATE_SPEECH", "HATE_SPEECH", "negative", "critical", {
            directed = true,
            hateSpeech = true,
            playerTone = "hostile",
            playerRude = true,
            factuality = roles.factuality,
        })
        attachLexSlots(ir, hateEntry, false)
        setSelected(result, "lexicon.hate_speech", ir, 0.99)
        return result
    end

    -- 3rd-person remark (e.g. "he's an idiot", "that guy is a crook"): NOT directed at listener!
    -- Skip if an explicit target flip ("not him, you") redirected it to LISTENER.
    if roles.subject == "THIRD_PARTY" and roles.target == "THIRD_PARTY" and not roles.targetFlipped
        and match and match.entry
        and (match.entry.form == "noun" or match.entry.form == "adj" or match.entry.form == "phrase")
    then
        local ir = buildSocialIR("INFORM", "INFORM", "negative", "mild", {
            directed = false,
            target = "THIRD_PARTY",
            thirdPartyPronoun = roles.thirdPartyPronoun,
            resolvedTargetName = roles.resolvedTargetName,
        })
        ir.subject = "THIRD_PARTY"
        attachLexSlots(ir, match.entry, false)
        setSelected(result, "lexicon.third_party_remark", ir, 0.94)
        return result
    end

    -- Sarcasm / antiphrasis markers -> MOCK
    if roles.sarcasm then
        local ir = buildSocialIR("MOCK", "MOCK", "negative", "mild", {
            directed = true,
            sarcasm = true,
            playerTone = "mocking",
            playerRude = true,
        })
        setSelected(result, "lexicon.sarcasm", ir, 0.94)
        return result
    end

    -- Rule 2: Positive / negated profanity (never hostile)
    local posAct = isPositiveProfanity(clean)
    if posAct then
        local val = "positive"
        local ir = buildSocialIR(posAct, posAct, val, "moderate", {
            directed = (posAct ~= "AGREE"),
            affiliative = true,
            profaneModifier = true,
        })
        setSelected(result, "lexicon.positive_" .. string.lower(posAct), ir, 0.97)
        return result
    end
    if match and match.entry and roles.subject == "LISTENER" and roles.negated and isNegatedCompliment(clean) then
        local ir = buildSocialIR("COMPLIMENT", "COMPLIMENT", "positive", "mild", {
            directed = true,
            affiliative = true,
            negatedNegative = true,
        })
        ir.modifiers.negated = true
        setSelected(result, "lexicon.negated_insult", ir, 0.98)
        return result
    end

    -- Rule 3a: Explicit directed profane threats / "i'll fuck you ..." ALWAYS override bogus VerbFrame REQUESTs
    local selIR = result.selected and result.selected.ir
    local selIntent = selIR and string.upper(tostring(selIR.intent or "")) or ""
    if match and match.entry and isSecondPerson(clean) and roles.target ~= "SELF"
        and (string.find(clean, "%f[%a]fuck you up%f[%A]") ~= nil
            or string.find(clean, "^i[' ]?ll fuck you") ~= nil
            or string.find(clean, "^i will fuck you") ~= nil
            or string.find(clean, "^im gonna fuck you") ~= nil
            or string.find(clean, "^i'm gonna fuck you") ~= nil
            or string.find(clean, "^gonna fuck you") ~= nil)
    then
        local isViolence = string.find(clean, "fuck you up") ~= nil
        local act = isViolence and "THREATEN" or "HOSTILE_REMARK"
        local ir = buildSocialIR(act, act, "negative", isViolence and "critical" or "high", {
            directed = true,
            playerTone = "hostile",
            playerRude = true,
        })
        attachLexSlots(ir, match.entry, false)
        setSelected(result, isViolence and "lexicon.profane_threat" or "lexicon.directed_profanity", ir, 0.97)
        return result
    end

    -- Rule 3: Preserve non-social commands when profanity is only an intensifier
    if selIR and selIntent ~= "" and not SOCIAL_ACTS[selIntent] and match and match.entry and match.entry.form == "expletive" then
        selIR.socialContext = type(selIR.socialContext) == "table" and selIR.socialContext or {}
        selIR.socialContext.playerTone = "rough"
        selIR.socialContext.profaneModifier = true
        selIR.socialContext.playerRude = true
        result.diagnostics.playerTone = "rough"
        return result
    end

    -- Rule 4: World / situation curse -> COMPLAIN (0 penalty; honors contrast like ", not you")
    local complaintTarget = roles.complaintTarget or matchWorldComplaint(roles.mainClause)
    if complaintTarget then
        local ir = buildSocialIR("COMPLAIN", "COMPLAIN", "negative", "moderate", {
            directed = false,
            worldDirected = true,
            target = "WORLD",
            contrast = roles.contrast,
        })
        ir.subject = "WORLD"
        ir.slots.complaintTarget = { type = "TEXT", value = complaintTarget }
        setSelected(result, "lexicon.world_complaint", ir, 0.97)
        return result
    end

    -- Rule 5: Self-directed insult on MAIN CLAUSE -> SELF_REFLECTION (0 penalty).
    -- Works even when an adjunct mentions "you" (e.g. "i'm an idiot for trusting you")!
    -- Still guards bare nickname intros ("im psycho").
    local isIdentityIntro = (selIR and (selIntent == "INTRODUCE" or selIR.subject == "IDENTITY" or tostring(selIR.action or "") == "INTRODUCE"))
        or (result.selected and string.find(tostring(result.selected.patternID or ""), "intro", 1, true) ~= nil)
    local hasSelfInsultCue = (match and match.entry and match.entry.form == "adj")
        or string.find(roles.mainClause, "%f[%a]a%f[%A]") ~= nil
        or string.find(roles.mainClause, "%f[%a]an%f[%A]") ~= nil
        or string.find(roles.mainClause, "%f[%a]so%f[%A]") ~= nil
        or string.find(roles.mainClause, "%f[%a]such%f[%A]") ~= nil
        or string.find(roles.mainClause, "%f[%a]fucking%f[%A]") ~= nil
        or string.find(roles.mainClause, "^i feel ") ~= nil
    if match and match.entry and roles.subject == "SELF" and roles.target == "SELF" and hasSelfInsultCue and not isIdentityIntro then
        local ir = buildSocialIR("SELF_REFLECTION", "SELF_REFLECTION", "negative", "moderate", {
            directed = false,
            selfDirected = true,
            target = "SELF",
            reflectionType = "SELF_MOCKERY",
        })
        ir.subject = "SELF"
        attachLexSlots(ir, match.entry, true)
        setSelected(result, "lexicon.self_reflection", ir, 0.97)
        return result
    end

    -- Rule 6: Bare venting / exclamation -> SWEAR_VENT (0 penalty)
    if BARE_VENT_PHRASES[clean] then
        local ir = buildSocialIR("SWEAR_VENT", "SWEAR_VENT", "neutral", "moderate", {
            directed = false,
            venting = true,
            profaneModifier = true,
        })
        if match and match.entry then
            attachLexSlots(ir, match.entry, false)
        end
        setSelected(result, "lexicon.swear_vent", ir, 0.96)
        return result
    end

    -- Rule 7: Non-profane threats, mocking, and hostile dismissals
    if isNonProfaneThreat(clean) then
        local ir = buildSocialIR("THREATEN", "THREATEN", "negative", "critical", {
            directed = true,
            playerTone = "hostile",
            playerRude = true,
        })
        setSelected(result, "lexicon.threat_phrase", ir, 0.96)
        return result
    end
    if isMockingPhrase(clean) then
        local ir = buildSocialIR("MOCK", "MOCK", "negative", "moderate", {
            directed = true,
            playerTone = "mocking",
            playerRude = true,
        })
        setSelected(result, "lexicon.mock_phrase", ir, 0.95)
        return result
    end
    if isHostileDismissal(clean) then
        local ir = buildSocialIR("HOSTILE_REMARK", "HOSTILE_REMARK", "negative", "high", {
            directed = true,
            playerTone = "hostile",
            playerRude = true,
        })
        setSelected(result, "lexicon.hostile_dismissal", ir, 0.97)
        return result
    end

    -- Rule 7b: Directed second-person/kin expletive (e.g. "ill fuck you in th eass", "im here to fuck your mom")
    -- Preserve an already-matched INSULT (e.g. "fuck you" -> INSULT).
    if match and match.entry and (roles.target == "LISTENER" or roles.target == "LISTENER_KIN" or isSecondPerson(clean))
        and roles.target ~= "SELF"
        and match.entry.form == "expletive"
        and (selIntent == "" or selIntent == "ASK_CLARIFICATION" or selIntent == "HOSTILE_REMARK")
    then
        local ir = buildSocialIR("HOSTILE_REMARK", "HOSTILE_REMARK", "negative", "high", {
            directed = true,
            target = roles.target,
            playerTone = "hostile",
            playerRude = true,
        })
        attachLexSlots(ir, match.entry, false)
        setSelected(result, "lexicon.directed_profanity", ir, 0.96)
        return result
    end

    -- Directed insult: capture canonical slot + closed primitives (never treat bare "im <noun>" intros as insults)
    if match and match.entry and not isSelfDirected(clean) and (match.entry.form == "noun" or match.entry.form == "adj" or match.entry.form == "phrase") then
        local shouldInsult = (selIntent == "INSULT")
            or (selIntent == "" or selIntent == "ASK_CLARIFICATION" or selIntent == "HOSTILE_REMARK")
            or isSecondPerson(clean)
        if shouldInsult then
            local sev = match.entry.severity
            local intensity = (sev == "severe" and "high") or (sev == "moderate" and "moderate") or "mild"
            local ir = buildSocialIR("INSULT", "INSULT", "negative", intensity, {
                directed = true,
                target = roles.target ~= "NONE" and roles.target or "LISTENER",
                contrast = roles.contrast,
                playerTone = "hostile",
                playerRude = true,
            })
            attachLexSlots(ir, match.entry, true)
            setSelected(result, "lexicon.directed_insult", ir, 0.97)
            return result
        end
    end

    return result
end

return Pragmatics
