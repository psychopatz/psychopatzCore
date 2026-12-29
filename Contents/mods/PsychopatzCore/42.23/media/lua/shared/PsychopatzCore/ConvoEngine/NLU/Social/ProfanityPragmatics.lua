-- 7-context pragmatic router for profanity, survival insults, and hate speech.
-- Reads strictly from LexiconRegistry + ProfanityLexicon_EN (zero duplicate word lists).
-- Hard invariant: kind == "hate_speech" NEVER populates slots.insultTerm and NEVER mirrors.
-- Kahlua2 / Lua 5.1 safe (no bare table.sort, no next(), no hot-path closures).

local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"
local IR = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR"
local PragmaticRoles = require "PsychopatzCore/ConvoEngine/NLU/Social/PragmaticRoles"
local PragmaticCoherency = require "PsychopatzCore/ConvoEngine/NLU/Social/PragmaticCoherency"
local Matchers = require "PsychopatzCore/ConvoEngine/NLU/Social/ProfanityPragmatics_Matchers"
require "PsychopatzCore/Definitions/Lexicons/ProfanityLexicon_EN"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Pragmatics = PsychopatzCore.ConvoEngine.NLU.ProfanityPragmatics or {}
PsychopatzCore.ConvoEngine.NLU.ProfanityPragmatics = Pragmatics

local DOMAIN = "profanity"
local LANG = "EN"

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
    local prevIR = result.selected and result.selected.ir or nil
    local prevDiag = type(prevIR) == "table" and type(prevIR.diagnostics) == "table" and prevIR.diagnostics or nil
    local prevPattern = (prevDiag and prevDiag.matchedPattern)
        or (result.selected and result.selected.patternID)
        or patternID
    local effectivePattern = (prevIR and prevIR.intent == ir.intent and prevPattern) or patternID
    ir.confidence = confidence
    ir.provenance = { pattern = effectivePattern, parser = "lexicon_pragmatics" }
    ir.diagnostics = type(ir.diagnostics) == "table" and ir.diagnostics or {}
    ir.diagnostics.matchedPattern = effectivePattern
    ir.rawText = ir.rawText or (result and result.rawText) or ""
    ir.normalizedText = ir.normalizedText or (result and result.normalizedText) or ir.rawText
    local desc = {
        patternID = effectivePattern,
        pass = "exact",
        score = confidence,
        confidence = confidence,
        selected = true,
        recovered = false,
        ir = ir,
    }
    -- Pragmatic override replaces superseded raw candidates so downstream selectors
    -- cannot resurrect the wrong pragmatic frame.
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

local function buildSocialIR(intent, speechAct, valence, intensity, socialCtx, subject)
    local resolvedSubject = subject
    if resolvedSubject == nil and socialCtx and socialCtx.directed == true then
        resolvedSubject = "RECIPIENT"
    end
    return IR.New({
        intent = intent,
        speechAct = speechAct,
        subject = resolvedSubject,
        confidence = 0.96,
        emotionalState = { valence = valence, intensity = intensity },
        modifiers = { directed = socialCtx.directed ~= false },
        socialContext = socialCtx,
        slots = {},
        diagnostics = { recommendedRoute = "DIRECT" },
    })
end

Pragmatics.StripProfaneIntensifiers = Matchers.StripProfaneIntensifiers

