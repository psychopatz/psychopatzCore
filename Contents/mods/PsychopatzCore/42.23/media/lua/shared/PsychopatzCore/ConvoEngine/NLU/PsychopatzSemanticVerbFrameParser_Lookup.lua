-- PsychopatzSemanticVerbFrameParser_Lookup: lexicon-backed verb lookup,
-- preposition/stopword + <=4-char fuzzy shield, and role preposition helpers.
-- Kahlua2-safe Lua 5.1; <= 210 LOC.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local VerbFrame = Semantics.VerbFrameParser
local Internal = VerbFrame.Internal

Internal.TWO_WORD_PREPS = {
    ["next to"]   = "spatial",
    ["over by"]   = "spatial",
    ["over at"]   = "spatial",
    ["close to"]  = "spatial",
    ["front of"]  = "spatial",
    ["in front"]  = "spatial",
    ["out of"]    = "source",
}

Internal.ONE_WORD_PREPS = {
    at = "spatial", by = "spatial", near = "spatial", beside = "spatial",
    around = "spatial", ["in"] = "spatial", inside = "spatial", on = "spatial",
    onto = "spatial", to = "to", toward = "spatial", towards = "spatial",
    into = "spatial", behind = "spatial", from = "source", ["for"] = "recipient",
}

Internal.LEADING_DETERMINERS = {
    the = true, a = true, an = true, some = true, any = true,
    this = true, that = true, these = true, those = true,
    nearest = true, closest = true, my = true, our = true, your = true,
}

Internal.RECIPIENT_PRONOUNS = {
    me = true, us = true, him = true, her = true, them = true,
}

Internal.DEICTIC_THERE = {
    there = true, ["over there"] = true,
}

Internal.DEICTIC_HERE = {
    here = true, ["right here"] = true, put = true,
}

Internal.ADVERBIAL_LOCATIONS = {
    home = "home", ["back home"] = "home", base = "home",
    outside = "outside", inside = "inside", upstairs = "upstairs",
    downstairs = "downstairs", north = "north", south = "south",
    east = "east", west = "west",
}

Internal.NON_IMPERATIVE_FORMS = {
    THIRD_PERSON = true, PAST = true, PARTICIPLE = true, PROGRESSIVE = true,
}

-- Preposition, determiner, pronoun, conjunction & stopword shield so edit-distance
-- lookup NEVER turns function words ("near", "from", "into", "that", "there") into verbs ("wear").
local FUZZY_BLOCKED_WORDS = {
    near = true, from = true, into = true, onto = true, with = true, over = true,
    under = true, after = true, before = true, about = true, around = true,
    beside = true, behind = true, between = true, through = true, toward = true,
    towards = true, across = true, along = true, inside = true, outside = true,
    against = true, without = true, during = true, except = true, ["until"] = true,
    since = true, above = true, below = true, that = true, this = true, these = true,
    those = true, there = true, here = true, ["then"] = true, than = true, they = true,
    them = true, their = true, theirs = true, your = true, yours = true, ours = true,
    mine = true, some = true, more = true, most = true, much = true, many = true,
    each = true, every = true, both = true, very = true, just = true, only = true,
    also = true, even = true, still = true, back = true, down = true, away = true,
    home = true, well = true, good = true, nice = true, fine = true, okay = true,
    sure = true, yeah = true, nope = true, what = true, when = true, where = true,
    which = true, ["while"] = true, whom = true, whose = true, will = true, would = true,
    could = true, should = true, have = true, been = true, were = true, does = true,
    done = true, make = true, made = true, time = true, line = true, side = true,
    part = true, door = true, room = true, food = true, gear = true,
}

function Internal.Trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

