-- Modular Clause Pre-Parser: extracts structured audience scope (GROUP,
-- INDIVIDUAL, GROUP_EXCEPT) and strips natural-language modal / politeness
-- wrappers before pattern or verb-frame matching.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local PreParser = PsychopatzCore.ConvoEngine.NLU.ClausePreParser or {}
PsychopatzCore.ConvoEngine.NLU.ClausePreParser = PreParser
local Internal = PreParser.Internal or {}
PreParser.Internal = Internal

PreParser.VERSION = 1

PreParser.BroadcastPhrases = PreParser.BroadcastPhrases or {
    "all of you guys",
    "every single one of you",
    "all of you",
    "both of you",
    "you all",
    "you guys",
    "y'all",
    "yall",
    "everyone",
    "everybody",
    "every one",
    "guys",
    "folks",
    "team",
    "squad",
    "crew",
    "people",
}

PreParser.ModalPrefixes = PreParser.ModalPrefixes or {
    { phrase = "i would like you to", modality = "polite" },
    { phrase = "i'd like you to",     modality = "polite" },
    { phrase = "i need you to",       modality = "imperative" },
    { phrase = "i want you to",       modality = "imperative" },
    { phrase = "would you please",    modality = "polite" },
    { phrase = "could you please",    modality = "polite" },
    { phrase = "can you please",      modality = "polite" },
    { phrase = "why don't you",       modality = "suggestion" },
    { phrase = "why dont you",        modality = "suggestion" },
    { phrase = "go ahead and",        modality = "suggestion" },
    { phrase = "you ought to",        modality = "suggestion" },
    { phrase = "you need to",         modality = "imperative" },
    { phrase = "you have to",         modality = "imperative" },
    { phrase = "you should",          modality = "suggestion" },
    { phrase = "you better",          modality = "suggestion" },
    { phrase = "would you",           modality = "polite" },
    { phrase = "could you",           modality = "polite" },
    { phrase = "can you",             modality = "polite" },
    { phrase = "will you",            modality = "polite" },
    { phrase = "could we",            modality = "polite" },
    { phrase = "can we",              modality = "polite" },
    { phrase = "should we",           modality = "suggestion" },
    { phrase = "shall we",            modality = "suggestion" },
    { phrase = "we should",           modality = "suggestion" },
    { phrase = "we need to",          modality = "imperative" },
    { phrase = "we have to",          modality = "imperative" },
    { phrase = "ought to",            modality = "suggestion" },
    { phrase = "need to",             modality = "imperative" },
    { phrase = "have to",             modality = "imperative" },
    { phrase = "should",              modality = "suggestion" },
    { phrase = "better",              modality = "suggestion" },
    { phrase = "please",              modality = "polite" },
    { phrase = "let us",              modality = "suggestion" },
    { phrase = "let's",               modality = "suggestion" },
    { phrase = "lets",                modality = "suggestion" },
    { phrase = "just",                modality = "suggestion" },
    { phrase = "all right",           modality = "imperative" },
    { phrase = "alright",             modality = "imperative" },
    { phrase = "okay",                modality = "imperative" },
    { phrase = "ok",                  modality = "imperative" },
    { phrase = "well",                modality = "suggestion" },
    { phrase = "so",                  modality = "suggestion" },
    { phrase = "hey buddy",           modality = "imperative" },
    { phrase = "hey man",             modality = "imperative" },
    { phrase = "hey dude",            modality = "imperative" },
    { phrase = "yo man",              modality = "imperative" },
    { phrase = "hey",                 modality = "imperative" },
    { phrase = "yo",                  modality = "imperative" },
    { phrase = "uh",                  modality = "suggestion" },
    { phrase = "um",                  modality = "suggestion" },
    { phrase = "erm",                 modality = "suggestion" },
    { phrase = "listen",              modality = "imperative" },
}