local SOCIAL_ACTS = {
    INSULT = true, HOSTILE_REMARK = true, SWEAR_VENT = true, COMPLAIN = true,
    SELF_REFLECTION = true, HATE_SPEECH = true, THREATEN = true, MOCK = true,
    ASK_CLARIFICATION = true,
}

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

    if roles.factuality == "PROTEST" then
        local ir = buildSocialIR("COMPLAIN", "COMPLAIN", "negative", "mild", {
            directed = false, protest = true, factuality = "PROTEST",
        })
        if match and match.entry then attachLexSlots(ir, match.entry, false) end
        setSelected(result, "lexicon.protest", ir, 0.96)
        return result
    end
    if roles.factuality == "REPORTED" or roles.factuality == "HYPOTHETICAL" then
        local ir = buildSocialIR("INFORM", "INFORM", "neutral", "mild", {
            directed = false, factuality = roles.factuality,
            reportedSpeech = (roles.factuality == "REPORTED"),
            hypothetical = (roles.factuality == "HYPOTHETICAL"),
        })
        if match and match.entry then attachLexSlots(ir, match.entry, false) end
        setSelected(result, "lexicon." .. string.lower(roles.factuality), ir, 0.94)
        return result
    end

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
            directed = true, hateSpeech = true, playerTone = "hostile",
            playerRude = true, factuality = roles.factuality,
        })
        attachLexSlots(ir, hateEntry, false)
        setSelected(result, "lexicon.hate_speech", ir, 0.99)
        return result
    end

    if roles.subject == "THIRD_PARTY" and roles.target == "THIRD_PARTY" and not roles.targetFlipped
        and match and match.entry
        and (match.entry.form == "noun" or match.entry.form == "adj" or match.entry.form == "phrase")
    then
        local ir = buildSocialIR("INFORM", "INFORM", "negative", "mild", {
            directed = false, target = "THIRD_PARTY",
            thirdPartyPronoun = roles.thirdPartyPronoun,
            resolvedTargetName = roles.resolvedTargetName,
        }, "THIRD_PARTY")
        attachLexSlots(ir, match.entry, false)
        setSelected(result, "lexicon.third_party_remark", ir, 0.94)
        return result
    end

    if roles.sarcasm then
        local ir = buildSocialIR("MOCK", "MOCK", "negative", "mild", {
            directed = true, sarcasm = true, playerTone = "mocking", playerRude = true,
        })
        setSelected(result, "lexicon.sarcasm", ir, 0.94)
        return result
    end

    local posAct = Matchers.IsPositiveProfanity(clean)
    if posAct then
        local ir = buildSocialIR(posAct, posAct, "positive", "moderate", {
            directed = (posAct ~= "AGREE"), affiliative = true, profaneModifier = true,
        })
        setSelected(result, "lexicon.positive_" .. string.lower(posAct), ir, 0.97)
        return result
    end
    if match and match.entry and roles.subject == "LISTENER" and roles.negated and Matchers.IsNegatedCompliment(clean) then
        local ir = buildSocialIR("COMPLIMENT", "COMPLIMENT", "positive", "mild", {
            directed = true, affiliative = true, negatedNegative = true,
        })
        ir.modifiers.negated = true
        setSelected(result, "lexicon.negated_insult", ir, 0.98)
        return result
    end

    local selIR = result.selected and result.selected.ir
    local selIntent = selIR and string.upper(tostring(selIR.intent or "")) or ""
    if match and match.entry and Matchers.IsSecondPerson(clean) and roles.target ~= "SELF"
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
            directed = true, playerTone = "hostile", playerRude = true,
        })
        attachLexSlots(ir, match.entry, false)
        setSelected(result, isViolence and "lexicon.profane_threat" or "lexicon.directed_profanity", ir, 0.97)
        return result
    end

    if selIR and selIntent ~= "" and not SOCIAL_ACTS[selIntent] and match and match.entry and match.entry.form == "expletive" then
        selIR.socialContext = type(selIR.socialContext) == "table" and selIR.socialContext or {}
        selIR.socialContext.playerTone = "rough"
        selIR.socialContext.profaneModifier = true
        selIR.socialContext.playerRude = true
        result.diagnostics.playerTone = "rough"
        return result
    end

    local complaintTarget = roles.complaintTarget or Matchers.MatchWorldComplaint(roles.mainClause)
    if complaintTarget then
        local ir = buildSocialIR("COMPLAIN", "COMPLAIN", "negative", "moderate", {
            directed = false, worldDirected = true, target = "WORLD", contrast = roles.contrast,
        }, "WORLD")
        ir.slots.complaintTarget = { type = "TEXT", value = complaintTarget }
        setSelected(result, "lexicon.world_complaint", ir, 0.97)
        return result
    end

    local isIdentityIntro = (selIR and (selIntent == "INTRODUCE" or selIR.subject == "IDENTITY" or tostring(selIR.action or "") == "INTRODUCE"))
        or (result.selected and string.find(tostring(result.selected.patternID or ""), "intro", 1, true) ~= nil)
        or string.find(clean, "is my name", 1, true) ~= nil
        or string.find(clean, "my name is", 1, true) ~= nil
    if isIdentityIntro then
        return result
    end
    local hasSelfInsultCue = (match and match.entry and match.entry.form == "adj")
        or string.find(roles.mainClause, "%f[%a]a%f[%A]") ~= nil
        or string.find(roles.mainClause, "%f[%a]an%f[%A]") ~= nil
        or string.find(roles.mainClause, "%f[%a]so%f[%A]") ~= nil
        or string.find(roles.mainClause, "%f[%a]such%f[%A]") ~= nil
        or string.find(roles.mainClause, "%f[%a]fucking%f[%A]") ~= nil
        or string.find(roles.mainClause, "^i feel ") ~= nil
    if match and match.entry and roles.subject == "SELF" and roles.target == "SELF" and hasSelfInsultCue and not isIdentityIntro then
        local ir = buildSocialIR("SELF_REFLECTION", "SELF_REFLECTION", "negative", "moderate", {
            directed = false, selfDirected = true, target = "SELF", reflectionType = "SELF_MOCKERY",
        }, "SELF")
        attachLexSlots(ir, match.entry, true)
        setSelected(result, "lexicon.self_reflection", ir, 0.97)
        return result
    end

    if Matchers.BARE_VENT_PHRASES[clean] then
        local ir = buildSocialIR("SWEAR_VENT", "SWEAR_VENT", "neutral", "moderate", {
            directed = false, venting = true, profaneModifier = true,
        })
        if match and match.entry then attachLexSlots(ir, match.entry, false) end
        setSelected(result, "lexicon.swear_vent", ir, 0.96)
        return result
    end

    if Matchers.IsNonProfaneThreat(clean) then
        local ir = buildSocialIR("THREATEN", "THREATEN", "negative", "critical", {
            directed = true, playerTone = "hostile", playerRude = true,
        })
        setSelected(result, "lexicon.threat_phrase", ir, 0.96)
        return result
    end
    if Matchers.IsMockingPhrase(clean) then
        local ir = buildSocialIR("MOCK", "MOCK", "negative", "moderate", {
            directed = true, playerTone = "mocking", playerRude = true,
        })
        setSelected(result, "lexicon.mock_phrase", ir, 0.95)
        return result
    end
    if Matchers.IsHostileDismissal(clean) then
        local ir = buildSocialIR("HOSTILE_REMARK", "HOSTILE_REMARK", "negative", "high", {
            directed = true, playerTone = "hostile", playerRude = true,
        })
        setSelected(result, "lexicon.hostile_dismissal", ir, 0.97)
        return result
    end

    if match and match.entry and (roles.target == "LISTENER" or roles.target == "LISTENER_KIN" or Matchers.IsSecondPerson(clean))
        and roles.target ~= "SELF"
        and match.entry.form == "expletive"
        and (selIntent == "" or selIntent == "ASK_CLARIFICATION" or selIntent == "HOSTILE_REMARK")
    then
        local ir = buildSocialIR("HOSTILE_REMARK", "HOSTILE_REMARK", "negative", "high", {
            directed = true, target = roles.target, playerTone = "hostile", playerRude = true,
        })
        attachLexSlots(ir, match.entry, false)
        setSelected(result, "lexicon.directed_profanity", ir, 0.96)
        return result
    end

    if match and match.entry and not Matchers.IsSelfDirected(clean)
        and match.entry.kind ~= "trade"
        and not (roles.subject == "SELF" and roles.target ~= "LISTENER" and roles.target ~= "LISTENER_KIN")
        and (match.entry.form == "noun" or match.entry.form == "adj" or match.entry.form == "phrase")
    then
        local shouldInsult = (selIntent == "INSULT")
            or (selIntent == "" or selIntent == "ASK_CLARIFICATION" or selIntent == "HOSTILE_REMARK")
            or Matchers.IsSecondPerson(clean)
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

local Parser = PsychopatzCore.ConvoEngine.NLU.Parser
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser"
if type(Parser) == "table" and type(Parser.RegisterPragmaticAnnotator) == "function" then
    Parser.RegisterPragmaticAnnotator("core.profanity", Pragmatics.AnnotateResult, {
        priority = 80,
        stripFn = Matchers.StripProfaneIntensifiers,
    })
end

return Pragmatics