function Internal.CleanNounPhrase(tokens, startIdx, endIdx, keepQuantifiers)
    local out = {}
    local idx = startIdx
    if not keepQuantifiers then
        while idx <= endIdx and Internal.LEADING_DETERMINERS[tokens[idx]] do
            idx = idx + 1
        end
    end
    for i = idx, endIdx do
        if tokens[i] and tokens[i] ~= "" then
            out[#out + 1] = tokens[i]
        end
    end
    return Internal.Trim(table.concat(out, " "))
end

local function isEditDistanceOne(a, b)
    local la, lb = #a, #b
    local diff = la - lb
    if diff < -1 or diff > 1 or a == b then return false end
    if diff == 0 then
        local mismatches, firstIdx = 0, nil
        for i = 1, la do
            if string.byte(a, i) ~= string.byte(b, i) then
                mismatches = mismatches + 1
                if mismatches == 1 then
                    firstIdx = i
                elseif mismatches == 2 then
                    if not (i == firstIdx + 1
                        and string.byte(a, firstIdx) == string.byte(b, i)
                        and string.byte(a, i) == string.byte(b, firstIdx))
                    then
                        return false
                    end
                else
                    return false
                end
            end
        end
        return mismatches == 1 or mismatches == 2
    end
    local shorter, longer = a, b
    local ls, ll = la, lb
    if la > lb then shorter, longer, ls, ll = b, a, lb, la end
    local i, j, skipped = 1, 1, false
    while i <= ls and j <= ll do
        if string.byte(shorter, i) == string.byte(longer, j) then
            i, j = i + 1, j + 1
        elseif not skipped then
            skipped = true
            j = j + 1
        else
            return false
        end
    end
    return true
end

function Internal.FuzzyLookupVerbFrame(word)
    local lw = string.lower(tostring(word or ""))
    -- Preposition/determiner/pronoun + <=4-char exact-match shield
    if #lw <= 4 or FUZZY_BLOCKED_WORDS[lw]
        or Internal.ONE_WORD_PREPS[lw]
        or Internal.LEADING_DETERMINERS[lw]
        or Internal.RECIPIENT_PRONOUNS[lw]
    then
        return nil, nil
    end
    local matchedFrameID = nil
    local list = VerbFrame._wordList
    for i = 1, #list do
        local cand = list[i]
        if #cand > 4 and lw ~= (cand .. "s") and isEditDistanceOne(lw, cand) then
            local fid = VerbFrame.VerbAliases["word:" .. cand]
            if fid then
                if matchedFrameID and matchedFrameID ~= fid then return nil, nil end
                matchedFrameID = fid
            end
        end
    end
    if matchedFrameID and VerbFrame.Frames[matchedFrameID] then
        return matchedFrameID, VerbFrame.Frames[matchedFrameID]
    end
    return nil, nil
end

local function findSymbolAtToken(symbols, tokIndex)
    if type(symbols) ~= "table" then return nil end
    for i = 1, #symbols do
        local s = symbols[i]
        if type(s) == "table" and (s.startToken == tokIndex or (s.startToken == nil and i == tokIndex)) then
            return s
        end
    end
    return nil
end

function Internal.ResolveFrameAt(symbols, tokens, index, allowFuzzy)
    local sym = findSymbolAtToken(symbols, index)
    if sym and sym.kind == "concept" and sym.id then
        local form = type(sym.verbForm) == "table" and sym.verbForm.form or sym.form
        if Internal.NON_IMPERATIVE_FORMS[form] then
            return nil, nil, index, false
        end
        local fid = VerbFrame.VerbAliases["concept:" .. string.upper(tostring(sym.id))]
        if fid and VerbFrame.Frames[fid] then
            return fid, VerbFrame.Frames[fid], (sym.endToken or index), false
        end
    end
    -- Check 2-word verb phrases ("pick up", "board up", "chuck in", "hand over", "head home")
    if index + 1 <= #tokens and tokens[index] and tokens[index + 1] then
        local two = string.lower(tokens[index] .. " " .. tokens[index + 1])
        local fid2 = VerbFrame.VerbAliases["word:" .. two]
        if fid2 and VerbFrame.Frames[fid2] then
            return fid2, VerbFrame.Frames[fid2], index + 1, false
        end
    end
    local w = tokens[index]
    if w then
        local lw = string.lower(w)
        local fid = VerbFrame.VerbAliases["word:" .. lw]
        if fid and VerbFrame.Frames[fid] then
            return fid, VerbFrame.Frames[fid], index, false
        end
        if allowFuzzy then
            local fuzzyFid, fuzzySpec = Internal.FuzzyLookupVerbFrame(w)
            if fuzzyFid and fuzzySpec then
                return fuzzyFid, fuzzySpec, index, true
            end
        end
    end
    return nil, nil, index, false
end

function Internal.MatchParticipantWord(word, participants)
    if not word then return nil end
    local lw = string.lower(word)
    if Internal.RECIPIENT_PRONOUNS[lw] then return lw end
    if type(participants) ~= "table" then return nil end
    for i = 1, #participants do
        local p = participants[i]
        if type(p) == "table" then
            local names = { p.firstName, p.forename, p.name, p.nickname }
            for j = 1, #names do
                if type(names[j]) == "string" and string.lower(names[j]) == lw then
                    return tostring(p.id or p.npcID or lw)
                end
            end
        end
    end
    return nil
end

function Internal.IsPrepAt(tokens, i, frame)
    if i + 1 <= #tokens then
        local two = tokens[i] .. " " .. tokens[i + 1]
        if Internal.TWO_WORD_PREPS[two] then return Internal.TWO_WORD_PREPS[two], 2 end
    end
    local one = Internal.ONE_WORD_PREPS[tokens[i]]
    if one then
        if one == "to" then return (frame and frame.toRole) or "spatial", 1 end
        return one, 1
    end
    return nil, 0
end
