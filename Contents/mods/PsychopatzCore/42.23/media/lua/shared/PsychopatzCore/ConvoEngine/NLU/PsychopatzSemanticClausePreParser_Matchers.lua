-- PsychopatzSemanticClausePreParser_Matchers: vocative, broadcast, modal, negation matchers.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local PreParser = PsychopatzCore.ConvoEngine.NLU.ClausePreParser
local Internal = PreParser.Internal

local function compareByLenDescThenText(a, b)
    if #a ~= #b then return #a > #b end
    return a < b
end

local EXCLUSION_WORDS = { "except for", "except", "other than", "not", "but not" }

local NON_VOCATIVE_PREDECESSORS = {
    to = true, ["for"] = true, with = true, about = true, from = true,
    at = true, by = true, of = true, on = true, near = true,
    beside = true, behind = true, around = true, like = true,
    except = true, without = true, against = true, toward = true,
    towards = true, ["in"] = true, into = true, onto = true,
    is = true, am = true, are = true, was = true, were = true, be = true,
    im = true, ["i'm"] = true, thats = true, ["that's"] = true,
    hes = true, ["he's"] = true, shes = true, ["she's"] = true,
    its = true, ["it's"] = true, called = true, named = true, name = true,
    heal = true, bandage = true, help = true, patch = true, treat = true,
    revive = true, protect = true, guard = true, cover = true,
    defend = true, watch = true, follow = true, find = true,
    locate = true, check = true, ask = true, tell = true, call = true,
    give = true, hand = true, pass = true, bring = true, fetch = true,
    take = true, shoot = true, attack = true, kill = true, hit = true,
    stop = true, leave = true, drop = true, recruit = true,
    dismiss = true, wake = true, carry = true, meet = true, see = true,
    know = true, trust = true, remember = true, miss = true,
    hate = true, love = true,
    ["and"] = true, ["or"] = true, ["not"] = true, but = true,
    a = true, an = true, the = true, my = true, your = true,
    his = true, her = true, their = true, our = true,
    this = true, that = true,
}

function Internal.Trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local trim = Internal.Trim