PreParser.TrailingModifiers = PreParser.TrailingModifiers or {
    "for a little while",
    "for a little bit",
    "for a minute",
    "for a second",
    "for a moment",
    "for a bit",
    "right now",
    "real quick",
    "for now",
    "please",
    "okay",
    "ok",
}

PreParser.NegationPrefixes = PreParser.NegationPrefixes or {
    "i do not want you to",
    "i don't want you to",
    "i dont want you to",
    "i do not need you to",
    "i don't need you to",
    "i dont need you to",
    "you do not need to",
    "you don't need to",
    "you dont need to",
    "you do not have to",
    "you don't have to",
    "you dont have to",
    "there is no need to",
    "i do not want to",
    "i don't want to",
    "i dont want to",
    "i do not want a",
    "i don't want a",
    "i dont want a",
    "i do not want",
    "i don't want",
    "i dont want",
    "do not need to",
    "don't need to",
    "dont need to",
    "do not have to",
    "don't have to",
    "dont have to",
    "no need to",
    "do not",
    "don't",
    "dont",
    "stop",
    "quit",
    "never",
    "no more",
}

PreParser.GenericVocatives = PreParser.GenericVocatives or {
    "man",
    "dude",
    "bro",
    "mate",
    "pal",
    "buddy",
    "friend",
    "partner",
    "boss",
    "chief",
}

require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticClausePreParser_Matchers"

local trim = Internal.Trim
local cleanAlias = Internal.CleanAlias
local matchTrailingParticipant = Internal.MatchTrailingParticipant
local matchLeadingParticipantList = Internal.MatchLeadingParticipantList
local matchBroadcastPrefix = Internal.MatchBroadcastPrefix
local matchExclusionAfterBroadcast = Internal.MatchExclusionAfterBroadcast
local stripModals = Internal.StripModals
local stripTrailingModifiers = Internal.StripTrailingModifiers
local stripNegation = Internal.StripNegation
local stripGenericTrailingVocative = Internal.StripGenericTrailingVocative

function PreParser.RegisterGenericVocative(word)
    local c = cleanAlias(word)
    if c == "" then return false end
    for i = 1, #PreParser.GenericVocatives do
        if PreParser.GenericVocatives[i] == c then return true end
    end
    table.insert(PreParser.GenericVocatives, 1, c)
    return true
end

function PreParser.RegisterNegationPrefix(phrase)
    local c = cleanAlias(phrase)
    if c == "" then return false end
    for i = 1, #PreParser.NegationPrefixes do
        if PreParser.NegationPrefixes[i] == c then return true end
    end
    table.insert(PreParser.NegationPrefixes, 1, c)
    return true
end

function PreParser.RegisterBroadcastPhrase(phrase)
    local c = cleanAlias(phrase)
    if c == "" then return false end
    for i = 1, #PreParser.BroadcastPhrases do
        if PreParser.BroadcastPhrases[i] == c then return true end
    end
    table.insert(PreParser.BroadcastPhrases, 1, c)
    return true
end

function PreParser.RegisterModalPrefix(phrase, modality)
    local c = cleanAlias(phrase)
    if c == "" then return false end
    table.insert(PreParser.ModalPrefixes, 1, {
        phrase = c,
        modality = tostring(modality or "suggestion"),
    })
    return true
end