local function escapePattern(s)
    return (tostring(s or ""):gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1"))
end

function Internal.CleanAlias(s)
    local out = string.lower(tostring(s or ""))
    out = out:gsub("[,!%?;:%.]+", " ")
    out = out:gsub("%s+", " ")
    return trim(out)
end

local cleanAlias = Internal.CleanAlias

local function participantID(p)
    if type(p) ~= "table" then return nil end
    local id = p.id or p.npcID or p.entityID or p.actorID
    return id ~= nil and tostring(id) or nil
end

local function participantAliases(p)
    local out, seen = {}, {}
    local function add(v)
        local c = cleanAlias(v)
        if c ~= "" and #c >= 2 and not seen[c] then
            seen[c] = true
            out[#out + 1] = c
        end
    end
    add(p.fullName)
    add(p.name)
    add(p.nickname)
    add(p.forename)
    add(p.firstName)
    if type(p.name) == "string" then
        local first = string.match(p.name, "^(%S+)")
        if first then add(first) end
    end
    PC_Util.sort(out, compareByLenDescThenText)
    return out
end

local function isSafeUnpunctuatedVocativeHead(headLower)
    local trimmed = trim(headLower)
    if trimmed == "" then return false end
    if trimmed == "call me" or string.sub(trimmed, -8) == " call me" then
        return false
    end
    local lastWord = string.match(trimmed, "([%a']+)$")
    if not lastWord then return false end
    return NON_VOCATIVE_PREDECESSORS[lastWord] ~= true
end

function Internal.MatchTrailingParticipant(raw, participants)
    if type(participants) ~= "table" or #participants == 0 then
        return nil, raw
    end
    local current = trim(raw)
    if current == "" then return nil, raw end
    local lower = string.lower(current)

    for i = 1, #participants do
        local p = participants[i]
        local pid = participantID(p)
        if pid then
            local aliases = participantAliases(p)
            for j = 1, #aliases do
                local pat = escapePattern(aliases[j])
                local head, trailingPunct = string.match(
                    lower, "^(.-)%s*[,:;%-]+%s*" .. pat .. "%s*([!%?%.]*)$"
                )
                if head and trim(head) ~= "" then
                    local cleaned = trim(string.sub(current, 1, #head))
                    if trailingPunct == "?" and string.sub(cleaned, -1) ~= "?" then
                        cleaned = cleaned .. "?"
                    end
                    return { pid }, cleaned
                end
                head, trailingPunct = string.match(
                    lower, "^(.-)%s+" .. pat .. "%s*([!%?%.]*)$"
                )
                if head and isSafeUnpunctuatedVocativeHead(head) then
                    local cleaned = trim(string.sub(current, 1, #head))
                    if trailingPunct == "?" and string.sub(cleaned, -1) ~= "?" then
                        cleaned = cleaned .. "?"
                    end
                    return { pid }, cleaned
                end
            end
        end
    end
    return nil, raw
end

function Internal.MatchLeadingParticipantList(raw, participants)
    if type(participants) ~= "table" or #participants == 0 then
        return nil, raw
    end
    local current = trim(raw)
    local lead, afterLead = string.match(string.lower(current), "^(hey|yo|oi|just|only)%s+(.+)$")
    if lead and afterLead then
        local offset = #current - #afterLead + 1
        current = trim(string.sub(current, offset))
    end

    local matchedIDs = {}
    local matchedSet = {}
    local safety = 0
    while safety < 6 do
        safety = safety + 1
        local lowerCur = string.lower(current)
        local hitID, restRaw = nil, nil
        for i = 1, #participants do
            local p = participants[i]
            local pid = participantID(p)
            if pid then
                local aliases = participantAliases(p)
                for j = 1, #aliases do
                    local pat = escapePattern(aliases[j])
                    local rest = string.match(lowerCur, "^" .. pat .. "%s*[,:%-]+%s*(.*)$")
                        or string.match(lowerCur, "^" .. pat .. "%s+(.*)$")
                        or (lowerCur == aliases[j] and "" or nil)
                    if rest ~= nil then
                        hitID = pid
                        if rest == "" then
                            restRaw = ""
                        else
                            local offset = #current - #rest + 1
                            restRaw = trim(string.sub(current, offset))
                        end
                        break
                    end
                end
            end
            if hitID then break end
        end
        if not hitID then break end
        if not matchedSet[hitID] then
            matchedSet[hitID] = true
            matchedIDs[#matchedIDs + 1] = hitID
        end
        current = restRaw or ""
        local afterConj = string.match(string.lower(current), "^and%s+(.+)$")
            or string.match(string.lower(current), "^&%s*(.+)$")
        if afterConj then
            local offset = #current - #afterConj + 1
            current = trim(string.sub(current, offset))
        else
            break
        end
    end

    if #matchedIDs == 0 or trim(current) == "" then
        return nil, raw
    end
    return matchedIDs, trim(current)
end

function Internal.MatchBroadcastPrefix(raw)
    local lower = string.lower(raw)
    for i = 1, #PreParser.BroadcastPhrases do
        local phrase = PreParser.BroadcastPhrases[i]
        local pat = escapePattern(phrase)
        local rest = string.match(lower, "^%s*hey%s+" .. pat .. "%s*[,:%-]*%s*(.+)$")
            or string.match(lower, "^%s*" .. pat .. "%s*[,:%-]*%s*(.+)$")
        if rest and trim(rest) ~= "" then
            local offset = #raw - #rest + 1
            return true, trim(string.sub(raw, offset)), phrase
        end
        local head = string.match(lower, "^(.-)%s*[,:%-]+%s*" .. pat .. "%s*[!%?%.]*$")
        if head and trim(head) ~= "" then
            return true, trim(string.sub(raw, 1, #head)), phrase
        end
    end
    return false, raw, nil
end

function Internal.MatchExclusionAfterBroadcast(raw, participants)
    if type(participants) ~= "table" or #participants == 0 then
        return nil, raw
    end
    local lower = string.lower(raw)
    for i = 1, #EXCLUSION_WORDS do
        local exPat = escapePattern(EXCLUSION_WORDS[i])
        local afterEx = string.match(lower, "^%s*" .. exPat .. "%s+(.+)$")
        if afterEx and trim(afterEx) ~= "" then
            local offset = #raw - #afterEx + 1
            local candidate = trim(string.sub(raw, offset))
            local excludedIDs, remainder = Internal.MatchLeadingParticipantList(candidate, participants)
            if excludedIDs and #excludedIDs > 0 and trim(remainder) ~= "" then
                return excludedIDs, remainder
            end
        end
    end
    return nil, raw
end

local DISCOURSE_INTERROGATIVES = {
    why = true, what = true, who = true, where = true, when = true, how = true, huh = true,
}

function Internal.StripModals(raw)
    local current = trim(raw)
    local stripped = {}
    local modality = "imperative"
    local safety = 0
    while safety < 5 do
        safety = safety + 1
        local lower = string.lower(current)
        local matched = false
        -- Strip discourse interjections ("wait why?", "hold on, what?") ONLY
        -- when immediately followed by an interrogative so imperative commands
        -- ("wait here", "wait a second", "hold on") remain untouched.
        local dPrefix, dRest = string.match(lower, "^(wait)%s*[,:%-]*%s+(.+)$")
        if not dPrefix then
            dPrefix, dRest = string.match(lower, "^(hold on)%s*[,:%-]*%s+(.+)$")
        end
        if dPrefix and dRest then
            local nextWord = string.match(dRest, "^([%a']+)")
            if nextWord and DISCOURSE_INTERROGATIVES[nextWord] then
                local offset = #current - #dRest + 1
                current = trim(string.sub(current, offset))
                stripped[#stripped + 1] = dPrefix
                matched = true
            end
        end
        if not matched then
            for i = 1, #PreParser.ModalPrefixes do
                local entry = PreParser.ModalPrefixes[i]
                local pat = escapePattern(entry.phrase)
                local rest = string.match(lower, "^" .. pat .. "%s*[,:%-]*%s+(.+)$")
                if rest and trim(rest) ~= "" then
                    local offset = #current - #rest + 1
                    current = trim(string.sub(current, offset))
                    stripped[#stripped + 1] = entry.phrase
                    if entry.modality == "suggestion" or entry.modality == "polite" then
                        modality = entry.modality
                    end
                    matched = true
                    break
                end
            end
        end
        if not matched then break end
    end
    return current, modality, stripped
end

function Internal.StripTrailingModifiers(raw)
    local current = trim(raw)
    current = current:gsub("[!%.]+$", "")
    current = trim(current)
    local stripped = {}
    local safety = 0
    while safety < 3 do
        safety = safety + 1
        local lower = string.lower(current)
        local matched = false
        for i = 1, #PreParser.TrailingModifiers do
            local phrase = PreParser.TrailingModifiers[i]
            local pat = escapePattern(phrase)
            local head = string.match(lower, "^(.-)%s*[,]*%s+" .. pat .. "%s*$")
            if head and trim(head) ~= "" then
                current = trim(string.sub(current, 1, #head))
                stripped[#stripped + 1] = phrase
                matched = true
                break
            end
        end
        if not matched then break end
    end
    return current, stripped
end

function Internal.StripNegation(raw)
    local current = trim(raw)
    local lower = string.lower(current)
    for i = 1, #PreParser.NegationPrefixes do
        local phrase = PreParser.NegationPrefixes[i]
        local pat = escapePattern(phrase)
        local rest = string.match(lower, "^" .. pat .. "%s+(.+)$")
        if rest and trim(rest) ~= "" then
            local offset = #current - #rest + 1
            return trim(string.sub(current, offset)), true, phrase
        end
    end
    local padded = " " .. lower .. " "
    if string.find(padded, " am not ", 1, true)
        or string.find(padded, "'m not ", 1, true)
        or string.find(padded, " im not ", 1, true)
        or string.find(padded, " are not ", 1, true)
        or string.find(padded, " is not ", 1, true)
    then
        return current, true, "not"
    end
    return current, false, nil
end

function Internal.StripGenericTrailingVocative(raw)
    local current = trim(raw)
    if current == "" then return current, nil end
    local lower = string.lower(current)
    for i = 1, #PreParser.GenericVocatives do
        local word = PreParser.GenericVocatives[i]
        local pat = escapePattern(word)
        local head, trailingPunct = string.match(
            lower, "^(.-)%s*[,:;%-]+%s*" .. pat .. "%s*([!%?%.]*)$"
        )
        if head and trim(head) ~= "" then
            local cleaned = trim(string.sub(current, 1, #head))
            if trailingPunct == "?" and string.sub(cleaned, -1) ~= "?" then
                cleaned = cleaned .. "?"
            end
            return cleaned, word
        end
        head, trailingPunct = string.match(
            lower, "^(.-)%s+" .. pat .. "%s*([!%?%.]*)$"
        )
        if head and isSafeUnpunctuatedVocativeHead(head) then
            local cleaned = trim(string.sub(current, 1, #head))
            if trailingPunct == "?" and string.sub(cleaned, -1) ~= "?" then
                cleaned = cleaned .. "?"
            end
            return cleaned, word
        end
    end
    return current, nil
end