function PreParser.Analyze(text, participants)
    local raw = trim(text)
    if raw == "" then
        return {
            rawText = raw,
            coreText = raw,
            audienceScope = { scope = "DEFAULT" },
            modality = "imperative",
            strippedModals = {},
            strippedTrailing = {},
            changed = false,
        }
    end

    local working = raw
    local audienceScope = { scope = "DEFAULT" }

    local isBroadcast, afterBroadcast, bPhrase = matchBroadcastPrefix(working)
    if isBroadcast then
        working = afterBroadcast
        local excludedIDs, afterExclude = matchExclusionAfterBroadcast(working, participants)
        if excludedIDs and #excludedIDs > 0 then
            working = afterExclude
            audienceScope = {
                scope = "GROUP_EXCEPT",
                excludeIDs = excludedIDs,
                matchedPhrase = bPhrase,
            }
        else
            audienceScope = {
                scope = "GROUP",
                matchedPhrase = bPhrase,
            }
        end
    else
        local targetIDs, afterNames = matchLeadingParticipantList(working, participants)
        if targetIDs and #targetIDs > 0 then
            working = afterNames
            audienceScope = {
                scope = "INDIVIDUAL",
                targetIDs = targetIDs,
            }
        else
            local trailingIDs, beforeName = matchTrailingParticipant(working, participants)
            if trailingIDs and #trailingIDs > 0 then
                working = beforeName
                audienceScope = {
                    scope = "INDIVIDUAL",
                    targetIDs = trailingIDs,
                }
            end
        end
    end

    local afterModals, modality, strippedModals = stripModals(working)
    if #strippedModals > 0 and audienceScope.scope == "DEFAULT" then
        local retryBroadcast, retryAfterBroadcast, retryPhrase = matchBroadcastPrefix(afterModals)
        if retryBroadcast then
            afterModals = retryAfterBroadcast
            local retryExcluded, retryAfterExclude = matchExclusionAfterBroadcast(afterModals, participants)
            if retryExcluded and #retryExcluded > 0 then
                afterModals = retryAfterExclude
                audienceScope = {
                    scope = "GROUP_EXCEPT",
                    excludeIDs = retryExcluded,
                    matchedPhrase = retryPhrase,
                }
            else
                audienceScope = {
                    scope = "GROUP",
                    matchedPhrase = retryPhrase,
                }
            end
            local moreText, moreModality, moreStripped = stripModals(afterModals)
            afterModals = moreText
            if #moreStripped > 0 then
                modality = moreModality
                for i = 1, #moreStripped do
                    strippedModals[#strippedModals + 1] = moreStripped[i]
                end
            end
        else
            local retryTargets, retryAfterNames = matchLeadingParticipantList(afterModals, participants)
            if retryTargets and #retryTargets > 0 then
                afterModals = retryAfterNames
                audienceScope = {
                    scope = "INDIVIDUAL",
                    targetIDs = retryTargets,
                }
                local moreText, moreModality, moreStripped = stripModals(afterModals)
                afterModals = moreText
                if #moreStripped > 0 then
                    modality = moreModality
                    for i = 1, #moreStripped do
                        strippedModals[#strippedModals + 1] = moreStripped[i]
                    end
                end
            end
        end
    end
    local afterNeg, negated, negationCue = stripNegation(afterModals)
    local coreText, strippedTrailing = stripTrailingModifiers(afterNeg)
    if audienceScope.scope == "DEFAULT" then
        local lateTrailingIDs, beforeLateName = matchTrailingParticipant(coreText, participants)
        if lateTrailingIDs and #lateTrailingIDs > 0 then
            coreText = beforeLateName
            audienceScope = {
                scope = "INDIVIDUAL",
                targetIDs = lateTrailingIDs,
            }
        else
            local withoutGeneric, genericWord = stripGenericTrailingVocative(coreText)
            if genericWord and withoutGeneric ~= "" then
                coreText = withoutGeneric
                strippedTrailing[#strippedTrailing + 1] = genericWord
            end
        end
    end

    return {
        rawText = raw,
        coreText = coreText ~= "" and coreText or raw,
        audienceScope = audienceScope,
        modality = modality,
        negated = negated == true,
        polarity = negated == true and "negative" or "positive",
        negationCue = negationCue,
        strippedModals = strippedModals,
        strippedTrailing = strippedTrailing,
        changed = (string.lower(coreText) ~= string.lower(raw))
            or audienceScope.scope ~= "DEFAULT"
            or negated == true,
    }
end

return PreParser
